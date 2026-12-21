#!/usr/bin/env python3
"""Forslagsark og plan for godsernes ejerforhold, fase 2 (#471): rolle og periode fra bogens parentes.

Læser person → gods-forholdene fra en prod-kopi (kun læsning) og skriver

* et interaktivt HTML-ark til projektejeren (UDEN FOR repo'et), ét kort pr. forhold, hvis valgte påstands citation har
  en parentes: bogens tekst med udgave og side, den nuværende rolle og periode, forslaget med begrundelse og
  biografisætningen, og
* `plan_fase2.forslag.json` med kortenes data (ingen narrativ-prosa: biografien er kun id, udgave, side og sha256)
  og listen over forhold, hvis erhvervelsesmåde nulstilles. `kilde_hash.fase2` (SQL_KILDE_HASH_FASE2) binder de viste
  rækker; R-scriptet genberegner den.

`--flet <svar.json>` gør projektejerens svar til `plan_fase2.json` (fail-closed), som `R/godser-fase2.R` kører
gennem `red_nulstil_erhvervelsesmaade` og `red_ret_ejerforhold`.

Persondata (invariant 8), fail-closed: `person` læses kun gennem porten `_SQL_SYNLIGE` (i SQL_RAEKKER og
SQL_KILDE_HASH_FASE2), og kun til at udvælge forhold, hvis person er `levende IS FALSE`, `privat IS FALSE`, ikke
`staged` og ikke i en skjult `samme_som`-gruppe. Andre forhold tælles kun:
hverken navn, citat eller narrativ læses for dem. Biografisætningen kommer kun fra narrativer i personens egen
`samme_som`-gruppe, der er ikke-private og publicerede (`person_daa_narrative_publication_allowed`, samme port som
anon-læsningen af `narrative`), og kun når intet medlem af gruppen er staged (`_SQL_GRUPPE_UDEN_STAGED`, det eneste
andet opslag i `person`, og det læser kun `staged`). Værktøjet læser aldrig personnavne.

Brug:
    python3 -I tools/godser-471/fase2.py --db <prod-kopi> --ark <sti uden for repo>/471-fase2-ark.html \
        --plan tools/godser-471/plan_fase2.forslag.json
    python3 -I tools/godser-471/fase2.py --flet <svar.json> --plan-ud tools/godser-471/plan_fase2.json
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import re
import subprocess
import sys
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


_forslag = _indlaes("forslag")
_regler = _indlaes("fase2_regler")

_psql = _forslag._psql
_e = _forslag._e
plan_tekst = _forslag.plan_tekst
plan_sha = _forslag.plan_sha


def hovedcheckout() -> Path:
    """Hovedcheckout'ens rod (forælder til `git rev-parse --git-common-dir`), også når værktøjet køres fra en
    worktree. Kan den ikke findes, skrives intet (fail-closed)."""
    k = subprocess.run(["git", "-C", str(HER), "rev-parse", "--path-format=absolute", "--git-common-dir"],
                       capture_output=True, text=True)
    if k.returncode != 0 or not k.stdout.strip():
        raise SystemExit("kan ikke finde repo'ets hovedcheckout (git rev-parse --git-common-dir); intet skrevet")
    return Path(k.stdout.strip()).resolve().parent


def tjek_ark_sti(sti: Path) -> Path:
    """Arket (bogens tekst) må hverken ligge i denne checkout eller i hovedcheckout'en."""
    s = _forslag.tjek_ark_sti(sti)
    h = hovedcheckout()
    if s == h or h in s.parents:
        raise SystemExit(f"arket må ikke ligge i repo'ets hovedcheckout ({h}); vælg en sti udenfor")
    return s

STANDARD_PLAN = HER / "plan_fase2.forslag.json"
ROLLER = ("ejer", "medejer", "panthaver", "forpagter", "lejer")
IKKE_BESIDDELSE = ("forpagter", "lejer")
UAENDRET = "uændret"


class FletFejl(Exception):
    def __init__(self, fejl: list):
        self.fejl = fejl
        super().__init__("svarene kan ikke flettes:\n- " + "\n- ".join(fejl))


# ---------------------------------------------------------------- SQL (kun læsning)

# kilde_hash: fase 1's to udtryk uændret (estate, relation), så prod-sammenligningen virker som i fase 1, plus
# `fase2` (SQL_KILDE_HASH_FASE2), der binder præcis det, projektejeren godkender.
SQL_HASH_ESTATE = _forslag.SQL_HASH_ESTATE
SQL_HASH_RELATION = _forslag.SQL_HASH_RELATION

_ROLLE_LISTE = "(" + ",".join(f"'{r}'" for r in ROLLER) + ")"
_GODS = f"r.subjekt_type = 'person' AND r.objekt_type = 'estate' AND r.rolle IN {_ROLLE_LISTE}"

# Forhold, hvis person ikke klart kan vises: kun et antal (ingen citation, intet narrativ, intet navn).
_SQL_UDELUKKET = "(SELECT count(*) FROM alle a WHERE NOT EXISTS (SELECT 1 FROM synlige v WHERE v.rid = a.id))"

_SQL_ALLE = f"""alle AS (
  SELECT r.id, r.subjekt_id
    FROM relation r JOIN estate e ON e.id = r.objekt_id
   WHERE {_GODS} AND e.slags IS DISTINCT FROM 'ikke_gods'
)"""

