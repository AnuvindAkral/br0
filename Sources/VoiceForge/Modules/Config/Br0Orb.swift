// Native Canvas adaptation of thinking-orbs 0.3.1.
// Copyright (c) 2026 Jakub Antalik. MIT License.
// Pinned upstream: de85557ca220332586d070d8788c0e1d6e877a0d.
// Full notice and compact-rendering changes: ThirdParty/thinking-orbs/.
import Foundation
import SwiftUI

struct Br0Orb: View {
    enum Style: String, CaseIterable, Identifiable, Sendable {
        case dots, ascii
        var id: String { rawValue }
        var label: String { self == .ascii ? "ASCII" : "Dots" }
    }

    enum State: String, CaseIterable, Sendable {
        case listening, thinking, speaking

        var accessibilityLabel: String {
            switch self {
            case .listening: "Listening"
            case .thinking: "Processing on your Mac. Microphone off"
            case .speaking: "br0 is speaking. Microphone off"
            }
        }
    }

    let state: State
    var size: CGFloat = 64
    var level: Double = 0
    var isAnimating = true
    var style: Style = .dots
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var clock = Br0OrbClock()

    var body: some View {
        let dimension = Br0OrbGeometry.boundedSize(Double(size))
        let active = isAnimating && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !active)) { _ in
            Canvas { context, _ in
                let elapsed = clock.timebase.value(at: ProcessInfo.processInfo.systemUptime)
                let time = reduceMotion ? 0.6 : floor(elapsed * 24) / 24 * Br0OrbGeometry.speed(state: state, size: dimension)
                let frame = Br0OrbGeometry.frame(state: state, size: dimension, time: time,
                                                level: reduceMotion ? 0 : clock.level)
                if style == .dots {
                    for dot in frame {
                        let ink = colorScheme == .dark ? 1 - dot.ink : dot.ink
                        let rect = CGRect(x: dot.x - dot.radius, y: dot.y - dot.radius,
                                          width: dot.radius * 2, height: dot.radius * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(Color(white: ink).opacity(dot.alpha)))
                    }
                } else {
                    for cell in Br0OrbGeometry.asciiFrame(dots: frame, size: dimension) {
                        let ink = colorScheme == .dark ? 1 - cell.ink : cell.ink
                        let glyph = Text(cell.glyph)
                            .font(.system(size: cell.fontSize, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color(white: ink).opacity(cell.alpha))
                        context.draw(glyph, at: CGPoint(x: cell.x, y: cell.y), anchor: .center)
                    }
                }
            }
        }
        .frame(width: dimension, height: dimension).clipped()
        .accessibilityElement(children: .ignore).accessibilityLabel(state.accessibilityLabel)
        .onAppear { clock.setRunning(active, level: level) }
        .onDisappear { clock.setRunning(false) }
        .onChange(of: active) { _, running in clock.setRunning(running, level: level) }
        .onChange(of: level) { _, value in if active { clock.updateLevel(value) } }
    }
}

/// A paused view holds its phase. The caller also gates hidden/occluded/sleep states.
struct Br0OrbTimebase: Equatable, Sendable {
    private var stored: Double = 0
    private var startedAt: Double?

    mutating func setRunning(_ running: Bool, at uptime: Double) {
        guard uptime.isFinite, uptime >= 0 else { return }
        if running {
            if startedAt == nil { startedAt = uptime }
        } else if let start = startedAt {
            stored += max(0, uptime - start)
            startedAt = nil
        }
    }

    func value(at uptime: Double) -> Double {
        guard let start = startedAt, uptime.isFinite else { return stored }
        return stored + max(0, uptime - start)
    }
}

@MainActor private final class Br0OrbClock: ObservableObject {
    @Published private(set) var timebase = Br0OrbTimebase()
    @Published private(set) var level: Double = 0
    func setRunning(_ running: Bool, level: Double = 0) {
        if running { updateLevel(level) }
        timebase.setRunning(running, at: ProcessInfo.processInfo.systemUptime)
    }
    func updateLevel(_ value: Double) {
        let bounded = value.isFinite ? min(1, max(0, value)) : 0
        if bounded != level { level = bounded }
    }
}

/// Pure geometry, adapted from the upstream wave, orbits and ribbon frames.
/// At 64pt the two denser modes reduce path samples to keep output under 300 dots.
enum Br0OrbGeometry {
    struct ASCIICell: Equatable, Sendable {
        let x: Double
        let y: Double
        let glyph: String
        let fontSize: Double
        let ink: Double
        let alpha: Double
    }

    struct Dot: Equatable, Sendable {
        let x: Double
        let y: Double
        let z: Double
        let radius: Double
        let ink: Double
        let alpha: Double
    }

    static func boundedSize(_ size: Double) -> Double {
        size.isFinite ? min(128, max(20, size)) : 64
    }

