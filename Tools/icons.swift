import AppKit
import ImageIO

let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let base = root.appendingPathComponent(".build")
let iconset = base.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
let source = CGImageSourceCreateWithURL(root.appendingPathComponent("Assets/EigenType.png") as CFURL,nil)!
let artwork = CGImageSourceCreateImageAtIndex(source,0,nil)!

// The glass keycap uses the standard macOS inset and an independent shadow.
// The artwork's transparent canvas has slightly different horizontal and vertical margins.
func drawIcon(_ n:Int, _ pixels:Int, _ suffix:String) throws {
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context = NSGraphicsContext(bitmapImageRep:image)!.cgContext
    let scale = CGFloat(pixels)/1024
    context.scaleBy(x:scale,y:scale)
    let tile = CGMutablePath()
    tile.move(to:CGPoint(x:375,y:100))
    tile.addLine(to:CGPoint(x:649,y:100))
    tile.addCurve(to:CGPoint(x:924,y:375), control1:CGPoint(x:837,y:100), control2:CGPoint(x:924,y:187))
    tile.addLine(to:CGPoint(x:924,y:649))
    tile.addCurve(to:CGPoint(x:649,y:924), control1:CGPoint(x:924,y:837), control2:CGPoint(x:837,y:924))
    tile.addLine(to:CGPoint(x:375,y:924))
    tile.addCurve(to:CGPoint(x:100,y:649), control1:CGPoint(x:187,y:924), control2:CGPoint(x:100,y:837))
    tile.addLine(to:CGPoint(x:100,y:375))
    tile.addCurve(to:CGPoint(x:375,y:100), control1:CGPoint(x:100,y:187), control2:CGPoint(x:187,y:100))
    tile.closeSubpath()
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-14*scale),blur:24*scale,color:CGColor(gray:0.05,alpha:0.23))
    context.addPath(tile)
    context.setFillColor(CGColor(gray:0.97,alpha:1))
    context.fillPath()
    context.restoreGState()
    context.addPath(tile)
    context.clip()
    context.interpolationQuality = .high
    context.draw(artwork,in:CGRect(x:68,y:51,width:902,height:928))
    try image.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
}
for n in [16,32,128,256,512] { try drawIcon(n,n,""); try drawIcon(n,2*n,"@2x") }

// A solid silhouette keeps the ribbon and both open counters legible at menu-bar size.
var box = CGRect(x:0,y:0,width:20,height:20)
let menu = CGContext(base.appendingPathComponent("EigenTypeMark.pdf") as CFURL,mediaBox:&box,nil)!
menu.beginPDFPage(nil)
menu.translateBy(x:4.0,y:15.8)
menu.scaleBy(x:0.120,y:-0.116)
let mark = CGMutablePath()
func line(_ x:CGFloat,_ y:CGFloat) { mark.addLine(to:CGPoint(x:x,y:y)) }
func curve(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat,_ x:CGFloat,_ y:CGFloat) {
    mark.addCurve(to:CGPoint(x:x,y:y),control1:CGPoint(x:a,y:b),control2:CGPoint(x:c,y:d))
}
mark.move(to:CGPoint(x:45,y:0))
line(95,0)
curve(100,0,101,2,99,7)
line(95,16)
curve(93,21,89,23,83,23)
line(46,23)
curve(40,23,38,27,37,32)
line(35,39)
line(74,39)
curve(79,39,80,41,78,46)
line(74,55)
curve(72,60,69,61,63,61)
line(29,61)
line(27,69)
curve(26,74,28,77,35,77)
line(92,77)
curve(98,77,99,79,97,84)
line(93,93)
curve(90,99,87,100,81,100)
line(22,100)
curve(5,100,-3,92,1,77)
line(5,62)
curve(6,56,10,51,15,48)
curve(10,46,9,41,11,34)
line(14,24)
curve(19,7,28,0,45,0)
mark.closeSubpath()
menu.addPath(mark)
menu.setFillColor(CGColor(gray:0,alpha:1))
menu.fillPath()
menu.endPDFPage()
menu.closePDF()
