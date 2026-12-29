import AppKit
import Sparkle
import UserNotifications
import ZapasCore

/// New versions. Sparkle finds, checks and installs them; what it would show in its own windows is told on the panel.
///
/// A look for a new version has no interface. Only the button starts an update, and then it goes to the end by itself:
/// download, check of the signature, a new start.
@MainActor
final class Updater: NSObject, ObservableObject {
    enum Stage: Equatable {
        case waiting, downloading(Double?), installing, failed(String)
    }

    /// The version that can be installed.
    @Published private(set) var release: Release?
    @Published private(set) var stage = Stage.waiting
    @Published private(set) var isLooking = false
    /// What the last look by hand has found out.
    @Published private(set) var answer: String?
    @Published private var laterUntil = UserDefaults.standard.object(forKey: laterKey) as? Date ?? .distantPast

    @Published var looksByItself = UserDefaults.standard.object(forKey: looksKey) as? Bool ?? true {
        didSet {
            Self.save(looksByItself, Self.looksKey)
            lookIfDue()
        }
    }
    @Published var installsByItself = UserDefaults.standard.bool(forKey: installsKey) {
        didSet { Self.save(installsByItself, Self.installsKey) }
    }

    private static let looksKey = "looksForUpdates", installsKey = "installsUpdates", laterKey = "updateLaterUntil", countedKey = "updateCountedAt", toldKey = "updateTold"
    private let notifier: Notifier
    private var sparkle: SPUUpdater?
    private var clock: Timer?
    private var lookedAt = Date.distantPast
    private var isCounting = false
    private var expected: UInt64 = 0, received: UInt64 = 0

    init(notifier: Notifier) {
        self.notifier = notifier
        super.init()
        let arguments = CommandLine.arguments
        if arguments.contains("--demo") {
            show(arguments.firstIndex(of: "--update").flatMap { arguments.dropFirst($0 + 1).first })
            return
        }
        // Started from the build folder without its bundle, there is nothing to replace.
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let sparkle = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        do { try sparkle.start() } catch {
            NSLog("Updates are off: %@", error.localizedDescription)
            return
        }
        self.sparkle = sparkle
        let clock = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.lookIfDue() } }
        clock.tolerance = 30
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
        Task {
            try? await Task.sleep(for: .seconds(5))
            lookIfDue()
        }
    }

    /// The card on the panel and the dot in the menu bar.
    var isOffered: Bool { release != nil && (stage != .waiting || laterUntil < Date()) }

    /// Already on its way.
    var isBusy: Bool {
        switch stage {
        case .waiting, .failed: false
        case .downloading, .installing: true
        }
    }

    // MARK: Looking

    /// The clock counts no sleep, so the time since the last look is what decides.
    func lookIfDue(after pause: TimeInterval = ReleaseFeed.pace) {
        guard looksByItself, Date().timeIntervalSince(lookedAt) >= pause else { return }
        look()
    }

    func look(byHand: Bool = false) {
        guard let sparkle, !sparkle.sessionInProgress, !isBusy else { return }
        answer = nil
        isLooking = byHand
        lookedAt = Date()
        if byHand { postpone(until: .distantPast) }
        sparkle.checkForUpdateInformation()
    }

    func later() { postpone(until: Date().addingTimeInterval(24 * 60 * 60)) }

    /// Whoever clicks on the message about it wants to see it now.
    func offer() { postpone(until: .distantPast) }

    private func postpone(until date: Date) {
        laterUntil = date
        Self.save(date, Self.laterKey)
    }

    /// What is switched for a screenshot must not stay in the real settings.
    private static func save(_ value: Any, _ key: String) {
        if !CommandLine.arguments.contains("--demo") { UserDefaults.standard.set(value, forKey: key) }
    }

    // MARK: Installing

    func install() {
        guard let sparkle, release != nil, !isBusy else { return }
        stage = .downloading(nil)
        Task {
            // A look may be going on, and the update can only start after it.
            for _ in 0..<180 where !sparkle.canCheckForUpdates { try? await Task.sleep(for: .milliseconds(500)) }
            if sparkle.canCheckForUpdates { sparkle.checkForUpdates() } else { stage = .failed(t("Не вдалося почати оновлення.", "The update could not start.")) }
        }
    }

    private func found(_ item: SUAppcastItem) {
        let release = Release(version: item.displayVersionString, notes: item.itemDescription)
        self.release = release
        // An update that did not work is offered again at the next look.
        if case .failed = stage { stage = .waiting }
        guard stage == .waiting else { return }
        // “Later” holds for the updates without asking too.
        if installsByItself, laterUntil < Date(), !NSApp.isActive {
            install()
        } else if UserDefaults.standard.string(forKey: Self.toldKey) != release.version {
            UserDefaults.standard.set(release.version, forKey: Self.toldKey)
            Task { await notifier.deliver(release) }
        }
    }

    /// `--demo --update waiting|downloading|installing|failed`: how the card is checked by screenshot.
    private func show(_ stage: String?) {
        guard let stage else { return }
        laterUntil = .distantPast
        release = Release(version: "1.6", notes: """
        - Two accounts of one service, side by side.
        - The panel opens twice as fast.
        - MiniMax Design no longer asks to sign in every day.
        \n---\n
        - Два акаунти одного сервісу поруч.
        - Панель відкривається вдвічі швидше.
        - MiniMax Design більше не просить входити щодня.
        """)
        self.stage = switch stage {
        case "downloading": .downloading(0.42)
        case "installing": .installing
        case "failed": .failed(t("Немає інтернету.", "No internet."))
        default: .waiting
        }
    }
}

