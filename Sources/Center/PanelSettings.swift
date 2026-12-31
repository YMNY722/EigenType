import SwiftUI

extension PanelStyle {
    var title:String {
        switch self {
        case .glide: return "轻滑"
        case .ripple: return "舒展"
        case .dissolve: return "淡映"
        case .glass: return "液态玻璃"
        }
    }
    fileprivate var choiceTitle:String {
        ["A","B","C","D"][rawValue] + "   " + title
    }
    fileprivate var summary:String {
        switch self {
        case .glide: return "快速跟手"
        case .ripple: return "逐行弹出"
        case .dissolve: return "柔和渐变"
        case .glass: return "灵动伸缩 · 磨砂透光"
        }
    }
}

private extension GlassProfile {
    var detail:String {
        switch self {
        case .island: return "胶囊舒展，轻轻回弹"
        case .prism: return "边缘折光，选框随方向拉伸"
        case .mist: return "磨砂更浓，候选柔和浮现"
        case .quick: return "短程滑动，快速收放"
        }
    }
}

private enum BackdropSample:String,CaseIterable {
    case paper = "彩色正文", wallpaper = "壁纸", plain = "纯色正文"
}

// This screen draws the input method's real layers with a small fixed sample.
// No user document, recent choices or engine state are read by the preview.
private enum Sample:Int, CaseIterable, Identifiable {
    case words, math, greek
    static let firstSyllable = ["公","工","共","功","攻"].map { Choice(text:$0,origin:.base) }
    var id:Int { rawValue }
    var title:String { ["中文选词","数学符号","希腊字母"][rawValue] }
    var spelling:String { ["gong shi","math","mathgreek"][rawValue] }
    var choices:[Choice] {
        if self != .words {
            var list = [Choice]()
            _ = MathSymbols.merge(spelling,into:&list)
            return list
        }
        let words = "公式 公示 共识 攻势 工时 共事 公事 工事 公使 宫室 弓矢 贡士 供事 共时 公 工 功 攻 宫 共 供 恭 弓 贡 躬 拱 龚 巩".split(separator:" ")
        return words.enumerated().map { i,word in Choice(text:String(word),origin:i == 0 ? .context:.base) }
    }
}

