import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

@main struct WingMotionExporter {
    @MainActor static func main() {
        do { try export() }
        catch { fputs("Wing motion export failed: \(error)\n", stderr); exit(1) }
    }
    @MainActor static func export() throws {
        guard CommandLine.arguments.count == 5 else { fatalError("base.png chrome.png frames output") }
        _ = NSApplication.shared
        let baseURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let chromeURL = URL(fileURLWithPath: CommandLine.arguments[2])
        let framesURL = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
        let outputURL = URL(fileURLWithPath: CommandLine.arguments[4], isDirectory: true)
        func image(_ url: URL) throws -> CGImage {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ExportFailure.image }
            return image
        }
        let base = try image(baseURL), chrome = try image(chromeURL)
        guard base.width == 1240, base.height == 420,
              chrome.width == base.width, chrome.height == base.height else { throw ExportFailure.geometry }
        let art = NSImage(size: NSSize(width: 96, height: 96), flipped: false) { rect in
            NSColor.black.setFill(); rect.fill()
            NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 48, height: 96).fill()
            NSColor.systemOrange.setFill(); NSRect(x: 48, y: 0, width: 48, height: 96).fill()
            return true
        }
        guard let tiff = art.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { throw ExportFailure.image }
        try png.write(to: outputURL.appending(path: "synthetic-cover.png"))
        let cache = NotchArtworkCache()
        cache.update(png)
        guard let artwork = cache.images else { throw ExportFailure.image }
        let engine = try NotchKawarpEngine()
        let source = try engine.prepare(image: artwork.ambient)
        let textureWidth = 600, textureHeight = 244
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: textureWidth, height: textureHeight, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = engine.device.makeTexture(descriptor: descriptor) else { throw ExportFailure.gpu }
        // These are production wide-layout values: 24pt inset, 16pt gaps,
        // 72pt orb column; music receives 64% of the remaining row width.
        let card = CGRect(x: 48, y: 96, width: (572 - 32 - 72) * 0.64 * 2, height: 244)
        let cardPath = CGPath(roundedRect: card, cornerWidth: 32, cornerHeight: 32, transform: nil)
        var pixels = [UInt8](repeating: 0, count: textureWidth * textureHeight * 4)
        var rawFrames: [[UInt8]] = []
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let canvasWidth = 1440, canvasHeight = 650
        let notchOrigin = CGPoint(x: 100, y: 170)
        let background = CGColor(red: 0.055, green: 0.062, blue: 0.073, alpha: 1)
        for index in 0..<144 {
            let commands = try engine.render(source: source, target: target, time: Float(index) / 24)
            commands.waitUntilCompleted()
            guard commands.status == .completed, commands.error == nil else { throw ExportFailure.gpu }
            pixels.withUnsafeMutableBytes {
                target.getBytes($0.baseAddress!, bytesPerRow: textureWidth * 4,
                    from: MTLRegionMake2D(0, 0, textureWidth, textureHeight), mipmapLevel: 0)
            }
            if [0, 18, 72].contains(index) { rawFrames.append(pixels) }
            guard let provider = CGDataProvider(data: Data(pixels) as CFData),
                  let gpu = CGImage(width: textureWidth, height: textureHeight,
                    bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: textureWidth * 4,
                    space: space, bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)],
                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
                  let context = CGContext(data: nil, width: canvasWidth, height: canvasHeight,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ExportFailure.image }
            context.setFillColor(background)
            context.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
            context.saveGState()
            context.translateBy(x: notchOrigin.x, y: notchOrigin.y)
            context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
            context.saveGState()
            context.addPath(cardPath); context.clip()
            context.draw(gpu, in: card)
            context.setFillColor(CGColor(gray: 0, alpha: 0.58))
            context.fill(card)
            context.restoreGState()
            context.saveGState()
            context.addPath(cardPath); context.clip()
            context.draw(chrome, in: CGRect(x: 0, y: 0, width: chrome.width, height: chrome.height))
            context.restoreGState()
            context.restoreGState()
            drawLabel("br0 / Wing", at: CGPoint(x: 100, y: 605), size: 27, color: .white, context: context)
            drawLabel("Production Metal motion · Synthetic artwork", at: CGPoint(x: 100, y: 112), size: 19,
                      color: NSColor(red: 0.72, green: 0.85, blue: 0.93, alpha: 1), context: context)
            drawLabel("Offscreen GPU frames + native controls  /  24 fps", at: CGPoint(x: 100, y: 76), size: 16,
                      color: NSColor(white: 0.65, alpha: 1), context: context)
            guard let composed = context.makeImage() else { throw ExportFailure.image }
            let url = framesURL.appending(path: String(format: "frame-%04d.png", index))
            try writePNG(composed, to: url)
            if index == 0 { try writePNG(composed, to: outputURL.appending(path: "wing-native-kawarp-poster.png")) }
        }
        let quick = delta(rawFrames[0], rawFrames[1])
        let long = delta(rawFrames[0], rawFrames[2])
        let report: [String: Any] = ["gpuDevice": engine.device.name,
            "rawTextureDimensions": [textureWidth, textureHeight], "canvasDimensions": [canvasWidth, canvasHeight],
            "frameCount": 144, "durationSeconds": 6, "fps": 24,
            "rawMeanRGBDeltaAt0_75Seconds": quick.mean,
            "rawChangedPixelFractionAt0_75Seconds": quick.changed,
            "rawMeanRGBDeltaAt3Seconds": long.mean,
            "rawChangedPixelFractionAt3Seconds": long.changed,
            "musicCardPoints": [24, 40, card.width / 2, 122],
            "method": "Offscreen production GPU readback composited with native fixture foreground matte; no live desktop capture or cadence measurement."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: outputURL.appending(path: "render-receipt.json"))
        print("144 production GPU frames exported; 0.75s RGB delta=\(quick.mean), changed pixels=\(quick.changed)")
    }

    private enum ExportFailure: Error { case image, gpu, geometry }
    private static func delta(_ a: [UInt8], _ b: [UInt8]) -> (mean: Double, changed: Double) {
        var sum = 0, changed = 0
        for offset in stride(from: 0, to: a.count, by: 4) {
            let differences = (0..<3).map { abs(Int(a[offset + $0]) - Int(b[offset + $0])) }
            sum += differences.reduce(0, +)
            if differences.max()! > 2 { changed += 1 }
        }
        return (Double(sum) / Double(a.count / 4 * 3) / 255, Double(changed) / Double(a.count / 4))
    }
    private static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ExportFailure.image
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ExportFailure.image }
    }
    @MainActor private static func drawLabel(_ text: String, at point: CGPoint, size: CGFloat, color: NSColor, context: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        (text as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
        NSGraphicsContext.restoreGraphicsState()
    }
}
