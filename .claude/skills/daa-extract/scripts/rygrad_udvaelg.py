"""Udvælgerkontrakterne for L1b-kæden (7b L1b, Task 20f): den lukkede form af udvælgerens JSON pr. klasse.

Udvælgerne er læse-kun SQL-filer (Task 20g); hver svarer med JSON, som kæden validerer her, før noget bygges:

    {"import_id": uuid, "koersel": heltal >= 1, "kort": [{art, noegle, grund, input_sha256}], <formens nøgler>}

Formens nøgler er `elementer` (previewelementer `{noegle, dependency_class, grundlag}`), `manifest` (relationspersona: et færdigt
skeletmanifest) eller godkendelsens inputlister. Alt ukendt afvises med KAEDE_UDVAELG_UGYLDIG og elementets indeks, som
`run_import_chain._tjek_eksport`. Grundlagets egne felter lukkes af byggerne i `build_import_manifest`; her ligger selektorkontrakterne,
byggerne ikke kan kontrollere:

* B35i (køn): `antal_kilder` {persona_key: n} er antallet af personens ikke-afviste `person.title`-fortolkninger i databasen; udvælgeren
  må ikke selv frasortere ikke-efterprøvelige kilder, så `kilder` skal rumme præcis dem (status != rejected).
* B34i (fakta): `personer` [{record_key, persona_key, oprettelsespost}] rummer hvert elements record; et klyngemedlem (`oprettelsespost`
  sat og ≠ egen nøgle) må ikke have et fact_create-element.
* B37r/B37q (familie): `born[].kun_navnepar` og `aegteskaber` står i grundlaget og leveres uændret til `byg_family_create`.
"""
from __future__ import annotations

from typing import Any

import build_import_manifest as bim
import kandidatgate as kg
from afgoerelsespakke import input_sha256

KODE = "KAEDE_UDVAELG_UGYLDIG"
KORT_ARTER = ("identitet", "doedsgrundlag", "koen", "disposition", "daekning")
RAMME = {"import_id", "koersel", "kort"}
#: Nøgler ud over rammen pr. form.
FORM_NOEGLER = {"elementer": {"elementer"}, "manifest": {"manifest"},
                "tillaeg": {"base", "hovedposter", "aegtefaeller", "udeladt"},
                "godkendelse": {"doedsgrundlag", "slaegt", "disposition", "par", "oprettelsesposter", "s3_manifester", "stamtavle_personas",
                                "huller", "findes", "noegler"}}
#: Nøgler ud over rammen, som kun hører til en klasse i elementformen.
#: `udeladt` (person_from_persona, V4): antallet af poster uden gyldig placering eller dødsgrundlag, som udvælgeren ikke tager med (kun et antal).
KLASSE_NOEGLER = {"fact_create": {"personer"}, "koen_rule": {"antal_kilder"}, "person_from_persona": {"udeladt"}}


class UdvaelgFejl(Exception):
    """Udvælgerens JSON bryder kontrakten; koden er altid KAEDE_UDVAELG_UGYLDIG."""

    def __init__(self, besked: str):
        self.kode = KODE
        super().__init__(f"{KODE}: {besked}")


def _krav(betingelse: bool, besked: str) -> None:
    if not betingelse:
        raise UdvaelgFejl(besked)


def _heltal(v: Any) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _tekst(v: Any) -> bool:
    return isinstance(v, str) and v.strip() != ""


def _kort(kort: Any) -> None:
    _krav(isinstance(kort, list), "kort skal være en liste")
    for i, k in enumerate(kort):
        _krav(isinstance(k, dict) and set(k) == {"art", "noegle", "grund", "input_sha256"} and k["art"] in KORT_ARTER
              and isinstance(k["noegle"], dict) and k["noegle"] and isinstance(k["grund"], str) and bim._hex(k["input_sha256"]),
              f"kort[{i}] er ugyldigt")


