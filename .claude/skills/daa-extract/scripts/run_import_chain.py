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
S3-navne kommer fra ``--krydstjek-eksport`` (foraeldre_par_eksport.sql) med den godkendte
``--krydstjek-eksport-sha256``. Eksporten skal tilhøre kædens import, dens ``records`` skal være præcis previewets
source_evidence-records (fuldstændighed), hver række skal have den form, udled_par forventer, og en record_key i
``records``, den skal nævne de allerede placerede records og må ikke være tom (``KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG`` med
rækkens indeks). Er der en afviger (barnets slægtled er ikke forælderens + 1), stopper
kæden med status ``venter_paa_krydstjek`` (exit 5). Afgørelserne ligger i en særskilt, hash-bundet afgørelsesfil
(``--krydstjek-afgoerelser`` + ``--krydstjek-afgoerelser-sha256``; en afgørelsespakke med kun record_placement og
``hold_tilbage`` / ``par_forkert``). En afgørelse er bundet til den konkrete afvigelse (barnets S4-placering, forælderen,
forskellen, parrets kilde og for en klausulafledt afvigelse klausulens forekomst, spænd og reference; afvigerens
``input_sha256`` i rapporten). Hver afvigelse står for sig (én pr. barn, forælder, forskel og klausul), og der må højst
være én afgørelse pr. record. En afgørelse, der ikke passer til en aktuel afvigelse, står i
``krydstjek.forældede_afgoerelser``. ``par_forkert`` lukker kun den afgjorte afvigelse (parret eller barnets plads i
netop den klausul); placeringen står i S4.
``hold_tilbage`` placerer ikke recorden (``uafklaret`` i rapporten). To fail-closed vagter sikrer, at en allerede
placeret record ikke meldes uafklaret: (a) nævner eksportens ``placerede`` (databasens tilstand, da eksporten blev
lavet) en tilbageholdt record, stopper kæden (``KAEDE_KRYDSTJEK_ALLEREDE_PLACERET``); (b) kædens egne kvitteringer
(``kaede-kvitteringer.json`` i kørselsmappen: hvert anvendt placeringstrin, original eller afledt manifest, med sine
record_keys, skrevet privat og atomisk efter anvendelsen eller en ``already_applied``-prøve) skal alle stå i
``placerede``; ellers er eksporten fra før S4 (``KAEDE_KRYDSTJEK_EKSPORT_FORAELDET``). Kendt rest: vagt (b) bygger på
kørselsmappens lokale kvitteringer. Mangler kvitteringen for et anvendt placeringstrin (slettet kvittering, nedbrud
mellem anvendelse og kvittering, runnerfejl efter commit, ny kørselsmappe eller en kæde fra før kvitteringerne), og
godkendes en forældet eksport, kan en placeret record meldes ``uafklaret``. Kvitteringerne er heller ikke bundet til
databasen: genbruges kørselsmappen mod en frisk kopi med samme import, stopper kæden med
``KAEDE_KRYDSTJEK_EKSPORT_FORAELDET``; brug en ny kørselsmappe. PR 4 (Task 20) lukker resten ved at lade kæden selv
lave eksporten ved porten. Hvert placeringstrin med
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
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Callable

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))

import build_import_manifest as bim  # noqa: E402
from afgoerelsespakke import (  # noqa: E402
    KRYDSTJEK_VALG, SCHEMA_VERSION as SCHEMA_VERSION_PAKKE, PakkeFejl, afgoerelse_noegle_tekst, package_sha256,
    validate_package)
from build_creation_preview import preview_bytes  # noqa: E402
from build_source_evidence_manifest import er_unummereret_record_key  # noqa: E402
from compare_interpretation_proposal_projection import strict_json_loads  # noqa: E402
from krydstjek_placering import krydstjek_port  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402
from reimport_profile import ProfileError, load_profile  # noqa: E402

SCHEMA_VERSION = "import-chain-v2"
KAEDE_KLASSER = ("structure_create", "source_evidence", "clause_evidence", "record_persona_create",
                 "header_evidence", "record_placement")
KAEDE_NOEGLER = {"schema_version", "import_id", "pakke", "steps"}
S3_ARTER = ("person_post", "slaegt_tekst")
S3_PROFILER = {art: f"profiler/s3-{art}.json" for art in S3_ARTER}
S3_KLASSE = "interpretation_proposal"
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
        "venter_paa_krydstjek": 5}
