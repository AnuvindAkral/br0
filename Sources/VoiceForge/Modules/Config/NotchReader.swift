import AppKit
import SwiftUI

/// A local, in-memory reading session. The overlay owns this object so rebuilding
/// its SwiftUI view never loses the current place or restarts playback.
@MainActor
final class NotchReader: ObservableObject {
    struct Line: Identifiable, Equatable {
        /// The UTF-16 offset also lets a resize retain the passage being read.
        let id: Int
        let number: Int
        let text: String
    }

    static let maximumCharacters = 16_000
    static let speedRange: ClosedRange<Double> = 10...60
    static let textSizeRange: ClosedRange<Double> = 16...28
    static let bodyHeight: CGFloat = 178

    @Published private(set) var script = ""
    @Published private(set) var lines: [Line] = []
    @Published private(set) var position: CGFloat = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isHovered = false
    @Published private(set) var isPresented = false
    @Published private(set) var reducedMotion = false
    @Published private(set) var validationMessage: String?
    @Published var speed: Double = 22 {
        didSet {
            let bounded = Self.bounded(speed, within: Self.speedRange, fallback: 22)
            if speed != bounded { speed = bounded }
        }
    }
    @Published var textSize: Double = 22 {
        didSet {
            let bounded = Self.bounded(textSize, within: Self.textSizeRange, fallback: 22)
            if textSize != bounded { textSize = bounded }
            if textSize != oldValue { reflow() }
        }
    }

    private var layoutWidth: CGFloat = 484
    private var layoutTextSize: Double = 22
    private var timer: Timer?
    private var lastTick: TimeInterval?
    private let automaticallyTicks: Bool

    init(automaticallyTicks: Bool = true) {
        self.automaticallyTicks = automaticallyTicks
    }

    var lineHeight: CGFloat {
        let font = NSFont.systemFont(ofSize: layoutTextSize, weight: .medium)
        return ceil(font.ascender - font.descender + font.leading) + 6
    }

    var maximumPosition: CGFloat { CGFloat(max(0, lines.count - 1)) * lineHeight }
    var currentLine: Int { min(max(0, lines.count - 1), Int(position / lineHeight)) }
    var isAtEnd: Bool { !lines.isEmpty && position >= maximumPosition }
    var progress: Double {
        guard !lines.isEmpty else { return 0 }
        return maximumPosition > 0 ? Double(position / maximumPosition) : 1
    }

    var isAutoScrolling: Bool {
        isPlaying && isPresented && !isHovered && !reducedMotion && !isAtEnd
    }

    var status: String {
        if script.isEmpty { return "Local to this Mac" }
        if reducedMotion { return "Manual · Reduce Motion" }
        if isAtEnd { return "End of script" }
        if isPlaying && isHovered { return "Paused while hovering" }
        return isPlaying ? "Reading · hover to pause" : "Paused"
    }

    /// Failed validation leaves the loaded script, position and playback intact.
    @discardableResult
    func load(_ text: String) -> Bool {
        guard text.count <= Self.maximumCharacters else {
            validationMessage = "Use a script with 16,000 characters or fewer."
            return false
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            validationMessage = "Add some text to read."
            return false
        }
        pause()
        script = text
        validationMessage = nil
        position = 0
        reflow(preservingPlace: false)
        return true
    }

    func play() {
        guard !script.isEmpty, maximumPosition > 0 else { return }
        if isAtEnd { position = 0 }
        isPlaying = true
        updateTimer()
    }

    func pause() {
        isPlaying = false
        updateTimer()
    }

    func togglePlayback() { isPlaying ? pause() : play() }

    func restart() {
        pause()
        position = 0
    }

    func seek(lines count: Int) {
        guard !lines.isEmpty else { return }
        position = min(maximumPosition, max(0, position + CGFloat(count) * lineHeight))
        if isAtEnd { pause() }
        lastTick = nil
    }

    /// Hidden/capture transitions pause until another explicit Play.
    func setPresented(_ visible: Bool) {
        guard visible != isPresented else { return }
        isPresented = visible
        if !visible {
            isHovered = false
            pause()
        } else { updateTimer() }
    }

    /// Hover is a temporary suspension, separate from the user's Play/Pause.
    func setHovered(_ hovering: Bool) {
        guard isHovered != hovering else { return }
        isHovered = hovering
        updateTimer()
    }

    func setReducedMotion(_ enabled: Bool) {
        guard reducedMotion != enabled else { return }
        reducedMotion = enabled
        updateTimer()
    }

    func updateLayout(width: CGFloat) {
        guard width.isFinite else { return }
        let next = max(120, min(484, width.rounded(.down)))
        guard next != layoutWidth else { return }
        layoutWidth = next
        reflow()
    }

    func visibleLines(viewportHeight: CGFloat) -> ArraySlice<Line> {
        guard !lines.isEmpty else { return [] }
        let start = currentLine
        let count = max(1, Int(ceil(max(0, viewportHeight) / lineHeight)) + 1)
        return lines[start..<min(lines.count, start + count)]
    }

