import AVFoundation
import CoreImage
import SwiftUI

// MARK: - Réglages

/// Retouche de l'image d'une cassette. Les mêmes réglages servent à l'aperçu en direct (Core Image)
/// et à l'export (filtres FFmpeg équivalents).
struct ImageFix: Codable, Hashable {
    var denoise = 0.0      // 0…1  grain, neige
    var sharpen = 0.0      // 0…1  netteté
    var brightness = 0.0   // −0,3…0,3
    var contrast = 1.0     // 0,7…1,5
    var saturation = 1.0   // 0…2
    var warmth = 0.0       // −1 (froid) … 1 (chaud)
    var tint = 0.0         // −1 (vert) … 1 (magenta)
    var chromaShift = 0.0  // 0…6 pixels : couleurs qui « bavent » à droite
    var cropBottom = 0.0   // 0…0,08 : bande de parasites en bas

    static let none = ImageFix()
    var isIdentity: Bool { self == .none }

    static let presets: [(String, ImageFix)] = [
        ("Aucune", .none),
        ("VHS standard", ImageFix(denoise: 0.4, sharpen: 0.3, contrast: 1.08, saturation: 1.15, chromaShift: 2, cropBottom: 0.025)),
        ("Image sombre", ImageFix(denoise: 0.5, sharpen: 0.2, brightness: 0.08, contrast: 1.12, saturation: 1.1, chromaShift: 2, cropBottom: 0.025)),
        ("Couleurs délavées", ImageFix(denoise: 0.35, sharpen: 0.3, contrast: 1.12, saturation: 1.4, warmth: 0.1, chromaShift: 2, cropBottom: 0.025)),
    ]

    /// Filtres FFmpeg pour l'export (nil si aucune retouche).
    var ffmpegFilter: String? {
        guard !isIdentity else { return nil }
        var f: [String] = []
        if chromaShift >= 0.5 { let p = Int(chromaShift.rounded()); f.append("chromashift=cbh=-\(p):crh=-\(p)") }
        if denoise > 0.01 {
            f.append(String(format: "hqdn3d=%.2f:%.2f:%.2f:%.2f", 5 * denoise, 4 * denoise, 7 * denoise, 5 * denoise))
        }
        if abs(brightness) > 0.001 || abs(contrast - 1) > 0.001 || abs(saturation - 1) > 0.001 {
            f.append(String(format: "eq=gamma=%.3f:contrast=%.3f:saturation=%.3f", gamma, contrast, saturation))
        }
        if abs(warmth) > 0.001 || abs(tint) > 0.001 {
            let g = gains
            f.append(String(format: "colorchannelmixer=rr=%.4f:gg=%.4f:bb=%.4f", g.r, g.g, g.b))
        }
        if sharpen > 0.01 { f.append(String(format: "unsharp=5:5:%.2f:5:5:0", 1.2 * sharpen)) }
        if cropBottom > 0.001 {
            let c = cropBottom
            f.append(String(format: "crop=w=iw*%.4f:h=ih*%.4f:x=iw*%.4f:y=0", 1 - c, 1 - c, c / 2))
            f.append(String(format: "scale=w=trunc(iw/%.4f/2)*2:h=trunc(ih/%.4f/2)*2", 1 - c, 1 - c))
        }
        f.append("format=yuv420p")
        return f.joined(separator: ",")
    }

    /// Luminosité appliquée en courbe (gamma) : éclaircit les tons moyens sans griser les noirs.
    var gamma: Double { max(0.4, 1 + 4 * brightness) }

    /// Gains rouge / vert / bleu de la balance des blancs.
    var gains: (r: Double, g: Double, b: Double) { (1 + 0.12 * warmth, 1 - 0.08 * tint, 1 - 0.12 * warmth) }

