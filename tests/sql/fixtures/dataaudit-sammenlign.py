"""Sammenligner auditens CSV'er med fixturens ventede nøgler og lukkede personer (kaldes af test-dataaudit.sh)."""
import csv
import json
import re
import sys
from pathlib import Path

d = Path(sys.argv[1])
ventet = {tuple(r) for r in csv.reader(open(d / "forventet.csv", encoding="utf-8"))}
lukket = set((d / "lukket.txt").read_text().split())
fejl, fundet, sikre = [], set(), set()
for k in json.loads((d / "ud" / "oversigt.json").read_text(encoding="utf-8")):
    if k["paalidelig"] == "ja":
        sikre.add(k["id"])
    for r in csv.DictReader(open(d / "ud" / f"{k['id']}.csv", encoding="utf-8")):
        if k["paalidelig"] == "ja":
            fundet.add((k["id"], r["noegle"]))
        # Lukkede id'er ligger i et talområde, som ingen andre felter bruger.
        if lukket & set(re.findall(r"\d+", " ".join(r.values()))) or "HEMMELIGTEKST" in " ".join(r.values()):
            fejl.append(f"{k['id']}: viser en lukket person")
k506 = [r for r in csv.DictReader(open(d / "ud" / "K5-06.csv", encoding="utf-8")) if r["noegle"] == "ord:Prarsen:970009"]
if len(k506) != 1 or not ("Prarlen" in k506[0]["vaerdi_b"] and "Prarmen" in k506[0]["vaerdi_b"]):
    fejl.append("K5-06: to ligheder for samme navn er ikke samlet i én række")
fejl += [f"mangler {x}" for x in sorted(ventet - fundet)] + [f"uventet {x}" for x in sorted(fundet - ventet)]
fejl += [f"{k}: pålidelig kontrol uden plantet fejl" for k in sorted(sikre - {k for k, _ in ventet})]
print("\n".join(fejl) or f"DATAAUDIT_SAMMENLIGN_OK: {len(fundet)} plantede fejl i {len(sikre)} kontroller, {len(lukket)} lukkede personer skjult")
sys.exit(bool(fejl))
