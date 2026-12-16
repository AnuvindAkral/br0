import Foundation
import Testing
@testable import VoiceForge

@Suite struct MeetingPromptTests {
    private let start = Date(timeIntervalSinceReferenceDate: 900_000_000)

    @Test func dueWindowIsBoundedAndOnlySuccessfulPresentationConsumesIt() throws {
        let meeting = meeting()
        var schedule = MeetingPromptSchedule()
        #expect(schedule.due(in: [meeting], now: start.addingTimeInterval(-61), enabled: true) == nil)
        #expect(schedule.due(in: [meeting], now: start, enabled: false) == nil)
        #expect(schedule.due(in: [meeting], now: start, enabled: true, canPresent: false) == nil)
        let candidate = try #require(schedule.due(in: [meeting], now: start, enabled: true))
        schedule.markPresented(candidate, now: start)
        #expect(schedule.due(in: [meeting], now: start.addingTimeInterval(1), enabled: true) == nil)
        let restored = try JSONDecoder().decode(MeetingPromptSchedule.self, from: JSONEncoder().encode(schedule))
        #expect(restored.due(in: [meeting], now: start.addingTimeInterval(2), enabled: true) == nil)
        #expect(MeetingPromptSchedule().due(in: [meeting], now: start.addingTimeInterval(300), enabled: true) == nil)
    }

    @Test func changedInviteInvalidatesTheOldDecisionAndRecurringDateIsDistinct() throws {
        let original = meeting()
        let candidate = try #require(MeetingPromptCandidate(meeting: original))
        let changed = meeting(title: "Changed invite", link: "https://meet.google.com/xyz-abcd-efg")
        #expect(!candidate.isCurrent(in: [changed], now: start))
        #expect(!candidate.isCurrent(in: [], now: start))
        #expect(candidate.isCurrent(in: [original], now: start))
        #expect(!candidate.isCurrent(in: [original], now: original.end))
        var schedule = MeetingPromptSchedule()
        schedule.markPresented(candidate, now: start)
        #expect(schedule.due(in: [changed], now: start, enabled: true) != nil)
        let tomorrow = meeting(at: start.addingTimeInterval(86_400))
        #expect(schedule.due(in: [tomorrow], now: tomorrow.start, enabled: true) != nil)
    }

    @Test func snoozeRequiresAnExplicitRetryAndStaysWithinTheDueWindow() throws {
        let meeting = meeting()
        var schedule = MeetingPromptSchedule()
        let candidate = try #require(schedule.due(in: [meeting], now: start, enabled: true))
        schedule.markPresented(candidate, now: start)
        schedule.snooze(candidate, now: start)
        #expect(schedule.due(in: [meeting], now: start.addingTimeInterval(59), enabled: true) == nil)
        let again = try #require(schedule.due(in: [meeting], now: start.addingTimeInterval(60), enabled: true))
        schedule.markPresented(again, now: start.addingTimeInterval(60))
        #expect(schedule.due(in: [meeting], now: start.addingTimeInterval(61), enabled: true) == nil)
        #expect(!candidate.isCurrent(in: [meeting], now: .distantFuture))
    }

    private func meeting(title: String = "Weekly chat", link: String = "https://meet.google.com/abc-defg-hij",
                         at date: Date? = nil) -> ScheduledMeeting {
        let date = date ?? start
        return ScheduledMeeting(eventID: "series", title: title, start: date,
            end: date.addingTimeInterval(1_800), joinURL: URL(string: link), provider: .googleMeet)
    }
}
