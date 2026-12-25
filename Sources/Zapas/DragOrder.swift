import SwiftUI
import ZapasCore

/// Lets the rows of a list change places. A row is taken by its handle, and the others step aside while it moves, so
/// there is nothing to drop.
@MainActor
final class DragOrder<ID: Hashable>: ObservableObject {
    @Published fileprivate var taken: ID?
    fileprivate var middles: [ID: CGFloat] = [:]

    /// Past the middle of a neighbour the row takes its place.
    fileprivate func drag(_ id: ID, to y: CGFloat, among ids: [ID], move: (ID, ID) -> Void) {
        guard let index = ids.firstIndex(of: id) else { return }
        taken = id
        if index + 1 < ids.count, let next = middles[ids[index + 1]], y > next {
            withAnimation(.snappy) { move(id, ids[index + 1]) }
        } else if index > 0, let previous = middles[ids[index - 1]], y < previous {
            withAnimation(.snappy) { move(id, ids[index - 1]) }
        }
    }
}

extension View {
    /// Goes on every row whose handle belongs to the same order.
    func row<ID: Hashable>(_ id: ID, in order: DragOrder<ID>) -> some View {
        opacity(order.taken == nil || order.taken == id ? 1 : 0.5)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { order.middles[id] = $0 }
    }
}

struct DragHandle<ID: Hashable>: View {
    let id: ID
    /// What is moved, for those who hear the window.
    let name: String
    /// All the rows of the list as they stand now.
    let ids: [ID]
    @ObservedObject var order: DragOrder<ID>
    /// Puts the first one in the place of the second.
    let move: (ID, ID) -> Void

    var body: some View {
        let index = ids.firstIndex(of: id) ?? 0
        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).frame(width: 22, height: 22).contentShape(.rect)
            .pointerStyle(order.taken == id ? .grabActive : .grabIdle)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { order.drag(id, to: $0.location.y, among: ids, move: move) }
                .onEnded { _ in withAnimation { order.taken = nil } })
            .help(t("Перетягніть, щоб змінити порядок", "Drag to change the order"))
            .accessibilityRepresentation {
                Stepper(t("Порядок: \(name)", "Order: \(name)"), onIncrement: index > 0 ? { step(to: index - 1) } : nil, onDecrement: index + 1 < ids.count ? { step(to: index + 1) } : nil)
                    .accessibilityValue(t("\(index + 1) з \(ids.count)", "\(index + 1) of \(ids.count)"))
            }
    }

    private func step(to place: Int) { withAnimation(.snappy) { move(id, ids[place]) } }
}

/// Left to right, and on to the next line when there is no room.
struct Flow: Layout {
    var gap: CGFloat = 12, line: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, in: proposal.width ?? .infinity).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, in: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, in width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + line, 0) }
            points.append(CGPoint(x: x, y: y))
            widest = max(widest, x + size.width)
            x += size.width + gap
            height = max(height, size.height)
        }
        return (points, CGSize(width: widest, height: y + height))
    }
}
