import AppKit
import Foundation
let folder = URL(fileURLWithPath:"Native/Assets.xcassets/AppIcon.appiconset",isDirectory:true)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
let image = NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
NSColor(red:0.14,green:0.12,blue:0.20,alpha:1).setFill()
NSBezierPath(rect:NSRect(x:0,y:0,width:1024,height:1024)).fill()
for layer in 0..<4 {
    let y = CGFloat(layer)*58
    let shades = [(0.36,0.31,0.56),(0.56,0.49,0.78),(0.75,0.70,0.94),(0.90,0.87,1.0)]
    let c = shades[layer]
    NSColor(red:CGFloat(c.0),green:CGFloat(c.1),blue:CGFloat(c.2),alpha:1).setFill()
    let card = NSBezierPath()
    card.move(to:NSPoint(x:124,y:414+y))
    card.line(to:NSPoint(x:520,y:610+y))
    card.line(to:NSPoint(x:900,y:438+y))
    card.line(to:NSPoint(x:500,y:235+y))
    card.close()
    card.fill()
}
let mark = NSBezierPath()
mark.move(to:NSPoint(x:394,y:601))
mark.line(to:NSPoint(x:492,y:540))
mark.line(to:NSPoint(x:641,y:665))
mark.lineWidth = 28
mark.lineCapStyle = .round
mark.lineJoinStyle = .round
NSColor(red:0.24,green:0.20,blue:0.38,alpha:1).setStroke()
mark.stroke()
image.unlockFocus()
let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("AppIcon.png"))
let contents = """
{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try contents.write(to:folder.appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
try "{\"info\":{\"author\":\"xcode\",\"version\":1}}".write(to:folder.deletingLastPathComponent().appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