PREVIEW_FIL = "preview.json"
HEX64 = re.compile(r"^[0-9a-f]{64}$")
UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
RUNNER = HER / "apply_reimport.R"

#: (returkode, stdout, stderr) for et runnerkald; kan erstattes i tests.
Runner = Callable[[list], "tuple[int, str, str]"]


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


def laes_kaede(sti: Path) -> dict:
    """Indlæs og valider kædefilens form (profiler, pakke og manifester læses af koer_kaede)."""
    return _valider_kaede(_laes_json(Path(sti), "KAEDE_ULAESELIG"))


def _valider_kaede(kaede: Any) -> dict:
    _krav(isinstance(kaede, dict) and KAEDE_NOEGLER <= set(kaede) <= KAEDE_NOEGLER | {"s3_profiler"}
          and kaede["schema_version"] == SCHEMA_VERSION,
          "KAEDE_FORM_UGYLDIG", f"kædefilen skal være {sorted(KAEDE_NOEGLER)} med schema_version {SCHEMA_VERSION}")
    if "s3_profiler" in kaede:
        s3 = kaede["s3_profiler"]
        _krav(isinstance(s3, dict) and set(s3) == set(S3_ARTER)
              and all(isinstance(s, str) and s.strip() for s in s3.values())
              and len(set(s3.values())) == len(S3_ARTER), "KAEDE_FORM_UGYLDIG", "s3_profiler")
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


def _pakke_for_kaeden(basis: Path, kaede: dict, profiler: dict) -> dict:
    """Kæden skal have præcis et trin pr. profil i pakken, med samme sha (fund 7)."""
    pkg = _laes_json(basis / kaede["pakke"], "KAEDE_PAKKE_ULAESELIG")
    try:
        validate_package(pkg)
    except PakkeFejl as fejl:
        raise KaedeFejl("KAEDE_PAKKE_ULAESELIG", str(fejl)) from None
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


def standard_runner(argv: list) -> "tuple[int, str, str]":
    r = subprocess.run(["Rscript", str(RUNNER), *argv], capture_output=True, text=True)
    return r.returncode, r.stdout, r.stderr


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


def _fejllinje(kode: int, status: "str | None", stderr: str) -> str:
    # Runnerens egen fejlkode (første linje af stderr) er den eneste detalje, der bringes videre.
    linje = next((l for l in stderr.splitlines() if l.strip()), "")
    return f"RUNNER_FEJL: exit {kode}, status {status}" + (f", {linje[:200]}" if linje else "")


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
    if not alle:
        return {}
    profiler = {}
    for art, path in S3_PROFILER.items():
        _krav(path in filer, kode)
        try:
            p = load_profile(basis / path, allow_proposal=True)
        except ProfileError:
            raise KaedeFejl(kode) from None
        _krav(p.get("operation") == S3_KLASSE and p["writer_config"].get("helpost_observation_kind") == art
              and alle.pop(p["profile_id"], None) == p["profile_sha256"], kode)
        profiler[p["profile_id"]] = (art, p)
    _krav(not alle, kode)
    return profiler


