import Cocoa
import QuartzCore

/// The transparent window reserves space once. Core Animation moves the actual
/// rounded panel inside that space without asking the host app to redraw.
final class CandidatePanel: NSPanel {
    static let shared = CandidatePanel()
    private let canvas = CandidateView(frame:.zero)
    private weak var owner: EigenTypeInputController?
    private var above = false
    private var layoutID = 0
    private var lastFold = Motion.instant
    private var target = CGRect.zero
    private let margin:CGFloat = 19

    private init() {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        level = .popUpMenu
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = canvas
        canvas.onPick = { [weak self] index in self?.owner?.clicked(index) }
        canvas.onExpand = { [weak self] in self?.owner?.toggleGrid() }
        canvas.onStep = { [weak self] step in self?.owner?.navigate(step) }
        canvas.onPage = { [weak self] step in self?.owner?.turn(step) }
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func dismiss(_ requester: EigenTypeInputController) {
        if owner === requester {
            layoutID += 1
            orderOut(nil)
            owner = nil
            Motion.transaction { canvas.clear() }
        }
    }
    func select(_ index:Int, for requester: EigenTypeInputController) -> Bool {
        guard owner === requester, isVisible else { return false }
        return canvas.select(index)
    }
    private func local(_ screenRect:CGRect) -> CGRect {
        CGRect(x:screenRect.minX-frame.minX,y:frame.maxY-screenRect.maxY,
               width:screenRect.width,height:screenRect.height)
    }
    private func global(_ rect:CGRect) -> CGRect {
        CGRect(x:frame.minX+rect.minX,y:frame.maxY-rect.maxY,width:rect.width,height:rect.height)
    }
    private func fit(_ rect:CGRect) {
        let outer = rect.insetBy(dx:-margin,dy:-margin)
        if frame != outer { setFrame(outer,display:false) }
    }
    func show(controller: EigenTypeInputController, caret: NSRect, spelling: String, choices: [Choice],
              page: Int, active: Int, more: Bool, privacy: Bool, expanded: Bool) {
        let fresh = owner !== controller || !isVisible
        let fold = !fresh && expanded != canvas.expanded && spelling == canvas.spelling && Motion.enabled
        let pageChange = !fresh && !fold && canvas.spelling == spelling && canvas.page != page
        let pageDirection = page > canvas.page ? 1 : -1
        let old = fresh ? .zero : global(canvas.visualFrame)
        let previousTarget = target
        let screen = NSScreen.screens.first { $0.frame.contains(caret.origin) } ?? NSScreen.main
        let safe = (screen?.visibleFrame ?? NSRect(x:0,y:0,width:1440,height:880)).insetBy(dx:5,dy:5)
        let size = canvas.prepare(spelling:spelling,values:choices,page:page,active:active,more:more,
            privacy:privacy,expanded:expanded,width:safe.width,minWidth:pageChange ? previousTarget.width:0)
        // Choose the side before the first keystroke can open a five-row list.
        // A panel near the Dock grows upward, without jumping over the caret.
        let roomBelow = caret.minY - safe.minY - 5
        let roomAbove = safe.maxY - caret.maxY - 5
        if fresh || !fold && !pageChange {
            above = roomBelow < CandidateView.fullHeight && roomAbove > roomBelow
        }
        if !above && roomBelow < size.height && roomAbove > roomBelow { above = true }
        if above && roomAbove < size.height && roomBelow > roomAbove { above = false }
        let y = above ? caret.maxY+5 : caret.minY-5-size.height
        let x = min(max(caret.minX-7,safe.minX),safe.maxX-size.width)
        target = CGRect(origin:CGPoint(x:x.rounded(),y:min(max(y,safe.minY),safe.maxY-size.height).rounded()),size:size)
        owner = controller
        layoutID += 1
        let key = layoutID
        let motion = fold ? lastFold.fold(open:expanded,from:old.height,to:size.height):.instant
        lastFold = motion
        Motion.transaction {
            // Keep the old pixels on screen until the reveal or retreat has ended.
            fit(fold ? previousTarget.union(target).union(old).integral : target)
            let end = local(target)
            // Register before adding any animations. Otherwise AppKit can shrink
            // the backing window in the very first frame of the closing spring.
            if fold {
                CATransaction.setCompletionBlock { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.layoutID == key else { return }
                        Motion.transaction {
                            self.fit(self.target)
                            self.canvas.settle(in:self.local(self.target))
                        }
                    }
                }
            }
            canvas.render(in:end,from:fold ? local(old):end,motion:motion,
                          scale:screen?.backingScaleFactor ?? 2)
            if fresh { Motion.shift(canvas.surface,y:above ? 3:-3) }
            if pageChange { Motion.shift(canvas.grid,x:CGFloat(pageDirection)*15) }
        }
        if fresh { orderFrontRegardless() }
    }
}

