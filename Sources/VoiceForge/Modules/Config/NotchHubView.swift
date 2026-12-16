import AppKit
import SwiftUI

struct NotchHubSummary: Equatable {
    struct ClipboardCopyFeedback: Equatable { let entryID: UUID; let succeeded: Bool }
    var time: Date = .now
    var meetingTitle: String?
    var meetingTime: Date?
    var meetingIsInProgress = false
    var joinMeetingID: UUID?
    var joinMeetingProvider: MeetingProvider?
    var calendarNeedsConnection = false
    var status = "Ready"
    var notification: String?
    var mediaTitle: String?
    var mediaDetail: String?
    var mediaBundleID: String?
    var mediaArtworkData: Data? = nil
    var isPlaying = false
    var canPlayPause = false
    var canNext = false
    var canPrevious = false
    var canShuffle = false
    var isShuffled = false
    var clipboardEnabled = false
    var clipboardEntries: [NotchClipboard.Entry] = []
    var clipboardFavorites: [NotchClipboard.Entry] = []
    var clipboardMessage: String?
    var canAskAboutClipboard = false
    var clipboardCopyFeedback: ClipboardCopyFeedback?
    var meetingPrompt: MeetingPromptCandidate?
    var canRecordMeeting = false
    var companionState: Br0Orb.State? = nil
    var look = WingLook()
}

enum NotchHubAction {
    case playPause, next, previous, shuffle, dictate, talk, yap, teach, today, recall, close, connectCalendar
    case joinMeeting(UUID)
    case copyClipboard(UUID), favoriteClipboard(UUID), askAboutClipboard(UUID), clipboardSettings
    case recordMeetingPrompt(UUID), joinMeetingPrompt(UUID), snoozeMeetingPrompt(UUID), dismissMeetingPrompt(UUID)
}

/// Reserve the physical camera, regardless of the artwork and active voice state.
private struct NotchCameraReserve: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(10, rect.height / 2)
        return Path { path in
            path.move(to: rect.origin)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
                              control: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius),
                              control: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

struct NotchHubView: View {
    static let width: CGFloat = 620
    static let height: CGFloat = 178
    static let compactWidth: CGFloat = 580
    private static let horizontalInset: CGFloat = 24

    static func contentHeight(for width: CGFloat) -> CGFloat {
        width < compactWidth ? 210 : height
    }

    static func sidekickStep(for width: CGFloat) -> CGFloat {
        width < compactWidth ? 8 : 14
    }

