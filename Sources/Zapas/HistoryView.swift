import SwiftUI
import ZapasCore

/// The window with everything that is known about the spending: any period, every service and every model.
struct HistoryView: View {
    static let width: CGFloat = 640

    @ObservedObject var store: Store
    @ObservedObject var ledger: Ledger
    @State private var period: UsagePeriod
    @State private var pointed: Date?

    init(store: Store) {
        self.store = store
        ledger = store.ledger
        _period = State(initialValue: store.ledger.period)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker(t("Період", "Period"), selection: $period) { ForEach(UsagePeriod.allCases) { Text($0.title).tag($0) } }.fixedSize()
                Spacer()
                Picker(t("Одиниця", "Unit"), selection: $ledger.unit) { ForEach(SpendingUnit.allCases) { Text($0.title).tag($0) } }.fixedSize()
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 24).padding(.vertical, 14)
            if ledger.isAllowed != true {
                SpendingBlock(ledger: ledger, style: .columns, answer: store.setSpending).padding(24)
                Spacer()
            } else if let report = ledger.reports[period] {
                ScrollView { content(report).padding(.horizontal, 24).padding(.bottom, 24) }.scrollBounceBehavior(.basedOnSize)
            } else {
                Spacer()
                CountingRow(progress: ledger.progress ?? 0).frame(width: 260).frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .monospacedDigit()
        .frame(width: Self.width).frame(minHeight: 480, maxHeight: .infinity)
        .onDisappear { ledger.isWindowOpen = false }
        .onAppear {
            ledger.isWindowOpen = true
            store.countSpending()
            ledger.load([period])
        }
        .onChange(of: period) { ledger.load([period]) }
    }

    private func content(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Headline(report: report, unit: ledger.unit, pointed: pointed, isLarge: true)
                Scale(report: report, unit: ledger.unit, pointed: $pointed)
                if let progress = ledger.progress { CountingRow(progress: progress) }
            }
            if report.isEmpty {
                Text(t("За цей час жодної відповіді моделей.", "Not one answer of a model in this time.")).foregroundStyle(.secondary)
            } else {
                Divider()
                shares(report)
                Divider()
                totals(report)
            }
            note(report)
        }
    }

    // MARK: Services and models

    private func shares(_ report: UsageReport) -> some View {
        let services = ServiceID.withUsage.filter { report.services[$0] != nil }.sorted { ledger.unit.value(of: report.services[$0]!) > ledger.unit.value(of: report.services[$1]!) }
        let whole = ledger.unit.value(of: report.total)
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(services) { service in
                let spending = report.services[service]!
                VStack(alignment: .leading, spacing: 5) {
                    row(spending, of: whole) {
                        RoundedRectangle(cornerRadius: 2.5).fill(Theme.share(service)).frame(width: 10, height: 10)
                        ServiceIcon(service: service)
                        Text(service.name).fontWeight(.semibold)
                        Text(Format.answers(spending.answers)).foregroundStyle(.secondary)
                    }
                    let models = report.models[service] ?? []
                    ForEach(models) { model in
                        row(model.spending, of: whole) { Text(model.name).padding(.leading, 18) }.font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func row(_ spending: Spending, of whole: Double, @ViewBuilder name: () -> some View) -> some View {
        HStack(spacing: 7) {
            name()
            Spacer()
            Text(whole > 0 ? Format.percent(ledger.unit.value(of: spending) / whole) : "").foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            Text(Format.tokens(spending.tokens.total)).foregroundStyle(ledger.unit == .tokens ? .primary : .secondary).frame(width: 90, alignment: .trailing)
            Text(spending.unpriced == spending.tokens.total && spending.unpriced > 0 ? "–" : Format.roughMoney(spending.dollars))
                .foregroundStyle(ledger.unit == .money ? .primary : .secondary).frame(width: 80, alignment: .trailing)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    // MARK: Totals

    private func totals(_ report: UsageReport) -> some View {
        let tokens = report.total.tokens
        let cells = [
            (t("Новий вхід", "New input"), Format.tokens(tokens.input)), (t("Записано в кеш", "Written to cache"), Format.tokens(tokens.write + tokens.writeLong)),
            (t("Прочитано з кешу", "Read from cache"), Format.tokens(tokens.read)), (t("Відповіді моделей", "Output"), Format.tokens(tokens.output)),
            (t("Усього токенів", "All tokens"), Format.tokens(tokens.total)), (t("Заощаджено кешем", "Saved by the cache"), Format.roughMoney(report.total.saved)),
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 14) {
            ForEach(cells, id: \.0) { name, value in
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.callout).foregroundStyle(.secondary)
                    Text(value).font(.title3)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func note(_ report: UsageReport) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if report.total.unpriced > 0 { Text(t("Для \(Format.tokens(report.total.unpriced)) токенів ціни немає, у суму вони не входять.", "\(Format.tokens(report.total.unpriced)) tokens have no known price and are not in the sum.")) }
            Text(SpendingBlock.estimate)
            Text(t("Рахується лише те, що claude, codex, agy і grok зробили на цьому Mac.", "Only what claude, codex, agy and grok have done on this Mac is counted."))
        }
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// The chart with the height of its highest column and the days under it.
private struct Scale: View {
    /// For the sum of the highest column.
    private static let margin: CGFloat = 58

    let report: UsageReport
    let unit: SpendingUnit
    @Binding var pointed: Date?

    var body: some View {
        let top = report.columns.map { column in column.services.values.reduce(into: Spending()) { $0 += $1 } }.max { unit.value(of: $0) < unit.value(of: $1) }
        VStack(alignment: .leading, spacing: 5) {
            SpendingChart(report: report, unit: unit, pointed: $pointed).frame(height: 150)
                .background(alignment: .top) { Divider() }
                .overlay(alignment: .topTrailing) {
                    if let top, unit.value(of: top) > 0 {
                        Text(unit.text(top)).font(.caption).foregroundStyle(.secondary).fixedSize().frame(width: Self.margin, alignment: .trailing).offset(x: Self.margin, y: -7)
                    }
                }
            // As many as fit without touching each other, the last one always.
            GeometryReader { space in
                let count = report.columns.count, step = max(1, count / 7), width = space.size.width / CGFloat(max(1, count))
                ForEach(Array(report.columns.enumerated()).filter { (count - 1 - $0.offset) % step == 0 }, id: \.element.id) { index, column in
                    Text(report.period == .day ? Format.hour(column.start) : (report.period == .week ? Format.weekday(column.start) : Format.day(column.start, now: report.columns.last?.start ?? column.start)))
                        .fixedSize().position(x: min(space.size.width - 18, max(18, (CGFloat(index) + 0.5) * width)), y: 7)
                }
            }
            .frame(height: 14).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.trailing, Self.margin).padding(.top, 6)
    }
}
