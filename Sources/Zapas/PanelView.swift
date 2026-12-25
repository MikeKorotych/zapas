import SwiftUI
import ZapasCore

/// Everything at one glance, always as what is *left*. All limits share one grid, so their bars can be compared
/// across services; all sums share one column.
struct PanelView: View {
    @ObservedObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @AppStorage(StatusImage.compactKey) private var isCompact = true
    @State private var height: CGFloat = 700

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                let attention = store.attention
                if !attention.isEmpty { AttentionCard(items: Array(attention.prefix(4))) }
                subscriptions
                Divider()
                credits
                Divider()
                studios
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // With a mouse connected the bar is always there and takes its width from every row.
        .scrollIndicators(.never)
        // As tall as its content, but never past the edge of the smallest screen.
        .frame(width: 440, height: min(height, (NSScreen.screens.map(\.visibleFrame.height).min() ?? 800) - 12))
        .onAppear { store.refresh(.opened) }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("Запас").font(.headline)
            Text("скільки лишилося").font(.callout).foregroundStyle(Theme.quiet)
            Spacer()
            Button { store.refresh(.byHand) } label: {
                HStack(spacing: 5) {
                    if !store.isOnline {
                        Image(systemName: "wifi.slash")
                        Text("Немає інтернету")
                    } else if store.refreshing.isEmpty {
                        Image(systemName: "arrow.clockwise")
                        Text(store.updatedAt.map { Format.age($0, now: store.now) } ?? "Оновити").monospacedDigit()
                    } else {
                        ProgressView().controlSize(.mini)
                        Text("Оновлюю…")
                    }
                }
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).font(.caption).keyboardShortcut("r").help("Оновити зараз (⌘R)")
            .accessibilityLabel("Оновити")
            Menu {
                Button("Підключення…") { openWindow(id: "connections") }
                Toggle("Компактний значок у два рядки", isOn: $isCompact)
                Toggle("Запускати при вході", isOn: Binding(get: { store.launchAtLogin }, set: { _ in store.toggleLaunchAtLogin() }))
                Divider()
                Button("Вийти") { NSApp.terminate(nil) }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.glass).buttonBorderShape(.circle).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Меню")
        }
        .focusEffectDisabled()
    }

    // MARK: Subscriptions

    private var subscriptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ServiceID.menuBar) { service in
                VStack(alignment: .leading, spacing: 4) {
                    ServiceTitle(store: store, service: service)
                    MeterRows(store: store, service: service)
                }
            }
        }
    }

    // MARK: Credits

    /// API balances, then the wallets that belong to the subscriptions themselves.
    private var credits: some View {
        let services = ServiceID.allCases.filter { $0.group == .credits }
        let wallets = ServiceID.menuBar.filter { !(store.reading($0)?.balances.isEmpty ?? true) }
        return VStack(alignment: .leading, spacing: 7) {
            SectionTitle("Кредити API", note: store.snapshot.dollars(at: store.now).map { "разом \(Format.money($0, "USD"))" })
            ForEach(services + wallets) { service in
                let balances = store.reading(service)?.balances ?? []
                ForEach(balances) { BalanceRow(store: store, service: service, balance: $0) }
                if service.group == .credits { ConnectRow(store: store, service: service, hasNumbers: !balances.isEmpty) }
            }
            if let typed = typedNote {
                HStack {
                    Label(typed, systemImage: "pencil").font(.caption).foregroundStyle(Theme.quiet)
                    Spacer()
                    Button("Підключити") { openWindow(id: "connections") }.buttonStyle(.glass).controlSize(.small)
                        .accessibilityLabel("Відкрити підключення")
                }
            }
        }
    }

    private var typedNote: String? {
        store.snapshot.manual.map(\.asOf).min().map { "внесено вручну \(Format.day($0, now: store.now))" }
    }

    // MARK: Studios

    private var studios: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle("Студії")
            ForEach(ServiceID.allCases.filter { $0.group == .studio }) { service in
                if let reading = store.reading(service) {
                    if !reading.meters.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ServiceTitle(store: store, service: service)
                            MeterRows(store: store, service: service)
                        }
                    }
                    ForEach(reading.balances) { BalanceRow(store: store, service: service, balance: $0) }
                }
                ConnectRow(store: store, service: service, hasNumbers: store.reading(service) != nil)
            }
        }
    }
}

// MARK: - Pieces

/// The columns every row keeps to.
private enum Column {
    static let icon: CGFloat = 16, gap: CGFloat = 8
    static let title: CGFloat = 150, percent: CGFloat = 42, reset: CGFloat = 74, term: CGFloat = 96
}

