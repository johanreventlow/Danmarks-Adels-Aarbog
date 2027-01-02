#!/usr/bin/env python3
"""Opdigtede slægter til prøvebasen: lige så mange og lige så rodede som de rigtige (docs/database-current-state.md).

python3 lav_data.py > data.sql    Samme data hver gang (fast frø). Alt er opdigtet; kun de største byer i steder.csv findes.
"""
import csv
import random
import sys
from collections import defaultdict
from pathlib import Path

r = random.Random(1902)
NU = 2027

# navn, slug, kilde, personer i alt (cirka), første fødselsår, sidste led født før, linjer, andel uden køn, andel uden linje.
# »Ulvedal« har standardslægtens slug, som hjemmesiden kræver.
SLAEGTER = [
    ('Ulvedal', 'reventlow', 1, 1800, 1215, 2024, 6, 0.01, 0.01),
    ('Havmark', 'havmark', 8, 2450, 1290, 1929, 15, 0.30, 0.06),
    ('Egelykke', 'egelykke', 7, 150, 1480, 1948, 3, 0.22, 0.04),
    ('Tornhøj', 'tornhoej', 8, 62, 1380, 1640, 2, 0.05, 0.0),
    ('Askebo', 'askebo', 8, 44, 1420, 1610, 1, 0.05, 0.1),
    ('Birkedal', 'birkedal', 8, 31, 1350, 1560, 1, 0.0, 0.0),
]
AELDRE_UDGAVE = (3, 834, 1900)  # kilde, antal personer fra Ulvedal, der også står i den, og kun født før dette år

KILDER = {1: ('DAA 2018-20', 2020), 3: ('DAA 1939', 1939), 7: ('DAA 1948', 1948), 8: ('DAA 1929', 1929)}
MAEND = ('Ditlev Henrik Claus Detlev Conrad Christian Frederik Hans Joachim Iven Otto Cay Wulf Ernst Ludvig Carl Johan Peder Niels Erik '
         'Adam Georg Heinrich Gotfred Benedikt Emil Werner Holger Axel Anders').split()
KVINDER = ('Anna Margrethe Sophie Dorothea Ide Christine Magdalene Elisabeth Charlotte Louise Juliane Karen Mette Birgitte Anne Cathrine '
           'Øllegaard Ellen Benedicte Agnes Lucie Hedevig Abel Armgard Else Marie Frederikke Sybille').split()
FREMMEDE = 'Krag Winther Bech Lassen Holm Berg Toft Møller Lund Hjort Bruun Skov Quist Dahl Vind Klint Sandgaard Ørnfeldt Løvenhjelm'.split()
MAANEDER = 'jan. febr. marts april maj juni juli aug. sept. okt. nov. dec.'.split()
EMBEDER = ['amtmand', 'ritmester', 'oberst', 'kammerherre', 'hofjægermester', 'provst', 'landråd', 'generalmajor', 'gehejmeråd', 'domherre']
TITLER = ['greve', 'baron', 'kammerherre', 'godsejer', 'premierløjtnant', 'gehejmekonferensråd, overhofmester og ridder af flere ordener']

tabeller: dict[str, list[dict]] = defaultdict(list)


def ny(tabel: str, **felter) -> int:
    felter.setdefault('id', len(tabeller[tabel]) + 1)
    tabeller[tabel].append(felter)
    return felter['id']


def chance(p: float) -> bool:
    return r.random() < p


