import AppKit
let base = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build")
let iconset = base.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
func monogram(_ rect:NSRect, color:NSColor) {
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext.current!.cgContext
    context.translateBy(x:rect.minX,y:rect.minY)
    context.scaleBy(x:rect.width/100,y:rect.height/100)
    let path = NSBezierPath()
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = 18
    path.move(to:.init(x:89,y:91))
    path.line(to:.init(x:12,y:91))
    path.line(to:.init(x:12,y:9))
    path.line(to:.init(x:89,y:9))
    path.move(to:.init(x:12,y:50))
    path.line(to:.init(x:64,y:50))
    color.setStroke()
    path.stroke()
    NSGraphicsContext.restoreGraphicsState()
}
func drawIcon(_ n:Int, _ pixels:Int, _ suffix:String) throws {
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
    NSGraphicsContext.current!.cgContext.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
    let bg = NSBezierPath(roundedRect:NSRect(x:98,y:98,width:828,height:828),xRadius:188,yRadius:188)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.22)
    sh.shadowOffset = .init(width:0,height:-CGFloat(pixels)*0.019); sh.shadowBlurRadius = CGFloat(pixels)*0.033; sh.set()
    NSColor.white.setFill(); bg.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors:[NSColor(srgbRed:0.11,green:0.77,blue:0.64,alpha:1),
        NSColor(srgbRed:0.035,green:0.51,blue:0.47,alpha:1),
        NSColor(srgbRed:0.015,green:0.26,blue:0.32,alpha:1)])!.draw(in:bg,angle:-64)
    let bubble = NSBezierPath(roundedRect:NSRect(x:207,y:270,width:610,height:493),xRadius:122,yRadius:122)
    NSColor.white.withAlphaComponent(0.98).setFill(); bubble.fill()
    let tip = NSBezierPath()
    tip.move(to:NSPoint(x:306,y:313)); tip.line(to:NSPoint(x:306,y:204))
    tip.line(to:NSPoint(x:475,y:312)); tip.close(); tip.fill()
    monogram(NSRect(x:379,y:351,width:266,height:330),color:NSColor(srgbRed:0.015,green:0.43,blue:0.40,alpha:1))
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
}
for s in [16,32,128,256,512] { try drawIcon(s,s,""); try drawIcon(s,2*s,"@2x") }
var box = CGRect(x:0,y:0,width:20,height:20)
let context = CGContext(base.appendingPathComponent("MenuIcon.pdf") as CFURL,mediaBox:&box,nil)!
context.beginPDFPage(nil)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
monogram(NSRect(x:4.5,y:3,width:11,height:14),color:.black)
NSGraphicsContext.restoreGraphicsState()
context.endPDFPage(); context.closePDF()
