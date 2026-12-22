#!/usr/bin/env python3
"""Klik-ark og regel-fil for udfyldning af ingiftes fødenavne (#537).

Læser eksportens JSON (eksport.sql) og skriver i en mappe UDEN FOR repo'et:

* ``537-regel.json``   person-id → fødenavn for reglens grupper (``partikel``, ``to_ord``) plus optælling pr. gruppe.
* ``537-klikark.html`` ét lokalt ark (intet netværk): først en stikprøve af reglens resultater (forslaget er markeret;
  »godkend« eller et klik på det rigtige ord afgør rækken), så tvivlstilfældene, hvor projektejeren klikker på det ord,
  efternavnet begynder med. Fødenavnet slutter før »til« og efter et komma (``slut_for``). »Gem svar« henter
  ``537-svar.json`` (person-id → fødenavn eller null for »intet fødenavn«; kun afgjorte rækker). Et svar går forud for
  ``537-regel.json``.

Ingen database, ingen model: arket rummer navne på levende personer og må aldrig ligge i repo'et eller sendes til en
model (invariant 8). Skrivningen i prod (red_upsert_fakta, kilde »udskilt af bogens navn«) er et separat runbook-script.

Brug:
    python3 -I tools/foedenavn-537/klikark.py --input ~/.private/537-kandidater.json --ud ~/.private/537
"""
from __future__ import annotations

import argparse
import json
import random
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from regel import KLIK_GRUPPER, REGEL_GRUPPER, fornavne_af, fornavne_foran, klassificer, slut_for  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
STIKPROEVE = 40


def byg(data: dict, stikproeve: int = STIKPROEVE, seed: int = 537) -> tuple[dict, list[dict]]:
    """(regel-fil, arkets rækker). Rækkerne: stikprøven af reglens resultater først, så klik-grupperne."""
    kandidater = data["kandidater"]
    # Fornavne i basen: født i slægtens navne + ordene foran efternavnet i alle kandidaters navne.
    fornavne = fornavne_af(data.get("fornavne_navne", [])).union(*(fornavne_foran(k["navn"]) for k in kandidater))
    regel: dict[str, str] = {}
    optaelling: Counter[str] = Counter()
    regel_raekker, klik_raekker = [], []
    for k in kandidater:
        u = klassificer(k["navn"], fornavne)
        optaelling[u.gruppe] += 1
        raekke = {"id": str(k["person_id"]), "ord": list(u.ord), "gruppe": u.gruppe, "start": u.start,
                  "slut": slut_for(u.ord), "levende": bool(k.get("levende")),
                  "privat": bool(k.get("privat"))}
        if u.gruppe in REGEL_GRUPPER:
            regel[raekke["id"]] = u.foedenavn
            regel_raekker.append(raekke)
        elif u.gruppe in KLIK_GRUPPER:
            klik_raekker.append(raekke)
    proeve = random.Random(seed).sample(regel_raekker, min(stikproeve, len(regel_raekker)))
    for r in proeve:
        r["stikproeve"] = True
    klik_raekker.sort(key=lambda r: (KLIK_GRUPPER.index(r["gruppe"]), r["id"]))
    return {"foedenavne": regel, "optaelling": dict(sorted(optaelling.items()))}, proeve + klik_raekker


def html_ark(raekker: list[dict]) -> str:
    data = json.dumps(raekker, ensure_ascii=False).replace("</", "<\\/")
    return HTML.replace("__DATA__", data)


