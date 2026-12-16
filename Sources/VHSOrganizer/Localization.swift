import Foundation

/// Traduction d'une chaîne (clé = texte français d'origine). Sans traduction, le français est rendu tel quel.
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

/// Langue effective de l'interface (celle des traductions choisies par macOS), pour les nombres et les dates.
let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "fr")

/// Page du site dans la langue de l'app (le français est à la racine).
func siteURL(_ anchor: String = "") -> URL {
    let l = Bundle.main.preferredLocalizations.first ?? "fr"
    let path = ["en", "es", "it", "de"].contains(l) ? l + "/" : ""
    return URL(string: "https://gandoulfe.github.io/vhs-organizer/" + path + anchor)!
}

/// Traduction d'une chaîne avec paramètres (%@, %d, %.2f…).
func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: appLocale, arguments: args)
}

/// Les titres et raisons générés automatiquement sont enregistrés en français (données stables) :
/// on les traduit seulement à l'affichage.
enum Disp {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let seqRe = re(#"^Séquence (\d+)$"#)
    private static let suiteRe = re(#"^(.*?)((?: \(suite\))+)$"#)
    private static let partRe = re(#"^(.*) — partie (\d+)$"#)
    private static let dateRe = re(#"^La date incrustée passe du (.+?) au (.+?)(?: — aucune date lisible entre (\S+) et (\S+), coupure à vérifier)?$"#)

    private static func groups(_ r: NSRegularExpression, _ s: String) -> [String?]? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }

    /// Titre d'une séquence tel qu'affiché.
    static func title(_ t: String) -> String {
        if let g = groups(suiteRe, t), let base = g[1], let suites = g[2], !base.isEmpty {
            let n = suites.components(separatedBy: " (suite)").count - 1
            return title(base) + String(repeating: L(" (suite)"), count: n)
        }
        if let g = groups(partRe, t), let base = g[1], let k = g[2] { return title(base) + LF(" — partie %@", k) }
        if let g = groups(seqRe, t), let n = g[1] { return LF("Séquence %@", n) }
        switch t {
        case "Passage vide (noir ou neige)", "Passage hors séquence": return L(t)
        default: return t
        }
    }

    /// Raison d'une coupure telle qu'affichée.
    static func reason(_ r: String) -> String {
        if let g = groups(dateRe, r), let a = g[1], let b = g[2] {
            var out = LF("La date incrustée passe du %@ au %@", date(a), date(b))
            if let x = g[3], let y = g[4] { out += LF(" — aucune date lisible entre %@ et %@, coupure à vérifier", x, y) }
            return out
        }
        return L(r)
    }

    /// Date écrite en français dans une raison (« 11 août 1990 ») → format local.
    private static func date(_ fr: String) -> String {
        if fr == "Date inconnue" { return L(fr) }
        let p = DateFormatter()
        p.locale = Locale(identifier: "fr_FR"); p.timeZone = TimeZone(identifier: "UTC"); p.dateStyle = .long
        guard let d = p.date(from: fr) else { return fr }
        return Timecode.displayFormatter.string(from: d)
    }
}
