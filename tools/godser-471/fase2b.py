#!/usr/bin/env python3
"""Forslagsark, plan og runbook for godsernes ejerforhold, fase 2b (#471): 2018-20's tabte perioder og udledte perioder.

Design: `docs/superpowers/specs/2026-12-01-godser-471-fase2b-design.md` (afsnit A, B og C).

* **A — overskriftens perioder.** Person → gods-forhold med en besiddelsesrolle (ejer, medejer, panthaver), hvis valgte
  påstand har præcis én citation fra DAA 2018-20. Overskriften er personens EGEN, publicerede 2018-20-narrativ til første
  » – «. Godsnavnene i overskriften (»til X (P), Y og Z (P)«, »X med Y (P)«) parses, og hvert forhold får bogens periode
  ordret som forslag efter reglerne i designets §A (positionsreglen kan give forvalg; rækkereglen kan kun fjerne det).
* **B — udledte perioder for levende ejere.** Kun relations-id, godsets id/navn og den valgte påstands id læses om den
  levende ejer — aldrig personens navn, tekst eller citation. Forgængeren (afdød, samme port som A) er den seneste afdøde
  ejer på godset; ender dennes periode på »†«, og er dødsåret kendt, foreslås »<år>– (udledt af forgængerens død)«, aldrig
  forvalgt.

Skriver (UDEN FOR repo'et) et interaktivt HTML-ark og `plan_fase2b.forslag.json` (ingen narrativ-prosa: overskriften er
kun narrative_id, udgave, side og sha256; ingen navne på levende). `kilde_hash.fase2b` (SQL_KILDE_HASH_FASE2B) binder
hver kandidatrækkes (relation, rolle, periode_raw, valgt påstand).

`--flet <svar.json> --plan-ud plan_fase2b.json` gør projektejerens svar til den endelige plan (fail-closed), og
`--runbook plan_fase2b.json --ud <fil>.sql` oversætter den deterministisk til et SQL-runbook (designets §C) og en prøve
(`<fil>-proeve.sql`), der ender med en fejl, så alt rulles tilbage.

Brug:
    python3 -I tools/godser-471/fase2b.py --db <prod-kopi> --ark <sti uden for repo>/471-fase2b-ark.html \\
        --plan tools/godser-471/plan_fase2b.forslag.json
    python3 -I tools/godser-471/fase2b.py --flet <svar.json> --plan-ud tools/godser-471/plan_fase2b.json
    python3 -I tools/godser-471/fase2b.py --runbook tools/godser-471/plan_fase2b.json \\
        --ud docs/runbooks/2026-12-01-godser-fase2b.sql
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import re
import sys
from dataclasses import dataclass
from pathlib import Path

HER = Path(__file__).resolve().parent


def _indlaes(navn: str):
    """Søstermodul ved sti (`python3 -I` lægger ikke scriptets mappe på sys.path)."""
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / f"{navn}.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


_f2 = _indlaes("fase2")
_forslag = _f2._forslag
_regler = _f2._regler

_psql = _forslag._psql
_e = _forslag._e
plan_tekst = _forslag.plan_tekst
plan_sha = _forslag.plan_sha
tjek_ark_sti = _f2.tjek_ark_sti
tjek_db_navn = _f2.tjek_db_navn
periode_fejl = _f2.periode_fejl
SQL_DB_NAVN = _f2.SQL_DB_NAVN
FletFejl = _f2.FletFejl

STANDARD_PLAN = HER / "plan_fase2b.forslag.json"
BESIDDELSE = ("ejer", "medejer", "panthaver")
UAENDRET = "uændret"
NULL_MARKOER = "<NULL>"
KILDE_2018 = "2018-20"
UDLEDT = "{aar}– (udledt af forgængerens død)"
UDLEDT_CITAT = "Udledt af redaktionen: forgængerens død (†{aar})"


# ---------------------------------------------------------------- SQL (kun læsning)

SQL_HASH_ESTATE = _forslag.SQL_HASH_ESTATE
SQL_HASH_RELATION = _forslag.SQL_HASH_RELATION

_ROLLE_LISTE = "(" + ",".join(f"'{r}'" for r in BESIDDELSE) + ")"
_GODS = f"r.subjekt_type = 'person' AND r.objekt_type = 'estate' AND r.rolle IN {_ROLLE_LISTE}"

_SQL_ALLE = f"""alle AS (
  SELECT r.id, r.subjekt_id, r.objekt_id
    FROM relation r JOIN estate e ON e.id = r.objekt_id
   WHERE {_GODS} AND e.slags IS DISTINCT FROM 'ikke_gods'
)"""

# Porten (samme som fase 2): afdøde, ikke-private, ikke-staged, ikke i en skjult samme_som-gruppe. Fail-closed på NULL.
_SQL_SYNLIGE = """synlige AS (
  SELECT a.id AS rid, a.subjekt_id AS pid, a.objekt_id AS eid
    FROM alle a JOIN person p ON p.id = a.subjekt_id
   WHERE p.levende IS FALSE AND p.privat IS FALSE AND NOT coalesce(p.staged, false)
     AND NOT public.person_gruppe_skjult(p.id)
)"""

# Levende ejere (levende IS NOT FALSE: også ukendt): kun relationens id. Intet andet fra person læses.
_SQL_LEVENDE = """levende AS (
  SELECT a.id AS rid, a.objekt_id AS eid
    FROM alle a JOIN person p ON p.id = a.subjekt_id
   WHERE p.levende IS NOT FALSE
)"""

# Den valgte påstand og dens (eneste) citations kilde for et forhold.
_SQL_KILDE = """kilde AS (
  SELECT v.rid, v.pid, v.eid, k.valgt_assertion_id AS valgt,
         (SELECT count(*) FROM citation c WHERE c.assertion_id = k.valgt_assertion_id) AS citationer, c1.source_id
    FROM synlige v
    LEFT JOIN conclusion k ON k.target_type = 'relation' AND k.target_id = v.rid AND k.status = 'afklaret'
    LEFT JOIN LATERAL (SELECT c.source_id FROM citation c WHERE c.assertion_id = k.valgt_assertion_id
                        ORDER BY c.id LIMIT 1) c1 ON true
)"""

# A-universet: synlige forhold, hvis valgte påstand har præcis én citation fra DAA 2018-20.
_SQL_A = f"""a2018 AS (
  SELECT kk.* FROM kilde kk JOIN source s ON s.id = kk.source_id
   WHERE kk.citationer = 1 AND s.titel LIKE '%{KILDE_2018}%'
)"""

# B-universet: levende ejeres forhold uden periode (kun id, rolle, periode og den valgte påstand).
_SQL_B = """b AS (
  SELECT l.rid, l.eid, r.rolle, r.periode_raw, k.valgt_assertion_id AS valgt,
         (SELECT count(*) FROM citation c WHERE c.assertion_id = k.valgt_assertion_id) AS citationer
    FROM levende l JOIN relation r ON r.id = l.rid
    LEFT JOIN conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
   WHERE r.periode_raw IS NULL
)"""

# Personens EGNE, publicerede narrativer fra en bestemt kilde: kun teksten til første ' – ' (overskriften) og om
# tankestregen findes. Samme port som anon-læsningen (privat, person_daa_narrative_publication_allowed).
def _sql_overskrifter(pid: str, kilde: str) -> str:
    return f"""(SELECT coalesce(json_agg(json_build_object('id', n.id, 'udgave', coalesce(ns.udgave, ns.titel),
                'side', n.side, 'har_streg', position(' – ' IN n.tekst) > 0,
                'overskrift', split_part(n.tekst, ' – ', 1)) ORDER BY n.id), '[]')
       FROM narrative n LEFT JOIN source ns ON ns.id = n.source_id
      WHERE n.subjekt_type = 'person' AND n.subjekt_id = {pid} AND n.source_id = {kilde}
        AND n.privat IS FALSE AND public.person_daa_narrative_publication_allowed(n.id))"""


SQL_RAEKKER = f"""
WITH {_SQL_ALLE},
{_SQL_SYNLIGE},
{_SQL_LEVENDE},
{_SQL_KILDE},
{_SQL_A},
{_SQL_B}
SELECT json_build_object(
  'gods_relationer', (SELECT count(*) FROM alle),
  'synlige', (SELECT count(*) FROM synlige),
  'levende', (SELECT count(*) FROM levende),
  'levende_med_periode', (SELECT count(*) FROM levende l JOIN relation r ON r.id = l.rid WHERE r.periode_raw IS NOT NULL),
  'udelukket_andet', (SELECT count(*) FROM alle a WHERE NOT EXISTS (SELECT 1 FROM synlige v WHERE v.rid = a.id)
                                                     AND NOT EXISTS (SELECT 1 FROM levende l WHERE l.rid = a.id)),
  'synlige_uden_entydig_kilde', (SELECT count(*) FROM kilde WHERE valgt IS NULL OR citationer <> 1),
  'synlige_anden_kilde', (SELECT count(*) FROM kilde kk WHERE kk.citationer = 1
                            AND NOT EXISTS (SELECT 1 FROM a2018 x WHERE x.rid = kk.rid)),
  'a', (SELECT coalesce(json_agg(json_build_object(
          'rid', r.id, 'estate_id', e.id, 'estate', e.navn, 'rolle', r.rolle, 'periode', r.periode_raw, 'valgt', x.valgt,
          'narrativer', {_sql_overskrifter('x.pid', 'x.source_id')}
        ) ORDER BY r.id), '[]')
          FROM a2018 x JOIN relation r ON r.id = x.rid JOIN estate e ON e.id = r.objekt_id),
  'b', (SELECT coalesce(json_agg(json_build_object(
          'rid', b.rid, 'estate_id', e.id, 'estate', e.navn, 'rolle', b.rolle, 'periode', b.periode_raw,
          'valgt', b.valgt, 'citationer', b.citationer,
          'forgaengere', (SELECT coalesce(json_agg(json_build_object(
              'rid', kk.rid, 'navn', coalesce(fp.visning_fuldt_navn, fp.visning_navn), 'periode', fr.periode_raw,
              'visning_doed', fp.visning_doed,
              'doed', (SELECT coalesce(json_agg(json_build_object('min', da.date_min, 'max', da.date_max,
                                                                  'raw', da.date_raw) ORDER BY f.id), '[]')
                         FROM fact f
                         JOIN conclusion dk ON dk.target_type = 'fact' AND dk.target_id = f.id AND dk.status = 'afklaret'
                         JOIN assertion da ON da.id = dk.valgt_assertion_id
                        WHERE f.subjekt_type = 'person' AND f.subjekt_id = kk.pid AND f.faktatype = 'død'),
              'narrativer', CASE WHEN kk.citationer = 1 THEN {_sql_overskrifter('kk.pid', 'kk.source_id')} ELSE '[]' END
            ) ORDER BY kk.rid), '[]')
              FROM kilde kk JOIN relation fr ON fr.id = kk.rid JOIN person fp ON fp.id = kk.pid
             WHERE kk.eid = b.eid)
        ) ORDER BY b.rid), '[]')
          FROM b JOIN estate e ON e.id = b.eid)
)
"""

# kilde_hash.fase2b — binder hver kandidatrækkes relation, valgte påstand, rolle og periode_raw (NULL_MARKOER for NULL):
# A-universet (porten + præcis én citation fra DAA 2018-20) og B-universet (levende ejeres forhold uden periode), i
# id-orden, adskilt af '|' og '#', A og B af '##B:'. fase2b_hash_tekst() er Python-spejlet; hent_data stopper, hvis de
# er uenige. Ren ASCII (testet).
SQL_KILDE_HASH_FASE2B = f"""
WITH {_SQL_ALLE},
{_SQL_SYNLIGE},
{_SQL_LEVENDE},
{_SQL_KILDE},
{_SQL_A},
{_SQL_B},
ra AS (SELECT r.id, x.valgt, r.rolle, r.periode_raw FROM a2018 x JOIN relation r ON r.id = x.rid)
SELECT md5('A:' || coalesce((SELECT string_agg(id || '|' || valgt || '|' || rolle || '|' || coalesce(periode_raw, '{NULL_MARKOER}'), '#' ORDER BY id) FROM ra), '') || '##B:' || coalesce((SELECT string_agg(rid || '|' || coalesce(valgt::text, '{NULL_MARKOER}') || '|' || rolle || '|' || coalesce(periode_raw, '{NULL_MARKOER}'), '#' ORDER BY rid) FROM b), ''))
"""


def _hash_felt(x) -> str:
    return NULL_MARKOER if x is None else str(x)


def fase2b_hash_tekst(data: dict) -> str:
    """Python-spejlet af teksten, SQL_KILDE_HASH_FASE2B hasher."""
    a = "#".join(f"{r['rid']}|{r['valgt']}|{r['rolle']}|{_hash_felt(r.get('periode'))}"
                 for r in sorted(data["a"], key=lambda x: x["rid"]))
    b = "#".join(f"{r['rid']}|{_hash_felt(r.get('valgt'))}|{r['rolle']}|{_hash_felt(r.get('periode'))}"
                 for r in sorted(data["b"], key=lambda x: x["rid"]))
    return f"A:{a}##B:{b}"


def fase2b_hash(data: dict) -> str:
    return hashlib.md5(fase2b_hash_tekst(data).encode("utf-8")).hexdigest()


def hent_data(db: str) -> tuple[dict, dict]:
    if _psql(db, "show transaction_read_only") != "on":
        raise SystemExit("forbindelsen er ikke skrivebeskyttet (transaction_read_only er ikke on)")
    kilde_hash = {"estate": _psql(db, SQL_HASH_ESTATE), "relation": _psql(db, SQL_HASH_RELATION)}
    data = json.loads(_psql(db, SQL_RAEKKER))
    h = _psql(db, SQL_KILDE_HASH_FASE2B)
    if h != fase2b_hash(data):
        raise SystemExit("kilde_hash.fase2b fra basen passer ikke med de læste rækker (basen ændret under læsningen, "
                         "eller SQL og Python er uenige); intet skrevet")
    kilde_hash["fase2b"] = h
    return data, kilde_hash


# ---------------------------------------------------------------- A: overskriften

_STREGER = "-‐‑‒–—−"
_D = f"[{_STREGER}]"
_AAR = re.compile(r"\d{3,4}")
_AAR4 = re.compile(r"(?<!\d)(\d{4})(?!\d)")
# En ren periode: årstal, streger, †, »ca.«, »før«, »efter«, »senest«, »mellem … og …«, komma og skråstreg.
_MAANED = r"(?:jan|febr?|marts|april|maj|juni|juli|aug|sept?|okt|nov|dec)\.?"
_REN_PERIODE = re.compile(
    rf"(?:ca\.|før|efter|senest|mellem|og|\d{{1,2}}\.\s*{_MAANED}|\d{{3,4}}|[/,†]|{_D}|\s)+", re.IGNORECASE)
# Betegnelser foran et godsnavn (»grevskabet Reventlow«, »Stamhuset Frisenvold«), der ikke er en del af navnet.
_BETEGNELSE = re.compile(
    r"^(?:(?:grevskab(?:et|erne)?|baroni(?:et|erne)?|stamhus(?:et|ene)?|fideikommisgods(?:et|erne)?|"
    r"allodialgods(?:et|erne)?|landsted(?:et)?|godset|herregården|det|den)\s+)+", re.IGNORECASE)
_OMFANG = re.compile(r"^(alle|begge)\s+", re.IGNORECASE)
_TIL = re.compile(r"(?<!\w)til(?!\w)")
_SKILLE = re.compile(r",\s*|\s+(?:og|samt|med)\s+")


def norm_navn(s: str) -> str:
    """Navn til sammenligning: små bogstaver, blødt bindestreg + mellemrum væk, streger (og mellemrum om dem) væk,
    hårde mellemrum som mellemrum. »Ober- Ellguth« = »Ober‑Ellguth«, »Brahe-Trolleborg« = »Brahetrolleborg«."""
    s = (s or "").replace(" ", " ")
    s = re.sub(r"­\s*", "", s)
    s = re.sub(rf"\s*{_D}\s*", "", s)
    return re.sub(r"\s+", " ", s).strip().lower()


def norm_periode(s: str | None) -> str:
    """Periode til lighed: alle streger som '-', ingen mellemrum (»1764‑†« = »1764-†«)."""
    return re.sub(r"\s+", "", re.sub(_D, "-", s or ""))


def _har_aar(s: str | None) -> bool:
    return bool(s and _AAR.search(s))


def kerne(estate: str) -> str:
    """Godsets navn uden afsluttende parentes og uden indledende »til« (»Gottesgabe (Lolland)« → »Gottesgabe«)."""
    s = re.sub(r"^\s*til\s+", "", estate or "", flags=re.IGNORECASE)
    s = re.sub(r"\s*\([^()]*\)\s*$", "", s)
    return _BETEGNELSE.sub("", s.strip()).strip()


def overskrift(narrativer: list) -> tuple[dict | None, str]:
    """Personens overskrift: præcis én publiceret narrativ fra kilden, med » – «. (narrativ, grund)."""
    if not narrativer:
        return None, "ingen publiceret 2018-20-narrativ"
    if len(narrativer) > 1:
        return None, "flere 2018-20-narrativer"
    n = narrativer[0]
    if not n.get("har_streg"):
        return None, "narrativen har ingen » – «"
    return n, ""


@dataclass
class Led:
    forbinder: str | None  # ',', 'og', 'samt', 'med' eller None (første led)
    tekst: str             # ledets tekst (med parenteser)
    kerne: str             # teksten uden parenteser
    perioder: list         # [(P, ren, omfang, P0)] for parenteser med årstal eller †


def _masker(tekst: str, beskyt: list[str]) -> str:
    """Parentesernes indhold og beskyttede godsnavne (»Tønder Slot, Herreder og Fogderi«) erstattes af NUL, så
    skillerne kun findes på øverste niveau."""
    m = list(tekst)
    dybde = 0
    for i, c in enumerate(tekst):
        if c == "(":
            dybde += 1
        if dybde > 0:
            m[i] = "\0"
        if c == ")" and dybde > 0:
            dybde -= 1
    lav = tekst.lower()
    for navn in beskyt:
        if not _SKILLE.search(navn):
            continue
        for f in re.finditer(re.escape(navn.lower()), lav):
            for i in range(f.start(), f.end()):
                m[i] = "\0"
    return "".join(m)


def _uden_parenteser(tekst: str) -> str:
    ud, dybde = [], 0
    for c in tekst:
        if c == "(":
            dybde += 1
        elif c == ")" and dybde > 0:
            dybde -= 1
        elif dybde == 0:
            ud.append(c)
    return re.sub(r"\s+", " ", "".join(ud)).strip(" .,;")


def _ren(q: str) -> bool:
    return bool(_REN_PERIODE.fullmatch(q)) and "(" not in q


def _periodeparentes(p: str) -> tuple[str, bool, bool, str | None] | None:
    """(P, ren, omfang, P0) for en parentes med årstal eller †; None for en steds-/navneparentes. P0 er en ren periode
    forrest i en uren parentes (»1744‑†, lagt under Frisenvold« → »1744‑†«), ellers None."""
    if not (_AAR.search(p) or "†" in p):
        return None
    omfang = bool(_OMFANG.match(p))
    q = _OMFANG.sub("", p).strip()
    ren = _ren(q)
    p0 = None
    if not ren and ", " in q:
        foer = q.split(", ", 1)[0].strip()
        if _ren(foer) and _AAR.search(foer):
            p0 = foer
    return q, ren, omfang, p0


def led_af(hoved: str, beskyt: list[str] = ()) -> list[Led] | None:
    """Overskriftens led efter første »til« på øverste niveau. None, hvis der intet »til« er."""
    maske = _masker(hoved, [])
    m = _TIL.search(maske)
    if not m:
        return None
    rest = hoved[m.end():].strip()
    rest = re.sub(r"[.\s]+$", "", rest)
    maske = _masker(rest, list(beskyt))
    led, start, forbinder = [], 0, None
    for s in _SKILLE.finditer(maske):
        led.append((forbinder, rest[start:s.start()]))
        ord_ = s.group(0).strip().lower()
        forbinder = "," if ord_.startswith(",") else ord_
        start = s.end()
    led.append((forbinder, rest[start:]))
    ud = []
    for f, t in led:
        t = t.strip()
        per = [x for x in (_periodeparentes(p) for p in _regler.parenteser(t)) if x]
        ud.append(Led(f, t, _uden_parenteser(t), per))
    return ud


@dataclass
class Pos:
    periode: str | None
    forvalg: bool
    grund: str


def _ejerform(*tekster) -> bool:
    return any(_regler._EJERFORMSORD.search(t or "") for t in tekster)


def positioner(led: list[Led]) -> list[Pos]:
    """Positionsreglen (designets §A) for hvert led: bogens periode og om placeringen alene giver forvalg."""
    n = len(led)
    ud: list[Pos | None] = [None] * n
    for i, x in enumerate(led):
        if len(x.perioder) > 1:
            ud[i] = Pos(None, False, "flere perioder ved godset")
        elif len(x.perioder) == 1:
            p, ren, omfang, p0 = x.perioder[0]
            if not ren:
                ud[i] = Pos(p0 or p, False, "parentesen rummer mere end en periode — vælg selv")
            elif _ejerform(x.kerne, p):
                ud[i] = Pos(p, False, "ejerformsord ved godset — vælg selv")
            else:
                ud[i] = Pos(p, True, "»X (P)«: X får P" + (" (»alle/begge« i parentesen)" if omfang else ""))
    # »(alle P)« / »(begge P)«: gælder leddene tilbage til forrige led med en periode. Står ikke i designets liste, så
    # aldrig forvalgt.
    for j, x in enumerate(led):
        if len(x.perioder) == 1 and x.perioder[0][2]:
            p, ren, _, _ = x.perioder[0]
            k = j - 1
            while k >= 0 and ud[k] is None and not led[k].perioder:
                ud[k] = Pos(p, False, "»alle/begge« i parentesen — vælg selv")
                k -= 1
    # »X med Y (P)«: X og Y er samme besiddelse (forvalgt). Følger flere led efter »med« (»X med Y, Z og W (P)«), får
    # de alle P, men uden forvalg: formen står ikke i designets liste.
    i = 0
    while i < n:
        if ud[i] is None and not led[i].perioder and i + 1 < n and led[i + 1].forbinder == "med":
            m = i + 1
            while m < n and not led[m].perioder:
                m += 1
            gruppe = range(i, m)
            if m < n and len(led[m].perioder) == 1:
                p, ren, _, _ = led[m].perioder[0]
                simpel = m == i + 1
                for k in gruppe:
                    if ud[k] is None:
                        ok = simpel and ren and not _ejerform(led[k].kerne, p) and ud[m].forvalg
                        ud[k] = Pos(p, ok, ("»X med Y (P)«: samme besiddelse" if simpel else
                                            "»X med Y, Z … (P)«: samme besiddelse?") + ("" if ok else " — vælg selv"))
            i = m
        else:
            i += 1
    # »X og Y (P)«: X får P som forslag uden forvalg.
    for i, x in enumerate(led):
        if ud[i] is None and not x.perioder and i + 1 < n and led[i + 1].forbinder in ("og", "samt") \
                and len(led[i + 1].perioder) == 1 and not led[i + 1].perioder[0][2]:
            ud[i] = Pos(led[i + 1].perioder[0][0], False, "»X og Y (P)«: perioden står ved Y — vælg selv")
    return [u if u is not None else Pos(None, False, "står i overskriften uden periode") for u in ud]


def _levenshtein(a: str, b: str) -> int:
    if a == b:
        return 0
    forrige = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        nu = [i]
        for j, cb in enumerate(b, 1):
            nu.append(min(forrige[j] + 1, nu[j - 1] + 1, forrige[j - 1] + (ca != cb)))
        forrige = nu
    return forrige[-1]


def _hovedord(tekst: str) -> str:
    """Ledets tekst uden indledende småord og betegnelser (»herefter til«, »medejer af«, »grevskaberne«)."""
    ord_ = tekst.split()
    while ord_ and ord_[0][:1].islower():
        ord_.pop(0)
    return " ".join(ord_)


def find_led(led: list[Led], estate: str) -> tuple[list[int], bool]:
    """Indeks på de led, der nævner godset (hele ord, tolerant over for streger/bløde bindestreger), og om matchet
    kun er tilnærmet (én bogstavforskel, fx »Stensgaard«/»Steensgaard«)."""
    k = norm_navn(kerne(estate))
    if not k:
        return [], False
    mønster = re.compile(rf"(?<!\w){re.escape(k)}(?!\w)")
    eksakt = [i for i, x in enumerate(led) if mønster.search(norm_navn(x.kerne))]
    if len(eksakt) > 1:
        # Foretræk led, hvor godset er hovedordet (»Altenhof (1762‑†)« frem for »Aschau (1782‑†) ved Altenhof«).
        hoved = [i for i in eksakt if re.match(rf"{re.escape(k)}(?!\w)", norm_navn(_hovedord(led[i].kerne)))]
        if hoved:
            eksakt = hoved
    if eksakt:
        return eksakt, False
    if len(k) < 5:
        return [], False
    bredde = len(k.split())
    tilnaermet = []
    for i, x in enumerate(led):
        ord_ = norm_navn(x.kerne).split()
        for s in range(0, max(0, len(ord_) - bredde) + 1):
            if _levenshtein(" ".join(ord_[s:s + bredde]), k) <= 1:
                tilnaermet.append(i)
                break
    return tilnaermet, True


def vurder_a(pos: Pos | None, nuv: str | None) -> dict | None:
    """Rækkereglen oven på positionsreglen. None: nuværende periode er allerede bogens (ingen kandidat).

    Kategorier: »forslag« (forvalgt), »skal« (intet forvalg) og »enkle« (intet forslag: »ingen ændring« forvalgt)."""
    nuv_s = (nuv or "").strip()
    if pos is None or pos.periode is None:
        grund = pos.grund if pos else "godset står ikke i overskriften"
        return {"forslag": None, "forvalg": True, "kategori": "enkle", "grund": f"{grund} — ingen ændring"}
    p = pos.periode
    if nuv_s and norm_periode(nuv_s) == norm_periode(p):
        return None
    if not _har_aar(p) or periode_fejl(p):
        return {"forslag": None, "forvalg": True, "kategori": "enkle",
                "grund": f"bogens periode »{p}« kan ikke skrives (intet årstal eller slutter før start) — ingen ændring"}
    if not pos.forvalg:
        return {"forslag": p, "forvalg": False, "kategori": "skal", "grund": pos.grund}
    if not nuv_s:
        return {"forslag": p, "forvalg": True, "kategori": "forslag", "grund": f"{pos.grund}; ingen periode nu"}
    if not _har_aar(nuv_s):
        return {"forslag": p, "forvalg": False, "kategori": "skal",
                "grund": f"{pos.grund}; erstatter en periodetekst uden årstal — vælg selv"}
    np_, nn = norm_periode(p), norm_periode(nuv_s)
    if np_.startswith(nn) and not np_[len(nn)].isdigit():
        return {"forslag": p, "forvalg": True, "kategori": "forslag",
                "grund": f"{pos.grund}; den nuværende periode er en afkortning af bogens"}
    ekstra = " (afviger kun ved parentes)" if nn.strip("()") == np_ else ""
    return {"forslag": p, "forvalg": False, "kategori": "skal",
            "grund": f"{pos.grund}; den nuværende periode er en anden{ekstra} — vælg selv"}


def vurder_raekke_a(hoved_tekst: str | None, estate: str, nuv: str | None, beskyt: list[str] = ()) -> dict | None:
    """Hele A-reglen for én række ud fra overskriftens tekst (eller None)."""
    if hoved_tekst is None:
        return vurder_a(Pos(None, False, "ingen overskrift"), nuv)
    led = led_af(hoved_tekst, list(beskyt) + [kerne(estate)])
    if led is None:
        return vurder_a(Pos(None, False, "overskriften har intet »til«"), nuv)
    idx, tilnaermet = find_led(led, estate)
    if not idx:
        return vurder_a(None, nuv)
    pos = positioner(led)
    valgte = [pos[i] for i in idx]
    nuv_s = (nuv or "").strip()
    if len(valgte) > 1 and nuv_s and any(v.periode and norm_periode(v.periode) == norm_periode(nuv_s) for v in valgte):
        return None  # godset står flere gange, og den nuværende periode er én af bogens
    if len(valgte) > 1:
        perioder = {v.periode for v in valgte}
        if len(perioder) == 1 and None not in perioder:
            p = Pos(valgte[0].periode, False, "godset står flere gange i overskriften — vælg selv")
        else:
            return {"forslag": None, "forvalg": False, "kategori": "skal",
                    "grund": "godset står flere gange i overskriften med forskellige perioder — vælg selv"}
    else:
        p = valgte[0]
    if tilnaermet and p.periode:
        p = Pos(p.periode, False, f"{p.grund}; navnet staves anderledes i overskriften — vælg selv")
    return vurder_a(p, nuv)


# ---------------------------------------------------------------- B: udledte perioder

def doedsaar(doed: list, visning_doed: str | None) -> int | None:
    """Dødsåret: helst det strukturerede (date_min og date_max i samme år), ellers årstallet i teksten (præcis ét),
    ellers i visningen. Flere forskellige år giver None."""
    aar = set()
    for d in doed or []:
        mi, ma = d.get("min"), d.get("max")
        if mi and ma and mi[:4] == ma[:4]:
            aar.add(int(mi[:4]))
            continue
        ft = set(_AAR4.findall(d.get("raw") or ""))
        if len(ft) == 1:
            aar.add(int(ft.pop()))
    if not aar:
        ft = set(_AAR4.findall(visning_doed or ""))
        if len(ft) == 1:
            aar.add(int(ft.pop()))
    return aar.pop() if len(aar) == 1 else None


def _startaar(periode: str | None) -> int | None:
    m = _AAR4.search(periode or "")
    return int(m.group(1)) if m else None


def find_forgaenger(forgaengere: list) -> tuple[dict | None, int | None, str]:
    """Den seneste afdøde ejer (efter dødsår). (forgænger, dødsår, grund). Kun hvis præcis én med det seneste dødsår
    har en periode, der ender på »†«, og ingen afdød ejer uden kendt dødsår har en periode, der starter senere."""
    kendte = [(doedsaar(f.get("doed"), f.get("visning_doed")), f) for f in forgaengere]
    med_aar = [(a, f) for a, f in kendte if a is not None]
    if not med_aar:
        return None, None, "ingen afdød ejer med kendt dødsår"
    seneste = max(a for a, _ in med_aar)
    for a, f in kendte:
        s = _startaar(f.get("periode"))
        if a is None and s is not None and s > seneste:
            return None, None, "en afdød ejer uden kendt dødsår har en senere periode"
    top = [f for a, f in med_aar if a == seneste]
    doed_i = [f for f in top if (f.get("periode") or "").rstrip().endswith("†")]
    if not doed_i:
        return None, None, "den seneste afdøde ejers periode ender ikke på »†«"
    if len(doed_i) > 1:
        return None, None, "flere afdøde ejere med samme seneste dødsår"
    return doed_i[0], seneste, ""


def _doedsdato(f: dict) -> str | None:
    for d in f.get("doed") or []:
        if d.get("raw"):
            return d["raw"]
    return f.get("visning_doed")


# ---------------------------------------------------------------- plan

def _overskrift_ref(n: dict | None) -> tuple[dict | None, str | None]:
    if not n:
        return None, None
    t = n["overskrift"].strip()
    return ({"narrative_id": n["id"], "udgave": n.get("udgave"), "side": n.get("side"),
             "sha256": hashlib.sha256(t.encode("utf-8")).hexdigest()}, t)


def byg_plan(data: dict, kilde_db: str, kilde_hash: dict) -> tuple[dict, dict]:
    """(plan, visning). Planen rummer ingen narrativ-prosa (overskriften kun som id, udgave, side og sha256) og intet
    om levende ejere ud over relations-id, godsets id/navn, rolle og valgt påstand. `visning` ({id: overskrift})
    bruges kun til arket."""
    kilde_db = tjek_db_navn(kilde_db)
    poster, visning = {}, {}
    allerede, uden_overskrift = 0, {}
    beskyt_pr_narrativ: dict = {}
    for r in data["a"]:
        n, _ = overskrift(r.get("narrativer") or [])
        if n:
            beskyt_pr_narrativ.setdefault(n["id"], []).append(kerne(r["estate"]))
    for r in data["a"]:
        n, grund_n = overskrift(r.get("narrativer") or [])
        if n:
            v = vurder_raekke_a(n["overskrift"], r["estate"], r.get("periode"), beskyt_pr_narrativ.get(n["id"], []))
        else:
            v = vurder_a(Pos(None, False, grund_n), r.get("periode"))
            uden_overskrift[grund_n] = uden_overskrift.get(grund_n, 0) + 1
        if v is None:
            allerede += 1
            continue
        pid = f"R{r['rid']}"
        ref, tekst = _overskrift_ref(n)
        if tekst:
            visning[pid] = tekst
        standard = {"periode": v["forslag"] if v["forslag"] and v["forvalg"] else UAENDRET, "rolle": UAENDRET} \
            if v["forvalg"] else None
        poster[pid] = {"art": "A", "relation": r["rid"], "estate_id": r["estate_id"], "estate": r["estate"],
                       "rolle": r["rolle"], "valgt": r["valgt"], "nuvaerende_periode": r.get("periode"),
                       "forslag_periode": v["forslag"], "forvalg": v["forvalg"], "kategori": v["kategori"],
                       "standard": standard, "grund": v["grund"], "overskrift": ref}
    b_grunde = {}
    for r in data["b"]:
        if r.get("valgt") is None or r.get("citationer") != 1:
            b_grunde["uden entydig kilde"] = b_grunde.get("uden entydig kilde", 0) + 1
            continue
        f, aar, grund = find_forgaenger(r.get("forgaengere") or [])
        if f is None:
            b_grunde[grund] = b_grunde.get(grund, 0) + 1
            continue
        pid = f"R{r['rid']}"
        n, _ = overskrift(f.get("narrativer") or [])
        ref, tekst = _overskrift_ref(n)
        if tekst:
            visning[pid] = tekst
        forslag = UDLEDT.format(aar=aar)
        poster[pid] = {"art": "B", "relation": r["rid"], "estate_id": r["estate_id"], "estate": r["estate"],
                       "rolle": r["rolle"], "valgt": r["valgt"], "nuvaerende_periode": r.get("periode"),
                       "forslag_periode": forslag, "forvalg": False, "kategori": "skal", "standard": None,
                       "grund": "udledt af forgængerens død — ejeren kan have overtaget før dødsfaldet; vælg selv",
                       "doedsaar": aar,
                       "forgaenger": {"relation": f["rid"], "navn": f.get("navn"), "periode": f.get("periode"),
                                      "doedsdato": _doedsdato(f), "overskrift": ref}}
        b_grunde["kort"] = b_grunde.get("kort", 0) + 1

    def tael(art, felt):
        ud = {}
        for p in poster.values():
            if p["art"] == art:
                ud[p[felt]] = ud.get(p[felt], 0) + 1
        return dict(sorted(ud.items()))

    def grundled(g: str) -> str:
        return g.split(";")[0].split(" — ")[0]

    pr_grund = {}
    for p in poster.values():
        if p["art"] == "A":
            k = f"{p['kategori']}: {grundled(p['grund'])}" + (
                ": " + p["grund"].split("; ", 1)[1].split(" — ")[0] if "; " in p["grund"] else "")
            pr_grund[k] = pr_grund.get(k, 0) + 1
    optaelling = {
        "gods_relationer": data["gods_relationer"], "synlige": data["synlige"],
        "udelukket_andet": data["udelukket_andet"], "synlige_uden_entydig_kilde": data["synlige_uden_entydig_kilde"],
        "synlige_anden_kilde": data["synlige_anden_kilde"],
        "a_univers": len(data["a"]), "a_allerede_bogens": allerede, "a_uden_overskrift": dict(sorted(uden_overskrift.items())),
        "a_raekker": sum(1 for p in poster.values() if p["art"] == "A"), "a_pr_kategori": tael("A", "kategori"),
        "a_pr_grund": dict(sorted(pr_grund.items())),
        "levende": data["levende"], "levende_med_periode": data["levende_med_periode"],
        "b_univers": len(data["b"]), "b_raekker": sum(1 for p in poster.values() if p["art"] == "B"),
        "b_pr_grund": dict(sorted(b_grunde.items())),
    }
    return ({"version": 1, "fase": "2b", "kilde_db": kilde_db, "kilde_hash": kilde_hash, "optaelling": optaelling,
             "poster": dict(sorted(poster.items(), key=lambda kv: kv[1]["relation"]))}, visning)


# ---------------------------------------------------------------- svar → plan (fail-closed)

def flet(forslag_plan: dict, forslag_sha: str, svar: dict, svar_sha: str) -> dict:
    """plan_fase2b.forslag.json + svar → plan_fase2b.json. Kaster FletFejl ved enhver uklarhed.

    Svar pr. kort: {"periode": <tekst> | "uændret", "rolle": "uændret"}. Fase 2b ændrer aldrig rollen. En B-række kan
    kun få forslaget (den udledte tekst) eller »uændret«."""
    if not isinstance(svar, dict) or set(svar) != {"version", "kilde_hash", "plan_forslag_sha256", "svar"}:
        raise FletFejl(["svarfilen skal have præcis nøglerne version, kilde_hash, plan_forslag_sha256 og svar"])
    poster = forslag_plan.get("poster")
    if forslag_plan.get("version") != 1 or forslag_plan.get("fase") != "2b" or not isinstance(poster, dict):
        raise FletFejl(["forslagsfilen er ikke en fase 2b-forslagsplan (version 1, fase 2b, med poster)"])
    fejl = []
    if svar["version"] != 1:
        fejl.append(f"ukendt version {svar['version']!r}")
    if svar["kilde_hash"] != forslag_plan.get("kilde_hash"):
        fejl.append("svarene er givet på andre data (kilde_hash passer ikke med forslagsfilen)")
    if svar["plan_forslag_sha256"] != forslag_sha:
        fejl.append("svarene er givet på et andet forslag (plan_forslag_sha256 passer ikke)")
    s_ = svar["svar"]
    if not isinstance(s_, dict):
        raise FletFejl(fejl + ["»svar« skal være et objekt"])
    for pid in s_:
        if pid not in poster:
            fejl.append(f"{pid}: ukendt post")
    ret = []
    for pid, post in sorted(poster.items(), key=lambda kv: kv[1]["relation"]):
        if pid in s_:
            v = s_[pid]
        else:
            if not post["forvalg"]:
                fejl.append(f"{pid}: mangler svar (ingen forvalg)")
                continue
            v = post["standard"]
        if not isinstance(v, dict) or set(v) != {"periode", "rolle"}:
            fejl.append(f"{pid}: svaret skal være {{periode, rolle}}")
            continue
        rolle, per = v["rolle"], v["periode"]
        if rolle not in (UAENDRET, post["rolle"]):
            fejl.append(f"{pid}: ugyldig rolle {rolle!r} — fase 2b ændrer ikke roller (brug {UAENDRET})")
            continue
        if not isinstance(per, str):
            fejl.append(f"{pid}: perioden skal være tekst eller »{UAENDRET}« (fase 2b fjerner ingen perioder)")
            continue
        if per == UAENDRET:
            continue
        ny = per.strip()
        if not ny:
            fejl.append(f"{pid}: tom periode")
            continue
        if post["art"] == "B" and ny != post["forslag_periode"]:
            fejl.append(f"{pid}: en udledt periode kan kun være forslaget »{post['forslag_periode']}« eller "
                        f"»{UAENDRET}«")
            continue
        f = periode_fejl(ny)
        if f:
            fejl.append(f"{pid}: perioden »{ny}« {f}")
            continue
        if ny == (post["nuvaerende_periode"] or "").strip():
            continue  # uændret: red_ret_ejerforhold ville afvise den
        r = {"pid": pid, "art": post["art"], "relation": post["relation"], "estate": post["estate"],
             "rolle": post["rolle"], "valgt": post["valgt"], "periode_foer": post["nuvaerende_periode"],
             "periode": ny}
        if post["art"] == "B":
            r["doedsaar"] = post["doedsaar"]
        ret.append(r)
    if fejl:
        raise FletFejl(fejl)
    return {"version": 1, "fase": "2b", "kilde_db": forslag_plan.get("kilde_db"),
            "kilde_hash": forslag_plan["kilde_hash"],
            "grundlag": {"plan_forslag_sha256": forslag_sha, "svar_sha256": svar_sha}, "ret": ret}


# ---------------------------------------------------------------- runbook (designets §C)

def _lit(x) -> str:
    """SQL-strengliteral (NULL for None); standard_conforming_strings antages (Postgres-standard)."""
    if x is None:
        return "NULL"
    s = str(x)
    if "\0" in s:
        raise ValueError("NUL i tekst")
    return "'" + s.replace("'", "''") + "'"


def _int(x) -> str:
    if isinstance(x, bool) or not isinstance(x, int):
        raise ValueError(f"forventede et heltal, fik {x!r}")
    return str(x)


def _kommentar(s) -> str:
    return re.sub(r"[\r\n]+", " ", str(s if s is not None else "—"))


def tjek_plan_form(plan: dict) -> None:
    if not isinstance(plan, dict) or plan.get("version") != 1 or plan.get("fase") != "2b":
        raise SystemExit("planen er ikke en fase 2b-plan (version 1, fase 2b)")
    ret = plan.get("ret")
    if not isinstance(ret, list):
        raise SystemExit("planen har ingen ret-liste")
    set_ = set()
    for r in ret:
        if r.get("art") not in ("A", "B") or r.get("rolle") not in BESIDDELSE or not isinstance(r.get("periode"), str):
            raise SystemExit(f"ugyldig ret-række: {r.get('pid')}")
        if r["relation"] in set_:
            raise SystemExit(f"relation {r['relation']} står flere gange i planen")
        set_.add(r["relation"])
        if periode_fejl(r["periode"]):
            raise SystemExit(f"{r.get('pid')}: perioden kan ikke skrives")
        if r["art"] == "B" and (not isinstance(r.get("doedsaar"), int)
                                or r["periode"] != UDLEDT.format(aar=r["doedsaar"])):
            raise SystemExit(f"{r.get('pid')}: en B-række skal have den udledte tekst og dødsåret")


def runbook(plan: dict, sha: str, proeve: bool) -> str:
    """SQL-runbooket for planen (deterministisk: samme plan → samme tekst). Én transaktion; for hver række tjekkes
    relationens rolle og periode_raw og den afklarede konklusions valgte påstand mod planen, så kaldes
    red_ret_ejerforhold som redaktør med eget ændringssæt; for en B-række ryddes den nye påstands citation (kilde,
    side, kvalitet) og gives teksten »Udledt af redaktionen …« i SAMME ændringssæt. Til sidst kontrolleres alle rækker,
    og ændringssættene udskrives. Prøven ender med en fejl, så alt rulles tilbage."""
    tjek_plan_form(plan)
    ret = plan["ret"]
    na = sum(1 for r in ret if r["art"] == "A")
    nb = len(ret) - na
    q = "$f2b$"
    L = [
        f"-- Godser #471 fase 2b: ejerforholdenes perioder{' — PRØVE (ender med en fejl, alt rulles tilbage)' if proeve else ''}.",
        "-- Genereret af tools/godser-471/fase2b.py --runbook; ret ikke i hånden (generér igen fra planen).",
        f"-- Plan sha256 {sha} · kilde_db {_kommentar(plan.get('kilde_db'))}",
        f"-- kilde_hash {_kommentar(json.dumps(plan.get('kilde_hash'), sort_keys=True))}",
        f"-- {len(ret)} rækker: {na} fra bogens overskrift (A), {nb} udledt af forgængerens død (B). Ét ændringssæt pr. række.",
        "-- Kør: psql -X -v ON_ERROR_STOP=1 -f <denne fil>. Fortryd: docs/runbooks/2026-12-01-godser-fase2b-fortryd.md.",
        "",
        "BEGIN;",
        "SET LOCAL lock_timeout = '10s';",
        "SET LOCAL statement_timeout = '110s';",
        "LOCK TABLE public.relation, public.conclusion, public.assertion, public.citation IN SHARE ROW EXCLUSIVE MODE;",
        "SELECT set_config('request.jwt.claim.sub',",
        "       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;",
        "SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;",
        f"DO {q} BEGIN",
        "  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN",
        "    RAISE EXCEPTION 'FASE2B_AKTOER: aktøren er ikke redaktion — intet skrevet';",
        "  END IF;",
        f"END {q};",
        "CREATE TEMP TABLE fase2b_saet (nr int PRIMARY KEY, relation bigint NOT NULL UNIQUE, art text NOT NULL,",
        "                               change_set bigint NOT NULL UNIQUE) ON COMMIT DROP;",
        "",
    ]
    for nr, r in enumerate(ret, 1):
        rel, valgt = _int(r["relation"]), _int(r["valgt"])
        L += [
            f"-- {nr}/{len(ret)} {r['art']} relation {rel} · {_kommentar(r['estate'])}: "
            f"»{_kommentar(r['periode_foer'])}« → »{_kommentar(r['periode'])}«",
            f"DO {q}",
            "DECLARE v_ny bigint; v_cs text; v_n int;",
            "BEGIN",
            "  PERFORM 1 FROM public.relation r",
            "    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'",
            f"   WHERE r.id = {rel} AND r.rolle = {_lit(r['rolle'])}",
            f"     AND r.periode_raw IS NOT DISTINCT FROM {_lit(r['periode_foer'])}",
            f"     AND k.valgt_assertion_id = {valgt};",
            "  IF NOT FOUND THEN",
            f"    RAISE EXCEPTION 'FASE2B_FORUDSAETNING: relation {rel} har ikke planens rolle, periode og valgte påstand — intet skrevet';",
            "  END IF;",
            "  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN",
            f"    RAISE EXCEPTION 'FASE2B_SAET: et ændringssæt er allerede aktivt før relation {rel}';",
            "  END IF;",
            "  SET LOCAL ROLE authenticated;",
            f"  v_ny := public.red_ret_ejerforhold({rel}, {_lit(r['rolle'])}, {_lit(r['periode'])});",
            "  RESET ROLE;",
            "  v_cs := nullif(current_setting('app.change_set_id', true), '');",
            f"  IF v_cs IS NULL OR v_ny IS NULL OR v_ny = {valgt} THEN",
            f"    RAISE EXCEPTION 'FASE2B_SAET: relation {rel} gav intet nyt ændringssæt eller ingen ny påstand';",
            "  END IF;",
        ]
        if r["art"] == "B":
            L += [
                "  -- Udledt, ikke bogens: den nye påstands citation må ikke tilskrives DAA (samme ændringssæt, så fortryd tager den med).",
                "  UPDATE public.citation SET source_id = NULL, side = NULL, kvalitet = NULL,",
                f"         citat_tekst = {_lit(UDLEDT_CITAT.format(aar=_int(r['doedsaar'])))}",
                "   WHERE assertion_id = v_ny;",
                "  GET DIAGNOSTICS v_n = ROW_COUNT;",
                "  IF v_n <> 1 THEN",
                f"    RAISE EXCEPTION 'FASE2B_CITATION: relation {rel}: % citationer på den nye påstand (forventet 1)', v_n;",
                "  END IF;",
            ]
        L += [
            f"  INSERT INTO pg_temp.fase2b_saet VALUES ({nr}, {rel}, {_lit(r['art'])}, v_cs::bigint);",
            "  PERFORM set_config('app.change_set_id', '', true);",
            f"END {q};",
            "",
        ]
    vaerdier = ",\n".join(
        f"    ({_int(r['relation'])}, {_lit(r['rolle'])}, {_lit(r['periode'])}, {_lit(r['art'])}, "
        f"{_lit(UDLEDT_CITAT.format(aar=r['doedsaar'])) if r['art'] == 'B' else 'NULL'})" for r in ret)
    L += [
        "-- Kontrol: én række og ét ændringssæt pr. plan-række, og hver relation står som planen siger.",
        f"DO {q}",
        "DECLARE v_n int;",
        "BEGIN",
        "  SELECT count(DISTINCT change_set) INTO v_n FROM pg_temp.fase2b_saet;",
        f"  IF v_n <> {len(ret)} THEN RAISE EXCEPTION 'FASE2B_KONTROL: % ændringssæt, forventet {len(ret)}', v_n; END IF;",
    ]
    if ret:
        L += [
            "  SELECT count(*) INTO v_n",
            "    FROM (VALUES",
            vaerdier,
            "    ) AS p(id, rolle, periode, art, citat)",
            "    JOIN public.relation r ON r.id = p.id AND r.rolle = p.rolle AND r.periode_raw = p.periode",
            "    JOIN public.conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'",
            "    JOIN public.assertion a ON a.id = k.valgt_assertion_id AND a.date_raw = p.periode AND a.vaerdi_tekst = p.rolle",
            "    JOIN public.citation c ON c.assertion_id = a.id",
            "   WHERE (p.art = 'A' AND c.source_id IS NOT NULL)",
            "      OR (p.art = 'B' AND c.source_id IS NULL AND c.side IS NULL AND c.kvalitet IS NULL AND c.citat_tekst = p.citat);",
            f"  IF v_n <> {len(ret)} THEN RAISE EXCEPTION 'FASE2B_KONTROL: % af {len(ret)} rækker står som planen', v_n; END IF;",
        ]
    L += [
        f"END {q};",
        "",
        "-- Ændringssættene i kørselsrækkefølge (fortryd dem baglæns).",
        "SELECT nr, relation, art, change_set FROM pg_temp.fase2b_saet ORDER BY nr;",
    ]
    if proeve:
        L += [
            f"DO {q} BEGIN",
            "  RAISE EXCEPTION 'FASE2B_PROEVE: alle kontroller bestod — prøven rulles tilbage (forventet fejl)';",
            f"END {q};",
            "ROLLBACK;",
        ]
    else:
        L += ["COMMIT;"]
    return "\n".join(L) + "\n"


def proeve_sti(ud: Path) -> Path:
    return ud.with_name(ud.stem + "-proeve" + ud.suffix)


# ---------------------------------------------------------------- arket

CSS_EKSTRA = """
.citat{background:var(--chip);border-radius:8px;padding:6px 10px;margin:6px 0}
.bio{border-left:3px solid var(--line);padding-left:10px;margin:6px 0}
input.eget{width:14em;margin-left:6px}button.ingen{margin-top:8px}
"""

KAT_ETIKET = {"skal": ("vaelg", "Du skal vælge"), "forslag": ("forslag", "Forslag"),
              "enkle": ("forslag", "Enkel: ingen ændring")}


def _kilde(udgave, side) -> str:
    dele = [_e(udgave) if udgave else "udgave ukendt"]
    if side:
        dele.append(f"s. {_e(side)}")
    return ", ".join(dele)


def _kort_html(pid: str, p: dict, overskrift_tekst: str | None) -> str:
    std = p["standard"] or {}
    klasse, etiket = KAT_ETIKET[p["kategori"]]

    def chk(v):
        return " checked" if std and std.get("periode") == v else ""

    nuv = p["nuvaerende_periode"]
    per_nu = f"»{_e(nuv)}«" if nuv else "ingen"
    fp = p["forslag_periode"]
    if fp and periode_fejl(fp):
        fp = None
    o = p["overskrift"] if p["art"] == "A" else (p["forgaenger"] or {}).get("overskrift")
    if o and overskrift_tekst:
        hoved = (f"<div class=citat><b>Bogens overskrift</b> ({_kilde(o['udgave'], o['side'])}): "
                 f"»{_e(overskrift_tekst)}«</div>")
    else:
        hoved = "<div class='citat muted'>Overskrift: ingen entydig publiceret overskrift fundet.</div>"
    if p["art"] == "B":
        f = p["forgaenger"]
        hvem = ("<p><b>Levende ejer</b> (navn og tekst vises ikke). <b>Forgænger:</b> "
                f"{_e(f['navn'])}, periode »{_e(f['periode'])}«, død {_e(f['doedsdato'])} (dødsår {p['doedsaar']}).</p>")
    else:
        hvem = ""
    valg = []
    if fp:
        valg.append(f"<label><input type=radio name=p-{pid} value=forslag data-periode=\"{_e(fp)}\"{chk(fp)}> "
                    f"<b>Forslag:</b> »{_e(fp)}«</label>")
    valg.append(f"<label><input type=radio name=p-{pid} value={UAENDRET}{chk(UAENDRET)}> Ingen ændring "
                f"({per_nu})</label>")
    if p["art"] == "A":
        valg.append(f"<label><input type=radio name=p-{pid} value=eget> Egen periode (kun bogens ordlyd):"
                    f"<input type=text class=eget aria-label='Egen periode for {pid}' placeholder='fx 1667-†'></label>")
    return (
        f"<section class='kort' id={pid} data-kat={p['kategori']} data-art={p['art']} "
        f"data-forvalg={int(p['forvalg'])}>"
        f"<h3><span class=nr>{pid}</span>{_e(p['estate'])} <span class=muted>({p['art']})</span> "
        f"<span class={klasse}>{etiket}</span></h3>{hvem}{hoved}"
        f"<p>Nu: rolle <b>{_e(p['rolle'])}</b> (ændres ikke), periode <b>{per_nu}</b>.<br>"
        f"Forslag: {('»' + _e(fp) + '«') if fp else 'ingen ændring'}. <span class=muted>Grund: {_e(p['grund'])}</span></p>"
        f"<fieldset class=valg><legend>Periode</legend>{''.join(valg)}</fieldset>"
        f"<button type=button class=ingen data-pid={pid}>Ingen ændring</button></section>"
    )


JS = r"""
(function () {
  var META = JSON.parse(document.getElementById("meta").textContent);
  var NOEGLE = "godser471-fase2b:" + META.noegle;
  var kort = Array.prototype.slice.call(document.querySelectorAll("section.kort"));
  var aktiv = -1;
  function q(s) { return document.querySelector(s); }
  function radio(k, v) {
    var l = k.querySelectorAll("input[name='p-" + k.id + "']");
    for (var i = 0; i < l.length; i++) { if (l[i].value === v) return l[i]; }
    return null;
  }
  function vaerdi(k) {
    var p = k.querySelector("input[name='p-" + k.id + "']:checked");
    if (!p) return null;
    var per;
    if (p.value === "eget") { per = k.querySelector("input.eget").value.trim(); if (!per) return null; }
    else if (p.value === "uændret") per = "uændret";
    else per = p.getAttribute("data-periode");
    return { periode: per, rolle: "uændret" };
  }
  function svar() {
    var s = {};
    kort.forEach(function (k) { var v = vaerdi(k); if (v) s[k.id] = v; });
    return s;
  }
  function saet(k, v) {
    var fs = radio(k, "forslag"), p = null;
    if (v.periode === "uændret") p = radio(k, "uændret");
    else if (fs && fs.getAttribute("data-periode") === v.periode) p = fs;
    else { p = radio(k, "eget"); if (p) k.querySelector("input.eget").value = v.periode; }
    if (p) p.checked = true;
  }
  function gem() {
    try { window.localStorage.setItem(NOEGLE, JSON.stringify(svar())); q("#gemt").textContent = "Gemt i browseren"; }
    catch (e) { q("#gemt").textContent = "Kunne ikke gemme i browseren — brug Gem svar"; }
  }
  function gendan() {
    var s = {};
    try { s = JSON.parse(window.localStorage.getItem(NOEGLE) || "{}") || {}; } catch (e) { s = {}; }
    kort.forEach(function (k) { if (s[k.id]) saet(k, s[k.id]); });
  }
  function filtrer() {
    var f = q("input[name=filter]:checked").value, t = q("#soeg").value.toLowerCase();
    kort.forEach(function (k) {
      var vis = (f === "alle" || k.getAttribute("data-kat") === f) &&
                (!t || k.textContent.toLowerCase().indexOf(t) >= 0);
      k.classList.toggle("skjult", !vis);
    });
  }
  function opdater() {
    var ialt = kort.length, besv = 0, skal = 0, skalBesv = 0;
    kort.forEach(function (k) {
      var ok = vaerdi(k) !== null;
      if (ok) besv++;
      if (k.getAttribute("data-kat") === "skal") { skal++; if (ok) skalBesv++; }
      k.classList.toggle("besvaret", ok); k.classList.toggle("mangler", !ok);
    });
    q(".bar i").style.width = (ialt ? Math.round(100 * besv / ialt) : 100) + "%";
    q("#taeller").textContent = besv + "/" + ialt + " besvaret · skal afgøres: " + skalBesv + "/" + skal;
  }
  function eksport() {
    var mangler = kort.filter(function (k) { return vaerdi(k) === null; }).length;
    q("#gemt").textContent = mangler ? mangler + " kort mangler svar — fletningen afviser dem" : "Alle kort er besvaret";
    return JSON.stringify({ version: 1, kilde_hash: META.kilde_hash, plan_forslag_sha256: META.plan_sha,
                            svar: svar() }, null, 1);
  }
  function synlige() { return kort.filter(function (k) { return !k.classList.contains("skjult"); }); }
  function gaaTil(k) {
    kort.forEach(function (x) { x.classList.remove("aktiv"); });
    if (!k) return;
    k.classList.add("aktiv"); aktiv = kort.indexOf(k);
    k.scrollIntoView({ block: "start", behavior: "smooth" });
  }
  function flyt(trin) {
    var l = synlige(); if (!l.length) return;
    var i = l.indexOf(kort[aktiv]);
    gaaTil(l[Math.max(0, Math.min(l.length - 1, i < 0 ? 0 : i + trin))]);
  }
  function naeste() {
    var l = synlige(); if (!l.length) return;
    var i = l.indexOf(kort[aktiv]);
    for (var n = 1; n <= l.length; n++) {
      var k = l[(i + n + l.length) % l.length];
      if (vaerdi(k) === null) { gaaTil(k); return; }
    }
    q("#gemt").textContent = "Ingen ubesvarede kort i visningen";
  }
  document.addEventListener("change", function (e) {
    var t = e.target;
    if (t.name === "filter") { filtrer(); return; }
    var k = t.closest && t.closest("section.kort");
    if (!k) return;
    if (t.value === "eget") k.querySelector("input.eget").focus();
    opdater(); gem();
  });
  document.addEventListener("input", function (e) {
    var t = e.target;
    if (t.id === "soeg") { filtrer(); return; }
    if (t.classList && t.classList.contains("eget")) {
      var k = t.closest("section.kort"), r = radio(k, "eget");
      if (r) r.checked = true;
      opdater(); gem();
    }
  });
  document.addEventListener("click", function (e) {
    var t = e.target;
    if (t.classList && t.classList.contains("ingen")) {
      var k = document.getElementById(t.getAttribute("data-pid"));
      saet(k, { periode: "uændret" }); opdater(); gem();
    }
  });
  document.addEventListener("keydown", function (e) {
    var t = e.target;
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    if (t && (t.tagName === "TEXTAREA" || (t.tagName === "INPUT" && (t.type === "text" || t.type === "search")))) return;
    if (e.key === "n") { naeste(); e.preventDefault(); }
    else if (e.key === "j") { flyt(1); e.preventDefault(); }
    else if (e.key === "k") { flyt(-1); e.preventDefault(); }
  });
  q("#naeste").addEventListener("click", naeste);
  q("#gem").addEventListener("click", function () {
    var blob = new Blob([eksport()], { type: "application/json" });
    var a = document.createElement("a");
    a.href = URL.createObjectURL(blob); a.download = "471-fase2b-svar.json";
    document.body.appendChild(a); a.click(); document.body.removeChild(a);
  });
  q("#kopier").addEventListener("click", function () {
    var tekst = eksport(), boks = q("#kopiboks");
    function reserve() {
      boks.style.display = "block"; boks.value = tekst; boks.select();
      try { document.execCommand("copy"); q("#gemt").textContent = "Kopieret"; }
      catch (e) { q("#gemt").textContent = "Markér teksten i feltet og kopiér selv"; }
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(tekst).then(function () { q("#gemt").textContent = "Kopieret"; }, reserve);
    } else { reserve(); }
  });
  gendan(); filtrer(); opdater();
})();
"""


def render_html(plan: dict, sha: str, visning: dict) -> str:
    """Arket. `visning` er overskrifterne fra byg_plan (kun i hukommelsen, aldrig i planen). Autosave-nøglen binder
    data (kilde_hash) og forslaget (sha)."""
    kh = plan["kilde_hash"]
    noegle = hashlib.sha256((json.dumps(kh, sort_keys=True) + sha).encode("utf-8")).hexdigest()[:16]
    meta = json.dumps({"kilde_hash": kh, "plan_sha": sha, "noegle": noegle}, ensure_ascii=False).replace("</", "<\\/")
    o = plan["optaelling"]
    poster = sorted(plan["poster"].items(),
                    key=lambda kv: ({"skal": 0, "forslag": 1, "enkle": 2}[kv[1]["kategori"]], kv[1]["art"] != "B",
                                    kv[1]["relation"]))
    pk = o["a_pr_kategori"]
    dele = [
        "<!doctype html><html lang=da><head><meta charset=utf-8>"
        "<meta name=viewport content='width=device-width,initial-scale=1'><title>Godser fase 2b</title>"
        f"<style>{_forslag.CSS}{CSS_EKSTRA}</style></head><body>",
        f"<script type=application/json id=meta>{meta}</script>",
        "<header class=top><div class=indre><strong>Godser #471 fase 2b</strong>"
        "<div class=bar><i></i></div><span id=taeller></span>"
        "<button id=naeste class=primaer title='Tast n'>Næste ubesvarede</button>"
        "<button id=gem>Gem svar</button><button id=kopier>Kopiér svar</button>"
        "<span id=gemt class=muted></span></div>"
        "<div class='indre filtre'><span class=muted>Vis:</span>"
        "<label><input type=radio name=filter value=skal checked> Skal afgøres</label>"
        "<label><input type=radio name=filter value=forslag> Forslag</label>"
        "<label><input type=radio name=filter value=enkle> Enkle</label>"
        "<label><input type=radio name=filter value=alle> Alle</label>"
        "<input type=search id=soeg placeholder='Søg gods eller R-nummer' aria-label=Søg></div></header><main>",
        "<h1>Ejerforholdenes perioder: bogens overskrift og udledte perioder</h1>",
        "<div class=kort><b>Sådan gør du</b><ul>"
        "<li><b>A</b>-kort: et ejerforhold fra DAA 2018-20, hvor postens overskrift har en periode ved godset, som "
        "databasen mangler eller har anderledes. Forslaget er bogens periode, ordret. Rollen ændres ikke.</li>"
        "<li><b>B</b>-kort: en levende ejer uden periode (navnet vises ikke). Forslaget er "
        "»&lt;år&gt;– (udledt af forgængerens død)« ud fra forgængerens dødsår. Det er aldrig valgt på forhånd: ejeren "
        "kan have overtaget før dødsfaldet. Den udledte periode tilskrives ikke DAA.</li>"
        "<li>Står der <span class=vaelg>Du skal vælge</span>, er intet valgt på forhånd. Står der "
        "<span class=forslag>Forslag</span> eller <span class=forslag>Enkel</span>, er et valg gjort, men du kan "
        "ændre det.</li>"
        "<li>»Egen periode« (kun A) skal være bogens ordlyd: den gemmes med DAA 2018-20 som kilde. Den skal have et "
        "årstal, og starten må ikke ligge efter slutningen.</li>"
        "<li>Dine valg gemmes i browseren, mens du arbejder. Når du er færdig: tryk <b>Gem svar</b> (henter "
        "<code>471-fase2b-svar.json</code>) eller <b>Kopiér svar</b>.</li>"
        "<li>Taster: <kbd>n</kbd> næste ubesvarede, <kbd>j</kbd>/<kbd>k</kbd> næste/forrige kort.</li>"
        "<li>Arket indeholder bogens tekst og må ikke deles eller lægges på nettet.</li></ul>"
        f"<p class=muted>{len(poster)} kort · A: skal afgøres {pk.get('skal', 0)} · forslag {pk.get('forslag', 0)} · "
        f"enkle {pk.get('enkle', 0)} · B: {o['b_raekker']} · {o['udelukket_andet']} forhold udeladt af hensyn til "
        f"persondata · kilde {_e(plan.get('kilde_db'))} · fase2b-md5 {_e(kh.get('fase2b'))} · "
        f"forslag-sha256 {_e(sha[:12])}…</p>"
        "<textarea id=kopiboks readonly aria-label='Svar til kopiering'></textarea></div>",
        *(_kort_html(pid, p, visning.get(pid)) for pid, p in poster),
        f"</main><script>{JS}</script></body></html>",
    ]
    return "\n".join(dele)


# ---------------------------------------------------------------- CLI

def _skriv(sti: Path, tekst: str) -> None:
    tmp = sti.with_name(sti.name + ".tmp")
    tmp.write_text(tekst, encoding="utf-8")
    tmp.replace(sti)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--db", help="prod-kopi (læses kun)")
    ap.add_argument("--ark", help="HTML-arkets sti, uden for repo'et")
    ap.add_argument("--plan", default=str(STANDARD_PLAN),
                    help="plan_fase2b.forslag.json (skrives ved generering, læses ved --flet)")
    ap.add_argument("--flet", help="svarfil fra arket: flet til den endelige plan")
    ap.add_argument("--plan-ud", help="den endelige plan (plan_fase2b.json) ved --flet")
    ap.add_argument("--runbook", help="den endelige plan: skriv SQL-runbooket (og prøven) til --ud")
    ap.add_argument("--ud", help="runbookets sti (.sql); prøven skrives ved siden af som <navn>-proeve.sql")
    ap.add_argument("--print-hash-sql", action="store_true", help="skriv SQL_KILDE_HASH_FASE2B (ren ASCII) på stdout")
    a = ap.parse_args(argv)
    if a.print_hash_sql:
        if not SQL_KILDE_HASH_FASE2B.isascii():
            print("FEJL: SQL_KILDE_HASH_FASE2B er ikke ren ASCII", file=sys.stderr)
            return 1
        sys.stdout.write(SQL_KILDE_HASH_FASE2B)
        return 0
    if a.runbook:
        if not a.ud:
            ap.error("--runbook kræver --ud")
        try:
            raa = Path(a.runbook).read_bytes()
            plan = json.loads(raa.decode("utf-8"))
        except (OSError, ValueError) as e:
            print(f"FEJL — intet skrevet. Kan ikke læse planen: {e}", file=sys.stderr)
            return 2
        sha = hashlib.sha256(raa).hexdigest()
        ud = Path(a.ud)
        try:
            tekst, proeve = runbook(plan, sha, False), runbook(plan, sha, True)
        except (SystemExit, ValueError, KeyError, TypeError) as e:
            print(f"FEJL — intet skrevet. {e}", file=sys.stderr)
            return 1
        _skriv(ud, tekst)
        _skriv(proeve_sti(ud), proeve)
        print(f"Skrev {ud} og {proeve_sti(ud)} ({len(plan['ret'])} rækker, plan sha256 {sha})")
        return 0
    if a.flet:
        if not a.plan_ud:
            ap.error("--flet kræver --plan-ud")
        ud = Path(a.plan_ud)
        if ud.resolve() in (Path(a.plan).resolve(), Path(a.flet).resolve()):
            print("FEJL — intet skrevet. --plan-ud må hverken være forslagsfilen eller svarfilen", file=sys.stderr)
            return 1
        try:
            raa = Path(a.plan).read_bytes()
            forslag_plan = json.loads(raa.decode("utf-8"))
            svar_raa = Path(a.flet).read_bytes()
            svar = json.loads(svar_raa.decode("utf-8"))
        except (OSError, ValueError) as e:
            print(f"FEJL — intet skrevet. Kan ikke læse filerne: {e}", file=sys.stderr)
            return 2
        try:
            plan = flet(forslag_plan, hashlib.sha256(raa).hexdigest(), svar, hashlib.sha256(svar_raa).hexdigest())
        except FletFejl as e:
            print(f"FEJL — intet skrevet. {e}", file=sys.stderr)
            return 1
        _skriv(ud, plan_tekst(plan))
        arter = {}
        for r in plan["ret"]:
            arter[r["art"]] = arter.get(r["art"], 0) + 1
        print(json.dumps({"ret": len(plan["ret"]), "pr_art": dict(sorted(arter.items()))}, ensure_ascii=False))
        print(f"Skrev {ud} (sha256 {hashlib.sha256(ud.read_bytes()).hexdigest()})")
        return 0
    if not a.db or not a.ark:
        ap.error("--db og --ark er påkrævet (eller --flet / --runbook)")
    ark = tjek_ark_sti(Path(a.ark))
    data, kilde_hash = hent_data(a.db)
    kilde_db = _psql(a.db, SQL_DB_NAVN)
    plan, visning = byg_plan(data, kilde_db, kilde_hash)
    tekst = plan_tekst(plan)
    Path(a.plan).write_text(tekst, encoding="utf-8")
    ark.parent.mkdir(parents=True, exist_ok=True)
    ark.write_text(render_html(plan, hashlib.sha256(tekst.encode("utf-8")).hexdigest(), visning), encoding="utf-8")
    print(json.dumps({"kilde_db": kilde_db, "kilde_hash": kilde_hash, **plan["optaelling"]}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
