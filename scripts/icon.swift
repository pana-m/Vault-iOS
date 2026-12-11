import AppKit
import Foundation
let folder = URL(fileURLWithPath:"Native/Assets.xcassets/AppIcon.appiconset",isDirectory:true)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
let image = NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
NSColor.black.setFill()
NSBezierPath(rect:NSRect(x:0,y:0,width:1024,height:1024)).fill()
let sphere = NSBezierPath(ovalIn:NSRect(x:175,y:175,width:674,height:674))
NSGradient(colors:[.white,.lightGray,.darkGray,.black])!.draw(in:sphere,angle:-62)
for i in 0..<4 {
    let h = CGFloat(135+i*42)
    let ring = NSBezierPath(ovalIn:NSRect(x:67,y:512-h/2,width:890,height:h))
    var transform = AffineTransform()
    transform.translate(x:512,y:512)
    transform.rotate(byDegrees:28)
    transform.translate(x:-512,y:-512)
    ring.transform(using:transform)
    NSColor(white:0.88,alpha:0.9).setStroke()
    ring.lineWidth = 6
    ring.stroke()
}
image.unlockFocus()
let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("AppIcon.png"))
let contents = """
{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try contents.write(to:folder.appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
try "{\"info\":{\"author\":\"xcode\",\"version\":1}}".write(to:folder.deletingLastPathComponent().appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
