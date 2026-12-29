import Network
import ServiceManagement
import SwiftUI
import ZapasCore

/// Holds what every service said last and decides when to ask again.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var snapshot: Snapshot
    @Published private(set) var refreshing: Set<ServiceID> = []
    /// How the refresh button answers a press. It always does, even when every number is too fresh to ask again.
    enum Answer { case none, working, done }
    @Published private(set) var answer = Answer.none
    /// Moves once a minute. Everything that depends on time is drawn from it.
    @Published private(set) var now = Date()
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    /// Without a network nothing is asked: the tools would only waste time, and Claude Code would answer from memory.
    @Published private(set) var isOnline = !CommandLine.arguments.contains("--offline")
    /// What the user wants to see and in what form.
    @Published var arrangement: Arrangement {
        didSet {
            guard arrangement != oldValue else { return }
            Self.save(arrangement, Self.arrangementKey)
            // A service that is back after a while has old numbers.
            if !oldValue.off.isSubset(of: arrangement.off) { refresh(.opened) }
        }
    }
    @Published var refreshRate: RefreshRate {
        didSet {
            Self.save(refreshRate, Self.refreshRateKey)
            refresh(.background)
        }
    }
    @Published var notices: NoticeSettings {
        didSet {
            guard notices != oldValue else { return }
            Self.save(notices, Self.noticesKey)
            guard !Self.isTrial, !notices.isSilent else { return }
            // A limit that came back before the user asked about it is no news.
            told += Notice.due(snapshot, of: arrangement, settings: notices, at: Date()).filter { $0.kind == .renewed }
            Task {
                await notifier.ask()
                tell()
            }
        }
    }
    /// `nil` follows the Mac.
    @Published var language = Language.choice {
        didSet {
            Language.choice = language
            snapshot = isDemo ? .demo : snapshot.relabelled()
            // What went wrong is told in the words of the last answer, so they are asked again.
            refresh(.byHand)
        }
    }
    @Published var settingsTab = SettingsTab.panel
    /// The use of a saved limit reset, from the question to the result.
    @Published private(set) var reset: ResetCase?
    /// Nothing was saved by an earlier launch.
    let isFirstLaunch: Bool
    /// The services whose tools were on this Mac at the launch.
    let found: [ServiceID]
    let hasCursor = ["Cursor", "Grok Build"].contains { FileManager.default.fileExists(atPath: "/Applications/\($0).app") }
    let notifier: Notifier
    let updater: Updater
    let ledger: Ledger

    /// Made-up numbers and no requests: how the views are checked by screenshot.
    private let isDemo = CommandLine.arguments.contains("--demo")
    private let network = NWPathMonitor()
    private var clock: Timer?
    private var isReadingClaudeResets = false
    private var presses = 0
    /// The user asked without a network. Right after waking it takes a few seconds to come.
    private var askedOffline: Date?
    /// An answer to a question asked before this moment still has the old limit and the used card.
    private var codexResetAt: Date?
    /// The user went to use a reset of Claude on its website, so the old number is probably wrong.
    private var leftForClaudeAt: Date?
    /// What has been told already.
    private var told: [Notice] { didSet { Self.save(told, Self.toldKey) } }

    init() {
        notifier = Notifier()
        updater = Updater(notifier: notifier)
        ledger = Ledger(isDemo: isDemo)
        found = isDemo ? [.claude, .codex, .antigravity, .grok, .copilot] : ToolSource.installed()
        isFirstLaunch = !Self.isTrial && Storage.isEmpty && UserDefaults.standard.data(forKey: Self.arrangementKey) == nil
        snapshot = isDemo ? .demo : Storage.load().relabelled()
        // GitHub’s tool and Higgsfield’s one say nothing by being there: they are asked below.
        arrangement = isFirstLaunch ? .first(with: found.filter { $0 != .copilot && $0 != .higgsfield }) : Self.savedArrangement()
        refreshRate = Self.saved(Self.refreshRateKey) ?? .usual
        notices = Self.saved(Self.noticesKey) ?? NoticeSettings()
        told = Self.saved(Self.toldKey) ?? []
        if let flag = CommandLine.arguments.firstIndex(of: "--ask-reset") {
            askReset(CommandLine.arguments.dropFirst(flag + 1).first == "claude" ? .claude : .codex)
        }
        guard !isDemo else { return }
        let clock = Timer(timeInterval: 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh(.background) } }
        clock.tolerance = 10
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
        // Right after waking the network is not there yet.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(10))
                self?.refresh(.background)
            }
        }
        // With `--offline` nobody says that the network is back.
        if isOnline {
            network.pathUpdateHandler = { [weak self] path in
                let isOnline = path.status == .satisfied
                Task { @MainActor in self?.networkChanged(isOnline: isOnline) }
            }
            network.start(queue: .global(qos: .utility))
        }
        launchAtLoginOnce()
        if isFirstLaunch {
            Self.save(arrangement, Self.arrangementKey)
            for service in found where !arrangement.isOn(service) { Task { await tryOut(service) } }
        }
        refresh(refreshRate == .onlyOpened ? .opened : .background)
        Task {
            await notifier.check()
            tell()
        }
    }

    // MARK: What to show

    func reading(_ service: ServiceID) -> Reading? { snapshot.reading(service, at: now) }

    var blocks: [Arrangement.Item] { snapshot.blocks(of: arrangement, at: now, hasUsage: ledger.hasLogs && !arrangement.counted.isEmpty) }

    var attention: [Attention] { snapshot.attention(of: arrangement, at: now) }

    func services(in block: Block) -> [ServiceID] { snapshot.services(in: block, of: arrangement, at: now) }

    func barValues(_ service: ServiceID) -> [BarValue] { snapshot.barValues(service, of: arrangement, at: now) }

    /// Whether this is the limit whose number stands in the menu bar, or would stand there.
    func isInBar(_ meter: Meter, of service: ServiceID) -> Bool { snapshot.barLimits(service, of: arrangement, at: now).contains { $0.id == meter.id } }

    /// The last attempt failed, or it has been too long since the last answer.
    func isStale(_ service: ServiceID) -> Bool {
        let record = snapshot[service]
        guard let reading = record.reading else { return false }
        return record.problem != nil || now.timeIntervalSince(reading.takenAt) > refreshRate.pace(service.pace).background * 3
    }

    func isConnected(_ service: ServiceID) -> Bool {
        if isDemo { return snapshot[service].reading != nil }
        return switch service.connection {
        case .key: Keychain.has(service.rawValue)
        case .web: snapshot[service].isConnected
        case .cli: service != .higgsfield || snapshot[service].isConnected
        }
    }

    /// When the newest of the subscriptions was read, or of everything else when there are none.
    var updatedAt: Date? {
        let subscriptions = arrangement.watched(.subscription)
        return (subscriptions.isEmpty ? arrangement.watched : subscriptions).compactMap { snapshot[$0].reading?.takenAt }.max()
    }

    // MARK: Settings

    func openSettings(at tab: SettingsTab, with open: OpenSettingsAction) {
        settingsTab = tab
        open()
        NSApp.activate()
    }

    /// `--arrangement '{…}'` shows another one without saving it: how every look is checked by screenshot.
    private static let isTrial = CommandLine.arguments.contains("--demo") || CommandLine.arguments.contains("--arrangement")
    private static let arrangementKey = "arrangement", refreshRateKey = "refreshRate", noticesKey = "notices", toldKey = "told", resetAttemptKey = "resetAttempt"

    private static func savedArrangement() -> Arrangement {
        guard let flag = CommandLine.arguments.firstIndex(of: "--arrangement") else { return saved(arrangementKey) ?? Arrangement() }
        let text = CommandLine.arguments.dropFirst(flag + 1).first ?? ""
        return (try? JSONDecoder().decode(Arrangement.self, from: Data(text.utf8))) ?? Arrangement()
    }

    private static func saved<Value: Decodable>(_ key: String) -> Value? {
        guard !isTrial, let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private static func save(_ value: some Encodable, _ key: String) {
        guard !isTrial else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    // MARK: Asking

    func refresh(_ trigger: Trigger) {
        now = Date()
        tell()
        refreshSpending(trigger)
        if trigger != .background, !isOnline { askedOffline = now }
        guard !isDemo, isOnline, trigger != .background || refreshRate != .onlyOpened else { return }
        if trigger != .background { Source.hurry(true) } else if !isAsking { Source.hurry(false) }
        for service in arrangement.watched where !refreshing.contains(service) && isWorthAsking(service, trigger) {
            let record = snapshot[service]
            // A window that has started over since the last answer makes that answer useless.
            let isOutdated = record.reading.map { reading in reading.meters.contains { $0.isOver(at: now) && $0.resetsAt! > reading.takenAt } } ?? false
            guard record.attempts.isDue(at: now, pace: refreshRate.pace(service.pace), trigger: isOutdated ? .byHand : trigger) else { continue }
            refreshing.insert(service)
            Task { await ask(service) }
        }
        refreshClaudeResets(trigger)
    }

    /// The resets of Claude have a page of their own and are not among the services.
    private var isAsking: Bool { !refreshing.isEmpty || isReadingClaudeResets }

    private var hasProblems: Bool {
        arrangement.watched.contains { snapshot[$0].problem != nil }
            || arrangement.isOn(.claude) && snapshot.claudeResets.isConnected && snapshot.claudeResets.problem != nil
    }

    /// The refresh button: the numbers and a new version of the app.
    func press() {
        refresh(.byHand)
        updater.lookIfDue(after: 20)
        presses += 1
        let press = presses
        answer = .working
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            while press == presses, isAsking { try? await Task.sleep(for: .seconds(0.1)) }
            guard press == presses else { return }
            answer = isOnline && !hasProblems ? .done : .none
            try? await Task.sleep(for: .seconds(1.5))
            if press == presses { answer = .none }
        }
    }

    /// The logs are on this Mac, so it works without a network too. A hidden block needs no numbers. The clock keeps
    /// up with them, so that whoever opens the panel has only the last minutes to wait for.
    private func refreshSpending(_ trigger: Trigger) {
        let isByClock = trigger == .background && !ledger.isWindowOpen
        guard ledger.isWindowOpen || arrangement[.spending].isShown, !isByClock || refreshRate != .onlyOpened else { return }
        ledger.update(arrangement.counted, atMostEvery: isByClock ? (ledger.isSeen ? 120 : 600) : 5)
    }

    /// Switched on by itself only if it has something to say: many have the tool of GitHub and no Copilot.
    private func tryOut(_ service: ServiceID) async {
        guard let reading = try? await Source.read(service), service != .copilot || CopilotParser.isInUse(reading) else { return }
        accept(reading, from: service)
        arrangement.setOn(service, true)
    }

    /// The answer to the question whether to count the spending. After a no the panel does not ask again.
    func setSpending(_ isWanted: Bool) {
        arrangement.setShown(.spending, isWanted)
        if isWanted { ledger.allow() } else { ledger.forbid() }
        if isWanted { countSpending() }
    }

    func countSpending() { ledger.update(arrangement.counted) }

    /// A page of its own with the pace of the other websites.
    private func refreshClaudeResets(_ trigger: Trigger) {
        let record = snapshot.claudeResets
        guard arrangement.isOn(.claude), record.isConnected, !record.needsSignIn || trigger == .byHand, !isReadingClaudeResets else { return }
        let isBack = trigger == .opened && leftForClaudeAt.map { now.timeIntervalSince($0) < 3600 } ?? false
        guard record.attempts.isDue(at: now, pace: refreshRate.pace(ServiceID.claudeAPI.pace), trigger: isBack ? .byHand : trigger) else { return }
        isReadingClaudeResets = true
        Task {
            defer { isReadingClaudeResets = false }
            do {
                let site = WebSite.of(.claude)
                let reading = try await WebReader.shared.read(site)
                if snapshot.claudeResets.isConnected { accept(reading, from: site) }
            } catch {
                guard snapshot.claudeResets.isConnected else { return }
                refuse(error as? SourceError ?? .failed(t("Не вдалося оновити", "Could not update")), in: \.claudeResets)
            }
        }
    }

    /// What a website has said. Claude's own one knows only about the resets.
    func accept(_ reading: Reading, from site: WebSite) {
        guard site.service == .claude else { return accept(reading, from: site.service) }
        let old = self.reading(.claude)
        snapshot.claudeResets.reading = reading
        snapshot.claudeResets.attempts.succeeded(at: Date())
        snapshot.claudeResets.problem = nil
        snapshot.claudeResets.needsSignIn = false
        snapshot.claudeResets.isConnected = true
        now = Date()
        save()
        let news = old.flatMap { old in self.reading(.claude).flatMap { Notice.granted(from: old, to: $0, of: .claude, settings: notices, at: now) } }
        tell([news].compactMap { $0 })
    }

    private func isWorthAsking(_ service: ServiceID, _ trigger: Trigger) -> Bool {
        switch service.connection {
        // A tool that was signed out may have been signed in again from Terminal, so it is always asked.
        case .cli: service != .higgsfield || ToolSource.isInstalled("higgsfield")
        case .key, .web: isConnected(service) && (!snapshot[service].needsSignIn || trigger == .byHand)
        }
    }

    private func ask(_ service: ServiceID) async {
        let start = Date()
        var isOutdated: Bool { service == .codex && codexResetAt.map { start < $0 } ?? false }
        defer { refreshing.remove(service) }
        do {
            let reading = try await Source.read(service)
            // Disconnected while the answer was on its way: it must not connect the service again.
            if !isOutdated, service.connection == .cli || isConnected(service) { accept(reading, from: service) }
        } catch {
            guard !isOutdated, service.connection == .cli || isConnected(service) else { return }
            refuse(error as? SourceError ?? .failed(t("Не вдалося оновити", "Could not update")), from: service)
        }
    }

    /// What the user has just done here is no news.
    func accept(_ reading: Reading, from service: ServiceID, isNews: Bool = true) {
        // The old answer is the last to know that a limit was used up.
        if isNews, let old = snapshot[service].reading {
            tell(Notice.early(from: old, to: reading, of: service, settings: notices, at: Date()) + [Notice.granted(from: old, to: reading, of: service, settings: notices, at: Date())].compactMap { $0 })
        }
        let isFirst = !snapshot[service].isConnected
        snapshot[service].reading = reading
        snapshot[service].attempts.succeeded(at: Date())
        snapshot[service].problem = nil
        snapshot[service].needsSignIn = false
        snapshot[service].isConnected = true
        if isFirst { snapshot.replaceManual(of: service, with: reading) }
        now = Date()
        save()
        tell()
        // Whoever has just signed in wants to see it.
        if isFirst, service.connection == .web { arrangement.setOn(service, true) }
    }

    /// Tells what has not been told yet. Without the permission nothing is lost: it is told when the permission comes.
    private func tell(_ more: [Notice] = []) {
        guard !Self.isTrial, !notices.isSilent else { return }
        // The cards are told about without a choice in the settings, so the permission may not have been asked yet.
        if notifier.permission == .notDetermined, more.contains(where: { $0.kind == .granted }) {
            Task {
                await notifier.ask()
                if notifier.permission != .notDetermined { tell(more) }
            }
        }
        guard notifier.permission == .authorized else { return }
        let news = (more + Notice.due(snapshot, of: arrangement, settings: notices, at: Date())).filter { notice in !told.contains(where: notice.isSame) }
        guard !news.isEmpty else { return }
        news.forEach(notifier.deliver)
        told = told.filter { $0.date.timeIntervalSinceNow > -30 * 86_400 } + news
    }

    // MARK: Limit resets

    /// Codex and Claude hand them out.
    static let withResets: [ServiceID] = [.codex, .claude]

    /// First the one to use: something to reset, then the nearest date.
    func resetCards(_ service: ServiceID) -> [ResetCard] {
        guard let reading = reading(service) else { return [] }
        let cards = reading.resetCards(at: now)
        return cards.filter { !reading.isIdle($0, at: now) } + cards.filter { reading.isIdle($0, at: now) }
    }

    /// There is nothing to reset now, whichever card is taken.
    func isIdle(_ service: ServiceID) -> Bool {
        guard let reading = reading(service) else { return true }
        return resetCards(service).allSatisfy { reading.isIdle($0, at: now) }
    }

    /// A second click on the badge takes the question back.
    func askReset(_ service: ServiceID) {
        if reset == ResetCase(service: service, stage: .asking) { return closeReset() }
        if !resetCards(service).isEmpty, reset?.stage != .working { reset = ResetCase(service: service, stage: .asking) }
    }

    func closeReset() { if reset?.stage != .working { reset = nil } }

    /// Claude has no way for other programs to use a reset, so its own page does it, with its own question.
    func openClaudeResets() {
        closeReset()
        leftForClaudeAt = Date()
        if !isDemo { NSWorkspace.shared.open(WebSite.of(.claude).page) }
    }

    func useCodexReset() {
        guard reset?.stage != .working, let attempt = ResetAttempt.next(after: Self.saved(Self.resetAttemptKey), cards: resetCards(.codex), at: Date()) else { return }
        reset = ResetCase(service: .codex, stage: .working)
        guard !isDemo else {
            Task {
                try? await Task.sleep(for: .seconds(2))
                snapshot[.codex].reading?.resetCards?.removeFirst()
                snapshot[.codex].reading?.meters[0].remaining = 1
                reset = ResetCase(service: .codex, stage: .done(ResetStage.words(for: .reset)))
            }
            return
        }
        Self.save(attempt, Self.resetAttemptKey)
        Task {
            do {
                let (outcome, reading) = try await ToolSource.useCodexReset(attempt.card, key: attempt.key)
                UserDefaults.standard.removeObject(forKey: Self.resetAttemptKey)
                codexResetAt = Date()
                if let reading {
                    accept(reading, from: .codex, isNews: false)
                } else {
                    // The new limits did not come. The used card must not be offered again, and the limits are asked for at once.
                    if outcome != .nothingToReset, let used = snapshot[.codex].reading?.resetCards?.firstIndex(where: { $0.id == attempt.card }) {
                        snapshot[.codex].reading?.resetCards?.remove(at: used)
                        save()
                    }
                    if refreshing.insert(.codex).inserted { Task { await ask(.codex) } }
                }
                reset = ResetCase(service: .codex, stage: .done(ResetStage.words(for: outcome)))
            } catch {
                reset = ResetCase(service: .codex, stage: .failed((error as? SourceError)?.message ?? error.localizedDescription))
            }
        }
    }

    private func refuse(_ error: SourceError, from service: ServiceID) { refuse(error, in: \.[service]) }

    private func refuse(_ error: SourceError, in record: WritableKeyPath<Snapshot, ServiceRecord>) {
        guard error != .notConnected else { return }
        var wait: Date?
        if case .rateLimited(let until) = error { wait = until ?? Date().addingTimeInterval(15 * 60) }
        if case .signedOut = error { snapshot[keyPath: record].needsSignIn = true }
        snapshot[keyPath: record].attempts.failed(at: Date(), notBefore: wait)
        snapshot[keyPath: record].problem = error.message
        now = Date()
        save()
    }

    private func networkChanged(isOnline: Bool) {
        self.isOnline = isOnline
        guard isOnline else { return }
        // Failures on a dying network say nothing about the services, so they are not a reason to wait.
        for service in ServiceID.allCases where snapshot[service].attempts.failures > 0 && snapshot[service].attempts.notBefore == nil {
            snapshot[service].attempts = Attempts()
        }
        if snapshot.claudeResets.attempts.failures > 0 { snapshot.claudeResets.attempts = Attempts() }
        let isAwaited = askedOffline.map { Date().timeIntervalSince($0) < 60 } ?? false
        askedOffline = nil
        refresh(isAwaited ? .opened : .background)
    }

    /// Made-up numbers never reach the disk, the Keychain or the cookies.
    private func save() {
        if !isDemo { Storage.save(snapshot) }
    }

    // MARK: Connecting

    func saveKey(_ key: String, for service: ServiceID) {
        guard !isDemo, Keychain.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: service.rawValue) else { return }
        snapshot[service].attempts = Attempts()
        snapshot[service].needsSignIn = false
        snapshot[service].problem = nil
        arrangement.setOn(service, true)
        refresh(.byHand)
    }

    /// Forgets the key or the website's sign-in together with the numbers.
    func disconnect(_ service: ServiceID) {
        if !isDemo, service.connection == .key { Keychain.delete(service.rawValue) }
        if service.connection == .web { forgetSignIn(service) }
        snapshot[service] = ServiceRecord()
        save()
    }

    func disconnectClaudeResets() {
        forgetSignIn(.claude)
        if reset?.service == .claude { reset = nil }
        snapshot.claudeResets = ServiceRecord()
        save()
    }

    private func forgetSignIn(_ service: ServiceID) {
        guard !isDemo else { return }
        var others = ServiceID.allCases.filter { $0.connection == .web && isConnected($0) }
        if snapshot.claudeResets.isConnected { others.append(.claude) }
        WebSessions.forget(WebSite.of(service), keeping: others.filter { $0 != service }.map(WebSite.of))
    }

    func setManual(_ balances: [ManualBalance]) {
        // A sum of a service that is switched off would be typed in and seen nowhere.
        for item in balances where !snapshot.manual.contains(where: { $0.id == item.id && $0.service == item.service }) { arrangement.setOn(item.service, true) }
        snapshot.manual = balances
        save()
    }

    // MARK: Login item

    func toggleLaunchAtLogin() {
        guard !isDemo else { return launchAtLogin.toggle() }
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() } else { try? SMAppService.mainApp.register() }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// «Завжди показує» starts with being there after a restart. Only the installed copy, and only the first time.
    private func launchAtLoginOnce() {
        let key = "didSetLaunchAtLogin"
        guard Bundle.main.bundlePath.contains("/Applications/"), !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