# ---------- Steder og godser ----------
def lav_steder():
    steder = {'by': [], 'sogn': [], 'gods': []}
    with open(Path(__file__).with_name('steder.csv'), encoding='utf-8') as f:
        raekker = list(csv.DictReader(f))
    for s in raekker:
        usikker = chance(0.12 if s['type'] == 'by' else 0.45)
        navn = s['navn'] + (' Sogn' if s['type'] == 'sogn' and chance(0.7) else '')
        steder[s['type']].append(ny('place', navn=navn, type=s['type'], lat=s['lat'], lon=s['lon'], koord_kilde=r.choice(['wikidata', 'redaktoer']),
                                    koord_sikkerhed='omtrentlig' if usikker else 'sikker'))
    amter = [ny('place', navn=f'{n} Amt', type='amt') for n in ('Vester', 'Øster', 'Nørre', 'Sønder')]
    for p in tabeller['place']:
        if p['type'] == 'sogn' and chance(0.6):
            p['parent_id'] = r.choice(amter)
    # Kirker i et sogn, og steder, ingen har fundet på kortet.
    for sogn in r.sample(steder['sogn'], 60):
        p = tabeller['place'][sogn - 1]
        steder['sogn'].append(ny('place', navn=p['navn'].replace(' Sogn', '') + ' Kirke', type='kirke', parent_id=sogn, lat=p['lat'], lon=p['lon'],
                                 koord_kilde='ukendt', koord_sikkerhed='omtrentlig'))
    steder['sogn'] += [ny('place', navn=n, type=None) for n in
                       ['ved Ulvsø', 'et slag i Flandern', 'Paris', 'paa Havet', 'i Felten', 'Batavia', 'St. Croix', 'Wien'] + [f'Ubekendt {i}' for i in range(72)]]
    godser = [ny('estate', navn=tabeller['place'][s - 1]['navn'], slags=r.choice([None, 'gård', 'stamhus', 'baroni', 'grevskab']), sted_id=s, godssted_id=s)
              for s in steder['gods']]
    while len(godser) < 469:  # godser uden sted på kortet; nogle med samme navn som et andet
        godser.append(ny('estate', navn=tabeller['estate'][r.randrange(200)]['navn'] + r.choice(['', ' Hovedgaard', ' (Holsten)'])))
    return steder, godser


# Steder bruges skævt: nogle få igen og igen, de fleste sjældent.
def skaevt(liste):
    return liste[int(len(liste) * r.random() ** 2)]


# ---------- Oplysninger med påstand, konklusion og kilde ----------
def dato(aar: int):
    """(rå tekst, tidligst, senest, kvalifikator) — som bøgerne skriver dem."""
    x = r.random()
    if x < 0.52:
        m, d = r.randint(1, 12), r.randint(1, 28)
        return f'{d}. {MAANEDER[m - 1]} {aar}', f'{aar:04}-{m:02}-{d:02}', f'{aar:04}-{m:02}-{d:02}', 'exact'
    if x < 0.78:
        return str(aar), f'{aar:04}-01-01', f'{aar:04}-12-31', 'exact'
    if x < 0.88:
        return f'o. {aar}', f'{aar - 5:04}-01-01', f'{aar + 5:04}-12-31', 'about'
    if x < 0.94:
        return f'før {aar}', None, f'{aar - 1:04}-12-31', 'before'
    return f'mellem {aar - 4} og {aar + 3}', f'{aar - 4:04}-01-01', f'{aar + 3:04}-12-31', 'between'


def paastand(art: str, maal: int, kilde: int, tekst=None, d=None, status='afklaret'):
    raa, fra, til, kval = d or (None,) * 4
    a = ny('assertion', target_type=art, target_id=maal, vaerdi_tekst=tekst, date_raw=raa, date_min=fra, date_max=til, date_qualifier=kval, uforanderlig=True)
    ny('conclusion', target_type=art, target_id=maal, valgt_assertion_id=a, status=status)
    ny('citation', assertion_id=a, source_id=kilde, side=str(r.randint(12, 480)), kvalitet='primær')
    return a


def faktum(subjekt: str, sid: int, type_: str, kilde: int, tekst=None, d=None, sted=None):
    f = ny('fact', subjekt_type=subjekt, subjekt_id=sid, faktatype=type_, sted_id=sted)
    status = 'omstridt' if type_ != 'navn' and chance(0.01) else 'afklaret'
    a = paastand('fact', f, kilde, tekst, d, status)
    if d and chance(0.03):  # en anden kilde er uenig
        aar = int(''.join(c for c in d[0][-4:] if c.isdigit()) or 1700)
        x = dato(aar + r.choice([-2, -1, 1, 3]))
        b = ny('assertion', target_type='fact', target_id=f, date_raw=x[0], date_min=x[1], date_max=x[2], date_qualifier=x[3], uforanderlig=True)
        ny('citation', assertion_id=b, source_id=kilde, side=str(r.randint(12, 480)), kvalitet='sekundær')
    return a


def relation(subjekt, sid, objekt, oid, rolle, kilde=None, **felter):
    i = ny('relation', subjekt_type=subjekt, subjekt_id=sid, objekt_type=objekt, objekt_id=oid, rolle=rolle, **felter)
    if kilde:
        paastand('relation', i, kilde, rolle)
    return i


