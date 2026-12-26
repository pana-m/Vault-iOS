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
    let expiry:Date? = VaultProfile.current()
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
        return Timeline(entries:[entry],policy:.after(Date().addingTimeInterval(3600)))
    }
}
struct VaultWidget:Widget {
    var body:some WidgetConfiguration {
        AppIntentConfiguration(kind:"de.panam.vaultlc.quick",intent:LaunchChoice.self,provider:ShortcutsProvider()) { entry in
            VStack(alignment:.leading,spacing:6) {
                HStack { Image(systemName:"square.grid.2x2.fill"); Spacer(); Image(systemName:"arrow.up.right") }
                    .font(.title2).foregroundStyle(Color(red:0.68,green:0.82,blue:1))
                Spacer()
                Text("VAULT").font(.caption2.bold()).tracking(1.5).foregroundStyle(.secondary)
                Text(entry.name).font(.title3.bold()).minimumScaleFactor(0.65).lineLimit(2)
                if let end = entry.expiry {
                    if end > entry.date { Text(end,style:.relative).font(.caption.monospacedDigit()).foregroundStyle(end.timeIntervalSince(entry.date) < 172800 ? Color.orange : Color.white).accessibilityLabel("Restlaufzeit") } else { Text("Abgelaufen").font(.caption) }
                } else { Text("Profil prüfen").font(.caption) }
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

struct ExpiryProvider: TimelineProvider {
    func placeholder(in context:Context) -> ShortcutEntry { ShortcutEntry(date:Date(),name:"Vault",folder:"") }
    func getSnapshot(in context:Context,completion:@escaping(ShortcutEntry)->Void) {completion(placeholder(in:context))}
    func getTimeline(in context:Context,completion:@escaping(Timeline<ShortcutEntry>)->Void) {
        let now = Date()
        let rows = (0..<12).map { ShortcutEntry(date:now.addingTimeInterval(Double($0)*900),name:"Vault",folder:"") }
        completion(Timeline(entries:rows,policy:.after(now.addingTimeInterval(3600))))
    }
}
struct LockExpiry:View {
    @Environment(\.widgetFamily) private var family
    let entry:ShortcutEntry
    var body:some View {
        let seconds = entry.expiry?.timeIntervalSince(entry.date)
        let hours = Int(ceil(max(0,seconds ?? 0)/3600))
        let icon = seconds == nil || hours <= 48 ? "exclamationmark.triangle.fill":"clock"
        let time = seconds == nil ? "Profil prüfen" : hours == 0 ? "Abgelaufen" : hours >= 24 ? "\(hours/24) T \(hours%24) Std." : "\(hours) Std."
        Group {
            if family == .accessoryInline {
                Label("Vault · " + time,systemImage:icon)
            } else if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing:0) {
                        Image(systemName:icon).font(.caption2)
                        Text(seconds == nil ? "?" : hours > 48 ? "\(hours/24) T" : "\(hours) h").font(.caption.bold())
                    }
                }.accessibilityLabel("Vault · "+time)
            } else {
                VStack(alignment:.leading,spacing:1) {
                    Label("Vault",systemImage:icon).font(.caption.bold())
                    Text(time).font(.headline.monospacedDigit()).minimumScaleFactor(0.7)
                    if let end = entry.expiry { Text(end.formatted(date:.abbreviated,time:.shortened)).font(.caption2).lineLimit(1) }
                }
            }
        }.containerBackground(for:.widget) { Color.clear }.widgetURL(URL(string:"vaultlc://signing"))
    }
}
struct VaultLockWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"de.panam.vaultlc.expiry",provider:ExpiryProvider()) { entry in LockExpiry(entry:entry) }
            .configurationDisplayName("Vault · Restlaufzeit")
            .description("Ablauf des Vault-Profils auf dem Sperrbildschirm.")
            .supportedFamilies([.accessoryRectangular,.accessoryCircular,.accessoryInline])
    }
}
@main struct VaultWidgets:WidgetBundle {
    var body:some Widget { VaultWidget(); VaultLockWidget() }
}