# Porten: det ENESTE opslag i person, der udvælger forhold (bruges af SQL_RAEKKER og SQL_KILDE_HASH_FASE2; ud over den
# læser kun biografiens staged-vagt _SQL_GRUPPE_UDEN_STAGED `staged`). Fail-closed på NULL, privat,
# staged (skjult for anon og ikke kurateret) og skjult samme_som-gruppe. Person-id'et forlader aldrig forespørgslen.
_SQL_SYNLIGE = """synlige AS (
  SELECT a.id AS rid, a.subjekt_id AS pid
    FROM alle a JOIN person p ON p.id = a.subjekt_id
   WHERE p.levende IS FALSE AND p.privat IS FALSE AND NOT coalesce(p.staged, false)
     AND NOT public.person_gruppe_skjult(p.id)
)"""

# Biografien hentes kun, når INGEN i personens samme_som-gruppe er staged (porten tester kun personen selv, og
# person_gruppe_skjult tester ikke staged). Fail-closed: et medlem uden person-række eller med staged NULL lukker også.
# Læser kun `staged`; intet fra person forlader forespørgslen.
_SQL_GRUPPE_UDEN_STAGED = """NOT EXISTS (SELECT 1 FROM gruppe g2 LEFT JOIN person q ON q.id = g2.pid
                     WHERE g2.rid = r.id AND (q.id IS NULL OR q.staged IS NOT FALSE))"""

# Gruppen (samme_som, begge retninger, kæder) sås kun fra `synlige`, og narrativerne hentes kun for gruppens medlemmer.
SQL_RAEKKER = f"""
WITH RECURSIVE
{_SQL_ALLE},
{_SQL_SYNLIGE},
gruppe(rid, pid) AS (
  SELECT v.rid, v.pid FROM synlige v
  UNION
  SELECT g.rid, m.pid FROM gruppe g CROSS JOIN LATERAL (
    SELECT s.objekt_id FROM relation s
     WHERE s.rolle = 'samme_som' AND s.subjekt_type = 'person' AND s.objekt_type = 'person' AND s.subjekt_id = g.pid
    UNION ALL
    SELECT s.subjekt_id FROM relation s
     WHERE s.rolle = 'samme_som' AND s.subjekt_type = 'person' AND s.objekt_type = 'person' AND s.objekt_id = g.pid
  ) m(pid)
)
SELECT json_build_object(
  'gods_relationer', (SELECT count(*) FROM alle),
  'ikke_gods', (SELECT count(*) FROM relation r JOIN estate e ON e.id = r.objekt_id
                 WHERE {_GODS} AND e.slags = 'ikke_gods'),
  'udelukket', {_SQL_UDELUKKET},
  'raekker', (
    SELECT coalesce(json_agg(json_build_object(
             'rid', r.id, 'estate_id', e.id, 'estate', e.navn, 'rolle', r.rolle, 'periode', r.periode_raw,
             'afklaret', k.id IS NOT NULL, 'valgt', k.valgt_assertion_id,
             'citationer', (SELECT count(*) FROM citation c WHERE c.assertion_id = k.valgt_assertion_id),
             'citat', c1.citat_tekst, 'side', c1.side, 'source_id', c1.source_id,
             'udgave', coalesce(s.udgave, s.titel),
             'haendelser', (SELECT count(*) FROM haendelse h WHERE h.relation_id = r.id),
             'narrativer', CASE WHEN position('(' IN coalesce(c1.citat_tekst, '')) > 0 THEN (
                 SELECT coalesce(json_agg(json_build_object('id', n.id, 'source_id', n.source_id,
                          'udgave', coalesce(ns.udgave, ns.titel), 'side', n.side, 'tekst', n.tekst)
                          ORDER BY n.id), '[]')
                   FROM gruppe g
                   JOIN narrative n ON n.subjekt_type = 'person' AND n.subjekt_id = g.pid
                   LEFT JOIN source ns ON ns.id = n.source_id
                  WHERE g.rid = r.id AND n.privat IS FALSE
                    AND public.person_daa_narrative_publication_allowed(n.id)
                    AND {_SQL_GRUPPE_UDEN_STAGED}
               ) ELSE '[]' END
           ) ORDER BY r.id), '[]')
      FROM synlige v
      JOIN relation r ON r.id = v.rid
      JOIN estate e ON e.id = r.objekt_id
      LEFT JOIN conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
      LEFT JOIN LATERAL (SELECT c.citat_tekst, c.side, c.source_id FROM citation c
                          WHERE c.assertion_id = k.valgt_assertion_id ORDER BY c.id LIMIT 1) c1 ON true
      LEFT JOIN source s ON s.id = c1.source_id
  )
)
"""

# Alle gods-forhold med en erhvervelsesmåde (også dem uden for arket og på ikke_gods): kun id'er og måden, ingen person.
SQL_NULSTIL = f"""
SELECT coalesce(json_agg(json_build_object('id', r.id, 'erhverv', r.erhvervelsesmaade) ORDER BY r.id), '[]')
  FROM relation r
 WHERE {_GODS} AND r.erhvervelsesmaade IS NOT NULL
"""

