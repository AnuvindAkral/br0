import AppKit
import ApplicationServices

enum Player: String, CaseIterable, Sendable {
    case music = "Music", spotify = "Spotify"

    var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
    var suite: String { self == .music ? "hook" : "spfy" }
}

enum Transport: String, Sendable {
    case previous = "Prev", playPause = "PlPs", next = "Next"
}

struct Track: Equatable, Sendable {
    let title: String
    let artist: String
    let playing: Bool
}

enum PlaybackIssue: Error {
    case notRunning, connect, denied, unavailable

    var message: String {
        switch self {
        case .notRunning: "Open the player, then retry"
        case .connect: "Connect to control playback"
        case .denied: "Check macOS Automation settings"
        case .unavailable: "Player didn’t respond"
        }
    }
}

// Use the players' scripting dictionaries, as in br0's NotchMedia. Address
// only an already running PID. No helper process, private framework or launch.
struct PlaybackRequest: Sendable {
    enum Intent: Equatable, Sendable {
        case connect, refresh, command(Transport)
    }
    let player: Player
    let intent: Intent

    init?(_ intent: Intent, selected: Player?, expanded: Bool) {
        guard let selected, expanded || intent != .refresh else { return nil }
        self.player = selected
        self.intent = intent
    }

    var mayPrompt: Bool { intent == .connect }

    @MainActor
    func perform() async throws -> Track {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID)
            .first(where: { !$0.isTerminated }) else { throw PlaybackIssue.notRunning }
        let pid = app.processIdentifier
        let worker = Task.detached(priority: .utility) {
            let target = NSAppleEventDescriptor(processIdentifier: pid)
            try checkPermission(target, "core", "getd", ask: mayPrompt)
            if case let .command(command) = intent {
                try checkPermission(target, player.suite, command.rawValue, ask: false)
                _ = try send(target, player.suite, command.rawValue)
                try await Task.sleep(for: .milliseconds(180))
            }
            guard let state = try send(target, "core", "getd", property("pPlS")) else {
                throw PlaybackIssue.unavailable
            }
            let track = try property("pTrk")
            func text(_ key: String) -> String {
                let value = try? send(target, "core", "getd", property(key, of: track))
                return String((value?.stringValue ?? "").prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return Track(title: text("pnam"), artist: text("pArt"), playing: state.enumCodeValue == code("kPSP"))
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }

    private func checkPermission(_ target: NSAppleEventDescriptor, _ suite: String, _ id: String, ask: Bool) throws {
        try Task.checkCancellation()
        guard let descriptor = target.aeDesc else { throw PlaybackIssue.unavailable }
        switch AEDeterminePermissionToAutomateTarget(descriptor, code(suite), code(id), ask) {
        case noErr: return
        case OSStatus(errAEEventWouldRequireUserConsent): throw PlaybackIssue.connect
        case OSStatus(errAEEventNotPermitted): throw PlaybackIssue.denied
        default: throw PlaybackIssue.unavailable
        }
    }

    private func send(_ target: NSAppleEventDescriptor, _ suite: String, _ id: String,
                      _ object: NSAppleEventDescriptor? = nil) throws -> NSAppleEventDescriptor? {
        try Task.checkCancellation()
        let event = NSAppleEventDescriptor(eventClass: code(suite), eventID: code(id), targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: AEKeyword(keyDirectObject)) }
        let noPrompt = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        let reply = try event.sendEvent(options: [.waitForReply, .neverInteract, noPrompt], timeout: 2)
        if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), error.int32Value != 0 {
            throw PlaybackIssue.unavailable
        }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
    }

    private func property(_ name: String, of object: NSAppleEventDescriptor = .null()) throws -> NSAppleEventDescriptor {
        let key = NSAppleEventDescriptor(typeCode: code(name))
        guard var property = key.aeDesc?.pointee, var container = object.aeDesc?.pointee else {
            throw PlaybackIssue.unavailable
        }
        var result = AEDesc()
        guard CreateObjSpecifier(code("prop"), &container, code("prop"), &property, false, &result) == noErr else {
            throw PlaybackIssue.unavailable
        }
        return NSAppleEventDescriptor(aeDescNoCopy: &result)
    }

    private func code(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }
}
