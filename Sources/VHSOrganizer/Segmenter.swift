import Foundation

/// Transforme les échantillons en séquences.
///
/// Principe : un changement de plan n'est pas un changement d'événement.
/// 1. Frontières fortes : la date incrustée change (confirmée par au moins 2 lectures).
///    La coupure est placée sur le noir ou le plan le plus net entre les deux dates.
/// 2. Frontières faibles : le décor change nettement (couleurs moyennes sur 30 s avant/après),
///    de préférence sur une coupure ou un noir. Une séquence fait au moins `minSegment` secondes.
/// 3. Les passages vides (noir, neige) sont isolés et marqués.
enum Segmenter {
    struct Params {
        var cutThreshold: Float = 0.7
        var contextThreshold: Float = 1.0
        var minSegment: Double = 60
        var window: Double = 30
    }

    private struct Bound { var t: Double; var conf: Double; var reason: String }

    static func l1(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<min(a.count, b.count) { s += abs(a[i] - b[i]) }
        return s
    }

    static func run(samples: [Sample], duration: Double, params: Params = Params()) -> (cuts: [Double], segments: [Segment]) {
        let segs = segment(samples: samples, from: 0, to: duration, params: params, useDates: true)
        return (detectCuts(samples, params).map { samples[$0].t - 0.5 }, segs)
    }

    /// Indices des échantillons qui commencent un nouveau plan.
    static func detectCuts(_ s: [Sample], _ p: Params) -> [Int] {
        guard s.count > 1 else { return [] }
        let H = s.map(\.hist)
        var out: [Int] = []
        for i in 1..<s.count where diffAt(i, s, H) > p.cutThreshold {
            out.append(i)
        }
        return out
    }

    /// Segmente l'intervalle [from, to]. Sert aussi à relancer l'analyse sur une seule séquence.
    static func segment(samples all: [Sample], from: Double, to: Double, params p: Params, useDates: Bool) -> [Segment] {
        let s = all.filter { $0.t >= from && $0.t < to }
        guard s.count > 2 else {
            return [Segment(start: from, end: to, title: "Séquence 1", date: nil, confidence: 0.3, reason: "Trop court pour analyser")]
        }
        let H = s.map(\.hist)
        let black = s.map { $0.luma < 0.06 }
        var diff = [Float](repeating: 0, count: s.count)
        for i in 1..<s.count { diff[i] = diffAt(i, s, H) }
        let cuts = (1..<s.count).filter { diff[$0] > p.cutThreshold }

        var bounds: [Bound] = []

        // 1. Changements de date incrustée.
        if useDates {
            let reads = s.indices.compactMap { i in s[i].date.map { (i, $0) } }
            let confirmed = reads.filter { (i, d) in
                reads.contains { (j, e) in j != i && e == d && abs(s[j].t - s[i].t) <= 45 }
            }
            struct Run { var first: Int; var last: Int; var date: String; var count: Int }
            var runs: [Run] = []
            for (i, d) in confirmed {
                if let r = runs.last, r.date == d { runs[runs.count - 1].last = i; runs[runs.count - 1].count += 1 }
                else { runs.append(Run(first: i, last: i, date: d, count: 1)) }
            }
            // Un îlot de moins de 3 lectures coincé entre deux passages de même date est une erreur d'OCR
            // (« 2/8/90 » au milieu de « 12/8/90 ») : on le retire puis on refusionne.
            var merged: [Run] = []
            for (k, r) in runs.enumerated() {
                let sandwiched = k > 0 && k < runs.count - 1 && runs[k - 1].date == runs[k + 1].date
                if r.count < 3 && sandwiched { continue }
                if let l = merged.last, l.date == r.date { merged[merged.count - 1].last = r.last; merged[merged.count - 1].count += r.count }
                else { merged.append(r) }
            }
            // Étend chaque passage aux lectures isolées de la même date jusqu'au passage voisin
            // (les dernières lectures avant un changement sont souvent espacées, donc non confirmées).
            for k in merged.indices {
                let lo = k > 0 ? merged[k - 1].last : -1
                let hi = k < merged.count - 1 ? merged[k + 1].first : s.count
                if let f = reads.first(where: { $0.0 > lo && $0.0 < merged[k].first && $0.1 == merged[k].date }) { merged[k].first = f.0 }
                if let l = reads.last(where: { $0.0 < hi && $0.0 > merged[k].last && $0.1 == merged[k].date }) { merged[k].last = l.0 }
            }
            if merged.count > 1 {
                for k in 1..<merged.count {
                    let a = merged[k - 1].last, b = merged[k].first
                    let strong = merged[k - 1].count >= 3 && merged[k].count >= 3
                    // Long passage sans date entre les deux : la coupure exacte est incertaine.
                    let gap = s[b].t - s[a].t
                    var reason = "La date incrustée passe du \(Timecode.frenchDate(merged[k - 1].date)) au \(Timecode.frenchDate(merged[k].date))"
                    if gap > 180 { reason += " — aucune date lisible entre \(Timecode.format(s[a].t)) et \(Timecode.format(s[b].t)), coupure à vérifier" }
                    bounds.append(Bound(t: bestCut(a, b, s, diff, black), conf: (strong ? 0.9 : 0.6) - (gap > 180 ? 0.2 : 0),
                                        reason: reason))
                }
            }
        }

        // 2. Changements de décor nets, loin des frontières existantes.
        func farEnough(_ t: Double) -> Bool {
            t - from >= p.minSegment && to - t >= p.minSegment && bounds.allSatisfy { abs($0.t - t) >= p.minSegment }
        }
        var scored: [(t: Double, score: Float)] = []
        for c in cuts {
            let t = s[c].t - 0.5
            guard farEnough(t) else { continue }
            let before = s.indices.filter { s[$0].t >= t - p.window && s[$0].t < t && !black[$0] }
            let after = s.indices.filter { s[$0].t >= t && s[$0].t < t + p.window && !black[$0] }
            guard before.count >= 5, after.count >= 5 else { continue }
            var score = l1(mean(before.map { H[$0] }), mean(after.map { H[$0] }))
            if (max(0, c - 3)..<c).contains(where: { black[$0] }) { score += 0.3 }
            // Même date lue juste avant et juste après : c'est sans doute la même scène, on exige bien plus.
            let dBefore = s[..<c].last(where: { $0.date != nil && $0.t >= t - 90 })?.date
            let dAfter = s[c...].first(where: { $0.date != nil && $0.t <= t + 90 })?.date
            if let dBefore, dBefore == dAfter { score -= 0.5 }
            scored.append((t, score))
        }
        for (t, score) in scored.sorted(by: { $0.score > $1.score }) where score > p.contextThreshold && farEnough(t) {
            bounds.append(Bound(t: t, conf: Double(min(0.75, 0.35 + (score - p.contextThreshold))), reason: "Changement net de décor ou de lumière"))
        }

        // 3. Construction des séquences.
        bounds.sort { $0.t < $1.t }
        var edges: [Bound] = [Bound(t: from, conf: 1, reason: "Début")] + bounds + [Bound(t: to, conf: 1, reason: "Fin")]
        // Fusionne les morceaux trop courts (< 20 s) avec le précédent.
        var k = 1
        while k < edges.count - 1 {
            if edges[k + 1].t - edges[k].t < 20 || edges[k].t - edges[k - 1].t < 20 { edges.remove(at: k) } else { k += 1 }
        }

        var out: [Segment] = []
        for k in 0..<(edges.count - 1) {
            let a = edges[k].t, b = edges[k + 1].t
            let inside = s.filter { $0.t >= a && $0.t < b }
            var counts: [String: Int] = [:]
            for x in inside { if let d = x.date { counts[d, default: 0] += 1 } }
            let date = counts.filter { $0.value >= 2 }.max { $0.value < $1.value }?.key
            let emptyCount = inside.filter { $0.luma < 0.06 || ($0.hist.max() ?? 0) > 0.85 }.count
            let isEmpty = !inside.isEmpty && Double(emptyCount) / Double(inside.count) > 0.8
            out.append(Segment(start: a, end: b,
                               title: isEmpty ? "Passage vide (noir ou neige)" : "Séquence \(out.count + 1)",
                               date: isEmpty ? nil : date,
                               confidence: min(edges[k].conf, edges[k + 1].conf),
                               reason: edges[k].reason,
                               isEmpty: isEmpty,
                               thumb: bestThumb(inside)))
        }
        return out
    }

