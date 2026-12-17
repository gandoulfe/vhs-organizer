import AVFoundation
import AVKit
import SwiftUI

/// Lecteur AppKit (AVPlayerView). Le VideoPlayer de SwiftUI plante dans une app construite sans Xcode.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .floating
        v.showsFullScreenToggleButton = true
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {
        if v.player !== player { v.player = player }
    }
}

@MainActor
final class PlayerModel: ObservableObject {
    let player: AVPlayer
    @Published var time: Double = 0
    /// Arrêt automatique en fin de séquence lors d'une prévisualisation.
    var stopAt: Double?
    private var token: Any?
    private let url: URL
    private var pendingSync = AudioSync()
    /// Retouche de l'image appliquée en direct, et rideau avant/après.
    let filters = FilterBox()
    @Published var compareSplit: Double?
    @Published var videoSize = CGSize(width: 4, height: 3)
    private var audioPreview: AVAudioPlayer?
    private var refreshTask: Task<Void, Never>?

    init(url: URL) {
        self.url = url
        player = AVPlayer(url: url)
        token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.time = t.seconds
                self.isPlaying = self.player.rate != 0
                if let s = self.stopAt, t.seconds >= s { self.pause(); self.stopAt = nil }
            }
        }
    }

    /// Applique le calage du son dans le lecteur : la vidéo reste telle quelle,
    /// la piste son est replacée (et ralentie ou accélérée si elle glisse).
    func setAudioSync(_ sync: AudioSync) async {
        pendingSync = sync
        let keep = player.currentTime(), wasPlaying = player.rate != 0
        let item: AVPlayerItem
        if sync.isIdentity {
            item = AVPlayerItem(url: url)
        } else {
            let asset = AVURLAsset(url: url)
            guard let v = try? await asset.loadTracks(withMediaType: .video).first,
                  let dur = try? await asset.load(.duration) else { return }
            let comp = AVMutableComposition()
            let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            try? cv?.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: v, at: .zero)
            if let a = try? await asset.loadTracks(withMediaType: .audio).first,
               let aRange = try? await a.load(.timeRange),
               let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                // Morceau par morceau (entre deux repères le décalage varie en ligne droite) :
                // instant vidéo t  ↔  instant son sync.audioTime(at: t).
                let d = dur.seconds, ad = aRange.end.seconds
                let bounds = ([0] + sync.knots.filter { $0 > 0 && $0 < d } + [d])
                let ts = { (x: Double) in CMTime(seconds: x, preferredTimescale: 48000) }
                for (u0, u1) in zip(bounds, bounds.dropFirst()) where u1 > u0 {
                    var t0 = u0, t1 = u1
                    let s0 = sync.audioTime(at: u0), s1 = sync.audioTime(at: u1)
                    let slope = (s1 - s0) / (u1 - u0)
                    guard slope > 0 else { continue }
                    if s0 < 0 { t0 = u0 + (0 - s0) / slope }          // pas encore de son
                    if s1 > ad { t1 = u0 + (ad - s0) / slope }         // plus de son
                    guard t1 > t0 + 0.05 else { continue }
                    let a0 = sync.audioTime(at: t0), a1 = sync.audioTime(at: t1)
                    let at = CMTimeRange(start: ts(a0), end: ts(a1))
                    try? ca.insertTimeRange(at, of: a, at: ts(t0))
                    if abs((a1 - a0) - (t1 - t0)) > 0.0005 {
                        ca.scaleTimeRange(CMTimeRange(start: ts(t0), duration: at.duration), toDuration: ts(t1 - t0))
                    }
                }
            }
            item = AVPlayerItem(asset: comp)
            item.audioTimePitchAlgorithm = .spectral
        }
        guard pendingSync == sync else { return } // un autre réglage est arrivé entre-temps
        await attachFilters(to: item)
        player.replaceCurrentItem(with: item)
        await player.seek(to: keep, toleranceBefore: .zero, toleranceAfter: .zero)
        if wasPlaying { player.play() }
    }

    // MARK: - Retouche en direct

    /// Pose (ou retire) le traitement d'image du lecteur.
    func attachFilters(to item: AVPlayerItem) async {
        guard filters.active else { item.videoComposition = nil; return }
        let box = filters
        // Pixels rectangulaires (ex. 720×480 affiché en 4:3) : le traitement d'image les rendrait carrés,
        // d'où une image étirée. On remet le bon rapport après les filtres.
        let par = await Self.pixelAspect(of: item.asset)
        guard let vc = try? await AVVideoComposition.videoComposition(with: item.asset, applyingCIFiltersWithHandler: { req in
            let out = box.render(req.sourceImage)
            req.finish(with: abs(par - 1) < 0.001 ? out : out.transformed(by: CGAffineTransform(scaleX: par, y: 1)), context: nil)
        }), let m = vc.mutableCopy() as? AVMutableVideoComposition else { item.videoComposition = nil; return }
        // Taille d'affichage = taille codée (pixels réels) × rapport des pixels.
        if let t = try? await item.asset.loadTracks(withMediaType: .video).first,
           let fd = try? await t.load(.formatDescriptions).first {
            let dim = CMVideoFormatDescriptionGetDimensions(fd)
            m.renderSize = CGSize(width: (CGFloat(dim.width) * par).rounded(), height: CGFloat(dim.height))
        }
        item.videoComposition = m
    }

    /// Rapport largeur/hauteur d'un pixel (1 pour des pixels carrés).
    static func pixelAspect(of asset: AVAsset) async -> CGFloat {
        guard let t = try? await asset.loadTracks(withMediaType: .video).first,
              let fd = try? await t.load(.formatDescriptions).first,
              let d = CMFormatDescriptionGetExtension(fd, extensionKey: kCMFormatDescriptionExtension_PixelAspectRatio) as? [String: Any],
              let h = (d[kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing as String] as? NSNumber)?.doubleValue,
              let v = (d[kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing as String] as? NSNumber)?.doubleValue,
              h > 0, v > 0 else { return 1 }
        return CGFloat(h / v)
    }

    func setImageFix(_ f: ImageFix) {
        let wasActive = filters.active
        filters.fix = f
        refresh(rebuild: wasActive != filters.active)
    }

    func setCompare(_ s: Double?) {
        let wasActive = filters.active
        filters.split = s
        compareSplit = s
        refresh(rebuild: wasActive != filters.active)
    }

    /// Redessine l'image affichée (utile à l'arrêt) ; reconstruit le traitement s'il s'allume ou s'éteint.
    private func refresh(rebuild: Bool) {
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(nanoseconds: 30_000_000)
            guard !Task.isCancelled, let item = player.currentItem else { return }
            if rebuild || item.videoComposition == nil {
                await attachFilters(to: item)
            } else if let vc = item.videoComposition?.mutableCopy() as? AVVideoComposition {
                item.videoComposition = vc
            }
            if player.rate == 0 {
                await player.seek(to: player.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
    }

    func loadVideoSize() async {
        guard let asset = player.currentItem?.asset,
              let t = try? await asset.loadTracks(withMediaType: .video).first,
              let s = try? await t.load(.naturalSize), s.width > 0 else { return }
        videoSize = s.height > 0 && abs(s.width / s.height - 1.25) < 0.1 ? CGSize(width: 4, height: 3) : s
    }

    /// Écoute 10 s du son corrigé, en même temps que l'image (son du lecteur coupé).
    func listenCorrected(source: URL, sync: AudioSync, fix: AudioFix) async throws {
        guard let ff = Exporter.ffmpegURL else { throw Exporter.ExportError.failed(L("FFmpeg est nécessaire pour l'écoute.")) }
        stopListening()
        let t = time
        let a0 = sync.audioTime(at: t), a1 = sync.audioTime(at: t + 10)
        let k = (a1 - a0) / 10
        var f: [String] = []
        if abs(k - 1) > 1e-6 { f.append(String(format: "atempo=%.6f", k)) }
        f += fix.ffmpegFilters
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("vhs_ecoute.m4a")
        var args = ["-v", "error", "-nostdin", "-y", "-ss", String(format: "%.3f", max(0, a0)), "-i", source.path,
                    "-t", String(format: "%.3f", 10 * k + 0.5), "-vn", "-ac", "2"]
        if !f.isEmpty { args += ["-af", f.joined(separator: ",")] }
        args += ["-c:a", "aac", "-b:a", "192k", out.path]
        try await WorkingCopy.run(ff, args)
        let p = try AVAudioPlayer(contentsOf: out)
        audioPreview = p
        seek(t)
        player.isMuted = true
        p.prepareToPlay()
        player.play(); isPlaying = true
        p.play()
        stopAt = t + 10
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_200_000_000)
            if self?.audioPreview === p { self?.stopListening() }
        }
    }

    func stopListening() {
        guard let p = audioPreview else { return }
        p.stop()
        audioPreview = nil
        player.isMuted = false
        pause()
    }

    func seek(_ s: Double) {
        time = s
        player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func preview(_ seg: Segment) {
        seek(seg.start)
        stopAt = seg.end
        player.play()
        isPlaying = true
    }

    // MARK: - Navigation précise

    @Published var fps: Double = 25
    @Published var isPlaying = false
    private var keyMonitor: Any?
    /// Touches d'édition (i, o, c, m, v) traitées par l'écran ; renvoie true si utilisée.
    var onKey: ((String) -> Bool)?

    func loadFrameRate() async {
        guard let asset = player.currentItem?.asset,
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let r = try? await track.load(.nominalFrameRate), r > 0 else { return }
        fps = Double(r)
    }

    /// Avance ou recule d'un nombre d'images (pause automatique).
    func step(_ frames: Int) {
        pause()
        let t = max(0, (time * fps).rounded() / fps + Double(frames) / fps)
        seek(t)
    }

    func jump(_ seconds: Double) {
        seek(max(0, time + seconds))
    }

    func togglePlay() {
        if player.rate != 0 { pause() } else { stopAt = nil; player.play(); isPlaying = true }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    /// Raccourcis clavier : ← → image par image, ⇧← ⇧→ une seconde, espace lecture/pause.
    /// Ignorés quand on tape du texte (titre, description).
    func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if NSApp.keyWindow?.firstResponder is NSText { return e }
            let shift = e.modifierFlags.contains(.shift)
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers?.lowercased() == "z" {
                return self.onKey?(shift ? "redo" : "undo") == true ? nil : e
            }
            switch e.keyCode {
            case 123: shift ? self.jump(-1) : self.step(-1); return nil   // ←
            case 124: shift ? self.jump(1) : self.step(1); return nil     // →
            case 49: self.togglePlay(); return nil                        // espace
            default:
                guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                      let ch = e.charactersIgnoringModifiers?.lowercased(),
                      self.onKey?(ch) == true else { return e }
                return nil
            }
        }
    }

    func removeKeys() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
    }
}