def _s3_replay(kaede, profiler, manifester, s3_sha, s1_records, runner):
    """Kræv replay af ét eksakt S3-manifest pr. observationsart i samme import."""
    _krav(len(manifester) == len(S3_ARTER) and isinstance(s3_sha, str) and HEX64.fullmatch(s3_sha),
          "KAEDE_S3_MANGLER", "angiv begge --s3-manifest og den godkendte --s3-pakke-sha256")
    code = "KAEDE_S3_GRUNDLAG_AFVIGER"
    probes = {}
    for path in manifester:
        try:
            raw = Path(path).read_bytes()
            manifest = strict_json_loads(raw.decode("utf-8"))
            art, p = profiler[manifest["source"]["profile_id"]]
            preview = manifest["provenance"]["database_preview_sha256"]
            operations = manifest["operations"]
            keys = {o["source_record_key"] for o in operations}
            valid = (manifest["import"] == {"id": kaede["import_id"], "package_sha256": s3_sha}
                     and manifest["source"] == {"id": p["source_id"], "profile_id": p["profile_id"],
                                                "profile_sha256": p["profile_sha256"]}
                     and art not in probes and isinstance(preview, str) and HEX64.fullmatch(preview)
                     and keys and keys == s1_records.get(art) and len(operations) == len(keys)
                     and all(o["dependency_class"] == S3_KLASSE for o in operations))
        except (OSError, ValueError, KeyError, TypeError):
            raise KaedeFejl(code) from None
        _krav(valid, code)
        probes[art] = ["--manifest", str(path), "--manifest-sha256", hashlib.sha256(raw).hexdigest(),
                       "--preview-sha256", preview, "--dry-run"]

    batches = {}
    for art in S3_ARTER:
        exitcode, stdout, _ = runner(probes[art])
        result = _runner_resultat(stdout)
        batch_id = result.get("batch_id")
        _krav(exitcode == 0 and result.get("status") == "already_applied"
              and isinstance(batch_id, str) and UUID_RE.fullmatch(batch_id) and batch_id not in batches.values(),
              "KAEDE_S3_IKKE_FINALISERET", art)
        batches[art] = batch_id
    return batches


EKSPORT_UGYLDIG = "KAEDE_KRYDSTJEK_EKSPORT_UGYLDIG"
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


def _tjek_eksport(eksport: Any, kaede: dict, elementer: list) -> None:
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


