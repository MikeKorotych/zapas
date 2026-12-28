import SwiftUI
import ZapasCore

/// Which services there are, where the numbers of each come from, and the only place to connect one or to type a sum in.
struct ServicesSettings: View {
    @ObservedObject var store: Store
    @StateObject private var order = DragOrder<ServiceID>()

    var body: some View {
        Form {
            Section {
                Text(t("""
                Сервіс без позначки зникає звідусіль: його не питають, не рахують у сумі й про нього не попереджають. \
                Ключ і вхід лишаються. На панелі сервіси стоять у тому самому порядку, що й тут.
                """, """
                A service without a check mark disappears everywhere: it is not asked, not counted in the total and gives no warnings. \
                Its key and sign-in stay. The services stand on the panel in the same order as here.
                """))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                rows(.subscription)
            } header: { Text(t("Підписки", "Subscriptions")) } footer: {
                Text(t("Ліміти питає офіційна програма кожного сервісу, у якій ви вже увійшли. «Запас» не бачить її ключів.", "The official tool of each service, where you are already signed in, asks for the limits. Zapas does not see its keys."))
            }
            Section(t("Кредити API", "API credits")) { rows(.credits) }
            Section(t("Студії", "Studios")) { rows(.studio) }
            ManualSection(store: store)
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 720)
    }

    /// In the order of the panel, which is changed here.
    private func rows(_ group: ServiceGroup) -> some View {
        let services = store.arrangement.services(group)
        return ForEach(services) { service in
            HStack(spacing: 8) {
                DragHandle(id: service, name: service.name, ids: services, order: order) { store.arrangement.move($0, to: $1) }
                row(service)
            }
            .row(service, in: order)
        }
    }

    private func row(_ service: ServiceID) -> some View { ServiceRow(store: store, service: service) }
}

/// One service with everything it takes to connect it.
struct ServiceRow: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        switch service {
        case .claude: ClaudeRow(store: store)
        case .codex, .antigravity, .grok, .copilot: ToolRow(store: store, service: service)
        case .cursor, .claudeAPI, .openAI, .googleCloud, .miniMax: SiteRow(store: store, service: service)
        case .openRouter: KeyRow(store: store, service: service, hint: "openrouter.ai/settings/keys")
        case .elevenLabs: KeyRow(store: store, service: service, hint: t("потрібне право User: Read", "needs the User: Read permission"))
        case .higgsfield: HiggsfieldRow(store: store)
        }
    }
}

/// «оновлено 2 хв тому» or what is wrong.
private struct StatusText: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let record = store.snapshot[service]
        if !store.arrangement.isOn(service) {
            Text(t("Вимкнено", "Off")).foregroundStyle(.secondary)
        } else if store.refreshing.contains(service) {
            Text(t("Перевіряю…", "Checking…")).foregroundStyle(.secondary)
        } else if let problem = record.problem {
            Text(problem).foregroundStyle(Theme.warning)
        } else if let reading = record.reading {
            Text(t("Оновлено \(Format.age(reading.takenAt, now: store.now))", "Updated \(Format.age(reading.takenAt, now: store.now))")).foregroundStyle(.secondary)
        }
    }
}

private struct Named<Control: View>: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let hint: String
    @ViewBuilder let control: Control
    @Environment(\.isWelcome) private var isWelcome

    var body: some View {
        // Nothing to switch on yet: it switches on by itself once connected.
        let isWaiting = isWelcome && !store.found.contains(service) && !store.isConnected(service)
        let isOn = store.arrangement.isOn(service) || isWaiting
        HStack(spacing: 10) {
            if !isWaiting { Toggle(service.name, isOn: Binding(get: { isOn }, set: { store.arrangement.setOn(service, $0) })).toggleStyle(.green(.checkbox)).labelsHidden()
                .help(isOn ? t("Вимкнути \(service.name)", "Turn off \(service.name)") : t("Увімкнути \(service.name)", "Turn on \(service.name)")) }
            ServiceIcon(service: service, size: 18).frame(width: 22).opacity(isOn ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(service.fullName)
                HStack(spacing: 6) {
                    if isOn, !hint.isEmpty { Text(hint).foregroundStyle(.secondary) }
                    if !isWaiting { StatusText(store: store, service: service) }
                }
                .font(.caption)
            }
            Spacer()
            control
        }
    }
}

private struct ToolRow: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let tool = service.tool ?? ""
        Named(store: store, service: service, hint: t("через \(tool)", "through \(tool)")) { EmptyView() }
    }
}

/// The limits come from Claude Code, but only the website knows about the saved up resets.
private struct ClaudeRow: View {
    @ObservedObject var store: Store

    var body: some View {
        let resets = store.snapshot.claudeResets
        Named(store: store, service: .claude, hint: t("через claude", "through claude")) {
            if resets.isConnected {
                if let problem = resets.problem { Text(problem).font(.caption).foregroundStyle(Theme.warning).lineLimit(1) }
                if resets.needsSignIn { Button(t("Увійти знову…", "Sign in again…")) { signIn() } }
                Button(t("Відключити картки", "Disconnect the resets")) { store.disconnectClaudeResets() }
            } else {
                Button(t("Картки скидання…", "Limit resets…")) { signIn() }
                    .help(t("Увійдіть на claude.ai, щоб бачити картки скидання ліміту: Claude Code про них не знає", "Sign in at claude.ai to see the saved limit resets: Claude Code does not know about them"))
            }
        }
    }

