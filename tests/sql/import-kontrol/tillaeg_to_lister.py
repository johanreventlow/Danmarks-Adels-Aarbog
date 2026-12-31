#!/usr/bin/env python3
"""To præsenslister efter hinanden med nye personer, fra tekst til base (#883 opgave 12). Køres af tests/sql/test-tillaeg-ende-til-ende.sh, én sag pr. proces:

  tillaeg_to_lister.py <præfiks>_<bogstav> <mappe> <sag>      basen <præfiks>_<bogstav>_p er en frisk kopi af <præfiks>_grund

Listerne går gennem de samme programmer og det samme ark, som et menneske bruger: parser, eksport, forslag, personer, dubletsøgning, spørgsmål med svar i en
fil, måling, pakke, prøvekørsel og skrivning. Prøven skriver ingen rækker selv, bortset fra redaktørens egne kald (`red_*`).

  to_lister                    liste 1 opretter en ægtefælle og to børn; liste 2 opdaterer dem og opretter ét til, først efter at fristen for liste 1 er lukket
  liste1_alene                 liste 1 fortrydes, mens fristen er åben, og basen er som før
  liste2_foer_liste1_udgivet   arket til en anden liste er lavet, før liste 1 blev udgivet, og opretter samme person
  redaktoer_foerst             en redaktør har gemt samme barn, efter at arket blev lavet

Målingen af de nye bånds virkning (`--maal-virkning`) kræver en unix-socket. Over TCP (CI) springes den over, og arket får de tal, prøven forventer
(VIRKNING); udgivelsen holder dem stadig op mod basen række for række."""
from __future__ import annotations

import json
import os
import pty
import re
import select
import subprocess
import sys
import time

import tillaeg_ende_til_ende as ee
import tillaeg_program as tp
from tillaeg_ende_til_ende import L, fil, forskel, kraev, laes_alle, nye_raekker, psql, py, spoerg
from tillaeg_program import AKTOER, BASE, E, S, SOCKET, aftryk, json_svar

#: Ord, der aldrig må stå i en udskrift: navnene og stillingerne i de to slægter.
ee.NAVNE = re.compile(ee.NAVNE.pattern + "|fabelsten|mosehøj|sivgren|dagny|ejner|frida|connie|birte|aksel|gorm|tornbak|bogbinder|arkivar|urmager|tegner", re.I)

AKSEL, BIRTE, GORM, F1 = -98401, -98402, -98403, -98411
STAMTAVLE = ee.STAMTAVLE
#: Stamtavlens poster om de kendte (tillaeg-ende-til-ende-opsaet.sql).
STAM = {"Aksel": "daa:2018-20#ACC-98401", "Gorm": "daa:2018-20#ACC-98403"}


def hoved(udgave: str, *linjer: str) -> str:
    return "\n".join(["#pdfside 10", "**FABELSTEN**", "{k:Opdigtet slægt.}", "**I LINJE**", "**1. GREN**", *linjer, "#side 12", ""])


AKSEL_LINJE = ("{sp:Aksel} Fabelsten°, * 2. marts 1948 i Prøveby (Prøve K.), skovfoged, g. 1° 4. maj 1972 i Prøveby K. m. {sp:Birte} Mosehøj, * 6. juli 1950; "
               "2° 9. juni 1990 i Prøveby K. m. {sp:Connie} Sivgren, * 8. aug. 1960, tegner. Børn:")
