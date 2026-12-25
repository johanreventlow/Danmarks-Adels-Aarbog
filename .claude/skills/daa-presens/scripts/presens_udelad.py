#!/usr/bin/env python3
"""Holder en slettet person ude af en præsenslistes eksport, efter valgene i `udelad.json`.  Skriver ikke i nogen database.

  presens_udelad.py importklar.json --find <noegle>
  presens_udelad.py importklar.json --udelad udelad.json --efterproev <fil> [--set-efter <record_key>]
                    [--navnebror <record_key>] [--slaegtsnavn <navn>]

`udelad.json` (`daa-presens-udelad/1`) er {format, udgave, tekst_sha256, poster, personer, stykker, daekkede}.  `stykker` bliver til
`[udeladt]`, `daekkede` til `█` med samme længde; positionerne er i eksportens tekst, og til er eksklusiv.  `importklar.json` er her
eksporten UDEN `--udelad`.  Bagefter må den udeladtes fulde navn ikke findes nogen steder og personens fulde datoer ikke i den post,
personen stod i; et enkelt fornavn, et årstal eller et sted hos en anden ses efter og godkendes med `--set-efter`.  Det, en person, der bliver,
selv hedder eller er født, tæller ikke med.  Er et fuldt navn en andens, men trykt med en fejl, siges det med `--navnebror`.  Udskrift er kun nøgler, positioner og fejlkoder.
"""
from __future__ import annotations

import argparse
import copy
import json
import re
import sys
import unicodedata
from pathlib import Path

from presens_basis import SLAEGTSNAVNE
from presens_eksport import UDELADT, EksportFejl, _glat
from presens_parser import _MARK, TITEL, saml
from presens_tillaeg import kontrolsum

FORMAT = "daa-presens-udelad/1"
UDELADT_TEKST = "[udeladt]"
DAEK = "█"
#: nøgler, der kun rummer maskinværdier
_MASKINE = {"record_key", "noegle", "fra", "foreslaaet_samme_som", "udeladt", "format", "udgave", "tekst_sha256", "pdf_sha256",
            "grundlag", "rolle", "koen"}


def _stykker(tekst: str, stykker: list, daekkede: list) -> str:
    """Teksten med stykkerne erstattet, bagfra, så positionerne holder."""
    alle = [(*x, False) for x in stykker] + [(*x, True) for x in daekkede]
    if any(not all(type(v) is int for v in x[:2]) or not 0 <= x[0] < x[1] <= len(tekst) for x in alle):
        raise EksportFejl("UDELAD_STYKKE")
    alle.sort()
    if any(a[1] > b[0] for a, b in zip(alle, alle[1:])):
        raise EksportFejl("UDELAD_STYKKE")
    for m in re.finditer(re.escape(UDELADT), tekst):     # et halvt bopælsmærke giver en klamme uden makker
        if any(a < m.end() and m.start() < b and not (a <= m.start() and m.end() <= b) for a, b, _ in alle):
            raise EksportFejl("UDELAD_STYKKE")
    for fra, til, daek in reversed(alle):
        tekst = tekst[:fra] + (DAEK * (til - fra) if daek else UDELADT_TEKST) + tekst[til:]
    return tekst


