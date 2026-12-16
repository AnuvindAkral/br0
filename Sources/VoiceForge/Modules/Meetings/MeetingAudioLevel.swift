import AVFoundation
import Foundation

enum MeetingAudioLevel {
    private static let maximumSamples = 4_096

    /// Reads all channels, sampling a bounded number of values for the UI meter.
    static func rms(in buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        guard frames > 0, channels > 0, channels <= maximumSamples else { return 0 }

        let bytesPerSample: Int
        let sample: (UnsafeRawPointer, Int) -> Double
        switch buffer.format.commonFormat {
        case .pcmFormatFloat32:
            bytesPerSample = MemoryLayout<Float>.size
            sample = { Double($0.assumingMemoryBound(to: Float.self)[$1]) }
        case .pcmFormatFloat64:
            bytesPerSample = MemoryLayout<Double>.size
            sample = { $0.assumingMemoryBound(to: Double.self)[$1] }
        case .pcmFormatInt16:
            bytesPerSample = MemoryLayout<Int16>.size
            sample = { Double($0.assumingMemoryBound(to: Int16.self)[$1]) / 32_768 }
        case .pcmFormatInt32:
            bytesPerSample = MemoryLayout<Int32>.size
            sample = { Double($0.assumingMemoryBound(to: Int32.self)[$1]) / 2_147_483_648 }
        default:
            return 0
        }

        let buffers = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        guard buffers.reduce(0, { $0 + Int($1.mNumberChannels) }) == channels else { return 0 }
        let measuredFrames = min(frames, maximumSamples / channels)
        var squares = 0.0
        for audio in buffers {
            let bufferChannels = Int(audio.mNumberChannels)
            guard bufferChannels > 0, let data = audio.mData,
                  Int(audio.mDataByteSize) >= frames * bufferChannels * bytesPerSample else { return 0 }
            for position in 0..<measuredFrames {
                let frame = position * frames / measuredFrames
                for channel in 0..<bufferChannels {
                    let value = sample(UnsafeRawPointer(data), frame * bufferChannels + channel)
                    let bounded = value.isFinite ? min(1, max(-1, value)) : 0
                    squares += bounded * bounded
                }
            }
        }
        return Float(sqrt(squares / Double(measuredFrames * channels)))
    }

    /// Uses the same -80 dB floor as microphone dictation's display meter.
    static func displayLevel(rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return 0 }
        let power = 20 * log10f(min(1, max(0.0001, rms)))
        return min(1, max(0, (power + 80) / 80))
    }
}

struct MeetingAudioLevelThrottle: Sendable {
    private static let interval: TimeInterval = 1 / 18
    private var lastEmission: TimeInterval?

    mutating func shouldEmit(at uptime: TimeInterval) -> Bool {
        guard uptime.isFinite, uptime >= 0 else { return false }
        if let lastEmission, uptime - lastEmission < Self.interval { return false }
        lastEmission = uptime
        return true
    }
}

/// Aggregates recent source measurements, not the RMS of the rendered audio mix.
/// Call only at the MainActor delivery point so queued old sessions cannot publish.
struct MeetingAudioLevelSession: Sendable {
    enum Source: Hashable, Sendable { case system, microphone }
    private struct Reading: Sendable { let rms: Float; let uptime: TimeInterval }

    private static let maximumAge: TimeInterval = 0.25
    private var sessionID: UUID?
    private var readings: [Source: Reading] = [:]
    private var throttle = MeetingAudioLevelThrottle()
    private var lastLevel: Float = 0

    mutating func begin(_ id: UUID) {
        sessionID = id
        readings.removeAll(keepingCapacity: true)
        throttle = MeetingAudioLevelThrottle()
        lastLevel = 0
    }

    @discardableResult
    mutating func end(_ id: UUID) -> Bool {
        guard sessionID == id else { return false }
        sessionID = nil
        readings.removeAll(keepingCapacity: true)
        lastLevel = 0
        return true
    }

    mutating func receive(rms: Float, source: Source, session id: UUID,
                          observedAt: TimeInterval, now: TimeInterval) -> Float? {
        guard sessionID == id, valid(now), valid(observedAt), now >= observedAt,
              now - observedAt <= Self.maximumAge else { return nil }
        if let previous = readings[source], observedAt < previous.uptime { return nil }
        readings[source] = Reading(rms: rms.isFinite ? min(1, max(0, rms)) : 0, uptime: observedAt)
        return publish(at: now)
    }

    mutating func expire(session id: UUID, now: TimeInterval) -> Float? {
        guard sessionID == id, valid(now), level(at: now) != lastLevel else { return nil }
        return publish(at: now)
    }

    private func valid(_ uptime: TimeInterval) -> Bool { uptime.isFinite && uptime >= 0 }

    private func level(at now: TimeInterval) -> Float {
        let rms = readings.values.filter { now >= $0.uptime && now - $0.uptime <= Self.maximumAge }
            .map(\.rms).max() ?? 0
        return MeetingAudioLevel.displayLevel(rms: rms)
    }

    private mutating func publish(at now: TimeInterval) -> Float? {
        guard throttle.shouldEmit(at: now) else { return nil }
        lastLevel = level(at: now)
        return lastLevel
    }
}
