#!/usr/bin/env python3
"""Måler, om appen stadig er hurtig nok efter en stor import: søgning, stamtræ og slægtskab, som gæst og som medlem.

  maal.py --base <lokal kopi> --ud <fil>.json          måler; læser kun
  maal.py --sammenlign <før>.json <efter>.json          viser forskellen, og hvad projektejeren skal se

Appen henter hele slægten i nogle få samlede kald og regner resten i browseren. Derfor måles begge dele: databasens svartid og svarets størrelse, og
regnetiden i appens egen kode (app.ts). Basen skal være lokal: programmet bruger kun den lokale socket og ser bort fra alle PG-variabler. Læsernes svar
ligger i en privat mappe, som slettes, når målingen er slut. Skærm og resultatfil har kun antal, bytes og tider.
"""
from __future__ import annotations

import argparse
import gzip
import json
import os
import re
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]
SOCKET = "/tmp"
#: Planens grænser (docs/superpowers/plans/2026-12-24-ahlefeldt-import.md): over 1,5 sekund, eller mere end dobbelt så langsomt som før.
LOFT_MS, FAKTOR = 1500, 2.0
#: En fordobling under 0,1 sekund mærkes ikke og er oftest målestøj.
GULV_MS = 100
GENTAG = 5
KREDSE = 150
#: En opdigtet bruger uden profil. Databasen behandler den som et almindeligt medlem.
MEDLEM = "11000000-0000-4000-8000-00000000ca01"
ROLLER = {"gaest": ("anon", ""), "medlem": ("authenticated", MEDLEM)}
#: Det, loadModel (web/src/data/model.ts) henter ved opstart.
KALD = {
    "personer": "public.public_slaegt_personer()",
    "familier": "public.public_slaegt_familier()",
    "koordinater": "public.public_person_source_coordinates_samlet()",
    **{navn: f"(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY {orden}),'[]') FROM (SELECT {felter} FROM public.{navn}) x)" for navn, felter, orden in (
        ("lineage", "id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id", "x.id"),
        ("lineage_scheme", "id,slaegt_id,source_id,kind", "x.id"),
        ("lineage_scheme_entry", "id,scheme_id,code,label", "x.id"),
        ("lineage_scheme_entry_lineage", "entry_id,lineage_id,relation_kind", "x.entry_id,x.lineage_id,x.relation_kind"),
        ("source", "id,slags,titel,udgave,aar,ekstern", "x.id"),
        ("estate", "id,navn,slags,sted_id,godssted_id", "x.id"))},
}


class Fejl(Exception):
    pass


def miljoe() -> dict:
    return {**{k: v for k, v in os.environ.items() if not k.startswith("PG")}, "PGHOST": SOCKET, "PGCONNECT_TIMEOUT": "5"}


def psql(base: str, sql: str) -> str:
    r = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-d", base, "-f", "-"], input=sql, capture_output=True, text=True, env=miljoe())
    if r.returncode:   # kun fejlens første linje: resten kan citere data
        raise Fejl("databasen: " + (r.stderr.strip().splitlines() or ["ukendt fejl"])[0][:200])
    return r.stdout


def som(rolle: str, sql: str) -> str:
    db, uid = ROLLER[rolle]
    krav = json.dumps({"sub": uid, "role": db}) if uid else ""
    return (f"BEGIN READ ONLY;\nSELECT set_config('request.jwt.claim.sub','{uid}',true),set_config('request.jwt.claims','{krav}',true) \\g /dev/null\n"
            f"SET LOCAL ROLE {db};\nSET LOCAL statement_timeout='60s';\n{sql}\nROLLBACK;\n")


def tider(tekst: str) -> list:
    return [float(x) for x in re.findall(r"^TID ([0-9.]+)$", tekst, re.M)]


def maal_kald(base: str, rolle: str, udtryk: str) -> list:
    """Hele svaret dannes, som når appen spørger; kun tiden kommer ud. Hvert forsøg er sin egen sætning."""
    en = ("DO $m$ DECLARE t timestamptz:=clock_timestamp(); n bigint; BEGIN n:=octet_length((" + udtryk + ")::text); "
          "PERFORM set_config('maal.tid',round(extract(epoch FROM clock_timestamp()-t)*1000,1)::text,true); END $m$;\nSELECT 'TID '||current_setting('maal.tid');\n")
    t = tider(psql(base, som(rolle, en * GENTAG)))
    if len(t) != GENTAG:
        raise Fejl("et kald gav ingen tid")
    return t


def maal_kredse(base: str, rolle: str) -> dict:
    """Personsidens kald for personer spredt over hele basen og for dem med flest i familien."""
    sql = f"""DO $m$ DECLARE v bigint; t timestamptz; r numeric[]:='{{}}'; d numeric; tom integer:=0; BEGIN
  FOR v IN (SELECT id FROM (SELECT p.id,row_number() OVER (ORDER BY p.id) n,count(*) OVER () i FROM public.person p) x WHERE n%greatest(1,i/{KREDSE})=0)
     UNION (SELECT a.person_id FROM public.family_member a JOIN public.family_member b USING (family_id) GROUP BY 1 ORDER BY count(*) DESC,1 LIMIT 20) LOOP
    d:=NULL;
    FOR i IN 1..3 LOOP   -- den hurtigste af tre: én langsom måling siger mest om, hvad maskinen ellers lavede
      t:=clock_timestamp();
      IF public.public_person_kreds(v) IS NULL AND i=1 THEN tom:=tom+1; END IF;
      d:=least(d,(extract(epoch FROM clock_timestamp()-t)*1000)::numeric);
    END LOOP;
    r:=r||d;
  END LOOP;
  PERFORM set_config('maal.kreds',jsonb_build_object('antal',cardinality(r),'tomme',tom,'median',(SELECT round(percentile_cont(0.5) WITHIN GROUP (ORDER BY x)::numeric,1) FROM unnest(r) x),
    'max',(SELECT round(max(x),1) FROM unnest(r) x))::text,true);
END $m$;
SELECT 'KREDS '||current_setting('maal.kreds');"""
    m = re.search(r"^KREDS (\{.*\})$", psql(base, som(rolle, sql)), re.M)
    if not m:
        raise Fejl("personsidens kald gav intet resultat")
    return json.loads(m[1])


