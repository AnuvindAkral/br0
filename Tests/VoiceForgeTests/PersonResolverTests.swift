import Foundation
import Testing
@testable import VoiceForge

@Suite struct PersonResolverTests {
    private func memory(_ source: String, _ text: String, daysAgo: Int = 0) -> PersonalMemory {
        let date = Date(timeIntervalSince1970: 1_800_000_000 - Double(daysAgo) * 86_400)
        return PersonalMemory(id: UUID(), text: text, sourceLabel: source,
                              createdAt: date, updatedAt: date, confirmation: .userConfirmed)
    }

    @Test func uniqueExactMatchIsProposedButNeverAutoConfirms() {
        let result = PersonResolver.resolve(
            query: "Priya",
            windowHeader: "Priya",
            memories: [],
            previousRecipients: []
        )
        #expect(result.proposed?.name == "Priya")
        #expect(result.isAmbiguous == false)
        #expect(result.requiresConfirmation == true)
        #expect(result.proposed?.kind == .windowHeader)
        #expect(result.needsExplicitPick == false)
    }

    @Test func ambiguousTieNeverProposes() {
        let result = PersonResolver.resolve(
            query: "Priya",
            windowHeader: "Priya Sharma",
            memories: [],
            previousRecipients: ["Priya Patel"]
        )
        #expect(result.proposed == nil)
        #expect(result.isAmbiguous == true)
        #expect(result.requiresConfirmation == true)
        #expect(Set(result.candidates.map(\.name)) == ["Priya Sharma", "Priya Patel"])
    }

    @Test func zeroMatchesReturnsEmptyList() {
        let result = PersonResolver.resolve(query: "Zara", windowHeader: "Rahul", memories: [],
                                            previousRecipients: ["Priya"])
        #expect(result.candidates.isEmpty)
        #expect(result.proposed == nil)
        #expect(result.needsExplicitPick == true)
    }

    @Test func exactMatchBeatsTokenOverlap() {
        let result = PersonResolver.resolve(query: "Priya", windowHeader: "Priya Sharma",
                                            memories: [], previousRecipients: ["Priya"])
        #expect(result.proposed?.name == "Priya")
        #expect(result.proposed?.score ?? 0 > result.candidates[1].score)
        #expect(result.isAmbiguous == false)
    }

    @Test func memoriesRequirePersonSourcePrefix() {
        let result = PersonResolver.resolve(
            query: "Priya",
            windowHeader: nil,
            memories: [
                memory("Person: Priya", "Flatmate, replies in Kannada roman."),
                memory("Note: Priya", "Not a person source."),
                memory("Person:   ", "No name."),
            ],
            previousRecipients: []
        )
        #expect(result.candidates.count == 1)
        #expect(result.candidates[0].kind == .savedMemory)
        #expect(result.candidates[0].detail.contains("Person: Priya"))
        #expect(result.candidates[0].detail.contains("Saved memory"))
    }

    @Test func headerSegmentContainingMatchBecomesCandidateName() {
        let result = PersonResolver.resolve(query: "Priya", windowHeader: "WhatsApp — Priya Sharma",
                                            memories: [], previousRecipients: [])
        #expect(result.candidates.count == 1)
        #expect(result.candidates[0].name == "Priya Sharma")
        #expect(result.candidates[0].detail == "Window title")
    }

    @Test func duplicateNameAcrossSourcesMergesToOneCandidate() {
        let result = PersonResolver.resolve(
            query: "priya",
            windowHeader: "Priya",
            memories: [memory("Person: Priya", "Sister")],
            previousRecipients: ["Priya"]
        )
        #expect(result.candidates.count == 1)
        #expect(result.candidates[0].kind == .windowHeader)
    }

    @Test func foldedDiacriticsMatch() {
        let result = PersonResolver.resolve(query: "Jose", windowHeader: "José", memories: [],
                                            previousRecipients: [])
        #expect(result.proposed?.name == "José")
    }

    @Test func revalidationAcceptsContainedNameAndRejectsOtherHeader() {
        #expect(PersonResolver.revalidate(confirmed: "Priya", windowHeader: "Priya Sharma") == .matches)
        #expect(PersonResolver.revalidate(confirmed: "Priya Sharma", windowHeader: "WhatsApp — Priya Sharma") == .matches)
        #expect(PersonResolver.revalidate(confirmed: "Priya", windowHeader: "Priya, online") == .matches)
        #expect(PersonResolver.revalidate(confirmed: "Priya", windowHeader: "Priya, Rohan") == .mismatch(read: "Priya, Rohan"))
        #expect(PersonResolver.revalidate(confirmed: "Priya", windowHeader: "Priya and Rohan") == .mismatch(read: "Priya and Rohan"))
        #expect(PersonResolver.revalidate(confirmed: "Priya", windowHeader: "Priya · Active now") == .matches)
        #expect(PersonResolver.revalidate(confirmed: "Priya, Rohan", windowHeader: "Priya, Rohan") == .matches)
        let mismatch = PersonResolver.revalidate(confirmed: "Priya", windowHeader: "Rahul")
        #expect(mismatch == .mismatch(read: "Rahul"))
        #expect(PersonResolver.revalidate(confirmed: "Priya", windowHeader: "   ") == .unreadable)
        #expect(PersonResolver.revalidate(confirmed: "Priya Sharma", windowHeader: "Priya") == .mismatch(read: "Priya"))
        let copy = PersonResolver.refusalCopy(confirmed: "Priya", read: "Rahul")
        #expect(copy.contains("Priya"))
        #expect(copy.contains("Rahul"))
        #expect(copy.contains("BR0 will not insert here"))
    }
}
