import SwiftUI

extension View {
    func vaultSurface() -> some View {
        self.background(Color.black.ignoresSafeArea())
    }
    @ViewBuilder func vaultPanel() -> some View {
        if #available(iOS 26.0, *) { self.padding(16).glassEffect(.regular, in: RoundedRectangle(cornerRadius:23)) }
        else { self.padding(16).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:23)) }
    }
    @ViewBuilder func vaultForm() -> some View {
        if #available(iOS 16,*) { self.scrollContentBackground(.hidden).vaultSurface() } else { self }
    }
}

struct VaultBrowse: View {
    let tab: LCTabIdentifier
    @EnvironmentObject var store: VaultStore
    @EnvironmentObject var shared: SharedModel
    @State private var keyword = ""
    @State private var category: Shelf?
    @State private var favorites = false
    @State private var active = false
    @State private var showSources = false
    @State private var batch = false
    @State private var byName = false
    private var title:String { tab == .sources ? "Entdecken" : tab == .updates ? "Updates" : "Suche" }
    private var results:[Entry] {
        let base = active ? store.pulse.map(\.entry) : (byName ? store.catalog : store.newestFirst)
        if !favorites && category == nil && keyword.isEmpty { return base }
        return base.filter { app in
            (!favorites || store.favorites.contains(app.id)) &&
            (category == nil || Shelf.classify(app) == category) &&
            (keyword.isEmpty || ([app.name,app.developer,app.key]+app.releases.map(\.source)).joined(separator:" ").localizedCaseInsensitiveContains(keyword))
        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    if tab == .updates {
                        VaultComponents()
                        dashboard
                        updateCenter
                    } else {
                        if tab == .search {
                            HStack {
                                Image(systemName:"magnifyingglass")
                                TextField("App, Entwickler oder Quelle",text:$keyword).disableAutocorrection(true).textInputAutocapitalization(.never)
                                if !keyword.isEmpty { Button { keyword = "" } label: { Image(systemName:"xmark.circle.fill") } }
                            }.vaultPanel()
                        }
                        if store.catalog.isEmpty {
                            VStack(alignment:.leading,spacing:12) {
                                Text("Dein Katalog").font(.title2.bold())
                                Text("Wähle deine erste Quelle oder importiere ein GitHub-Projekt.").foregroundStyle(.secondary)
                                Button("Quellen entdecken") { showSources = true }.buttonStyle(.borderedProminent).foregroundColor(.black)
                            }.frame(maxWidth:.infinity,alignment:.leading).vaultPanel()
                        } else {
                            catalog
                        }
                    }
                    if store.refreshing { ProgressView("Quellen werden geprüft …").frame(maxWidth:.infinity) }
                    if store.sources.contains(where:{$0.enabled && $0.error != nil}) {
                        Button("Einige Quellen sind nicht aktuell. Details anzeigen") { showSources = true }.font(.footnote)
                    }
                }.padding().padding(.bottom,130)
            }
            .vaultSurface()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement:.navigationBarLeading) {
                    NavigationLink(destination:VaultDownloads()) { Image(systemName:"arrow.down.circle").accessibilityLabel("Downloads") }
                }
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button { showSources = true } label: { Label("Quellen",systemImage:"square.stack.3d.up").labelStyle(.titleAndIcon) }
                }
            }
            .refreshable { await store.check(shared.apps) }
            .sheet(isPresented:$showSources) { VaultSources() }
            .onAppear { if tab == .sources && !store.incoming.isEmpty { showSources = true } }
            .onChange(of:store.incoming) { value in if tab == .sources && !value.isEmpty { showSources = true } }
        }.navigationViewStyle(.stack)
    }

    @ViewBuilder private var catalog:some View {
        let entries = results
        if tab == .sources && !entries.isEmpty {
            let today = Calendar.current.ordinality(of:.day,in:.year,for:Date()) ?? 1
            let pick = entries[today % min(12,entries.count)]
            NavigationLink(destination:VaultDetail(app:pick)) {
                HStack {
                    VStack(alignment:.leading,spacing:9) {
                        Text("IM FOKUS").font(.caption.bold()).tracking(1.3).foregroundStyle(.secondary)
                        Text(pick.name).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.65)
                        Text(Shelf.classify(pick).rawValue + "  ›").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VaultIcon(entry:pick,dimension:76).shadow(color:.black.opacity(0.22),radius:10,y:5)
                }.padding(20).frame(maxWidth:.infinity,minHeight:122)
                .background {
                    ZStack(alignment:.trailing) {
                        Color(white:0.16)
                        VaultIcon(entry:pick,dimension:120).scaleEffect(1.7).blur(radius:42).opacity(0.48)
                        LinearGradient(colors:[Color(white:0.135),.clear],startPoint:.leading,endPoint:.trailing)
                    }.clipShape(RoundedRectangle(cornerRadius:24))
                }
                .overlay(RoundedRectangle(cornerRadius:24).stroke(.white.opacity(0.09)))
            }.buttonStyle(.plain)
        }
        HStack(spacing:10) {
            chip("Alle",category == nil && !favorites) { category = nil; favorites = false }
            chip("Favoriten",favorites) { favorites.toggle() }
            Spacer()
            Menu {
                Button("Alle Kategorien"){ category = nil }
                ForEach(Shelf.allCases,id:\.self) { s in
                    if store.categories.contains(s) { Button(s.rawValue){ category = s } }
                }
            } label: {
                HStack(spacing:4) { Text(category?.rawValue ?? "Kategorie"); Image(systemName:"chevron.down").font(.caption2) }
                    .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
            }
        }.padding(.vertical,4)
        HStack {
            Text(tab == .search ? "\(entries.count) Treffer" : active ? "Aktivste Projekte" : byName ? "Alphabetisch" : "Neu erschienen").font(.title2.bold())
            Spacer()
            Menu {
                Button("Neueste zuerst") { active = false; byName = false }
                Button("Name") { active = false; byName = true }
                Button("Aktivität der letzten 30 Tage") { active = true }
            } label: { Image(systemName:"arrow.up.arrow.down").padding(8) }
        }
        if entries.isEmpty { Text("Keine Treffer für diese Auswahl.").foregroundStyle(.secondary) }
        ForEach(entries) { app in VaultRow(app:app,change:nil) }
    }
    private func chip(_ name:String,_ selected:Bool,_ tap:@escaping () -> Void) -> some View {
        Button(name,action:tap).font(.subheadline.weight(.medium)).padding(.horizontal,14).padding(.vertical,9)
            .background(.white.opacity(selected ? 0.9 : 0.08),in:Capsule()).foregroundColor(selected ? .black : .white)
    }
    private var dashboard: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Control Center").font(.title2.bold())
            VaultMetric("Installierte Apps",value:String(shared.apps.count))
            VaultMetric("Aktive Quellen",value:String(store.sources.filter{$0.enabled}.count))
            VaultMetric("Quellen mit Fehlern",value:String(store.sources.filter{$0.enabled && $0.error != nil}.count))
            VaultMetric("Gespeicherte IPAs",value:String(store.downloads.count))
            VaultMetric("Speicher",value:ByteCountFormatter.string(fromByteCount:store.downloads.reduce(Int64(0)){$0 + $1.size},countStyle:.file))
            Button("Quellen verwalten") { showSources = true }
        }.frame(maxWidth:.infinity,alignment:.leading).vaultPanel()
    }
    @ViewBuilder private var updateCenter:some View {
        let list = store.updates(shared.apps)
        VStack(alignment:.leading,spacing:12) {
            Label(list.isEmpty ? "Keine bekannten App-Updates" : "\(list.count) App-Updates verfügbar",systemImage:"arrow.triangle.2.circlepath").font(.title3.bold())
            Text("Verglichen werden eindeutige App-IDs mit numerischen Versionen aus deinen aktiven Quellen.").font(.footnote).foregroundStyle(.secondary)
            Button("Jetzt prüfen") { Task { await store.check(shared.apps) } }.disabled(store.refreshing)
            if !list.isEmpty {
                Button("Alle aktualisieren") { batch = true }.buttonStyle(.bordered)
            }
            NavigationLink("Downloads und Verlauf",destination:VaultDownloads())
        }.frame(maxWidth:.infinity,alignment:.leading).vaultPanel()
        .alert("Alle Updates laden?",isPresented:$batch) {
            Button("Laden") { for change in list { store.enqueue(change.app,change.release) } }
            Button("Abbrechen",role:.cancel) {}
        } message: { Text("Du bestätigst jede Installation einzeln. Prüfe dabei die Quelle.") }
        ForEach(list) { item in VaultRow(app:item.app,change:item) }
        if !store.downloads.isEmpty {
            Text("Zuletzt geladen").font(.title2.bold())
            ForEach(store.downloads.prefix(5)) { item in
                Text(item.name + " · " + item.version).foregroundStyle(.secondary)
            }
        }
    }
}