# kilde_hash.fase2 — KONTRAKT med R/godser-fase2.R, der genberegner præcis denne værdi mod basen før kørslen. md5 over
# (1) arkets rækker i id-orden: relation, valgt påstand, citattekst, rolle, periode_raw (NULL_MARKOER for NULL) og
# antal hændelser, adskilt af '|' og '#', og (2) efter '##' alle forhold i nulstil_erhverv i id-orden med deres
# erhvervelsesmåde. Rækkerne er netop dem, der bliver kort: porten, afklaret konklusion, præcis én citation og en
# parentes i den. fase2_hash_tekst() er Python-spejlet; hent_data stopper, hvis de to er uenige.
# Én kilde: R holder ingen kopi af udtrykket, men henter det med `python3 -I tools/godser-471/fase2.py --print-hash-sql`.
# Udtrykket er ren ASCII (testet), så ingen tegnkodning på vejen Python → R → server kan ændre md5'en lydløst.
NULL_MARKOER = "<NULL>"
SQL_KILDE_HASH_FASE2 = f"""
WITH {_SQL_ALLE},
{_SQL_SYNLIGE},
raekker AS (
  SELECT r.id, k.valgt_assertion_id AS valgt, c1.citat_tekst, r.rolle, r.periode_raw,
         (SELECT count(*) FROM haendelse h WHERE h.relation_id = r.id) AS haendelser
    FROM synlige v
    JOIN relation r ON r.id = v.rid
    JOIN conclusion k ON k.target_type = 'relation' AND k.target_id = r.id AND k.status = 'afklaret'
    JOIN LATERAL (SELECT c.citat_tekst FROM citation c
                   WHERE c.assertion_id = k.valgt_assertion_id ORDER BY c.id LIMIT 1) c1 ON true
   WHERE (SELECT count(*) FROM citation c WHERE c.assertion_id = k.valgt_assertion_id) = 1
     AND position('(' IN c1.citat_tekst) > 0
),
nulstil AS (
  SELECT r.id, r.erhvervelsesmaade FROM relation r WHERE {_GODS} AND r.erhvervelsesmaade IS NOT NULL
)
SELECT md5(coalesce((SELECT string_agg(id || '|' || valgt || '|' || citat_tekst || '|' || rolle || '|' || coalesce(periode_raw, '{NULL_MARKOER}') || '|' || haendelser, '#' ORDER BY id) FROM raekker), '') || '##' || coalesce((SELECT string_agg(id || '|' || erhvervelsesmaade, '#' ORDER BY id) FROM nulstil), ''))
"""


def _er_kort(r: dict) -> bool:
    """Rækken bliver et kort (samme udvælgelse som `raekker` i SQL_KILDE_HASH_FASE2)."""
    return bool(r.get("afklaret") and r.get("citationer") == 1 and r.get("citat")
                and _regler.parenteser(r["citat"]))


def fase2_hash_tekst(data: dict) -> str:
    """Python-spejlet af teksten, SQL_KILDE_HASH_FASE2 hasher."""
    a = "#".join(f"{r['rid']}|{r['valgt']}|{r['citat']}|{r['rolle']}|"
                 f"{NULL_MARKOER if r.get('periode') is None else r['periode']}|{r['haendelser']}"
                 for r in sorted(data["raekker"], key=lambda x: x["rid"]) if _er_kort(r))
    b = "#".join(f"{n['id']}|{n['erhverv']}" for n in sorted(data["nulstil"], key=lambda x: x["id"]))
    return f"{a}##{b}"


def fase2_hash(data: dict) -> str:
    return hashlib.md5(fase2_hash_tekst(data).encode("utf-8")).hexdigest()


def hent_data(db: str) -> tuple[dict, dict]:
    if _psql(db, "show transaction_read_only") != "on":
        raise SystemExit("forbindelsen er ikke skrivebeskyttet (transaction_read_only er ikke on)")
    kilde_hash = {"estate": _psql(db, SQL_HASH_ESTATE), "relation": _psql(db, SQL_HASH_RELATION)}
    data = json.loads(_psql(db, SQL_RAEKKER))
    data["nulstil"] = json.loads(_psql(db, SQL_NULSTIL))
    fase2 = _psql(db, SQL_KILDE_HASH_FASE2)
    if fase2 != fase2_hash(data):
        raise SystemExit("kilde_hash.fase2 fra basen passer ikke med de læste rækker (basen ændret under læsningen, "
                         "eller SQL og Python er uenige); intet skrevet")
    kilde_hash["fase2"] = fase2
    return data, kilde_hash


# ---------------------------------------------------------------- forslaget pr. række

