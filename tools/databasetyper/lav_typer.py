#!/usr/bin/env python3
"""Skriver packages/core/src/databaseTyper.ts ud fra en tom database med schema.sql og db-rls.sql (#860 R39-22).

Bruger psql via PG*-miljøet; aldrig mod den rigtige database. --tjek skriver intet og fejler, hvis filen er forældet."""
from __future__ import annotations
import json
import subprocess
import sys
from pathlib import Path

FIL = Path(__file__).resolve().parents[2] / "packages" / "core" / "src" / "databaseTyper.ts"
TAL = {"int2", "int4", "int8", "float4", "float8", "numeric"}

# Tabeller og views i public. Et beregnet felt er en funktion, der tager tabellens række, og læses som en kolonne.
TABELLER = """
SELECT coalesce(json_agg(json_build_object('navn', c.relname, 'tabel', c.relkind IN ('r','p'), 'felter', (
  SELECT json_agg(json_build_array(a.attname, t.typname, a.attnotnull, a.atthasdef OR a.attidentity <> '', a.attgenerated <> '') ORDER BY a.attname COLLATE "C")
  FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped), 'beregnede', (
  SELECT coalesce(json_agg(json_build_array(p.proname, rt.typname) ORDER BY p.proname COLLATE "C"), '[]')
  FROM pg_proc p JOIN pg_type rt ON rt.oid = p.prorettype
  WHERE p.pronamespace = c.relnamespace AND p.pronargs = 1 AND p.proargtypes[0] = c.reltype AND NOT p.proretset), 'noegler', (
  SELECT coalesce(json_agg(json_build_array(k.conname, (SELECT json_agg(a.attname ORDER BY u.o) FROM unnest(k.conkey) WITH ORDINALITY u(n, o) JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.n),
    f.relname, (SELECT json_agg(a.attname ORDER BY u.o) FROM unnest(k.confkey) WITH ORDINALITY u(n, o) JOIN pg_attribute a ON a.attrelid = k.confrelid AND a.attnum = u.n),
    EXISTS (SELECT 1 FROM pg_constraint e WHERE e.conrelid = k.conrelid AND e.contype IN ('p','u') AND e.conkey @> k.conkey AND e.conkey <@ k.conkey)) ORDER BY k.conname COLLATE "C"), '[]')
  FROM pg_constraint k JOIN pg_class f ON f.oid = k.confrelid WHERE k.conrelid = c.oid AND k.contype = 'f' AND f.relnamespace = c.relnamespace)) ORDER BY c.relname COLLATE "C"), '[]')
FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r','p','v','m')"""

# Kun funktioner, en klient må kalde. Biografiernes red_* får først rettigheden ved en særskilt aktivering, så alle red_* er med.
# Undtaget er red_luk_import*: importens fortrydelsesfrist lukkes kun af et menneske i en terminal, så appene må ikke kunne kalde den.
FUNKTIONER = """
SELECT coalesce(json_agg(json_build_object('navn', p.proname, 'navne', coalesce(p.proargnames, '{}'), 'retning', p.proargmodes, 'typer', (
  SELECT json_agg(t.typname ORDER BY u.o) FROM unnest(coalesce(p.proallargtypes, p.proargtypes::oid[])) WITH ORDINALITY u(x, o) JOIN pg_type t ON t.oid = u.x),
  'valgfri', p.pronargdefaults, 'svar', r.typname, 'tabel', c.relname, 'flere', p.proretset) ORDER BY p.proname COLLATE "C", p.oid::regprocedure::text COLLATE "C"), '[]')
FROM pg_proc p JOIN pg_type r ON r.oid = p.prorettype LEFT JOIN pg_class c ON c.reltype = r.oid
WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f' AND r.typname <> 'trigger'
  AND p.proname NOT LIKE 'red\\_luk\\_import%'
  AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid AND d.deptype = 'e')
  AND (p.proname LIKE 'red\\_%' OR has_function_privilege('anon', p.oid, 'EXECUTE') OR has_function_privilege('authenticated', p.oid, 'EXECUTE'))"""


def spoerg(sql: str) -> list[dict]:
    return json.loads(subprocess.run(["psql", "-X", "-At", "-v", "ON_ERROR_STOP=1", "-c", sql], capture_output=True, text=True, check=True).stdout)


def ts(pg: str) -> str:
    if pg.startswith("_"):
        return ts(pg[1:]) + "[]"
    return "number" if pg in TAL else {"bool": "boolean", "json": "Json", "jsonb": "Json", "void": "undefined"}.get(pg, "string")


