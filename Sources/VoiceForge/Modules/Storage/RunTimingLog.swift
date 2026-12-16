import Foundation

/// Content-free stage timing for every capture, adapted from Freefall's
/// six-clocks log. Durations and outcome enums only: never transcript text,
/// window titles, file paths, or selections. One rotated generation.
struct RunTimingLog {
    struct Entry: Codable {
        var ts: String
        var kind: String
        var outcome: String
        var transcribeMs: Int
        var cleanMs: Int?
        var insertMs: Int?
        var totalMs: Int
        var rejectedEdit: Bool? = nil
        var prepareMs: Int? = nil
        var saveMs: Int? = nil
        var feedbackMs: Int? = nil
        var copilotQuestionToVisibleMs: Int? = nil
        var copilotOutcome: String? = nil
    }

    let root: URL

    static func live() -> RunTimingLog {
        RunTimingLog(root: LocalStore.shared.root.appendingPathComponent("RunTimings", isDirectory: true))
    }

    private var fileURL: URL { root.appendingPathComponent("runs.jsonl") }

    func append(_ entry: Entry) {
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        if let size = try? fm.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber,
           size.int64Value > 1_000_000 {
            let previous = root.appendingPathComponent("runs.previous.jsonl")
            try? fm.removeItem(at: previous)
            try? fm.moveItem(at: fileURL, to: previous)
        }
        guard let data = try? JSONEncoder().encode(entry),
              var line = String(data: data, encoding: .utf8) else { return }
        line += "\n"
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: fileURL)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
