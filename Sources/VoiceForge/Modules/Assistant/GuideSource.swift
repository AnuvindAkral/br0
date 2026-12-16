import AppKit
import ImageIO
import PDFKit
@preconcurrency import ScreenCaptureKit
import UniformTypeIdentifiers
import Vision

enum GuideLineSource: String, Equatable, Sendable {
    case ocr, ax, plain
}

/// One recognised line with optional Vision-normalised bounding box
/// (origin bottom-left, 0...1 relative to the captured window image).
struct GuideLine: Equatable, Sendable {
    let text: String
    let boundingBox: CGRect?
    let source: GuideLineSource
}

struct GuideSource: Sendable {
    static let excerptLimit = 6_000
    static let textLimit = 240_000
    static let fileTypes: [UTType] = [.plainText, .json, .commaSeparatedText, .tabSeparatedText, .pdf, .image]
        + [UTType(filenameExtension: "md")].compactMap { $0 }

    let label: String
    let text: String
    var windowID: CGWindowID? = nil
    var windowProcessID: pid_t? = nil
    var capturedWindow = false
    var coverage: String? = nil
    var lines: [GuideLine] = []
    var windowTitle: String? = nil

    static func load(_ url: URL) throws -> GuideSource {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize else { throw GuideSourceError.unreadable }
        let type = UTType(filenameExtension: url.pathExtension)
        let text: String
        var coverage: String?
        var recognized: [GuideLine] = []
        if type?.conforms(to: .pdf) == true {
            guard size <= 25_000_000, let pdf = PDFDocument(url: url), !pdf.isLocked else { throw GuideSourceError.unreadable }
            var pages: [String] = []
            var skipped: [Int] = []
            var characters = 0
            for index in 0..<pdf.pageCount {
                try Task.checkCancellation()
                guard let page = pdf.page(at: index)?.string, !page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    skipped.append(index + 1)
                    continue
                }
                let portion = "Page \(index + 1)\n\(page)"
                characters += portion.count + 2
                guard characters <= textLimit else { throw GuideSourceError.tooLong }
                pages.append(portion)
            }
            text = pages.joined(separator: "\n\n")
            if !skipped.isEmpty {
                coverage = "PDF text extraction omitted \(skipped.count) pages without readable text. First omitted pages: \(skipped.prefix(12).map(String.init).joined(separator: ", "))."
            }
        } else if type?.conforms(to: .image) == true {
            guard size <= 25_000_000,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2_400,
                  ] as CFDictionary) else { throw GuideSourceError.unreadable }
            recognized = try recognizedLines(in: image)
            text = recognized.map(\.text).joined(separator: "\n")
            if CGImageSourceGetCount(source) > 1 {
                coverage = "Read the first image of \(CGImageSourceGetCount(source)). Open the other images separately."
            }
        } else {
            guard size <= 2_000_000 else { throw GuideSourceError.tooLong }
            text = try String(contentsOf: url, encoding: .utf8)
            guard !text.contains("\0") else { throw GuideSourceError.unreadable }
        }
        let readable = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !readable.isEmpty else { throw GuideSourceError.empty }
        guard readable.count <= textLimit else { throw GuideSourceError.tooLong }
        return GuideSource(label: url.lastPathComponent, text: readable, coverage: coverage, lines: recognized)
    }

    static func recognizedLines(in image: CGImage) throws -> [GuideLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: image).perform([request])
        let observations = (request.results ?? []).sorted { lhs, rhs in
            if abs(lhs.boundingBox.midY - rhs.boundingBox.midY) > 0.01 {
                return lhs.boundingBox.midY > rhs.boundingBox.midY
            }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }
        var lines: [GuideLine] = []
        var total = 0
        for observation in observations {
            guard let raw = observation.topCandidates(1).first?.string else { continue }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            guard total + text.count + 1 <= textLimit, lines.count < 300 else { break }
            total += text.count + 1
            lines.append(GuideLine(text: text, boundingBox: observation.boundingBox, source: .ocr))
        }
        guard !lines.isEmpty else { throw GuideSourceError.empty }
        return lines
    }

    static func recognizedText(in image: CGImage) throws -> String {
        let lines = try recognizedLines(in: image)
        return String(lines.map(\.text).joined(separator: "\n").prefix(textLimit))
    }
}

enum GuideSourceError: LocalizedError {
    case unreadable, empty, tooLong, pickerUnavailable, wrongSelection, invalidWindow, sensitiveWindow

    var errorDescription: String? {
        switch self {
        case .unreadable: "Couldn’t read that file. Choose readable text, an unlocked PDF, or a screenshot."
        case .empty: "There’s no readable text in this source. Try a clearer screenshot or paste the relevant text."
        case .tooLong: "This source is too large. Export or paste the messages or pages you want to review."
        case .pickerUnavailable: "Couldn’t open the macOS window picker. You can also open a screenshot or paste text."
        case .wrongSelection: "Choose one window in the macOS picker."
        case .invalidWindow: "Couldn’t read that window. Select it again or open a screenshot."
        case .sensitiveWindow: "That window looks sensitive (password, banking, or verification). br0 will not read it. Choose a different window."
        }
    }
}

