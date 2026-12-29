// Draws Torrentile's icon at 1024x1024: a drop with a download arrow on a dark rounded tile.
import AppKit
let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
func rgb(_ v: Int) -> NSColor { NSColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1) }
// macOS icons leave a margin of about a tenth around the tile.
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: rgb(0x24292c), ending: rgb(0x121415))!.draw(in: tile, angle: -90)
let drop = NSBezierPath()
drop.move(to: NSPoint(x: 512, y: 830))
drop.curve(to: NSPoint(x: 742, y: 430), controlPoint1: NSPoint(x: 560, y: 720), controlPoint2: NSPoint(x: 742, y: 580))
drop.curve(to: NSPoint(x: 512, y: 205), controlPoint1: NSPoint(x: 742, y: 300), controlPoint2: NSPoint(x: 640, y: 205))
drop.curve(to: NSPoint(x: 282, y: 430), controlPoint1: NSPoint(x: 384, y: 205), controlPoint2: NSPoint(x: 282, y: 300))
drop.curve(to: NSPoint(x: 512, y: 830), controlPoint1: NSPoint(x: 282, y: 580), controlPoint2: NSPoint(x: 464, y: 720))
NSGradient(starting: rgb(0x5fd0b8), ending: rgb(0x2f9c86))!.draw(in: drop, angle: -90)
let arrow = NSBezierPath()
arrow.lineWidth = 54; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 512, y: 560)); arrow.line(to: NSPoint(x: 512, y: 330))
arrow.move(to: NSPoint(x: 412, y: 425)); arrow.line(to: NSPoint(x: 512, y: 325)); arrow.line(to: NSPoint(x: 612, y: 425))
rgb(0x121415).setStroke(); arrow.stroke()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
