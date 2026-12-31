import SwiftUI
import Carbon

let jade = Color(nsColor:NSColor(name:nil) { color in
    if color.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua {
        return NSColor(srgbRed:0.21,green:0.78,blue:0.69,alpha:1)
    }
    return NSColor(srgbRed:0.015,green:0.44,blue:0.39,alpha:1)
})

@main
struct EigenTypeCenter: App {
    @NSApplicationDelegateAdaptor(SelectionService.self) private var service
    private var center:Center { service.center }
    var body: some Scene {
        Window("EigenType",id:"center") {
            RootView().environmentObject(center)
                .frame(minWidth:800,idealWidth:866,minHeight:590,idealHeight:622)
                .tint(jade)
                .onAppear { center.refresh(); NSApp.activate(ignoringOtherApps:true) }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in center.refresh() }
                .onReceive(DistributedNotificationCenter.default().publisher(for: Location.changed)) { _ in center.refresh() }
                .onReceive(DistributedNotificationCenter.default().publisher(for:CloudWords.changed)) { note in
                    if center.options.cloudWords, !center.options.privateMode, let status = note.userInfo?["status"] as? String {
                        center.cloudStatus = status
                    }
                }
                .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))) { _ in center.refresh() }
                .alert("EigenType",isPresented:Binding(get:{ !center.error.isEmpty },set:{ if !$0 { center.error = "" } })) {
                    Button("好") { center.error = "" }
                } message: { Text(center.error) }
        }
        .defaultSize(width:860,height:662)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("添加词条") { center.section = .vocabulary; center.edit() }.keyboardShortcut("n")
            }
        }
    }
}

struct RootView:View {
    @State private var showRetired = false
    @EnvironmentObject var center:Center
    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:7) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:45,height:45)
                    VStack(alignment:.leading,spacing:4) {
                        Text("EigenType").font(.system(size:16,weight:.semibold))
                        HStack(spacing:5) {
                            Circle().fill(center.ready ? jade:Color.secondary).frame(width:6,height:6)
                            Text(center.statusText).font(.system(size:11)).foregroundStyle(.secondary)
                        }
                    }
                }.padding(.top,37).padding(.bottom,21).padding(.leading,5)
                ForEach(SectionID.allCases) { item in
                    let current = item == center.section
                    Button {
                        center.notice = ""; center.section = item; center.refresh()
                    } label:{
                        HStack(spacing:10) {
                            Image(systemName:item.symbol).frame(width:18)
                            Text(item.rawValue).font(.system(size:13,weight:current ? .semibold:.regular))
                            Spacer()
                        }.foregroundStyle(current ? jade:Color.primary)
                         .padding(.horizontal,13).frame(height:36)
                         .background(current ? jade.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
                         .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Label(center.options.privateMode ? "隐私模式已开启":"仅保存在本机",systemImage:center.options.privateMode ? "eye.slash":"lock")
                    .font(.system(size:11.5)).foregroundStyle(.secondary)
                    .padding(.leading,11).padding(.bottom,17)
            }.padding(.horizontal,12).frame(width:183).background(.regularMaterial)
            Divider()
            VStack(alignment:.leading,spacing:18) {
                if center.section != .panel { heading }
                if !center.notice.isEmpty {
                    HStack {
                        Text(center.notice).font(.callout)
                        Spacer()
                        if !center.ready { Button("键盘设置") { Installer.keyboard() } }
                        Button { center.notice = "" } label:{ Image(systemName:"xmark") }.buttonStyle(.plain)
                    }.padding(10).background(jade.opacity(0.08),in:RoundedRectangle(cornerRadius:9))
                }
                switch center.section {
                case .general: GeneralView()
                case .panel: PanelSettings()
                case .vocabulary: DictionaryView()
                case .passage: PassageView()
                case .help: HelpView()
                }
            }.padding(.horizontal,28).padding(.top,34).padding(.bottom,21)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                .background(Color(nsColor:.windowBackgroundColor))
        }
        .sheet(isPresented:$showRetired) { CleanupView().environmentObject(center) }
        .sheet(isPresented:$center.showEditor) { EditWord(item:center.editing).environmentObject(center) }
    }
    private var heading:some View {
        HStack {
            Text(center.section.rawValue).font(.system(size:23,weight:.bold))
            Spacer()
            if center.section == .general {
                if center.status == .selected {
                    Button("切回苹果简体拼音") {
                        if !AppleInput.selectPinyin() { Installer.keyboard() }
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { center.refresh() }
                    }.controlSize(.large)
                }
                Button(center.actionText) { center.perform() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(center.busy || center.status == .selected)
            } else if center.section == .vocabulary {
                if !center.retired.isEmpty {
                    Button("已清理 · \(center.retired.count)") { showRetired = true }
                        .help("查看或恢复自动清理的词条和误拼")
                }
                Menu {
                    Button("导入词表…") { center.loadTerms() }
                    Button("导出词表…") { center.saveTerms() }.disabled(center.total == 0)
                } label:{ Image(systemName:"ellipsis.circle").font(.title3) }
                    .menuStyle(.borderlessButton).fixedSize()
                Button { center.edit() } label: { Label("添加词条",systemImage:"plus") }
                    .controlSize(.large).buttonStyle(.borderedProminent)
            }
        }.frame(height:36)
    }
}

struct Card<Content:View>:View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment:.leading,spacing:0) { content() }
            .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).padding(.vertical,3)
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(Color.primary.opacity(0.08)))
    }
}

