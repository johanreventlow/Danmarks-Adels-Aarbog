#!/usr/bin/env python3
"""Fra flok-stamtavle (DAA's ældre form) til importkædens første trin (S1).

  flok_s1.py verificeret.txt --slaegtskode PX [--indledning poster-indledning.json]
             [--form fortloebende] [--rettelser FIL] [--saml-orddeling FIL] [--ud poster.json] [--kildetekst-ud kildetekst.txt] [--facit facit.json]

`segment_flok.py` deler teksten i poster, og `kildetekst_af_ocr.py` danner kildeteksten.  Dette modul forbinder dem og
giver hver post den varige nøgle `<slægt>-<linje>.<slægtled>.<flok>-<nummer>`: uden flok `0`, uden nummer `U`.  S1
sætter selv nøglen sammen af `linje` og `nr_label`; bogens egne koder følger med i særskilte felter.

Et nummer, bogen bruger to gange i samme flok (`4` og `4/2`), bliver `4a` og `4b` i bogens rækkefølge.

Stdout er kun antal og kontrolsummer.  Filerne rummer persondata og skrives privat (0600).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

import build_source_evidence_manifest as sem
import kildetekst_af_ocr
import segment_flok
from private_io import write_private_replace

_STAMRAEKKE = re.compile(r"([A-Z]|[IVXL]+)\.(\d{1,2})\.(-|[IVXL]+)\.(U|\d{1,3})(?:/([2-9]))?")
_INDLEDNING = re.compile(r"I\.(\d{1,2})")
_SLAEGTSKODE = re.compile(r"[A-Z]{2,4}")
#: Overskriften, der åbner stamtavlen; alt foran den er slægtsteksten.
_STAMTAVLE = re.compile(r"(?m)^Stam(?:tavle|række)\.$")


class FlokS1Fejl(ValueError):
    """Beskeden er kun en kode; adresser og tekst må ikke nå konsollen."""


def noegler(adresser: list[str], *, slaegtskode: str) -> dict[str, dict]:
    """Adresse -> S1's `linje` og `nr_label` samt bogens egne koder."""
    if not _SLAEGTSKODE.fullmatch(slaegtskode):
        raise FlokS1Fejl("FLOK_SLAEGTSKODE")
    if not all(_INDLEDNING.fullmatch(a) or _STAMRAEKKE.fullmatch(a) for a in adresser):
        raise FlokS1Fejl("FLOK_ADRESSE_UKENDT")
    if len(set(adresser)) != len(adresser):
        raise FlokS1Fejl("FLOK_NOEGLE_DUBLET")
    gentagne = {a.split("/")[0] for a in adresser if "/" in a}
    if not gentagne <= set(adresser):
        raise FlokS1Fejl("FLOK_DUBLET_UFULDSTAENDIG")
    ud: dict[str, dict] = {}
    for adresse in adresser:
        if m := _INDLEDNING.fullmatch(adresse):
            linjekode, slaegtled, flok, nr, gang = "I", m[1], "-", "U", None
        else:
            linjekode, slaegtled, flok, nr, gang = _STAMRAEKKE.fullmatch(adresse).groups()
        label = nr
        if adresse.split("/")[0] in gentagne:
            label += "abcdefghi"[int(gang or 1) - 1]
        ud[adresse] = {"linje": f"{slaegtskode}-{linjekode}.{int(slaegtled)}.{'0' if flok == '-' else flok}", "nr_label": label,
                       "linjekode": linjekode, "slaegtled": int(slaegtled), "flok": None if flok == "-" else flok,
                       "nr_trykt": None if nr == "U" else nr}
    if len({(n["linje"], n["nr_label"]) for n in ud.values()}) != len(ud):
        raise FlokS1Fejl("FLOK_NOEGLE_DUBLET")
    return ud


def sidekort_db(sidekort: dict[int, str | None]) -> list[dict]:
    """Sidekortet i databasens form (`source.sidekort`).  Sider uden trykt sidetal udelades; et spring giver et nyt spænd."""
    ud: list[dict] = []
    for pdf, trykt in sorted(sidekort.items()):
        if trykt is None:
            continue
        if not re.fullmatch(r"[1-9]\d{0,3}", trykt):
            raise FlokS1Fejl("FLOK_SIDETAL")
        sidste = ud[-1] if ud else None
        if sidste and pdf == sidste["pdf_til"] + 1 and int(trykt) == sidste["trykt_fra"] + pdf - sidste["pdf_fra"]:
            sidste["pdf_til"] = pdf
        else:
            ud.append({"pdf_fra": pdf, "pdf_til": pdf, "trykt_fra": int(trykt)})
    return ud