    /// Aperçu en direct.
    func apply(to src: CIImage) -> CIImage {
        let e = src.extent
        var img = src.clampedToExtent()
        if chromaShift >= 0.5 {
            // Luminance de l'image, couleur prise un peu plus à droite (là où elle a « bavé »).
            let shifted = img.transformed(by: CGAffineTransform(translationX: -chromaShift * e.width / 720, y: 0))
            img = img.applyingFilter("CILuminosityBlendMode", parameters: [kCIInputBackgroundImageKey: shifted])
        }
        if denoise > 0.01 {
            img = img.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.07 * denoise, "inputSharpness": 0.3])
        }
        if abs(brightness) > 0.001 {
            img = img.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1 / gamma])
        }
        if abs(contrast - 1) > 0.001 || abs(saturation - 1) > 0.001 {
            img = img.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: contrast,
                                                                     kCIInputSaturationKey: saturation])
        }
        if abs(warmth) > 0.001 || abs(tint) > 0.001 {
            let g = gains
            img = img.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: g.r, y: 0, z: 0, w: 0),
                                                                   "inputGVector": CIVector(x: 0, y: g.g, z: 0, w: 0),
                                                                   "inputBVector": CIVector(x: 0, y: 0, z: g.b, w: 0)])
        }
        if sharpen > 0.01 {
            img = img.applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": 1.2 * sharpen, "inputRadius": 1.5])
        }
        if cropBottom > 0.001 {
            // Enlève la bande du bas puis agrandit légèrement pour garder le cadre (origine en bas à gauche).
            let c = CGFloat(cropBottom)
            let s: CGFloat = 1 / (1 - c)
            let w = e.width, h = e.height
            let cy: CGFloat = h * c + h * (1 - c) / 2   // centre de la partie gardée
            let toOrigin = CGAffineTransform(translationX: -w / 2, y: -cy)
            let back = CGAffineTransform(translationX: w / 2, y: h / 2)
            img = img.transformed(by: toOrigin.concatenating(CGAffineTransform(scaleX: s, y: s)).concatenating(back))
        }
        return img.cropped(to: e)
    }
}

/// Correction du son (export et écoute rapide), en filtres FFmpeg.
struct AudioFix: Codable, Hashable {
    var hiss = 0.0        // 0…1 souffle
    var hum = false       // ronflement 50 Hz
    var declick = false   // craquements
    var normalize = false // volume égalisé

    static let none = AudioFix()
    var isIdentity: Bool { self == .none }

    var ffmpegFilters: [String] {
        var f: [String] = []
        if hum { f += ["highpass=f=40", "bandreject=f=50:width_type=h:width=6", "bandreject=f=100:width_type=h:width=6"] }
        if declick { f.append("adeclick") }
        if hiss > 0.01 {
            f.append(String(format: "afftdn=nr=%.1f:nf=-35", 6 + 18 * hiss))
            if hiss > 0.6 { f.append("lowpass=f=9000") }
        }
        if normalize { f.append("dynaudnorm=f=200:g=15:m=8") }
        return f
    }
}

// MARK: - Aperçu en direct

/// Réglages lus à chaque image par le lecteur (fil de rendu) : verrou, pas d'acteur.
final class FilterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _fix = ImageFix.none
    private var _split: Double?
    var fix: ImageFix {
        get { lock.lock(); defer { lock.unlock() }; return _fix }
        set { lock.lock(); _fix = newValue; lock.unlock() }
    }
    /// Rideau avant/après : part gauche montrée d'origine (nil = pas de comparaison).
    var split: Double? {
        get { lock.lock(); defer { lock.unlock() }; return _split }
        set { lock.lock(); _split = newValue; lock.unlock() }
    }
    var active: Bool { !fix.isIdentity || split != nil }

    func render(_ src: CIImage) -> CIImage {
        let fix = self.fix
        let out = fix.isIdentity ? src : fix.apply(to: src)
        guard let s = split else { return out }
        let e = src.extent
        let left = CGRect(x: e.minX, y: e.minY, width: e.width * s, height: e.height)
        return src.cropped(to: left).composited(over: out).cropped(to: e)
    }
}

/// Rideau avant/après posé sur la vidéo.
struct CompareCurtain: View {
    @ObservedObject var pm: PlayerModel