def vurder(citat: str, nuvaerende_periode: str | None) -> dict:
    """Forslag og kategori for ét citat (mindst én parentes).

    Kategorier: »forslag« (entydig regel, forvalgt), »enkle« (intet årstal/har periode og intet ejerformsord:
    »ingen ændring« forvalgt) og »skal« (intet forvalg). Flere parenteser er altid »skal« (spec afsnit 2).
    """
    ps = _regler.parenteser(citat)
    fp = [_regler.foreslaa_periode(p, nuvaerende_periode) for p in ps]
    fr = [_regler.foreslaa_rolle(p) for p in ps]
    if len(ps) > 1:
        perioder = [f.periode for f in fp if f.periode]
        roller = [f.periode for f in fr if f.periode]
        led = "; ".join(f"({p}) periode: {a.grund}, rolle: {b.grund}" for p, a, b in zip(ps, fp, fr))
        return {"forslag_periode": perioder[0] if len(perioder) == 1 else None,
                "forslag_rolle": roller[0] if len(set(roller)) == 1 else None,
                "forvalg": False, "kategori": "skal", "grund_periode": "flere parenteser",
                "grund_rolle": "flere parenteser", "grund": f"flere parenteser ({len(ps)}) — vælg selv: {led}"}
    p, r = fp[0], fr[0]
    # Et ejerformsord uden for parentesen (»…), sammen med broderen Ove«) afgøres heller aldrig automatisk (spec §3).
    udenfor = citat
    for q in ps:
        udenfor = udenfor.replace(f"({q})", " ")
    if r.periode is None:
        ru = _regler.foreslaa_rolle(udenfor)
        if ru.periode is not None:
            r = _regler.Forslag(ru.periode, False, f"{ru.grund} (uden for parentesen)")
    intet = p.periode is None and p.grund in ("intet årstal", "har allerede periode")
    if r.periode is None and intet:
        kategori = "enkle"
    elif (r.periode is None or r.forvalg) and p.forvalg:
        kategori = "forslag"
    else:
        kategori = "skal"
    return {"forslag_periode": p.periode, "forslag_rolle": r.periode, "forvalg": kategori != "skal",
            "kategori": kategori, "grund_periode": p.grund, "grund_rolle": r.grund,
            "grund": f"periode: {p.grund}; rolle: {r.grund}"}


_GRAENSE = re.compile(r"(?<=[.!?])\s+(?=[A-ZÆØÅÄÖÜ])")
_FOER_PUNKTUM = re.compile(r"(\w+)\.$")
# Forkortelser, hvorefter et punktum ikke slutter sætningen (ud over 1-2 bogstaver og dagstal som »12.«).
_FORKORT = {"nr", "kr", "st", "sct", "hr", "fr", "frk", "dr", "ca", "jf", "kapt", "cand", "stud", "jur", "theol",
            "phil", "med", "mag", "gen", "obl", "kmh", "kmj", "ritm", "pr", "bl", "smst", "sst", "dvs", "sml"}
_AAR = re.compile(r"(?<!\d)1\d{3}(?!\d)")
MAKS_SAETNING = 400
VINDUE = 160


def _er_slut(tekst: str, m: re.Match) -> bool:
    f = _FOER_PUNKTUM.search(tekst, 0, m.start())
    if not f:
        return True
    ord_ = f.group(1)
    if ord_.isdigit():
        return len(ord_) > 2
    return not (len(ord_) <= 2 or ord_.lower() in _FORKORT)


def _vindue(tekst: str, start: int, slut: int) -> str:
    lo, hi = max(0, start - VINDUE), min(len(tekst), slut + VINDUE)
    return ("…" if lo > 0 else "") + tekst[lo:hi].strip() + ("…" if hi < len(tekst) else "")


def _saetning(tekst: str, start: int, slut: int) -> str:
    a, b = 0, len(tekst)
    for m in _GRAENSE.finditer(tekst):
        if not _er_slut(tekst, m):
            continue
        if m.end() <= start:
            a = m.end()
        elif m.start() >= slut:
            b = m.start()
            break
    s = tekst[a:b].strip()
    return _vindue(tekst, start, slut) if len(s) > MAKS_SAETNING else s


def _naale(citat: str, estate: str | None) -> list:
    hoved = re.sub(r"^\s*til\s+", "", citat.split("(")[0], flags=re.IGNORECASE).strip(" ,;:.")
    ud = []
    for n in (hoved, (estate or "").strip()):
        if len(n) >= 3 and n.lower() not in (x.lower() for x in ud):
            ud.append(n)
    return ud


def find_biografi(citat: str, estate: str | None, source_id, narrativer: list) -> dict | None:
    """Sætningen i personens egne narrativer, der nævner godset (hele ord) — helst med et af parentesens årstal og fra
    samme udgave som citatet. Mangler sætningen årstallet, men står det tæt på navnet (en forkortelse kan have klippet
    sætningen), vises et tegnvindue med »…«. None, hvis godset ikke nævnes."""
    aar = set(_AAR.findall(" ".join(_regler.parenteser(citat))))
    naale = _naale(citat, estate)
    bedst, bedst_score = None, None
    for n in narrativer:
        tekst = n.get("tekst") or ""
        for i, naal in enumerate(naale):
            for m in re.finditer(rf"(?<!\w){re.escape(naal)}(?!\w)", tekst, re.IGNORECASE):
                s = _saetning(tekst, m.start(), m.end())
                if aar and not aar & set(_AAR.findall(s)):
                    w = _vindue(tekst, m.start(), m.end())
                    if aar & set(_AAR.findall(w)):
                        s = w
                score = (bool(aar & set(_AAR.findall(s))), n.get("source_id") == source_id, i == 0)
                if bedst_score is None or score > bedst_score:
                    bedst, bedst_score = {"tekst": s, "udgave": n.get("udgave"), "side": n.get("side"),
                                          "narrative_id": n.get("id")}, score
    return bedst


# Basens rene navn (current_database()). Planen committes i et offentligt repo: aldrig en URI/DSN med vært, bruger
# eller kodeord.
SQL_DB_NAVN = "SELECT current_database()"
_DB_NAVN = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.\-]*")


def tjek_db_navn(navn: str) -> str:
    if not isinstance(navn, str) or not _DB_NAVN.fullmatch(navn):
        raise SystemExit("kilde_db skal være basens rene navn (fx fra current_database()), aldrig en URI/DSN; "
                         "intet skrevet")
    return navn


