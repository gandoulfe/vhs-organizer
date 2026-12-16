import AVFoundation
import CoreGraphics
import Foundation

/// Analyse d'une séquence et proposition de retouche (image et son), modérée.
enum AutoFix {
    struct Result {
        var image = ImageFix.none
        var audio = AudioFix.none
        /// Ce qui a été détecté, en clair.
        var findings: [String] = []
    }

    static func analyze(url: URL, seg: Segment, sync: AudioSync) async -> Result {
        var r = Result()
        guard !seg.isEmpty, seg.duration > 2 else { r.findings = [L("Séquence vide ou trop courte : rien à corriger.")]; return r }
        let (img, f1) = await analyzeImage(url: url, seg: seg)
        let (aud, f2) = await analyzeAudio(url: url, seg: seg, sync: sync)
        r.image = img; r.audio = aud; r.findings = f1 + f2
        if r.findings.isEmpty { r.findings = [L("Rien de notable : image et son corrects.")] }
        return r
    }

    // MARK: - Image

    struct FrameStats {
        var p1 = 0.0, p99 = 1.0, mean = 0.5, sat = 0.3
        var cast: (r: Double, g: Double, b: Double)?
        var noise = 0.0, chroma = 0.0, band = 0.0
    }

    static func analyzeImage(url: URL, seg: Segment) async -> (ImageFix, [String]) {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let n = 12
        var stats: [FrameStats] = []
        for i in 0..<n {
            let t = seg.start + 1 + (seg.duration - 2) * (Double(i) + 0.5) / Double(n)
            guard let (cg, _) = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)),
                  let s = frameStats(cg), s.mean > 0.06, s.p99 - s.p1 > 0.08 else { continue }
            stats.append(s)
        }
        guard stats.count >= 3 else { return (.none, [L("Image trop sombre ou vide pour être analysée.")]) }
        func med(_ f: (FrameStats) -> Double) -> Double { let v = stats.map(f).sorted(); return v[v.count / 2] }

        var fix = ImageFix.none
        var notes: [String] = []
        // Tons
        let p1 = med(\.p1), p99 = med(\.p99), mean = med(\.mean)
        let spread = p99 - p1
        if spread < 0.82 { fix.contrast = min(1.25, max(1, 0.9 / spread)); notes.append(L("image terne")) }
        if mean < 0.33 { fix.brightness = min(0.1, (0.42 - mean) * 0.5); notes.append(L("image sombre")) }
        else if mean > 0.66 { fix.brightness = max(-0.06, (0.58 - mean) * 0.4); notes.append(L("image surexposée")) }
        // Couleurs
        let sat = med(\.sat)
        if sat < 0.24 { fix.saturation = min(1.35, max(1, 0.28 / max(sat, 0.05))); notes.append(L("couleurs délavées")) }
        let casts = stats.compactMap(\.cast)
        if casts.count >= 3 {
            let r = casts.map(\.r).sorted()[casts.count / 2], g = casts.map(\.g).sorted()[casts.count / 2], b = casts.map(\.b).sorted()[casts.count / 2]
            // Correction à moitié seulement : une dominante mesurée sur quelques images reste approximative.
            let w = 0.5 * (b - r) / (0.12 * (b + r)), t = 0.5 * (1 - (r + b) / 2 / g) / 0.08
            if abs(w) > 0.12 { fix.warmth = min(0.35, max(-0.35, w)); notes.append(w > 0 ? L("dominante bleue (froide)") : L("dominante jaune-orangée")) }
            if abs(t) > 0.15 { fix.tint = min(0.35, max(-0.35, t)); notes.append(t > 0 ? L("dominante verte") : L("dominante magenta")) }
        }
        // Bruit et netteté
        let noise = med(\.noise)
        if noise > 1.2 { fix.denoise = min(0.8, (noise - 1.2) / 3 + 0.2); notes.append(noise > 3 ? L("beaucoup de grain") : L("grain visible")) }
        fix.sharpen = max(0, min(0.3, 0.25 - 0.25 * fix.denoise))
        // Couleurs qui bavent
        let chroma = med(\.chroma)
        if chroma >= 1 { fix.chromaShift = min(6, chroma.rounded()); notes.append(LF("couleurs décalées de %d px", Int(fix.chromaShift))) }
        // Bande du bas
        let band = med(\.band)
        if band > 0.008 { fix.cropBottom = min(0.06, band + 0.005); notes.append(L("parasites en bas de l'image")) }
        return (fix, notes.isEmpty ? [] : [LF("Image : %@.", notes.joined(separator: ", "))])
    }

    /// Mesures d'une image (pixels ramenés en RGBA 8 bits).
    static func frameStats(_ cg: CGImage) -> FrameStats? {
        let w = cg.width, h = cg.height
        guard w > 32, h > 32 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Rangée 0 = haut de l'image.
        var Y = [Float](repeating: 0, count: w * h), C = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let r = Float(px[4 * i]) / 255, g = Float(px[4 * i + 1]) / 255, b = Float(px[4 * i + 2]) / 255
            Y[i] = 0.299 * r + 0.587 * g + 0.114 * b
            C[i] = max(r, g, b) - min(r, g, b)
        }
        // Cadre utile : on écarte les bandes noires laissées par la numérisation (côtés, bas).
        func colMean(_ x: Int) -> Float { var s: Float = 0; for y in stride(from: 0, to: h, by: 4) { s += Y[y * w + x] }; return s / Float((h + 3) / 4) }
        func rowMean(_ y: Int) -> Float { var s: Float = 0; for x in stride(from: 0, to: w, by: 4) { s += Y[y * w + x] }; return s / Float((w + 3) / 4) }
        var bx0 = 0, bx1 = w - 1, by0 = 0, by1 = h - 1
        while bx0 < w / 4 && colMean(bx0) < 0.05 { bx0 += 1 }
        while bx1 > 3 * w / 4 && colMean(bx1) < 0.05 { bx1 -= 1 }
        while by0 < h / 4 && rowMean(by0) < 0.05 { by0 += 1 }
        while by1 > 3 * h / 4 && rowMean(by1) < 0.05 { by1 -= 1 }
        let mx0 = bx0 + (bx1 - bx0) / 50, mx1 = bx1 - (bx1 - bx0) / 50, my0 = by0 + (by1 - by0) / 50, my1 = by1 - (by1 - by0) / 50
        var hist = [Int](repeating: 0, count: 256)
        var satSum = 0.0, satN = 0, nr = 0.0, ng = 0.0, nb = 0.0, nn = 0
        for yy in my0...my1 { for xx in mx0...mx1 {
            let i = yy * w + xx
            let r = Float(px[4 * i]) / 255, g = Float(px[4 * i + 1]) / 255, b = Float(px[4 * i + 2]) / 255
            let y = Y[i]
            let mx = max(r, g, b), mn = min(r, g, b)
            hist[min(255, Int(y * 255))] += 1
            if y > 0.1 && y < 0.9 {
                let s = mx > 0 ? (mx - mn) / mx : 0
                satSum += Double(s); satN += 1
                if s < 0.2 && y > 0.3 && y < 0.85 { nr += Double(r); ng += Double(g); nb += Double(b); nn += 1 }
            }
        } }
        var st = FrameStats()
        let total = max(1, (my1 - my0 + 1) * (mx1 - mx0 + 1))
        var acc = 0
        var p1 = -1, p99 = -1, sumY = 0.0
        for v in 0..<256 {
            acc += hist[v]; sumY += Double(v * hist[v])
            if p1 < 0 && acc >= total / 100 { p1 = v }
            if p99 < 0 && acc >= total * 99 / 100 { p99 = v }
        }
        st.p1 = Double(p1) / 255; st.p99 = Double(max(p99, p1)) / 255; st.mean = sumY / Double(total) / 255
        st.sat = satN > 0 ? satSum / Double(satN) : 0.3
        if nn > total / 50 { st.cast = (nr / Double(nn), ng / Double(nn), nb / Double(nn)) }

        // Bruit (méthode d'Immerkær), en niveaux 0–255, sur la partie centrale.
        var acc2 = 0.0, cnt = 0
        for y in stride(from: max(1, my0 + 4), to: min(h - 1, my1 - 4), by: 2) {
            for x in stride(from: max(1, mx0 + 4), to: min(w - 1, mx1 - 4), by: 2) {
                let i = y * w + x
                let v = Y[i - w - 1] - 2 * Y[i - w] + Y[i - w + 1] - 2 * Y[i - 1] + 4 * Y[i] - 2 * Y[i + 1] + Y[i + w - 1] - 2 * Y[i + w] + Y[i + w + 1]
                acc2 += Double(abs(v)); cnt += 1
            }
        }
        st.noise = cnt > 0 ? (Double.pi / 2).squareRoot() / 6 * acc2 / Double(cnt) * 255 : 0

        // Couleurs qui bavent : décalage horizontal qui aligne le mieux les contours de couleur sur ceux de la luminosité.
        var best = (score: -Double.infinity, s: 0), base = 0.0
        for s in 0...6 {
            var sc = 0.0
            for y in stride(from: my0 + (my1 - my0) / 6, to: my1 - (my1 - my0) / 6, by: 3) {
                for x in stride(from: mx0 + 4, to: mx1 - 10, by: 2) {
                    let i = y * w + x
                    sc += Double(abs(Y[i + 1] - Y[i - 1]) * abs(C[i + s + 1] - C[i + s - 1]))
                }
            }
            if s == 0 { base = sc }
            if sc > best.score { best = (sc, s) }
        }
        if best.s > 0 && best.score > base * 1.06 { st.chroma = Double(best.s) * 720 / Double(w) }

        // Bande du bas : lignes qui changent brutalement d'une ligne à l'autre (parasites de tête vidéo).
        func rowDiff(_ y: Int) -> Double {
            var d = 0.0
            for x in stride(from: mx0, to: mx1, by: 2) { d += Double(abs(Y[y * w + x] - Y[(y - 1) * w + x])) }
            return d / Double(max(1, (mx1 - mx0) / 2))
        }
        let ch = by1 - by0
        let ref = (by0 + ch / 3..<(by0 + 2 * ch / 3)).map(rowDiff).sorted()[ch / 6]
        var bad = 0
        for y in stride(from: by1, through: by1 - ch / 12, by: -1) where y > 0 {
            if rowDiff(y) > max(0.04, 3 * ref) { bad = by1 - y + 1 } else if bad > 0 && by1 - y > bad + 3 { break }
        }
        st.band = Double(bad) / Double(h)
        return st
    }

    // MARK: - Son

    static func analyzeAudio(url: URL, seg: Segment, sync: AudioSync) async -> (AudioFix, [String]) {
        // Jusqu'à 60 s au milieu de la séquence.
        let len = min(60, seg.duration)
        let t0 = seg.start + (seg.duration - len) / 2
        let a0 = sync.audioTime(at: t0), a1 = sync.audioTime(at: t0 + len)
        let rate = 16000.0
        guard let x = await readAudio(url: url, from: a0, to: a1, rate: rate), x.count > Int(rate) * 2 else {
            return (.none, [L("Son : aucun son lisible.")])
        }
        var fix = AudioFix.none
        var notes: [String] = []
        // Niveaux par tranches de 20 ms.
        let hop = Int(rate * 0.02)
        var frames: [(rms: Double, hf: Double, start: Int)] = []
        var i = 0
        while i + hop <= x.count {
            var s = 0.0, d = 0.0
            for k in i..<(i + hop) { s += x[k] * x[k]; if k > i { let dd = x[k] - x[k - 1]; d += dd * dd } }
            frames.append(((s / Double(hop)).squareRoot(), (d / Double(hop)).squareRoot(), i))
            i += hop
        }
        let db = { (v: Double) in 20 * log10(max(v, 1e-6)) }
        let sortedRMS = frames.map(\.rms).sorted()
        let floorDB = db(sortedRMS[sortedRMS.count / 10]), loudDB = db(sortedRMS[sortedRMS.count * 95 / 100])
        let quiet = frames.filter { $0.rms <= sortedRMS[sortedRMS.count / 5] }
        // Souffle : fond sonore aigu et audible dans les passages calmes.
        let hfRatio = quiet.map { $0.hf / max($0.rms, 1e-6) }.sorted()[quiet.count / 2]
        if floorDB > -58 && hfRatio > 0.45 {
            fix.hiss = min(0.8, max(0.25, (floorDB + 60) / 25))
            notes.append(fix.hiss > 0.5 ? L("souffle marqué") : L("léger souffle"))
        }
        // Ronflement : 50 et 100 Hz nettement au-dessus des fréquences voisines, dans les passages calmes.
        var humScore = 0.0, cntQ = 0
        for f in quiet.prefix(200) {
            let seg = Array(x[f.start..<min(x.count, f.start + hop * 5)])
            guard seg.count == hop * 5 else { continue }
            let h = goertzel(seg, 50, rate) + goertzel(seg, 100, rate)
            let o = goertzel(seg, 37, rate) + goertzel(seg, 73, rate) + goertzel(seg, 130, rate) * 0.67
            humScore += h / max(o, 1e-12); cntQ += 1
        }
        if cntQ > 10 && humScore / Double(cntQ) > 6 { fix.hum = true; notes.append(L("ronflement électrique")) }
        // Craquements : sauts isolés très supérieurs aux variations habituelles.
        var diffs = [Double](); diffs.reserveCapacity(x.count / 4)
        for k in stride(from: 1, to: x.count, by: 4) { diffs.append(abs(x[k] - x[k - 1])) }
        let typical = diffs.sorted()[diffs.count / 2]
        var clicks = 0, k = 2
        while k < x.count - 2 {
            let d = abs(x[k] - x[k - 1])
            if d > max(0.08, 25 * typical) && abs(x[k + 1] - x[k - 2]) < d * 0.5 { clicks += 1; k += Int(rate * 0.01) } else { k += 1 }
        }
        let perMin = Double(clicks) / (Double(x.count) / rate / 60)
        if perMin > 15 { fix.declick = true; notes.append(L("craquements")) }
        // Volume : trop faible ou très irrégulier.
        if loudDB < -22 || loudDB - db(sortedRMS[sortedRMS.count / 2]) > 22 {
            fix.normalize = true; notes.append(loudDB < -22 ? L("son faible") : L("volume irrégulier"))
        }
        return (fix, notes.isEmpty ? [] : [LF("Son : %@.", notes.joined(separator: ", "))])
    }

    static func goertzel(_ s: [Double], _ f: Double, _ rate: Double) -> Double {
        let w = 2 * Double.pi * f / rate, c = 2 * cos(w)
        var s1 = 0.0, s2 = 0.0
        for v in s { let s0 = v + c * s1 - s2; s2 = s1; s1 = s0 }
        return s1 * s1 + s2 * s2 - c * s1 * s2
    }

    static func readAudio(url: URL, from a0: Double, to a1: Double, rate: Double) async -> [Double]? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, a0), preferredTimescale: 48000),
                                       end: CMTime(seconds: max(a0 + 1, a1), preferredTimescale: 48000))
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        ])
        guard reader.canAdd(out) else { return nil }
        reader.add(out)
        guard reader.startReading() else { return nil }
        var x: [Double] = []
        while let sb = out.copyNextSampleBuffer() {
            guard let bb = CMSampleBufferGetDataBuffer(sb) else { continue }
            let n = CMBlockBufferGetDataLength(bb)
            var chunk = [Int16](repeating: 0, count: n / 2)
            chunk.withUnsafeMutableBytes { p in _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: n, destination: p.baseAddress!) }
            x += chunk.map { Double($0) / 32768 }
        }
        return x
    }
}
