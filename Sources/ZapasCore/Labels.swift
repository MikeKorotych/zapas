import Foundation

extension Snapshot {
    /// Names of the limits are saved together with the numbers. After a change of the language the old ones are translated
    /// right away: the next answer of a service may be an hour away.
    public func relabelled() -> Snapshot {
        var snapshot = self
        for service in ServiceID.allCases {
            guard var reading = snapshot[service].reading else { continue }
            for index in reading.meters.indices { reading.meters[index].title = Labels.translated(reading.meters[index].title) }
            for index in reading.balances.indices { reading.balances[index].title = reading.balances[index].title.map(Labels.translated) }
            snapshot[service].reading = reading
        }
        return snapshot
    }
}

enum Labels {
    private static let pairs = [
        ("Тиждень", "Week"), ("тиждень", "week"), ("Місяць", "Month"), ("День", "Day"), ("Ліміт", "Limit"), ("Кредити", "Credits"),
        ("гранти", "grants"), ("Преміум-запити", "Premium requests"), ("Чат", "Chat"), ("Доповнення", "Completions"), ("Claude і GPT", "Claude and GPT"),
    ]

    /// "Gemini · 5 год" is "Gemini · 5 h". What the services name themselves stays as it is.
    static func translated(_ title: String) -> String {
        let isUkrainian = Language.current == .ukrainian
        return title.components(separatedBy: " · ").map { part in
            if let pair = pairs.first(where: { $0.0 == part || $0.1 == part }) { return isUkrainian ? pair.0 : pair.1 }
            guard let window = part.wholeMatch(of: #/(\d+) (год|h|дн|d)/#) else { return part }
            return "\(window.1) " + (["год", "h"].contains(window.2) ? t("год", "h") : t("дн", "d"))
        }
        .joined(separator: " · ")
    }
}
