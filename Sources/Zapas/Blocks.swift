import SwiftUI
import ZapasCore

// MARK: - Увага

struct AttentionBlock: View {
    let items: [Attention]
    /// Only the nearest one, and how many more there are.
    let isShort: Bool

    var body: some View {
        let shown = Array(items.prefix(isShort ? 1 : 4)), more = items.count - shown.count
        VStack(alignment: .leading, spacing: 6) {
            ForEach(shown) { item in
                HStack(alignment: .firstTextBaseline, spacing: Column.gap) {
                    ServiceIcon(service: item.service, size: 13).frame(width: Column.icon).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    Text("\(Text(item.service.name).fontWeight(.semibold))  \(item.text)")
                    Spacer(minLength: 0)
                    if more > 0, item == shown.last {
                        Text(t("ще \(more)", "\(more) more")).foregroundStyle(Theme.quiet).fixedSize()
                            .help(items.dropFirst(shown.count).map { "\($0.service.name): \($0.text)" }.joined(separator: "\n"))
                    }
                }
            }
        }
        .font(.callout)
        .padding(.vertical, isShort ? 7 : 10).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.plate, in: .rect(cornerRadius: 14))
        .padding(.horizontal, -4)
    }
}

// MARK: - Підписки

struct SubscriptionsBlock: View {
    @ObservedObject var store: Store
    let style: BlockStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            limits
            // Among the bars it stands right under its service.
            if style == .rings || style == .rows {
                ForEach(Store.withResets.filter(store.services(in: .subscriptions).contains)) { ResetQuestion(store: store, service: $0) }
            }
        }
    }

    @ViewBuilder private var limits: some View {
        let services = store.services(in: .subscriptions)
        switch style {
        case .rings:
            HStack(alignment: .top, spacing: 6) {
                ForEach(services) { RingCell(store: store, service: $0).frame(maxWidth: .infinity) }
            }
            .padding(.top, 2)
        case .rows:
            VStack(alignment: .leading, spacing: 7) { ForEach(services) { TightestRow(store: store, service: $0) } }
        default:
            VStack(alignment: .leading, spacing: 10) {
                ForEach(services) { service in
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 4) {
                            ServiceTitle(store: store, service: service)
                            MeterRows(store: store, service: service)
                        }
                        if Store.withResets.contains(service) { ResetQuestion(store: store, service: service) }
                    }
                }
            }
        }
    }
}

/// A service as a ring: the tightest limit.
private struct RingCell: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let meter = store.reading(service)?.headline(at: store.now), trouble = store.trouble(service)
        VStack(spacing: 3) {
            Ring(remaining: meter?.remaining, timeLeft: meter.flatMap(store.timeLeft))
                .frame(width: 58, height: 58)
                .overlay { Text(meter.map { Format.percentDigits($0.remaining) } ?? "–").font(.title3.weight(.semibold)).monospacedDigit().contentTransition(.numericText()).animation(.snappy, value: meter?.remaining) }
                .opacity(store.isStale(service) ? 0.55 : 1)
                .overlay(alignment: .topTrailing) { if Store.withResets.contains(service) { ResetBadge(store: store, service: service, isShort: true).offset(x: 14, y: -4) } }
                .padding(.bottom, 4)
            HStack(spacing: 4) {
                ServiceIcon(service: service, size: 12)
                Text(service.name).font(.callout.weight(.semibold))
            }
            Group {
                if let meter { Text(meter.title) }
                if let trouble {
                    // Only what is wrong: what to do about it is in the tooltip.
                    Text(trouble.text.prefix { $0 != "." }).foregroundStyle(trouble.isWaiting ? Theme.quiet : Theme.warning)
                        .lineLimit(meter == nil ? 3 : 1).multilineTextAlignment(.center)
                } else {
                    Text(meter.map(store.resetText) ?? t("оновився", "reset"))
                }
            }
            .font(.caption).foregroundStyle(Theme.quiet).monospacedDigit()
        }
        .lineLimit(1)
        .contentShape(.rect)
        .help(help)
        .accessibilityElement(children: .ignore)
        .modifier(ResetAction(store: store, service: service))
        .accessibilityLabel(service.name)
        .accessibilityValue([meter.map { t("лишилося \(Format.percent($0.remaining)), \($0.title)", "\(Format.percent($0.remaining)) left, \($0.title)") } ?? t("немає даних", "no data"), trouble?.text].compactMap { $0 }.joined(separator: ", "))
    }

    /// The other windows did not fit, so they are here.
    private var help: String {
        let lines = (store.reading(service)?.meters ?? []).map { meter in
            meter.isOver(at: store.now) ? t("\(meter.title): оновився", "\(meter.title): reset") : "\(meter.title): \(Format.percent(meter.remaining)). \(store.resetHelp(meter))"
        }
        return (lines + [store.trouble(service)?.help].compactMap { $0 }).joined(separator: "\n")
    }
}

