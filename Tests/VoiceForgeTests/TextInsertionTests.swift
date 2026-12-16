import AppKit
import ApplicationServices
import Testing
@testable import VoiceForge

@Suite @MainActor struct TextInsertionTests {
    @Test func insertionResolvesToCurrentCursorAfterSelectionDrift() {
        let element = AXUIElementCreateSystemWide()
        let original = TextInserter.Target(pid: 42, element: element,
            selection: .init(location: 0, length: 0, text: nil))
        let current = TextInserter.Target(pid: 42, element: element,
            selection: .init(location: 12, length: 0, text: nil))
        let resolved = TextInserter.resolveTarget(original: original, current: current)
        #expect(resolved?.selection?.location == 12)
    }

    @Test func insertionResolvesToNewlyFocusedField() {
        let originalElement = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        let currentElement = AXUIElementCreateSystemWide()
        let original = TextInserter.Target(pid: 42, element: originalElement, selection: nil)
        let current = TextInserter.Target(pid: 43, element: currentElement,
            selection: .init(location: 3, length: 0, text: nil))
        let resolved = TextInserter.resolveTarget(original: original, current: current)
        #expect(resolved?.pid == 43)
    }

    @Test func insertionRefusesWhenNoCurrentField() {
        let original = TextInserter.Target(pid: 42, element: AXUIElementCreateSystemWide(), selection: nil)
        #expect(TextInserter.resolveTarget(original: original, current: nil) == nil)
        #expect(TextInserter.resolveTarget(original: nil, current: nil) == nil)
    }

    @Test func strictInsertRefusesEmptyOutputInvalidPIDAndFailedValidity() {
        let inserter = TextInserter()
        let element = AXUIElementCreateSystemWide()
        let target = TextInserter.Target(pid: 42, element: element, selection: nil)
        let empty = inserter.insertStrict(output: "", into: target, isValid: { true })
        #expect(!empty)
        #expect(inserter.lastInsertionOutcome == .refused)
        let zero = TextInserter.Target(pid: 0, element: element, selection: nil)
        let invalidPID = inserter.insertStrict(output: "Hello", into: zero, isValid: { true })
        #expect(!invalidPID)
        var checks = 0
        let invalid = inserter.insertStrict(output: "Hello", into: target, isValid: {
            checks += 1
            return false
        })
        #expect(!invalid)
        #expect(checks == 1)
        #expect(!inserter.lastInsertionUsedPaste)
        #expect(inserter.lastInsertionOutcome == .refused)
    }

    @Test func strictInsertRefusesSecureOrNonTextTargetsBeforeWriting() {
        let inserter = TextInserter()
        let target = TextInserter.Target(pid: 42, element: AXUIElementCreateSystemWide(), selection: nil)
        #expect(!TextInserter.isTextEntry(AXUIElementCreateSystemWide()))
        var checks = 0
        let result = inserter.insertStrict(output: "Hello", into: target, isValid: {
            checks += 1
            return true
        })
        #expect(!result)
        #expect(checks == 1)
        #expect(!inserter.lastInsertionUsedPaste)
        #expect(inserter.lastInsertionOutcome == .refused)
    }

    @Test func onlyUnsupportedWritesPermitFallback() {
        #expect(TextInserter.permitsPaste(after: .attributeUnsupported))
        #expect(TextInserter.permitsPaste(after: .notImplemented))
        #expect(!TextInserter.permitsPaste(after: .failure))
        #expect(!TextInserter.permitsPaste(after: .failure, selectedTextIsSettable: true))
        #expect(TextInserter.permitsPaste(after: .failure, selectedTextIsSettable: false))
        for error: AXError in [.success, .cannotComplete, .apiDisabled, .invalidUIElement, .illegalArgument, .noValue] {
            #expect(!TextInserter.permitsPaste(after: error, selectedTextIsSettable: false))
        }
    }

