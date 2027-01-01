#!/usr/bin/env python3
"""Viser et tillægs plan som ét ark, og læser svarene fra det.  Ingen database, ingen eksterne filer.

  presens_tillaeg_ark.py byg tillaeg.json --eksport importklar.json --basis basis.json --ud ark.html
  presens_tillaeg_ark.py svar tillaeg.json arksvar.json --kobling kobling.json --ud-svar svar.json --ud-kobling kobling.json
                                 [--eksport importklar.json --udelad udelad.json]
  presens_tillaeg_ark.py godkend tillaeg.json godkendelse.json --eksport importklar.json --poster poster.json --basis basis.json
                                 --sammenligning sammenligning.json --ny-basis basis2.json

Arket har to skridt.  Er der **kort** (tvivl), hentes svarene som `arksvar.json`, `svar` deler dem i `svar.json` og `kobling.json`, og
planen laves igen.  Er der ingen, godkendes hver **del** samlet i `godkendelse.json`, som er bundet til planens kontrolsum.  Intet er
valgt på forhånd.  `godkend` prøver, at godkendelsen gælder netop denne plan, og skriver det, næste liste skal holdes op mod: kun det, der er
godkendt.  Valgte et svar at holde en person helt ude, kræver `svar` også `--eksport` og `--udelad`; kør så eksporten igen med
`--udelad`.  Arket rummer bogens tekst om nulevende uden bopæl: det skrives privat (0600), og stdout er kun antal.
"""
from __future__ import annotations

import argparse
import copy
import json
import sys
from collections import Counter
from html import escape
from pathlib import Path

import presens_udelad
from presens_basis import SKREVET, TillaegFejl, laeg_til, skriv, write_private_replace
from presens_tillaeg import kontrol_bopael, kontrolsum, laeg_plan, laes_noder, uroert

#: del → (overskrift, hvad en godkendelse betyder)
DELE = {
    "bekraeftet": ("Bekræftet", "Bogen siger det samme som os. Bogen kommer på som ekstra kilde."),
    "mere_praecis": ("Mere præcist", "Bogen er mere præcis end os. Bogens ord lægges ved siden af vores; det, der vises, ændres ikke."),
    "nyt": ("Nyt om dem, vi har", "Vi har ikke oplysningen i forvejen. Den kommer til med bogen som kilde."),
    "aendret": ("Ændret", "Stilling eller titel er en anden end den, vi har. Den nye kommer til, og den gamle bliver stående."),
    "besvaret": ("Oplysninger, du har svaret om", "Det, der skrives efter dine svar om dem, vi har."),
    "nye": ("Nye personer og familiebånd", "Personerne oprettes. Står personen ikke som død i listen, kan kun redaktionen se personen."),
    "doedsfald": ("Dødsfald", "Listen siger, at personen er død, og det ved vi ikke. Datoen kommer med; en redaktør skal selv registrere personen som død."),
}
_ART = {"navn": "Navn", "fødsel": "Fødsel", "død": "Død", "titel": "Titel", "stilling": "Stilling", "vielse": "Vielse"}
_NAVN_PAA_MODSTRID = {"FOEDSEL": "fødslen", "DOED": "dødsfaldet", "NAVN": "navnet", "VIELSE": "vielsen", "TITEL": "titlen", "STILLING": "stillingen"}
_SPOERGSMAAL = {
    "MULIGT_TRAEF": "Er det en, vi allerede har?",
    "MULIG_DUBLET": "Er det den samme person som en anden?",
    "UDEN_BAAND": "Personen har ingen forbindelse til nogen, vi har. Skal personen oprettes?",
    "LEVENDE_ELLER_DOED": "Personen står to steder i listen, det ene sted som død og det andet uden dødstegn. Var personen død, da bogen udkom?",
    "FLERE_FAMILIER": "Vi har parret i flere familier. Hvilken gælder det?",
    "IKKE_ET_PAR": "Vi har begge, men ikke som et par. Båndet kan kun blive i teksten.",
    "FAMILIE_MED_EN_PARTNER": "Vi har børnene, men ikke hvem de er med. Skal parret have sin egen familie?",
    "NYT_BAAND_TIL_KENDT": "Vi har begge, men ikke som forælder og barn. Båndet kan kun blive i teksten.",
    "ANDEN_FORAELDER_UVIS": "Listen siger ikke, hvem den anden forælder er. Hvilken familie hører barnet til?",
    "FORAELDER_UDEN_POST": "Forælderen er kun nævnt i barnets post. Er båndet rigtigt?",
    "IKKE_ALMINDELIGT_BARN": "Teksten kan tyde på adoption, pleje- eller stedbarn. Hvad er barnet?",
    "SLAEGT_IKKE_GENNEM_FAREN": "Båndet går ikke gennem en far fra slægten. Hører barnet til slægten?",
    "DATO_KAN_IKKE_LAESES": "En dato kan ikke læses. Hvad gør vi?",
    "NAVN_KAN_IKKE_SAMMENLIGNES": "Navnene kan ikke sammenlignes. Hvad gør vi?",
    "NY_ADELSTITEL": "Bogen giver en adelstitel, vi ikke har. Skal den med?",
    "TIDLIGERE_SLETTET": "Her er tidligere slettet en tekst. Skal personen med?",
}
_FRAVALG = {"FRAVALGT_TIDLIGERE": "fravalgt ved en tidligere liste", "IKKE_ALMINDELIGT_BARN": "adoptiv-, pleje- eller stedbarn",
            "FORAELDER_UDEN_POST": "forælder kun i en note"}
