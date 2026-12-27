import AppKit
import SwiftUI
import ZapasCore

/// A colour for each appearance: what reads well on light glass disappears on dark.
private func adaptive(_ light: NSColor, _ dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
}

private func rgb(_ red: Double, _ green: Double, _ blue: Double) -> NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

enum Theme {
    static let plenty = adaptive(rgb(0.11, 0.52, 0.42), rgb(0.33, 0.80, 0.66))
    static let some = adaptive(rgb(0.74, 0.46, 0.04), rgb(0.96, 0.73, 0.32))
    static let little = adaptive(rgb(0.78, 0.20, 0.17), rgb(1.00, 0.45, 0.40))
    /// The same amber as `some`, dark enough on light glass for small text.
    static let warning = adaptive(rgb(0.60, 0.35, 0.02), rgb(0.96, 0.73, 0.32))
    /// Small text next to the numbers. The system's secondary colour has a contrast of only 3:1 on glass.
    static let quiet = adaptive(NSColor(white: 0, alpha: 0.70), NSColor(white: 1, alpha: 0.68))
    /// The plate under the warnings: plain grey. Glass there took on the colours of the desktop.
    static let plate = adaptive(NSColor(white: 0, alpha: 0.06), NSColor(white: 1, alpha: 0.09))

    static func level(_ remaining: Double) -> Color {
        remaining <= 0.15 ? little : (remaining <= 0.4 ? some : plenty)
    }
}

extension ServiceID {
    /// The service's own mark, drawn in the colour of the text around it.
    @MainActor var icon: NSImage {
        if let ready = Self.icons[self] { return ready }
        let name = self == .openAI ? "codex" : rawValue
        let image = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "icons").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "circle.dotted", accessibilityDescription: nil)!
        image.isTemplate = true
        Self.icons[self] = image
        return image
    }

    @MainActor private static var icons: [ServiceID: NSImage] = [:]
}

struct ServiceIcon: View {
    let service: ServiceID
    var size: CGFloat = 15

    var body: some View {
        Image(nsImage: service.icon).resizable().renderingMode(.template).scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// The code is open, and a star helps others find it.
enum Project {
    static let url = URL(string: "https://github.com/MikeKorotych/zapas")!

    @MainActor static let mark: NSImage = {
        let image = Bundle.main.url(forResource: "github", withExtension: "svg", subdirectory: "icons").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "star", accessibilityDescription: nil)!
        image.isTemplate = true
        return image
    }()
}
