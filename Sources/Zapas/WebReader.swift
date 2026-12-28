import AppKit
import WebKit
import ZapasCore

/// One page of a site.
@MainActor
final class SitePage {
    enum Answer {
        case reading(Reading)
        case signedOut
        case nothingYet
    }

    let site: WebSite
    let webView: WKWebView

    /// `place` is where the cookies are: a new sign-in goes to the shared place, a balance is read where the service was signed in.
    init(_ site: WebSite, in place: UUID) {
        self.site = site
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: place)
        // This is Safari's engine; without the name some sites send a page for unknown browsers.
        configuration.applicationNameForUserAgent = "Version/\(Self.safariVersion) Safari/605.1.15"
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        // Out of sight a page is put to sleep after a while, and the balance never comes.
        configuration.preferences.inactiveSchedulingPolicy = .none
        if let hook = site.hook {
            configuration.userContentController.addUserScript(WKUserScript(source: hook, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
    }

    private static let safariVersion = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "26.0"

    func load() { webView.load(URLRequest(url: site.page)) }

    /// Asks the page once. A page that is still loading or moving elsewhere has nothing yet.
    func ask() async throws -> Answer {
        guard webView.url != nil, let text = try? await webView.callAsyncJavaScript(site.collect, contentWorld: .page) as? String else { return .nothingYet }
        let data = Data(text.utf8)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["signedOut"] as? Bool == true { return .signedOut }
        return .reading(try site.parse(data, Date()))
    }

    func close() {
        webView.stopLoading()
        webView.configuration.userContentController.removeAllUserScripts()
    }
}

/// Opens the pages out of sight: one at a time, and a few at once while somebody is waiting.
@MainActor
final class WebReader {
    static let shared = WebReader()

    /// Raised in the middle of the work, it lets in those who already wait.
    var limit = 1 { didSet { letIn() } }
    private var open = 0
    private var line: [CheckedContinuation<Void, Never>] = []

    func read(_ site: WebSite) async throws -> Reading {
        await withCheckedContinuation { turn in
            line.append(turn)
            letIn()
        }
        defer {
            open -= 1
            letIn()
        }
        return try await load(site)
    }

    private func letIn() {
        while open < limit, !line.isEmpty {
            open += 1
            line.removeFirst().resume()
        }
    }

    private func load(_ site: WebSite) async throws -> Reading {
        let page = SitePage(site, in: WebSessions.place(of: site))
        defer { page.close() }
        page.load()
        let deadline = Date().addingTimeInterval(60)
        // On the way to the balance a site may pass its sign-in page or answer with half of the data, so one look
        // is not enough to give up.
        var signedOut = 0, unclear = 0
        while Date() < deadline {
            try await Task.sleep(for: .seconds(1.5))
            do {
                switch try await page.ask() {
                case .reading(let reading): return reading
                case .signedOut: signedOut += 1
                case .nothingYet: break
                }
            } catch {
                unclear += 1
                if unclear >= 4 { throw error }
            }
            if signedOut >= 6 { throw SourceError.signedOut(t("Потрібно увійти знову", "Sign in again")) }
        }
        throw SourceError.failed(t("Сторінка не показала балансу", "The page showed no balance"))
    }
}

/// Asks a service in whatever way it can be asked.
enum Source {
    /// While somebody waits, a few are asked at once.
    @MainActor static func hurry(_ isAwaited: Bool) {
        ToolSource.hurry(isAwaited)
        WebReader.shared.limit = isAwaited ? 3 : 1
    }

    @MainActor static func read(_ service: ServiceID) async throws -> Reading {
        switch service.connection {
        case .cli: try await ToolSource.read(service)
        case .key: try await KeySource.read(service)
        case .web: try await WebReader.shared.read(WebSite.of(service))
        }
    }
}
