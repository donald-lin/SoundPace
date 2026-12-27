// How often is the pace right? Made-up sound with a known pace, in seven kinds of trouble, against
// two usual ways of doing it: one onset curve from the energy, and the highest peak of its
// autocorrelation, plain or with a preference for 120 a minute (after Ellis, 2007).
// Run with: swift run -c release benchmark
import Foundation
import SoundPace

struct Random { // the same sound on every run
    var state: UInt64
    mutating func next() -> Double { state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(state >> 11) / Double(1 << 53) * 2 - 1 }
}

struct Trouble { var name: String, noise = 0.002, voice = 0.0, accent = 1.0, jitter = 0.0 }

func make(_ pace: Double, _ trouble: Trouble, rate: Double, seconds: Double, seed: UInt64) -> [Float] {
    var random = Random(state: seed &+ UInt64(pace * 10)), out = [Float](repeating: 0, count: Int(rate * seconds))
    for i in out.indices { out[i] = Float(random.next() * trouble.noise) }
    var time = 0.3, beat = 0
    while time < seconds {
        let at = time + random.next() * trouble.jitter * 60 / pace, loud = 0.25 * (beat % 2 == 0 ? 1 : trouble.accent), start = Int(at * rate)
        for i in 0..<Int(rate * 0.09) where out.indices.contains(start + i) {
            let fade = exp(-Double(i) / rate * 55)
            out[start + i] += Float(random.next() * loud * fade)
        }
        beat += 1
        time += 60 / pace
    }
    if trouble.voice > 0 { // calls of random length at random times: they have a rhythm of their own to fall for
        var t = 0.0, phase = 0.0
        while t < seconds {
            let length = 0.15 + 0.25 * abs(random.next()), pitch = 380 + 160 * random.next()
            for i in 0..<Int(length * rate) where Int(t * rate) + i < out.count {
                let share = Double(i) / (length * rate)
                phase += 2 * .pi * pitch * (1 + 0.1 * sin(share * .pi)) / rate
                let tone = sin(phase) + 0.5 * sin(2 * phase) + 0.25 * sin(3 * phase)
                out[Int(t * rate) + i] += Float(trouble.voice * sin(share * .pi) * tone)
            }
            t += length + 0.1 + 0.5 * abs(random.next())
        }
    }
    return out
}

/// The textbook way, on the same eight seconds.
func textbook(_ sound: [Float], rate: Double, prefers120: Bool) -> Double {
    let hop = Int(rate / 100), last = sound.suffix(Int(rate * 8)), start = last.startIndex
    let level = (0..<(last.count / hop)).map { (k: Int) -> Double in
        let energy = last[(start + k * hop)..<(start + (k + 1) * hop)].reduce(0.0) { $0 + Double($1 * $1) }
        return log(1e-9 + energy)
    }
    var rise = zip(level.dropFirst(), level).map { max(0, $0 - $1) }
    let mean = rise.reduce(0, +) / Double(rise.count)
    rise = rise.map { $0 - mean }
    let lags = 25...150 // 240 to 40 a minute
    let strength = lags.map { lag -> Double in
        let again = zip(rise, rise.dropFirst(lag)).reduce(0) { $0 + $1.0 * $1.1 }
        return prefers120 ? again * exp(-0.5 * pow(log2(6_000 / Double(lag) / 120), 2)) : again
    }
    return 6_000 / Double(lags.lowerBound + strength.firstIndex(of: strength.max()!)!)
}

let rate = 16_000.0, paces = Array(stride(from: 46.0, through: 232, by: 6)), seeds: [UInt64] = [1, 2, 3]
let troubles = [Trouble(name: "clean"), Trouble(name: "noisy room", noise: 0.03), Trouble(name: "every 2nd beat weaker", accent: 0.35),
                Trouble(name: "unsteady (±6%)", jitter: 0.06), Trouble(name: "very unsteady (±12%)", jitter: 0.12),
                Trouble(name: "voices over it", noise: 0.005, voice: 0.12), Trouble(name: "loud voices, noise and unsteady", noise: 0.03, voice: 0.4, jitter: 0.06)]
func right(_ found: Double, _ pace: Double) -> Bool { abs(found - pace) <= max(3, pace * 0.04) }
func percent(_ share: Double) -> String { String(format: "%.0f%%", share * 100) }

print("| | autocorrelation | with a preference for 120 | SoundPace | SoundPace when `isClear` | share that is clear |\n|---|---|---|---|---|---|")
var clock = 0.0, heard = 0.0
for trouble in troubles {
    var old = 0, better = 0, new = 0, clear = 0, clearRight = 0
    for pace in paces {
        for seed in seeds {
            let sound = make(pace, trouble, rate: rate, seconds: 14, seed: seed), listener = PaceListener(sampleRate: rate), began = Date()
            var reading = PaceListener.Reading()
            sound.withUnsafeBufferPointer { all in
                for block in 0..<28 {
                    listener.add(UnsafeBufferPointer(rebasing: all[(block * 8_000)..<((block + 1) * 8_000)]))
                    reading = listener.read()
                }
            }
            clock += -began.timeIntervalSinceNow
            heard += 14
            if right(textbook(sound, rate: rate, prefers120: false), pace) { old += 1 }
            if right(textbook(sound, rate: rate, prefers120: true), pace) { better += 1 }
            if right(reading.pace, pace) { new += 1 }
            if reading.isClear { clear += 1; if right(reading.pace, pace) { clearRight += 1 } }
        }
    }
    let count = Double(paces.count * seeds.count)
    print("| \(trouble.name) | \(percent(Double(old) / count)) | \(percent(Double(better) / count)) | \(percent(Double(new) / count)) | \(clear == 0 ? "-" : percent(Double(clearRight) / Double(clear))) | \(percent(Double(clear) / count)) |")
}
print("\n\(paces.count * seeds.count) sounds a row, \(Int(paces.first!)) to \(Int(paces.last!)) a minute, right within 4%. \(Int(heard / clock)) times faster than listening.")
