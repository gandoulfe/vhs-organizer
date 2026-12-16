// Test de l'analyse sans interface : swiftc Models Analyzer Segmenter + ce fichier.
import Foundation

let path = CommandLine.arguments[1]
let start = Date()
let sem = DispatchSemaphore(value: 0)
Task {
    do {
        var a: Analysis
        if path.hasSuffix(".json") {
            // Mesures déjà enregistrées : on ne refait que la segmentation.
            a = try JSONDecoder().decode(Analysis.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            (a.cuts, a.segments) = Segmenter.run(samples: a.samples, duration: a.duration)
        } else {
            a = try await Analyzer.analyze(url: URL(fileURLWithPath: path)) { p in
                FileHandle.standardError.write("\r\(Int(p * 100)) %".data(using: .utf8)!)
            }
        }
        let reads = a.samples.compactMap(\.date)
        print("\nDurée \(Timecode.format(a.duration)) · \(a.samples.count) images · \(a.cuts.count) plans · \(reads.count) dates lues en \(Int(Date().timeIntervalSince(start))) s")
        var counts: [String: Int] = [:]
        for d in reads { counts[d, default: 0] += 1 }
        print("Dates lues :", counts.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " "))
        for (i, s) in a.segments.enumerated() {
            print(String(format: "%2d", i + 1), Timecode.format(s.start), "→", Timecode.format(s.end), s.date ?? "date ?", String(format: "%.2f", s.confidence), s.title, "|", s.reason)
        }
        // N'écrit l'analyse que vers un fichier .json qui n'existe pas encore (jamais dans une vidéo).
        if CommandLine.arguments.count == 3, CommandLine.arguments[2].hasSuffix(".json"),
           !FileManager.default.fileExists(atPath: CommandLine.arguments[2]) {
            try JSONEncoder().encode(a).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
    } catch { print("ERREUR", error) }
    sem.signal()
}
sem.wait()

// Test d'export : vhs-cli <analyse.json> <vidéo> <dossier>  → exporte les séquences 5 et 8.
if CommandLine.arguments.count == 4, CommandLine.arguments[1].hasSuffix(".json") {
    let sem2 = DispatchSemaphore(value: 0)
    Task {
        do {
            var a = try JSONDecoder().decode(Analysis.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
            a.segments = Segmenter.run(samples: a.samples, duration: a.duration).segments
            var segs = [a.segments[4], a.segments[7]]
            segs[0].title = "Bébé à la maison"
            segs[0].details = "Soirée à la maison, cuisine."
            let t0 = Date()
            let dir = try await Exporter.export(tape: URL(fileURLWithPath: CommandLine.arguments[2]), tapeName: "divers 1990-1991",
                                                segments: segs, to: URL(fileURLWithPath: CommandLine.arguments[3]), reencode: false, writeJPG: true, writeJSON: false) { _, _ in }
            print("Export OK en \(Int(Date().timeIntervalSince(t0))) s →", dir.path)
        } catch { print("ERREUR export", error) }
        sem2.signal()
    }
    sem2.wait()
}