_ROLLE = {"barn": "et barn af", "ægtefælle": "en ægtefælle til", "forælder": "en forælder til"}
_VALG = {
    "ny": "En ny person: opret", "ikke_oprettet": "Opret ikke personen", "kendt": "Ja, det er", "kobling": "Samme person som",
    "familie": "Familien", "opret": "Ja, opret familien", "godkend": "Ja, båndet er rigtigt", "kun_oplysning": "Nej, lad det blive i bogens tekst",
    "barn": "Almindeligt barn", "adoptivbarn": "Adoptivbarn", "plejebarn": "Plejebarn", "stedbarn": "Stedbarn",
    "med_slaegt": "Ja, med slægten", "uden_slaegt": "Nej, uden slægt", "modstrid": "Gem bogens oplysning ved siden af vores",
    "modstrid_vaelg_om": "Gem den, og bed redaktøren vælge om: bogen har nok ret", "kun_i_teksten": "Tag den ikke med",
    "levende": "Nej, levende", "doed": "Ja, død",
    "aendret": "Ja, tag titlen med", "nyt_faktum": "Ja, tag titlen med",
    "udelad": "Nej, hold personen helt ude",
}
_VIRKNING = {
    "ny_levende_i_familien": "Får et medlem, der står som levende, og er derfor skjult for gæster og medlemmer.",
    "ny_familie_hos_kendt": "En, vi har, får en ny familie. Kan gæster se personen, kan de også se en familie uden navne.",
    "foraelder_faar_flere_familier_med_boern": "Forælderen får børn i flere familier. Bogens kilde på de ældre børn kan forsvinde for gæster.",
}


def valg_tekst(grund: str, valg: str) -> str:
    if (grund, valg) == ("TIDLIGERE_SLETTET", "ny"):
        return "Ja, opret"
    if valg == "kun_oplysning" and grund in ("MULIGT_TRAEF", "MULIG_DUBLET"):
        return "Kun en oplysning: opret ikke"
    return _VALG.get(valg, valg)


def spoergsmaal(grund: str) -> str:
    for start, slut in (("MODSTRID_", "Bogen og vi er uenige om {}. Hvad gør vi?"),
                        ("POSTERNE_ER_UENIGE_", "Personen står to steder i listen, og de er uenige om {}. Hvad gør vi?")):
        if grund.startswith(start):
            return slut.format(_NAVN_PAA_MODSTRID[grund[len(start):]])
    return _SPOERGSMAAL.get(grund, grund)       # et gammelt svar kan være på et spørgsmål, vi ikke længere stiller


def oplysningernes_dele(plan: dict) -> list[str | None]:
    """For hver påstand den del, den godkendes i; None, når den ikke skrives eller venter på et kort.  Alt om en ny person og vielsen i
    en ny familie godkendes sammen med dem; ellers afgør det, vi har i forvejen, og ikke listens egen anden post."""
    nye = {k for r in plan["personer"] if r["udfald"] == "ny" for k in r["noegler"]}
    nye_par = {r["nr"] for r in plan["relationer"] if r["udfald"] == "opret"}

    def en(u: dict) -> str | None:
        if u["udfald"] not in SKREVET:
            return None
        if u["noegle"] in nye or u.get("relation") in nye_par:
            return "nye"
        return "besvaret" if u["svar"] else {"nyt_faktum": "nyt"}.get(u["udfald_mod_basis"], u["udfald_mod_basis"])
    return [en(u) for u in plan["paastande"]]


