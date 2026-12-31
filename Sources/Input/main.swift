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
let publicWords = CloudUpdater(ranker)
publicWords.configure()
let requested = notifications.addObserver(forName:CloudWords.refresh,object:nil,queue:.main) { _ in
    publicWords.refresh(force:true)
}
let refreshed = notifications.addObserver(forName:Location.changed,object:nil,queue:.main) { _ in
    lexicon.invalidateLinks()
    ranker.options = lexicon.options()
    publicWords.configure()
    EigenTypeInputController.active?.settingsChanged()
}
// Use a separate connection and spelling index so maintenance never occupies
// the key-event loop. Only the fact that the dictionary changed is broadcast.
if !ranker.options.privateMode && ranker.options.learning {
    DispatchQueue.global(qos:.utility).async {
        let storage = Lexicon()
        let checker = SpellingAid(resources)
        if checker.cleanPastInput(storage) > 0 {
            DispatchQueue.main.async {
                lexicon.invalidateLinks()
                DistributedNotificationCenter.default().postNotificationName(Location.changed,
                    object:nil,userInfo:nil,deliverImmediately:true)
            }
        }
    }
}
withExtendedLifetime(server) { app.run() }
ZCStop()
