import SwiftUI

struct DictionaryView: View {
    @EnvironmentObject var center: Center
    @State private var toDelete: Word? = nil
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索词语、拼音或短码",text:$center.search).textFieldStyle(.plain)
                    if !center.search.isEmpty {
                        Button { center.search = "" } label:{ Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                    }
                }.padding(.horizontal,10).frame(height:32)
                    .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
                Picker("分类",selection:$center.filter) {
                    Text("全部词条").tag(-1)
                    Text("自动术语").tag(1)
                    Text("选词记忆").tag(0)
                    Text("手动添加").tag(2)
                    Text("常用表达").tag(3)
                    Text("已置顶").tag(4)
                }.labelsHidden().frame(width:118)
            }
            if center.items.isEmpty {
                VStack(spacing:13) {
                    Image(systemName:"character.book.closed").font(.system(size:32)).foregroundStyle(jade)
                    Text(center.total == 0 ? "还没有个人词条" : "没有匹配的词条").font(.headline)
                    Text(center.total == 0 ? "用 EigenType 选词后，记住的词会出现在这里。" : "试试其他拼音或分类。")
                        .foregroundStyle(.secondary)
                    if center.total == 0 {
                        Button("添加第一个词") { center.edit() }.buttonStyle(.bordered)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(center.items) { w in
                            HStack(spacing:12) {
                                VStack(alignment:.leading,spacing:5) {
                                    HStack(spacing:6) {
                                        Text(w.text).font(.system(size:15,weight:.medium)).lineLimit(1)
                                        if w.pinned { Image(systemName:"pin.fill").font(.caption).foregroundStyle(jade) }
                                    }
                                    Text(w.code).font(.system(size:11.5,design:.monospaced)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength:4)
                                Text(w.kind == 2 ? "手动添加" : (w.kind == 1 ? "自动术语" : (w.kind == 3 ? "常用表达":"选词记忆")))
                                    .font(.system(size:11.5)).foregroundStyle(w.kind == 1 ? jade : Color.secondary)
                                Text("\(w.uses) 次").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width:55,alignment:.trailing)
                                Menu {
                                    Button(w.pinned ? "取消置顶":"置顶") { center.db.pin(w.text,!w.pinned); center.notify() }
                                    Button("编辑词条…") { center.edit(w) }
                                    Divider()
                                    Button("忘记这个词",role:.destructive) { toDelete = w }
                                } label: { Image(systemName:"ellipsis.circle").font(.title3) }
                                    .menuStyle(.borderlessButton).fixedSize()
                            }.padding(.vertical,11).padding(.horizontal,10).contentShape(Rectangle())
                                .onTapGesture(count:2) { center.edit(w) }
                            Divider()
                        }
                    }
                }
            }
            HStack {
                Text("共 \(center.total) 条记忆，其中 \(center.terms) 条自动术语").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if center.items.count == 500 { Text("当前显示前 500 条").font(.caption).foregroundStyle(.secondary) }
                Button { center.reload() } label:{ Image(systemName:"arrow.clockwise") }
                    .buttonStyle(.plain).help("刷新词库")
            }
        }
        .onAppear { center.reload() }
        .onChange(of:center.search) { _ in center.reload() }
        .onChange(of:center.filter) { _ in center.reload() }
        .alert("忘记「\(toDelete?.text ?? "")」？",isPresented:Binding(get:{ toDelete != nil },set:{ if !$0 { toDelete = nil } }),presenting:toDelete) { w in
            Button("取消",role:.cancel) { }
            Button("忘记",role:.destructive) { center.db.remove(w.text); center.notify() }
        } message: { _ in Text("删除它的个人排序和搭配记忆。基础词库中的同名词仍可出现。") }
    }
}

