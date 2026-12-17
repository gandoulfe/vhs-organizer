#!/usr/bin/env python3
"""Génère le site multilingue dans docs/ à partir de site/index.html (source française).

    python3 site/build.py

Sorties : docs/index.html (fr), docs/{en,es,it,de}/index.html, les pages de mentions légales,
sitemap.xml, robots.txt et les images de partage (si site/og/*.png existent).
"""
import html, json, os, re, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE, DOCS = os.path.join(ROOT, 'site'), os.path.join(ROOT, 'docs')
sys.path.insert(0, SITE)
from i18n_index import T, META          # noqa: E402
from i18n_legal import LEGAL            # noqa: E402

BASE = 'https://gandoulfe.github.io/vhs-organizer/'
LANGS = ['fr', 'en', 'es', 'it', 'de']
COL = {l: i for i, l in enumerate(LANGS)}
DL = 'https://github.com/gandoulfe/vhs-organizer/releases/latest/download/VHS-Organizer.zip'
VERSION = '0.1'


def url(lang, page=''):
    return BASE + ('' if lang == 'fr' else lang + '/') + page


def prefix(lang):
    return '' if lang == 'fr' else '../'


def faq_pairs(src):
    """Questions / réponses de la FAQ, telles qu'affichées (pour les données structurées)."""
    out = []
    for q, a in re.findall(r'<details><summary>(.*?)</summary><p>(.*?)</p></details>', src, re.S):
        out.append((html.unescape(re.sub('<[^>]+>', '', q)).replace('\xa0', ' ').strip(),
                    html.unescape(re.sub('<[^>]+>', '', a)).strip()))
    return out


def head_seo(lang, page, title, desc, body_for_faq=None):
    m = META[lang]
    alt = '\n'.join(f'<link rel="alternate" hreflang="{l}" href="{url(l, page)}">' for l in LANGS)
    alt += f'\n<link rel="alternate" hreflang="x-default" href="{url("en", page)}">'
    og_img = BASE + f'og/og-{lang}.jpg'
    tags = f'''<title>{html.escape(title)}</title>
<meta name="description" content="{html.escape(desc)}">
<meta name="keywords" content="{html.escape(m['kw'])}">
<meta name="author" content="David Nazar">
<meta name="robots" content="index, follow, max-image-preview:large">
<meta name="theme-color" content="#140f33">
<meta name="google-site-verification" content="REPkqra78Onfc9BQPxO3hX6n6xGjOYjyO0gId1cbzaA">
<link rel="canonical" href="{url(lang, page)}">
{alt}
<link rel="icon" href="{prefix(lang)}icon.png">
<link rel="apple-touch-icon" href="{prefix(lang)}icon.png">
<meta property="og:type" content="website">
<meta property="og:site_name" content="VHS Organizer">
<meta property="og:title" content="{html.escape(title)}">
<meta property="og:description" content="{html.escape(desc)}">
<meta property="og:url" content="{url(lang, page)}">
<meta property="og:image" content="{og_img}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="{html.escape(m['og'])}">
<meta property="og:locale" content="{m['locale']}">
''' + '\n'.join(f'<meta property="og:locale:alternate" content="{META[l]["locale"]}">' for l in LANGS if l != lang) + f'''
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{html.escape(title)}">
<meta name="twitter:description" content="{html.escape(desc)}">
<meta name="twitter:image" content="{og_img}">
'''
    if body_for_faq is not None:
        data = [{
            '@context': 'https://schema.org', '@type': 'SoftwareApplication', 'name': 'VHS Organizer',
            'description': desc, 'url': url(lang), 'image': og_img, 'inLanguage': lang,
            'applicationCategory': 'MultimediaApplication', 'applicationSubCategory': 'Video editing',
            'operatingSystem': 'macOS 14+ (Apple silicon, Intel)', 'softwareVersion': VERSION, 'downloadUrl': DL,
            'fileSize': '1.4MB', 'license': 'https://opensource.org/licenses/MIT', 'isAccessibleForFree': True,
            'offers': {'@type': 'Offer', 'price': '0', 'priceCurrency': 'EUR'},
            'author': {'@type': 'Person', 'name': 'David Nazar', 'url': 'https://github.com/gandoulfe'},
            'codeRepository': 'https://github.com/gandoulfe/vhs-organizer',
        }, {
            '@context': 'https://schema.org', '@type': 'FAQPage', 'inLanguage': lang,
            'mainEntity': [{'@type': 'Question', 'name': q, 'acceptedAnswer': {'@type': 'Answer', 'text': a}}
                           for q, a in faq_pairs(body_for_faq)],
        }]
        tags += '<script type="application/ld+json">' + json.dumps(data, ensure_ascii=False) + '</script>\n'
    return tags