def maal(base: str) -> dict:
    if psql(base, "SELECT coalesce(inet_server_addr()::text,'lokal');").strip() != "lokal":
        raise Fejl("basen er ikke lokal")
    ud: dict = {}
    with tempfile.TemporaryDirectory(prefix="maal-") as mappe:   # 0700; svarene kan nævne nulevende og slettes igen
        program = Path(mappe, "app.cjs")
        r = subprocess.run([esbuild(), HER / "app.ts", "--bundle", "--platform=node", "--log-level=error", f"--alias:@daa/core={REPO / 'packages/core/src/index.ts'}",
                            f"--outfile={program}"], capture_output=True, text=True)
        if r.returncode:
            raise Fejl("app.ts kan ikke bygges: " + r.stderr.strip()[:300])
        for rolle in ROLLER:
            svar, kald = {}, {}
            for navn, udtryk in KALD.items():
                t = maal_kald(base, rolle, udtryk)
                tekst = psql(base, som(rolle, f"SELECT ({udtryk})::text;")).strip()
                svar[navn] = json.loads(tekst)
                kald[navn] = {"ms": statistics.median(t), "foerste_ms": t[0], "bytes": len(tekst.encode()), "gzip": len(gzip.compress(tekst.encode(), 6))}
            fil = Path(mappe, f"{rolle}.json")
            fil.write_text(json.dumps(svar), encoding="utf-8")
            r = subprocess.run(["node", program, fil], capture_output=True, text=True)
            if r.returncode:
                raise Fejl("appens kode fejlede: " + (re.findall(r"^(?:\w*Error|MAAL_\w+).*$", r.stderr, re.M) or ["ukendt"])[0][:200])
            kreds = maal_kredse(base, rolle)
            if kreds["tomme"]:
                raise Fejl("personsidens kald gav intet for en person, læseren kan se")
            ud[rolle] = {"database": kald, "kreds": kreds, "app": json.loads(r.stdout)}
    return ud


def esbuild() -> str:
    for rod in (REPO, *REPO.parents):   # en worktree bruger hovedmappens node_modules
        if (f := rod / "node_modules/.bin/esbuild").exists():
            return str(f)
    raise Fejl("esbuild findes ikke; kør npm ci")


def raekker(m: dict) -> dict:
    """Alle tider, der sammenlignes: <hvem> <hvad> → millisekunder."""
    ud = {}
    for rolle, x in m.items():
        ud |= {f"{rolle} database {k}": v["ms"] for k, v in x["database"].items()}
        ud |= {f"{rolle} personside {k}": x["kreds"][k] for k in ("median", "max")}
        ud |= {f"{rolle} app {k}": v for k, v in x["app"]["ms"].items()}
    return ud


def sammenlign(foer: dict, efter: dict) -> list:
    a, b = raekker(foer), raekker(efter)
    if a.keys() != b.keys():
        raise Fejl("de to målinger måler ikke det samme")
    return [(k, a[k], b[k], "langsom" if b[k] > LOFT_MS else "fordoblet" if b[k] > max(GULV_MS, a[k] * FAKTOR) else "") for k in a]


def main(argv: "list[str] | None" = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base")
    ap.add_argument("--ud", type=Path)
    ap.add_argument("--sammenlign", nargs=2, type=Path, metavar=("FØR", "EFTER"))
    a = ap.parse_args(argv)
    if bool(a.base and a.ud) == bool(a.sammenlign) or (a.base and not re.fullmatch(r"[a-z][a-z0-9_]*", a.base)):
        ap.error("brug enten --base <lokal base> --ud <fil> eller --sammenlign <før> <efter>")
    os.umask(0o077)
    try:
        if a.base:
            m = maal(a.base)
            a.ud.write_text(json.dumps(m, indent=1) + "\n", encoding="utf-8")
            for rolle, x in m.items():
                print(f"{rolle}: {x['app']['antal']['personer']} personer, {sum(v['gzip'] for v in x['database'].values()) // 1024} kB pakket ved opstart")
            for k, v in raekker(m).items():
                print(f"{v:9.1f} ms  {k}{'  LANGSOM' if v > LOFT_MS else ''}")
            return 0
        foer, efter = (json.loads(f.read_text(encoding="utf-8")) for f in a.sammenlign)
        linjer = sammenlign(foer, efter)
        for k, x, y, fund in linjer:
            print(f"{x:9.1f} → {y:9.1f} ms  {k}{'  VIS PROJEKTEJEREN: ' + fund if fund else ''}")
        for rolle in efter:
            kb = [sum(v["gzip"] for v in m[rolle]["database"].values()) // 1024 for m in (foer, efter)]
            print(f"{rolle}: opstart {kb[0]} → {kb[1]} kB pakket, {foer[rolle]['app']['antal']['personer']} → {efter[rolle]['app']['antal']['personer']} personer")
        return 1 if any(x[3] for x in linjer) else 0
    except Fejl as fejl:
        print(f"STOP: {fejl}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
