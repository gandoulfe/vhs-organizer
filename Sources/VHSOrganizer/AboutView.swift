import AppKit
import SwiftUI

/// Fenêtre d'aide : notice d'utilisation, à propos, mentions légales.
enum AideOnglet: String, CaseIterable, Identifiable {
    case notice = "Notice d'utilisation"
    case apropos = "À propos"
    case mentions = "Mentions légales"
    var id: String { rawValue }
}

struct AboutView: View {
    @AppStorage("aideOnglet") private var onglet: String = AideOnglet.notice.rawValue

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("VHS Organizer").font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("Découper et nommer vos cassettes familiales").foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Picker("", selection: $onglet) {
                    ForEach(AideOnglet.allCases) { Text(L($0.rawValue)).tag($0.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch AideOnglet(rawValue: onglet) ?? .notice {
                        case .notice: notice
                        case .apropos: apropos
                        case .mentions: mentions
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 20)
                }
            }
            .padding(24)
        }
        .frame(minWidth: 620, minHeight: 560)
        .preferredColorScheme(.dark)
    }

    // MARK: - Notice

    private var notice: some View {
        VStack(alignment: .leading, spacing: 16) {
            Etape(n: 1, titre: "Ajouter des cassettes", icone: "plus.circle.fill",
                  texte: "Glissez des vidéos ou un dossier entier dans la fenêtre, ou cliquez sur « + » (⌘O). MP4, MOV et M4V s'ouvrent directement ; AVI, MPG, MKV, VOB… sont d'abord convertis en une copie de travail (FFmpeg nécessaire). Pour les vidéos du NAS, ouvrez d'abord le partage dans le Finder.")
            Etape(n: 2, titre: "Analyser", icone: "wand.and.stars",
                  texte: "Cliquez sur « Analyser » (environ 2 minutes pour 2 heures de vidéo). « Analyser N cassette(s) » en bas à gauche les traite toutes à la suite ; la pause est possible à tout moment. Une cassette déjà analysée n'est jamais relue.")
            Etape(n: 3, titre: "Lire la proposition", icone: "rectangle.split.3x1.fill",
                  texte: "Chaque bloc coloré de la frise est une séquence ; les traits fins au-dessus sont les changements de plan. L'étiquette indique la fiabilité de la découpe : « sûre » (la date incrustée change), « probable », « à vérifier ». La raison est affichée en haut de l'éditeur.")
            Etape(n: 4, titre: "Corriger la découpe", icone: "scissors",
                  texte: "Sélectionnez une séquence, placez la tête de lecture (au besoin image par image), puis : début ici, fin ici, couper, fusionner. Donnez un titre, une description, vérifiez la date. Validez ce que vous gardez, refusez le reste (un refus se rétablit à tout moment). « Réanalyser cette partie plus finement » cherche d'autres coupures dans une séquence ; « Recalculer » refait toute la découpe.")
            Etape(n: 5, titre: "Recaler le son (si besoin)", icone: "waveform",
                  texte: "Si le son est en avance ou en retard, repérez un bruit net (mains qui claquent, porte, objet posé) et calez-le sur l'image : faites glisser la vague sous le lecteur, ou utilisez ‹‹ ‹ › ›› (10 images ou 1 image). Chaque réglage pose un repère à cet endroit ; ✓ pose un repère « bien calé » sans rien changer. Si le décalage grandit au fil de la cassette, posez plusieurs repères (début, milieu, fin) : l'app ajuste le son entre eux. Le menu des repères permet d'y aller ou de les supprimer.")
            Etape(n: 6, titre: "Retoucher l'image et le son", icone: "wand.and.rays",
                  texte: "Bouton « Retouche » : réglages en direct pour la séquence sélectionnée (bruit, netteté, luminosité, contraste, couleurs, dominantes, recalage des couleurs qui bavent, bande de parasites du bas). « Avant / après » montre un rideau de comparaison. « Auto » analyse la séquence et propose des réglages ; « Auto pour toutes » le fait pour chaque séquence. « Appliquer à toutes les séquences » copie le réglage partout. Côté son : souffle, ronflement 50 Hz, craquements, volume égalisé, avec « Écouter 10 s corrigées ». Une baguette ✨ dans la liste signale une séquence retouchée.")
            Etape(n: 7, titre: "Exporter", icone: "square.and.arrow.up.fill",
                  texte: "Bouton « Exporter » en haut à droite : toutes les séquences validées, ou seulement la sélection. Par défaut, sans réencodage (qualité d'origine, coupe à ±0,5 s) ; cochez « Couper à l'image près » pour une coupe exacte. Une séquence dont l'image est retouchée est réencodée. Titre, description, date et cassette d'origine sont écrits dans chaque MP4 ; une miniature JPG et une fiche JSON peuvent être ajoutées.")

            Divider().padding(.vertical, 4)
            Text("Raccourcis clavier").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                raccourci("← →", "image précédente / suivante")
                raccourci("⇧← ⇧→", "une seconde en arrière / en avant")
                raccourci("Espace", "lecture / pause")
                raccourci("I  ·  O", "début ici  ·  fin ici")
                raccourci("C", "couper la séquence à la tête de lecture")
                raccourci("M", "fusionner avec la séquence suivante")
                raccourci("V  ·  R", "valider  ·  refuser ou rétablir")
                raccourci("⌘Z  ·  ⇧⌘Z", "annuler  ·  rétablir (découpe, retouche « pour toutes », recalcul)")
                raccourci("⌘O", "ajouter des vidéos")
                raccourci("⌘?", "ouvrir cette notice")
            }
            Text("Les raccourcis sont inactifs pendant la saisie d'un titre ou d'une description.")
                .font(.caption).foregroundStyle(.secondary)

            Divider().padding(.vertical, 4)
            Text("Bon à savoir").font(.headline)
            Puce("Tout est enregistré automatiquement, à chaque modification : découpe, titres, repères de son, retouches. Rien à sauvegarder.")
            Puce("Les vidéos d'origine ne sont jamais modifiées : l'app ne fait que les lire.")
            Puce("Les exports vont dans un sous-dossier au nom de la cassette, dans le dossier que vous choisissez. La date du fichier est réglée sur celle de la séquence, pour que la galerie photo la range au bon jour.")
            Puce("Une date n'est jamais inventée : sans date lisible à l'écran, la séquence est « Date inconnue ».")
            Puce("FFmpeg (facultatif, à installer à part) permet d'ouvrir les AVI, MPG, MKV… et d'appliquer à l'export la retouche, le son recalé et les infos du fichier. Sans lui, l'export fonctionne mais sans ces ajouts ; la fenêtre d'export le signale.")
            Puce("Clic droit sur une cassette : analyser de nouveau, afficher dans le Finder, retirer de la liste. Retirer une cassette efface aussi sa copie de travail éventuelle ; la vidéo d'origine reste intacte.")
            Puce("Les analyses sont conservées sur ce Mac, dans Bibliothèque › Application Support › VHS Organizer ; les copies de travail dans Bibliothèque › Caches › VHS Organizer (nettoyées automatiquement).")
        }
    }

    private func raccourci(_ k: String, _ d: String) -> some View {
        GridRow {
            Text(L(k)).font(.system(.body, design: .monospaced).weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            Text(L(d)).foregroundStyle(.secondary)
        }
    }

    // MARK: - À propos

    private var apropos: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Dédicace.
            VStack(spacing: 10) {
                Image(systemName: "video.fill").font(.title2).foregroundStyle(.white.opacity(0.7))
                Text("À la mémoire de mon papa, Sarkis,")
                    .font(.system(size: 20, weight: .medium, design: .serif))
                Text("qui nous a filmés tout au long de notre enfance.\nGrâce à lui, ces souvenirs existent.")
                    .font(.system(size: 16, design: .serif)).italic()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.15)))
            .padding(.bottom, 6)

            Text(LF("Version %@", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"))
                .font(.headline)
            Text("VHS Organizer analyse les vidéos de cassettes VHS numérisées, repère les différents événements qu'elles contiennent (en s'appuyant notamment sur la date incrustée par le caméscope), puis vous aide à les découper en vidéos indépendantes, datées et nommées.")
            Text("Fonctionnement").font(.headline).padding(.top, 6)
            Puce("Tout se passe sur ce Mac : aucune vidéo, image ni information n'est envoyée sur Internet.")
            Puce("L'analyse lit une image par seconde, mesure les couleurs et la lumière, et lit la date affichée à l'écran grâce à la reconnaissance de texte de macOS.")
            Puce("Un changement de plan n'est pas un changement d'événement : une séquence n'est coupée que sur un changement de date ou de décor net.")
            Text("Technologies").font(.headline).padding(.top, 6)
            Puce("SwiftUI, AVFoundation et Vision (Apple) pour l'interface, la lecture vidéo et la lecture de la date.")
            Puce("FFmpeg pour l'export, s'il est installé sur le Mac ; sinon, AVFoundation.")
            // Soutien facultatif.
            VStack(spacing: 10) {
                Text("L'app vous a rendu service ?").font(.headline)
                Text("Elle est gratuite et le restera. Si vous voulez dire merci :")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Link(destination: URL(string: "https://paypal.me/DavidNazar/3EUR")!) {
                        Label("Offrir un café", systemImage: "cup.and.saucer.fill")
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    }
                    Link(destination: URL(string: "https://paypal.me/DavidNazar/5EUR")!) {
                        Label("Offrir une bière", systemImage: "mug.fill")
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(LinearGradient(colors: [Color(red: 0.98, green: 0.45, blue: 0.45), Color(red: 0.72, green: 0.3, blue: 0.95)], startPoint: .leading, endPoint: .trailing)))
                    }
                }
                .buttonStyle(.plain).foregroundStyle(.white)
                Text("Paiement sur PayPal, montant libre.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.05)))
            .padding(.top, 10)
            // Contact.
            VStack(spacing: 10) {
                Text("Une question, un souci, une idée ?").font(.headline)
                Text("Écrivez-moi sur GitHub (compte gratuit). Les messages sont publics : n'y joignez pas d'images de famille.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    contactLink("Signaler un problème", "ladybug.fill", "https://github.com/gandoulfe/vhs-organizer/issues/new?template=1-probleme.yml")
                    contactLink("Proposer une idée", "lightbulb.fill", "https://github.com/gandoulfe/vhs-organizer/issues/new?template=2-idee.yml")
                    contactLink("Poser une question", "bubble.left.fill", "https://github.com/gandoulfe/vhs-organizer/issues/new?template=3-question.yml")
                }
                .buttonStyle(.plain).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.05)))
        }
    }

    private func contactLink(_ title: String, _ icon: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            Label(L(title), systemImage: icon).font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(.white.opacity(0.12)))
        }
    }

    // MARK: - Mentions légales

    private var mentions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Éditeur").font(.headline)
            Text("Logiciel libre et gratuit (licence MIT), publié sur GitHub : github.com/gandoulfe/vhs-organizer. Contact : par un message sur GitHub. Les dons par PayPal sont facultatifs et ne donnent droit à aucune contrepartie.")
            Text("Données personnelles").font(.headline).padding(.top, 6)
            Puce("Aucune donnée n'est collectée, transmise ou partagée. L'app ne crée aucun compte et ne contient aucun outil de mesure d'audience.")
            Puce("Les vidéos restent là où elles sont. Les analyses (mesures d'images, dates lues, découpage) sont stockées uniquement sur ce Mac et peuvent être supprimées à tout moment.")
            Puce("L'app ne reconnaît pas l'identité des personnes filmées.")
            Text("Responsabilité").font(.headline).padding(.top, 6)
            Text("Le logiciel est fourni « tel quel », sans garantie. Les vidéos d'origine ne sont jamais modifiées ; il est néanmoins recommandé de conserver une sauvegarde de vos archives.")
            Text("Composants tiers").font(.headline).padding(.top, 6)
            Puce("FFmpeg — projet FFmpeg (ffmpeg.org), sous licence LGPL ou GPL selon sa compilation. Il n'est pas inclus dans l'app : il est utilisé s'il est déjà installé sur le Mac.")
            Puce("Frameworks Apple (SwiftUI, AVFoundation, AVKit, Vision), fournis avec macOS.")
            Text("Marques").font(.headline).padding(.top, 6)
            Text("Apple, macOS et QuickTime sont des marques d'Apple Inc. VHS est une marque de ses détenteurs respectifs. Leur mention ne signifie aucune affiliation.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct Etape: View {
    let n: Int
    let titre: String
    let icone: String
    let texte: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(Theme.accent).frame(width: 38, height: 38)
                Image(systemName: icone).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(n). " + L(titre)).font(.headline)
                Text(L(texte)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct Puce: View {
    let texte: String
    init(_ t: String) { texte = t }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Theme.coral).frame(width: 6, height: 6)
            Text(L(texte)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Ouvre la fenêtre d'aide sur un onglet donné.
struct AideLink: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Menu {
            ForEach(AideOnglet.allCases) { o in
                Button(L(o.rawValue)) { ouvrirAide(o, openWindow) }
            }
        } label: {
            Label("Aide et à propos", systemImage: "questionmark.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(.secondary)
    }
}

@MainActor
func ouvrirAide(_ o: AideOnglet, _ openWindow: OpenWindowAction) {
    UserDefaults.standard.set(o.rawValue, forKey: "aideOnglet")
    openWindow(id: "aide")
    NSApp.activate(ignoringOtherApps: true)
}

struct AideCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("À propos de VHS Organizer") { ouvrirAide(.apropos, openWindow) }
        }
        CommandGroup(replacing: .help) {
            Button("Notice d'utilisation") { ouvrirAide(.notice, openWindow) }.keyboardShortcut("?", modifiers: .command)
            Button("Mentions légales") { ouvrirAide(.mentions, openWindow) }
        }
    }
}
