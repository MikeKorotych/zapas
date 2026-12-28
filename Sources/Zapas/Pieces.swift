import SwiftUI
import ZapasCore

/// The columns every row keeps to: all limits share one grid, so their bars can be compared across services, and all
/// sums share one column.
enum Column {
    static let icon: CGFloat = 16, gap: CGFloat = 8
    static let title: CGFloat = 150, percent: CGFloat = 42, reset: CGFloat = 74, term: CGFloat = 96
}

struct SectionTitle: View {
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

/// Icon, name, plan, and what is wrong when something is.
struct ServiceTitle: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let reading = store.snapshot[service].reading
        HStack(spacing: Column.gap) {
            ServiceIcon(service: service).frame(width: Column.icon)
            Text(service.name).font(.callout.weight(.semibold))
            if let plan = reading?.plan { Text(plan).font(.callout).foregroundStyle(Theme.quiet) }
            if let note = reading?.notes.first { Text(note).font(.caption).foregroundStyle(Theme.quiet) }
            Spacer()
            if Store.withResets.contains(service) { ResetBadge(store: store, service: service) }
            if let trouble = store.trouble(service) {
                Text(trouble.text).font(.caption).foregroundStyle(trouble.isWaiting ? Theme.quiet : Theme.warning).help(trouble.help)
            }
        }
        .lineLimit(1)
    }
}

/// One line per limit window: what it is, how full, how much, when it starts over.
struct MeterRows: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        ForEach(store.reading(service)?.meters ?? []) { meter in
            MeterRow(store: store, service: service, meter: meter, isBold: store.isInBar(meter, of: service)) {
                Text(meter.title).foregroundStyle(Theme.quiet).frame(width: Column.title - Column.gap, alignment: .leading)
            }
            .padding(.leading, Column.icon + Column.gap)
        }
    }
}

/// The part that is the same whatever stands on the left: the bar, the number, the time.
struct MeterRow<Title: View>: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let meter: Meter
    /// The one that is in the menu bar stands out.
    var isBold = true
    /// Takes the place of the time.
    var warning: String?
    @ViewBuilder let title: Title

    var body: some View {
        let isOver = meter.isOver(at: store.now), strength = store.isStale(service) ? 0.55 : 1
        HStack(spacing: Column.gap) {
            Group {
                title
                Bar(remaining: isOver ? nil : meter.remaining, timeLeft: store.timeLeft(meter))
                Text(isOver ? "–" : Format.percent(meter.remaining)).fontWeight(isBold ? .semibold : .regular)
                    .frame(width: Column.percent, alignment: .trailing)
            }
            .opacity(strength)
            Text(warning ?? store.resetText(meter)).font(.caption).foregroundStyle(warning == nil ? Theme.quiet : Theme.warning)
                .opacity(warning == nil ? strength : 1).frame(width: Column.reset, alignment: .trailing)
        }
        .font(.callout).monospacedDigit().lineLimit(1)
        .help([store.meterHelp(meter), warning == nil ? nil : store.trouble(service)?.help].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(service.name), \(meter.title)")
        .accessibilityValue(isOver ? t("оновився, чекаю нових даних", "reset, waiting for new numbers") : t("лишилося \(Format.percent(meter.remaining)), \(store.resetHelp(meter))", "\(Format.percent(meter.remaining)) left, \(store.resetHelp(meter))"))
    }
}

