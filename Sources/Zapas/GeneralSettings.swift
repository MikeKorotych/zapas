import SwiftUI
import ZapasCore

/// Starting, asking, telling: everything that is not about the looks.
struct GeneralSettings: View {
    @ObservedObject var store: Store
    @ObservedObject var notifier: Notifier

    var body: some View {
        Form {
            Section {
                LanguagePicker(store: store)
                LoginToggle(store: store)
                Picker(t("Оновлювати у фоні", "Background updates"), selection: $store.refreshRate) {
                    ForEach(RefreshRate.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text(t("""
                Щоб дізнатися ліміти підписок, «Запас» щоразу запускає claude, codex, agy, grok і gh, тож рідше оновлення менше \
                навантажує Mac. Баланси із сайтів оновлюються раз на годину, у рідшому режимі раз на три. Відкрита панель і кнопка \
                «Оновити» працюють однаково завжди.
                """, """
                To learn the limits of the subscriptions, Zapas starts claude, codex, agy, grok and gh every time, so rarer updates load the Mac \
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
                Toggle(isOn: $store.notices.pace) {
                    Text(t("Ліміту не вистачить до оновлення", "A limit will not last until the reset"))
                    Text(t("Прогноз для тижневих і місячних лімітів, один раз за період.", "A forecast for weekly and monthly limits, once in a period."))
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
            if store.ledger.hasLogs { SpendingSettings(store: store, ledger: store.ledger) }
            Section {
                UpdateSettings(updater: store.updater)
                LabeledContent(t("Код", "Code")) { Link("github.com/MikeKorotych/zapas", destination: Project.url).foregroundStyle(Theme.plenty) }
            }
        }
        .formStyle(.grouped).toggleStyle(.green(.checkbox))
        .frame(width: 560, height: 700)
    }
}

struct LanguagePicker: View {
    @ObservedObject var store: Store

    var body: some View {
        Picker(t("Мова", "Language"), selection: $store.language) {
            Text(t("Як у системі", "Same as the system") + " (\(Language.ofSystem.name))").tag(Language?.none)
            Divider()
            ForEach(Language.allCases) { Text($0.name).tag(Optional($0)) }
        }
    }
}

struct LoginToggle: View {
    @ObservedObject var store: Store

    var body: some View {
        Toggle(t("Запускати при вході в систему", "Open at login"), isOn: Binding(get: { store.launchAtLogin }, set: { _ in store.toggleLaunchAtLogin() }))
    }
}

struct SpendingSettings: View {
    @ObservedObject var store: Store
    @ObservedObject var ledger: Ledger

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { ledger.isAllowed == true }, set: store.setSpending)) {
                Text(t("Рахувати витрати", "Count the spending"))
                Text(t("З журналів claude, codex, agy і grok на цьому Mac. Зберігаються лише числа та назви моделей за три місяці, нікуди не надсилаються. Без позначки пораховане стирається.",
                       "From the logs of claude, codex, agy and grok on this Mac. Only numbers and names of models are kept, for three months, and sent nowhere. Without the check mark what was counted is erased."))
            }
        }
    }
}
