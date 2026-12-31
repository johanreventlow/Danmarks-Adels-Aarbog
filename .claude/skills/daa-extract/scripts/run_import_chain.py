#!/usr/bin/env python3
"""Generel kædedriver for en import (trin 7b L1a, Task 11, designvalg 11; rettelsesrunde 1).

En import er en kæde af manifester, ét pr. skriverprofil, som køres i rækkefølgen S0, S1, S2, S2b, S4-header,
S4-placement under samme import. En klasse kan have flere trin (S0 har et pr. slægt, S1 og S2 et pr. observationsart).
Driveren kører trinnene i kædefilens rækkefølge og stopper ved første trin, der fejler eller venter.
Kædeskemaet kræver de seks klasser. Kædefilen angiver trinnene og deres profiler.

Kædefilen (``import-chain-v2``)::

    {"schema_version": "import-chain-v2",
     "import_id": "<uuid>",
     "pakke": "<sti til afgørelsespakken>",
     "steps": [{"navn": "S0-a", "klasse": "structure_create",
                "profil": "<sti til profilfilen>", "manifest": "<sti til manifestet>",
                "preview_sha256": "<hex64>",            # udfyldes, når manifestet er bygget
                "authorization": {"id": "<uuid>"}},     # udfyldes, når et menneske har autoriseret trinnet
               …]}

Stierne er relative til kædefilen. ``preview_sha256`` og ``authorization`` er valgfri: et trin uden dem venter.
For L1a køres kæden først med ``--stop-foer-s4``. Efter S2b returnerer den ``klar_til_s3``;
den status har exit 0 ligesom ``faerdig``. Når fase 1 har registreret S3-profiler, kræver S4 under
``--apply`` to finaliserede S3-manifester under samme import og godkendte pakke-sha. Driveren
kontrollerer dem som replay med ``--dry-run`` før første S4-trin.

Krydstjekket (7b L1b): med S3-kontrol (``--apply`` til og med S4) kører en port efter S3 og før det første S4-trin.
De testede placeringer er de verificerede, pinnede S4-placeringsmanifesters operationer; parrene udledes af alle
previewets placeringer (også `nej` og tilbageholdte). Porten verificerer alle placeringstrin, før den kører (et
placeringstrin uden ``preview_sha256`` giver ``venter_paa_manifest``). Fasens hash-bundne
``preview.json`` skal være enig med operationerne om placeringen (``KAEDE_KRYDSTJEK_GRUNDLAG_AFVIGER``). Klausuler og
S3-navne kommer fra en eksport, som porten selv kører mod databasen lige før porten (``foraeldre_par_eksport.sql``
via psql; forbindelsen kommer kun fra libpq-miljøet, som runnerens; ``KAEDE_KRYDSTJEK_EKSPORT_FEJL`` ved psql-fejl eller
uden JSON-svar, og psql's stdout bringes aldrig videre, da det rummer fornavne).
Eksporten skal tilhøre kædens import, dens ``records`` skal være præcis previewets
source_evidence-records (fuldstændighed), hver række skal have den form, udled_par forventer, og en record_key i
``records``, den skal nævne de allerede placerede records og må ikke være tom (``KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG`` med
rækkens indeks). Er der en afviger (barnets slægtled er ikke forælderens + 1), stopper
kæden med status ``venter_paa_krydstjek`` (exit 5). Afgørelserne ligger i en særskilt, hash-bundet afgørelsesfil
(``--krydstjek-afgoerelser`` + ``--krydstjek-afgoerelser-sha256``; en afgørelsespakke med kun record_placement og
``hold_tilbage`` / ``par_forkert``). En afgørelse er bundet til den konkrete afvigelse (barnets S4-placering, forælderen,
forskellen, parrets kilde og for en klausulafledt afvigelse klausulens forekomst, spænd og reference; afvigerens
``input_sha256`` i rapporten). Hver afvigelse står for sig (én pr. barn, forælder, forskel og klausul), og der må højst
være én afgørelse pr. record. En afgørelse, der ikke passer til en aktuel afvigelse, står i
``krydstjek.forældede_afgoerelser`` og stopper kæden før S4 (``KAEDE_KRYDSTJEK_SVAR_FORAELDET``); er filen allerede bundet (S4 er
passeret), stopper kun et forældet ``hold_tilbage``. ``par_forkert`` lukker kun den afgjorte afvigelse (parret eller barnets plads i
netop den klausul); placeringen står i S4.
``hold_tilbage`` placerer ikke recorden (``uafklaret`` i rapporten). Vagt: nævner eksportens ``placerede`` (databasens tilstand lige før porten)
en tilbageholdt record, stopper kæden (``KAEDE_KRYDSTJEK_ALLEREDE_PLACERET``); da eksporten er frisk, kan en
placeret record ikke meldes ``uafklaret``. Rapporten bærer eksportens sha256 (``eksport_sha256``), kun som sporing. Hvert placeringstrin med
tilbageholdte får et manifest afledt af de allerede
verificerede bytes minus trinnets egne tilbageholdte (kun trinnets tælling justeres; ``afledt-<trin>.json`` skrives
privat og atomisk ved siden af afgørelsesfilen). Holdes alle trinnets placeringer tilbage, springes trinnet over
(``trin_sprunget_alle_holdt``). Fase 1's pin gælder stadig originalen; et menneske skal autorisere det afledte manifest
(fil-sha og ``manifest_content_sha256`` står i rapporten under ``krydstjek.afledte_manifester``).

Før noget køres (``KaedeFejl``, exit 2) verificeres fase 1's godkendte filhashes og, ved fase 2,
fase 2's filhashes og binding til fase 1. Kørselskopien må kun tilføje autorisationer til fasens original.

1. Kædefilens form; alle seks klasser i ikke-faldende rækkefølge (flere trin pr. klasse er tilladt);
   hvert navn, hver profil og hvert manifest højst én gang.
2. Hver profilfil indlæses; dens skema skal give trinnets klasse (``KAEDE_PROFIL_KLASSE_AFVIGER``).
3. Kæden skal være komplet (fund 7): afgørelsespakkens profiler er præcis trinnenes, med samme sha
   (``KAEDE_UFULDSTAENDIG``, ``KAEDE_PROFIL_AFVIGER``). Pakken er det menneskelige grundlag, som hvert manifest binder
   med ``package_sha256``; et udeladt trin (fx S2b) giver derfor en afvisning, ikke »færdig«.

Trin for trin (fund 2):

4. Er fasens trin endnu uden ``preview_sha256``, stopper kæden med status ``venter_paa_manifest`` (exit 4). S2b's
   manifest kan først bygges, når S1 er anvendt (mention_id).
5. Manifestet tjekkes mod kæden: ``import.id``, pakkens sha, ``source`` = profilfilen, alle operationer har trinnets
   klasse, og antallet er profilens pinnede tælling (``KAEDE_TAELLING_AFVIGER``, fund 3).
   Operationer i afgørelsesklasserne kræver et matchende ja under trinnets profil.
6. Prøven: runneren kører trinnet med ``--dry-run``. Den udsteder selv en autorisation i transaktionen og ruller alt
   tilbage. Ingen rækker bevares, men identity-sekvenserne kan rykke frem og efterlade huller i id'erne.
   Det er accepteret og svarer til den eksisterende runners ``--dry-run`` (Ruling 28).
   Er batchen allerede finaliseret, svarer databasen ``already_applied``, og trinnet er færdigt uden nogen
   autorisation fra kædefilen. En autorisation er nemlig brugt (``consumed``), når dens batch er begyndt, og
   ``red_preflight_reimport_authorization`` afviser en forbrugt eller udløbet autorisation (schema.sql), så en
   genkørsel med trinnets gamle autorisation ville fejle. Svarer prøven ``finalized`` (trinnet ville skrive), skal
   trinnet have en autorisation; mangler den, stopper kæden med status ``venter_paa_autorisation`` (exit 3).
7. Med ``--apply`` anvendes trinnet med sin autorisation; det lykkes ved exit 0 og status ``finalized`` eller
   ``already_applied``. Alt andet (også i prøven) stopper kæden med status ``stoppet`` (exit 2) og runnerens første
   fejllinje.

En genkørsel af samme kædefil efter et stop genoptager derfor: de færdige trin er ``already_applied`` (databasen
afgør det), og kørslen fortsætter ved det første trin, der ikke er færdigt.

Begrænsning: ``--dry-run`` kører kun prøven for hvert trin. Et trin, der bygger på et ikke-anvendt forrige trin
(S2 efter S1), fejler derfor i en tør kørsel; den er kun meningsfuld på en kopi, hvor trinnene anvendes efter hinanden.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from functools import partial
from pathlib import Path
from typing import Any, Callable

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import build_import_manifest as bim  # noqa: E402
import bogtekst_vaern as bv  # noqa: E402
from afgoerelsespakke import (  # noqa: E402
    KRYDSTJEK_VALG, SCHEMA_VERSION as SCHEMA_VERSION_PAKKE, PakkeFejl, afgoerelse_noegle_tekst, input_sha256, package_sha256,
    validate_package)
from build_creation_preview import preview_bytes  # noqa: E402
from build_source_evidence_manifest import er_unummereret_record_key  # noqa: E402
from compare_interpretation_proposal_projection import strict_json_loads  # noqa: E402
import kandidatgate as kg  # noqa: E402
import rygrad_udvaelg as ru  # noqa: E402
import lokal_kopi as lk  # noqa: E402
from krydstjek_placering import ParEksportFejl, er_erklaering, krydstjek_data, krydstjek_port  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402
from reimport_profile import FLOK_FORM, ProfileError, load_profile  # noqa: E402

SCHEMA_VERSION = "import-chain-v2"
KAEDE_KLASSER = ("structure_create", "source_evidence", "clause_evidence", "record_persona_create",
                 "header_evidence", "record_placement")
KAEDE_NOEGLER = {"schema_version", "import_id", "pakke", "steps"}
S3_ARTER = ("person_post", "slaegt_tekst")
S3_PROFILER = {art: f"profiler/s3-{art}.json" for art in S3_ARTER}
#: En ældre udgave kan have en tredje forslagsprofil: de personposter, et menneske har tastet ind, fordi ingen model må læse dem.
S3_HAAND = "person_post_haand"
S3_HAAND_FIL = f"profiler/s3-{S3_HAAND}.json"
S3_KLASSE = "interpretation_proposal"
#: Å6: markøren i `s3_batch_ids` for en skelet-batch, der er finaliseret i en tidligere kørsel (ingen batch_id kan læses).
S3_TIDLIGERE_KOERSEL = "tidligere_koersel"
STEP_NOEGLER = {"navn", "klasse", "profil", "manifest"}
STEP_VALGFRI = {"preview_sha256", "authorization"}
IMPORT_PROFILER_FIL = "import-profiler.json"
ORIGINAL = "kaede.json"
FASE1_GRUNDLAG = "fase1-grundlag.json"
FASE2_GRUNDLAG = "fase2-grundlag.json"
PROFILREGISTRERING_AFVIGER = "KAEDE_PROFILREGISTRERING_AFVIGER"
OK_STATUS = ("finalized", "already_applied")
#: Prøvens svar: already_applied = færdig; finalized = trinnet ville skrive (rullet tilbage).
PROEVE_STATUS = ("already_applied", "finalized")
#: Exitkoderne pr. kørselsstatus. KaedeFejl (afvist før noget kører) giver også 2.
EXIT = {"faerdig": 0, "klar_til_s3": 0, "stoppet": 2, "venter_paa_autorisation": 3, "venter_paa_manifest": 4,
        "venter_paa_krydstjek": 5, "venter_paa_identitet": 6, "venter_paa_doedsgrundlag": 7, "venter_paa_koen": 8,
        "venter_paa_disposition": 9, "venter_paa_daekning": 10, "venter_paa_tillaeg": 11, "venter_paa_ddl": 12,
        "venter_paa_navnepar": 13}
PREVIEW_FIL = "preview.json"
HEX64 = re.compile(r"^[0-9a-f]{64}$")
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
RUNNER = HER / "apply_reimport.R"

#: (returkode, stdout, stderr) for et runnerkald; kan erstattes i tests.
Runner = Callable[[list], "tuple[int, str, str]"]

#: (returkode, stdout, stderr) for et psql-kald med en SQL-fil og dens -v variabler; kan erstattes i tests.
PsqlKalder = Callable[[Path, dict], "tuple[int, str, str]"]


#: Prod afbryder et kald efter 2 minutter; identitetsportens opslag og afslutningen af et batch tager længere for en slægt med over 1.000 personer.
TIDSGRAENSE_MIN = 15


def standard_psql(fil: Path, variabler: dict, lokal: "dict | None" = None) -> "tuple[int, str, str]":
    # Forbindelsen kommer kun fra libpq-miljøet (PGHOST/PGDATABASE/… eller PGSERVICE/~/.pgpass), som runnerens.
    # `lokal` (--lokal-kopi) er det kontrollerede miljø; vagten kører da først i samme session.
    # Keepalive: ryger forbindelsen midt i et kald, fejler det efter ca. et minut i stedet for at hænge i timer (#860 R39-31).
    argv = ["psql", "-d", "keepalives_idle=30 keepalives_interval=10 keepalives_count=3",
            "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose"]   # verbose: SQLSTATE i fejlen
    for navn, vaerdi in sorted(variabler.items()):
        argv += ["-v", f"{navn}={vaerdi}"]
    if lokal is not None:
        argv += ["-f", str(lk.VAGT)]
    # SET efter vagten: PGOPTIONS når ikke gennem Supabases pooler.
    r = subprocess.run([*argv, "-c", f"SET statement_timeout = '{TIDSGRAENSE_MIN}min'", "-f", str(fil)], capture_output=True, text=True, encoding="utf-8", **({} if lokal is None else {"env": lokal}))
    return r.returncode, r.stdout, r.stderr


class KaedeFejl(Exception):
    """Fejl i kædefilen eller et trin; koden står i `kode` og forrest i beskeden."""

    def __init__(self, kode: str, besked: str = ""):
        self.kode = kode
        super().__init__(f"{kode}: {besked}" if besked else kode)


def _krav(betingelse: bool, kode: str, besked: str = "") -> None:
    if not betingelse:
        raise KaedeFejl(kode, besked)


def _laes_json(sti: Path, kode: str, *, sha: str | None = None) -> Any:
    try:
        data = sti.read_bytes()
        if sha is not None:
            _krav(hashlib.sha256(data).hexdigest() == sha, kode)
        raw = data.decode("utf-8")
        strict_json_loads(raw)
        return json.loads(raw)
    except (OSError, ValueError):
        raise KaedeFejl(kode, str(sti.name)) from None


def _laes_bytes(sti: Path, sha: "str | None", kode: str) -> bytes:
    """En filers bytes; med `sha` skal de have den sha256 (en pinnet fil). Første fejl er en KaedeFejl uden stien."""
    try:
        data = Path(sti).read_bytes()
    except OSError:
        raise KaedeFejl(kode, Path(sti).name) from None
    _krav(sha is None or (isinstance(sha, str) and HEX64.fullmatch(sha) and hashlib.sha256(data).hexdigest() == sha), kode,
          f"{Path(sti).name}: sha256 er ikke den pinnede")
    return data


def grundlag_bytes(filer: dict[str, bytes]) -> bytes:
    return preview_bytes({navn: hashlib.sha256(data).hexdigest() for navn, data in filer.items()})


def laes_grundlag(sti: Path, godkendt_sha: str | None, kode: str) -> tuple[bytes, dict]:
    try:
        raw = sti.read_bytes()
        filer = json.loads(raw)
    except (OSError, ValueError):
        raise KaedeFejl(kode) from None
    _krav(hashlib.sha256(raw).hexdigest() == godkendt_sha and isinstance(filer, dict)
          and all(isinstance(sha, str) and HEX64.fullmatch(sha) for sha in filer.values())
          and raw == preview_bytes(filer), kode)
    return raw, filer


def tjek_filer(basis: Path, filer: dict, kode: str) -> None:
    _krav(IMPORT_PROFILER_FIL in filer, PROFILREGISTRERING_AFVIGER)
    for navn, sha in filer.items():
        filkode = PROFILREGISTRERING_AFVIGER if navn == IMPORT_PROFILER_FIL else kode
        try:
            data = (basis / navn).read_bytes()
        except OSError:
            raise KaedeFejl(filkode) from None
        _krav(hashlib.sha256(data).hexdigest() == sha, filkode)


def _uden_autorisation(kaede: dict) -> bytes:
    return preview_bytes({**kaede, "steps": [
        {k: v for k, v in trin.items() if k != "authorization"} for trin in kaede["steps"]
    ]})


def _godkendt_kaede(sti: Path, fase1_sha: str | None, fase2_sha: str | None) -> tuple[dict, dict]:
    basis = sti.parent
    _, fase1 = laes_grundlag(basis / FASE1_GRUNDLAG, fase1_sha, "KAEDE_FASE1_AFVIGER")
    kode = "KAEDE_FASE1_AFVIGER"
    filer = fase1
    if fase2_sha is not None:
        kode = "KAEDE_FASE2_AFVIGER"
        _, filer = laes_grundlag(basis / FASE2_GRUNDLAG, fase2_sha, kode)
        _krav(filer.get(FASE1_GRUNDLAG) == fase1_sha, kode)
        _krav(fase1.get(IMPORT_PROFILER_FIL) == filer.get(IMPORT_PROFILER_FIL), PROFILREGISTRERING_AFVIGER)
        _krav(all(filer.get(navn) == sha for navn, sha in fase1.items()
                  if navn not in {ORIGINAL, "preview.json"}), kode)
    tjek_filer(basis, filer, kode)
    _krav(ORIGINAL in filer, kode)
    original = _valider_kaede(_laes_json(basis / ORIGINAL, kode, sha=filer[ORIGINAL]))
    _krav(not any("authorization" in trin for trin in original["steps"]), kode)
    if fase2_sha is not None:
        # Fase 2 må binde mention-id'er i S2b. Trinorden og øvrige previewhashes er fra fase 1.
        fra_fase1 = {**original, "steps": [
            {k: v for k, v in trin.items() if k != "preview_sha256"}
            if trin["klasse"] == "record_persona_create" else trin for trin in original["steps"]
        ]}
        _krav(hashlib.sha256(preview_bytes(fra_fase1)).hexdigest() == fase1.get(ORIGINAL), kode)
    # Sammenlign før formvalidering, så også ændringer til ukendte felter får kopikoden.
    kopikode = "KAEDE_KOERSELSKOPI_AFVIGER"
    kopi = _laes_json(sti, kopikode)
    _krav(isinstance(kopi, dict) and isinstance(kopi.get("steps"), list)
          and all(isinstance(trin, dict) for trin in kopi["steps"])
          and _uden_autorisation(kopi) == preview_bytes(original), kopikode)
    kaede = _valider_kaede(kopi)
    referencer = {kaede["pakke"], *(s["profil"] for s in kaede["steps"]),
                  *(s["manifest"] for s in kaede["steps"] if "preview_sha256" in s)}
    _krav(referencer <= filer.keys(), kode)
    return kaede, filer


def _tjek_privat_mappe(mappe: Path) -> None:
    """Kædemappen rummer bogens tekst, eksporter og godkendelser og må ikke kunne committes: ligger den i et git-repo, skal git ignorere den
    (som private_io.check_private_path, der afviser alt i et repo, også repoets egne ignorerede arbejdsmapper)."""
    mappe = Path(mappe).resolve()
    miljoe = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    for rod in (mappe, *mappe.parents):
        if not (rod / ".git").exists():
            continue
        try:
            # filen, ikke mappen: et mønster som `work_*/` rammer kun en mappe, der findes, og prepare_import_chain spørger, før den er lavet
            ignoreret = subprocess.run(["git", "check-ignore", "-q", str(mappe / "kaede.json")], cwd=rod, env=miljoe, capture_output=True).returncode == 0
        except OSError:
            ignoreret = False
        _krav(ignoreret, "KAEDE_MAPPE_I_GIT", "kædemappen ligger i et git-repo, der ikke ignorerer den; flyt den ud af repoet (fx til den private mappe)")
        return


def laes_kaede(sti: Path) -> dict:
    """Indlæs og valider kædefilens form (profiler, pakke og manifester læses af koer_kaede)."""
    return _valider_kaede(_laes_json(Path(sti), "KAEDE_ULAESELIG"))


def _valider_kaede(kaede: Any) -> dict:
    _krav(isinstance(kaede, dict) and KAEDE_NOEGLER <= set(kaede) <= KAEDE_NOEGLER | {"s3_profiler"}
          and kaede["schema_version"] == SCHEMA_VERSION,
          "KAEDE_FORM_UGYLDIG", f"kædefilen skal være {sorted(KAEDE_NOEGLER)} med schema_version {SCHEMA_VERSION}")
    if "s3_profiler" in kaede:
        s3 = kaede["s3_profiler"]
        _krav(isinstance(s3, dict) and set(s3) - {S3_HAAND} == set(S3_ARTER)
              and all(isinstance(s, str) and s.strip() for s in s3.values())
              and len(set(s3.values())) == len(s3), "KAEDE_FORM_UGYLDIG", "s3_profiler")
    _krav(isinstance(kaede["import_id"], str) and UUID_RE.fullmatch(kaede["import_id"]) is not None,
          "KAEDE_FORM_UGYLDIG", "import_id skal være en uuid med små bogstaver")
    _krav(isinstance(kaede["pakke"], str) and kaede["pakke"].strip(), "KAEDE_FORM_UGYLDIG", "pakke skal være en sti")
    steps = kaede["steps"]
    _krav(isinstance(steps, list) and steps, "KAEDE_FORM_UGYLDIG", "steps skal være en ikke-tom liste")
    navne, profiler, manifester, klasser, forrige = set(), set(), set(), set(), -1
    for i, s in enumerate(steps):
        hvor = f"steps[{i}]"
        _krav(isinstance(s, dict) and STEP_NOEGLER <= set(s) <= STEP_NOEGLER | STEP_VALGFRI,
              "KAEDE_FORM_UGYLDIG", f"{hvor}: forkerte nøgler")
        _krav(all(isinstance(s[k], str) and s[k].strip() for k in STEP_NOEGLER),
              "KAEDE_FORM_UGYLDIG", f"{hvor}: navn, klasse, profil og manifest skal være tekst")
        for felt, set_ in (("navn", navne), ("profil", profiler), ("manifest", manifester)):
            _krav(s[felt] not in set_, "KAEDE_FORM_UGYLDIG", f"{hvor}: {felt} står to gange")
            set_.add(s[felt])
        if "preview_sha256" in s:
            _krav(isinstance(s["preview_sha256"], str) and HEX64.fullmatch(s["preview_sha256"]) is not None,
                  "KAEDE_FORM_UGYLDIG", f"{hvor}: preview_sha256 skal være hex64")
        if "authorization" in s:
            a = s["authorization"]
            _krav(isinstance(a, dict) and set(a) == {"id"} and isinstance(a["id"], str)
                  and UUID_RE.fullmatch(a["id"]) is not None, "KAEDE_FORM_UGYLDIG", f"{hvor}: authorization skal være {{id}}")
        _krav(s["klasse"] in KAEDE_KLASSER, "KAEDE_KLASSE_UKENDT", f"{hvor}: {s['klasse']}")
        plads = KAEDE_KLASSER.index(s["klasse"])
        _krav(plads >= forrige, "KAEDE_RAEKKEFOELGE_FORKERT",
              f"{hvor}: {s['klasse']} må ikke stå efter en klasse, der kommer senere i kæden")
        forrige = plads
        klasser.add(s["klasse"])
    mangler = [klasse for klasse in KAEDE_KLASSER if klasse not in klasser]
    _krav(not mangler, "KAEDE_UFULDSTAENDIG", f"manglende klasser: {', '.join(mangler)}")
    return kaede


def _profil_for_trin(basis: Path, step: dict) -> dict:
    """Trinnets kædeprofil (klasse, tælling) udledt af profilfilen; klassen skal være trinnets."""
    try:
        kp = bim.kaedeprofil(load_profile(basis / step["profil"]))
    except (ProfileError, bim.ManifestFejl) as fejl:
        raise KaedeFejl("KAEDE_PROFIL_UGYLDIG", f"{step['navn']}: {fejl}") from None
    _krav(kp["klasser"] == [step["klasse"]], "KAEDE_PROFIL_KLASSE_AFVIGER",
          f"{step['navn']}: profilens skema giver {kp['klasser'][0]}, trinnet siger {step['klasse']}")
    return kp


def _tjek_svarkilde(pakke: dict, lokal_kopi: bool) -> None:
    """L1a's pakke og krydstjekkets afgørelsesfil laves ikke af kort_ark.py og må mangle feltet; står det der, gælder det (tjek_svarpakke)."""
    if SVARKILDE in pakke:
        tjek_svarpakke(pakke, lokal_kopi)


def _pakke_for_kaeden(basis: Path, kaede: dict, profiler: dict, lokal_kopi: bool = False) -> dict:
    """Kæden skal have præcis et trin pr. profil i pakken, med samme sha (fund 7)."""
    pkg = _laes_json(basis / kaede["pakke"], "KAEDE_PAKKE_ULAESELIG")
    try:
        validate_package(pkg)
    except PakkeFejl as fejl:
        raise KaedeFejl("KAEDE_PAKKE_ULAESELIG", str(fejl)) from None
    _tjek_svarkilde(pkg, lokal_kopi)
    i_pakken = {p["profile_id"]: p["profile_sha256"] for p in pkg["profiles"]}
    i_kaeden = {kp["profile_id"]: kp["profile_sha256"] for kp in profiler.values()}
    for pid, sha in sorted(i_kaeden.items()):
        _krav(i_pakken.get(pid) == sha, "KAEDE_PROFIL_AFVIGER",
              f"{pid}: profilen står ikke i pakken med samme sha")
    mangler = sorted(set(i_pakken) - set(i_kaeden))
    _krav(not mangler, "KAEDE_UFULDSTAENDIG", f"pakkens profiler uden trin i kæden: {', '.join(mangler)}")
    return pkg


def _afstem_operationer(operations: list, klasse: str, pid: str, pakke: dict) -> None:
    kontrakt = bim.NOEGLEKONTRAKT[klasse]
    if not kontrakt["kraever_afgoerelse"]:
        # Struktur og overskrifter kommer fra de godkendte filhashes.
        return
    ja = {
        afgoerelse_noegle_tekst(a["art"], n): n["record_key"]
        for a in pakke["afgoerelser"] if a["profile_id"] == pid and a["valg"] in bim.skriv_valg(klasse)
        and (n := a["noegle"]).get("klasse", "source_evidence") == klasse
        and n.keys() == set(kontrakt["noegle_felter"])
    }
    for op in operations:
        record = op.get("source_record_key")
        if klasse == "record_placement":
            _krav(not er_unummereret_record_key(record), "KAEDE_PLACERING_UNUMMERERET")
        element = op.get("element_key")
        _krav(isinstance(record, str) and isinstance(element, str) and ja.pop(element, None) == record
              and op.get("element_id") == bim.element_praefiks(klasse) + record, "KAEDE_OPERATION_UDEN_JA")


def _tjek_manifest(sti: Path, kaede: dict, step: dict, profil: dict, pakke_sha: str,
                   godkendt_sha: str, pakke: dict) -> tuple[str, list]:
    """Tjek trinnets manifest mod kæden; returnerer filhashen og operationerne."""
    try:
        rå = sti.read_bytes()
    except OSError:
        raise KaedeFejl("KAEDE_MANIFEST_AFVIGER") from None
    filsha, manifest = _tjek_manifest_bytes(rå, kaede, step, profil, pakke_sha, godkendt_sha, pakke)
    return filsha, manifest["operations"]


