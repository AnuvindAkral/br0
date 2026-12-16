import SwiftUI
import CoreText

private let sage = Color(red: 0.65, green: 0.83, blue: 0.68)
private let poppy = Color(red: 0.95, green: 0.60, blue: 0.49)
private let powder = Color(red: 0.94, green: 0.96, blue: 0.94)
private let muted = Color(red: 0.69, green: 0.74, blue: 0.70)

// The expanded panel and pointer hit test share the same curved shoulders.
private struct Outline: Shape {
    let rest: CGSize
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let width = rest.width + (rect.width - rest.width) * progress
        let height = rest.height + (rect.height - rest.height) * progress
        let shoulder = min(height / 3, 4 + 8 * progress)
        let radius = min(height - shoulder, 8 + 20 * progress)
        let l = rect.midX - width / 2 + shoulder
        let r = rect.midX + width / 2 - shoulder
        var path = Path()
        path.move(to: CGPoint(x: l - shoulder, y: 0))
        path.addQuadCurve(to: CGPoint(x: l, y: shoulder), control: CGPoint(x: l, y: 0))
        path.addLine(to: CGPoint(x: l, y: height - radius))
        path.addQuadCurve(to: CGPoint(x: l + radius, y: height), control: CGPoint(x: l, y: height))
        path.addLine(to: CGPoint(x: r - radius, y: height))
        path.addQuadCurve(to: CGPoint(x: r, y: height - radius), control: CGPoint(x: r, y: height))
        path.addLine(to: CGPoint(x: r, y: shoulder))
        path.addQuadCurve(to: CGPoint(x: r + shoulder, y: 0), control: CGPoint(x: r, y: 0))
        path.closeSubpath()
        return path
    }
}

extension IslandLayout {
    func contains(_ point: CGPoint) -> Bool {
        guard frame.contains(point) else { return false }
        return Outline(rest: trigger.size, progress: 1).path(in: CGRect(origin: .zero, size: frame.size))
            .contains(CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y))
    }
}

struct IslandView: View {
    @ObservedObject var island: IslandController
    let layout: IslandLayout

