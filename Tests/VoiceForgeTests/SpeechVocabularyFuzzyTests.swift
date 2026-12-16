import Testing
@testable import VoiceForge

@Suite struct SpeechVocabularyFuzzyTests {
    @Test func misheardNameCorrectsToListedPhrase() {
        #expect(SpeechVocabulary.fuzzyCorrected("Anuvindh shipped it", phrases: ["Anuvind"])
            == "Anuvind shipped it")
    }

    @Test func caseVariantCorrectsToListedCasing() {
        #expect(SpeechVocabulary.fuzzyCorrected("openai gpt crashed", phrases: ["OpenAI GPT"])
            == "OpenAI GPT crashed")
    }

    @Test func romanHinglishSentenceCorrectsNameOnly() {
        #expect(SpeechVocabulary.fuzzyCorrected("Anuvindh ne bola kal milte hain", phrases: ["Anuvind"])
            == "Anuvind ne bola kal milte hain")
    }

    @Test func unrelatedWordsStayUntouched() {
        #expect(SpeechVocabulary.fuzzyCorrected("another day another dollar", phrases: ["Anuvind"])
            == "another day another dollar")
        #expect(SpeechVocabulary.fuzzyCorrected("plain text", phrases: [])
            == "plain text")
    }

    @Test func devanagariNeverFuzzyMatches() {
        let text = "अनुविंद ने बोला"
        #expect(SpeechVocabulary.fuzzyCorrected(text, phrases: ["Anuvind"]) == text)
    }

    @Test func midSentenceFillersRemovedInLatinTextOnly() {
        #expect(SpeechVocabulary.removingFillers("I um think we uh shipped it")
            == "I think we shipped it")
        let indic = "मैं um ठीक हूँ"
        #expect(SpeechVocabulary.removingFillers(indic) == indic)
    }

    @Test func cleanAppliesFuzzyAndFillersVerbatimUntouched() async {
        #expect(VoiceDNAEngine.clean("I um think Anuvindh shipped it", vocabulary: ["Anuvind"])
            == "I think Anuvind shipped it.")
        let verbatim = await VoiceDNAEngine.process(raw: "Anuvindh um", mode: .verbatim, vocabulary: ["Anuvind"])
        #expect(verbatim == "Anuvindh um")
    }

    @Test func vocabularyEchoDetection() {
        #expect(SpeechVocabulary.isVocabularyEcho("Anuvind, Figma", phrases: ["Anuvind", "Figma"]))
        #expect(SpeechVocabulary.isVocabularyEcho("hello Anuvind", phrases: ["Anuvind", "Figma"]) == false)
        #expect(SpeechVocabulary.isVocabularyEcho("anything", phrases: []) == false)
    }

    @Test func soundexSanity() {
        #expect(SpeechVocabulary.soundex("Anuvind") == SpeechVocabulary.soundex("Anuvindh"))
        #expect(SpeechVocabulary.soundex("Robert") == "R163")
        #expect(SpeechVocabulary.soundex("Rupert") == "R163")
    }
}
