import Foundation

let a = Source(name:"A",url:"https://example.org/a.json",beta:false)
let b = Source(name:"B",url:"https://example.org/b.json")
let sample = """
{"apps":[{"name":"App","bundleIdentifier":"Org.Example.App","versions":[
{"version":"1.0","downloadURL":"old.ipa","date":"2026-03-04"},
{"version":"1.10","downloadURL":"release.ipa","date":"2026-03-06T01:00:00+02:00"},
{"version":"1.12-beta","downloadURL":"b.ipa"},
{"version":"5","downloadURL":"http://example.org/bad.ipa"}]}]}
"""
let parsed = try Parser.json(Data(sample.utf8),source:a,base:URL(string:a.url))
let other = try Parser.json(Data(sample.replacingOccurrences(of:"1.10",with:"2.0").utf8),source:b,base:URL(string:b.url))
precondition(parsed.entries.first?.releases.count == 2)
precondition(parsed.entries.first?.releases.last?.url == "https://example.org/release.ipa")
let merged = VaultCatalog.merge([parsed,other])
precondition(merged.count == 1 && merged[0].releases.count == 5)
precondition(VaultCatalog.update(merged[0],installed:"1.9",system:"27.2",provider:a.id.uuidString)?.version == "1.10")
precondition(VaultCatalog.update(merged[0],installed:"1.10.0",system:"27.2",provider:a.id.uuidString) == nil)
precondition(VaultCatalog.update(merged[0],installed:"1.9",system:"27.2",provider:b.id.uuidString)?.version == "2.0")
precondition(Parser.https("https://user:pass@example.org/file") == nil)
precondition(Parser.github(URL(string:"https://github.com/Test/Name/releases/download/1/apps.json")!) == nil)
let git = Parser.githubReleases([["tag_name":"v3","assets":[["name":"One.ipa","browser_download_url":"https://example.org/1.ipa"],["name":"a.pdf","browser_download_url":"https://example.org/a.pdf"]]]],source:b,owner:"Test",repo:"Demo")
precondition(git.entries[0].releases.count == 1)
var latest = merged[0]
latest.key = "later"
latest.releases[0].date = "2026-03-05T23:01:00.600Z"
precondition(ReleaseChronology.sorted([merged[0],latest])[0].key == "later")
print("Vault catalog checks passed")
if CommandLine.arguments.count == 2 {
    let sourceList = try JSONDecoder().decode([VaultSuggestion].self,from:Data(contentsOf:URL(fileURLWithPath:"sources.json")))
    var sources:[Source] = []
    for item in sourceList {
        let url = URL(string:item.url)!
        let data = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+url.host!))
        let s = try Parser.json(data,source:Source(name:item.name,url:item.url,beta:false),base:url)
        print(s.name,s.entries.count,s.entries.flatMap(\.releases).count)
        precondition(!s.entries.isEmpty)
        sources.append(s)
    }
    let entries = VaultCatalog.merge(sources)
    print("Unique apps:",entries.count,"Releases:",entries.flatMap(\.releases).count)
}
