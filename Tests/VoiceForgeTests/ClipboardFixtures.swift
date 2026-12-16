import AppKit
import Testing
@testable import VoiceForge

@MainActor
final class InMemoryClipboard: TextClipboard {
    var allowsReading = true
    var pasteboardItems: [NSPasteboardItem]? = []
    var changeCount = 0
    var types: [NSPasteboard.PasteboardType]? { pasteboardItems?.flatMap(\.types) }
    var failedWrites: Set<Int> = []
    var afterClear: ((InMemoryClipboard) -> Void)?
    var afterWrite: ((InMemoryClipboard, [NSPasteboardItem]) -> Void)?
    private(set) var writes = 0
    private(set) var preparations: [NSPasteboard.ContentsOptions] = []

    func prepareForNewContents(with options: NSPasteboard.ContentsOptions) -> Int {
        preparations.append(options)
        pasteboardItems = []
        changeCount += 1
        let revision = changeCount
        afterClear?(self)
        return revision
    }

    func writeItems(_ items: [NSPasteboardItem]) -> Bool {
        writes += 1
        let succeeds = !failedWrites.contains(writes)
        if succeeds { pasteboardItems?.append(contentsOf: items) }
        afterWrite?(self, items)
        return succeeds
    }
}

extension TextClipboard {
    var firstString: String? { pasteboardItems?.first?.string(forType: .string) }

    func seed(_ text: String) throws {
        let item = NSPasteboardItem()
        try #require(item.setString(text, forType: .string))
        _ = prepareForNewContents(with: .currentHostOnly)
        try #require(writeItems([item]))
        try #require(firstString == text)
    }
}

// Probe AppKit directly, independently of any production code. Once available,
// every setup/write/read in the actual tests must succeed.
@MainActor private let privatePasteboardAvailable: Bool = {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    let value = "br0 clipboard probe"
    return board.setString(value, forType: .string) && board.string(forType: .string) == value
}()

extension Trait where Self == ConditionTrait {
    static var requiresPrivatePasteboard: Self {
        .enabled("AppKit private pasteboard unavailable. Run on an unlocked Mac desktop.") {
            await privatePasteboardAvailable
        }
    }
}

@MainActor
func withPrivatePasteboard(_ check: (any TextClipboard) throws -> Void) rethrows {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    try check(board)
}