private final class Trial:ObservableObject {
    @Published var style:PanelStyle
    @Published var sample:Sample = .words
    @Published var expanded = false
    @Published var selection = 0
    @Published var playing = false
    @Published var startingWord = false
    @Published var dark:Bool
    @Published var transparency = Double(Options.defaultGlassTransparency)
    @Published var finish = GlassFinish.clear
    @Published var profile = GlassProfile.island
    @Published var backdrop = BackdropSample.paper
    var percent:Int { Int(transparency.rounded()) }
    @Published var run = 0
    private var playback:Task<Void,Never>?
    init(style:PanelStyle,dark:Bool) {
        self.style = style
        self.dark = dark
    }
    func stop() {
        playback?.cancel()
        playback = nil
        playing = false
        startingWord = false
    }
    func step(_ delta:Int) {
        stop()
        let target = selection+delta
        if target < 0 {
            if delta == -5 { expanded = false }
            return
        }
        let last = sample.choices.count-1
        if target > last && (delta != 5 || selection/5 == last/5) { return }
        selection = min(target,last)
    }
    func turn(_ delta:Int) {
        stop()
        let count = expanded ? 25:5
        let start = (selection/count+delta)*count
        if sample.choices.indices.contains(start) { selection = start }
    }
    func toggle() { stop(); expanded.toggle() }
    func pick(_ relative:Int) {
        stop()
        let count = expanded ? 25:5
        selection = selection/count*count+relative
    }
    func replay() {
        stop()
        run += 1
        selection = 0
        expanded = false
        guard Motion.enabled else { expanded = true; return }
        playing = true
        startingWord = sample == .words && (style == .glass || style == .dissolve)
        playback = Task { @MainActor [weak self] in
            // Relative delays keep preview actions interruptible. It plays
            // once, never loops, and never sends synthetic keyboard events.
            if self?.startingWord == true {
                do { try await Task.sleep(nanoseconds:370_000_000) } catch { return }
                self?.startingWord = false
            }
            let sequence:[(Int,Int,Bool)] = [(460,1,false),(370,2,false),(340,2,true),
                (620,7,true),(410,8,true),(430,3,true),(440,3,false),(450,0,false),
                (450,self?.sample == .math ? 1:0,true)]
            for (ms,i,open) in sequence {
                do { try await Task.sleep(nanoseconds:UInt64(ms)*1_000_000) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.expanded = open
                self.selection = i
            }
            self?.playing = false
        }
    }
}

private final class Stage:NSView {
    let canvas = CandidateView(frame:.zero)
    weak var trial:Trial?
    private var lastFold = Motion.instant
    private var lastRun = -1, lastSelection = -1
    private var lastSize = CGSize.zero
    private var lastDark:Bool?
    private var showingFirst = false
    private var sample:Sample?
    private var all = [Choice]()
    private var layoutID = 0

    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        addSubview(canvas)
        canvas.onPick = { [weak self] i in self?.trial?.pick(i) }
        canvas.onExpand = { [weak self] in self?.trial?.toggle() }
        canvas.onStep = { [weak self] delta in self?.trial?.step(delta) }
        canvas.onPage = { [weak self] delta in self?.trial?.turn(delta) }
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        canvas.frame = bounds
        update()
    }
    override func mouseDown(with event:NSEvent) { window?.makeFirstResponder(self) }
    override func keyDown(with event:NSEvent) {
        guard let trial, event.modifierFlags.intersection([.command,.option,.control]).isEmpty else {
            super.keyDown(with:event); return
        }
        switch event.keyCode {
        case 123: trial.step(-1)
        case 124: trial.step(1)
        case 125: if trial.expanded { trial.step(5) } else { trial.toggle() }
        case 126: trial.step(trial.expanded ? -5 : -1)
        case 53: if trial.expanded { trial.toggle() }
        case 49: trial.toggle()
        case 27,33: trial.turn(-1)
        case 24,30: trial.turn(1)
        default: super.keyDown(with:event)
        }
    }
    func update() {
        guard let trial, bounds.width > 175, bounds.height > 100 else { return }
        canvas.glassTransparency = trial.percent
        let fresh = lastRun != trial.run || sample != trial.sample || canvas.style != trial.style ||
                    canvas.glassProfile != trial.profile
        let resized = bounds.size != lastSize || lastDark != trial.dark || canvas.glassFinish != trial.finish
        canvas.glassFinish = trial.finish
        canvas.glassProfile = trial.profile
        let first = trial.startingWord && trial.sample == .words && !trial.expanded
        let typing = first != showingFirst
        if fresh || lastDark != trial.dark {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.window?.makeFirstResponder(self)
            }
        }
        let open = trial.expanded
        let count = open ? 25:5
        let page = trial.selection/count
        let index = trial.selection%count
        let fold = !fresh && !resized && open != canvas.expanded
        let turn = page - canvas.page
        defer { lastSelection = trial.selection }
        if !fresh && !resized && !fold && !typing && turn == 0 {
            if lastSelection != trial.selection { _ = canvas.select(index) }
            return
        }
        layoutID += 1
        let id = layoutID
        lastRun = trial.run
        lastSize = bounds.size
        if sample != trial.sample || typing {
            sample = trial.sample
            showingFirst = first
            all = first ? Sample.firstSyllable:trial.sample.choices
        }
        if lastDark != trial.dark {
            lastDark = trial.dark
            canvas.appearance = NSAppearance(named:trial.dark ? .darkAqua:.aqua)
        }
        let old = canvas.visualFrame
        let items = Array(all.dropFirst(page*count).prefix(count))
        canvas.style = trial.style
        let size = canvas.prepare(spelling:first ? "gong":trial.sample.spelling,values:items,page:page,active:index,
            more:all.count>(page+1)*count,privacy:false,expanded:open,width:bounds.width-32,minWidth:0)
        let x = max(16,floor((bounds.width - 380)/2))
        let rect = CGRect(x:min(x,bounds.width-size.width-16),y:20,width:size.width,height:size.height)
        let motion = fold ? lastFold.fold(trial.style,open:open,from:old.height,to:size.height,glass:trial.profile)
                         : typing && !fresh ? Motion.typing(trial.style,from:old,to:rect,glass:trial.profile) : .instant
        lastFold = motion
        Motion.transaction {
            if motion.seconds > 0 {
                CATransaction.setCompletionBlock { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.layoutID == id else { return }
                        Motion.transaction { self.canvas.settle(in:rect) }
                    }
                }
            }
            canvas.render(in:rect,from:motion.seconds > 0 ? old:rect,motion:motion,scale:window?.backingScaleFactor ?? 2)
            if fresh { canvas.appear(above:false) }
            else if turn != 0 && !fold { Motion.turn(canvas.grid,style:trial.style,direction:turn.signum()) }
        }
    }
}

