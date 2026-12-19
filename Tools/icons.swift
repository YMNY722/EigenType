import AppKit
let base = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build")
let iconset = base.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
func text(_ label:String, size:CGFloat, at center:NSPoint, color:NSColor) {
    let font = NSFont(name:"PingFangSC-Semibold",size:size) ?? NSFont.systemFont(ofSize:size,weight:.bold)
    let a:NSAttributedString = NSAttributedString(string:label,attributes:[.font:font,.foregroundColor:color])
    let b = a.size()
    a.draw(at: NSPoint(x:center.x-b.width/2,y:center.y-b.height/2+size*0.026))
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
    text("知",size:390,at:NSPoint(x:510,y:523),color:NSColor(srgbRed:0.02,green:0.43,blue:0.4,alpha:1))
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
}
for s in [16,32,128,256,512] { try drawIcon(s,s,""); try drawIcon(s,2*s,"@2x") }
var box = CGRect(x:0,y:0,width:20,height:20)
let context = CGContext(base.appendingPathComponent("MenuIcon.pdf") as CFURL,mediaBox:&box,nil)!
context.beginPDFPage(nil)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
text("知",size:17.5,at:NSPoint(x:10,y:10),color:.black)
NSGraphicsContext.restoreGraphicsState()
context.endPDFPage(); context.closePDF()
