import AppKit
import Darwin

/// Keep the descriptor open for the lifetime of the app. An exit, even a crash,
/// releases the kernel lock. Never unlink the file while another copy can open it.
final class Br0Instance {
    private let descriptor: Int32

    init?(root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = root.appendingPathComponent(".br0-instance.lock").path
        let fd = Darwin.open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | O_EXLOCK, 0o600)
        guard fd >= 0 else {
            let problem = errno
            if problem == EWOULDBLOCK { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: problem) ?? .EIO)
        }
        descriptor = fd
    }

    deinit { Darwin.close(descriptor) }

    @MainActor
    static func acquireForLaunch() -> Br0Instance? {
        do {
            let lease = try Br0Instance(root: LocalStore.shared.root)
            // Earlier versions predate the lock, so check for an already-running
            // copy too. Do not interrupt its recording or open its data twice.
            let current = ProcessInfo.processInfo.processIdentifier
            let existing = NSRunningApplication.runningApplications(withBundleIdentifier: "com.speakez.app")
                .first { $0.processIdentifier != current && !$0.isTerminated && $0.isFinishedLaunching }
            if let existing {
                _ = existing.activate(options: [])
                return nil
            }
            return lease
        } catch {
            let alert = NSAlert()
            alert.messageText = "br0 couldn’t start safely"
            alert.informativeText = "Check that br0 can write to Application Support/SpeakEZ, then try again."
            alert.runModal()
            return nil
        }
    }
}