    var body: some View {
        if let split = pm.compareSplit {
            GeometryReader { g in
                let r = AVMakeRect(aspectRatio: pm.videoSize, insideRect: CGRect(origin: .zero, size: g.size))
                let x = r.minX + r.width * split
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.white).frame(width: 2, height: r.height)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .position(x: x, y: r.midY)
                    Circle().fill(Theme.accent).frame(width: 30, height: 30)
                        .overlay(Image(systemName: "arrow.left.and.right").font(.caption.bold()).foregroundStyle(.white))
                        .shadow(radius: 4)
                        .position(x: x, y: r.midY)
                    label("Avant").position(x: max(r.minX + 36, x - 44), y: r.minY + 18)
                    label("Après").position(x: min(r.maxX - 36, x + 44), y: r.minY + 18)
                    // Zone de saisie limitée à la poignée : le reste du lecteur garde ses commandes.
                    Rectangle().fill(Color.white.opacity(0.001)).frame(width: 36, height: r.height)
                        .position(x: x, y: r.midY)
                        .gesture(DragGesture().onChanged { v in
                            pm.setCompare(min(1, max(0, (v.location.x - r.minX) / r.width)))
                        })
                        .onHover { h in if h { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                }
            }
            .allowsHitTesting(true)
        }
    }

    private func label(_ s: String) -> some View {
        Text(L(s)).font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(0.55), in: Capsule())
    }
}

// MARK: - Panneau Retouche

struct RetouchePanel: View {
    @ObservedObject var tape: Tape
    @ObservedObject var pm: PlayerModel
    let segID: UUID
    @State private var image = ImageFix.none
    @State private var audio = AudioFix.none
    @State private var loaded = false
    @State private var listening = false
    @State private var listenError: String?
    @State private var appliedAll = false
    @State private var autoBusy: String?
    @State private var autoReport: [String] = []

