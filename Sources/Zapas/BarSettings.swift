import SwiftUI
import ZapasCore

/// How the numbers stand in the menu bar, whose they are, and which of them.
struct BarSettings: View {
    @ObservedObject var store: Store
    @StateObject private var order = DragOrder<ServiceID>()
    /// What macOS leaves on the sides of every icon.
    private static let sides: CGFloat = 16

    var body: some View {
        let items = StatusImage.items(store), services = store.arrangement.watched(.subscription)
        Form {
            Section {
                Picker(t("Вигляд", "Look"), selection: $store.arrangement.barStyle) {
                    ForEach(BarStyle.allCases) { style in
                        let image = StatusImage.make(items, style: style)
                        HStack(spacing: 10) {
                            Text(style.title)
                            Spacer()
                            Image(nsImage: image)
                            Text(t("\(Int(image.size.width + Self.sides)) пт", "\(Int(image.size.width + Self.sides)) pt")).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        }
                        .tag(style)
                    }
                }
                .pickerStyle(.inline).labelsHidden()
            } header: { Text(t("Вигляд", "Look")) } footer: {
                Text(t("""
                Коли місця бракує, macOS ховає найлівіші значки під «≪». Щоб «Запас» лишався на видноті, перетягніть його \
                ближче до годинника, тримаючи ⌘, або виберіть вужчий вигляд.
                """, """
                When space runs out, macOS hides the leftmost icons under “≪”. To keep Zapas in sight, drag it closer to the clock \
                while holding ⌘, or choose a narrower look.
                """))
            }
            Section {
                ForEach(services) { service in
                    HStack(alignment: .top, spacing: 8) {
                        DragHandle(id: service, name: service.name, ids: services, order: order) { store.arrangement.move($0, to: $1) }
                        BarRow(store: store, service: service)
                    }
                    .row(service, in: order)
                }
                if services.isEmpty { Text(t("Усі підписки вимкнено на вкладці «Сервіси».", "All subscriptions are off on the Services tab.")).foregroundStyle(.secondary) }
            } header: { Text(t("Що показувати", "What to show")) } footer: {
                Text(t("Числа означають, скільки відсотків лишилося. Тьмяне давно не оновлювалося.", "The numbers are percentages left. A dim one has not been updated for long."))
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
    }
}

/// Whether a service stands in the menu bar and with which numbers.
private struct BarRow: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let isShown = store.arrangement.inBar.contains(service)
        VStack(alignment: .leading, spacing: 7) {
            Toggle(isOn: Binding(get: { isShown }, set: { store.arrangement.setInBar(service, $0) })) {
                HStack(spacing: 8) {
                    ServiceIcon(service: service).frame(width: 18)
                    Text(service.fullName)
                }
                .contentShape(.rect)
            }
            .toggleStyle(.green(.checkbox))
            Group {
                if let reading = store.reading(service) {
                    choices(reading).disabled(!isShown)
                } else {
                    Text(t("Які саме числа, можна буде вибрати після першої відповіді сервісу.", "You can choose the numbers after the first answer of the service.")).foregroundStyle(.secondary)
                }
            }
            .font(.callout).padding(.leading, 20)
        }
        .padding(.top, 2)
    }

    private func choices(_ reading: Reading) -> some View {
        let ids = Set(reading.meters.map(\.id)), choice = store.arrangement.barChoice(service)
        // What stands there now, chosen or not. A limit that the plan no longer has cannot be unticked, so it does not count.
        let shown = choice.lowest ? [] : Set(store.snapshot.barLimits(service, of: store.arrangement, at: store.now).map(\.id)).intersection(ids)
        let hasText = store.arrangement.barStyle == .twoRows || store.arrangement.barStyle == .oneRow
        return Flow {
            if reading.meters.count > 1 {
                check(t("Найменший ліміт", "The lowest limit"), choice.lowest) { isOn in change { $0.lowest = isOn; $0.limits = [] } }
                    .help(t("Той, що закінчиться першим. Сам міняється, коли інший стає меншим.", "The one that runs out first. It changes by itself when another gets lower."))
                ForEach(reading.meters) { meter in
                    check(meter.title, shown.contains(meter.id)) { isOn in
                        change { $0.lowest = false; $0.limits = isOn ? shown.union([meter.id]) : shown.subtracting([meter.id]) }
                    }
                    // Without any limit the usual one would come back at once.
                    .allowsHitTesting(shown != [meter.id])
                }
            }
            Group {
                check(t("Час до оновлення", "Time until the reset"), choice.reset) { isOn in change { $0.reset = isOn } }
                if !reading.balances.isEmpty { check(t("Кредити", "Credits"), choice.credits) { isOn in change { $0.credits = isOn } } }
            }
            .disabled(!hasText).help(hasText ? "" : t("Вибраний вигляд показує лише ліміти.", "The chosen look shows only limits."))
        }
        .toggleStyle(.green(.checkbox)).controlSize(.small)
    }

    private func check(_ title: String, _ isOn: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: set)).fixedSize().accessibilityLabel("\(service.name): \(title)")
    }

    private func change(_ edit: (inout BarChoice) -> Void) {
        var choice = store.arrangement.barChoice(service)
        edit(&choice)
        store.arrangement.setBarChoice(service, choice)
    }
}
