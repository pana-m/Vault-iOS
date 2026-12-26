import SwiftUI

struct VaultRoot: ViewModifier {
    @ObservedObject var store:VaultStore
    @EnvironmentObject var shared:SharedModel
    @Environment(\.scenePhase) private var phase
    @AppStorage("vault.tint") private var color = 0
    @AppStorage("vault.auto") private var auto = true

    func body(content:Content)->some View {
        content
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .tint(color == 2 ? Color(white:0.92) : color == 1 ? Color(red:0.79,green:0.72,blue:1) : Color(red:0.65,green:0.83,blue:1))
            .overlay(alignment:.bottom) {
                if store.activeDownload != nil || store.retry != nil || store.installing {
                    TransferPanel(store:store,meter:store.meter)
                }
            }
            .task { await refresh() }
            .onChange(of:phase) { value in if value == .active { Task { await refresh() } } }
            .alert("Vault",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) {
                Button("OK") { store.message = nil }
            } message: { Text(store.message ?? "") }
    }
    private func refresh() async {
        await VaultExpiry.synchronize()
        if auto && shared.multiLCStatus != 2 && Date().timeIntervalSince(store.lastFetch ?? .distantPast) > 900 {
            await store.check(shared.apps)
        }
    }
}

extension LCAppListView {
    @MainActor func processVault() {
        guard sharedModel.selectedTab == .apps, sharedModel.multiLCStatus != 2, !installprogressVisible, !vault.installing, let item = vault.pending else { return }
        vault.installingName = item.name
        vault.installing = true
        vault.pending = nil
        installprogressVisible = true
        Task { @MainActor in
            defer {
                installprogressVisible = false
                vault.installing = false
                vault.advance()
            }
            do {
                let file = vault.file(item)
                let digest = try await Task.detached { try VaultHash.read(file) }.value
                guard digest == item.digest else { throw VaultError(message:"Gespeicherte IPA wurde verändert.") }
                try await installIpaFile(file,vaultItem:item)
            } catch {
                vault.queue.removeAll()
                errorInfo = error.localizedDescription
                errorShow = true
            }
        }
    }
}

struct TransferPanel:View {
    @ObservedObject var store:VaultStore
    @ObservedObject var meter:VaultTransfer
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if let title = store.activeDownload {
                HStack {
                    Text(title).lineLimit(1).font(.subheadline.bold())
                    Spacer()
                    if let value = meter.fraction { Text("\(Int(value*100)) %").monospacedDigit() }
                    if !store.queue.isEmpty { Text("+\(store.queue.count)") }
                    Button {store.cancelDownload()} label:{ Image(systemName:"xmark.circle.fill").font(.title2) }.accessibilityLabel("Download abbrechen")
                }
                if let value = meter.fraction { ProgressView(value:value) }
                Text(meter.text).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
            } else if let (entry,r,why) = store.retry {
                Text(entry.name).font(.headline)
                Text(why).font(.caption)
                HStack {
                    Button("Erneut versuchen"){store.enqueue(entry,r)}
                    Spacer()
                    Button("Schließen"){store.retry = nil}
                }
            } else if store.installing {
                Label(store.installingName + " · Installation",systemImage:"shippingbox").font(.footnote.bold())
            }
        }.font(.footnote).padding(.horizontal,16).padding(.vertical,10)
            .frame(maxWidth:560,alignment:.leading).background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))
            .overlay(RoundedRectangle(cornerRadius:20).stroke(.white.opacity(0.12)))
            .shadow(color:.black.opacity(0.18),radius:12,y:4).padding(.horizontal,12).padding(.bottom,76)
    }
}
