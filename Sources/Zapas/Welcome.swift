import SwiftUI
import ZapasCore

/// The window of the very first launch: what was found on this Mac and what else can be connected.
struct WelcomeView: View {
    @ObservedObject var store: Store
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        let found = store.found, others = store.arrangement.order.filter { !found.contains($0) && ($0.connection != .cli || $0 == .higgsfield) }
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 60, height: 60).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t("Запас", "Zapas")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            Text(t("Скільки лишилося лімітів і кредитів ваших сервісів ШІ. Числа стоять у рядку меню вгорі екрана, а клац по них відкриває все інше.",
                                   "How much is left of the limits and credits of your AI services. The numbers stand in the menu bar at the top of the screen, and a click on them opens the rest."))
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Section {
                    ForEach(found) { ServiceRow(store: store, service: $0) }
                } header: { Text(t("Знайдено на цьому Mac", "Found on this Mac")) } footer: { Text(footer(found)) }
                if store.ledger.hasLogs { SpendingSettings(store: store, ledger: store.ledger) }
                Section {
                    ForEach(others.filter { $0 == .cursor && store.hasCursor } + others.filter { $0 != .cursor || !store.hasCursor }) { ServiceRow(store: store, service: $0) }
                } header: { Text(t("Ще можна підключити", "You can also connect")) } footer: {
                    Text(t("Вхід лишається між вами й сайтом сервісу, а ключі – у Keychain цього Mac.", "The sign-in stays between you and the website of the service, and keys stay in the Keychain of this Mac."))
                }
                Section {
                    LanguagePicker(store: store)
                    LoginToggle(store: store)
                }
            }
            .formStyle(.grouped).toggleStyle(.green(.checkbox)).environment(\.isWelcome, true)
            Divider()
            HStack {
                Text(t("Усе це є й у налаштуваннях.", "All of this is in the settings too.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(t("Готово", "Done")) { dismissWindow(id: "welcome") }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: 560, height: 700)
    }

    private func footer(_ found: [ServiceID]) -> String {
        let missing = ServiceID.allCases.filter { $0.group == .subscription && !found.contains($0) }.compactMap(\.tool).joined(separator: ", ")
        if found.isEmpty { return t("Жодної з програм немає: \(missing). Коли встановите, увімкніть її в налаштуваннях.", "None of the tools is here: \(missing). Once you install one, turn it on in the settings.") }
        let source = t("Ліміти питає сама програма сервісу, у якій ви вже увійшли. «Запас» не бачить її ключів.", "The service’s own tool, where you are already signed in, asks for the limits. Zapas does not see its keys.")
        return missing.isEmpty ? source : source + " " + t("Не знайдено: \(missing). Коли встановите, увімкніть у налаштуваннях.", "Not found: \(missing). Once installed, turn them on in the settings.")
    }
}

extension EnvironmentValues {
    /// Among the services that nobody has connected yet, a check mark and the word «off» would say nothing.
    @Entry var isWelcome = false
}