private struct PanelPreview:NSViewRepresentable {
    @ObservedObject var trial:Trial
    func makeNSView(context:Context) -> Stage {
        let stage = Stage(frame:.zero)
        stage.trial = trial
        return stage
    }
    func updateNSView(_ view:Stage,context:Context) {
        view.update()
    }
}

private struct Miniature:View {
    let style:PanelStyle
    var body:some View {
        HStack(spacing:7) {
            Text("1").font(.system(size:10,weight:.medium))
            Text("公式").font(.system(size:14,weight:.medium))
        }
        .foregroundStyle(style == .glass || style == .dissolve ? Color.primary:Color.white)
        .frame(width:68,height:29)
        .background(style == .glass ? Color.clear : style == .dissolve ? Color.blue.opacity(0.13) : Color(red:0.02,green:0.40,blue:0.84),
                    in:RoundedRectangle(cornerRadius:style == .ripple ? 15:7,style:.continuous))
        .overlay(alignment:.bottom) {
            if style == .dissolve { Capsule().fill(Color.blue).frame(width:52,height:2).padding(.bottom,1) }
        }
        .background {
            if style == .glass {
                Capsule().fill(.ultraThinMaterial)
                    .overlay(Capsule().strokeBorder(AngularGradient(colors:[.white,.primary.opacity(0.23),.white,
                        .primary.opacity(0.23),.white],center:.center,angle:.degrees(-48)),lineWidth:1.65))
                    .shadow(color:.black.opacity(0.14),radius:2,y:1)
            }
        }
    }
}

private struct PreviewBackground:View {
    let dark:Bool
    let glass:Bool
    var body:some View {
        ZStack {
            LinearGradient(colors:dark
                ? [Color(red:0.12,green:0.17,blue:0.20),Color(red:0.08,green:0.11,blue:0.15)]
                : [Color(red:0.89,green:0.95,blue:0.94),Color(red:0.90,green:0.92,blue:0.97)],
                startPoint:.topLeading,endPoint:.bottomTrailing)
            if glass {
                Canvas { context,size in
                    func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {
                        CGPoint(x:size.width*x,y:size.height*y)
                    }
                    // The contours only live behind the preview. Real glass
                    // refracts the host window, without snapshots or textures.
                    func wave(_ y:CGFloat,_ a:CGPoint,_ b:CGPoint,_ end:CGFloat,
                              _ colors:[Color],_ angle:CGFloat) {
                        var path = Path()
                        path.move(to:point(0,y))
                        path.addCurve(to:point(1,end),control1:a,control2:b)
                        let line = path
                        path.addLine(to:point(1,1)); path.addLine(to:point(0,1)); path.closeSubpath()
                        context.fill(path,with:.linearGradient(Gradient(colors:colors),
                            startPoint:point(0.25,angle),endPoint:point(0.76,1)))
                        context.stroke(line,with:.color(.white.opacity(dark ? 0.27:0.52)),lineWidth:0.85)
                    }
                    let ice = Color(red:0.52,green:0.89,blue:0.98)
                    let sea = Color(red:0.06,green:0.49,blue:0.68)
                    let deep = Color(red:0.07,green:0.13,blue:0.29)
                    let pearl = Color(red:0.92,green:0.97,blue:1)
                    let lilac = Color(red:0.66,green:0.68,blue:0.99)
                    wave(0.18,point(0.43,0.82),point(0.48,0.04),0.10,
                         dark ? [sea,deep,.indigo]:[ice,pearl,lilac],0.17)
                    wave(0.48,point(0.28,0.06),point(0.62,0.97),0.28,
                         dark ? [deep,.indigo,deep]:[pearl,lilac,ice],0.24)
                    wave(0.92,point(0.37,0.92),point(0.53,0.06),0.38,
                         dark ? [sea,deep,.black]:[.white,ice,.blue.opacity(0.48)],0.31)
                    wave(0.63,point(0.50,1.38),point(0.51,0.18),0.56,
                         dark ? [deep,.black,sea]:[ice,pearl,lilac],0.48)
                }.opacity(dark ? 0.80:0.79)
            }
        }.clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
    }
}

