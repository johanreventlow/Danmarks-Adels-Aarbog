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
from segment_flok import FORMER, segmenter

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
_FAELLESLED = frozenset({"og", "eller", "el", "samt", "und", "u", "oder"})

#: En linje, der åbner et nyt afsnit.  Et ord fra linjen før samles aldrig med den; en overskrift over to linjer samles som anden tekst.
_AFSNIT = re.compile(r"(?:\*\*)?(?:Stam(?:tavle|række)\.|[A-ZÆØÅ]\.|[IVXL]+\.|[A-ZÆØÅ]\w+ Slægtled\.?)(?:\*\*)?|\{k:af .*")


def _slags(linje: str) -> str:
    """Den skrifttype, hele linjen er sat i (en titel): fed, kursiv, spatieret; ellers ingen."""
    m = re.fullmatch(r"(\*\*).*\*\*|(\{(?:spk?|k):)[^{}]*\}", linje.strip())
    return (m[1] or m[2]) if m else ""


def _deling(foer: str, efter: str) -> tuple[str, str] | None:
    """(ordets begyndelse med bindestreg, næste linjes første ordstykke), hvis linjen slutter midt i et ord, ellers None.
    »1922-« foran et ord er en åben periode; den deles kun, når et ciffer følger."""
    begyndelse, slutning = re.search(r"\S+-$", foer), re.match(r"(\w+)\S*", efter)
    if not begyndelse or not slutning or slutning[1] in _FAELLESLED or begyndelse[0][-2:-1].isdigit() != slutning[1][0].isdigit():
        return None
    return begyndelse[0], slutning[0]


def _er_orddeling(begyndelse: str, slutning: str) -> bool:
    """Bindestregen er kun sat af linjeskiftet: bogstav foran, lille bogstav efter."""
    return begyndelse[-2:-1].isalpha() and slutning[0].islower()


def _saml_orddeling(tekst: str, linjer: dict[int, list[int]], behold: frozenset[str], poster: list[dict]) -> list[int]:
    """Flyt slutningen af hvert delt ord op på linjen før, aldrig ud af en post, og uden for posterne kun mellem linjer med samme
    skrifttype (en titel hører ikke til prosaen før den).  Returnerer de udeladte bindestregers positioner.
    Foran et stort bogstav eller et ciffer bliver bindestregen: »Slesvig-« + »Holsten«, »1612-« + »13«."""
    post = {nr: i for i, p in enumerate(poster) for nr in range(p["linjenumre"][0], p["linjenumre"][1] + 1)}
    trykt = tekst.split("\n")
    afsnit = {nr for nr, linje in enumerate(trykt, 1) if _AFSNIT.fullmatch(linje.strip())}
    udeladt, numre = [], sorted(nr for nr, p in linjer.items() if p)
    for nr, naeste in reversed(list(zip(numre, numre[1:]))):    # nedefra, så et ord over tre linjer også samles
        foerste, anden = linjer[nr], linjer[naeste]
        deling = _deling("".join(tekst[i] for i in foerste), "".join(tekst[i] for i in anden))
        if deling is None or post.get(nr) != post.get(naeste) or naeste in afsnit \
                or (nr not in post and _slags(trykt[nr - 1]) != _slags(trykt[naeste - 1])):
            continue
        begyndelse, slutning = deling
        ord_ = re.search(r"[^\W\d_]+(?:-[^\W\d_]+)*-$", begyndelse)
        if _er_orddeling(begyndelse, slutning) and ord_[0].lower() + re.match(r"\w+", slutning)[0].lower() not in behold:
            udeladt.append(foerste[-1])
            foerste = foerste[:-1]
        linjer[nr], linjer[naeste] = foerste + anden[:len(slutning)], anden[len(slutning):]
    return sorted(udeladt)


def laes_orddeling(fil: Path | None) -> list[str] | None:
    """Listen fra `--saml-orddeling`; None, når valget er slået fra."""
    return json.loads(fil.read_text(encoding="utf-8"))["behold_bindestreg"] if fil else None


def omform(tekst: str, *, behold_bindestreg: list[str] | None = None, poster: list[dict] | None = None) -> dict:
    """Uden `behold_bindestreg` står orddelinger som trykt; en liste (gerne tom) samler dem inden for hver af `poster`."""
    if behold_bindestreg is not None and poster is None:
        raise OmformFejl("ORDDELING_UDEN_POSTER")       # ellers kunne en post få det første ord af overskriften efter den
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
        samlet = _saml_orddeling(tekst, tegn, frozenset(o.lower() for o in behold_bindestreg), poster)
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
            **({} if behold_bindestreg is None else {"samlede_orddelinger": samlet, "behold_bindestreg": behold_bindestreg})}