struct EditWord:View {
    @EnvironmentObject var center: Center
    @Environment(\.dismiss) var dismiss
    let item:Word?
    @State var name:String
    @State var code:String
    @State var pinned:Bool
    init(item:Word?) {
        self.item = item
        _name = State(initialValue:item?.text ?? "")
        _code = State(initialValue:item?.code ?? "")
        _pinned = State(initialValue:item?.pinned ?? true)
    }
    var text:String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
    var effective:String { code.isEmpty ? Spelling(text).full : Spelling.normalize(code) }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(item == nil ? "添加词条" : "编辑词条").font(.title2.bold())
            VStack(alignment:.leading,spacing:7) {
                Text("词语或专业名称").font(.headline)
                TextField("例如，梯度校准器",text:$name).controlSize(.large)
            }
            VStack(alignment:.leading,spacing:7) {
                Text("输入码").font(.headline)
                TextField(Spelling(text).full.isEmpty ? "留空自动生成拼音":Spelling(text).full,text:$code)
                    .controlSize(.large)
                Text("可填自定义字母短码，例如 tdjzq。全拼和首字母也可使用。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Toggle("置顶这个词",isOn:$pinned)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    center.db.add(text,code:effective,pinned:pinned)
                    if let item, item.text != text { center.db.remove(item.text) }
                    center.search = ""; center.filter = -1; center.notify(); dismiss()
                }.keyboardShortcut(.defaultAction).disabled(text.isEmpty || text.count > 60 || effective.isEmpty)
            }
        }.padding(25).frame(width:420)
    }
}