def udelad(ud: dict, valg: dict, set_efter=(), slaegtsnavne=SLAEGTSNAVNE, navnebroedre=()) -> dict:
    """Eksporten uden de valgte.  `set_efter` er de poster, hvor gennemsynsfundene er set og godkendt, `navnebroedre` dem, hvor det fulde
    navn er en andens."""
    if valg.get("format") != FORMAT:
        raise EksportFejl("UDELAD_FORMAT")
    if valg.get("udgave") != ud["udgave"]:
        raise EksportFejl("UDELAD_UDGAVE")
    if valg.get("tekst_sha256") != ud["tekst_sha256"]:
        raise EksportFejl("UDELAD_TEKST")        # listen er læst om, så positionerne er forældede
    poster = {p["record_key"]: p for p in ud["poster"]}
    post_for = {q["noegle"]: p["record_key"] for p in ud["poster"] for q in p["personer"]}
    stykker, daekkede = valg.get("stykker") or {}, valg.get("daekkede") or {}
    vaek, valgte = set(valg.get("poster") or []), set(valg.get("personer") or [])
    if (vaek | set(stykker) | set(daekkede)) - set(poster) or valgte - set(post_for):
        raise EksportFejl("UDELAD_UKENDT")
    vaek |= valgte & set(poster)
    if any(post_for[n] not in vaek and not (stykker.get(post_for[n]) or daekkede.get(post_for[n])) for n in valgte):
        raise EksportFejl("UDELAD_MANGLER_STYKKE")
    if not (vaek or valgte or any(stykker.values()) or any(daekkede.values())):
        return ud
    personer = valgte | {q["noegle"] for k in vaek for q in poster[k]["personer"]}
    ny = copy.deepcopy(ud)
    ny["poster"] = []
    for p in ud["poster"]:
        k = p["record_key"]
        if k in vaek:
            continue
        p = copy.deepcopy(p)
        tekst = _stykker(p["tekst"], stykker.get(k) or [], daekkede.get(k) or [])
        kvar = [q for q in p["personer"] if q["noegle"] not in personer]
        if tekst != p["tekst"] or len(kvar) != len(p["personer"]):
            p["trykfejl"], p["rettelser"] = [], []      # en note kan gentage det, der tages ud; hellere en tabt note
        ny["poster"].append(p | {"tekst": tekst, "personer": kvar})
    ny["relationer"] = [r for r in ud["relationer"] if r["fra"] not in personer and r["til"] not in personer]
    ny["udeladt"] = {"poster": [k for k in poster if k in vaek], "personer": sorted(personer), "foer_sha256": kontrolsum(ud)}
    _meld(_fund(ud, ny["udeladt"], _haystack(ny), slaegtsnavne), set_efter, navnebroedre)
    return ny


# ---------------------------------------------------------------- står der noget tilbage?

def _norm(t: str) -> str:
    return unicodedata.normalize("NFC", t).replace("\u00ad", "").casefold()


def flad(t: str) -> str:
    """Bogens rå linjer som løbende tekst: mærker og tvivlstegn (`⟨?…⟩`) foldet ud, sidemærker væk og orddelte ord samlet, som
    parseren gør det."""
    dele = [x.strip() for x in _MARK.sub(r"\2", re.sub(r"⟨\?([^⟨⟩]*)⟩", r"\1", t)).splitlines()]
    dele = [x for x in dele if x and not re.match(r"#(?:pdfside|side|tavle|hoved)\b", x)]
    while len(dele) > 1:            # i bundter: `saml` på mange tusinde linjer ad gangen er langsom
        dele = [saml([(x, " " * len(x)) for x in dele[i:i + 50]])[0] for i in range(0, len(dele), 50)]
    return "".join(dele).replace("°", "")


def _ord_i(t) -> list[str]:
    return re.findall(r"[^\W_]+", _norm(t or ""))


def _moenster(led: list[str], mellem: str = r"[\W_]+") -> str:
    return r"(?<!\w)" + mellem.join(map(re.escape, led)) + r"(?:['’]?s)?(?!\w)"


def _i_et_navn(kaldenavne: list[str]) -> str:
    """Det, der kan stå mellem to led i et fuldt navn: en parentes, en titel eller personens eget kaldenavn."""
    ord_ = "|".join([f"(?i:{TITEL})", *map(re.escape, kaldenavne)])
    return rf"(?:[\W_]*\([^()]{{0,60}}\)|[\W_]+(?:{ord_}))*[\W_]+"


def _datoer(foer: dict, udeladt: dict) -> dict[str, set[str]]:
    """record_key → den udeladtes fulde trykte datoer (født, død, viet) i den post, personen stod i.  En dato, som en, der bliver,
    selv har i posten, er ikke med; den ses efter som de øvrige."""
    personer, hele = set(udeladt["personer"]), set(udeladt["poster"])
    ude: dict[str, set] = {}
    bliver: dict[str, set] = {}
    par = [(p["record_key"], q["noegle"] in personer, a["trykt"]) for p in foer["poster"] for q in p["personer"] for a in q["paastande"]
           if a["type"] in ("fødsel", "død")]
    par += [(r["fra"], r["fra"] in personer or r["til"] in personer, r["trykt"]) for r in foer["relationer"] if r["type"] == "ægteskab"]
    for noegle, vaek, trykt in par:
        led = _ord_i(trykt)
        if noegle not in hele and len(led) > 1 and any(re.fullmatch(r"\d{4}", x) for x in led):
            (ude if vaek else bliver).setdefault(noegle, set()).add(_moenster(led))
    return {k: v - bliver.get(k, set()) for k, v in ude.items()}


