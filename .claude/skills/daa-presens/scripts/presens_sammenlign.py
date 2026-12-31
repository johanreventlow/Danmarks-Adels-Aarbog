#!/usr/bin/env python3
"""Kobler personer på tværs af præsenslister og fordeler forskellene på fem udfald.  Ingen model, ingen database.

  presens_sammenlign.py poster-A.json poster-B.json … [--stamtavle clean.json --stamtavle-udgave daa:2018-20]
                        [--gammel-stamtavle clean.json --gammel-udgave daa:1939] [--rettelser kobling.json]
                        [--ud sammenligning.json]

Listerne gives i trykt rækkefølge.  Hver udgave holdes op mod det, de tidligere siger:

* bekraeftet    – samme oplysning igen; giver kun en ekstra kildehenvisning
* nyt           – oplysningen (eller personen) fandtes ikke før, eller er blevet mere præcis
* aendret       – stilling, titel eller skilsmisse er en anden; tiden er gået, det gamle bevares
* modstrid      – en varig oplysning (fødsel, død, vielse, forælder, navn) siges på to måder; et menneske afgør
* ikke_genfundet – står ikke i den nye udgave.  **Aldrig** tegn på død: afdøde uden nulevende efterkommere udelades

Bopæl sammenlignes ikke og kommer ikke med ud (projektejeren 2026-12-24).  En kobling kræver samme fulde fødselsdato og
et fælles navneled, eller et familiebånd og et fælles navneled.  Næsten-træf står i `mulige` og kobles ikke.
`kobling.json`: `samme`/`forskellige` ({a, b}) og `forklaret` ({node, oplysning, udfald, grund}).
Stdout er kun antal; `ubrugte_koblinger` er dem i `kobling.json`, der nævner en post, som ikke er med i kørslen.  `--ud` skrives
privat (0600).
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from collections import Counter
from difflib import SequenceMatcher
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "daa-extract" / "scripts"))
from private_io import write_private_replace  # noqa: E402

from presens_parser import laes_dato, navnloes_aegtefaelle  # noqa: E402

UDFALD = ("bekraeftet", "nyt", "aendret", "modstrid", "ikke_genfundet")
SKIFTENDE = ("titel", "stilling")
_STEDORD = {"kbh": "københavn", "kbhvn": "københavn", "frbg": "frederiksberg", "chbg": "charlottenborg", "hamburg": "hamborg",
            "potzdam": "potsdam", "eckernförde": "egernførde", "skt": "sankt", "st": "sankt"}
_ACCENT = str.maketrans("éèêëáàâíìîïóòôúùûÿýç", "eeeeaaaiiiiooouuuyyc")
_SOGNORD = {"k", "kirke", "klosterkirke", "sogn", "sg", "sv"}


_TITEL = r"(?:[Ll]ens)?(?:[Gg]revinde|[Gg]reve)|[Kk]omtesse|[Bb]aronesse|[Bb]aron|[Pp]rinsesse|[Pp]rins|Prinz|Graf|Gräfin"
_SMAAORD = {"de", "von", "af", "til", "van", "der", "dem", "zu", "greve", "grevinde", "komtesse", "rigsgrevinde", "baron",
            "baronesse", "friherre", "friherreinde", "prins", "prinsesse", "graf", "prinz"}
_TITELORD = {"graf": "greve", "gräfin": "grevinde", "prinz": "prins"}


class SammenligningsFejl(Exception):
    """Fejlkode som streng."""


# ---------------------------------------------------------------- normalisering

def fold(t: str) -> str:
    t = unicodedata.normalize("NFC", t).lower().replace("aa", "å").translate(_ACCENT)
    return re.sub(r"[^\wæøåäöü]+", " ", t).strip()


def navneled(navn: str | None, uden: set[str] = frozenset()) -> list[str]:
    return [x for x in fold(navn or "").split() if x not in uden and x not in _SMAAORD]


def lydnoegle(led: str) -> str:
    """Carl/Karl, Wilhelm/Vilhelm og Christoph/Kristof er samme navn, når fødselsdatoen også er den samme."""
    for a, b in (("ph", "f"), ("th", "t"), ("ch", "k"), ("ck", "k"), ("c", "k"), ("w", "v"), ("z", "s"), ("y", "i"), ("j", "i"),
                 ("ua", "va")):
        led = led.replace(a, b)
    return re.sub(r"(.)\1", r"\1", led)


def _ens_led(a: str, b: str) -> bool:
    """Mette/Mettes og Anton/Antoni; kun til at bedømme et navn, efter at personen er koblet."""
    return a == b or a[0] == b[0] and SequenceMatcher(None, a, b).ratio() >= 0.7


def sted_noegle(t: str | None) -> str:
    led = [_STEDORD.get(x, x) for x in fold(re.sub(r"\(.*?\)", " ", t or "")).split()]
    return "".join(x for x in led if x not in _SOGNORD)


def _ens_sted(a: str, b: str) -> bool:
    x, y = sted_noegle(a), sted_noegle(b)
    return bool(x and y) and (x == y or (min(len(x), len(y)) >= 4 and (x in y or y in x)))


def _stilling_noegle(t: str) -> str:
    return re.sub(r"[\W_]+", "", fold(re.sub(r"\(.*?\)", " ", t)))


# ---------------------------------------------------------------- noder

def _node(udgave: str, nid: str, rolle: str, q: dict, koen: str) -> dict:
    f, d = q.get("foedsel") or {}, q.get("doed") or {}
    stil = ([x.strip() for x in q["stilling_foran"].split(",")] if q.get("stilling_foran") else []) + list(q["oevrigt"])
    titel = q["titel"] or next((x for x in stil if re.fullmatch(_TITEL, x)), None)
    stil = [x for x in stil if not re.match(rf"(?:{_TITEL})\b", x)]
    return {"id": nid, "udgave": udgave, "rolle": rolle, "navn": q["navn"], "kaldenavn": q["kaldenavn"], "koen": koen,
            "foedsel": f, "doed": d, "titel": titel, "foedenavn": q["foedenavn"], "stilling": [x for x in stil if x],
            "foraelder": None, "vielser": []}


def noder_af_liste(res: dict) -> list[dict]:
    u, ud = res["udgave"], []
    for p in res["poster"]:
        n = _node(u, p["id"], "post", p, p["koen"])
        n["foraelder"] = p["foraelder"]
        n["afsnit"], n["overhoved"], n["slaegtskab"] = p["adresse"]["afsnit"], p["overhoved"], p["slaegtskab"]
        ud.append(n)
        for a in p["aegteskaber"]:
            q, nid = a["partner"], f"{p['id']}/v{a['nr']}"
            if (tavs := navnloes_aegtefaelle(p, a)) is not None:
                # vielsen hænges på ham, for det er mandens post, der bærer den i de øvrige kilder
                ud.append(_node(u, nid, "partner", tavs, {"mand": "kvinde", "kvinde": "mand"}.get(p["koen"], "ukendt")) | {
                    "partner_til": p["id"], "viet": a["vielse"],
                    "vielser": [{"nr": a["nr"], "partner": p["id"], "dato": a["vielse"], "skilt": False}]})
            if q and q["navn"]:
                m = _node(u, nid, "partner", q, {"mand": "kvinde", "kvinde": "mand"}.get(p["koen"], "ukendt"))
                m["partner_til"], m["viet"] = p["id"], a["vielse"]
                ud.append(m)
            n["vielser"].append({"nr": a["nr"], "partner": nid if q and q["navn"] else None, "dato": a["vielse"],
                                 "skilt": a["skilt"]})
        for i, q in enumerate(p.get("foraeldre") or []):
            m = _node(u, f"{p['id']}/f{i + 1}", "foraelder", q, "mand" if i == 0 else "kvinde")
            ud.append(m)
            if i == 0:
                n["foraelder"] = m["id"]
    paa_id = {n["id"]: n for n in ud}
    # overhovedets søskende har samme forælder; det er bogens overskrift omsat til et familiebånd
    for n in ud:
        sk = n.get("slaegtskab")
        if sk and sk["art"] == "søskende" and sk["led_op"] == 1:
            h = next(p for p in res["poster"] if p["id"] == n["id"]).get("overhoved_id")
            n["foraelder"] = paa_id[h]["foraelder"] if h in paa_id else None
    return ud


def noder_af_stamtavle(poster: list[dict], udgave: str) -> list[dict]:
    """Det validerede stamtavleudtræk fra /daa-extract (`clean*.json`)."""
    ud, paa_nr = [], {}

    def begiv(f: dict | None) -> dict:
        f = {"date_raw": f} if isinstance(f, str) else f or {}
        # ældre udtræk har kun den trykte dato (»28. Febr. 1877«)
        d = f if f.get("date_min") else laes_dato((f.get("date_raw") or "").lower().lstrip("*† "))
        return {"raa": f.get("date_raw") or "", "min": d.get("date_min") or d.get("min"),
                "max": d.get("date_max") or d.get("max"), "sted": f.get("sted"), "sogn": None}
    for p in poster:
        fakta = p.get("facts") or []
        en = {k: next((f for f in fakta if f["faktatype"] == k), None) for k in ("fødsel", "død", "titel")}
        nid = f"{udgave}#{p['linje']}-{p['nr']}{(p.get('nr_label') or '').lstrip('0123456789')}"
        n = {"id": nid, "udgave": udgave, "rolle": "post", "navn": p["navn"], "kaldenavn": None, "koen": p["koen"],
             "foedsel": begiv(en["fødsel"]), "doed": begiv(en["død"]), "titel": (en["titel"] or {}).get("vaerdi"),
             "foedenavn": None, "stilling": [], "foraelder": None, "vielser": [], "prosa": p.get("narrative") or ""}
        ud.append(n)
        paa_nr.setdefault((p["linje"], p["nr"]), n)
        for a in p.get("aegteskaber") or []:
            pid = f"{nid}/v{a['ordinal']}"
            viet = begiv({"date_raw": a.get("dato_raw"), "date_min": a.get("date_min"), "date_max": a.get("date_max"),
                          "sted": a.get("sted")})
            ud.append({"id": pid, "udgave": udgave, "rolle": "partner", "navn": a["partner_navn"], "kaldenavn": None,
                       "koen": {"mand": "kvinde", "kvinde": "mand"}.get(p["koen"], "ukendt"),
                       "foedsel": begiv(a.get("partner_foedsel")), "doed": begiv(a.get("partner_doed")), "titel": None,
                       "foedenavn": None, "stilling": list(a.get("partner_erhverv") or []), "foraelder": None,
                       "vielser": [], "partner_til": nid, "viet": viet, "prosa": a.get("kilde_span") or ""})
            n["vielser"].append({"nr": a["ordinal"], "partner": pid, "skilt": bool(a.get("skilt")), "dato": viet})
    # »børn nr. 84-85« gælder forælderens egen linje; en anden linje tæller kun, når ingen i linjen gør krav på barnet
    for egen in (True, False):
        for p in poster:
            b = p.get("boern") or {}
            if not (isinstance(b, dict) and b.get("nr_range") and all(isinstance(x, int) for x in b["nr_range"])):
                continue
            if not egen and (not b.get("linje") or b["linje"] == p["linje"] or
                             (p["linje"], b["nr_range"][0]) in paa_nr and b["nr_range"][0] > p["nr"]):
                continue
            for nr in range(b["nr_range"][0], b["nr_range"][-1] + 1):
                barn = paa_nr.get((p["linje"] if egen else b["linje"], nr))
                if barn and barn["foraelder"] is None and barn is not paa_nr[(p["linje"], p["nr"])]:
                    barn["foraelder"] = paa_nr[(p["linje"], p["nr"])]["id"]
    return ud


# ---------------------------------------------------------------- kobling

def _dag(b: dict) -> str | None:
    return b.get("min") if b.get("min") and b.get("min") == b.get("max") else None


def _faelles_navn(a: dict, b: dict) -> bool:
    x, y = ([lydnoegle(z) for z in navneled(n["navn"])] for n in (a, b))
    if not x or not y:
        return False
    kald = [{lydnoegle(z) for z in navneled(n["kaldenavn"])} for n in (a, b) if n["kaldenavn"]]
    faelles = set(x) & set(y)
    if len(kald) == 2 and kald[0] & kald[1] or len(faelles) >= 2:
        return True
    if len(kald) == 1:
        return bool(faelles & kald[0])
    return not kald and x[0] == y[0]


def _samme_fornavne(a: dict, b: dict, slaegt: set[str]) -> bool:
    """Første navn eller kaldenavn er det samme, og de har ikke hver sit fornavn, den anden mangler: »Carl Otto« og »Carl Frederik« er brødre."""
    x, y = ([lydnoegle(z) for z in navneled(n["navn"], slaegt)] for n in (a, b))
    kald = [{lydnoegle(z) for z in navneled(n["kaldenavn"])} for n in (a, b)]
    return bool(x and y) and (x[0] == y[0] or bool(kald[0] & {*y, *kald[1]} or kald[1] & set(x))) and not (set(x) - set(y) and set(y) - set(x))


def _aarsafstand(a: dict | None, b: dict | None) -> int | None:
    x, y = ((z or {}).get("min") for z in (a, b))
    return abs(int(x[:4]) - int(y[:4])) if x and y else None


def _samme_aegtefaelle(m: dict, n: dict) -> bool:
    """Navnet skal passe, og et afvigende fødselsår kræver, at vielsen er den samme.  Er den ene uden navn (enkens mand), er
    det vielsesåret alene, der afgør det."""
    vielse = _aarsafstand(m.get("viet"), n.get("viet"))
    if not m["navn"] or not n["navn"]:
        return vielse == 0
    foedt = _aarsafstand(m["foedsel"], n["foedsel"])
    # er et fødselsår ukendt, må vielserne i hvert fald ikke sige hver sit
    return _faelles_navn(m, n) and (vielse == 0 or (vielse is None if foedt is None else foedt <= 1))


def kobl(udgaver: list[list[dict]], rettelser: dict | None = None, slaegt: set[str] = frozenset()) -> tuple[dict[str, int], list[dict], list[dict]]:
    """node-id → identitet; plus reglen for hver kobling og de næsten-træf, der ikke blev koblet.  `slaegt`: slægtsnavnet, som søskende har til fælles."""
    ident: dict[str, int] = {}
    medl: dict[int, list[dict]] = {}
    grunde: list[dict] = []
    mulige: list[dict] = []
    samme = [(k["a"], k["b"]) for k in (rettelser or {}).get("samme", [])]
    faste: dict[str, list[str]] = {}        # node → hele dens gruppe: er a = c og b = c, er a = b, også før c er læst
    for a, b in samme:
        gruppe = list(dict.fromkeys([*faste.get(a, [a]), *faste.get(b, [b])]))
        faste |= dict.fromkeys(gruppe, gruppe)

    def fast(n: dict) -> int | None:
        return next((ident[x] for x in faste.get(n["id"], []) if x in ident), None)

    def bundet_til(n: dict) -> str | None:
        """Den post, noden genkendes gennem: barnets forælder, ægtefællens mand eller kone, notens barn."""
        if n["rolle"] == "partner":
            return n["partner_til"]
        ejer = n["id"].rsplit("/", 1)[0]
        return ejer if n["rolle"] == "foraelder" else n["foraelder"] if not (n["foraelder"] or "").startswith(f"{ejer}/") else None
    forskellige = {frozenset((k["a"], k["b"])) for k in (rettelser or {}).get("forskellige", [])}
    partner_af: dict[str, str] = {}
    for u in udgaver:
        for n in u:
            for v in n["vielser"]:
                if v["partner"]:
                    partner_af[v["partner"]] = n["id"]

        def ok(i: int, n: dict) -> bool:
            return not any(frozenset((m["id"], n["id"])) in forskellige for m in medl[i])

        def ledig(i: int, n: dict) -> bool:
            """To hustruer eller to søskende i samme udgave er to personer, medmindre fødselsdatoen siger andet.  Den samme
            mand kan derimod stå både som far i en note og som en enkes afdøde mand."""
            return ok(i, n) and all(m["udgave"] != n["udgave"] or m["rolle"] != n["rolle"] for m in medl[i])

        def saet(n: dict, i: int, regel: str) -> None:
            ident[n["id"]] = i
            medl.setdefault(i, []).append(n)
            grunde.append({"node": n["id"], "identitet": i, "regel": regel})

        venter = sorted(u, key=lambda n: ("post", "partner", "foraelder").index(n["rolle"]))
        rest = []
        for n in venter:
            if (j := fast(n)) is not None:
                saet(n, j, "AFGJORT")
                continue
            d = _dag(n["foedsel"])
            hits = {i for i, ms in medl.items() if d and any(
                _dag(m["foedsel"]) == d and _faelles_navn(m, n) for m in ms) and ok(i, n)}
            if len(hits) > 1:
                # tvillinger med et fælles mellemnavn: flest fælles navneled vinder, men kun når én er bedst
                led = {lydnoegle(z) for z in navneled(n["navn"])}
                point = {i: max(len(led & {lydnoegle(z) for z in navneled(m["navn"])}) for m in medl[i]) for i in hits}
                hits = {i for i in hits if point[i] == max(point.values())}
            if len(hits) == 1:
                saet(n, hits.pop(), "FOEDSELSDATO_OG_NAVN")
            elif hits:
                raise SammenligningsFejl(f"FLERE_MULIGE:{n['id']}")
            else:
                rest.append(n)
        udsat: set[str] = set()
        ventet: Counter = Counter()
        for n in rest:          # listen vokser, når en post må vente på den, den er koblet til
            if (j := fast(n)) is not None:
                saet(n, j, "AFGJORT")
                continue
            # hans familie venter med; loftet gælder kun poster, der er bundet til hinanden i ring
            if (p := bundet_til(n)) not in ident and (p in udsat or p in ventet) and ventet[n["id"]] < len(u):
                ventet[n["id"]] += 1
                rest.append(n)
                continue
            i = regel = None
            soeskende: set[int] = set()
            if n["rolle"] == "partner" and n["partner_til"] in ident:
                h = {ident[v["partner"]] for m in medl[ident[n["partner_til"]]] for v in m["vielser"]
                     if v["partner"] in ident and v["partner"] != n["id"]}
                h |= {ident[partner_af[m["id"]]] for m in medl[ident[n["partner_til"]]] if m["id"] in partner_af
                      and partner_af[m["id"]] in ident}
                # en mand, enken er bundet til som post, bærer vielsen i sin egen post
                egne = {ident[v["partner"]]: v["dato"] for m in medl[ident[n["partner_til"]]] for v in m["vielser"]
                        if v["partner"] in ident}
                egne |= {ident[partner_af[m["id"]]]: m["viet"] for m in medl[ident[n["partner_til"]]]
                         if partner_af.get(m["id"]) in ident and m.get("viet")}
                h = {x for x in h if ledig(x, n) and any(
                    _samme_aegtefaelle(m if m.get("viet") else m | {"viet": egne.get(x)}, n) for m in medl[x])}
                if len(h) == 1:
                    i, regel = h.pop(), "AEGTEFAELLE_OG_NAVN"
            elif n["foraelder"] in ident:
                f = ident[n["foraelder"]]
                h = {ident[m["id"]] for ms in medl.values() for m in ms
                     if m["foraelder"] in ident and ident[m["foraelder"]] == f and _faelles_navn(m, n)
                     and (not _dag(m["foedsel"]) or not _dag(n["foedsel"]))
                     and (_aarsafstand(m["foedsel"], n["foedsel"]) or 0) <= 1}
                h = {x for x in h if ledig(x, n)}
                # Samme forælder og et fælles navneled har brødre også: strider fornavnene, afgør et menneske det.
                soeskende = {x for x in h if not any(_samme_fornavne(m, n, slaegt) for m in medl[x])}
                h -= soeskende
                if len(h) == 1:
                    i, regel = h.pop(), "FORAELDER_OG_NAVN"
            if i is None:
                # samme barn, samme navn og fødselsår inden for et år: datoen er trykt forskelligt, personen er den samme
                aar = (n["foedsel"].get("min") or "")[:4]
                h = {ident[m["foraelder"]] for b in u if b["foraelder"] == n["id"] and b["id"] in ident
                     for m in medl[ident[b["id"]]] if m["foraelder"] in ident}
                h = {x for x in h if ledig(x, n) and any(
                    _faelles_navn(m, n) and (not aar or not m["foedsel"].get("min") or
                                             abs(int(aar) - int(m["foedsel"]["min"][:4])) <= 1) for m in medl[x])}
                if len(h) == 1:
                    i, regel = h.pop(), "BARN_OG_NAVN"
            if i is None and n["id"] not in udsat and any(m["id"] in faste.get(n["id"], []) and m is not n for m in rest):
                udsat.add(n["id"])      # den anden kan være kendt gennem sin familie; ellers mødes de, når den er sat
                rest.append(n)
                continue
            if i is None:
                aar = (n["foedsel"].get("min") or "")[:4]
                for j, ms in medl.items():
                    samme_dag = _dag(n["foedsel"]) and any(_dag(m["foedsel"]) == _dag(n["foedsel"]) for m in ms)
                    naer = aar and any(abs(int(aar) - int(m["foedsel"]["min"][:4])) <= 1 and set(navneled(m["navn"])) and
                                       set(navneled(m["navn"])) == set(navneled(n["navn"]))
                                       for m in ms if m["foedsel"].get("min"))
                    if (samme_dag or naer) and ok(j, n) and n["udgave"] not in {m["udgave"] for m in ms}:
                        mulige.append({"node": n["id"], "identitet": j, "hvorfor": "SAMME_DAG" if samme_dag else "NAER"})
                    elif j in soeskende:
                        mulige.append({"node": n["id"], "identitet": j, "hvorfor": "SAMME_FORAELDER"})
                i, regel = max(medl, default=0) + 1, "NY"
            saet(n, i, regel)
    # en enkes mand uden navn får sit navn fra den kilde, der nævner ham med den samme vielse; rækkefølgen er uden betydning
    par = [(n["id"], v["partner"], v["dato"]) for u in udgaver for n in u if n["navn"] for v in n["vielser"] if v["partner"] in ident]
    par += [(b, a, d) for a, b, d in par]
    navngivet = {j for j, ms in medl.items() if any(m["navn"] for m in ms)}
    for j in sorted(set(medl) - navngivet):
        h = {ident[a] for m in medl[j] for a, b, d in par if ident[b] == ident.get(m.get("partner_til")) and ident[a] in navngivet
             and _aarsafstand(m.get("viet"), d) == 0 and ok(ident[a], m)}
        if len(h) == 1:
            i = h.pop()
            for m in medl.pop(j):
                ident[m["id"]] = i
                medl[i].append(m)
                next(g for g in grunde if g["node"] == m["id"]).update(identitet=i, regel="ENKENS_MAND")
        elif not h:
            # kilderne kan være et år uenige om vielsen; det afgør et menneske
            naer = {(m["id"], ident[a]) for m in medl[j] for a, b, d in par if ident[b] == ident.get(m.get("partner_til"))
                    and ident[a] in navngivet and _aarsafstand(m.get("viet"), d) == 1 and ok(ident[a], m)}
            mulige += [{"node": n, "identitet": i, "hvorfor": "ENKENS_VIELSE_NAER"} for n, i in sorted(naer)]
    if any(a in ident and b in ident and (ident[a] == ident[b]) is not ens
           for par, ens in ((samme, True), ([tuple(sorted(x)) for x in forskellige if len(x) == 2], False)) for a, b in par):
        raise SammenligningsFejl("FAST_KOBLING_UDEN_VIRKNING")      # et menneskes svar må ikke forsvinde stille
    return ident, grunde, mulige


# ---------------------------------------------------------------- fakta og udfald

def fakta(noder: list[dict], ident: dict[str, int], slaegt: set[str]) -> dict[str, dict]:
    """Én identitets oplysninger i én udgave.  Posten går forud for noten om ham som ægtefælle eller forælder."""
    ud: dict[str, dict] = {}

    def saet(k: str, v, raa, n: dict) -> None:
        if v and k not in ud:
            ud[k] = {"v": v, "raa": raa, "node": n["id"]}
    for n in sorted(noder, key=lambda n: (n["navn"] is None, ("post", "partner", "foraelder").index(n["rolle"]))):
        foedt = set(navneled(n["foedenavn"], {"komtesse", "baronesse"}))
        led = navneled(n["navn"], slaegt | foedt)
        saet("navn", led, n["navn"], n)
        if "navn" in ud and ud["navn"]["node"] == n["id"] and foedt:
            ud["navn"]["foedt"] = sorted(foedt)
        for k in ("foedsel", "doed"):
            b = n[k]
            if b.get("min"):
                saet(f"{k}_dato", (b["min"], b["max"]), b["raa"], n)
            if k == "foedsel":
                saet("foedsel_sted", b.get("sted_udledt") or (b.get("sted") if b.get("sted") != "sst." else None),
                     b.get("sted"), n)
                saet("foedsel_sogn", b.get("sogn"), b.get("sogn"), n)
        titel = fold(n["titel"] or "").replace("lens", "")
        saet("titel", _TITELORD.get(titel, titel), n["titel"], n)
        saet("stilling", sorted({_stilling_noegle(x) for x in n["stilling"]} - {""}), "; ".join(n["stilling"]), n)
        if n["foraelder"] in ident:
            saet("foraelder", ident[n["foraelder"]], n["foraelder"], n)
        for v in n["vielser"]:
            if v["partner"] in ident:
                j = ident[v["partner"]]
                d = v["dato"]
                if d.get("min"):
                    saet(f"vielse_dato:{j}", (d["min"], d["max"]), d["raa"], n)
                saet(f"vielse_sted:{j}", d.get("sted_udledt") or (d.get("sted") if d.get("sted") != "sst." else None),
                     d.get("sted"), n)
                saet(f"skilt:{j}", "skilt" if v["skilt"] else None, "skilt", n)
    return ud


def _i_prosa(k: str, g: dict, noder: list[dict]) -> tuple[str, str | None]:
    """Stamtavlen skriver stillinger og dåbskirker i løbende tekst; listens ord slås op dér som hele ord."""
    kilde = " ".join(n["navn"] if k == "titel" else n.get("prosa") or "" for n in noder)
    prosa = f" {fold(kilde)} "
    if k == "foedsel_sogn":
        ord_ = [" ".join(x for x in fold(g["raa"]).split() if x not in _SOGNORD)]
    elif k == "titel":
        ord_ = [g["v"]]
    else:
        ord_ = [fold(re.sub(r"\(.*?\)", " ", x)) for x in g["raa"].split(";")]
    ord_ = [x for x in ord_ if x]
    # »Prøv.« er en forkortelse og må ramme begyndelsen af et ord; »G.« er for kort til at bevise noget
    kort = k == "foedsel_sogn" and not re.search(r"\s", ord_[0] if ord_ else "") and len(ord_[0] if ord_ else "") <= 5
    if kort and len(ord_[0]) < 3:
        return "ikke_genfundet", "forkortelsen er for kort til opslag"
    fundet = [x for x in ord_ if (f" {x}" if kort else f" {x} ") in prosa]
    if ord_ and len(fundet) == len(ord_):
        return "bekraeftet", "i prosaen"
    return ("aendret", f"delvis i prosaen ({len(fundet)} af {len(ord_)})") if fundet else ("ikke_genfundet", None)


def _med_foedenavn(g: dict, n: dict) -> tuple[str, str] | None:
    """»Clara Smed, født Møller« og »Clara Møller« er samme navn; fødenavnet er kun kendt i den ene udgave."""
    for a, b in ((g, n), (n, g)):
        foedt = [lydnoegle(x) for x in a.get("foedt") or []]
        if foedt and all(any(_ens_led(x, lydnoegle(y)) for y in b["v"]) for x in foedt) \
                and any(_ens_led(lydnoegle(x), lydnoegle(y)) for x in a["v"] for y in b["v"]):
            return "bekraeftet", "fødenavn"
    return None


def bedoem(k: str, gl, ny) -> tuple[str, str | None]:
    """(udfald, nuance) for en oplysning, der findes begge steder."""
    art = k.split(":")[0]
    if art.endswith("_dato"):
        if gl == ny:
            return "bekraeftet", None
        if gl[0] <= ny[0] and ny[1] <= gl[1]:
            return "nyt", "mere præcis"
        if ny[0] <= gl[0] and gl[1] <= ny[1]:
            return "bekraeftet", "mindre præcis"
        return "modstrid", None
    if art.endswith("_sted") or art == "foedsel_sogn":
        return ("bekraeftet", None) if _ens_sted(gl, ny) else ("modstrid", None)
    if art == "navn":
        a, b = set(gl), set(ny)
        if a == b:
            return "bekraeftet", None
        x, y = [lydnoegle(z) for z in gl], [lydnoegle(z) for z in ny]
        for led in list(x):
            # det nærmeste led først, så Anna Marie/Marie Anna ikke parres på kryds
            ens = max((z for z in y if _ens_led(led, z)), key=lambda z: SequenceMatcher(None, led, z).ratio(), default=None)
            if ens:
                x.remove(led)
                y.remove(ens)
        if not x and not y:
            return "bekraeftet", "anden stavemåde"
        if not x:
            return "nyt", "mere fuldstændigt"
        return ("bekraeftet", "kortere") if not y else ("modstrid", "navneled")
    if gl == ny:
        return "bekraeftet", None
    return ("aendret", None) if art in SKIFTENDE else ("modstrid", None)


def sammenlign(udgaver: list[tuple[str, list[dict]]], ident: dict[str, int], slaegt: set[str],
               prosa_udgave: str | None = None, afgjort: dict | None = None) -> list[dict]:
    """Ét udfald pr. oplysning pr. udgave, holdt op mod det seneste, de tidligere udgaver siger.

    `afgjort`: (node i den nye udgave, oplysning) → (udfald, grund), når kilderne selv forklarer en forskel."""
    kendt: dict[int, dict[str, dict]] = {}
    set_sidst: dict[int, str] = {}
    ud: list[dict] = []
    forrige = None
    for navn, noder in udgaver:
        i_dag: dict[int, list[dict]] = {}
        for n in noder:
            i_dag.setdefault(ident[n["id"]], []).append(n)
        foerste = not kendt
        for i, ns in i_dag.items():
            f = fakta(ns, ident, slaegt)
            if foerste:
                kendt[i] = {k: v | {"udgave": navn} for k, v in f.items()}
                continue
            base = {"udgave": navn, "identitet": i}
            if i not in kendt:
                ud.append(base | {"oplysning": "person", "udfald": "nyt", "ny": ns[0]["navn"], "node": ns[0]["id"],
                                  "nuance": f"{len(f)} oplysninger"})
                kendt[i] = {k: v | {"udgave": navn} for k, v in f.items()}
                continue
            for k in sorted(set(f) | set(kendt[i])):
                g, n = kendt[i].get(k), f.get(k)
                r = base | {"oplysning": k, "gammel": g and g["raa"], "gammel_udgave": g and g["udgave"],
                            "ny": n and n["raa"], "node": (n or g)["node"], "nuance": None}
                if g is None:
                    r["udfald"] = "nyt"
                elif n is None:
                    i_prosa = navn == prosa_udgave and k in ("stilling", "titel", "foedsel_sogn")
                    if (g["udgave"] != set_sidst[i] and not i_prosa) or not any(x["navn"] for x in ns):
                        continue        # bortfaldet er allerede meldt, eller listen nævner ham kun som enkens afdøde mand
                    r["udfald"] = "ikke_genfundet"
                    if i_prosa:         # stamtavlen spørges altid, også om det, en senere liste udelod
                        r["udfald"], r["nuance"] = _i_prosa(k, g, ns)
                else:
                    r["udfald"], r["nuance"] = bedoem(k, g["v"], n["v"])
                    if k == "navn" and r["udfald"] == "modstrid":
                        r["udfald"], r["nuance"] = _med_foedenavn(g, n) or (r["udfald"], r["nuance"])
                if (f"{n['node'] if n else None}", k) in (afgjort or {}):
                    r["foer_afgoerelse"] = r["udfald"]
                    r["udfald"], r["nuance"] = afgjort[(n["node"], k)]
                ud.append(r)
                if n is not None:
                    kendt[i][k] = (g if r["nuance"] in ("mindre præcis", "kortere") else n) | {"udgave": navn}
        for i in kendt:
            if not foerste and i not in i_dag and set_sidst[i] == forrige:
                ud.append({"udgave": navn, "identitet": i, "oplysning": "person", "udfald": "ikke_genfundet", "ny": None,
                           "gammel": (kendt[i].get("navn") or {}).get("raa"), "node": None,
                           "nuance": "kendt død" if "doed_dato" in kendt[i] else "ingen oplysning om hvorfor"})
        set_sidst |= dict.fromkeys(i_dag, navn)
        forrige = navn
    return ud


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("lister", nargs="+", type=Path)
    ap.add_argument("--stamtavle", type=Path)
    ap.add_argument("--stamtavle-udgave", default="daa:2018-20")
    ap.add_argument("--gammel-stamtavle", type=Path, help="seneste stamtavle FØR listerne; de holdes så op mod den")
    ap.add_argument("--gammel-udgave", default="daa:1939")
    ap.add_argument("--slaegtsnavn", action="append", default=[])
    ap.add_argument("--rettelser", type=Path)
    ap.add_argument("--ud", type=Path)
    a = ap.parse_args(argv)
    udg: list[tuple[str, list[dict]]] = []
    if a.gammel_stamtavle:
        udg.append((a.gammel_udgave, noder_af_stamtavle(json.loads(a.gammel_stamtavle.read_text(encoding="utf-8")),
                                                        a.gammel_udgave)))
    for f in a.lister:
        res = json.loads(f.read_text(encoding="utf-8"))
        if res["ulaeste_linjer"] or res["afvigelser"]:
            print(f"FEJL LISTEN_ER_IKKE_REN {res['udgave']}", file=sys.stderr)
            return 2
        udg.append((res["udgave"], noder_af_liste(res)))
    if a.stamtavle:
        udg.append((a.stamtavle_udgave, noder_af_stamtavle(json.loads(a.stamtavle.read_text(encoding="utf-8")),
                                                           a.stamtavle_udgave)))
    slaegt = {x for n in a.slaegtsnavn or ["Reventlow", "Reventlou"] for x in fold(n).split()}
    ret = json.loads(a.rettelser.read_text(encoding="utf-8")) if a.rettelser else None
    try:
        ident, grunde, mulige = kobl([n for _, n in udg], ret, slaegt)
    except SammenligningsFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    # stamtavlernes øvrige slægt er ikke en del af sammenligningen
    stam = {a.stamtavle_udgave if a.stamtavle else None, a.gammel_udgave if a.gammel_stamtavle else None}
    listet = {ident[n["id"]] for u, ns in udg if u not in stam for n in ns}
    udg = [(u, [n for n in ns if ident[n["id"]] in listet] if u in stam else ns) for u, ns in udg]
    mulige = [m for m in mulige if ident[m["node"]] in listet or m["identitet"] in listet]
    def noegle(o: str) -> str:      # »vielse_dato:<partnerens node>«; identitetsnumre skifter med input og skrives ikke i filen
        art, _, node = o.partition(":")
        return f"{art}:{ident.get(node, node)}" if node else o
    afgjort = {(x["node"], noegle(x["oplysning"])): (x["udfald"], x["grund"]) for x in (ret or {}).get("forklaret", [])}
    if any(u not in UDFALD for u, _ in afgjort.values()):
        print("FEJL UKENDT_UDFALD", file=sys.stderr)
        return 2
    r = sammenlign(udg, ident, slaegt, a.stamtavle_udgave if a.stamtavle else None, afgjort)
    brugt = {(x["node"], x["oplysning"]) for x in r if "foer_afgoerelse" in x}
    if len(brugt) != len(afgjort):      # en afgørelse, der ikke rammer, er forældet og må ikke forsvinde lydløst
        print(f"FEJL AFGOERELSE_RAMMER_IKKE {len(afgjort) - len(brugt)}", file=sys.stderr)
        return 2
    if a.ud:
        write_private_replace(a.ud, json.dumps({"udgaver": [u for u, _ in udg], "udfald": r, "koblinger": grunde,
                                                "mulige": mulige, "identitet": ident}, ensure_ascii=False, indent=1) + "\n")
    ubrugte = sum(not {k["a"], k["b"]} <= set(ident) for art in ("samme", "forskellige") for k in (ret or {}).get(art, []))
    print(json.dumps({"identiteter": len({ident[n["id"]] for _, ns in udg for n in ns}),
                      "regler": dict(Counter(g["regel"] for g in grunde if g["node"] in
                                             {n["id"] for _, ns in udg for n in ns})),
                      "mulige": len(mulige), "ubrugte_koblinger": ubrugte}, ensure_ascii=False))
    for u, _ in udg[1:]:
        for art, flt in (("personer", True), ("oplysninger", False)):
            c = Counter(x["udfald"] for x in r if x["udgave"] == u and (x["oplysning"] == "person") == flt)
            print(u, art, " ".join(f"{k}={c[k]}" for k in UDFALD))
    return 0


if __name__ == "__main__":
    sys.exit(main())
