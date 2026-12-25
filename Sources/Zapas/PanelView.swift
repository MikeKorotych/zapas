import SwiftUI
import ZapasCore

/// Everything at one glance, always as what is *left*.
struct PanelView: View {
    @ObservedObject var store: Store
    @State private var height: CGFloat = 700

    var body: some View {
        ScrollView {
            PanelContent(store: store)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // With a mouse connected the bar is always there and takes its width from every row.
        .scrollIndicators(.never)
        // As tall as its content, but never past the edge of the smallest screen.
        .frame(width: PanelContent.width, height: min(height, (NSScreen.screens.map(\.visibleFrame.height).min() ?? 800) - 12))
        .onAppear { store.refresh(.opened) }
    }
}

/// The header and the blocks the user has chosen, in their order. The settings show the same view as a preview.
struct PanelContent: View {
    static let width: CGFloat = 440

    @ObservedObject var store: Store

    var body: some View {
        let blocks = store.blocks
        VStack(alignment: .leading, spacing: 12) {
            PanelHeader(store: store)
            ForEach(blocks) { item in
                if isLineNeeded(above: item, in: blocks) { Divider() }
                BlockView(store: store, item: item)
            }
            if blocks.isEmpty { NothingToShow(store: store) }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(width: Self.width)
    }

    /// The card of warnings is set apart by itself.
    private func isLineNeeded(above item: Arrangement.Item, in blocks: [Arrangement.Item]) -> Bool {
        guard let index = blocks.firstIndex(of: item), index > 0 else { return false }
        return item.block != .attention && blocks[index - 1].block != .attention
    }
}

private struct PanelHeader: View {
    @ObservedObject var store: Store
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 8) {
            Text(t("Запас", "Zapas")).font(.headline)
            Text(store.isOnline ? t("скільки лишилося", "what is left") : t("немає інтернету", "no internet")).font(.callout).foregroundStyle(Theme.quiet)
            Spacer()
            Button(t("Оновити", "Refresh"), systemImage: "arrow.clockwise") { store.refresh(.byHand) }
                .labelStyle(RefreshLabel(isRefreshing: !store.refreshing.isEmpty))
                .buttonStyle(.glass).buttonBorderShape(.circle).keyboardShortcut("r").help(hint)
                .accessibilityElement(children: .ignore).accessibilityLabel(t("Оновити", "Refresh")).accessibilityValue(age).accessibilityAddTraits(.isButton)
                .accessibilityAction { store.refresh(.byHand) }
            Button { openURL(Project.url) } label: {
                Image(systemName: "gearshape").hidden().overlay { Image(nsImage: Project.mark).resizable().scaledToFit() }
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).help(t("Код на GitHub. Сподобалося – поставте зірочку", "Code on GitHub. If you like the app, leave a star"))
            .accessibilityElement(children: .ignore).accessibilityLabel(t("Запас на GitHub", "Zapas on GitHub")).accessibilityAddTraits(.isButton)
            .accessibilityAction { openURL(Project.url) }
            Menu(t("Меню", "Menu"), systemImage: "gearshape") { menu }
                .labelStyle(.iconOnly).menuStyle(.button).buttonStyle(.glass).buttonBorderShape(.circle).menuIndicator(.hidden).fixedSize()
                // A menu with only a picture for a label is missing from the accessibility tree.
                .accessibilityRepresentation { Menu(t("Меню", "Menu")) { menu } }
        }
        .focusEffectDisabled()
    }

    private var age: String {
        store.refreshing.isEmpty ? store.updatedAt.map { t("Оновлено \(Format.age($0, now: store.now))", "Updated \(Format.age($0, now: store.now))") } ?? "" : t("Оновлюю…", "Updating…")
    }

    /// The button is only a picture, so the time of the last answer is here.
    private var hint: String { (age.isEmpty ? "" : age + "\n") + t("Оновити зараз (⌘R)", "Refresh now (⌘R)") }

    @ViewBuilder private var menu: some View {
        Button(t("Налаштування…", "Settings…")) { store.openSettings(at: .panel, with: openSettings) }.keyboardShortcut(",")
        Divider()
        Button(t("Вийти", "Quit")) { NSApp.terminate(nil) }
    }
}

/// The arrow or the spinner in the space of the gear, so that all the buttons are the same circle and nothing jumps.
private struct RefreshLabel: LabelStyle {
    let isRefreshing: Bool

    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: "gearshape").hidden().overlay {
            if isRefreshing { ProgressView().controlSize(.mini) } else { configuration.icon }
        }
    }
}

/// One block in the chosen look. A right click changes the look without a trip to the settings.
private struct BlockView: View {
    @ObservedObject var store: Store
    let item: Arrangement.Item
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            switch item.block {
            case .attention: AttentionBlock(items: store.attention, isShort: item.style == .line)
            case .subscriptions: SubscriptionsBlock(store: store, style: item.style)
            case .credits: CreditsBlock(store: store, style: item.style)
            case .studios: StudiosBlock(store: store, style: item.style)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .contextMenu {
            Picker(item.block.title, selection: Binding(get: { item.style }, set: { store.arrangement.setStyle(item.block, $0) })) {
                ForEach(item.block.styles) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Button(t("Сховати блок", "Hide the block")) { store.arrangement.setShown(item.block, false) }
            Divider()
            Button(t("Налаштувати панель…", "Set up the panel…")) { store.openSettings(at: .panel, with: openSettings) }
        }
    }
}

private struct NothingToShow: View {
    @ObservedObject var store: Store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack {
            Text(why).foregroundStyle(Theme.quiet)
            Spacer()
            Button(t("Налаштувати…", "Set up…")) { store.openSettings(at: .panel, with: openSettings) }.buttonStyle(.glass)
        }
        .font(.callout).padding(.vertical, 6)
    }

    private var why: String {
        switch store.arrangement.items.filter(\.isShown).map(\.block) {
        case []: t("Усі блоки сховано.", "All blocks are hidden.")
        case [.attention]: t("Попереджень немає.", "No warnings.")
        default: t("Сервіси цих блоків вимкнено.", "The services of these blocks are off.")
        }
    }
}
