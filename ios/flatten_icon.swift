import AppKit

let srcPath = CommandLine.arguments[1]
let dstPath = CommandLine.arguments[2]
guard let src = NSImage(contentsOfFile: srcPath) else {
    fputs("Unable to read icon: \(srcPath)\n", stderr)
    exit(1)
}

let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()
NSColor(calibratedRed: 11.0 / 255.0, green: 15.0 / 255.0, blue: 23.0 / 255.0, alpha: 1).setFill()
NSRect(origin: .zero, size: size).fill()
src.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let rep = NSBitmapImageRep(data: tiff),
    let png = rep.representation(using: .png, properties: [:])
else {
    fputs("Unable to encode opaque icon\n", stderr)
    exit(1)
}

try png.write(to: URL(fileURLWithPath: dstPath))
