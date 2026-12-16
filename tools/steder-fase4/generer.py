"""Steder fase 4: generatorens CLI (kun stdlib; kør med python3 -I).

  generer.py <afgørelser> <samlet> <afvigelser> <foer.json> <ud-mappe> <redaktør-uid>
      skriver plan.json, datablok.sql og deres .sha256 (»<sha>  <navn>«) privat og udskriver kun de to shaer
      (plan.json først, så datablok.sql);
  generer.py --facit <psql-udskrift> <facit.json>
      omdanner STEDER_FASE4_FACIT-linjerne fra generalprøvens udskrift (skrive-tilstand) til facit.json;
  generer.py --facit-sql <facit.json> <facit.sql>
      skriver facit.sql: transaktionsvagt, CREATE TEMP TABLE pg_temp.steder_fase4_facit(...) og INSERT, uden
      metakommandoer. Køres i samme psql -1 som datablok.sql (før den).

Alle ud-stier skal ligge under den private rod og uden for ethvert git-checkout (STEDER_FASE4_STI); intet overskrives.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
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
sim = _laes_modul("steder_fase4_simuler", "simuler.py")
blok = _laes_modul("steder_fase4_sqlblok", "sqlblok.py")

FACIT_LINJE = re.compile(r"^STEDER_FASE4_FACIT (\d+) ([a-z_]+) (INSERT|UPDATE|DELETE) (.+) ([0-9a-f]{32})$")
BEVIS = re.compile(r"^STEDER_FASE4_BEVIS tilstand=(skriv|sammenlign) input=\S+ plan=([0-9a-f]{64}) kald=(\d+) .*$")


def _fejl(tekst: str) -> SystemExit:
    return SystemExit(f"STEDER_FASE4_FACIT: {tekst}")


# ---------- plan.json ----------

def plan_dict(inp, kald, poster, forv) -> dict:
    """Plan som JSON-venlig struktur (sorterede nøgler, mængder som sorterede lister, ingen tidsstempler)."""
    fv = {
        "saet": {str(n): v for n, v in sorted(forv.saet.items())},
        "retur": {str(n): v for n, v in sorted(forv.retur.items())},
        "steder": forv.steder,
        "fakta": {str(f): s for f, s in sorted(forv.fakta.items())},
        "navneformer": [{"ejer": e, "norm": n, **v} for (e, n), v in sorted(forv.navneformer.items())],
        "koblinger": {str(f): list(v) for f, v in sorted(forv.koblinger.items())},
        "detaljer": sorted([f, d] for f, d in forv.detaljer),
        "offentlige": sorted([f, d] for f, d in forv.offentlige),
        "godser": {str(e): list(v) for e, v in sorted(forv.godser.items())},
    }
    return {
        "input_sha": dict(sorted(inp.sha.items())),
        "redaktoer_uid": inp.redaktoer_uid,
        "afgoerelser": {str(a): p for a, p in poster.items()},
        "kald": [{"nr": k.nr, "afgoerelse": k.afgoerelse, "fn": k.fn, "args": k.args, "noegle_ud": k.noegle_ud}
                 for k in kald],
        "forventet": fv,
    }


def plan_bytes(plan: dict) -> bytes:
    return (json.dumps(plan, ensure_ascii=False, sort_keys=True, indent=1) + "\n").encode("utf-8")


def generer(afg, saml, afv, foer, ud, uid) -> tuple:
    ud = ind.sti_privat(Path(ud))
    navne = ("plan.json", "plan.json.sha256", "datablok.sql", "datablok.sql.sha256")
    for n in navne:
        p = ud / n
        if p.exists() or p.is_symlink():
            raise SystemExit(f"STEDER_FASE4_STI: filen findes allerede: {p}")
    inp = ind.laes_input(Path(afg), Path(saml), Path(afv), Path(foer), uid)
    kald, poster = opl.oploes(inp)
    forv = sim.simuler(inp, kald)
    pb = plan_bytes(plan_dict(inp, kald, poster, forv))
    plan_sha = hashlib.sha256(pb).hexdigest()
    sql = blok.byg_blok(inp, kald, forv, plan_sha).encode("utf-8")
    if ind.skriv_privat(ud / "plan.json", pb) != plan_sha:
        raise SystemExit("STEDER_FASE4_STI: plan.json blev ikke skrevet som beregnet")
    ind.skriv_privat(ud / "plan.json.sha256", f"{plan_sha}  plan.json\n".encode())
    blok_sha = ind.skriv_privat(ud / "datablok.sql", sql)
    ind.skriv_privat(ud / "datablok.sql.sha256", f"{blok_sha}  datablok.sql\n".encode())
    return plan_sha, blok_sha


# ---------- facit ----------

def facit_fra_udskrift(tekst: str) -> dict:
    linjer = [l for l in tekst.splitlines() if l.strip()]
    if not linjer:
        raise _fejl("udskriften er tom")
    m = BEVIS.match(linjer[-1])
    if not m:
        raise _fejl("sidste linje er ikke STEDER_FASE4_BEVIS")
    if m.group(1) != "skriv":
        raise _fejl("beviset er ikke fra skrive-tilstand (generalprøven)")
    if sum(1 for l in linjer if l.startswith("STEDER_FASE4_BEVIS")) != 1:
        raise _fejl("udskriften har mere end én bevislinje")
    haendelser = []
    for l in linjer:
        if "STEDER_FASE4_FACIT" not in l:
            continue
        f = FACIT_LINJE.match(l)
        if not f:
            raise _fejl("en linje med FACIT har ikke formatet <kald> <tabel> <op> <noegle> <digest>")
        haendelser.append({"kald": int(f.group(1)), "tabel": f.group(2), "op": f.group(3), "noegle": f.group(4),
                           "digest": f.group(5)})
    if not haendelser:
        raise _fejl("udskriften har ingen FACIT-linjer")
    return {"plan": m.group(2), "kald": int(m.group(3)), "bevis": linjer[-1], "haendelser": haendelser}


def facit_json_bytes(facit: dict) -> bytes:
    return (json.dumps(facit, ensure_ascii=False, sort_keys=True, indent=1) + "\n").encode("utf-8")


def facit_sql(facit: dict) -> str:
    if not isinstance(facit.get("plan"), str) or not re.fullmatch(r"[0-9a-f]{64}", facit["plan"]):
        raise _fejl("facit.json's plan er ikke en sha256")
    raekker = []
    for h in facit["haendelser"]:
        if not isinstance(h["kald"], int) or isinstance(h["kald"], bool) or h["kald"] < 1:
            raise _fejl("ugyldigt kaldnummer")
        if not re.fullmatch(r"[a-z_]+", h["tabel"]) or h["op"] not in ("INSERT", "UPDATE", "DELETE") \
                or not re.fullmatch(r"[0-9a-f]{32}", h["digest"]):
            raise _fejl("ugyldig hændelse i facit.json")
        if not isinstance(h["noegle"], str) or re.search(r"[\r\n]", h["noegle"]):
            raise _fejl("en nøgle i facit.json er ikke en enkelt linje")
        raekker.append(f"({h['kald']}, '{h['tabel']}', '{h['op']}', {blok._lit(h['noegle'])}, '{h['digest']}')")
    if not raekker:
        raise _fejl("facit.json har ingen hændelser")
    T = blok.DO_TAG
    return (
        f"-- Steder fase 4: facit fra generalprøven (genereret af tools/steder-fase4/generer.py --facit-sql).\n"
        f"-- plan.json sha256 {facit['plan']}; {len(raekker)} hændelser. Køres i samme psql -1 som datablok.sql, før den.\n"
        "SELECT set_config('steder_fase4.transaktion', pg_current_xact_id()::text, true) IS NOT NULL AS transaktion;\n"
        f"DO {T}\nBEGIN\n"
        "  IF coalesce(current_setting('steder_fase4.transaktion', true), '') IS DISTINCT FROM pg_current_xact_id()::text THEN\n"
        "    RAISE EXCEPTION 'STEDER_FASE4_IKKE_EN_TRANSAKTION: kør filen i én transaktion (psql -1) — intet skrevet'\n"
        "      USING ERRCODE = '25000';\n  END IF;\n"
        "  IF current_setting('standard_conforming_strings') IS DISTINCT FROM 'on' THEN\n"
        "    RAISE EXCEPTION 'STEDER_FASE4_STANDARD_STRINGS: standard_conforming_strings skal være on — intet skrevet'\n"
        "      USING ERRCODE = '22000';\n  END IF;\n"
        f"END {T};\n"
        "CREATE TEMP TABLE pg_temp.steder_fase4_facit (kald int NOT NULL, tabel text NOT NULL, op text NOT NULL,\n"
        "                                              noegle text NOT NULL, digest text NOT NULL) ON COMMIT DROP;\n"
        "INSERT INTO pg_temp.steder_fase4_facit (kald, tabel, op, noegle, digest) VALUES\n  "
        + ",\n  ".join(raekker) + ";\n"
    )


def main(argv=None) -> int:
    a = list(sys.argv[1:] if argv is None else argv)
    if a and a[0] == "--facit":
        if len(a) != 3:
            raise SystemExit("brug: generer.py --facit <psql-udskrift> <facit.json>")
        ud = ind.sti_privat(Path(a[2]))
        facit = facit_fra_udskrift(Path(a[1]).read_text(encoding="utf-8"))
        print(ind.skriv_privat(ud, facit_json_bytes(facit)))
        return 0
    if a and a[0] == "--facit-sql":
        if len(a) != 3:
            raise SystemExit("brug: generer.py --facit-sql <facit.json> <facit.sql>")
        ud = ind.sti_privat(Path(a[2]))
        facit = json.loads(Path(a[1]).read_text(encoding="utf-8"))
        print(ind.skriv_privat(ud, facit_sql(facit).encode("utf-8")))
        return 0
    if len(a) != 6:
        raise SystemExit("brug: generer.py <afgørelser> <samlet> <afvigelser> <foer.json> <ud-mappe> <redaktør-uid>")
    plan_sha, blok_sha = generer(*a)
    print(plan_sha)
    print(blok_sha)
    return 0


if __name__ == "__main__":
    sys.exit(main())
