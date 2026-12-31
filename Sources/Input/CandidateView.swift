import Cocoa
import QuartzCore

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
    private var lastFont: NSFont?
    let node = CATextLayer()
    init(_ parent:CALayer) {
        node.anchorPoint = .zero
        node.truncationMode = .end
        node.isWrapped = false
        parent.addSublayer(node)
    }
    func set(_ value:String, _ font:NSFont, _ color:NSColor, scale:CGFloat) {
        if let previous = node.string as? NSAttributedString, previous.string == value,
           node.contentsScale == scale, lastColor == color, lastFont == font { return }
        lastColor = color
        lastFont = font
        let attrs:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color]
        node.contentsScale = scale
        node.string = NSAttributedString(string:value,attributes:attrs)
    }
}

private final class Cell {
    let holder:CALayer
    let number:Label
    let word:Label
    private var symbol = false
    private var badge:Label?
    private var cloud = false
    init(_ parent:CALayer) {
        holder = layer(parent)
        number = Label(holder)
        word = Label(holder)
    }
    func layout(_ choice:Choice, column:Int, rect:CGRect, digits:Bool, color:NSColor, scale:CGFloat, motion:Motion) {
        symbol = choice.origin == .symbol
        cloud = choice.origin == .cloud
        if cloud {
            if badge == nil { badge = Label(holder) }
            badge?.set("☁︎",NSFont.systemFont(ofSize:13,weight:.medium),color.withAlphaComponent(0.76),scale:scale)
        }
        badge?.node.isHidden = !cloud
        word.node.alignmentMode = symbol ? .center:.left
        word.set(choice.text,symbol ? CandidateView.mathFont:CandidateView.normal,color,scale:scale)
        number.set(String(column+1),CandidateView.indexFont,color.withAlphaComponent(0.88),scale:scale)
        number.node.frame = CGRect(x:7,y:9,width:12,height:18)
        number.node.removeAnimation(forKey:"opacity")
        number.node.opacity = digits ? 1:0
        holder.removeAnimation(forKey:"opacity")
        holder.opacity = 1
        position(rect,motion:motion)
        if choice.origin == .continuation {
            number.node.opacity = 0
            word.node.alignmentMode = .center
            word.node.frame = CGRect(x:4,y:5,width:rect.width-8,height:24)
        }
    }
    func position(_ rect:CGRect, motion:Motion) {
        let box = symbol ? CGRect(x:16,y:3,width:max(0,rect.width-22),height:27)
                         : CGRect(x:20,y:5,width:max(0,rect.width-(cloud ? 44:25)),height:24)
        if cloud, let badge {
            motion.place(badge.node,CGRect(x:rect.width-22,y:7,width:20,height:20))
        }
        motion.place(word.node,box)
        motion.place(holder,rect)
    }
    // Fade just the background. Keep a single stationary copy of the text.
    func tint(_ color:NSColor?, motion:Motion) {
        let old = (holder.presentation() ?? holder).backgroundColor
        guard color != nil || holder.backgroundColor != nil || old != nil else { return }
        holder.removeAnimation(forKey:"tint")
        holder.cornerRadius = 8
        holder.cornerCurve = .continuous
        holder.backgroundColor = color?.cgColor
        guard motion.seconds > 0, old != holder.backgroundColor else { return }
        let fade = CABasicAnimation(keyPath:"backgroundColor")
        fade.fromValue = old ?? color?.withAlphaComponent(0).cgColor
        fade.toValue = holder.backgroundColor ?? old?.copy(alpha:0)
        fade.duration = motion.seconds * 0.85
        fade.timingFunction = CAMediaTimingFunction(controlPoints:0.22,0.46,0.26,1)
        holder.add(fade,forKey:"tint")
    }
}

