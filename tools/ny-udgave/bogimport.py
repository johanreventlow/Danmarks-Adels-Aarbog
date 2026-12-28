"""Det, prøveimporten (proeveimport.py) og den rigtige import (bogstart.py) af en ældre bog er fælles om: kæden fra kilder til familier, bogens egne
kontroller og de summer, facit sammenligner.  Hvem der må skrive hvad, og hvornår der spørges, står i de to klasser.

Bygger på 7b's importstart.py, som ikke må ændres, før 7b's fortrydelsesfrist er udløbet.  Programmet her bruger sin egen indlæsning af filen: 7b's
konstanter er byttet ud med fælder (`Bundet`), til en bog sætter sine egne, og 7b's program ser intet til det."""
from __future__ import annotations

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import re
import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace
from typing import Any

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]
sys.path[:0] = [str(HER), str(REPO / ".claude/skills/daa-extract/scripts"), str(REPO / "tools/afgoerelsespakke")]

import build_claude_manifest as bcm  # noqa: E402
import claude_profil  # noqa: E402
import evidence_runner as er  # noqa: E402
import flok_profiler  # noqa: E402
import flok_s1  # noqa: E402
import genbind_svar  # noqa: E402
import krydstjek_placering as kt  # noqa: E402
import lokal_kopi as lk  # noqa: E402
import model_tilladelse  # noqa: E402
import run_evidence_claude  # noqa: E402
import run_import_chain as ric  # noqa: E402
import segment_flok  # noqa: E402
from afgoerelsespakke import SCHEMA_VERSION  # noqa: E402
from reimport_profile import load_profile  # noqa: E402

#: 7b's konstanter, som kun gælder 7b.  test_bogstart_bundet.py holder øje med, at ingen bliver overset.
BUNDNE = ("NOEGLE", "GRUPPER", "ARTER", "SIDER", "UDEN_PERSON", "PROFIL_ARG", "RUNBOOK", "CODEX")
CA = REPO / "tools/sikkerhedskopi/supabase-ca.crt"


class Bundet:
    """Står i stedet for en af 7b's værdier, til bogen har sat sin egen.  Enhver brug stopper."""

    def __init__(self, navn: str):
        self.navn = navn

    def stop(self, *_a: Any) -> Any:
        raise ims.Stop("BOG_7B_VAERDI", f"{self.navn} er 7b's værdi og er ikke sat for bogen")

    __iter__ = __str__ = __format__ = __getitem__ = __contains__ = __len__ = __eq__ = __hash__ = stop


#: Det, 7b's program skriver på skærmen om 7b, og det, der gælder for en bog.  Alt andet, det skriver, er rigtigt for begge.
ORD = {"højst de to vagter": "højst projektejerens åbninger", "den passer med antallet af ændringssæt": "den er frisk", "kopiprøven": "prøveimporten",
       "Det, der bliver tilbage, står i runbookens §8.7": "Det, der bliver tilbage, står i README.md i docs/evidensbaseret-genimport/ny-udgave", "7b-importstart-": "bogstart-"}


def bogens_ord(tekst: Any) -> Any:
    for gammel, ny in ORD.items():
        tekst = tekst.replace(gammel, ny) if isinstance(tekst, str) else tekst
    return tekst


