import Foundation
import Testing
@testable import VoiceForge

@Suite struct MessagingStyleStoreTests {
    @Test func emptyOrCodeSamplesAreIgnored() {
        var store = MessagingStyleStore()
        store.observe(text: "   ", language: .english)
        store.observe(text: "```swift\nlet x = 1\n```", language: .english)
        #expect(store.sampleCount() == 0)
        #expect(store.guidance() == "")
    }

    @Test func globalGuidanceNeedsTwoSamplesAndRollsAtEight() {
        var store = MessagingStyleStore()
        store.observe(text: "Yes, Friday works.", language: .english)
        #expect(store.guidance() == "")
        store.observe(text: "See you at 5.", language: .english)
        #expect(store.guidance().contains("Prefer short drafts."))
        for index in 0..<10 {
            store.observe(text: "Short reply number \(index) here.", language: .english)
        }
        #expect(store.sampleCount() == 8)
    }

    @Test func perPersonGuidanceAppliesOnlyAfterThreeSamples() {
        var store = MessagingStyleStore()
        let longDraft = String(repeating: "This is a deliberately long chat reply that keeps going ", count: 6)
        store.observe(text: longDraft, language: .english, confirmedPerson: "Priya")
        store.observe(text: longDraft, language: .english, confirmedPerson: "Priya")
        store.observe(text: "Yes.", language: .english)
        store.observe(text: "See you at 5.", language: .english)
        store.observe(text: "Okay, sounds good.", language: .english)
        store.observe(text: "Will do.", language: .english)
        #expect(store.sampleCount(for: "Priya") == 2)
        #expect(store.guidance(for: "Priya") == store.guidance())
        #expect(store.guidance(for: "Priya").contains("Prefer short drafts."))
        store.observe(text: longDraft, language: .english, confirmedPerson: "Priya")
        #expect(store.sampleCount(for: "Priya") == 3)
        #expect(store.guidance(for: "Priya").contains("Allow room for detail"))
        #expect(store.guidance(for: "Priya").contains("Prefer short drafts.") == false)
        #expect(store.guidance().contains("Prefer short drafts."))
        #expect(store.guidance(for: "Someone Else").contains("Prefer short drafts."))
    }

    @Test func languageMixProducesMatchTip() {
        var store = MessagingStyleStore()
        store.observe(text: "naale sigona", language: .kannadaRoman)
        store.observe(text: "sanje meet madona", language: .kannadaRoman)
        store.observe(text: "chai kudiyona", language: .kannadaRoman)
        #expect(store.guidance().contains("Kannada roman"))

        var hinglish = MessagingStyleStore()
        hinglish.observe(text: "kal milte hain", language: .hinglishRoman)
        hinglish.observe(text: "chai peete hain", language: .hinglishRoman)
        #expect(hinglish.guidance().contains("Hinglish roman"))

        var hindi = MessagingStyleStore()
        hindi.observe(text: "कल मिलते हैं", language: .hindiScript)
        hindi.observe(text: "चाय पीते हैं", language: .hindiScript)
        #expect(hindi.guidance().contains("Hindi"))

        var kannada = MessagingStyleStore()
        kannada.observe(text: "ನಾಳೆ ಸಿಗೋಣ", language: .kannadaScript)
        kannada.observe(text: "ಚಹಾ ಕುಡಿಯೋಣ", language: .kannadaScript)
        #expect(kannada.guidance().contains("Kannada"))
    }

    @Test func listAndEmojiTips() {
        var bullets = MessagingStyleStore()
        bullets.observe(text: "Plan:\n- one\n- two\n- three", language: .english)
        bullets.observe(text: "Plan:\n- four\n- five\n- six", language: .english)
        #expect(bullets.guidance().contains("bullets"))

        var emoji = MessagingStyleStore()
        emoji.observe(text: "Sounds good 😊", language: .english)
        emoji.observe(text: "See you then 🎉", language: .english)
        #expect(emoji.guidance().contains("Emoji"))
    }

    @Test func encodedStoreContainsNoRawTextOrNames() throws {
        var store = MessagingStyleStore()
        store.observe(text: "Confidential Friday plan at five", language: .english, confirmedPerson: "Priya Sharma")
        let data = try JSONEncoder().encode(store)
        let json = String(decoding: data, as: UTF8.self).lowercased()
        #expect(!json.contains("priya"))
        #expect(!json.contains("sharma"))
        #expect(!json.contains("confidential"))
        #expect(!json.contains("friday"))
        #expect(!json.contains("five"))
        #expect(store.sampleCount(for: "Priya Sharma") == 1)
        #expect(store.sampleCount(for: "priya sharma") == 1)
    }

    @Test func decodesLegacyWritingHabitsPayload() throws {
        let legacy = #"{"samples":[{"words":12,"greeting":true,"list":false},{"words":8,"greeting":true,"list":false}]}"#
        let store = try JSONDecoder().decode(MessagingStyleStore.self, from: Data(legacy.utf8))
        #expect(store.sampleCount() == 2)
        #expect(store.guidance().contains("greeting"))
        let reencoded = try JSONEncoder().encode(store)
        let roundTrip = try JSONDecoder().decode(MessagingStyleStore.self, from: reencoded)
        #expect(roundTrip == store)
    }

    @Test func resetPersonClearsOnlyThatPersonAndResetAllClearsEverything() {
        var store = MessagingStyleStore()
        store.observe(text: "Yes, Friday works.", language: .english, confirmedPerson: "Priya")
        store.observe(text: "See you at 5.", language: .english, confirmedPerson: "Priya")
        store.observe(text: "Sounds good.", language: .english)
        #expect(store.sampleCount(for: "Priya") == 2)
        store.reset(person: "Priya")
        #expect(store.sampleCount(for: "Priya") == 0)
        #expect(store.sampleCount() == 3)
        store.resetAll()
        #expect(store.sampleCount() == 0)
        #expect(store.guidance() == "")
    }

    @Test func perPersonSamplesAreCappedAndBounded() {
        var store = MessagingStyleStore()
        for _ in 0..<12 {
            store.observe(text: "Short one here.", language: .english, confirmedPerson: "Priya")
        }
        #expect(store.sampleCount(for: "Priya") == 8)
        for index in 0..<80 {
            store.observe(text: "Hi \(index).", language: .english, confirmedPerson: "Person \(index)")
        }
        #expect(store.personBucketCount <= MessagingStyleStore.perPersonLimit)
    }
}
