import Foundation

/// The prices of a model's API, in dollars for a million tokens.
public struct Price: Equatable, Sendable {
    public struct Rates: Equatable, Sendable {
        public var input, output: Double
        /// Nil when the service has no such price: then it is ordinary input.
        public var read, write: Double?

        public init(input: Double, output: Double, read: Double? = nil, write: Double? = nil) {
            self.input = input
            self.output = output
            self.read = read
            self.write = write
        }
    }

    public var usual: Rates
    /// The prices for prompts longer than so many tokens, the shortest first. They are for the whole of such a request.
    public var long: [(over: Int, rates: Rates)] = []

    public static func == (one: Price, other: Price) -> Bool {
        one.usual == other.usual && one.long.map(\.over) == other.long.map(\.over) && one.long.map(\.rates) == other.long.map(\.rates)
    }

    public func rates(for tokens: Tokens) -> Rates { long.last { tokens.prompt > $0.over }?.rates ?? usual }

    public func cost(of tokens: Tokens, isFast: Bool = false) -> Double {
        let rates = rates(for: tokens)
        var sum = Double(tokens.input) * rates.input + Double(tokens.output) * rates.output
        sum += Double(tokens.read) * (rates.read ?? rates.input)
        sum += Double(tokens.write) * (rates.write ?? rates.input)
        // Only Claude has a cache for an hour, and it costs twice the input.
        sum += Double(tokens.writeLong) * rates.input * 2
        return sum / 1_000_000 * (isFast ? 2 : 1)
    }

    /// What reading from the cache has saved.
    func saved(on tokens: Tokens, isFast: Bool) -> Double {
        let rates = rates(for: tokens)
        return Double(tokens.read) * max(0, rates.input - (rates.read ?? rates.input)) / 1_000_000 * (isFast ? 2 : 1)
    }
}

/// What the models cost. Goes with the app; the list is asked for again only when a model is not in it.
public struct Prices: Equatable, Sendable {
    private var known: [String: Price]

    public static let bundled = Prices(table: table)

    static let source = URL(string: "https://models.dev/api.json")!
    /// The makers whose models the four tools run. Keep in step with Tools/make-prices.sh.
    static let makers = ["anthropic", "openai", "google", "xai", "moonshotai", "zai", "deepseek", "minimax", "alibaba"]

    /// The lines of `table`.
    public init(table: String) {
        known = [:]
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: ">").map { $0.split(separator: " ") }
            guard let first = parts.first, first.count == 5, let usual = Self.rates(first.dropFirst()) else { continue }
            let long = parts.dropFirst().compactMap { part in Int(part.first ?? "").flatMap { over in Self.rates(part.dropFirst()).map { (over, $0) } } }
            let name = String(first[0]), plain = Self.plain(name), price = Price(usual: usual, long: long)
            known[name] = price
            // One that is only in the list with its date.
            if known[plain] == nil { known[plain] = price }
        }
    }

    private static func rates(_ words: ArraySlice<Substring>) -> Price.Rates? {
        let numbers = words.map { Double($0) }
        guard numbers.count == 4, let input = numbers[0], let output = numbers[1] else { return nil }
        return Price.Rates(input: input, output: output, read: numbers[2], write: numbers[3])
    }

    /// The same lines from the answer of models.dev. Nil when it is not what it used to be.
    static func table(from catalogue: Data) -> String? {
        guard let catalogue = try? JSON(data: catalogue) else { return nil }
        var lines: [String] = [], seen: Set<String> = []
        for maker in makers {
            for (name, model) in (catalogue[maker]["models"].value as? [String: Any]) ?? [:] {
                let cost = JSON(model)["cost"]
                guard let input = cost["input"].number, input > 0, cost["output"].number != nil, !name.contains(" "), seen.insert(name).inserted else { continue }
                func four(_ prices: JSON) -> String { ["input", "output", "cache_read", "cache_write"].map { prices[$0].number.map { "\($0)" } ?? "-" }.joined(separator: " ") }
                let tiers = cost["tiers"].array.filter { $0["tier"]["type"].string == "context" }.compactMap { tier in tier["tier"]["size"].number.map { (Int($0), four(tier)) } }
                lines.append(([name, four(cost)] + tiers.sorted { $0.0 < $1.0 }.map { "> \($0.0) \($0.1)" }).joined(separator: " "))
            }
        }
        return lines.count > 20 ? lines.joined(separator: "\n") : nil
    }

    /// The other prices win where both know a model.
    func updated(with other: Prices) -> Prices {
        var prices = self
        prices.known.merge(other.known) { $1 }
        return prices
    }

    public subscript(model: String) -> Price? {
        // An older version can have a price of its own.
        if let price = known[model.lowercased()] { return price }
        let plain = Self.renamed[Self.plain(model)] ?? Self.plain(model)
        if let price = known[plain] { return price }
        // Antigravity names the same model apart for every depth of thinking.
        guard let base = plain.firstMatch(of: Endings.variant)?.1 else { return known[plain + "-preview"] }
        return known[String(base)] ?? known["\(base)-preview"]
    }

    /// Google's list has the model under this name.
    private static let renamed = ["gemini-4-helium": "gemini-helium"]

    /// Antigravity names a model apart for every depth of thinking, and in a list that is one model.
    static func family(_ model: String) -> String { plain(model).replacing(Endings.depth, with: "") }

    /// "us.anthropic.claude-opus-4-5-20251101-v1:0" and "claude-opus-4-5[1m]" are "claude-opus-4-5", "gpt-4.1-2025-04-14" is "gpt-4.1".
    static func plain(_ model: String) -> String {
        var name = Substring(model.lowercased())
        if let slash = name.lastIndex(of: "/") { name = name[name.index(after: slash)...] }
        if let maker = name.firstRange(of: "anthropic.") { name = name[maker.upperBound...] }
        if let end = name.firstIndex(where: { "[@:".contains($0) }) { name = name[..<end] }
        name = name.replacing(Endings.version, with: "")
        return String(name.replacing(Endings.date, with: ""))
    }

    /// Kept, because a pattern that stands inside a function is taken apart again on every call.
    private enum Endings {
        static let version = #/-v\d+$/#
        static let date = #/-20\d\d-?\d\d-?\d\d$/#
        static let depth = #/(-(tiered|thinking|minimal|low|medium|high|xhigh))+$/#
        static let variant = #/^(.+?)(-(tiered|thinking|minimal|low|medium|high|xhigh|max|build|preview|latest))+$/#
    }
}
