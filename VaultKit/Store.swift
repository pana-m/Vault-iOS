import SwiftUI
import CryptoKit
import UserNotifications
@MainActor final class VaultStore: ObservableObject {
    @Published var sources: [Source] = []
    @Published var favorites: Set<String> = []
    @Published var downloads: [SavedDownload] = []
    @Published var catalog: [Entry] = []
    @Published var newestFirst: [Entry] = []
    @Published var pulse: [Pulse] = []
    @Published var busy: Set<UUID> = []
    @Published var refreshing = false
    @Published var message: String? = nil
    @Published var activeDownload: String? = nil
    @Published var pending: SavedDownload?
    @Published var queue: [(Entry, Release)] = []
    let meter = VaultTransfer()
    @Published var retry: (Entry,Release,String)?
    @Published var activeID:String?
    @Published var installingName = ""
    var indexing:Task<Void,Never>?
    private let disk = DispatchQueue(label:"vault.cache",qos:.utility)
    var categories = Set<Shelf>()
    @Published var suggestions = VaultSuggestion.defaults
    @Published var incoming = ""
    var lastFetch: Date?
    private var downloadTask: Task<Void,Never>?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 1800
        c.httpShouldSetCookies = false
        return URLSession(configuration:c)
    }()
    private var directory: URL { FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0] }
    private var cache: URL { directory.appendingPathComponent("vault-catalog.json") }
    private var files: URL { directory.appendingPathComponent("Downloads",isDirectory:true) }
    init() {
        if let data = try? Data(contentsOf: cache), let s = try? JSONDecoder().decode([Source].self,from:data) { sources = s }
        if let data = UserDefaults.standard.data(forKey:"vault-favorites"), let f = try? JSONDecoder().decode(Set<String>.self,from:data) { favorites = f }
        if let data = UserDefaults.standard.data(forKey:"vault-downloads"), let d = try? JSONDecoder().decode([SavedDownload].self,from:data) { downloads = d }
        if !FileManager.default.fileExists(atPath:cache.path) {
            let previous = UserDefaults.standard.stringArray(forKey:"LCAltStoreSourceURLs") ?? []
            sources = previous.compactMap { link in
                guard let url = Parser.https(link) else { return nil }
                return Source(name: URL(string:url)?.host ?? url, url:url)
            }
        }
        rebuild()
    }
    func rebuild() {
        indexing?.cancel()
        let snapshot = sources
        indexing = Task {
            let result = await Task.detached(priority:.userInitiated) {
                let merged = VaultCatalog.merge(snapshot)
                return (merged,ReleaseChronology.sorted(merged),Pulse.rank(merged),Set(merged.map(Shelf.classify)))
            }.value
            guard !Task.isCancelled else {return}
            categories = result.3
            catalog = result.0; newestFirst = result.1; pulse = result.2
        }
    }
    func persist() {
        let snapshot = sources, target = cache
        disk.async {
            do { try JSONEncoder().encode(snapshot).write(to:target,options:.atomic) }
            catch { Task { @MainActor in self.message = error.localizedDescription } }
        }
        rebuild()
    }
    func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        UserDefaults.standard.set(try? JSONEncoder().encode(favorites),forKey:"vault-favorites")
    }
    func toggle(_ id: UUID) { if let i = sources.firstIndex(where:{$0.id == id}) { sources[i].enabled.toggle(); persist() } }
    func remove(_ id: UUID) { sources.removeAll{$0.id == id}; persist() }
    func add(_ text: String, beta: Bool) async -> Bool {
        var value = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasPrefix("altstore://") || value.hasPrefix("sidestore://") {
            if let c = URLComponents(string:value), let u = c.queryItems?.first(where:{$0.name == "url"})?.value { value = u }
        }
        if !value.contains("://") { value = "https://" + value }
        guard let clean = Parser.https(value), let u = URL(string:clean) else { message = "Bitte einen gültigen HTTPS-Link eingeben."; return false }
        if sources.contains(where:{$0.url == clean}) { message = "Diese Quelle ist bereits gespeichert."; return false }
        let s = Source(name:u.host ?? clean,url:clean,beta:beta)
        sources.append(s); persist()
        await refresh(s.id)
        return true
    }
    func importFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let s = Source(name:url.deletingPathExtension().lastPathComponent,url:url.lastPathComponent,local:true)
            let parsed = try Parser.json(Data(contentsOf:url),source:s,base:nil)
            sources.append(parsed); persist()
        } catch { message = error.localizedDescription }
    }
    private func request(_ url: URL) async throws -> Data {
        var req = URLRequest(url:url)
        req.setValue("Vault-iOS/6.0",forHTTPHeaderField:"User-Agent")
        req.setValue("application/json, application/vnd.github+json, */*",forHTTPHeaderField:"Accept")
        let (data,response) = try await session.data(for:req)
        guard response.url?.scheme == "https", let http = response as? HTTPURLResponse else { throw VaultError(message:"Keine HTTP-Antwort") }
        guard (200...299).contains(http.statusCode) else { throw VaultError(message:"HTTP \(http.statusCode) – Quelle verweigert oder begrenzt Zugriff.") }
        guard data.count <= 100 * 1024 * 1024 else { throw VaultError(message:"Repository überschreitet 100 MB.") }
        return data
    }
    func refresh(_ id: UUID) async {
        guard let s = sources.first(where:{$0.id == id}), !s.local, !busy.contains(id), let url = URL(string:s.url) else { return }
        busy.insert(id); defer { busy.remove(id) }
        do {
            var next: Source
            if let (owner,repo) = Parser.github(url) {
                var releases: [[String:Any]] = []
                for page in 1...5 {
                    guard let api = URL(string:"https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=100&page=\(page)") else { throw VaultError(message:"Ungültiges GitHub-Projekt") }
                    let data = try await request(api)
                    guard let batch = try JSONSerialization.jsonObject(with:data) as? [[String:Any]] else { throw VaultError(message:"Ungültige GitHub-Antwort") }
                    releases += batch
                    if batch.count < 100 { break }
                }
                next = Parser.githubReleases(releases,source:s,owner:owner,repo:repo)
            } else {
                let data = try await request(url)
                next = try await Task.detached { try Parser.json(data,source:s,base:url) }.value
            }
            if let i = sources.firstIndex(where:{$0.id == id}) {
                next.enabled = sources[i].enabled
                sources[i] = next; if !refreshing {persist()}
            }
        } catch {
            if let i = sources.firstIndex(where:{$0.id == id}) { sources[i].error = error.localizedDescription; if !refreshing {persist()} }
        }
    }
    func refreshAll() async {
        guard !refreshing else { return }
        refreshing = true; lastFetch = Date(); defer { refreshing = false }
        for s in sources where s.enabled && !s.local { await refresh(s.id) }
        persist(); await indexing?.value
    }
    func cancelDownload() { downloadTask?.cancel() }
    func file(_ item: SavedDownload) -> URL { files.appendingPathComponent(item.filename) }
    func delete(_ item: SavedDownload) {
        try? FileManager.default.removeItem(at:file(item))
        downloads.removeAll{$0.id == item.id}; saveDownloads()
    }
    private func saveDownloads() { UserDefaults.standard.set(try? JSONEncoder().encode(downloads),forKey:"vault-downloads") }

    func reloadDirectory() async {
        do {
            let data = try await request(URL(string:"https://raw.githubusercontent.com/pana-m/Vault-iOS/vault-livecontainer/sources.json")!)
            let items = try JSONDecoder().decode([VaultSuggestion].self,from:data)
            var seen = Set<String>()
            suggestions = items.filter { Parser.https($0.url) != nil && seen.insert($0.url).inserted }
        } catch { message = error.localizedDescription }
    }

    func updates(_ apps:[LCAppModel]) -> [VaultUpdate] {
        let installed = Dictionary(grouping:apps, by:{ ($0.appInfo.bundleIdentifier() ?? "").lowercased() })
        return newestFirst.compactMap { entry in
            let key = UserDefaults.standard.string(forKey:"VaultMapping."+entry.key) ?? entry.key
            guard let models = installed[key], models.count == 1, let model = models.first,
                  let version = model.appInfo.version() else { return nil }
            let provider = UserDefaults.standard.string(forKey:"VaultProvider."+key)
            guard let r = VaultCatalog.update(entry,installed:version,system:UIDevice.current.systemVersion,provider:provider) else { return nil }
            return VaultUpdate(app:entry,release:r,installed:version)
        }
    }

    func check(_ apps:[LCAppModel]) async {
        if refreshing { return }
        await refreshAll()
        let changes = updates(apps)
        let fingerprint = changes.map { $0.id + "@" + $0.release.version }.sorted().joined(separator:",")
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey:"vault.alerts"), defaults.string(forKey:"vault.report") != fingerprint else { return }
        defaults.set(fingerprint,forKey:"vault.report")
        if changes.isEmpty { return }
        let content = UNMutableNotificationContent()
        content.title = "Vault"
        content.body = "Neue Versionen für \(changes.count) Apps verfügbar."
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"vault.updates",content:content,trigger:nil))
    }

    func enqueue(_ entry: Entry, _ r:Release) {
        guard activeID != r.id, !queue.contains(where:{$0.1.id == r.id}) else { return }
        queue.append((entry,r))
        advance()
    }
    func advance() {
        guard activeDownload == nil, !queue.isEmpty, pending == nil, !installing else { return }
        let (entry,r) = queue.removeFirst()
        activeDownload = entry.name + " " + r.version
        activeID = r.id; retry = nil; meter.reset()
        downloadTask = Task {
            defer { activeID = nil; activeDownload = nil; downloadTask = nil; advance() }
            do {
                guard let link = Parser.https(r.url), let url = URL(string:link) else { throw VaultError(message:"Ungültige Adresse.") }
                if !r.minimum.isEmpty, let os = VaultCatalog.version(UIDevice.current.systemVersion),
                   let minOS = VaultCatalog.version(r.minimum), os.lexicographicallyPrecedes(minOS) {
                    throw VaultError(message:"Benötigt iOS \(r.minimum).")
                }
                let temp = try await VaultNetwork.fetch(url,session:session,meter:meter)
                defer { try? FileManager.default.removeItem(at:temp) }
                try Task.checkCancellation()
                meter.text = "IPA wird geprüft …"; meter.fraction = 1
                let digest = try await Task.detached { try VaultHash.read(temp) }.value
                if let expected = r.checksum?.lowercased(), !expected.isEmpty && digest != expected {
                    throw VaultError(message:"SHA-256 stimmt nicht mit der Quelle überein. Installation gestoppt.")
                }
                try Task.checkCancellation()
                let filename = UUID().uuidString + ".ipa"
                let target = files.appendingPathComponent(filename)
                try FileManager.default.createDirectory(at:files,withIntermediateDirectories:true)
                try FileManager.default.moveItem(at:temp,to:target)
                let size = (try? target.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
                let item = SavedDownload(name:entry.name,version:r.version,source:r.source,filename:filename,key:entry.key,digest:digest,domain:url.host,matchedHash:r.checksum?.isEmpty == false,origin:r.sourceID.uuidString,size:Int64(size))
                downloads.insert(item,at:0)
                saveDownloads()
                if entry.key.hasPrefix("vault:component:") { return }
                pending = item
                DataManager.shared.model.selectedTab = .apps
            } catch {
                if !Task.isCancelled {
                    let stalled = (error as? URLError)?.code == .cancelled || (error as? URLError)?.code == .timedOut
                    retry = (entry,r,stalled ? "Keine Daten von der Quelle. Zeitlimit erreicht." : error.localizedDescription)
                }
                queue.removeAll()
            }
        }
    }
    @Published var installing = false
}

struct VaultUpdate: Identifiable {
    let app:Entry
    let release:Release
    let installed:String
    var id: String { app.id }
}

enum VaultHash {
    static func read(_ url:URL) throws -> String {
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        guard try file.read(upToCount:4) == Data([0x50,0x4b,3,4]) else { throw VaultError(message:"Kein IPA-Archiv erkannt.") }
        try file.seek(toOffset:0)
        var hash = SHA256()
        while let block = try file.read(upToCount:1048576), !block.isEmpty { hash.update(data:block) }
        return hash.finalize().map { String(format:"%02x",$0) }.joined()
    }
}
