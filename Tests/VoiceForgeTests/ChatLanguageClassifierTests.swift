import Foundation
import Testing
@testable import VoiceForge

@Suite struct ChatLanguageClassifierTests {
    @Test func englishSentence() {
        let result = ChatLanguageClassifier.classify("Hey Priya, are we still on for Friday?")
        #expect(result.tag == .english)
        #expect(result.confidence > 0.5)
    }

    @Test func romanHinglishSentence() {
        let result = ChatLanguageClassifier.classify("kal shaam ko milte hain, chai peete hain yaar")
        #expect(result.tag == .hinglishRoman)
        #expect(result.confidence > 0.5)
    }

    @Test func devanagariHindiSentence() {
        let result = ChatLanguageClassifier.classify("कल शाम को मिलते हैं, चाय पीते हैं")
        #expect(result.tag == .hindiScript)
        #expect(result.confidence > 0.8)
    }

    @Test func kannadaScriptSentence() {
        let result = ChatLanguageClassifier.classify("ನಾಳೆ ಸಂಜೆ ಭೇಟಿಯಾಗೋಣ, ಚಹಾ ಕುಡಿಯೋಣ")
        #expect(result.tag == .kannadaScript)
        #expect(result.confidence > 0.8)
    }

    @Test func romanKannadaSentence() {
        let result = ChatLanguageClassifier.classify("naale sanje meet madona, chai kudiyona")
        #expect(result.tag == .kannadaRoman)
        #expect(result.confidence > 0.5)
    }

    @Test func mixedScriptIsMixed() {
        let result = ChatLanguageClassifier.classify("Sure, कल शाम को मिलते हैं")
        #expect(result.tag == .mixed)
    }

    @Test func mixedKannadaAndDevanagariIsMixed() {
        let result = ChatLanguageClassifier.classify("नमस्ते ನಾಳೆ ಸಿಗೋಣ")
        #expect(result.tag == .mixed)
    }

    @Test func emptyOrSymbolsIsUnknown() {
        #expect(ChatLanguageClassifier.classify("").tag == .unknown)
        #expect(ChatLanguageClassifier.classify("  12345 !!! 👍").tag == .unknown)
        #expect(ChatLanguageClassifier.classify("").confidence == 0)
    }

    @Test func englishWithOneBorrowedHindiWordStaysEnglish() {
        let result = ChatLanguageClassifier.classify("Let us grab chai tomorrow after the review")
        #expect(result.tag == .english)
    }

    @Test func tagRawValuesAreStable() {
        #expect(ChatLanguageTag.hinglishRoman.rawValue == "hinglish-roman")
        #expect(ChatLanguageTag.hindiScript.rawValue == "hindi-script")
        #expect(ChatLanguageTag.kannadaScript.rawValue == "kannada-script")
        #expect(ChatLanguageTag.kannadaRoman.rawValue == "kannada-roman")
    }
}
