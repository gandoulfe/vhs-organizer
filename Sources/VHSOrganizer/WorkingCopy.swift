import Foundation

/// Copie de travail MP4 pour les formats que macOS ne sait pas lire (AVI, MPG, MKV…).
/// Elle sert à la lecture, aux miniatures et à l'analyse. L'export repart toujours du fichier d'origine.
/// La vidéo est recopiée telle quelle quand c'est possible (H.264, HEVC), sinon réencodée en HEVC.
enum WorkingCopy {
    static let nativeExtensions: Set<String> = ["mp4", "mov", "m4v"]
    static let otherExtensions: Set<String> = ["avi", "mpg", "mpeg", "mkv", "wmv", "vob", "mts", "m2ts", "ts", "dv", "3gp", "flv", "divx"]

    static func needed(for url: URL) -> Bool { !nativeExtensions.contains(url.pathExtension.lowercased()) }

    static let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VHS Organizer/copies", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static var ffprobeURL: URL? {
        guard let ff = Exporter.ffmpegURL else { return nil }
        let p = ff.deletingLastPathComponent().appendingPathComponent("ffprobe")
        return FileManager.default.isExecutableFile(atPath: p.path) ? p : nil
    }

    struct Probe { var duration: Double?; var videoCodec: String? }

    static func probe(_ url: URL) async -> Probe {
        guard let fp = ffprobeURL,
              let out = try? await run(fp, ["-v", "error", "-select_streams", "v:0", "-show_entries", "format=duration:stream=codec_name",
                                            "-of", "json", url.path]),
              let json = try? JSONSerialization.jsonObject(with: out) as? [String: Any] else { return Probe() }
        let d = ((json["format"] as? [String: Any])?["duration"] as? String).flatMap(Double.init)
        let c = ((json["streams"] as? [[String: Any]])?.first?["codec_name"]) as? String
        return Probe(duration: d, videoCodec: c)
    }

    /// Fabrique la copie (dans un fichier temporaire renommé à la fin : jamais de copie à moitié faite).
    static func make(from src: URL, to dst: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let ff = Exporter.ffmpegURL else {
            throw Exporter.ExportError.failed(L("Ce format demande FFmpeg, qui n'est pas installé sur ce Mac."))
        }
        let info = await probe(src)
        let copyVideo = ["h264", "hevc"].contains(info.videoCodec ?? "")
        let tmp = dst.deletingLastPathComponent().appendingPathComponent(".en_cours_" + dst.lastPathComponent)
        try? FileManager.default.removeItem(at: tmp)
        var args = ["-v", "error", "-nostdin", "-y", "-i", src.path, "-map", "0:v:0", "-map", "0:a?"]
        args += copyVideo ? ["-c:v", "copy"] : ["-c:v", "hevc_videotoolbox", "-q:v", "60", "-tag:v", "hvc1", "-pix_fmt", "yuv420p"]
        args += ["-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-progress", "pipe:1", "-f", "mp4", tmp.path]
        let total = info.duration ?? 0
        try await run(ff, args) { line in
            if total > 0, line.hasPrefix("out_time_us="), let us = Double(line.dropFirst(12)) {
                progress(max(0, min(1, us / 1_000_000 / total)))
            }
        }
        try? FileManager.default.removeItem(at: dst)
        try FileManager.default.moveItem(at: tmp, to: dst)
    }

    /// Lance un programme ; s'arrête proprement si la tâche est annulée (bouton Pause).
    @discardableResult
    static func run(_ exe: URL, _ args: [String], onLine: (@Sendable (String) -> Void)? = nil) async throws -> Data {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        let collected = LockedData()
        let lines = LineSplitter()
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            collected.append(d)
            // Une ligne peut arriver en deux morceaux : on ne transmet que les lignes complètes.
            if let onLine { lines.feed(d).forEach(onLine) }
        }
        let errData = LockedData()
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if !d.isEmpty { errData.append(d) }
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data, Error>) in
                p.terminationHandler = { proc in
                    out.fileHandleForReading.readabilityHandler = nil
                    err.fileHandleForReading.readabilityHandler = nil
                    collected.append(out.fileHandleForReading.readDataToEndOfFile())
                    errData.append(err.fileHandleForReading.readDataToEndOfFile())
                    if proc.terminationStatus == 0 {
                        c.resume(returning: collected.data)
                    } else if proc.terminationReason == .uncaughtSignal {
                        c.resume(throwing: CancellationError())
                    } else {
                        let msg = String(data: errData.data, encoding: .utf8) ?? ""
                        c.resume(throwing: Exporter.ExportError.failed(L("Lecture du fichier impossible :") + " " + msg.trimmingCharacters(in: .whitespacesAndNewlines).suffix(600)))
                    }
                }
                do {
                    try p.run()
                    // Pause demandée juste avant le démarrage : on arrête tout de suite.
                    if Task.isCancelled { p.terminate() }
                } catch { c.resume(throwing: error) }
            }
        } onCancel: {
            // terminate() sur un programme pas encore lancé fait planter l'app.
            if p.isRunning { p.terminate() }
        }
    }
}

/// Découpe un flux en lignes complètes, même quand une ligne arrive en plusieurs morceaux.
final class LineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()
    func feed(_ d: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        pending.append(d)
        var out: [String] = []
        while let i = pending.firstIndex(of: 0x0A) {
            out.append(String(decoding: pending[pending.startIndex..<i], as: UTF8.self))
            pending.removeSubrange(pending.startIndex...i)
        }
        return out
    }
}

final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var d = Data()
    func append(_ x: Data) { lock.lock(); d.append(x); lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return d }
}