def arg(pg: str) -> str:
    # Et tal i et funktionskald må sendes som tekst; databasen læser begge dele ens, og appene har id'er som tekst.
    return {"number": "number | string", "number[]": "(number | string)[]"}.get(ts(pg), ts(pg))


def objekt(felter: list[str]) -> str:
    return "{ " + "; ".join(felter) + " }" if felter else "Record<string, never>"


def noegle(k: list) -> str:
    navn, kolonner, maal, maal_kolonner, een = k
    return (f"{{ foreignKeyName: {json.dumps(navn)}; columns: {json.dumps(kolonner)}; isOneToOne: {json.dumps(een)}; "
            f"referencedRelation: {json.dumps(maal)}; referencedColumns: {json.dumps(maal_kolonner)} }}")


def tabel(t: dict) -> str:
    def felt(navn: str, typ: str, kraevet: bool, valgfri: bool) -> str:
        return f"{navn}{'?' if valgfri else ''}: {ts(typ)}{'' if kraevet else ' | null'}"
    raekke = [felt(n, p, nn, False) for n, p, nn, _, _ in t["felter"]] + [felt(n, p, False, False) for n, p in t["beregnede"]]
    dele = ["Row: " + objekt(raekke)]
    if t["tabel"]:
        skriv = [f for f in t["felter"] if not f[4]]
        dele += ["Insert: " + objekt([felt(n, p, nn, d or not nn) for n, p, nn, d, _ in skriv]), "Update: " + objekt([felt(n, p, nn, True) for n, p, nn, _, _ in skriv])]
    return f"      {t['navn']}: {{\n" + "".join(f"        {d};\n" for d in dele) + "        Relationships: [" + ", ".join(noegle(k) for k in t["noegler"]) + "];\n      };\n"


def funktion(f: dict) -> str:
    retning = f["retning"] or ["i"] * len(f["typer"] or [])
    alle = list(zip(f["navne"], f["typer"] or [], retning))
    ind = [(n, t) for n, t, r in alle if r in "ib"]
    ud = [(n, t) for n, t, r in alle if r in "to"]
    args = [f"{n}{'?' if i >= len(ind) - f['valgfri'] else ''}: {arg(t)} | null" for i, (n, t) in enumerate(ind)]
    if ud:
        # Kataloget ved ikke, om en svarkolonne kan være tom. Som i Supabases egne typer står det ikke her.
        svar = objekt([f"{n}: {ts(t)}" for n, t in ud])
    else:
        svar = f"Database['public']['Tables']['{f['tabel']}']['Row']" if f["tabel"] else ts(f["svar"])
    return f"{{ Args: {objekt(args)}; Returns: {svar}{'[]' if f['flere'] else ''} }}"


def indhold() -> str:
    tabeller = spoerg(TABELLER)
    funktioner: dict[str, list[str]] = {}
    beregnede = {n for t in tabeller for n, _ in t["beregnede"]}
    for f in spoerg(FUNKTIONER):
        if f["navn"] not in beregnede:
            funktioner.setdefault(f["navn"], []).append(funktion(f))
    return (
        "// Lavet af tools/databasetyper/lav_typer.py ud fra schema.sql. Ret ikke i hånden; kør scriptet igen (#860 R39-22).\n"
        "// Skemaet siger intet om, hvad der står i et JSON-felt, så indholdet kontrolleres ikke.\n"
        "// eslint-disable-next-line @typescript-eslint/no-explicit-any\n"
        "export type Json = any;\n\n"
        "export type Database = {\n  public: {\n"
        "    Tables: {\n" + "".join(tabel(t) for t in tabeller if t["tabel"]) + "    };\n"
        "    Views: {\n" + "".join(tabel(t) for t in tabeller if not t["tabel"]) + "    };\n"
        "    Functions: {\n" + "".join(f"      {n}: {' | '.join(v)};\n" for n, v in funktioner.items()) + "    };\n"
        "  };\n};\n\n"
        "export type RpcNavn = keyof Database['public']['Functions'];\n")


def main() -> None:
    ny = indhold()
    if sys.argv[1:] == ["--tjek"]:
        if not FIL.exists() or FIL.read_text(encoding="utf-8") != ny:
            raise SystemExit("DATABASETYPER_FORAELDET: kør tools/databasetyper/lav_typer.py mod en tom database med schema.sql og db-rls.sql, og gem filen")
        print("DATABASETYPER_OK")
        return
    FIL.write_text(ny, encoding="utf-8")
    print("skrevet", FIL.name)


if __name__ == "__main__":
    main()
