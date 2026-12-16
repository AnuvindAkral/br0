import Foundation

struct KnowledgeLibraryStats: Sendable {
    let noteCount: Int
    let sourceCount: Int
    let byteCount: Int64
}

/// Only explicitly saved text is indexed. Initialization never reads outside this app-owned directory.
struct KnowledgeLibrary {
    let root: URL
    private let wiki: KnowledgeWiki

    init(root: URL = LocalStore.shared.root.appendingPathComponent("Library", isDirectory: true)) {
        self.root = root
        wiki = KnowledgeWiki(root: root)
    }

    /// Repeating the same label, source, question, answer and provenance keeps the first title.
    func save(title: String, sourceLabel: String, sourceText: String, question: String, answer: String,
              originURL: URL? = nil) throws -> URL {
        try wiki.save(title: title, sourceLabel: sourceLabel, sourceText: sourceText,
                      question: question, answer: answer, originURL: originURL)
    }

    func search(_ query: String, limit: Int = 5, excerptLimit: Int = 360) throws -> [WikiMatch] {
        try wiki.search(query, limit: limit, excerptLimit: excerptLimit)
    }

    func stats() throws -> KnowledgeLibraryStats { try wiki.stats() }
    func audit() throws -> [String] { try wiki.audit() }
}