private final class Line {
    let lower:CALayer
    let upper:CALayer
    let foreground:[Cell]
    let background:[Cell]
    private var marker:CALayer?
    init(_ normal:CALayer,_ selected:CALayer) {
        let base = layer(normal), top = layer(selected)
        lower = base
        upper = top
        background = (0..<5).map { _ in Cell(base) }
        foreground = (0..<5).map { _ in Cell(top) }
    }
    func remove() { lower.removeFromSuperlayer(); upper.removeFromSuperlayer() }
    // One underline per visited row. Moving vertically dissolves between
    // rows without ever dragging a line through the middle of a character.
    func underline(_ rect:CGRect?, color:NSColor, motion:Motion) {
        guard let rect else {
            if let marker { motion.opacity(marker,0,duration:motion.seconds*0.68) }
            return
        }
        if marker == nil {
            let bar = layer(lower)
            bar.cornerRadius = 1.25
            bar.opacity = 0
            marker = bar
        }
        guard let marker else { return }
        let travel = marker.opacity > 0 ? motion : .instant
        marker.backgroundColor = color.cgColor
        travel.place(marker,CGRect(x:rect.minX+7,y:rect.height-3,width:max(0,rect.width-14),height:2.5))
        motion.opacity(marker,1,duration:motion.seconds*0.82)
    }
    func digits(_ show:Bool,animated:Bool) {
        let m:Motion = animated ? Motion(seconds:0.10):.instant
        for c in background+foreground { m.opacity(c.number.node,show ? 1:0,duration:0.09) }
    }
    func move(to rect:CGRect, index:Int, offset:CGFloat, motion:Motion) {
        let entering = (lower.presentation() ?? lower).opacity < 0.015 || lower.bounds.isEmpty
        let lift:CGFloat, stagger:Double, fade:Double
        switch motion.style {
        case .glide: (lift,stagger,fade) = (-4,0.011,0.11)
        case .ripple: (lift,stagger,fade) = (-13,0.026,0.17)
        case .dissolve: (lift,stagger,fade) = (0,0.014,0.19)
        case .glass:
            switch motion.glass {
            case .island: (lift,stagger,fade) = (-11,0.025,0.17)
            case .prism:  (lift,stagger,fade) = (-14,0.031,0.19)
            case .mist:   (lift,stagger,fade) = (-3,0.015,0.22)
            case .quick:  (lift,stagger,fade) = (-4,0.007,0.085)
            }
        }
        for row in [lower,upper] {
            var source: CGRect?
            if motion.seconds > 0 && entering {
                row.opacity = 0
                source = rect.offsetBy(dx:0,dy:offset == 0 ? lift:offset)
            }
            motion.place(row,rect,from:source)
            motion.opacity(row,1,delay:entering ? stagger*Double(index):0,duration:fade)
        }
    }
}

final class CandidateView: NSView {
    var style:PanelStyle = .glide
    var glassFinish = GlassFinish.clear
    var glassProfile = GlassProfile.island
    var glassTransparency = Options.defaultGlassTransparency {
        didSet {
            guard glassTransparency != oldValue, backdrop != nil else { return }
            Motion.transaction { applyBackground() }
        }
    }
    var onExpand: (()->Void)?
    var onPick: ((Int)->Void)?
    var onPage: ((Int)->Void)?
    var onStep: ((Int)->Void)?
    static let normal = NSFont.systemFont(ofSize:16,weight:.medium)
    static let mathFont = NSFont.systemFont(ofSize:19,weight:.medium)
    static let indexFont = NSFont.monospacedDigitSystemFont(ofSize:11,weight:.medium)
    private let pinyinFont = NSFont.systemFont(ofSize:15,weight:.semibold)
    private let small = NSFont.systemFont(ofSize:11.5,weight:.medium)
    private var suggesting:Bool { values.first?.origin == .continuation }
    private var topInset:CGFloat { suggesting ? 5:35 }
    private var titleInset:CGFloat { style == .glass ? 8:0 }
    private let rowHeight:CGFloat = 35
    static let fullHeight:CGFloat = 239
    private let columns = 5

