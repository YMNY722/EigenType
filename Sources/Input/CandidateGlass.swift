import AppKit
import CoreImage
import QuartzCore

/// A single system material behind the text, never one blur per candidate.
/// Its frame tracks the moving panel, even when a fold reverses above the caret.
final class GlassBackdrop {
    private final class Backing:NSView {
        override var isFlipped:Bool { true }
    }
    private let view = Backing(frame:.zero)
    private let aperture = CALayer()
    private let material:NSView
    private let bevel = CAGradientLayer()
    private let outline = CALayer()
    private let rim = CAGradientLayer()
    private let rimMask = CALayer()
    private let gleam = CAGradientLayer()
    private let caustic = CAGradientLayer()
    private let frost = CAGradientLayer()
    private let grain = CALayer()
    private var destination = CGRect.zero
    private var radius:CGFloat

    // A single stationary film, shared by the panel and its previews. The
    // texture is never rescaled with the spring, so the frost cannot shimmer.
    private static let texture:CGImage? = {
        let width = 3840, height = 512
        var bytes = Data(count:width*height)
        bytes.withUnsafeMutableBytes { buffer in
            if let address = buffer.baseAddress { arc4random_buf(address,buffer.count) }
        }
        guard let provider = CGDataProvider(data:bytes as CFData) else { return nil }
        return CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:width,
                       space:CGColorSpaceCreateDeviceGray(),bitmapInfo:[],provider:provider,decode:nil,
                       shouldInterpolate:false,intent:.defaultIntent)
    }()

    let dark:Bool
    let profile:GlassProfile
    init(in host:NSView, radius:CGFloat,dark:Bool,profile:GlassProfile,badge:Bool = false) {
        self.dark = dark
        self.profile = profile
        self.radius = radius
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame:.zero)
            glass.wantsLayer = true
            // The small language badge needs a denser material behind its glyph.
            glass.style = badge ? .regular:.clear
            glass.tintColor = nil
            glass.cornerRadius = radius
            glass.contentView = NSView(frame:.zero)
            // Keep the native refracting shoulder visible. Only the inner
            // reading area of the matte profile gets extra diffusion.
            if !badge && profile == .mist, let blur = CIFilter(name:"CIGaussianBlur") {
                blur.setValue(4,forKey:kCIInputRadiusKey)
                frost.backgroundFilters = [blur]
                frost.masksToBounds = true
            }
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
        for layer in [aperture,rim,rimMask,gleam,bevel,outline,frost,grain] { layer.anchorPoint = .zero }
        view.layer?.mask = aperture
        material.autoresizingMask = [.width,.height]
        view.addSubview(material)
        // The diffused centre stays intact. A broad, faint inner curve and
        // a narrow outer reflection have opposite slopes at the shoulders.
        func white(_ a:CGFloat) -> CGColor { NSColor.white.withAlphaComponent(a).cgColor }
        func neutral(_ a:CGFloat) -> CGColor { NSColor.black.withAlphaComponent(a).cgColor }
        // Diffuse a little more light at the shoulders, not behind the type.
        frost.startPoint = CGPoint(x:0.46,y:0)
        frost.endPoint = CGPoint(x:0.54,y:1)
        frost.colors = [white(dark ? 0.21:0.66),white(dark ? 0.055:0.16),white(0),
                        neutral(dark ? 0.06:0.032),white(dark ? 0.13:0.46)]
        frost.locations = [0,0.18,0.53,0.88,1]
        frost.zPosition = 1
        view.layer?.addSublayer(frost)
        grain.contents = Self.texture
        grain.contentsGravity = .topLeft
        grain.opacity = profile == .mist ? 0.041 : 0.018
        grain.zPosition = 1
        view.layer?.addSublayer(grain)

        let peak:CGFloat = dark ? 0.40:0.92
        rim.type = .conic
        rim.startPoint = CGPoint(x:0.5,y:0.5)
        rim.endPoint = CGPoint(x:0.82,y:0.06)
        rim.colors = [white(peak),white(0.08),neutral(0.07),white(0.04),white(peak*0.82),
                      white(0.07),neutral(0.09),white(0.04),white(peak)]
        rim.locations = [0,0.09,0.19,0.31,0.5,0.58,0.70,0.84,1]
        rimMask.cornerRadius = radius
        rimMask.cornerCurve = .continuous
        rimMask.borderWidth = 4.5
        rimMask.borderColor = NSColor.black.cgColor
        rim.mask = rimMask
        rim.zPosition = 2
        view.layer?.addSublayer(rim)

        // A travelling patch of light follows the selection instead of
        // running a loop. The letters sit above this layer, never inside it.
        gleam.type = .radial
        gleam.colors = [white(dark ? 0.23:0.68),white(dark ? 0.065:0.22),white(0)]
        gleam.locations = [0,0.38,1]
        gleam.zPosition = 1
        view.layer?.addSublayer(gleam)
        // Thin opposing reflections define the silhouette on both a blank
        // page and a busy wallpaper without sampling the user's screen.
        bevel.type = .conic
        bevel.startPoint = CGPoint(x:0.50,y:0.50)
        bevel.endPoint = CGPoint(x:0.17,y:0.90)
        bevel.zPosition = 3
        let light = white(1)
        let dim = neutral(dark ? 0.20:0.16)
        let half = white(dark ? 0.31:0.42)
        bevel.colors = [light,half,dim,half,light,half,dim,half,light]
        bevel.locations = [0,0.12,0.22,0.33,0.5,0.62,0.74,0.87,1]
        outline.cornerRadius = radius
        outline.cornerCurve = .continuous
        outline.borderWidth = 1.1
        outline.borderColor = NSColor.black.cgColor
        bevel.mask = outline
        view.layer?.addSublayer(bevel)
        // A white page has very little colour to refract. Add a restrained
        // split reflection just inside the rim, never to the selection.
        if profile == .island || profile == .prism {
            let strength:CGFloat = profile == .prism ? 0.26:0.12
            frost.opacity = 0.32
            gleam.opacity = 0.78
            let cool = NSColor(srgbRed:0.25,green:0.65,blue:0.73,alpha:strength).cgColor
            let warm = NSColor(srgbRed:0.97,green:0.61,blue:0.33,alpha:strength).cgColor
            rim.colors = [white(peak),cool,neutral(0.08),white(0.12),white(peak),warm,neutral(0.09),cool,white(peak)]
        }
        switch profile {
        case .island:
            rimMask.borderWidth = 2.5
            outline.borderWidth = 0.9
        case .prism:
            rimMask.borderWidth = 3.5
            outline.borderWidth = 1.2
            caustic.anchorPoint = .zero
            caustic.startPoint = CGPoint(x:0,y:0.40)
            caustic.endPoint = CGPoint(x:1,y:0.60)
            caustic.colors = [white(0),white(0.95),white(0)]
            caustic.locations = [0.31,0.5,0.69]
            caustic.opacity = 0
            rim.addSublayer(caustic)
        case .mist:
            // Matte glass scatters light across the face, with a soft
            // grazing reflection along the edge. Keep the middle neutral.
            frost.colors = [white(0.25),white(0.045),white(0),neutral(0.042),white(0.14)]
            rimMask.borderWidth = 2.5
            rim.opacity = 0.53
            bevel.opacity = 0.78
            gleam.opacity = 0.33
        case .quick:
            rimMask.borderWidth = 2
            outline.borderWidth = 0.8
            gleam.opacity = 0.55
        }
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
        move(bevel,"endPoint",CGPoint(x:0.06+0.67*x,y:0.98-0.19*y))
        move(rim,"endPoint",CGPoint(x:0.45+0.53*x,y:0.02+0.22*y))
        let top = 0.24*(y-0.5)
        move(gleam,"startPoint",CGPoint(x:x,y:top))
        move(gleam,"endPoint",CGPoint(x:x+0.41,y:top+0.68))
    }
    private static func material(in host:NSView,radius:CGFloat) -> NSView {
        let blur = NSVisualEffectView(frame:.zero)
        blur.material = .popover
        blur.blendingMode = host.window is NSPanel ? .behindWindow:.withinWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = min(radius,25)
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        return blur
    }
    func place(behind layer:CALayer, from origin:CGRect, radius old:CGFloat, scale:CGFloat, motion:Motion) {
        destination = layer.frame
        radius = layer.cornerRadius
        grain.contentsScale = scale
        layout(start:origin,end:destination,from:old,motion:motion)
    }
    private func layout(start:CGRect,end:CGRect,from old:CGFloat,motion:Motion) {
        // Match the native glass edge to the visible outline. Clipping a
        // larger glass view hides precisely the part that bends the backdrop.
        let outer = start.union(end)
        view.frame = outer
        material.frame = view.bounds
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glass = material as? NSGlassEffectView {
            glass.cornerRadius = radius
        }
        #endif
        let from = start.offsetBy(dx:-outer.minX,dy:-outer.minY)
        let to = end.offsetBy(dx:-outer.minX,dy:-outer.minY)
        for layer in [aperture,grain,gleam,rim,bevel] { motion.place(layer,to,from:from) }
        let inset:CGFloat = frost.backgroundFilters == nil ? 0:9
        frost.cornerRadius = max(0,radius-inset)
        motion.place(frost,to.insetBy(dx:inset,dy:inset),from:from.insetBy(dx:inset,dy:inset))
        for layer in [aperture,rimMask,outline] { motion.round(layer,from:old,to:radius) }
        for mask in [rimMask,outline] {
            motion.place(mask,CGRect(origin:.zero,size:to.size),from:CGRect(origin:.zero,size:from.size))
        }
        if profile == .prism {
            motion.place(caustic,CGRect(origin:.zero,size:to.size),from:CGRect(origin:.zero,size:from.size))
            caustic.removeAnimation(forKey:"sweep")
            if motion.isFold {
                // Only sweep the bevel when the panel itself changes shape.
                let pass = CABasicAnimation(keyPath:"transform.translation.x")
                let offset = to.width * (end.height > start.height ? 0.69 : -0.69)
                pass.fromValue = -offset
                pass.toValue = offset
                let fade = CAKeyframeAnimation(keyPath:"opacity")
                fade.values = [0,0.94,0.62,0]
                let sweep = CAAnimationGroup()
                sweep.animations = [pass,fade]
                sweep.duration = motion.seconds
                sweep.timingFunction = CAMediaTimingFunction(controlPoints:0.18,0.58,0.36,1)
                caustic.add(sweep,forKey:"sweep")
            }
        }
    }
    func finish(at rect:CGRect? = nil) {
        destination = rect ?? destination
        if view.frame != destination {
            layout(start:destination,end:destination,from:radius,motion:.instant)
        }
    }
    func remove() {
        finish()
        view.removeFromSuperview()
    }
}