    static func headerHasRoomForClipboard(contentWidth: CGFloat, cameraWidth: CGFloat) -> Bool {
        cameraWidth <= 0 || (contentWidth - cameraWidth - 12 - 16) / 2 >= 64
    }
    let summary: NotchHubSummary
    let onAction: @MainActor (NotchHubAction) -> Void
    var isPinned = false
    var onTogglePin: @MainActor () -> Void = {}
    var cameraWidth: CGFloat = 0
    var cameraHeight: CGFloat = 0
    var onClipboardVisibilityChange: @MainActor (Bool) -> Void = { _ in }
    var allowsArtworkMotion = true
    @StateObject private var navigation = Navigation()
    @StateObject private var artwork = NotchArtworkCache()
    @FocusState private var focusedClip: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @MainActor private final class Navigation: ObservableObject {
        @Published var showsClipboard = false
        @Published var showsFavorites = false
    }
    static let powder = SaytuckTheme.ink
    static let poppy = SaytuckTheme.accent
    // Solid secondary ink retains contrast over the moving artwork field.
    private let secondary = NotchHubView.powder

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: max(32, cameraHeight))
            GeometryReader { geometry in
                Group {
                    if let prompt = summary.meetingPrompt { meetingPrompt(prompt) }
                    else if navigation.showsClipboard { clipboard }
                    else {
                        dashboard(
                            wide: geometry.size.width >= Self.compactWidth - Self.horizontalInset * 2,
                            showsClipboardShortcut: !Self.headerHasRoomForClipboard(contentWidth: geometry.size.width, cameraWidth: cameraWidth)
                        )
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).transition(.opacity)
            }.padding(.top, 8).padding(.bottom, 12)
        }
        .padding(.horizontal, Self.horizontalInset).foregroundStyle(.white).environment(\.colorScheme, .dark)
        .background(.black)
        .overlay(alignment: .top) {
            if cameraWidth > 0, cameraHeight > 0 {
                NotchCameraReserve()
                    .fill(.black).frame(width: cameraWidth, height: cameraHeight)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : NotchMotion.detail, value: navigation.showsClipboard)
        .animation(reduceMotion ? nil : NotchMotion.detail, value: navigation.showsFavorites)
        .animation(reduceMotion ? nil : NotchMotion.detail, value: summary.meetingPrompt?.id)
        .animation(reduceMotion ? nil : NotchMotion.detail, value: summary.look.layout)
        .onAppear { onClipboardVisibilityChange(navigation.showsClipboard) }
        .onChange(of: summary.mediaArtworkData, initial: true) { _, data in artwork.update(data) }
        .onChange(of: navigation.showsClipboard) { _, visible in onClipboardVisibilityChange(visible) }
        .onDisappear { onClipboardVisibilityChange(false) }
        .accessibilityElement(children: .contain).accessibilityLabel("br0 notch")
    }

    private var header: some View {
        GeometryReader { geometry in
            let showsClipboard = summary.meetingPrompt == nil
                && Self.headerHasRoomForClipboard(contentWidth: geometry.size.width, cameraWidth: cameraWidth)
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    if navigation.showsClipboard && summary.meetingPrompt == nil {
                        localIcon("Back", "chevron.left") { navigation.showsClipboard = false }
                    } else {
                        Button(action: onTogglePin) {
                            HStack(spacing: 7) {
                                Text("br0").font(SaytuckTheme.heading(14))
                                Image(systemName: isPinned ? "pin.fill" : "pin").font(.system(size: 10)).foregroundStyle(Self.powder)
                            }.frame(minHeight: 28).contentShape(Rectangle())
                        }.buttonStyle(NotchQuietButtonStyle())
                        .accessibilityLabel(isPinned ? "Unpin notch" : "Keep notch open")
                        .help(isPinned ? "Unpin notch" : "Keep notch open for keyboard controls")
                    }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity)
                // Leave the measured camera area empty while filling its side wings.
                if cameraWidth > 0 { Color.clear.frame(width: cameraWidth + 12).accessibilityHidden(true) }
                HStack(spacing: 5) {
                    Spacer(minLength: 0)
                    if summary.meetingPrompt == nil && !navigation.showsClipboard &&
                        geometry.size.width - cameraWidth >= 240 {
                        icon("Search saved work", "magnifyingglass", .recall)
                    }
                    if showsClipboard {
                        localIcon(navigation.showsClipboard ? "Show dashboard" : "Clipboard", "paperclip") { navigation.showsClipboard.toggle() }
                            .foregroundStyle(navigation.showsClipboard ? Self.powder : .white)
                    }
                    icon("Close notch", "xmark", .close).keyboardShortcut(.cancelAction)
                }.frame(maxWidth: .infinity)
            }.frame(height: max(32, cameraHeight))
        }
    }

    private func dashboard(wide: Bool, showsClipboardShortcut: Bool) -> some View {
        Group {
            if wide && summary.look.layout == .relay {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 16) {
                        playback(compact: false, strip: true)
                        talkControl(compact: false).frame(width: 72)
                    }.frame(height: 90)
                    HStack(spacing: 9) {
                        localIcon("Today", "calendar") { onAction(.today) }.foregroundStyle(Self.powder)
                        if let time = summary.meetingTime { meetingTime(time) }
                        Text(calendarHeadline).font(.system(size: 13, weight: .medium))
                            .lineLimit(1).help(calendarHeadline)
                        Spacer(minLength: 0)
                        meetingAction
                    }.frame(height: 30)
                    quickActions(includesTalk: false)
                }
            } else if wide {
                GeometryReader { geometry in
                    let gap: CGFloat = 16
                    let orbWidth: CGFloat = 72
                    let mediaWidth = max(0, (geometry.size.width - gap * 2 - orbWidth) * 0.64)
                    HStack(alignment: .top, spacing: gap) {
                        VStack(alignment: .leading, spacing: 6) {
                            playback(compact: false).frame(maxHeight: .infinity)
                            quickActions(includesTalk: false)
                        }
                        .frame(width: mediaWidth, height: geometry.size.height, alignment: .topLeading)
                        if summary.look.layout == .fold {
                            talkControl(compact: false).frame(width: orbWidth, height: 122)
                        }
                        schedule.padding(.top, 5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        if summary.look.layout == .eclipse {
                            talkControl(compact: false).frame(width: 84, height: 122)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    playback(compact: true).frame(height: 110)
                    HStack(spacing: 7) {
                        localIcon("Today", "calendar") { onAction(.today) }.foregroundStyle(Self.powder)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(calendarHeadline)
                                .font(.system(size: 12, weight: .medium)).lineLimit(1)
                                .help(calendarHeadline)
                            if let time = summary.meetingTime {
                                meetingTime(time)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        meetingAction
                        if showsClipboardShortcut {
                            localIcon("Clipboard", "paperclip") { navigation.showsClipboard = true }
                        }
                    }
                    quickActions()
                }
            }
        }
    }

    private func talkControl(compact: Bool) -> some View {
        NotchTalkControl(state: summary.companionState, compact: compact, allowsMotion: allowsArtworkMotion,
                         style: summary.look.orbStyle, motion: summary.look.orbMotion,
                         short: summary.look.layout == .relay, large: summary.look.layout == .eclipse) {
            onAction(.talk)
        }
    }

    private func quickActions(includesTalk: Bool = true) -> some View {
        HStack(spacing: 8) {
            companion("Type", "keyboard", .dictate)
                .help("Dictate into the focused text field")
            if includesTalk {
                talkControl(compact: true)
            }
            companion("Guide", "cursorarrow", .teach)
                .help("Open the guided-tool flow")
        }
        .buttonStyle(NotchQuietButtonStyle())
        .font(.system(size: 11, weight: .medium))
        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .leading)
    }

    private func playback(compact: Bool, strip: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 12) {
            playerIcon(size: compact ? 56 : 62)
            let layout = strip ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.mediaTitle ?? "Nothing playing")
                        .font(.system(size: strip ? 15 : 14, weight: .medium)).lineLimit(compact ? 1 : 2)
                        .help(summary.mediaTitle ?? "Nothing playing")
                    Text(summary.mediaDetail.flatMap { $0.isEmpty ? nil : $0 } ?? "Open your player")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                        .help(summary.mediaDetail ?? "Open your player")
                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                HStack(spacing: 4) {
                    icon("Previous track", "backward.end.fill", .previous).disabled(!summary.canPrevious)
                    Button { onAction(.playPause) } label: {
                        Image(systemName: summary.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .medium)).frame(width: 34, height: 34)
                            .contentShape(Circle())
                    }
                    .buttonStyle(NotchTransportButtonStyle()).disabled(!summary.canPlayPause)
                    .accessibilityLabel(summary.isPlaying ? "Pause" : "Play")
                    .help(summary.isPlaying ? "Pause" : "Play")
                    icon("Next track", "forward.end.fill", .next).disabled(!summary.canNext)
                    icon(summary.isShuffled ? "Turn shuffle off" : "Turn shuffle on", "shuffle", .shuffle)
                        .foregroundStyle(summary.isShuffled ? Self.powder : .white).disabled(!summary.canShuffle)
                        .help(summary.canShuffle ? "Shuffle" : "This player does not expose shuffle")
                }.accessibilityElement(children: .contain).accessibilityLabel("Playback controls")
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background {
            if let images = artwork.images, summary.look.artwork != .off {
                NotchArtworkBackdrop(image: images.ambient, glow: images.glow,
                                     isPlaying: summary.isPlaying && allowsArtworkMotion && summary.look.artwork != .still)
                    .overlay(Color.black.opacity(summary.look.artwork == .soft ? 0.32 : 0).allowsHitTesting(false))
            } else { Color.white.opacity(0.035) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func playerIcon(size: CGFloat) -> some View {
        if let image = artwork.images?.cover {
            Image(decorative: image, scale: 1).resizable().scaledToFill()
                .frame(width: size, height: size).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .bottomTrailing) {
                    sourceIcon(size: 14).padding(1)
                        .background(.black, in: RoundedRectangle(cornerRadius: 3))
                }
                .accessibilityHidden(false)
                .accessibilityLabel("Album or video cover for \(summary.mediaTitle ?? "current media")")
        } else {
            sourceIcon(size: size)
        }
    }

    @ViewBuilder private func sourceIcon(size: CGFloat) -> some View {
        if let id = summary.mediaBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                .frame(width: size, height: size).accessibilityHidden(true)
        } else {
            Image(systemName: "waveform").font(.system(size: size * 0.65, weight: .medium)).foregroundStyle(Self.powder)
                .frame(width: size, height: size).accessibilityHidden(true)
        }
    }

    private var calendarHeadline: String {
        summary.meetingTitle ?? (summary.calendarNeedsConnection ? "Calendar is off" : "No upcoming events")
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button { onAction(.today) } label: {
                    Label("Today", systemImage: "calendar")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Self.powder).frame(minHeight: 30)
                        .contentShape(Rectangle())
                }.buttonStyle(NotchQuietButtonStyle()).accessibilityLabel("Today").help("Show today's brief")
                Spacer(minLength: 0)
                Text(summary.time, format: .dateTime.weekday(.abbreviated).day())
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(secondary).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(calendarHeadline)
                    .font(.system(size: 14, weight: .medium)).lineLimit(2)
                    .help(calendarHeadline)
                if let time = summary.meetingTime { meetingTime(time) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                meetingAction
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
    }

    private func meetingTime(_ time: Date) -> some View {
        Group {
            if summary.meetingIsInProgress { Text("In progress") }
            else { Text(time, style: .time) }
        }.font(.system(size: 12).monospacedDigit()).foregroundStyle(secondary).lineLimit(1)
    }

    @ViewBuilder private var meetingAction: some View {
        if let id = summary.joinMeetingID, let provider = summary.joinMeetingProvider {
            Button("Join") { onAction(.joinMeeting(id)) }
                .font(.system(size: 12, weight: .medium)).buttonStyle(NotchPrimaryButtonStyle())
                .accessibilityLabel("Join \(provider.displayName)").help("Open the meeting in \(provider.displayName)")
        } else if summary.calendarNeedsConnection {
            Button { onAction(.connectCalendar) } label: {
                Text("Connect Calendar").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Self.powder).frame(minHeight: 28).contentShape(Rectangle())
            }.buttonStyle(NotchQuietButtonStyle())
                .accessibilityLabel("Connect Calendar")
        }
    }

    private func meetingPrompt(_ candidate: MeetingPromptCandidate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "video.badge.waveform").foregroundStyle(Self.powder).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(candidate.meeting.title).font(.system(size: 15, weight: .medium)).lineLimit(2)
                                .help(candidate.meeting.title)
                            Text("Record this meeting?").font(.system(size: 13)).foregroundStyle(secondary)
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Record your microphone and Mac audio after everyone agrees. Stop anytime in br0.")
                        .font(.system(size: 12)).foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    meetingPromptPrimaryActions(candidate)
                    Spacer(minLength: 10)
                    meetingPromptSecondaryActions(candidate)
                }
                VStack(alignment: .leading, spacing: 8) {
                    meetingPromptPrimaryActions(candidate)
                    HStack {
                        Spacer(minLength: 0)
                        meetingPromptSecondaryActions(candidate)
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
                .controlSize(.regular).font(.system(size: 12, weight: .medium))
        }
    }

    private func meetingPromptPrimaryActions(_ candidate: MeetingPromptCandidate) -> some View {
        HStack(spacing: 10) {
            Button(summary.canRecordMeeting ? "Start recording…" : "Set up recording") { onAction(.recordMeetingPrompt(candidate.presentationID)) }
                .buttonStyle(NotchPrimaryButtonStyle())
                .help("Confirm everyone's consent before starting microphone and Mac audio capture")
            if candidate.meeting.joinURL != nil {
                Button("Join") { onAction(.joinMeetingPrompt(candidate.presentationID)) }.buttonStyle(.bordered)
            }
        }.fixedSize()
    }

    private func meetingPromptSecondaryActions(_ candidate: MeetingPromptCandidate) -> some View {
        HStack(spacing: 10) {
            localIcon("Remind me in a minute", "clock.arrow.circlepath") { onAction(.snoozeMeetingPrompt(candidate.presentationID)) }
            Button("Not now") { onAction(.dismissMeetingPrompt(candidate.presentationID)) }
                .frame(minHeight: 28).buttonStyle(NotchQuietButtonStyle())
        }.fixedSize()
    }

    private var clipboard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Picker("Clipboard collection", selection: $navigation.showsFavorites) {
                    Text("Recent · \(summary.clipboardEntries.count)").tag(false)
                    Text("Favorites · \(summary.clipboardFavorites.count)").tag(true)
                }.pickerStyle(.segmented).labelsHidden().monospacedDigit()
                icon("Clipboard settings", "gearshape", .clipboardSettings)
            }.font(.system(size: 12, weight: .medium))
            if let message = summary.clipboardMessage {
                Text(message).font(.system(size: 12)).foregroundStyle(Self.poppy).lineLimit(2)
            }
            if displayedEntries.isEmpty {
                Text(navigation.showsFavorites ? "Star a clip to keep it here. Up to 10, saved on this Mac."
                     : (summary.clipboardEnabled ? "Your next copy will appear here. Only the last 10 stay in memory."
                        : "Turn on recent copies in Clipboard settings. Favorites stay available."))
                    .font(.system(size: 12)).foregroundStyle(secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else { clipboardList }
        }
    }
    private var displayedEntries: [NotchClipboard.Entry] {
        Array((navigation.showsFavorites ? summary.clipboardFavorites : summary.clipboardEntries).prefix(10))
    }
    private var clipboardList: some View {
        let entries = displayedEntries
        let ids = entries.map(\.id)
        return ScrollViewReader { scroll in
            ScrollView { LazyVStack(spacing: 2) { ForEach(entries) { entry in clipboardRow(entry).id(entry.id) } } }
                .onChange(of: focusedClip) { _, value in if let value { scroll.scrollTo(value) } }
                .onAppear { if isPinned { focusedClip = ids.first } }
                .onChange(of: isPinned) { _, pinned in if pinned { focusedClip = ids.first } }
                .onChange(of: ids) { _, updated in
                    if let focusedClip, !updated.contains(focusedClip) { self.focusedClip = updated.first }
                }
                .onMoveCommand { direction in
                    guard isPinned, direction == .up || direction == .down, !ids.isEmpty else { return }
                    let index = focusedClip.flatMap { ids.firstIndex(of: $0) } ?? (direction == .down ? -1 : 1)
                    focusedClip = ids[min(ids.count - 1, max(0, index + (direction == .up ? -1 : 1)))]
                }
        }
    }
    private func clipboardRow(_ entry: NotchClipboard.Entry) -> some View {
        let feedback = summary.clipboardCopyFeedback.flatMap { $0.entryID == entry.id ? $0.succeeded : nil }
        let favorite = summary.clipboardFavorites.contains { $0.id == entry.id }
        return HStack(spacing: 8) {
            Button { onAction(.copyClipboard(entry.id)) } label: {
                HStack(spacing: 8) {
                    Text(entry.preview).font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 2)
                    if let feedback {
                        Text(feedback ? "Copied" : "Copy failed").font(.system(size: 12, weight: .medium))
                            .foregroundStyle(feedback ? Self.powder : SaytuckTheme.errorRed)
                    } else { Image(systemName: "doc.on.doc").font(.system(size: 12)).foregroundStyle(secondary) }
                }.frame(maxWidth: .infinity, minHeight: 30).contentShape(Rectangle())
            }.buttonStyle(NotchQuietButtonStyle()).focused($focusedClip, equals: entry.id)
            .onKeyPress(.return) {
                guard focusedClip == entry.id else { return .ignored }
                onAction(.copyClipboard(entry.id)); return .handled
            }.accessibilityLabel("Copy \(entry.preview)")
                .accessibilityValue(feedback.map { $0 ? "Copied" : "Copy failed" } ?? "")
                .help("Copy this entry")
            icon(favorite ? "Remove favorite" : "Favorite this clip", favorite ? "star.fill" : "star", .favoriteClipboard(entry.id))
                .foregroundStyle(favorite ? Self.powder : secondary).disabled(!favorite && summary.clipboardFavorites.count >= 10)
                .accessibilityValue(favorite ? "Saved on this Mac" : "Not saved")
                .help(!favorite && summary.clipboardFavorites.count >= 10 ? "All 10 favorites are used. Remove a favorite to save this clip." : (favorite ? "Remove favorite" : "Save this clip on this Mac"))
            Button("Ask") { onAction(.askAboutClipboard(entry.id)) }.font(.system(size: 12, weight: .medium)).foregroundStyle(Self.powder)
                .padding(.horizontal, 6).frame(minHeight: 30).buttonStyle(NotchQuietButtonStyle())
                .disabled(!summary.canAskAboutClipboard).accessibilityLabel("Ask about \(entry.preview)")
        }.padding(.horizontal, 4)
            .background(focusedClip == entry.id ? Self.powder.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7).strokeBorder(focusedClip == entry.id ? Self.powder : .clear, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
    private func companion(_ title: String, _ symbol: String, _ action: NotchHubAction) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).foregroundStyle(Self.powder).accessibilityHidden(true)
                Text(title)
            }.padding(.horizontal, 4).frame(minHeight: 30).contentShape(Rectangle())
        }.accessibilityLabel(title).fixedSize(horizontal: true, vertical: false)
    }
    private func icon(_ title: String, _ symbol: String, _ action: NotchHubAction) -> some View {
        localIcon(title, symbol) { onAction(action) }
    }
    private func localIcon(_ title: String, _ symbol: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 30, height: 30).contentShape(Rectangle())
        }.buttonStyle(NotchQuietButtonStyle()).accessibilityLabel(title).help(title)
    }
}

