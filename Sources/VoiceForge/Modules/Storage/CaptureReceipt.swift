import Foundation

/// Capture times are recorded before transcription or model processing begins.
/// Imported or recovered audio without a receipt must not acquire an invented start.
struct CaptureReceipt: Codable, Equatable {
    let startedAt: Date
    let endedAt: Date

    init?(startedAt: Date, endedAt: Date) {
        guard startedAt.timeIntervalSinceReferenceDate.isFinite,
              endedAt.timeIntervalSinceReferenceDate.isFinite,
              endedAt >= startedAt else { return nil }
        self.startedAt = startedAt
        self.endedAt = endedAt
    }

    var markdown: String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return "Recorded from: \(formatter.string(from: startedAt))\nStopped at: \(formatter.string(from: endedAt))\n"
    }
}

enum CaptureReceiptError: Error { case invalidRecording, invalidDirectory, invalidReceipt }

/// Receipts travel with the app's recovery export, but never appear as retryable audio.
struct CaptureReceiptStore {
    static let directoryName = "CaptureReceipts"
    let root: URL

    private var directory: URL { root.appendingPathComponent(Self.directoryName, isDirectory: true) }

    func save(_ receipt: CaptureReceipt, for recording: URL) throws {
        let file = try location(for: recording, requireAudio: true)
        guard CaptureReceipt(startedAt: receipt.startedAt, endedAt: receipt.endedAt) != nil else {
            throw CaptureReceiptError.invalidReceipt
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try validateDirectory()
        if FileManager.default.fileExists(atPath: file.path), try load(for: recording) != nil { return }
        try JSONEncoder().encode(receipt).write(to: file, options: .atomic)
    }

    func load(for recording: URL) throws -> CaptureReceipt? {
        let file = try location(for: recording, requireAudio: true)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        try validateDirectory()
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let count = values.fileSize, count <= 4096 else { throw CaptureReceiptError.invalidReceipt }
        let receipt = try JSONDecoder().decode(CaptureReceipt.self, from: Data(contentsOf: file))
        guard CaptureReceipt(startedAt: receipt.startedAt, endedAt: receipt.endedAt) != nil else {
            throw CaptureReceiptError.invalidReceipt
        }
        return receipt
    }

    func remove(for recording: URL) throws {
        let file = try location(for: recording, requireAudio: false)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try validateDirectory()
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw CaptureReceiptError.invalidReceipt }
        try FileManager.default.removeItem(at: file)
    }

    private func location(for recording: URL, requireAudio: Bool) throws -> URL {
        let recovery = root.appendingPathComponent("Recovery", isDirectory: true).standardizedFileURL
        let name = recording.lastPathComponent
        guard recording.deletingLastPathComponent().standardizedFileURL == recovery,
              !name.isEmpty, name.utf8.count <= 192, !name.hasPrefix(".") else {
            throw CaptureReceiptError.invalidRecording
        }
        let parent = try recovery.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard parent.isDirectory == true, parent.isSymbolicLink != true else { throw CaptureReceiptError.invalidRecording }
        if requireAudio {
            let values = try recording.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw CaptureReceiptError.invalidRecording }
        }
        if FileManager.default.fileExists(atPath: directory.path) { try validateDirectory() }
        return directory.appendingPathComponent(name + ".json")
    }

    private func validateDirectory() throws {
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw CaptureReceiptError.invalidDirectory }
    }
}