def _tjek_manifest_bytes(rå: bytes, kaede: dict, step: dict, profil: dict, pakke_sha: str,
                         godkendt_sha: str, pakke: dict) -> tuple[str, dict]:
    """Tjek et manifests bytes mod kæden; returnerer filhashen og det verificerede manifest."""
    filsha = hashlib.sha256(rå).hexdigest()
    _krav(filsha == godkendt_sha, "KAEDE_MANIFEST_AFVIGER")
    try:
        raw = rå.decode("utf-8")
        strict_json_loads(raw)
        manifest = json.loads(raw)
    except ValueError:
        raise KaedeFejl("KAEDE_MANIFEST_UGYLDIG", f"{step['navn']}: ikke JSON") from None
    _krav(isinstance(manifest, dict) and isinstance(manifest.get("import"), dict)
          and isinstance(manifest.get("source"), dict) and isinstance(manifest.get("operations"), list)
          and isinstance(manifest.get("expected_counts"), dict),
          "KAEDE_MANIFEST_UGYLDIG", f"{step['navn']}: import, source, expected_counts og operations skal findes")
    _krav(manifest["import"].get("id") == kaede["import_id"], "KAEDE_IMPORT_ID_AFVIGER", step["navn"])
    _krav(manifest["import"].get("package_sha256") == pakke_sha, "KAEDE_PAKKE_AFVIGER",
          f"{step['navn']}: manifestet binder ikke kædens afgørelsespakke")
    src = manifest["source"]
    _krav(src.get("profile_id") == profil["profile_id"] and src.get("profile_sha256") == profil["profile_sha256"]
          and src.get("id") == profil["source_id"], "KAEDE_PROFIL_AFVIGER",
          f"{step['navn']}: manifestets source svarer ikke til profilfilen")
    klasser = {o.get("dependency_class") for o in manifest["operations"] if isinstance(o, dict)}
    _krav(manifest["operations"] and all(isinstance(o, dict) for o in manifest["operations"])
          and klasser == {step["klasse"]}, "KAEDE_KLASSE_AFVIGER",
          f"{step['navn']}: operationerne skal alle være {step['klasse']}")
    navn = bim.TAELLING[step["klasse"]]
    forventet = profil["expected_counts"][navn]
    afvig = {k: v for k, v in profil["expected_counts"].items() if manifest["expected_counts"].get(k, 0) != v}
    _krav(len(manifest["operations"]) == forventet and not afvig, "KAEDE_TAELLING_AFVIGER",
          f"{step['navn']}: {len(manifest['operations'])} operationer, profilen pinner {forventet} ({navn})")
    _afstem_operationer(manifest["operations"], step["klasse"], profil["profile_id"], pakke)
    return filsha, manifest


def standard_runner(argv: list, lokal: "dict | None" = None) -> "tuple[int, str, str]":
    argv = [*argv, "--tidsgraense-min", str(TIDSGRAENSE_MIN)]
    if lokal is None:
        r = subprocess.run(["Rscript", str(RUNNER), *argv], capture_output=True, text=True)
    else:   # --lokal-kopi: uden ~/.Renviron og ~/.Rprofile (de overskriver miljøet), og runneren kører selv vagten på hver forbindelse
        r = subprocess.run(["Rscript", "--vanilla", str(RUNNER), "--lokal-kopi", *argv], capture_output=True, text=True, env=lokal)
    return r.returncode, r.stdout, r.stderr


def lokal_kopi_kald() -> "tuple[PsqlKalder, Runner]":
    """--lokal-kopi: psql og runner bundet til det kontrollerede miljø, efter at serveren selv har svaret, at den er en lokal kopi."""
    try:
        miljoe = lk.lokalt_miljoe(os.environ)
    except lk.LokalKopiFejl as fejl:
        raise KaedeFejl(lk.KODE, str(fejl)) from None
    kode, _, stderr = standard_psql(Path(os.devnull), {}, lokal=miljoe)
    # Kun vagtens egen besked: en forbindelsesfejl fra libpq kan nævne værtsnavne og brugere.
    grund = re.search(rf"{lk.KODE}: (.+)", stderr)
    _krav(kode == 0, lk.KODE, grund[1] if grund else "den lokale server svarer ikke")
    return partial(standard_psql, lokal=miljoe), partial(standard_runner, lokal=miljoe)


MAAL_SQL = "maal.sql"
MAAL_FELTER = {"base", "base_oid", "system_identifier"}
L1A_MAAL = "l1a-maal.json"   #: ved kædefilen: den database og kørselsform, L1a's første --apply i mappen ramte


def _maal_gyldigt(maal: Any) -> bool:
    return isinstance(maal, dict) and set(maal) == MAAL_FELTER and all(isinstance(v, str) and v for v in maal.values())


def _laes_maal(psql: PsqlKalder) -> dict:
    """Den database, psql svarer fra: {base, base_oid, system_identifier}."""
    maal = _psql_json(psql, HER / MAAL_SQL, {}, "KAEDE_TILSTAND_UGYLDIG", "databasens identitet")
    _krav(_maal_gyldigt(maal), "KAEDE_TILSTAND_UGYLDIG", "databasens identitet")
    return maal


def _bundet_runner(runner: Runner, maal: dict) -> Runner:
    """Hvert runnerkald, også prøven, bærer den database, psql svarede fra. Runneren sammenligner selv på hver ny forbindelse, før den bruges
    (KAEDE_MAAL_AFVIGER): ~/.Renviron overskriver miljøet for Rscript, men ikke et argument."""
    flag = ["--forventet-maal", json.dumps({k: maal[k] for k in sorted(MAAL_FELTER)}, separators=(",", ":"))]
    return lambda argv: runner([*argv, *flag])


def _bind_l1a(basis: Path, maal: dict, skriv: bool) -> None:
    """Kædemappen hører til den database og kørselsform, L1a's første --apply ramte (som maal.json for L1b's frosne trin). En mappe, hvor S4 kan
    være anvendt, men uden binding, opgraderes ikke. Fejlen nævner kun felternes navne."""
    sti = basis / L1A_MAAL
    if sti.exists():
        gemt = _laes_json(sti, "KAEDE_FROSSEN_AFVIGER")
        _krav(isinstance(gemt, dict) and set(gemt) == set(maal), "KAEDE_FROSSEN_AFVIGER", f"{L1A_MAAL} er ugyldig")
        afviger = sorted(k for k in maal if gemt[k] != maal[k])
        _krav(not afviger, "KAEDE_FROSSEN_AFVIGER", f"kædemappen er brugt mod en anden database eller i en anden kørselsform ({', '.join(afviger)} afviger); "
              "brug en ny kædemappe til dette mål")
        return
    _krav(not (basis / KRYDSTJEK_BUNDET).exists(), "KAEDE_FROSSEN_AFVIGER", f"kædemappen er brugt før, men har ingen {L1A_MAAL} og kan ikke bindes til en database; "
          "brug en ny kædemappe")
    if skriv:
        _skriv_afledt(sti, json.dumps(maal, sort_keys=True, ensure_ascii=False).encode("utf-8"))


def _runner_resultat(stdout: str) -> dict:
    """Runnerens JSON-uddata (hele stdout eller det sidste JSON-objekt)."""
    try:
        resultat = json.loads(stdout)
    except ValueError:
        start = stdout.rfind("\n{")
        try:
            resultat = json.loads(stdout[start + 1:]) if start >= 0 else None
        except ValueError:
            return {}
    return resultat if isinstance(resultat, dict) else {}


def _runner_status(stdout: str) -> "str | None":
    status = _runner_resultat(stdout).get("status")
    return status if isinstance(status, str) else None


FEJLFIL = "sidste-fejl.txt"   #: ved kædefilen (0600): hele fejlteksten fra det seneste psql-, runner- eller gatekald, der fejlede
_fejlmappe: "Path | None" = None   #: sættes af koer_kaede, koer_rygrad og main, når kædemappen er kontrolleret
_KODE_RE = re.compile(r"(?<![A-ZÆØÅa-zæøå0-9_])[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+(?![a-zæøåÆØÅ])")
_SQLSTATE_RE = re.compile(r"(?:ERROR|FATAL|PANIC):\s+([0-9A-Z]{5}):")
_FEJLTILLAEG_RE = re.compile(r"\s*(?:DETAIL|HINT|CONTEXT|QUERY|STATEMENT|LOCATION|LINE \d+)\s*:")


def _brug_fejlmappe(mappe: Path) -> None:
    global _fejlmappe
    _fejlmappe = Path(mappe)


def _fejlkoder(stderr: str) -> str:
    """Halen til en fejlbesked om et fremmed program: dets egne koder (KODE_MED_UNDERSTREG) og SQLSTATE fra selve fejlen, aldrig teksten. Den kan
    citere en værdi fra bogen eller basen, så den gemmes i en privat fil i kædemappen, og beskeden peger på den."""
    if not stderr.strip():
        return ""
    fejl = re.sub(r'"[^"\n]*"|»[^«\n]*«', " ", "\n".join(l for l in stderr.splitlines() if not _FEJLTILLAEG_RE.match(l)))
    koder = list(dict.fromkeys(_KODE_RE.findall(fejl)))[:3] + [f"SQLSTATE {x}" for x in dict.fromkeys(_SQLSTATE_RE.findall(fejl))][:1]
    hale = "".join(f", {k}" for k in koder)
    if _fejlmappe is None:
        return hale
    try:
        write_private_replace(_fejlmappe / FEJLFIL, stderr)
    except (OSError, PrivateIOError) as fejl:
        return f"{hale}; hele teksten kunne ikke gemmes ({type(fejl).__name__})"
    return f"{hale}; hele teksten står i {FEJLFIL} (privat)"


#: Serverens kode for en autorisation, der er udløbet, brugt eller udstedt til et andet manifest.
AUTORISATION_UGYLDIG = "REIMPORT_WRITER_AUTHORIZATION_INVALID"


def _fejllinje(kode: int, status: "str | None", stderr: str) -> str:
    naeste = ("; autorisationen er udløbet (den gælder i 10 minutter), brugt eller udstedt til et andet manifest. Intet er skrevet: udsted en ny til "
              "samme manifest, og kør igen med det samme") if AUTORISATION_UGYLDIG in stderr else ""
    return f"RUNNER_FEJL: exit {kode}, status {status}{_fejlkoder(stderr)}{naeste}"


#: Serverens kode, når et skelet-manifest (L1a, S3, relationspersonaer) allerede er finaliseret i en tidligere kørsel.
GAMMEL_KOERSEL = "IMPORT_REPLAY_GAMMEL_KOERSEL"
SKELET_GAMMEL_STATUS = "skelet_fra_tidligere_koersel"


def _gammel_koersel(kode: int, stderr: str) -> bool:
    """Å6: prøven fejlede, og første stderr-linje bærer GAMMEL_KOERSEL (et skelet er så færdigt i en tidligere kørsel)."""
    linje = next((l for l in stderr.splitlines() if l.strip()), "")
    return kode != 0 and GAMMEL_KOERSEL in linje


def s3_plads(writer_config: dict) -> "str | None":
    """Forslagsprofilens plads i importen: observationsarten, eller S3_HAAND, når et menneske har tastet personposterne ind."""
    art = writer_config.get("helpost_observation_kind")
    if "forslag_ophav" not in writer_config:
        return art
    return S3_HAAND if art == S3_ARTER[0] else None


def s3_filer(har_haand: bool) -> dict:
    return {**S3_PROFILER, S3_HAAND: S3_HAAND_FIL} if har_haand else S3_PROFILER


def _registrerede_s3_profiler(basis: Path, pakke: dict, filer: dict) -> dict:
    """Registreringen fra fase 1 bestemmer, om der er S3-batches."""
    kode = PROFILREGISTRERING_AFVIGER
    registreret = _laes_json(basis / IMPORT_PROFILER_FIL, kode, sha=filer[IMPORT_PROFILER_FIL])
    _krav(isinstance(registreret, list) and all(isinstance(p, dict)
          and p.keys() == {"profile_id", "profile_sha256"}
          and isinstance(p["profile_id"], str) and isinstance(p["profile_sha256"], str)
          and HEX64.fullmatch(p["profile_sha256"]) for p in registreret), kode)
    alle = {p["profile_id"]: p["profile_sha256"] for p in registreret}
    _krav(len(alle) == len(registreret), kode)
    for p in pakke["profiles"]:
        _krav(alle.pop(p["profile_id"], None) == p["profile_sha256"], kode)
    for navn in (RYGRAD_PROFIL, RELATIONSPERSONA_PROFIL):   # V1: L1b-profilerne må stå i sættet (fase 1 --rygrad-profil/--relationspersona-profil)
        if navn in filer:
            try:
                p = load_profile(basis / navn)
            except ProfileError:
                raise KaedeFejl(kode) from None
            _krav(alle.pop(p["profile_id"], None) == p["profile_sha256"], kode)
    if not alle:
        return {}
    profiler = {}
    for plads, path in s3_filer(S3_HAAND_FIL in filer).items():
        _krav(path in filer, kode)
        try:
            p = load_profile(basis / path, allow_proposal=True)
        except ProfileError:
            raise KaedeFejl(kode) from None
        _krav(p.get("operation") == S3_KLASSE and s3_plads(p["writer_config"]) == plads
              and alle.pop(p["profile_id"], None) == p["profile_sha256"], kode)
        profiler[p["profile_id"]] = (plads, p)
    _krav(not alle, kode)
    return profiler


def _s3_replay(kaede, profiler, manifester, s3_sha, s1_records, runner):
    """Kræv replay af ét eksakt S3-manifest pr. forslagsprofil i samme import. Hver post hører til præcis ét af dem."""
    _krav(len(manifester) == len(profiler) and isinstance(s3_sha, str) and HEX64.fullmatch(s3_sha),
          "KAEDE_S3_MANGLER", f"angiv {'begge' if len(profiler) == len(S3_ARTER) else 'alle'} --s3-manifest og den godkendte --s3-pakke-sha256")
    code = "KAEDE_S3_GRUNDLAG_AFVIGER"
    probes: dict = {}
    poster: dict = {}
    for path in manifester:
        try:
            raw = Path(path).read_bytes()
            manifest = strict_json_loads(raw.decode("utf-8"))
            plads, p = profiler[manifest["source"]["profile_id"]]
            preview = manifest["provenance"]["database_preview_sha256"]
            operations = manifest["operations"]
            keys = {o["source_record_key"] for o in operations}
            valid = (manifest["import"] == {"id": kaede["import_id"], "package_sha256": s3_sha}
                     and manifest["source"] == {"id": p["source_id"], "profile_id": p["profile_id"],
                                                "profile_sha256": p["profile_sha256"]}
                     and plads not in probes and isinstance(preview, str) and HEX64.fullmatch(preview)
                     and keys and len(operations) == len(keys)
                     and all(o["dependency_class"] == S3_KLASSE for o in operations))
        except (OSError, ValueError, KeyError, TypeError):
            raise KaedeFejl(code) from None
        _krav(valid, code)
        poster[plads] = keys
        probes[plads] = ["--manifest", str(path), "--manifest-sha256", hashlib.sha256(raw).hexdigest(),
                       "--preview-sha256", preview, "--dry-run"]

    haand = poster.pop(S3_HAAND, set())
    _krav(not haand & poster[S3_ARTER[0]], code)
    poster[S3_ARTER[0]] = poster[S3_ARTER[0]] | haand
    _krav(all(poster[art] == s1_records.get(art) for art in S3_ARTER), code)

    batches: dict = {}
    for plads in s3_filer(S3_HAAND in probes):
        exitcode, stdout, stderr = runner(probes[plads])
        if _gammel_koersel(exitcode, stderr):   # Å6: S3 er skelet; batchen er finaliseret i en tidligere kørsel
            batches[plads] = S3_TIDLIGERE_KOERSEL
            continue
        result = _runner_resultat(stdout)
        batch_id = result.get("batch_id")
        _krav(exitcode == 0 and result.get("status") == "already_applied"
              and isinstance(batch_id, str) and UUID_RE.fullmatch(batch_id) and batch_id not in batches.values(),
              "KAEDE_S3_IKKE_FINALISERET", plads)
        batches[plads] = batch_id
    return batches


EKSPORT_UGYLDIG = "KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG"
EKSPORT_FEJL = "KAEDE_KRYDSTJEK_EKSPORT_FEJL"
AFGOERELSER_UGYLDIG = "KAEDE_KRYDSTJEK_AFGOERELSER_UGYLDIG"
TOM_AFGOERELSESPAKKE = {"schema_version": SCHEMA_VERSION_PAKKE, "import_key": "krydstjek-ingen-afgoerelser",
                        "profiles": [], "runner_output": [], "afgoerelser": []}


NAVNE_PRAEDIKATER = ("relation.child", "relation.parent", "person.name")
REF_TAL = ("nr_from", "nr_to", "count", "gen_local", "gen_through")


def _heltal(v: Any) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _ref_gyldig(ref: Any) -> bool:
    """relation_child_ref's form: null, eller tal/null i talfelterne, tekst/null i section og sex, bool i uncertain."""
    if ref is None:
        return True
    return (isinstance(ref, dict)
            and all(ref.get(f) is None or _heltal(ref[f]) for f in REF_TAL)
            and all(ref.get(f) is None or isinstance(ref[f], str) for f in ("section", "sex"))
            and isinstance(ref.get("uncertain"), bool))


def _klausul_fejl(r: Any) -> "str | None":
    if not isinstance(r, dict):
        return "ikke et objekt"
    if not isinstance(r.get("record_key"), str) or not isinstance(r.get("occurrence_id"), str):
        return "record_key og occurrence_id skal være tekst"
    cf, ct = r.get("char_from"), r.get("char_to")
    if not (_heltal(cf) and _heltal(ct) and 0 <= cf < ct):
        return "char_from/char_to skal være heltal med 0 <= char_from < char_to"
    if not _ref_gyldig(r.get("ref")):
        return "ref er fejlformet"
    return None


def _navn_fejl(r: Any) -> "str | None":
    if not isinstance(r, dict) or r.get("predicate") not in NAVNE_PRAEDIKATER:
        return f"predicate skal være én af {', '.join(NAVNE_PRAEDIKATER)}"
    if not isinstance(r.get("record_key"), str):
        return "record_key skal være tekst"
    if not isinstance(r.get("fornavn"), str) or not r["fornavn"]:
        return "fornavn skal være en ikke-tom tekst"
    if r["predicate"] != "person.name" and not isinstance(r.get("usikker"), bool):
        return "usikker skal være bool"
    return None


def _tjek_eksport(eksport: Any, kaede: dict, elementer: list, flok: bool = False) -> None:
    """Eksportens kontrakt og fuldstændighed (7b L1b): samme import; ``records`` er præcis previewets
    source_evidence-records (alle records, importen indsætter: ellers er eksporten afkortet eller fra et andet
    snapshot); hver række har den form, udled_par forventer, og en record_key i ``records``; ``placerede`` findes; og
    eksporten er ikke tom. Første brud giver KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG med rækkens indeks."""
    def krav(betingelse: bool, hvorfor: str) -> None:
        _krav(betingelse, EKSPORT_UGYLDIG, hvorfor)

    krav(isinstance(eksport, dict) and all(isinstance(eksport.get(k), list) for k in ("records", "klausuler", "s3_navne")),
         "form: records, klausuler og s3_navne skal være lister")
    krav(eksport.get("import_id") == kaede["import_id"], "import_id er ikke kædens import")
    for i, r in enumerate(eksport["records"]):
        krav(isinstance(r, dict) and isinstance(r.get("record_key"), str) and isinstance(r.get("occurrence_id"), str),
             f"records[{i}]: record_key og occurrence_id skal være tekst")
        krav(not flok or _heltal(r.get("laengde")) and isinstance(r.get("tekst_sha256"), str), f"records[{i}]: længde og sha256 mangler")
    krav(eksport.get("form") == (FLOK_FORM if flok else None), "eksporten læser en anden form for børnehenvisninger end profilen")
    krav(not flok or len({r["record_key"] for r in eksport["records"]}) == len(eksport["records"]), "en post har flere forekomster")
    records = {r["record_key"] for r in eksport["records"]}
    forventet = {e["noegle"]["record_key"] for e in elementer if e["dependency_class"] == "source_evidence"}
    krav(records == forventet, f"records er ikke previewets source_evidence-records ({len(forventet - records)} mangler, "
                               f"{len(records - forventet)} fremmede): afkortet eller fra et andet snapshot")
    for liste, fejl_i in (("klausuler", _klausul_fejl), ("s3_navne", _navn_fejl)):
        for i, r in enumerate(eksport[liste]):
            fejl = fejl_i(r)
            krav(fejl is None, f"{liste}[{i}]: {fejl}")
            krav(r["record_key"] in records, f"{liste}[{i}]: record_key uden for eksportens records")
    # placerede: importens records, der allerede har en placering i databasen (fail closed, hvis listen mangler).
    placerede = eksport.get("placerede")
    krav(isinstance(placerede, list) and all(isinstance(k, str) for k in placerede), "placerede mangler")
    krav(set(placerede) <= records, "placeret record uden for eksportens records")
    klasser = {e.get("dependency_class") for e in elementer}
    if {"record_placement", "record_persona_create"} <= klasser:
        krav(any(r["predicate"] == "person.name" for r in eksport["s3_navne"]), "ingen person.name-rækker (tom eksport)")


def _laes_afgoerelser(sti, sha, pakke: dict, flok: bool = False, lokal_kopi: bool = False) -> dict:
    """Krydstjekkets afgørelsesfil: en afgørelsespakke med kun hold_tilbage/par_forkert på record_placement (og med flokformen erklærede par)."""
    if sti is None:
        _krav(sha is None, AFGOERELSER_UGYLDIG, "sha uden fil")
        return TOM_AFGOERELSESPAKKE
    _krav(isinstance(sha, str) and HEX64.fullmatch(sha), "KAEDE_KRYDSTJEK_MANGLER",
          "angiv --krydstjek-afgoerelser-sha256 sammen med --krydstjek-afgoerelser")
    afg = _laes_json(Path(sti), AFGOERELSER_UGYLDIG, sha=sha)
    try:
        validate_package(afg)
    except PakkeFejl as fejl:
        raise KaedeFejl(AFGOERELSER_UGYLDIG, str(fejl)) from None
    _tjek_svarkilde(afg, lokal_kopi)
    registreret = {p["profile_id"]: p["profile_sha256"] for p in pakke["profiles"]}
    _krav(all(registreret.get(p["profile_id"]) == p["profile_sha256"] for p in afg["profiles"]),
          AFGOERELSER_UGYLDIG, "profil uden for kædens pakke")
    _krav(not afg["runner_output"] and all(
        set(a["noegle"]) == {"record_key", "klasse"} and a["noegle"]["klasse"] == "record_placement"
        and a["valg"] in KRYDSTJEK_VALG or flok and a["noegle"].get("klasse") == "record_placement" and er_erklaering(a) for a in afg["afgoerelser"]), AFGOERELSER_UGYLDIG,
        "kun record_placement med hold_tilbage eller par_forkert")
    # Én afgørelse pr. record: to (også med forskellig art) ville gøre udfaldet afhængigt af, hvilken der læses først.
    noegler = [a["noegle"]["record_key"] for a in afg["afgoerelser"]]
    dobbelt = sorted({k for k in noegler if noegler.count(k) > 1})
    _krav(not dobbelt, AFGOERELSER_UGYLDIG, f"mere end én afgørelse for samme record: {', '.join(dobbelt)}")
    return afg


GRUNDLAG_AFVIGER = "KAEDE_KRYDSTJEK_GRUNDLAG_AFVIGER"
AFLEDNING_FEJL = "KAEDE_KRYDSTJEK_AFLEDNING_FEJL"
ALLEREDE_PLACERET = "KAEDE_KRYDSTJEK_ALLEREDE_PLACERET"
#: Felterne, krydstjekket bruger fra en placering; operationens og previewets grundlag skal være ens i dem (7b L1b).
PLACERING_SAMMENLIGN = ("entry_code", "printed_number", "generation_local", "generation_global", "kuld_label",
                        "slaegt_slug")
TRIN_SPRUNGET = "trin_sprunget_alle_holdt"


def _placering_fra_operation(op: dict) -> dict:
    """S4-operationens placeringsgrundlag: operationen begrænset til writerens elleve nøgler."""
    _krav(bim.PLACERING_NOEGLER <= op.keys(), GRUNDLAG_AFVIGER, "placeringsoperation uden fuldt grundlag")
    return {k: op[k] for k in sorted(bim.PLACERING_NOEGLER)}


def _placeringer_i_s4(placeringstrin: dict, elementer: list) -> tuple[list[dict], list[dict]]:
    """(de verificerede S4-operationers placeringsgrundlag, previewets øvrige placeringsgrundlag). Hver operation skal
    have et previewelement med samme placering (PLACERING_SAMMENLIGN); et previewelement uden operation (fx `nej` i fase
    1) skrives ikke og testes ikke, men indgår i udledningen af parrene (det, klausulen siger)."""
    i_preview = {e["grundlag"].get("source_record_key"): e["grundlag"] for e in elementer
                 if e["dependency_class"] == "record_placement"}
    ud, set_ = [], set()
    for _, manifest in placeringstrin.values():
        for op in manifest["operations"]:
            g = _placering_fra_operation(op)
            rk = g["source_record_key"]
            _krav(rk not in set_, GRUNDLAG_AFVIGER, f"{rk}: placeret i flere trin")
            set_.add(rk)
            p = i_preview.get(rk)
            _krav(p is not None, GRUNDLAG_AFVIGER, f"{rk}: operation uden previewelement")
            afvig = [f for f in PLACERING_SAMMENLIGN if p.get(f) != g[f]]
            _krav(not afvig, GRUNDLAG_AFVIGER, f"{rk}: preview og manifest er uenige om {', '.join(afvig)}")
            ud.append(g)
    oevrige = []
    for rk, g in sorted(i_preview.items(), key=lambda kv: str(kv[0])):
        if rk in set_:
            continue
        # Previewvalideringen kræver ikke grundlagets nøgler; et element uden operation holdes til samme krav som en.
        _krav(isinstance(rk, str) and rk and bim.PLACERING_NOEGLER <= g.keys(), GRUNDLAG_AFVIGER,
              f"{rk}: previewplacering uden fuldt grundlag")
        oevrige.append({k: g[k] for k in sorted(bim.PLACERING_NOEGLER)})
    return ud, oevrige


def _flokform(basis: Path, kaede: dict) -> bool:
    """Om udgavens børnehenvisninger peger på en hel flok: sagt af overskrifternes profil."""
    return any((load_profile(basis / s["profil"]).get("header_profile") or {}).get("grammar") == FLOK_FORM
               for s in kaede["steps"] if s["klasse"] == "header_evidence")


def _krydstjek_data(eksport: dict, afg: dict) -> "tuple[dict, dict]":
    try:
        return krydstjek_data(eksport, afg)
    except ParEksportFejl as fejl:
        raise KaedeFejl(AFGOERELSER_UGYLDIG, str(fejl)) from None


def _frisk_eksport(psql: PsqlKalder, kaede: dict, flok: bool = False) -> "tuple[dict, str]":
    """Kør foraeldre_par_eksport.sql mod databasen for kædens import. Kun fejlkoder bringes videre
    (_fejlkoder); stdout rummer fornavne og kommer aldrig i en fejl. Returnerer eksporten og sha256 af stdout (UTF-8)."""
    import_id = kaede["import_id"]
    _krav(isinstance(import_id, str) and UUID_RE.fullmatch(import_id) is not None, EKSPORT_FEJL, "import_id er ikke et uuid")
    try:
        kode, stdout, stderr = psql(HER / "foraeldre_par_eksport.sql", {"import_id": import_id, **({"flok": 1} if flok else {})})
    except (OSError, UnicodeError) as fejl:
        # psql mangler, eller uddata er ikke UTF-8: et kædestop, ikke en traceback.
        raise KaedeFejl(EKSPORT_FEJL, type(fejl).__name__) from None
    if kode != 0:
        raise KaedeFejl(EKSPORT_FEJL, f"psql exit {kode}{_fejlkoder(stderr)}")
    try:
        strict_json_loads(stdout)
        eksport = json.loads(stdout)
    except (ValueError, TypeError):
        raise KaedeFejl(EKSPORT_FEJL, "psql-uddata er ikke JSON") from None
    return eksport, hashlib.sha256(stdout.encode("utf-8")).hexdigest()


