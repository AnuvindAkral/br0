import AppKit
import ApplicationServices
import Foundation

enum NotchMediaPlayer: String, CaseIterable, Identifiable, Sendable {
    case off, system, music, spotify

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "Off"
        case .system: "All apps"
        case .music: "Music"
        case .spotify: "Spotify"
        }
    }
    var bundleID: String? {
        switch self {
        case .off, .system: nil
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    @MainActor var runningPID: pid_t? {
        // The system session is selected by macOS, not a hard-coded player PID.
        if self == .system { return 0 }
        guard let bundleID else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })?.processIdentifier
    }
}

enum NotchPlaybackCommand: Sendable {
    case previous, next, playPause, shuffle

    var eventID: String {
        switch self {
        case .previous: "Prev"
        case .next: "Next"
        case .playPause: "PlPs"
        case .shuffle: ""
        }
    }
}

struct NotchTrack: Equatable, Sendable {
    let title: String
    let artist: String
    let playing: Bool
    var sourceBundleID: String? = nil
    var canPlayPause = true
    var canNext = true
    var canPrevious = true
    var canShuffle = false
    var isShuffled = false
    var artworkData: Data? = nil

    // A published session can be controllable before it supplies track metadata.
    // Keep its missing title distinct from the status shown in the notch.
    var displayTitle: String {
        title.isEmpty ? (playing ? "Now Playing" : "Playback paused") : title
    }
}

enum NotchMedia {
    static func read(_ player: NotchMediaPlayer, pid: pid_t, connect: Bool, command: NotchPlaybackCommand?) async throws -> NotchTrack {
        guard player != .off else { throw PlaybackError.unavailable }
        if player == .system {
            return try await SystemMediaBridge.read(command: command)
        }
        let worker = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let target = NSAppleEventDescriptor(processIdentifier: pid)
            let getClass = code("core")
            let getID = code("getd")
            try checkPermission(target, eventClass: getClass, eventID: getID, connect: connect)
            if let command {
                try Task.checkCancellation()
                if command == .shuffle {
                    let shuffleProperty = try property(player == .music ? "pShE" : "pShu")
                    guard let current = boolean(try send(target, eventClass: getClass, eventID: getID, object: shuffleProperty)) else {
                        throw PlaybackError.unsupportedCommand
                    }
                    try checkPermission(target, eventClass: getClass, eventID: code("setd"), connect: false)
                    _ = try send(target, eventClass: getClass, eventID: code("setd"), object: shuffleProperty,
                                 data: NSAppleEventDescriptor(boolean: !current))
                } else {
                    let commandClass = code(player == .music ? "hook" : "spfy")
                    try checkPermission(target, eventClass: commandClass, eventID: code(command.eventID), connect: false)
                    _ = try send(target, eventClass: commandClass, eventID: code(command.eventID))
                }
            }
            let state = try send(target, eventClass: getClass, eventID: getID, object: property("pPlS"))
            guard let state else { throw PlaybackError.unavailable }
            let trackObject = try property("pTrk")
            let title = try? send(target, eventClass: getClass, eventID: getID, object: property("pnam", of: trackObject))
            let artist = try? send(target, eventClass: getClass, eventID: getID, object: property("pArt", of: trackObject))
            let shuffled = boolean(try? send(target, eventClass: getClass, eventID: getID,
                                             object: property(player == .music ? "pShE" : "pShu")))
            // Spotify's shipped sdef assigns pReE to both repeatEnabled and
            // shuffleEnabled. Use its unambiguous writable pShu state instead.
            // A player may still reject changing shuffle in a specific context.
            try Task.checkCancellation()
            return NotchTrack(title: String((title?.stringValue ?? "").prefix(200)),
                              artist: String((artist?.stringValue ?? "").prefix(200)),
                              playing: state.enumCodeValue == code("kPSP"), sourceBundleID: player.bundleID,
                              canShuffle: shuffled != nil, isShuffled: shuffled == true)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func checkPermission(_ target: NSAppleEventDescriptor, eventClass: AEEventClass, eventID: AEEventID, connect: Bool) throws {
        guard let descriptor = target.aeDesc else { throw PlaybackError.unavailable }
        switch AEDeterminePermissionToAutomateTarget(descriptor, eventClass, eventID, connect) {
        case noErr: return
        case OSStatus(errAEEventWouldRequireUserConsent): throw PlaybackError.connectRequired
        case OSStatus(errAEEventNotPermitted): throw PlaybackError.accessDenied
        default: throw PlaybackError.unavailable
        }
    }

    private static func send(_ target: NSAppleEventDescriptor, eventClass: AEEventClass, eventID: AEEventID,
                             object: NSAppleEventDescriptor? = nil, data: NSAppleEventDescriptor? = nil) throws -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID, targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: AEKeyword(keyDirectObject)) }
        if let data { event.setParam(data, forKeyword: AEKeyword(keyAEData)) }
        let noConsent = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        let reply = try event.sendEvent(options: [.waitForReply, .neverInteract, noConsent], timeout: 3)
        if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), error.int32Value != 0 {
            throw PlaybackError.unavailable
        }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
    }

    private static func property(_ name: String, of container: NSAppleEventDescriptor = .null()) throws -> NSAppleEventDescriptor {
        let identifier = NSAppleEventDescriptor(typeCode: code(name))
        guard let key = identifier.aeDesc, let base = container.aeDesc else { throw PlaybackError.unavailable }
        var keyValue = key.pointee
        var baseValue = base.pointee
        var specifier = AEDesc()
        guard CreateObjSpecifier(code("prop"), &baseValue, code("prop"), &keyValue, false, &specifier) == noErr else {
            throw PlaybackError.unavailable
        }
        return NSAppleEventDescriptor(aeDescNoCopy: &specifier)
    }

    private static func code(_ value: String) -> FourCharCode {
        value.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }

    private static func boolean(_ descriptor: NSAppleEventDescriptor?) -> Bool? {
        guard let descriptor, [code("bool"), code("true"), code("fals")].contains(descriptor.descriptorType) else { return nil }
        return descriptor.booleanValue
    }

    enum PlaybackError: LocalizedError {
        case connectRequired, accessDenied, unavailable, systemUnavailable, noSystemSession, unsupportedCommand
        var errorDescription: String? {
            switch self {
            case .connectRequired: "Connect playback in br0 Settings."
            case .accessDenied: "Allow the player in macOS Automation settings."
            case .unavailable: "Playback unavailable. Check the player."
            case .systemUnavailable: "System playback is unavailable. Try Music or Spotify in Settings."
            case .noSystemSession: "Play music or a video in an app that supports macOS Now Playing."
            case .unsupportedCommand: "This player does not report support for that control."
            }
        }
    }
}
