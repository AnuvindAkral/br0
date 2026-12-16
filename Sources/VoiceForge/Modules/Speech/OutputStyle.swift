import Foundation

enum OutputStyle {
    static let instructions = """
        Write for this person and this situation. Lead with the answer and use familiar,
        specific words, natural contractions and varied sentence lengths. Use short
        connected paragraphs by default. Use lists or headings when the content needs
        them, not a template for every reply. Match the requested format and the user's
        own examples. In an email, write a useful subject and natural body suited to the
        recipient, without adding background they already know or a new promise.
        Return the requested text directly. Skip canned praise, staged openings such as
        "Let's break this down", filler, sales language, forced three-part lists, routine
        bold labels and a closing sentence that repeats the point. State the point
        directly instead of inventing a "not X, but Y" contrast. Do not append an offer
        or an assistant signature. Keep a greeting or sign-off that belongs to the text.
        Use sentence case for headings and plain labels. Use commas or periods instead
        of em dashes in prose. Keep direct quotations from the source unchanged. Preserve
        code, commands, paths and URLs exactly. When rewriting, preserve every supported fact,
        name, number, date, citation, negation and uncertainty. Keep the speaker's voice,
        slang, contractions and code-switching. Do not force slang or a dialect. Before
        returning, silently check for lost meaning, invented details and repetitive
        phrasing. Make a useful, natural reply; do not describe this editing process.
        """

    private static let openers: Set<String> = [
        "sure!", "of course!", "absolutely!", "here's a revised version:",
        "here's the revised text:", "here's a cleaned-up version:",
        "here's a polished version:", "here's the rewritten version:",
    ]

    private static let closers: Set<String> = [
        "hope this helps!", "i hope this helps!", "let me know if you need anything else.",
        "let me know if you'd like any changes.", "let me know if you'd like me to make any changes.",
        "let me know if you'd like me to revise it further.",
    ]

    private static let signOffs: Set<String> = ["best,", "best regards,", "kind regards,", "sincerely,", "thanks,"]
    private static let signatures: Set<String> = ["chatgpt", "your ai assistant", "saytuck", "br0"]

    static func generated(_ text: String, preserving source: String = "") -> String {
        let normalized = cleanedTranscript(text, preserving: source).trimmingCharacters(in: .whitespacesAndNewlines)
        let original = key(source)
        func supplied(_ line: String) -> Bool { !key(line).isEmpty && original.contains(key(line)) }
        var lines = normalized.components(separatedBy: "\n")[...]
        while let line = lines.first, key(line).isEmpty || (openers.contains(key(line)) && !supplied(line)) {
            lines.removeFirst()
        }
        while let line = lines.last {
            if key(line).isEmpty || ((closers.contains(key(line)) || isAssistantAttribution(line)) && !supplied(line)) {
                lines.removeLast()
            } else if signatures.contains(key(line)), lines.count >= 2,
                      signOffs.contains(key(lines[lines.index(lines.endIndex, offsetBy: -2)])), !supplied(line) {
                lines.removeLast(2)
            } else {
                break
            }
        }
        // A short requested phrase (for example "Sure!") can be the entire answer.
        return lines.isEmpty ? normalized : lines.joined(separator: "\n")
    }

