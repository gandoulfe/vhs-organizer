import Foundation

/// Une séquence proposée (puis éditée) dans une cassette.
struct Segment: Identifiable, Codable, Hashable {
    var id = UUID()
    var start: Double
    var end: Double
    var title: String
    var details: String = ""
    /// Date au format AAAA-MM-JJ, lue sur l'incrustation du caméscope. Jamais inventée.
    var date: String?
    /// 0…1 : confiance dans les frontières de la séquence.
    var confidence: Double
    var accepted: Bool = false
    /// Pourquoi la séquence commence ici (affiché dans l'éditeur).
    var reason: String = ""
    /// Passage sans image utile (noir, neige).
    var isEmpty: Bool = false
    /// Instant de l'image représentative (choisie à l'analyse).
    var thumb: Double?
    /// Refusée : reste visible (grisée) mais n'est jamais exportée. Optionnel pour relire les anciennes analyses.
    var rejected: Bool?
    var isRejected: Bool { rejected ?? false }
    /// Retouche de l'image et du son de cette séquence (nil = aucune).
    var imageFix: ImageFix?
    var audioFix: AudioFix?
    var hasFix: Bool { !(imageFix ?? .none).isIdentity || !(audioFix ?? .none).isIdentity }

    var duration: Double { end - start }
    var thumbTime: Double { thumb.flatMap { ($0 >= start && $0 < end) ? $0 : nil } ?? start + min(duration / 2, 20) }
}

/// Une image échantillonnée (1 par seconde) et ses mesures.
struct Sample: Codable {
    var t: Double
    /// Histogramme couleur 4x4x4, quantifié sur 0…10000 pour garder le fichier léger.
    var h: [UInt16]
    var luma: Float
    /// Date lue à l'écran, s'il y en a une (AAAA-MM-JJ).
    var date: String?

    var hist: [Float] { h.map { Float($0) / 10000 } }
}

/// Résultat d'analyse d'une cassette, sauvegardé sur disque.
struct Analysis: Codable {
    static let currentVersion = 1
    var version = Analysis.currentVersion
    var duration: Double
    var samples: [Sample]
    var cuts: [Double]
    var segments: [Segment]
}

enum TapeStatus: Equatable {
    case pending
    case analyzing
    case analyzed
    case failed(String)

    var label: String {
        switch self {
        case .pending: return L("À analyser")
        case .analyzing: return L("Analyse…")
        case .analyzed: return L("Analysée")
        case .failed(let m): return LF("Erreur : %@", m)
        }
    }
}

enum Timecode {
    static func format(_ s: Double) -> String {
        guard s.isFinite else { return "--:--" }
        let t = Int(s.rounded(.down))
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    /// 0:02:19:12 (heures:minutes:secondes:image).
    static func formatFrames(_ s: Double, fps: Double) -> String {
        guard s.isFinite, fps > 0 else { return "--:--:--:--" }
        // Secondes réelles + numéro d'image dans la seconde (juste aussi à 29,97 im/s).
        let sec = Int(s.rounded(.down))
        let frame = min(Int(fps.rounded()) - 1, Int(((s - Double(sec)) * fps).rounded(.down)))
        return String(format: "%d:%02d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60, frame)
    }

    /// Date affichée dans la langue de l'app (« 11 août 1990 », « August 11, 1990 »…).
    static func frenchDate(_ iso: String?) -> String {
        guard let iso, let d = isoFormatter.date(from: iso) else { return L("Date inconnue") }
        return displayFormatter.string(from: d)
    }

    /// Date écrite en français dans les données enregistrées (raisons des coupures) : toujours en français,
    /// traduite seulement à l'affichage.
    static func storedDate(_ iso: String?) -> String {
        guard let iso, let d = isoFormatter.date(from: iso) else { return "Date inconnue" }
        return storedFormatter.string(from: d)
    }

    static let storedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateStyle = .long
        return f
    }()

    static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = appLocale
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateStyle = .long
        return f
    }()
}

/// Calage du son d'une cassette, défini par des repères posés par l'utilisateur.
/// Un repère : décalage constant. Plusieurs : le décalage varie en ligne droite d'un repère à l'autre
/// (et prolonge la dernière pente au-delà), ce qui corrige un son qui glisse peu à peu.
/// Le son de l'instant vidéo t se trouve à l'instant `audioTime(at: t)` de la piste son.
struct AudioSync: Codable, Equatable {
    struct Point: Codable, Equatable { var t: Double; var off: Double }
    var points: [Point] = []

    /// Deux repères à moins de cette distance (s) sont le même repère.
    static let sameSpot = 20.0

    /// Décalage à l'instant t : > 0, le son est retardé ; < 0, avancé.
    func offset(at t: Double) -> Double {
        guard let first = points.first else { return 0 }
        guard points.count > 1 else { return first.off }
        var i = 0
        while i < points.count - 2 && t > points[i + 1].t { i += 1 }
        let p = points[i], q = points[i + 1]
        return p.off + (q.off - p.off) * (t - p.t) / (q.t - p.t)
    }

    func audioTime(at t: Double) -> Double { t - offset(at: t) }

    /// Instant vidéo qui correspond à l'instant a de la piste son.
    func videoTime(forAudio a: Double) -> Double {
        var t = a
        for _ in 0..<4 { t = a + offset(at: t) }
        return t
    }

    /// Instants où la pente change (pour découper la piste son en morceaux).
    var knots: [Double] { points.count > 1 ? points.map(\.t) : [] }

    var isIdentity: Bool { points.allSatisfy { abs($0.off) < 0.001 } }

    /// Règle le décalage à l'instant t : remplace un repère tout proche, sinon en ajoute un. Les autres ne bougent pas.
    mutating func set(_ off: Double, at t: Double) {
        let p = Point(t: t, off: (off * 1000).rounded() / 1000)
        if let i = points.indices.min(by: { abs(points[$0].t - t) < abs(points[$1].t - t) }),
           abs(points[i].t - t) < Self.sameSpot {
            points[i] = p
        } else {
            points.append(p)
        }
        points.sort { $0.t < $1.t }
    }

    /// Supprime le repère le plus proche de t.
    mutating func removeNearest(to t: Double) {
        if let i = points.indices.min(by: { abs(points[$0].t - t) < abs(points[$1].t - t) }) { points.remove(at: i) }
    }
}
