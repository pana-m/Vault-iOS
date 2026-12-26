import Foundation
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? fm.removeItem(at:root) }
enum LCPath {
 static let bundlePath = root.appendingPathComponent("Apps")
 static let dataPath = root.appendingPathComponent("Data")
}
struct LCAppInfo {
 let relativeBundlePath:String?="Test.app"
 func bundlePath()->String? {LCPath.bundlePath.appendingPathComponent("Test.app").path}
}
struct Profile {
 var isShared = false
 var storageBookMark:Data? = nil
 var folderName = "demo"
 var containerURL:URL { LCPath.dataPath.appendingPathComponent(folderName) }
}
struct LCAppModel {
 let appInfo = LCAppInfo()
 var isAppRunning = false
 var uiIsShared = false
 let bundleIdentifier="org.test"
 var uiContainers=[Profile()]
}
enum MultitaskManager { static func isUsing(container:String)->Bool {false} }
enum LCSharedUtils { static func getContainerUsingLCScheme(withFolderName:String)->String? { nil } }
var app=LCAppModel()
let paths=[URL(fileURLWithPath:app.appInfo.bundlePath()!),app.uiContainers[0].containerURL]
func fill(_ value:String)throws {
 for path in paths {
  try fm.createDirectory(at:path,withIntermediateDirectories:true)
  try Data(value.utf8).write(to:path.appendingPathComponent("data"))
 }
}
func verify(_ value:String)throws {
 for path in paths { let data=try Data(contentsOf:path.appendingPathComponent("data")); precondition(data==Data(value.utf8)) }
}
try fill("v1")
try VaultSnapshot.save(app)
try fill("v2")
try VaultSnapshot.restore(app)
try verify("v1")
print("Local app + profile restore passed")
app.uiContainers.append(Profile(folderName:"changed"))
do { try VaultSnapshot.restore(app); fatalError() } catch is VaultError { print("Profile change blocked") }
app.uiContainers.removeLast()
app.isAppRunning=true
do { try VaultSnapshot.save(app);fatalError() } catch is VaultError {print("Running app blocked")}
app.isAppRunning=false
try fill("v3")
try VaultSnapshot.save(app); try fill("v4"); try VaultSnapshot.restore(app); try verify("v3");print("Repeat backup passed")
