import Foundation
import Testing
@testable import VoiceForge

@Suite struct Br0OrbTests {
    @Test func asciiUsesTheRealOrbGeometryWithABoundedPrintableGlyphGrid() {
        #expect(Br0Orb.Style.dots.rawValue == "dots")
        #expect(Br0Orb.Style.ascii.rawValue == "ascii")
        for state in Br0Orb.State.allCases {
            for size in [20.0, 64, 128] {
                let geometry = Br0OrbGeometry.frame(state: state, size: size, time: 0.6)
                let cells = Br0OrbGeometry.asciiFrame(dots: geometry, size: size)
                #expect(!cells.isEmpty && cells.count <= (size <= 32 ? 35 : 150))
                #expect(cells.allSatisfy { $0.glyph.utf8.allSatisfy { (33...126).contains($0) } })
                #expect(cells.allSatisfy { $0.x > 0 && $0.x < size && $0.y > 0 && $0.y < size })
                #expect(cells.allSatisfy { $0.fontSize.isFinite && $0.fontSize > 0 })
                #expect(cells == Br0OrbGeometry.asciiFrame(dots: geometry, size: size))
                let later = Br0OrbGeometry.frame(state: state, size: size, time: 1.35)
                #expect(cells != Br0OrbGeometry.asciiFrame(dots: later, size: size))
            }
        }
    }

    @Test func asciiDepthAndInkChooseTheNearestGlyphWithoutInventingUnboundedCells() throws {
        let far = Br0OrbGeometry.Dot(x: 10, y: 10, z: -1, radius: 1, ink: 0.75, alpha: 1)
        let near = Br0OrbGeometry.Dot(x: 10, y: 10, z: 1, radius: 1, ink: 0.02, alpha: 1)
        let invalid = Br0OrbGeometry.Dot(x: .nan, y: .infinity, z: 2, radius: 1, ink: 0, alpha: 1)
        let first = Br0OrbGeometry.asciiFrame(dots: [far, near, invalid], size: 20)
        let reversed = Br0OrbGeometry.asciiFrame(dots: [near, far], size: 20)
        #expect(first == reversed && first.count == 1)
        #expect(try #require(first.first).glyph == "@")
        #expect(try #require(first.first).ink == near.ink)
    }

    @Test func sourceGoldenVectorsPreserveTheDottedWaveAndSmallOrbits() throws {
        // Numeric fixtures from the pinned upstream pure geometry at phase 0.6.
        // They verify the source projection/depth language, independently of Canvas.
        let wave = Br0OrbGeometry.frame(state: .listening, size: 64, time: 0.6)
        #expect(wave.count == 134)
        let first = try #require(wave.first), last = try #require(wave.last)
        #expect(abs(first.x - 29.76421377749709) < 0.0000001)
        #expect(abs(first.y - 35.47232699788197) < 0.0000001)
        #expect(abs(first.z + 23.59208011352827) < 0.0000001)
        #expect(abs(last.radius - 0.8379664369519905) < 0.0000001)
        #expect(abs(last.ink - 0.16016908337934216) < 0.0000001)

        let small = Br0OrbGeometry.frame(state: .listening, size: 20, time: 0.6)
        #expect(small.count == 42)
        #expect(abs(try #require(small.first).x - 9.175249504402695) < 0.0000001)

        let working = Br0OrbGeometry.frame(state: .thinking, size: 20, time: 0.6)
        #expect(working.count == 39)
        #expect(abs(try #require(working.first).z + 7.451958224576837) < 0.0000001)
        #expect(abs(try #require(working.last).radius - 1.321363765206921) < 0.0000001)

        let speaking = Br0OrbGeometry.frame(state: .speaking, size: 20, time: 0.6)
        #expect(speaking.count == 208)
        #expect(abs(try #require(speaking.first).x - 7.795004982380217) < 0.0000001)
        #expect(abs(try #require(speaking.last).z - 7.095161610511612) < 0.0000001)
    }

