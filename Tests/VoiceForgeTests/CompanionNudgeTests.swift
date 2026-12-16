import Foundation
import Testing
@testable import VoiceForge

@Suite struct CompanionNudgeTests {
    private func input(now: Date) -> CompanionNudgeEngine.Input {
        CompanionNudgeEngine.Input(now: now)
    }

    @Test func meetingSoonSuggestsRecording() {
        var value = input(now: Date(timeIntervalSince1970: 1_000_000))
        value.nextMeetingTitle = "Design review"
        value.nextMeetingStart = value.now.addingTimeInterval(10 * 60)
        value.nextMeetingRevision = "rev-1"
        let nudge = CompanionNudgeEngine.evaluate(value)
        #expect(nudge?.id == "meeting-soon")
        #expect(nudge?.revision == "rev-1")
        #expect(nudge?.actionKind == .recordMeeting)
        #expect(nudge?.message.contains("Design review") == true)
    }

    @Test func meetingSoonNeedsRevision() {
        var value = input(now: Date(timeIntervalSince1970: 1_000_000))
        value.nextMeetingStart = value.now.addingTimeInterval(5 * 60)
        #expect(CompanionNudgeEngine.evaluate(value) == nil)
    }

    @Test func meetingWindowIsInclusiveAt15Minutes() {
        var value = input(now: Date(timeIntervalSince1970: 1_000_000))
        value.nextMeetingRevision = "rev-1"
        value.nextMeetingStart = value.now.addingTimeInterval(900)
        #expect(CompanionNudgeEngine.evaluate(value)?.id == "meeting-soon")
        value.nextMeetingStart = value.now.addingTimeInterval(901)
        #expect(CompanionNudgeEngine.evaluate(value) == nil)
    }

    @Test func armedMeetingDoesNotNudge() {
        var value = input(now: Date(timeIntervalSince1970: 1_000_000))
        value.nextMeetingStart = value.now.addingTimeInterval(5 * 60)
        value.nextMeetingRevision = "rev-1"
        value.nextMeetingArmed = true
        #expect(CompanionNudgeEngine.evaluate(value) == nil)
    }

    @Test func quietHoursSuppressEverything() {
        var value = input(now: makeDate(hour: 23))
        value.nextMeetingStart = value.now.addingTimeInterval(5 * 60)
        value.nextMeetingRevision = "rev-1"
        value.overdueFollowUpCount = 3
        value.morningBriefShownToday = true
        #expect(CompanionNudgeEngine.evaluate(value) == nil)
    }

    @Test func overdueFollowUpsNudgeAfterMorningBrief() {
        var value = input(now: makeDate(hour: 10))
        value.overdueFollowUpCount = 2
        value.morningBriefShownToday = true
        let nudge = CompanionNudgeEngine.evaluate(value)
        #expect(nudge?.id == "followups-overdue")
        #expect(nudge?.message.contains("2 follow-ups") == true)
    }

    @Test func dismissedNudgeStaysDismissed() {
        var value = input(now: makeDate(hour: 10))
        value.overdueFollowUpCount = 1
        value.morningBriefShownToday = true
        value.dismissedIDs = ["followups-overdue"]
        #expect(CompanionNudgeEngine.evaluate(value) == nil)
    }

    @Test func nothingDueNoNudge() {
        let value = input(now: makeDate(hour: 10))
        #expect(CompanionNudgeEngine.evaluate(value) == nil)
    }

    private func makeDate(hour: Int) -> Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = hour
        comps.minute = 0
        return Calendar.current.date(from: comps) ?? Date()
    }
}

@Suite struct SuggestionScheduleTests {
    @Test func presentedRevisionIsNotDueAgain() {
        var schedule = SuggestionSchedule()
        let now = Date(timeIntervalSince1970: 1_000_000)
        let expires = now.addingTimeInterval(600)
        schedule.markPresented(id: "meeting-soon", revision: "rev-1", expires: expires, now: now)
        #expect(!schedule.isDue(id: "meeting-soon", revision: "rev-1", now: now.addingTimeInterval(60)))
        #expect(schedule.isDue(id: "meeting-soon", revision: "rev-2", now: now.addingTimeInterval(60)))
        #expect(schedule.isDue(id: "meeting-soon", revision: "rev-1", now: expires.addingTimeInterval(1)))
    }

    @Test func snoozeBecomesDueAfterRetry() {
        var schedule = SuggestionSchedule()
        let now = Date(timeIntervalSince1970: 1_000_000)
        let expires = now.addingTimeInterval(900)
        schedule.snooze(id: "meeting-soon", revision: "rev-1", seconds: 300, expires: expires, now: now)
        #expect(!schedule.isDue(id: "meeting-soon", revision: "rev-1", now: now.addingTimeInterval(60)))
        #expect(schedule.isDue(id: "meeting-soon", revision: "rev-1", now: now.addingTimeInterval(301)))
    }

    @Test func dismissSuppressesUntilMeetingEnd() {
        var schedule = SuggestionSchedule()
        let now = Date(timeIntervalSince1970: 1_000_000)
        let end = now.addingTimeInterval(1800)
        schedule.dismiss(id: "meeting-soon", revision: "rev-1", until: end, now: now)
        #expect(!schedule.isDue(id: "meeting-soon", revision: "rev-1", now: now.addingTimeInterval(900)))
    }

    @Test func codableRoundTripAndCap() throws {
        var schedule = SuggestionSchedule()
        let now = Date(timeIntervalSince1970: 1_000_000)
        for index in 0..<140 {
            schedule.markPresented(id: "id-\(index)", revision: "r", expires: now.addingTimeInterval(Double(index + 1) * 60), now: now)
        }
        let data = try JSONEncoder().encode(schedule)
        let decoded = try JSONDecoder().decode(SuggestionSchedule.self, from: data)
        #expect(decoded == schedule)
        #expect(decoded.receipts.count <= 128)
    }
}
