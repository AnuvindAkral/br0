import AppKit
import MetalKit
import OSLog
import SwiftUI

/// Local album pixels only. Shared pipelines compile once; blur is prepared once per changed artwork.
@MainActor final class NotchKawarpEngine {
    enum Failure: Error { case unavailable, resource, image }
    static let shared = try? NotchKawarpEngine()
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let blur: MTLRenderPipelineState
    private let fluid: MTLRenderPipelineState

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, let queue = device.makeCommandQueue() else { throw Failure.unavailable }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: NotchKawarpShader.source, options: nil)
        func pipeline(_ fragment: String, format: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "kawarpVertex")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        blur = try pipeline("kawarpBlur", format: .rgba8Unorm)
        fluid = try pipeline("kawarpFluid", format: .bgra8Unorm)
    }

    func prepare(image: CGImage) throws -> MTLTexture {
        let size = 128
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let bitmap = CGContext(data: bytes.baseAddress, width: size, height: size,
                bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            bitmap.setFillColor(CGColor(gray: 0, alpha: 1))
            bitmap.fill(CGRect(x: 0, y: 0, width: size, height: size))
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard rendered else { throw Failure.image }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
            width: size, height: size, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .shared
        guard let source = device.makeTexture(descriptor: descriptor),
              let ping = device.makeTexture(descriptor: descriptor),
              let pong = device.makeTexture(descriptor: descriptor),
              let commands = queue.makeCommandBuffer() else { throw Failure.resource }
        pixels.withUnsafeBytes { bytes in
            source.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                           withBytes: bytes.baseAddress!, bytesPerRow: size * 4)
        }
        var input: MTLTexture = source
        for pass in 0..<8 {
            let output = pass.isMultiple(of: 2) ? ping : pong
            let render = MTLRenderPassDescriptor()
            render.colorAttachments[0].texture = output
            render.colorAttachments[0].loadAction = .dontCare
            render.colorAttachments[0].storeAction = .store
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: render) else { throw Failure.resource }
            encoder.setRenderPipelineState(blur)
            encoder.setFragmentTexture(input, index: 0)
            var offset = (Float(pass) + 0.5) * 0.65
            encoder.setFragmentBytes(&offset, length: MemoryLayout<Float>.size, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            input = output
        }
        commands.commit()
        return input
    }

    @discardableResult
    func render(source: MTLTexture, target: MTLTexture, time: Float, drawable: CAMetalDrawable? = nil) throws -> MTLCommandBuffer {
        guard let commands = queue.makeCommandBuffer() else { throw Failure.resource }
        let render = MTLRenderPassDescriptor()
        render.colorAttachments[0].texture = target
        render.colorAttachments[0].loadAction = .dontCare
        render.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: render) else { throw Failure.resource }
        encoder.setRenderPipelineState(fluid)
        encoder.setFragmentTexture(source, index: 0)
        var elapsed = time.isFinite ? max(0, time) : 0
        encoder.setFragmentBytes(&elapsed, length: MemoryLayout<Float>.size, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let drawable { commands.present(drawable) }
        commands.commit()
        return commands
    }
}

struct NotchKawarpSurface: NSViewRepresentable {
    let image: CGImage
    let isPlaying: Bool

    func makeNSView(context: Context) -> NotchKawarpView {
        let view = NotchKawarpView()
        view.update(image: image, isPlaying: isPlaying)
        return view
    }

    func updateNSView(_ view: NotchKawarpView, context: Context) { view.update(image: image, isPlaying: isPlaying) }
    static func dismantleNSView(_ view: NotchKawarpView, coordinator: ()) { view.stop() }
}

@MainActor final class NotchKawarpView: MTKView, MTKViewDelegate {
    struct FrameDiagnostics {
        let submittedFrameCount: UInt64
        let renderedElapsed: Float
        let isPaused: Bool
    }
    private let engine = NotchKawarpEngine.shared
    private var source: MTLTexture?
    private var currentImage: CGImage?
    private var requestedAnimation = false
    private var sleeping = false
    private var elapsed: Float = 0
    private var lastFrame: TimeInterval?
    private weak var observedWindow: NSWindow?
    private let workspaceNotifications = NSWorkspace.shared.notificationCenter
    private static let log = Logger(subsystem: "com.speakez.app", category: "Kawarp")
    private var lastDiagnostic: String?
    private var drewFirstFrame = false
    private(set) var submittedFrameCount: UInt64 = 0
    private var lastSubmittedAt: TimeInterval?
    private var firstSubmittedAt: TimeInterval?
    private var reportedCadence = false
    var frameDiagnostics: FrameDiagnostics {
        .init(submittedFrameCount: submittedFrameCount, renderedElapsed: elapsed, isPaused: isPaused)
    }

