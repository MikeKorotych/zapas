import Foundation

/// New models come out more often than new versions of the app.
public enum PriceSource {
    private static let file = Storage.folder.appending(path: "prices.txt")

    /// What goes with the app, and over it what was asked for later. The app may be the newer of the two.
    public static func load() -> Prices {
        guard let text = try? String(contentsOf: file, encoding: .utf8), let day = text.split(separator: "\n").first, day > Prices.bundledOn else { return .bundled }
        return Prices.bundled.updated(with: Prices(table: text))
    }

    /// Asks models.dev, a public list, for all the prices. Nothing is told about which model it is for.
    public static func ask(at now: Date = Date()) async -> Prices? {
        var request = URLRequest(url: Prices.source, timeoutInterval: 60)
        request.setValue("Zapas", forHTTPHeaderField: "User-Agent")
        guard let (data, answer) = try? await URLSession(configuration: .ephemeral).data(for: request), (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 100 << 20, let table = Prices.table(from: data) else { return nil }
        try? "\(now.formatted(.iso8601.year().month().day()))\n\(table)".write(to: file, atomically: true, encoding: .utf8)
        return Prices.bundled.updated(with: Prices(table: table))
    }
}
