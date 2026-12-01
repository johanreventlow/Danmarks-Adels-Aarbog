#!/usr/bin/env python3
"""Måleværktøj for #409: 1939's datoers læste grænser (kun læsning; rollback-prøven ruller altid tilbage).

Beslutning: `docs/decisions.md` (»1939's datoer får deres læste grænser på samme påstand«). En senere ceremoni sætter
`date_min`, `date_max`, `date_qualifier` og `date_certainty` til `derive_date_info(date_raw)` på SAMME påstand; `date_raw`
og `calendar` røres aldrig. Usikre læsninger røres ikke.

Brug:
    python3 -I tools/dato-409/maal.py --db <lokal prod-kopi> --json <sti> --md <sti> [--uden-proeve]

Skriver kun på de to angivne stier (uden for repo'et). Navne og tekst for levende/private læses aldrig: alle rækker, der
hentes, er afdøde, ikke-private personers 1939-datotekst (publiceret).
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys
from datetime import date
from pathlib import Path

HER = Path(__file__).resolve().parent
REPO = HER.parent.parent
KILDE_1939 = 3
GAMLE_MANUELLE = [11760, 11864, 11874, 12016, 12027, 12071, 12143, 12276, 12870, 13093, 13343, 13522, 13677, 13710,
                  13929, 13972, 14088, 14449]
KLASSER = ("uaendret", "nye_graenser", "forfinelse", "kun_kvalifikator", "modstrid", "ikke_laest")
MASKINELLE = ("nye_graenser", "forfinelse", "kun_kvalifikator")
FAKTATYPER = ("fødsel", "død", "dåb", "begravelse", "vielse", "titel")  # allow-liste (ikke forældrefamilie)
NULL_MARKOER = "~NULL~"


def _indlaes_parser():
    sti = REPO / ".claude/skills/daa-extract/scripts/validate.py"
    spec = importlib.util.spec_from_file_location("daa_validate", sti)
    mod = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(sti.parent))
    try:
        spec.loader.exec_module(mod)
    finally:
        sys.path.pop(0)
    return mod.derive_date_info


# ---------------------------------------------------------------- klassifikation

def _indeni(ny_min, ny_max, g_min, g_max) -> bool:
    """Ny grænse ligger inden for den gamle; None = åben ende."""
    if g_min is not None and (ny_min is None or ny_min < g_min):
        return False
    if g_max is not None and (ny_max is None or ny_max > g_max):
        return False
    return True


def klassificer(gemt: dict, ny: dict) -> str:
    """gemt: {date_min,date_max,date_qualifier,date_certainty}; ny: derive_date_info-output (ISO-strenge/None)."""
    n_min, n_max = ny.get("date_min"), ny.get("date_max")
    if n_min is None and n_max is None:
        return "ikke_laest"
    g_min, g_max = gemt.get("date_min"), gemt.get("date_max")
    if g_min is None and g_max is None:
        return "nye_graenser"
    if (n_min, n_max) == (g_min, g_max):
        if (ny.get("qualifier"), ny.get("certainty")) == (gemt.get("date_qualifier"), gemt.get("date_certainty")):
            return "uaendret"
        gl = gemt.get("date_qualifier")
        if gl is not None and gl != ny.get("qualifier"):
            return "modstrid"  # RPC'en afviser (PAASTAND_DATO_MODSIGER)
        return "kun_kvalifikator"
    return "forfinelse" if _indeni(n_min, n_max, g_min, g_max) else "modstrid"


_DASH = r"[-–—]"
# Måneder som 1939 skriver dem (forkortet, med/uden punktum, store/små bogstaver): Jan., Febr., Mar./Marts, April, Maj, Juni,
# Juli, Aug., Sept., Okt., Nov., Dec./Decbr.
_MAANED = (r"(?i:jan(?:uar)?|febr?(?:uar)?|mar(?:ts?)?|apr(?:il)?|maj|juni?|juli?|aug(?:ust)?|sept?(?:ember)?|okt(?:ober)?"
           r"|nov(?:ember)?|dec(?:br?|ember)?)\.?")
# Dagsinterval: »12-13 Jan. 1732«, »12.-13. Jan. 1732«.
_RE_DAGSINTERVAL = re.compile(rf"\b\d{{1,2}}\.?\s*{_DASH}\s*\d{{1,2}}\.?\s*{_MAANED}\s*\d{{3,4}}")
# Forkortet årsspænd: »1718-19«, »1472—73« (andet led kun to cifre, ikke del af et længere tal).
_RE_FORKORTET_AAR = re.compile(rf"(?<!\d)\d{{4}}\s*{_DASH}\s*\d{{2}}(?!\d)")
# Alternativ læsning: el., eller, skråstreg, spørgsmålstegn.
_RE_ALTERNATIV = re.compile(r"(?<![A-Za-zæøå])el\.|\beller\b|/|\?", re.IGNORECASE)
# Parentes: kun en præcisering er maskinel (dag + måned lige efter et årstal: »1743 (5. Jan.)«). Alt andet med en
# parentes er en anden læsning (»6 (5) Jan. 1885«, »(Nov.)«, »(e. a. 27)«) eller en anden dato/hændelse (»(ægtepagt …)«).
_RE_PRAECISERING = re.compile(rf"(?<!\d)(\d{{4}})\s*\(\s*\d{{1,2}}\.?\s*{_MAANED}\s*\)")
_RE_PARENTES = re.compile(r"\(")
_RE_OG_AARSTAL = re.compile(r"\d{4}\D.*?\bog\b.*?\d{4}", re.DOTALL)
_RE_KIRKEDAG = re.compile(
    r"søndag|sønd\.|påske|paaske|pinse|\bjul(?:e|en)?\b|juleaften|helligtrekonger|hellig|mikkelsdag|"
    r"mortensdag|fastelavn|trinitatis|advent|mariæ|bebudelse|himmelfart|skærtorsdag|langfredag|"
    r"kyndelmisse|st\.\s*hans|\bdag\b|\bdagen\b", re.IGNORECASE)


def usikker_grund(raw: str | None, klasse: str, ny: dict) -> list[str]:
    """Grunde til at en læsning er usikker (tom liste = sikker). Afgørelsens former + modstrid + ikke læst med cifre."""
    g: list[str] = []
    r = raw or ""
    if klasse == "modstrid":
        g.append("modstrid")
    if klasse == "ikke_laest" and re.search(r"\d", r):
        g.append("ikke_laest_med_cifre")
    if _RE_DAGSINTERVAL.search(r):
        g.append("dagsinterval")
    if _RE_FORKORTET_AAR.search(r):
        g.append("forkortet_aarsspand")
    if _RE_ALTERNATIV.search(r):
        g.append("alternativ_laesning")
    if _RE_PARENTES.search(_RE_PRAECISERING.sub(r"\1", r)):
        g.append("parentes")
    if _RE_OG_AARSTAL.search(r):
        g.append("to_aarstal_og")
    if ny.get("calendar") is not None or _RE_KIRKEDAG.search(r):
        g.append("kirkedag")
    for k in ("date_min", "date_max"):
        v = ny.get(k)
        if v is not None:
            try:
                date.fromisoformat(v)
            except (ValueError, TypeError):
                g.append("ugyldig_dato")
                break
    return g


# ---------------------------------------------------------------- SQL

def _psql(db: str, sql: str, skriv: bool = False, stdin: str | None = None) -> str:
    env = dict(os.environ)
    if not skriv:
        env["PGOPTIONS"] = "-c default_transaction_read_only=on"
    cmd = ["psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-d", db]
    cmd += ["-f", "-"] if stdin is not None else ["-c", sql]
    ud = subprocess.run(cmd, env=env, input=stdin, capture_output=True, text=True)
    if ud.returncode != 0:
        raise SystemExit(f"psql fejlede: {ud.stderr.strip()}")
    return ud.stdout.strip()


# Porten (samme som fase 2b): afdøde, ikke-private, ikke-staged, ikke i skjult samme_som-gruppe. Fail-closed på NULL.
PORT = """p.levende IS FALSE AND p.privat IS FALSE AND NOT coalesce(p.staged, false)
         AND NOT public.person_gruppe_skjult(p.id)"""

# Personer, der består porten; en familie består, når den har partnere, ALLE består og family_offentlig(id) er sand
# (fail-closed).
PERSON_OK = f"""person_ok AS (SELECT p.id FROM person p WHERE {PORT})"""
FAMILIE_OK = """familie_ok AS (
  SELECT fm.family_id FROM family_member fm WHERE fm.rolle = 'partner'
   GROUP BY fm.family_id HAVING bool_and(fm.person_id IN (SELECT id FROM person_ok))
      AND public.family_offentlig(fm.family_id)
)"""
FACT_PORT = """((f.subjekt_type = 'person' AND f.subjekt_id IN (SELECT id FROM person_ok))
                OR (f.subjekt_type = 'family' AND f.subjekt_id IN (SELECT family_id FROM familie_ok)))"""

# Alle datopåstande med date_raw, citeret af 1939 (kun tal; ingen tekst).
SQL_TAELLING = f"""
WITH {PERSON_OK}, {FAMILIE_OK}, a1939 AS (
  SELECT a.* FROM assertion a
   WHERE a.date_raw IS NOT NULL AND EXISTS (SELECT 1 FROM citation c WHERE c.assertion_id = a.id AND c.source_id = {KILDE_1939})
), m AS (
  SELECT a.id, a.uforanderlig,
         NOT EXISTS (SELECT 1 FROM citation c WHERE c.assertion_id = a.id AND c.source_id IS DISTINCT FROM {KILDE_1939}) AS kun_1939,
         a.target_type = 'fact' AS paa_fact,
         coalesce(f.subjekt_type = 'person', false) AS paa_person,
         coalesce(f.subjekt_type = 'family', false) AS paa_familie,
         coalesce({FACT_PORT}, false) AS port
    FROM a1939 a
    LEFT JOIN fact f ON a.target_type = 'fact' AND f.id = a.target_id
)
SELECT json_build_object(
  'citeret_af_1939', count(*),
  'kun_1939', count(*) FILTER (WHERE kun_1939),
  'ogsaa_andre_kilder', count(*) FILTER (WHERE NOT kun_1939),
  'paa_fact', count(*) FILTER (WHERE paa_fact),
  'paa_fact_person', count(*) FILTER (WHERE paa_fact AND paa_person),
  'paa_fact_familie', count(*) FILTER (WHERE paa_fact AND paa_familie),
  'uforanderlig', count(*) FILTER (WHERE uforanderlig),
  'ikke_uforanderlig', count(*) FILTER (WHERE uforanderlig IS NOT TRUE),
  'ikke_uforanderlig_fact', count(*) FILTER (WHERE uforanderlig IS NOT TRUE AND paa_fact),
  'uforanderlig_fact', count(*) FILTER (WHERE uforanderlig AND paa_fact),
  'kun_1939_og_uforanderlig', count(*) FILTER (WHERE kun_1939 AND uforanderlig),
  'i_omfang', count(*) FILTER (WHERE kun_1939 AND uforanderlig AND paa_fact AND port),
  'i_omfang_person', count(*) FILTER (WHERE kun_1939 AND uforanderlig AND paa_fact AND port AND paa_person),
  'i_omfang_familie', count(*) FILTER (WHERE kun_1939 AND uforanderlig AND paa_fact AND port AND paa_familie),
  'uden_for_porten_kun_1939_uforanderlig', count(*) FILTER (WHERE kun_1939 AND uforanderlig AND paa_fact AND NOT port)
) FROM m
"""

# Rækkerne i omfang (afdøde, ikke-private; familier kun når alle partnere består): id, tekst og gemte grænser.
# pids = personerne, hvis visning kan blive berørt (personen selv, eller familiens partnere).
SQL_OMFANG = f"""
WITH {PERSON_OK}, {FAMILIE_OK}
SELECT coalesce(json_agg(json_build_object('id', a.id, 'subjekt', f.subjekt_type, 'subjekt_id', f.subjekt_id,
         'fact_id', f.id, 'faktatype', f.faktatype, 'vaerdi_tekst', a.vaerdi_tekst,
         'valgt', (SELECT k.valgt_assertion_id FROM conclusion k WHERE k.target_type = 'fact' AND k.target_id = f.id),
         'kilder', (SELECT json_agg(c.source_id ORDER BY c.source_id) FROM citation c WHERE c.assertion_id = a.id),
         'raw', a.date_raw,
         'pids', CASE WHEN f.subjekt_type = 'person' THEN to_json(ARRAY[f.subjekt_id])
                      ELSE (SELECT to_json(array_agg(fm.person_id)) FROM family_member fm
                             WHERE fm.family_id = f.subjekt_id AND fm.rolle = 'partner') END,
         'date_min', a.date_min, 'date_max', a.date_max, 'date_qualifier', a.date_qualifier,
         'date_certainty', a.date_certainty) ORDER BY a.id), '[]')
  FROM assertion a
  JOIN fact f ON a.target_type = 'fact' AND f.id = a.target_id
 WHERE a.date_raw IS NOT NULL AND a.uforanderlig
   AND EXISTS (SELECT 1 FROM citation c WHERE c.assertion_id = a.id AND c.source_id = {KILDE_1939})
   AND NOT EXISTS (SELECT 1 FROM citation c WHERE c.assertion_id = a.id AND c.source_id IS DISTINCT FROM {KILDE_1939})
   AND {FACT_PORT}
