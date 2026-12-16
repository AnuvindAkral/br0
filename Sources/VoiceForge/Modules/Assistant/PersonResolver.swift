import Foundation

enum PersonSourceKind: String, Equatable, Sendable {
    case windowHeader
    case savedMemory
    case previousRecipient
    case contacts

    var priority: Int {
        switch self {
        case .windowHeader: 0
        case .savedMemory: 1
        case .previousRecipient: 2
        case .contacts: 3
        }
    }
}

struct PersonCandidate: Equatable, Sendable {
    let name: String
    let kind: PersonSourceKind
    let detail: String
    let score: Int
}

struct PersonResolution: Equatable, Sendable {
    let candidates: [PersonCandidate]
    let proposed: PersonCandidate?
    let isAmbiguous: Bool

    /// The resolver only ever advises; a person tap still confirms the recipient.
    var requiresConfirmation: Bool { true }
    var isEmpty: Bool { candidates.isEmpty }
    var needsExplicitPick: Bool { proposed == nil }
}

enum RecipientRevalidation: Equatable, Sendable {
    case matches
    case mismatch(read: String)
    case unreadable
}

/// Deterministic local recipient hints from the chosen window header, saved
/// Person: memories, and previously confirmed recipients. No model scoring.
enum PersonResolver {
    private static let maxNameLength = 80

