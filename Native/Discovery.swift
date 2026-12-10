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
        if ["dolphinios","flycast","retroarch","provenance","ppsspp","manic emu","melonx","ignited","emulator"].contains(where:n.contains) {return .emulation}
        if ["chess","schach","minecraft","roblox","fortnite","pokemmo","subway surfers","tetris"].contains(where:n.contains) {return .games}
        if ["sidestore","livecontainer","stikdebug","ish shell"].contains(where:n.contains) || n == "utm" {return .tools}
        if ["yattee","youtube","spotify","vlc","kodi"].contains(where:n.contains) {return .media}
        return .other
    }
    var isGaming: Bool { self == .games || self == .emulation }
}
struct Cover: View {
    let title: String, caption: String
    let game: Bool
    var body: some View {
        ZStack(alignment:.bottomLeading) {
            LinearGradient(colors:game ? [Color(red:0.03,green:0.20,blue:0.23),Color(red:0.07,green:0.35,blue:0.38)] : [Color(red:0.15,green:0.08,blue:0.05),Color(red:0.39,green:0.15,blue:0.05)],startPoint:.bottomLeading,endPoint:.topTrailing)
            Canvas { ctx,size in
                let color = game ? Color(red:0.42,green:0.98,blue:0.87) : Color(red:1,green:0.54,blue:0.28)
                ctx.translateBy(x:size.width*0.86,y:size.height*0.36)
                for i in 0..<18 {
                    var c = ctx
                    c.rotate(by:.degrees(Double(i)*6-48))
                    let radius = CGFloat(i)*0.7
                    let box = CGRect(x:-83-radius,y:-34-radius,width:166+2*radius,height:68+2*radius)
                    let ring = game ? Path(roundedRect:box,cornerRadius:11) : Path(ellipseIn:box)
                    c.stroke(ring,with:.color(color.opacity(0.52+Double(i)/45)),lineWidth:1.55)
                }
            }.accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4){
                Text(title).font(.system(.largeTitle,design:.rounded).weight(.black))
                Text(caption).font(.subheadline.weight(.medium))
            }.foregroundStyle(.white).padding(20).shadow(color:.black.opacity(0.6),radius:3)
        }.frame(minHeight:155).clipShape(RoundedRectangle(cornerRadius:23,style:.continuous))
    }
}
struct CatalogScreen: View {
    @EnvironmentObject private var store: Store
    let games: Bool
    @State private var shelf: Shelf?
    @State private var search = ""
    @State private var adding = false
    @State private var byDate = false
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
                    HStack {Image(systemName:"magnifyingglass");TextField(games ? "Spiele suchen" : "Apps suchen",text:$search).autocorrectionDisabled();if !search.isEmpty {Button{search=""}label:{Image(systemName:"xmark.circle.fill")}.accessibilityLabel("Suche löschen")}}.padding(14).background(Palette.tile,in:RoundedRectangle(cornerRadius:14))
                    ScrollView(.horizontal,showsIndicators:false){HStack{chip("Alle",nil,visibleShelf);ForEach(choices,id:\.self){c in chip(c.rawValue,c,visibleShelf)}}}
                }
                HStack {Text("Deine Sammlung").font(.title2.bold());Spacer();Menu {Picker("Sortierung",selection:$byDate){Text("Name").tag(false);Text("Neueste Version").tag(true)}}label:{Image(systemName:"arrow.up.arrow.down").frame(width:44,height:44)}.accessibilityLabel("Sortieren")}
                if results.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        Text(items.isEmpty ? (games ? "Hier erscheinen Spiele und Emulatoren aus deinen Quellen." : "Füge deine erste App-Quelle hinzu.") : "Keine Treffer für diese Auswahl.").foregroundStyle(.secondary)
                        if items.isEmpty {Button("Quelle hinzufügen"){adding=true}.buttonStyle(.bordered)}
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(16).background(Palette.tile,in:RoundedRectangle(cornerRadius:14))
                }
                ForEach(results){a in NavigationLink{Detail(key:a.id,fallback:a)}label:{AppRow(entry:a).padding(.horizontal,12).background(Palette.tile,in:RoundedRectangle(cornerRadius:16))}.buttonStyle(.plain)}
                if games {NavigationLink {ChartsScreen(initialGames:true)}label:{Label("Deutsche Spielecharts",systemImage:"chart.line.uptrend.xyaxis")}.padding(.vertical,8)}
            }.padding(.horizontal,18).padding(.bottom)
        }.background(Palette.paper.ignoresSafeArea()).navigationTitle("Vault").navigationBarTitleDisplayMode(.inline)
        .toolbar {ToolbarItem(placement:.navigationBarTrailing){Button{adding=true}label:{Image(systemName:"plus.circle.fill")}.accessibilityLabel("Quelle hinzufügen")}}
        .sheet(isPresented:$adding){AddSource().environmentObject(store)}.refreshable{await store.refreshAll()}
    }
    func chip(_ title:String,_ value:Shelf?,_ current:Shelf?) -> some View {
        Button{ shelf=value }label:{Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal,14).padding(.vertical,8).foregroundStyle(current == value ? Palette.onAccent : Color.primary).background(current == value ? Palette.accent : Palette.tile,in:Capsule())}
    }
}