def _krydstjek(basis: Path, filer: dict, kaede: dict, pakke: dict, placeringstrin: dict, psql: PsqlKalder,
               afgoerelser_sti, afgoerelser_sha, lokal_kopi: bool = False) -> dict:
    """Porten mellem S3 og S4 (7b L1b): placeringerne er de verificerede S4-operationers grundlag (``placeringstrin``:
    {trinnavn: (filsha, manifest)}), holdt op mod kædens hash-bundne preview; klausuler og S3-navne fra en eksport, der
    køres mod databasen lige nu (efter S3), menneskets valg fra den godkendte afgørelsesfil. Resultatet er
    krydstjek_placering.krydstjek_port's, plus shaer til kørselsrapporten."""
    _krav(PREVIEW_FIL in filer, GRUNDLAG_AFVIGER)
    preview = _laes_json(basis / PREVIEW_FIL, GRUNDLAG_AFVIGER, sha=filer[PREVIEW_FIL])
    try:
        elementer = bim._valider_preview(preview)
    except bim.ManifestFejl:
        raise KaedeFejl(GRUNDLAG_AFVIGER) from None
    flok = _flokform(basis, kaede)
    eksport, eksport_sha = _frisk_eksport(psql, kaede, flok)
    _tjek_eksport(eksport, kaede, elementer, flok)
    data, afg = _krydstjek_data(eksport, _laes_afgoerelser(afgoerelser_sti, afgoerelser_sha, pakke, flok, lokal_kopi))
    placeringer, oevrige = _placeringer_i_s4(placeringstrin, elementer)
    resultat = krydstjek_port(data, placeringer, afg, oevrige)
    allerede = sorted(set(resultat["hold_tilbage"]) & set(eksport["placerede"]))
    _krav(not allerede, ALLEREDE_PLACERET,
          f"hold_tilbage på records, der allerede er placeret (afstem dem først): {', '.join(allerede)}")
    resultat["uafklaret"] = list(resultat["hold_tilbage"])
    resultat["eksport_sha256"] = eksport_sha
    if afgoerelser_sti is not None:
        resultat["afgoerelser_sha256"] = afgoerelser_sha
    return resultat


KRYDSTJEK_BUNDET = "krydstjek-bundet.json"   #: ved kædefilen: {"afgoerelser_sha256": hex64 | null}, den afgørelsesfil porten før S4 brugte


def _bind_krydstjek(basis: Path, sha: "str | None") -> None:
    """MINDRE 3: gem sha'en af krydstjekkets afgørelsesfil (None = ingen fil), når porten før S4 er passeret, så byg_godkendelse_input.py kan
    kræve den samme fil. Skrives én gang; en anden fil i en senere kørsel stopper (S4 kan være anvendt med den første)."""
    sti = basis / KRYDSTJEK_BUNDET
    if sti.exists():
        _krav(laes_krydstjek_bundet(basis) == sha, "KAEDE_KRYDSTJEK_AFGOERELSER_AENDRET",
              f"krydstjekkets afgørelsesfil er ikke den, porten før S4 først brugte; slet {KRYDSTJEK_BUNDET}, hvis S4 ikke er anvendt")
        return
    _skriv_afledt(sti, json.dumps({"afgoerelser_sha256": sha}, sort_keys=True).encode("utf-8"))


def laes_krydstjek_bundet(basis: Path) -> "str | None":
    """Den bundne sha (None = kæden brugte ingen afgørelsesfil). KaedeFejl, hvis kæden ikke har passeret porten før S4 eller filen er ugyldig."""
    sti = basis / KRYDSTJEK_BUNDET
    _krav(sti.exists(), "KAEDE_KRYDSTJEK_UBUNDET", "kæden har ikke passeret porten mellem S3 og S4 (ingen " + KRYDSTJEK_BUNDET + ")")
    d = _laes_json(sti, "KAEDE_KRYDSTJEK_UBUNDET")
    _krav(isinstance(d, dict) and set(d) == {"afgoerelser_sha256"}
          and (d["afgoerelser_sha256"] is None or (isinstance(d["afgoerelser_sha256"], str) and HEX64.fullmatch(d["afgoerelser_sha256"]))),
          "KAEDE_KRYDSTJEK_UBUNDET", f"{KRYDSTJEK_BUNDET} er ugyldig")
    return d["afgoerelser_sha256"]


def afled_placeringsmanifest(manifest: dict, holdt: list, navn: str) -> "dict | None":
    """Et verificeret S4-placeringsmanifest uden trinnets tilbageholdte records (7b L1b). Kun ``navn``-tællingen
    justeres, og indholdshashen beregnes igen. ``None``, hvis ingen operation er tilbage (trinnet springes over)."""
    holdt = set(holdt)
    ops = manifest["operations"]
    behold = [o for o in ops if o.get("source_record_key") not in holdt]
    _krav(len(ops) - len(behold) == len(holdt), "KAEDE_KRYDSTJEK_AFGOERELSE_UKENDT",
          "tilbageholdt record uden operation i placeringsmanifestet")
    if not behold:
        return None
    ny = {k: v for k, v in manifest.items() if k != "manifest_content_sha256"}
    ny.update(operations=behold, expected_counts={**manifest["expected_counts"],
                                                  navn: manifest["expected_counts"][navn] - len(holdt)})
    afg = manifest.get("provenance", {}).get("afgoerelser")
    if isinstance(afg, dict):
        ny["provenance"] = {**manifest["provenance"], "afgoerelser": {
            **afg, "skrevet": afg["skrevet"] - len(holdt), "sprunget_over": afg["sprunget_over"] + len(holdt)}}
    ny["manifest_content_sha256"] = bim._sha(ny)
    return ny


def fordel_tilbageholdte(placeringstrin: dict, holdt: list) -> dict:
    """{trinnavn: [record_key]}: hver tilbageholdt record hører til det trin, der ejer dens operation."""
    ejer = {o.get("source_record_key"): navn for navn, (_, m) in placeringstrin.items() for o in m["operations"]}
    ud: dict[str, list] = {}
    for rk in holdt:
        _krav(rk in ejer, "KAEDE_KRYDSTJEK_AFGOERELSE_UKENDT", f"{rk}: tilbageholdt record uden operation")
        ud.setdefault(ejer[rk], []).append(rk)
    return {navn: sorted(keys) for navn, keys in ud.items()}


def _skriv_afledt(sti: Path, data: bytes) -> None:
    """Privat og atomisk (0600, intet symlink); en skrivefejl er en kædefejl."""
    try:
        write_private_replace(sti, data)
    except (OSError, PrivateIOError) as fejl:
        raise KaedeFejl(AFLEDNING_FEJL, f"{sti.name}: {type(fejl).__name__}") from None


def _forbered_placeringstrin(basis, kaede, placeringstrin, holdt, profiler, pakke_sha, pakke,
                             afledt_mappe, krydstjek) -> dict:
    """{trinnavn: (manifeststi, filsha, operationer) | None} for S4-placeringstrinnene efter porten. Et trin uden
    tilbageholdte bruger sit verificerede original; et trin med tilbageholdte får et afledt manifest (bygget af de
    allerede verificerede bytes, skrevet privat og atomisk); et trin, hvor alle holdes tilbage, er None (springes)."""
    fordeling = fordel_tilbageholdte(placeringstrin, holdt)
    steps_pr_navn = {s["navn"]: s for s in kaede["steps"]}
    ud, afledte, sprunget = {}, {}, []
    for navn, (filsha, manifest) in placeringstrin.items():
        s = steps_pr_navn[navn]
        if navn not in fordeling:
            ud[navn] = (basis / s["manifest"], filsha, manifest["operations"])
            continue
        _krav(afledt_mappe is not None, "KAEDE_KRYDSTJEK_AFGOERELSE_UKENDT", "tilbageholdelse uden afgørelsesfil")
        taelling = bim.TAELLING[s["klasse"]]
        ny = afled_placeringsmanifest(manifest, fordeling[navn], taelling)
        if ny is None:
            ud[navn] = None
            sprunget.append(navn)
            continue
        data = preview_bytes(ny)
        afledt = afledt_mappe / f"afledt-{Path(s['manifest']).stem}.json"
        _skriv_afledt(afledt, data)
        profil = profiler[navn]
        profil = {**profil, "expected_counts": {**profil["expected_counts"],
                                                taelling: profil["expected_counts"][taelling] - len(fordeling[navn])}}
        ny_sha, verificeret = _tjek_manifest_bytes(data, kaede, s, profil, pakke_sha,
                                                   hashlib.sha256(data).hexdigest(), pakke)
        ud[navn] = (afledt, ny_sha, verificeret["operations"])
        afledte[navn] = {"original_manifest_sha256": filsha, "afledt_manifest_sha256": ny_sha,
                         "manifest_content_sha256": ny["manifest_content_sha256"], "sti": str(afledt),
                         "holdt": fordeling[navn]}
    if afledte:
        krydstjek["afledte_manifester"] = afledte
    if sprunget:
        krydstjek[TRIN_SPRUNGET] = sprunget
    return ud


def koer_kaede(sti: Path, *, modus: str, runner: Runner = standard_runner, psql: PsqlKalder = standard_psql,
               stop_foer_s4: bool = False, s3_manifester=(), s3_pakke_sha=None, fase1_sha=None, fase2_sha=None,
               krydstjek_afgoerelser=None, krydstjek_afgoerelser_sha=None, s3_sha_valgfri: bool = False, lokal_kopi: bool = False) -> dict:
    """Kør kæden. Returnerer {"status": "faerdig"|"klar_til_s3"|"stoppet"|"venter_paa_manifest"|"venter_paa_autorisation"
    |"venter_paa_krydstjek", "trin": [...], "stoppet_ved"?, "fejl"?, "krydstjek"?}. En KaedeFejl betyder, at intet er
    kørt. Med S3-kontrol (--apply til og med S4) kræves krydstjekket mellem S3 og S4; ``venter_paa_krydstjek`` stopper
    kæden, så længe en afviger ikke er afgjort i den godkendte afgørelsesfil (``hold_tilbage`` / ``par_forkert``)."""
    _krav(modus in ("dry-run", "apply"), "KAEDE_MODUS_UGYLDIG", modus)
    _krav(not stop_foer_s4 or modus == "apply", "KAEDE_MODUS_UGYLDIG", "--stop-foer-s4 kræver --apply")
    sti = Path(sti)
    basis = sti.parent
    _brug_fejlmappe(basis)
    kaede, filer = _godkendt_kaede(sti, fase1_sha, fase2_sha)
    profiler = {s["navn"]: _profil_for_trin(basis, s) for s in kaede["steps"]}
    pakke = _pakke_for_kaeden(basis, kaede, profiler, lokal_kopi)
    pakke_sha = package_sha256(pakke)
    s3_profiler = _registrerede_s3_profiler(basis, pakke, filer)
    krav_s3 = modus == "apply" and bool(s3_profiler) and not stop_foer_s4
    # --rygrad kræver --s3-pakke-sha256 og --s3-manifest (til godkendelsen) også i en tør kørsel; kæden bruger dem kun ved S3-kontrol.
    til_l1b = s3_sha_valgfri and not stop_foer_s4
    _krav(krav_s3 or not ((s3_manifester and not til_l1b) or (s3_pakke_sha and not til_l1b)
                          or krydstjek_afgoerelser or krydstjek_afgoerelser_sha), "KAEDE_MODUS_UGYLDIG",
          "S3-kontrol kræver registrerede S3-profiler, --apply og kørsel frem til S4")
    rapport: list[dict] = []
    s1_records: dict[str, set] = {}
    s3_batches = {}
    krydstjek: dict = {}
    #: S4-placeringstrinnene efter porten: {trinnavn: (manifeststi, filsha, operationer) | None (sprunget)}.
    s4_placering: dict = {}

    def stop(status: str, s: dict, fejl: "str | None" = None) -> dict:
        ud = {"status": status, "trin": rapport, "stoppet_ved": s["navn"]}
        if fejl is not None:
            ud["fejl"] = fejl
        if s3_batches:
            ud["s3_batch_ids"] = s3_batches
        if krydstjek:
            ud["krydstjek"] = krydstjek
        return ud

    for s in kaede["steps"]:
        if stop_foer_s4 and s["klasse"] == "header_evidence":
            return stop("klar_til_s3", s)
        if krav_s3 and s["klasse"] == "header_evidence" and not s3_batches:
            try:
                _krav(s3_pakke_sha != pakke_sha, "KAEDE_S3_GRUNDLAG_AFVIGER")
                s3_batches = _s3_replay(kaede, s3_profiler, s3_manifester, s3_pakke_sha, s1_records, runner)
                # Porten tester det, S4 skriver: alle placeringstrin verificeres nu, og bytes holdes i hukommelsen.
                placeringstrin = {}
                for ps in kaede["steps"]:
                    if ps["klasse"] != "record_placement":
                        continue
                    if "preview_sha256" not in ps:
                        return stop("venter_paa_manifest", ps)
                    try:
                        rå = (basis / ps["manifest"]).read_bytes()
                    except OSError:
                        raise KaedeFejl("KAEDE_MANIFEST_AFVIGER", ps["navn"]) from None
                    placeringstrin[ps["navn"]] = _tjek_manifest_bytes(
                        rå, kaede, ps, profiler[ps["navn"]], pakke_sha, filer[ps["manifest"]], pakke)
                krydstjek = _krydstjek(basis, filer, kaede, pakke, placeringstrin, psql,
                                       krydstjek_afgoerelser, krydstjek_afgoerelser_sha, lokal_kopi)
                if krydstjek["afviger"]:
                    return stop("venter_paa_krydstjek", s)
                # Et »hold_tilbage« uden en aktuel afvigelse ville lade S4 placere posten alligevel.
                # Er filen allerede bundet, er S4 passeret, og filen kan ikke rettes: et `par_forkert`, hvis afvigelse er væk, vises så kun i rapporten.
                gamle = krydstjek["forældede_afgoerelser"]
                if (basis / KRYDSTJEK_BUNDET).exists() and laes_krydstjek_bundet(basis) == krydstjek_afgoerelser_sha:
                    gamle = krydstjek["forældede_hold_tilbage"]
                _krav(not gamle, "KAEDE_KRYDSTJEK_SVAR_FORAELDET", f"{len(gamle)} svar i krydstjekkets afgørelsesfil passer ikke til en aktuel afvigelse og ville "
                      f"ikke få virkning, fx {', '.join(map(vis_noegle, gamle[:3]))}; fjern dem, eller svar igen på den aktuelle afvigelse")
                _bind_krydstjek(basis, krydstjek_afgoerelser_sha)
                s4_placering = _forbered_placeringstrin(
                    basis, kaede, placeringstrin, krydstjek["hold_tilbage"], profiler, pakke_sha, pakke,
                    None if krydstjek_afgoerelser is None else Path(krydstjek_afgoerelser).parent, krydstjek)
            except KaedeFejl as fejl:
                return stop("stoppet", s, str(fejl))
        manifeststi = basis / s["manifest"]
        if "preview_sha256" not in s:
            return stop("venter_paa_manifest", s)
        if s["navn"] in s4_placering and s4_placering[s["navn"]] is None:
            # Alle trinnets placeringer er holdt tilbage: trinnet køres ikke (et tomt manifest kan ikke autoriseres).
            rapport.append({"navn": s["navn"], "klasse": s["klasse"], "proeve": None, "exit": None,
                            "status": TRIN_SPRUNGET})
            continue
        try:
            profil = profiler[s["navn"]]
            if s["navn"] in s4_placering:
                # Verificeret ved porten (originalen) eller afledt af de verificerede bytes; læses ikke igen.
                manifeststi, filsha, operations = s4_placering[s["navn"]]
            else:
                filsha, operations = _tjek_manifest(manifeststi, kaede, s, profil, pakke_sha, filer[s["manifest"]],
                                                    pakke)
            if krav_s3 and s["klasse"] == "source_evidence":
                art = profil["fordeling"]["observation_kind"]
                keys = [o.get("source_record_key") for o in operations]
                _krav(art in S3_ARTER and art not in s1_records and all(isinstance(k, str) and k for k in keys)
                      and len(set(keys)) == len(keys), "KAEDE_S3_GRUNDLAG_AFVIGER")
                s1_records[art] = set(keys)
        except KaedeFejl as fejl:
            return stop("stoppet", s, str(fejl))
        basis_argv = ["--manifest", str(manifeststi), "--manifest-sha256", filsha, "--preview-sha256", s["preview_sha256"]]
        # Prøven: databasen afgør, om trinnet er færdigt (already_applied) eller ville skrive (finalized, rullet tilbage).
        kode, stdout, stderr = runner([*basis_argv, "--dry-run"])
        proeve = _runner_status(stdout)
        post = {"navn": s["navn"], "klasse": s["klasse"], "proeve": proeve, "exit": kode, "status": proeve}
        rapport.append(post)
        if _gammel_koersel(kode, stderr):   # Å6: L1a er skelet; trinnet er færdigt i en tidligere kørsel
            post["status"] = SKELET_GAMMEL_STATUS
            continue
        if kode != 0 or proeve not in PROEVE_STATUS:
            return stop("stoppet", s, _fejllinje(kode, proeve, stderr))
        if proeve == "already_applied" or modus == "dry-run":
            continue
        if "authorization" not in s:
            post["status"] = None
            return stop("venter_paa_autorisation", s)
        kode, stdout, stderr = runner([*basis_argv, "--apply", "--authorization",
                                       json.dumps(s["authorization"], separators=(",", ":"))])
        status = _runner_status(stdout)
        post.update(exit=kode, status=status)
        if kode != 0 or status not in OK_STATUS:
            return stop("stoppet", s, _fejllinje(kode, status, stderr))
    resultat = {"status": "faerdig", "trin": rapport}
    if s3_batches:
        resultat["s3_batch_ids"] = s3_batches
    if krydstjek:
        resultat["krydstjek"] = krydstjek
    return resultat


# --- 7b L1b Task 20h: dispositionerne, afledt af L1b's afgørelsespakke (delt af kæden og byg_godkendelse_input.py) -----------------------
DISP_KORT = "kort"
PRAEDIKATER = ("hovedpost", "aegteskab", "klausul", "vielse_konfidens", "samme_person")
#: Et barn og en forælder, der kun er parret af navne i teksten (ingen børneklausul): familien kan ikke skrives med det par (B37r). Redaktørens
#: eneste svar lader barnet blive oprettet uden forælderled; leddet laves i Redaktionen bagefter (rapportens `opgaver`).
NAVNEPAR_KORT = "navnepar"
NAVNEPAR_VALG = "uden_foraelder_i_importen"
VIELSE_RE = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}#[0-9a-f]{64}")
KLAUSUL_VALG_RE = re.compile(r"(ikke_aegteskab|overset_godkendt)-([1-9][0-9]{0,5})")


def _kanonisk(obj) -> str:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def disposition_element(praedikat: str, noegle: str, valg: str, begrundelse: "str | None" = None) -> dict:
    """Previewelementet (klasse disposition) for en redaktørafgørelse; ValueError med en tekst, hvis valget ikke passer til arten. Kun `samme_person`
    bruger afgørelsens begrundelse: den kommer til at stå på forbindelsen."""
    if praedikat == "hovedpost":
        g = {"art": "hovedpost", "noegle": noegle, "valg": None, "grund": valg}
        n = {"art": "hovedpost", "noegle": noegle}
    elif praedikat == "aegteskab":
        g = {"art": "aegteskab", "noegle": noegle, **({"valg": "familie", "grund": None} if valg == "familie"
                                                      else {"valg": "disposition", "grund": valg})}
        n = {"art": "aegteskab", "noegle": noegle}
    elif praedikat == "vielse_konfidens":
        g = {"art": "vielse_konfidens", "noegle": noegle, "valg": valg, "grund": None}
        n = {"art": "vielse_konfidens", "noegle": noegle}
    elif praedikat == "samme_person":
        g = {"art": "samme_person", "noegle": noegle, "valg": valg, "grund": begrundelse}
        n = {"art": "samme_person", "noegle": noegle}
    else:
        m = KLAUSUL_VALG_RE.fullmatch(valg)
        if m is None:
            raise ValueError("klausulvalget er ikke ikke_aegteskab-<n> eller overset_godkendt-<n>")
        g = {"occurrence_key": noegle, "grund": m.group(1), "daekker": int(m.group(2))}
        n = {"art": "aegteskab", "noegle": "klausul:" + noegle}
    element = {"dependency_class": "disposition", "noegle": n, "grundlag": g}
    try:   # byggerne er autoriteten på, hvad et gyldigt grundlag er (valg, grund, nøgleform)
        (bim.byg_klausul_disposition if praedikat == "klausul" else bim.byg_disposition)(element, None, {})
    except bim.ManifestFejl as fejl:
        raise ValueError(str(fejl)) from None
    return element


#: De svar, kæden læser i L1b-pakken: (klasse, nøglens felter) -> hvad svaret er. Et svar af en anden art eller klasse har ingen læser.
SVAR = {(kg.GATE_KLASSE, ("klasse", "persona_key")): "identitet", ("person_from_persona", ("klasse", "record_key")): "doedskort",
        ("person_from_persona", ("klasse", "persona_key")): "doedskort_aegtefaelle", ("disposition", ("klasse", "record_key")): "slaegt",
        ("koen_rule", ("klasse", "persona_key")): "koen", **{("disposition", ("klasse", "praedikat", "record_key"), p): p for p in (*PRAEDIKATER, NAVNEPAR_KORT)}}


#: Svarpakkens felt om, hvor svarene kommer fra: {proeve, svarfiler, segl_sha256}. `proeve` gælder hele pakken: mindst én svarfil er et forslag, som ingen har
#: godkendt. Det afgøres her og aldrig af begrundelsernes tekst: et sådant forslag kan også virke gennem et hak eller et afledt svar.
SVARKILDE = "svarkilde"


def _svarsegl(pakke: dict) -> str:
    """Binder feltet til resten af pakken, så det hverken kan ændres eller flyttes til andre svar, uden at det ses."""
    return hashlib.sha256(_kanonisk({**pakke, SVARKILDE: {k: v for k, v in pakke[SVARKILDE].items() if k != "segl_sha256"}}).encode("utf-8")).hexdigest()


def forsegl_svarpakke(pakke: dict, *, proeve: bool, svarfiler: "list[str]") -> dict:
    """Pakken med feltet `svarkilde`; `svarfiler` er svarfilernes sha256 i den rækkefølge, de blev læst."""
    ud = {**pakke, SVARKILDE: {"proeve": proeve, "svarfiler": list(svarfiler)}}
    return {**ud, SVARKILDE: {**ud[SVARKILDE], "segl_sha256": _svarsegl(ud)}}


def tjek_svarpakke(pakke: dict, lokal_kopi: bool) -> None:
    """Uden for en lokal kopi tager kæden kun svar fra en forseglet pakke (kort_ark.py indlaes), og aldrig en prøve. En pakke uden svar må mangle feltet:
    den bruges, til kæden stiller de første kort."""
    if SVARKILDE not in pakke:
        _krav(lokal_kopi or not pakke["afgoerelser"], "KAEDE_SVARKILDE_MANGLER", "pakken siger ikke, hvor svarene kommer fra; lav den med kort_ark.py indlaes")
        return
    k = pakke[SVARKILDE]
    _krav(isinstance(k, dict) and set(k) == {"proeve", "svarfiler", "segl_sha256"} and type(k["proeve"]) is bool and isinstance(k["svarfiler"], list)
          and all(isinstance(s, str) and HEX64.fullmatch(s) for s in k["svarfiler"]) and k["segl_sha256"] == _svarsegl(pakke),
          "KAEDE_SVARKILDE_BRUDT", "pakken er ændret, siden kort_ark.py skrev den")
    _krav(lokal_kopi or not k["proeve"], "KAEDE_FORSLAG_IKKE_GODKENDT", "pakken bygger på et forslag, som ingen har godkendt; den kan kun bruges med --lokal-kopi")


def svar_i_pakken(pakke: dict) -> list:
    """[(hvad, nøgle, valg)] for pakkens svar. Et svar, intet trin læser, stopper: det ville ellers blive overset."""
    ud = []
    for a in pakke["afgoerelser"]:
        n = a["noegle"]
        form = (n.get("klasse"), tuple(sorted(n)), *([n["praedikat"]] if "praedikat" in n else []))
        noegle = n.get("record_key", n.get("persona_key"))
        _krav(a["art"] == DISP_KORT and form in SVAR, "KAEDE_SVAR_UDEN_LAESER", f"intet trin i L1b læser svaret for {vis_noegle(noegle)} "
              "(arten eller nøglens klasse er ikke et af kædens kort); fjern det, eller læg det i den rigtige afgørelsesfil")
        ud.append((SVAR[form], noegle, a["valg"]))
    return ud


def vis_noegle(noegle: Any) -> str:
    """En nøgle til en fejlbesked. Pakken er skrevet i hånden, så et felt kan rumme en passage fra bogen: den gengives ikke."""
    return noegle if isinstance(noegle, str) and re.fullmatch(r"\S{1,200}", noegle) else "(en nøgle med mellemrum eller forkert form)"


def dispositioner_fra_afgoerelser(pakke: dict, kp: dict, eksport: "dict | None") -> list:
    """Redaktørens dispositionselementer fra L1b's afgørelsespakke (se byg_godkendelse_input's doc). Sorteret på (art, nøgle). Med en
    krydstjek-`eksport` tjekkes også, at nøglerne findes i den (værktøjet); kæden har ingen eksport og tjekker kun valg, profil og sha (V1)."""
    _krav({"profile_id": kp["profile_id"], "profile_sha256": kp["profile_sha256"]} in pakke["profiles"], "KAEDE_PROFIL_AFVIGER",
          "rygradsprofilen står ikke i afgørelsespakken med samme sha")
    records = None if eksport is None else {r["record_key"] for r in eksport["records"]}
    occurrences = None if eksport is None else {r["occurrence_key"] for r in eksport["records"]}
    ud = []
    for a in pakke["afgoerelser"]:
        noegle = a["noegle"]
        if noegle.get("klasse") != "disposition" or "praedikat" not in noegle or noegle["praedikat"] == NAVNEPAR_KORT:
            continue   # slægtskortene (uden praedikat), navnepar-kortene og andre klasser hører til kæden
        hvor = f"{noegle.get('record_key')!r}/{noegle['praedikat']}"
        _krav(a["art"] == DISP_KORT and set(noegle) == {"record_key", "praedikat", "klasse"} and noegle["praedikat"] in PRAEDIKATER,
              "BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: en disposition er et kort med nøglen {{record_key, praedikat, klasse}}")
        _krav(a["profile_id"] == kp["profile_id"], "BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: afgørelsen hører til en anden profil")
        p, k = noegle["praedikat"], noegle["record_key"]
        _krav(a["input_sha256"] == input_sha256(DISP_KORT, {"art": p, "noegle": k}), "BYG_INPUT_DISPOSITION_FORAELDET",
              f"{hvor}: input_sha256 er ikke kortets")
        maal = bim.SAMME_PERSON_VALG_RE.fullmatch(a["valg"]) if p == "samme_person" and isinstance(a["valg"], str) else None
        _krav(eksport is None or {"hovedpost": k in records, "samme_person": k in records and (maal is None or maal.group("post") is None or maal.group("post") in records), "klausul": k in occurrences,
                                  **dict.fromkeys(("aegteskab", "vielse_konfidens"), VIELSE_RE.fullmatch(k) is not None)}[p],
              "BYG_INPUT_DISPOSITION_UKENDT_NOEGLE",
              f"{hvor}: " + ("nøglen har ikke formen <uuid>#<hex64> (om en vielse med nøglen findes, tjekkes ikke)" if p in ("aegteskab", "vielse_konfidens")
                             else "nøglen findes ikke i krydstjekkets eksport"))
        _krav(p not in ("vielse_konfidens", "samme_person") or bool(kp.get("valg")), "BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: profilen har ikke valgt en ældre udgaves regler")
        try:
            ud.append(disposition_element(p, k, a["valg"], a.get("begrundelse")))
        except ValueError as fejl:
            raise KaedeFejl("BYG_INPUT_DISPOSITION_UGYLDIG", f"{hvor}: {fejl}") from None
    return sorted(ud, key=lambda e: (_kanonisk(e["noegle"]), _kanonisk(e["grundlag"])))



