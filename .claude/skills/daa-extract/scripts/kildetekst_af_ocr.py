#!/usr/bin/env python3
"""Omform en verificeret OCR-tekst med markeringer til importkædens kildetekst (`### PAGE n ###`) med positionstabel.

  kildetekst_af_ocr.py verificeret-samlet.txt [--ekstra poster.json] [--ud-mappe MAPPE] [--facit facit.json]

Linjerne står, som de er trykt; kun markeringerne (`{sp:}`, `{spk:}`, `{k:}`, `**`) og `#`-linjerne fjernes.  Importkæden
samler linjerne med mellemrum, så et ord delt over to linjer bliver til »Do- rothea«.  Med `--saml-orddeling` flyttes ordets
slutning op til begyndelsen, også hen over et sideskift, og bindestregen udelades foran et lille bogstav; filen nævner de ord,
der alligevel har en ægte bindestreg.  Trykte
sidetal flyttes til `sidekort`.  En planche beholder sin sidemarkør, men billedteksten udelades og tælles: den kan stå midt
i en post og hører til billedsporet.

Positionstabellen er løb `[til, fra, antal]`: `antal` tegn fra position `til` i kildeteksten er de samme tegn fra position
`fra` i den verificerede tekst.  Alt uden for løbene er indsatte sidemarkører.

Kontrollen bruger importkædens egen projektion (`build_source_evidence_manifest.project_rendition`), ikke segmenteringens:
hver post skal kunne findes ordret, i rækkefølge og på de rigtige sider.  Hvert tegn i kilden, der ikke er med, skal være en
markering, en `#`-linje eller billedtekst.  `--ekstra` er poster uden for stamrækken, afgrænset i hånden
(`{"poster": [{adresse, linjenumre, pdfsider}]}`).  Stdout er kun antal og kontrolsummer.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

import build_source_evidence_manifest as kaede
from private_io import write_private_replace
from segment_flok import segmenter

_AABN = re.compile(r"\{(?:sp|spk|k):")
_KUN_MARKERING = re.compile(r"(?:\{(?:sp|spk|k):|\}|\*\*)*")
#: Teksten har ingen sidehoveder tilbage, så ingen linje må fjernes som støj.
INGEN_STOEJ = re.compile(r"(?!)")


class OmformFejl(ValueError):
    pass


def _tegn(linje: str) -> list[int]:
    """Positionerne i linjen, der er bogens egne tegn."""
    ud, i, dybde = [], 0, 0
    while i < len(linje):
        if m := _AABN.match(linje, i):
            dybde, i = dybde + 1, m.end()
        elif linje[i] == "}" and dybde:
            dybde, i = dybde - 1, i + 1
        elif linje.startswith("**", i):
            i += 2
        elif linje[i] in "{}":
            raise OmformFejl("UKENDT_MARKERING")
        else:
            ud.append(i)
            i += 1
    if dybde:
        raise OmformFejl("UAFSLUTTET_MARKERING")
    return ud


#: »Konferens- og Landraad«: her er bindestregen ikke en orddeling.
_FAELLESLED = frozenset({"og", "eller", "samt", "und"})


def _saml_orddeling(tekst: str, linjer: dict[int, list[int]], behold: frozenset[str]) -> list[int]:
    """Flyt slutningen af hvert delt ord op på linjen før.  Returnerer positionerne på de udeladte bindestreger.
    Bindestregen udelades kun mellem et bogstav og et lille bogstav: »Slesvig-« + »Holsten« og »1612-« + »13« beholder den."""
    udeladt, numre = [], sorted(nr for nr, p in linjer.items() if p)
    for nr, naeste in reversed(list(zip(numre, numre[1:]))):    # nedefra, så et ord over tre linjer også samles
        foerste, anden = linjer[nr], linjer[naeste]
        begyndelse = re.search(r"\S+-$", "".join(tekst[i] for i in foerste))
        slutning = re.match(r"(\w+)\S*", "".join(tekst[i] for i in anden))
        if not begyndelse or not slutning or slutning[1] in _FAELLESLED:
            continue
        ord_ = re.search(r"[^\W\d_]+(?:-[^\W\d_]+)*-$", begyndelse[0])
        if ord_ and slutning[1][0].islower() and f"{ord_[0]}{slutning[1]}".lower() not in behold:
            udeladt.append(foerste[-1])
            foerste = foerste[:-1]
        linjer[nr], linjer[naeste] = foerste + anden[:slutning.end()], anden[slutning.end():]
    return sorted(udeladt)


def laes_orddeling(fil: Path | None) -> list[str] | None:
    """Listen fra `--saml-orddeling`; None, når valget er slået fra."""
    return json.loads(fil.read_text(encoding="utf-8"))["behold_bindestreg"] if fil else None


def omform(tekst: str, *, behold_bindestreg: list[str] | None = None) -> dict:
    """Uden `behold_bindestreg` står orddelinger som trykt; en liste (gerne tom) samler dem."""
    if "\r" in tekst or "### PAGE" in tekst:
        raise OmformFejl("KILDEFORMAT")
    linjer = tekst.split("\n")
    sidekort: dict[int, str | None] = {}
    pdf = None
    for linje in linjer:
        if linje.startswith("#pdfside "):
            pdf = int(linje.split()[1])
            if pdf in sidekort or (sidekort and pdf <= max(sidekort)):
                raise OmformFejl("SIDER_UDE_AF_ORDEN")
            sidekort[pdf] = None
        elif linje.startswith("#side "):
            if pdf is None or sidekort[pdf] is not None:
                raise OmformFejl("SIDETAL")
            sidekort[pdf] = linje[len("#side "):].strip() or None
    tegn: dict[int, list[int]] = {}                     # linjenummer -> bogens tegn som positioner i den verificerede tekst
    samlet: list[int] = []
    if behold_bindestreg is not None:
        side, start = None, 0
        for nr, linje in enumerate(linjer, 1):
            if linje.startswith("#pdfside "):
                side = int(linje.split()[1])
            elif not linje.startswith("#") and sidekort.get(side) is not None:
                try:
                    tegn[nr] = [start + i for i in _tegn(linje)]
                except OmformFejl as fejl:
                    raise OmformFejl(f"{fejl} linje={nr}") from None
            start += len(linje) + 1
        samlet = _saml_orddeling(tekst, tegn, frozenset(o.lower() for o in behold_bindestreg))
    ud: list[str] = []
    loeb: list[list[int]] = []
    linjespan: dict[int, tuple[int, int]] = {}          # linjenummer -> tegnspænd i kildeteksten
    til = fra = 0
    udeladt = 0
    pdf = None

    def kopier(position: int) -> None:
        nonlocal til
        if loeb and loeb[-1][0] + loeb[-1][2] == til and loeb[-1][1] + loeb[-1][2] == position:
            loeb[-1][2] += 1
        else:
            loeb.append([til, position, 1])
        ud.append(tekst[position])
        til += 1

    for nr, linje in enumerate(linjer, 1):
        if linje.startswith("#pdfside "):
            pdf = int(linje.split()[1])
            markoer = f"### PAGE {pdf} ###\n"
            ud.append(markoer)
            til += len(markoer)
        elif linje.startswith("#"):
            if not linje.startswith(("#side ", "#hoved")):
                raise OmformFejl(f"UKENDT_LINJEMARKERING linje={nr}")
        elif pdf is None:
            if linje.strip():
                raise OmformFejl(f"TEKST_UDEN_SIDE linje={nr}")
        elif sidekort[pdf] is None:
            udeladt += bool(linje.strip())
        else:
            start = til
            try:
                positioner = tegn[nr] if nr in tegn else [fra + i for i in _tegn(linje)]
            except OmformFejl as fejl:
                raise OmformFejl(f"{fejl} linje={nr}") from None
            for i in positioner:
                kopier(i)
            linjespan[nr] = (start, til)
            if fra + len(linje) < len(tekst):
                kopier(fra + len(linje))                # linjeskiftet
        fra += len(linje) + 1
    return {"tekst": "".join(ud), "loeb": loeb, "sidekort": sidekort, "linjespan": linjespan, "udeladte_linjer": udeladt,
            **({} if behold_bindestreg is None else {"samlede_orddelinger": samlet})}


def postspaend(resultat: dict, poster: list[dict]) -> list[dict]:
    """Hver posts tegnspænd og ordrette tekst, som importkæden projicerer den."""
    ud = []
    for p in poster:
        a, b = resultat["linjespan"][p["linjenumre"][0]][0], resultat["linjespan"][p["linjenumre"][1]][1]
        while resultat.get("samlede_orddelinger") and b > a and resultat["tekst"][b - 1].isspace():
            b -= 1                                      # sidste linje var kun slutningen af et delt ord og er flyttet op
        ud.append({"adresse": p["adresse"], "char_from": a, "char_to": b, "pdfsider": [p["pdfsider"][0], p["pdfsider"][-1]],
                   "raw_text": kaede.project_rendition(resultat["tekst"][a:b], noise_re=INGEN_STOEJ)[0]})
    return ud


def kontroller(verificeret: str, resultat: dict, poster: list[dict]) -> list[str]:
    """Alt, der ikke passer: positioner, og hver post fundet på samme måde som i importkæden."""
    fejl = []
    tekst, daekket, slut = resultat["tekst"], [], 0
    for til, fra, antal in resultat["loeb"]:
        if til < slut or tekst[til:til + antal] != verificeret[fra:fra + antal]:
            fejl.append(f"LOEB {til}")
        daekket.append(tekst[slut:til])
        slut = til + antal
    daekket.append(tekst[slut:])
    if not re.fullmatch(r"(?:### PAGE \d+ ###\n)*", "".join(daekket)):
        fejl.append("TEGN_UDEN_KILDE")
    med = {i for _, fra, antal in resultat["loeb"] for i in range(fra, fra + antal)}
    samlet = set(resultat.get("samlede_orddelinger", ()))
    if any(not re.match(r"-(?:\}|\*\*)*\n", verificeret[i:i + 12]) for i in samlet):
        fejl.append("ORDDELING")                        # kun en bindestreg, der slutter linjen, må udelades
    med |= samlet
    position, pdf = 0, None
    for nr, linje in enumerate(verificeret.split("\n"), 1):
        if linje.startswith("#pdfside "):
            pdf = int(linje.split()[1])
        rest = "".join(t for i, t in enumerate(linje, position) if i not in med)
        if not linje.startswith("#") and resultat["sidekort"].get(pdf) is not None and not _KUN_MARKERING.fullmatch(rest):
            fejl.append(f"TABT_TEGN linje={nr}")
        position += len(linje) + 1
    projektion, offsets = kaede.project_rendition(tekst, noise_re=INGEN_STOEJ)
    markoerer, cursor = kaede._page_markers(tekst), 0
    for p in poster:
        start = projektion.find(p["raw_text"], cursor)
        if not p["raw_text"] or start < 0:
            fejl.append(f"IKKE_FUNDET {p['adresse']}")
            continue
        cursor = start + len(p["raw_text"])
        a, b = offsets[start], offsets[cursor - 1] + 1
        if [a, b] != [p["char_from"], p["char_to"]]:
            fejl.append(f"SPAEND {p['adresse']}")
        if [kaede._page_at(markoerer, a), kaede._page_at(markoerer, b - 1)] != p["pdfsider"]:
            fejl.append(f"SIDER {p['adresse']}")
    return fejl


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("kilde", type=Path)
    ap.add_argument("--ekstra", type=Path, help="poster uden for stamrækken, afgrænset i hånden")
    ap.add_argument("--saml-orddeling", type=Path, help='saml delte ord; JSON {"behold_bindestreg": [ord med ægte bindestreg]}')
    ap.add_argument("--ud-mappe", type=Path, help="skriv kildetekst.txt og kildetekst.json (kun i en gitignoreret mappe)")
    ap.add_argument("--facit", type=Path, help="låste tal; enhver forskel giver exit 1")
    a = ap.parse_args(argv)
    verificeret = a.kilde.read_bytes().decode("utf-8")
    try:
        r = omform(verificeret, behold_bindestreg=laes_orddeling(a.saml_orddeling))
    except OmformFejl as fejl:
        print(fejl, file=sys.stderr)
        return 1
    stamraekke = segmenter(verificeret)
    ekstra = json.loads(a.ekstra.read_text(encoding="utf-8"))["poster"] if a.ekstra else []
    poster = postspaend(r, sorted(ekstra + stamraekke["poster"], key=lambda p: p["linjenumre"]))
    fejl = kontroller(verificeret, r, poster) + [f"ULAEST linje={i}" for i in stamraekke["ulaeste"]]
    rapport = {
        "kilde_sha256": hashlib.sha256(verificeret.encode("utf-8")).hexdigest(),
        "kildetekst_sha256": hashlib.sha256(r["tekst"].encode("utf-8")).hexdigest(),
        "tegn": len(r["tekst"]), "sider": len(r["sidekort"]), "poster": len(poster), "ekstra_poster": len(ekstra),
        "plancher": [s for s, trykt in r["sidekort"].items() if trykt is None], "udeladte_linjer": r["udeladte_linjer"],
        **({"samlede_orddelinger": len(r["samlede_orddelinger"])} if a.saml_orddeling else {})}
    print(json.dumps(rapport, ensure_ascii=False, indent=1))
    if not poster:
        fejl.append("INGEN_POSTER")
    if a.facit and json.loads(a.facit.read_text(encoding="utf-8")) != rapport:
        fejl.append("FACIT_AFVIGER")
    if fejl:
        print(f"KONTROL_FEJLER {fejl}", file=sys.stderr)
        return 1
    if a.ud_mappe:
        write_private_replace(a.ud_mappe / "kildetekst.txt", r["tekst"])
        write_private_replace(a.ud_mappe / "kildetekst.json", json.dumps(
            {"rapport": rapport, "sidekort": r["sidekort"], "loeb": r["loeb"], "poster": poster}, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
