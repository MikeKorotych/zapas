import AppKit
import Network
import ServiceManagement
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

    /// Made-up numbers and no requests: how the views are checked by screenshot.
    private let isDemo = CommandLine.arguments.contains("--demo")
    private let network = NWPathMonitor()
    private var clock: Timer?

    init() {
        snapshot = isDemo ? .demo : Storage.load()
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
        network.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(isOnline: isOnline) }
        }
        network.start(queue: .global(qos: .utility))
        launchAtLoginOnce()
        refresh(.background)
    }

    // MARK: What to show

    func reading(_ service: ServiceID) -> Reading? { snapshot.reading(service, at: now) }

    func manual(_ service: ServiceID) -> [ManualBalance] { snapshot.manual.filter { $0.service == service } }

    var attention: [Attention] {
        Attention.items(Dictionary(uniqueKeysWithValues: ServiceID.allCases.compactMap { service in reading(service).map { (service, $0) } }), now: now)
    }

    /// The last attempt failed, or it has been too long since the last answer.
    func isStale(_ service: ServiceID) -> Bool {
        let record = snapshot[service]
        guard let reading = record.reading else { return false }
        return record.problem != nil || now.timeIntervalSince(reading.takenAt) > service.pace.background * 3
    }

    func isConnected(_ service: ServiceID) -> Bool {
        if isDemo { return snapshot[service].reading != nil }
        return switch service.connection {
        case .key: Keychain.has(service.rawValue)
        case .web: snapshot[service].isConnected
        case .cli: service != .higgsfield || snapshot[service].isConnected
        }
    }

    /// When the newest of the four subscriptions was read.
    var updatedAt: Date? { ServiceID.menuBar.compactMap { snapshot[$0].reading?.takenAt }.max() }

    // MARK: Asking

    func refresh(_ trigger: Trigger) {
        now = Date()
        guard !isDemo, isOnline else { return }
        for service in ServiceID.allCases where !refreshing.contains(service) && isWorthAsking(service, trigger) {
            let record = snapshot[service]
            // A window that has started over since the last answer makes that answer useless.
            let isOutdated = record.reading.map { reading in reading.meters.contains { $0.isOver(at: now) && $0.resetsAt! > reading.takenAt } } ?? false
            guard record.attempts.isDue(at: now, pace: service.pace, trigger: isOutdated ? .byHand : trigger) else { continue }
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
            refuse(error as? SourceError ?? .failed("Не вдалося оновити"), from: service)
        }
    }

    func accept(_ reading: Reading, from service: ServiceID) {
        let isFirst = !snapshot[service].isConnected
        snapshot[service].reading = reading
        snapshot[service].attempts.succeeded(at: Date())
        snapshot[service].problem = nil
        snapshot[service].needsSignIn = false
        snapshot[service].isConnected = true
        if isFirst { snapshot.replaceManual(of: service, with: reading) }
        now = Date()
        Storage.save(snapshot)
    }

    private func refuse(_ error: SourceError, from service: ServiceID) {
        guard error != .notConnected else { return }
        var wait: Date?
        if case .rateLimited(let until) = error { wait = until ?? Date().addingTimeInterval(15 * 60) }
        if case .signedOut = error { snapshot[service].needsSignIn = true }
        snapshot[service].attempts.failed(at: Date(), notBefore: wait)
        snapshot[service].problem = error.message
        now = Date()
        Storage.save(snapshot)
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

    // MARK: Connecting

    func saveKey(_ key: String, for service: ServiceID) {
        guard Keychain.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: service.rawValue) else { return }
        snapshot[service].attempts = Attempts()
        snapshot[service].needsSignIn = false
        snapshot[service].problem = nil
        refresh(.byHand)
    }

    /// Forgets the key or the website's cookies together with the numbers.
    func disconnect(_ service: ServiceID) {
        if service.connection == .key { Keychain.delete(service.rawValue) }
        if service.connection == .web { WebReader.shared.forget(WebSite.of(service)) }
        snapshot[service] = ServiceRecord()
        Storage.save(snapshot)
    }

    func setManual(_ balances: [ManualBalance]) {
        snapshot.manual = balances
        Storage.save(snapshot)
    }

    // MARK: Login item

    func toggleLaunchAtLogin() {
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
