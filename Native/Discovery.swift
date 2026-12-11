import SwiftUI

enum Shelf: String, CaseIterable {
    case games = "Spiele", emulation = "Emulatoren", media = "Medien", tools = "Tools", learning = "Lernen", social = "Social", other = "Weitere"
    static func classify(_ entry: Entry) -> Shelf {
        let genre = (entry.genre ?? "").lowercased()
        let tags: [(Shelf,[String])] = [
            (.emulation,["emulat"]),(.games,["games","game","spiel","arcade","puzzle","adventure","action","racing","strategy","simulation","role-playing","casual","6014"]),
            (.media,["video","music","musik","foto","photo","media","entertainment","audi"]),(.tools,["utilit","tool","werkzeug","dienstprogramm","productivity","entwickler","developer"]),
            (.learning,["bildung","learn","educat","referen","book"]),(.social,["social","sozial","messag","kommunikation"])
        ]
        for (shelf,words) in tags where words.contains(where:genre.contains) {return shelf}
        let n = entry.name.lowercased()
        if ["dolphinios","flycast","retroarch","provenance","ppsspp","manic emu","melonx","ignited","emulator","inds"].contains(where:n.contains) {return .emulation}
        if ["chess","schach","minecraft","roblox","fortnite","geode","pokemmo","subway surfers","tetris"].contains(where:n.contains) {return .games}
        if ["sidestore","livecontainer","stikdebug","ish shell"].contains(where:n.contains) || n == "utm" {return .tools}
        if ["yattee","youtube","spotify","vlc","kodi"].contains(where:n.contains) {return .media}
        return .other
    }
    var isGaming: Bool { self == .games || self == .emulation }
}
struct CatalogScreen: View {
    @EnvironmentObject private var store: Store
    let games: Bool
    @State private var shelf: Shelf?
    @State private var search = ""
    @State private var adding = false
    @State private var byDate = false
    @AppStorage("vault.compactGrid") private var grid = true
    var body: some View {
        let items = store.catalog.filter{Shelf.classify($0).isGaming == games}
        let choices = Shelf.allCases.filter{ candidate in items.contains{Shelf.classify($0) == candidate} }
        let visibleShelf = shelf.flatMap{choices.contains($0) ? $0 : nil}
        let q = search.trimmingCharacters(in:.whitespacesAndNewlines)
        let filtered = items.filter{ a in
            (visibleShelf == nil || Shelf.classify(a) == visibleShelf) && (q.isEmpty || ([a.name,a.developer,a.key] + a.releases.map(\.source)).joined(separator:" ").localizedCaseInsensitiveContains(q))
        }
        let results = byDate ? filtered.sorted{($0.releases.map(\.date).max() ?? "") > ($1.releases.map(\.date).max() ?? "")} : filtered
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16){
                Cover(title:games ? "Spiele" : "Apps",caption:"\(items.count) in deinem Katalog",game:games)
                if !items.isEmpty {
                    HStack {Image(systemName:"magnifyingglass");TextField(games ? "Spiele suchen" : "Apps suchen",text:$search).autocorrectionDisabled();if !search.isEmpty {Button{search=""}label:{Image(systemName:"xmark.circle.fill")}.accessibilityLabel("Suche löschen")}}.padding(14).vaultGlass(14)
                    ScrollView(.horizontal,showsIndicators:false){HStack{chip("Alle",nil,visibleShelf);ForEach(choices,id:\.self){c in chip(c.rawValue,c,visibleShelf)}}}
                }
                HStack {Text("Deine Sammlung").font(.title2.bold());Spacer();Button{grid.toggle()}label:{Image(systemName:grid ? "list.bullet":"square.grid.2x2").frame(width:44,height:44).vaultGlass(22,true)}.accessibilityLabel("Ansicht wechseln");Menu {Picker("Sortierung",selection:$byDate){Text("Name").tag(false);Text("Neueste Version").tag(true)}}label:{Image(systemName:"arrow.up.arrow.down").frame(width:44,height:44)}.accessibilityLabel("Sortieren")}
                if results.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        Text(items.isEmpty ? (games ? "Hier erscheinen Spiele und Emulatoren aus deinen Quellen." : "Füge deine erste App-Quelle hinzu.") : "Keine Treffer für diese Auswahl.").foregroundStyle(.secondary)
                        if items.isEmpty {Button("Quelle hinzufügen"){adding=true}.buttonStyle(.bordered)}
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(16).vaultGlass(14)
                }
                if grid {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:135),spacing:12)],alignment:.leading,spacing:12){
                        ForEach(results){a in
                            NavigationLink{Detail(key:a.id,fallback:a)}label:{
                                VStack(alignment:.leading,spacing:10){
                                    HStack{AppIcon(entry:a,dimension:44);Spacer();if store.favorites.contains(a.id){Image(systemName:"heart.fill").font(.caption)}}
                                    Text(a.name).font(.headline).lineLimit(2)
                                    Text(a.releases.first?.source ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.padding(14).frame(maxWidth:.infinity,minHeight:132,alignment:.topLeading).vaultGlass(20)
                            }.buttonStyle(.plain).contextMenu{favorite(a)}
                        }
                    }
                } else {
                    ForEach(results){a in
                        NavigationLink{Detail(key:a.id,fallback:a)}label:{AppRow(entry:a)}.buttonStyle(.plain).contextMenu{favorite(a)}
                        Divider()
                    }
                }
                if games {NavigationLink {ChartsScreen(initialGames:true)}label:{Label("Angesagte Spiele aus deinen Quellen",systemImage:"chart.line.uptrend.xyaxis")}.padding(.vertical,8)}
            }.padding(.horizontal,18).padding(.bottom)
        }.background(StudioBackdrop()).navigationTitle("Vault").navigationBarTitleDisplayMode(.inline)
        .toolbar {ToolbarItem(placement:.navigationBarTrailing){Button{adding=true}label:{Image(systemName:"plus.circle.fill")}.accessibilityLabel("Quelle hinzufügen")}}
        .sheet(isPresented:$adding){AddSource().environmentObject(store)}.refreshable{await store.refreshAll()}
    }
    func favorite(_ entry:Entry) -> some View {
        Button(store.favorites.contains(entry.id) ? "Aus Favoriten entfernen":"Als Favorit merken"){store.toggleFavorite(entry.id)}
    }
    func chip(_ title:String,_ value:Shelf?,_ current:Shelf?) -> some View {
        Button{ shelf=value }label:{Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal,14).padding(.vertical,8).foregroundStyle(current == value ? Palette.onAccent : Color.primary).background(current == value ? Color.white : Color.clear,in:Capsule()).vaultGlass(22,true)}
    }
}