"""

# De 18 gamle manuelle id'er (uanset omfang): kun status, ingen tekst.
SQL_GAMLE_STATUS = """
SELECT coalesce(json_agg(json_build_object('id', a.id, 'uforanderlig', a.uforanderlig,
         'paa_fact', a.target_type = 'fact') ORDER BY a.id), '[]')
  FROM assertion a WHERE a.id = ANY(ARRAY[{ids}]::bigint[])
"""

# Påstande med mindst én gyldig binding.
SQL_BINDINGER = """
SELECT count(DISTINCT p.target_id) FROM private.interpretation_promotion p
 WHERE p.target_type = 'assertion' AND p.target_id = ANY(ARRAY[{ids}]::bigint[])
   AND private.assertion_binding_current(p.id)
"""

_VIS = ("visning_navn", "visning_foedt", "visning_doed", "visning_titel", "visning_efternavn", "visning_fuldt_navn",
        "visning_floruit")
_TUPEL_F = "(" + ", ".join(f"f.{c}" for c in _VIS) + ")"
_TUPEL_P = "(" + ", ".join(f"p.{c}" for c in _VIS) + ")"
_PR_KOLONNE = ",\n      ".join(f"'{c}', count(*) FILTER (WHERE f.{c} IS DISTINCT FROM p.{c})" for c in _VIS)


def proeve_sql(raekker: list[dict]) -> str:
    """Rollback-prøven: ÉN transaktion, snapshot, UPDATE, genmål, ROLLBACK. Skriver ét JSON-resultat."""
    nutid = json.dumps(raekker, ensure_ascii=False)
    assert "$j$" not in nutid
    return f"""\\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE _ny ON COMMIT DROP AS
  SELECT * FROM json_to_recordset($j${nutid}$j$::json)
    AS x(id bigint, date_min date, date_max date, date_qualifier text, date_certainty text);
