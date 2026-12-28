import SwiftUI

/// A few choices of which one is always taken: a capsule with a light thumb that slides, as in iOS.
///
/// The system's own control turns the accent colour of the Mac in the active window, blue next to grey glass, and goes pale in
/// the panel. This one has the colours of the app and looks the same everywhere.
struct Segments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let values: [Value]
    let name: (Value) -> String
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var width: CGFloat = 0
    /// Where the finger is, while it is down.
    @State private var held: Value?
    @FocusState private var isFocused: Bool
    /// The ring is for the keyboard. A window gives the focus to its first control by itself, and nobody has asked for a ring there.
    @State private var hasRing = false
    @State private var appearedAt = Date.distantFuture

    init(_ title: String, selection: Binding<Value>, of values: [Value], name: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.values = values
        self.name = name
    }

    var body: some View {
        let isSmall = size == .small || size == .mini
        let shown = held ?? selection
        EqualWidths {
            ForEach(values, id: \.self) { value in
                Text(name(value))
                    .foregroundStyle(value == shown ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.quiet))
                    .padding(.horizontal, isSmall ? 9 : 13).padding(.vertical, isSmall ? 3 : 5)
                    .accessibilityAddTraits(value == shown ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { if isEnabled { selection = value } }
            }
        }
        .font((isSmall ? Font.caption : .callout).weight(.medium)).lineLimit(1)
        .background(alignment: .leading) {
            if let index = values.firstIndex(of: shown), width > 0 {
                let part = width / CGFloat(values.count)
                Capsule().fill(Theme.thumb).shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                    .frame(width: part).scaleEffect(held == nil ? 1 : 1.04)
                    .offset(x: part * CGFloat(index))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(2)
        .background(Theme.track, in: .capsule)
        .contentShape(.capsule)
        // A press takes the choice under it at once, and the thumb can be dragged on.
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { touch in
                hasRing = false
                slide { held = value(at: touch.location.x) }
            }
            .onEnded { touch in
                slide {
                    selection = value(at: touch.location.x)
                    held = nil
                }
            })
        .animation(isStill ? nil : Self.sliding, value: selection)
        .opacity(isEnabled ? 1 : 0.4)
        .focusable(isEnabled, interactions: .activate)
        .focused($isFocused).focusEffectDisabled()
        .overlay { if hasRing { Capsule().strokeBorder(Theme.tick, lineWidth: 1.5) } }
        .onAppear { appearedAt = Date() }
        .onChange(of: isFocused) { hasRing = isFocused && Date().timeIntervalSince(appearedAt) > 0.5 }
        .onMoveCommand { direction in
            hasRing = true
            if direction == .left { step(-1) } else if direction == .right { step(1) }
        }
        .fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private static var sliding: Animation { .spring(duration: 0.3, bounce: 0.18) }

    private func slide(_ change: () -> Void) { withAnimation(isStill ? nil : Self.sliding, change) }

    private func value(at place: CGFloat) -> Value {
        let index = Int((place - 2) / max(1, width) * CGFloat(values.count))
        return values[min(values.count - 1, max(0, index))]
    }

    private func step(_ by: Int) {
        guard let index = values.firstIndex(of: selection), values.indices.contains(index + by) else { return }
        selection = values[index + by]
    }
}

/// Side by side, each as wide as the widest.
private struct EqualWidths: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: ceil(sizes.map(\.width).max() ?? 0) * CGFloat(subviews.count), height: ceil(sizes.map(\.height).max() ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width / CGFloat(max(1, subviews.count))
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + width * (CGFloat(index) + 0.5), y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
    }
}
