#!/usr/bin/env python3
"""Hele vejen for to opdigtede tillæg i samme base (#883 opgave 12b). Køres af tests/sql/test-tillaeg-ende-til-ende.sh.

Det første er uden ny bogtekst og ligger oven på en almindelig import (som 7b). Det andet er en opdigtet præsensliste om nulevende og går gennem de rigtige
programmer fra tekst til base: parser, eksport, forslag, forslagskørsler, godkendelsesark, svar, pakke, prøvekørsel og skrivning. Alle rækker i alle
tabeller tælles før og efter hvert skridt, og tallene skal være dem, arket siger. Til sidst slettes en omtalt person helt, og det første tillæg fortrydes."""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

import tillaeg_program as tp
from tillaeg_program import AKTOER, BASE, E, PRAEFIKS, ROD, S, TMP, aftryk, forskel, json_svar, kraev, psql

L = ROD / ".claude/skills/daa-presens/scripts"
sys.path.insert(0, str(L))
import presens_forslag as pf  # noqa: E402
import presens_kernark as pk  # noqa: E402
KILDE, STAMTAVLE, LISTE = 990071, 990061, "ee-liste"
PRAEDIKATER = "person.name,person.title,person.occupation,person.birth,person.death,event.marriage"
TEKST = """#pdfside 10
**TESTSLÆGT**
{k:Opdigtet slægt.}
**I LINJE**
**1. GREN**
{sp:Hans} Peter Testslægt°, * 1. maj 1950 i Prøveby (Prøve K.), skovrider, g. 4. aug. 1975 i Prøveby K. m. {sp:Karen} Holm, * 5. sept. 1952, smed. [Hemmelig Allé 3, Fyn]. Børn:
a. Greve {sp:Emil} Hans, * 6. okt. 1977 i Eksempelby (Eks K.), cand.mag., g. 1° 7. nov. 2004 m. Ida Lund, * 8.
dec. 1978, skilt 2010; 2° 9. jan. 2012 i Eksempelby (b.v.) m. {sp:Lise} Vang, * 10. febr. 1980.
b. {k:Komtesse }{spk:Nina}{k:, * 13. maj 1980, † 2. juni 1999.}
c. {sp:Søren} Bo, * 3. marts 1983, tømrer.
**2. GREN**
{k:Greve }{spk:Otto}{k: Testslægt, * 3. marts 1940, † 4. april 2001, g. 5. maj 1965 i Prøveby K. m. }Eva Berg. Børn:
a. {spk:Frede}{k:, * 8. aug. 1966, † 9. sept. 2011.}
b. {spk:Gerda}{k:, * 1. april 1968, † 2. maj 2005.}
c. {sp:Vera} Ophelia, * 11. nov. 1971, vævermester.
#side 12
"""
#: Listens poster → stamtavlens poster (tillaeg-ende-til-ende-opsaet.sql). Søren (#004) er ikke genfundet, og Vera (#008) er holdt helt ude.
NODER = {1: 98301, 2: 98302, 3: 98303, 5: 98305, 6: 98306, 7: 98307}
HANS, KAREN, EMIL, IDA, LISE, NINA, OTTO, EVA, ROSA, FREDE, GERDA = (-98201, -98202, -98203, -98204, -98205, -98207, -98208, -98209, -98210, -98211, -98212)
#: Ord, der aldrig må stå i en udskrift: navne fra listen og basen, bopælen og den udeladte.
NAVNE = re.compile("testslægt|hans peter|karen|holm|emil|ida lund|lise|vang|nina|søren|otto|berg|frede|gerda|vera|ophelia|hemmelig|skovrider|vævermester|syerske|hofjæger|baron|tvilling|kapret", re.I)


#: Listens private mappe; tillaeg_to_lister.py skifter den for hver liste.
MAPPE = "liste"


def fil(navn: str) -> Path:
    return TMP / MAPPE / navn


def koer(*args, fejl: "str | None" = None, miljoe: "dict | None" = None) -> str:
    """Et program i kæden. `fejl`: det skal stoppe med netop den kode."""
    r = subprocess.run([str(a) for a in args], capture_output=True, text=True, env=E | {"PGDATABASE": BASE, "PYTHONDONTWRITEBYTECODE": "1"} | (miljoe or {}))
    kraev(not NAVNE.search(tp.uden_id(r.stdout + r.stderr)), f"udskriften rummer navne eller bogens ord: {Path(str(args[1])).name}")
    if fejl:
        kraev(r.returncode != 0 and fejl in r.stderr, f"ventede {fejl}: {r.returncode} {r.stdout[-300:]}{r.stderr[-600:]}")
    else:
        kraev(r.returncode == 0, f"{Path(str(args[1])).name}: {r.stdout[-300:]}{r.stderr[-900:]}")
    return r.stdout


def py(navn: str, *args, **valg) -> str:
    return koer(sys.executable, L / navn, *args, **valg)