# ---------- Personer ----------
class P:
    def __init__(s, slaegt, koen, foedt, kilde, efternavn=None):
        s.slaegt, s.koen, s.foedt, s.kilde = slaegt, koen, foedt, kilde
        ud = MAEND if koen == 'mand' else KVINDER
        s.fornavn = ' '.join(r.sample(ud, 1 + (foedt > 1600) * r.choice([0, 1, 1, 2]) + (foedt > 1750 and chance(0.04)) * 5))
        s.navn = f'{s.fornavn} {efternavn}' if efternavn else s.fornavn
        alder = 0 if chance(0.07) else min(95, max(1, int(r.gauss(58, 19))))
        s.doed = foedt + alder if foedt + alder < NU else None
        s.levende = s.doed is None and foedt > 1917
        s.linje, s.led, s.bo = None, 0, None
        s.id = ny('person', levende=s.levende, privat=chance(0.006), staged=chance(0.004), koen=koen)
        s.familier = []


def oplys(p: P, steder, kilde=None, pid=None, skriv=lambda d: d):
    """Livets oplysninger, med de huller, bøgerne har."""
    kilde, pid, bo = kilde or p.kilde, pid or p.id, p.bo or r.choice(steder['sogn'])
    gammel = p.foedt < 1550
    sted = lambda: bo if chance(0.45) else skaevt(steder['by']) if chance(0.4) else skaevt(steder['sogn'] + steder['gods'])
    faktum('person', pid, 'navn', kilde, p.navn)
    if chance(0.3 if gammel else 0.84):
        faktum('person', pid, 'fødsel', kilde, d=skriv(dato(p.foedt)), sted=sted() if chance(0.08 if gammel else 0.55) else None)
    if p.doed and chance(0.4 if gammel else 0.86):
        faktum('person', pid, 'død', kilde, d=skriv(dato(p.doed)), sted=sted() if chance(0.1 if gammel else 0.6) else None)
        if chance(0.12):
            faktum('person', pid, 'begravelse', kilde, tekst='begr. i kirken' if chance(0.5) else None, sted=sted())
    if chance(0.1) and p.slaegt is not None:
        faktum('person', pid, 'titel', kilde, r.choice(TITLER))