    static func normalise(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var result = ""
        var pendingSpace = true
        for ch in folded {
            if ch.isLetter || ch.isNumber {
                result.append(ch)
                pendingSpace = false
            } else if !pendingSpace {
                result.append(" ")
                pendingSpace = true
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    static func tokens(_ text: String) -> [String] {
        normalise(text).split(separator: " ").map(String.init)
    }

    static func resolve(
        query: String,
        windowHeader: String?,
        memories: [PersonalMemory],
        previousRecipients: [String],
        contacts: [String] = []
    ) -> PersonResolution {
        let queryTokens = Set(tokens(query))
        guard !queryTokens.isEmpty else {
            return PersonResolution(candidates: [], proposed: nil, isAmbiguous: false)
        }

        struct Raw {
            let name: String
            let kind: PersonSourceKind
            let detail: String
        }
        var raw: [Raw] = []

        if let header = windowHeader?.trimmingCharacters(in: .whitespacesAndNewlines), !header.isEmpty {
            let name = headerName(header, queryTokens: queryTokens)
            if !normalise(name).isEmpty {
                raw.append(Raw(name: name, kind: .windowHeader, detail: "Window title"))
            }
        }
        for memory in memories {
            let label = memory.sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard label.lowercased().hasPrefix("person:") else { continue }
            let name = String(label.dropFirst("person:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !normalise(name).isEmpty else { continue }
            let date = memory.updatedAt.formatted(date: .abbreviated, time: .omitted)
            raw.append(Raw(name: String(name.prefix(maxNameLength)), kind: .savedMemory,
                           detail: "Saved memory · \(label) · \(date)"))
        }
        for recipient in previousRecipients {
            let name = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !normalise(name).isEmpty else { continue }
            raw.append(Raw(name: String(name.prefix(maxNameLength)), kind: .previousRecipient,
                           detail: "Previously confirmed"))
        }
        for contact in contacts {
            let name = contact.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !normalise(name).isEmpty else { continue }
            raw.append(Raw(name: String(name.prefix(maxNameLength)), kind: .contacts, detail: "Contacts"))
        }

        struct Merged {
            var name: String
            var kind: PersonSourceKind
            var detail: String
            var score: Int
        }
        var byName: [String: Merged] = [:]
        for entry in raw {
            let key = normalise(entry.name)
            guard let score = matchScore(name: entry.name, queryTokens: queryTokens) else { continue }
            if var existing = byName[key] {
                if score > existing.score { existing.score = score }
                if entry.kind.priority < existing.kind.priority
                    || (entry.kind == existing.kind && entry.name.count > existing.name.count && existing.kind == .windowHeader) {
                    existing.name = entry.name
                    existing.kind = entry.kind
                    existing.detail = entry.detail
                }
                byName[key] = existing
            } else {
                byName[key] = Merged(name: entry.name, kind: entry.kind, detail: entry.detail, score: score)
            }
        }

        let candidates = byName.values
            .map { PersonCandidate(name: $0.name, kind: $0.kind, detail: $0.detail, score: $0.score) }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.kind.priority != rhs.kind.priority { return lhs.kind.priority < rhs.kind.priority }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        guard let top = candidates.first else {
            return PersonResolution(candidates: [], proposed: nil, isAmbiguous: false)
        }
        let topNames = Set(candidates.filter { $0.score == top.score }.map { normalise($0.name) })
        let ambiguous = topNames.count > 1
        return PersonResolution(candidates: candidates, proposed: ambiguous ? nil : top, isAmbiguous: ambiguous)
    }

    static func revalidate(confirmed: String, windowHeader: String) -> RecipientRevalidation {
        let header = firstLine(windowHeader)
        guard !header.isEmpty, !tokens(header).isEmpty else { return .unreadable }
        let confirmedTokens = tokens(confirmed)
        guard !confirmedTokens.isEmpty else { return .mismatch(read: header) }
        if normalise(header) == normalise(confirmed) { return .matches }
        if isMultiPersonHeader(header) { return .mismatch(read: header) }
        let headerTokens = Set(tokens(header))
        if confirmedTokens.allSatisfy({ headerTokens.contains($0) }) { return .matches }
        return .mismatch(read: header)
    }

    /// A group header such as "Priya, Rohan" must never match a one-person
    /// confirmation just because the first name appears. Status suffixes such
    /// as "Priya · Active now" are not extra people.
    private static func isMultiPersonHeader(_ header: String) -> Bool {
        let lowered = header.lowercased()
        let hasSeparator = lowered.contains(",") || lowered.contains("&") || lowered.contains("·")
            || lowered.contains("|") || lowered.contains(" and ")
        guard hasSeparator else { return false }
        var parts = header.components(separatedBy: CharacterSet(charactersIn: ",&·|"))
        if lowered.contains(" and ") {
            parts = parts.flatMap { $0.components(separatedBy: " and ") }
        }
        let names = parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !isStatusSegment($0) }
        return names.count > 1
    }

    private static let statusPrefixes: Set<String> = [
        "online", "offline", "active", "inactive", "typing", "last", "today", "yesterday",
        "muted", "archived", "you", "group", "contact", "audio", "video", "seen",
    ]

    private static func isStatusSegment(_ text: String) -> Bool {
        let first = normalise(text).split(separator: " ").first.map(String.init) ?? ""
        return statusPrefixes.contains(first)
    }

    static func refusalCopy(confirmed: String, read: String) -> String {
        "This window looks like \(read), but you confirmed \(confirmed) for this draft. BR0 will not insert here. Pick the right window or change the recipient."
    }

    static func unreadableCopy(confirmed: String) -> String {
        "BR0 couldn’t read this window’s header to check \(confirmed). Pick the window again."
    }

    private static func matchScore(name: String, queryTokens: Set<String>) -> Int? {
        let normalized = normalise(name)
        guard !normalized.isEmpty else { return nil }
        if normalized == queryTokens.sorted().joined(separator: " ") { return 100 }
        let nameTokens = Set(tokens(name))
        let overlap = nameTokens.intersection(queryTokens).count
        guard overlap > 0 else { return nil }
        return 40 + 10 * min(overlap, 5)
    }

    private static func headerName(_ header: String, queryTokens: Set<String>) -> String {
        let line = firstLine(header)
        let separators = CharacterSet(charactersIn: "—–|·•")
        var segments: [String] = []
        for piece in line.components(separatedBy: separators) {
            for dashPiece in piece.components(separatedBy: " - ") {
                let cleaned = dashPiece.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty { segments.append(cleaned) }
            }
        }
        let candidates = segments.isEmpty ? [line] : segments
        var best = line
        var bestOverlap = 0
        for segment in candidates {
            let overlap = Set(tokens(segment)).intersection(queryTokens).count
            if overlap > bestOverlap {
                bestOverlap = overlap
                best = segment
            }
        }
        return String(best.prefix(maxNameLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return String(line.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }
}
