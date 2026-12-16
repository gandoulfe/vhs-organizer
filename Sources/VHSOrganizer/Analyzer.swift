import AVFoundation
import CoreGraphics
import Foundation
import Vision

enum AnalyzerError: LocalizedError {
    case unreadable
    var errorDescription: String? { L("vidéo illisible") }
}

/// Préanalyse : 1 image par seconde → histogramme, luminosité, date incrustée (OCR).
enum Analyzer {
    static func analyze(url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> Analysis {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 1 else { throw AnalyzerError.unreadable }

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 720, height: 576)
        // Les VHS numérisées ont une image clé toutes les ~0,5 s : tolérance large = décodage rapide.
        let tol = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceBefore = tol
        gen.requestedTimeToleranceAfter = tol

        let times = stride(from: 0.5, to: duration, by: 1.0).map { CMTime(seconds: $0, preferredTimescale: 600) }
        var samples: [Sample] = []
        samples.reserveCapacity(times.count)
        var i = 0
        for await result in gen.images(for: times) {
            try Task.checkCancellation()
            let t = result.requestedTime.seconds
            if let img = try? result.image {
                let sample: Sample = autoreleasepool {
                    let (h, luma) = features(img)
                    // OCR une image sur deux, inutile sur du noir.
                    let date = (i % 2 == 0 && luma > 0.05) ? readDate(img) : nil
                    let q: [UInt16] = h.map { (v: Float) -> UInt16 in UInt16(Swift.min(Float(10000), (v * Float(10000)).rounded())) }
                    return Sample(t: t, h: q, luma: luma, date: date)
                }
                samples.append(sample)
            }
            i += 1
            if i % 15 == 0 { progress(Double(i) / Double(times.count)) }
        }
        guard samples.count > 2 else { throw AnalyzerError.unreadable }
        let (cuts, segments) = Segmenter.run(samples: samples, duration: duration)
        progress(1)
        return Analysis(duration: duration, samples: samples, cuts: cuts, segments: segments)
    }

    /// Histogramme RGB 4x4x4 normalisé + luminosité moyenne (0…1), sur une vignette 64x48.
    static func features(_ img: CGImage) -> ([Float], Float) {
        let w = 64, h = 48
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        buf.withUnsafeMutableBytes { p in
            guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            ctx.interpolationQuality = .low
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var hist = [Float](repeating: 0, count: 64)
        var luma: Float = 0
        for i in stride(from: 0, to: buf.count, by: 4) {
            let r = Int(buf[i]), g = Int(buf[i + 1]), b = Int(buf[i + 2])
            hist[(r >> 6) * 16 + (g >> 6) * 4 + (b >> 6)] += 1
            let rf = Float(r), gf = Float(g), bf = Float(b)
            let y: Float = 0.299 * rf
            luma += y + 0.587 * gf + 0.114 * bf
        }
        let n = Float(w * h)
        return (hist.map { $0 / n }, luma / n / 255)
    }

    /// Lit la date incrustée par le caméscope (en bas de l'image), ex. « 11/ 8/90 ».
    static func readDate(_ img: CGImage) -> String? {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        // Repère Vision : origine en bas à gauche. Moitié droite, 45 % du bas.
        req.regionOfInterest = CGRect(x: 0.25, y: 0, width: 0.75, height: 0.45)
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        guard (try? handler.perform([req])) != nil else { return nil }
        let text = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        return DateParser.parse(text)
    }
}

enum DateParser {
    private static let regex = try! NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})\s*[/.\-]\s*(\d{1,2})\s*[/.\-]\s*(\d{2}|\d{4})(?!\d)"#)

    /// « 11/ 8/90 » → « 1990-08-11 ». Renvoie nil si rien de plausible.
    static func parse(_ text: String) -> String? {
        let ns = text as NSString
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let d = Int(ns.substring(with: m.range(at: 1))),
                  let mo = Int(ns.substring(with: m.range(at: 2))),
                  var y = Int(ns.substring(with: m.range(at: 3))) else { continue }
            if y < 100 { y += (y >= 70 ? 1900 : 2000) }
            guard (1...31).contains(d), (1...12).contains(mo), (1970...2015).contains(y) else { continue }
            return String(format: "%04d-%02d-%02d", y, mo, d)
        }
        return nil
    }
}