struct Bar: View {
    /// Nil when nobody knows.
    let remaining: Double?
    /// The share of time left until the reset, marked with a tick. A bar that reaches further is spent slower than time passes.
    var timeLeft: Double?
    var thickness: CGFloat = 6

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                if let remaining, remaining > 0 {
                    Capsule().fill(Theme.level(remaining)).frame(width: max(thickness, space.size.width * remaining))
                }
            }
            // A gap on both sides, so that the tick is seen on any colour. Cut out of the bar itself, see `Ring`.
            .mask(alignment: .leading) {
                if let timeLeft {
                    let middle = place(timeLeft, in: space)
                    HStack(spacing: 6) { Rectangle().frame(width: max(0, middle - 3)); Rectangle() }.padding(.leading, min(0, middle - 3))
                } else {
                    Rectangle()
                }
            }
            .overlay(alignment: .leading) {
                if let timeLeft { Capsule().fill(Theme.tick).frame(width: 2, height: thickness + 6).offset(x: place(timeLeft, in: space) - 1) }
            }
        }
        .frame(height: thickness)
        .animation(.snappy, value: remaining)
    }

    private func place(_ share: Double, in space: GeometryProxy) -> CGFloat { min(space.size.width - 1, max(1, space.size.width * share)) }
}

/// One sum of money or credits and the day it burns.
struct BalanceRow: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let balance: Balance

    var body: some View {
        let expiry = balance.nextExpiry(after: store.now)
        let isTyped = store.isTyped(balance, of: service)
        HStack(spacing: Column.gap) {
            ServiceIcon(service: service).frame(width: Column.icon)
            Text(service.group == .subscription ? walletName : service.name)
            if let detail { Text(detail).foregroundStyle(Theme.quiet).truncationMode(.middle) }
            if isTyped { Image(systemName: "pencil").font(.caption2).foregroundStyle(.secondary).accessibilityLabel(t("внесено вручну", "typed in by hand")) }
            Spacer(minLength: 4)
            Text(balance.shortSum).fontWeight(.semibold).foregroundStyle(balance.amount > 0 ? Color.primary : Theme.quiet).layoutPriority(1)
            Text(store.termText(balance)).font(.caption).foregroundStyle(store.burnsSoon(expiry) ? Theme.warning : Theme.quiet)
                .frame(width: Column.term, alignment: .trailing)
        }
        .font(.callout).monospacedDigit().lineLimit(1)
        .opacity(store.isStale(service) && !isTyped ? 0.55 : 1)
        .help(store.balanceHelp(balance, of: service))
        .accessibilityElement(children: .combine)
    }

    private var walletName: String { service == .grok ? "xAI API" : t("\(service.name), кредити", "\(service.name), credits") }

    /// Which account it is, or how many credits stand behind the dollars.
    private var detail: String? {
        balance.worth != nil ? Format.count(balance.amount) : (balance.title ?? (service.group == .studio ? store.reading(service)?.plan : nil))
    }
}

extension Balance {
    /// "$12,50", "≈ $96,00" for credits with a known price, "1 520 кр."
    var shortSum: String {
        if let worth { return "≈ \(Format.money(worth, "USD"))" }
        return unit == .credits ? t("\(Format.amount(self)) кр.", "\(Format.amount(self)) cr.") : Format.amount(self)
    }
}

/// Offers to connect a service that has no numbers yet, or to sign in again when its numbers are getting old.
struct ConnectRow: View {
    @ObservedObject var store: Store
    let service: ServiceID
    let hasNumbers: Bool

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
                    Text(t("Чекаю на відповідь…", "Waiting for an answer…")).font(.caption).foregroundStyle(Theme.quiet)
                } else {
                    if !hasNumbers, let problem = record.problem { Text(problem).font(.caption).foregroundStyle(Theme.warning) }
                    ConnectButton(store: store, service: service)
                }
            }
            .font(.callout).lineLimit(1)
        }
    }
}

struct ConnectButton: View {
    @ObservedObject var store: Store
    let service: ServiceID
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button(action) {
            if service.connection == .web { SignInWindow.open(WebSite.of(service), store: store) } else { store.openSettings(at: .services, with: openSettings) }
        }
        .buttonStyle(.glass).controlSize(.small).accessibilityLabel("\(action): \(service.name)")
    }

    private var action: String {
        if service.connection == .web, store.snapshot[service].needsSignIn { return t("Увійти", "Sign in") }
        return store.isConnected(service) ? t("Перевірити", "Check") : t("Підключити", "Connect")
    }
}
