import Foundation

/// A whole session of readings, to be looked back on.
///
/// While it goes on nobody knows whether something stronger is still to come. Afterwards
/// every moment can be held against all the others, which is what `study` does.
public struct Session: Sendable {
    public struct Moment: Equatable, Sendable {
        /// Seconds from the start.
        public var time: TimeInterval
        public var reading: PaceListener.Reading
        public init(time: TimeInterval, reading: PaceListener.Reading) {
            self.time = time
            self.reading = reading
        }
    }

    public struct Study: Equatable, Sendable {
        /// Effort at every moment, 0...1, the strongest being 1.
        public var effort: [Double] = []
        /// When it was strongest. Nil for a session with nothing in it.
        public var peak: TimeInterval?
        /// From where to where effort rose and came down again.
        public var waves: [ClosedRange<TimeInterval>] = []
        /// Which of the waves was the strongest.
        public var strongest: Int?
        /// The fastest pace that was clear for three seconds, and when.
        public var fastest: (pace: Double, time: TimeInterval)?

        public static func == (a: Study, b: Study) -> Bool {
            a.effort == b.effort && a.peak == b.peak && a.waves == b.waves && a.strongest == b.strongest
                && a.fastest?.pace == b.fastest?.pace && a.fastest?.time == b.fastest?.time
        }
    }

    /// How much each part counts towards effort. They are shares, and needn't add up to 1.
    public struct Weights: Sendable {
        public var loudness: Double, voice: Double, pace: Double
        public init(loudness: Double = 0.5, voice: Double = 0.35, pace: Double = 0.15) {
            self.loudness = loudness
            self.voice = voice
            self.pace = pace
        }
    }

    public private(set) var moments: [Moment] = []

    public init() {}

    /// In order of time, about twice a second.
    public mutating func add(_ reading: PaceListener.Reading, at time: TimeInterval) { moments.append(Moment(time: time, reading: reading)) }

    public func study(weights: Weights = Weights()) -> Study {
        var study = Study()
        guard moments.count > 4 else { return study }
        let times = moments.map(\.time), readings = moments.map(\.reading)

        /// Follows a row of numbers with a delay of `seconds`.
        func eased(_ row: [Double], _ seconds: Double) -> [Double] {
            var now = row[0], last = times[0]
            return zip(row, times).map { value, time in
                now += (value - now) * (1 - exp(-max(0, time - last) / seconds))
                last = time
                return now
            }
        }
        /// Against the most of the session, leaving out a bang of up to three seconds.
        func share(_ row: [Double], atLeast floor: Double) -> [Double] {
            let most = max(floor, row.sorted().dropLast(min(6, row.count / 50)).last ?? 0)
            return row.map { min(1, max(0, $0 / most)) }
        }
        // One room for the whole session: its quietest twentieth. A room that is learned as it
        // goes gets used to a long loud stretch, and then a stronger one at the end looks smaller.
        // The first six decibels above it are still the room.
        let room = readings.map(\.level).sorted()[readings.count / 20]
        let loud = share(eased(readings.map { max(0, $0.level - room - 6) }, 4), atLeast: 6)
        let voice = eased(readings.map(\.voice), 2), hasVoice = (voice.max() ?? 0) >= 0.08, voices = share(voice, atLeast: 0.08)
        let pace = eased(readings.map { $0.isClear ? min(1, max(0, ($0.pace - 60) / 140)) : 0 }, 4)
        let all = weights.loudness + weights.pace + (hasVoice ? weights.voice : 0)
        guard all > 0 else { return study }
        let raw = moments.indices.map { (weights.loudness * loud[$0] + (hasVoice ? weights.voice * voices[$0] : 0) + weights.pace * pace[$0]) / all }

        // Five moments either side: a stretch, not a shout.
        let sums = raw.reduce(into: [0.0]) { $0.append($0.last! + $1) }
        let calm = raw.indices.map { index in
            let from = max(0, index - 5), to = min(raw.count, index + 6)
            return (sums[to] - sums[from]) / Double(to - from)
        }
        let top = calm.max() ?? 0
        guard top > 0.15 else { study.effort = calm; return study }
        study.effort = calm.map { $0 / top }
        study.peak = times[calm.lastIndex { $0 >= top - 1e-9 }!]

        // A wave rises over 60% of the strongest moment and is over once it falls under 40%.
        var start: Int?, heights: [Double] = []
        for index in calm.indices {
            if let from = start {
                heights[heights.count - 1] = max(heights[heights.count - 1], calm[index])
                study.waves[study.waves.count - 1] = times[from]...times[index]
                if calm[index] < top * 0.40 { start = nil }
            } else if calm[index] > top * 0.60 {
                start = index
                heights.append(calm[index])
                study.waves.append(times[index]...times[index])
            }
        }
        let long = study.waves.indices.filter { study.waves[$0].upperBound - study.waves[$0].lowerBound >= 8 }
        study.waves = long.map { study.waves[$0] }
        study.strongest = long.indices.max { heights[long[$0]] < heights[long[$1]] }

        for index in moments.indices.dropLast(6) {
            let run = readings[index..<(index + 7)].filter(\.isClear).map(\.pace).sorted()
            guard run.count >= 6, run.last! - run[0] <= 16, run[run.count / 2] > study.fastest?.pace ?? 0 else { continue }
            study.fastest = (run[run.count / 2], times[index + 3])
        }
        return study
    }
}