HTML = """<!DOCTYPE html>
<html lang="da"><head><meta charset="utf-8"><title>#537 fødenavne — klik-ark</title>
<style>
body{font:15px/1.4 system-ui,sans-serif;max-width:900px;margin:2em auto;padding:0 1em}
.r{padding:.5em 0;border-bottom:1px solid #ddd}.r.ok{opacity:.55}
.g{font:11px monospace;color:#666;margin-right:.6em}
button.w{font:inherit;border:1px solid #bbb;background:#fff;border-radius:4px;margin:0 2px;padding:1px 5px;cursor:pointer}
button.w.fn{background:#f3e1c8;border-color:#a0692b}button.ingen.valgt{background:#ddd}
.res{color:#7a1f2b;margin-left:.6em}#top{position:sticky;top:0;background:#fff;padding:.5em 0;border-bottom:2px solid #999}
</style></head><body>
<div id="top"><b>#537 fødenavne</b> · <span id="frem"></span>
 <button id="gem">Gem svar</button> <button id="kopi">Kopiér svar</button>
 <p>Klik på det ord, efternavnet (fødenavnet) begynder med. Stikprøven viser reglens forslag: »godkend« det, eller klik på det rigtige ord.
 Svarene gemmes i browseren.</p></div>
<div id="liste"></div>
<script>
const R = __DATA__;
const NOEGLE = '537-svar';
const svar = JSON.parse(localStorage.getItem(NOEGLE) || '{}');
const gem = () => localStorage.setItem(NOEGLE, JSON.stringify(svar));
const udsnit = (r, i) => r.ord.slice(i, i < r.slut ? r.slut : r.ord.length).join(' ').replace(/,$/, '');
const foedenavn = (r) => (svar[r.id] == null ? null : udsnit(r, svar[r.id]));
function vis() {
  const liste = document.getElementById('liste'); liste.textContent = '';
  let n = 0;
  for (const r of R) {
    const d = document.createElement('div'); d.className = 'r' + (r.id in svar ? ' ok' : '');
    if (r.id in svar) n++;
    const g = document.createElement('span'); g.className = 'g';
    g.textContent = (r.stikproeve ? 'stikprøve · ' : '') + r.gruppe + (r.levende ? ' · levende' : '') + (r.privat ? ' · privat' : '');
    d.append(g);
    r.ord.forEach((w, i) => {
      const valgt = r.id in svar ? svar[r.id] : r.start; // forslaget vises, men tæller først som afgjort ved klik
      const slut = valgt != null && valgt < r.slut ? r.slut : r.ord.length;
      const b = document.createElement('button'); b.className = 'w' + (valgt != null && i >= valgt && i < slut ? ' fn' : '');
      b.textContent = w; b.onclick = () => { svar[r.id] = i; gem(); vis(); }; d.append(b);
    });
    if (r.stikproeve) {
      const ok = document.createElement('button'); ok.className = 'w'; ok.textContent = 'godkend';
      ok.onclick = () => { svar[r.id] = r.start; gem(); vis(); }; d.append(ok);
    }
    const ingen = document.createElement('button'); ingen.className = 'w ingen' + (r.id in svar && svar[r.id] == null ? ' valgt' : '');
    ingen.textContent = 'intet fødenavn'; ingen.onclick = () => { svar[r.id] = null; gem(); vis(); }; d.append(ingen);
    const res = document.createElement('span'); res.className = 'res';
    res.textContent = r.id in svar ? '→ ' + (foedenavn(r) ?? '(intet)') : r.start != null ? 'forslag: ' + udsnit(r, r.start) : ''; d.append(res);
    liste.append(d);
  }
  document.getElementById('frem').textContent = n + ' af ' + R.length + ' afgjort';
}
function ud() {
  const o = {}; for (const r of R) if (r.id in svar) o[r.id] = foedenavn(r);
  return JSON.stringify({ svar: o, stikproeve: R.filter((r) => r.stikproeve).map((r) => r.id) }, null, 1);
}
document.getElementById('gem').onclick = () => {
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([ud()], { type: 'application/json' }));
  a.download = '537-svar.json'; a.click();
};
document.getElementById('kopi').onclick = () => navigator.clipboard.writeText(ud());
vis();
</script></body></html>
"""


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--input", required=True, type=Path)
    ap.add_argument("--ud", required=True, type=Path, help="mappe UDEN FOR repo'et")
    a = ap.parse_args(argv)
    ud, inp = a.ud.expanduser().resolve(), a.input.expanduser().resolve()
    for navn, sti in (("--ud", ud), ("--input", inp)):
        if sti == REPO or REPO in sti.parents:
            print(f"{navn} må ikke ligge i repo'et (filerne rummer navne på levende)", file=sys.stderr)
            return 2
    regel, raekker = byg(json.loads(inp.read_text(encoding="utf-8")))
    ud.mkdir(parents=True, exist_ok=True)
    (ud / "537-regel.json").write_text(json.dumps(regel, ensure_ascii=False, indent=1), encoding="utf-8")
    (ud / "537-klikark.html").write_text(html_ark(raekker), encoding="utf-8")
    print(json.dumps(regel["optaelling"], ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
