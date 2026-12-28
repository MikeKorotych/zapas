import WebKit
import ZapasCore

/// Where the sign-ins of the websites are kept: one place for all of them, apart from Safari and other browsers.
/// A Google account used for one site is already there for the next, so its password is asked for once.
@MainActor
enum WebSessions {
    static let shared = UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A00")!

    /// Services signed in to in the shared place. Up to version 1.3 every site had a place of its own, and what was
    /// connected then is read from there until its next sign-in.
    private static var moved: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "sharedSignIns") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "sharedSignIns") }
    }

    private static var everything: Set<String> { WKWebsiteDataStore.allWebsiteDataTypes() }

    static func place(of site: WebSite) -> UUID { moved.contains(site.service.rawValue) ? shared : site.ownPlace }

    /// The sign-in window works in the shared place, so after it the site's own one is of no use.
    static func signedIn(to site: WebSite) {
        guard !moved.contains(site.service.rawValue) else { return }
        moved.insert(site.service.rawValue)
        WKWebsiteDataStore.remove(forIdentifier: site.ownPlace) { error in
            // The balance may be being read there this very second.
            if error != nil { WKWebsiteDataStore(forIdentifier: site.ownPlace).removeData(ofTypes: everything, modifiedSince: .distantPast) {} }
        }
    }

    /// Signs out of the site as far as this app is concerned. With the last one goes everything, the Google account included.
    static func forget(_ site: WebSite, keeping others: [WebSite]) {
        let place = place(of: site), store = WKWebsiteDataStore(forIdentifier: place)
        guard place == shared, others.contains(where: { Self.place(of: $0) == shared }) else {
            return store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
        }
        store.fetchDataRecords(ofTypes: everything) { records in
            // Claude and Claude Platform are two sign-ins of one company: the other one stays.
            let kept = others.compactMap { $0.page.host() }
            store.removeData(ofTypes: everything, for: records.filter { record in
                site.leaves(record.displayName) && !kept.contains { $0 == record.displayName || $0.hasSuffix(".\(record.displayName)") }
            }) {}
        }
    }
}

private extension WebSite {
    /// Whether the site has left this record. Signing in to Google leaves cookies on its other domains too.
    func leaves(_ domain: String) -> Bool {
        owns(domain) || service == .googleCloud && (domain.hasPrefix("google.") || domain == "youtube.com")
    }
}