    /// Uptime is monotonic. Discard long frames after sleep or a blocked run loop
    /// instead of skipping a passage when the app gets CPU time again.
    func tick(at uptime: TimeInterval) {
        guard isAutoScrolling, uptime.isFinite else { lastTick = nil; return }
        let previous = lastTick
        lastTick = uptime
        guard let previous else { return }
        let elapsed = uptime - previous
        guard elapsed > 0, elapsed <= 0.25 else { return }
        position = min(maximumPosition, position + CGFloat(elapsed * speed))
        if isAtEnd { pause() }
    }

    private func updateTimer() {
        lastTick = nil
        guard isAutoScrolling, automaticallyTicks else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] tickTimer in
            guard let self else { tickTimer.invalidate(); return }
            MainActor.assumeIsolated {
                self.tick(at: ProcessInfo.processInfo.systemUptime)
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func reflow(preservingPlace: Bool = true) {
        let anchor = preservingPlace && !lines.isEmpty ? lines[currentLine].id : 0
        layoutTextSize = textSize
        let text = script.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let storage = NSTextStorage(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: textSize, weight: .medium)
        ])
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: layoutWidth, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.lineBreakMode = .byWordWrapping
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let source = text as NSString
        var wrapped: [Line] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) {
            _, _, _, glyphRange, _ in
            let range = manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            var content = source.substring(with: range)
            if content.hasSuffix("\n") { content.removeLast() }
            wrapped.append(Line(id: range.location, number: wrapped.count, text: content))
        }
        if text.hasSuffix("\n") { wrapped.append(Line(id: source.length, number: wrapped.count, text: "")) }
        lines = wrapped
        let retained = lines.lastIndex { $0.id <= anchor } ?? 0
        position = min(maximumPosition, CGFloat(retained) * lineHeight)
        if isAtEnd { pause() }
        lastTick = nil
    }

    private static func bounded(_ value: Double, within range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }
}

