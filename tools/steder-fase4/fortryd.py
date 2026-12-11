"""Steder fase 4, Task 4: fortryd af kørslen fra kvitteringen (kun stdlib; kør med python3 -I).

  fortryd.py <psql-udskrift> <plan.json> <foer.json> <ud.sql> [--afgoerelse <id>]

Læser STEDER_FASE4_KVITTERING-linjerne fra datablokkens udskrift, afstemmer dem mod plan.json og skriver fortryd.sql
(+ <ud.sql>.sha256) privat. SQL-filen kører i ÉN transaktion som sessionens ejer (psql -1), med redaktørens uid fra planen:
  1. transaktionsvagt, timeouts og aktørtjek (samme del som datablokken);
  2. fortrydelsens låse: narrativkontraktlåsen delt, daa-fortryd-slet eksklusiv, strukturlåsen;
  3. kvitteringens sæt genfindes (operation, aktør, tidspunkt) og hvert sæts digest genberegnes; afvigelse giver
     STEDER_FASE4_FORTRYD_KVITTERING <sæt>, og intet er fortrudt;
  4. ét SELECT public.red_fortryd_change_set(<sæt>, false); pr. sætning i omvendt rækkefølge;
  5. de berørte domænerækker sammenlignes med foer.json (STEDER_FASE4_EFTER: fortryd <del>); rækker, som sættene
     oprettede, skal være væk;
  6. STEDER_FASE4_FORTRYDT saet=<n>.
Med --afgoerelse fortrydes kun den afgørelses sæt (omvendt rækkefølge), og sammenligningen dækker kun dens rækker.
Fortryd-SQL'en bruger blokkens hjælpere i sqlblok.py (aktørtjek, literaler, digest og før-billedets sammenligning).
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
blok = _laes_modul("steder_fase4_sqlblok", "sqlblok.py")

KVITTERING = re.compile(
    r"^STEDER_FASE4_KVITTERING (\d+) (\S+) (\d+) ([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}) "
    r"(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{6}Z) ([0-9a-f]{32}|-)$"
)
DO = blok.DO_TAG


def _kvit_fejl(hvad) -> SystemExit:
    return SystemExit(f"STEDER_FASE4_FORTRYD_KVITTERING {hvad}")


# ---------- kvitteringen ----------

def laes_kvitteringer(tekst: str) -> list:
    """Alle STEDER_FASE4_KVITTERING-linjer i udskriften. En linje, der nævner kvitteringen uden at have formatet, afvises."""
    ud = []
    for l in tekst.splitlines():
        if "STEDER_FASE4_KVITTERING" not in l:
            continue
        m = KVITTERING.match(l)
        if not m:
            raise _kvit_fejl("en kvitteringslinje har ikke formatet")
        ud.append({"kald": int(m.group(1)), "afgoerelse": m.group(2), "saet": int(m.group(3)),
                   "actor": m.group(4), "oprettet": m.group(5), "digest": m.group(6)})
    return ud


BEVIS = re.compile(r"^STEDER_FASE4_BEVIS (.*)$")


def laes_bevis(tekst: str) -> dict:
    """Præcis én STEDER_FASE4_BEVIS-linje i udskriften; felterne (nøgle=værdi) som ordbog."""
    linjer = [l for l in tekst.splitlines() if l.startswith("STEDER_FASE4_BEVIS")]
    if len(linjer) != 1:
        raise _kvit_fejl("bevis")
    m = BEVIS.match(linjer[0])
    if not m:
        raise _kvit_fejl("bevis")
    felter = {}
    for del_ in m.group(1).split(" "):
        n, s, v = del_.partition("=")
        if not s or n in felter:
            raise _kvit_fejl("bevis")
        felter[n] = v
    return felter


def afstem_bevis(plan_sha: str, bevis: dict, kvit: list) -> None:
    """Beviset (kørslens sidste linje) skal høre til den givne plan.json og præcis de kvitteringer, der er givet."""
    saet = [k["saet"] for k in kvit]
    ok = (bevis.get("plan") == plan_sha and bevis.get("saet") == str(len(saet))
          and bevis.get("foerste") == str(min(saet, default="")) and bevis.get("sidste") == str(max(saet, default="")))
    if not ok:
        raise _kvit_fejl("bevis")


def afstem(plan: dict, kvit: list) -> list:
    """Kvitteringen skal være præcis de sæt, planen forventer (ét pr. muterende kald), i kørselsrækkefølge.
    Kørslen er én transaktion, så alle linjer har samme oprettet-tidspunkt."""
    if len({k["oprettet"] for k in kvit}) > 1:
        raise _kvit_fejl("oprettet")
    forventet = {k["nr"]: str(k["afgoerelse"]) for k in plan["kald"] if plan["forventet"]["saet"][str(k["nr"])]}
    set_kald = set()
    set_saet = set()
    for k in kvit:
        if k["kald"] in set_kald:
            raise _kvit_fejl(f"kald {k['kald']} står to gange")
        if k["saet"] in set_saet:
            raise _kvit_fejl(f"sæt {k['saet']} står to gange")
        set_kald.add(k["kald"])
        set_saet.add(k["saet"])
        if k["kald"] not in forventet:
            raise _kvit_fejl(f"sæt {k['saet']}: kald {k['kald']} skulle ikke have et sæt")
        if k["afgoerelse"] != forventet[k["kald"]]:
            raise _kvit_fejl(f"sæt {k['saet']}: afgørelsen passer ikke til planen")
        if k["actor"] != plan["redaktoer_uid"]:
            raise _kvit_fejl(f"sæt {k['saet']}: aktøren passer ikke til planen")
    mangler = sorted(set(forventet) - set_kald)
    if mangler:
        raise _kvit_fejl(f"kald {mangler[0]} mangler i kvitteringen")
    kvit = sorted(kvit, key=lambda k: k["kald"])
    if [k["saet"] for k in kvit] != sorted(k["saet"] for k in kvit):
        raise _kvit_fejl("sæt-id'erne følger ikke kørselsrækkefølgen")
    return kvit


# ---------- berørte rækker ----------

class _FortrydOmfang:
    """Samme felter som sqlblok._Omfang (til blok._del4), men afledt af kaldene alene: eksisterende steder i argumenterne,
    stederne under de flyttede fakta samt fakta og godser på dem. Nye steder indgår ikke (de skal være væk)."""

    def __init__(self, foer: dict, kald: list, genbrug: dict):
        ref = blok._Ref(genbrug)
        self.steder = {blok._int(s["id"]): s for s in foer.get("steder", [])}
        self.fakta = {blok._int(f["id"]): f for f in foer.get("fakta", [])}
        self.godser = {blok._int(g["id"]): g for g in foer.get("godser", [])}
        self.former = {blok._int(n["id"]): n for n in foer.get("navneformer", [])}
        self.koblinger = {blok._int(k["fact_id"]): blok._int(k["navneform_id"]) for k in foer.get("koblinger", [])}
        P = set()
        fakta_i_kald = set()
        for k in kald:
            for a in ("p_id", "p_parent_id", "p_fra", "p_til"):
                v = k["args"].get(a)
                e = ref.eksisterende(v) if v is not None else None
                if e is not None:
                    P.add(e)
            for fid in k["args"].get("p_fact_ids") or []:
                fakta_i_kald.add(blok._int(fid))
        for fid in fakta_i_kald:
            f = self.fakta.get(fid)
            if f is not None and f.get("sted_id") is not None:
                P.add(blok._int(f["sted_id"]))
        for pid in sorted(P):
            if pid not in self.steder:
                raise SystemExit(f"STEDER_FASE4_REGEL 9: sted {pid} er berørt af kaldene, men står ikke i foer.json")
        self.P = sorted(P)
        F = set(fakta_i_kald)
        for fid, f in self.fakta.items():
            if f.get("sted_id") is not None and blok._int(f["sted_id"]) in P:
                F.add(fid)
        self.F = sorted(F)
        self.E = sorted(eid for eid, g in self.godser.items()
                        if any(g.get(c) is not None and blok._int(g[c]) in P for c in ("sted_id", "godssted_id")))


def _genbrug(plan: dict) -> dict:
    g = {}
    for k in plan["kald"]:
        r = plan["forventet"]["retur"][str(k["nr"])]
        if k["fn"] == "red_opret_sted" and not r.get("ny"):
            g[k["noegle_ud"]] = r["id"]
    return g


# ---------- SQL ----------

def _laase() -> str:
    return f"""