def _laes_afgoerelser(sti, sha, pakke: dict) -> dict:
    """Krydstjekkets afgørelsesfil: en afgørelsespakke med kun hold_tilbage/par_forkert på record_placement."""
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
    registreret = {p["profile_id"]: p["profile_sha256"] for p in pakke["profiles"]}
    _krav(all(registreret.get(p["profile_id"]) == p["profile_sha256"] for p in afg["profiles"]),
          AFGOERELSER_UGYLDIG, "profil uden for kædens pakke")
    _krav(not afg["runner_output"] and all(
        set(a["noegle"]) == {"record_key", "klasse"} and a["noegle"]["klasse"] == "record_placement"
        and a["valg"] in KRYDSTJEK_VALG for a in afg["afgoerelser"]), AFGOERELSER_UGYLDIG,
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


def _krydstjek(basis: Path, filer: dict, kaede: dict, pakke: dict, placeringstrin: dict, eksport_sti, eksport_sha,
               afgoerelser_sti, afgoerelser_sha) -> dict:
    """Porten mellem S3 og S4 (7b L1b): placeringerne er de verificerede S4-operationers grundlag (``placeringstrin``:
    {trinnavn: (filsha, manifest)}), holdt op mod kædens hash-bundne preview; klausuler og S3-navne fra den godkendte
    eksport (efter S3), menneskets valg fra den godkendte afgørelsesfil. Resultatet er
    krydstjek_placering.krydstjek_port's, plus shaer til kørselsrapporten."""
    _krav(eksport_sti is not None and isinstance(eksport_sha, str) and HEX64.fullmatch(eksport_sha),
          "KAEDE_KRYDSTJEK_MANGLER", "angiv --krydstjek-eksport og --krydstjek-eksport-sha256")
    _krav(PREVIEW_FIL in filer, GRUNDLAG_AFVIGER)
    preview = _laes_json(basis / PREVIEW_FIL, GRUNDLAG_AFVIGER, sha=filer[PREVIEW_FIL])
    try:
        elementer = bim._valider_preview(preview)
    except bim.ManifestFejl:
        raise KaedeFejl(GRUNDLAG_AFVIGER) from None
    eksport = _laes_json(Path(eksport_sti), EKSPORT_UGYLDIG, sha=eksport_sha)
    _tjek_eksport(eksport, kaede, elementer)
    # Vagt (b): kædens egne kvitteringer. Har et tidligere kørsel anvendt et placeringstrin, skal alle dets records stå i
    # eksportens placerede; ellers er eksporten fra før S4 (forældet), og en tilbageholdelse kunne skjule en placering.
    kvitteret = {k for poster in laes_kvitteringer(basis, kaede).values() for p in poster for k in p["record_keys"]}
    mangler = sorted(kvitteret - set(eksport["placerede"]))
    _krav(not mangler, EKSPORT_FORAELDET,
          f"kædens kvitteringer viser placerede records, som eksportens placerede mangler: {', '.join(mangler)}")
    afg = _laes_afgoerelser(afgoerelser_sti, afgoerelser_sha, pakke)
    placeringer, oevrige = _placeringer_i_s4(placeringstrin, elementer)
    resultat = krydstjek_port({"klausuler": eksport["klausuler"], "s3_navne": eksport["s3_navne"]}, placeringer, afg,
                              oevrige)
    allerede = sorted(set(resultat["hold_tilbage"]) & set(eksport["placerede"]))
    _krav(not allerede, ALLEREDE_PLACERET,
          f"hold_tilbage på records, der allerede er placeret (afstem dem først): {', '.join(allerede)}")
    resultat["uafklaret"] = list(resultat["hold_tilbage"])
    resultat["eksport_sha256"] = eksport_sha
    if afgoerelser_sti is not None:
        resultat["afgoerelser_sha256"] = afgoerelser_sha
    return resultat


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


KVITTERINGER = "kaede-kvitteringer.json"
KVITTERING_UGYLDIG = "KAEDE_KVITTERING_UGYLDIG"
KVITTERING_FEJL = "KAEDE_KVITTERING_FEJL"
EKSPORT_FORAELDET = "KAEDE_KRYDSTJEK_EKSPORT_FORAELDET"


def laes_kvitteringer(basis: Path, kaede: dict) -> dict:
    """Kædens egne kvitteringer for anvendte placeringstrin (7b L1b): {trinnavn: [{manifest_sha256, status,
    record_keys}]}. Ingen fil = ingen kvittering; en fejlformet fil eller en fra en anden import er en kædefejl."""
    sti = basis / KVITTERINGER
    if not sti.exists() and not sti.is_symlink():
        return {}
    data = _laes_json(sti, KVITTERING_UGYLDIG)
    _krav(isinstance(data, dict) and set(data) == {"import_id", "trin"} and data["import_id"] == kaede["import_id"]
          and isinstance(data["trin"], dict)
          and all(isinstance(poster, list) and all(
              isinstance(p, dict) and isinstance(p.get("manifest_sha256"), str) and isinstance(p.get("status"), str)
              and isinstance(p.get("record_keys"), list) and all(isinstance(k, str) for k in p["record_keys"])
              for p in poster) for poster in data["trin"].values()), KVITTERING_UGYLDIG)
    return data["trin"]


def _kvitter(basis: Path, kaede: dict, s: dict, filsha: str, operations: list, status: str) -> None:
    """Skriv kvitteringen for et anvendt placeringstrin (original eller afledt manifest, også ``already_applied``):
    trinnets manifest-sha og de record_keys, det placerede. Privat og atomisk; en skrivefejl er en kædefejl."""
    trin = laes_kvitteringer(basis, kaede)
    poster = trin.setdefault(s["navn"], [])
    if any(p["manifest_sha256"] == filsha for p in poster):
        return
    poster.append({"manifest_sha256": filsha, "status": status,
                   "record_keys": sorted(o.get("source_record_key") for o in operations)})
    try:
        write_private_replace(basis / KVITTERINGER, preview_bytes({"import_id": kaede["import_id"], "trin": trin}))
    except (OSError, PrivateIOError) as fejl:
        raise KaedeFejl(KVITTERING_FEJL, f"{KVITTERINGER}: {type(fejl).__name__}") from None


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


def koer_kaede(sti: Path, *, modus: str, runner: Runner = standard_runner, stop_foer_s4: bool = False,
               s3_manifester=(), s3_pakke_sha=None, fase1_sha=None, fase2_sha=None, krydstjek_eksport=None,
               krydstjek_eksport_sha=None, krydstjek_afgoerelser=None, krydstjek_afgoerelser_sha=None) -> dict:
    """Kør kæden. Returnerer {"status": "faerdig"|"klar_til_s3"|"stoppet"|"venter_paa_manifest"|"venter_paa_autorisation"
    |"venter_paa_krydstjek", "trin": [...], "stoppet_ved"?, "fejl"?, "krydstjek"?}. En KaedeFejl betyder, at intet er
    kørt. Med S3-kontrol (--apply til og med S4) kræves krydstjekket mellem S3 og S4; ``venter_paa_krydstjek`` stopper
    kæden, så længe en afviger ikke er afgjort i den godkendte afgørelsesfil (``hold_tilbage`` / ``par_forkert``)."""
    _krav(modus in ("dry-run", "apply"), "KAEDE_MODUS_UGYLDIG", modus)
    _krav(not stop_foer_s4 or modus == "apply", "KAEDE_MODUS_UGYLDIG", "--stop-foer-s4 kræver --apply")
    sti = Path(sti)
    basis = sti.parent
    kaede, filer = _godkendt_kaede(sti, fase1_sha, fase2_sha)
    profiler = {s["navn"]: _profil_for_trin(basis, s) for s in kaede["steps"]}
    pakke = _pakke_for_kaeden(basis, kaede, profiler)
    pakke_sha = package_sha256(pakke)
    s3_profiler = _registrerede_s3_profiler(basis, pakke, filer)
    krav_s3 = modus == "apply" and bool(s3_profiler) and not stop_foer_s4
    _krav(krav_s3 or not (s3_manifester or s3_pakke_sha or krydstjek_eksport or krydstjek_eksport_sha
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
                krydstjek = _krydstjek(basis, filer, kaede, pakke, placeringstrin, krydstjek_eksport,
                                       krydstjek_eksport_sha, krydstjek_afgoerelser, krydstjek_afgoerelser_sha)
                if krydstjek["afviger"]:
                    return stop("venter_paa_krydstjek", s)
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
        if kode != 0 or proeve not in PROEVE_STATUS:
            return stop("stoppet", s, _fejllinje(kode, proeve, stderr))
        # Kædens egen kvittering for et anvendt placeringstrin (vagt b ved næste kørsels port).
        kvitter = krav_s3 and s["klasse"] == "record_placement"
        if proeve == "already_applied" or modus == "dry-run":
            if kvitter and proeve == "already_applied":
                try:
                    _kvitter(basis, kaede, s, filsha, operations, proeve)
                except KaedeFejl as fejl:
                    return stop("stoppet", s, str(fejl))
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
        if kvitter:
            try:
                _kvitter(basis, kaede, s, filsha, operations, status)
            except KaedeFejl as fejl:
                return stop("stoppet", s, str(fejl))
    resultat = {"status": "faerdig", "trin": rapport}
    if s3_batches:
        resultat["s3_batch_ids"] = s3_batches
    if krydstjek:
        resultat["krydstjek"] = krydstjek
    return resultat


def main(argv: "list[str] | None" = None, runner: Runner = standard_runner) -> int:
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
    parser.add_argument("--krydstjek-eksport", type=Path,
                        help="foraeldre_par_eksport.sql's JSON (klausuler og S3-navne, efter S3); kræves før S4")
    parser.add_argument("--krydstjek-eksport-sha256", help="godkendt SHA-256 for --krydstjek-eksport")
    parser.add_argument("--krydstjek-afgoerelser", type=Path,
                        help="afgørelsespakke med krydstjekkets valg (hold_tilbage / par_forkert på record_placement)")
    parser.add_argument("--krydstjek-afgoerelser-sha256", help="godkendt SHA-256 for --krydstjek-afgoerelser")
    gruppe = parser.add_mutually_exclusive_group(required=True)
    gruppe.add_argument("--dry-run", action="store_true")
    gruppe.add_argument("--apply", action="store_true")
    args = parser.parse_args(argv)
    try:
        resultat = koer_kaede(Path(args.kaede), modus="apply" if args.apply else "dry-run", runner=runner,
                              stop_foer_s4=args.stop_foer_s4, s3_manifester=args.s3_manifest,
                              s3_pakke_sha=args.s3_pakke_sha256, fase1_sha=args.fase1_sha256, fase2_sha=args.fase2_sha256,
                              krydstjek_eksport=args.krydstjek_eksport,
                              krydstjek_eksport_sha=args.krydstjek_eksport_sha256,
                              krydstjek_afgoerelser=args.krydstjek_afgoerelser,
                              krydstjek_afgoerelser_sha=args.krydstjek_afgoerelser_sha256)
    except KaedeFejl as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return EXIT["stoppet"]
    print(json.dumps(resultat, ensure_ascii=False, indent=2))
    return EXIT[resultat["status"]]


if __name__ == "__main__":
    sys.exit(main())
