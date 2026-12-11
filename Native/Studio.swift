import SwiftUI

struct StudioBackdrop: View {
    var body: some View {
        LinearGradient(colors:[Color(white:0.14),Color(white:0.035),.black],startPoint:.topTrailing,endPoint:.center).ignoresSafeArea()
    }
}
private struct GlassPanel: ViewModifier {
    let radius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) var reduce
    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        if reduce {content.background(Color(white:0.15),in:shape)}
        else if #available(iOS 26.0,*) {content.glassEffect(.regular.interactive(interactive),in:shape)}
        else {content.background(.ultraThinMaterial,in:shape).overlay(shape.strokeBorder(.white.opacity(0.16),lineWidth:0.7))}
    }
}
extension View {
    func vaultGlass(_ radius:CGFloat = 18,_ interactive:Bool = false) -> some View {
        modifier(GlassPanel(radius:radius,interactive:interactive))
    }
}
struct Cover: View {
    let title: String, caption: String
    let game: Bool
    var body: some View {
        ZStack(alignment:.bottomLeading){
            GeometryReader { geo in
                let diameter = min(geo.size.width*0.49,176)
                ZStack {
                    Circle().fill(RadialGradient(colors:[.white,Color(white:0.56),Color(white:0.13),.black],center:UnitPoint(x:0.24,y:0.19),startRadius:0,endRadius:diameter*0.87))
                    ForEach(0..<4) { i in
                        Ellipse().stroke(LinearGradient(colors:[.white.opacity(0.85),.clear,.white.opacity(0.44)],startPoint:.top,endPoint:.bottom),lineWidth:1)
                            .frame(width:diameter*1.38,height:diameter*CGFloat(0.26+Double(i)*0.11)).rotationEffect(.degrees(game ? -48 : -24))
                    }
                }.frame(width:diameter,height:diameter).position(x:geo.size.width*0.86,y:geo.size.height*0.39)
            }.accessibilityHidden(true)
            VStack(alignment:.leading,spacing:6){
                Text(title).font(.system(size:44,weight:.semibold,design:.serif)).tracking(-2)
                Text(caption).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }.padding(.bottom,12)
        }.frame(minHeight:155).clipped()
    }
}
struct SourceDiscovery: View {
    @EnvironmentObject private var store: Store
    struct Suggestion: Identifiable {
        let name: String, summary: String, url: String
        var id: String {url}
    }
    let suggestions = [
        Suggestion(name:"Enmity",summary:"Discord mit Themes und Plugins",url:"https://enmity-mod.github.io/repo/altstore.json"),
        Suggestion(name:"Geode",summary:"Mod-Loader für Geometry Dash",url:"https://ios-repo.geode-sdk.org/altsource/main.json"),
        Suggestion(name:"iNDS",summary:"Nintendo-DS-Emulator für iOS",url:"https://github.com/iNDS-Team/iNDS"),
        Suggestion(name:"iTorrent",summary:"Nativer BitTorrent-Client für iOS",url:"https://github.com/XITRIX/iTorrent"),
        Suggestion(name:"iSH",summary:"Linux-Shell direkt auf dem iPhone",url:"https://ish.app/altstore.json")
    ]
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16){
                ForEach(suggestions){s in
                    let added = store.sources.first(where:{$0.url.trimmingCharacters(in:CharacterSet(charactersIn:"/")) == s.url})
                    VStack(alignment:.leading,spacing:8){
                        HStack{Text(s.name).font(.title3.bold());Spacer()
                            if let existing=added {
                                if store.busy.contains(existing.id){ProgressView()}
                                else if existing.error != nil {Button("Erneut laden"){Task{await store.refresh(existing.id)}}}
                                else {Image(systemName:"checkmark.circle.fill").accessibilityLabel("Hinzugefügt")}
                            } else {Button{Task{_ = await store.add(s.url,beta:false)}}label:{Image(systemName:"plus").frame(width:42,height:42).vaultGlass(21,true)}.accessibilityLabel(s.name + " hinzufügen")}
                        }
                        Text(s.summary).font(.subheadline)
                        Text(added?.error ?? s.url).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }.padding(16).vaultGlass()
                }
            }.padding(18)
        }.background(StudioBackdrop()).navigationTitle("Quellen entdecken")
    }
}
