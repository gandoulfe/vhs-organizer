import AppKit
import SwiftUI

/// Éditeur d'une séquence : titre, description, date, bornes, découpe, fusion, suppression.
struct SegmentInspector: View {
    @ObservedObject var tape: Tape
    let seg: Segment
    @ObservedObject var pm: PlayerModel

    @State private var title = ""
    @State private var details = ""
    @State private var date = ""

    private var dateValid: Bool { date.isEmpty || Timecode.isoFormatter.date(from: date) != nil }

    @State private var editingID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // En-tête toujours visible : état et décision.
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L(seg.isRejected ? "Passage refusé" : (seg.accepted ? "Séquence validée" : "Séquence à décider")))
                        .font(.headline)
                    Spacer()
                    if seg.isRejected {
                        Text("refusée").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.gray.opacity(0.25), in: Capsule())
                    } else {
                        ConfidenceBadge(value: seg.confidence)
                    }
                }
                HStack {
                    if seg.isRejected {
                        Button { tape.setRejected(seg.id, false) } label: { Label("Rétablir (R)", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(.borderedProminent)
                            .help("Remettre ce passage parmi les séquences")
                    } else {
                        Button { commit(accept: true) } label: { Label(L(seg.accepted ? "Validée" : "Valider (V)"), systemImage: "checkmark") }
                            .tint(.green).buttonStyle(.borderedProminent).disabled(!dateValid || seg.accepted)
                        Button(role: .destructive) { tape.setRejected(seg.id, true) } label: { Label("Refuser (R)", systemImage: "xmark") }
                            .help("Ce passage reste visible en gris mais ne sera pas exporté")
                    }
                    Spacer()
                    Button { pm.preview(seg) } label: { Image(systemName: "play.fill") }
                        .help("Prévisualiser la séquence")
                }
                Text(Disp.reason(seg.reason)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            .padding(14)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent("Titre") {
                        TextField("Titre", text: $title)
                    }
                    LabeledContent("Date") {
                        TextField("AAAA-MM-JJ (vide si inconnue)", text: $date)
                            .foregroundStyle(dateValid ? Color.primary : Color.red)
                            .help("Lue sur l'image quand le caméscope l'affichait. Laissez vide si inconnue.")
                    }
                    Text("Description").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $details)
                        .frame(height: 56)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))

                    Divider()
                    Text(Timecode.formatFrames(seg.start, fps: pm.fps) + " → " + Timecode.formatFrames(seg.end, fps: pm.fps) + "  ·  " + LF("durée %@", Timecode.format(seg.duration)))
                        .font(.callout.monospacedDigit())

                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            Button("Début ici (I)") { tape.setStart(seg.id, pm.time) }
                                .help("Le début de la séquence devient la position de la tête de lecture")
                            Button("Fin ici (O)") { tape.setEnd(seg.id, pm.time) }
                        }
                        GridRow {
                            Button("Couper ici (C)") { tape.split(seg.id, at: pm.time) }
                                .disabled(pm.time <= seg.start + 1 || pm.time >= seg.end - 1)
                                .help("Divise la séquence en deux à la tête de lecture (placez-la dans cette séquence)")
                            Button("Fusionner avec la suivante (M)") { tape.mergeWithNext(seg.id) }
                        }
                        GridRow {
                            Button("Aller au début") { pm.seek(seg.start) }
                            Button("Aller à la fin") { pm.seek(max(seg.start, seg.end - 3)) }
                        }
                    }
                    Button { tape.resegment(seg.id) } label: { Label("Réanalyser cette partie plus finement", systemImage: "scissors") }
                        .help("Cherche d'autres frontières à l'intérieur de cette séquence")
                }
                .padding(14)
                .textFieldStyle(.roundedBorder)
            }
        }
        .onAppear(perform: load)
        .onChange(of: seg.id) { _, _ in load() }
        // Enregistrement automatique du texte, une fois la frappe arrêtée.
        .task(id: title + "\u{1}" + details + "\u{1}" + date) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { commit(accept: false) }
        }
        .onDisappear { commit(accept: false) }
    }

    private func load() {
        editingID = seg.id
        title = Disp.title(seg.title)
        details = seg.details
        date = seg.date ?? ""
    }

    /// Écrit le texte saisi dans la séquence en cours d'édition (et la valide si demandé).
    private func commit(accept: Bool) {
        guard dateValid, let id = editingID, id == seg.id,
              var s = tape.analysis?.segments.first(where: { $0.id == id }) else { return }
        let t = title.trimmingCharacters(in: .whitespaces)
        // Un titre automatique affiché traduit et non modifié reste enregistré tel quel.
        if !t.isEmpty, t != Disp.title(s.title) { s.title = t }
        s.details = details
        s.date = date.isEmpty ? nil : date
        if accept { s.accepted = true }
        tape.update(s)
    }
}

struct ExportSheet: View {
    @ObservedObject var tape: Tape
    let selection: Set<UUID>
    @Environment(\.dismiss) private var dismiss

    @AppStorage("exportFolder") private var folderPath = ""
    @AppStorage("reencode") private var reencode = false
    @AppStorage("writeJPG") private var writeJPG = false
    @AppStorage("writeJSON") private var writeJSON = false
    @State private var onlySelection = false
    @State private var running = false
    @State private var done = 0
    @State private var total = 0
    @State private var message: String?
    @State private var succeeded = false
    @State private var task: Task<Void, Never>?