    private static let technical = try? NSRegularExpression(pattern:
        #"(?m)^```[^\n]*\n[\s\S]*?(?:^```[^\n]*(?=\n|$)|\z)|^~~~[^\n]*\n[\s\S]*?(?:^~~~[^\n]*(?=\n|$)|\z)|`[^`\n]+`|https?://[^\s<>]+|(?:~?/)[^\s<>]+|(?<![\p{L}\p{N}_.—-])[\p{L}\p{N}_][\p{L}\p{N}_.—-]*—[\p{L}\p{N}_.—-]*\.[A-Za-z][A-Za-z0-9]{0,15}(?![\p{L}\p{N}_-])"#)

    private static let quotations = try? NSRegularExpression(pattern:
        #"(?m)"([^"\n]+)"|“([^”\n]+)”|(?<![\p{L}\p{N}])'([^\n]+?)'(?![\p{L}\p{N}])|‘([^\n]+?)’(?![\p{L}\p{N}])|^[\t ]*>[\t ]?([^\n]+)"#)

    static func technicalFragments(in text: String) -> [String] {
        technical?.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        } ?? []
    }

    static func cleanedTranscript(_ text: String, preserving source: String = "") -> String {
        // Preserve technical text and exact source quotations while editing new prose.
        guard let protected = technical else { return text }
        let whole = NSRange(text.startIndex..<text.endIndex, in: text)
        var ranges = protected.matches(in: text, range: whole).map(\.range)
        if !source.isEmpty, let quotations {
            for match in quotations.matches(in: text, range: whole) {
                let contents = (1..<match.numberOfRanges).compactMap {
                    Range(match.range(at: $0), in: text).map { String(text[$0]) }
                }
                if contents.contains(where: { !$0.isEmpty && source.contains($0) }) {
                    ranges.append(match.range)
                }
            }
        }
        var merged: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, range.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
        func normalize(from start: String.Index, to end: String.Index) -> String {
            // A protected span is not a line break. Keep adjacent dashes inline.
            let hasPreviousText = start != text.startIndex && !text[text.index(before: start)].isNewline
            let hasFollowingText = end != text.endIndex && !text[end].isNewline
            var prose = hasPreviousText ? "\u{FFFC}" : ""
            prose += text[start..<end]
            if hasFollowingText { prose += "\u{FFFC}" }
            var normalized = normalizeProse(prose)
            if hasPreviousText { normalized.removeFirst() }
            if hasFollowingText { normalized.removeLast() }
            return normalized
        }
        var cursor = text.startIndex
        var result = ""
        for protectedRange in merged {
            guard let range = Range(protectedRange, in: text) else { continue }
            result += normalize(from: cursor, to: range.lowerBound)
            result += text[range]
            cursor = range.upperBound
        }
        result += normalize(from: cursor, to: text.endIndex)
        return result
    }

    private static func normalizeProse(_ text: String) -> String {
        // Keep digit-to-digit ranges and existing punctuation intact. In ordinary
        // prose an inline dash becomes a comma; line-edge dashes become hyphens.
        let ranges = text.replacingOccurrences(of: #"(?<=\d)[ \t]*—+[ \t]*(?=\d)"#, with: "–", options: .regularExpression)
        let leading = ranges.replacingOccurrences(of: #"(?m)^(\s*?)—+"#, with: "$1-", options: .regularExpression)
        let trailing = leading.replacingOccurrences(of: #"(?m)—+([ \t]*$)"#, with: "-$1", options: .regularExpression)
        let beforePunctuation = trailing.replacingOccurrences(of: #"[ \t]*—+[ \t]*(?=[,.;:!?])"#, with: "", options: .regularExpression)
        let afterPunctuation = beforePunctuation.replacingOccurrences(of: #"(?<=[,.;:!?])[ \t]*—+[ \t]*"#, with: " ", options: .regularExpression)
        let dashed = afterPunctuation.replacingOccurrences(of: #"[ \t]*—+[ \t]*"#, with: ", ", options: .regularExpression)
        return normalizeSpacing(spokenCues(dashed))
    }

    /// Spoken punctuation cues become real punctuation. Bare "comma" and
    /// "period/full stop" only convert mid-sentence or at the end, so ordinary
    /// uses ("a long period of time") survive untouched.
    private static func spokenCues(_ text: String) -> String {
        var out = text
        let ci: NSString.CompareOptions = [.regularExpression, .caseInsensitive]
        out = out.replacingOccurrences(of: #"\s*\bnew paragraph\b\s*"#, with: "\n\n", options: ci)
        out = out.replacingOccurrences(of: #"\s*\bnew line\b\s*"#, with: "\n", options: ci)
        out = out.replacingOccurrences(of: #"\bopen (?:bracket|parenthesis)\b"#, with: "(", options: ci)
        out = out.replacingOccurrences(of: #"\bclose (?:bracket|parenthesis)\b"#, with: ")", options: ci)
        out = out.replacingOccurrences(of: #"\bquestion mark\b"#, with: "?", options: ci)
        out = out.replacingOccurrences(of: #"\bexclamation mark\b"#, with: "!", options: ci)
        out = out.replacingOccurrences(of: #"(?<=\w)\s+\bcomma\b(?=\s+\w)"#, with: ",", options: ci)
        out = out.replacingOccurrences(of: #"\s+\bcomma\b\s*$"#, with: ",", options: ci)
        out = out.replacingOccurrences(of: #"(?<=\w)\s+\b(?:full stop|period)\b(?=\s+[A-Z]\w)"#, with: ".", options: [.regularExpression])
        out = out.replacingOccurrences(of: #"\s+\b(?:full stop|period)\b\s*$"#, with: ".", options: ci)
        return out
    }

    private static func normalizeSpacing(_ text: String) -> String {
        var out = text
        out = out.replacingOccurrences(of: #"([(\[])[ \t]+"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[ \t]+([)\]])"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[ \t]+([,.;:!?…])"#, with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: #"([,;:!?])(?=[\p{L}\p{N}])"#, with: "$1 ", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(?<![0-9])([.])(?=[A-Z0-9])"#, with: "$1 ", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(?<![0-9])([.])(?=[a-z])"#, with: "$1 ", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[ \t]*\n[ \t]*"#, with: "\n", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        return out
    }

    private static func key(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "’", with: "'")
    }

    private static func isAssistantAttribution(_ line: String) -> Bool {
        let value = key(line)
        guard let first = value.first, "-–—".contains(first) else { return false }
        return signatures.contains(key(String(value.dropFirst())))
    }
}