struct HelpView: View {
    @EnvironmentObject var center: Center
    @State var clear = false
    @State var remove = false
    @State private var restoring: MemoryBackups.Snapshot?
    @State private var deletingBackups = false
    private let keys = [
        ("↓","改拼音时回到末尾，选词时展开候选"),
        ("← / →","上一个或下一个候选，单行和展开状态均可用，跨页连续移动"),
        ("↑ 后按 ← / →","逐字母改拼音，按 ↓ 回到末尾选词"),
        ("Option + ← / →","直接移动拼音光标"),
        ("空格 / 1 到 5","确认高亮项，或选择高亮行中对应序号的词"),
        ("回车","移动候选后或展开时确认选词，直接按回车保留输入原文"),
        ("− / = 或 [ / ]","在候选中翻页，也可以用触控板滚动"),
        ("Option + 数字","在拼音串中输入数字"),
        ("Shift","轻按切换中英文，未选词的字母按原样输入。按住可输入大写，轻按切换可在设置中关闭"),
        ("Shift + 空格","拆字选词，例如先输入 jiji 再按这两个键查找「喆」"),
        ("u + 笔画","横 h、竖 s、撇 p、捺 n、折 z、通配 x"),
        ("Option + Tab","按首字声调筛选候选，连续按可切换"),
        ("删除","上屏后正常删字。分段选词时可撤回刚选的一段，保留后续拼音"),
        ("Shift + 删除","上屏后 5 秒内恢复整串拼音，需应用支持读取和替换原文"),
        ("⌥ + ⇧ + H","切换中文和半角标点"),
        ("Esc","先收起展开面板，再按一次取消输入")]
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                Text("怎样让 EigenType 记住一个新词").font(.headline)
                Card {
                    VStack(alignment:.leading,spacing:9) {
                        Text("连续选中「稀疏」和「矩阵」，中间不另加空格或标点。再输入 xsjz，看看「稀疏矩阵」的排序。也可以先选「策略」和「蒸馏」，再试 clzl。")
                        Text("英文缩写保留常用大小写。输入 llm 可选 LLM，直接按回车则输入小写原文。")
                        Text("输入框按音节显示拼音，空格仅用于显示。标有「纠错」的词可以用空格确认，其他候选仍可选。")
                        Text("分开选过的词马上可以连打。遇到标点、回车或停顿约五秒，EigenType 还会在后台提取术语和常用表达。")
                        Text("选中文字后，可从应用的「服务」菜单点「用 EigenType 学习所选文字」，或粘贴到「从文字学习」中勾选片段。EigenType 输入法菜单中的「学习选中文字」会直接提取并记住词语。")
                        Text("遇到不想保留的词，在个人词库中点右侧菜单即可忘记。")
                            .foregroundStyle(.secondary)
                    }.fixedSize(horizontal:false,vertical:true).lineSpacing(3).padding(.vertical,10)
                }
                Text("快捷键").font(.headline)
                Card {
                    ForEach(keys, id:\.0) { key,action in
                        HStack {
                            Text(key).font(.system(size:12.5,weight:.medium)).frame(width:118,alignment:.leading)
                            Text(action).foregroundStyle(.secondary)
                            Spacer()
                        }.padding(.vertical,9)
                        if key != "Esc" { Divider() }
                    }
                }
                Text("苹果原生输入").font(.headline)
                Card {
                    HStack(spacing:12) {
                        Text("原有输入源、键盘布局和快捷键保持不变。使用苹果专有输入功能时，可直接切回系统拼音。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Button("使用苹果简体拼音") { if !AppleInput.selectPinyin() { Installer.keyboard() } }
                    }.padding(.vertical,11)
                }
                Text("升级备份").font(.headline)
                Card {
                    HStack {
                        Text("更新前自动备份词库、输入习惯和设置。仅在这台 Mac 上保留最近三份。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        if !center.snapshots.isEmpty {
                            Button("删除备份…",role:.destructive) { deletingBackups = true }
                        }
                    }.padding(.vertical,11)
                    ForEach(center.snapshots) { snapshot in
                        Divider()
                        HStack {
                            Text("更新到 \(snapshot.version) 前")
                            Text(snapshot.date.formatted(date:.numeric,time:.shortened))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("补回缺失项…") { restoring = snapshot }
                        }.padding(.vertical,9)
                    }
                }
                .alert("补回缺失的记忆？",isPresented:Binding(get:{ restoring != nil },
                    set:{ if !$0 { restoring = nil } }),presenting:restoring) { snapshot in
                    Button("取消",role:.cancel) { }
                    Button("补回缺失项") { center.recover(snapshot) }
                } message: { _ in
                    Text("保留现有词条和设置。备份后主动忘记的词也可能重新出现。")
                }
                .alert("删除全部升级备份？",isPresented:$deletingBackups) {
                    Button("取消",role:.cancel) { }
                    Button("删除备份",role:.destructive) { center.deleteBackups() }
                } message: { Text("当前词库和设置会保留。删除的备份无法恢复。") }
                Text("管理输入法").font(.headline)
                Card {
                    HStack {
                        Button("打开键盘设置") { Installer.keyboard() }
                        Button("重新安装") { center.perform(true) }.disabled(center.busy)
                        Spacer()
                        Button("清空记忆…",role:.destructive) { clear = true }
                        Button("移除输入法…",role:.destructive) { remove = true }.disabled(!center.installed)
                    }.padding(.vertical,11)
                    Divider()
                    HStack {
                        Text("EigenType \(Location.build) · Apple 芯片").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("开源组件") {
                            if let dir = Bundle.main.resourceURL?.appendingPathComponent("Licenses") { NSWorkspace.shared.open(dir) }
                        }.buttonStyle(.link)
                    }.padding(.vertical,11)
                }
                Text("EigenType 使用本机词库，不上传输入内容。若某个已打开的应用无法输入，先重新打开该应用。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.padding(1)
        }
        .alert("清空个人词库？",isPresented:$clear) {
            Button("取消",role:.cancel) { }
            Button("清空",role:.destructive) { center.deleteBackups(clearMemory:true) }
        } message: { Text("会删除所有手动词条、自动术语、选词记忆、误键习惯和本机升级备份。此操作无法撤销。") }
        .alert("移除 EigenType？",isPresented:$remove) {
            Button("取消",role:.cancel) { }
            Button("移除",role:.destructive) {
                do { try Installer.uninstall(); center.refresh() }
                catch { center.error = error.localizedDescription }
            }
        } message: { Text("输入法将移到废纸篓。保留个人词库和设置应用，方便以后重新安装。") }
    }
}

struct CleanupView: View {
    @EnvironmentObject var center: Center
    @Environment(\.dismiss) private var dismiss

    private func restore(_ item:Lexicon.Retired?) {
        center.db.restoreMemory(item)
        center.notify()
        if center.retired.isEmpty { dismiss() }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("已清理的记忆").font(.title2.bold())
            Text("疑似误选的词已停止参与个人推荐。误拼只停用显示的输入码。恢复后，自动清理会保留该项。")
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(center.retired) { item in
                        HStack(spacing:12) {
                            VStack(alignment:.leading,spacing:5) {
                                HStack {
                                    Text(item.word).font(.headline).lineLimit(1)
                                    if !item.code.isEmpty {
                                        Text(item.code).font(.system(.body,design:.monospaced))
                                            .foregroundStyle(.secondary).strikethrough()
                                    }
                                }
                                Text(item.reason).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("恢复") { restore(item) }
                        }.padding(.vertical,10)
                        Divider()
                    }
                }.padding(.trailing,10)
            }
            HStack {
                Button("全部恢复") { restore(nil) }.disabled(center.retired.isEmpty)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:520,height:452)
    }
}