/// Native text layers avoid stretching characters as the columns spread.
private func layer(_ parent:CALayer) -> CALayer {
    let child = CALayer()
    child.anchorPoint = .zero
    parent.addSublayer(child)
    return child
}

// CATextLayer draws outside AppKit's drawing context. Resolve the colors
// against the panel itself before handing them to Core Animation.
private struct PanelColors {
    private static let linearRGB = NSColorSpace(cgColorSpace:CGColorSpace(name:CGColorSpace.linearSRGB)!)!
    let dark: Bool
    let text: NSColor
    let accent: NSColor
    let selectionText: NSColor

    init(_ appearance: NSAppearance) {
        dark = appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        text = dark ? .white : .black
        var tint = NSColor(srgbRed:0,green:0.38,blue:0.82,alpha:1)
        appearance.performAsCurrentDrawingAppearance {
            tint = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? tint
        }
        // Keep white type on saturated blues, but use dark type on light accents.
        let rgb = tint.usingColorSpace(Self.linearRGB)!
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        if luminance > 0.30 {
            accent = tint
            selectionText = .black
        } else {
            let factor = luminance > 0.15 ? 0.15 / luminance : 1
            accent = NSColor(colorSpace:Self.linearRGB,
                components:[rgb.redComponent*factor,rgb.greenComponent*factor,rgb.blueComponent*factor,1],count:4)
            selectionText = .white
        }
    }
}

private final class Label {
    private var lastColor: NSColor?
    let node = CATextLayer()
    init(_ parent:CALayer) {
        node.anchorPoint = .zero
        node.truncationMode = .end
        node.isWrapped = false
        parent.addSublayer(node)
    }
    func set(_ value:String, _ font:NSFont, _ color:NSColor, scale:CGFloat) {
        if let previous = node.string as? NSAttributedString, previous.string == value,
           node.contentsScale == scale, lastColor == color { return }
        lastColor = color
        let attrs:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color]
        node.contentsScale = scale
        node.string = NSAttributedString(string:value,attributes:attrs)
    }
}

private final class Cell {
    let holder:CALayer
    let number:Label
    let word:Label
    init(_ parent:CALayer) {
        holder = layer(parent)
        number = Label(holder)
        word = Label(holder)
    }
    func layout(_ text:String, column:Int, rect:CGRect, digits:Bool, color:NSColor, scale:CGFloat, motion:Motion) {
        word.set(text,CandidateView.normal,color,scale:scale)
        number.set(String(column+1),CandidateView.indexFont,color.withAlphaComponent(0.88),scale:scale)
        number.node.frame = CGRect(x:7,y:9,width:12,height:18)
        number.node.opacity = digits ? 1:0
        holder.opacity = 1
        position(rect,motion:motion)
    }
    func position(_ rect:CGRect, motion:Motion) {
        motion.place(word.node,CGRect(x:20,y:5,width:rect.width-25,height:24))
        motion.place(holder,rect)
    }
}

