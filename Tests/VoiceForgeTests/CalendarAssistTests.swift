import Foundation
import Testing
@testable import VoiceForge

@Suite struct CalendarAssistTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func validatesInviteDestinationsAndPreservesRequiredQuery() throws {
        let samples: [(String, MeetingProvider)] = [
            ("https://acme.zoom.us/j/123456789?pwd=synthetic-passcode", .zoom),
            ("https://zoom.us/my/example", .zoom),
            ("https://meet.google.com/abc-defg-hij", .googleMeet),
            ("https://teams.microsoft.com/l/meetup-join/example/0?context=synthetic", .teams),
            ("https://teams.live.com/meet/123456789", .teams),
            ("https://call.whatsapp.com/video/example", .whatsApp)
        ]
        for (value, provider) in samples {
            let url = try #require(URL(string: value))
            let link = try #require(MeetingJoinLink.validated(url))
            #expect(link.provider == provider)
            #expect(link.url.absoluteString == value)
        }
        let extracted = try #require(MeetingJoinLink.first(in: [
            "Agenda https://example.com. Join at https://meet.google.com/abc-defg-hij afterward."
        ]))
        #expect(extracted.provider == .googleMeet)
    }

    @Test func rejectsLookalikeHostsCredentialsUnsupportedSchemesAndNonMeetingPaths() throws {
        for value in [
            "http://zoom.us/j/123", "https://zoom.us.evil.example/j/123",
            "https://notzoom.us/j/123", "https://user@zoom.us/j/123",
            "https://zoom.us:8443/j/123", "https://zoom.us/account/settings",
            "https://zoom.us/j%2f123", "https://meet.google.com.evil.example/abc-defg-hij",
            "https://teams.microsoft.com/login", "https://live.com/meet/123",
            "https://call.whatsapp.com/settings", "zoommtg://zoom.us/join?confno=123"
        ] {
            #expect(MeetingJoinLink.validated(try #require(URL(string: value))) == nil)
        }
        #expect(MeetingJoinLink.first(in: [String(repeating: "x", count: 17_000) + " https://meet.google.com/abc-defg-hij"]) == nil)
    }

    @Test func snapshotKeepsRecurringOccurrencesButDropsDuplicatesAndOutsideTheWindow() {
        let first = meeting(id: "series", start: now.addingTimeInterval(60))
        let next = meeting(id: "series", start: now.addingTimeInterval(3600))
        let ended = meeting(id: "ended", start: now.addingTimeInterval(-7200))
        let tomorrow = meeting(id: "tomorrow", start: now.addingTimeInterval(86400))
        let snapshot = ScheduledMeeting.upcoming([next, first, first, ended, tomorrow], now: now)
        #expect(snapshot.map(\.id) == [first.id, next.id])
    }

    @Test func notchOffersJoinOnlyJustBeforeAndDuringTheScheduledCall() throws {
        let url = try #require(URL(string: "https://meet.google.com/abc-defg-hij"))
        let event = ScheduledMeeting(eventID: "call", title: "Synthetic call", start: now.addingTimeInterval(15 * 60),
                                     end: now.addingTimeInterval(3600), joinURL: url, provider: .googleMeet)
        #expect(event.notchJoinLink(now: now.addingTimeInterval(-1)) == nil)
        #expect(event.notchJoinLink(now: now)?.url == url)
        #expect(event.notchJoinLink(now: event.start)?.provider == event.provider)
        #expect(event.notchJoinLink(now: event.end.addingTimeInterval(-1)) != nil)
        #expect(event.notchJoinLink(now: event.end) == nil)

        let offline = ScheduledMeeting(eventID: "offline", title: "Onsite", start: now, end: now.addingTimeInterval(1800),
                                       joinURL: nil, provider: .calendar)
        #expect(offline.notchJoinLink(now: now) == nil)

        let wrongProvider = ScheduledMeeting(eventID: "mismatch", title: "Call", start: now, end: now.addingTimeInterval(1800),
                                             joinURL: event.joinURL, provider: .whatsApp)
        #expect(wrongProvider.notchJoinLink(now: now) == nil)
    }

    @Test func consumesBeforeStartAndNeverResumesAfterRestart() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("schedule.json")
        var schedule = try MeetingSchedule(fileURL: path)
        let event = meeting(start: now)
        try schedule.arm(event, now: now, consent: consent())
        let request = try startRequest(schedule.nextDecision(now: now, captureAvailable: true))
        #expect(request.meeting == event)
        #expect(request.consent.source == .macAudio)
        #expect(try schedule.nextDecision(now: now, captureAvailable: true) == nil)
        let wrongTokenEnded = schedule.captureEnded(ownershipToken: UUID())
        #expect(!wrongTokenEnded)
        #expect(schedule.activeOwnershipToken == request.ownershipToken)

        var reopened = try MeetingSchedule(fileURL: path)
        #expect(reopened.activeOwnershipToken == nil)
        #expect(try reopened.nextDecision(now: now, captureAvailable: true) == nil)
        #expect(throws: MeetingScheduleError.self) { try reopened.arm(event, now: now, consent: consent()) }
        let ended = schedule.captureEnded(ownershipToken: request.ownershipToken)
        #expect(ended)
        #expect(try schedule.nextDecision(now: now, captureAvailable: true) == nil)
    }

    @Test func futurePlansRequireFreshConfirmationAfterRestart() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("schedule.json")
        let event = meeting(start: now.addingTimeInterval(60))
        var original = try MeetingSchedule(fileURL: path)
        try original.arm(event, now: now, consent: consent())
        var reopened = try MeetingSchedule(fileURL: path)
        #expect(reopened.plans.first?.state == .needsConfirmation)
        #expect(try reopened.nextDecision(now: event.start, captureAvailable: true) == nil)
        try reopened.arm(event, now: now, consent: consent())
        #expect(reopened.armedIDs == [event.id])
        #expect(try reopened.nextDecision(now: event.start, captureAvailable: true) != nil)
    }

    @Test func busyManualCaptureExpiresRatherThanStartingLate() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var schedule = try MeetingSchedule(fileURL: folder.appendingPathComponent("schedule.json"))
        try schedule.arm(meeting(start: now), now: now, consent: consent())
        #expect(try schedule.nextDecision(now: now, captureAvailable: false) == nil)
        #expect(try schedule.nextDecision(now: now.addingTimeInterval(121), captureAvailable: true) == nil)
        #expect(schedule.plans.first?.state == .expired)
        #expect(schedule.activeOwnershipToken == nil)
    }

    @Test func stoppingIsTokenScopedAndNeverControlsAManualCapture() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var schedule = try MeetingSchedule(fileURL: folder.appendingPathComponent("schedule.json"))
        schedule.setEnabled(false)
        #expect(try schedule.nextDecision(now: now, captureAvailable: false) == nil)
        schedule.setEnabled(true)
        let event = meeting(start: now, duration: 5 * 60 * 60)
        try schedule.arm(event, now: now, consent: consent())
        let start = try startRequest(schedule.nextDecision(now: now, captureAvailable: true))
        let stop = try stopRequest(schedule.nextDecision(now: now.addingTimeInterval(3 * 60 * 60), captureAvailable: false))
        #expect(stop.ownershipToken == start.ownershipToken)
        #expect(stop.reason == .ended)
        #expect(try schedule.nextDecision(now: event.end, captureAvailable: true) == nil)
        let ended = schedule.captureEnded(ownershipToken: stop.ownershipToken)
        #expect(ended)
        schedule.setEnabled(false)
        #expect(try schedule.nextDecision(now: event.end, captureAvailable: false) == nil)
    }

    @Test func cancelledCalendarEventOnlyStopsItsOwnedCapture() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var schedule = try MeetingSchedule(fileURL: folder.appendingPathComponent("schedule.json"))
        let event = meeting(start: now)
        try schedule.arm(event, now: now, consent: consent())
        let start = try startRequest(schedule.nextDecision(now: now, captureAvailable: true))
        try schedule.reconcile(availableMeetings: [])
        let stop = try stopRequest(schedule.nextDecision(now: now, captureAvailable: true))
        #expect(stop.reason == .cancelled)
        #expect(stop.ownershipToken == start.ownershipToken)
        let ended = schedule.captureEnded(ownershipToken: stop.ownershipToken)
        #expect(ended)
        #expect(try schedule.nextDecision(now: now, captureAvailable: true) == nil)
    }

    @Test func failedAtomicSaveDoesNotArmOrConsumeAnEvent() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("schedule.json")
        var schedule = try MeetingSchedule(fileURL: path)
        let event = meeting(start: now)
        try schedule.arm(event, now: now, consent: consent())
        let persisted = try Data(contentsOf: path)
        let backup = folder.appendingPathComponent("retained.json")
        try FileManager.default.moveItem(at: path, to: backup)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)

        #expect(throws: MeetingScheduleError.self) { _ = try schedule.nextDecision(now: now, captureAvailable: true) }
        #expect(schedule.plans.first?.state == .armed)
        #expect(schedule.activeOwnershipToken == nil)
        #expect(try Data(contentsOf: backup) == persisted)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["retained.json", "schedule.json"])
    }

    @Test func changedInvitesNeedConfirmationAndEarlierEndsShortenOnlyTheOwnedCapture() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var schedule = try MeetingSchedule(fileURL: folder.appendingPathComponent("schedule.json"))
        let event = meeting(start: now)
        try schedule.arm(event, now: now, consent: consent())
        let changed = ScheduledMeeting(eventID: event.eventID, title: "Changed invitation", start: event.start,
                                       end: event.end, joinURL: nil, provider: .calendar)
        try schedule.reconcile(availableMeetings: [changed])
        #expect(schedule.plans.first?.state == .needsConfirmation)
        #expect(try schedule.nextDecision(now: now, captureAvailable: true) == nil)
        try schedule.arm(changed, now: now, consent: consent())
        let start = try startRequest(schedule.nextDecision(now: now, captureAvailable: true))
        let shortened = ScheduledMeeting(eventID: event.eventID, title: changed.title, start: event.start,
                                         end: now.addingTimeInterval(30), joinURL: nil, provider: .calendar)
        try schedule.reconcile(availableMeetings: [shortened])
        let stop = try stopRequest(schedule.nextDecision(now: now.addingTimeInterval(30), captureAvailable: false))
        #expect(stop.ownershipToken == start.ownershipToken)
        #expect(stop.reason == .ended)
    }

    @Test func boundsPlansAndRequiresExplicitCurrentConsent() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var schedule = try MeetingSchedule(fileURL: folder.appendingPathComponent("schedule.json"))
        let denied = MeetingSchedule.Consent(participantsConsentConfirmed: false, source: .macAudio, openMeetingLink: true, confirmedAt: now)
        #expect(throws: MeetingScheduleError.self) { try schedule.arm(meeting(start: now), now: now, consent: denied) }
        for index in 0..<50 {
            try schedule.arm(meeting(id: "event-\(index)", start: now), now: now, consent: consent())
        }
        #expect(throws: MeetingScheduleError.self) { try schedule.arm(meeting(id: "extra", start: now), now: now, consent: consent()) }
        #expect(schedule.plans.count == 50)
        let permissions = try FileManager.default.attributesOfItem(atPath: schedule.fileURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
    }

    private func startRequest(_ decision: MeetingSchedule.Decision?) throws -> MeetingSchedule.StartRequest {
        let value = try #require(decision)
        guard case let .start(request) = value else {
            throw NSError(domain: "Saytuck.CalendarAssistTests", code: 1)
        }
        return request
    }

    private func stopRequest(_ decision: MeetingSchedule.Decision?) throws -> MeetingSchedule.StopRequest {
        let value = try #require(decision)
        guard case let .stop(request) = value else {
            throw NSError(domain: "Saytuck.CalendarAssistTests", code: 2)
        }
        return request
    }

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func consent() -> MeetingSchedule.Consent {
        .init(participantsConsentConfirmed: true, source: .macAudio, openMeetingLink: true, confirmedAt: now)
    }

    private func meeting(id: String = "event", start: Date, duration: TimeInterval = 3600) -> ScheduledMeeting {
        ScheduledMeeting(eventID: id, title: "Synthetic meeting", start: start,
                         end: start.addingTimeInterval(duration), joinURL: nil, provider: .calendar)
    }
}