def dele_i(plan: dict) -> dict[str, list[dict]]:
    """Delene i planen med de oplysninger, personer og familier, hver af dem skriver.  En ny persons oplysninger står hos personen."""
    ud: dict[str, list[dict]] = {d: [] for d in DELE}
    for u, d in zip(plan["paastande"], oplysningernes_dele(plan)):
        if d and d != "nye":
            ud[d].append(u)
    ud["nye"] = [r for r in plan["personer"] if r["udfald"] == "ny"] + [f for f in plan["familier"] if f["udfald"] in ("opret", "udvid")]
    meldt = {u["noegle"] for u in ud["doedsfald"]}
    ud["doedsfald"] += [r for r in plan["personer"] if r["doedsfald"] and not meldt & set(r["noegler"])]
    return {d: v for d, v in ud.items() if v}


def det_godkendte(plan: dict, dele: dict[str, str]) -> dict:
    """Planen, som den bliver udført: det, der er afvist, har udfaldet `afvist` og bliver ikke skrevet."""
    plan = copy.deepcopy(plan)
    nej = {d for d, v in dele.items() if v == "afvist"}
    raekker = [u for u, d in zip(plan["paastande"], oplysningernes_dele(plan)) if d in nej]
    if "nye" in nej:
        raekker += dele_i(plan)["nye"]
    if "doedsfald" in nej:
        for r in plan["personer"]:
            r["doedsfald"] = False
    for r in raekker:
        r["udfald"] = "afvist"
    return plan


def passer_til(plan: dict, eksport: dict, basis: dict) -> None:
    uroert(plan)
    if (plan["basis_sha256"], plan["eksport_sha256"]) != (kontrolsum(basis), kontrolsum(eksport)):
        raise TillaegFejl("ARK_FORAELDET")


