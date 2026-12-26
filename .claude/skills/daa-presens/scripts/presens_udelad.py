#!/usr/bin/env python3
"""Holder en slettet person ude af en præsenslistes eksport, efter valgene i `udelad.json`.  Skriver ikke i nogen database.

  presens_udelad.py importklar.json --find <noegle>
  presens_udelad.py importklar.json --udelad udelad.json --efterproev <fil> [--set-efter <record_key>]
                    [--navnebror <record_key>] [--slaegtsnavn <navn>]

`udelad.json` (`daa-presens-udelad/1`) er {format, udgave, tekst_sha256, poster, personer, stykker, daekkede}.  `stykker` bliver til
`[udeladt]`, `daekkede` til `█` med samme længde; positionerne er i eksportens tekst, og til er eksklusiv.  `importklar.json` er her
eksporten UDEN `--udelad`.

Hellere et stop for meget end et spor for lidt.  Bagefter standser disse altid: det fulde navn (`FULDT_NAVN`, kun `--navnebror` slipper
det igennem), personens fulde datoer i den post, personen stod i (`DATO`), et stykke, der ikke tager hele ordet med (`STYKKE`), og i en
færdig fil personens nøgle (`NOEGLE`).  Alt andet, der ligner, ses efter og godkendes med `--set-efter` (`GENNEMSYN`), og det gør hver
post, der er taget et stykke ud af.  Udskrift er kun nøgler, positioner og fejlkoder.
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
NAVNE = {"navn", "kaldenavn", "andet_kaldenavn", "foedenavn"}
STOP = ("FULDT_NAVN", "DATO", "STYKKE", "NOEGLE")
NOTER = {"trykfejl", "rettelser"}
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
    ny["udeladt"] = {"poster": [k for k in poster if k in vaek], "personer": sorted(personer), "valgte": sorted(vaek | valgte),
                     "foer_sha256": kontrolsum(ud)}
    fund = _fund(ud, ny["udeladt"], _haystack(ny), _tekst_af(ny), slaegtsnavne)
    # det, parseren ikke har læst (en skilsmisse, forældre, en omtale i prosa), kan kun ses i teksten
    fund["GENNEMSYN"].update(k for k in _tekst_af(ny) if stykker.get(k) or daekkede.get(k))
    for n in sorted(valgte - vaek):
        k = post_for[n]
        if _for_kort(ud, poster[k], n, [*(stykker.get(k) or []), *(daekkede.get(k) or [])]):
            fund["STYKKE"].add(k)
    try:
        _meld(fund, set_efter, navnebroedre)
    except EksportFejl as e:
        e.gennemsyn = {p["record_key"]: p["tekst"] for p in ny["poster"] if any(p["record_key"] in v for v in fund.values())}
        raise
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


def _delt(ord_: str) -> str:
    """Ordet, også når det er spatieret eller delt med bindestreg (»A n n a«, »Anne-Marie« for Annemarie)."""
    return r"[\s\-‐‑]*".join(map(re.escape, ord_))


def _moenster(led: list[str], mellem: str = r"[\W_]+") -> str:
    return r"(?<!\w)" + mellem.join(map(re.escape, led)) + r"(?:['’]?s)?(?!\w)"


def _i_et_navn(kaldenavne: list[str]) -> str:
    """Det, der kan stå mellem to led i et fuldt navn: en parentes, en titel eller personens eget kaldenavn."""
    ord_ = "|".join([f"(?i:{TITEL})", *map(re.escape, kaldenavne)])
    # mellemrummet før en parentes må ikke selv tage parenteser, og højst otte led: ellers vokser tiden eksponentielt
    return rf"(?:(?:[^\w()]|_)*\([^()]{{0,60}}\)|[\W_]+(?:{ord_})){{0,8}}[\W_]+"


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


def _naale(foer: dict, udeladt: dict, slaegtsnavne) -> tuple[set[str], dict[str, str]]:
    """(fulde navne, der altid standser; mønster → `navn` eller `andet` for ord, årstal og steder, et menneske skal se).

    Det fulde navn prøves kun for dem, der selv er taget ud.  En forælder eller ægtefælle, der blot stod i en udeladt post, kan have
    sin egen post, så de giver kun fund til gennemsyn."""
    personer, valgte = set(udeladt["personer"]), set(udeladt["valgte"])
    slaegt = {x for n in slaegtsnavne for x in _ord_i(n)}
    fulde: set[str] = set()
    se: dict[str, str] = {}

    def vaerdi(v) -> None:
        if isinstance(v, str) and v not in ("sst.", "") and (led := _ord_i(v)) and not (len(led) == 1 and len(led[0]) < 2):
            for x in [led, *([y] for y in led if re.fullmatch(r"\d{4}", y))]:
                se.setdefault(_moenster(x), "andet")

    for p in foer["poster"]:
        for q in p["personer"]:
            if q["noegle"] not in personer:
                continue
            samlet = [(a["type"], _ord_i(re.sub(r"[-‐‑]", "", a["vaerdi"]))) for a in q["paastande"] if a["type"] in NAVNE]
            foedenavne = [x for t, led in samlet if t == "foedenavn" for x in led]
            mellem = _i_et_navn([x for t, led in samlet if t.endswith("kaldenavn") for x in led])
            for a in q["paastande"]:
                if a["type"] in NAVNE:
                    hele = {*_ord_i(a["vaerdi"]), *_ord_i(re.sub(r"[-‐‑]", "", a["vaerdi"]))}
                    se.update({rf"(?<!\w){_delt(x)}(?:['’]?s)?(?!\w)": "navn" for x in hele if len(x) > 1 and x not in slaegt})
                for k in ("trykt", "vaerdi", "date_min", "date_max", "sted", "sted_trykt", "sogn"):
                    if a["type"] not in NAVNE or k not in ("trykt", "vaerdi"):
                        vaerdi(a.get(k))
            for t, led in samlet:
                if t != "navn" or q["noegle"] not in valgte:
                    continue
                fornavne = [x for x in led if x not in slaegt and x not in foedenavne]
                former = [led, fornavne, *([*fornavne, n] for n in [*slaegt, *foedenavne])]
                if q["rolle"] != "post" and len(led) > 2:
                    former.append(led[:-1])         # en ægtefælle eller forælder: det sidste ord er som regel slægtsnavnet
                fulde.update(r"(?<!\w)" + mellem.join(map(_delt, x)) + r"(?:['’]?s)?(?!\w)" for x in former if len(x) > 1 and set(x) - slaegt)
    for x in foer["relationer"]:
        if x["fra"] in personer or x["til"] in personer:
            for k in ("trykt", "date_min", "date_max", "sted", "sogn", "skilt_trykt"):
                vaerdi(x.get(k))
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


def _haystack(ud: dict) -> list[tuple[str, str, bool]]:
    """(record_key, tekst, er det en note?) for alt i en eksport."""
    return [(p["record_key"], t, k in NOTER) for p in ud["poster"] for k, v in p.items() if k not in _MASKINE for t in _tekster(v)] + [
        (r["fra"], t, False) for r in ud["relationer"] for t in _tekster({k: v for k, v in r.items() if k != "type"})]


def _tekst_af(ud: dict) -> dict[str, str]:
    return {p["record_key"]: p["tekst"] for p in ud["poster"]}


def _forklaret(foer: dict, udeladt: dict) -> dict[tuple[str, str], list[str]]:
    """(record_key, `navn`|`andet`) → de ordret trykte ord, der er postens ejers egne.

    To med hver sin post er som regel to mennesker, og navnebroderens navn, titel og fødested er hans.  Kan de være født samme dag,
    eller mangler en af datoerne, kan det være den samme, og så forklarer posten intet.  En, der kun er nævnt i en andens post, kan være
    den udeladte selv og forklarer intet; er den udeladte kun nævnt, forklarer ingen noget."""
    if set(udeladt["valgte"]) - set(udeladt["poster"]):
        return {}
    ud: dict[tuple[str, str], list[str]] = {}

    def foedt(q: dict) -> set[tuple]:
        return {(a["date_min"], a.get("date_max") or a["date_min"]) for a in q["paastande"] if a["type"] == "fødsel" and a.get("date_min")}
    udeladte = [foedt(q) for p in foer["poster"] for q in p["personer"] if q["noegle"] in udeladt["valgte"]]

    def en_anden(q: dict) -> bool:
        """Kun kendte fødselsdatoer, der ikke kan være den samme, viser, at det er to mennesker; en ukendt dato viser intet."""
        egne = foedt(q)
        return bool(egne) and all(x and not any(a <= d and c <= b for a, b in egne for c, d in x) for x in udeladte)
    for p in foer["poster"]:
        if p["record_key"] in udeladt["poster"]:
            continue
        if any(q["noegle"] == p["record_key"] and not en_anden(q) for q in p["personer"]):
            continue
        for q in p["personer"]:
            if q["noegle"] != p["record_key"]:
                continue
            for art, typer in (("navn", NAVNE), ("andet", {"fødsel", "død", "titel"})):
                alle = {_norm(a[k]) for a in q["paastande"] if a["type"] in typer and a["grundlag"] == "ordret"
                        for k in ("trykt", "sted_trykt", "sogn") if isinstance(a.get(k), str) and a[k] not in ("sst.", "")}
                # kaldenavnet inde i navnet tæller ikke to gange
                ud[p["record_key"], art] = [v for v in alle if not any(v != x and v in x for x in alle)]
        vielser = {_norm(x["trykt"]) for x in foer["relationer"] if x["type"] == "ægteskab" and x["fra"] == p["record_key"] and x.get("trykt")}
        ud.setdefault((p["record_key"], "andet"), []).extend(sorted(vielser))
    return ud


def _uforklaret(moenster: re.Pattern, tekst: str, egne: list[str]) -> bool:
    """Står det flere gange i postens tekst, end ejeren selv bærer det?"""
    if not (antal := len(moenster.findall(tekst))):
        return False
    glat = _glat(tekst)             # bogens mellemrum og linjeskift kan være andre i det trykte navn end i postens tekst
    return antal > sum(len(moenster.findall(v)) for v in egne if _glat(v) in glat)


def _fund(foer: dict, udeladt: dict, haystack: list[tuple[str, str, bool]], tekst_af: dict[str, str], slaegtsnavne) -> dict[str, set[str]]:
    """Fejlkode → poster.  Prøverne er uafhængige, så det ene fund ikke skjuler det andet.

    I postens tekst tælles der.  Et andet felt er læst ud af teksten, så et ord, der også står dér, er allerede talt; et ord, der
    ikke gør, er et fund.  En note er skrevet til og prøves altid for sig."""
    datoer = {k: [re.compile(x) for x in sorted(v)] for k, v in _datoer(foer, udeladt).items()}
    datoer["fil"] = [x for v in datoer.values() for x in v]
    fulde, se = _naale(foer, udeladt, slaegtsnavne)
    fulde, se = [re.compile(x) for x in sorted(fulde)], [(re.compile(x), art) for x, art in sorted(se.items())]
    forklaret = _forklaret(foer, udeladt)
    ud: dict[str, set[str]] = {k: set() for k in (*STOP, "GENNEMSYN")}

    def former(t: str) -> set[str]:
        # både som skrevet og som parseren læser det; hver for sig, så slutningen af den ene ikke danner et navn med den anden
        return {_norm(t), _norm(flad(t))}
    postens = {k: former(t) for k, t in tekst_af.items()}
    for noegle, t, note in haystack:
        f = former(t)
        if any(m.search(x) for m in fulde for x in f):
            ud["FULDT_NAVN"].add(noegle)
        if any(m.search(x) for m in datoer.get(noegle, []) for x in f):
            ud["DATO"].add(noegle)
        if f == postens.get(noegle):
            rammer = any(_uforklaret(m, x, forklaret.get((noegle, art), [])) for m, art in se for x in f)
        else:
            rammer = any(m.search(x) and (note or not any(map(m.search, postens.get(noegle, ())))) for m, _ in se for x in f)
        if rammer:
            ud["GENNEMSYN"].add(noegle)
    return ud


def _meld(fund: dict[str, set[str]], set_efter, navnebroedre=()) -> None:
    for kode in STOP:
        if poster := fund.get(kode, set()) - (set(navnebroedre) if kode == "FULDT_NAVN" else set()):
            raise EksportFejl(f"UDELADT_STAAR_STADIG:{kode}:" + ",".join(sorted(poster)))
    if rest := fund["GENNEMSYN"] - set(set_efter):
        raise EksportFejl("UDELADT_STAAR_STADIG:GENNEMSYN:" + ",".join(sorted(rest)))


def _i_filen(v, noegle: str = "fil", note: bool = False):
    """(record_key, tekst, er det en note?) for hver værdi og hver nøgle i en JSON-fil."""
    if isinstance(v, str):
        yield noegle, v, note
    elif isinstance(v, list):
        for x in v:
            yield from _i_filen(x, noegle, note)
    elif isinstance(v, dict):
        egen = next((str(v[k]) for k in ("record_key", "noegle", "id") if "#" in str(v.get(k))), noegle)
        noegle = egen.split("/")[0]
        for k, x in v.items():
            yield noegle, str(k), note
            # en maskinværdi er en nøgle (»L1#a«) eller med småt; et navn på det sted er en fejl og skal ses
            if k not in _MASKINE or not isinstance(x, str) or re.search(r"\s", x) or not ("#" in x or x == x.lower() or x == noegle):
                yield from _i_filen(x, noegle, note or k in NOTER)


def _uden_udeladt(v, udeladt: dict):
    """Filen uden eksportens egen liste over de udeladte nøgler."""
    if isinstance(v, dict):
        return {k: _uden_udeladt(x, udeladt) for k, x in v.items() if not (k == "udeladt" and x == udeladt)}
    return [_uden_udeladt(x, udeladt) for x in v] if isinstance(v, list) else v


def efterproev(foer: dict, ud: dict, fil: Path, set_efter=(), slaegtsnavne=SLAEGTSNAVNE, navnebroedre=()) -> None:
    """Samme prøve på en færdig JSON- eller JSONL-fil, fx planen eller manifestet.  Arket (HTML) er lavet af planen; prøv den."""
    if not ud.get("udeladt"):
        raise EksportFejl("UDELAD_INGEN_VALGT")
    if "fil" in navnebroedre:
        raise EksportFejl("UDELAD_UKENDT")          # et navn uden en post kan ingen sige god for
    raa = Path(fil).read_text(encoding="utf-8")
    try:
        indhold = json.loads(raa)
    except ValueError:
        try:
            indhold = [json.loads(x) for x in raa.splitlines() if x.strip()]
        except ValueError:
            raise EksportFejl("UDELAD_FIL_IKKE_JSON") from None
    indhold = _uden_udeladt(indhold, ud["udeladt"])
    fund = _fund(foer, ud["udeladt"], list(_i_filen(indhold)), _tekst_af(ud), slaegtsnavne)
    noegler = [k for k in ud["udeladt"]["personer"] if re.search(re.escape(k) + r"(?!\w)", json.dumps(indhold, ensure_ascii=False))]
    fund["NOEGLE"].update(noegler)
    _meld(fund, set_efter, navnebroedre)


# ---------------------------------------------------------------- find stykkerne

def _vaerdier(ud: dict, post: dict, noegle: str) -> list[tuple[str, bool]]:
    """(trykt værdi, skal den findes i teksten?) for en person, der er nævnt i posten.  Et sted kan være udledt af en anden post."""
    q = next(q for q in post["personer"] if q["noegle"] == noegle)
    vielser = [x for x in ud["relationer"] if x["type"] == "ægteskab" and (x["fra"], x["til"]) == (post["record_key"], noegle)]
    alle = [(a["trykt"], True) for a in q["paastande"] if a["grundlag"] == "ordret"] + [(x["trykt"], True) for x in vielser]
    alle += [(x.get(k), False) for x, k in [(a, "sted_trykt") for a in q["paastande"]] + [(a, "sogn") for a in q["paastande"]]
             + [(x, k) for x in vielser for k in ("sted", "sogn", "skilt_trykt")]]
    return [(v, krav) for v, krav in alle if v and v != "sst." and _glat(v)]


def _steder(tekst: str, v: str) -> list[tuple[int, int]]:
    glat = _glat(v)
    moenster = r"[\s°]*".join(map(re.escape, glat))
    moenster = (r"(?<!\w)" if glat[0].isalnum() else "") + moenster + (r"(?!\w)" if glat[-1].isalnum() else "")
    return [(m.start(1), m.end(1)) for m in re.finditer(f"(?=({moenster}))", tekst)]


def _saml(stykker) -> list[list[int]]:
    ud: list[list[int]] = []
    for fra, til in sorted(stykker):
        if ud and fra <= ud[-1][1]:
            ud[-1][1] = max(ud[-1][1], til)
        else:
            ud.append([fra, til])
    return ud


def _for_kort(ud: dict, post: dict, noegle: str, stykker) -> bool:
    """Er en af personens trykte værdier slet ikke taget med, eller kun halvt (»* 9. sept.« står tilbage)?"""
    samlet = _saml(stykker)
    for v, krav in _vaerdier(ud, post, noegle):
        steder = _steder(post["tekst"], v)
        hele = [x for x in steder if any(a <= x[0] and x[1] <= b for a, b in samlet)]
        if krav and steder and not hele or any(x not in hele and any(a < x[1] and x[0] < b for a, b in samlet) for x in steder):
            return True
    return False


def find_stykker(ud: dict, noegle: str) -> dict[str, list]:
    """Personens trykte ord i posten.  Står en værdi ikke netop én gang, sættes stykket i hånden ud fra bogen."""
    if "udeladt" in ud:
        raise EksportFejl("UDELAD_ALLEREDE_UDELADT")        # positionerne ville være forskudt; lav eksporten uden --udelad
    post = next((p for p in ud["poster"] if any(q["noegle"] == noegle for q in p["personer"])), None)
    if not post:
        raise EksportFejl("UDELAD_UKENDT")
    fundet: list[tuple[int, int]] = []
    for v, krav in _vaerdier(ud, post, noegle):
        steder = _steder(post["tekst"], v)
        if len(steder) > 1 or krav and not steder:
            raise EksportFejl(f"UDELAD_FLERTYDIG:{noegle}")
        fundet += steder
    return {post["record_key"]: _saml(fundet)} if fundet else {}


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
