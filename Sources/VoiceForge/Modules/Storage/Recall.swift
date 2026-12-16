import Foundation

/// Read-only, on-demand lookup. Never indexes audio, general clipboard, folders
/// outside br0, or generated summaries as if they were a speaker's words.
struct Recall: Sendable {
    struct Match: Identifiable, Equatable, Sendable {
        let id: String
        let label: String
        let passage: String
        let date: Date?
        var citation: String {
            guard let date else { return label }
            return "\(label) · \(date.formatted(date: .abbreviated, time: .shortened))"
        }
    }

    struct Results: Sendable {
        var matches: [Match] = []
        var incomplete = false
    }

    let root: URL
    static let inputLimit = 240
    static let historyLimit = 250
    static let fileLimit = 2 * 1024 * 1024
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    static func terms(_ query: String) -> [String] {
        let words = query.prefix(inputLimit).split(whereSeparator: \.isWhitespace).map(String.init)
        return Array(words.prefix(12))
    }

    static func excerpt(_ text: String, terms: [String]) -> String? {
        guard let first = terms.max(by: { $0.count < $1.count }) else { return nil }
        var cursor = text.startIndex
        while cursor < text.endIndex,
              let next = text.range(of: first, options: options, range: cursor..<text.endIndex) {
            let lo = text.index(next.lowerBound, offsetBy: -480, limitedBy: text.startIndex) ?? text.startIndex
            let hi = text.index(lo, offsetBy: 960, limitedBy: text.endIndex) ?? text.endIndex
            let window = String(text[lo..<hi])
            if terms.allSatisfy({ window.range(of: $0, options: options) != nil }) {
                return (lo == text.startIndex ? "" : "…") + window + (hi == text.endIndex ? "" : "…")
            }
            if Task.isCancelled || hi == text.endIndex || next.upperBound <= cursor { break }
            cursor = text.index(next.lowerBound, offsetBy: 240, limitedBy: text.endIndex) ?? text.endIndex
        }
        return nil
    }

    static func original(filename: String, text: String) -> (label: String, text: String)? {
        guard filename.hasSuffix(".md"), let dash = filename.firstIndex(of: "-"),
              UUID(uuidString: String(filename[filename.index(after: dash)...].dropLast(3))) != nil else { return nil }
        switch filename[..<dash] {
        case "meeting":
            guard let divider = text.range(of: "\n## Source transcript\n\n", options: .backwards) else { return nil }
            return ("Meeting transcript", String(text[divider.upperBound...]))
        case "transcript":
            guard text.hasPrefix("# Transcript\n\n"),
                  let divider = text.range(of: "\n## Output (", options: .backwards) else { return nil }
            return ("Dictation", String(text[..<divider.lowerBound].dropFirst("# Transcript\n\n".count)))
        case "note":
            guard text.hasPrefix("# My notes\n\n") else { return nil }
            return ("Personal note", String(text.dropFirst("# My notes\n\n".count)))
        default: return nil
        }
    }

    func search(_ query: String, memories: [PersonalMemory]) throws -> Results {
        let terms = Self.terms(query)
        var result = Results()
        guard !terms.isEmpty else { return result }
        for memory in memories {
            let text = memory.sourceLabel + "\n" + memory.text
            if terms.allSatisfy({ text.range(of: $0, options: Self.options) != nil }) {
                result.matches.append(.init(id: memory.id.uuidString, label: memory.sourceLabel,
                                            passage: memory.text, date: memory.updatedAt))
                if result.matches.count == 8 { break }
            }
        }
        try Task.checkCancellation()
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return result }
        let rootInfo = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rootInfo.isDirectory == true, rootInfo.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
        let entries = LocalStore(root: root).entries()
        if entries.count > Self.historyLimit { result.incomplete = true }
        var budget = 24 * 1024 * 1024
        var count = 0
        for url in entries.prefix(Self.historyLimit) {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            guard ["meeting-", "transcript-", "note-"].contains(where: name.hasPrefix) else { continue }
            do {
                let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true,
                      let size = info.fileSize, size <= Self.fileLimit, size <= budget else {
                    result.incomplete = true
                    continue
                }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                guard let data = try file.read(upToCount: size + 1), data.count == size,
                      let text = String(data: data, encoding: .utf8) else {
                    result.incomplete = true
                    continue
                }
                budget -= size
                guard let source = Self.original(filename: name, text: text),
                      let passage = Self.excerpt(source.text, terms: terms) else { continue }
                result.matches.append(.init(id: name, label: source.label, passage: passage, date: info.creationDate))
                count += 1
                if count == 12 { break }
            } catch { result.incomplete = true }
        }
        try Task.checkCancellation()
        do {
            let library = KnowledgeLibrary(root: root.appendingPathComponent("Library", isDirectory: true))
            for hit in try library.search(query, limit: 6, excerptLimit: 960) {
                guard terms.allSatisfy({ hit.excerpt.range(of: $0, options: Self.options) != nil }) else { continue }
                result.matches.append(.init(id: "library-" + hit.id, label: "Saved source · " + hit.title,
                                            passage: hit.excerpt, date: nil))
            }
        } catch { result.incomplete = true }
        return result
    }
}