struct SettingRow: View {
    let title:String, detail:String
    @Binding var on:Bool
    init(_ title:String,_ detail:String,_ on:Binding<Bool>) { self.title=title; self.detail=detail; _on=on }
    var body: some View {
        HStack {
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:13,weight:.medium))
                if !detail.isEmpty { Text(detail).font(.system(size:11.5)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
            }
            Spacer(minLength:6)
            Toggle(title,isOn:$on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }.padding(.vertical,10)
    }
}

struct GeneralView: View {
    @EnvironmentObject var center:Center
    @State var sample = ""
    @FocusState private var typing:Bool
    private var glass:Bool { center.options.panelStyle == .glass }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        Label(center.ready ? "试试拼音" : "开始使用",systemImage:"text.cursor").font(.headline)
                        Spacer()
                        if !sample.isEmpty { Button("清空") { sample = "" }.buttonStyle(.link) }
                    }
                    Text(center.needsUpdate
                         ? "先切换到 ABC 或苹果拼音，再点「更新到 \(Location.build)」。会自动备份并保留本机词库和设置，无需卸载。"
                         : center.ready ? "按 ← → 切换候选，↓ 展开，空格确认。分开选过的词，下次可以连起来打。" : "安装后，在屏幕右上角的输入法菜单中选择「EigenType」。")
                        .font(.system(size:12.5)).foregroundStyle(.secondary)
                    TextField("在这里试打，空格确认选词",text:$sample)
                        .textFieldStyle(.plain).font(.system(size:16)).padding(12)
                        .focused($typing)
                        .background(Color(nsColor:.textBackgroundColor).opacity(glass ? 0.32:1))
                        .padding(.bottom,glass && typing ? 90:0)
                        .background { if glass { GlassPaper() } }
                        .clipShape(RoundedRectangle(cornerRadius:10))
                        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(jade.opacity(typing ? 0.6:0.18)))
                }.padding(16).background(jade.opacity(0.075),in:RoundedRectangle(cornerRadius:13))
                .onChange(of:center.status) { st in if st == .selected { typing = true } }
                Text("个性化").font(.headline).padding(.top,1)
                Card {
                    SettingRow("记住选词","主动改选同音词后，优先考虑你的选择，降低原首选的排名。偏好仅保存在本机。",center.bind("learning",\.learning))
                        .disabled(center.options.privateMode)
                    Divider()
                    SettingRow("自动学习术语","识别分段确认的专业词、重复搭配和英文项目名。",center.bind("compounds",\.compounds))
                        .disabled(!center.options.learning || center.options.privateMode)
                    Divider()
                    SettingRow("从已输入的句子学习","相邻选词立即用于连打，句末或停顿约五秒后提取术语和常用表达。",center.bind("sentences",\.sentences))
                        .disabled(!center.options.learning || center.options.privateMode)
                    Divider()
                    SettingRow("拼音纠错","结合前后文纠正句中的漏键、多键、错键和颠倒。开启学习后，在本机记住反复改正的拼音。",center.bind("correction",\.correction))
                    Divider()
                    SettingRow("根据上下文选词","本地语言模型结合光标前后文字和当前拼音，帮助区分同音词。",center.bind("contextual",\.contextual))
                        .disabled(center.options.privateMode)
                    Divider()
                    SettingRow("上屏联想","确认诗句、常用搭配后，按 Tab 或点选接写。继续打字或按 Esc 忽略。",center.bind("nextPhrase",\.nextPhrase))
                        .disabled(center.options.privateMode)
                    Divider()
                    SettingRow("云端新词","每小时更新微博、抖音、知乎和 B 站热词。带 ☁︎ 的候选在本机匹配，不上传输入内容。",center.bind("cloudWords",\.cloudWords))
                        .disabled(center.options.privateMode)
                    if center.options.cloudWords && !center.options.privateMode {
                        HStack {
                            Label(center.status == .selected ? center.cloudStatus : "切换到 EigenType 后自动更新",systemImage:"cloud")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                            Spacer()
                            Button("立即更新") { center.updateCloudWords() }
                                .disabled(center.status != .selected || center.cloudStatus == "正在获取公开词表…")
                        }.padding(.bottom,4)
                    }
                    Divider()
                    SettingRow("科研词库","优先提供机器学习、语音和图像处理领域的词汇。",center.bind("professional",\.professional))
                    Divider()
                    SettingRow("隐私模式","暂停学习，暂时隐藏个人词库中的候选。",center.bind("privateMode",\.privateMode))
                }
                Text("键盘").font(.headline).padding(.top,1)
                Card {
                    SettingRow("轻按 Shift 切换中英文","轻按 Shift 原样输出剩余字母并切换中英文。重新选择 EigenType 时回到中文。",center.bind("shiftSwitch",\.shiftSwitch))
                    Divider()
                    SettingRow("中文标点","",center.bind("punctuation",\.punctuation))
                    Divider()
                    SettingRow("英文单词候选","",center.bind("english",\.english))
                    Divider()
                    SettingRow("系统自定义短语","匹配 macOS 的文本替换短语，不写入个人词库。",center.bind("replacements",\.replacements))
                        .disabled(center.options.privateMode)
                    Divider()
                    SettingRow("表情符号候选","输入 emoji 展开常用表情，接着打拼音搜索，例如 emojixiaoku。",center.bind("emoji",\.emoji))
                    Divider()
                    SettingRow("数学与常用符号","输入 jiantou 选 →，xuhao 选 ①，baifenzhi 选 %，lambda 选 λ。输入 fuhao 或 math 按 ↓ 展开。",center.bind("mathSymbols",\.mathSymbols))
                }
            }.padding(1)
        }
    }
}
