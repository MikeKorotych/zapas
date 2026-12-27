import Network
import ServiceManagement
import SwiftUI
import ZapasCore

/// Holds what every service said last and decides when to ask again.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var snapshot: Snapshot
    @Published private(set) var refreshing: Set<ServiceID> = []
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
    let notifier = Notifier()

    /// Made-up numbers and no requests: how the views are checked by screenshot.
    private let isDemo = CommandLine.arguments.contains("--demo")
    private let network = NWPathMonitor()
    private var clock: Timer?
    /// What has been told already.
    private var told: [Notice] { didSet { Self.save(told, Self.toldKey) } }

    init() {
        snapshot = isDemo ? .demo : Storage.load().relabelled()
        arrangement = Self.savedArrangement()
        refreshRate = Self.saved(Self.refreshRateKey) ?? .usual
        notices = Self.saved(Self.noticesKey) ?? NoticeSettings()
        told = Self.saved(Self.toldKey) ?? []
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
        refresh(refreshRate == .onlyOpened ? .opened : .background)
        Task {
            await notifier.check()
            tell()
        }
    }

    // MARK: What to show

    func reading(_ service: ServiceID) -> Reading? { snapshot.reading(service, at: now) }

    var blocks: [Arrangement.Item] { snapshot.blocks(of: arrangement, at: now) }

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
    private static let arrangementKey = "arrangement", refreshRateKey = "refreshRate", noticesKey = "notices", toldKey = "told"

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
        guard !isDemo, isOnline, trigger != .background || refreshRate != .onlyOpened else { return }
        for service in arrangement.watched where !refreshing.contains(service) && isWorthAsking(service, trigger) {
            let record = snapshot[service]
            // A window that has started over since the last answer makes that answer useless.
            let isOutdated = record.reading.map { reading in reading.meters.contains { $0.isOver(at: now) && $0.resetsAt! > reading.takenAt } } ?? false
            guard record.attempts.isDue(at: now, pace: refreshRate.pace(service.pace), trigger: isOutdated ? .byHand : trigger) else { continue }
            refreshing.insert(service)
            Task { await ask(service) }
        }
    }

    private func isWorthAsking(_ service: ServiceID, _ trigger: Trigger) -> Bool {
        switch service.connection {
        // A tool that was signed out may have been signed in again from Terminal, so it is always asked.
        case .cli: service != .higgsfield || ToolSource.isInstalled("higgsfield")
        case .key, .web: isConnected(service) && (!snapshot[service].needsSignIn || trigger == .byHand)
        }
    }

    private func ask(_ service: ServiceID) async {
        defer { refreshing.remove(service) }
        do {
            accept(try await Source.read(service), from: service)
        } catch {
            refuse(error as? SourceError ?? .failed(t("Не вдалося оновити", "Could not update")), from: service)
        }
    }

    func accept(_ reading: Reading, from service: ServiceID) {
        // The old answer is the last to know that a limit was used up.
        tell(snapshot[service].reading.map { Notice.early(from: $0, to: reading, of: service, settings: notices, at: Date()) } ?? [])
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
    }

    /// Tells what has not been told yet. Without the permission nothing is lost: it is told when the permission comes.
    private func tell(_ more: [Notice] = []) {
        guard !Self.isTrial, !notices.isSilent, notifier.permission == .authorized else { return }
        let news = (more + Notice.due(snapshot, of: arrangement, settings: notices, at: Date())).filter { notice in !told.contains(where: notice.isSame) }
        guard !news.isEmpty else { return }
        news.forEach(notifier.deliver)
        told = told.filter { $0.date.timeIntervalSinceNow > -30 * 86_400 } + news
    }

    private func refuse(_ error: SourceError, from service: ServiceID) {
        guard error != .notConnected else { return }
        var wait: Date?
        if case .rateLimited(let until) = error { wait = until ?? Date().addingTimeInterval(15 * 60) }
        if case .signedOut = error { snapshot[service].needsSignIn = true }
        snapshot[service].attempts.failed(at: Date(), notBefore: wait)
        snapshot[service].problem = error.message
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
        refresh(.background)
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
        refresh(.byHand)
    }

    /// Forgets the key or the website's sign-in together with the numbers.
    func disconnect(_ service: ServiceID) {
        if !isDemo, service.connection == .key { Keychain.delete(service.rawValue) }
        if !isDemo, service.connection == .web {
            let others = ServiceID.allCases.filter { $0 != service && $0.connection == .web && isConnected($0) }
            WebSessions.forget(WebSite.of(service), keeping: others.map(WebSite.of))
        }
        snapshot[service] = ServiceRecord()
        save()
    }

    func setManual(_ balances: [ManualBalance]) {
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
