import Accelerate
import Foundation

/// Listens to sound and says how fast it pulses, how much of it is voiced, and how loud it
/// is above the room. Works while the sound comes in, on the last eight seconds of it.
///
/// Only arithmetic: there is no model, nothing is recorded, and it can't tell what a sound
/// is, who made it, or what was said.
///
/// Not thread-safe. Feed and read it from one queue, or put a lock around it.
public final class PaceListener {
    public struct Reading: Equatable, Sendable {
        /// Decibels above the quietest the room has been lately. Good for a meter; to compare
        /// moments that are minutes apart, use `level`, which doesn't get used to anything.
        public var loudness = 0.0
        /// The same sound in decibels on a fixed scale of its own.
        public var level = 0.0
        /// Share of the last eight seconds with a tone in it, 0...1.
        public var voice = 0.0
        /// Beats a minute, 40...240, and how clearly it was there, 0...1.
        public var pace = 0.0, clarity = 0.0
        /// Below this it is a guess.
        public static let clear = 0.5
        public var isClear: Bool { clarity >= Self.clear }
        public init(loudness: Double = 0, level: Double = 0, voice: Double = 0, pace: Double = 0, clarity: Double = 0) {
            self.loudness = loudness
            self.level = level
            self.voice = voice
            self.pace = pace
            self.clarity = clarity
        }
    }

    private static let size = 512, hops = 800   // a hundred hops a second, eight seconds of them
    private static let edges: [Double] = [60, 120, 250, 500, 1_000, 2_000, 3_000, 4_500, 7_200]
    private static let paces = Array(stride(from: 40.0, through: 240, by: 2))

    private let step: Int, hop: Int
    private let filter: [Float]
    private let window: [Float]
    private let bands: [Range<Int>]
    private let voiceBins: Range<Int>
    /// One row for each pitch from 1000 down to 160 Hz: what turns a spectrum into how
    /// well the sound repeats itself at that distance.
    private let lags: Int, toLags: [Float], lagGain: [Float]
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let taper: [Float], waves: [Float]

    private var waiting: [Float] = [], frame: [Float] = []
    private var levels: [[Float]], voiced: [Bool] = []
    private var isVoiced = false, count = 0
    private var quiet: Float = 0, knowsRoom = false, awake = 0
    private var recent: [Float] = []
    private var trail: [Double]

    public init(sampleRate: Double) {
        precondition(sampleRate >= 16_000, "needs sound up to 7 kHz")
        let step = max(1, Int(sampleRate / 14_000))
        self.step = step
        let rate = sampleRate / Double(step), size = Self.size
        hop = Int((rate / 100).rounded())
        // Keeps what is too high to be heard after thinning out from folding back.
        let taps = step == 1 ? 1 : 8 * step + 1
        filter = step == 1 ? [1] : Self.lowPass(taps: taps, cut: 0.9 / Double(step))
        let window = (0..<size).map { (index: Int) -> Float in 0.5 - 0.5 * Self.cosine(Double(index) / Double(size)) }
        self.window = window
        let bin = { (hz: Double) in min(size / 2, max(1, Int((hz * Double(size) / rate).rounded()))) }
        bands = zip(Self.edges, Self.edges.dropFirst()).map { bin($0)..<max(bin($0) + 1, bin($1)) }
        let voiceBins = bin(120)..<bin(3_000)
        self.voiceBins = voiceBins
        let shortest = Int(rate / 1_000), longest = Int(rate / 160)
        lags = longest - shortest + 1
        toLags = (shortest...longest).flatMap { (lag: Int) -> [Float] in voiceBins.map { Self.cosine(Double($0 * lag) / Double(size)) } }
        let own = { (lag: Int) -> Float in vDSP.sum(vDSP.multiply(window[0..<(size - lag)], window[lag...])) }
        lagGain = (shortest...longest).map { own(0) / own($0) }
        fft = vDSP.FFT(log2n: 9, radix: .radix2, ofType: DSPSplitComplex.self)!
        let hops = Self.hops
        taper = (0..<hops).map { (index: Int) -> Float in 0.5 - 0.5 * Self.cosine(Double(index) / Double(hops - 1)) }
        // First every pace as a cosine, then every pace as a sine.
        waves = [0, 0.25].flatMap { (shift: Double) -> [Float] in
            Self.paces.flatMap { (pace: Double) -> [Float] in (0..<hops).map { Self.cosine(pace / 6_000 * Double($0) - shift) } }
        }
        levels = Array(repeating: [], count: bands.count)
        trail = Array(repeating: 0, count: Self.paces.count)
    }

    /// `turns` once round is 1.
    private static func cosine(_ turns: Double) -> Float { Float(cos(2 * .pi * turns)) }

    /// A windowed sinc; `cut` is a share of the highest frequency there is.
    private static func lowPass(taps: Int, cut: Double) -> [Float] {
        let raw = (0..<taps).map { (index: Int) -> Double in
            let x = Double(index - taps / 2), soft = 0.54 + 0.46 * cos(2 * .pi * x / Double(taps))
            return soft * (x == 0 ? cut : sin(.pi * x * cut) / (.pi * x))
        }
        let sum = raw.reduce(0, +)
        return raw.map { Float($0 / sum) }
    }

    // MARK: - Listening

