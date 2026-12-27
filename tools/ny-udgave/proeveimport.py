#!/usr/bin/env python3
"""Prøveimport af en ældre udgave (flok-stamtavle) i en LOKAL kopi af databasen.  Kan ikke køre mod prod: målet er altid en lokal kopi.

  proeveimport.py --base <kopiens navn> --opsaetning <bogens private mappe>/opsaetning.json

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
  `opdeling` er til den fortløbende form og afvises, til kædens egne trin også kan den.  `par`, `ikke_par`, `erklaeringer` og `opdeling` kan udelades.

Der er intet modelkald: de gemte svar bindes til kildens nye id, og mangler ét, stopper kørslen.  Bygger på 7b's importstart.py (forbindelse, log og
kædekald), som ikke ændres.  Skærmen viser kun antal, koder og postnøgler.  Alt andet ligger i `kaede/` ved siden af opsætningen, som ingen model må læse.
"""
from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import io
import json
import os
import re
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]
sys.path[:0] = [str(REPO / "tools/7b-importstart"), str(REPO / ".claude/skills/daa-extract/scripts"), str(REPO / "tools/afgoerelsespakke")]

import build_claude_manifest as bcm  # noqa: E402
import claude_profil  # noqa: E402
import evidence_runner as er  # noqa: E402
import flok_profiler  # noqa: E402
import flok_s1  # noqa: E402
import genbind_svar  # noqa: E402
import haandark  # noqa: E402
import importstart as ims  # noqa: E402
import kort_ark  # noqa: E402
import krydstjek_placering as kt  # noqa: E402
import model_tilladelse  # noqa: E402
import run_evidence_claude  # noqa: E402
import run_import_chain as ric  # noqa: E402
import segment_flok  # noqa: E402
from afgoerelsespakke import SCHEMA_VERSION  # noqa: E402
from importstart import Stop, krav, laes, sha, skriv, skriv_json  # noqa: E402
from reimport_profile import load_profile  # noqa: E402

#: Databaseændringen for ældre årbøger: blokken og de kroppe, den er skrevet til.  Begge skrives af tools/klassisk-import-ddl/synk.py.
BLOK, BLOKFIL, FOER = "klassisk-import", REPO / "db-migrations.sql", REPO / "tools/klassisk-import-ddl/foer.sql"
ARTER = ("person_post", "slaegt_tekst")
S = ims.S


def intet_kald(_model, _rec):
    """Klienten laves for hver post, men bruges kun, når lageret mangler et svar.  Så stopper kørslen; intet bliver sendt."""
    def run(*_a, **_k):
        raise run_evidence_claude.KaldStop("PROEVE_SVAR_MANGLER_I_LAGERET")
    return run


