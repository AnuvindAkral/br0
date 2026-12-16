import Foundation
import Darwin

enum MeetingProvider: String, Codable, Sendable {
    case zoom, googleMeet, teams, whatsApp, calendar

    var displayName: String {
        switch self {
        case .zoom: "Zoom"
        case .googleMeet: "Google Meet"
        case .teams: "Microsoft Teams"
        case .whatsApp: "WhatsApp"
        case .calendar: "Calendar"
        }
    }
}

struct ScheduledMeeting: Identifiable, Codable, Equatable, Sendable {
    let eventID: String
    let title: String
    let start: Date
    let end: Date
    let joinURL: URL?
    let provider: MeetingProvider

    // A recurring series can share an event identifier; each occurrence stays distinct.
    var id: String { "\(eventID)|\(start.timeIntervalSinceReferenceDate)" }

    func notchJoinLink(now: Date) -> MeetingJoinLink? {
        guard start <= now.addingTimeInterval(15 * 60), end > now, end > start,
              let joinURL, let link = MeetingJoinLink.validated(joinURL), link.provider == provider else { return nil }
        return link
    }

    static func upcoming(_ meetings: [ScheduledMeeting], now: Date) -> [ScheduledMeeting] {
        let horizon = now.addingTimeInterval(24 * 60 * 60)
        var seen = Set<String>()
        return meetings.filter { $0.start < horizon && $0.end > now && $0.end > $0.start }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
            .filter { seen.insert($0.id).inserted }
    }
}

struct MeetingJoinLink: Equatable, Sendable {
    let url: URL
    let provider: MeetingProvider

    static func validated(_ url: URL) -> MeetingJoinLink? {
        guard url.absoluteString.utf8.count <= 4096,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443,
              let host = parts.host?.lowercased(), !host.hasSuffix("."),
              !parts.percentEncodedPath.lowercased().contains("%2f"),
              !parts.percentEncodedPath.lowercased().contains("%5c"),
              !parts.path.contains("\\") else { return nil }
        let segments = parts.path.split(separator: "/").map(String.init)
        guard !segments.contains("."), !segments.contains("..") else { return nil }
        let provider: MeetingProvider
        if host == "zoom.us" || host.hasSuffix(".zoom.us") {
            guard segments.count == 2, ["j", "my"].contains(segments[0]),
                  segments[1].range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return nil }
            provider = .zoom
        } else if host == "meet.google.com" {
            guard (segments.count == 1 && segments[0].range(of: "^[a-z]{3}-[a-z]{4}-[a-z]{3}$", options: .regularExpression) != nil)
                    || (segments.count == 2 && segments[0] == "lookup" && !segments[1].isEmpty) else { return nil }
            provider = .googleMeet
        } else if host == "teams.microsoft.com" || host == "teams.live.com" {
            guard (segments.count >= 3 && segments[0] == "l" && segments[1] == "meetup-join")
                    || (segments.count == 2 && segments[0] == "meet") else { return nil }
            provider = .teams
        } else if host == "call.whatsapp.com" {
            guard segments.count == 2, ["video", "voice"].contains(segments[0]) else { return nil }
            provider = .whatsApp
        } else {
            return nil
        }
        return MeetingJoinLink(url: url, provider: provider)
    }

    static func first(in texts: [String]) -> MeetingJoinLink? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.prefix(3) {
            let bounded = String(text.prefix(16_384))
            let range = NSRange(bounded.startIndex..<bounded.endIndex, in: bounded)
            for match in detector.matches(in: bounded, range: range).prefix(16) {
                if let url = match.url, let link = validated(url) { return link }
            }
        }
        return nil
    }
}

enum MeetingScheduleError: LocalizedError {
    case invalidMeeting, alreadyConsumed, tooManyPlans, invalidStore, couldNotSave

    var errorDescription: String? {
        switch self {
        case .invalidMeeting: "Choose a current calendar event with valid times and a supported meeting link."
        case .alreadyConsumed: "This meeting has already started or expired. It will not start again automatically."
        case .tooManyPlans: "You can arm up to 50 meetings at a time."
        case .invalidStore: "The local meeting schedule could not be read. No automatic capture was enabled."
        case .couldNotSave: "The local meeting schedule could not be saved. No new automatic capture was started."
        }
    }
}