struct VaultRow: View {
    let app:Entry
    let change:VaultUpdate?
    @EnvironmentObject var store:VaultStore
    var body: some View {
        let release = change?.release ?? app.releases.first
        HStack(spacing:12) {
            NavigationLink(destination:VaultDetail(app:app)) {
                HStack(spacing:12) {
                    VaultIcon(entry:app,dimension:53)
                    VStack(alignment:.leading,spacing:4) {
                        Text(app.name).font(.headline).lineLimit(1)
                        if let r = release {
                            Text(change.map{$0.installed + " → " + r.version} ?? (r.version + " · " + String(r.date.prefix(10)))).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text(r.source).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let r = release {
                Button(store.activeID == r.id ? "Lädt …" : (change == nil ? "Laden" : "Update")) { store.enqueue(app,r) }
                    .font(.subheadline.bold()).padding(.horizontal,15).padding(.vertical,8)
                    .background(.white.opacity(0.13),in:Capsule()).foregroundColor(.white)
            }
        }
        Divider().padding(.leading,66)
    }
}

struct VaultDetail: View {
    let app:Entry
    @EnvironmentObject var store:VaultStore
    @State private var filter:UUID?
    @State private var issues:Int?
    @State private var compare = false
    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:18) {
                HStack {
                    VaultIcon(entry:app,dimension:74)
                    VStack(alignment:.leading) {
                        Text(app.name).font(.title2.bold())
                        Text(app.developer).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.toggleFavorite(app.id) } label: { Image(systemName:store.favorites.contains(app.id) ? "heart.fill":"heart").font(.title2) }
                }
                Text(app.summary).font(.subheadline).textSelection(.enabled)
                Text(app.key).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                VStack(alignment:.leading,spacing:9) {
                    Label("LiveContainer",systemImage:"square.stack.3d.up").font(.headline)
                    Text(issues.map { $0 > 0 ? "\($0) mögliche Problemberichte" : "Keine Treffer · ungetestet" } ?? "Kompatibilität unbekannt").font(.subheadline)
                    Button("Auf GitHub nach Problemen suchen") { Task { await lookup() } }.font(.footnote)
                    if let link = query(false) { Link("Berichte ansehen",destination:link).font(.footnote) }
                }.frame(maxWidth:.infinity,alignment:.leading).vaultPanel()
                if app.releases.count > 1 {
                    Button("Versionen vergleichen") { compare = true }.buttonStyle(.bordered)
                }
                HStack {
                    Text("Versionen").font(.title2.bold())
                    Spacer()
                    Menu("Quelle") {
                        Button("Alle") { filter = nil }
                        ForEach(store.sources.filter{ s in app.releases.contains{$0.sourceID == s.id} }) { s in Button(s.name) { filter = s.id } }
                    }
                }
                ForEach(app.releases.filter{filter == nil || filter == $0.sourceID}) { r in
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            Text(r.version).font(.headline)
                            Spacer()
                            Button(store.activeID == r.id ? "Lädt …" : "Laden") { store.enqueue(app,r) }.buttonStyle(.bordered)
                        }
                        Text(r.source + " · " + String(r.date.prefix(10)))
                        Text(URL(string:r.url)?.host ?? "").textSelection(.enabled)
                        if !r.minimum.isEmpty { Text("Ab iOS " + r.minimum) }
                        if r.size > 0 { Text(ByteCountFormatter.string(fromByteCount:r.size,countStyle:.file)) }
                        if let hash = r.checksum, !hash.isEmpty { Text("SHA-256 · " + hash).textSelection(.enabled) }
                        if !r.notes.isEmpty { DisclosureGroup("Änderungen") { Text(r.notes).textSelection(.enabled) } }
                        Button("Downloadlink kopieren") { UIPasteboard.general.string = r.url }
                    }.font(.footnote).vaultPanel()
                }
            }.padding()
        }.vaultSurface().navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented:$compare) { NavigationView { VaultCompare(releases:app.releases) }.navigationViewStyle(.stack) }
    }
    private func query(_ api:Bool) -> URL? {
        var c = URLComponents(string:api ? "https://api.github.com/search/issues" : "https://github.com/LiveContainer/LiveContainer/issues")
        c?.queryItems = [URLQueryItem(name:"q",value:"repo:LiveContainer/LiveContainer is:issue is:open label:compatibility \"\(app.name)\" in:title")]
        return c?.url
    }
    private func lookup() async {
        guard let url = query(true) else { return }
        do {
            let (data,_) = try await URLSession.shared.data(from:url)
            let json = try JSONSerialization.jsonObject(with:data) as? [String:Any]
            issues = json?["total_count"] as? Int
            if issues == nil { store.message = "GitHub hat keine Ergebnisse geliefert." }
        } catch { store.message = error.localizedDescription }
    }
}