def _naale(foer: dict, udeladt: dict, slaegtsnavne) -> tuple[set[str], set[str]]:
    """(fulde navne, der altid standser; ord, årstal og steder, et menneske skal se).

    Det fulde navn prøves kun for dem, der selv er taget ud.  En forælder eller ægtefælle, der blot stod i en udeladt post, kan have
    sin egen post, så de giver kun fund til gennemsyn."""
    personer, hele_poster = set(udeladt["personer"]), set(udeladt["poster"])
    slaegt = {x for n in slaegtsnavne for x in _ord_i(n)}
    fulde: set[str] = set()
    se: set[str] = set()

    def vaerdi(v) -> None:
        if isinstance(v, str) and v not in ("sst.", "") and (led := _ord_i(v)) and not (len(led) == 1 and len(led[0]) < 2):
            se.add(_moenster(led))
            se.update(_moenster([x]) for x in led if re.fullmatch(r"\d{4}", x))

    for p in foer["poster"]:
        for q in p["personer"]:
            if q["noegle"] not in personer:
                continue
            egen = q["noegle"] == p["record_key"] or p["record_key"] not in hele_poster
            foedenavne = [x for a in q["paastande"] if a["type"] == "foedenavn" for x in _ord_i(a["vaerdi"])]
            mellem = _i_et_navn([x for a in q["paastande"] if a["type"].endswith("kaldenavn") for x in _ord_i(a["vaerdi"])])
            for a in q["paastande"]:
                for k in ("trykt", "vaerdi", "date_min", "date_max", "sted", "sted_trykt", "sogn"):
                    if not (a["type"] == "navn" and k in ("trykt", "vaerdi")):
                        vaerdi(a.get(k))
                if a["type"] != "navn":
                    continue
                led = _ord_i(a["vaerdi"])
                se.update(_moenster([x]) for x in led if len(x) > 1 and x not in slaegt)
                if not egen:
                    continue
                fornavne = [x for x in led if x not in slaegt and x not in foedenavne]
                former = [led, fornavne, *([*fornavne, n] for n in [*slaegt, *foedenavne])]
                if q["rolle"] != "post" and len(led) > 2:
                    former.append(led[:-1])         # en ægtefælle eller forælder: det sidste ord er som regel slægtsnavnet
                fulde.update(_moenster(x, mellem) for x in former if len(x) > 1 and set(x) - slaegt)
    for r in foer["relationer"]:
        if r["fra"] in personer or r["til"] in personer:
            for k in ("trykt", "date_min", "date_max", "sted", "sogn"):
                vaerdi(r.get(k))
    return fulde, se


def _tekster(v) -> list[str]:
    if isinstance(v, str):
        return [v]
    if isinstance(v, list):
        return [t for x in v for t in _tekster(x)]
    if isinstance(v, dict):
        # »til« er en node på et ægteskab og ellers bogens ord
        return [t for k, x in v.items() if k not in _MASKINE and not (k == "til" and "#" in str(x)) for t in _tekster(x)]
    return []


def _haystack(ud: dict) -> list[tuple[str, str]]:
    """(record_key, tekst) for alt i en eksport."""
    return [(p["record_key"], t) for p in ud["poster"] for t in _tekster(p)] + [
        (r["fra"], t) for r in ud["relationer"] for t in _tekster({k: v for k, v in r.items() if k != "type"})]