    /// Rasterize the same depth-sorted orb into a small fixed character grid.
    /// The nearest point wins each cell; glyph density follows its actual ink.
    static func asciiFrame(dots: [Dot], size requestedSize: Double) -> [ASCIICell] {
        let size = boundedSize(requestedSize)
        let columns = size <= 32 ? 7 : 15
        let rows = size <= 32 ? 5 : 10
        let width = size / Double(columns), height = size / Double(rows)
        let ramp = Array(" .:-=+*#%@")
        var cells: [Int: Dot] = [:]
        for dot in dots {
            guard [dot.x, dot.y, dot.z, dot.ink, dot.alpha].allSatisfy(\.isFinite),
                  dot.x >= 0, dot.x <= size, dot.y >= 0, dot.y <= size, dot.alpha >= 0.02 else { continue }
            let column = min(columns - 1, Int(dot.x / width))
            let row = min(rows - 1, Int(dot.y / height))
            let key = row * columns + column
            if let previous = cells[key], previous.z > dot.z { continue }
            cells[key] = dot
        }
        return cells.keys.sorted().compactMap { key in
            guard let dot = cells[key] else { return nil }
            let ink = min(1, max(0, dot.ink)), alpha = min(1, max(0, dot.alpha))
            let density = (1 - ink) * alpha
            let index = min(ramp.count - 1, Int((density * Double(ramp.count - 1)).rounded()))
            guard index > 0 else { return nil }
            return ASCIICell(x: (Double(key % columns) + 0.5) * width,
                             y: (Double(key / columns) + 0.5) * height,
                             glyph: String(ramp[index]), fontSize: height * 0.94,
                             ink: ink, alpha: alpha)
        }
    }

    static func speed(state: Br0Orb.State, size: Double) -> Double {
        let small = boundedSize(size) <= 32
        switch state {
        case .listening: return small ? 3.998 : 4.388
        case .thinking: return small ? 3.9 : 1.885
        case .speaking: return small ? 3.12 : 2.34
        }
    }

    static func frame(state: Br0Orb.State, size requestedSize: Double, time: Double, level: Double = 0) -> [Dot] {
        let size = boundedSize(requestedSize)
        let phase = time.isFinite ? max(0, time).truncatingRemainder(dividingBy: 86_400) : 0
        let input = level.isFinite ? min(1, max(0, level)) : 0
        let small = size <= 32
        let dots: [Dot]
        switch state {
        case .listening: dots = wave(size: size, time: phase, small: small, level: input)
        case .thinking: dots = orbits(size: size, time: phase, small: small)
        case .speaking: dots = ribbon(size: size, time: phase, small: small)
        }
        return dots.filter { $0.alpha >= 0.02 }.map { dot in
            let radius = max(0.3, min(size / 8, dot.radius))
            return Dot(x: min(size - radius, max(radius, dot.x)),
                       y: min(size - radius, max(radius, dot.y)), z: dot.z,
                       radius: radius, ink: min(1, max(0, dot.ink)), alpha: min(1, max(0, dot.alpha)))
        }.sorted { $0.z < $1.z }
    }

    private static func project(_ x: Double, _ y: Double, _ z: Double,
                                yaw: Double, tilt: Double, size: Double, scale: Double = 1) -> (Double, Double, Double) {
        let x1 = x * cos(yaw) + z * sin(yaw)
        let z1 = -x * sin(yaw) + z * cos(yaw)
        let y1 = y * cos(tilt) - z1 * sin(tilt)
        let z2 = y * sin(tilt) + z1 * cos(tilt)
        return (size / 2 + x1 * scale, size / 2 - y1 * scale, z2)
    }

    private static func hash(_ a: Double, _ b: Double) -> Double {
        let value = sin(a * 12.9898 + b * 78.233) * 43_758.5453
        return value - floor(value)
    }

    private static func wave(size: Double, time t: Double, small: Bool, level: Double) -> [Dot] {
        let count = small ? 0.105 : 0.341
        let rings = Int((15 * sqrt(count)).rounded())
        let density = Int((40 * sqrt(count)).rounded())
        let radiusScale = pow(size / 300, 0.6) * (small ? 1.6 : 1)
        // The procedural wave conveys capture state. Only real input mildly changes its size.
        let radius = size / 2 * 0.874 * (1 + level * 0.035)
        var dots: [Dot] = []
        for ring in 0...rings {
            let latitude = -Double.pi / 2 + Double(ring) / Double(rings) * Double.pi
            let wave = 0.62 * sin(t * 2.1 - Double(ring) * 0.52)
                + 0.38 * sin(t * 1.27 + Double(ring) * 0.83)
            let r = radius * (0.88 + 0.105 * wave)
            let count = max(1, Int((abs(cos(latitude)) * Double(density)).rounded()))
            for longitude in 0..<count {
                let angle = Double(longitude) / Double(count) * 2 * Double.pi
                let p = project(cos(latitude) * cos(angle) * r, sin(latitude) * r,
                                cos(latitude) * sin(angle) * r, yaw: t * 0.18, tilt: 0.38, size: size)
                let depth = (p.2 / radius + 1) / 2
                let crest = max(0, wave)
                dots.append(Dot(x: p.0, y: p.1, z: p.2,
                    radius: (0.6 + 1.7 * depth) * (1 + 0.4 * crest) * radiusScale,
                    ink: 0.66 - 0.56 * depth - 0.1 * crest, alpha: 1))
            }
        }
        return dots
    }

