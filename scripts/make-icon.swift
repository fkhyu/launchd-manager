// Draws scripts/AppIcon.icns: two switches, one on and one off. Run: swift scripts/make-icon.swift
import AppKit

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(pixels: Int) -> Data {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(pixels) / 1024)
    transform.concat()

    // Apple's icon grid: an 824-point tile inside 1024.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0xFFFFFF), ending: color(0xDDF3EE))!.draw(in: tile, angle: -90)

    func toggle(y: CGFloat, track: NSColor, knobX: CGFloat) {
        track.setFill()
        NSBezierPath(roundedRect: NSRect(x: 292, y: y, width: 440, height: 200), xRadius: 100, yRadius: 100).fill()
        color(0xFFFFFF).setFill()
        NSBezierPath(ovalIn: NSRect(x: knobX, y: y + 22, width: 156, height: 156)).fill()
    }
    toggle(y: 542, track: color(0x23C08B), knobX: 554)
    toggle(y: 282, track: color(0xB3C9C6), knobX: 314)
    NSGraphicsContext.restoreGraphicsState()
    return image.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(pixels: size).write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try draw(pixels: size * 2).write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", folder.appending(path: "AppIcon.icns").path])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
