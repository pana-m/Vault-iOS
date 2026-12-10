import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct Source: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var url: String
    var enabled = true
    var beta = true
    var local = false
    var error: String? = nil
    var updated: Date? = nil
    var entries: [Entry] = []
}
struct Release: Codable, Hashable, Identifiable {
    var version: String
    var url: String
    var source: String
    var sourceID: UUID
    var size: Int64 = 0
    var date: String = ""
    var notes: String = ""
    var minimum: String = ""
    var id: String { sourceID.uuidString + "|" + version + "|" + url }
}
struct Entry: Codable, Hashable, Identifiable {
    var key: String
    var name: String
    var developer: String
    var icon: String
    var summary: String
    var releases: [Release]
    var id: String { key }
}
struct SavedDownload: Codable, Identifiable {
    var id = UUID()
    var name: String
    var version: String
    var source: String
    var filename: String
    var date = Date()
    var size: Int64
}
struct VaultError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}
enum Parser {
    static func str(_ x: [String: Any], _ keys: String...) -> String {
        for k in keys {
            if let s = x[k] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
            if let n = x[k] as? NSNumber { return n.stringValue }
        }
        return ""
    }
    static func size(_ x: [String: Any]) -> Int64 {
        for k in ["size", "fileSize", "filesize"] {
            if let n = x[k] as? NSNumber { return n.int64Value }
            if let s = x[k] as? String, let n = Int64(s) { return n }
        }
        return 0
    }
    static func https(_ text: String, base: URL? = nil) -> String? {
        guard !text.isEmpty, let u = URL(string: text, relativeTo: base)?.absoluteURL, u.scheme?.lowercased() == "https", u.host != nil, u.user == nil, u.password == nil else { return nil }
        return u.absoluteString
    }
    static func github(_ url: URL) -> (String,String)? {
        let p = url.pathComponents.filter { $0 != "/" }
        guard url.host?.lowercased() == "github.com", p.count >= 2, p.count == 2 || p[2] == "releases" else { return nil }
        return (p[0], p[1].replacingOccurrences(of: ".git", with: ""))
    }
    static func json(_ data: Data, source: Source, base: URL?) throws -> Source {
        let root = try JSONSerialization.jsonObject(with: data)
        let object = root as? [String: Any] ?? [:]
        let records = root as? [[String: Any]] ?? object["apps"] as? [[String: Any]] ?? object["applications"] as? [[String: Any]] ?? object["packages"] as? [[String: Any]]
        guard let records = records else { throw VaultError(message: "Kein unterstütztes Repository-Format gefunden.") }
        var result = source
        let title = str(object,"name","title","repoName")
        if !title.isEmpty { result.name = title }
        result.entries = records.compactMap { app in
            let name = str(app,"name","title","appName")
            guard !name.isEmpty else { return nil }
            let bundle = str(app,"bundleIdentifier","bundleID","bundleId","bundle_id","identifier")
            let dev = str(app,"developerName","developer","author")
            let key = bundle.isEmpty ? "name:" + name.lowercased() + "|" + dev.lowercased() : bundle.lowercased()
            var versions = app["versions"] as? [[String: Any]] ?? app["releases"] as? [[String: Any]] ?? []
            if !str(app,"downloadURL","downloadUrl","download_url","ipaURL","ipaUrl","url").isEmpty { versions.append(app) }
            var seen = Set<String>()
            let releases: [Release] = versions.compactMap { v in
                guard let url = https(str(v,"downloadURL","downloadUrl","download_url","ipaURL","ipaUrl","url"), base: base) else { return nil }
                let version = str(v,"version","versionNumber","tag_name","build")
                let r = Release(version: version.isEmpty ? "Unbekannt" : version, url: url, source: result.name, sourceID: source.id, size: size(v), date: str(v,"date","versionDate","published_at"), notes: str(v,"localizedDescription","description","releaseNotes","body"), minimum: str(v,"minOSVersion","minimumOSVersion"))
                guard seen.insert(r.id).inserted else { return nil }
                return r
            }
            guard !releases.isEmpty else { return nil }
            return Entry(key: key, name: name, developer: dev, icon: https(str(app,"iconURL","iconUrl","icon"),base: base) ?? "", summary: str(app,"localizedDescription","description","subtitle"), releases: releases)
        }
        result.updated = Date()
        result.error = nil
        return result
    }
    static func githubReleases(_ records: [[String: Any]], source: Source, owner: String, repo: String) -> Source {
        var result = source
        result.name = owner + "/" + repo
        let rs: [Release] = records.flatMap { v -> [Release] in
            if (v["draft"] as? Bool == true) || (!source.beta && v["prerelease"] as? Bool == true) { return [] }
            return (v["assets"] as? [[String: Any]] ?? []).compactMap { a in
                let name = str(a,"name")
                guard name.lowercased().hasSuffix(".ipa"), let url = https(str(a,"browser_download_url")) else { return nil }
                return Release(version: str(v,"tag_name","name"),url: url,source: result.name,sourceID: source.id,size: size(a),date: str(v,"published_at"),notes: str(v,"body") + "\n" + name)
            }
        }
        result.entries = rs.isEmpty ? [] : [Entry(key:"github:" + result.name.lowercased(), name: repo,developer: owner,icon:"https://github.com/" + owner + ".png",summary:"GitHub Releases",releases:rs)]
        result.updated = Date()
        result.error = nil
        return result
    }
}

