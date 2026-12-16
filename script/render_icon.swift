import AppKit

guard CommandLine.arguments.count == 3 else { fatalError("Pass the Dock icon PNG and standalone mark PNG paths.") }

func color(_ hex: UInt32) -> NSColor {
    .init(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
          blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func drawMark() {
    let listen = NSBezierPath()
    listen.move(to: CGPoint(x: 685, y: 697))
    listen.curve(to: CGPoint(x: 500, y: 790), controlPoint1: CGPoint(x: 642, y: 757), controlPoint2: CGPoint(x: 580, y: 790))
    listen.curve(to: CGPoint(x: 275, y: 569), controlPoint1: CGPoint(x: 374, y: 790), controlPoint2: CGPoint(x: 275, y: 693))
    listen.line(to: CGPoint(x: 275, y: 451))
    listen.curve(to: CGPoint(x: 294, y: 369), controlPoint1: CGPoint(x: 275, y: 421), controlPoint2: CGPoint(x: 281, y: 390))
    listen.curve(to: CGPoint(x: 316, y: 362), controlPoint1: CGPoint(x: 299, y: 360), controlPoint2: CGPoint(x: 307, y: 357))
    listen.line(to: CGPoint(x: 399, y: 409))
    listen.curve(to: CGPoint(x: 405, y: 428), controlPoint1: CGPoint(x: 406, y: 413), controlPoint2: CGPoint(x: 408, y: 421))
    listen.curve(to: CGPoint(x: 394, y: 471), controlPoint1: CGPoint(x: 398, y: 441), controlPoint2: CGPoint(x: 394, y: 455))
    listen.line(to: CGPoint(x: 394, y: 569))
    listen.curve(to: CGPoint(x: 500, y: 673), controlPoint1: CGPoint(x: 394, y: 628), controlPoint2: CGPoint(x: 440, y: 673))
    listen.curve(to: CGPoint(x: 588, y: 628), controlPoint1: CGPoint(x: 539, y: 673), controlPoint2: CGPoint(x: 568, y: 656))
    listen.curve(to: CGPoint(x: 609, y: 622), controlPoint1: CGPoint(x: 593, y: 620), controlPoint2: CGPoint(x: 601, y: 618))
    listen.line(to: CGPoint(x: 681, y: 667))
    listen.curve(to: CGPoint(x: 685, y: 697), controlPoint1: CGPoint(x: 692, y: 674), controlPoint2: CGPoint(x: 693, y: 686))
    listen.close()
    color(0xC7E4ED).setFill()
    listen.fill()

    let reply = NSBezierPath()
    reply.move(to: CGPoint(x: 720, y: 605))
    reply.curve(to: CGPoint(x: 745, y: 510), controlPoint1: CGPoint(x: 737, y: 576), controlPoint2: CGPoint(x: 745, y: 544))
    reply.line(to: CGPoint(x: 745, y: 446))
    reply.curve(to: CGPoint(x: 519, y: 224), controlPoint1: CGPoint(x: 745, y: 322), controlPoint2: CGPoint(x: 645, y: 224))
    reply.curve(to: CGPoint(x: 374, y: 272), controlPoint1: CGPoint(x: 465, y: 224), controlPoint2: CGPoint(x: 415, y: 241))
    reply.line(to: CGPoint(x: 315, y: 247))
    reply.curve(to: CGPoint(x: 304, y: 260), controlPoint1: CGPoint(x: 306, y: 243), controlPoint2: CGPoint(x: 299, y: 251))
    reply.line(to: CGPoint(x: 337, y: 323))
    reply.curve(to: CGPoint(x: 348, y: 334), controlPoint1: CGPoint(x: 340, y: 329), controlPoint2: CGPoint(x: 344, y: 331))
    reply.line(to: CGPoint(x: 427, y: 380))
    reply.curve(to: CGPoint(x: 446, y: 374), controlPoint1: CGPoint(x: 434, y: 384), controlPoint2: CGPoint(x: 442, y: 381))
    reply.curve(to: CGPoint(x: 519, y: 341), controlPoint1: CGPoint(x: 463, y: 353), controlPoint2: CGPoint(x: 484, y: 341))
    reply.curve(to: CGPoint(x: 626, y: 446), controlPoint1: CGPoint(x: 578, y: 341), controlPoint2: CGPoint(x: 626, y: 387))
    reply.line(to: CGPoint(x: 626, y: 504))
    reply.curve(to: CGPoint(x: 611, y: 547), controlPoint1: CGPoint(x: 626, y: 520), controlPoint2: CGPoint(x: 621, y: 534))
    reply.curve(to: CGPoint(x: 616, y: 564), controlPoint1: CGPoint(x: 606, y: 553), controlPoint2: CGPoint(x: 608, y: 560))
    reply.line(to: CGPoint(x: 700, y: 612))
    reply.curve(to: CGPoint(x: 720, y: 605), controlPoint1: CGPoint(x: 707, y: 616), controlPoint2: CGPoint(x: 716, y: 613))
    reply.close()
    color(0xFF806E).setFill()
    reply.fill()
}

func render(to path: String, dockTile: Bool) throws {
    guard let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1_024, pixelsHigh: 1_024,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: pixels) else { fatalError("Unable to prepare icon artwork.") }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.clear(CGRect(x: 0, y: 0, width: 1_024, height: 1_024))
    if dockTile {
        let plate = NSBezierPath(roundedRect: CGRect(x: 80, y: 80, width: 864, height: 864), xRadius: 192, yRadius: 192)
        color(0x152630).setFill()
        plate.fill()
        plate.lineWidth = 4
        color(0x243A48).setStroke()
        plate.stroke()
    } else {
        // Crop the lockup to the mark while retaining clear space on all sides.
        context.cgContext.translateBy(x: 512, y: 512)
        context.cgContext.scaleBy(x: 1.5, y: 1.5)
        context.cgContext.translateBy(x: -512, y: -512)
    }
    drawMark()
    NSGraphicsContext.restoreGraphicsState()
    guard let png = pixels.representation(using: .png, properties: [:]) else { fatalError("Unable to encode icon PNG.") }
    try png.write(to: URL(fileURLWithPath: path), options: .atomic)
}

try render(to: CommandLine.arguments[1], dockTile: true)
try render(to: CommandLine.arguments[2], dockTile: false)