LISTER = {
    1: {"udgave": "daa:l1", "kilde": 990081, "navn": "l1-liste", "tekst": hoved("daa:l1", AKSEL_LINJE,
        "af 1. ægteskab:", "a. {sp:Dagny} Elm, * 3. marts 1975, bogbinder.", "af 2. ægteskab:", "b. {sp:Ejner} Bøg, * 14. april 1992, tømrer."),
        "personer": {"001": "Aksel", "001/v1": "Birte", "001/v2": "Connie", "002": "Dagny", "003": "Ejner"}},
    2: {"udgave": "daa:l2", "kilde": 990082, "navn": "l2-liste", "tekst": hoved("daa:l2", AKSEL_LINJE,
        "af 1. ægteskab:", "a. {sp:Dagny} Elm, * 3. marts 1975, arkivar.", "af 2. ægteskab:", "b. {sp:Ejner} Bøg, * 14. april 1992, urmager.",
        "c. {sp:Frida} Ask, * 5. jan. 1995."),
        "personer": {"001": "Aksel", "001/v1": "Birte", "001/v2": "Connie", "002": "Dagny", "003": "Ejner", "004": "Frida"}},
    # En anden slægts liste: dens nye hustru er den Dagny, liste 1 opretter.
    3: {"udgave": "daa:l3", "kilde": 990083, "navn": "l3-liste", "tekst": hoved("daa:l3",
        "{sp:Gorm} Tornbak°, * 11. okt. 1971 i Prøveby (Prøve K.), g. 7. sept. 2001 i Prøveby K. m. {sp:Dagny} Elm Fabelsten, * 3. marts 1975."),
        "personer": {"001": "Gorm", "001/v1": "Dagny"}},
}
#: Samme person i to lister (presens_sammenlign.py's `identitet`): nummeret er personen, nøglen listens post.
PERSONNR = {"Aksel": 1, "Birte": 2, "Connie": 3, "Dagny": 4, "Ejner": 5, "Frida": 6, "Gorm": 7}
#: Navnet, som siden gemmer det (listens navnefelt), og forældre og vielser, som de skal stå i basen.
NAVN = {"Dagny": "Dagny Elm", "Ejner": "Ejner Bøg", "Frida": "Frida Ask", "Connie": "Connie Sivgren"}
FORAELDRE = {"Dagny Elm": "Aksel Fabelsten+Birte Mosehøj", "Ejner Bøg": "Aksel Fabelsten+Connie Sivgren", "Frida Ask": "Aksel Fabelsten+Connie Sivgren"}
VIELSER = ["Aksel Fabelsten+Birte Mosehøj|1972-05-04", "Aksel Fabelsten+Connie Sivgren|1990-06-09"]
#: Virkningen af de nye bånd, familie for familie. Over en socket måles den, og målingen skal give netop dette.
VIRKNING: dict = {1: [{"familie": {"persona_key": "l1-liste:daa:l1#001/v2"}, "anon": {"nulevende": {}, "andre": {"familier": 1}},
                  "medlem": {"nulevende": {}, "andre": {"familier": 1}}}], 2: [],
                  3: [{"familie": {"persona_key": "l3-liste:daa:l3#001/v1"}, "anon": {"nulevende": {}, "andre": {"familier": 1}},
                       "medlem": {"nulevende": {}, "andre": {"familier": 1}}}]}
#: De private tabeller, der må være anderledes efter en fortrydelse: sporet af, hvad der blev skrevet og taget tilbage. Alt andet skal være som før.
SPOR = ["private." + t for t in ("creation_import", "creation_import_batch", "creation_import_disposition", "creation_import_fortrydelse",
        "creation_import_fortrydelse_raekke", "creation_import_godkendelse", "creation_import_write", "interpretation", "interpretation_observation",
        "reimport_batch", "reimport_event")]
#: Id'erne på alle, der fandtes, før den første liste.
FOER_LISTERNE: set = set()


def mappe(nr: int) -> None:
    ee.MAPPE = f"l{nr}"


def identitet(nr: int) -> None:
    """sammenligning.json for liste `nr`: hver post i denne og de tidligere lister → personens nummer; de kendte har også stamtavlens post."""
    ud = {STAM["Aksel"]: PERSONNR["Aksel"], STAM["Gorm"]: PERSONNR["Gorm"]}
    for n in ((3,) if nr == 3 else range(1, nr + 1)):
        ud |= {f"{LISTER[n]['udgave']}#{post}": PERSONNR[hvem] for post, hvem in LISTER[n]["personer"].items()}
    fil("sammenligning.json").write_text(json.dumps({"identitet": ud}))


