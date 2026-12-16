# Page « Mentions légales & à propos » dans chaque langue.
GH = 'https://github.com/gandoulfe/vhs-organizer'
ISSUES = GH + '/issues/new/choose'
LIC = GH + '/blob/main/LICENSE'
PRIV = 'https://docs.github.com/{l}/site-policy/privacy-policies/github-general-privacy-statement'
HOST = 'GitHub Pages — GitHub, Inc., 88 Colin P. Kelly Jr. Street, San Francisco, CA 94107, {c} — <a href="https://github.com">github.com</a>.'

LEGAL = {
'fr': dict(
  title='Mentions légales & à propos', back='← Retour à l\'accueil',
  desc="Éditeur, hébergement, données personnelles et licences de VHS Organizer, l'app Mac gratuite pour ranger vos cassettes VHS.",
  cards=[
   ('À propos du projet', "<p>VHS Organizer est né d'un besoin simple : ranger des dizaines d'heures de cassettes de famille numérisées. L'app repère les événements, lit la date incrustée par le caméscope, aide à recaler le son et à raviver l'image, puis exporte une vidéo par souvenir.</p>\n  <p>C'est un projet personnel, gratuit et open source, dédié à la mémoire de Sarkis, qui a filmé toute notre enfance.</p>"),
   ('Éditeur du site', f'<p>David Nazar, particulier, à titre non professionnel.<br>\n  Contact : par <a href="{ISSUES}">un message sur GitHub</a> (problème, idée ou question).</p>'),
   ('Hébergement', '<p>' + HOST.format(c='États-Unis') + '</p>'),
   ('Données personnelles et cookies', f'''<ul>
    <li>Ce site ne dépose aucun cookie et n'utilise aucun outil de mesure d'audience ni de publicité. Seul votre choix de langue est mémorisé dans votre navigateur.</li>
    <li>L'hébergeur peut enregistrer des données techniques de connexion (adresse IP, par exemple) pour la sécurité du service : voir la <a href="{PRIV.format(l='fr')}">déclaration de confidentialité de GitHub</a>.</li>
    <li>Les dons éventuels sont traités entièrement par PayPal, selon ses propres conditions. Aucune donnée de paiement ne transite par ce site.</li>
    <li>L'application elle-même fonctionne hors ligne : aucune vidéo, image ou information n'est envoyée sur Internet.</li>
  </ul>'''),
   ('Propriété intellectuelle et licences', f'''<ul>
    <li>Le code de VHS Organizer et ce site sont publiés sous <a href="{LIC}">licence MIT</a>.</li>
    <li>FFmpeg n'est pas inclus : il est utilisé s'il est installé sur le Mac, et reste la propriété de ses auteurs.</li>
    <li>Apple, Mac et macOS sont des marques d'Apple Inc. PayPal est une marque de PayPal, Inc. VHS est une marque de JVC Kenwood.</li>
  </ul>'''),
   ('Responsabilité', "<p>L'application est fournie gratuitement, « en l'état », sans garantie. Elle ne modifie jamais les vidéos d'origine ; il reste conseillé de conserver une sauvegarde de vos fichiers. Les dons sont facultatifs et ne donnent droit à aucune contrepartie.</p>"),
  ]),
'en': dict(
  title='Legal notice & about', back='← Back to home',
  desc='Publisher, hosting, privacy and licenses of VHS Organizer, the free Mac app to organize your VHS tapes.',
  cards=[
   ('About the project', '<p>VHS Organizer was born from a simple need: organizing dozens of hours of digitized family tapes. The app finds the events, reads the camcorder date stamp, helps re-sync the sound and revive the picture, then exports one video per memory.</p>\n  <p>It is a personal, free and open-source project, dedicated to the memory of Sarkis, who filmed our whole childhood.</p>'),
   ('Publisher', f'<p>David Nazar, private individual, non-commercial.<br>\n  Contact: <a href="{ISSUES}">a message on GitHub</a> (problem, idea or question).</p>'),
   ('Hosting', '<p>' + HOST.format(c='USA') + '</p>'),
   ('Privacy and cookies', f'''<ul>
    <li>This site sets no cookies and uses no analytics or advertising. Only your language choice is remembered in your browser.</li>
    <li>The host may log technical connection data (such as IP addresses) for security: see the <a href="{PRIV.format(l='en')}">GitHub Privacy Statement</a>.</li>
    <li>Donations, if any, are handled entirely by PayPal under its own terms. No payment data passes through this site.</li>
    <li>The app itself works offline: no video, picture or information is sent over the Internet.</li>
  </ul>'''),
   ('Intellectual property and licenses', f'''<ul>
    <li>The VHS Organizer code and this site are released under the <a href="{LIC}">MIT license</a>.</li>
    <li>FFmpeg is not included: it is used if installed on the Mac, and remains the property of its authors.</li>
    <li>Apple, Mac and macOS are trademarks of Apple Inc. PayPal is a trademark of PayPal, Inc. VHS is a trademark of JVC Kenwood.</li>
  </ul>'''),
   ('Liability', '<p>The app is provided free of charge, “as is”, without warranty. It never modifies your original videos; keeping a backup of your files is still recommended. Donations are optional and give no entitlement to anything in return.</p>'),
  ]),
'es': dict(
  title='Aviso legal y acerca de', back='← Volver al inicio',
  desc='Editor, alojamiento, privacidad y licencias de VHS Organizer, la app gratuita para Mac que ordena tus cintas VHS.',
  cards=[
   ('Acerca del proyecto', '<p>VHS Organizer nació de una necesidad sencilla: ordenar decenas de horas de cintas familiares digitalizadas. La app detecta los momentos, lee la fecha grabada por la videocámara, ayuda a sincronizar el sonido y a recuperar la imagen, y exporta un vídeo por recuerdo.</p>\n  <p>Es un proyecto personal, gratuito y de código abierto, dedicado a la memoria de Sarkis, que filmó toda nuestra infancia.</p>'),
   ('Editor del sitio', f'<p>David Nazar, particular, sin fines comerciales.<br>\n  Contacto: <a href="{ISSUES}">un mensaje en GitHub</a> (problema, idea o pregunta).</p>'),
   ('Alojamiento', '<p>' + HOST.format(c='Estados Unidos') + '</p>'),
   ('Datos personales y cookies', f'''<ul>
    <li>Este sitio no usa cookies, estadísticas ni publicidad. Solo se recuerda en tu navegador el idioma que elijas.</li>
    <li>El proveedor de alojamiento puede registrar datos técnicos de conexión (como la dirección IP) por seguridad: consulta la <a href="{PRIV.format(l='es')}">declaración de privacidad de GitHub</a>.</li>
    <li>Las donaciones, si las hay, las gestiona por completo PayPal según sus propias condiciones. Ningún dato de pago pasa por este sitio.</li>
    <li>La app funciona sin conexión: ningún vídeo, imagen o dato se envía a Internet.</li>
  </ul>'''),
   ('Propiedad intelectual y licencias', f'''<ul>
    <li>El código de VHS Organizer y este sitio se publican bajo <a href="{LIC}">licencia MIT</a>.</li>
    <li>FFmpeg no está incluido: se usa si está instalado en el Mac y pertenece a sus autores.</li>
    <li>Apple, Mac y macOS son marcas de Apple Inc. PayPal es una marca de PayPal, Inc. VHS es una marca de JVC Kenwood.</li>
  </ul>'''),
   ('Responsabilidad', '<p>La app se ofrece gratis, «tal cual», sin garantía. Nunca modifica los vídeos originales; aun así, se recomienda guardar una copia de seguridad. Las donaciones son voluntarias y no dan derecho a ninguna contrapartida.</p>'),
  ]),
'it': dict(
  title='Note legali e informazioni', back='← Torna alla home',
  desc="Editore, hosting, privacy e licenze di VHS Organizer, l'app gratuita per Mac che mette in ordine le tue cassette VHS.",
  cards=[
   ('Il progetto', "<p>VHS Organizer nasce da un'esigenza semplice: mettere in ordine decine di ore di cassette di famiglia digitalizzate. L'app individua gli eventi, legge la data impressa dalla videocamera, aiuta a risincronizzare l'audio e a ravvivare l'immagine, poi esporta un video per ogni ricordo.</p>\n  <p>È un progetto personale, gratuito e open source, dedicato alla memoria di Sarkis, che ha filmato tutta la nostra infanzia.</p>"),
   ('Editore del sito', f'<p>David Nazar, privato, a titolo non professionale.<br>\n  Contatti: <a href="{ISSUES}">un messaggio su GitHub</a> (problema, idea o domanda).</p>'),
   ('Hosting', '<p>' + HOST.format(c='Stati Uniti') + '</p>'),
   ('Dati personali e cookie', f'''<ul>
    <li>Questo sito non usa cookie, statistiche né pubblicità. Nel browser viene ricordata solo la lingua scelta.</li>
    <li>Il fornitore di hosting può registrare dati tecnici di connessione (ad esempio l'indirizzo IP) per la sicurezza: vedi l'<a href="{PRIV.format(l='en')}">informativa sulla privacy di GitHub</a>.</li>
    <li>Le eventuali donazioni sono gestite interamente da PayPal secondo le sue condizioni. Nessun dato di pagamento passa da questo sito.</li>
    <li>L'app funziona offline: nessun video, immagine o informazione viene inviato su Internet.</li>
  </ul>'''),
   ('Proprietà intellettuale e licenze', f'''<ul>
    <li>Il codice di VHS Organizer e questo sito sono pubblicati con <a href="{LIC}">licenza MIT</a>.</li>
    <li>FFmpeg non è incluso: viene usato se installato sul Mac e resta proprietà dei suoi autori.</li>
    <li>Apple, Mac e macOS sono marchi di Apple Inc. PayPal è un marchio di PayPal, Inc. VHS è un marchio di JVC Kenwood.</li>
  </ul>'''),
   ('Responsabilità', "<p>L'app è fornita gratuitamente, «così com'è», senza garanzia. Non modifica mai i video originali; è comunque consigliato conservare un backup dei file. Le donazioni sono facoltative e non danno diritto ad alcuna controprestazione.</p>"),
  ]),
'de': dict(
  title='Impressum & Über', back='← Zurück zur Startseite',
  desc='Herausgeber, Hosting, Datenschutz und Lizenzen von VHS Organizer, der kostenlosen Mac-App zum Sortieren Ihrer VHS-Kassetten.',
  cards=[
   ('Über das Projekt', '<p>VHS Organizer entstand aus einem einfachen Bedürfnis: Dutzende Stunden digitalisierter Familienkassetten zu ordnen. Die App erkennt Ereignisse, liest das eingeblendete Camcorder-Datum, hilft beim Synchronisieren des Tons und beim Auffrischen des Bildes und exportiert ein Video pro Erinnerung.</p>\n  <p>Ein persönliches, kostenloses Open-Source-Projekt, gewidmet dem Andenken an Sarkis, der unsere ganze Kindheit gefilmt hat.</p>'),
   ('Herausgeber', f'<p>David Nazar, Privatperson, nicht gewerblich.<br>\n  Kontakt: <a href="{ISSUES}">eine Nachricht auf GitHub</a> (Problem, Idee oder Frage).</p>'),
   ('Hosting', '<p>' + HOST.format(c='USA') + '</p>'),
   ('Datenschutz und Cookies', f'''<ul>
    <li>Diese Website setzt keine Cookies und nutzt weder Statistik- noch Werbedienste. Nur Ihre Sprachwahl wird in Ihrem Browser gespeichert.</li>
    <li>Der Hoster kann technische Verbindungsdaten (z. B. IP-Adressen) zur Sicherheit protokollieren: siehe die <a href="{PRIV.format(l='de')}">Datenschutzerklärung von GitHub</a>.</li>
    <li>Etwaige Spenden werden vollständig von PayPal nach dessen eigenen Bedingungen abgewickelt. Über diese Website laufen keine Zahlungsdaten.</li>
    <li>Die App selbst arbeitet offline: Es werden keine Videos, Bilder oder Informationen ins Internet gesendet.</li>
  </ul>'''),
   ('Urheberrecht und Lizenzen', f'''<ul>
    <li>Der Code von VHS Organizer und diese Website stehen unter der <a href="{LIC}">MIT-Lizenz</a>.</li>
    <li>FFmpeg ist nicht enthalten: Es wird genutzt, wenn es auf dem Mac installiert ist, und bleibt Eigentum seiner Autoren.</li>
    <li>Apple, Mac und macOS sind Marken von Apple Inc. PayPal ist eine Marke von PayPal, Inc. VHS ist eine Marke von JVC Kenwood.</li>
  </ul>'''),
   ('Haftung', '<p>Die App wird kostenlos und „wie besehen“ ohne Gewähr bereitgestellt. Sie verändert nie die Originalvideos; eine Sicherung Ihrer Dateien wird dennoch empfohlen. Spenden sind freiwillig und begründen keinen Anspruch auf eine Gegenleistung.</p>'),
  ]),
}
