"""Overskrifter og placeringer (importkædens S4) for en flok-stamtavle.

Søsteren til `build_creation_preview.py`, som læser de nyere årbøgers opstilling.  Resultatet har samme form.

Overskrifterne findes med opdelerens egne mønstre, men uafhængigt af dens poster: hver post får den nærmeste overskrift pr.
niveau, præcis som databasen gør det, og er den ikke enig med postens adresse, stopper det hele.

En ældre slægtsfølge i indledningen har ingen overskrift i bogen.  Den får linjen `I`, og sætningen, der indleder den (frem til
kolonet lige før første led), udpeges som linjens overskrift.  Slægtleddet er leddets nummer i følgen.
"""
from __future__ import annotations

import re
from typing import Any

import build_creation_preview as cp
import build_source_evidence_manifest as sem
import flok_s1
import kildetekst_af_ocr as ko
import segment_flok as sf
from evidence_runner import sha256_text

AELDRE_LINJE = "I"
_KINDS = {"linje": "header_linje", "slaegtled": "header_slaegtled", "kuld": "header_kuld", "aegteskab": "header_aegteskab"}
#: Opdelerens navne på de fire slags overskrifter.
_NIVEAUER = {"linje": "linje", "led": "slaegtled", "flok": "kuld", "aegteskab": "aegteskab"}
_SAETNING = re.compile(r"[.;!?]\s+(?=[A-ZÆØÅ])")


class FlokS4Fejl(ValueError):
    """Beskeden er en kode og højst en postnøgle."""


def _kraev(betingelse: Any, kode: str, noegle: str = "") -> None:
    if not betingelse:
        raise FlokS4Fejl(f"{kode} {noegle}".strip())


def _header(kind: str, tekst: str, fra: int, til: int, markoerer: list) -> dict:
    raa = tekst[fra:til]
    fra, til = fra + len(raa) - len(raa.lstrip()), til - len(raa) + len(raa.rstrip())
    ordret = sem.project_rendition(tekst[fra:til], noise_re=ko.INGEN_STOEJ)[0]
    _kraev(ordret, "FLOK_S4_TOM_OVERSKRIFT")
    return {"element_id": f"header:{fra}", "kind": kind, "page_from": sem._page_at(markoerer, fra),
            "page_to": sem._page_at(markoerer, til - 1), "char_from": fra, "char_to": til, "verbatim_text": ordret,
            "verbatim_sha256": sha256_text(ordret)}


def overskrifter(verificeret: str, resultat: dict, form: str = "klassisk") -> list[tuple[str, Any, dict]]:
    """Stamtavlens overskrifter i bogens rækkefølge som (niveau, læst værdi, overskrift)."""
    ud, i_stamtavle, markoerer = [], False, sem._page_markers(resultat["tekst"])
    arter = sf.FORMER[form](verificeret.split("\n"))
    trykte = [(nr, *arter[nr - 1]) for nr in sorted(resultat["linjespan"])]         # uden mærkelinjer og plancher
    for (nr, art, vaerdi), (naeste, naeste_art, _) in zip(trykte, [*trykte[1:], (0, "", None)]):
        i_stamtavle |= art == "start" or (form == "fortloebende" and art == "linje")
        if i_stamtavle and art in _NIVEAUER:
            spaend, niveau = resultat["linjespan"], _NIVEAUER[art]
            til = spaend[naeste if naeste_art == "fortsat" else nr][1]              # en overskrift over to linjer
            ud.append((niveau, vaerdi, _header(_KINDS[niveau], resultat["tekst"], spaend[nr][0], til, markoerer)))
    return ud


def aeldre_overskrift(tekst: str, foerste: int) -> dict:
    """Sætningen frem til kolonet lige før første led."""
    foer = tekst[:foerste].rstrip()
    _kraev(foer.endswith(":"), "FLOK_S4_FOELGE_UDEN_INDLEDNING")
    start = max((m.end() for m in _SAETNING.finditer(foer)), default=None)
    _kraev(start is not None and "### PAGE" not in foer[start:], "FLOK_S4_FOELGE_UDEN_INDLEDNING")
    return _header("header_linje", tekst, start, len(foer), sem._page_markers(tekst))


def aktive(alle: list[tuple[str, Any, dict]], position: int) -> dict[str, tuple[Any, dict]]:
    """Den nærmeste overskrift pr. niveau før positionen; et højere niveau annullerer de lavere (som databasens regel)."""
    ud: dict[str, tuple[Any, dict]] = {}
    for niveau, vaerdi, h in alle:
        if h["char_to"] > position:
            break
        for lavere in cp.LEVELS[cp.LEVELS.index(niveau):]:
            ud.pop(lavere, None)
        ud[niveau] = (vaerdi, h)
    return ud


