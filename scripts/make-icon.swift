import AppKit

// Package the selected artwork unchanged inside its rounded tile.
// Coordinates refer to the 640 x 622 source, excluding the surrounding page.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let source = NSImage(contentsOfFile: "Resources/Launch.png")!
source.size = NSSize(width: 640, height: 622)

func render(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let scale = CGFloat(size) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: tile, xRadius: 200, yRadius: 200)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 16 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -9 * scale)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.white.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    path.addClip()
    source.draw(in: tile, from: NSRect(x: 99, y: 102, width: 442, height: 442),
                operation: .sourceOver, fraction: 1)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let suffix = factor == 2 ? "@2x" : ""
        try render(size * factor).write(to: out.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
