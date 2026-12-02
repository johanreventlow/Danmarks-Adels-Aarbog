#!/usr/bin/env python3
"""Byg den verificerede tekst og målingerne fra redaktørens afgørelser (OCR-øvelsen, decisions 2026-12-02).

  ocr_verificer.py --rapport R.json --noegle N.json --afgoerelser A.json --ud D

Afgørelsesfilen (eksport fra ocr_ark.py) skal bære samme `ark_sha256` som nøglen, ellers afvises den.  Pr. række:

  * `enige` og `auto` (triage i ocr_ark.py): pivotens læsning
  * afgørelseskort: den valgte læsning eller redaktørens egen; »kan ikke afgøres« og ubesvarede kort beholder
    pivotens læsning og tælles som uafgjorte
  * guld-kort: »stemmer« bekræfter pivotens læsning; en rettelse erstatter den og tælles som fejl i en accepteret
    række (det er guld-stikprøvens formål)

Skriver (0600): `D/verificeret/s<p>.txt`, `D/verificeret-samlet.txt` og `D/maaling.json`: pr. vidne
tegnfejlrate (CER, uden mellemrum og markeringer) mod den verificerede tekst, fejlede linjer pr. kategori,
modellernes fejl i bogstaver/cifre (»troværdige fejl«) og guld-stikprøvens resultat.  Printer kun tal.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from pathlib import Path

from ocr_ark import triage
from ocr_sammenlign import ABBYY, afstand, kategorier, noegle
from private_io import write_private_replace

_TVIVL = re.compile(r"⟨\?([^⟩]*)⟩")


class VerificerError(Exception):
    """Fejlkode som streng."""


def ren(linje: str) -> str:
    """Bekræftet linje: tvivlsmarkeringer fjernes (et menneske har afgjort dem), øvrige markeringer bevares."""
    return _TVIVL.sub(r"\1", linje)


def raa_ocr_form(linje: str) -> list[str]:
    """Tegn på, at en verificeret linje er OCR-lagets rå form (valgt i stedet for rettet): blødt bindestreg eller
    spatiering skrevet som enkeltbogstaver uden {sp:…}."""
    grunde = []
    if "­" in linje:
        grunde.append("bloedt_bindestreg")
    if re.search(r"(?<![\w{:])(?:\w ){3,}\w(?!\w)", _MARKERING.sub("", linje)):
        grunde.append("spatiering_uden_markering")
    return grunde


_MARKERING = re.compile(r"\{(?:sp|spk|k):[^{}]*\}")


def oevre_graense(fejl: int, n: int, konfidens: float = 0.95) -> float | None:
    """Ensidet øvre Clopper-Pearson-grænse for en fejlrate (fejl af n), ved bisektion på binomialfordelingen."""
    if n == 0:
        return None
    alfa = 1 - konfidens

    def cdf(p: float) -> float:
        return sum(math.comb(n, k) * p ** k * (1 - p) ** (n - k) for k in range(fejl + 1))

    lo, hi = fejl / n, 1.0
    for _ in range(60):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if cdf(mid) > alfa else (lo, mid)
    return round(hi, 4)


def saml_ark(par: list[tuple[dict, dict]]) -> tuple[dict, dict]:
    """Flere ark (nøgle, afgørelser) → ét samlet par.  Hvert ark skal stemme med sin egen nøgle, og en række må kun
    stå på ét ark."""
    valg: dict = {}
    svar: list = []
    for noegle_fil, afg in par:
        if afg.get("ark_sha256") != noegle_fil.get("ark_sha256"):
            raise VerificerError("ARK_SHA_AFVIGER")
        if set(valg) & set(noegle_fil["valg"]):
            raise VerificerError("DOBBELT_KORT")
        valg.update(noegle_fil["valg"])
        svar.extend(afg["svar"])
    samlet = "+".join(n["ark_sha256"] for n, _ in par)
    return {"ark_sha256": samlet, "valg": valg}, {"ark_sha256": samlet, "svar": svar}


def afgoer_raekke(raekke: dict, pivot: str, svar: dict | None, typ: str | None) -> tuple[str | None, str]:
    """(verificeret linje eller None hvis linjen ikke findes, status)."""
    pivot_linje = raekke["linjer"].get(pivot)
    if typ is None:
        return (None if pivot_linje is None else ren(pivot_linje)), triage(raekke)
    valg = (svar or {}).get("valg")
    if typ == "guld":
        if valg == "stemmer":
            return ren(pivot_linje), "guld_ok"
        if valg == "egen" and (svar.get("tekst") or "").strip():
            return svar["tekst"].strip(), "guld_fejl"
        return ren(pivot_linje), "guld_uafgjort"
    if valg in (None, "tvivl") or (valg == "egen" and not (svar.get("tekst") or "").strip()):
        return (None if pivot_linje is None else pivot_linje), "uafgjort"
    tekst = svar.get("tekst")
    if valg == "egen":
        # Menneskets egen tekst bevares ordret; et tvivlstegn her er menneskets egen tvivl, ikke modellens.
        egen = tekst.strip()
        return egen, ("egen_tvivl" if _TVIVL.search(egen) else "afgjort")
    return ((ren(tekst.strip()) if tekst else None), "afgjort")


def verificer(rapport: dict, noegle_fil: dict, afgoerelser: dict) -> tuple[dict[str, list[str]], dict]:
    if afgoerelser.get("ark_sha256") != noegle_fil.get("ark_sha256"):
        raise VerificerError("ARK_SHA_AFVIGER")
    svar = {s["id"]: s for s in afgoerelser["svar"]}
    typer = {kid: ("guld" if "triage" in v else "afgoer") for kid, v in noegle_fil["valg"].items()}
    pivot = rapport["pivot"]
    sider: dict[str, list[str]] = {}
    status_t: dict[str, int] = {}
    vidner = rapport["vidner"]
    fejl = {v: {"afstand": 0, "linjer_med_fejl": 0, "kategorier": {}} for v in vidner}
    tegn_i_alt = 0
    troevaerdige: list[dict] = []
    guld_fejl: list[dict] = []
    stikproever: dict[str, dict] = {}
    for side, s in sorted(rapport["sider"].items(), key=lambda x: int(x[0])):
        linjer = []
        for r in s["raekker"]:
            kid = f"s{side}-r{r['nr']}"
            v, status = afgoer_raekke(r, pivot, svar.get(kid), typer.get(kid))
            status_t[status] = status_t.get(status, 0) + 1
            if status in ("guld_ok", "guld_fejl"):
                sp = noegle_fil["valg"][kid].get("stikproeve", "vaegtet")
                st = stikproever.setdefault(sp, {"tjekket": 0, "fejl": 0,
                                                 "pulje": noegle_fil["valg"][kid].get("pulje")})
                st["tjekket"] += 1
                st["fejl"] += status == "guld_fejl"
            if status == "guld_fejl":
                guld_fejl.append({"id": kid, "triage": noegle_fil["valg"][kid]["triage"],
                                  "stikproeve": noegle_fil["valg"][kid].get("stikproeve", "vaegtet"),
                                  "accepteret": r["linjer"][pivot], "rigtig": v})
            if v is not None:
                linjer.append(v)
            if status in ("uafgjort", "guld_uafgjort"):
                continue
            nv = noegle(v) if v is not None else ""
            tegn_i_alt += len(nv)
            for w in vidner:
                lw = r["linjer"].get(w)
                nw = noegle(lw) if lw is not None else ""
                if nw == nv:
                    continue
                f = fejl[w]
                f["afstand"] += afstand(nw, nv)
                f["linjer_med_fejl"] += 1
                for k in (kategorier(lw or "", v or "") if lw is not None and v is not None else ["linje_mangler"]):
                    f["kategorier"][k] = f["kategorier"].get(k, 0) + 1
                if w != ABBYY and lw is not None and v is not None and \
                        {"bogstaver", "cifre"} & set(kategorier(lw, v)):
                    troevaerdige.append({"id": kid, "vidne": w, "laest": lw, "rigtig": v})
        sider[side] = linjer
    advarsler = [{"side": side, "linje": l, "grund": g} for side, ls in sider.items() for l in ls
                 for g in raa_ocr_form(l)]
    maaling = {
        "status": status_t,
        "advarsler": advarsler,
        "tegn_verificeret": tegn_i_alt,
        "vidner": {w: {**f, "cer": round(f["afstand"] / tegn_i_alt, 5) if tegn_i_alt else None}
                   for w, f in fejl.items()},
        "troevaerdige_modelfejl": troevaerdige,
        "guld": {"tjekket": status_t.get("guld_ok", 0) + status_t.get("guld_fejl", 0),
                 "fejl": status_t.get("guld_fejl", 0), "fund": guld_fejl,
                 "stikproever": {sp: {**st, "oevre_95": oevre_graense(st["fejl"], st["tjekket"])}
                                 for sp, st in sorted(stikproever.items())}},
    }
    return sider, maaling


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--rapport", type=Path, required=True)
    ap.add_argument("--noegle", type=Path, action="append", required=True,
                    help="nøglefil; gentag sammen med --afgoerelser for flere ark (samme rækkefølge)")
    ap.add_argument("--afgoerelser", type=Path, action="append", required=True)
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    laes = lambda p: json.loads(p.read_text(encoding="utf-8"))
    try:
        if len(a.noegle) != len(a.afgoerelser):
            raise VerificerError("NOEGLE_AFGOERELSER_ANTAL")
        noegle_fil, afg = saml_ark([(laes(n), laes(f)) for n, f in zip(a.noegle, a.afgoerelser)])
        sider, m = verificer(laes(a.rapport), noegle_fil, afg)
    except VerificerError as e:
        print(f"FEJL: {e}", file=sys.stderr)
        return 2
    (a.ud / "verificeret").mkdir(parents=True, exist_ok=True, mode=0o700)
    samlet = []
    for side, linjer in sider.items():
        tekst = "\n".join([f"#pdfside {side}", *linjer]) + "\n"
        write_private_replace(a.ud / "verificeret" / f"s{side}.txt", tekst)
        samlet.append(tekst)
    write_private_replace(a.ud / "verificeret-samlet.txt", "\n".join(samlet))
    write_private_replace(a.ud / "maaling.json", json.dumps(m, ensure_ascii=False, indent=1))
    cer = " ".join(f"{w}={v['cer']}" for w, v in m["vidner"].items())
    print(f"OK sider={len(sider)} status={m['status']} cer: {cer} guld={m['guld']['stikproever']}"
          f" advarsler={len(m['advarsler'])}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
