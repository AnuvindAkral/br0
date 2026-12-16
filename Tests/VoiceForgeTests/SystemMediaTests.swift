import Foundation
import ImageIO
import Testing
@testable import VoiceForge

@Suite struct SystemMediaTests {
    @Test func browserSessionPreservesReportedMetadataAndDisablesUnreportedShuffle() throws {
        let data = Data(#"{"bundleIdentifier":"com.brave.Browser.helper","parentApplicationBundleIdentifier":"com.brave.Browser","title":"A video","artist":"A channel","playing":true}"#.utf8)
        let decoded = try SystemMediaBridge.decode(data)
        let track = try #require(decoded)
        #expect(track.sourceBundleID == "com.brave.Browser")
        #expect(track.title == "A video")
        #expect(track.playing)
        #expect(!track.canShuffle)
        #expect(throws: NotchMedia.PlaybackError.self) {
            try SystemMediaBridge.commandArguments(.shuffle, track: track)
        }
    }

    @Test func shuffleAndProtectedSkipsFollowThePlayer() throws {
        let data = Data(#"{"bundleIdentifier":"com.spotify.client","title":"A song","playing":false,"prohibitsSkip":true,"shuffleMode":3}"#.utf8)
        let decoded = try SystemMediaBridge.decode(data)
        let track = try #require(decoded)
        #expect(!track.canNext && !track.canPrevious)
        #expect(track.canShuffle && track.isShuffled)
        #expect(try SystemMediaBridge.commandArguments(.shuffle, track: track) == ["shuffle", "1"])
        #expect(try SystemMediaBridge.commandArguments(.playPause, track: track) == ["send", "0"])
        #expect(throws: NotchMedia.PlaybackError.self) {
            try SystemMediaBridge.commandArguments(.next, track: track)
        }
    }

    @Test func missingAndOversizedPayloadsCannotLeaveStaleMedia() throws {
        #expect(try SystemMediaBridge.decode(Data("null".utf8)) == nil)
        #expect(throws: NotchMedia.PlaybackError.self) {
            try SystemMediaBridge.decode(Data(#"{"title":"Unattributed sound"}"#.utf8))
        }
        #expect(throws: NotchMedia.PlaybackError.self) {
            try SystemMediaBridge.decode(Data(repeating: 32, count: SystemMediaBridge.maximumPayloadBytes + 1))
        }
    }

