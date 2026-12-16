import ApplicationServices
import Foundation

/// Pure policy for chosen-window watching: what may be watched, for how long,
/// and how fast to poll when nothing changes. No capture happens here.
enum AmbientWatchPolicy {
    static let watchTimeLimit: TimeInterval = 25 * 60

    private static let sensitiveBundleFragments = [
        "1password", "lastpass", "bitwarden", "keeper", "dashlane",
        "banking", "chase", "hdfc", "sbi", "icici",
    ]
    private static let sensitiveTitleWords = [
        "password", "verification code", "one-time code", "2fa", "two-factor",
    ]

    static let blocklistKey = "MessagingBlockedBundles"

    static func userBlockedBundles(in defaults: UserDefaults = .standard) -> [String] {
        (defaults.array(forKey: blocklistKey) as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    static func isSensitive(bundleID: String?, title: String?, defaults: UserDefaults = .standard) -> Bool {
        let bundle = (bundleID ?? "").lowercased()
        let windowTitle = (title ?? "").lowercased()
        return sensitiveBundleFragments.contains { bundle.contains($0) }
            || sensitiveTitleWords.contains { windowTitle.contains($0) }
            || userBlockedBundles(in: defaults).contains { bundle.contains($0) }
    }

    /// 5s while changes keep arriving, backing off to a 30s ceiling when the
    /// chosen window is quiet.
    static func backoffInterval(unchangedPolls: Int) -> TimeInterval {
        let steps = min(3, max(0, unchangedPolls - 1))
        return min(30, 5 * pow(2.0, Double(steps)))
    }
}

/// Fresh permission facts for the running copy. Ready states must come from a
/// live probe at display time, never from a cached bool.
protocol DesktopAccessProbe {
    var accessibilityTrusted: Bool { get }
    var screenCaptureAllowed: Bool { get }
}

struct SystemDesktopAccessProbe: DesktopAccessProbe {
    var accessibilityTrusted: Bool { AXIsProcessTrusted() }
    var screenCaptureAllowed: Bool { CGPreflightScreenCaptureAccess() }
}

/// Content-free watch audit: session times, bundle id, and stop reasons only.
/// Never window titles, text, hashes, or selections. One rotated generation.
struct AmbientWatchAuditLog {
    let root: URL

    static func live() -> AmbientWatchAuditLog {
        AmbientWatchAuditLog(root: LocalStore.shared.root.appendingPathComponent("AmbientWatch", isDirectory: true))
    }

    func append(event: String, bundleID: String?, reason: String? = nil) {
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("audit.jsonl")
        if let size = try? fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber,
           size.int64Value > 1_000_000 {
            let previous = root.appendingPathComponent("audit.previous.jsonl")
            try? fm.removeItem(at: previous)
            try? fm.moveItem(at: file, to: previous)
        }
        var entry: [String: String] = [
            "ts": ISO8601DateFormatter().string(from: Date()),
            "event": event,
            "bundle": bundleID ?? "",
        ]
        if let reason { entry["reason"] = reason }
        guard let data = try? JSONSerialization.data(withJSONObject: entry),
              var text = String(data: data, encoding: .utf8) else { return }
        text += "\n"
        if let handle = try? FileHandle(forWritingTo: file) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: file)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