def s1_poster(verificeret: str, indledning: list[dict], *, slaegtskode: str, behold_bindestreg: list[str] | None = None,
              form: str = "klassisk", rettelser: dict | None = None) -> dict:
    """Alle poster i bogens rækkefølge i S1's form, med kildeteksten, de er fundet i.  `behold_bindestreg` er `omform`s valg, `form` og
    `rettelser` er `segmenter`s."""
    delt = segment_flok.segmenter(verificeret, form, rettelser)
    if delt["ulaeste"]:
        raise FlokS1Fejl("FLOK_ULAESTE_POSTER")
    # En slugt overskrift giver børnene en forkert forælder; så peger en henvisning på en flok, der ikke findes.
    if form != "klassisk" and (delt["rapport"]["henvisninger_uden_flok"] or delt["rapport"]["floks_uden_foraelder"]):
        raise FlokS1Fejl("FLOK_FORAELDRE_UAFKLAREDE")
    alle = sorted([*indledning, *delt["poster"]], key=lambda p: p["linjenumre"])
    noegle = noegler([p["adresse"] for p in alle], slaegtskode=slaegtskode)
    resultat = kildetekst_af_ocr.omform(verificeret, behold_bindestreg=behold_bindestreg, poster=alle)
    poster, spaend = [], kildetekst_af_ocr.postspaend(resultat, alle)
    if kildetekst_af_ocr.kontroller(verificeret, resultat, spaend):         # detaljerne: kildetekst_af_ocr.py
        raise FlokS1Fejl("FLOK_KILDETEKST_KONTROL")
    for p in spaend:
        fra, til = p["pdfsider"]
        poster.append({**noegle[p["adresse"]], "adresse": p["adresse"], "raw_text": p["raw_text"],
                       "sider": str(fra) if fra == til else f"{fra}-{til}"})
    tekst = resultat["tekst"]
    return {"poster": poster, "kildetekst": tekst, "kildetekst_sha256": hashlib.sha256(tekst.encode("utf-8")).hexdigest(),
            "sidekort": sidekort_db(resultat["sidekort"]),
            **({} if form == "klassisk" else {"stamtavle_fra": _foerste_linje(verificeret, resultat, form)}),
            **({} if behold_bindestreg is None else {"samlede_orddelinger": len(resultat["samlede_orddelinger"])})}


def _foerste_linje(verificeret: str, resultat: dict, form: str) -> int:
    """Tegnet, hvor den første linje begynder, i en stamtavle uden en overskrift for sig."""
    for nr, (art, _) in enumerate(segment_flok.FORMER[form](verificeret.splitlines()), 1):
        if art == "linje" and nr in resultat["linjespan"]:
            return resultat["linjespan"][nr][0]
    raise FlokS1Fejl("FLOK_STAMTAVLE_MANGLER")


def slaegtstekst(kildetekst: str, slug: str, *, stamtavle_fra: int | None = None) -> dict:
    """Indledningen som ét sammenhængende stykke i S1's form (`slaegt_tekster`).  `stamtavle_fra` kommer fra `s1_poster`, når stamtavlen
    ikke har en overskrift for sig."""
    if stamtavle_fra is None:
        m = _STAMTAVLE.search(kildetekst)
        if not m:
            raise FlokS1Fejl("FLOK_STAMTAVLE_MANGLER")
        stamtavle_fra = m.start()
    raa, offsets = sem.project_rendition(kildetekst[:stamtavle_fra], noise_re=kildetekst_af_ocr.INGEN_STOEJ)
    if not raa:
        raise FlokS1Fejl("FLOK_SLAEGTSTEKST_MANGLER")
    markoerer = sem._page_markers(kildetekst)
    fra, til = sem._page_at(markoerer, offsets[0]), sem._page_at(markoerer, offsets[-1])
    return {"slaegt_slug": slug, "raw_text": raa, "sider": str(fra) if fra == til else f"{fra}-{til}"}


