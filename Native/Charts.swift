import SwiftUI

struct Pulse: Identifiable {
    let entry: Entry
    let sources: Int
    let updates: Int
    let latest: String
    var id: String {entry.id}

    static func rank(_ entries: [Entry], now: Date = Date()) -> [Pulse] {
        let calendar = Calendar(identifier:.gregorian)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT:0)
        formatter.dateFormat = "yyyy-MM-dd"
        let end = formatter.string(from:now)
        let start = formatter.string(from:calendar.date(byAdding:.day,value:-29,to:now) ?? now)
        let ranked = entries.map { entry -> Pulse in
            var recent = Set<String>()
            var latest = ""
            for release in entry.releases {
                let date = String(release.date.prefix(10))
                guard date.count == 10, date <= end, date.range(of:#"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#,options:.regularExpression) != nil else {continue}
                latest = max(latest,date)
                if date >= start { recent.insert(release.version) }
            }
            return Pulse(entry:entry,sources:Set(entry.releases.map(\.sourceID)).count,updates:recent.count,latest:latest)
        }
        return ranked.sorted { a,b in
            if a.updates != b.updates {return a.updates > b.updates}
            if a.sources != b.sources {return a.sources > b.sources}
            if a.latest != b.latest {return a.latest > b.latest}
            return a.id < b.id
        }
    }
}
struct ChartsScreen: View {
    @EnvironmentObject private var store: Store
    @State private var section: Int
    @State private var onlyFavorites = false
    init(initialGames:Bool = false){_section=State(initialValue:initialGames ? 2 : 0)}
    var body: some View {
        let rows = store.pulse.filter { row in
            let gaming = Shelf.classify(row.entry).isGaming
            return (section == 0 || (section == 2) == gaming) && (!onlyFavorites || store.favorites.contains(row.id))
        }.prefix(50)
        ScrollView {
            LazyVStack(alignment:.leading,spacing:15){
                Cover(title:"Angesagt",caption:"Aktivität in deinen Quellen",game:false)
                Picker("Auswahl",selection:$section){Text("Alle").tag(0);Text("Apps").tag(1);Text("Spiele").tag(2)}.pickerStyle(.segmented)
                HStack {
                    Text("Quellen-Ranking").font(.title2.bold())
                    Spacer()
                    Button {onlyFavorites.toggle()} label:{Image(systemName:onlyFavorites ? "heart.fill":"heart").frame(width:44,height:44).vaultGlass(22,true)}.accessibilityLabel("Nur Favoriten").accessibilityValue(onlyFavorites ? "Ein":"Aus")
                }
                Text("Zuerst zählen unterschiedliche Versionen der letzten 30 Tage, danach die Anzahl aktiver Quellen und das jüngste Release.").font(.footnote).foregroundStyle(.secondary)
                if rows.isEmpty {Text(onlyFavorites ? "Keine passenden Favoriten." : "Hier erscheinen passende Apps aus deinen aktivierten Quellen.").padding(.vertical)}
                ForEach(Array(rows.enumerated()),id:\.element.id){pair in
                    let row = pair.element
                    NavigationLink {Detail(key:row.id,fallback:row.entry)} label:{
                        HStack(spacing:12){
                            Text(String(format:"%02d",pair.offset+1)).font(.system(.title2,design:.monospaced).weight(.light)).foregroundStyle(.secondary)
                            AppIcon(entry:row.entry,dimension:44)
                            VStack(alignment:.leading,spacing:4){
                                Text(row.entry.name).font(.headline)
                                Text("\(row.updates) Updates · \(row.sources) " + (row.sources == 1 ? "Quelle":"Quellen")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer();Image(systemName:"chevron.right").font(.caption)
                        }.padding(.vertical,8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
            }.padding(18)
        }.background(StudioBackdrop()).navigationTitle("Vault").navigationBarTitleDisplayMode(.inline).refreshable{await store.refreshAll()}
    }
}