/// The badge is inside something that VoiceOver reads as one element, so its click is an action of that element.
private struct ResetAction: ViewModifier {
    @ObservedObject var store: Store
    let service: ServiceID

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if Store.withResets.contains(service), !store.resetCards(service).isEmpty { Button(t("Скинути ліміт", "Reset the limit")) { store.askReset(service) } }
        }
    }
}

private struct Ring: View {
    let remaining: Double?
    /// See `Bar`.
    var timeLeft: Double?

    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: 6)
            if let remaining, remaining > 0 {
                Circle().trim(from: 0, to: remaining)
                    .stroke(Theme.level(remaining), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        // The gap is cut out of the ring itself: a hole drawn over it shows as a grey blot on the glass of the panel.
        .mask {
            let gap = timeLeft == nil ? 0 : 0.015
            Circle().trim(from: gap, to: 1 - gap).stroke(lineWidth: 8).rotationEffect(.degrees(360 * (timeLeft ?? 0) - 90))
        }
        .padding(3)
        .overlay { if let timeLeft { tick(at: timeLeft).foregroundStyle(Theme.tick) } }
        .animation(.snappy, value: remaining)
    }
}

private extension Ring {
    /// Stands across the ring, where the arc would end if the limit were spent evenly.
    func tick(at share: Double) -> some View {
        Capsule().frame(width: 2, height: 10)
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, -2)
            .rotationEffect(.degrees(360 * share))
    }
}

/// A service as one line, in the same grid as the full list.
private struct TightestRow: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let trouble = store.trouble(service)
        if let meter = store.reading(service)?.headline(at: store.now) ?? store.reading(service)?.meters.first(where: \.isHeadline) {
            // There is no line of its own for the sign-in here, and nothing else needs the user.
            MeterRow(store: store, service: service, meter: meter, warning: trouble?.needsSignIn == true ? t("потрібен вхід", "sign in") : nil) { title }
                .modifier(ResetAction(store: store, service: service))
        } else {
            HStack(spacing: Column.gap) {
                title
                Text(trouble?.text ?? t("Чекаю на відповідь…", "Waiting for an answer…")).font(.caption).foregroundStyle(trouble?.isWaiting ?? true ? Theme.quiet : Theme.warning)
                Spacer(minLength: 0)
            }
            .font(.callout).lineLimit(1)
        }
    }

    private var title: some View {
        HStack(spacing: Column.gap) {
            ServiceIcon(service: service).frame(width: Column.icon)
            Text(service.name).fontWeight(.semibold)
            if Store.withResets.contains(service) { ResetBadge(store: store, service: service, isShort: true) }
        }
        .frame(width: Column.title + Column.icon, alignment: .leading)
    }
}

// MARK: - Кредити API

struct CreditsBlock: View {
    @ObservedObject var store: Store
    let style: BlockStyle

    var body: some View {
        let services = store.services(in: .credits)
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(t("Кредити API", "API credits"), note: store.dollars.map { t("разом \(Format.money($0, "USD"))", "\(Format.money($0, "USD")) in total") })
            if style == .total {
                CreditsTotal(store: store, services: services)
                WhatIsMissing(store: store, services: services.filter { $0.group == .credits })
            } else {
                ForEach(services) { service in
                    let balances = store.reading(service)?.balances ?? []
                    ForEach(balances) { BalanceRow(store: store, service: service, balance: $0) }
                    if service.group == .credits { ConnectRow(store: store, service: service, hasNumbers: !balances.isEmpty) }
                }
                TypedNote(store: store)
            }
        }
    }
}