class Liste(ee.Tillaeg):
    """Én liste gennem hele kæden. `ark()` kan køres igen, når basen har ændret sig."""

    def __init__(self, nr: int):
        self.n, self.l = nr, LISTER[nr]
        mappe(nr)
        fil("").mkdir(mode=0o700)
        self.mappe = fil("")
        self.nr = 0
        self.plan()
        self.imp = ee.forbered_liste(self.l["kilde"], self.l["navn"], f"190{nr}")
        (self.mappe / "maal.json").write_text(subprocess.run(["psql", "-X", "-At", "-d", BASE, "-f", str(S / "maal.sql")], env=E, capture_output=True, text=True, check=True).stdout)

    def plan(self) -> None:
        identitet(self.n)
        fil("liste.txt").write_text(self.l["tekst"], encoding="utf-8")
        py("presens_parser.py", fil("liste.txt"), "--udgave", self.l["udgave"], "--slaegtsnavn", "Fabelsten", "--ud", fil("poster.json"))
        py("presens_eksport.py", fil("poster.json"), "--sammenligning", fil("sammenligning.json"), "--pdf-sha256", "0" * 64, "--ud", fil("importklar.json"))
        py("presens_forslag.py", "bopael", fil("importklar.json"), "--poster", fil("poster.json"), "--ud", fil("bopael.json"))
        syn = json.loads(fil("bopael.json").read_text())
        syn |= {"svar": ee.pf.LAEST, "hvem": "CL"}
        for p in syn["poster"]:
            p["traef"] = [t | {"svar": ee.pf.IKKE_BOPAEL, "hvem": "CL"} for t in p["traef"]]
        fil("bopael.json").write_text(json.dumps(syn))
        py("presens_forslag.py", "plan", fil("importklar.json"), "--poster", fil("poster.json"), "--bopael", fil("bopael.json"), "--ud", fil("plan.json"))
        py("presens_forslag.py", "profiler", fil("plan.json"), "--navn", self.l["navn"], "--citat", "DAA prøve, s. {page_from}", "--praedikater", ee.PRAEDIKATER, "--ud", fil("profiler.json"))

    # ---- personerne og arket

    def kernark(self, hvad: str, *ekstra, **valg) -> str:
        mappe(self.n)
        return py("presens_kernark.py", hvad, *([fil("plan.json"), "--profiler", fil("profiler.json"), "--forslag", fil("forslag-ark.json"), "--visning", fil("visning.json"),
                  "--personer", fil("personer.json")]), *ekstra, **valg)

    def opslag(self, ud: str, nye) -> None:
        mappe(self.n)
        visning = json.loads(fil("visning.json").read_text())
        spoerg(L / "presens_nye.sql", ud, import_id=self.imp, maal=json.dumps(visning["maal"]), nye=json.dumps(nye))

    def personer(self) -> None:
        mappe(self.n)
        identitet(self.n)
        tidligere = ["--tidligere", "--sammenligning", fil("sammenligning.json")] if self.n == 2 else []
        py("presens_kernark.py", "noder", fil("plan.json"), "--eksport", fil("importklar.json"), *tidligere, "--ud", fil("noder.json"))
        kilder = {"daa:2018-20": STAMTAVLE} | {LISTER[n]["udgave"]: LISTER[n]["kilde"] for n in (1, 2, 3)}
        spoerg(L / "presens_kendte.sql", "kendte.json", stamtavle=STAMTAVLE, kilder=json.dumps(kilder), noder=fil("noder.json").read_text())
        py("presens_kernark.py", "personer", fil("plan.json"), "--eksport", fil("importklar.json"), "--kendte", fil("kendte.json"), "--ud", fil("personer.json"))
        p = json.loads(fil("personer.json").read_text())
        steder = sorted({v["sted"] for v in json.loads(fil("plan.json").read_text())["vielser"] if v["sted"]})
        visning = spoerg(L / "presens_visning.sql", "visning.json", import_id=self.imp, personer=json.dumps(sorted({x["person_id"] for x in p["personer"].values()})),
                         steder=json.dumps(steder))
        spoerg(S / "tillaeg_forslag.sql", "forslag-ark.json", import_id=self.imp, maal=json.dumps(visning["maal"]))
        self.koblet = {self.l["personer"][n.split("#")[1]]: x["person_id"] for n, x in p["personer"].items()}

    def nyt_opslag(self) -> None:
        """Dubletsøgningen: først uden nye, så med arkets liste."""
        self.opslag("opslag0.json", [])
        self.nye_args = ["--nye", fil("importklar.json"), "--opslag", fil("opslag0.json")]
        self.kernark("ark", *self.nye_args, "--soeg", "--ud", fil("soeg.json"))
        self.opslag("opslag.json", json.loads(fil("soeg.json").read_text()))
        self.nye_args = ["--nye", fil("importklar.json"), "--opslag", fil("opslag.json")]

    def besvar(self, virkning=None) -> dict:
        """Spørgsmålene i arkets fil: ja til alt, der er rigtigt, »opret« til hver ny. Svarfilen er det eneste, mennesket skriver."""
        v = ["--virkning", virkning] if virkning else []
        self.kernark("spoergsmaal", *self.nye_args, *v, "--ud", fil("spoergsmaal.txt"), "--skabelon", fil("skabelon.json"))
        skabelon = json.loads(fil("skabelon.json").read_text())
        self.spurgt = sorted(skabelon["svar"])
        svar = {k: "opret" if k.startswith(("ny:", "traef:")) else "ja" for k in skabelon["svar"]}
        fil("kernesvar.json").write_text(json.dumps(skabelon | {"svar": svar, "hvem": "CL"}))
        return skabelon

    def ark_uden_virkning(self) -> None:
        self.personer()
        self.nyt_opslag()
        self.besvar()
        self.kernark("ark", *self.nye_args, "--svar", fil("kernesvar.json"), "--soeg", "--ud", fil("endelige.json"))
        self.opslag("kontrol.json", json.loads(fil("endelige.json").read_text()))
        self.kernark("ark", *self.nye_args, "--svar", fil("kernesvar.json"), "--kontrol", fil("kontrol.json"), "--til-maaling", "--ud", fil("ark.json"))
        self.ark = json.loads(fil("ark.json").read_text())

    def maal(self) -> None:
        """Virkningen af de nye bånd: målt over en socket (og holdt op mod den ventede), ellers den ventede. Så arket igen, med nye svar."""
        mappe(self.n)
        ventet = VIRKNING[self.n]
        if SOCKET:
            foer = aftryk()
            kode, ud = self.koer(self.pakke(), "--maal-virkning")
            svar = json_svar(ud)
            kraev(kode == 0 and svar["status"] == "målt", ud)
            kraev(forskel(foer, aftryk()) == [], f"målingen har skrevet: {forskel(foer, aftryk())}")
            kraev(svar["virkning"] == ventet, f"liste {self.n}: målt virkning {json.dumps(svar['virkning'])}, ventet {json.dumps(ventet)}")
        else:
            print(f"  SPRUNGET måling af liste {self.n}: --maal-virkning kræver en socket; arket får de ventede tal")
        fil("virkning.json").write_text(json.dumps(ventet))
        self.besvar(fil("virkning.json"))
        self.kernark("ark", *self.nye_args, "--virkning", fil("virkning.json"), "--svar", fil("kernesvar.json"), "--kontrol", fil("kontrol.json"), "--ud", fil("ark.json"))
        self.ark = json.loads(fil("ark.json").read_text())

    # ---- udgivelsen

    def stop(self, sti, *flag, kode: str) -> None:
        """Programmet skal stoppe med netop den kode, og intet må være skrevet."""
        foer = aftryk()
        udgang, ud = self.koer(sti, *flag)
        kraev(udgang == 1 and f"STOP {kode}" in ud, f"ventede {kode}: {udgang} {ud[-600:]}")
        kraev(forskel(foer, aftryk()) == [], f"{kode}: noget er skrevet: {forskel(foer, aftryk())}")

    def udgiv(self, hvad: str, nye: "list[str]") -> None:
        """Prøvekørsel, skrivning og de tjek, der gælder efter enhver udgivelse. `nye`: de personer, listen skal oprette."""
        mappe(self.n)
        foer, fandtes, foer_laest = aftryk(), ids(), laes_alle()
        kode, ud = self.koer(self.pakke(), "--dry-run")
        kraev(kode == 0 and forskel(foer, aftryk()) == [], f"{hvad}, prøvekørsel: {ud}")
        kode, ud = self.koer(self.autoriser(self.pakke()), "--apply")
        kraev(kode == 0 and self.status()["status"] == "publiceret", f"{hvad}: {ud}")
        efter_udgivelse(hvad, fandtes, foer_laest, nye)


