import SwiftUI

/// The mark that turns: a full circle each time the arrow becomes the ticket or the other way round, and without a stop while
/// the limit is being reset.
struct TurningGlyph: View {
    var isTicket: Bool
    var isBusy = false
    var size: CGFloat
    /// The first turn waits until the panel is there.
    var delay = 0.0
    @State private var progress = 0.0
    @State private var turns = 0.0
    @State private var hasTurned = false
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        ResetGlyph(progress: progress, size: size)
            .rotationEffect(.degrees((isCalm ? 0 : -360 * turns) - 8 * progress))
            .task(id: [isTicket, isBusy]) { await turn() }
    }

    private func turn() async {
        if !hasTurned, delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        guard !Task.isCancelled else { return }
        hasTurned = true
        let target = isTicket && !isBusy ? 1.0 : 0
        if progress != target {
            withAnimation(isCalm ? .easeInOut(duration: 0.2) : .spring(duration: 0.75, bounce: 0.18)) {
                progress = target
                turns += 1
            }
        }
        guard isBusy, !isCalm else { return }
        try? await Task.sleep(for: .seconds(0.55))
        while !Task.isCancelled {
            withAnimation(.linear(duration: 0.8)) { turns += 1 }
            try? await Task.sleep(for: .seconds(0.8))
        }
    }
}

/// The mark of a saved limit reset. At 0 it is an arrow that goes round, at 1 a ticket with that arrow cut out of it.
/// In between the circle itself grows into the ticket, so it can stop at any moment.
struct ResetGlyph: View, Animatable {
    var progress: Double
    var size: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        // A spring goes a little past the end. The outline may, the parts that fade may not.
        let filled = Self.part(progress, from: 0.35, to: 0.8), cut = Self.part(progress, from: 0.6, to: 1), head = 1 - Self.part(progress, from: 0, to: 0.5)
        let line = StrokeStyle(lineWidth: size * 0.125, lineCap: .round, lineJoin: .round)
        ZStack {
            Outline(progress: progress).fill().opacity(filled)
            Outline(progress: progress).trim(from: 0, to: 0.8 + 0.2 * Self.part(progress, from: 0, to: 0.6)).stroke(style: line)
            Head().scaleEffect(head, anchor: UnitPoint(x: 0.5, y: 0.1))
            ZStack {
                Outline(progress: 0).trim(from: 0, to: 0.8).stroke(style: StrokeStyle(lineWidth: size * 0.19, lineCap: .round))
                Head()
            }
            .scaleEffect(0.46 * (0.5 + 0.5 * cut)).opacity(cut).blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    static func part(_ value: Double, from start: Double, to end: Double) -> Double {
        let x = min(1, max(0, (value - start) / (end - start)))
        return x * x * (3 - 2 * x)
    }

    /// A circle at 0; at 1 a wide card with a notch on each side. Drawn clockwise from the middle of the top edge.
    private struct Outline: Shape {
        var progress: Double

        func path(in rect: CGRect) -> Path {
            let side = min(rect.width, rect.height), p = max(0, progress)
            func between(_ circle: Double, _ card: Double) -> CGFloat { side * (circle + (card - circle) * p) }
            let card = CGRect(x: rect.midX - between(0.8, 1) / 2, y: rect.midY - between(0.8, 0.68) / 2, width: between(0.8, 1), height: between(0.8, 0.68))
            let corner = between(0.4, 0.13), notch = side * 0.15 * ResetGlyph.part(p, from: 0.3, to: 1)
            var path = Path()
            path.move(to: CGPoint(x: card.midX, y: card.minY))
            path.addArc(tangent1End: CGPoint(x: card.maxX, y: card.minY), tangent2End: CGPoint(x: card.maxX, y: card.midY), radius: corner)
            if notch > 0 { path.addRelativeArc(center: CGPoint(x: card.maxX, y: card.midY), radius: notch, startAngle: .degrees(-90), delta: .degrees(-180)) }
            path.addArc(tangent1End: CGPoint(x: card.maxX, y: card.maxY), tangent2End: CGPoint(x: card.midX, y: card.maxY), radius: corner)
            path.addArc(tangent1End: CGPoint(x: card.minX, y: card.maxY), tangent2End: CGPoint(x: card.minX, y: card.midY), radius: corner)
            if notch > 0 { path.addRelativeArc(center: CGPoint(x: card.minX, y: card.midY), radius: notch, startAngle: .degrees(90), delta: .degrees(-180)) }
            path.addArc(tangent1End: CGPoint(x: card.minX, y: card.minY), tangent2End: CGPoint(x: card.midX, y: card.minY), radius: corner)
            path.closeSubpath()
            return path
        }
    }

    /// The arrow points to the left from the top of the circle: back in time.
    private struct Head: Shape {
        func path(in rect: CGRect) -> Path {
            let side = min(rect.width, rect.height), top = CGPoint(x: rect.midX, y: rect.midY - side * 0.4)
            var path = Path()
            path.move(to: CGPoint(x: top.x - side * 0.24, y: top.y))
            path.addLine(to: CGPoint(x: top.x + side * 0.04, y: top.y - side * 0.22))
            path.addLine(to: CGPoint(x: top.x + side * 0.04, y: top.y + side * 0.22))
            path.closeSubpath()
            return path
        }
    }
}
