import SwiftUI
import ZapasCore

enum SettingsTab: String {
    case panel, bar, services, general
}

struct SettingsView: View {
    @ObservedObject var store: Store

    var body: some View {
        TabView(selection: $store.settingsTab) {
            Tab("Панель", systemImage: "rectangle.stack", value: .panel) { PanelSettings(store: store) }
            Tab("Рядок меню", systemImage: "menubar.rectangle", value: .bar) { BarSettings(store: store) }
            Tab("Сервіси", systemImage: "link", value: .services) { ServicesSettings(store: store) }
            Tab("Загальні", systemImage: "gearshape", value: .general) { GeneralSettings(store: store, notifier: store.notifier) }
        }
        .modifier(OutlineAfterTab())
    }
}

/// With the keyboard navigation of macOS on, the first control is outlined as soon as the window opens, as if it stood
/// out for a reason. So the outline waits for Tab, as in browsers.
private struct OutlineAfterTab: ViewModifier {
    @State private var isOutlined = false
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content.focusEffectDisabled(!isOutlined)
            .onAppear {
                isOutlined = false
                monitor = monitor ?? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    if event.specialKey == .tab || event.specialKey == .backTab { isOutlined = true }
                    return event
                }
            }
            .onDisappear {
                monitor.map(NSEvent.removeMonitor)
                monitor = nil
            }
    }
}

/// The blocks on the right, and on the left the panel itself as it will be.
private struct PanelSettings: View {
    @ObservedObject var store: Store
    @StateObject private var order = DragOrder<Block>()
    @State private var height: CGFloat = 800
    private static let previewWidth: CGFloat = 330

    var body: some View {
        // The whole panel is always in sight, so a very tall one is a little smaller.
        let scale = min(0.66, 520 / height)
        Form {
            Section {
                ForEach(store.arrangement.items) { BlockRow(store: store, item: $0, order: order).row($0.block, in: order) }
            } footer: {
                Text("""
                Схований блок лише не видно: його сервіси далі оновлюються, тож попередження в «Увазі» й числа в рядку меню лишаються. \
                Щоб сервіс зник звідусіль, вимкніть його на вкладці «Сервіси».
                """)
            }
            Section {
                HStack {
                    Text("Вигляд блока можна змінити й на самій панелі: клацніть його правою кнопкою.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Початковий вигляд") { store.arrangement.resetPanel() }.disabled(store.arrangement.isPanelUntouched)
                }
            }
        }
        .formStyle(.grouped).scrollDisabled(true)
        // The form takes the whole width and the panel lies over its margin: the toolbar is shaded above every scroll view
        // on its own, so two of them side by side would split it in the middle.
        .contentMargins(.leading, Self.previewWidth, for: .scrollContent)
        .overlay(alignment: .topLeading) {
            PanelContent(store: store)
                .disabled(true).allowsHitTesting(false).accessibilityHidden(true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: PanelContent.width * scale, height: height * scale, alignment: .topLeading)
                .background(.background, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
                .frame(width: Self.previewWidth).padding(.top, 20)
        }
        .frame(width: 800, height: 560, alignment: .top)
    }
}

private struct BlockRow: View {
    @ObservedObject var store: Store
    let item: Arrangement.Item
    @ObservedObject var order: DragOrder<Block>

    var body: some View {
        let block = item.block
        HStack(spacing: 8) {
            DragHandle(id: block, name: block.title, ids: store.arrangement.items.map(\.block), order: order) { store.arrangement.move($0, to: $1) }
            Toggle(block.title, isOn: Binding(get: { item.isShown }, set: { store.arrangement.setShown(block, $0) })).toggleStyle(.checkbox)
            Spacer()
            Picker("Вигляд: \(block.title)", selection: Binding(get: { item.style }, set: { store.arrangement.setStyle(block, $0) })) {
                ForEach(block.styles) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().disabled(!item.isShown)
        }
    }
}