    @Test func privatePastePreservesAllItemsAndRepresentations() throws {
        try checkPrivatePastePreservesAllItemsAndRepresentations(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitPrivatePastePreservesAllItemsAndRepresentations() throws {
        try withPrivatePasteboard(checkPrivatePastePreservesAllItemsAndRepresentations)
    }

    private func checkPrivatePastePreservesAllItemsAndRepresentations(_ board: any TextClipboard) throws {
        let first = NSPasteboardItem()
        try #require(first.setString("Synthetic original", forType: .string))
        let richText = Data(#"{\rtf1\ansi Synthetic original}"#.utf8)
        try #require(first.setData(richText, forType: .rtf))
        let second = NSPasteboardItem()
        let custom = NSPasteboard.PasteboardType("com.example.synthetic")
        try #require(second.setData(Data([8, 7, 6]), forType: custom))
        try #require(board.writeItems([first, second]))
        try #require(board.pasteboardItems?.count == 2)
        var restore: (@MainActor () -> Void)?
        var postedPID: pid_t?
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { pid in
            postedPID = pid
            #expect(board.firstString == "Synthetic dictated text")
            #expect(board.types?.contains(GuardedTextPaste.transientType) == true)
            #expect(!NotchClipboard.accepts(board.types ?? []))
            return true
        }, scheduleRestore: { restore = $0 })

        let inserted = paste.insert("Synthetic dictated text", pid: 42, isStillValid: { true })
        #expect(inserted)
        #expect(postedPID == 42)
        do { let callback = try #require(restore); callback() }
        let items = try #require(board.pasteboardItems)
        try #require(items.count == 2)
        #expect(items[0].string(forType: .string) == "Synthetic original")
        #expect(items[0].data(forType: .rtf) == richText)
        #expect(items[1].data(forType: custom) == Data([8, 7, 6]))
        #expect(!items.flatMap(\.types).contains(GuardedTextPaste.transientType))
    }

    @Test func newCopyWinsOverDelayedRestoration() throws {
        try checkNewCopyWinsOverDelayedRestoration(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitNewCopyWinsOverDelayedRestoration() throws {
        try withPrivatePasteboard(checkNewCopyWinsOverDelayedRestoration)
    }

    private func checkNewCopyWinsOverDelayedRestoration(_ board: any TextClipboard) throws {
        try board.seed("Original fixture")
        var restore: (@MainActor () -> Void)?
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in true }, scheduleRestore: { restore = $0 })
        let inserted = paste.insert("Dictation fixture", pid: 42, isStillValid: { true })
        #expect(inserted)
        try board.seed("User's newer copy fixture")
        let newerCount = board.changeCount
        do { let callback = try #require(restore); callback() }
        #expect(board.firstString == "User's newer copy fixture")
        #expect(board.changeCount == newerCount)
    }

    @Test func changedTargetRollsBackWithoutPosting() throws {
        try checkChangedTargetRollsBackWithoutPosting(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitChangedTargetRollsBackWithoutPosting() throws {
        try withPrivatePasteboard(checkChangedTargetRollsBackWithoutPosting)
    }

    private func checkChangedTargetRollsBackWithoutPosting(_ board: any TextClipboard) throws {
        try board.seed("Original fixture")
        var checks = 0
        var posts = 0
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in posts += 1; return true })
        let inserted = paste.insert("Dictation fixture", pid: 42, isStillValid: {
            checks += 1
            return checks < 3
        })
        #expect(!inserted)
        #expect(checks == 3)
        #expect(posts == 0)
        #expect(board.firstString == "Original fixture")
    }

    @Test func failedDispatchRestoresClipboardImmediately() throws {
        try checkFailedDispatchRestoresClipboardImmediately(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitFailedDispatchRestoresClipboardImmediately() throws {
        try withPrivatePasteboard(checkFailedDispatchRestoresClipboardImmediately)
    }

    private func checkFailedDispatchRestoresClipboardImmediately(_ board: any TextClipboard) throws {
        try board.seed("Original fixture")
        var posts = 0
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in posts += 1; return false })
        let inserted = paste.insert("Dictation fixture", pid: 42, isStillValid: { true })
        #expect(!inserted)
        #expect(posts == 1)
        #expect(board.firstString == "Original fixture")
    }

    @Test func protectedAndPromisedContentDoesNotGetReadOrReplaced() throws {
        try checkProtectedAndPromisedContentDoesNotGetReadOrReplaced(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitProtectedAndPromisedContentDoesNotGetReadOrReplaced() throws {
        try withPrivatePasteboard(checkProtectedAndPromisedContentDoesNotGetReadOrReplaced)
    }

    private func checkProtectedAndPromisedContentDoesNotGetReadOrReplaced(_ board: any TextClipboard) throws {
        for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
                     "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword", "com.apple.filepromise"] {
            _ = board.prepareForNewContents(with: .currentHostOnly)
            let item = NSPasteboardItem()
            try #require(item.setString("Synthetic protected fixture", forType: .string))
            try #require(item.setData(Data(), forType: .init(type)))
            try #require(board.writeItems([item]))
            try #require(board.types?.contains(.init(type)) == true)
            let originalCount = board.changeCount
            var posted = false
            let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in posted = true; return true })
            let inserted = paste.insert("Dictation fixture", pid: 42, isStillValid: { true })
            #expect(!inserted)
            #expect(!posted)
            #expect(board.changeCount == originalCount)
        }
    }

    @Test func largeSnapshotAndOutputAreLeftAlone() throws {
        try checkLargeSnapshotAndOutputAreLeftAlone(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitLargeSnapshotAndOutputAreLeftAlone() throws {
        try withPrivatePasteboard(checkLargeSnapshotAndOutputAreLeftAlone)
    }

    private func checkLargeSnapshotAndOutputAreLeftAlone(_ board: any TextClipboard) throws {
        let item = NSPasteboardItem()
        let size = 4 * 1_024 * 1_024 + 1
        try #require(item.setData(Data(repeating: 0, count: size), forType: .png))
        try #require(board.writeItems([item]))
        try #require(board.pasteboardItems?.first?.data(forType: .png)?.count == size)
        let originalCount = board.changeCount
        var posted = false
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in posted = true; return true })
        let largeSnapshotInsert = paste.insert("Dictation fixture", pid: 42, isStillValid: { true })
        #expect(board.changeCount == originalCount)
        try board.seed("Small fixture")
        let smallCount = board.changeCount
        let largeOutputInsert = paste.insert(String(repeating: "x", count: 256 * 1_024 + 1), pid: 42, isStillValid: { true })
        #expect(!largeSnapshotInsert)
        #expect(!largeOutputInsert)
        #expect(!posted)
        #expect(board.changeCount == smallCount)
    }

    @Test func pendingPasteBlocksAnotherTransaction() throws {
        try checkPendingPasteBlocksAnotherTransaction(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitPendingPasteBlocksAnotherTransaction() throws {
        try withPrivatePasteboard(checkPendingPasteBlocksAnotherTransaction)
    }

    private func checkPendingPasteBlocksAnotherTransaction(_ board: any TextClipboard) throws {
        try board.seed("Original fixture")
        var restore: (@MainActor () -> Void)?
        var posts = 0
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in posts += 1; return true }, scheduleRestore: { restore = $0 })
        let firstInsert = paste.insert("First fixture", pid: 42, isStillValid: { true })
        let secondInsert = paste.insert("Second fixture", pid: 42, isStillValid: { true })
        #expect(firstInsert)
        #expect(!secondInsert)
        #expect(posts == 1)
        do { let callback = try #require(restore); callback() }
        let thirdInsert = paste.insert("Third fixture", pid: 42, isStillValid: { true })
        #expect(thirdInsert)
        #expect(posts == 2)
        do { let callback = try #require(restore); callback() }
    }

    @Test func originallyEmptyClipboardIsRestoredEmpty() throws {
        try checkOriginallyEmptyClipboardIsRestoredEmpty(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitOriginallyEmptyClipboardIsRestoredEmpty() throws {
        try withPrivatePasteboard(checkOriginallyEmptyClipboardIsRestoredEmpty)
    }

    private func checkOriginallyEmptyClipboardIsRestoredEmpty(_ board: any TextClipboard) throws {
        try #require(board.pasteboardItems?.isEmpty == true)
        var restore: (@MainActor () -> Void)?
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in true }, scheduleRestore: { restore = $0 })
        let inserted = paste.insert("Fixture", pid: 42, isStillValid: { true })
        #expect(inserted)
        do { let callback = try #require(restore); callback() }
        #expect(board.pasteboardItems?.isEmpty == true)
        #expect(board.firstString == nil)
    }

    @Test func unreadableClipboardIsNeverTreatedAsEmpty() throws {
        let board = InMemoryClipboard()
        try board.seed("Earlier copy")
        let initial = board.changeCount
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in
            Issue.record("Dispatched without a readable backup")
            return false
        })
        board.allowsReading = false
        let denied = paste.insert("Fixture", pid: 42, isStillValid: { true })
        #expect(!denied)
        #expect(board.firstString == "Earlier copy")
        board.allowsReading = true
        board.pasteboardItems = nil
        let unreadable = paste.insert("Fixture", pid: 42, isStillValid: { true })
        #expect(!unreadable)
        #expect(board.changeCount == initial)
    }

    @Test func failedWritesRestoreOnlyOurEmptyOrTaggedBoard() throws {
        for partial in [false, true] {
            let board = InMemoryClipboard()
            try board.seed("Earlier copy")
            board.failedWrites = [2]
            board.afterWrite = { board, items in
                if partial && board.writes == 2 { board.pasteboardItems = items }
            }
            let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in
                Issue.record("Dispatched a failed write")
                return false
            })
            let inserted = paste.insert("Fixture", pid: 42, isStillValid: { true })
            #expect(!inserted)
            #expect(board.firstString == "Earlier copy")
            #expect(board.writes == 3)
            #expect(board.preparations.allSatisfy { $0 == .currentHostOnly })
        }
    }

    @Test func failedRestoreRetriesOnlyWhileStillEmpty() throws {
        for newerCopy in [false, true] {
            let board = InMemoryClipboard()
            try board.seed("Earlier copy")
            let newer = NSPasteboardItem()
            try #require(newer.setString("Newer copy", forType: .string))
            board.failedWrites = [3]
            board.afterWrite = { board, _ in
                if newerCopy && board.writes == 3 {
                    board.pasteboardItems = [newer]
                    board.changeCount += 1
                }
            }
            let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in true }, scheduleRestore: { $0() })
            let inserted = paste.insert("Fixture", pid: 42, isStillValid: { true })
            #expect(inserted)
            #expect(board.firstString == (newerCopy ? "Newer copy" : "Earlier copy"))
            #expect(board.writes == (newerCopy ? 3 : 4))
        }
    }

