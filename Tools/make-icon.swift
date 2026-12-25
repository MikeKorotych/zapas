// Packs Tools/icon.png (matches, one burning and one burnt down) into Resources/AppIcon.icns. Usage: swift Tools/make-icon.swift
import SwiftUI

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let art = NSBitmapImageRep(data: try Data(contentsOf: root.appending(path: "Tools/icon.png")))!.cgImage!

func picture(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    let unit = CGFloat(pixels) / 1024
    // The plate and margins of the macOS icon grid.
    let plate = CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    let outline = Path(roundedRect: plate, cornerRadius: 186 * unit, style: .continuous).cgPath
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 20 * unit, color: CGColor(gray: 0, alpha: 0.3))
    context.addPath(outline)
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fillPath()
    context.restoreGState()
    context.addPath(outline)
    context.clip()
    // In the smallest sizes the symbol comes closer, otherwise it is hard to make out.
    let zoom: CGFloat = pixels <= 32 ? 1.2 : 1
    context.draw(art, in: plate.insetBy(dx: plate.width * (1 - zoom) / 2, dy: plate.height * (1 - zoom) / 2))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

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
