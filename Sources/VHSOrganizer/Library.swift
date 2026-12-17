import AppKit
import AVFoundation
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// Une cassette numérisée.
@MainActor
final class Tape: ObservableObject, Identifiable {
    let url: URL
    nonisolated var id: String { url.path }
    let size: Int64
    let modified: Date
    @Published var status: TapeStatus = .pending
    @Published var progress: Double = 0
    /// Durée lue dans le fichier dès l'ajout (avant toute analyse).
    @Published var fileDuration: Double?
    var analysisStart: Date?
    /// Préparation de la copie de travail (formats non lus par macOS, ex. AVI).
    @Published var preparing = false
    @Published var copyReady = false
    /// Message si la copie de travail n'a pas pu être refaite.
    @Published var copyError: String?
    /// Export en cours : la copie de travail ne doit pas disparaître pendant la lecture.
    var exporting = false
    /// Retirée de la liste pendant un export : la copie sera effacée à la fin de l'export.
    var removed = false
    /// Le fichier d'origine était accessible au lancement (disque ou NAS branché).
    let reachable: Bool
    /// Calage du son, mémorisé pour chaque cassette.
    @Published var audioSync = AudioSync() {
        didSet {
            var d = UserDefaults.standard.dictionary(forKey: "audioSync") as? [String: Data] ?? [:]
            d[cacheKey] = audioSync.points.isEmpty ? nil : try? JSONEncoder().encode(audioSync)
            UserDefaults.standard.set(d, forKey: "audioSync")
        }
    }
    @Published var analysis: Analysis? {
        didSet { save() }
    }

    init(url: URL) {
        self.url = url
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        reachable = attrs != nil
        size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        modified = attrs?[.modificationDate] as? Date ?? .distantPast
        if let data = try? Data(contentsOf: cacheURL),
           let a = try? JSONDecoder().decode(Analysis.self, from: data),
           a.version == Analysis.currentVersion {
            var fixed = a
            fixed.segments = Tape.normalize(a.segments, duration: a.duration)
            analysis = fixed
            status = .analyzed
        }
        if let data = (UserDefaults.standard.dictionary(forKey: "audioSync") as? [String: Data])?[cacheKey],
           let s = try? JSONDecoder().decode(AudioSync.self, from: data) { audioSync = s }
        copyReady = !needsCopy || FileManager.default.fileExists(atPath: copyURL.path)
        if analysis == nil && reachable {
            Task { [url, needsCopy] in
                let d = needsCopy ? await WorkingCopy.probe(url).duration
                                  : try? await AVURLAsset(url: url).load(.duration).seconds
                self.fileDuration = d
            }
        }
    }

    /// Format que macOS ne lit pas (AVI…) : on travaille sur une copie MP4.
    var needsCopy: Bool { WorkingCopy.needed(for: url) }
    var copyURL: URL { WorkingCopy.dir.appendingPathComponent(cacheKey + ".mp4") }
    /// Fichier lu par le lecteur, les miniatures et l'analyse.
    var mediaURL: URL { needsCopy ? copyURL : url }

    /// Temps restant estimé pendant l'analyse.
    var remaining: String? {
        guard status == .analyzing, let s = analysisStart, progress > 0.03 else { return nil }
        let left = Date().timeIntervalSince(s) * (1 - progress) / progress
        return left < 60 ? L("moins d'une minute") : LF("environ %d min", Int((left / 60).rounded()))
    }

    var name: String { url.deletingPathExtension().lastPathComponent }
    var duration: Double? { analysis?.duration ?? fileDuration }

    /// Clé de cache : chemin + taille + date → pas de hachage du fichier entier (lent sur le NAS).
    var cacheURL: URL {
        Library.cacheDir.appendingPathComponent("\(cacheKey).json")
    }

    var cacheKey: String {
        String(SHA256.hash(data: Data("\(url.path)|\(size)|\(modified.timeIntervalSince1970)".utf8))
            .map { String(format: "%02x", $0) }.joined().prefix(24))
    }

    func save() {
        guard let analysis, let data = try? JSONEncoder().encode(analysis) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }

    // MARK: - Édition des séquences

