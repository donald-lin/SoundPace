# SoundPace

**How fast does it pulse, how much of it is voice, and when was it at its strongest?**

SoundPace answers that from live sound or from a file, on the device, in plain Swift. No model to download, no network, nothing recorded. It is meant for sound that isn't music, where a beat tracker is lost and a volume meter says too little.

![Three rounds of a made-up workout: the pace that was found lies on the pace that was played](docs/demo.png)

*Made-up sound, so that the right answer is known. Dots are drawn at the middle of the eight seconds they come from.*

## What you can build with it

| | What it tells you | What to use |
|---|---|---|
| **Workouts** | Skips, strokes, punches or steps a minute without a watch or a camera; how many rounds, and which was the hardest | `pace`, `waves`, `strongest` |
| **Coaching** | "Faster!" when the pace drops, "hold it" when it is right | `pace`, `isClear` |
| **Drum and rhythm practice** | Whether you speed up without noticing | `pace` over time |
| **Highlights** | The minute of a stream, match, podcast or party worth cutting out | `peak`, `waves` |
| **Cheer meters and party games** | Who claps faster, who shouts longer, live on a screen | `loudness`, `voice`, `pace` |
| **Talks and rehearsals** | How much of the time somebody speaks, and where the pauses are | `voice` |
| **Machines** | A pump, press or sewing machine that slows down, speeds up or stops | `pace`, `clarity` |
| **Long recordings** | Which ten minutes of a ten-hour file are worth listening to | `Session(contentsOf:)`, `effort` |

It doesn't fit breathing, snoring or anything else slower than 40 a minute, and it isn't for medical or safety use.

### Three to copy

<details><summary><b>Cut the best moments out of a video or podcast</b></summary>

```swift
/// The strongest stretches of a file, best first, with a little room on either side.
func highlights(in url: URL, margin: TimeInterval = 3) throws -> [ClosedRange<TimeInterval>] {
    let session = try Session(contentsOf: url), study = session.study()
    let end = session.moments.last?.time ?? 0
    func strength(_ wave: ClosedRange<TimeInterval>) -> Double {
        zip(session.moments, study.effort).filter { wave.contains($0.0.time) }.map(\.1).max() ?? 0
    }
    return study.waves.sorted { strength($0) > strength($1) }
        .map { max(0, $0.lowerBound - margin)...min(end, $0.upperBound + margin) }
}
```
</details>

<details><summary><b>Coach somebody to a pace</b></summary>

```swift
/// What to say to somebody skipping rope. Nil while there is nothing sure to say.
func advice(_ now: PaceListener.Reading, target: Double) -> String? {
    guard now.isClear else { return nil }
    switch now.pace / target {
    case ..<0.94: return "Faster, you're at \(Int(now.pace))"
    case 1.06...: return "Easy, you're at \(Int(now.pace))"
    default: return "That's it"
    }
}
```
</details>

<details><summary><b>Notice that a machine changes its speed</b></summary>

```swift
/// Learns the usual pace in its first minute, then says when it is off by a tenth for ten seconds.
struct MachineWatch {
    private var usual: [Double] = [], off = 0

    /// Call with a reading twice a second. True when something changed.
    mutating func isOff(_ now: PaceListener.Reading) -> Bool {
        if usual.count < 120 {
            if now.isClear { usual.append(now.pace) }
            return false
        }
        let normal = usual.sorted()[usual.count / 2]
        off = now.isClear && abs(now.pace - normal) <= normal * 0.1 ? 0 : off + 1
        return off >= 20
    }
}
```
</details>

## Use it

```swift
.package(url: "https://github.com/donald-lin/SoundPace", from: "0.2.0")
```

Live, from the microphone:

```swift
import SoundPace

let listener = PaceListener(sampleRate: format.sampleRate)
input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
    queue.sync { listener.add(buffer) }
}

// about twice a second
let now = queue.sync { listener.read() }
now.pace       // 142 a minute
now.clarity    // 0...1; below 0.5 the pace is a guess, see now.isClear
now.voice      // share of the last eight seconds with a tone in it
now.loudness   // decibels above the room, for a meter
now.level      // decibels on a fixed scale, to compare moments that are minutes apart
```