def _forklaret(foer: dict, udeladt: dict) -> tuple[dict[str, list[list[str]]], dict[str, set[str]]]:
    """(record_key → pr. person eller vielse, der bliver: de trykte ord, der er deres egne; record_key → deres læste værdier).  Et ord, der ligger inde i et andet af
    samme persons (kaldenavnet i navnet), er ikke med, så det ikke tæller to gange."""
    vaek = set(udeladt["personer"])
    ud: dict[str, list[list[str]]] = {}
    laest: dict[str, set[str]] = {}

    def laeg(noegle: str, vaerdier, felter: list[dict]) -> None:
        laest.setdefault(noegle, set()).update(_norm(v) for a in felter for k, v in a.items() if k not in _MASKINE and isinstance(v, str))
        alle = {_norm(v) for v in vaerdier if isinstance(v, str) and v not in ("sst.", "")}
        ud.setdefault(noegle, []).append([v for v in alle if not any(v != x and v in x for x in alle)])

    for p in foer["poster"]:
        for q in p["personer"]:
            if q["noegle"] not in vaek:
                laeg(p["record_key"], [a.get(k) for a in q["paastande"] for k in ("trykt", "sted_trykt", "sogn")
                                       if a["type"] != "stilling" and a["grundlag"] == "ordret"], [a for a in q["paastande"] if a["type"] != "stilling"])
    for x in foer["relationer"]:
        if x["type"] == "ægteskab" and not {x["fra"], x["til"]} & vaek:
            laeg(x["fra"].split("/")[0], [x.get(k) for k in ("trykt", "sted", "sogn")], [x])
    return ud, laest


def _uforklaret(moenster: re.Pattern, tekst: str, egne: list[list[str]]) -> bool:
    """Står det flere gange i teksten, end de, der bliver, selv bærer det?  Er det en navnebror, eller er »greve« hans egen titel, er
    det forklaret; en omtale oveni er ikke."""
    if not (antal := len(moenster.findall(tekst))):
        return False
    glat = _glat(tekst)             # bogens mellemrum og linjeskift kan være andre i det trykte navn end i postens tekst
    return antal > sum(len(moenster.findall(v)) for person in egne for v in person if _glat(v) in glat)


def _fund(foer: dict, udeladt: dict, haystack: list[tuple[str, str]], slaegtsnavne) -> tuple[set[str], set[str], set[str]]:
    """(poster med det fulde navn, poster med en fuld dato, poster med noget, der skal ses efter)."""
    datoer = {k: [re.compile(x) for x in sorted(v)] for k, v in _datoer(foer, udeladt).items()}
    fulde, se = ([re.compile(x) for x in sorted(v)] for v in _naale(foer, udeladt, slaegtsnavne))
    forklaret, laest = _forklaret(foer, udeladt)
    hele, dato, ord_ = set(), set(), set()
    for noegle, t in haystack:
        if _norm(t) in laest.get(noegle, ()):
            continue                    # hele værdien er en andens egen, fx navnebroderens navn
        # både som skrevet og som parseren læser det; hver for sig, så slutningen af den ene ikke danner et navn med den anden
        former = {_norm(t), _norm(flad(t))}
        egne = forklaret.get(noegle, [])

        def rammer(moenstre) -> bool:
            return any(_uforklaret(m, f, egne) for m in moenstre for f in former)
        if rammer(fulde):
            hele.add(noegle)
        elif rammer(datoer.get(noegle, [])):
            dato.add(noegle)
        elif rammer(se):
            ord_.add(noegle)
    return hele, dato, ord_


def _meld(fund: tuple[set[str], set[str], set[str]], set_efter, navnebroedre=()) -> None:
    hele, dato, ord_ = fund
    ord_ = ord_ | hele & set(navnebroedre)          # resten af posten skal stadig ses efter
    hele = hele - set(navnebroedre)
    for kode, poster in (("FULDT_NAVN", hele), ("DATO", dato)):
        if poster:
            raise EksportFejl(f"UDELADT_STAAR_STADIG:{kode}:" + ",".join(sorted(poster)))
    if rest := ord_ - set(set_efter):
        raise EksportFejl("UDELADT_STAAR_STADIG:GENNEMSYN:" + ",".join(sorted(rest)))


def _i_filen(v, noegle: str = "fil"):
    if isinstance(v, str):
        yield noegle, v
    elif isinstance(v, list):
        for x in v:
            yield from _i_filen(x, noegle)
    elif isinstance(v, dict):
        noegle = str(v.get("record_key") or v.get("noegle") or noegle).split("/")[0]
        for k, x in v.items():
            if k not in _MASKINE:
                yield from _i_filen(x, noegle)


