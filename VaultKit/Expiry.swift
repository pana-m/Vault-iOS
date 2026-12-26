import SwiftUI
import UserNotifications
import WidgetKit

enum VaultExpiry {
    static let id = "vault.profile.expiry"
    static func synchronize() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:[id])
        let expiry = VaultProfile.current()
        let defaults = UserDefaults.standard
        if defaults.object(forKey:"vault.lastExpiry") as? Date != expiry {
            defaults.set(expiry,forKey:"vault.lastExpiry")
            WidgetCenter.shared.reloadTimelines(ofKind:"de.panam.vaultlc.quick")
            WidgetCenter.shared.reloadTimelines(ofKind:"de.panam.vaultlc.expiry")
        }
        guard defaults.bool(forKey:"vault.expiryAlert"),let expiry,expiry > Date() else { return }
        let delay = expiry.timeIntervalSinceNow - 48*3600
        if delay <= 0 && defaults.object(forKey:"vault.alertedDate") as? Date == expiry {return}
        let content = UNMutableNotificationContent()
        content.title = "Vault bald erneuern"
        content.body = "Letzter bekannter Ablauf am " + expiry.formatted(date:.abbreviated,time:.shortened) + ". Prüfe die Verlängerung in SideStore."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(2,delay),repeats:false)
        do {
            try await center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger))
            if delay <= 0 {defaults.set(expiry,forKey:"vault.alertedDate")}
        } catch {defaults.set(false,forKey:"vault.expiryAlert")}
    }
}

struct VaultSigning:View {
    @AppStorage("vault.expiryAlert") var enabled = false
    @Environment(\.scenePhase) var phase
    @State private var date = VaultProfile.current()
    @State private var denied = false
    var body:some View {
        Section("Vault · Signierung") {
            if let date {
                VStack(alignment:.leading,spacing:6) {
                    Text("Profil gültig bis " + date.formatted(date:.abbreviated,time:.shortened)).font(.headline)
                    TimelineView(.periodic(from:Date(),by:60)) { context in
                        let hours = Int(ceil(date.timeIntervalSince(context.date)/3600))
                        Text(hours > 0 ? "Noch \(hours / 24) Tage und \(hours % 24) Stunden" : "Abgelaufen")
                            .foregroundColor(hours <= 48 ? .orange : .secondary)
                    }
                }
            } else {Text("Ablaufdatum nicht lesbar. Bitte direkt in SideStore prüfen.")}
            Button("SideStore öffnen") {
                if UserDefaults.sideStoreExist() { LCUtils.openSideStore() }
                else if let url = URL(string:"sidestore://") {UIApplication.shared.open(url)}
            }
            Toggle("48 Stunden vorher warnen",isOn:$enabled).disabled(date == nil)
                .onChange(of:enabled) { value in
                    Task {
                        if value {
                            let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) ?? false
                            denied = !allowed
                            if !allowed { enabled = false }
                        }
                        await VaultExpiry.synchronize()
                    }
                }
            if denied {Text("Bitte Mitteilungen für Vault in den iOS-Einstellungen erlauben.").foregroundColor(.orange)}
            DisclosureGroup("Täglich automatisch erneuern") {
                Text("Erst im WLAN mit LocalDevVPN einmal manuell Refresh All ausführen. Nach erfolgreicher Verlängerung Vault erneut öffnen, damit Datum und Warnung aktuell bleiben.")
                Text("Kurzbefehle → Automation → + → Tageszeit → täglich um 03:00 → Sofort ausführen. Neue leere Automation erstellen.")
                Text("LocalDevVPN verbinden → 10 Sekunden warten → " + (UserDefaults.sideStoreExist() ? "Vault" : "SideStore") + " → Refresh All Apps. Bei Bedarf anschließend das VPN trennen. Teste den Ablauf einmal entsperrt.")
                Link("Kurzbefehle öffnen",destination:URL(string:"shortcuts://")!)
            }.font(.subheadline)
        }.onAppear {date = VaultProfile.current()}.onChange(of:phase) { if $0 == .active {date = VaultProfile.current()} }
    }
}