/// Barre de navigation précise sous la vidéo.
struct TransportBar: View {
    @ObservedObject var pm: PlayerModel
    var tape: Tape? = nil

    var body: some View {
        HStack(spacing: 6) {
            Group {
                Button { pm.jump(-5) } label: { Text("−5 s") }.help("Reculer de 5 secondes")
                Button { pm.jump(-1) } label: { Text("−1 s") }.help("Reculer d'1 seconde (⇧←)")
                Button { pm.step(-1) } label: { Image(systemName: "backward.frame.fill") }.help("Image précédente (←)")
                Button { pm.togglePlay() } label: { Image(systemName: pm.isPlaying ? "pause.fill" : "play.fill").frame(width: 18) }
                    .help("Lecture / pause (espace)")
                Button { pm.step(1) } label: { Image(systemName: "forward.frame.fill") }.help("Image suivante (→)")
                Button { pm.jump(1) } label: { Text("+1 s") }.help("Avancer d'1 seconde (⇧→)")
                Button { pm.jump(5) } label: { Text("+5 s") }.help("Avancer de 5 secondes")
            }
            .buttonStyle(.bordered)
            if let tape { AudioSyncControl(tape: tape, pm: pm) }
            Spacer()
            Text(Timecode.formatFrames(pm.time, fps: pm.fps))
                .font(.system(.title3, design: .monospaced).weight(.medium))
                .help("Heures:minutes:secondes:image")
            Text("← → image · ⇧← ⇧→ seconde · espace lecture · I début · O fin · C couper · M fusionner · V valider · R refuser/rétablir")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}

struct TapeDetailView: View {
    @EnvironmentObject var library: Library
    @ObservedObject var tape: Tape
    @StateObject private var pm: PlayerModel
    @State private var selection = Set<UUID>()
    @State private var showExport = false
    @State private var showRetouche = false

    init(tape: Tape) {
        self.tape = tape
        _pm = StateObject(wrappedValue: PlayerModel(url: tape.mediaURL))
    }

    private var segments: [Segment] { tape.analysis?.segments ?? [] }
    /// Séquence réglée par le panneau Retouche : la sélection, sinon celle sous la tête de lecture.
    private var retoucheTarget: UUID? { current?.id ?? segments.first { pm.time >= $0.start && pm.time < $0.end }?.id }
    /// Retouche de la séquence sous la tête de lecture (aperçu en direct).
    private var fixAtPlayhead: ImageFix { segments.first { pm.time >= $0.start && pm.time < $0.end }?.imageFix ?? .none }
    private var current: Segment? { segments.first { selection.contains($0.id) } }

    var body: some View {
        VStack(spacing: 12) {
            if !tape.reachable {
                MissingSourceView(tape: tape)
            } else if tape.analysis != nil && !tape.copyReady {
                RebuildCopyView(tape: tape)
            } else if tape.analysis == nil {
                // Avant l'analyse : la vidéo à gauche, la grande action à droite.
                HStack(spacing: 16) {
                    VStack(spacing: 8) {
                        PlayerView(player: pm.player)
                        .overlay { CompareCurtain(pm: pm) }
                            .aspectRatio(4 / 3, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
                        TransportBar(pm: pm, tape: tape).glassCard(padding: 4)
                    }
                    AnalyzePrompt(tape: tape)
                        .frame(minWidth: 300, maxWidth: 380, maxHeight: .infinity)
                        .glassCard(padding: 20)
                }
                .padding(16)
            } else {
            HSplitView {
                PlayerView(player: pm.player)
                        .overlay { CompareCurtain(pm: pm) }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                    .padding(.trailing, 8)
                    .frame(minWidth: 480, minHeight: 300)
                Group {
                    if let seg = current {
                        SegmentInspector(tape: tape, seg: seg, pm: pm)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "hand.tap").font(.system(size: 36)).foregroundStyle(Theme.accent)
                                .symbolEffect(.pulse)
                            Text("Choisissez une séquence dans la liste ou sur la frise").multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.12)))
                .padding(.leading, 8)
                .frame(minWidth: 320, idealWidth: 360, maxWidth: 460)
            }
            .frame(minHeight: 320)
            .padding([.horizontal, .top], 16)
            }

            if let a = tape.analysis {
                VStack(spacing: 6) {
                    TransportBar(pm: pm, tape: tape)
                    WaveformStrip(tape: tape, pm: pm).frame(height: 54).padding(.horizontal, 8)
                    TimelineBar(duration: a.duration, segments: a.segments, cuts: a.cuts, time: pm.time, selected: current?.id) { t in
                        pm.seek(t)
                        if let s = a.segments.first(where: { t >= $0.start && t < $0.end }) { selection = [s.id] }
                    }
                    .padding(.horizontal, 8)
                    DecisionSummary(segments: a.segments).padding(.horizontal, 8)
                }
                .glassCard(padding: 8)
                .padding(.horizontal, 16)

                List(selection: $selection) {
                    ForEach(Array(a.segments.enumerated()), id: \.element.id) { i, seg in
                        SegmentRow(index: i + 1, seg: seg, url: tape.mediaURL, toggle: {
                            var s = seg; s.accepted.toggle(); tape.update(s)
                        }, restore: { tape.setRejected(seg.id, false) })
                        .tag(seg.id)
                        .contextMenu {
                            if seg.isRejected {
                                Button("Rétablir") { tape.setRejected(seg.id, false) }
                            } else {
                                Button(L(seg.accepted ? "Retirer la validation" : "Valider")) { var s = seg; s.accepted.toggle(); tape.update(s) }
                                Button("Refuser") { tape.setRejected(seg.id, true) }
                            }
                            Divider()
                            Button("Fusionner avec la suivante") { tape.mergeWithNext(seg.id) }
                            Button("Prévisualiser") { pm.preview(seg) }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .frame(minHeight: 180)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: a.segments)
                .onChange(of: selection) { _, new in
                    if new.count == 1, let s = segments.first(where: { new.contains($0.id) }) { pm.seek(s.start) }
                }
            }
        }
        .task {
            await pm.loadFrameRate()
            await pm.loadVideoSize()
            pm.setImageFix(fixAtPlayhead)
            if !tape.audioSync.isIdentity { await pm.setAudioSync(tape.audioSync) }
        }
        .onAppear {
            pm.installKeys()
            pm.onKey = { [tape, pm] ch in
                if ch == "undo" { tape.undo(); return true }
                if ch == "redo" { tape.redo(); return true }
                guard let id = selection.first else { return false }
                switch ch {
                case "i": tape.setStart(id, pm.time)
                case "o": tape.setEnd(id, pm.time)
                case "c": tape.split(id, at: pm.time)
                case "m": tape.mergeWithNext(id)
                case "v":
                    if var sg = tape.analysis?.segments.first(where: { $0.id == id }), !sg.isRejected { sg.accepted = true; tape.update(sg) }
                case "r":
                    if let sg = tape.analysis?.segments.first(where: { $0.id == id }) { tape.setRejected(id, !sg.isRejected) }
                default: return false
                }
                return true
            }
        }
        .onDisappear { pm.removeKeys(); pm.pause() }
        .onChange(of: fixAtPlayhead) { _, f in if !showRetouche { pm.setImageFix(f) } }
        .onChange(of: showRetouche) { _, open in if !open { pm.setImageFix(fixAtPlayhead) } }
        .navigationTitle(tape.name)
        .navigationSubtitle(tape.analysis.map { Timecode.format($0.duration) + " · " + ($0.segments.count == 1 ? L("1 séquence") : LF("%d séquences", $0.segments.count)) } ?? "")
        .toolbar {
            if tape.analysis != nil {
                ToolbarItemGroup {
                    Button { showRetouche.toggle() } label: { Label("Retouche", systemImage: "wand.and.rays") }
                        .help("Améliorer l'image et le son de la séquence sélectionnée (aperçu en direct)")
                        .disabled(retoucheTarget == nil)
                        .popover(isPresented: $showRetouche, arrowEdge: .bottom) {
                            if let id = retoucheTarget { RetouchePanel(tape: tape, pm: pm, segID: id) }
                        }
                    Button { tape.undo() } label: { Label("Annuler", systemImage: "arrow.uturn.backward") }
                        .help("Annuler la dernière action (⌘Z)").disabled(!tape.canUndo)
                    Button { tape.redo() } label: { Label("Rétablir", systemImage: "arrow.uturn.forward") }
                        .help("Rétablir (⇧⌘Z)").disabled(!tape.canRedo)
                    Button { tape.resegmentAll(); selection = [] } label: { Label("Recalculer", systemImage: "arrow.triangle.2.circlepath") }
                        .help("Recalculer la segmentation automatique (annulable avec ⌘Z)")
                    Button { showExport = true } label: { Label("Exporter", systemImage: "square.and.arrow.up") }
                        .help("Exporter les séquences")
                }
            }
        }
        .sheet(isPresented: $showExport) {
            ExportSheet(tape: tape, selection: selection)
        }
    }
}

/// Vidéo d'origine inaccessible (disque ou NAS débranché) : le découpage est conservé.
struct MissingSourceView: View {
    @EnvironmentObject var library: Library
    let tape: Tape

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 48)).foregroundStyle(.orange)
            Text("Vidéo introuvable").font(.title2.bold())
            Text("Branchez le disque ou le NAS qui contient cette vidéo, puis réessayez. Votre découpage est conservé.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(tape.url.path).font(.caption.monospaced()).foregroundStyle(.tertiary).lineLimit(2).truncationMode(.middle)
            Button("Réessayer") { library.refreshUnreachable() }.buttonStyle(.borderedProminent).tint(Theme.coral)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Cassette déjà découpée dont la copie de travail a disparu : on la refait, le découpage reste intact.
struct RebuildCopyView: View {
    @EnvironmentObject var library: Library
    @ObservedObject var tape: Tape

    var body: some View {
        VStack(spacing: 18) {
            if let e = tape.copyError {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 48)).foregroundStyle(.orange)
                Text("La copie de travail n'a pas pu être refaite").font(.title2.bold())
                Text(e).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Réessayer") { library.rebuildCopy(tape) }.buttonStyle(.borderedProminent).tint(Theme.coral)
            } else {
                Text("Préparation de la vidéo").font(.title2.bold())
                ProgressRing(progress: tape.progress, subtitle: nil)
                Text(LF("Ce format (%@) n'est pas lu par macOS : l'app en fait d'abord une copie MP4 de travail. L'original n'est pas modifié.", tape.url.pathExtension.uppercased()))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text("Votre découpage est conservé.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { library.rebuildCopy(tape) }
    }
}

struct AnalyzePrompt: View {
    @EnvironmentObject var library: Library
    @ObservedObject var tape: Tape

    var body: some View {
        VStack(spacing: 18) {
            switch tape.status {
            case .analyzing:
                Text(L(tape.preparing ? "Préparation de la vidéo" : "Analyse en cours")).font(.title2.bold())
                ProgressRing(progress: tape.progress, subtitle: tape.remaining.map { LF("reste %@", $0) })
                Text(tape.preparing ? LF("Ce format (%@) n'est pas lu par macOS : l'app en fait d'abord une copie MP4 de travail. L'original n'est pas modifié.", tape.url.pathExtension.uppercased())
                                    : L("Une image par seconde : plans, noirs, et date incrustée par le caméscope."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { library.pauseQueue() } label: { Label("Pause", systemImage: "pause.fill") }
                    .buttonStyle(.bordered)
            case .failed(let m):
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 48)).foregroundStyle(.orange)
                Text("L'analyse a échoué").font(.title2.bold())
                Text(m).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Réessayer") { library.reanalyze(tape) }.buttonStyle(.borderedProminent).tint(Theme.coral)
            default:
                Text("Prête à être analysée").font(.title2.bold())
                Text("Environ 2 minutes pour une cassette de 2 heures.")
                    .foregroundStyle(.secondary)
                BigActionButton(title: "Analyser", systemImage: "wand.and.stars") { library.startQueue(only: tape) }
                    .disabled(library.queueRunning)
                    .keyboardShortcut(.defaultAction)
                    .padding(.vertical, 10)
                VStack(alignment: .leading, spacing: 8) {
                    Label("Découpe selon la date incrustée", systemImage: "calendar")
                    Label("Repère les coupures et les passages vides", systemImage: "scissors")
                    Label("Rien n'est modifié sur la vidéo d'origine", systemImage: "lock.shield")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: tape.status)
    }
}

/// Résumé des décisions : barre colorée validées / à décider / refusées.
struct DecisionSummary: View {
    let segments: [Segment]

    var body: some View {
        let real = segments.filter { !$0.isEmpty }
        let ok = real.filter { $0.accepted && !$0.isRejected }.count
        let no = real.filter(\.isRejected).count
        let todo = real.count - ok - no
        HStack(spacing: 10) {
            StatusPill(text: LF("%d validée(s)", ok), color: Theme.mint, systemImage: "checkmark")
            StatusPill(text: LF("%d à décider", todo), color: .orange, systemImage: "questionmark")
            StatusPill(text: LF("%d refusée(s)", no), color: .gray, systemImage: "xmark")
            GeometryReader { g in
                let total = max(1, CGFloat(real.count))
                HStack(spacing: 2) {
                    Capsule().fill(Theme.mint).frame(width: g.size.width * CGFloat(ok) / total)
                    Capsule().fill(Color.orange.opacity(0.7)).frame(width: g.size.width * CGFloat(todo) / total)
                    Capsule().fill(Color.gray.opacity(0.5)).frame(width: g.size.width * CGFloat(no) / total)
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: ok)
            }
            .frame(height: 6)
        }
    }
}

/// Timeline : séquences en couleur, coupures de plan en traits fins, tête de lecture en rouge.
struct TimelineBar: View {
    let duration: Double
    let segments: [Segment]
    let cuts: [Double]
    let time: Double
    let selected: UUID?
    var onSeek: (Double) -> Void

    private static let palette: [Color] = [.blue, .orange, .purple, .teal, .pink, .indigo, .brown, .mint]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let x: (Double) -> CGFloat = { CGFloat($0 / max(duration, 1)) * w }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).fill(Color.gray.opacity(0.12))
                ForEach(Array(segments.enumerated()), id: \.element.id) { i, s in
                    let color: Color = (s.isEmpty || s.isRejected) ? .gray : Self.palette[i % Self.palette.count]
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [color.opacity(s.id == selected ? 1 : (s.isRejected ? 0.25 : (s.accepted ? 0.85 : 0.55))),
                                                      color.opacity(s.id == selected ? 0.75 : (s.isRejected ? 0.15 : 0.35))],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .leading) {
                            if x(s.end) - x(s.start) > 22 {
                                Text("\(i + 1)").font(.caption2.bold()).foregroundStyle(.white).padding(.leading, 4)
                            }
                        }
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(s.id == selected ? Color.white : .clear, lineWidth: 2))
                        .shadow(color: s.id == selected ? color.opacity(0.7) : .clear, radius: 8)
                        .frame(width: max(2, x(s.end) - x(s.start) - 1), height: 30)
                        .offset(x: x(s.start), y: 14)
                }
                Canvas { ctx, size in
                    for c in cuts {
                        let px = x(c)
                        ctx.fill(Path(CGRect(x: px, y: 2, width: 1, height: 10)), with: .color(.secondary.opacity(0.6)))
                    }
                }
                Rectangle().fill(Color.red).frame(width: 2, height: g.size.height).offset(x: x(time) - 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                onSeek(min(max(0, Double(v.location.x / max(w, 1)) * duration), duration))
            })
        }
        .frame(height: 50)
        .help("Traits fins : changements de plan. Blocs : séquences proposées. Cliquez pour vous déplacer.")
    }
}