CREATE TEMP TABLE _bind_foer ON COMMIT DROP AS
  SELECT p.id AS pid, p.target_id AS aid, private.assertion_binding_current(p.id) AS gyldig
    FROM private.interpretation_promotion p JOIN _ny n ON n.id = p.target_id WHERE p.target_type = 'assertion';
CREATE TEMP TABLE _pers_foer ON COMMIT DROP AS
  SELECT id, levende, privat, {", ".join(_VIS)} FROM public.person;
CREATE TEMP TABLE _beroert ON COMMIT DROP AS
  SELECT DISTINCT x.pid FROM (
    SELECT f.subjekt_id AS pid FROM _ny n JOIN assertion a ON a.id = n.id JOIN fact f ON f.id = a.target_id
     WHERE f.subjekt_type = 'person'
    UNION
    SELECT fm.person_id FROM _ny n JOIN assertion a ON a.id = n.id JOIN fact f ON f.id = a.target_id
      JOIN family_member fm ON fm.family_id = f.subjekt_id AND fm.rolle = 'partner'
     WHERE f.subjekt_type = 'family') x;
UPDATE assertion a SET date_min = n.date_min, date_max = n.date_max, date_qualifier = n.date_qualifier,
       date_certainty = n.date_certainty FROM _ny n WHERE a.id = n.id;