class _Opslag:
    """Navne og værdier til visning, fra listen og fra det, vi har."""

    def __init__(self, plan: dict, eksport: dict, basis: dict):
        passer_til(plan, eksport, basis)
        self.eksport, self.basis = eksport, basis
        self.liste = {q["noegle"]: q for p in eksport["poster"] for q in p["personer"]}
        self.post = {q["noegle"]: p for p in eksport["poster"] for q in p["personer"]}
        self.node = {n["id"]: n for k in ("personer", "fravalgte") for p in basis[k] for n in p["noder"]}
        self.person = {p["id"]: p for k in ("personer", "fravalgte") for p in basis[k]}
        self.raekke = {r["id"]: r for r in plan["personer"]}
        self.id_af = {k: r["id"] for r in plan["personer"] for k in r["noegler"]}
        self.familie = {f["id"]: f["partnere"] for f in basis["familier"]} | {
            f["familie_id"]: f["partnere"] for f in plan["familier"] if f["familie_id"]}

    def paastand(self, noegle: str, type_: str) -> dict:
        return next((a for a in self.liste[noegle]["paastande"] if a["type"] == type_), {"trykt": None})

    def navn(self, i: str) -> str:
        if i in self.familie and i not in self.liste and i not in self.node:
            return self.par(i)
        noegler = [n["id"] for n in self.person[i]["noder"]] if i in self.person else self.raekke[i]["noegler"] if i in self.raekke else [i]
        if noegler == [i] and i not in self.node and i not in self.liste:
            return i                    # et gammelt svar kan nævne en, der ikke længere er her
        for k in noegler:
            n = self.node[k] if k in self.node else {"navn": self.paastand(k, "navn")["trykt"], "foedsel": {"raa": self.paastand(k, "fødsel")["trykt"]}}
            if n["navn"]:
                f = (n["foedsel"].get("raa") or "").lstrip("* ")
                return n["navn"] + (f" ({f})" if f else "")
        return "uden navn"

    def par(self, fid: str) -> str:
        return " og ".join(self.navn(p) for p in self.familie[fid])

    def hvem(self, u: dict) -> str:
        if "relation" not in u:
            return self.navn(u["noegle"])
        x = self.eksport["relationer"][u["relation"]]
        return " og ".join(self.navn(k) for k in (x["fra"], x["til"]) if k)

    def om(self, grund: str, noegler: list[str]) -> str:
        """Hvem et kort gælder: et om en vielse familien, og ellers hver person én gang, med vores navn.  Et gammelt svar kan have en post,
        der nu er koblet til en anden; så nævnes begge."""
        familier = [self.par(x) for x in noegler if x in self.familie] if grund.endswith("_VIELSE") else []
        return " · ".join(dict.fromkeys(familier or [self.navn(x) for x in noegler if self.id_af.get(x, x) == x or self.id_af[x] not in noegler]))

    def svar(self, kid: str, s: dict) -> tuple[str, str, str]:
        """(spørgsmålet, hvem det gælder, svaret i ord)"""
        grund, _, noegler = kid.partition(":")
        v, familie = s.get("vaerdi"), grund.startswith("UDEN_BAAND")
        paa = "" if not v else f"{', barn af' if familie else ':'} {self.par(v) if v in self.familie and s['valg'] != 'kendt' else self.navn(v)}"
        return spoergsmaal(grund), self.om(grund, noegler.split("+")), valg_tekst(grund, s["valg"]) + paa

    def kendt(self, i: str) -> str:
        """Det, vi har om en person, så to kan sammenlignes."""
        noder = self.person[i]["noder"]
        def foerst(k):
            return next((x for n in noder if (x := _noden(n[k]))), "")
        fam = [f for f in self.basis["familier"] if i in f["partnere"]]
        dele = [("født", foerst("foedsel")), ("død", foerst("doed")),
                ("gift med", ", ".join(self.navn(x) for f in fam for x in f["partnere"] if x != i)),
                ("barn af", "; ".join(self.par(f["id"]) for f in self.basis["familier"] if i in f["boern"] + f["boern_uvist"])),
                ("titel og stilling", ", ".join(dict.fromkeys([*self.person[i].get("titler", []), *(x for n in noder for x in n["stilling"])])))]
        return self.navn(i) + "".join(f"; {k} {v}" for k, v in dele if v)

    def bogens(self, u: dict) -> str:
        """Det trykte, med sted og sogn: det kan være dem, der er i modstrid."""
        if u["type"] == "vielse":
            return self.viet(self.eksport["relationer"][u["relation"]])
        return self.listens(u["noegle"], u["type"]) if u["type"] in ("fødsel", "død") else u["trykt"] or ""

    def listens(self, noegle: str, type_: str) -> str:
        a = self.paastand(noegle, type_)
        return _begivenhed(a["trykt"], a.get("sted_trykt"), a.get("sted"), a.get("sogn"))

    @staticmethod
    def viet(x: dict) -> str:
        return _begivenhed(x["trykt"], x["sted"], None, x["sogn"])

    def vores(self, u: dict) -> str:
        """Det, oplysningen er holdt op mod."""
        k, t = u["mod"], u["type"]
        if not k:
            return ""
        if t == "vielse":
            hvem = {n: r["id"] for r in self.raekke.values() for n in r["noegler"]}         # node → person, i listen og hos os
            hvem |= {n["id"]: p for p in self.person for n in self.person[p]["noder"]}
            def par(r):
                return {hvem.get(r["fra"]), hvem.get(r["til"])}
            x = par(self.eksport["relationer"][u["relation"]])
            if k not in self.node:      # listens egen anden post: den vielse mellem de samme to, der står der
                return next((self.viet(r) for r in self.eksport["relationer"] if r["type"] == "ægteskab" and r["fra"] == k and par(r) == x), "")
            return "; ".join(_noden(v["dato"]) for v in self.node[k]["vielser"] if v["dato"] and par({"fra": k, "til": v["partner"]}) == x)
        if k not in self.node:
            return self.listens(k, t) if t in ("fødsel", "død") else self.paastand(k, t)["trykt"] or ""
        n = self.node[k]
        if t in ("fødsel", "død"):
            return _noden(n[{"fødsel": "foedsel", "død": "doed"}[t]])
        if t == "navn":
            return n["navn"] or ""
        ejer = next(p for p in self.person.values() if any(m["id"] == k for m in p["noder"]))
        return "; ".join(dict.fromkeys(x for m in ejer["noder"] for x in [m["titel"], *m["stilling"]] if x)
                         | dict.fromkeys(ejer.get("titler") or []))


def _begivenhed(raa: str | None, sted: str | None, udledt: str | None, sogn: str | None) -> str:
    """Dato, sted og sogn; »sst.« med det sted, det peger på."""
    if udledt and udledt != sted:
        sted = f"{sted} (dvs. {udledt})" if sted else udledt
    return ", ".join(x for x in (raa if raa != sted else None, sted, sogn and f"sogn: {sogn}") if x)


def _noden(b: dict) -> str:
    return _begivenhed(b.get("raa"), b.get("sted"), b.get("sted_udledt"), b.get("sogn"))


def _tabel(o: _Opslag, raekker: list[dict]) -> str:
    ud = ["<table><tr><th>Person</th><th>Oplysning</th><th>Bogen</th><th>Vi har</th><th>Side</th></tr>"]
    for u in raekker:
        note = " <small>(står i den løbende tekst hos os)</small>" if u["nuance"] == "i prosaen" else ""
        note += "<br><small>Listens anden post</small>" if u["mod"] and u["mod"] not in o.node else ""
        note += "".join(f"<br><small>Dit svar: {_VALG[s['valg']]}</small>" for s in u["svar"])
        ud.append(f"<tr><td>{escape(o.hvem(u))}</td><td>{_ART[u['type']]}</td><td>{escape(o.bogens(u))}</td>"
                  f"<td>{escape(o.vores(u))}{note}</td><td>{o.post[u['noegle']]['pdfside']}</td></tr>")
    return "".join(ud) + "</table>"


