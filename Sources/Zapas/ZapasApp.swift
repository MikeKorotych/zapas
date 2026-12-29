import SwiftUI
import ZapasCore

struct ZapasApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: store).id(store.language)
        } label: {
            MenuBarLabel(store: store, updater: store.updater)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store).id(store.language).modifier(InTheDock()).preferredColorScheme(Self.scheme)
        }

        // The same panel for a click on a notification: SwiftUI cannot open the one of the menu bar item, and macOS may
        // have hidden the item itself. `--panel [--demo] [--arrangement '{…}'] [--light] [--offline]` opens it too, for screenshots.
        Window(t("Запас", "Zapas"), id: "panel") {
            PanelView(store: store).id(store.language).modifier(InTheDock()).preferredColorScheme(Self.scheme)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        Window(t("Вітаємо", "Welcome"), id: "welcome") {
            WelcomeView(store: store).id(store.language).modifier(InTheDock()).preferredColorScheme(Self.scheme)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        Window(t("Історія витрат", "Spending history"), id: "history") {
            HistoryView(store: store).id(store.language).modifier(InTheDock()).preferredColorScheme(Self.scheme)
        }
        .defaultSize(width: HistoryView.width, height: 800)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
    }

    private static let scheme: ColorScheme? = CommandLine.arguments.contains("--light") ? .light : nil
}

private struct MenuBarLabel: View {
    @ObservedObject var store: Store
    @ObservedObject var updater: Updater
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let image = StatusImage.make(StatusImage.items(store), style: store.arrangement.barStyle, hasNews: updater.isOffered)
        Image(nsImage: image)
            .accessibilityLabel(image.accessibilityDescription ?? t("Запас", "Zapas"))
            .onAppear {
                store.notifier.openPanel = { forUpdate in
                    if forUpdate { updater.offer() }
                    openWindow(id: "panel")
                }
                let arguments = CommandLine.arguments
                if arguments.contains("--panel") { openWindow(id: "panel") }
                if store.isFirstLaunch || arguments.contains("--welcome") { openWindow(id: "welcome") }
                if arguments.contains("--history") { openWindow(id: "history") }
                // `--settings [panel|bar|services|general]`
                if let flag = arguments.firstIndex(of: "--settings") {
                    store.openSettings(at: arguments.dropFirst(flag + 1).first.flatMap(SettingsTab.init) ?? .panel, with: openSettings)
                }
            }
    }
}

/// While a real window is open the app is in the Dock and in ⌘Tab: signing in often means going to Mail for a code
/// and finding the way back.
struct InTheDock: ViewModifier {
    func body(content: Content) -> some View {
        content.onAppear { Dock.enter() }.onDisappear { Dock.leave() }
    }
}

@MainActor
enum Dock {
    private static var windows = 0

    static func enter() {
        windows += 1
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    static func leave() {
        windows = max(0, windows - 1)
        if windows == 0 { NSApp.setActivationPolicy(.accessory) }
    }
}
