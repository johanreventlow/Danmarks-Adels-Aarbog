"""7b L1b: miljøet bag kædens flag --lokal-kopi (Task 21 på en lokal prod-kopi, før projektejerens ja til importen i prod, runbook §8.4).

Flaget åbner de trin, vagterne i run_import_chain.py holder lukket. Det må derfor kun virke mod en lokal kopi, og ingen miljøvariabel må kunne
føre én af kædens forbindelser et andet sted hen. Tre lag:
  1. `lokalt_miljoe` afviser et miljø, der kan pege væk fra én lokal unix-socket, og giver underprocesserne et nyt miljø med kun de
     forbindelsesvariabler, der er kontrolleret;
  2. `lokal_kopi_vagt.sql` spørger serveren selv, i samme session som arbejdet (psql og apply_reimport.R);
  3. runneren startes med --vanilla: Rscript ville ellers læse ~/.Renviron og ~/.Rprofile, som overskriver miljøet.
Gaten (node) får slet ingen forbindelse (run_import_chain.standard_gate).
Kendt rest: en tunnel til en FREMMED servers egen unix-socket kan ikke skelnes fra en lokal server; Supabase giver ikke den adgang."""
from __future__ import annotations

import re
import stat
from pathlib import Path
from typing import Mapping

VAGT = Path(__file__).resolve().parent / "lokal_kopi_vagt.sql"
KODE = "KAEDE_LOKAL_KOPI_AFVIST"
PROD = re.compile(r"supabase|xjnvdhajfyrcytatnzos", re.IGNORECASE)   #: prods projekt-id
#: Kan føre libpq uden om PGHOST.
OMVEJE = ("PGSERVICE", "PGSERVICEFILE", "PGHOSTADDR")
#: De eneste forbindelsesvariabler, en underproces får. PGOPTIONS, PGSSLMODE, PGSYSCONFDIR m.fl. følger aldrig med.
TILLADTE = ("PGHOST", "PGPORT", "PGDATABASE", "PGUSER", "PGPASSWORD")
#: Værktøjer, der læser andre kilder end libpq: aldrig med til en underproces.
FREMMEDE = re.compile(r"PG|SUPABASE_|R_ENVIRON|R_PROFILE|DATABASE_URL$")


class LokalKopiFejl(Exception):
    """Miljøet er ikke en lokal kopi. Beskeden nævner variablens navn, aldrig dens værdi (den kan være en adgangskode)."""


def _krav(ok: object, besked: str) -> None:
    if not ok:
        raise LokalKopiFejl(besked)


def lokalt_miljoe(env: Mapping[str, str]) -> "dict[str, str]":
    """Miljøet til underprocesserne: `env` uden alle forbindelsesvariabler undtagen de kontrollerede. LokalKopiFejl, hvis det ikke er lokalt."""
    for navn in sorted(env):
        if navn.startswith("PG") or navn == "DATABASE_URL":
            _krav(not PROD.search(env[navn]), f"{navn} peger på Supabase")
    for navn in OMVEJE:
        _krav(not env.get(navn), f"{navn} er sat; kun PGHOST må bestemme serveren")
    vaert, port, base = env.get("PGHOST", ""), env.get("PGPORT") or "5432", env.get("PGDATABASE", "")
    _krav(vaert.startswith("/") and "," not in vaert, "PGHOST skal være mappen med den lokale unix-socket (fx /tmp)")
    _krav(re.fullmatch(r"[0-9]{1,5}", port), "PGPORT skal være ét portnummer")
    # En forbindelsesstreng (postgresql://… eller host=…) i PGDATABASE ville vinde over PGHOST.
    _krav(re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", base), "PGDATABASE skal være kopiens navn")
    try:
        socket = stat.S_ISSOCK((Path(vaert) / f".s.PGSQL.{port}").stat().st_mode)
    except OSError:
        socket = False
    _krav(socket, "der er ingen PostgreSQL-socket i PGHOST med den port")
    ren = {k: v for k, v in env.items() if not FREMMEDE.match(k)}
    return {**ren, **{k: env[k] for k in TILLADTE if env.get(k)}, "PGPORT": port}
