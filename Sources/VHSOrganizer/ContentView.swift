import SwiftUI
import UniformTypeIdentifiers

/// Écran principal : liste des cassettes à gauche, analyse et édition à droite.
struct ContentView: View {
    @EnvironmentObject var library: Library
    @State private var dropTargeted = false

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $library.selection) {
                    ForEach(library.tapes) { tape in
                        TapeRow(tape: tape)
                            .tag(tape.id)
                            .contextMenu {
                                Button("Analyser de nouveau") { library.reanalyze(tape) }
                                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([tape.url]) }
                                Divider()
                                Button("Retirer de la liste", role: .destructive) { library.remove(tape) }
                            }
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay {
                    if library.tapes.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray.and.arrow.down").font(.title)
                            Text("Aucune cassette").font(.callout)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                QueueBar()
                AideLink().padding(.bottom, 10)
            }
            .background(LinearGradient(colors: [Theme.night.opacity(0.85), Theme.violet.opacity(0.55)], startPoint: .top, endPoint: .bottom))
            .navigationSplitViewColumnWidth(min: 260, ideal: 300)
            .toolbar {
                ToolbarItem {
                    Button { library.addWithPanel() } label: { Label("Ajouter", systemImage: "plus") }
                        .help("Ajouter des vidéos ou un dossier")
                }
            }
        } detail: {
            ZStack {
                AppBackground()
                if let tape = library.selectedTape {
                    TapeDetailView(tape: tape).id(tape.id + (tape.copyReady ? "" : "-sans-copie") + (tape.reachable ? "" : "-introuvable"))
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    DropHint(targeted: dropTargeted)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: library.selection)
        }
        .preferredColorScheme(.dark)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in library.add(urls: [url]) } }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16).stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, dash: [12, 8]))
                    .padding(6).allowsHitTesting(false)
            }
        }
    }
}

/// Écran d'accueil : grande zone de dépôt qui respire.
struct DropHint: View {
    @EnvironmentObject var library: Library
    var targeted = false
    @State private var breathe = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                PulseHalo(color: Theme.coral, size: 230)
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                    .foregroundStyle(.white.opacity(targeted ? 0.9 : 0.35))
                    .frame(width: 220, height: 220)
                    .rotationEffect(.degrees(breathe ? 8 : -8))
                Circle().fill(.ultraThinMaterial).frame(width: 190, height: 190)
                Image(systemName: targeted ? "arrow.down.circle.fill" : "film.stack")
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .scaleEffect(breathe ? 1.06 : 0.96)
                    .contentTransition(.symbolEffect(.replace))
            }
            .scaleEffect(targeted ? 1.08 : 1)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: targeted)

            VStack(spacing: 6) {
                Text("Déposez vos cassettes ici").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Des vidéos (MP4, MOV, AVI…) ou un dossier entier — sur le Mac ou sur le NAS.")
                    .foregroundStyle(.secondary)
            }
            Button { library.addWithPanel() } label: {
                Label("Choisir des vidéos…", systemImage: "plus")
                    .font(.headline).padding(.horizontal, 22).padding(.vertical, 10)
                    .background(Theme.accent, in: Capsule())
                    .foregroundStyle(.white)
                    .shadow(color: Theme.coral.opacity(0.5), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(.easeInOut(duration: 2.4).repeatForever()) { breathe = true } }
    }
}

struct TapeRow: View {
    @ObservedObject var tape: Tape

    var body: some View {
        HStack(spacing: 10) {
            ThumbView(url: tape.mediaURL, time: min(60, (tape.duration ?? 120) / 2))
                .frame(width: 64, height: 48)
                .overlay(alignment: .bottomTrailing) {
                    if tape.status == .analyzing {
                        ProgressView().controlSize(.mini).padding(3)
                    }
                }
            info
        }
        .padding(.vertical, 4)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tape.name).lineLimit(1).font(.body.weight(.medium))
            HStack(spacing: 6) {
                if let d = tape.duration { Text(Timecode.format(d)) }
                Text(ByteCountFormatter.string(fromByteCount: tape.size, countStyle: .file))
                if let n = tape.analysis?.segments.count { Text(n == 1 ? L("· 1 séquence") : LF("· %d séquences", n)) }
            }
            .font(.caption).foregroundStyle(.secondary)
            switch tape.status {
            case .analyzing:
                ProgressView(value: tape.progress).controlSize(.small).tint(Theme.coral)
                Text(LF(tape.preparing ? "Préparation %d %%" : "Analyse %d %%", Int(tape.progress * 100)) + (tape.remaining.map { " · \($0)" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            case .failed(let m):
                StatusPill(text: "Erreur", color: .red, systemImage: "exclamationmark.triangle.fill").help(m)
            case .analyzed:
                let segs = tape.analysis?.segments.filter { !$0.isRejected && !$0.isEmpty } ?? []
                let ok = segs.filter(\.accepted).count
                if ok > 0 && ok == segs.count {
                    StatusPill(text: "Tout validé", color: Theme.mint, systemImage: "checkmark.seal.fill")
                } else if ok > 0 {
                    StatusPill(text: LF("%d/%d validées", ok, segs.count), color: .orange, systemImage: "checklist")
                } else {
                    StatusPill(text: "Analysée", color: Theme.mint, systemImage: "sparkles")
                }
            case .pending:
                StatusPill(text: "À analyser", color: .secondary, systemImage: "clock")
            }
        }
        .padding(.vertical, 3)
    }
}

/// Barre de la file d'analyse : tout analyser, pause, progression globale.
struct QueueBar: View {
    @EnvironmentObject var library: Library

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if library.queueRunning {
                ProgressView(value: library.globalProgress) {
                    Text(library.queueLabel).font(.caption)
                }
                .tint(Theme.coral)
                Button { library.pauseQueue() } label: { Label("Mettre la file en pause", systemImage: "pause.fill") }
            } else {
                let pending = library.tapes.filter { $0.status == .pending }.count
                Button { library.startQueue() } label: {
                    Label(pending > 0 ? LF("Analyser %d cassette(s)", pending) : L("Tout est analysé"), systemImage: pending > 0 ? "wand.and.stars" : "checkmark")
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(pending > 0 ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.white.opacity(0.08)), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(pending == 0)
            }
        }
        .glassCard(padding: 10)
        .padding(10)
    }
}
