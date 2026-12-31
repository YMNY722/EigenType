import SwiftUI
import UniformTypeIdentifiers

enum SectionID: String, CaseIterable, Identifiable {
    case general = "输入与设置", panel = "候选栏动画", vocabulary = "个人词库", passage = "从文字学习", help = "使用帮助"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: return "keyboard"
        case .panel: return "rectangle.on.rectangle.angled"
        case .vocabulary: return "character.book.closed"
        case .passage: return "text.badge.plus"
        case .help: return "questionmark.circle"
        }
    }
}

@MainActor final class Center: ObservableObject {
    let db = Lexicon()
    private let backups = MemoryBackups()
    @Published var snapshots = [MemoryBackups.Snapshot]()
    @Published var section: SectionID = CommandLine.arguments.contains("--preview-panel") ? .panel : .general
    @Published var status: Installer.Status = .missing
    @Published var options = Options()
    @Published var cloudStatus = ""
    @Published var search = ""
    @Published var filter = -1
    @Published var items = [Word]()
    @Published var retired = [Lexicon.Retired]()
    @Published var total = 0
    @Published var terms = 0
    @Published var notice = ""
    @Published var busy = false
    @Published var error = ""
    @Published var showEditor = false
    @Published var editing: Word? = nil

    @Published var passage = "" {
        didSet { if oldValue != passage { fragments = []; chosen = []; analyzed = false } }
    }
    @Published var fragments: [Fragment] = []
    @Published var chosen = Set<String>()
    @Published var analyzed = false

