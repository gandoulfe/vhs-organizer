import AVFoundation
import SwiftUI

/// Lecture de la forme du son (enveloppe par tranches de 10 ms) sur une courte fenêtre.
enum Waveform {
    static let bin = 0.01

    /// Enveloppe entre a0 et a1 (secondes de la piste son). Les instants avant 0 valent 0.
    /// Fichier déjà ouvert (son sommaire est long à relire sur une cassette de 2 heures).
    private actor Sources {
        var cache: [URL: (AVURLAsset, AVAssetTrack)] = [:]
        func get(_ url: URL) async -> (AVURLAsset, AVAssetTrack)? {
            if let c = cache[url] { return c }
            let asset = AVURLAsset(url: url)
            guard let t = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
            cache = [url: (asset, t)]
            return (asset, t)
        }
    }
    private static let sources = Sources()

    static func envelope(url: URL, from a0: Double, to a1: Double) async -> [Float] {
        guard let (asset, track) = await sources.get(url),
              let reader = try? AVAssetReader(asset: asset) else { return [] }
        let start = max(0, a0)
        guard a1 > start else { return [] }
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 48000),
                                       end: CMTime(seconds: a1, preferredTimescale: 48000))
        let rate = 8000.0
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        ])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { return [] }
        reader.add(out)
        guard reader.startReading() else { return [] }
        var samples: [Int16] = []
        while let sb = out.copyNextSampleBuffer() {
            guard let bb = CMSampleBufferGetDataBuffer(sb) else { continue }
            let n = CMBlockBufferGetDataLength(bb)
            var chunk = [Int16](repeating: 0, count: n / 2)
            chunk.withUnsafeMutableBytes { p in _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: n, destination: p.baseAddress!) }
            samples += chunk
        }
        let per = Int(rate * bin)
        var env = [Float](repeating: 0, count: Int(((start - a0) / bin).rounded()))
        var i = 0
        while i + per <= samples.count {
            var s: Float = 0
            for k in i..<(i + per) { let x = Float(samples[k]); s += x * x }
            env.append((s / Float(per)).squareRoot())
            i += per
        }
        return env
    }
}

/// Bande de son autour de l'image affichée. Le trait central est l'image en cours ;
/// faire glisser la vague décale le son à cet endroit (comme les boutons ‹ ›).
struct WaveformStrip: View {
    @ObservedObject var tape: Tape
    @ObservedObject var pm: PlayerModel
    /// Demi-largeur affichée, en secondes.
    let span = 3.0
    @State private var env: [Float] = []
    @State private var envStart = 0.0   // instant (piste son) du premier élément
    @State private var drag = 0.0       // décalage en cours de glissement (s)
    @State private var loading = false
    /// Demi-largeur chargée (secondes de son) : plus large que l'affichage, pour recharger rarement.
    private let margin = 10.0

    /// Instant de la piste son qui correspond à l'image affichée.
    private var audioNow: Double { tape.audioSync.audioTime(at: pm.time) }
    /// Faut-il recharger ? (zone affichée sortie de la zone chargée)
    private var needsLoad: Bool {
        let end = envStart + Double(env.count) * Waveform.bin
        return env.isEmpty || audioNow - span * 1.2 < max(0, envStart) || audioNow + span * 1.2 > end
    }

