import Foundation

enum SpeechVocabulary {
    static let limit = 100
    static let suggested = ["lowkey", "highkey", "no cap", "fr", "rizz", "slay", "brain rot", "touch grass"]

    static func phrases(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let phrase = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !phrase.isEmpty, phrase.count <= 64,
                  seen.insert(phrase.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))).inserted
            else { return nil }
            return phrase
        }.prefix(limit).map { $0 }
    }

    static func losesPreferredPhrase(in source: String, rewritten: String, phrases: [String]) -> Bool {
        phrases.contains { phrase in
            occurrences(of: phrase, in: rewritten) < occurrences(of: phrase, in: source)
        }
    }

    private static func occurrences(of phrase: String, in text: String) -> Int {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        guard let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])\(escaped)(?![\\p{L}\\p{N}])",
                                                   options: .caseInsensitive) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    /// Handy-style deterministic post-correction (MIT, CJ Pais): a token
    /// sequence that fuzzy-matches a listed phrase (same Soundex, small
    /// Levenshtein distance) is replaced by the listed phrase. Non-Latin
    /// words only ever match exactly.
    static func fuzzyCorrected(_ text: String, phrases: [String]) -> String {
        guard !phrases.isEmpty, !text.isEmpty else { return text }
        guard let wordRegex = try? NSRegularExpression(pattern: #"\p{L}[\p{L}\p{N}'’-]*"#) else { return text }
        let full = NSRange(text.startIndex..<text.endIndex, in: text)
        let tokens: [(range: NSRange, word: String)] = wordRegex.matches(in: text, range: full).compactMap { match in
            Range(match.range, in: text).map { (range: match.range, word: String(text[$0])) }
        }
        guard !tokens.isEmpty else { return text }
        let ordered = phrases
            .map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
            .filter { !$0.isEmpty }
            .sorted { ($0.count, $0.joined().count) > ($1.count, $1.joined().count) }
        var replacements: [(range: NSRange, text: String)] = []
        var used = Set<Int>()
        for phraseWords in ordered {
            let width = phraseWords.count
            guard width <= tokens.count else { continue }
            for start in 0...(tokens.count - width) where !((start..<(start + width)).contains { used.contains($0) }) {
                var matched = true
                var anyFuzzy = false
                for offset in 0..<width {
                    let token = tokens[start + offset].word
                    let wanted = phraseWords[offset]
                    if token.caseInsensitiveCompare(wanted) == .orderedSame {
                        if token != wanted { anyFuzzy = true }
                        continue
                    }
                    if fuzzyMatch(token: token, wanted: wanted) { anyFuzzy = true } else { matched = false; break }
                }
                guard matched, anyFuzzy else { continue }
                var replacement = phraseWords.joined(separator: " ")
                if let first = tokens[start].word.first, first.isUppercase, let head = replacement.first {
                    replacement = String(head).uppercased() + replacement.dropFirst()
                }
                replacements.append((NSUnionRange(tokens[start].range, tokens[start + width - 1].range), replacement))
                (start..<(start + width)).forEach { used.insert($0) }
            }
        }
        guard !replacements.isEmpty else { return text }
        var result = text
        for replacement in replacements.sorted(by: { $0.range.location > $1.range.location }) {
            if let range = Range(replacement.range, in: result) {
                result.replaceSubrange(range, with: replacement.text)
            }
        }
        return result
    }

    private static func fuzzyMatch(token: String, wanted: String) -> Bool {
        guard token.count >= 4, wanted.count >= 4,
              token.allSatisfy({ $0.isASCII }), wanted.allSatisfy({ $0.isASCII }) else { return false }
        let allowed = min(token.count, wanted.count) >= 7 ? 2 : 1
        return soundex(token) == soundex(wanted)
            && levenshtein(token.lowercased(), wanted.lowercased()) <= allowed
    }

    static func soundex(_ word: String) -> String {
        let letters = word.uppercased().filter { $0.isLetter && $0.isASCII }
        guard let first = letters.first else { return "" }
        func code(_ ch: Character) -> Int {
            switch ch {
            case "B", "F", "P", "V": return 1
            case "C", "G", "J", "K", "Q", "S", "X", "Z": return 2
            case "D", "T": return 3
            case "L": return 4
            case "M", "N": return 5
            case "R": return 6
            default: return 0
            }
        }
        var previous = code(first)
        var digits = ""
        for ch in letters.dropFirst() {
            let c = code(ch)
            if c > 0, c != previous { digits += String(c) }
            if ch != "H", ch != "W" { previous = c }
        }
        return String(first) + String((digits + "000").prefix(3))
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let xs = Array(a), ys = Array(b)
        if xs.isEmpty { return ys.count }
        if ys.isEmpty { return xs.count }
        var previous = Array(0...ys.count)
        for (i, x) in xs.enumerated() {
            var current = [i + 1]
            for (j, y) in ys.enumerated() {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (x == y ? 0 : 1)))
            }
            previous = current
        }
        return previous[ys.count]
    }

    /// Mid-sentence English fillers. Latin-dominant text only, so Indic
    /// script dictation is never touched.
    static func removingFillers(_ text: String) -> String {
        let letters = text.filter { $0.isLetter }
        guard !letters.isEmpty else { return text }
        let latin = letters.filter { $0.isASCII }.count
        guard latin * 5 >= letters.count * 4 else { return text }
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\b(um+|uh+|ermm?|mm+),?\s+"#) else { return text }
        var result = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text), withTemplate: "")
        result = result.replacingOccurrences(of: " ,", with: ",")
        result = result.replacingOccurrences(of: " .", with: ".")
        while result.contains("  ") { result = result.replacingOccurrences(of: "  ", with: " ") }
        return result
    }

    static func isVocabularyEcho(_ text: String, phrases: [String]) -> Bool {
        guard !phrases.isEmpty else { return false }
        func keys(_ s: String) -> [String] {
            s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        return keys(text) == phrases.flatMap { keys($0) }
    }
}
