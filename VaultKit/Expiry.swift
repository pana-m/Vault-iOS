import SwiftUI
import UserNotifications
import WidgetKit

enum VaultExpiry {
    static let id = "vault.profile.expiry"
    static func synchronize() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:[id, id + ".24", id + ".3"])
        let expiry = VaultProfile.current()
        let defaults = UserDefaults.standard
        if defaults.object(forKey:"vault.lastExpiry") as? Date != expiry {
            defaults.set(expiry,forKey:"vault.lastExpiry")
            WidgetCenter.shared.reloadTimelines(ofKind:"de.panam.vault7.quick")
            WidgetCenter.shared.reloadTimelines(ofKind:"de.panam.vault7.expiry")
            WidgetCenter.shared.reloadTimelines(ofKind:"de.panam.vault7.countdown")
        }
        guard defaults.bool(forKey:"vault.expiryAlert"),let expiry,expiry > Date() else { return }
        let delay = expiry.timeIntervalSinceNow - 48*3600
        
        let content = UNMutableNotificationContent()
        content.title = "Vault bald erneuern"
        content.body = "Letzter bekannter Ablauf am " + expiry.formatted(date:.abbreviated,time:.shortened) + ". Erneuere das Vault-Profil."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(2,delay),repeats:false)
        do {
            if delay > 0 || defaults.object(forKey:"vault.alertedDate") as? Date != expiry {
                try await center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger))
            }
            for hours in [24, 3] {
                let remaining = expiry.timeIntervalSinceNow - Double(hours * 3600)
                guard remaining > 0 else { continue }
                let followUp = UNTimeIntervalNotificationTrigger(timeInterval:remaining,repeats:false)
                try await center.add(UNNotificationRequest(identifier:id + ".\(hours)",content:content,trigger:followUp))
            }
            if delay <= 0 {defaults.set(expiry,forKey:"vault.alertedDate")}
        } catch {defaults.set(false,forKey:"vault.expiryAlert")}
    }
}

struct VaultSigning: View {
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
            } else {Text("Ablaufdatum nicht lesbar. Prüfe das Installationsprofil.")}
            NavigationLink("Gast-Apps signieren") { GuestSigningPanel() }
            Link("Mit BariStore verlängern", destination:VaultRefresh.shortcutURL)
            Link("Kurzbefehl einrichten", destination:URL(string:"https://github.com/barismd/BariStore/blob/main/docs/shortcut.md")!)
            Text("Erstelle „BariStore Refresh“: LocalDevVPN verbinden, in a-Shell „baristore refresh“ mit „Execute Long Command“ ausführen und das Ergebnis anzeigen. Für automatische Verlängerung in Kurzbefehle eine tägliche Automation mit „Sofort ausführen“ für diesen Kurzbefehl erstellen. WLAN und BariStore-Kopplung sind erforderlich.").font(.footnote)
            Toggle("Ablaufwarnungen (48, 24 und 3 Std.)",isOn:$enabled).disabled(date == nil)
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
        }.onAppear {date = VaultProfile.current()}.onChange(of:phase) { if $0 == .active {date = VaultProfile.current()} }
    }
}

private struct GuestSigningPanel: View {
    @EnvironmentObject var shared: SharedModel
    @State private var active = false
    @State private var confirm = false
    @State private var report = [String]()
    @State private var count = 0
    @State private var total = 0
    @State private var stop = false
    private var guests: [LCAppModel] { shared.apps.filter { !$0.uiIsLocked && !$0.uiDontSign && !$0.uiIs32bit } }
    var body: some View {
        List {
            Section("Lokale Signierung") {
                Text("Importiere in den Einstellungen ein eigenes P12-Zertifikat desselben Apple-Teams wie Vault. LiveContainer speichert Zertifikat und Passwort in den lokalen App-Gruppeneinstellungen. Verwende nur vertrauenswürdige Gast-Apps.")
                Text("Gesperrte Apps, 32-Bit-Apps und Apps mit deaktivierter Signierung werden ausgelassen.")
                if LCSharedUtils.certificatePassword() == nil { Text("Zertifikat fehlt").foregroundColor(.orange) }
                if active {
                    ProgressView(value: Double(count), total: Double(max(total,1)))
                    Button("Nach dieser App stoppen") { stop = true }.disabled(stop)
                } else {
                    Button("Erneut signieren (\(guests.count))") { confirm = true }
                        .disabled(guests.isEmpty || LCSharedUtils.certificatePassword() == nil)
                }
            }
            Section("Ergebnis") {
                ForEach(report.indices, id: \.self) { i in Text(report[i]) }
            }
        }.navigationTitle("Gast-Apps")
        .confirmationDialog("Alle geeigneten Gast-Apps neu signieren?", isPresented:$confirm, titleVisibility:.visible) {
            Button("Signieren") { Task { await run() } }
        }.onDisappear { stop = true }
    }
    @MainActor private func run() async {
        guard !active else { return }
        active = true
        defer { active = false }
        let queue = guests
        stop = false
        report = []
        total = queue.count
        count = 0
        for app in queue {
            if stop || LCSharedUtils.certificatePassword() == nil { break }
            defer { count += 1 }
            guard guests.contains(app), !app.isAppRunning else { report.append("Eine App wurde übersprungen."); continue }
            let name: String = app.appInfo.displayName()
            do {
                try await app.forceResign()
                report.append(name + " · signiert")
            } catch { report.append(name + " · " + error.localizedDescription) }
        }
    }
}