def ids() -> set:
    return set(json.loads(psql("SELECT jsonb_agg(id) FROM public.person")))


#: Navnefaktummet for hver person, også de skjulte.
NAVNE_SQL = """WITH navn AS (SELECT f.subjekt_id AS id,a.vaerdi_tekst AS navn FROM public.fact f JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id
  JOIN public.assertion a ON a.id=c.valgt_assertion_id WHERE f.subjekt_type='person' AND f.faktatype='navn') """


def nye_navne(fandtes: set) -> dict:
    """{navn: (id, levende, privat)} for dem, der er kommet til."""
    raa = psql(NAVNE_SQL + f"SELECT coalesce(json_agg(json_build_array(n.navn,p.id,p.levende,p.privat)),'[]') FROM public.person p JOIN navn n ON n.id=p.id "
               f"WHERE p.id <> ALL (ARRAY{sorted(fandtes)}::bigint[])")
    raekker = json.loads(raa)
    kraev(len({r[0] for r in raekker}) == len(raekker), f"to nye med samme navn: {len(raekker)}")
    return {r[0]: tuple(r[1:]) for r in raekker}


def foraeldre() -> dict:
    """{barnets navn: »far+mor«} for hver familie, barnet står i som barn; flere familier giver flere linjer og dermed en fejl."""
    raa = psql(NAVNE_SQL + """SELECT coalesce(json_agg(json_build_array(b.navn,(SELECT string_agg(n.navn,'+' ORDER BY n.navn) FROM public.family_member x JOIN navn n ON n.id=x.person_id
        WHERE x.family_id=m.family_id AND x.rolle='partner'))),'[]') FROM public.family_member m JOIN navn b ON b.id=m.person_id
      WHERE m.rolle='barn' AND b.navn IN ('Dagny Elm','Ejner Bøg','Frida Ask')""")
    raekker = json.loads(raa)
    kraev(len({r[0] for r in raekker}) == len(raekker), f"et barn står i to familier: {len(raekker)} rækker")
    return dict(raekker)