/// Hover has its own hit area and lifetime. Pointer movement never starts a voice session.
private struct NotchTalkControl: View {
    let state: Br0Orb.State?
    let compact: Bool
    let allowsMotion: Bool
    let style: Br0Orb.Style
    let motion: WingLook.OrbMotion
    let short: Bool
    let large: Bool
    let talk: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @StateObject private var pointer = Pointer()

    @MainActor private final class Pointer: ObservableObject {
        @Published var offset: CGSize?

        func move(_ next: CGSize?) {
            if offset != next { offset = next }
        }
    }

    private var size: CGSize {
        compact ? CGSize(width: state == nil ? 58 : 82, height: 30) : CGSize(width: large ? 84 : 72, height: short ? 88 : 112)
    }
    private var engaged: Bool { state == nil && (focused || pointer.offset != nil) }
    private var moves: Bool { allowsMotion && !reduceMotion && motion != .still }

    var body: some View {
        Group {
            if let state {
                label.accessibilityElement(children: .ignore).accessibilityLabel(state.accessibilityLabel)
            } else {
                Button(action: talk) { label }
                    .buttonStyle(.plain).focused($focused)
                    .accessibilityLabel(compact ? "Talk" : "Talk with br0")
                    .help("Talk it through with br0")
                    .background {
                        NotchPointerHoverRegion(isEnabled: moves && state == nil) { location in
                            guard let location else { pointer.move(nil); return }
                            let x = 2 * location.x / size.width - 1
                            let y = 2 * location.y / size.height - 1
                            let range: CGFloat = compact ? 1 : 2
                            pointer.move(CGSize(width: (min(1, max(-1, x)) * range).rounded(),
                                                height: (min(1, max(-1, y)) * range).rounded()))
                        }
                    }
            }
        }
        .onDisappear { pointer.move(nil) }
        .onChange(of: state) { _, _ in pointer.move(nil) }
        .onChange(of: moves) { _, enabled in if !enabled { pointer.move(nil) } }
    }

