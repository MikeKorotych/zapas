import SwiftUI
import ZapasCore

/// Which services there are, where the numbers of each come from, and the only place to connect one or to type a sum in.
struct ServicesSettings: View {
    @ObservedObject var store: Store
    @StateObject private var order = DragOrder<ServiceID>()

    var body: some View {
        Form {
            Section {
                Text("""
                Сервіс без позначки зникає звідусіль: його не питають, не рахують у сумі й про нього не попереджають. \
                Ключ і вхід лишаються. На панелі сервіси стоять у тому самому порядку, що й тут.
                """)
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                rows(.subscription)
            } header: { Text("Підписки") } footer: {
                Text("Ліміти питає офіційна програма кожного сервісу, у якій ви вже увійшли. «Запас» не бачить її ключів.")
            }
            Section("Кредити API") { rows(.credits) }
            Section("Студії") { rows(.studio) }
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

    @ViewBuilder private func row(_ service: ServiceID) -> some View {
        switch service {
        case .claude: ToolRow(store: store, service: service, tool: "claude")
        case .codex: ToolRow(store: store, service: service, tool: "codex")
        case .antigravity: ToolRow(store: store, service: service, tool: "agy")
        case .grok: ToolRow(store: store, service: service, tool: "grok")
        case .claudeAPI, .openAI, .googleCloud, .miniMax: SiteRow(store: store, service: service)
        case .openRouter: KeyRow(store: store, service: service, hint: "openrouter.ai/settings/keys")
        case .elevenLabs: KeyRow(store: store, service: service, hint: "потрібне право User: Read")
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
            Text("Вимкнено").foregroundStyle(.secondary)
        } else if store.refreshing.contains(service) {
            Text("Перевіряю…").foregroundStyle(.secondary)
        } else if let problem = record.problem {
            Text(problem).foregroundStyle(Theme.warning)
        } else if let reading = record.reading {
            Text("Оновлено \(Format.age(reading.takenAt, now: store.now))").foregroundStyle(.secondary)
        }
    }
}

private struct Named<Control: View>: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let hint: String
    @ViewBuilder let control: Control

    var body: some View {
        let isOn = store.arrangement.isOn(service)
        HStack(spacing: 10) {
            Toggle(service.name, isOn: Binding(get: { isOn }, set: { store.arrangement.setOn(service, $0) })).toggleStyle(.checkbox).labelsHidden()
                .help(isOn ? "Вимкнути \(service.name)" : "Увімкнути \(service.name)")
            ServiceIcon(service: service, size: 18).frame(width: 22).opacity(isOn ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(service.name)
                HStack(spacing: 6) {
                    if isOn, !hint.isEmpty { Text(hint).foregroundStyle(.secondary) }
                    StatusText(store: store, service: service)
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
    let tool: String

    var body: some View {
        Named(store: store, service: service, hint: "через \(tool)") { EmptyView() }
    }
}

private struct SiteRow: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        Named(store: store, service: service, hint: store.isConnected(service) ? "" : "вхід на сайті сервісу") {
            if store.isConnected(service) {
                if store.snapshot[service].needsSignIn { Button("Увійти знову…") { signIn() } }
                Button("Відключити") { store.disconnect(service) }
            } else {
                Button("Увійти…") { signIn() }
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
                Button("Видалити ключ") { store.disconnect(service) }
            } else {
                SecureField("", text: $key, prompt: Text("API-ключ")).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 170).onSubmit(save)
                Button("Зберегти", action: save).disabled(key.isEmpty)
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
        Named(store: store, service: .higgsfield, hint: store.isConnected(.higgsfield) ? "через higgsfield" : (isInstalled ? "" : "потрібна офіційна програма")) {
            if !store.isConnected(.higgsfield) || store.snapshot[.higgsfield].needsSignIn {
                Button("Скопіювати команду") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
                .help(command)
                Button("Перевірити") { store.refresh(.byHand) }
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
                    TextField("", text: change(item, \.title), prompt: Text("акаунт")).labelsHidden()
                    TextField("", value: change(item, \.amount), format: .number.precision(.fractionLength(item.unit == .credits ? 0...2 : 2...2)))
                        .labelsHidden().multilineTextAlignment(.trailing).frame(width: 70)
                    Text(item.unit == .credits ? "кр." : "$").foregroundStyle(.secondary).lineLimit(1).fixedSize().frame(width: 22, alignment: .leading)
                    DatePicker("", selection: Binding(get: { item.expiresAt ?? store.now }, set: { change(item, \.expiresAt).wrappedValue = $0 }), displayedComponents: .date)
                        .labelsHidden().opacity(item.expiresAt == nil ? 0.35 : 1)
                    Button { store.setManual(store.snapshot.manual.filter { $0.id != item.id }) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help("Прибрати рядок")
                }
            }
            Button("Додати суму") { store.setManual(store.snapshot.manual + [ManualBalance(service: .googleCloud, amount: 0, asOf: Date())]) }
        } header: { Text("Внесено вручну") } footer: {
            Text("Коли сервіс підключено, справжній баланс замінює його рядки. Акаунти, яких цей вхід не бачить, лишаються.")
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