@MainActor
final class GuideWindowPicker {
    private var observer: Observer?
    private var restore: (() -> Void)?
    private var capture: Task<Void, Never>?

    func choose(
        _ completion: @escaping @MainActor (Result<GuideSource, Error>) -> Void,
        onSelection: (@MainActor (SCContentFilter) -> Void)? = nil
    ) {
        cancel()
        let picker = SCContentSharingPicker.shared
        let wasActive = picker.isActive
        let previous = picker.defaultConfiguration
        let id = UUID()
        let next = Observer(id: id) { [weak self] result, id in
            guard let self, observer?.id == id, capture == nil else { return }
            switch result {
            case .failure(let error):
                cancel()
                completion(.failure(error))
            case .success(let filter):
                capture = Task { [weak self] in
                    let result: Result<GuideSource, Error>
                    do { result = .success(try await Self.read(filter)) }
                    catch { result = .failure(error) }
                    guard !Task.isCancelled, let self, observer?.id == id else { return }
                    cancel()
                    switch result {
                    case .success: onSelection?(filter)
                    case .failure(let error):
                        if case .empty? = error as? GuideSourceError { onSelection?(filter) }
                    }
                    completion(result)
                }
            }
        }
        observer = next
        restore = {
            picker.remove(next)
            picker.defaultConfiguration = previous
            picker.isActive = wasActive
        }
        var configuration = previous
        configuration.allowedPickerModes = [.singleWindow]
        configuration.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "com.speakez.app"]
        picker.defaultConfiguration = configuration
        picker.add(next)
        picker.isActive = true
        picker.present(using: .window)
    }

    func cancel() {
        capture?.cancel()
        capture = nil
        observer = nil
        restore?()
        restore = nil
    }

    static func read(_ filter: SCContentFilter) async throws -> GuideSource {
        guard filter.style == .window else { throw GuideSourceError.wrongSelection }
        let rect = filter.contentRect
        guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else {
            throw GuideSourceError.invalidWindow
        }
        let scale = min(CGFloat(filter.pointPixelScale), 2_400 / max(rect.width, rect.height))
        guard scale.isFinite, scale > 0 else { throw GuideSourceError.invalidWindow }
        // Refuse sensitive windows before any capture or OCR runs.
        if #available(macOS 15.2, *), filter.includedWindows.count == 1,
           let window = filter.includedWindows.first {
            let bundleID = window.owningApplication
                .flatMap { NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier }
            if AmbientWatchPolicy.isSensitive(bundleID: bundleID, title: window.title) {
                AmbientWatchAuditLog.live().append(event: "watch_refused_sensitive", bundleID: bundleID)
                throw GuideSourceError.sensitiveWindow
            }
        }
        let config = SCStreamConfiguration()
        config.width = max(2, Int((rect.width * scale).rounded(.down)))
        config.height = max(2, Int((rect.height * scale).rounded(.down)))
        config.showsCursor = false
        config.capturesAudio = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        let lines = try await Task.detached(priority: .userInitiated) { try GuideSource.recognizedLines(in: image) }.value
        try Task.checkCancellation()
        let text = String(lines.map(\.text).joined(separator: "\n").prefix(GuideSource.textLimit))
        if #available(macOS 15.2, *), filter.includedWindows.count == 1, let window = filter.includedWindows.first {
            let app = window.owningApplication?.applicationName ?? "Selected window"
            let title = window.title.flatMap { $0.isEmpty ? nil : $0 }
            let label = title.map { "\(app) · \($0)" } ?? app
            return GuideSource(label: label, text: text, windowID: window.windowID,
                               windowProcessID: window.owningApplication?.processID, capturedWindow: true,
                               lines: lines, windowTitle: title)
        }
        return GuideSource(label: "Selected window", text: text, capturedWindow: true)
    }

    private final class Observer: NSObject, SCContentSharingPickerObserver, Sendable {
        let id: UUID
        let receive: @MainActor @Sendable (Result<SCContentFilter, Error>, UUID) -> Void

        init(id: UUID, receive: @escaping @MainActor @Sendable (Result<SCContentFilter, Error>, UUID) -> Void) {
            self.id = id
            self.receive = receive
        }

        func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
            guard stream == nil else { return }
            Task { @MainActor in receive(.failure(CancellationError()), id) }
        }

        func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
            guard stream == nil else { return }
            Task { @MainActor in receive(.success(filter), id) }
        }

        func contentSharingPickerStartDidFailWithError(_ error: Error) {
            Task { @MainActor in receive(.failure(GuideSourceError.pickerUnavailable), id) }
        }
    }
}
