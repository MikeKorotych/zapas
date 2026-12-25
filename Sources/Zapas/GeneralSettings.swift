import SwiftUI
import ZapasCore

/// Starting, asking, telling: everything that is not about the looks.
struct GeneralSettings: View {
    @ObservedObject var store: Store
    @ObservedObject var notifier: Notifier

    var body: some View {
        Form {
            Section {
                Toggle("Запускати при вході в систему", isOn: Binding(get: { store.launchAtLogin }, set: { _ in store.toggleLaunchAtLogin() }))
                Picker("Оновлювати у фоні", selection: $store.refreshRate) {
                    ForEach(RefreshRate.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("""
                Щоб дізнатися ліміти підписок, «Запас» щоразу запускає claude, codex, agy і grok, тож рідше оновлення менше \
                навантажує Mac. Баланси із сайтів оновлюються раз на годину, у рідшому режимі раз на три. Відкрита панель і кнопка \
                «Оновити» працюють однаково завжди.
                """)
            }
            Section {
                if notifier.permission == .denied {
                    HStack {
                        Label("macOS не дає «Запасу» показувати сповіщення.", systemImage: "bell.slash").foregroundStyle(Theme.warning)
                        Spacer()
                        Button("Дозволити…") { notifier.openSystemSettings() }
                    }
                }
                HStack {
                    Toggle("Скоро згорять гроші, кредити чи скидання ліміту", isOn: $store.notices.burning)
                    Spacer()
                    Picker("Коли попередити", selection: $store.notices.daysBefore) {
                        ForEach(NoticeSettings.days, id: \.self) { Text($0 == 1 ? "за день" : "за \($0) дн").tag($0) }
                    }
                    .labelsHidden().fixedSize().disabled(!store.notices.burning)
                }
                HStack {
                    Toggle("Ліміт майже вичерпано", isOn: $store.notices.low)
                    Spacer()
                    Picker("Скільки має лишитися", selection: $store.notices.lowLimit) {
                        ForEach(NoticeSettings.lowLimits, id: \.self) { Text("лишилося \(Format.percent($0))").tag($0) }
                    }
                    .labelsHidden().fixedSize().disabled(!store.notices.low)
                }
                Toggle("Тижневий чи місячний ліміт знову повний", isOn: $store.notices.week)
                Toggle(isOn: $store.notices.hours) {
                    Text("П’ятигодинний ліміт знову повний")
                    Text("Лише коли перед тим лишалося \(Format.percent(NoticeSettings.inTheWay)) або менше.")
                }
            } header: { Text("Сповіщення") } footer: {
                if store.refreshRate == .onlyOpened, !store.notices.isSilent {
                    Text("У фоні нічого не оновлюється, тож сповіщення спираються на числа, які були, коли ви востаннє відкривали панель.")
                }
            }
            Section {
                LabeledContent("Версія", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                LabeledContent("Код") { Link("github.com/MikeKorotych/zapas", destination: URL(string: "https://github.com/MikeKorotych/zapas")!) }
            }
        }
        .formStyle(.grouped).toggleStyle(.checkbox)
        .frame(width: 560, height: 572)
    }
}
