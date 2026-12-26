"""Forælder-barn-par fra børneklausul (postteksten) og S3-navneforslag (7b L1b).

Input til `udled_par` er en dict med tre lister:
  klausuler   {record_key, occurrence_id, char_from, char_to, ref}   (fra foraeldre_par_eksport.sql;
              ref = private.relation_child_ref eller null)
  s3_navne    {predicate, interpretation_key, record_key, fornavn, usikker}
              predicate relation.child  : record_key = forælderen, fornavn = barnets (rå første token)
              predicate relation.parent : record_key = barnet, fornavn = forælderens (rå første token)
              predicate person.name     : record_key = hovedpersonen, fornavn = eget fornavn
              `fornavn` er det RÅ første mellemrumsadskilte token; Python folder det (første alfabetiske
              løb via str.isalpha, NFC, casefold), så foldningen er uafhængig af databasens locale.
              `usikker` (kun relation.*) = rå værdi indeholder '?'.
  placeringer {record_key, slaegt_slug, entry_code, printed_number, generation_local, generation_global, kuld_label}
              (fra et record_placement-grundlag, se placering_fra_grundlag; kædens port bruger de verificerede
              S4-operationers grundlag)

Linjenøgle overalt = (slaegt_slug, entry_code). Børn søges i forælderens egen linje.
"""
from __future__ import annotations

import re
import unicodedata
from typing import Any

NUMERISK = re.compile(r"^[0-9]+$")
RELATIONSORD = {"børn", "barn", "søn", "sønner", "datter", "døtre", "sønnen", "datteren"}


def placering_fra_grundlag(g: dict) -> dict:
    """En placering fra et record_placement-grundlag (previewelementets eller S4-operationens)."""
    return {
        "record_key": g["source_record_key"],
        "slaegt_slug": g["slaegt_slug"],
        "entry_code": g["entry_code"],
        "printed_number": g["printed_number"],
        "generation_local": g.get("generation_local"),
        "generation_global": g.get("generation_global"),
        "kuld_label": g.get("kuld_label"),
    }


def placeringer_fra_preview(preview: dict) -> list[dict]:
    """Placeringer fra S4-previewens record_placement-elementer (felterne står i `grundlag`)."""
    return [placering_fra_grundlag(el["grundlag"]) for el in preview.get("elementer", [])
            if el.get("dependency_class") == "record_placement"]


def fold_fornavn(tekst: Any) -> str | None:
    """Første alfabetiske løb (str.isalpha), NFC, casefold."""
    if not isinstance(tekst, str):
        return None
    t = unicodedata.normalize("NFC", tekst)
    i = 0
    while i < len(t) and not t[i].isalpha():
        i += 1
    j = i
    while j < len(t) and t[j].isalpha():
        j += 1
    return t[i:j].casefold() if j > i else None


def _tal(label: Any) -> int | None:
    if isinstance(label, int) and not isinstance(label, bool):
        return label if label >= 0 else None
    if isinstance(label, str) and NUMERISK.match(label.strip()):
        return int(label.strip())
    return None


def _par(child: str, parent: str, kilde: str, koen, konfidens: str, kuld) -> dict:
    return {"child": child, "parent": parent, "kilde": kilde, "koen": koen,
            "konfidens": konfidens, "kuld": kuld}


FLOK = "flok"
#: Flokformens tre åbne udfald. De giver altid et kort (krydstjek_placering.KLAUSUL_AFVIGERE).
HENVISNING_ULAEST = "henvisning_ulaest"
UDEN_FORAELDER = "flok_uden_foraelder"
TO_FORAELDRE = "flok_to_foraeldre"


def _flok_boern(ref: Any, foraelder: "dict | None", flokke: dict) -> list[dict]:
    """Børnene i den flok, henvisningen peger på; tom, når den ikke kan læses eller ikke passer. Har bogen skrevet numrene, skal flokken
    have præcis dem."""
    led = None if foraelder is None else foraelder["generation_local"]
    if led is None or not isinstance(ref, dict) or ref.get("form") != FLOK or ref.get("gen_local") not in (None, led + 1):
        return []
    boern = flokke.get((foraelder["slaegt_slug"], foraelder["entry_code"], led + 1, ref.get("section")), [])
    if ref.get("nr_from") is not None:
        numre = [re.match(r"[0-9]+", str(b["printed_number"] or "")) for b in boern]
        if None in numre or {int(m[0]) for m in numre} != set(range(int(ref["nr_from"]), int(ref["nr_to"]) + 1)):
            return []
    return boern