private final class Line {
    let lower:CALayer
    let upper:CALayer
    let foreground:[Cell]
    let background:[Cell]
    init(_ normal:CALayer,_ selected:CALayer) {
        let base = layer(normal), top = layer(selected)
        lower = base
        upper = top
        background = (0..<5).map { _ in Cell(base) }
        foreground = (0..<5).map { _ in Cell(top) }
    }
    func remove() { lower.removeFromSuperlayer(); upper.removeFromSuperlayer() }
    func digits(_ show:Bool,animated:Bool) {
        let m:Motion = animated ? Motion(seconds:0.10):.instant
        for c in background+foreground { m.opacity(c.number.node,show ? 1:0,duration:0.09) }
    }
    func move(to rect:CGRect, index:Int, existing:Bool, offset:CGFloat, motion:Motion) {
        for row in [lower,upper] {
            if motion.seconds > 0 && !existing {
                row.opacity = 0
                row.frame = rect.offsetBy(dx:0,dy:offset == 0 ? -7:offset)
            }
            motion.place(row,rect)
            motion.opacity(row,1,delay:existing ? 0:0.014*Double(index),duration:0.14)
        }
    }
}

private final class CandidateView: NSView {
    var onExpand: (()->Void)?
    var onPick: ((Int)->Void)?
    var onPage: ((Int)->Void)?
    var onStep: ((Int)->Void)?
    static let normal = NSFont.systemFont(ofSize:16,weight:.medium)
    static let indexFont = NSFont.monospacedDigitSystemFont(ofSize:11,weight:.medium)
    private let pinyinFont = NSFont.systemFont(ofSize:15,weight:.semibold)
    private let small = NSFont.systemFont(ofSize:11.5,weight:.medium)
    private let topInset:CGFloat = 35
    private let rowHeight:CGFloat = 35
    static let fullHeight:CGFloat = 239
    private let columns = 5

    let surface = CALayer()
    private let body = CALayer()
    let grid = CALayer()
    private let paper = CALayer()
    private let ink = CALayer()
    private let focus = CALayer()
    private let hoverPlate = CALayer()
    private let controls = CALayer()
    private let footer = CALayer()
    private let left = CAShapeLayer(), right = CAShapeLayer(), disclosure = CAShapeLayer()
    private lazy var pinyin = Label(body)
    private lazy var caption = Label(controls)
    private lazy var counter = Label(controls)
    private lazy var hint = Label(footer)
    private lazy var pageHint = Label(footer)