/// All the dollars as one bar: a part for each service, and in each part what burns within two weeks.
private struct CreditsTotal: View {
    @ObservedObject var store: Store
    let services: [ServiceID]

    private struct Part: Identifiable {
        var service: ServiceID
        var balances: [Balance]
        var amount: Double, soon: Double
        /// Dollars for any request. Codex credits only work inside Codex, so they are not in the bar.
        var isMoney: Bool

        var id: ServiceID { service }
    }

    var body: some View {
        let parts = services.compactMap(part)
        let money = parts.filter(\.isMoney), others = parts.filter { !$0.isMoney }, sum = money.reduce(0) { $0 + $1.amount }
        if sum > 0 {
            GeometryReader { space in
                let width = space.size.width - 2 * CGFloat(money.count - 1)
                HStack(spacing: 2) {
                    ForEach(money) { part in
                        HStack(spacing: 0) {
                            Theme.some.frame(width: width * part.soon / sum)
                            Theme.plenty
                        }
                        .frame(width: max(2, width * part.amount / sum))
                        .help(help(part))
                    }
                }
            }
            .frame(height: 12).clipShape(.rect(cornerRadius: 4)).accessibilityHidden(true)
        }
        if !money.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 5) {
                ForEach(money) { part in
                    HStack(spacing: 5) {
                        ServiceIcon(service: part.service, size: 13).frame(width: Column.icon)
                        Text(Format.money(part.amount, "USD"))
                    }
                    .opacity(store.isStale(part.service) ? 0.55 : 1)
                    .help(help(part))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(help(part))
                }
            }
            .font(.callout).monospacedDigit().lineLimit(1)
        }
        if let next = nearest(in: money) {
            HStack(spacing: 5) {
                Circle().fill(Theme.some).frame(width: 7, height: 7)
                Text(next)
            }
            .font(.caption).foregroundStyle(Theme.quiet).monospacedDigit()
        }
        ForEach(others) { part in
            Text(t("Окремо: кредити \(part.service.name) \(part.balances.map(\.shortSum).joined(separator: ", "))", "Apart: \(part.service.name) credits, \(part.balances.map(\.shortSum).joined(separator: ", "))"))
                .font(.caption).foregroundStyle(Theme.quiet).monospacedDigit().help(help(part))
        }
    }

    private func part(_ service: ServiceID) -> Part? {
        let balances = (store.reading(service)?.balances ?? []).filter { $0.amount > 0 }
        guard !balances.isEmpty else { return nil }
        let money = balances.filter { $0.unit == .money("USD") }
        let soon = money.reduce(0) { $0 + $1.burning(after: store.now, before: store.now + Attention.burnsWithin) }
        return Part(service: service, balances: balances, amount: money.reduce(0) { $0 + $1.amount }, soon: soon, isMoney: !money.isEmpty)
    }

    private func help(_ part: Part) -> String {
        part.balances.map { balance in
            ["\(part.service.name)\(balance.title.map { ", \($0)" } ?? ""): \(balance.shortSum)", store.balanceHelp(balance, of: part.service)].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        .joined(separator: "\n")
    }

    private func nearest(in parts: [Part]) -> String? {
        let burning = parts.flatMap { part in part.balances.compactMap { $0.nextExpiry(after: store.now) }.filter(store.burnsSoon).map { (part.service, $0) } }
        guard let (service, grant) = burning.min(by: { $0.1.expiresAt! < $1.1.expiresAt! }) else { return nil }
        let total = parts.reduce(0) { $0 + $1.soon }
        let first = t("\(Format.money(grant.amount, "USD")) у \(service.name) \(Format.day(grant.expiresAt!, now: store.now))", "\(Format.money(grant.amount, "USD")) in \(service.name) on \(Format.day(grant.expiresAt!, now: store.now))")
        return total > grant.amount + 0.004 ? t("За два тижні згорить \(Format.money(total, "USD")), найближче \(first)", "\(Format.money(total, "USD")) expires within two weeks, first \(first)") : t("Згорить \(first)", "Expires soon: \(first)")
    }
}

