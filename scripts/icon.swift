import AppKit
import Foundation
let folder = URL(fileURLWithPath:"Native/Assets.xcassets/AppIcon.appiconset",isDirectory:true)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
let image = NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
NSColor(red:0.045,green:0.075,blue:0.075,alpha:1).setFill()
NSBezierPath(rect:NSRect(x:0,y:0,width:1024,height:1024)).fill()
NSColor(red:0.65,green:0.97,blue:0.79,alpha:1).setFill()
NSBezierPath(roundedRect:NSRect(x:176,y:176,width:672,height:672),xRadius:156,yRadius:156).fill()
NSColor(red:0.045,green:0.075,blue:0.075,alpha:1).setStroke()
let path = NSBezierPath()
path.lineWidth = 75
path.lineCapStyle = .round
path.lineJoinStyle = .round
path.move(to:NSPoint(x:322,y:650))
path.line(to:NSPoint(x:512,y:340))
path.line(to:NSPoint(x:702,y:650))
path.stroke()
image.unlockFocus()
let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("AppIcon.png"))
let contents = """
{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try contents.write(to:folder.appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
try "{\"info\":{\"author\":\"xcode\",\"version\":1}}".write(to:folder.deletingLastPathComponent().appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