    func analyze() {
        guard !options.privateMode else { return }
        notice = ""
        fragments = Passage.extract(String(passage.prefix(16000)),explicit:true)
        chosen = Set(fragments.map(\.id))
        analyzed = true
        if passage.count > 16000 || fragments.count >= 100 {
            notice = "当前只分析前 16000 字，最多展示约 100 个片段。长内容可以分批粘贴。"
        }
    }
    func saveFragments(full:Bool) {
        guard !db.options().privateMode else { passage = ""; return }
        let selected = fragments.filter { chosen.contains($0.id) }
        let saved = db.remember(selected,onlyNew:true)
        let line = passage.trimmingCharacters(in:.whitespacesAndNewlines)
        if full && !line.isEmpty && db.get(line) == nil { db.add(line,code:"",pinned:false) }
        if let reason = db.error { error = reason; return }
        passage = ""
        search = ""; filter = -1
        notify()
        section = .vocabulary
        notice = full ? "已记住所选内容和原文短语。" : "已学习 \(saved) 个词语和表达。原有词条不会重复添加。"
    }
    var installed:Bool { status != .missing }
    var ready:Bool { status == .selected || status == .ready }
    var statusText:String {
        switch status {
        case .missing: return "尚未安装"
        case .registered: return "待启用"
        case .ready: return "已启用"
        case .selected: return "正在使用"
        }
    }
    var needsUpdate: Bool {
        guard installed, let info = NSDictionary(contentsOf:Location.input.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Installer.bundle,
              let present = info["CFBundleVersion"] as? String,
              let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String else { return false }
        return present.compare(current,options:.numeric) == .orderedAscending
    }
    var actionText: String {
        if busy { return "正在安装…" }
        if needsUpdate { return "更新到 \(Location.build)" }
        switch status {
        case .missing: return "安装到这台 Mac"
        case .registered: return "启用输入法"
        case .ready: return "切换到 EigenType"
        case .selected: return "正在使用"
        }
    }
    func refresh() {
        status = Installer.status()
        let previouslyOn = options.cloudWords && !options.privateMode
        options = db.options()
        if options.cloudWords && !options.privateMode {
            if !previouslyOn || cloudStatus.isEmpty { cloudStatus = CloudWords.read().status }
        } else { cloudStatus = "" }
        if section == .help {
            do { snapshots = try backups.snapshots() }
            catch { self.error = error.localizedDescription }
        }
        if options.privateMode && !passage.isEmpty { passage = "" }
        if let reason = db.error { error = reason }
        reload()
    }
    func reload() {
        items = db.browse(search,filter:filter)
        retired = options.privateMode ? [] : db.retired()
        (total,terms) = db.counts()
    }
    func notify() {
        DistributedNotificationCenter.default().postNotificationName(Location.changed,
            object:nil, userInfo:nil, deliverImmediately:true)
        reload()
    }
    func updateCloudWords() {
        guard options.cloudWords, !options.privateMode else { return }
        cloudStatus = "正在获取公开词表…"
        DistributedNotificationCenter.default().postNotificationName(CloudWords.refresh,
            object:nil,userInfo:nil,deliverImmediately:true)
    }
    func recover(_ snapshot:MemoryBackups.Snapshot) {
        do {
            let changes = try backups.recover(snapshot)
            if changes > 0 {
                db.invalidateLinks()
                refresh()
                notify()
            }
            notice = changes > 0 ? "已补回缺失的记忆，当前词条和设置已保留。" : "没有需要补回的记忆。"
        } catch { self.error = "未能补回记忆。\n" + error.localizedDescription }
    }
    func deleteBackups(clearMemory:Bool = false) {
        do {
            try backups.removeAll()
            snapshots.removeAll()
            if clearMemory {
                guard db.clear() else { error = db.error ?? "个人词库正在使用，请稍后再试。"; return }
                notify()
            }
            notice = clearMemory ? "已清空记忆和升级备份。" : "已删除升级备份，当前记忆已保留。"
        } catch { self.error = error.localizedDescription }
    }
    func bind(_ key:String, _ path: WritableKeyPath<Options,Bool>) -> Binding<Bool> {
        Binding(get:{ self.options[keyPath:path] },set:{ on in
            self.options[keyPath:path] = on; self.db.set(key,on); if self.options.privateMode { self.passage = "" }; self.notify()
        })
    }
    func applyPanelStyle(_ style:PanelStyle, transparency:Int, finish:GlassFinish,profile:GlassProfile) {
        guard db.setPanelStyle(style,transparency:transparency,finish:finish,profile:profile) else { error = db.error ?? "未能保存候选栏设置。"; return }
        options = db.options()
        notify()
    }
    func perform(_ force:Bool = false) {
        notice = ""
        let reinstall = force || needsUpdate
        if !reinstall && ready {
            if status == .ready && !Installer.select() { notice = "请从屏幕右上角的输入法菜单选择「EigenType」。" }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { self.refresh() }
            return
        }
        busy = true
        DispatchQueue.main.async {
            do {
                if self.status == .missing || reinstall {
                    guard let archive = Bundle.main.url(forResource:"Input",withExtension:"zip") else {
                        throw Installer.Issue("安装包缺少输入法文件。")
                    }
                    if try Installer.install(archive,copyCenter:true) {
                        self.notice = "个人词库和设置已保留。可在「使用帮助」中查看本机升级备份。"
                    }
                } else { try Installer.enable() }
            } catch { self.error = error.localizedDescription }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.8) {
                self.busy = false; self.refresh()
                if !self.ready && self.error.isEmpty {
                    self.notice = "在系统键盘设置中选择「输入法」→「编辑」→「＋」，添加 EigenType。"
                }
            }
        }
    }
    func edit(_ item:Word? = nil) { editing = item; showEditor = true }

    func loadTerms() {
        let dialog = NSOpenPanel()
        dialog.message = "每行一个词。可在词语后用制表符分隔短码。"
        dialog.allowedContentTypes = [.plainText,.tabSeparatedText,.utf8PlainText]
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let data = try String(contentsOf:url,encoding:.utf8)
            var count = 0
            for line in data.split(whereSeparator:\.isNewline) {
                let fields = line.split(separator:"\t",omittingEmptySubsequences:false)
                let name = fields[0].trimmingCharacters(in:.whitespacesAndNewlines)
                let code = fields.count > 1 ? String(fields[1]) : ""
                guard name.count <= 60, !name.isEmpty, !name.hasPrefix("#"),
                      !Spelling(name).full.isEmpty || !Spelling.normalize(code).isEmpty, db.get(name) == nil else { continue }
                db.add(name,code:code,pinned:false)
                count += 1
            }
            search = ""; filter = -1; notify()
            notice = "已添加 \(count) 条新词，原有记忆已保留。"
        } catch { self.error = error.localizedDescription }
    }
    func saveTerms() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "EigenType 个人词库.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let lines = db.browse(limit:-1).map { $0.text + "\t" + $0.code }
            try lines.joined(separator:"\n").write(to:url,atomically:true,encoding:.utf8)
            notice = "已导出 \(lines.count) 条词语和输入码。"
        } catch { self.error = error.localizedDescription }
    }
}