    // Historique pour annuler / rétablir (100 dernières actions, le temps de la session).
    @Published private(set) var undoStack: [[Segment]] = []
    @Published private(set) var redoStack: [[Segment]] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private func remember(_ segs: [Segment]) {
        undoStack.append(segs)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func edit(_ f: (inout [Segment]) -> Void) {
        guard var a = analysis else { return }
        let before = a.segments
        f(&a.segments)
        a.segments = Tape.normalize(a.segments, duration: a.duration)
        guard a.segments != before else { return }
        remember(before)
        analysis = a
    }

    func undo() {
        guard var a = analysis, let prev = undoStack.popLast() else { return }
        redoStack.append(a.segments)
        a.segments = prev
        analysis = a
    }

    func redo() {
        guard var a = analysis, let next = redoStack.popLast() else { return }
        undoStack.append(a.segments)
        a.segments = next
        analysis = a
    }

    /// Retouche d'une séquence, ou de toutes (une seule action à annuler).
    func setFix(_ image: ImageFix, _ audio: AudioFix, for id: UUID?) {
        edit { segs in
            for i in segs.indices where id == nil || segs[i].id == id {
                segs[i].imageFix = image.isIdentity ? nil : image
                segs[i].audioFix = audio.isIdentity ? nil : audio
            }
        }
    }

    /// Retouches différentes par séquence (analyse automatique de toutes), en une seule action à annuler.
    func setFixes(_ m: [UUID: (ImageFix, AudioFix)]) {
        edit { segs in
            for i in segs.indices {
                guard let (img, aud) = m[segs[i].id] else { continue }
                segs[i].imageFix = img.isIdentity ? nil : img
                segs[i].audioFix = aud.isIdentity ? nil : aud
            }
        }
    }

    func update(_ seg: Segment) {
        edit { segs in if let i = segs.firstIndex(where: { $0.id == seg.id }) { segs[i] = seg } }
    }

    func setStart(_ id: UUID, _ t: Double) {
        edit { segs in
            guard let i = segs.firstIndex(where: { $0.id == id }), t < segs[i].end - 1 else { return }
            segs[i].start = max(0, t)
            if i > 0, segs[i - 1].end > t { segs[i - 1].end = max(segs[i - 1].start + 1, t) }
        }
    }

    func setEnd(_ id: UUID, _ t: Double) {
        edit { segs in
            guard let i = segs.firstIndex(where: { $0.id == id }), t > segs[i].start + 1 else { return }
            segs[i].end = min(analysis?.duration ?? t, t)
            if i + 1 < segs.count, segs[i + 1].start < t { segs[i + 1].start = min(segs[i + 1].end - 1, t) }
        }
    }

    func split(_ id: UUID, at t: Double) {
        edit { segs in
            guard let i = segs.firstIndex(where: { $0.id == id }), t > segs[i].start + 1, t < segs[i].end - 1 else { return }
            var second = segs[i]
            second.id = UUID()
            second.thumb = nil
            second.start = t
            second.title += " (suite)"
            second.reason = "Coupé à la main"
            second.accepted = false
            segs[i].end = t
            segs.insert(second, at: i + 1)
        }
    }

    func mergeWithNext(_ id: UUID) {
        edit { segs in
            guard let i = segs.firstIndex(where: { $0.id == id }), i + 1 < segs.count else { return }
            segs[i].end = segs[i + 1].end
            if segs[i].date == nil { segs[i].date = segs[i + 1].date }
            segs[i].isEmpty = segs[i].isEmpty && segs[i + 1].isEmpty
            segs.remove(at: i + 1)
        }
    }

    /// Refuser / rétablir : la séquence reste sur la timeline, grisée, et n'est pas exportée.
    func setRejected(_ id: UUID, _ value: Bool) {
        edit { segs in
            guard let i = segs.firstIndex(where: { $0.id == id }) else { return }
            segs[i].rejected = value
            if value { segs[i].accepted = false }
        }
    }

    func delete(_ id: UUID) { setRejected(id, true) }

    private static let defaultTitle = try! NSRegularExpression(pattern: #"^Séquence \d+( \(suite\))*$"#)

    /// Trie, comble les trous (aucune partie de la cassette ne devient inaccessible)
    /// et renumérote les titres automatiques « Séquence N ».
    static func normalize(_ input: [Segment], duration: Double) -> [Segment] {
        var segs = input.sorted { $0.start < $1.start }
        var out: [Segment] = []
        var cursor = 0.0
        for s in segs {
            if s.start - cursor > 0.5 {
                out.append(Segment(start: cursor, end: s.start, title: "Passage hors séquence", confidence: 1,
                                   reason: "Partie non attribuée", rejected: true))
            }
            out.append(s)
            cursor = max(cursor, s.end)
        }
        if duration - cursor > 0.5 {
            out.append(Segment(start: cursor, end: duration, title: "Passage hors séquence", confidence: 1,
                               reason: "Partie non attribuée", rejected: true))
        }
        segs = out
        var n = 0
        for i in segs.indices where !segs[i].isEmpty && !segs[i].isRejected {
            n += 1
            let t = segs[i].title
            if defaultTitle.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil { segs[i].title = "Séquence \(n)" }
        }
        return segs
    }

    /// Relance la segmentation sur une seule séquence, plus finement.
    func resegment(_ id: UUID) {
        guard let a = analysis, let seg = a.segments.first(where: { $0.id == id }) else { return }
        var p = Segmenter.Params()
        p.contextThreshold = 0.7
        p.minSegment = 30
        let parts = Segmenter.segment(samples: a.samples, from: seg.start, to: seg.end, params: p, useDates: true)
        edit { segs in
            segs.removeAll { $0.id == id }
            for (k, var part) in parts.enumerated() {
                part.title = parts.count > 1 ? "\(seg.title) — partie \(k + 1)" : seg.title
                part.details = seg.details
                if part.date == nil { part.date = seg.date }
                segs.append(part)
            }
        }
    }

    /// Recalcule toute la segmentation depuis les mesures sauvegardées (sans relire la vidéo).
    func resegmentAll() {
        guard var a = analysis else { return }
        remember(a.segments)
        a.segments = Segmenter.run(samples: a.samples, duration: a.duration).segments
        analysis = a
    }
}

/// La liste des cassettes et la file d'analyse.
@MainActor
final class Library: ObservableObject {
    @Published var tapes: [Tape] = []
    @Published var selection: String?
    @Published var queueRunning = false
    @Published var queuePaused = false
    private var currentTask: Task<Void, Never>?

    static let supportDir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VHS Organizer", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static let cacheDir: URL = {
        let d = supportDir.appendingPathComponent("analyses", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static var listURL: URL { supportDir.appendingPathComponent("cassettes.json") }

    init() {
        if let data = try? Data(contentsOf: Self.listURL),
           let paths = try? JSONDecoder().decode([String].self, from: data) {
            tapes = paths.map { Tape(url: URL(fileURLWithPath: $0)) }
        }
        selection = tapes.first?.id
        cleanWorkingCopies()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshUnreachable() }
        }
    }

    /// Recharge les vidéos devenues accessibles (disque ou NAS rebranché) avec leur découpage.
    func refreshUnreachable() {
        var changed = false
        for (i, t) in tapes.enumerated() where !t.reachable && FileManager.default.fileExists(atPath: t.url.path) {
            tapes[i] = Tape(url: t.url)
            changed = true
        }
        if changed { cleanWorkingCopies() }
    }

    /// Refait la copie de travail d'une cassette déjà découpée, sans toucher au découpage.
    func rebuildCopy(_ tape: Tape) {
        guard tape.needsCopy, !tape.copyReady, !tape.preparing, tape.reachable else { return }
        tape.preparing = true
        tape.progress = 0
        tape.copyError = nil
        Task {
            defer { tape.preparing = false }
            do {
                try await WorkingCopy.make(from: tape.url, to: tape.copyURL) { p in
                    Task { @MainActor in tape.progress = p }
                }
                tape.copyReady = true
                self.objectWillChange.send()
            } catch {
                tape.copyError = error.localizedDescription
            }
        }
    }

    /// Au lancement : supprime les copies de travail qui ne servent plus
    /// (vidéo retirée, déplacée ou modifiée, préparation interrompue).
    private func cleanWorkingCopies() {
        // Un disque ou un NAS débranché change l'identité de ses vidéos : on ne supprime rien
        // tant que toutes les vidéos de la liste ne sont pas accessibles.
        guard tapes.allSatisfy(\.reachable) else { return }
        let keep = Set(tapes.filter(\.needsCopy).map { $0.copyURL.lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: WorkingCopy.dir, includingPropertiesForKeys: nil)) ?? []
        for f in files where !keep.contains(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    var selectedTape: Tape? { tapes.first { $0.id == selection } }

    private func saveList() {
        if let data = try? JSONEncoder().encode(tapes.map(\.url.path)) {
            try? data.write(to: Self.listURL, options: .atomic)
        }
    }

    func add(urls: [URL]) {
        var found: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                while let f = en?.nextObject() as? URL {
                    if Self.isVideo(f) { found.append(f) }
                }
            } else if Self.isVideo(url) {
                found.append(url)
            }
        }
        let known = Set(tapes.map(\.id))
        for f in found.sorted(by: { $0.path < $1.path }) where !known.contains(f.path) {
            tapes.append(Tape(url: f))
        }
        if selection == nil { selection = tapes.first?.id }
        saveList()
    }

    private static func isVideo(_ u: URL) -> Bool {
        let e = u.pathExtension.lowercased()
        return (WorkingCopy.nativeExtensions.contains(e) || WorkingCopy.otherExtensions.contains(e)) && !u.lastPathComponent.hasPrefix("._")
    }

    func remove(_ tape: Tape) {
        tapes.removeAll { $0.id == tape.id }
        tape.removed = true
        // Pendant un export, la copie est encore lue : elle sera effacée à la fin de l'export.
        if tape.needsCopy && !tape.exporting { try? FileManager.default.removeItem(at: tape.copyURL) }
        saveList()
    }

    func addWithPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        let exts = WorkingCopy.nativeExtensions.union(WorkingCopy.otherExtensions)
        panel.allowedContentTypes = [.movie] + exts.sorted().compactMap { UTType(filenameExtension: $0) }
        panel.message = L("Choisissez des vidéos ou un dossier entier")
        if panel.runModal() == .OK { add(urls: panel.urls) }
    }

