import AVFoundation
import XCTest
@testable import SoundPace

final class SessionTests: XCTestCase {
    private func session(minutes: Double, _ level: (Double) -> Double, pace: (Double) -> Double = { _ in 0 }) -> Session {
        var session = Session()
        for step in 0..<Int(minutes * 120) {
            let t = Double(step) / 2, p = pace(t)
            session.add(.init(loudness: 40 * level(t), level: 40 * level(t) - 30, voice: 0.7 * level(t), pace: p, clarity: p > 0 ? 0.8 : 0), at: t)
        }
        return session
    }
    private func hill(_ t: Double, _ at: Double, _ width: Double = 25) -> Double { exp(-pow((t - at) / width, 2)) }

    func testThreeWavesTheLastTheStrongest() throws {
        let study = session(minutes: 9, { 0.05 + 0.65 * self.hill($0, 100) + 0.7 * self.hill($0, 260) + 0.95 * self.hill($0, 420) }, pace: { (240...275).contains($0) ? 190 : 0 }).study()
        XCTAssertEqual(study.waves.count, 3)
        XCTAssertEqual(study.strongest, 2)
        XCTAssertEqual(try XCTUnwrap(study.peak), 420, accuracy: 6)
        XCTAssertEqual(study.fastest?.pace, 190)
        XCTAssertEqual(study.effort.max() ?? 0, 1, accuracy: 1e-9)
    }

    func testAnEarlyWaveDoesNotHideAStrongerOne() throws {
        let study = session(minutes: 6) { $0 < 90 ? 0.7 : $0 < 200 ? 0.08 : $0 < 260 ? 1 : 0.05 }.study()
        XCTAssertGreaterThan(try XCTUnwrap(study.peak), 200)
        XCTAssertEqual(study.strongest, 1)
    }

    /// Found with a real recording: compressed files begin with a moment of plain zeros, and that
    /// was taken for a very quiet room, against which nothing later could be compared.
    func testZerosAtTheStartAreNoQuietRoom() throws {
        let rate = 16_000.0, listener = PaceListener(sampleRate: rate)
        var session = Session(), seed: UInt64 = 3
        func random() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        for half in 0..<400 {
            let t = Double(half) / 2, loud: Double = t < 10 ? 0 : t < 110 ? 0.05 : t < 150 ? 0 : t < 180 ? 0.15 : 0
            let samples = (0..<8_000).map { (index: Int) -> Float in
                let time = t + Double(index) / rate
                guard time > 0.1 else { return 0 }
                let call = sin(time * 2 * .pi * 1.7) > -0.3 ? sin(time * 2 * .pi * 430) : 0
                return Float(random() * 0.002 + call * loud)
            }
            samples.withUnsafeBufferPointer(listener.add)
            session.add(listener.read(), at: t + 0.5)
        }
        XCTAssertLessThan(session.moments[14].reading.loudness, 10, "it was quiet there")
        let study = session.study()
        XCTAssertEqual(try XCTUnwrap(study.peak), 166, accuracy: 16)
        XCTAssertEqual(study.waves.count, 2)
        XCTAssertEqual(study.strongest, 1)
    }

    func testAShortPeakInALongSessionIsNotCutOff() throws {
        XCTAssertEqual(try XCTUnwrap(session(minutes: 80) { 0.2 + 0.8 * self.hill($0, 3_010, 20) }.study().peak), 3_010, accuracy: 6)
    }

    func testAQuietOrEmptySessionClaimsNothing() {
        let quiet = session(minutes: 3) { _ in 0.02 }.study()
        XCTAssertNil(quiet.peak)
        XCTAssertTrue(quiet.waves.isEmpty)
        XCTAssertNil(quiet.fastest)
        XCTAssertEqual(Session().study(), Session.Study())
    }

    func testPaceAloneWorksWithoutAVoice() throws {
        var drum = Session()
        for step in 0..<600 { let t = Double(step) / 2; drum.add(.init(level: t < 20 ? 0 : 20 + 10 * hill(t, 200, 30), voice: 0, pace: 100 + 80 * hill(t, 200, 30), clarity: 0.9), at: t) }
        XCTAssertEqual(try XCTUnwrap(drum.study().peak), 200, accuracy: 10)
    }

    func testReadsAFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("soundpace-test.caf"), rate = 44_100.0
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!, file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 20))!
            buffer.frameLength = buffer.frameCapacity
            for i in 0..<Int(buffer.frameLength) {
                let t = Double(i) / rate, since = t.truncatingRemainder(dividingBy: 0.5) // 120 a minute
                buffer.floatChannelData![0][i] = Float(sin(t * 9_000) * exp(-since * 50) * 0.4 + sin(t * 777.7) * 0.0005)
            }
            try file.write(from: buffer)
        }
        let session = try Session(contentsOf: url)
        XCTAssertEqual(session.moments.count, 40, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(session.moments.last).reading.pace, 120, accuracy: 4)
    }
}