    private func signIn() { SignInWindow.open(WebSite.of(.claude), store: store) }
}

private struct SiteRow: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        Named(store: store, service: service, hint: store.isConnected(service) ? "" : t("вхід на сайті сервісу", "sign-in on the service’s website")) {
            if store.isConnected(service) {
                if store.snapshot[service].needsSignIn { Button(t("Увійти знову…", "Sign in again…")) { signIn() } }
                Button(t("Відключити", "Disconnect")) { store.disconnect(service) }
            } else {
                Button(t("Увійти…", "Sign in…")) { signIn() }
            }
        }
    }

    private func signIn() { SignInWindow.open(WebSite.of(service), store: store) }
}

private struct KeyRow: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let hint: String
    @State private var key = ""

    var body: some View {
        let hasKey = store.isConnected(service)
        Named(store: store, service: service, hint: hasKey ? "" : hint) {
            if hasKey, !store.snapshot[service].needsSignIn {
                Button(t("Видалити ключ", "Delete the key")) { store.disconnect(service) }
            } else {
                SecureField("", text: $key, prompt: Text(t("API-ключ", "API key"))).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 170).onSubmit(save)
                Button(t("Зберегти", "Save"), action: save).disabled(key.isEmpty)
            }
        }
    }

    private func save() {
        store.saveKey(key, for: service)
        key = ""
    }
}

private struct HiggsfieldRow: View {
    @ObservedObject var store: Store

    var body: some View {
        let isInstalled = ToolSource.isInstalled("higgsfield")
        let signIn = "higgsfield auth login && higgsfield workspace list"
        let command = isInstalled ? signIn : "brew install higgsfield-ai/tap/higgsfield && \(signIn)"
        // Once installed, it says itself what it lacks.
        Named(store: store, service: .higgsfield, hint: store.isConnected(.higgsfield) ? t("через higgsfield", "through higgsfield") : (isInstalled ? "" : t("потрібна офіційна програма", "needs the official tool"))) {
            if !store.isConnected(.higgsfield) || store.snapshot[.higgsfield].needsSignIn {
                Button(t("Скопіювати команду", "Copy the command")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
                .help(command)
                Button(t("Перевірити", "Check")) {
                    store.arrangement.setOn(.higgsfield, true)
                    store.refresh(.byHand)
                }
            }
        }
    }
}

/// Balances the app cannot read itself.
private struct ManualSection: View {
    @ObservedObject var store: Store

    var body: some View {
        Section {
            ForEach(store.snapshot.manual) { item in
                HStack(spacing: 8) {
                    Picker("", selection: change(item, \.service)) {
                        ForEach(ServiceID.allCases.filter { $0.group != .subscription }) { Text($0.name).tag($0) }
                    }
                    .labelsHidden().frame(width: 132)
                    TextField("", text: change(item, \.title), prompt: Text(t("акаунт", "account"))).labelsHidden()
                    TextField("", value: change(item, \.amount), format: .number.precision(.fractionLength(item.unit == .credits ? 0...2 : 2...2)))
                        .labelsHidden().multilineTextAlignment(.trailing).frame(width: 70)
                    Text(item.unit == .credits ? t("кр.", "cr.") : "$").foregroundStyle(.secondary).lineLimit(1).fixedSize().frame(width: 22, alignment: .leading)
                    DatePicker("", selection: Binding(get: { item.expiresAt ?? store.now }, set: { change(item, \.expiresAt).wrappedValue = $0 }), displayedComponents: .date)
                        .labelsHidden().opacity(item.expiresAt == nil ? 0.35 : 1)
                    Button { store.setManual(store.snapshot.manual.filter { $0.id != item.id }) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(t("Прибрати рядок", "Remove the row"))
                }
            }
            Button(t("Додати суму", "Add a sum")) { store.setManual(store.snapshot.manual + [ManualBalance(service: .googleCloud, amount: 0, asOf: Date())]) }
        } header: { Text(t("Внесено вручну", "Typed in by hand")) } footer: {
            Text(t("Коли сервіс підключено, справжній баланс замінює його рядки. Акаунти, яких цей вхід не бачить, лишаються.", "When a service is connected, the real balance replaces its rows. Accounts that this sign-in does not see stay."))
        }
    }

    /// Any edit means that the sum was checked today.
    private func change<Value>(_ item: ManualBalance, _ path: WritableKeyPath<ManualBalance, Value>) -> Binding<Value> {
        Binding(get: { store.snapshot.manual.first { $0.id == item.id }?[keyPath: path] ?? item[keyPath: path] }, set: { value in
            store.setManual(store.snapshot.manual.map { old in
                guard old.id == item.id else { return old }
                var new = old
                new[keyPath: path] = value
                new.asOf = Date()
                return new
            })
        })
    }
}
