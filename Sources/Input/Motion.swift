import AppKit
import QuartzCore

/// A single native spring drives the visible surface and all of its contents.
/// Model geometry is always final, allowing a keystroke to commit immediately.
struct Motion {
    static var enabled: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let instant = Motion(seconds:0)
    let seconds: CFTimeInterval

    private let start = CACurrentMediaTime()
    private var velocity:CGFloat = 0
    private var distance:CGFloat = 0
    init(seconds:Double) { self.seconds = seconds }

    /// Carry the velocity of an unfinished spring into a reversal. The velocity
    /// used by CASpringAnimation is relative to the *new* travel distance.
    func fold(open:Bool, from height:CGFloat, to goal:CGFloat) -> Motion {
        let travel = goal-height
        let fraction = min(abs(travel)/166,1)
        var next = Motion(seconds:(open ? 0.30:0.245) * (0.62+0.38*sqrt(fraction)))
        next.distance = travel
        let t = CACurrentMediaTime()-start
        if t < seconds, abs(travel)>2 {
            let omega = 7.8/seconds, decay = 0.94*omega
            let frequency = sqrt(omega*omega-decay*decay)
            let speed = exp(-decay*t)*(velocity*cos(frequency*t) +
                (omega*omega-decay*velocity)*sin(frequency*t)/frequency)
            next.velocity = max(-13,min(0,speed*distance/travel))
        }
        return next
    }

    static func transaction(_ changes:()->Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }

    /// Near-critical damping with a short, soft landing. Do not enqueue
    /// animations. A reverse transition takes over the in-flight visual state.
    private func spring(_ layer:CALayer, _ key:String, from:Any, to:Any) {
        layer.removeAnimation(forKey:key)
        guard seconds > 0 else { return }
        let animation = CASpringAnimation(keyPath:key)
        let omega = CGFloat(7.8/seconds)
        animation.mass = 1
        animation.stiffness = omega*omega
        animation.damping = 1.88*omega
        animation.initialVelocity = velocity
        animation.duration = seconds
        animation.fromValue = from
        animation.toValue = to
        layer.add(animation,forKey:key)
    }

    func place(_ layer:CALayer, _ rect:CGRect, from source:CGRect? = nil) {
        if seconds == 0 {
            layer.removeAnimation(forKey:"position")
            layer.removeAnimation(forKey:"bounds")
            layer.frame = rect
            return
        }
        let start = source ?? (layer.presentation() ?? layer).frame
        layer.frame = rect
        let origin = CGPoint(x:start.minX + start.width*layer.anchorPoint.x,
                             y:start.minY + start.height*layer.anchorPoint.y)
        if origin != layer.position {
            spring(layer,"position",from:origin,to:layer.position)
        } else { layer.removeAnimation(forKey:"position") }
        if start.size != rect.size {
            spring(layer,"bounds",from:CGRect(origin:.zero,size:start.size),to:layer.bounds)
        } else { layer.removeAnimation(forKey:"bounds") }
    }

    func disclose(_ layer:CAShapeLayer, open:Bool) {
        // Morph the three vertices rather than scaling a stroke through zero.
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
        fade.duration = min(duration,seconds)
        fade.timingFunction = CAMediaTimingFunction(controlPoints:0.24,0.36,0.24,1)
        if delay > 0 {
            fade.beginTime = layer.convertTime(CACurrentMediaTime(),from:nil) + delay
            fade.fillMode = .backwards
        }
        layer.add(fade,forKey:"opacity")
    }

    static func shift(_ layer:CALayer, x:CGFloat = 0, y:CGFloat = 0) {
        guard enabled else { return }
        let fade = CABasicAnimation(keyPath:"opacity")
        fade.fromValue = 0.38
        fade.toValue = 1
        let slide = CABasicAnimation(keyPath:"transform.translation")
        slide.fromValue = NSValue(point:CGPoint(x:x,y:y))
        slide.toValue = NSValue(point:.zero)
        let group = CAAnimationGroup()
        group.animations = [fade,slide]
        group.duration = 0.13
        group.timingFunction = CAMediaTimingFunction(controlPoints:0.21,0.74,0.23,1)
        layer.add(group,forKey:"appear")
    }
}