    let surface = CALayer()
    private let body = CALayer()
    private let edgeShadow = CALayer()
    private let penumbra = CALayer()
    private let outside = CALayer()
    let grid = CALayer()
    private let paper = CALayer()
    private let ink = CALayer()
    private let focus = CALayer()
    private var backdrop:GlassBackdrop?
    private lazy var lens = GlassLens(in:grid)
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
    private var subtitle:NSColor { colors.text.withAlphaComponent(backdrop == nil ? 0.73:0.86) }
    var visualFrame:CGRect { (surface.presentation() ?? surface).frame }
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint) -> NSView? {
        // Native glass is decoration. Mouse events still target our grid.
        super.hitTest(point) == nil ? nil:self
    }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        layer?.addSublayer(surface)
        surface.zPosition = 1
        // Exclude the whole interior of the glass from the shadow. A shadow
        // cast directly by the translucent surface also darkens the words.
        for node in [edgeShadow,penumbra,outside] {
            node.anchorPoint = .zero
            node.cornerCurve = .continuous
        }
        penumbra.backgroundColor = NSColor.black.cgColor
        penumbra.shadowColor = NSColor.black.cgColor
        penumbra.shadowRadius = 8
        penumbra.shadowOffset = CGSize(width:0,height:3.5)
        penumbra.shadowOpacity = 1
        outside.borderWidth = 19
        outside.borderColor = NSColor.black.cgColor
        edgeShadow.mask = outside
        edgeShadow.addSublayer(penumbra)
        surface.addSublayer(edgeShadow)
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
        _ = lens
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
    private var background:NSColor {
        let dark = colors.dark
        return NSColor(srgbRed:dark ? 0.145:0.982,green:dark ? 0.145:0.982,
            blue:dark ? 0.155:0.99,alpha:0.987)
    }
    private func applyBackground() {
        guard backdrop != nil else { surface.backgroundColor = background.cgColor; return }
        // The slider controls the wash above the material, never its blur
        // or the text. This also protects existing profiles saved at 100%.
        let amount = CGFloat(glassTransparency)/100
        let transmission:CGFloat
        switch glassProfile {
        case .island: transmission = 0.91
        case .prism: transmission = 0.96
        case .mist: transmission = 0.83
        case .quick: transmission = 0.87
        }
        // A dark panel can sit over a white document. Keep enough contrast
        // for white text without adding the same opaque veil to light mode.
        let dark = colors.dark
        let wash = 1 - transmission * (dark ? 0.67:1) * amount
        let base:CGFloat = dark ? 0.145:0.982
        let tint = base - amount * (dark ? 0.095:0.12)
        surface.backgroundColor = NSColor(white:tint,alpha:wash).cgColor
    }
    func prepare(spelling:String,values:[Choice],page:Int,active:Int,more:Bool,privacy:Bool,expanded:Bool,
                 width maxWidth:CGFloat,minWidth:CGFloat) -> NSSize {
        reuseHiddenLines = self.spelling == spelling && self.expanded && !expanded && !privacy
        self.spelling = spelling; self.values = values; self.page = page; self.active = active
        self.more = more; self.privacy = privacy; self.expanded = expanded
        hover = nil
        frames.removeAll(keepingCapacity:true)
        if suggesting, let suggestion = values.first {
            let w = min(maxWidth-100,width(suggestion.text,Self.normal)+24)
            frames.append(CGRect(x:47,y:0,width:w,height:32))
            return CGSize(width:w+100,height:42)
        }
        let count = expanded && rows > 1 ? columns : max(1,values.count)
        let inset:CGFloat = style == .glass ? 4:0
        let available = max(0,maxWidth-CGFloat(count)*3-12-2*inset)
        var sizes = [CGFloat](repeating:expanded ? 70:0,count:count)
        for (index,choice) in values.enumerated() {
            let i = index % count
            let font = choice.origin == .symbol ? Self.mathFont : Self.normal
            let allowance:CGFloat = choice.origin == .cloud ? 54:35
            sizes[i] = min(expanded ? 320:410,max(sizes[i],width(choice.text,font)+allowance))
        }
        // Short cells donate their unused width to longer phrases. Shrink
        // the widest columns first instead of cutting every cell at one fifth.
        var spare = available
        let order = sizes.indices.sorted { sizes[$0] < sizes[$1] }
        for (n,i) in order.enumerated() {
            sizes[i] = min(sizes[i],floor(spare/CGFloat(count-n)))
            spare -= sizes[i]
        }
        for i in values.indices {
            let col = i%columns, row = i/columns
            let x = inset+CGFloat(6+col*3)+sizes.prefix(col).reduce(0,+)
            frames.append(CGRect(x:x,y:CGFloat(row)*rowHeight,width:sizes[col],height:32))
        }
        let title = min(640,width(spelling,pinyinFont)+max(privacy ? 50:0,values.map{width($0.label,small)}.max() ?? 0)+123+2*titleInset)
        let overall = sizes.reduce(0,+)+CGFloat(9+3*count)+2*inset
        let minimum = expanded && values.contains(where: { $0.detail != nil }) ? 266.0 : 190.0
        return CGSize(width:min(maxWidth,max(overall,title,minimum,minWidth)),
                height:topInset+rowHeight*CGFloat(rows)+(expanded ? 29:3+inset))
    }

    // Keep the material, the profile, and the text clipping path registered
    // even on a mid-flight reversal. Never scale the actual glyphs.
    private func shape(_ end:CGRect, from start:CGRect, radius:CGFloat, old:CGFloat, motion:Motion) {
        motion.place(surface,end,from:start)
        motion.round(surface,from:old,to:radius)
        let a = CGRect(origin:.zero,size:start.size), b = CGRect(origin:.zero,size:end.size)
        motion.place(body,b,from:a)
        motion.round(body,from:old,to:radius)
        if !edgeShadow.isHidden {
            let m = outside.borderWidth
            let outer = b.insetBy(dx:-m,dy:-m), previous = a.insetBy(dx:-m,dy:-m)
            motion.place(edgeShadow,outer,from:previous)
            motion.place(outside,CGRect(origin:.zero,size:outer.size),from:CGRect(origin:.zero,size:previous.size))
            motion.place(penumbra,b.offsetBy(dx:m,dy:m),from:a.offsetBy(dx:m,dy:m))
            motion.round(penumbra,from:old,to:radius)
            motion.round(outside,from:old+m,to:radius+m)
        }
        backdrop?.place(behind:surface,from:start,radius:old,scale:scale,motion:motion)
    }
    func appear(above:Bool) {
        guard Motion.enabled else { return }
        guard style == .glass else { Motion.appear(surface,style:style,above:above); return }
        let end = surface.frame
        let restrained = glassProfile == .mist || glassProfile == .quick
        let dy:CGFloat = suggesting || restrained ? 4:8
        let dx:CGFloat = min(restrained ? 10:28,end.width*0.08)
        let start = CGRect(x:end.minX,y:end.minY+(above ? dy:0),width:end.width-dx,height:end.height-dy)
        let entrance = Motion(seconds:glassProfile.timing.enter,style:.glass,glass:glassProfile)
        shape(end,from:start,radius:surface.cornerRadius,old:min(start.height/2,surface.cornerRadius),motion:entrance)
        if !suggesting {
            entrance.place(controls,controls.frame,from:controls.frame.offsetBy(dx:-dx,dy:0))
        }
        Motion.appear(body,style:style,above:above,glass:glassProfile)
    }
    func render(in rect:CGRect, from start:CGRect, motion:Motion, scale:CGFloat) {
        self.scale = scale
        surface.removeAnimation(forKey:"appear")
        body.removeAnimation(forKey:"appear")
        grid.removeAnimation(forKey:"transition")
        grid.removeAnimation(forKey:"page")
        colors = PanelColors(effectiveAppearance)
        let dark = colors.dark
        let glass = style == .glass
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ||
                    NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let oldRadius = (surface.presentation() ?? surface).cornerRadius
        let radius:CGFloat = glass ? min(glassProfile.radius(expanded:expanded),rect.height/2)
                                  : (style == .ripple ? 18 : (style == .dissolve ? 10:13))
        if glass && !solid {
            if backdrop?.dark != dark || backdrop?.profile != glassProfile {
                backdrop?.remove()
                backdrop = GlassBackdrop(in:self,radius:radius,dark:dark,profile:glassProfile)
            }
        } else if let old = backdrop {
            old.remove()
            backdrop = nil
        }
        let translucent = backdrop != nil
        applyBackground()
        // Keep the shadow at the perimeter and the glyphs sharp.
        surface.shadowOpacity = translucent ? 0:(dark ? 0.46:0.24)
        edgeShadow.isHidden = !translucent
        edgeShadow.opacity = dark ? 0.37 : 0.21
        if glassProfile == .quick { edgeShadow.opacity *= 0.73 }
        focus.cornerRadius = style == .ripple || glass ? 16:8
        hoverPlate.cornerRadius = focus.cornerRadius
        body.borderWidth = 1/scale
        let rim = translucent ? NSColor.white.withAlphaComponent(dark ? 0.20:0.36) :
                                colors.text.withAlphaComponent(dark ? 0.19:0.15)
        body.borderColor = rim.cgColor
        hoverPlate.backgroundColor = (glass ? NSColor.white.withAlphaComponent(dark ? 0.09:0.25)
                                              : colors.accent.withAlphaComponent(0.13)).cgColor
        hoverPlate.isHidden = true
        let singleInk = glass || style == .dissolve
        ink.backgroundColor = colors.accent.cgColor
        paper.zPosition = glass ? 1:0
        ink.isHidden = singleInk
        lens.reflection.isHidden = !glass
        if glass { lens.configure(dark:dark,scale:scale,solid:solid,finish:glassFinish,profile:glassProfile) }
        shape(rect,from:start,radius:radius,old:oldRadius,motion:motion)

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
            line.move(to:frame,index:row,offset:shift,motion:motion)
            line.lower.zPosition = 1
            line.upper.zPosition = 1
            line.upper.isHidden = singleInk
            let travel:Motion = old == nil ? .instant:motion
            for col in 0..<columns {
                let i = row*columns+col
                let base = line.background[col], hot = line.foreground[col]
                base.holder.isHidden = !values.indices.contains(i)
                hot.holder.isHidden = base.holder.isHidden
                guard values.indices.contains(i) else { continue }
                let local = frames[i].offsetBy(dx:0,dy:-frame.minY)
                for cell in singleInk ? [base]:[base,hot] {
                    cell.layout(values[i],column:col,rect:local,digits:row==active/columns,
                                color:cell === hot ? colors.selectionText : colors.text,scale:scale,motion:travel)
                }
                base.tint(style == .dissolve && i == active ? softTint:nil,motion:.instant)
            }
            line.underline(style == .dissolve && row == active/columns && frames.indices.contains(active)
                           ? frames[active]:nil,color:markerColor,motion:travel)
        }
        moveFocus(motion)
        controls.isHidden = suggesting
        if suggesting {
            // This strip has no marked text, digit shortcuts or paging.
            pinyin.set("联想",small,subtitle,scale:scale)
            pinyin.node.frame = CGRect(x:13,y:12,width:32,height:18)
            footer.frame = CGRect(x:rect.width-45,y:12,width:40,height:19)
            hint.set("Tab ⇥",small,subtitle,scale:scale)
            hint.node.frame = footer.bounds
            pageHint.node.string = nil
            Motion.instant.opacity(footer,1)
            settle(in:rect)
            return
        }
        pinyin.set(spelling,pinyinFont,colors.text.withAlphaComponent(0.91),scale:scale)
        controls.masksToBounds = false
        motion.place(controls,CGRect(x:rect.width-92-titleInset,y:0,width:92,height:topInset))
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
    private var markerColor:NSColor {
        colors.dark ? NSColor(srgbRed:0.46,green:0.77,blue:1,alpha:1):colors.accent
    }
    private var softTint:NSColor { markerColor.withAlphaComponent(colors.dark ? 0.19:0.115) }
    private func moveFocus(_ motion:Motion, previous:Int? = nil) {
        let rect = frames.indices.contains(active) ? frames[active] : .zero
        switch style {
        case .glass:
            lens.place(at:rect,motion:motion,selecting:previous != nil)
            backdrop?.follow(CGPoint(x:rect.midX,y:rect.midY+topInset),in:surface.bounds.size,duration:motion.seconds)
        case .dissolve:
            guard let previous, previous != active else { return }
            let old = lines[startRow+previous/columns], next = lines[startRow+active/columns]
            old?.background[previous%columns].tint(nil,motion:motion)
            next?.background[active%columns].tint(softTint,motion:motion)
            if old !== next { old?.underline(nil,color:markerColor,motion:motion) }
            next?.underline(rect,color:markerColor,motion:motion)
        case .glide, .ripple:
            motion.place(focus,rect)
        }
    }
    private func header(_ motion:Motion) {
        let label = privacy ? "隐私模式" : (values.indices.contains(active) ? values[active].label:"")
        caption.set(label,small,subtitle,scale:scale)
        let captionWidth = width(label,small)
        caption.node.frame = CGRect(x:-2-captionWidth,y:9,width:captionWidth+2,height:18)
        motion.place(pinyin.node,CGRect(x:13+titleInset,y:6,width:max(0,body.bounds.width-114-captionWidth-2*titleInset),height:25))
        let dim = colors.text.withAlphaComponent(0.24)
        left.strokeColor = (page > 0 || active > 0 ? subtitle:dim).cgColor
        right.strokeColor = (more || active+1 < values.count ? subtitle:dim).cgColor
        disclosure.strokeColor = subtitle.cgColor
    }
    private func help() {
        let i = hover ?? active
        let long = values.indices.contains(i) && values[i].origin != .symbol && width(values[i].text,Self.normal) > frames[i].width-25
        let detail = values.indices.contains(i) ? values[i].detail : nil
        hint.set(long ? values[i].text : (detail ?? "方向键移动   ·   空格确认   ·   Esc 收起"),small,subtitle,scale:scale)
        let showPages = (page > 0 || more) && footer.bounds.width > 325
        pageHint.set(showPages ? "− / = 翻页" : "",small,subtitle,scale:scale)
        hint.node.frame = CGRect(x:13+titleInset,y:0,width:footer.bounds.width-(showPages ? 98:26)-2*titleInset,height:19)
        pageHint.node.alignmentMode = .right
        pageHint.node.frame = CGRect(x:footer.bounds.width-87-titleInset,y:0,width:73,height:19)
    }
    func settle(in rect:CGRect) {
        surface.frame = rect
        backdrop?.finish(at:rect)
        // Reopening the same composition can reuse the four fully clipped rows.
        if reuseHiddenLines { return }
        for (id,line) in lines where !currentRows.contains(id) {
            line.remove()
            lines.removeValue(forKey:id)
        }
    }
    func clear() {
        backdrop?.finish()
        lens.reflection.removeAllAnimations()
        for line in lines.values { line.remove() }
        lines.removeAll()
        frames.removeAll()
        values.removeAll()
        spelling = ""
        lastMove = 0
        hover = nil
        lastScroll = 0
        for l in [surface,body,edgeShadow,penumbra,outside,grid,controls,footer,focus,hoverPlate,disclosure] { l.removeAllAnimations() }
        for item in [pinyin,caption,hint] { item.node.string = nil }
    }
    func select(_ index:Int) -> Bool {
        guard frames.indices.contains(index) else { return false }
        let old = active
        let now = CACurrentMediaTime()
        let slide = Motion.selection(style,interval:now-lastMove,glass:glassProfile)
        lastMove = now
        active = index
        hover = nil
        Motion.transaction {
            hoverPlate.isHidden = true
            moveFocus(slide,previous:old)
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
        let gridFrame = (grid.presentation() ?? grid).frame
        guard gridFrame.contains(p) else { return nil }
        let local = CGPoint(x:p.x-gridFrame.minX,y:p.y-gridFrame.minY)
        for i in frames.indices {
            guard let row = lines[startRow+i/columns] else { continue }
            let visible = row.lower.presentation() ?? row.lower
            guard visible.opacity > 0.12 else { continue }
            let origin = visible.frame.origin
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
            hoverPlate.isHidden = next == nil || (style == .glass && next == active)
            if let i = next { hoverPlate.frame = frames[i] }
            if let backdrop, frames.indices.contains(next ?? active) {
                let rect = frames[next ?? active]
                backdrop.follow(CGPoint(x:rect.midX,y:rect.midY+topInset),in:surface.bounds.size,duration:Motion.enabled ? 0.18:0)
            }
            if expanded { help() }
        }
    }
    override func mouseMoved(with event:NSEvent) { highlight(item(point(event))) }
    override func mouseExited(with event:NSEvent) { highlight(nil) }
    override func mouseDown(with event:NSEvent) {
        let p = point(event), w = visualFrame.width
        if suggesting {
            if CGRect(origin:.zero,size:visualFrame.size).contains(p) { onPick?(0) }
            return
        }
        guard CGRect(origin:.zero,size:visualFrame.size).contains(p) else { return }
        if let i = item(p) { onPick?(i) }
        else if p.y < topInset && p.x >= w-26-titleInset { onExpand?() }
        else if p.y < topInset && p.x > w-89-titleInset { onStep?(p.x < w-56-titleInset ? -1:1) }
    }
    override func scrollWheel(with event:NSEvent) {
        guard !suggesting else { return }
        if event.timestamp-lastScroll > 0.22 && abs(event.scrollingDeltaY)>0.4 {
            lastScroll = event.timestamp; onPage?(event.scrollingDeltaY > 0 ? -1:1)
        }
    }
}