def _nye(o: _Opslag, plan: dict, raekker: list[dict]) -> str:
    ud = ["<table><tr><th>Ny person</th><th>Status</th><th>Oplysninger</th><th>Side</th></tr>"]
    egne: dict[str, list] = {}
    for u in plan["paastande"]:
        # den anden posts bekræftelse gentager kun; er posterne uenige, skal begge ord ses
        if u["udfald"] in SKREVET and u["udfald"] != "bekraeftet" and u["type"] != "vielse" and (u["type"], u["udfald"]) != ("navn", "nyt_faktum"):
            egne.setdefault(u["noegle"], []).append(f"{_ART[u['type']]}: {o.bogens(u)}")
    viede = {u["relation"]: u for u in plan["paastande"] if u["type"] == "vielse" and u["udfald"] in SKREVET and u["udfald"] != "bekraeftet"}
    for r in [r for r in raekker if "noegler" in r]:
        ud.append(f"<tr><td>{escape(o.navn(r['id']))}</td><td>{'levende, skjult' if r['levende'] else 'død'}</td>"
                  f"<td>{escape('; '.join(x for k in r['noegler'] for x in egne.get(k, [])))}</td><td>{o.post[r['noegler'][0]]['pdfside']}</td></tr>")
    ud.append("</table><table><tr><th>Familie</th><th>Vielse</th><th>Børn, der kommer til</th><th>Hvad det betyder</th></tr>")
    for f in [r for r in raekker if "partnere" in r]:
        viet = "; ".join(o.bogens(viede[nr]) for nr in f["relationer"] if nr in viede)
        boern = "; ".join(o.navn(b["id"]) + ("" if b["rolle"] == "barn" else f", {b['rolle']}") for b in f["boern"])
        ud.append(f"<tr><td>{escape(o.par(f['familie_id']))}{' (ny familie)' if f['udfald'] == 'opret' else ''}</td>"
                  f"<td>{escape(viet)}</td><td>{escape(boern)}</td><td>{' '.join(_VIRKNING[v] for v in f['virkning'])}</td></tr>")
    return "".join(ud) + "</table>"


def _fravalgte(o: _Opslag, raekker: list[dict]) -> str:
    return "<table><tr><th>Person</th><th>Hvornår</th><th>Side</th></tr>" + "".join(
        f"<tr><td>{escape(o.navn(r['id']))}</td><td>{_FRAVALG.get(r['grund'], 'dit svar nu')}</td>"
        f"<td>{o.post[r['noegler'][0]]['pdfside']}</td></tr>" for r in raekker) + "</table>"


def _svarene(o: _Opslag, svar: dict[str, dict]) -> str:
    return "<table><tr><th>Spørgsmål</th><th>Hvem</th><th>Dit svar</th></tr>" + "".join(
        "<tr>" + "".join(f"<td>{escape(x)}</td>" for x in o.svar(i, s)) + "</tr>" for i, s in svar.items()) + "</table>"


def _doede(o: _Opslag, raekker: list[dict]) -> str:
    uden = [r for r in raekker if "noegler" in r]
    return _tabel(o, [r for r in raekker if "noegle" in r]) + "".join(
        f"<p>{escape(o.navn(r['id']))}: dødstegn i listen; en dato, hvis der er en, står i en anden del eller på et kort. "
        f"PDF-side {o.post[r['noegler'][0]]['pdfside']}</p>" for r in uden)


def _valg(o: _Opslag, k: dict) -> list[tuple[str, str]]:
    """(værdi, tekst); et valg, der peger på nogen, står én gang pr. mulighed."""
    mod = k.get("mod") or []
    ud = []
    for v in k["valg"]:
        if v in ("kendt", "kobling", "familie"):
            ud += [(f"{v}|{m}", f"{_VALG[v]}: {o.par(m) if v == 'familie' else o.navn(m)}") for m in mod]
        else:
            ud.append((v, valg_tekst(k["grund"], v)))
    return ud


