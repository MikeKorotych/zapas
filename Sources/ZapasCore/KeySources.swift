import Foundation

/// Services with an official API for the balance: one request with the key from the Keychain.
public enum KeySource {
    public static func read(_ service: ServiceID, now: @escaping () -> Date = Date.init) async throws -> Reading {
        guard let key = Keychain.read(service.rawValue) else { throw SourceError.notConnected }
        switch service {
        case .openRouter:
            return try OpenRouterParser.reading(try await get("https://openrouter.ai/api/v1/credits", ["Authorization": "Bearer \(key)"]), at: now())
        case .elevenLabs:
            return try ElevenLabsParser.reading(try await get("https://api.elevenlabs.io/v1/user/subscription", ["xi-api-key": key]), at: now())
        default:
            throw SourceError.notConnected
        }
    }

    /// No cookies, no cache, nothing left on disk.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private static func get(_ address: String, _ headers: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: address)!)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await session.data(for: request) } catch let error as URLError {
            throw SourceError.failed(text(for: error))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: return data
        // There is nothing in these requests but the key, so 400 is about the key too: ElevenLabs says it to a damaged one.
        case 400, 401: throw SourceError.signedOut(t("Ключ не прийнято", "The key was not accepted"))
        case 403: throw SourceError.signedOut(t("Ключу бракує прав", "The key lacks permissions"))
        case 429:
            let pause = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw SourceError.rateLimited(until: pause.map { Date().addingTimeInterval(min($0, 86_400)) })
        default: throw SourceError.failed(t("Сервіс відповів помилкою \(status)", "The service answered with error \(status)"))
        }
    }

    public static func text(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost, .dnsLookupFailed: t("Немає інтернету", "No internet")
        case .timedOut: t("Сервіс не відповів вчасно", "The service did not answer in time")
        default: t("Не вдалося зв'язатися із сервісом", "Could not reach the service")
        }
    }
}
