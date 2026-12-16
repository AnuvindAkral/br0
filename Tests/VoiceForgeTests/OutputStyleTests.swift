import Testing
@testable import VoiceForge

@Suite struct OutputStyleTests {
    @Test func normalizesSpacedAndUnspacedDashesWithoutLosingWordsOrRanges() {
        let text = "lowkey—Nisha said 5—7, fr — don't move it.\n— One follow-up\nWait—\nAlready, — done."
        let result = OutputStyle.cleanedTranscript(text)
        #expect(result == "lowkey, Nisha said 5–7, fr, don't move it.\n- One follow-up\nWait-\nAlready, done.")
        #expect(!result.contains("—"))
        #expect(OutputStyle.cleanedTranscript(result) == result)
    }

    @Test func stripsOnlyStandaloneResponseWrappersAtTheEdges() {
        let text = """
            Sure!
            Here’s a revised version:

            lowkey, I can do Friday, no cap.

            Let me know if you’d like me to make any changes.
            Best regards,
            ChatGPT
            """
        #expect(OutputStyle.generated(text) == "lowkey, I can do Friday, no cap.")
        #expect(OutputStyle.generated("Sure!") == "Sure!")
        #expect(OutputStyle.generated("Sure, Friday works for me.") == "Sure, Friday works for me.")
    }

    @Test func retainsHumanSignOffAndQuotedOrInteriorLanguage() {
        let text = "Hi Nisha,\n\nSure!\n\nThey said ‘Hope this helps!’ after the demo.\n\nBest,\nAnuvind"
        #expect(OutputStyle.generated(text) == text)
        #expect(OutputStyle.cleanedTranscript("Sure!\n\nChatGPT") == "Sure!\n\nChatGPT")
        #expect(OutputStyle.generated("Sure!\nProceed.", preserving: "Keep my wording: Sure!\nProceed.") == "Sure!\nProceed.")
        #expect(OutputStyle.generated("Hi Nisha,\n\nHope this helps!", preserving: "End with Hope this helps!") == "Hi Nisha,\n\nHope this helps!")
    }

    @Test func humanizingProtectsCodeLinksAndPaths() {
        let input = "Try this—then check https://host/a—b and `/tmp/a—b`.\n```swift\nlet s = \"a—b\"\n```\nDone—thanks."
        let expected = "Try this, then check https://host/a—b and `/tmp/a—b`.\n```swift\nlet s = \"a—b\"\n```\nDone, thanks."
        #expect(OutputStyle.generated(input) == expected)
        #expect(VoiceDNAEngine.clean("curl https://host/a—b") == "curl https://host/a—b")
        #expect(IntegrityGuard.changedEntities(original: "read https://host/a—b", rewritten: "Read https://host/a, b."))
        #expect(!IntegrityGuard.changedEntities(original: "read `/tmp/a—b`", rewritten: "Read `/tmp/a—b`."))
    }

    @Test func keepsBareFilenamesWhileCleaningSurroundingProse() {
        let input = "Review plan—draft.md and résumé—notes.json. Then—check the result."
        let expected = "Review plan—draft.md and résumé—notes.json. Then, check the result."
        #expect(OutputStyle.generated(input) == expected)
        #expect(OutputStyle.generated("Open plan—draft.md—then stop.") == "Open plan—draft.md, then stop.")
        #expect(VoiceDNAEngine.clean("plan—draft.md") == "plan—draft.md")
        #expect(IntegrityGuard.changedEntities(original: "Open plan—draft.md", rewritten: "Open plan, draft.md"))
    }

    @Test func preservesExactSourceQuotationsAndCleansNewProse() {
        let source = "Maya said launch—pending. Nisha said don't—move it."
        let input = "🙂 She wrote \"launch—pending\"—keep that wording.\nNisha said ‘don't—move it.’—check first.\nHe said 'don't—move it'—then waited."
        let expected = "🙂 She wrote \"launch—pending\", keep that wording.\nNisha said ‘don't—move it.’, check first.\nHe said 'don't—move it', then waited."
        #expect(OutputStyle.generated(input, preserving: source) == expected)
        #expect(OutputStyle.generated("She wrote “launch—pending”—then paused.", preserving: source)
            == "She wrote “launch—pending”, then paused.")
        #expect(OutputStyle.generated("She wrote “new—advice”.", preserving: source)
            == "She wrote “new, advice”.")
    }

    @Test func sourceBlockquotesAndOverlappingTechnicalSpansStayIntact() {
        let source = "launch—pending\nRead /tmp/a—b before retrying."
        let input = "> launch—pending\n\nShe said “Read /tmp/a—b before retrying.”—then stopped.\nMy thought—check first."
        let expected = "> launch—pending\n\nShe said “Read /tmp/a—b before retrying.”, then stopped.\nMy thought, check first."
        let result = OutputStyle.generated(input, preserving: source)
        #expect(result == expected)
        #expect(OutputStyle.generated(result, preserving: source) == result)
    }

    @Test func spacingIsNormalizedEvenWithoutDashes() {
        #expect(OutputStyle.cleanedTranscript("hello  world .next  line ,please")
            == "hello world. next line, please")
        #expect(OutputStyle.cleanedTranscript("cost is 3.30 slowly") == "cost is 3.30 slowly")
    }

    @Test func cleanEndsQuestionsWithQuestionMarks() {
        #expect(VoiceDNAEngine.clean("what time is the meeting tomorrow")
            == "What time is the meeting tomorrow?")
        #expect(VoiceDNAEngine.clean("can we move our chai catch-up to 5")
            == "Can we move our chai catch-up to 5?")
        #expect(VoiceDNAEngine.clean("kya tum kal aaoge") == "Kya tum kal aaoge?")
        #expect(VoiceDNAEngine.clean("send the notes after the call")
            == "Send the notes after the call.")
        #expect(VoiceDNAEngine.clean("already a question?") == "Already a question?")
    }

    @Test func spokenPunctuationCuesBecomePunctuation() {
        #expect(OutputStyle.cleanedTranscript("send this open bracket urgent close bracket question mark new line next point")
            == "send this (urgent)?\nnext point")
        #expect(OutputStyle.cleanedTranscript("we waited a long period of time")
            == "we waited a long period of time")
    }

    @Test func verbatimKeepsOriginalPunctuationAndTechnicalText() async {
        let source = "um ‘launch—pending’ in plan—draft.md; run `echo a—b` at https://host/a—b."
        #expect(await VoiceDNAEngine.process(raw: source, mode: .verbatim) == source)
        #expect(OutputStyle.generated("New—wording.") == "New, wording.")
    }
}