/// Body only: the overlay keeps its measured camera area above this view.
struct NotchReaderView: View {
    @ObservedObject var reader: NotchReader
    let onClose: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var editing = Editing()
    @FocusState private var scriptFocused: Bool
    @MainActor private final class Editing: ObservableObject {
        @Published var showingEditor = false
        @Published var script = ""
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text("Reader").font(.system(size: 12, weight: .medium)).foregroundStyle(NotchHubView.powder)
                Text(reader.status).font(.system(size: 11)).foregroundStyle(NotchHubView.powder.opacity(0.85))
                    .lineLimit(1).help(reader.status)
                Spacer(minLength: 0)
                Button(reader.script.isEmpty ? "Add script" : "Edit") { openEditor() }
                    .font(.system(size: 11, weight: .medium)).buttonStyle(ReaderQuietStyle())
                    .accessibilityLabel("Edit reader script")
                icon("Close reader", "xmark") { reader.pause(); onClose() }
            }.frame(height: 24)
            GeometryReader { geometry in
                readingArea(height: geometry.size.height)
                    .onAppear { reader.updateLayout(width: geometry.size.width) }
                    .onChange(of: geometry.size.width) { _, width in reader.updateLayout(width: width) }
            }
            ProgressView(value: reader.progress).tint(NotchHubView.powder)
                .progressViewStyle(.linear).scaleEffect(x: 1, y: 0.5, anchor: .center)
                .accessibilityLabel("Script progress")
            controls
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 10)
        .frame(maxWidth: 520).frame(height: NotchReader.bodyHeight)
        .background(.black).foregroundStyle(.white).environment(\.colorScheme, .dark)
        .onHover { reader.setHovered($0) }
        .onAppear { reader.setReducedMotion(reduceMotion) }
        .onChange(of: reduceMotion) { _, enabled in reader.setReducedMotion(enabled) }
        .onDisappear { reader.setHovered(false) }
        .popover(isPresented: $editing.showingEditor, arrowEdge: .bottom) { editor }
        .accessibilityElement(children: .contain).accessibilityLabel("br0 reader")
    }

    private func readingArea(height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if reader.script.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Keep your script near the camera.").font(.system(size: 17, weight: .medium))
                    Button("Paste script") {
                        if let text = NSPasteboard.general.string(forType: .string) { reader.load(text) }
                        else { reader.load("") }
                    }.font(.system(size: 12, weight: .medium)).buttonStyle(NotchPrimaryButtonStyle())
                    if let message = reader.validationMessage {
                        Text(message).font(.system(size: 11)).foregroundStyle(NotchHubView.poppy)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                ForEach(reader.visibleLines(viewportHeight: height)) { line in
                    Text(line.text.isEmpty ? " " : line.text)
                        .font(.system(size: reader.textSize, weight: .medium))
                        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(line.id == reader.lines[reader.currentLine].id ? Color.white : NotchHubView.powder)
                        .frame(maxWidth: .infinity, minHeight: reader.lineHeight, maxHeight: reader.lineHeight, alignment: .topLeading)
                        .offset(y: CGFloat(line.number) * reader.lineHeight - reader.position + 3)
                }.accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        .contentShape(Rectangle()).focusable(!reader.script.isEmpty).focused($scriptFocused)
        .onTapGesture { if !reader.script.isEmpty { scriptFocused = true } }
        .focusEffectDisabled()
        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(scriptFocused ? NotchHubView.powder : .clear, lineWidth: 1) }
        .onKeyPress(.space) { reader.togglePlayback(); return .handled }
        .onMoveCommand { direction in
            if direction == .up { reader.seek(lines: -1) }
            if direction == .down { reader.seek(lines: 1) }
        }
        .accessibilityElement(children: reader.script.isEmpty ? .contain : .ignore)
        .accessibilityLabel(reader.script.isEmpty ? "Add a script" : "Reader script")
        .accessibilityValue(reader.visibleLines(viewportHeight: height).map(\.text).joined(separator: "\n"))
        .accessibilityAction(named: "Next line") { reader.seek(lines: 1) }
        .accessibilityAction(named: "Previous line") { reader.seek(lines: -1) }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            icon("Previous line", "chevron.up") { reader.seek(lines: -1) }.disabled(reader.position <= 0)
            Button { reader.togglePlayback() } label: {
                Label(reader.isPlaying ? "Pause" : "Play", systemImage: reader.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .medium)).frame(width: 66)
            }.buttonStyle(NotchPrimaryButtonStyle())
                .disabled(reader.lines.count < 2 || (reader.reducedMotion && !reader.isPlaying))
                .accessibilityLabel(reader.isPlaying ? "Pause script" : "Play script")
                .help(reader.reducedMotion ? "Reduce Motion is on. Use Previous line and Next line." : "Move the pointer away to scroll; hover to pause.")
            icon("Next line", "chevron.down") { reader.seek(lines: 1) }.disabled(reader.isAtEnd || reader.lines.isEmpty)
            Spacer(minLength: 0)
            Text("\(Int(reader.speed)) pt/s").font(.system(size: 11).monospacedDigit())
                .foregroundStyle(NotchHubView.powder).accessibilityLabel("Speed \(Int(reader.speed)) points per second")
            Menu {
                Button("Restart script") { reader.restart() }.disabled(reader.script.isEmpty || reader.position == 0)
                Divider()
                Button("Slower") { reader.speed -= 5 }.disabled(reader.speed <= NotchReader.speedRange.lowerBound)
                Button("Faster") { reader.speed += 5 }.disabled(reader.speed >= NotchReader.speedRange.upperBound)
                Divider()
                Button("Smaller text (\(Int(reader.textSize)) pt)") { reader.textSize -= 2 }
                    .disabled(reader.textSize <= NotchReader.textSizeRange.lowerBound)
                Button("Larger text (\(Int(reader.textSize)) pt)") { reader.textSize += 2 }
                    .disabled(reader.textSize >= NotchReader.textSizeRange.upperBound)
            } label: { Image(systemName: "slider.horizontal.3").frame(width: 28, height: 28) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .accessibilityLabel("Reader options").help("Restart, speed and text size")
        }.frame(height: 28)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reader script").font(SaytuckTheme.heading(20))
            TextEditor(text: $editing.script).font(.system(size: 15)).frame(width: 390, height: 180)
                .accessibilityLabel("Script text")
            HStack {
                Text("\(editing.script.count) / 16,000 characters").font(.caption).monospacedDigit()
                    .foregroundStyle(editing.script.count > NotchReader.maximumCharacters ? NotchHubView.poppy : NotchHubView.powder)
                Spacer()
                Button("Cancel") { editing.showingEditor = false }.keyboardShortcut(.cancelAction)
                Button("Use script") { if reader.load(editing.script) { editing.showingEditor = false } }
                    .keyboardShortcut(.defaultAction).buttonStyle(NotchPrimaryButtonStyle())
            }
            if let message = reader.validationMessage {
                Text(message).font(.caption).foregroundStyle(NotchHubView.poppy)
            }
        }.padding(18).environment(\.colorScheme, .dark)
    }

    private func openEditor() {
        reader.pause()
        editing.script = reader.script
        editing.showingEditor = true
    }

    private func icon(_ title: String, _ symbol: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
        }.buttonStyle(ReaderQuietStyle()).accessibilityLabel(title).help(title)
    }
}

private struct ReaderQuietStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @StateObject private var interaction = Interaction()
    private final class Interaction: ObservableObject {
        @Published var hovered = false
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 3).frame(minHeight: 24)
            .contentShape(Rectangle())
            .background(.white.opacity(configuration.isPressed ? 0.2 : interaction.hovered ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isFocused ? NotchHubView.powder : .clear, lineWidth: 1) }
            .opacity(isEnabled ? 1 : 0.4).onHover { interaction.hovered = $0 }
    }
}
