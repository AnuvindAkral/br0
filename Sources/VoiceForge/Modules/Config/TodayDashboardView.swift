import SwiftUI

struct TodayDashboardView: View {
    @ObservedObject var state: AppState
    let openMeetings: () -> Void
    let openTalk: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isCapturing: Bool {
        state.meetingActive || state.systemAudioActive
    }

    private var nextMeeting: ScheduledMeeting? {
        state.calendarMeetings.first
    }

    private var meetingNotePreview: String? {
        guard !state.meetingNotes.isEmpty else { return nil }
        let summary = state.meetingNotes.components(separatedBy: "## Source transcript").first ?? state.meetingNotes
        let cleaned = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : String(cleaned.prefix(520))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                nextMeetingStrip

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        capturePanel.frame(maxWidth: .infinity, alignment: .leading)
                        notesPanel.frame(width: 292)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        capturePanel
                        notesPanel
                    }
                }

                dictationDock
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 22)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .background(SaytuckTheme.canvas)
        .foregroundStyle(SaytuckTheme.ink)
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                title
                Spacer(minLength: 8)
                date
            }
            VStack(alignment: .leading, spacing: 4) {
                title
                date
            }
        }
    }

    private var title: some View {
        Text("Today")
            .font(SaytuckTheme.title()).tracking(-0.3)
            .accessibilityAddTraits(.isHeader)
    }

    private var date: some View {
        Text(Date.now.formatted(date: .complete, time: .omitted))
            .font(SaytuckTheme.overLabel()).monospacedDigit()
            .foregroundStyle(SaytuckTheme.secondary)
    }

    private var nextMeetingStrip: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(SaytuckTheme.icon(15, weight: .medium))
                .foregroundStyle(SaytuckTheme.ink)
                .frame(width: 24)
                .accessibilityHidden(true)

            if let meeting = nextMeeting {
                VStack(alignment: .leading, spacing: 3) {
                    Text(meeting.title)
                        .font(SaytuckTheme.choice(selected: true))
                        .lineLimit(1)
                    Text(meeting.start.formatted(date: .omitted, time: .shortened))
                        .font(SaytuckTheme.metaTabular())
                        .foregroundStyle(SaytuckTheme.secondary)
                }
                Spacer(minLength: 8)
                if meeting.joinURL != nil {
                    Button {
                        state.openMeeting(meeting)
                    } label: {
                        Label("Join", systemImage: "arrow.up.right.square")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.calendarSnapshotReady ? "Nothing scheduled next" : "Calendar isn’t connected yet")
                        .font(.system(size: 15, weight: .medium))
                    Text(state.calendarSnapshotReady ? "Your next meeting will show here." : "Connect Calendar to see what’s coming up.")
                        .font(.system(size: 13))
                        .foregroundStyle(SaytuckTheme.secondary)
                }
                Spacer(minLength: 8)
                Button(state.calendarSnapshotReady ? "Refresh" : "Meetings") {
                    if state.calendarSnapshotReady { state.checkMeetings() }
                    else { openMeetings() }
                }
                .buttonStyle(.plain)
                .foregroundStyle(SaytuckTheme.accent)
                .fixedSize()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 66)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: SaytuckTheme.radiusCard))
        .overlay {
            RoundedRectangle(cornerRadius: SaytuckTheme.radiusCard)
                .strokeBorder(SaytuckTheme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var capturePanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Circle()
                    .fill(isCapturing ? SaytuckTheme.recordingRed : SaytuckTheme.line)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(captureTitle)
                    .font(SaytuckTheme.section())
                Spacer()
                Menu {
                    if state.canRecordBothSources {
                        Button("Record Mac audio only…") { state.toggleSystemAudio() }
                            .disabled(state.captureBusy)
                    }
                    Button("Record microphone only…") { state.toggleMeeting() }
                        .disabled(state.captureBusy)
                    Button("Make notes from an audio file…") { state.transcribeFile(asMeeting: true) }
                        .disabled(state.captureBusy)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(SaytuckTheme.icon(15, weight: .medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .accessibilityLabel("Recording options")
            }

            AudioRibbon(level: Double(state.audioLevel), isActive: isCapturing, reduceMotion: reduceMotion)
                .frame(height: isCapturing ? 32 : 8)

            HStack {
                Button {
                    if state.meetingActive { state.toggleMeeting() }
                    else if state.systemAudioActive { state.toggleSystemAudio() }
                    else { state.toggleSystemAudio(includeMicrophone: state.canRecordBothSources) }
                } label: {
                    Label(captureActionTitle, systemImage: isCapturing ? "stop.fill" : "waveform")
                }
                .buttonStyle(SaytuckPrimaryButton())
                .disabled(state.systemAudioChanging || (!isCapturing && state.captureBusy))

                Spacer(minLength: 8)
                if state.isProcessing || state.systemAudioChanging {
                    ProgressView().controlSize(.small)
                }
                Text(captureDetail)
                    .font(SaytuckTheme.caption())
                    .foregroundStyle(SaytuckTheme.secondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }

            Rectangle()
                .fill(SaytuckTheme.line.opacity(0.8))
                .frame(height: 1)

            if let notes = transcriptPreview {
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.isProcessing ? "Transcribing…" : "Source transcript")
                        .font(SaytuckTheme.overLabel())
                    Text(notes)
                        .font(SaytuckTheme.reading())
                        .lineSpacing(4)
                        .lineLimit(6)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: state.isProcessing ? "text.magnifyingglass" : "lock.fill")
                        .foregroundStyle(SaytuckTheme.companionSignal)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.isProcessing ? "Transcribing on this Mac" : "Transcript appears after you stop")
                            .font(SaytuckTheme.choice(selected: true))
                        Text(state.isProcessing
                             ? "The original recording stays here while br0 prepares your notes."
                             : "Recording is visible and starts only when you choose it.")
                            .font(.system(size: 13))
                            .foregroundStyle(SaytuckTheme.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(SaytuckTheme.line.opacity(0.72), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isCapturing || state.isProcessing)
    }

    private var transcriptPreview: String? {
        if state.isProcessing { return state.partialTranscript.isEmpty ? nil : state.partialTranscript }
        guard !isCapturing, let split = state.meetingNotes.range(of: "\n## Source transcript\n\n", options: .backwards) else { return nil }
        return String(state.meetingNotes[split.upperBound...].prefix(520))
    }

    private var notesPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Meeting summary")
                .font(SaytuckTheme.heading(19))
                .accessibilityAddTraits(.isHeader)

            if let summary = meetingNotePreview {
                Text(summary)
                    .font(.system(size: 14))
                    .lineSpacing(4)
                    .lineLimit(10)
                    .textSelection(.enabled)
                Button("Draft a follow-up") {
                    guard state.assistant.draft.isEmpty, state.assistant.attachedContext == nil else {
                        state.status = "Finish your existing question or clear its source before drafting a follow-up."
                        openTalk()
                        return
                    }
                    state.assistant.attach(label: "Meeting notes", text: state.meetingNotes)
                    state.assistant.draft = "Draft a short follow-up email in my voice. Include a subject, decisions and next steps. Separate requests from agreements and flag anything missing. Check against the source transcript when available."
                    openTalk()
                }
                .buttonStyle(.plain)
                .foregroundStyle(SaytuckTheme.accent)
                .disabled(state.assistant.isReplying)
            } else if state.isProcessing {
                ProgressView("Preparing your notes")
                    .controlSize(.small)
                    .font(.system(size: 13))
            } else {
                Text("Your summary and follow-up points will appear here after a meeting recording is transcribed.")
                    .font(.system(size: 14))
                    .lineSpacing(4)
                    .foregroundStyle(SaytuckTheme.secondary)
                Spacer(minLength: 0)
            }

            Rectangle()
                .fill(SaytuckTheme.line.opacity(0.8))
                .frame(height: 1)

            HStack(spacing: 9) {
                Image(systemName: "doc.text")
                    .foregroundStyle(SaytuckTheme.companionSignal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.meetingNotes.isEmpty ? "Saved on this Mac" : "Meeting notes")
                        .font(.system(size: 13, weight: .medium))
                    Text(state.meetingNotes.isEmpty ? "Nothing recorded yet" : "Open in Meetings or History")
                        .font(.system(size: 12))
                        .foregroundStyle(SaytuckTheme.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .background(SaytuckTheme.source.opacity(0.58), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(SaytuckTheme.line.opacity(0.38), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var dictationDock: some View {
        HStack(spacing: 13) {
            Button {
                state.toggleRecording()
            } label: {
                Image(systemName: state.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(SaytuckTheme.accent, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.isRecording ? "Finish dictation" : "Start dictation")
            .disabled(!state.isRecording && state.captureBusy)

            Text(state.isRecording ? "Listening…" : "Dictate anywhere…")
                .font(.system(size: 15))
                .foregroundStyle(SaytuckTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("⌘⇧D")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(SaytuckTheme.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(SaytuckTheme.canvas, in: RoundedRectangle(cornerRadius: 8))

            Button("Open Talk", action: openTalk)
                .buttonStyle(.plain)
                .foregroundStyle(SaytuckTheme.ink)
                .padding(.horizontal, 13)
                .frame(minHeight: 42)
                .background(SaytuckTheme.canvas, in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(SaytuckTheme.line.opacity(0.8), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }

    private var captureTitle: String {
        if state.isProcessing { return "Transcribing on this Mac" }
        if isCapturing { return "Recording locally" }
        return "Ready when you are"
    }

    private var captureActionTitle: String {
        if state.meetingActive { return "Stop recording" }
        if state.systemAudioActive { return "Stop recording" }
        return state.canRecordBothSources ? "Record meeting" : "Record Mac audio"
    }

    private var captureDetail: String {
        if state.isProcessing { return "Original audio is kept" }
        if state.recordingBothSources { return "Mic + Mac audio" }
        if state.meetingActive { return "Microphone" }
        if state.systemAudioActive { return "Mac audio" }
        return "Local capture"
    }
}

private struct AudioRibbon: View {
    let level: Double
    let isActive: Bool
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isActive || reduceMotion)) { timeline in
            Canvas { context, size in
                let phase = isActive && !reduceMotion ? timeline.date.timeIntervalSinceReferenceDate : 0
                let midpoint = size.height * 0.5
                let normalizedLevel = min(max(level, 0), 1)
                let baseAmplitude = isActive ? 9 + normalizedLevel * 31 : 4

                for ribbon in 0..<3 {
                    var path = Path()
                    let points = 100
                    for point in 0...points {
                        let progress = Double(point) / Double(points)
                        let x = progress * size.width
                        let envelope = pow(max(0, sin(progress * .pi)), 0.7)
                        let frequency = progress * 17 + Double(ribbon) * 0.7
                        let drift = phase * (isActive ? 2.8 : 0)
                        let y = midpoint + sin(frequency + drift) * baseAmplitude * envelope
                        let position = CGPoint(x: x, y: y)
                        if point == 0 { path.move(to: position) }
                        else { path.addLine(to: position) }
                    }
                    let colors = [SaytuckTheme.accent.opacity(0.72), SaytuckTheme.companionSignal.opacity(0.34), SaytuckTheme.accent.opacity(0.28)]
                    context.stroke(path, with: .color(colors[ribbon]), style: StrokeStyle(lineWidth: ribbon == 0 ? 2.2 : 1.2, lineCap: .round))
                }
            }
        }
        .accessibilityLabel(isActive ? "Recording waveform" : "Waveform idle")
    }
}

struct SpeechDictionaryView: View {
    @ObservedObject var state: AppState

    private var phrases: [String] {
        SpeechVocabulary.phrases(from: state.speechVocabulary)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Your words")
                    .font(SaytuckTheme.heading(32))
                    .accessibilityAddTraits(.isHeader)
                Text("Keep names and phrases br0 should recognize when it transcribes your voice. This list stays on this Mac.")
                    .font(.system(size: 15))
                    .foregroundStyle(SaytuckTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .firstTextBaseline) {
                    Text("Personal dictionary")
                        .font(SaytuckTheme.heading(20))
                    Spacer()
                    Text("\(phrases.count) of \(SpeechVocabulary.limit)")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(SaytuckTheme.secondary)
                }

                TextEditor(text: $state.speechVocabulary)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 260)
                    .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(SaytuckTheme.line.opacity(0.75), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .accessibilityLabel("Personal dictionary, one phrase per line")

                Text("One name or phrase per line. Transcription uses the first 100 unique entries.")
                    .font(.system(size: 13))
                    .foregroundStyle(SaytuckTheme.secondary)
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(SaytuckTheme.canvas)
        .foregroundStyle(SaytuckTheme.ink)
    }
}