def _kort(o: _Opslag, k: dict, raekker: list[dict]) -> str:
    noegler = [x for x in k["noegler"] if x in o.liste] or [x for r in raekker for x in r.get("noegler", [r.get("noegle") or r.get("fra")])]
    noegler += [x for i in k["noegler"] if i in o.raekke for x in o.raekke[i]["noegler"]]
    noegler += [r["noegle"] for r in raekker if "noegle" in r]
    poster = list({o.post[x]["record_key"]: o.post[x] for x in noegler if x in o.post}.values())
    hvem = o.om(k["grund"], k["noegler"])
    tal = [u for u in raekker if "noegle" in u]
    titel = spoergsmaal(k["grund"])
    if k["grund"] == "TIDLIGERE_SLETTET":
        titel = (f"Her er tidligere slettet en tekst om {_ROLLE[k['rolle']]} {' og '.join(o.navn(i) for i in k['kendt'])} "
                 f"({'listen' if len(k['udgaver']) == 1 else 'listerne'} {', '.join(k['udgaver'])}). Skal personen med?")
    felter = "".join(f'<label><input type="radio" name="{escape(k["id"])}" value="{escape(v)}"> {escape(t)}</label>' for v, t in _valg(o, k))
    return (f'<section class="kort" data-kort="{escape(k["id"])}"><h3>{escape(titel)}</h3><p>{escape(hvem)}</p>'
            + (_tabel(o, tal) if tal else "")
            + "".join(f"<p>Vi har: {escape(o.kendt(i))}</p>" for i in dict.fromkeys([*k["noegler"], *(k.get("mod") or [])] if not tal else []) if i in o.person)
            + "".join(f"<blockquote>{escape(p['tekst'])}<footer>PDF-side {p['pdfside']}</footer></blockquote>" for p in poster)
            + f"<fieldset>{felter}</fieldset></section>")


def byg_ark(plan: dict, eksport: dict, basis: dict) -> str:
    o = _Opslag(plan, eksport, basis)
    brugte = {d: (_nye(o, plan, r) if d == "nye" else _doede(o, r) if d == "doedsfald" else _tabel(o, r), len(r))
              for d, r in dele_i(plan).items()}
    raekker: dict[str, list[dict]] = {}
    for r in [*plan["personer"], *plan["relationer"], *plan["paastande"]]:
        if r.get("kort_id") and r["grund"] != "VENTER_PAA_KORT":
            raekker.setdefault(r["kort_id"], []).append(r)
    venter = sum(r["grund"] == "VENTER_PAA_KORT" for r in plan["paastande"])
    kort = "".join(_kort(o, k, raekker.get(k["id"], [])) for k in plan["kort"])
    har_kort = bool(plan["kort"])
    ud = [f"<h1>Tillæg fra præsenslisten {escape(plan['udgave'])}</h1>",
          "<p>Privat: rummer oplysninger om nulevende. Del ikke filen.</p>"]
    if gamle := plan["overfloedige_svar"]:
        ud.append(f"<h2>{len(gamle)} tidligere svar gælder ikke længere</h2><p>Spørgsmålet er væk eller stilles på ny.</p>{_svarene(o, gamle)}")
    ud += ["<ul>", *(f"<li>{DELE[d][0]}: {n}</li>" for d, (_, n) in brugte.items()), "</ul>"]
    if har_kort:
        ud.append(f"<h2>Tvivl: {len(plan['kort'])} kort</h2><p>Svar på kortene, og hent svarene. Derefter laves arket igen, og delene kan godkendes."
                  f"{f' {venter} oplysninger venter på et svar.' if venter else ''}</p>{kort}")
    if plan["svar"]:
        ud.append(f"<h2>Dine svar: {len(plan['svar'])}</h2><p>Personer og familier, du har svaret om, godkendes sammen med de nye.</p>"
                  + _svarene(o, plan["svar"]))
    if fravalgte := [r for r in plan["personer"] if r["udfald"] == "ikke_oprettet"]:
        ud.append(f"<h2>Oprettes ikke: {len(fravalgte)}</h2>{_fravalgte(o, fravalgte)}")
    for d, (html, n) in brugte.items():
        felt = "" if har_kort else (f'<fieldset data-del="{d}"><label><input type="radio" name="{d}" value="godkendt"> Godkend delen</label>'
                                    f'<label><input type="radio" name="{d}" value="afvist"> Afvis delen</label></fieldset>')
        ud.append(f"<h2>{DELE[d][0]}: {n}</h2><p>{DELE[d][1]}</p>{felt}<details><summary>Vis alle</summary>{html}</details>")
    ud.append('<div id="bund"><span id="status"></span> <button id="hent">Hent ' + ("svarene" if har_kort else "godkendelsen") + "</button></div>")
    fil, noegle = ("arksvar.json", "kort") if har_kort else ("godkendelse.json", "dele")
    # kroppen til sidst, så bogens ord aldrig selv bliver til en erstatning
    return _SIDE.replace("%SUM%", plan["plan_sha256"]).replace("%FIL%", fil).replace("%NOEGLE%", noegle).replace("%KROP%", "".join(ud))


