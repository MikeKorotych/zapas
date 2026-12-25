// Draws Resources/AppIcon.icns: four levels, one of them almost empty. Usage: swift Tools/make-icon.swift
import AppKit

func picture(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let unit = CGFloat(pixels) / 1024
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x * unit, y: y * unit, width: width * unit, height: height * unit), xRadius: radius * unit, yRadius: radius * unit)
    }
    let plate = box(100, 100, 824, 824, 186)
    NSGradient(starting: NSColor(srgbRed: 0.07, green: 0.20, blue: 0.19, alpha: 1), ending: NSColor(srgbRed: 0.12, green: 0.34, blue: 0.30, alpha: 1))!.draw(in: plate, angle: 90)
    let mint = NSColor(srgbRed: 0.45, green: 0.90, blue: 0.75, alpha: 1), coral = NSColor(srgbRed: 1.0, green: 0.55, blue: 0.45, alpha: 1)
    for (index, level) in [0.76, 0.16, 0.42, 0.90].enumerated() {
        let x = 236 + CGFloat(index) * 148, height: CGFloat = 520
        NSColor.white.withAlphaComponent(0.13).setFill()
        box(x, 252, 108, height, 54).fill()
        (level < 0.2 ? coral : mint).setFill()
        box(x, 252, 108, max(108, height * level), 54).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appending(path: "Zapas-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try picture(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try picture(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let pack = Process()
pack.executableURL = URL(filePath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", set.path, "-o", root.appending(path: "Resources/AppIcon.icns").path]
try pack.run()
pack.waitUntilExit()
try FileManager.default.removeItem(at: set)