def postspaend(resultat: dict, poster: list[dict]) -> list[dict]:
    """Hver posts tegnspænd og ordrette tekst, som importkæden projicerer den."""
    ud, markoerer = [], kaede._page_markers(resultat["tekst"])
    for p in poster:
        a, b = resultat["linjespan"][p["linjenumre"][0]][0], resultat["linjespan"][p["linjenumre"][1]][1]
        sider = [p["pdfsider"][0], p["pdfsider"][-1]]
        if "samlede_orddelinger" in resultat:           # var sidste linje kun slutningen af et delt ord, er den flyttet op
            hale = re.search(r"(?:\s|### PAGE \d+ ###\n)*\Z", resultat["tekst"][a:b])
            b = a + hale.start()
            if "#" in hale[0]:
                sider[1] = kaede._page_at(markoerer, b - 1)
        ud.append({"adresse": p["adresse"], "char_from": a, "char_to": b, "pdfsider": sider,
                   **({"linjenumre": p["linjenumre"]} if "samlede_orddelinger" in resultat else {}),
                   "raw_text": kaede.project_rendition(resultat["tekst"][a:b], noise_re=INGEN_STOEJ)[0]})
    return ud


def _ventet_tekst(linjer: list[str], behold: set[str]) -> str:
    """Postens tekst regnet ud af de trykte linjer alene, uden om positionerne: facit til `_saml_orddeling`."""
    s = "\n".join(("\0" if _AFSNIT.fullmatch(linje.strip()) else "") + "".join(linje[i] for i in _tegn(linje)) for linje in linjer if linje.strip())
    i = 0
    while m := re.compile(r"(\S)-\n(?=\w)").search(s, i):
        slutning = re.match(r"\w+", s[m.end():])[0]
        if slutning in _FAELLESLED or m[1].isdigit() != slutning[0].isdigit():
            i = m.end()
            continue
        ord_ = re.search(r"[^\W\d_]*(?:-[^\W\d_]+)*-\Z", s[:m.end() - 1])[0]
        streg = "" if m[1].isalpha() and slutning[0].islower() and (ord_ + slutning).lower() not in behold else "-"
        s, i = s[:m.end() - 2] + streg + s[m.end():], m.start()
    return " ".join(s.replace("\0", "").split())


def _kontroller_raekkefoelge(verificeret: str, resultat: dict, poster: list[dict]) -> list[str]:
    """Bogens tegn står i bogens orden, hvert højst én gang, og en post har kun tegn fra sine egne linjer.  Kun et linjeskift må være
    rykket, og kun hen over hele slutningen af et delt ord; en udeladt bindestreg skal have stået midt i det ord."""
    fejl = []
    kilde = [fra + i for _, fra, antal in resultat["loeb"] for i in range(antal)]
    uden_skift = [i for i in kilde if verificeret[i] != "\n"]
    if any(b <= a for a, b in zip(uden_skift, uden_skift[1:])) or len(set(kilde)) != len(kilde):
        fejl.append("RAEKKEFOELGE")
    udeladt = set(resultat.get("samlede_orddelinger", ()))
    if udeladt & set(kilde):
        fejl.append("ORDDELING_STAAR_ENDNU")
    efter, foer = dict(zip(kilde, kilde[1:])), dict(zip(kilde[1:], kilde))

    def ord_fra(i: int | None, naeste: dict[int, int], moenster: str) -> str:
        ud = ""
        while i is not None and re.match(moenster, verificeret[i]):
            ud, i = ud + verificeret[i], naeste.get(i)
        return ud

    for n, i in enumerate(kilde):
        if verificeret[i] != "\n":
            continue
        k = n - 1
        while k >= 0 and kilde[k] > i and not verificeret[kilde[k]].isspace():
            k -= 1
        fejler = (k >= 0 and kilde[k] > i) or (n + 1 < len(kilde) and kilde[n + 1] < i)
        if k < n - 1:                                   # rykket: linjen slutter med bindestreg, og hele ordstykket er flyttet
            streg = re.search(r"-(?:\}|\*\*)*\Z", verificeret[max(0, i - 12):i])
            sidste = verificeret[kilde[k]] if k >= 0 and streg and kilde[k] < max(0, i - 12) + streg.start() else ""
            if k >= 1 and verificeret[kilde[k]] == "-":
                sidste = verificeret[kilde[k - 1]]
            slutning = ord_fra(kilde[k + 1], efter, r"\w")
            fejler |= bool(_AFSNIT.fullmatch(verificeret[i + 1:].split("\n", 1)[0].strip())) or not streg or slutning in _FAELLESLED or sidste.isdigit() != slutning[:1].isdigit() \
                or (n + 1 < len(kilde) and not verificeret[kilde[n + 1]].isspace())
        if fejler:
            fejl.append(f"LINJESKIFT {i}")
    behold = {o.lower() for o in resultat.get("behold_bindestreg", ())}
    for i in sorted(udeladt):
        slut = re.match(r"-(?:\}|\*\*)*\n", verificeret[i:i + 12])
        f = max((j for j in range(max(0, i - 12), i) if j in efter), default=None)
        e = efter.get(f)
        if verificeret[i] != "-" or not slut or e is None or e < i + slut.end():
            fejl.append(f"ORDDELING {i}")
            continue
        begyndelse, slutning = ord_fra(f, foer, r"[^\W\d_]|-")[::-1], ord_fra(e, efter, r"\w")
        if not verificeret[f].isalpha() or not slutning[:1].islower() or slutning in _FAELLESLED \
                or f"{begyndelse}-{slutning}".lower() in behold:
            fejl.append(f"ORDDELING {i}")
    linjestart = [0, *(m.end() for m in re.finditer("\n", verificeret))]
    kilde_af = {til + i: fra + i for til, fra, antal in resultat["loeb"] for i in range(antal)}
    trykt = verificeret.split("\n")
    for p in poster if "samlede_orddelinger" in resultat else ():
        fra, til = p["linjenumre"]
        if " ".join(p["raw_text"].split()) != _ventet_tekst([trykt[nr - 1] for nr in range(fra, til + 1) if nr in resultat["linjespan"]], behold):
            fejl.append(f"ORDDELING_UVENTET {p['adresse']}")
        a, b = linjestart[p["linjenumre"][0] - 1], (linjestart + [len(verificeret)])[p["linjenumre"][1]]
        if any(not a <= kilde_af.get(i, a) < b for i in range(p["char_from"], p["char_to"])):
            fejl.append(f"FREMMED_TEKST {p['adresse']}")
    return fejl


