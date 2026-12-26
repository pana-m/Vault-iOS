import Foundation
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
    var checksum: String? = nil
    var id: String { sourceID.uuidString + "|" + version + "|" + url }
}
struct Entry: Codable, Hashable, Identifiable {
    var key: String
    var name: String
    var developer: String
    var icon: String
    var summary: String
    var releases: [Release]
    var genre: String? = nil
    var id: String { key }
}
struct SavedDownload: Codable, Identifiable {
    var id = UUID()
    var name: String
    var version: String
    var source: String
    var filename: String
    var key: String? = nil
    var digest: String? = nil
    var domain: String? = nil
    var matchedHash: Bool? = nil
    var origin: String? = nil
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
        guard url.host?.lowercased() == "github.com", p.count >= 2, p.count == 2 || (p[2] == "releases" && !p.contains("download")) else { return nil }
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
                if !source.beta && ([" beta"," alpha","nightly"].contains(where:name.lowercased().contains) || app["beta"] as? Bool == true || v["beta"] as? Bool == true || ["beta","alpha","nightly"].contains(where:str(v,"version").lowercased().contains)) { return nil }
                let version = str(v,"version","versionNumber","tag_name","build")
                let r = Release(version: version.isEmpty ? "Unbekannt" : version, url: url, source: result.name, sourceID: source.id, size: size(v), date: str(v,"date","versionDate","published_at"), notes: str(v,"versionDescription","localizedDescription","description","releaseNotes","body"), minimum: str(v,"minOSVersion","minimumOSVersion"), checksum: str(v,"sha256","SHA256"))
                guard seen.insert(r.id).inserted else { return nil }
                return r
            }
            guard !releases.isEmpty else { return nil }
            return Entry(key: key, name: name, developer: dev, icon: https(str(app,"iconURL","iconUrl","icon"),base: base) ?? "", summary: str(app,"localizedDescription","description","subtitle"), releases: releases, genre: ([str(app,"category","genre","primaryGenreName","genreName")] + (app["categories"] as? [String] ?? []) + (app["genres"] as? [String] ?? [])).joined(separator:" "))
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
                return Release(version: str(v,"tag_name","name"),url: url,source: result.name,sourceID: source.id,size: size(a),date: str(v,"published_at"),notes: str(v,"body") + "\n" + name,checksum: (a["digest"] as? String)?.replacingOccurrences(of:"sha256:",with:""))
            }
        }
        result.entries = rs.isEmpty ? [] : [Entry(key:"github:" + result.name.lowercased(), name: repo,developer: owner,icon:"https://github.com/" + owner + ".png",summary:"GitHub Releases",releases:rs)]
        result.updated = Date()
        result.error = nil
        return result
    }
}


import Foundation

enum ReleaseChronology {
    static func sorted(_ entries: [Entry]) -> [Entry] {
        let instant = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(secondsFromGMT: 0)
        day.dateFormat = "yyyy-MM-dd"
        var cache: [String: Date] = [:]
        func timestamp(_ raw: String) -> Date {
            if let date = cache[raw] { return date }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let date = precise.date(from: value) ?? instant.date(from: value)
                ?? (value.count == 10 ? day.date(from: value) : nil) ?? .distantPast
            cache[raw] = date
            return date
        }
        let dated = entries.map { entry in
            (entry, entry.releases.map { timestamp($0.date) }.max() ?? Date.distantPast)
        }
        return dated.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            let order = lhs.0.name.localizedCaseInsensitiveCompare(rhs.0.name)
            return order == .orderedSame ? lhs.0.id < rhs.0.id : order == .orderedAscending
        }.map { $0.0 }
    }
}