def build_preview(*, verificeret: str, indledning: list[dict], slaegtskode: str, behold_bindestreg: list[str] | None,
                  source_evidence_manifest: dict, header_profile: dict, structure_profiles: list[dict], form: str = "klassisk",
                  rettelser: dict | None = None) -> dict:
    spec, source_id = header_profile["header_profile"], header_profile["source_id"]
    delt = sf.segmenter(verificeret, form, rettelser)
    _kraev(not delt["ulaeste"], "FLOK_S4_ULAESTE_LINJER")
    poster = sorted([*indledning, *delt["poster"]], key=lambda p: p["linjenumre"])
    resultat = ko.omform(verificeret, behold_bindestreg=behold_bindestreg, poster=poster)
    tekst = resultat["tekst"]
    tekst_sha = sha256_text(tekst)
    _kraev(header_profile["raw_text_sha256"] == tekst_sha, "FLOK_S4_KILDETEKST_AFVIGER")
    slug = cp._line_to_slug(structure_profiles, source_id)
    noegler = flok_s1.noegler([p["adresse"] for p in poster], slaegtskode=slaegtskode)
    brugte = {n["linjekode"] for n in noegler.values()}
    _kraev(brugte == set(slug) == set(spec["entry_codes"]), "FLOK_S4_LINJER_AFVIGER")
    s1 = {op["source_record_key"]: op for op in cp._source_operations(source_evidence_manifest, source_id=source_id, rendition_sha=tekst_sha)}
    _kraev(s1.keys() == {sem.record_key_of(n) for n in noegler.values()}, "FLOK_S4_POSTER_AFVIGER")

    spaend = ko.postspaend(resultat, poster)
    alle = overskrifter(verificeret, resultat, form)
    ledene = {p["adresse"] for p in indledning}         # en stamtavle kan selv have en linje I
    _kraev(not ledene or not any(noegler[p["adresse"]]["linjekode"] == AELDRE_LINJE for p in delt["poster"]), "FLOK_S4_LINJER_AFVIGER")
    aeldre = [s for s in spaend if s["adresse"] in ledene]
    if aeldre:
        alle.append((cp.LEVELS[0], AELDRE_LINJE, aeldre_overskrift(tekst, aeldre[0]["char_from"])))
        alle.sort(key=lambda x: x[2]["char_from"])
    placeringer = []
    for post, s in zip(poster, spaend):
        n = noegler[s["adresse"]]
        noegle = sem.record_key_of(n)
        op = s1[noegle]
        _kraev(op["verbatim_text"] == s["raw_text"] and op["source_span"] == {**op["source_span"], "char_from": s["char_from"], "char_to": s["char_to"]},
               "FLOK_S4_POST_AFVIGER", noegle)
        a = aktive(alle, s["char_from"])
        laest = {k: v for k, (v, _) in a.items()}
        ventet = {"linje": n["linjekode"]} if s["adresse"] in ledene else {
            k: v for k, v in (("linje", n["linjekode"]), ("slaegtled", n["slaegtled"]), ("kuld", n["flok"]),
                              ("aegteskab", post["aegteskab"])) if v is not None}
        if form == "fortloebende" and n["slaegtled"] == 1 and "slaegtled" not in laest:
            ventet.pop("slaegtled", None)               # en stamfader kan stå uden »Første Slægtled.« over sig
        _kraev(laest == ventet, "FLOK_S4_OVERSKRIFT_UENIG", noegle)
        led = a.get("slaegtled")
        placeringer.append({
            "noegle": {"record_key": noegle, "klasse": "record_placement"}, "art": cp.ART, "dependency_class": "record_placement",
            "grundlag": {"source_record_key": noegle, "slaegt_slug": slug[n["linjekode"]], "entry_code": n["linjekode"],
                         "printed_number": None if n["nr_trykt"] is None else n["nr_label"], "generation_local": n["slaegtled"],
                         "generation_global": None, "generation_label_raw": led[1]["verbatim_text"].split(" ")[0] if led else None,
                         "kuld_label": n["flok"], "section_path": [a[k][1]["element_id"] for k in cp.LEVELS if k in a],
                         "header_run_key": spec["run_key"], "header_char_from": a["linje"][1]["char_from"]}})
    placeringer.sort(key=lambda e: e["grundlag"]["source_record_key"])
    return {"schema_version": cp.import_manifest.PREVIEW_SCHEMA_VERSION,
            "elementer": [*(cp._header_element(h, run_key=spec["run_key"], rendition_sha=tekst_sha) for _, _, h in alle), *placeringer]}
