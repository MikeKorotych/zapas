import SwiftUI
import ZapasCore

/// One attempt to use a card. Kept until Codex has answered for sure.
struct ResetAttempt: Codable {
    var card: String?
    var key: String
}

/// The question that is open on the panel, and whose limit it is about.
struct ResetCase: Equatable {
    var service: ServiceID
    var stage: ResetStage
}

enum ResetStage: Equatable {
    case asking, working, done(String), failed(String)

    static func words(for outcome: ResetOutcome) -> String {
        switch outcome {
        case .reset, .alreadyRedeemed: t("Ліміт Codex скинуто", "The Codex limit is reset")
        case .nothingToReset: t("Скидати нічого, картка лишилася у вас", "There is nothing to reset, the card is still yours")
        case .noCredit: t("Карток скидання вже немає", "There are no resets left")
        }
    }
}

/// How many limit resets are saved. A click asks whether to use one.
struct ResetBadge: View {
    @ObservedObject var store: Store
    let service: ServiceID
    /// Only the number, where there is no room for the word.
    var isShort = false
    @State private var isPointedAt = false

    var body: some View {
        let cards = store.resetCards(service), stage = store.reset?.service == service ? store.reset?.stage : nil
        // Quiet while there is nothing to reset: a card used then is a card wasted.
        let isIdle = store.isIdle(service)
        ZStack {
            if !cards.isEmpty {
                Button { store.askReset(service) } label: {
                    HStack(spacing: 3) {
                        // A ticket at rest. Under the pointer it is the arrow again: that is what a click is for.
                        TurningGlyph(isTicket: !isPointedAt || isIdle || stage != nil, isBusy: stage == .working, size: 13, delay: 0.45).padding(.vertical, -1)
                        Text(isShort ? "\(cards.count)" : words(cards)).monospacedDigit().contentTransition(.numericText(countsDown: true))
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(isIdle ? Theme.quiet : Color.white).fixedSize()
                    .padding(.leading, isShort ? 4 : 6).padding(.trailing, isShort ? 6 : 8).padding(.vertical, 2)
                    .background(isIdle ? Theme.plate : Theme.action, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .onHover { isPointedAt = $0 }
                .help(help(cards, isIdle: isIdle))
                .accessibilityLabel(t("Скинути ліміт \(service.name). У запасі \(words(cards))", "Reset the \(service.name) limit. \(words(cards)) saved"))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: cards.count)
        .animation(.snappy, value: isIdle)
    }

    /// «1 скидання», «1 скидання Fable» when all of them are for one model.
    private func words(_ cards: [ResetCard]) -> String {
        let models = Set(cards.map(\.model))
        guard models.count == 1, let model = models.first ?? nil else { return Format.resets(cards.count) }
        return t("\(Format.resets(cards.count)) \(model)", "\(cards.count) \(model) \(cards.count == 1 ? "reset" : "resets")")
    }

    private func help(_ cards: [ResetCard], isIdle: Bool) -> String {
        let dates = cards.compactMap(\.expiresAt).map { t("діє до \(Format.moment($0, now: store.now))", "good until \(Format.moment($0, now: store.now))") }
        let limit = cards.first?.model ?? service.name
        let first = isIdle ? t("Ліміт \(limit) повний, скидати поки нічого", "The \(limit) limit is full, there is nothing to reset yet") : t("Скинути ліміт \(limit) зараз", "Reset the \(limit) limit now")
        let problem = service == .claude ? store.snapshot.claudeResets.problem.map { "claude.ai: \($0)" } : nil
        return ([first] + dates + [problem].compactMap { $0 }).joined(separator: "\n")
    }
}

/// A card cannot be given back, so nothing happens without a second click.
struct ResetQuestion: View {
    @ObservedObject var store: Store
    let service: ServiceID

    var body: some View {
        Unfold(store.reset?.service == service ? store.reset?.stage : nil, gap: 10) { stage in
            HStack(spacing: 11) {
                icon(stage)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(stage)).fontWeight(.semibold)
                    ForEach(lines(stage), id: \.self) { Text($0).font(.subheadline).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
                }
                .id(title(stage)).transition(.opacity)
                Spacer(minLength: 4)
                controls(stage).transition(.opacity)
            }
            .font(.callout)
            .padding(.vertical, 10).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.plate, in: .rect(cornerRadius: 14))
            .padding(.horizontal, -4)
        }
    }

    private func icon(_ stage: ResetStage) -> some View {
        ZStack {
            if case .done = stage {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).transition(.scale(scale: 0.5).combined(with: .opacity))
            } else {
                TurningGlyph(isTicket: true, isBusy: stage == .working, size: 32, delay: 0.08).transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .foregroundStyle(Theme.plenty).frame(width: 34, height: 34).accessibilityHidden(true)
    }

    @ViewBuilder private func controls(_ stage: ResetStage) -> some View {
        switch stage {
        case .asking where service == .claude:
            let isIdle = store.isIdle(service)
            Button(isIdle ? t("Закрити", "Close") : t("Скасувати", "Cancel")) { store.closeReset() }.buttonStyle(CardButton())
            Button { store.openClaudeResets() } label: { Text("claude.ai \(Image(systemName: "arrow.up.right"))") }.buttonStyle(CardButton(isMain: !isIdle))
                .accessibilityLabel(t("Відкрити claude.ai", "Open claude.ai"))
                .help(t("Скидання підтверджують на сторінці claude.ai: іншим програмам Claude цього не дозволяє", "The reset is confirmed on claude.ai: Claude does not let other programs do it"))
        case .asking:
            Button(t("Скасувати", "Cancel")) { store.closeReset() }.buttonStyle(CardButton())
            Button(t("Скинути", "Reset")) { store.useCodexReset() }.buttonStyle(CardButton(isMain: true))
        case .working: EmptyView()
        case .done: Button(t("Добре", "OK")) { store.closeReset() }.buttonStyle(CardButton())
        case .failed:
            Button(t("Закрити", "Close")) { store.closeReset() }.buttonStyle(CardButton())
            Button(t("Ще раз", "Try again")) { store.useCodexReset() }.buttonStyle(CardButton(isMain: true))
        }
    }

    private func title(_ stage: ResetStage) -> String {
        switch stage {
        case .asking:
            store.isIdle(service) ? t("Скидати поки нічого", "Nothing to reset yet") : t("Скинути ліміт \(limit)?", "Reset the \(limit) limit?")
        case .working: t("Скидаю ліміт Codex", "Resetting the Codex limit")
        case .done(let words): words
        case .failed: t("Codex не підтвердив скидання", "Codex did not confirm the reset")
        }
    }

    /// Fable or the whole service.
    private var limit: String { store.resetCards(service).first?.model ?? service.name }

    private func lines(_ stage: ResetStage) -> [String] {
        switch stage {
        case .asking:
            let reading = store.reading(service), card = store.resetCards(service).first
            // How much is left is right above, so only the two dates to choose between.
            let meter = card.flatMap { reading?.meter(for: $0, at: store.now) }
            let itself = store.isIdle(service) ? t("Ліміт \(limit) повний", "The \(limit) limit is full") : meter?.resetsAt.map { date in
                let when = Calendar.current.isDate(date, inSameDayAs: store.now) ? Format.moment(date, now: store.now) : Format.day(date, now: store.now)
                return t("Сам оновиться \(when)", "Resets by itself \(when)")
            }
            let burns = card?.expiresAt.map { t("Картка діє до \(Format.day($0, now: store.now))", "The card is good until \(Format.day($0, now: store.now))") }
            return [itself, burns].compactMap { $0 }
        case .failed(let why): return [why, t("Повторна спроба не спише другу картку.", "Another try does not take a second card.")]
        case .working, .done: return []
        }
    }
}
