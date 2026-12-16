import Foundation
import Testing
@testable import VoiceForge

@Suite struct KnowledgeLibraryTests {
    @Test func emptyLibraryDoesNotCreateFilesOrIngestNearbyText() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "Private nearby text should not be indexed".write(to: folder.appendingPathComponent("nearby.md"), atomically: true, encoding: .utf8)
        let library = KnowledgeLibrary(root: folder.appendingPathComponent("Library"))
        #expect(try library.search("nearby").isEmpty)
        #expect(try library.stats().noteCount == 0)
        #expect(try library.audit().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: library.root.path))
    }

    @Test func repeatedLearningReusesItsPageAndSharedSourceWithoutWritingMoreData() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = KnowledgeLibrary(root: folder)
        let source = "Maya: Can you send it by Friday?\nMe: Monday, not Friday. Keep the pilot at 12 seats."
        let original = URL(string: "https://example.com/watch?v=selected-reference")!
        let first = try library.save(title: "Proposal follow-up", sourceLabel: "Selected call", sourceText: source,
                                     question: "What did I agree to?", answer: "Monday, with 12 seats.", originURL: original)
        let initialStats = try library.stats()
        let index = try Data(contentsOf: folder.appendingPathComponent("index.md"))
        let repeated = try library.save(title: "A later title", sourceLabel: "Selected call", sourceText: source,
                                        question: "What did I agree to?", answer: "Monday, with 12 seats.", originURL: original)
        #expect(first == repeated)
        #expect(try library.stats().byteCount == initialStats.byteCount)
        #expect(try Data(contentsOf: folder.appendingPathComponent("index.md")) == index)
        #expect(try library.stats().noteCount == 1)
        #expect(try library.stats().sourceCount == 1)
        let second = try library.save(title: "Pilot size", sourceLabel: "Selected call", sourceText: source,
                                      question: "What is the pilot size?", answer: "12 seats.", originURL: original)
        #expect(second != first)
        #expect(try library.stats().noteCount == 2)
        #expect(try library.stats().sourceCount == 1)
        let matches = try library.search("12 seats")
        #expect(matches.count == 2)
        #expect(Set(matches.map(\.id)).count == matches.count)
        #expect(try library.audit().isEmpty)
    }

    @Test func searchReturnsOriginalExcerptAndPortableMarkdownProvenance() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = KnowledgeLibrary(root: folder.appendingPathComponent("Library"))
        let source = "Maya requested Friday. I agreed Monday, not Friday. The pilot stays at 12 seats."
        let origin = URL(string: "https://example.com/video?id=12")!
        let page = try library.save(title: "Client agreement", sourceLabel: "Selected passage", sourceText: source,
                                    question: "Draft the follow-up", answer: "Scope correction: confirm Monday.", originURL: origin)
        let match = try #require(library.search("scope correction").first)
        #expect(match.excerpt == source)
        #expect(!match.excerpt.contains("Scope correction"))
        #expect(match.originURL == origin)
        #expect(match.pageURL.resolvingSymlinksInPath() == page.resolvingSymlinksInPath())
        #expect(try String(contentsOf: match.sourceURL, encoding: .utf8) == source)
        let exported = folder.appendingPathComponent("Exported Library")
        try FileManager.default.copyItem(at: library.root, to: exported)
        let exportedSource = exported.appendingPathComponent(match.relativePath)
        let exportedPage = exported.appendingPathComponent("wiki").appendingPathComponent(page.lastPathComponent)
        #expect(try String(contentsOf: exportedSource, encoding: .utf8) == source)
        let note = try String(contentsOf: exportedPage, encoding: .utf8)
        #expect(note.contains("Original URL: \(origin.absoluteString)"))
        #expect(note.contains("[Selected source](../\(match.relativePath))"))
        #expect(note.contains("Scope correction: confirm Monday."))
        #expect(try KnowledgeLibrary(root: exported).search("12 seats").first?.excerpt == source)
        let otherOrigin = URL(string: "https://example.org/another-source")!
        let otherPage = try library.save(title: "Client agreement", sourceLabel: "Selected passage", sourceText: source,
                                         question: "Draft the follow-up", answer: "Scope correction: confirm Monday.", originURL: otherOrigin)
        #expect(otherPage != page)
        #expect(try library.stats().sourceCount == 1)
        #expect(Set(try library.search("scope correction").compactMap(\.originURL)) == [origin, otherOrigin])
    }

    @Test func existingUUIDPagesRemainSearchable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let filename = UUID().uuidString.lowercased() + ".md"
        for name in ["raw", "wiki"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try "Original legacy source with 12 seats".write(to: folder.appendingPathComponent("raw/\(filename)"), atomically: true, encoding: .utf8)
        try """
            # Legacy note

            [Source transcript](../raw/\(filename))

            Source: A selected note
            Saved: 2026-11-16T00:00:00Z

            ## Question

            How many seats?

            ## Answer

            12 seats.
            """.write(to: folder.appendingPathComponent("wiki/\(filename)"), atomically: true, encoding: .utf8)
        let match = try #require(KnowledgeLibrary(root: folder).search("legacy").first)
        #expect(match.excerpt == "Original legacy source with 12 seats")
        #expect(match.originURL == nil)
    }

    @Test func provenanceDoesNotAcceptCredentialBearingOrNonWebLinks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = KnowledgeLibrary(root: folder)
        for origin in [URL(string: "https://person:secret@example.com/video")!, URL(fileURLWithPath: "/tmp/personal-folder")] {
            #expect(throws: (any Error).self) {
                try library.save(title: "Reference", sourceLabel: "Selected", sourceText: "Chosen excerpt",
                                 question: "What matters?", answer: "The excerpt.", originURL: origin)
            }
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
