"""7b L2/L3, PR 1b: binder projektejerens godkendelse af arket til databasens tilstand.

Arket godkendes på én kopi af databasen og skrives senere. Imens kan en redaktør have rettet noget, eller en databaseændring kan
have givet tabellerne en ny kolonne. Derfor tages et nyt udtræk og en ny plan på en frisk kopi, og kommandoen her

  1. prøver, at arket og planen er præcis dem, der blev godkendt (sha256 i godkendelse.json),
  2. holder den nye plan og alt, arket viste, op mod den godkendte, og stopper ved enhver forskel (skrives i forskelle.json),
  3. finder de personer, familier, godser, organisationer, steder og forslag, leverancen rører (`p_maal`),
  4. henter kontrolsummen (`red_tillaeg_status`) på kopien og skriver binding-<leverance>.json.

L2 og L3 bindes hver for sig, men begge før L2 skrives. L2 lægger fakta på de samme personer, så L3's sum passer ikke bagefter, og planen kan
ikke laves igen, når dens forslag er skrevet. Derfor `--efter-import <L2's nøgle>`: på en frisk kopi hentes L3's sum uden L2's egne rækker. Er den
den samme som før, og er L2's egne rækker urørte, får bindingen den nye sum. Ellers stopper kommandoen.

Det opdager fornyelsen:
  * enhver ændring i L3's mål af en række, L2 ikke selv har indsat, også en rettelse af den før L2 blev skrevet (summen),
  * enhver ændring af en række, L2 har indsat, i de elleve tabeller i summen: en hændelse i ændringsloggen, også når indholdet er sat tilbage
    (en tilbagetrukket titel eller vielse, en læsefejlsrettelse, en redigering, der er fortrudt), eller et andet indhold end L2 efterlod.
Det opdager den ikke: en skrivning uden om ændringsloggen (direkte SQL, en rensning), som efterlader L2's række, som den var, og rækker i andre
tabeller end de elleve.

Hvad en godkendelse bindes til, er fastlagt i docs/superpowers/plans/2026-12-26-tillaegskerne.md.

Kommandoen (læser kun en lokal kopi; stdout og fejl er kun koder og antal):
  PGHOST=/tmp PGDATABASE=<kopi> python3 faktatillaeg_binding.py --mappe <ny udtraek+plan> --godkendt <det godkendte ark> --leverance L2
  PGHOST=/tmp PGDATABASE=<kopi> python3 faktatillaeg_binding.py --mappe <mappen med binding-L3.json> --leverance L3 --efter-import <L2's nøgle>
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

import faktatillaeg
from faktatillaeg import PlanFejl
from private_io import check_private_path, write_private_replace

SQL = Path(__file__).with_name("faktatillaeg_tilstand.sql")
FORMAT = "daa-faktatillaeg-binding/1"
FORMAT_PLAN = "daa-faktatillaeg-plan/1"
#: p_maal's seks lister; serveren kræver præcis dem.
ARTER = ("personer", "familier", "godser", "organisationer", "steder", "fortolkninger")
_LISTE = {"person": "personer", "family": "familier", "estate": "godser", "organisation": "organisationer"}
#: De elleve tabeller i kontrolsummen (private.tillaeg_tilstand).
DELE = {"person", "fact", "assertion", "citation", "conclusion", "relation", "family", "family_member", "estate", "organisation", "place"}
#: Grunde, hvis svar afhænger af, hvad databasen har: ændres det, kan svaret være et andet.
GRUNDE_FRA_BASEN = {"findes_i_forvejen", "samme_som_andet_forslag", "ingen_familie_med_begge", "ikke_et_gods"}
#: Det eneste svar, der kan bindes. Har projektejeren rettelser, laves planen og arket om først.
SVAR_I_ORDEN = "alt i orden, ingen rettelser"
IKKE_FAERDIG = '{"format": "ikke-faerdig"}\n'
_SHA = re.compile(r"[0-9a-f]{64}")
_UUID = re.compile(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")


def _delraekker(raekke: dict) -> list:
    return raekke.get("delresultater") or [raekke]


def find_maal(udtraek: dict, plan: dict, leverance: str) -> dict:
    """`p_maal` for én leverance: alt, der skrives på eller peges på, og det, en udeladelse bygger på. Sorteret og uden gentagelser.

    L3 tager alle godser og organisationer med: et valg eller en udeladelse kan bygge på navnet eller arten af en række, planen ikke nævner (et
    `ikke_gods`, et sammenlagt gods, en tvilling i basen). Prisen er, at en rettelse af et fremmed gods kræver en ny binding."""
    forslag = {f["noegle"]: f for f in udtraek["forslag"]}
    grupper = {p["id"]: set(p["gruppe"]) for p in udtraek["personer"]}
    partnere = {f["id"]: {p["id"] for p in f["partnere"]} for f in udtraek["familier"]}
    maal: dict = {a: set() for a in ARTER}
    for r in plan["raekker"]:
        if r["leverance"] != leverance:
            continue
        for x in _delraekker(r):
            if x["udfald"] == "kort":
                raise PlanFejl("FAKTATILLAEG_AABNE_KORT")
            if x["udfald"] == "skriv":
                if not _UUID.fullmatch(r["noegle"]):
                    raise PlanFejl("FAKTATILLAEG_NOEGLE_UGYLDIG")
                maal["fortolkninger"].add(r["noegle"])
            elif x["kode"] not in GRUNDE_FRA_BASEN:
                continue
            person = forslag[r["noegle"]]["person_id"]
            if person is not None:
                maal["personer"].add(person)
                if r["slags"] == "vielse":
                    # Den, en person er genkendt på, skal selv stå i målet (kernens krav 11): familien er valgt på navnet blandt alle ægtefællerne.
                    for hvem in partnere.values():
                        if hvem & (grupper.get(person, set()) | {person}):
                            maal["personer"].update(hvem)
            if x["maal"]:
                art, id_ = x["maal"]
                maal[_LISTE[art]].add(id_)
            if x["sted_id"] is not None:
                maal["steder"].add(x["sted_id"])
    if not maal["fortolkninger"]:
        raise PlanFejl("FAKTATILLAEG_INTET_AT_SKRIVE")
    if leverance == "L3":
        for liste in ("godser", "organisationer"):
            maal[liste].update(x["id"] for x in udtraek[liste])
    return {a: sorted(maal[a]) for a in ARTER}


def _vist(udtraek: dict, plan: dict) -> dict:
    """Det, arket viste, og planen bygger på, pr. nøgle: planens rækker, bogens ord, navnene på det, der peges på, og alt, personerne og deres
    familier har. En ændret oplysning hos en person kan gøre det godkendte forkert, også når planens række er den samme."""
    noegler = {r["noegle"] for r in plan["raekker"]}
    brugt: dict = {"estate": set(), "organisation": set(), "family": set(), "place": set(), "person": set()}
    for r in plan["raekker"]:
        for x in _delraekker(r):
            if x["maal"]:
                brugt[x["maal"][0]].add(x["maal"][1])
            if x["sted_id"] is not None:
                brugt["place"].add(x["sted_id"])
    brugt["estate"].update(i for g in plan["nye_godser"] for i in g["ligner"])
    brugt["organisation"].update(i for o in plan["nye_organisationer"] for i in o["ligner"])
    brugt["person"].update(f["person_id"] for f in udtraek["forslag"] if f["noegle"] in noegler and f["person_id"] is not None)
    brugt["estate"].update(g["id"] for g in udtraek["godser"] if g["sammenlagt_i"] in brugt["estate"])
    gruppe = set(brugt["person"]).union(*(p["gruppe"] for p in udtraek["personer"] if p["id"] in brugt["person"]))
    brugt["family"].update(f["id"] for f in udtraek["familier"] if any(p["id"] in gruppe for p in f["partnere"]))
    ejere = {"person": gruppe, "family": brugt["family"]}
    ud = {"raekker": {r["noegle"]: r for r in plan["raekker"]},
          "forslag": {f["noegle"]: f for f in udtraek["forslag"] if f["noegle"] in noegler},
          "nye_godser": {g["navn"] + "|" + ",".join(g["noegler"]): g for g in plan["nye_godser"]},
          "nye_organisationer": {o["navn"] + "|" + ",".join(o["noegler"]): o for o in plan["nye_organisationer"]},
          "fakta": {str(x["id"]): x for x in udtraek["fakta"] if x["subjekt"][1] in ejere.get(x["subjekt"][0], ())},
          "forhold": {str(x["id"]): x for x in udtraek["forhold"] if x["person_id"] in gruppe},
          "taellinger": {k: plan[k] for k in ("uden_for_planen", "navne_uden_binding")}}
    for art, liste in (("person", "personer"), ("family", "familier"), ("estate", "godser"), ("organisation", "organisationer"), ("place", "steder")):
        ud[liste] = {str(x["id"]): x for x in udtraek[liste] if x["id"] in brugt[art]}
    return ud


def forskelle(godkendt: "tuple[dict, dict]", ny: "tuple[dict, dict]") -> dict:
    """{del: [nøgler, der er ændret, kommet til eller forsvundet]} mellem to (udtræk, plan). Tom, når arket stadig gælder."""
    a, b = _vist(*godkendt), _vist(*ny)
    ud = {}
    for del_ in a:
        aendret = sorted(k for k in a[del_].keys() | b[del_].keys() if a[del_].get(k) != b[del_].get(k))
        if aendret:
            ud[del_] = aendret
    return ud


def laes_tilstand(svar: str) -> dict:
    kode = "FAKTATILLAEG_TILSTAND_UGYLDIG"
    d = faktatillaeg._json(svar, kode)
    t = d.get("tilstand") if isinstance(d, dict) else None
    if not (isinstance(t, dict) and set(t) == {"samlet", "dele"} and isinstance(t["dele"], dict) and set(t["dele"]) == DELE
            and all(isinstance(s, str) and _SHA.fullmatch(s) for s in (t["samlet"], *t["dele"].values()))):
        raise PlanFejl(kode)
    return t


def _hent_tilstand(psql, maal: dict, uden_import: str = "") -> dict:
    """Summen på kopien; med `uden_import` uden de rækker, den udgivne import selv har indsat, og et stop, hvis nogen siden har rørt dem."""
    try:
        exitkode, stdout, stderr = psql(SQL, {"maal": json.dumps(maal, separators=(",", ":")), "uden_import": uden_import})
    except (OSError, UnicodeError):
        raise PlanFejl("FAKTATILLAEG_PSQL_FEJL") from None
    if exitkode != 0:
        kendt = re.search(r"TILLAEG_MAAL_UGYLDIG|FAKTATILLAEG_IMPORT_IKKE_UDGIVET|FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN|REIMPORT_WRITER_ROLE_FORBIDDEN", stderr)
        raise PlanFejl(kendt[0] if kendt else "FAKTATILLAEG_PSQL_FEJL")
    return laes_tilstand(stdout)


def _laes(mappe: Path, navn: str) -> bytes:
    return check_private_path(mappe / navn, mappe).read_bytes()


def _sha(raa: bytes) -> str:
    return hashlib.sha256(raa).hexdigest()


def _laes_plan(mappe: Path) -> "tuple[bytes, dict, bytes, dict]":
    """Planen og det udtræk, den selv siger, den bygger på."""
    raa_plan, raa_udtraek = _laes(mappe, "plan.json"), _laes(mappe, "udtraek.json")
    plan = faktatillaeg._json(raa_plan, "FAKTATILLAEG_PLAN_UGYLDIG")
    if not (isinstance(plan, dict) and plan.get("format") == FORMAT_PLAN and isinstance(plan.get("grundlag"), dict)):
        raise PlanFejl("FAKTATILLAEG_PLAN_UGYLDIG")
    udtraek = faktatillaeg._laes_udtraek(raa_udtraek)
    if plan["grundlag"].get("udtraek_sha256") != _sha(raa_udtraek) or plan["grundlag"].get("import_key") != udtraek["import_key"]:
        raise PlanFejl("FAKTATILLAEG_GRUNDLAG_AFVIGER")
    faktatillaeg.tjek_daekning(udtraek, plan)
    return raa_plan, plan, raa_udtraek, udtraek


def _lokal_kopi():
    import run_import_chain  # den eneste vej til en database: en lokal kopi over en socket

    return run_import_chain.lokal_kopi_kald()[0]


def forny(mappe: Path, leverance: str, efter_import: str, psql=None) -> dict:
    """Bindingen igen, efter at en anden leverance er udgivet: kun gyldig, når intet andet end den er ændret siden."""
    ud = check_private_path(mappe / f"binding-{leverance}.json", mappe)
    binding = faktatillaeg._json(ud.read_bytes(), "FAKTATILLAEG_BINDING_UGYLDIG")
    if not (isinstance(binding, dict) and binding.get("format") == FORMAT and binding.get("leverance") == leverance
            and binding.get("efter_import") is None):
        raise PlanFejl("FAKTATILLAEG_BINDING_UGYLDIG")
    psql = psql or _lokal_kopi()
    uden = _hent_tilstand(psql, binding["p_maal"], efter_import)
    if uden != binding["tilstand"]:
        # Den gamle binding bliver stående: den er stadig beviset for, hvad der var godkendt.
        raise PlanFejl("FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN")
    binding.update(tilstand=_hent_tilstand(psql, binding["p_maal"]), tilstand_foer=uden, efter_import=efter_import)
    write_private_replace(ud, json.dumps(binding, ensure_ascii=False, indent=1, sort_keys=True) + "\n")
    return {"leverance": leverance, "maal": {a: len(binding["p_maal"][a]) for a in ARTER}, "fornyet": True}


def bind(mappe: Path, godkendt: Path, leverance: str, psql=None) -> dict:
    ud = check_private_path(mappe / f"binding-{leverance}.json", mappe)
    # En gammel binding eller en gammel liste må aldrig blive liggende efter en kørsel, der stopper.
    if ud.exists():
        write_private_replace(ud, IKKE_FAERDIG)
    sti_forskelle = check_private_path(mappe / "forskelle.json", mappe)
    write_private_replace(sti_forskelle, IKKE_FAERDIG)

    svar = faktatillaeg._json(_laes(godkendt, "godkendelse.json"), "FAKTATILLAEG_GODKENDELSE_UGYLDIG")
    raa_gl_plan, gl_plan, _, gl_udtraek = _laes_plan(godkendt)
    ark_sha = _sha(_laes(godkendt, "ark.html"))
    if not isinstance(svar, dict) or svar.get("ark_sha256") != ark_sha or svar.get("plan_sha256") != _sha(raa_gl_plan) \
            or svar.get("grundlag") != gl_plan["grundlag"]:
        raise PlanFejl("FAKTATILLAEG_GODKENDELSE_AFVIGER")
    if svar.get("svar") != SVAR_I_ORDEN:
        raise PlanFejl("FAKTATILLAEG_GODKENDELSE_MED_RETTELSER")

    raa_plan, plan, raa_udtraek, udtraek = _laes_plan(mappe)
    # Samme import og samme svar på de åbne udsnit; kun udtrækket må være et andet.
    if any(plan["grundlag"].get(k) != gl_plan["grundlag"].get(k) for k in ("import_key", "udsnit_sha256")):
        raise PlanFejl("FAKTATILLAEG_GRUNDLAG_AFVIGER")
    forskel = forskelle((gl_udtraek, gl_plan), (udtraek, plan))
    write_private_replace(sti_forskelle, json.dumps(forskel, ensure_ascii=False, indent=1, sort_keys=True) + "\n")
    if forskel:
        raise PlanFejl("FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN")

    maal = find_maal(udtraek, plan, leverance)
    psql = psql or _lokal_kopi()
    # Udtrækket igen fra samme database: ellers kunne summen komme fra en anden kopi end planen.
    if _sha(faktatillaeg._hent_udtraek(psql, udtraek["import_key"])[0].encode("utf-8")) != _sha(raa_udtraek):
        raise PlanFejl("FAKTATILLAEG_UDTRAEK_FORAELDET")
    tilstand = _hent_tilstand(psql, maal)
    binding = {"format": FORMAT, "leverance": leverance, "import_key": udtraek["import_key"], "ark_sha256": ark_sha,
               "godkendt_plan_sha256": svar["plan_sha256"], "plan_sha256": _sha(raa_plan), "udtraek_sha256": _sha(raa_udtraek),
               "p_maal": maal, "tilstand": tilstand}
    write_private_replace(ud, json.dumps(binding, ensure_ascii=False, indent=1, sort_keys=True) + "\n")
    return {"leverance": leverance, "maal": {a: len(maal[a]) for a in ARTER}, "samme_udtraek_som_godkendt": raa_udtraek == _laes(godkendt, "udtraek.json")}


def main(argv: "list[str] | None" = None, psql=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--mappe", required=True, type=Path, help="privat mappe uden for repoet med det nye udtræk og den nye plan")
    hvad = parser.add_mutually_exclusive_group(required=True)
    hvad.add_argument("--godkendt", type=Path, help="privat mappe uden for repoet med ark, plan, udtræk og godkendelse")
    hvad.add_argument("--efter-import", help="nøglen på den leverance, der er udgivet siden; fornyer bindingen i mappen")
    parser.add_argument("--leverance", required=True, choices=("L2", "L3"))
    a = parser.parse_args(argv)
    try:
        rapport = (bind(a.mappe, a.godkendt, a.leverance, psql) if a.godkendt else forny(a.mappe, a.leverance, a.efter_import, psql))
    except OSError:
        print("FAKTATILLAEG_FIL_FEJL", file=sys.stderr)
        return 2
    except Exception as fejl:  # ingen traceback og ingen besked, der kan rumme indhold: kun en kode
        kode = str(getattr(fejl, "kode", fejl))
        print(kode if re.fullmatch(r"[A-Z][A-Z0-9_]+", kode) else "FAKTATILLAEG_INTERN_FEJL", file=sys.stderr)
        return 2
    print(json.dumps(rapport, ensure_ascii=False, indent=1, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