def vielser() -> list:
    """»par|dato« for hver vielse mellem Aksel og hans hustruer; en familie uden dato står uden."""
    return psql(NAVNE_SQL + """SELECT par||'|'||coalesce(dato,'') FROM (SELECT f.id,(SELECT string_agg(n.navn,'+' ORDER BY n.navn) FROM public.family_member x JOIN navn n ON n.id=x.person_id
          WHERE x.family_id=f.id AND x.rolle='partner') AS par,
        (SELECT string_agg(DISTINCT a.date_min::text,',') FROM public.fact v JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=v.id JOIN public.assertion a ON a.id=c.valgt_assertion_id
          WHERE v.subjekt_type='family' AND v.subjekt_id=f.id AND v.faktatype='vielse') AS dato FROM public.family f) t WHERE par LIKE '%Aksel Fabelsten%' ORDER BY 1""").splitlines()


def antal_navne(navn: str) -> int:
    return int(psql(NAVNE_SQL + f"SELECT count(*) FROM navn WHERE navn='{navn}'"))


def stilling(navn: str) -> list:
    return json.loads(psql(NAVNE_SQL + f"""SELECT coalesce(json_agg(a.vaerdi_tekst ORDER BY a.vaerdi_tekst),'[]') FROM navn n JOIN public.fact f ON f.subjekt_type='person' AND f.subjekt_id=n.id
      AND f.faktatype='erhverv' JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id WHERE n.navn='{navn}'"""))


