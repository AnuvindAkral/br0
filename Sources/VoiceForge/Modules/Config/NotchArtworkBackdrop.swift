import AppKit
import CoreImage
import ImageIO
import SwiftUI

/// The current player supplies the artwork. No posters, color service, or track history are fetched.
/// Keep decoding and blur out of the view's animated rendering path.
@MainActor final class NotchArtworkCache: ObservableObject {
    struct Images {
        let cover: CGImage
        let ambient: CGImage
        let glow: CGImage
    }

    @Published private(set) var images: Images?
    private var checkedData: Data?
    private let context = CIContext(options: [.cacheIntermediates: false])

    func update(_ data: Data?) {
        guard let data, !data.isEmpty, data.count <= NotchMediaArtwork.maximumThumbnailBytes else {
            checkedData = nil
            if images != nil { images = nil }
            return
        }
        guard data != checkedData else { return }
        checkedData = data
        images = decode(data)
    }

    private func decode(_ data: Data?) -> Images? {
        guard let data, !data.isEmpty, data.count <= NotchMediaArtwork.maximumThumbnailBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.doubleValue > 0, height.doubleValue > 0,
              width.doubleValue <= Double(NotchMediaArtwork.thumbnailDimension),
              height.doubleValue <= Double(NotchMediaArtwork.thumbnailDimension),
              let cover = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }

        let ambient = ambientImage(for: cover) ?? cover
        return Images(cover: cover, ambient: ambient, glow: feathered(ambient) ?? ambient)
    }

    private func feathered(_ image: CGImage) -> CGImage? {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let bitmap = CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        bitmap.draw(image, in: rect)
        guard let mask = CGGradient(colorsSpace: space,
            colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0.9), CGColor(gray: 1, alpha: 0)] as CFArray,
            locations: [0, 0.38, 1]) else { return nil }
        bitmap.setBlendMode(.destinationIn)
        bitmap.drawRadialGradient(mask, startCenter: CGPoint(x: rect.midX, y: rect.midY), startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: min(rect.width, rect.height) / 2,
            options: [.drawsAfterEndLocation])
        return bitmap.makeImage()
    }

    private func ambientImage(for cover: CGImage) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let bitmap = CGContext(data: nil, width: cover.width, height: cover.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = NotchArtworkPalette.colors(in: cover)
        let width = CGFloat(cover.width), height = CGFloat(cover.height)
        // Keep a darker valley between two source-colored fields so the fast fluid
        // warp has visible structure, including on a very dark or monochrome cover.
        let primary = NSColor(cgColor: colors.0)?.usingColorSpace(.deviceRGB)
        let base = primary.map {
            NSColor(hue: $0.hueComponent, saturation: $0.saturationComponent,
                    brightness: 0.12, alpha: 1).cgColor
        } ?? CGColor(gray: 0.12, alpha: 1)
        bitmap.setFillColor(base)
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (color, point, radius) in [
            (colors.0, CGPoint(x: width * 0.16, y: height * 0.22), width * 0.72),
            (colors.1, CGPoint(x: width * 0.86, y: height * 0.78), width * 0.66),
        ] {
            let clear = color.copy(alpha: 0) ?? CGColor(red: 0, green: 0, blue: 0, alpha: 0)
            if let wash = CGGradient(colorsSpace: space,
                colors: [color, color.copy(alpha: 0.88) ?? color, clear] as CFArray,
                locations: [0, 0.26, 1]) {
                bitmap.drawRadialGradient(wash, startCenter: point, startRadius: 0,
                                          endCenter: point, endRadius: radius, options: [])
            }
        }
        // Keep some of the real cover's composition while raising dark artwork's palette into view.
        let input = CIImage(cgImage: cover)
        let blurred = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12])
            .cropped(to: input.extent)
        if let image = context.createCGImage(blurred, from: input.extent) {
            bitmap.setAlpha(0.16)
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return bitmap.makeImage()
    }
}

/// A small hue histogram avoids letting a single bright pixel recolor a dark cover.
/// Normalize lightness, rather than adding an unrelated brand color; monochrome covers stay neutral.
private enum NotchArtworkPalette {
    struct Bin {
        var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
        mutating func add(red r: Double, green g: Double, blue b: Double, weight w: Double) {
            red += r * w; green += g * w; blue += b * w; weight += w
        }
        func color(brightness: CGFloat) -> CGColor {
            let color = CIColor(red: red / weight, green: green / weight, blue: blue / weight)
            let source = NSColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
            return NSColor(hue: source.hueComponent,
                           saturation: min(0.88, max(0.22, source.saturationComponent)),
                           brightness: brightness, alpha: 1).cgColor
        }
    }

    static func colors(in image: CGImage) -> (CGColor, CGColor) {
        let side = 12
        var samples = [UInt8](repeating: 0, count: side * side * 4)
        let sampled = samples.withUnsafeMutableBytes { bytes -> Bool in
            guard let bitmap = CGContext(data: bytes.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            bitmap.interpolationQuality = .medium
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        let neutral = (CGColor(gray: 0.66, alpha: 1), CGColor(gray: 0.85, alpha: 1))
        guard sampled else { return neutral }
        var bins = [Bin](repeating: Bin(), count: 12)
        for offset in stride(from: 0, to: samples.count, by: 4) {
            let alpha = Double(samples[offset + 3]) / 255
            guard alpha > 0.25 else { continue }
            let r = min(1, Double(samples[offset]) / 255 / alpha)
            let g = min(1, Double(samples[offset + 1]) / 255 / alpha)
            let b = min(1, Double(samples[offset + 2]) / 255 / alpha)
            let source = NSColor(red: r, green: g, blue: b, alpha: 1)
            let saturation = source.saturationComponent, brightness = source.brightnessComponent
            guard brightness > 0.04, saturation > 0.12 else { continue }
            let index = min(11, Int(source.hueComponent * 12))
            bins[index].add(red: r, green: g, blue: b,
                            weight: Double(brightness * saturation) * alpha)
        }
        guard let primary = bins.indices.max(by: { bins[$0].weight < bins[$1].weight }),
              bins[primary].weight > 0 else { return neutral }
        let differentHues = bins.indices.filter {
            let distance = abs($0 - primary)
            return min(distance, 12 - distance) >= 2 && bins[$0].weight >= bins[primary].weight * 0.12
        }
        let secondary = differentHues.max(by: { bins[$0].weight < bins[$1].weight }) ?? primary
        return (bins[primary].color(brightness: 0.94),
                bins[secondary].color(brightness: secondary == primary ? 0.68 : 0.90))
    }
}

/// A moving artwork-colored surface. The hub reserves the physical camera and owns text contrast.
/// GPU domain warping uses the cached palette. The still image also supports offscreen rendering and GPU fallback.
struct NotchArtworkBackdrop: View {
    let image: CGImage
    let glow: CGImage
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Image(decorative: image, scale: 1).resizable()
            NotchKawarpSurface(image: image, isPlaying: isPlaying && !reduceMotion)
        }
        .overlay(.black.opacity(0.58))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

