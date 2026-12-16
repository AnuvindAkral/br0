import Foundation

/// A rolling local aggregate. Never store names, raw draft text or model output here.
struct WritingHabits: Codable, Equatable {
    private struct Sample: Codable, Equatable {
        var words: Int
        var greeting: Bool
        var list: Bool
    }
    private var samples: [Sample] = []
    var count: Int { samples.count }

    mutating func observe(original: String?, saved: String) {
        guard let original else { return }
        let value = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        guard original.trimmingCharacters(in: .whitespacesAndNewlines) != value else { return }
        let words = value.split(whereSeparator: \.isWhitespace).count
        guard (5...800).contains(words), !value.contains(String(repeating: "\u{60}", count: 3)) else { return }
        let lines = value.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let greeting = lines.first { !$0.lowercased().hasPrefix("subject:") && !$0.isEmpty } ?? ""
        let startsWithGreeting = greeting.range(of: #"^(hey|hi|hello|dear|namaste)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let hasList = lines.filter { $0.hasPrefix("- ") || $0.hasPrefix("• ") }.count >= 2
        samples = Array((samples + [Sample(words: words, greeting: startsWithGreeting, list: hasList)]).suffix(8))
    }

    var guidance: String {
        guard count >= 2 else { return "" }
        let median = samples.map(\.words).sorted()[count / 2]
        var tips = [median <= 90 ? "Prefer short drafts." : "Allow room for detail in drafts."]
        if samples.filter(\.greeting).count * 3 >= 2 * count { tips.append("Open emails with a greeting.") }
        if samples.filter(\.list).count * 3 >= 2 * count { tips.append("Use bullets for multiple points.") }
        return tips.joined(separator: " ")
    }
}
