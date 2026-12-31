import AppKit
import QuartzCore

/// A single system material behind the text, never one blur per candidate.
/// Its frame tracks the moving panel, even when a fold reverses above the caret.
final class GlassBackdrop {
    private final class Backing:NSView {
        override var isFlipped:Bool { true }
    }
    private let view = Backing(frame:.zero)
    private let aperture = CALayer()
    private let bevel = CAGradientLayer()
    private let outline = CALayer()
    private let rim = CAGradientLayer()
    private let rimMask = CALayer()
    private let gleam = CAGradientLayer()
    private var destination = CGRect.zero

    let dark:Bool
    init(in host:NSView, radius:CGFloat,dark:Bool) {
        self.dark = dark
        let material:NSView
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame:.zero)
            // Diffuse small details across the whole panel, even at the
            // highest translucency. Let the system refract the outer edge.
            glass.style = .regular
            glass.tintColor = nil
            glass.cornerRadius = radius
            glass.contentView = NSView(frame:.zero)
            material = glass
        } else {
            material = Self.material(in:host,radius:radius)
        }
        #else
        material = Self.material(in:host,radius:radius)
        #endif
        view.wantsLayer = true
        aperture.cornerRadius = radius
        aperture.cornerCurve = .continuous
        aperture.backgroundColor = NSColor.black.cgColor
        for layer in [aperture,rim,rimMask,gleam,bevel,outline] { layer.anchorPoint = .zero }
        view.layer?.mask = aperture
        material.autoresizingMask = [.width,.height]
        view.addSubview(material)
        // The diffused centre stays intact. A broad, faint inner curve and
        // a narrow outer reflection have opposite slopes at the shoulders.
        func white(_ a:CGFloat) -> CGColor { NSColor.white.withAlphaComponent(a).cgColor }
        func neutral(_ a:CGFloat) -> CGColor { NSColor.black.withAlphaComponent(a).cgColor }
        let peak:CGFloat = dark ? 0.28:0.74
        rim.type = .conic
        rim.startPoint = CGPoint(x:0.5,y:0.5)
        rim.endPoint = CGPoint(x:0.82,y:0.06)
        rim.colors = [white(peak),white(0.03),neutral(0.08),white(0.02),white(peak*0.72),
                      white(0.04),neutral(0.09),white(0.01),white(peak)]
        rim.locations = [0,0.09,0.19,0.31,0.5,0.58,0.70,0.84,1]
        rimMask.cornerRadius = radius
        rimMask.cornerCurve = .continuous
        rimMask.borderWidth = 3.5
        rimMask.borderColor = NSColor.black.cgColor
        rim.mask = rimMask
        rim.zPosition = 1
        view.layer?.addSublayer(rim)

        // A travelling patch of light follows the selection instead of
        // running a loop. The letters sit above this layer, never inside it.
        gleam.type = .radial
        gleam.colors = [white(dark ? 0.15:0.54),white(dark ? 0.04:0.17),white(0)]
        gleam.locations = [0,0.38,1]
        gleam.cornerCurve = .continuous
        gleam.cornerRadius = radius
        gleam.masksToBounds = true
        gleam.zPosition = 1
        view.layer?.addSublayer(gleam)
        // Thin opposing reflections define the silhouette on both a blank
        // page and a busy wallpaper. No bitmap or screen capture is involved.
        bevel.type = .conic
        bevel.startPoint = CGPoint(x:0.50,y:0.50)
        bevel.endPoint = CGPoint(x:0.17,y:0.90)
        bevel.zPosition = 2
        let light = NSColor.white.withAlphaComponent(0.95).cgColor
        let dim = NSColor.black.withAlphaComponent(0.22).cgColor
        let half = NSColor.white.withAlphaComponent(0.26).cgColor
        bevel.colors = [light,half,dim,half,light,half,dim,half,light]
        bevel.locations = [0,0.12,0.22,0.33,0.5,0.62,0.74,0.87,1]
        outline.cornerRadius = radius
        outline.cornerCurve = .continuous
        outline.borderWidth = 1.25
        outline.borderColor = NSColor.black.cgColor
        bevel.mask = outline
        view.layer?.addSublayer(bevel)
        host.addSubview(view,positioned:.below,relativeTo:nil)
    }
    /// Move the two specular arcs towards the active cell. No recurring
    /// animation runs once the selection and the panel have come to rest.
    func follow(_ point:CGPoint, in size:CGSize, duration:Double) {
        let x = min(1,max(0,point.x/max(1,size.width)))
        let y = min(1,max(0,point.y/max(1,size.height)))
        func move(_ gradient:CAGradientLayer,_ key:String,_ point:CGPoint) {
            let live = gradient.presentation() ?? gradient
            let old = key == "startPoint" ? live.startPoint:live.endPoint
            gradient.removeAnimation(forKey:key)
            if key == "startPoint" { gradient.startPoint = point } else { gradient.endPoint = point }
            guard duration > 0 && old != point else { return }
            let drift = CABasicAnimation(keyPath:key)
            drift.fromValue = old
            drift.toValue = point
            drift.duration = duration
            drift.timingFunction = CAMediaTimingFunction(controlPoints:0.17,0.79,0.27,1)
            gradient.add(drift,forKey:key)
        }
        move(bevel,"endPoint",CGPoint(x:0.06+0.54*x,y:0.98-0.19*y))
        move(rim,"endPoint",CGPoint(x:0.62+0.31*x,y:0.02+0.22*y))
        let top = 0.36*(y-0.5)
        move(gleam,"startPoint",CGPoint(x:x,y:top))
        move(gleam,"endPoint",CGPoint(x:x+0.41,y:top+0.68))
    }
    private static func material(in host:NSView,radius:CGFloat) -> NSView {
        let blur = NSVisualEffectView(frame:.zero)
        blur.material = .popover
        blur.blendingMode = host.window is NSPanel ? .behindWindow:.withinWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = radius
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        return blur
    }
    func place(behind layer:CALayer, from origin:CGRect, motion:Motion) {
        destination = layer.frame
        layout(start:origin,end:destination,motion:motion)
    }
    private func layout(start:CGRect,end:CGRect,motion:Motion) {
        // Sample the backing once at the swept size. Animate its opaque
        // aperture and reflections in the exact transaction as the glyphs.
        // Reading the previous display frame here produces a second rim.
        let outer = motion.seconds > 0 ? start.union(end).insetBy(dx:-3,dy:-4) : end
        view.frame = outer
        let from = start.offsetBy(dx:-outer.minX,dy:-outer.minY)
        let to = end.offsetBy(dx:-outer.minX,dy:-outer.minY)
        for layer in [aperture,gleam,rim,bevel] { motion.place(layer,to,from:from) }
        for mask in [rimMask,outline] {
            motion.place(mask,CGRect(origin:.zero,size:to.size),from:CGRect(origin:.zero,size:from.size))
        }
    }
    func finish(at rect:CGRect? = nil) {
        destination = rect ?? destination
        if view.frame != destination { layout(start:destination,end:destination,motion:.instant) }
    }
    func remove() {
        finish()
        view.removeFromSuperview()
    }
}

