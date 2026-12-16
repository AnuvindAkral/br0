import Foundation

/// Deterministic proactive suggestions for the companion surface.
/// Pure logic: no timers, no UI, no calendar access. The caller supplies
/// consented local signals and renders at most one nudge at a time.
enum CompanionNudgeEngine {
    struct QuietHours: Equatable {
        var start: Int
        var end: Int
        static let night = QuietHours(start: 21, end: 8)

        func contains(_ hour: Int) -> Bool {
            start <= end ? (start..<end).contains(hour) : (hour >= start || hour < end)
        }
    }

    struct Input {
        var now: Date
        var nextMeetingTitle: String?
        var nextMeetingStart: Date?
        var nextMeetingRevision: String?
        var nextMeetingEndsAt: Date?
        var nextMeetingArmed: Bool = false
        var overdueFollowUpCount: Int = 0
        var morningBriefShownToday: Bool = false
        var dismissedIDs: Set<String> = []
        var quietHours: QuietHours = .night
    }

    enum ActionKind: Equatable {
        case recordMeeting
        case openFollowUps
    }

    struct Nudge: Equatable {
        var id: String
        var message: String
        var subjectID: String
        var revision: String
        var actionKind: ActionKind
    }

    static func evaluate(_ input: Input) -> Nudge? {
        let hour = Calendar.current.component(.hour, from: input.now)
        if isQuiet(hour: hour, quiet: input.quietHours) { return nil }

        if let start = input.nextMeetingStart, !input.nextMeetingArmed,
           let revision = input.nextMeetingRevision {
            let seconds = start.timeIntervalSince(input.now)
            if seconds >= 0 && seconds <= 900 {
                let id = "meeting-soon"
                if !input.dismissedIDs.contains(id) {
                    let minutes = max(1, min(15, Int(ceil(seconds / 60))))
                    let title = input.nextMeetingTitle ?? "Your meeting"
                    return Nudge(id: id,
                                 message: "\(title) starts in \(minutes) min. Want me to record it?",
                                 subjectID: id,
                                 revision: revision,
                                 actionKind: .recordMeeting)
                }
            }
        }

        if input.morningBriefShownToday && input.overdueFollowUpCount > 0 {
            let id = "followups-overdue"
            if !input.dismissedIDs.contains(id) {
                let count = input.overdueFollowUpCount
                let comps = Calendar.current.dateComponents([.year, .month, .day], from: input.now)
                let day = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
                return Nudge(id: id,
                             message: "\(count) follow-up\(count == 1 ? "" : "s") still open from earlier. One quick look?",
                             subjectID: id,
                             revision: day,
                             actionKind: .openFollowUps)
            }
        }

        return nil
    }

    static func isQuiet(hour: Int, quiet: QuietHours) -> Bool {
        quiet.contains(hour)
    }
}

/// Presentation receipts for proactive suggestions, mirroring
/// MeetingPromptSchedule: a receipt can only suppress its own revision.
struct SuggestionSchedule: Codable, Equatable {
    struct Receipt: Codable, Equatable {
        let revision: String
        let expires: Date
        let retryAfter: Date?
    }

    private(set) var receipts: [String: Receipt] = [:]

    func isDue(id: String, revision: String, now: Date) -> Bool {
        guard let receipt = receipts[id], receipt.revision == revision else { return true }
        if receipt.expires <= now { return true }
        if let retryAfter = receipt.retryAfter { return retryAfter <= now }
        return false
    }

    mutating func markPresented(id: String, revision: String, expires: Date, now: Date) {
        store(id: id, revision: revision, expires: expires, retryAfter: nil, now: now)
    }

    mutating func dismiss(id: String, revision: String, until: Date, now: Date) {
        store(id: id, revision: revision, expires: until, retryAfter: until, now: now)
    }

    mutating func snooze(id: String, revision: String, seconds: TimeInterval, expires: Date, now: Date) {
        store(id: id, revision: revision, expires: expires,
              retryAfter: min(expires, now.addingTimeInterval(seconds)), now: now)
    }

    private mutating func store(id: String, revision: String, expires: Date, retryAfter: Date?, now: Date) {
        receipts = receipts.filter { $0.value.expires > now }
        receipts[id] = Receipt(revision: revision, expires: expires, retryAfter: retryAfter)
        if receipts.count > 128 {
            let earliest = receipts.sorted { $0.value.expires < $1.value.expires }
                .prefix(receipts.count - 128).map(\.key)
            for key in earliest { receipts.removeValue(forKey: key) }
        }
    }
}