extension Updater: SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? {
        // `--feed http://127.0.0.1…` tries an update out before it is published. The feed has to be signed all the same.
        if let flag = CommandLine.arguments.firstIndex(of: "--feed"), let feed = CommandLine.arguments.dropFirst(flag + 1).first { return feed }
        let url = ReleaseFeed.url(lastCounted: UserDefaults.standard.object(forKey: Self.countedKey) as? Date, now: Date())
        isCounting = url == ReleaseFeed.ofRelease
        return url.absoluteString
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        if isCounting { UserDefaults.standard.set(Date(), forKey: Self.countedKey) }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { found(item) }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        if stage == .waiting { release = nil }
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        do { try Relaunch.watch(app: Bundle.main.bundlePath, build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") } catch {
            NSLog("Nobody looks after the new start: %@", error.localizedDescription)
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        guard isLooking else { return }
        isLooking = false
        guard release == nil else { return }
        let isNewest = error == nil || (error as? NSError)?.code == Int(SUError.noUpdateError.rawValue)
        answer = isNewest ? t("У вас найновіша версія.", "You have the newest version.") : t("Не вдалося перевірити.", "Could not check.")
    }
}

extension Updater: SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest) async -> SUUpdatePermissionResponse { SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false) }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState) async -> SPUUserUpdateChoice { stage == .waiting ? .dismiss : .install }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error) async {
        release = nil
        stage = .waiting
    }

    func showUpdaterError(_ error: any Error) async { stage = .failed(error.localizedDescription) }

    func showDownloadInitiated(cancellation: @escaping () -> Void) { (expected, received) = (0, 0) }
    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) { expected = length }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        if expected > 0 { stage = .downloading(min(1, Double(received) / Double(expected))) }
    }

    func showDownloadDidStartExtractingUpdate() { stage = .installing }
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showReadyToInstallAndRelaunch() async -> SPUUserUpdateChoice { .install }
    func showInstallingUpdate(withApplicationTerminated isTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) { stage = .installing }
    func showUpdateInstalledAndRelaunched(_ isRelaunched: Bool) async {}
    func showUpdateInFocus() {}

    func dismissUpdateInstallation() {
        if case .failed = stage { return }
        stage = .waiting
    }
}
