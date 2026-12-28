import Foundation
import ZapasCore

/// A service that shows its balance only on its own website.
///
/// The user signs in there in a window of this app. After that the same page is opened now and then out of sight, and
/// a script on it asks the site's own API for the balance, the way the page itself does. Passwords, cookies and
/// session keys stay between the page and the site: only the balance is handed over.
struct WebSite: Sendable {
    let service: ServiceID
    /// Where version 1.3 and older kept the sign-in of this site. See `WebSessions`.
    let ownPlace: UUID
    let page: URL
    /// Where a sign-in link from an email may lead.
    let domains: [String]
    /// Runs before the page's own scripts.
    var hook: String?
    /// The body of an async function: JSON with the balance, `{"signedOut": true}`, or null while there is nothing yet.
    let collect: String
    let parse: @Sendable (Data, Date) throws -> Reading

    func owns(_ host: String) -> Bool { domains.contains { host == $0 || host.hasSuffix(".\($0)") } }

    static func of(_ service: ServiceID) -> WebSite {
        switch service {
        case .openAI: openAI
        case .googleCloud: google
        case .miniMax: miniMax
        case .cursor: cursor
        case .claude: claude
        default: claudePlatform
        }
    }

    // MARK: Claude

    /// The usage page of the subscription: the only place that knows about the saved up resets. The limits themselves come
    /// from Claude Code. A sign-in at Claude Platform does not work here: it is refused with 403.
    private static let claude = WebSite(
        service: .claude, ownPlace: UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A05")!,
        page: URL(string: "https://claude.ai/settings/usage")!, domains: ["claude.ai", "claude.com", "anthropic.com"],
        collect: """
        if (location.origin !== 'https://claude.ai') return null;
        const get = async path => {
          const answer = await fetch(path, {headers: {accept: 'application/json'}});
          // A check for robots answers 403 too, but with a page. It passes by itself or waits for the user in the window.
          const isAnswer = (answer.headers.get('content-type') || '').includes('json');
          if (isAnswer && (answer.status === 401 || answer.status === 403)) return {denied: true};
          return answer.ok && isAnswer ? {body: await answer.json()} : {};
        };
        const list = await get('/api/organizations');
        if (list.denied) return JSON.stringify({signedOut: true});
        if (!Array.isArray(list.body)) return null;
        const accounts = [];
        let denied = false;
        const subscriptions = list.body.filter(org => (org.capabilities || []).includes('chat')).slice(0, 10);
        for (const org of subscriptions) {
          const usage = await get(`/api/organizations/${encodeURIComponent(org.uuid)}/usage?cedar_ember=1&skip_spend=1`);
          if (usage.body) accounts.push({cedar_ember: usage.body.cedar_ember || null});
          denied = denied || !!usage.denied;
        }
        if (denied && !accounts.length) return JSON.stringify({signedOut: true});
        return subscriptions.length && !accounts.length ? null : JSON.stringify({accounts});
        """,
        parse: { try ClaudeResetsParser.reading($0, at: $1) })

    // MARK: Claude Platform

    private static let claudePlatform = WebSite(
        service: .claudeAPI, ownPlace: UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A01")!,
        page: URL(string: "https://platform.claude.com/settings/billing")!, domains: ["claude.com", "claude.ai", "anthropic.com"],
        collect: """
        if (location.origin !== 'https://platform.claude.com') return null;
        const get = async path => {
          const answer = await fetch(path, {headers: {accept: 'application/json'}});
          if (answer.status === 401 || answer.status === 403) return {denied: true};
          return answer.ok ? {body: await answer.json()} : {};
        };
        const list = await get('/api/organizations');
        if (list.denied) return JSON.stringify({signedOut: true});
        if (!Array.isArray(list.body)) return null;
        const accounts = [];
        // Chat subscriptions are in the same list; only API organizations have a balance.
        for (const org of list.body.filter(org => (org.capabilities || []).includes('api')).slice(0, 10)) {
          const credits = await get(`/api/organizations/${encodeURIComponent(org.uuid)}/prepaid/credits`);
          if (credits.body) accounts.push({id: org.uuid, name: org.name, credits: credits.body});
        }
        return JSON.stringify({accounts});
        """,
        parse: { try ClaudeAPIParser.reading($0, at: $1) })

    // MARK: OpenAI

