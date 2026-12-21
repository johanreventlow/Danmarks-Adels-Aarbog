#!/usr/bin/env python3
"""Segmentér DAA-stamtavle (rå tekst) i enkelt-poster.

Input:  raw.txt fra extract_text.sh (med ### PAGE n ###-markører).
Output: JSON-array, én record per nummereret post:
  { linje, nr, kuld, slaegtled, aegteskab_kontekst, sider, raw_text }

Struktur i bogen (vigtigt):
  * Løbenummeret (nr) resetter pr. gren (linje I..V starter hver ved 1). Den unikke nøgle
    er (linje, nr) inden for én kilde — IKKE nr alene.
  * "linje" er gren-labelen (romertal I-V), sat af en gren-header som
    "I" + "DEN HOLSTENSKE LINJE". Et romertal er KUN en linje hvis næste
    betydende linje er en "DEN … LINJE"-header.
  * Fritstående romertal der IKKE efterfølges af en gren-header er KULD-markører
    (hvilken forælders børn der nu følger), typisk lige før "af X ægteskab med Y:".
    De ændrer IKKE linje — de gemmes som `kuld`.

Deterministisk. Edition-følsom: justér regexerne ved en ny udgave. Kvalitets-
rapporten (stderr) flagger manglende linje-kontekst og huller/dubletter i nr.

Kendte grænser (Task 9):
  * Efterskrift nulstiller hverken kuld eller ægteskabskontekst. Tællingen af uplacerede poster fanger det.
  * Overskriftsfortsættelse kræver ikke, at den foregående hændelse er en gruppebeskrivelse eller linje.
    Konteksttællingen fanger det.
  * Kontrollen af afvigelser fra facit håndhæver kun nye totaler, når de står i facit.
"""
import contextlib
import io
import sys, re, json, hashlib
from collections.abc import Mapping
from pathlib import Path
import clause_ledger
from ordinals import ordinal_to_int

PAGE_RE    = re.compile(r'^###\s*PAGE\s+(\d+)\s*###\s*$')
# Ægte post-start: valgfrit "?"-præfiks (bogens markør for usikkert/formodet
# medlemskab -> konfidens) + løbenummer (+ valgfrit bogstav-suffiks "15a") + ≥2
# mellemrum (kolonne-justeret i -layout). Skelner "1.  Gottschalk" fra ombrudt
# "1. af Holstens…" ("Gerhard 1."). Under-numre 15a./15b. = DISTINKTE personer.
POST_RE    = re.compile(r'^\s*(\?)?\s*(\d{1,4})([a-z]?)\.\s{2,}(\S.*)$')
ROMAN_RE   = re.compile(r'^\s*([IVX]{1,5})\s*$')
# Gren-header = versal-linje der indeholder "LINJE"/"LINJEN". Fanger både
# "DEN HOLSTENSKE LINJE", "DEN LENSGREVELIGE LINJE AF 1767" OG "LINJEN GALLENTIN".
# Krav om VERSALER undgår falsk match på små-bogstavs-krydsref "(se I. Den … linje nr. 29)".
LINJE_NAME = re.compile(r'^[A-ZÆØÅ0-9 .]*\bLINJEN?\b[A-ZÆØÅ0-9 .]*$')
SLGT_RE    = re.compile(r'^\s*(\w+)(?:\s*\((\w+)\))?\s+slægtled\s*$', re.I)
MARR_RE    = re.compile(r'^\s*((?:af [\w ]+ ægteskab )?med .+):[\s\-–—]*$', re.I)
NOISE_RE   = re.compile(r'^\s*(von\s+R\s*E.*|Ridder\s+.+sønner)\s*$', re.I)
# Støjreglen er versioneret pr. udgaveprofil (A6b, decisions 2026-10-27/-28).
# 'anywhere' (v1) fjerner NOISE_RE-linjer overalt og er frosset, så 149a-,
# klausul- og header-manifester kan genbygges. Den fjernede også 12 prosalinjer
# midt på en side (»… von Reventlow …«). 'page_header' (v2) fjerner kun en
# NOISE_RE-linje, der er første ikke-tomme linje efter ### PAGE: et sidehoved.
NOISE_RULES = ('anywhere', 'page_header')


def is_noise(lines, i, rule, noise_re=NOISE_RE, page_header_re=None):
    """Er lines[i] støj efter støjreglen `rule`?"""
    if rule not in NOISE_RULES:
        raise ValueError(f'ukendt støjregel: {rule!r}')
    matcher = noise_re if rule == 'anywhere' else (page_header_re or noise_re)
    if not matcher.match(lines[i]):
        return False
    if rule == 'anywhere':
        return True
    k = i - 1
    while k >= 0 and not lines[k].strip():
        k -= 1
    return k >= 0 and bool(PAGE_RE.match(lines[k]))


def _is_profile_noise(lines, i, profile):
    return is_noise(lines, i, profile['noise_rule'], profile['noise_re'],
                    profile.get('page_header_re'))

# 1939 har en anden typografi og dermed andre sikre grænser. Regexerne bor
# samlet i udgaveprofilen nedenfor; de må ikke "forbedre" 2018-20-matchene.
# NB: bevidst \s{0,2} efter ?-præfikset — et \s* dér åd vilkårlig indrykning
# og gjorde indrykningskravet virkningsløst (indledningens dybt indrykkede
# oversigtslister "1. Geheimeraad D i 11 e v" slap ind som poster).
POST_1939_RE = re.compile(
    r'^\s{0,4}(\??)\s{0,2}(\d{1,3})\s*([a-z]?)\.\s+(\S.*)$',
    re.I | re.UNICODE,
)
SLGT_1939_RE = re.compile(r'^([a-zæøå]+)slægtled[,.]?$', re.I)
# Tolerer OCR-støj omkring romertallet — målt: "' i.", "II. .", "• IV.", "VIL".
AFSNIT_1939_RE = re.compile(r"^\s{10,}[•'‘’\s]*([ivxl]{1,6})[.,]?[\s.]*$", re.I)
# Gruppebeskrivelse ("Einert Carl Detlef Greve Reventlows Børn med …:") — kan
# være ombrudt over op til 3 linjer og er GRUPPEGRÆNSE i sig selv: mindst én
# gruppe (målt: IV.Sjette, s. 571) har INGEN centreret roman i OCR, kun
# beskrivelsen. 'Slægtled' i teksten udelukker (så pegepinde aldrig rammer).
GRUPPEBESKRIVELSE_1939_RE = re.compile(
    r"Reventlows?\s+(?:Børn|Døtre|Sønner|Søn|Datter)\b[^:]*:\s*$", re.I)
# Indledningens centrerede sektionsoverskrifter ("Den ældre meklenborgske
# Linje.") skiller fællesstammens undersektioner, som genbruger romertal.
# Må KUN bruges FØR første blok-linje-header — som generel linje-detektion
# fejlramte formen indledningens prosa (deraf fjernelsen ovenfor).
STAMME_SEKTION_1939_RE = re.compile(
    r'^\s{6,}(?:Den\s+(.{3,40}?)\s+Linje\w*|Linjen\s+(\w+))\.\s*$', re.I)
LINJE_NAMED_1939_RE = re.compile(r'^\s*Linjen\s+(.+?)\.\s*$', re.I)
LINJE_ROMAN_1939_RE = re.compile(r'^\s*([IVXL]+)\s+.+\bLinje\b.*$', re.I)
LINJE_ROMAN_PREFIX_1939_RE = re.compile(r'^\s*([IVXL]+)\s+\S.*$', re.I)
LINJE_WRAPPED_TAIL_1939_RE = re.compile(r'^\s*Linje\b.*$', re.I)
PAGE_NOISE_1939_RE = re.compile(r'^\s*(?:Reventlow\s*\.?|\d{1,4})[\s.•*]*$', re.I)
# Linje-header-blokken (målt: alle 6 linjer, øverst på frisk side):
# centreret romertal (evt. med .,-suffiks; OCR: IL=II) + navnelinje + "(S. nn).".
LINJE_BLOK_ROMAN_1939_RE = re.compile(r'^\s{15,}([IVXL]{1,6})[.,]?\s*$')
LINJE_NAVN_1939_RE = re.compile(r'\bLinjen?\b.*\.\s*$', re.I)
CALAMARI_LINJE_ROMAN_1939_RE = re.compile(r'^\s*([IVXL]{1,6})[.,]?\s*$', re.I)
SIDEHENVISNING_1939_RE = re.compile(r'^\s*\(S\.\s*\d+\)\.?\s*$')
UNNUMBERED_1939_RE = re.compile(
    r"^\s{0,4}'?(?:[^\W\d_]|1)(?:\s+(?:[^\W\d_]|1)){1,}",
    re.UNICODE,
)
SPAERRET_NAVN_1939_RE = re.compile(
    r"'?(?:[^\W\d_]|1)(?:\s+(?:[^\W\d_]|1)){1,}",
    re.UNICODE,
)
# Calamari samler ofte den trykte navnesats for korte personposter. En enkelt
# stor navneform er kun tilstrækkelig, når den straks efterfølges af en trykt
# fødsels- eller dødsmarkør; ren prosa og løse navnereferencer forbliver ude.
CALAMARI_SHORT_POST_HEADER_1939_RE = re.compile(
    r"^[A-ZÆØÅ][A-Za-zÆØÅæøå-]{2,}(?:,?\s+(?:†|\*|f\.\s|d\.\s)|\.\s+(?:f\.\s|d\.\s))",
    re.UNICODE,
)
DATO_FORTSAETTELSE_1939_RE = re.compile(r'^\d+\s+s\.\s*M\.', re.I)
KILDELINJE_1939_RE = re.compile(r': .*S\.\s*\d+\.?\s*$', re.I)
NAVNLOEST_BARN_1939_RE = re.compile(r'^(?:En Søn|en Datter)\b', re.I)
RENT_SPOERGSMAALSTEGN_1939_RE = re.compile(r'^\(\?\)\s*$')
INDLEDNING_OVERSIGT_1939_RE = re.compile(r'^\s*Fra ovennævnte\b', re.I)
UPLACERET_OVERSIGT_1939_RE = re.compile(
    r'^\s*Personer af Navnet Reventlow, der ikke kan anvises Plads\s*$', re.I)
OVERSIGT_NAVN_PREFIX_1939_RE = re.compile(
    r'^\s*(?:(?:[IVXL]+|[A-ZÆØÅ]|\d+)\s*[.)]\s+)?(?P<tekst>.*)$')
UNNUMBERED_NAME_START_1939_RE = re.compile(
    r"(?:[^\W\d_1][ \t]+){3,}[^\W\d_1]",
    re.UNICODE,
)
STAMME_POSITION_1939_RE = re.compile(
    r'^\s{10,}([IVXL1]+)(?:\s*([A-Z]))?\.\s*$', re.I)

