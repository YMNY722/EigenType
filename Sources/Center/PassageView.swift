import SwiftUI

/// macOS invokes this service only when the user sends a selection to EigenType.
/// Nothing is copied from the general pasteboard.
@MainActor
final class SelectionService: NSObject, NSApplicationDelegate {
    let center = Center()
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    @objc(learnPassage:userData:error:)
    func learnPassage(_ pasteboard:NSPasteboard,userData:String?,error:AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType:.string), !text.isEmpty else { return }
        center.refresh()
        if center.options.privateMode {
            error.pointee = "EigenType 已开启隐私模式。" as NSString
            return
        }
        center.section = .passage
        center.notice = ""
        center.passage = String(text.prefix(16000))
        center.analyze()
        // Services can start the app in the background before SwiftUI creates its Window.
        DispatchQueue.main.async {
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps:true)
            } else {
                NSWorkspace.shared.open(Bundle.main.bundleURL)
            }
        }
    }
}

struct PassageView:View {
    @EnvironmentObject private var center:Center
    @State private var saveOriginal = false
    private var canSaveOriginal:Bool {
        (2...60).contains(center.passage.count) && !center.passage.contains(where:\.isNewline)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("粘贴已经写好的内容，勾选想记住的词和表达。原文默认不保存。")
                .foregroundStyle(.secondary).font(.system(size:13))
            if center.options.privateMode {
                Label("隐私模式已开启。关闭后才能学习文字。",systemImage:"eye.slash")
                    .foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ZStack(alignment:.topLeading) {
                    TextEditor(text:$center.passage)
                        .font(.system(size:14)).lineSpacing(4).scrollContentBackground(.hidden)
                        .padding(.vertical,10).padding(.horizontal,7)
                    if center.passage.isEmpty {
                        Text("把一段话粘贴到这里…").foregroundStyle(.tertiary)
                            .padding(12).allowsHitTesting(false)
                    }
                }
                .frame(minHeight:76,idealHeight:100,maxHeight:107)
                .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.primary.opacity(0.12)))
                HStack {
                    if canSaveOriginal {
                        Toggle("同时把整段保存为短语",isOn:$saveOriginal)
                            .toggleStyle(.checkbox).font(.callout)
                    }
                    Spacer()
                    Button("清空") { center.passage = ""; saveOriginal = false; center.notice = "" }
                        .disabled(center.passage.isEmpty)
                    Button("识别词语") { center.analyze() }
                        .disabled(center.passage.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Divider()
                HStack {
                    Text("建议记住").font(.headline)
                    Spacer()
                    if !center.fragments.isEmpty {
                        Button(center.chosen.count == center.fragments.count ? "取消全选" : "全选") {
                            center.chosen = center.chosen.count == center.fragments.count ? [] : Set(center.fragments.map(\.id))
                        }.buttonStyle(.link)
                    }
                }
                if center.fragments.isEmpty {
                    VStack(spacing:12) {
                        Image(systemName:"text.magnifyingglass").font(.system(size:29)).foregroundStyle(jade)
                        Text(center.analyzed ? "没有提取出合适的词语，可手动添加短语。" : "点「识别词语」查看候选和简拼")
                            .foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(center.fragments) { phrase in
                                HStack(spacing:10) {
                                    Toggle(phrase.text,isOn:Binding(get:{center.chosen.contains(phrase.id)},set:{ selected in
                                        if selected { center.chosen.insert(phrase.id) } else { center.chosen.remove(phrase.id) }
                                    })).toggleStyle(.checkbox)
                                    Spacer()
                                    Text(Spelling(phrase.text).short)
                                        .font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary)
                                    Text(phrase.label).font(.callout).frame(width:68,alignment:.trailing)
                                        .foregroundStyle(phrase.kind == .term ? jade : .secondary)
                                }.padding(.vertical,9).padding(.horizontal,4)
                                Divider()
                            }
                        }
                    }
                }
                HStack {
                    Text("仅在这台 Mac 上处理").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("记住所选内容") {
                        center.saveFragments(full:canSaveOriginal && saveOriginal)
                        saveOriginal = false
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(center.chosen.isEmpty && !(canSaveOriginal && saveOriginal))
                }
            }
        }
        .onChange(of:center.passage) { _ in saveOriginal = false }
    }
}