def _element(i: int, e: Any, klasser: tuple) -> None:
    hvor = f"elementer[{i}]"
    # `database` hører kun til membership_create (placeringerne læses fra databasen, byg_membership_create); byggeren kontrollerer dens form.
    _krav(isinstance(e, dict) and set(e) in ({"noegle", "dependency_class", "grundlag"}, {"noegle", "dependency_class", "grundlag", "database"})
          and ("database" not in e or e["dependency_class"] == "membership_create"),
          f"{hvor}: nøglerne skal være noegle, dependency_class, grundlag (membership_create også database)")
    _krav(e["dependency_class"] in klasser, f"{hvor}: klassen skal være en af {', '.join(klasser)}")
    felter = set(bim.NOEGLEKONTRAKT[e["dependency_class"]]["noegle_felter"])
    n = e["noegle"]
    _krav(isinstance(n, dict) and set(n) == felter and all(_tekst(v) or _heltal(v) for v in n.values()),
          f"{hvor}: noegle skal have præcis {', '.join(sorted(felter))} (tekst eller heltal)")
    _krav(isinstance(e["grundlag"], dict), f"{hvor}: grundlag skal være et objekt")


def _koen(elementer: list, antal: Any) -> None:
    """B35i: kilderne er alle personens ikke-afviste titler; antallet stemmer med databasens (udvælgeren har ikke frasorteret)."""
    personer = [e["noegle"]["persona_key"] for e in elementer]
    _krav(isinstance(antal, dict) and set(antal) == set(personer) and all(_heltal(v) and v >= 0 for v in antal.values()),
          "antal_kilder skal give et heltal pr. persona i elementerne")
    for i, e in enumerate(elementer):
        kilder = e["grundlag"].get("kilder")
        _krav(isinstance(kilder, list) and all(isinstance(k, dict) for k in kilder), f"elementer[{i}]: kilder skal være en liste af objekter")
        # V1: kun titelord med prædikatet person.title tæller (som databasens antal); børneklausul, modpart og titelord med et andet
        # prædikat er andre signaler, ikke ikke-afviste titler.
        n = sum(1 for k in kilder if k.get("art") == "titelord" and k.get("praedikat") == "person.title" and k.get("status") != "rejected")
        _krav(n == antal[e["noegle"]["persona_key"]],
              f"elementer[{i}]: grundlaget har {n} ikke-afviste kilder, databasen {antal[e['noegle']['persona_key']]} (udvælgeren må ikke frasortere)")


def _fakta(elementer: list, personer: Any) -> None:
    """B34i: kun oprettelsespersonaen får fact_create; en persona i en klynge med en anden oprettelsespost er et klyngemedlem."""
    _krav(isinstance(personer, list) and all(
        isinstance(p, dict) and set(p) == {"record_key", "persona_key", "oprettelsespost"} and _tekst(p["record_key"]) and _tekst(p["persona_key"])
        and (p["oprettelsespost"] is None or _tekst(p["oprettelsespost"])) for p in personer), "personer er ugyldig")
    ved_record = {p["record_key"]: p for p in personer}
    _krav(len(ved_record) == len(personer), "personer har to rækker for samme record_key")
    for i, e in enumerate(elementer):
        p = ved_record.get(e["noegle"]["record_key"])
        _krav(p is not None, f"elementer[{i}]: recorden står ikke i personer")
        _krav(p["oprettelsespost"] in (None, p["persona_key"]),
              f"elementer[{i}]: personaen er et klyngemedlem (B34i): kun oprettelsesposten får fact_create")