def _importstart() -> Any:
    spec = importlib.util.spec_from_file_location("importstart_til_boeger", REPO / "tools/7b-importstart/importstart.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    for n in BUNDNE:
        setattr(m, n, Bundet(n))
    syvb_miljoe, syvb_stop = m.supabase_miljoe, m.Stop.__init__
    m.print = lambda *a, **k: print(*map(bogens_ord, a), **k)
    m.Stop.__init__ = lambda self, kode, besked: syvb_stop(self, kode, bogens_ord(besked))
    m.tempfile = SimpleNamespace(TemporaryFile=tempfile.TemporaryFile, mkdtemp=lambda prefix: tempfile.mkdtemp(prefix=bogens_ord(prefix)))   # mappens navn vises
    # Serverens certifikat kontrolleres altid, uanset SUPABASE_SSLMODE.  R sætter ikke selv sslmode, så begge dele skal stå i miljøet.
    m.supabase_miljoe = lambda renviron: {**syvb_miljoe(renviron), "PGSSLMODE": "verify-full", "PGSSLROOTCERT": str(CA)}
    return m


ims = _importstart()
Stop, krav, laes, sha, skriv, skriv_json = ims.Stop, ims.krav, ims.laes, ims.sha, ims.skriv, ims.skriv_json

ARTER = ("person_post", "slaegt_tekst")
S = ims.S
RUNBOOK = "docs/evidensbaseret-genimport/ny-udgave/README.md"
#: Trinnene i den faste rækkefølge.  Kædetrinnene før `kandidater` hedder noget forskelligt fra bog til bog; dem kender kun facit.
GRUPPER = {"opret": (), "kilder": (), "laesning": (), "placering": (), "kandidater": (), "personer": ("godkendelse", "accept", "s5", "identitetsregel", "s7a", "koen"),
           "aegtefaeller": ("relationspersona", "aegtefaelle-navn", "aegtefaelle-accept", "tillaeg", "identitetsregel-aegtefaelle", "s6", "s7a-aegtefaelle"),
           "familier": ("samme-som", "s8-familie", "s8-medlemskab")}
#: Projektejerens ja til prod.  Som vagterne i run_import_chain.py; den står i bogstart.py og tæller ikke med i kodens sum.
PROD_VAGT = "PROD_SKRIVNING_TILLADT"


def gruppe(trin: str) -> str:
    """Den gruppe, et kædetrin hører til."""
    if trin.startswith("s3-"):
        return "laesning"
    if m := re.fullmatch(r"\d\d-(\w+)", trin):
        return "placering" if m[1] in ("header_evidence", "record_placement") else "kilder"
    return next((g for g, t in GRUPPER.items() if trin in t), "")


# --- kodens sum -----------------------------------------------------------------------------------------------------------------
def blok_tekst(sql: str, blok: str) -> list:
    """Blokkens tekst i db-migrations.sql, hver gang den findes; der skal være præcis én."""
    return re.findall(rf"^-- BEGIN {blok}\n.*?^-- END {blok}$", sql, re.M | re.S)


def kodefiler(bogfil: Path) -> list:
    """De filer, importen kan nå ved navn, begyndt i bogstart.py, bogfilen og dens profil.  Som 7b's, der ikke ser tools/ny-udgave."""
    ref = S.parent / "references"
    alle = {f for m in (S, ims.HER, HER, REPO / "tools/afgoerelsespakke", ref) for f in m.rglob("*")
            if f.is_file() and (f.suffix in (".py", ".R", ".sql", ".html", ".mjs", ".js", ".ts", ".md") or f.suffix == ".json" and m == ref) and not f.name.startswith("test_")
            and not any(d.startswith((".", "__")) for d in f.relative_to(m).parts[:-1])}
    # Listen over leverandører ændres af hver ny bog; bogens egen positivliste er bundet for sig.  Andre bøgers filer og facit hører ikke til koden.
    alle -= {model_tilladelse.LEVERANDOERFIL, *(ref / "udgaver").glob("*")}
    ud = ny = {HER / "bogstart.py", HER / "proeveimport.py", bogfil}
    while ny:
        ord_ = {o for f in ny for o in re.findall(r"[\w.-]+", f.read_text(encoding="utf-8"))}
        ny = {f for f in alle - ud if f.name in ord_ or (f.suffix in (".py", ".json") and f.stem in ord_)}
        ud = ud | ny
    return sorted(ud)


def kode_sha(bogfil: Path) -> str:
    """Summen af al kode, bogfilen, profilerne og databaseudkastet.  Vagtlinjerne regnes som False: projektejerens ja ændrer dem og intet andet."""
    filer = kodefiler(bogfil)
    filer += [f for f in (REPO / "packages/identity-candidates/src").rglob("*.ts") if "__tests__" not in f.parts] + [ric.KANDIDAT_SKRIVER]
    filer += [REPO / f"packages/core/src/{n}.ts" for n in ("matchUdgaver", "navnevarianter", "fields")]
    filer += [REPO / "docs/runbooks/export-import-mentions.sql", REPO / "tools/klassisk-import-ddl/foer.sql", CA]
    vagter = "|".join((*ims.VAGTER, PROD_VAGT)).encode()
    linjer = ["blok " + sha("\n".join(blok_tekst((REPO / "db-migrations.sql").read_text(encoding="utf-8"), "klassisk-import")).encode())]
    for f in sorted({f.resolve() for f in filer}):
        data = re.sub(rb"(?m)^(%s) = True$" % vagter, rb"\1 = False", f.read_bytes())
        linjer.append(f"{f.relative_to(REPO) if f.is_relative_to(REPO) else f.name} {sha(data)}")
    return sha("\n".join(linjer).encode())


# --- den private mappes summer ---------------------------------------------------------------------------------------------------
SALT = "salt.txt"
KAN_LEVE = "kan-leve.json"
#: Private filer, projektejeren har godkendt: dødslistens linjer og de tekster, hvor et navn må stå.
DOEDSLISTE, NAVNETRAEF = "doedsliste-godkendt.txt", "navnetraef-godkendt.json"


def salt_sha(salt: str, data: "bytes | Path") -> str:
    """Summer i facit er offentlige.  En sum over få postnøgler eller en kendt bogs tekst kan gættes; saltet ligger kun i den private mappe."""
    return sha(f"{salt}\n".encode() + (data.read_bytes() if isinstance(data, Path) else data))


def fil_summer(salt: str, stier: dict) -> dict:
    """{navn: saltet sum}.  Et lager af modelsvar bliver til én sum: filernes navne er usaltede summer af posterne, og antallet røber, hvor mange der er holdt ude."""
    ud, lagre = {}, {}
    for n, f in sorted(stier.items()):
        if m := re.fullmatch(r"(model/[^/]+/lager)/(.+)", n):
            lagre.setdefault(m[1], []).append(f"{m[2]} {sha(f)}")
        else:
            ud[n] = salt_sha(salt, f)
    return ud | {n: linjesum(salt, sorted(x)) for n, x in lagre.items()}


def listesum(salt: str, raekker: list) -> dict:
    """En liste med postnøgler i facit: kun antal og sum.  Bogen og reglerne er offentlige, så både en post i listen og én, der mangler, kunne pege på en, der kan leve.
    Listerne selv ligger i prøvens kædemappe (ikke-par.json og erklaeringer.json)."""
    return {"antal": len(raekker), "sum": linjesum(salt, [json.dumps(x) for x in raekker])}


def afvigelse_paa_tvaers(a: dict) -> list:
    """[barn, forælder, forskel, sum] for en afvigelse i krydstjekket, ens i prøven og i prod.  Et tekststykkes occurrence_id er nyt i hver base, så det
    indgår ikke; stykket er bundet til den (første) forælders post, tegnene og henvisningen.  Barnets placering og en eventuel anden forælder er ikke med her:
    de følger af kilderne og koden, som facit binder for sig."""
    s = a["input_sha256"]
    if a.get("klausul") is not None:
        s = sha(json.dumps([a["par_kilde"], [{k: v for k, v in x.items() if k != "occurrence_id"} for x in a["klausul"]]], sort_keys=True, ensure_ascii=False).encode())
    return [a["record_key"], a.get("foraelder"), a.get("forskel"), s]


def kan_leve_fil(salt: str, poster: list) -> dict:
    """Listen over dem, der kan leve, og dens sum.  Listen bliver i den private mappe; facit har kun summen, for også antallet siger noget."""
    return {"poster": sorted(poster), "sum": salt_sha(salt, "\n".join(sorted(poster)).encode())}


def linjesum(salt: str, linjer: list) -> str:
    return salt_sha(salt, "".join(f"{x}\n" for x in linjer).encode())


def talsummer(salt: str, tal: dict) -> dict:
    """Et trins antal pr. slags som saltede summer.  Forskellen mellem to trins tal er antallet af poster fra håndarket, altså dem, der kan leve; prøven
    har tallene i sin private måling.  Slagsen er med i summen, så to ens antal af hver sin slags ikke kan ses."""
    return {k: salt_sha(salt, f"{k}={v}".encode()) for k, v in sorted(tal.items()) if v}


def sprungsummer(salt: str, sprunget: dict) -> dict:
    """Det, hvert trin har sprunget over, med antal og grunde, som én saltet sum pr. trin."""
    return {n: salt_sha(salt, json.dumps(x, sort_keys=True).encode()) for n, x in sorted(sprunget.items())}


def traefsummer(salt: str, fund: list) -> list:
    """Hvert navnetræf for sig, bundet til posten, tekstens art og tekstens sum."""
    return sorted(salt_sha(salt, json.dumps(x, sort_keys=True).encode()) for x in fund)


FACIT_SKEMA = "bog-facit-3"


def facit_sti(bogfil: Path) -> Path:
    return bogfil.with_name(f"{bogfil.stem}-facit.json")


def intet_kald(_model, _rec):
    """Klienten laves for hver post, men bruges kun, når lageret mangler et svar.  Så stopper kørslen; intet bliver sendt."""
    def run(*_a, **_k):
        raise run_evidence_claude.KaldStop("PROEVE_SVAR_MANGLER_I_LAGERET")
    return run


#: Ord foran navnet, som to forskellige hustruer kan have fælles.
_IKKE_FORNAVN = frozenset("af de den der til v van von zu fru frk frøken jomfru komtesse comtesse grevinde baronesse friherreinde prinsesse enke".split())


def efternavn(navn: "str | None") -> str:
    return "".join(c for c in navn.split()[-1].casefold() if c.isalpha()) if navn and navn.split() else ""


def samme_navn(a: "str | None", b: "str | None") -> bool:
    """Samme efternavn, og det ene navns fornavne findes alle i det andet.  Uden fornavn er svaret nej: to af slægten kan have samme efternavn."""
    x, y = ({o for o in re.findall(r"[^\W\d_]+", " ".join((n or "").split()[:-1]).casefold()) if o not in _IKKE_FORNAVN} for n in (a, b))
    return bool(efternavn(a)) and efternavn(a) == efternavn(b) and bool(x and y) and (x <= y or y <= x)


class Bogimport(ims.Importstart):
    leverandoerfil = model_tilladelse.LEVERANDOERFIL
    profil_arg = None   #: 7b's faste profilliste; bogens profiler dannes af bogfilen

    def __init__(self, maal: str, bogfil: Path, facit: "dict | None", privat: Path):
        self.bogfil, self.bog = bogfil, flok_profiler.tjek_bog(laes(bogfil))
        super().__init__(maal, facit, privat)
        self.profiler = self.rod / "profiler"
        self.basenavn = "prod" if self.prod else f"lokal-{self.base}"
        krav(isinstance(ims.NOEGLE, Bundet) or ims.NOEGLE == self.bog["noegle"], "BOG_FLERE_BOEGER", "én kørsel kan kun arbejde med én bog")
        ims.NOEGLE, ims.GRUPPER, ims.RUNBOOK = self.bog["noegle"], GRUPPER, RUNBOOK

    # --- basen ---------------------------------------------------------------------------------------------------------------------
    def forbind(self, tilbage: bool = False) -> None:
        super().forbind(tilbage)
        # Værktøjernes midlertidige filer kan rumme bogens tekst og basens navne; efter et hårdt stop skal de ligge her og ikke i systemets mappe.
        (self.rod / "tmp").mkdir(exist_ok=True, mode=0o700)
        self.env["TMPDIR"] = tempfile.tempdir = str(self.rod / "tmp")

    def psql(self, navn: str, fil: Path, **var: str) -> str:
        """Som 7b's, men med 15 minutters tidsgrænse; basens egen er 2."""
        argv = ["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose"]
        for k, v in var.items():
            argv += ["-v", f"{k}={v}"]
        return self.koer(navn, [*argv, *([] if self.prod else ["-f", lk.VAGT]), "-c", f"SET statement_timeout = '{ims.TIDSGRAENSE_MIN}min'", "-f", fil]).stdout

    @property
    def rygrad_id(self) -> str:
        return f"{self.bog['navn']}-rygrad"

    def tilstand(self) -> dict:
        return json.loads(self.psql("tilstand", HER / "tilstand.sql", noegle=self.bog["noegle"], rygrad=self.rygrad_id))

    def funktioner_sha(self) -> str:
        """Summen af alle funktioner i public og private.  Listen ligger i loggen, så en forskel kan findes."""
        return sha(json.dumps(json.loads(self.psql("funktioner", HER / "funktioner.sql")), sort_keys=True).encode())

    def kaede(self, navn: str, kaede: Path, *arg: Any) -> dict:
        """Som 7b's.  Det, kæden melder, at et trin ikke skriver, gemmes: tal og faste grunde fra den seneste gang, trinnet blev bygget."""
        res, sti = super().kaede(navn, kaede, *arg), self.rod / "sprunget.json"
        if res.get("stoppet_ved") == "identitetsregel" and self.personer_skrevet():
            # De to identitetstrin har samme udvælger.  Begynder kæden forfra efter tillægget, tager det første ægtefællerne; de hører til næste gruppe og har deres egne tal.
            m = next(self.nyeste_koersel().glob("[0-9][0-9]-identitetsregel.json"))
            res["stoppet_ved"] = res["trin"][-1]["navn"] = "identitetsregel-aegtefaelle"
            for mappe in self.k2.glob("rygrad/k[0-9]*"):   # også prøvemappen k<n>-proeve: 7b's rygrad henter manifestet dér
                skriv(mappe / f"{m.stem}-aegtefaelle.json", m.read_bytes())
        gemt = self.sprunget()
        for t in res.get("trin") or []:   # et trin, der er skrevet, melder ikke længere det hele; kun det, kæden venter ved, er bygget nu
            gemt[t["navn"]] = {**(gemt.get(t["navn"], {}) if t["navn"] != res.get("stoppet_ved") else {}), **{k: t[k] for k in ("udeladt", "sprunget_over") if t.get(k)}}
        skriv_json(sti, {k: v for k, v in gemt.items() if v})
        return res

    def nyeste_koersel(self) -> Path:
        """Mappen med de frosne manifester fra den nyeste kørsel: k10 kommer efter k9, og prøvemapperne (k<n>-proeve) tæller ikke med."""
        return max((d for d in self.k2.glob("rygrad/k*") if re.fullmatch(r"k\d+", d.name)), key=lambda d: int(d.name[1:]))

    def sprunget(self) -> dict:
        sti = self.rod / "sprunget.json"
        return laes(sti) if sti.exists() else {}

    def udsted(self, trin: str, manifest: Path, preview: str) -> dict:
        ud = self.log / f"autorisation-{trin}.json"
        self.r(f"autoriser-{trin}", HER / "autoriser.R", "--manifest", manifest, "--manifest-sha256", sha(manifest), "--preview-sha256", preview,
               "--forventet-maal", json.dumps(self.maal), "--ud", ud)
        return laes(ud)

    def doedsliste(self, trin: str) -> list:
        """De sorterede linjer (trin, persona_key, grundlagets sum) for dem, `trin` (s5 eller s6) opretter som døde uden en sikker dødsdato."""
        r = json.loads(self.psql(f"doedsliste-{trin}", HER / "doedsliste.sql", noegle=self.bog["noegle"], rygrad=self.rygrad_id, trin=trin))
        skriv_json(self.rod / f"doedsliste-{trin}.json", sorted(r, key=lambda x: x["persona_key"]))   # med årstal og regel, til gennemsynet
        return sorted(f"{trin}\t{x['persona_key']}\t{x['sha256']}" for x in r)

    def navnetraef(self, antal: int) -> list:
        """Teksterne i importen, der kan nævne en, der kan leve: [{post, art, tekst_sha256}]."""
        r = json.loads(self.psql("udelukkede-navne", HER / "udelukkede-navne.sql", import_key=self.bog["noegle"], antal=str(antal), liste="ja"))
        return sorted(r["fund"], key=lambda x: json.dumps(x, sort_keys=True))

    def synlighed(self, antal: int) -> None:
        """Kan en gæst eller et almindeligt medlem se noget om dem, der kan leve?"""
        krav(ric.UUID_RE.fullmatch(str(self.o.get("medlem") or "")), "BOG_MEDLEM_MANGLER", "opsætningen mangler `medlem`: id'et på testkontoen uden særlige rettigheder")
        self.psql("udelukkede-synlighed", HER / "udelukkede-synlighed.sql", import_key=self.bog["noegle"], antal=str(antal), medlem=self.o["medlem"])

    def optaelling(self) -> dict:
        """Bogens tal mod det, importen har skrevet.  Dækningen godkender også en vielse uden ægtefælle, når udtrækket er tomt; derfor skal hver vielse
        her være en oprettet ægtefælle, en person, der fandtes i forvejen, eller en vielse, der er svaret »opret ikke«."""
        poster = sum(len(laes(f)["operations"]) for (k, art), f in self.manifester().items() if (k, art) == ("source_evidence", "person_post"))
        vielser = sum(r["predicate"] == "relation.marriage" for r in laes(self.rod / "foer-v3.json")["rows"])
        uden = sum(e["praedikat"] == "aegteskab" for e in laes(self.rod / "erklaeringer.json"))
        return {"poster": poster, "vielser": vielser, "uden_navn": uden, **json.loads(self.psql("optaelling", HER / "optaelling.sql", noegle=self.bog["noegle"]))}

    @staticmethod
    def tjek_optaelling(tal: dict) -> None:
        krav(tal["aegtefaeller"] == tal["vielser"] - sum(tal["ikke_oprettet"].values()) - tal["kendt_person"] - tal["samme_i_bogen"] and tal["aegtefaeller"] > 0,
             "PROEVE_AEGTEFAELLER_AFVIGER", "importen er skrevet, men antallet af ægtefæller passer ikke med vielserne, eller der er ingen")
        krav(tal["poster"] == sum(tal[f"poster_{n}"] for n in ("oprettet", "kendt_person", "samme_i_bogen", "ikke_oprettet")), "BOG_POST_SPRUNGET",
             "importen er skrevet, men en af bogens poster er hverken blevet til en person eller besvaret")

    def uden_navn(self) -> list:
        """[[postnøgle, grund]] for vielserne uden brugbart navn.  Vielsens egen nøgle er bundet til importens id og kan ikke sammenlignes."""
        vielser = laes(self.rod / "vielser.json")
        post = {vielser[r["interpretation_key"]]: r["record_key"] for r in laes(self.rod / "foer-v3.json")["rows"] if r["interpretation_key"] in vielser}
        return sorted([post.get(e["record_key"], "ukendt"), e["valg"]] for e in laes(self.rod / "erklaeringer.json") if e["praedikat"] == "aegteskab")

    def registrer(self) -> None:
        """Kilden, relationsprofilen, profilerne og importen.  Hver sin transaktion, og hver kan køres igen: findes rækken med samme indhold, gås der videre;
        ellers stopper scriptet."""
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

    def tom_pakke(self) -> None:
        """En pakke uden svar, til kæden har stillet de første kort."""
        if self.pakke.exists():
            return
        prof = [load_profile(self.k2 / p) for p in (ric.RYGRAD_PROFIL, ric.RELATIONSPERSONA_PROFIL)]
        skriv_json(self.pakke, {"schema_version": SCHEMA_VERSION, "import_key": self.bog["noegle"], "runner_output": [], "afgoerelser": [],
                                "profiles": sorted(({n: p[n] for n in ("profile_id", "profile_sha256")} for p in prof), key=lambda x: x["profile_id"])})

    # --- bogens private filer --------------------------------------------------------------------------------------------------------
    def modelfil(self, art: str, navn: str) -> Path:
        return self.hjem / self.o["model"][art][navn]

    def runder(self) -> list:
        """De hele ark: kvitteringen skrives sidst.  Arket kan ikke bygges et andet sted og flyttes, for dets kilder findes ud fra mappens navn."""
        return sorted(f.with_suffix("") for f in self.rod.glob("ark-[0-9][0-9].json"))

    def kildestier(self) -> dict:
        """{navn i den private mappe: fil} for alt, importen læser: opsætningen, kilderne, modellens svar, håndens svar, kortsvarene og godkendelserne."""
        ud = {"opsaetning.json": self.opsaetning}
        ud |= {n: self.fil(n) for n in ("verificeret", "indledning", "saml_orddeling", "positivliste", "haand_svar", "erklaeringer") if self.o.get(n)}
        for art in self.o["model"]:
            ud |= {f"model/{art}/{n}": self.modelfil(art, n) for n in ("input", "manifest")}
            lager = self.modelfil(art, "lager")
            ud |= {f"model/{art}/lager/{f.relative_to(lager).as_posix()}": f for f in lager.rglob("*") if f.is_file()}
        ud |= {f"kort/{a.name}/{n}": a / n for a in self.runder() if (a / "svar.json").is_file() for n in ("ark.json", "svar.json")}
        return ud | {n: self.hjem / n for n in (DOEDSLISTE, NAVNETRAEF)}

    def grunddata(self, navn: str) -> Any:
        """Det i opsætningen og de private filer, et trin bygger på, og som `uaendret` holder øje med."""
        if navn == "opdeling":
            return self.o.get("opdeling") or {}
        if navn == "par":
            par, ikke = self.o.get("par") or [], self.o.get("ikke_par") or []
            return {"par": par, "ikke_par": ikke} if ikke else par
        if navn == "erklaeringer":
            return laes(self.fil("erklaeringer")) if self.o.get("erklaeringer") else []
        filer = [self.fil("positivliste"), *([self.fil("haand_svar")] if self.bog["poster_i_haanden"] else []), *(self.modelfil(a, n) for a in self.o["model"] for n in ("input", "manifest"))]
        return {str(f): sha(f) if f.is_file() else None for f in filer}

    def aendret_siden(self) -> list:
        """De grundlag, der ikke længere er dem, trinnene blev skrevet med."""
        nu = {n: sha(json.dumps(self.grunddata(n), ensure_ascii=False, sort_keys=True).encode("utf-8")) for n in ("opdeling", "s3", "par", "erklaeringer")}
        return [n for n, s in nu.items() if not (f := self.rod / f"grundlag-{n}.txt").exists() or f.read_text() != s]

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

    def apply_arg(self, manifest: Path, preview: str, tilbage: bool = False) -> list:
        """Alle trin får 15 minutter; 7b's udgave giver dem kun til vejen tilbage, og basens egen grænse er 2 minutter."""
        return super().apply_arg(manifest, preview, tilbage=True)

    @property
    def kilde(self) -> int:
        return int((self.rod / "kilde-id.txt").read_text())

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
        m, fra, liste, lev = self.manifester(), {k: self.modelfil(art, k) for k in ("input", "manifest", "lager")}, laes(self.fil("positivliste")), laes(self.leverandoerfil)
        gammelt, forslag = laes(fra["manifest"]), self.forslagsprofil("model" if art == "person_post" else "slaegtstekst")
        ud = {n: self.rod / f"s3-{art}-{n}.json" for n in ("input", "manifest", "svar")}
        ri = bcm.byg_input(laes(m["source_evidence", art]), laes(m["clause_evidence", art]), (self.profiler / "rendition.txt").read_bytes().decode("utf-8"),
                           source_id=self.kilde, persona_key_prefix=self.bog["personpraefiks"], liste=liste, leverandoerer=lev, kilde=gammelt["kilde"])
        manifest = bcm.byg_manifest(ri, profil=claude_profil.load_profile(self.bog["klausulprofil"]), forslagsprofil=laes(forslag), liste=liste, kilde=gammelt["kilde"],
                                    restore_identity=self.basenavn, cli_version=gammelt["claude_cli_version"])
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
                "--ud-output", ud["svar"], "--persona-prefix", self.bog["personpraefiks"], "--restore-identity", self.basenavn)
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
        self.uaendret("s3", dele, self.grunddata("s3"), (self.rod / "s3-frosset.json").exists(), "håndarkets svar eller modellens")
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
        self.uaendret("par", sti, self.grunddata("par"), (self.k2 / ric.KRYDSTJEK_BUNDET).exists(), "forældreparrene i opsætningen")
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
        svar = sorted((afvigelse_paa_tvaers(a) for a in afviger if a["record_key"] in mangler), key=str)
        self.ikke_par(svar)
        skriv_json(self.rod / "ikke-par.json", svar)
        self.krydstjek_svar([*({n: v for n, v in a.items() if n not in ("art", "profile_id")} for a in gemte),
                             *({"noegle": {"record_key": b, "klasse": "record_placement"}, "input_sha256": fundet[b][0], "valg": "par_forkert", "begrundelse": ikke[b]} for b in mangler)])

    def ikke_par(self, svar: list) -> None:
        """[[barn, forælder, forskel, sum]]: de afvigelser, der om lidt svares på.  Bogstart sammenligner med facit."""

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
        self.uaendret("erklaeringer", sti, self.grunddata("erklaeringer"), (self.rod / "godkendt.txt").exists(), "erklæringerne")
        if not sti.exists():
            _, v3 = self.rel_filer("foer")
            skriv(self.rod / "vielser.json", self.psql("vielser", S / "vielsesnoegler.sql", import_id=self.importid()))
            r = self.py("vielser-uden-navn", "vielser_uden_navn.py", "--v3-input", v3, "--vielser", self.rod / "vielser.json", "--ud", sti,
                        *(["--erklaeringer", egne] if egne else []))
            print(f"OK vielser uden brugbart ægtefællenavn: {json.loads(r.stdout)['vielser_uden_navn']}")
        return sti if laes(sti) else None

    def relationspersona(self) -> None:
        d, (v1, v3) = self.rod, self.rel_filer("rel")
        skriv_json(d / "relationsprofil.json", {"relation_profile": self.bog["relationsprofil"], "predicate_forms": {"relation.marriage": "v3"}, "text_form": "raw"})
        self.py("rel-udtraek", "relation_persona_extract_v3.py", "--input", v1, "--v3-input", v3, "--profile", d / "relationsprofil.json", "--out", d / "rel-udtraek.json")
        self.py("rel-manifest", "byg_relationspersona_manifest.py", "--udtraek", d / "rel-udtraek.json", "--profil", self.k2 / ric.RELATIONSPERSONA_PROFIL, "--pakke", self.k2 / "pakke.json",
                "--preview", self.k2 / "preview.json", "--v1-input", v1, "--import-id", self.importid(), "--ud", d / "relationspersona.json")

    def forbindelser(self) -> dict:
        """Bogens opdeling mod familierne i kopien, uden om kædens egne regler: har hvert barn den forælder, bogen siger, og følger børnene ægteskabsoverskrifterne?"""
        poster = segment_flok.segmenter(self.fil("verificeret").read_text(encoding="utf-8"), **(self.o.get("opdeling") or {}))["poster"]
        rk = {a: f"{n['linje']}-{n['nr_label']}" for a, n in flok_s1.noegler([p["adresse"] for p in poster], slaegtskode=self.bog["slaegtskode"]).items()}
        ventet = {rk[p["adresse"]]: rk[p["foraelder"]] for p in poster if p["foraelder"]} | {b: f for b, f, *_ in self.o.get("par") or []}
        afvist, kun = {b for b, *_ in self.o.get("ikke_par") or []}, set(self.o.get("kun_henvisning") or [])
        ukendt = sorted(kun - (afvist & ventet.keys()))
        krav(not ukendt, "PROEVE_KUN_HENVISNING", f"kun_henvisning nævner børn, der ikke står i ikke_par eller ikke har en forælder i bogens opstilling: {', '.join(ukendt[:20])}")
        for b in afvist - kun:
            ventet.pop(b, None)   # og barnet må da ikke stå i nogen familie
        overskrift = {rk[p["adresse"]]: p["aegteskab"] for p in poster}
        fundet: dict = {}
        for r in json.loads(self.psql("forbindelser", HER / "forbindelser.sql", noegle=self.bog["noegle"])):
            fundet.setdefault(r["barn"], []).append(r)
        forkerte = sorted(b for b in ventet.keys() | fundet.keys() if b not in ventet or len(fundet.get(b, [])) != 1 or ventet[b] not in fundet[b][0]["foraeldre"])
        krav(not forkerte, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet, men {len(forkerte)} børn har ikke netop den forælder, bogen siger: {', '.join(forkerte[:20])}")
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
        krav(not delt, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet, men {len(delt)} børn følger ikke bogens ægteskabsoverskrifter: {', '.join(sorted(delt)[:20])}")
        # Overskriften nævner moderen (»af første Ægteskab med Else Fiktiv«).  Efternavnet skal passe; fornavne staves forskelligt.
        # Et afvist barn står ikke i nogen familie (kontrolleret ovenfor) og har derfor ingen at sammenligne med.  Alle andre med en overskrift skal stå i en.
        uden = sorted(b for b, o in overskrift.items() if o and b not in fundet and b not in afvist - kun)
        krav(not uden, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet, men {len(uden)} børn under en ægteskabsoverskrift står ikke i nogen familie: {', '.join(uden[:20])}")
        med = {b: re.search(r"(?:med|m\.) (.+)", o) for b, o in overskrift.items() if o and b in fundet}
        krav(all(med.values()), "PROEVE_OVERSKRIFT_UKENDT", f"{sum(m is None for m in med.values())} ægteskabsoverskrifter nævner ingen ægtefælle")
        # Er den anden forælder også af slægten, har den sin egen post, og navnet står dér.  To hustruer kan da have samme efternavn, så et fornavn skal også passe.
        def passer(b: str, navn: str) -> bool:
            poster_ = (n for rk_, n in fundet[b][0]["postnavne"].items() if rk_ != ventet[b])
            return efternavn(navn) in {efternavn(n) for n in fundet[b][0]["aegtefaeller"]} or any(samme_navn(navn, n) for n in poster_)

        anden = sorted(b for b, m in med.items() if b not in ene and not passer(b, m[1]))
        krav(not anden, "PROEVE_FORAELDRE_AFVIGER", f"importen er skrevet, men {len(anden)} børn står hos en anden end den, overskriften nævner: {', '.join(anden[:20])}")
        print(f"OK ægteskabsoverskrifter: {len(med.keys() - set(ene))} af {len(med)} børn står hos den, overskriften nævner")
        print(f"OK forbindelser: {len(ventet)} børn har bogens forælder, og {len(ventet) - len(ene)} har også den anden; uden den anden: {', '.join(ene) or 'ingen'}")
        return {"boern_med_en_foraelder": len(ene), "boern_med_foraelder": len(fundet)}
