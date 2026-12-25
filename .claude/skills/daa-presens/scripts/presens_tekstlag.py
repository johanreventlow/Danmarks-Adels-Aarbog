#!/usr/bin/env python3
"""Hold én Claude-læsning op mod PDF'ens tekstlag, og find de linjer, der skal ses efter på scanningen.

  presens_tekstlag.py <liste> [--laeser opus] --ud <mappe>

<liste> er arbejdsmappen for én årbog (`sider/`, `abbyy/` og `laesning/<læser>/`).  Tal og bogstaver sammenlignes linje
for linje.  Skilletegn og markeringer sammenlignes ikke: kursiv (= død) kan tekstlaget ikke se, og parseren stopper, når
kursiv og dødsdato ikke passer sammen.  En oversprunget linje findes kun mellem to læste linjer på siden, ikke yderst i
afsnittet.  Kendte fejl i tekstlaget (`STOEJ`) springes over, men kun i den retning,
de forekommer: læser Claude »Holm« for et trykt »Hørn«, bliver linjen vist.

`--ud` får `kontrol.json` (linjerne) og `ark-N.png` (udsnit i samme rækkefølge).  Stdout er kun antal.
"""
from __future__ import annotations

import argparse
import io
import json
import re
import sys
from difflib import SequenceMatcher
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "daa-extract" / "scripts"))
from ocr_sammenlign import juster, noegle  # noqa: E402
from private_io import write_private_replace  # noqa: E402

#: (i læsningen, i tekstlaget): tegn, som tekstlaget jævnligt læser forkert
STOEJ = {("rn", "m"), ("æ", "a"), ("å", "a"), ("jæ", "ø"), ("jæ", "a"), ("jæ", "ia")}
PR_ARK = 25


def afvigelser(laest: str, tekstlag: str | None) -> list[str]:
    """`mangler`, `tal` og/eller `bogstaver`; tom liste, når linjen er bekræftet."""
    if tekstlag is None:
        return ["mangler"]
    if laest.startswith("†"):  # dødslister: korset forrest læses som »1 «, »7 « eller »1« klæbet til en tocifret dag
        tekstlag = re.sub(r"^\W*([17]\s+(?=\d|\.\.)|1(?=\d\d\.))", "† ", tekstlag)
    tekstlag = re.sub(r"£|/(?=[.\s]*(\d|\.\.))", "f", tekstlag)     # kursivt »f.« foran en dato
    a, b = noegle(laest).lower(), noegle(tekstlag).lower()
    ud = ["tal"] if re.sub(r"\D", "", a) != re.sub(r"\D", "", b) else []
    a, b = (re.sub(r"[^\w†]|[\d_]", "", t) for t in (a, b))
    for op, i1, i2, j1, j2 in SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        x, y = a[i1:i2], b[j1:j2]
        if op != "equal" and (x, y) not in STOEJ and not (x == "†" and re.fullmatch(r"[fjtil]{0,3}", y)):
            return ud + ["bogstaver"]
    return ud


def kontroller(liste: Path, laeser: str) -> tuple[list[dict], int]:
    """Linjer til kontrol og antal læste linjer."""
    ud, antal = [], 0
    for f in sorted((liste / "laesning" / laeser).glob("s*.txt")):
        linjer = [x.removeprefix("#tavle ") for x in f.read_text(encoding="utf-8").splitlines()]
        laest = [x for x in linjer if x.strip() and not x.startswith("#")]
        lag = json.loads((liste / "abbyy" / f"{f.stem}.linjer.json").read_text(encoding="utf-8"))
        antal += len(laest)
        par = juster(laest, [x["tekst"] for x in lag])
        moedt = [j for i, j in par if i is not None and j is not None]
        for i, j in par:
            if i is None and moedt and min(moedt) < j < max(moedt) and len(noegle(lag[j]["tekst"])) > 3:
                ud.append({"side": f.stem, "linje": None, "hvad": ["ikke læst"], "laest": None,
                           "tekstlag": lag[j]["tekst"], "bbox": lag[j]["bbox"]})
            if i is not None and (hvad := afvigelser(laest[i], None if j is None else lag[j]["tekst"])):
                ud.append({"side": f.stem, "linje": i + 1, "hvad": hvad, "laest": laest[i],
                           "tekstlag": None if j is None else lag[j]["tekst"], "bbox": None if j is None else lag[j]["bbox"]})
    return ud, antal


def ark(liste: Path, fund: list[dict]) -> bytes:
    from PIL import Image
    udsnit = []
    for x in fund:
        im = Image.open(liste / "sider" / f"{x['side']}.png").convert("L")
        udsnit.append(im.crop((0, max(0, int(x["bbox"][1]) - 8), im.width, min(im.height, int(x["bbox"][3]) + 8))))
    ud, y = Image.new("L", (max(i.width for i in udsnit), sum(i.height + 6 for i in udsnit)), 120), 0
    for i in udsnit:
        ud.paste(i, (0, y))
        y += i.height + 6
    buf = io.BytesIO()
    ud.save(buf, format="PNG")
    return buf.getvalue()


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("liste", type=Path)
    ap.add_argument("--laeser", default="opus")
    ap.add_argument("--ud", type=Path, required=True)
    a = ap.parse_args(argv)
    fund, antal = kontroller(a.liste, a.laeser)
    if not antal:
        print("FEJL: INGEN_LAESNING", file=sys.stderr)
        return 2
    a.ud.mkdir(parents=True, exist_ok=True)
    med = [x for x in fund if x["bbox"]]
    for n in range(0, len(med), PR_ARK):
        for x in med[n:n + PR_ARK]:
            x["ark"] = n // PR_ARK + 1
        write_private_replace(a.ud / f"ark-{n // PR_ARK + 1}.png", ark(a.liste, med[n:n + PR_ARK]))
    write_private_replace(a.ud / "kontrol.json", json.dumps(fund, ensure_ascii=False, indent=1))
    print(f"OK linjer={antal} til_kontrol={len(fund)} heraf_uden_udsnit={len(fund) - len(med)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
