#!/usr/bin/env python3
"""Forslagsark og plan-fil for godsernes sammenlægning (#471, fase 1).

Læser `estate` og godsernes relationer fra en prod-kopi (kun læsning), foreslår grupper af rækker,
der er samme gård eller samme majorat (grevskab/baroni/stamhus), og skriver

* et HTML-ark til projektejeren (UDEN FOR repo'et), hvor hver gruppe har et nummer og et eller flere valg, og
* en maskinlæsbar plan-fil (`plan.forslag.json`) med de forvalgte operationer i Task 10's format plus alle
  alternativer, så planen kan rettes efter projektejerens svar.

Ingen persondata: værktøjet læser aldrig personnavne. Det eneste opslag i `person` er `levende`-flaget, og det
returnerer kun gods-id'er (se SQL_LEVENDE_EJER). Arket og planen indeholder gods-, relations- og medie-id'er,
godsnavne, perioder og udgaver — aldrig hvem.

Brug:
    python3 -I tools/godser-471/forslag.py --db <prod-kopi> --ark <sti uden for repo>.html \
        --plan tools/godser-471/plan.forslag.json

Beslutningen bag: docs/decisions.md »BESLUTTET: godserne ryddes op i to niveauer — majorat og gård (#471)«.
"""
from __future__ import annotations

import argparse
import difflib
import hashlib
import html
import json
import os
import re
import subprocess
import sys
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

MAJORAT = ("grevskab", "baroni", "stamhus")
FORMORD = {"grevskab": "Grevskabet", "baroni": "Baroniet", "stamhus": "Stamhuset"}
ART_ETIKET = {"gård": "gård", "grevskab": "grevskab", "baroni": "baroni", "stamhus": "stamhus", None: "ukendt"}
OPS = ("opret", "saet", "sammenlaeg", "kopier", "hoerer_under", "flyt")
LIGHED = 0.85  # grænse for »ligner« (difflib-ratio på de foldede navne)


class PlanFejl(Exception):
    """En plan, der ikke må udføres (kæde, snapshot-række lagt sammen væk, manglende oprettelse …)."""


# ---------------------------------------------------------------- SQL (kun læsning)

# Kilde-hash: præcis samme udtryk som målingen af prod (laeserflade-6e1-maaling.md, »Genmåling #478«).
SQL_HASH_ESTATE = ("select md5(string_agg(id||'|'||coalesce(navn,'∅')||'|'||coalesce(slags,'∅')||'|'||"
                   "coalesce(sted_id::text,'∅'), '#' order by id)) from estate")
SQL_HASH_RELATION = ("select md5(string_agg(id||'|'||subjekt_type||subjekt_id||'|'||objekt_type||objekt_id||'|'||"
                     "rolle||'|'||coalesce(periode_raw,'∅'), '#' order by id)) from relation "
                     "where objekt_type='estate' or subjekt_type='estate'")

SQL_ESTATES = """
select coalesce(json_agg(json_build_object('id', e.id, 'navn', e.navn, 'slags', e.slags, 'sted_id', e.sted_id,
                                           'sted', pl.navn) order by e.id), '[]')
  from estate e left join place pl on pl.id = e.sted_id
"""

# Ejerforhold: periode, udgave (via påstand → citation → kilde) og om Task 5 kan kopiere det (præcis én påstand med
# præcis én citation, valgt af en afklaret konklusion).
SQL_EJER = """
select coalesce(json_agg(json_build_object(
         'rid', r.id, 'estate', r.objekt_id, 'periode', r.periode_raw,
         'kilder', (select coalesce(json_agg(distinct jsonb_build_object('source_id', s.id,
                                                    'udgave', coalesce(s.udgave, s.titel))), '[]')
                      from assertion a join citation c on c.assertion_id = a.id left join source s on s.id = c.source_id
                     where a.target_type = 'relation' and a.target_id = r.id),
         'kopierbar', (select count(*) from assertion a where a.target_type = 'relation' and a.target_id = r.id) = 1
                  and (select count(*) from assertion a join citation c on c.assertion_id = a.id
                        where a.target_type = 'relation' and a.target_id = r.id) = 1
                  and exists (select 1 from conclusion k join assertion a on a.id = k.valgt_assertion_id
                               where k.target_type = 'relation' and k.target_id = r.id and k.status = 'afklaret'))
       order by r.id), '[]')
  from relation r
 where r.objekt_type = 'estate' and r.rolle in ('ejer','medejer','panthaver','forpagter','lejer')
"""

# Billeder. Titlen læses kun for gods-billeder (sidens overskrift i DAA 2018-20, ingen personer).
SQL_MEDIA = """
select coalesce(json_agg(json_build_object('rid', r.id, 'media_id', m.id, 'estate', r.objekt_id, 'slags', m.slags,
                                           'datering', m.datering,
                                           'titel', case when m.slags = 'gods' then m.titel end) order by r.id), '[]')
  from relation r join media m on m.id = r.subjekt_id
 where r.subjekt_type = 'media' and r.objekt_type = 'estate' and r.rolle = 'afbildet'
"""

# Godser, som et slettet ejerforhold (eller anden slettet gods-relation) i change_event peger på: fortryd skal kunne
# genskabe dem, så de må aldrig lægges sammen væk.
SQL_SNAPSHOTS = """
select coalesce(json_agg(distinct x.id order by x.id), '[]') from (
  select (foer->>'objekt_id')::bigint id from change_event
   where tabel = 'relation' and op = 'DELETE' and foer->>'objekt_type' = 'estate'
  union
  select (foer->>'subjekt_id')::bigint from change_event
   where tabel = 'relation' and op = 'DELETE' and foer->>'subjekt_type' = 'estate') x
"""

# Relationer mellem godser (hører_under, sammenlagt_i) og andre roller end ejer/afbildet.
SQL_GODS_RELATIONER = """
select coalesce(json_agg(json_build_object('rid', r.id, 'subjekt_type', r.subjekt_type, 'subjekt_id', r.subjekt_id,
                                           'objekt_type', r.objekt_type, 'objekt_id', r.objekt_id, 'rolle', r.rolle)
                         order by r.id), '[]')
  from relation r
 where (r.objekt_type = 'estate' or r.subjekt_type = 'estate') and r.rolle not in ('ejer','medejer','panthaver','forpagter','lejer','afbildet')
"""

# Andre koblinger til godser (red_sammenlaeg_estate afviser at lægge sådan en række sammen væk).
SQL_ANDRE_KOBLINGER = """
select coalesce(json_agg(distinct x.id order by x.id), '[]') from (
  select target_id id from assertion where target_type = 'estate'
  union select objekt_id from assertion where objekt_type = 'estate'
  union select target_id from conclusion where target_type = 'estate'
  union select subjekt_id from entity_description where subjekt_type = 'estate'
  union select subjekt_id from fact where subjekt_type = 'estate'
  union select subjekt_id from haendelse where subjekt_type = 'estate'
  union select subjekt_id from narrative where subjekt_type = 'estate'
  union select target_id from note where target_type = 'estate'
  union select subjekt_id from story where subjekt_type = 'estate'
  union select maal_id from text_mention where maal_type = 'estate') x
"""

# Samme ejer på et andet gods: [ejerforhold, andet gods, andet ejerforhold, eksakt]. »Eksakt« = samme rolle, periode og
# samme kilde, dvs. red_kopier_ejerforhold ville returnere den eksisterende række (ingen ny). Ingen person-id'er.
SQL_SAMME_EJER = """
select coalesce(json_agg(json_build_array(r1.id, r2.objekt_id, r2.id,
         r2.rolle = r1.rolle
         and r2.periode_raw is not distinct from r1.periode_raw
         and exists (select 1 from assertion a1 join citation c1 on c1.assertion_id = a1.id
                       join assertion a2 on a2.target_type = 'relation' and a2.target_id = r2.id
                       join citation c2 on c2.assertion_id = a2.id
                      where a1.target_type = 'relation' and a1.target_id = r1.id
                        and c2.source_id is not distinct from c1.source_id))
       order by r1.id, r2.id), '[]')
  from relation r1
  join relation r2 on r2.subjekt_type = r1.subjekt_type and r2.subjekt_id = r1.subjekt_id and r2.id <> r1.id
                  and r2.objekt_type = 'estate' and r2.rolle in ('ejer','medejer','panthaver','forpagter','lejer') and r2.objekt_id <> r1.objekt_id
 where r1.objekt_type = 'estate' and r1.rolle in ('ejer','medejer','panthaver','forpagter','lejer')
"""

# Det ENESTE opslag i person: hvilke godser har en levende ejer (kun gods-id'er, aldrig navne).
SQL_LEVENDE_EJER = """
select coalesce(json_agg(distinct r.objekt_id order by r.objekt_id), '[]')
  from relation r join person p on p.id = r.subjekt_id
 where r.subjekt_type = 'person' and r.objekt_type = 'estate' and r.rolle in ('ejer','medejer','panthaver','forpagter','lejer') and p.levende is not false
"""

SQL_KILDER = """
select coalesce(json_object_agg(coalesce(udgave, titel), id), '{}') from source where udgave is not null
"""


def _psql(db: str, sql: str) -> str:
    env = dict(os.environ)
    env["PGOPTIONS"] = "-c default_transaction_read_only=on"
    ud = subprocess.run(["psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-d", db, "-c", sql],
                        env=env, capture_output=True, text=True)
    if ud.returncode != 0:
        raise SystemExit(f"psql fejlede: {ud.stderr.strip()}")
    return ud.stdout.strip()


def hent_data(db: str) -> tuple[dict, dict]:
    """Læser alt fra databasen (kun læsning). Returnerer (data, kilde_hash)."""
    if _psql(db, "show transaction_read_only") != "on":
        raise SystemExit("forbindelsen er ikke skrivebeskyttet (transaction_read_only er ikke on)")
    kilde_hash = {"estate": _psql(db, SQL_HASH_ESTATE), "relation": _psql(db, SQL_HASH_RELATION)}
    data = {
        "estates": json.loads(_psql(db, SQL_ESTATES)),
        "ejer": json.loads(_psql(db, SQL_EJER)),
        "media": json.loads(_psql(db, SQL_MEDIA)),
        "snapshots": json.loads(_psql(db, SQL_SNAPSHOTS)),
        "gods_relationer": json.loads(_psql(db, SQL_GODS_RELATIONER)),
        "andre_koblinger": json.loads(_psql(db, SQL_ANDRE_KOBLINGER)),
        "samme_ejer": json.loads(_psql(db, SQL_SAMME_EJER)),
        "levende_estates": json.loads(_psql(db, SQL_LEVENDE_EJER)),
        "kilder": json.loads(_psql(db, SQL_KILDER)),
    }
    return data, kilde_hash


# ---------------------------------------------------------------- navnet

# Kun den bløde bindestreg fjernes fra navnet; hårde bindestreger (U+2010-2012, fx »Ober‑Ellguth« i 2018-20) bevares
# i navnet og ignoreres kun i nøglen.
_BINDESTREG = {0x00AD: None}
_BS = "‐‑‒-"  # bindestreg sidst, så den kan stå sidst i en tegnklasse
_FORMORD_RE = re.compile(r"^(grevskab|baroni|stamhus)(et|erne|ene)?\s+(.+)$", re.I)
_NAVNESKIFT_RE = re.compile(r"^(?:fra\s+\d{3,4}\s+|senere\s+)([A-ZÆØÅÄÖÜ][^,;()]*)$")
_IKKE_GAARD_RE = re.compile(
    r"\b(len|herred|herreder|sogn|fogderi|fogderiet|birk|palæ|hus|frihus|kongsgaard|kongsgård|kloster|"
    r"skovdistrikt|forpagter|forlening|andel|skænkede|slot|kalkbjerg|fideikommis\w*)\b|o\.s\.v", re.I)
_EMBEDE_RE = re.compile(r"\b(høvedsmand|hofmester|amtmand)\b", re.I)
_HALE_RE = re.compile(r"\s+[—–-]\s+|,\s+|\s+(?:ved|i|paa|på)\s+(?=[A-ZÆØÅÄÖÜ])")
_HALE_UDEN_KOMMA_RE = re.compile(r"\s+[—–-]\s+|\s+(?:ved|i|paa|på)\s+(?=[A-ZÆØÅÄÖÜ])")
_LISTE_RE = re.compile(r",\s*|\s+og\s+")


@dataclass
class Navn:
    original: str
    art: str  # gård | grevskab | baroni | stamhus (forslag ud fra formordet)
    hoved: str  # gårdens/majoratets navn uden formord, parentes og »til«
    noegle: str  # grupperingsnøgle »art:navn«
    liste: str | None = None  # med | og | flertal
    dele: list = field(default_factory=list)  # med/flertal: de øvrige; og: alle led
    landsbyer: bool = False
    sammen_med: bool = False
    tvivl_dele: bool = False
    har_parentes: bool = False
    til_foran: bool = False
    parentes_med: bool = False
    navneskift: str | None = None
    ikke_gaard: str | None = None  # ordet, der gør arten tvivlsom
    kerne: str = ""  # navnet uden stedtilføjelse (»ved …«, », … Herred«) — til »ligner«

    @property
    def ren(self) -> bool:
        return not (self.har_parentes or self.til_foran or self.liste or self.sammen_med
                    or self.kerne != self.hoved)


def _norm(s: str) -> str:
    s = s.lower()
    s = re.sub(rf"[\s—–{_BS}]+", "", s)
    return s.strip(".,;:")


def fold(s: str) -> str:
    """Grov stavefoldning til »ligner«-forslag (aldrig til forvalg)."""
    s = s.lower()
    for a, b in (("æ", "ae"), ("ø", "o"), ("å", "a"), ("ä", "a"), ("ö", "o"), ("ü", "u"), ("é", "e"),
                 ("ß", "ss"), ("aa", "a"), ("ph", "f"), ("th", "t"), ("dt", "t"), ("ck", "k"), ("c", "k"),
                 ("w", "v"), ("v", "f")):
        s = s.replace(a, b)
    s = re.sub(r"[^a-z]", "", s)
    return re.sub(r"(.)\1+", r"\1", s)


def _naer(a: str, b: str) -> bool:
    """Næsten samme foldede navn: samme forbogstav, mindst 5 tegn og difflib-ratio ≥ LIGHED."""
    return (len(a) >= 5 and len(b) >= 5 and a[0] == b[0]
            and difflib.SequenceMatcher(None, a, b).ratio() >= LIGHED)


def _dele(tekst: str) -> list:
    dele = [d.strip() for d in _LISTE_RE.split(tekst) if d.strip()]
    # »Gross- og Klein-Koppel« → Gross-Koppel, Klein-Koppel
    for i in range(len(dele) - 1):
        if dele[i][-1] in _BS and re.search(f"[{_BS}]", dele[i + 1]):
            dele[i] += re.split(f"[{_BS}]", dele[i + 1])[-1]
    return dele


def _ligner_navn(d: str) -> bool:
    return len(d) >= 3 and d[0].isupper() and d[-1] not in _BS and not re.fullmatch(r"[IVX]+", d)


