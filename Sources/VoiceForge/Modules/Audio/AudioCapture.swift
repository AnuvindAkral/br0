import Foundation
import AVFoundation
import Accelerate

// MARK: - Audio capture (microphone)

@MainActor
final class AudioCapture {
    private var engine: AVAudioEngine?
    private var file: AVAudioFile?
    private var url: URL?

    var onLevel: ((Float) -> Void)?

    func start() throws {
        let e = AVAudioEngine()
        let input = e.inputNode
        let format = input.outputFormat(forBus: 0)
        let dir = FileManager.default.temporaryDirectory
        let u = dir.appendingPathComponent("speakez-\(UUID().uuidString).wav")
        let f = try AVAudioFile(forWriting: u, settings: format.settings)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            try? f.write(from: buffer)
            let channelData = buffer.floatChannelData?[0]
            let frameLength = Int(buffer.frameLength)
            if let ch = channelData, frameLength > 0 {
                var rms: Float = 0
                vDSP_rmsqv(ch, 1, &rms, vDSP_Length(frameLength))
                let avgPower = 20 * log10f(rms)
                let clamped = max(-80, min(0, avgPower))
                let normalized = (clamped + 80) / 80
                DispatchQueue.main.async { [weak self] in
                    self?.onLevel?(normalized)
                }
            }
        }
        try e.start()
        self.engine = e
        self.file = f
        self.url = u
    }

    func stop() -> URL {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        file = nil
        return url!
    }

    var inputFormat: AVAudioFormat? {
        engine?.inputNode.outputFormat(forBus: 0)
    }
}