ORDINALER_1939 = {
    ordinal: ordinal.capitalize()
    for ordinal in (
        'første', 'andet', 'tredje', 'fjerde', 'femte', 'sjette',
        'syvende', 'ottende', 'niende', 'tiende', 'ellevte', 'tolvte',
    )
}


def norm(s):
    return re.sub(r'\s+', ' ', s).strip()


def segmentation_summary_1939(posts, source_text):
    """Returnér kun reproducerbar 1939-strukturstatistik, aldrig posttekst."""
    by_linje = {}
    for post in posts:
        linje = post.get("linje") or "<none>"
        by_linje[linje] = by_linje.get(linje, 0) + 1
    with_lokal_id = sum(bool(post.get("lokal_id")) for post in posts)
    return {
        "source_sha256": hashlib.sha256(source_text.encode("utf-8")).hexdigest(),
        "posts": len(posts),
        "with_lokal_id": with_lokal_id,
        "without_lokal_id": len(posts) - with_lokal_id,
        "by_linje": dict(sorted(by_linje.items())),
    }


def flush(posts, cur):
    if cur and cur.get('_lines'):
        cur['sider'] = (str(cur['_pages'][0]) if cur['_pages'][0] == cur['_pages'][-1]
                        else f"{cur['_pages'][0]}-{cur['_pages'][-1]}")
        # Lokator-halvdelen (identitetsregisteret): bogens egen strukturelle
        # adresse. (linje, nr_label) er bogens unikke nøgle (se docstring), så
        # lokal_id er unik pr. udgave — og TRYKT, ikke beregnet: en overset
        # post forskyder ingen naboers identitet. Mangler linje-konteksten
        # sættes None frem for et gæt; R9-gaten blokerer posten nedstrøms.
        cur['lokal_id'] = f"{cur['linje']}.{cur['nr_label']}" if cur.get('linje') else None
        cur['raw_text'] = norm(' '.join(cur.pop('_lines')))
        cur.pop('_pages')
        posts.append(cur)


def significant(lines, k, noise_rule='anywhere', noise_re=NOISE_RE, page_header_re=None):
    """Indeks for første betydende linje fra k (spring blanke/støj/page over)."""
    while k < len(lines):
        ln = lines[k]
        if not (PAGE_RE.match(ln) or not ln.strip()
                or is_noise(lines, k, noise_rule, noise_re, page_header_re)
                or LINJE_NAME.search(ln)):
            return k
        k += 1
    return None


def _quality_report(posts):
    """Fang stille fejl. nr RESETTER per linje, så contiguity tjekkes PER LINJE
    ((linje,nr) er nøglen, jf. krydsref '(III, 37)')."""
    no_linje = [p['nr'] for p in posts if not p['linje']]
    if no_linje:
        print(f'[segment] ADVARSEL: {len(no_linje)} poster uden linje-kontekst '
              f'(gren-header før intervallet?): nr {no_linje}', file=sys.stderr)
    by_linje = {}
    for p in posts:
        by_linje.setdefault(p['linje'], []).append(p)
    for lin, ps in sorted(by_linje.items(), key=lambda kv: str(kv[0])):
        labels = [p.get('nr_label', str(p['nr'])) for p in ps]
        dupes = sorted({l for l in labels if labels.count(l) > 1})   # 15a≠15b; to rene "15" = dublet
        if dupes:
            print(f'[segment] ADVARSEL: dublet-poster i linje {lin}: {dupes}', file=sys.stderr)
        base = sorted({p['nr'] for p in ps})                          # basenr (15a/15b -> 15)
        gaps = [n for n in range(base[0], base[-1] + 1) if n not in set(base)]
        if gaps:
            print(f'[segment] ADVARSEL: hul i basenr i linje {lin} (droppet post?): mangler {gaps}',
                  file=sys.stderr)
        print(f'[segment] linje {lin}: {len(ps)} poster, basenr {base[0]}-{base[-1]}', file=sys.stderr)