private struct VaultComponents: View {
    @EnvironmentObject var store: VaultStore
    @State private var packages = [VaultPackage]()
    @State private var errors = [String]()
    @State private var busy = false
    @State private var checked: Date?
    @State private var share: SavedDownload?
    private let lc = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "–"
    private let ss = Bundle(url:Bundle.main.bundleURL.appendingPathComponent("Frameworks/SideStoreApp.framework"))?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("Vault 7.0",systemImage:"square.stack.3d.up.fill").font(.title3.bold())
                Spacer()
                if busy { ProgressView() }
                Button("Prüfen") { Task { await check() } }.disabled(busy)
            }
            Text("LiveContainer " + lc).font(.footnote).foregroundStyle(.secondary)
            ForEach(packages) { package in
                Divider()
                row(package)
            }
            ForEach(errors,id:\.self) { Text($0).font(.footnote).foregroundColor(.orange) }
            if let checked {
                Text("Zuletzt geprüft " + checked.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
            }
            Text("Originalpakete ohne Vault. Laden speichert die IPA im Verlauf. Eine Installation ersetzt keine Komponente in Vault.").font(.footnote).foregroundStyle(.secondary)
            NavigationLink("Downloads und Verlauf",destination:VaultDownloads())
        }.frame(maxWidth:.infinity,alignment:.leading).vaultPanel()
        .task { if checked == nil { await check() } }
        .sheet(item:$share) { ShareView(url:store.file($0)) }
    }

    private func row(_ package:VaultPackage) -> some View {
        let r = package.release
        return VStack(alignment:.leading,spacing:6) {
            Text(package.title).font(.headline)
            Text(r.version + " · " + ByteCountFormatter.string(fromByteCount:r.size,countStyle:.file)).font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(package.state).font(.subheadline.weight(.medium)).foregroundColor(package.state == "Aktuell" ? .secondary : .cyan)
                Spacer()
                if let item = store.downloads.first(where: { $0.digest == r.checksum }) {
                    Button("Teilen") { share = item }
                } else if store.activeID == r.id || store.queue.contains(where:{$0.1.id == r.id}) {
                    Text("Lädt …")
                } else {
                    Button("Laden") { store.enqueue(package.entry,r) }
                }
            }.buttonStyle(.bordered)
        }
    }

    @MainActor private func check() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var result = [VaultPackage]()
        var failures = [String]()
        for (side,nightly) in [(false,false),(false,true)] {
            let repo = side ? "LiveContainer/SideStore" : "LiveContainer/LiveContainer"
            let path = nightly ? "tags/nightly" : "latest"
            let label = (side ? "SideStore" : "LiveContainer") + (nightly ? " Nightly" : " Release")
            do {
                let url = URL(string:"https://api.github.com/repos/"+repo+"/releases/"+path)!
                let (data,response) = try await URLSession.shared.data(for:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:15))
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw VaultError(message:"GitHub HTTP " + String((response as? HTTPURLResponse)?.statusCode ?? 0))
                }
                let feed = try JSONDecoder().decode(VaultComponentFeed.self,from:data)
                let hash = Bundle.main.object(forInfoDictionaryKey:side ? "VaultSSHash" : "VaultLCCommit") as? String ?? ""
                let combined = !side && ss != nil && feed.assets.contains { $0.name == "LiveContainer+SideStore.ipa" }
                result.append(try feed.package(side:side,combined:combined,nightly:nightly,installed:side ? ss : lc,hash:hash))
            } catch {
                failures.append(label + " · " + error.localizedDescription)
            }
            if Task.isCancelled { return }
        }
        packages = result
        errors = failures
        checked = Date()
    }
}