@MainActor final class Store: ObservableObject {
    @Published var sources: [Source] = []
    @Published var favorites: Set<String> = []
    @Published var downloads: [SavedDownload] = []
    @Published var catalog: [Entry] = []
    @Published var busy: Set<UUID> = []
    @Published var refreshing = false
    @Published var message: String? = nil
    @Published var activeDownload: String? = nil
    @Published var share: URL? = nil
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
        rebuild()
    }
    func rebuild() {
        var grouped: [String:Entry] = [:]
        for s in sources where s.enabled {
            for a in s.entries {
                if var e = grouped[a.key] {
                    var seen = Set(e.releases.map(\.id))
                    e.releases += a.releases.filter { seen.insert($0.id).inserted }
                    if e.icon.isEmpty { e.icon = a.icon }
                    if e.summary.isEmpty { e.summary = a.summary }
                    grouped[a.key] = e
                } else { grouped[a.key] = a }
            }
        }
        catalog = grouped.values.map { entry in
            var a = entry
            a.releases.sort { x,y in
                let c = x.version.compare(y.version,options:[.numeric,.caseInsensitive])
                return c == .orderedSame ? x.date > y.date : c == .orderedDescending
            }
            return a
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    func persist() {
        do { try JSONEncoder().encode(sources).write(to:cache,options:.atomic) }
        catch { message = "Katalog konnte nicht gespeichert werden: " + error.localizedDescription }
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
        req.setValue("Vault-iOS/2.0",forHTTPHeaderField:"User-Agent")
        req.setValue("application/json, application/vnd.github+json, */*",forHTTPHeaderField:"Accept")
        let (data,response) = try await session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw VaultError(message:"Keine HTTP-Antwort") }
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
                next = try Parser.json(await request(url),source:s,base:url)
            }
            if let i = sources.firstIndex(where:{$0.id == id}) {
                next.enabled = sources[i].enabled
                sources[i] = next; persist()
            }
        } catch {
            if let i = sources.firstIndex(where:{$0.id == id}) { sources[i].error = error.localizedDescription; persist() }
        }
    }
    func refreshAll() async {
        guard !refreshing else { return }
        refreshing = true; defer { refreshing = false }
        for s in sources where s.enabled && !s.local { await refresh(s.id) }
    }
    func download(_ r: Release, name: String) {
        guard activeDownload == nil, let url = URL(string:r.url), Parser.https(r.url) != nil else { return }
        activeDownload = name + " " + r.version
        downloadTask = Task {
            defer { activeDownload = nil; downloadTask = nil }
            do {
                let (temp,response) = try await session.download(from:url)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw VaultError(message:"Download fehlgeschlagen (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).") }
                let h = try FileHandle(forReadingFrom:temp)
                let magic = try h.read(upToCount:2); try h.close()
                guard magic == Data([0x50,0x4b]) else { throw VaultError(message:"Die Quelle liefert keine ZIP/IPA-Datei.") }
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at:files,withIntermediateDirectories:true)
                let stem = (name + "-" + r.version).replacingOccurrences(of:"[^a-zA-Z0-9._-]",with:"_",options:.regularExpression)
                let filename = stem + "-" + String(UUID().uuidString.prefix(8)) + ".ipa"
                let target = files.appendingPathComponent(filename)
                try FileManager.default.moveItem(at:temp,to:target)
                let size = (try? target.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
                downloads.insert(SavedDownload(name:name,version:r.version,source:r.source,filename:filename,size:Int64(size)),at:0)
                saveDownloads()
                share = target
            } catch is CancellationError {} catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }
    func cancelDownload() { downloadTask?.cancel() }
    func file(_ item: SavedDownload) -> URL { files.appendingPathComponent(item.filename) }
    func delete(_ item: SavedDownload) {
        try? FileManager.default.removeItem(at:file(item))
        downloads.removeAll{$0.id == item.id}; saveDownloads()
    }
    private func saveDownloads() { UserDefaults.standard.set(try? JSONEncoder().encode(downloads),forKey:"vault-downloads") }
}