enum Shelf: String, CaseIterable {
    case games = "Spiele", emulation = "Emulatoren", media = "Medien", tools = "Tools", learning = "Lernen", social = "Social", other = "Weitere"
    static func classify(_ entry: Entry) -> Shelf {
        let genre = (entry.genre ?? "").lowercased()
        let tags: [(Shelf,[String])] = [
            (.emulation,["emulat"]),(.games,["games","game","spiel","arcade","puzzle","adventure","action","racing","strategy","simulation","role-playing","casual","6014"]),
            (.media,["video","music","musik","foto","photo","media","entertainment","audi"]),(.tools,["utilit","tool","werkzeug","dienstprogramm","productivity","entwickler","developer"]),
            (.learning,["bildung","learn","educat","referen","book"]),(.social,["social","sozial","messag","kommunikation"])
        ]
        for (shelf,words) in tags where words.contains(where:genre.contains) {return shelf}
        let n = entry.name.lowercased()
        if ["dolphinios","flycast","retroarch","provenance","ppsspp","manic emu","melonx","ignited","emulator","inds"].contains(where:n.contains) {return .emulation}
        if ["chess","schach","minecraft","roblox","fortnite","geode","pokemmo","subway surfers","tetris"].contains(where:n.contains) {return .games}
        if ["sidestore","livecontainer","stikdebug","ish shell"].contains(where:n.contains) || n == "utm" {return .tools}
        if ["yattee","youtube","spotify","vlc","kodi"].contains(where:n.contains) {return .media}
        return .other
    }
    var isGaming: Bool { self == .games || self == .emulation }
}



struct Pulse: Identifiable {
    let entry: Entry
    let sources: Int
    let updates: Int
    let latest: String
    var id: String {entry.id}

    static func rank(_ entries: [Entry], now: Date = Date()) -> [Pulse] {
        let calendar = Calendar(identifier:.gregorian)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT:0)
        formatter.dateFormat = "yyyy-MM-dd"
        let end = formatter.string(from:now)
        let start = formatter.string(from:calendar.date(byAdding:.day,value:-29,to:now) ?? now)
        let ranked = entries.map { entry -> Pulse in
            var recent = Set<String>()
            var latest = ""
            for release in entry.releases {
                let date = String(release.date.prefix(10))
                guard date.count == 10, date <= end, date.range(of:#"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#,options:.regularExpression) != nil else {continue}
                latest = max(latest,date)
                if date >= start { recent.insert(release.version) }
            }
            return Pulse(entry:entry,sources:Set(entry.releases.map(\.sourceID)).count,updates:recent.count,latest:latest)
        }
        return ranked.sorted { a,b in
            if a.updates != b.updates {return a.updates > b.updates}
            if a.sources != b.sources {return a.sources > b.sources}
            if a.latest != b.latest {return a.latest > b.latest}
            return a.id < b.id
        }
    }
}

enum VaultCatalog {
    static func merge(_ sources: [Source]) -> [Entry] {
        var grouped: [String:Entry] = [:]
        for s in sources where s.enabled {
            for a in s.entries {
                if var e = grouped[a.key] {
                    var seen = Set(e.releases.map(\.id))
                    e.releases += a.releases.filter { seen.insert($0.id).inserted }
                    if (e.genre ?? "").trimmingCharacters(in:.whitespaces).isEmpty { e.genre = a.genre }
                    if e.icon.isEmpty { e.icon = a.icon }
                    if e.summary.isEmpty { e.summary = a.summary }
                    grouped[a.key] = e
                } else { grouped[a.key] = a }
            }
        }
        return grouped.values.map { entry in
            var a = entry
            a.releases.sort { x,y in
                let c = x.version.compare(y.version,options:[.numeric,.caseInsensitive])
                return c == .orderedSame ? x.date > y.date : c == .orderedDescending
            }
            return a
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

struct VaultSuggestion: Codable, Identifiable {
    let name: String
    let url: String
    var id: String { url }
    static let defaults: [VaultSuggestion] = {
        guard let url = Bundle.main.url(forResource:"sources",withExtension:"json"),
              let data = try? Data(contentsOf:url) else { return [] }
        return (try? JSONDecoder().decode([VaultSuggestion].self,from:data)) ?? []
    }()
}

extension VaultCatalog {
    static func version(_ raw: String) -> [Int]? {
        let v = raw.lowercased().drop(while: { $0 == "v" })
        let parts = v.split(separator:".",omittingEmptySubsequences:false)
        let numbers = parts.compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.count == parts.count,
              numbers.allSatisfy({$0 >= 0}) else { return nil }
        return numbers + Array(repeating:0,count:max(0,6-numbers.count))
    }
    static func update(_ app:Entry, installed:String, system:String, provider: String?) -> Release? {
        guard let old = version(installed), let os = version(system) else { return nil }
        return app.releases.first { r in
            guard let next = version(r.version), old.lexicographicallyPrecedes(next),
                  provider == nil || provider == r.sourceID.uuidString else { return false }
            if r.minimum.isEmpty { return true }
            guard let minOS = version(r.minimum) else { return false }
            return !os.lexicographicallyPrecedes(minOS)
        }
    }
}