def lang_menu(lang, page=''):
    links = ''.join(
        f'<a href="{prefix(lang)}{"" if l == "fr" else l + "/"}{page}" hreflang="{l}" lang="{l}" data-lang="{l}"'
        + (' aria-current="page"' if l == lang else '') + f'>{META[l]["name"]}</a>' for l in LANGS)
    return f'<details class="langs"><summary aria-label="Language">🌐 {lang.upper()}</summary><div>{links}</div></details>'


# Langue choisie à la main : retenue. Première visite : langue du navigateur (sauf robots).
LANG_JS = '''<script>
document.addEventListener('click', function (e) {
  var a = e.target.closest && e.target.closest('a[data-lang]');
  if (a) try { localStorage.setItem('lang', a.dataset.lang); } catch (_) {}
});
</script>'''
REDIRECT_JS = '''<script>
(function () {
  if (/bot|crawl|spider|slurp|lighthouse|preview|facebookexternalhit|embedly/i.test(navigator.userAgent)) return;
  var L = ['fr', 'en', 'es', 'it', 'de'], t = null;
  try { t = localStorage.getItem('lang'); } catch (_) {}
  if (L.indexOf(t) < 0) {
    var ls = navigator.languages || [navigator.language || ''];
    for (var i = 0; i < ls.length && !t; i++) { var c = (ls[i] || '').slice(0, 2).toLowerCase(); if (L.indexOf(c) >= 0) t = c; }
    t = t || 'en';
  }
  if (t !== 'fr') location.replace(t + '/' + location.search + location.hash);
})();
</script>'''


def translate(src, lang):
    if lang == 'fr':
        return src
    pairs = sorted(T, key=lambda r: -len(r[0]))
    for row in pairs:
        if row[0] not in src:
            sys.exit(f'Chaîne introuvable dans la source : {row[0][:70]!r}')
        src = src.replace(row[0], row[COL[lang]])
    return src


def build_index(lang):
    src = open(os.path.join(SITE, 'index.html'), encoding='utf-8').read()
    out = translate(src, lang)
    m = META[lang]
    out = out.replace('<html lang="fr">', f'<html lang="{lang}">', 1)
    out = re.sub(r'<title>.*?</title>\n<meta name="description" content="[^"]*">\n<link rel="icon" href="icon.png">\n',
                 lambda _: head_seo(lang, '', m['title'], m['desc'], out)
                 + (REDIRECT_JS + '\n' if lang == 'fr' else ''), out, count=1, flags=re.S)
    out = out.replace('<img src="icon.png" alt="">', f'<img src="{prefix(lang)}icon.png" alt="VHS Organizer" width="34" height="34">', 1)
    out = out.replace('<a class="btn small ghost" href="https://github.com/gandoulfe/vhs-organizer">GitHub</a>',
                      lang_menu(lang) + '\n      <a class="btn small ghost" href="https://github.com/gandoulfe/vhs-organizer">GitHub</a>', 1)
    out = out.replace('href="mentions.html"', 'href="mentions.html"')
    out = out.replace('</body>', LANG_JS + '\n</body>', 1)
    for bad in ('src="icon.png"', 'href="icon.png"'):
        if lang != 'fr' and bad in out:
            sys.exit('Lien d\'icône relatif oublié')
    write(lang, 'index.html', out)


