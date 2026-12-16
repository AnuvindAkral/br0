/// Serializes media reads while keeping one latest explicit playback request.
struct NotchPlaybackQueue {
    struct Request: Sendable {
        let player: NotchMediaPlayer
        let command: NotchPlaybackCommand
    }

    private(set) var isBusy = false
    private var executingCommand = false
    private var pending: Request?

    var controlsDisabled: Bool { executingCommand || pending != nil }

    /// Returns true when the caller should start work immediately.
    mutating func begin(player: NotchMediaPlayer, command: NotchPlaybackCommand? = nil) -> Bool {
        guard player != .off else { return false }
        if isBusy {
            if let command { pending = Request(player: player, command: command) }
            return false
        }
        isBusy = true
        executingCommand = command != nil
        return true
    }

    /// The caller starts any returned request through begin again.
    mutating func finish(selectedPlayer: NotchMediaPlayer) -> Request? {
        let request = pending
        isBusy = false
        executingCommand = false
        pending = nil
        guard selectedPlayer != .off, request?.player == selectedPlayer else { return nil }
        return request
    }
}
