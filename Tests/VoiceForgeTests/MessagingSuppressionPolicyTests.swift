import Foundation
import Testing
@testable import VoiceForge

@Suite struct MessagingSuppressionPolicyTests {
    private func date(hour: Int, minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: hour, minute: minute))!
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    @Test func noSuppressionDuringDaytimeWhenIdle() {
        let input = MessagingSuppressionPolicy.Input(now: date(hour: 14))
        #expect(MessagingSuppressionPolicy.suppression(input, calendar: utc) == nil)
        #expect(!MessagingSuppressionPolicy.isSuppressed(input, calendar: utc))
    }

    @Test func captureBusySuppresses() {
        let input = MessagingSuppressionPolicy.Input(isCapturing: true, now: date(hour: 14))
        #expect(MessagingSuppressionPolicy.suppression(input, calendar: utc) == .captureBusy)
    }

    @Test func calendarMeetingSuppresses() {
        let input = MessagingSuppressionPolicy.Input(calendarBusy: true, now: date(hour: 14))
        #expect(MessagingSuppressionPolicy.suppression(input, calendar: utc) == .calendarMeeting)
    }

    @Test func quietHoursSuppressFrom21ToBefore8() {
        #expect(MessagingSuppressionPolicy.suppression(.init(now: date(hour: 21)), calendar: utc) == .quietHours)
        #expect(MessagingSuppressionPolicy.suppression(.init(now: date(hour: 7, minute: 59)), calendar: utc) == .quietHours)
        #expect(MessagingSuppressionPolicy.suppression(.init(now: date(hour: 8)), calendar: utc) == nil)
        #expect(MessagingSuppressionPolicy.suppression(.init(now: date(hour: 20, minute: 59)), calendar: utc) == nil)
    }

    @Test func voiceConversationSuppresses() {
        let input = MessagingSuppressionPolicy.Input(now: date(hour: 14), voiceConversationActive: true)
        #expect(MessagingSuppressionPolicy.suppression(input, calendar: utc) == .voiceConversation)
    }

    @Test func captureBusyOutranksCalendarQuietHoursAndVoice() {
        let input = MessagingSuppressionPolicy.Input(isCapturing: true, calendarBusy: true,
                                                     now: date(hour: 22), voiceConversationActive: true)
        #expect(MessagingSuppressionPolicy.suppression(input, calendar: utc) == .captureBusy)
    }

    @Test func calendarOutranksQuietHoursAndVoice() {
        let input = MessagingSuppressionPolicy.Input(calendarBusy: true, now: date(hour: 22),
                                                     voiceConversationActive: true)
        #expect(MessagingSuppressionPolicy.suppression(input, calendar: utc) == .calendarMeeting)
    }

    @Test func suppressionStopsWhenRuleClears() {
        #expect(MessagingSuppressionPolicy.suppression(.init(isCapturing: false, calendarBusy: false, now: date(hour: 14), voiceConversationActive: false), calendar: utc) == nil)
    }

    @Test func calendarBusyDetectsRunningOrStartingWithinTwoMinutes() {
        let now = date(hour: 14)
        let running = ScheduledMeeting(eventID: "a", title: "Standup", start: now.addingTimeInterval(-600),
                                       end: now.addingTimeInterval(600), joinURL: nil, provider: .zoom)
        let soon = ScheduledMeeting(eventID: "b", title: "Review", start: now.addingTimeInterval(90),
                                    end: now.addingTimeInterval(1800), joinURL: nil, provider: .googleMeet)
        let later = ScheduledMeeting(eventID: "c", title: "Lunch", start: now.addingTimeInterval(150),
                                     end: now.addingTimeInterval(1800), joinURL: nil, provider: .calendar)
        let past = ScheduledMeeting(eventID: "d", title: "Old", start: now.addingTimeInterval(-3600),
                                    end: now.addingTimeInterval(-1800), joinURL: nil, provider: .calendar)
        #expect(MessagingSuppressionPolicy.isCalendarBusy(meetings: [running], now: now))
        #expect(MessagingSuppressionPolicy.isCalendarBusy(meetings: [soon], now: now))
        #expect(!MessagingSuppressionPolicy.isCalendarBusy(meetings: [later], now: now))
        #expect(!MessagingSuppressionPolicy.isCalendarBusy(meetings: [past], now: now))
        #expect(!MessagingSuppressionPolicy.isCalendarBusy(meetings: [], now: now))
    }
}