def _tillaeg(data: dict) -> None:
    """Tillæggets form (udvaelg_tillaeg.sql). Fejlene nævner kun pladsen i listen, aldrig navn eller klausultekst."""
    base = data["base"]
    _krav(base is None or (isinstance(base, dict) and set(base) == {"afgoerelse_sha256", "s3_pakke_sha256"} and all(map(bim._hex, base.values()))),
          "base skal være null eller hovedgodkendelsens to sha'er")
    _krav(isinstance(data["hovedposter"], dict) and all(isinstance(v, dict) and v.get("grundlag") in bim.IDENTITET_GRUNDLAG
                                                         for v in data["hovedposter"].values()), "hovedposter er ugyldig")
    _krav(_heltal(data["udeladt"]) and data["udeladt"] >= 0, "udeladt skal være et heltal fra 0")
    _krav(isinstance(data["aegtefaeller"], list), "aegtefaeller skal være en liste")
    for i, a in enumerate(data["aegtefaeller"]):
        _krav(isinstance(a, dict) and set(a) == {"persona_key", "navn", "hovedperson_egen", "doedsgrundlag", "antal_vielser", "vielser"} and _tekst(a["persona_key"])
              and _tekst(a["navn"]) and isinstance(a["hovedperson_egen"], bool) and isinstance(a["doedsgrundlag"], dict) and _heltal(a["antal_vielser"])
              and isinstance(a["vielser"], list) and a["vielser"]
              and all(isinstance(v, dict) and set(v) == {"noegle", "hovedperson", "klausul"} and isinstance(v["noegle"], str)
                      and (v["hovedperson"] is None or _tekst(v["hovedperson"]))
                      and bim.VIELSE_NOEGLE_RE.fullmatch(v["noegle"]) and (v["klausul"] is None or isinstance(v["klausul"], str))
                      for v in a["vielser"]), f"aegtefaeller[{i}] er ugyldig")
    _krav(len({a["persona_key"] for a in data["aegtefaeller"]}) == len(data["aegtefaeller"]), "to ægtefæller har samme persona_key")


