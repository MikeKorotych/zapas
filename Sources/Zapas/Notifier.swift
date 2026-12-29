import AppKit
import UserNotifications
import ZapasCore

/// Messages of macOS. The permission is asked only when the user switches the first of them on.
@MainActor
final class Notifier: NSObject, ObservableObject {
    @Published private(set) var permission = UNAuthorizationStatus.notDetermined

    /// What a click on a message does, and whether it was the one about a new version. A click may also start the app, and then it
    /// waits until there is something to do.
    var openPanel: ((_ forUpdate: Bool) -> Void)? {
        didSet {
            if let clicked { openPanel?(clicked) }
            clicked = nil
        }
    }
    private var clicked: Bool?

    /// Started from the build folder without its bundle, the app has no notifications, and asking for them crashes it.
    private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    override init() {
        super.init()
        center?.delegate = self
        // The user may have come back from System Settings.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
    }

    func check() async {
        guard let center else { return }
        permission = await center.notificationSettings().authorizationStatus
    }

    func ask() async {
        _ = try? await center?.requestAuthorization(options: [.alert, .sound])
        await check()
    }

    func deliver(_ notice: Notice) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.text
        content.sound = .default
        content.threadIdentifier = notice.service.rawValue
        center?.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// A new version is told about once. It is the one message that comes without a choice in the settings, so the permission may not have been asked yet.
    func deliver(_ release: Release) async {
        if permission == .notDetermined { await ask() }
        let content = UNMutableNotificationContent()
        content.title = t("Вийшов «Запас» \(release.version)", "Zapas \(release.version) is out")
        content.body = release.news.first ?? t("Натисніть, щоб оновити.", "Click to update.")
        content.sound = .default
        try? await center?.add(UNNotificationRequest(identifier: Self.update, content: content, trigger: nil))
    }

    fileprivate static let update = "update"

    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")!)
    }
}

extension Notifier: @preconcurrency UNUserNotificationCenterDelegate {
    /// Without this nothing is shown while the settings are open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let forUpdate = response.notification.request.identifier == Self.update
        if let openPanel { openPanel(forUpdate) } else { clicked = forUpdate }
    }
}
