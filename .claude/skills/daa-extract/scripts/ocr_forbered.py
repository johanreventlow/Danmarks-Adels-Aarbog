#!/usr/bin/env python3
"""Forbered en OCR-læsning: sidebilleder og PDF'ens eget OCR-lag pr. side (OCR-øvelsen, decisions 2026-12-02).

  ocr_forbered.py --pdf P --udgave daa:1948 --sider 516-542 --ud D [--halvdele]

Skriver (alle filer 0600, atomisk):
  D/sider/s<p>.png         sidebilledet: tekstsidens native scanning (`pdfimages`, tabsfri) eller, for plancher,
                           en 300 dpi-rendering (`pdftoppm`)
  D/halvdele/s<p>-a.png …  (med --halvdele) øverste og nederste del med overlap — til pilotens billedinput-test
  D/abbyy/s<p>.txt         PDF'ens OCR-lag (`pdftotext -layout`)
  D/abbyy/s<p>.linjer.json OCR-lagets linjer med bbox i billedpixel (`pdftotext -bbox-layout`), til linjeudsnit
  D/manifest.json          pr. side: art (tekst/planche), billedstørrelse, sha256, antal OCR-linjer

Udgavebinding (invariant 8; mønster: `MODEL_TILLADTE_UDGAVER` i model_gennemgang.py): sidebillederne er til en
model.  Kun sider, som en beslutning i docs/decisions.md har frigivet, udtrækkes: PDF'ens sha256 skal stå i
`MODEL_TILLADTE_SIDER` for udgaven, og hver side skal ligge i det frigivne interval (fail-closed).  Printer kun antal.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from private_io import write_private_replace

#: Udgave → PDF-sha256 og de PDF-sider, der må sendes til en model.
#: daa:1948: Bardenfleth-stamtavlen (PDF 516-542), decisions 2026-12-02.
#: daa:1997-99 til daa:2012-14: præsenslisterne for Reventlow, decisions 2026-12-24 (#883).
#: Samme udgaver: præsenslisterne for Bardenfleth (de lave sidetal), decisions 2026-12-25 (#630).
#: daa:1929: Ahlefeldt-stamtavlen (PDF 499-722) og bogens henvisninger og rettelser (PDF 879-892), decisions 2026-12-24.
#: Andre sider kræver ny beslutning.
MODEL_TILLADTE_SIDER: dict[str, dict] = {
    "daa:1948": {
        "sha256": "d0cf27148ae28a8fcf959e5348470783534e533c4131678f58e7bf10943abcc2",
        "sider": range(516, 543),
    },
    "daa:1929": {
        "sha256": "6184973b082e1620594833ed248eebf38cc75e61738cc8031d2e3380ed6248f7",
        "sider": (*range(499, 723), *range(879, 893)),
    },
    "daa:1997-99": {
        "sha256": "1c9c6b54fc08ebcc4cf21a4b32b7455d1f05af1e4179aa03d27d07d82e7e816b",
        "sider": (*range(66, 69), *range(374, 379)),
    },
    "daa:2000-02": {
        "sha256": "d72b91f3d0fc43a812475be5d91d730713be3a58ab8efdb08ab2602b30c80e55",
        "sider": (*range(51, 53), *range(258, 262)),
    },
    "daa:2003-05": {
        "sha256": "89c11cf29d9fb29e6e35ce33ba44f6a2769812b4bfb34770a130bf48e27a7213",
        "sider": (*range(63, 65), *range(310, 314)),
    },
    "daa:2006-08": {
        "sha256": "a42261d77f43e70ed30e032a782964afca6e0bb9e6982640c6b58ff5eb64d3b7",
        "sider": (*range(73, 75), *range(343, 347)),
    },
    "daa:2009-11": {
        "sha256": "ac9d77f7af217808113be5245735f0c8cca8a6ff6724caeeca0859ee3a63d43a",
        "sider": (*range(69, 71), *range(341, 346)),
    },
    "daa:2012-14": {
        "sha256": "ea0cad3065366d52b3b2ed46c99ec43ddcfc9cc354a166f1c3770af275fb5d06",
        "sider": (*range(77, 79), *range(358, 363)),
    },
}
DPI = 300
#: Halvdelenes overlap som andel af sidehøjden (~5 tekstlinjer på en 1100×1685-side).
OVERLAP = 0.10


class ForberedError(Exception):
    """Fejlkode som streng, fx `UDGAVE_IKKE_TILLADT`."""


def sha256_fil(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for blok in iter(lambda: f.read(1 << 20), b""):
            h.update(blok)
    return h.hexdigest()


def parse_sider(spec: str) -> list[int]:
    sider: list[int] = []
    for del_ in spec.split(","):
        m = re.fullmatch(r"\s*(\d+)\s*(?:-\s*(\d+))?\s*", del_)
        if not m:
            raise ForberedError("SIDER_UGYLDIG")
        a, b = int(m.group(1)), int(m.group(2) or m.group(1))
        if b < a:
            raise ForberedError("SIDER_UGYLDIG")
        sider.extend(range(a, b + 1))
    return sorted(set(sider))


def kontroller_udgave(udgave: str, pdf_sha: str, sider: list[int]) -> None:
    """Fail-closed: ukendt udgave, forkert PDF eller en side uden for det frigivne interval afvises."""
    tilladt = MODEL_TILLADTE_SIDER.get(udgave)
    if tilladt is None:
        raise ForberedError("UDGAVE_IKKE_TILLADT")
    if pdf_sha != tilladt["sha256"]:
        raise ForberedError("PDF_SHA_AFVIGER")
    uden = [s for s in sider if s not in tilladt["sider"]]
    if uden or not sider:
        raise ForberedError("SIDE_IKKE_TILLADT")


def _kør(argv: list[str], **kw) -> subprocess.CompletedProcess:
    return subprocess.run(argv, capture_output=True, check=True, **kw)


def billeder_paa_side(pdf: Path, side: int) -> list[dict]:
    """`pdfimages -list` for én side: liste af {num, width, height, color, bpc}."""
    out = _kør(["pdfimages", "-list", "-f", str(side), "-l", str(side), str(pdf)], text=True).stdout
    res = []
    for linje in out.splitlines()[2:]:
        f = linje.split()
        if len(f) >= 9 and f[2] == "image":
            res.append({"num": int(f[1]), "width": int(f[3]), "height": int(f[4]), "color": f[5], "bpc": int(f[7])})
    return res


def er_tekstside(billeder: list[dict]) -> bool:
    """En tekstside har præcis én sidescanning (1-bit gråtone) plus højst ét lille vandmærke; en planche har flere
    eller farvede billeder."""
    scanninger = [b for b in billeder if b["color"] == "gray" and b["bpc"] == 1]
    return len(scanninger) == 1 and len(billeder) <= 2


def udtraek_billede(pdf: Path, side: int, tekstside: bool, tmp: Path) -> bytes:
    if tekstside:
        _kør(["pdfimages", "-png", "-f", str(side), "-l", str(side), str(pdf), str(tmp / "b")])
        return (tmp / "b-000.png").read_bytes()
    _kør(["pdftoppm", "-r", str(DPI), "-png", "-singlefile", "-f", str(side), "-l", str(side), str(pdf),
          str(tmp / "r")])
    return (tmp / "r.png").read_bytes()


def ocr_linjer(bbox_xhtml: str, billed_bredde: int) -> list[dict]:
    """OCR-lagets linjer i læserækkefølge med bbox omregnet til billedpixel."""
    xml = re.sub(r"<!DOCTYPE[^>]*>", "", bbox_xhtml)
    rod = ET.fromstring(xml)
    ns = {"x": "http://www.w3.org/1999/xhtml"}
    side = rod.find(".//x:page", ns)
    if side is None:
        return []
    skala = billed_bredde / float(side.get("width"))
    linjer = []
    for ln in side.iterfind(".//x:line", ns):
        ord_ = [w.text or "" for w in ln.iterfind("x:word", ns)]
        bbox = [round(float(ln.get(k)) * skala) for k in ("xMin", "yMin", "xMax", "yMax")]
        linjer.append({"tekst": " ".join(ord_), "bbox": bbox})
    return saml_grundlinjer(linjer)


def saml_grundlinjer(linjer: list[dict], andel: float = 0.5) -> list[dict]:
    """Slå OCR-bokse på samme trykte linje sammen (i x-orden) og sortér i læserækkefølge (top→bund).

    OCR-laget kan dele én trykt linje i flere blokke og lægge dem uden for læserækkefølgen (fx en spatieret
    personnavnsdel og resten af linjen, eller sidetal og arksignatur).  To bokse hører til samme linje, når deres
    lodrette overlap er mindst `andel` af den laveste boks' højde."""
    grupper: list[list[dict]] = []
    for ln in sorted(linjer, key=lambda l: (l["bbox"][1], l["bbox"][0])):
        for g in grupper:
            y0, y1 = min(b["bbox"][1] for b in g), max(b["bbox"][3] for b in g)
            overlap = min(y1, ln["bbox"][3]) - max(y0, ln["bbox"][1])
            if overlap >= andel * min(y1 - y0, ln["bbox"][3] - ln["bbox"][1]):
                g.append(ln)
                break
        else:
            grupper.append([ln])
    ud = []
    for g in grupper:
        g.sort(key=lambda l: l["bbox"][0])
        ud.append({"tekst": " ".join(l["tekst"] for l in g),
                   "bbox": [min(l["bbox"][0] for l in g), min(l["bbox"][1] for l in g),
                            max(l["bbox"][2] for l in g), max(l["bbox"][3] for l in g)]})
    return sorted(ud, key=lambda l: l["bbox"][1])