/// The Shift indicator shares the candidate material and timing. Only its
/// outline moves; the single character stays at its natural size.
enum GlassBadge {
    static func install(in host:NSView,options:Options,above:Bool) {
        let tile = NSView(frame:host.bounds)
        tile.wantsLayer = true
        host.addSubview(tile)
        let style = options.panelStyle
        let profile = style == .glass ? options.glassProfile:.island
        let dark = host.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ||
                    NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let end = tile.bounds
        let radius = end.height/2
        let duration:Double
        switch style {
        case .glide: duration = 0.115
        case .ripple: duration = 0.22
        case .dissolve: duration = 0.17
        case .glass: duration = profile.timing.enter
        }
        let motion = Motion.enabled ? Motion(seconds:duration,style:style,glass:profile):Motion.instant
        let inset:CGFloat = style == .dissolve ? 0 : style == .glide || profile == .quick ? 2:7
        let start = motion.seconds > 0 ? end.insetBy(dx:inset,dy:inset*0.32):end
        let scale = host.window?.backingScaleFactor ?? 2
        Motion.transaction {
            let plate = CALayer()
            plate.zPosition = 1
            plate.cornerCurve = .continuous
            plate.borderWidth = 1/scale
            plate.borderColor = NSColor.white.withAlphaComponent(dark ? 0.35:0.62).cgColor
            let tint = dark ? NSColor(white:0.15,alpha:1):.white
            plate.backgroundColor = tint.withAlphaComponent(solid ? 1:0.28).cgColor
            tile.layer?.addSublayer(plate)
            motion.place(plate,end,from:start)
            motion.round(plate,from:start.height/2,to:radius)
            if !solid {
                let glass = GlassBackdrop(in:tile,radius:radius,dark:dark,profile:profile,badge:true)
                glass.place(behind:plate,from:start,radius:start.height/2,scale:scale,motion:motion)
                glass.follow(CGPoint(x:end.midX,y:end.midY),in:end.size,duration:0)
            }
            if let layer = host.layer { Motion.appear(layer,style:style,above:above,glass:profile) }
        }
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
        reflection.locations = [0,0.075,0.24,0.76,0.94,1]
        reflection.shadowOffset = CGSize(width:0,height:1.1)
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
    // Sample the material below the selection, before the text layer is
    // composited. The rounded edge bends along its local normal; the flat
    // centre has zero displacement. No screen capture or display timer.
    private var lensSize = CGSize.zero
    private var depth:CGFloat = 0
    private func refract(_ size:CGSize) {
        guard size != lensSize else { return }
        lensSize = size
        guard depth > 0, size.width > 0, size.height > 0,
              let filter = CIFilter(name:"CIDisplacementDistortion") else {
            reflection.backgroundFilters = nil
            return
        }
        let w = Int(ceil(size.width)), h = Int(ceil(size.height))
        let r = min(reflection.cornerRadius, size.height/2, size.width/2)
        var map = [UInt8](repeating:128,count:w*h*4)
        for y in 0..<h {
            let dy = CGFloat(y)+0.5-size.height/2
            for x in 0..<w {
                let dx = CGFloat(x)+0.5-size.width/2
                let nx = max(0,abs(dx)-size.width/2+r)
                let ny = max(0,abs(dy)-size.height/2+r)
                let length = hypot(nx,ny)
                let t = (r-length)/min(9,r)
                let i = (y*w+x)*4
                map[i+3] = 255
                guard length > 0, t >= 0, t < 1 else { continue }
                let strength = 122 * (1-t) * (1-t) / length
                map[i] = UInt8(128 + (dx < 0 ? 1 : -1)*nx*strength)
                map[i+1] = UInt8(128 + (dy < 0 ? 1 : -1)*ny*strength)
            }
        }
        let field = CIImage(bitmapData:Data(map),bytesPerRow:w*4,size:CGSize(width:w,height:h),
                            format:.RGBA8,colorSpace:nil)
        filter.setValue(field,forKey:"inputDisplacementImage")
        filter.setValue(depth,forKey:kCIInputScaleKey)
        reflection.backgroundFilters = [filter]
    }
    func configure(dark:Bool,scale:CGFloat,solid:Bool,finish:GlassFinish,profile:GlassProfile) {
        func shine(_ alpha:CGFloat) -> CGColor { NSColor.white.withAlphaComponent(alpha).cgColor }
        func shade(_ alpha:CGFloat) -> CGColor { NSColor.black.withAlphaComponent(alpha).cgColor }
        // No painted lens centre or filled shadow. Only the rim catches
        // light, leaving the diffused material below the word unchanged.
        let thin = finish == .hairline
        let deep = finish == .drop
        for layer in [reflection,edge,ring] { layer.cornerRadius = profile == .quick ? 11:16 }
        let displacement:CGFloat = solid || thin ? 0 : deep ? 14 : profile == .prism ? 12 : 9
        if depth != displacement { depth = displacement; lensSize = .zero }
        reflection.shadowOpacity = thin ? 0 : deep ? 0.28 : 0.22
        reflection.shadowRadius = deep ? 2.4 : 1.7
        reflection.borderColor = dark ? shine(solid ? 0.78:0.43) : shade(solid ? 0.68:0.26)
        reflection.borderWidth = solid ? 1.5 : thin ? 1 : 1/scale
        let glow:CGFloat = thin ? 0 : deep ? 0.96:profile == .mist ? 0.34:profile == .prism ? 0.92:0.72
        reflection.colors = [shine(glow),shine(glow*0.43),shine(0),shine(0),shine(glow*0.23),shine(glow)]
        ring.borderWidth = thin ? 1/scale : deep ? 2.5:1.65
        edge.opacity = thin ? 0.40:profile == .mist ? 0.70:1
        let low = dark ? shine(0.14):shade(deep ? 0.24:0.19)
        edge.colors = [shine(1),shine(0.74),low,shine(0.38),shine(1),
                       shine(0.52),low,shine(0.49),shine(1)]
    }
    func place(at end:CGRect, motion:Motion, selecting:Bool) {
        refract(end.size)
        let visible = reflection.presentation() ?? reflection
        let from = visible.frame
        let specular = visible.startPoint
        let highlight = (edge.presentation() ?? edge).endPoint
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
        let flex:CGFloat
        switch motion.glass {
        case .island: flex = 1
        case .prism: flex = 1.35
        case .mist: flex = 0.28
        case .quick: flex = 0.14
        }
        let stretch = min(25,abs(dx)*0.31)*flex, rise = min(5,abs(dy)*0.14)*flex
        let count = Int(ceil(motion.seconds*120))
        var positions = [NSValue](), sizes = [NSValue]()
        for i in 0...count {
            let t = CGFloat(i)/CGFloat(count)
            let frequency:CGFloat = motion.glass == .mist ? 2.5 : motion.glass == .quick ? 3.8:5.6
            let progress = i == count ? 1 : 1-exp(-6.9*t)*(cos(frequency*t)+6.9/frequency*sin(frequency*t))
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
        guard motion.glass == .island || motion.glass == .prism else { return }
        let glint = CAKeyframeAnimation(keyPath:"startPoint")
        let x:CGFloat = dx < 0 ? 0.82:0.02
        glint.values = [NSValue(point:specular),NSValue(point:CGPoint(x:x,y:0.22)),
                        NSValue(point:reflection.startPoint)]
        glint.keyTimes = [0,0.29,1]
        glint.duration = motion.seconds
        reflection.add(glint,forKey:"glint")
        let shift = CAKeyframeAnimation(keyPath:"endPoint")
        let leading = CGPoint(x:dx < 0 ? 0.04:0.73,y:dy > 0 ? 0.21:0.04)
        shift.values = [NSValue(point:highlight),NSValue(point:leading),NSValue(point:edge.endPoint)]
        shift.keyTimes = glint.keyTimes
        shift.duration = motion.seconds
        edge.add(shift,forKey:"light")
    }
}
