import AppKit

/// AppKit owns panel size. Keep SwiftUI out of NSWindow's content-size feedback loop.
@MainActor
func installPanelContent(_ content: NSView, in panel: NSPanel) {
    let container = NSView(frame: panel.contentView?.bounds ?? .zero)
    content.frame = container.bounds
    content.autoresizingMask = [.width, .height]
    container.addSubview(content)
    panel.contentView = container
}