def byg_plan(data: dict, kilde_db: str, kilde_hash: dict) -> tuple[dict, dict]:
    """(plan, visning). Planen (hashet og committet) rummer ingen narrativ-prosa: biografien er kun narrative_id,
    udgave, side og sha256 af den viste sætning. `visning` ({R-id: sætning}) bruges kun til arket (uden for repo'et).
    `kilde_db` er basens rene navn (tjek_db_navn)."""
    kilde_db = tjek_db_navn(kilde_db)
    poster, visning, uden_parentes, uden_kilde = {}, {}, 0, 0
    for r in data["raekker"]:
        if not r.get("afklaret") or r.get("citationer") != 1 or not r.get("citat"):
            uden_kilde += 1
            continue
        if not _er_kort(r):
            uden_parentes += 1
            continue
        nuv = {"rolle": r["rolle"], "periode": r.get("periode")}
        v = vurder(r["citat"], nuv["periode"])
        standard = None
        if v["forvalg"]:
            standard = {"periode": v["forslag_periode"] if v["forslag_periode"] else UAENDRET,
                        "rolle": v["forslag_rolle"] if v["forslag_rolle"] else UAENDRET}
        pid = f"R{r['rid']}"
        bio = find_biografi(r["citat"], r["estate"], r.get("source_id"), r.get("narrativer") or [])
        if bio:
            visning[pid] = bio["tekst"]
            bio = {"narrative_id": bio["narrative_id"], "udgave": bio["udgave"], "side": bio["side"],
                   "sha256": hashlib.sha256(bio["tekst"].encode("utf-8")).hexdigest()}
        poster[pid] = {
            "relation": r["rid"], "estate_id": r["estate_id"], "estate": r["estate"],
            "citat": r["citat"], "udgave": r.get("udgave"), "side": r.get("side"),
            "parenteser": _regler.parenteser(r["citat"]), "nuvaerende": nuv,
            "forslag_periode": v["forslag_periode"], "forslag_rolle": v["forslag_rolle"],
            "forvalg": v["forvalg"], "kategori": v["kategori"], "standard": standard,
            "grund": v["grund"], "grund_periode": v["grund_periode"], "grund_rolle": v["grund_rolle"],
            "biografi": bio,
            "haendelser": r.get("haendelser", 0),
        }

    def tael(felt):
        ud = {}
        for p in poster.values():
            k = p[felt] if p[felt] is not None else "—"
            ud[k] = ud.get(k, 0) + 1
        return dict(sorted(ud.items()))

    optaelling = {
        "gods_relationer": data["gods_relationer"], "ikke_gods": data["ikke_gods"],
        "udelukket_personfilter": data["udelukket"], "uden_entydig_kilde": uden_kilde,
        "uden_parentes": uden_parentes, "raekker": len(poster),
        "pr_kategori": tael("kategori"), "pr_grund_periode": tael("grund_periode"),
        "pr_forslag_rolle": tael("forslag_rolle"),
        "med_biografi": sum(1 for p in poster.values() if p["biografi"]),
        "med_haendelse": sum(1 for p in poster.values() if p["haendelser"]),
        "nulstil_erhverv": len(data["nulstil"]),
    }
    return ({"version": 1, "kilde_db": kilde_db, "kilde_hash": kilde_hash, "optaelling": optaelling,
             "nulstil_erhverv": [n["id"] for n in sorted(data["nulstil"], key=lambda x: x["id"])],
             "poster": poster}, visning)


# ---------------------------------------------------------------- svar → plan (fail-closed)

_D = "[-–—−]"
_SPAEND = re.compile(rf"(\d{{4}})\s*{_D}\s*(\d{{2}}|\d{{4}})")


