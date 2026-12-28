import SwiftUI
import ZapasCore

/// Starting, asking, telling: everything that is not about the looks.
struct GeneralSettings: View {
    @ObservedObject var store: Store
    @ObservedObject var notifier: Notifier

    var body: some View {
        Form {
            Section {
                Picker(t("Мова", "Language"), selection: $store.language) {
                    Text(t("Як у системі", "Same as the system") + " (\(Language.ofSystem.name))").tag(Language?.none)
                    Divider()
                    ForEach(Language.allCases) { Text($0.name).tag(Optional($0)) }
                }
                Toggle(t("Запускати при вході в систему", "Open at login"), isOn: Binding(get: { store.launchAtLogin }, set: { _ in store.toggleLaunchAtLogin() }))
                Picker(t("Оновлювати у фоні", "Background updates"), selection: $store.refreshRate) {
                    ForEach(RefreshRate.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text(t("""
                Щоб дізнатися ліміти підписок, «Запас» щоразу запускає claude, codex, agy і grok, тож рідше оновлення менше \
                навантажує Mac. Баланси із сайтів оновлюються раз на годину, у рідшому режимі раз на три. Відкрита панель і кнопка \
                «Оновити» працюють однаково завжди.
                """, """
                To learn the limits of the subscriptions, Zapas starts claude, codex, agy and grok every time, so rarer updates load the Mac \
                less. Balances from websites are updated once an hour, or once in three hours with the rarer choice. Opening the panel and \
                the Refresh button always work the same.
                """))
            }
            Section {
                if notifier.permission == .denied {
                    HStack {
                        Label(t("macOS не дає «Запасу» показувати сповіщення.", "macOS does not let Zapas show notifications."), systemImage: "bell.slash").foregroundStyle(Theme.warning)
                        Spacer()
                        Button(t("Дозволити…", "Allow…")) { notifier.openSystemSettings() }
                    }
                }
                HStack {
                    Toggle(t("Скоро згорять гроші, кредити чи скидання ліміту", "Money, credits or a limit reset expires soon"), isOn: $store.notices.burning)
                    Spacer()
                    Picker(t("Коли попередити", "When to warn"), selection: $store.notices.daysBefore) {
                        ForEach(NoticeSettings.days, id: \.self) { Text($0 == 1 ? t("за день", "a day before") : t("за \($0) дн", "\($0) days before")).tag($0) }
                    }
                    .labelsHidden().fixedSize().disabled(!store.notices.burning)
                }
                HStack {
                    Toggle(t("Ліміт майже вичерпано", "A limit is almost used up"), isOn: $store.notices.low)
                    Spacer()
                    Picker(t("Скільки має лишитися", "How much is left"), selection: $store.notices.lowLimit) {
                        ForEach(NoticeSettings.lowLimits, id: \.self) { Text(t("лишилося \(Format.percent($0))", "\(Format.percent($0)) left")).tag($0) }
                    }
                    .labelsHidden().fixedSize().disabled(!store.notices.low)
                }
                Toggle(t("Тижневий чи місячний ліміт знову повний", "A weekly or monthly limit is full again"), isOn: $store.notices.week)
                Toggle(isOn: $store.notices.hours) {
                    Text(t("П’ятигодинний ліміт знову повний", "A five-hour limit is full again"))
                    Text(t("Лише коли перед тим лишалося \(Format.percent(NoticeSettings.inTheWay)) або менше.", "Only when \(Format.percent(NoticeSettings.inTheWay)) or less was left before."))
                }
                Toggle(t("Дали картку скидання ліміту", "You got a limit reset"), isOn: $store.notices.cards)
            } header: { Text(t("Сповіщення", "Notifications")) } footer: {
                if store.refreshRate == .onlyOpened, !store.notices.isSilent {
                    Text(t("У фоні нічого не оновлюється, тож сповіщення спираються на числа, які були, коли ви востаннє відкривали панель.", "Nothing is updated in the background, so notifications rely on the numbers from the last time you opened the panel."))
                }
            }
            Section {
                UpdateSettings(updater: store.updater)
                LabeledContent(t("Код", "Code")) { Link("github.com/MikeKorotych/zapas", destination: Project.url) }
            }
        }
        .formStyle(.grouped).toggleStyle(.checkbox)
        .frame(width: 560, height: 700)
    }
}