def valider_udvaelg(klasse: "str | tuple[str, ...]", data: Any, *, form: str = "elementer") -> list[dict]:
    """Validerer udvælgerens JSON for `klasse` (eller flere klasser, når trinnet har flere, som S8) og returnerer dens kort.
    `import_id` og `koersel` er kun typekontrolleret her; at de er kørslens, kontrollerer kæden."""
    klasser = (klasse,) if isinstance(klasse, str) else tuple(klasse)
    _krav(form in FORM_NOEGLER, f"ukendt form {form!r}")
    for k in klasser:   # relation_persona er skelet og har ingen nøglekontrakt (manifestformen); resten skal være kendt
        _krav(k in bim.NOEGLEKONTRAKT or (form == "manifest" and k == "relation_persona"), f"ukendt klasse {k!r}")
    ekstra = set(FORM_NOEGLER[form]) | (set().union(*(KLASSE_NOEGLER.get(k, set()) for k in klasser)) if form == "elementer" else set())
    _krav(isinstance(data, dict) and set(data) == RAMME | ekstra, "forkerte nøgler")
    _krav(bim._uuid(data["import_id"]) and _heltal(data["koersel"]) and data["koersel"] >= 1, "import_id eller koersel er ugyldig")
    _kort(data["kort"])
    if form == "elementer":
        _krav(isinstance(data["elementer"], list), "elementer skal være en liste")
        for i, e in enumerate(data["elementer"]):
            _element(i, e, klasser)
        noegler = [(e["dependency_class"], tuple(sorted(e["noegle"].items()))) for e in data["elementer"]]
        _krav(len(set(noegler)) == len(noegler), "to elementer har samme klasse og nøgle")
        for k in klasser:
            egne = [e for e in data["elementer"] if e["dependency_class"] == k]
            if k == "person_from_persona":
                _krav(_heltal(data["udeladt"]) and data["udeladt"] >= 0, "udeladt skal være et heltal fra 0")
            if k == "koen_rule":
                _koen(egne, data["antal_kilder"])
            elif k == "fact_create":
                _fakta(egne, data["personer"])
    elif form == "manifest":
        _krav(isinstance(data["manifest"], dict), "manifest skal være et objekt")
    elif form == "tillaeg":
        _tillaeg(data)
    else:
        _krav(all(isinstance(data[f], list) for f in ("doedsgrundlag", "slaegt", "disposition", "par", "s3_manifester", "stamtavle_personas", "huller", "findes"))
              and isinstance(data["oprettelsesposter"], dict), "godkendelsens inputlister er ugyldige")
        # Fejlen nævner kun pladsen: teksten er bogens ordrette passage til hovedpostens dødskort.
        for i, d in enumerate(data["doedsgrundlag"]):
            _krav(isinstance(d, dict) and set(d) == {"noegle", "grundlag", "tekster"} and isinstance(d["tekster"], list)
                  and all(isinstance(t, str) for t in d["tekster"]), f"doedsgrundlag[{i}] er ugyldig")
        for i, h in enumerate(data["huller"]):
            _krav(isinstance(h, dict) and set(h) == {"record_key", "uden_person", "uden_klausuler", "forekomster"} and _tekst(h["record_key"])
                  and isinstance(h["uden_person"], bool) and isinstance(h["uden_klausuler"], bool) and isinstance(h["forekomster"], list)
                  and all(isinstance(f, dict) and set(f) == {"occurrence_key", "frie", "klausuler"} and _tekst(f["occurrence_key"])
                          and _heltal(f["frie"]) and f["frie"] >= 1 and isinstance(f["klausuler"], list) and f["klausuler"]
                          and all(_tekst(t) for t in f["klausuler"]) for f in h["forekomster"]), f"huller[{i}] er ugyldig")
        n = data["noegler"]
        _krav(isinstance(n, dict) and set(n) == {"poster", "forekomster", "vielser"} and isinstance(n["poster"], list) and all(map(_tekst, n["poster"]))
              and isinstance(n["forekomster"], dict) and all(_heltal(x) and x >= 0 for x in n["forekomster"].values()) and isinstance(n["vielser"], list)
              and all(isinstance(v, dict) and set(v) == {"noegle", "forekomster", "poster", "aegtefaeller"} and isinstance(v["noegle"], str)
                      and bim.VIELSE_NOEGLE_RE.fullmatch(v["noegle"]) and v["poster"]
                      and all(isinstance(v[f], list) and all(map(_tekst, v[f])) for f in ("forekomster", "poster", "aegtefaeller")) for v in n["vielser"]),
              "noegler er ugyldig")
        # SQL giver S3-batchene som {batch_id, manifest_text_sha256} (teksten har serveren kun som sha); driveren parrer dem med filer.
        _krav(all(isinstance(b, dict) and set(b) == {"batch_id", "manifest_text_sha256"} and bim._uuid(b["batch_id"])
                  and bim._hex(b["manifest_text_sha256"]) for b in data["s3_manifester"]), "s3_manifester er ugyldig")
        _krav(all(_tekst(p) for p in (*data["stamtavle_personas"], *data["findes"])), "stamtavle_personas eller findes er ugyldig")
    return data["kort"]


def koen_kort(elementer: list[dict]) -> list[dict]:
    """B35f: kort af arten `koen` for de koen_rule-elementer, hvis byggeren giver `None` med en kortgrund (`bim.KOEN_KORT_GRUNDE`).
    Nøglen er `{persona_key, klasse: koen_rule}` og `input_sha256` er sha af elementets grundlag (en ændret kilde gør afgørelsen
    forældet); det eneste gyldige valg er `lad_staa_tom` (Å7)."""
    kort = []
    for e in elementer:
        if e["dependency_class"] not in bim.KORT_BYGGERE:
            continue
        grund = bim.KORT_BYGGERE[e["dependency_class"]](e)
        if grund is not None:
            kort.append({"art": "koen", "noegle": {"persona_key": e["noegle"]["persona_key"], "klasse": e["dependency_class"]},
                         "grund": grund, "input_sha256": input_sha256(kg.KORT_ART, e["grundlag"])})
    return sorted(kort, key=lambda k: k["noegle"]["persona_key"])
