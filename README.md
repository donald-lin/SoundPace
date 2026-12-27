# SoundPace

**How fast does it pulse, how much of it is voice, and when was it at its strongest?**

SoundPace answers that from live sound or from a file, on the device, in plain Swift. No model to download, no network, nothing recorded. It is meant for sound that isn't music: skipping rope, rowing, a punching bag, footsteps, clapping, drum practice, a machine that speeds up.

![Three rounds of a made-up workout: the pace that was found lies on the pace that was played](docs/demo.png)

*Made-up sound, so that the right answer is known. Dots are drawn at the middle of the eight seconds they come from.*

## Use it

```swift
.package(url: "https://github.com/donald-lin/SoundPace", from: "0.1.0")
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
now.loudness   // decibels above the room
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

**What this doesn't show:** all of it is made-up sound. It has not been measured on a labelled set of real recordings yet. If you have one that may be shared, please open an issue.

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
