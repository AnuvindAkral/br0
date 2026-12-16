import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// A temporary pasteboard transaction for a cursor whose identity is checked by the caller.
/// Fixtures inject the clipboard and sender, so they never post key events.
@MainActor
final class GuardedTextPaste {
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let ownershipType = NSPasteboard.PasteboardType("com.speakez.app.dictation-paste")
    private static let outputLimit = 256 * 1_024

    private let pasteboard: any TextClipboard
    private let postPaste: @MainActor (pid_t) -> Bool
    private let scheduleRestore: @MainActor (@escaping @MainActor () -> Void) -> Void
    private var pendingToken: String?

    init(pasteboard: any TextClipboard = NSPasteboard.general,
         postPaste: @escaping @MainActor (pid_t) -> Bool = GuardedTextPaste.postCommandV,
         scheduleRestore: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { restore in
             Task { @MainActor in
                 try? await Task.sleep(for: .milliseconds(350))
                 restore()
             }
         }) {
        self.pasteboard = pasteboard
        self.postPaste = postPaste
        self.scheduleRestore = scheduleRestore
    }

    /// True means the guarded shortcut was dispatched, not that the destination acknowledged it.
    func insert(_ text: String, pid: pid_t, isStillValid: @MainActor () -> Bool) -> Bool {
        guard pendingToken == nil, pid > 0, !text.isEmpty, text.utf8.count <= Self.outputLimit else { return false }
        // Reading a lazy provider can reenter the main actor.
        let token = UUID().uuidString
        pendingToken = token
        var dispatched = false
        defer { if !dispatched && pendingToken == token { pendingToken = nil } }

        let item = NSPasteboardItem()
        guard isStillValid(), item.setString(text, forType: .string),
              item.setData(Data(), forType: Self.transientType),
              item.setString(token, forType: Self.ownershipType),
              let snapshot = ClipboardSnapshot(pasteboard), isStillValid(),
              let result = snapshot.replace(with: item) else { return false }
        let ownedCount = result.revision

        let finish: @MainActor () -> Void = { [self] in
            guard pendingToken == token else { return }
            defer { pendingToken = nil }
            guard ownedItem(token: token, changeCount: ownedCount) != nil else { return }
            snapshot.restore(ifUnchangedSince: ownedCount)
        }
        // Snapshotting can invoke a lazy provider or a paste-access dialog. Recheck after it,
        // immediately before the PID-directed key events; never activate the old app for it.
        guard result.written, isStillValid(), let current = ownedItem(token: token, changeCount: ownedCount),
              current.types.contains(Self.transientType), current.string(forType: .string) == text,
              pasteboard.changeCount == ownedCount, postPaste(pid) else {
            finish()
            return false
        }
        dispatched = true
        scheduleRestore(finish)
        return true
    }

    private func ownedItem(token: String, changeCount: Int) -> NSPasteboardItem? {
        guard pasteboard.changeCount == changeCount, let items = pasteboard.pasteboardItems,
              items.count == 1, let item = items.first,
              item.string(forType: Self.ownershipType) == token,
              pasteboard.changeCount == changeCount else { return nil }
        return item
    }

    private static func postCommandV(to pid: pid_t) -> Bool {
        let modifiers = CGEventSource.flagsState(.combinedSessionState)
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              modifiers.intersection([.maskShift, .maskControl, .maskAlternate]).isEmpty,
              !CGEventSource.keyState(.combinedSessionState, key: 9),
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
