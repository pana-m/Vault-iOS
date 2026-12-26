import SwiftUI
struct ShareView: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems:[url],applicationActivities:nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
enum VaultPalette {
    static let paper = Color.black
    static let tile = Color(white:0.11)
    static let accent = Color.white
    static let wash = Color(white:0.16)
    static let onAccent = Color.black
}
struct VaultIcon: View {
    var entry: Entry
    private var fallbackColor: Color {
        let tones: [Color] = [.indigo, .teal, .blue, .purple, .brown, .pink]
        let index = entry.key.utf8.reduce(0) { ($0 * 31 + Int($1)) % tones.count }
        return tones[index].opacity(0.65)
    }
    var dimension: CGFloat = 50
    var body: some View {
        ZStack {
            fallbackColor
            Text(String(entry.name.prefix(1))).font(.system(size:dimension*0.52,weight:.medium,design:.serif)).foregroundStyle(VaultPalette.accent)
            if let url = URL(string:entry.icon), !entry.icon.isEmpty {
                AsyncImage(url:url) { phase in
                    if case .success(let image) = phase { image.resizable().scaledToFill() }
                }
            }
        }.frame(width:dimension,height:dimension).clipShape(RoundedRectangle(cornerRadius:dimension*0.25,style:.continuous)).accessibilityHidden(true)
    }
}