# --- 7b L1b Task 20e: rygradsdriveren -----------------------------------------------------------------------------------
# Kører L1b-trinnene efter L1a-kæden (kaldes efter koer_kaede). Hvert runner-trin: udvælger (psql) -> åbne kort -> manifest
# (bim.build_manifest, ét pr. trin med trinnets klasser) -> prøve -> autorisation -> apply. Se delplanen §3 20e.
# Udsted autorisationen til det frosne manifest (`venter_paa_autorisation` viser dets sha), og kør igen inden for 10 minutter: prøven gentages ikke.

RYGRAD_PROFIL = "profiler/rygrad.json"             #: rygradsprofilen, relativt til kædefilen; dens sha står i afgørelsespakken
RYGRAD_AUTORISATIONER = "rygrad-autorisationer.json"   #: {"<trinnavn>": {"manifest_sha256": hex64, "authorization": {"id": uuid}}}
RYGRAD_MAPPE = "rygrad"
IMPORT_STATUS_TILLADT = ("forberedt", "delvist skrevet")
KORT_ARTER = ru.KORT_ARTER
#: Gyldige valg pr. kortart (som kandidatgate.aabne_kort kræver et gyldigt valg): et kort lukkes kun af et af dem.
#: Identitetskortets valg er kg.VALG eller `kort_samme:<person_id>` (kg.valg_gyldigt, delplan §8).
#: Å7: køn-kortet har ét valg. Slægtskortets valg er en struktur-slug (disposition, se tjek_kort). Dækning lukkes aldrig af et kort.
KORT_VALG = {"identitet": tuple(kg.VALG), "doedsgrundlag": ("afdoed", bim.KAN_LEVE, *sorted(bim.SPRING_VALG)), "koen": ("lad_staa_tom",),
             "disposition": (*sorted(bim.SKRIV_VALG), *sorted(bim.SPRING_VALG)), "daekning": ()}
NAVNEPAR_KONTROL = "navnepar_kontrol.sql"   #: læse-kun: navneparrenes record_keys, som ikke er records i importen
ANVENDT_SQL = "rygrad_anvendt.sql"   #: læse-kun: er et frosset manifest allerede skrevet
PROEVET_VED_FRYSNING = "ved_frysningen"   #: rapportens `proeve`, når det frosne, autoriserede manifest ikke prøves igen
MAALPERSON_KONTROL = "maalperson_kontrol.sql"   #: læse-kun: kort_samme-personer, som ikke er registreret som afdøde
BOERNEKLAUSUL_KONTROL = "boerneklausul_kontrol.sql"   #: læse-kun: de børneklausuler, S8 ikke kan finde i klausulobservationerne
NAVNEPAR_TEKSTER = "navnepar_tekster.sql"   #: læse-kun: bogens tekst til de to poster på navnepar-kortet
NAVNEPAR_KORT_FIL = "navnepar-kort.json"   #: de åbne navnepar-kort med bogens tekst, i prøvemappen (0600)
NAVNEPAR_MAKS = 100_000   #: bytes: navneparrene gives udvælgeren som ét `psql -v` (en enkelt argv-streng har et loft på 128 KiB)
INDEKS = "index.json"                              #: i k<n>/: {filnavn: {fil_sha256, pakke_sha256?, registreret?, input_sha256?}} for de frosne filer
#: `red_record_identity_candidates`' `p_run` har præcis disse nøgler (schema.sql, IDENTITY_CANDIDATE_RUN_INVALID); import-gate udsender dem.
REGISTRERING_RUN_NOEGLER = frozenset({"config", "generator_version", "input_sha256", "input_spec", "source_id"})
#: Relationspersonaernes batchprofil (skelet, egen profil; bim.PROFILSKEMA_KLASSE kender den ikke, driveren bærer den selv til trinnet),
#: relativt til kædefilen som rygradsprofilen; dens sha skal stå i afgørelsespakken.
RELATIONSPERSONA_PROFIL = "profiler/relationspersona.json"
KANDIDAT_SKRIVER = HER.parents[3] / "packages" / "identity-candidates" / "sql" / "write-candidates.sql"
#: Udvælgerens data, tillægget er bygget af (frosset ved siden af manifestet, 0600): ægtefællernes dødsgrundlag, navn og klausultekst.
TILLAEG_GRUNDLAG = "tillaeg-grundlag.json"
#: Ægtefællernes åbne dødskort med bogens klausultekst, i prøvemappen (0600). Uddata og fejl nævner kun filens sti.
TILLAEG_KORT = "tillaeg-kort.json"
#: Det samme for hovedgodkendelsen: {udvaelg: udvælgerens data, par: inputfilens forældrepar} ved siden af manifestet, og hovedposternes åbne
#: dødskort med bogens tekst i prøvemappen (0600).
MAAL = "maal.json"   #: i k<n>/: den database (rygrad_tilstand.sql: maal) og den kørselsform (lokal_kopi), tilstanden er lavet med
GODKENDELSE_GRUNDLAG = "godkendelse-grundlag.json"
GODKENDELSE_KORT = "godkendelse-kort.json"
#: Bogens tekst til de ægteskabsmarkører, ingen fortolkning eller disposition dækker, i prøvemappen (0600).
GODKENDELSE_HULLER = "godkendelse-huller.json"
#: Vagterne for den første import i prod. DDL'en (`import-l1b-rester`) er i prod siden 22/12, men når importen har registreret sin første
#: kandidatkørsel dér, kan blokken ikke længere rulles tilbage. Runbooken 2026-12-20-7b-l1b-import-ddl.md §8.4 kræver derfor projektejerens
#: særskilte ja, før de to konstanter sættes til True. Mod en lokal kopi åbner `--lokal-kopi` begge (lokal_kopi.py) uden at røre dem.
TILLAEG_UNDERSTOETTET = False
GATE_REGISTRERING_UNDERSTOETTET = False
#: Trinrækkefølgen (Å3; dispositionerne samles i godkendelsen, så de har intet eget trin). `udvaelger` er en læse-kun SQL-fil fra 20g.
#: STUB: RYGRAD_TRIN's klasser valideres ikke mod KAEDE_KLASSER (KAEDE_KLASSE_UKENDT gælder kun L1a-kædefilens trin, :290);
#: de bindes af rygradsprofilen og bim.build_manifest (delplan §8).
RYGRAD_TRIN: tuple = (
    {"navn": "klynge-a", "art": "gate", "led": "A"},
    {"navn": "godkendelse", "art": "runner", "klasser": ("import_godkendelse",), "form": "godkendelse",
     "udvaelger": "udvaelg_godkendelse.sql"},
    {"navn": "accept", "art": "runner", "klasser": ("interpretation_accept",), "form": "elementer",
     "udvaelger": "udvaelg_accept.sql"},
    {"navn": "s5", "art": "runner", "klasser": ("person_from_persona",), "form": "elementer",
     "udvaelger": "udvaelg_person_from_persona.sql"},
    {"navn": "identitetsregel", "art": "runner", "klasser": ("identity_rule",), "form": "elementer",
     "udvaelger": "udvaelg_identitetsregel.sql"},
    {"navn": "s7a", "art": "runner", "klasser": ("fact_create",), "form": "elementer", "udvaelger": "udvaelg_fact_create.sql"},
    {"navn": "koen", "art": "runner", "klasser": ("koen_rule",), "form": "elementer", "udvaelger": "udvaelg_koen_rule.sql"},
    # Relationspersonaer har deres egen profil (20g, RELATIONSPERSONA_PROFIL) og et færdigt skelet-manifest fra udtrækket: ingen SQL-udvælger
    # (manifestet kan ikke vælges i SQL), men en pinnet fil (--relationspersona-manifest).
    {"navn": "relationspersona", "art": "runner", "klasser": ("relation_persona",), "form": "manifest", "fil": "relationspersona"},
    {"navn": "aegtefaelle-navn", "art": "runner", "klasser": ("spouse_name",), "form": "elementer",
     "udvaelger": "udvaelg_spouse_name.sql"},
    {"navn": "aegtefaelle-accept", "art": "runner", "klasser": ("interpretation_accept",), "form": "elementer",
     "udvaelger": "udvaelg_relationspersona_accept.sql"},
    {"navn": "klynge-b", "art": "gate", "led": "B"},
    {"navn": "tillaeg", "art": "runner", "klasser": ("import_godkendelse",), "form": "tillaeg",
     "udvaelger": "udvaelg_tillaeg.sql", "tillaeg": True},
    # Tillæggets klynge- og kort_samme-ægtefæller bindes, før S6 opretter resten (samme udvælger: den tager alle afgjorte uden identitet).
    {"navn": "identitetsregel-aegtefaelle", "art": "runner", "klasser": ("identity_rule",), "form": "elementer",
     "udvaelger": "udvaelg_identitetsregel.sql"},
    {"navn": "s6", "art": "runner", "klasser": ("spouse_create",), "form": "elementer", "udvaelger": "udvaelg_spouse_create.sql"},
    {"navn": "s7a-aegtefaelle", "art": "runner", "klasser": ("fact_create",), "form": "elementer",
     "udvaelger": "udvaelg_fact_create_aegtefaelle.sql"},
    {"navn": "daekning", "art": "daekning"},
    {"navn": "s8-familie", "art": "runner", "klasser": ("family_create", "interpretation_accept", "family_marriage"),
     "form": "elementer", "udvaelger": "udvaelg_familie.sql"},
    {"navn": "s8-medlemskab", "art": "runner", "klasser": ("membership_create",), "form": "elementer",
     "udvaelger": "udvaelg_membership_create.sql"},
    {"navn": "skrevet", "art": "skrevet"},
)
#: Samme person i to poster: forbindelserne skrives, når begge personer findes, og før dækningen, som regner en manglende forbindelse for et hul. Trinnet
#: findes kun, når pakken har en sådan afgørelse, og har sit eget nummer, så de andre trins filer hedder det samme med og uden.
SAMME_SOM_TRIN = {"navn": "samme-som", "art": "runner", "klasser": ("samme_som",), "form": "elementer", "udvaelger": "udvaelg_samme_som.sql"}
SAMME_SOM_NR, SAMME_SOM_FOER = 90, "daekning"


def standard_gate(eksport: dict, led: str, taerskler: dict) -> dict:
    """import-gate (node) for en eksport med profilens tærskler (`taerskler` = kaedeprofil["gate"]). Eksporten rummer fornavne:
    den skrives privat i en midlertidig mappe, som slettes. npm får et miljø uden databaseforbindelsen (PG*, DATABASE_URL)."""
    miljoe = {k: v for k, v in os.environ.items() if not k.startswith(("PG", "SUPABASE_")) and k != "DATABASE_URL"}
    with tempfile.TemporaryDirectory() as mappe:
        inp, ud = Path(mappe) / "input.json", Path(mappe) / "gate.json"
        try:
            write_private_replace(inp, json.dumps(eksport, ensure_ascii=False))
        except (PrivateIOError, OSError) as fejl:
            raise KaedeFejl("KAEDE_GATE_FEJL", f"led {led}: {type(fejl).__name__}") from None
        r = subprocess.run(["npm", "run", "cli", "-w", "@daa/identity-candidates", "--", "import-gate", "--input", str(inp),
                            "--led", led, "--kandidat", taerskler["kandidat"], "--sikker", taerskler["sikker"], "--out", str(ud)],
                           capture_output=True, text=True, cwd=HER.parents[3], env=miljoe)
        if r.returncode != 0:
            raise KaedeFejl("KAEDE_GATE_FEJL", f"led {led}: exit {r.returncode}{_fejlkoder(r.stderr)}")
        return _laes_json(ud, "KAEDE_GATE_FEJL")


def _psql_json(psql: PsqlKalder, fil: Path, variabler: dict, kode: str, hvad: str) -> Any:
    """psql-uddata som JSON; kun fejlkoder bringes videre (_fejlkoder), stdout aldrig (kan rumme navne)."""
    try:
        exitkode, stdout, stderr = psql(fil, variabler)
    except (OSError, UnicodeError) as fejl:
        raise KaedeFejl(kode, f"{hvad}: {type(fejl).__name__}") from None
    if exitkode != 0:
        raise KaedeFejl(kode, f"{hvad}: psql exit {exitkode}{_fejlkoder(stderr)}")
    try:
        strict_json_loads(stdout)
        return json.loads(stdout)
    except (ValueError, TypeError):
        raise KaedeFejl(kode, f"{hvad}: psql-uddata er ikke JSON") from None


def _skriv_rygrad(sti: Path, data: "str | bytes") -> None:
    try:
        write_private_replace(sti, data)
    except (OSError, PrivateIOError) as fejl:
        raise KaedeFejl("KAEDE_RYGRAD_SKRIV_FEJL", f"{sti.name}: {type(fejl).__name__}") from None


class _Venter(Exception):
    """Kæden stopper med denne status (venter_paa_<art>, venter_paa_autorisation, stoppet)."""

    def __init__(self, status: str, **ekstra):
        self.status, self.ekstra = status, ekstra
        super().__init__(status)


def _mappe(sti: Path) -> None:
    """Opret `sti` og alle manglende mellemmapper med 0o700 (Path.mkdir(parents=True, mode=…) sætter kun mappen yderst)."""
    try:
        for p in reversed([q for q in (sti, *sti.parents) if not q.exists()]):
            p.mkdir(mode=0o700, exist_ok=True)
    except OSError as fejl:
        raise KaedeFejl("KAEDE_RYGRAD_SKRIV_FEJL", f"{sti.name}: {type(fejl).__name__}") from None


def _input_sha_gyldig(d: Any) -> bool:
    """Indeksets `input_sha256`: {navn: hex64 | [hex64, ...]} (V-a)."""
    ok = lambda v: isinstance(v, str) and HEX64.fullmatch(v) is not None   # noqa: E731
    return isinstance(d, dict) and all(isinstance(k, str) and (ok(v) or (isinstance(v, list) and all(ok(x) for x in v)))
                                       for k, v in d.items())


def _laes_tilstand(psql: PsqlKalder, import_id: str) -> dict:
    """Importens kørsel og status og den database, der svarer: {import_id, koersel, status, maal}."""
    t = _psql_json(psql, HER / "rygrad_tilstand.sql", {"import_id": import_id}, "KAEDE_TILSTAND_UGYLDIG", "tilstand")
    _krav(isinstance(t, dict) and set(t) == {"import_id", "koersel", "status", "maal"} and t["import_id"] == import_id
          and _heltal(t["koersel"]) and t["koersel"] > 0 and isinstance(t["status"], str) and _maal_gyldigt(t["maal"]),
          "KAEDE_TILSTAND_UGYLDIG")
    return t


def _tjek_maal(frossen: Path, maal: dict) -> None:
    """Den frosne tilstand (gate, svar, godkendelser) i k<n>/ må kun bruges mod den database og i den kørselsform, den er lavet med: en øvelse med
    --lokal-kopi må aldrig blive til en import i prod. Kaldes, før noget læses fra eller skrives til mappen. En mappe med indhold, men uden
    gyldig binding, opgraderes ikke. Fejlen nævner kun felternes navne."""
    if not frossen.exists() or not any(frossen.iterdir()):
        return
    sti = frossen / MAAL
    _krav(sti.is_file(), "KAEDE_FROSSEN_AFVIGER", f"{RYGRAD_MAPPE}/{frossen.name} har ingen {MAAL} og kan ikke bindes til en database; brug en ny kædemappe")
    gemt = _laes_json(sti, "KAEDE_FROSSEN_AFVIGER")
    _krav(isinstance(gemt, dict) and set(gemt) == set(maal), "KAEDE_FROSSEN_AFVIGER", f"{MAAL} er ugyldig")
    afviger = sorted(k for k in maal if gemt[k] != maal[k])
    _krav(not afviger, "KAEDE_FROSSEN_AFVIGER", f"{RYGRAD_MAPPE}/{frossen.name} er lavet mod en anden database eller i en anden kørselsform "
          f"({', '.join(afviger)} afviger) og genbruges aldrig; brug en ny kædemappe til dette mål")


def _sprunget_gyldig(v: Any) -> bool:
    """{klasse: {grund: antal}} med faste ord (rapportens `sprunget_over`)."""
    ord_ = lambda x: isinstance(x, str) and re.fullmatch(r"[a-z0-9_]+", x) is not None  # noqa: E731
    return isinstance(v, dict) and all(ord_(k) and isinstance(g, dict) and all(ord_(n) and _heltal(a) and a > 0 for n, a in g.items()) for k, g in v.items())


