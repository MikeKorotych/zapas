import Foundation
import Testing
@testable import ZapasCore

@Suite(.inEnglish) struct EnglishTests {
    private let now = Date(timeIntervalSince1970: 1_798_200_000)

    @Test func texts() {
        #expect(Format.percent(0.76) == "76%")
        #expect(Format.money(1234.5, "USD") == "$1,234.50")
        #expect(Format.duration(5 * 86_400 + 22 * 3600) == "5 d 22 h" && Format.duration(4 * 3600 + 7 * 60) == "4 h 7 min")
        #expect(Format.moment(now, now: now).hasPrefix("at "))
        #expect(Format.moment(now.addingTimeInterval(3 * 86_400), now: now).contains(" at "))
        #expect(Format.age(now.addingTimeInterval(-120), now: now) == "2 min ago")
    }

    @Test func aWindowOfHoursIsShortInAnyLanguage() {
        func isShort(_ title: String) -> Bool { Meter(id: "a", title: title, remaining: 1, isHeadline: true).isShort }
        #expect([windowTitle(minutes: 300), "Gemini · 5 h", "5 год"].allSatisfy(isShort))
        #expect(![windowTitle(minutes: 10080), windowTitle(minutes: 43200), windowTitle(minutes: 4320), "Credits"].contains(where: isShort))
    }

    @Test(arguments: [("Тиждень", "Week"), ("Gemini · 5 год", "Gemini · 5 h"), ("Claude і GPT · тиждень", "Claude and GPT · week"), ("3 дн", "3 d")])
    func savedNamesChangeWithTheLanguage(_ ukrainian: String, _ english: String) {
        #expect(Labels.translated(ukrainian) == english && Labels.translated(english) == english)
        Language.$forced.withValue(.ukrainian) { #expect(Labels.translated(english) == ukrainian && Labels.translated(ukrainian) == ukrainian) }
    }

    @Test func otherNamesStay() { #expect(Labels.translated("Fable") == "Fable" && Labels.translated("Spark · 5 h") == "Spark · 5 h") }
}