def _udled_par_flok(eksport: dict) -> dict:
    """Parrene i en stamtavle, hvor henvisningen peger på en hel flok i næste slægtled i samme linje. Navnene bruges ikke: numrene starter
    forfra i hver flok, så et navn peger ikke på én post. Hver post fra andet slægtled skal have præcis én forælder; ellers står den i
    ``uparret`` og bliver et kort. En henvisning, der ikke kan læses eller ikke rammer en flok, bliver et kort på forælderen selv.
    ``erklaerede`` ({barn: {foraelder, konfidens, klausuler}}) er redaktørens svar og går forud for reglen."""
    pl: dict[str, dict] = {}
    for p in eksport.get("placeringer", []):
        pl.setdefault(p["record_key"], p)
    flokke: dict[tuple, list[dict]] = {}
    for p in sorted(pl.values(), key=lambda p: p["record_key"]):
        flokke.setdefault((p["slaegt_slug"], p["entry_code"], p["generation_local"], p["kuld_label"]), []).append(p)
    peger: dict[str, dict[str, dict]] = {}
    uparret: list[dict] = []
    for k in eksport.get("klausuler", []):
        key, ref = k["record_key"], k.get("ref")
        identitet = {"occurrence_id": k.get("occurrence_id"), "char_from": k.get("char_from"), "char_to": k.get("char_to"), "ref": ref}
        boern = _flok_boern(ref, pl.get(key), flokke)
        if not boern:
            uparret.append({"noegle": {"record_key": key, "boern": [key]}, "grund": HENVISNING_ULAEST, "klausul": identitet})
        for b in boern:
            konfidens = "formodet" if ref["uncertain"] else "sikker"
            p = peger.setdefault(b["record_key"], {}).setdefault(key, _par(b["record_key"], key, "klausul", ref.get("sex"), konfidens, ref.get("section")))
            p.setdefault("klausuler", []).append(identitet)
    par = []
    erklaerede = eksport.get("erklaerede", {})
    for barn, p in sorted(pl.items()):
        mulige = peger.get(barn, {})
        if barn in erklaerede:
            e = erklaerede[barn]
            par.append({**_par(barn, e["foraelder"], "klausul", None, e["konfidens"], p["kuld_label"]), "klausuler": e["klausuler"]})
        elif len(mulige) == 1:
            par += mulige.values()
        elif mulige:
            uparret.append({"noegle": {"record_key": min(mulige), "boern": [barn]}, "grund": TO_FORAELDRE, "kilde": "klausul",
                            "klausuler": [k for f in sorted(mulige) for k in mulige[f]["klausuler"]]})
        elif p["generation_local"] not in (None, 1):
            uparret.append({"noegle": {"record_key": None, "boern": [barn]}, "grund": UDEN_FORAELDER})
    return {"par": sorted(par, key=lambda p: (p["parent"], p["child"])), "uparret": uparret}


