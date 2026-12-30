#!/usr/bin/env python3
"""Fører en ældre bog ind i databasen, som prøveimporten har gjort det på en kopi: et ja ved hvert skrivetrin, og alt sammenlignes med facit.

  bogstart.py <mål> klargoer --bog <bogfil> --opsaetning <privat mappe>/opsaetning.json --kopi <prøvekopiens navn>
  bogstart.py <mål> --foer --bog <bogfil>
  bogstart.py <mål> <trin> --bog <bogfil> --jeg-mener-det
  bogstart.py <mål> importer --bog <bogfil> --jeg-mener-det
  bogstart.py <mål> kontrol | --status --bog <bogfil>

<mål> er prod eller lokal:<base>.  importer kører de trin, der mangler til og med familier, efter ét samlet ja.  Trinnene er opret, kilder, laesning, placering, kandidater, personer, aegtefaeller og familier; derefter udgiv, og
skjul og fortryd er vejen tilbage.  Facit ligger ved bogfilen og skrives af proeveimport.py --facit.  Afviger noget fra facit, stopper programmet, og det
kan ikke godkendes ved terminalen.  Der er intet modelkald.  Skærmen viser kun antal, koder og postnøgler; resten ligger i ~/.private/bogstart/<bogens navn>.
"""
from __future__ import annotations

import argparse
import fcntl
import json
import os
import re
import shutil
import sys
import traceback
from collections import Counter
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

import bogimport as bi  # noqa: E402
import kort_ark  # noqa: E402
from bogimport import HER, REPO, S, Bogimport, Stop, ims, krav, laes, ric, sha, skriv, skriv_json  # noqa: E402
from proeveimport import Proeve  # noqa: E402

#: Projektejerens ja til at skrive i prod.  Må først åbnes, når skjul og fortryd er bevist for bogens egen nøgle, og `prod --foer` er grøn.  Åbningen er
#: lokal og committes ikke; linjen tæller ikke med i kodens sum.  Vejen tilbage (skjul og fortryd) venter ikke på den: åbningen forsvinder ved skift af
#: arbejdsmappe, og en import, der er i prod, skal altid kunne tages tilbage.  Den kræver stadig --jeg-mener-det, den rigtige base og import og et ja.
PROD_SKRIVNING_TILLADT = False
#: Så længe må et skrivetrin højst have taget på kopien, medmindre facit har en aftalt tid for det.
LANGT_TRIN_SEK = 300
SIKKERHEDSKOPI = REPO / "tools/sikkerhedskopi/sikkerhedskopi.zsh"
SKRIVER = (*bi.GRUPPER, "importer", *ims.OVERGANGE, "fortryd")


def tjek_prod_vagt(prod: bool) -> None:
    krav(not prod or PROD_SKRIVNING_TILLADT, "BOG_PROD_LUKKET", f"{bi.PROD_VAGT} er False i bogstart.py; projektejeren åbner den, når skjul og fortryd er bevist. Intet er kørt")