def _segment_2018_20(lines, profile):
    """Den hidtidige state-maskine, holdt isoleret som default-profil."""
    linje = slaegtled = marr = kuld = page = cur = None
    slaegtled_lokal = slaegtled_gennem = None
    posts = []
    i = 0
    while i < len(lines):
        line = lines[i]

        m = PAGE_RE.match(line)
        if m:
            page = int(m.group(1))
            if cur:
                cur['_pages'].append(page)
            i += 1; continue

        if not line.strip() or _is_profile_noise(lines, i, profile):
            i += 1; continue

        if LINJE_NAME.search(line):          # gren-header uden forudgående romertal
            flush(posts, cur); cur = None
            slaegtled = marr = kuld = None
            slaegtled_lokal = slaegtled_gennem = None
            i += 1; continue

        m = ROMAN_RE.match(line)
        if m:
            roman = m.group(1)
            j = significant(lines, i + 1, profile['noise_rule'], profile['noise_re'],
                            profile.get('page_header_re'))
            # romertal er en LINJE kun hvis selve header-teksten lige fulgte;
            # ellers er det en kuld-markør (forælder-enumerering)
            nxt = lines[i + 1] if i + 1 < len(lines) else ''
            is_branch = bool(LINJE_NAME.search(nxt)) or (
                j is not None and any(LINJE_NAME.search(lines[k])
                                      for k in range(i + 1, j + 1)))
            flush(posts, cur); cur = None
            if is_branch:
                linje = roman; slaegtled = marr = kuld = None
                slaegtled_lokal = slaegtled_gennem = None
            else:
                kuld = roman                  # ændrer IKKE linje
            i += 1; continue

        m = SLGT_RE.match(line)
        if m:
            flush(posts, cur); cur = None
            slaegtled = m.group(1)
            slaegtled_lokal = ordinal_to_int(m.group(1))
            slaegtled_gennem = ordinal_to_int(m.group(2)) if m.group(2) else None
            i += 1; continue

        m = MARR_RE.match(line)
        if m:
            flush(posts, cur); cur = None
            marr = norm(m.group(1)); i += 1; continue

        m = POST_RE.match(line)
        if m:
            flush(posts, cur)
            cur = {'linje': linje, 'nr': int(m.group(2)), 'nr_label': m.group(2) + m.group(3),
                   'usikker': bool(m.group(1)), 'kuld': kuld, 'slaegtled': slaegtled,
                   'slaegtled_lokal': slaegtled_lokal, 'slaegtled_gennem': slaegtled_gennem,
                   'aegteskab_kontekst': marr, '_lines': [m.group(4)], '_pages': [page]}
            i += 1; continue

        if cur is not None:
            cur['_lines'].append(line.strip())
        i += 1

    flush(posts, cur)
    json.dump(posts, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write('\n')
    print(f'[segment] {len(posts)} poster', file=sys.stderr)
    _quality_report(posts)
    return posts


def _normaliser_romertal_1939(roman, profile):
    """Ret kun dokumenterede OCR-forvekslinger; ingen fri romertalsfortolkning."""
    if roman is None:
        return None
    roman = roman.upper()
    return profile['roman_ocr'].get(roman, roman)


def _linje_header_1939(lines, i, profile):
    """Returnér (kort label, antal linjer) for en selvstændig linje-header.

    Bogens dominerende form (målt: alle 6 linjer, altid øverst på frisk side):

                                  IV.        <- centreret romertal = linjens nummer
        Den danske grevelige Linje af 1673.  <- navnelinje (indryk varierer, ned til 0)
                                (S. 43).     <- sidehenvisning, konsumeres

    Romertallet ER lokatorens linje-led. OCR-varianter: 'I', 'IL' (=II), 'III,',
    'IV.' — tegnsætning varierer og L/I forveksles (samme klasse som IIL->III).
    Denne form SKAL genkendes før afsnit-romanerne, ellers ædes romertallet som
    afsnit og navnelinjen som gruppekontekst.
    """
    line = lines[i]
    # Calamari mister centreringen, men bevarer på en frisk side den komplette
    # trykte blok: romertal efterfulgt af linjenavn. En løs romerreference i
    # prosa kan aldrig opfylde side- og navnekravet samtidig.
    calamari = CALAMARI_LINJE_ROMAN_1939_RE.match(line)
    if (calamari and i > 0 and profile['page_re'].match(lines[i - 1])
            and i + 1 < len(lines) and profile['linje_navn_re'].search(lines[i + 1])):
        forbrug = 2
        if i + 2 < len(lines) and profile['sidehenvisning_re'].match(lines[i + 2]):
            forbrug = 3
        return _normaliser_romertal_1939(calamari.group(1), profile), forbrug
    m = profile['linje_blok_roman_re'].match(line)
    if m and i + 1 < len(lines):
        naeste = lines[i + 1]
        if profile['linje_navn_re'].search(naeste):
            forbrug = 2
            if i + 2 < len(lines) and profile['sidehenvisning_re'].match(lines[i + 2]):
                forbrug = 3
            return _normaliser_romertal_1939(m.group(1).rstrip('.,'), profile), forbrug
    # Blok-formen er den ENESTE linje-header i 1939 (alle 6 verificeret mod
    # teksten). Løsere én-linjes-former blev fjernet igen: de matchede
    # indledningens PROSA-overskrifter ("Den holstenske Linje." s. 499) og
    # satte linje-state før stamtavlen — hvilket skjulte fællesstammen.
    return None


def _slaegtled_header_1939(line, profile, *, fresh_page=False):
    """OCR spreder bogstaverne; kun centreret sats må ændre gruppe-state.

    Venstrestillede ``Slægtled I.`` er ombrudte krydshenvisninger inde i
    poster og skal derfor aldrig nå denne parser.

    Indrykningen måles efter indledende OCR-støjtegn (anførselstegn m.m.) —
    målt: '"           T redje S læ g tled .' hvor anførselstegnet stjæler
    kolonne 0 og ellers skjuler en ægte centreret overskrift.
    """
    kerne = re.sub(r'^[\s"“”\'’•*^]+', '', line)
    indryk = len(line) - len(kerne)
    if indryk < 8 and not fresh_page:
        return None
    uden_mellemrum = re.sub(r'\s+', '', kerne)
    match = profile['slaegtled_re'].match(uden_mellemrum.lower())
    if not match:
        return None
    ordinal_raw = uden_mellemrum[:match.end(1)]
    ordinal = profile['ordinals'].get(match.group(1).lower())
    return ordinal or ordinal_raw, ordinal is None


def _post_start_1939(line, profile):
    """Validér nummerlinjen mod de tre målte posthoveder.

    Af-spærring er kun et detektionssignal. Returteksten er resten af
    kildelinjen uændret, så ``raw_text`` beholder OCR-satsen ordret.
    """
    match = profile['post_re'].match(line)
    if not match:
        return None
    rest = match.group(4)
    if (profile['dato_fortsaettelse_re'].match(rest)
            or profile['kildelinje_re'].search(rest)):
        return None

    efter_markoer = rest
    usikker = bool(match.group(1))
    if efter_markoer.startswith('(?)'):
        usikker = True
        efter_markoer = efter_markoer[3:].lstrip()

    gyldigt_hoved = (
        not efter_markoer and profile['rent_spoergsmaalstegn_re'].match(rest)
        or profile['navnloest_barn_re'].match(efter_markoer)
        or profile['spaerret_navn_re'].search(efter_markoer[:80])
        or profile['calamari_short_post_header_re'].search(efter_markoer[:80])
    )
    if not gyldigt_hoved:
        return None
    return match, usikker


def _flush_1939(posts, cur, pre_linje_label=None):
    if not cur or not cur.get('_lines'):
        return
    cur['sider'] = (str(cur['_pages'][0]) if cur['_pages'][0] == cur['_pages'][-1]
                    else f"{cur['_pages'][0]}-{cur['_pages'][-1]}")
    # Lokatoren er kun bogens trykte struktur. Mangler et bærende led,
    # lukkes der bevidst: R9 skal standse posten frem for at acceptere et gæt.
    i_stammefasen = (pre_linje_label
                     and str(cur.get('linje') or '').startswith(pre_linje_label))
    if i_stammefasen:
        # Fællesstammen (før første linje-header, s. 496-510): sektionens
        # centrerede romaner ER slægtleddene. Navnerummet 'Stamme' (evt. +
        # sektions-slug) er bogens egne overskrifter, ikke en optælling.
        # Uden roman er posten uadresserbar — fail-closed.
        cur['lokal_id'] = (f"{cur['linje']}.{cur['afsnit']}.{cur['nr_label']}"
                           if cur.get('afsnit') else None)
    elif cur.get('linje') and cur.get('slaegtled'):
        dele = [cur['linje'], cur['slaegtled']]
        if cur.get('afsnit'):
            dele.append(cur['afsnit'])
        dele.append(cur['nr_label'])
        cur['lokal_id'] = '.'.join(dele)
    else:
        cur['lokal_id'] = None
    cur['raw_text'] = norm(' '.join(cur.pop('_lines')))
    cur.pop('_pages')
    linje_fra = cur.pop('_linje_fra', None)
    linje_til = cur.pop('_linje_til', None)
    if linje_fra is not None:
        cur['linjer'] = {'fra': linje_fra, 'til': linje_til}
    posts.append(cur)


def _gruppe_label_1939(key):
    return '.'.join(str(del_) if del_ else '?' for del_ in key)


# Pegepind i en posts narrativ: "— Børn: Ottende Slægtled I." Whitespace-normen
# i raw_text har helet linjeombrud, så mønstret kan læses samlet.
PEGEPIND_1939_RE = re.compile(
    r'(?:Børn|Døtre|Søn|Sønner|Datter)\s*[:;]\s*([A-ZÆØÅ][a-zæøå]+)\s+Slægtled'
    r'(?:\s+([IVXL]+))?')


def _pegepind_krydstjek_1939(posts, profile):
    """Bogen dobbeltbogfører strukturen: forældrenes "Børn: X Slægtled Y"-
    pegepinde er en UAFHÆNGIG facitliste over hvilke grupper der skal findes.
    Enhver peget gruppe uden segmenteret modpart = misset markør → advarsel.
    Samme princip som reconciles "tvetydig frem for forkert", et niveau op."""
    grupper = {(p.get('linje'), p.get('slaegtled'), p.get('afsnit')) for p in posts}
    slaegtled_par = {(l, s) for l, s, _ in grupper}
    mangler = []
    for p in posts:
        for m in PEGEPIND_1939_RE.finditer(p.get('raw_text') or ''):
            ordinal = profile['ordinals'].get(m.group(1).lower())
            if ordinal is None:
                continue                      # prosa-sætning, ikke pegepind
            roman = _normaliser_romertal_1939(m.group(2), profile)
            maal = (p.get('linje'), ordinal, roman)
            fundet = maal in grupper if roman else (p.get('linje'), ordinal) in slaegtled_par
            if not fundet:
                mangler.append((p.get('lokal_id') or p.get('nr_label'),
                                _gruppe_label_1939(maal)))
    return mangler


def _quality_report_1939(posts, unummererede, kontekstlinjer,
                         ukendte_ordinals, slaegtled_fald, profile=None):
    """1939-numre kontrolleres pr. trykt gruppe, ikke på tværs af bogen."""
    if profile:
        mangler = _pegepind_krydstjek_1939(posts, profile)
        prefix = 'ADVARSEL: ' if mangler else ''
        print(f'[segment] {prefix}pegepind-krydstjek: {len(mangler)} pegede grupper '
              f'uden segmenteret modpart', file=sys.stderr)
        for fra, maal in mangler[:20]:
            print(f'[segment]    post {fra} peger på {maal} — findes ikke', file=sys.stderr)
    uden_lokal_id = [p['nr_label'] for p in posts if not p.get('lokal_id')]
    print(f'[segment] {len(uden_lokal_id)} poster uden lokal_id'
          f'{": " + str(uden_lokal_id) if uden_lokal_id else ""}', file=sys.stderr)
    print(f'[segment] {unummererede} unummererede poster udeladt', file=sys.stderr)
    print(f'[segment] {kontekstlinjer} gruppe-kontekstlinjer droppet', file=sys.stderr)
    ordinal_prefix = 'ADVARSEL: ' if ukendte_ordinals else ''
    fald_prefix = 'ADVARSEL: ' if slaegtled_fald else ''
    print(f'[segment] {ordinal_prefix}{len(ukendte_ordinals)} ukendte ordinalord: '
          f'{ukendte_ordinals}', file=sys.stderr)
    print(f'[segment] {fald_prefix}{slaegtled_fald} slægtled-fald uden linjeskift',
          file=sys.stderr)

    grupper = {}
    for post in posts:
        key = (post.get('linje'), post.get('slaegtled'), post.get('afsnit'))
        grupper.setdefault(key, []).append(post)
    for key, gruppeposter in sorted(grupper.items(), key=lambda item: str(item[0])):
        label = _gruppe_label_1939(key)
        labels = [post['nr_label'] for post in gruppeposter]
        dubletter = sorted({nr for nr in labels if labels.count(nr) > 1})
        if dubletter:
            print(f'[segment] ADVARSEL: dublet-poster i gruppe {label}: {dubletter}',
                  file=sys.stderr)
        basenumre = sorted({post['nr'] for post in gruppeposter})
        huller = [nr for nr in range(basenumre[0], basenumre[-1] + 1)
                  if nr not in set(basenumre)]
        if huller:
            print(f'[segment] ADVARSEL: hul i basenr i gruppe {label}: mangler {huller}',
                  file=sys.stderr)
        print(f'[segment] gruppe {label}: {len(gruppeposter)} poster, '
              f'basenr {basenumre[0]}-{basenumre[-1]}, '
              f'dubletter {dubletter}, huller {huller}', file=sys.stderr)

    lokal_ids = [post['lokal_id'] for post in posts if post.get('lokal_id')]
    dublet_ids = sorted({lokal_id for lokal_id in lokal_ids
                         if lokal_ids.count(lokal_id) > 1})
    print(f'[segment] lokal_id-dubletter: {dublet_ids}', file=sys.stderr)


def _gruppebeskrivelse_1939(lines, i, profile):
    """Match en (evt. ombrudt) gruppebeskrivelse; returnér (slug, forbrug).

    Beskrivelsen er bogens egen gruppeoverskrift ("…s Børn med …:") og den
    ENESTE markør hvor OCR har tabt den centrerede roman. 'Slægtled' i
    teksten diskvalificerer — så rammer pegepinde og prosa aldrig."""
    samlet = []
    for k in range(i, min(i + 3, len(lines))):
        if not lines[k].strip():
            break
        samlet.append(lines[k].strip())
        tekst = norm(' '.join(samlet))
        if 'slægtled' in tekst.lower():
            return None
        if profile['gruppebeskrivelse_re'].search(tekst):
            slug = re.sub(r'[^\wÆØÅæøå]+', '-', tekst.rstrip(':'),
                          flags=re.UNICODE).strip('-')
            return slug, k - i + 1
        if tekst.endswith(':'):
            return None            # anden slags kolon-linje (kuld/ægteskab)
    return None


def _unummereret_navn_start_1939(line, profile):
    """Sand hvis linjen har bogens udbredte navnesats ved poststart.

    Et eventuelt hierarkisk oversigtspræfiks (``II.``, ``A)`` eller ``1)``)
    fjernes kun til detektion. Kildelinjen returneres aldrig omskrevet.
    """
    match = OVERSIGT_NAVN_PREFIX_1939_RE.match(line)
    tekst = match.group('tekst') if match else line
    if not tekst or not tekst[0].isupper():
        return False
    return bool(UNNUMBERED_NAME_START_1939_RE.search(tekst[:80]))


def _unummereret_post_1939(lines, start, slut, *, lokal_id, postklasse,
                            dublet, linje=None, slaegtled=None, afsnit=None,
                            page=None):
    """Byg én verbatim unummereret post fra et allerede valideret interval."""
    tekstlinjer = []
    sider = []
    aktiv_side = page
    if aktiv_side is None:
        for tidligere in reversed(lines[:start]):
            side_match = PAGE_RE.match(tidligere)
            if side_match:
                aktiv_side = int(side_match.group(1))
                break
    foerste = sidste = None
    for indeks in range(start, slut):
        line = lines[indeks]
        side_match = PAGE_RE.match(line)
        if side_match:
            aktiv_side = int(side_match.group(1))
            continue
        if not line.strip() or PAGE_NOISE_1939_RE.match(line):
            continue
        tekstlinjer.append(line.strip())
        if foerste is None:
            foerste = indeks
        sidste = indeks
        if aktiv_side is not None and (not sider or sider[-1] != aktiv_side):
            sider.append(aktiv_side)
    if not tekstlinjer:
        return None
    sidefelt = None
    if sider:
        sidefelt = str(sider[0]) if sider[0] == sider[-1] else f'{sider[0]}-{sider[-1]}'
    return {
        'linje': linje, 'nr': None, 'nr_label': lokal_id.rsplit('.', 1)[-1],
        'usikker': False, 'kuld': None, 'slaegtled': slaegtled, 'afsnit': afsnit,
        'slaegtled_lokal': ordinal_to_int(slaegtled) if slaegtled else None,
        'slaegtled_gennem': None, 'aegteskab_kontekst': None,
        'sider': sidefelt, 'lokal_id': lokal_id,
        'raw_text': norm(' '.join(tekstlinjer)), 'postklasse': postklasse,
        'dublet_af_stamtavle': dublet,
        'linjer': {'fra': foerste, 'til': sidste + 1},
    }


def _segment_oversigter_1939(lines, profile):
    """Udskil de to eksplicit markerede oversigtsblokke fail-closed."""
    blokke = []
    aktiv = None
    for i, line in enumerate(lines):
        if profile['indledning_oversigt_re'].match(line):
            aktiv = {'label': 'Indledning', 'start': i + 1, 'dublet': True}
            continue
        if profile['uplaceret_oversigt_re'].match(line):
            aktiv = {'label': 'Uplacerede', 'start': i + 1, 'dublet': False}
            continue
        if aktiv and aktiv['label'] == 'Indledning':
            er_naeste_stammesektion = (
                i + 1 < len(lines)
                and profile['stamme_sektion_re'].match(lines[i + 1]))
            if (_linje_header_1939(lines, i, profile)
                    or profile['stamme_sektion_re'].match(line)
                    or er_naeste_stammesektion):
                aktiv['slut'] = i
                blokke.append(aktiv)
                aktiv = None
    if aktiv:
        aktiv['slut'] = len(lines)
        blokke.append(aktiv)

    poster = []
    brugte_linjer = set()
    for blok in blokke:
        starter = [
            i for i in range(blok['start'], blok['slut'])
            if _unummereret_navn_start_1939(lines[i], profile)
        ]
        for position, start in enumerate(starter, 1):
            slut = starter[position] if position < len(starter) else blok['slut']
            lokal_id = f"Oversigt.{blok['label']}.U{position}"
            post = _unummereret_post_1939(
                lines, start, slut, lokal_id=lokal_id,
                postklasse='oversigtspost', dublet=blok['dublet'])
            if post:
                poster.append(post)
                brugte_linjer.update(range(start, slut))
    return poster, brugte_linjer


def _segment_stamfaedre_1939(lines, profile, reserverede_linjer):
    """Find én entydig unummereret post i hver trykt strukturslot.

    Et slot åbnes af en linje-, slægtleds-, afsnits- eller gruppeoverskrift.
    Første nummererede post lukker slottet. Flere navnelignende starter i det
    samme slot er tvetydige og udskilles ikke.
    """
    linje = profile.get('pre_linje_label')
    slaegtled = afsnit = page = None
    slot = None
    poster = []
    tvetydige = []
    positioner = {}
    nummereret_aktiv = False

    def luk_slot(slut):
        nonlocal slot
        if not slot:
            return
        kandidater = slot['kandidater']
        if len(kandidater) == 1:
            start = kandidater[0]
            key = (slot['linje'], slot['slaegtled'], slot['afsnit'])
            positioner[key] = positioner.get(key, 0) + 1
            pos = positioner[key]
            if str(slot['linje'] or '').startswith(profile['pre_linje_label']):
                dele = [slot['linje'], slot['afsnit']]
            else:
                dele = [slot['linje'], slot['slaegtled']]
                if slot['afsnit']:
                    dele.append(slot['afsnit'])
            if not all(dele):
                tvetydige.append(start)
            else:
                lokal_id = '.'.join(dele + [f'U{pos}'])
                post = _unummereret_post_1939(
                    lines, start, slut, lokal_id=lokal_id,
                    postklasse='stamfader', dublet=False,
                    linje=slot['linje'], slaegtled=slot['slaegtled'],
                    afsnit=slot['afsnit'], page=slot['page'])
                if post:
                    poster.append(post)
        elif kandidater:
            tvetydige.extend(kandidater)
        slot = None

    def aabn_slot(start):
        nonlocal slot, nummereret_aktiv
        luk_slot(start)
        nummereret_aktiv = False
        slot = {'linje': linje, 'slaegtled': slaegtled, 'afsnit': afsnit,
                'page': page, 'kandidater': []}

    i = 0
    while i < len(lines):
        line = lines[i]
        side_match = profile['page_re'].match(line)
        if side_match:
            page = int(side_match.group(1))
            i += 1
            continue

        if (profile['indledning_oversigt_re'].match(line)
                or profile['uplaceret_oversigt_re'].match(line)):
            luk_slot(i)
            nummereret_aktiv = False
            i += 1
            continue

        linje_header = _linje_header_1939(lines, i, profile)
        if linje_header:
            luk_slot(i)
            linje, forbrug = linje_header
            slaegtled = afsnit = None
            i += forbrug
            aabn_slot(i)
            continue

        stamme_sektion = profile['stamme_sektion_re'].match(line)
        if stamme_sektion:
            luk_slot(i)
            slug = re.sub(
                r'[^\wÆØÅæøå]+', '-',
                stamme_sektion.group(1) or stamme_sektion.group(2),
                flags=re.UNICODE).strip('-')
            linje = f"{profile['pre_linje_label']}-{slug}"
            slaegtled = afsnit = None
            i += 1
            aabn_slot(i)
            continue

        slaegtled_header = _slaegtled_header_1939(line, profile)
        if slaegtled_header:
            luk_slot(i)
            slaegtled = slaegtled_header[0]
            afsnit = None
            i += 1
            aabn_slot(i)
            continue

        stamme_position = None
        if str(linje or '').startswith(profile['pre_linje_label']):
            stamme_position = STAMME_POSITION_1939_RE.match(line)
        if stamme_position:
            luk_slot(i)
            roman = stamme_position.group(1).upper().replace('1', 'I')
            afsnit = (_normaliser_romertal_1939(roman, profile)
                      + (stamme_position.group(2) or '').upper())
            i += 1
            aabn_slot(i)
            continue

        afsnit_match = profile['afsnit_re'].match(line)
        if afsnit_match:
            luk_slot(i)
            afsnit = _normaliser_romertal_1939(afsnit_match.group(1), profile)
            i += 1
            aabn_slot(i)
            continue

        gruppe = _gruppebeskrivelse_1939(lines, i, profile) if slot else None
        if gruppe:
            luk_slot(i)
            afsnit = afsnit or gruppe[0]
            i += gruppe[1]
            aabn_slot(i)
            continue

        if slot and _post_start_1939(line, profile):
            luk_slot(i)
            nummereret_aktiv = True
            i += 1
            continue

        if (slot and i not in reserverede_linjer
                and _unummereret_navn_start_1939(line, profile)):
            slot['kandidater'].append(i)
        elif (not slot and not nummereret_aktiv and i not in reserverede_linjer
              and _unummereret_navn_start_1939(line, profile)):
            tvetydige.append(i)
        i += 1
    luk_slot(len(lines))
    return poster, tvetydige


def _segment_1939_v2(lines, profile):
    """V1-nummererede poster plus deterministiske unummererede poster."""
    base_profile = profile['base_profile']
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        nummererede = _segment_1939(lines, base_profile)
    oversigter, reserverede = _segment_oversigter_1939(lines, profile)
    stamfaedre, tvetydige = _segment_stamfaedre_1939(lines, profile, reserverede)
    poster = nummererede + stamfaedre + oversigter
    lokal_ids = [post.get('lokal_id') for post in poster]
    dubletter = sorted({lokal_id for lokal_id in lokal_ids
                        if lokal_id and lokal_ids.count(lokal_id) > 1})
    json.dump(poster, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write('\n')
    print(f'[segment-v2] {len(nummererede)} nummererede poster', file=sys.stderr)
    print(f'[segment-v2] {len(stamfaedre)} stamfædre', file=sys.stderr)
    print(f'[segment-v2] {len(oversigter)} oversigtsposter; '
          f'{sum(post["dublet_af_stamtavle"] for post in oversigter)} dublet-markerede',
          file=sys.stderr)
    print(f'[segment-v2] tvetydige unummererede kandidater: {len(tvetydige)}',
          file=sys.stderr)
    for linjenummer in tvetydige:
        anker = norm(lines[linjenummer])[:80]
        print(f'[segment-v2]    linje {linjenummer + 1}: {anker}', file=sys.stderr)
    print(f'[segment-v2] lokal_id-dubletter: {dubletter}', file=sys.stderr)
    return poster


def _segment_1939(lines, profile):
    # Før første blok-linje-header er vi i fællesstammen; linje bærer dens
    # navnerum ("Stamme", evt. + sektions-slug) indtil stamtavlen begynder.
    linje = profile.get('pre_linje_label')
    slaegtled = afsnit = page = cur = None
    stamtavle_startet = False
    afsnit_frisk = False    # roman netop set og endnu ubrugt af en post
    posts = []
    unummererede = 0
    kontekstlinjer = 0
    ukendte_ordinals = []
    slaegtled_fald = 0
    sidste_slaegtled_nr = None
    side_naerhed = 0
    pre_label = profile.get('pre_linje_label')
    i = 0
    while i < len(lines):
        line = lines[i]

        m = profile['page_re'].match(line)
        if m:
            page = int(m.group(1))
            side_naerhed = profile['page_noise_window']
            if cur:
                cur['_pages'].append(page)
            i += 1; continue

        if not line.strip():
            i += 1; continue

        if side_naerhed:
            side_naerhed -= 1
            if profile['page_noise_re'].match(line):
                i += 1; continue

        linje_header = _linje_header_1939(lines, i, profile)
        if linje_header:
            _flush_1939(posts, cur, pre_label); cur = None
            linje, forbrug = linje_header
            stamtavle_startet = True
            slaegtled = afsnit = None
            afsnit_frisk = False
            sidste_slaegtled_nr = None
            i += forbrug; continue

        if not stamtavle_startet and pre_label:
            m = profile['stamme_sektion_re'].match(line)
            if m:
                _flush_1939(posts, cur, pre_label); cur = None
                slug = re.sub(r'[^\wÆØÅæøå]+', '-', (m.group(1) or m.group(2)),
                              flags=re.UNICODE).strip('-')
                linje = f"{pre_label}-{slug}"
                afsnit = None
                afsnit_frisk = False
                i += 1; continue

        slaegtled_header = _slaegtled_header_1939(
            line, profile,
            fresh_page=(i > 0 and bool(profile['page_re'].match(lines[i - 1]))),
        )
        if slaegtled_header:
            _flush_1939(posts, cur, pre_label); cur = None
            slaegtled, ukendt = slaegtled_header
            afsnit = None
            afsnit_frisk = False
            if ukendt:
                ukendte_ordinals.append(slaegtled)
            else:
                slaegtled_nr = ordinal_to_int(slaegtled)
                if (sidste_slaegtled_nr is not None
                        and slaegtled_nr < sidste_slaegtled_nr):
                    slaegtled_fald += 1
                sidste_slaegtled_nr = slaegtled_nr
            i += 1; continue

        m = profile['afsnit_re'].match(line)
        if m:
            _flush_1939(posts, cur, pre_label); cur = None
            afsnit = _normaliser_romertal_1939(m.group(1), profile)
            afsnit_frisk = True
            i += 1; continue

        beskrivelse = _gruppebeskrivelse_1939(lines, i, profile)
        if beskrivelse:
            _flush_1939(posts, cur, pre_label); cur = None
            slug, forbrug = beskrivelse
            if not afsnit_frisk:
                # Roman mangler i OCR — beskrivelsen selv er gruppens trykte
                # id. Slug, ikke løbenummer: intet må tælles.
                afsnit = slug
            i += forbrug; continue

        post_start = _post_start_1939(line, profile)
        if post_start:
            m, usikker = post_start
            afsnit_frisk = False
            _flush_1939(posts, cur, pre_label)
            nr_label = m.group(2) + m.group(3)
            cur = {
                'linje': linje, 'nr': int(m.group(2)), 'nr_label': nr_label,
                'usikker': usikker, 'kuld': None, 'slaegtled': slaegtled,
                'afsnit': afsnit,
                'slaegtled_lokal': ordinal_to_int(slaegtled) if slaegtled else None,
                'slaegtled_gennem': None, 'aegteskab_kontekst': None,
                '_lines': [m.group(4)], '_pages': [page],
                '_linje_fra': i, '_linje_til': i + 1,
            }
            i += 1; continue

        if cur is None and profile['unnumbered_re'].match(line):
            unummererede += 1
            i += 1; continue

        if cur is not None:
            cur['_lines'].append(line.strip())
            cur['_linje_til'] = i + 1
        else:
            # Mellem strukturheader og første nummererede post er teksten en
            # gruppebeskrivelse, ikke en del af nogen persons kildetekst.
            kontekstlinjer += 1
        i += 1

    _flush_1939(posts, cur, pre_label)
    json.dump(posts, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write('\n')
    print(f'[segment] {len(posts)} poster', file=sys.stderr)
    _quality_report_1939(
        posts, unummererede, kontekstlinjer, ukendte_ordinals, slaegtled_fald,
        profile)
    return posts


# ---------------------------------------------------------------------------------------------
# Generel stamtavleprofil (7b L1a). Én segmenter for stamtavleafsnit, hvis layout ligner
# 2018-20's, men hvor linjens romertal ikke kan læses af LINJE_NAME (små bogstaver, en linje
# helt uden overskrift). Al udgaveviden bor i profilen; koden kender ingen slægt.
#
#   * Et romertal er en LINJE, når profilens `linje_romertal_kontekst` siger det: 'overskrift'
#     (næste betydende linje er en linjeoverskrift, `linje_overskrift_re`) eller 'sidehoved'
#     (sidens sidehoved nævner »<romertal> linje«; en side uden sidehoved, som en linjes
#     første side, bruger det næste sidehoved). Et romertal lig den aktive linje er aldrig en ny
#     linje. Alle andre romertal er KULD.
#   * Én-linjes-overskriften »<ordinal> slægtled, <romertal>, nr. a-b« giver slægtled og kuld;
#     den gælder kun fritstående (ikke en ombrudt henvisning i prosa).
#   * Et højere niveau annullerer de lavere (linje > slægtled > kuld > ægteskab), som i
#     build_header_manifest.
#   * `efterskrift_re` afslutter forrige post; derefter er hvert afsnit, der begynder med
#     `unummereret_post_re`, en unummereret post (afsnittet slutter ved en tom linje).
#     Øvrig tekst i efterskriften (billedtekst) placeres ikke, men tælles.
#   * Mellem poster finder en bred gate alle plausible strukturkandidater. Hver kandidat afgøres
#     af normaliseret linje-sha i profilens separate datafil som enten en bestemt overskriftstype
#     eller tekst. Manglende/ugyldig klassifikation bliver ulæst, lukker posten, annullerer kuld
#     og ægteskab og tælles i rapporten; afvigelser_fra_facit kræver 0.
#   * Efter første post gælder: ingen overskrift uden eksplicit klassifikation. Et heuristisk
#     regex-match på en ikke-kandidat bliver ulæst. Også efterskriften går gennem kandidatlågen;
#     billedtekster klassificeres som `billedtekst`, og en overskriftsfortsættelse (anden linje
#     af en ombrudt overskrift) som `overskriftsfortsaettelse` (kræver at ingen post er åben).
#   * KENDT REST: kandidatlågen ser ikke en lang (> struktur_kort_max_ord ord) ukendt overskrift
#     uden tegn og uden kendt ordforråd ved indrykning <= brødtekstindrykningen, og heller ikke en
#     kort overskrift, der ender på punktum o.l. Sådanne linjer klæber som almindelig tekst. Dem
#     fanger kun facit (antal poster/linjer) og de låste tal for uplacerede/kontekstlinjer.
# ---------------------------------------------------------------------------------------------
LINJE_OVERSKRIFT_GENEREL_RE = re.compile(
    r'^\s*(?:Den\s+\w+(?:\s+\w+){0,3}\s+linje(?:\s+af\s+\d{4})?|Linjen\s+\w+(?:\s+\w+){0,3})\s*$',
    re.I)
SIDEHOVED_LINJE_RE = re.compile(r'\b([IVXL]{1,6})\s+linje\s*$', re.I)
SIDEHOVED_GENEREL_RE = re.compile(r'^\s*\S.*\b[IVXL]{1,6}\s+linje\s*$', re.I)
SLAEGTLED_KULD_RE = re.compile(
    r'^\s*(\w+)\s+slægtled,\s*([IVXL]{1,6}),\s*nr\.\s*(\d{1,4})\s*[-–]\s*(\d{1,4})\.?\s*$')
AEGTESKAB_UDVIDET_RE = re.compile(
    r'^\s*((?:(?:af [\w ]+ ægteskab )?med .+)|(?:af \w+ eller \w+ ægteskab)):[\s\-–—]*$',
    re.I)
GRUPPEINDLEDNING_GENEREL_RE = re.compile(
    r'^(?=.{1,180}$)\s*Til(?:\s+[^\W\d_]+(?:-[^\W\d_]+)?){1,4}'
    r'\s+generation(?:\s+[^\W\d_]+(?:-[^\W\d_]+)?){1,6}:\s*$',
    re.I)
GRUPPEBESKRIVELSE_GENEREL_RE = re.compile(
    r'^(?=.{1,180}$)(?:'
    r'\s*(?:\S+\s+){0,8}\S+s\s+(?:børn|døtre|sønner|søn|datter)\b'
    r'(?:\s+\S+){0,12}:\s*|'
    r'\s{22,}(?:\S+\s+){0,8}\S+s\s+(?:børn|døtre|sønner|søn|datter)\b'
    r'(?:\s+\S+){0,12}(?<![.!?;,:])\s*)$',
    re.I)
GRUPPEOVERSKRIFT_GENEREL_RE = re.compile(
    r'^(?=.{1,180}$)(?:'
    r'\s*Til(?:\s+\S+){0,6}\s+generation(?:\s+\S+){0,10}:\s*|'
    r'\s{24,}Til(?:\s+\S+){0,6}\s+generation(?:\s+\S+){0,10}'
    r'(?<![.!?;,:])\s*|'
    r'\s*(?:\S+\s+){0,8}\S+s(?:\s+\S+){1,13}:\s*|'
    r'\s{24,}(?:\S+\s+){0,8}\S+s(?:\s+\S+){1,13}'
    r'(?<![.!?;,:])\s*)$',
    re.I)
EFTERSKRIFT_RE = re.compile(r'^\s*Endvidere\s+forekommer\b.*:\s*$', re.I)
UNUMMERERET_POST_RE = re.compile(r'^\s*[A-ZÆØÅ]\w*(?:\s+\w+){1,4}\s+[–-]\s+\S')
STRUKTURORDFORRAAD_GENEREL_RE = re.compile(
    r'(?:\b(?:slægtled|generation|ægteskab)\b|'
    r'\S+s\s+(?:børn|døtre|sønner|søn|datter)\b|'
    r'^\s*Endvidere\s+forekommer\b)',
    re.I,
)
STRUKTURKLASSIFIKATIONSTYPER = frozenset({
    'tekst', 'slaegtled', 'slaegtled_kuld', 'aegteskab',
    'gruppeindledning', 'gruppebeskrivelse', 'efterskrift',
    'billedtekst', 'overskriftsfortsaettelse',
})


def _ingen_dubletter(par):
    noegler = [k for k, _ in par]
    if len(noegler) != len(set(noegler)):
        raise ValueError('duplikeret nøgle i strukturklassifikationer')
    return dict(par)


def _load_strukturklassifikationer(path):
    """Læs den lukkede sha256 -> type-liste; profildata må aldrig rumme linjetekst."""
    data = json.loads(Path(path).read_text(encoding='utf-8'),
                      object_pairs_hook=_ingen_dubletter)
    if not isinstance(data, dict) or set(data) != {'bog'}:
        raise ValueError('strukturklassifikationer skal have præcis sektionen bog')
    klassifikationer = data['bog']
    if not isinstance(klassifikationer, dict):
        raise ValueError('strukturklassifikationssektion skal være et JSON-objekt')
    for sha256, art in klassifikationer.items():
        if (not re.fullmatch(r'[0-9a-f]{64}', sha256)
                or art not in STRUKTURKLASSIFIKATIONSTYPER):
            raise ValueError('ugyldig strukturklassifikation')
    return dict(klassifikationer)


def _load_stamtavleafsnit(path):
    """Læs sidegrænser og den låste rækkefølge af linjer efter tavlens slutmarkør."""
    data = json.loads(Path(path).read_text(encoding='utf-8'), object_pairs_hook=_ingen_dubletter)
    if not isinstance(data, dict) or set(data) != {
            'kode', 'side_fra', 'side_til', 'postsider', 'titel_sha256', 'stamfar_sha256',
            'slut_sha256', 'efterskrift'}:
        raise ValueError('ugyldig stamtavleafsnitsprofil')
    start, slut, sider = data['side_fra'], data['side_til'], data['postsider']
    if (type(start) is not int or type(slut) is not int or not isinstance(sider, list) or not sider
            or not all(type(side) is int and start <= side <= slut for side in sider)
            or sider != sorted(set(sider))
            or not isinstance(data['kode'], str) or not data['kode']):
        raise ValueError('ugyldige sidegrænser i stamtavleafsnitsprofil')

    def er_sha(sha):
        return isinstance(sha, str) and re.fullmatch(r'[0-9a-f]{64}', sha)

    if not all(er_sha(data[key]) for key in ('titel_sha256', 'stamfar_sha256', 'slut_sha256')):
        raise ValueError('ugyldig markør i stamtavleafsnitsprofil')
    if not isinstance(data['efterskrift'], list) or not all(
            isinstance(row, list) and len(row) == 2 and er_sha(row[0])
            and row[1] in ('unummereret', 'tekst', 'afsnit_slut') for row in data['efterskrift']):
        raise ValueError('ugyldig efterskrift i stamtavleafsnitsprofil')
    return data


class _LazyKlassifikationer(Mapping):
    """Indlæses først ved brug, så en defekt fil ikke vælter andre profiler ved import."""

    def __init__(self, path, load=_load_strukturklassifikationer):
        self._path = path
        self._load = load
        self._data = None

    def _hent(self):
        if self._data is None:
            self._data = self._load(self._path)
        return self._data

    def __getitem__(self, key):
        return self._hent()[key]

    def __iter__(self):
        return iter(self._hent())

    def __len__(self):
        return len(self._hent())


def _strukturkandidat(line, profile):
    """Sikker kandidatmetadata plus profilens klassifikation; aldrig normaliseret tekst."""
    normaliseret = norm(line)
    if not normaliseret:
        return None
    indrykning = len(line) - len(line.lstrip(' '))
    ordantal = len(normaliseret.split())
    kendt_form = bool(profile['struktur_kandidat_ordforraad_re'].search(line))
    kort_uden_sluttegn = (
        ordantal <= profile['struktur_kort_max_ord']
        and not normaliseret.endswith(tuple(profile['struktur_sluttegn']))
    )
    if not (indrykning > profile['broedtekst_indrykning']
            or kort_uden_sluttegn or kendt_form or normaliseret.endswith(':')):
        return None
    sha256 = hashlib.sha256(normaliseret.encode('utf-8')).hexdigest()
    return {
        'sha256': sha256,
        'indrykning': indrykning,
        'ordantal': ordantal,
        'klassifikation': profile['strukturklassifikationer'].get(sha256),
    }


def _klassificeret_struktur(line, profile, kandidat):
    """Returnér (art, match); ukendt type eller regex-uoverensstemmelse er fail-closed."""
    art = kandidat['klassifikation']
    if art is None:
        return 'ulaest', None
    if art in ('tekst', 'billedtekst', 'overskriftsfortsaettelse'):
        return art, None
    noegle = {
        'slaegtled': 'slaegtled_re',
        'slaegtled_kuld': 'slaegtled_kuld_re',
        'aegteskab': 'aegteskab_re',
        'gruppeindledning': 'gruppeindledning_re',
        'gruppebeskrivelse': 'gruppebeskrivelse_re',
        'efterskrift': 'efterskrift_re',
    }[art]
    match = profile[noegle].match(line)
    if match and art in ('slaegtled', 'slaegtled_kuld'):
        if ordinal_to_int(match.group(1)) is None or (
                art == 'slaegtled' and match.group(2) and ordinal_to_int(match.group(2)) is None):
            return 'ulaest', None
    return (art, match) if match else ('ulaest', None)


def _naeste_betydende(lines, k, profile):
    """Første linje fra k, der ikke er tom, sidemarkør eller støj efter profilens regel."""
    while k < len(lines):
        if not (profile['page_re'].match(lines[k]) or not lines[k].strip()
                or _is_profile_noise(lines, k, profile)):
            return k
        k += 1
    return None


def _sidehoved_romertal(lines, profile):
    """(linjeindeks, side, romertal|None) for hvert sidehoved (støj efter profilens regel)."""
    out = []
    side = None
    for i, line in enumerate(lines):
        m = profile['page_re'].match(line)
        if m:
            side = int(m.group(1))
            continue
        if line.strip() and _is_profile_noise(lines, i, profile):
            naevnt = profile['sidehoved_linje_re'].search(line)
            out.append((i, side, naevnt.group(1).upper() if naevnt else None))
    return out


def _romertal_som_linje(lines, i, roman, profile, sidehoveder, side, aktiv_linje):
    """('overskrift', sidste overskriftsindeks) | ('sidehoved', i) | (None, i)."""
    kontekster = profile['linje_romertal_kontekst']
    if 'overskrift' in kontekster:
        j = _naeste_betydende(lines, i + 1, profile)
        if j is not None and profile['linje_overskrift_re'].match(lines[j]):
            return 'overskrift', j
    if 'sidehoved' in kontekster and roman != aktiv_linje:
        egne = [r for _k, s, r in sidehoveder if s == side]
        senere = [r for k, _s, r in sidehoveder if k > i]
        naevnt = egne[0] if egne else (senere[0] if senere else None)
        if naevnt == roman:
            return 'sidehoved', i
    return None, i


def _fritstaaende(lines, i, profile):
    """Står linjen alene: forrige linje er tom, en sidemarkør eller støj (ikke ombrudt prosa)."""
    if i == 0:
        return True
    forrige = lines[i - 1]
    return (not forrige.strip() or bool(profile['page_re'].match(forrige))
            or _is_profile_noise(lines, i - 1, profile))


def _heuristisk_struktur(lines, i, line, profile):
    """Efter første post må ingen overskrift læses uden eksplicit klassifikation: matcher en
    ikke-kandidat et heuristisk overskriftsudtryk, er den ulæst."""
    m = profile['slaegtled_kuld_re'].match(line)
    if m and ordinal_to_int(m.group(1)) is not None and _fritstaaende(lines, i, profile):
        return True
    return any(profile[noegle].match(line) for noegle in (
        'slaegtled_re', 'aegteskab_re', 'gruppeindledning_re', 'gruppebeskrivelse_re',
        'gruppeoverskrift_re', 'efterskrift_re'))


def stamtavle_forloeb(lines, profile, kandidatlog=None):
    """Klassificér hver linje efter den generelle stamtavleprofil: [(indeks, art, data)].

    Fælles for segmenteren og overskriftsmanifestet (build_header_manifest), så de læser
    overskrifterne ens. Arter: side, linje, kuld, slaegtled, slaegtled_kuld, aegteskab,
    gruppeindledning, gruppebeskrivelse, efterskrift, post, unummereret, afsnit_slut,
    unummereret_foer, ulaest, tekst, kontekst, uplaceret.
    """
    sidehoveder = _sidehoved_romertal(lines, profile)
    out = []
    side = linje = None
    post_aaben = efterskrift = afsnit_aabent = har_set_post = False
    stamtavleafsnit = profile.get('stamtavleafsnit')
    i_afsnit = foerpost_aaben = titel_set = False
    afsnit_sideindeks = efterskrift_pos = None
    forbrugt = set()
    for i, line in enumerate(lines):
        m = profile['page_re'].match(line)
        if m:
            side = int(m.group(1))
            out.append((i, 'side', side))
            i_afsnit = bool(stamtavleafsnit and stamtavleafsnit['side_fra'] <= side <= stamtavleafsnit['side_til'])
            if i_afsnit:
                afsnit_sideindeks = i
            if i_afsnit and side == stamtavleafsnit['side_fra']:
                linje = None
                post_aaben = efterskrift = afsnit_aabent = False
            elif i_afsnit and side in stamtavleafsnit['postsider'] and linje != stamtavleafsnit['kode']:
                out.append((i, 'ulaest', None))
            continue
        if i in forbrugt:
            continue
        if i_afsnit:
            linje_sha = hashlib.sha256(norm(line).encode('utf-8')).hexdigest()
            if side == stamtavleafsnit['side_fra'] and linje_sha == stamtavleafsnit['titel_sha256']:
                linje = stamtavleafsnit['kode']
                titel_set = True
                out.append((i, 'linje', {'roman': linje, 'via': 'kapiteloverskrift', 'til': i}))
            if side not in stamtavleafsnit['postsider']:
                continue
            if efterskrift_pos is not None:
                if not line.strip():
                    if afsnit_aabent:
                        afsnit_aabent = False
                        out.append((i, 'afsnit_slut', None))
                    continue
                efterskrift_regler = stamtavleafsnit['efterskrift']
                if efterskrift_pos >= len(efterskrift_regler) or linje_sha != efterskrift_regler[efterskrift_pos][0]:
                    afsnit_aabent = False
                    out.append((i, 'ulaest', None))
                    continue
                art = efterskrift_regler[efterskrift_pos][1]
                efterskrift_pos += 1
                if art == 'tekst' and not afsnit_aabent:
                    art = 'ulaest'
                afsnit_aabent = art in ('tekst', 'unummereret')
                out.append((i, art, None))
                continue
            if linje_sha == stamtavleafsnit['slut_sha256']:
                post_aaben = efterskrift = afsnit_aabent = foerpost_aaben = False
                efterskrift_pos = 0
                out.append((i, 'efterskrift', None))
                continue
            if linje_sha == stamtavleafsnit['stamfar_sha256']:
                foerpost_aaben = har_set_post = True
                out.append((i, 'unummereret_foer', None))
                continue
            if foerpost_aaben:
                if line.strip():
                    out.append((i, 'tekst', None))
                    continue
                foerpost_aaben = False
                out.append((i, 'afsnit_slut', None))
        if not line.strip():
            if afsnit_aabent:
                afsnit_aabent = False
                out.append((i, 'afsnit_slut', None))
            continue
        if _is_profile_noise(lines, i, profile):
            continue
        m = profile['romertal_re'].match(line)
        if m:
            roman = m.group(1)
            via, slut = (None, i) if i_afsnit else _romertal_som_linje(
                lines, i, roman, profile, sidehoveder, side, linje)
            post_aaben = efterskrift = afsnit_aabent = False
            if via:
                linje = roman
                forbrugt.update(range(i + 1, slut + 1))
                out.append((i, 'linje', {'roman': roman, 'via': via, 'til': slut}))
            else:
                out.append((i, 'kuld', {'roman': roman}))
            continue
        if profile['linje_overskrift_re'].match(line):
            post_aaben = efterskrift = afsnit_aabent = False
            out.append((i, 'ulaest', None))
            continue
        post_start = profile['post_re'].match(line)
        if post_start:
            efterskrift = afsnit_aabent = False
            post_aaben = True
            har_set_post = True
            out.append((i, 'post', post_start))
            continue
        if efterskrift and profile['unummereret_post_re'].match(line):
            afsnit_aabent = True
            out.append((i, 'unummereret', None))
            continue

        kandidat = _strukturkandidat(line, profile) if har_set_post else None
        if kandidat is not None:
            if kandidatlog is not None:
                kandidatlog.append({k: kandidat[k] for k in ('sha256', 'indrykning', 'ordantal')})
            art, m = _klassificeret_struktur(line, profile, kandidat)
            if art == 'billedtekst' and not (efterskrift and not afsnit_aabent):
                art = 'ulaest'
            elif art == 'overskriftsfortsaettelse' and (post_aaben or efterskrift):
                art = 'ulaest'
            if art == 'tekst':
                out.append((i, 'tekst' if (post_aaben or afsnit_aabent)
                            else ('uplaceret' if efterskrift else 'kontekst'), None))
                continue
            if art == 'billedtekst':
                out.append((i, 'uplaceret', None))
                continue
            if art == 'overskriftsfortsaettelse':
                out.append((i, 'kontekst', None))
                continue
            efter_post = post_aaben
            post_aaben = efterskrift = afsnit_aabent = False
            if art == 'efterskrift':
                efterskrift = True
                out.append((i, art, None))
            elif art in ('gruppeindledning', 'gruppebeskrivelse'):
                out.append((i, art, {'match': m, 'efter_post': efter_post}))
            else:
                out.append((i, art, m))
            continue

        if har_set_post:
            if _heuristisk_struktur(lines, i, line, profile):
                post_aaben = efterskrift = afsnit_aabent = False
                out.append((i, 'ulaest', None))
                continue
        else:
            m = profile['slaegtled_kuld_re'].match(line)
            if m and ordinal_to_int(m.group(1)) is not None and _fritstaaende(lines, i, profile):
                post_aaben = efterskrift = afsnit_aabent = False
                out.append((i, 'slaegtled_kuld', m))
                continue
            for art, noegle in (
                    ('slaegtled', 'slaegtled_re'),
                    ('aegteskab', 'aegteskab_re'),
                    ('gruppeindledning', 'gruppeindledning_re'),
                    ('gruppebeskrivelse', 'gruppebeskrivelse_re')):
                m = profile[noegle].match(line)
                if m:
                    break
            if m:
                event_data = ({'match': m, 'efter_post': post_aaben}
                              if art in ('gruppeindledning', 'gruppebeskrivelse') else m)
                post_aaben = efterskrift = afsnit_aabent = False
                out.append((i, art, event_data))
                continue
            if profile['gruppeoverskrift_re'].match(line):
                post_aaben = efterskrift = afsnit_aabent = False
                out.append((i, 'ulaest', None))
                continue
            if profile['efterskrift_re'].match(line):
                post_aaben = afsnit_aabent = False
                efterskrift = True
                out.append((i, 'efterskrift', None))
                continue
            if (post_aaben or efterskrift) and line.rstrip().endswith(':'):
                post_aaben = efterskrift = afsnit_aabent = False
                out.append((i, 'ulaest', None))
                continue
        if post_aaben or afsnit_aabent:
            out.append((i, 'tekst', None))
        elif efterskrift:
            out.append((i, 'uplaceret', None))
        else:
            out.append((i, 'kontekst', None))
    if afsnit_sideindeks is not None and (
            not titel_set or efterskrift_pos != len(stamtavleafsnit['efterskrift'])):
        out.append((afsnit_sideindeks, 'ulaest', None))
    return out


def strukturkandidater(lines, profile):
    """Kandidater fra samme forløb som segmenteren, uden linjetekst eller linjenumre."""
    kandidater = []
    stamtavle_forloeb(lines, profile, kandidatlog=kandidater)
    return kandidater


def _flush_generel(posts, cur):
    if not cur or not cur.get('_lines'):
        return
    sider = cur.pop('_pages')
    cur['sider'] = str(sider[0]) if sider[0] == sider[-1] else f'{sider[0]}-{sider[-1]}'
    # Unummererede poster har ingen trykt adresse; deres nøgle dannes nedstrøms af navnefrie
    # værdier (anker til en nummereret post + unummereret_nr).
    cur['lokal_id'] = (f"{cur['linje']}.{cur['nr_label']}"
                       if cur['postklasse'] == 'nummereret' and cur.get('linje') else None)
    cur['raw_text'] = norm(' '.join(cur.pop('_lines')))
    cur['linjer'] = {'fra': cur.pop('_linje_fra'), 'til': cur.pop('_linje_til')}
    posts.append(cur)


def _rapport_generel(posts, linje_via, ulaeste, kontekst, uplaceret):
    """Kun tal, romertal og lokal_id'er — aldrig posttekst."""
    nummererede = [p for p in posts if p['postklasse'] == 'nummereret']
    pr_linje, dubletter, huller, fald = {}, {}, {}, 0
    by_linje = {}
    for p in nummererede:
        if p['linje']:
            by_linje.setdefault(p['linje'], []).append(p)
    for lin, ps in by_linje.items():
        pr_linje[lin] = len(ps)
        labels = [p['nr_label'] for p in ps]
        d = sorted({l for l in labels if labels.count(l) > 1})
        if d:
            dubletter[lin] = d
        base = sorted({p['nr'] for p in ps})
        h = [n for n in range(base[0], base[-1] + 1) if n not in set(base)]
        if h:
            huller[lin] = h
        forrige = None
        for p in ps:
            if p['slaegtled_lokal'] is None:
                continue
            if forrige is not None and p['slaegtled_lokal'] < forrige:
                fald += 1
            forrige = p['slaegtled_lokal']
    return {
        'poster': len(nummererede),
        'unummererede': len(posts) - len(nummererede),
        'pr_linje': dict(sorted(pr_linje.items())),
        'linje_via': linje_via,
        'poster_uden_linje': sum(1 for p in nummererede if not p['linje']),
        'poster_uden_slaegtled': sum(1 for p in nummererede if p['slaegtled'] is None),
        'ulaeste_overskrifter': ulaeste,
        'kontekstlinjer': kontekst,
        'uplacerede_linjer': uplaceret,
        'dubletter': dubletter,
        'huller': huller,
        'slaegtled_fald': fald,
    }


def segmenter_stamtavle_generel(lines, profile):
    """(poster, rapport) for den generelle stamtavleprofil; rapporten har kun tal."""
    posts = []
    linje = slaegtled = kuld = marr = None
    slaegtled_lokal = slaegtled_gennem = None
    side = cur = efter = None
    foerpost = None
    unummereret_nr = 0
    linje_via = {}
    ulaeste = []
    kontekst = uplaceret = 0

    def luk():
        nonlocal cur
        _flush_generel(posts, cur)
        cur = None

    for i, art, data in stamtavle_forloeb(lines, profile):
        if art == 'side':
            side = data
            continue
        if art == 'tekst':
            cur['_lines'].append(lines[i].strip())
            cur['_linje_til'] = i + 1
            if cur['_pages'][-1] != side:
                cur['_pages'].append(side)
            continue
        if art == 'kontekst':
            kontekst += 1
            continue
        if art == 'uplaceret':
            uplaceret += 1
            continue
        luk()
        if art == 'linje':
            linje = data['roman']
            linje_via[linje] = data['via']
            slaegtled = kuld = marr = slaegtled_lokal = slaegtled_gennem = None
        elif art == 'kuld':
            kuld, marr = data['roman'], None
        elif art in ('slaegtled', 'slaegtled_kuld'):
            slaegtled = data.group(1)
            slaegtled_lokal = ordinal_to_int(data.group(1))
            slaegtled_gennem = (ordinal_to_int(data.group(2))
                                if art == 'slaegtled' and data.group(2) else None)
            kuld = data.group(2) if art == 'slaegtled_kuld' else None
            marr = None
        elif art == 'aegteskab':
            marr = norm(data.group(1))
        elif art in ('gruppeindledning', 'gruppebeskrivelse') and data['efter_post']:
            kuld = marr = None
        elif art == 'efterskrift':
            nummererede = [p for p in posts if p['postklasse'] == 'nummereret']
            efter = nummererede[-1]['lokal_id'] if nummererede else None
            unummereret_nr = 0
        elif art == 'ulaest':
            ulaeste.append(i + 1)
            kuld = marr = None
        elif art == 'post':
            if foerpost is not None:
                if linje and data.group(2) + data.group(3) == '1':
                    foerpost['foer_lokal_id'] = f'{linje}.1'
                foerpost = None
            cur = {'linje': linje, 'nr': int(data.group(2)), 'nr_label': data.group(2) + data.group(3),
                   'usikker': bool(data.group(1)), 'kuld': kuld, 'slaegtled': slaegtled,
                   'slaegtled_lokal': slaegtled_lokal, 'slaegtled_gennem': slaegtled_gennem,
                   'aegteskab_kontekst': marr, 'postklasse': 'nummereret',
                   '_lines': [data.group(4)], '_pages': [side], '_linje_fra': i, '_linje_til': i + 1}
        elif art in ('unummereret', 'unummereret_foer'):
            anker = {'unummereret_nr': 1}
            if art == 'unummereret':
                unummereret_nr += 1
                anker = {'efter_lokal_id': efter, 'unummereret_nr': unummereret_nr}
            cur = {'linje': linje, 'nr': None, 'nr_label': None, 'usikker': False, 'kuld': None,
                   'slaegtled': None, 'slaegtled_lokal': None, 'slaegtled_gennem': None,
                   'aegteskab_kontekst': None, 'postklasse': 'unummereret',
                   **anker,
                   '_lines': [lines[i].strip()], '_pages': [side], '_linje_fra': i, '_linje_til': i + 1}
            if art == 'unummereret_foer':
                foerpost = cur
    luk()
    return posts, _rapport_generel(posts, linje_via, ulaeste, kontekst, uplaceret)


FACIT_TOTALER = ('poster', 'unummererede', 'uplacerede_linjer', 'kontekstlinjer')
STRUKTUR_SKAL_VAERE_NUL = ('poster_uden_linje', 'poster_uden_slaegtled', 'ulaeste_overskrifter',
                           'slaegtled_fald', 'dubletter', 'huller')


def afvigelser_fra_facit(rapport, facit):
    """Afvigelser mellem en tør segmentering og facit ({totaler + antal pr. linje}).

    Ud over facits tal kræves 0 i strukturtællingerne: en ulæst overskrift, en post uden linje
    eller slægtled, et slægtledsfald, en dublet eller et hul er altid en afvigelse — tallene alene
    kan ikke se en post, der er placeret forkert inden for den rigtige linje."""
    afv = []

    def tjek(felt, forventet, faktisk):
        if forventet != faktisk:
            afv.append({'felt': felt, 'forventet': forventet, 'faktisk': faktisk})

    for felt in FACIT_TOTALER:
        if felt in facit:
            tjek(felt, facit[felt], rapport[felt])
    linjer = {k: v for k, v in facit.items() if k not in FACIT_TOTALER}
    for lin in sorted(set(linjer) | set(rapport['pr_linje'])):
        tjek(lin, linjer.get(lin, 0), rapport['pr_linje'].get(lin, 0))
    for felt in STRUKTUR_SKAL_VAERE_NUL:
        v = rapport[felt]
        antal = v if isinstance(v, int) else (sum(len(x) for x in v.values()) if isinstance(v, dict)
                                              else len(v))
        tjek(felt, 0, antal)
    return afv


def _segment_stamtavle_generel(lines, profile):
    posts, rapport = segmenter_stamtavle_generel(lines, profile)
    if rapport['ulaeste_overskrifter']:
        raise SystemExit('SEGMENT_STRUKTUR_ULAEST')
    json.dump(posts, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write('\n')
    print(f"[segment-generel] {rapport['poster']} nummererede poster, "
          f"{rapport['unummererede']} unummererede", file=sys.stderr)
    for lin, antal in rapport['pr_linje'].items():
        print(f"[segment-generel] linje {lin} ({rapport['linje_via'].get(lin)}): {antal} poster",
              file=sys.stderr)
    for felt in STRUKTUR_SKAL_VAERE_NUL + ('kontekstlinjer', 'uplacerede_linjer'):
        print(f'[segment-generel] {felt}: {rapport[felt]}', file=sys.stderr)
    return posts


# Profilen er den eneste udgave-dispatch. Regexer og adfærdsforskelle er
# deklareret her, så nye boglayout ikke sniger sig ind som spredte årstals-if'er.
UDGAVE_PROFILER = {
    '2018-20': {
        'segmenter': _segment_2018_20,
        'page_re': PAGE_RE,
        'post_re': POST_RE,
        'slaegtled_re': SLGT_RE,
        'filter_page_noise': False,
        'post_requires_spaerret_navn': False,
        'lokal_id_dele': ('linje', 'nr_label'),
        'noise_rule': 'anywhere',
        'noise_re': NOISE_RE,
        'page_header_re': NOISE_RE,
    },
    '1939': {
        'segmenter': _segment_1939,
        'page_re': PAGE_RE,
        'post_re': POST_1939_RE,
        'slaegtled_re': SLGT_1939_RE,
        'afsnit_re': AFSNIT_1939_RE,
        'linje_named_re': LINJE_NAMED_1939_RE,
        'linje_roman_re': LINJE_ROMAN_1939_RE,
        'linje_roman_prefix_re': LINJE_ROMAN_PREFIX_1939_RE,
        'linje_wrapped_tail_re': LINJE_WRAPPED_TAIL_1939_RE,
        'linje_blok_roman_re': LINJE_BLOK_ROMAN_1939_RE,
        'linje_navn_re': LINJE_NAVN_1939_RE,
        'sidehenvisning_re': SIDEHENVISNING_1939_RE,
        'gruppebeskrivelse_re': GRUPPEBESKRIVELSE_1939_RE,
        'stamme_sektion_re': STAMME_SEKTION_1939_RE,
        'pre_linje_label': 'Stamme',
        'page_noise_re': PAGE_NOISE_1939_RE,
        'unnumbered_re': UNNUMBERED_1939_RE,
    'spaerret_navn_re': SPAERRET_NAVN_1939_RE,
        'calamari_short_post_header_re': CALAMARI_SHORT_POST_HEADER_1939_RE,
        'dato_fortsaettelse_re': DATO_FORTSAETTELSE_1939_RE,
        'kildelinje_re': KILDELINJE_1939_RE,
        'navnloest_barn_re': NAVNLOEST_BARN_1939_RE,
        'rent_spoergsmaalstegn_re': RENT_SPOERGSMAALSTEGN_1939_RE,
        'indledning_oversigt_re': INDLEDNING_OVERSIGT_1939_RE,
        'uplaceret_oversigt_re': UPLACERET_OVERSIGT_1939_RE,
        'ordinals': ORDINALER_1939,
        'roman_ocr': {'IIL': 'III', 'IL': 'II', 'VIL': 'VII'},   # L<->I-forveksling, kun kendte former
        'page_noise_window': 2,
        'filter_page_noise': True,
        'post_requires_spaerret_navn': True,
        'lokal_id_dele': ('linje', 'slaegtled', 'afsnit?', 'nr_label'),
    },
}

# V2 er bevidst en separat profil. Den kalder 1939-v1 som sort boks for de
# nummererede poster og kan derfor ikke ændre deres afgrænsning eller tekst.
UDGAVE_PROFILER['1939-v2'] = {
    **UDGAVE_PROFILER['1939'],
    'segmenter': _segment_1939_v2,
    'base_profile': UDGAVE_PROFILER['1939'],
    'lokal_id_dele_unummereret':
        ('linje', 'slaegtled', 'afsnit?', 'U-position'),
}

# 2018-20-v2 (A6b) adskiller sig KUN ved støjreglen: sidehoveder fjernes, prosa
# midt på en side bevares. '2018-20' er CLI-default og forbliver v1.
UDGAVE_PROFILER['2018-20-v2'] = {
    **UDGAVE_PROFILER['2018-20'],
    'noise_rule': 'page_header',
}

# 2018-20-r2 (7b L1a): udgavens nyere stamtavleafsnit gennem den generelle segmenter. Linjens
# romertal læses af linje_overskrift_re eller sidehovedet (aldrig af LINJE_NAME); både
# støj- og sidehovedmatchere er profildata. De eksisterende profiler og deres segmentere er
# uændrede.
UDGAVE_PROFILER['2018-20-r2'] = {
    'segmenter': _segment_stamtavle_generel,
    'page_re': PAGE_RE,
    'post_re': POST_RE,
    'slaegtled_re': SLGT_RE,
    'romertal_re': ROMAN_RE,
    'aegteskab_re': AEGTESKAB_UDVIDET_RE,
    'noise_rule': 'page_header',
    'noise_re': SIDEHOVED_GENEREL_RE,
    'page_header_re': SIDEHOVED_GENEREL_RE,
    'linje_overskrift_re': LINJE_OVERSKRIFT_GENEREL_RE,
    'linje_romertal_kontekst': ('overskrift', 'sidehoved'),
    'sidehoved_linje_re': SIDEHOVED_LINJE_RE,
    'slaegtled_kuld_re': SLAEGTLED_KULD_RE,
    # Kapiteloverskriften er stamtavlens øverste anker. Koden identificerer skema-entryen.
    'stamtavleafsnit': _LazyKlassifikationer(
        Path(__file__).resolve().parent.parent / 'references' / 'segment-profiles'
        / 'stamtavleafsnit-2018-20-r2.json', _load_stamtavleafsnit
    ),
    'gruppeindledning_re': GRUPPEINDLEDNING_GENEREL_RE,
    'gruppebeskrivelse_re': GRUPPEBESKRIVELSE_GENEREL_RE,
    'gruppeoverskrift_re': GRUPPEOVERSKRIFT_GENEREL_RE,
    'efterskrift_re': EFTERSKRIFT_RE,
    'unummereret_post_re': UNUMMERERET_POST_RE,
    'broedtekst_indrykning': 21,
    'struktur_kort_max_ord': 9,
    'struktur_sluttegn': '.!?;',
    'struktur_kandidat_ordforraad_re': STRUKTURORDFORRAAD_GENEREL_RE,
    'strukturklassifikationer': _LazyKlassifikationer(
        Path(__file__).resolve().parent.parent / 'references' / 'segment-profiles'
        / 'strukturklassifikationer-2018-20-r2.json'
    ),
    'filter_page_noise': False,
    'post_requires_spaerret_navn': False,
    'lokal_id_dele': ('linje', 'nr_label'),
    'lokal_id_dele_unummereret': ('efter_lokal_id', 'unummereret_nr'),
}


def _evidence_ledger(source_text):
    """Emit source clauses without turning printed locators into record identity.

    A record occurrence is local to this rendition.  ``record_key`` remains
    null until a reviewer accepts an anchor in the private evidence layer.
    """
    clauses = []
    observations = []
    offset = 0
    occurrence_counter = 0
    current_occurrence = None
    for raw_line in source_text.splitlines(True):
        line_end = offset + len(raw_line)
        line = raw_line.rstrip('\r\n')
        classification = 'record_text'
        observation_ids = []
        if not line.strip() or PAGE_RE.match(line):
            classification = 'layout'
        elif (LINJE_NAME.search(line) or ROMAN_RE.match(line) or SLGT_RE.match(line)
              or MARR_RE.match(line)):
            classification = 'structural_header'
            observation_id = 'obs-%08x' % offset
            observation_ids = [observation_id]
            observation = {
                'observation_id': observation_id,
                'kind': 'structural_header',
                'verbatim_text': line,
                'span': {'char_from': offset, 'char_to': offset + len(line)},
            }
            generation = SLGT_RE.match(line)
            if generation:
                observation.update({
                    'kind': 'printed_generation_header',
                    'generation_label_raw': generation.group(1),
                    'generation_local': ordinal_to_int(generation.group(1)),
                    'generation_global': (ordinal_to_int(generation.group(2))
                                          if generation.group(2) else None),
                })
            observations.append(observation)
            current_occurrence = None
        elif POST_RE.match(line) or POST_1939_RE.match(line):
            occurrence_counter += 1
            current_occurrence = 'occ-%s-%04d' % (
                hashlib.sha256(source_text.encode('utf-8')).hexdigest()[:12], occurrence_counter)
        if classification == 'record_text' and current_occurrence is None:
            # Unclassified prose is preserved as a distinct, unanchored source occurrence.
            occurrence_counter += 1
            current_occurrence = 'occ-%s-%04d' % (
                hashlib.sha256(source_text.encode('utf-8')).hexdigest()[:12], occurrence_counter)
        clauses.append({
            'char_from': offset, 'char_to': line_end, 'classification': classification,
            'observation_ids': observation_ids, 'record_key': None,
            'occurrence_id': current_occurrence or 'layout-%08x' % offset,
        })
        offset = line_end
    return {
        'schema_version': '1.0',
        'source_length': len(source_text),
        'clauses': clause_ledger.build_ledger(source_text, clauses),
        'observations': observations,
        # No source_record exists until an explicit anchor decision.  Keeping
        # this empty is fail-closed and prevents accidental locator identity.
        'record_placements': [],
    }


def main(path, udgave=None, emit_evidence_ledger=None):
    profile = UDGAVE_PROFILER[udgave or '2018-20']
    source_text = open(path, encoding='utf-8', errors='replace').read()
    posts = profile['segmenter'](source_text.splitlines(), profile)
    if emit_evidence_ledger:
        json.dump(_evidence_ledger(source_text),
                  open(emit_evidence_ledger, 'w', encoding='utf-8'),
                  ensure_ascii=False, indent=2)
    return posts


if __name__ == '__main__':
    if len(sys.argv) == 2:
        main(sys.argv[1])
    elif len(sys.argv) == 4 and sys.argv[2] == '--emit-evidence-ledger':
        main(sys.argv[1], emit_evidence_ledger=sys.argv[3])
    elif (len(sys.argv) == 6 and sys.argv[2] == '--udgave'
          and sys.argv[3] in ('1939', '1939-v2')
          and sys.argv[4] == '--emit-evidence-ledger'):
        main(sys.argv[1], udgave=sys.argv[3], emit_evidence_ledger=sys.argv[5])
    elif (len(sys.argv) == 4 and sys.argv[2] == '--udgave'
          and sys.argv[3] in ('1939', '1939-v2', '2018-20-v2', '2018-20-r2')):
        main(sys.argv[1], udgave=sys.argv[3])
    else:
        sys.exit('brug: segment.py raw.txt [--udgave 1939|1939-v2|2018-20-v2|2018-20-r2] '
                 '[--emit-evidence-ledger ledger.json] > posts.json')
