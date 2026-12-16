import ApplicationServices
import Foundation

/// Chosen-window reading for messaging. OCR stays primary; accessibility text is
/// a bounded, role-restricted supplement with explicit coverage wording.
enum MessagingReader {
    struct Budget: Equatable, Sendable {
        var maxNodes: Int = 500
        var maxDepth: Int = 12
        var maxLines: Int = 120
        var maxCharacters: Int = 6_000
        var timeout: TimeInterval = 0.5
    }

    static let readableRoles: Set<String> = ["AXStaticText", "AXHeading"]
    private static let skippedRoles: Set<String> = ["AXWebArea", "AXSecureTextField"]

    @MainActor
    static func accessibilityLines(from root: AXUIElement, budget: Budget = Budget()) -> [GuideLine] {
        struct Node {
            let element: AXUIElement
            let depth: Int
        }
        var queue: [Node] = [Node(element: root, depth: 0)]
        var index = 0
        var lines: [GuideLine] = []
        var characters = 0
        let deadline = Date().addingTimeInterval(max(0, budget.timeout))
        while index < queue.count, index < budget.maxNodes, lines.count < budget.maxLines, Date() < deadline {
            let node = queue[index]
            index += 1
            let element = node.element
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            let subrole = attribute(element, kAXSubroleAttribute) as? String ?? ""
            if skippedRoles.contains(role) || subrole == (kAXSecureTextFieldSubrole as String) { continue }
            if readableRoles.contains(role) {
                let raw = (attribute(element, kAXValueAttribute) as? String)
                    ?? (attribute(element, kAXTitleAttribute) as? String)
                if let raw {
                    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty, characters + text.count + 1 <= budget.maxCharacters {
                        characters += text.count + 1
                        lines.append(GuideLine(text: String(text.prefix(500)), boundingBox: nil, source: .ax))
                    }
                }
            }
            guard node.depth < budget.maxDepth else { continue }
            let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
            let room = max(0, budget.maxNodes - queue.count)
            for child in children.prefix(room) {
                queue.append(Node(element: child, depth: node.depth + 1))
            }
        }
        return lines
    }

    /// Combines OCR lines with the accessibility supplement, dropping duplicate
    /// lines and keeping the excerpt bounded. Line indices align with the text.
    static func merge(ocr: GuideSource, ax: [GuideLine], limit: Int = GuideSource.excerptLimit) -> GuideSource {
        let ocrLines: [GuideLine]
        if ocr.lines.isEmpty {
            ocrLines = ocr.text.split(whereSeparator: \.isNewline).map {
                GuideLine(text: String($0), boundingBox: nil, source: .ocr)
            }
        } else {
            ocrLines = ocr.lines
        }
        var seen = Set(ocrLines.map { normalise($0.text) })
        var combined = ocrLines
        for line in ax where line.source == .ax {
            let norm = normalise(line.text)
            guard !norm.isEmpty, !seen.contains(norm) else { continue }
            seen.insert(norm)
            combined.append(GuideLine(text: line.text, boundingBox: nil, source: .ax))
        }

        var kept: [GuideLine] = []
        var total = 0
        for line in combined {
            let cost = line.text.count + (kept.isEmpty ? 0 : 1)
            guard total + cost <= limit else { break }
            kept.append(line)
            total += cost
        }
        let text = kept.map(\.text).joined(separator: "\n")
        let ocrCount = kept.filter { $0.source == .ocr }.count
        let axCount = kept.filter { $0.source == .ax }.count
        var parts = ["Read \(ocrCount) line\(ocrCount == 1 ? "" : "s") with screen text recognition."]
        if axCount > 0 {
            parts.append("Added \(axCount) accessibility text line\(axCount == 1 ? "" : "s") as a supplement; it can omit or repeat visible text.")
        } else {
            parts.append("No accessibility text supplement was available for this window.")
        }
        if let coverage = ocr.coverage, !coverage.isEmpty { parts.append(coverage) }
        return GuideSource(label: ocr.label, text: text, windowID: ocr.windowID,
                           windowProcessID: ocr.windowProcessID, capturedWindow: ocr.capturedWindow,
                           coverage: parts.joined(separator: " "), lines: kept, windowTitle: ocr.windowTitle)
    }

    private static let genericTitles: Set<String> = [
        "whatsapp", "whatsapp business", "messages", "imessage", "telegram", "signal", "messenger",
        "slack", "discord", "mail", "gmail", "inbox", "chats", "chat", "search", "new message",
        "google chrome", "safari", "firefox", "arc", "brave", "microsoft edge", "browser",
    ]

    /// Deterministic hint for the chat header shown at the top of the chosen
    /// window. Advisory only: the recipient chip still needs an explicit confirm.
    static func headerText(windowTitle: String?, lines: [GuideLine]) -> String? {
        let topRegion = lines.filter { line in
            guard line.source == .ocr, let box = line.boundingBox else { return false }
            return box.midY >= 0.78
        }.sorted { lhs, rhs in
            let left = lhs.boundingBox?.midY ?? 0
            let right = rhs.boundingBox?.midY ?? 0
            if abs(left - right) > 0.005 { return left > right }
            return (lhs.boundingBox?.minX ?? 0) < (rhs.boundingBox?.minX ?? 0)
        }
        if let top = topRegion.first {
            let cleaned = collapse(top.text)
            if isUsableHeader(cleaned) { return cleaned }
            // A generic top row (for example a chat-list title) must not fall
            // through to lower rows and guess a random conversation.
        }
        guard let title = windowTitle.map(collapse), !title.isEmpty else { return nil }
        let separators = [" — ", " – ", " - ", " | ", " · "]
        let segments = separators.reduce([title]) { parts, separator in
            parts.flatMap { $0.components(separatedBy: separator) }
        }.map(collapse).filter { !$0.isEmpty }
        for segment in segments {
            if isUsableHeader(segment) { return segment }
        }
        return nil
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func isUsableHeader(_ text: String) -> Bool {
        guard !text.isEmpty, text.count <= 60 else { return false }
        let normalised = normalise(text)
        guard !normalised.isEmpty, !genericTitles.contains(normalised) else { return false }
        guard text.split(separator: " ").count <= 6 else { return false }
        guard !text.contains("://"), !text.contains("/"), !text.contains(":") else { return false }
        return true
    }

    private static func normalise(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    @MainActor
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }
}
