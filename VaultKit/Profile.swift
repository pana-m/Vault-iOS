import Foundation

enum VaultProfile {
    static func expiry(_ data:Data) -> Date? {
        guard let start = data.range(of:Data("<plist".utf8)),
              let end = data.range(of:Data("</plist>".utf8),in:start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from:data[start.lowerBound..<end.upperBound],format:nil) as? [String:Any] else {return nil}
        return plist["ExpirationDate"] as? Date
    }
    static func current() -> Date? {
        var app = Bundle.main.bundleURL
        if app.pathExtension == "appex" {app = app.deletingLastPathComponent().deletingLastPathComponent()}
        guard let data = try? Data(contentsOf:app.appendingPathComponent("embedded.mobileprovision")) else {return nil}
        return expiry(data)
    }
}


enum VaultRefresh {
    static var shortcutURL: URL {
        var url = URLComponents()
        url.scheme = "shortcuts"
        url.host = "run-shortcut"
        url.queryItems = [URLQueryItem(name: "name", value: "BariStore Refresh")]
        return url.url!
    }
}