    // MARK: - File d'analyse

    /// Analyse une cassette (ou toutes celles en attente si `only` est nil), une par une.
    func startQueue(only: Tape? = nil) {
        guard !queueRunning else { return }
        queueRunning = true
        queuePaused = false
        currentTask = Task { [weak self] in
            guard let self else { return }
            while true {
                if self.queuePaused { break }
                let next: Tape? = only.map { $0.status == .analyzed ? nil : $0 } ?? self.tapes.first { $0.status == .pending && $0.reachable }
                guard let tape = next else { break }
                await self.analyze(tape)
                if only != nil { break }
            }
            self.queueRunning = false
        }
    }

    func pauseQueue() {
        queuePaused = true
        currentTask?.cancel()
    }

    func reanalyze(_ tape: Tape) {
        tape.analysis = nil
        tape.status = .pending
        startQueue(only: tape)
    }

    private func analyze(_ tape: Tape) async {
        tape.status = .analyzing
        tape.progress = 0
        tape.analysisStart = Date()
        do {
            if tape.needsCopy && !FileManager.default.fileExists(atPath: tape.copyURL.path) {
                tape.preparing = true
                defer { tape.preparing = false }
                try await WorkingCopy.make(from: tape.url, to: tape.copyURL) { p in
                    Task { @MainActor in tape.progress = p; self.objectWillChange.send() }
                }
                tape.copyReady = true
                tape.progress = 0
                tape.analysisStart = Date()
            }
            // Analyzer.analyze n'est pas lié au fil principal : il tourne en arrière-plan,
            // et l'annulation (Pause) lui est transmise.
            let a = try await Analyzer.analyze(url: tape.mediaURL) { p in
                Task { @MainActor in
                    tape.progress = p
                    self.objectWillChange.send() // rafraîchit la progression globale
                }
            }
            tape.analysis = a
            tape.status = .analyzed
        } catch is CancellationError {
            tape.status = .pending
        } catch {
            // L'erreur reste sur cette cassette ; la file continue avec les suivantes.
            tape.status = Task.isCancelled ? .pending : .failed(error.localizedDescription)
        }
    }

    /// « Cassette 2 sur 5 » pendant la file.
    var queueLabel: String {
        let active = tapes.filter { $0.status != .analyzed }.count
        let done = tapes.filter { $0.status == .analyzed }.count
        return LF("%d analysée(s) sur %d · %d restante(s)", done, tapes.count, active)
    }

    var globalProgress: Double {
        guard !tapes.isEmpty else { return 0 }
        let done = tapes.reduce(0.0) { acc, t in
            switch t.status {
            case .analyzed, .failed: return acc + 1
            case .analyzing: return acc + t.progress
            case .pending: return acc
            }
        }
        return done / Double(tapes.count)
    }
}
