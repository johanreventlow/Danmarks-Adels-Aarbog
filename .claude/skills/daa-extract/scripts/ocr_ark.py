#!/usr/bin/env python3
"""Afgørelsesark for OCR-uenigheder (OCR-øvelsen, decisions 2026-12-02): ét kort pr. uenig linje.

  ocr_ark.py --rapport R.json --arbejde D --ud ark.html --noegle noegle.json [--titel T]

Hvert kort viser et udsnit af den scannede side (linjen med en linjes kontekst over og under, maalt fra OCR-lagets
linjebokse) og vidnernes forskellige læsninger **uden kildenavn og i tilfældig (fast) rækkefølge**.  Intet er
forudfyldt: redaktøren vælger selv en læsning, skriver sin egen eller markerer »kan ikke afgøres«
(memory: forudfyldt ark skjuler konflikt).  Hvilket vidne der står bag hver læsning, står kun i `--noegle`.

Arket gemmer i browserens localStorage og eksporterer JSON med arkets sha256 (`ark_sha256`), så svarene er bundet
til præcis dette ark.  Filerne rummer bogtekst og skrives 0600; arket overskrives aldrig (write_private_new).
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import html
import io
import json
import random
import re
import sys
from difflib import SequenceMatcher
from pathlib import Path

from ocr_sammenlign import ABBYY, form, noegle
from private_io import write_private_new

#: Udsnittets margen i pixel omkring linjerne.
MARGEN = 6


# ---------------------------------------------------------------- udsnit

def linje_y(bokse: list[dict], idx: int | None, naboer: tuple[int | None, int | None]) -> tuple[int, int] | None:
    """Linjens lodrette spænd; mangler OCR-linjen, bruges rummet mellem nabolinjerne."""
    if idx is not None:
        b = bokse[idx]["bbox"]
        return b[1], b[3]
    foer, efter = naboer
    if foer is None and efter is None:
        return None
    y0 = bokse[foer]["bbox"][3] if foer is not None else bokse[efter]["bbox"][1] - 40
    y1 = bokse[efter]["bbox"][1] if efter is not None else bokse[foer]["bbox"][3] + 40
    return min(y0, y1), max(y0, y1)


def udsnit(png: bytes, spaend: tuple[int, int], kontekst: tuple[int, int]) -> str:
    """PNG-udsnit (base64) fra kontekstens top til bund; maalinjen markeres med en tynd ramme."""
    from PIL import Image, ImageDraw

    img = Image.open(io.BytesIO(png)).convert("RGB")
    b, h = img.size
    y0, y1 = max(0, kontekst[0] - MARGEN), min(h, kontekst[1] + MARGEN)
    d = ImageDraw.Draw(img)
    d.rectangle([2, max(0, spaend[0] - 3), b - 3, min(h - 1, spaend[1] + 3)], outline=(200, 40, 40), width=2)
    buf = io.BytesIO()
    img.crop((0, y0, b, y1)).save(buf, format="PNG", optimize=True)
    return base64.b64encode(buf.getvalue()).decode("ascii")


# ---------------------------------------------------------------- læsninger

_SEGMENT = re.compile(r"\{(sp|spk|k):([^{}]*)\}|\*\*(.*?)\*\*")
_KLASSE = {"sp": "sp", "spk": "sp k", "k": "k", "b": "b"}


def segmenter(linje: str) -> list[tuple[str, str | None]]:
    """Diplomatisk linje → synlige tegn med stil (`sp`, `spk`, `k`, `b` eller None); markeringerne forsvinder."""
    ud: list[tuple[str, str | None]] = []
    pos = 0
    for m in _SEGMENT.finditer(linje):
        ud.extend((c, None) for c in linje[pos:m.start()])
        stil, tekst = (m.group(1), m.group(2)) if m.group(1) else ("b", m.group(3))
        ud.extend((c, stil) for c in tekst)
        pos = m.end()
    ud.extend((c, None) for c in linje[pos:])
    return ud


def synlig(linje: str) -> str:
    return "".join(c for c, _ in segmenter(linje))


def vis_diplomatisk(linje: str, markeres: set[int]) -> str:
    """HTML for en diplomatisk linje; synlige tegn i `markeres` (indeks i `synlig(linje)`) fremhæves."""
    ud, aaben = [], None
    for i, (c, stil) in enumerate(segmenter(linje)):
        if stil != aaben:
            if aaben:
                ud.append("</span>")
            if stil:
                ud.append(f'<span class="{_KLASSE[stil]}">')
            aaben = stil
        e = html.escape(c)
        ud.append(f"<mark>{e}</mark>" if i in markeres else e)
    if aaben:
        ud.append("</span>")
    return "".join(ud)


def afvigende_tegn(linje: str, andre: list[str]) -> set[int]:
    """Indeks i `synlig(linje)` for tegn, der ikke står ens i mindst én af de andre linjer.  Sammenligningen sker
    uden mellemrum, så spatiering (`M e t t e`) ikke tæller som forskel."""
    s = synlig(linje)
    pos = [i for i, c in enumerate(s) if not c.isspace()]
    a = "".join(s[i] for i in pos)
    mark: set[int] = set()
    for anden in andre:
        b = re.sub(r"\s+", "", synlig(anden))
        for op, i1, i2, _j1, _j2 in SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
            if op in ("replace", "delete"):
                mark.update(pos[i] for i in range(i1, i2))
    return mark


def laesninger(linjer: dict[str, str | None]) -> list[dict]:
    """Unikke læsninger med de vidner, der står bag; tom linje = »linjen mangler«.

    Modellinjer grupperes efter diplomatisk form (så forskellig markering giver hver sin læsning); OCR-laget kan
    ikke bære markeringer og lægges til den første modelgruppe med samme sammenligningsnøgle, ellers som egen
    læsning."""
    grupper: dict[str, dict] = {}
    for vidne, linje in linjer.items():
        if vidne == ABBYY:
            continue
        k = "\0mangler" if linje is None else form(linje)
        grupper.setdefault(k, {"tekst": linje or "", "vidner": []})["vidner"].append(vidne)
    if ABBYY in linjer:
        a = linjer[ABBYY]
        maal = next((g for g in grupper.values() if a is not None and g["tekst"] and noegle(g["tekst"]) == noegle(a)),
                   None) if a is not None else grupper.get("\0mangler")
        if maal is None:
            maal = grupper.setdefault("\0abbyy", {"tekst": a or "", "vidner": []})
        maal["vidner"].append(ABBYY)
    return list(grupper.values())


# ---------------------------------------------------------------- arket

#: Kategorier, hvor OCR-lagets afvigelse er en kendt, systematisk fejl (pilot 2026-12-02: † læst som t/+, : som ;).
AUTO_KATEGORIER = {"kors", "tegnsaetning"}


def triage(raekke: dict) -> str:
    """`enige`, `auto` (modellerne er enige mod OCR-laget kun i kors/tegnsætning og har intet tvivlstegn) eller
    `kort` (et menneske afgør).  `auto`-rækker accepteres uden kort og efterprøves i guld-stikprøven."""
    k = raekke["klasse"]
    modellinjer = [l for v, l in raekke["linjer"].items() if v != ABBYY and l is not None]
    if any("⟨" in l for l in modellinjer):
        return "kort"  # en model har selv markeret tvivl — også når alle vidner er enige
    if raekke.get("tjek"):
        return "kort"  # et fornuftstjek (nummerspring, død før født …) uafhængigt af læsernes enighed
    if k == "enige":
        return "enige"
    if k == "modeller_mod_abbyy" and set(raekke.get("kategorier", [])) <= AUTO_KATEGORIER:
        return "auto"
    return "kort"


def guld_udvalg(kandidater: list[tuple[str, dict]], n: int, seed: str = "guld",
                vaegtet: bool = True) -> list[tuple[str, dict]]:
    """Stikprøve uden tilbagelægning (Efraimidis-Spirakis).  Vægtet: mod cifre, † og spatierede navne (finder flere
    fejl, men giver ikke en fejlrate).  Uvægtet: alle linjer lige sandsynlige (giver en fejlrate for puljen)."""
    rng = random.Random(seed)

    def vaegt(r: dict) -> float:
        if not vaegtet:
            return 1.0
        l = next(x for v, x in r["linjer"].items() if v != ABBYY and x is not None)
        return 1 + 2 * any(c.isdigit() for c in l) + 2 * ("†" in l) + 2 * ("{sp" in l)

    noegler = sorted(((rng.random() ** (1 / vaegt(r)), kid, r) for kid, r in kandidater), reverse=True)
    return [(kid, r) for _, kid, r in noegler[:n]]


def billede_for(bokse: list[dict], png: bytes, abbyy_idx: list[int | None], n: int) -> str | None:
    """Udsnit for række n: OCR-lagets linjeboks (eller rummet mellem nabolinjerne) med en linjes kontekst."""
    foer = next((abbyy_idx[m] for m in range(n - 1, -1, -1) if abbyy_idx[m] is not None), None)
    efter = next((abbyy_idx[m] for m in range(n + 1, len(abbyy_idx)) if abbyy_idx[m] is not None), None)
    spaend = linje_y(bokse, abbyy_idx[n], (foer, efter)) if bokse else None
    if not spaend:
        return None
    k0 = linje_y(bokse, foer, (None, None)) if foer is not None else spaend
    k1 = linje_y(bokse, efter, (None, None)) if efter is not None else spaend
    return udsnit(png, spaend, (min(k0[0], spaend[0]), max(k1[1], spaend[1])))


def byg_kort(rapport: dict, arbejde: Path, guld: int = 0, *, kun_guld: bool = False, vaegtet: bool = True,
             udelad: frozenset[str] = frozenset(), seed: str = "guld") -> tuple[list[dict], dict]:
    """Afgørelseskort for alle `kort`-rækker (medmindre kun_guld) + `guld` stikprøvelinjer blandt de accepterede
    rækker; rækker i `udelad` (fx en tidligere stikprøve) trækkes ikke igen."""
    kort, noegle_ud, pulje = [], {}, []
    guld_ekstra: dict[str, tuple[int, tuple]] = {}
    for side, s in sorted(rapport["sider"].items(), key=lambda x: int(x[0])):
        bokse = json.loads((arbejde / "abbyy" / f"s{side}.linjer.json").read_text(encoding="utf-8"))
        png = (arbejde / "sider" / f"s{side}.png").read_bytes()
        rk = s["raekker"]
        abbyy_idx = [r["idx"].get(ABBYY) for r in rk]
        for n, r in enumerate(rk):
            kid = f"s{side}-r{r['nr']}"
            t = triage(r)
            if t != "kort":
                if guld and r["linjer"].get(rapport["pivot"]) and kid not in udelad:
                    pulje.append((kid, r))
                    guld_ekstra[kid] = (int(side), (bokse, png, abbyy_idx, n))
                continue
            if kun_guld:
                continue
            billede = billede_for(bokse, png, abbyy_idx, n)
            ls = laesninger(r["linjer"])
            random.Random(kid).shuffle(ls)
            bogstaver = "abcdefg"
            muligheder = []
            for i, l in enumerate(ls):
                andre = [m["tekst"] for m in ls if m is not l and m["tekst"]]
                muligheder.append({"valg": bogstaver[i], "tekst": l["tekst"],
                                   "html": vis_diplomatisk(l["tekst"], afvigende_tegn(l["tekst"], andre))
                                   if l["tekst"] else "<em>(linjen mangler i denne læsning)</em>"})
                noegle_ud.setdefault(kid, {})[bogstaver[i]] = l["vidner"]
            kort.append({"id": kid, "type": "afgoer", "side": int(side), "klasse": r["klasse"],
                         "kategorier": r.get("kategorier", []) + [f"tjek:{t}" for t in r.get("tjek", [])],
                         "billede": billede, "muligheder": muligheder})
    for kid, r in sorted(guld_udvalg(pulje, guld, seed, vaegtet), key=lambda x: (guld_ekstra[x[0]][0], x[1]["nr"])):
        tekst = r["linjer"][rapport["pivot"]]
        side_nr, args = guld_ekstra[kid]
        kort.append({"id": kid, "type": "guld", "side": side_nr, "klasse": "guld:" + triage(r),
                     "kategorier": [], "billede": billede_for(*args),
                     "muligheder": [{"valg": "laesning", "tekst": tekst, "html": vis_diplomatisk(tekst, set())}]})
        noegle_ud[kid] = {"laesning": [rapport["pivot"]], "triage": triage(r),
                          "stikproeve": "vaegtet" if vaegtet else "uvaegtet", "pulje": len(pulje)}
    return kort, noegle_ud


_CSS = """
body{font-family:Georgia,serif;max-width:1180px;margin:0 auto;padding:1rem;background:#f6f3ec;color:#222}
header{position:sticky;top:0;background:#f6f3ec;padding:.5rem 0;border-bottom:1px solid #ccc;z-index:2}
.kort{background:#fff;border:1px solid #ddd;border-radius:6px;padding:.8rem;margin:1rem 0}
.kort.afgjort{border-left:6px solid #3a7d44}.kort img{max-width:100%;border:1px solid #eee;display:block}
.meta{font:12px system-ui;color:#666}.mul{display:block;margin:.35rem 0;font-size:17px;cursor:pointer}
.sp{letter-spacing:.25em}.k{font-style:italic}.b{font-weight:bold}mark{background:#ffe08a}
input[type=text]{width:70%;font:16px Georgia}.skjult{display:none}button{margin-right:.5rem}
"""

_JS = """
const KORT=__KORT__, ARK_SHA="__SHA__", NOEGLE="ocr-ark-"+ARK_SHA;
let svar=JSON.parse(localStorage.getItem(NOEGLE)||"{}");
function gem(){localStorage.setItem(NOEGLE,JSON.stringify(svar));tael();}
function tael(){const n=Object.values(svar).filter(s=>s.valg&&(s.valg!=="egen"||s.tekst)).length;
 document.getElementById("tal").textContent=n+" af "+KORT.length+" afgjort";
 KORT.forEach(k=>document.getElementById(k.id).classList.toggle("afgjort",!!(svar[k.id]&&svar[k.id].valg)));}
function tegn(){const m=document.getElementById("kort");
 KORT.forEach(k=>{const d=document.createElement("div");d.className="kort";d.id=k.id;d.dataset.klasse=k.klasse;
  let h=`<div class="meta">PDF-side ${k.side} · ${k.id} · ${k.klasse} · ${k.kategorier.join(", ")}</div>`;
  h+=k.billede?`<img src="data:image/png;base64,${k.billede}" alt="udsnit">`:`<div class="meta">(intet udsnit)</div>`;
  if(k.type==="guld"){
   h+=`<div class="mul" style="cursor:default">${k.muligheder[0].html} <button type="button" class="kopi" data-i="0" title="kopiér til rigtig linje (vælger intet)">kopiér ↓</button></div>`;
   h+=`<label class="mul"><input type="radio" name="${k.id}" value="stemmer"> stemmer tegn for tegn med scanningen</label>`;
   h+=`<label class="mul"><input type="radio" name="${k.id}" value="egen"> afviger — rigtig linje: <input type="text" data-egen="${k.id}"></label>`;
  }else{
   k.muligheder.forEach((o,i)=>{h+=`<label class="mul"><input type="radio" name="${k.id}" value="${o.valg}"> <b>${o.valg})</b> ${o.html}</label>`
    +(o.tekst?` <button type="button" class="kopi" data-i="${i}" title="kopiér til egen læsning (vælger intet)">kopiér ↓</button>`:"");});
   h+=`<label class="mul"><input type="radio" name="${k.id}" value="egen"> egen læsning: <input type="text" data-egen="${k.id}"></label>`;}
  h+=`<label class="mul"><input type="radio" name="${k.id}" value="tvivl"> kan ikke afgøres</label>`;
  h+=`<div class="meta">note: <input type="text" data-note="${k.id}" style="width:60%"></div>`;
  d.innerHTML=h;m.appendChild(d);
  const s=svar[k.id]||{};
  if(s.valg){const r=d.querySelector(`input[type=radio][value="${s.valg}"]`);if(r)r.checked=true;}
  d.querySelector(`[data-egen]`).value=s.tekst||"";d.querySelector(`[data-note]`).value=s.note||"";
  d.querySelectorAll("button.kopi").forEach(b=>b.addEventListener("click",()=>{
   d.querySelector(`[data-egen]`).value=k.muligheder[+b.dataset.i].tekst;d.querySelector(`[data-egen]`).focus();}));
  d.addEventListener("change",e=>{const t=e.target;svar[k.id]=svar[k.id]||{};
   if(t.type==="radio")svar[k.id].valg=t.value;
   if(t.dataset.egen){svar[k.id].tekst=t.value;svar[k.id].valg="egen";d.querySelector('input[value="egen"]').checked=true;}
   if(t.dataset.note)svar[k.id].note=t.value;gem();});});
 tael();}
function filtrer(){const v=document.getElementById("filter").value,u=document.getElementById("uafgjorte").checked;
 KORT.forEach(k=>{const d=document.getElementById(k.id);const s=svar[k.id];
  d.classList.toggle("skjult",(v&&k.klasse!==v)||(u&&s&&s.valg));});}
function eksport(){const ud={ark_sha256:ARK_SHA,svar:KORT.map(k=>{const s=svar[k.id]||{};
  const o=k.type==="guld"?(s.valg==="stemmer"?k.muligheder[0]:null):k.muligheder.find(m=>m.valg===s.valg);
  return {id:k.id,type:k.type,side:k.side,valg:s.valg||null,tekst:s.valg==="egen"?(s.tekst||""):(o?o.tekst:null),note:s.note||""};})};
 const a=document.createElement("a");a.href=URL.createObjectURL(new Blob([JSON.stringify(ud,null,1)],{type:"application/json"}));
 a.download="ocr-afgoerelser-"+ARK_SHA.slice(0,12)+".json";a.click();}
tegn();
"""


def byg_html(kort: list[dict], titel: str) -> tuple[str, str]:
    data = json.dumps(kort, ensure_ascii=False, sort_keys=True)
    sha = hashlib.sha256(data.encode("utf-8")).hexdigest()
    klasser = sorted({k["klasse"] for k in kort})
    valg = "".join(f'<option value="{html.escape(c)}">{html.escape(c)}</option>' for c in klasser)
    js = _JS.replace("__KORT__", data.replace("</", "<\\/")).replace("__SHA__", sha)
    side = (f"<!DOCTYPE html><html lang=\"da\"><head><meta charset=\"utf-8\"><title>{html.escape(titel)}</title>"
            f"<style>{_CSS}</style></head><body><header><h1 style=\"margin:.2rem 0\">{html.escape(titel)}</h1>"
            f"<span id=\"tal\"></span> · filter <select id=\"filter\" onchange=\"filtrer()\"><option value=\"\">alle"
            f"</option>{valg}</select> <label><input type=\"checkbox\" id=\"uafgjorte\" onchange=\"filtrer()\"> kun "
            f"uafgjorte</label> · <button onclick=\"eksport()\">Eksportér svar (JSON)</button>"
            f"<div class=\"meta\"><b>Vælg kun en læsning, hvis HELE linjen stemmer tegn for tegn</b> med scanningen "
            f"(rød ramme) — ellers »kopiér ↓« den nærmeste til egen læsning og ret den. Gule tegn = afviger mellem "
            f"læsningerne. Markeringer: <span class=\"sp\">spatieret</span> = {{sp:…}}, <span class=\"sp k\">kursiv "
            f"spatieret</span> = {{spk:…}}. Svar gemmes i browseren; eksportér når du er færdig. Ark {sha[:12]}"
            f"</div></header>"
            f"<div id=\"kort\"></div><script>{js}</script></body></html>")
    return side, sha


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--rapport", type=Path, required=True)
    ap.add_argument("--arbejde", type=Path, required=True)
    ap.add_argument("--ud", type=Path, required=True)
    ap.add_argument("--noegle", type=Path, required=True)
    ap.add_argument("--titel", default="OCR-afgørelser")
    ap.add_argument("--guld", type=int, default=0, help="antal guld-linjer blandt enige/auto-accepterede rækker")
    ap.add_argument("--kun-guld", action="store_true", help="kun guld-kort (ingen afgørelseskort)")
    ap.add_argument("--uvaegtet", action="store_true", help="uvægtet guld-stikprøve (giver en fejlrate)")
    ap.add_argument("--udelad", type=Path, action="append", default=[],
                    help="nøglefil fra et tidligere ark; dets guld-linjer trækkes ikke igen")
    ap.add_argument("--seed", default="guld")
    a = ap.parse_args(argv)
    rapport = json.loads(a.rapport.read_text(encoding="utf-8"))
    udelad = frozenset(kid for p in a.udelad
                       for kid, v in json.loads(p.read_text(encoding="utf-8"))["valg"].items() if "triage" in v)
    kort, noegle_ud = byg_kort(rapport, a.arbejde, a.guld, kun_guld=a.kun_guld, vaegtet=not a.uvaegtet,
                               udelad=udelad, seed=a.seed)
    side, sha = byg_html(kort, a.titel)
    write_private_new(a.ud, side, exists_code="ARK_FINDES")
    write_private_new(a.noegle, json.dumps({"ark_sha256": sha, "valg": noegle_ud}, ensure_ascii=False, indent=1),
                      exists_code="NOEGLE_FINDES")
    typer = [k["type"] for k in kort]
    print(f"OK afgoer={typer.count('afgoer')} guld={typer.count('guld')} ark={sha[:12]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
