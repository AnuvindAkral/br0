import Foundation

enum MeetingAudioTimeline {
    static func gapFrames(secondsFromFirstSample: Double, sampleRate: Double, framesWritten: Int64) throws -> Int64 {
        guard secondsFromFirstSample.isFinite, secondsFromFirstSample >= 0,
              secondsFromFirstSample <= 4 * 60 * 60,
              sampleRate.isFinite, (1_000...384_000).contains(sampleRate) else {
            throw SystemAudioCaptureError.invalidAudioTiming
        }
        let target = Int64((secondsFromFirstSample * sampleRate).rounded())
        let missing = target - framesWritten
        // Keep small timestamp jitter from inserting a click between packets.
        let tolerance = Int64((sampleRate * 0.005).rounded())
        guard missing >= -tolerance, missing <= Int64(sampleRate * 60) else {
            throw SystemAudioCaptureError.invalidAudioTiming
        }
        return missing > tolerance ? missing : 0
    }
}
