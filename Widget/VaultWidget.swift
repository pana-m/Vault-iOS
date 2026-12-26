import AppIntents
import WidgetKit
import SwiftUI

struct LaunchChoice: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Vault-Schnellstart"
    static var description = IntentDescription("Halte eine App in Vault gedrückt und kopiere ihre Widget-ID.")
    @Parameter(title:"Anzeigename",default:"Meine Apps") var name:String
    @Parameter(title:"Widget-ID",default:"") var folder:String
}

struct ShortcutEntry:TimelineEntry {
    let date:Date
    let name:String
    let folder:String
    var link:URL? {
        var url = URLComponents()
        url.scheme = "vaultlc"
        url.host = "livecontainer-launch"
        url.queryItems = [URLQueryItem(name:"bundle-name",value:folder)]
        return url.url
    }
}
struct ShortcutsProvider:AppIntentTimelineProvider {
    func placeholder(in context:Context) -> ShortcutEntry { ShortcutEntry(date:Date(),name:"Meine Apps",folder:"") }
    func snapshot(for configuration:LaunchChoice,in context:Context) async -> ShortcutEntry {
        ShortcutEntry(date:Date(),name:configuration.name,folder:configuration.folder.trimmingCharacters(in:.whitespacesAndNewlines))
    }
    func timeline(for configuration:LaunchChoice,in context:Context) async -> Timeline<ShortcutEntry> {
        let entry = await snapshot(for:configuration,in:context)
        return Timeline(entries:[entry],policy:.never)
    }
}
@main struct VaultWidget:Widget {
    var body:some WidgetConfiguration {
        AppIntentConfiguration(kind:"de.panam.vaultlc.quick",intent:LaunchChoice.self,provider:ShortcutsProvider()) { entry in
            VStack(alignment:.leading,spacing:6) {
                HStack { Image(systemName:"square.grid.2x2.fill"); Spacer(); Image(systemName:"arrow.up.right") }
                    .font(.title2).foregroundStyle(Color(red:0.68,green:0.82,blue:1))
                Spacer()
                Text("VAULT").font(.caption2.bold()).tracking(1.5).foregroundStyle(.secondary)
                Text(entry.name).font(.title3.bold()).minimumScaleFactor(0.65).lineLimit(2)
            }.foregroundColor(.white).widgetURL(entry.link)
                .containerBackground(for:.widget) {
                    LinearGradient(colors:[Color(white:0.24),Color(white:0.09)],startPoint:.topLeading,endPoint:.bottomTrailing)
                }
        }
        .configurationDisplayName("Vault")
        .description("Eine App direkt aus deiner Mediathek starten.")
        .supportedFamilies([.systemSmall])
    }
}