def lav_slaegt(nr, navn, kilde, maal, start, slut, antal_linjer, uden_koen, uden_linje, steder, godser, ugifte):
    """Mandslinjen led for led fra stamfaderen, til antallet er nået. De nyeste led fylder mest, som i bøgerne."""
    led_i_alt = max(3, (slut - start) // 33)
    vaegt = [1 + 9 * i / led_i_alt for i in range(1, led_i_alt + 1)]
    fra = len(tabeller['person'])
    stam = P(nr, 'mand', start, kilde)
    stam.linje, stam.led = 0, 1
    faedre, medlemmer, linjer = [stam], [stam], 1
    for g in range(led_i_alt):
        mangler = maal * sum(vaegt[:g + 1]) / sum(vaegt) - (len(tabeller['person']) - fra)
        boern = []
        # Linjerne skiftes til at få børn, så den første ikke tager det hele.
        r.shuffle(faedre)
        i_linjen = defaultdict(int)
        for far in faedre:
            i_linjen[far.linje] += 1
            far.tur = i_linjen[far.linje]
        faedre.sort(key=lambda far: far.tur)
        for far in faedre:
            if mangler <= 0 and any(b.koen == 'mand' for b in boern):
                break
            antal = r.choice([1, 1, 1, 1, 1, 2, 2, 3]) if chance(0.985) else 4
            for o in range(antal):
                mor = vaelg_mor(far, kilde, ugifte, steder)
                fam = ny('family', type='ugift union' if chance(0.015) else 'vielse')
                for x, ordinal in ((far, o + 1), (mor, 1)):
                    medlem(fam, x, 'partner', ordinal)
                aar = far.foedt + r.randint(24, 34) + o * 7
                if chance(0.5):
                    faktum('family', fam, 'vielse', kilde, d=dato(aar), sted=skaevt(steder['sogn'] + steder['by']) if chance(0.45) else None)
                if aar > 1780 and chance(0.05):
                    faktum('family', fam, 'skilsmisse', kilde, d=dato(aar + 9))
                flok = min(15, int(r.expovariate(1 / 3.4)) + (1 if len(faedre) < 4 else 0))
                if not boern and far is faedre[-1]:
                    flok = max(flok, 2)
                for i in range(flok):
                    if aar + 1 + i * 2 >= slut:
                        break
                    b = P(nr, 'mand' if chance(0.52) or (len(faedre) < 3 and i == 0) else 'kvinde', aar + 1 + i * 2, kilde)
                    b.linje, b.led, b.bo = far.linje, far.led + 1, far.bo
                    if b.koen == 'mand' and linjer < antal_linjer and g >= 3 and chance(0.25):
                        b.linje, linjer = linjer, linjer + 1
                    medlem(fam, b, 'adopteret_barn' if b.foedt > 1850 and chance(0.02) else 'barn', i + 1)
                    boern.append(b)
                    mangler -= 1
                mangler -= 1
        medlemmer += boern
        faedre = [b for b in boern if b.koen == 'mand' and (b.doed or NU) - b.foedt > 24] or [b for b in boern if b.koen == 'mand'][:1]
        ugifte += [b for b in boern if b.koen == 'kvinde' and (b.doed or NU) - b.foedt > 22]
        if not faedre:
            break
    linjer_raekker(nr, navn, kilde, linjer, medlemmer, uden_linje, steder)
    for p in medlemmer:
        if p.bo is None or chance(0.15):
            p.bo = skaevt(steder['gods'])
        if chance(uden_koen):
            tabeller['person'][p.id - 1]['koen'] = None
    return medlemmer


def medlem(fam, p, rolle, ordinal):
    tabeller['family_member'].append(dict(family_id=fam, person_id=p.id, rolle=rolle, ordinal=ordinal,
                                          konfidens=r.choices(['sikker', 'sandsynlig', 'formodet', 'omstridt'], [93, 3, 3, 1])[0]))
    p.familier.append(fam)


def vaelg_mor(far, kilde, ugifte, steder):
    """Oftest en fremmed; nogle gange en datter af slægten selv eller en af de andre, så slægterne hænger sammen."""
    if chance(0.07):
        mulige = [x for x in ugifte if abs(x.foedt - far.foedt) < 15 and not set(x.familier) & set(far.familier)]
        if mulige:
            x = r.choice(mulige)
            ugifte.remove(x)
            return x
    mor = P(None, 'kvinde', far.foedt + r.randint(-4, 14), kilde, r.choice(FREMMEDE))
    if chance(0.04):
        mor.navn = r.choice(['NN', 'Datter af ' + r.choice(MAEND) + ' ' + r.choice(FREMMEDE), mor.fornavn])
    oplys(mor, steder)
    return mor


ROMER = 'I II III IV V VI VII VIII IX X XI XII XIII XIV XV'.split()


def linjer_raekker(nr, navn, kilde, antal, medlemmer, uden_linje, steder):
    rod = ny('lineage', navn=navn, canonical_label=navn, slaegtsnavn=navn, slaegt_id=nr)
    skema = ny('lineage_scheme', slaegt_id=nr, source_id=kilde, kind='stamtavle', label=KILDER[kilde][0])
    ider = []
    for i in range(antal):
        gods = tabeller['place'][r.choice(steder['gods']) - 1]['navn']
        n = navn if antal == 1 else 'Den ældre hovedlinje' if i == 0 else f'Linjen {navn} til {gods}' if i % 5 else f'Den {gods.lower()}ske linje (uddød i mandsstammen)'
        # Nr er entydigt pr. kilde, og flere slægter står i samme bog: koden får slægtens bogstav foran.
        kode = ROMER[i] if nr < 4 else f'{navn[0]}{ROMER[i]}'
        ider.append((ny('lineage', navn=n, canonical_label=n, kode=kode, source_id=kilde, slaegt_id=nr, parent_lineage_id=ider[1][0] if i > 9 else rod), kode))
        e = ny('lineage_scheme_entry', scheme_id=skema, slaegt_id=nr, code=kode, label=n, sort_order=i)
        tabeller['lineage_scheme_entry_lineage'].append(dict(entry_id=e, lineage_id=ider[-1][0], slaegt_id=nr, relation_kind='canonical'))
    numre = defaultdict(int)
    for p in sorted(medlemmer, key=lambda p: (p.led, p.foedt)):
        tabeller['person_slaegt_membership'].append(dict(person_id=p.id, slaegt_id=nr, membership_kind='agnatic'))
        if chance(uden_linje):
            p.linje = None
            continue
        numre[p.linje] += 1
        lid, kode = ider[p.linje]
        tabeller['person_lineage_membership'].append(dict(person_id=p.id, lineage_id=lid, role='member'))
        tabeller['person_external_id'].append(dict(person_id=p.id, source_id=kilde, linje=kode, nr=numre[p.linje], slaegtled_lokal=p.led, slaegtled_gennem=p.led))
        p.kode, p.nr = kode, numre[p.linje]


# ---------- Den ældre udgave: de samme personer igen, lidt anderledes ----------
def aeldre_udgave(ulvedal, steder):
    kilde, antal, foer = AELDRE_UDGAVE
    alle = [p for p in ulvedal if p.foedt < foer and p.linje is not None]
    valgte = sorted(r.sample(alle, min(antal, len(alle))), key=lambda p: p.id)
    nye = {}
    skema = ny('lineage_scheme', slaegt_id=1, source_id=kilde, kind='stamtavle', label=KILDER[kilde][0])
    koder = {}
    for l in [x for x in tabeller['lineage'] if x['slaegt_id'] == 1 and x.get('kode')]:
        koder[l['kode']] = l['kode']
        e = ny('lineage_scheme_entry', scheme_id=skema, slaegt_id=1, code=l['kode'], label=l['navn'], sort_order=len(koder))
        tabeller['lineage_scheme_entry_lineage'].append(dict(entry_id=e, lineage_id=l['id'], slaegt_id=1, relation_kind='canonical'))
    for p in valgte:
        gammelt, p.navn = p.navn, p.navn.replace('Claus', 'Klaus').replace('Frederik', 'Friderich').replace('Christ', 'Krist') if chance(0.4) else p.navn
        pid = nye[p.id] = ny('person', levende=False, privat=False, staged=False, koen=p.koen)
        oplys(p, steder, kilde, pid)
        p.navn = gammelt
        tabeller['person_external_id'].append(dict(person_id=pid, source_id=kilde, linje=p.kode, nr=p.nr + (chance(0.2)), slaegtled_lokal=p.led, slaegtled_gennem=p.led))
        x = ny('relation', subjekt_type='person', subjekt_id=pid, objekt_type='person', objekt_id=p.id, rolle='samme_som')
        paastand('relation', x, kilde, 'samme_som', status='afklaret' if chance(0.985) else 'omstridt')
    # Familierne står også i den ældre udgave; ægtefællen er den samme post.
    familier = defaultdict(list)
    for m in tabeller['family_member']:
        familier[m['family_id']].append(m)
    for led in list(familier.values()):
        egne = [m for m in led if m['person_id'] in nye]
        if len(egne) > 1:
            fam = ny('family', type='vielse')
            tabeller['family_member'] += [{**m, 'family_id': fam, 'person_id': nye.get(m['person_id'], m['person_id'])}
                                          for m in led if m['person_id'] in nye or m['rolle'] == 'partner']
    return nye


# ---------- Det, der hænger på personerne ----------
def godser_og_embeder(medlemmer, godser):
    orger = [ny('organisation', navn=f'{r.choice(["Det", "Kgl.", "Eksempel"])} {r.choice(["Amt", "Regiment", "Hof", "Kancelli", "Domkapitel", "Ridderskab"])} nr. {i + 1}',
                slags=r.choice(['amt', 'regiment', 'hof', 'institution'])) for i in range(357)]
    voksne = [p for p in medlemmer if p.koen == 'mand' and (p.doed or NU) - p.foedt > 30]
    for _ in range(798):
        p = r.choice(voksne)
        a, z = p.foedt + r.randint(22, 30), (p.doed or NU)
        periode = r.choices([f'{a}-{z}', f'{a}-†', str(a), f'o. {a}', f'-{z}', None, 'til sin død'], [40, 12, 10, 5, 8, 20, 5])[0]
        relation('person', p.id, 'estate', skaevt(godser), r.choices(['ejer', 'medejer', 'forpagter'], [90, 7, 3])[0], p.kilde, periode_raw=periode)
    for _ in range(1150):
        p = r.choice(voksne)
        a = p.foedt + r.randint(22, 50)
        relation('person', p.id, 'organisation', skaevt(orger), r.choice(EMBEDER), p.kilde, periode_raw=r.choice([str(a), f'{a}-{a + 6}', None]))


def tekster(personer, steder):
    saetninger = ['var {n}s ældste søn og overtog gården efter faderen', 'rejste i {a} til {s} og blev der i syv år', 'byggede {a} den ny fløj paa {s}',
                  'førte proces mod sin svoger om skovhugst ved {s}', 'blev {a} udnævnt til {e}', 'solgte {a} {s} til sin broder',
                  'skrev breve hjem om vejret og priserne paa korn', 'faldt {a} i slaget ved {s}', 'var gift to gange og skyldte penge ved sin død']
    for p, pid, kilde in personer:
        n = r.choices([1, 2, 4, 9, 40], [30, 30, 25, 13, 2])[0]
        tekst, haendelser = f'{p.navn}, * {p.foedt}.', []
        for _ in range(n):
            s, a = tabeller['place'][r.choice(steder['gods']) - 1]['navn'], p.foedt + r.randint(18, 50)
            x = r.choice(saetninger).format(n=p.fornavn, a=a, s=s, e=r.choice(EMBEDER))
            if str(a) in x:
                haendelser.append((len(tekst) + 1, x, a))
            tekst += f' {x[0].upper()}{x[1:]}.'
        nid = ny('narrative', subjekt_type='person', subjekt_id=pid, source_id=kilde, tekst=tekst, side=str(r.randint(12, 480)), privat=chance(0.01))
        for start, x, a in haendelser:
            if len(tabeller['haendelse']) < 3932:
                ny('haendelse', subjekt_type='person', subjekt_id=pid, narrative_id=nid, noegle=f'h{start}', span_start=start, span_laengde=len(x), klausul=x,
                   kategori=r.choice(['embede', 'rejse', 'krig', 'ejendom', 'personligt']), date_min=f'{a:04}-01-01', date_max=f'{a:04}-12-31', date_raw=str(a),
                   feed_status=r.choices(['kandidat', 'interessant', 'skjult'], [70, 20, 10])[0])


def billeder(medlemmer):
    def billede(sti, slags, titel, klar=True):
        return ny('media', slags=slags, titel=titel, storage_path=sti, mime_type='image/svg+xml', upload_status='klar', maa_publiceres=klar)
    for i, s in enumerate(SLAEGTER, 1):
        ny('coat_of_arms', blasonering=f'Opdigtet skjold for slægten {s[0]}: i rødt felt en sølv bjælke, paa hjelmen to horn')
        relation('slaegt', i, 'coat_of_arms', i, 'vaaben')
        relation('media', billede(f'proeve/vaaben-{i}.svg', 'våben', s[0]), 'coat_of_arms', i, 'afbildet', kvalifikator='{"maerke": true}')
    for p in r.sample([p for p in medlemmer if p.foedt > 1560 and not p.levende], 200):
        m = billede(f'proeve/{"mangler" if chance(0.03) else "portraet"}-{p.id}.svg', 'portræt', p.navn, chance(0.95))
        relation('person', p.id, 'media', m, 'afbildet', kvalifikator='{"primaer": true}')


# ---------- SQL ----------
def sql_vaerdi(v) -> str:
    if v is None:
        return r'\N'
    if isinstance(v, bool):
        return 't' if v else 'f'
    return str(v).replace('\\', r'\\').replace('\t', r'\t').replace('\n', r'\n')


def skriv_sql(ud):
    for navn, raekker in tabeller.items():
        kolonner = list(dict.fromkeys(k for x in raekker for k in x))
        ud.write(f'COPY public.{navn} ({",".join(kolonner)}) FROM stdin;\n')
        for x in raekker:
            # En kolonne, rækken ikke har, er NULL.
            ud.write('\t'.join(sql_vaerdi(x.get(k)) for k in kolonner) + '\n')
        ud.write('\\.\n')


def main():
    for k, (udgave, aar) in KILDER.items():
        ny('source', id=k, slags='DAA-udgave', titel='Danmarks Adels Aarbog', udgave=udgave, aar=aar)
    steder, godser = lav_steder()
    ugifte, alle, ulvedal = [], [], []
    for i, (navn, slug, kilde, maal, start, slut, linjer, uden_koen, uden_linje) in enumerate(SLAEGTER, 1):
        ny('slaegt', navn=navn, sorteringsnavn=navn, slug=slug, status='active' if i == 1 else 'historical')
        medlemmer = lav_slaegt(i, navn, kilde, maal, start, slut, linjer, uden_koen, uden_linje, steder, godser, ugifte)
        for p in medlemmer:
            oplys(p, steder)
        ulvedal = ulvedal or medlemmer
        alle += medlemmer
    nye = aeldre_udgave(ulvedal, steder)
    godser_og_embeder(alle, godser)
    med_tekst = [(p, p.id, p.kilde) for p in alle if chance(0.8)] + [(p, nye[p.id], AELDRE_UDGAVE[0]) for p in ulvedal if p.id in nye and chance(0.85)]
    tekster(med_tekst, steder)
    billeder(alle)
    skriv_sql(sys.stdout)
    print({k: len(v) for k, v in tabeller.items()}, file=sys.stderr)


if __name__ == '__main__':
    main()
