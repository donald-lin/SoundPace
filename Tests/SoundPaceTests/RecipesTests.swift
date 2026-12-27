import XCTest
import SoundPace

// The three from the README, word for word, so that they keep working.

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

/// What to say to somebody skipping rope. Nil while there is nothing sure to say.
func advice(_ now: PaceListener.Reading, target: Double) -> String? {
    guard now.isClear else { return nil }
    switch now.pace / target {
    case ..<0.94: return "Faster, you're at \(Int(now.pace))"
    case 1.06...: return "Easy, you're at \(Int(now.pace))"
    default: return "That's it"
    }
}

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

final class RecipesTests: XCTestCase {
    private func reading(_ pace: Double, clear: Bool = true) -> PaceListener.Reading { .init(pace: pace, clarity: clear ? 0.9 : 0.1) }

    func testAdvice() {
        XCTAssertEqual(advice(reading(120), target: 140), "Faster, you're at 120")
        XCTAssertEqual(advice(reading(138), target: 140), "That's it")
        XCTAssertEqual(advice(reading(170), target: 140), "Easy, you're at 170")
        XCTAssertNil(advice(reading(120, clear: false), target: 140))
    }

    func testMachineWatch() {
        var watch = MachineWatch()
        for _ in 0..<200 { XCTAssertFalse(watch.isOff(reading(90))) }
        XCTAssertFalse(watch.isOff(reading(70)), "one odd reading is nothing")
        XCTAssertFalse(watch.isOff(reading(91)))
        XCTAssertTrue((0..<25).map { _ in watch.isOff(reading(75)) }.contains(true))
        XCTAssertTrue((0..<25).map { _ in watch.isOff(reading(90, clear: false)) }.contains(true), "it stopped")
    }

    func testHighlightsNeedAFile() {
        XCTAssertThrowsError(try highlights(in: URL(fileURLWithPath: "/nowhere.wav")))
    }
}