class Bogstart(Bogimport):
    kildetrin, laesning = Bogimport.kilder_ind, Bogimport.forslag   #: 7b's navne på trinnene
    overgang_i_gang = False
    samlet_ja = False   #: sat af importer, når projektejeren har svaret ja til alle trin til og med familier

    # --- den private mappe -------------------------------------------------------------------------------------------------------------
    @property
    def o(self) -> dict:
        return laes(self.kilder / "opsaetning.json")

    def fil(self, navn: str) -> Path:
        return self.kilder / navn

    def modelfil(self, art: str, navn: str) -> Path:
        return self.kilder / "model" / art / navn

    @property
    def salt(self) -> str:
        return (self.kilder / bi.SALT).read_text()

    def kan_leve(self) -> list:
        """Listen over dem, der kan leve, som prøven fandt dem.  Den er bundet med sin sum i facit."""
        x = laes(self.kilder / bi.KAN_LEVE)
        krav(x == bi.kan_leve_fil(self.salt, x["poster"]) and x["sum"] == self.f["kan_leve"], "IMPSTART_KILDER", "listen over dem, der kan leve, er ikke prøvens")
        return x["poster"]

    def kildestier(self) -> dict:
        return {f.relative_to(self.kilder).as_posix(): f for f in self.kilder.rglob("*") if f.is_file() and f.relative_to(self.kilder).as_posix() not in (bi.SALT, bi.KAN_LEVE)}

    def klargoer(self, a: argparse.Namespace) -> None:
        begyndt = bool(self.faerdige())
        krav(not (begyndt and self.pakke.exists()), "IMPSTART_RAEKKEFOELGE", "importen er nået til kandidater; kilderne og svarene må ikke skiftes")
        p = Proeve(a.kopi, a.opsaetning)
        krav(p.bog == self.bog, "BOG_FACIT", "opsætningen hører til en anden bog")
        stier = {**p.kildestier(), **{n: p.hjem / n for n in (bi.SALT, bi.KAN_LEVE)}}
        krav(all(f.is_file() for f in stier.values()), "IMPSTART_KILDER", "mangler: " + ", ".join(sorted(n for n, f in stier.items() if not f.is_file())))
        maal, ny = self.kilder, self.rod / "kilder.ny"
        shutil.rmtree(ny, ignore_errors=True)
        for n, f in stier.items():
            (ny / n).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(f, ny / n)
        self.kilder = ny
        try:
            self.tjek_kilder()
        finally:
            self.kilder = maal
        if begyndt:   # svarene er ikke brugt endnu, men alt andet kan de skrevne trin have læst
            summer = [{f.relative_to(d).as_posix(): sha(f) for f in d.rglob("*") if f.is_file() and f.relative_to(d).parts[0] != "kort"} for d in (maal, ny)]
            krav(summer[0] == summer[1], "IMPSTART_RAEKKEFOELGE", "importen er begyndt; kun svarene i kort/ må skiftes, og andre filer er heller ikke de samme")
        shutil.rmtree(maal, ignore_errors=True)
        os.replace(ny, maal)
        print(f"OK klargoer: {len(stier)} filer er prøvens")

    # --- det, facit bestemmer ------------------------------------------------------------------------------------------------------------
    def tjek_kilder(self) -> None:
        nu, ventet = bi.fil_summer(self.salt, self.kildestier()), self.f["filer"]
        krav(nu == ventet, "IMPSTART_KILDER", "er ikke prøvens: " + ", ".join(sorted(k for k in {*nu, *ventet} if nu.get(k) != ventet.get(k))))
        self.kan_leve()

    def tjek_filer(self) -> None:
        krav(self.kilder.is_dir(), "IMPSTART_IKKE_KLARGJORT", "kør først trinnet klargoer")
        krav(self.f.get("skema") == bi.FACIT_SKEMA and self.f["noegle"] == self.bog["noegle"], "BOG_FACIT", "facit hører til en anden bog eller en anden udgave af programmet")
        krav(self.f.get("doedsliste", {}).keys() == {"s5", "s6"}, "BOG_FACIT", "facit har ikke dødslistens sum for både s5 og s6")
        krav(bi.kode_sha(self.bogfil) == self.f["kode_sha256"], "IMPSTART_KODE", "koden er ikke den, prøven kørte med; kør prøven igen, eller find det rigtige commit")
        self.tjek_kilder()

    def tjek_foer_skrivning(self) -> None:
        """Før hver skrivning: projektejerens ja til prod, og at koden, de private filer og databasens funktioner stadig er dem, prøven kørte med."""
        tjek_prod_vagt(self.prod)
        self.tjek_filer()
        c = self.checkout()
        krav(not (c and self.prod), "IMPSTART_FOER", c)
        krav(self.funktioner_sha() == self.f["funktioner_sha256"], "BOG_FUNKTIONER", "databasens funktioner er ikke dem, prøven kørte med; gentag prøven på en ny kopi. Intet er skrevet")

    def levende_fejl(self, t: dict, ventet: list) -> str:
        """Er præcis de ventede registreret som levende, og er de private?  Kun antal: hvem det er, må ikke stå på skærmen."""
        fundet = [p or "?" for p in t["levende_poster"]]
        if sorted(fundet) != sorted(ventet):
            return f"{len(set(fundet) - set(ventet))} er levende uden at være på prøvens liste, og {len(set(ventet) - set(fundet))} på listen er ikke"
        return f"{t['levende_ikke_lukket']} levende er ikke private" if t["levende_ikke_lukket"] else ""

    def tjek_antal(self, trin: str) -> dict:
        t, ventet = super().tilstand(), self.f["trin"].get(trin)
        krav(ventet, "IMPSTART_UKENDT_TRIN", f"prøven har ikke trinnet {trin}")
        krav(ventet.get("sekunder", 0) <= max(LANGT_TRIN_SEK, self.f["aftalt_tid"].get(trin, 0)), "BOG_LANGT_TRIN",
             f"{trin} tog {ventet.get('sekunder')} sekunder på kopien, og facit har ingen aftalt tid for det")
        for felt in ("importens_synlige", "importens_udgivne_biografier", "importens_aktive_slaegter", "importens_fremmede_medlemskaber"):
            krav(t[felt] == 0, "IMPSTART_IMPORTEN_BRYDER_REGEL", f"{felt} er {t[felt]}, skal være 0. Kør intet mere; se {bi.RUNBOOK}")
        levende = self.levende_fejl(t, self.kan_leve() if ventet["levende"] else [])
        krav(not levende, "BOG_LEVENDE_AFVIGER", f"{levende}. Kør intet mere; se {bi.RUNBOOK}")
        krav(t["aabne_batches"] == 0, "IMPSTART_AABEN_SKRIVNING", "et skrivetrin er ikke afsluttet")
        fundet = bi.talsummer(self.salt, t["skriv"])
        afv = sorted(k for k in {*ventet["foer"], *fundet} if ventet["foer"].get(k) != fundet.get(k))
        for k in afv:
            print(f"AFVIGER {k}: fundet {t['skriv'].get(k, 0)}, og det er ikke prøvens antal; det står i prøvens maaling.json", file=sys.stderr)
        krav(not afv, "IMPSTART_ANTAL_AFVIGER", f"før {trin} har importen skrevet noget andet end i prøven. Kør intet mere; se {bi.RUNBOOK}")
        return t

    def tjek_operationer(self, trin: str, manifest: Path) -> str:
        antal = dict(sorted(Counter(o["dependency_class"] for o in laes(manifest)["operations"]).items()))
        krav(bi.talsummer(self.salt, antal) == self.f["trin"].get(trin, {}).get("operationer"), "IMPSTART_ANTAL_AFVIGER",
             f"{trin} vil skrive {antal}, og det er ikke prøvens antal; det står i prøvens maaling.json. Trinnet er ikke kørt")
        return ", ".join(f"{k} {v}" for k, v in antal.items())

    def afvigelser(self, t: dict, ventet: dict) -> list:
        ud = [("IMPSTART_SYNLIGHED", f"synlige er {self.synlige(t)}, skulle være {ventet}")] if self.synlige(t) != ventet else []
        if t["importens_fremmede_medlemskaber"]:
            ud.append(("IMPSTART_IMPORTEN_BRYDER_REGEL", f"importens_fremmede_medlemskaber er {t['importens_fremmede_medlemskaber']}, skulle være 0"))
        if self.f is not None:   # vejen tilbage har hverken facit eller listen og skal virke uden
            if fejl := self.levende_fejl(t, self.kan_leve()):
                ud.append(("BOG_LEVENDE_AFVIGER", fejl))
        return ud

    # --- basen -----------------------------------------------------------------------------------------------------------------------------
    def tilstand(self) -> dict:
        t = super().tilstand()
        if self.overgang_i_gang:   # biografier om dem, der kan leve, udgives ikke; 7b's overgang venter ellers dem alle
            t["skriv"]["INSERT narrative"] = t["skriv"].get("INSERT narrative", 0) - t["levendes_biografier"]
        return t

    def kaede(self, navn: str, kaede: Path, *arg: Any) -> dict:
        """Kæden skriver selv kandidatkørslerne.  Derfor kontrolleres der også her, ikke kun når et trin autoriseres."""
        self.tjek_foer_skrivning()
        return super().kaede(navn, kaede, *arg, *([*self.par_arg(), "--udelukkede", self.fil("positivliste")] if navn == "l1b" else []))

    def personer_skrevet(self) -> bool:
        return "personer" in self.faerdige()

    def udsted(self, trin: str, manifest: Path, preview: str) -> dict:
        """Det sidste før hver skrivning."""
        if trin in ims.TILBAGE:
            return super().udsted(trin, manifest, preview)
        self.tjek_foer_skrivning()
        krav(bi.sprungsummer(self.salt, self.sprunget()).get(trin) == self.f["sprunget"].get(trin), "BOG_POST_SPRUNGET", f"{trin} springer noget andet over end i prøven; intet er skrevet i trinnet")
        if trin in ("s5", "s6"):
            krav(bi.linjesum(self.salt, self.doedsliste(trin)) == self.f["doedsliste"][trin], "BOG_DOEDSLISTE",
                 f"dem, {trin} vil regne for døde uden en sikker dødsdato, er ikke dem, projektejeren har godkendt; intet er skrevet i trinnet")
        return super().udsted(trin, manifest, preview)

    def backup(self, _t: dict) -> str:
        if not self.prod:
            return "kræves kun i prod"
        try:
            ud = self.koer("kraev-frisk", [SIKKERHEDSKOPI, "kraev-frisk"]).stdout
        except Stop as fejl:
            return str(fejl)
        return "" if re.search(r"^OK kopi_frisk: .", ud, re.M) and re.search(r"^OK kopi_sha256: [0-9a-f]{64}$", ud, re.M) else "sikkerhedskopien svarede ikke, som den skal"

    def checkout(self) -> str:
        """Arbejdsmappen skal være HEAD, bortset fra projektejerens ja: de to vagter i run_import_chain.py og den ene her."""
        try:
            aendret = [x[3:] for x in self.koer("git-status", ["git", "--no-optional-locks", "status", "--porcelain", "--untracked-files=no"]).stdout.splitlines()]
            for f, vagter in ((S / "run_import_chain.py", ims.VAGTER), (HER / "bogstart.py", (bi.PROD_VAGT,))):
                if (rel := f.relative_to(REPO).as_posix()) in aendret:
                    head = self.koer("git-head", ["git", "show", f"HEAD:{rel}"]).stdout
                    if f.read_text(encoding="utf-8") != re.sub(rf"(?m)^({'|'.join(vagter)}) = False$", r"\1 = True", head):
                        return f"{f.name} er ændret i andet end vagterne, eller kun nogle af dem er åbnet"
                    aendret.remove(rel)
        except Stop:
            return "arbejdsmappen er ikke et git-checkout"
        return f"{len(aendret)} filer er ændret i arbejdsmappen; den skal være ren" if aendret else ""

    # --- projektejerens ja ------------------------------------------------------------------------------------------------------------------
    def spoerg(self, tekst: str) -> None:
        if self.prod and not self.samlet_ja:
            ims.spoerg_ja(tekst)

    def skriv_trin(self, trin: str, manifest: Path, preview: str) -> bool:
        """Som 7b's.  Er der svaret samlet ja, regnes svaret for givet til netop dette manifest; alle kontroller før skrivningen er de samme."""
        if self.samlet_ja and trin in self.f["trin"] and bi.gruppe(trin):
            self.ja = (trin, sha(manifest), preview)
            print(f"NÆSTE {trin}: dækket af det samlede ja; manifest {sha(manifest)[:12]}")
        return super().skriv_trin(trin, manifest, preview)

    def importer(self) -> None:
        """De trin, der mangler, i rækkefølge efter ét ja.  Et stop afslutter det hele, og næste kørsel spørger igen.  udgiv er ikke med."""
        mangler = [g for g in bi.GRUPPER if g not in self.faerdige()]
        if not mangler:
            print("OK alle trin er noteret som færdige; intet er kørt. Importens tilstand vises med --status")
            return
        self.tjek_filer()
        self.spoerg(f"PROD: kør {', '.join(mangler)} for {self.bog['noegle']} uden flere spørgsmål?\nHver skrivning kontrolleres stadig mod prøven, og enhver afvigelse i importens egne tal, kode eller kilder stopper.  Ctrl-C stopper også."
                    + ("\nFra kandidater begynder, kan databaseændringen klassisk-import IKKE rulles tilbage." if "kandidater" in mangler else "")
                    + "\nImporten er skjult for læserne og kan fortrydes, så længe ingen har rettet i dens personer; kilden og profilerne bliver stående. Udgivelsen spørger for sig.")
        self.samlet_ja = True
        try:
            for g in mangler:
                self.udfoer(g)
        finally:
            self.samlet_ja, self.ja = False, None

    # --- trinnene ----------------------------------------------------------------------------------------------------------------------------
    def foer(self) -> dict:
        krav(self.funktioner_sha() == self.f["funktioner_sha256"], "BOG_FUNKTIONER", "databasens funktioner er ikke dem, prøven kørte med; gentag prøven på en ny kopi")
        print("OK databasens funktioner er prøvens")
        mangler = self.tilstand()["roller_mangler"]
        krav(not mangler, "BOG_ROLLER", f"rollen må ikke skifte til {' og '.join(mangler)}, så det kan ikke prøves, hvad læserne ser, når bogen er udgivet; intet er ændret")
        return super().foer()

    def opret(self) -> None:
        self.foer()
        self.tjek_foer_skrivning()
        self.spoerg(f"PROD: opret kilden, profilerne og importen {self.bog['noegle']}?")
        self.registrer()
        krav(self.tilstand()["import"] == {"id": self.importid(), "status": "forberedt", "koersel": 1}, "IMPSTART_OPRET", "importen er ikke i sin første, tomme tilstand")

    def ikke_par(self, svar: list) -> None:
        krav(bi.listesum(self.salt, svar) == self.f["ikke_par"], "BOG_IKKE_PAR", "krydstjekkets afvigelser er ikke dem, prøven svarede på; intet er skrevet i trinnet")

    def kandidater(self) -> None:
        self.tom_pakke()
        self.godkendelse_input()
        if self.prod and self.tilstand()["kandidatkoersler"] == 0:
            self.spoerg("PROD: registrér kandidatkørslen? Herefter kan databaseændringen klassisk-import IKKE rulles tilbage. Selve importen kan stadig fortrydes.")
        self.rygrad("kandidater")
        if (self.kilder / "kort").is_dir() and not laes(self.pakke)["afgoerelser"]:
            self.indlaes_svar()   # kæden stillede ingen kort, men erklæringerne skal med, før godkendelsen skrives
            self.rygrad("kandidater")

    def indlaes_svar(self) -> bool:
        """Byg arket for denne base, og bind prøvens svar.  False, når de ikke ændrede noget: så har et spørgsmål intet gyldigt svar, og arket venter på projektejeren."""
        e, gamle, ny = self.erklaeringer(), sorted((self.kilder / "kort").glob("*")), self.rod / "svarpakke.ny.json"
        krav(bi.listesum(self.salt, self.uden_navn()) == self.f["uden_navn"], "BOG_UDEN_NAVN", "vielserne uden brugbart navn er ikke prøvens; intet er skrevet med svarene")
        ud = self.rod / f"ark-{len(list(self.rod.glob('ark-[0-9][0-9]'))) + 1:02d}"
        self.analyser()
        b = json.loads(self.py("ark-byg", "kort_ark.py", "byg", "--kaede", self.k2 / "kaede-koersel.json", "--godkendelse-input", self.rod / "godkendelse-input.json", "--ud", ud,
                               "--udelukkede", self.fil("positivliste"), *(["--erklaeringer", e] if e else []), *self.lokalflag).stdout)
        if not gamle:
            return False
        svar = [x for a in gamle for x in ("--ark", a, "--ark-sha256", kort_ark.ark_sha256(laes(a / "ark.json")), "--svar", a / "svar.json")]
        try:
            o = json.loads(self.py("ark-indlaes", "kort_ark.py", "indlaes", *svar, "--aktuelt", ud, "--import-key", self.bog["noegle"], "--ud", ny).stdout)
        except Stop as fejl:
            krav("ARK_SVAR_MANGLER" not in str(fejl), "BOG_KORT_AENDRET", f"et kort er ændret eller nyt siden prøven, så svaret gælder ikke længere. Det nye ark er {ud}; dets kort uden "
                 f"gyldigt svar skal besvares. Nye svar giver andre antal: gentag prøveimporten på en frisk kopi med svarene, og lav et nyt facit; se {bi.RUNBOOK}. Intet er skrevet med svarene")
            raise
        p = laes(ny)
        try:   # samme regel på kopien som i prod: et forslag, ingen har godkendt, må aldrig føre til en skrivning
            ric.tjek_svarpakke(p, False)
        except ric.KaedeFejl as fejl:
            raise Stop(fejl.kode, "svarene er ikke godkendt til prod; intet er skrevet med dem") from None
        ider = sorted({i for a in p["afgoerelser"] if isinstance(a["valg"], str) for i in re.findall(r"(?:kort_samme|person):(-?\d+)", a["valg"])})
        fremmede = int(self.psql("fremmede-svar", HER / "fremmede-svar.sql", noegle=self.bog["noegle"], ider=json.dumps(ider)))
        krav(fremmede == 0, "BOG_SVAR_FORTRYDELIG", f"{fremmede} svar peger på en person fra en anden import, som stadig kan fortrydes; intet er skrevet med svarene")
        print(f"ANTAL spørgsmål {sum(b['spoergsmaal'].values())}, besvaret {o['besvarede']}, ubesvarede {o['ubesvarede']}, stilles igen {sum(o['stilles_igen'].values())}")
        aendret = p["afgoerelser"] != laes(self.pakke)["afgoerelser"]
        os.replace(ny, self.pakke)
        self.godkendelse_input()
        return aendret

    def kontrol(self) -> None:
        """Er importen den, prøven lavede?  Skriver intet.  udgiv kører den selv."""
        t = super().tilstand()
        st = t["import"] and t["import"]["status"]
        krav(st in ("skrevet", "skjult igen"), "IMPSTART_STATUS", f"importen har status {st}; kontrol kræver skrevet eller skjult igen")
        if st == "skrevet":
            self.tjek_antal("efter familier")
        elif fejl := self.levende_fejl(t, self.kan_leve()):
            raise Stop("BOG_LEVENDE_AFVIGER", fejl)
        tal = self.optaelling()
        self.tjek_optaelling(tal)
        tal |= self.forbindelser()
        krav(tal == self.f["kontrol"], "BOG_KONTROL", "afviger fra prøven: " + ", ".join(sorted(k for k in {*tal, *self.f["kontrol"]} if tal.get(k) != self.f["kontrol"].get(k))))
        krav(bi.sprungsummer(self.salt, self.sprunget()) == self.f["sprunget"], "BOG_POST_SPRUNGET", "kæden har sprunget noget andet over end i prøven")
        fund, kendte = bi.traefsummer(self.salt, self.navnetraef(t["importens_levende"])), self.f["navnetraef"]
        nye = [x for x in fund if x not in kendte]
        krav(fund == kendte, "BOG_NAVNETRAEF", f"{len(nye)} tekster kan nævne en, der kan leve, uden at være godkendt, og {len([x for x in kendte if x not in fund])} godkendte findes ikke længere")
        krav(ric.UUID_RE.fullmatch(str(self.o.get("medlem") or "")), "BOG_MEDLEM_MANGLER", "opsætningen mangler `medlem`")
        print(f"OK kontrol: {tal['poster']} poster, {tal['vielser']} vielser og {len(fund)} godkendte navnetræf er som i prøven")

    def overgang(self, navn: str) -> None:
        udgiv = navn == "udgiv"
        if udgiv and (super().tilstand()["import"] or {}).get("status") in ("skrevet", "skjult igen"):
            self.kontrol()
        self.overgang_i_gang = True
        super().overgang(navn)
        if udgiv:
            try:
                self.synlighed(len(self.kan_leve()))
            except Stop as fejl:
                raise Stop("BOG_SYNLIGHED", f"en læser kan se noget om en, der kan leve, eller det kunne ikke prøves ({fejl}). Kør skjul") from None
            print("OK synlighed: hverken en gæst eller et medlem kan se noget om dem, der kan leve")