@main struct VaultApp: App {
    @StateObject private var store = Store()
    var body: some Scene { WindowGroup { Root().environmentObject(store).tint(Palette.accent) } }
}
struct Root: View {
    @EnvironmentObject var store: Store
    var body: some View {
        TabView {
            NavigationStack { Explore() }.tabItem { Label("Entdecken",systemImage:"square.grid.2x2") }
            NavigationStack { SourcesView() }.tabItem { Label("Quellen",systemImage:"square.stack.3d.up") }
            NavigationStack { LibraryView() }.tabItem { Label("Mediathek",systemImage:"tray.full") }
        }
        .safeAreaInset(edge:.bottom,spacing:0) {
            if let name = store.activeDownload {
                HStack { ProgressView(); Text(name).font(.caption).lineLimit(1); Spacer(); Button("Abbrechen"){store.cancelDownload()} }
                    .padding(12).background(.ultraThinMaterial)
            }
        }
        .alert("Vault",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) { Button("OK"){store.message = nil} } message: { Text(store.message ?? "") }
        .sheet(isPresented:Binding(get:{store.share != nil},set:{if !$0 {store.share = nil}})) { if let u = store.share { ShareView(url:u) } }
    }
}
struct ShareView: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems:[url],applicationActivities:nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
private enum Palette {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red:CGFloat((rgb >> 16) & 255)/255, green:CGFloat((rgb >> 8) & 255)/255, blue:CGFloat(rgb & 255)/255, alpha:1)
        })
    }
    static let paper = adaptive(0xF7F6F2,0x151619)
    static let tile = adaptive(0xFFFFFF,0x222328)
    static let accent = adaptive(0x4A4298,0xC2B9FF)
    static let wash = adaptive(0xEAE6FB,0x343043)
    static let onAccent = adaptive(0xFFFFFF,0x201B36)
}
struct Folio: View {
    var body: some View {
        Canvas { context,size in
            let s = min(size.width/180,size.height/130)
            context.translateBy(x:(size.width-180*s)/2,y:(size.height-130*s)/2)
            context.scaleBy(x:s,y:s)
            for layer in 0..<4 {
                let y = CGFloat(3-layer)*11
                var sheet = Path()
                sheet.move(to:CGPoint(x:14,y:48+y))
                sheet.addLine(to:CGPoint(x:91,y:10+y))
                sheet.addQuadCurve(to:CGPoint(x:100,y:10+y),control:CGPoint(x:96,y:7+y))
                sheet.addLine(to:CGPoint(x:166,y:41+y))
                sheet.addQuadCurve(to:CGPoint(x:166,y:48+y),control:CGPoint(x:172,y:45+y))
                sheet.addLine(to:CGPoint(x:91,y:86+y))
                sheet.addQuadCurve(to:CGPoint(x:81,y:86+y),control:CGPoint(x:86,y:89+y))
                sheet.addLine(to:CGPoint(x:14,y:55+y))
                sheet.addQuadCurve(to:CGPoint(x:14,y:48+y),control:CGPoint(x:7,y:51+y))
                context.fill(sheet,with:.color([Color(red:0.36,green:0.31,blue:0.56),Color(red:0.56,green:0.49,blue:0.78),Color(red:0.75,green:0.70,blue:0.94),Color(red:0.90,green:0.87,blue:1)][layer]))
            }
            var mark = Path()
            mark.move(to:CGPoint(x:66,y:44)); mark.addLine(to:CGPoint(x:85,y:57)); mark.addLine(to:CGPoint(x:113,y:31))
            context.stroke(mark,with:.color(Color(red:0.24,green:0.20,blue:0.38)),style:StrokeStyle(lineWidth:5,lineCap:.round,lineJoin:.round))
        }.accessibilityHidden(true)
    }
}
struct AppIcon: View {
    var entry: Entry
    var dimension: CGFloat = 50
    var body: some View {
        ZStack {
            Palette.wash
            Text(String(entry.name.prefix(1))).font(.system(size:dimension*0.52,weight:.medium,design:.serif)).foregroundStyle(Palette.accent)
            if let url = URL(string:entry.icon), !entry.icon.isEmpty {
                AsyncImage(url:url) { phase in
                    if case .success(let image) = phase { image.resizable().scaledToFill() }
                }
            }
        }.frame(width:dimension,height:dimension).clipShape(RoundedRectangle(cornerRadius:dimension*0.25,style:.continuous)).accessibilityHidden(true)
    }
}
struct AppRow: View {
    var entry: Entry
    var body: some View {
        HStack(spacing:14) {
            AppIcon(entry:entry)
            VStack(alignment:.leading,spacing:4) {
                Text(entry.name).font(.headline)
                Text(entry.developer.isEmpty ? entry.releases.first?.source ?? "" : entry.developer).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if let v = entry.releases.first?.version {
                Text(v).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            Image(systemName:"chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
        }.padding(.vertical,10).contentShape(Rectangle())
    }
}
struct Explore: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var adding = false
    @State private var importing = false
    @State private var sortByDate = false
    var results: [Entry] {
        let q = search.trimmingCharacters(in:.whitespacesAndNewlines)
        let filtered = store.catalog.filter { a in
            q.isEmpty || ([a.name,a.developer,a.key] + a.releases.map(\.source)).joined(separator:" ").localizedCaseInsensitiveContains(q)
        }
        guard sortByDate else { return filtered }
        return filtered.sorted {
            let lhs = $0.releases.map(\.date).max() ?? "", rhs = $1.releases.map(\.date).max() ?? ""
            return lhs == rhs ? $0.name < $1.name : lhs > rhs
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:0) {
                Text("Vault").font(.system(size:56,weight:.medium,design:.serif)).tracking(-3)
                    .accessibilityAddTraits(.isHeader)
                if !store.sources.isEmpty {
                    Text("\(store.catalog.count) Apps · \(store.sources.filter{$0.enabled}.count) aktive Quellen").font(.subheadline).foregroundStyle(.secondary).padding(.top,3)
                }
                if store.sources.isEmpty {
                    VStack(alignment:.leading,spacing:14) {
                        Folio().frame(maxWidth:.infinity).frame(height:148)
                        Text("Deine erste Quelle").font(.title2.weight(.semibold))
                        Text("Verbinde ein Repository und durchstöbere seine Apps und Versionen.").foregroundStyle(.secondary)
                        Button { adding = true } label:{Label("Quelle hinzufügen",systemImage:"plus").font(.headline).frame(maxWidth:.infinity).padding(.vertical,13).background(Palette.accent,in:Capsule()).foregroundStyle(Palette.onAccent)}.buttonStyle(.plain)
                        Button("JSON-Datei importieren"){importing = true}.frame(maxWidth:.infinity,minHeight:44)
                    }.padding(22).background(Palette.tile,in:RoundedRectangle(cornerRadius:26)).padding(.top,26)
                } else {
                    HStack {Image(systemName:"magnifyingglass").foregroundStyle(.secondary);TextField("Apps suchen",text:$search).autocorrectionDisabled();if !search.isEmpty {Button{search=""}label:{Image(systemName:"xmark.circle.fill")}.accessibilityLabel("Suche löschen")}}
                        .padding(14).background(Palette.tile,in:RoundedRectangle(cornerRadius:15)).padding(.vertical,22)
                    HStack {
                        Text(search.isEmpty ? "Katalog" : "Suchergebnisse").font(.title2.weight(.semibold))
                        Spacer()
                        Menu { Picker("Sortierung",selection:$sortByDate){Text("Name").tag(false);Text("Zuletzt aktualisiert").tag(true)} } label:{Image(systemName:"arrow.up.arrow.down").frame(width:44,height:44)}.accessibilityLabel("Katalog sortieren")
                    }
                    ForEach(results){ a in
                        NavigationLink {Detail(key:a.id,fallback:a)} label:{AppRow(entry:a)}.buttonStyle(.plain)
                        Divider().padding(.leading,64)
                    }
                    if results.isEmpty {Text(search.isEmpty ? "In deinen aktiven Quellen sind noch keine Apps verfügbar." : "Keine Apps für „\(search)“ gefunden.").foregroundStyle(.secondary).padding(.vertical)}
                }
            }.padding(.horizontal,22).padding(.bottom,24)
        }.background(Palette.paper.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
        .toolbar {ToolbarItem(placement:.navigationBarTrailing){if !store.sources.isEmpty {Button{adding=true}label:{Image(systemName:"plus.circle").font(.title3)}.accessibilityLabel("Quelle hinzufügen")}}}
        .refreshable {await store.refreshAll()}
        .sheet(isPresented:$adding){AddSource().environmentObject(store)}
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){if case .success(let url) = $0 {store.importFile(url)}}
    }
}
struct Detail: View {
    @EnvironmentObject var store: Store
    var key: String
    var fallback: Entry
    @State private var filter = "Alle"
    var app: Entry { store.catalog.first(where:{$0.id == key}) ?? fallback }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack(alignment:.top,spacing:18) {
                    AppIcon(entry:app,dimension:76)
                    VStack(alignment:.leading,spacing:5){
                        Text(app.name).font(.title.bold())
                        Text(app.developer).font(.subheadline).foregroundStyle(.secondary)
                        Text("\(app.releases.count) Versionen verfügbar").font(.caption).foregroundStyle(Palette.accent)
                    }
                    Spacer(minLength:0)
                    Button {store.toggleFavorite(key)} label:{Image(systemName:store.favorites.contains(key) ? "heart.fill":"heart").font(.title2)}
                }
                if let r = app.releases.first {
                    Button {store.download(r,name:app.name)} label: {
                        HStack { Image(systemName:"arrow.down.circle.fill"); Text("Neueste Version · \(r.version)").fontWeight(.semibold); Spacer(); Image(systemName:"arrow.right") }.padding(16).foregroundStyle(Palette.onAccent).background(Palette.accent,in:RoundedRectangle(cornerRadius:16))
                    }.buttonStyle(.plain).disabled(store.activeDownload != nil)
                }
                if !app.summary.isEmpty { Text(app.summary).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled) }
                HStack {Text("Versionen").font(.title2.bold()); Spacer(); Menu { Button("Alle"){filter = "Alle"}; ForEach(Array(Set(app.releases.map(\.source))).sorted(),id:\.self){s in Button(s){filter = s}} } label:{Label(filter,systemImage:"line.3.horizontal.decrease.circle").font(.caption)} }
                ForEach(app.releases.filter{filter == "Alle" || $0.source == filter}) { r in
                    VStack(alignment:.leading,spacing:9) {
                        HStack {
                            VStack(alignment:.leading,spacing:5) {
                                Text(r.version).font(.headline)
                                Label(r.source,systemImage:"square.stack.3d.up").font(.caption).foregroundStyle(Palette.accent)
                                if r.size > 0 {Text(ByteCountFormatter.string(fromByteCount:r.size,countStyle:.file)).font(.caption2).foregroundStyle(.secondary)}
                                if !r.minimum.isEmpty {Text("iOS \(r.minimum)+").font(.caption2).foregroundStyle(.secondary)}
                                if !r.date.isEmpty {Text(String(r.date.prefix(10))).font(.caption2).foregroundStyle(.secondary)}
                            }
                            Spacer()
                            Button {store.download(r,name:app.name)} label:{Image(systemName:"arrow.down").font(.headline).frame(width:44,height:44).background(Palette.wash,in:Circle())}.disabled(store.activeDownload != nil)
                        }
                        if !r.notes.isEmpty { DisclosureGroup("Release-Notizen"){Text(r.notes).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)}.font(.caption) }
                        Button { UIPasteboard.general.string = r.url } label:{Label("Downloadlink kopieren",systemImage:"link").font(.caption2)}
                    }.padding(16).background(Palette.tile,in:RoundedRectangle(cornerRadius:20))
                }
            }.padding(20)
        }.background(Palette.paper.ignoresSafeArea()).navigationTitle("App").navigationBarTitleDisplayMode(.inline)
    }
}
struct SourcesView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var importing = false
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Text("Verbinde ein GitHub-Repository oder importiere eine JSON-Quelle.").foregroundStyle(.secondary)
                Button { adding = true } label:{ Label("Neue Quelle",systemImage:"plus.circle.fill").font(.headline).frame(maxWidth:.infinity).padding(16).foregroundStyle(Palette.onAccent).background(Palette.accent,in:RoundedRectangle(cornerRadius:16)) }.buttonStyle(.plain)
                Button { importing = true } label:{Label("JSON-Datei importieren",systemImage:"doc.badge.plus").frame(maxWidth:.infinity).padding(14).background(Palette.tile,in:RoundedRectangle(cornerRadius:16))}.buttonStyle(.plain)
                HStack {Text("Deine Quellen").font(.title2.bold()); Spacer(); Text("\(store.sources.count)").font(.headline).foregroundStyle(.secondary)}
                if store.sources.isEmpty {Text("Noch keine Quellen gespeichert.").foregroundStyle(.secondary).padding(.vertical,20)}
                ForEach(store.sources) { s in
                    VStack(alignment:.leading,spacing:12) {
                        HStack(alignment:.top) {
                            Image(systemName:"shippingbox.fill").foregroundStyle(Palette.accent).frame(width:42,height:42).background(Palette.wash,in:RoundedRectangle(cornerRadius:12))
                            VStack(alignment:.leading,spacing:4){
                                Text(s.name).font(.headline)
                                Text(s.url).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                Text(s.error ?? (s.local ? "Lokale Datei · \(s.entries.count) Apps" : "\(s.entries.count) Apps")).font(.caption).foregroundStyle(s.error == nil ? Palette.accent : .orange)
                            }
                            Spacer()
                            Toggle("Aktiv",isOn:Binding(get:{store.sources.first(where:{$0.id == s.id})?.enabled ?? false},set:{_ in store.toggle(s.id)})).labelsHidden()
                        }
                        HStack {
                            if !s.local {
                                Button {Task{await store.refresh(s.id)}} label:{if store.busy.contains(s.id){ProgressView()}else{Label("Aktualisieren",systemImage:"arrow.clockwise")}}.disabled(store.busy.contains(s.id))
                            }
                            Spacer()
                            Button(role:.destructive){store.remove(s.id)}label:{Image(systemName:"trash")}
                        }.font(.caption)
                    }.padding(16).background(Palette.tile,in:RoundedRectangle(cornerRadius:20))
                }
            }.padding(20)
        }.background(Palette.paper.ignoresSafeArea()).navigationTitle("Quellen")
        .refreshable {await store.refreshAll()}
        .sheet(isPresented:$adding){AddSource().environmentObject(store)}
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){r in
            switch r {case .success(let url):store.importFile(url);case .failure(let e):store.message = e.localizedDescription}
        }
        .toolbar{ToolbarItem(placement:.navigationBarTrailing){Button{Task{await store.refreshAll()}}label:{Image(systemName:"arrow.clockwise")}.disabled(store.refreshing)}}
    }
}
struct AddSource: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var url = ""
    @State private var beta = true
    @State private var working = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…/repo.json",text:$url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Aus Zwischenablage einsetzen"){url = UIPasteboard.general.string ?? ""}
                    Toggle("GitHub-Vorabversionen",isOn:$beta)
                } header:{Text("Repository")} footer:{Text("Unterstützt HTTPS-Repository-JSONs (AltStore/SideStore-kompatibel) und öffentliche GitHub-Projekte.")}
                Section("Open-Source-Beispiele") {
                    Button("UTM"){url = "https://github.com/utmapp/UTM"}
                    Button("LiveContainer"){url = "https://github.com/LiveContainer/LiveContainer"}
                    Button("SideStore"){url = "https://github.com/SideStore/SideStore"}
                }
                Section { Button {working = true; Task {let ok = await store.add(url,beta:beta); working = false; if ok {dismiss()}}} label:{HStack{Spacer(); if working {ProgressView()}else{Text("Quelle hinzufügen").fontWeight(.semibold)};Spacer()}}.disabled(working || url.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
            }.scrollContentBackground(.hidden).background(Palette.paper).navigationTitle("Neue Quelle").navigationBarTitleDisplayMode(.inline).toolbar {ToolbarItem(placement:.cancellationAction){Button("Schließen"){dismiss()}}}
        }
    }
}
struct LibraryView: View {
    @EnvironmentObject var store: Store
    @State private var selected = 0
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Picker("Ansicht",selection:$selected){Text("Downloads").tag(0);Text("Favoriten").tag(1)}.pickerStyle(.segmented)
                if selected == 0 {
                    Text("Auf diesem Gerät").font(.title2.bold())
                    if store.downloads.isEmpty {Text("Deine heruntergeladenen IPA-Dateien erscheinen hier.").foregroundStyle(.secondary)}
                    ForEach(store.downloads){ d in
                        HStack(spacing:12){
                            Image(systemName:"doc.zipper").font(.title2).foregroundStyle(Palette.accent)
                            VStack(alignment:.leading,spacing:4){
                                Text(d.name).font(.headline)
                                Text("\(d.version) · \(ByteCountFormatter.string(fromByteCount:d.size,countStyle:.file))").font(.caption).foregroundStyle(.secondary)
                                Text(d.source).font(.caption2).foregroundStyle(Palette.accent)
                            }
                            Spacer()
                            Button{if FileManager.default.fileExists(atPath:store.file(d).path){store.share = store.file(d)}else{store.message = "Datei fehlt."}}label:{Image(systemName:"square.and.arrow.up")}
                            Button(role:.destructive){store.delete(d)}label:{Image(systemName:"trash")}
                        }.padding(14).background(Palette.tile,in:RoundedRectangle(cornerRadius:16))
                    }
                } else {
                    if store.catalog.filter({store.favorites.contains($0.id)}).isEmpty {Text("Noch keine Favoriten.").foregroundStyle(.secondary)}
                    ForEach(store.catalog.filter{store.favorites.contains($0.id)}){a in NavigationLink{Detail(key:a.id,fallback:a)}label:{AppRow(entry:a)}.buttonStyle(.plain);Divider()}
                }
            }.padding(20)
        }.background(Palette.paper.ignoresSafeArea()).navigationTitle("Mediathek")
    }
}
