import Foundation
import CryptoKit

struct WikiMatch: Identifiable, Sendable {
    let title: String
    let excerpt: String
    let relativePath: String
    let sourceURL: URL
    let pageURL: URL
    let originURL: URL?

    var id: String { pageURL.lastPathComponent }
}

struct KnowledgeWiki {
    let root: URL

    private static let lock = NSLock()
    private static let fileSizeLimit = 2 * 1024 * 1024
    private static let searchOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    private static let commonWords: Set<String> = [
        "about", "and", "are", "can", "did", "does", "for", "from", "how", "into", "the", "this",
        "was", "were", "what", "when", "where", "which", "who", "will", "with", "would", "you",
    ]

    private let files = FileManager.default
    private var rawDirectory: URL { root.appendingPathComponent("raw", isDirectory: true) }
    private var wikiDirectory: URL { root.appendingPathComponent("wiki", isDirectory: true) }
    private var indexURL: URL { root.appendingPathComponent("index.md") }
    private var logURL: URL { root.appendingPathComponent("log.md") }

    init(root: URL) {
        self.root = root
    }

    func save(title: String, sourceLabel: String, sourceText: String, question: String, answer: String,
              originURL: URL? = nil) throws -> URL {
        try Self.lock.withLock {
            guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw WikiError.emptyNote
            }

            let originURL = try Self.checkedOrigin(originURL)
            let page = Page(
                filename: Self.digest(["saytuck-note-v1", sourceLabel, sourceText, question, answer, originURL?.absoluteString ?? ""]) + ".md",
                sourceFilename: Self.digest(["saytuck-source-v1", sourceText]) + ".md",
                title: Self.singleLine(title, defaultValue: "Saved Ask session"),
                savedAt: Date().ISO8601Format(), originURL: originURL
            )
            let sourceURL = rawDirectory.appendingPathComponent(page.sourceFilename)
            let pageURL = wikiDirectory.appendingPathComponent(page.filename)
            let sourceLabel = Self.singleLine(sourceLabel, defaultValue: "Transcript")
            let source = try checkedData(sourceText, for: sourceURL)
            let note = try checkedData("""
                # \(page.title)

                \(page.sourceLink)

                Source: \(sourceLabel)
                Saved: \(page.savedAt)
                \(originURL.map { "Original URL: \($0.absoluteString)\n" } ?? "")

                ## Question

                \(question)

                ## Answer

                \(answer)

                """, for: pageURL)

            try ensureDirectory(root)
            try ensureDirectory(rawDirectory)
            try ensureDirectory(wikiDirectory)

            if try itemType(at: pageURL) != nil {
                let existing = try readPage(pageURL).page
                guard existing.sourceFilename == page.sourceFilename,
                      try snapshot(at: sourceURL) == source else { throw WikiError.invalidNote(page.filename) }
                return pageURL
            }

            let existingSource = try snapshot(at: sourceURL)
            guard existingSource == nil || existingSource == source else { throw WikiError.invalidNote(page.sourceFilename) }

            let oldIndex = try snapshot(at: indexURL)
            let oldLog = try snapshot(at: logURL)
            let existingPages = try storedPages().compactMap { try? readPage($0).page }
            let projections = try makeProjections(from: existingPages + [page])

            // Each write is atomic. Keep the previous projections so a failed save can be retried.
            var committed: [(URL, Data?)] = []
            do {
                let sourceWrite: [(URL, Data, Data?)] = existingSource == nil ? [(sourceURL, source, nil)] : []
                for (url, data, previous) in sourceWrite + [
                    (pageURL, note, nil),
                    (indexURL, projections.index, oldIndex), (logURL, projections.log, oldLog),
                ] {
                    try data.write(to: url, options: .atomic)
                    committed.append((url, previous))
                }
            } catch {
                let rollbackFailures = committed.reversed().compactMap { url, previous -> String? in
                    do {
                        if let previous {
                            try previous.write(to: url, options: .atomic)
                        } else {
                            try files.removeItem(at: url)
                        }
                        return nil
                    } catch {
                        return url.lastPathComponent
                    }
                }
                guard rollbackFailures.isEmpty else { throw WikiError.rollbackFailed(rollbackFailures) }
                throw error
            }
            return pageURL
        }
    }

    func search(_ query: String, limit: Int = 5, excerptLimit: Int = 360) throws -> [WikiMatch] {
        guard limit > 0 else { return [] }
        let words = Set(query.prefix(1024).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let significantWords = words.subtracting(Self.commonWords)
        let terms = Array((significantWords.isEmpty ? words : significantWords).sorted().prefix(24))
        guard !terms.isEmpty else { return [] }

        return try Self.lock.withLock {
            guard try isDirectory(root), try isDirectory(rawDirectory) else { return [] }
            var results: [(match: WikiMatch, score: Int, savedAt: String)] = []
            for url in try storedPages() {
                guard let (page, body) = try? readPage(url) else { continue }
                let sourceURL = rawDirectory.appendingPathComponent(page.sourceFilename)
                guard let source = try? readText(at: sourceURL) else { continue }

                let sourceMatches = Self.matches(in: source, terms: terms)
                let score = Self.matches(in: page.title, terms: terms).count * 4
                    + sourceMatches.count * 2 + Self.matches(in: body, terms: terms).count
                guard score > 0 else { continue }

                let excerpt = Self.excerpt(from: source, near: sourceMatches.min { $0.lowerBound < $1.lowerBound },
                                           limit: max(1, min(2_800, excerptLimit)))
                let match = WikiMatch(title: page.title, excerpt: excerpt, relativePath: page.sourcePath,
                                      sourceURL: sourceURL, pageURL: url, originURL: page.originURL)
                results.append((match, score, page.savedAt))
            }
            return results.sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                if $0.savedAt != $1.savedAt { return $0.savedAt > $1.savedAt }
                return $0.match.id < $1.match.id
            }.prefix(limit).map(\.match)
        }
    }

    func stats() throws -> KnowledgeLibraryStats {
        try Self.lock.withLock {
            guard try isDirectory(root) else { return KnowledgeLibraryStats(noteCount: 0, sourceCount: 0, byteCount: 0) }
            let pages = try storedPages()
            let sources = try isDirectory(rawDirectory) ? markdownFiles(in: rawDirectory) : []
            let projections = [indexURL, logURL].filter { files.fileExists(atPath: $0.path) }
            var bytes: Int64 = 0
            for url in pages + sources + projections {
                guard try itemType(at: url) == .typeRegular else { throw WikiError.unsafeItem(url.lastPathComponent) }
                bytes += (try files.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
            }
            return KnowledgeLibraryStats(noteCount: pages.count, sourceCount: sources.count, byteCount: bytes)
        }
    }

    func audit() throws -> [String] {
        try Self.lock.withLock {
            guard try isDirectory(root) else { return [] }
            let hasRawDirectory = try isDirectory(rawDirectory)
            var findings: [String] = []
            var pages: [Page] = []
            for url in try storedPages() {
                guard let (page, _) = try? readPage(url) else {
                    findings.append("Unreadable note at wiki/\(url.lastPathComponent)")
                    continue
                }
                pages.append(page)
                let sourceURL = rawDirectory.appendingPathComponent(page.sourceFilename)
                if !hasRawDirectory || (try? readText(at: sourceURL)) == nil {
                    findings.append("Missing or unreadable source at \(page.sourcePath)")
                }
            }
            if hasRawDirectory {
                let pairedNames = Set(pages.map(\.sourceFilename))
                for url in try markdownFiles(in: rawDirectory) where !pairedNames.contains(url.lastPathComponent) {
                    findings.append("Source without a readable note at raw/\(url.lastPathComponent)")
                }
            }
            let projections = try makeProjections(from: pages)
            for (url, expected) in [(indexURL, projections.index), (logURL, projections.log)] {
                do {
                    if let actual = try snapshot(at: url) {
                        if actual != expected { findings.append("Outdated \(url.lastPathComponent)") }
                    } else if !pages.isEmpty {
                        findings.append("Missing \(url.lastPathComponent)")
                    }
                } catch {
                    findings.append("Unreadable \(url.lastPathComponent)")
                }
            }
            return findings
        }
    }

    private struct Page {
        let filename: String
        let sourceFilename: String
        let title: String
        let savedAt: String
        let originURL: URL?

        var sourcePath: String { "raw/\(sourceFilename)" }
        var sourceLink: String { "[Selected source](../\(sourcePath))" }
        var indexLink: String {
            let label = title.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "[", with: "\\[")
                .replacingOccurrences(of: "]", with: "\\]")
            return "[\(label)](wiki/\(filename))"
        }
    }

    private enum WikiError: LocalizedError {
        case emptyNote
        case unsafeItem(String)
        case tooLarge(String)
        case invalidNote(String)
        case invalidOrigin
        case rollbackFailed([String])

        var errorDescription: String? {
            switch self {
            case .emptyNote: "A source transcript, question, and answer are required to save to the wiki."
            case .unsafeItem(let name): "The wiki item \(name) is an unexpected file type."
            case .tooLarge(let name): "The wiki file \(name) exceeds the 2 MB size limit."
            case .invalidNote(let name): "The wiki file \(name) cannot be read."
            case .invalidOrigin: "Use an HTTP or HTTPS source link without embedded credentials."
            case .rollbackFailed(let names): "The wiki save failed and could not restore \(names.joined(separator: ", "))."
            }
        }
    }

    private func makeProjections(from pages: [Page]) throws -> (index: Data, log: Data) {
        let sorted = pages.sorted {
            if $0.savedAt != $1.savedAt { return $0.savedAt > $1.savedAt }
            return $0.filename < $1.filename
        }
        let index = "# Wiki index\n\n" + sorted.map { "- \($0.indexLink)\n" }.joined()
        let log = "# Wiki log\n\n" + sorted.map { "- \($0.savedAt) · Saved \($0.indexLink)\n" }.joined()
        return (try checkedData(index, for: indexURL), try checkedData(log, for: logURL))
    }

    private func storedPages() throws -> [URL] {
        guard try isDirectory(wikiDirectory) else { return [] }
        return try markdownFiles(in: wikiDirectory)
    }

    private func markdownFiles(in directory: URL) throws -> [URL] {
        try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func readPage(_ url: URL) throws -> (page: Page, body: Substring) {
        let filename = url.lastPathComponent
        guard Self.validFilename(filename) else {
            throw WikiError.invalidNote(filename)
        }
        let text = try readText(at: url)
        let lines = text.split(separator: "\n", maxSplits: 7, omittingEmptySubsequences: false)
        guard lines.count == 8, lines[0].hasPrefix("# "), lines[5].hasPrefix("Saved: ") else {
            throw WikiError.invalidNote(filename)
        }
        let link = String(lines[2])
        guard let sourceRange = link.range(of: "](../raw/"), link.hasSuffix(")"),
              ["[Selected source", "[Source transcript"].contains(String(link[..<sourceRange.lowerBound])) else {
            throw WikiError.invalidNote(filename)
        }
        let sourceFilename = String(link[sourceRange.upperBound..<link.index(before: link.endIndex)])
        guard Self.validFilename(sourceFilename) else { throw WikiError.invalidNote(filename) }
        let originLine = text.split(separator: "\n", omittingEmptySubsequences: false).prefix { $0 != "## Question" }
            .first { $0.hasPrefix("Original URL: ") }
        let origin = try originLine.map { line -> URL in
            guard let url = URL(string: String(line.dropFirst(14))), let checked = try Self.checkedOrigin(url) else {
                throw WikiError.invalidNote(filename)
            }
            return checked
        }
        let page = Page(filename: filename, sourceFilename: sourceFilename, title: String(lines[0].dropFirst(2)),
                        savedAt: String(lines[5].dropFirst(7)), originURL: origin)
        guard (try? Date.ISO8601FormatStyle().parse(page.savedAt)) != nil else {
            throw WikiError.invalidNote(filename)
        }
        return (page, lines[7])
    }

    private func isDirectory(_ url: URL) throws -> Bool {
        guard url.isFileURL else { throw WikiError.unsafeItem(url.lastPathComponent) }
        guard let type = try itemType(at: url) else { return false }
        guard type == .typeDirectory else { throw WikiError.unsafeItem(url.lastPathComponent) }
        return true
    }

    private func ensureDirectory(_ url: URL) throws {
        guard try !isDirectory(url) else { return }
        try files.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func itemType(at url: URL) throws -> FileAttributeType? {
        do {
            return try files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private func checkedData(_ text: String, for url: URL) throws -> Data {
        guard text.utf8.count <= Self.fileSizeLimit else { throw WikiError.tooLarge(url.lastPathComponent) }
        return Data(text.utf8)
    }

    private func readText(at url: URL) throws -> String {
        guard let data = try snapshot(at: url), let string = String(data: data, encoding: .utf8) else {
            throw WikiError.invalidNote(url.lastPathComponent)
        }
        return string
    }

    private func snapshot(at url: URL) throws -> Data? {
        guard let type = try itemType(at: url) else { return nil }
        guard type == .typeRegular else { throw WikiError.unsafeItem(url.lastPathComponent) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.fileSizeLimit + 1) ?? Data()
        guard data.count <= Self.fileSizeLimit else { throw WikiError.tooLarge(url.lastPathComponent) }
        return data
    }

    private static func singleLine(_ value: String, defaultValue: String) -> String {
        let line = value.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(140)
        return line.isEmpty ? defaultValue : String(line)
    }

    private static func validFilename(_ filename: String) -> Bool {
        let stem = String(filename.dropLast(3))
        return filename.hasSuffix(".md") && (UUID(uuidString: stem) != nil ||
            (stem.count == 64 && stem.allSatisfy { "0123456789abcdef".contains($0) }))
    }

    private static func checkedOrigin(_ url: URL?) throws -> URL? {
        guard let url else { return nil }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.absoluteString.utf8.count <= 2_048 else {
            throw WikiError.invalidOrigin
        }
        return url
    }

    private static func digest(_ fields: [String]) -> String {
        var hash = SHA256()
        for field in fields {
            let bytes = Data(field.utf8)
            var length = UInt64(bytes.count).bigEndian
            withUnsafeBytes(of: &length) { hash.update(data: Data($0)) }
            hash.update(data: bytes)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func matches<S: StringProtocol>(in text: S, terms: [String]) -> [Range<String.Index>] {
        terms.compactMap { text.range(of: $0, options: searchOptions) }
    }

    private static func excerpt(from source: String, near match: Range<String.Index>?, limit: Int) -> String {
        let center = match?.lowerBound ?? source.startIndex
        let start = source.index(center, offsetBy: -100, limitedBy: source.startIndex) ?? source.startIndex
        let end = source.index(start, offsetBy: max(1, limit - 2), limitedBy: source.endIndex) ?? source.endIndex
        let text = source[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start == source.startIndex ? "" : "…") + text + (end == source.endIndex ? "" : "…")
    }
}
