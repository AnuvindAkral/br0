import Foundation
import ImageIO

/// A small local bridge to the active macOS Now Playing session. The adapter
/// is built from pinned BSD source and runs only while taking a snapshot or
/// responding to an explicit playback action. It never captures audio.
enum SystemMediaBridge {
    static let maximumPayloadBytes = 6 * 1_024 * 1_024
    static let maximumMetadataBytes = 65_536

    static func read(command: NotchPlaybackCommand?) async throws -> NotchTrack {
        let worker = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let locations = try helperLocations()
            return try read(command: command) { arguments in
                try run(locations: locations, arguments: arguments)
            }
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    // Inject only the helper transport so regressions never control real media.
    static func read(command: NotchPlaybackCommand?,
                     waiting wait: (TimeInterval) throws -> Void = { Thread.sleep(forTimeInterval: $0) },
                     using run: ([String]) throws -> Data) throws -> NotchTrack {
        let initial = try snapshot(using: run)
        try Task.checkCancellation()
        guard let initial else { throw NotchMedia.PlaybackError.noSystemSession }
        guard let command else { return initial }
        let arguments = try commandArguments(command, track: initial)
        try Task.checkCancellation()
        _ = try run(arguments)
        try Task.checkCancellation()
        // Report the player's state, rather than optimistically inventing a
        // paused or shuffled state before the app acknowledges the command.
        guard var refreshed = try snapshot(using: run) else {
            throw NotchMedia.PlaybackError.noSystemSession
        }
        // Browser handlers can acknowledge dispatch before their state changes.
        // Retry observation only; never repeat a command or invent success.
        if command == .playPause {
            for _ in 0..<3 {
                guard refreshed.playing == initial.playing,
                      refreshed.sourceBundleID == initial.sourceBundleID else { break }
                try Task.checkCancellation()
                try wait(0.2)
                guard let next = try snapshot(using: run) else {
                    throw NotchMedia.PlaybackError.noSystemSession
                }
                refreshed = next
            }
        }
        try Task.checkCancellation()
        return refreshed
    }

    private static func snapshot(using run: ([String]) throws -> Data) throws -> NotchTrack? {
        do {
            return try decode(run(["get", "--allow-missing-title"]))
        } catch TransportError.outputTooLarge {
            // Large covers must not disable the player's metadata or controls.
            return try decode(run(["get", "--no-artwork", "--allow-missing-title"]))
        }
    }

    static func decode(_ data: Data) throws -> NotchTrack? {
        guard data.count <= maximumPayloadBytes else { throw NotchMedia.PlaybackError.systemUnavailable }
        let payload: Payload?
        do { payload = try JSONDecoder().decode(Payload?.self, from: data) }
        catch { throw NotchMedia.PlaybackError.systemUnavailable }
        guard let payload else { return nil }
        let title = (payload.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let source = nonempty(payload.parentApplicationBundleIdentifier) ?? nonempty(payload.bundleIdentifier)
        // The adapter requires a live PID, not a title or a bundle identifier.
        // Browser helpers may expose only their parent application identifier;
        // other genuine Now Playing clients may have a PID without a bundle.
        guard source != nil || payload.processIdentifier.map({ $0 > 0 }) == true else { return nil }
        let skip = payload.prohibitsSkip != true
        let shuffleMode = payload.shuffleMode.flatMap { (1...3).contains($0) ? $0 : nil }
        return NotchTrack(title: String(title.prefix(200)), artist: String((payload.artist ?? "").prefix(200)),
                          playing: payload.playing, sourceBundleID: source,
                          canPlayPause: true, canNext: skip, canPrevious: skip,
                          canShuffle: shuffleMode != nil, isShuffled: shuffleMode.map { $0 != 1 } ?? false,
                          artworkData: NotchMediaArtwork.thumbnail(base64: payload.artworkData?.encoded))
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func commandArguments(_ command: NotchPlaybackCommand, track: NotchTrack) throws -> [String] {
        switch command {
        case .playPause where track.canPlayPause: return ["send", track.playing ? "1" : "0"]
        case .next where track.canNext: return ["send", "4"]
        case .previous where track.canPrevious: return ["send", "5"]
        case .shuffle where track.canShuffle: return ["shuffle", track.isShuffled ? "1" : "3"]
        default: throw NotchMedia.PlaybackError.unsupportedCommand
        }
    }

    private struct Payload: Decodable {
        let processIdentifier: Int32?
        let bundleIdentifier: String?
        let parentApplicationBundleIdentifier: String?
        let playing: Bool
        let title: String?
        let artist: String?
        let prohibitsSkip: Bool?
        let shuffleMode: Int?
        let artworkData: ArtworkData?
    }

    // Artwork is optional; an unexpected artwork value cannot erase playback.
    private struct ArtworkData: Decodable {
        let encoded: String?
        init(from decoder: Decoder) throws {
            encoded = try? decoder.singleValueContainer().decode(String.self)
        }
    }

    enum TransportError: LocalizedError {
        case outputTooLarge
        var errorDescription: String? { NotchMedia.PlaybackError.systemUnavailable.errorDescription }
    }

    private struct Locations {
        let script: URL
        let framework: URL
    }

    private static func helperLocations() throws -> Locations {
        guard let resources = Bundle.main.resourceURL,
              let frameworks = Bundle.main.privateFrameworksURL else {
            throw NotchMedia.PlaybackError.systemUnavailable
        }
        let script = resources.appendingPathComponent("SystemMedia/mediaremote-adapter.pl")
        let framework = frameworks.appendingPathComponent("MediaRemoteAdapter.framework")
        guard FileManager.default.fileExists(atPath: script.path),
              FileManager.default.isExecutableFile(atPath: framework.appendingPathComponent("MediaRemoteAdapter").path) else {
            throw NotchMedia.PlaybackError.systemUnavailable
        }
        return Locations(script: script, framework: framework)
    }

    private static func run(locations: Locations, arguments: [String]) throws -> Data {
        let byteLimit = arguments.contains("--no-artwork") ? maximumMetadataBytes : maximumPayloadBytes
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [locations.script.path, locations.framework.path] + arguments
        // Do not inherit interpreter injection options or unrelated credentials.
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "en_US.UTF-8"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() }
        catch { throw NotchMedia.PlaybackError.systemUnavailable }

        let deadline = DispatchWorkItem {
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: deadline)
        defer {
            deadline.cancel()
            try? output.fileHandleForReading.close()
            // Every path reaps this specific helper. A failed read or rejected
            // payload must not leave an interpreter waiting in the background.
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        var bytes = Data()
        do {
            while let chunk = try output.fileHandleForReading.read(upToCount: 4_096), !chunk.isEmpty {
                try Task.checkCancellation()
                bytes.append(chunk)
                guard bytes.count <= byteLimit else {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    throw TransportError.outputTooLarge
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TransportError {
            throw error
        } catch {
            throw NotchMedia.PlaybackError.systemUnavailable
        }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw NotchMedia.PlaybackError.systemUnavailable
        }
        return bytes
    }
}

/// Only embedded image bytes from the publishing player enter this pipeline.
/// Normalize one small raster frame off the main actor; retain no disk cache.
enum NotchMediaArtwork {
    static let maximumImageBytes = 4 * 1_024 * 1_024
    static let maximumInputDimension = 8_192
    static let maximumInputPixels = 16_777_216
    static let thumbnailDimension = 128
    static let maximumThumbnailBytes = 128 * 1_024

    static func thumbnail(base64: String?) -> Data? {
        guard let base64, !base64.isEmpty,
              base64.utf8.count <= ((maximumImageBytes + 2) / 3) * 4,
              let bytes = Data(base64Encoded: base64), !bytes.isEmpty,
              bytes.count <= maximumImageBytes else { return nil }
        return thumbnail(bytes: bytes)
    }

    static func thumbnail(bytes: Data) -> Data? {
        guard !bytes.isEmpty, bytes.count <= maximumImageBytes,
              let source = CGImageSourceCreateWithData(bytes as CFData, [
                kCGImageSourceShouldCache: false,
              ] as CFDictionary),
              let type = CGImageSourceGetType(source),
              ["public.jpeg", "public.png", "public.heic", "public.heif",
               "public.tiff", "com.compuserve.gif", "org.webmproject.webp"].contains(type as String),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber else { return nil }
        let w = width.doubleValue, h = height.doubleValue
        guard w.isFinite, h.isFinite, w > 0, h > 0,
              w <= Double(maximumInputDimension), h <= Double(maximumInputDimension),
              w * h <= Double(maximumInputPixels),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: thumbnailDimension,
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary),
              image.width > 0, image.height > 0,
              image.width <= thumbnailDimension, image.height <= thumbnailDimension else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), output.length <= maximumThumbnailBytes else { return nil }
        return output as Data
    }
}
