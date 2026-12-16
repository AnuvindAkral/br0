import Testing
@testable import VoiceForge

@Suite struct NotchPlaybackQueueTests {
    @Test func commandDuringPollIsRetainedAndDisablesControls() throws {
        var queue = NotchPlaybackQueue()
        let pollStarted = queue.begin(player: .system)
        #expect(pollStarted)
        #expect(queue.isBusy)
        #expect(!queue.controlsDisabled)
        let commandStartedDuringPoll = queue.begin(player: .system, command: .playPause)
        #expect(!commandStartedDuringPoll)
        #expect(queue.controlsDisabled)

        let pending = queue.finish(selectedPlayer: .system)
        let request = try #require(pending)
        #expect(request.player == .system)
        #expect(request.command == .playPause)
        #expect(!queue.isBusy)
        #expect(!queue.controlsDisabled)
        let queuedCommandStarted = queue.begin(player: request.player, command: request.command)
        #expect(queuedCommandStarted)
        #expect(queue.controlsDisabled)
        let extraRequest = queue.finish(selectedPlayer: .system)
        #expect(extraRequest == nil)
        #expect(!queue.isBusy)
        #expect(!queue.controlsDisabled)
    }

    @Test func repeatedPollsCoalesceWithoutDisablingControls() {
        var queue = NotchPlaybackQueue()
        let pollStarted = queue.begin(player: .music)
        #expect(pollStarted)
        for _ in 0..<100 {
            let overlappingPollStarted = queue.begin(player: .music)
            #expect(!overlappingPollStarted)
        }
        #expect(!queue.controlsDisabled)
        let pending = queue.finish(selectedPlayer: .music)
        #expect(pending == nil)
        #expect(!queue.isBusy)
        let nextPollStarted = queue.begin(player: .music)
        #expect(nextPollStarted)
    }

    @Test(arguments: [NotchMediaPlayer.spotify, .off])
    func changedSelectionDiscardsQueuedCommand(selectedPlayer: NotchMediaPlayer) {
        var queue = NotchPlaybackQueue()
        let pollStarted = queue.begin(player: .music)
        #expect(pollStarted)
        let commandStartedDuringPoll = queue.begin(player: .music, command: .next)
        #expect(!commandStartedDuringPoll)
        let staleRequest = queue.finish(selectedPlayer: selectedPlayer)
        #expect(staleRequest == nil)
        #expect(!queue.isBusy)
        #expect(!queue.controlsDisabled)
        let repeatedFinish = queue.finish(selectedPlayer: .music)
        #expect(repeatedFinish == nil)
    }

    @Test func onlyLatestCommandSurvivesAndPollsCannotReplaceIt() throws {
        var queue = NotchPlaybackQueue()
        let commandStarted = queue.begin(player: .system, command: .previous)
        #expect(commandStarted)
        #expect(queue.controlsDisabled)
        let nextStarted = queue.begin(player: .system, command: .next)
        #expect(!nextStarted)
        let shuffleStarted = queue.begin(player: .spotify, command: .shuffle)
        #expect(!shuffleStarted)
        for _ in 0..<100 {
            let pollStarted = queue.begin(player: .spotify)
            #expect(!pollStarted)
        }
        let pending = queue.finish(selectedPlayer: .spotify)
        let request = try #require(pending)
        #expect(request.player == .spotify)
        #expect(request.command == .shuffle)
        #expect(!queue.isBusy)
        #expect(!queue.controlsDisabled)
        let extraRequest = queue.finish(selectedPlayer: .spotify)
        #expect(extraRequest == nil)
    }

    @Test func offNeverStartsOrReplacesPendingWork() throws {
        var queue = NotchPlaybackQueue()
        let offPollStarted = queue.begin(player: .off)
        #expect(!offPollStarted)
        let offCommandStarted = queue.begin(player: .off, command: .playPause)
        #expect(!offCommandStarted)
        #expect(!queue.isBusy)
        #expect(!queue.controlsDisabled)
        let pollStarted = queue.begin(player: .music)
        #expect(pollStarted)
        let nextStarted = queue.begin(player: .music, command: .next)
        #expect(!nextStarted)
        let offShuffleStarted = queue.begin(player: .off, command: .shuffle)
        #expect(!offShuffleStarted)
        let pending = queue.finish(selectedPlayer: .music)
        let request = try #require(pending)
        #expect(request.player == .music)
        #expect(request.command == .next)
        #expect(!queue.isBusy)
        #expect(!queue.controlsDisabled)
    }
}
