import SwiftUI

extension View {
    func vaultSurface() -> some View {
        self.background(LinearGradient(colors:[Color(red:0.079,green:0.084,blue:0.098),Color(white:0.043)], startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea())
    }
    func vaultPanel() -> some View {
        self.padding(16).background(.white.opacity(0.065),in:RoundedRectangle(cornerRadius:23,style:.continuous))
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
    private var title:String { tab == .updates ? "Updates" : "Vault" }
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
                        updateCenter
                    } else {
                        if tab != .updates {
                            HStack {
                                Image(systemName:"magnifyingglass")
                                TextField("App, Entwickler oder Quelle",text:$keyword).disableAutocorrection(true).textInputAutocapitalization(.never)
                                if !keyword.isEmpty { Button { keyword = "" } label: { Image(systemName:"xmark.circle.fill") } }
                            }.vaultPanel()
                        }
                        VaultRefreshBanner()
                        if store.catalog.isEmpty {
                            VStack(alignment:.leading,spacing:12) {
                                Text("Dein Katalog").font(.title2.bold())
                                Text("Wähle deine erste Quelle oder importiere ein GitHub-Projekt.").foregroundStyle(.secondary)
                                Button("Quellen entdecken") { showSources = true }.buttonStyle(.borderedProminent).foregroundColor(.black)
                            }.frame(maxWidth:.infinity,alignment:.leading).vaultPanel()
                        } else if results.isEmpty {
                            Label("Keine passenden Apps", systemImage:"magnifyingglass").vaultPanel()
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
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 12)], spacing: 12) {
            ForEach(entries) { app in VaultCatalogCard(app: app) }
        }
    }
    private func chip(_ name:String,_ selected:Bool,_ tap:@escaping () -> Void) -> some View {
        Button(name,action:tap).font(.subheadline.weight(.medium)).padding(.horizontal,14).padding(.vertical,9)
            .background(.white.opacity(selected ? 0.9 : 0.08),in:Capsule()).foregroundColor(selected ? .black : .white)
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

struct VaultRefreshBanner: View {
    var body: some View {
        Link(destination: VaultRefresh.shortcutURL) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Signaturen verlängern").font(.headline)
                    if let expiry = VaultProfile.current() {
                        Text("Vault-Profil bis " + expiry.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .padding(14)
            .background(Color(red: 0.13, green: 0.20, blue: 0.31), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Öffnet den Kurzbefehl BariStore Refresh")
    }
}

private struct VaultCatalogCard: View {
    let app: Entry
    @EnvironmentObject private var store: VaultStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            NavigationLink(destination: VaultDetail(app: app)) {
                VStack(alignment: .leading, spacing: 7) {
                    VaultIcon(entry: app, dimension: 54)
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .background(alignment: .center) {
                            VaultIcon(entry: app, dimension: 118)
                                .scaleEffect(1.7)
                                .blur(radius: 25)
                                .opacity(0.5)
                        }
                        .background(Color(red: 0.17, green: 0.24, blue: 0.38))
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                    Text(app.name).font(.headline).lineLimit(1)
                    if let release = app.releases.first {
                        Text(release.version + " · " + release.source)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            if let release = app.releases.first {
                Button(store.activeID == release.id ? "Lädt …" : "Laden") {
                    store.enqueue(app, release)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Color(red: 0.04, green: 0.09, blue: 0.17))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.09, green: 0.11, blue: 0.15), in: RoundedRectangle(cornerRadius: 17))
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

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("LiveContainer",systemImage:"square.stack.3d.up.fill").font(.title3.bold())
                Spacer()
                if busy { ProgressView() }
                Button("Prüfen") { Task { await check() } }.disabled(busy)
            }
            Text("In Vault installiert: " + lc).font(.footnote).foregroundStyle(.secondary)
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
        for nightly in [false,true] {
            let repo = "LiveContainer/LiveContainer"
            let path = nightly ? "tags/nightly" : "latest"
            let label = "LiveContainer" + (nightly ? " Nightly" : " Release")
            do {
                let url = URL(string:"https://api.github.com/repos/"+repo+"/releases/"+path)!
                let (data,response) = try await URLSession.shared.data(for:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:15))
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw VaultError(message:"GitHub HTTP " + String((response as? HTTPURLResponse)?.statusCode ?? 0))
                }
                let feed = try JSONDecoder().decode(VaultComponentFeed.self,from:data)
                let hash = Bundle.main.object(forInfoDictionaryKey:"VaultLCCommit") as? String ?? ""
                result.append(try feed.package(side:false,combined:false,nightly:nightly,installed:lc,hash:hash))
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
