import AppKit

// Draws Dodo's app icon: the dodo head (dodo.svg) on the Braun face, a flat squircle, on Apple's 1024 grid
// (824 pt squircle, 100 pt inset). dodo.svg is drawn on the same 1024 canvas, so it places itself.
//
// Usage: swift mac/assets/icon.swift mac/assets/dodo.svg mac/assets/icon.png

let args = CommandLine.arguments
guard args.count == 3, let mark = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    fatalError("usage: icon.swift dodo.svg out.png")
}

// The Braun face of the flat form.
let faceHex: UInt32 = 0xE2DED6
let rimHex: UInt32 = 0x9C988F

func rgb(_ v: UInt32, _ a: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255, alpha: a)
}

/// Apple's superellipse, exponent 5.
func squircle(_ r: NSRect) -> NSBezierPath {
    let path = NSBezierPath()
    let n = 5.0
    for i in 0..<720 {
        let t = Double(i) / 720 * 2 * .pi
        let (c, s) = (cos(t), sin(t))
        let x = r.midX + r.width / 2 * copysign(pow(abs(c), 2 / n), c)
        let y = r.midY + r.height / 2 * copysign(pow(abs(s), 2 / n), s)
        i == 0 ? path.move(to: NSPoint(x: x, y: y)) : path.line(to: NSPoint(x: x, y: y))
    }
    path.close()
    return path
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let face = squircle(NSRect(x: 100, y: 100, width: 824, height: 824))
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.shadowBlurRadius = 28
shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
shadow.set()
rgb(faceHex).setFill()
face.fill()
NSGraphicsContext.restoreGraphicsState()

// A thin rim inside the edge, so a light face holds on white.
NSGraphicsContext.saveGraphicsState()
face.addClip()
rgb(rimHex, 0.6).setStroke()
face.lineWidth = 4
face.stroke()
NSGraphicsContext.restoreGraphicsState()

mark.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
