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
    /// Where a limit would be if it were spent evenly.
    static let tick = adaptive(NSColor(white: 0, alpha: 0.62), NSColor(white: 1, alpha: 0.85))
    /// The plate under the warnings: plain grey. Glass there took on the colours of the desktop.
    static let plate = adaptive(NSColor(white: 0, alpha: 0.06), NSColor(white: 1, alpha: 0.09))
    /// The spent part of a bar or a ring. The system's primary colour, made this faint, is lost on glass.
    static let track = adaptive(NSColor(white: 0, alpha: 0.10), NSColor(white: 1, alpha: 0.13))

    /// The chosen part of a switch.
    static let thumb = adaptive(NSColor(white: 1, alpha: 0.95), NSColor(white: 1, alpha: 0.24))

    /// The one main button on a card: white text has to be readable on it.
    static let action = Color(nsColor: rgb(0.11, 0.52, 0.42))

    /// Whose part of a chart it is. Told apart by colour-blind people too, on light and on dark; the name and the sum always stand next to it.
    static func share(_ service: ServiceID) -> Color {
        switch service {
        case .claude: adaptive(rgb(0.96, 0.45, 0.19), rgb(0.91, 0.40, 0.14))
        case .codex: adaptive(rgb(0.15, 0.49, 0.88), rgb(0.20, 0.55, 0.93))
        case .antigravity: adaptive(rgb(0.00, 0.72, 0.58), rgb(0.00, 0.66, 0.53))
        default: adaptive(rgb(0.42, 0.30, 0.89), rgb(0.60, 0.53, 0.94))
        }
    }

    /// How things on the panel unfold and fold back.
    static let unfolding = Animation.spring(duration: 0.42, bounce: 0)

    static func level(_ remaining: Double) -> Color {
        remaining <= 0.15 ? little : (remaining <= 0.4 ? some : plenty)
    }
}

/// Something that comes and goes on the panel: it unfolds from under what is above it, and the window grows with it.
///
/// SwiftUI gives the window the final height at once and only then moves the content, which looks like a jump. Here the height
/// itself is what moves.
struct Unfold<Item: Equatable, Content: View>: View {
    private let item: Item?
    private let gap: CGFloat
    private let content: (Item) -> Content
    /// Stays while the content folds back, when there is no item any more.
    @State private var last: Item?
    @State private var isOpen: Bool
    /// Nothing until it is measured: what is there from the start does not move.
    @State private var height: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var isCalm

    /// `gap` is the space above the content. It folds too, so the stack around must have no spacing of its own.
    init(_ item: Item?, gap: CGFloat, @ViewBuilder content: @escaping (Item) -> Content) {
        self.item = item
        self.gap = gap
        self.content = content
        _last = State(initialValue: item)
        _isOpen = State(initialValue: item != nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let shown = item ?? last {
                content(shown)
                    .padding(.top, gap)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                        if height == nil { height = new } else { withAnimation(motion) { height = new } }
                    }
                    // The same curve inside as for the height, so that the edge of a plate goes together with the window.
                    .animation(motion, value: shown)
                    .scaleEffect(isOpen || isCalm ? 1 : 0.96, anchor: .top)
                    .opacity(isOpen ? 1 : 0)
            }
        }
        .frame(height: isOpen ? height : 0, alignment: .top)
        // Cut only at the bottom: the plates are a little wider than the column.
        .mask { Rectangle().padding(.horizontal, -20) }
        .onChange(of: item) { old, new in
            if let new {
                last = new
                guard !isOpen else { return }
                if old == nil, height == nil { height = 0 }
                withAnimation(motion) { isOpen = true }
            } else {
                withAnimation(motion, completionCriteria: .logicallyComplete) { isOpen = false } completion: {
                    if !isOpen { (last, height) = (nil, nil) }
                }
            }
        }
    }

    private var motion: Animation? { isCalm ? .easeInOut(duration: 0.15) : Theme.unfolding }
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
    static let releases = URL(string: "https://github.com/MikeKorotych/zapas/releases/latest")!

    @MainActor static let mark: NSImage = {
        let image = Bundle.main.url(forResource: "github", withExtension: "svg", subdirectory: "icons").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "star", accessibilityDescription: nil)!
        image.isTemplate = true
        return image
    }()
}