def efter_udgivelse(hvad: str, fandtes: set, foer_laest: dict, nye: "list[str]") -> None:
    skabt = nye_navne(fandtes)
    kraev(sorted(skabt) == sorted(NAVN[n] for n in nye), f"{hvad}: {len(skabt)} nye, ventede {len(nye)}")
    kraev(all(levende is True and privat is True for _, levende, privat in skabt.values()), f"{hvad}: en ny er ikke levende og privat")
    nye_ider = {i for i, _, _ in skabt.values()}
    # Programmets egen tælling ad alle læseveje, om alle, der er kommet til siden den første liste. Redaktøren skal finde noget, ellers beskytter nullet ikke.
    nye_foer = ",".join(map(str, sorted(FOER_LISTERNE)))
    kendte = {"maalpersoner": [AKSEL, BIRTE], "maalfamilier": [F1]}
    set_ = tp.nye_taelling(nye_foer, "authenticated", AKTOER, **kendte)
    kraev(all(set_[v] > 0 for v in ("person", "medlemsraekker", "fakta", "paastande", "konklusioner", "citationer", "person_fakta")), f"{hvad}: redaktøren finder ikke de nye: {set_}")
    for rolle in ("anon", "authenticated"):
        uden = tp.nye_taelling(nye_foer, rolle, "", **kendte)
        kraev(sum(uden.values()) == 0, f"{hvad}: {rolle} ser noget om de nye: {uden}")
    # Gæst og medlem: ingen af de nye, hverken som person eller som faktum om dem. Og redaktøren ser dem, så nullet siger noget.
    for kalder, tabeller in nye_raekker(foer_laest, laes_alle()).items():
        kraev(tabeller["person"] == [] and not [f for f in tabeller["fact"] if f["subjekt_type"] == "person" and f["subjekt_id"] in nye_ider], f"{hvad}: {kalder} ser en ny")
        kraev(not ee.NAVNE.search(json.dumps([r for t in tabeller.values() for r in t], ensure_ascii=False)), f"{hvad}: {kalder} ser en nulevendes ord")
    liste = ",".join(map(str, sorted(nye_ider)))
    for rolle in ("anon", "authenticated"):
        kraev(psql(f"SET ROLE {rolle};SELECT count(*) FROM public.person WHERE id IN ({liste or 'NULL'})") == "0", f"{hvad}: {rolle} ser de nye")
    kraev(not liste or psql(f"SELECT set_config('request.jwt.claim.sub','{AKTOER}',false);SET ROLE authenticated;SELECT count(*) FROM public.person WHERE id IN ({liste})").splitlines()[-1]
          == str(len(nye_ider)), f"{hvad}: redaktøren ser ikke de nye")
    # Hvert barn hos de rigtige forældre og i det rigtige ægteskab, og vielsesdatoen på det rigtige par: alt slået op ved navn.
    faktiske = foraeldre()
    kraev(faktiske == {b: f for b, f in FORAELDRE.items() if antal_navne(b)}, f"{hvad}: forældre {faktiske}")
    kraev(vielser() == VIELSER, f"{hvad}: vielserne {vielser()}")
    kraev(all(antal_navne(n) <= 1 for n in [*NAVN.values(), "Aksel Fabelsten", "Birte Mosehøj"]), f"{hvad}: en person findes to gange")
    for barn in (i for n, (i, _, _) in skabt.items() if n != "Connie Sivgren"):
        kraev(psql(f"SELECT slaegt_id FROM public.person_slaegt_membership WHERE person_id={barn}") == "-98421", f"{hvad}: et barn har ikke slægten")


def offentligt_uaendret(foer: dict, hvad: str) -> None:
    """Prøvens sammenligning efter en fortrydelse (test-tillaeg-program.sh): alle rækker i public er som før, bortset fra ændringsloggen."""
    rest = [t for t in forskel(foer, aftryk()) if t.startswith("public.") and t not in ("public.change_set", "public.change_event")]
    kraev(rest == [], f"{hvad}: fortrydelsen efterlader ændringer i {rest}")