-- 2. Fortrydelsens låse (som red_fortryd_change_set): kontraktlåsen delt -> fortryd/slet eksklusiv -> strukturlåsen.
DO {DO}
BEGIN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0));
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet',0));
  PERFORM private.steder_struktur_laas();
END {DO};
"""


def _kvitteringskontrol(kvit: list) -> str:
    raekker = [[str(k["kald"]), str(k["saet"]), blok._lit(k["actor"]), blok._lit(k["oprettet"]), blok._lit(k["digest"])]
               for k in kvit]
    v = blok._values([("kald", "int"), ("saet", "bigint"), ("actor", "uuid"), ("oprettet", "text"), ("digest", "text")],
                     raekker)
    return f"""
-- 3. Kvitteringen genfindes under låsene, og hvert sæts digest genberegnes (samme udtryk som kvitteringen).
DO {DO}
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM {v} ORDER BY kald LOOP
    IF NOT EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.id = r.saet AND cs.operation = '{blok.OPERATION}'
                     AND cs.actor_id = r.actor AND cs.reverterer_id IS NULL
                     AND NOT EXISTS (SELECT 1 FROM public.change_set fs WHERE fs.reverterer_id = r.saet)
                     AND to_char(cs.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') = r.oprettet)
       OR coalesce((SELECT {blok.HAENDELSE_DIGEST_SQL} FROM public.change_event WHERE change_set_id = r.saet), '-')
          IS DISTINCT FROM r.digest THEN
      RAISE EXCEPTION 'STEDER_FASE4_FORTRYD_KVITTERING %', r.saet USING ERRCODE = '40001';
    END IF;
  END LOOP;
END {DO};
"""


def _fortryd_kald(saet_omvendt: list) -> str:
    dele = ["\n-- 4. Ét kald pr. sætning (hver sin statement_timeout), i omvendt rækkefølge, p_force = false.\n"]
    dele += [f"SELECT public.red_fortryd_change_set({s}, false);\n" for s in saet_omvendt]
    return "".join(dele)


def _efterkontrol(omfang, saet: list, andre: list) -> str:
    ider = "ARRAY[" + ",".join(str(s) for s in sorted(saet)) + "]::bigint[]"
    # Før-billedets sammenligning mod foer.json genbruges; fejlkoden bliver STEDER_FASE4_EFTER: fortryd <del>.
    # andre: kørslens øvrige sæt (ved én afgørelse); deres rækker er ændret af andre afgørelser og sammenlignes ikke.
    sammenlign = (blok._del4(omfang, andre)
                  .replace("STEDER_FASE4_FOERBILLEDE: ", "STEDER_FASE4_EFTER: fortryd ")
                  .replace("-- 4. Før-billedet under låsene: hver afvigelse fra foer.json stopper blokken, før noget er skrevet.",
                           "-- 5a. De berørte rækker er som i foer.json."))
    return f"""
-- 5. Udsatte vagter nu, derefter domænerækkerne mod foer.json.
SET CONSTRAINTS ALL IMMEDIATE;
{sammenlign}
-- 5b. Rækker, sættene oprettede, er væk, og hvert sæt har fået sin fortrydelse.
DO {DO}
DECLARE v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.change_event ce
   WHERE ce.change_set_id = ANY({ider}) AND ce.op = 'INSERT'
     AND ((ce.tabel = 'place' AND EXISTS (SELECT 1 FROM public.place p WHERE p.id = (ce.row_pk->>'id')::bigint))
       OR (ce.tabel = 'place_navneform'
           AND EXISTS (SELECT 1 FROM public.place_navneform n WHERE n.id = (ce.row_pk->>'id')::bigint)));
  IF v_n > 0 THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: fortryd nye rækker (% står tilbage)', v_n USING ERRCODE = '40001';
  END IF;
  SELECT count(*) INTO v_n FROM public.change_set cs WHERE cs.reverterer_id = ANY({ider}) AND cs.operation = 'fortryd';
  IF v_n <> {len(saet)} THEN
    RAISE EXCEPTION 'STEDER_FASE4_EFTER: fortryd sæt (% af {len(saet)} fortrudt)', v_n USING ERRCODE = '40001';
  END IF;
END {DO};
-- 6. Beviset (sidste linje).
SELECT 'STEDER_FASE4_FORTRYDT saet={len(saet)}' AS fortrydt;
"""


def byg_fortryd(plan: dict, foer: dict, kvit: list, afgoerelse: str | None = None) -> str:
    uid = plan["redaktoer_uid"]
    if not blok.UUID.match(uid or ""):
        raise SystemExit("STEDER_FASE4_REGEL 0: redaktør-uid'en i planen er ikke en kanonisk UUID")
    kvit = afstem(plan, kvit)
    kald = plan["kald"]
    andre = []
    if afgoerelse is not None:
        andre = [k["saet"] for k in kvit if k["afgoerelse"] != str(afgoerelse)]
        kvit = [k for k in kvit if k["afgoerelse"] == str(afgoerelse)]
        kald = [k for k in kald if str(k["afgoerelse"]) == str(afgoerelse)]
        if not kvit:
            raise _kvit_fejl(f"afgørelse {afgoerelse}: ingen sæt i kvitteringen")
    omfang = _FortrydOmfang(foer, kald, _genbrug(plan))
    saet = [k["saet"] for k in kvit]
    hoved = (f"-- Steder fase 4: fortryd (genereret af tools/steder-fase4/fortryd.py; ret ikke i hånden).\n"
             f"-- {len(saet)} sæt {'for afgørelse ' + str(afgoerelse) if afgoerelse is not None else 'fra hele kørslen'}"
             f", fortrydes i omvendt rækkefølge. Kør i ÉN transaktion som ejer: psql -X -1 -v ON_ERROR_STOP=1 -f fortryd.sql.\n"
             f"-- Filen har ingen BEGIN/COMMIT og ingen psql-metakommandoer. Udskriften går til en privat fil.\n")
    return "".join([hoved, blok._del1(uid), _laase(), _kvitteringskontrol(kvit), _fortryd_kald(list(reversed(saet))),
                    _efterkontrol(omfang, saet, andre)])


def fortryd(udskrift: Path, plan: Path, foer: Path, ud: Path, afgoerelse: str | None = None) -> str:
    ud = ind.sti_privat(Path(ud))
    for p in (ud, Path(str(ud) + ".sha256")):
        if p.exists() or p.is_symlink():
            raise SystemExit(f"STEDER_FASE4_STI: filen findes allerede: {p}")
    plan_d = json.loads(Path(plan).read_text(encoding="utf-8"))
    foer_d = json.loads(Path(foer).read_text(encoding="utf-8"))
    if hashlib.sha256(Path(foer).read_bytes()).hexdigest() != (plan_d.get("input_sha") or {}).get("foer"):
        raise _kvit_fejl("foer")
    tekst = Path(udskrift).read_text(encoding="utf-8")
    kvit = laes_kvitteringer(tekst)
    afstem_bevis(hashlib.sha256(Path(plan).read_bytes()).hexdigest(), laes_bevis(tekst), kvit)
    sql = byg_fortryd(plan_d, foer_d, kvit, afgoerelse).encode("utf-8")
    sha = ind.skriv_privat(ud, sql)
    ind.skriv_privat(Path(str(ud) + ".sha256"), f"{sha}  {ud.name}\n".encode())
    return sha


def main(argv=None) -> int:
    a = list(sys.argv[1:] if argv is None else argv)
    afg = None
    if "--afgoerelse" in a:
        i = a.index("--afgoerelse")
        if i != len(a) - 2:
            raise SystemExit("brug: fortryd.py <psql-udskrift> <plan.json> <foer.json> <ud.sql> [--afgoerelse <id>]")
        afg = a[i + 1]
        a = a[:i]
    if len(a) != 4:
        raise SystemExit("brug: fortryd.py <psql-udskrift> <plan.json> <foer.json> <ud.sql> [--afgoerelse <id>]")
    print(fortryd(Path(a[0]), Path(a[1]), Path(a[2]), Path(a[3]), afg))
    return 0


if __name__ == "__main__":
    sys.exit(main())
