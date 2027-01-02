"""Reglen for, hvornår et køn, der er læst i en bog, må sættes på personen (issue #1012).  Ren funktion uden database og filer.

En post er {noegle, fornavn, koen, af_bogens_ord, kan_leve}:
  koen           det læste køn, mand eller kvinde
  af_bogens_ord  kønnet fremgår af bogens ord (titel, embede, søn/datter, ægtefælle); ellers er det kun udledt af fornavnet
  kan_leve       bogen udelukker ikke, at personen lever
Kun poster, hvor bogens ord viser kønnet, kan støtte en andens fornavn.  Ellers ville to gæt kunne støtte hinanden."""
from __future__ import annotations

import re
from collections import defaultdict


def fornavn(navn: str) -> str:
    """Navnets første ord med små bogstaver, eller en tom tekst."""
    m = re.search(r"[^\W\d_]+", navn or "")
    return m[0].lower() if m else ""


def fordel(poster: list, andre: "list | tuple" = ()) -> dict:
    """{noegle: (koen, begrundelse) eller (None, grund)}.  `andre` er poster fra andre bøger, der kun bruges som støtte."""
    navne: dict = defaultdict(lambda: defaultdict(set))
    for p in [*poster, *andre]:
        if p["af_bogens_ord"] and p["fornavn"]:
            navne[p["fornavn"]][p["koen"]].add(p["noegle"])
    ud: dict = {}
    for p in poster:
        if p["koen"] not in ("mand", "kvinde") or p["noegle"] in ud:
            raise ValueError("KOEN_POST_UGYLDIG")
        set_hos = {k for k, hvem in navne[p["fornavn"]].items() if hvem - {p["noegle"]}}
        if p["kan_leve"]:
            svar = (None, "kan være nulevende")
        elif set_hos - {p["koen"]}:
            svar = (None, "fornavnet bruges også af det andet køn")
        elif p["af_bogens_ord"]:
            svar = (p["koen"], "bogens ord")
        elif set_hos:
            svar = (p["koen"], "fornavnet findes hos en anden med samme køn")
        else:
            svar = (None, "kun læst af fornavnet, ingen anden støtte")
        ud[p["noegle"]] = svar
    return ud