    private var label: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            Br0Orb(state: state ?? .listening, size: compact ? 24 : large ? 66 : short ? 50 : 58,
                   isAnimating: moves && (motion == .continuous || engaged || state != nil), style: style)
                .scaleEffect(moves && engaged ? 1.06 : 1)
                .offset(moves && engaged ? pointer.offset ?? .zero : .zero)
                .animation(moves ? RuneOrbHover.animation : nil, value: engaged)
                .animation(moves ? RuneOrbHover.animation : nil, value: pointer.offset)
                .accessibilityHidden(true)
            Text(state.map { $0 == .speaking ? "Speaking" : $0 == .thinking ? "Thinking" : "Listening" } ?? "Talk")
                .font(.system(size: compact ? 11 : 12, weight: .medium))
                .foregroundStyle(engaged || compact ? Color.white : NotchHubView.powder)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
    }
}

private struct NotchTransportButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color.black : Color.white.opacity(0.6))
            .background(isEnabled ? NotchHubView.powder : Color.white.opacity(0.15), in: Circle())
            .overlay { Circle().strokeBorder(isFocused ? Color.white : .clear, lineWidth: 2).allowsHitTesting(false) }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// System prominent buttons dim their background when this nonactivating panel
// isn't key. Keep the primary action readable in both hover and pinned states.
struct NotchPrimaryButtonStyle: ButtonStyle {
    var tint: Color = NotchHubView.poppy
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 11).frame(minHeight: 28)
            .foregroundStyle(isEnabled ? Color.black : Color.white.opacity(0.6))
            .background(isEnabled ? tint : Color.white.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isFocused ? Color.white : .clear, lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct NotchQuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var interaction = Interaction()
    private final class Interaction: ObservableObject {
        @Published var isHovered = false
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(isEnabled ? (configuration.isPressed ? 0.2 : (interaction.isHovered ? 0.1 : 0)) : 0),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(isFocused ? NotchHubView.powder : .clear, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { interaction.isHovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: interaction.isHovered)
    }
}
