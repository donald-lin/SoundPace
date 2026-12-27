import AVFoundation

extension PaceListener {
    /// The first channel of a buffer, for a tap on an `AVAudioEngine`.
    public func add(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        add(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
    }
}

extension Session {
    /// Goes through a sound file, about a thousand times as fast as playing it.
    public init(contentsOf url: URL, every interval: TimeInterval = 0.5) throws {
        self.init()
        let file = try AVAudioFile(forReading: url), rate = file.processingFormat.sampleRate, listener = PaceListener(sampleRate: rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1_024) else { return }
        var next = interval
        while file.framePosition < file.length {
            buffer.frameLength = 0
            try file.read(into: buffer, frameCount: 1_024)
            guard buffer.frameLength > 0 else { return }
            listener.add(buffer)
            let now = Double(file.framePosition) / rate
            if now >= next {
                next += interval
                add(listener.read(), at: now)
            }
        }
    }
}