A whole session, looked back on:

```swift
let study = try Session(contentsOf: url).study()   // or add readings as they come in
study.peak       // the strongest moment, in seconds
study.waves      // when effort rose and came down again
study.strongest  // which wave
study.fastest    // the fastest clear pace, and when
```

On the command line:

```
$ swift run -c release soundpace workout.m4a
effort     ▁▂▂▂▂▂▂▂▂▃▃▃▄▄▃▃▃▃▃▂▁   ▁▃▅▆▆▅▅▅▅▆▆▆▆▆▆▆▆▄▃▁   ▂▄▅▆▇███████████▇▄▂
length   3:20
peak     2:46
waves    2  1:24-2:09, 2:32-3:17 (strongest)
fastest  186 a minute at 3:14
```

`--csv` prints every reading instead.

## How good is it

`swift run -c release benchmark` makes 672 sounds between 46 and 232 beats a minute and counts how often the pace is right within 4%:

| | autocorrelation | with a preference for 120 | SoundPace | SoundPace when `isClear` | share that is clear |
|---|---|---|---|---|---|
| clean | 62% | 66% | 100% | 100% | 100% |
| noisy room | 62% | 66% | 100% | 100% | 100% |
| every 2nd beat weaker | 62% | 66% | 100% | 100% | 100% |
| unsteady (±6%) | 43% | 59% | 98% | 98% | 99% |
| very unsteady (±12%) | 28% | 30% | 83% | 86% | 89% |
| voices over it | 48% | 54% | 100% | 100% | 100% |
| loud voices, noise and unsteady | 22% | 24% | 94% | 98% | 85% |

The other two are simple versions written for this comparison, not tuned libraries. Most of what they get wrong is half or a third of the real pace.

### On a real recording

It was also run on six real minutes of people moving and calling out, recorded with a phone in a room. That recording is private and not included.

| played at | waves | peak | fastest clear pace |
|---|---|---|---|
| full volume | 6 | 5:20 | 204 a minute at 2:10 |
| a quarter | 6 | 5:20 | 204 a minute at 2:10 |
| a twelfth | 6 | 5:20 | 204 a minute at 2:10 |
| a quarter, with hiss added | 4 | 5:19 | 214 a minute at 2:49 |

So it doesn't depend on how far away the phone lies, and it bends under noise without breaking. It also taught us something: the file began with a moment of digital silence, which the first version took for a very quiet room, and it put the peak at 0:26. Version 0.2.0 fixes that, with a test.

**What this doesn't show:** that the answers are right. Nobody has marked that recording by hand, and one recording isn't a data set. If you have labelled recordings that may be shared, please open an issue.

It goes through sound about 2,500 times as fast as it plays on an Apple silicon Mac.

## How it works

1. **Onsets in eight bands.** Every 10 ms, the rise in level is measured from 60 Hz to 7 kHz in eight separate bands, each on its own scale. A dull thud and a sharp click both count, and one loud voice can't drown out the rest.
2. **Two views of the same eight seconds.** A pace has to show both as a repetition (autocorrelation) and as a wave (Fourier). Half the real pace repeats but has no wave of its own; double has a wave but doesn't repeat. Multiplying the two leaves the real one.
3. **Following it.** From one reading to the next the pace may drift, but it has to earn a jump, as in a Viterbi search.
4. **Voice** is the share of time in which the sound repeats itself between 160 and 1,000 Hz.
5. **Looking back.** While a session goes on, nobody knows whether something stronger is still to come. `study()` holds every moment against the whole of it, so an early wave can't hide a later, stronger one.

## Good to know

- There is no pace in the first eight seconds, and each reading speaks of the last eight.
- Paces from 40 to 240 a minute. Sample rates from 16 kHz.
- For music with a steady beat, a trained beat tracker will do better.
- It can't tell *what* a sound is, who made it, or what was said, and it isn't meant to. If you listen to people, ask them first.

## License

MIT
