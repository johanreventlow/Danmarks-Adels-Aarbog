"""Steder fase 4, Task 3: datablokken (datablok.sql) fra kaldene og simuleringens forventning. Kun stdlib.

Blokken kører i ÉN transaktion som sessionens ejer med redaktørens uid i request.jwt.claim.sub. Den har ingen
BEGIN/COMMIT og ingen psql-metakommandoer. Delene (spec 2026-12-11-steder-fase4-koersel-design.md, plan Task 3):
  1. transaktionsvagt, timeouts og aktørtjek;
  2. tilstandsvalg (sammenlign/skriv) og de midlertidige tabeller;
  3. låsene i den globale rækkefølge;
  4. før-billedet mod literaler fra foer.json;
  5. kaldene, ét pr. DO (sæt, returværdi, nye id'er, facit, operation og aktør);
  6. SET CONSTRAINTS ALL IMMEDIATE og efterkontrollen mod forventningen;
  7. den privilegerede GDPR-kontrol;
  8. anon-kontrollen (kun literaler);
  9. kvittering og (i skrive-tilstand) facit;
  10. beviset som sidste linje.

Al tekst fra data står som dollar-citerede literaler med tagget TEKST_TAG; en tekst, der kunne afslutte et af de to tags,
afvises (som _tekst i tools/kort-wikidata/runbook.py). Fejltekster i blokken nævner kun kaldnumre, id'er og tal, aldrig
navne, ordlyd eller detaljer.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import math
import re
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent


def _laes_modul(navn: str, fil: str):
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


ind = _laes_modul("steder_fase4_indlaes", "indlaes.py")
opl = _laes_modul("steder_fase4_oploes", "oploes.py")

DO_TAG = "$sf4$"
TEKST_TAG = "$sf4t$"
OPERATION = "steder"
TOLERANCE_GRADER = "1e-9"   # foer.json's koordinater mod basens double precision
TOLERANCE_KM = "1e-6"       # returværdiens afstand_km (controller-afgørelse)
UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
SUFFIKS = re.compile(r"#\d+$")

# Kvittering og fortryd: den rå row_pk og rå foer/efter med de rigtige id'er (fortrydelsen kører på samme database).
HAENDELSE_DIGEST_SQL = (
    "md5(string_agg(tabel||'|'||op||'|'||row_pk::text||'|'||md5(coalesce(foer,'{}'::jsonb)::text)"
    "||'|'||md5(coalesce(efter,'{}'::jsonb)::text), ',' ORDER BY seq, id))"
)

# Facit: nye id'er erstattes kun i disse kolonner (tabel, kolonne, rum), før digest beregnes.
FACIT_SUBST = (
    ("place", "id", "sted"),
    ("place", "parent_id", "sted"),
    ("fact", "sted_id", "sted"),
    ("estate", "sted_id", "sted"),
    ("estate", "godssted_id", "sted"),
    ("place_navneform", "place_id", "sted"),
    ("place_navneform", "id", "form"),
    ("fact_stedform", "navneform_id", "form"),
)

# Facit-digest pr. hændelse: naturlig nøgle i stedet for row_pk, foer/efter efter id-udskiftningen (h.foer_s/h.efter_s).
FACIT_DIGEST = (
    "md5(h.tabel||'|'||h.op||'|'||h.noegle||'|'||md5(coalesce(h.foer_s,'{}'::jsonb)::text)"
    "||'|'||md5(coalesce(h.efter_s,'{}'::jsonb)::text))"
)


def _fejl(tekst: str) -> SystemExit:
    return SystemExit(f"STEDER_FASE4_REGEL 0: datablokken: {tekst}")


# ---------- literaler ----------

def _lit(s) -> str:
    """Tekst som dollar-citeret literal. Afviser en tekst, der kunne afslutte TEKST_TAG eller DO_TAG, og NUL."""
    if s is None:
        return "NULL::text"
    if not isinstance(s, str):
        raise _fejl(f"ventede tekst, fik {type(s).__name__}")
    lit = TEKST_TAG + s + TEKST_TAG
    if "\x00" in s or lit.find(TEKST_TAG, 1) != len(TEKST_TAG) + len(s) or DO_TAG in lit:
        raise _fejl("en tekst rummer et dollar-tag ($sf4$/$sf4t$) eller et NUL-tegn")
    return lit


def _int(x) -> int:
    if isinstance(x, bool):
        raise _fejl(f"ugyldigt id {x!r}")
    if isinstance(x, int):
        return x
    if isinstance(x, str) and re.fullmatch(r"-?\d+", x):
        return int(x)
    raise _fejl(f"ugyldigt id {x!r}")


def _id(x) -> str:
    return "NULL::bigint" if x is None else f"({_int(x)})::bigint"


def _ider(xs) -> str:
    xs = sorted({_int(x) for x in xs})
    return "ARRAY[" + ",".join(str(x) for x in xs) + "]::bigint[]"


def _bool(x) -> str:
    if x is None:
        return "NULL::boolean"
    if not isinstance(x, bool):
        raise _fejl(f"ventede en boolean, fik {type(x).__name__}")
    return "true" if x else "false"


def _tal(x) -> str:
    if x is None:
        return "NULL::double precision"
    if isinstance(x, bool) or not isinstance(x, (int, float)) or not math.isfinite(float(x)):
        raise _fejl(f"ugyldigt tal {x!r}")
    return f"({float(x)!r})::double precision"


def _numeric(x) -> str:
    if isinstance(x, bool) or not isinstance(x, (int, float)) or not math.isfinite(float(x)):
        raise _fejl(f"ugyldigt tal {x!r}")
    return f"({float(x)!r})::numeric"


def _heltal(x) -> str:
    if isinstance(x, bool) or not isinstance(x, int):
        raise _fejl(f"ugyldigt heltal {x!r}")
    return str(x)


def _idsql_noegle(noegle: str, rum: str) -> str:
    return (f"(SELECT i.id FROM pg_temp.steder_fase4_id i WHERE i.rum = '{rum}' AND i.noegle = {_lit(noegle)})")


class _Ref:
    """Oversætter simuleringens referencer (str(id), "ny:…", "nf:…") og kaldenes args (int eller nøgle) til SQL."""

    def __init__(self, genbrug: dict):
        self.genbrug = genbrug  # genbrugt nøgle (red_opret_sted med ny: false) -> eksisterende id

    def sted(self, ref) -> str:
        if ref is None:
            return "NULL::bigint"
        if isinstance(ref, str) and ref.startswith("ny:"):
            if ref in self.genbrug:
                return _id(self.genbrug[ref])
            return _idsql_noegle(ref, "sted")
        if isinstance(ref, str) and ref.startswith("nf:"):
            raise _fejl("en formnøgle står, hvor et sted ventes")
        return _id(ref)

    def form(self, ref) -> str:
        if ref is None:
            return "NULL::bigint"
        if isinstance(ref, str) and ref.startswith("nf:"):
            return _idsql_noegle(ref, "form")
        if isinstance(ref, str) and ref.startswith("ny:"):
            raise _fejl("en stednøgle står, hvor en form ventes")
        return _id(ref)

    def eksisterende(self, ref):
        """Et eksisterende steds id (int), eller None for en ny nøgle."""
        if ref is None:
            return None
        if isinstance(ref, str) and ref.startswith("ny:"):
            return _int(self.genbrug[ref]) if ref in self.genbrug else None
        return _int(ref)


def _values(kolonner: list, raekker: list) -> str:
    """(VALUES …) AS v(kolonner) med typer pr. kolonne; tom liste -> en tom relation med samme kolonner.

    kolonner: [(navn, type)], type ∈ bigint, text, boolean, double precision. raekker: lister af færdige SQL-udtryk."""
    navne = ", ".join(n for n, _ in kolonner)
    if not raekker:
        nul = ", ".join(f"NULL::{t}" for _, t in kolonner)
        return f"(SELECT {nul} WHERE false) AS v({navne})"
    linjer = []
    for r in raekker:
        linjer.append("(" + ", ".join(f"({x})::{t}" for x, (_, t) in zip(r, kolonner)) + ")")
    return f"(VALUES {', '.join(linjer)}) AS v({navne})"


# ---------- facit: id-udskiftning ----------

def _subst_sql(j: str, tabel: str) -> str:
    vaerdier = ", ".join(f"('{t}', '{k}', '{r}')" for t, k, r in FACIT_SUBST)
    return (
        f"CASE WHEN {j} IS NULL THEN NULL ELSE {j} || coalesce((SELECT jsonb_object_agg(k.kol, coalesce("
        f"(SELECT to_jsonb(i.noegle) FROM pg_temp.steder_fase4_id i WHERE i.rum = k.rum AND i.id = ({j}->>k.kol)::bigint), "
        f"{j}->k.kol)) FROM (VALUES {vaerdier}) AS k(tabel, kol, rum) "
        f"WHERE k.tabel = {tabel} AND {j} ? k.kol AND jsonb_typeof({j}->k.kol) = 'number'), '{{}}'::jsonb) END"
    )


def _noegle_sql(rum: str, kol: str) -> str:
    return (f"coalesce((SELECT i.noegle FROM pg_temp.steder_fase4_id i WHERE i.rum = '{rum}' "
            f"AND i.id = (ce.row_pk->>'{kol}')::bigint), ce.row_pk->>'{kol}')")


# Sættets hændelser som (tabel, op, noegle, digest). Kræver v_cs (sættet) i den omsluttende plpgsql-blok.
FACIT_HAENDELSER_SQL = (
    "SELECT h.tabel, h.op, h.noegle, " + FACIT_DIGEST + " AS digest FROM ("
    "SELECT ce.tabel, ce.op, CASE ce.tabel "
    f"WHEN 'place' THEN {_noegle_sql('sted', 'id')} "
    f"WHEN 'place_navneform' THEN {_noegle_sql('form', 'id')} "
    "WHEN 'fact_stedform' THEN ce.row_pk->>'fact_id' "
    "ELSE coalesce(ce.row_pk->>'id', ce.row_pk::text) END AS noegle, "
    f"{_subst_sql('ce.foer', 'ce.tabel')} AS foer_s, "
    f"{_subst_sql('ce.efter', 'ce.tabel')} AS efter_s "
    "FROM public.change_event ce WHERE ce.change_set_id = v_cs) h"
)


def facit_model(haendelser: list, ider: dict) -> list:
    """Python-model af id-udskiftningen (samme FACIT_SUBST og nøgleregel som SQL'en) til test.

    haendelser: [{tabel, op, row_pk, foer, efter}]; ider: {(rum, id): nøgle}. Returnerer en sorteret liste af
    (tabel, op, noegle, digest). Digest-bytes er IKKE SQL'ens (jsonb::text); modellen viser kun, at resultatet er
    uafhængigt af de nye id'er."""
    def sub(j, tabel):
        if j is None:
            return None
        j = dict(j)
        for t, k, r in FACIT_SUBST:
            if t == tabel and isinstance(j.get(k), int) and not isinstance(j.get(k), bool):
                j[k] = ider.get((r, j[k]), j[k])
        return j

    ud = []
    for h in haendelser:
        t = h["tabel"]
        pk = h["row_pk"]
        if t == "place":
            n = ider.get(("sted", pk["id"]), str(pk["id"]))
        elif t == "place_navneform":
            n = ider.get(("form", pk["id"]), str(pk["id"]))
        elif t == "fact_stedform":
            n = str(pk["fact_id"])
        else:
            n = str(pk["id"]) if "id" in pk else json.dumps(pk, sort_keys=True)
        d = [json.dumps(sub(h.get(x), t) or {}, sort_keys=True, ensure_ascii=False) for x in ("foer", "efter")]
        dig = hashlib.md5("|".join([t, h["op"], n, hashlib.md5(d[0].encode()).hexdigest(),
                                    hashlib.md5(d[1].encode()).hexdigest()]).encode()).hexdigest()
        ud.append((t, h["op"], n, dig))
    return sorted(ud)


# ---------- berørte rækker ----------

class _Omfang:
    """Berørte steder (P: eksisterende id'er), nye steder (N: nøgler), fakta (F) og godser (E)."""

    def __init__(self, inp, kald, forv, ref: _Ref):
        foer = inp.foer
        self.steder = {_int(s["id"]): s for s in foer.get("steder", [])}
        self.fakta = {_int(f["id"]): f for f in foer.get("fakta", [])}
        self.godser = {_int(g["id"]): g for g in foer.get("godser", [])}
        self.former = {_int(n["id"]): n for n in foer.get("navneformer", [])}
        self.koblinger = {_int(k["fact_id"]): _int(k["navneform_id"]) for k in foer.get("koblinger", [])}

        P = set()
        fakta_i_kald = set()
        for k in kald:
            for a in ("p_id", "p_parent_id", "p_fra", "p_til"):
                v = k.args.get(a)
                e = ref.eksisterende(v) if v is not None else None
                if e is not None:
                    P.add(e)
            for fid in k.args.get("p_fact_ids") or []:
                fakta_i_kald.add(_int(fid))
        for fid in fakta_i_kald:
            f = self.fakta.get(fid)
            if f is not None and f.get("sted_id") is not None:
                P.add(_int(f["sted_id"]))
        self.nye = sorted(r for r, s in forv.steder.items() if r.startswith("ny:") and r not in ref.genbrug)
        for r, s in forv.steder.items():
            if r.startswith("ny:"):
                continue
            pid = _int(r)
            f = self.steder.get(pid)
            if f is None:
                raise _fejl(f"sted {pid} står i forventningen, men ikke i foer.json")
            gammel_parent = None if f.get("parent_id") is None else str(f["parent_id"])
            if s is None or (s["navn"], s["type"], s["parent"]) != (f.get("navn"), f.get("type"), gammel_parent):
                P.add(pid)
        self.P = sorted(P)
        for pid in self.P:
            if pid not in self.steder:
                raise SystemExit(f"STEDER_FASE4_REGEL 9: sted {pid} er berørt af kaldene, men står ikke i foer.json")
        Pset = set(self.P)
        F = set(fakta_i_kald)
        for fid, f in self.fakta.items():
            if f.get("sted_id") is not None and _int(f["sted_id"]) in Pset:
                F.add(fid)
            ny = forv.fakta.get(fid)
            if ny is not None and ny != str(f.get("sted_id")):
                F.add(fid)
        self.F = sorted(F)
        E = set()
        for eid, g in self.godser.items():
            for kol in ("sted_id", "godssted_id"):
                if g.get(kol) is not None and _int(g[kol]) in Pset:
                    E.add(eid)
            ny = forv.godser.get(eid)
            gl = (None if g.get("sted_id") is None else str(g["sted_id"]),
                  None if g.get("godssted_id") is None else str(g["godssted_id"]))
            if ny is not None and tuple(ny) != gl:
                E.add(eid)
        self.E = sorted(E)

        # Sikkerhed: en detalje uden for de berørte fakta skal stå uændret i før-billedet.
        foer_det = set()
        for fid, nid in self.koblinger.items():
            d = (self.former.get(nid) or {}).get("detalje")
            if d is not None:
                foer_det.add((fid, d))
        Fset = set(self.F)
        for fid, d in forv.detaljer:
            if fid not in Fset and (fid, d) not in foer_det:
                raise _fejl(f"faktum {fid} får en detalje, men er ikke blandt de berørte fakta")


# ---------- blokkens dele ----------

def _hoved(inp, kald, forv, plan_sha, omfang) -> str:
    s = inp.sha
    return f"""-- Steder fase 4: datablok (genereret af tools/steder-fase4/generer.py; ret ikke i hånden).
-- Input sha256: afgoerelser {s['afgoerelser']} · samlet {s['samlet']} · afvigelser {s['afvigelser']} · foer {s['foer']}
-- plan.json sha256 {plan_sha}
-- {len(kald)} kald; {sum(1 for v in forv.saet.values() if v)} ændringssæt ventes (operation '{OPERATION}', ét pr. muterende kald).
-- Berørte: {len(omfang.P)} steder, {len(omfang.nye)} nye steder, {len(omfang.F)} fakta, {len(omfang.E)} godser.
-- Kør i ÉN transaktion som ejer: psql -X -1 -v ON_ERROR_STOP=1 [-f facit.sql] -f datablok.sql. Filen har ingen
-- BEGIN/COMMIT og ingen psql-metakommandoer; uden én transaktion stopper den med STEDER_FASE4_IKKE_EN_TRANSAKTION.
-- Tilstand: en ikke-tom pg_temp.steder_fase4_facit -> sammenlign; ingen facit-tabel og
-- app.steder_fase4_generalproeve = 'ja' -> skriv facit; ellers STEDER_FASE4_TILSTAND.
-- Udskriften (KVITTERING/FACIT) går direkte til en privat fil; kun den sidste linje (STEDER_FASE4_BEVIS) må vises.
"""


def _del1(uid: str) -> str:
    return f"""
-- 1. Transaktionsvagt, timeouts og aktør.
SELECT set_config('steder_fase4.transaktion', pg_current_xact_id()::text, true) IS NOT NULL AS transaktion;
DO {DO_TAG}
BEGIN
  IF coalesce(current_setting('steder_fase4.transaktion', true), '') IS DISTINCT FROM pg_current_xact_id()::text THEN
    RAISE EXCEPTION 'STEDER_FASE4_IKKE_EN_TRANSAKTION: kør filen i én transaktion (psql -1) — intet skrevet'
      USING ERRCODE = '25000';
  END IF;
  IF current_setting('standard_conforming_strings') IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION 'STEDER_FASE4_STANDARD_STRINGS: standard_conforming_strings skal være on — intet skrevet'
      USING ERRCODE = '22000';
  END IF;
END {DO_TAG};
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '110s';
-- Låst (#699): to_jsonb af double precision i change_event-snapshots og dermed facit afhænger af sessionen. 1 giver
-- korteste eksakte tal (prods server har 0 = 15 cifre, og fortryd fra sådan et snapshot afrunder koordinaten).
-- Tidszonen som prods server.
SET LOCAL extra_float_digits = 1;
SET LOCAL TimeZone = 'UTC';
SELECT set_config('request.jwt.claim.sub', {_lit(uid)}, true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO {DO_TAG}
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'STEDER_FASE4_AKTOER: uid''en i plan.json har ingen profil med rollen redaktion — intet skrevet'
      USING ERRCODE = '42501';
  END IF;
END {DO_TAG};
"""


def _del2() -> str:
    return f"""
-- 2. Tilstand og midlertidige tabeller.
DO {DO_TAG}
DECLARE v_n bigint;
BEGIN
  IF to_regclass('pg_temp.steder_fase4_id') IS NOT NULL OR to_regclass('pg_temp.steder_fase4_saet') IS NOT NULL THEN
    RAISE EXCEPTION 'STEDER_FASE4_TILSTAND: sessionen har allerede blokkens midlertidige tabeller — intet skrevet'
      USING ERRCODE = '55000';
  END IF;
  IF to_regclass('pg_temp.steder_fase4_facit') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM pg_temp.steder_fase4_facit' INTO v_n;
    IF v_n = 0 THEN
      RAISE EXCEPTION 'STEDER_FASE4_TILSTAND: facit-tabellen er tom — intet skrevet' USING ERRCODE = '55000';
    END IF;
    PERFORM set_config('steder_fase4.tilstand', 'sammenlign', true);
  ELSIF coalesce(current_setting('app.steder_fase4_generalproeve', true), '') = 'ja' THEN
    CREATE TEMP TABLE steder_fase4_facit (kald int NOT NULL, tabel text NOT NULL, op text NOT NULL,
                                          noegle text NOT NULL, digest text NOT NULL) ON COMMIT DROP;
    PERFORM set_config('steder_fase4.tilstand', 'skriv', true);
  ELSE
    RAISE EXCEPTION 'STEDER_FASE4_TILSTAND: hverken facit (sammenlign) eller generalprøve-flaget (skriv) — intet skrevet'
      USING ERRCODE = '55000';
  END IF;
  -- rum: 'sted' eller 'form'. Stedernes og formernes id'er kommer fra hver sin sekvens: entydigt pr. rum.
  CREATE TEMP TABLE steder_fase4_id (noegle text PRIMARY KEY, id bigint NOT NULL,
                                     rum text NOT NULL CHECK (rum IN ('sted', 'form')), UNIQUE (rum, id)) ON COMMIT DROP;
  CREATE TEMP TABLE steder_fase4_saet (kald int PRIMARY KEY, afgoerelse text NOT NULL, saet bigint UNIQUE) ON COMMIT DROP;
END {DO_TAG};
"""


def _del3(omfang) -> str:
    return f"""
-- 3. Låse: fortryd/slet-låsen delt -> strukturlåsen -> godser, steder og fakta, hver i stigende id-orden.
DO {DO_TAG}
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
  PERFORM 1 FROM public.estate e WHERE e.id = ANY ({_ider(omfang.E)}) ORDER BY e.id FOR NO KEY UPDATE;
  PERFORM 1 FROM public.place p WHERE p.id = ANY ({_ider(omfang.P)}) ORDER BY p.id FOR UPDATE;
  PERFORM 1 FROM public.fact f WHERE f.id = ANY ({_ider(omfang.F)}) ORDER BY f.id FOR NO KEY UPDATE;
END {DO_TAG};
"""


def _diff(kode: str, del_: str, akt: str, forv: str, kolonner: str, id_kol: str) -> str:
    """Mængde-diff i begge retninger (multimængde); afvigelse -> RAISE med del og mindste id."""
    return f"""  SELECT count(*), min(d.{id_kol}) INTO v_n, v_x FROM (
    (SELECT {kolonner} FROM ({akt}) a EXCEPT ALL SELECT {kolonner} FROM {forv})
    UNION ALL
    (SELECT {kolonner} FROM {forv} EXCEPT ALL SELECT {kolonner} FROM ({akt}) a)) d;
  IF v_n > 0 THEN
    RAISE EXCEPTION '{kode}: {del_} %', v_x USING ERRCODE = '40001';
  END IF;"""


def _uden(vals: str, kol: str, arr: str) -> str:
    """(VALUES …) AS v(…) uden de rækker, hvis kol står i arr (en variabel i den omsluttende DO)."""
    return f"(SELECT * FROM {vals} WHERE NOT ({kol} = ANY({arr}))) AS v"


def _del4(omfang, udeluk: list | None = None) -> str:
    """Før-billedet. Fortryd (tools/steder-fase4/fortryd.py) genbruger den: udeluk er en ikke-tom liste af sæt-id'er, hvis
    rækker (ændret af andre afgørelser) ikke sammenlignes. None giver den uændrede blok."""
    P = set(omfang.P)
    F = set(omfang.F)
    Parr, Farr, Earr = _ider(omfang.P), _ider(omfang.F), _ider(omfang.E)
    st = [[_id(i), _lit(s.get("navn")), _lit(s.get("type")), _id(s.get("parent_id")), _tal(s.get("lat")),
           _tal(s.get("lon")), _lit(s.get("wikidata_qid"))]
          for i, s in sorted(omfang.steder.items()) if i in P]
    v_st = _values([("id", "bigint"), ("navn", "text"), ("type", "text"), ("parent_id", "bigint"),
                    ("lat", "double precision"), ("lon", "double precision"), ("qid", "text")], st)
    boern = [[_id(i), _id(s["parent_id"])] for i, s in sorted(omfang.steder.items())
             if s.get("parent_id") is not None and _int(s["parent_id"]) in P]
    v_boern = _values([("id", "bigint"), ("parent_id", "bigint")], boern)
    godser = [[_id(i), _id(g.get("sted_id")), _id(g.get("godssted_id"))] for i, g in sorted(omfang.godser.items())
              if i in set(omfang.E) or (g.get("sted_id") is not None and _int(g["sted_id"]) in P)
              or (g.get("godssted_id") is not None and _int(g["godssted_id"]) in P)]
    v_godser = _values([("id", "bigint"), ("sted_id", "bigint"), ("godssted_id", "bigint")], godser)
    fakta = [[_id(i), _id(f.get("sted_id")), _lit(f.get("subjekt_type")), _id(f.get("subjekt_id"))]
             for i, f in sorted(omfang.fakta.items()) if i in F]
    v_fakta = _values([("id", "bigint"), ("sted_id", "bigint"), ("subjekt_type", "text"), ("subjekt_id", "bigint")],
                      fakta)
    former = [[_id(i), _id(n["place_id"]), _lit(n["navneform"]), _lit(n.get("detalje")), _bool(n.get("opslag"))]
              for i, n in sorted(omfang.former.items()) if _int(n["place_id"]) in P]
    v_former = _values([("id", "bigint"), ("place_id", "bigint"), ("navneform", "text"), ("detalje", "text"),
                        ("opslag", "boolean")], former)
    formsteder = {i for i, n in omfang.former.items() if _int(n["place_id"]) in P}
    kobl = [[_id(fid), _id(nid)] for fid, nid in sorted(omfang.koblinger.items()) if fid in F or nid in formsteder]
    v_kobl = _values([("fact_id", "bigint"), ("navneform_id", "bigint")], kobl)
    synl = [[_id(i), _bool(f.get("offentlig"))] for i, f in sorted(omfang.fakta.items()) if i in F]
    v_synl = _values([("id", "bigint"), ("offentlig", "boolean")], synl)
    k = "STEDER_FASE4_FOERBILLEDE"
    deklar = forbered = ""
    akt = lambda q, kol, arr: q
    if udeluk:
        v_st = _uden(v_st, "v.id", "v_xp")
        v_boern = _uden(v_boern, "v.id", "v_xp")
        v_godser = _uden(v_godser, "v.id", "v_xe")
        v_fakta = _uden(v_fakta, "v.id", "v_xf")
        v_former = _uden(v_former, "v.id", "v_xn")
        v_kobl = _uden(v_kobl, "v.fact_id", "v_xk")
        v_synl = _uden(v_synl, "v.id", "v_xf")
        akt = lambda q, kol, arr: f"SELECT * FROM ({q}) q WHERE NOT (q.{kol} = ANY({arr}))"
        deklar = " v_xp bigint[]; v_xe bigint[]; v_xf bigint[]; v_xn bigint[]; v_xk bigint[];"
        liste = "ARRAY[" + ",".join(str(s) for s in sorted(set(udeluk))) + "]::bigint[]"
        forbered = f"""
  SELECT coalesce(array_agg(DISTINCT (ce.row_pk->>'id')::bigint) FILTER (WHERE ce.tabel = 'place'), '{{}}'),
         coalesce(array_agg(DISTINCT (ce.row_pk->>'id')::bigint) FILTER (WHERE ce.tabel = 'estate'), '{{}}'),
         coalesce(array_agg(DISTINCT (ce.row_pk->>'id')::bigint) FILTER (WHERE ce.tabel = 'fact'), '{{}}'),
         coalesce(array_agg(DISTINCT (ce.row_pk->>'id')::bigint) FILTER (WHERE ce.tabel = 'place_navneform'), '{{}}'),
         coalesce(array_agg(DISTINCT (ce.row_pk->>'fact_id')::bigint) FILTER (WHERE ce.tabel = 'fact_stedform'), '{{}}')
    INTO v_xp, v_xe, v_xf, v_xn, v_xk
    FROM public.change_event ce WHERE ce.change_set_id = ANY({liste});"""
    return f"""
-- 4. Før-billedet under låsene: hver afvigelse fra foer.json stopper blokken, før noget er skrevet.
DO {DO_TAG}
DECLARE v_n bigint; v_x bigint;{deklar}
BEGIN{forbered}
  SELECT count(*), min(v.id) INTO v_n, v_x FROM {v_st} LEFT JOIN public.place p ON p.id = v.id
   WHERE p.id IS NULL
      OR (p.navn, p.type, p.parent_id, p.wikidata_qid) IS DISTINCT FROM (v.navn, v.type, v.parent_id, v.qid)
      OR NOT coalesce((p.lat IS NULL AND v.lat IS NULL) OR abs(p.lat - v.lat) < {TOLERANCE_GRADER}, false)
      OR NOT coalesce((p.lon IS NULL AND v.lon IS NULL) OR abs(p.lon - v.lon) < {TOLERANCE_GRADER}, false);
  IF v_n > 0 THEN
    RAISE EXCEPTION '{k}: sted %', v_x USING ERRCODE = '40001';
  END IF;
{_diff(k, 'boern', akt(f"SELECT p.id, p.parent_id FROM public.place p WHERE p.parent_id = ANY ({Parr})", 'id', 'v_xp'), v_boern, 'id, parent_id', 'id')}
{_diff(k, 'godser', akt(f"SELECT e.id, e.sted_id, e.godssted_id FROM public.estate e WHERE e.id = ANY ({Earr}) OR e.sted_id = ANY ({Parr}) OR e.godssted_id = ANY ({Parr})", 'id', 'v_xe'), v_godser, 'id, sted_id, godssted_id', 'id')}
{_diff(k, 'fakta', akt(f"SELECT f.id, f.sted_id, f.subjekt_type, f.subjekt_id FROM public.fact f WHERE f.id = ANY ({Farr}) OR f.sted_id = ANY ({Parr})", 'id', 'v_xf'), v_fakta, 'id, sted_id, subjekt_type, subjekt_id', 'id')}
{_diff(k, 'navneformer', akt(f"SELECT n.id, n.place_id, n.navneform, n.detalje, n.opslag FROM public.place_navneform n WHERE n.place_id = ANY ({Parr})", 'id', 'v_xn'), v_former, 'id, place_id, navneform, detalje, opslag', 'id')}
{_diff(k, 'koblinger', akt(f"SELECT s.fact_id, s.navneform_id FROM public.fact_stedform s WHERE s.fact_id = ANY ({Farr}) OR s.navneform_id IN (SELECT n.id FROM public.place_navneform n WHERE n.place_id = ANY ({Parr}))", 'fact_id', 'v_xk'), v_kobl, 'fact_id, navneform_id', 'fact_id')}
  SELECT count(*), min(v.id) INTO v_n, v_x FROM {v_synl} LEFT JOIN public.fact f ON f.id = v.id
   WHERE f.id IS NULL OR public.entitet_offentlig(f.subjekt_type, f.subjekt_id) IS DISTINCT FROM v.offentlig;
  IF v_n > 0 THEN
    RAISE EXCEPTION '{k}: synlighed %', v_x USING ERRCODE = '40001';
  END IF;
END {DO_TAG};
"""


def _kald_sql(k, ref: _Ref) -> str:
    a = k.args
    if k.fn == "red_opret_sted":
        return (f"public.red_opret_sted(p_navn => {_lit(a.get('p_navn'))}, p_type => {_lit(a.get('p_type'))}, "
                f"p_parent_id => {ref.sted(a.get('p_parent_id'))})")
    if k.fn == "red_ret_sted":
        return (f"public.red_ret_sted(p_id => {ref.sted(a['p_id'])}, p_navn => {_lit(a.get('p_navn'))}, "
                f"p_type => {_lit(a.get('p_type'))}, p_parent_id => {ref.sted(a.get('p_parent_id'))})")
    if k.fn == "red_sammenlaeg_sted":
        return (f"public.red_sammenlaeg_sted(p_fra => {ref.sted(a['p_fra'])}, p_til => {ref.sted(a['p_til'])}, "
                f"p_detalje => {_lit(a.get('p_detalje'))}, p_opslag => {_bool(a.get('p_opslag', True))})")
    if k.fn == "red_flyt_fakta_sted":
        ids = [_int(x) for x in a["p_fact_ids"]]
        arr = "ARRAY[" + ",".join(str(x) for x in ids) + "]::bigint[]"
        return (f"public.red_flyt_fakta_sted(p_fact_ids => {arr}, p_til => {ref.sted(a['p_til'])}, "
                f"p_navneform => {_lit(a.get('p_navneform'))}, p_detalje => {_lit(a.get('p_detalje'))})")
    raise _fejl(f"kald {k.nr}: ukendt writer")


def _retur_sql(k, r: dict, ref: _Ref) -> tuple:
    """(forventet jsonb uden koordinat, koordinatkontrol eller None)."""
    def obj(par):
        return "jsonb_build_object(" + ", ".join(f"'{n}', {v}" for n, v in par) + ")"
    if k.fn == "red_opret_sted":
        return obj([("id", ref.sted(r["id"])), ("ny", _bool(r["ny"]))]), None
    if k.fn == "red_ret_sted":
        return obj([("id", ref.sted(r["id"])), ("gammel_navneform_id", ref.form(r.get("gammel_navneform_id")))]), None
    if k.fn == "red_flyt_fakta_sted":
        slet = r.get("slettet_relativt") or []
        arr = "jsonb_build_array(" + ", ".join(ref.sted(x) for x in slet) + ")"
        return obj([("flyttet", _heltal(r["flyttet"])), ("navneform_id", ref.form(r.get("navneform_id"))),
                    ("slettet_relativt", arr)]), None
    if k.fn == "red_sammenlaeg_sted":
        par = [(n, _heltal(r[n])) for n in ("flyttet_fakta", "flyttet_godser", "flyttet_boern", "flyttet_maerker",
                                            "navneformer")]
        par.append(("navneform_id", ref.form(r.get("navneform_id"))))
        if r.get("opslag_aendret"):
            par.append(("opslag_aendret", "true"))
        ko = r.get("koordinat")
        if ko is None:
            kontrol = "jsonb_typeof(v_r->'koordinat') IS DISTINCT FROM 'null'"
        else:
            kontrol = (f"NOT coalesce(abs((v_r->'koordinat'->>'afstand_km')::numeric - {_numeric(ko['afstand_km'])}) "
                       f"< {TOLERANCE_KM}, false) OR (v_r->'koordinat') - 'afstand_km' <> '{{}}'::jsonb")
        return obj(par), kontrol
    raise _fejl(f"kald {k.nr}: ukendt writer")


def _kald_blok(k, af: int, forv, ref: _Ref, uid: str) -> str:
    n = k.nr
    vent_saet = bool(forv.saet[k.nr])
    forv_r, ko = _retur_sql(k, forv.retur[k.nr], ref)
    noegle = k.noegle_ud if (k.fn == "red_opret_sted" and forv.retur[k.nr].get("ny")) else None
    sted_binding = (f"v_k := {_lit(noegle)};" if noegle is not None else "v_k := NULL;")
    ko_sql = "" if ko is None else f"""
  IF {ko} THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n} retur (koordinat) %', v_r::text USING ERRCODE = '40001';
  END IF;"""
    return f"""-- KALD {n}/{af} {k.fn}
DO {DO_TAG}
DECLARE v_r jsonb; v_forv jsonb; v_cs bigint; v_n bigint; v_e record; v_k text; v_sted_bundet boolean := false;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  IF coalesce(current_setting('app.change_set_id', true), '') <> '' THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n}: ændringssættet er ikke nulstillet' USING ERRCODE = '55000';
  END IF;
  v_r := {_kald_sql(k, ref)};
  v_cs := nullif(current_setting('app.change_set_id', true), '')::bigint;
  IF (v_cs IS NOT NULL) IS DISTINCT FROM {_bool(vent_saet)} THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n} saet (ventede {"et" if vent_saet else "intet"})' USING ERRCODE = '40001';
  END IF;
  IF v_cs IS NOT NULL AND (EXISTS (SELECT 1 FROM pg_temp.steder_fase4_saet s WHERE s.saet = v_cs)
     OR NOT EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.id = v_cs AND cs.operation = '{OPERATION}'
                     AND cs.actor_id = {_lit(uid)}::uuid AND cs.reverterer_id IS NULL)) THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n}: sæt % er ikke et nyt steder-sæt fra redaktøren', v_cs USING ERRCODE = '40001';
  END IF;
  -- Nye id'er bindes til deres nøgle ved første INSERT-hændelse (seq-orden), før referencerne oversættes.
  FOR v_e IN SELECT ce.tabel, ce.row_pk, ce.efter FROM public.change_event ce
              WHERE ce.change_set_id = v_cs AND ce.op = 'INSERT' AND ce.tabel IN ('place', 'place_navneform')
              ORDER BY ce.seq, ce.id LOOP
    IF v_e.tabel = 'place' THEN
      {sted_binding}
      IF v_k IS NULL OR v_sted_bundet THEN
        RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n}: uventet nyt sted %', v_e.row_pk->>'id' USING ERRCODE = '40001';
      END IF;
      v_sted_bundet := true;
    ELSE
      v_k := 'nf:' || coalesce((SELECT i.noegle FROM pg_temp.steder_fase4_id i
                                 WHERE i.rum = 'sted' AND i.id = (v_e.efter->>'place_id')::bigint), v_e.efter->>'place_id')
             || '|' || private.stedform_norm(v_e.efter->>'navneform');
    END IF;
    IF EXISTS (SELECT 1 FROM pg_temp.steder_fase4_id i WHERE i.noegle = v_k) THEN
      RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n}: en nøgle bindes to gange (id %)', v_e.row_pk->>'id' USING ERRCODE = '40001';
    END IF;
    INSERT INTO pg_temp.steder_fase4_id(noegle, id, rum)
    VALUES (v_k, (v_e.row_pk->>'id')::bigint, CASE WHEN v_e.tabel = 'place' THEN 'sted' ELSE 'form' END);
  END LOOP;
  INSERT INTO pg_temp.steder_fase4_saet(kald, afgoerelse, saet) VALUES ({n}, {_lit(str(k.afgoerelse))}, v_cs);
  v_forv := {forv_r};
  IF (v_r - 'koordinat') IS DISTINCT FROM v_forv THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n} retur %, ventede %', v_r::text, v_forv::text USING ERRCODE = '40001';
  END IF;{ko_sql}
  -- Facit: sættets hændelser som (tabel, op, naturlig nøgle, digest) efter id-udskiftningen.
  IF current_setting('steder_fase4.tilstand') = 'skriv' THEN
    INSERT INTO pg_temp.steder_fase4_facit(kald, tabel, op, noegle, digest)
    SELECT {n}, x.tabel, x.op, x.noegle, x.digest FROM ({FACIT_HAENDELSER_SQL}) x;
  ELSE
    SELECT count(*) INTO v_n FROM (
      (SELECT f.tabel, f.op, f.noegle, f.digest FROM pg_temp.steder_fase4_facit f WHERE f.kald = {n}
       EXCEPT ALL SELECT x.tabel, x.op, x.noegle, x.digest FROM ({FACIT_HAENDELSER_SQL}) x)
      UNION ALL
      (SELECT x.tabel, x.op, x.noegle, x.digest FROM ({FACIT_HAENDELSER_SQL}) x
       EXCEPT ALL SELECT f.tabel, f.op, f.noegle, f.digest FROM pg_temp.steder_fase4_facit f WHERE f.kald = {n})) d;
    IF v_n > 0 THEN
      RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald {n} facit (% afvigelser)', v_n USING ERRCODE = '40001';
    END IF;
  END IF;
  PERFORM set_config('app.change_set_id', '', true);
END {DO_TAG};
"""


def _del6(omfang, forv, ref: _Ref) -> str:
    k = "STEDER_FASE4_EFTER"
    st = []
    for pid in omfang.P:
        if str(pid) not in forv.steder:
            raise _fejl(f"sted {pid} er berørt, men har ingen forventning i planen")
        s = forv.steder[str(pid)]
        if s is None:  # slettet
            st.append([_id(pid), "NULL", "NULL", "NULL", "false"])
        else:
            st.append([_id(pid), _lit(s["navn"]), _lit(s["type"]), ref.sted(s["parent"]), "true"])
    for r in omfang.nye:
        s = forv.steder[r]
        if s is None:
            raise _fejl("et nyt sted slettes igen i samme kørsel")
        st.append([ref.sted(r), _lit(s["navn"]), _lit(s["type"]), ref.sted(s["parent"]), "true"])
    v_st = _values([("id", "bigint"), ("navn", "text"), ("type", "text"), ("parent_id", "bigint"),
                    ("finnes", "boolean")], st)
    fakta = [[_id(fid), ref.sted(forv.fakta.get(fid))] for fid in omfang.F]
    v_fakta = _values([("id", "bigint"), ("sted_id", "bigint")], fakta)
    godser = []
    for eid in omfang.E:
        g = forv.godser[eid]
        godser.append([_id(eid), ref.sted(g[0]), ref.sted(g[1])])
    v_godser = _values([("id", "bigint"), ("sted_id", "bigint"), ("godssted_id", "bigint")], godser)
    ejere = {str(p) for p in omfang.P} | set(omfang.nye)
    for suf in [f["id"] for f in forv.navneformer.values()]:
        if isinstance(suf, str) and SUFFIKS.search(suf):
            raise _fejl("en ny navneform fik en nøgle med #-suffiks; blokken kan ikke binde den entydigt")
    former = [[ref.form(f["id"]), ref.sted(ejer), _lit(f["navneform"]), _lit(f["detalje"]), _bool(f["opslag"])]
              for (ejer, _n), f in sorted(forv.navneformer.items()) if ejer in ejere]
    v_former = _values([("id", "bigint"), ("place_id", "bigint"), ("navneform", "text"), ("detalje", "text"),
                        ("opslag", "boolean")], former)
    Fset = set(omfang.F)
    kobl = [[_id(fid), ref.form(forv.navneformer[tuple(ej)]["id"])]
            for fid, ej in sorted(forv.koblinger.items()) if fid in Fset]
    v_kobl = _values([("fact_id", "bigint"), ("navneform_id", "bigint")], kobl)
    det = [[_id(fid), _lit(d)] for fid, d in sorted(forv.detaljer) if fid in Fset]
    v_det = _values([("fact_id", "bigint"), ("detalje", "text")], det)
    Parr, Farr = _ider(omfang.P), _ider(omfang.F)
    nye_ider = "(SELECT i.id FROM pg_temp.steder_fase4_id i WHERE i.rum = 'sted')"
    return f"""
-- 6. Udsatte vagter nu, derefter eftertilstanden mod planens forventning.
SET CONSTRAINTS ALL IMMEDIATE;
DO {DO_TAG}
DECLARE v_n bigint; v_x bigint;
BEGIN
  SELECT count(*), min(coalesce(v.id, 0)) INTO v_n, v_x FROM {v_st} LEFT JOIN public.place p ON p.id = v.id
   WHERE v.id IS NULL OR (p.id IS NOT NULL) IS DISTINCT FROM v.finnes
      OR (v.finnes AND (p.navn, p.type, p.parent_id) IS DISTINCT FROM (v.navn, v.type, v.parent_id));
  IF v_n > 0 THEN
    RAISE EXCEPTION '{k}: steder %', v_x USING ERRCODE = '40001';
  END IF;
  SELECT count(*), min(v.id) INTO v_n, v_x FROM {v_fakta} LEFT JOIN public.fact f ON f.id = v.id
   WHERE f.id IS NULL OR v.sted_id IS NULL OR f.sted_id IS DISTINCT FROM v.sted_id;
  IF v_n > 0 THEN
    RAISE EXCEPTION '{k}: fakta %', v_x USING ERRCODE = '40001';
  END IF;
  SELECT count(*), min(f.id) INTO v_n, v_x FROM public.fact f
   WHERE (f.sted_id = ANY ({Parr}) OR f.sted_id IN {nye_ider}) AND NOT f.id = ANY ({Farr});
  IF v_n > 0 THEN
    RAISE EXCEPTION '{k}: fakta (uventet faktum %)', v_x USING ERRCODE = '40001';
  END IF;
  SELECT count(*), min(v.id) INTO v_n, v_x FROM {v_godser} LEFT JOIN public.estate e ON e.id = v.id
   WHERE e.id IS NULL OR (e.sted_id, e.godssted_id) IS DISTINCT FROM (v.sted_id, v.godssted_id);
  IF v_n > 0 THEN
    RAISE EXCEPTION '{k}: godser %', v_x USING ERRCODE = '40001';
  END IF;
{_diff(k, 'navneformer', f"SELECT n.id, n.place_id, n.navneform, n.detalje, n.opslag FROM public.place_navneform n WHERE n.place_id = ANY ({Parr}) OR n.place_id IN {nye_ider}", v_former, 'id, place_id, navneform, detalje, opslag', 'id')}
{_diff(k, 'koblinger', f"SELECT s.fact_id, s.navneform_id FROM public.fact_stedform s WHERE s.fact_id = ANY ({Farr})", v_kobl, 'fact_id, navneform_id', 'fact_id')}
{_diff(k, 'detaljer', f"SELECT d.fact_id, d.detalje FROM public.fact_steddetalje d WHERE d.fact_id = ANY ({Farr})", v_det, 'fact_id, detalje', 'fact_id')}
END {DO_TAG};
"""


def _offentlige(omfang, forv) -> list:
    Fset = set(omfang.F)
    return [[_id(fid), _lit(d)] for fid, d in sorted(forv.offentlige) if fid in Fset]


def _del7(omfang, forv) -> str:
    v_off = _values([("fact_id", "bigint"), ("detalje", "text")], _offentlige(omfang, forv))
    akt = (f"SELECT d.fact_id, d.detalje FROM public.fact_steddetalje d JOIN public.fact f ON f.id = d.fact_id "
           f"WHERE d.fact_id = ANY ({_ider(omfang.F)}) AND public.entitet_offentlig(f.subjekt_type, f.subjekt_id)")
    return f"""
-- 7. GDPR, privilegeret: den offentlige del af (fact_id, detalje) er præcis planens offentlige forventning.
DO {DO_TAG}
DECLARE v_n bigint; v_x bigint;
BEGIN
{_diff('STEDER_FASE4_EFTER', 'gdpr', akt, v_off, 'fact_id, detalje', 'fact_id')}
END {DO_TAG};
"""


def _del8(omfang, forv, uid: str) -> str:
    v_off = _values([("fact_id", "bigint"), ("detalje", "text")], _offentlige(omfang, forv))
    akt = f"SELECT d.fact_id, d.detalje FROM public.fact_steddetalje d WHERE d.fact_id = ANY ({_ider(omfang.F)})"
    return f"""
-- 8. GDPR som anon: tom claim, rollen anon, viewet for de berørte fakta mod literaler (anon ser ingen midlertidige tabeller).
SELECT set_config('request.jwt.claim.sub', '', true) = '' AS claim_tom;
SET LOCAL ROLE anon;
DO {DO_TAG}
DECLARE v_n bigint; v_x bigint;
BEGIN
{_diff('STEDER_FASE4_EFTER', 'anon', akt, v_off, 'fact_id, detalje', 'fact_id')}
END {DO_TAG};
RESET ROLE;
SELECT set_config('request.jwt.claim.sub', {_lit(uid)}, true) IS NOT NULL AS aktoer;
"""


def _del9_10(inp, kald, forv, plan_sha, uid, omfang) -> str:
    s = inp.sha
    n_saet = sum(1 for v in forv.saet.values() if v)
    n_det = sum(1 for fid, _ in forv.detaljer if fid in set(omfang.F))
    n_off = len(_offentlige(omfang, forv))
    return f"""
-- 9. Slutkontrol, kvittering og (skrive-tilstand) facit.
DO {DO_TAG}
DECLARE v_n bigint;
BEGIN
  IF (SELECT count(*) FROM pg_temp.steder_fase4_saet) <> {len(kald)}
     OR (SELECT count(saet) FROM pg_temp.steder_fase4_saet) <> {n_saet} THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: kald/saet-regnskabet passer ikke' USING ERRCODE = '40001';
  END IF;
  SELECT count(*) INTO v_n FROM pg_temp.steder_fase4_facit f WHERE f.kald NOT BETWEEN 1 AND {len(kald)};
  IF v_n > 0 THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: facit har % hændelser uden for kaldene', v_n USING ERRCODE = '40001';
  END IF;
  IF coalesce(current_setting('app.change_set_id', true), '') <> ''
     OR current_setting('request.jwt.claim.sub', true) IS DISTINCT FROM {_lit(uid)} THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: sessionens sæt eller aktør er ikke som ventet' USING ERRCODE = '40001';
  END IF;
END {DO_TAG};
SELECT format('STEDER_FASE4_KVITTERING %s %s %s %s %s %s', s.kald, s.afgoerelse, s.saet, cs.actor_id,
              to_char(cs.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
              coalesce((SELECT {HAENDELSE_DIGEST_SQL} FROM public.change_event WHERE change_set_id = s.saet), '-')) AS kvittering
  FROM pg_temp.steder_fase4_saet s JOIN public.change_set cs ON cs.id = s.saet ORDER BY s.kald;
SELECT format('STEDER_FASE4_FACIT %s %s %s %s %s', f.kald, f.tabel, f.op, f.noegle, f.digest) AS facit
  FROM pg_temp.steder_fase4_facit f
 WHERE current_setting('steder_fase4.tilstand') = 'skriv'
 ORDER BY f.kald, f.tabel, f.op, f.noegle, f.digest;
-- 10. Beviset (sidste linje).
SELECT format('STEDER_FASE4_BEVIS tilstand=%s input={s['afgoerelser']},{s['samlet']},{s['afvigelser']},{s['foer']} plan={plan_sha} kald={len(kald)} saet=%s foerste=%s sidste=%s detaljer={n_det} offentlige={n_off}',
              current_setting('steder_fase4.tilstand'),
              (SELECT count(saet) FROM pg_temp.steder_fase4_saet),
              coalesce((SELECT saet::text FROM pg_temp.steder_fase4_saet WHERE saet IS NOT NULL ORDER BY kald LIMIT 1), '-'),
              coalesce((SELECT saet::text FROM pg_temp.steder_fase4_saet WHERE saet IS NOT NULL ORDER BY kald DESC LIMIT 1), '-')) AS bevis;
"""


def byg_blok(inp, kald: list, forv, plan_sha: str) -> str:
    uid = inp.redaktoer_uid
    if not UUID.match(uid or ""):
        raise _fejl("redaktør-uid'en er ikke en kanonisk UUID")
    if not re.fullmatch(r"[0-9a-f]{64}", plan_sha or ""):
        raise _fejl("plan-sha'en er ikke en sha256")
    for v in inp.sha.values():
        if not re.fullmatch(r"[0-9a-f]{64}", v):
            raise _fejl("en input-sha er ikke en sha256")
    genbrug = {}
    for k in kald:
        r = forv.retur[k.nr]
        if k.fn == "red_opret_sted" and not r.get("ny"):
            genbrug[k.noegle_ud] = r["id"]
    ref = _Ref(genbrug)
    omfang = _Omfang(inp, kald, forv, ref)
    dele = [_hoved(inp, kald, forv, plan_sha, omfang), _del1(uid), _del2(), _del3(omfang), _del4(omfang),
            "\n-- 5. Kaldene, ét pr. DO; hvert kald får sit eget ændringssæt (eller intet, når planen siger det).\n"]
    dele += [_kald_blok(k, len(kald), forv, ref, uid) for k in kald]
    dele += [_del6(omfang, forv, ref), _del7(omfang, forv), _del8(omfang, forv, uid),
             _del9_10(inp, kald, forv, plan_sha, uid, omfang)]
    return "".join(dele)