def parse_navn(navn: str) -> Navn:
    s = unicodedata.normalize("NFC", navn).translate(_BINDESTREG).strip()
    parenteser = []
    while True:
        fund = re.findall(r"\(([^()]*)\)", s)
        if not fund:
            break
        parenteser.extend(fund)
        s = re.sub(r"\s*\([^()]*\)", " ", s)
    s = re.sub(r"\s*\[[^\]]*\]", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    s = re.sub(r"\s+([,.;:])", r"\1", s)
    til_foran = bool(re.match(r"til\s+", s, re.I))
    s = re.sub(r"^til\s+", "", s, flags=re.I)
    s = re.sub(r"\s+til$", "", s, flags=re.I)

    art, flertal = "gård", False
    m = _FORMORD_RE.match(s)
    if m:
        art, flertal, s = m.group(1).lower(), (m.group(2) or "").lower() in ("erne", "ene"), m.group(3).strip()

    sammen_med = bool(re.search(r"\bsammen med\b", navn, re.I))
    if sammen_med:
        s = re.split(r",?\s*\bsammen med\b", s, flags=re.I)[0].strip(" ,")

    n = Navn(original=navn, art=art, hoved=s, noegle="", har_parentes=bool(parenteser), til_foran=til_foran,
             sammen_med=sammen_med)
    n.parentes_med = any(re.search(r"\bmed\s+(?!Hr\.|Fru\b)[A-ZÆØÅÄÖÜ]", p) and not re.search(r"sammen med", p)
                         for p in parenteser)
    for p in parenteser:
        mm = _NAVNESKIFT_RE.match(p.strip())
        if mm:
            n.navneskift = mm.group(1).strip()

    if flertal:
        dele = _dele(s)
        n.liste, n.hoved, n.dele = "flertal", dele[0], dele[1:]
    elif re.search(r"\smed\s", s):
        x, y = s.split(" med ", 1)
        n.liste, n.hoved = "med", x.strip()
        if re.search(r"landsby", y, re.I):
            n.landsbyer = True
        else:
            n.dele = _dele(y)
            n.tvivl_dele = (not all(_ligner_navn(d) for d in n.dele)) or bool(re.search(r"\w-\s+og\s", y))
    elif re.search(r"\s+og\s+", s):
        n.liste, n.dele = "og", _dele(s)

    n.kerne = (_HALE_UDEN_KOMMA_RE if n.liste == "og" else _HALE_RE).split(n.hoved)[0].strip()
    if art == "gård":
        hit = _IKKE_GAARD_RE.search(n.kerne)
        hit = hit or re.search(r"\b(?:til\s+)?(len|forlen\w*)\b", n.hoved[len(n.kerne):], re.I)
        hit = hit or next((_EMBEDE_RE.search(p) for p in parenteser if _EMBEDE_RE.search(p)), None)
        n.ikke_gaard = hit.group(0) if hit else None
    n.noegle = f"{art}:{_norm(n.hoved)}"
    return n


_SOGN_RE = re.compile(r"((?:[A-ZÆØÅÄÖÜ][\w\-]*\.?\s+){0,2}?[A-ZÆØÅÄÖÜ][\w\-]*)\s+(S\.|Sogn|H\.|Herred)(?![\w])")


def sogne_i_navn(navn: str) -> list:
    """Sogn og herred, som navnet selv nævner (»Gaarz (Oldenburg Sogn …)«, »Vingegaard (Sønder Dyrs H.)«):
    [(»sogn«|»herred«, navn)]."""
    return [("herred" if t in ("H.", "Herred") else "sogn", n.strip()) for n, t in _SOGN_RE.findall(navn or "")]


def sted_dele(sted: str | None) -> dict:
    """place.navn (»Göhl S., Oldenburg Kr.«) → {"sogn": "Göhl", "herred": …} for de led, der findes."""
    ud = {}
    for d in (sted or "").split(","):
        d = d.strip()
        m = re.match(r"^(.+?)\s+(S\.|Sogn|H\.|Herred)$", d)
        if m:
            ud.setdefault("herred" if m.group(2) in ("H.", "Herred") else "sogn", m.group(1).strip())
    return ud


def samme_sted(a: str, b: str) -> bool:
    """Tolerant sammenligning af sogne-/herredsnavne (Krokels/Krokek, Strø/Östra Strö)."""
    fa, fb = fold(a), fold(b)
    if not fa or not fb:
        return True
    return (fa == fb or (min(len(fa), len(fb)) >= 4 and (fa in fb or fb in fa))
            or difflib.SequenceMatcher(None, fa, fb).ratio() >= 0.75)


def periode_spaend(periode: str | None):
    """(start, slut) for en periode; slut None = åben (»1750‑†«, »1731-«). Ingen årstal → None."""
    aar = _aar(periode)
    if not aar:
        return None
    tekst = (periode or "").strip()
    aaben = "†" in tekst or bool(re.search(r"[-\u2010-\u2014]\s*$", tekst))
    return min(aar), (None if aaben or (len(aar) == 1 and re.search(r"\d[-\u2010-\u2014]", tekst)) else max(aar))


# Ejerskabsformer, som ikke er en del af et godsnavn (»Fideikommisgodserne Varste-Polle« → »Varste-Polle«).
_RETSFORM_RE = re.compile(r"^(?:fideikommis\w*|stamhus\w*|grevskab\w*|baroni\w*)\s+", re.I)
SLAGS = ("gård", "grevskab", "baroni", "stamhus")
# Embeder og forleninger er ikke ejerskab (projektejeren 29/11): ord hvor som helst i navnet, også i parentes.
_EMBEDE_ORD_RE = re.compile(
    r"\b(høvedsmand\w*|lensmand\w*|amtmand\w*|amtmann\w*|foged\w*|fogderi\w*|vogt\w*|befalingsmand\w*"
    r"|slotsherre\w*|forlen\w*|lehen\w*|pant\w*|embedsmand\w*|landdrost\w*|statholder\w*|hofmester\w*)\b", re.I)
IKKE_GODS = "ikke_gods"  # ny vocab-værdi: rækken er ikke et gods og skjules fra listen (navn og ejerforhold bevares)
# Navne, der lyder som bogens oplysning om et ejerforhold, ikke som et gods (kun et hint, aldrig forvalgt).
_IKKE_GODS_RE = re.compile(r"^(?:til\s+)?(?:forlening|forlenet|skænkede|pant\w*|arvekrav|andel\s+(?:i|af)|forpagter\s+af"
                           r"|o\.s\.v)\b|\bbortgivet\b|\bikke i eje\b", re.I)


def navn_ens(navn: str) -> str:
    """Navne, læseren ikke kan skelne: samme bogstaver uanset store/små, bindestregstype og mellemrum."""
    s = unicodedata.normalize("NFC", navn or "").lower()  # .lower() som JavaScripts toLowerCase (arkets kopi)
    s = re.sub(r"[\u2010-\u2014\-]", "-", s)
    return re.sub(r"\s+", " ", s).strip()


_STEDHALE_RE = re.compile(r"\s+(?:ved|i|paa|på)\s+(?=[A-ZÆØÅÄÖÜ]).*$")


def uden_stedhale(s: str) -> str:
    """»Aschau ved Altenhof« → »Aschau«, »Tovskov i Sommersted Sogn« → »Tovskov«. Kun når det, der står foran, er et
    navn (stort begyndelsesbogstav): »gård i Bistingsmåla« og »det Reventlowske hus i Amaliegade« røres ikke."""
    if not s[:1].isupper():
        return s
    return _STEDHALE_RE.sub("", s).strip() or s


def navn_grund(navn: str) -> tuple:
    """(grundnavn, sted) til navnesammenfald: »Gottesgabe (Lolland)« → (»gottesgabe«, »lolland«); uden parentes er
    stedet tomt. Samme foldning som navn_ens."""
    grund = re.split(r"\s*\(", navn or "", maxsplit=1)[0]
    m = re.search(r"\(([^()]*)\)", navn or "")
    return navn_ens(grund), navn_ens(m.group(1)) if m else ""


def navne_kolliderer(a: str, b: str) -> bool:
    """To sider kolliderer, når grundnavnet er det samme, medmindre BEGGE har et sted i parentes, og stederne er
    forskellige (projektejeren 29/11: »begge får et sted i parentes«)."""
    (ga, sa), (gb, sb) = navn_grund(a), navn_grund(b)
    return ga == gb and not (sa and sb and sa != sb)


def kort_navn(n: Navn) -> str:
    """Godsets eget navn (projektejeren 27/11: »det skal bare være godset«): uden parentes, »til«, tilføjelse efter
    komma/tankestreg og stedtilføjelse (»ved …«, »i …«). For »X med Y« og »Grevskaberne X og Y« er det X; for en
    »og«-liste hele listen. Majoratets formord bevares; hårde bindestreger og stavemåde bevares (ingen aa→å)."""
    if n.liste in ("med", "flertal"):
        return uden_stedhale(kanonisk_navn(n))
    if n.liste == "og":
        return uden_stedhale(n.kerne or n.hoved)  # hele listen; aldrig kun første led
    s = unicodedata.normalize("NFC", n.original).translate(_BINDESTREG).strip()
    s = re.sub(r"^til\s+", "", s, flags=re.I)
    s = re.split(r"\s*[(\[,]|\s+[—–]\s+", s, maxsplit=1)[0].strip()
    s = re.sub(r"\s+til$", "", s, flags=re.I).strip()
    m = _FORMORD_RE.match(s)
    if m and n.art in MAJORAT:
        s = f"{FORMORD[n.art]} {m.group(3).strip()}"
    return uden_stedhale(s) or n.original


def kort_entydigt(n: Navn, kort: str) -> bool:
    """Er det korte navn utvetydigt et godsnavn: 1-3 ord med stort begyndelsesbogstav, ingen tal, ingen »og«-liste."""
    rest = kort.split(" ", 1)[1] if n.art in MAJORAT and " " in kort else kort
    return (n.liste != "og" and not re.search(r"\d", rest)
            and bool(re.fullmatch(r"[A-ZÆØÅÄÖÜ][^\s,()]*(?: [A-ZÆØÅÄÖÜ][^\s,()]*){0,2}", rest)))


def parentes_forklaring(navn: str) -> list:
    """Hvad bogens tilføjelser til navnet er, i klart sprog (til forklaringen ved »kort navn«)."""
    ud = []
    for p_ in re.findall(r"\(([^()]*)\)", navn):
        p_ = p_.strip()
        if not p_ or p_.lower() == "til":
            continue
        emb = _EMBEDE_ORD_RE.search(p_)
        if emb:
            ud.append(f"»{emb.group(0)}« er et embede (en stilling) eller en forlening, ikke ejerskab — vælg »Ikke et "
                      f"gods«; fase 2 kan gemme det som embede.")
            continue
        if (re.search(r"\bved\b|\b(S\.|Sogn|H\.|Herred|Amt|Kr\.)", p_)
                or re.fullmatch(r"[A-ZÆØÅÄÖÜ][\w\-\u2010-\u2012' ]*", p_)):
            ud.append(f"»{p_}« er et sted eller et andet navn for godset. Fase 2 kan gemme det som sted eller "
                      f"»også kaldet«; intet går tabt, for hele bogens tekst gemmes ved ejerforholdene.")
        else:
            ud.append(f"»{p_}« er bogens oplysning om ejerforholdet (år, køb, salg, forlening …). Fase 2 flytter "
                      f"den over på ejerforholdet; hele bogens tekst gemmes ved ejerforholdene.")
    hale = re.split(r"\)\s*,|\s+[—–]\s+", navn, maxsplit=1)
    if len(hale) == 2 and hale[1].strip():
        ud.append(f"»{hale[1].strip()}« er bogens oplysning om ejerforholdet; fase 2 flytter den over på "
                  f"ejerforholdet, og hele bogens tekst gemmes ved ejerforholdene.")
    elif "(" not in navn and "," in navn and not re.search(r"\bog\b", navn):
        ud.append(f"»{navn.split(',', 1)[1].strip()}« er en tilføjelse til navnet (sted eller oplysning); hele "
                  f"bogens tekst gemmes ved ejerforholdene.")
    return ud


def _problem(g, navne: dict, ikke_gaard: list) -> str:
    """Én linje i klart sprog: hvorfor står gruppen i arket?"""
    medl = g.medlemmer
    n0 = navne[g.overlever]
    art = {"gård": "gård", "grevskab": "grevskab", "baroni": "baroni", "stamhus": "stamhus"}[g.art]
    dele = []
    if len(medl) > 1:
        dele.append(f"Databasen har {len(medl)} rækker for det, der ser ud til at være samme {art}, fordi bogen "
                    f"skriver navnet forskelligt.")
    elif n0.liste == "og":
        dele.append("Navnet nævner flere godser i én række.")
    elif n0.liste in ("med", "flertal") and n0.dele:
        dele.append("Navnet nævner flere godser; ejerforholdet skal stå på hvert af dem.")
    elif kort_navn(n0) != n0.original:
        dele.append("Navnet rummer mere end godsets navn (årstal, køb/salg, sted eller »til«).")
    if ikke_gaard:
        dele.append(f"Navnet tyder ikke på en gård (»{', '.join(ikke_gaard)}«), så vi ved ikke, hvilken slags det er.")
    return " ".join(dele) or "Intet problem — kun slags (gård, grevskab …) sættes."


def kanonisk_navn(n: Navn) -> str:
    return f"{FORMORD[n.art]} {n.hoved}" if n.art in MAJORAT else n.hoved


def _aar(periode: str | None) -> list:
    return [int(a) for a in re.findall(r"(?<!\d)(1[0-9]{3}|20[0-9]{2})(?!\d)", periode or "")]


# ---------------------------------------------------------------- forslagets byggesten

@dataclass
class Alternativ:
    kode: str
    tekst: str
    ops: dict
    adskilt: bool = False  # »Behold rækkerne adskilt«: kan ikke forenes med et S-»ja«


@dataclass
class Gruppe:
    nr: int
    noegle: str
    art: str
    medlemmer: list
    overlever: int
    navn: str
    tvivl: list = field(default_factory=list)
    info: list = field(default_factory=list)
    alternativer: dict = field(default_factory=dict)
    forvalg: str | None = None
    kategori: str = ""  # tvivl | aendring | enkel
    problem: str = ""  # én linje i klart sprog: hvorfor gruppen står i arket
    flytbare: list = field(default_factory=list)  # rækker, der må lægges sammen væk (ikke snapshot/andre koblinger)
    ejerforhold: list = field(default_factory=list)  # [[relation, bogens fulde navn]] for kopierbare ejerforhold
    dele_forslag: list = field(default_factory=list)  # arkets udfyldning af »del op«
    kopidele: list = field(default_factory=list)  # »X med Y«: kopi-led med mulige mål (til »Fordel« og »Samme«)
    ikke_hint: bool = False  # navnet lyder som en oplysning (forlening, pant …), ikke et gods
    samme_hint: list = field(default_factory=list)  # [[gruppe-id, navn]]: mulig rigtig gård (samme ejer, samme udgave)


@dataclass
class Spoergsmaal:
    """S (ligner hinanden), H (hører under) eller N (to grupper opretter en ny gård med samme navn)."""
    nr: str
    tekst: str
    medlemmer: list
    grupper: list
    alternativer: dict = field(default_factory=dict)
    forvalg: str | None = None
    info: list = field(default_factory=list)
    majorat_gruppe: int | None = None
    gaard_gruppe: int | None = None
    krenkerup: bool = False
    ekstra: dict = field(default_factory=dict)  # metadata til planens »poster« (S: flyttes; N: noegler, faelles)


def _tomme_ops() -> dict:
    return {k: [] for k in OPS}


def _laeg_til(ops: dict, andre: dict) -> None:
    for k in OPS:
        for o in andre.get(k, []):
            if k == "opret" and any(x["noegle"] == o["noegle"] for x in ops["opret"]):
                continue
            ops[k].append(o)


@dataclass
class Forslag:
    grupper: list
    sammenhaenge: list
    hoerer: list
    nye: list
    raekker: dict
    navne: dict
    snapshots: set
    ejer_pr_gods: dict
    media_pr_gods: dict
    sprunget_over: list
    kilder: dict = field(default_factory=dict)
    faste: list = field(default_factory=list)
    faste_hu: list = field(default_factory=list)

    def poster(self):
        return list(self.grupper) + list(self.hoerer) + list(self.sammenhaenge) + list(self.nye)

    def plan(self, kilde_db: str, kilde_hash: dict) -> dict:
        ops, aabne, forvalg, alternativer, poster = _tomme_ops(), [], {}, {}, {}
        for p in self.poster():
            pid = post_id(p)
            alternativer[pid] = {k: {"tekst": a.tekst, **({"adskilt": True} if a.adskilt else {}), **a.ops}
                                 for k, a in p.alternativer.items()}
            if isinstance(p, Gruppe):
                poster[pid] = {"type": "gruppe", "medlemmer": p.medlemmer, "overlever": p.overlever,
                               "kategori": p.kategori, "flytbare": p.flytbare,
                               "navne": {str(m): self.raekker[m]["navn"] for m in p.medlemmer},
                               "ejerforhold": p.ejerforhold,
                               "uden_ejer": [m for m in p.medlemmer if not self.ejer_pr_gods.get(m)],
                               "kopidele": p.kopidele,
                               **_sidens_navn(p)}
            elif p.nr.startswith("S"):
                poster[pid] = {"type": "S", "grupper": [f"G{n}" for n in p.grupper], **p.ekstra}
            elif p.nr.startswith("N"):
                poster[pid] = {"type": "N", **p.ekstra}
            else:
                poster[pid] = {"type": "H", "grupper": [f"G{n}" for n in p.grupper]}
            if p.forvalg:
                forvalg[pid] = p.forvalg
                _laeg_til(ops, p.alternativer[p.forvalg].ops)
            else:
                aabne.append(pid)
        return {"version": 1, "kilde_db": kilde_db, "kilde_hash": kilde_hash, **ops,
                "aabne": aabne, "forvalg": forvalg, "alternativer": alternativer, "poster": poster,
                "snapshots": sorted(self.snapshots),
                "faste_rettelser": self.faste,
                "faste_hoerer_under": self.faste_hu,
                "kilder": {k: v for k, v in sorted(self.kilder.items()) if k.startswith("DAA")}}


def _sidens_navn(g) -> dict:
    """Navn og slags på gruppens side efter forslaget (eller første valg): grundlag for »Fordel rækkerne«."""
    a = g.alternativer.get(g.forvalg or "A")
    sv = [o for o in (a.ops["saet"] if a else []) if o["estate"] == g.overlever]
    return {"sidenavn": sv[0]["navn"] if sv else g.navn, "sideslags": sv[0]["slags"] if sv else g.art}


_DANSK_REGION = {"nordfriesland": "Nordfrisland", "ostholstein": "Østholsten", "schleswig-flensburg": "Slesvig-Flensborg",
                 "rendsburg-eckernförde": "Rendsborg-Egernførde", "rendsburg": "Rendsborg", "plön": "Plön",
                 "segeberg": "Segeberg", "stormarn": "Stormarn", "steinburg": "Steinburg", "pinneberg": "Pinneberg",
                 "dithmarschen": "Ditmarsken", "lauenburg": "Lauenborg", "herzogtum lauenburg": "Lauenborg"}


def region(sted: str | None) -> str:
    """Et sted til »Navn (sted)« ved navnesammenfald: herred/kreds/len uden retning og endelse, på dansk.
    »Kappel S., Lolland Sønder H.« → »Lolland«; »Bordelum S., Nordfriesland Kr.« → »Nordfrisland«."""
    if not sted:
        return ""
    dele = [d.strip() for d in sted.split(",") if d.strip()]
    d = dele[-1] if len(dele) > 1 else dele[0]
    d = re.sub(r"\s+(H\.|Herred|Kr\.|Kreds|Amt|Len|S\.|Sogn)$", "", d).strip()
    m = re.match(r"^(.+?)s?\s+(Sønder|Nørre|Øster|Vester|Nord|Syd)$", d)
    if m:
        d = m.group(1)
    return _DANSK_REGION.get(d.lower(), d)


def post_id(p) -> str:
    """Postens id i arket, svaret og planen: »G12« for gruppe 12, ellers »S3«/»H2«."""
    return f"G{p.nr}" if isinstance(p, Gruppe) else p.nr


FASTE_FIL = Path(__file__).resolve().parent / "faste-rettelser.json"
_STED_I_TEKST_RE = re.compile(r"([A-ZÆØÅÄÖÜ][\w\-]+ S\., [A-ZÆØÅÄÖÜ][\w\-]+ (?:Kr|H)\.)")


def tjek_faste_fil(faste) -> list:
    """Formen på faste-rettelser.json (fail-closed)."""
    if not isinstance(faste, dict) or not {"version", "flyt"} <= set(faste) <= {"version", "flyt", "hoerer_under"} \
            or faste["version"] != 1 or not isinstance(faste["flyt"], list) \
            or not isinstance(faste.get("hoerer_under", []), list):
        return ["faste-rettelser.json skal være {version: 1, flyt: [...][, hoerer_under: [...]]}"]
    fejl = []
    tekster = ("periode", "kilde", "citat", "begrundelse", "godkendt")
    for i, r in enumerate(faste.get("hoerer_under", []), start=1):
        ok = isinstance(r, dict) and (set(r) == {"gaard", "majorat", *tekster} or set(r) == {"gaard_ny", "majorat", *tekster})
        ok = ok and isinstance(r["majorat"], int) and not isinstance(r["majorat"], bool)
        ok = ok and (isinstance(r.get("gaard"), int) and not isinstance(r.get("gaard"), bool) if "gaard" in r
                     else isinstance(r.get("gaard_ny"), str) and r["gaard_ny"].strip())
        ok = ok and all(isinstance(r[k], str) and r[k].strip() for k in tekster)
        if not ok:
            fejl.append(f"fast »hører under« {i}: skal have gaard (række) eller gaard_ny (navn), majorat (række), "
                        f"periode, kilde, citat, begrundelse og godkendt")
    for i, r in enumerate(faste["flyt"], start=1):
        if not isinstance(r, dict) or set(r) != {"relation", "til_raekke", "begrundelse", "godkendt"} \
                or not all(isinstance(r[k], int) and not isinstance(r[k], bool) for k in ("relation", "til_raekke")) \
                or not all(isinstance(r[k], str) and r[k].strip() for k in ("begrundelse", "godkendt")):
            fejl.append(f"faste rettelse {i}: skal have relation, til_raekke (tal), begrundelse og godkendt (tekst)")
    return fejl


def faste_til_plan(faste: dict, data: dict) -> list:
    """Validér de faste rettelser mod data og lav planens udgave af dem (uden begrundelsens tekst, så der aldrig
    kommer personnavne i planen). Kaster PlanFejl ved enhver uoverensstemmelse."""
    fejl = tjek_faste_fil(faste)
    if fejl:
        raise PlanFejl("; ".join(fejl))
    ejer = {e["rid"]: e for e in data["ejer"]}
    estates = {e["id"]: e for e in data["estates"]}
    ud = []
    for r in faste["flyt"]:
        e = ejer.get(r["relation"])
        if e is None:
            raise PlanFejl(f"fast rettelse: relation {r['relation']} findes ikke som ejerforhold")
        if r["til_raekke"] not in estates:
            raise PlanFejl(f"fast rettelse: række {r['til_raekke']} findes ikke")
        if e["estate"] == r["til_raekke"]:
            raise PlanFejl(f"fast rettelse: relation {r['relation']} står allerede på række {r['til_raekke']}")
        m = _STED_I_TEKST_RE.search(r["begrundelse"])
        ud.append({"relation": r["relation"], "fra": e["estate"], "til_raekke": r["til_raekke"],
                   "periode": e["periode"], "sted": m.group(1) if m else None, "godkendt": r["godkendt"]})
    return ud


def faste_hu_til_plan(faste: dict, data: dict) -> list:
    """De faste »hører under« valideret mod data: rækkerne findes, kilden er en kendt udgave. Planens udgave har ikke
    begrundelsen med."""
    fejl = tjek_faste_fil(faste)
    if fejl:
        raise PlanFejl("; ".join(fejl))
    estates = {e["id"]: e for e in data["estates"]}
    kilder = data.get("kilder", {})
    ud = []
    for r in faste.get("hoerer_under", []):
        for e in ([r["gaard"]] if "gaard" in r else []) + [r["majorat"]]:
            if e not in estates:
                raise PlanFejl(f"fast »hører under«: række {e} findes ikke")
        if r["kilde"] not in kilder:
            raise PlanFejl(f"fast »hører under«: ukendt kilde {r['kilde']!r} (kendte: {', '.join(sorted(kilder))})")
        ud.append({"gaard": r.get("gaard"), "gaard_ny": r.get("gaard_ny"), "majorat": r["majorat"],
                   "periode": r["periode"], "kilde": r["kilde"], "source": kilder[r["kilde"]], "citat": r["citat"],
                   "godkendt": r["godkendt"]})
    return ud


def byg_forslag(data: dict, faste: list | None = None, faste_hu: list | None = None) -> Forslag:
    estates = {e["id"]: e for e in data["estates"]}
    snapshots = set(data.get("snapshots", []))
    andre = set(data.get("andre_koblinger", []))
    gods_rel = data.get("gods_relationer", [])
    sammenlagt_allerede = {r["subjekt_id"] for r in gods_rel if r["rolle"] == "sammenlagt_i"}
    hoerer_eksisterende = {}
    andre_roller = {}
    for r in gods_rel:
        if r["rolle"] == "hører_under":
            hoerer_eksisterende.setdefault(r["subjekt_id"], set()).add(r["objekt_id"])
        elif r["rolle"] != "sammenlagt_i":
            for t, i in ((r["subjekt_type"], r["subjekt_id"]), (r["objekt_type"], r["objekt_id"])):
                if t == "estate":
                    andre_roller.setdefault(i, set()).add(r["rolle"])
    ejer_pr_gods, media_pr_gods = {}, {}
    for e in data["ejer"]:
        ejer_pr_gods.setdefault(e["estate"], []).append(e)
    for m in data.get("media", []):
        media_pr_gods.setdefault(m["estate"], []).append(m)
    billede_af = {m["rid"]: m for m in data.get("media", [])}
    samme_ejer = {}
    andre_godser = {}
    for rid, gods, anden, eksakt in data.get("samme_ejer", []):
        samme_ejer.setdefault((rid, gods), []).append((anden, eksakt))
        andre_godser.setdefault(rid, []).append((gods, anden))
    udgave_af = {e["rid"]: {k["udgave"] for k in e["kilder"]} for e in data["ejer"]}
    periode_af = {e["rid"]: e["periode"] for e in data["ejer"]}
    kilde_2018 = data.get("kilder", {}).get("DAA 2018-20")

    # Persondata-vagt: et godsnavn med fritekst (parentes, »af«, »til« …) må ikke have en levende ejer, for så kunne
    # navnet nævne en nulevende og ende i planens citat og arket.
    for gid in data.get("levende_estates", []):
        navn = estates.get(gid, {}).get("navn") or ""
        if re.search(r"[(),—–\[]|\baf\b|\btil\b|sammen med", navn):
            raise PlanFejl(f"gods {gid} har en levende ejer og et navn med fritekst; gennemgå det manuelt")

    navne = {i: parse_navn(e["navn"] or "") for i, e in estates.items() if i not in sammenlagt_allerede}

    def udgaver(i):
        return sorted({k["udgave"] for e in ejer_pr_gods.get(i, []) for k in e["kilder"]})

    def har_2018(i):
        return "DAA 2018-20" in udgaver(i)

    def rang(i):
        # Stedet kan ikke flyttes af sammenlægningen, navnet sættes bagefter: rækken med sted vinder over det rene navn.
        return (har_2018(i), bool(estates[i].get("sted_id")), navne[i].ren,
                len(ejer_pr_gods.get(i, [])) + len(media_pr_gods.get(i, [])), -i)

    # 1) grupper efter nøgle; 2) navneskift (»senere X«, »fra 1741 X«) samler gruppen med X's gruppe.
    efter_noegle = {}
    for i in sorted(navne):
        efter_noegle.setdefault(navne[i].noegle, []).append(i)
    gammelt_navn = set()
    for i in sorted(navne):
        n = navne[i]
        if n.navneskift:
            maal = f"{n.art}:{_norm(n.navneskift)}"
            egen = next(k for k, v in efter_noegle.items() if i in v)
            if maal in efter_noegle and maal != egen:
                gammelt_navn.update(efter_noegle[egen])
                efter_noegle[maal] = sorted(efter_noegle[maal] + efter_noegle.pop(egen))

    raa = []
    for noegle, medl in efter_noegle.items():
        snap = [m for m in medl if m in snapshots]
        overlever = max(snap or medl, key=rang)
        kandidater = [m for m in medl if m not in gammelt_navn] or medl
        kandidater = [m for m in kandidater if har_2018(m)] or kandidater
        navnekilde = max(kandidater, key=lambda m: (navne[m].ren, len(ejer_pr_gods.get(m, [])), -m))
        raa.append((noegle, medl, overlever, kanonisk_navn(navne[navnekilde])))
    raa.sort(key=lambda t: (t[3].lower(), t[1][0]))

    grupper, efter_gnoegle, gruppe_af = [], {}, {}
    for nr, (noegle, medl, overlever, navn) in enumerate(raa, start=1):
        g = Gruppe(nr=nr, noegle=noegle, art=navne[medl[0]].art, medlemmer=medl, overlever=overlever, navn=navn)
        grupper.append(g)
        efter_gnoegle[noegle] = g
        for m in medl:
            gruppe_af[m] = g

    # Løse nøgler til »ligner«: kernen (uden stedtilføjelse) foldet.
    def loese(g):
        return {fold(navne[m].kerne) for m in g.medlemmer} - {""}

    def find_maal(del_navn: str, art: str, egen: Gruppe):
        """Et led i en liste → (mål, beskrivelse, tvivl-tekst, ny-oprettelse, kandidater).
        Kandidater er de andre mulige mål [(mål, beskrivelse, ny-oprettelse)], som arket tilbyder som egne valg.
        En ny gård får en nøgle pr. gruppe (»ny:G48:Aalstrup«), så to grupper aldrig deler en ny gård tavst."""
        dn = parse_navn(del_navn)
        g = efter_gnoegle.get(f"{art}:{_norm(dn.hoved)}")
        if g is egen:
            return None, None, None, None, []
        if g:
            return (g.overlever, f"{ART_ETIKET[art]}en {g.navn} (række {g.overlever}, gruppe {g.nr})", None, None,
                    [])
        ny_navn = kort_navn(dn)
        ny = {"noegle": f"ny:G{egen.nr}:{ny_navn}", "navn": ny_navn, "slags": art}
        ny_beskr = f"en ny {ART_ETIKET[art]} {ny_navn}"
        fk = fold(dn.kerne or dn.hoved)
        lign = [x for x in grupper if x.art == art and x is not egen and fk and fk in loese(x)]
        if len(fk) < 5:
            # Et kort navn rammer let ord i andre navne: alle grupper, hvor det står som helt ord, er kandidater.
            lign += [x for x in grupper if x.art == art and x is not egen and x not in lign
                     and any(fk in {fold(w) for w in re.split(r"[\s\-\u2010-\u2012/]+", navne[m].kerne)}
                             for m in x.medlemmer)]

        def eksisterende(x):
            return (x.overlever, f"{ART_ETIKET[art]}en {x.navn} (række {x.overlever}, gruppe {x.nr})", None)
        if len(lign) >= 2 or (lign and len(fk) < 5 and lign[0].noegle.split(":", 1)[1] != _norm(dn.hoved)):
            return (ny["noegle"], ny_beskr,
                    f"»{del_navn}« passer løst på " + ", ".join(f"gruppe {x.nr} ({x.navn})" for x in lign) +
                    f" — vælg nedenfor, om kopien skal til en af dem eller til en ny {ART_ETIKET[art]}",
                    ny, [eksisterende(x) for x in lign])
        if len(lign) == 1:
            x = lign[0]
            return (x.overlever, f"{ART_ETIKET[art]}en {x.navn} (række {x.overlever}, gruppe {x.nr})",
                    f"»{del_navn}« er koblet til gruppe {x.nr} ({x.navn}) ud fra et løst navnematch — vælg nedenfor, "
                    f"om det i stedet er en ny {ART_ETIKET[art]}", None, [(ny["noegle"], ny_beskr, ny)])
        naer = [x for x in grupper if x.art == art and x is not egen and fk and any(_naer(fk, b) for b in loese(x))]
        tv = None
        if naer:
            tv = (f"»{del_navn}« ligner " + ", ".join(f"gruppe {x.nr} ({x.navn})" for x in naer) +
                  f" — vælg nedenfor, om kopien skal til en af dem eller til en ny {ART_ETIKET[art]}")
        return ny["noegle"], ny_beskr, tv, ny, [eksisterende(x) for x in naer]

    def kopier_for(m: int, g: Gruppe, dele: list, art: str, ops: dict, tvivl: list, info: list,
                   valgfri: list | None = None):
        sogne = [sted_dele(estates[x].get("sted")).get("sogn") for x in (m, g.overlever)]
        sogne += [n_ for t_, n_ in sogne_i_navn(navne[m].original) if t_ == "sogn"]
        for d in dele:
            maal, beskr, tv, ny, kand = find_maal(d, art, g)
            if maal is None:
                continue
            if kand and valgfri is not None:
                valgfri.append((d, kand))
            if tv:
                tvivl.append(tv)
            sogn = next((x for x in sogne if x and fold(x) == fold(parse_navn(d).kerne or d)), None)
            if sogn:
                tvivl.append(f"»{d}« er også navnet på sognet ({sogn}), som godset ligger i — måske er det sognet og "
                             f"ikke en gård; kopien er ikke valgt på forhånd")
            if ny:
                ops["opret"].append({**ny, "gruppe": g.nr})
            maal_medl = gruppe_af[maal].medlemmer if isinstance(maal, int) else []
            for e in ejer_pr_gods.get(m, []):
                if not e.get("kopierbar", True):
                    tvivl.append(f"ejerforhold {e['rid']} kan ikke kopieres (uklar kilde) — skal klares i hånden")
                    continue
                fund = [(a, x) for mm in maal_medl for (a, x) in samme_ejer.get((e["rid"], mm), [])]
                if any(x for _, x in fund):
                    info.append(f"ejerforhold {e['rid']} findes allerede på {beskr} med samme periode og udgave "
                                f"(relation {next(a for a, x in fund if x)}) — kopieres ikke")
                    continue
                if fund:
                    info.append(f"samme ejer som i ejerforhold {e['rid']} står allerede på {beskr} "
                                f"(relation {fund[0][0]}); kopien giver en linje mere")
                ops["kopier"].append({"relation": e["rid"], "til": maal, "citat": navne[m].original,
                                      "gruppe": g.nr, "_del": d})

    def billeder_flyt(g: Gruppe, ops: dict, info: list, tvivl: list):
        for m in g.medlemmer:
            for b in media_pr_gods.get(m, []):
                if b["slags"] != "gods" or not b.get("titel"):
                    continue
                vist = b["titel"].split("(")[0].split(",")[0].strip()
                if g.art in MAJORAT:
                    gg = efter_gnoegle.get(f"gård:{_norm(vist)}")
                    if gg:
                        ops["flyt"].append({"relation": b["rid"], "til": gg.overlever, "gruppe": g.nr})
                        info.append(f"billedet (media {b['media_id']}) viser gården {vist}: flyttes til "
                                    f"række {gg.overlever} (gruppe {gg.nr})")
                    else:
                        info.append(f"billedet (media {b['media_id']}) viser gården {vist}, som ikke findes som "
                                    f"række — se spørgsmålene om »hører under«")
                elif _norm(vist) != _norm(navne[g.overlever].hoved) and _norm(vist) != g.noegle.split(":", 1)[1]:
                    tvivl.append(f"billedet (media {b['media_id']}) har titlen »{b['titel']}« — viser det en anden "
                                 f"gård end {g.navn}?")

    # ---- alternativer pr. gruppe
    for g in grupper:
        medl, ov = g.medlemmer, g.overlever
        tvivl, info = g.tvivl, g.info
        n_ov = navne[ov]
        snap = [m for m in medl if m in snapshots]
        if len(snap) >= 2:
            tvivl.append(f"flere rækker har slettede ejerforhold i historikken ({', '.join(map(str, snap))}) og må "
                         f"ikke lægges sammen væk; kun de øvrige kan lægges ind i {ov}")
        elif snap:
            info.append(f"række {snap[0]} har et slettet ejerforhold i historikken (fortryd) og er derfor den, "
                        f"der bliver stående")
        # Stedet sammenlignes på sognet (første led): place-tabellen har samme sogn stavet på flere måder.
        steder = {fold(estates[m]["sted"].split(",")[0]) if estates[m].get("sted") else str(estates[m]["sted_id"])
                  for m in medl if estates[m].get("sted_id")}
        if len(steder) > 1:
            tvivl.append("rækkerne har forskellige steder (" +
                         "; ".join(f"{m}: {estates[m]['sted']}" for m in medl if estates[m].get("sted_id")) +
                         ") — måske to forskellige godser")
        for m in medl:
            if m in andre and m != ov:
                tvivl.append(f"række {m} har andre koblinger (fx en tekst) og kan ikke lægges sammen af værktøjet")
            if andre_roller.get(m):
                tvivl.append(f"række {m} har relationer med rollen {', '.join(sorted(andre_roller[m]))}")
        majorater = {mj for m in medl for mj in hoerer_eksisterende.get(m, set())}
        if len(majorater) > 1:
            tvivl.append(f"rækkerne hører i dag under forskellige majorater ({', '.join(map(str, sorted(majorater)))})")
        if medl != [ov] and len({kanonisk_navn(navne[m]) for m in medl}) > 1:
            info.append("andre stavemåder i gruppen: " +
                        ", ".join(sorted({kanonisk_navn(navne[m]) for m in medl} - {g.navn})))
        ref = ov if estates[ov].get("sted") else next((m for m in medl if estates[m].get("sted")), None)
        ref_dele = sted_dele(estates[ref]["sted"]) if ref else {}
        set_sogne = {}
        for m in medl:
            for typ, nv in sogne_i_navn(navne[m].original):
                if m == ref:
                    continue
                if typ in ref_dele:
                    if not samme_sted(nv, ref_dele[typ]):
                        tvivl.append(f"række {m} nævner {typ}et »{nv}«, men række {ref} ligger i "
                                     f"»{estates[ref]['sted']}« — måske to forskellige godser")
                elif ref is None and len(medl) > 1:
                    for m2, nv2 in set_sogne.get(typ, []):
                        if not samme_sted(nv, nv2):
                            tvivl.append(f"række {m} nævner {typ}et »{nv}«, række {m2} »{nv2}« — måske to "
                                         f"forskellige godser")
                    set_sogne.setdefault(typ, []).append((m, nv))
                    info.append(f"række {m} nævner {typ}et »{nv}«; den overlevende række {ov} har intet sted "
                                f"(planen kan ikke sætte et)")
        if not estates[ov].get("sted_id"):
            for m in medl:
                if m != ov and estates[m].get("sted_id"):
                    info.append(f"stedet ({estates[m]['sted']}) står på række {m}, som lægges sammen; planen kan ikke "
                                f"flytte stedet til række {ov}")
        if any(m in gammelt_navn for m in medl):
            info.append("navneskift: bogen siger selv, at godset senere fik det nye navn (samme gods)")
        if any(navne[m].landsbyer for m in medl):
            info.append("»med landsbyerne …«: landsbyer er ikke gårde, så ejerforholdet kopieres ikke til dem")
        if any(navne[m].sammen_med for m in medl):
            info.append("»sammen med …« nævner en medejer, ikke en gård; intet kopieres")
        if any(navne[m].parentes_med for m in medl):
            tvivl.append("parentesen nævner flere godser (»med …«); ejerforholdet kopieres ikke til dem i fase 1")
        if any(navne[m].tvivl_dele for m in medl):
            tvivl.append("listen har led, der ikke ligner hele gårdnavne (fx »Gross- og Klein-…«)")
        if any(m in media_pr_gods for m in medl):
            info.append("billede(r): " + ", ".join(f"media {b['media_id']} ({b['slags']})" for m in medl
                                                   for b in media_pr_gods.get(m, [])) +
                        " — følger med til den række, der bliver stående")
        ikke_gaard = sorted({navne[m].ikke_gaard for m in medl if navne[m].ikke_gaard})
        if ikke_gaard:
            tvivl.append(f"navnet tyder ikke på en gård (»{', '.join(ikke_gaard)}«) — vælg art")

        def saet(estate, navn, slags):
            return {"estate": estate, "navn": navn, "slags": slags, "gruppe": g.nr}

        # Basis-alternativet A: læg sammen (eller sæt navn og art på en enkelt række).
        a = _tomme_ops()
        a_tvivl, a_info, valgfri = [], [], []
        if len(medl) == 1:
            if n_ov.liste in ("med", "flertal"):
                a_navn = kanonisk_navn(n_ov)
                if n_ov.har_parentes:
                    a_info.append("parentesen fjernes fra navnet; hele bogens form bevares som citat på ejerforholdet")
            elif n_ov.liste == "og":
                a_navn = n_ov.original
            elif n_ov.ren:
                a_navn = kanonisk_navn(n_ov)
            else:
                a_navn = n_ov.original
            a["saet"].append(saet(ov, a_navn, g.art))
        else:
            a["saet"].append(saet(ov, g.navn, g.art))
            for m in medl:
                if m == ov or (m in snapshots) or m in andre:
                    continue
                a["sammenlaeg"].append({"fra": m, "til": ov, "gruppe": g.nr})
            for m in medl:
                if m != ov and (m in snapshots or m in andre):
                    a["saet"].append(saet(m, navne[m].original, g.art))
        for m in medl:
            n = navne[m]
            if n.liste in ("med", "flertal") and n.dele:
                kopier_for(m, g, n.dele, "gård" if n.liste == "med" else n.art, a, a_tvivl, a_info, valgfri)
        billeder_flyt(g, a, a_info, a_tvivl)
        tvivl.extend(t for t in a_tvivl if t not in tvivl)
        info.extend(t for t in a_info if t not in info)

        def hvor(x):
            if isinstance(x, str):
                return f"den nye gård {x.rsplit(':', 1)[1]}"
            return f"række {x} ({gruppe_af[x].navn})" if x in gruppe_af else f"række {x}"

        def slags_tekst(x):
            return "ikke angivet (vi ved ikke, om det er en gård)" if x is None else ART_ETIKET[x]

        def beskriv(ops):
            dele = []
            hoved = [x for x in ops["saet"] if x["estate"] == ov] or ops["saet"][:1]
            andre_saet = [x for x in ops["saet"] if x not in hoved]
            if ops["saet"] and len(ops["saet"]) > 1 and not ops["sammenlaeg"]:
                dele.append(f"Siden viser fortsat {len(ops['saet'])} sider: " +
                            ", ".join(f"»{x['navn']}«" for x in ops["saet"]) +
                            f" · slags: {slags_tekst(ops['saet'][0]['slags'])}")
            else:
                for x in hoved:
                    gl = estates[x["estate"]]["navn"]
                    t = f"Siden viser: »{x['navn']}« · slags: {slags_tekst(x['slags'])}"
                    if x["navn"] != gl:
                        t += f" · bogens fulde tekst (»{gl}«) gemmes ved ejerforholdene"
                    dele.append(t)
                for x in andre_saet:
                    dele.append(f"række {x['estate']} forbliver en egen side »{x['navn']}« (den har slettede "
                                f"ejerforhold i historikken)")
            for x in ops["sammenlaeg"]:
                if x["til"] == ov:
                    continue
                dele.append(f"Siden viser: »{gruppe_af[x['til']].navn}« (gruppe {gruppe_af[x['til']].nr}) — "
                            f"denne række lægges ind i den, og bogens fulde tekst gemmes ved ejerforholdet")
            ind = [x["fra"] for x in ops["sammenlaeg"] if x["til"] == ov]
            if ind:
                ne = sum(len(ejer_pr_gods.get(x, [])) for x in ind)
                nb = sum(len(media_pr_gods.get(x, [])) for x in ind)
                dele.append(f"{len(ind)} andre række{'r' if len(ind) > 1 else ''} ({', '.join(map(str, ind))}) lægges "
                            f"ind i denne side; deres {ne} ejerforhold" + (f" og {nb} billede(r)" if nb else "") +
                            " flyttes med, og deres navne gemmes ved ejerforholdene")
            nye = {o["noegle"] for o in ops["opret"]}
            if ops["kopier"]:
                maal = []
                for k in ops["kopier"]:
                    t = (f"{k['til'].rsplit(':', 1)[1]} (ny side)" if k["til"] in nye or isinstance(k["til"], str)
                         else f"{gruppe_af[k['til']].navn} (række {k['til']})")
                    if t not in maal:
                        maal.append(t)
                dele.append("ejerforholdet står også på: " + ", ".join(maal))
            for f_ in ops["flyt"]:
                b = billede_af.get(f_["relation"])
                hvad = f"billedet (media {b['media_id']})" if b else f"ejerforhold {f_['relation']}"
                dele.append(f"{hvad} flyttes til {hvor(f_['til'])}")
            return " · ".join(dele) or "ingen ændring"

        alts = []
        if len(medl) > 1:
            alts.append(("Læg sammen til én side", a))
            adskilt = _tomme_ops()
            for m in medl:
                adskilt["saet"].append(saet(m, navne[m].original, g.art))
            alts.append(("Behold rækkerne adskilt som hver sin side", adskilt))
        elif n_ov.liste == "og" and not all(_ligner_navn(d) and not _IKKE_GAARD_RE.search(d) for d in n_ov.dele):
            alts.append(("Behold som én side (listen ligner ikke flere gårde)", a))
            tvivl.append(f"»{n_ov.original}« er ikke oplagt en liste af gårde; ingen forvalg")
        elif n_ov.liste == "og":
            # Del op: første led bliver gården, de øvrige får en kopi af ejerforholdet.
            delt = _tomme_ops()
            d_tvivl, d_info = [], []
            maal, _, tv, ny, _k = find_maal(n_ov.dele[0], g.art, g)
            if tv:
                d_info.append(tv)
            if isinstance(maal, int) and ov not in snapshots and ov not in andre:
                # Målets navn og art sættes af målets egen gruppe.
                delt["sammenlaeg"].append({"fra": ov, "til": maal, "gruppe": g.nr})
            else:
                delt["saet"].append(saet(ov, kort_navn(parse_navn(n_ov.dele[0])), g.art))
            kopier_for(ov, g, n_ov.dele[1:], g.art, delt, d_tvivl, d_info)
            info.extend(t for t in d_info + d_tvivl if t not in info)
            alts.append((f"Del op: {' / '.join(n_ov.dele)} er hver sin gård", delt))
            alts.append(("Behold som én side med bogens navn", a))
            kort = kort_navn(n_ov)
            if kort != n_ov.original:
                b = json.loads(json.dumps(a))
                b["saet"][0]["navn"] = kort
                alts.append(("Behold som én side med det korte navn", b))
            tvivl.append("»og«-liste: er det flere gårde (del op) eller ét navn? Ingen forvalg")
        else:
            kort = kort_navn(n_ov)
            if kort == n_ov.original:
                alts.append(("Navnet er i orden", a))
            else:
                k_ops = json.loads(json.dumps(a))
                k_ops["saet"][0]["navn"] = kort
                u_ops = json.loads(json.dumps(a))
                u_ops["saet"][0]["navn"] = n_ov.original
                kort_alt = ("Kort navn" if len(kort) < len(n_ov.original) - 1 else "Ret skrivemåden", k_ops)
                uaendret = ("Behold navnet, som det står i databasen", u_ops)
                if kort_entydigt(n_ov, kort):
                    alts += [kort_alt, uaendret]
                else:
                    alts += [uaendret, kort_alt]
                    tvivl.append(f"det korte navn »{kort}« er ikke oplagt et godsnavn — vælg selv")
                if len(kort) < len(n_ov.original) - 1:
                    info.extend(x for x in parentes_forklaring(n_ov.original) if x not in info)
        for d, kand in valgfri:
            for maal, beskr, ny in kand:
                v = json.loads(json.dumps(alts[0][1]))
                for k in v["kopier"]:
                    if k.get("_del") == d:
                        k["til"] = maal
                if ny:
                    v["opret"].append({**ny, "gruppe": g.nr})
                brugt = {k["til"] for k in v["kopier"]}
                v["opret"] = [o for o in v["opret"] if o["noegle"] in brugt]
                alts.append((f"{alts[0][0]}, men »{d}« er {beskr}", v))
        if a["kopier"]:
            # Kopierne skal kunne fravælges for sig (»X med Y« kan også være én gård med et andet navn).
            uk = json.loads(json.dumps(alts[0][1]))
            brugt = {k["til"] for k in uk["kopier"]}
            uk["kopier"] = []
            uk["opret"] = [o for o in uk["opret"] if o["noegle"] not in brugt]
            alts.append((alts[0][0] + ", men uden kopier til de andre gårde", uk))
        if ikke_gaard and g.art == "gård":
            ekstra = []
            for tekst, ops in alts:
                u = json.loads(json.dumps(ops))
                for s_ in u["saet"]:
                    s_["slags"] = None
                ekstra.append((tekst + ", men slags ikke angivet", u))
            # Navnet tyder ikke på en gård: »slags ikke angivet« er det sandsynlige svar og står først.
            alts = ekstra + alts
        for _t, ops in alts:
            for k in ops["kopier"]:
                k.pop("_del", None)
            for k in [k for k in ops["opret"]]:
                k.pop("_del", None)
        # En række uden ejerforhold kan ikke få bogens navn gemt som citat (red_saet_estate sætter det på
        # ejerforholdene), så den beholder sit navn; valg, der kun adskilte sig ved navnet, falder sammen.
        uden = [m for m in medl if not ejer_pr_gods.get(m)]
        rettet = False
        for _t, ops in alts:
            for o in ops["saet"]:
                if o["estate"] in uden and o["navn"] != estates[o["estate"]]["navn"]:
                    o["navn"] = estates[o["estate"]]["navn"]
                    rettet = True
        if rettet:
            unik = []
            for t_, ops in alts:
                if not any(json.dumps(ops, sort_keys=True) == json.dumps(o2, sort_keys=True) for _x, o2 in unik):
                    unik.append((t_, ops))
            alts = unik
            info.append(f"bogens navn »{estates[ov]['navn']}« har ingen ejerforhold at gemmes ved, så navnet "
                        f"beholdes (ellers fandtes det kun i ændringsloggen)")
        for i, (tekst, ops) in enumerate(alts):
            kode = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"[i]
            g.alternativer[kode] = Alternativ(kode, f"{tekst}. {beskriv(ops)}", ops,
                                             adskilt=tekst.startswith("Behold rækkerne adskilt"))
        g.problem = _problem(g, navne, ikke_gaard)
        g.flytbare = [m for m in medl if m not in snapshots and m not in andre]
        g.ejerforhold = [[e["rid"], navne[m].original] for m in medl for e in ejer_pr_gods.get(m, [])
                         if e.get("kopierbar", True)]
        g.forvalg = None if tvivl else "A"
        ændrer = (len(medl) > 1 or any(g.alternativer["A"].ops[k] for k in ("kopier", "flyt", "opret"))
                  or g.alternativer["A"].ops["saet"][0]["navn"] != navne[ov].original)
        g.kategori = "tvivl" if tvivl else ("aendring" if ændrer else "enkel")

    # ---- H: hører under (majorat og gård med samme navn, eller bogens »hovedsæde i grevskabet X«)
    hoerer = []
    hs_re = re.compile(r"^(?P<gaard>[^(,]+?)\s*\(.*?\)\s*(?P<periode>\d{4}\s*-\s*\d{4})\s+hovedsæde i\s+"
                       r"(?P<formord>grevskabet|baroniet|stamhuset)\s+(?P<navn>.+?)\.?$", re.I)
    for mg in [x for x in grupper if x.art in MAJORAT]:
        base = mg.noegle.split(":", 1)[1]
        mper = [x for m in mg.medlemmer for e in ejer_pr_gods.get(m, []) for x in [periode_spaend(e["periode"])] if x]
        # Majoratets levetid: første start til seneste udtrykkelige slut (fx »afløst 1924«), når den ligger efter alle
        # starter; ellers er det åbent (»1736‑†« er ejerens levetid, ikke majoratets ophør).
        mslut_kendt = [b for _, b in mper if b is not None]
        mstart = min((a_ for a_, _ in mper), default=None)
        mslut = (max(mslut_kendt) if mslut_kendt and max(mslut_kendt) >= max(a_ for a_, _ in mper) else None)
        evidens = []
        for m in mg.medlemmer:
            for b in media_pr_gods.get(m, []):
                mm = hs_re.match(b.get("titel") or "")
                if mm and _norm(mm.group("navn")) == base:
                    evidens.append((b, mm))
        par = [x for x in grupper if x.art == "gård" and (x.noegle.split(":", 1)[1] == base
                                                           or (loese(x) & loese(mg)))]
        par = [(x, next(((b, mm) for b, mm in evidens if _norm(mm.group("gaard")) == x.noegle.split(":", 1)[1]),
                        None)) for x in par]
        for b, mm in evidens:
            if not any(_norm(mm.group("gaard")) == x.noegle.split(":", 1)[1] for x, _ in par if x):
                par.append((None, (b, mm)))  # gården findes ikke som række; hver får sit eget billede
        for gg, ev in par:
            nr = f"H{len(hoerer) + 1}"
            h = Spoergsmaal(nr=nr, tekst="", medlemmer=list(mg.medlemmer) + (gg.medlemmer if gg else []),
                            grupper=[mg.nr] + ([gg.nr] if gg else []), majorat_gruppe=mg.nr,
                            gaard_gruppe=gg.nr if gg else None)
            ja = _tomme_ops()
            if gg is None:
                gnavn = ev[1].group("gaard").strip()
                gaard = f"ny:{nr}:{gnavn}"
                ja["opret"].append({"noegle": gaard, "navn": gnavn, "slags": "gård", "gruppe": nr})
                ja["flyt"].append({"relation": ev[0]["rid"], "til": gaard, "gruppe": nr})
                h.info.append(f"gården {gnavn} findes ikke som række; »ja« opretter den og flytter billedet "
                              f"(media {ev[0]['media_id']}) dertil")
            else:
                gaard, gnavn = gg.overlever, gg.navn
            if ev:
                ja["hoerer_under"].append({"gaard": gaard, "majorat": mg.overlever,
                                           "periode": re.sub(r"\s+", "", ev[1].group("periode")),
                                           "source": kilde_2018, "citat": ev[0]["titel"], "gruppe": nr})
                h.info.append(f"bogens ord (billedets overskrift i DAA 2018-20): »{ev[0]['titel']}«")
                h.tekst = f"Hørte {gnavn} under {mg.navn}? Bogen siger det i billedets overskrift."
            else:
                ja["hoerer_under"].append({"gaard": gaard, "majorat": mg.overlever, "periode": None,
                                           "source": None, "citat": None, "gruppe": nr})
                h.tekst = (f"Hørte gården {gnavn} (gruppe {gg.nr}) under {mg.navn} (gruppe {mg.nr})? Godsnavnene "
                           f"siger det ikke; vælg »ja« og udfyld periode, udgave og bogens ord — eller »nej«.")
                if gg.noegle.split(":", 1)[1] != base:
                    h.info.append("navnene ligner kun hinanden (løst match)")
            hu = ja["hoerer_under"][0]
            ja_tekst = (f"Ja. Gårdens side viser »Hørte under {mg.navn}«, og majoratets side nævner gården. Der "
                        f"oprettes en »hører under«-relation fra {'den nye gård ' + gnavn if gg is None else f'række {gaard} ({gnavn})'}"
                        f" til række {mg.overlever} ({mg.navn})")
            if hu["citat"]:
                ja_tekst += (f", periode {hu['periode']}, kilde DAA 2018-20, med bogens ord som citat"
                             + (f"; den nye gård {gnavn} oprettes, og billedet (media {ev[0]['media_id']}) flyttes dertil"
                                if gg is None else ""))
            else:
                ja_tekst += " — udfyld periode, udgave og bogens ord i felterne nedenfor; ingen ejerforhold flyttes"
            h.alternativer["ja"] = Alternativ("ja", ja_tekst, ja)
            h.alternativer["nej"] = Alternativ("nej", "Nej. Siderne viser ingen forbindelse mellem gården og "
                                                      "majoratet", _tomme_ops())
            if gg is not None:
                gper = [x for m in gg.medlemmer for e in ejer_pr_gods.get(m, []) for x in [periode_spaend(e["periode"])]
                        if x]

                def inden_for(per):
                    a_, b_ = per
                    if mstart is None or a_ < mstart:
                        return False
                    if mslut is None:
                        return True
                    # Streng ulighed: en ejer, der tiltræder det år majoratet ophører (»1924‑†«), er ikke inden for.
                    return a_ < mslut and (b_ is None or b_ < mslut)

                if gper and all(inden_for(x) for x in gper):
                    h.krenkerup = True
                    vis = lambda a_, b_: f"{a_}-{'' if b_ is None else b_}"
                    h.info.append(f"Krenkerup-mønster: gårdens ejerperioder ({', '.join(vis(*x) for x in gper)}) "
                                  f"ligger inden for majoratets ({vis(mstart, mslut)}) — måske menes majoratet")
                    fl = _tomme_ops()
                    for m in gg.medlemmer:
                        for e in ejer_pr_gods.get(m, []):
                            fl["flyt"].append({"relation": e["rid"], "til": mg.overlever, "gruppe": nr})
                    h.alternativer["flyt"] = Alternativ(
                        "flyt", f"Bogen mente majoratet. Ejerforholdet vises på siden »{mg.navn}« i stedet for "
                                f"på gårdens side; bogens tekst gemmes ved ejerforholdet", fl)
                    gg.info.append(f"Krenkerup-mønster: ejeren af gården ejede i samme periode {mg.navn} — se {nr}")
                else:
                    gg.info.append(f"der findes også {mg.navn} (gruppe {mg.nr}) — se {nr}")
            hoerer.append(h)

    # ---- S: grupper, der ligner hinanden (stavemåde eller stedtilføjelse)
    sammenhaenge = []
    kant = {g.nr: set() for g in grupper}

    def ord_i(g):
        """Foldede ord i rækkernes navne uden parentes og uden hale efter tankestreg/komma (og-lister undtaget)."""
        ud = set()
        for m in g.medlemmer:
            if navne[m].liste == "og":
                continue
            n = navne[m]
            # Stedtilføjelsen (»ved Altenhof«) tæller kun med, når kernen er et fællesord (»gård i Bistingsmåla«).
            del_ = n.kerne if n.kerne[:1].isupper() and not n.ikke_gaard else n.hoved
            del_ = re.split(r"\s+[—–-]\s+|,\s+", del_)[0]
            ud |= {fold(w) for w in re.split(r"[\s\-‐-‒/]+", del_) if w}
        return ud

    # Et enkeltords-gårdnavn (5+ bogstaver), der står som helt ord eller med »gaard« bagefter i en anden gruppes navn
    # (»Glibstrup Gaard i Andst Sogn«, »gård i Bistingsmåla«, »Tølløsegaard«).
    enkeltord = {g.nr: next(iter(loese(g))) for g in grupper
                 if len(loese(g)) == 1 and len(next(iter(loese(g)))) >= 5
                 and all(" " not in navne[m].kerne and navne[m].kerne[:1].isupper() and not navne[m].ikke_gaard
                         for m in g.medlemmer)}
    for g1 in grupper:
        k = enkeltord.get(g1.nr)
        if not k:
            continue
        for g2 in grupper:
            if g2 is not g1 and g1.art == g2.art and any(w == k or w == k + "gard" for w in ord_i(g2)):
                kant[g1.nr].add(g2.nr)
                kant[g2.nr].add(g1.nr)
    for i, g1 in enumerate(grupper):
        l1 = loese(g1)
        for g2 in grupper[i + 1:]:
            if g1.art == g2.art and (l1 & loese(g2) or any(_naer(a, b) for a in l1 for b in loese(g2))):
                kant[g1.nr].add(g2.nr)
                kant[g2.nr].add(g1.nr)
    efter_nr = {g.nr: g for g in grupper}
    set_ = set()
    for g in grupper:
        if g.nr in set_ or not kant[g.nr]:
            continue
        komp, stak = set(), [g.nr]
        while stak:
            x = stak.pop()
            if x not in komp:
                komp.add(x)
                stak.extend(kant[x] - komp)
        set_ |= komp
        gs = sorted((efter_nr[x] for x in komp),
                    key=lambda x: (any(m in snapshots for m in x.medlemmer), rang(x.overlever)), reverse=True)
        hoved_g, rest = gs[0], gs[1:]
        nr = f"S{len(sammenhaenge) + 1}"
        s = Spoergsmaal(nr=nr, medlemmer=[m for x in gs for m in x.medlemmer], grupper=[x.nr for x in gs],
                        tekst=(f"Er {', '.join(f'gruppe {x.nr} ({x.navn})' for x in gs[:-1])} og gruppe "
                               f"{gs[-1].nr} ({gs[-1].navn}) samme {ART_ETIKET[hoved_g.art]}? Navnene er ens "
                               f"bortset fra stavning eller en stedtilføjelse." +
                               (" Er kun nogle af dem samme gods, så vælg »kun nogle« og sæt flueben ved dem."
                                if len(gs) > 2 else "")))
        s.ekstra = {"flyttes": {f"G{x.nr}": [m for m in x.medlemmer if m not in snapshots and m not in andre]
                                for x in gs}}
        ja = _tomme_ops()
        for x in rest:
            if any(m in snapshots for m in x.medlemmer):
                s.info.append(f"gruppe {x.nr} har en række med slettede ejerforhold i historikken; den kan ikke "
                              f"lægges sammen væk — »ja« lægger kun de øvrige rækker ind")
            for m in x.medlemmer:
                if m not in snapshots and m not in andre:
                    ja["sammenlaeg"].append({"fra": m, "til": hoved_g.overlever, "gruppe": nr})
        if len({x.art for x in gs}) > 1:
            s.info.append("grupperne har forskellig art")
        s.alternativer["ja"] = Alternativ(
            "ja", f"Ja, samme gods. Siden viser: »{hoved_g.navn}« (gruppe {hoved_g.nr}) · rækkerne fra gruppe "
                  f"{', '.join(str(x.nr) for x in rest)} lægges ind i den, og deres navne gemmes ved ejerforholdene "
                  f"(det erstatter de gruppers egne valg om sammenlægning)", ja)
        s.alternativer["nej"] = Alternativ("nej", "Nej, forskellige godser. Siderne forbliver adskilt, som grupperne "
                                                  "selv bestemmer", _tomme_ops())
        if len(gs) > 2:
            s.alternativer["delvis"] = Alternativ(
                "delvis", "Kun nogle af grupperne er samme gods. Sæt flueben ved dem, der er samme gods (mindst to); "
                          "de lægges ind i den første af dem, og de øvrige forbliver egne sider", _tomme_ops())
        sammenhaenge.append(s)
        for x in gs:
            x.info.append(f"ligner gruppe {', '.join(str(y.nr) for y in gs if y is not x)} — se {nr}")

    for g in grupper:
        n = navne[g.overlever]
        if n.liste == "og":
            dele = [re.sub(_RETSFORM_RE, "", d).strip() for d in n.dele]
        elif n.liste in ("med", "flertal") and n.dele:
            dele = [n.hoved] + n.dele
        else:
            dele = [kort_navn(n), ""]
        forsl = []
        for i, d in enumerate(dele):
            dn = parse_navn(d) if d else None
            navn_ = kort_navn(dn) if dn else ""
            art = (dn.art if dn and dn.art in MAJORAT else ("gård" if i else g.art)) if dn else "gård"
            maal = "ny"
            if i and dn:
                x = efter_gnoegle.get(f"{art}:{_norm(dn.hoved)}")
                if x is not None and x is not g:
                    maal = f"G{x.nr}"
            forsl.append({"navn": navn_, "slags": art, "maal": maal})
        g.dele_forslag = forsl
        # Kopi-led fra »X med Y«-rækker (og »Grevskaberne X og Y«), så »Fordel« og »Samme« kan beholde kopierne.
        kd = []
        for m in g.medlemmer:
            n = navne[m]
            if n.liste in ("med", "flertal") and n.dele:
                led = n.dele
            elif n.liste == "og" and all(_ligner_navn(d_) and not _IKKE_GAARD_RE.search(d_) for d_ in n.dele):
                led = n.dele[1:]  # »X og Y«: rækken er X; Y får en kopi (som ved »Del op«)
            else:
                continue
            art = "gård" if n.liste == "med" else n.art
            rel = [[e["rid"], n.original] for e in ejer_pr_gods.get(m, []) if e.get("kopierbar", True)]
            for d in led:
                maal, _b, tv, ny, kand = find_maal(d, art, g)
                if maal is None or not rel:
                    continue
                ny_navn = (ny or {}).get("navn") or next((k_[2]["navn"] for k_ in kand if k_[2]), None) \
                    or kort_navn(parse_navn(d))
                mul = []
                for t in [maal] + [k_[0] for k_ in kand]:
                    if isinstance(t, int) and gruppe_af.get(t) is not None and gruppe_af[t] is not g:
                        gid = f"G{gruppe_af[t].nr}"
                        if gid not in mul:
                            mul.append(gid)
                mul.append("ny")
                forslag_ = None
                if g.forvalg is not None:
                    forslag_ = "ny" if isinstance(maal, str) else (f"G{gruppe_af[maal].nr}" if maal in gruppe_af else None)
                kd.append({"raekke": m, "del": d, "navn": ny_navn, "slags": art, "relationer": rel,
                           "muligheder": mul, "forslag": forslag_})
        g.kopidele = kd
        # Kun når ALLE gruppens rækker lyder sådan: »Bibow« + »Bibow (pantegods)« er en gård, der også var pantsat.
        g.ikke_hint = all(_IKKE_GODS_RE.search(navne[m].original) or _EMBEDE_ORD_RE.search(navne[m].original)
                          for m in g.medlemmer)
        # Mulig rigtig gård: rækken er ikke en gård (sogn, herred, len …), og samme ejer ejer et andet gods i samme
        # udgave (fx »Dänischenhagen Sogn (til 1780)« = sognet for Kaltenhof). Kun et hint; aldrig forvalgt.
        # Kun når selve navnet (ikke en parentes eller stedtilføjelse) er et sogn/herred eller ikke en gård.
        if any(navne[m].ikke_gaard or re.search(r"\s(Sogn|S\.|Herred|H\.)$", navne[m].kerne) for m in g.medlemmer):
            score = {}
            for m in g.medlemmer:
                for e in ejer_pr_gods.get(m, []):
                    aar = set(_aar(e["periode"]))
                    for gods, anden in andre_godser.get(e["rid"], []):
                        x = gruppe_af.get(gods)
                        if x is None or x is g or not (udgave_af.get(anden, set()) & udgave_af.get(e["rid"], set())):
                            continue
                        # Et embede eller en oplysning er ikke »den rigtige gård« (fx »Fogderiet Tørning«).
                        if any(_EMBEDE_ORD_RE.search(navne[mm].original) or _IKKE_GODS_RE.search(navne[mm].original)
                               or navne[mm].ikke_gaard for mm in x.medlemmer):
                            continue
                        # Samme årstal i de to ejerforhold (»til 1780«) vejer tungest; derefter nærhed i importens
                        # rækkefølge — importen delte »Kaltenhof (Dänischenhagen Sogn)« i to rækker lige efter hinanden,
                        # med godset først.
                        fælles = len(aar & set(_aar(periode_af.get(anden))))
                        naer = (-abs(e["rid"] - anden), 1 if anden < e["rid"] else 0)
                        score[x.nr] = max(score.get(x.nr, (0, -10**9, 0)), (fælles, *naer))
            bedst = sorted(score, key=lambda n: (tuple(-v for v in score[n]), n))[:3]
            g.samme_hint = [[f"G{n}", next(x.navn for x in grupper if x.nr == n)] for n in bedst]

    def resultatnavn(x):
        a_ = x.alternativer.get(x.forvalg or "A")
        if not a_:
            return None
        sv = [o for o in a_.ops["saet"] if o["estate"] == x.overlever]
        return sv[0]["navn"] if sv else None

    s_af = {}
    for q in sammenhaenge:
        for n_ in q.grupper:
            s_af[n_] = q.nr
    navne_ud = {}
    for x in grupper:
        r = resultatnavn(x)
        if r:
            navne_ud.setdefault((navn_grund(r)[0], x.art), []).append(x)
    for x in grupper:
        if not x.forvalg or not x.alternativer[x.forvalg].tekst.startswith(("Kort navn", "Ret skrivemåden")):
            continue
        andre_g = [y for y in navne_ud.get((navn_grund(resultatnavn(x))[0], x.art), [])
                   if y is not x and navne_kolliderer(resultatnavn(x), resultatnavn(y))]
        if andre_g:
            x.forvalg = None
            x.kategori = "tvivl"
            x.tvivl.append(f"det korte navn »{resultatnavn(x)}« er også navnet på " +
                           ", ".join(f"gruppe {y.nr}" + (f" (se {s_af[y.nr]})" if s_af.get(y.nr) == s_af.get(x.nr)
                                                          and s_af.get(x.nr) else "") for y in andre_g) +
                           " — to sider med samme navn kan læseren ikke skelne; vælg selv")

    nye = {}
    for x in list(grupper) + list(hoerer):
        for a_ in x.alternativer.values():
            for o in a_.ops["opret"]:
                nye.setdefault((navn_ens(o["navn"]), o["slags"]), {}).setdefault(post_id(x), o["noegle"])
    nye_q = []
    for (nv, sl), noegler in sorted(nye.items()):
        if len(noegler) < 2:
            continue
        nr = f"N{len(nye_q) + 1}"
        navn_vis = next(o["navn"] for x in list(grupper) + list(hoerer) for a_ in x.alternativer.values()
                        for o in a_.ops["opret"] if (navn_ens(o["navn"]), o["slags"]) == (nv, sl))
        gnr = [int(k[1:]) for k in noegler if k.startswith("G")]
        q = Spoergsmaal(nr=nr, medlemmer=[m for x in grupper if x.nr in gnr for m in x.medlemmer], grupper=gnr,
                        tekst=(f"Er den nye {ART_ETIKET[sl]} »{navn_vis}«, som {' og '.join(noegler)} hver vil "
                               f"oprette, samme {ART_ETIKET[sl]}?"))
        q.ekstra = {"noegler": noegler, "faelles": f"ny:{navn_vis}"}
        q.info.append("»Ja«: der oprettes én side, og alle kopierne står på den. »Nej«: to sider med samme navn "
                      "kan læseren ikke skelne, så højst én af grupperne må oprette den (vælg »uden kopier« i en af dem).")
        q.alternativer["ja"] = Alternativ("ja", f"Ja, samme {ART_ETIKET[sl]}. Siden viser: »{navn_vis}« — én ny side "
                                                f"med ejerforholdene fra {' og '.join(noegler)}", _tomme_ops())
        q.alternativer["nej"] = Alternativ(
            "nej", f"Nej, forskellige gårde — virker kun, hvis én af grupperne fravælger kopien (»uden kopier«) eller "
                   f"vælger et andet mål, for to nye sider begge med navnet »{navn_vis}« kan læseren ikke skelne",
            _tomme_ops())
        for k in noegler:
            for x in grupper:
                if post_id(x) == k:
                    x.info.append(f"den nye {ART_ETIKET[sl]} »{navn_vis}« vil også blive oprettet af "
                                  f"{', '.join(y for y in noegler if y != k)} — se {nr}")
        nye_q.append(q)

    faste = list(faste or [])
    faste_hu = list(faste_hu or [])
    for r in faste_hu:
        mg = gruppe_af.get(r["majorat"])
        mnavn = mg.navn if mg else f"række {r['majorat']}"
        if r["gaard"] is not None:
            gnavn = f"{kort_navn(navne[r['gaard']])} (række {r['gaard']})"
            berort = [gruppe_af.get(r["gaard"]), mg]
        else:
            gnavn = f"den nye gård {r['gaard_ny']}"
            berort = [mg] + [x for x in grupper if any(
                o["navn"] == r["gaard_ny"] for a_ in x.alternativer.values() for o in a_.ops["opret"])
                or any(kd["navn"] == r["gaard_ny"] for kd in x.kopidele)]
        tekst = (f"Fast »hører under«: {gnavn} hørte under {mnavn} (række {r['majorat']}) {r['periode']} "
                 f"({r['kilde']}) — {r['godkendt']}")
        for x in berort:
            if x is not None and tekst not in x.info:
                x.info.insert(0, tekst)
    for r in faste:
        for e in {r["fra"], r["til_raekke"]}:
            x = gruppe_af.get(e)
            if x is not None:
                tekst = (f"Fast rettelse: ejerforhold {r['relation']} ({r['periode'] or 'uden periode'}) flyttes fra "
                         f"række {r['fra']} til række {r['til_raekke']} ({kort_navn(navne[r['til_raekke']])}"
                         + (f" ved {region(r['sted'])}" if r.get("sted") else "") + f") — {r['godkendt']}")
                if tekst not in x.info:
                    x.info.insert(0, tekst)

    return Forslag(grupper=grupper, sammenhaenge=sammenhaenge, hoerer=hoerer, nye=nye_q, raekker=estates, navne=navne,
                   snapshots=snapshots, ejer_pr_gods=ejer_pr_gods, media_pr_gods=media_pr_gods,
                   sprunget_over=sorted(sammenlagt_allerede), kilder=dict(data.get("kilder", {})), faste=faste, faste_hu=faste_hu)


# ---------------------------------------------------------------- planens vagter

def valider_plan(p: dict, snapshots: set) -> None:
    fra = [s["fra"] for s in p.get("sammenlaeg", [])]
    til = {s["til"] for s in p.get("sammenlaeg", [])}
    if len(fra) != len(set(fra)):
        raise PlanFejl("en række lægges sammen mere end én gang")
    if set(fra) & til:
        raise PlanFejl(f"kæde: {sorted(set(fra) & til)} er både fra og til")
    if set(fra) & snapshots:
        raise PlanFejl(f"rækker med slettede ejerforhold lægges sammen væk: {sorted(set(fra) & snapshots)}")
    fl = [f_["relation"] for f_ in p.get("flyt", [])]
    if len(fl) != len(set(fl)):
        raise PlanFejl(f"samme relation flyttes flere gange: {sorted({x for x in fl if fl.count(x) > 1})}")
    kp = [(k["relation"], k["til"]) for k in p.get("kopier", [])]
    if len(kp) != len(set(kp)):
        raise PlanFejl("samme kopi står flere gange")
    oprettet = {o["noegle"] for o in p.get("opret", [])}
    maal = ([k["til"] for k in p.get("kopier", [])] + [f["til"] for f in p.get("flyt", [])] +
            [h["gaard"] for h in p.get("hoerer_under", [])] + [h["majorat"] for h in p.get("hoerer_under", [])])
    for x in maal:
        if isinstance(x, str) and x not in oprettet:
            raise PlanFejl(f"{x} bruges, men oprettes ikke")
        if x in set(fra):
            raise PlanFejl(f"række {x} er mål for en kopi/flytning, men lægges selv sammen væk")
    art = {s["estate"]: s.get("slags") for s in p.get("saet", [])}
    art.update({o["noegle"]: o.get("slags") for o in p.get("opret", [])})
    for s in p.get("saet", []):
        if "slags" not in s:
            raise PlanFejl(f"saet for {s['estate']} mangler slags (NULL betyder »ukendt«, ikke »uændret«)")
    for h in p.get("hoerer_under", []):
        if art.get(h["gaard"]) != "gård" or art.get(h["majorat"]) not in MAJORAT:
            raise PlanFejl(f"hører_under {h['gaard']} → {h['majorat']} uden gård/majorat-art i planen")
        if not h.get("citat") or not h.get("source"):
            raise PlanFejl(f"hører_under {h['gaard']} → {h['majorat']} mangler kilde eller citat")


# ---------------------------------------------------------------- arket

def tjek_ark_sti(sti: Path) -> Path:
    s = Path(os.path.abspath(sti)).resolve()
    if s == REPO or REPO in s.parents:
        raise SystemExit(f"arket må ikke ligge i repo'et ({REPO}); vælg en sti udenfor")
    return s


def _e(x) -> str:
    return html.escape("" if x is None else str(x))


CSS = """
:root{--bg:#fbfaf7;--fg:#1d1b17;--muted:#6b665c;--card:#ffffff;--line:#e4e0d6;--accent:#7a4b12;
--warn-bg:#fff3e0;--warn-fg:#8a4b00;--ok-bg:#eaf5ea;--ok-fg:#25622b;--chip:#f1ede4;--fokus:#2f6fd6;--fejl:#b3261e}
@media (prefers-color-scheme: dark){:root:not([data-theme="light"]){--bg:#16150f;--fg:#ece8de;--muted:#a59f92;
--card:#1f1e17;--line:#38352b;--accent:#e0a85a;--warn-bg:#3a2a12;--warn-fg:#ffc77a;--ok-bg:#1c3220;--ok-fg:#8fd69a;
--chip:#2a2820;--fokus:#7fb0ff;--fejl:#ff8a80}}
:root[data-theme="dark"]{--bg:#16150f;--fg:#ece8de;--muted:#a59f92;--card:#1f1e17;--line:#38352b;--accent:#e0a85a;
--warn-bg:#3a2a12;--warn-fg:#ffc77a;--ok-bg:#1c3220;--ok-fg:#8fd69a;--chip:#2a2820;--fokus:#7fb0ff;--fejl:#ff8a80}
*{box-sizing:border-box}html,body{overflow-x:hidden}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}
main{max-width:980px;margin:0 auto;padding:0 16px 80px;overflow-wrap:anywhere}
header.top{position:sticky;top:0;z-index:5;background:var(--bg);border-bottom:1px solid var(--line);padding:8px 16px}
header.top .indre{max-width:980px;margin:0 auto;display:flex;flex-wrap:wrap;gap:6px 10px;align-items:center}
.bar{flex:1 1 180px;height:10px;background:var(--chip);border-radius:999px;overflow:hidden}
.bar i{display:block;height:100%;background:var(--ok-fg);width:0}
button,select,input[type=search],input[type=text],textarea{font:inherit;color:inherit;background:var(--card);
border:1px solid var(--line);border-radius:8px;padding:4px 10px}
button{cursor:pointer}button.primaer{background:var(--accent);color:var(--bg);border-color:var(--accent)}
.filtre label{margin-right:8px;white-space:nowrap}
h1{font-size:1.5rem;margin:.6em 0 .2em}h2{margin-top:1.6em;border-bottom:2px solid var(--line);padding-bottom:.2em}
.muted{color:var(--muted)}.kort{background:var(--card);border:1px solid var(--line);border-radius:10px;
padding:12px 14px;margin:12px 0;scroll-margin-top:120px}
.kort.aktiv{outline:3px solid var(--fokus);outline-offset:2px}.kort.besvaret{border-left:6px solid var(--ok-fg)}
.kort.mangler{border-left:6px solid var(--warn-fg)}
.kort h3{margin:0 0 .4em;font-size:1.1rem}.nr{color:var(--accent);font-weight:700;margin-right:.3em}
.chip{display:inline-block;background:var(--chip);border-radius:999px;padding:0 .6em;font-size:.85rem;margin-left:.3em}
.tvivl{background:var(--warn-bg);color:var(--warn-fg);border-radius:8px;padding:6px 10px;margin:6px 0}
.forslag{background:var(--ok-bg);color:var(--ok-fg);border-radius:999px;padding:0 .6em;font-size:.8rem;font-weight:600}
.vaelg{background:var(--warn-bg);color:var(--warn-fg);border-radius:999px;padding:0 .6em;font-size:.8rem;font-weight:600}
.tabel{overflow-x:auto;max-width:100%}table{border-collapse:collapse;width:100%;font-size:.9rem}
@media (max-width:600px){table{font-size:.8rem}th,td{padding:3px 4px}}
th,td{text-align:left;vertical-align:top;padding:4px 6px;border-top:1px solid var(--line)}
th{color:var(--muted);font-weight:600}ul{margin:.3em 0;padding-left:1.2em}
fieldset.valg{border:1px solid var(--line);border-radius:8px;margin:8px 0 0;padding:6px 10px}
fieldset.valg legend{font-weight:600;padding:0 4px}
fieldset.valg label{display:block;padding:4px 0;cursor:pointer}fieldset.valg label b{color:var(--accent)}
.hfelter{display:none;margin:6px 0 0 24px}.hfelter.vis{display:block}.hfelter label{display:block;margin:4px 0}
.hfelter input,.hfelter textarea,.hfelter select{width:100%}.fejl{color:var(--fejl);font-weight:600}
details summary{cursor:pointer;font-weight:600}code,kbd{font-size:.9em}
.skjult{display:none}#kopiboks{width:100%;height:8em;display:none}
.problem{margin:.2em 0 .5em}
.delfelter,.sammefelt{display:none;margin:6px 0 0 24px}.delfelter.vis,.sammefelt.vis{display:block}
.sammefelt input{width:100%}
.fordelfelt{display:none;margin:6px 0 0 24px}.fordelfelt.vis{display:block}
.frad{display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin:4px 0;padding:6px;border:1px dashed var(--line);
border-radius:8px}.frad>span:first-child{flex-basis:100%}.frad input,.frad select{flex:1 1 140px;min-width:0}
.frad .skjul{display:none}.egetnavn{margin:8px 0 0}.egetnavn input{width:100%;max-width:420px}
.konfliktboks button{margin-left:6px}.kopivalg{margin:6px 0}.kopivalg label{display:block;margin:4px 0}.hint{background:var(--chip);border-radius:8px;padding:4px 10px;margin:6px 0}
.delraekke{display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin:4px 0;padding:6px;border:1px dashed var(--line);
border-radius:8px}.delraekke input,.delraekke select{flex:1 1 140px;min-width:0}.d-info{flex-basis:100%;font-size:.85rem}
fieldset.spejl{border-style:dashed}.afgjort-note:empty{display:none}
.afgjort-note{background:var(--ok-bg);color:var(--ok-fg);border-radius:8px;padding:6px 10px;margin:8px 0 0;font-weight:600}
.kort.afgjort fieldset.valg:not(.spejl){opacity:.45}
.konfliktboks{display:none;max-width:980px;margin:6px auto 0;background:var(--warn-bg);color:var(--fejl);
border:2px solid var(--fejl);border-radius:8px;padding:4px 10px;max-height:40vh;overflow:auto}
.konfliktboks.vis{display:block}.konfliktboks a{color:inherit;font-weight:600}
.kort.konflikt{border:2px solid var(--fejl);box-shadow:0 0 0 2px var(--fejl) inset}#aendret{display:none}#aendret.vis{display:block}
"""


def _raekker_html(f, medl, overlever):
    rk = []
    for m in medl:
        e = f.raekker[m]
        ejer = f.ejer_pr_gods.get(m, [])
        udg = {}
        for x in ejer:
            for k in x["kilder"]:
                u = k["udgave"].replace("DAA ", "")
                udg[u] = udg.get(u, 0) + 1
        per = "; ".join(f"{x['rid']}: {_e((x['periode'] or '').strip() or 'uden periode')}" for x in ejer)
        bil = ", ".join(f"media {_e(b['media_id'])} ({_e(b['slags'])}, relation {_e(b['rid'])})"
                        for b in f.media_pr_gods.get(m, []))
        maerker = []
        if m == overlever:
            maerker.append("bliver stående")
        if m in f.snapshots:
            maerker.append("slettet ejerforhold i historikken")
        rk.append(f"<tr><td>{m}</td><td>{_e(e['navn'])}{''.join(f'<span class=chip>{_e(x)}</span>' for x in maerker)}"
                  f"</td><td>{_e(', '.join(f'{u} ({n})' for u, n in sorted(udg.items(), reverse=True)) or '—')}</td>"
                  f"<td>{len(ejer)}{' — ' + per if per else ''}</td><td>{bil or '—'}</td>"
                  f"<td>{_e(e.get('sted') or '—')}</td></tr>")
    return ("<div class=tabel><table><tr><th>Række</th><th>Navn i databasen (bogens form)</th><th>Udgave</th>"
            "<th>Ejerforhold (antal — relation: periode)</th><th>Billeder</th><th>Sted</th></tr>" + "".join(rk) +
            "</table></div>")


def valg_hash(p) -> str:
    """Fingeraftryk af en posts valgmuligheder (koder og operationer, ikke teksten). Gemte svar i browseren
    genbruges kun, hvis fingeraftrykket er uændret."""
    ops = {k: {"adskilt": a.adskilt, **a.ops} for k, a in sorted(p.alternativer.items())}
    return hashlib.sha256(json.dumps([p.forvalg, ops], sort_keys=True, ensure_ascii=False)
                          .encode("utf-8")).hexdigest()[:16]


DEL_TEKST = ("Del op i flere godser. Hver del bliver sin egen side: del 1 er denne række (eller lægges ind i en "
             "eksisterende gruppe), og de øvrige dele får en kopi af gruppens ejerforhold; bogens fulde tekst gemmes "
             "som citat ved ejerforholdene")
RETSFORM_HINT = "Fideikommis-, stamhus-, grev-, baroni- er ejerskabsformer, ikke gårdnavne."
IKKE_TEKST = ("Ikke et gods (skjules). Rækken skjules fra listen og beholder sit navn; teksten står fortsat i "
              "biografien, og ejerforholdene behandles i fase 2")
SAMME_TEKST = ("Samme gods som en anden gruppe. Alle rækkerne lægges ind i den valgte gruppes række, og bogens "
               "fulde tekst gemmes som citat ved ejerforholdene — brug det også, når rækken slet ikke er et gods, men "
               "et sted eller en oplysning om et andet gods")


FORDEL_TEKST = ("Fordel rækkerne. Vælg for hver række, om den hører til denne gruppes side, til en anden gruppe, "
                "skal være sin egen side eller ikke er et gods. Den række, der bliver stående, bliver altid på "
                "gruppens side")


def _kopi_html(f, g) -> str:
    """Valg pr. »med …«-led (kopi af ejerforholdet), så »Fordel« og »Samme« ikke taber kopierne."""
    if not g.kopidele:
        return ""
    navn_af = {f"G{x.nr}": x.navn for x in f.grupper}
    ud = ["<div class=kopivalg><p class=muted>Bogen nævner flere gårde i navnet. Skal ejerforholdet også stå på "
          "dem?</p>"]
    for i, kd in enumerate(g.kopidele):
        opts = ("" if kd["forslag"] else "<option value=\"\">— vælg —</option>") + \
            f"<option value=ingen>ingen kopi</option>" + "".join(
                f"<option value=\"{_e(m)}\"{' selected' if m == kd['forslag'] else ''}>"
                + (_e(f"ny gård »{kd['navn']}«") if m == "ny" else _e(f"gruppe {m[1:]} »{navn_af.get(m, '')}«"))
                + "</option>" for m in kd["muligheder"])
        ud.append(f"<label>»{_e(kd['del'])}« (fra række {kd['raekke']}): <select class=k-valg data-i=\"{i}\">"
                  f"{opts}</select></label>")
    ud.append("</div>")
    return "".join(ud)


def _fordel_html(f, g) -> str:
    raekker = []
    for m in g.medlemmer:
        ov = m == g.overlever
        n = f.raekker[m]["navn"] or ""
        raekker.append(
            f"<div class=frad data-r=\"{m}\" data-flyt=\"{1 if m in g.flytbare else 0}\" "
            f"data-uden=\"{1 if not f.ejer_pr_gods.get(m) else 0}\" data-navn=\"{_e(n)}\" "
            f"data-med=\"{_e(', '.join(kd['del'] for kd in g.kopidele if kd['raekke'] == m))}\">"
            f"<span>række {m} »{_e(n)}«{' (bliver stående)' if ov else ''}</span>"
            f"<select class=f-type{' disabled' if ov else ''} aria-label=\"Hvor hører rækken til\">"
            f"<option value=her>denne gruppes side</option><option value=anden>en anden gruppe</option>"
            f"<option value=ny>sin egen nye side</option><option value=ikke>ikke et gods</option></select>"
            f"<input type=text class=f-maal list=grupperliste placeholder=\"søg gruppe\" aria-label=\"Gruppe\">"
            f"<input type=text class=f-navn placeholder=\"navn på den nye side\" aria-label=\"Navn\">"
            f"<select class=f-slags aria-label=Slags><option value=gård>gård</option><option value=grevskab>grevskab"
            f"</option><option value=baroni>baroni</option><option value=stamhus>stamhus</option>"
            f"<option value=\"\">slags ikke angivet</option></select><span class=\"f-info muted\"></span></div>")
    return (f"<div class=fordelfelt data-fordel=\"G{g.nr}\"><p class=muted>Rækker med slettede ejerforhold i "
            f"historikken kan ikke lægges ind andre steder; vælg »sin egen nye side« eller »ikke et gods« for dem.</p>"
            + "".join(raekker) + _kopi_html(f, g) + f"<div class=fejl data-fordelfejl=\"G{g.nr}\"></div></div>")


def _eget_navn_html(f, g) -> str:
    uden = not f.ejer_pr_gods.get(g.overlever)
    forkl = (f"Bogens navn »{f.raekker[g.overlever]['navn']}« har ingen ejerforhold at gemmes ved, så siden beholder "
             f"navnet." if uden else "Valgfrit: et andet navn til gruppens side — kun godsets navn, eller med et sted i "
             "parentes, når to godser hedder det samme (fx »Gottesgabe (Lolland)«).")
    return (f"<div class=egetnavn><label>Eget navn <input type=text class=e-navn{' disabled' if uden else ''} "
            f"placeholder=\"fx Gottesgabe (Lolland)\"></label><span class=muted> {_e(forkl)}</span>"
            f"<div class=fejl data-egetfejl=\"G{g.nr}\"></div></div>")


def _samme_html(g, f=None) -> str:
    ikke = ("<div class=hint>Forslag: Ikke et gods — navnet lyder som bogens oplysning om et ejerforhold, ikke som et "
            "gods <button type=button class=i-vaelg>vælg</button></div>" if g.ikke_hint else "")
    hint = ikke + "".join(f"<div class=hint>Mulig rigtig gård: <a href=\"#{_e(gid)}\">gruppe {_e(gid[1:])} »{_e(navn)}«</a> "
                   f"(samme ejer, samme udgave) <button type=button class=s-vaelg data-maal=\"{_e(gid)}\">vælg</button>"
                   f"</div>" for gid, navn in g.samme_hint)
    return (f"{hint}<div class=sammefelt data-samme=\"G{g.nr}\"><label>Læg rækkerne ind i gruppe "
            f"<input type=text class=s-maal list=grupperliste placeholder=\"søg navn eller nummer\"></label>"
            f"<span class=\"s-info muted\"></span>{_kopi_html(f, g) if f is not None else ''}"
            f"<div class=fejl data-sammefejl=\"G{g.nr}\"></div></div>")


def _del_html(g) -> str:
    return (f"<div class=delfelter data-del=\"G{g.nr}\" data-forslag=\"{_e(json.dumps(g.dele_forslag, ensure_ascii=False))}\">"
            f"<p class=muted>Skriv kun godsets eget navn. {_e(RETSFORM_HINT)} Mål: lad feltet stå tomt for en ny "
            f"side, eller vælg en eksisterende gruppe (søg på navn eller nummer).</p>"
            f"<div class=delliste></div><button type=button class=deltilfoej>Tilføj del</button>"
            f"<div class=fejl data-delfejl=\"G{g.nr}\"></div></div>")


def _valg_html(pid: str, p, forvalg: str | None, legend: str = "Dit valg", del_op: bool = False, f=None) -> str:
    ud = [f"<fieldset class=valg><legend>{_e(legend)}</legend>"]
    for kode, a in p.alternativer.items():
        checked = " checked" if forvalg == kode else ""
        maerke = " <span class=forslag>Forslag</span>" if p.forvalg == kode else ""
        ud.append(f"<label><input type=radio name=\"{_e(pid)}\" value=\"{_e(kode)}\"{checked}> "
                  f"<b>{_e(kode)}</b> — {_e(a.tekst)}{maerke}</label>")
    if del_op:
        ud.append(f"<label><input type=radio name=\"{_e(pid)}\" value=\"del\"> <b>Del</b> — {_e(DEL_TEKST)}</label>")
        ud.append(f"<label><input type=radio name=\"{_e(pid)}\" value=\"samme\"> <b>Samme</b> — "
                  f"{_e(SAMME_TEKST)}</label>")
        ud.append(f"<label><input type=radio name=\"{_e(pid)}\" value=\"ikke\"> <b>Ikke</b> — "
                  f"{_e(IKKE_TEKST)}</label>")
        if len(p.medlemmer) > 1:
            ud.append(f"<label><input type=radio name=\"{_e(pid)}\" value=\"fordel\"> <b>Fordel</b> — "
                      f"{_e(FORDEL_TEKST)}</label>")
    ud.append("</fieldset>")
    if del_op:
        ud.append(_del_html(p) + _samme_html(p, f) + (_fordel_html(f, p) if len(p.medlemmer) > 1 else "") +
                  _eget_navn_html(f, p))
    return "".join(ud)


def _flag_html(tvivl: list, info: list) -> str:
    tv = "".join(f"<div class=tvivl>{_e(t)}</div>" for t in tvivl)
    return tv + (("<ul>" + "".join(f"<li>{_e(t)}</li>" for t in info) + "</ul>") if info else "")


def _spejl_html(f, q, g) -> str:
    """S/N-spørgsmålet gentaget inde i gruppens kort; bundet til samme svar som spørgsmålets eget kort."""
    andre = [n for n in q.grupper if n != g.nr]
    navn_af = {x.nr: x.navn for x in f.grupper}
    if q.nr.startswith("S"):
        legend = (f"Samme gods som {', '.join(f'gruppe {n} »{navn_af[n]}«' for n in andre)}? ({q.nr})")
        etiket = {"ja": "Ja, samme gods", "nej": "Nej, forskellige godser",
                  "delvis": f"Kun nogle (vælg hvilke i {q.nr})"}
    else:
        legend = f"{q.tekst} ({q.nr})"
        etiket = {"ja": "Ja, samme gård (én ny side)", "nej": "Nej, forskellige"}
    ud = [f"<fieldset class=\"valg spejl\" data-spejl=\"{_e(q.nr)}\"><legend>{_e(legend)} "
          f"<a href=\"#{_e(q.nr)}\">se spørgsmålet</a></legend>"]
    for kode in q.alternativer:
        ud.append(f"<label><input type=radio name=\"{_e(q.nr)}~G{g.nr}\" value=\"{_e(kode)}\"> "
                  f"{_e(etiket.get(kode, kode))}</label>")
    ud.append("</fieldset>")
    return "".join(ud)


def _gruppe_html(f, g, spejle=()) -> str:
    pid = post_id(g)
    skal = g.forvalg is None
    kat = "tvivl" if skal else g.kategori
    maerke = " <span class=vaelg>Du skal vælge</span>" if skal else ""
    soeg = " ".join([str(g.nr), pid, g.navn] + [f.raekker[m]["navn"] or "" for m in g.medlemmer]).lower()
    hoved = (f"<h3><span class=nr>{g.nr}</span>{_e(g.navn)}<span class=chip>{_e(ART_ETIKET[g.art])}</span>"
             f"<span class=chip>{len(g.medlemmer)} række{'r' if len(g.medlemmer) > 1 else ''}</span>{maerke}</h3>")
    indhold = (f"<p class=problem><b>Hvad er problemet?</b> {_e(g.problem)}</p>" +
               _raekker_html(f, g.medlemmer, g.overlever) + _flag_html(g.tvivl, g.info) +
               "".join(_spejl_html(f, q, g) for q in spejle) + "<div class=afgjort-note></div>" +
               "<div class=fejl data-fast></div>")
    # Alle grupper kan deles op i flere godser (»Del«), så alle gruppekort er beslutningskort.
    if skal:
        valg = _valg_html(pid, g, None, del_op=True, f=f)
    elif kat == "enkel":
        valg = f"<details><summary>ret</summary>{_valg_html(pid, g, g.forvalg, del_op=True, f=f)}</details>"
    else:
        valg = _valg_html(pid, g, g.forvalg, del_op=True, f=f)
    beslut = True
    attrs = (f"class=kort id=\"{pid}\" data-kat=\"{kat}\" data-skal=\"{1 if skal else 0}\" "
             f"data-forvalg=\"{_e(g.forvalg or '')}\" data-soeg=\"{_e(soeg)}\" data-valghash=\"{valg_hash(g)}\" "
             f"data-navn=\"{_e(g.navn)}\""
             + (f" data-uden-ejer=\"{_e(f.raekker[g.overlever]['navn'])}\""
                if not f.ejer_pr_gods.get(g.overlever) else "")
             + (f" data-id=\"{pid}\"" if beslut else ""))
    if kat == "enkel":
        return f"<section {attrs}>{hoved}<details><summary>vis rækker</summary>{indhold}</details>{valg}</section>"
    return f"<section {attrs}>{hoved}{indhold}{valg}</section>"


def _spoergsmaal_html(f, q, kilder: dict) -> str:
    pid = post_id(q)
    soeg = " ".join([pid, q.tekst] + [f.raekker[m]["navn"] or "" for m in q.medlemmer]).lower()
    ud = [f"<section class=kort id=\"{pid}\" data-id=\"{pid}\" data-kat=\"{pid[0]}\" data-skal=\"1\" data-forvalg=\"\" "
          f"data-soeg=\"{_e(soeg)}\" data-valghash=\"{valg_hash(q)}\"><h3><span class=nr>{_e(pid)}</span>{_e(q.tekst)} "
          f"<span class=vaelg>Du skal vælge</span></h3>",
          f"<p class=muted>Grupper: {', '.join(f'<a href=#G{n}>{n}</a>' for n in q.grupper)}</p>",
          _raekker_html(f, q.medlemmer, None), _flag_html([], q.info), _valg_html(pid, q, None, "Dit svar"),
          f"<div class=fejl data-sfejl=\"{_e(pid)}\"></div>",
          f"<div class=\"muted hside\" data-hside=\"{_e(pid)}\"></div>" if pid.startswith("H") else ""]
    if pid.startswith("H"):
        hu = (q.alternativer["ja"].ops["hoerer_under"] or [{}])[0]
        valgt_kilde = hu.get("source")
        opts = "<option value=\"\">vælg udgave</option>" + "".join(
            f"<option value=\"{_e(sid)}\"{' selected' if sid == valgt_kilde else ''}>{_e(navn)}</option>"
            for navn, sid in sorted(kilder.items()) if navn.startswith("DAA"))
        ud.append(f"<div class=hfelter data-h=\"{pid}\"><p class=muted>Udfyld ved »ja«. Udgave og bogens ord skal "
                  f"med; perioden kan stå tom, hvis bogen ikke angiver den.</p>"
                  f"<label>Periode <input type=text name=\"{pid}-periode\" value=\"{_e(hu.get('periode') or '')}\" "
                  f"placeholder=\"fx 1729-1924\"></label>"
                  f"<label>Udgave <select name=\"{pid}-kilde\">{opts}</select></label>"
                  f"<label>Bogens ord (citat) <textarea name=\"{pid}-citat\" rows=2>{_e(hu.get('citat') or '')}"
                  f"</textarea></label><div class=fejl data-fejl=\"{pid}\"></div></div>")
    if "delvis" in q.alternativer:
        ud.append(f"<div class=hfelter data-delvis=\"{pid}\"><p class=muted>Sæt flueben ved de grupper, der er samme "
                  f"gods (mindst to):</p>" +
                  "".join(f"<label><input type=checkbox name=\"{pid}-gruppe\" value=\"G{n}\"> gruppe {n} "
                          f"({_e(next(g.navn for g in f.grupper if g.nr == n))})</label>" for n in q.grupper) +
                  f"<div class=fejl data-fejl=\"{pid}\"></div></div>")
    ud.append("</section>")
    return "".join(ud)


JS_KONFLIKT = r"""
function navnEns(s) {
  return String(s || "").normalize("NFC").toLowerCase().replace(/[\u2010-\u2014-]/g, "-").replace(/\s+/g, " ").trim();
}
function har(o, k) { return Object.prototype.hasOwnProperty.call(o, k); }
// Ordret oversættelse af navn_grund() og navne_kolliderer() i forslag.py.
function navnGrund(navn) {
  var s = String(navn || ""), m = /\(([^()]*)\)/.exec(s);
  return [navnEns(s.split(/\s*\(/)[0]), m ? navnEns(m[1]) : ""];
}
function navneKolliderer(a, b) {
  var x = navnGrund(a), y = navnGrund(b);
  return x[0] === y[0] && !(x[1] && y[1] && x[1] !== y[1]);
}
// Ordret oversættelse af del_alt() i forslag.py; testes mod Python med node.
function delAlt(poster, pid, dele) {
  var x = poster[pid], ov = x.overlever, flyt = {}, saet = [], opret = [], sammen = [], kopier = [];
  x.flytbare.forEach(function (m) { flyt[m] = true; });
  var p1 = dele[0], til = p1.maal === "ny" ? ov : poster[p1.maal].overlever;
  x.medlemmer.forEach(function (m) {
    if (m === ov && p1.maal === "ny") saet.push([ov, p1.navn, p1.slags]);
    else if (flyt[m]) sammen.push([m, til]);
    else saet.push([m, x.navne[String(m)], p1.slags]);
  });
  dele.slice(1).forEach(function (d) {
    var maal;
    if (d.maal === "ny") { maal = "ny:" + pid + ":" + d.navn; opret.push([maal, d.navn, d.slags]); }
    else maal = poster[d.maal].overlever;
    x.ejerforhold.forEach(function (e) { kopier.push([e[0], maal, e[1]]); });
  });
  return { saet: saet, opret: opret, fra: sammen.map(function (a) { return a[0]; }), sammen: sammen, kopier: kopier };
}
// Ordret oversættelse af kopi_ops() i forslag.py.
function kopiOps(poster, pid, valgK, raekker) {
  var opret = [], kopier = [];
  (poster[pid].kopidele || []).forEach(function (kd, i) {
    var v = valgK && i < valgK.length ? valgK[i].maal : "ingen", maal;
    if (v === "ingen" || raekker.indexOf(kd.raekke) < 0) return;
    if (v === "ny") {
      maal = "ny:" + pid + ":" + kd.navn;
      if (!opret.some(function (o) { return o[0] === maal; })) opret.push([maal, kd.navn, kd.slags]);
    } else maal = poster[v].overlever;
    kd.relationer.forEach(function (r) { kopier.push([r[0], maal, r[1]]); });
  });
  return [opret, kopier];
}
// Ordret oversættelse af fordel_alt() og eget_navn_paa() i forslag.py.
function fordelAlt(poster, pid, v) {
  var x = poster[pid], ov = x.overlever, saet = [[ov, v.navn || x.sidenavn, x.sideslags]], sammen = [];
  x.medlemmer.forEach(function (m) {
    if (m === ov) return;
    var r = v.raekker[String(m)];
    if (r.maal === "her") sammen.push([m, ov]);
    else if (r.maal === "ny") saet.push([m, r.navn, r.slags]);
    else if (r.maal === "ikke") saet.push([m, x.navne[String(m)], "ikke_gods"]);
    else sammen.push([m, poster[r.maal].overlever]);
  });
  var her = [ov];
  Object.keys(v.raekker).forEach(function (m) { if (v.raekker[m].maal === "her") her.push(Number(m)); });
  var ko = kopiOps(poster, pid, v.kopier || [], her);
  return { saet: saet, opret: ko[0], fra: sammen.map(function (a) { return a[0]; }), sammen: sammen, kopier: ko[1] };
}
function egetNavnPaa(a, ov, navn) {
  if (!a.saet.some(function (r) { return r[0] === ov; })) return null;
  var ud = {}; Object.keys(a).forEach(function (k) { ud[k] = a[k]; });
  ud.saet = a.saet.map(function (r) { return [r[0], r[0] === ov ? navn : r[1], r[2]]; });
  return ud;
}
// Ordret oversættelse af ikke_alt() i forslag.py.
function ikkeAlt(poster, pid) {
  var x = poster[pid];
  return { saet: x.medlemmer.map(function (m) { return [m, x.navne[String(m)], "ikke_gods"]; }), opret: [], fra: [],
           sammen: [], kopier: [] };
}
// Ordret oversættelse af samme_alt() i forslag.py.
function sammeAlt(poster, pid, maal, kopierValg) {
  var x = poster[pid], til = poster[maal].overlever, flyt = {};
  x.flytbare.forEach(function (m) { flyt[m] = true; });
  var sammen = x.medlemmer.filter(function (m) { return flyt[m]; }).map(function (m) { return [m, til]; });
  var ko = kopiOps(poster, pid, kopierValg || [], x.medlemmer);
  return { saet: [], opret: ko[0], fra: sammen.map(function (a) { return a[0]; }), sammen: sammen, kopier: ko[1] };
}
// Ordret oversættelse af faste_advarsler() i forslag.py; testes mod Python med node.
function fasteAdvarsler(D, valg) {
  if ((!D.faste || !D.faste.length) && (!D.faste_hu || !D.faste_hu.length)) return [];
  var alt = D.alt, poster = D.poster, forvalg = D.forvalg, afg = afgjorte(D, valg);
  function kode(pid) {
    if (har(afg, pid)) return null;
    return har(valg, pid) ? valg[pid].svar : (har(forvalg, pid) ? forvalg[pid] : null);
  }
  var opsl = {}, erstattet = {};
  Object.keys(poster).forEach(function (pid) {
    var x = poster[pid], k = kode(pid);
    if (x.type !== "S" || (k !== "ja" && k !== "delvis")) return;
    var gl = k === "ja" ? x.grupper : x.grupper.filter(function (g) { return valg[pid].grupper.indexOf(g) >= 0; });
    gl.slice(1).forEach(function (g) {
      x.flyttes[g].forEach(function (m) { opsl[m] = poster[gl[0]].overlever; });
      erstattet[g] = true;
    });
  });
  var tilAf = {}, ikke = {}, slagsAf = {}, nye = {}, nyOm = {};
  Object.keys(poster).forEach(function (pid) {
    var x = poster[pid];
    if (x.type === "N" && kode(pid) === "ja") Object.keys(x.noegler).forEach(function (k) { nyOm[x.noegler[k]] = x.faelles; });
  });
  Object.keys(alt).forEach(function (pid) {
    var k = kode(pid), a;
    if (k === "del") a = delAlt(poster, pid, valg[pid].dele);
    else if (k === "samme") a = sammeAlt(poster, pid, valg[pid].maal, valg[pid].kopier);
    else if (k === "ikke") a = ikkeAlt(poster, pid);
    else if (k === "fordel") a = fordelAlt(poster, pid, valg[pid]);
    else if (k === null || k === undefined || !har(alt[pid], k)) return;
    else a = alt[pid][k];
    if (!erstattet[pid]) a.sammen.forEach(function (p) { if (!har(tilAf, p[0])) tilAf[p[0]] = p[1]; });
    a.saet.forEach(function (r) {
      if (r[2] === "ikke_gods" && !(erstattet[pid] && har(opsl, r[0]))) ikke[r[0]] = true;
      if (!(erstattet[pid] && har(opsl, r[0]))) slagsAf[r[0]] = r[2];
    });
    a.opret.forEach(function (o) { var n = har(nyOm, o[0]) ? nyOm[o[0]] : o[0]; if (!har(nye, n)) nye[n] = [o[1], o[2]]; });
  });
  Object.keys(opsl).forEach(function (m) { if (!har(tilAf, m)) tilAf[m] = opsl[m]; });
  function side(e) { var t = har(tilAf, e) ? tilAf[e] : e; return har(opsl, t) ? opsl[t] : t; }
  var ud = [], MAJ = ["grevskab", "baroni", "stamhus"];
  (D.faste_hu || []).forEach(function (r, i) {
    var ms = side(r.majorat);
    if (MAJ.indexOf(har(slagsAf, ms) ? slagsAf[ms] : null) < 0) ud.push({ hoerer: i, fejl: "ikke_majorat", side: ms });
    if (r.gaard !== null && r.gaard !== undefined) {
      var gs = side(r.gaard);
      if ((har(slagsAf, gs) ? slagsAf[gs] : null) !== "gård") ud.push({ hoerer: i, fejl: "ikke_gaard", side: gs });
    } else {
      var fund = Object.keys(nye).filter(function (n) { return navnEns(nye[n][0]) === navnEns(r.gaard_ny) && nye[n][1] === "gård"; });
      if (fund.length !== 1) ud.push({ hoerer: i, fejl: fund.length ? "flere_ny" : "mangler_ny", side: null });
    }
  });
  (D.faste || []).forEach(function (r) {
    var fs = side(r.fra), ts = side(r.til);
    if (fs === ts) ud.push({ relation: r.relation, fejl: "samme_side", side: ts });
    else if (har(ikke, ts)) ud.push({ relation: r.relation, fejl: "ikke", side: ts });
  });
  return ud;
}
// Ordret oversættelse af afgjorte() i forslag.py; testes mod Python med node.
function afgjorte(D, valg) {
  var poster = D.poster, kun = {}, ud = {};
  (D.kun_navn || []).forEach(function (g) { kun[g] = true; });
  Object.keys(poster).forEach(function (pid) {
    var x = poster[pid], v = har(valg, pid) ? valg[pid] : null;
    if (x.type !== "S" || !v || (v.svar !== "ja" && v.svar !== "delvis")) return;
    var gl = v.svar === "ja" ? x.grupper
      : x.grupper.filter(function (g) { return (v.grupper || []).indexOf(g) >= 0; });
    gl.slice(1).forEach(function (g) {
      var vg = har(valg, g) ? valg[g] : null;
      if (kun[g] && x.flyttes[g].length === poster[g].medlemmer.length && !(vg && ["del", "samme", "ikke", "fordel"].indexOf(vg.svar) >= 0)) ud[g] = [pid, gl[0]];
    });
  });
  return ud;
}
// Ordret oversættelse af konflikter() i forslag.py (samme regel som --flet); testes mod Python med node.
function konflikter(D, valg) {
  var alt = D.alt, poster = D.poster, forvalg = D.forvalg, afg = afgjorte(D, valg);
  function kode(pid) {
    if (har(afg, pid)) return null;
    return har(valg, pid) ? valg[pid].svar : (har(forvalg, pid) ? forvalg[pid] : null);
  }
  var opsl = {}, erstattet = {};
  Object.keys(poster).forEach(function (pid) {
    var x = poster[pid], k = kode(pid);
    if (x.type !== "S" || (k !== "ja" && k !== "delvis")) return;
    var gl = k === "ja" ? x.grupper : x.grupper.filter(function (g) { return valg[pid].grupper.indexOf(g) >= 0; });
    gl.slice(1).forEach(function (g) {
      x.flyttes[g].forEach(function (m) { opsl[m] = poster[gl[0]].overlever; });
      erstattet[g] = true;
    });
  });
  var nyOm = {};
  Object.keys(poster).forEach(function (pid) {
    var x = poster[pid];
    if (x.type === "N" && kode(pid) === "ja") Object.keys(x.noegler).forEach(function (k) { nyOm[x.noegler[k]] = x.faelles; });
  });
  var saet = {}, fra = {}, opret = {};
  Object.keys(opsl).forEach(function (m) { fra[m] = true; });
  Object.keys(alt).forEach(function (pid) {
    var k = kode(pid), a;
    if (k === "del") a = delAlt(poster, pid, valg[pid].dele);
    else if (k === "samme") a = sammeAlt(poster, pid, valg[pid].maal, valg[pid].kopier);
    else if (k === "ikke") a = ikkeAlt(poster, pid);
    else if (k === "fordel") a = fordelAlt(poster, pid, valg[pid]);
    else if (k === null || k === undefined || !har(alt[pid], k)) return;
    else {
      a = alt[pid][k];
      if (har(valg, pid) && valg[pid].navn) a = egetNavnPaa(a, poster[pid].overlever, valg[pid].navn) || a;
    }
    if (!erstattet[pid]) a.fra.forEach(function (f) { fra[f] = true; });
    a.saet.forEach(function (r) { if (erstattet[pid] && har(opsl, r[0])) return; saet[r[0]] = [r[1], r[2]]; });
    a.opret.forEach(function (r) { var n = har(nyOm, r[0]) ? nyOm[r[0]] : r[0]; if (!har(opret, n)) opret[n] = [r[1], r[2]]; });
  });
  var gAf = {};
  Object.keys(poster).forEach(function (pid) {
    var x = poster[pid]; if (x.type === "gruppe") x.medlemmer.forEach(function (m) { gAf[m] = pid; });
  });
  var sider = {}, noegler = [];
  function tilfoej(navn, sl, hvem, ny) {
    var nk = navnGrund(navn)[0], k = nk + "\u0000" + (sl || "");
    if (!har(sider, k)) { sider[k] = []; noegler.push([nk, sl || "", k]); }
    sider[k].push([navn, hvem, ny]);
  }
  Object.keys(saet).map(Number).sort(function (a, b) { return a - b; }).forEach(function (e) {
    if (har(fra, e) || saet[e][1] === "ikke_gods") return;
    tilfoej(saet[e][0], saet[e][1], har(gAf, e) ? gAf[e] : String(e), false);
  });
  Object.keys(opret).sort().forEach(function (n) {
    var d = n.split(":");
    tilfoej(opret[n][0], opret[n][1], d.length === 3 ? d[1] : n, true);
  });
  var sAf = {};
  Object.keys(poster).forEach(function (q) {
    var x = poster[q];
    if (x.type !== "S" && x.type !== "N") return;
    (x.grupper || Object.keys(x.noegler || {})).forEach(function (g) { (sAf[g] = sAf[g] || []).push(q); });
  });
  noegler.sort(function (a, b) { return a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : (a[1] < b[1] ? -1 : a[1] > b[1] ? 1 : 0); });
  var ud = [];
  noegler.forEach(function (n) {
    var liste = sider[n[2]], kol = false;
    for (var i = 0; i < liste.length; i++) for (var j = i + 1; j < liste.length; j++)
      if (navneKolliderer(liste[i][0], liste[j][0])) kol = true;
    if (liste.length < 2 || !kol) return;
    var hvem = liste.map(function (x) { return x[1]; }).filter(function (h, i, a) { return a.indexOf(h) === i; }).sort();
    var spm = (sAf[hvem[0]] || []).filter(function (q) {
      return hvem.every(function (h) { return (sAf[h] || []).indexOf(q) >= 0; }); }).sort();
    var navne = liste.map(function (x) { return x[0]; }).filter(function (h, i, a) { return a.indexOf(h) === i; }).sort();
    function unik(f) { return liste.filter(f).map(function (x) { return x[1]; }).filter(function (h, i, a) { return a.indexOf(h) === i; }).sort(); }
    ud.push({ navn: liste[0][0], slags: n[1] || null, antal: liste.length, hvem: hvem, spm: spm, navne: navne,
              nye: unik(function (x) { return x[2]; }), eksisterende: unik(function (x) { return !x[2]; }) });
  });
  return ud;
}
"""


JS = r"""
(function () {
  "use strict";
  var META = JSON.parse(document.getElementById("meta").textContent);
  var KD = JSON.parse(document.getElementById("konflikt").textContent);
  var antalKonflikter = 0;
  // Nøglen følger kun dataene; hvert svar bærer postens fingeraftryk (data-valghash), så et nyt ark genbruger
  // svar for uændrede poster og spørger igen, hvor valgmulighederne er ændret.
  var NOEGLE = "471-svar:" + META.kilde_hash.estate + ":" + META.kilde_hash.relation;
  var kort = Array.prototype.slice.call(document.querySelectorAll("section.kort"));
  var beslut = kort.filter(function (k) { return k.hasAttribute("data-id"); });
  var aktiv = null;
  function q(sel) { return document.querySelector(sel); }
  function felt(navn) { var el = document.querySelector('[name="' + navn + '"]'); return el ? el.value : ""; }
  function valgt(id) { var el = document.querySelector('input[name="' + id + '"]:checked'); return el ? el.value : null; }
  function hMangler(id) {
    var m = [];
    if (!felt(id + "-kilde")) m.push("udgave");
    if (!felt(id + "-citat").trim()) m.push("bogens ord");
    return m;
  }
  function delvisValgt(id) {
    return Array.prototype.map.call(document.querySelectorAll('input[name="' + id + '-gruppe"]:checked'),
                                    function (c) { return c.value; });
  }
  var AFG = {};
  var REG = {}; try { REG = JSON.parse(document.getElementById("steder").textContent); } catch (e) { REG = {}; }
  function egetNavn(id) { var k = document.getElementById(id), i = k && k.querySelector(".e-navn"); return i && !i.disabled ? i.value.trim() : ""; }
  function navnFejlJS(n) {
    if (!n) return "navnet mangler";
    if (/\d/.test(n)) return "ingen årstal";
    var m = /^(.+?) \(([^()]+)\)$/.exec(n), grund = m ? m[1] : n;
    if (/^til\s/i.test(grund) || (m && /\btil\b/i.test(m[2]))) return "ingen »til«";
    if (/[(),\[—–]/.test(grund) || /\s(ved|i|paa|på)\s[A-ZÆØÅÄÖÜ]/.test(grund)) return "kun godsets navn (evt. med sted i parentes)";
    return "";
  }
  function egetFejl(id) {
    var n = egetNavn(id), v = valgt(id);
    if (!n || v === "samme" || v === "ikke" || v === "del") return "";
    var fj = navnFejlJS(n);
    return fj ? "eget navn: " + fj : "";
  }
  function fordelRaekker(id) {
    var k = document.getElementById(id);
    return k ? Array.prototype.slice.call(k.querySelectorAll(".frad")) : [];
  }
  function kopiValg(id, felt) {
    var k = document.getElementById(id), f = k && k.querySelector(felt);
    if (!f) return null;
    var sel = f.querySelectorAll(".k-valg");
    if (!sel.length) return null;
    return Array.prototype.map.call(sel, function (s) { return { maal: s.value }; });
  }
  function kopiFejl(id, felt) {
    var kv = kopiValg(id, felt), f = [];
    if (!kv) return f;
    kv.forEach(function (x, i) {
      if (!x.maal) f.push("kopi " + (i + 1) + ": vælg, om ejerforholdet også skal stå på den nævnte gård");
      else if (x.maal.charAt(0) === "G" && har(AFG, x.maal)) f.push(afgjortTekst(x.maal, "kopien"));
      else if (x.maal.charAt(0) === "G" && erIkke(x.maal)) f.push(ikkeTekst(x.maal, "kopien"));
    });
    return f;
  }
  function fordelSvar(id) {
    var ud = { svar: "fordel", raekker: {} }, n = egetNavn(id), kv = kopiValg(id, ".fordelfelt");
    if (kv) ud.kopier = kv;
    fordelRaekker(id).forEach(function (r) {
      var t = r.querySelector(".f-type").value, o;
      if (t === "anden") o = { maal: delMaal(r.querySelector(".f-maal").value) };
      else if (t === "ny") o = { maal: "ny", navn: r.querySelector(".f-navn").value.trim(), slags: r.querySelector(".f-slags").value || null };
      else o = { maal: t };
      ud.raekker[r.getAttribute("data-r")] = o;
    });
    if (n) ud.navn = n;
    return ud;
  }
  function raekkeListe(ms) { return ms.length === 1 ? "række " + ms[0] : "rækkerne " + ms.slice(0, -1).join(", ") + " og " + ms[ms.length - 1]; }
  function fordelFejl(id) {
    var f = [], v = fordelSvar(id), afgPr = {}, ikkePr = {};
    fordelRaekker(id).forEach(function (r) {
      var m = r.getAttribute("data-r"), o = v.raekker[m], ov = r.querySelector(".f-type").disabled;
      if (!ov && (o.maal === "her" || o.maal.charAt(0) === "G" || o.maal === "?") && r.getAttribute("data-flyt") !== "1")
        f.push("række " + m + " har slettede ejerforhold i historikken og kan ikke lægges sammen væk");
      if (o.maal === "?" || o.maal === "ny" && r.querySelector(".f-type").value === "anden") f.push("række " + m + ": vælg en gruppe");
      if (o.maal === id) f.push("række " + m + ": vælg »denne gruppes side« i stedet");
      if (o.maal.charAt(0) === "G" && har(AFG, o.maal)) (afgPr[o.maal] = afgPr[o.maal] || []).push(m);
      if (o.maal.charAt(0) === "G" && o.maal !== "?" && erIkke(o.maal)) (ikkePr[o.maal] = ikkePr[o.maal] || []).push(m);
      if (o.maal === "ny") {
        var nf = navnFejlJS(o.navn);
        if (nf) f.push("række " + m + ": " + nf);
        else if (r.getAttribute("data-uden") === "1" && o.navn !== r.getAttribute("data-navn"))
          f.push("række " + m + ": har ingen ejerforhold — behold navnet »" + r.getAttribute("data-navn") + "«");
      }
    });
    kopiFejl(id, ".fordelfelt").forEach(function (t) { f.push(t); });
    Object.keys(afgPr).forEach(function (g) { f.push(afgjortTekst(g, raekkeListe(afgPr[g]))); });
    Object.keys(ikkePr).forEach(function (g) { f.push(ikkeTekst(g, raekkeListe(ikkePr[g]))); });
    var ef = egetFejl(id); if (ef) f.push(ef);
    return f;
  }
  // Spejlbesked i S-kortet: »ja« her strider mod et svar i en af gruppernes kort.
  function sFejl(sid) {
    var v = valgt(sid), ud = [];
    if (v !== "ja" && v !== "delvis") return ud;
    var x = KD.poster[sid], gl = v === "ja" ? x.grupper : x.grupper.filter(function (g) { return delvisValgt(sid).indexOf(g) >= 0; });
    gl.slice(1).forEach(function (g) {
      var vg = valgt(g);
      if (vg === "fordel") ud.push("»ja« her lægger " + gr(g) + " ind i " + gr(gl[0]) + ", men " + gr(g) + " har fået rækkerne fordelt (»Fordel«). Svar »nej« her, eller vælg et andet valg i " + gr(g) + ".");
      if (vg === "ikke") ud.push("»ja« her siger, at " + gr(g) + " er samme gods, men " + gr(g) + " er markeret »ikke et gods«. Svar »nej« her, eller fjern »ikke et gods« i " + gr(g) + ".");
      if (vg === "samme" && sammeMaal(g) !== gl[0]) ud.push("»ja« her lægger " + gr(g) + " ind i " + gr(gl[0]) + ", men " + gr(g) + " er valgt »Samme gods som " + gr(sammeMaal(g)) + "«. Svar »nej« her, eller ret »Samme gods« i " + gr(g) + ".");
      // Andre kort, der sender rækker/dele til en gruppe, som »ja« her lægger væk.
      beslut.forEach(function (k) {
        var hv = valgt(k.id), ms = [];
        if (k.id === g) return;
        if (hv === "fordel") { var fs = fordelSvar(k.id); Object.keys(fs.raekker).forEach(function (m) { if (fs.raekker[m].maal === g) ms.push(m); }); }
        if (hv === "samme" && sammeMaal(k.id) === g) ms.push("alle");
        if (hv === "del") delListe(k.id).forEach(function (d, i) { if (d.maal === g) ms.push("del " + (i + 1)); });
        if (ms.length) ud.push("»ja« her lægger " + gr(g) + " ind i " + gr(gl[0]) + ", men " + gr(k.id) + " sender " +
          (ms[0] === "alle" ? "alle sine rækker" : /^del/.test(ms[0]) ? ms.join(" og ") : raekkeListe(ms)) + " til " + gr(g) +
          ". Svar »nej« her, eller ret valget i " + gr(k.id) + ".");
      });
    });
    return ud;
  }
  function sideRegion(gid) {
    var k = document.getElementById(gid), raekker = [];
    if (!k) return "";
    var ov = KD.poster[gid].overlever; raekker.push(ov);
    KD.poster[gid].medlemmer.forEach(function (m) { if (m !== ov) raekker.push(m); });
    beslut.forEach(function (kk) {
      if (valgt(kk.id) === "fordel") {
        var fs = fordelSvar(kk.id);
        Object.keys(fs.raekker).forEach(function (m) { if (fs.raekker[m].maal === gid) raekker.push(Number(m)); });
      }
      if (valgt(kk.id) === "samme" && sammeMaal(kk.id) === gid) KD.poster[kk.id].medlemmer.forEach(function (m) { raekker.push(m); });
    });
    for (var i = 0; i < raekker.length; i++) if (REG[String(raekker[i])]) return REG[String(raekker[i])];
    return "";
  }
  var GNAVN = {};
  kort.forEach(function (k) { if (k.id.charAt(0) === "G") GNAVN[k.id] = k.getAttribute("data-navn"); });
  function delMaal(v) {
    v = String(v || "").trim();
    if (!v || /^ny/i.test(v)) return "ny";
    var m = /^g?\s*(\d+)/i.exec(v);
    return m && har(GNAVN, "G" + m[1]) ? "G" + m[1] : "?";
  }
  function delFelt(id) { var k = document.getElementById(id); return k ? k.querySelector(".delfelter") : null; }
  function delRaekke(df, d) {
    var r = document.createElement("div"); r.className = "delraekke";
    var n = document.createElement("input"); n.type = "text"; n.className = "d-navn"; n.placeholder = "godsets navn";
    n.value = d.navn || ""; n.setAttribute("aria-label", "Navn");
    var s = document.createElement("select"); s.className = "d-slags"; s.setAttribute("aria-label", "Slags");
    [["gård", "gård"], ["grevskab", "grevskab"], ["baroni", "baroni"], ["stamhus", "stamhus"], ["", "slags ikke angivet"]]
      .forEach(function (o) { var e = document.createElement("option"); e.value = o[0]; e.textContent = o[1];
                              if ((d.slags || "") === o[0]) e.selected = true; s.appendChild(e); });
    var m = document.createElement("input"); m.type = "text"; m.className = "d-maal"; m.setAttribute("list", "grupperliste");
    m.placeholder = "ny side — eller søg en gruppe"; m.setAttribute("aria-label", "Mål");
    m.value = d.maal && d.maal !== "ny" ? d.maal + " — " + (GNAVN[d.maal] || "") : "";
    var x = document.createElement("button"); x.type = "button"; x.className = "d-fjern"; x.textContent = "fjern";
    var info = document.createElement("span"); info.className = "d-info muted";
    [n, s, m, x, info].forEach(function (e) { r.appendChild(e); });
    df.querySelector(".delliste").appendChild(r);
  }
  function bygDel(df, dele) {
    if (df.getAttribute("data-bygget") && !dele) return;
    df.querySelector(".delliste").textContent = "";
    var d = dele || JSON.parse(df.getAttribute("data-forslag") || "[]");
    while (d.length < 2) d.push({ navn: "", slags: "gård", maal: "ny" });
    d.forEach(function (x) { delRaekke(df, x); });
    df.setAttribute("data-bygget", "1");
  }
  function delListe(id) {
    var df = delFelt(id);
    if (!df || !df.getAttribute("data-bygget")) return [];
    return Array.prototype.map.call(df.querySelectorAll(".delraekke"), function (r) {
      return { navn: r.querySelector(".d-navn").value.trim(), slags: r.querySelector(".d-slags").value || null,
               maal: delMaal(r.querySelector(".d-maal").value) };
    });
  }
  function delFejl(id) {
    var d = delListe(id), f = [];
    if (d.length < 2) f.push("mindst to dele");
    d.forEach(function (x, i) {
      if (!x.navn) f.push("del " + (i + 1) + ": navn mangler");
      else if (/[(),\[]|\s(ved|i|på)\s[A-ZÆØÅÄÖÜ]|^til\s/.test(x.navn)) f.push("del " + (i + 1) + ": kun godsets eget navn");
      if (x.maal === "?") f.push("del " + (i + 1) + ": ukendt gruppe");
      if (x.maal === id) f.push("del " + (i + 1) + ": kan ikke pege på gruppen selv");
      if (x.maal !== "ny" && x.maal !== "?" && erIkke(x.maal)) f.push(ikkeTekst(x.maal, "del " + (i + 1)));
      if (x.maal !== "ny" && har(AFG, x.maal)) f.push(afgjortTekst(x.maal, "del " + (i + 1)));
    });
    var kk = document.getElementById(id), ue = kk && kk.getAttribute("data-uden-ejer");
    if (ue && d.length && d[0].maal === "ny" && d[0].navn && d[0].navn !== ue)
      f.push("del 1: bogens navn »" + ue + "« har ingen ejerforhold at gemmes ved — del 1 skal beholde navnet");
    var mm = d.filter(function (x) { return x.maal !== "ny"; }).map(function (x) { return x.maal; });
    if (mm.some(function (x, i) { return mm.indexOf(x) !== i; })) f.push("to dele peger på samme gruppe");
    return f;
  }
  function delGyldig(id) { return delFejl(id).length === 0; }
  function erIkke(gid) { return valgt(gid) === "ikke"; }
  function gr(g) { return /^G\d+$/.test(g) ? "gruppe " + g.slice(1) : g; }
  // Samme ordlyd som tekst_afgjort_maal() i forslag.py.
  function afgjortTekst(maal, hvad) {
    var a = AFG[maal];
    return a[0] + " er besvaret »ja«, så " + gr(maal) + " lægges ind i " + gr(a[1]) + " — du kan ikke samtidig sende " +
      hvad + " til " + gr(maal) + ". Svar »nej« i " + a[0] + ", eller peg på et andet mål (fx " + gr(a[1]) + ").";
  }
  function ikkeTekst(maal, hvad) {
    return gr(maal) + " er markeret »ikke et gods«, så " + hvad + " kan ikke sendes dertil. Fjern »ikke et gods« i " +
      gr(maal) + ", eller peg på et andet mål.";
  }
  // Fejltekster med links: »S20«, »gruppe 116« osv. bliver til hop.
  function visFejl(el, liste) {
    el.textContent = "";
    liste.forEach(function (t, i) {
      if (i) el.appendChild(document.createElement("br"));
      String(t).split(/(\b[SHN]\d+\b|\bgruppe \d+\b)/).forEach(function (d) {
        var m = /^([SHN]\d+)$/.exec(d) || /^gruppe (\d+)$/.exec(d);
        if (m && d) {
          var a = document.createElement("a");
          a.href = "#" + (/^gruppe/.test(d) ? "G" + m[1] : m[1]); a.textContent = d; el.appendChild(a);
        } else if (d) el.appendChild(document.createTextNode(d));
      });
    });
  }
  function sammeMaal(id) { var k = document.getElementById(id), i = k && k.querySelector(".s-maal"); return delMaal(i ? i.value : ""); }
  function sammeFejl(id) {
    var m = sammeMaal(id);
    if (m === "ny" ) return ["vælg en gruppe"];
    if (m === "?") return ["ukendt gruppe"];
    if (m === id) return ["en gruppe kan ikke lægges ind i sig selv"];
    if (har(AFG, m)) return [afgjortTekst(m, "rækkerne fra " + gr(id))];
    if (erIkke(m)) return [ikkeTekst(m, "rækkerne fra " + gr(id))];
    return kopiFejl(id, ".sammefelt");
  }
  function besvaret(k) {
    var id = k.id, v = valgt(id);
    if (har(AFG, id)) return true;
    if (v === "del") return delGyldig(id);
    if (v === "samme") return sammeFejl(id).length === 0;
    if (v === "fordel") return fordelFejl(id).length === 0;
    if (egetFejl(id)) return false;
    if (!v) return false;
    if (id.charAt(0) === "H" && v === "ja") return hMangler(id).length === 0;
    if (v === "delvis") return delvisValgt(id).length >= 2;
    return true;
  }
  function svar() {
    var ud = {};
    beslut.forEach(function (k) {
      var id = k.id, v = valgt(id);
      if (!v || !besvaret(k)) return;
      if (id.charAt(0) === "H") {
        var o = { svar: v };
        if (v === "ja") { o.periode = felt(id + "-periode").trim(); o.citat = felt(id + "-citat").trim();
                          o.kilde = Number(felt(id + "-kilde")); }
        ud[id] = o;
      } else if (har(AFG, id)) {
        return;  // afgjort af et S-»ja«: gruppens eget (gamle) valg sendes ikke med
      } else if (v === "del") {
        ud[id] = { svar: "del", dele: delListe(id) };
      } else if (v === "samme") {
        ud[id] = { svar: "samme", maal: sammeMaal(id) };
        if (kopiValg(id, ".sammefelt")) ud[id].kopier = kopiValg(id, ".sammefelt");
      } else if (v === "fordel") {
        ud[id] = fordelSvar(id);
      } else if (egetNavn(id) && v !== "ikke") {
        ud[id] = { svar: v, navn: egetNavn(id) };
      } else if (v === "delvis") {
        ud[id] = { svar: "delvis", grupper: delvisValgt(id) };
      } else if (k.getAttribute("data-skal") === "1" || v !== k.getAttribute("data-forvalg")) {
        ud[id] = v;
      }
    });
    return { version: 1, kilde_hash: META.kilde_hash, plan_forslag_sha256: META.plan_sha, svar: ud };
  }
  function gem() {
    var tilstand = gemt_tilstand();
    beslut.forEach(function (k) {
      var v = valgt(k.id), o = { h: k.getAttribute("data-valghash"), v: v };
      // Et urørt forslag gemmes ikke: så giver et nyt ark ingen falsk besked om ændrede valg.
      if (v && k.getAttribute("data-skal") !== "1" && v === k.getAttribute("data-forvalg")) v = o.v = null;
      if (k.id.charAt(0) === "H" && v) { o.f = {}; ["periode", "citat", "kilde"].forEach(function (f) {
        o.f[f] = felt(k.id + "-" + f); }); }
      if (v === "delvis") o.g = delvisValgt(k.id);
      if (v === "del") o.d = delListe(k.id);
      if (v === "samme") o.m = sammeMaal(k.id);
      if (v === "fordel") { o.fd = fordelSvar(k.id).raekker; o.kv = kopiValg(k.id, ".fordelfelt"); }
      if (v === "samme") o.kv = kopiValg(k.id, ".sammefelt");
      if (egetNavn(k.id)) { o.n = egetNavn(k.id); if (!v) { v = o.v = valgt(k.id); } }
      if (v) tilstand[k.id] = o; else delete tilstand[k.id];
    });
    try { window.localStorage.setItem(NOEGLE, JSON.stringify(tilstand)); q("#gemt").textContent = "Gemt i browseren"; }
    catch (e) { q("#gemt").textContent = "Kan ikke gemme i browseren — brug »Gem svar«"; }
  }
  function gemt_tilstand() {
    try { return JSON.parse(window.localStorage.getItem(NOEGLE) || "{}") || {}; } catch (e) { return {}; }
  }
  function hent() {
    var t = gemt_tilstand(), aendret = [];
    Object.keys(t).forEach(function (id) {
      var o = t[id], k = document.getElementById(id);
      if (!o || typeof o !== "object") return;
      if (!k || !k.hasAttribute("data-id") || k.getAttribute("data-valghash") !== o.h) {
        if (o.v) aendret.push(id);
        return;
      }
      if (o.v) { var r = k.querySelector('input[type=radio][value="' + String(o.v).replace(/"/g, "") + '"]');
                 if (r) r.checked = true; }
      if (o.f) Object.keys(o.f).forEach(function (f) { var el = k.querySelector('[name="' + id + "-" + f + '"]');
                                                        if (el) el.value = o.f[f]; });
      if (o.d) { var df0 = k.querySelector(".delfelter"); if (df0) bygDel(df0, o.d); }
      if (o.m) { var sm0 = k.querySelector(".s-maal"); if (sm0) sm0.value = o.m + " — " + (GNAVN[o.m] || ""); }
      if (o.n) { var en0 = k.querySelector(".e-navn"); if (en0 && !en0.disabled) en0.value = o.n; }
      if (o.kv) {
        var felt = o.v === "samme" ? ".sammefelt" : ".fordelfelt", ks = k.querySelectorAll(felt + " .k-valg");
        o.kv.forEach(function (x, i) { if (ks[i]) ks[i].value = x.maal; });
      }
      if (o.fd) fordelRaekker(id).forEach(function (r) {
        var x = o.fd[r.getAttribute("data-r")]; if (!x) return;
        var t = x.maal === "her" || x.maal === "ny" || x.maal === "ikke" ? x.maal : "anden";
        r.querySelector(".f-type").value = t;
        if (t === "anden") r.querySelector(".f-maal").value = x.maal + " — " + (GNAVN[x.maal] || "");
        if (t === "ny") { r.querySelector(".f-navn").value = x.navn || ""; r.querySelector(".f-slags").value = x.slags || ""; }
      });
      if (o.g) o.g.forEach(function (gid) { var c = k.querySelector('input[name="' + id + '-gruppe"][value="' +
                                                                     String(gid).replace(/"/g, "") + '"]');
                                             if (c) c.checked = true; });
    });
    if (aendret.length) {
      var b = q("#aendret");
      b.textContent = "Valgmulighederne er ændret siden sidst for " + aendret.join(", ") +
        " — dit tidligere svar er ikke brugt; svar venligst igen.";
      b.classList.add("vis");
    }
  }
  function sideValg() {
    var v = {};
    beslut.forEach(function (k) {
      var s = valgt(k.id);
      if (!s) return;
      if (s === "del" && !delGyldig(k.id)) return;  // ufærdig opdeling tæller ikke med endnu
      if (s === "samme" && sammeFejl(k.id).length) return;
      if (s === "fordel" && fordelFejl(k.id).length) return;
      if (s === "fordel") { v[k.id] = fordelSvar(k.id); return; }
      v[k.id] = { svar: s };
      if (s === "delvis") v[k.id].grupper = delvisValgt(k.id);
      if (s === "del") v[k.id].dele = delListe(k.id);
      if (s === "samme") { v[k.id].maal = sammeMaal(k.id); if (kopiValg(k.id, ".sammefelt")) v[k.id].kopier = kopiValg(k.id, ".sammefelt"); }
      if (egetNavn(k.id) && !egetFejl(k.id) && ["samme", "ikke", "del"].indexOf(s) < 0) v[k.id].navn = egetNavn(k.id);
    });
    return v;
  }
  function synkSpejle() {
    Array.prototype.forEach.call(document.querySelectorAll("fieldset.spejl"), function (fs) {
      var v = valgt(fs.getAttribute("data-spejl"));
      Array.prototype.forEach.call(fs.querySelectorAll("input[type=radio]"), function (r) { r.checked = r.value === v; });
    });
  }
  function visAfgjorte(v) {
    AFG = afgjorte(KD, v);
    beslut.forEach(function (k) {
      if (k.id.charAt(0) !== "G") return;
      var a = har(AFG, k.id) ? AFG[k.id] : null, note = k.querySelector(".afgjort-note");
      k.classList.toggle("afgjort", !!a);
      Array.prototype.forEach.call(k.querySelectorAll("fieldset.valg:not(.spejl)"), function (fs) { fs.disabled = !!a; });
      if (!note) return;
      note.textContent = "";
      if (a) {
        var hk = document.getElementById(a[1]), hn = hk ? hk.getAttribute("data-navn") : a[1];
        note.appendChild(document.createTextNode("Afgjort af " + a[0] + ": rækkerne lægges ind i gruppe " +
          a[1].slice(1) + " »" + hn + "«. Dit valg her bruges ikke, så længe svaret er ja."));
      }
    });
  }
  function visFaste(sv) {
    Array.prototype.forEach.call(document.querySelectorAll("[data-fast]"), function (el) { el.textContent = ""; });
    var adv = fasteAdvarsler(KD, sv);
    adv.forEach(function (a) {
      if (a.hoerer !== undefined) {
        var h = KD.faste_hu[a.hoerer], tt = a.fejl === "mangler_ny"
          ? "Fast »hører under«: den nye gård »" + h.gaard_ny + "« skal høre under række " + h.majorat + ", men dine svar opretter den ikke. Opret den (fx svar ja i N-spørgsmålet om »" + h.gaard_ny + "«, eller vælg »ny gård« for kopien til den)."
          : a.fejl === "flere_ny" ? "Fast »hører under«: flere nye gårde hedder »" + h.gaard_ny + "« — svar ja i N-spørgsmålet om den."
          : a.fejl === "ikke_gaard" ? "Fast »hører under«: række " + h.gaard + " ender på en side, der ikke er en gård — vælg »gård« for den."
          : "Fast »hører under«: række " + h.majorat + " ender på en side, der ikke er et majorat.";
        var grp = [];
        Object.keys(KD.poster).forEach(function (pid) {
          var x = KD.poster[pid];
          if (x.type === "gruppe" && (x.medlemmer.indexOf(h.majorat) >= 0 || (h.gaard !== null && x.medlemmer.indexOf(h.gaard) >= 0) ||
              (h.gaard_ny && (x.kopidele || []).some(function (kd) { return kd.navn === h.gaard_ny; })))) grp.push(pid);
        });
        grp.forEach(function (g) {
          var el = document.querySelector('#' + g + ' [data-fast]');
          if (el && el.textContent.indexOf(tt) < 0) { if (el.textContent) el.appendChild(document.createElement("br")); el.appendChild(document.createTextNode(tt)); }
        });
        return;
      }
      var r = (KD.faste || []).filter(function (x) { return x.relation === a.relation; })[0];
      var t = a.fejl === "samme_side"
        ? "Fast rettelse: ejerforhold " + a.relation + " skal flyttes fra række " + r.fra + " til række " + r.til +
          ", men dine svar lægger de to rækker på samme side. Lad række " + r.til + " være sin egen side (fx »Fordel« → »sin egen nye side«)."
        : "Fast rettelse: række " + r.til + " er markeret »ikke et gods«, så ejerforhold " + a.relation + " kan ikke flyttes dertil.";
      [r.fra, r.til].forEach(function (e) {
        var g = null;
        Object.keys(KD.poster).forEach(function (pid) { var x = KD.poster[pid]; if (x.type === "gruppe" && x.medlemmer.indexOf(e) >= 0) g = pid; });
        var el = g && document.querySelector('#' + g + ' [data-fast]');
        if (el && el.textContent.indexOf(t) < 0) { if (el.textContent) el.appendChild(document.createElement("br")); el.appendChild(document.createTextNode(t)); }
      });
    });
    return adv.length;
  }
  function visKonflikter() {
    var sv = sideValg();
    visAfgjorte(sv);
    var nFast = visFaste(sv);
    var ks = konflikter(KD, sv), boks = q("#konflikter");
    antalKonflikter = ks.length + nFast;
    Array.prototype.forEach.call(document.querySelectorAll(".kort.konflikt"), function (k) { k.classList.remove("konflikt"); });
    boks.textContent = "";
    boks.classList.toggle("vis", ks.length > 0);
    if (!ks.length) return;
    var d = document.createElement("details"), sm = document.createElement("summary");
    sm.textContent = ks.length + " navnekonflikt" + (ks.length > 1 ? "er" : "") +
      " — to sider med samme navn kan læseren ikke skelne (fletningen afviser dem)";
    d.appendChild(sm);
    var ul = document.createElement("ul");
    function lnk(id, tekst) { var a = document.createElement("a"); a.href = "#" + id; a.textContent = tekst; return a; }
    function navn(id) { return id.charAt(0) === "G" ? "gruppe " + id.slice(1) : id; }
    ks.forEach(function (k) {
      var li = document.createElement("li");
      k.hvem.forEach(function (h, i) {
        if (i) li.appendChild(document.createTextNode(i === k.hvem.length - 1 ? " og " : ", "));
        li.appendChild(lnk(h, navn(h)));
        var kort = document.getElementById(h); if (kort) kort.classList.add("konflikt");
      });
      if (k.nye && k.nye.length && k.eksisterende && k.eksisterende.length) {
        li.textContent = "";
        k.nye.forEach(function (n, j) {
          var m = k.eksisterende.filter(function (x) { return x !== n; })[0] || k.eksisterende[0];
          if (j) li.appendChild(document.createTextNode(" "));
          li.appendChild(document.createTextNode("Den nye gård »" + k.navn.split(" (")[0] + "« fra kopien i "));
          li.appendChild(lnk(n, navn(n)));
          li.appendChild(document.createTextNode(" hedder det samme som "));
          li.appendChild(lnk(m, navn(m)));
          li.appendChild(document.createTextNode(". Er det samme gård, så vælg »" + navn(m) + "« som mål for kopien; ellers vælg »ingen kopi«."));
          [n, m].forEach(function (h) { var kk = document.getElementById(h); if (kk) kk.classList.add("konflikt"); });
        });
      } else if (k.navne && k.navne.length > 1 && k.hvem.length > 1) {
        li.textContent = "";
        li.appendChild(document.createTextNode(k.navne.map(function (n) { return "»" + n + "«"; }).join(" og ") + " ("));
        k.hvem.forEach(function (h, i) {
          if (i) li.appendChild(document.createTextNode(" og "));
          li.appendChild(lnk(h, navn(h)));
          var kk = document.getElementById(h); if (kk) kk.classList.add("konflikt");
        });
        li.appendChild(document.createTextNode(") — når to godser har samme navn, skal begge have et sted i parentes" +
          (k.spm.length ? "; er det samme gods, så svar ja i " + k.spm.join(", ") : "")));
      } else if (k.spm.length) {
        li.textContent = "";
        li.appendChild(document.createTextNode("Er det samme gods? Svar ja i "));
        k.spm.forEach(function (s, i) { if (i) li.appendChild(document.createTextNode(", ")); li.appendChild(lnk(s, s)); });
        li.appendChild(document.createTextNode(" — ellers vil "));
        k.hvem.forEach(function (h, i) {
          if (i) li.appendChild(document.createTextNode(i === k.hvem.length - 1 ? " og " : ", "));
          li.appendChild(lnk(h, navn(h)));
        });
        li.appendChild(document.createTextNode(" begge hedde »" + k.navn + "«; vælg i så fald et andet navn (eller " +
          "»uden kopier«) i en af grupperne"));
      } else if (k.hvem.length === 1) {
        li.appendChild(document.createTextNode(": " + k.antal + " sider vil hedde »" + (k.navne || [k.navn]).join("« / »") +
          "« — vælg »læg sammen« eller »Fordel« (med sted i parentes på begge)"));
      } else {
        li.appendChild(document.createTextNode(" vil begge hedde »" + k.navn + "« — "));
        if (k.spm.length) {
          li.appendChild(document.createTextNode("svar ja i "));
          k.spm.forEach(function (s, i) { if (i) li.appendChild(document.createTextNode(", ")); li.appendChild(lnk(s, s)); });
          li.appendChild(document.createTextNode(", eller "));
        }
        li.appendChild(document.createTextNode("vælg et andet navn (eller »uden kopier«) i en af grupperne"));
      }
      if (k.hvem.length > 1 && k.hvem.every(function (h) { return h.charAt(0) === "G"; }) &&
          !(k.nye && k.nye.length && k.eksisterende && k.eksisterende.length)) {
        var b = document.createElement("button"); b.type = "button"; b.className = "stednavne";
        b.textContent = "Brug stednavne"; b.setAttribute("data-hvem", k.hvem.join(","));
        b.setAttribute("data-navn", k.navn);
        li.appendChild(b);
      }
      ul.appendChild(li);
    });
    d.appendChild(ul);
    boks.appendChild(d);
  }
  function konfliktOk() {
    return !antalKonflikter || window.confirm("Svarene har " + antalKonflikter + " navnekonflikt" +
      (antalKonflikter > 1 ? "er" : "") + " — fletningen vil afvise dem. Gem alligevel?");
  }
  function opdater(uden_gem) {
    visAfgjorte(sideValg());  // fejltekster nedenfor skal se de aktuelle afgørelser
    var skal = beslut.filter(function (k) { return k.getAttribute("data-skal") === "1"; });
    var n = 0;
    beslut.forEach(function (k) {
      var b = besvaret(k), id = k.id;
      if (k.getAttribute("data-skal") === "1") { if (b) n++; k.classList.toggle("besvaret", b); k.classList.toggle("mangler", !b); }
      if (id.charAt(0) === "H") {
        var ja = valgt(id) === "ja", hf = k.querySelector(".hfelter"), fe = k.querySelector("[data-fejl]");
        hf.classList.toggle("vis", ja);
        var m = ja ? hMangler(id) : [];
        fe.textContent = m.length ? "Mangler: " + m.join(" og ") : "";
      }
      var df = k.querySelector(".delfelter");
      if (df) {
        var erDel = valgt(id) === "del";
        if (erDel) bygDel(df);
        df.classList.toggle("vis", erDel);
        if (erDel) {
          Array.prototype.forEach.call(df.querySelectorAll(".delraekke"), function (r, i) {
            var mm = delMaal(r.querySelector(".d-maal").value);
            r.querySelector(".d-info").textContent = (i === 0 ? "Del 1 (denne række)" : "Del " + (i + 1) + " (kopi af ejerforholdene)") +
              " → " + (mm === "ny" ? (i === 0 ? "siden får dette navn" : "ny side") :
                       mm === "?" ? "ukendt gruppe" : "gruppe " + mm.slice(1) + " »" + GNAVN[mm] + "«");
          });
          visFejl(df.querySelector("[data-delfejl]"), delFejl(id));
        }
      }
      var ff = k.querySelector(".fordelfelt");
      if (ff) {
        var erF = valgt(id) === "fordel";
        ff.classList.toggle("vis", erF);
        if (erF) {
          fordelRaekker(id).forEach(function (r) {
            var t = r.querySelector(".f-type").value;
            r.querySelector(".f-maal").classList.toggle("skjul", t !== "anden");
            r.querySelector(".f-navn").classList.toggle("skjul", t !== "ny");
            r.querySelector(".f-slags").classList.toggle("skjul", t !== "ny");
            var mm = delMaal(r.querySelector(".f-maal").value);
            var info = t === "anden" && mm.charAt(0) === "G" && mm !== "?" ? "→ gruppe " + mm.slice(1) + " »" + GNAVN[mm] + "«" : "";
            var med = r.getAttribute("data-med");
            if (med && t !== "her") info += (info ? " · " : "") + "Række " + r.getAttribute("data-r") + " nævner »med " + med +
              "« — når den sendes væk herfra, laves kopien til " + med + " ikke. Vil du have kopien, så lad rækken blive på " +
              "gruppens side, eller giv den en kopi i den gruppe, den sendes til.";
            r.querySelector(".f-info").textContent = info;
          });
          visFejl(ff.querySelector("[data-fordelfejl]"), fordelFejl(id));
        }
      }
      var ef = k.querySelector("[data-egetfejl]");
      if (ef) ef.textContent = egetFejl(id);
      if (id.charAt(0) === "H") {
        var hn = k.querySelector("[data-hside]");
        if (hn) {
          var linjer = [];
          (KD.poster[id].grupper || []).forEach(function (g, i) {
            var til = null;
            if (valgt(g) === "samme" && sammeMaal(g) !== "ny" && sammeMaal(g) !== "?") til = sammeMaal(g);
            else if (har(AFG, g)) til = AFG[g][1];
            if (til) linjer.push((i === 0 ? "Majoratet" : "Gården") + " i " + gr(g) + " lægges ind i " + gr(til) +
              " »" + (GNAVN[til] || "") + "« — »hører under« peger dertil.");
          });
          visFejl(hn, linjer);
        }
      }
      var sfe = k.querySelector("[data-sfejl]");
      if (sfe) visFejl(sfe, id.charAt(0) === "S" ? sFejl(id) : []);
      var sf = k.querySelector(".sammefelt");
      if (sf) {
        var erSamme = valgt(id) === "samme";
        sf.classList.toggle("vis", erSamme);
        if (erSamme) {
          var sm = sammeMaal(id);
          sf.querySelector(".s-info").textContent = sm !== "ny" && sm !== "?" ? "→ gruppe " + sm.slice(1) + " »" + GNAVN[sm] + "«" : "";
          visFejl(sf.querySelector("[data-sammefejl]"), sammeFejl(id));
        }
      }
      var dv = k.querySelector("[data-delvis]");
      if (dv) {
        var del = valgt(id) === "delvis";
        dv.classList.toggle("vis", del);
        dv.querySelector("[data-fejl]").textContent = del && delvisValgt(id).length < 2 ? "Vælg mindst to grupper" : "";
      }
    });
    synkSpejle();
    visKonflikter();
    // Grupper markeret »ikke et gods« kan ikke vælges som mål: vis det i søgelisten.
    Array.prototype.forEach.call(document.querySelectorAll("#grupperliste option"), function (o) {
      var gid = o.getAttribute("data-g"), ikke = erIkke(gid);
      o.value = gid + " — " + GNAVN[gid] + (ikke ? " (ikke et gods — kan ikke vælges)" : "");
      o.disabled = ikke;
    });
    n = 0;
    skal.forEach(function (k) { var b = besvaret(k); if (b) n++; k.classList.toggle("besvaret", b); k.classList.toggle("mangler", !b); });
    q("#taeller").textContent = n + " af " + skal.length + " besvaret";
    q(".bar i").style.width = (skal.length ? 100 * n / skal.length : 100) + "%";
    if (!uden_gem) gem();
  }
  function synlig(k) { return !k.classList.contains("skjult") && !k.closest(".afsnit.skjult"); }
  function filtrer() {
    var f = (document.querySelector("input[name=filter]:checked") || {}).value || "skal";
    var s = q("#soeg").value.trim().toLowerCase();
    kort.forEach(function (k) {
      var kat = k.getAttribute("data-kat"), ok;
      if (f === "skal") ok = k.getAttribute("data-skal") === "1";
      else if (f === "forslag") ok = kat === "aendring";
      else if (f === "enkle") ok = kat === "enkel";
      else ok = true;
      if (s) ok = ok && (k.getAttribute("data-soeg") || "").indexOf(s) >= 0;
      k.classList.toggle("skjult", !ok);
    });
    Array.prototype.forEach.call(document.querySelectorAll(".afsnit"), function (a) {
      a.classList.toggle("skjult", !a.querySelector("section.kort:not(.skjult)"));
    });
  }
  function saetAktiv(k) {
    if (aktiv) aktiv.classList.remove("aktiv");
    aktiv = k; if (!k) return;
    k.classList.add("aktiv"); k.scrollIntoView({ block: "start", behavior: "smooth" });
  }
  function flyt(trin, kunUbesvarede) {
    var liste = kort.filter(function (k) {
      return synlig(k) && (!kunUbesvarede || (k.getAttribute("data-skal") === "1" && !besvaret(k)));
    });
    if (!liste.length) { if (kunUbesvarede) window.alert("Alt er besvaret."); return; }
    var i = aktiv ? kort.indexOf(aktiv) : -1;
    var naeste = null;
    if (trin > 0) { naeste = liste.filter(function (k) { return kort.indexOf(k) > i; })[0] || liste[0]; }
    else { var f = liste.filter(function (k) { return kort.indexOf(k) < i; }); naeste = f[f.length - 1] || liste[liste.length - 1]; }
    saetAktiv(naeste);
  }
  function download() {
    if (!konfliktOk()) return;
    var tekst = JSON.stringify(svar(), null, 1);
    var a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([tekst], { type: "application/json" }));
    a.download = "471-svar.json"; document.body.appendChild(a); a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  }
  function kopier() {
    if (!konfliktOk()) return;
    var tekst = JSON.stringify(svar(), null, 1), boks = q("#kopiboks");
    function reserve() {
      boks.style.display = "block"; boks.value = tekst; boks.select();
      var ok = false; try { ok = document.execCommand("copy"); } catch (e) { ok = false; }
      q("#gemt").textContent = ok ? "Kopieret" : "Markér teksten i feltet og kopiér den selv";
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(tekst).then(function () { q("#gemt").textContent = "Kopieret"; }, reserve);
    } else reserve();
  }
  function alleSNej() {
    var mangler = beslut.filter(function (k) { return k.id.charAt(0) === "S" && !valgt(k.id); });
    if (!mangler.length) { window.alert("Ingen ubesvarede S-spørgsmål."); return; }
    if (!window.confirm("Sæt alle " + mangler.length + " ubesvarede S-spørgsmål til »nej«?")) return;
    mangler.forEach(function (k) { var r = k.querySelector('input[value="nej"]'); if (r) r.checked = true; });
    opdater();
  }
  document.addEventListener("change", function (e) {
    var t = e.target;
    if (t && t.type === "radio" && t.name.indexOf("~") > 0) {
      var hoved = document.querySelector('input[type=radio][name="' + t.name.split("~")[0] + '"][value="' + t.value + '"]');
      if (hoved) hoved.checked = true;
    }
    opdater();
  });
  document.addEventListener("input", function (e) {
    if (e.target.closest(".hfelter") || e.target.closest(".delfelter") || e.target.closest(".sammefelt") || e.target.closest(".kopivalg") ||
        e.target.closest(".fordelfelt") || e.target.closest(".egetnavn")) opdater(); });
  document.addEventListener("click", function (e) {
    var t = e.target;
    if (!t.classList || !t.classList.contains("stednavne")) return;
    var navn = t.getAttribute("data-navn").replace(/ \([^()]*\)$/, ""), forst = null;
    t.getAttribute("data-hvem").split(",").forEach(function (gid) {
      var k = document.getElementById(gid), i = k && k.querySelector(".e-navn");
      if (!i || i.disabled) return;
      if (valgt(gid) === "fordel") fordelRaekker(gid).forEach(function (rr) {
        var fn = rr.querySelector(".f-navn");
        if (rr.querySelector(".f-type").value !== "ny" || navnGrund(fn.value)[0] !== navnGrund(navn)[0]) return;
        if (/\([^()]+\)\s*$/.test(fn.value)) return;
        var rg = REG[rr.getAttribute("data-r")] || "";
        fn.value = rg ? navn + " (" + rg + ")" : navn + " (";
        if (!rg && !forst) forst = fn;
      });
      if (/\([^()]+\)\s*$/.test(i.value) && !/\(\s*\)\s*$/.test(i.value)) return;  // har allerede et sted
      var r = sideRegion(gid);
      i.value = r ? navn + " (" + r + ")" : navn + " (";
      if (!r && !forst) forst = i;
      var d = i.closest("details"); if (d) d.open = true;
    });
    opdater();
    if (forst) { forst.scrollIntoView({ block: "center" }); forst.focus(); }
  });
  document.addEventListener("click", function (e) {
    var t = e.target;
    if (!t.classList || !t.classList.contains("i-vaelg")) return;
    var r = t.closest("section.kort").querySelector('input[type=radio][value="ikke"]');
    if (r) { r.checked = true; opdater(); }
  });
  document.addEventListener("click", function (e) {
    var t = e.target;
    if (!t.classList || !t.classList.contains("s-vaelg")) return;
    var k = t.closest("section.kort"), r = k.querySelector('input[type=radio][value="samme"]'), i = k.querySelector(".s-maal");
    var m = t.getAttribute("data-maal");
    if (r) r.checked = true;
    if (i) i.value = m + " — " + (GNAVN[m] || "");
    opdater();
  });
  document.addEventListener("click", function (e) {
    var t = e.target, df = t.closest && t.closest(".delfelter");
    if (!df) return;
    if (t.classList.contains("deltilfoej")) { delRaekke(df, { navn: "", slags: "gård", maal: "ny" }); opdater(); }
    else if (t.classList.contains("d-fjern")) { t.closest(".delraekke").remove(); opdater(); }
  });
  // (afkrydsningsfelterne for »kun nogle« udløser »change« og dermed opdater)
  document.addEventListener("click", function (e) { var k = e.target.closest("section.kort"); if (k && k !== aktiv) {
    if (aktiv) aktiv.classList.remove("aktiv"); aktiv = k; k.classList.add("aktiv"); } });
  document.addEventListener("keydown", function (e) {
    var t = e.target;
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (t && (t.tagName === "TEXTAREA" || t.tagName === "SELECT" || (t.tagName === "INPUT" && t.type !== "radio"))) return;
    if (e.key === "j") { flyt(1, false); e.preventDefault(); }
    else if (e.key === "k") { flyt(-1, false); e.preventDefault(); }
    else if (e.key === "n") { flyt(1, true); e.preventDefault(); }
    else if (/^[1-9]$/.test(e.key) && aktiv) {
      var r = aktiv.querySelectorAll("fieldset.valg:not(.spejl):not([disabled]) input[type=radio]")[Number(e.key) - 1];
      if (r) { r.checked = true; opdater(); e.preventDefault(); }
    }
  });
  Array.prototype.forEach.call(document.querySelectorAll("input[name=filter]"), function (r) {
    r.addEventListener("change", filtrer); });
  q("#soeg").addEventListener("input", filtrer);
  q("#naeste").addEventListener("click", function () { flyt(1, true); });
  q("#gem").addEventListener("click", download);
  q("#kopier").addEventListener("click", kopier);
  q("#snej").addEventListener("click", alleSNej);
  hent(); filtrer(); opdater(true);
})();
"""


def plan_tekst(plan: dict) -> str:
    return json.dumps(plan, ensure_ascii=False, indent=1) + "\n"


def plan_sha(plan: dict) -> str:
    return hashlib.sha256(plan_tekst(plan).encode("utf-8")).hexdigest()


def taelling(f, plan: dict) -> dict:
    return {
        "grupper": len(f.grupper),
        "grupper_flere_raekker": sum(1 for g in f.grupper if len(g.medlemmer) > 1),
        "grupper_uden_forvalg": sum(1 for g in f.grupper if not g.forvalg),
        "spoergsmaal_S": len(f.sammenhaenge),
        "spoergsmaal_H": len(f.hoerer),
        "spoergsmaal_N": len(f.nye),
        "krenkerup": sum(1 for h in f.hoerer if h.krenkerup),
        **{f"plan_{k}": len(plan[k]) for k in OPS},
        "aabne": len(plan["aabne"]),
    }


def render_html(f, meta: dict) -> str:
    plan = f.plan(meta.get("kilde_db", ""), meta.get("kilde_hash", {}))
    sha = meta.get("plan_sha") or plan_sha(plan)
    t = taelling(f, plan)
    tvivl = [g for g in f.grupper if g.forvalg is None]
    spejle = {}
    for q in list(f.sammenhaenge) + list(f.nye):
        for n in q.grupper:
            spejle.setdefault(n, []).append(q)
    # »Skal afgøres«: hvert S/N-spørgsmål står lige før de grupper, det handler om.
    raekke = sorted([(min(q.grupper), 0, i, q) for i, q in enumerate(list(f.sammenhaenge) + list(f.nye))] +
                    [(g.nr, 1, 0, g) for g in tvivl], key=lambda t: t[:3])
    aendr = [g for g in f.grupper if g.forvalg and g.kategori == "aendring"]
    enkel = [g for g in f.grupper if g.forvalg and g.kategori == "enkel"]
    kh = meta.get("kilde_hash", {})
    meta_json = json.dumps({"kilde_hash": kh, "plan_sha": sha}).replace("</", "<\\/")
    dele = [
        "<!doctype html><html lang=da><head><meta charset=utf-8>"
        "<meta name=viewport content='width=device-width,initial-scale=1'><title>Godser forslagsark</title>"
        f"<style>{CSS}</style></head><body>",
        f"<script type=application/json id=meta>{meta_json}</script>",
        "<script type=application/json id=konflikt>" +
        json.dumps(konfliktdata(plan), ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/") + "</script>",
        "<header class=top><div class=indre><strong>Godser #471</strong>"
        "<div class=bar><i></i></div><span id=taeller></span>"
        "<button id=naeste class=primaer title='Tast n'>Næste ubesvarede</button>"
        "<button id=gem>Gem svar</button><button id=kopier>Kopiér svar</button>"
        "<span id=gemt class=muted></span></div><div id=konflikter class=konfliktboks></div>"
        "<div class='indre filtre'><span class=muted>Vis:</span>"
        "<label><input type=radio name=filter value=skal checked> Skal afgøres</label>"
        "<label><input type=radio name=filter value=forslag> Forslag</label>"
        "<label><input type=radio name=filter value=enkle> Enkle</label>"
        "<label><input type=radio name=filter value=alle> Alle</label>"
        "<input type=search id=soeg placeholder='Søg navn eller nummer' aria-label=Søg></div></header><main>",
        "<h1>Godserne: dine valg</h1>",
        "<div class=kort><b>Sådan gør du</b><ul>"
        "<li>Er en række slet ikke et gods: vælg »Samme gods som en anden gruppe«, når den er et sted eller en "
        "oplysning om et andet gods; vælg »Ikke et gods (skjules)«, når der ikke er nævnt noget gods.</li>"
        "<li><b>Svar først på, om grupperne er samme gods — så falder mange valg bort.</b> Spørgsmålet står både "
        "for sig selv (S/N) og inde i de grupper, det handler om; de to steder følges ad.</li>"
        "<li>Vælg et svar ved hvert kort. Står der <span class=vaelg>Du skal vælge</span>, er intet valgt på "
        "forhånd. Står der <span class=forslag>Forslag</span>, er forslaget valgt, men du kan ændre det.</li>"
        "<li>Dine valg gemmes i browseren, mens du arbejder. Når du er færdig: tryk <b>Gem svar</b> (henter "
        "filen <code>471-svar.json</code>) eller <b>Kopiér svar</b>, og giv filen eller teksten videre.</li>"
        "<li>Taster: <kbd>n</kbd> næste ubesvarede, <kbd>j</kbd>/<kbd>k</kbd> næste/forrige kort, "
        "<kbd>1</kbd>-<kbd>9</kbd> vælger svar i det markerede kort.</li>"
        "<li>»Læg sammen« flytter ejerforhold og billeder over på den række, der bliver stående; bogens "
        "oprindelige formulering gemmes som citat, så intet går tabt. »Kopieres til« betyder, at bogen nævner flere "
        "gårde i ét navn, så samme ejerforhold også kommer til at stå på dem.</li>"
        "<li><b>Slags</b> er, hvad godset var: en gård, eller et majorat (grevskab, baroni, stamhus — en "
        "ejerform, der samlede flere gårde). »Ikke angivet« betyder, at vi ikke ved det (fx et len eller et "
        "herred).</li>"
        "<li>»Siden viser« er det navn, læseren ser på godsets side. Bogens fulde tekst går aldrig tabt: den "
        "gemmes ved hvert ejerforhold.</li>"
        "<li>Arket viser kun godsnavne, perioder og udgaver — aldrig hvem der ejede.</li></ul>"
        f"<p class=muted>{t['grupper']} grupper · {len(tvivl)} skal afgøres · {t['spoergsmaal_H']} om »hører "
        f"under« (H) · {t['spoergsmaal_S']} om navne der ligner hinanden (S) · kilde {_e(meta.get('kilde_db'))} · "
        f"estate-md5 {_e(kh.get('estate'))} · relation-md5 {_e(kh.get('relation'))} · plan-sha256 {_e(sha[:12])}…</p>"
        "<div id=aendret class=tvivl></div>"
        "<button id=snej>Alle ubesvarede S-spørgsmål: nej</button>"
        "<textarea id=kopiboks readonly aria-label='Svar til kopiering'></textarea></div>",
        "<script type=application/json id=steder>" + json.dumps(
            {**{str(r["til_raekke"]): region(r["sted"]) for r in f.faste if r.get("sted")},
             **{str(e["id"]): region(e.get("sted")) for e in f.raekker.values() if e.get("sted")}},
            ensure_ascii=False).replace("</", "<\\/") + "</script>",
        "<datalist id=grupperliste>" + "".join(f"<option data-g=\"G{g.nr}\" value=\"G{g.nr} — {_e(g.navn)}\"></option>"
                                               for g in f.grupper) + "</datalist>",
        f"<div class=afsnit><h2>Skal afgøres: grupper ({len(tvivl)}) og spørgsmål om samme gods "
        f"(S {len(f.sammenhaenge)}, N {len(f.nye)})</h2>"
        "<p class=muted>Et S-spørgsmål står lige før de grupper, det handler om. »Ja« lægger rækkerne ind i den "
        "første gruppes række, og så er de andre gruppers eget valg afgjort.</p>",
        *((_gruppe_html(f, x, spejle.get(x.nr, ())) if isinstance(x, Gruppe) else _spoergsmaal_html(f, x, f.kilder))
          for *_r, x in raekke), "</div>",
        f"<div class=afsnit><h2>Hører under (H, {len(f.hoerer)})</h2>"
        "<p class=muted>»Hører under« registreres kun, hvor bogen selv siger det.</p>",
        *(_spoergsmaal_html(f, h, f.kilder) for h in f.hoerer), "</div>",
        f"<div class=afsnit><h2>Forslag ({len(aendr)})</h2>",
        *(_gruppe_html(f, g, spejle.get(g.nr, ())) for g in aendr), "</div>",
        f"<div class=afsnit><h2>Enkle rækker ({len(enkel)})</h2>"
        "<p class=muted>Navnet beholdes; kun arten sættes.</p>",
        *(_gruppe_html(f, g, spejle.get(g.nr, ())) for g in enkel), "</div>",
        f"</main><script>{JS_KONFLIKT}{JS}</script></body></html>",
    ]
    return "\n".join(dele)


# ---------------------------------------------------------------- svar → plan (fail-closed)

class FletFejl(PlanFejl):
    def __init__(self, fejl: list):
        self.fejl = fejl
        super().__init__("svarene kan ikke flettes:\n- " + "\n- ".join(fejl))


def konfliktdata(plan: dict) -> dict:
    """Det, der skal til for at beregne sidernes navne ud fra svarene — indlejres i arket (JS_KONFLIKT)."""
    alt = {}
    for pid, alts in plan["alternativer"].items():
        alt[pid] = {k: {"saet": [[o["estate"], o["navn"], o["slags"]] for o in a.get("saet", [])],
                        "opret": [[o["noegle"], o["navn"], o["slags"]] for o in a.get("opret", [])],
                        "fra": [o["fra"] for o in a.get("sammenlaeg", [])],
                        "sammen": [[o["fra"], o["til"]] for o in a.get("sammenlaeg", [])]}
                    for k, a in alts.items()}
    kun_navn = sorted(pid for pid, x in plan["poster"].items() if x["type"] == "gruppe" and not any(
        a.get("kopier") or a.get("opret") or a.get("flyt") or a.get("hoerer_under")
        for a in plan["alternativer"][pid].values()))
    return {"alt": alt, "forvalg": plan["forvalg"], "poster": plan["poster"], "kun_navn": kun_navn,
            "faste": [{"relation": r["relation"], "fra": r["fra"], "til": r["til_raekke"]}
                      for r in plan.get("faste_rettelser", [])],
            "faste_hu": [{"gaard": r["gaard"], "gaard_ny": r["gaard_ny"], "majorat": r["majorat"]}
                         for r in plan.get("faste_hoerer_under", [])]}


def faste_advarsler(d: dict, valg: dict) -> list:
    """De faste rettelser mod svarene: lander målet på samme side som rækken, ejerforholdet står på, eller er målet
    markeret »ikke et gods«, giver det mening ikke. Samme opløsning som --flet. Ordret JS: fasteAdvarsler."""
    if not d.get("faste") and not d.get("faste_hu"):
        return []
    alt, poster, forvalg = d["alt"], d["poster"], d["forvalg"]
    afg = afgjorte(d, valg)

    def kode(pid):
        if pid in afg:
            return None
        v = valg.get(pid)
        return v["svar"] if v else forvalg.get(pid)
    opsl, erstattet = {}, set()
    for pid, x in poster.items():
        if x["type"] != "S" or kode(pid) not in ("ja", "delvis"):
            continue
        gl = x["grupper"] if kode(pid) == "ja" else [g for g in x["grupper"] if g in valg[pid]["grupper"]]
        for g in gl[1:]:
            for m in x["flyttes"][g]:
                opsl[m] = poster[gl[0]]["overlever"]
            erstattet.add(g)
    til_af, ikke, slags_af, nye = {}, set(), {}, {}
    ny_om = {n: x["faelles"] for pid, x in poster.items() if x["type"] == "N" and kode(pid) == "ja"
             for n in x["noegler"].values()}
    for pid, alts in alt.items():
        k = kode(pid)
        if k == "del":
            a = del_alt(poster, pid, valg[pid]["dele"])
        elif k == "samme":
            a = samme_alt(poster, pid, valg[pid]["maal"], valg[pid].get("kopier"))
        elif k == "ikke":
            a = ikke_alt(poster, pid)
        elif k == "fordel":
            a = fordel_alt(poster, pid, valg[pid])
        elif k is None or k not in alts:
            continue
        else:
            a = alts[k]
        if pid not in erstattet:
            for f_, t in a["sammen"]:
                til_af.setdefault(f_, t)
        for e, _n, sl in a["saet"]:
            if sl == IKKE_GODS and not (pid in erstattet and e in opsl):
                ikke.add(e)
            if not (pid in erstattet and e in opsl):
                slags_af[e] = sl
        for n, navn, sl in a["opret"]:
            nye.setdefault(ny_om.get(n, n), (navn, sl))
    for m, t in opsl.items():
        til_af.setdefault(m, t)

    def side(e):
        t = til_af.get(e, e)
        return opsl.get(t, t)
    ud = []
    for i, r in enumerate(d.get("faste_hu", [])):
        ms = side(r["majorat"])
        if slags_af.get(ms) not in MAJORAT:
            ud.append({"hoerer": i, "fejl": "ikke_majorat", "side": ms})
        if r["gaard"] is not None:
            gs = side(r["gaard"])
            if slags_af.get(gs) != "gård":
                ud.append({"hoerer": i, "fejl": "ikke_gaard", "side": gs})
        else:
            fund = sorted(n for n, (navn, sl) in nye.items() if navn_ens(navn) == navn_ens(r["gaard_ny"]) and sl == "gård")
            if len(fund) != 1:
                ud.append({"hoerer": i, "fejl": "mangler_ny" if not fund else "flere_ny", "side": None})
    for r in d.get("faste", []):
        fs, ts = side(r["fra"]), side(r["til"])
        if fs == ts:
            ud.append({"relation": r["relation"], "fejl": "samme_side", "side": ts})
        elif ts in ikke:
            ud.append({"relation": r["relation"], "fejl": "ikke", "side": ts})
    return ud


def del_alt(poster: dict, pid: str, dele: list) -> dict:
    """»Del op i flere godser« → operationer i kompakt form (samme form som konfliktdata.alt + sammen/kopier).
    Del 1: gruppens overlevende række får del 1's navn og slags (andre rækker lægges ind i den) — eller, hvis del 1
    peger på en eksisterende gruppe, lægges alle gruppens rækker ind i dens række. Del 2…: hvert af gruppens
    ejerforhold kopieres til den eksisterende gruppes række eller en ny gård (nøgle pr. gruppe).
    Arkets JavaScript (JS_KONFLIKT, delAlt) har en ordret kopi."""
    x = poster[pid]
    ov, flyt, navne = x["overlever"], set(x["flytbare"]), x["navne"]
    saet, opret, sammen, kopier = [], [], [], []
    p1 = dele[0]
    til = ov if p1["maal"] == "ny" else poster[p1["maal"]]["overlever"]
    for m in x["medlemmer"]:
        if m == ov and p1["maal"] == "ny":
            saet.append([ov, p1["navn"], p1["slags"]])
        elif m in flyt:
            sammen.append([m, til])
        else:
            saet.append([m, navne[str(m)], p1["slags"]])
    for d in dele[1:]:
        if d["maal"] == "ny":
            maal = f"ny:{pid}:{d['navn']}"
            opret.append([maal, d["navn"], d["slags"]])
        else:
            maal = poster[d["maal"]]["overlever"]
        for rid, citat in x["ejerforhold"]:
            kopier.append([rid, maal, citat])
    return {"saet": saet, "opret": opret, "fra": [a for a, _ in sammen], "sammen": sammen, "kopier": kopier}


def sidenavn_fejl(navn) -> str | None:
    """Et navn, en side må vise: kun godsets navn (»Gottesgabe«), eller ved navnesammenfald godsets navn med et sted i
    parentes (»Gottesgabe (Lolland)«). Ingen årstal, ingen »til«. → fejltekst eller None."""
    if not isinstance(navn, str) or not navn.strip():
        return "navnet mangler"
    navn = navn.strip()
    if re.search(r"\d", navn):
        return f"»{navn}« har årstal — kun godsets navn (evt. med sted i parentes)"
    m = re.fullmatch(r"(.+?) \(([^()]+)\)", navn)
    grund, sted = (m.group(1), m.group(2)) if m else (navn, None)
    if re.match(r"til\s", grund, re.I) or (sted and re.search(r"\btil\b", sted, re.I)):
        return f"»{navn}« må ikke indeholde »til«"
    rent = kort_navn(parse_navn(grund))
    if rent != grund:
        return f"»{navn}« er ikke kun godsets navn (forslag: »{rent}«{' + (sted)' if sted else ''})"
    return None


def eget_navn_paa(a: dict, ov: int, navn: str) -> dict | None:
    """Skift navnet på gruppens side (den overlevende række) i et kompakt alternativ. None, hvis siden ikke findes."""
    if not any(r[0] == ov for r in a["saet"]):
        return None
    return {**a, "saet": [[e, navn if e == ov else n, sl] for e, n, sl in a["saet"]]}


def fordel_alt(poster: dict, pid: str, v: dict) -> dict:
    """»Fordel rækkerne«: den overlevende række er gruppens side (eget navn eller forslagets navn); hver anden række
    lægges ind i siden (»her«), i en anden gruppes række (»G…«), bliver sin egen side (»ny«, omdøbes) eller skjules
    (»ikke«). Ordret JS: fordelAlt."""
    x = poster[pid]
    ov = x["overlever"]
    saet = [[ov, v.get("navn") or x["sidenavn"], x["sideslags"]]]
    sammen = []
    for m in x["medlemmer"]:
        if m == ov:
            continue
        r = v["raekker"][str(m)]
        if r["maal"] == "her":
            sammen.append([m, ov])
        elif r["maal"] == "ny":
            saet.append([m, r["navn"], r["slags"]])
        elif r["maal"] == "ikke":
            saet.append([m, x["navne"][str(m)], IKKE_GODS])
        else:
            sammen.append([m, poster[r["maal"]]["overlever"]])
    her = {ov} | {int(m) for m, r in v["raekker"].items() if r["maal"] == "her"}
    opret, kopier = kopi_ops(poster, pid, v.get("kopier", []), her)
    return {"saet": saet, "opret": opret, "fra": [a for a, _ in sammen], "sammen": sammen, "kopier": kopier}


def kopi_ops(poster: dict, pid: str, valg_k: list, raekker: set) -> tuple:
    """Kopierne fra gruppens »X med Y«-led efter valget pr. led (»ingen« / »ny« / »G…«). Kun rækker i `raekker`
    (dem, der bliver på gruppens side eller følger med) giver kopier. → (opret, kopier). Ordret JS: kopiOps."""
    opret, kopier = [], []
    for i, kd in enumerate(poster[pid].get("kopidele", [])):
        valgt_ = valg_k[i]["maal"] if i < len(valg_k) else "ingen"
        if valgt_ == "ingen" or kd["raekke"] not in raekker:
            continue
        if valgt_ == "ny":
            maal = f"ny:{pid}:{kd['navn']}"
            if not any(o[0] == maal for o in opret):
                opret.append([maal, kd["navn"], kd["slags"]])
        else:
            maal = poster[valgt_]["overlever"]
        for rid, citat in kd["relationer"]:
            kopier.append([rid, maal, citat])
    return opret, kopier


def tjek_kopivalg(poster: dict, pid: str, v) -> list:
    """Valget pr. kopi-led ved »Fordel«/»Samme«: påkrævet, når gruppen har »med …«-led."""
    kd = poster[pid].get("kopidele", [])
    if not kd:
        return [] if "kopier" not in v or v["kopier"] == [] else [f"{pid}: gruppen har ingen kopi-led"]
    k_ = v.get("kopier")
    if not isinstance(k_, list) or len(k_) != len(kd):
        return [f"{pid}: vælg for hvert »med …«-led, om ejerforholdet kopieres (ingen / ny gård / en gruppe)"]
    fejl = []
    for i, (x, d) in enumerate(zip(k_, kd), start=1):
        if not isinstance(x, dict) or set(x) != {"maal"} or x["maal"] not in (["ingen"] + d["muligheder"]):
            fejl.append(f"{pid} kopi {i} (»{d['del']}«): vælg mellem ingen, {', '.join(_gr(m) if m != 'ny' else 'ny gård' for m in d['muligheder'])}")
    return fejl


def tjek_fordel(poster: dict, pid: str, v) -> tuple:
    fejl = []
    x = poster[pid]
    if (not isinstance(v, dict) or not {"svar", "raekker"} <= set(v) <= {"svar", "raekker", "navn", "kopier"}
            or v["svar"] != "fordel" or not isinstance(v["raekker"], dict)):
        return None, [f"{pid}: »fordel« skal være {{svar: fordel, raekker: {{række: {{maal …}}}}[, navn]}}"]
    if len(x["medlemmer"]) < 2:
        return None, [f"{pid}: »fordel« kræver mindst to rækker"]
    if set(v["raekker"]) != {str(m) for m in x["medlemmer"]}:
        return None, [f"{pid}: »fordel« skal angive præcis gruppens rækker ({', '.join(map(str, x['medlemmer']))})"]
    if "navn" in v:
        f_ = sidenavn_fejl(v["navn"])
        if f_:
            fejl.append(f"{pid}: eget navn: {f_}")
    ud = {"svar": "fordel", "raekker": {}}
    fejl.extend(tjek_kopivalg(poster, pid, v))
    if x.get("kopidele"):
        ud["kopier"] = v.get("kopier")
    if "navn" in v:
        ud["navn"] = v["navn"].strip() if isinstance(v["navn"], str) else v["navn"]
    flyt, ov = set(x["flytbare"]), x["overlever"]
    nye = []
    for m in x["medlemmer"]:
        r = v["raekker"][str(m)]
        if not isinstance(r, dict) or "maal" not in r:
            fejl.append(f"{pid} række {m}: mangler mål")
            continue
        maal = r["maal"]
        if m == ov and maal != "her":
            fejl.append(f"{pid} række {m}: den række, der bliver stående, skal blive på gruppens side")
            continue
        if maal in ("her", "ikke") or (isinstance(maal, str) and maal.startswith("G")):
            if set(r) != {"maal"}:
                fejl.append(f"{pid} række {m}: kun »maal« ved {maal}")
                continue
            if maal not in ("her", "ikke") and poster.get(maal, {}).get("type") != "gruppe":
                fejl.append(f"{pid} række {m}: ukendt gruppe {maal!r}")
                continue
            if maal == pid:
                fejl.append(f"{pid} række {m}: vælg »denne gruppes side« i stedet for gruppen selv")
                continue
            if maal != "ikke" and m != ov and m not in flyt:
                fejl.append(f"{pid} række {m}: har slettede ejerforhold i historikken (eller andre koblinger) og kan ikke "
                            f"lægges sammen væk — vælg »ny side« eller »ikke et gods«")
                continue
            ud["raekker"][str(m)] = {"maal": maal}
        elif maal == "ny":
            if set(r) != {"maal", "navn", "slags"}:
                fejl.append(f"{pid} række {m}: »ny side« kræver navn og slags")
                continue
            f_ = sidenavn_fejl(r["navn"])
            if f_:
                fejl.append(f"{pid} række {m}: {f_}")
                continue
            if r["slags"] is not None and r["slags"] not in SLAGS:
                fejl.append(f"{pid} række {m}: ukendt slags {r['slags']!r}")
                continue
            nye.append(navn_ens(r["navn"]))
            ud["raekker"][str(m)] = {"maal": "ny", "navn": r["navn"].strip(), "slags": r["slags"]}
        else:
            fejl.append(f"{pid} række {m}: ukendt mål {maal!r}")
    if len(nye) != len(set(nye)):
        fejl.append(f"{pid}: to nye sider har samme navn")
    return (None if fejl else ud), fejl


def tjek_dele(poster: dict, pid: str, v) -> tuple:
    """Validér et »del op«-svar. → (normaliseret svar eller None, [fejl])."""
    fejl = []
    if not isinstance(v, dict) or set(v) != {"svar", "dele"} or v["svar"] != "del" or not isinstance(v["dele"], list):
        return None, [f"{pid}: »del op« skal være {{svar: del, dele: [{{navn, slags, maal}}, …]}}"]
    dele = v["dele"]
    if not 2 <= len(dele) <= 12:
        return None, [f"{pid}: »del op« kræver mindst to dele (højst 12)"]
    ud = []
    for i, d in enumerate(dele, start=1):
        if not isinstance(d, dict) or set(d) != {"navn", "slags", "maal"}:
            fejl.append(f"{pid} del {i}: skal have præcis navn, slags og maal")
            continue
        navn = d["navn"].strip() if isinstance(d["navn"], str) else None
        if not navn:
            fejl.append(f"{pid} del {i}: navnet mangler")
            continue
        f_ = sidenavn_fejl(navn)
        if f_:
            fejl.append(f"{pid} del {i}: {f_}")
        if d["slags"] is not None and d["slags"] not in SLAGS:
            fejl.append(f"{pid} del {i}: ukendt slags {d['slags']!r}")
        m = d["maal"]
        if m != "ny" and not (isinstance(m, str) and poster.get(m, {}).get("type") == "gruppe"):
            fejl.append(f"{pid} del {i}: ukendt mål {m!r} (»ny« eller en gruppe som »G167«)")
        elif m == pid:
            fejl.append(f"{pid} del {i}: en del kan ikke pege på gruppen selv")
        ud.append({"navn": navn, "slags": d["slags"], "maal": m})
    maal = [d["maal"] for d in ud if d["maal"] != "ny"]
    if len(maal) != len(set(maal)):
        fejl.append(f"{pid}: to dele peger på samme gruppe")
    nye = [navn_ens(d["navn"]) for d in ud if d["maal"] == "ny"]
    if len(nye) != len(set(nye)):
        fejl.append(f"{pid}: to nye dele har samme navn")
    if ud and ud[0]["maal"] != "ny" and poster[pid]["overlever"] not in poster[pid]["flytbare"]:
        fejl.append(f"{pid} del 1: række {poster[pid]['overlever']} har slettede ejerforhold i historikken og kan "
                    f"ikke lægges ind i en anden gruppe — vælg »ny side« for del 1")
    return (None if fejl else {"svar": "del", "dele": ud}), fejl


def ikke_alt(poster: dict, pid: str) -> dict:
    """»Ikke et gods (skjules)«: alle gruppens rækker beholder navnet og får slags ikke_gods. Ordret JS: ikkeAlt."""
    x = poster[pid]
    return {"saet": [[m, x["navne"][str(m)], IKKE_GODS] for m in x["medlemmer"]], "opret": [], "fra": [],
            "sammen": [], "kopier": []}


def samme_alt(poster: dict, pid: str, maal: str, kopier_valg: list | None = None) -> dict:
    """»Samme gods som en anden gruppe«: alle gruppens rækker lægges ind i målgruppens overlevende række (som et S-»ja«
    med denne gruppe som nr. 2). Arkets JavaScript (sammeAlt) har en ordret kopi."""
    x = poster[pid]
    til = poster[maal]["overlever"]
    sammen = [[m, til] for m in x["medlemmer"] if m in set(x["flytbare"])]
    opret, kopier = kopi_ops(poster, pid, kopier_valg or [], set(x["medlemmer"]))
    return {"saet": [], "opret": opret, "fra": [a for a, _ in sammen], "sammen": sammen, "kopier": kopier}


def tjek_samme(poster: dict, pid: str, v) -> tuple:
    if not isinstance(v, dict) or not {"svar", "maal"} <= set(v) <= {"svar", "maal", "kopier"} or v["svar"] != "samme":
        return None, [f"{pid}: »samme gods« skal være {{svar: samme, maal: \"G…\"}}"]
    m = v["maal"]
    if not (isinstance(m, str) and poster.get(m, {}).get("type") == "gruppe"):
        return None, [f"{pid}: ukendt målgruppe {m!r}"]
    if m == pid:
        return None, [f"{pid}: en gruppe kan ikke lægges ind i sig selv"]
    x = poster[pid]
    if set(x["medlemmer"]) - set(x["flytbare"]):
        return None, [f"{pid}: række(r) {', '.join(map(str, sorted(set(x['medlemmer']) - set(x['flytbare']))))} har "
                      f"slettede ejerforhold i historikken (eller andre koblinger) og kan ikke lægges ind i en anden "
                      f"gruppe"]
    fj = tjek_kopivalg(poster, pid, v)
    if fj:
        return None, fj
    return {"svar": "samme", "maal": m, **({"kopier": v["kopier"]} if x.get("kopidele") else {})}, []


def afgjorte(d: dict, valg: dict) -> dict:
    """Grupper, som et S-»ja« (eller »kun nogle« med gruppen) afgør: alle deres rækker lægges ind i en anden gruppe,
    og gruppen afgør intet andet (ingen kopier, flytninger eller nye gårde). {gruppe: [S-spørgsmål, hovedgruppe]}.
    Arkets JavaScript (JS_KONFLIKT) har en ordret kopi."""
    poster, kun = d["poster"], set(d.get("kun_navn", []))
    ud = {}
    for pid, x in poster.items():
        v = valg.get(pid)
        if x["type"] != "S" or not v or v["svar"] not in ("ja", "delvis"):
            continue
        gl = x["grupper"] if v["svar"] == "ja" else [g for g in x["grupper"] if g in v.get("grupper", [])]
        for g in gl[1:]:
            vg = valg.get(g)
            if (g in kun and len(x["flyttes"][g]) == len(poster[g]["medlemmer"])
                    and not (vg and vg["svar"] in ("del", "samme", "ikke", "fordel"))):
                ud[g] = [pid, gl[0]]
    return ud


def konflikter(d: dict, valg: dict) -> list:
    """Sider, der ville få samme navn og slags (læseren kan ikke skelne dem). Samme regel som --flet; arkets
    JavaScript (JS_KONFLIKT) er en ordret oversættelse og testes mod denne. valg: {post: {"svar": …[, "grupper"]}}."""
    alt, poster, forvalg = d["alt"], d["poster"], d["forvalg"]
    afg = afgjorte(d, valg)

    def kode(pid):
        if pid in afg:
            return None
        v = valg.get(pid)
        return v["svar"] if v else forvalg.get(pid)
    opsl, erstattet = {}, set()
    for pid, x in poster.items():
        if x["type"] != "S" or kode(pid) not in ("ja", "delvis"):
            continue
        gl = x["grupper"] if kode(pid) == "ja" else [g for g in x["grupper"] if g in valg[pid]["grupper"]]
        for g in gl[1:]:
            for m in x["flyttes"][g]:
                opsl[m] = poster[gl[0]]["overlever"]
            erstattet.add(g)
    ny_om = {n: x["faelles"] for pid, x in poster.items() if x["type"] == "N" and kode(pid) == "ja"
             for n in x["noegler"].values()}
    saet, fra, opret = {}, set(opsl), {}
    for pid, alts in alt.items():
        k = kode(pid)
        if k == "del":
            a = del_alt(poster, pid, valg[pid]["dele"])
        elif k == "samme":
            a = samme_alt(poster, pid, valg[pid]["maal"], valg[pid].get("kopier"))
        elif k == "ikke":
            a = ikke_alt(poster, pid)
        elif k == "fordel":
            a = fordel_alt(poster, pid, valg[pid])
        elif k is None or k not in alts:
            continue
        else:
            a = alts[k]
            if valg.get(pid, {}).get("navn"):
                a = eget_navn_paa(a, poster[pid]["overlever"], valg[pid]["navn"]) or a
        if pid not in erstattet:
            fra.update(a["fra"])
        for e, navn, sl in a["saet"]:
            if pid in erstattet and e in opsl:
                continue
            saet[e] = (navn, sl)
        for n, navn, sl in a["opret"]:
            opret.setdefault(ny_om.get(n, n), (navn, sl))
    g_af = {m: pid for pid, x in poster.items() if x["type"] == "gruppe" for m in x["medlemmer"]}
    sider = {}
    for e in sorted(saet):
        if e in fra or saet[e][1] == IKKE_GODS:
            continue
        navn, sl = saet[e]
        sider.setdefault((navn_grund(navn)[0], sl or ""), []).append((navn, g_af.get(e, str(e)), False))
    for n in sorted(opret):
        navn, sl = opret[n]
        sider.setdefault((navn_grund(navn)[0], sl or ""), []).append(
            (navn, n.split(":")[1] if n.count(":") == 2 else n, True))
    s_af = {}
    for q, x in poster.items():
        if x["type"] in ("S", "N"):
            for g in (x.get("grupper") or list(x.get("noegler", {}))):
                s_af.setdefault(g, []).append(q)
    ud = []
    for (nv, sl), liste in sorted(sider.items()):
        if len(liste) < 2 or not any(navne_kolliderer(liste[i][0], liste[j][0])
                                     for i in range(len(liste)) for j in range(i + 1, len(liste))):
            continue
        hvem = sorted({x[1] for x in liste})
        spm = sorted(q for q in s_af.get(hvem[0], []) if all(q in s_af.get(h, []) for h in hvem))
        ud.append({"navn": liste[0][0], "slags": sl or None, "antal": len(liste), "hvem": hvem, "spm": spm,
                   "navne": sorted({x[0] for x in liste}), "nye": sorted({x[1] for x in liste if x[2]}),
                   "eksisterende": sorted({x[1] for x in liste if not x[2]})})
    return ud


def konflikt_tekst(k: dict) -> str:
    sl = ART_ETIKET.get(k["slags"], k["slags"])
    if k.get("nye") and k.get("eksisterende"):
        # En ny gård fra et kopi-led kan ikke få sit eget navn: peg kopien på den eksisterende gruppe, eller undlad den.
        return " ".join(
            f"Den nye gård »{k['navn'].split(' (')[0]}« fra kopien i {_gr(n)} hedder det samme som "
            f"{' og '.join(_gr(m) for m in k['eksisterende'] if m != n) or _gr(k['eksisterende'][0])}. Er det samme gård, "
            f"så vælg »{_gr(next((m for m in k['eksisterende'] if m != n), k['eksisterende'][0]))}« som mål for kopien; "
            f"ellers vælg »ingen kopi«." for n in k["nye"])
    if len(k.get("navne", [])) > 1 and len(k["hvem"]) > 1:
        return (f"{' og '.join(f'»{n}«' for n in k['navne'])} ({' og '.join(k['hvem'])}) — når to godser har samme "
                f"navn, skal begge have et sted i parentes: " +
                (f"svar ja i {', '.join(k['spm'])}, hvis det er samme gods, ellers " if k["spm"] else "") +
                "giv begge et »Eget navn« med sted (»Brug stednavne« i arket)")
    if len(k["hvem"]) == 1:
        return (f"{k['hvem'][0]}: {k['antal']} sider i gruppen ville hedde "
                f"{' / '.join(f'»{n}«' for n in k.get('navne', [k['navn']]))} ({sl}) — to sider med samme navn kan "
                f"læseren ikke skelne; vælg »læg sammen« eller »Fordel« (med sted i parentes på begge) i "
                f"{k['hvem'][0]}")
    if k["spm"]:
        return (f"Er det samme gods? Svar ja i {', '.join(k['spm'])} — ellers vil {' og '.join(k['hvem'])} begge "
                f"vise »{k['navn']}« ({sl}), og to sider med samme navn kan læseren ikke skelne; vælg i så fald et "
                f"andet navn (eller »uden kopier«) i en af grupperne")
    return (f"{' og '.join(k['hvem'])} ville begge vise »{k['navn']}« ({sl}) — to sider med samme navn kan læseren "
            f"ikke skelne: vælg et andet navn (eller »uden kopier«) i en af grupperne")


def _gr(g) -> str:
    """»G116« → »gruppe 116«; et tal → »gruppe N« (til beskeder i klart sprog)."""
    g = str(g)
    if g.isdigit():
        return f"gruppe {g}"
    return f"gruppe {g[1:]}" if g.startswith("G") and g[1:].isdigit() else g


def tekst_afgjort_maal(spm: str, maal: str, hoved: str, hvad: str) -> str:
    """Et mål, som et S-»ja« lægger ind i en anden gruppe. Samme ordlyd som arkets afgjortTekst()."""
    return (f"{spm} er besvaret »ja«, så {_gr(maal)} lægges ind i {_gr(hoved)} — du kan ikke samtidig sende {hvad} til "
            f"{_gr(maal)}. Svar »nej« i {spm}, eller peg på et andet mål (fx {_gr(hoved)}).")


def _gruppe_af_estate(poster: dict) -> dict:
    return {m: pid for pid, x in poster.items() if x["type"] == "gruppe" for m in x["medlemmer"]}


def flet(forslag_plan: dict, forslag_sha: str, svar: dict, svar_bytes: bytes | None = None,
         faste: dict | None = None, faste_bytes: bytes | None = None) -> tuple:
    """Projektejerens svar + plan.forslag.json → (plan, opsummering). Kaster FletFejl ved enhver uklarhed.

    S-»ja« (eller »delvis« med de afkrydsede grupper) erstatter de berørte gruppers egne sammenlægninger og navne;
    alle mål, der pegede på deres rækker, peger om. N-»ja« lader grupperne dele én ny gård. To overlevende sider med
    samme navn og slags afvises (læseren kan ikke skelne dem)."""
    fejl = []
    if not isinstance(svar, dict) or set(svar) != {"version", "kilde_hash", "plan_forslag_sha256", "svar"}:
        raise FletFejl(["svarfilen skal have præcis nøglerne version, kilde_hash, plan_forslag_sha256 og svar"])
    if svar["version"] != 1:
        fejl.append(f"ukendt version {svar['version']!r}")
    if svar["kilde_hash"] != forslag_plan.get("kilde_hash"):
        fejl.append("svarene er givet på andre data (kilde_hash passer ikke med plan.forslag.json)")
    if svar["plan_forslag_sha256"] != forslag_sha:
        fejl.append("svarene er givet på et andet forslag (plan_forslag_sha256 passer ikke)")
    alt, poster = forslag_plan["alternativer"], forslag_plan["poster"]
    kilde_ids = set(forslag_plan.get("kilder", {}).values())
    s_ = svar["svar"] if isinstance(svar["svar"], dict) else None
    if s_ is None:
        raise FletFejl(fejl + ["»svar« skal være et objekt"])
    valg = {}
    for pid, v in s_.items():
        if pid not in alt:
            fejl.append(f"{pid}: ukendt gruppe/spørgsmål")
            continue
        if pid[0] == "H":
            if not isinstance(v, dict) or not set(v) <= {"svar", "periode", "citat", "kilde"} or "svar" not in v:
                fejl.append(f"{pid}: svaret skal være {{svar, periode, citat, kilde}}")
                continue
            if not isinstance(v["svar"], str) or v["svar"] not in alt[pid]:
                fejl.append(f"{pid}: ukendt svar {v['svar']!r} (mulige: {', '.join(alt[pid])})")
                continue
            if v["svar"] == "ja":
                if not isinstance(v.get("citat"), str) or not v["citat"].strip():
                    fejl.append(f"{pid}: »ja« kræver bogens ord (citat) som tekst")
                if v.get("periode") is not None and not isinstance(v.get("periode"), str):
                    fejl.append(f"{pid}: perioden skal være tekst")
                k_ = v.get("kilde")
                if not isinstance(k_, int) or isinstance(k_, bool) or k_ not in kilde_ids:
                    fejl.append(f"{pid}: »ja« kræver udgaven som et af kilde-id'erne "
                                f"{', '.join(f'{i_} ({n_})' for n_, i_ in forslag_plan.get('kilder', {}).items())}")
            valg[pid] = v
        elif pid[0] == "S" and isinstance(v, dict):
            gl = poster[pid]["grupper"]
            if ("delvis" not in alt[pid] or set(v) != {"svar", "grupper"} or v["svar"] != "delvis"
                    or not isinstance(v["grupper"], list) or len(set(map(str, v["grupper"]))) < 2
                    or not set(map(str, v["grupper"])) <= set(gl) or len(set(v["grupper"])) != len(v["grupper"])):
                fejl.append(f"{pid}: »kun nogle« skal være {{svar: delvis, grupper: [mindst to af {', '.join(gl)}]}}")
                continue
            valg[pid] = {"svar": "delvis", "grupper": [g for g in gl if g in v["grupper"]]}
        elif pid[0] == "G" and isinstance(v, dict) and v.get("svar") == "samme":
            norm, fj = tjek_samme(poster, pid, v)
            fejl.extend(fj)
            if norm:
                valg[pid] = norm
        elif pid[0] == "G" and isinstance(v, dict) and v.get("svar") == "del":
            norm, fj = tjek_dele(poster, pid, v)
            fejl.extend(fj)
            if norm:
                valg[pid] = norm
        elif pid[0] == "G" and v == "ikke":
            valg[pid] = {"svar": "ikke"}
        elif pid[0] == "G" and isinstance(v, dict) and v.get("svar") == "fordel":
            norm, fj = tjek_fordel(poster, pid, v)
            fejl.extend(fj)
            if norm:
                valg[pid] = norm
        elif pid[0] == "G" and isinstance(v, dict) and isinstance(v.get("svar"), str) and v["svar"] in alt[pid] \
                and set(v) == {"svar", "navn"}:
            # Et almindeligt valg med eget navn på gruppens side.
            f_ = sidenavn_fejl(v["navn"])
            if f_:
                fejl.append(f"{pid}: eget navn: {f_}")
            else:
                valg[pid] = {"svar": v["svar"], "navn": v["navn"].strip()}
        else:
            if not isinstance(v, str) or v not in alt[pid] or v == "delvis":
                fejl.append(f"{pid}: ukendt valg {v!r} (mulige: {', '.join(k for k in alt[pid] if k != 'delvis')})")
                continue
            valg[pid] = {"svar": v}
    if fejl:
        raise FletFejl(fejl)
    # Et S-»ja« afgør de grupper, hvis rækker alle lægges ind i en anden gruppe: deres egne svar mangler gerne og
    # ignoreres, hvis de står der (et gammelt svar fra før S-svaret).
    afg = afgjorte(konfliktdata(forslag_plan), valg)
    ignoreret = sorted(g for g in afg if g in valg)
    for pid in forslag_plan["aabne"]:
        if pid not in valg and pid not in afg:
            fejl.append(f"{pid}: mangler svar")
    if fejl:
        raise FletFejl(fejl)

    def kode(pid):
        if pid in afg:
            return None
        return valg[pid]["svar"] if pid in valg else forslag_plan["forvalg"].get(pid)

    # S: de grupper, der er samme gods (alle ved »ja«, de afkrydsede ved »delvis«), lægges ind i den første af dem.
    opsl, erstattet, s_valgt, s_ops = {}, set(), {}, []
    for pid, x in poster.items():
        if x["type"] != "S" or kode(pid) not in ("ja", "delvis"):
            continue
        gl = x["grupper"] if kode(pid) == "ja" else valg[pid]["grupper"]
        s_valgt[pid] = gl
        til = poster[gl[0]]["overlever"]
        for g in gl:
            if kode(g) == "fordel" and g != gl[0]:
                fejl.append(f"{pid} er besvaret »ja«, så {_gr(g)} lægges ind i {_gr(gl[0])} — men {_gr(g)} har fået "
                            f"rækkerne fordelt (»Fordel«). Svar »nej« i {pid}, eller vælg et andet valg end »Fordel« i "
                            f"{_gr(g)}.")
            if kode(g) == "ikke":
                fejl.append(f"{pid} er besvaret »ja« (samme gods), men {_gr(g)} er markeret »ikke et gods«. Svar »nej« "
                            f"i {pid}, eller fjern »ikke et gods« i {_gr(g)}.")
            if kode(g) not in (None, "del", "samme", "ikke", "fordel") and alt[g][kode(g)].get("adskilt") and len(poster[g]["medlemmer"]) > 1:
                fejl.append(f"{pid} er besvaret »ja« (samme gods), men {_gr(g)} er valgt »behold rækkerne adskilt« "
                            f"({kode(g)}). Svar »nej« i {pid}, eller vælg »læg sammen« i {_gr(g)}.")
        for g in gl[1:]:
            if kode(g) == "samme" and valg[g]["maal"] != gl[0]:
                fejl.append(f"{pid} er besvaret »ja«, så {_gr(g)} lægges ind i {_gr(gl[0])} — men {_gr(g)} er valgt "
                            f"»Samme gods som {_gr(valg[g]['maal'])}«. Svar »nej« i {pid}, eller ret »Samme gods« i "
                            f"{_gr(g)}.")
            for m in x["flyttes"][g]:
                opsl[m] = til
                s_ops.append({"fra": m, "til": til, "gruppe": pid})
            erstattet.add(g)
    if fejl:
        raise FletFejl(fejl)
    # N: delte nye gårde
    ny_om = {}
    for pid, x in poster.items():
        if x["type"] == "N" and kode(pid) == "ja":
            for noegle in x["noegler"].values():
                ny_om[noegle] = x["faelles"]

    ops = _tomme_ops()
    aendret = []
    for pid, v in valg.items():
        if v["svar"] == "fordel":
            pr_maal = {}
            for m, r in v["raekker"].items():
                if r["maal"] in afg:
                    pr_maal.setdefault(r["maal"], []).append(m)
            for maal, ms in pr_maal.items():
                hvad = f"række {ms[0]}" if len(ms) == 1 else f"rækkerne {', '.join(ms[:-1])} og {ms[-1]}"
                fejl.append(f"{_gr(pid)} »Fordel«: " + tekst_afgjort_maal(afg[maal][0], maal, afg[maal][1], hvad))
        if v["svar"] in ("fordel", "samme"):
            for i, x_ in enumerate(v.get("kopier") or [], start=1):
                if x_["maal"] in afg:
                    fejl.append(f"{_gr(pid)} kopi {i}: " + tekst_afgjort_maal(
                        afg[x_["maal"]][0], x_["maal"], afg[x_["maal"]][1], "kopien"))
                if x_["maal"] == pid:
                    fejl.append(f"{_gr(pid)} kopi {i}: kan ikke kopieres til gruppen selv")
        if v["svar"] == "samme" and v["maal"] in afg:
            fejl.append(f"{_gr(pid)} »Samme gods«: " + tekst_afgjort_maal(
                afg[v["maal"]][0], v["maal"], afg[v["maal"]][1], f"rækkerne fra {_gr(pid)}"))
        if v["svar"] == "del":
            for i, d in enumerate(v["dele"], start=1):
                if d["maal"] in afg:
                    fejl.append(f"{_gr(pid)} »Del«: " +
                                tekst_afgjort_maal(afg[d["maal"]][0], d["maal"], afg[d["maal"]][1], f"del {i}"))
    if fejl:
        raise FletFejl(fejl)
    for pid in forslag_plan["alternativer"]:
        k = kode(pid)
        if k is None:
            continue
        if k == "del":
            nr = int(pid[1:])
            da = del_alt(poster, pid, valg[pid]["dele"])
            a = {"saet": [{"estate": e, "navn": n, "slags": sl, "gruppe": nr} for e, n, sl in da["saet"]],
                 "sammenlaeg": [{"fra": f_, "til": t, "gruppe": nr} for f_, t in da["sammen"]],
                 "opret": [{"noegle": k_, "navn": n, "slags": sl, "gruppe": nr} for k_, n, sl in da["opret"]],
                 "kopier": [{"relation": r, "til": t, "citat": c, "gruppe": nr} for r, t, c in da["kopier"]]}
            aendret.append(f"{pid}: delt op i {len(valg[pid]['dele'])} godser")
        elif k == "fordel":
            fa = fordel_alt(poster, pid, valg[pid])
            nr_ = int(pid[1:])
            a = {"saet": [{"estate": e, "navn": n, "slags": sl, "gruppe": nr_} for e, n, sl in fa["saet"]],
                 "sammenlaeg": [{"fra": f_, "til": t, "gruppe": nr_} for f_, t in fa["sammen"]],
                 "opret": [{"noegle": k_, "navn": n, "slags": sl, "gruppe": nr_} for k_, n, sl in fa["opret"]],
                 "kopier": [{"relation": r, "til": t, "citat": c, "gruppe": nr_} for r, t, c in fa["kopier"]]}
            aendret.append(f"{pid}: rækkerne fordelt")
        elif k == "ikke":
            a = {"saet": [{"estate": e, "navn": n, "slags": sl, "gruppe": int(pid[1:])}
                          for e, n, sl in ikke_alt(poster, pid)["saet"]]}
            aendret.append(f"{pid}: ikke et gods (skjules)")
        elif k == "samme":
            sa = samme_alt(poster, pid, valg[pid]["maal"], valg[pid].get("kopier"))
            nr_ = int(pid[1:])
            a = {"sammenlaeg": [{"fra": f_, "til": t, "gruppe": nr_} for f_, t in sa["sammen"]],
                 "opret": [{"noegle": k_, "navn": n, "slags": sl, "gruppe": nr_} for k_, n, sl in sa["opret"]],
                 "kopier": [{"relation": r, "til": t, "citat": c, "gruppe": nr_} for r, t, c in sa["kopier"]]}
            aendret.append(f"{pid}: samme gods som {valg[pid]['maal']}")
        else:
            a = alt[pid][k]
            if valg.get(pid, {}).get("navn"):
                ov = poster[pid]["overlever"]
                if not any(o["estate"] == ov for o in a.get("saet", [])):
                    fejl.append(f"{pid}: eget navn kan ikke bruges med valg {k}, hvor gruppens række lægges ind i en "
                                f"anden")
                a = {**a, "saet": [dict(o, navn=valg[pid]["navn"]) if o["estate"] == ov else o
                                   for o in a.get("saet", [])]}
                aendret.append(f"{pid}: eget navn »{valg[pid]['navn']}«")
        if pid in valg and pid in forslag_plan["forvalg"] and k not in ("del", "samme", "ikke", "fordel", forslag_plan["forvalg"][pid]):
            aendret.append(f"{pid}: {k} (forslag {forslag_plan['forvalg'][pid]})")
        stk = {o: [dict(x) for x in a.get(o, [])] for o in OPS}
        if pid in erstattet:
            stk["sammenlaeg"] = []
            stk["saet"] = [x for x in stk["saet"] if x["estate"] not in opsl]
        if pid[0] == "H" and k == "ja" and pid in valg:
            for hu in stk["hoerer_under"]:
                hu["periode"] = (valg[pid].get("periode") or "").strip() or None
                hu["citat"] = valg[pid]["citat"].strip()
                hu["source"] = valg[pid]["kilde"]
        _laeg_til(ops, stk)
    _laeg_til(ops, {"sammenlaeg": s_ops})

    def om(x):
        return ny_om.get(x, opsl.get(x, x)) if isinstance(x, (int, str)) else x
    for o in ops["opret"]:
        if o["noegle"] in ny_om:
            o["noegle"] = ny_om[o["noegle"]]
    ops["opret"] = [o for i_, o in enumerate(ops["opret"])
                    if all(o["noegle"] != x["noegle"] for x in ops["opret"][:i_])]
    for o in ops["sammenlaeg"]:
        o["til"] = om(o["til"])
    ops["sammenlaeg"] = [o for o in ops["sammenlaeg"] if o["fra"] != o["til"]]
    for o in ops["kopier"] + ops["flyt"]:
        o["til"] = om(o["til"])
    for o in ops["hoerer_under"]:
        o["gaard"], o["majorat"] = om(o["gaard"]), om(o["majorat"])

    # Samme række må kun lægges sammen ét sted og kun have ét navn.
    set_fra = {}
    for o in ops["sammenlaeg"]:
        if o["fra"] in set_fra and set_fra[o["fra"]] != o["til"]:
            fejl.append(f"række {o['fra']} lægges sammen to steder ({set_fra[o['fra']]} og {o['til']})")
        set_fra[o["fra"]] = o["til"]
    ops["sammenlaeg"] = [o for i_, o in enumerate(ops["sammenlaeg"])
                         if all(o["fra"] != x["fra"] for x in ops["sammenlaeg"][:i_])]
    set_saet = {}
    for o in ops["saet"]:
        if o["estate"] in set_saet and (set_saet[o["estate"]]["navn"], set_saet[o["estate"]]["slags"]) != (
                o["navn"], o["slags"]):
            fejl.append(f"række {o['estate']} får to forskellige navne/slags "
                        f"(gruppe {set_saet[o['estate']]['gruppe']} og {o['gruppe']})")
        set_saet[o["estate"]] = o
    ops["saet"] = [o for o in ops["saet"] if set_saet[o["estate"]] is o and o["estate"] not in set_fra]
    # Mål følger den side, rækken ender på — også når rækken lægges ind af »Samme«, »Fordel« eller »Del« (ikke kun S):
    # fx »hører under« et majorat, der selv lægges ind i et andet majorat.
    for o in ops["kopier"] + ops["flyt"]:
        o["til"] = set_fra.get(o["til"], o["til"])
    for o in ops["hoerer_under"]:
        o["gaard"], o["majorat"] = set_fra.get(o["gaard"], o["gaard"]), set_fra.get(o["majorat"], o["majorat"])
    # Faste rettelser (faste-rettelser.json, godkendt af projektejeren): ejerforholdet flyttes til den side, mål-
    # rækken ender på efter svarene. Filen skal svare præcis til de rettelser, forslaget blev lavet med.
    plan_faste = forslag_plan.get("faste_rettelser", [])
    if plan_faste or faste is not None:
        if faste is None:
            fejl.append("faste-rettelser.json mangler, men forslaget er lavet med faste rettelser")
        else:
            fj = tjek_faste_fil(faste)
            fejl.extend(fj)
            if not fj and sorted((r["relation"], r["til_raekke"]) for r in faste["flyt"]) != \
                    sorted((r["relation"], r["til_raekke"]) for r in plan_faste):
                fejl.append("faste-rettelser.json passer ikke med de faste rettelser, forslaget blev lavet med — "
                            "generér forslaget igen")
        if not fejl:
            for r in plan_faste:
                fs, ts = set_fra.get(r["fra"], r["fra"]), set_fra.get(r["til_raekke"], r["til_raekke"])
                if fs == ts:
                    fejl.append(f"fast rettelse: ejerforhold {r['relation']} skal flyttes fra række {r['fra']} til række "
                                f"{r['til_raekke']}, men svarene lægger de to rækker på samme side (række {ts}). Lad "
                                f"række {r['til_raekke']} være sin egen side (fx »Fordel« → »sin egen nye side«).")
                    continue
                ops["flyt"].append({"relation": r["relation"], "til": ts, "gruppe": "fast"})
    plan_hu = forslag_plan.get("faste_hoerer_under", [])
    if plan_hu or (faste is not None and faste.get("hoerer_under")):
        if faste is None:
            if "faste-rettelser.json mangler, men forslaget er lavet med faste rettelser" not in fejl:
                fejl.append("faste-rettelser.json mangler, men forslaget er lavet med faste rettelser")
        elif not tjek_faste_fil(faste):
            nøgle = lambda r: (r.get("gaard"), r.get("gaard_ny"), r["majorat"], r["periode"], r["kilde"], r["citat"])
            if sorted(map(nøgle, faste.get("hoerer_under", [])), key=str) != sorted(map(nøgle, plan_hu), key=str):
                fejl.append("faste-rettelser.json (hoerer_under) passer ikke med forslaget — generér forslaget igen")
        if not fejl:
            slags_e = {o["estate"]: o["slags"] for o in ops["saet"]}
            slags_e.update({o["noegle"]: o["slags"] for o in ops["opret"]})
            for r in plan_hu:
                m_side = set_fra.get(r["majorat"], r["majorat"])
                if r["gaard"] is not None:
                    g_side = set_fra.get(r["gaard"], r["gaard"])
                    gtekst = f"række {r['gaard']}"
                else:
                    fund = [o["noegle"] for o in ops["opret"]
                            if navn_ens(o["navn"]) == navn_ens(r["gaard_ny"]) and o["slags"] == "gård"]
                    gtekst = f"den nye gård »{r['gaard_ny']}«"
                    if len(fund) != 1:
                        fejl.append(
                            f"fast »hører under«: {gtekst} skal høre under række {r['majorat']}, men svarene "
                            + ("opretter ikke den gård — opret den (fx svar ja i N-spørgsmålet om »"
                               + r["gaard_ny"] + "«, eller vælg »ny gård« for kopien til den)" if not fund else
                               "opretter flere gårde med det navn — svar ja i N-spørgsmålet om »" + r["gaard_ny"] + "«"))
                        continue
                    g_side = fund[0]
                if slags_e.get(g_side) != "gård":
                    fejl.append(f"fast »hører under«: {gtekst} ender på en side, der ikke er en gård "
                                f"({ART_ETIKET.get(slags_e.get(g_side), slags_e.get(g_side))}) — vælg »gård« for den")
                    continue
                if slags_e.get(m_side) not in MAJORAT:
                    fejl.append(f"fast »hører under«: række {r['majorat']} ender på en side, der ikke er et majorat — "
                                f"vælg grevskab/baroni/stamhus for den")
                    continue
                ops["hoerer_under"].append({"gaard": g_side, "majorat": m_side, "periode": r["periode"],
                                            "source": r["source"], "citat": r["citat"], "gruppe": "fast"})
    g_af_e = _gruppe_af_estate(poster)
    ikke_e = {o["estate"] for o in ops["saet"] if o["slags"] == IKKE_GODS}

    def hvis(e):
        return f"{_gr(g_af_e.get(e, e))} (række {e})"
    for o in ops["sammenlaeg"]:
        if o["til"] in ikke_e or o["fra"] in ikke_e:
            e = o["til"] if o["til"] in ikke_e else o["fra"]
            fejl.append(f"{hvis(e)} er markeret »ikke et gods«, men {_gr(o['gruppe'])} lægger række {o['fra']} ind i "
                        f"række {o['til']}. Fjern »ikke et gods«, eller vælg et andet mål.")
    for o in ops["kopier"] + ops["flyt"]:
        if o["til"] in ikke_e:
            fejl.append(f"{hvis(o['til'])} er markeret »ikke et gods«, men {_gr(o['gruppe'])} vil lægge "
                        f"{'en kopi af ' if 'citat' in o else ''}relation {o['relation']} på den. Fjern »ikke et gods«, "
                        f"eller vælg et andet mål (fx »uden kopier«).")
    for o in ops["hoerer_under"]:
        for e in (o["gaard"], o["majorat"]):
            if e in ikke_e:
                fejl.append(f"{hvis(e)} er markeret »ikke et gods«, men {_gr(o['gruppe'])} vil lade den indgå i "
                            f"»hører under«. Fjern »ikke et gods«, eller svar »nej« i {_gr(o['gruppe'])}.")
    navne_alle = {int(m): n for x in poster.values() if x["type"] == "gruppe" for m, n in x["navne"].items()}
    uden_alle = {m for x in poster.values() if x["type"] == "gruppe" for m in x.get("uden_ejer", [])}
    for o in ops["saet"]:
        if o["estate"] in uden_alle and o["navn"] != navne_alle[o["estate"]]:
            fejl.append(f"række {o['estate']} (gruppe {o['gruppe']}) har ingen ejerforhold, så bogens navn "
                        f"»{navne_alle[o['estate']]}« ville kun findes i ændringsloggen — behold navnet")
    for pid, v in valg.items():
        if v["svar"] == "fordel":
            for m, r in v["raekker"].items():
                if r["maal"].startswith("G"):
                    til = poster[r["maal"]]["overlever"]
                    if til in set_fra:
                        fejl.append(f"{pid} række {m} skal lægges ind i {r['maal']}, men dens række {til} lægges selv "
                                    f"ind i {set_fra[til]} — peg på den gruppe i stedet")
        if v["svar"] == "samme" and pid not in erstattet:
            til = poster[v["maal"]]["overlever"]
            if til in set_fra:
                fejl.append(f"{pid} skal lægges ind i {v['maal']}, men dens række {til} lægges selv ind i "
                            f"{set_fra[til]} — peg på den gruppe i stedet")
    # Kopier: samme kopi to gange er én; »hører under« med samme nøgle og forskelligt citat ville tabe et citat.
    ops["kopier"] = [o for i_, o in enumerate(ops["kopier"])
                     if all((o["relation"], o["til"]) != (x["relation"], x["til"]) for x in ops["kopier"][:i_])]
    hu_set = {}
    for o in ops["hoerer_under"]:
        n_ = (o["gaard"], o["majorat"], o["periode"], o["source"])
        if n_ in hu_set and hu_set[n_]["citat"] != o["citat"]:
            fejl.append(f"{hu_set[n_]['gruppe']} og {o['gruppe']} giver begge »hører under« {o['gaard']} → "
                        f"{o['majorat']} ({o['periode'] or 'uden periode'}, samme udgave) med forskellige citater; "
                        f"kun ét kan gemmes — ret perioden eller citatet i en af dem")
        hu_set.setdefault(n_, o)
    ops["hoerer_under"] = [o for o in ops["hoerer_under"]
                           if hu_set[(o["gaard"], o["majorat"], o["periode"], o["source"])] is o]

    # Navnekollision: to overlevende sider med samme navn og slags kan læseren ikke skelne (delt regel med arket).
    fejl.extend(konflikt_tekst(k) for k in konflikter(konfliktdata(forslag_plan), valg))
    if fejl:
        raise FletFejl(fejl)
    svar_sha = hashlib.sha256(svar_bytes if svar_bytes is not None else
                              json.dumps(svar, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()
    plan = {"version": 1, "kilde_db": forslag_plan["kilde_db"], "kilde_hash": forslag_plan["kilde_hash"],
            **ops, "grundlag": {"plan_forslag_sha256": forslag_sha, "svar_sha256": svar_sha,
                                **({"faste_rettelser_sha256": hashlib.sha256(
                                    faste_bytes if faste_bytes is not None else json.dumps(
                                        faste, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()}
                                   if faste is not None else {})}}
    try:
        valider_plan(plan, set(forslag_plan.get("snapshots", [])))
    except PlanFejl as e:
        raise FletFejl([f"planen holder ikke: {e}"])
    forslag_tal = {k: len(forslag_plan[k]) for k in OPS}
    ops_ord = {"opret": "nye gårde", "saet": "navn/slags sat", "sammenlaeg": "sammenlægninger", "kopier": "kopier",
               "hoerer_under": "»hører under«", "flyt": "flytninger"}
    opsum = ["Planen efter dine svar (forslaget i parentes):"]
    opsum += [f"  {ops_ord[k]}: {len(plan[k])} ({forslag_tal[k]})" for k in OPS]
    opsum.append(f"  besvaret: {len(valg)} poster ({sum(1 for x in valg if x in forslag_plan['aabne'])} åbne), "
                 f"{len(aendret)} forslag ændret; S samme gods: {len(s_valgt)}; "
                 f"H-ja: {sum(1 for p_ in valg if p_[0] == 'H' and valg[p_]['svar'] == 'ja')}; "
                 f"N-ja: {sum(1 for p_ in valg if p_[0] == 'N' and valg[p_]['svar'] == 'ja')}")
    if afg:
        opsum.append(f"  afgjort af S: {len(afg)} grupper" + (f" (deres egne svar ignoreret: {', '.join(ignoreret)})"
                                                              if ignoreret else ""))
    if aendret:
        opsum.append("  ændret: " + ", ".join(aendret))
    return plan, opsum


# ---------------------------------------------------------------- kørsel

def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--db", help="prod-kopi (læses kun)")
    ap.add_argument("--ark", help="HTML-arkets sti, uden for repo'et")
    ap.add_argument("--plan", default=str(Path(__file__).resolve().parent / "plan.forslag.json"),
                    help="plan.forslag.json (skrives ved generering, læses ved --flet)")
    ap.add_argument("--flet", help="svarfil fra arket (471-svar.json): flet til en endelig plan")
    ap.add_argument("--plan-ud", help="den endelige plan (plan.json) ved --flet")
    ap.add_argument("--faste", default=str(FASTE_FIL), help="faste rettelser (faste-rettelser.json)")
    a = ap.parse_args(argv)
    if a.flet:
        if not a.plan_ud:
            ap.error("--flet kræver --plan-ud")
        if Path(a.plan_ud).resolve() == Path(a.plan).resolve():
            print("FEJL — intet skrevet. --plan-ud må ikke være forslagsfilen selv", file=sys.stderr)
            return 1
        raa = Path(a.plan).read_bytes()
        try:
            forslag_plan = json.loads(raa.decode("utf-8"))
            svar_raa = Path(a.flet).read_bytes()
            svar = json.loads(svar_raa.decode("utf-8"))
        except (OSError, ValueError) as e:
            print(f"FEJL: kan ikke læse filerne: {e}", file=sys.stderr)
            return 2
        try:
            faste_raa = Path(a.faste).read_bytes() if Path(a.faste).exists() else None
            faste = json.loads(faste_raa.decode("utf-8")) if faste_raa is not None else None
            plan, opsum = flet(forslag_plan, hashlib.sha256(raa).hexdigest(), svar, svar_raa, faste, faste_raa)
        except FletFejl as e:
            print(f"FEJL — intet skrevet. {e}", file=sys.stderr)
            return 1
        ud = Path(a.plan_ud)
        tmp = ud.with_name(ud.name + ".tmp")
        tmp.write_text(plan_tekst(plan), encoding="utf-8")
        tmp.replace(ud)
        print("\n".join(opsum))
        print(f"Skrev {ud} (sha256 {hashlib.sha256(ud.read_bytes()).hexdigest()})")
        return 0
    if not a.db or not a.ark:
        ap.error("--db og --ark er påkrævet (eller --flet)")
    ark = tjek_ark_sti(Path(a.ark))
    data, kilde_hash = hent_data(a.db)
    faste, faste_hu = [], []
    if Path(a.faste).exists():
        try:
            fil = json.loads(Path(a.faste).read_text(encoding="utf-8"))
            faste = faste_til_plan(fil, data)
            faste_hu = faste_hu_til_plan(fil, data)
        except (ValueError, PlanFejl) as e:
            raise SystemExit(f"faste rettelser kan ikke bruges: {e}")
    f = byg_forslag(data, faste, faste_hu)
    plan = f.plan(a.db, kilde_hash)
    valider_plan(plan, f.snapshots)
    tekst = plan_tekst(plan)
    Path(a.plan).write_text(tekst, encoding="utf-8")
    ark.parent.mkdir(parents=True, exist_ok=True)
    ark.write_text(render_html(f, {"kilde_db": a.db, "kilde_hash": kilde_hash,
                                   "plan_sha": hashlib.sha256(tekst.encode("utf-8")).hexdigest()}),
                   encoding="utf-8")
    print(json.dumps({"kilde_db": a.db, "kilde_hash": kilde_hash, **taelling(f, plan)}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
