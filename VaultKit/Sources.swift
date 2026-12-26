import SwiftUI
import CoreImage.CIFilterBuiltins
import VisionKit
import UserNotifications
import UniformTypeIdentifiers

struct VaultSources:View {
    @EnvironmentObject var store:VaultStore
    @Environment(\.dismiss) var dismiss
    @State private var address = ""
    @State private var beta = false
    @State private var importing = false
    @State private var scanning = false
    @State private var sharing:Source?
    var body:some View {
        NavigationView {
            Form {
                Section("Quelle hinzufügen") {
                    TextField("HTTPS oder GitHub-Link",text:$address).keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
                    Toggle("Betaversionen einschließen",isOn:$beta)
                    Button("Hinzufügen") {
                        Task { if await store.add(address,beta:beta) { address = "" } }
                    }.disabled(address.isEmpty)
                    Button("Lokale JSON-Datei") { importing = true }
                    if #available(iOS 16,*), VaultScanner.supported {
                        Button("QR-Code scannen") { scanning = true }
                    }
                }
                Section("Meine Quellen") {
                    ForEach(store.sources) { s in
                        VStack(alignment:.leading,spacing:6) {
                            Toggle(isOn:Binding(get:{s.enabled},set:{ _ in store.toggle(s.id) })) { Text(s.name).bold() }
                            Text(s.url).lineLimit(2).font(.caption).foregroundStyle(.secondary)
                            if let error = s.error { Text(error).font(.caption).foregroundColor(.orange) }
                            HStack {
                                Text("\(s.entries.count) Apps").font(.footnote)
                                Spacer()
                                if store.busy.contains(s.id) { ProgressView() }
                                if !s.local {
                                    Button("Teilen") { sharing = s }
                                    Button("Prüfen") { Task { await store.refresh(s.id) } }
                                }
                            }.buttonStyle(.borderless)
                        }
                    }.onDelete { offsets in
                        for id in offsets.map({store.sources[$0].id}) { store.remove(id) }
                    }
                }
                Section("Vorschläge") {
                    ForEach(store.suggestions) { item in
                        Button {
                            address = item.url
                            Task { if await store.add(item.url,beta:beta) { address = "" } }
                        } label: {
                            HStack {
                                VStack(alignment:.leading) { Text(item.name); Text(item.url).font(.caption2).foregroundStyle(.secondary) }
                                Spacer()
                                Image(systemName:store.sources.contains(where:{$0.url == item.url}) ? "checkmark":"plus.circle")
                            }
                        }.disabled(store.sources.contains(where:{$0.url == item.url}))
                    }
                    Button("Vorschläge von GitHub abrufen") { Task { await store.reloadDirectory() } }
                    Link("Weitere Projekte bei SideStore",destination:URL(string:"https://github.com/SideStore/SideStore/blob/develop/trustedapps.json")!)
                    Link("Quelle bei Vault vorschlagen",destination:URL(string:"https://github.com/pana-m/Vault-iOS/issues/new")!)
                    Text("Quellen und Apps stammen von Dritten. Prüfe Herausgeber und Downloadadresse.").font(.footnote).foregroundStyle(.secondary)
                }
            }.vaultForm().navigationTitle("Quellen")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Fertig") { dismiss() } } }
        }.navigationViewStyle(.stack)
        .onAppear { if !store.incoming.isEmpty { address = store.incoming; store.incoming = "" } }
        .onChange(of:store.incoming) { value in if !value.isEmpty { address = value; store.incoming = "" } }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do { store.importFile(try result.get()) } catch { store.message = error.localizedDescription }
        }
        .sheet(item:$sharing) { s in VaultQR(source:s) }
        .sheet(isPresented:$scanning) {
            if #available(iOS 16,*) {
                NavigationView {
                    VaultScanner { value in address = value; scanning = false }
                        .navigationTitle("QR-Code antippen").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("Schließen") { scanning = false } }
                }.navigationViewStyle(.stack)
            }
        }
        .alert("Vault",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) { Button("OK"){store.message = nil} } message: { Text(store.message ?? "") }
    }
}

struct VaultQR:View {
    let source:Source
    @State private var share = false
    var image:UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(source.url.utf8)
        guard let output = filter.outputImage, let cg = CIContext().createCGImage(output,from:output.extent) else { return nil }
        return UIImage(cgImage:cg)
    }
    var body:some View {
        VStack(spacing:24) {
            Text(source.name).font(.title2.bold())
            if let image { Image(uiImage:image).interpolation(.none).resizable().scaledToFit().frame(width:220,height:220).padding().background(Color.white) }
            Text(source.url).font(.footnote).textSelection(.enabled)
            Button("Link teilen") { share = true }.buttonStyle(.bordered)
        }.padding().sheet(isPresented:$share) { if let url = URL(string:source.url) { ShareView(url:url) } }
    }
}