struct SegmentRow: View {
    let index: Int
    let seg: Segment
    let url: URL
    var toggle: () -> Void
    var restore: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            Button(action: seg.isRejected ? restore : toggle) {
                Image(systemName: seg.isRejected ? "xmark.circle" : (seg.accepted ? "checkmark.circle.fill" : "circle"))
                    .font(.title2).foregroundStyle(seg.accepted ? Theme.mint : .secondary)
                    .symbolEffect(.bounce, value: seg.accepted)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(L(seg.accepted ? "Validée : sera exportée" : "Cliquer pour valider"))
            ThumbView(url: url, time: seg.thumbTime)
                .frame(width: 96, height: 72)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(index). " + Disp.title(seg.title) + (seg.isRejected ? L(" — refusée") : "")).font(.body.weight(.medium)).lineLimit(1)
                    if seg.hasFix { Image(systemName: "wand.and.rays").font(.caption).foregroundStyle(Theme.coral).help("Séquence retouchée") }
                }
                    .strikethrough(seg.isRejected)
                Text("\(Timecode.format(seg.start)) → \(Timecode.format(seg.end))  (\(Timecode.format(seg.duration)))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(Timecode.frenchDate(seg.date)).font(.caption).foregroundStyle(seg.date == nil ? .secondary : .primary)
            }
            Spacer()
            if seg.isRejected {
                Button("Rétablir", action: restore).controlSize(.small)
            } else {
                ConfidenceBadge(value: seg.confidence)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(seg.accepted ? Theme.mint.opacity(0.10) : Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(seg.accepted ? Theme.mint.opacity(0.5) : Color.white.opacity(0.08)))
        .opacity(seg.isEmpty || seg.isRejected ? 0.5 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: seg.accepted)
    }
}

