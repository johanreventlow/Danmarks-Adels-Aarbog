#!/usr/bin/env python3
"""Prøveimport af en ældre udgave (flok-stamtavle) i en LOKAL kopi af databasen.  Kan ikke køre mod prod: målet er altid en lokal kopi.

  proeveimport.py --base <kopiens navn> --opsaetning <bogens private mappe>/opsaetning.json [--facit]

Samme kommando køres igen, til importen er skrevet; det, der er færdigt, gentages ikke.  Programmet stopper, når et menneske skal svare:
  * de poster, der tastes i hånden (haandark.py), mangler deres svarfil, eller
  * kæden har kort: arket ligger i kædemappen, og svarfilen lægges ved siden af som svar.json.

Opsætningen er en privat fil; stierne er relative til den:
  {"bog": <references/udgaver/…json fra repoet>, "verificeret", "indledning", "saml_orddeling" (fra repoet), "positivliste", "haand_svar",
   "model": {"person_post": {"input", "manifest", "lager"}, "slaegt_tekst": {…}},
   "par": [[barn, forælder, konfidens, begrundelse, [fra, til]], …], "ikke_par": [[barn, begrundelse], …], "erklaeringer": <fil eller null>,
   "opdeling": {"form": <segment_flok.FORMER>, "rettelser": <segment_flok.segmenter>}}
  Stedet [fra, til] er barnets omtale i forælderens post.  Det kan udelades, når posten er ét tekststykke; ellers skal det ligge i netop ét.
  `ikke_par` er børn, hvis forælder efter bogens opstilling er forkert; programmet svarer på netop den ene afvigelse, krydstjekket har for barnet.
  Barnet får da ingen forælder i importen; den rigtige kan ikke erklæres samtidig, men sættes i Redaktionen efter udgivelsen.
  `erklaeringer` peger på posten, også for en vielse med navnet i en parentes: vielsens egen nøgle er ny i hver base og kan ikke bruges i prod.
  `medlem` er id'et på en testkonto uden særlige rettigheder (kræves af --facit), og `aftalt_tid` {trin: sekunder} er de trin, der må tage over 5 minutter.
  `kun_henvisning` er de børn i `ikke_par`, hvor kun den trykte henvisning er forkert: barnet beholder den forælder, bogens opstilling giver, og det kontrolleres.
  `opdeling` er til den fortløbende form og gives videre til bogens profiler.  `par`, `ikke_par`, `kun_henvisning`, `erklaeringer` og `opdeling` kan udelades.

--facit skriver <bogfil>-facit.json, som bogstart.py sammenligner den rigtige import med.  Dødslisten og de tekster, der kan nævne en levende, skal først
være godkendt; programmet siger, hvilke filer det gælder.

Der er intet modelkald: de gemte svar bindes til kildens nye id, og mangler ét, stopper kørslen.  Bygger på 7b's importstart.py (forbindelse, log og
kædekald), som ikke ændres.  Skærmen viser kun antal, koder og postnøgler.  Alt andet ligger i `kaede/` ved siden af opsætningen, som ingen model må læse.
"""
from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import secrets
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

import bogimport as bi  # noqa: E402
import kort_ark  # noqa: E402
from bogimport import (ARTER, HER, REPO, S, SCHEMA_VERSION, Bogimport, Stop, flok_s1, ims, krav, laes, load_profile, ric, segment_flok, sha,  # noqa: E402, F401
                       skriv, skriv_json)

#: Databaseændringen for ældre årbøger: blokken og de kroppe, den er skrevet til.  Begge skrives af tools/klassisk-import-ddl/synk.py.
BLOK, BLOKFIL, FOER = "klassisk-import", REPO / "db-migrations.sql", REPO / "tools/klassisk-import-ddl/foer.sql"


