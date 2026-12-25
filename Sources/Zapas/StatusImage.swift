import AppKit
import ZapasCore

/// The four numbers in the menu bar, drawn as one template picture: macOS colours it for a light or a dark bar.
///
/// Colour cannot mark a low limit there, so a low one is a filled plate with the number cut out of it.
/// A number that could not be updated is faded, and a missing one is a dash. There are no percent signs because
/// width matters: macOS hides whatever does not fit in the bar. That is also why two rows of two are the usual look
/// and one row, more than twice as wide, is for bars with room to spare.
@MainActor
enum StatusImage {
    static let compactKey = "isCompact"

    struct Item: Equatable {
        var service: ServiceID
        var remaining: Double?
        var isStale: Bool
    }

    private struct Look {
        var rows: Int, rowHeight: CGFloat, icon: CGFloat, gap: CGFloat, spacing: CGFloat
        /// The filled one: room at the sides, distance from the edges of the row, corners.
        var plate: CGFloat, inset: CGFloat, corner: CGFloat
        var font: NSFont

        @MainActor static let line = Look(rows: 1, rowHeight: 18, icon: 12.5, gap: 3, spacing: 7, plate: 3, inset: 1.5, corner: 4,
                                          font: .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium))
        @MainActor static let compact = Look(rows: 2, rowHeight: 11, icon: 9, gap: 2, spacing: 5, plate: 2, inset: 0.5, corner: 2.5,
                                             font: .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold))
    }

    static func make(_ items: [Item], isCompact: Bool) -> NSImage {
        let look = isCompact ? Look.compact : .line
        let columns = (items.count + look.rows - 1) / look.rows
        // Numbers of one column stand under each other.
        let widths = (0..<columns).map { column in
            stride(from: column, to: items.count, by: columns).map { width(items[$0], look) }.max() ?? 0
        }
        let size = NSSize(width: widths.reduce(0, +) + look.spacing * CGFloat(max(0, columns - 1)), height: look.rowHeight * CGFloat(look.rows))
        let image = NSImage(size: size)
        // Both densities are ready in advance: cutting a number out only works in a bitmap of its own.
        for scale in [1, 2] as [CGFloat] {
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            bitmap.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            for (index, item) in items.enumerated() {
                let column = index % columns, row = index / columns
                let x = widths[..<column].reduce(0, +) + look.spacing * CGFloat(column)
                draw(item, at: NSPoint(x: x, y: look.rowHeight * CGFloat(look.rows - 1 - row)), look)
            }
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(bitmap)
        }
        image.isTemplate = true
        image.accessibilityDescription = spoken(items)
        return image
    }

    private static func isLow(_ item: Item) -> Bool { (item.remaining ?? 1) <= 0.15 }

    private static func text(_ item: Item, _ look: Look) -> NSAttributedString {
        NSAttributedString(string: item.remaining.map(Format.percentDigits) ?? "–", attributes: [.font: look.font, .foregroundColor: NSColor.black])
    }

    private static func width(_ item: Item, _ look: Look) -> CGFloat {
        look.icon + look.gap + ceil(text(item, look).size().width) + (isLow(item) ? look.plate * 2 : 0)
    }

    private static func draw(_ item: Item, at origin: NSPoint, _ look: Look) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.setAlpha(item.isStale || item.remaining == nil ? 0.45 : 1)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let glyph = item.service.icon
        let ratio = min(look.icon / glyph.size.width, look.icon / glyph.size.height)
        let drawn = NSSize(width: glyph.size.width * ratio, height: glyph.size.height * ratio)
        glyph.draw(in: NSRect(x: (look.icon - drawn.width) / 2, y: (look.rowHeight - drawn.height) / 2, width: drawn.width, height: drawn.height))

        let text = text(item, look), size = text.size(), left = look.icon + look.gap
        if isLow(item) {
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: left, y: look.inset, width: width(item, look) - left, height: look.rowHeight - look.inset * 2),
                         xRadius: look.corner, yRadius: look.corner).fill()
            context.setBlendMode(.destinationOut)
        }
        text.draw(at: NSPoint(x: left + (isLow(item) ? look.plate : 0), y: ((look.rowHeight - size.height) / 2).rounded()))
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private static func spoken(_ items: [Item]) -> String {
        "Запас: " + items.map { "\($0.service.name) \($0.remaining.map(Format.percent) ?? "невідомо")" }.joined(separator: ", ")
    }
}