def spoerg(sti: Path, ud: str, foer: tuple = (), **valg) -> dict:
    """Et læsende opslag → en privat fil gennem `presens_kernark.py gem`, som vejledningen siger.  `foer`: ændringer, opslaget skal se, men basen ikke beholde."""
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", *(x for k, v in valg.items() for x in ("-v", f"{k}={v}")), "-d", BASE,
                        *(x for s in (("BEGIN", *foer) if foer else ()) for x in ("-c", s)), "-f", str(sti), *(("-c", "ROLLBACK") if foer else ())], env=E, capture_output=True, text=True)
    kraev(r.returncode == 0, f"{sti.name}: {r.stderr[-600:]}")
    g = subprocess.run([sys.executable, L / "presens_kernark.py", "gem", "--ud", fil(ud)], input=r.stdout, env=E, capture_output=True, text=True)
    kraev(g.returncode == 0 and g.stdout == "" and fil(ud).stat().st_mode & 0o777 == 0o600, f"{sti.name}: svaret blev ikke gemt privat: {g.stderr[-300:]}")
    return json.loads(fil(ud).read_text())


def proev_opslag() -> None:
    """Stamtavlens post genkender kun nogen, når den har netop én hovedperson, og både post og kobling er accepteret."""
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-v", f"kendte={L}/presens_kendte.sql", "-d", BASE, "-f", str(ROD / "tests/sql/import-kontrol/tillaeg-opslag.sql")],
                       env=E, capture_output=True, text=True)
    kraev(r.returncode == 0, f"tillaeg-opslag: {r.stderr[-600:]}")
    svar = json.loads(r.stdout)
    kraev({k: v["person_id"] for k, v in svar["kendte"].items()} == {"a": -98391, "e": -98394} and svar["ikke_fundet"] == ["b", "c", "d", "f"], f"stamtavlens poster: {svar}")


def antal() -> dict:
    return {k: int(v.split("|")[0]) for k, v in aftryk().items()}


def spor(moenster: str) -> dict:
    """Hvor i basen et ord står: rækker pr. tabel, hvis hele tekst rummer det."""
    tabeller = psql("SELECT n.nspname||'.'||quote_ident(c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind='r' ORDER BY 1").splitlines()
    svar = psql(" UNION ALL ".join(f"SELECT '{t}|'||count(*) FROM {t} x WHERE x::text ~ '{moenster}'" for t in tabeller))
    return {t: int(n) for t, n in (l.split("|") for l in svar.splitlines()) if n != "0"}


def vaekst(foer: dict, efter: dict) -> dict:
    return {k: efter[k] - foer.get(k, 0) for k in sorted(efter) if efter[k] != foer.get(k, 0)}


LAESERE = {"gaest": ("anon", ""), "medlem": ("authenticated", "11000000-0000-0000-0000-00000000ca02")}