struct ConfidenceBadge: View {
    let value: Double
    var body: some View {
        let (label, color): (String, Color) = value >= 0.8 ? ("sûre", .green) : value >= 0.5 ? ("probable", .orange) : ("à vérifier", .red)
        Text(L(label)).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule()).foregroundStyle(color)
            .help(LF("Confiance de la découpe : %d %%", Int(value * 100)))
    }
}

/// Miniature chargée à la demande et mise en cache.
struct ThumbView: View {
    let url: URL
    let time: Double
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black
            if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(4 / 3, contentMode: .fit) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: Int(time)) { image = await ThumbStore.shared.image(url: url, time: time) }
    }
}

actor ThumbStore {
    static let shared = ThumbStore()
    private var cache: [String: CGImage] = [:]
    private var generators: [URL: AVAssetImageGenerator] = [:]

    func image(url: URL, time: Double) async -> CGImage? {
        let key = "\(url.path)#\(Int(time))"
        if let c = cache[key] { return c }
        let gen = generators[url] ?? {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 240, height: 180)
            g.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
            g.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
            return g
        }()
        generators[url] = gen
        guard let (img, _) = try? await gen.image(at: CMTime(seconds: time, preferredTimescale: 600)) else { return nil }
        cache[key] = img
        return img
    }
}