SELECT json_build_object(
  'paastande_opdateret', (SELECT count(*) FROM _ny),
  'beroerte_personer', (SELECT count(*) FROM _beroert),
  'beroerte_levende_eller_private', (SELECT count(*) FROM _beroert b JOIN person p ON p.id = b.pid
                                      WHERE p.levende IS NOT FALSE OR p.privat IS NOT FALSE),
  'bindinger_foer', (SELECT count(*) FROM _bind_foer),
  'bindinger_gyldige_foer', (SELECT count(*) FROM _bind_foer WHERE gyldig),
  'bindinger_gyldige_efter', (SELECT count(*) FROM _bind_foer b WHERE private.assertion_binding_current(b.pid)),
  'bindinger_brudt', (SELECT count(*) FROM _bind_foer b WHERE b.gyldig AND NOT private.assertion_binding_current(b.pid)),
  'cache_aendret_pr_kolonne', (SELECT json_build_object({_PR_KOLONNE})
                                  FROM _pers_foer f JOIN person p ON p.id = f.id),
  'personer_med_aendret_cache', (SELECT count(*) FROM _pers_foer f JOIN person p ON p.id = f.id
      WHERE {_TUPEL_F} IS DISTINCT FROM {_TUPEL_P}),
  'personer_med_aendret_cache_ikke_beroert', (SELECT count(*) FROM _pers_foer f JOIN person p ON p.id = f.id
      WHERE f.id NOT IN (SELECT pid FROM _beroert) AND {_TUPEL_F} IS DISTINCT FROM {_TUPEL_P}),
  'levende_eller_private_med_aendret_cache', (SELECT count(*) FROM _pers_foer f JOIN person p ON p.id = f.id
      WHERE (f.levende IS NOT FALSE OR f.privat IS NOT FALSE) AND {_TUPEL_F} IS DISTINCT FROM {_TUPEL_P}),
  'ikke_opdateret_efter', (SELECT count(*) FROM _ny n JOIN assertion a ON a.id = n.id
      WHERE (a.date_min, a.date_max, a.date_qualifier, a.date_certainty)
            IS DISTINCT FROM (n.date_min, n.date_max, n.date_qualifier, n.date_certainty))
);
ROLLBACK;
"""


# ---------------------------------------------------------------- måling

def _klassificer_omfang(db: str):
    """Læser omfanget og klassificerer hver række; fælles for måling og plan."""
    if _psql(db, "show transaction_read_only") != "on":
        raise SystemExit("forbindelsen er ikke skrivebeskyttet")
    derive = _indlaes_parser()
    raekker = json.loads(_psql(db, SQL_OMFANG))
    klasse_af: dict[int, str] = {}
    ny_af: dict[int, dict] = {}
    usikker_ids: set[int] = set()
    grunde_af: dict[int, list[str]] = {}
    for r in raekker:
        ny = derive(r["raw"])
        k = klassificer(r, ny)
        klasse_af[r["id"]] = k
        ny_af[r["id"]] = ny
        g = usikker_grund(r["raw"], k, ny)
        if g:
            usikker_ids.add(r["id"])
            grunde_af[r["id"]] = g
    return raekker, klasse_af, ny_af, usikker_ids, grunde_af


def maal(db: str, med_proeve: bool = True) -> dict:
    taelling = json.loads(_psql(db, SQL_TAELLING))
    raekker, klasse_af, ny_af, usikker_ids, grunde_af = _klassificer_omfang(db)
    ids_klasse: dict[str, list[int]] = {k: [] for k in KLASSER}
    usikre: list[dict] = []
    grund_taeller: dict[str, int] = {}
    for r in raekker:
        k = klasse_af[r["id"]]
        ids_klasse[k].append(r["id"])
        g = grunde_af.get(r["id"])
        if g:
            for x in g:
                grund_taeller[x] = grund_taeller.get(x, 0) + 1
            if k != "uaendret":
                usikre.append({"id": r["id"], "raw": r["raw"], "klasse": k, "grunde": g})
    maskinelt = [r["id"] for r in raekker if klasse_af[r["id"]] in MASKINELLE and r["id"] not in usikker_ids]
    maskinelt_s = set(maskinelt)
    id_liste = ",".join(str(i) for i in GAMLE_MANUELLE)
    status = {s["id"]: s for s in json.loads(_psql(db, SQL_GAMLE_STATUS.format(ids=id_liste)))}
    raw_af = {r["id"]: r["raw"] for r in raekker}
    gamle = [{"id": i, "findes": i in status, "uforanderlig": status.get(i, {}).get("uforanderlig"),
              "i_omfang": i in klasse_af, "klasse": klasse_af.get(i), "usikker": i in usikker_ids,
              "raw": raw_af.get(i)} for i in GAMLE_MANUELLE]
    gamle_ikke_usikre = [g for g in gamle if g["i_omfang"] and not g["usikker"]]
    nye_usikre = [u for u in usikre if u["id"] not in GAMLE_MANUELLE]
    bindinger_omfang = int(_psql(db, SQL_BINDINGER.format(ids=",".join(str(r["id"]) for r in raekker) or "0")))
    ud = {
        "taelling": taelling,
        "klasser": {k: len(v) for k, v in ids_klasse.items()},
        "ids_pr_klasse": ids_klasse,
        "usikker_antal": len(usikker_ids),
        "usikker_uden_uaendret_antal": len(usikre),
        "usikker_uden_ikke_laest_antal": sum(1 for u in usikre if u["klasse"] != "ikke_laest"),
        "usikker_grunde": grund_taeller,
        "usikker_ids": sorted(usikker_ids),
        "maskinelt_antal": len(maskinelt),
        "maskinelt_ids": maskinelt,
        "maskinelt_pr_klasse": {k: sum(1 for i in maskinelt if klasse_af[i] == k) for k in MASKINELLE},
        "gamle_manuelle": gamle,
        "gamle_manuelle_ikke_usikre": gamle_ikke_usikre,
        "nye_usikre_ud_over_gamle": nye_usikre,
        "paastande_med_gyldig_binding_i_omfang": bindinger_omfang,
        "personer_i_omfang": len({p for r in raekker for p in (r["pids"] or [])}),
        "personer_i_maskinelt_saet": len({p for r in raekker if r["id"] in maskinelt_s for p in (r["pids"] or [])}),
        "i_omfang_pr_subjekt": {t: sum(1 for r in raekker if r["subjekt"] == t) for t in ("person", "family")},
    }
    if med_proeve:
        rk = [{"id": i, "date_min": ny_af[i]["date_min"], "date_max": ny_af[i]["date_max"],
               "date_qualifier": ny_af[i]["qualifier"], "date_certainty": ny_af[i]["certainty"]} for i in maskinelt]
        ud["proeve"] = json.loads(_psql(db, "", skriv=True, stdin=proeve_sql(rk)).splitlines()[-1]) if rk else None
    return ud

# ---------------------------------------------------------------- plan

# kilde_hash: md5 over de planlagte påstandes id, date_raw og de fire datokolonner (datoer som tekst, så hashen ikke
# afhænger af DateStyle), sorteret efter id. {ids} = komma-adskilte påstands-id'er. Ren ASCII.
KILDE_HASH_SQL = f"""SELECT md5(coalesce(string_agg(
  a.id || '|' || coalesce(a.date_raw, '{NULL_MARKOER}')
  || '|' || coalesce(to_char(a.date_min, 'YYYY-MM-DD'), '{NULL_MARKOER}')
  || '|' || coalesce(to_char(a.date_max, 'YYYY-MM-DD'), '{NULL_MARKOER}')
  || '|' || coalesce(a.date_qualifier, '{NULL_MARKOER}')
  || '|' || coalesce(a.date_certainty, '{NULL_MARKOER}'), '#' ORDER BY a.id), ''))
  FROM assertion a WHERE a.id = ANY(ARRAY[{{ids}}]::bigint[])
