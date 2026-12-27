"""7b L2/L3: kører det læsende udtræk (faktatillaeg_udtraek.sql) mod den committede fixture (import-kontrol/faktatillaeg-opsaet.sql).
Brug: PG*-miljø peger på databasen med fixturen; python3 tests/sql/test-faktatillaeg-udtraek.py. Fejl giver exit 1."""
import json
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
SQL = ROD / ".claude" / "skills" / "daa-extract" / "scripts" / "faktatillaeg_udtraek.sql"

sys.path.insert(0, str(SQL.parent))

from faktatillaeg_binding import ARTER, SQL as TILSTAND_SQL, laes_tilstand  # noqa: E402
from faktatillaeg_sorter import PRAEDIKATER, UDEN_FOR_PLANEN  # noqa: E402

#: »I planen«: prædikaterne fra sorteringens tabel, som ikke er uden for planen (fødsel og død er med).
I_PLANEN = [p for p, v in PRAEDIKATER.items() if v["behandling"] != UDEN_FOR_PLANEN]
NOEGLER = {
    "": {"format", "import_key", "source_id", "udeladt_ikke_doed", "forslag", "personer", "fakta", "familier", "forhold",
         "godser", "organisationer", "steder"},
    "forslag": {"noegle", "version", "praedikat", "tekst", "status", "person_id", "fra_importen", "post", "observationer",
                "har_binding"},
    "personer": {"id", "gruppe", "gruppe_doed", "kanonisk", "staged"},
    "fakta": {"id", "subjekt", "type", "konklusion", "sted_id", "paastande"},
    "familier": {"id", "partnere"},
    "forhold": {"id", "person_id", "maal", "rolle", "periode", "konklusion", "kilder"},
    "godser": {"id", "navn", "slags", "sted", "sammenlagt_i"},
    "organisationer": {"id", "navn", "slags"},
    "steder": {"id", "former"},
}
#: Ord fra fixturen, som ikke må findes nogen steder i svaret.
FORBUDT = [
    "Omtaleord", "Navneforslagsord", "Andenimportord", "Udenforord", "Fremmedforholdord", "Fremmedfaktaord",
    "Fremmedtitelord", "Gammel Opdigtsen", "Løsgreveord", "Prøveorden",
    "Levendetitelord", "Levendenavneord", "Levendefaktaord", "Levendeforholdord", "Levendepartnerord",
    "Levendevielsesord", "Gruppeord", "Gruppetitelord", "Gruppefaktaord", "Gruppeforholdord", "Tvillingeord",
    "Tvillingevielsesord", "Skjultformord", "Relativord",
    "Ukendtpartsord", "Enpartsmageord", "Enpartsord", "Tomageord", "Andetmageord", "Dobbeltmageord",
    "Erstattetmageord", "Privattitelord", "Privatnavneord", "Privatfaktaord", "Privatforholdord", "Privatmageord",
    "Privatpartnerord", "Privatvielsesord",
]

fejl: list[str] = []


def tjek(navn: str, ok: bool, detalje: object = "") -> None:
    if not ok:
        fejl.append(f"{navn} {detalje}".rstrip())


def psql(*args: str, fil: Path | None = None, sql: str | None = None, stop: bool = True) -> subprocess.CompletedProcess:
    kald = ["psql", "-q", "-X", "-A", "-t", *(["-v", "ON_ERROR_STOP=1"] if stop else []), *args]
    kald += ["-f", str(fil)] if fil else ["-c", sql]
    return subprocess.run(kald, capture_output=True)


def udtraek(import_key: str, i_planen: str = ",".join(I_PLANEN), stop: bool = True) -> subprocess.CompletedProcess:
    return psql("-v", f"import_key={import_key}", "-v", f"i_planen={i_planen}", fil=SQL, stop=stop)


