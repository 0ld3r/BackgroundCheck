// Draws the picture behind the icons in the disk image window.
//   swift scripts/dmg-background.swift <file.png> <scale>
import AppKit

let size = NSSize(width: 640, height: 400)
let scale = Double(CommandLine.arguments[2])!
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

// Finder writes the names in black or white depending on the appearance, and both read well on this blue.
NSGradient(starting: NSColor(srgbRed: 0.36, green: 0.60, blue: 0.90, alpha: 1),
           ending: NSColor(srgbRed: 0.24, green: 0.47, blue: 0.80, alpha: 1))!.draw(in: NSRect(origin: .zero, size: size), angle: -60)

// Level with the middle of the icons.
let y = size.height - 180
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 284, y: y))
arrow.line(to: NSPoint(x: 354, y: y))
arrow.move(to: NSPoint(x: 330, y: y + 24))
arrow.line(to: NSPoint(x: 354, y: y))
arrow.line(to: NSPoint(x: 330, y: y - 24))
arrow.lineWidth = 9
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
NSColor.white.setStroke()
arrow.stroke()

try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