"""


def hash_tekst(paastande: list[dict]) -> str:
    """Python-spejlet af teksten, KILDE_HASH_SQL hasher."""
    n = lambda x: NULL_MARKOER if x is None else str(x)  # noqa: E731
    return "#".join(
        f"{p['id']}|{n(p['foer']['date_raw'])}|{n(p['foer']['date_min'])}|{n(p['foer']['date_max'])}"
        f"|{n(p['foer']['date_qualifier'])}|{n(p['foer']['date_certainty'])}"
        for p in sorted(paastande, key=lambda x: x["id"]))


def _ids_sql(ids) -> str:
    return ",".join(str(int(i)) for i in sorted(ids)) or "0"


# Porten for de planlagte emner, vurderet uafhængigt (fail-closed): antal personer/familier, der IKKE består.
SQL_PLAN_PORT = f"""
WITH {PERSON_OK}, {FAMILIE_OK}
SELECT json_build_object(
  'personer_fejl', (SELECT count(*) FROM unnest(ARRAY[{{pids}}]::bigint[]) x(id) WHERE x.id NOT IN (SELECT id FROM person_ok)),
  'familier_fejl', (SELECT count(*) FROM unnest(ARRAY[{{fids}}]::bigint[]) x(id) WHERE x.id NOT IN (SELECT family_id FROM familie_ok)),
  'partnere_fejl', (SELECT count(*) FROM family_member fm WHERE fm.family_id = ANY(ARRAY[{{fids}}]::bigint[])
                     AND fm.rolle = 'partner' AND fm.person_id NOT IN (SELECT id FROM person_ok)),
  'familier_ikke_offentlige', (SELECT count(*) FROM unnest(ARRAY[{{fids}}]::bigint[]) x(id) WHERE NOT public.family_offentlig(x.id))
)
"""


def byg_plan(db: str) -> dict:
    """Den maskinelle plan (sikre læsninger i allow-listens faktatyper), hash-bundet; stopper hvis porten ikke holder."""
    raekker, klasse_af, ny_af, usikker_ids, _ = _klassificer_omfang(db)
    emner: dict[tuple[str, int], list[dict]] = {}
    for r in sorted(raekker, key=lambda x: x["id"]):
        i = r["id"]
        if klasse_af[i] not in MASKINELLE or i in usikker_ids or r["faktatype"] not in FAKTATYPER:
            continue
        ny = ny_af[i]
        emner.setdefault((r["subjekt"], r["subjekt_id"]), []).append({
            "id": i, "fact_id": r["fact_id"], "faktatype": r["faktatype"], "vaerdi_tekst": r["vaerdi_tekst"],
            "valgt_assertion_id": r["valgt"], "citation_sources": r["kilder"],
            "foer": {"date_raw": r["raw"], "date_min": r["date_min"], "date_max": r["date_max"],
                     "date_qualifier": r["date_qualifier"], "date_certainty": r["date_certainty"]},
            "ny": {"date_min": ny["date_min"], "date_max": ny["date_max"], "date_qualifier": ny["qualifier"],
                   "date_certainty": ny["certainty"]}})
    plan_emner = [{"type": t, "id": eid, "paastande": ps} for (t, eid), ps in sorted(emner.items(), key=lambda x: (x[0][0], x[0][1]))]
    alle = [p for e in plan_emner for p in e["paastande"]]
    fejl = [p["id"] for p in alle if p["citation_sources"] != [KILDE_1939]]
    if fejl:
        raise SystemExit(f"planen stoppet: påstande, der ikke kun er citeret af 1939 ({len(fejl)}): {fejl[:10]}")
    pids = [e["id"] for e in plan_emner if e["type"] == "person"]
    fids = [e["id"] for e in plan_emner if e["type"] == "family"]
    port = json.loads(_psql(db, SQL_PLAN_PORT.format(pids=_ids_sql(pids), fids=_ids_sql(fids))))
    if any(port.values()):
        raise SystemExit(f"planen stoppet: planlagte emner består ikke porten: {port}")
    ids = [p["id"] for p in alle]
    h = _psql(db, KILDE_HASH_SQL.format(ids=_ids_sql(ids)))
    if h != hashlib.md5(hash_tekst(alle).encode("utf-8")).hexdigest():
        raise SystemExit("kilde_hash fra basen passer ikke med de læste rækker (basen ændret under læsningen, eller SQL og "
                         "Python er uenige); intet skrevet")
    return {"plan_version": 1, "kilde_db": db, "kilde_hash": h, "antal": len(alle), "emner": plan_emner}


# ---------------------------------------------------------------- runbook

def _lit(x) -> str:
    """SQL-literal for tekst/None (standard_conforming_strings: kun apostrof fordobles)."""
    return "NULL" if x is None else "'" + str(x).replace("'", "''") + "'"


def _dato(x) -> str:
    return "NULL::date" if x is None else f"{_lit(x)}::date"


def _txt(x) -> str:
    return "NULL::text" if x is None else _lit(x)


def tjek_plan_form(plan: dict) -> None:
    """Stopper, hvis planen ikke kan skrives sikkert som SQL-literaler (psql-metakommando, dollar-citat)."""
    if plan.get("plan_version") != 1 or not plan.get("emner"):
        raise SystemExit("runbook: ukendt eller tom plan")
    ids = [p["id"] for e in plan["emner"] for p in e["paastande"]]
    if len(ids) != len(set(ids)) or len(ids) != plan["antal"]:
        raise SystemExit("runbook: påstands-id'er er ikke unikke, eller antal passer ikke")
    for e in plan["emner"]:
        if e["type"] not in ("person", "family") or not e["paastande"]:
            raise SystemExit(f"runbook: ugyldigt emne {e['type']} {e['id']}")
        for p in e["paastande"]:
            if p["citation_sources"] != [KILDE_1939] or p["faktatype"] not in FAKTATYPER:
                raise SystemExit(f"runbook: påstand {p['id']} uden for omfanget")
            for t in (p["foer"]["date_raw"], p["vaerdi_tekst"], p["faktatype"]):
                if t is not None and ("\\" in t or "$d409$" in t or "\x00" in t):
                    raise SystemExit(f"runbook: påstand {p['id']} har tegn, der ikke kan skrives sikkert")


def _forventet(p: dict) -> str:
    f = p["foer"]
    return ("jsonb_build_object("
            f"'fact_id', {int(p['fact_id'])}, 'faktatype', {_lit(p['faktatype'])}, 'vaerdi_tekst', {_txt(p['vaerdi_tekst'])}, "
            f"'date_raw', {_txt(f['date_raw'])}, 'date_min', {_txt(f['date_min'])}, 'date_max', {_txt(f['date_max'])}, "
            f"'date_qualifier', {_txt(f['date_qualifier'])}, 'date_certainty', {_txt(f['date_certainty'])}, "
            f"'valgt_assertion_id', {int(p['valgt_assertion_id'])}, "
            f"'citation_sources', jsonb_build_array({', '.join(str(int(x)) for x in p['citation_sources'])}))")


def _ny(p: dict) -> str:
    n = p["ny"]
    return (f"jsonb_build_object('date_min', {_txt(n['date_min'])}, 'date_max', {_txt(n['date_max'])}, "
            f"'date_qualifier', {_txt(n['date_qualifier'])}, 'date_certainty', {_txt(n['date_certainty'])})")


def _emne_blok(nr: int, antal_emner: int, e: dict) -> list[str]:
    """Ét DO-statement pr. emne: alle påstandes forudsætning FØR første skrivning, så ét ændringssæt og ét kald pr. påstand."""
    q, t, eid, ps = "$d409$", e["type"], int(e["id"]), e["paastande"]
    vaerdier = ",\n".join(
        f"      ({int(p['id'])}, {int(p['fact_id'])}, {_lit(p['faktatype'])}, {_txt(p['vaerdi_tekst'])}, "
        f"{_txt(p['foer']['date_raw'])}, {_dato(p['foer']['date_min'])}, {_dato(p['foer']['date_max'])}, "
        f"{_txt(p['foer']['date_qualifier'])}, {_txt(p['foer']['date_certainty'])}, {int(p['valgt_assertion_id'])})"
        for p in ps)
    L = [f"-- {nr}/{antal_emner} {t} {eid}: {len(ps)} påstand{'e' if len(ps) != 1 else ''} "
         f"({', '.join(str(p['id']) for p in ps)})",
         f"DO {q}", "DECLARE v_cs text; v_slet bigint[]; v_r jsonb;", "BEGIN",
         "  SELECT array_agg(p.id ORDER BY p.id) INTO v_slet FROM (VALUES", vaerdier,
         "    ) AS p(id, fact_id, faktatype, vaerdi_tekst, date_raw, date_min, date_max, date_qualifier, date_certainty, valgt)",
         "   WHERE NOT EXISTS (",
         "     SELECT 1 FROM public.assertion a",
         "       JOIN public.fact f ON f.id = a.target_id",
         "       JOIN public.conclusion k ON k.target_type = 'fact' AND k.target_id = f.id AND k.valgt_assertion_id = p.valgt",
         f"      WHERE a.id = p.id AND a.target_type = 'fact' AND f.id = p.fact_id AND f.subjekt_type = {_lit(t)}",
         f"        AND f.subjekt_id = {eid} AND f.faktatype = p.faktatype AND a.uforanderlig IS TRUE",
         "        AND a.vaerdi_tekst IS NOT DISTINCT FROM p.vaerdi_tekst AND a.date_raw IS NOT DISTINCT FROM p.date_raw",
         "        AND a.date_min IS NOT DISTINCT FROM p.date_min AND a.date_max IS NOT DISTINCT FROM p.date_max",
         "        AND a.date_qualifier IS NOT DISTINCT FROM p.date_qualifier",
         "        AND a.date_certainty IS NOT DISTINCT FROM p.date_certainty",
         "        AND NOT EXISTS (SELECT 1 FROM public.citation c WHERE c.assertion_id = a.id AND c.source_id IS NULL)",
         "        AND ARRAY(SELECT DISTINCT c.source_id FROM public.citation c WHERE c.assertion_id = a.id ORDER BY 1)"
         f" = ARRAY[{KILDE_1939}]::bigint[]);",
         "  IF v_slet IS NOT NULL THEN",
         f"    RAISE EXCEPTION 'DATO409_FORUDSAETNING: {t} {eid}: påstand(e) % står ikke som planen — intet skrevet', v_slet;",
         "  END IF;",
         "  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN",
         f"    RAISE EXCEPTION 'DATO409_SAET: et ændringssæt er allerede aktivt før {t} {eid}';",
         "  END IF;",
         f"  v_cs := public.begin_change_set('red_ret_datolaesning', 'datolaesning-v1: {t} {eid}', {_lit(t)}, {eid})::text;"]
    for p in ps:
        L += ["  SET LOCAL ROLE authenticated;",
              f"  v_r := public.red_ret_datolaesning({int(p['id'])}, {_forventet(p)},",
              f"    {_ny(p)});",
              "  RESET ROLE;",
              f"  IF v_r->>'change_set_id' IS DISTINCT FROM v_cs OR (v_r->>'assertion_id')::bigint <> {int(p['id'])} THEN",
              f"    RAISE EXCEPTION 'DATO409_SAET: påstand {int(p['id'])} gav ikke emnets ændringssæt';",
              "  END IF;"]
    L += [f"  INSERT INTO pg_temp.d409_saet VALUES ({nr}, {_lit(t)}, {eid}, v_cs::bigint);",
          "  PERFORM set_config('app.change_set_id', '', true);",
          f"END {q};", ""]
    return L


def runbook(plan: dict, sha: str, proeve: bool) -> str:
    """SQL-runbooket for planen (deterministisk: samme plan -> samme tekst). Én transaktion, ét DO-statement pr. emne.
    Prøven ender med en fejl og ROLLBACK; den rigtige med slutkontrol og COMMIT."""
    tjek_plan_form(plan)
    emner, alle = plan["emner"], [(i, p) for i, e in enumerate(plan["emner"], 1) for p in e["paastande"]]
    q = "$d409$"
    ant_p, ant_e = len(alle), len(emner)
    L = [
        f"-- #409: 1939's datoer får deres læste grænser{' — PRØVE (ender med en fejl, alt rulles tilbage)' if proeve else ''}.",
        "-- Genereret af tools/dato-409/maal.py --runbook; ret ikke i hånden (generér igen fra planen).",
        f"-- Plan sha256 {sha} · kilde_db {plan.get('kilde_db')} · kilde_hash {plan.get('kilde_hash')}",
        f"-- {ant_p} påstande på {ant_e} emner ({sum(1 for e in emner if e['type'] == 'person')} personer, "
        f"{sum(1 for e in emner if e['type'] == 'family')} familier). Ét DO-statement og ét ændringssæt pr. emne; "
        "alle emnets påstande tjekkes mod planen, før den første skrives.",
        "-- Kør: psql -X -v ON_ERROR_STOP=1 -f <denne fil>. Fortryd: docs/runbooks/2026-12-01-dato-409-fortryd.md.",
        f"-- Gem udskriften sidst (nr | emne | ændringssæt, {ant_e} rækker) i ~/.private som bevis. Fortryd = ...-fortryd.sql",
        "-- (kør ...-fortryd-proeve.sql først); den finder selv sættene i databasen.",
        "-- Køres den med `!` i Claude Code, går en kørsel over 120 s i baggrunden. Den må IKKE startes igen: en ny kørsel",
        "-- stopper alligevel ved forudsætningerne (påstandene står allerede som »ny«), men to kørsler samtidig skaber støj.",
        "-- Låserækkefølge: samtidige redaktørskrivninger på de samme personer/familier kan give deadlock (40P01, #397",
        "-- R37B-6). Kør kun, når ingen anden redigerer.",
        "",
        "BEGIN;",
        "SET LOCAL lock_timeout = '10s';",
        "SET LOCAL statement_timeout = '110s';",
        "LOCK TABLE public.assertion, public.conclusion, public.citation IN SHARE ROW EXCLUSIVE MODE;",
        "SELECT set_config('request.jwt.claim.sub',",
        "       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;",
        "SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;",
        f"DO {q} BEGIN",
        "  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN",
        "    RAISE EXCEPTION 'DATO409_AKTOER: aktøren er ikke redaktion — intet skrevet';",
        "  END IF;",
        f"END {q};",
        "CREATE TEMP TABLE d409_saet (nr int PRIMARY KEY, emne_type text NOT NULL, emne_id bigint NOT NULL,",
        "                             change_set bigint NOT NULL UNIQUE) ON COMMIT DROP;",
        "CREATE TEMP TABLE d409_paastande (id bigint PRIMARY KEY, nr int NOT NULL, date_raw text, ny_min date, ny_max date,",
        "                                 ny_qualifier text, ny_certainty text) ON COMMIT DROP;",
        "INSERT INTO pg_temp.d409_paastande VALUES"]
    rk = [f"  ({int(p['id'])}, {i}, {_txt(p['foer']['date_raw'])}, {_dato(p['ny']['date_min'])}, {_dato(p['ny']['date_max'])}, "
          f"{_txt(p['ny']['date_qualifier'])}, {_txt(p['ny']['date_certainty'])})" for i, p in alle]
    L += [",\n".join(rk) + ";",
          "CREATE TEMP TABLE d409_start ON COMMIT DROP AS",
          "  SELECT count(*) AS bindinger_gyldige FROM private.interpretation_promotion pr",
          "   WHERE pr.target_type = 'assertion' AND pr.target_id IN (SELECT id FROM pg_temp.d409_paastande)",
          "     AND private.assertion_binding_current(pr.id);",
          ""]
    for i, e in enumerate(emner, 1):
        L += _emne_blok(i, ant_e, e)
    L += ["-- Slutkontrol: alle påstande har den nye læsning, hver har præcis én datolaesning-v1-række i sit emnes sæt, og",
          "-- antallet af gyldige bindinger er uændret.",
          f"DO {q}",
          "DECLARE v_n int; v_b0 int; v_b1 int;",
          "BEGIN",
          "  SELECT count(*) INTO v_n FROM pg_temp.d409_saet;",
          f"  IF v_n <> {ant_e} THEN RAISE EXCEPTION 'DATO409_KONTROL: % ændringssæt, forventet {ant_e}', v_n; END IF;",
          "  SELECT count(*) INTO v_n FROM pg_temp.d409_paastande p JOIN public.assertion a ON a.id = p.id",
          "   WHERE a.date_raw IS NOT DISTINCT FROM p.date_raw AND a.date_min IS NOT DISTINCT FROM p.ny_min",
          "     AND a.date_max IS NOT DISTINCT FROM p.ny_max AND a.date_qualifier IS NOT DISTINCT FROM p.ny_qualifier",
          "     AND a.date_certainty IS NOT DISTINCT FROM p.ny_certainty;",
          f"  IF v_n <> {ant_p} THEN RAISE EXCEPTION 'DATO409_KONTROL: % af {ant_p} påstande har den nye læsning', v_n; END IF;",
          "  SELECT count(*) INTO v_n FROM pg_temp.d409_paastande p",
          "   WHERE (SELECT count(*) FROM public.paastand_korrektion k JOIN pg_temp.d409_saet s ON s.change_set = k.change_set_id",
          "           WHERE k.assertion_id = p.id AND k.grund = 'datolaesning-v1' AND s.nr = p.nr) = 1;",
          f"  IF v_n <> {ant_p} THEN RAISE EXCEPTION 'DATO409_KONTROL: % af {ant_p} påstande har præcis én journalrække', v_n; END IF;",
          "  SELECT count(*) INTO v_n FROM public.paastand_korrektion k JOIN pg_temp.d409_saet s ON s.change_set = k.change_set_id",
          "   WHERE k.grund = 'datolaesning-v1';",
          f"  IF v_n <> {ant_p} THEN RAISE EXCEPTION 'DATO409_KONTROL: % journalrækker i kørslens sæt, forventet {ant_p}', v_n; END IF;",
          "  SELECT bindinger_gyldige INTO v_b0 FROM pg_temp.d409_start;",
          "  SELECT count(*) INTO v_b1 FROM private.interpretation_promotion pr",
          "   WHERE pr.target_type = 'assertion' AND pr.target_id IN (SELECT id FROM pg_temp.d409_paastande)",
          "     AND private.assertion_binding_current(pr.id);",
          "  IF v_b0 IS DISTINCT FROM v_b1 THEN",
          "    RAISE EXCEPTION 'DATO409_KONTROL: gyldige bindinger % før, % efter', v_b0, v_b1;",
          "  END IF;",
          "  -- Porten (levende/private/staged/skjult): skal være 0 for emnerne og alle medlemmer af emnefamilierne.",
          "  SELECT count(*) INTO v_n FROM public.person p",
          "   WHERE (p.id IN (SELECT emne_id FROM pg_temp.d409_saet WHERE emne_type = 'person')",
          "          OR p.id IN (SELECT fm.person_id FROM public.family_member fm",
          "                       WHERE fm.family_id IN (SELECT emne_id FROM pg_temp.d409_saet WHERE emne_type = 'family')))",
          "     AND (p.levende IS NOT FALSE OR p.privat IS NOT FALSE OR coalesce(p.staged, false)",
          "          OR public.person_gruppe_skjult(p.id));",
          "  IF v_n <> 0 THEN RAISE EXCEPTION 'DATO409_PORT: % levende/private/staged/skjulte personer blandt emnerne eller deres familier', v_n; END IF;",
          "  SELECT count(*) INTO v_n FROM pg_temp.d409_saet s",
          "   WHERE s.emne_type = 'family' AND NOT public.family_offentlig(s.emne_id);",
          "  IF v_n <> 0 THEN RAISE EXCEPTION 'DATO409_PORT: % emnefamilier er ikke offentlige', v_n; END IF;",
          f"END {q};",
          "",
          "-- Ændringssættene i kørselsrækkefølge (fortryd dem baglæns).",
          "SELECT nr, emne_type, emne_id, change_set FROM pg_temp.d409_saet ORDER BY nr;"]
    if proeve:
        L += [f"DO {q} BEGIN",
              "  RAISE EXCEPTION 'DATO409_PROEVE: alle kontroller bestod — prøven rulles tilbage (forventet fejl)';",
              f"END {q};", "ROLLBACK;"]
    else:
        L += ["COMMIT;"]
    return "\n".join(L) + "\n"


def proeve_sti(ud: Path) -> Path:
    return ud.with_name(ud.stem + "-proeve" + ud.suffix)


def markdown(m: dict) -> str:
    t, c, p = m["taelling"], m["klasser"], m.get("proeve") or {}
    ud = ["# #409 måling af 1939's datoer", "",
          "## Population",
          f"- citeret af 1939: {t['citeret_af_1939']} (kun 1939: {t['kun_1939']}, også andre kilder: {t['ogsaa_andre_kilder']})",
          f"- uforanderlig: {t['uforanderlig']}; ikke uforanderlig: {t['ikke_uforanderlig']}",
          f"- på fact: {t['paa_fact']}; på fact om person: {t['paa_fact_person']}",
          f"- i omfang (kun 1939, uforanderlig, afdød, ikke-privat): {t['i_omfang']}; uden for porten: "
          f"{t['uden_for_porten_kun_1939_uforanderlig']}", "",
          "## Klasser (i omfang)"]
    ud += [f"- {k}: {c[k]}" for k in KLASSER]
    ud += ["", f"- usikre: {m['usikker_antal']} (heraf ikke uændrede: {m['usikker_uden_uaendret_antal']}); grunde: "
               f"{m['usikker_grunde']}",
           f"- maskinelt sæt: {m['maskinelt_antal']} {m['maskinelt_pr_klasse']} på {m['personer_i_maskinelt_saet']} personer",
           f"- påstande med gyldig binding i omfang: {m['paastande_med_gyldig_binding_i_omfang']}", "",
           "## De 18 manuelle fra 20/11"]
    for g in m["gamle_manuelle"]:
        ud.append(f"- {g['id']}: i omfang={g['i_omfang']}, klasse={g['klasse']}, usikker={g['usikker']}, »{g['raw']}«")
    ud += ["", f"Ikke usikre blandt de 18 (i omfang): {[g['id'] for g in m['gamle_manuelle_ikke_usikre']]}",
           "", f"## Nye usikre ud over de 18 ({len(m['nye_usikre_ud_over_gamle'])})"]
    ikke_laest = [u for u in m["nye_usikre_ud_over_gamle"] if u["klasse"] == "ikke_laest"]
    for u in m["nye_usikre_ud_over_gamle"]:
        if u["klasse"] != "ikke_laest":
            ud.append(f"- {u['id']} [{u['klasse']}; {','.join(u['grunde'])}] »{' '.join(u['raw'].split())}«")
    ud.append(f"- plus {len(ikke_laest)} »ikke læst, med cifre« (dag+måned uden år, »s. M.«/»s. A.« m.m.; røres ikke "
              f"uanset; ids i JSON)")
    ud += ["", "## Rollback-prøve", json.dumps(p, ensure_ascii=False, indent=1) if p else "ikke kørt", "",
           "## Sammenligning med 20/11",
           "| mål | 20/11 | nu |", "|---|---|---|",
           f"| citeret af 1939 (på fact) | 1302 | {t['paa_fact']} |",
           f"| uændret | 215 | {c['uaendret']} |",
           f"| ikke uforanderlig (fact) | 11 | {t['ikke_uforanderlig_fact']} |",
           f"| uden grænser (nye_graenser) | 869 | {c['nye_graenser']} |",
           f"| år til dag (forfinelse) | 197 | {c['forfinelse']} |",
           f"| kun kvalifikator | 10 | {c['kun_kvalifikator']} |",
           f"| usikre/manuelle (uden ikke_laest) | 18 | {m['usikker_uden_ikke_laest_antal']} |",
           f"| påstande med gyldig binding | 536 | {m['paastande_med_gyldig_binding_i_omfang']} |",
           f"| personer med ændret visning_floruit | 8 | {(p.get('cache_aendret_pr_kolonne') or {}).get('visning_floruit', 'n/a')} |",
           "", "(20/11-tallene gælder alle 1302 på fact uden port/kun-1939-afgrænsning; klasserne nu gælder omfanget "
               f"({t['i_omfang']}), så sammenligningen er ikke 1:1.)"]
    return "\n".join(ud) + "\n"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--db")
    ap.add_argument("--json")
    ap.add_argument("--md")
    ap.add_argument("--uden-proeve", action="store_true")
    ap.add_argument("--plan", help="skriv den hash-bundne plan (plan.json) hertil")
    ap.add_argument("--runbook", help="skriv SQL-runbooket (og prøven) for denne plan.json til --ud")
    ap.add_argument("--ud", help="runbookets sti (.sql); prøven skrives ved siden af som <navn>-proeve.sql")
    ap.add_argument("--print-hash-sql", action="store_true",
                    help="skriv KILDE_HASH_SQL for planens påstande (kræver --plan <eksisterende plan.json>)")
    a = ap.parse_args(argv)
    if a.print_hash_sql:
        if not KILDE_HASH_SQL.isascii():
            print("FEJL: KILDE_HASH_SQL er ikke ren ASCII", file=sys.stderr)
            return 1
        if not a.plan or not Path(a.plan).exists():
            ap.error("--print-hash-sql kræver --plan <eksisterende plan.json>")
        ids = [p["id"] for e in json.loads(Path(a.plan).read_text())["emner"] for p in e["paastande"]]
        sys.stdout.write(KILDE_HASH_SQL.format(ids=_ids_sql(ids)))
        return 0
    if a.runbook:
        if not a.ud:
            ap.error("--runbook kræver --ud")
        raa = Path(a.runbook).read_bytes()
        sha = hashlib.sha256(raa).hexdigest()
        plan = json.loads(raa)
        ud = Path(a.ud)
        ud.write_text(runbook(plan, sha, False), encoding="utf-8")
        proeve_sti(ud).write_text(runbook(plan, sha, True), encoding="utf-8")
        print(f"runbook: {plan['antal']} påstande på {len(plan['emner'])} emner -> {ud} og {proeve_sti(ud)}")
        return 0
    if not a.db:
        ap.error("--db er påkrævet")
    if a.plan:
        plan = byg_plan(a.db)
        Path(a.plan).write_text(json.dumps(plan, ensure_ascii=False, indent=1) + "\n")
        print(f"plan: {plan['antal']} påstande på {len(plan['emner'])} emner; kilde_hash {plan['kilde_hash']}")
    if a.json or a.md:
        if not (a.json and a.md):
            ap.error("--json og --md hører sammen")
        for sti in (a.json, a.md):
            if Path(sti).resolve().is_relative_to(REPO):
                raise SystemExit("uddata skal ligge uden for repo'et")
        m = maal(a.db, not a.uden_proeve)
        Path(a.json).write_text(json.dumps(m, ensure_ascii=False, indent=1))
        Path(a.md).write_text(markdown(m))
    elif not a.plan:
        ap.error("angiv --plan eller --json/--md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