def main() -> int:
    r = psql(sql="SELECT jsonb_object_agg(navn, import_key) FROM public.faktatillaeg_test")
    if r.returncode != 0:
        print(r.stderr.decode(), file=sys.stderr)
        return 1
    noegler = json.loads(r.stdout)
    foerste, anden = udtraek(noegler["hoved"]), udtraek(noegler["hoved"])
    if foerste.returncode != 0:
        print("FEJL udtræk:", foerste.stderr.decode()[-2000:], file=sys.stderr)
        return 1
    tjek("to kørsler giver samme bytes", foerste.stdout == anden.stdout)
    tekst = foerste.stdout.decode()
    tjek("ét JSON-dokument på én linje", tekst.count("\n") == 1)
    u = json.loads(tekst)

    # Fejl stopper filen selv, også når kalderen glemmer ON_ERROR_STOP.
    for stop in (True, False):
        ukendt = udtraek(noegler["ukendt"], stop=stop)
        tjek("ukendt importnøgle afvises", ukendt.returncode != 0 and b"FAKTATILLAEG_IMPORT_UKENDT" in ukendt.stderr
             and ukendt.stdout.strip() == b"", f"stop={stop} rc={ukendt.returncode}")
        for liste in ("", "person.title,,person.birth", "person.title,", "person.title, person.birth",
                      "person.title,person.hemmeligtord"):
            r = udtraek(noegler["hoved"], i_planen=liste, stop=stop)
            tjek("forkert prædikatliste afvises", r.returncode != 0 and b"FAKTATILLAEG_PRAEDIKAT_UKENDT" in r.stderr
                 and r.stdout.strip() == b"" and b"hemmeligtord" not in r.stderr and b"person." not in r.stderr,
                 f"stop={stop} liste={liste!r} rc={r.returncode}")

    # Formatet.
    tjek("topnøgler", set(u) == NOEGLER[""], sorted(set(u) ^ NOEGLER[""]))
    for felt, forventet in NOEGLER.items():
        for x in u.get(felt, []) if felt else []:
            tjek(f"nøgler i {felt}", set(x) == forventet, sorted(set(x) ^ forventet))
        if felt:
            tjek(f"{felt} har rækker", bool(u.get(felt)))
    tjek("format", u["format"] == "daa-faktatillaeg-udtraek/1")
    tjek("import og kilde", u["import_key"] == noegler["hoved"] and u["source_id"] == -990061)
    for ord_ in FORBUDT:
        tjek("mindst muligt", ord_ not in tekst, ord_)

    forslag: dict[tuple[str, str], list] = {}
    for f in u["forslag"]:
        if f["person_id"] is not None:   # forslag uden persona tjekkes for sig
            forslag.setdefault((str(f["post"]).split("/")[0], f["praedikat"]), []).append(f)

    def et(post: str, praedikat: str) -> dict:
        fundet = forslag.get((post, praedikat), [])
        tjek("præcis ét forslag", len(fundet) == 1, f"{post} {praedikat}: {len(fundet)}")
        return fundet[0] if fundet else dict.fromkeys(NOEGLER["forslag"])

    tjek("hver nøgle én gang", len({f["noegle"] for f in u["forslag"]}) == len(u["forslag"]))
    tjek("den anden import er ikke med", not [f for f in u["forslag"] if str(f["post"]).endswith("/702")])
    tjek("observationer", all(f["observationer"] for f in u["forslag"]))

    kn = et("ft-kn", "person.title")
    tjek("accepteret uden for importen: ny version tæller", (kn["tekst"], kn["version"], kn["status"]) ==
         ("Redaktørgreve", 2, "accepted"), kn)
    afvist = et("ft-a", "person.office")
    tjek("rejected", (afvist["status"], afvist["version"], afvist["tekst"]) == ("rejected", 2, "amtmand i Prøveamt 1720-30"), afvist)
    uafklaret = et("ft-a", "person.rank")
    tjek("unresolved", (uafklaret["status"], uafklaret["tekst"]) == ("unresolved", "kaptajn 1720"), uafklaret)
    erstattet = et("ft-a", "person.decoration")
    tjek("superseded tælles kun", (erstattet["status"], erstattet["tekst"]) == ("superseded", None), erstattet)

    # Samme tekst, hvad enten værdien er en streng eller et objekt med raw.
    tjek("streng", et("ft-a", "person.title")["tekst"] == "Opdigtridder")
    tjek("objekt med raw", et("ft-obj", "person.title")["tekst"] == "Objektgreve")
    tjek("vielse", et("ft-kn", "event.marriage")["tekst"] == "g. 1720 i Prøvekirke m. Else Prøvedatter")
    tjek("hændelse", et("ft-a", "event.acquisition")["tekst"] == "købte 1705 Prøvegaard")

    # Uden for planen og uden persona.
    for praedikat in ("person.name", "mention.person"):
        x = et("ft-a", praedikat)
        tjek("uden for planen har ingen tekst", x["tekst"] is None and x["person_id"] is not None, x)
    uden = [f for f in u["forslag"] if f["person_id"] is None]
    tjek("uden persona", sorted((f["praedikat"], f["tekst"], f["fra_importen"]) for f in uden if str(f["post"]).startswith("ft-a/")) ==
         [("lineage.adelsnavn", "af Prøve", False), ("person.title", None, False)], uden)

    # Bindinger: et skrevet navn og en skrevet fødsel er bundet, dødsfaldet er ikke.
    fo, doed, navn = et("ft-bind", "person.birth"), et("ft-bind", "person.death"), et("ft-bind", "person.name")
    tjek("bundet fødsel er uden for planen", (fo["har_binding"], fo["tekst"]) == (True, None), fo)
    tjek("ubundet død er med", (doed["har_binding"], doed["tekst"]) == (False, "† 1765"), doed)
    tjek("bundet navn", navn["har_binding"] is True and navn["tekst"] is None, navn)
    tjek("ubundet titel", kn["har_binding"] is False)

    fremmed = et("ft-fm", "person.title")
    tjek("fandtes i forvejen", (fremmed["person_id"], fremmed["fra_importen"], fremmed["tekst"]) == (-990061, False, None), fremmed)

    personer = {p["id"]: p for p in u["personer"]}
    pid = {post: et(post, "person.birth")["person_id"] for post in
           ("ft-a", "ft-obj", "ft-kn", "ft-lev", "ft-grp", "ft-al", "ft-par", "ft-bind",
            "ft-v0", "ft-v1", "ft-v2", "ft-vs", "ft-v3", "ft-priv", "ft-pp")}
    tjek("kun importens personer", set(personer) == set(pid.values()), sorted(set(personer) ^ set(pid.values())))
    tjek("fra_importen", et("ft-a", "person.title")["fra_importen"] is True)
    a, al, lev, grp = (personer.get(pid[k], {}) for k in ("ft-a", "ft-al", "ft-lev", "ft-grp"))
    tjek("død gruppe", (a.get("gruppe"), a.get("gruppe_doed"), a.get("kanonisk"), a.get("staged")) ==
         (sorted([-990201, pid["ft-a"]]), True, True, False), a)
    tjek("kladde", personer.get(pid["ft-obj"], {}).get("staged") is True)
    tjek("alias er ikke kanonisk", (al.get("gruppe"), al.get("kanonisk"), al.get("gruppe_doed")) ==
         (sorted([-990207, pid["ft-al"]]), False, True), al)
    tjek("levende", lev.get("gruppe_doed") is False, lev)
    tjek("levende i gruppen", (grp.get("gruppe_doed"), grp.get("gruppe")) == (False, sorted([-990202, pid["ft-grp"]])), grp)
    tjek("privat er som ikke død", personer.get(pid["ft-priv"], {}).get("gruppe_doed") is False)
    tjek("udeladt_ikke_doed", u["udeladt_ikke_doed"] == 3, u["udeladt_ikke_doed"])
    for post in ("ft-lev", "ft-grp", "ft-priv"):
        x = et(post, "person.title")
        tjek("ikke død: ingen tekst", x["tekst"] is None and x["fra_importen"] is True, x)
    tjek("adelsnavn på levende", et("ft-lev", "lineage.adelsnavn")["tekst"] is None)

    # Vielser: tekst kun, når alle partnere i alle familier er døde.
    tjek("vielse via aliassets familie med levende partner", et("ft-a", "event.marriage")["tekst"] is None)
    tjek("vielse med levende partner", et("ft-par", "event.marriage")["tekst"] is None)
    tjek("andre oplysninger på samme person", et("ft-par", "person.title")["tekst"] == "Pargreve")

    def vielser(post: str) -> list:
        return sorted((f["status"], f["tekst"] or "") for f in forslag.get((post, "event.marriage"), []))

    ingen = ("proposed", "")
    for navn, post, forventet in (
            ("vielse uden familie", "ft-v0", [ingen]),
            ("familie med kun én partner", "ft-v1", [ingen]),
            ("to vielser, ét registreret ægteskab", "ft-v2", [ingen, ingen]),
            ("samme ægtefælle på to rækker", "ft-vs", [ingen, ingen]),
            ("privat partner", "ft-pp", [ingen]),
            ("to vielser og to døde ægtefæller; erstattet forslag tæller ikke", "ft-v3",
             [("proposed", "g. 1736 m. Første Prøve"), ("proposed", "g. 1737 m. Anden Prøve"), ("superseded", "")])):
        tjek(navn, vielser(post) == forventet, vielser(post))

    # Fakta og forhold.
    ude = {pid["ft-lev"], pid["ft-grp"], pid["ft-priv"], -990202, -990061, -990208}
    tjek("ingen fakta fra ikke-døde eller fremmede", not [f for f in u["fakta"] if f["subjekt"][0] == "person" and f["subjekt"][1] in ude])
    tjek("ingen forhold fra ikke-døde eller fremmede", not [r for r in u["forhold"] if r["person_id"] in ude])
    egne = [f for f in u["fakta"] if f["subjekt"] == ["person", pid["ft-a"]]]
    titler = {f["paastande"][0]["tekst"]: f["konklusion"] for f in egne if f["type"] == "titel"}
    tjek("trukket og uden konklusion", titler == {"Trukketgreve": "tilbagetrukket", "Uafgjortgreve": None}, titler)
    begr = next((f for f in egne if f["type"] == "begravelse"), {})
    tjek("sted og to påstande", begr.get("sted_id") == -990302 and
         [(p["dato"], p["tekst"], p["valgt"], p["kilder"]) for p in begr.get("paastande", [])] ==
         [("1760", None, True, [-990061]), ("1761", None, False, [])], begr)
    tjek("gruppemedlemmets fakta er med", [f["paastande"][0]["tekst"] for f in u["fakta"] if f["subjekt"] == ["person", -990201]
                                            and f["type"] == "titel"] == ["Aliasgreve"])
    forhold = sorted((r["maal"], r["rolle"], r["periode"], r["konklusion"] or "", r["kilder"]) for r in u["forhold"]
                     if r["person_id"] == pid["ft-a"])
    tjek("forhold", forhold == [(["estate", -990401], "ejer", "1700-10", "afklaret", [-990061]),
                                (["estate", -990401], "medejer", "1705", "tilbagetrukket", [-990061]),
                                (["organisation", -990502], "oberst", "1725", "", [-990061]),
                                (["organisation", -990501], "amtmand", "1720-30", "afklaret", [-990061])], forhold)
    tjek("samme_som er ikke et forhold", all(r["maal"][0] in ("estate", "organisation") for r in u["forhold"]))

    # Familier: kun dem, en person i en død gruppe er partner i; familiens fakta kun, når alle partnere er døde.
    fam = {f["id"]: {p["id"]: (p["doed"], p["navn"]) for p in f["partnere"]} for f in u["familier"]}
    tjek("familierne", set(fam) == {-n for n in range(990601, 990614) if n != 990607}, sorted(fam))
    tjek("privat partner uden navn", fam.get(-990613, {}).get(-990213) == (False, None), fam.get(-990613))
    tjek("kladde spærrer ikke", fam.get(-990609, {}).get(-990211) == (True, "Dobbelt Prøve"), fam.get(-990609))
    tjek("død partner har navn", fam.get(-990601, {}).get(-990203) == (True, "Else Prøvedatter"), fam.get(-990601))
    tjek("levende partner", fam.get(-990602, {}).get(-990204) == (False, None), fam.get(-990602))
    tjek("død partner med levende tvilling", fam.get(-990604, {}).get(-990205) == (False, None), fam.get(-990604))
    familiefakta = sorted(f["subjekt"][1] for f in u["fakta"] if f["subjekt"][0] == "family")
    tjek("familiefakta", familiefakta == [-990611, -990601], familiefakta)

    # Referencedata.
    godser = {g["id"]: g for g in u["godser"]}
    tjek("gods med sted", (godser.get(-990401, {}).get("navn"), godser.get(-990401, {}).get("sted"),
                           godser.get(-990401, {}).get("slags"), godser.get(-990401, {}).get("sammenlagt_i")) ==
         ("Prøvegaard", "Opdigt S.", "gård", None), godser.get(-990401))
    tjek("sammenlagt gods", godser.get(-990402, {}).get("sammenlagt_i") == -990401, godser.get(-990402))
    tjek("ikke_gods er med", godser.get(-990403, {}).get("slags") == "ikke_gods", godser.get(-990403))
    orgs = {o["id"]: (o["navn"], o["slags"]) for o in u["organisationer"]}
    tjek("organisationer", orgs.get(-990501) == ("Prøve Amt", "amt") and orgs.get(-990502) == ("Prøve Regiment", "regiment"))
    steder = {s["id"]: s["former"] for s in u["steder"]}
    tjek("stedets former", steder.get(-990302) == ["Prøvekøbing", "Prøvekøbing By"], steder.get(-990302))
    tjek("relativ henvisning er ikke et sted", -990303 not in steder)

    # PR 1b: kontrolsummen gennem databasens egen funktion. Et id, der ikke findes, afvises, og en import, der ikke er udgivet, kan ikke holdes ude.
    # At summen ser hver ændring, prøves i test-tillaeg-kerne.sql.
    def tilstand(uden: str = "", **lister) -> subprocess.CompletedProcess:
        return psql("-v", f"uden_import={uden}", "-v", "maal=" + json.dumps({a: lister.get(a, []) for a in ARTER}), fil=TILSTAND_SQL)

    en, to = tilstand(personer=[pid["ft-a"]]), tilstand(personer=[pid["ft-a"]], godser=[-990401])
    tjek("kontrolsummen kan hentes", en.returncode == 0 and to.returncode == 0, (en.stderr + to.stderr).decode()[-300:])
    if not en.returncode and not to.returncode:
        a, b = laes_tilstand(en.stdout.decode()), laes_tilstand(to.stdout.decode())
        tjek("godset er med i summen", a["samlet"] != b["samlet"] and a["dele"]["estate"] != b["dele"]["estate"]
             and a["dele"]["person"] == b["dele"]["person"])
    status = psql(sql=f"SELECT status FROM private.creation_import WHERE import_key='{noegler['hoved']}'").stdout.decode().strip()
    uden = tilstand(uden=noegler["hoved"], personer=[pid["ft-a"]])
    tjek("kun en udgivet import kan holdes ude", (uden.returncode == 0) == (status == "publiceret")
         and (uden.returncode == 0 or b"FAKTATILLAEG_IMPORT_IKKE_UDGIVET" in uden.stderr), status)
    ingen = tilstand(uden=noegler["ukendt"], personer=[pid["ft-a"]])
    tjek("ukendt import kan ikke holdes ude", ingen.returncode != 0 and b"FAKTATILLAEG_IMPORT_IKKE_UDGIVET" in ingen.stderr)
    ukendt = tilstand(personer=[-1])
    tjek("ukendt id i målet afvises", ukendt.returncode != 0 and b"TILLAEG_MAAL_UGYLDIG" in ukendt.stderr and not ukendt.stdout.strip())

    for f in fejl:
        print("FEJL", f, file=sys.stderr)
    print("test-faktatillaeg-udtraek:", f"{len(fejl)} fejl" if fejl else "OK")
    return 1 if fejl else 0


if __name__ == "__main__":
    sys.exit(main())