    private var toExport: [Segment] {
        let segs = tape.analysis?.segments ?? []
        return onlySelection ? segs.filter { selection.contains($0.id) && !$0.isRejected } : segs.filter { $0.accepted && !$0.isRejected }
    }

    /// Séquences gardées qui portent une retouche (image ou son).
    private var retouched: Int { (tape.analysis?.segments ?? []).filter { $0.hasFix && !$0.isRejected }.count }

    /// Sans FFmpeg, l'export passe par AVFoundation : on dit clairement ce qui ne suivra pas.
    private var sansFFmpeg: some View {
        let lost = [retouched > 0 ? LF("la retouche de %d séquence(s)", retouched) : nil,
                    tape.audioSync.isIdentity ? nil : L("le recalage du son"),
                    L("le titre, la description et la cassette d'origine dans le fichier")].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 6) {
            Label("FFmpeg n'est pas installé", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold)).foregroundStyle(.orange)
            Text(LF("L'export fonctionne, mais sans : %@. La date du fichier, elle, est bien réglée.", lost.joined(separator: ", ")))
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Link("Comment installer FFmpeg →", destination: siteURL("#installer"))
                .font(.caption.weight(.semibold))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.4)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.up.on.square.fill").font(.title).foregroundStyle(Theme.accent)
                Text("Exporter les séquences").font(.title2.bold())
            }
            Picker("", selection: $onlySelection) {
                Text(LF("Toutes les séquences validées (%d)", tape.analysis?.segments.filter(\.accepted).count ?? 0)).tag(false)
                Text(LF("Seulement la sélection (%d)", selection.count)).tag(true)
            }
            .pickerStyle(.radioGroup).labelsHidden()

            HStack {
                Text(folderPath.isEmpty ? L("Aucun dossier choisi") : folderPath).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(folderPath.isEmpty ? .secondary : .primary)
                Spacer()
                Button("Choisir le dossier…", action: chooseFolder)
            }
            if Exporter.ffmpegURL != nil, retouched > 0 {
                Label(LF("%d séquence(s) retouchée(s) : leur retouche est appliquée (réencodage si l'image est retouchée)", retouched),
                      systemImage: "wand.and.rays").font(.callout).foregroundStyle(Theme.coral)
            }
            if Exporter.ffmpegURL == nil { sansFFmpeg }
            Toggle("Couper à l'image près (réencodage, plus lent)", isOn: $reencode)
            Text(L(reencode
                 ? "Réencodage HEVC par la puce du Mac : coupe exacte, qualité quasi identique."
                 : "Sans réencodage : qualité d'origine intacte, coupe à ±0,5 s près (image clé la plus proche)."))
                .font(.caption).foregroundStyle(.secondary)
            if Exporter.ffmpegURL != nil {
                Text("Titre, description, date et cassette d'origine sont écrits dans chaque MP4 (visibles avec ⌘I dans le Finder).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Ajouter une miniature JPG à côté de chaque vidéo", isOn: $writeJPG)
            Toggle("Ajouter une fiche JSON (titre, description, origine) à côté de chaque vidéo", isOn: $writeJSON)

            if running || done > 0 {
                ProgressView(value: Double(done), total: Double(max(total, 1))) { Text("\(done) / \(total)") }
            }
            if succeeded {
                HStack { Spacer(); SuccessBurst().frame(height: 110); Spacer() }
            }
            if let message { Text(message).font(.callout).textSelection(.enabled) }

            HStack {
                Spacer()
                Button(L(running ? "Arrêter" : "Fermer")) {
                    if running { task?.cancel() } else { dismiss() }
                }
                Button(LF("Exporter %d séquence(s)", toExport.count), action: start)
                    .keyboardShortcut(.defaultAction)
                    .disabled(running || folderPath.isEmpty || toExport.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = L("Choisir")
        if p.runModal() == .OK, let u = p.url { folderPath = u.path }
    }

    private func start() {
        let segs = toExport
        running = true
        done = 0
        total = segs.count
        message = nil
        tape.exporting = true
        task = Task {
            defer {
                tape.exporting = false
                // Cassette retirée de la liste pendant l'export : on efface maintenant sa copie.
                if tape.removed && tape.needsCopy { try? FileManager.default.removeItem(at: tape.copyURL) }
            }
            do {
                let dir = try await Exporter.export(tape: tape.mediaURL, tapeName: tape.name, segments: segs,
                                                    to: URL(fileURLWithPath: folderPath), reencode: reencode,
                                                    writeJPG: writeJPG, writeJSON: writeJSON,
                                                    original: tape.needsCopy ? tape.url : nil,
                                                    audioSync: tape.audioSync) { d, t in
                    Task { @MainActor in done = d; total = t }
                }
                message = LF("Terminé : %d séquence(s) dans %@", segs.count, dir.path)
                succeeded = true
                NSWorkspace.shared.activateFileViewerSelecting([dir])
            } catch is CancellationError {
                message = L("Export arrêté.")
            } catch {
                message = LF("Erreur : %@", error.localizedDescription)
            }
            running = false
        }
    }
}
