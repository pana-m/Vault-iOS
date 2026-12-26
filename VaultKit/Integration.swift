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
                if let title = store.activeDownload {
                    HStack {
                        VStack(alignment:.leading,spacing:6) {
                            Text(title).font(.footnote.bold()).lineLimit(1)
                            if store.progress > 0 { ProgressView(value:min(1,store.progress)) }
                            else { ProgressView().controlSize(.small) }
                        }
                        if !store.queue.isEmpty { Text("+\(store.queue.count)").font(.caption) }
                        Button { store.cancelDownload() } label: { Image(systemName:"xmark.circle.fill").font(.title2) }.accessibilityLabel("Abbrechen")
                    }.padding(16).background(.regularMaterial,in:RoundedRectangle(cornerRadius:22)).padding(.horizontal).padding(.bottom,76)
                }
            }
            .task { await refresh() }
            .onChange(of:phase) { value in if value == .active { Task { await refresh() } } }
            .alert("Vault",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) {
                Button("OK") { store.message = nil }
            } message: { Text(store.message ?? "") }
    }
    private func refresh() async {
        if auto && shared.multiLCStatus != 2 && Date().timeIntervalSince(store.lastFetch ?? .distantPast) > 900 {
            await store.check(shared.apps)
        }
    }
}

extension LCAppListView {
    @MainActor func processVault() {
        guard sharedModel.selectedTab == .apps, sharedModel.multiLCStatus != 2, !installprogressVisible, !vault.installing, let item = vault.pending else { return }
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