_SIDE = """<!DOCTYPE html><html lang="da"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Tillæg fra præsensliste</title><style>
body{font:16px/1.5 system-ui,sans-serif;max-width:60rem;margin:auto;padding:1rem 1rem 6rem;color:#222;background:#fbfaf7}
table{border-collapse:collapse;width:100%;margin:.5rem 0}td,th{text-align:left;vertical-align:top;border-bottom:1px solid #ddd;padding:.35rem;overflow-wrap:anywhere}
.kort{background:#fff;border:1px solid #ccc;border-radius:.5rem;padding:1rem;margin:1rem 0}.kort.svaret{border-color:#3a7d44}h3{margin:0}
blockquote{margin:.5rem 0;padding:.5rem 1rem;background:#f3f0e8}footer,small{color:#666}fieldset{border:0;padding:0;margin:.5rem 0}
label{display:block;padding:.35rem 0}details{overflow-x:auto}button{font:inherit;padding:.5rem 1rem}
#bund{position:fixed;inset:auto 0 0 0;background:#fff;border-top:1px solid #ccc;padding:.75rem 1rem}</style></head><body>%KROP%<script>
const sum="%SUM%",gemt="tillaeg-"+sum;let svar={};try{svar=JSON.parse(localStorage.getItem(gemt))||{}}catch(e){}
const navne=[...new Set([...document.querySelectorAll("input[type=radio]")].map(i=>i.name))];
function vis(){const n=navne.filter(x=>svar[x]).length;document.getElementById("status").textContent=n+" af "+navne.length+" besvaret";
document.getElementById("hent").disabled=n<navne.length;document.querySelectorAll(".kort").forEach(k=>k.classList.toggle("svaret",!!svar[k.dataset.kort]))}
document.querySelectorAll("input[type=radio]").forEach(i=>{i.checked=svar[i.name]===i.value;i.addEventListener("change",()=>{svar[i.name]=i.value;
try{localStorage.setItem(gemt,JSON.stringify(svar))}catch(e){}vis()})});
document.getElementById("hent").addEventListener("click",()=>{const v={plan_sha256:sum,"%NOEGLE%":Object.fromEntries(navne.map(x=>[x,svar[x]]))};
const a=document.createElement("a");a.href=URL.createObjectURL(new Blob([JSON.stringify(v,null,1)],{type:"application/json"}));a.download="%FIL%";a.click()});vis();
</script></body></html>
"""


def _passer(plan: dict, fil: dict) -> None:
    uroert(plan)
    if fil.get("plan_sha256") != plan["plan_sha256"]:
        raise TillaegFejl("ARK_FORAELDET")


def laes_svar(plan: dict, fil: dict) -> tuple[dict, list[dict]]:
    """Arkets svar → (`svar.json`, nye par til `kobling.json`).  Tidligere svar følger med fra planen.  En kobling samler to personer,
    og et tidligere svar om dem kan nu betyde noget andet: det mærkes `udgaaet`, og kortet stilles igen, hvis det stadig findes."""
    _passer(plan, fil)
    kort = {k["id"]: k for k in plan["kort"]}
    if set(fil["kort"]) - set(kort):
        raise TillaegFejl("SVAR_RAMMER_IKKE")
    if any(not fil["kort"].get(i) for i in kort):
        raise TillaegFejl("KORT_UBESVARET")
    svar = dict(plan["svar"])
    samme: list[dict] = []
    for i, v in fil["kort"].items():
        valg, _, vaerdi = v.partition("|")
        k = kort[i]
        if valg not in k["valg"] or (valg in ("kendt", "kobling", "familie")) != bool(vaerdi) or vaerdi and vaerdi not in (k.get("mod") or []):
            raise TillaegFejl(f"SVAR_UGYLDIGT:{i}")
        if valg == "kobling":
            samme.append({"a": next(x for x in k["noegler"] if x != vaerdi and x not in (k.get("mod") or [])), "b": vaerdi})
        elif valg != "udelad":           # er intet svar: skrives i udelad.json
            svar[i] = {"valg": valg} | ({"vaerdi": vaerdi} if vaerdi else {})
    beroerte = {x for s in samme for x in s.values()}
    svar = {i: s | ({"udgaaet": True} if beroerte & {*i.partition(":")[2].split("+"), s.get("vaerdi")} else {}) for i, s in svar.items()}
    return {"basis_sha256": plan["basis_sha256"], "eksport_sha256": plan.get("svar_sum", plan["eksport_sha256"]), "kort": svar}, samme


def laes_udelad(plan: dict, fil: dict) -> list[str]:
    """Listens nøgler for dem, arkets svar holder helt ude.  Et korts kendte personer er aldrig med."""
    _passer(plan, fil)
    return sorted({x for k in plan["kort"] if fil["kort"].get(k["id"]) == "udelad" and "udelad" in k["valg"]
                   for x in k.get("egne", k["noegler"])})


