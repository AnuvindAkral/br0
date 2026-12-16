import Foundation

/// Pure deterministic policy: when BR0-initiated messaging prompts, sounds,
/// notifications, and auto-watch stay off. Explicit user dictation is separate.
enum MessagingSuppressionPolicy {
    enum Reason: String, Equatable, Sendable {
        case captureBusy
        case calendarMeeting
        case quietHours
        case voiceConversation
    }

    struct Input: Equatable {
        var isCapturing: Bool = false
        var calendarBusy: Bool = false
        var now: Date
        var quietHours: CompanionNudgeEngine.QuietHours = .night
        var voiceConversationActive: Bool = false
    }

    static func suppression(_ input: Input, calendar: Calendar = .current) -> Reason? {
        if input.isCapturing { return .captureBusy }
        if input.calendarBusy { return .calendarMeeting }
        let hour = calendar.component(.hour, from: input.now)
        if input.quietHours.contains(hour) { return .quietHours }
        if input.voiceConversationActive { return .voiceConversation }
        return nil
    }

    static func isSuppressed(_ input: Input, calendar: Calendar = .current) -> Bool {
        suppression(input, calendar: calendar) != nil
    }

    /// A calendar meeting suppresses when it is running now or starts within 2 minutes.
    static func isCalendarBusy(meetings: [ScheduledMeeting], now: Date) -> Bool {
        meetings.contains { meeting in
            guard meeting.end > meeting.start else { return false }
            if meeting.start <= now && meeting.end > now { return true }
            let secondsUntilStart = meeting.start.timeIntervalSince(now)
            return secondsUntilStart >= 0 && secondsUntilStart <= 120
        }
    }
}
