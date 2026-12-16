import Foundation
import Testing
@testable import Island

@Test func defaultsArePrivateAndOptIn() {
    let options = Preferences(values: ["player": "system", "focusMinutes": -1, "hidden": "yes"])
    #expect(Preferences.domain == "com.speakez.island")
    #expect(options.player == nil)
    #expect(options.minutes == 25)
    #expect(!options.hidden)
    let saved = Preferences(values: ["hidden": true, "player": "Music", "focusMinutes": 50])
    let restored = Preferences(values: saved.values)
    #expect(restored.hidden && restored.minutes == 50 && restored.player == .music)
}

@Test func onlyExplicitConnectionsCanPrompt() {
    for intent in [PlaybackRequest.Intent.connect, .refresh, .command(.playPause)] {
        #expect(PlaybackRequest(intent, selected: nil, expanded: true) == nil)
    }
    for player in Player.allCases {
        #expect(PlaybackRequest(.refresh, selected: player, expanded: false) == nil)
        #expect(PlaybackRequest(.connect, selected: player, expanded: true)?.mayPrompt == true)
        #expect(PlaybackRequest(.refresh, selected: player, expanded: true)?.mayPrompt == false)
        #expect(PlaybackRequest(.command(.next), selected: player, expanded: false)?.mayPrompt == false)
    }
}

@Test func pausePreservesFractionAndSleepCounts() {
    var timer = FocusTimer(minutes: 5)
    let start = ContinuousClock.now
    timer.toggle(at: start)
    timer.toggle(at: start + .milliseconds(1500))
    #expect(timer.time == "04:59" && timer.phase == .paused)
    let resumed = start + .seconds(1000)
    timer.tick(at: resumed)
    #expect(timer.time == "04:59")
    timer.toggle(at: resumed)
    timer.tick(at: resumed + .milliseconds(500))
    #expect(timer.time == "04:58")
    timer.tick(at: resumed + .seconds(301))
    #expect(timer.phase == .finished && timer.time == "00:00")
    timer.toggle(at: resumed + .seconds(320))
    #expect(timer.phase == .running && timer.time == "05:00")
}

@Test func pauseAtExpiryDoesNotRestart() {
    var timer = FocusTimer(minutes: 25)
    let now = ContinuousClock.now
    timer.toggle(at: now)
    timer.toggle(at: now + .seconds(1500))
    #expect(timer.phase == .finished)
}

@Test func hoverRequiresDwellAndRespectsDismissal() {
    var state = RevealState()
    let t = ContinuousClock.now
    state.sample(inside: true, at: t)
    state.sample(inside: true, at: t + .milliseconds(179))
    #expect(!state.expanded)
    state.sample(inside: true, at: t + .milliseconds(180))
    #expect(state.expanded)
    state.togglePin()
    state.sample(inside: false, at: t + .seconds(1))
    state.sample(inside: false, at: t + .seconds(2))
    #expect(state.expanded && state.pinned)
    state.dismiss()
    state.sample(inside: true, at: t + .seconds(3))
    state.sample(inside: true, at: t + .seconds(4))
    #expect(!state.expanded && !state.pinned)
    state.sample(inside: false, at: t + .seconds(5))
    state.sample(inside: true, at: t + .seconds(6))
    state.sample(inside: true, at: t + .seconds(7))
    #expect(state.expanded)
    state.sample(inside: false, at: t + .seconds(8))
    state.sample(inside: false, at: t + .milliseconds(8260))
    #expect(!state.expanded)
}

@Test func topAnchorsOnOffsetDisplays() {
    let screen = CGRect(x: -1440, y: -200, width: 1440, height: 900)
    let regular = IslandLayout(screen: screen, inset: 0)
    #expect(regular.trigger.height == 12)
    #expect(regular.frame.midX == -720 && regular.frame.maxY == 700)
    let layout = IslandLayout(screen: screen, inset: 32,
                              left: CGRect(x: -1440, y: 668, width: 650, height: 32),
                              right: CGRect(x: -610, y: 668, width: 610, height: 32))
    #expect(layout.trigger.midX == -700 && layout.frame.midX == -700)
    #expect(layout.frame.maxY == 700 && layout.trigger.minY == 660)
    #expect(layout.headerHeight == 36)
}

@Test func narrowOrUnknownCameraReservesWholeHeader() {
    let screen = CGRect(x: 0, y: 0, width: 368, height: 800)
    let narrow = IslandLayout(screen: screen, inset: 38,
                              left: CGRect(x: 0, y: 762, width: 84, height: 38),
                              right: CGRect(x: 284, y: 762, width: 84, height: 38))
    #expect(narrow.compact && narrow.frame.width == 352)
    #expect(narrow.headerHeight == 74)
    #expect(IslandLayout(screen: screen, inset: 32).headerHeight == 68)
}

@Test func transparentCornersDoNotHoldTheIslandOpen() {
    let geometry = IslandLayout(screen: CGRect(x: 100, y: -700, width: 1100, height: 700), inset: 0)
    let f = geometry.frame
    #expect(geometry.contains(CGPoint(x: f.midX, y: f.midY)))
    #expect(geometry.contains(CGPoint(x: f.maxX - 48, y: f.maxY - 18)))
    #expect(!geometry.contains(CGPoint(x: f.maxX - 16, y: f.minY + 1)))
    #expect(!geometry.contains(CGPoint(x: f.minX + 1, y: f.midY)))
}

@Test func briefPassesDoNotOpenAndReentryCancelsClose() {
    let t = ContinuousClock.now
    var state = RevealState()
    state.sample(inside: true, at: t)
    state.sample(inside: false, at: t + .milliseconds(120))
    state.sample(inside: true, at: t + .milliseconds(220))
    #expect(!state.expanded)
    state.sample(inside: true, at: t + .milliseconds(420))
    state.sample(inside: false, at: t + .milliseconds(520))
    state.sample(inside: true, at: t + .milliseconds(630))
    state.sample(inside: false, at: t + .seconds(1))
    #expect(state.expanded)
}