// This store makes decisions only. The caller opens links, obtains consent and owns audio capture.
struct MeetingSchedule {
    static let startGrace: TimeInterval = 120
    static let maximumCaptureDuration: TimeInterval = 3 * 60 * 60
    static let maximumPlans = 50
    private static let maximumStoreBytes = 512 * 1024

    struct Consent: Codable, Equatable, Sendable {
        enum Source: String, Codable, Sendable { case macAudio, bothSources }
        let participantsConsentConfirmed: Bool
        let source: Source
        let openMeetingLink: Bool
        let confirmedAt: Date
    }

    struct Plan: Identifiable, Codable, Equatable, Sendable {
        enum State: String, Codable, Sendable { case armed, needsConfirmation, consumed, cancelled, expired }
        let meeting: ScheduledMeeting
        let consent: Consent
        var state: State
        var id: String { meeting.id }
    }

    struct StartRequest: Equatable, Sendable {
        let meeting: ScheduledMeeting
        let consent: Consent
        let ownershipToken: UUID
    }

    struct StopRequest: Equatable, Sendable {
        enum Reason: String, Sendable { case ended, cancelled, disabled }
        let ownershipToken: UUID
        let reason: Reason
    }

    enum Decision: Equatable, Sendable {
        case start(StartRequest)
        case stop(StopRequest)
    }

    private struct Document: Codable {
        let version: Int
        let plans: [Plan]
    }

    private struct ActiveCapture {
        let meeting: ScheduledMeeting
        let ownershipToken: UUID
        var stopAt: Date
        var stopRequested = false
    }

    let fileURL: URL
    private(set) var plans: [Plan] = []
    private(set) var isEnabled = true
    private var active: ActiveCapture?
    var activeOwnershipToken: UUID? { active?.ownershipToken }
    var activeMeeting: ScheduledMeeting? { active?.meeting }
    var armedMeetings: [ScheduledMeeting] { plans.filter { $0.state == .armed }.map(\.meeting) }
    var armedIDs: Set<String> { Set(armedMeetings.map(\.id)) }