/// Paper for the preview and the editable try-out field. Only EigenType's
/// own windows draw this colour; the floating panel uses the host material.
struct GlassPaper:View {
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        let dark = scheme == .dark
        Canvas { context,size in
            func p(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:size.width*x,y:size.height*y) }
            let apricot = dark ? Color(red:0.54,green:0.22,blue:0.14) : Color(red:1,green:0.77,blue:0.53)
            let rose = dark ? Color(red:0.47,green:0.15,blue:0.36) : Color(red:1,green:0.56,blue:0.66)
            let iris = dark ? Color(red:0.25,green:0.16,blue:0.56) : Color(red:0.64,green:0.57,blue:1)
            let lagoon = dark ? Color(red:0.02,green:0.34,blue:0.36) : Color(red:0.32,green:0.86,blue:0.90)
            let sky = dark ? Color(red:0.08,green:0.16,blue:0.36) : Color(red:0.38,green:0.62,blue:1)
            let pearl = dark ? Color(red:0.19,green:0.28,blue:0.41) : Color(red:0.98,green:0.95,blue:0.88)
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(
                Gradient(colors:[pearl,apricot,rose,iris]),startPoint:p(0,0.3),endPoint:p(0.85,0.1)))
            func fold(_ left:CGFloat,_ a:CGPoint,_ b:CGPoint,_ right:CGFloat,_ colors:[Color]) {
                var shape = Path()
                shape.move(to:p(0,left))
                shape.addCurve(to:p(1,right),control1:a,control2:b)
                let rim = shape
                shape.addLine(to:p(1,1)); shape.addLine(to:p(0,1)); shape.closeSubpath()
                context.fill(shape,with:.linearGradient(Gradient(colors:colors),
                    startPoint:p(0.07,0.32),endPoint:p(0.97,0.69)))
                context.stroke(rim,with:.color(.white.opacity(dark ? 0.18:0.48)),lineWidth:0.8)
            }
            fold(0.79,p(0.48,1.07),p(0.41,-0.14),0.09,[apricot,rose,iris,sky,lagoon])
            fold(0.31,p(0.32,-0.20),p(0.46,1.22),0.38,[lagoon,pearl,sky,iris])
            fold(0.88,p(0.28,0.78),p(0.57,0.13),0.71,[sky,lagoon,pearl,rose])
        }
        .overlay((dark ? Color.black:Color.white).opacity(dark ? 0.19:0.22))
        .allowsHitTesting(false)
    }
}

