import CoreGraphics
import AppKit
import Foundation
import Metal
import Testing
@testable import VoiceForge

@Suite(.serialized) @MainActor struct NotchKawarpTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1"))
    func animationRequiresPlaybackAndAnActuallyVisibleWindow() throws {
        _ = NSApplication.shared
        let context = try #require(CGContext(data: nil, width: 16, height: 16,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.6, green: 0.2, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let image = try #require(context.makeImage())
        let view = NotchKawarpView()
        view.update(image: image, isPlaying: true)
        #expect(view.isPaused)
        let window = VisibilityWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.presented = true
        window.unoccluded = true
        window.contentView = view
        defer { view.stop(); window.contentView = nil; window.close() }
        view.update(image: image, isPlaying: true)
        #expect(!view.isPaused)
        view.isHidden = true
        #expect(view.isPaused)
        view.isHidden = false
        #expect(!view.isPaused)
        view.update(image: image, isPlaying: false)
        #expect(view.isPaused)
        view.update(image: image, isPlaying: true)
        window.unoccluded = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        #expect(view.isPaused)
        window.unoccluded = true
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        #expect(!view.isPaused)
        view.stop()
        #expect(view.isPaused)
    }

    private final class VisibilityWindow: NSWindow {
        var presented = false
        var unoccluded = false
        override var isVisible: Bool { presented }
        override var occlusionState: NSWindow.OcclusionState { unoccluded ? [.visible] : [] }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1"))
    func realMetalShaderProducesOpaqueChangingArtworkFrames() throws {
        let engine = try NotchKawarpEngine()
        let context = try #require(CGContext(data: nil, width: 128, height: 128,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let colors = [CGColor(red: 0.9, green: 0.1, blue: 0.2, alpha: 1),
                      CGColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1)]
        let gradient = try #require(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                               colors: colors as CFArray, locations: [0, 1]))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 128, y: 128), options: [])
        let source = try engine.prepare(image: #require(context.makeImage()))
        #expect(source.width == 128 && source.height == 128)
        func frame(time: Float) throws -> [UInt8] {
            let size = 128
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                width: size, height: size, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared
            let output = try #require(engine.device.makeTexture(descriptor: descriptor))
            let commands = try engine.render(source: source, target: output, time: time)
            commands.waitUntilCompleted()
            #expect(commands.status == .completed)
            #expect(commands.error == nil)
            var pixels = [UInt8](repeating: 0, count: size * size * 4)
            pixels.withUnsafeMutableBytes { bytes in
                output.getBytes(bytes.baseAddress!, bytesPerRow: size * 4,
                    from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
            #expect(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 255 })
            return pixels
        }
        let first = try frame(time: 0), later = try frame(time: 3)
        let delta = zip(first, later).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        #expect(Double(delta) / Double(first.count) / 255 > 0.003)
        // Sub-second shader travel must alter artwork pixels, with no text,
        // time labels or changing metadata capable of manufacturing a delta.
        let quick = try frame(time: 0.75)
        var rgbDelta = 0
        var changedPixels = 0
        let sampleCount = 96 * 96
        for y in 16..<112 {
            for x in 16..<112 {
                let offset = (y * 128 + x) * 4
                let changes = (0..<3).map { abs(Int(first[offset + $0]) - Int(quick[offset + $0])) }
                rgbDelta += changes.reduce(0, +)
                if (changes.max() ?? 0) > 2 { changedPixels += 1 }
            }
        }
        #expect(Double(rgbDelta) / Double(sampleCount * 3) / 255 > 0.015)
        #expect(Double(changedPixels) / Double(sampleCount) > 0.15)
        #expect(try frame(time: 0.75) == quick)
        #expect(try frame(time: 3) == later)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1"))
    func sourceColoredFieldsStayVibrantAndMovingWithoutRecoloringMonochromeOrLosingContrast() throws {
        let engine = try NotchKawarpEngine()
        var receipts: [[String: Any]] = []
        for kind in ["bright", "dark", "mixed", "monochrome"] {
            let context = try #require(CGContext(data: nil, width: 96, height: 96,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let colors: [CGColor]
            switch kind {
            case "bright": colors = [CGColor(red: 0.92, green: 0.15, blue: 0.32, alpha: 1),
                                      CGColor(red: 0.72, green: 0.05, blue: 0.2, alpha: 1)]
            case "dark": colors = [CGColor(red: 0.06, green: 0.02, blue: 0.045, alpha: 1),
                                    CGColor(red: 0.02, green: 0.01, blue: 0.018, alpha: 1)]
            case "mixed": colors = [CGColor(red: 0.05, green: 0.5, blue: 0.94, alpha: 1),
                                     CGColor(red: 0.96, green: 0.35, blue: 0.08, alpha: 1)]
            default: colors = [CGColor(gray: 0.05, alpha: 1), CGColor(gray: 0.72, alpha: 1)]
            }
            let gradient = try #require(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray, locations: [0, 1]))
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 96, y: 96), options: [])
            let cover = try #require(context.makeImage())
            let data = try #require(NSBitmapImageRep(cgImage: cover).representation(using: .png, properties: [:]))
            let cache = NotchArtworkCache()
            cache.update(data)
            let image = try #require(cache.images).ambient
            let source = try engine.prepare(image: image)
            let first = try rgbaFrame(engine: engine, source: source, time: 0)
            let next = try rgbaFrame(engine: engine, source: source, time: 0.75)
            var difference = 0.0, changed = 0, chroma = 0.0, peak = 0.0, grayDeviation = 0.0
            var brightness: [Double] = []
            var minimumContrast = Double.infinity
            let count = first.count / 4
            func linear(_ value: Double) -> Double {
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let textLuminance = linear(0.92)
            for offset in stride(from: 0, to: first.count, by: 4) {
                let rgb = (0..<3).map { Double(first[offset + $0]) / 255 }
                let nextRGB = (0..<3).map { Double(next[offset + $0]) / 255 }
                let deltas = zip(rgb, nextRGB).map { abs($0 - $1) }
                difference += deltas.reduce(0, +)
                if (deltas.max() ?? 0) > 2.0 / 255 { changed += 1 }
                let maximum = rgb.max() ?? 0, minimum = rgb.min() ?? 0
                chroma += maximum - minimum
                peak = max(peak, maximum)
                grayDeviation = max(grayDeviation, maximum - minimum)
                brightness.append(0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2])
                // The backdrop's unchanged 58% black scrim, with the actual 92%-white artist ink.
                let composited = rgb.map { linear($0 * 0.42) }
                let background = 0.2126 * composited[0] + 0.7152 * composited[1] + 0.0722 * composited[2]
                minimumContrast = min(minimumContrast, (textLuminance + 0.05) / (background + 0.05))
                #expect(first[offset + 3] == 255 && next[offset + 3] == 255)
            }
            brightness.sort()
            let meanDelta = difference / Double(count * 3)
            let changedFraction = Double(changed) / Double(count)
            let spread = brightness[count * 9 / 10] - brightness[count / 10]
            let meanChroma = chroma / Double(count)
            #expect(meanDelta > 0.015, "The \(kind) artwork must visibly flow within 0.75 seconds.")
            #expect(changedFraction > 0.25)
            #expect(spread > 0.12, "The source-colored field needs light and dark structure rather than a flat wash.")
            #expect(peak <= 0.945, "Highlights must roll off together instead of clipping their hue.")
            #expect(minimumContrast >= 4.5)
            if kind == "monochrome" { #expect(grayDeviation <= 1.0 / 255) }
            else { #expect(meanChroma > 0.15) }
            receipts.append(["fixture": kind, "meanRGBDeltaAt0.75Seconds": meanDelta,
                             "changedPixelFraction": changedFraction, "lightnessP90MinusP10": spread,
                             "meanChroma": meanChroma, "maximumChannel": peak,
                             "minimumArtistTextContrast": minimumContrast])
            if let output = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"] {
                let directory = URL(fileURLWithPath: output, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try writePNG(first, to: directory.appendingPathComponent("kawarp-\(kind)-first.png"))
                try writePNG(next, to: directory.appendingPathComponent("kawarp-\(kind)-750ms.png"))
            }
        }
        if let output = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"] {
            try JSONSerialization.data(withJSONObject: receipts, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: output).appendingPathComponent("kawarp-color-motion.json"), options: .atomic)
        }
    }

    private func rgbaFrame(engine: NotchKawarpEngine, source: MTLTexture, time: Float) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: 128, height: 128, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let target = try #require(engine.device.makeTexture(descriptor: descriptor))
        let command = try engine.render(source: source, target: target, time: time)
        command.waitUntilCompleted()
        #expect(command.status == .completed && command.error == nil)
        var bytes = [UInt8](repeating: 0, count: 128 * 128 * 4)
        bytes.withUnsafeMutableBytes { memory in
            target.getBytes(memory.baseAddress!, bytesPerRow: 128 * 4,
                            from: MTLRegionMake2D(0, 0, 128, 128), mipmapLevel: 0)
        }
        for offset in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(offset, offset + 2) }
        return bytes
    }

    private func writePNG(_ rgba: [UInt8], to url: URL) throws {
        let provider = try #require(CGDataProvider(data: Data(rgba) as CFData))
        let image = try #require(CGImage(width: 128, height: 128, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 128 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: url, options: .atomic)
    }
}