/// Use one native glass surface. A clear moving lens below the text catches
/// two narrow highlights on opposing sides, leaving its centre transparent.
final class GlassLens {
    let reflection = CAGradientLayer()
    private let edge = CAGradientLayer()
    private let ring = CALayer()
    init(in grid:CALayer) {
        for layer in [reflection,edge,ring] {
            layer.anchorPoint = .zero
            layer.cornerCurve = .continuous
            layer.cornerRadius = 16
        }
        reflection.startPoint = CGPoint(x:0.21,y:0)
        reflection.endPoint = CGPoint(x:0.59,y:1)
        reflection.locations = [0,0.06,0.18,0.82,0.94,1]
        reflection.shadowOffset = CGSize(width:0,height:0.65)
        reflection.shadowColor = NSColor.black.cgColor
        reflection.isHidden = true
        edge.type = .conic
        edge.startPoint = CGPoint(x:0.5,y:0.5)
        edge.endPoint = CGPoint(x:0.25,y:0.08)
        edge.locations = [0,0.085,0.22,0.39,0.51,0.62,0.77,0.90,1]
        edge.mask = ring
        ring.borderColor = NSColor.black.cgColor
        reflection.addSublayer(edge)
        grid.addSublayer(reflection)
    }
    func configure(dark:Bool,scale:CGFloat,solid:Bool,finish:GlassFinish) {
        func shine(_ alpha:CGFloat) -> CGColor { NSColor.white.withAlphaComponent(alpha).cgColor }
        func shade(_ alpha:CGFloat) -> CGColor { NSColor.black.withAlphaComponent(alpha).cgColor }
        // No painted lens centre or filled shadow. Only the rim catches
        // light, leaving the diffused material below the word unchanged.
        let thin = finish == .hairline
        let deep = finish == .drop
        reflection.shadowOpacity = thin ? 0 : deep ? 0.21 : 0.14
        reflection.shadowRadius = deep ? 1.9 : 1.15
        reflection.borderColor = dark ? shine(solid ? 0.78:0.38) : shade(solid ? 0.68:0.22)
        reflection.borderWidth = solid ? 1.5 : thin ? 1 : 1/scale
        let glow:CGFloat = thin ? 0 : deep ? 0.88:0.46
        reflection.colors = [shine(glow),shine(glow*0.35),shine(0),shine(0),shine(glow*0.21),shine(glow)]
        ring.borderWidth = thin ? 1/scale : deep ? 2:1.15
        edge.opacity = thin ? 0.40:1
        let low = dark ? shine(0.16):shade(deep ? 0.18:0.14)
        edge.colors = [shine(1),shine(0.74),low,shine(0.38),shine(1),
                       shine(0.52),low,shine(0.49),shine(1)]
    }
    func place(at end:CGRect, motion:Motion, selecting:Bool) {
        let from = (reflection.presentation() ?? reflection).frame
        let moving = selecting && motion.seconds > 0 && !from.isEmpty && from != end
        let layout = moving ? Motion.instant:motion
        layout.place(reflection,end,from:from)
        for node in [edge,ring] {
            layout.place(node,CGRect(origin:.zero,size:end.size),from:CGRect(origin:.zero,size:from.size))
        }
        reflection.removeAnimation(forKey:"glint")
        edge.removeAnimation(forKey:"light")
        guard moving else { return }

        // Sample a damped step. At peak speed the leading edge travels a
        // little further, and the trailing edge catches it on arrival.
        let dx = end.midX-from.midX, dy = end.midY-from.midY
        let stretch = min(25,abs(dx)*0.31), rise = min(5,abs(dy)*0.14)
        let count = Int(ceil(motion.seconds*120))
        var positions = [NSValue](), sizes = [NSValue]()
        for i in 0...count {
            let t = CGFloat(i)/CGFloat(count)
            let progress = i == count ? 1 : 1-exp(-6.9*t)*(cos(5.6*t)+6.9/5.6*sin(5.6*t))
            let pull = pow(sin(.pi*min(1,t/0.53)),2)
            let w = max(1,from.width + (end.width-from.width)*progress + (stretch-rise)*pull)
            let h = from.height + (end.height-from.height)*progress + (rise-stretch*0.082)*pull
            let point = CGPoint(x:from.midX+dx*progress-w/2,y:from.midY+dy*progress-h/2)
            positions.append(NSValue(point:point))
            sizes.append(NSValue(rect:CGRect(x:0,y:0,width:w,height:h)))
        }
        for (property,values) in [("position",positions),("bounds",sizes)] {
            let animation = CAKeyframeAnimation(keyPath:property)
            animation.values = values
            animation.duration = motion.seconds
            reflection.add(animation,forKey:property)
            if property == "bounds" {
                edge.add(animation,forKey:property)
                ring.add(animation,forKey:property)
            }
        }
        let glint = CAKeyframeAnimation(keyPath:"startPoint")
        let x:CGFloat = dx < 0 ? 0.82:0.02
        glint.values = [NSValue(point:reflection.startPoint),NSValue(point:CGPoint(x:x,y:0.22)),
                        NSValue(point:reflection.startPoint)]
        glint.keyTimes = [0,0.29,1]
        glint.duration = motion.seconds
        reflection.add(glint,forKey:"glint")
        let shift = CAKeyframeAnimation(keyPath:"endPoint")
        let leading = CGPoint(x:dx < 0 ? 0.04:0.73,y:dy > 0 ? 0.21:0.04)
        shift.values = [NSValue(point:edge.endPoint),NSValue(point:leading),NSValue(point:edge.endPoint)]
        shift.keyTimes = glint.keyTimes
        shift.duration = motion.seconds
        edge.add(shift,forKey:"light")
    }
}