def laes(kalder: str) -> dict:
    """Hvad en gæst eller et medlem selv kan læse, som rækker: {tabel: {id: hele rækken}}. Rolle og uid sættes begge, som i fixtures/kalder-matrix.sql."""
    rolle, uid = LAESERE[kalder]
    dele = [f"SELECT 'person',id::text,to_jsonb(x)::text FROM public.person x", "SELECT 'fact',id::text,to_jsonb(x)::text FROM public.fact x",
            "SELECT 'assertion',id::text,to_jsonb(x)::text FROM public.assertion x", "SELECT 'conclusion',target_type||target_id,to_jsonb(x)::text FROM public.conclusion x",
            "SELECT 'citation',id::text,to_jsonb(x)::text FROM public.citation x", "SELECT 'narrative',id::text,to_jsonb(x)::text FROM public.narrative x"]
    r = subprocess.run(["psql", "-X", "-q", "-At", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-d", BASE], env=E, capture_output=True, text=True,
                       input=f"BEGIN;\n\\i {ROD}/tests/sql/fixtures/kalder-matrix.sql\nSELECT pg_temp.km_kaldere() \\g /dev/null\nSELECT set_config('request.jwt.claim.sub','{uid}',true) \\g /dev/null\n"
                       f"SELECT 'rolle',coalesce(public.current_rolle()::text,'ingen'),'';\nSET LOCAL ROLE {rolle};\n" + ";\n".join(dele) + ";\nROLLBACK;\n")
    kraev(r.returncode == 0, f"læser som {kalder}: {r.stderr[-500:]}")
    ud: dict = {}
    for l in r.stdout.splitlines():
        t, i, raa = l.split("\t", 2)
        ud.setdefault(t, {})[i] = raa
    profil = next(iter(ud.pop("rolle")))
    kraev(profil == "medlem", f"{kalder} læser som {profil}")      # også en gæst uden uid er »medlem« her; det afgørende er, at ingen er redaktion
    return ud


def laes_alle() -> dict:
    return {k: laes(k) for k in LAESERE}


def nye_raekker(foer: dict, efter: dict) -> dict:
    return {k: {t: [json.loads(efter[k][t][i]) for i in sorted(set(efter[k][t]) - set(foer[k].get(t, {})))] for t in efter[k]} for k in efter}


def forventet_i_public(ark: dict) -> dict:
    """Rækkerne i public, regnet af arket alene."""
    nyt = sum(f["udfald"] == "nyt" for f in ark["fakta"]) + len(ark["vielser"])
    alle = len(ark["fakta"]) + len(ark["vielser"])
    return {k: v for k, v in {"public.fact": nyt, "public.conclusion": nyt, "public.assertion": alle, "public.citation": alle}.items() if v}


def bogfoert(imp: str) -> Counter:
    """Importens egen bogføring: nye rækker pr. tabel, minus dem, den selv har slettet."""
    raa = psql(f"SELECT CASE WHEN tabel LIKE '%.%' THEN tabel ELSE 'public.'||tabel END||'|'||count(*) FILTER (WHERE op='INSERT')-count(*) FILTER (WHERE op='DELETE') "
               f"FROM private.creation_import_write WHERE import_id='{imp}' GROUP BY tabel")
    return Counter({k: int(n) for k, n in (l.split("|") for l in raa.splitlines())})


def tael(foer: dict, bog_foer: Counter, imp: str, ark: dict, koblede: int, hvad: str) -> None:
    """Hver række, tillægget har skrevet, i alle basens tabeller: public er, hvad arket siger, og resten er præcis det, importen har bogført."""
    v = vaekst(foer, antal())
    public = {k: n for k, n in v.items() if k.startswith("public.")}
    kraev(public == forventet_i_public(ark), f"{hvad}: public voksede {public}, arket siger {forventet_i_public(ark)}")
    # Bogføringen fører ikke bog over sig selv.
    egne = {k: n for k, n in v.items() if k not in ("private.creation_import_batch", "private.creation_import_write")}
    bog = bogfoert(imp)
    bog.subtract(bog_foer)
    kraev(egne == {k: n for k, n in bog.items() if n}, f"{hvad}: rækkerne {egne}, bogføringen {bog}")
    skrevet = len(ark["fakta"]) + len(ark["vielser"])
    faste = {"private.creation_import_godkendelse": 1, "private.interpretation_promotion": skrevet, "private.creation_import_disposition": len(ark["dispositioner"]) + koblede}
    faste = {k: n for k, n in faste.items() if n}
    kraev({k: v.get(k) for k in faste} == faste, f"{hvad}: {({k: v.get(k) for k in faste})}, ventede {faste}")
    print(f"  {hvad}: {json.dumps(v)}")


class Tillaeg(tp.Proeve):
    """Som programmets egne prøver, men basen er fælles for de to tillæg og bliver ikke lavet om."""

    def __init__(self, imp: str, ark_sti: Path):     # basen findes allerede
        self.imp, self.mappe, self.nr = imp, ark_sti.parent, 0
        self.ark = json.loads(ark_sti.read_text())
        (self.mappe / "maal.json").write_text(subprocess.run(["psql", "-X", "-At", "-d", BASE, "-f", str(S / "maal.sql")], env=E, capture_output=True, text=True, check=True).stdout)

    def koer(self, sti, *flag, **valg):
        kode, ud = super().koer(sti, *flag, **valg)
        kraev(not NAVNE.search(tp.uden_id(ud)), f"udskriften rummer navne eller bogens ord: {ud}")
        return kode, ud

    def udgiv(self, hvad: str) -> dict:
        foer, foer_antal, bog = aftryk(), antal(), bogfoert(self.imp)
        kode, ud = self.koer(self.pakke(), "--dry-run")
        kraev(kode == 0 and forskel(foer, aftryk()) == [], f"{hvad}, prøvekørsel: {ud}")
        sti = self.pakke()
        koblede = sum(e["element_id"].startswith("tillaeg:person:") for m in json.loads(sti.read_text())["manifester"] for e in json.loads((sti.parent / m["sti"]).read_text())["operations"])
        kode, ud = self.koer(self.autoriser(sti), "--apply")
        kraev(kode == 0 and self.status()["status"] == "publiceret", f"{hvad}: {ud}")
        svar = json_svar(ud)
        kraev(svar["taelling"]["anon"]["nulevende"] == {} and svar["taelling"]["medlem"]["nulevende"] == {}, f"{hvad}: noget nyt om nulevende: {ud}")
        tael(foer_antal, bog, self.imp, self.ark, koblede, hvad)
        return svar


# --- kæden fra listens tekst ---------------------------------------------------------------------------------------------

def liste_til_plan() -> None:
    fil("").mkdir(mode=0o700)
    fil("liste.txt").write_text(TEKST, encoding="utf-8")
    fil("sammenligning.json").write_text(json.dumps({"identitet": {k: n for n in NODER for k in (f"daa:test#{n:03d}", f"daa:2018-20#ACC-{NODER[n]}")}}))
    py("presens_parser.py", fil("liste.txt"), "--udgave", "daa:test", "--slaegtsnavn", "Testslægt", "--ud", fil("poster.json"))
    e = [fil("poster.json"), "--sammenligning", fil("sammenligning.json"), "--pdf-sha256", "0" * 64]
    py("presens_eksport.py", *e, "--ud", fil("foer.json"))
    foer = json.loads(fil("foer.json").read_text())
    fil("udelad.json").write_text(json.dumps({"format": "daa-presens-udelad/1", "udgave": foer["udgave"], "tekst_sha256": foer["tekst_sha256"], "poster": ["daa:test#008"], "personer": [],
                                              "stykker": {}, "daekkede": {}}))
    py("presens_eksport.py", *e, "--udelad", fil("udelad.json"), "--slaegtsnavn", "Testslægt", "--ud", fil("importklar.json"))
    # Bopælen afgøres her: hele teksten går i basen med det første manifest, længe før der er et ark.  Uden et svar for hele listen er der ingen plan.
    plan = ["plan", fil("importklar.json"), "--poster", fil("poster.json"), "--ud", fil("plan.json")]
    py("presens_forslag.py", *plan, fejl="FORSLAG_BOPAEL_IKKE_GENNEMSET")
    print("  gennemsyn:", py("presens_forslag.py", "bopael", fil("importklar.json"), "--poster", fil("poster.json"), "--ud", fil("bopael.json")).strip())
    kraev(fil("bopael.json").stat().st_mode & 0o777 == 0o600, "gennemsynet kan læses af andre")
    plan += ["--bopael", fil("bopael.json")]
    py("presens_forslag.py", *plan, fejl="FORSLAG_BOPAEL_IKKE_LAEST")
    syn = json.loads(fil("bopael.json").read_text())
    kraev([p["nr"] for p in syn["poster"]] == list("1234567") and "Hemmelig" not in json.dumps(syn) and "Vera" not in json.dumps(syn), "gennemsynet er ikke hele listen, som den sendes til basen")
    syn |= {"svar": pf.LAEST, "hvem": "CL"}
    fil("bopael.json").write_text(json.dumps(syn | {"poster": [p | {"svar": pf.ER_BOPAEL if p["nr"] == "4" else None} for p in syn["poster"]]}))
    py("presens_forslag.py", *plan, fejl="BOPAEL_UDEN_KLAMME:daa:test#004")
    fil("bopael.json").write_text(json.dumps(syn))
    # En eksport med en udeladt skal prøves mod den uden; ellers stopper planen, og intet bliver liggende.
    py("presens_forslag.py", *plan, fejl="FORSLAG_UDELAD_IKKE_EFTERPROEVET")
    kraev(not fil("plan.json").exists(), "en plan uden gennemsyn eller efterprøvning blev liggende")
    print("  plan:", py("presens_forslag.py", *plan, "--foer", fil("foer.json"), "--slaegtsnavn", "Testslægt").strip())
    kraev("Vera" not in fil("plan.json").read_text() and "Hemmelig" not in fil("plan.json").read_text(), "planen rummer den udeladte eller en bopæl")
    py("presens_forslag.py", "profiler", fil("plan.json"), "--navn", LISTE, "--citat", "DAA prøve, s. {page_from}", "--praedikater", PRAEDIKATER, "--ud", fil("profiler.json"))


def forbered_liste(kilde: int = KILDE, navn: str = LISTE, udgave: str = "1901") -> str:
    """Kilden, dens mærke, profilerne og importen, som en redaktør opretter dem, og derefter de fire forslagskørsler gennem apply_reimport.R."""
    profiler = json.loads(fil("profiler.json").read_text())["profiler"]
    raekker = json.dumps(profiler).replace("'", "''")
    psql(f"BEGIN; SELECT set_config('request.jwt.claim.sub','{AKTOER}',true); INSERT INTO public.source(id,titel,udgave,slags) VALUES ({kilde},'opdigtet liste','{udgave}','DAA-udgave');"
         f"INSERT INTO private.bogtekst_sletbar(source_id,grund) VALUES ({kilde},'opdigtet liste');"
         "INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) "
         f"SELECT {kilde},x->>'profile_id',x->>'profile_version',x->>'profile_sha256',x->'writer_config' FROM jsonb_array_elements('{raekker}'::jsonb) x;"
         f"SELECT public.red_create_import('{navn}',{kilde},(SELECT jsonb_agg(jsonb_build_object('profile_id',x->>'profile_id','profile_sha256',x->>'profile_sha256')) "
         f"FROM jsonb_array_elements('{raekker}'::jsonb) x)); COMMIT;")
    imp = psql(f"SELECT id FROM private.creation_import WHERE import_key='{navn}'")
    for trin in ("kilde", "klausul", "persona", "forslag"):
        ekstra = []
        if trin == "persona":
            spoerg(L / "presens_omtaler.sql", "omtaler.json", import_id=imp)
            ekstra = ["--omtaler", fil("omtaler.json")]
        m = fil(f"{trin}.json")
        py("presens_forslag.py", "manifest", fil("plan.json"), "--trin", trin, "--profiler", fil("profiler.json"), "--source-id", kilde, "--import-id", imp, *ekstra, "--ud", m)
        miljoe = {"DAA_REIMPORT_ACTOR_ID": AKTOER}
        koer("Rscript", "--no-environ", ROD / "tests/sql/import-kontrol/e2e_autoriser.R", "--manifest", m, "--preview-sha256", "7" * 64, "--ud", fil("autorisation.json"), miljoe=miljoe)
        koer("Rscript", "--no-environ", S / "apply_reimport.R", "--manifest", m, "--manifest-sha256", hashlib.sha256(m.read_bytes()).hexdigest(), "--preview-sha256", "7" * 64,
             "--apply", "--authorization", fil("autorisation.json"), miljoe=miljoe)
    return imp


def byg_ark(imp: str) -> tuple:
    """Personerne, det, siden viser nu, og arket. Svaret er (forslag, den tomme svarfil)."""
    py("presens_kernark.py", "noder", fil("plan.json"), "--eksport", fil("importklar.json"), "--ud", fil("noder.json"))
    spoerg(L / "presens_kendte.sql", "kendte.json", stamtavle=STAMTAVLE, noder=fil("noder.json").read_text())
    print("  personer:", py("presens_kernark.py", "personer", fil("plan.json"), "--eksport", fil("importklar.json"), "--kendte", fil("kendte.json"), "--ud", fil("personer.json")).strip())
    personer = json.loads(fil("personer.json").read_text())
    kraev(personer["ikke_koblet"] == ["daa:test#004"], f"ikke koblet: {personer['ikke_koblet']}")
    personer = personer["personer"]
    steder = sorted({v["sted"] for v in json.loads(fil("plan.json").read_text())["vielser"] if v["sted"]})
    visning = spoerg(L / "presens_visning.sql", "visning.json", import_id=imp, personer=json.dumps(sorted({p["person_id"] for p in personer.values()})), steder=json.dumps(steder))
    # Hvem der lever, er basens eget svar for hver person; arket bruger det til dødsfaldene.
    lever = json.loads(psql("SELECT jsonb_object_agg(id,levende) FROM public.person"))
    visning_lever = {p["id"]: p["levende"] for p in visning["personer"]}
    kraev(all(lever[str(i)] is v for i, v in visning_lever.items()) and visning_lever[FREDE] is True and visning_lever[HANS] is True and visning_lever[NINA] is False and visning_lever[OTTO] is False,
          f"visningens »levende« er ikke basens: {visning_lever}")
    forslag = spoerg(S / "tillaeg_forslag.sql", "forslag-ark.json", import_id=imp, maal=json.dumps(visning["maal"]))
    print("  ark:", py("presens_kernark.py", "byg", *arkfiler(), "--ud", fil("ark.html")).strip())
    kraev(fil("ark.html").stat().st_mode & 0o777 == 0o600, "arket kan læses af andre")
    # Ægtefællerne er med i målet, også den, listen ikke nævner; ellers ser kernen ikke, at en af dem er rettet.
    partnere = {p["id"] for f in visning["familier"] for p in f["partnere"]}
    kraev(ROSA in partnere and partnere <= set(visning["maal"]["personer"]), f"målet mangler ægtefæller: {partnere - set(visning['maal']['personer'])}")
    fakta = {(p["id"], f["faktatype"]): f["afklaret"] for p in visning["personer"] for f in p["fakta"]}
    kraev(fakta[FREDE, "titel"] is False and fakta[NINA, "titel"] is True, "en uafklaret titel er vist som afklaret")
    # Samme spørgsmål uden browser: listen og den tomme svarfil.
    py("presens_kernark.py", "spoergsmaal", *arkfiler(), "--ud", fil("spoergsmaal.txt"), "--skabelon", fil("skabelon.json"))
    skabelon, tekst = json.loads(fil("skabelon.json").read_text()), fil("spoergsmaal.txt").read_text()
    kraev(set(skabelon["svar"]) == set(re.findall(r'type="radio" name="([^"]+)"', fil("ark.html").read_text())), "siden og svarfilen spørger ikke om det samme")
    # Søren er ikke fundet hos os, og det skal arket sige; bogens forældre står ved siden af vores.
    kraev("IKKE KOBLET (1 af 11)" in tekst and "Forældre i bogen: " in tekst and "Forældre hos os: " in tekst, "arket mangler de ikke koblede eller forældrene")
    # Kun Frede er død i listen uden at være det hos os.
    kraev("DØDSFALD (1)" in tekst and "Hemmelig" not in tekst, "dødsfaldene i arket")
    return forslag, skabelon


def arkfiler() -> list:
    return [fil("plan.json"), "--profiler", fil("profiler.json"), "--forslag", fil("forslag-ark.json"), "--visning", fil("visning.json"), "--personer", fil("personer.json")]


def vist() -> dict:
    """Det, siden viser øverst om alle i basen, med arkets egne navne på felterne."""
    felter = {"Navn": "coalesce(nullif(visning_fuldt_navn,''),visning_navn)", "Titel": "visning_titel", "Født": "visning_foedt", "Død": "visning_doed", pk.FLORUIT: "visning_floruit"}
    raa = json.loads(psql("SELECT jsonb_object_agg(id,jsonb_build_array(" + ",".join(felter.values()) + ")) FROM public.person"))
    return {(int(i), felt): v for i, vaerdier in raa.items() for felt, v in zip(felter, vaerdier)}


def proev_flyttet() -> None:
    """Lige før udgivelsen: samme personer som i arket går igennem; er stamtavlens post siden koblet til en anden, stopper det."""
    noder = fil("noder.json").read_text()
    arg = ["efterse", fil("plan.json"), "--eksport", fil("importklar.json"), "--kendte", fil("kendte-nu.json"), "--personer", fil("personer.json"), "--ark", fil("ark.json")]
    spoerg(L / "presens_kendte.sql", "kendte-nu.json", foer=("SET LOCAL session_replication_role=replica", f"UPDATE private.source_persona_identity SET canonical_person_id={ROSA} "
           f"WHERE source_persona_id=(SELECT id FROM private.source_persona WHERE source_id={STAMTAVLE} AND persona_key='ACC-98306')"), stamtavle=STAMTAVLE, noder=noder)
    py("presens_kernark.py", *arg, fejl="KOBLING_FLYTTET:daa:test#006")
    spoerg(L / "presens_kendte.sql", "kendte-nu.json", stamtavle=STAMTAVLE, noder=noder)
    print("  lige før udgivelsen:", py("presens_kernark.py", *arg).strip())


def proev_fejl(imp: str) -> None:
    """Et ark, der er rettet, efter at mennesket svarede, eller en base, der er ændret siden: programmet skal stoppe, og intet må være skrevet."""
    ark = json.loads(fil("ark.json").read_text())
    noegle = {f["noegle"]: f for f in json.loads(fil("forslag-ark.json").read_text())["forslag"]}
    titel = next(f for f in ark["fakta"] if noegle[f["noegle"]]["praedikat"] == "person.title" and f["person_id"] == EMIL)
    vielse = next(v for v in ark["vielser"] if v["family_id"] == -98224)
    vaek = next(d for d in ark["dispositioner"] if d["grund"] == "afvist")
    navn = "UPDATE public.assertion SET vaerdi_tekst='%s' WHERE target_type='fact' AND target_id=(SELECT id FROM public.fact WHERE subjekt_type='person' AND subjekt_id=-98204 AND faktatype='navn')"
    foer = aftryk()
    for nr, (hvad, ret, sql, kode) in enumerate((
            ("vielsen på Ottos andet ægteskab", lambda: vielse.update(family_id=-98225), None, "TILLAEG_VIELSE_FAMILIE"),
            ("Emils nye titel uden ja", lambda: titel.update(maa_aendre_visning=False), None, "TILLAEG_TITEL_KORT"),
            ("Emil taget af listen over koblede personer", lambda: ark["personer"].remove(next(p for p in ark["personer"] if p["person_id"] == EMIL)), None, "TILLAEG_PERSON_AFVIGER"),
            ("en oplysning, der er faldet ud", lambda: ark["dispositioner"].remove(vaek), None, "TILLAEG_DAEKNING"),
            ("Idas navn rettet i Redaktion, siden arket blev lavet", None, navn, "TILLAEG_GRUNDLAG_AENDRET")), 1):
        gemt = json.dumps(ark)
        if ret:
            ret()
        mappe = fil(f"fejl-{nr}")
        mappe.mkdir(mode=0o700)
        (mappe / "ark.json").write_text(json.dumps(ark))
        if sql:
            psql("SET session_replication_role=replica; " + sql % "Ida Grund")
        try:
            t = Tillaeg(imp, mappe / "ark.json")
            udgang, ud = t.koer(t.pakke(), "--dry-run")
        except AssertionError as e:      # pakkebyggeren stopper allerede
            udgang, ud = 1, str(e)
        if sql:
            psql("SET session_replication_role=replica; " + sql % "Ida Lund")
        kraev(udgang == 1 and kode in ud, f"{hvad}: ventede {kode}: {ud[-800:]}")
        kraev(forskel(foer, aftryk()) == [], f"{hvad}: noget er skrevet: {forskel(foer, aftryk())}")
        ark.clear()
        ark.update(json.loads(gemt))
        titel, vielse, vaek = (next(r for r in ark[k] if r["noegle"] == x["noegle"]) for k, x in (("fakta", titel), ("vielser", vielse), ("dispositioner", vaek)))
        print(f"  fanget: {hvad} ({kode})")


def proev_liste(foer: dict) -> Tillaeg:
    liste_til_plan()
    offentligt = laes_alle()
    imp = forbered_liste()
    v = vaekst(foer, antal())
    kraev({k: n for k, n in v.items() if k.startswith("public.")} == {"public.source": 1}, f"forslagskørslerne har skrevet uden for bevislaget: {v}")
    kraev(nye_raekker(offentligt, laes_alle()) == {k: {t: [] for t in o} for k, o in offentligt.items()}, "forslagene kan ses, før tillægget er udgivet")
    forslag, skabelon = byg_ark(imp)
    noegle = {f["noegle"]: f for f in forslag["forslag"]}
    kort = {k: k.split(":")[0] for k in skabelon["svar"] if not k.startswith("gruppe:")}
    # Er det dem?  Emil og Frede har ingen fødsel hos os, og Fredes navn heller ikke; Gerdas fødselsår er et andet (skal datoen også gemmes?); og kun navnet peger på Ida, Lise og Eva.
    # Desuden Emils og Ottos nye titel og de to vielser hos personer med flere ægteskaber.
    kraev(Counter(kort.values()) == {"titel": 2, "vielse": 2, "dato": 1, "person": 6}, f"kortene er {Counter(kort.values())}")
    kraev({k for k, s in kort.items() if s == "person"} == {f"person:daa:test#{x}" for x in ("002", "002/v1", "002/v2", "005/v1", "006", "007")}, f"personkortene er {sorted(kort)}")
    kraev(set(skabelon["spoergsmaal"]) == set(skabelon["svar"]), "svarfilen har ikke spørgsmålet ved hvert id")
    # Emil bliver greve; Ottos titel får nej og må ikke komme på siden.
    otto = next(k for k, s in kort.items() if s == "titel" and noegle[k.split(":")[1]]["persona_key"].endswith("#005"))
    svar = {k: "nej" if k == otto else "ja" for k in skabelon["svar"]}
    ark = [*arkfiler(), "--svar", fil("kernesvar.json"), "--ud", fil("ark.json"), "--begrundelser", fil("afgoerelser.txt")]
    def gem(valg, **andet):
        fil("kernesvar.json").write_text(json.dumps(skabelon | {"svar": valg, "hvem": "CL", "begrundelser": {otto: "Han har allerede en titel."}} | andet))
    for hvad, valg, andet, kode in (("et manglende svar", {k: v for k, v in svar.items() if not k.startswith("titel")}, {}, "KORT_UBESVARET"), ("svar på en anden version", svar, {"plan_sha256": "0" * 64}, "SVAR_ANDEN_VERSION"),
                                    ("et svar på et andet spørgsmål", svar, {"spoergsmaal": skabelon["spoergsmaal"] | {otto: "Skal han hedde noget andet?"}}, "SVAR_ANDET_SPOERGSMAAL"),
                                    ("en gruppe ikke godkendt", svar | {"gruppe:nye": "nej"}, {}, "ARK_IKKE_GODKENDT"), ("ingen har skrevet under", svar, {"hvem": ""}, "SVAR_UDEN_HVEM")):
        gem(valg, **andet)
        py("presens_kernark.py", "ark", *ark, fejl=kode)
        kraev(not fil("ark.json").exists() and not fil("afgoerelser.txt").exists(), f"{hvad}: der blev alligevel et ark")
    gem(svar)
    print("  arket til kernen:", py("presens_kernark.py", "ark", *ark).strip())
    afgjort = fil("afgoerelser.txt").read_text()
    kraev("Svaret af: CL" in afgjort and "Begrundelse: Han har allerede en titel." in afgjort and fil("afgoerelser.txt").stat().st_mode & 0o777 == 0o600, "listen over afgørelser")
    kraev("hvis du svarer" not in afgjort and "Svarer du" not in afgjort, "listen over afgørelser er stadig betinget, efter at der er svaret")
    sag = pk.Sag(*(json.loads(Path(x).read_text()) for x in arkfiler() if not str(x).startswith("--")))
    lovet = sag.efter(sag.besvar(json.loads(fil("kernesvar.json").read_text())))
    # En vielse alene flytter Evas årstal, og det står i arket.
    kraev(lovet.get((EVA, pk.FLORUIT)) == ("1960", "1960–1965") and "1960–1965" in fil("ark.html").read_text(), "arket siger ikke, at vielsen ændrer årstallene")
    # Adelstitlen går foran den, vi har, og linjens slægtsnavn sættes efter et nyt navn; begge regler er serverens, og bagefter holdes svaret op mod den.
    kraev(lovet.get((EMIL, "Titel")) == ("Hofjægermester", "Greve") and lovet.get((FREDE, "Navn")) == (None, "Frede Testslægt"), "arket kender ikke reglen for titel eller navn")
    t = Tillaeg(imp, fil("ark.json"))
    kraev(t.ark["afgoerelse_sha256"] == hashlib.sha256(fil("kernesvar.json").read_bytes()).hexdigest(), "arket er ikke bundet til svarene")
    proev_flyttet()
    kraev({p for f in t.ark["fakta"] for p in [f["person_id"]]} <= {HANS, KAREN, EMIL, IDA, LISE, NINA, OTTO, EVA, FREDE, GERDA}, "arket nævner en fremmed person")
    kraev({v["family_id"] for v in t.ark["vielser"]} == {-98221, -98222, -98224}, f"vielserne: {t.ark['vielser']}")
    kraev(Counter(d["grund"] for d in t.ark["dispositioner"])["person_ukendt"] == 3, "Sørens tre oplysninger skal vælges fra")
    proev_fejl(imp)
    foer_laest = laes_alle()
    foer_vist = vist()
    t.udgiv("listen")
    nye = nye_raekker(foer_laest, laes_alle())
    levende = set(json.loads(psql("SELECT jsonb_agg(id) FROM public.person WHERE levende IS DISTINCT FROM false")))
    for kalder, tabeller in nye.items():
        fakta = tabeller["fact"]
        kraev(not [f for f in fakta if f["subjekt_type"] == "person" and f["subjekt_id"] in levende], f"{kalder} ser et nyt faktum om en nulevende")
        # Nyt for en læser: Ninas, Ottos og Evas og Gerdas nye fakta og Ottos og Evas vielse. Hans' og Emils vielser ses ikke.
        kraev([f["subjekt_id"] for f in fakta if f["subjekt_type"] == "family"] == [-98224], f"{kalder}: {fakta}")
        ventede = Counter(f["person_id"] for f in t.ark["fakta"] if f["udfald"] == "nyt" and f["person_id"] not in levende)
        kraev(Counter(f["subjekt_id"] for f in fakta if f["subjekt_type"] == "person") == ventede and ventede, f"{kalder}: {fakta}")
        kraev(tabeller["person"] == [] and tabeller["narrative"] == [], f"{kalder} ser en ny person eller tekst")
        kraev(not re.search("Hans|Karen|Emil|Ida|Lise|Frede", json.dumps(tabeller, ensure_ascii=False)), f"{kalder}: en nulevendes ord")
    efter_vist = vist()
    # Arket lovede netop det, siden nu viser anderledes, for alle i basen: hverken mere eller mindre.
    sket = {k: (foer_vist[k], efter_vist[k]) for k in efter_vist if foer_vist[k] != efter_vist[k]}
    kraev(sket == lovet, f"arket og siden er uenige: kun i arket {lovet.items() - sket.items()}, kun på siden {sket.items() - lovet.items()}")
    print("  ændret på siden, som arket sagde:", dict(sorted(Counter(felt for _, felt in sket).items())))
    kraev(efter_vist[EMIL, "Titel"] == "Greve" and efter_vist[OTTO, "Titel"] == "Kammerjunker", "titlerne følger ikke svarene")
    kraev(psql(f"SELECT levende FROM public.person WHERE id={FREDE}") == "t", "tillægget må ikke selv registrere nogen som død")
    return t


def slet_omtalt(liste: Tillaeg) -> None:
    """Hans' hustru har bedt om at blive slettet. Hun har sin egen post i listen, og det samme stykke står i mandens. Hun slettes helt; stykket i hans post
    dækkes af sig selv, og resten af hans post står (opgave 12d). Kontrollisten har én linje: hans vielse er læst af klausulen »g. 4. aug. 1975 i Prøveby K.
    m. Karen Holm,«, der rækker ind i hendes stykke. Den er også om hende, så redaktøren skal se den (opgave 12y); den spærrer ikke."""
    navn, resten = "Karen|Holm", "sept[.] 1952|1952-09-05|smed"
    kraev({"private.source_observation", "private.interpretation", "public.assertion"} <= set(spor(navn)), "navnet står ikke, hvor prøven tror")
    kraev({"private.source_observation", "private.source_mention", "private.source_record_occurrence"} <= set(spor(resten)), "oplysningerne står ikke, hvor prøven tror")
    hans = lambda: psql("SELECT string_agg(b.verbatim_text,'|' ORDER BY b.id) FROM private.source_observation b JOIN private.source_record_anchor_event a "  # noqa: E731
                        "ON a.occurrence_id=b.occurrence_id JOIN private.source_record r ON r.id=a.source_record_id "
                        f"WHERE r.source_id={KILDE} AND r.record_key='daa:test#001' AND b.parent_observation_id IS NULL")
    foer, post = laes_alle(), hans()
    j = json.loads(tp.redaktoer(f"public.red_slet_person_helt_preview({KAREN})::text"))
    kraev(j["blokeringer"] == [], j["blokeringer"])
    vielse, vaerdi = psql("SELECT i.id||'|'||(i.value->>'raw') FROM private.interpretation_current i JOIN private.source_persona s ON s.id=i.source_persona_id "
                          f"WHERE s.source_id={KILDE} AND s.persona_key='ee-liste:daa:test#001' AND i.predicate='event.marriage' AND i.status='accepted'").split("|")
    kraev(vaerdi == "g. 4. aug. 1975 i Prøveby K.", f"hans vielse: {vaerdi}")
    kraev([k for k in j["bogtekst"]["kontrol"] if k.get("source_id") == KILDE] == [
        {"grund": "bygger_paa_stykket", "tabel": "private.interpretation", "pk": {"id": vielse}, "kolonne": "value", "source_id": KILDE, "kan_daekkes": True}],
        f"listen er ikke kun hans vielse: {j['bogtekst']['kontrol']}")
    kraev([x for x in j["bogtekst"]["lister"] if x["source_id"] == KILDE] == [{"source_id": KILDE, "egne_poster": 1, "andres_poster": 1}], j["bogtekst"]["lister"])
    tp.redaktoer(f"public.red_slet_person_helt({KAREN},'{j['sha256']}')")
    kraev(spor(navn) == {} and spor(resten) == {}, f"hendes ord står stadig: {spor(navn)} {spor(resten)}")
    nu = hans()
    kraev(len(nu) == len(post) and nu != post and all(y in (x, "█") for x, y in zip(post, nu)) and "█" not in nu[:20], "mandens post har mistet andet end hendes stykke")
    kraev(laes_alle() == foer, "sletningen af en nulevende ændrede noget, en læser kan se")
    kraev(psql(f"SELECT count(*) FROM public.person WHERE id={KAREN}") == "0", "personen er der stadig")
    # Resten af listen står: kun hendes fakta og familien med Hans er væk.
    kraev(liste.status()["status"] == "publiceret", liste.status())


def main() -> int:
    tp.BASE = BASE
    subprocess.run(["createdb", "-T", f"{PRAEFIKS}_grund", BASE], env=E, check=True)
    proev_opslag()
    # 1: uden ny bogtekst, oven på en almindelig import
    (TMP / "grund").mkdir(mode=0o700)
    imp, ark = psql("SELECT import_id||' '||ark::text FROM public.program_proeve").split(" ", 1)
    (TMP / "grund/ark.json").write_text(ark)
    grund = Tillaeg(imp, TMP / "grund/ark.json")
    egne = lambda: psql("SELECT string_agg(x::text,E'\\n' ORDER BY id) FROM public.person x WHERE id>0") + psql("SELECT string_agg(f::text||a::text,E'\\n' ORDER BY f.id,a.id) FROM public.fact f "
                       "JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id WHERE f.subjekt_type='person' AND f.subjekt_id>0")
    foer_egne = egne()
    grund.udgiv("tillægget uden ny bogtekst")
    # 2: listen
    liste = proev_liste(antal())
    slet_omtalt(liste)
    # 4: det andet tillæg fortrydes. Netop dets rækker forsvinder, dets personer ser ud som før det, og listen står, som den stod
    foer, foer_laest = antal(), laes_alle()
    tp.fortryd(grund)
    v = {k: n for k, n in vaekst(foer, antal()).items() if k.startswith("public.") and k not in ("public.change_set", "public.change_event")}
    kraev(v == {k: -n for k, n in forventet_i_public(grund.ark).items()}, f"fortrydelsen: {v}")
    kraev(egne() == foer_egne, "grundlagets personer er ikke som før tillægget")
    vaek, nyt = nye_raekker(laes_alle(), foer_laest), nye_raekker(foer_laest, laes_alle())
    kraev(not any(r for t in nyt.values() for r in t.values()), f"fortrydelsen viser noget nyt: {nyt}")
    kraev(not re.search(r"-982\d\d\b", json.dumps(vaek)), "fortrydelsen tog noget fra listens personer")
    kraev(liste.status()["status"] == "publiceret" and grund.status()["status"] == "fortrudt", "status")
    return 0


if __name__ == "__main__":
    sys.exit(main())
