import AppKit
import ZapasCore

/// The numbers in the menu bar, drawn as one template picture: macOS colours it for a light or a dark bar.
///
/// Every service looks the same, however little it has left: the number says it, and the panel warns about it.
/// Only a number that could not be updated is faded, and a missing one is a dash. There are no percent signs because
/// width matters: macOS hides whatever does not fit in the bar. One row reads best and is the usual look; two rows of
/// two are half as wide, for bars without room to spare.
@MainActor
enum StatusImage {
    struct Item: Equatable {
        var service: ServiceID
        var values: [BarValue]
        var isStale: Bool

        var levels: [Double?] { values.compactMap { if case .limit(let remaining) = $0 { .some(remaining) } else { nil } } }
        var strength: CGFloat { isStale || levels.allSatisfy { $0 == nil } ? 0.45 : 1 }
    }

    private struct Look {
        var rows: Int, rowHeight: CGFloat, icon: CGFloat, gap: CGFloat, spacing: CGFloat, font: NSFont

        @MainActor static let line = Look(rows: 1, rowHeight: 18, icon: 12.5, gap: 3, spacing: 7, font: .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium))
        @MainActor static let compact = Look(rows: 2, rowHeight: 11, icon: 9, gap: 2, spacing: 5, font: .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold))
    }

    /// Drawn again only when something in it has changed.
    private static var ready: [BarStyle: (items: [Item], image: NSImage)] = [:]

    static func items(_ store: Store) -> [Item] {
        store.arrangement.inBar.map { Item(service: $0, values: store.barValues($0), isStale: store.isStale($0)) }
    }

    /// The one with the dot. A new picture in the bar costs macOS far more than drawing it.
    private static var news: (of: NSImage, image: NSImage)?

    /// With a new version to install, a dot stands after the numbers.
    static func make(_ items: [Item], style: BarStyle, hasNews: Bool) -> NSImage {
        let image = make(items, style: style)
        guard hasNews else { return image }
        if let news, news.of === image { return news.image }
        let dot: CGFloat = 5, size = image.size
        let marked = NSImage(size: NSSize(width: size.width + 4 + dot, height: size.height), flipped: false) { _ in
            image.draw(in: NSRect(origin: .zero, size: size))
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: size.width + 4, y: size.height - dot - 1, width: dot, height: dot)).fill()
            return true
        }
        marked.isTemplate = true
        marked.accessibilityDescription = [image.accessibilityDescription, t("є нова версія", "a new version is out")].compactMap { $0 }.joined(separator: "; ")
        news = (image, marked)
        return marked
    }

    static func make(_ items: [Item], style: BarStyle) -> NSImage {
        if let ready = ready[style], ready.items == items { return ready.image }
        // With no service in the bar the app still has to be found there.
        let image = if items.isEmpty { NSImage(systemSymbolName: "gauge.with.dots.needle.50percent", accessibilityDescription: nil) ?? NSImage() } else {
            switch style {
            case .twoRows: numbers(items, .compact)
            case .oneRow: numbers(items, .line)
            case .tightest: numbers([tightest(items)], .line)
            case .levels: levels(items)
            }
        }
        image.isTemplate = true
        image.accessibilityDescription = items.isEmpty ? t("Запас", "Zapas") : spoken(style == .tightest ? [tightest(items)] : items)
        ready[style] = (items, image)
        return image
    }

    /// The smallest of all the limits in the bar, and only it.
    private static func tightest(_ items: [Item]) -> Item {
        let least = items.map { item in Item(service: item.service, values: [.limit(item.levels.compactMap { $0 }.min())], isStale: item.isStale) }
        return least.min { $0.levels[0] ?? 2 < $1.levels[0] ?? 2 }!
    }

    private static func numbers(_ items: [Item], _ look: Look) -> NSImage {
        let columns = (items.count + look.rows - 1) / look.rows
        // Three services leave the second row one short, and a single one has no second row at all.
        let rows = (items.count + columns - 1) / columns
        let texts = items.map { item in
            item.values.map { value -> NSAttributedString in
                // What is not a limit steps back a little, so that it is not taken for one.
                let (text, strength): (String, CGFloat) = switch value {
                case .limit(let remaining): (remaining.map(Format.percentDigits) ?? "–", item.isStale || remaining == nil ? 0.45 : 1)
                case .text(let text): (text, item.isStale ? 0.45 : 0.75)
                }
                return NSAttributedString(string: text, attributes: [.font: look.font, .foregroundColor: NSColor.black.withAlphaComponent(strength)])
            }
        }
        func width(_ item: Int) -> CGFloat { texts[item].reduce(0) { $0 + ceil($1.size().width) } + look.spacing * 0.8 * CGFloat(texts[item].count - 1) }
        // Numbers of one column stand under each other.
        let widths = (0..<columns).map { column in look.icon + look.gap + (stride(from: column, to: items.count, by: columns).map(width).max() ?? 0) }
        let size = NSSize(width: widths.reduce(0, +) + look.spacing * CGFloat(columns - 1), height: look.rowHeight * CGFloat(rows))
        return NSImage(size: size, flipped: false) { _ in
            for (index, item) in items.enumerated() {
                let column = index % columns, row = index / columns, glyph = item.service.icon
                var x = widths[..<column].reduce(0, +) + look.spacing * CGFloat(column)
                let y = look.rowHeight * CGFloat(rows - 1 - row)
                let ratio = min(look.icon / glyph.size.width, look.icon / glyph.size.height)
                let drawn = NSSize(width: glyph.size.width * ratio, height: glyph.size.height * ratio)
                glyph.draw(in: NSRect(x: x + (look.icon - drawn.width) / 2, y: y + (look.rowHeight - drawn.height) / 2, width: drawn.width, height: drawn.height),
                           from: .zero, operation: .sourceOver, fraction: item.strength)
                x += look.icon + look.gap
                for text in texts[index] {
                    text.draw(at: NSPoint(x: x, y: y + ((look.rowHeight - text.size().height) / 2).rounded()))
                    x += ceil(text.size().width) + look.spacing * 0.8
                }
            }
            return true
        }
    }

    /// A column for each limit, in the order of the services: nothing to read, only to notice.
    private static func levels(_ items: [Item]) -> NSImage {
        let bar = NSSize(width: 4, height: 16), inside: CGFloat = 1
        // Two limits of one service stand closer than two services.
        let between: CGFloat = items.contains { $0.levels.count > 1 } ? 3.5 : 2
        var places: [(x: CGFloat, level: Double?, strength: CGFloat)] = [], x: CGFloat = 0
        for item in items {
            for level in item.levels {
                places.append((x, level, item.isStale || level == nil ? 0.45 : 1))
                x += bar.width + inside
            }
            x += between - inside
        }
        return NSImage(size: NSSize(width: x - between, height: bar.height), flipped: false) { _ in
            for place in places {
                let track = NSRect(x: place.x, y: 0, width: bar.width, height: bar.height)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).addClip()
                NSColor.black.withAlphaComponent(0.3 * place.strength).setFill()
                track.fill()
                if let level = place.level, level > 0 {
                    NSColor.black.withAlphaComponent(place.strength).setFill()
                    NSRect(x: track.minX, y: 0, width: bar.width, height: max(2, bar.height * level)).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
    }

    private static func spoken(_ items: [Item]) -> String {
        t("Запас: ", "Zapas: ") + items.map { item in
            "\(item.service.name) " + item.values.map { value in
                switch value {
                case .limit(let remaining): remaining.map(Format.percent) ?? t("невідомо", "unknown")
                case .text(let text): text
                }
            }
            .joined(separator: ", ")
        }
        .joined(separator: "; ")
    }
}
