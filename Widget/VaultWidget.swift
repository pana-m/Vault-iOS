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
        url.scheme = "vault7"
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
        AppIntentConfiguration(kind:"de.panam.vault7.quick",intent:LaunchChoice.self,provider:ShortcutsProvider()) { entry in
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
struct VaultCountdown: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShortcutEntry

    private var days: Int? {
        entry.expiry.map { Int(ceil(max(0, $0.timeIntervalSince(entry.date)) / 86_400)) }
    }

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text(days.map(String.init) ?? "–").font(.title2.bold()).monospacedDigit()
                        Text("VAULT").font(.system(size: 8, weight: .semibold)).tracking(0.6)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text("VAULT").font(.caption2.bold()).tracking(1.2)
                    Spacer(minLength: 0)
                    Text(days.map { "\($0) Tage" } ?? "Profil prüfen")
                        .font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.65)
                    Text("Bis Vault abläuft").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Label("Verlängern", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.bold()).foregroundStyle(Color(red: 0.65, green: 0.83, blue: 1))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            if family == .systemSmall { Color(red: 0.08, green: 0.10, blue: 0.14) }
            else { Color.clear }
        }
        .accessibilityLabel(days.map { "Vault, noch \($0) Tage" } ?? "Vault, Ablaufdatum unbekannt")
        .accessibilityHint("Öffnet die Signaturverlängerung")
        .widgetURL(URL(string: "vault7://refresh-signatures"))
    }
}
struct VaultLockWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"de.panam.vault7.expiry",provider:ExpiryProvider()) { entry in VaultCountdown(entry: entry) }
            .configurationDisplayName("Vault · Restlaufzeit")
            .description("Ablauf des Vault-Profils auf dem Sperrbildschirm.")
            .supportedFamilies([.accessoryCircular])
    }
}
struct VaultHomeCountdown: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.panam.vault7.countdown", provider: ExpiryProvider()) { entry in
            VaultCountdown(entry: entry)
        }
        .configurationDisplayName("Vault · Countdown")
        .description("Restlaufzeit des Vault-Profils und Schnellzugriff auf die Verlängerung.")
        .supportedFamilies([.systemSmall])
    }
}
@main struct VaultWidgets:WidgetBundle {
    var body:some Widget { VaultWidget(); VaultLockWidget(); VaultHomeCountdown() }
}