class Proeve(Bogimport):
    def __init__(self, base: str, opsaetning: Path):
        self.o, self.opsaetning, self.hjem = laes(opsaetning), opsaetning, opsaetning.resolve().parent
        super().__init__(f"lokal:{base}", REPO / self.o["bog"], None, self.hjem / "kaede")
        krav(not self.prod and self.lokalflag == ["--lokal-kopi"], "PROEVE_KUN_LOKALT", "målet skal være en lokal kopi")

    # --- basen ---------------------------------------------------------------------------------------------------------------
    @staticmethod
    def blokken(sql: str, foer: str) -> tuple:
        """(blokkens tekst, {skema.navn: md5 af kroppen} for alle dens funktioner, {signatur: md5 før} for dem, der fandtes i forvejen)."""
        dele = bi.blok_tekst(sql, BLOK)
        gamle = dict(re.findall(r"^    \('((?:public|private)\.[^']+)','([0-9a-f]{32})'", foer, re.M))
        krav(len(dele) == 1 and gamle, "PROEVE_BLOK_ULAESELIG", f"blokken {BLOK} eller før-kontrollens summer kan ikke læses entydigt")
        fundne = re.findall(r"^CREATE OR REPLACE FUNCTION ((?:public|private)\.\w+)\(.*?\bAS (\$\w*\$)(.*?)\2", dele[0], re.M | re.S)
        kroppe = {navn: hashlib.md5(krop.encode("utf-8")).hexdigest() for navn, _, krop in fundne}
        krav(len(kroppe) == len(fundne) == len(re.findall(r"^CREATE (?:OR REPLACE )?FUNCTION ", dele[0], re.M)) and {f.split("(")[0] for f in gamle} < kroppe.keys(),
             "PROEVE_BLOK_ULAESELIG", "blokkens funktioner kan ikke læses entydigt")
        return dele[0] + "\n", kroppe, gamle

    @staticmethod
    def nyeste(sql: str, kroppe: dict) -> dict:
        """Blokkens funktioner, som de er, når hele filen er kørt: en senere blok kan have erstattet nogle af kroppene, og så er det dem, prod har."""
        senere = sql.split(f"-- END {BLOK}\n", 1)[1]
        fundne = re.findall(r"^CREATE (?:OR REPLACE )?FUNCTION ((?:public|private)\.\w+)\(.*?\bAS (\$\w*\$)(.*?)\2", senere, re.M | re.S)
        # Tællingen tager også små bogstaver og indrykning med, så en form, der ikke kan læses, stopper i stedet for at blive overset.
        krav(len(fundne) == len(re.findall(r"^\s*CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s", senere, re.M | re.I)), "PROEVE_BLOK_ULAESELIG", f"funktionerne efter blokken {BLOK} kan ikke læses entydigt")
        return kroppe | {navn: hashlib.md5(krop.encode("utf-8")).hexdigest() for navn, _, krop in fundne if navn in kroppe}

    def databaseaendring(self) -> None:
        """Har kopien ikke databaseændringen for ældre årbøger, lægges blokken klassisk-import i.  Hver funktion, den ændrer, skal være den, blokken er skrevet til.
        Kom blokken med kopien fra prod, skal alle dens funktioner være repoets nyeste; lagde programmet den selv i, skal de være blokkens."""
        filen = BLOKFIL.read_text(encoding="utf-8")
        blok, ventet, gamle = self.blokken(filen, FOER.read_text(encoding="utf-8"))
        nye, sql, gemt = ventet.keys() - {f.split("(")[0] for f in gamle}, self.rod / "kroppe.sql", self.rod / "blok-sha.txt"
        krop = f"\\set ON_ERROR_STOP on\nBEGIN;\n{blok}COMMIT;\n".encode("utf-8")   # blokken har selv ingen transaktion
        skriv(sql, "SELECT json_object_agg(format('%I.%s',n.nspname,regexp_replace(p.oid::regprocedure::text,'^.*?([^.(]+\\()','\\1')),md5(p.prosrc)) "
                   "FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','private');\n")

        def kroppe(navn: str, ventet: dict) -> tuple:
            nu, efter_navn = json.loads(self.psql(navn, sql)), {}
            for signatur, md5 in nu.items():
                efter_navn.setdefault(signatur.split("(")[0], []).append(md5)
            return nu, efter_navn, sorted(f for f, md5 in ventet.items() if efter_navn.get(f) != [md5])
        nu, navne, mangler = kroppe("kroppe", ventet if gemt.exists() else self.nyeste(filen, ventet))
        if nye & navne.keys():
            # Summen dækker også det, der ikke er funktioner, når programmet selv lagde blokken i.  Uden sum kom den med kopien fra prod.
            krav(not mangler and (not gemt.exists() or gemt.read_text() == sha(krop)), "PROEVE_ANDEN_BLOK", "kopien har databaseændringen, men ikke den, der ligger i repoet; brug en ny kopi")
            return
        afviger = [f for f, foer in gamle.items() if nu.get(f) != foer]
        krav(not afviger, "PROEVE_FUNKTION_AFVIGER", f"{len(afviger)} af {len(gamle)} funktioner er ikke dem, blokken er skrevet til: {', '.join(afviger)}")
        skriv(self.rod / "blok.sql", krop)
        skriv(gemt, sha(krop))   # før: afbrydes der bagefter, ved den næste kørsel, hvilken blok der ligger i kopien
        self.psql("blok", self.rod / "blok.sql")
        *_, mangler = kroppe("kroppe-efter", ventet)
        krav(not mangler, "PROEVE_BLOK_AFVIGER", f"efter blokken er {len(mangler)} funktioner ikke repoets: {', '.join(mangler[:20])}")
        print(f"OK databaseændringen {BLOK} er lagt i kopien; de {len(gamle)} ændrede og {len(nye)} nye funktioner er som ventet")

    def skriv_trin(self, trin: str, manifest: Path, preview: str) -> bool:
        """Som 7b's, uden spørgsmål og facit: målet er en kopi, og bogens tal kendes først efter denne prøve.  Antal og tid gemmes til facit."""
        if trin in ("s5", "s6"):
            skriv(self.rod / f"doedsliste-{trin}.txt", "".join(f"{x}\n" for x in self.doedsliste(trin)))
        t, t0 = self.tilstand(), time.monotonic()
        maalt = {"grundlag": self.grundlag(), "foer": t["skriv"], "levende": t["importens_levende"], "operationer": dict(sorted(Counter(o["dependency_class"] for o in laes(manifest)["operations"]).items()))}
        self.maal_trin(trin, maalt)
        r = self.r(f"{trin}-skriv", *self.apply_arg(manifest, preview), "--apply", "--authorization", json.dumps(self.udsted(trin, manifest, preview)))
        krav(any(f'"{s}"' in r.stdout for s in ric.OK_STATUS), "PROEVE_DELTRIN", f"{trin} blev ikke afsluttet")
        self.maal_trin(trin, {**maalt, "sekunder": round(time.monotonic() - t0)})   # mangler tiden, blev trinnet afbrudt, og så kan der ikke laves facit
        print(f"OK {trin}: " + ", ".join(f"{k} {v}" for k, v in maalt["operationer"].items()))
        return True

    def grundlag(self) -> str:
        """Summen af koden og de private filer, der ligger fast fra begyndelsen.  Facit må kun laves, hvis hvert trin er kørt med det, facit siger."""
        fast = {n: sha(f) for n, f in self.kildestier().items() if n.startswith("model/") or n in ("verificeret", "indledning", "saml_orddeling", "positivliste")}
        return sha(json.dumps([bi.kode_sha(self.bogfil), fast], sort_keys=True).encode())

    def maalinger(self) -> dict:
        sti = self.rod / "maaling.json"
        return laes(sti) if sti.exists() else {}

    def personer_skrevet(self) -> bool:
        """Kæden er nået til ægtefællernes trin, så alle hovedposternes trin er skrevet."""
        return any(bi.gruppe(n) in ("aegtefaeller", "familier") for n in self.maalinger())

    def maal_trin(self, trin: str, maalt: dict) -> None:
        skriv(self.rod / "maaling.json", json.dumps({**self.maalinger(), trin: maalt}, ensure_ascii=False, indent=1))   # i trinnenes rækkefølge

    # --- kilden, profilerne og importen ----------------------------------------------------------------------------------------
    def opret(self) -> None:
        oprettet = (self.rod / "import-id.txt").exists()
        self.uaendret("opdeling", self.rod / "rettelser.json", self.grunddata("opdeling"), oprettet, "bogens opstilling")
        if oprettet:
            return
        self.registrer()

    # --- L1b: personer, ægtefæller og familier ---------------------------------------------------------------------------------------

    def ark_uden_erklaeringerne(self) -> bool:
        e = self.erklaeringer()
        ark = self.runder()[-1]
        privat = kort_ark.kilde_mappe(ark, True) / "ark-kilder.json"   # skjuler arket ingen poster, ligger kilderne i arkets egen mappe
        viste = laes(privat if privat.is_file() else ark / "ark-kilder.json").get("erklaeringer") or []
        return sorted(map(kort_ark._kanonisk, laes(e) if e else [])) != sorted(map(kort_ark._kanonisk, viste))

    def besvar(self, ark: Path) -> None:
        """Her svarer et menneske; prøven med den opdigtede bog lægger sine egne svar."""

    def svarene(self) -> str:
        """Alle svarfilers sum, så også et rettet svar bliver læst."""
        return "".join(f"{a.name} {sha(a / 'svar.json') if (a / 'svar.json').is_file() else '-'}\n" for a in self.runder())

    def indlaes(self) -> None:
        """Læg svarene fra alle ark i pakken.  Mangler det nyeste sit svar, stopper programmet her."""
        ark, ny = self.runder(), self.rod / "svarpakke.ny.json"
        krav((ark[-1] / "svar.json").is_file(), "PROEVE_KORT_VENTER", f"{ark[-1].name} venter på svar: gem arkets svarfil som svar.json i samme mappe, og kør igen")
        besvarede = [a for a in ark if (a / "svar.json").is_file()]   # et ark kan være afløst af et nyere, før nogen svarede på det
        r = self.py("ark-indlaes", "kort_ark.py", "indlaes", *(x for a in besvarede for x in ("--ark", a, "--ark-sha256", kort_ark.ark_sha256(laes(a / "ark.json")), "--svar", a / "svar.json")),
                    "--aktuelt", ark[-1], "--import-key", self.bog["noegle"], "--ud", ny)
        os.replace(ny, self.pakke)
        self.godkendelse_input()
        skriv(self.rod / "indlaest.txt", self.svarene())   # sidst: afbrydes der før, læses svarene igen
        print(f"OK {ark[-1].name}: {json.loads(r.stdout)['besvarede']} svar er læst")

    def nyt_ark(self, aabne: int, ved: str) -> None:
        ud, e = self.rod / f"ark-{len(self.runder()) + 1:02d}", self.erklaeringer()
        self.ny_mappe(kort_ark.kilde_mappe(ud, True))
        self.analyser()
        b = json.loads(self.py("ark-byg", "kort_ark.py", "byg", "--kaede", self.k2 / "kaede-koersel.json", "--godkendelse-input", self.rod / "godkendelse-input.json", "--ud", self.ny_mappe(ud),
                               "--udelukkede", self.fil("positivliste"), *(["--erklaeringer", e] if e else []), *self.lokalflag).stdout)
        skriv_json(ud.with_name(ud.name + ".json"), b)
        print(f"KORT {ud.name}: {sum(b['spoergsmaal'].values())} spørgsmål ({', '.join(f'{k} {v}' for k, v in sorted(b['spoergsmaal'].items()))}); {aabne} åbne ved {ved}")
        self.besvar(ud)

    def rygrad(self) -> None:
        self.tom_pakke()
        if not (self.rod / "godkendelse-input.json").exists():
            self.godkendelse_input()
        f1, f2 = self.fsha()
        while True:
            laest = self.rod / "indlaest.txt"
            if self.runder() and self.ark_uden_erklaeringerne():
                self.nyt_ark(0, "erklæringerne, som er ændret")
            if self.runder() and (not laest.exists() or laest.read_text() != self.svarene()):
                self.indlaes()
            inp, rel = self.rod / "godkendelse-input.json", self.rod / "relationspersona.json"
            res = self.kaede("l1b", self.k2 / "kaede-koersel.json", "--fase1-sha256", f1, "--fase2-sha256", f2, *self.s3_arg(), *self.par_arg(), "--rygrad", "--afgoerelser", self.pakke,
                             "--afgoerelser-sha256", sha(self.pakke), "--godkendelse-input", inp, "--godkendelse-input-sha256", sha(inp), "--udelukkede", self.fil("positivliste"),
                             *(["--relationspersona-manifest", rel, "--relationspersona-manifest-sha256", sha(rel)] if rel.exists() else []))
            ved, st = res.get("stoppet_ved"), res["status"]
            if st == "faerdig":
                return
            if not self.runder() and (st == "venter_paa_autorisation" and ved == "godkendelse") and self.erklaeringer():
                self.nyt_ark(0, ved)   # ingen kort, men erklæringerne skal vises og med i pakken, før godkendelsen skrives
            elif st == "venter_paa_autorisation":
                m = next(self.nyeste_koersel().glob(f"[0-9][0-9]-{ved}.json"))
                krav(sha(m) == res["trin"][-1]["manifest_sha256"], "PROEVE_KAEDEN_STOPPET", f"{ved}: manifestet er ikke det, kæden lige har prøvet")
                if ved == "godkendelse":
                    skriv(self.rod / "godkendt.txt", "")   # herefter kan erklæringerne ikke ændres
                self.skriv_trin(ved, m, laes(m)["provenance"]["database_preview_sha256"])
            elif st.startswith("venter_paa_") and res.get("aabne_kort"):
                self.nyt_ark(len(res["aabne_kort"]), ved)
            elif ved == "relationspersona" and not rel.exists():
                self.relationspersona()
            else:
                raise Stop("PROEVE_KAEDEN_STOPPET", self.kaedefejl(res))

    # --- facit --------------------------------------------------------------------------------------------------------------------------
    def udgiv(self) -> None:
        """Kopien udgives, så det kan prøves, hvad en læser ser.  Herefter kan den kun bruges til at vise facit igen."""
        t = self.tilstand()
        payload = {"status_foer": t["import"]["status"], "overgang_nr": t["overgang_nr"]}
        self.skriv_trin("udgiv", self.overgangsmanifest("udgiv", "import_activate", payload), ims.bim._sha(payload))

    def tjek_ignoreret(self) -> None:
        """Saltet og listen over dem, der kan leve, må aldrig kunne committes: mappen skal ligge uden for ethvert repo, eller git skal ignorere filerne."""
        if any((m / ".git").exists() for m in (self.hjem, *self.hjem.parents)):
            for n in (bi.SALT, bi.KAN_LEVE):
                krav(self.koer("git-ignoreret", ["git", "-C", self.hjem, "check-ignore", "-q", self.hjem / n], ok=(0, 1)).returncode == 0, "BOG_MAPPE_IKKE_PRIVAT",
                     f"git ignorerer ikke {n} i opsætningens mappe, så filen kunne blive committet; flyt mappen, eller føj den til .gitignore. Der er ikke skrevet noget")

    def lav_facit(self, kontrol: dict) -> Path:
        """Det, den rigtige import (bogstart.py) skal ramme.  Filen er offentlig: ingen navne, intet id fra basen, og hver sum over private filer har salt.
        Er noget sprunget over, ikke godkendt eller rødt, bliver der intet facit."""
        self.tjek_ignoreret()
        t, maalt = self.tilstand(), self.maalinger()
        sprunget = sorted(n for n, x in self.sprunget().items() if x.get("udeladt"))
        krav(not sprunget, "BOG_POST_SPRUNGET", f"kæden har udeladt poster i {', '.join(sprunget)}; der laves intet facit")
        halve = sorted(n for n, x in maalt.items() if "sekunder" not in x)
        krav(maalt and not halve, "PROEVE_MAALING_MANGLER", f"antal og tid mangler for {', '.join(halve) or 'alle trin'}; kør prøven igen på en ny kopi")
        andre = sorted(n for n, x in maalt.items() if x["grundlag"] != self.grundlag())
        krav(not andre, "PROEVE_GRUNDLAG_AENDRET", f"koden eller kilderne er ændret, siden {', '.join(andre[:5])} blev skrevet; kør prøven igen på en ny kopi")
        # En færdig import springer trinnene over, så en rettet opsætning ses kun her.  Uden den bandt facit noget, prøven ikke har kørt.
        rettet = self.aendret_siden()
        krav(not rettet, "PROEVE_OPSAETNING_AENDRET", f"{', '.join(rettet)} i opsætningen er ændret, siden importen blev skrevet; kør prøven igen på en ny kopi")
        krav(None not in t["levende_poster"] and not t["levende_ikke_lukket"], "BOG_LEVENDE_AFVIGER", "en, der kan leve, har ingen egen post eller er ikke privat")
        doede = "".join(f.read_text(encoding="utf-8") for f in sorted(self.rod.glob("doedsliste-s[56].txt")))
        krav((self.hjem / bi.DOEDSLISTE).is_file() and (self.hjem / bi.DOEDSLISTE).read_text(encoding="utf-8") == doede, "PROEVE_DOEDSLISTE_VENTER",
             f"{len(doede.splitlines())} personer regnes for døde uden en sikker dødsdato (doedsliste-s5 og -s6 i kædemappen); når projektejeren har set dem, lægges linjerne i {bi.DOEDSLISTE}")
        fund = self.navnetraef(t["importens_levende"])
        skriv_json(self.rod / "navnetraef.json", fund)
        krav((self.hjem / bi.NAVNETRAEF).is_file() and laes(self.hjem / bi.NAVNETRAEF) == fund, "PROEVE_NAVNETRAEF_VENTER",
             f"{len(fund)} tekster kan nævne en, der kan leve (navnetraef.json i kædemappen); når projektejeren har set dem, lægges filen i {bi.NAVNETRAEF}")
        funktioner = self.funktioner_sha()
        if t["import"]["status"] == "skrevet":
            self.udgiv()
            maalt = self.maalinger()
        self.synlighed(t["importens_levende"])
        if not (self.hjem / bi.SALT).exists():
            skriv(self.hjem / bi.SALT, secrets.token_hex(32))
        salt = (self.hjem / bi.SALT).read_text()
        kan_leve = bi.kan_leve_fil(salt, t["levende_poster"])
        skriv_json(self.hjem / bi.KAN_LEVE, kan_leve)
        trin = {n: {"foer": bi.talsummer(salt, x["foer"]), "operationer": bi.talsummer(salt, x["operationer"]), "levende": bool(x["levende"]), "sekunder": x["sekunder"]} for n, x in maalt.items()}
        for i, g in enumerate(bi.GRUPPER, 1):   # tallene efter en gruppe er dem før det første trin i en af de næste
            trin[f"efter {g}"] = {k: next(x[k] for n, x in trin.items() if n == "udgiv" or bi.gruppe(n) in list(bi.GRUPPER)[i:]) for k in ("foer", "levende")}
        facit = {"skema": bi.FACIT_SKEMA, "noegle": self.bog["noegle"], "kode_sha256": bi.kode_sha(self.bogfil), "filer": bi.fil_summer(salt, self.kildestier()),
                 "funktioner_sha256": funktioner, "trin": trin, "aftalt_tid": {n: int(x) for n, x in (self.o.get("aftalt_tid") or {}).items() if n in maalt}, "sprunget": bi.sprungsummer(salt, self.sprunget()), "kan_leve": kan_leve["sum"],
                 "doedsliste": {n: bi.linjesum(salt, [x for x in doede.splitlines() if x.startswith(n)]) for n in ("s5", "s6")},
                 "navnetraef": bi.traefsummer(salt, fund), "kontrol": kontrol, "uden_navn": bi.listesum(salt, self.uden_navn()),
                 "ikke_par": bi.listesum(salt, laes(self.rod / "ikke-par.json") if (self.rod / "ikke-par.json").exists() else [])}
        sti = bi.facit_sti(self.bogfil)
        skriv_json(sti, facit)
        print(f"OK facit: {len(maalt)} skrivetrin, {len(facit['filer'])} private filer, {len(doede.splitlines())} på dødslisten, {len(fund)} navnetræf; {sti.name}")
        return sti

    def koer_alt(self, facit: bool = False) -> dict:
        self.log.mkdir(parents=True, exist_ok=True, mode=0o700)
        ric._tjek_privat_mappe(self.rod)
        laas = open(self.rod / "laas", "w")   # holdes, til programmet slutter
        try:
            fcntl.flock(laas, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise Stop("PROEVE_KOERER_ALLEREDE", "programmet kører allerede på denne kopi") from None
        self.forbind()
        self.databaseaendring()
        faerdig = (self.tilstand()["import"] or {}).get("status") in ("skrevet", "publiceret")   # så tager kæden ikke imod flere kørsler; vis kun tallene igen
        for trin in () if faerdig else (self.opret, self.kilder_ind, self.forslag, self.placering, self.rygrad):
            t0 = time.monotonic()
            trin()
            print(f"FÆRDIG {trin.__name__} ({round(time.monotonic() - t0)} s)", flush=True)
        t = self.tilstand()
        krav(t["import"]["status"] in ("skrevet", "publiceret"), "PROEVE_IKKE_SKREVET", f"importens status er {t['import']['status']}")
        tal = self.optaelling()
        print(json.dumps({"status": t["import"]["status"], **tal, "skrevet": {k.removeprefix("INSERT "): v for k, v in sorted(t["skriv"].items()) if k.startswith("INSERT ") and not k.startswith("INSERT private.")},
                          "kan_leve": t["importens_levende"] > 0, "synlige": t["importens_synlige"]}, ensure_ascii=False))
        self.tjek_optaelling(tal)
        tal |= self.forbindelser()
        if facit:
            self.lav_facit(tal)
        return t


def main(argv: "list[str] | None" = None, klasse: type = Proeve) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--base", required=True, help="den lokale kopis navn; PGHOST er mappen med den lokale socket")
    p.add_argument("--opsaetning", required=True, type=Path)
    p.add_argument("--facit", action="store_true", help="når importen er skrevet: udgiv kopien, prøv, hvad læserne ser, og skriv facitfilen ved bogfilen")
    a = p.parse_args(argv)
    os.umask(0o077)
    try:
        klasse(a.base, a.opsaetning).koer_alt(a.facit)
    except Stop as fejl:
        print(f"STOP {fejl}", file=sys.stderr)
        return {"PROEVE_KORT_VENTER": 3, "PROEVE_HAANDARK_MANGLER": 3, "PROEVE_DOEDSLISTE_VENTER": 3, "PROEVE_NAVNETRAEF_VENTER": 3, "PROEVE_AEGTEFAELLER_AFVIGER": 4, "BOG_POST_SPRUNGET": 4, "PROEVE_FORAELDRE_AFVIGER": 4}.get(fejl.kode, 1)
    except KeyboardInterrupt:
        print("STOP PROEVE_AFBRUDT: kør samme kommando igen for at fortsætte", file=sys.stderr)
        return 130
    except Exception as fejl:  # noqa: BLE001 — en fejltekst kan rumme bogens tekst; kun koder må på skærmen
        koder = " ".join(sorted(set(ims.KODER.findall(str(fejl)))))
        linje = next((t.tb_lineno for t in iter_tb(fejl) if t.tb_frame.f_code.co_filename == __file__), "?")
        print(f"STOP PROEVE_UVENTET: {type(fejl).__name__} {koder} (linje {linje})", file=sys.stderr)
        return 1
    return 0


def iter_tb(fejl: BaseException):
    """Fejlens spor, inderst først."""
    spor, tb = [], fejl.__traceback__
    while tb:
        spor.append(tb)
        tb = tb.tb_next
    return reversed(spor)


if __name__ == "__main__":
    sys.exit(main())