def udled_par(eksport: dict) -> dict:
    if eksport.get("form") == FLOK:
        return _udled_par_flok(eksport)
    placeringer = eksport.get("placeringer", [])
    pl_pr_record: dict[str, dict] = {}
    for p in placeringer:
        pl_pr_record.setdefault(p["record_key"], p)
    pr_linje: dict[tuple, list[dict]] = {}
    for p in placeringer:
        pr_linje.setdefault((p["slaegt_slug"], p["entry_code"]), []).append(p)

    par: dict[tuple[str, str], dict] = {}
    afvist: set[tuple[str, str]] = set()   # (barn, forælder) som en klausul har afvist
    uparret: list[dict] = []

    # --- klausuler -------------------------------------------------------------------------------
    for k in eksport.get("klausuler", []):
        key = k["record_key"]
        ref = k.get("ref")
        spaend = {"record_key": key, "occurrence_id": k.get("occurrence_id"),
                  "char_from": k.get("char_from"), "char_to": k.get("char_to")}
        if not isinstance(ref, dict) or ref.get("nr_from") is None:
            uparret.append({"noegle": spaend, "grund": "klausul_ulaeselig"})
            continue
        foraelder = pl_pr_record.get(key)
        if foraelder is None:
            uparret.append({"noegle": spaend, "grund": "foraelder_uden_placering"})
            continue
        fra = int(ref["nr_from"])
        til = int(ref["nr_to"]) if ref.get("nr_to") is not None else fra
        linje = (foraelder["slaegt_slug"], foraelder["entry_code"])
        fundet = []
        for c in pr_linje.get(linje, []):
            n = _tal(c["printed_number"])
            if n is not None and fra <= n <= til and c["record_key"] != key:
                fundet.append(c)
        fundet.sort(key=lambda c: (_tal(c["printed_number"]), c["record_key"]))
        noegle = {**spaend, "boern": [c["record_key"] for c in fundet]}
        if not fundet:
            uparret.append({"noegle": noegle, "grund": "ingen_match"})
            continue
        # Hele klausulen vurderes, før et par frigives (relation_child_rule's H5 i schema.sql); første brud afviser
        # alle klausulens børn.
        sektion = ref.get("section")
        gl, gt = ref.get("gen_local"), ref.get("gen_through")
        grund = None
        if ref.get("count") is not None and int(ref["count"]) != len(fundet):
            grund = "antal_afviger"
        elif sorted(_tal(c["printed_number"]) for c in fundet) != list(range(fra, til + 1)):
            # H5_nr: børnenes numre i forælderens linje er præcis intervallet (forælderens eget nummer er ikke et barn).
            grund = "interval_hul"
        elif (gl is not None and any(c.get("generation_local") != gl for c in fundet)) \
                or (gt is not None and any(c.get("generation_global") != gt for c in fundet)):
            # H5_slaegtled / H5_slaegtled_gennem (IS DISTINCT FROM: et barn uden slægtled er også uenigt).
            grund = "slaegtled_uenig"
        elif sektion is not None and any(sektion not in (c.get("kuld_label"), foraelder["entry_code"]) for c in fundet):
            # H5_romertal: én uenig sektion (fx et blandet kuld) afviser hele klausulen, ingen delpar.
            grund = "sektion_uenig"
        # Klausulens identitet (forekomst, spænd og referencen, som eksporten gav den): krydstjekkets afgørelser bindes
        # til den, så en afgørelse om én klausul ikke lukker en anden fra samme forælder.
        identitet = {"occurrence_id": k.get("occurrence_id"), "char_from": k.get("char_from"),
                     "char_to": k.get("char_to"), "ref": ref}
        if grund is not None:
            uparret.append({"noegle": noegle, "grund": grund, "klausul": identitet})
            afvist.update((c["record_key"], key) for c in fundet)
            continue
        konfidens = "sandsynlig" if ref.get("uncertain") else "sikker"
        for c in fundet:
            kuld = sektion if (sektion is not None and sektion == c.get("kuld_label")) else None
            p = par.setdefault((c["record_key"], key),
                               _par(c["record_key"], key, "klausul", ref.get("sex"), konfidens, kuld))
            if p["kilde"] == "klausul":
                p.setdefault("klausuler", []).append(identitet)

    # --- S3-navne --------------------------------------------------------------------------------
    navne_pr_record: dict[str, set[str]] = {}
    for n in eksport.get("s3_navne", []):
        if n.get("predicate") == "person.name":
            f = fold_fornavn(n.get("fornavn"))
            if f and f not in RELATIONSORD:
                navne_pr_record.setdefault(n["record_key"], set()).add(f)

    def _kandidater(ud_fra: dict, navn: str, retning: str) -> list[dict]:
        """retning 'senere' = barn paa senere nummer; 'tidligere' = forælder paa tidligere."""
        nr0 = _tal(ud_fra["printed_number"])
        if nr0 is None:
            return []
        ud = []
        for c in pr_linje.get((ud_fra["slaegt_slug"], ud_fra["entry_code"]), []):
            nr = _tal(c["printed_number"])
            if nr is None or c["record_key"] == ud_fra["record_key"]:
                continue
            if (nr > nr0 if retning == "senere" else nr < nr0) \
                    and navn in navne_pr_record.get(c["record_key"], ()):
                ud.append(c)
        return ud

    for n in eksport.get("s3_navne", []):
        pred = n.get("predicate")
        if pred not in ("relation.child", "relation.parent"):
            continue
        key = n["record_key"]
        navn = fold_fornavn(n.get("fornavn"))
        if navn in RELATIONSORD:
            continue
        noegle = {"record_key": key, "predicate": pred, "interpretation_key": n.get("interpretation_key"),
                  "fornavn": navn}
        udgangspunkt = pl_pr_record.get(key)
        if udgangspunkt is None:
            grund = "foraelder_uden_placering" if pred == "relation.child" else "barn_uden_placering"
            uparret.append({"noegle": noegle, "grund": grund})
            continue
        if not navn:
            uparret.append({"noegle": noegle, "grund": "ingen_match"})
            continue
        traef = _kandidater(udgangspunkt, navn, "senere" if pred == "relation.child" else "tidligere")
        if len(traef) > 1:
            uparret.append({"noegle": noegle, "grund": "flere_match"})
        elif not traef:
            uparret.append({"noegle": noegle, "grund": "ingen_match"})
        else:
            m = traef[0]["record_key"]
            barn, foraelder = (m, key) if pred == "relation.child" else (key, m)
            if (barn, foraelder) in afvist:
                uparret.append({"noegle": {**noegle, "barn": barn, "foraelder": foraelder},
                                "grund": "klausul_afviste"})
                continue
            konfidens = "sandsynlig" if n.get("usikker") else "sikker"
            par.setdefault((barn, foraelder), _par(barn, foraelder, "navn", None, konfidens, None))

    # --- barn med flere forældre ------------------------------------------------------------------
    forn: dict[str, set[str]] = {}
    for barn, foraelder in par:
        forn.setdefault(barn, set()).add(foraelder)
    for barn, fs in sorted(forn.items()):
        if len(fs) >= 2:
            for f in fs:
                del par[(barn, f)]
            uparret.append({"noegle": {"barn": barn, "foraeldre": sorted(fs)}, "grund": "flere_foraeldre"})

    return {"par": sorted(par.values(), key=lambda p: (p["parent"], p["child"])), "uparret": uparret}
