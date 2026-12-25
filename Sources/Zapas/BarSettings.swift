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
                Picker("Вигляд", selection: $store.arrangement.barStyle) {
                    ForEach(BarStyle.allCases) { style in
                        let image = StatusImage.make(items, style: style)
                        HStack(spacing: 10) {
                            Text(style.title)
                            Spacer()
                            Image(nsImage: image)
                            Text("\(Int(image.size.width + Self.sides)) пт").font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        }
                        .tag(style)
                    }
                }
                .pickerStyle(.inline).labelsHidden()
            } header: { Text("Вигляд") } footer: {
                Text("""
                Коли місця бракує, macOS ховає найлівіші значки під «≪». Щоб «Запас» лишався на видноті, перетягніть його \
                ближче до годинника, тримаючи ⌘, або виберіть вужчий вигляд.
                """)
            }
            Section {
                ForEach(services) { service in
                    HStack(alignment: .top, spacing: 8) {
                        DragHandle(id: service, name: service.name, ids: services, order: order) { store.arrangement.move($0, to: $1) }
                        BarRow(store: store, service: service)
                    }
                    .row(service, in: order)
                }
                if services.isEmpty { Text("Усі підписки вимкнено на вкладці «Сервіси».").foregroundStyle(.secondary) }
            } header: { Text("Що показувати") } footer: {
                Text("Числа означають, скільки відсотків лишилося. Тьмяне давно не оновлювалося.")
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
                    Text(service.name)
                }
                .contentShape(.rect)
            }
            .toggleStyle(.checkbox)
            Group {
                if let reading = store.reading(service) {
                    choices(reading).disabled(!isShown)
                } else {
                    Text("Які саме числа, можна буде вибрати після першої відповіді сервісу.").foregroundStyle(.secondary)
                }
            }
            .font(.callout).padding(.leading, 20)
        }
        .padding(.top, 2)
    }

    private func choices(_ reading: Reading) -> some View {
        let ids = Set(reading.meters.map(\.id)), choice = store.arrangement.barChoice(service)
        // A limit that the plan no longer has cannot be unticked, so it does not count.
        let chosen = choice.limits.intersection(ids)
        let hasText = store.arrangement.barStyle == .twoRows || store.arrangement.barStyle == .oneRow
        return Flow {
            if reading.meters.count > 1 {
                check("Найменший ліміт", chosen.isEmpty) { _ in change { $0.limits = [] } }.allowsHitTesting(!chosen.isEmpty)
                    .help("Той, що закінчиться першим. Сам міняється, коли інший стає меншим.")
                ForEach(reading.meters) { meter in
                    check(meter.title, chosen.contains(meter.id)) { isOn in change { $0.limits = isOn ? chosen.union([meter.id]) : chosen.subtracting([meter.id]) } }
                }
            }
            Group {
                check("Час до оновлення", choice.reset) { isOn in change { $0.reset = isOn } }
                if !reading.balances.isEmpty { check("Кредити", choice.credits) { isOn in change { $0.credits = isOn } } }
            }
            .disabled(!hasText).help(hasText ? "" : "Вибраний вигляд показує лише ліміти.")
        }
        .toggleStyle(.checkbox).controlSize(.small)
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