def build_legal(lang):
    L = LEGAL[lang]
    tpl = open(os.path.join(SITE, 'mentions.html'), encoding='utf-8').read()
    head, _, rest = tpl.partition('<main>')
    _, _, tail = rest.partition('</main>')
    head = head.replace('<html lang="fr">', f'<html lang="{lang}">', 1)
    head = re.sub(r'<title>.*?</title>\n', '', head, count=1, flags=re.S)
    head = head.replace('<link rel="icon" href="icon.png">\n',
                        head_seo(lang, 'mentions.html', L['title'] + ' — VHS Organizer', L['desc']), 1)
    head = head.replace('<img src="icon.png" alt="">', f'<img src="{prefix(lang)}icon.png" alt="VHS Organizer">', 1)
    head = head.replace('<nav>', '<nav>', 1).replace('</nav>', lang_menu(lang, 'mentions.html') + '</nav>', 1)
    body = f'<main>\n<h1>{L["title"]}</h1>\n' + ''.join(
        f'\n<div class="card">\n  <h2>{h}</h2>\n  {c}\n</div>\n' for h, c in L['cards']
    ) + f'\n<a class="back" href="./">{L["back"]}</a>\n</main>'
    css = ('<style>.langs{position:relative;margin-left:auto}.langs summary{list-style:none;cursor:pointer;padding:6px 12px;'
           'border-radius:999px;border:1px solid rgba(255,255,255,.13);font-size:14px;font-weight:600}'
           '.langs summary::-webkit-details-marker{display:none}.langs div{position:absolute;right:0;top:calc(100% + 8px);'
           'display:flex;flex-direction:column;min-width:150px;padding:6px;border-radius:14px;background:#1d1440;'
           'border:1px solid rgba(255,255,255,.13)}.langs div a{padding:8px 12px;border-radius:9px;font-weight:500}'
           '.langs div a:hover,.langs div a[aria-current]{background:rgba(255,255,255,.1)}</style>\n')
    write(lang, 'mentions.html', head.replace('</head>', css + '</head>', 1) + body + tail.replace('</body>', LANG_JS + '\n</body>', 1))


def write(lang, name, content):
    d = DOCS if lang == 'fr' else os.path.join(DOCS, lang)
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, name), 'w', encoding='utf-8').write(content)


def sitemap():
    rows = []
    for page in ('', 'mentions.html'):
        for l in LANGS:
            alts = ''.join(f'\n    <xhtml:link rel="alternate" hreflang="{x}" href="{url(x, page)}"/>' for x in LANGS)
            alts += f'\n    <xhtml:link rel="alternate" hreflang="x-default" href="{url("en", page)}"/>'
            rows.append(f'  <url>\n    <loc>{url(l, page)}</loc>{alts}\n    <priority>{"1.0" if not page else "0.3"}</priority>\n  </url>')
    open(os.path.join(DOCS, 'sitemap.xml'), 'w').write(
        '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
        'xmlns:xhtml="http://www.w3.org/1999/xhtml">\n' + '\n'.join(rows) + '\n</urlset>\n')
    open(os.path.join(DOCS, 'robots.txt'), 'w').write(f'User-agent: *\nAllow: /\n\nSitemap: {BASE}sitemap.xml\n')


if __name__ == '__main__':
    for l in LANGS:
        build_index(l)
        build_legal(l)
    sitemap()
    og = os.path.join(SITE, 'og')
    if os.path.isdir(og):  # PNG source -> JPEG léger pour le partage
        os.makedirs(os.path.join(DOCS, 'og'), exist_ok=True)
        for f in os.listdir(og):
            if f.endswith('.png'):
                os.system(f'sips -s format jpeg -s formatOptions 82 "{os.path.join(og, f)}" --out "{os.path.join(DOCS, "og", f[:-4] + ".jpg")}" >/dev/null')
    print('OK :', ', '.join(LANGS))