private struct SectionTitle: View {
    let title: String
    let note: String?

    init(_ title: String, note: String? = nil) {
        self.title = title
        self.note = note
    }

    var body: some View {
        HStack {
            Text(title).accessibilityAddTraits(.isHeader)
            Spacer()
            if let note { Text(note).monospacedDigit() }
        }
        .font(.callout).foregroundStyle(Theme.quiet)
    }
}

private struct AttentionCard: View {
    let items: [Attention]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: Column.gap) {
                    ServiceIcon(service: item.service, size: 13).frame(width: Column.icon).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    Text("\(Text(item.service.name).fontWeight(.semibold))  \(item.text)")
                    Spacer(minLength: 0)
                }
            }
        }
        .font(.callout)
        .padding(.vertical, 10).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(Theme.some.opacity(0.16)), in: .rect(cornerRadius: 14))
        .padding(.horizontal, -4)
    }
}

/// Icon, name, plan, and what is wrong when something is.
private struct ServiceTitle: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let record = store.snapshot[service], reading = record.reading
        HStack(spacing: Column.gap) {
            ServiceIcon(service: service).frame(width: Column.icon)
            Text(service.name).font(.callout.weight(.semibold))
            if let plan = reading?.plan { Text(plan).font(.callout).foregroundStyle(Theme.quiet) }
            if let note = reading?.notes.first { Text(note).font(.caption).foregroundStyle(Theme.quiet) }
            Spacer()
            if record.needsSignIn, let problem = record.problem {
                Text(problem).font(.caption).foregroundStyle(Theme.warning)
            } else if store.isStale(service), let reading {
                Text("станом на \(Format.moment(reading.takenAt, now: store.now).replacingOccurrences(of: "о ", with: ""))")
                    .font(.caption).foregroundStyle(Theme.warning).help(record.problem ?? "Давно не оновлювалося")
            } else if reading == nil {
                Text(record.problem ?? "Чекаю на відповідь…").font(.caption).foregroundStyle(record.problem == nil ? Theme.quiet : Theme.warning)
            }
        }
        .lineLimit(1)
    }
}

/// One line per limit window: what it is, how full, how much, when it starts over.
private struct MeterRows: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let meters = store.reading(service)?.meters ?? []
        let headline = store.reading(service)?.headline(at: store.now)
        ForEach(meters) { meter in
            let isOver = meter.isOver(at: store.now)
            HStack(spacing: Column.gap) {
                Text(meter.title).foregroundStyle(Theme.quiet).frame(width: Column.title - Column.gap, alignment: .leading)
                Bar(remaining: isOver ? nil : meter.remaining)
                // The one that is in the menu bar stands out.
                Text(isOver ? "–" : Format.percent(meter.remaining))
                    .fontWeight(meter.id == headline?.id ? .semibold : .regular)
                    .frame(width: Column.percent, alignment: .trailing)
                Text(resetText(meter, isOver: isOver)).font(.caption).foregroundStyle(Theme.quiet).frame(width: Column.reset, alignment: .trailing)
            }
            .font(.callout).monospacedDigit().lineLimit(1)
            .padding(.leading, Column.icon + Column.gap)
            .opacity(store.isStale(service) ? 0.55 : 1)
            .help(help(meter))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(service.name), \(meter.title)")
            .accessibilityValue(isOver ? "оновився, чекаю нових даних" : "лишилося \(Format.percent(meter.remaining)), \(help(meter))")
        }
    }

    private func resetText(_ meter: Meter, isOver: Bool) -> String {
        guard let resetsAt = meter.resetsAt else { return "" }
        return isOver ? "оновився" : Format.duration(resetsAt.timeIntervalSince(store.now))
    }

    private func help(_ meter: Meter) -> String {
        [meter.detail.map { "Лишилося \($0)" }, meter.resetsAt.map { "Оновиться \(Format.moment($0, now: store.now))" }].compactMap { $0 }.joined(separator: ". ")
    }
}

private struct Bar: View {
    /// Nil when nobody knows.
    let remaining: Double?

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.10))
                if let remaining, remaining > 0 {
                    Capsule().fill(Theme.level(remaining)).frame(width: max(6, space.size.width * remaining))
                }
            }
        }
        .frame(height: 6)
        .animation(.snappy, value: remaining)
    }
}

