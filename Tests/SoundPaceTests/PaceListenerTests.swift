import XCTest
@testable import SoundPace

final class PaceListenerTests: XCTestCase {
    /// Short knocks at `pace` a minute, and a tone for `voice` of every second.
    private func hear(rate: Double = 48_000, seconds: Double = 14, loud: Double = 1, pace: (Double) -> Double, voice: Double = 0) -> [PaceListener.Reading] {
        let listener = PaceListener(sampleRate: rate), block = Int(rate / 50)
        var beat = 0.0, readings: [PaceListener.Reading] = [], seed: UInt64 = 7, tone = 0.0
        func random() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        for step in 0..<Int(seconds * 50) {
            let start = Double(step) / 50
            let samples = (0..<block).map { index -> Float in
                let t = start + Double(index) / rate
                beat += pace(t) / 60 / rate
                tone += 2 * .pi * (450 + 60 * sin(t * 5)) / rate
                let since = beat.truncatingRemainder(dividingBy: 1) / max(0.01, pace(t) / 60)
                let knock = pace(t) > 0 ? random() * exp(-since * 60) * 0.3 : 0
                let call = t.truncatingRemainder(dividingBy: 1) < voice ? (sin(tone) + 0.4 * sin(2 * tone)) * 0.1 : 0
                return Float(random() * 0.001 + (knock + call) * loud)
            }
            samples.withUnsafeBufferPointer(listener.add)
            if step % 25 == 24 { readings.append(listener.read()) }
        }
        return readings
    }

    func testFindsThePaceAndNotHalfOrDoubleOfIt() throws {
        for (rate, pace) in [(48_000.0, 60.0), (48_000, 100), (44_100, 150), (24_000, 200), (16_000, 120)] {
            let last = try XCTUnwrap(hear(rate: rate, pace: { _ in pace }).last)
            XCTAssertEqual(last.pace, pace, accuracy: 4, "at \(rate)")
            XCTAssertTrue(last.isClear, "at \(rate)")
        }
    }

    func testFollowsWhenItGetsFaster() {
        let clear = hear(seconds: 40, pace: { 100 + 2 * $0 }).dropFirst(18).filter(\.isClear).map(\.pace)
        XCTAssertGreaterThan(clear.count, 25)
        XCTAssertLessThan(clear.first ?? 999, 125)
        XCTAssertGreaterThan(clear.last ?? 0, 160)
    }

    func testVoiceIsAShareOfTheTime() {
        XCTAssertEqual(hear(pace: { _ in 0 }, voice: 0.5).last!.voice, 0.5, accuracy: 0.1)
        XCTAssertEqual(hear(pace: { _ in 0 }, voice: 0.2).last!.voice, 0.2, accuracy: 0.1)
        XCTAssertLessThan(hear(pace: { _ in 120 }).last!.voice, 0.1, "knocking is no voice")
    }

    func testLoudnessIsAboveTheRoom() {
        let soft = hear(loud: 0.1, pace: { _ in 0 }, voice: 0.5).last!.loudness, loud = hear(pace: { _ in 0 }, voice: 0.5).last!.loudness
        XCTAssertEqual(loud - soft, 20, accuracy: 3, "ten times the amplitude is twenty decibels")
        XCTAssertLessThan(hear(pace: { _ in 0 }).last!.loudness, 6)
    }

    func testAnEmptyRoomHasNothingClear() {
        for reading in hear(seconds: 20, pace: { _ in 0 }) {
            XCTAssertLessThan(reading.voice, 0.05)
            XCTAssertFalse(reading.isClear)
        }
    }

    func testBlocksCanHaveAnySize() {
        let sound = (0..<(16_000 * 12)).map { (index: Int) -> Float in
            let loud: Double = (index / 4_000) % 2 == 0 ? 0.2 : 0.001
            return Float(sin(Double(index) * 0.2) * loud)
        }
        let whole = PaceListener(sampleRate: 16_000), pieces = PaceListener(sampleRate: 16_000)
        sound.withUnsafeBufferPointer { all in
            whole.add(all)
            var at = 0, size = 1
            while at < all.count { let end = min(all.count, at + size); pieces.add(UnsafeBufferPointer(rebasing: all[at..<end])); at = end; size = size * 3 % 1_009 + 1 }
        }
        XCTAssertEqual(whole.read(), pieces.read())
    }

    func testNothingAtAll() {
        let listener = PaceListener(sampleRate: 48_000)
        listener.add(UnsafeBufferPointer(start: nil, count: 0))
        XCTAssertEqual(listener.read(), .init())
    }
}