    private static func orbits(size: Double, time t: Double, small: Bool) -> [Dot] {
        let orbitCount = small ? 3 : 12
        let ghostCount = small ? 10 : 22
        let radiusScale = pow(size / 300, 0.6) * (small ? 2.4 : 1)
        let radius = size / 2 * 0.82
        var dots: [Dot] = []
        for orbit in 0..<orbitCount {
            let h1 = hash(Double(orbit), 1.7), h2 = hash(Double(orbit), 5.2), h3 = hash(Double(orbit), 8.9)
            let r = radius * (0.45 + 0.52 * h1)
            let theta = h1 * 2 * Double.pi, phi = acos(2 * h2 - 1)
            let nx = sin(phi) * cos(theta), ny = cos(phi), nz = sin(phi) * sin(theta)
            let length = max(0.000001, sqrt(ny * ny + nx * nx))
            let ux = -ny / length, uy = nx / length
            let vx = -nz * uy, vy = nz * ux, vz = nx * uy - ny * ux
            func point(_ angle: Double) -> (Double, Double, Double) {
                project((ux * cos(angle) + vx * sin(angle)) * r,
                        (uy * cos(angle) + vy * sin(angle)) * r, vz * sin(angle) * r,
                        yaw: t * 0.12, tilt: 0.3, size: size)
            }
            for ghost in 0..<ghostCount {
                let p = point(Double(ghost) / Double(ghostCount) * 2 * Double.pi)
                let depth = (p.2 / r + 1) / 2
                dots.append(Dot(x: p.0, y: p.1, z: p.2, radius: 0.9 * radiusScale,
                                ink: 0.72, alpha: 0.5 * (0.4 + 0.6 * depth)))
            }
            let speed = (0.25 + 0.55 * h3) * (h3 > 0.5 ? 1 : -1)
            for particle in 0..<3 {
                let p = point(t * speed + Double(particle) / 3 * 2 * Double.pi + h2 * 6)
                let depth = (p.2 / r + 1) / 2
                dots.append(Dot(x: p.0, y: p.1, z: p.2, radius: (1.2 + 1.6 * depth) * radiusScale,
                                ink: 0.3 - 0.22 * depth, alpha: 1))
            }
        }
        return dots
    }

    private static func ribbon(size: Double, time t: Double, small: Bool) -> [Dot] {
        let radius = size / 2 * 0.78
        let radiusScale = pow(size / 300, 0.6) * (small ? 1.073 : 0.85)
        let ghostCount = small ? 8 : 38
        let lanes = small ? 10 : 12
        let segments = small ? 20 : 21
        var dots: [Dot] = []
        let golden = Double.pi * (3 - sqrt(5.0))
        for ghost in 0..<ghostCount {
            let y = 1 - 2 * (Double(ghost) + 0.5) / Double(ghostCount)
            let r = sqrt(1 - y * y), angle = Double(ghost) * golden
            let p = project(r * cos(angle) * radius, y * radius, r * sin(angle) * radius,
                            yaw: 0, tilt: 0.3, size: size)
            let depth = (p.2 / radius + 1) / 2
            dots.append(Dot(x: p.0, y: p.1, z: p.2, radius: 0.8 * radiusScale,
                            ink: 0.78, alpha: 0.1 + 0.22 * depth))
        }
        for lane in 0..<lanes {
            let offset = (Double(lane) - Double(lanes - 1) / 2) * 0.075
            let edge = abs(Double(lane) - Double(lanes - 1) / 2) / max(1, Double(lanes - 1) / 2)
            for segment in 0..<segments {
                let angle = Double(segment) / Double(segments) * 2 * Double.pi
                let wobble = 0.16 * sin(angle * 3 - t * 1.7 + Double(lane) * 0.22)
                    + 0.07 * sin(angle * 5 + t * 1.1)
                let off = offset + wobble
                let x = cos(angle)
                let y = cos(0.55) * sin(angle) - sin(0.55) * off
                let z = sin(0.55) * sin(angle) + cos(0.55) * off
                let length = sqrt(x * x + y * y + z * z)
                let p = project(x / length * radius, y / length * radius, z / length * radius,
                                yaw: 0, tilt: 0.3, size: size)
                let depth = (p.2 / radius + 1) / 2
                dots.append(Dot(x: p.0, y: p.1, z: p.2,
                    radius: (1.1 + 1.7 * depth) * (1 - 0.25 * edge) * radiusScale,
                    ink: 0.52 - 0.44 * depth + 0.18 * edge, alpha: 0.4 + 0.6 * depth))
            }
        }
        return dots
    }
}
