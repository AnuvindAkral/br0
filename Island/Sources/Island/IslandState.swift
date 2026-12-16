import Foundation

struct Preferences {
    static let domain = "com.speakez.island"
    static let intervals = [5, 15, 25, 50]

    var hidden: Bool
    var minutes: Int
    var player: Player?

    init(values: [String: Any]) {
        hidden = values["hidden"] as? Bool ?? false
        let duration = values["focusMinutes"] as? Int ?? 25
        minutes = Self.intervals.contains(duration) ? duration : 25
        player = (values["player"] as? String).flatMap(Player.init(rawValue:))
    }

    var values: [String: Any] {
        ["hidden": hidden, "focusMinutes": minutes, "player": player?.rawValue ?? ""]
    }
}

struct FocusTimer {
    enum Phase { case ready, running, paused, finished }
    private(set) var phase = Phase.ready
    private(set) var duration: Int
    private(set) var remaining: Int
    private var deadline: ContinuousClock.Instant?
    private var pausedFor: Duration = .zero

    init(minutes: Int) {
        duration = minutes * 60
        remaining = duration
    }

    var time: String { String(format: "%02d:%02d", remaining / 60, remaining % 60) }
    var action: String {
        switch phase {
        case .ready: "Start"
        case .running: "Pause"
        case .paused: "Resume"
        case .finished: "Restart"
        }
    }

    mutating func toggle(at now: ContinuousClock.Instant) {
        if let deadline {
            tick(at: now)
            guard phase == .running else { return }
            pausedFor = now.duration(to: deadline)
            self.deadline = nil
            phase = .paused
        } else {
            deadline = now + (phase == .paused ? pausedFor : .seconds(duration))
            phase = .running
            tick(at: now)
        }
    }

    // The continuous clock includes sleep. Delayed UI ticks never extend a session.
    mutating func tick(at now: ContinuousClock.Instant) {
        guard let deadline else { return }
        if now >= deadline {
            self.deadline = nil
            phase = .finished
            remaining = 0
        } else {
            let parts = now.duration(to: deadline).components
            remaining = Int(parts.seconds) + (parts.attoseconds > 0 ? 1 : 0)
        }
    }
}

struct IslandLayout: Equatable {
    let frame: CGRect
    let trigger: CGRect
    let cameraDepth: CGFloat
    let headerHeight: CGFloat
    let compact: Bool

    init(screen: CGRect, inset: CGFloat, left: CGRect? = nil, right: CGRect? = nil) {
        let gap: CGRect?
        if let left, let right, right.minX > left.maxX {
            gap = CGRect(x: left.maxX, y: min(left.minY, right.minY),
                         width: right.minX - left.maxX, height: max(left.height, right.height))
        } else {
            gap = nil
        }
        let depth = ceil(max(inset, gap?.height ?? 0))
        cameraDepth = depth
        let width = min(484, screen.width - 16)
        compact = width < 424
        let center = min(screen.maxX - width / 2, max(screen.minX + width / 2, gap?.midX ?? screen.midX))
        // Only use the wings if both have room. With incomplete camera geometry
        // or a narrow display the entire header moves below the safe inset.
        let wing = width / 2 - (gap?.width ?? 0) / 2 - abs(center - (gap?.midX ?? center))
        headerHeight = depth > 0 && (gap == nil || wing < 120) ? depth + 36 : max(36, depth)
        let height = headerHeight + (compact ? 196 : 144)
        frame = CGRect(x: center - width / 2, y: screen.maxY - height, width: width, height: height)
        let hitWidth = depth > 0 ? min(width, (gap?.width ?? 180) + 12) : 88
        let hitHeight = depth > 0 ? depth + 8 : 12
        trigger = CGRect(x: center - hitWidth / 2, y: screen.maxY - hitHeight,
                         width: hitWidth, height: hitHeight)
    }
}

struct RevealState {
    private(set) var expanded = false
    private(set) var pinned = false
    private var waitForExit = false
    private var changedAt: ContinuousClock.Instant?

    mutating func togglePin() {
        pinned.toggle()
        expanded = true
        waitForExit = false
        changedAt = nil
    }

    mutating func dismiss() {
        self = Self()
        waitForExit = true
    }

    mutating func sample(inside: Bool, at now: ContinuousClock.Instant) {
        if !inside { waitForExit = false }
        guard !pinned, !waitForExit, inside != expanded else {
            changedAt = nil
            return
        }
        guard let changedAt else { self.changedAt = now; return }
        if now - changedAt >= .milliseconds(inside ? 180 : 260) {
            expanded = inside
            self.changedAt = nil
        }
    }
}
