import AppKit
import AVFoundation
import Foundation

/// Export : une vidéo + une miniature JPG + un JSON par séquence, et un index par cassette.
enum Exporter {
    struct Item: Codable {
        var fichier: String
        var miniature: String
        var titre: String
        var description: String
        var date: String?
        var debut: String
        var fin: String
        var debutSecondes: Double
        var finSecondes: Double
        var confiance: Double
        var source: String
    }

    enum ExportError: LocalizedError {
        case failed(String)
        var errorDescription: String? { if case .failed(let m) = self { return m }; return nil }
    }

    /// ffmpeg : celui embarqué dans l'app, sinon Homebrew. Sans ffmpeg, AVFoundation prend le relais.
    static var ffmpegURL: URL? {
        let candidates = [Bundle.main.url(forResource: "ffmpeg", withExtension: nil)?.path,
                          "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].compactMap { $0 }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    static func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
        let parts = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.isEmpty ? "Sequence" : String(parts.joined(separator: "_").prefix(80))
    }

    /// 1990-08-11_Anniversaire.mp4, Date_inconnue_Promenade.mp4 ; suffixe _2, _3… si le nom existe déjà.
    static func baseName(for seg: Segment, in dir: URL, taken: inout Set<String>) -> String {
        let prefix = seg.date ?? "Date_inconnue"
        let base = "\(prefix)_\(slug(seg.title))"
        var name = base, n = 2
        while taken.contains(name) || FileManager.default.fileExists(atPath: dir.appendingPathComponent(name + ".mp4").path) {
            name = "\(base)_\(n)"; n += 1
        }
        taken.insert(name)
        return name
    }

    static func export(tape url: URL, tapeName: String, segments: [Segment], to folder: URL, reencode: Bool,
                       writeJPG: Bool = false, writeJSON: Bool = false, original: URL? = nil, audioSync: AudioSync = AudioSync(),
                       progress: @escaping @Sendable (Int, Int) -> Void) async throws -> URL {
        let dir = folder.appendingPathComponent(slug(tapeName), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var taken = Set<String>()
        var items: [Item] = []
        for (k, seg) in segments.enumerated() {
            try Task.checkCancellation()
            progress(k, segments.count)
            let name = baseName(for: seg, in: dir, taken: &taken)
            let out = dir.appendingPathComponent(name + ".mp4")
            // Garde-fou : on n'écrit jamais par-dessus la vidéo source.
            guard out.standardizedFileURL.path != url.standardizedFileURL.path else {
                throw ExportError.failed(L("le fichier de sortie serait la vidéo source"))
            }
            let jpg = dir.appendingPathComponent(name + ".jpg")
            let item = Item(fichier: out.lastPathComponent, miniature: writeJPG ? jpg.lastPathComponent : "", titre: seg.title,
                            description: seg.details, date: seg.date,
                            debut: Timecode.format(seg.start), fin: Timecode.format(seg.end),
                            debutSecondes: seg.start, finSecondes: seg.end, confiance: seg.confidence,
                            source: (original ?? url).lastPathComponent)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            if let ff = ffmpegURL {
                try await runFFmpeg(ff, src: url, seg: seg, out: out, reencode: reencode, audioSync: audioSync,
                                    imageFix: seg.imageFix ?? .none, audioFix: seg.audioFix ?? .none,
                                    metadata: metadata(for: seg, item: item, source: original ?? url))
            } else {
                try await exportAV(src: url, seg: seg, out: out, reencode: reencode)
            }
            // Date de la séquence sur le fichier, pour que la galerie la classe au bon endroit.
            if let d = seg.date, let date = Timecode.isoFormatter.date(from: d)?.addingTimeInterval(12 * 3600) {
                try? FileManager.default.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: out.path)
            }
            if writeJPG { try? await writeThumbnail(src: url, at: seg.thumbTime, to: jpg) }
            items.append(item)
            if writeJSON {
                try enc.encode(item).write(to: dir.appendingPathComponent(name + ".json"))
                try enc.encode(items).write(to: dir.appendingPathComponent("_index.json"))
            }
        }
        progress(segments.count, segments.count)
        return dir
    }

    /// Métadonnées écrites dans le MP4 (équivalent de l'EXIF d'une photo), en étiquettes MP4 standard :
    /// title, description, comment, date, creation_time (une seule fois), grouping = cassette d'origine,
    /// keywords, et synopsis = fiche complète de la séquence (JSON).
    /// Pas de « use_metadata_tags » : avec ffmpeg 9.1 il écrit la date deux fois (« x;x »).
    static func metadata(for seg: Segment, item: Item, source: URL) -> [(String, String)] {
        var m: [(String, String)] = [
            ("title", seg.title),
            ("grouping", source.lastPathComponent),
            ("keywords", "VHS; \(source.deletingPathExtension().lastPathComponent); \(Timecode.format(seg.start))-\(Timecode.format(seg.end))"),
        ]
        if !seg.details.isEmpty { m += [("description", seg.details), ("comment", seg.details)] }
        if let d = seg.date { m += [("creation_time", "\(d)T12:00:00Z"), ("date", d)] }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if let data = try? enc.encode(item), let json = String(data: data, encoding: .utf8) { m.append(("synopsis", json)) }
        return m
    }

    /// Arguments ffmpeg d'une séquence. Avec un calage du son, la piste son est relue à part
    /// à partir de l'instant correspondant (speed·début − offset), ralentie ou accélérée si besoin, puis réencodée en AAC.
    static func ffmpegArgs(src: URL, seg: Segment, out: URL, reencode: Bool, audioSync: AudioSync,
                           imageFix: ImageFix = .none, audioFix: AudioFix = .none,
                           metadata: [(String, String)]) -> [String] {
        // Retouche de l'image : réencodage obligatoire.
        let reencode = reencode || !imageFix.isIdentity
        let shift = !audioSync.isIdentity
        // Sur la durée d'une séquence, le décalage est traité en ligne droite entre son début et sa fin.
        let aStart = audioSync.audioTime(at: seg.start)
        let k = (audioSync.audioTime(at: seg.end) - aStart) / max(0.001, seg.duration)
        var args = ["-v", "error", "-y", "-ss", String(format: "%.3f", seg.start), "-i", src.path]
        if shift { args += ["-ss", String(format: "%.3f", max(0, aStart)), "-i", src.path] }
        args += ["-t", String(format: "%.3f", seg.duration), "-map", "0:v:0", "-map", shift ? "1:a?" : "0:a?", "-map_metadata", "-1"]
        if shift {
            var filters: [String] = []
            if abs(k - 1) > 1e-7 { filters.append(String(format: "atempo=%.6f", k)) }
            // Début de cassette : il manque du son avant le début, on comble par du silence.
            if aStart < 0 { filters.append("adelay=\(Int((-aStart / k * 1000).rounded())):all=1") }
            filters += audioFix.ffmpegFilters
            if !filters.isEmpty { args += ["-af", filters.joined(separator: ",")] }
        } else if !audioFix.isIdentity {
            args += ["-af", audioFix.ffmpegFilters.joined(separator: ",")]
        }
        if let vf = imageFix.ffmpegFilter { args += ["-vf", vf] }
        for (k, v) in metadata { args += ["-metadata", "\(k)=\(v)"] }
        if reencode {
            // Précision à l'image près ; encodeur matériel Apple, qualité élevée.
            args += ["-c:v", "hevc_videotoolbox", "-q:v", "65", "-tag:v", "hvc1", "-c:a", "aac", "-b:a", "192k"]
        } else {
            // Sans réencodage : qualité d'origine, coupe sur l'image clé la plus proche (~0,5 s).
            args += shift || !audioFix.isIdentity ? ["-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-avoid_negative_ts", "make_zero"]
                          : ["-c", "copy", "-avoid_negative_ts", "make_zero"]
        }
        args += ["-movflags", "+faststart", out.path]
        return args
    }

    private static func runFFmpeg(_ ff: URL, src: URL, seg: Segment, out: URL, reencode: Bool, audioSync: AudioSync,
                                  imageFix: ImageFix, audioFix: AudioFix, metadata: [(String, String)]) async throws {
        let args = ffmpegArgs(src: src, seg: seg, out: out, reencode: reencode, audioSync: audioSync,
                              imageFix: imageFix, audioFix: audioFix, metadata: metadata)

        let p = Process()
        p.executableURL = ff
        p.arguments = args
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().async { p.waitUntilExit(); c.resume() }
            }
        } onCancel: { p.terminate() }
        let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard p.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: out)
            throw ExportError.failed("ffmpeg : \(msg.prefix(300))")
        }
    }

    private static func exportAV(src: URL, seg: Segment, out: URL, reencode: Bool) async throws {
        let asset = AVURLAsset(url: src)
        let preset = reencode ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetPassthrough
        guard let s = AVAssetExportSession(asset: asset, presetName: preset) else { throw ExportError.failed(L("export impossible")) }
        s.outputURL = out
        s.outputFileType = .mp4
        s.timeRange = CMTimeRange(start: CMTime(seconds: seg.start, preferredTimescale: 600),
                                  duration: CMTime(seconds: seg.duration, preferredTimescale: 600))
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = seg.title as NSString
        s.metadata = [title]
        try? FileManager.default.removeItem(at: out)
        await s.export()
        if s.status != .completed { throw ExportError.failed(s.error?.localizedDescription ?? L("échec de l'export")) }
    }

    static func writeThumbnail(src: URL, at t: Double, to out: URL) async throws {
        // ffmpeg lit tous les formats (AVI compris) ; AVFoundation en secours.
        if let ff = ffmpegURL {
            let p = Process()
            p.executableURL = ff
            p.arguments = ["-v", "error", "-y", "-ss", String(format: "%.3f", t), "-i", src.path,
                           "-frames:v", "1", "-vf", "scale=768:576", "-q:v", "3", out.path]
            p.standardError = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().async { p.waitUntilExit(); c.resume() }
            }
            if p.terminationStatus == 0 { return }
        }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: src))
        gen.appliesPreferredTrackTransform = true
        let (cg, _) = try await gen.image(at: CMTime(seconds: t, preferredTimescale: 600))
        // Les VHS sont en 4:3 : on redimensionne à 768x576 pour corriger les pixels non carrés.
        let w = 768, h = 576
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let img = ctx.makeImage(),
              let data = NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return }
        try data.write(to: out)
    }
}
