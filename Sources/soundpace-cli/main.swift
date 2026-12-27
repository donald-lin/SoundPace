import Foundation
import SoundPace

let arguments = Array(CommandLine.arguments.dropFirst()), files = arguments.filter { !$0.hasPrefix("--") }
guard let path = files.first, files.count == 1, arguments.allSatisfy({ !$0.hasPrefix("--") || $0 == "--csv" }) else {
    FileHandle.standardError.write(Data("usage: soundpace <sound file> [--csv]\n".utf8))
    exit(64)
}

do {
    let session = try Session(contentsOf: URL(fileURLWithPath: path)), study = session.study()
    if arguments.contains("--csv") {
        print("seconds,loudness_db,voice,pace,clarity,effort")
        for (moment, effort) in zip(session.moments, study.effort) {
            let r = moment.reading
            print(String(format: "%.1f,%.1f,%.3f,%.0f,%.2f,%.3f", moment.time, r.loudness, r.voice, r.pace, r.clarity, effort))
        }
        exit(0)
    }
    func clock(_ time: TimeInterval) -> String { String(format: "%d:%02d", Int(time.rounded()) / 60, Int(time.rounded()) % 60) }
    let bars = Array(" ▁▂▃▄▅▆▇█"), step = max(1, study.effort.count / 60)
    print("effort   " + String(stride(from: 0, to: study.effort.count, by: step).map { bars[min(8, Int((study.effort[$0..<min($0 + step, study.effort.count)].max() ?? 0) * 8.99))] }))
    print("length   " + clock(session.moments.last?.time ?? 0))
    print("peak     " + (study.peak.map(clock) ?? "none"))
    print("waves    \(study.waves.count)" + (study.waves.isEmpty ? "" : "  " + study.waves.enumerated().map { "\(clock($1.lowerBound))-\(clock($1.upperBound))\($0 == study.strongest ? " (strongest)" : "")" }.joined(separator: ", ")))
    print("fastest  " + (study.fastest.map { "\(Int($0.pace)) a minute at \(clock($0.time))" } ?? "no clear pace"))
} catch {
    FileHandle.standardError.write(Data("can't read \(path): \(error.localizedDescription)\n".utf8))
    exit(1)
}