def periode_fejl(s: str) -> str | None:
    """Som red_ret_ejerforhold (årstal krævet, A–B med A ≤ B), men også med Unicode-minus."""
    if not re.search(r"\d{3,4}", s):
        return "har intet årstal"
    m = _SPAEND.fullmatch(s)
    if m:
        a, b = int(m.group(1)), m.group(2)
        slut = (a // 100) * 100 + int(b) if len(b) == 2 else int(b)
        if a > slut:
            return "slutter før den starter"
    return None


def flet(forslag_plan: dict, forslag_sha: str, svar: dict, svar_sha: str) -> dict:
    """plan_fase2.forslag.json + svar → plan_fase2.json. Kaster FletFejl ved enhver uklarhed."""
    if not isinstance(svar, dict) or set(svar) != {"version", "kilde_hash", "plan_forslag_sha256", "svar"}:
        raise FletFejl(["svarfilen skal have præcis nøglerne version, kilde_hash, plan_forslag_sha256 og svar"])
    poster = forslag_plan.get("poster")
    if forslag_plan.get("version") != 1 or not isinstance(poster, dict):
        raise FletFejl(["forslagsfilen er ikke en fase 2-forslagsplan (version 1 med poster)"])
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

    ret, haendelse = [], []
    for pid, post in sorted(poster.items(), key=lambda kv: kv[1]["relation"]):
        if pid in s_:
            v = s_[pid]  # et udtrykkeligt null er et fejlformet svar, ikke »intet svar«
        else:
            if not post["forvalg"]:
                fejl.append(f"{pid}: mangler svar (ingen forvalg)")
                continue
            v = post["standard"]
        if not isinstance(v, dict) or set(v) != {"periode", "rolle"}:
            fejl.append(f"{pid}: svaret skal være {{periode, rolle}}")
            continue
        rolle, per = v["rolle"], v["periode"]
        if rolle != UAENDRET and rolle not in ROLLER:
            fejl.append(f"{pid}: ukendt rolle {rolle!r} (mulige: {', '.join(ROLLER)} eller {UAENDRET})")
            continue
        if per is not None and not isinstance(per, str):
            fejl.append(f"{pid}: perioden skal være tekst, null eller »{UAENDRET}«")
            continue
        nuv_rolle = post["nuvaerende"]["rolle"]
        nuv_per = (post["nuvaerende"]["periode"] or "").strip() or None
        if per == UAENDRET:
            ny_per, egen = nuv_per, False
        elif per is None:
            ny_per, egen = None, True
        else:
            ny_per, egen = per.strip(), True
            if not ny_per:
                fejl.append(f"{pid}: tom periode — brug null for ingen periode")
                continue
        ny_rolle = nuv_rolle if rolle == UAENDRET else rolle
        if (ny_rolle, ny_per) == (nuv_rolle, nuv_per):
            continue
        if ny_per is not None:
            f = periode_fejl(ny_per)
            if f:
                fejl.append(f"{pid}: perioden »{ny_per}« {f}" + ("" if egen else
                            " (den nuværende periode; vælg en periode eller null)"))
                continue
        if ny_rolle in IKKE_BESIDDELSE and post.get("haendelser"):
            haendelse.append(f"{pid} ({post['haendelser']} hændelse(r), {ny_rolle})")
        ret.append({"relation": post["relation"], "rolle": ny_rolle, "periode": ny_per})
    if haendelse:
        fejl.append("hændelser peger på forhold, som svarene gør til forpagter/lejer (en ikke-besiddelse): "
                    + ", ".join(haendelse))
    if fejl:
        raise FletFejl(fejl)
    return {"version": 1, "kilde_db": forslag_plan.get("kilde_db"), "kilde_hash": forslag_plan["kilde_hash"],
            "grundlag": {"plan_forslag_sha256": forslag_sha, "svar_sha256": svar_sha},
            "nulstil_erhverv": list(forslag_plan["nulstil_erhverv"]), "ret": ret}


# ---------------------------------------------------------------- arket

CSS_EKSTRA = """
.citat{background:var(--chip);border-radius:8px;padding:6px 10px;margin:6px 0}
.bio{border-left:3px solid var(--line);padding-left:10px;margin:6px 0}
input.eget{width:12em;margin-left:6px}.valg-raekke{display:flex;flex-wrap:wrap;gap:0 18px}
.valg-raekke fieldset{flex:1 1 260px}button.ingen{margin-top:8px}
"""

KAT_ETIKET = {"skal": ("vaelg", "Du skal vælge"), "forslag": ("forslag", "Forslag"),
              "enkle": ("forslag", "Enkel: ingen ændring")}


def _kilde(udgave, side) -> str:
    dele = [_e(udgave) if udgave else "udgave ukendt"]
    if side:
        dele.append(f"s. {_e(side)}")
    return ", ".join(dele)


def _kort_html(pid: str, p: dict, bio_tekst: str | None) -> str:
    nuv = p["nuvaerende"]
    std = p["standard"] or {}
    klasse, etiket = KAT_ETIKET[p["kategori"]]

    def chk(felt, vaerdi):
        return " checked" if std and std.get(felt) == vaerdi else ""

    per_nu = f"»{_e(nuv['periode'])}«" if nuv["periode"] else "ingen"
    fp = p["forslag_periode"]
    if fp and periode_fejl(fp):
        fp = None  # forsvar i dybden: et forslag, --flet ville afvise, bliver hverken tekst eller radio
    forslag_txt = (f"periode »{_e(fp)}«" if fp else "ingen ny periode") + ", " + \
                  (f"rolle {_e(p['forslag_rolle'])}" if p["forslag_rolle"] else "rolle uændret")
    b = p["biografi"]
    bio = (f"<div class=bio><b>Biografien</b> ({_kilde(b['udgave'], b['side'])}): »{_e(bio_tekst)}«</div>"
           if b and bio_tekst
           else "<div class='bio muted'>Biografisætning: ikke fundet i personens egne publicerede narrativer.</div>")
    haend = (f"<div class=tvivl>{p['haendelser']} hændelse(r) peger på dette forhold: forpagter eller lejer "
             "afvises ved fletningen.</div>" if p["haendelser"] else "")
    per_valg = []
    if fp:
        per_valg.append(f"<label><input type=radio name=p-{pid} value=forslag data-periode=\"{_e(fp)}\""
                        f"{chk('periode', fp)}> <b>Forslag:</b> »{_e(fp)}«</label>")
    per_valg.append(f"<label><input type=radio name=p-{pid} value={UAENDRET}{chk('periode', UAENDRET)}> Uændret "
                    f"({per_nu})</label>")
    if nuv["periode"]:
        per_valg.append(f"<label><input type=radio name=p-{pid} value=null> Ingen periode (fjern {per_nu})</label>")
    per_valg.append(f"<label><input type=radio name=p-{pid} value=eget> Egen periode:"
                    f"<input type=text class=eget aria-label='Egen periode for {pid}' placeholder='fx 1712–38'>"
                    "</label>")
    rolle_valg = [f"<label><input type=radio name=r-{pid} value={UAENDRET}{chk('rolle', UAENDRET)}> Uændret "
                  f"({_e(nuv['rolle'])})</label>"]
    for r in ROLLER:
        mark = " <b>(forslag)</b>" if r == p["forslag_rolle"] else ""
        rolle_valg.append(f"<label><input type=radio name=r-{pid} value={r}{chk('rolle', r)}> {r}{mark}</label>")
    return (
        f"<section class='kort' id={pid} data-kat={p['kategori']} data-forvalg={int(p['forvalg'])}>"
        f"<h3><span class=nr>{pid}</span>{_e(p['estate'])} <span class={klasse}>{etiket}</span></h3>"
        f"<div class=citat><b>Bogens tekst</b> ({_kilde(p['udgave'], p['side'])}): {_e(p['citat'])}</div>"
        f"<p>Nu: rolle <b>{_e(nuv['rolle'])}</b>, periode <b>{per_nu}</b>.<br>"
        f"Forslag: {forslag_txt}. <span class=muted>Grund: {_e(p['grund'])}</span></p>"
        f"{bio}{haend}<div class=valg-raekke>"
        f"<fieldset class=valg><legend>Periode</legend>{''.join(per_valg)}</fieldset>"
        f"<fieldset class=valg><legend>Rolle</legend>{''.join(rolle_valg)}</fieldset></div>"
        f"<button type=button class=ingen data-pid={pid}>Ingen ændring</button></section>"
    )


JS = r"""
(function () {
  var META = JSON.parse(document.getElementById("meta").textContent);
  var NOEGLE = "godser471-fase2:" + META.noegle;
  var kort = Array.prototype.slice.call(document.querySelectorAll("section.kort"));
  var aktiv = -1;
  function q(s) { return document.querySelector(s); }
  function radio(k, navn, v) {
    var l = k.querySelectorAll("input[name='" + navn + k.id + "']");
    for (var i = 0; i < l.length; i++) { if (l[i].value === v) return l[i]; }
    return null;
  }
  function vaerdi(k) {
    var p = k.querySelector("input[name='p-" + k.id + "']:checked");
    var r = k.querySelector("input[name='r-" + k.id + "']:checked");
    if (!p || !r) return null;
    var per;
    if (p.value === "eget") { per = k.querySelector("input.eget").value.trim(); if (!per) return null; }
    else if (p.value === "null") per = null;
    else if (p.value === "uændret") per = "uændret";
    else per = p.getAttribute("data-periode");
    return { periode: per, rolle: r.value };
  }
  function svar() {
    var s = {};
    kort.forEach(function (k) { var v = vaerdi(k); if (v) s[k.id] = v; });
    return s;
  }
  function saet(k, v) {
    var fs = radio(k, "p-", "forslag");
    var p;
    if (v.periode === null) p = radio(k, "p-", "null") || radio(k, "p-", "uændret");
    else if (v.periode === "uændret") p = radio(k, "p-", "uændret");
    else if (fs && fs.getAttribute("data-periode") === v.periode) p = fs;
    else { p = radio(k, "p-", "eget"); k.querySelector("input.eget").value = v.periode; }
    if (p) p.checked = true;
    var r = radio(k, "r-", v.rolle);
    if (r) r.checked = true;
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
    if (t.value === "eget" && t.name.indexOf("p-") === 0) k.querySelector("input.eget").focus();
    opdater(); gem();
  });
  document.addEventListener("input", function (e) {
    var t = e.target;
    if (t.id === "soeg") { filtrer(); return; }
    if (t.classList && t.classList.contains("eget")) {
      var k = t.closest("section.kort"), r = radio(k, "p-", "eget");
      if (r) r.checked = true;
      opdater(); gem();
    }
  });
  document.addEventListener("click", function (e) {
    var t = e.target;
    if (t.classList && t.classList.contains("ingen")) {
      var k = document.getElementById(t.getAttribute("data-pid"));
      saet(k, { periode: "uændret", rolle: "uændret" }); opdater(); gem();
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
    a.href = URL.createObjectURL(blob); a.download = "471-fase2-svar.json";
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
    """Arket. `visning` er biografisætningerne fra byg_plan (kun i hukommelsen, aldrig i planen). Autosave-nøglen
    binder både data (kilde_hash) og forslaget (sha), så et nyt ark aldrig genbruger svar fra et ældre."""
    kh = plan["kilde_hash"]
    noegle = hashlib.sha256((json.dumps(kh, sort_keys=True) + sha).encode("utf-8")).hexdigest()[:16]
    meta = json.dumps({"kilde_hash": kh, "plan_sha": sha, "noegle": noegle}, ensure_ascii=False).replace("</", "<\\/")
    o = plan["optaelling"]
    poster = sorted(plan["poster"].items(), key=lambda kv: ({"skal": 0, "forslag": 1, "enkle": 2}[kv[1]["kategori"]],
                                                            kv[1]["relation"]))
    pk = o["pr_kategori"]
    dele = [
        "<!doctype html><html lang=da><head><meta charset=utf-8>"
        "<meta name=viewport content='width=device-width,initial-scale=1'><title>Godser fase 2</title>"
        f"<style>{_forslag.CSS}{CSS_EKSTRA}</style></head><body>",
        f"<script type=application/json id=meta>{meta}</script>",
        "<header class=top><div class=indre><strong>Godser #471 fase 2</strong>"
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
        "<h1>Ejerforholdene: rolle og periode</h1>",
        "<div class=kort><b>Sådan gør du</b><ul>"
        "<li>Hvert kort er ét ejerforhold, hvor bogens tekst har en parentes ved godsnavnet. Vælg en periode og en "
        "rolle. »Ingen ændring« lader forholdet stå, som det er.</li>"
        "<li>Står der <span class=vaelg>Du skal vælge</span>, er intet valgt på forhånd. Står der "
        "<span class=forslag>Forslag</span> eller <span class=forslag>Enkel</span>, er forslaget valgt, men du kan "
        "ændre det.</li>"
        "<li>Rollerne: ejer, medejer og panthaver er besiddelser; forpagter og lejer er ikke (de vises hverken på "
        "godssiden eller personsiden). »Bortpantet« betyder, at personen pantsatte godset — personen er stadig "
        "ejer.</li>"
        "<li>En egen periode skrives som bogen: »1712–38«, »1755–« (fra), »–1643« (til). Den skal have et årstal, "
        "og starten må ikke ligge efter slutningen. Ved et århundredeskifte skrives slutåret med fire cifre "
        "(»1798–1802«, ikke »1798–02«).</li>"
        "<li>Skifter du rollen på et forhold, hvis nuværende periode ikke har et årstal, skal du også vælge "
        "»Ingen periode« eller skrive en periode med årstal — ellers afvises svaret (både ved fletningen og i "
        "databasen).</li>"
        "<li>Dine valg gemmes i browseren, mens du arbejder. Når du er færdig: tryk <b>Gem svar</b> (henter "
        "<code>471-fase2-svar.json</code>) eller <b>Kopiér svar</b>.</li>"
        "<li>Taster: <kbd>n</kbd> næste ubesvarede, <kbd>j</kbd>/<kbd>k</kbd> næste/forrige kort.</li>"
        "<li>Arket indeholder bogens tekst og må ikke deles eller lægges på nettet.</li></ul>"
        f"<p class=muted>{o['raekker']} kort · skal afgøres {pk.get('skal', 0)} · forslag {pk.get('forslag', 0)} · "
        f"enkle {pk.get('enkle', 0)} · {o['udelukket_personfilter']} forhold udeladt af hensyn til persondata · "
        f"kilde {_e(plan.get('kilde_db'))} · estate-md5 {_e(kh.get('estate'))} · relation-md5 "
        f"{_e(kh.get('relation'))} · forslag-sha256 {_e(sha[:12])}…</p>"
        "<textarea id=kopiboks readonly aria-label='Svar til kopiering'></textarea></div>",
        *(_kort_html(pid, p, visning.get(pid)) for pid, p in poster),
        f"</main><script>{JS}</script></body></html>",
    ]
    return "\n".join(dele)


# ---------------------------------------------------------------- CLI

def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--db", help="prod-kopi (læses kun)")
    ap.add_argument("--ark", help="HTML-arkets sti, uden for repo'et")
    ap.add_argument("--plan", default=str(STANDARD_PLAN),
                    help="plan_fase2.forslag.json (skrives ved generering, læses ved --flet)")
    ap.add_argument("--flet", help="svarfil fra arket: flet til den endelige plan")
    ap.add_argument("--plan-ud", help="den endelige plan (plan_fase2.json) ved --flet")
    ap.add_argument("--print-hash-sql", action="store_true",
                    help="skriv SQL_KILDE_HASH_FASE2 (ren ASCII) på stdout; R/godser-fase2.R henter udtrykket herfra")
    a = ap.parse_args(argv)
    if a.print_hash_sql:
        if not SQL_KILDE_HASH_FASE2.isascii():
            print("FEJL: SQL_KILDE_HASH_FASE2 er ikke ren ASCII", file=sys.stderr)
            return 1
        sys.stdout.write(SQL_KILDE_HASH_FASE2)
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
        tmp = ud.with_name(ud.name + ".tmp")
        tmp.write_text(plan_tekst(plan), encoding="utf-8")
        tmp.replace(ud)
        roller = {}
        for r in plan["ret"]:
            roller[r["rolle"]] = roller.get(r["rolle"], 0) + 1
        print(json.dumps({"ret": len(plan["ret"]), "pr_rolle": dict(sorted(roller.items())),
                          "nulstil_erhverv": len(plan["nulstil_erhverv"])}, ensure_ascii=False))
        print(f"Skrev {ud} (sha256 {hashlib.sha256(ud.read_bytes()).hexdigest()})")
        return 0
    if not a.db or not a.ark:
        ap.error("--db og --ark er påkrævet (eller --flet)")
    ark = tjek_ark_sti(Path(a.ark))
    data, kilde_hash = hent_data(a.db)
    kilde_db = _psql(a.db, SQL_DB_NAVN)  # --db kan være en URI/DSN; planen får kun basens navn
    plan, visning = byg_plan(data, kilde_db, kilde_hash)
    tekst = plan_tekst(plan)
    Path(a.plan).write_text(tekst, encoding="utf-8")
    ark.parent.mkdir(parents=True, exist_ok=True)
    ark.write_text(render_html(plan, hashlib.sha256(tekst.encode("utf-8")).hexdigest(), visning),
                   encoding="utf-8")
    print(json.dumps({"kilde_db": kilde_db, "kilde_hash": kilde_hash, **plan["optaelling"]}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