    /// Meilleur point de coupure entre deux échantillons : sortie d'un noir, sinon le plan le plus net.
    private static func bestCut(_ a: Int, _ b: Int, _ s: [Sample], _ diff: [Float], _ black: [Bool]) -> Double {
        guard b > a + 1 else { return s[b].t - 0.5 }
        var best = b, bestScore: Float = -1
        for i in (a + 1)...b {
            let score = diff[i] + ((i > 0 && black[i - 1] && !black[i]) ? 1 : 0)
            if score > bestScore { bestScore = score; best = i }
        }
        return s[best].t - 0.5
    }

    /// Image représentative : bien exposée et riche en couleurs (entropie de l'histogramme), hors bords.
    static func bestThumb(_ inside: [Sample]) -> Double? {
        guard inside.count > 4 else { return inside.first?.t }
        let core = inside[(inside.count / 10)..<(inside.count - inside.count / 10)]
        var best: Double?
        var bestScore: Float = -1
        for x in core where x.luma > 0.2 && x.luma < 0.8 {
            var e: Float = 0
            for v in x.hist where v > 0 { e -= v * log2(v) }
            if e > bestScore { bestScore = e; best = x.t }
        }
        return best ?? inside[inside.count / 2].t
    }

    /// Différence entre l'image i et la précédente (couleurs + luminosité).
    private static func diffAt(_ i: Int, _ s: [Sample], _ H: [[Float]]) -> Float {
        let dl: Float = abs(s[i].luma - s[i - 1].luma)
        let dh: Float = l1(H[i], H[i - 1])
        return dh + 2 * dl
    }

    private static func mean(_ hs: [[Float]]) -> [Float] {
        guard let first = hs.first else { return [] }
        var m = [Float](repeating: 0, count: first.count)
        for h in hs { for i in 0..<m.count { m[i] += h[i] } }
        return m.map { $0 / Float(hs.count) }
    }
}
