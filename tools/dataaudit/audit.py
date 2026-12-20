#!/usr/bin/env python3
"""Skrivebeskyttet datakvalitetsaudit: kører tools/dataaudit/kontroller/*.sql mod én database.

Forbindelsen kommer fra psql's egne variabler (PGHOST, PGDATABASE ...). Hver kontrol er port.sql + kontrollens hale og
kører i sin egen READ ONLY-transaktion; pooleren ignorerer PGOPTIONS, så det sættes og efterprøves i SQL.

  audit.py --ud <mappe uden for repo'et>   kør alt, skriv fund pr. kontrol (CSV) og oversigt.json
  audit.py --ud <mappe> --kun K1-01,K2-03  kør udvalgte
  audit.py --ud <mappe> --forrige <mappe>  kandidatlisternes træf fra en tidligere kørsel tælles som »set før«
  audit.py --tjek                          kun filernes form (ingen database)

Et træf er »nyt«, når (kontrol, noegle) hverken står i undtagelser.json (bevidst) eller kendte-fund.json (kendt fejl,
endnu ikke rettet). Exit 0 = intet nyt i de pålidelige kontroller, 1 = nye fund dér, 2 = fejl i kørslen.
stdout bærer kun antal og id'er; værdier skrives kun til --ud (repo'et er offentligt).
"""
import argparse
import csv
import io
import json
import re
import subprocess
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
REPO = HER.parent.parent
KOLONNER = ["noegle", "person_id", "andre_ids", "vaerdi_a", "vaerdi_b", "kilde", "detalje"]
OMRAADER = {"kronologi", "relationer", "udgaver", "tilskrivning", "ocr"}
FORBUDT = re.compile(
    r"\b(insert|update|delete|merge|truncate|alter|create|drop|grant|revoke|copy|call|do|lock|vacuum|refresh|"
    r"set_config|nextval|setval|dblink\w*|red_\w+|begin_change_set|commit|rollback)\b", re.I)


class KontrolFejl(Exception):
    pass


def uden_tekst(sql):
    """SQL uden kommentarer og strenge, så et ord i en titel eller et mønster ikke ligner en kommando."""
    sql = re.sub(r"--[^\n]*", " ", sql)
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.S)
    return re.sub(r"'(?:[^']|'')*'", "''", sql)


def laes_kontrol(sti):
    tekst = sti.read_text(encoding="utf-8")
    hoved = dict(re.findall(r"^-- (id|titel|omraade|alvor|paalidelig): *(.+?) *$", tekst, flags=re.M))
    mangler = {"id", "titel", "omraade", "alvor", "paalidelig"} - hoved.keys()
    if mangler:
        raise KontrolFejl(f"{sti.name}: hovedet mangler {sorted(mangler)}")
    if hoved["omraade"] not in OMRAADER or hoved["alvor"] not in {"hoej", "middel", "lav"} \
            or hoved["paalidelig"] not in {"ja", "nej"}:
        raise KontrolFejl(f"{sti.name}: ugyldig værdi i hovedet")
    ren = uden_tekst(tekst)
    if ";" in ren:
        raise KontrolFejl(f"{sti.name}: semikolon — en kontrol er én forespørgsel")
    fund = FORBUDT.search(ren)
    if fund:
        raise KontrolFejl(f"{sti.name}: forbudt ord »{fund.group(0)}« — kun SELECT")
    if not re.match(r"\s*(,|select\b)", ren, flags=re.I):
        raise KontrolFejl(f"{sti.name}: skal begynde med », cte AS (« eller SELECT (halen efter port.sql)")
    if not re.search(r"\baaben\b|\bpf\b|\bpa\b", ren):
        raise KontrolFejl(f"{sti.name}: bruger ikke porten (aaben/pf/pa)")
    if re.search(r"\bnarrative\s+n\b", ren) and "n.privat" not in ren:
        raise KontrolFejl(f"{sti.name}: læser narrative uden om portens `nar` (private tekster)")
    return {**hoved, "fil": sti.name, "sql": tekst}


def alle_kontroller():
    kontroller = [laes_kontrol(s) for s in sorted((HER / "kontroller").glob("*.sql"))]
    ids = [k["id"] for k in kontroller]
    if len(ids) != len(set(ids)):
        raise KontrolFejl("samme kontrol-id to gange")
    return kontroller


def noegler(fil):
    sti = HER / fil
    poster = json.loads(sti.read_text(encoding="utf-8")) if sti.exists() else []
    return {(p["kontrol"], p["noegle"]) for p in poster}


def set_foer(mappe, kontrol):
    """Nøgler i forrige kørsels CSV. Kun for kandidatlister: et uløst træf i en pålidelig kontrol bliver ved med at være nyt."""
    sti = mappe / f"{kontrol['id']}.csv" if mappe and kontrol["paalidelig"] == "nej" else None
    if not sti or not sti.exists():
        return set()
    with open(sti, encoding="utf-8", newline="") as f:
        return {r["noegle"] for r in csv.DictReader(f)}