/// A document behind the same native view used by the input method.
/// This sample never reads the contents of the user's active application.
private struct SampleDocument:View {
    let colored:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("实验笔记").font(.system(size:19,weight:.semibold))
            Text("我们用同一组样本比较两种训练方法，记录每一轮的损失和验证集表现。图中的横轴是训练步数，纵轴是模型的预测误差。")
            Text("当学习率过大时，梯度下降可能在最优解附近来回振荡。将学习率减半后，曲线逐渐平滑，收敛所需的步数也随之改变。")
            Text("下一步将固定初始权重，分别改变批量大小和正则化系数，观察训练曲线的变化。这些结果将用于解释不同设置下的表现。")
        }
        .font(.system(size:15)).lineSpacing(5).foregroundStyle(Color.primary.opacity(0.84))
        .padding(.horizontal,17).padding(.vertical,12)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background {
            if colored { GlassPaper() } else { Color(nsColor:.textBackgroundColor) }
        }
        .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.white.opacity(0.36)))
        .accessibilityHidden(true)
    }
}

struct PanelSettings: View {
    @EnvironmentObject private var center:Center
    @StateObject private var trial = Trial(style:.glide,dark:false)
    @Environment(\.colorScheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var inUse: Bool {
        trial.style == center.options.panelStyle &&
            (trial.style != .glass || (trial.percent == center.options.glassTransparency &&
                                       trial.finish == center.options.glassFinish &&
                                       trial.profile == center.options.glassProfile))
    }
    private var currentTitle:String {
        trial.style == .glass ? trial.style.title + " · " + trial.profile.title : trial.style.title
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:14) {
                Text(SectionID.panel.rawValue).font(.system(size:23,weight:.bold))
                Spacer()
                Text(inUse ? "正在使用「"+currentTitle+"」" : "预览「"+currentTitle+"」")
                    .font(.callout).foregroundStyle(.secondary)
                Button("应用到输入法") {
                    center.applyPanelStyle(trial.style,transparency:trial.percent,finish:trial.finish,profile:trial.profile)
                }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(inUse)
            }.frame(height:36)
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    HStack(spacing:10) {
                        ForEach(PanelStyle.allCases) { style in
                            let current = trial.style == style
                            Button {
                                trial.style = style
                                trial.replay()
                            } label:{
                                VStack(alignment:.leading,spacing:6) {
                                    HStack {
                                        Miniature(style:style)
                                        Spacer()
                                        if style == center.options.panelStyle {
                                            Image(systemName:"checkmark.circle.fill").font(.system(size:13))
                                                .foregroundStyle(jade).help("正在使用")
                                        }
                                    }
                                    Text(style.choiceTitle).font(.system(size:15,weight:.semibold)).padding(.top,2)
                                    Text(style.summary).font(.system(size:12)).foregroundStyle(.secondary)
                                }
                                .padding(10).frame(minWidth:0,maxWidth:.infinity,alignment:.leading)
                                .background(current ? jade.opacity(0.075) : Color(nsColor:.controlBackgroundColor),
                                            in:RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:12).stroke(current ? jade : Color.primary.opacity(0.13),
                                                                               lineWidth:current ? 1.5:1))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(style.choiceTitle+"，"+style.summary)
                                .accessibilityAddTraits(current ? .isSelected : [])
                        }
                    }.padding(1)
                    if trial.style == .glass {
                        HStack(spacing:12) {
                            Picker("玻璃动效",selection:$trial.profile) {
                                ForEach(GlassProfile.allCases,id:\.self) { variant in
                                    Text(variant.title).tag(variant)
                                }
                            }.pickerStyle(.segmented).labelsHidden().frame(width:274)
                                .onChange(of:trial.profile) { _ in trial.replay() }
                            Text(trial.profile.detail).font(.callout).foregroundStyle(.secondary)
                            Spacer(minLength:0)
                        }.padding(.horizontal,2)
                    }
                    VStack(spacing:0) {
                        HStack(spacing:9) {
                            Picker("示例",selection:$trial.sample) {
                                ForEach(Sample.allCases) { item in Text(item.title).tag(item) }
                            }.pickerStyle(.segmented).labelsHidden().frame(width:232)
                            .onChange(of:trial.sample) { _ in trial.replay() }
                            Spacer()
                            if trial.style == .glass {
                                Picker("选框",selection:$trial.finish) {
                                    ForEach(GlassFinish.allCases,id:\.self) { finish in
                                        Text(finish.title).tag(finish)
                                    }
                                }.pickerStyle(.menu).fixedSize().help("只改变选框边缘，保留磨砂背景")
                                Picker("预览背景",selection:$trial.backdrop) {
                                    ForEach(BackdropSample.allCases,id:\.self) { scene in
                                        Text(scene.rawValue).tag(scene)
                                    }
                                }.pickerStyle(.menu).labelsHidden().frame(width:96)
                                    .help("在彩色正文、壁纸和纯色正文上对照预览")
                            }
                            Button { trial.dark.toggle() } label: {
                                Image(systemName:trial.dark ? "sun.max":"moon").frame(width:20)
                            }.buttonStyle(.plain).help(trial.dark ? "浅色预览":"深色预览")
                                .accessibilityLabel(trial.dark ? "浅色预览":"深色预览")
                            Divider().frame(height:15)
                            Button {
                                if trial.playing { trial.stop() } else { trial.replay() }
                            } label: {
                                Label(trial.playing ? "暂停":"重播",systemImage:trial.playing ? "pause.fill":"arrow.clockwise")
                                    .frame(width:56)
                            }.buttonStyle(.plain).disabled(reduceMotion)
                        }.padding(.horizontal,17).padding(.top,12)
                        PanelPreview(trial:trial).frame(height:276)
                            .background {
                                if trial.style == .glass && trial.backdrop != .wallpaper {
                                    SampleDocument(colored:trial.backdrop == .paper)
                                        .padding(.horizontal,10).padding(.vertical,7)
                                }
                            }
                        HStack(spacing:12) {
                            Button { trial.step(-1) } label:{ Image(systemName:"arrow.left").frame(width:24) }.help("上一个候选")
                            Button { trial.step(1) } label:{ Image(systemName:"arrow.right").frame(width:24) }.help("下一个候选")
                            Button { trial.toggle() } label:{
                                Label(trial.expanded ? "收起":"展开",systemImage:trial.expanded ? "chevron.up":"chevron.down")
                            }
                            Spacer()
                            if trial.style == .glass && !reduceTransparency && !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
                                Text("通透度").font(.callout)
                                Slider(value:$trial.transparency,in:0...100) {
                                    Text("玻璃通透度")
                                }.labelsHidden().frame(width:122).help("拉高可透出更多背景色，文字下方始终保留磨砂效果")
                                Text("\(trial.percent)%").font(.callout.monospacedDigit())
                                    .frame(width:40,alignment:.trailing)
                                Button("推荐") { trial.transparency = Double(Options.defaultGlassTransparency) }
                                    .help("恢复到推荐通透度 \(Options.defaultGlassTransparency)%")
                            } else if trial.style == .glass {
                                Text("已跟随系统使用实色背景").font(.callout)
                            } else {
                                Text(reduceMotion ? "已跟随系统减少动态效果" : "按 ↓ 展开，← → 切换，Esc 收起")
                                    .font(.system(size:12)).foregroundStyle(.secondary)
                            }
                        }.padding(.horizontal,17).padding(.bottom,12)
                    }.foregroundStyle(trial.dark ? Color.white:Color.black)
                    .background(PreviewBackground(dark:trial.dark,glass:trial.style == .glass && trial.backdrop == .wallpaper))
                    .environment(\.colorScheme,trial.dark ? .dark:.light)
                }.padding(.horizontal,2).padding(.bottom,2)
            }
        }
        .onAppear {
            trial.dark = theme == .dark
            trial.transparency = Double(center.options.glassTransparency)
            trial.finish = center.options.glassFinish
            trial.profile = center.options.glassProfile
            trial.style = CommandLine.arguments.contains("--preview-glass") ? .glass : center.options.panelStyle
            trial.replay()
        }
        .onDisappear { trial.stop() }
    }
}
