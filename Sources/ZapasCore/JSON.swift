import Foundation

/// Reads somebody else's JSON without trusting its shape: a missing or renamed field is nil, never a crash.
struct JSON {
    let value: Any?

    init(_ value: Any?) { self.value = value is NSNull ? nil : value }

    init(data: Data) throws {
        do { self.init(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) } catch {
            throw SourceError.unreadable(t("не JSON", "not JSON"))
        }
    }

    subscript(key: String) -> JSON { JSON((value as? [String: Any])?[key]) }

    subscript(index: Int) -> JSON {
        guard let list = value as? [Any], list.indices.contains(index) else { return JSON(nil) }
        return JSON(list[index])
    }

    var exists: Bool { value != nil }
    var array: [JSON] { (value as? [Any])?.map(JSON.init) ?? [] }
    var bool: Bool? { value as? Bool }

    var string: String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// Several services send numbers as strings.
    var number: Double? {
        if let text = value as? String { return Double(text).flatMap { $0.isFinite ? $0 : nil } }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    var isoDate: Date? {
        guard let text = string else { return nil }
        return Self.plain.date(from: text) ?? Self.fractional.date(from: text)
    }

    /// Unix time, in seconds or milliseconds.
    var unixDate: Date? {
        guard let number, number > 0 else { return nil }
        return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
    }

    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