    private var lines = [Int:Line]()
    private var reuseHiddenLines = false
    private var values = [Choice]()
    private var frames = [CGRect]()
    private var active = 0
    private(set) var page = 0
    private(set) var spelling = ""
    private(set) var expanded = false
    private var privacy = false
    private var more = false
    private var hover: Int?
    private var scale:CGFloat = 2
    private var tracking: NSTrackingArea?
    private var lastMove = 0.0
    private var lastScroll = 0.0
    private var startRow:Int { page * (expanded ? 5:1) }
    private var rows:Int { max(1,(values.count+columns-1)/columns) }
    private var currentRows:Range<Int> { startRow..<(startRow+rows) }
    private lazy var colors = PanelColors(effectiveAppearance)
    private var subtitle:NSColor { colors.text.withAlphaComponent(0.73) }
    var visualFrame:CGRect { (surface.presentation() ?? surface).frame }
    override var isFlipped:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        layer?.addSublayer(surface)
        surface.addSublayer(body)
        for child in [surface,body,grid,paper,ink,focus,hoverPlate,controls,footer] { child.anchorPoint = .zero }
        surface.cornerRadius = 13
        surface.cornerCurve = .continuous
        surface.shadowColor = NSColor.black.cgColor
        surface.shadowOffset = CGSize(width:0,height:3)
        surface.shadowRadius = 8
        body.cornerRadius = 13
        body.cornerCurve = .continuous
        body.masksToBounds = true
        body.addSublayer(grid)
        body.addSublayer(controls)
        body.addSublayer(footer)
        grid.addSublayer(hoverPlate)
        grid.addSublayer(paper)
        grid.addSublayer(ink)
        grid.masksToBounds = true
        ink.mask = focus
        for child in [focus,hoverPlate] { child.cornerRadius = 8; child.cornerCurve = .continuous }
        focus.backgroundColor = NSColor.black.cgColor
        hoverPlate.isHidden = true
        for (i,arrow) in [left,right,disclosure].enumerated() {
            let path = CGMutablePath()
            path.move(to:CGPoint(x:2,y:4)); path.addLine(to:CGPoint(x:6,y:8)); path.addLine(to:CGPoint(x:10,y:4))
            arrow.path = path
            arrow.fillColor = nil
            arrow.lineCap = .round
            arrow.lineJoin = .round
            arrow.lineWidth = 1.55
            arrow.bounds = CGRect(x:0,y:0,width:12,height:12)
            arrow.position = CGPoint(x:[16,55,77][i],y:17)
            controls.addSublayer(arrow)
        }
        left.transform = CATransform3DMakeRotation(.pi/2,0,0,1)
        right.transform = CATransform3DMakeRotation(-.pi/2,0,0,1)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard !values.isEmpty, !surface.bounds.isEmpty else { return }
        Motion.transaction {
            render(in:surface.frame,from:surface.frame,motion:.instant,scale:scale)
        }
    }
    private func width(_ s:String,_ font:NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes:[.font:font]).width)
    }
    func prepare(spelling:String,values:[Choice],page:Int,active:Int,more:Bool,privacy:Bool,expanded:Bool,
                 width maxWidth:CGFloat,minWidth:CGFloat) -> NSSize {
        reuseHiddenLines = self.spelling == spelling && self.expanded && !expanded && !privacy
        self.spelling = spelling; self.values = values; self.page = page; self.active = active
        self.more = more; self.privacy = privacy; self.expanded = expanded
        hover = nil
        frames.removeAll(keepingCapacity:true)
        let count = expanded ? columns : max(1,values.count)
        let cellMax = (maxWidth-CGFloat(count)*3-12)/CGFloat(count)
        var sizes = [CGFloat](repeating:expanded ? 70:0,count:count)
        for (index,choice) in values.enumerated() {
            let i = index % count
            sizes[i] = min(cellMax,min(expanded ? 210:300,max(sizes[i],width(choice.text,Self.normal)+35)))
        }
        for i in values.indices {
            let col = i%columns, row = i/columns
            let x = CGFloat(6+col*3)+sizes.prefix(col).reduce(0,+)
            frames.append(CGRect(x:x,y:CGFloat(row)*rowHeight,width:sizes[col],height:32))
        }
        let title = min(640,width(spelling,pinyinFont)+max(privacy ? 50:0,values.map{width($0.label,small)}.max() ?? 0)+123)
        let overall = sizes.reduce(0,+)+CGFloat(9+3*count)
        return CGSize(width:min(maxWidth,max(overall,title,190,minWidth)),
                height:topInset+rowHeight*CGFloat(rows)+(expanded ? 29:3))
    }
    func render(in rect:CGRect, from start:CGRect, motion:Motion, scale:CGFloat) {
        self.scale = scale
        surface.removeAnimation(forKey:"appear")
        grid.removeAnimation(forKey:"appear")
        colors = PanelColors(effectiveAppearance)
        let dark = colors.dark
        surface.backgroundColor = NSColor(srgbRed:dark ? 0.145:0.982,green:dark ? 0.145:0.982,
            blue:dark ? 0.155:0.99,alpha:0.987).cgColor
        surface.shadowOpacity = dark ? 0.46:0.24
        body.borderWidth = 1/scale
        body.borderColor = colors.text.withAlphaComponent(dark ? 0.19:0.15).cgColor
        hoverPlate.backgroundColor = colors.accent.withAlphaComponent(0.13).cgColor
        hoverPlate.isHidden = true
        ink.backgroundColor = colors.accent.cgColor
        motion.place(surface,rect,from:start)
        motion.place(body,CGRect(origin:.zero,size:rect.size),from:CGRect(origin:.zero,size:start.size))

        let gridHeight = CGFloat(rows)*rowHeight
        let newGrid = CGRect(x:0,y:topInset,width:rect.width,height:gridHeight)
        motion.place(grid,newGrid)
        let content = CGRect(x:0,y:0,width:max(start.width,rect.width),height:Self.fullHeight)
        ink.frame = content
        paper.frame = content

        // Keep the old lines alive during collapse. The visible edge recedes
        // over them while the line containing the selection returns to the top.
        let sharedID = currentRows.first { lines[$0]?.lower.opacity == 1 }
        var shift:CGFloat = 0
        if let id = sharedID, let row = lines[id]?.lower {
            shift = (row.presentation() ?? row).frame.minY-CGFloat(id-startRow)*rowHeight
        }
        for (id,line) in lines where !currentRows.contains(id) {
            // Retreat unused columns with their row, instead of cutting the
            // rightmost glyphs off against the edge of a narrowing window.
            if motion.seconds > 0 && !expanded {
                for column in 0..<columns {
                    for cell in [line.background[column],line.foreground[column]] {
                        if frames.indices.contains(column) {
                            cell.position(frames[column],motion:motion)
                        } else { motion.opacity(cell.holder,0,duration:0.07) }
                    }
                }
            }
            for row in [line.lower,line.upper] {
                row.zPosition = 0
                var goal = row.frame
                goal.origin.y = CGFloat(id-startRow)*rowHeight
                motion.place(row,goal)
                let ahead = id-startRow
                let delay = ahead > 0 ? max(0,0.052-0.012*Double(ahead)):0
                motion.opacity(row,0,delay:delay,duration:0.115)
            }
        }
        for (row,id) in currentRows.enumerated() {
            let old = lines[id]
            let line = old ?? Line(paper,ink)
            lines[id] = line
            let frame = CGRect(x:0,y:CGFloat(row)*rowHeight,width:rect.width,height:rowHeight)
            line.move(to:frame,index:row,existing:old != nil,offset:shift,motion:motion)
            line.lower.zPosition = 1
            line.upper.zPosition = 1
            let travel:Motion = old == nil ? .instant:motion
            for col in 0..<columns {
                let i = row*columns+col
                let base = line.background[col], hot = line.foreground[col]
                base.holder.isHidden = !values.indices.contains(i)
                hot.holder.isHidden = base.holder.isHidden
                guard values.indices.contains(i) else { continue }
                let local = frames[i].offsetBy(dx:0,dy:-frame.minY)
                for cell in [base,hot] {
                    cell.layout(values[i].text,column:col,rect:local,digits:row==active/columns,
                                color:cell === hot ? colors.selectionText : colors.text,scale:scale,motion:travel)
                }
            }
        }
        motion.place(focus,frames.indices.contains(active) ? frames[active]:.zero)
        pinyin.set(spelling,pinyinFont,colors.text.withAlphaComponent(0.91),scale:scale)
        controls.masksToBounds = false
        motion.place(controls,CGRect(x:rect.width-92,y:0,width:92,height:topInset))
        motion.disclose(disclosure,open:expanded)
        for arrow in [left,right,disclosure] { arrow.contentsScale = scale }
        counter.set(String(page+1),Self.indexFont,subtitle,scale:scale)
        counter.node.alignmentMode = .center
        counter.node.frame = CGRect(x:24,y:10,width:23,height:18)
        header(motion)
        if expanded {
            footer.frame = CGRect(x:0,y:rect.height-23,width:rect.width,height:20)
            help()
        }
        motion.opacity(footer,expanded ? 1:0,delay:expanded ? motion.seconds*0.53:0,duration:expanded ? 0.115:0.065)
        if motion.seconds == 0 { settle(in:rect) }
    }
    private func header(_ motion:Motion) {
        let label = privacy ? "隐私模式" : (values.indices.contains(active) ? values[active].label:"")
        caption.set(label,small,subtitle,scale:scale)
        let captionWidth = width(label,small)
        caption.node.frame = CGRect(x:-2-captionWidth,y:9,width:captionWidth+2,height:18)
        motion.place(pinyin.node,CGRect(x:13,y:6,width:max(0,body.bounds.width-114-captionWidth),height:25))
        let dim = colors.text.withAlphaComponent(0.24)
        left.strokeColor = (page > 0 || active > 0 ? subtitle:dim).cgColor
        right.strokeColor = (more || active+1 < values.count ? subtitle:dim).cgColor
        disclosure.strokeColor = subtitle.cgColor
    }
    private func help() {
        let i = hover ?? active
        let long = values.indices.contains(i) && width(values[i].text,Self.normal) > frames[i].width-25
        hint.set(long ? values[i].text:"方向键移动   ·   空格确认   ·   Esc 收起",small,subtitle,scale:scale)
        pageHint.set("− / = 翻页",small,subtitle,scale:scale)
        hint.node.frame = CGRect(x:13,y:0,width:footer.bounds.width-98,height:19)
        pageHint.node.alignmentMode = .right
        pageHint.node.frame = CGRect(x:footer.bounds.width-87,y:0,width:73,height:19)
    }
    func settle(in rect:CGRect) {
        surface.frame = rect
        // Reopening the same composition can reuse the four fully clipped rows.
        if reuseHiddenLines { return }
        for (id,line) in lines where !currentRows.contains(id) {
            line.remove()
            lines.removeValue(forKey:id)
        }
    }
    func clear() {
        for line in lines.values { line.remove() }
        lines.removeAll()
        frames.removeAll()
        values.removeAll()
        spelling = ""
        lastMove = 0
        for l in [surface,body,grid,controls,footer,focus,disclosure] { l.removeAllAnimations() }
        for item in [pinyin,caption,hint] { item.node.string = nil }
    }
    func select(_ index:Int) -> Bool {
        guard frames.indices.contains(index) else { return false }
        let old = active
        let now = CACurrentMediaTime()
        let seconds = now-lastMove < 0.1 ? 0.095:0.16
        lastMove = now
        active = index
        hover = nil
        Motion.transaction {
            let slide:Motion = Motion.enabled ? Motion(seconds:seconds):.instant
            hoverPlate.isHidden = true
            slide.place(focus,frames[active])
            if old/columns != active/columns {
                lines[startRow+old/columns]?.digits(false,animated:Motion.enabled)
                lines[startRow+active/columns]?.digits(true,animated:Motion.enabled)
            }
            header(.instant)
            if expanded { help() }
        }
        return true
    }
    override func updateTrackingAreas() {
        if let old = tracking { removeTrackingArea(old) }
        let a = NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeAlways,.inVisibleRect],
                               owner:self,userInfo:nil)
        tracking = a
        addTrackingArea(a)
        super.updateTrackingAreas()
    }
    private func point(_ event:NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow,from:nil)
        let visual = visualFrame
        return CGPoint(x:p.x-visual.minX,y:p.y-visual.minY)
    }
    private func item(_ p:CGPoint) -> Int? {
        guard CGRect(origin:.zero,size:visualFrame.size).contains(p), p.y >= topInset else { return nil }
        let local = CGPoint(x:p.x,y:p.y-topInset)
        for i in frames.indices {
            guard let row = lines[startRow+i/columns] else { continue }
            let origin = (row.lower.presentation() ?? row.lower).frame.origin
            let box = row.background[i%columns].holder
            let rect = (box.presentation() ?? box).frame.offsetBy(dx:origin.x,dy:origin.y)
            if rect.contains(local) { return i }
        }
        return nil
    }
    private func highlight(_ next:Int?) {
        guard next != hover else { return }
        hover = next
        Motion.transaction {
            hoverPlate.isHidden = next == nil
            if let i = next { hoverPlate.frame = frames[i] }
            if expanded { help() }
        }
    }
    override func mouseMoved(with event:NSEvent) { highlight(item(point(event))) }
    override func mouseExited(with event:NSEvent) { highlight(nil) }
    override func mouseDown(with event:NSEvent) {
        let p = point(event), w = visualFrame.width
        guard CGRect(origin:.zero,size:visualFrame.size).contains(p) else { return }
        if let i = item(p) { onPick?(i) }
        else if p.y < topInset && p.x >= w-26 { onExpand?() }
        else if p.y < topInset && p.x > w-89 { onStep?(p.x < w-56 ? -1:1) }
    }
    override func scrollWheel(with event:NSEvent) {
        if event.timestamp-lastScroll > 0.22 && abs(event.scrollingDeltaY)>0.4 {
            lastScroll = event.timestamp; onPage?(event.scrollingDeltaY > 0 ? -1:1)
        }
    }
}
