import Cocoa
import InputMethodKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let resources = Bundle.main.resourceURL!
let lexicon = Lexicon()
let state = lexicon.directory.appendingPathComponent("Engine", isDirectory:true)
try? FileManager.default.createDirectory(at:state,withIntermediateDirectories:true)
let engineStarted = ZCStart(resources.appendingPathComponent("Rime").path,state.path)
let ranker = Ranker(db:lexicon,resources:resources)
let server = IMKServer(name:Bundle.main.object(forInfoDictionaryKey:"InputMethodConnectionName") as? String,
                       bundleIdentifier:Bundle.main.bundleIdentifier!)
let notifications = DistributedNotificationCenter.default()
let refreshed = notifications.addObserver(forName:Location.changed,object:nil,queue:.main) { _ in
    ranker.options = lexicon.options()
    ZhiciInputController.active?.settingsChanged()
}
withExtendedLifetime(server) { app.run() }
ZCStop()