private struct VaultCompare: View {
    let releases:[Release]
    @Environment(\.dismiss) private var dismiss
    @State private var first = 0
    @State private var second = 1
    var body: some View {
        Form {
            Picker("Version A",selection:$first) { ForEach(releases.indices,id:\.self) { i in Text(releases[i].version + " · " + releases[i].source).tag(i) } }
            Picker("Version B",selection:$second) { ForEach(releases.indices,id:\.self) { i in Text(releases[i].version + " · " + releases[i].source).tag(i) } }
            ForEach(0..<2) { column in
                let r = releases[column == 0 ? first : second]
                Section(r.version) {
                    VaultMetric("Quelle",value:r.source)
                    VaultMetric("Datum",value:r.date.isEmpty ? "Unbekannt" : String(r.date.prefix(10)))
                    VaultMetric("Größe",value:r.size > 0 ? ByteCountFormatter.string(fromByteCount:r.size,countStyle:.file) : "Unbekannt")
                    VaultMetric("iOS",value:r.minimum.isEmpty ? "Unbekannt" : r.minimum)
                    Text(r.notes.isEmpty ? "Keine Release-Notizen" : r.notes)
                }
            }
        }.vaultForm().navigationTitle("Versionsvergleich").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Fertig") { dismiss() } } }
    }
}

private struct VaultMetric: View {
    let label: String
    let value: String
    init(_ label: String, value: String) { self.label = label; self.value = value }
    var body: some View { HStack { Text(label); Spacer(); Text(value).foregroundStyle(.secondary) } }
}
