import AVFoundation
import Foundation

/// iOS suspends a foreground app (and its local server) shortly after it is
/// backgrounded. Keeping a silent audio session alive is what makes the server
/// reachable while the user is on the computer. Only runs while the server is
/// on, and stops the moment the user stops sharing.
final class ServerKeepAlive {
    static let shared = ServerKeepAlive()

    private var player: AVAudioPlayer?
    private var interruption: NSObjectProtocol?

    func start() {
        guard player == nil else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        if let url = try? silenceFile() {
            let audio = try? AVAudioPlayer(contentsOf: url)
            audio?.numberOfLoops = -1
            audio?.volume = 1
            audio?.prepareToPlay()
            audio?.play()
            player = audio
        }

        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: value),
                  type == .ended else { return }
            try? session.setActive(true)
            self.player?.play()
        }
    }

    func stop() {
        player?.stop()
        player = nil
        if let interruption = interruption {
            NotificationCenter.default.removeObserver(interruption)
            self.interruption = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func silenceFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tayyer-silence.wav")
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let sampleRate: UInt32 = 8000
        let seconds: UInt32 = 2
        let dataSize = sampleRate * seconds * 2
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        appendLE32(36 + dataSize, to: &data)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        appendLE32(16, to: &data)
        appendLE16(1, to: &data)
        appendLE16(1, to: &data)
        appendLE32(sampleRate, to: &data)
        appendLE32(sampleRate * 2, to: &data)
        appendLE16(2, to: &data)
        appendLE16(16, to: &data)
        data.append(contentsOf: Array("data".utf8))
        appendLE32(dataSize, to: &data)
        // Near-silent tone (amplitude 2/32768): inaudible, but never digital
        // zero — keeps the background audio session genuinely active.
        var samples = Data(capacity: Int(dataSize))
        let sampleCount = Int(sampleRate * seconds)
        for index in 0..<sampleCount {
            let phase = 2.0 * Double.pi * 440.0 * Double(index) / Double(sampleRate)
            let value = Int16((sin(phase) * 2.0).rounded())
            appendLE16(UInt16(bitPattern: value), to: &samples)
        }
        data.append(samples)
        try data.write(to: url)
        return url
    }

    private func appendLE32(_ value: UInt32, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    private func appendLE16(_ value: UInt16, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}
