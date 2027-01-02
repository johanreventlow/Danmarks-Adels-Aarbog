"""Bygger pakken til `apply_reimport.R --tillaeg` af det godkendte ark (#883 opgave 11a). Et tillæg skriver på personer og familier fra en udgivet import.

  python3 build_import_manifest.py --tillaeg <ark.json> --forslag <forslag.json> --ud-mappe <ny mappe> [--fortryd] [--ark-sha256 <sum>]

`forslag.json` er svaret fra tillaeg_forslag.sql på den base, arket er lavet af. Mappen får ét manifest pr. batch og `pakke.json`, der binder dem:
{import_id, formaal, maal, ark_sha256, tilstand, manifester:[{sti, sha256, preview_sha256, autorisation}], forventet_vaekst}. Autorisationerne er tomme,
til de er udstedt (`med_autorisationer`). `ark_sha256` er summen af arkets bytes, så arket skal være præcis den fil, der er godkendt.

Ord, der står i forslagene i basen, kommer aldrig med: manifester og pakke bærer nøgler, id'er, datogrænser, positioner og summer. To undtagelser, begge for
godser og embeder (7b L3): navnet på et nyt mål og en læst rolle eller periode, som ikke står i forslagets tekst. Fejl er koder, nøgler og antal.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from datetime import date
from pathlib import Path

import build_import_manifest as bim
from afgoerelsespakke import SCHEMA_VERSION as PAKKE_VERSION
from decision_sheet_core import SheetError
from faktatillaeg_opslag import maal_navn_ok, maal_navneform, maal_noegle
from private_io import check_private_path, write_private_new
from tillaeg_dato import er_kun_dato
from validate import derive_date_info

ARK_VERSION, FORSLAG_VERSION = "tillaeg-ark-v1", "tillaeg-forslag-v1"
ARK_NOEGLER = {"schema_version", "import_id", "import_key", "maal", "afgoerelse_sha256", "vielser_i_kilden", "personer", "dispositioner", "fakta", "vielser", "tilstand"}
#: Kun et tillæg med nye personer har dem (planens opgave 11). `nye` er serverens kort; `virkning` er de målte tal, familie for familie.
ARK_VALGFRI = {"profiler", "nye", "virkning", "forhold", "nye_maal"}
#: Godser og embeder (7b L3). Et ark uden dem giver samme pakke som før.
FORHOLD_NOEGLER = {"maal", "rolle", "periode", "naevnt_som", "citat"}
EJERFORMER = ("ejer", "medejer", "panthaver", "forpagter", "lejer")
MAKS_FORHOLD = 5
KORT_NOEGLER = {"persona_key", "koen", "foraeldre", "familie", "kandidater_sha256"}
#: Fakta, der står i personens visning. Hun har ingen i forvejen, så arket skal sige ja til at sætte dem.
VISNING_SLAGS = ("navn", "fødsel", "død", "titel")
#: Det, en ny familie må lægge til om andre: familien selv og den kendte partners række, også i de to samlede læseres svar.
NY_FAMILIE_MAA = ("familier", "medlemsraekker", "kreds", "slaegt_familier")
FAKTUM_NOEGLER = {"noegle", "person_id", "udfald", "fact_id", "maa_aendre_visning", "dato"}
VIELSE_NOEGLER = {"noegle", "family_id", "sted_id", "bevis", "dato"}
DATO_NOEGLER = {"date_min", "date_max", "date_qualifier", "date_certainty"}
UDSNIT_NOEGLER = DATO_NOEGLER | {"char_from", "char_to"}
UUID = re.compile("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")
SHA = re.compile("[0-9a-f]{64}")
DATOREGEL = "datolaesning-v1"
#: Grænser, der ikke kan regnes af ordene alene: læst af sammenhængen (udsnit.json eller et svar på et datokort). Reglen siger ikke, at nogen har set dem.
DATOREGEL_SAMMENHAENG = "datolaesning-sammenhaeng-v1"
INT4 = 2**31 - 1
MAAL_MAKS = 5000
MAAL_ARTER = ("personer", "familier", "godser", "organisationer", "steder", "fortolkninger")
#: Så mange elementer står der højst i et manifest. Serveren læser hele manifestets liste for hvert element, og hvert manifest koster nogle kald til basen.
#: Målt med 800 oplysninger (planens opgave 11a): 100, 200 og 400 tager lige lang tid i basen, og 800 tager længere; 400 giver færrest kald af dem.
ELEMENTER_PR_MANIFEST = 400
#: Serveren tager kun godkendte forslag, så godkendelserne står i et manifest før det, der bruger dem.
FOERSTE_TRIN = ("godkendelse", "ny_person", "person", "accept")
#: Det, en gæst og et medlem kan se, som tillaeg_taelling.sql tæller det.
TAELLINGER = ("personer", "fakta", "paastande", "konklusioner", "citationer", "familier", "medlemsraekker", "billeder", "person_fakta", "familie_kilder", "kreds",
              "slaegt_familier")
#: Kun i en pakke med forhold; ellers venter R-programmet selv nul af dem.
TAELLINGER_FORHOLD = ("forhold", "godser", "organisationer")
#: Rækkerne, serveren skriver pr. forhold. Bindingerne kan ingen læser se, så dem prøver R-programmet mod afslutningens eget svar.
FORHOLD_TABELLER = ("relation", "assertion", "citation", "conclusion", "private.interpretation_promotion")
#: Overgangene ved en fortrydelse, efter importens status. En import, der ikke er udgivet, skal ikke skjules først.
FORTRYD_FRA = {"publiceret": (("import_hide", "publiceret"), ("import_reverse", "skjult igen")), "skjult igen": (("import_reverse", "skjult igen"),),
               "skrevet": (("import_reverse", "skrevet"),), "delvist skrevet": (("import_reverse", "delvist skrevet"),)}


def krav(ok: bool, kode: str, besked: str) -> None:
    if not ok:
        raise bim.ManifestFejl(kode, besked)


def _uuid(v: object) -> bool:
    return isinstance(v, str) and UUID.fullmatch(v) is not None


def _sum(v: object) -> bool:
    return isinstance(v, str) and SHA.fullmatch(v) is not None


def _tekst(v: object) -> bool:
    return isinstance(v, str) and v.strip() != ""


def _id(v: object) -> bool:
    """Et id i basen: et helt tal, der kan stå i en bigint. Sandt og falsk er også tal i Python."""
    return type(v) is int and -2**63 <= v < 2**63


def _maaske(proeve):
    return lambda v: v is None or proeve(v)


def _udeladt_noegle(v: object) -> bool:
    return isinstance(v, str) and v.count("#") == 1 and _uuid(v.split("#")[0]) and _sum(v.split("#")[1])


#: Formen på hvert felt i de to filer. Nøgler og antal står i fejlbeskederne, så de prøves, før noget andet bruger dem; ellers kunne en forbyttet
#: værdi vise bogens ord på skærmen.
ARK_FORM = {
    "personer": {"persona_key": _tekst, "person_id": _id},
    "dispositioner": {"noegle": _udeladt_noegle, "praedikat": _tekst, "grund": _tekst},
    "fakta": {"noegle": _uuid, "person_id": _maaske(_id), "udfald": lambda v: v in ("nyt", "paastand"), "fact_id": _maaske(_id), "maa_aendre_visning": lambda v: isinstance(v, bool),
              "dato": _maaske(lambda v: isinstance(v, dict))},
    "vielser": {"noegle": _uuid, "family_id": _maaske(_id), "sted_id": _maaske(_id), "bevis": lambda v: isinstance(v, dict) and _tekst(v.get("art")), "dato": _maaske(lambda v: isinstance(v, dict))},
}
FORSLAG_FORM = {
    "forslag": {"noegle": _uuid, "version": _id, "praedikat": _tekst, "value": lambda v: isinstance(v, (str, dict)), "value_sha256": _sum, "persona_key": _tekst, "persona_id": _uuid,
                "person_id": _maaske(_id), "hovedposter": lambda v: _id(v) and v >= 0},
    "personaer": {"persona_key": _tekst, "persona_id": _uuid, "person_id": _maaske(_id)},
    "bindinger": {"promotion_id": _uuid, "family_id": _id, "parter": lambda v: _raekker(v, {"persona_id": _uuid, "persona_key": _tekst, "person_id": _id})},
}
IMPORT_FORM = {"id": _uuid, "import_key": _tekst, "status": _tekst, "koersel": _id, "source_id": _id, "overgange": _id, "ark_sha256": _maaske(_sum),
               "profiler": lambda v: _liste(v, lambda p: isinstance(p, dict) and _tekst(p.get("profile_id")) and _sum(p.get("profile_sha256"))) and len(v) > 0,
               "praedikater": lambda v: _liste(v, _tekst)}
FORHOLDSREGEL_FORM = {"regel": _tekst, "art": lambda v: v in ("gods", "organisation")}
REGEL_FORM = {"regel": _tekst, "dato": lambda v: isinstance(v, bool), "faktatype": _tekst, "flere": lambda v: isinstance(v, bool)}
FORSLAG_NOEGLER = {"schema_version", "import", "regler", "grunde", "personaer", "forslag", "bindinger", "synlige"}
#: Det, en fortrydelse bruger: overgangene af importen og den ventede ændring af arkets linjer og målenes synlighed.
FORTRYD_ARK = {"schema_version", "import_id", "import_key", "maal", "fakta", "vielser"}
FORTRYD_DATA = {"schema_version", "import", "forslag", "synlige"}
FORTRYD_FELTER = {"import": {"id", "import_key", "status", "source_id", "overgange", "ark_sha256", "profiler"}, "forslag": {"noegle", "praedikat"},
                  "fakta": {"person_id", "udfald"}, "vielser": {"noegle", "family_id"}}


def _udsnit(v: object) -> bool:
    return isinstance(v, dict) and set(v) == {"char_from", "char_to"} and all(type(n) is int for n in v.values()) and 0 <= v["char_from"] < v["char_to"]


def _forholdsfelt(v: object) -> bool:
    return _udsnit(v) or isinstance(v, dict) and set(v) == {"tekst"} and isinstance(v["tekst"], str) and maal_navn_ok(v["tekst"])


def _forholdsled(v: object) -> bool:
    """Ét forhold i serverens form (private.tillaeg_trin_forhold)."""
    return (isinstance(v, dict) and set(v) == FORHOLD_NOEGLER and isinstance(v["maal"], dict)
            and (set(v["maal"]) == {"id"} and _id(v["maal"]["id"]) or set(v["maal"]) == {"ny"} and _sum(v["maal"]["ny"]))
            and (_forholdsfelt(v["rolle"]) or isinstance(v["rolle"], dict) and set(v["rolle"]) == {"kode"} and v["rolle"]["kode"] in EJERFORMER)
            and _maaske(_forholdsfelt)(v["periode"]) and isinstance(v["naevnt_som"], bool) and _udsnit(v["citat"]))


FORHOLD_FORM = {"noegle": _uuid, "person_id": _id, "forhold": lambda v: _liste(v, _forholdsled) and 1 <= len(v) <= MAKS_FORHOLD}


def _uden_svarsum(ark: object) -> object:
    """Summen af svarfilen (faktatillaeg_ark.py) hører til arkets bytes og dermed til `ark_sha256`. Pakken bruger den ikke til andet."""
    if not isinstance(ark, dict) or "afgoerelser_sha256" not in ark:
        return ark
    krav(_sum(ark["afgoerelser_sha256"]), "TILLAEG_ARK_UGYLDIGT", "afgoerelser_sha256 har en forkert form")
    return {k: v for k, v in ark.items() if k != "afgoerelser_sha256"}


def _uden_valgfrit(raekker: object, felt: str, proeve) -> object:
    """Rækkerne uden det valgfrie felt. Har det en forkert form, bliver det stående, så formprøven afviser rækken."""
    if not _liste(raekker, lambda r: isinstance(r, dict)):
        return raekker
    return [{k: v for k, v in r.items() if k != felt or not proeve(v)} for r in raekker]


def _liste(v: object, proeve) -> bool:
    return isinstance(v, list) and all(proeve(x) for x in v)


def _har_form(v: object, form: dict, brugt: "set | None" = None) -> bool:
    """Præcis formens felter. Med `brugt` skal kun de felter være der og have den rigtige form; resten læses ikke."""
    return isinstance(v, dict) and (set(v) == set(form) if brugt is None else brugt <= set(v)) and all(proeve(v[felt]) for felt, proeve in form.items() if brugt is None or felt in brugt)


def _raekker(v: object, form: dict, brugt: "set | None" = None) -> bool:
    return _liste(v, lambda r: _har_form(r, form, brugt))


def _entydig(raekker: list, felt: str, hvad: str) -> dict:
    ud = {r[felt]: r for r in raekker}
    krav(len(ud) == len(raekker), "TILLAEG_ARK_UGYLDIGT", f"{hvad}: samme {felt} står to gange")
    return ud


def _henvisning(v: object) -> bool:
    return isinstance(v, dict) and (set(v) == {"person_id"} and _id(v["person_id"]) or set(v) == {"persona_key"} and _tekst(v["persona_key"]))


def _kort(v: object) -> bool:
    """Formen på en ny persons kort, som private.tillaeg_nye_ok kræver den."""
    if not (isinstance(v, dict) and set(v) == KORT_NOEGLER and _tekst(v["persona_key"]) and v["koen"] in ("mand", "kvinde", "ukendt") and _sum(v["kandidater_sha256"])):
        return False
    f, m = v["foraeldre"], v["familie"]
    if f is not None and not (isinstance(f, dict) and set(f) == {"personer", "family_id", "slaegt_id", "lineage_id"} and _liste(f["personer"], _henvisning)
                              and len(f["personer"]) == 2 and f["personer"][0] != f["personer"][1] and all(_maaske(_id)(f[k]) for k in ("family_id", "slaegt_id", "lineage_id"))
                              and (f["family_id"] is None or all("person_id" in h for h in f["personer"]))):
        return False
    return m is None or (isinstance(m, dict) and set(m) == {"med", "ordinal", "enlige"} and _henvisning(m["med"]) and _liste(m["enlige"], _id)
                         and (m["ordinal"] is None or type(m["ordinal"]) is int and 0 < m["ordinal"] <= INT4))


def _laes_nye(ark: dict) -> dict:
    """{persona_key: kort}. Formen prøves, før noget andet bruger et felt."""
    nye = ark.get("nye", [])
    krav(_liste(nye, _kort), "TILLAEG_ARK_UGYLDIGT", "nye: et kort har forkerte felter eller værdier")
    kort = {k["persona_key"]: k for k in nye}
    krav(len(kort) == len(nye), "TILLAEG_PERSON_DOBBELT", "nye: samme persona står to gange")
    for k in nye:
        refs = (k["foraeldre"] or {}).get("personer", []) + ([k["familie"]["med"]] if k["familie"] else [])
        krav(all(h["persona_key"] != k["persona_key"] and h["persona_key"] in kort for h in refs if "persona_key" in h),
             "TILLAEG_ARK_UGYLDIGT", "nye: et kort henviser til sig selv eller til en, der ikke står på listen")
    return kort


def _familie_noegle(ref: dict) -> tuple:
    return next(iter(ref.items()))


def _virkning(raekker: object, kort: dict, maalt_tilbage: bool = False) -> list:
    """Prøver, at de målte tal kun er det, kortene forklarer: en kendt familie med et nyt medlem kan kun lukke, og en ny familie lægger højst sig selv og den
    kendte partners række til. Med `maalt_tilbage` er det fortrydelsens egne tal, spejlvendt; en fjernet ny familie nævnes dér på sit id."""
    def fejl(ok: bool, besked: str) -> None:
        krav(ok, "TILLAEG_VIRKNING_UFORKLARET", besked)

    def tal(v: object) -> bool:
        return isinstance(v, dict) and set(v) == {"nulevende", "andre"} and all(isinstance(t, dict) and set(t) <= set(TAELLINGER) and all(type(n) is int for n in t.values())
                                                                                for t in v.values())

    fejl(_liste(raekker, lambda r: isinstance(r, dict) and set(r) == {"familie", "anon", "medlem"} and tal(r["anon"]) and tal(r["medlem"])
                and isinstance(r["familie"], dict) and len(r["familie"]) == 1 and set(r["familie"]) <= {"family_id", "persona_key"}
                and all(_id(v) if k == "family_id" else _tekst(v) for k, v in r["familie"].items())), "virkning: en række har forkerte felter eller værdier")
    fejl(bool(kort) or not raekker, "virkning uden nye personer")
    familier = [_familie_noegle(r["familie"]) for r in raekker]
    fejl(len(set(familier)) == len(familier), "virkning: samme familie står to gange")
    kendte = {("family_id", k["foraeldre"]["family_id"]) for k in kort.values() if k["foraeldre"] and k["foraeldre"]["family_id"] is not None}
    ny_familie = {("persona_key", n): int("person_id" in k["familie"]["med"]) for n, k in kort.items() if k["familie"]}
    fortegn = -1 if maalt_tilbage else 1
    fjernede = 0
    for noegle, r in zip(familier, raekker):
        for laeser in ("anon", "medlem"):
            nul, andre = ({k: fortegn * n for k, n in r[laeser][h].items() if n} for h in ("nulevende", "andre"))
            if noegle in kendte:
                fejl(all(n < 0 for n in (*nul.values(), *andre.values())), f"virkning: en kendt familie kan kun {'åbne' if maalt_tilbage else 'lukke'}")
                continue
            partnere = ny_familie.get(noegle, 1 if maalt_tilbage and noegle[0] == "family_id" and ny_familie else None)
            fejl(partnere is not None, "virkning: ingen kort forklarer familien")
            fejl(not nul and all(k in NY_FAMILIE_MAA and 0 < n <= (1 if k == "familier" else partnere) for k, n in andre.items()),
                 "virkning: en ny familie kan kun lægge sig selv og den kendte partners række til")
        fjernede += maalt_tilbage and noegle[0] == "family_id" and noegle not in kendte
    fejl(fjernede <= len(ny_familie), "virkning: flere fjernede familier, end importen har oprettet")
    return raekker


def _laes_ark(ark: object, data: object, formaal: str) -> None:
    """En udgivelse skal have alle felter i den rigtige form. En fortrydelse tager det tilbage, basen selv har noteret, så den kræver kun det, den bruger; ellers
    kunne en senere rettelse i basen, som den intet har med at gøre, spærre for den."""
    ark = _uden_svarsum(ark)
    fortryd = formaal == "fortryd"
    krav(isinstance(ark, dict) and ark.get("schema_version") == ARK_VERSION and (FORTRYD_ARK <= set(ark) if fortryd else set(ark) - ARK_VALGFRI == ARK_NOEGLER),
         "TILLAEG_ARK_UGYLDIGT", "arkets felter er forkerte")
    krav(isinstance(data, dict) and data.get("schema_version") == FORSLAG_VERSION and (FORTRYD_DATA <= set(data) if fortryd else set(data) - {"forholdsregler"} == FORSLAG_NOEGLER),
         "TILLAEG_FORSLAG_UGYLDIGE", "forslagsfilens felter er forkerte")
    # Importen først: en import uden profiler kan ikke skrives, og så er resten ligegyldigt.
    krav(_har_form(data["import"], IMPORT_FORM, FORTRYD_FELTER["import"] if fortryd else None), "TILLAEG_FORSLAG_UGYLDIGE",
         "import: et felt mangler eller har en forkert form, eller importen har ingen profiler")
    for raekker, former, kode in ((data, FORSLAG_FORM, "TILLAEG_FORSLAG_UGYLDIGE"), (ark, ARK_FORM, "TILLAEG_ARK_UGYLDIGT")):
        for navn, form in former.items():
            if not fortryd or navn in FORTRYD_FELTER:
                raekke = _uden_valgfrit(raekker[navn], "sted_id", _id) if navn == "fakta" else raekker[navn]
                krav(_raekker(raekke, form, FORTRYD_FELTER[navn] if fortryd else None), kode, f"{navn}: en række har forkerte felter eller værdier")
    krav(_raekker(ark.get("forhold", []), FORHOLD_FORM) and _liste(ark.get("nye_maal", []), lambda m: isinstance(m, dict) and set(m) == {"art", "navn"}
         and m["art"] in ("gods", "organisation") and isinstance(m["navn"], str) and maal_navn_ok(m["navn"])),
         "TILLAEG_ARK_UGYLDIGT", "forhold eller nye_maal: en række har forkerte felter eller værdier")
    krav(not (ark.get("forhold") and (ark["fakta"] or ark["vielser"] or ark.get("nye"))), "TILLAEG_ARK_UGYLDIGT",
         "et tillæg med forhold kan ikke også have fakta, vielser eller nye personer")
    krav(isinstance(data["synlige"], dict) and set(data["synlige"]) == {"personer", "par", "familier", "kredse"} and all(_liste(v, _id) for v in data["synlige"].values()),
         "TILLAEG_FORSLAG_UGYLDIGE", "synlige: forkerte felter eller værdier")
    krav((ark["import_id"], ark["import_key"]) == (data["import"]["id"], data["import"]["import_key"]), "TILLAEG_IMPORT_AFVIGER", "arket og forslagene hører til hver sin import")
    maal = ark["maal"]
    krav(isinstance(maal, dict) and set(maal) == set(MAAL_ARTER) and all(_liste(maal[a], _uuid if a == "fortolkninger" else _id) for a in MAAL_ARTER),
         "TILLAEG_ARK_UGYLDIGT", "målets lister er forkerte")
    steder = [r["sted_id"] for r in ([] if fortryd else ark["fakta"]) if "sted_id" in r]
    krav(set(steder) <= set(maal["steder"]), "TILLAEG_STED_UKENDT", "et faktums sted står ikke i målet")
    ukendte = sorted({r["noegle"] for r in ([] if fortryd else ark["fakta"]) + ark["vielser"] + ark.get("forhold", [])} - {f["noegle"] for f in data["forslag"]})
    krav(not ukendte, "TILLAEG_FORSLAG_FREMMED", f"{', '.join(ukendte[:5])}: ikke et forslag i importen")
    valg = ark.get("profiler", {})
    krav(isinstance(valg, dict) and set(valg) <= {"standard", *bim.TILLAEG_TRIN_RAEKKEFOELGE} and all(_tekst(v) for v in valg.values()),
         "TILLAEG_ARK_UGYLDIGT", "profiler: ukendt trin eller forkert navn")
    _virkning(ark.get("virkning", []), _laes_nye(ark))
    if fortryd:
        return
    krav(isinstance(data["regler"], dict) and _raekker(_uden_valgfrit(list(data["regler"].values()), "tekst_dato", lambda v: v is True), REGEL_FORM)
         and _liste(data["grunde"], _tekst),
         "TILLAEG_FORSLAG_UGYLDIGE", "regler eller grunde: forkerte felter eller værdier")
    forholdsregler = data.get("forholdsregler", {})
    krav(isinstance(forholdsregler, dict) and _raekker(list(forholdsregler.values()), FORHOLDSREGEL_FORM), "TILLAEG_FORSLAG_UGYLDIGE",
         "forholdsregler: forkerte felter eller værdier")
    for art, liste in maal.items():
        krav(len(liste) <= MAAL_MAKS and all(a < b for a, b in zip(liste, liste[1:])), "TILLAEG_MAAL_UGYLDIG", f"{art}: højst {MAAL_MAKS}, sorteret og uden gentagelser")
    tilstand = ark["tilstand"]
    krav(isinstance(tilstand, dict) and set(tilstand) == {"samlet", "dele"} and _sum(tilstand["samlet"]) and isinstance(tilstand["dele"], dict)
         and all(_sum(v) for v in tilstand["dele"].values()) and _sum(ark["afgoerelse_sha256"])
         and _maaske(lambda v: type(v) is int and 0 <= v <= INT4)(ark["vielser_i_kilden"]),
         "TILLAEG_ARK_UGYLDIGT", "tilstand, afgoerelse_sha256 eller vielser_i_kilden har en forkert form")


def _dato(noegle: str, tekst: str, dato: dict) -> dict:
    """Arkets datogrænser, regnet igen med eksportens egen regel. Serveren prøver kun deres form."""
    l = derive_date_info(tekst)
    genberegnet = {"date_min": l["date_min"], "date_max": l["date_max"], "date_qualifier": l["qualifier"], "date_certainty": l["certainty"]}
    vist = {k: dato[k] for k in genberegnet}
    krav(vist == genberegnet, "TILLAEG_DATO_AFVIGER", f"{noegle}: {', '.join(k for k in genberegnet if vist[k] != genberegnet[k])}")
    krav(vist["date_qualifier"] != "floruit", "TILLAEG_DATO_KVALIFIKATOR", f"{noegle}: floruit hører ikke til en fødsel, død, vielse eller skilsmisse")
    krav(vist["date_qualifier"] != "between" or None not in (vist["date_min"], vist["date_max"]), "TILLAEG_DATO_KVALIFIKATOR", f"{noegle}: between kræver begge grænser")
    krav((vist["date_min"], vist["date_max"]) != (None, None), "TILLAEG_DATO_UGYLDIG", f"{noegle}: ingen læsbar dato")
    return {**vist, "date_regel": DATOREGEL}


def _isodag(v: object) -> bool:
    if v is None:
        return True
    try:
        return isinstance(v, str) and date.fromisoformat(v).isoformat() == v
    except ValueError:
        return False


def _tekstdato(noegle: str, tekst: str, dato: dict, faktatype: str) -> dict:
    """Formen tekst_dato: bogens ord og læste grænser. Står datoen alene i teksten, skal arket være enig med eksportens egen regel; ellers gælder arkets
    grænser, læst af sammenhængen (faktatillaeg_ark.py viser dem i datoer.json)."""
    l = derive_date_info(tekst)
    af_teksten = {"date_min": l["date_min"], "date_max": l["date_max"], "date_qualifier": l["qualifier"], "date_certainty": l["certainty"]}
    vist = {k: dato[k] for k in af_teksten}
    krav(vist == af_teksten or not er_kun_dato(tekst), "TILLAEG_DATO_AFVIGER", f"{noegle}: {', '.join(k for k in af_teksten if vist[k] != af_teksten[k])}")
    tilladte = (None, "before", "after", "between", "about") + (("floruit",) if faktatype == "floruit" else ())
    krav(vist["date_qualifier"] in tilladte, "TILLAEG_DATO_KVALIFIKATOR", f"{noegle}: kvalifikatoren kan ikke bruges her")
    fra, til = vist["date_min"], vist["date_max"]
    krav(vist["date_qualifier"] != "between" or None not in (fra, til), "TILLAEG_DATO_KVALIFIKATOR", f"{noegle}: between kræver begge grænser")
    krav(_isodag(fra) and _isodag(til) and (fra, til) != (None, None) and (None in (fra, til) or fra <= til) and vist["date_certainty"] in (None, "uncertain"),
         "TILLAEG_DATO_UGYLDIG", f"{noegle}: datoens grænser eller sikkerhed er forkerte")
    return {**vist, "date_regel": DATOREGEL if vist == af_teksten else DATOREGEL_SAMMENHAENG}


def _faktum(r: dict, f: dict, regler: dict) -> dict:
    n = r["noegle"]
    regel = regler.get(f["praedikat"])
    krav(regel is not None, "TILLAEG_PRAEDIKAT_UKENDT", f"{n}: ingen gældende regel for et faktum af den slags")
    laest = regel.get("tekst_dato", False)
    krav((r["dato"] is not None) == (regel["dato"] or laest) and (r["dato"] is None or set(r["dato"]) == DATO_NOEGLER), "TILLAEG_DATO_UGYLDIG",
         f"{n}: datoens felter er forkerte")
    krav(isinstance(f["value"], str), "TILLAEG_FORSLAG_UGYLDIGE", f"{n}: værdien er ikke tekst")
    krav("sted_id" not in r or regel["faktatype"] in ("dåb", "begravelse"), "TILLAEG_FAKTUM_PAYLOAD_UGYLDIG", f"{n}: kun dåb og begravelse har et sted")
    dato = (_tekstdato(n, f["value"], r["dato"], regel["faktatype"]) if laest else _dato(n, f["value"], r["dato"]) if regel["dato"]
            else dict.fromkeys(sorted(DATO_NOEGLER | {"date_regel"})))
    krav((r["fact_id"] is None) == (r["udfald"] == "nyt"), "TILLAEG_FAKTUM_PAYLOAD_UGYLDIG", f"{n}: et nyt faktum har intet fact_id, og en påstand skal have et")
    sted = {"sted_id": r["sted_id"]} if "sted_id" in r else {}
    return {"person_id": r["person_id"], "rule": regel["regel"], "udfald": r["udfald"], "fact_id": r["fact_id"], "maa_aendre_visning": r["maa_aendre_visning"], **dato, **sted}


def _forhold(r: dict, f: dict, regler: dict, maal: dict, nye: dict) -> dict:
    """Payloaden for ét forslags forhold. Om ordene passer til teksten, og om forholdet findes, er prøvet på kopien (faktatillaeg_konflikter.sql)."""
    n = r["noegle"]
    regel = regler.get(f["praedikat"])
    krav(regel is not None, "TILLAEG_PRAEDIKAT_UKENDT", f"{n}: ingen gældende regel for et forhold af den slags")
    tekst = f["value"].get("raw") if isinstance(f["value"], dict) else f["value"]
    krav(isinstance(tekst, str), "TILLAEG_FORSLAG_UGYLDIGE", f"{n}: værdien har ingen tekst")
    gods = regel["art"] == "gods"
    for x in r["forhold"]:
        krav(("kode" in x["rolle"]) == gods and not (gods and x["naevnt_som"]), "TILLAEG_FORHOLD_PAYLOAD_UGYLDIG", f"{n}: rollen passer ikke til målets slags")
        krav(all(v["char_to"] <= len(tekst) for v in (x["rolle"], x["periode"] or {}, x["citat"]) if "char_to" in v), "TILLAEG_UDSNIT_UGYLDIG", f"{n}: et udsnit ligger uden for teksten")
        if "ny" in x["maal"]:
            krav(nye.get(x["maal"]["ny"]) == regel["art"], "TILLAEG_NYT_MAAL_MANGLER", f"{n}: det nye mål står ikke på arkets liste")
        else:
            krav(x["maal"]["id"] in maal["godser" if gods else "organisationer"], "TILLAEG_UDEN_FOR_MAAL", f"{n}: godset eller organisationen står ikke i målet")
    return {"person_id": r["person_id"], "rule": regel["regel"], "forhold": r["forhold"]}


def _nye_maal(ark: dict) -> dict:
    """{nøgle: målet}. Hvert nyt mål skal have mindst ét forhold, og to må ikke have samme navneform."""
    maal = ark.get("nye_maal", [])
    former = Counter((m["art"], maal_navneform(m["navn"])) for m in maal)
    krav(all(n == 1 for n in former.values()), "TILLAEG_MAAL_FINDES", f"{sum(n > 1 for n in former.values())} nye mål har samme navn som et andet nyt mål")
    brugt = {x["maal"]["ny"] for r in ark.get("forhold", []) for x in r["forhold"] if "ny" in x["maal"]}
    ud = {maal_noegle(m["art"], m["navn"]): m for m in maal}
    krav(set(ud) == brugt, "TILLAEG_NYE_MAAL_AFVIGER", f"{len(set(ud) ^ brugt)} nye mål er uden forhold eller mangler på listen")
    return ud


def _gift(a: object, b: object, kort: dict, personer: dict) -> bool:
    """Siger kortet på en af de to, at de er gift? En ny er ("ny", persona_key); en kendt er sit id."""
    def hvem(h: dict) -> object:
        return h.get("person_id") if "person_id" in h else ("ny", h["persona_key"])

    return any(isinstance(x, tuple) and kort[x[1]]["familie"] is not None and hvem(kort[x[1]]["familie"]["med"]) == y for x, y in ((a, b), (b, a)))


def _bevis(r: dict, f: dict, bindinger: dict, personer: dict, kobling: dict, maal: dict, egen: object, kort: dict) -> dict:
    """Beviset for den anden part. Uden hans eller hendes persona i pakken bliver vielsens dato liggende, når den part slettes helt."""
    n, b = r["noegle"], r["bevis"]
    felter = {"persona": {"art", "persona_id"}, "familiebinding": {"art", "promotion_id", "persona_id"}}.get(b.get("art") if isinstance(b, dict) else None)
    krav(felter is not None and set(b) == felter and all(isinstance(b[k], str) and UUID.fullmatch(b[k]) for k in felter - {"art"}),
         "TILLAEG_ARK_UGYLDIGT", f"{n}: vielsens bevis har forkerte felter")
    krav(b["persona_id"] != f["persona_id"], "TILLAEG_VIELSE_FAMILIE", f"{n}: beviset nævner bogpostens egen persona og ikke den anden part")
    if b["art"] == "familiebinding":
        binding = bindinger.get(b["promotion_id"])
        krav(binding is not None and binding["family_id"] == r["family_id"], "TILLAEG_VIELSE_FAMILIE", f"{n}: bindingen er ikke grundlagets egen på familien")
        parter = {p["persona_id"]: p for p in binding["parter"]}
        anden = parter.get(b["persona_id"])
        krav(egen in [p["person_id"] for p in parter.values()] and anden is not None and anden["person_id"] != egen,
             "TILLAEG_VIELSE_FAMILIE", f"{n}: beviset nævner ikke den anden part i bindingen")
        krav(personer.get(anden["persona_key"]) == anden["person_id"], "TILLAEG_VIELSE_FAMILIE", f"{n}: den anden parts persona står ikke på godkendelsens liste over personer")
        part = anden["person_id"]
    else:
        part = kobling.get(b["persona_id"])
        krav(part not in (None, egen), "TILLAEG_VIELSE_FAMILIE", f"{n}: beviset nævner ingen kendt persona, der er koblet til den anden part")
    # Er en af dem ny, findes familien ikke endnu: arket nævner ingen, og serveren finder den på kortet.
    ny = isinstance(egen, tuple) or isinstance(part, tuple)
    krav(ny == (r["family_id"] is None), "TILLAEG_VIELSE_FAMILIE", f"{n}: familien udelades, netop når en af parterne er ny")
    krav(not ny or _gift(egen, part, kort, personer), "TILLAEG_VIELSE_FAMILIE", f"{n}: intet kort siger, at de to er gift")
    krav(isinstance(part, tuple) or part in maal["personer"], "TILLAEG_UDEN_FOR_MAAL", f"{n}: den anden part står ikke i målet")
    return b


def _vielse(r: dict, f: dict, bindinger: dict, personer: dict, kobling: dict, maal: dict, egen: object, kort: dict) -> dict:
    n, d = r["noegle"], r["dato"]
    krav((d, r["sted_id"]) != (None, None), "TILLAEG_VIELSE_TOM", f"{n}: hverken dato eller sted")
    krav(r["sted_id"] is None or r["sted_id"] in maal["steder"], "TILLAEG_STED_UKENDT", f"{n}: stedet står ikke i målet")
    if d is not None:
        raa = f["value"].get("raw") if isinstance(f["value"], dict) else None
        krav(isinstance(raa, str), "TILLAEG_FORSLAG_UGYLDIGE", f"{n}: vielsens eller skilsmissens værdi har ingen tekst")
        krav(set(d) == UDSNIT_NOEGLER and all(type(d[k]) is int for k in ("char_from", "char_to")) and 0 <= d["char_from"] < d["char_to"] <= len(raa),
             "TILLAEG_DATO_UGYLDIG", f"{n}: datoens udsnit er forkert")
        d = {"char_from": d["char_from"], "char_to": d["char_to"], **_dato(n, raa[d["char_from"]:d["char_to"]], d)}
    return {"family_id": r["family_id"], "bevis": _bevis(r, f, bindinger, personer, kobling, maal, egen, kort), "dato": d, "sted_id": r["sted_id"]}


def _baand(kort: dict, data: dict, personer: dict, maal: dict) -> dict:
    """Prøver kortene mod personaerne og målet og giver barnets generation: 0, når ingen ny forælder selv skal have et bånd først."""
    persona = {k["persona_key"]: k["person_id"] for k in data["personaer"]}
    krav(not set(kort) & set(personer), "TILLAEG_PERSON_DOBBELT", "en persona står både på listen over personer og over nye")
    krav(set(kort) <= set(persona), "TILLAEG_NOEGLE_UKENDT", "en ny persona findes ikke i kilden")
    krav(all(persona[k] is None for k in kort), "TILLAEG_NY_FINDES", "en ny persona er allerede koblet til en person")
    for k in kort.values():
        f, m = k["foraeldre"] or {}, k["familie"]
        kendte = [h["person_id"] for h in f.get("personer", []) + ([m["med"]] if m else []) if "person_id" in h]
        familier = (m["enlige"] if m else []) + [x for x in [f.get("family_id")] if x is not None]
        krav(set(kendte) <= maal["personer"] and set(familier) <= maal["familier"], "TILLAEG_UDEN_FOR_MAAL", "en person eller familie på et kort står ikke i målet")
    generation: dict = {}

    def led(noegle: str, vej: tuple) -> int:
        krav(noegle not in vej, "TILLAEG_NY_BAAND_UMULIGT", "ring i arkets forældrekæde")
        if noegle not in generation:
            foraeldre = kort[noegle]["foraeldre"]["personer"]
            generation[noegle] = max((1 + led(h["persona_key"], (*vej, noegle)) for h in foraeldre
                                      if "persona_key" in h and kort[h["persona_key"]]["foraeldre"]), default=0)
        return generation[noegle]

    for noegle, k in kort.items():
        if k["foraeldre"]:
            led(noegle, ())
    for noegle, k in kort.items():
        f = k["foraeldre"]
        if f and f["family_id"] is None:
            a, b = (h.get("person_id") if "person_id" in h else ("ny", h["persona_key"]) for h in f["personer"])
            krav(isinstance(a, tuple) or isinstance(b, tuple), "TILLAEG_NY_BAAND_KENDTE", "to kendte forældre kræver deres familie på kortet")
            krav(_gift(a, b, kort, personer), "TILLAEG_BARN_FAMILIE", "intet kort siger, at barnets forældre er gift")
    return generation


def _trin(ark: dict, data: dict, ark_sha: str) -> list:
    """[(trin, nøgle, payload, generation)] for alt, der skrives. Hvert forslag i importen skal være skrevet eller have en grund."""
    forslag = _entydig(data["forslag"], "noegle", "forslag")
    fakta, vielser = _entydig(ark["fakta"], "noegle", "fakta"), _entydig(ark["vielser"], "noegle", "vielser")
    krav(not set(fakta) & set(vielser), "TILLAEG_ARK_UGYLDIGT", "samme forslag står som både faktum og vielse")
    forhold = _entydig(ark.get("forhold", []), "noegle", "forhold")
    krav(not set(forhold) & (set(fakta) | set(vielser)), "TILLAEG_ARK_UGYLDIGT", "samme forslag står som både forhold og oplysning")
    nye_maal = _nye_maal(ark)
    skrives = {**fakta, **vielser, **forhold}
    fulde = {f"{n}#{f['value_sha256']}": f for n, f in forslag.items()}
    udeladt = _entydig(ark["dispositioner"], "noegle", "dispositioner")
    krav(all(n in fulde and fulde[n]["praedikat"] == d["praedikat"] for n, d in udeladt.items()), "TILLAEG_FORSLAG_FREMMED", "en udeladelse passer ikke til et forslag i importen")
    mangler = sorted(n for k, f in fulde.items() for n in [f["noegle"]] if (k in udeladt) == (n in skrives))
    krav(not mangler, "TILLAEG_DAEKNING", f"{len(mangler)} forslag er hverken skrevet eller udeladt, eller begge dele: {', '.join(mangler[:5])}")
    grund = next((n for n, d in udeladt.items() if d["grund"] not in data["grunde"]), None)
    krav(grund is None, "TILLAEG_DISPOSITION_UGYLDIG", f"{grund}: grunden er ikke en af serverens")
    personer = {p["persona_key"]: p["person_id"] for p in ark["personer"]}
    krav(len(personer) == len(set(personer.values())) == len(ark["personer"]), "TILLAEG_ARK_UGYLDIGT", "samme person eller persona står to gange")
    # En koblet persona, fx den anden part i grundlagets familiebinding, står i godkendelsen, men får intet persontrin: basen tager kun importens egne.
    koblede = {k["persona_key"]: k["person_id"] for k in data["personaer"] if k["person_id"] is not None}
    krav(set(personer) <= {k["persona_key"] for k in data["personaer"]}, "TILLAEG_NOEGLE_UKENDT", "en persona på arkets liste findes ikke i kilden")
    krav(all(koblede.get(k, p) == p for k, p in personer.items()), "TILLAEG_PERSON_AFVIGER", "en persona på arkets liste er allerede koblet til en anden person")
    # Hvem hver persona er, når persontrinnene er gået: den, der er koblet i forvejen, eller den, arket nævner.
    maal = {art: set(liste) for art, liste in ark["maal"].items()}
    krav(set(personer.values()) <= maal["personer"], "TILLAEG_UDEN_FOR_MAAL", "en person på arkets liste står ikke i målet")
    kort = _laes_nye(ark)
    generation = _baand(kort, data, personer, maal)

    def hvem(persona_key: str, person_id: object) -> object:
        return ("ny", persona_key) if persona_key in kort else personer.get(persona_key, person_id)

    kobling = {k["persona_id"]: hvem(k["persona_key"], k["person_id"]) for k in data["personaer"]}
    navngivne = {forslag[n]["persona_key"] for n in fakta if forslag[n]["praedikat"] == "person.name"}
    krav(set(kort) <= navngivne, "TILLAEG_NY_UFAERDIG", "en ny person får intet navn")
    nye: dict = {}
    for n in sorted(skrives):
        f = forslag[n]
        egen = hvem(f["persona_key"], f["person_id"])
        ny = isinstance(egen, tuple)
        krav(bim._sha(f["value"]) == f["value_sha256"], "TILLAEG_FORSLAG_AENDRET", f"{n}: værdien passer ikke til sin sum")
        krav(f["hovedposter"] == 1, "TILLAEG_FORSLAG_FREMMED", f"{n}: bogpostens person har hovedomtaler i {f['hovedposter']} poster")
        krav(n in forhold or f["praedikat"].startswith("event.") == (n in vielser), "TILLAEG_PRAEDIKAT_UKENDT", f"{n}: står på den forkerte liste i arket")
        krav(egen is not None, "TILLAEG_PERSON_AFVIGER", f"{n}: bogpostens persona står ikke på arkets liste og er ikke koblet i forvejen")
        krav(n in vielser or skrives[n]["person_id"] == (None if ny else egen), "TILLAEG_PERSON_AFVIGER", f"{n}: arkets to lister nævner hver sin person")
        krav(n in maal["fortolkninger"] and (ny or egen in maal["personer"]) and (n not in vielser or vielser[n]["family_id"] is None or vielser[n]["family_id"] in maal["familier"]), "TILLAEG_UDEN_FOR_MAAL",
             f"{n}: forslaget, personen eller familien står ikke i målet")
        regel = data["regler"].get(f["praedikat"])
        krav(not (ny and n in fakta and regel and regel["faktatype"] in VISNING_SLAGS) or fakta[n]["maa_aendre_visning"], "TILLAEG_NY_VISNING",
             f"{n}: en ny persons navn, fødsel, død og titel skal sættes i visningen")
        if n in fakta and fakta[n]["udfald"] == "nyt" and regel and not regel["flere"]:
            nye.setdefault((egen, regel["faktatype"]), []).append(n)
    dobbelt = next((ns for ns in nye.values() if len(ns) > 1), [])
    krav(not dobbelt, "TILLAEG_FAKTUM_FINDES", f"{', '.join(dobbelt[:5])}: flere nye fakta af en slags, som en person kun har ét af")
    # En familie kan have én vielse og én skilsmisse. Er samme par gift igen, skal den ene udelades i arket; serveren ville stoppe midt i skrivningen.
    haendelser: dict = {}
    for n in sorted(vielser):
        familie = vielser[n]["family_id"]
        if familie is None:   # en ny familie kendes kun på parret
            familie = frozenset((hvem(forslag[n]["persona_key"], forslag[n]["person_id"]), kobling.get(vielser[n]["bevis"].get("persona_id"))))
        haendelser.setdefault((familie, forslag[n]["praedikat"]), []).append(n)
    dobbelt = next((ns for ns in haendelser.values() if len(ns) > 1), [])
    krav(not dobbelt, "TILLAEG_FAKTUM_FINDES", f"{', '.join(dobbelt[:5])}: flere vielser eller flere skilsmisser på samme familie; kun én af hver slags kan skrives")
    bindinger = _entydig(data["bindinger"], "promotion_id", "bindinger")
    antal = Counter(f["praedikat"] for f in forslag.values())
    krav(set(antal) <= set(data["import"]["praedikater"]), "TILLAEG_PRAEDIKAT_UKENDT", "et forslag er uden for importens slags")
    godkendelse = {"ark_sha256": ark_sha, "tilstand_sha256": ark["tilstand"]["samlet"], "afgoerelse_sha256": ark["afgoerelse_sha256"],
                   "antal": {p: antal[p] for p in data["import"]["praedikater"]}, "vielser_i_kilden": ark["vielser_i_kilden"],
                   "personer": sorted(ark["personer"], key=lambda p: p["persona_key"]), "dispositioner": sorted(ark["dispositioner"], key=lambda d: d["noegle"])}
    if kort:
        godkendelse["nye"] = [kort[k] for k in sorted(kort)]
    if nye_maal:
        godkendelse["nye_maal"] = sorted(nye_maal)
    arter = {n: m["art"] for n, m in nye_maal.items()}
    elementer = [("godkendelse", data["import"]["import_key"], godkendelse), *(("person", k, {"person_id": p}) for k, p in personer.items() if k not in koblede),
                 *(("ny_person", k, {}) for k in kort), *(("ny_familie", k, {}) for k, c in kort.items() if c["familie"]),
                 *(("accept", n, {"version": forslag[n]["version"], "value_sha256": forslag[n]["value_sha256"]}) for n in skrives),
                 *(("faktum", n, _faktum(r, forslag[n], data["regler"])) for n, r in fakta.items()),
                 *(("vielse", n, _vielse(r, forslag[n], bindinger, personer, kobling, maal, hvem(forslag[n]["persona_key"], forslag[n]["person_id"]), kort))
                   for n, r in vielser.items()),
                 *(("nyt_maal", n, {"art": m["art"], "navn": m["navn"]}) for n, m in nye_maal.items()),
                 *(("forhold", n, _forhold(r, forslag[n], data.get("forholdsregler", {}), maal, arter)) for n, r in forhold.items())]
    # Et barns forælder skal have sit eget bånd først; hver generation får derfor sit eget manifest.
    return [(*e, 0) for e in elementer] + [("nyt_barn", k, {}, generation[k]) for k, c in kort.items() if c["foraeldre"]]


def _profil(data: dict, valg: dict, trin: str) -> dict:
    navn = valg.get(trin, valg.get("standard", data["import"]["profiler"][0]["profile_id"]))
    p = next((p for p in data["import"]["profiler"] if p["profile_id"] == navn), None)
    krav(p is not None, "TILLAEG_PROFIL_FREMMED", f"{trin}: profilen hører ikke til importen")
    return {"source_id": data["import"]["source_id"], **p}


def _manifester(elementer: list, data: dict, valg: dict) -> list:
    bundter: list = []
    for trin, noegle, payload, generation in sorted(elementer, key=lambda e: (bim.TILLAEG_TRIN_RAEKKEFOELGE.index(e[0]), e[3], e[1])):
        slags = (_profil(data, valg, trin)["profile_id"], trin in FOERSTE_TRIN, generation)
        if not bundter or bundter[-1][0] != slags or len(bundter[-1][1]) >= ELEMENTER_PR_MANIFEST:
            bundter.append((slags, [], _profil(data, valg, trin)))
        bundter[-1][1].append({"noegle": {"trin": trin, "noegle": noegle}, "dependency_class": "tillaeg", "grundlag": payload})
    ud = []
    for _, e, profil in bundter:
        pakke = {"schema_version": PAKKE_VERSION, "import_key": data["import"]["import_key"], "runner_output": [], "afgoerelser": [],
                 "profiles": [{k: profil[k] for k in ("profile_id", "profile_sha256")}]}
        ud.append(bim.build_manifest(pakke, {**profil, "klasser": ["tillaeg"]}, {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": e},
                                     import_id=data["import"]["id"], koersel=data["import"]["koersel"]))
    return ud


def overgangsmanifest(imp: dict, profil: dict, klasse: str, status_foer: str, nr: int) -> dict:
    """Én overgang i importens status. En overgang har ingen afgørelsespakke; elementets sum står i stedet."""
    el = f"{klasse.replace('_', '-')}:{imp['import_key']}"
    sha = hashlib.sha256(el.encode()).hexdigest()
    m = {"source": {"id": profil["source_id"], "profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]},
         "expected_counts": {"person_creates": 0, "source_evidence": 0, "canonical_delta": 0, klasse: 1},
         "operations": [{"element_id": el, "dependency_class": klasse, "element_key": f"{klasse}:{sha}", "status_foer": status_foer, "overgang_nr": nr}],
         "import": {"id": imp["id"], "package_sha256": sha}, "operationsklasse": "skelet"}
    m["manifest_content_sha256"] = bim._sha(m)
    return m


def forventet_vaekst(ark: dict, data: dict, fortegn: int = 1) -> dict:
    """Hvad en gæst og et medlem får at se, regnet af arket og målenes synlighed og ikke af målingen. Om nulevende er det altid nul."""
    syn = {k: set(v) for k, v in data["synlige"].items()}
    praedikat = {f["noegle"]: f["praedikat"] for f in data["forslag"]}
    slags = (*TAELLINGER, *(TAELLINGER_FORHOLD if ark.get("forhold") else ()))
    v = Counter({k: 0 for k in slags})
    for r in ark["fakta"]:
        if r["person_id"] in syn["personer"]:
            v.update(["paastande", "citationer", "person_fakta"] + (["fakta", "konklusioner"] if r["udfald"] == "nyt" else []))
    for r in ark["vielser"]:
        hele = r["family_id"] in syn["familier"]
        if hele or r["family_id"] in syn["par"]:
            # Som læsereglen: datoen må ses, når parret eller hele familien må; henvisningen til bogen kræver hele familien. Er en part fjernet, må parret
            # ikke ses, men familien kan. Skilsmisser står også i de to samlede læseres svar: faktum, konklusion og påstand.
            v.update(["fakta", "paastande", "konklusioner"] + (["citationer"] if hele else []))
            if praedikat[r["noegle"]] == "event.divorce":
                v.update({"slaegt_familier": 3, "kreds": 3 if r["family_id"] in syn["kredse"] else 0})
    for r in ark.get("forhold", []):
        # Et gods og en organisation kan altid ses, så forholdet kan ses, når personen kan.
        if r["person_id"] in syn["personer"]:
            v.update({k: len(r["forhold"]) for k in ("forhold", "paastande", "konklusioner", "citationer")})
    for m in ark.get("nye_maal", []):
        v["godser" if m["art"] == "gods" else "organisationer"] += 1
    return {laeser: {"nulevende": dict.fromkeys(slags, 0), "andre": {k: fortegn * v[k] for k in slags}} for laeser in ("anon", "medlem")}


def _laeg_til(vaekst: dict, raekker: list, fortegn: int) -> None:
    for r in raekker:
        for laeser in ("anon", "medlem"):
            for hvem, tal in r[laeser].items():
                for slags, n in tal.items():
                    vaekst[laeser][hvem][slags] += fortegn * n


def _nye_virkning(ark: dict, data: dict, fortegn: int) -> dict:
    """Det, programmet skal bruge for at måle virkningen: væksten fra oplysningerne og vielserne i alt og i hver familie, et kort nævner."""
    def beregnet(vielser: list, fakta: list = []) -> dict:
        return forventet_vaekst({"fakta": fakta, "vielser": vielser}, data, fortegn)["anon"]

    kort = _laes_nye(ark)
    kendte = sorted({k["foraeldre"]["family_id"] for k in kort.values() if k["foraeldre"] and k["foraeldre"]["family_id"] is not None})
    return {"beregnet": beregnet(ark["vielser"], ark["fakta"]),
            "familier": [{"familie": {"family_id": f}, "beregnet": beregnet([r for r in ark["vielser"] if r["family_id"] == f])} for f in kendte]
                        + [{"familie": {"persona_key": n}, "beregnet": beregnet([])} for n in sorted(kort) if kort[n]["familie"]]}


def _skrevne_raekker(ark: dict) -> dict:
    """Det, afslutningen selv skal melde skrevet eller fjernet, også det, ingen læser kan se."""
    antal = sum(len(r["forhold"]) for r in ark["forhold"])
    arter = Counter(m["art"] for m in ark.get("nye_maal", []))
    ud = dict.fromkeys(FORHOLD_TABELLER, antal)
    return {k: v for k, v in {**ud, "estate": arter["gods"], "organisation": arter["organisation"]}.items() if v}


def byg(ark_bytes: bytes, data: dict, formaal: str = "udgiv", virkning: "list | None" = None) -> tuple:
    """(manifester, pakke). Samme ark og forslag giver samme bytes, uanset rækkefølgen i dem. `virkning` er fortrydelsens egne målte tal; uden dem vendes arkets."""
    ark = json.loads(ark_bytes)
    _laes_ark(ark, data, formaal)
    imp, ark_sha, valg = data["import"], hashlib.sha256(ark_bytes).hexdigest(), ark.get("profiler", {})
    if formaal == "udgiv":
        krav(imp["status"] in ("forberedt", "delvist skrevet"), "TILLAEG_STATUS", "importen er allerede skrevet")
        manifester = _manifester(_trin(ark, data, ark_sha), data, valg)
        overgange = (("import_activate", "skrevet"),)
    else:
        krav(imp["status"] in FORTRYD_FRA, "TILLAEG_STATUS", "importen har intet at fortryde")
        # Fortrydelsen tager det tilbage, som basens godkendte ark skrev, uanset hvilket ark pakken bygges af. Er det et andet, passer pakkens forventning ikke til
        # det, der sker. Kun en import, der ikke er skrevet færdig, kan mangle en godkendelse.
        krav(imp["ark_sha256"] == ark_sha or (imp["ark_sha256"] is None and imp["status"] == "delvist skrevet"), "TILLAEG_ARK_FREMMED",
             "arket er ikke det, importen er udgivet med; brug det godkendte ark, byte for byte")
        manifester, overgange = [], FORTRYD_FRA[imp["status"]]
    manifester += [overgangsmanifest(imp, _profil(data, valg, "standard"), k, s, imp["overgange"] + i) for i, (k, s) in enumerate(overgange)]
    raekker = []
    for nr, m in enumerate(manifester, 1):
        klasse = m["operations"][0]["dependency_class"]
        # En fortrydelses sum regner basen selv, når importen er skjult; prøvekørslen skriver den ud.
        preview = None if klasse == "import_reverse" else m["provenance"]["database_preview_sha256"] if klasse == "tillaeg" else bim._sha(m["operations"])
        raekker.append({"sti": f"{nr:02d}-{klasse.replace('_', '-')}.json", "sha256": hashlib.sha256(bim.artifact_tekst(m).encode()).hexdigest(), "preview_sha256": preview,
                        "autorisation": None})
    # Fakta på kendte personer ses, når de er skrevet, også når importen er skjult igen. Kun en import, der ikke er skrevet, har intet at tage væk.
    fortegn = 1 if formaal == "udgiv" else 0 if imp["status"] == "delvist skrevet" else -1
    vaekst = forventet_vaekst(ark, data, fortegn)
    if virkning is None:
        _laeg_til(vaekst, ark.get("virkning", []), fortegn)
    else:
        krav(formaal == "fortryd", "TILLAEG_VIRKNING_UFORKLARET", "en udgivelses målte tal står i arket")
        _virkning(virkning, _laes_nye(ark), maalt_tilbage=True)
        _laeg_til(vaekst, virkning, abs(fortegn))
    pakke = {"import_id": imp["id"], "formaal": formaal, "maal": ark["maal"], "ark_sha256": ark_sha, "tilstand": ark["tilstand"] if formaal == "udgiv" else None,
                        "manifester": raekker, "forventet_vaekst": vaekst}
    if ark.get("nye"):
        pakke["nye_virkning"] = _nye_virkning(ark, data, fortegn)
    if ark.get("forhold") and fortegn:   # en kørsel, der aldrig blev færdig, har intet fast antal
        pakke["skrevne_raekker"] = _skrevne_raekker(ark)
    return manifester, pakke


def med_autorisationer(pakke: dict, ider: list, preview_sha256: "str | None" = None) -> dict:
    """Den pakke, der kan skrives: hvert manifests autorisation, i rækkefølge, og fortrydelsens sum fra prøvekørslen."""
    krav(len(ider) == len(pakke["manifester"]) and all(bim._uuid(i) for i in ider), "TILLAEG_AUTORISATION_MANGLER", "der skal være én autorisation pr. manifest")
    return {**pakke, "manifester": [{**m, "autorisation": {"id": i}, "preview_sha256": m["preview_sha256"] or preview_sha256} for m, i in zip(pakke["manifester"], ider)]}


def _json(sti: str) -> tuple:
    try:
        raa = Path(sti).read_bytes()
        return raa, json.loads(raa)
    except (OSError, ValueError) as fejl:   # aldrig fejlens tekst: den kan citere filen
        raise bim.ManifestFejl("TILLAEG_FIL_UGYLDIG", f"{Path(sti).name}: {type(fejl).__name__}") from None


def cli(argv: list) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for navn in ("--tillaeg", "--forslag", "--ud-mappe"):
        ap.add_argument(navn, required=True)
    ap.add_argument("--fortryd", action="store_true")
    ap.add_argument("--ark-sha256", help="den sum, faktatillaeg_ark.py skrev til skærmen; kræves, når arket har forhold")
    ap.add_argument("--virkning", help="fortrydelsens egne målte tal (kun med --fortryd)")
    a = ap.parse_args(argv)
    try:
        ark, _ = _json(a.tillaeg)
        forhold = json.loads(ark).get("forhold")
        # Arket ligger i en mappe, der kan rettes i hånden: et ark med forhold skal være netop det, arkbyggeren skrev.
        krav(a.ark_sha256 is not None or not forhold, "TILLAEG_ARK_SUM_MANGLER", "et ark med forhold kræver --ark-sha256 med den sum, arkbyggeren skrev")
        krav(a.ark_sha256 is None or a.ark_sha256 == hashlib.sha256(ark).hexdigest(), "TILLAEG_ARK_SUM_AFVIGER", "arket er ikke det, summen er skrevet for")
        manifester, pakke = byg(ark, _json(a.forslag)[1], "fortryd" if a.fortryd else "udgiv", _json(a.virkning)[1] if a.virkning else None)
        mappe = Path(a.ud_mappe)
        if forhold:   # læste ord og nye navne må aldrig ligge i et git-træ
            check_private_path(mappe / "pakke.json", mappe)
        krav(not mappe.exists(), "MANIFEST_UD_FINDES", "mappen findes i forvejen")
        mappe.mkdir(mode=0o700, parents=True)
        for m, r in zip(manifester, pakke["manifester"]):
            write_private_new(mappe / r["sti"], bim.artifact_tekst(m))
        tekst = bim.artifact_tekst(pakke)
        write_private_new(mappe / "pakke.json", tekst)
    except (bim.ManifestFejl, bim.PakkeFejl) as fejl:
        print(json.dumps({"fejl": fejl.kode, "besked": str(fejl)}, ensure_ascii=False), file=sys.stderr)
        return 2
    except SheetError as fejl:
        print(json.dumps({"fejl": "TILLAEG_FIL_UGYLDIG", "besked": re.sub(r"[^A-Z_]", "", str(fejl).split(":")[0])}, ensure_ascii=False), file=sys.stderr)
        return 2
    except (LookupError, TypeError, AttributeError, ValueError, ArithmeticError, RecursionError) as fejl:   # et felt har en form, ingen prøve ovenfor fanger; teksten kan citere det
        print(json.dumps({"fejl": "TILLAEG_ARK_UGYLDIGT", "besked": f"et felt har forkert form ({type(fejl).__name__})"}, ensure_ascii=False), file=sys.stderr)
        return 2
    print(json.dumps({"pakke_sha256": hashlib.sha256(tekst.encode()).hexdigest(), "manifester": [{"sti": r["sti"], "elementer": len(m["operations"])}
                                                                                               for r, m in zip(pakke["manifester"], manifester)]}, ensure_ascii=False, indent=2))
    return 0