    init(fileURL: URL) throws {
        self.fileURL = fileURL
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
            guard size <= Self.maximumStoreBytes else { throw MeetingScheduleError.invalidStore }
            let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: fileURL))
            guard document.version == 1, document.plans.count <= Self.maximumPlans,
                  Set(document.plans.map(\.id)).count == document.plans.count,
                  document.plans.allSatisfy({ Self.valid($0.meeting) && $0.consent.participantsConsentConfirmed && $0.consent.confirmedAt.timeIntervalSinceReferenceDate.isFinite }) else { throw MeetingScheduleError.invalidStore }
            // A launch never resumes a recording or silently reactivates calendar consent.
            plans = document.plans.map {
                var plan = $0
                if plan.state == .armed { plan.state = .needsConfirmation }
                return plan
            }
        } catch {
            throw MeetingScheduleError.invalidStore
        }
    }

    mutating func arm(_ meeting: ScheduledMeeting, now: Date, consent: Consent) throws {
        guard Self.valid(meeting), meeting.end > now,
              consent.participantsConsentConfirmed, consent.confirmedAt.timeIntervalSinceReferenceDate.isFinite,
              abs(consent.confirmedAt.timeIntervalSince(now)) <= Self.startGrace,
              meeting.start >= now.addingTimeInterval(-Self.startGrace),
              meeting.start < now.addingTimeInterval(24 * 60 * 60) else { throw MeetingScheduleError.invalidMeeting }
        if let previous = plans.first(where: { $0.id == meeting.id }),
           [.consumed, .expired].contains(previous.state) { throw MeetingScheduleError.alreadyConsumed }
        var updated = plans.filter { $0.meeting.end > now || $0.id == active?.meeting.id }
        updated.removeAll { $0.id == meeting.id }
        guard updated.count < Self.maximumPlans else { throw MeetingScheduleError.tooManyPlans }
        updated.append(Plan(meeting: meeting, consent: consent, state: .armed))
        try commit(updated)
    }

    mutating func cancel(meetingID: String) throws {
        var updated = plans
        guard let index = updated.firstIndex(where: { $0.id == meetingID }) else { return }
        // Keep the consumed identity until its end, so cancellation cannot cause a second start.
        if updated[index].state != .consumed { updated[index].state = .cancelled }
        try commit(updated)
        if active?.meeting.id == meetingID { cancelledActiveID = meetingID }
    }

    private var cancelledActiveID: String?

    mutating func setEnabled(_ enabled: Bool) { isEnabled = enabled }

    // Call only with a successful, permitted calendar snapshot; missing events invalidate their plans.
    mutating func reconcile(availableMeetings: [ScheduledMeeting]) throws {
        let available = Dictionary(availableMeetings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var updated = plans
        for index in updated.indices where updated[index].state == .armed {
            if let current = available[updated[index].id] {
                if current != updated[index].meeting { updated[index].state = .needsConfirmation }
            } else {
                updated[index].state = .cancelled
            }
        }
        if updated != plans { try commit(updated) }
        if let active {
            if let current = available[active.meeting.id], Self.valid(current) {
                self.active?.stopAt = min(active.stopAt, current.end)
            } else {
                cancelledActiveID = active.meeting.id
            }
        }
    }

    mutating func nextDecision(now: Date, captureAvailable: Bool) throws -> Decision? {
        if let current = active {
            guard !current.stopRequested else { return nil }
            let reason: StopRequest.Reason?
            if !isEnabled { reason = .disabled }
            else if cancelledActiveID == current.meeting.id { reason = .cancelled }
            else if now >= current.stopAt { reason = .ended }
            else { reason = nil }
            if let reason {
                active?.stopRequested = true
                return .stop(StopRequest(ownershipToken: current.ownershipToken, reason: reason))
            }
            return nil
        }
        guard isEnabled else { return nil }
        var updated = plans
        for index in updated.indices where updated[index].state == .armed {
            let meeting = updated[index].meeting
            if now > meeting.start.addingTimeInterval(Self.startGrace) || now >= meeting.end {
                updated[index].state = .expired
            }
        }
        let index = captureAvailable ? updated.indices.filter {
            updated[$0].state == .armed && updated[$0].meeting.start <= now
        }.min(by: { updated[$0].meeting.start < updated[$1].meeting.start }) : nil
        guard let index else {
            if updated != plans { try commit(updated) }
            return nil
        }
        let meeting = updated[index].meeting
        updated[index].state = .consumed
        // Durable consumption happens before the caller receives permission to start anything.
        try commit(updated)
        let token = UUID()
        active = ActiveCapture(meeting: meeting, ownershipToken: token,
                               stopAt: min(meeting.end, meeting.start.addingTimeInterval(Self.maximumCaptureDuration)))
        cancelledActiveID = nil
        return .start(StartRequest(meeting: meeting, consent: updated[index].consent, ownershipToken: token))
    }

    @discardableResult mutating func captureEnded(ownershipToken: UUID) -> Bool {
        guard active?.ownershipToken == ownershipToken else { return false }
        active = nil
        cancelledActiveID = nil
        return true
    }

    private static func valid(_ meeting: ScheduledMeeting) -> Bool {
        guard !meeting.eventID.isEmpty, meeting.eventID.utf8.count <= 1024,
              meeting.title.utf8.count <= 2048,
              meeting.start.timeIntervalSinceReferenceDate.isFinite,
              meeting.end.timeIntervalSinceReferenceDate.isFinite,
              meeting.end > meeting.start else { return false }
        if let url = meeting.joinURL {
            return MeetingJoinLink.validated(url)?.provider == meeting.provider
        }
        return meeting.provider == .calendar
    }

    private mutating func commit(_ updated: [Plan]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(version: 1, plans: updated))
        guard data.count <= Self.maximumStoreBytes else { throw MeetingScheduleError.tooManyPlans }
        let parent = fileURL.deletingLastPathComponent()
        let temporary = parent.appendingPathComponent(".meeting-schedule-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                throw MeetingScheduleError.couldNotSave
            }
            let handle = try FileHandle(forWritingTo: temporary)
            defer { try? handle.close() }
            try handle.synchronize()
            guard rename(temporary.path, fileURL.path) == 0 else { throw MeetingScheduleError.couldNotSave }
        } catch {
            throw MeetingScheduleError.couldNotSave
        }
        plans = updated
    }
}