def _navnepar_variabel(navnepar: list) -> str:
    ud = json.dumps(navnepar, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    _krav(len(ud.encode("utf-8")) <= NAVNEPAR_MAKS, "KAEDE_GODKENDELSE_INPUT_UGYLDIG", "navnepar er for stor til psql -v")
    return ud


def _navnepar_noegle(par: dict) -> dict:
    return {"record_key": f"{par['barn']}:{par['foraelder']}", "praedikat": NAVNEPAR_KORT, "klasse": "disposition"}


def navnepar_sha(par: dict, tekster: dict) -> str:
    """Navnepar-kortets sha: nøglen og begge posters tekst ({record_key: [tekst, ...]}). Også klik-arkets (kort_ark.py)."""
    return input_sha256(DISP_KORT, {"art": NAVNEPAR_KORT, "noegle": _navnepar_noegle(par)["record_key"], "tekster": {k: tekster[par[k]] for k in ("barn", "foraelder")}})


def delte_klausuler(aegtefaeller: list) -> list:
    """[[persona_key, ...]]: de ægtefæller i tillægget, hvis vielser har samme hovedperson og præcis samme klausultekst. Bogen kan have nævnt dem som to
    ægteskaber eller som alternativer (»eller«); det kan teksten ikke afgøre sikkert, så redaktøren får det vist på kortene og i rapporten."""
    grupper: dict = {}
    for a in aegtefaeller:
        for v in a["vielser"]:
            if v["klausul"] is not None and v["hovedperson"] is not None:
                grupper.setdefault((v["hovedperson"], v["klausul"]), set()).add(a["persona_key"])
    return sorted({tuple(sorted(g)) for g in grupper.values() if len(g) > 1})


def _opdel_par(noegle: str, poster: set) -> "tuple[str, str] | None":
    """`<barn>:<forælder>` delt ved det kolon, der giver to af importens poster."""
    return next(((noegle[:i], noegle[i + 1:]) for i, c in enumerate(noegle) if c == ":" and noegle[:i] in poster and noegle[i + 1:] in poster), None)


def _person_af(noegle: str, vaerdi: dict, person_id: "int | None" = None) -> "int | str":
    """Personen, en identitetsrække giver: id'et på den, der findes i forvejen, eller nøglen på den post, importen opretter hende af."""
    return person_id if person_id is not None else vaerdi.get("oprettelsespost", noegle)


def familie_led(raekker: list, doedsgrundlag: list) -> list:
    """Hovedgodkendelsens forældrepar med klausuler, hvor både barn og forælder er med: [{barn, foraelder, personer: (barnets, forælderens), egen_post:
    barnets person er oprettet af barnets egen post, findes: [de af de to, der findes i databasen i forvejen]}], sorteret på parrets nøgle."""
    persona = {d["noegle"]["record_key"]: d["grundlag"]["persona_key"] for d in doedsgrundlag if "record_key" in d["noegle"]}
    ident = {r["noegle"]: r for r in raekker if r["art"] == "identitet"}
    ud = []
    for r in sorted((r for r in raekker if r["art"] == "foraeldre_par" and r["vaerdi"]["klausuler"]), key=lambda r: r["noegle"]):
        delt = _opdel_par(r["noegle"], set(persona))
        if delt is None or any(persona[x] not in ident for x in delt):
            continue
        b, f = (ident[persona[x]] for x in delt)
        personer = tuple(_person_af(x["noegle"], x["vaerdi"], x.get("person_id")) for x in (b, f))
        ud.append({"barn": delt[0], "foraelder": delt[1], "personer": personer, "egen_post": personer[0] == persona[delt[0]],
                   "findes": [x for x in delt if ident[persona[x]]["vaerdi"]["grundlag"] == "kort_samme"]})
    return ud


def familie_fejl(led: list) -> dict:
    """De svar, S8 ville standse på (FAMILY_CREATE_BARN_KONFLIKT), når godkendelsen er låst: {samme_person: [[barn, forælder]], hvor de to er blevet én
    person; to_foraeldre: [[barn, forælder, forælder ...]], hvor barnet ville blive skrevet i mere end én familie (én pr. forælderpost)}."""
    skrives: dict = {}
    for x in led:
        if x["egen_post"] and x["foraelder"] not in x["findes"]:
            skrives.setdefault(x["barn"], []).append(x["foraelder"])
    return {"samme_person": [[x["barn"], x["foraelder"]] for x in led if x["personer"][0] == x["personer"][1]],
            "to_foraeldre": [[b, *f] for b, f in sorted(skrives.items()) if len(f) > 1]}


def _klausuler_pr_foraelder(raekker: list, poster: set) -> dict:
    """{forælder: {barn: klausulerne}} for alle hovedgodkendelsens forældrepar med klausuler."""
    ud: dict = {}
    for r in sorted((r for r in raekker if r["art"] == "foraeldre_par" and r["vaerdi"]["klausuler"]), key=lambda r: r["noegle"]):
        if delt := _opdel_par(r["noegle"], poster):
            ud.setdefault(delt[1], {})[delt[0]] = r["vaerdi"]["klausuler"]
    return ud


def _s8_klausul(boern: dict) -> dict:
    """Familiens ene klausul, som S8 får den: det første barns blandt alle parrene (udvaelg_familie.sql), uden ref."""
    return {f: v for f, v in boern[min(boern)][0].items() if f != "ref"}


def boerneklausuler(raekker: list, doedsgrundlag: list) -> list:
    """[{record_key, persona_key, occurrence_key, char_from, char_to}]: den klausul, S8 sender for hver forælder, den skriver børn hos."""
    persona = {d["noegle"]["record_key"]: d["grundlag"]["persona_key"] for d in doedsgrundlag if "record_key" in d["noegle"]}
    klausul = _klausuler_pr_foraelder(raekker, set(persona))
    skrives = {x["foraelder"] for x in familie_led(raekker, doedsgrundlag) if x["egen_post"] and x["foraelder"] not in x["findes"]}
    return [{"record_key": f, "persona_key": persona[f], **_s8_klausul(klausul[f])} for f in sorted(skrives)]


def familie_udfald(raekker: list, doedsgrundlag: list) -> dict:
    """Hvad S8 gør med hovedgodkendelsens forældrepar, regnet af rækkerne alene, før godkendelsen låses: {opgaver, uens_klausuler}.

    Importen skriver intet på en person, der findes i databasen i forvejen (`kort_samme`), og serveren tager kun et barn fra den post, personen er
    oprettet af. De led udelades (bim.byg_family_create), og `opgaver` er dem, redaktøren laver i Redaktionen: {art: foraelder_mangler, barn, foraelder,
    findes: [de af de to poster, der er bundet til en eksisterende person]}, kun record_keys. Et par med en udtaget part giver ingen opgave, og flere
    poster om samme barn og forælder er ét led. `uens_klausuler` er de forældre, hvis børn, der skrives, ikke deler klausul og ref (byggerens stop
    `flere_klausuler`; klausulen er det første barns blandt alle parrene, som i udvaelg_familie.sql)."""
    poster = {d["noegle"]["record_key"] for d in doedsgrundlag if "record_key" in d["noegle"]}
    skrives: dict = {}
    klausul = _klausuler_pr_foraelder(raekker, poster)
    mangler: dict = {}
    for x in familie_led(raekker, doedsgrundlag):
        if x["egen_post"] and x["foraelder"] not in x["findes"]:
            skrives.setdefault(x["foraelder"], {})[x["barn"]] = x["personer"]
        elif x["personer"] not in mangler or x["egen_post"]:
            mangler[x["personer"]] = {"art": "foraelder_mangler", "barn": x["barn"], "foraelder": x["foraelder"], "findes": x["findes"]}
    faerdige = {led for b in skrives.values() for led in b.values()}
    uens = []
    for foraelder, boern in skrives.items():
        alle = klausul[foraelder]
        uden_ref = lambda k: {f: v for f, v in k.items() if f != "ref"}  # noqa: E731
        faelles = _s8_klausul(alle)
        refs = [next((_kanonisk(k["ref"]) for k in alle[b] if uden_ref(k) == faelles), None) for b in boern]
        if None in refs or len(set(refs)) != 1:
            uens.append(foraelder)
    return {"opgaver": sorted((o for led, o in mangler.items() if led not in faerdige), key=lambda o: (o["barn"], o["foraelder"])), "uens_klausuler": sorted(uens)}


def boern_uden_mor(elementer: list) -> int:
    """Børn, bogen sætter under et nummereret ægteskab, men som ender i en familie uden moren (ukendt nummer, to mulige vielser eller et »nej« til
    vielsen). Kun ældre udgaver har overskrifter; tallet står i rapporten, så et menneske ser det, før familierne fryses."""
    import klassiske_regler   # sen import: modulet bruger build_import_manifest
    fundet = {(e["grundlag"]["record_key"], b["record_key"]) for e in elementer if e["dependency_class"] == "family_create"
              for b in e["grundlag"]["born"] if (b.get("overskrift") or {}).get("nummer") is not None
              and klassiske_regler.barn_ordinal(e["grundlag"]["aegteskaber"], b["overskrift"]["nummer"], b["overskrift"]["navn"]) == 0}
    return len(fundet)


def aegteskab_opgaver(tillaeg: dict, doedsgrundlag: list, gate: "dict | None" = None) -> list:
    """De ægteskaber i tillægget, hvis hovedperson findes i databasen i forvejen: importen kan ikke skrive familien, uanset svaret om ægtefællen. Kun
    antallet pr. post ({art: aegteskab_mangler, post, antal}); et ægteskab, der allerede står i databasen, skal redaktøren blot springe over.
    Med gate B også dem, hvor gaten selv har afgjort, at ægtefællen er en hovedpost, og den post er bundet til en person, der findes i forvejen: ægtefællen
    kan så kun tages ud (MANIFEST_OPRETTELSESPOST_MANGLER). Det sker i klik-arket, hvor gate B er ældre end svarene; kæden eksporterer gate B bagefter."""
    rk = {d["grundlag"]["persona_key"]: d["noegle"]["record_key"] for d in doedsgrundlag if "record_key" in d["noegle"]}
    egne = {m: [p for c in k["egne_kandidater"] for p in c["persona_keys"]] for k in (gate or {}).get("klynger", []) if kg.gatens_valg(k, "B") == "klynge" for m in k["medlemmer"]}
    antal: dict = {}
    for a in tillaeg["aegtefaeller"]:
        for v in a["vielser"]:
            if (tillaeg["hovedposter"].get(v["hovedperson"]) or {}).get("grundlag") == "kort_samme":
                antal.setdefault(rk.get(v["hovedperson"], v["hovedperson"]), set()).add(v["noegle"])
            elif bundet := next((p for p in egne.get(a["persona_key"], []) if (tillaeg["hovedposter"].get(p) or {}).get("grundlag") == "kort_samme"), None):
                antal.setdefault(rk.get(bundet, bundet), set()).add(v["noegle"])
    return [{"art": "aegteskab_mangler", "post": p, "antal": len(n)} for p, n in sorted(antal.items())]


class _Rygrad:
    vaern = bv.Vaern()                    #: de poster, hvis tekst aldrig skrives til et kort (bogtekst_vaern)
    praefiks = ""                         #: profilens persona_key_prefix, når den har valgt en ældre udgaves regler

    def __init__(self, basis, kaede, modus, runner, psql, gate, actor, kp, pakke, s3_pakke_sha, koersel, maal, filer=None, lokal_kopi=False):
        self.basis, self.import_id, self.modus, self.runner, self.psql, self.gate = basis, kaede["import_id"], modus, runner, psql, gate
        self.actor, self.kp, self.pakke, self.s3_pakke_sha, self.koersel = actor, kp, pakke, s3_pakke_sha, koersel
        #: Frosne input fra kommandolinjen: s3_manifester [Path], godkendelse_input (Path, sha), relationspersona (Path, sha).
        self.filer = {"s3_manifester": [], "godkendelse_input": (None, None), "relationspersona": (None, None), **(filer or {})}
        self.lokal_kopi = lokal_kopi   #: psql og runner er lokal_kopi_kald's: vagterne for prod gælder ikke
        self.pakke_a: "dict | None" = None
        self.gates: dict = {}
        self.gate_frossen: dict = {}   #: led -> gaten er læst fra en frossen fil (en tidligere kørsel), ikke eksporteret nu
        self.rapport: list = []
        self.grundlag: dict = {}   #: {filnavn: data} for godkendelsens og tillæggets grundlag, når trinnet er bygget i denne kørsel
        self.til_tillaeg = 0   #: antal `familie`-vielser, hovedgodkendelsen har overladt til tillægget (vises i rapporten)
        self.sprunget: dict = {}   #: trinnets navn -> {klasse: {grund: antal}}: elementer, byggeren (ikke udvælgeren) sprang over
        self.udeladt: dict = {}   #: trinnets navn -> antal poster, udvælgeren udelod (V4; kun et antal, aldrig navne)
        self.familie_opgaver: list = []    #: forældreled til en person, der findes i forvejen (familie_udfald), regnet, før godkendelsen fryses
        self.familie_led: list = []        #: hovedgodkendelsens forældreled (familie_led); tillægget må ikke gifte barn og forælder
        self.aegteskab_opgaver: list = []  #: og ægteskaberne i tillægget (aegteskab_opgaver)
        self.hoveddata: list = []          #: godkendelsens dødsgrundlag: hvilken persona hver hovedpost har
        self.navnepar_svar: list = []   #: [{barn, foraelder, input_sha256}]: de navnepar, redaktøren har besvaret »uden forælder«; de når ikke S8
        self.delte: list = []     #: delte_klausuler for tillæggets ægtefæller (rapporten og kortene)
        self.ukontrolleret = 0    #: tør kørsel: svar om ægtefæller, der ikke er skrevet endnu
        self.ubrugte: dict = {}   #: trinnets navn -> svar i pakken, som et andet svar gør overflødige (de skrives ikke)
        self.frossen = basis / RYGRAD_MAPPE / f"k{koersel}"
        # Et manifest bygges altid i prøvemappen; først efter en prøve (finalized/already_applied) fryses det i `frossen` (kun
        # --apply). En tør kørsel fryser aldrig (et trin bygget uden de forrige anvendt må ikke genbruges), men læser det frosne.
        self.proeve = basis / RYGRAD_MAPPE / f"k{koersel}-proeve"
        self.maal = {**maal, "lokal_kopi": lokal_kopi}
        _tjek_maal(self.frossen, self.maal)
        self.statistik_gammel = modus == "apply"   #: der kan være skrevet, siden databasen sidst fik frisk statistik (frisk_statistik)
        self.autor = self._laes_autorisationer()
        self.indeks = self._laes_indeks()

    def _laes_indeks(self) -> dict:
        sti = self.frossen / INDEKS
        if not sti.exists():
            return {}
        i = _laes_json(sti, "KAEDE_FROSSEN_AFVIGER")
        _krav(isinstance(i, dict) and all(
            isinstance(v, dict) and set(v) <= {"fil_sha256", "pakke_sha256", "registreret", "input_sha256", "sprunget_over"} and "fil_sha256" in v
            and all(isinstance(v[k], str) and HEX64.fullmatch(v[k]) for k in ("fil_sha256", "pakke_sha256") if k in v)
            and isinstance(v.get("registreret", True), bool) and _input_sha_gyldig(v.get("input_sha256", {}))
            and _sprunget_gyldig(v.get("sprunget_over", {})) for v in i.values()),
          "KAEDE_FROSSEN_AFVIGER", f"{INDEKS} er ugyldig")
        return i

    def frys(self, filnavn: str, raa: bytes, **felter) -> Path:
        """Fryser en fil i k<n>/ og dens indeksrække (sha'er). Indekset skrives først: en afbrudt frysning efterlader en
        indeksrække uden fil (filen bygges så igen), aldrig en fil uden indeks."""
        _mappe(self.frossen)
        if any(self.frossen.iterdir()):
            _tjek_maal(self.frossen, self.maal)   # også hvis en anden kørsel har oprettet mappen imens
        else:   # bindingen er mappens første fil
            _skriv_rygrad(self.frossen / MAAL, json.dumps(self.maal, sort_keys=True, ensure_ascii=False))
        self.indeks[filnavn] = {"fil_sha256": hashlib.sha256(raa).hexdigest(), **felter}
        _skriv_rygrad(self.frossen / INDEKS, json.dumps(self.indeks, sort_keys=True, ensure_ascii=False))
        _skriv_rygrad(self.frossen / filnavn, raa)
        return self.frossen / filnavn

    def laes_frossen(self, filnavn: str) -> bytes:
        """Frosne bytes; filens sha skal være den, indekset har fra frysningen."""
        try:
            raa = (self.frossen / filnavn).read_bytes()
        except OSError:
            raise KaedeFejl("KAEDE_FROSSEN_AFVIGER", f"{filnavn}: kan ikke læses") from None
        post = self.indeks.get(filnavn)
        _krav(post is not None and hashlib.sha256(raa).hexdigest() == post["fil_sha256"], "KAEDE_FROSSEN_AFVIGER",
              f"{filnavn}: filen svarer ikke til indekset")
        return raa

    def _laes_autorisationer(self) -> dict:
        sti = self.basis / RYGRAD_AUTORISATIONER
        if not sti.exists():
            return {}
        a = _laes_json(sti, "KAEDE_AUTORISATION_UGYLDIG")
        _krav(isinstance(a, dict) and all(
            isinstance(v, dict) and set(v) == {"manifest_sha256", "authorization"} and isinstance(v["manifest_sha256"], str)
            and HEX64.fullmatch(v["manifest_sha256"]) and isinstance(v["authorization"], dict)
            and set(v["authorization"]) == {"id"} and isinstance(v["authorization"]["id"], str)
            and UUID_RE.fullmatch(v["authorization"]["id"]) for v in a.values()), "KAEDE_AUTORISATION_UGYLDIG")
        return a

    def vars(self, **ekstra) -> dict:
        return {"import_id": self.import_id, "actor": self.actor, **ekstra}

    def trin(self, nr: int, trin: dict) -> None:
        art = trin["art"]
        if art == "gate":
            self.gate_trin(trin)
        elif art == "daekning":
            self.daekning(trin)
        elif art == "skrevet":
            self.skrevet(trin)
        else:
            self.runner_trin(nr, trin)

    # -- kort --------------------------------------------------------------------------------------------------------
    def tjek_kort(self, kort: list) -> None:
        """Et kort er lukket af en afgørelse i pakken (art kort, samme nøgle og input_sha256 og et gyldigt valg for kortets art);
        en forældet eller en med ugyldigt valg lukker det ikke."""
        def gyldigt(art: str, valg: Any) -> bool:
            return isinstance(valg, str) and (valg in KORT_VALG[art] and (valg != bim.KAN_LEVE or valg in bim.doedsvalg(self.kp.get("valg") or {})) or (art == "disposition" and bool(bim.SLUG_RE.fullmatch(valg)))
                                           or (art == "identitet" and kg.valg_gyldigt(valg)))
        aabne = [k for k in kort if not any(a["art"] == kg.KORT_ART and a["noegle"] == k["noegle"]
                                            and a["input_sha256"] == k["input_sha256"] and gyldigt(k["art"], a.get("valg"))
                                            for a in self.pakke["afgoerelser"])]
        if aabne:
            art = min((k["art"] for k in aabne), key=KORT_ARTER.index)
            raise _Venter(f"venter_paa_{art}", aabne_kort=[
                {"art": art, "noegle": k["noegle"], "grund": k["grund"], "input_sha256": k["input_sha256"]}
                for k in aabne if k["art"] == art])

    # -- gate (klynge A/B) -------------------------------------------------------------------------------------------
    def tjek_gate_profil(self, gate: dict, led: str) -> None:
        """Gatens tærskler og version skal være rygradsprofilens (også for en frossen eller indlæst gate-fil)."""
        g, cfg = self.kp["gate"], gate.get("cfg")
        tal = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool)   # noqa: E731
        _krav(isinstance(cfg, dict) and set(cfg) == {"kandidat", "sikker"} and all(tal(cfg[k]) and cfg[k] == float(g[k])
                                                                                  for k in ("kandidat", "sikker"))
              and gate.get("gate_version") == g["gate_version"], "KAEDE_GATE_PROFIL_AFVIGER",
              f"led {led}: gatens tærskler eller version er ikke rygradsprofilens")

    def registrer(self, led: str, gate: dict, filnavn: str) -> None:
        """Kandidatregistreringen (egen transaktion uden for importbatchen); kun med --apply. Gentages, til indekset siger registreret."""
        run = gate.get("registrering_run")
        _krav(isinstance(run, dict) and set(run) == REGISTRERING_RUN_NOEGLER and isinstance(run["config"], dict)   # som serveren
              and isinstance(run["generator_version"], str) and run["generator_version"].strip()
              and isinstance(run["input_sha256"], str) and HEX64.fullmatch(run["input_sha256"]) and _heltal(run["source_id"]),
              "KAEDE_REGISTRERING_FEJL", f"led {led}: registrering_run skal have præcis {', '.join(sorted(REGISTRERING_RUN_NOEGLER))} "
              f"(config, generator_version og input_sha256 i serverens form); slet {self.frossen.relative_to(self.basis)}/{filnavn} og kør igen")
        cand = self.frossen / f"kandidater-{led}.json"
        _skriv_rygrad(cand, json.dumps({"run": gate["registrering_run"], "candidates": gate["registrering"]}, ensure_ascii=False))
        sti = str(cand.resolve())
        _krav(cand.is_file() and cand.resolve().parent == self.frossen.resolve() and not re.search(r"[\x00-\x1f]", sti),
              "KAEDE_REGISTRERING_FEJL", "kandidatfilens sti er ugyldig")
        try:
            kode, _, stderr = self.psql(KANDIDAT_SKRIVER, {"cand_file": sti, "actor": self.actor})
        except (OSError, UnicodeError) as fejl:
            raise KaedeFejl("KAEDE_REGISTRERING_FEJL", f"led {led}: {type(fejl).__name__}") from None
        if kode != 0:
            raise KaedeFejl("KAEDE_REGISTRERING_FEJL", f"led {led}: psql exit {kode}{_fejlkoder(stderr)}")
        self.indeks[filnavn] = {**self.indeks[filnavn], "registreret": True}
        _skriv_rygrad(self.frossen / INDEKS, json.dumps(self.indeks, sort_keys=True, ensure_ascii=False))

    def gate_trin(self, trin: dict) -> None:
        led, filnavn = trin["led"], f"gate-{trin['led']}.json"
        fil = self.frossen / filnavn
        frys = self.modus == "apply"
        self.gate_frossen[led] = fil.exists()
        if fil.exists():   # frosset: eksporten efter S5 ser importens egne personer og ville give et andet udfald
            raa = self.laes_frossen(filnavn)
            try:
                strict_json_loads(raa.decode("utf-8"))
                gate = json.loads(raa)
            except (ValueError, TypeError):
                raise KaedeFejl("KAEDE_FROSSEN_AFVIGER", f"{filnavn}: ikke gyldig JSON") from None
            _krav(isinstance(gate, dict), "KAEDE_FROSSEN_AFVIGER", filnavn)
        else:
            gate = self.eksporter_og_gate(led, f"led {led}")
        self.tjek_gate_profil(gate, led)
        ny = kg.gate_til_pakke(gate, self.pakke)   # validerer gatens form
        if frys and not fil.exists():
            # Filen fryses før registreringen: en registrering uden frosset gate kunne ikke gentages med samme gate.
            self.frys(filnavn, json.dumps(gate, ensure_ascii=False, sort_keys=True).encode("utf-8"),
                      registreret=not gate.get("registrering"))
        # Vagten afhænger aldrig af den gemte tilstand (registreret, eller om gaten har noget at registrere): filerne kan komme fra en anden kørsel
        # eller være rettet i hånden. Gaten er frosset; en genkørsel efter ja'et registrerer den.
        if frys and not (GATE_REGISTRERING_UNDERSTOETTET or self.lokal_kopi):
            raise _Venter("venter_paa_ddl", fejl="KAEDE_DDL_IKKE_I_PROD: gatekørslens registrering i prod kræver projektejerens særskilte ja "
                          "(runbook 2026-12-20-7b-l1b-import-ddl.md §8.4); på en lokal kopi: --lokal-kopi")
        if frys and self.indeks[filnavn].get("registreret") is False:
            self.registrer(led, gate, filnavn)
        self.pakke, self.gates[led] = ny, gate
        if led == "A":
            self.pakke_a = ny
        self.rapport.append({"navn": trin["navn"], "led": led, "status": "gate_klar" if gate.get("klynger") else "trin_tomt"})
        aabne = kg.aabne_kort(gate, ny)
        if aabne and led == "B":   # også her: to ægtefæller i samme klausul kan være bogens »eller«
            self.delte = delte_klausuler(self.udvaelg_igen(next(t for t in RYGRAD_TRIN if t.get("tillaeg")))["aegtefaeller"])
            self.vis_delte(aabne)
        if aabne:
            raise _Venter("venter_paa_identitet", aabne_kort=aabne)

    def eksporter_og_gate(self, led: str, hvad: str) -> dict:
        """Ledets eksport (A: primary-personaer, B: ægtefæller) og gatens udfald for den. Uden uafgjorte personaer på leddet svarer
        eksporten {led, tom: true} uden serverens kandidatkald (som afviser en tom liste): gaten køres ikke, udfaldet er en tom gate."""
        _krav(self.gate is not None, "KAEDE_GATE_MANGLER", "angiv en gate-funktion")
        self.frisk_statistik()
        eksport = _psql_json(self.psql, HER / "kandidatgate_eksport.sql", {**self.vars(), "led": led}, "KAEDE_GATE_EKSPORT_FEJL", hvad)
        if eksport != {"led": led, "tom": True}:
            return self.gate(eksport, led, self.kp["gate"])
        g = self.kp["gate"]
        return {"gate_version": g["gate_version"], "led": led, "cfg": {k: float(g[k]) for k in ("kandidat", "sikker")},
                "registrering": [], "klynger": []}

    # -- runner-trin -------------------------------------------------------------------------------------------------
    def valider_udvaelg(self, trin: dict, data: Any) -> list:
        """Udvælgerens JSON efter rygrad_udvaelg's kontrakt (lukket form pr. klasse) og kørslens identitet; giver kortene."""
        try:
            kort = ru.valider_udvaelg(trin["klasser"], data, form=trin["form"])
        except ru.UdvaelgFejl as fejl:
            raise KaedeFejl(fejl.kode, f"{trin['navn']}: {str(fejl).split(': ', 1)[1]}") from None
        _krav(data["import_id"] == self.import_id and data["koersel"] == self.koersel, "KAEDE_UDVAELG_UGYLDIG",
              f"{trin['navn']}: import_id eller koersel er ikke kørslens")
        return kort

    def uden_bogtekst(self, trin: dict, data: dict) -> dict:
        """Grundlaget til kortene uden teksten i de poster, listen udelukker, før noget skrives til en fil."""
        if not self.vaern.alle or trin["form"] not in ("godkendelse", "tillaeg"):
            return data
        try:
            return bv.godkendelse(data, self.vaern) if trin["form"] == "godkendelse" else bv.tillaeg(data, self.vaern.udelukkede, self.praefiks)
        except bv.VaernFejl as fejl:
            raise KaedeFejl("KAEDE_" + fejl.kode, trin["navn"]) from None

    def _relationspersona_bytes(self) -> bytes:
        """Manifestfilens bytes; sha'en er et krav (en sti uden sha er ikke pinnet), også når driveren kaldes som API."""
        sti, sha = self.filer["relationspersona"]
        _krav(sti is not None, "KAEDE_RELATIONSPERSONA_MANGLER",
              "angiv --relationspersona-manifest og --relationspersona-manifest-sha256: manifestet kommer fra udtrækket, ikke fra databasen")
        _krav(isinstance(sha, str) and HEX64.fullmatch(sha), "KAEDE_RELATIONSPERSONA_UGYLDIG", "--relationspersona-manifest-sha256 mangler")
        return _laes_bytes(Path(sti), sha, "KAEDE_RELATIONSPERSONA_UGYLDIG")

    def relationspersona_manifest(self, trin: dict) -> "tuple[bytes, dict]":
        """Relationspersonaernes skelet-manifest fra udtrækket (--relationspersona-manifest, sha-pinnet): formen er manifestformens
        (rygrad_udvaelg), kørslens import og klasse skelet; profilen er relationsprofilen (kilde, profil-sha) og tællingen `relation_personas`
        er antallet af operationer (profilens to basistællinger er 0). Et manifest uden operationer er gyldigt; `bygg` giver så trin_tomt."""
        raa = self._relationspersona_bytes()
        try:
            m = strict_json_loads(raa.decode("utf-8"))
        except (ValueError, UnicodeError):
            raise KaedeFejl("KAEDE_RELATIONSPERSONA_UGYLDIG", f"{trin['navn']}: ikke JSON") from None
        self.valider_udvaelg(trin, {"import_id": self.import_id, "koersel": self.koersel, "kort": [], "manifest": m})
        ok = (isinstance(m.get("operations"), list) and m.get("operationsklasse") == bim.SKELET
              and all(isinstance(o, dict) and o.get("dependency_class") in trin["klasser"] for o in m["operations"])
              and "koersel" not in m and isinstance(m.get("import"), dict) and m["import"].get("id") == self.import_id
              and isinstance(m.get("provenance"), dict) and isinstance(m["provenance"].get("database_preview_sha256"), str))
        _krav(ok, "KAEDE_UDVAELG_UGYLDIG", f"{trin['navn']}: manifestet skal være et skelet for kørslens import")
        try:
            profil = load_profile(self.basis / RELATIONSPERSONA_PROFIL)
        except ProfileError as fejl:
            raise KaedeFejl("KAEDE_PROFIL_UGYLDIG", f"{RELATIONSPERSONA_PROFIL}: {fejl}") from None
        _krav({"profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]} in self.pakke["profiles"],
              "KAEDE_PROFIL_AFVIGER", f"{RELATIONSPERSONA_PROFIL} står ikke i afgørelsespakken med samme sha")
        _krav(profil["source_id"] == self.kp["source_id"], "KAEDE_PROFIL_AFVIGER",
              f"{RELATIONSPERSONA_PROFIL}: relationsprofilens source_id er ikke importens")
        src = m.get("source")
        _krav(isinstance(src, dict) and src.get("id") == profil["source_id"] and src.get("profile_id") == profil["profile_id"]
              and src.get("profile_sha256") == profil["profile_sha256"], "KAEDE_PROFIL_AFVIGER",
              f"{trin['navn']}: manifestets source er ikke relationsprofilen {profil['profile_id']}")
        forventet = {**profil["expected_counts"], "canonical_delta": 0, bim.RELATION_PERSONA_TAELLING: len(m["operations"])}
        _krav(m.get("expected_counts") == forventet, "KAEDE_TAELLING_AFVIGER",
              f"{trin['navn']}: expected_counts skal være profilens to basistællinger, canonical_delta = 0 og {bim.RELATION_PERSONA_TAELLING} = {len(m['operations'])}")
        return raa, m

    def bygg(self, trin: dict) -> "tuple[bytes, dict] | None":
        if trin.get("fil") == "relationspersona":
            raa, m = self.relationspersona_manifest(trin)
            return (raa, m) if m["operations"] else None   # 0 operationer: intet skrives (trin_tomt)
        self.frisk_statistik()
        variabler = self.vars(koersel=str(self.koersel), rygrad_profil=self.kp["profile_id"])   # V2: udvælgerne vælger rygradsprofilen, ikke "den første med præfiks"
        if trin["navn"] == "s8-familie":   # navneparrene står ikke i databasen: de kommer i godkendelsens inputfil (krydstjek_placering.foraeldre_navnepar)
            self.tjek_godkendelse_input_som_godkendelsen()
            lukket = {(x["barn"], x["foraelder"]) for x in self.navnepar_svar}   # barnet oprettes uden forælderled og hører ikke til familien
            navnepar = _navnepar_variabel([x for x in self.godkendelse_input()["navnepar"] if (x["barn"], x["foraelder"]) not in lukket])
            variabler["navnepar"] = navnepar
            if json.loads(navnepar):   # MINDRE 6: udvaelg_familie.sql dropper lydløst et par med et ukendt barn eller en ukendt forælder
                kontrol = _psql_json(self.psql, HER / NAVNEPAR_KONTROL, variabler, "KAEDE_UDVAELG_FEJL", "navnepar-kontrol")
                _krav(isinstance(kontrol, dict) and set(kontrol) == {"ukendte"} and isinstance(kontrol["ukendte"], list)
                      and all(isinstance(x, str) for x in kontrol["ukendte"]), "KAEDE_UDVAELG_FEJL", "navnepar-kontrol: uddata har forkert form")
                _krav(not kontrol["ukendte"], "KAEDE_GODKENDELSE_INPUT_NAVNEPAR_UKENDT",
                      f"{len(kontrol['ukendte'])} record_keys i navnepar er ikke records i importen, fx {', '.join(kontrol['ukendte'][:3])}")
        data = _psql_json(self.psql, HER / trin["udvaelger"], variabler, "KAEDE_UDVAELG_FEJL", trin["navn"])
        kort = self.valider_udvaelg(trin, data)
        data = self.uden_bogtekst(trin, data)
        if "udeladt" in data and (data["udeladt"] or trin["form"] != "tillaeg"):   # tillægget: kun når der er nogen (et kommende dækningshul)
            self.udeladt[trin["navn"]] = data["udeladt"]
        if trin["form"] == "elementer":
            kort = [*kort, *ru.koen_kort(data["elementer"])]   # B35f: byggerens None med kortgrund bliver et kort af arten koen
        if "koen_rule" in trin["klasser"]:
            self.tjek_koen_svar(trin["navn"], data["elementer"])
        self.tjek_kort(kort)   # godkendelsens kort (dødsgrundlag, slægt) opstår i bim.dispositioner_fra_pakke som ManifestFejl.aabne_kort
        if trin["form"] == "manifest":
            raise KaedeFejl("KAEDE_UDVAELG_UGYLDIG", f"{trin['navn']}: manifestformen kommer fra en fil, ikke en udvælger")
        else:
            if trin["navn"] == "s8-familie":
                data = {**data, "elementer": self.familie_efter_udfald(data["elementer"])}
            if trin["form"] == "elementer":
                elementer = data["elementer"]
            else:
                element = self.tillaeg_element(data) if trin["form"] == "tillaeg" else self.godkendelse_element(data)
                elementer = [element] if element is not None else []
            if not elementer:
                return None
            slettes = any(bim.OPERATIONSKLASSE.get(k) == bim.SLETTES for k in trin["klasser"])
            preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": elementer}
            m = bim.build_manifest(self.pakke, {**self.kp, "klasser": list(trin["klasser"])}, preview, import_id=self.import_id,
                                   kun_elementer=True, koersel=self.koersel if slettes else None, inputfiler=self.input_shas(trin),
                                   sprunget_ud=self.sprunget.setdefault(trin["navn"], {}))
        if not m["operations"]:
            return None
        return bim.artifact_tekst(m).encode("utf-8"), m

    def tjek_koen_svar(self, navn: str, elementer: list) -> None:
        """Et køn-kort har kun svaret »lad_staa_tom«. Giver reglen nu et køn (kilderne er ændret, siden kortet blev besvaret), stilles kortet ikke,
        og kønnet ville blive skrevet trods svaret: kæden stopper. Et svar for en person, reglen ikke ser på, vises som ubrugt."""
        svar = {n for hvad, n, _ in svar_i_pakken(self.pakke) if hvad == "koen"}
        ved = {e["noegle"]["persona_key"]: e for e in elementer}
        skrives = sorted(n for n in svar if n in ved and bim.koen_rule_udfald(ved[n])[0] is not None)
        _krav(not skrives, "KAEDE_SVAR_MODSIGES", f"koen {', '.join(skrives[:3])} er besvaret »lad_staa_tom«, men titlerne giver nu et entydigt køn, som ville blive "
              "skrevet; fjern svaret, hvis kønnet er rigtigt, eller ret titlen i kilden")
        if self.modus == "apply":   # en tør kørsel har ikke oprettet personerne endnu
            self.ubrugte[navn] = [{"art": "koen", "noegle": {"persona_key": n, "klasse": "koen_rule"}, "grund": "personen har ingen titel at afgøre køn af, eller kønnet er sat"}
                                  for n in sorted(svar - set(ved))]

    def _godkendelse_input_bytes(self) -> bytes:
        sti, sha = self.filer["godkendelse_input"]
        _krav(sti is not None, "KAEDE_GODKENDELSE_INPUT_MANGLER",
              "angiv --godkendelse-input og --godkendelse-input-sha256: dispositionerne og forældreparrene står ikke i databasen")
        _krav(isinstance(sha, str) and HEX64.fullmatch(sha), "KAEDE_GODKENDELSE_INPUT_UGYLDIG", "--godkendelse-input-sha256 mangler")
        return _laes_bytes(Path(sti), sha, "KAEDE_GODKENDELSE_INPUT_UGYLDIG")

    def familie_efter_udfald(self, elementer: list) -> list:
        """S8's elementer med byggerens egne udfald (Task 20h): `familie_element` på family_marriage er sand, når family_create-byggeren giver en
        payload (ikke None og ikke et kort; SQL kan kun approksimere det), og en vielses `familie-accept-v1` hører kun til en familie, der
        skrives (serveren: INTERPRETATION_ACCEPT_FAMILIE_FREMMED ellers). `kun_navnepar` kommer af selektoren (navneparrene fra inputfilen)."""
        bygger = bim.PAYLOAD_BYGGERE["family_create"]
        skrives = {}
        for e in elementer:
            if e["dependency_class"] == "family_create":
                g = e["grundlag"]
                ud = bygger(e, None, self.kp)
                skrives[(g["record_key"], g["ordinal"])] = ud is not None and "kort" not in ud
        if "mor_af_overskrift" in self.kp.get("valg", {}) and (uden_mor := boern_uden_mor(elementer)):
            self.sprunget.setdefault("s8-familie", {}).setdefault("family_create", {})["barn_uden_mor_trods_overskrift"] = uden_mor
        ref = {bim.family_create_element_id(rk, o): ok for (rk, o), ok in skrives.items()}
        ud_elementer = []
        for e in elementer:
            g = e["grundlag"]
            if e["dependency_class"] == "family_marriage":
                e = {**e, "grundlag": {**g, "familie_element": skrives.get((g["record_key"], g["ordinal"]), False)}}
            elif e["dependency_class"] == "interpretation_accept" and g.get("regel") == "familie-accept-v1" and not ref.get(g.get("family_ref"), False):
                pr_klasse = self.sprunget.setdefault("s8-familie", {}).setdefault("interpretation_accept", {})
                pr_klasse["familien_skrives_ikke"] = pr_klasse.get("familien_skrives_ikke", 0) + 1
                continue
            ud_elementer.append(e)
        return ud_elementer

    def godkendelse_input(self) -> dict:
        """Redaktørens dispositioner (hovedpost, ægteskab, klausul) og forældreparrene (krydstjek_placering.foraeldre_par_dispositioner) står
        ikke i databasen: de kommer i en pinnet fil {"disposition": [...], "par": [...], "navnepar": [...], "grundlag": {...}} (skrevet af
        byg_godkendelse_input.py). Tomme lister
        er et eksplicit »ingen«; `navnepar` ({barn, foraelder} i record_keys) bruges kun af S8; uden fil stopper kæden (en manglende disposition ville først vise sig som et dækningshul, når godkendelsen
        er anvendt)."""
        raa = self._godkendelse_input_bytes()
        try:
            raw = raa.decode("utf-8")
            strict_json_loads(raw)
            d = json.loads(raw)
        except (ValueError, UnicodeError):
            raise KaedeFejl("KAEDE_GODKENDELSE_INPUT_UGYLDIG", "filen er ikke JSON") from None
        _krav(isinstance(d, dict) and set(d) == {"disposition", "par", "navnepar", "grundlag"}
              and all(isinstance(d[k], list) for k in ("disposition", "par", "navnepar"))
              and all(isinstance(n, dict) and set(n) == {"barn", "foraelder"} and all(isinstance(v, str) and v for v in n.values())
                      for n in d["navnepar"])
              and isinstance(d["grundlag"], dict) and set(d["grundlag"]) == {"import_id", "krydstjek_afgoerelser_sha256"}
              and all(isinstance(p, dict) and p.get("art") == "foraeldre_par" for p in d["par"]),
              "KAEDE_GODKENDELSE_INPUT_UGYLDIG", "filen skal være {disposition: [...], par: [foraeldre_par-rækker], navnepar: [{barn, foraelder}], "
              "grundlag: {import_id, krydstjek_afgoerelser_sha256}}")
        # Codex-review af #786, fund 5: `par` og `navnepar` er afledt af krydstjekkets afgørelsesfil. Filen skal være skrevet for denne import
        # og med den afgørelsesfil, porten før S4 er bundet til (krydstjek-bundet.json); en fil fra et ældre krydstjek (fx før et par fik
        # par_forkert) ville ellers føre det fravalgte par ind i godkendelsen.
        _krav(d["grundlag"]["import_id"] == self.import_id
              and d["grundlag"]["krydstjek_afgoerelser_sha256"] == laes_krydstjek_bundet(self.basis),
              "KAEDE_GODKENDELSE_INPUT_GRUNDLAG_AFVIGER",
              "filen er ikke skrevet for denne import med den krydstjekfil, porten før S4 er bundet til; skriv den igen med byg_godkendelse_input.py")
        # V1: dispositionerne skal være dem, den L1b-pakke kæden kører med, giver (samme afledning som værktøjet; uden eksport-opslaget,
        # som kun værktøjet kan). En håndskrevet eller forældet fil (pakken er ændret efter filen blev skrevet) stopper her.
        afledt = dispositioner_fra_afgoerelser(self.pakke, self.kp, None)
        _krav(sorted(map(_kanonisk, d["disposition"])) == sorted(map(_kanonisk, afledt)), "KAEDE_GODKENDELSE_INPUT_FORAELDET",
              f"filens dispositioner ({len(d['disposition'])}) er ikke dem, afgørelsespakken giver ({len(afledt)}); skriv filen igen med "
              "byg_godkendelse_input.py")
        return d

    def tjek_godkendelse_input_som_godkendelsen(self) -> None:
        """MINDRE 1: et frisk `s8-familie` bygges af samme inputfil som godkendelsen, hvis indeksrække findes (frosset eller anvendt):
        navneparrene skal høre til de krydstjekvalg, `foraeldre_par` i databasen er bygget af."""
        nr = next(i for i, t in enumerate(RYGRAD_TRIN) if t["navn"] == "godkendelse")
        post = self.indeks.get(f"{nr:02d}-godkendelse.json")
        if post is None:
            return
        bundet = (post.get("input_sha256") or {}).get("godkendelse_input")
        nu = hashlib.sha256(self._godkendelse_input_bytes()).hexdigest()
        _krav(bundet == nu, "KAEDE_INPUT_AENDRET",
              "s8-familie: --godkendelse-input er ikke den, godkendelsen er frosset eller anvendt med"
              + (" (indeksrækken har ingen input_sha256)" if bundet is None else "; navneparrene ville ikke høre til databasens foraeldre_par"))

    @staticmethod
    def har_pinnede_input(trin: dict) -> bool:
        """Om `input_shas(trin)` giver noget (godkendelsen, S8's familie og relationspersonaerne)."""
        return trin["navn"] in ("godkendelse", "s8-familie") or trin.get("fil") == "relationspersona"

    def input_shas(self, trin: dict) -> "dict | None":
        """sha256 af de pinnede inputfiler, et trin bygges af (V-a): godkendelsen {godkendelse_input, s3_filer}, relationspersonaerne
        {relationspersona}; ellers None (databasen er trinnets eneste input). Gemmes i indekset ved frysningen og i godkendelsens
        `provenance`, og sammenlignes ved en genkørsel af et frosset, ikke anvendt trin."""
        sha = lambda b: hashlib.sha256(b).hexdigest()   # noqa: E731
        if trin["navn"] == "godkendelse":
            return {"godkendelse_input": sha(self._godkendelse_input_bytes()),
                    "s3_filer": sorted(sha(_laes_bytes(Path(x), None, "KAEDE_S3_MANIFEST_MANGLER")) for x in self.filer["s3_manifester"])}
        if trin["navn"] == "s8-familie":   # navneparrene i filen former familie-elementerne
            return {"godkendelse_input": sha(self._godkendelse_input_bytes())}
        if trin.get("fil") == "relationspersona":
            return {"relationspersona": sha(self._relationspersona_bytes())}
        return None

    def oprettelsesposter(self, stamtavle_personas: list) -> dict:
        """{klynge_id: persona_key} for led A's klynger med flere medlemmer: oprettelsesposten er medlemmet med stamtavleplacering (B7).
        Har en klynge ikke netop ét sådant medlem, står den ikke her; byggeren stopper så med MANIFEST_OPRETTELSESPOST_MANGLER, hvis valget
        klynge kræver den (der gættes ikke). En post, redaktøren har taget ud (`opret_ikke`) eller erklæret samme person som en anden, kan ikke være
        oprettelsespost: den sidste bliver sin egen person."""
        placerede = set(stamtavle_personas) - bim.udtagne_personaer(self.gates["A"], self.pakke_a) - bim.samme_person_aliasser(self.pakke_a, self.kp.get("valg"))
        ud = {}
        for k in self.gates["A"]["klynger"]:
            kandidater = [m for m in k["medlemmer"] if m in placerede]
            if len(k["medlemmer"]) > 1 and len(kandidater) == 1:
                ud[k["klynge_id"]] = kandidater[0]
        return ud

    def s3_manifester(self, batches: list) -> list:
        """[{batch_id, manifest_text}]: serverens S3-batches (SQL: batch_id og manifestets tekst-sha) parret med de S3-manifester, kæden fik
        som filer (--s3-manifest, de samme som L1a's replay); teksten har serveren kun som sha."""
        filer = {}
        for sti in self.filer["s3_manifester"]:
            raa = _laes_bytes(Path(sti), None, "KAEDE_S3_MANIFEST_MANGLER")
            filer[hashlib.sha256(raa).hexdigest()] = raa
        ud = []
        for b in batches:
            raa = filer.get(b["manifest_text_sha256"])
            _krav(raa is not None, "KAEDE_S3_MANIFEST_MANGLER",
                  f"S3-batch {b['batch_id'][:8]}: ingen --s3-manifest har den tekst-sha256, serveren har")
            try:
                ud.append({"batch_id": b["batch_id"], "manifest_text": raa.decode("utf-8")})
            except UnicodeError:
                raise KaedeFejl("KAEDE_S3_MANIFEST_MANGLER", f"S3-batch {b['batch_id'][:8]}: manifestet er ikke UTF-8") from None
        return ud

    def godkendelse_element(self, data: dict) -> dict:
        """Godkendelsen som ét element: alle kendte dispositioner (identitet fra gate A, dødsgrundlag og slægt fra udvælgeren, resten fra
        --godkendelse-input); S3-manifesterne fra filerne og oprettelsesposterne fra gaten og databasens stamtavleplaceringer."""
        # Rækkerne og kortene bygges før filerne kræves, så et menneske ser de åbne kort, selv om en inputfil mangler (MINDRE 3):
        # kortene opstår af gaten, dødsgrundlaget og slægten, ikke af filens dispositioner og par.
        try:
            inp, fil_fejl = self.godkendelse_input(), None
        except KaedeFejl as fejl:
            inp, fil_fejl = {"disposition": [], "par": [], "navnepar": None}, fejl
        try:
            dispositioner, self.til_tillaeg = self._godkendelse_raekker(data, inp["disposition"], inp["par"], inp["navnepar"])
        except bim.ManifestFejl as fejl:
            ved = {_kanonisk(d["noegle"]): d["tekster"] for d in data["doedsgrundlag"]}
            self.doedskort_fil(fejl, GODKENDELSE_KORT, lambda k: {"tekster": ved[_kanonisk(k["noegle"])]})
            raise
        if fil_fejl is not None:
            raise fil_fejl
        self.tjek_maalpersoner(dispositioner)
        self.tjek_familier(dispositioner, data["doedsgrundlag"])
        self.tjek_boerneklausuler(dispositioner, data["doedsgrundlag"])
        self.tjek_poster_findes(data, dispositioner)
        self.tjek_huller(data, dispositioner)
        self.navnepar_svar = self.tjek_navnepar(inp["navnepar"], dispositioner)
        self.grundlag[GODKENDELSE_GRUNDLAG] = {"udvaelg": data, "par": inp["par"], "navnepar_svar": self.navnepar_svar}
        s3 = self.s3_manifester(data["s3_manifester"])
        sha = package_sha256(self.pakke_a)
        return {"noegle": {"afgoerelse_sha256": sha}, "dependency_class": "import_godkendelse",
                "grundlag": {"s3_pakke_sha256": self.s3_pakke_sha, "afgoerelse_sha256": sha,
                             "s3_manifester": s3, "dispositioner": dispositioner}}

    def tjek_familier(self, raekker: list, doedsgrundlag: list) -> None:
        """S8's udfald regnes her, mens svarene kan ændres: de led, importen udelader, bliver til opgaver, og det, S8 ville standse på, standser nu."""
        self.familie_led = familie_led(raekker, doedsgrundlag)
        umulig = familie_fejl(self.familie_led)
        vis = lambda x: "; ".join(f"{b} (barn) og {' og '.join(f)}" for b, *f in x[:3])  # noqa: E731
        _krav(not umulig["samme_person"], "KAEDE_FAMILIE_SAMME_PERSON", f"et barn og barnets forælder er efter svarene samme person: {vis(umulig['samme_person'])}; ret svaret "
              "på den ene")
        _krav(not umulig["to_foraeldre"], "KAEDE_FAMILIE_TO_FORAELDRE", f"barnet står hos flere poster, der hver får en familie: {vis(umulig['to_foraeldre'])}; S8 kan kun skrive "
              "barnet ét sted. Afgør det ene par som par_forkert i krydstjekket, eller tag en af dem ud med opret_ikke")
        ud = familie_udfald(raekker, doedsgrundlag)
        self.familie_opgaver, self.hoveddata = ud["opgaver"], doedsgrundlag
        _krav(not ud["uens_klausuler"], "KAEDE_FAMILIE_UENS_KLAUSULER", f"børnene hos {', '.join(ud['uens_klausuler'][:3])} står i forskellige steder i bogens tekst, og S8 "
              "kan kun skrive børn fra ét sted; afgør parret som par_forkert i krydstjekket, eller tag barnet ud med opret_ikke")

    def tjek_boerneklausuler(self, raekker: list, doedsgrundlag: list) -> None:
        """S8 finder børneklausulens observation med private.boerneklausul_observation og standser, når der ikke er præcis én med samme tekst på stedet.
        Det samme opslag laves her, før godkendelsen låses. Fejlen nævner kun forældreposten og et ord for grunden."""
        klausuler = boerneklausuler(raekker, doedsgrundlag)
        if not klausuler:
            return
        res = _psql_json(self.psql, HER / BOERNEKLAUSUL_KONTROL, self.vars(klausuler=json.dumps(klausuler, ensure_ascii=False, separators=(",", ":"))),
                         "KAEDE_UDVAELG_FEJL", "børneklausul-kontrol")
        _krav(isinstance(res, dict) and set(res) == {"fejl"} and isinstance(res["fejl"], list)
              and all(isinstance(x, dict) and set(x) == {"record_key", "grund"} and all(isinstance(v, str) for v in x.values()) for x in res["fejl"]),
              "KAEDE_UDVAELG_FEJL", "børneklausul-kontrol: uddata har forkert form")
        fejl = [f"{x['record_key']} ({x['grund']})" for x in res["fejl"]]
        _krav(not fejl, "KAEDE_FAMILIE_KLAUSUL", f"databasen har ikke præcis én klausul med børnenes tekst for {len(fejl)} forældre, fx {', '.join(fejl[:3])}; S8 ville standse på "
              "det. Ret kildens klausuler, eller tag børnene ud med opret_ikke")

    def _navnepar_shaer(self, navnepar: list) -> "tuple[dict, dict]":
        """({(barn, forælder): kortets sha}, {record_key: bogens tekst}). Teksten indgår i sha'en, så en rettet tekst forælder svaret."""
        svar = _psql_json(self.psql, HER / NAVNEPAR_TEKSTER, self.vars(navnepar=_navnepar_variabel(navnepar)), "KAEDE_UDVAELG_FEJL", "navnepar-tekster")
        tekster = svar.get("tekster") if isinstance(svar, dict) else None
        _krav(isinstance(tekster, dict) and all(isinstance(t, list) and all(isinstance(x, str) for x in t) for t in tekster.values()), "KAEDE_UDVAELG_FEJL",
              "navnepar-tekster: uddata har forkert form")
        tekster = bv.tekster(tekster, self.vaern.udelukkede)
        uden = sorted({k for n in navnepar for k in n.values() if not any(x.strip() for x in tekster.get(k, []))})
        _krav(not uden, "KAEDE_NAVNEPAR_TEKST_MANGLER", f"bogens tekst mangler for {len(uden)} poster i navnepar, fx {', '.join(uden[:3])}; kortet kan ikke stilles")
        return {(n["barn"], n["foraelder"]): navnepar_sha(n, tekster) for n in navnepar}, tekster

    def tjek_navnepar(self, navnepar: list, raekker: list) -> list:
        """Et kort pr. navnepar, før hovedgodkendelsen fryses: S8 kan ikke skrive barnet under den forælder (`kort: navnepar`), og dér kan intet svar lukke
        det. Er barnet eller forælderen taget ud (hovedpost `ikke_oprettet`), stilles kortet ikke. Uddata har kun nøgler; teksterne står i en privat
        fil. Giver de besvarede par med kortets sha."""
        ude = {d["noegle"] for d in raekker if d["art"] == "hovedpost" and d["vaerdi"] == {"grund": "ikke_oprettet"}}   # `prod_person` kan være bundet
        svar = [a for a in self.pakke_a["afgoerelser"] if a["noegle"].get("praedikat") == NAVNEPAR_KORT]
        uaktuelle = {f"{n['barn']}:{n['foraelder']}" for n in navnepar if ude & set(n.values())}
        self.ubrugte["godkendelse"] = [*self.ubrugte.get("godkendelse", []), *(
            {"art": NAVNEPAR_KORT, "noegle": a["noegle"], "grund": "barnet eller forælderen er taget ud og bliver ikke oprettet"}
            for a in svar if a["noegle"]["record_key"] in uaktuelle)]
        stilles = [n for n in navnepar if not ude & set(n.values())]
        if not stilles:
            return []
        shaer, tekster = self._navnepar_shaer(stilles)
        lukket = {(a["noegle"]["record_key"], a["input_sha256"]) for a in svar if a["valg"] == NAVNEPAR_VALG}
        kort = [{"art": NAVNEPAR_KORT, "noegle": _navnepar_noegle(n), "input_sha256": shaer[(n["barn"], n["foraelder"])], "valg": [NAVNEPAR_VALG]} for n in stilles]
        aabne = [(k, n) for k, n in zip(kort, stilles) if (k["noegle"]["record_key"], k["input_sha256"]) not in lukket]
        if aabne:
            sti = self.proeve / NAVNEPAR_KORT_FIL
            _mappe(self.proeve)
            _skriv_rygrad(sti, json.dumps([{**k, **{felt: {"record_key": n[felt], "tekster": tekster[n[felt]]} for felt in ("barn", "foraelder")}}
                                           for k, n in aabne], ensure_ascii=False, indent=2) + "\n")
            raise _Venter("venter_paa_navnepar", aabne_kort=[{**k, "fil": str(sti.relative_to(self.basis))} for k, _ in aabne])
        return [{**n, "input_sha256": shaer[(n["barn"], n["foraelder"])]} for n in stilles]

    def _godkendelse_raekker(self, data: dict, disposition: list, par: list, navnepar: "list | None" = None) -> "tuple[list, int]":
        """Hovedgodkendelsens rækker af gate A, pakken, udvælgerens data og inputfilens dispositioner og par, og antallet af vielser, der
        overlades til tillægget. Bruges både, når manifestet bygges, og når det frosne efterprøves. Ethvert svar i pakken skal have et modstykke
        i importen og må ikke modsige et andet: godkendelsen kan ikke ændres, så det afgøres her. `navnepar` None: inputfilen kan ikke læses."""
        self.tjek_svarnoegler(data, navnepar)
        dispositioner = bim.dispositioner_fra_pakke(
            self.pakke_a, gate=self.gates["A"], doedsgraense=self.kp["doedsgraense"],
            oprettelsesposter={**self.oprettelsesposter(data["stamtavle_personas"]), **data["oprettelsesposter"]},
            doedsgrundlag=data["doedsgrundlag"], slaegt=data["slaegt"], elementer=[*data["disposition"], *disposition], par=[*data["par"], *par],
            valg=self.kp.get("valg"))
        self.tjek_modsigelser(data, dispositioner)
        self.ubrugte["godkendelse"] = bim.ubrugte_svar(self.pakke_a, dispositioner, gate=self.gates["A"], doedsgrundlag=data["doedsgrundlag"], slaegt=data["slaegt"])
        # »Ja« til en vielse kræver ægtefællens identitet, og den afgøres først i led B: rækken `familie` skrives derfor af tillægget. Redaktørens
        # disposition af en vielse (nn, uden_navn, ...) og klausuldispositionerne bliver her. Dækningen har et hul, til tillægget har svaret:
        # en vielse, tillægget ikke når (fx uden ægtefællepersona), standser derfor kæden før S8 i stedet for at forsvinde.
        beholdt = [d for d in dispositioner if not (d["art"] == "aegteskab" and d["vaerdi"] == bim.VIELSE_JA)]
        return beholdt, len(dispositioner) - len(beholdt)

    def tjek_svarnoegler(self, data: dict, navnepar: "list | None") -> None:
        """Et svar, hvis nøgle ikke findes i importen (en forældet vielsesnøgle, en forkert kopi), ville blive gemt og aldrig læst; et klausulsvar,
        der dækker flere markører, end forekomsten har frie, ville blive afkortet. Begge dele stopper her med nøglen. En ægtefælles persona
        findes først efter hovedgodkendelsen: her kontrolleres kun, at posten før `#` er importens; tillægget kontrollerer resten."""
        kendt = data.get("noegler")
        if kendt is None:   # et grundlag, der er frosset, før udvælgeren gav nøglerne
            return
        poster, vielser = set(kendt["poster"]), {v["noegle"] for v in kendt["vielser"]}
        personer = {m for m, _ in kg.alle_personer(self.gates["A"])}
        aegtefaelle = lambda n: "#" in n and n.split("#", 1)[0] in poster  # noqa: E731
        findes = {"identitet": lambda n: n in personer or aegtefaelle(n), "koen": lambda n: n in personer or aegtefaelle(n), "doedskort_aegtefaelle": aegtefaelle,
                  "doedskort": {d["noegle"].get("record_key") for d in data["doedsgrundlag"]}.__contains__, "slaegt": {x["record_key"] for x in data["slaegt"]}.__contains__,
                  "hovedpost": poster.__contains__, "samme_person": poster.__contains__, "klausul": kendt["forekomster"].__contains__, "aegteskab": vielser.__contains__, "vielse_konfidens": vielser.__contains__,
                  NAVNEPAR_KORT: (lambda n: True) if navnepar is None else {f"{x['barn']}:{x['foraelder']}" for x in navnepar}.__contains__}
        svar = svar_i_pakken(self.pakke_a)
        stillet = {k["noegle"].get("record_key", k["noegle"].get("persona_key")) for k in data["kort"]}   # et kort, udvælgeren selv har stillet
        ukendte = []
        for hvad, n, _ in svar:
            if n not in stillet and not findes[hvad](n):
                nu = sorted(v for v in vielser if hvad in ("aegteskab", "vielse_konfidens") and v.split("#")[0] == n.split("#")[0])
                ukendte.append(f"{hvad} {vis_noegle(n)}" + (f" (vielsen har nu nøglen {nu[0]})" if nu else ""))
        _krav(not ukendte, "KAEDE_SVAR_UKENDT_NOEGLE", f"{len(ukendte)} svar i afgørelsespakken har ingen modpart i importen og ville ikke få virkning: "
              f"{'; '.join(ukendte[:3])}; ret nøglen, eller fjern svaret")
        for hvad, n, valg in svar:
            m = KLAUSUL_VALG_RE.fullmatch(valg) if hvad == "klausul" else None
            if m is not None and int(m.group(2)) > kendt["forekomster"][n]:
                egne = sorted(v["noegle"] for v in kendt["vielser"] if n in v["forekomster"])
                raise KaedeFejl("KAEDE_SVAR_FOR_MANGE_MARKOERER", f"klausul {vis_noegle(n)}: svaret dækker {m.group(2)} ægteskabsmarkører, men forekomsten har kun "
                                f"{kendt['forekomster'][n]} uden forslag; sæt tallet ned, eller fjern svaret"
                                + (f". Et forslag afgøres med en disposition på vielsen (aegteskab): {', '.join(egne[:3])}" if egne else ""))

    def tjek_modsigelser(self, data: dict, raekker: list) -> None:
        """To svar om samme ægteskab, som ikke kan gælde begge: `familie`, eller en person valgt til ægtefællen, når vielsen er disponeret eller posten
        ikke oprettes. Tillægget når ikke ægtefællen, så det ene svar ville blive overset. (Ægtefællens nøgle er først kendt i kørsel 2.)"""
        ikke_oprettet = {d["noegle"] for d in raekker if d["art"] == "hovedpost" and d["vaerdi"] == {"grund": "ikke_oprettet"}}
        disponeret = {d["noegle"] for d in raekker if d["art"] == "aegteskab" and d["vaerdi"].get("valg") == "disposition"}
        svar = svar_i_pakken(self.pakke_a)
        ja = {n for hvad, n, valg in svar if (hvad == "aegteskab" and valg == "familie") or hvad == "vielse_konfidens"}
        valgt = {n for hvad, n, valg in svar if hvad == "identitet" and valg != kg.OPRET_IKKE}
        for v in data.get("noegler", {}).get("vielser", []):
            post = next((x for x in v["poster"] if x in ikke_oprettet), None)
            hvorfor = f"posten {post} er ikke_oprettet" if post is not None else "vielsen er disponeret"
            _krav((post is None and v["noegle"] not in disponeret) or v["noegle"] not in ja, "KAEDE_SVAR_MODSIGES",
                  f"aegteskab {v['noegle']} er besvaret »familie« (eller har fået en konfidens), men {hvorfor}; ret det ene svar")
            ramt = [a for a in v["aegtefaeller"] if a in valgt] if post is not None or v["noegle"] in disponeret else []
            _krav(not ramt, "KAEDE_SVAR_MODSIGES", f"identitet {', '.join(ramt)}: ægtefællen er besvaret med en person, men {hvorfor} "
                  f"(aegteskab {v['noegle']}); vælg opret_ikke, fjern svaret, eller ret dispositionen")

    @staticmethod
    def _uden_udfald(data: dict, raekker: list) -> list:
        """record_key for de hovedposter, der hverken bliver oprettet, bundet eller disponeret. Reglen er S5's (udvaelg_person_from_persona.sql):
        posten oprettes kun med identiteten ny_person eller som klyngens oprettelsespost, med dødsreglen eller et dødskort og med præcis én
        stamtavleplacering eller en slægtsrække. Et kort_samme og et klyngemedlem bindes af identitetsreglen."""
        ved = {(d["art"], d["noegle"]): d["vaerdi"] for d in raekker}
        ud = []
        for d in data["doedsgrundlag"]:
            persona, rk = d["grundlag"]["persona_key"], d["noegle"]["record_key"]
            ident = ved.get(("identitet", persona), {})
            bindes = ident.get("grundlag") == "kort_samme" or (ident.get("grundlag") == "klynge" and ident["oprettelsespost"] != persona)
            oprettes = bool(ident) and (d["grundlag"]["regel_opfyldt"] or ("doedsgrundlag", rk) in ved) and (
                persona in data["stamtavle_personas"] or ("slaegt", rk) in ved)
            if ("hovedpost", rk) not in ved and not bindes and not oprettes:
                ud.append(rk)
        return ud

    @staticmethod
    def tjek_poster_findes(data: dict, raekker: list) -> None:
        """S5 opretter ingen person for en post, der har en person eller et narrativ i forvejen (PERSON_FROM_PERSONA_PERSON_FINDES)."""
        findes = set(data.get("findes", []))   # mangler i et grundlag, der er frosset, før udvælgeren gav listen
        opretter = {r["noegle"] for r in raekker if r["art"] == "identitet" and (r["vaerdi"]["grundlag"] == "ny_person" or r["vaerdi"].get("oprettelsespost") == r["noegle"])}
        ramt = sorted(d["noegle"]["record_key"] for d in data["doedsgrundlag"] if d["grundlag"]["persona_key"] in opretter and d["noegle"].get("record_key") in findes)
        _krav(not ramt, "KAEDE_POST_HAR_PERSON", f"{len(ramt)} poster har allerede en person eller en tekst i Redaktionen med samme kilde og postnøgle, så S5 kan ikke oprette dem: "
              f"{', '.join(ramt[:3])}; bind posten til personen (kort_samme), tag den ud (opret_ikke), eller ryd op i Redaktionen")

    def tjek_huller(self, data: dict, raekker: list) -> None:
        """De dækningshuller, kun hovedgodkendelsen kan lukke, vises, før den fryses: gaten kommer først efter S5-S7, og godkendelsen kan ikke
        ændres, så et hul dér koster fortryd og kørsel 2. Reglerne er import_daeknings: en hovedpostdisposition lukker hovedposten, `ikke_oprettet`
        også postens ægteskaber og klausuler, og en klausuldisposition forekomstens frie markører (tjek_svarnoegler afviser flere). Vielserne med forslag afgøres i pakken
        eller tillægget og er ikke med. Uddata har kun nøgler; klausulerne står i en privat fil."""
        hovedpost = {d["noegle"]: d["vaerdi"]["grund"] for d in raekker if d["art"] == "hovedpost"}
        klausul = {d["noegle"]: d["vaerdi"]["daekker"] for d in raekker if d["art"] == "aegteskab" and d["noegle"].startswith("klausul:")}
        svar = lambda rk: [{"praedikat": "hovedpost", "noegle": rk, "valg": ["ikke_oprettet"]}]  # noqa: E731
        aabne, tekster, huller = [], [], data["huller"]
        uden_person = {h["record_key"] for h in huller if h["uden_person"]}
        aabne += [{"record_key": rk, "art": "hovedpost", "hul": 1, "svar": svar(rk)} for rk in self._uden_udfald(data, raekker) if rk not in uden_person]
        for h in huller:
            rk = h["record_key"]
            if hovedpost.get(rk) == "ikke_oprettet":
                continue
            if h["uden_person"] and rk not in hovedpost:
                aabne.append({"record_key": rk, "art": "hovedpost", "hul": 1, "svar": svar(rk)})
            if h["uden_klausuler"]:
                aabne.append({"record_key": rk, "art": "klausuler", "hul": 1, "svar": svar(rk)})
            frie = [(f, f["frie"] - klausul.get("klausul:" + f["occurrence_key"], 0)) for f in h["forekomster"]]
            frie = [(f, n) for f, n in frie if n > 0]
            if frie:
                aabne.append({"record_key": rk, "art": "aegteskab", "hul": sum(n for _, n in frie), "fil": str((self.proeve / GODKENDELSE_HULLER).relative_to(self.basis)),
                              "svar": [{"praedikat": "klausul", "noegle": f["occurrence_key"],
                                        "valg": [f"{g}-{f['frie']}" for g in ("overset_godkendt", "ikke_aegteskab")]} for f, _ in frie]})
                tekster += [{"record_key": rk, **f} for f, _ in frie]
        if tekster:
            _mappe(self.proeve)
            _skriv_rygrad(self.proeve / GODKENDELSE_HULLER, json.dumps(tekster, ensure_ascii=False, indent=2) + "\n")
        if aabne:
            raise _Venter("venter_paa_daekning", aabne_kort=aabne)

    def doedskort_fil(self, fejl: "bim.ManifestFejl", filnavn: str, indhold: "Callable[[dict], dict]") -> None:
        """Åbne dødskort får bogens tekst i en privat fil (0600) i prøvemappen; kortene i uddata bærer kun filens sti."""
        if fejl.kode != "MANIFEST_KORT_AABENT" or fejl.art != "doedsgrundlag":
            return
        sti = self.proeve / filnavn
        _mappe(self.proeve)
        _skriv_rygrad(sti, json.dumps([{"noegle": k["noegle"], "input_sha256": k["input_sha256"], "valg": k["valg"], **indhold(k)}
                                       for k in fejl.aabne_kort], ensure_ascii=False, indent=2) + "\n")
        for k in fejl.aabne_kort:
            k["fil"] = str(sti.relative_to(self.basis))

    def tjek_maalpersoner(self, raekker: list) -> None:
        """Serveren binder kun, i begge led, til en person, der er registreret som afdød og ikke er skjult af andet end ti-års-reglen (private.person_grundregel:
        godkendelsen, tillægget og check_import_regel). Et andet kort_samme stopper her, før noget fryses, med personens id og en vej videre."""
        personer = sorted({r["person_id"] for r in raekker if "person_id" in r})
        if not personer:
            return
        res = _psql_json(self.psql, HER / MAALPERSON_KONTROL, {"personer": json.dumps(personer)}, "KAEDE_UDVAELG_FEJL", "målperson-kontrol")
        _krav(isinstance(res, dict) and set(res) == {"ikke_afdoede", "skjulte"} and all(isinstance(v, list) and all(_heltal(x) for x in v) for v in res.values()), "KAEDE_UDVAELG_FEJL", "målperson-kontrol: uddata har forkert form")
        _krav(not res["ikke_afdoede"], "KAEDE_MAALPERSON_IKKE_AFDOED",
              f"kort_samme peger på personer, der ikke er registreret som afdøde: {', '.join(map(str, res['ikke_afdoede'][:5]))}; vælg et andet "
              "svar på kortet, eller ret personen i redaktionen")
        _krav(not res["skjulte"], "KAEDE_MAALPERSON_SKJULT",
              f"kort_samme peger på personer, der er skjult for læserne: {', '.join(map(str, res['skjulte'][:5]))}; importen må ikke knytte noget til en skjult person. "
              "Gør personen synlig i Redaktionen, eller vælg opret_ikke, og skriv resten ind dér")

    # -- tillægget (led B) -------------------------------------------------------------------------------------------
    def tjek_tillaeg_svar(self, data: dict, raekker: "list | None" = None) -> None:
        """Hvert svar om en ægtefælle skal høre til en, tillægget afgør, og et `familie` skal give et ægteskab. Uden `raekker` kun det første
        (før kortene stilles). Tillægget er ikke skrevet endnu, så et svar uden virkning kan stadig rettes."""
        afgoeres = {a["persona_key"] for a in data["aegtefaeller"]}
        hovedposter = {m for m, _ in kg.alle_personer(self.gates["A"])}
        svar = svar_i_pakken(self.pakke)
        ukendte = sorted({n for hvad, n, _ in svar if n not in afgoeres and (hvad == "doedskort_aegtefaelle" or (hvad == "identitet" and n not in hovedposter))})
        _krav(not ukendte, "KAEDE_SVAR_UKENDT_NOEGLE", f"{len(ukendte)} ægtefæller i afgørelsespakken afgøres ikke af tillægget (ukendte, eller deres vielse "
              f"eller post er disponeret), så svarene ville ikke få virkning: {', '.join(map(vis_noegle, ukendte[:3]))}; ret nøglen, eller fjern svarene")
        if raekker is None:
            return
        ved = {d["noegle"]: d["vaerdi"] for d in raekker if d["art"] == "aegteskab"}
        uden = sorted(n for hvad, n, valg in svar if hvad == "aegteskab" and valg == "familie" and ved.get(n) != bim.VIELSE_JA)
        _krav(not uden, "KAEDE_SVAR_MODSIGES", f"aegteskab {', '.join(map(vis_noegle, uden[:3]))} er besvaret »familie«, men tillægget giver ikke ægteskabet: "
              "ægtefællen er ikke oprettet eller bundet (opret_ikke eller »nej« på dødskortet) eller står ikke i tillægget; ret det ene svar")
        personer = {d["noegle"] for d in raekker if d["art"] == "identitet"}
        self.ubrugte["tillaeg"] = [{"art": "doedsgrundlag", "noegle": a["noegle"], "grund": "ægtefællen er taget ud og bliver ikke oprettet"}
                                   for a in self.pakke["afgoerelser"] if a["noegle"].get("klasse") == "person_from_persona" and a["valg"] == "afdoed"
                                   and a["noegle"].get("persona_key") in afgoeres - personer]

    def vis_delte(self, kort: list) -> None:
        """`deler_klausul_med` på ægtefællernes åbne kort (identitet og dødsgrundlag); uden for kortets sha."""
        for k in kort:
            m = k["persona_key"] if "persona_key" in k else k["noegle"].get("persona_key")   # gatens identitetskort har nøglen direkte
            if andre := sorted({x for g in self.delte if m in g for x in g} - {m}):
                k["deler_klausul_med"] = andre

    def _tillaeg_raekker(self, data: dict) -> list:
        """Tillæggets rækker af gate B, pakken og udvælgerens data."""
        self.tjek_tillaeg_svar(data)
        self.delte = delte_klausuler(data["aegtefaeller"])
        try:
            raekker = bim.tillaeg_dispositioner(self.pakke, gate=self.gates["B"], doedsgraense=self.kp["doedsgraense"],
                                             aegtefaeller=data["aegtefaeller"], hovedposter=data["hovedposter"], profilvalg=self.kp.get("valg"))
        except bim.ManifestFejl as fejl:
            ved = {a["persona_key"]: a for a in data["aegtefaeller"]}
            self.vis_delte((fejl.aabne_kort or []) if fejl.kode == "MANIFEST_KORT_AABENT" else [])
            self.doedskort_fil(fejl, TILLAEG_KORT, lambda k: {**({"deler_klausul_med": k["deler_klausul_med"]} if "deler_klausul_med" in k else {}), "navn": ved[k["noegle"]["persona_key"]]["navn"], "klausuler": [
                v["klausul"] for v in ved[k["noegle"]["persona_key"]]["vielser"]]})
            raise
        self.tjek_tillaeg_svar(data, raekker)
        self.tjek_tillaeg_familier(data, raekker)
        return raekker

    def tjek_tillaeg_familier(self, data: dict, raekker: list) -> None:
        """En ægtefælle, der efter svaret er hovedpersonens eget barn eller egen forælder, ville standse S8 (FAMILY_CREATE_BARN_KONFLIKT,
        FAMILY_MARRIAGE_AFVIGER), når tillægget ikke kan ændres. Ægtefæller, der er hinanden eller sig selv: bim._dobbeltpar_kort."""
        led = {frozenset(x["personer"]): x for x in self.familie_led}
        ident = {r["noegle"]: _person_af(r["noegle"], r["vaerdi"], r.get("person_id")) for r in raekker if r["art"] == "identitet"}
        ramt = []
        for a in data["aegtefaeller"]:
            for v in a["vielser"]:
                h = data["hovedposter"].get(v["hovedperson"])
                if a["persona_key"] in ident and h is not None:
                    x = led.get(frozenset((ident[a["persona_key"]], _person_af(v["hovedperson"], h, h.get("person_id")))))
                    ramt += [(a["persona_key"], x)] if x else []
        _krav(not ramt, "KAEDE_FAMILIE_SAMME_PERSON", "ægtefællen er efter svarene samme person som hovedpersonens eget barn eller egen forælder: "
              + "; ".join(f"{m} ({x['barn']} er barn af {x['foraelder']})" for m, x in ramt[:3]) + "; vælg et andet svar for ægtefællen")

    def tillaeg_element(self, data: dict) -> "dict | None":
        """Tillægsgodkendelsen som ét element, eller None, når ingen ægtefælle er uafgjort (trinnet er så tomt, uden serverkald)."""
        base = data["base"]
        if not data["aegtefaeller"] and not self.gates["B"]["klynger"]:
            if base is not None:   # også et tomt tillæg: et svar om en ægtefælle ville ellers blive overset
                if self.modus == "dry-run" and any(p.get("proeve") == "finalized" for p in self.rapport):
                    # et tidligere trin er kun prøvet (rullet tilbage): ægtefællerne er måske ikke skrevet endnu, så svarene kan ikke kontrolleres
                    hovedposter = {m for m, _ in kg.alle_personer(self.gates["A"])}
                    self.ukontrolleret = sum(hvad == "doedskort_aegtefaelle" or (hvad == "aegteskab" and valg == "familie") or (hvad == "identitet" and n not in hovedposter)
                                             for hvad, n, valg in svar_i_pakken(self.pakke))
                else:
                    self.tjek_tillaeg_svar(data, [])
            return None
        if base is None and self.modus == "dry-run":   # intet er anvendt endnu (fx kørsel 2, hvor ægtefællerne står i skelettet)
            return None
        _krav(base is not None and base["s3_pakke_sha256"] == self.s3_pakke_sha, "KAEDE_TILLAEG_GRUNDLAG_AFVIGER",
              "hovedgodkendelsen er ikke anvendt i kørslen eller har en anden S3-pakke")
        self.aegteskab_opgaver = aegteskab_opgaver(data, self.hoveddata)
        raekker = self._tillaeg_raekker(data)
        self.tjek_maalpersoner(raekker)
        self.grundlag[TILLAEG_GRUNDLAG] = data
        sha = package_sha256(self.pakke)
        return {"noegle": {"afgoerelse_sha256": sha}, "dependency_class": "import_godkendelse",
                "grundlag": {"tillaeg_til": base["afgoerelse_sha256"], "s3_pakke_sha256": self.s3_pakke_sha, "afgoerelse_sha256": sha,
                             "dispositioner": raekker}}

    def _frosset_grundlag(self, filnavn: str) -> dict:
        try:
            return json.loads(self.laes_frossen(filnavn).decode("utf-8"))
        except ValueError:
            raise KaedeFejl("KAEDE_FROSSEN_AFVIGER", filnavn) from None

    def frisk_statistik(self) -> None:
        """Kaldes før hver tung læsning og skriver kun, når der kan være skrevet siden sidst. Uden statistik lige efter store indsættelser vælger
        databasen en kvadratisk plan: med 1.380 poster gav udvælgeren efter S5 ikke svar på 55 minutter, og på 5 sekunder med. Autovacuum når det
        ikke altid, og prods tidsgrænse er 2 minutter. En tør kørsel skriver heller ikke statistik."""
        if not self.statistik_gammel:
            return
        a = _psql_json(self.psql, HER / "rygrad_analyse.sql", self.vars(), "KAEDE_ANALYSE_FEJL", "frisk statistik")
        _krav(isinstance(a, dict) and _heltal(a.get("analyseret")), "KAEDE_ANALYSE_FEJL", "uddata har forkert form")
        self.statistik_gammel = False

    def udvaelg_igen(self, trin: dict) -> dict:
        self.frisk_statistik()
        data = _psql_json(self.psql, HER / trin["udvaelger"], self.vars(koersel=str(self.koersel), rygrad_profil=self.kp["profile_id"]),
                          "KAEDE_UDVAELG_FEJL", trin["navn"])
        self.valider_udvaelg(trin, data)
        return self.uden_bogtekst(trin, data)

    def tjek_tillaeg_uaendret(self, m: dict) -> None:
        """Som tjek_identitet_uaendret, for tillægget: den nuværende pakke skal med den frosne gate B og det frosne grundlag give præcis det
        frosne tillægs rækker. Et rettet valg eller et ændret dødskort efter anvendelsen ville ellers blive ignoreret stille."""
        grundlag = self._frosset_grundlag(TILLAEG_GRUNDLAG)
        self.delte = delte_klausuler(grundlag["aegtefaeller"])
        self.aegteskab_opgaver = aegteskab_opgaver(grundlag, self.hoveddata)
        try:
            frosne = m["operations"][0]["dispositioner"]
        except (KeyError, IndexError, TypeError):
            raise KaedeFejl("KAEDE_FROSSEN_AFVIGER", "tillægget har ingen dispositioner") from None
        try:
            nu = bim.tillaeg_dispositioner(self.pakke, gate=self.gates["B"], doedsgraense=self.kp["doedsgraense"],
                                           aegtefaeller=grundlag["aegtefaeller"], hovedposter=grundlag["hovedposter"], profilvalg=self.kp.get("valg"))
        except bim.ManifestFejl:
            nu = []
        aendret = sorted({d["noegle"] for d in frosne if d not in nu} | {d["noegle"] for d in nu if d not in frosne})
        _krav(not aendret, "KAEDE_TILLAEG_AENDRET",
              f"afgørelsespakken giver andre rækker end det frosne tillæg for {len(aendret)} nøgler, fx {', '.join(aendret[:3])}; sæt valgene "
              f"tilbage, eller slet {self._tillaeg_filer()}, hvis tillægget ikke er anvendt (et anvendt tillæg kan ikke ændres; fortryd importen)")
        self.tjek_tillaeg_svar(grundlag, frosne)   # et svar uden række (en ukendt ægtefælle, et `familie`) er ikke set af sammenligningen

    def _tillaeg_filer(self) -> str:
        rel = self.frossen.relative_to(self.basis)
        return f"{rel}/{self._tillaeg_fil()} og {rel}/{TILLAEG_GRUNDLAG}"

    def tjek_tillaeg_grundlag(self, trin: dict) -> None:
        """Et frosset tillæg, der ikke er anvendt: databasen skal stadig give det grundlag, rækkerne og dødskortene er afgjort af (ægtefællerne,
        dødsgrundlaget, klausulteksten og hovedgodkendelsen)."""
        _krav(self.udvaelg_igen(trin) == self._frosset_grundlag(TILLAEG_GRUNDLAG), "KAEDE_TILLAEG_GRUNDLAG_AENDRET",
              f"databasens grundlag for tillægget har ændret sig, siden det blev frosset; slet {self._tillaeg_filer()} og kør igen")

    def tjek_tilstand_uaendret(self, navn: str) -> None:
        """Codex-review af #786, fund 3: kørselsnummeret blev kun læst ved start. Er importen fortrudt og genåbnet siden, ville en stadig gyldig
        autorisation til et kørsel <n>-manifest åbne en batch i den nye kørsel (serveren binder batchen til importrækkens kørsel). Tilstanden
        læses derfor igen lige før hvert --apply. Vinduet mellem denne læsning og runnerens transaktion lukkes først af en kontrol i
        serveren (begin_import_kerne mod den låste importrække), som kræver DDL og ikke hører til denne gren."""
        t = _laes_tilstand(self.psql, self.import_id)
        _krav(t["koersel"] == self.koersel and t["status"] in IMPORT_STATUS_TILLADT and {**t["maal"], "lokal_kopi": self.lokal_kopi} == self.maal,
              "KAEDE_KOERSEL_AENDRET", f"{navn}: importen er ikke længere i kørsel {self.koersel} med en skrivbar status i samme database; autorisationen er ikke brugt, kør kæden igen")

    def tjek_kandidatgrundlag(self, led: str = "A") -> None:
        """Codex-review af #786, fund 4 (for led B: før tillægget anvendes, på samme måde): en gate A, der er frosset i en tidligere kørsel, er kun hovedgodkendelsens grundlag, hvis den stadig er
        gatens udfald: før godkendelsen anvendes, eksporteres og gates der igen (samme profil), og gatens poster i pakken (udfald, klynger,
        kandidater og kortets input-sha pr. persona) skal være de frosnes. Også en gate uden kandidater kontrolleres: en ny eller rettet
        prod-person kan være blevet kandidat, og S5 ville ellers oprette en dublet. Designvalg: hele gate-udfaldet sammenlignes (ikke kun
        eksportens hash), så en ændring uden betydning for importens klynger ikke stopper kæden."""
        frisk = self.eksporter_og_gate(led, f"led {led} (aktualitet)")
        self.tjek_gate_profil(frisk, led)
        tom = {**self.pakke, "runner_output": []}
        _krav(kg.gate_til_pakke(frisk, tom)["runner_output"] == kg.gate_til_pakke(self.gates[led], tom)["runner_output"],
              "KAEDE_KANDIDATGRUNDLAG_AENDRET",
              f"kandidatgrundlaget har ændret sig, siden gate {led} blev frosset, og {'hovedgodkendelsen' if led == 'A' else 'tillægget'} er ikke "
              f"anvendt; slet {self.frossen.relative_to(self.basis)}/gate-{led}.json og "
              f"{f'{self.frossen.relative_to(self.basis)}/01-godkendelse.json' if led == 'A' else self._tillaeg_filer()} og kør igen")

    def tjek_identitet_uaendret(self, m: dict) -> None:
        """Codex-review af #786, fund 1: identitetsrækkerne i den frosne (måske anvendte) godkendelse skal være dem, den nuværende pakke giver
        med den frosne gate A. Er godkendelsen anvendt, springer prøven (already_applied) pakketjekket over, og identitetsudvælgeren læser
        databasens dispositioner; et rettet kortvalg ville ellers give et frisk manifest med den nye pakkes sha og den gamle binding. Nye
        kortafgørelser (andre kort) ændrer ikke rækkerne. Klyngernes oprettelsesposter kommer fra databasen, ikke pakken: de tages fra rækkerne."""
        try:
            frosne = [d for d in m["operations"][0]["dispositioner"] if d["art"] == "identitet"]
            op = {d["vaerdi"]["klynge"]: d["vaerdi"]["oprettelsespost"] for d in frosne if d["vaerdi"]["grundlag"] == "klynge"}
        except (KeyError, IndexError, TypeError):
            raise KaedeFejl("KAEDE_FROSSEN_AFVIGER", "godkendelsen har ingen dispositioner") from None
        try:
            nu = bim._identitetsraekker(self.gates["A"], self.pakke_a, op, bim.samme_person_aliasser(self.pakke_a, self.kp.get("valg")))
        except bim.ManifestFejl:
            nu = []
        aendret = sorted({d["noegle"] for d in frosne if d not in nu} | {d["noegle"] for d in nu if d not in frosne})
        _krav(not aendret, "KAEDE_IDENTITET_AENDRET",
              f"afgørelsespakken giver andre identitetsvalg end den frosne godkendelse for {len(aendret)} personaer, fx {', '.join(aendret[:3])}; "
              "sæt valgene tilbage (en anvendt godkendelse kan ikke ændres; fortryd importen for at vælge om)")

    def tjek_godkendelse_uaendret(self, m: dict) -> None:
        """Codex' slutreview af #786, fund 2: alle hovedgodkendelsens rækker (også dødskort, slægt, dispositioner og par) skal være dem, den
        nuværende pakke giver med den frosne gate A og det frosne grundlag. S5 læser databasens rækker, så et svar, der er rettet efter
        anvendelsen, ville ellers blive ignoreret. Databasens grundlag har flyttet sig efter S5 og spørges ikke. Parrene tages af inputfilen, når
        den kan læses; ellers af det frosne grundlag (godkendelse_input og s8 melder selv en fil, der mangler eller er forkert)."""
        self.tjek_identitet_uaendret(m)
        grundlag = self._frosset_grundlag(GODKENDELSE_GRUNDLAG)
        op = m["operations"][0]
        frosne = op["dispositioner"]
        _krav(op.get("s3_pakke_sha256") == self.s3_pakke_sha, "KAEDE_GODKENDELSE_AENDRET", "den frosne hovedgodkendelse har en anden S3-pakke end --s3-pakke-sha256")
        try:
            inp = self.godkendelse_input()
            par, navnepar = inp["par"], inp["navnepar"]
        except KaedeFejl:
            par, navnepar = grundlag["par"], None
        self.navnepar_svar = grundlag.get("navnepar_svar", [])
        svar = {(a["noegle"]["record_key"], a["input_sha256"]) for a in self.pakke_a["afgoerelser"]
                if a["noegle"].get("praedikat") == NAVNEPAR_KORT and a["valg"] == NAVNEPAR_VALG}
        vaek = [_navnepar_noegle(x)["record_key"] for x in self.navnepar_svar if (_navnepar_noegle(x)["record_key"], x["input_sha256"]) not in svar]
        _krav(not vaek, "KAEDE_GODKENDELSE_AENDRET", f"svaret på {len(vaek)} navnepar-kort er fjernet eller ændret, siden hovedgodkendelsen blev frosset, fx "
              f"{', '.join(vaek[:3])}; sæt svarene tilbage, eller slet {self.frossen.relative_to(self.basis)}/{self._godkendelse_fil()}, hvis godkendelsen ikke er anvendt")
        self.hoveddata = grundlag["udvaelg"]["doedsgrundlag"]
        self.familie_opgaver = familie_udfald(frosne, self.hoveddata)["opgaver"]
        self.familie_led = familie_led(frosne, self.hoveddata)
        hvorfor = ""
        try:
            nu, _ = self._godkendelse_raekker(grundlag["udvaelg"], dispositioner_fra_afgoerelser(self.pakke_a, self.kp, None), par, navnepar)
        except bim.ManifestFejl as fejl:   # et svar er fjernet eller kan ikke længere bygges
            nu, hvorfor = [], f" ({fejl.kode})"
        aendret = sorted({d["noegle"] for d in frosne if d not in nu} | {d["noegle"] for d in nu if d not in frosne})
        _krav(not aendret, "KAEDE_GODKENDELSE_AENDRET",
              f"afgørelsespakken giver andre rækker{hvorfor} end den frosne hovedgodkendelse for {len(aendret)} nøgler, fx {', '.join(aendret[:3])}; "
              f"sæt svarene tilbage, eller slet {self.frossen.relative_to(self.basis)}/{self._godkendelse_fil()}, hvis godkendelsen ikke er anvendt "
              "(en anvendt godkendelse kan ikke ændres; fortryd importen for at svare om)")

    @staticmethod
    def _godkendelse_fil() -> str:
        return f"{next(i for i, t in enumerate(RYGRAD_TRIN) if t['navn'] == 'godkendelse'):02d}-godkendelse.json"

    @staticmethod
    def _tillaeg_fil() -> str:
        return f"{next(i for i, t in enumerate(RYGRAD_TRIN) if t.get('tillaeg')):02d}-tillaeg.json"

    def tjek_godkendelse_grundlag(self, trin: dict) -> None:
        """Codex' slutreview af #786, fund 3: før en frossen, ikke anvendt hovedgodkendelse skrives, skal databasen stadig give det grundlag,
        svarene er afgivet på (dødsgrundlag, bogens tekst, slægter, stamtavleplaceringer og S3-batches)."""
        svar = self.navnepar_svar
        shaer = self._navnepar_shaer([{k: x[k] for k in ("barn", "foraelder")} for x in svar])[0] if svar else {}
        _krav(self.udvaelg_igen(trin) == self._frosset_grundlag(GODKENDELSE_GRUNDLAG)["udvaelg"]
              and all(shaer[(x["barn"], x["foraelder"])] == x["input_sha256"] for x in svar), "KAEDE_GODKENDELSE_GRUNDLAG_AENDRET",
              "databasens grundlag for hovedgodkendelsen har ændret sig, siden den blev frosset; slet "
              f"{self.frossen.relative_to(self.basis)}/{self._godkendelse_fil()} og kør igen")

    def _udeladelser(self, navn: str, filnavn: str) -> dict:
        """Rapportens felter for det, trinnet ikke skriver, så et menneske ser det før frysningen: `udeladt` (udvælgerens antal) og `sprunget_over`
        ({klasse: {grund: antal}}; for et frosset trin tallene fra frysningen), kun faste ord og tal. `ubrugte_svar` er de svar, et andet svar gør
        overflødige, med kortets nøgle ({art, noegle, grund}); aldrig navne. `svar_ikke_kontrolleret` (tør kørsel) er antallet af svar om ægtefæller,
        der ikke er skrevet endnu, og `delte_klausuler` de ægtefæller, som står i samme klausul hos samme hovedperson (måske »eller«)."""
        sprunget = self.sprunget.get(navn) or self.indeks.get(filnavn, {}).get("sprunget_over")
        return {**({"udeladt": self.udeladt[navn]} if navn in self.udeladt else {}), **({"sprunget_over": sprunget} if sprunget else {}),
                **({"ubrugte_svar": self.ubrugte[navn]} if self.ubrugte.get(navn) else {}),
                **({"delte_klausuler": [list(g) for g in self.delte]} if navn == "tillaeg" and self.delte else {}),
                **({"svar_ikke_kontrolleret": self.ukontrolleret} if navn == "tillaeg" and self.ukontrolleret else {})}

    def manifest_skrevet(self, manifest: dict) -> bool:
        """Står der en batch for det frosne manifest, som ikke er fortrudt? Så afgør prøven som før, om trinnet er færdigt."""
        r = _psql_json(self.psql, HER / ANVENDT_SQL, {"manifest_sha": manifest["manifest_content_sha256"],
                                                      "preview_sha": manifest["provenance"]["database_preview_sha256"]}, "KAEDE_UDVAELG_FEJL", "anvendt-kontrol")
        _krav(isinstance(r, dict) and _heltal(r.get("batches")), "KAEDE_UDVAELG_FEJL", "anvendt-kontrollens uddata har forkert form")
        return r["batches"] > 0

    def runner_trin(self, nr: int, trin: dict) -> None:
        navn = trin["navn"]
        if trin.get("tillaeg") and not (TILLAEG_UNDERSTOETTET or self.lokal_kopi):
            raise _Venter("venter_paa_tillaeg", fejl="KAEDE_TILLAEG_IKKE_UNDERSTOETTET: tillægget i prod kræver projektejerens særskilte ja "
                          "(runbook 2026-12-20-7b-l1b-import-ddl.md §8.4); på en lokal kopi: --lokal-kopi")
        slettes = any(bim.OPERATIONSKLASSE.get(k) == bim.SLETTES for k in trin["klasser"])
        filnavn = f"{nr:02d}-{navn}.json"
        frossen = self.frossen / filnavn
        frisk = not frossen.exists()
        if not frisk:   # genkørsel: det frosne manifest bygges ikke igen (godkendelsen ville ellers drifte)
            sti, raa = frossen, self.laes_frossen(filnavn)
            try:
                m = json.loads(raa.decode("utf-8"))
                ok = m["import"]["id"] == self.import_id and (m.get("koersel") == self.koersel if slettes else "koersel" not in m)
            except (ValueError, KeyError, TypeError):
                ok = False
            _krav(ok, "KAEDE_FROSSEN_AFVIGER", filnavn)
            if navn == "godkendelse":
                self.tjek_godkendelse_uaendret(m)
            elif trin.get("tillaeg"):
                self.tjek_tillaeg_uaendret(m)
        else:
            # Godkendelsen er altid frosset, før noget senere kører: findes et senere frosset trin uden den, er grundlaget væk
            # (serveren har den, og en ny eksport ville give en anden).
            # Godkendelsens egen grundlagsfil fryses lige før manifestet og er ikke et senere trin (et afbrud, eller manifestet er slettet).
            _krav(navn != "godkendelse" or not any(not k.startswith("gate-") and k not in (filnavn, GODKENDELSE_GRUNDLAG)
                                                    and (self.frossen / k).exists() for k in self.indeks), "KAEDE_FROSSEN_MANGLER", f"{filnavn} mangler, men senere trin er frosset")
            bygget = self.bygg(trin)
            if bygget is None:
                self.rapport.append({"navn": navn, "status": "trin_tomt", **self._udeladelser(navn, filnavn)})
                return
            raa, m = bygget
            _mappe(self.proeve)
            sti = self.proeve / filnavn
            _skriv_rygrad(sti, raa)
        pakke_sha = package_sha256(self.pakke)
        filsha = hashlib.sha256(raa).hexdigest()
        argv = ["--manifest", str(sti), "--manifest-sha256", filsha, "--preview-sha256", m["provenance"]["database_preview_sha256"]]
        a = self.autor.get(navn)
        autoriseret = a is not None and a["manifest_sha256"] == filsha
        # Et frosset manifest er prøvet, da det blev frosset. Er det autoriseret og ikke skrevet, gentages prøven ikke: den ville bruge af
        # autorisationens 10 minutter. `--apply` er én transaktion, der rulles tilbage ved en fejl, og kontrollerne nedenfor kører stadig.
        spring = self.modus == "apply" and not frisk and autoriseret and not self.manifest_skrevet(m)
        kode, stdout, stderr = (0, "", "") if spring else self.runner([*argv, "--dry-run"])
        proeve = "finalized" if spring else _runner_status(stdout)
        post = {"navn": navn, "manifest_sha256": filsha, "proeve": PROEVET_VED_FRYSNING if spring else proeve, "exit": kode, "status": proeve,
                **self._udeladelser(navn, filnavn),
                **({"vielser_til_tillaeg": self.til_tillaeg} if navn == "godkendelse" and self.til_tillaeg else {})}
        self.rapport.append(post)
        if not slettes and _gammel_koersel(kode, stderr):   # Å6: kun skelet; på et slettes-trin er koden en fejl
            post["status"] = SKELET_GAMMEL_STATUS
            return
        if kode != 0 or proeve not in PROEVE_STATUS:
            raise _Venter("stoppet", fejl=_fejllinje(kode, proeve, stderr))
        if not frisk and proeve == "finalized":
            # Et frosset, endnu ikke anvendt trin bygget af en anden pakke end den nuværende (også godkendelsen: er den anvendt, er
            # prøven already_applied og tjekket kører ikke). M1: vejen ud er at slette filen, så trinnet bygges igen.
            _krav(self.indeks[filnavn].get("pakke_sha256") == pakke_sha, "KAEDE_PAKKE_AENDRET",
                  f"{filnavn} er frosset ud fra en anden afgørelsespakke og er ikke anvendt; slet "
                  f"{self.frossen.relative_to(self.basis)}/{filnavn} for at bygge trinnet igen")
            bundet = self.indeks[filnavn].get("input_sha256")
            # V-a: de pinnede inputfiler (godkendelse, S3-filer, relationspersonaer) er de frosnes. Har trinnet pinnede input, kræves
            # indeksrækkens `input_sha256` (MINDRE 2): en række uden den kan ikke bekræftes og springes ikke over.
            if bundet is not None or self.har_pinnede_input(trin):
                hvorfor = ""
                try:
                    nu = self.input_shas(trin)
                except KaedeFejl as fejl:
                    nu, hvorfor = None, f" (kan ikke bekræftes: {fejl.kode})"
                _krav(nu is not None and nu == bundet, "KAEDE_INPUT_AENDRET",
                      f"{filnavn} er frosset ud fra andre inputfiler end de nuværende{hvorfor}"
                      f"{' (indeksrækken har ingen input_sha256)' if bundet is None else ''} og er ikke anvendt; slet "
                      f"{self.frossen.relative_to(self.basis)}/{filnavn} for at bygge trinnet igen")
        if self.modus == "apply" and frisk:   # først nu, efter en prøve der kunne køre: det bygget fryses
            # MINDRE 2: de sha'er, manifestet er bygget af (`provenance`), ikke læst igen; relationspersonaernes manifest er selv filen.
            ins = self.input_shas(trin) if trin.get("fil") == "relationspersona" else m["provenance"].get("input_sha256")
            grundlag = TILLAEG_GRUNDLAG if trin.get("tillaeg") else GODKENDELSE_GRUNDLAG if navn == "godkendelse" else None
            if grundlag is not None:   # grundlaget først: en frossen godkendelse uden det kan ikke efterprøves
                self.frys(grundlag, json.dumps(self.grundlag[grundlag], ensure_ascii=False, sort_keys=True).encode("utf-8"), pakke_sha256=pakke_sha)
            sti = self.frys(filnavn, raa, pakke_sha256=pakke_sha, **({"input_sha256": ins} if ins is not None else {}),
                            **({"sprunget_over": self.sprunget[navn]} if self.sprunget.get(navn) else {}))
            argv[1] = str(sti)
        if proeve == "already_applied" or self.modus == "dry-run":
            return
        if navn == "godkendelse":
            if self.gate_frossen.get("A"):
                self.tjek_kandidatgrundlag()
            if not frisk:
                self.tjek_godkendelse_grundlag(trin)
        if trin.get("tillaeg"):
            if self.gate_frossen.get("B"):
                self.tjek_kandidatgrundlag("B")
            if not frisk:
                self.tjek_tillaeg_grundlag(trin)
        if not frisk and "import_godkendelse" in trin["klasser"]:
            self.tjek_maalpersoner(m["operations"][0]["dispositioner"])
        if not autoriseret:
            post["status"] = None
            raise _Venter("venter_paa_autorisation")
        self.tjek_tilstand_uaendret(navn)
        self.statistik_gammel = True
        kode, stdout, stderr = self.runner([*argv, "--apply", "--authorization", json.dumps(a["authorization"], separators=(",", ":"))])
        status = _runner_status(stdout)
        post.update(exit=kode, status=status)
        if kode != 0 or status not in OK_STATUS:
            raise _Venter("stoppet", fejl=_fejllinje(kode, status, stderr))

    # -- dækning og skrevet ------------------------------------------------------------------------------------------
    def daekning(self, trin: dict) -> None:
        self.frisk_statistik()
        d = _psql_json(self.psql, HER / "rygrad_daekning.sql", self.vars(), "KAEDE_DAEKNING_FEJL", "dækning")
        _krav(isinstance(d, dict) and _heltal(d.get("hul")) and d["hul"] >= 0 and isinstance(d.get("raekker"), list),
              "KAEDE_DAEKNING_FEJL", "uddata har forkert form")
        self.rapport.append({"navn": trin["navn"], "hul": d["hul"]})
        if d["hul"] > 0:
            raise _Venter("venter_paa_daekning", aabne_kort=d["raekker"])

    def skrevet(self, trin: dict) -> None:
        if self.modus != "apply":
            return
        res = _psql_json(self.psql, HER / "rygrad_skrevet.sql", self.vars(), "KAEDE_SKREVET_FEJL", "red_import_skrevet")
        _krav(isinstance(res, dict) and res.get("status") == "skrevet", "KAEDE_SKREVET_FEJL", "importen blev ikke skrevet")
        self.rapport.append({"navn": trin["navn"], "status": "skrevet"})


def _rygrad_profil(basis: Path) -> dict:
    """Rygradsprofilens kædeprofil; den ejer alle L1b-klasserne (trinnene får hver sin delmængde)."""
    try:
        kp = bim.kaedeprofil(load_profile(basis / RYGRAD_PROFIL))
    except (ProfileError, bim.ManifestFejl) as fejl:
        raise KaedeFejl("KAEDE_PROFIL_UGYLDIG", f"{RYGRAD_PROFIL}: {fejl}") from None
    _krav("doedsgraense" in kp and "gate" in kp, "KAEDE_PROFIL_KLASSE_AFVIGER", f"{RYGRAD_PROFIL} er ikke en rygradsprofil")
    return kp


def laes_udelukkede(kp: dict, sti: "Path | None") -> bv.Vaern:
    """De poster, hvis tekst ikke må stå på et kort. En profil med svaret »kan leve« kræver listen, så den ikke kan glemmes."""
    kraeves = kp.get("valg", {}).get("kan_leve") is True
    _krav(kraeves == (sti is not None), "KAEDE_UDELUKKEDE_MANGLER" if kraeves else "KAEDE_UDELUKKEDE_UVENTET",
          "angiv --udelukkede (kildens positivliste): profilen har svaret kan_leve" if kraeves else "profilen har ikke svaret kan_leve")
    try:
        return bv.laes_udelukkede(sti) if kraeves else bv.Vaern()
    except bv.VaernFejl as fejl:
        raise KaedeFejl("KAEDE_" + fejl.kode) from None


def _opgaver(navnepar_svar: list, familie: list = (), aegteskaber: list = ()) -> dict:
    """Det, redaktøren skal gøre i Redaktionen efter importen: et forælderled, bogen ikke giver nok til, at importen kan skrive (navnepar), og de led og
    ægteskaber, der ville røre en person, som findes i forvejen (familie_udfald og aegteskab_opgaver). Kun record_keys og tal."""
    ud = [*({"art": "foraelder_mangler", "barn": x["barn"], "foraelder": x["foraelder"]} for x in navnepar_svar), *familie, *aegteskaber]
    return {"opgaver": ud} if ud else {}


def _faerdig_import(basis: Path, koersel: int) -> dict:
    """Svaret for en import, der allerede er skrevet, med opgaverne fra det frosne grundlag, hvis kædemappen har det."""
    frossen = basis / RYGRAD_MAPPE / f"k{koersel}"
    laes = lambda navn: _laes_json(frossen / navn, "KAEDE_FROSSEN_AFVIGER") if (frossen / navn).is_file() else {}  # noqa: E731
    grundlag, manifest, tillaeg = laes(GODKENDELSE_GRUNDLAG), laes(_Rygrad._godkendelse_fil()), laes(TILLAEG_GRUNDLAG)
    doedsgrundlag = grundlag.get("udvaelg", {}).get("doedsgrundlag", [])
    try:
        raekker = manifest["operations"][0]["dispositioner"] if manifest else []
    except (KeyError, IndexError, TypeError):
        raise KaedeFejl("KAEDE_FROSSEN_AFVIGER", "godkendelsen har ingen dispositioner") from None
    return {"status": "faerdig", "trin": [], "allerede_skrevet": True, **_opgaver(
        grundlag.get("navnepar_svar", []), familie_udfald(raekker, doedsgrundlag)["opgaver"], aegteskab_opgaver(tillaeg, doedsgrundlag) if tillaeg else [])}


def har_samme_person(pakke: dict) -> bool:
    """Fejler aldrig: et svar, ingen læser, meldes af svar_i_pakken i trinnene."""
    return any(a["noegle"].get("praedikat") == "samme_person" or (a["noegle"].get("klasse") == "identity_rule" and kg.samme_person(a["valg"]) is not None)
               for a in pakke["afgoerelser"])


def rygrad_trin(pakke: dict) -> list:
    """[(nummer, trin)] for pakken; nummeret står i filnavnene og er RYGRAD_TRIN's plads, uanset om SAMME_SOM_TRIN er med."""
    med = har_samme_person(pakke)
    return [x for nr, t in enumerate(RYGRAD_TRIN) for x in ([(SAMME_SOM_NR, SAMME_SOM_TRIN)] if med and t["navn"] == SAMME_SOM_FOER else []) + [(nr, t)]]


def _koer_trin(r: _Rygrad) -> dict:
    for nr, trin in rygrad_trin(r.pakke):
        try:
            r.trin(nr, trin)
        except _Venter as v:
            return {"status": v.status, "trin": r.rapport, "stoppet_ved": trin["navn"], **v.ekstra}
        except bim.ManifestFejl as fejl:
            if fejl.kode == "MANIFEST_KORT_AABENT" and fejl.art in KORT_ARTER:   # et åbent kort er en ventende kæde, ikke en fejl
                return {"status": f"venter_paa_{fejl.art}", "trin": r.rapport, "stoppet_ved": trin["navn"], "fejl": str(fejl),
                        "aabne_kort": fejl.aabne_kort}
            return {"status": "stoppet", "trin": r.rapport, "stoppet_ved": trin["navn"], "fejl": str(fejl)}
        except (KaedeFejl, kg.GateFejl, PakkeFejl) as fejl:
            return {"status": "stoppet", "trin": r.rapport, "stoppet_ved": trin["navn"], "fejl": str(fejl)}
    return {"status": "faerdig", "trin": r.rapport}


def koer_rygrad(sti: Path, *, modus: str, runner: Runner = standard_runner, psql: PsqlKalder = standard_psql,
                s3_pakke_sha: str, afgoerelser: Path, afgoerelser_sha: str,
                gate: "Callable[[dict, str, dict], dict] | None" = None, s3_manifester=(), godkendelse_input: "Path | None" = None,
                godkendelse_input_sha: "str | None" = None, relationspersona_manifest: "Path | None" = None,
                relationspersona_manifest_sha: "str | None" = None, lokal_kopi: bool = False, udelukkede: "Path | None" = None) -> dict:
    """Kør L1b-trinnene (RYGRAD_TRIN) efter L1a-kæden (forudsætning: den er færdig; --rygrad i main sikrer det). Returnerer
    {"status": "faerdig"|"stoppet"|"venter_paa_<art>"|"venter_paa_autorisation"|"venter_paa_tillaeg"|"venter_paa_ddl", "trin", "stoppet_ved"?,
    "fejl"?, "aabne_kort"?, "opgaver"?}. `opgaver` er det, redaktøren skal gøre i Redaktionen efter importen (_opgaver: forældreled fra navnepar og til
    personer, der findes i forvejen, og ægteskaber hos dem; kun record_keys og tal); de vises, før godkendelsen og tillægget fryses. KaedeFejl betyder, at intet er kørt. `afgoerelser` er L1b's afgørelsespakke (med rygradsprofilen og
    kortenes afgørelser, bundet af `afgoerelser_sha` = filens sha256); `gate(eksport, led, taerskler)` er import-gate med profilens tærskler.
    Filerne er de input, databasen ikke har: `s3_manifester` (de finaliserede S3-manifester, som L1a's replay), `godkendelse_input`
    ({disposition, par}) og `relationspersona_manifest` (skelet-manifestet fra udtrækket), de to sidste sha-pinnet.
    `lokal_kopi` åbner vagterne for prod og erstatter `psql` og `runner` med dem, der er bundet til den kontrollerede lokale kopi: en kalder
    kan ikke få det ene uden det andet. `udelukkede` er kildens positivliste (laes_udelukkede)."""
    _tjek_privat_mappe(Path(sti).parent)
    _brug_fejlmappe(Path(sti).parent)
    if lokal_kopi:
        psql, runner = lokal_kopi_kald()
    _krav(modus in ("dry-run", "apply"), "KAEDE_MODUS_UGYLDIG", modus)
    _krav(isinstance(s3_pakke_sha, str) and HEX64.fullmatch(s3_pakke_sha), "KAEDE_S3_MANGLER", "angiv --s3-pakke-sha256")
    sti = Path(sti)
    basis = sti.parent
    kaede = laes_kaede(sti)
    actor = os.environ.get("DAA_REIMPORT_ACTOR_ID", "")
    _krav(UUID_RE.fullmatch(actor) is not None, "KAEDE_AKTOER_MANGLER", "DAA_REIMPORT_ACTOR_ID skal være en uuid")
    kp = _rygrad_profil(basis)
    _krav(isinstance(afgoerelser_sha, str) and HEX64.fullmatch(afgoerelser_sha), "KAEDE_AFGOERELSER_UGYLDIG", "sha mangler")
    pakke = _laes_json(Path(afgoerelser), "KAEDE_AFGOERELSER_UGYLDIG", sha=afgoerelser_sha)
    try:
        validate_package(pakke)
    except PakkeFejl as fejl:
        raise KaedeFejl("KAEDE_AFGOERELSER_UGYLDIG", str(fejl)) from None
    tjek_svarpakke(pakke, lokal_kopi)
    _krav({"profile_id": kp["profile_id"], "profile_sha256": kp["profile_sha256"]} in pakke["profiles"],
          "KAEDE_PROFIL_AFVIGER", "rygradsprofilen står ikke i afgørelsespakken med samme sha")
    # Codex-review af #786, fund 2: kortene (identitet, dødsgrundlag, køn, disposition) afgøres under rygradsprofilen. Opslagene i gaten og
    # byggeren ser kun nøgle og sha, så en kortafgørelse under en anden listet profil ville ellers lukke kortet.
    fremmed = [a for a in pakke["afgoerelser"] if a["art"] == kg.KORT_ART and a["noegle"].get("klasse") in bim.KORTKLASSER
               and a["profile_id"] != kp["profile_id"]]
    _krav(not fremmed, "KAEDE_KORT_PROFIL_AFVIGER",
          f"{len(fremmed)} kortafgørelser står under en anden profil end rygradsprofilen {kp['profile_id']}")
    tilstand = _laes_tilstand(psql, kaede["import_id"])
    if tilstand["status"] == "skrevet":   # en genkørsel efter red_import_skrevet: intet at gøre
        return _faerdig_import(basis, tilstand["koersel"])
    _krav(tilstand["status"] in IMPORT_STATUS_TILLADT, "KAEDE_IMPORT_STATUS", f"importens status er {tilstand['status']!r}")
    r = _Rygrad(basis, kaede, modus, _bundet_runner(runner, tilstand["maal"]), psql, gate, actor, kp, pakke, s3_pakke_sha, tilstand["koersel"], tilstand["maal"], filer={
        "s3_manifester": [Path(x) for x in s3_manifester], "godkendelse_input": (godkendelse_input, godkendelse_input_sha),
        "relationspersona": (relationspersona_manifest, relationspersona_manifest_sha)}, lokal_kopi=lokal_kopi)
    r.vaern, r.praefiks = laes_udelukkede(kp, udelukkede), kp.get("valg", {}).get("persona_key_prefix", "")
    res = _koer_trin(r)
    return {**res, **_opgaver(r.navnepar_svar, r.familie_opgaver, r.aegteskab_opgaver)}


def _er_skrevet(sti: Path, psql: PsqlKalder, lokal_kopi: bool = False) -> "int | None":
    """Kørslens nummer, når importen allerede er skrevet (red_import_skrevet), ellers None. Spørges før L1a: serveren afviser L1a's batches på en skrevet import
    (IMPORT_STATUS_UGYLDIG), så en genkørsel ville ellers melde en fejl, selv om alt er i orden. Kædemappens binding til databasen kontrolleres
    også her, ellers ville L1a skrive, før koer_rygrad afviser mappen."""
    t = _laes_tilstand(psql, laes_kaede(sti)["import_id"])
    if t["status"] == "skrevet":
        return t["koersel"]
    _tjek_maal(sti.parent / RYGRAD_MAPPE / f"k{t['koersel']}", {**t["maal"], "lokal_kopi": lokal_kopi})
    return None


def main(argv: "list[str] | None" = None, runner: Runner = standard_runner, psql: PsqlKalder = standard_psql) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0], epilog=(
        "Med registrerede S3-profiler tjekker --apply begge S3-manifester som replay før S4. "
        "Klar_til_s3 og faerdig har begge exit 0."))
    parser.add_argument("--kaede", required=True, help="kædefilen (data)")
    parser.add_argument("--fase1-sha256", help="godkendt SHA-256 for fase1-grundlag.json (påkrævet)")
    parser.add_argument("--fase2-sha256", help="SHA-256 for fase2-grundlag.json ved kørsel fra fase 2")
    parser.add_argument("--stop-foer-s4", action="store_true", help="stop efter S2b og returnér klar_til_s3")
    parser.add_argument("--s3-manifest", action="append", type=Path, default=[],
                        help="finaliseret S3-manifest, ét pr. observationsart")
    parser.add_argument("--s3-pakke-sha256", help="SHA-256 som projektejeren godkendte for s3-pakke.json")
    parser.add_argument("--krydstjek-afgoerelser", type=Path,
                        help="afgørelsespakke med krydstjekkets valg (hold_tilbage / par_forkert på record_placement)")
    parser.add_argument("--krydstjek-afgoerelser-sha256", help="godkendt SHA-256 for --krydstjek-afgoerelser")
    parser.add_argument("--rygrad", action="store_true", help="kør L1b-trinnene (RYGRAD_TRIN) efter en færdig L1a-kæde")
    parser.add_argument("--afgoerelser", type=Path, help="L1b's afgørelsespakke (med rygradsprofilen); kræves med --rygrad")
    parser.add_argument("--afgoerelser-sha256", help="godkendt SHA-256 for --afgoerelser")
    parser.add_argument("--godkendelse-input", type=Path,
                        help="{disposition: [...], par: [...]}: redaktørens dispositioner og forældreparrene (krydstjek_placering); kræves med --rygrad")
    parser.add_argument("--godkendelse-input-sha256", help="godkendt SHA-256 for --godkendelse-input")
    parser.add_argument("--relationspersona-manifest", type=Path,
                        help="relationspersonaernes skelet-manifest fra udtrækket (relationsprofilen, profiler/relationspersona.json); kræves først, "
                             "når kæden når trinnet relationspersona (udtrækket kan først laves efter S5)")
    parser.add_argument("--relationspersona-manifest-sha256", help="godkendt SHA-256 for --relationspersona-manifest")
    parser.add_argument("--udelukkede", type=Path, help="kildens positivliste (model_tilladelse.py): teksten i de udelukkede poster står aldrig på et kort; "
                                                         "kræves, når profilen har svaret kan_leve")
    parser.add_argument("--lokal-kopi", action="store_true",
                        help="kør mod en lokal kopi: åbner de trin, der i prod kræver projektejerens ja (runbook §8.4). Virker kun over en lokal "
                             "unix-socket (PGHOST=<socket-mappe>, PGDATABASE=<kopiens navn>) som superbruger; ellers " + lk.KODE)
    gruppe = parser.add_mutually_exclusive_group(required=True)
    gruppe.add_argument("--dry-run", action="store_true")
    gruppe.add_argument("--apply", action="store_true")
    args = parser.parse_args(argv)
    if args.rygrad and not (args.afgoerelser and args.afgoerelser_sha256 and args.s3_pakke_sha256 and args.godkendelse_input
                            and args.godkendelse_input_sha256):
        parser.error("--rygrad kræver --afgoerelser, --afgoerelser-sha256, --s3-pakke-sha256, --godkendelse-input og --godkendelse-input-sha256")
    if args.rygrad and args.stop_foer_s4:
        parser.error("--rygrad og --stop-foer-s4 udelukker hinanden (L1b kører først, når S4 er kørt)")
    modus = "apply" if args.apply else "dry-run"
    try:
        _tjek_privat_mappe(Path(args.kaede).parent)
        _brug_fejlmappe(Path(args.kaede).parent)
        if args.lokal_kopi:   # også L1a-delen, så hele kørslen kun kan ramme kopien
            psql, runner = lokal_kopi_kald()
        maal = {**_laes_maal(psql), "lokal_kopi": args.lokal_kopi}
        _bind_l1a(Path(args.kaede).parent, maal, skriv=args.apply)
        skrevet = _er_skrevet(Path(args.kaede), psql, args.lokal_kopi) if args.rygrad else None
        if skrevet is not None:
            print(json.dumps(_faerdig_import(Path(args.kaede).parent, skrevet), ensure_ascii=False, indent=2))
            return EXIT["faerdig"]
        resultat = koer_kaede(Path(args.kaede), modus="apply" if args.apply else "dry-run", runner=_bundet_runner(runner, maal), psql=psql,
                              stop_foer_s4=args.stop_foer_s4, s3_manifester=args.s3_manifest,
                              s3_pakke_sha=args.s3_pakke_sha256, fase1_sha=args.fase1_sha256, fase2_sha=args.fase2_sha256,
                              krydstjek_afgoerelser=args.krydstjek_afgoerelser,
                              krydstjek_afgoerelser_sha=args.krydstjek_afgoerelser_sha256, s3_sha_valgfri=args.rygrad, lokal_kopi=args.lokal_kopi)
        if args.rygrad and resultat["status"] == "faerdig":
            # STUB: at L1a er færdig (S4 kørt) sikres kun her; koer_rygrad kender ikke L1a-status (delplan §8, KAEDE_RYGRAD_FOER_S4).
            l1a = {k: resultat[k] for k in ("trin", "s3_batch_ids", "krydstjek") if k in resultat}
            resultat = {**koer_rygrad(Path(args.kaede), modus=modus, runner=runner, psql=psql, s3_pakke_sha=args.s3_pakke_sha256,
                                      afgoerelser=args.afgoerelser, afgoerelser_sha=args.afgoerelser_sha256, gate=standard_gate,
                                      s3_manifester=args.s3_manifest, godkendelse_input=args.godkendelse_input,
                                      godkendelse_input_sha=args.godkendelse_input_sha256,
                                      relationspersona_manifest=args.relationspersona_manifest,
                                      relationspersona_manifest_sha=args.relationspersona_manifest_sha256, lokal_kopi=args.lokal_kopi,
                                      udelukkede=args.udelukkede),
                        "l1a": l1a}
    except KaedeFejl as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return EXIT["stoppet"]
    print(json.dumps(resultat, ensure_ascii=False, indent=2))
    return EXIT[resultat["status"]]


if __name__ == "__main__":
    sys.exit(main())