    var body: some View {
        let sync = tape.audioSync
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Canvas { ctx, size in
                    let peak = max(env.max() ?? 1, 300)
                    var path = Path()
                    for (i, v) in env.enumerated() {
                        let a = envStart + Double(i) * Waveform.bin
                        let tv = sync.videoTime(forAudio: a) + drag
                        let x = size.width / 2 + (tv - pm.time) / span * size.width / 2
                        guard x >= 0, x <= size.width else { continue }
                        let y = CGFloat((Double(v) / Double(peak)).squareRoot()) * (size.height / 2 - 2)
                        path.addRect(CGRect(x: x, y: size.height / 2 - y, width: max(1, size.width / CGFloat(2 * span / Waveform.bin)), height: max(1, 2 * y)))
                    }
                    ctx.fill(path, with: .color(drag != 0 ? Color.yellow.opacity(0.9) : Theme.mint.opacity(loading ? 0.35 : 0.85)))
                    // Graduations : une par seconde.
                    for s in stride(from: (pm.time - span).rounded(.up), through: pm.time + span, by: 1) {
                        let x = size.width / 2 + (s - pm.time) / span * size.width / 2
                        ctx.fill(Path(CGRect(x: x, y: size.height - 5, width: 1, height: 5)), with: .color(.white.opacity(0.3)))
                    }
                }
                Rectangle().fill(Theme.coral).frame(width: 2).shadow(color: Theme.coral, radius: 4)
                if loading && env.isEmpty {
                    LoadingWave()
                } else if env.isEmpty {
                    Text("Pas de son lisible à cet endroit").font(.caption).foregroundStyle(.secondary)
                } else if loading {
                    ShimmerSweep()
                    Text("Lecture du son…").font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Theme.coral.opacity(0.6), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(4)
                }
                VStack {
                    HStack {
                        Text(drag == 0 ? "Glissez la vague pour amener un bruit net sous le trait (image affichée)"
                                       : String(format: "Son %@%.2f s", drag > 0 ? "+" : "−", abs(drag)).replacingOccurrences(of: ".", with: ","))
                            .font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(4)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in drag = v.translation.width / (w / 2) * span }
                .onEnded { _ in
                    let d = drag
                    drag = 0
                    guard abs(d) >= 0.005 else { return }
                    var s = tape.audioSync
                    s.set(max(-60, min(60, s.offset(at: pm.time) + d)), at: pm.time)
                    tape.audioSync = s
                    Task { await pm.setAudioSync(s) }
                })
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .help("Avancez image par image jusqu'au geste (mains qui se touchent…), puis faites glisser la vague pour placer le pic du bruit sous le trait.")
            .frame(width: w, height: h)
        }
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
        .animation(.easeInOut(duration: 0.3), value: loading)
        .task(id: needsLoad ? Int(audioNow) : -1) {
            guard needsLoad else { return }
            loading = true
            let a = audioNow, url = tape.mediaURL
            let a0 = a - margin, a1 = a + margin
            let e = await Task.detached(priority: .userInitiated) { await Waveform.envelope(url: url, from: a0, to: a1) }.value
            if !Task.isCancelled { env = e; envStart = a0 }
            loading = false
        }
    }
}

/// Animation de chargement : une onde qui ondule en dégradé, avec un halo.
struct LoadingWave: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                let n = 64
                let w = size.width / CGFloat(n)
                let mid = size.height / 2
                var path = Path()
                for i in 0..<n {
                    let x = Double(i) / Double(n)
                    // Deux ondes qui se croisent + une enveloppe qui respire au centre.
                    let a = 0.55 * sin(x * 14 - t * 5) + 0.45 * sin(x * 31 + t * 3.2)
                    let env = 0.35 + 0.65 * pow(sin(.pi * x), 1.5) * (0.75 + 0.25 * sin(t * 2.4))
                    let h = max(3, CGFloat(abs(a) * env) * (mid - 4))
                    path.addRoundedRect(in: CGRect(x: CGFloat(i) * w + w * 0.2, y: mid - h, width: w * 0.6, height: 2 * h),
                                        cornerSize: CGSize(width: w * 0.3, height: w * 0.3))
                }
                let shift = CGFloat((sin(t * 0.8) + 1) / 2) * size.width * 0.3
                let grad = Gradient(colors: [Theme.coral, Color.purple, Theme.mint, Theme.coral])
                gc.addFilter(.shadow(color: Theme.coral.opacity(0.8), radius: 8))
                gc.fill(path, with: .linearGradient(grad, startPoint: CGPoint(x: -shift, y: 0),
                                                    endPoint: CGPoint(x: size.width * 1.3 - shift, y: 0)))
            }
        }
        .overlay {
            Text("Lecture du son…")
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.4), radius: 6)
        }
        .transition(.opacity)
    }
}

/// Reflet lumineux qui balaye la bande pendant un rechargement.
struct ShimmerSweep: View {
    @State private var x: CGFloat = -0.4
    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, Theme.coral.opacity(0.35), .white.opacity(0.45), Theme.mint.opacity(0.35), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.35)
                .offset(x: x * g.size.width)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { x = 1.05 } }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
