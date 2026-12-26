import Foundation
import CryptoKit

enum VaultSnapshot {
    private static let fm = FileManager.default
    private static func folder(_ app: LCAppModel) -> URL {
        let id = (app.appInfo.relativeBundlePath ?? "") + "|" + app.bundleIdentifier
        let key = SHA256.hash(data:Data(id.utf8)).map{ String(format:"%02x",$0) }.joined()
        return fm.urls(for:.libraryDirectory,in:.userDomainMask)[0].appendingPathComponent("VaultSnapshots").appendingPathComponent(key)
    }
    static func exists(_ app:LCAppModel)->Bool { fm.fileExists(atPath:folder(app).path) }
    static func delete(_ app:LCAppModel)throws { try fm.removeItem(at:folder(app)) }
    private static func targets(_ app:LCAppModel)throws -> [URL] {
        guard !app.isAppRunning, !app.uiIsShared, let path = app.appInfo.bundlePath() else { throw VaultError(message:"Nur geschlossene lokale Apps können gesichert werden.") }
        let bundle = URL(fileURLWithPath:path)
        guard bundle.deletingLastPathComponent().resolvingSymlinksInPath().path == LCPath.bundlePath.resolvingSymlinksInPath().path else { throw VaultError(message:"Unbekannter App-Ordner.") }
        var urls = [bundle]
        for c in app.uiContainers {
            guard !c.isShared, c.storageBookMark == nil, !MultitaskManager.isUsing(container:c.folderName),
                  LCSharedUtils.getContainerUsingLCScheme(withFolderName:c.folderName) == nil,
                  c.containerURL.resolvingSymlinksInPath().deletingLastPathComponent().path == LCPath.dataPath.resolvingSymlinksInPath().path
            else { throw VaultError(message:"Ein Profil ist extern oder geöffnet. Schließe die App vor dem Sichern.") }
            urls.append(c.containerURL)
        }
        guard Set(urls.map(\.lastPathComponent)).count == urls.count else { throw VaultError(message:"Doppelte Ordnernamen.") }
        return urls
    }
    static func save(_ app:LCAppModel)throws {
        let paths = try targets(app)
        let dest = folder(app)
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:tmp) }
        for path in paths { try fm.copyItem(at:path,to:tmp.appendingPathComponent(path.lastPathComponent)) }
        let older = dest.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        let hadBackup = exists(app)
        if hadBackup { try fm.moveItem(at:dest,to:older) }
        do { try fm.moveItem(at:tmp,to:dest) }
        catch {
            if hadBackup { try fm.moveItem(at:older,to:dest) }
            throw error
        }
        if hadBackup { try? fm.removeItem(at:older) }
    }
    static func restore(_ app:LCAppModel)throws {
        let paths = try targets(app)
        let src = folder(app)
        guard Set(try fm.contentsOfDirectory(atPath:src.path)) == Set(paths.map(\.lastPathComponent)) else {
            throw VaultError(message:"Die Profile haben sich geändert. Wiederherstellung gestoppt.")
        }
        let tmp = src.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:true)
        var moved:[(URL,URL)] = []
        do {
            for path in paths {
                let staged = tmp.appendingPathComponent(path.lastPathComponent)
                try fm.copyItem(at:src.appendingPathComponent(path.lastPathComponent),to:staged)
            }
            for path in paths {
                let previous = tmp.appendingPathComponent(UUID().uuidString)
                try fm.moveItem(at:path,to:previous)
                moved.append((path,previous))
                try fm.moveItem(at:tmp.appendingPathComponent(path.lastPathComponent),to:path)
            }
        } catch {
            for (path,previous) in moved.reversed() {
                if fm.fileExists(atPath:path.path) { try fm.moveItem(at:path,to:tmp.appendingPathComponent(UUID().uuidString)) }
                try fm.moveItem(at:previous,to:path)
            }
            try? fm.removeItem(at:tmp)
            throw error
        }
        try? fm.removeItem(at:tmp)
    }
}

enum VaultPrivacy {
    static func keys(_ url:URL) -> Set<String> {
        let info = NSDictionary(contentsOf:url.appendingPathComponent("Info.plist")) as? [String:Any] ?? [:]
        return Set(info.keys.filter { $0.hasSuffix("UsageDescription") || $0 == "UIBackgroundModes" })
    }
    static func review(_ url:URL,previous:URL?,item:SavedDownload,identifier:String)->String {
        let current = keys(url)
        let added = current.subtracting(previous.map { keys($0) } ?? [])
        let list = current.sorted().map{ (previous != nil && added.contains($0) ? "Neu · ":"") + $0 }.joined(separator:"\n")
        let hashTitle = item.matchedHash == true ? "SHA-256 stimmt mit Quelle überein" : "SHA-256 · kein Vergleichswert"
        let host = item.domain ?? ""
        return [item.name+" · "+item.version,identifier,item.source,host,"Deklarierte Zugriffe laut Info.plist",list.isEmpty ? "Keine Angaben" : list,hashTitle,item.digest ?? "unbekannt","Nur aus vertrauten Quellen installieren."].joined(separator:"\n")
    }
}
