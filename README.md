<p align="center"><img src="docs/icon.png" width="140" alt="Icône VHS Organizer"></p>

<h1 align="center">VHS Organizer</h1>

<p align="center"><b>Vos cassettes VHS numérisées, découpées, datées et restaurées — sur votre Mac, sans rien envoyer sur Internet.</b></p>

<p align="center"><a href="https://gandoulfe.github.io/vhs-organizer/">Page de présentation</a> · <a href="../../releases/latest">Télécharger</a></p>

---

> **English** — VHS Organizer is a free, open-source Mac app that splits digitized VHS tapes into separate memories, reads the camcorder date stamp, re-syncs drifting sound, enhances the picture and exports dated MP4s. 100% offline. **[Website & download](https://gandoulfe.github.io/vhs-organizer/en/)** · Also in [Español](https://gandoulfe.github.io/vhs-organizer/es/), [Italiano](https://gandoulfe.github.io/vhs-organizer/it/), [Deutsch](https://gandoulfe.github.io/vhs-organizer/de/).


Une cassette de famille numérisée, c'est souvent 2 heures d'un seul fichier : un anniversaire, des vacances, un bout d'émission de télé, une autre fête… VHS Organizer repère les différents événements, vous laisse corriger la découpe, puis exporte chaque événement en vidéo indépendante, nommée et datée.

## Ce que fait l'app

- **Découpe intelligente** : lit la date incrustée par le caméscope (« 11/ 8/90 ») et les changements de décor ; un simple changement de plan n'est pas un nouvel événement.
- **Montage précis** : navigation image par image (← →), début / fin / couper / fusionner au clavier (I, O, C, M), annuler / rétablir (⌘Z).
- **Synchronisation du son** : vague sonore à faire glisser pour caler un bruit net sur l'image ; plusieurs repères corrigent un son qui « glisse » au fil de la cassette.
- **Retouche en direct** : bruit, netteté, luminosité, contraste, couleurs, dominantes, couleurs qui bavent, bande de parasites du bas ; rideau avant / après ; préréglages.
- **Correction automatique** : analyse de chaque séquence (image et son) et proposition de réglages modérés.
- **Son** : souffle, ronflement 50 Hz, craquements, volume égalisé, avec écoute rapide de 10 s.
- **Export propre** : un MP4 par séquence, sans réencodage quand c'est possible ; titre, description, date et cassette d'origine écrits dans le fichier ; date du fichier réglée pour les galeries photo.
- **Formats** : MP4, MOV, M4V, et AVI / MPG / MKV… (copie de travail automatique).
- **100 % local** : aucune donnée envoyée, aucun compte. La vidéo d'origine n'est jamais modifiée.

## Installation (sans Terminal)

Configuration : Mac à puce Apple (M1 ou plus récent), macOS 14 Sonoma ou plus récent.

1. **[Télécharger VHS Organizer](https://github.com/gandoulfe/vhs-organizer/releases/latest/download/VHS-Organizer.zip)** puis double-cliquez sur le fichier `.zip`.
2. Glissez **VHS Organizer** dans le dossier Applications.
3. Premier lancement : macOS bloque l'app (elle n'est pas vendue sur l'App Store). Ouvrez **Réglages Système → Confidentialité et sécurité**, puis cliquez **Ouvrir quand même**.

Facultatif : FFmpeg ajoute l'ouverture des AVI / MPG / MKV, la coupe à l'image près, et applique à l'export la retouche, le son recalé et les infos du fichier (`brew install ffmpeg`). L'app fonctionne sans.

## Compiler depuis le code

Les Command Line Tools d'Apple suffisent (Xcode n'est pas nécessaire) :

```bash
xcode-select --install
```

```bash
./build_app.sh
```

L'app est créée dans `build/VHS Organizer.app`.

## Comment ça marche

| Étape | Technique |
|---|---|
| Analyse | 1 image par seconde : histogramme de couleurs et luminosité (changements de plan), reconnaissance de texte de macOS (Vision) pour la date incrustée |
| Découpe | séquences regroupées par date lue, puis par changement net de décor ; passages vides repérés |
| Lecture | AVFoundation / AVKit ; retouche en direct avec Core Image |
| Export | FFmpeg (copie sans réencodage, ou HEVC matériel Apple), sinon AVFoundation |

## Contact

Une question, un souci, une idée ? [Écrivez-moi sur GitHub](https://github.com/gandoulfe/vhs-organizer/issues/new/choose) : 🐞 [signaler un problème](https://github.com/gandoulfe/vhs-organizer/issues/new?template=1-probleme.yml) · 💡 [proposer une idée](https://github.com/gandoulfe/vhs-organizer/issues/new?template=2-idee.yml) · 💬 [poser une question](https://github.com/gandoulfe/vhs-organizer/issues/new?template=3-question.yml).

## Soutenir

L'app est gratuite et le restera. Pour dire merci : [☕ offrir un café](https://paypal.me/DavidNazar/3EUR) ou [🍺 une bière](https://paypal.me/DavidNazar/5EUR) (PayPal, montant libre).

## Dédicace

*À la mémoire de mon papa, Sarkis, qui nous a filmés tout au long de notre enfance. Grâce à lui, ces souvenirs existent.*

## Licence

MIT — voir [LICENSE](LICENSE). FFmpeg n'est pas inclus : il est utilisé s'il est installé sur le Mac.