def luk_frist(noegle: str) -> None:
    """Redaktøren lukker fristen i en terminal, som projektejeren gør det (luk_frist.R)."""
    maal = subprocess.run(["psql", "-X", "-At", "-d", BASE, "-f", str(S / "maal.sql")], env=E, capture_output=True, text=True, check=True).stdout.strip()
    pid, fd = pty.fork()
    if pid == 0:
        os.execvpe("Rscript", ["Rscript", "--no-environ", str(S / "apply_reimport.R"), "--luk-frist", noegle, "--forventet-maal", maal],
                   E | {"PGDATABASE": BASE, "DAA_REIMPORT_ACTOR_ID": AKTOER})
    ud, svaret, slut = b"", False, time.time() + 90
    while time.time() < slut:
        if not select.select([fd], [], [], 0.2)[0]:
            continue
        try:
            stykke = os.read(fd, 4096)
        except OSError:
            break
        if not stykke:
            break
        ud += stykke
        spm = re.search(r'Skriv "(\S+ \d{4})" for at lukke fristen: ', ud.decode(errors="replace"))
        if spm and not svaret:
            os.write(fd, (spm[1] + "\n").encode())
            svaret = True
    else:
        os.kill(pid, 9)
    status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
    tekst = ud.decode(errors="replace")
    kraev(status == 0 and "Fristen er lukket (redaktoer_valg)." in tekst, f"fristen: {status} {tekst[-500:]}")
    kraev(not ee.NAVNE.search(tp.uden_id(tekst)), "fristens udskrift rummer navne")


def liste1() -> Liste:
    l1 = Liste(1)
    l1.ark_uden_virkning()
    kraev([k for k in l1.spurgt if k.startswith("ny:")] == ["ny:daa:l1#001/v2", "ny:daa:l1#002", "ny:daa:l1#003"] and not [k for k in l1.spurgt if k.startswith("traef:")],
          f"spørgsmålene om nye: {l1.spurgt}")
    kraev(sorted(l1.koblet) == ["Aksel", "Birte"], f"kendte: {sorted(l1.koblet)}")
    l1.maal()
    return l1


def to_lister() -> None:
    l1 = liste1()
    l1.udgiv("liste 1", ["Connie", "Dagny", "Ejner"])
    l1_ids = ids()
    l2 = Liste(2)
    l2.ark_uden_virkning()
    kraev(sorted(l2.koblet) == ["Aksel", "Birte", "Connie", "Dagny", "Ejner"], f"liste 2 kender ikke liste 1's personer: {sorted(l2.koblet)}")
    kraev([k for k in l2.spurgt if k.startswith("ny:")] == ["ny:daa:l2#004"], f"liste 2's nye: {l2.spurgt}")
    l2.stop(l2.pakke(), "--dry-run", kode="TILLAEG_PERSON_I_ANDEN_IMPORT")
    print("  liste 2 afvist, mens fristen for liste 1 er åben")
    luk_frist(l1.l["navn"])
    l2.maal()
    foer = aftryk()
    l2.udgiv("liste 2", ["Frida"])
    kraev(stilling("Dagny Elm") == ["arkivar", "bogbinder"] and stilling("Ejner Bøg") == ["tømrer", "urmager"], f"liste 2's stillinger: {stilling('Dagny Elm')} {stilling('Ejner Bøg')}")
    kraev(l1_ids < ids() and len(ids() - l1_ids) == 1, "liste 2 har ikke oprettet netop én")
    tp.fortryd(l2)
    offentligt_uaendret(foer, "liste 2")
    kraev(ids() == l1_ids and l1.status()["status"] == "publiceret", "liste 1 er ikke, som den var")
    mappe(1)
    l1.stop(l1.pakke("fortryd"), "--dry-run", "--fortryd", kode="IMPORT_FORTRYD_AFVIGELSE: VINDUE_LUKKET")
    print("  liste 2 fortrudt; liste 1 kan ikke fortrydes")


