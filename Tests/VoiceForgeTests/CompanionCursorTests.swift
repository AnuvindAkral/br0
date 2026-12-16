import CoreGraphics
import Testing
@testable import VoiceForge

@Suite struct CompanionCursorTests {
    @Test func easeEndpointsAndMidpoint() {
        #expect(CursorMotion.easeInOutCubic(0) == 0)
        #expect(CursorMotion.easeInOutCubic(1) == 1)
        #expect(abs(CursorMotion.easeInOutCubic(0.5) - 0.5) < 0.001)
        #expect(CursorMotion.easeInOutCubic(-1) == 0)
        #expect(CursorMotion.easeInOutCubic(2) == 1)
    }

    @Test func durationClamps() {
        #expect(CursorMotion.duration(distance: 0) == 0)
        #expect(CursorMotion.duration(distance: 7) == 0)
        #expect(CursorMotion.duration(distance: 10_000) == 0.90)
        #expect(CursorMotion.duration(distance: 180) > 0.35)
    }

    @Test func positionInterpolates() {
        let from = CGPoint(x: 0, y: 0)
        let to = CGPoint(x: 100, y: 200)
        #expect(CursorMotion.position(from: from, to: to, elapsed: 0, duration: 1) == from)
        #expect(CursorMotion.position(from: from, to: to, elapsed: 1, duration: 1) == to)
        #expect(CursorMotion.position(from: from, to: to, elapsed: 5, duration: 0) == to)
        let mid = CursorMotion.position(from: from, to: to, elapsed: 0.5, duration: 1)
        #expect(abs(mid.x - 50) < 0.01)
        #expect(abs(mid.y - 100) < 0.01)
    }

    @Test func entryPointStartsAboveTargetAndClamps() {
        #expect(CursorMotion.entryPoint(for: CGRect(x: 100, y: 200, width: 40, height: 20)) == CGPoint(x: 120, y: 168))
        #expect(CursorMotion.entryPoint(for: CGRect(x: 100, y: 20, width: 40, height: 20)) == CGPoint(x: 120, y: 8))
    }

    @Test func ringDiameterFitsRect() {
        #expect(CursorMotion.ringDiameter(for: CGRect(x: 0, y: 0, width: 20, height: 20)) == 44)
        #expect(CursorMotion.ringDiameter(for: CGRect(x: 0, y: 0, width: 100, height: 30)) == 116)
        #expect(CursorMotion.ringDiameter(for: CGRect(x: 0, y: 0, width: 400, height: 30)) == 160)
    }

    @Test @MainActor func controllerStartsHidden() {
        let controller = CompanionCursorController()
        #expect(controller.model.visible == false)
        #expect(controller.model.dwelling == false)
    }
}