def main(argv: "list[str] | None" = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("maal", help="prod eller lokal:<base>")
    ap.add_argument("trin", nargs="?", choices=["klargoer", "kontrol", *SKRIVER])
    ap.add_argument("--bog", required=True, type=Path, help="bogfilen; facit ligger ved siden af")
    ap.add_argument("--foer", action="store_true", help="før-kontrol; læser kun")
    ap.add_argument("--status", action="store_true", help="hvor er vi; læser kun")
    ap.add_argument("--jeg-mener-det", action="store_true", help="kræves af hvert trin, der skriver i databasen")
    ap.add_argument("--opsaetning", type=Path, help="klargoer: prøvens opsætning")
    ap.add_argument("--kopi", help="klargoer: navnet på den kopi, prøven lavede facit på")
    a = ap.parse_args(argv)
    if not re.fullmatch(r"prod|lokal:[a-z][a-z0-9_]*", a.maal) or sum((bool(a.trin), a.foer, a.status)) != 1:
        ap.error("skriv målet (prod eller lokal:<base>) og præcis ét trin")
    if a.trin == "klargoer" and not (a.opsaetning and a.kopi):
        ap.error("klargoer kræver --opsaetning og --kopi")
    prod, skriver, tilbage = a.maal == "prod", a.trin in SKRIVER, a.trin in ims.TILBAGE
    if skriver and not a.jeg_mener_det:
        print("STOP IMPSTART_FLAG_MANGLER: trinnet skriver i databasen og kræver --jeg-mener-det; intet er kørt", file=sys.stderr)
        return 2
    rod = os.environ.get("BOGSTART_PRIVAT_ROD")
    if prod and rod is not None:
        print("STOP IMPSTART_TESTFLAG: BOGSTART_PRIVAT_ROD er kun tilladt med lokal:; intet er kørt", file=sys.stderr)
        return 2
    os.umask(0o077)
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(line_buffering=True)
    try:
        if skriver and not tilbage:
            tjek_prod_vagt(prod)
        sti = bi.facit_sti(a.bog)
        krav(tilbage or a.status or sti.is_file(), "BOG_FACIT", "der er intet facit ved bogfilen; det skrives af proeveimport.py --facit")
        facit = None if tilbage or a.status else laes(sti)
        i = Bogstart(a.maal, a.bog, facit, Path(rod or Path.home() / ".private/bogstart") / laes(a.bog)["navn"])
        if skriver and not tilbage:
            i.tjek_vagter()
        laas = i.aabn_rod(tilbage)
        if not tilbage:
            ric._tjek_privat_mappe(i.rod)
        try:
            fcntl.flock(laas, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            krav(a.trin == "skjul", "IMPSTART_KOERER_ALLEREDE", "et andet vindue kører bogstart mod samme mål")
            i.advar("et andet vindue kører bogstart mod samme mål; der fortsættes, og databasens egne låse gælder")
        if a.trin == "klargoer":
            i.klargoer(a)
        elif a.trin == "importer":
            if prod:
                ims.tjek_terminal()
            i.importer()
        elif a.trin in bi.GRUPPER:
            i.udfoer(a.trin)
        else:
            if skriver and prod:
                ims.tjek_terminal()
            if a.foer or a.trin in ("kontrol", "udgiv"):
                i.tjek_filer()
            i.forbind(tilbage)
            {"fortryd": i.fortryd, "kontrol": i.kontrol, "udgiv": lambda: i.overgang("udgiv"), "skjul": lambda: i.overgang("skjul"), None: i.foer if a.foer else i.status}[a.trin]()
        return 0
    except Stop as fejl:
        print(f"STOP {fejl}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("STOP IMPSTART_AFBRUDT: kør --status og derefter samme trin igen; det, der er skrevet, skrives ikke to gange", file=sys.stderr)
        return 1
    except Exception as fejl:   # kun fejlens art og stedet i koden: beskeden kan rumme data
        sted = next((f"{Path(r.filename).name}:{r.lineno}" for r in reversed(traceback.extract_tb(fejl.__traceback__)) if Path(r.filename).parent in (HER, S, ims.HER)), "ukendt sted")
        print(f"STOP IMPSTART_UVENTET: {type(fejl).__name__} i {sted}. Kør --status, og derefter samme trin igen; sker det igen, så stop, og vis linjen", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