def liste1_alene() -> None:
    l1 = liste1()
    foer, foer_ids, foer_laest = aftryk(), ids(), laes_alle()
    l1.udgiv("liste 1", ["Connie", "Dagny", "Ejner"])
    tp.fortryd(l1)
    offentligt_uaendret(foer, "liste 1")
    privat = [t for t in forskel(foer, aftryk()) if t.startswith("private.")]
    kraev(privat == SPOR, f"liste 1: andet end sporet er ændret i private: {sorted(set(privat) ^ set(SPOR))}")
    kraev(ids() == foer_ids and laes_alle() == foer_laest and not any(antal_navne(n) for n in NAVN.values()), "noget fra liste 1 er tilbage")


def liste2_foer_liste1_udgivet() -> None:
    """Arket til den anden liste er lavet, mens ingen af liste 1's personer fandtes. Begge veje, listen kan ramme de samme, stopper."""
    l1 = liste1()
    anden, samme = Liste(3), Liste(2)
    for l in (anden, samme):
        l.ark_uden_virkning()
    kraev([k for k in anden.spurgt if k.startswith("ny:")] == ["ny:daa:l3#001/v1"] and not [k for k in anden.spurgt if k.startswith("traef:")], f"liste 3: {anden.spurgt}")
    kraev([k for k in samme.spurgt if k.startswith("ny:")] == ["ny:daa:l2#001/v2", "ny:daa:l2#002", "ny:daa:l2#003", "ny:daa:l2#004"], f"liste 2: {samme.spurgt}")
    # Det andet ark er helt færdigt, med målte tal, så kun søgningen efter dubletter kan stoppe det.
    anden.maal()
    l1.udgiv("liste 1", ["Connie", "Dagny", "Ejner"])
    # En anden slægts liste, der gifter sig ind i samme person: dens kendte er uændrede, så det er søgningen efter dubletter, der stopper.
    mappe(3)
    anden.stop(anden.pakke(), "--dry-run", kode="TILLAEG_NY_DUBLET")
    # Samme slægts liste: liste 1 har ændret dens kendte, så den stopper allerede på grundlaget. Laves arket igen, viser søgningen de tre som kandidater.
    mappe(2)
    samme.stop(samme.pakke(), "--dry-run", kode="TILLAEG_GRUNDLAG_AENDRET")
    samme.personer()
    samme.nyt_opslag()
    samme.besvar()
    kraev(sorted(samme.koblet) == ["Aksel", "Birte", "Connie", "Dagny", "Ejner"] and [k for k in samme.spurgt if k.startswith("ny:")] == ["ny:daa:l2#004"],
          f"et nyt ark opretter stadig de samme: {sorted(samme.koblet)} {samme.spurgt}")


def redaktoer_foerst() -> None:
    l1 = liste1()
    mappe(1)
    opret = "public.red_opret_person('Dagny Elm','kvinde',true,'3. marts 1975',NULL,NULL,'1975-03-03','1975-03-03')"
    # 1: redaktøren har oprettet barnet, men ikke sat det i en familie. Listens kendte er uændrede, og dubletsøgningen stopper.
    barn = tp.redaktoer(opret)
    l1.stop(l1.pakke(), "--dry-run", kode="TILLAEG_NY_DUBLET")
    l1.stop(l1.autoriser(l1.pakke()), "--apply", kode="TILLAEG_NY_DUBLET")
    # 2: sat ind som barn af parret. Nu er familien en anden end den, arket blev lavet på.
    tp.redaktoer(f"public.red_tilfoej_barn({F1},{barn})::text")
    l1.stop(l1.autoriser(l1.pakke()), "--apply", kode="TILLAEG_GRUNDLAG_AENDRET")
    kraev(antal_navne("Dagny Elm") == 1 and not antal_navne("Ejner Bøg") and l1.status()["status"] != "publiceret", "importen har skrevet noget")


SAGER = {f.__name__: f for f in (to_lister, liste1_alene, liste2_foer_liste1_udgivet, redaktoer_foerst)}


def main() -> int:
    FOER_LISTERNE.update(ids())
    SAGER[sys.argv[3]]()
    print(f"OK {sys.argv[3]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
