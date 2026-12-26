import AppKit
import Carbon

enum Installer {
    static let bundle = "com.ymny722.inputmethod.Zhici"
    static let mode = bundle + ".Hans"
    static let centerID = "com.ymny722.zhici.center"
    enum Status { case missing, registered, ready, selected }
    struct Issue: LocalizedError {
        let errorDescription: String?
        init(_ message:String) { errorDescription = message }
    }
    static func property(_ source:TISInputSource,_ key:CFString) -> AnyObject? {
        guard let p = TISGetInputSourceProperty(source,key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
    }
    static func source(_ id:String) -> TISInputSource? {
        let query = [kTISPropertyBundleID as String:bundle] as CFDictionary
        guard let items = TISCreateInputSourceList(query,true)?.takeRetainedValue() as? [TISInputSource] else { return nil }
        return items.first { src in
            if id == bundle { return property(src,kTISPropertyInputSourceID) as? String == bundle }
            return property(src,kTISPropertyInputModeID) as? String == id ||
                property(src,kTISPropertyInputSourceIsSelectCapable) as? Bool == true
        }
    }
    static func enabled(_ item:TISInputSource) -> Bool {
        property(item,kTISPropertyInputSourceIsEnabled) as? Bool == true
    }
    static func status() -> Status {
        guard FileManager.default.fileExists(atPath:Location.input.path) else { return .missing }
        guard let parent = source(bundle), enabled(parent), let item = source(mode), enabled(item) else { return .registered }
        return (property(item,kTISPropertyInputSourceIsSelected) as? Bool == true) ? .selected:.ready
    }
    static func keyboard() {
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
    static func select() -> Bool {
        guard let item = source(mode), enabled(item) else { return false }
        return TISSelectInputSource(item) == noErr
    }
    static func enable() throws {
        let registered = TISRegisterInputSource(Location.input as CFURL)
        guard let parent = source(bundle) else {
            throw Issue("已复制输入法。系统尚未识别它（\(registered)），请注销后重新登录。")
        }
        if !enabled(parent) { _ = TISEnableInputSource(parent) }
        if let child = source(mode), !enabled(child) { _ = TISEnableInputSource(child) }
        // The operating system publishes the enabled state asynchronously.
    }
    static func checkID(_ path:URL,_ id:String) throws {
        guard Bundle(url:path)?.bundleIdentifier == id else { throw Issue("同名位置已有其他文件，已保留原文件。") }
    }

    @discardableResult
    static func install(_ archive:URL, copyCenter: Bool = false) throws -> Bool {
        if status() == .selected { throw Issue("请先切换到 ABC 或苹果拼音，再更新 EigenType。") }
        let source = copyCenter ? Bundle.main.bundleURL : nil
        let saved = try installFiles(archive,center:source,at:Location.current) {
            try stop()
        }
        try enable()
        // Registration alone does not start an InputMethodKit server.
        let launch = NSWorkspace.OpenConfiguration()
        launch.activates = false
        launch.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at:Location.input,configuration:launch)
        return saved
    }

    // Keep file replacement independent of system registration. Only the
    // two application bundles are replaced, never the live user database.
    static func installFiles(_ archive:URL, center:URL?, at paths:UserLocations,
                             stopPrevious:() throws -> Void) throws -> Bool {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("EigenType-" + UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:temp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:temp) }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath:"/usr/bin/ditto")
        proc.arguments = ["-x","-k",archive.path,temp.path]
        try proc.run(); proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { throw Issue("未能展开安装包。") }
        try fm.createDirectory(at:paths.input.deletingLastPathComponent(),withIntermediateDirectories:true)
        let next = temp.appendingPathComponent("EigenTypeInput.app")
        try checkID(next,bundle)
        let replacing = fm.fileExists(atPath:paths.input.path)
        if replacing { try checkID(paths.input,bundle) }
        var staged:URL?
        if let center, center.standardizedFileURL != paths.center.standardizedFileURL {
            let url = temp.appendingPathComponent("EigenType.app")
            try checkID(center,centerID)
            if fm.fileExists(atPath:paths.center.path) { try checkID(paths.center,centerID) }
            try fm.copyItem(at:center,to:url)
            staged = url
        }
        let backups = MemoryBackups(directory:paths.root)
        let saved:Bool
        do {
            saved = try backups.saveBeforeInstall() != nil
        } catch {
            throw Issue("升级前备份未完成，已保留原有程序和词库。\n" + error.localizedDescription)
        }
        if replacing { try stopPrevious() }
        if let staged { try installCenter(staged,at:paths.center) }
        try replace(next,at:paths.input,id:bundle)
        if saved { try? backups.keepRecent() }
        return saved
    }
    private static func installCenter(_ staged:URL,at target:URL) throws {
        let fm = FileManager.default
        let folder = target.deletingLastPathComponent()
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        // Upgrade only our previous settings app, matched by its bundle identity.
        if !fm.fileExists(atPath:target.path),
           let previous = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).first(where: { url in
               guard url.pathExtension == "app", let old = Bundle(url:url) else { return false }
               return old.bundleIdentifier == centerID && old.executableURL?.lastPathComponent == "ZhiciCenter"
           }) {
            try fm.moveItem(at:previous,to:target)
        }
        try replace(staged,at:target,id:centerID)
    }
    private static func replace(_ next:URL,at destination:URL,id:String) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath:destination.path) {
            try checkID(destination,id)
            _ = try fm.replaceItemAt(destination,withItemAt:next,backupItemName:nil,options:.usingNewMetadataOnly)
        } else { try fm.moveItem(at:next,to:destination) }
    }
    private static func stop() throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier:bundle)
        for proc in running { proc.terminate() }
        let deadline = Date(timeIntervalSinceNow:2)
        while running.contains(where: { !$0.isTerminated }) && Date() < deadline {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))
        }
        if running.contains(where:{ !$0.isTerminated }) {
            throw Issue("旧版输入法仍在运行。请先切换输入法，稍后重试。")
        }
    }
    static func uninstall() throws {
        try checkID(Location.input,bundle)
        guard status() != .selected else { throw Issue("请先切换到其他输入法，再移除 EigenType。") }
        if let child = source(mode), enabled(child) { _ = TISDisableInputSource(child) }
        if let parent = source(bundle), enabled(parent) { _ = TISDisableInputSource(parent) }
        try stop()
        try FileManager.default.trashItem(at:Location.input,resultingItemURL:nil)
    }
}
