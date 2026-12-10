import SwiftUI

struct ChartItem: Codable, Identifiable {
    let id: String, name: String
    var artist: String = ""
    var bundle: String = ""
    var artwork: String = ""
    var url: URL { URL(string:"https://apps.apple.com/de/app/id"+id)! }
}
struct ChartPage: Codable {
    var items: [ChartItem]
    var date: Date
    static func initial(_ games: Bool) -> Self {
        let rows = games ? [("6831317859","Tidy Room!"),("329218549","Schach – Spielen und Lernen"),("6752672568","Block Out!"),("1623318294","Gossip Harbor"),("6829605223","Tidy House")] : [("6760173601","Muse von Meta"),("6737608605","AOK Ident"),("1331065474","Nect Wallet"),("6473753684","Claude by Anthropic"),("1223471316","Shop")]
        return ChartPage(items:rows.map{ChartItem(id:$0.0,name:$0.1)},date:ISO8601DateFormatter().date(from:"2026-12-10T09:00:00Z")!)
    }
}
enum ChartFeed {
    static func load(_ games: Bool) async throws -> ChartPage {
        typealias Obj = [String:Any]
        let suffix = games ? "/genre=6014" : ""
        let url = URL(string:"https://itunes.apple.com/de/rss/topfreeapplications/limit=25"+suffix+"/json")!
        let (data,response) = try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:15))
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with:data) as? Obj, let feed = obj["feed"] as? Obj, let entries = feed["entry"] as? [Obj] else {throw URLError(.cannotParseResponse)}
        var seen = Set<String>()
        let items: [ChartItem] = entries.compactMap { row in
            let attrs = (row["id"] as? Obj)?["attributes"] as? Obj
            guard let id = attrs?["im:id"] as? String, !id.isEmpty, id.allSatisfy(\.isNumber),seen.insert(id).inserted,
                  let name = (row["im:name"] as? Obj)?["label"] as? String else { return nil }
            return ChartItem(id:id,name:name,artist:(row["im:artist"] as? Obj)?["label"] as? String ?? "",bundle:attrs?["im:bundleId"] as? String ?? "",artwork:(row["im:image"] as? [Obj])?.last?["label"] as? String ?? "")
        }
        guard !items.isEmpty else {throw URLError(.zeroByteResource)}
        return ChartPage(items:items,date:Date())
    }
}
struct ChartsScreen: View {
    @EnvironmentObject private var store: Store
    @State private var games: Bool
    @State private var pages = [Bool:ChartPage]()
    @State private var unavailable = Set<Bool>()
    init(initialGames:Bool = false){_games=State(initialValue:initialGames)}
    func key(_ g:Bool)->String { "vault.apple.de.chart."+(g ? "games":"all") }
    @MainActor func update(_ g:Bool) async {
        if let d = UserDefaults.standard.data(forKey:key(g)), let cached = try? JSONDecoder().decode(ChartPage.self,from:d) {pages[g]=cached}
        do {
            let fresh = try await ChartFeed.load(g)
            try Task.checkCancellation()
            pages[g]=fresh;unavailable.remove(g)
            if let d=try? JSONEncoder().encode(fresh){UserDefaults.standard.set(d,forKey:key(g))}
        } catch {if !Task.isCancelled {unavailable.insert(g)}}
    }
    var body: some View {
        let page = pages[games] ?? ChartPage.initial(games)
        ScrollView {
            LazyVStack(alignment:.leading,spacing:14){
                Cover(title:"Angesagt",caption:"Kostenlose iPhone-Charts · Deutschland",game:games)
                Picker("Chart",selection:$games){Text("Gesamtcharts").tag(false);Text("Spiele").tag(true)}.pickerStyle(.segmented)
                HStack{Text("Top \(page.items.count)").font(.title2.bold());Spacer();Text(page.date,format:.dateTime.day().month(.abbreviated).year()).font(.caption).foregroundStyle(.secondary)}
                if unavailable.contains(games){Text("Aktualisierung nicht verfügbar. Du siehst den gespeicherten Stand.").font(.caption).foregroundStyle(.secondary)}
                ForEach(Array(page.items.enumerated()),id:\.element.id){pair in
                    let item=pair.element
                    let match=store.catalog.first{!item.bundle.isEmpty && $0.key == item.bundle.lowercased()}
                    HStack(spacing:12){
                        Text(String(format:"%02d",pair.offset+1)).font(.system(.title3,design:.monospaced).weight(.bold)).foregroundStyle(Palette.accent)
                        if let u=URL(string:item.artwork), u.scheme == "https" {AsyncImage(url:u){img in img.resizable().scaledToFill()}placeholder:{Palette.wash}.frame(width:40,height:40).clipShape(RoundedRectangle(cornerRadius:10))}
                        VStack(alignment:.leading,spacing:3){Text(item.name).font(.headline);if !item.artist.isEmpty {Text(item.artist).font(.caption).foregroundStyle(.secondary)}
                            if let a=match {NavigationLink("In deinem Vault-Katalog"){Detail(key:a.id,fallback:a)}.font(.caption)}
                        }
                        Spacer()
                        Link(destination:item.url){Image(systemName:"arrow.up.right").frame(width:44,height:44)}.accessibilityLabel("\(item.name) im App Store")
                    }.padding(.leading,12).padding(.vertical,8).background(Palette.tile,in:RoundedRectangle(cornerRadius:14))
                }
                Link("Charts im App Store öffnen",destination:URL(string:"https://apps.apple.com/de/iphone/charts/"+(games ? "6014":"36")+"?chart=top-free")!).font(.footnote)
            }.padding(.horizontal,18).padding(.bottom)
        }.background(Palette.paper.ignoresSafeArea()).navigationTitle("Vault").navigationBarTitleDisplayMode(.inline).task(id:games){await update(games)}.refreshable{await update(games)}
    }
}