    /// Mono samples, -1...1, in blocks of any size.
    public func add(_ samples: UnsafeBufferPointer<Float>) {
        waiting.append(contentsOf: samples)
        let made = (waiting.count - filter.count) / step + 1
        guard waiting.count >= filter.count, made > 0 else { return }
        var thin = [Float](repeating: 0, count: made)
        vDSP_desamp(waiting, vDSP_Stride(step), filter, &thin, vDSP_Length(made), vDSP_Length(filter.count))
        waiting.removeFirst(made * step)
        frame += thin
        var start = 0
        while start + Self.size <= frame.count {
            look(at: Array(frame[start..<(start + Self.size)]))
            start += hop
        }
        frame.removeFirst(min(start, frame.count))
        let extra = voiced.count - Self.hops
        if extra > 0 {
            voiced.removeFirst(extra)
            for band in levels.indices { levels[band].removeFirst(extra) }
        }
    }

    private func look(at sound: [Float]) {
        let power = spectrum(vDSP.multiply(sound, window))
        for (band, range) in bands.enumerated() { levels[band].append(10 * log10(vDSP.sum(power[range]) + 1e-10)) }
        let body = vDSP.sum(power[voiceBins]), level = 10 * log10(body + 1e-10)
        // The room: down at once, up again slowly. Files and microphones may begin with plain
        // zeros, which is no sound yet and not a very quiet room. Frames that are half in it
        // would mislead as well.
        let isEmpty = level < -60 || sound[0..<64].allSatisfy { $0 == 0 } || sound[(Self.size - 64)...].allSatisfy { $0 == 0 }
        awake = isEmpty ? 0 : awake + 1
        if awake == 6, !knowsRoom { quiet = level; knowsRoom = true }
        if awake > 6 { quiet = level < quiet ? quiet + (level - quiet) * 0.1 : quiet + 0.003 }
        // Fifty looks a second are plenty for a voice.
        if count.isMultiple(of: 2) {
            isVoiced = false
            if knowsRoom, level > quiet + 15 {
                var match = [Float](repeating: 0, count: lags)
                vDSP_mmul(toLags, 1, Array(power[voiceBins]), 1, &match, 1, vDSP_Length(lags), 1, vDSP_Length(voiceBins.count))
                isVoiced = vDSP.maximum(vDSP.multiply(match, lagGain)) / body > 0.62
            }
        }
        recent.append(level)
        if recent.count > 150 { recent.removeFirst(recent.count - 150) }
        voiced.append(isVoiced)
        count += 1
    }

    private func spectrum(_ sound: [Float]) -> [Float] {
        let half = Self.size / 2
        var real = [Float](repeating: 0, count: half), imaginary = real, power = [Float](repeating: 0, count: half + 1)
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                sound.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                fft.forward(input: split, output: &split)
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
            }
        }
        power[0] = 0
        return power
    }

    // MARK: - Making sense of it

    /// Call it about twice a second: the pace is followed from one time to the next. There is
    /// no pace in the first eight seconds.
    public func read() -> Reading {
        let level = recent.isEmpty ? 0 : Double(recent.sorted()[Int(Double(recent.count - 1) * 0.9)]), loudness = knowsRoom ? max(0, level - Double(quiet)) : 0
        let voice = voiced.isEmpty ? 0 : Double(voiced.filter { $0 }.count) / Double(voiced.count)
        guard voiced.count >= Self.hops else { return Reading(loudness: loudness, level: level, voice: voice) }
        let found = strengths()
        // It can change, but it doesn't jump about: far moves have to earn it.
        var next = found
        for index in next.indices {
            var best = -Double.infinity
            for other in trail.indices { best = max(best, trail[other] - 0.005 * Double(abs(index - other))) }
            next[index] += best * 0.97
        }
        let top = next.max() ?? 0, place = next.firstIndex(of: top) ?? 0
        trail = next
        return Reading(loudness: loudness, level: level, voice: voice, pace: Self.paces[place], clarity: min(1, max(0, found[place])))
    }

    /// How strongly the last eight seconds pulse at each pace. It has to show both as a
    /// repetition and as a wave, which rules out half and double the real one.
    private func strengths() -> [Double] {
        let hops = Self.hops
        var onsets = [Float](repeating: 0, count: hops)
        for level in levels {
            let floor = level.sorted()[hops / 5], held = level.map { max($0, floor) }
            let smooth = held.indices.map { (index: Int) -> Float in
                let sum = held[index] + held[max(0, index - 1)] + held[max(0, index - 2)]
                return sum / 3
            }
            let rise = smooth.indices.map { (index: Int) -> Float in max(0, smooth[index] - smooth[max(0, index - 4)]) }
            let mean = vDSP.mean(rise), spread = max(1e-9, vDSP.meanSquare(rise) - mean * mean).squareRoot()
            if spread > 1e-3 { onsets = vDSP.add(onsets, vDSP.divide(rise, spread)) }
        }
        onsets = vDSP.multiply(vDSP.add(-vDSP.mean(onsets), onsets), taper)
        let energy = vDSP.sumOfSquares(onsets)
        guard energy > 1e-3 else { return Array(repeating: 0, count: Self.paces.count) }
        var parts = [Float](repeating: 0, count: Self.paces.count * 2)
        vDSP_mmul(waves, 1, onsets, 1, &parts, 1, vDSP_Length(parts.count), 1, vDSP_Length(hops))
        let again = (0...151).map { lag in vDSP.sum(vDSP.multiply(onsets[0..<(hops - lag)], onsets[lag...])) / energy }
        let most = (energy * Float(hops) / 2).squareRoot()
        return Self.paces.indices.map { (index: Int) -> Double in
            let lag = 6_000 / Self.paces[index], low = Int(lag), share = Float(lag - Double(low))
            let repeats = max(0, again[low] * (1 - share) + again[min(151, low + 1)] * share)
            let along = parts[index], across = parts[index + Self.paces.count]
            let wave = (along * along + across * across).squareRoot() / most
            return Double(repeats * wave) * 10
        }
    }
}