def kontroller(verificeret: str, resultat: dict, poster: list[dict]) -> list[str]:
    """Alt, der ikke passer: positioner, og hver post fundet på samme måde som i importkæden."""
    fejl = []
    tekst, daekket, slut = resultat["tekst"], [], 0
    for til, fra, antal in resultat["loeb"]:
        if til < slut or antal < 1 or tekst[til:til + antal] != verificeret[fra:fra + antal]:
            fejl.append(f"LOEB {til}")
        daekket.append(tekst[slut:til])
        slut = til + antal
    daekket.append(tekst[slut:])
    if not re.fullmatch(r"(?:### PAGE \d+ ###\n)*", "".join(daekket)):
        fejl.append("TEGN_UDEN_KILDE")
    fejl += _kontroller_raekkefoelge(verificeret, resultat, poster)
    med = {i for _, fra, antal in resultat["loeb"] for i in range(fra, fra + antal)}
    med |= set(resultat.get("samlede_orddelinger", ()))
    position, pdf = 0, None
    for nr, linje in enumerate(verificeret.split("\n"), 1):
        if linje.startswith("#pdfside "):
            pdf = int(linje.split()[1])
        rest = "".join(t for i, t in enumerate(linje, position) if i not in med)
        if not linje.startswith("#") and resultat["sidekort"].get(pdf) is not None and not _KUN_MARKERING.fullmatch(rest):
            fejl.append(f"TABT_TEGN linje={nr}")
        if nr in resultat["linjespan"] and position + len(linje) < len(verificeret) and position + len(linje) not in med:
            fejl.append(f"TABT_LINJESKIFT linje={nr}")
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
    ap.add_argument("--form", choices=sorted(FORMER), default="klassisk", help="stamtavlens opsætning (segment_flok.py)")
    ap.add_argument("--rettelser", type=Path, help="trykfejl i bogens henvisninger (segment_flok.py)")
    ap.add_argument("--saml-orddeling", type=Path, help='saml delte ord; JSON {"behold_bindestreg": [ord med ægte bindestreg]}')
    ap.add_argument("--ud-mappe", type=Path, help="skriv kildetekst.txt og kildetekst.json (kun i en gitignoreret mappe)")
    ap.add_argument("--facit", type=Path, help="låste tal; enhver forskel giver exit 1")
    a = ap.parse_args(argv)
    verificeret = a.kilde.read_bytes().decode("utf-8")
    behold = laes_orddeling(a.saml_orddeling)
    ekstra = json.loads(a.ekstra.read_text(encoding="utf-8"))["poster"] if a.ekstra else []
    try:
        if behold is None:
            r = omform(verificeret)
        stamraekke = segmenter(verificeret, a.form, json.loads(a.rettelser.read_text(encoding="utf-8")) if a.rettelser else None)
        poster = sorted(ekstra + stamraekke["poster"], key=lambda p: p["linjenumre"])
        if behold is not None:
            r = omform(verificeret, behold_bindestreg=behold, poster=poster)
    except OmformFejl as fejl:
        print(fejl, file=sys.stderr)
        return 1
    poster = postspaend(r, poster)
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
