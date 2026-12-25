import Foundation

/// The languages of the interface. macOS keeps the choice per app, so the picker here and System Settings are the same switch.
public enum Language: String, CaseIterable, Identifiable, Sendable {
    case english = "en", ukrainian = "uk"

    public var id: Self { self }
    public var name: String { self == .english ? "English" : "Українська" }

    /// Tests ask for a language without touching the others that run at the same time.
    @TaskLocal static var forced: Language?
    nonisolated(unsafe) private static var shown = best(of: Locale.preferredLanguages)
    private static let key = "AppleLanguages" as CFString

    public static var current: Language { forced ?? shown }

    /// `nil` follows the Mac.
    public static var choice: Language? {
        get { saved(kCFPreferencesCurrentApplication).map(best) }
        set {
            CFPreferencesSetValue(key, newValue.map { [$0.rawValue] as CFArray }, kCFPreferencesCurrentApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
            shown = newValue ?? ofSystem
        }
    }

    public static var ofSystem: Language { best(of: saved(kCFPreferencesAnyApplication) ?? []) }

    /// Numbers, months and the clock, the clock with 12 or 24 hours as on this Mac.
    var locale: Locale {
        guard self == .english else { return Locale(identifier: "uk_UA") }
        var parts = Locale.Components(identifier: "en_US")
        parts.hourCycle = Locale.current.hourCycle
        return Locale(components: parts)
    }

    static func best(of preferred: [String]) -> Language {
        Bundle.preferredLocalizations(from: ["en", "uk"], forPreferences: preferred).first.flatMap(Language.init) ?? .english
    }

    private static func saved(_ domain: CFString) -> [String]? {
        CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
    }
}

/// Every text of the interface stands in the code in both languages, so none can be left without a translation.
public func t(_ ukrainian: String, _ english: String) -> String { Language.current == .ukrainian ? ukrainian : english }