def skriv_udelad(sti: Path, eksport: dict, noegler: list[str]) -> None:
    """Føjer personerne til `udelad.json`; det, der står der i forvejen, bliver.  En nøgle uden »/« er en hel post.  Stykkerne
    for de øvrige sættes bagefter (`presens_udelad.py --find`)."""
    nu = {"format": presens_udelad.FORMAT, "udgave": eksport["udgave"], "tekst_sha256": eksport["tekst_sha256"], "poster": [],
          "personer": [], "stykker": {}, "daekkede": {}}
    if sti.exists():
        gammel = _laes(sti)
        if any(gammel.get(k) != nu[k] for k in ("format", "udgave", "tekst_sha256")):
            raise TillaegFejl("UDELAD_PASSER_IKKE")
        nu |= gammel
    nu["poster"] = sorted({*nu["poster"], *(x for x in noegler if "/" not in x)})
    nu["personer"] = sorted({*nu["personer"], *(x for x in noegler if "/" in x)})
    skriv(sti, nu)


def laes_godkendelse(plan: dict, fil: dict) -> dict[str, str]:
    """Del → godkendt eller afvist.  Gælder kun netop denne plan, og kun når ingen kort er åbne."""
    _passer(plan, fil)
    if plan["kort"]:
        raise TillaegFejl("KORT_UBESVARET")
    if set(fil["dele"]) != set(dele_i(plan)) or set(fil["dele"].values()) - {"godkendt", "afvist"}:
        raise TillaegFejl("GODKENDELSE_UGYLDIG")
    return fil["dele"]


def naeste_basis(plan: dict, dele: dict[str, str], eksport: dict, res: dict, basis: dict, sammenligning: dict) -> dict:
    """Det, næste liste skal holdes op mod.  Planen laves igen af filerne; bliver den en anden, hører filerne ikke til den."""
    passer_til(plan, eksport, basis)
    noder = laes_noder(res, eksport)
    if laeg_plan(eksport, noder, sammenligning, basis, plan["svar"] | plan["overfloedige_svar"])["plan_sha256"] != plan["plan_sha256"]:
        raise TillaegFejl("PLAN_PASSER_IKKE")
    kontrol_bopael(res, eksport, plan, noder)
    return laeg_til(basis, det_godkendte(plan, dele), noder, sammenligning["identitet"])


def _laes(sti: Path) -> dict:
    return json.loads(sti.read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="hvad", required=True)
    b, s, g = (sub.add_parser(x) for x in ("byg", "svar", "godkend"))
    for x in (b, s, g):
        x.add_argument("plan", type=Path)
    for navn in ("--eksport", "--basis", "--ud"):
        b.add_argument(navn, type=Path, required=True)
    s.add_argument("fil", type=Path)
    for navn in ("--kobling", "--ud-svar", "--ud-kobling"):
        s.add_argument(navn, type=Path, required=True)
    for navn in ("--eksport", "--udelad"):
        s.add_argument(navn, type=Path)
    g.add_argument("fil", type=Path)
    for navn in ("--eksport", "--poster", "--basis", "--sammenligning", "--ny-basis"):
        g.add_argument(navn, type=Path, required=True)
    a = ap.parse_args(argv)
    try:
        plan = _laes(a.plan)
        if a.hvad == "byg":
            write_private_replace(a.ud, byg_ark(plan, _laes(a.eksport), _laes(a.basis)))
            print(json.dumps({"kort": len(plan["kort"])}))
        elif a.hvad == "svar":
            fil = _laes(a.fil)
            svar, samme = laes_svar(plan, fil)
            udelades = laes_udelad(plan, fil)
            if udelades and not (a.eksport and a.udelad):
                raise TillaegFejl("UDELAD_FIL_MANGLER")
            if udelades:
                skriv_udelad(a.udelad, _laes(a.eksport), udelades)
            kobling = _laes(a.kobling)
            kobling["samme"] = kobling.get("samme", []) + [x for x in samme if x not in kobling.get("samme", [])]
            skriv(a.ud_svar, svar)
            skriv(a.ud_kobling, kobling)
            print(json.dumps({"svar": len(svar["kort"]), "koblinger": len(samme)} | ({"udelad": len(udelades)} if udelades else {})))
        else:
            dele = laes_godkendelse(plan, _laes(a.fil))
            skriv(a.ny_basis, naeste_basis(plan, dele, *(_laes(x) for x in (a.eksport, a.poster, a.basis, a.sammenligning))))
            print(json.dumps(dict(Counter(dele.values()))))
    except TillaegFejl as e:
        print(f"FEJL {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