    var body: some View {
        let open = island.expanded
        ZStack(alignment: .top) {
            Color.black
            if layout.cameraDepth == 0 {
                Capsule().fill(island.focus.phase == .ready ? muted : sage)
                    .frame(width: 32, height: 3).padding(.top, 4)
                    .opacity(open ? 0 : 1)
            }
            VStack(spacing: 0) {
                header.frame(height: 36).frame(height: layout.headerHeight, alignment: .bottom)
                playback.frame(height: layout.compact ? 116 : 64)
                Rectangle().fill(powder.opacity(0.16)).frame(height: 1)
                focus.frame(height: 64)
            }
            .padding(.horizontal, 32)
            .foregroundStyle(powder)
            .font(.system(size: 14, weight: .medium))
            .lineLimit(1)
            .opacity(open ? 1 : 0)
            .accessibilityHidden(!open)
            .allowsHitTesting(open)
        }
        .frame(width: layout.frame.width, height: layout.frame.height)
        .clipShape(Outline(rest: layout.trigger.size, progress: open ? 1 : 0))
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("br0 Island").font(Self.brandFont).foregroundStyle(sage)
            Spacer()
            symbol(island.pinned ? "pin.fill" : "pin", island.pinned ? "Unpin" : "Pin open",
                   color: island.pinned ? sage : nil, action: island.togglePin)
            symbol("chevron.up", "Collapse Island", action: island.dismiss)
        }
    }

    private static let brandFont: Font = {
        let descriptor = CTFontDescriptorCreateWithNameAndSize("BricolageGrotesque-96ptExtraBold" as CFString, 16)
        let medium = CTFontDescriptorCreateCopyWithVariation(descriptor, NSNumber(value: 0x77676874), 500)
        return Font(CTFontCreateWithFontDescriptor(medium, 16, nil))
    }()

    private var playback: some View {
        let player = island.preferences.player
        let track = island.track
        let title = track.flatMap { $0.title.isEmpty ? nil : $0.title } ?? player?.rawValue ?? "Playback"
        let detail: String
        if let issue = island.issue { detail = issue.message }
        else if let track {
            detail = track.artist.isEmpty ? (track.playing ? "Playing" : "Paused") : track.artist
        } else { detail = player == nil ? "Connect a player" : "Checking playback…" }
        let arrangement = layout.compact ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return arrangement {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color(red: 0.18, green: 0.13, blue: 0.12))
                    ForEach([30, 36], id: \.self) { size in
                        Circle().stroke(poppy.opacity(0.45), lineWidth: 1).frame(width: CGFloat(size))
                    }
                    Image(systemName: track?.playing == true ? "waveform" : "music.note")
                        .foregroundStyle(poppy)
                }
                .frame(width: 44, height: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 15, weight: .medium)).help(title)
                    Text(detail).font(.system(size: 12)).foregroundStyle(muted).help(detail)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 4) {
                if let player {
                    if let issue = island.issue {
                        Button(issue == .connect ? "Connect" : "Retry") { island.selectPlayer(player) }
                            .buttonStyle(IslandButton(fill: sage))
                    } else {
                        symbol("backward.fill", "Previous track") { island.command(.previous) }
                        let playing = track?.playing == true
                        symbol(playing ? "pause.fill" : "play.fill", playing ? "Pause playback" : "Play",
                               color: poppy) { island.command(.playPause) }
                        symbol("forward.fill", "Next track") { island.command(.next) }
                    }
                } else {
                    ForEach(Player.allCases, id: \.self) { option in
                        Button(option.rawValue) { island.selectPlayer(option) }
                            .buttonStyle(IslandButton(fill: powder.opacity(0.13), ink: powder))
                            .accessibilityLabel("Connect \(option.rawValue)")
                            .help("Connect \(option.rawValue) to show tracks and control playback")
                    }
                }
            }
            .fixedSize().disabled(island.busy)
        }
    }

    private var focus: some View {
        let timer = island.focus
        return HStack(spacing: 12) {
            ZStack {
                Circle().stroke(sage.opacity(0.22), lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(timer.remaining) / CGFloat(timer.duration))
                    .stroke(sage, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: timer.phase == .finished ? "checkmark" : "timer").foregroundStyle(sage)
            }
            .frame(width: 36, height: 36).padding(4).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(timer.phase == .finished ? "Focus complete" : timer.phase == .paused ? "Paused" : "Focus")
                    .font(.system(size: 12)).foregroundStyle(muted)
                Text(timer.time).font(.system(size: 23, weight: .medium)).monospacedDigit()
            }
            Spacer(minLength: 0)
            symbol("arrow.counterclockwise", "Reset focus timer", action: island.resetFocus)
                .disabled(timer.phase == .ready)
            Button { island.toggleFocus() } label: {
                Text(timer.action).frame(width: 56)
            }
            .buttonStyle(IslandButton(fill: sage))
            .accessibilityLabel("\(timer.action) focus timer")
        }
    }

    private func symbol(_ name: String, _ label: String, color: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 14, weight: .medium))
        }
        .buttonStyle(IslandButton(fill: color ?? .clear, ink: color == nil ? powder : .black, round: true))
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct IslandButton: ButtonStyle {
    let fill: Color
    var ink: Color = .black
    var round = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private final class Interaction: ObservableObject {
        @Published var hovered = false
    }
    @StateObject private var interaction = Interaction()

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ink)
            .padding(.horizontal, round ? 0 : 12)
            .frame(minWidth: 36, minHeight: 36)
            .background(fill, in: Capsule())
            .overlay(Capsule().fill(.white.opacity(interaction.hovered && enabled ? 0.12 : 0)))
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.44)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .onHover { interaction.hovered = $0 }
    }
}
