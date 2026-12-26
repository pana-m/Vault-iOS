import Foundation

struct VaultComponentFeed: Decodable {
    let tag_name: String
    let assets: [Asset]
    let body: String?
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
        let size: Int64
        let digest: String?
        let updated_at: String
    }
    func package(side: Bool, combined: Bool, nightly: Bool, installed: String?, hash: String) throws -> VaultPackage {
        let repo = side ? "LiveContainer/SideStore" : "LiveContainer/LiveContainer"
        let file = side ? "SideStore.ipa" : (combined ? "LiveContainer+SideStore.ipa" : "LiveContainer.ipa")
        guard let asset = assets.first(where: {$0.name == file}), asset.size > 0,
              let url = URL(string:asset.browser_download_url), url.scheme == "https", url.host == "github.com",
              url.path.removingPercentEncoding == "/\(repo)/releases/download/\(tag_name)/\(file)",
              let digest = asset.digest, digest.range(of:"^sha256:[a-f0-9]{64}$",options:.regularExpression) != nil else {
            throw VaultError(message:"Keine passende IPA mit SHA-256 gefunden.")
        }
        let sha = String(digest.dropFirst(7))
        let build = String(asset.updated_at.prefix(10))
        var state = "Zum Download"
        if let installed {
            if side {
                state = sha == hash ? "Aktuell" : "Anderer Build"
            } else if nightly {
                if let body, let range = body.range(of:"/commit/[0-9a-f]{40}",options:.regularExpression) {
                    let commit = String(body[range].dropFirst(8))
                    state = commit == hash ? "Aktuell" : "Anderer Build"
                }
            } else if let local = VaultCatalog.version(installed), let remote = VaultCatalog.version(tag_name) {
                state = local == remote ? "Aktuell" : (local.lexicographicallyPrecedes(remote) ? "Update verfügbar" : "Älter")
            }
        }
        let title = side ? "SideStore" : (combined ? "LiveContainer + SideStore" : "LiveContainer")
        let version = nightly ? "Nightly · " + build : tag_name
        let release = Release(version:version,url:asset.browser_download_url,source:repo,sourceID:UUID(),size:asset.size,checksum:sha)
        return VaultPackage(title:title,state:state,release:release)
    }
}

struct VaultPackage: Identifiable {
    let title: String
    let state: String
    let release: Release
    var id: String { release.url }
    var entry: Entry {
        Entry(key:"vault:component:"+title,name:title,developer:release.source,icon:"",summary:"",releases:[release])
    }
}
