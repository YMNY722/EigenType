import AppKit
import QuartzCore

/// The input controller always uses the final selection. Only the visible
/// layers interpolate, so pressing Space during a transition never queues.
struct Motion {
    static var enabled: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let instant = Motion(seconds:0)
    let seconds: CFTimeInterval
    let style: PanelStyle
    private let start = CACurrentMediaTime()
    private var velocity:CGFloat = 0
    private var distance:CGFloat = 0
    init(seconds:Double, style:PanelStyle = .glide) {
        self.seconds = seconds
        self.style = style
    }

    // Reversing a spring retains its actual position and velocity.
    func fold(_ style:PanelStyle, open:Bool, from height:CGFloat, to goal:CGFloat) -> Motion {
        guard Self.enabled else { return .instant }
        let travel = goal-height
        let fraction = min(abs(travel)/166,1)
        let duration: Double
        switch style {
        case .glide: duration = open ? 0.222 : 0.174
        case .ripple: duration = open ? 0.368 : 0.288
        case .dissolve: duration = open ? 0.274 : 0.216
        case .glass: duration = open ? 0.352 : 0.284
        }
        var next = Motion(seconds:duration * (0.62+0.38*sqrt(fraction)),style:style)
        next.distance = travel
        let t = CACurrentMediaTime()-start
        if (style == .ripple || style == .glass) && self.style == style && t < seconds && abs(travel)>2 {
            let omega = 8.5/seconds, decay = 0.80*omega
            let frequency = sqrt(omega*omega-decay*decay)
            let speed = exp(-decay*t)*(velocity*cos(frequency*t) +
                (omega*omega-decay*velocity)*sin(frequency*t)/frequency)
            next.velocity = max(-9,min(0,speed*distance/travel))
        }
        return next
    }

    /// Only morph a single row anchored on the same side of the same line.
    /// Moving the caret to a new line must reposition the panel immediately.
    static func typing(_ style:PanelStyle, from old:CGRect, to next:CGRect) -> Motion {
        guard style == .glass || style == .dissolve, enabled, abs(old.width-next.width)>1,
              abs(old.minY-next.minY)<2, abs(old.height-next.height)<1,
              min(abs(old.minX-next.minX),abs(old.maxX-next.maxX))<4 else { return .instant }
        return Motion(seconds:0.115+min(0.055,abs(next.width-old.width)/1800),style:style)
    }
    static func selection(_ style:PanelStyle, interval:Double) -> Motion {
        guard enabled else { return .instant }
        let repeating = interval < 0.1
        let seconds:Double
        switch style {
        case .glide: seconds = repeating ? 0.076 : 0.144
        case .ripple: seconds = repeating ? 0.113 : 0.237
        case .dissolve: seconds = min(0.215,max(0.082,interval*1.48))
        case .glass: seconds = repeating ? min(0.152,max(0.064,interval*3.4)) : 0.298
        }
        return Motion(seconds:seconds,style:style)
    }
    static func transaction(_ changes:()->Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }

    private func animate(_ layer:CALayer, _ key:String, from:Any, to:Any) {
        let animation: CABasicAnimation
        if style == .ripple || style == .glass {
            let spring = CASpringAnimation(keyPath:key)
            let omega = CGFloat(8.5/seconds)
            spring.mass = 1
            spring.stiffness = omega*omega
            spring.damping = 1.60*omega
            spring.initialVelocity = velocity
            animation = spring
        } else {
            animation = CABasicAnimation(keyPath:key)
            animation.timingFunction = style == .dissolve
                ? CAMediaTimingFunction(controlPoints:0.23,0.68,0.25,1)
                : CAMediaTimingFunction(controlPoints:0.19,0.76,0.22,1)
        }
        animation.duration = seconds
        animation.fromValue = from
        animation.toValue = to
        layer.add(animation,forKey:key)
    }
    func place(_ layer:CALayer, _ rect:CGRect, from source:CGRect? = nil) {
        let start = source ?? (seconds > 0 ? (layer.presentation() ?? layer).frame : rect)
        layer.removeAnimation(forKey:"position")
        layer.removeAnimation(forKey:"bounds")
        layer.frame = rect
        guard seconds > 0 else { return }
        let origin = CGPoint(x:start.minX + start.width*layer.anchorPoint.x,
                             y:start.minY + start.height*layer.anchorPoint.y)
        if origin != layer.position { animate(layer,"position",from:origin,to:layer.position) }
        if start.size != rect.size {
            animate(layer,"bounds",from:CGRect(origin:.zero,size:start.size),to:layer.bounds)
        }
    }