    @Test func sessionsWithoutTitlesRemainControllableWithoutInventingMetadata() throws {
        for title in ["", #","title":null"#, #","title":"""#, #","title":"  \n""#] {
            let data = Data((#"{"processIdentifier":123,"parentApplicationBundleIdentifier":"com.apple.Safari","playing":true"# + title + "}").utf8)
            let track = try #require(try SystemMediaBridge.decode(data))
            #expect(track.title.isEmpty)
            #expect(track.artist.isEmpty)
            #expect(track.sourceBundleID == "com.apple.Safari")
            #expect(track.displayTitle == "Now Playing")
            #expect(try SystemMediaBridge.commandArguments(.playPause, track: track) == ["send", "1"])
        }
        let paused = try #require(try SystemMediaBridge.decode(Data(#"{"processIdentifier":123,"playing":false}"#.utf8)))
        #expect(paused.sourceBundleID == nil)
        #expect(paused.title.isEmpty)
        #expect(paused.displayTitle == "Playback paused")
    }

    @Test func emptyParentUsesChildAndUnattributedPayloadsAreIgnored() throws {
        let track = try #require(try SystemMediaBridge.decode(Data(#"{"bundleIdentifier":"com.brave.Browser.helper","parentApplicationBundleIdentifier":"  ","title":"A video","playing":true}"#.utf8)))
        #expect(track.sourceBundleID == "com.brave.Browser.helper")
        for json in [#"{"playing":true}"#, #"{"processIdentifier":0,"playing":true}"#,
                     #"{"processIdentifier":-1,"bundleIdentifier":" ","playing":true}"#] {
            #expect(try SystemMediaBridge.decode(Data(json.utf8)) == nil)
        }
        #expect(throws: NotchMedia.PlaybackError.self) {
            try SystemMediaBridge.decode(Data(#"{"bundleIdentifier":"com.apple.Safari","title":17,"playing":true}"#.utf8))
        }
    }

    @Test func helperRequestsUntitledSessionsAndReturnsAcknowledgedState() throws {
        var requests: [[String]] = []
        let initial = Data(#"{"processIdentifier":123,"parentApplicationBundleIdentifier":"com.apple.Safari","playing":true}"#.utf8)
        let refreshed = Data(#"{"processIdentifier":123,"parentApplicationBundleIdentifier":"com.apple.Safari","playing":false}"#.utf8)
        let track = try SystemMediaBridge.read(command: .playPause) { arguments in
            requests.append(arguments)
            return requests.count == 1 ? initial : (requests.count == 2 ? Data() : refreshed)
        }
        #expect(requests == [["get", "--allow-missing-title"], ["send", "1"],
                             ["get", "--allow-missing-title"]])
        #expect(!track.playing)
        #expect(track.title.isEmpty)
    }

    @Test func absentSessionNeverSendsAPlaybackCommand() {
        var requests: [[String]] = []
        #expect(throws: NotchMedia.PlaybackError.self) {
            try SystemMediaBridge.read(command: .playPause) { arguments in
                requests.append(arguments)
                return Data("null".utf8)
            }
        }
        #expect(requests == [["get", "--allow-missing-title"]])
    }

    @Test func delayedBrowserStateIsObservedWithoutResendingTheCommand() throws {
        let playing = Data(#"{"processIdentifier":123,"bundleIdentifier":"com.brave.Browser","playing":true}"#.utf8)
        let paused = Data(#"{"processIdentifier":123,"bundleIdentifier":"com.brave.Browser","playing":false}"#.utf8)
        var commands: [[String]] = []
        var observations = 0
        var waits = 0
        let track = try SystemMediaBridge.read(command: .playPause, waiting: { _ in waits += 1 }) { args in
            if args.first == "send" { commands.append(args); return Data() }
            observations += 1
            return observations < 4 ? playing : paused
        }
        #expect(commands == [["send", "1"]])
        #expect(observations == 4 && waits == 2)
        #expect(!track.playing)
    }

    @Test func ignoredPlayRequestRemainsPausedAfterBoundedObservation() throws {
        let paused = Data(#"{"processIdentifier":123,"bundleIdentifier":"com.brave.Browser","playing":false}"#.utf8)
        var commands: [[String]] = []
        var waits = 0
        let track = try SystemMediaBridge.read(command: .playPause, waiting: { _ in waits += 1 }) { args in
            if args.first == "send" { commands.append(args); return Data() }
            return paused
        }
        #expect(commands == [["send", "0"]])
        #expect(waits == 3)
        #expect(!track.playing)
    }

    @Test func reportedCoverIsNormalizedToABoundedPNGThumbnail() throws {
        let original = try imageData(width: 400, height: 200)
        let track = try #require(try SystemMediaBridge.decode(artworkPayload(original.base64EncodedString())))
        let thumbnail = try #require(track.artworkData)
        let source = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(CGImageSourceGetType(source) as String? == "public.png")
        #expect((properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == 128)
        #expect((properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == 64)
        #expect(thumbnail.count <= NotchMediaArtwork.maximumThumbnailBytes)
        #expect(track.title == "A video" && track.sourceBundleID == "com.apple.Safari")
        #expect(track.canPlayPause && track.playing)

        // A later session without artwork must not reuse this cover.
        let next = try #require(try SystemMediaBridge.decode(artworkPayload(NSNull())))
        #expect(next.artworkData == nil)
    }

    @Test func invalidArtworkNeverDisablesPlaybackOrFetchesURLs() throws {
        let unsupported = try imageData(width: 1, height: 1, type: "com.microsoft.bmp")
        let values: [Any] = [NSNull(), 17, ["url": "https://example.invalid/cover.png"],
                             "https://example.invalid/cover.png", "not base64!",
                             Data("<html>not an image</html>".utf8).base64EncodedString(),
                             unsupported.base64EncodedString()]
        for value in values {
            let track = try #require(try SystemMediaBridge.decode(artworkPayload(value)))
            #expect(track.artworkData == nil)
            #expect(track.title == "A video" && track.canPlayPause)
        }
    }

    @Test func oversizedCompressedArtworkLeavesMetadataAvailable() throws {
        let artwork = Data(repeating: 0, count: NotchMediaArtwork.maximumImageBytes + 1)
        let track = try #require(try SystemMediaBridge.decode(artworkPayload(artwork.base64EncodedString())))
        #expect(track.artworkData == nil)
        #expect(track.title == "A video" && track.canPlayPause)
    }

    @Test func oversizedImageDimensionsAndPixelCountsAreRejected() throws {
        #expect(NotchMediaArtwork.thumbnail(bytes: try imageData(width: 8_193, height: 1)) == nil)
        // A valid, highly compressed solid image exceeds the total-pixel cap
        // despite each individual dimension and the encoded bytes being small.
        let oversized = try imageData(width: 4_097, height: 4_097)
        #expect(oversized.count < NotchMediaArtwork.maximumImageBytes)
        let source = try #require(CGImageSourceCreateWithData(oversized as CFData, [
            kCGImageSourceShouldCache: false,
        ] as CFDictionary))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect((properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == 4_097)
        #expect((properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == 4_097)
        #expect(NotchMediaArtwork.thumbnail(bytes: oversized) == nil)
    }

    @Test func oversizedHelperArtworkRetriesWithoutLosingTheSession() throws {
        var requests: [[String]] = []
        let track = try SystemMediaBridge.read(command: nil) { arguments in
            requests.append(arguments)
            if requests.count == 1 { throw SystemMediaBridge.TransportError.outputTooLarge }
            return try artworkPayload(NSNull())
        }
        #expect(requests == [["get", "--allow-missing-title"], ["get", "--no-artwork", "--allow-missing-title"]])
        #expect(track.artworkData == nil)
        #expect(track.title == "A video" && track.canPlayPause)
    }

    private func artworkPayload(_ artwork: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "processIdentifier": 123, "parentApplicationBundleIdentifier": "com.apple.Safari",
            "title": "A video", "playing": true, "artworkData": artwork,
            // The decoded image type, rather than an untrusted MIME hint, wins.
            "artworkMimeType": "image/jpeg",
        ])
    }

    private func imageData(width: Int, height: Int, type: String = "public.png") throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height,
                                            bitsPerComponent: 8, bytesPerRow: width * 4,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
