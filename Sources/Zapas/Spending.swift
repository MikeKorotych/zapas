import SwiftUI
import ZapasCore

/// The block on the panel: what the last week or month comes to, day by day and service by service.
struct SpendingBlock: View {
    @ObservedObject var ledger: Ledger
    let style: BlockStyle
    /// To the question whether to count at all.
    let answer: (Bool) -> Void
    @State private var pointed: Date?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if ledger.isAllowed != true { question } else if style == .sum { line } else { full }
    }

    private var report: UsageReport? { ledger.reports[ledger.period] }

    // MARK: The question

    private var question: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(Block.spending.title)
            Text(t("Скільки токенів пішло за тиждень і місяць і скільки це коштувало б за цінами API.", "How many tokens went in a week and a month, and what they would cost at API prices.")).font(.callout)
            Text(t("Для цього «Запас» читає журнали claude, codex, agy і grok на цьому Mac. Зберігає лише числа та назви моделей, нікуди їх не надсилає.",
                   "For this Zapas reads the logs of claude, codex, agy and grok on this Mac. It keeps only numbers and names of models, and sends them nowhere."))
                .font(.caption).foregroundStyle(Theme.quiet)
            HStack(spacing: 8) {
                Button(t("Порахувати", "Count")) { answer(true) }
                Button(t("Не треба", "No, thanks")) { answer(false) }
            }
            .buttonStyle(.glass).controlSize(.small)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The numbers

    private var line: some View {
        HStack(spacing: 8) {
            Text(Block.spending.title)
            Text(ledger.period.title).foregroundStyle(Theme.quiet)
            Spacer()
            if let report {
                Text(Format.roughMoney(report.total.dollars)).fontWeight(.semibold)
                Text(Format.tokens(report.total.tokens.total)).foregroundStyle(Theme.quiet)
            }
            HistoryButton { openWindow(id: "history") }
        }
        .font(.callout).monospacedDigit().lineLimit(1)
        .help(Self.estimate)
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(Block.spending.title).font(.callout).foregroundStyle(Theme.quiet).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker(t("Період", "Period"), selection: $ledger.period) { ForEach([UsagePeriod.week, .month]) { Text($0.title).tag($0) } }
                Picker(t("Одиниця", "Unit"), selection: $ledger.unit) { ForEach(SpendingUnit.allCases) { Text($0.title).tag($0) } }
                HistoryButton { openWindow(id: "history") }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize(horizontal: false, vertical: true).controlSize(.small)
            if let report {
                Headline(report: report, unit: ledger.unit, pointed: pointed)
                SpendingChart(report: report, unit: ledger.unit, pointed: $pointed).frame(height: 46)
                legend(report)
            }
            if let progress = ledger.progress ?? (report == nil ? 0 : nil) { CountingRow(progress: progress) }
        }
        .monospacedDigit()
    }

    private func legend(_ report: UsageReport) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach([14, 9, 5], id: \.self) { legend(report, gap: $0).fixedSize() }
            legend(report, gap: 5).minimumScaleFactor(0.7)
        }
        .font(.caption).lineLimit(1)
    }

    private func legend(_ report: UsageReport, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(ServiceID.withUsage.filter { report.services[$0] != nil }) { service in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.share(service)).frame(width: 8, height: 8)
                    Text(service.name).foregroundStyle(Theme.quiet)
                    Text(ledger.unit.text(report.services[service] ?? Spending()))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    static var estimate: String {
        t("Оцінка за цінами API, а не рахунок: підписка коштує стільки ж, скільки й завжди.", "An estimate at API prices, not a bill: a subscription costs the same as always.")
    }
}

private struct HistoryButton: View {
    let open: () -> Void

    var body: some View {
        Button(t("Історія витрат", "Spending history"), systemImage: "chart.bar.xaxis", action: open).labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
            .help(t("Історія витрат", "Spending history"))
    }
}