    func disclose(_ layer:CAShapeLayer, open:Bool) {
        let old = (layer.presentation() ?? layer).path
        let path = CGMutablePath()
        let bend:CGFloat = open ? -2:2
        path.move(to:CGPoint(x:2,y:6-bend))
        path.addLine(to:CGPoint(x:6,y:6+bend))
        path.addLine(to:CGPoint(x:10,y:6-bend))
        layer.removeAnimation(forKey:"path")
        layer.path = path
        guard seconds > 0, let old else { return }
        let morph = CABasicAnimation(keyPath:"path")
        morph.fromValue = old
        morph.toValue = path
        morph.duration = seconds*0.78
        morph.timingFunction = CAMediaTimingFunction(controlPoints:0.20,0.59,0.19,1)
        layer.add(morph,forKey:"path")
    }

    func opacity(_ layer:CALayer, _ value:Float, delay:Double = 0, duration:Double = 0.105) {
        let start = (layer.presentation() ?? layer).opacity
        layer.removeAnimation(forKey:"opacity")
        layer.opacity = value
        guard seconds > 0, value != start else { return }
        let fade = CABasicAnimation(keyPath:"opacity")
        fade.fromValue = start
        fade.toValue = value
        fade.duration = max(0.01,min(duration,seconds-delay))
        fade.timingFunction = CAMediaTimingFunction(controlPoints:0.24,0.36,0.24,1)
        if delay > 0 {
            fade.beginTime = layer.convertTime(CACurrentMediaTime(),from:nil) + delay
            fade.fillMode = .backwards
        }
        layer.add(fade,forKey:"opacity")
    }

    static func appear(_ layer:CALayer, style:PanelStyle, above:Bool) {
        guard enabled else { return }
        let fade = CABasicAnimation(keyPath:"opacity")
        fade.fromValue = style == .dissolve ? 0.38 : (style == .glass ? 0.82 : 0.52)
        fade.toValue = 1
        let slide = CABasicAnimation(keyPath:"transform.translation.y")
        let dy = style == .ripple ? 6 : (style == .glide ? 3 : 0)
        slide.fromValue = above ? dy : -dy
        slide.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [fade,slide]
        group.duration = style == .glide ? 0.115 : 0.19
        group.timingFunction = CAMediaTimingFunction(controlPoints:0.21,0.74,0.23,1)
        layer.add(group,forKey:"appear")
    }

    // Retain the outgoing pixels for the handoff. A full-width push would
    // move the characters too far to follow when paging through long phrases.
    static func turn(_ layer:CALayer, style:PanelStyle, direction:Int) {
        guard enabled else { return }
        if style == .dissolve {
            let fade = CABasicAnimation(keyPath:"opacity")
            fade.fromValue = 0.55
            fade.toValue = 1
            fade.duration = 0.165
            fade.timingFunction = CAMediaTimingFunction(controlPoints:0.23,0.55,0.26,1)
            layer.add(fade,forKey:"page")
            return
        }
        if style == .glass {
            // Never cross-fade two pages of glyphs on translucent glass.
            let shift = CABasicAnimation(keyPath:"transform.translation.x")
            shift.fromValue = direction * 5
            shift.toValue = 0
            shift.duration = 0.145
            shift.timingFunction = CAMediaTimingFunction(controlPoints:0.18,0.78,0.24,1)
            layer.add(shift,forKey:"page")
            return
        }
        let blend = CATransition()
        blend.type = .fade
        blend.duration = style == .ripple ? 0.168 : 0.116
        blend.timingFunction = CAMediaTimingFunction(name:.easeOut)
        layer.add(blend,forKey:"transition")
        let drift = CABasicAnimation(keyPath:"transform.translation.x")
        drift.fromValue = direction * (style == .ripple ? 16 : 9)
        drift.toValue = 0
        drift.duration = blend.duration
        drift.timingFunction = CAMediaTimingFunction(controlPoints:0.18,0.65,0.2,1)
        layer.add(drift,forKey:"page")
    }
}
