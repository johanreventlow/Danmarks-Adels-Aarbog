#!/usr/bin/env python3
"""Gør én parset præsensliste klar til import: kildeposter, personer, påstande og relationer.  Skriver ikke i nogen database.

  presens_eksport.py poster.json --sammenligning sammenligning.json --pdf-sha256 <sha> --ud importklar.json
                     [--udelad udelad.json [--set-efter <record_key>] [--navnebror <record_key>] [--slaegtsnavn <navn>]]

Bopæl kommer ikke med (projektejeren 2026-12-24): feltet udelades, og `[…]` i den ordrette tekst bliver til `[bopæl udeladt]`.
Hver påstand bærer den trykte form.  Står den ikke ordret i posten (»sst.«, et familiebånd fra en overskrift, en rettet
trykfejl), er `grundlag` »udledt«.  `levende_pr_udgave` er false ved dødstegn, true for en post uden dødstegn og ellers null: listen
siger intet om ægtefæller og forældre uden kors.  Den gælder kun, da bogen udkom, og må aldrig gøre en kendt afdød levende.  Stdout er kun antal; filen skrives privat (0600).
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "daa-extract" / "scripts"))
from private_io import write_private_replace  # noqa: E402

from presens_parser import navnloes_aegtefaelle  # noqa: E402

FORMAT = "daa-presens-importklar/1"
UDELADT = "[bopæl udeladt]"


class EksportFejl(Exception):
    """Fejlkode som streng."""


def maskér(tekst: str) -> str:
    ud = re.sub(r"\[[^\[\]]*\]", UDELADT, tekst)
    rest = ud.replace(UDELADT, "")
    if "[" in rest or "]" in rest:
        raise EksportFejl("KLAMME_UDEN_MAKKER")     # hellere stop end en halv bopæl i eksporten
    return ud


def _glat(t: str) -> str:
    return re.sub(r"[\s°]+", "", t)


def _person(noegle: str, rolle: str, q: dict, tekst: str) -> dict:
    paa: list[dict] = []

    def saet(type_: str, vaerdi, raa: str | None, **mere) -> None:
        if vaerdi:
            paa.append({"type": type_, "vaerdi": vaerdi, "trykt": raa,
                        "grundlag": "ordret" if raa and _glat(raa) in _glat(tekst) else "udledt"} | mere)
    saet("navn", q["navn"], q["navn"])
    for k in ("kaldenavn", "andet_kaldenavn", "foedenavn", "titel", "til"):
        saet(k, q.get(k), q.get(k))
    for k, navn in (("foedsel", "fødsel"), ("doed", "død")):
        b = q.get(k)
        if b and (b.get("raa") or b.get("sted")):
            saet(navn, b.get("raa") or b.get("sted"), b.get("raa") or b.get("sted"), date_min=b.get("min"),
                 date_max=b.get("max"), sted_trykt=b.get("sted"), sted=b.get("sted_udledt") or b.get("sted"), sogn=b.get("sogn"))
    for x in ([q["stilling_foran"]] if q.get("stilling_foran") else []) + list(q.get("oevrigt") or []):
        saet("stilling", x, x)
    for x in q.get("ordener") or []:
        saet("orden", x, x)
    levende = False if q.get("afdoed") else True if rolle == "post" else None
    return {"noegle": noegle, "rolle": rolle, "koen": q.get("koen"), "levende_pr_udgave": levende,
            "navn_usikkert": bool(q.get("navn_usikkert")), "paastande": paa}


def eksport(res: dict, ident: dict[str, int] | None = None, stamtavle: str = "daa:2018-20") -> dict:
    if res["ulaeste_linjer"] or res["afvigelser"]:
        raise EksportFejl("LISTEN_ER_IKKE_REN")
    kendt = {}
    for node, i in (ident or {}).items():
        if node.startswith(stamtavle + "#"):
            kendt.setdefault(i, node)
    aabent = _ord(" ".join(maskér(p["tekst"]).replace(UDELADT, " ") for p in res["poster"]))
    naboer = {x for p in res["poster"] for x in _bopaelsord(p)} - aabent
    poster, relationer = [], []
    for p in res["poster"]:
        tekst = maskér(p["tekst"])
        personer = [_person(p["id"], "post", p, tekst)]
        for a in p["aegteskaber"]:
            q = a["partner"]
            nid = f"{p['id']}/v{a['nr']}"
            modsat = {"mand": "kvinde", "kvinde": "mand"}.get(p["koen"])
            tavs = navnloes_aegtefaelle(p, a)
            if tavs:
                personer.append(_person(nid, "ægtefælle", tavs | {"koen": modsat}, tekst) | {"uden_navn": True})
            if q and q["navn"]:
                personer.append(_person(nid, "ægtefælle", q | {"koen": q.get("koen") or modsat}, tekst))
            v = a["vielse"] or {}
            relationer.append({"type": "ægteskab", "fra": p["id"], "til": nid if tavs or q and q["navn"] else None, "nr": a["nr"],
                               "trykt": v.get("raa"), "date_min": v.get("min"), "date_max": v.get("max"),
                               "sted": v.get("sted_udledt") or v.get("sted"), "sogn": v.get("sogn"),
                               "borgerlig": bool(a.get("borgerlig")), "skilt": bool(a["skilt"]), "skilt_trykt": a.get("skilt_raa")})
        for i, q in enumerate(p.get("foraeldre") or []):
            nid = f"{p['id']}/f{i + 1}"
            personer.append(_person(nid, "forælder", q | {"koen": "mand" if i == 0 else "kvinde"}, tekst))
            relationer.append({"type": "barn_af", "fra": p["id"], "til": nid, "grundlag": "forældrenote"})
        if p["foraelder"]:
            relationer.append({"type": "barn_af", "fra": p["id"], "til": p["foraelder"], "grundlag": "bogens opstilling",
                               "kuld": p.get("kuld")})
        elif p.get("slaegtskab"):
            relationer.append({"type": "slægtskab_til_overhoved", "fra": p["id"], "til": p.get("overhoved_id"),
                               "grundlag": "bogens overskrift"} | p["slaegtskab"])
        for q in personer:
            i = (ident or {}).get(q["noegle"])
            q["foreslaaet_samme_som"] = kendt.get(i)
        poster.append({"record_key": p["id"], "adresse": p["adresse"], "pdfside": p["pdfside"], "tekstlinje": p["tekstlinje"],
                       "tekst": tekst, "trykfejl": _uden_bopael(p.get("trykfejl"), p, naboer), "rettelser": _uden_bopael(p.get("feltrettelser"), p, naboer),
                       "personer": personer})
    noegler = {q["noegle"] for p in poster for q in p["personer"]}
    if any(r["til"] and r["til"] not in noegler for r in relationer):
        raise EksportFejl("RELATION_UDEN_PERSON")
    ud = {"format": FORMAT, "udgave": res["udgave"], "tekst_sha256": res["tekst_sha256"], "bopael": "udeladt",
          "poster": poster, "relationer": relationer}
    _kontrol(res, ud, naboer)
    return ud


def _bopaele(p: dict) -> list[str]:
    """Hver adresse og hver af dens dele (vej, by, land), glattet."""
    def ud(v) -> list[str]:
        if isinstance(v, str):
            return [v]
        return [x for y in (v.values() if isinstance(v, dict) else v) for x in ud(y)] if v else []
    alle = re.findall(r"\[([^\[\]]*)\]", p["tekst"]) + ud(p.get("bopael"))
    return sorted({x for m in alle for d in [m, *m.split(",")] if (x := _glat(d).strip(".,;"))})


def _ord(v) -> set[str]:
    return set(re.findall(r"[^\W\d_]{4,}|\d{4,}", str(v).lower()))


def _bopaelsord(p: dict) -> set[str]:
    """Ord på mindst fire tegn og postnumre fra adresserne: »Prøvevej« alene er også en bopæl."""
    return _ord(" ".join(re.findall(r"\[([^\[\]]*)\]", p["tekst"]) + _tekster(p.get("bopael") or [])))


_BOEJNING = {"", "s", "e", "n", "t", "en", "et", "er", "es", "ens", "ets", "erne", "ernes"}


def _aabne_ord(tekst: str) -> set[str]:
    """Ord, posten selv trykker uden for adressen."""
    return _ord(re.sub(r"\[[^\[\]]*\]", " ", tekst.replace(UDELADT, " ")))


def _roerer(ord_: set[str], v, aabne: set[str] = frozenset()) -> bool:
    """Adressens ord som helt ord, bøjet (»Prøvevejens«), delt (»Prøve-vej«, »Prøve vej«) eller spatieret (»P r ø v e v e j«).
    Korte ord (»gade«) kræver ordstart og bøjning, så »brigadegeneral« går fri; ord på seks tegn og mere fanges også i en
    sammensætning, medmindre posten selv trykker netop det ord åbent (vejen »Sønder Allé«, fødestedet Sønderborg).  Tal skal være
    hele tal, så et postnummer ikke findes i en dato; kun spatierede cifre samles.  To korte ord med punktum imellem (»st. en«)
    lægges ikke sammen."""
    t = str(v).lower().replace("\u00ad", "")
    t = re.sub(r"(?<=[^\W\d_])[-‐‑]\s*(?=[^\W\d_])", "", t) + " " + t
    samlet = [re.sub(r"\s", "", x) for x in re.findall(r"(?<!\w)(?:[^\W_]\s+){3,}[^\W_](?!\w)", t)]
    if any(x in r for r in samlet for x in ord_):
        return True
    alle = list(re.finditer(r"[^\W\d_]+", t))
    par = [(x.group() + y.group(), len(x.group()), "." in t[x.end():y.start()]) for x, y in zip(alle, alle[1:])]
    for o, foerste, punktum in [(o, 0, False) for o in _ord(t)] + par:
        for x in ord_:
            if len(x) <= foerste:            # adressens ord skal gå hen over mellemrummet
                continue
            lang = len(x) >= 6
            if o == x and (lang or not punktum):
                return True
            if (not x.isdigit() and o not in aabne and o.startswith(x)
                    and (lang or (not punktum and o[len(x):] in _BOEJNING))):
                return True
    return False


def _uden_bopael(rettelser: list | None, p: dict, naboer: set[str] = frozenset()) -> list:
    """En rettelse, der kan røre bopælen, udelades helt; hellere en tabt note end en halv adresse.  `naboer` er ord, der i hele
    listen kun står i adresser."""
    bo = _bopaele(p)
    ud = []
    for x in rettelser or []:
        if str(x.get("felt", "")).startswith("bopael"):
            continue
        dele = [_glat(str(v)) for k, v in x.items() if k not in ("felt", "grund") and v]
        if any(_roerer(_bopaelsord(p) | naboer, v, _aabne_ord(p["tekst"])) for k, v in x.items() if k != "felt"):
            continue
        if any("[" in d or "]" in d or any(d in m or m in d for m in bo) for d in dele) or any(m in _glat(str(x.get("grund"))) for m in bo):
            continue
        ud.append(x)
    return ud


def _kontrol(res: dict, ud: dict, naboer: set[str]) -> None:
    """Sidste værn: en del af en bopæl må kun forekomme, hvor den også er trykt uden for klammerne (fx som fødested)."""
    for p, q in zip(res["poster"], ud["poster"]):
        egne = [r for r in ud["relationer"] if r["fra"] == p["id"]]
        vaerdier = [_glat(v) for v in _tekster([q["personer"], q["trykfejl"], q["rettelser"], egne, q["tekst"].replace(UDELADT, "")])]
        lukkede = naboer | _bopaelsord(p) - _ord(q["tekst"].replace(UDELADT, " "))
        if any(_roerer(lukkede, v, _aabne_ord(q["tekst"])) for v in _tekster([q["personer"], q["trykfejl"], q["rettelser"], egne])):
            raise EksportFejl(f"BOPAEL_I_EKSPORTEN:{p['id']}")
        aaben = _glat(q["tekst"].replace(UDELADT, ""))
        for m in _bopaele(p):
            if m not in aaben and any(m in v for v in vaerdier):
                raise EksportFejl(f"BOPAEL_I_EKSPORTEN:{p['id']}")


def _tekster(v) -> list[str]:
    """Alle tekstværdier undtagen maskinnøgler og steder, som »sst.« peger på i en anden post."""
    if isinstance(v, str):
        return [v]
    if isinstance(v, list):
        return [t for x in v for t in _tekster(x)]
    if isinstance(v, dict):
        spring = {"noegle", "foreslaaet_samme_som", "fra", "til", "type", "grundlag", "rolle", "koen"}
        if "paastande" not in v and v.get("sted_trykt") == "sst.":
            spring |= {"sted"}
        return [t for k, x in v.items() if k not in spring for t in _tekster(x)]
    return []


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("poster", type=Path)
    ap.add_argument("--sammenligning", type=Path)
    ap.add_argument("--pdf-sha256", required=True)
    ap.add_argument("--ud", type=Path, required=True)
    ap.add_argument("--udelad", type=Path, help="udelad.json: slettede personer, der ikke må komme med")
    ap.add_argument("--set-efter", action="append", default=[], help="post, hvor gennemsynsfundene er godkendt")
    ap.add_argument("--gennemsyn", type=Path, help="privat fil med teksten i de poster, der skal ses efter")
    ap.add_argument("--navnebror", action="append", default=[], help="post, hvor det fulde navn er en andens")
    ap.add_argument("--slaegtsnavn", action="append", default=[])
    a = ap.parse_args(argv)
    import presens_udelad                # her: presens_udelad bruger selv dette modul
    res = json.loads(a.poster.read_text(encoding="utf-8"))
    ident = json.loads(a.sammenligning.read_text(encoding="utf-8"))["identitet"] if a.sammenligning else None
    try:
        ud = eksport(res, ident) | {"pdf_sha256": a.pdf_sha256}
        if a.udelad:
            ud = presens_udelad.udelad(ud, json.loads(a.udelad.read_text(encoding="utf-8")), a.set_efter,
                                       tuple(a.slaegtsnavn) or presens_udelad.SLAEGTSNAVNE, a.navnebror)
    except (EksportFejl, presens_udelad.EksportFejl) as e:      # to klasser, når filen køres direkte
        if a.gennemsyn and getattr(e, "gennemsyn", None):
            write_private_replace(a.gennemsyn, json.dumps(e.gennemsyn, ensure_ascii=False, indent=1) + "\n")
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    write_private_replace(a.ud, json.dumps(ud, ensure_ascii=False, indent=1) + "\n")
    pers = [q for p in ud["poster"] for q in p["personer"]]
    ude = {k: len(ud["udeladt"][k]) for k in ("poster", "personer")} if "udeladt" in ud else None
    print(json.dumps(({"udeladt": ude} if ude else {}) | {"udgave": ud["udgave"], "poster": len(ud["poster"]), "personer": len(pers),
                      "levende": dict(Counter(str(q["levende_pr_udgave"]) for q in pers)),
                      "genfundet_i_stamtavlen": sum(bool(q["foreslaaet_samme_som"]) for q in pers),
                      "paastande": dict(Counter(x["grundlag"] for q in pers for x in q["paastande"])),
                      "relationer": dict(Counter(r["type"] for r in ud["relationer"])),
                      "rettelser_udeladt": sum(len(p.get(k) or []) for p in res["poster"] for k in ("trykfejl", "feltrettelser"))
                      - sum(len(p[k]) for p in ud["poster"] for k in ("trykfejl", "rettelser")),
                      "bopael_maskeret": sum(p["tekst"].count(UDELADT) for p in ud["poster"])}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