    init() {
        super.init(frame: .zero, device: NotchKawarpEngine.shared?.device)
        preferredFramesPerSecond = 24
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        framebufferOnly = true
        isPaused = true
        enableSetNeedsDisplay = false
        delegate = self
        wantsLayer = true
        layer?.isOpaque = false
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged(_:)),
            name: NSApplication.didUpdateNotification, object: NSApp)
        let center = workspaceNotifications
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(willSleep(_:)), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(didWake(_:)), name: name, object: nil)
        }
    }

    required init(coder: NSCoder) { fatalError("Programmatic view") }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        if let observedWindow { NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: observedWindow) }
        super.viewDidMoveToWindow()
        observedWindow = window
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged(_:)),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        reconcile()
    }

    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); reconcile() }
    override var isHidden: Bool { didSet { reconcile() } }
    override func layout() { super.layout(); reconcile() }

    func update(image: CGImage, isPlaying: Bool) {
        if currentImage !== image {
            currentImage = image
            source = try? engine?.prepare(image: image)
            drewFirstFrame = false
            reportedCadence = false
            firstSubmittedAt = nil
            lastSubmittedAt = nil
            submittedFrameCount = 0
        }
        requestedAnimation = isPlaying
        reconcile()
    }

    private var canPresent: Bool {
        !sleeping && !isHiddenOrHasHiddenAncestor && window?.isVisible == true
            && window?.occlusionState.contains(.visible) == true
            && source != nil && engine != nil
    }

    private func reconcile() {
        let animated = canPresent && requestedAnimation
        if isPaused == animated { isPaused = !animated }
        if !animated { lastFrame = nil; lastSubmittedAt = nil }
        if canPresent && !drewFirstFrame { draw() }
        let diagnostic = "window=\(window?.windowNumber ?? -1) visible=\(window?.isVisible == true) occlusion=\(window?.occlusionState.rawValue ?? 0) hidden=\(isHiddenOrHasHiddenAncestor) playing=\(requestedAnimation) sleeping=\(sleeping) source=\(source != nil) engine=\(engine != nil) frame=\(Int(bounds.width))x\(Int(bounds.height)) paused=\(isPaused)"
        if diagnostic != lastDiagnostic {
            lastDiagnostic = diagnostic
            Self.log.info("Kawarp presentation: \(diagnostic, privacy: .public)")
            if ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1" { print("KAWARP \(diagnostic)") }
        }
    }

    func stop() { requestedAnimation = false; isPaused = true; lastFrame = nil; lastSubmittedAt = nil }
    @objc private func willSleep(_ notification: Notification) { sleeping = true; reconcile() }
    @objc private func didWake(_ notification: Notification) { sleeping = false; reconcile() }
    @objc private func visibilityChanged(_ notification: Notification) { reconcile() }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { if canPresent { draw() } }

    func draw(in view: MTKView) {
        guard canPresent, let engine, let source else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // MTKView's preferred rate is a hint. Bound actual submissions even if the display chooses 30/60Hz.
        if requestedAnimation, let previous = lastSubmittedAt, now - previous < 1.0 / 24.0 { return }
        guard let drawable = currentDrawable else { return }
        if requestedAnimation {
            if let previous = lastFrame { elapsed += Float(min(0.25, max(0, now - previous))) }
            lastFrame = now
        }
        do {
            try engine.render(source: source, target: drawable.texture, time: elapsed, drawable: drawable)
            lastSubmittedAt = now
            submittedFrameCount += 1
            if firstSubmittedAt == nil { firstSubmittedAt = now }
            if !drewFirstFrame {
                drewFirstFrame = true
                Self.log.info("Kawarp first drawable submitted")
                if ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1" { print("KAWARP first drawable submitted") }
            }
            if !reportedCadence, let first = firstSubmittedAt, now - first >= 2 {
                reportedCadence = true
                if ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1" {
                    let cadence = Double(submittedFrameCount - 1) / (now - first)
                    print("KAWARP cadence frames=\(submittedFrameCount) duration=\(now-first) submittedFPS=\(cadence) renderedElapsed=\(elapsed)")
                    Self.log.info("Kawarp cadence: frames=\(self.submittedFrameCount), submittedFPS=\(cadence), renderedElapsed=\(self.elapsed)")
                }
            }
        }
        catch { stop() }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        workspaceNotifications.removeObserver(self)
    }
}
