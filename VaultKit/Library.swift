import SwiftUI
import UniformTypeIdentifiers

struct VaultLibrary: View {
    let apps:[LCAppModel]
    let delegate:LCAppBannerDelegate
    @EnvironmentObject var shared:SharedModel
    @EnvironmentObject var store:VaultStore
    @AppStorage("vault.layout") var list = false
    @AppStorage("vault.groups") var groups = Data()
    @AppStorage("vault.haptics") var haptics = true
    @State private var selected = ""
    @State private var target:LCAppModel?
    @State private var name = ""
    @State private var editing = false
    @State private var icon = false
    @State private var reload = UUID()
    @State private var restore = false
    @State private var removing = false
    private func uninstall(_ app:LCAppModel) {
        authorize(app) {
            guard !app.uiIsShared, !app.isAppRunning, shared.apps.contains(where:{$0 === app}),
                  !app.uiContainers.contains(where:{MultitaskManager.isUsing(container:$0.folderName) || LCSharedUtils.getContainerUsingLCScheme(withFolderName:$0.folderName) != nil}),
                  let path = app.appInfo.bundlePath() else { throw VaultError(message:"Schließe die App zuerst. Geteilte Apps müssen zunächst lokal verschoben werden.") }
            let url = URL(fileURLWithPath:path).resolvingSymlinksInPath()
            guard url.pathExtension == "app",url.lastPathComponent == key(app),
                  url.deletingLastPathComponent().path == LCPath.bundlePath.resolvingSymlinksInPath().path else { throw VaultError(message:"App-Ordner konnte nicht eindeutig zugeordnet werden.") }
            try FileManager.default.removeItem(at:url)
            if store.favorites.contains(favorite(app)) {store.toggleFavorite(favorite(app))}
            group(app,nil)
            try? FileManager.default.removeItem(at:imageURL(app))
            delegate.removeApp(app:app)
        }
    }
    private var folders:[String:String] { (try? JSONDecoder().decode([String:String].self,from:groups)) ?? [:] }
    private func key(_ app:LCAppModel) -> String { app.appInfo.relativeBundlePath ?? app.displayName }
    private var labels:[String] { Array(Set(apps.compactMap{folders[key($0)]})).sorted() }
    private func group(_ app:LCAppModel,_ label:String?) {
        var next = folders
        next[key(app)] = label
        groups = (try? JSONEncoder().encode(next)) ?? groups
        selected = ""
    }
    private func favorite(_ app:LCAppModel) -> String { "installed:" + key(app) }
    private func imageURL(_ app:LCAppModel) -> URL {
        let path = Data(key(app).utf8).base64EncodedString().replacingOccurrences(of:"/",with:"_")
        return FileManager.default.urls(for:.libraryDirectory,in:.userDomainMask)[0].appendingPathComponent("vault-"+path+".png")
    }
    private func authorize(_ app:LCAppModel,_ action:@escaping () async throws -> Void) {
        Task { @MainActor in
            do {
                guard !app.uiIsHidden, !store.installing else { return }
                if app.appInfo.isLocked && !shared.isHiddenAppUnlocked {
                    guard try await LCUtils.authenticateUser() else { return }
                }
                try await action()
            } catch { store.message = error.localizedDescription }
        }
    }
    private func launch(_ app:LCAppModel,_ folder:String? = nil) {
        authorize(app) {
            if haptics { UIImpactFeedbackGenerator(style:.soft).impactOccurred() }
            try await app.runApp(containerFolderName:folder)
        }
    }
    var body:some View {
        let recent = apps.filter{$0.appInfo.lastLaunched != nil && !$0.uiIsLocked}.sorted{($0.appInfo.lastLaunched ?? .distantPast) > ($1.appInfo.lastLaunched ?? .distantPast)}
        let pinned = apps.filter{store.favorites.contains(favorite($0))}
        let subset = selected.isEmpty || !labels.contains(selected) ? apps : apps.filter{folders[key($0)] == selected}
        VStack(alignment:.leading,spacing:18) {
            VaultRefreshBanner()
            if !recent.isEmpty && !list {
                Text("Zuletzt geöffnet").font(.title2.bold())
                grid(Array(recent.prefix(4))).vaultPanel()
            }
            if !pinned.isEmpty && !list {
                Text("Favoriten").font(.title2.bold())
                grid(pinned)
            }
            HStack {
                Text("Mediathek").font(.title2.bold())
                Spacer()
                Button { list.toggle() } label: { Image(systemName:list ? "square.grid.2x2":"list.bullet").frame(width:42,height:42) }
                    .accessibilityLabel("Ansicht wechseln")
            }
            if !labels.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack { ForEach([""] + labels,id:\.self) { label in
                        Button(label.isEmpty ? "Alle":label) { selected = label }
                            .buttonStyle(.bordered).tint(selected == label ? .blue : .gray)
                    } }
                }
            }
            if apps.isEmpty && shared.multiLCStatus != 2 {
                VStack(spacing:12) {
                    Image(systemName:"square.stack.3d.up").font(.largeTitle)
                    Text("Bereit für deine erste App?").font(.headline)
                    Text("Importiere eine IPA über das Plus oder wähle eine Quelle in Vault.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Apps entdecken") { shared.selectedTab = .sources }.buttonStyle(.bordered)
                }.frame(maxWidth:.infinity).vaultPanel()
            } else if list {
                LazyVStack { ForEach(subset,id:\.self) { app in LCAppBanner(appModel:app,delegate:delegate) } }
            } else { grid(subset) }
        }.padding()
        .alert("App aus Vault löschen?",isPresented:$removing) {
            Button("Löschen",role:.destructive) { if let target { uninstall(target) } }
            Button("Abbrechen",role:.cancel){}
        } message: { Text((target?.displayName ?? "App") + " wird deinstalliert. Profile, Sicherungen und heruntergeladene IPAs bleiben erhalten.") }
        .alert("Ordner",isPresented:$editing) {
            TextField("Name",text:$name)
            Button("Speichern") { if let target { group(target,name.isEmpty ? nil:name) } }
            Button("Abbrechen",role:.cancel){}
        }
        .alert("Sicherung wiederherstellen?",isPresented:$restore) {
            Button("Wiederherstellen",role:.destructive) {
                guard let target else { return }
                authorize(target) {
                    try VaultSnapshot.restore(target)
                    let info = LCAppInfo(bundlePath:target.appInfo.bundlePath())
                    if let info, let i = shared.apps.firstIndex(of:target) {
                        info.relativeBundlePath = key(target)
                        info.isLocked = target.appInfo.isLocked
                        info.isHidden = target.appInfo.isHidden
                        shared.apps[i] = LCAppModel(appInfo:info,delegate:target.delegate)
                    }
                    store.message = "Sicherung eingespielt. Öffne Vault vor dem nächsten Start der App neu."
                }
            }
            Button("Abbrechen",role:.cancel){}
        } message: { Text("Die App und ihre gesicherten lokalen Profile werden auf den vorherigen Stand gesetzt. Neuere Änderungen gehen verloren.") }
        .fileImporter(isPresented:$icon,allowedContentTypes:[.image]) { result in
            guard let target, let url = try? result.get() else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                guard let image = UIImage(contentsOfFile:url.path) else { throw VaultError(message:"Bild nicht lesbar.") }
                let rect = CGRect(x:0,y:0,width:160,height:160)
                let thumb = UIGraphicsImageRenderer(size:rect.size).image { _ in image.draw(in:rect) }
                try thumb.pngData()?.write(to:imageURL(target),options:.atomic)
                reload = UUID()
            } catch { store.message = error.localizedDescription }
        }
    }

    private func grid(_ models:[LCAppModel])->some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:9),count:4),spacing:21) {
            ForEach(models,id:\.self) { app in
                Button { launch(app) } label: {
                    VStack(spacing:7) {
                        Group {
                            if let custom = UIImage(contentsOfFile:imageURL(app).path) { Image(uiImage:custom).resizable() }
                            else { IconImageView(icon:app.appInfo.iconIsDarkIcon(true)) }
                        }.aspectRatio(1,contentMode:.fit).frame(maxWidth:67)
                            .clipShape(RoundedRectangle(cornerRadius:15,style:.continuous))
                            .overlay(alignment:.bottomTrailing) { if app.uiIsLocked { Image(systemName:"lock.fill").padding(4).background(.ultraThinMaterial,in:Circle()) } }
                        Text(app.displayName).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                    }
                }.buttonStyle(.plain).contextMenu { actions(app) }
            }
        }.id(reload)
    }
    @ViewBuilder private func actions(_ app:LCAppModel)->some View {
        Button("App-Einstellungen") { authorize(app) { delegate.openNavigationView(view:AnyView(LCAppSettingsView(model:app))) } }
        if !app.uiIsLocked && app.uiContainers.count > 1 {
            Menu("Profil öffnen") {
                ForEach(app.uiContainers,id:\.self) { c in Button(c.name) { launch(app,c.folderName) } }
            }
        }
        Button(store.favorites.contains(favorite(app)) ? "Aus Favoriten entfernen":"Als Favorit markieren") { store.toggleFavorite(favorite(app)) }
        Menu("Ordner") {
            Button("Neuer Ordner") { target = app; name = ""; editing = true }
            ForEach(labels,id:\.self) { label in Button(label) { group(app,label) } }
            Button("Ohne Ordner") { group(app,nil) }
        }
        Menu("App-Symbol") {
            Button("Bild auswählen") { target = app; icon = true }
            Button("Original") { try? FileManager.default.removeItem(at:imageURL(app)); reload = UUID() }
        }
        Button("App löschen",role:.destructive) { target = app; removing = true }
        Button("Widget-ID kopieren") { UIPasteboard.general.string = key(app) }
        if shared.multiLCStatus != 2 && !app.uiIsShared {
            Menu("Time Machine") {
                Button("Jetzt sichern") { authorize(app) { try VaultSnapshot.save(app); store.message = "App und lokale Profile gesichert." } }
                if VaultSnapshot.exists(app) {
                    Button("Vorherigen Stand wiederherstellen") { target = app; restore = true }
                    Button("Sicherung löschen",role:.destructive) { authorize(app) { try VaultSnapshot.delete(app) } }
                }
            }
        }
    }
}
