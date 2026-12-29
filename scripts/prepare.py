"""Integrate Vault with the pinned, clean LiveContainer checkout before building."""
from pathlib import Path
import shutil, plistlib
root = Path("Engine")
ui = root / "LiveContainerSwiftUI"
assert ui.exists() and not (ui/"VaultKit").exists(), "Start with a clean Engine checkout"
shutil.copytree("VaultKit",ui/"VaultKit")
def patch(name, pairs):
    path = ui/name
    text = path.read_text()
    for before, after in pairs:
        assert text.count(before)==1, (name,before)
        text=text.replace(before,after)
    path.write_text(text)
patch("Utilities/Shared.swift",[("case sources\n    case apps","case sources, search, updates\n    case apps")])
p=ui/"Views/LCTabView.swift"
s=p.read_text()
s=s[:s.index('        TabView(selection:')]+'''        TabView(selection: $sharedModel.selectedTab) {
            LCAppListView()
                .tabItem { Label("Meine Apps",systemImage:"square.grid.2x2.fill") }.tag(LCTabIdentifier.apps)
            if sharedModel.multiLCStatus != 2 {
                VaultBrowse(tab:.sources)
                    .tabItem { Label("Store",systemImage:"safari.fill") }.tag(LCTabIdentifier.sources)
                VaultBrowse(tab:.updates)
                    .tabItem { Label("Updates",systemImage:"arrow.down.circle.fill") }.tag(LCTabIdentifier.updates)
                    .badge(vault.updates(sharedModel.apps).count)
            }
            LCSettingsView()
                .tabItem { Label("Einstellungen",systemImage:"gearshape.fill") }.tag(LCTabIdentifier.settings)
        }
        .modifier(VaultRoot(store:vault))
'''+s[s.index('        .downloadAlert'):]
p.write_text(s)
patch("Views/LCTabView.swift",[
    ("    @State var errorShow", "    @StateObject var vault = VaultStore()\n    @State var errorShow"),
    ('case "source":\n                sharedModel.selectedTab = .sources','''case "source":
                guard sharedModel.multiLCStatus != 2 else { return }
                sharedModel.selectedTab = .sources
                vault.incoming = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name == "url"})?.value ?? ""
                return''')])
patch("Views/Settings/LCSettingsView.swift",[
    ("            Form {\n                if sharedModel.multiLCStatus != 2 {","            Form {\n                if sharedModel.multiLCStatus != 2 {\n                    VaultOptions()"),
    ('.navigationBarTitle("lc.tabView.settings".loc)', '.vaultForm().navigationBarTitle("Einstellungen")')])
p=ui/"Views/AppList/LCAppListView.swift"
s=p.read_text()
s=s[:s.index('                LazyVStack {')]+'''                VaultLibrary(apps:filteredApps,delegate:self)

'''+s[s.index('                VStack {\n                    if LCUtils.appGroupUserDefault'):]
p.write_text(s)
patch("Views/AppList/LCAppListView.swift",[
    ("    @EnvironmentObject private var sharedModel : SharedModel",'''    @EnvironmentObject var sharedModel : SharedModel
    @EnvironmentObject var vault: VaultStore
    @StateObject var vaultConsent = YesNoHelper()
    @State var vaultReview = ""'''),
    ('.navigationTitle("lc.appList.myApps".loc)','.vaultSurface().navigationTitle("Meine Apps")'),
    ('.searchable(text: $searchContext.query)','''.searchable(text: $searchContext.query)
        .onAppear { processVault() }
        .onChange(of:vault.pending?.id) { _ in processVault() }
        .onChange(of:sharedModel.selectedTab) { _ in processVault() }
        .onChange(of:installprogressVisible) { busy in if !busy { processVault() } }
        .alert("In Vault installieren?",isPresented:$vaultConsent.show) {
            Button("Installieren") { vaultConsent.close(result:true) }
            Button("Abbrechen",role:.cancel) { vaultConsent.close(result:false) }
        } message: { Text(vaultReview) }'''),
    ('func installIpaFile(_ url:URL) async throws {','func installIpaFile(_ url:URL, vaultItem:SavedDownload? = nil) async throws {'),
    ('        var appRelativePath = ','''        guard let identifier = newAppInfo.bundleIdentifier(), identifier.range(of:"^[A-Za-z0-9_-]+([.][A-Za-z0-9_-]+)*$",options:.regularExpression) != nil else {
            throw VaultError(message:"Ungültige Bundle-ID.")
        }
        let actualKey = identifier.lowercased()
        if let item = vaultItem {
            guard let key = item.key, key == actualKey || key.hasPrefix("github:") || key.hasPrefix("name:") else {
                throw VaultError(message:"Die Bundle-ID der IPA passt nicht zum Katalog.")
            }
            if let key = item.key, let mapped = UserDefaults.standard.string(forKey:"VaultMapping."+key), mapped != actualKey {
                throw VaultError(message:"Die App-ID dieser Quelle hat sich geändert.")
            }
            let previous = sharedModel.apps.first { $0.bundleIdentifier.lowercased() == actualKey }?.appInfo.bundlePath()
            vaultReview = VaultPrivacy.review(appFolderPath,previous:previous.map { URL(fileURLWithPath:$0) },item:item,identifier:identifier)
            guard await vaultConsent.open() == true else {
                try? fm.removeItem(at:payloadPath)
                vault.queue.removeAll()
                return
            }
        }
        var appRelativePath = '''),
    ('                try fm.removeItem(at: outputFolder)','''                guard let existing = appToReplace else { throw VaultError(message:"App fehlt.") }
                if existing.uiIsLocked && !sharedModel.isHiddenAppUnlocked {
                    guard try await LCUtils.authenticateUser() else { return }
                }
                if !existing.uiIsShared && UserDefaults.standard.object(forKey:"vault.backup") as? Bool != false {
                    try VaultSnapshot.save(existing)
                }
                let old = outputFolder.deletingLastPathComponent().appendingPathComponent(".vault-"+UUID().uuidString)
                try fm.moveItem(at:outputFolder,to:old)
                rollbackURL = old'''),
    ('        var appToReplace : LCAppModel? = nil','''        var appToReplace : LCAppModel? = nil
        var rollbackURL: URL?
        var committed = false
        var movedNew = false
        defer {
            if let old = rollbackURL {
                if committed { try? fm.removeItem(at:old) }
                else {
                    if movedNew { try? fm.removeItem(at:outputFolder) }
                    do { try fm.moveItem(at:old,to:outputFolder) }
                    catch { vault.message = "Wiederherstellung fehlgeschlagen. Sicherung: " + old.lastPathComponent }
                }
            }
        }'''),
    ('        let finalNewApp = LCAppInfo(bundlePath: outputFolder.path)','        movedNew = true\n        let finalNewApp = LCAppInfo(bundlePath: outputFolder.path)'),
    ('        finalNewApp.installationDate = Date.now','''        if rollbackURL != nil && !signSuccess && !finalNewApp.dontSign {
            throw VaultError(message:signError ?? "Signierung fehlgeschlagen. Vorherige Version bleibt erhalten.")
        }
        committed = true
        if let item = vaultItem, let key = item.key {
            UserDefaults.standard.set(actualKey,forKey:"VaultMapping."+key)
            UserDefaults.standard.set(item.origin,forKey:"VaultProvider."+actualKey)
        }
        finalNewApp.installationDate = Date.now''')])