    private var seg: Segment? { tape.analysis?.segments.first { $0.id == segID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "wand.and.rays").font(.title2).foregroundStyle(Theme.accent)
                    Text("Retouche").font(.title2.bold())
                    Spacer()
                    Toggle("Avant / après", isOn: Binding(get: { pm.compareSplit != nil },
                                                         set: { pm.setCompare($0 ? 0.5 : nil) }))
                        .toggleStyle(.switch).controlSize(.small)
                }
                if let seg {
                    Label(Disp.title(seg.title), systemImage: "film").font(.headline).lineLimit(1)
                    Text("Réglage de cette séquence, visible tout de suite dans le lecteur et appliqué à l'export.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { applyToAll() } label: {
                    Label(L(appliedAll ? "Appliqué à toutes les séquences ✓" : "Appliquer à toutes les séquences"),
                          systemImage: "square.stack.3d.down.forward")
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .help("Copie ce réglage (image et son) sur toutes les séquences de la cassette. Annulable avec ⌘Z.")

                // Analyse automatique
                HStack(spacing: 8) {
                    Button { Task { await autoThis() } } label: {
                        Label("Auto", systemImage: "sparkles").frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Theme.mint.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .help("Analyse cette séquence et propose des réglages adaptés")
                    Button { Task { await autoAll() } } label: {
                        Label("Auto pour toutes", systemImage: "sparkles.rectangle.stack").frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Theme.mint.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .help("Analyse chaque séquence et lui donne sa propre correction. Annulable avec ⌘Z.")
                }
                .buttonStyle(.plain).foregroundStyle(.white)
                .disabled(autoBusy != nil)
                if let autoBusy {
                    HStack { ProgressView().controlSize(.small); Text(autoBusy).font(.caption) }
                }
                if !autoReport.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(autoReport, id: \.self) { Text($0).font(.caption) }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                // Préréglages
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(ImageFix.presets, id: \.0) { name, fix in
                        Button { set(fix) } label: {
                            Text(L(name)).font(.callout.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(image == fix ? AnyShapeStyle(Theme.coral.opacity(0.7)) : AnyShapeStyle(.white.opacity(0.08)),
                                            in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }

                section("Image") {
                    slider("Bruit, grain", \.denoise, 0...1)
                    slider("Netteté", \.sharpen, 0...1)
                    slider("Luminosité", \.brightness, -0.3...0.3)
                    slider("Contraste", \.contrast, 0.7...1.5)
                    slider("Couleurs (saturation)", \.saturation, 0...2)
                    slider("Froid ↔ chaud", \.warmth, -1...1)
                    slider("Vert ↔ magenta", \.tint, -1...1)
                    slider("Recalage des couleurs", \.chromaShift, 0...6, format: "%.0f px")
                    slider("Masquer la bande du bas", \.cropBottom, 0...0.08, format: "%.1f %%", scale: 100)
                }

                section("Son (à l'export)") {
                    HStack {
                        Text("Souffle").frame(width: 150, alignment: .leading)
                        Slider(value: $audio.hiss, in: 0...1)
                    }
                    Toggle("Ronflement électrique (50 Hz)", isOn: $audio.hum)
                    Toggle("Craquements", isOn: $audio.declick)
                    Toggle("Volume égalisé", isOn: $audio.normalize)
                    HStack {
                        Button { Task { await listen() } } label: {
                            Label(L(listening ? "Préparation…" : "Écouter 10 s corrigées"), systemImage: "ear")
                        }
                        .disabled(listening || audio.isIdentity)
                        Button { pm.stopListening() } label: { Image(systemName: "stop.fill") }
                            .help("Arrêter l'écoute")
                    }
                    if let listenError { Text(listenError).font(.caption).foregroundStyle(.red) }
                    Text("À partir de la tête de lecture. Comparez avec la lecture normale (espace).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Remettre cette séquence à zéro") { set(.none); audio = .none }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
            }
            .padding(18)
        }
        .frame(width: 380, height: 680)
        .onAppear {
            image = seg?.imageFix ?? .none
            audio = seg?.audioFix ?? .none
            loaded = true
            // L'aperçu montre la séquence réglée.
            if let seg, !(pm.time >= seg.start && pm.time < seg.end) { pm.seek(min(seg.end - 0.1, seg.start + 1)) }
            pm.setImageFix(image)
        }
        // Enregistré dans la séquence peu après le dernier changement (une seule action à annuler).
        .task(id: "\(image.hashValue)|\(audio.hashValue)") {
            guard loaded else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, let seg, seg.imageFix ?? .none != image || seg.audioFix ?? .none != audio else { return }
            tape.setFix(image, audio, for: segID)
        }
        .onDisappear {
            if let seg, seg.imageFix ?? .none != image || seg.audioFix ?? .none != audio { tape.setFix(image, audio, for: segID) }
        }
    }

    private func autoThis() async {
        guard let seg else { return }
        autoBusy = L("Analyse de la séquence…")
        let r = await AutoFix.analyze(url: tape.mediaURL, seg: seg, sync: tape.audioSync)
        autoBusy = nil
        set(r.image)
        audio = r.audio
        autoReport = r.findings
    }

    private func autoAll() async {
        let segs = (tape.analysis?.segments ?? []).filter { !$0.isRejected }
        var m: [UUID: (ImageFix, AudioFix)] = [:]
        var touched = 0
        for (i, s) in segs.enumerated() {
            autoBusy = LF("Analyse de la séquence %d sur %d…", i + 1, segs.count)
            let r = await AutoFix.analyze(url: tape.mediaURL, seg: s, sync: tape.audioSync)
            m[s.id] = (r.image, r.audio)
            if !r.image.isIdentity || !r.audio.isIdentity { touched += 1 }
            if s.id == segID { image = r.image; audio = r.audio; pm.setImageFix(r.image); autoReport = r.findings }
        }
        autoBusy = nil
        tape.setFixes(m)
        autoReport.insert(LF("%d séquence(s) corrigée(s) sur %d, chacune selon ses défauts.", touched, segs.count), at: 0)
    }

    private func applyToAll() {
        tape.setFix(image, audio, for: nil)
        appliedAll = true
    }

    private func set(_ f: ImageFix) {
        image = f
        appliedAll = false
        pm.setImageFix(f)
    }

    private func slider(_ title: String, _ kp: WritableKeyPath<ImageFix, Double>, _ range: ClosedRange<Double>,
                        format: String = "%.2f", scale: Double = 1) -> some View {
        HStack {
            Text(L(title)).frame(width: 150, alignment: .leading)
            Slider(value: Binding(get: { image[keyPath: kp] }, set: { var f = image; f[keyPath: kp] = $0; set(f) }), in: range)
            Text(String(format: format, locale: appLocale, image[keyPath: kp] * scale)).monospacedDigit().font(.caption)
                .foregroundStyle(.secondary).frame(width: 50, alignment: .trailing)
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(title)).font(.headline)
            c()
        }
        .padding(12)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private func listen() async {
        listening = true
        listenError = nil
        defer { listening = false }
        do {
            try await pm.listenCorrected(source: tape.mediaURL, sync: tape.audioSync, fix: audio)
        } catch {
            listenError = error.localizedDescription
        }
    }
}