/// Réglage du décalage du son, image par image, à l'endroit de la tête de lecture.
/// Un repère : décalage constant. Deux repères (début et fin) : le son qui glisse est recalé partout.
struct AudioSyncControl: View {
    @ObservedObject var tape: Tape
    @ObservedObject var pm: PlayerModel
    @State private var showHelp = false
    @State private var typed = ""

    private var frame: Double { 1 / max(1, pm.fps) }
    private var here: Double { tape.audioSync.offset(at: pm.time) }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "waveform").foregroundStyle(tape.audioSync.points.isEmpty ? Color.secondary : Theme.coral)
            Button { change(-10 * frame) } label: { Image(systemName: "chevron.left.2") }.help("Son plus tôt de 10 images, ici")
            Button { change(-frame) } label: { Image(systemName: "chevron.left") }.help("Son plus tôt d'1 image, ici")
            Button { showHelp.toggle() } label: {
                Text(label).monospacedDigit().frame(minWidth: 96)
            }
            .help("Décalage du son à cet endroit. Cliquer pour l'aide.")
            .popover(isPresented: $showHelp) { helpView }
            .onChange(of: showHelp) { _, open in
                if open { typed = String(format: "%.2f", here).replacingOccurrences(of: ".", with: ",") }
            }
            Button { change(frame) } label: { Image(systemName: "chevron.right") }.help("Son plus tard d'1 image, ici")
            Button { change(10 * frame) } label: { Image(systemName: "chevron.right.2") }.help("Son plus tard de 10 images, ici")
            Button { change(0) } label: { Image(systemName: "checkmark") }
                .help("Le son est bien calé ici : poser un repère sans rien changer")
            if !tape.audioSync.points.isEmpty {
                Menu {
                    ForEach(Array(tape.audioSync.points.enumerated()), id: \.offset) { _, p in
                        Button(LF("%@ : son %@%.2f s", Timecode.format(p.t), p.off >= 0 ? "+" : "−", abs(p.off))) { pm.seek(p.t) }
                    }
                    Divider()
                    Button("Supprimer le repère le plus proche") {
                        var s = tape.audioSync; s.removeNearest(to: pm.time); apply(s)
                    }
                    Button("Effacer tous les repères", role: .destructive) { apply(AudioSync()) }
                } label: {
                    Text(LF("%d repère(s)", tape.audioSync.points.count)).font(.caption)
                }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Liste des repères : cliquer sur l'un pour y aller")
            }
        }
        .buttonStyle(.bordered)
        .padding(.leading, 10)
    }

    private var label: String {
        let o = here
        if abs(o) < 0.001 { return L("Son : 0") }
        return LF("Son : %@%.2f s", o > 0 ? "+" : "−", abs(o))
    }

    private func change(_ d: Double) {
        var s = tape.audioSync
        s.set(max(-60, min(60, here + d)), at: pm.time)
        apply(s)
    }

    private func applyTyped() {
        guard let v = Double(typed.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "+", with: "")) else { return }
        var s = tape.audioSync
        s.set(max(-60, min(60, v)), at: pm.time)
        apply(s)
    }

    private func apply(_ s: AudioSync) {
        tape.audioSync = s
        Task { await pm.setAudioSync(s) }
    }

    private var helpView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Synchroniser le son").font(.headline)
            HStack {
                Text("Décalage ici :")
                TextField("0", text: $typed).frame(width: 70).multilineTextAlignment(.trailing)
                    .onSubmit(applyTyped)
                Text("s")
                Button("Appliquer", action: applyTyped)
            }
            Text("Positif : le son est retardé (il arrivait trop tôt). Négatif : il est avancé.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Trouvez un moment net : mains qui applaudissent, porte qui claque, mot prononcé face caméra. Si le bruit arrive avant le geste, cliquez sur › ; s'il arrive après, sur ‹.")
            Text("Le son glisse au fil de la cassette ?").font(.subheadline.bold()).padding(.top, 4)
            Text("1. Au début de la cassette, calez le son (ou cliquez sur ✓ s'il est déjà bon).")
            Text("2. Calez-le ailleurs, autant de fois que nécessaire (milieu, fin). Chaque calage ajoute un repère ; entre deux repères, l'app corrige progressivement. Recaler à moins de 20 s d'un repère le remplace.")
            Text("Le réglage est gardé pour cette cassette et appliqué à chaque séquence exportée. La vidéo d'origine n'est pas modifiée.")
                .foregroundStyle(.secondary).padding(.top, 4)
        }
        .font(.callout)
        .frame(width: 340)
        .padding(16)
    }
}