def koer(kontrol, port, timeout):
    kol = ", ".join(f"r.{k}" for k in KOLONNER)
    script = (
        "\\set ON_ERROR_STOP on\n"
        "BEGIN TRANSACTION READ ONLY;\n"
        f"SET LOCAL statement_timeout = '{timeout}s';\n"
        "SELECT 'RO=' || current_setting('transaction_read_only');\n"
        f"COPY (SELECT {kol} FROM (\n{port}\n{kontrol['sql']}\n) r({', '.join(KOLONNER)}) ORDER BY r.noegle) TO STDOUT WITH (FORMAT csv, HEADER true);\n"
        "ROLLBACK;\n")
    ud = subprocess.run(["psql", "-X", "-q", "-At", "-f", "-"], input=script, text=True, capture_output=True)
    if ud.returncode:
        raise KontrolFejl(f"{kontrol['id']}: {ud.stderr.strip()[:500]}")
    foerste, _, resten = ud.stdout.partition("\n")
    if foerste != "RO=on":
        raise KontrolFejl(f"{kontrol['id']}: transaktionen er ikke skrivebeskyttet")
    return saml(kontrol["id"], csv.DictReader(io.StringIO(resten)))


def saml(kontrol_id, raekker):
    """Én række pr. nøgle: træf med samme nøgle er samme fund, og deres forskellige værdier sættes sammen med » | «."""
    samlet = {}
    for r in raekker:
        if not r["noegle"]:
            raise KontrolFejl(f"{kontrol_id}: tom noegle")
        samlet.setdefault(r["noegle"], []).append(r)
    return [{k: " | ".join(dict.fromkeys(r[k] for r in rr if r[k])) for k in KOLONNER} for rr in samlet.values()]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ud", type=Path)
    ap.add_argument("--forrige", type=Path)
    ap.add_argument("--kun", default="")
    ap.add_argument("--timeout", type=int, default=100, help="sekunder pr. kontrol")
    ap.add_argument("--tjek", action="store_true")
    a = ap.parse_args()
    kontroller = alle_kontroller()
    if a.tjek:
        print(f"DATAAUDIT_FORM_OK: {len(kontroller)} kontroller")
        return 0
    if not a.ud or not a.ud.is_absolute() or REPO == a.ud or REPO in a.ud.resolve().parents:
        raise KontrolFejl("--ud skal være en absolut mappe uden for repo'et (filerne bærer værdier)")
    kun = {x for x in a.kun.split(",") if x}
    if kun - {k["id"] for k in kontroller}:
        raise KontrolFejl(f"ukendt kontrol: {sorted(kun - {k['id'] for k in kontroller})}")
    a.ud.mkdir(parents=True, exist_ok=True, mode=0o700)
    port = (HER / "port.sql").read_text(encoding="utf-8")
    undtaget, kendt = noegler("undtagelser.json"), noegler("kendte-fund.json")
    oversigt, nye_sikre, fejl = [], 0, []
    print(f"{'kontrol':8} {'i alt':>6} {'undt.':>6} {'kendt':>6} {'set':>6} {'nye':>6}  titel")
    for k in kontroller:
        if kun and k["id"] not in kun:
            continue
        try:
            raekker = koer(k, port, a.timeout)
        except KontrolFejl as e:  # de øvrige kontroller køres stadig; kørslen ender med exit 2
            fejl.append(str(e))
            print(f"{k['id']:8} FEJL  {k['titel']}")
            continue
        gamle = set_foer(a.forrige, k)
        for r in raekker:
            n = (k["id"], r["noegle"])
            r["status"] = ("undtagelse" if n in undtaget else "kendt" if n in kendt
                           else "set_foer" if r["noegle"] in gamle else "ny")
        with open(a.ud / f"{k['id']}.csv", "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=KOLONNER + ["status"])
            w.writeheader()
            w.writerows(raekker)
        t = {s: sum(r["status"] == s for r in raekker) for s in ("undtagelse", "kendt", "set_foer", "ny")}
        oversigt.append({x: k[x] for x in ("id", "titel", "omraade", "alvor", "paalidelig")} | {"i_alt": len(raekker), **t})
        print(f"{k['id']:8} {len(raekker):6} {t['undtagelse']:6} {t['kendt']:6} {t['set_foer']:6} {t['ny']:6}  {k['titel']}"
              + ("" if k["paalidelig"] == "ja" else "  (kandidatliste)"))
        if k["paalidelig"] == "ja":
            nye_sikre += t["ny"]
    (a.ud / "oversigt.json").write_text(json.dumps(oversigt, ensure_ascii=False, indent=1), encoding="utf-8")
    if fejl:
        raise KontrolFejl(f"{len(fejl)} kontroller kunne ikke køre: " + "; ".join(fejl))
    print(f"DATAAUDIT_{'OK' if not nye_sikre else 'NYE_FUND'}: {len(oversigt)} kontroller, {nye_sikre} nye i de pålidelige")
    return 1 if nye_sikre else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KontrolFejl as e:
        print(f"DATAAUDIT_FEJL: {e}", file=sys.stderr)
        sys.exit(2)
