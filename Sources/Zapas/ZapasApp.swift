import SwiftUI
import ZapasCore

struct ZapasApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)

        Window("Підключення", id: "connections") {
            ConnectionsView(store: store)
                .modifier(InTheDock())
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        // `--panel [--demo] [--light] [--offline]`: how the panel is checked by screenshot
        Window("Запас", id: "panel") {
            PanelView(store: store).preferredColorScheme(CommandLine.arguments.contains("--light") ? .light : nil)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var store: Store
    @AppStorage(StatusImage.compactKey) private var isCompact = true
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let items = ServiceID.menuBar.map { service in
            StatusImage.Item(service: service, remaining: store.reading(service)?.headline(at: store.now)?.remaining, isStale: store.isStale(service))
        }
        let image = StatusImage.make(items, isCompact: isCompact)
        Image(nsImage: image)
            .accessibilityLabel(image.accessibilityDescription ?? "Запас")
            .onAppear {
                for id in ["panel", "connections"] where CommandLine.arguments.contains("--\(id)") { openWindow(id: id) }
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