def efterproev(foer: dict, ud: dict, fil: Path, set_efter=(), slaegtsnavne=SLAEGTSNAVNE, navnebroedre=()) -> None:
    """Samme prøve på en færdig fil: JSON meldes pr. `record_key`, alt andet som »fil«."""
    if not ud.get("udeladt"):
        return
    raa = Path(fil).read_text(encoding="utf-8")
    try:
        haystack = list(_i_filen(json.loads(raa)))
    except ValueError:
        haystack = [("fil", raa)]
    _meld(_fund(foer, ud["udeladt"], haystack, slaegtsnavne), set_efter, navnebroedre)


# ---------------------------------------------------------------- find stykkerne

def find_stykker(ud: dict, noegle: str) -> dict[str, list]:
    """Personens trykte ord i posten.  Står en værdi ikke netop én gang, sættes stykket i hånden ud fra bogen."""
    if "udeladt" in ud:
        raise EksportFejl("UDELAD_ALLEREDE_UDELADT")        # positionerne ville være forskudt; lav eksporten uden --udelad
    post = next((p for p in ud["poster"] if any(q["noegle"] == noegle for q in p["personer"])), None)
    if not post:
        raise EksportFejl("UDELAD_UKENDT")
    tekst = post["tekst"]
    q = next(q for q in post["personer"] if q["noegle"] == noegle)
    vielser = [r for r in ud["relationer"] if r["type"] == "ægteskab" and (r["fra"], r["til"]) == (post["record_key"], noegle)]
    # (værdi, skal den findes?): et sted kan være udledt af en anden post
    vaerdier = [(a["trykt"], True) for a in q["paastande"] if a["grundlag"] == "ordret"]
    vaerdier += [(r["trykt"], True) for r in vielser]
    vaerdier += [(x.get(k), False) for x, k in [(a, "sted_trykt") for a in q["paastande"]] + [(a, "sogn") for a in q["paastande"]]
                 + [(r, k) for r in vielser for k in ("sted", "sogn")]]
    fundet: list[list[int]] = []
    for v, krav in vaerdier:
        glat = _glat(v or "")
        if not glat or v == "sst.":
            continue
        moenster = r"[\s°]*".join(map(re.escape, glat))
        moenster = (r"(?<!\w)" if glat[0].isalnum() else "") + moenster + (r"(?!\w)" if glat[-1].isalnum() else "")
        steder = [(m.start(1), m.end(1)) for m in re.finditer(f"(?=({moenster}))", tekst)]
        if len(steder) > 1 or krav and not steder:
            raise EksportFejl(f"UDELAD_FLERTYDIG:{noegle}")
        fundet += map(list, steder)
    samlet: list[list[int]] = []
    for fra, til in sorted(fundet):
        if samlet and fra < samlet[-1][1]:
            samlet[-1][1] = max(samlet[-1][1], til)
        else:
            samlet.append([fra, til])
    return {post["record_key"]: samlet} if samlet else {}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("eksport", type=Path)
    hvad = ap.add_mutually_exclusive_group(required=True)
    hvad.add_argument("--find")
    hvad.add_argument("--efterproev", type=Path)
    ap.add_argument("--udelad", type=Path)
    ap.add_argument("--set-efter", action="append", default=[])
    ap.add_argument("--navnebror", action="append", default=[])
    ap.add_argument("--slaegtsnavn", action="append", default=[])
    a = ap.parse_args(argv)
    navne = tuple(a.slaegtsnavn) or SLAEGTSNAVNE
    try:
        ud = json.loads(a.eksport.read_text(encoding="utf-8"))
        if a.find:
            print(json.dumps(find_stykker(ud, a.find)))
            return 0
        if not a.udelad:
            raise EksportFejl("UDELAD_FIL_MANGLER")
        # filen prøves for sig: eksporten selv blev prøvet, da den blev lavet
        ny = udelad(ud, json.loads(a.udelad.read_text(encoding="utf-8")), [p["record_key"] for p in ud["poster"]], navne, a.navnebror)
        efterproev(ud, ny, a.efterproev, a.set_efter, navne, a.navnebror)
        print(json.dumps({"efterproevet": 1}))
    except EksportFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