    @Test func allStatesHaveFiniteBoundedDepthSortedGeometryAndLimitedWork() {
        for state in Br0Orb.State.allCases {
            for size in [20.0, 32, 64, 128] {
                for time in [0.0, 0.6, 12.75, 1_000_000] {
                    let frame = Br0OrbGeometry.frame(state: state, size: size, time: time, level: 1)
                    #expect(!frame.isEmpty && frame.count <= 300)
                    for dot in frame {
                        #expect([dot.x, dot.y, dot.z, dot.radius, dot.ink, dot.alpha].allSatisfy { $0.isFinite })
                        #expect(dot.radius >= 0.3)
                        #expect(dot.x - dot.radius >= -0.0000001)
                        #expect(dot.y - dot.radius >= -0.0000001)
                        #expect(dot.x + dot.radius <= size + 0.0000001)
                        #expect(dot.y + dot.radius <= size + 0.0000001)
                        #expect((0...1).contains(dot.ink) && (0...1).contains(dot.alpha))
                    }
                    #expect(zip(frame, frame.dropFirst()).allSatisfy { $0.z <= $1.z })
                    #expect(Br0OrbGeometry.frame(state: state, size: size, time: time, level: 1) == frame)
                }
            }
        }
    }

    @Test func distinctPhasesMoveWhileTheirStillFrameIsDeterministic() {
        for state in Br0Orb.State.allCases {
            let first = Br0OrbGeometry.frame(state: state, size: 64, time: 0)
            let later = Br0OrbGeometry.frame(state: state, size: 64, time: 0.75)
            #expect(first != later)
            #expect(later == Br0OrbGeometry.frame(state: state, size: 64, time: 0.75))
        }
        #expect(Br0OrbGeometry.frame(state: .listening, size: 64, time: 0.6)
                != Br0OrbGeometry.frame(state: .speaking, size: 64, time: 0.6))
        #expect(Br0OrbGeometry.speed(state: .listening, size: 20) == 3.998)
        #expect(Br0OrbGeometry.speed(state: .listening, size: 64) == 4.388)
    }

    @Test func actualInputLevelOnlyMildlyModulatesTheListeningShape() {
        let quiet = Br0OrbGeometry.frame(state: .listening, size: 64, time: 0.6)
        let loud = Br0OrbGeometry.frame(state: .listening, size: 64, time: 0.6, level: 1)
        #expect(quiet.count == loud.count && quiet != loud)
        #expect(zip(quiet, loud).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) <= 1.1 })
        for state in [Br0Orb.State.thinking, .speaking] {
            #expect(Br0OrbGeometry.frame(state: state, size: 64, time: 0.6, level: 0)
                    == Br0OrbGeometry.frame(state: state, size: 64, time: 0.6, level: 1))
        }
    }

    @Test func malformedAndExtremeInputsCannotExpandWorkOrProduceInvalidPoints() {
        let baseline = Br0OrbGeometry.frame(state: .listening, size: 64, time: 0)
        #expect(Br0OrbGeometry.frame(state: .listening, size: .nan, time: .infinity, level: .nan) == baseline)
        #expect(Br0OrbGeometry.frame(state: .listening, size: .infinity, time: -.infinity, level: -.infinity) == baseline)
        #expect(Br0OrbGeometry.boundedSize(-1_000) == 20)
        #expect(Br0OrbGeometry.boundedSize(1_000_000) == 128)
        #expect(Br0OrbGeometry.frame(state: .listening, size: 64, time: 1, level: 10)
                == Br0OrbGeometry.frame(state: .listening, size: 64, time: 1, level: 1))
    }

    @Test func hiddenOrPausedClockDoesNotAccumulateTimeAndResumeKeepsPhase() {
        var clock = Br0OrbTimebase()
        #expect(clock.value(at: 100) == 0)
        clock.setRunning(true, at: 100)
        #expect(clock.value(at: 101) == 1)
        clock.setRunning(true, at: 101)
        #expect(clock.value(at: 102) == 2)
        clock.setRunning(false, at: 102)
        #expect(clock.value(at: 1_000) == 2)
        clock.setRunning(false, at: 1_001)
        clock.setRunning(true, at: 1_002)
        #expect(clock.value(at: 1_003) == 3)
        clock.setRunning(false, at: .nan)
        #expect(clock.value(at: 1_004) == 4)
        #expect(clock.value(at: .infinity) == 2)
    }
}
