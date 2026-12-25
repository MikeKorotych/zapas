import SwiftUI
import WebKit
import ZapasCore

/// The site's own sign-in page. The window watches for the balance and closes itself when it sees it.
@MainActor
final class SignInWindow: NSObject, ObservableObject, NSWindowDelegate, WKUIDelegate {
    enum Stage { case signingIn, done }

    @Published private(set) var stage = Stage.signingIn
    @Published private(set) var host = ""
    /// Why there is still no balance, when that is known.
    @Published private(set) var problem: String?
    /// The copied text was not a link of this site.
    @Published private(set) var isWrongLink = false

    let page: SitePage
    private let store: Store
    private var window: NSWindow!
    private var popups: [NSWindow] = []
    private var watching: Task<Void, Never>?
    private var hosts: [NSKeyValueObservation] = []

    private static var open: [ServiceID: SignInWindow] = [:]

    static func open(_ site: WebSite, store: Store) {
        if let existing = open[site.service] {
            existing.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        open[site.service] = SignInWindow(site, store: store)
    }

    private init(_ site: WebSite, store: Store) {
        page = SitePage(site)
        self.store = store
        super.init()
        page.webView.uiDelegate = self
        hosts.append(page.webView.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
            Task { @MainActor in
                self?.host = view.url?.host() ?? ""
                self?.isWrongLink = false
            }
        })
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = t("Вхід: \(site.service.name)", "Sign in: \(site.service.name)")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: SignInView(model: self))
        window.initialFirstResponder = page.webView
        window.center()
        window.makeKeyAndOrderFront(nil)
        Dock.enter()
        page.load()
        watch()
    }

    private func watch() {
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                let reading: Reading
                do {
                    let answer = try await page.ask()
                    problem = nil
                    guard case .reading(let balance) = answer else { continue }
                    reading = balance
                } catch {
                    // The user is in, but the balance is not where it used to be.
                    problem = (error as? SourceError)?.message
                    continue
                }
                store.accept(reading, from: page.site.service)
                stage = .done
                try? await Task.sleep(for: .seconds(1.6))
                window.close()
                return
            }
        }
    }

    /// Mail opens a sign-in link in the default browser, where it signs in the wrong place. Copied, it works here.
    func pasteLink() {
        let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let url = URL(string: text), url.scheme == "https", let host = url.host(),
              page.site.domains.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) else {
            isWrongLink = true
            return
        }
        page.webView.load(URLRequest(url: url))
    }

    func startOver() { page.load() }

    // MARK: Windows

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        watching?.cancel()
        popups.forEach { $0.close() }
        page.close()
        Self.open[page.site.service] = nil
        Dock.leave()
    }

    /// «Continue with Google» and the like open a window of their own.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let size = NSSize(width: max(520, windowFeatures.width?.doubleValue ?? 0), height: max(640, windowFeatures.height?.doubleValue ?? 0))
        let child = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        child.uiDelegate = self
        let popup = NSWindow(contentRect: child.frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        popup.title = action.request.url?.host() ?? page.site.service.name
        popup.isReleasedWhenClosed = false
        popup.contentView = child
        // A password is typed here, so the title always says whose page it is.
        hosts.append(child.observe(\.url, options: [.new]) { [weak popup] view, _ in
            Task { @MainActor in if let host = view.url?.host() { popup?.title = host } }
        })
        popup.initialFirstResponder = child
        popup.center()
        popup.makeKeyAndOrderFront(nil)
        popups.append(popup)
        return child
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first { $0.contentView === webView }?.close()
        popups.removeAll { $0.contentView === webView }
    }
}

private struct SignInView: View {
    @ObservedObject var model: SignInWindow

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                Text(model.host).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if let problem = model.isWrongLink ? t("Скопіюйте в листі посилання на \(model.page.site.domains[0])", "Copy the link to \(model.page.site.domains[0]) from the email") : model.problem {
                    Text(problem).font(.callout).foregroundStyle(Theme.warning).lineLimit(1).help(problem)
                }
                Spacer()
                Button(t("Вставити посилання з листа", "Paste the link from the email")) { model.pasteLink() }
                    .help(t("Скопіюйте в листі посилання для входу й натисніть: воно відкриється тут, а не в браузері", "Copy the sign-in link from the email and click: it opens here and not in the browser"))
                Button(t("Спочатку", "Start over")) { model.startOver() }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            ZStack {
                WebViewHost(webView: model.page.webView)
                if model.stage == .done {
                    Label(t("Підключено", "Connected"), systemImage: "checkmark.circle.fill")
                        .font(.title2.weight(.semibold)).foregroundStyle(Theme.plenty)
                        .padding(.horizontal, 26).padding(.vertical, 18)
                        .glassEffect(.regular, in: .capsule)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: model.stage)
        }
        .frame(minWidth: 640, minHeight: 520)
    }
}

private struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
