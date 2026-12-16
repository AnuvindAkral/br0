struct CommandDictationGesture {
    enum Action: Equatable {
        case startToggle, stopToggle, startHeld, stopHeld
    }

    private struct Press {
        let key: UInt16
        let startedAt: Double
        let wasRecording: Bool
        var startedHold = false
    }

    static let holdDuration = 2.0
    private var currentPress: Press?
    private var previousTap: (key: UInt16, releasedAt: Double)?
    private var blockedUntilRelease = false

    var pendingHoldKey: UInt16? {
        guard !blockedUntilRelease, let press = currentPress,
              !press.wasRecording, !press.startedHold else { return nil }
        return press.key
    }

    mutating func reset() {
        currentPress = nil
        previousTap = nil
        blockedUntilRelease = false
    }

    mutating func cancelChord(commandPressed: Bool) -> Action? {
        let stop = currentPress?.startedHold == true
        currentPress = nil
        previousTap = nil
        blockedUntilRelease = commandPressed
        return stop ? .stopHeld : nil
    }

    mutating func change(key: UInt16, pressed: Bool, commandOnly: Bool, timestamp: Double, isRecording: Bool) -> Action? {
        guard timestamp.isFinite, key == 54 || key == 55 else {
            return cancelChord(commandPressed: pressed)
        }
        if blockedUntilRelease {
            if !pressed { reset() }
            return nil
        }
        guard commandOnly else { return cancelChord(commandPressed: pressed) }
        if pressed {
            if currentPress?.key == key { return nil }
            guard currentPress == nil else { return cancelChord(commandPressed: true) }
            currentPress = Press(key: key, startedAt: timestamp, wasRecording: isRecording)
            return nil
        }
        guard let press = currentPress, press.key == key else {
            reset()
            return nil
        }
        self.currentPress = nil
        if press.startedHold {
            previousTap = nil
            return .stopHeld
        }
        guard (0...0.25).contains(timestamp - press.startedAt) else {
            previousTap = nil
            return nil
        }
        if press.wasRecording && isRecording {
            previousTap = nil
            return .stopToggle
        }
        if let previousTap, previousTap.key == key,
           (0...0.35).contains(timestamp - previousTap.releasedAt) {
            reset()
            return .startToggle
        }
        previousTap = (key, timestamp)
        return nil
    }

    mutating func holdDue(timestamp: Double, isRecording: Bool) -> Action? {
        guard timestamp.isFinite, !blockedUntilRelease, var press = currentPress,
              !press.wasRecording, !press.startedHold, !isRecording,
              timestamp - press.startedAt >= Self.holdDuration else { return nil }
        press.startedHold = true
        currentPress = press
        previousTap = nil
        return .startHeld
    }
}
