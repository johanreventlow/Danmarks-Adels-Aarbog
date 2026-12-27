#!/usr/bin/env python3
"""Hvilke poster må sendes til en sprogmodel, og til hvilken leverandør (invariant 8).

  model_tilladelse.py verificeret.txt --slaegtskode PX --slug px --kilde proeve --afgoerelser afgoerelser-liv.json
                      [--indledning poster-indledning.json] --ud positivliste.json

En positivliste: kun poster på listen kan sendes, og alt andet er udelukket.  Listen rummer postnøgler, tekstens sha og
grundlaget og ligger lokalt.  `references/model-leverandoerer.json` låser listens sha og antal og siger, hvilken
leverandør kilden er åben for, og hvilke kørselsmanifester projektejerens ja gælder.

Har projektejeren tilladt alle kildens poster, står datoen dér som `alle_poster`.  Uden den udelukkes mulige nulevende altid.
Jaet gælder kun Claude: er kilden også åben for en anden leverandør, afvises listen.

`kontroller` kaldes umiddelbart før hvert modelkald, også for poster, der var tilladt, da listen blev dannet.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

import flok_s1
import segment_flok
import vielser_klassisk
from private_io import write_private_replace
from segment_flok import FOEDT_GRAENSE, uden_parenteser

LEVERANDOERFIL = Path(__file__).resolve().parents[1] / "references" / "model-leverandoerer.json"
SCHEMA = "model-positivliste-1.0"
#: Livsstatus, der alene giver adgang.  En status, der ikke står her, er ikke en tilladelse.
_EGNE_GRUNDE = frozenset({"doed_i_bogen", "foedt_senest_graense", "aeldre_led", "slaegtstekst"})
_IKKE_DOED = frozenset({"mulig_nulevende", "doedskors_skal_ses"})
_VIELSESORD = re.compile(r"(?<!\w)(?:gift\b|viet\b|g\.)", re.I)
#: Fødselsår i postform (»f. i Testby 3 Maj 1931«) og i prosa (»født 1931«).  Hver markør læses for sig, og et år lige efter
#: den afgør.  Ellers er det ikke til at vide, hvilket år der er fødslen, og alle årstal indtil semikolon eller dødskors tæller.
_FOEDT = re.compile(r"(?<!\w)(?:f\.|[Ff]ødt)")
_LIGE_EFTER = re.compile(r"[^,()]*?(?<!\d)([12]\d{3})(?!\d)")
_AAR = re.compile(r"(?<!\d)([12]\d{3})(?!\d)")
_DATO = re.compile(r"\d{4}-\d{2}-\d{2}")


class TilladelseFejl(ValueError):
    """Beskeden er kun koden; nøgler og tekst må ikke nå loggen."""

    def __init__(self, kode: str):
        super().__init__(kode)
        self.kode = kode


def _sha(tekst: str) -> str:
    return hashlib.sha256(tekst.encode("utf-8")).hexdigest()


def liste_sha256(liste: dict) -> str:
    krop = {k: v for k, v in liste.items() if k != "liste_sha256"}
    return _sha(json.dumps(krop, ensure_ascii=False, sort_keys=True, separators=(",", ":")))


def _parenteser(tekst: str) -> list[str]:
    """Hver yderste parentes med indhold; en parentes uden slutning tæller til tekstens ende."""
    ud, dybde, start = [], 0, 0
    for i, tegn in enumerate(tekst):
        if tegn == "(":
            if not dybde:
                start = i
            dybde += 1
        elif tegn == ")" and dybde:
            dybde -= 1
            if not dybde:
                ud.append(tekst[start:i + 1])
    return [*ud, tekst[start:]] if dybde else ud


def _foedselsaar(tekst: str) -> list[int]:
    ud = []
    for m in _FOEDT.finditer(tekst):
        stykke = re.split("[†;]", tekst[m.end():], maxsplit=1)[0]
        lige = _LIGE_EFTER.match(_FOEDT.split(stykke, maxsplit=1)[0])
        ud += [int(lige[1])] if lige else map(int, _AAR.findall(stykke))
    return ud


def _kun_gamle_aar(tekst: str) -> bool:
    """Alt i posten er mindst et langt liv ældre end grænsen.  Uden et eneste årstal vides det ikke."""
    aar = [int(a) for a in _AAR.findall(tekst)]
    return bool(aar) and max(aar) <= vielser_klassisk.HOVEDPERSON_FOEDT_GRAENSE


def andre_i_teksten(tekst: str, vielser: list[dict] | None = None) -> list[str]:
    """Grunde til, at teksten kan nævne en anden, der lever i dag.  Hovedpersonens egen status afgøres for sig."""
    if _kun_gamle_aar(tekst):
        return []
    grunde = []
    if vielser is None:
        r = vielser_klassisk.opgoer([{"adresse": "-", "tekst": tekst}])
        vielser = r["vielser"]
        if r["rapport"]["ulaeste"]:
            grunde.append("vielse_ulaest")
        if r["rapport"]["boern_uden_vielse"]:
            grunde.append("boern_uden_vielse")          # børnenes anden forælder står uden vielsesord, så ingen regel har set personen
    if uden_parenteser(tekst)[1]:                        # resten af teksten er skjult for reglerne nedenfor
        grunde.append("parentes_uafsluttet")
    if any(v["status"] in _IKKE_DOED for v in vielser):
        grunde.append("aegtefaelle_ikke_doed")
    if any(a > FOEDT_GRAENSE for a in _foedselsaar(tekst)):
        grunde.append("foedt_efter_graensen")
    if any(_VIELSESORD.search(p) and any(int(a) > vielser_klassisk.VOKSEN_GRAENSE for a in _AAR.findall(p)) for p in _parenteser(tekst)):
        grunde.append("vielse_efter_1920_i_parentes")
    return grunde


def _afgjort(afgoerelser: dict, p: dict, grunde: list[str]) -> bool:
    """Gælder afgørelsen netop denne tekst og netop disse grunde?  En ny tvivl er ikke afgjort af et gammelt ja."""
    a = afgoerelser.get(p["record_key"])
    return a is not None and a["tekst_sha256"] == _sha(p["tekst"]) and sorted(a["grunde"]) == sorted(grunde)


def alle_poster_tilladt(leverandoerer: dict, kilde: str) -> bool:
    dato = leverandoerer["kilder"].get(kilde, {}).get("alle_poster")
    return isinstance(dato, str) and bool(_DATO.fullmatch(dato))


def byg_liste(poster: list[dict], afgoerelser: dict[str, dict], *, kilde: str, alle_poster: bool = False) -> dict:
    """`poster`: `record_key`, `tekst`, `status` og `andre` (grunde til tvivl).  `afgoerelser`: `{record_key: {"tekst_sha256",
    "grunde"}}`; for en post uden eget årstal er `uden_eget_aarstal` en af grundene.  `mulig_nulevende` udelukkes altid,
    medmindre projektejeren har tilladt alle kildens poster (`alle_poster`); så er postens status grundlaget."""
    if len({p["record_key"] for p in poster}) != len(poster):
        raise TilladelseFejl("MODEL_NOEGLE_DUBLET")
    tilladte, udelukkede, tvivl = [], [], 0
    for p in sorted(poster, key=lambda p: p["record_key"]):
        raekke = {"record_key": p["record_key"], "tekst_sha256": _sha(p["tekst"])}
        if alle_poster:
            tilladte.append({**raekke, "grundlag": f"alle_poster:{p['status']}"})
            continue
        if p["status"] in _EGNE_GRUNDE:
            grundlag = p["status"]
        elif p["status"] == "uden_eget_aarstal" and _afgjort(afgoerelser, p, ["uden_eget_aarstal", *p["andre"]]):
            grundlag = "projektejer"
        else:
            udelukkede.append(raekke)
            continue
        if grundlag != "projektejer" and p["andre"] and not _afgjort(afgoerelser, p, p["andre"]):
            tvivl += 1
        tilladte.append({**raekke, "grundlag": grundlag})
    if tvivl:
        raise TilladelseFejl("MODEL_POST_SKAL_AFGOERES")
    liste = {"schema_version": SCHEMA, "kilde": kilde, "tilladte": tilladte, "udelukkede": udelukkede}
    return {**liste, "liste_sha256": liste_sha256(liste)}


def _kilde(liste: dict, leverandoerer: dict, kilde: str, leverandoer: str) -> dict:
    k = leverandoerer["kilder"].get(kilde)
    if k is None or liste.get("kilde") != kilde:
        raise TilladelseFejl("MODEL_KILDE_UKENDT")
    if leverandoer not in k["leverandoerer"]:
        raise TilladelseFejl("MODEL_LEVERANDOER_IKKE_TILLADT")
    if not liste_sha256(liste) == liste.get("liste_sha256") == k["liste_sha256"] \
            or (len(liste["tilladte"]), len(liste["udelukkede"])) != (k["antal_tilladte"], k["antal_udelukkede"]):
        raise TilladelseFejl("MODEL_LISTE_AFVIGER")
    if any(t["grundlag"] not in _EGNE_GRUNDE | {"projektejer"} for t in liste["tilladte"]) \
            and not (alle_poster_tilladt(leverandoerer, kilde) and liste["udelukkede"] == [] and k["leverandoerer"] == ["anthropic"]):
        raise TilladelseFejl("MODEL_ALLE_POSTER_IKKE_GODKENDT")
    return k


def kontroller(liste: dict, leverandoerer: dict, *, kilde: str, leverandoer: str, record_key: str, tekst: str) -> None:
    """Må denne post med netop denne tekst sendes til leverandøren?  Ellers `TilladelseFejl`."""
    _kilde(liste, leverandoerer, kilde, leverandoer)
    fundet = [t for t in liste["tilladte"] if t["record_key"] == record_key]
    if len(fundet) != 1 or any(u["record_key"] == record_key for u in liste["udelukkede"]):
        raise TilladelseFejl("MODEL_POST_IKKE_PAA_LISTEN")
    if fundet[0]["tekst_sha256"] != _sha(tekst):
        raise TilladelseFejl("MODEL_TEKST_AENDRET")


def kontroller_koersel(liste: dict, leverandoerer: dict, *, kilde: str, leverandoer: str, manifest_sha256: str) -> None:
    """Kilden er åben for leverandøren, og projektejeren har sagt ja til netop dette manifest."""
    ja = _kilde(liste, leverandoerer, kilde, leverandoer)["koersel_godkendt"]
    if not isinstance(ja, dict) or set(ja) != {"dato", "manifester"} or not _DATO.fullmatch(str(ja["dato"])) \
            or not isinstance(ja["manifester"], list) or manifest_sha256 not in ja["manifester"]:
        raise TilladelseFejl("MODEL_KOERSEL_IKKE_GODKENDT")


def poster_af_kilden(verificeret: str, indledning: list[dict], *, slaegtskode: str, slug: str,
                     segment_facit: dict | None = None, behold_bindestreg: list[str] | None = None,
                     form: str = "klassisk", rettelser: dict | None = None) -> list[dict]:
    """Alle poster, ældre led og slægtsteksten med livsstatus og med S1's tekst (den, der ville blive sendt).

    Er opdelingen i tvivl om, hvor en post begynder, skal dens facit være med: det viser, at stederne er læst igennem."""
    s1 = flok_s1.s1_poster(verificeret, indledning, slaegtskode=slaegtskode, behold_bindestreg=behold_bindestreg, form=form, rettelser=rettelser)
    segment = segment_flok.segmenter(verificeret, form, rettelser)
    if segment["rapport"]["mulige_poststarter"] and segment_facit != segment["rapport"]:
        raise TilladelseFejl("MODEL_OPDELING_IKKE_LAAST")
    delt = {p["adresse"]: p for p in segment["poster"]}
    vielser: dict[str, list[dict]] = {}
    opgjort = vielser_klassisk.opgoer(list(delt.values()))
    for v in opgjort["vielser"]:
        vielser.setdefault(v["adresse"], []).append(v)
    ud = []
    for p in s1["poster"]:
        a = p["adresse"]
        andre = andre_i_teksten(p["raw_text"], vielser.get(a, []) if a in delt else None)
        if a in opgjort["rapport"]["ulaeste"]:
            andre.append("vielse_ulaest")
        if a in opgjort["rapport"]["boern_uden_vielse"] and not _kun_gamle_aar(p["raw_text"]):
            andre.append("boern_uden_vielse")
        if a in delt and delt[a]["liv"]["kun_doedskors"]:
            andre.append("kun_doedskors")                # sen fødsel og et kors, der kan være en andens
        ud.append({"record_key": f"{p['linje']}-{p['nr_label']}", "adresse": a, "tekst": p["raw_text"],
                   "status": delt[a]["liv"]["status"] if a in delt else "aeldre_led",
                   "andre": andre})
    tekst = flok_s1.slaegtstekst(s1["kildetekst"], slug, stamtavle_fra=s1.get("stamtavle_fra"))["raw_text"]
    # Prosa har ingen postform at læse personer ud af: ethvert årstal efter grænsen skal afgøres.
    sene = ["aarstal_efter_graensen"] if any(int(x) > FOEDT_GRAENSE for x in _AAR.findall(tekst)) else []
    ud.append({"record_key": f"slaegt-tekst:{slug}", "adresse": f"slaegt-tekst:{slug}", "tekst": tekst, "status": "slaegtstekst",
               "andre": andre_i_teksten(tekst, []) + sene})
    return ud


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("kilde_fil", type=Path)
    ap.add_argument("--slaegtskode", required=True)
    ap.add_argument("--slug", required=True)
    ap.add_argument("--kilde", required=True)
    ap.add_argument("--indledning", type=Path)
    flok_s1.tilfoej_formvalg(ap)
    ap.add_argument("--saml-orddeling", type=Path, help="samme fil, som S1 blev kørt med (flok_s1.py)")
    ap.add_argument("--segment-facit", type=Path, help="opdelingens låste rapport (segment_flok.py --facit)")
    ap.add_argument("--afgoerelser", type=Path, required=True,
                    help='{adresse: {"tekst_sha256": …, "grunde": […]}} (kun lokalt)')
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    try:
        indledning = json.loads(a.indledning.read_text(encoding="utf-8"))["poster"] if a.indledning else []
        poster = poster_af_kilden(a.kilde_fil.read_bytes().decode("utf-8"), indledning, slaegtskode=a.slaegtskode, slug=a.slug,
                                  segment_facit=json.loads(a.segment_facit.read_text(encoding="utf-8")) if a.segment_facit else None,
                                  behold_bindestreg=flok_s1.kildetekst_af_ocr.laes_orddeling(a.saml_orddeling), **flok_s1.formvalg(a))
        afg = json.loads(a.afgoerelser.read_text(encoding="utf-8"))
        noegle = {p["adresse"]: p["record_key"] for p in poster}
        if not afg.keys() <= noegle.keys():
            raise TilladelseFejl("MODEL_AFGOERELSE_UKENDT_POST")
        grunde = Counter(g for p in poster for g in p["andre"] if p["status"] != "mulig_nulevende")
        print(json.dumps({"andre_i_teksten": dict(sorted(grunde.items()))}), file=sys.stderr)
        liste = byg_liste(poster, {noegle[x]: v for x, v in afg.items()}, kilde=a.kilde,
                          alle_poster=alle_poster_tilladt(json.loads(LEVERANDOERFIL.read_text(encoding="utf-8")), a.kilde))
    except (TilladelseFejl, flok_s1.FlokS1Fejl) as fejl:
        print(str(fejl), file=sys.stderr)
        return 1
    write_private_replace(a.ud, json.dumps(liste, ensure_ascii=False, indent=1))
    print(json.dumps({"tilladte": len(liste["tilladte"]), "udelukkede": len(liste["udelukkede"]),
                      "grundlag": dict(sorted(Counter(t["grundlag"] for t in liste["tilladte"]).items())),
                      "liste_sha256": liste["liste_sha256"]}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
