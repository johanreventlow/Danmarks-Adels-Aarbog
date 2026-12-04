"""Kort spor 2, Task 6: bygger stikprøven og valgarket som én lokal HTML-side (spec E).

    python3 -I tools/kort-wikidata/byg_ark.py <match.jsonl> <kontekst.json> <ud.html> <frø>

- Stikprøven (tilfældig med `frø`): 10 sikre steder, 8 sikre godser, 6 omtrentlige, 6 søgefund uden for kernen. Lagene
  udtages som beskrevet i Task 5's rapport (kerne-flaget, ikke sikkerheden). Har et lag færre rækker end kvoten, tages alle,
  og det står i returværdien (`mangler_lag`); der lånes ikke fra andre lag. Af de 10 sikre steder reserveres 3 til rækker,
  hvis grund begynder med »navneregel:« (spec B.1); færre end 3 står i `navneregel_daekning` (fandtes/reserveret/kvote).
  Matcheren gemmer ikke, hvilket niveau rækken havde før navnereglen, så »var niveau 3« kan ikke vægtes (grunden viser det ikke).
- Arket: de 40 mest brugte niveau-3-rækker (efter antal OFFENTLIGE fakta i kontekstfilen) med mindst én kandidat.
- Inputfilen skal være frosset: `<input>.sha256` (fra match.py) skal findes og passe.
- Kontekstfilen skal bære gate-mærket fra udtraek.R (person_offentlig + family_offentlig), ellers afvises den.
- HTML'en rummer navne på afdøde, offentlige personer: den skrives uden for repoet og må aldrig committes/publiceres.
- HTML'ens sha256 beregnes med `<meta name="ark-sha256">` sat til pladsholderen ARKSHA og indsættes bagefter; flet.py
  genberegner den på samme måde og kan derfor tjekke, at svarene kommer fra netop denne fil.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
import re
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
REPO = HER.parents[1]

KVOTER = {"sikre_steder": 10, "sikre_godser": 8, "omtrentlige": 6, "uden_for_kernen": 6}
NAVNEREGEL_KVOTE = 3  # af de 10 sikre steder: rækker udløst af navnereglen (match.py: grund »navneregel: …«)
NAVNEREGEL_GRUND = "navneregel:"
ARK_MAKS = 40
GATE = "person_offentlig+family_offentlig"
SHA_PLADSHOLDER = "ARKSHA"
META = '<meta name="ark-sha256" content="{}">'
QID = re.compile(r"^Q[1-9][0-9]*$")


def uden_for_repo(sti) -> Path:
    """Afviser stier i repoet, og i ethvert træ med en `.git` (også hovedcheckoutet, når vi kører i en worktree)."""
    p = Path(sti).expanduser().resolve()
    if p == REPO or REPO in p.parents:
        raise SystemExit(f"{p} ligger i repoet — private filer (input, ark, svar) hører hjemme uden for repoet")
    for a in (p, *p.parents):
        if (a / ".git").exists():
            raise SystemExit(f"{p} ligger i et git-træ ({a}) — private filer hører hjemme uden for ethvert repo")
    return p


def sha_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def km(a, b) -> float:
    return 6371 * 2 * math.asin(math.sqrt(
        math.sin(math.radians(b[0] - a[0]) / 2) ** 2
        + math.cos(math.radians(a[0])) * math.cos(math.radians(b[0])) * math.sin(math.radians(b[1] - a[1]) / 2) ** 2))


def laes_input(input_sti) -> tuple[list[dict], str]:
    """Rækkerne og filens sha256. Filen skal være frosset (sidefil `<input>.sha256` passer) og uden `fejl`-rækker."""
    p = Path(input_sti)
    raa = p.read_bytes()
    sha = sha_bytes(raa)
    side = p.with_name(p.name + ".sha256")
    if not side.exists():
        raise SystemExit(f"{side.name} mangler — inputfilen er ikke frosset af match.py og må ikke bruges")
    facit = side.read_text(encoding="utf-8").split()[0]
    if facit != sha:
        raise SystemExit(f"{p.name} passer ikke til {side.name} (sha256 {sha[:12]} ≠ {facit[:12]})")
    rækker = [json.loads(l) for l in raa.decode("utf-8").splitlines() if l.strip()]
    if any(r["niveau"] == "fejl" for r in rækker):
        raise SystemExit("inputfilen har rækker med niveau 'fejl'")
    return rækker, sha


def arvinger(rækker: list[dict], slags_ved: dict[tuple, str]) -> dict[tuple, list[tuple]]:
    """Genbrugspar: stedet g og alle godser med `godshandling.genbrug_place_id == g`. `slags_ved` giver ('art', id) →
    'stikproeve'/'ark' for rækker, der har et kort. Resultat: for hvert ARKKORT de rækker i samme par, der ikke selv har et
    kort (de arver kortets valg i flet.py). Et par med et stikprøvekort giver ingen arv (stikprøvens regler gælder som før)."""
    ved = {(r["art"], r["id"]) for r in rækker}
    par: dict[int, list[tuple]] = {}
    for r in rækker:
        g = (r.get("godshandling") or {}).get("genbrug_place_id") if r["art"] == "gods" else None
        if g is not None and ("sted", g) in ved:
            par.setdefault(g, [("sted", g)]).append(("gods", r["id"]))
    ud: dict[tuple, list[tuple]] = {}
    for medlemmer in par.values():
        if any(slags_ved.get(m) == "stikproeve" for m in medlemmer):
            continue
        uden = [m for m in medlemmer if m not in slags_ved]
        for m in medlemmer:
            if slags_ved.get(m) == "ark":
                ud[m] = uden
    return ud


def laes_kontekst(kontekst_sti) -> dict:
    k = json.loads(Path(kontekst_sti).read_text(encoding="utf-8"))
    if k.get("gate") != GATE or not isinstance(k.get("steder"), dict):
        raise SystemExit("kontekstfilen mangler gate-mærket fra udtraek.R (D.0) — afvist")
    return k


def _har_punkt(r) -> bool:
    return r.get("lat") is not None and r.get("lon") is not None


def _kerne(r) -> bool | None:
    """Kerne-flaget for RÆKKENS egen identitet: kandidaten med rækkens QID (kandidater[0] er kun en reserve, når QID'en
    ikke står blandt kandidaterne; navneregel-rækker har godsets QID og egne kandidater)."""
    k = r.get("kandidater") or []
    if not k:
        return None
    egen = next((c for c in k if c.get("qid") == r.get("qid")), k[0])
    return egen.get("kerne")


def lag_af(rækker: list[dict]) -> dict[str, list[dict]]:
    """De fire stikprøvelag (Task 5's opskrift). Godser: én række pr. unik gruppe af `godshandling.estate_ids`."""
    steder = [r for r in rækker if r["art"] == "sted" and r["niveau"] == 1 and r["sikkerhed"] == "sikker" and _har_punkt(r)]
    set_ = set()
    godser = []
    for r in rækker:
        if r["art"] == "gods" and r["niveau"] == 1 and r["sikkerhed"] == "sikker":
            nøgle = tuple(sorted((r.get("godshandling") or {}).get("estate_ids") or [r["id"]]))
            if nøgle not in set_:
                set_.add(nøgle)
                godser.append(r)
    to = [r for r in rækker if r["niveau"] == 2 and _har_punkt(r)]
    # Kun et eksplicit kerne=false er »uden for kernen«; en række uden kandidater (kerne-flag None) er omtrentlig.
    return {"sikre_steder": steder, "sikre_godser": godser,
            "omtrentlige": [r for r in to if _kerne(r) is not False],
            "uden_for_kernen": [r for r in to if _kerne(r) is False]}


def _kandidater(r: dict, foraelder_punkt) -> list[dict]:
    ud = []
    for c in r.get("kandidater") or []:
        if not QID.match(c.get("qid") or ""):
            raise SystemExit(f"ugyldig QID i kandidater for {r['art']} {r['id']}: {c.get('qid')!r}")
        c = dict(c)
        c["afstand_foraelder"] = None
        if foraelder_punkt and c.get("lat") is not None and c.get("lon") is not None:
            c["afstand_foraelder"] = round(km(foraelder_punkt, (c["lat"], c["lon"])), 1)
        ud.append(c)
    return ud


def byg(input_sti, kontekst_sti, ud_html, frø: int) -> dict:
    uden_for_repo(input_sti)
    uden_for_repo(kontekst_sti)
    ud = uden_for_repo(ud_html)
    rækker, input_sha = laes_input(input_sti)
    kontekst = laes_kontekst(kontekst_sti)
    grunde = {}
    gf = Path(input_sti).with_name("match-grunde.jsonl")
    if gf.exists():
        for l in gf.read_text(encoding="utf-8").splitlines():
            if l.strip():
                g = json.loads(l)
                grunde[(g["art"], g["id"])] = g["grund"]

    sted_by_id = {r["id"]: r for r in rækker if r["art"] == "sted"}
    godser_ved = {}
    for r in rækker:
        if r["art"] == "gods" and (r.get("foer") or {}).get("sted_id") is not None:
            godser_ved.setdefault(r["foer"]["sted_id"], []).append(r["navn"])

    def punkt(s):
        if s is None:
            return None
        if _har_punkt(s):
            return (s["lat"], s["lon"])
        f = s.get("foer") or {}
        return (f["lat"], f["lon"]) if f.get("lat") is not None and f.get("lon") is not None else None

    andres: dict[str, dict] = {}
    for x in rækker:
        for c in x.get("kandidater") or []:
            if c.get("qid") and (c.get("label") or c.get("land")):
                a = andres.setdefault(c["qid"], {})
                a.setdefault("label", c.get("label"))
                a.setdefault("land", c.get("land"))

    def kort(r: dict, slags: str, lag: str | None) -> dict:
        foer = r.get("foer") or {}
        sted_id = foer.get("sted_id") if r["art"] == "gods" else None
        par_id = foer.get("parent_id") if r["art"] == "sted" else (r.get("godshandling") or {}).get("parent_id")
        if par_id is None and r["art"] == "gods":
            par_id = sted_id
        par = sted_by_id.get(par_id)
        sted = sted_by_id.get(sted_id)
        kk = kontekst["steder"].get(str(r["id"] if r["art"] == "sted" else sted_id), {})
        kands = _kandidater(r, punkt(par))
        eget = None
        if slags == "stikproeve":
            # Kortet viser RÆKKENS egen værdi, ikke kandidater[0] (navneregel-rækker har godsets QID, men egne kandidater).
            q = r.get("qid")
            if not QID.match(q or ""):
                raise SystemExit(f"stikprøverækken {r['art']} {r['id']} har ingen gyldig QID: {q!r}")
            c = next((c for c in kands if c["qid"] == q), None)
            andre = andres.get(q, {})  # samme QID som kandidat på en anden række (fx godsets egen række)
            eget = {"qid": q, "label": (c["label"] if c else None) or andre.get("label") or None, "type": r.get("type"),
                    "sikkerhed": r.get("sikkerhed"), "lat": r.get("lat"), "lon": r.get("lon"),
                    "land": (c.get("land") if c else None) or andre.get("land"), "i_kandidater": c is not None,
                    # R5: på niveau 2 er QID'en »punktet er lånt herfra«, ikke rækkens identitet. Kortet skal sige det
                    # (emnets egen type, ikke rækkens), så emnets navn ikke læses som stedets.
                    "laant": r.get("qid_rolle") == "laant", "kilde_type": c.get("type") if c else None,
                    "grund": grunde.get((r["art"], r["id"])), "qid_rolle": r.get("qid_rolle")}
        for c in kands:
            c["er_raekkens"] = c["qid"] == r.get("qid")
        return {"eget": eget, "kort": slags, "lag": lag, "art": r["art"],
                "id": r["id"], "navn": r["navn"], "niveau": r["niveau"],
                "sikkerhed": r.get("sikkerhed"), "qid": r.get("qid"), "lat": r.get("lat"), "lon": r.get("lon"),
                "type": r.get("type"),
                "foraelder": {"navn": par["navn"]} if par else None,
                "sted": {"navn": sted["navn"]} if sted else None,
                "godser": sorted(godser_ved.get(r["id"], [])) if r["art"] == "sted" else [],
                "n": int(kk.get("n", 0)), "fakta": kk.get("fakta", [])[:8],
                "grund": grunde.get((r["art"], r["id"])),
                "kandidater": kands}

    rng = random.Random(frø)
    lag = lag_af(rækker)
    stikprøve, mangler, antal = {}, {}, {}
    kort_liste = []
    navneregel_daekning = {"fandtes": 0, "reserveret": 0, "kvote": NAVNEREGEL_KVOTE}
    for navn, kvote in KVOTER.items():
        pulje = sorted(lag[navn], key=lambda r: (r["art"], r["id"]))
        if navn == "sikre_steder":
            # Slutreview I2 / spec B.1: navnereglen skriver godsets identitet på et sted; stikprøven skal dække den.
            # NAVNEREGEL_KVOTE af de sikre steder reserveres til rækker, hvis grund begynder med »navneregel:«. Er der
            # færre, tages de der er, og resten fyldes tilfældigt (samme frø). Rækkerne er en del af laget og følger dets
            # stopregel.
            nr = [r for r in pulje if (grunde.get((r["art"], r["id"])) or "").startswith(NAVNEREGEL_GRUND)]
            res_n = min(NAVNEREGEL_KVOTE, len(nr), kvote)
            fast = sorted(rng.sample(nr, res_n), key=lambda r: (r["art"], r["id"])) if res_n else []
            rest = [r for r in pulje if r not in fast]
            fyld = kvote - len(fast)
            valgt = fast + (rest if len(rest) <= fyld else rng.sample(rest, fyld))
            navneregel_daekning = {"fandtes": len(nr), "reserveret": len(fast), "kvote": NAVNEREGEL_KVOTE}
        else:
            valgt = pulje if len(pulje) <= kvote else rng.sample(pulje, kvote)
        valgt = sorted(valgt, key=lambda r: (r["art"], r["id"]))
        if len(pulje) < kvote:
            mangler[navn] = {"fandtes": len(pulje), "kvote": kvote}
        stikprøve[navn] = [f"{r['art']}:{r['id']}" for r in valgt]
        antal[navn] = len(valgt)
        kort_liste += [kort(r, "stikproeve", navn) for r in valgt]

    brug = []
    for r in rækker:
        if r["niveau"] != 3 or not r.get("kandidater"):
            continue
        sid = r["id"] if r["art"] == "sted" else (r.get("foer") or {}).get("sted_id")
        n = int(kontekst["steder"].get(str(sid), {}).get("n", 0)) if sid is not None else 0
        if n > 0:
            brug.append((n, r))
    brug.sort(key=lambda t: (-t[0], t[1]["art"], t[1]["id"]))
    ark_rækker = [r for _, r in brug[:ARK_MAKS]]
    kort_liste += [kort(r, "ark", None) for r in ark_rækker]
    slags_ved = {(k["art"], k["id"]): k["kort"] for k in kort_liste}
    navn_ved = {(r["art"], r["id"]): r["navn"] for r in rækker}
    arv = arvinger(rækker, slags_ved)
    for i, k in enumerate(kort_liste):
        k["nr"] = i
        if k["kort"] == "ark":
            k["partnere"] = [{"art": a, "id": n, "navn": navn_ved[(a, n)]} for a, n in arv.get((k["art"], k["id"]), [])]

    data = {"version": 1, "input_sha256": input_sha, "frø": frø, "kort": kort_liste}
    tekst = json.dumps(data, ensure_ascii=False).replace("</", "<\\/")
    tpl = (HER / "ark.tpl.html").read_text(encoding="utf-8")
    side = tpl.replace("/*DATA*/", tekst, 1)
    sha = sha_html(side)
    side = side.replace(META.format(SHA_PLADSHOLDER), META.format(sha), 1)
    ud.parent.mkdir(parents=True, exist_ok=True)
    ud.write_text(side, encoding="utf-8")
    return {"sha256": sha, "input_sha256": input_sha, "html": str(ud), "antal": antal, "mangler_lag": mangler, "navneregel_daekning": navneregel_daekning,
            "stikproeve": stikprøve, "ark": [f"{r['art']}:{r['id']}" for r in ark_rækker],
            "kerne_ukendt": sum(1 for r in lag["omtrentlige"] if _kerne(r) is None),
            "ark_antal": len(ark_rækker), "ark_uden_brug_eller_kandidat": sum(
                1 for r in rækker if r["niveau"] == 3) - len(brug)}


def sha_html(side_med_pladsholder: str) -> str:
    """sha256 af HTML'en med sha-metaen sat til pladsholderen (se modulets docstring)."""
    return sha_bytes(side_med_pladsholder.encode("utf-8"))


def laes_side(html_sti) -> tuple[dict, str, str]:
    """(DATA, den i filen angivne sha, den genberegnede sha) for en bygget HTML-fil."""
    side = Path(html_sti).read_text(encoding="utf-8")
    m = re.search(r'<meta name="ark-sha256" content="([0-9a-f]{64})">', side)
    if not m:
        raise SystemExit("HTML-filen mangler sin sha256-meta — ikke bygget af byg_ark.py")
    d = re.search(r'<script id="data" type="application/json">(.*?)</script>', side, re.S)
    if not d:
        raise SystemExit("HTML-filen mangler sit dataafsnit")
    data = json.loads(d.group(1))
    genberegnet = sha_html(side.replace(m.group(0), META.format(SHA_PLADSHOLDER), 1))
    return data, m.group(1), genberegnet


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Kort spor 2: bygger stikprøve og valgark (lokal HTML)")
    ap.add_argument("input", help="match.jsonl (frosset: match.jsonl.sha256 ved siden af)")
    ap.add_argument("kontekst", help="kontekst.json fra udtraek.R")
    ap.add_argument("html", help="udfil (uden for repoet)")
    ap.add_argument("frø", type=int)
    a = ap.parse_args(argv)
    r = byg(a.input, a.kontekst, a.html, a.frø)
    print(json.dumps({k: v for k, v in r.items() if k != "stikproeve" and k != "ark"}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
