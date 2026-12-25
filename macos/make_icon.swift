import Cocoa

let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Rounded squircle background
let rect = CGRect(x: 72, y: 72, width: 880, height: 880)
let path = CGPath(roundedRect: rect, cornerWidth: 200, cornerHeight: 200, transform: nil)
cg.saveGState()
cg.addPath(path)
cg.clip()

// Deep slate gradient background
let cs = CGColorSpaceCreateDeviceRGB()
let bgColors = [
    CGColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1.0),
    CGColor(red: 0.09, green: 0.14, blue: 0.24, alpha: 1.0),
] as CFArray
let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0])!
cg.drawLinearGradient(bgGrad, start: CGPoint(x: 72, y: 952), end: CGPoint(x: 952, y: 72), options: [])

// Subtle cyan glow
let glowColors = [
    CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.35),
    CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.0),
] as CFArray
let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 1.0])!
cg.drawRadialGradient(glowGrad, startCenter: CGPoint(x: 512, y: 600), startRadius: 20, endCenter: CGPoint(x: 512, y: 540), endRadius: 460, options: [])

cg.restoreGState()

// Crisp inner border
cg.addPath(path)
cg.setStrokeColor(CGColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 0.35))
cg.setLineWidth(10)
cg.strokePath()

// Play triangle inside circular ring
let ringRect = CGRect(x: 272, y: 272, width: 480, height: 480)
cg.setStrokeColor(CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.95))
cg.setLineWidth(28)
cg.strokeEllipse(in: ringRect)

let tri = CGMutablePath()
tri.move(to: CGPoint(x: 446, y: 392))
tri.addLine(to: CGPoint(x: 640, y: 512))
tri.addLine(to: CGPoint(x: 446, y: 632))
tri.closeSubpath()

cg.saveGState()
cg.addPath(tri)
cg.clip()
let triColors = [
    CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1.0),
    CGColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1.0),
] as CFArray
let triGrad = CGGradient(colorsSpace: cs, colors: triColors, locations: [0.0, 1.0])!
cg.drawLinearGradient(triGrad, start: CGPoint(x: 440, y: 632), end: CGPoint(x: 640, y: 392), options: [])
cg.restoreGState()

NSGraphicsContext.restoreGraphicsState()

let outPath = CommandLine.arguments[1]
let pngData = rep.representation(using: .png, properties: [:])!
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Generated icon PNG:", outPath)