#if !targetEnvironment(macCatalyst)
@available(iOS 16,*)
struct VaultScanner:UIViewControllerRepresentable {
    let picked:(String)->Void
    static var supported:Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }
    final class Coordinator:NSObject,DataScannerViewControllerDelegate {
        var picked:(String)->Void
        init(_ picked:@escaping(String)->Void) { self.picked = picked }
        func dataScanner(_ dataScanner:DataScannerViewController,didTapOn item:RecognizedItem) {
            if case .barcode(let code) = item, let payload = code.payloadStringValue { picked(payload) }
        }
    }
    func makeCoordinator()->Coordinator { Coordinator(picked) }
    func makeUIViewController(context:Context)->DataScannerViewController {
        let controller = DataScannerViewController(recognizedDataTypes:[.barcode(symbologies:[.qr])],isHighlightingEnabled:true)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller:DataScannerViewController,context:Context) {
        DispatchQueue.main.async { try? controller.startScanning() }
    }
}
#else
struct VaultScanner:View {
    static let supported = false
    let picked:(String)->Void
    var body:some View { EmptyView() }
}
#endif

struct VaultDownloads:View {
    @EnvironmentObject var store: VaultStore
    @State private var sharedItem:SavedDownload?
    @State private var deleting:SavedDownload?
    var body:some View {
        List {
            if !store.queue.isEmpty { Text("Warteschlange · "+store.queue.map{$0.0.name}.joined(separator:", ")) }
            if store.downloads.isEmpty && store.activeDownload == nil { Text("Noch keine Downloads").foregroundStyle(.secondary) }
            ForEach(store.downloads) { item in
                VStack(alignment:.leading,spacing:8) {
                    Text(item.name + " · " + item.version).font(.headline)
                    Text(item.source + " · " + ByteCountFormatter.string(fromByteCount:item.size,countStyle:.file)).font(.caption)
                    if let digest = item.digest { Text("SHA-256 · " + digest).font(.caption2.monospaced()).textSelection(.enabled) }
                    HStack {
                        if item.key?.hasPrefix("vault:component:") != true {
                        Button("Installieren") { store.pending = item; DataManager.shared.model.selectedTab = .apps }
                            .disabled(store.pending != nil || store.installing || store.activeDownload != nil)
                        }
                        Spacer()
                        Button("Teilen") { sharedItem = item }
                        Button(role:.destructive) { deleting = item } label: { Image(systemName:"trash") }.disabled(store.installing || item.id == store.pending?.id)
                    }.buttonStyle(.borderless)
                }
            }.onDelete { offsets in
                for item in offsets.map({store.downloads[$0]}) where item.id != store.pending?.id { store.delete(item) }
            }
        }.vaultForm().navigationTitle("Downloads")
        .alert("IPA löschen?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting = nil}})) {
            Button("Löschen",role:.destructive){ if let deleting { store.delete(deleting) } }
            Button("Abbrechen",role:.cancel){}
        } message: { Text("Die installierte App bleibt erhalten.") }
        .sheet(item:$sharedItem) { item in ShareView(url:store.file(item)) }
    }
}

struct VaultOptions:View {
    @AppStorage("vault.auto") private var auto = true
    @AppStorage("vault.alerts") private var alerts = false
    @AppStorage("vault.backup") private var backup = true
    @AppStorage("vault.haptics") private var haptics = true
    @AppStorage("vault.tint") private var tint = 0
    @State private var sources = false
    @State private var tweaks = false
    var body:some View {
        VaultSigning()
        Section("Vault") {
            Button("App-Quellen") { sources = true }.sheet(isPresented:$sources) { VaultSources() }
            NavigationLink("Downloads",destination:VaultDownloads())
            Toggle("Updates beim Öffnen prüfen",isOn:$auto)
            Toggle("Über neue Versionen informieren",isOn:$alerts).onChange(of:alerts) { on in
                if on { Task { alerts = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) ?? false } }
            }
            Toggle("Vor dem Ersetzen sichern",isOn:$backup)
            Toggle("Haptisches Feedback",isOn:$haptics)
            Picker("Akzentfarbe",selection:$tint) {
                Text("Eisblau").tag(0); Text("Lavendel").tag(1); Text("Silber").tag(2)
            }
            Button("LiveContainer · Tweaks") { tweaks = true }.sheet(isPresented:$tweaks) { LCTweaksView() }
            Link("Quellcode · AGPLv3",destination:URL(string:"https://github.com/pana-m/Vault-iOS/tree/vault-livecontainer")!)
        }
    }
}