info=root/"LiveContainer/Info.plist"
data=plistlib.loads(info.read_bytes())
data["CFBundleDisplayName"]="Vault"
data["CFBundleURLTypes"][0]["CFBundleURLSchemes"]=["vault7"]
data["LSApplicationQueriesSchemes"].append("vault7")
info.write_bytes(plistlib.dumps(data))
patch('../xcconfigs/Global.xcconfig',[("= com.kdt.livecontainer$(","= de.panam.vault7$(")])
patch('Models/LCAppInfo.m',[(line,line.replace('livecontainer://','vault7://')) for line in (ui/'Models/LCAppInfo.m').read_text().splitlines() if 'livecontainer://' in line])
patch("Views/Settings/LCMultiLCManagementView.swift",[('scheme == "livecontainer"','scheme == "vault7"')])
for mode in ['AppIcon1024.png','AppIconDark1024.png','AppIconDark1024 1.png']:
    icon=Path('Native/Assets.xcassets/AppIcon.appiconset/AppIcon.png')
    if icon.exists(): shutil.copyfile(icon,root/'Resources/Assets.xcassets/AppIcon.appiconset'/mode)
# Keep launcher, extensions, widgets and primary-instance detection in sync.
for folder in ("LiveContainerSwiftUI","LiveContainer","LaunchAppExtension","ShareExtension","TweakLoader"):
    for file in (root/folder).rglob("*"):
        if file.suffix not in (".m",".swift") or "VaultKit" in file.parts: continue
        old=file.read_text()
        new=old.replace('"livecontainer"', '"vault7"').replace("livecontainer://","vault7://")
        new=new.replace('"com.kdt.livecontainer"', '"de.panam.vault7"')
        if new!=old: file.write_text(new)

for f in root.glob('Resources/*.lproj/InfoPlist.strings'):
    if not f.read_bytes().startswith(b'bplist'): continue
    values=plistlib.loads(f.read_bytes())
    values['CFBundleDisplayName']='Vault'
    values['CFBundleName']='Vault'
    f.write_bytes(plistlib.dumps(values,fmt=plistlib.FMT_BINARY))
patch('Utilities/LCUtils.m',[('Apps/com.kdt.livecontainer/App.app','Apps/de.panam.vault7/App.app')])
# Keep keychain access group names distinct from a standard LiveContainer installation.
for rel in ('LiveContainer/Tweaks/SecItem.m','LiveContainerSwiftUI/Views/Settings/LCJITLessDiagnoseView.swift','entitlements.xml','entitlements.catalyst.xml','LiveProcess/LiveProcess.entitlements'):
    p=root/rel
    p.write_text(p.read_text().replace('com.kdt.livecontainer.shared','de.panam.vault7.shared'))
patch("Views/LCTabView.swift",[('case "certificate":','case "signing":\n                sharedModel.selectedTab = .settings\n                return\n            case "refresh-signatures":\n                UIApplication.shared.open(VaultRefresh.shortcutURL)\n                return\n            case "certificate":')])
p=ui/"Views/Settings/LCSettingsView.swift"
s=p.read_text()
a=s.index("if store == .AltStore || store == .SideStore {")
b=s.index("NavigationLink {",a)
p.write_text(s[:a]+s[b:])

p = ui/"Views/AppList/LCAppListView.swift"
s = p.read_text()
start = s.index("                    if(UserDefaults.sideStoreExist()) {")
end = s.index("                    } else {", start)
close = s.index('\n                    }', end + len("                    } else {"))
p.write_text(s[:start] + '''                    Button("Hilfe", systemImage: "questionmark") {
                        helpPresent = true
                    }'''+s[close+len('\n                    }'):])