    /// The page keeps its session key in memory, so the script waits for the page's own request and repeats it for
    /// every organization of the account. The key never leaves the page.
    private static let openAI = WebSite(
        service: .openAI, ownPlace: UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A02")!,
        page: URL(string: "https://platform.openai.com/settings/organization/billing/overview")!, domains: ["openai.com"],
        hook: """
        (() => {
          if (location.hostname !== 'platform.openai.com') return;
          const original = window.fetch, seen = {key: null, organizations: null, fetch: (...rest) => original.apply(window, rest)};
          Object.defineProperty(window, '__zapas', {value: seen, enumerable: false});
          window.fetch = function (input, init) {
            const answer = original.apply(this, arguments);
            try {
              const address = typeof input === 'string' ? input : (input && (input.href || input.url)) || '';
              if (address.startsWith('https://api.openai.com/v1/dashboard/')) {
                const headers = new Headers((init && init.headers) || (input instanceof Request ? input.headers : undefined));
                if (address.includes('/onboarding/login')) {
                  answer.then(it => it.clone().json()).then(it => { seen.organizations = it?.user?.orgs?.data || null; }).catch(() => {});
                } else if (headers.get('authorization')) seen.key = headers.get('authorization');
              }
            } catch {}
            return answer;
          };
        })();
        """,
        collect: """
        if (location.hostname !== 'platform.openai.com') return JSON.stringify({signedOut: true});
        const seen = window.__zapas;
        if (!seen?.key || !seen.organizations) return location.pathname.startsWith('/login') ? JSON.stringify({signedOut: true}) : null;
        const accounts = [];
        for (const org of seen.organizations.slice(0, 10)) {
          const answer = await seen.fetch('https://api.openai.com/v1/dashboard/billing/credit_grants',
                                          {headers: {authorization: seen.key, 'OpenAI-Organization': org.id}});
          if (answer.ok) accounts.push({id: org.id, name: org.title || org.name, grants: await answer.json()});
        }
        return JSON.stringify({accounts});
        """,
        parse: { try OpenAIParser.reading($0, at: $1) })

    // MARK: Google

    private static let google = WebSite(
        service: .googleCloud, ownPlace: UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A03")!,
        page: URL(string: "https://me.developers.google.com/benefits")!, domains: ["google.com"],
        collect: """
        if (location.hostname !== 'me.developers.google.com') return JSON.stringify({signedOut: true});
        const at = window.WIZ_global_data?.SNlM0e;
        if (!at) return document.readyState === 'complete' ? JSON.stringify({signedOut: true}) : null;
        const body = new URLSearchParams({'f.req': JSON.stringify([[['Ro0AYc', '[]', null, 'generic']]]), at});
        const answer = await fetch('/_/GoogleDeveloperProfile/data/batchexecute?rpcids=Ro0AYc&source-path=%2Fbenefits&hl=en&rt=c',
                                   {method: 'POST', body, headers: {'content-type': 'application/x-www-form-urlencoded;charset=UTF-8'}});
        return answer.ok ? JSON.stringify({text: await answer.text()}) : null;
        """,
        parse: { data, now in
            let text = (try? JSONSerialization.jsonObject(with: data) as? [String: String])?["text"] ?? ""
            return try GoogleCloudParser.reading(Data(text.utf8), at: now)
        })

    // MARK: Cursor, now Grok Build

    /// The new name has not reached the addresses. The common week of limits is only on the plans that have it.
    private static let cursor = WebSite(
        service: .cursor, ownPlace: UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A06")!,
        page: URL(string: "https://cursor.com/dashboard")!, domains: ["cursor.com", "cursor.sh", "grok.com", "x.ai"],
        collect: """
        if (location.hostname === 'authenticator.cursor.sh') return JSON.stringify({signedOut: true});
        if (location.hostname !== 'cursor.com' && location.hostname !== 'www.cursor.com') return null;
        const answer = await fetch('/api/usage-summary', {headers: {accept: 'application/json'}});
        if (answer.status === 401 || answer.status === 403) return JSON.stringify({signedOut: true});
        if (!answer.ok) return null;
        const usage = await answer.json();
        let week = null;
        try {
          const more = await fetch('/api/dashboard/get-sand-usage-status', {method: 'POST', body: '{}', headers: {'content-type': 'application/json'}});
          if (more.ok) week = await more.json();
        } catch {}
        return JSON.stringify({usage, week});
        """,
        parse: { try CursorParser.reading($0, at: $1) })

    // MARK: MiniMax

    /// The session is in a cookie, and the site's own page repeats it in two headers. With `login_attempt_id`, as the
    /// MiniMax app opens it, the page starts signing in at once: while the account is remembered, that needs nobody.
    private static let miniMax = WebSite(
        service: .miniMax, ownPlace: UUID(uuidString: "6A1D0C52-3C0B-4E7E-9B52-0F6E5C1B7A04")!,
        page: URL(string: "https://design.minimax.io/login?login_attempt_id=\(UUID().uuidString.lowercased())")!, domains: ["minimax.io"],
        collect: """
        if (location.hostname !== 'design.minimax.io') return JSON.stringify({signedOut: true});
        const token = decodeURIComponent((document.cookie.match(/(?:^|; )_token=([^;]+)/) || [])[1] || '');
        if (!token) return null;
        const answer = await fetch('/api/v1/credit/wallet', {headers: {token, authorization: `Bearer ${token}`}, cache: 'no-store'});
        if (answer.status === 401 || answer.status === 403) return JSON.stringify({signedOut: true});
        return answer.ok ? await answer.text() : null;
        """,
        parse: { try MiniMaxParser.reading($0, at: $1) })
}