def sideafvigelser(manifest: dict, kildetekst: str) -> int:
    """Poster, hvis sider efter S1's spænd ikke er opdelingens."""
    markoerer = sem._page_markers(kildetekst)
    return sum(
        (sem._page_at(markoerer, op["source_span"]["char_from"]), sem._page_at(markoerer, op["source_span"]["char_to"] - 1))
        != (op["page_evidence"]["page_from"], op["page_evidence"]["page_to"]) for op in manifest["operations"])


def proev_s1(resultat: dict) -> dict:
    """Kør S1's egen manifestbygger med en prøveprofil.  Intet skrives."""
    profil = {"raw_text_sha256": resultat["kildetekst_sha256"], "source_id": 1, "profile_id": "flok-s1-proeve",
              "profile_sha256": "0" * 64, "segment_version": "flok-s1-proeve", "writer_config": {},
              "expected_counts": {"source_evidence": len(resultat["poster"]), "person_creates": 0}}
    return sem.build_manifest(profil, resultat["kildetekst"].encode("utf-8"), resultat["poster"])


def rapport(resultat: dict) -> dict:
    poster, manifest = resultat["poster"], proev_s1(resultat)
    return {"kildetekst_sha256": resultat["kildetekst_sha256"], "poster": len(poster),
            "noegler_entydige": len({sem.record_key_of(p) for p in poster}) == len(poster),
            "poster_pr_linje": dict(sorted(Counter(p["linjekode"] for p in poster).items())),
            "uden_trykt_nummer": sum(p["nr_trykt"] is None for p in poster),
            "dubletter": sum(p["nr_label"][-1].islower() for p in poster),
            "s1_operationer": len(manifest["operations"]), "sideafvigelser": sideafvigelser(manifest, resultat["kildetekst"]),
            "sidespaend": len(resultat["sidekort"]),
            **{k: resultat[k] for k in ("samlede_orddelinger",) if k in resultat}}


def tilfoej_formvalg(ap: argparse.ArgumentParser) -> None:
    ap.add_argument("--form", choices=sorted(segment_flok.FORMER), default="klassisk", help="stamtavlens opsætning (segment_flok.py)")
    ap.add_argument("--rettelser", type=Path, help="trykfejl i bogens henvisninger (segment_flok.py)")


def formvalg(a: argparse.Namespace) -> dict:
    return {"form": a.form, "rettelser": json.loads(a.rettelser.read_text(encoding="utf-8")) if a.rettelser else None}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("kilde", type=Path)
    ap.add_argument("--slaegtskode", required=True)
    ap.add_argument("--indledning", type=Path, help="poster fra indledningen (ældre slægtsfølge)")
    tilfoej_formvalg(ap)
    ap.add_argument("--saml-orddeling", type=Path, help='saml delte ord; JSON {"behold_bindestreg": [ord med ægte bindestreg]}')
    ap.add_argument("--ud", type=Path, help="poster og sidekort som JSON (persondata: kun i en gitignoreret mappe)")
    ap.add_argument("--kildetekst-ud", type=Path)
    ap.add_argument("--facit", type=Path, help="låste tal; enhver forskel giver exit 1")
    a = ap.parse_args(argv)
    try:
        indledning = json.loads(a.indledning.read_text(encoding="utf-8"))["poster"] if a.indledning else []
        resultat = s1_poster(a.kilde.read_bytes().decode("utf-8"), indledning, slaegtskode=a.slaegtskode,
                             behold_bindestreg=kildetekst_af_ocr.laes_orddeling(a.saml_orddeling), **formvalg(a))
        tal = rapport(resultat)
    except (FlokS1Fejl, sem.ManifestError, kildetekst_af_ocr.OmformFejl) as fejl:
        # Kun koden: S1's fejl kan nævne postens nøgle.
        print(re.split(r"[ :]", str(fejl), maxsplit=1)[0], file=sys.stderr)
        return 1
    print(json.dumps(tal, ensure_ascii=False, indent=1))
    if a.ud:
        write_private_replace(a.ud, json.dumps({k: resultat[k] for k in ("poster", "kildetekst_sha256", "sidekort")}, ensure_ascii=False, indent=1))
    if a.kildetekst_ud:
        write_private_replace(a.kildetekst_ud, resultat["kildetekst"])
    if a.facit:
        facit = json.loads(a.facit.read_text(encoding="utf-8"))
        afviger = sorted(k for k in facit.keys() | tal.keys() if facit.get(k) != tal.get(k))
        if afviger:
            print("FACIT_AFVIGER " + " ".join(afviger), file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