    @Test func competingCopyDuringClearStopsTheWrite() throws {
        let board = InMemoryClipboard()
        try board.seed("Earlier copy")
        let newer = NSPasteboardItem()
        try #require(newer.setString("Newer copy", forType: .string))
        board.afterClear = { board in
            board.pasteboardItems = [newer]
            board.changeCount += 1
        }
        let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in
            Issue.record("Dispatched after losing the clipboard")
            return false
        })
        let inserted = paste.insert("Fixture", pid: 42, isStillValid: { true })
        #expect(!inserted)
        #expect(board.writes == 1)
        #expect(board.firstString == "Newer copy")
    }

    @Test func changedPayloadOrLostTokenPreventsDispatch() throws {
        for keepToken in [false, true] {
            let board = InMemoryClipboard()
            try board.seed("Earlier copy")
            board.afterWrite = { board, items in
                guard board.writes == 2 else { return }
                let item = keepToken ? items[0] : NSPasteboardItem()
                #expect(item.setString("Changed text", forType: .string))
                board.pasteboardItems = [item]
            }
            let paste = GuardedTextPaste(pasteboard: board, postPaste: { _ in
                Issue.record("Dispatched unexpected clipboard contents")
                return false
            })
            let inserted = paste.insert("Fixture", pid: 42, isStillValid: { true })
            #expect(!inserted)
            #expect(board.firstString == (keepToken ? "Earlier copy" : "Changed text"))
        }
    }
}