/// The sum of the whole period, or of the column under the pointer.
struct Headline: View {
    let report: UsageReport
    let unit: SpendingUnit
    let pointed: Date?
    var isLarge = false

    var body: some View {
        let column = report.columns.first { $0.start == pointed }
        let sum = column.map { $0.services.values.reduce(into: Spending()) { $0 += $1 } } ?? report.total
        let other: SpendingUnit = unit == .money ? .tokens : .money
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(unit.text(sum)).font(isLarge ? .largeTitle.weight(.semibold) : .title2.weight(.semibold)).contentTransition(.numericText())
            Text(column.map { $0.title(in: report.period) } ?? (unit == .money ? t("за цінами API", "at API prices") : t("токенів", "tokens"))).foregroundStyle(Theme.quiet)
            Spacer()
            Text(other == .tokens ? t("\(other.text(sum)) токенів", "\(other.text(sum)) tokens") : other.text(sum)).foregroundStyle(Theme.quiet)
        }
        .font(.callout).lineLimit(1)
        .help(SpendingBlock.estimate)
        .accessibilityElement(children: .combine)
    }
}

/// The first reading takes from a few seconds to a minute: a heavy month leaves gigabytes.
struct CountingRow: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: progress).progressViewStyle(.linear)
            Text(t("Рахую…", "Counting…")).font(.caption).foregroundStyle(Theme.quiet)
        }
    }
}

extension UsageReport.Column {
    func title(in period: UsagePeriod) -> String {
        period == .day ? "\(Format.hour(start))–\(Format.hour(end))" : Format.weekday(start)
    }
}

/// A column for every hour or day, made of the parts of the services.
struct SpendingChart: View {
    let report: UsageReport
    let unit: SpendingUnit
    @Binding var pointed: Date?

    var body: some View {
        let highest = max(report.columns.map(height).max() ?? 0, .leastNonzeroMagnitude)
        GeometryReader { space in
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(report.columns) { column in
                    let width = space.size.width / CGFloat(report.columns.count)
                    bar(column, share: height(column) / highest, in: CGSize(width: max(2, min(34, width - max(1.5, width * 0.22))), height: space.size.height))
                        .frame(width: width, height: space.size.height, alignment: .bottom)
                        .opacity(pointed == nil || pointed == column.start ? 1 : 0.45)
                }
            }
            .contentShape(.rect)
            // The whole height of a column answers, however low it is.
            .onContinuousHover { phase in
                if case .active(let place) = phase {
                    let index = Int(place.x / space.size.width * CGFloat(report.columns.count))
                    pointed = report.columns.indices.contains(index) ? report.columns[index].start : nil
                } else { pointed = nil }
            }
        }
        .animation(.snappy(duration: 0.25), value: report)
        .animation(.snappy(duration: 0.25), value: unit)
        .accessibilityElement(children: .contain)
    }

    private func height(_ column: UsageReport.Column) -> Double { column.services.values.reduce(0) { $0 + unit.value(of: $1) } }

    private func bar(_ column: UsageReport.Column, share: Double, in room: CGSize) -> some View {
        let services = ServiceID.withUsage.filter { unit.value(of: column.services[$0] ?? Spending()) > 0 }
        let sum = height(column), whole = max(2, room.height * share), gaps = CGFloat(max(0, services.count - 1))
        return VStack(spacing: 1) {
            // The first service stands at the bottom.
            ForEach(services.reversed()) { service in
                Theme.share(service).frame(height: max(1, (whole - gaps) * unit.value(of: column.services[service] ?? Spending()) / max(sum, .leastNonzeroMagnitude)))
            }
            if services.isEmpty { Theme.track.frame(height: 2) }
        }
        .frame(width: room.width).clipShape(UnevenRoundedRectangle(topLeadingRadius: min(3, room.width / 3), topTrailingRadius: min(3, room.width / 3)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(column.title(in: report.period))
        .accessibilityValue(unit.text(column.services.values.reduce(into: Spending()) { $0 += $1 }))
    }
}