class Proeve(ims.Importstart):
    leverandoerfil = model_tilladelse.LEVERANDOERFIL

    def __init__(self, base: str, opsaetning: Path):
        self.o, self.hjem = laes(opsaetning), opsaetning.resolve().parent
        self.bogfil = REPO / self.o["bog"]
        self.bog = flok_profiler.tjek_bog(laes(self.bogfil))
        super().__init__(f"lokal:{base}", None, self.hjem / "kaede")
        krav(not self.prod and self.lokalflag == ["--lokal-kopi"], "PROEVE_KUN_LOKALT", "målet skal være en lokal kopi")
        self.profiler = self.rod / "profiler"

    def uaendret(self, navn: str, afledt: Path, data: Any, laast: bool, hvad: str) -> bool:
        """Er grundlaget for den afledte fil det samme som sidst?  En rettelse må ikke blive overset: før trinnet er skrevet, bygges filen igen, og bagefter stopper det."""
        sti, nu = self.rod / f"grundlag-{navn}.txt", sha(json.dumps(data, ensure_ascii=False, sort_keys=True).encode("utf-8"))
        if sti.exists() and sti.read_text() == nu:
            return True
        krav(not (sti.exists() and laast), "PROEVE_OPSAETNING_AENDRET", f"{hvad} er ændret, efter at trinnet er skrevet i kopien; begynd på en ny kopi")
        afledt.unlink(missing_ok=True)   # først: afbrydes der efter summen, må den gamle fil ikke gælde for den nye opsætning
        skriv(sti, nu)
        return False

    def fil(self, navn: str) -> Path:
        return self.hjem / self.o[navn]

    # --- basen ---------------------------------------------------------------------------------------------------------------
    @staticmethod
    def blokken(sql: str, foer: str) -> tuple:
        """(blokkens tekst, {skema.navn: md5 af kroppen} for alle dens funktioner, {signatur: md5 før} for dem, der fandtes i forvejen)."""
        dele = re.findall(rf"^-- BEGIN {BLOK}\n.*?^-- END {BLOK}$", sql, re.M | re.S)
        gamle = dict(re.findall(r"^    \('((?:public|private)\.[^']+)','([0-9a-f]{32})'", foer, re.M))
        krav(len(dele) == 1 and gamle, "PROEVE_BLOK_ULAESELIG", f"blokken {BLOK} eller før-kontrollens summer kan ikke læses entydigt")
        fundne = re.findall(r"^CREATE OR REPLACE FUNCTION ((?:public|private)\.\w+)\(.*?\bAS (\$\w*\$)(.*?)\2", dele[0], re.M | re.S)
        kroppe = {navn: hashlib.md5(krop.encode("utf-8")).hexdigest() for navn, _, krop in fundne}
        krav(len(kroppe) == len(fundne) == len(re.findall(r"^CREATE (?:OR REPLACE )?FUNCTION ", dele[0], re.M)) and {f.split("(")[0] for f in gamle} < kroppe.keys(),
             "PROEVE_BLOK_ULAESELIG", "blokkens funktioner kan ikke læses entydigt")
        return dele[0] + "\n", kroppe, gamle

    def databaseaendring(self) -> None:
        """Har kopien ikke databaseændringen for ældre årbøger, lægges blokken klassisk-import i.  Hver funktion, den ændrer, skal være den, blokken er skrevet til.
        Er blokken allerede i kopien, skal alle dens funktioner være repoets."""
        blok, ventet, gamle = self.blokken(BLOKFIL.read_text(encoding="utf-8"), FOER.read_text(encoding="utf-8"))
        nye, sql, gemt = ventet.keys() - {f.split("(")[0] for f in gamle}, self.rod / "kroppe.sql", self.rod / "blok-sha.txt"
        krop = f"\\set ON_ERROR_STOP on\nBEGIN;\n{blok}COMMIT;\n".encode("utf-8")   # blokken har selv ingen transaktion
        skriv(sql, "SELECT json_object_agg(format('%I.%s',n.nspname,regexp_replace(p.oid::regprocedure::text,'^.*?([^.(]+\\()','\\1')),md5(p.prosrc)) "
                   "FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','private');\n")

        def kroppe(navn: str) -> tuple:
            nu, efter_navn = json.loads(self.psql(navn, sql)), {}
            for signatur, md5 in nu.items():
                efter_navn.setdefault(signatur.split("(")[0], []).append(md5)
            return nu, efter_navn, sorted(f for f, md5 in ventet.items() if efter_navn.get(f) != [md5])
        nu, navne, mangler = kroppe("kroppe")
        if nye & navne.keys():
            # Summen dækker også det, der ikke er funktioner, når programmet selv lagde blokken i.  Uden sum kom den med kopien fra prod.
            krav(not mangler and (not gemt.exists() or gemt.read_text() == sha(krop)), "PROEVE_ANDEN_BLOK", "kopien har databaseændringen, men ikke den, der ligger i repoet; brug en ny kopi")
            return
        afviger = [f for f, foer in gamle.items() if nu.get(f) != foer]
        krav(not afviger, "PROEVE_FUNKTION_AFVIGER", f"{len(afviger)} af {len(gamle)} funktioner er ikke dem, blokken er skrevet til: {', '.join(afviger)}")
        skriv(self.rod / "blok.sql", krop)
        skriv(gemt, sha(krop))   # før: afbrydes der bagefter, ved den næste kørsel, hvilken blok der ligger i kopien
        self.psql("blok", self.rod / "blok.sql")
        *_, mangler = kroppe("kroppe-efter")
        krav(not mangler, "PROEVE_BLOK_AFVIGER", f"efter blokken er {len(mangler)} funktioner ikke repoets: {', '.join(mangler[:20])}")
        print(f"OK databaseændringen {BLOK} er lagt i kopien; de {len(gamle)} ændrede og {len(nye)} nye funktioner er som ventet")

    def tilstand(self) -> dict:
        return json.loads(self.psql("tilstand", ims.HER / "tilstand.sql", noegle=self.bog["noegle"]))

    def apply_arg(self, manifest: Path, preview: str, tilbage: bool = False) -> list:
        """Alle trin får 15 minutter; 7b's udgave giver dem kun til vejen tilbage, og basens egen grænse er 2 minutter."""
        return super().apply_arg(manifest, preview, tilbage=True)

    def skriv_trin(self, trin: str, manifest: Path, preview: str) -> bool:
        """Som 7b's, uden spørgsmål og facit: målet er en kopi, og bogens tal kendes først efter denne prøve."""
        r = self.r(f"{trin}-skriv", *self.apply_arg(manifest, preview), "--apply", "--authorization", json.dumps(self.udsted(trin, manifest, preview)))
        krav(any(f'"{s}"' in r.stdout for s in ric.OK_STATUS), "PROEVE_DELTRIN", f"{trin} blev ikke afsluttet")
        print(f"OK {trin}: {self.operationer(manifest)}")
        return True

    @staticmethod
    def operationer(manifest: Path) -> str:
        antal: dict = {}
        for o in laes(manifest)["operations"]:
            antal[o["dependency_class"]] = antal.get(o["dependency_class"], 0) + 1
        return ", ".join(f"{k} {v}" for k, v in sorted(antal.items()))

    # --- kilden, profilerne og importen ----------------------------------------------------------------------------------------
    def opret(self) -> None:
        oprettet = (self.rod / "import-id.txt").exists()
        self.uaendret("opdeling", self.rod / "rettelser.json", self.o.get("opdeling") or {}, oprettet, "bogens opstilling")
        if oprettet:
            return
        b, kilder = self.bog, ["--verificeret", self.fil("verificeret"), *(["--indledning", self.fil("indledning")] if self.o.get("indledning") else []),
                               "--saml-orddeling", self.fil("saml_orddeling"), *self.formarg()]
        self.py("sidekort", "flok_profiler.py", "--bog", self.bogfil, "--kilde", 1, *kilder, "--ud-mappe", self.ny_mappe(self.rod / "sidekort"))
        kilde = self.psql("kilde", HER / "opret-kilde.sql", import_key=b["noegle"], titel=b["titel"], udgave=b["udgave"], aar=str(b["aar"]),
                          sidekort_fil=str(self.rod / "sidekort/sidekort.json")).split()[-1]
        self.psql("relationsprofil", HER / "opret-relationsprofil.sql", import_key=b["noegle"], profil=b["relationsprofil"], tekstform="raw", vielsesform="klassisk")
        self.py("profiler", "flok_profiler.py", "--bog", self.bogfil, "--kilde", kilde, *kilder, "--ud-mappe", self.ny_mappe(self.profiler))
        arg = laes(self.profiler / "argumenter.json")
        slots = [x for i, a in enumerate(arg) if a.endswith("-profil") for x in (a, arg[i + 1])]
        self.py("profilsaet", "prepare_import_chain.py", "--kun-profiler", *slots, "--ud-mappe", self.ny_mappe(self.rod / "profilsaet"))
        liste = self.rod / "profilsaet" / ric.IMPORT_PROFILER_FIL
        filer = {p["profile_id"]: p for p in map(laes, slots[1::2])}
        skriv_json(self.rod / "registrering.json", [{k: filer[r["profile_id"]][k] for k in ("source_id", "profile_id", "profile_version", "writer_config")} for r in laes(liste)])
        imp = self.psql("opret", HER / "opret-import.sql", noegle=b["noegle"], kilde=kilde, aktoer=self.env["DAA_REIMPORT_ACTOR_ID"],
                        liste_fil=str(liste), profiler_fil=str(self.rod / "registrering.json")).split()[-1]
        krav(ric.UUID_RE.fullmatch(imp), "PROEVE_OPRET", "basen svarede ikke med et import-id")
        skriv(self.rod / "kilde-id.txt", kilde)
        skriv(self.rod / "import-id.txt", imp + "\n")
        print(f"OK kilden, relationsprofilen, {len(filer)} profiler og importen er oprettet")

    def formarg(self) -> list:
        """Bogens opstilling til profilbyggeren, som skriver den videre i forberedelsens argumenter.  Rettelserne skal være en fil, for profilerne bærer dens sum."""
        o = self.o.get("opdeling") or {}
        if not o:
            return []
        krav(set(o) <= {"form", "rettelser"} and o.get("form"), "PROEVE_OPDELING", "opdeling skal have form og eventuelt rettelser")
        if o.get("rettelser"):
            skriv_json(self.rod / "rettelser.json", o["rettelser"])
        return ["--flok-form", o["form"], *(["--flok-rettelser", self.rod / "rettelser.json"] if o.get("rettelser") else [])]

    @property
    def kilde(self) -> int:
        return int((self.rod / "kilde-id.txt").read_text())

    # --- L1a: bogens poster ------------------------------------------------------------------------------------------------------
    @staticmethod
    def kaedefil(mappe: Path) -> Path:
        kaede = mappe / "kaede-koersel.json"
        if not kaede.exists():
            skriv(kaede, (mappe / "kaede.json").read_bytes())
        return kaede

    def l1a(self, mappe: Path, slut: tuple, *arg: Any) -> dict:
        kaede = self.kaedefil(mappe)
        while True:
            res = self.kaede("l1a", kaede, *arg)
            if res["status"] in slut:
                return res
            step = next((s for s in laes(kaede)["steps"] if s["navn"] == res.get("stoppet_ved")), None)
            krav(res["status"] == "venter_paa_autorisation" and step, "PROEVE_KAEDEN_STOPPET", self.kaedefejl(res))
            self.skriv_trin(step["navn"], mappe / step["manifest"], step["preview_sha256"])

    def kilder_ind(self) -> None:
        f1 = self.forbered("fase1", self.k1, *laes(self.profiler / "argumenter.json"), "--import-id", self.importid())["sha256"][ric.FASE1_GRUNDLAG]
        if not (self.rod / "fase2.json").exists():
            self.l1a(self.k1, ("venter_paa_manifest",), "--fase1-sha256", f1, "--stop-foer-s4")
            skriv(self.rod / "mentions.json", self.psql("mentions", REPO / "docs/runbooks/export-import-mentions.sql", import_id=self.importid()))
        self.forbered("fase2", self.k2, "--fra", self.k1, "--mentions", self.rod / "mentions.json", "--fase1-sha256", f1)
        self.l1a(self.k2, ("klar_til_s3",), "--fase1-sha256", f1, "--fase2-sha256", self.fsha()[1], "--stop-foer-s4")

    def manifester(self) -> dict:
        """{(klasse, observationsart): sti} for kædens S1- og S2-manifester."""
        return {(t["klasse"], laes(self.k2 / t["profil"])["writer_config"]["helpost_observation_kind"]): self.k2 / t["manifest"]
                for t in laes(self.k2 / "kaede.json")["steps"] if t["klasse"] in ("source_evidence", "clause_evidence")}

    def forslagsprofil(self, slut: str) -> Path:
        return self.profiler / f"{self.bog['navn']}-forslag-{slut}.json"

    def modelsvar(self, art: str) -> dict:
        """De gemte svar bundet til kildens id i basen.  Manifestet er nyt (kilden står i det), men intet kan blive sendt: klienten stopper ved første kald."""
        m, fra, liste, lev = self.manifester(), {k: self.hjem / v for k, v in self.o["model"][art].items()}, laes(self.fil("positivliste")), laes(self.leverandoerfil)
        gammelt, forslag = laes(fra["manifest"]), self.forslagsprofil("model" if art == "person_post" else "slaegtstekst")
        ud = {n: self.rod / f"s3-{art}-{n}.json" for n in ("input", "manifest", "svar")}
        ri = bcm.byg_input(laes(m["source_evidence", art]), laes(m["clause_evidence", art]), (self.profiler / "rendition.txt").read_bytes().decode("utf-8"),
                           source_id=self.kilde, persona_key_prefix=self.bog["personpraefiks"], liste=liste, leverandoerer=lev, kilde=gammelt["kilde"])
        manifest = bcm.byg_manifest(ri, profil=claude_profil.load_profile(self.bog["klausulprofil"]), forslagsprofil=laes(forslag), liste=liste, kilde=gammelt["kilde"],
                                    restore_identity=f"lokal-{self.base}", cli_version=gammelt["claude_cli_version"])
        lev["kilder"][gammelt["kilde"]]["koersel_godkendt"]["manifester"].append(manifest["manifest_sha256"])
        for sti, x in ((ud["input"], ri), (ud["manifest"], manifest), (self.rod / f"s3-{art}-leverandoerer.json", lev)):
            skriv_json(sti, x)
        lager = self.ny_mappe(self.rod / f"s3-{art}-lager")
        self.stille(genbind_svar.main, ["--fra-input", fra["input"], "--til-input", ud["input"], "--fra-cache", fra["lager"], "--til-cache", lager])
        self.stille(run_evidence_claude.main, ["--manifest", ud["manifest"], "--runner-input", ud["input"], "--positivliste", self.fil("positivliste"), "--forslagsprofil", forslag,
                                               "--cache-dir", lager, "--ud", ud["svar"], "--approved-sha256", manifest["manifest_sha256"]],
                    kald=intet_kald, cli_version=lambda: gammelt["claude_cli_version"], leverandoerfil=self.rod / f"s3-{art}-leverandoerer.json")
        print(f"OK {len(ri['records'])} gemte svar ({art}) er bundet til kilden; 0 modelkald")
        return {**ud, "profil": forslag}

    def haandsvar(self) -> dict:
        krav(self.fil("haand_svar").is_file(), "PROEVE_HAANDARK_MANGLER", "projektejeren skal udfylde håndarket og lægge svarfilen i bogens private mappe")
        m, forslag, ud = self.manifester(), self.forslagsprofil("haand"), {n: self.rod / f"s3-haand-{n}.json" for n in ("input", "manifest", "svar")}
        self.py("haandark", "haandark.py", "laes", "--s1", m["source_evidence", "person_post"], "--s2", m["clause_evidence", "person_post"], "--kildetekst", self.profiler / "rendition.txt",
                "--positivliste", self.fil("positivliste"), "--svar", self.fil("haand_svar"), "--forslagsprofil", forslag, "--ud-input", ud["input"], "--ud-manifest", ud["manifest"],
                "--ud-output", ud["svar"], "--persona-prefix", self.bog["personpraefiks"], "--restore-identity", f"lokal-{self.base}")
        return {**ud, "profil": forslag}

    @staticmethod
    def stille(f, arg: list, **kw: Any) -> None:
        """Et værktøjs main uden dets udskrift; kun fejlkoden kommer med videre."""
        ud, fejl = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(ud), contextlib.redirect_stderr(fejl):
            kode = f([str(a) for a in arg], **kw)
        krav(kode == 0, "PROEVE_DELTRIN", f"{f.__module__}: {' '.join(sorted(set(ims.KODER.findall(fejl.getvalue()))))}")

    def forslag(self) -> None:
        """S3: modellens gemte svar og de poster, et menneske har tastet."""
        dele = self.rod / "s3-dele.json"
        filer = [self.fil("positivliste"), *([self.fil("haand_svar")] if self.bog["poster_i_haanden"] else []), *(self.hjem / m[n] for m in self.o["model"].values() for n in ("input", "manifest"))]
        self.uaendret("s3", dele, {str(f): sha(f) if f.is_file() else None for f in filer}, (self.rod / "s3-frosset.json").exists(), "håndarkets svar eller modellens")
        if not dele.exists():
            svar = [*([self.haandsvar()] if self.bog["poster_i_haanden"] else []), *map(self.modelsvar, ARTER)]   # hånden først: mangler den, er intet andet spildt
            skriv_json(dele, [{k: str(v) for k, v in s.items()} for s in svar])
        svar = laes(dele)
        pakke = self.forbered("s3-frosset", self.rod / "s3-frossen", "--fra", self.k2, "--fase2-sha256", self.fsha()[1],
                              *(x for s in svar for x in ("--s3-output", s["svar"])))["package_sha256"]
        for i, s in enumerate(svar):
            ud, tal = self.rod / f"s3-manifest-{i}.json", self.rod / f"s3-manifest-{i}-tal.json"
            if not tal.exists():
                r = self.py(f"s3-byg-{i}", "build_import_proposal_manifest.py", "--runner-manifest", s["manifest"], "--runner-input", s["input"], "--profile", s["profil"],
                            "--pakke", self.rod / "s3-frossen/s3-pakke.json", "--out", ud, "--import-id", self.importid(), "--expect-package-sha256", pakke,
                            "--expect-runner-manifest-sha256", laes(s["manifest"])["manifest_sha256"])
                skriv(tal, r.stdout)
            self.anvend(f"s3-{i}", ud, laes(tal)["preview_sha256"])

    def s3_arg(self) -> list:
        return [x for i in range(len(laes(self.rod / "s3-dele.json"))) for x in ("--s3-manifest", self.rod / f"s3-manifest-{i}.json")] + [
            "--s3-pakke-sha256", laes(self.rod / "s3-frosset.json")["package_sha256"]]

    def par_arg(self) -> list:
        sti = self.rod / "krydstjek.json"
        return ["--krydstjek-afgoerelser", sti, "--krydstjek-afgoerelser-sha256", sha(sti)] if sti.exists() else []

    def krydstjek_svar(self, afgoerelser: list) -> None:
        """Krydstjekkets afgørelsesfil; svarene er bundet til placeringsprofilen."""
        profil = next(p for p in laes(self.k2 / "pakke.json")["profiles"] if p["profile_id"] == f"{self.bog['navn']}-placering")
        skriv_json(self.rod / "krydstjek.json", {"schema_version": SCHEMA_VERSION, "import_key": self.bog["noegle"], "runner_output": [], "profiles": [profil],
                                                 "afgoerelser": [{"art": "kort", "profile_id": profil["profile_id"], **a} for a in afgoerelser]})

    def erklaerede_par(self) -> None:
        """Forældre, bogen kun nævner i teksten.  Belægget er forælderens egen post."""
        par, ikke, sti = self.o.get("par") or [], self.o.get("ikke_par") or [], self.rod / "krydstjek.json"
        boern = [b for b, *_ in [*par, *ikke]]
        krav(len(boern) == len(set(boern)), "PROEVE_PAR_DOBBELT", "et barn står to gange i opsætningens par og ikke_par")
        self.uaendret("par", sti, {"par": par, "ikke_par": ikke} if ikke else par, (self.k2 / ric.KRYDSTJEK_BUNDET).exists(), "forældreparrene i opsætningen")
        if sti.exists() or not boern:
            return
        tekst = {o["source_record_key"]: o["verbatim_text"] for (k, _), f in self.manifester().items() if k == "source_evidence" for o in laes(f)["operations"]}
        ukendte = sorted({*boern, *(f for _, f, *_ in par)} - tekst.keys())
        krav(not ukendte, "PROEVE_PAR_UKENDT_POST", f"opsætningens par eller ikke_par nævner poster, bogen ikke har: {', '.join(ukendte[:20])}")
        if not par:
            return
        # Familietrinnet binder børnene til ét tekststykke i forælderens post.  Findes det ikke, opdages det ellers først, når placeringen er låst.
        stykker = {o["source_record_key"]: o["clauses"] for (k, _), f in self.manifester().items() if k == "clause_evidence" for o in laes(f)["operations"]}
        sted = {b: (rest[0] if rest else [0, len(tekst[f])]) for b, f, _, _, *rest in par}
        upraecise = [f"{b} hos {f}" for b, f, *_ in par if sum(c["char_from"] <= sted[b][0] < sted[b][1] <= c["char_to"] for c in stykker[f]) != 1]
        krav(not upraecise, "PROEVE_PAR_STED", f"stedet i forælderens post ligger ikke i netop ét tekststykke: {', '.join(upraecise[:20])}; skriv [fra, til] i opsætningen")
        self.krydstjek_svar([{"noegle": {"record_key": b, "klasse": "record_placement", "praedikat": kt.ERKLAERET}, "input_sha256": kt.erklaering_input_sha256(b, f, er.sha256_text(tekst[f])),
                              "valg": {"foraelder": f, "konfidens": konfidens, "klausuler": [sted[b]]}, "begrundelse": grund} for b, f, konfidens, grund, *_ in par])

    def ubesvarede_par(self) -> list:
        sti = self.rod / "krydstjek.json"
        svarede = {a["noegle"]["record_key"] for a in laes(sti)["afgoerelser"]} if sti.exists() else set()
        return sorted({b for b, _ in self.o.get("ikke_par") or []} - svarede)

    def afviste_par(self, afviger: list) -> None:
        """Svar på opsætningens `ikke_par`.  Svaret er bundet til afvigelsens sum, som først kendes, når krydstjekket har kørt."""
        sti, ikke, mangler = self.rod / "krydstjek.json", dict(self.o["ikke_par"]), self.ubesvarede_par()
        gemte = laes(sti)["afgoerelser"] if sti.exists() else []
        fundet = {b: [a["input_sha256"] for a in afviger if a["record_key"] == b] for b in mangler}
        skaeve = [b for b in mangler if len(fundet[b]) != 1]
        krav(not skaeve, "PROEVE_IKKE_PAR", f"krydstjekket har ikke netop én afvigelse for {', '.join(skaeve[:20])}; ret ikke_par i opsætningen")
        self.krydstjek_svar([*({n: v for n, v in a.items() if n not in ("art", "profile_id")} for a in gemte),
                             *({"noegle": {"record_key": b, "klasse": "record_placement"}, "input_sha256": fundet[b][0], "valg": "par_forkert", "begrundelse": ikke[b]} for b in mangler)])

    def placering(self) -> None:
        self.erklaerede_par()
        f1, f2 = self.fsha()
        arg = lambda: ("--fase1-sha256", f1, "--fase2-sha256", f2, *self.s3_arg(), *self.par_arg())  # noqa: E731
        if self.ubesvarede_par():
            # Kør kun til porten.  Uden afvigelser låser kæden svarene og går videre til at skrive, og så kunne opsætningen ikke længere rettes.
            res, bundet = self.kaede("l1a", self.kaedefil(self.k2), *arg()), self.k2 / ric.KRYDSTJEK_BUNDET
            krav(res["status"] in ("venter_paa_krydstjek", "venter_paa_autorisation"), "PROEVE_KAEDEN_STOPPET", self.kaedefejl(res))
            if res["status"] == "venter_paa_autorisation":
                foerste = next(s["navn"] for s in laes(self.k2 / "kaede.json")["steps"] if s["klasse"] in ("header_evidence", "record_placement"))
                krav(res["stoppet_ved"] == foerste, "PROEVE_KAEDEN_STOPPET", "kæden er længere end porten, men et ikke_par mangler svar; begynd på en ny kopi")
                bundet.unlink(missing_ok=True)   # der er intet skrevet efter porten endnu
            self.afviste_par(res.get("krydstjek", {}).get("afviger", []))
        r = self.l1a(self.k2, ("faerdig", "venter_paa_krydstjek"), *arg())
        krydstjek = r.get("krydstjek", {}).get("afviger", [])
        afviger = sorted({a["record_key"] for a in krydstjek})
        krav(r["status"] == "faerdig" and not afviger, "PROEVE_KRYDSTJEK", f"{len(afviger)} poster har en forælder, der ikke passer med bogens opstilling: {', '.join(afviger[:20])}")
        # Fra andet slægtled giver en manglende forælder et kort.  En linjes første led må godt stå uden, så et glemt par ses kun her.
        har = {b for b, *_ in self.o.get("par") or []}
        skrevne = [o for trin in laes(self.k2 / "kaede.json")["steps"] if trin["klasse"] == "record_placement" for o in laes(self.k2 / trin["manifest"])["operations"]]
        krav(skrevne, "PROEVE_INGEN_PLACERINGER", "kæden har ingen placeringer")
        foerste = sorted({o["source_record_key"] for o in skrevne if o["generation_local"] in (None, 1)} - har)
        print(f"OK første led uden forælder: {', '.join(foerste) or 'ingen'}")

    # --- L1b: personer, ægtefæller og familier ---------------------------------------------------------------------------------------
    def godkendelse_input(self) -> None:
        self.analyser()
        f1, f2 = self.fsha()
        self.py("godkendelse-input", "byg_godkendelse_input.py", "--kaede", self.k2 / "kaede-koersel.json", "--fase1-sha256", f1, "--fase2-sha256", f2, *self.par_arg(),
                "--afgoerelser", self.pakke, "--afgoerelser-sha256", sha(self.pakke), "--ud", self.rod / "godkendelse-input.json", *self.lokalflag)

    def rel_filer(self, navn: str) -> tuple:
        v1, v3, akt = self.rod / f"{navn}-v1.json", self.rod / f"{navn}-v3.json", self.env["DAA_REIMPORT_ACTOR_ID"]
        skriv(v1, self.psql(f"{navn}-v1", S / "relation_persona_input.sql", actor=akt, source_id=str(self.kilde)))
        skriv(v3, self.psql(f"{navn}-v3", S / "relation_v3_rows.sql", actor=akt, source=str(self.kilde)))
        return v1, v3

    def erklaeringer(self) -> "Path | None":
        """Samme person i to poster og andre svar fra opsætningen, og de vielser, hvis ægtefælle importen ikke kan navngive.  Skal med, før godkendelsen fryses."""
        sti, egne = self.rod / "erklaeringer.json", self.fil("erklaeringer") if self.o.get("erklaeringer") else None
        self.uaendret("erklaeringer", sti, laes(egne) if egne else [], (self.rod / "godkendt.txt").exists(), "erklæringerne")
        if not sti.exists():
            _, v3 = self.rel_filer("foer")
            skriv(self.rod / "vielser.json", self.psql("vielser", S / "vielsesnoegler.sql", import_id=self.importid()))
            r = self.py("vielser-uden-navn", "vielser_uden_navn.py", "--v3-input", v3, "--vielser", self.rod / "vielser.json", "--ud", sti,
                        *(["--erklaeringer", egne] if egne else []))
            print(f"OK vielser uden brugbart ægtefællenavn: {json.loads(r.stdout)['vielser_uden_navn']}")
        return sti if laes(sti) else None

    def ark_uden_erklaeringerne(self) -> bool:
        e = self.erklaeringer()
        viste = laes(kort_ark.kilde_mappe(self.runder()[-1], True) / "ark-kilder.json").get("erklaeringer") or []
        return sorted(map(kort_ark._kanonisk, laes(e) if e else [])) != sorted(map(kort_ark._kanonisk, viste))

    def besvar(self, ark: Path) -> None:
        """Her svarer et menneske; prøven med den opdigtede bog lægger sine egne svar."""

    def runder(self) -> list:
        """De hele ark: kvitteringen skrives sidst.  Arket kan ikke bygges et andet sted og flyttes, for dets kilder findes ud fra mappens navn."""
        return sorted(f.with_suffix("") for f in self.rod.glob("ark-[0-9][0-9].json"))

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

    def relationspersona(self) -> None:
        d, (v1, v3) = self.rod, self.rel_filer("rel")
        skriv_json(d / "relationsprofil.json", {"relation_profile": self.bog["relationsprofil"], "predicate_forms": {"relation.marriage": "v3"}, "text_form": "raw"})
        self.py("rel-udtraek", "relation_persona_extract_v3.py", "--input", v1, "--v3-input", v3, "--profile", d / "relationsprofil.json", "--out", d / "rel-udtraek.json")
        self.py("rel-manifest", "byg_relationspersona_manifest.py", "--udtraek", d / "rel-udtraek.json", "--profil", self.k2 / ric.RELATIONSPERSONA_PROFIL, "--pakke", self.k2 / "pakke.json",
                "--preview", self.k2 / "preview.json", "--v1-input", v1, "--import-id", self.importid(), "--ud", d / "relationspersona.json")

    def rygrad(self) -> None:
        if not self.pakke.exists():   # en tom pakke, til kæden har stillet de første kort
            prof = [load_profile(self.k2 / p) for p in (ric.RYGRAD_PROFIL, ric.RELATIONSPERSONA_PROFIL)]
            skriv_json(self.pakke, {"schema_version": SCHEMA_VERSION, "import_key": self.bog["noegle"], "runner_output": [], "afgoerelser": [],
                                    "profiles": sorted(({n: p[n] for n in ("profile_id", "profile_sha256")} for p in prof), key=lambda x: x["profile_id"])})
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
                nr = sorted(self.k2.glob("rygrad/k[0-9]*"))[-1]
                m = next(nr.glob(f"[0-9][0-9]-{ved}.json"))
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

    def forbindelser(self) -> None:
        """Bogens opdeling mod familierne i kopien, uden om kædens egne regler: har hvert barn den forælder, bogen siger, og følger børnene ægteskabsoverskrifterne?"""
        poster = segment_flok.segmenter(self.fil("verificeret").read_text(encoding="utf-8"), **(self.o.get("opdeling") or {}))["poster"]
        rk = {a: f"{n['linje']}-{n['nr_label']}" for a, n in flok_s1.noegler([p["adresse"] for p in poster], slaegtskode=self.bog["slaegtskode"]).items()}
        ventet = {rk[p["adresse"]]: rk[p["foraelder"]] for p in poster if p["foraelder"]} | {b: f for b, f, *_ in self.o.get("par") or []}
        for b, *_ in self.o.get("ikke_par") or []:
            ventet.pop(b, None)   # og barnet må da ikke stå i nogen familie
        overskrift = {rk[p["adresse"]]: p["aegteskab"] for p in poster}
        fundet: dict = {}
        for r in json.loads(self.psql("forbindelser", HER / "forbindelser.sql", noegle=self.bog["noegle"])):
            fundet.setdefault(r["barn"], []).append(r)
        forkerte = sorted(b for b in ventet.keys() | fundet.keys() if b not in ventet or len(fundet.get(b, [])) != 1 or ventet[b] not in fundet[b][0]["foraeldre"])
        krav(not forkerte, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet i kopien, men {len(forkerte)} børn har ikke netop den forælder, bogen siger: {', '.join(forkerte[:20])}")
        ene = sorted(b for b, (r,) in fundet.items() if len(r["foraeldre"]) < 2)
        grupper: dict = {}   # (forælder, overskrift) skal svare til én familie og omvendt
        for b, (r,) in fundet.items():
            if b not in ene:
                grupper.setdefault((ventet[b], overskrift.get(b)), {}).setdefault(r["familie"], []).append(b)
        delt = {b for g in grupper.values() if len(g) > 1 for x in g.values() for b in x}
        familier: dict = {}
        for g in grupper.values():
            for f, x in g.items():
                familier.setdefault(f, []).append(x)
        delt |= {b for g in familier.values() if len(g) > 1 for x in g for b in x}
        krav(not delt, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet i kopien, men {len(delt)} børn følger ikke bogens ægteskabsoverskrifter: {', '.join(sorted(delt)[:20])}")
        # Overskriften nævner moderen (»af første Ægteskab med Else Fiktiv«).  Efternavnet skal passe; fornavne staves forskelligt.
        sidste = lambda navn: "".join(c for c in navn.split()[-1].casefold() if c.isalpha()) if navn and navn.split() else ""  # noqa: E731
        med = {b: re.search(r"(?:med|m\.) (.+)", o) for b, o in overskrift.items() if o}
        krav(all(med.values()), "PROEVE_OVERSKRIFT_UKENDT", f"{sum(m is None for m in med.values())} ægteskabsoverskrifter nævner ingen ægtefælle")
        anden = sorted(b for b, m in med.items() if b not in ene and sidste(m[1]) not in {sidste(n) for n in fundet[b][0]["aegtefaeller"]})
        krav(not anden, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet i kopien, men {len(anden)} børn står hos en anden end den, overskriften nævner: {', '.join(anden[:20])}")
        print(f"OK ægteskabsoverskrifter: {len(med.keys() - set(ene))} af {len(med)} børn står hos den, overskriften nævner")
        print(f"OK forbindelser: {len(ventet)} børn har bogens forælder, og {len(ventet) - len(ene)} har også den anden; uden den anden: {', '.join(ene) or 'ingen'}")

    def koer_alt(self) -> dict:
        self.log.mkdir(parents=True, exist_ok=True, mode=0o700)
        ric._tjek_privat_mappe(self.rod)
        laas = open(self.rod / "laas", "w")   # holdes, til programmet slutter
        try:
            fcntl.flock(laas, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise Stop("PROEVE_KOERER_ALLEREDE", "programmet kører allerede på denne kopi") from None
        self.forbind()
        # Værktøjernes midlertidige filer kan rumme bogens tekst og basens navne; efter et hårdt stop skal de ligge her og ikke i systemets mappe.
        (self.rod / "tmp").mkdir(exist_ok=True, mode=0o700)
        self.env["TMPDIR"] = tempfile.tempdir = str(self.rod / "tmp")
        self.databaseaendring()
        faerdig = (self.tilstand()["import"] or {}).get("status") == "skrevet"   # så tager kæden ikke imod flere kørsler; vis kun tallene igen
        for trin in () if faerdig else (self.opret, self.kilder_ind, self.forslag, self.placering, self.rygrad):
            t0 = time.monotonic()
            trin()
            print(f"FÆRDIG {trin.__name__} ({round(time.monotonic() - t0)} s)", flush=True)
        t = self.tilstand()
        krav(t["import"]["status"] == "skrevet", "PROEVE_IKKE_SKREVET", f"importens status er {t['import']['status']}")
        # Dækningen godkender også en vielse uden ægtefælle, når udtrækket er tomt.  Derfor tælles der her: hver vielse, der ikke er erklæret uden navn, giver én person.
        poster = sum(len(laes(f)["operations"]) for (k, art), f in self.manifester().items() if (k, art) == ("source_evidence", "person_post"))
        vielser = sum(r["predicate"] == "relation.marriage" for r in laes(self.rod / "foer-v3.json")["rows"])
        uden = sum(e["praedikat"] == "aegteskab" for e in laes(self.rod / "erklaeringer.json"))
        tal = {"poster": poster, "vielser": vielser, "uden_navn": uden, "aegtefaeller": int(self.psql("aegtefaeller", HER / "aegtefaeller.sql", noegle=self.bog["noegle"]))}
        print(json.dumps({"status": "skrevet", **tal, "skrevet": {k.removeprefix("INSERT "): v for k, v in sorted(t["skriv"].items()) if k.startswith("INSERT ") and not k.startswith("INSERT private.")},
                          "kan_leve": t["importens_levende"], "synlige": t["importens_synlige"]}, ensure_ascii=False))
        krav(tal["aegtefaeller"] == vielser - uden and tal["aegtefaeller"] > 0, "PROEVE_AEGTEFAELLER_AFVIGER", "importen er skrevet i kopien, men antallet af ægtefæller passer ikke med "
             "vielserne, eller der er ingen.  Svar som »samme person« og »opret ikke« kan være grunden; ellers er det en fejl")
        self.forbindelser()
        return t


def main(argv: "list[str] | None" = None, klasse: type = Proeve) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--base", required=True, help="den lokale kopis navn; PGHOST er mappen med den lokale socket")
    p.add_argument("--opsaetning", required=True, type=Path)
    a = p.parse_args(argv)
    os.umask(0o077)
    try:
        klasse(a.base, a.opsaetning).koer_alt()
    except Stop as fejl:
        print(f"STOP {fejl}", file=sys.stderr)
        return {"PROEVE_KORT_VENTER": 3, "PROEVE_HAANDARK_MANGLER": 3, "PROEVE_AEGTEFAELLER_AFVIGER": 4, "PROEVE_FORAELDRE_AFVIGER": 4}.get(fejl.kode, 1)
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