def halvdele(png: bytes) -> tuple[bytes, bytes]:
    """Øverste og nederste del med OVERLAP; returnerer PNG-bytes."""
    import io

    from PIL import Image

    img = Image.open(io.BytesIO(png))
    b, h = img.size
    midt, ov = h // 2, int(h * OVERLAP / 2)
    dele = []
    for boks in ((0, 0, b, midt + ov), (0, midt - ov, b, h)):
        buf = io.BytesIO()
        img.crop(boks).save(buf, format="PNG")
        dele.append(buf.getvalue())
    return dele[0], dele[1]


def png_stoerrelse(png: bytes) -> tuple[int, int]:
    if png[:8] != b"\x89PNG\r\n\x1a\n":
        raise ForberedError("BILLEDE_IKKE_PNG")
    return int.from_bytes(png[16:20], "big"), int.from_bytes(png[20:24], "big")


def forbered(pdf: Path, udgave: str, sider: list[int], ud: Path, med_halvdele: bool) -> dict:
    kontroller_udgave(udgave, sha256_fil(pdf), sider)
    for under in ("sider", "abbyy") + (("halvdele",) if med_halvdele else ()):
        (ud / under).mkdir(parents=True, exist_ok=True, mode=0o700)
    manifest = {"udgave": udgave, "pdf_sha256": MODEL_TILLADTE_SIDER[udgave]["sha256"], "sider": {}}
    for side in sider:
        tekstside = er_tekstside(billeder_paa_side(pdf, side))
        with tempfile.TemporaryDirectory() as t:
            png = udtraek_billede(pdf, side, tekstside, Path(t))
        bredde, hoejde = png_stoerrelse(png)
        write_private_replace(ud / "sider" / f"s{side}.png", png)
        if med_halvdele and tekstside:
            a, b = halvdele(png)
            write_private_replace(ud / "halvdele" / f"s{side}-a.png", a)
            write_private_replace(ud / "halvdele" / f"s{side}-b.png", b)
        tekst = _kør(["pdftotext", "-layout", "-f", str(side), "-l", str(side), str(pdf), "-"], text=True).stdout
        write_private_replace(ud / "abbyy" / f"s{side}.txt", tekst)
        bbox = _kør(["pdftotext", "-bbox-layout", "-f", str(side), "-l", str(side), str(pdf), "-"], text=True).stdout
        linjer = ocr_linjer(bbox, bredde)
        write_private_replace(ud / "abbyy" / f"s{side}.linjer.json", json.dumps(linjer, ensure_ascii=False, indent=1))
        manifest["sider"][str(side)] = {
            "art": "tekst" if tekstside else "planche", "bredde": bredde, "hoejde": hoejde,
            "png_sha256": hashlib.sha256(png).hexdigest(), "ocr_linjer": len(linjer),
        }
    write_private_replace(ud / "manifest.json", json.dumps(manifest, ensure_ascii=False, indent=1))
    return manifest


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--pdf", type=Path, required=True)
    ap.add_argument("--udgave", required=True)
    ap.add_argument("--sider", required=True, help="fx 516-542 eller 522,523")
    ap.add_argument("--ud", type=Path, required=True)
    ap.add_argument("--halvdele", action="store_true")
    a = ap.parse_args(argv)
    try:
        m = forbered(a.pdf, a.udgave, parse_sider(a.sider), a.ud, a.halvdele)
    except ForberedError as e:
        print(f"FEJL: {e}", file=sys.stderr)
        return 2
    arter = [s["art"] for s in m["sider"].values()]
    print(f"OK sider={len(arter)} tekst={arter.count('tekst')} planche={arter.count('planche')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