/// One sum of money or credits and the day it burns.
private struct BalanceRow: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let balance: Balance

    var body: some View {
        let expiry = balance.nextExpiry(after: store.now)
        let isTyped = store.manual(service).contains { $0.id.uuidString == balance.id }
        HStack(spacing: Column.gap) {
            ServiceIcon(service: service).frame(width: Column.icon)
            Text(service.group == .subscription ? walletName : service.name)
            if let detail { Text(detail).foregroundStyle(Theme.quiet).truncationMode(.middle) }
            if isTyped { Image(systemName: "pencil").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("внесено вручну") }
            Spacer(minLength: 4)
            Text(sum).fontWeight(.semibold).foregroundStyle(balance.amount > 0 ? Color.primary : Theme.quiet).layoutPriority(1)
            Text(term(expiry)).font(.caption).foregroundStyle(isSoon(expiry) ? Theme.warning : Theme.quiet)
                .frame(width: Column.term, alignment: .trailing)
        }
        .font(.callout).monospacedDigit().lineLimit(1)
        .opacity(store.isStale(service) && !isTyped ? 0.55 : 1)
        .help(help(expiry, isTyped: isTyped))
        .accessibilityElement(children: .combine)
    }

    private var walletName: String { service == .grok ? "xAI API" : "\(service.name), кредити" }

    /// Which account it is, or how many credits stand behind the dollars.
    private var detail: String? {
        balance.worth != nil ? Format.count(balance.amount) : (balance.title ?? (service.group == .studio ? store.reading(service)?.plan : nil))
    }

    private var sum: String {
        if let worth = balance.worth { return "≈ \(Format.money(worth, "USD"))" }
        return balance.unit == .credits ? "\(Format.amount(balance)) кр." : Format.amount(balance)
    }

    private func term(_ expiry: Grant?) -> String {
        if let date = expiry?.expiresAt { return "до \(Format.day(date, now: store.now))" }
        return balance.burnedAt.map { "згоріло \(Format.day($0, now: store.now))" } ?? ""
    }

    private func isSoon(_ expiry: Grant?) -> Bool {
        expiry?.expiresAt.map { $0.timeIntervalSince(store.now) < 14 * 86_400 } ?? false
    }

    private func help(_ expiry: Grant?, isTyped: Bool) -> String {
        var lines: [String] = []
        if let expiry, let date = expiry.expiresAt, expiry.amount < balance.amount - 0.004 {
            let part = balance.unit == .credits ? "\(Format.count(expiry.amount)) кредитів" : Format.amount(Balance(id: "", amount: expiry.amount, unit: balance.unit))
            lines.append("З них \(part) згорить \(Format.day(date, now: store.now))")
        }
        if let burnedAt = balance.burnedAt { lines.append("\(balance.amount > 0 ? "Частина згоріла" : "Згоріло") \(Format.moment(burnedAt, now: store.now))") }
        if isTyped, let typed = store.manual(service).first(where: { $0.id.uuidString == balance.id }) {
            lines.append("Внесено вручну \(Format.day(typed.asOf, now: store.now))")
        } else if let reading = store.snapshot[service].reading {
            lines.append("Оновлено \(Format.moment(reading.takenAt, now: store.now))")
        }
        if let problem = store.snapshot[service].problem { lines.append(problem) }
        return lines.joined(separator: "\n")
    }
}

/// Offers to connect a service that has no numbers yet, or to sign in again when its numbers are getting old.
private struct ConnectRow: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let hasNumbers: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let record = store.snapshot[service]
        if !hasNumbers || record.needsSignIn {
            HStack(spacing: Column.gap) {
                if hasNumbers {
                    Color.clear.frame(width: Column.icon, height: 1)
                } else {
                    ServiceIcon(service: service).frame(width: Column.icon)
                    Text(service.name)
                    if let note = record.reading?.notes.first { Text(note).font(.caption).foregroundStyle(Theme.quiet) }
                }
                if hasNumbers, let problem = record.problem { Text(problem).font(.caption).foregroundStyle(Theme.warning) }
                Spacer()
                if store.refreshing.contains(service) {
                    Text("Чекаю на відповідь…").font(.caption).foregroundStyle(Theme.quiet)
                } else {
                    if !hasNumbers, let problem = record.problem { Text(problem).font(.caption).foregroundStyle(Theme.warning) }
                    Button(action, action: connect).buttonStyle(.glass).controlSize(.small).accessibilityLabel("\(action): \(service.name)")
                }
            }
            .font(.callout).lineLimit(1)
        }
    }

    private var action: String {
        if service.connection == .web, store.snapshot[service].needsSignIn { return "Увійти" }
        return store.isConnected(service) ? "Перевірити" : "Підключити"
    }

    private func connect() {
        if service.connection == .web { SignInWindow.open(WebSite.of(service), store: store) } else { openWindow(id: "connections") }
    }
}
