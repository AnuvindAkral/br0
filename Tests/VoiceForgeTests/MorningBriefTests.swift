import Foundation
import Testing
@testable import VoiceForge

@Suite struct MorningBriefTests {
    @Test func morningWakeDoesNotRequireWaitingForTheBackupTime() throws {
        let local = try calendar("Asia/Kolkata")
        let now = try instant("2026-11-16T02:00:00Z")
        #expect(MorningBriefSchedule.shouldPresentOnMorningWake(now: now, enabled: true, lastShown: nil, calendar: local))
        #expect(!MorningBriefSchedule.shouldPresent(now: now, enabled: true, lastShown: nil, calendar: local))
        #expect(!MorningBriefSchedule.shouldPresentOnMorningWake(now: now, enabled: true, lastShown: now, calendar: local))
        #expect(!MorningBriefSchedule.shouldPresentOnMorningWake(now: now, enabled: false, lastShown: nil, calendar: local))
        #expect(!MorningBriefSchedule.shouldPresentOnMorningWake(now: now, enabled: true, lastShown: nil, canPresent: false, calendar: local))
        let evening = try instant("2026-11-16T14:00:00Z")
        #expect(!MorningBriefSchedule.shouldPresentOnMorningWake(now: evening, enabled: true, lastShown: nil, calendar: local))
    }

    @Test func receiptsUseTheLocalDayAcrossUTCBoundaries() throws {
        let losAngeles = try calendar("America/Los_Angeles")
        let localMorning = try instant("2026-11-16T17:30:00Z")
        let previousLocalNight = try instant("2026-11-16T07:59:00Z")
        #expect(MorningBriefSchedule.shouldPresent(now: localMorning, enabled: true,
            lastShown: previousLocalNight, calendar: losAngeles))

        let tokyo = try calendar("Asia/Tokyo")
        let tokyoMorning = try instant("2026-11-15T00:30:00Z")
        let sameLocalDay = try instant("2026-11-14T15:01:00Z")
        #expect(!MorningBriefSchedule.shouldPresent(now: tokyoMorning, enabled: true,
            lastShown: sameLocalDay, calendar: tokyo))
    }

    @Test func daylightSavingChangesStillAllowOneBriefPerLocalDay() throws {
        let localCalendar = try calendar("America/Los_Angeles")
        let changes = [
            (morning: "2026-03-08T16:00:00Z", previous: "2026-03-07T17:00:00Z"),
            (morning: "2026-11-01T17:00:00Z", previous: "2026-10-31T16:00:00Z"),
        ]
        for change in changes {
            let now = try instant(change.morning)
            let previousMorning = try instant(change.previous)
            #expect(MorningBriefSchedule.shouldPresent(now: now, enabled: true,
                lastShown: previousMorning, calendar: localCalendar))
            #expect(!MorningBriefSchedule.shouldPresent(now: now, enabled: true,
                lastShown: now, calendar: localCalendar))
        }
    }

    @Test func morningWindowStartsAtConfiguredTimeAndEndsAtNoon() throws {
        let localCalendar = try calendar("UTC")
        let beforeDefault = try instant("2026-11-16T08:59:00Z")
        #expect(!MorningBriefSchedule.shouldPresent(now: beforeDefault, enabled: true,
            lastShown: nil, calendar: localCalendar))
        let beforeCustom = try instant("2026-11-16T09:29:00Z")
        let atCustom = try instant("2026-11-16T09:30:00Z")
        #expect(!MorningBriefSchedule.shouldPresent(now: beforeCustom, enabled: true,
            hour: 9, minute: 30, lastShown: nil, calendar: localCalendar))
        #expect(MorningBriefSchedule.shouldPresent(now: atCustom, enabled: true,
            hour: 9, minute: 30, lastShown: nil, calendar: localCalendar))
        for time in ["2026-11-16T12:00:00Z", "2026-11-16T20:00:00Z"] {
            let now = try instant(time)
            #expect(!MorningBriefSchedule.shouldPresent(now: now, enabled: true,
                lastShown: nil, calendar: localCalendar))
        }
    }

    @Test func disabledOrBusyPresentationCanRetryWithoutConsumingTheDay() throws {
        let localCalendar = try calendar("UTC")
        let now = try instant("2026-11-16T09:15:00Z")
        #expect(!MorningBriefSchedule.shouldPresent(now: now, enabled: false,
            lastShown: nil, calendar: localCalendar))
        #expect(!MorningBriefSchedule.shouldPresent(now: now, enabled: true,
            lastShown: nil, canPresent: false, calendar: localCalendar))
        #expect(MorningBriefSchedule.shouldPresent(now: now, enabled: true,
            lastShown: nil, canPresent: true, calendar: localCalendar))
    }

    @Test func invalidScheduleComponentsNeverPresent() throws {
        let localCalendar = try calendar("UTC")
        let now = try instant("2026-11-16T10:00:00Z")
        for (hour, minute) in [(-1, 0), (24, 0), (9, -1), (9, 60)] {
            #expect(!MorningBriefSchedule.shouldPresent(now: now, enabled: true,
                hour: hour, minute: minute, lastShown: nil, calendar: localCalendar))
        }
    }

    private func instant(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }
}
