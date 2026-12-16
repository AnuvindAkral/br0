import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import VoiceForge

@Suite @MainActor struct NotchArtworkTests {
    @Test func currentThumbnailIsDecodedAndBlurredOnlyWhenItsBytesChange() throws {
        let cache = NotchArtworkCache()
        let firstData = try thumbnail(red: 0.9, blue: 0.2)
        cache.update(firstData)
        let first = try #require(cache.images)
        #expect(first.cover.width == 96)
        #expect(first.cover.height == 96)
        #expect(first.ambient.width == first.cover.width)
        #expect(first.ambient.height == first.cover.height)

        cache.update(firstData)
        let reused = try #require(cache.images)
        #expect(reused.cover === first.cover)
        #expect(reused.ambient === first.ambient)

        cache.update(try thumbnail(red: 0.1, blue: 0.8))
        let changed = try #require(cache.images)
        #expect(changed.cover !== first.cover)
    }

    @Test func missingOrInvalidNewArtworkDoesNotKeepThePreviousPlayersCover() throws {
        let cache = NotchArtworkCache()
        let data = try thumbnail(red: 0.8, blue: 0.3)
        cache.update(data)
        #expect(cache.images != nil)
        cache.update(nil)
        #expect(cache.images == nil)
        cache.update(data)
        #expect(cache.images != nil)
        cache.update(Data("invalid image".utf8))
        #expect(cache.images == nil)
        cache.update(data)
        #expect(cache.images != nil)
        cache.update(Data())
        #expect(cache.images == nil)
    }

    @Test func imageBoundsAreCheckedBeforeFullDecode() throws {
        let cache = NotchArtworkCache()
        cache.update(try thumbnail(red: 1, blue: 1, dimension: NotchMediaArtwork.thumbnailDimension + 1))
        #expect(cache.images == nil)
        cache.update(Data(repeating: 0, count: NotchMediaArtwork.maximumThumbnailBytes + 1))
        #expect(cache.images == nil)
        cache.update(try thumbnail(red: 1, blue: 1, dimension: NotchMediaArtwork.thumbnailDimension))
        #expect(cache.images?.cover.width == NotchMediaArtwork.thumbnailDimension)
    }

    @Test func darkArtworkGetsAVisibleAmbientPaletteWithoutChangingTheActualCover() throws {
        let cache = NotchArtworkCache()
        cache.update(try thumbnail(red: 0.06, green: 0.03, blue: 0.015))
        let images = try #require(cache.images)
        let cover = try averageRGB(images.cover), ambient = try averageRGB(images.ambient)
        #expect(cover.0 < 0.08)
        #expect(ambient.0 > cover.0 * 5)
        #expect(ambient.0 > ambient.1)
        #expect(ambient.1 > ambient.2)
    }

    @Test func monochromeArtworkStaysNeutralWhenItsAmbientLightnessIsRaised() throws {
        let cache = NotchArtworkCache()
        cache.update(try thumbnail(red: 0.02, green: 0.02, blue: 0.02))
        let images = try #require(cache.images)
        let ambient = try averageRGB(images.ambient)
        #expect(ambient.0 > 0.3)
        #expect(abs(ambient.0 - ambient.1) < 0.015)
        #expect(abs(ambient.1 - ambient.2) < 0.015)
    }

    @Test func ambientHasSpatialLightnessVariationEvenWhenTheOriginalCoverIsOneColor() throws {
        let cache = NotchArtworkCache()
        cache.update(try thumbnail(red: 0.04, green: 0.025, blue: 0.012))
        let images = try #require(cache.images)
        let side = images.ambient.width
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let sampled = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(images.ambient, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        #expect(sampled)
        let red = stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0]) }
        #expect((red.max() ?? 0) - (red.min() ?? 0) > 30)
    }

    @Test func movingArtworkHasTransparentEdgesSoRotationCannotExposeATriangle() throws {
        let cache = NotchArtworkCache()
        cache.update(try thumbnail(red: 0.8, green: 0.3, blue: 0.1))
        let images = try #require(cache.images)
        let image = images.glow
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let sampled = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        #expect(sampled)
        for x in 0..<image.width {
            #expect(pixels[x * 4 + 3] < 8)
            #expect(pixels[((image.height - 1) * image.width + x) * 4 + 3] < 8)
        }
        let center = (image.height / 2 * image.width + image.width / 2) * 4 + 3
        #expect(pixels[center] > 240)
    }

    private func averageRGB(_ image: CGImage) throws -> (Double, Double, Double) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let sampled = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        #expect(sampled)
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }

    private func thumbnail(red: CGFloat, green: CGFloat = 0.3, blue: CGFloat, dimension: Int = 96) throws -> Data {
        let context = try #require(CGContext(data: nil, width: dimension, height: dimension,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(dimension), height: CGFloat(dimension)))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