/// One line for everything that has no numbers yet or wants a new sign-in, instead of a line for each.
private struct WhatIsMissing: View {
    @ObservedObject var store: Store
    let services: [ServiceID]
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let missing = services.filter { store.reading($0)?.balances.isEmpty ?? true }
        let lapsed = services.filter { !missing.contains($0) && store.snapshot[$0].needsSignIn }
        if missing.isEmpty && lapsed.isEmpty {
            TypedNote(store: store)
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if !lapsed.isEmpty { Text(t("Потрібен новий вхід: \(names(lapsed))", "Sign in again: \(names(lapsed))")).foregroundStyle(Theme.warning) }
                    if !missing.isEmpty { Text(t("Без даних: \(names(missing))", "No data: \(names(missing))")).foregroundStyle(Theme.quiet) }
                }
                .font(.caption).lineLimit(1)
                Spacer()
                Button(t("Підключити", "Connect")) { store.openSettings(at: .services, with: openSettings) }.buttonStyle(.glass).controlSize(.small)
            }
        }
    }

    private func names(_ services: [ServiceID]) -> String { services.map(\.name).joined(separator: ", ") }
}

/// A reminder that some sums were typed in and do not go down by themselves.
private struct TypedNote: View {
    @ObservedObject var store: Store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if let oldest = store.snapshot.manual.filter({ $0.service.group == .credits && store.arrangement.isOn($0.service) }).map(\.asOf).min() {
            HStack {
                Label(t("внесено вручну \(Format.day(oldest, now: store.now))", "typed in by hand on \(Format.day(oldest, now: store.now))"), systemImage: "pencil").font(.caption).foregroundStyle(Theme.quiet)
                Spacer()
                Button(t("Підключити", "Connect")) { store.openSettings(at: .services, with: openSettings) }.buttonStyle(.glass).controlSize(.small)
                    .accessibilityLabel(t("Відкрити підключення", "Open the connections"))
            }
        }
    }
}

// MARK: - Студії

struct StudiosBlock: View {
    @ObservedObject var store: Store
    let style: BlockStyle

    var body: some View {
        let services = store.services(in: .studios)
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(t("Студії", "Studios"))
            if style == .tiles {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(services) { StudioCell(store: store, service: $0).frame(maxWidth: .infinity, alignment: .leading) }
                }
            } else {
                ForEach(services) { service in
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
}

/// A studio as a column: its number, and the day that matters under it.
private struct StudioCell: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        let reading = store.reading(service), meter = reading?.meters.first, balance = reading?.balances.first
        let isOver = meter?.isOver(at: store.now) ?? false
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                ServiceIcon(service: service, size: 13)
                Text(service.name).font(.callout)
            }
            Group {
                if let meter {
                    Text(isOver ? "–" : Format.percent(meter.remaining)).font(.title3.weight(.semibold))
                    Bar(remaining: isOver ? nil : meter.remaining, timeLeft: store.timeLeft(meter), thickness: 4)
                } else if let balance {
                    Text(balance.shortSum).font(.title3.weight(.semibold)).minimumScaleFactor(0.8)
                }
            }
            .opacity(store.isStale(service) ? 0.55 : 1)
            if store.snapshot[service].needsSignIn || reading == nil {
                if store.refreshing.contains(service) {
                    Text(t("Чекаю на відповідь…", "Waiting for an answer…")).font(.caption).foregroundStyle(Theme.quiet)
                } else {
                    ConnectButton(store: store, service: service).help(store.snapshot[service].problem ?? "")
                }
            } else {
                Text(meter.map(store.resetText) ?? balance.map(store.termText) ?? "").font(.caption).foregroundStyle(Theme.quiet)
            }
        }
        .monospacedDigit().lineLimit(1)
        .help(meter.map(store.meterHelp) ?? balance.map { store.balanceHelp($0, of: service) } ?? "")
        .accessibilityElement(children: .contain)
    }
}
