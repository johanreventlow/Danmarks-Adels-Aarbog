#!/usr/bin/env python3
"""Fra præsenslistens eksport til de forslag, tillægskernen skriver (#883, opgave 12b; planens afsnit »Hvad kernen kræver af B4«).

  presens_forslag.py plan importklar.json --poster poster.json --ud forslagsplan.json [--foer importklar-uden-udelad.json]
  presens_forslag.py profiler forslagsplan.json --navn <kort navn> --citat 'DAA 1901, s. {page_from}' --praedikater person.title,… --ud profiler.json
  presens_forslag.py manifest forslagsplan.json --trin kilde|klausul|persona|forslag --profiler profiler.json --source-id N
                              --import-id UUID [--omtaler omtaler.json] --ud manifest.json

Ingen database og ingen model.  De fire manifester køres i rækkefølgen kilde, klausul, persona, forslag med `apply_reimport.R`; `persona` skal bruge
omtalernes id'er fra basen (`presens_omtaler.sql`).  Derefter laver `presens_visning.sql` og `presens_kernark.py` arket til kernen.

* Kildeteksten er posternes tekst uden bopæl, én post pr. linje.  Hver person med egen post er én record.  Ægtefællen får sin egen record
  (`liste#012/v1`) med netop det stykke, der handler om hende eller ham: så er hun hovedperson i den, og vielsens bevis kan pege på hendes persona.
* Kun det, der står ordret i teksten, bliver et forslag.  Datoen er sin egen, hele værdi, og stedet er en omtale for sig (`mention.place`).
* Hver vielse i eksporten giver netop ét forslag, også uden dato.  `raw` er bogens ord til og med dato og sted, uden ægtefællens navn.
* Alt andet i eksporten står i `ikke_foreslaaet` med en grund, så arket kan vise det.

Bopæl, forældreforhold og udeladte personer bliver aldrig et forslag, heller ikke gennem den støttende klausul: så stopper planen.  Stdout er kun antal.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

import presens_udelad
from presens_basis import TillaegFejl, skriv
from presens_eksport import FORMAT as EKSPORT_FORMAT
from presens_eksport import UDELADT, _bopaelsord, _glat, _ord
from presens_parser import _MED, _del, _dybde
from presens_tillaeg import kontrol_bopael, kontrolsum
from presens_udelad import DAEK, UDELADT_TEKST

import build_import_manifest as bim  # noqa: E402  (stien sættes af presens_eksport)
from afgoerelsespakke import afgoerelse_noegle_tekst, deterministisk_noegle_tekst  # noqa: E402
from tillaeg_dato import er_kun_dato  # noqa: E402
from validate import derive_date_info  # noqa: E402

FORMAT = "daa-presens-forslag/1"
PROFILER = "daa-presens-forslagsprofiler/1"
REGLER = "praesensliste-klausuler@1"
MELLEMRUM = [" ", "\n"]
#: Listens oplysninger, der har en skriveregel i basen.  Alt andet bliver i teksten.
PRAEDIKAT = {"navn": "person.name", "titel": "person.title", "stilling": "person.occupation", "fødsel": "person.birth", "død": "person.death"}
VIELSE, SKILSMISSE, STED = "event.marriage", "event.divorce", "mention.place"
#: De prædikater, en liste kan få i sin profil.  Skilsmissen er kun en kontrol: listen siger tit bare »skilt«.
KAN_FORESLAAS = (*PRAEDIKAT.values(), VIELSE)
_TEGN = {"fødsel": "*", "død": "†"}
#: trin: (klassen i manifestet, tællingens navn, arten i elementnøglen)
TRIN = {"kilde": ("source_evidence", "source_evidence"), "klausul": ("clause_evidence", "clause_evidence"),
        "persona": ("record_persona_create", "record_persona_create"), "forslag": ("interpretation_proposal", "interpretation_proposals")}
ART = "gennemsyn"
#: Basen tager kun klausuler fra en metode med dette navn (validate_clause_observation); reglens egen version står efter den.
METODE = {"klausul": "clause_segment_v1"}


def sha(t: str) -> str:
    return hashlib.sha256(t.encode("utf-8")).hexdigest()


def krav(ok, kode: str) -> None:
    if not ok:
        raise TillaegFejl(kode)


# ---------------------------------------------------------------- teksten

def klausuler(tekst: str) -> list[tuple[int, int]]:
    """Teksten delt ved komma og semikolon uden for parenteser.  En klamme (bopæl eller noget udeladt) står altid for sig."""
    snit, dybde = {0, len(tekst)}, 0
    for i, c in enumerate(tekst):
        if c == "[" and dybde == 0:
            snit.add(i)
        dybde += (c in "([") - (c in ")]" and dybde > 0)
        if dybde == 0 and (c == "]" or c in ",;"):
            j = i + 1
            while c == "]" and j < len(tekst) and tekst[j] in ".,;":
                j += 1
            snit.add(j)
    ud = []
    for a, b in zip(s := sorted(snit), s[1:]):
        t = tekst[a:b]
        if t.strip(" \n"):
            ud.append((a + len(t) - len(t.lstrip(" \n")), b - len(t) + len(t.rstrip(" \n"))))
    return ud


def _find(tekst: str, raa: str, fra: int, til: int, tegn: str | None = None) -> tuple[int, int] | None:
    """Første sted, `raa` står som hele ord mellem de to positioner; luft og ° tæller ikke, som i eksporten."""
    if tegn:
        fra = tekst.find(tegn, fra, til) + 1 or til
    m = re.compile(r"(?<!\w)" + r"[\s°]*".join(map(re.escape, _glat(raa))) + r"(?!\w)").search(tekst, fra, til)
    return m.span() if m else None


def _vielser(tekst: str) -> dict[int, dict]:
    """Posten delt som i `presens_parser.py`: {nr: {raa: (fra, til), partner: (fra, til) | None}} og 0: hovedpersonens eget stykke."""
    g = _del(tekst, r"(?<![\wæøåÆØÅ.])g\.(?=\s)")
    ud = {0: {"raa": (0, g[0] if g else len(tekst)), "partner": None}}
    if not g:
        return ud
    snit = [g[0], *(x + 1 for x in _del(tekst, r";\s*(?:g\.\s*)?\d°") if x > g[0]), len(tekst)]
    for a, b in zip(snit, snit[1:]):
        a += len(tekst[a:b]) - len(tekst[a:b].lstrip())
        m = re.match(r"(?:g\.\s*)?(?:(\d)°\s*)?", tekst[a:b])
        nr = int(m[1]) if m[1] else len(ud)
        med = [x for x in _del(tekst[a:b], _MED)]
        slut = b
        # En klamme uden for parenteser er bopælen eller noget udeladt; stykket om ægtefællen slutter før den.
        dybde = _dybde(tekst[a:b])
        slut = min([slut, *(a + i for i, c in enumerate(tekst[a:b]) if c == "[" and dybde[i] == 1)])
        partner = None
        if med:
            n = a + med[0] + (2 if tekst[a + med[0] + 1] == "." else 3)
            n += len(tekst[n:slut]) - len(tekst[n:slut].lstrip())
            partner = (n, slut - (len(tekst[n:slut]) - len(tekst[n:slut].rstrip())))
            slut = a + med[0]
        raa = tekst[a:slut]
        krav(nr not in ud, "FORSLAG_VIELSE_TVETYDIG")
        ud[nr] = {"raa": (a, a + len(raa.rstrip(" ,;"))), "partner": partner}
    return ud


# ---------------------------------------------------------------- planen

def _dato(raa: str, paa: dict) -> dict | None:
    """Datoens grænser efter eksportens regel, hvis teksten kun er en dato.  Parserens egne grænser må ikke sige noget andet."""
    if not er_kun_dato(raa):
        return None
    d = derive_date_info(raa)
    if (d["date_min"], d["date_max"]) == (None, None) or d["qualifier"] == "floruit":
        return None
    if paa.get("date_min") and (paa["date_min"], paa["date_max"]) != (d["date_min"], d["date_max"]):
        return None
    return {"date_min": d["date_min"], "date_max": d["date_max"], "date_qualifier": d["qualifier"], "date_certainty": d["certainty"]}


class _Post:
    """En record: et stykke af kildeteksten med sine klausuler og sine forslag."""

    def __init__(self, noegle: str, navn_paa: str, fra: int, tekst: str, side: int):
        self.noegle, self.person, self.fra, self.tekst, self.side = noegle, navn_paa, fra, tekst, side
        self.dele, self.forslag = klausuler(tekst), []

    def citer(self, a: int, b: int) -> list[int]:
        return [i for i, (x, y) in enumerate(self.dele, 1) if x < b and a < y]

    def foresla(self, praedikat: str, value, spaend: tuple[int, int], **mere) -> bool:
        """Falsk, hvis en klausul rører noget udeladt.  Samme oplysning i samme klausul er ét forslag."""
        citeret = self.citer(*spaend)
        if any(UDELADT_TEKST in self.tekst[a:b] or DAEK in self.tekst[a:b] or UDELADT in self.tekst[a:b] for a, b in (self.dele[i - 1] for i in citeret)):
            return False
        ens = [f for f in self.forslag if (f["praedikat"], f["value"], f["klausuler"]) == (praedikat, value, citeret)]
        if not ens:
            self.forslag.append({"claim_id": f"{self.noegle}:{praedikat}:{sum(f['praedikat'] == praedikat for f in self.forslag) + 1}", "noegle": self.person,
                                 "praedikat": praedikat, "value": value, "klausuler": citeret} | mere)
        return True

    def data(self) -> dict:
        return {"record_key": self.noegle, "noegle": self.person, "side": self.side, "char_from": self.fra, "char_to": self.fra + len(self.tekst),
                "tekst": self.tekst, "klausuler": [list(x) for x in self.dele], "forslag": self.forslag}


def _oplysninger(post: _Post, q: dict, fra: int, til: int, tavse: list) -> None:
    for u in q["paastande"]:
        def tavs(grund: str) -> None:
            tavse.append({"noegle": q["noegle"], "type": u["type"], "trykt": u["trykt"], "grund": grund})
        if u["type"] not in PRAEDIKAT:
            tavs("kun i teksten")
            continue
        if u["grundlag"] != "ordret" or not u["trykt"]:
            tavs("står ikke ordret")
            continue
        spaend = _find(post.tekst, u["trykt"], fra, til, _TEGN.get(u["type"])) or (None if u["type"] in _TEGN else _find(post.tekst, u["trykt"], 0, len(post.tekst)))
        if spaend is None:
            tavs("ikke fundet i sit eget stykke")
            continue
        mere = {}
        if u["type"] in _TEGN:
            mere["dato"] = _dato(u["vaerdi"], u)
            if mere["dato"] is None:
                tavs("ikke kun en dato")
                continue
        if not post.foresla(PRAEDIKAT[u["type"]], u["vaerdi"], spaend, **mere):
            tavs("rører noget udeladt")
            continue
        if u.get("sted_trykt") and (s := _find(post.tekst, u["sted_trykt"], spaend[1], til)):
            post.foresla(STED, {"raw": u["sted_trykt"]}, s, om=PRAEDIKAT[u["type"]], sogn=u.get("sogn"))


def _udeladte(eksport: dict) -> set[str]:
    u = eksport.get("udeladt") or {}
    return {*u.get("poster", []), *u.get("personer", [])}


def lav_plan(eksport: dict, res: dict) -> dict:
    krav(eksport.get("format") == EKSPORT_FORMAT and eksport.get("bopael") == "udeladt", "EKSPORT_FORMAT")
    krav([res[k] for k in ("udgave", "tekst_sha256")] == [eksport[k] for k in ("udgave", "tekst_sha256")], "LISTE_OG_EKSPORT_PASSER_IKKE")
    udeladte = _udeladte(eksport)
    vielser_af: dict[str, list[dict]] = {}
    for r in eksport["relationer"]:
        if r["type"] == "ægteskab":
            vielser_af.setdefault(r["fra"], []).append(r)
    dele, poster, vielser, tavse, pos = [], [], [], [], 0
    for p in eksport["poster"]:
        tekst, personer = p["tekst"], {q["noegle"]: q for q in p["personer"]}
        dele.append(tekst)
        hoved = _Post(p["record_key"], p["record_key"], pos, tekst, p["pdfside"])
        poster.append(hoved)
        snit = _vielser(tekst)
        q = personer.pop(p["record_key"], None)
        krav(q is not None, f"FORSLAG_POST_UDEN_PERSON:{p['record_key']}")
        _oplysninger(hoved, q, *snit[0]["raa"], tavse)
        for r in vielser_af.pop(p["record_key"], []):
            s = snit.get(r["nr"])
            krav(s, f"FORSLAG_VIELSE_IKKE_FUNDET:{p['record_key']}")
            a, b = s["raa"]
            raa, dato = tekst[a:b], None
            if r["trykt"]:
                d = _find(raa, r["trykt"], 0, len(raa))
                krav(d, f"FORSLAG_VIELSE_IKKE_FUNDET:{p['record_key']}")
                if (g := _dato(raa[d[0]:d[1]], r)):
                    dato = {"char_from": d[0], "char_to": d[1]} | g
            krav(len(raa) <= 512 and hoved.foresla(VIELSE, {"raw": raa}, (a, b), dato=dato, nr=r["nr"], partner=r["til"]), f"FORSLAG_VIELSE_ROERER_UDELADT:{p['record_key']}")
            vielser.append({"noegle": p["record_key"], "partner": r["til"], "nr": r["nr"], "sted": r["sted"], "sogn": r["sogn"], "skilt": r["skilt"], "skilt_trykt": r["skilt_trykt"]})
            if r["til"] and (q := personer.pop(r["til"], None)):
                krav(s["partner"] and s["partner"][1] > s["partner"][0], f"FORSLAG_AEGTEFAELLE_IKKE_FUNDET:{r['til']}")
                x, y = s["partner"]
                egen = _Post(r["til"], r["til"], pos + x, tekst[x:y], p["pdfside"])
                poster.append(egen)
                _oplysninger(egen, q, 0, y - x, tavse)
        for q in personer.values():     # forældrenoten: hører til den, der har sin egen post, eller bliver i teksten
            tavse += [{"noegle": q["noegle"], "type": u["type"], "trykt": u["trykt"], "grund": "om en anden end postens person"} for u in q["paastande"]]
        pos += len(tekst) + 1
    krav(not vielser_af, "FORSLAG_VIELSE_UDEN_POST")
    ud = {"format": FORMAT, "udgave": eksport["udgave"], "tekst_sha256": eksport["tekst_sha256"], "eksport_sha256": kontrolsum(eksport), "kildetekst": "\n".join(dele),
          "poster": [x.data() for x in poster if x.dele], "vielser": vielser, "vielser_i_kilden": sum(r["type"] == "ægteskab" for r in eksport["relationer"]),
          "ikke_foreslaaet": tavse, "udeladt": len(udeladte)}      # kun antallet: nøglen er også et spor
    ud["antal"] = dict(sorted(Counter(f["praedikat"] for p in ud["poster"] for f in p["forslag"]).items()))
    kontrol(ud, eksport, res)
    return ud | {"plan_sha256": kontrolsum(ud)}


def kontrol(plan: dict, eksport: dict, res: dict) -> None:
    """Sidste værn, på det færdige: bopæl, udeladte personer, forældreforhold, antal og positioner."""
    krav(plan["antal"].get(VIELSE, 0) == plan["vielser_i_kilden"], "FORSLAG_ANTAL_VIELSER")
    noegler = [p["record_key"] for p in plan["poster"]]
    krav(len(noegler) == len(set(noegler)), "FORSLAG_POST_DOBBELT")
    roert, ude = [], _udeladte(eksport)
    for p in plan["poster"]:
        krav(plan["kildetekst"][p["char_from"]:p["char_to"]] == p["tekst"], "FORSLAG_POSITION")
        for f in p["forslag"]:
            krav(f["praedikat"] in (*KAN_FORESLAAS, STED), "FORSLAG_PRAEDIKAT")
            krav(f["klausuler"], "FORSLAG_UDEN_KLAUSUL")
            citeret = [p["tekst"][a:b] for a, b in (p["klausuler"][i - 1] for i in f["klausuler"])]
            krav(not any(m in t for t in citeret for m in (UDELADT, UDELADT_TEKST, DAEK)), "FORSLAG_KLAUSUL_UDELADT")
            vaerdi = f["value"] if isinstance(f["value"], str) else f["value"]["raw"]
            krav(_glat(vaerdi) in _glat("".join(citeret)), "FORSLAG_IKKE_I_KLAUSULEN")
            roert += [{"noegle": f["noegle"], "trykt": t} for t in [vaerdi, *citeret]]
    krav(not ude & ({p["noegle"] for p in plan["poster"]} | {v["partner"] for v in plan["vielser"]} | {t["noegle"] for t in plan["ikke_foreslaaet"]}), "FORSLAG_UDELADT_PERSON")
    kontrol_bopael(res, eksport, {"paastande": roert}, [])
    # Hele kildeteksten går i basen, ikke kun det, forslagene rører.  Et ord, der i listen selv kun står i klammer, må ikke være med; her regnes
    # der ud fra listen, så en eksport, hvor en adresse er sluppet ud af klammen, også bliver fanget.
    aabne = _ord(" ".join(re.sub(r"\[[^\[\]]*\]", " ", p["tekst"]) for p in res["poster"]))
    lukkede = {x for p in res["poster"] for x in _bopaelsord(p)} - aabne
    krav(not lukkede & _ord(plan["kildetekst"].replace(UDELADT, " ").replace(UDELADT_TEKST, " ")), "BOPAEL_I_TILLAEG")


def laes_plan(plan: dict) -> dict:
    krav(isinstance(plan, dict) and plan.get("format") == FORMAT and plan.get("plan_sha256") == kontrolsum({k: v for k, v in plan.items() if k != "plan_sha256"}), "FORSLAGSPLAN_AENDRET")
    return plan


# ---------------------------------------------------------------- profiler og manifester

def lav_profiler(plan: dict, navn: str, citat: str, praedikater: list[str]) -> dict:
    """Fire skriverprofiler med samme opsætning; basen vil have højst én ny slags skrivning pr. profil."""
    krav(re.fullmatch(r"[a-z0-9][a-z0-9-]*", navn) and citat.count("{page_from}") == 1, "FORSLAG_PROFIL")
    krav(praedikater and len(set(praedikater)) == len(praedikater) and set(praedikater) <= set(KAN_FORESLAAS), "FORSLAG_PRAEDIKAT")
    # Hver slags, planen foreslår, skal være med; ellers ville oplysningen ligge i basen uden hverken at blive skrevet eller valgt fra.
    krav(set(plan["antal"]) - {STED} <= set(praedikater), "FORSLAG_PRAEDIKAT_MANGLER_I_PROFILEN")
    config = {"citation_label_template": citat, "extractor_version": REGLER, "rendition_key": f"{navn}-liste",
              "rendition_kind": "ocr_text", "rendition_metadata": {"bopael": "udeladt", "udgave": plan["udgave"]}, "run_key_prefix": f"{navn}:", "schema_version": FORMAT,
              "text_form": "raw", "helpost_observation_kind": "person_post", "persona_key_prefix": f"{navn}:",
              "tillaeg": {"grundlag": None, "bogtekst": "ny", "praedikater": sorted(praedikater)}}
    return {"format": PROFILER, "plan_sha256": plan["plan_sha256"],
            "profiler": [{"trin": t, "profile_id": f"{navn}-{t}", "profile_version": "v1", "profile_sha256": bim._sha(c), "writer_config": c}
                         for t in TRIN for c in [config | {"observation_extraction_method": METODE.get(t, "presens_parser")}]]}


def _element(trin: str, noegle: str, payload: dict) -> dict:
    klasse = TRIN[trin][0]
    if trin == "forslag":
        nt = deterministisk_noegle_tekst(klasse, {"record_key": noegle})
    else:
        nt = afgoerelse_noegle_tekst(ART, {"record_key": noegle} if trin == "kilde" else {"klasse": klasse, "record_key": noegle})
    return {"element_id": f"{klasse.replace('_', '-')}:{noegle}", "dependency_class": klasse, "element_key": nt, **payload}


def _kilde(plan: dict, p: dict) -> dict:
    return {"disposition": "retain_source_only", "category": "person_post", "source_record_key": p["record_key"], "source_span": {k: p[k] for k in ("char_from", "char_to")},
            "page_evidence": {"page_from": p["side"], "page_to": p["side"]}, "verbatim_text": p["tekst"], "rendition_content_sha256": sha(plan["kildetekst"])}


def _klausul(plan: dict, p: dict) -> dict:
    return {"source_record_key": p["record_key"], "rendition_content_sha256": sha(plan["kildetekst"]), "rendition_projection_sha256": sha(plan["kildetekst"]),
            "parent_verbatim_sha256": sha(p["tekst"]), "ledger_sha256": plan["plan_sha256"], "clause_rules_version": REGLER, "segmenter_version": FORMAT, "gap_charset": MELLEMRUM,
            "clauses": [{"ordinal": i, "char_from": a, "char_to": b, "rendition_char_from": p["char_from"] + a, "rendition_char_to": p["char_from"] + b,
                         "classification": "record_text", "flags": [], "verbatim_sha256": sha(p["tekst"][a:b])} for i, (a, b) in enumerate(p["klausuler"], 1)]}


def _forslag(plan: dict, p: dict) -> dict:
    slags = {"person": "property", "event": "event", "mention": "mention"}
    return {"source_record_key": p["record_key"], "runner_manifest_sha256": plan["plan_sha256"], "model_version": "presens_parser", "prompt_version": FORMAT,
            "claims": [{"claim_id": f["claim_id"], "predicate": f["praedikat"], "interpretation_kind": slags[f["praedikat"].split(".")[0]], "value": f["value"], "confidence": 1,
                        "persona_role": "other" if f["praedikat"] == STED else "principal",
                        "cited_clauses": [{"ordinal": i, "verbatim_sha256": sha(p["tekst"][slice(*p["klausuler"][i - 1])])} for i in f["klausuler"]]} for f in p["forslag"]]}


def lav_manifest(plan: dict, trin: str, profiler: dict, *, source_id: int, import_id: str, omtaler: dict | None = None) -> dict:
    plan = laes_plan(plan)
    krav(profiler.get("format") == PROFILER and profiler.get("plan_sha256") == plan["plan_sha256"], "FORSLAGSPROFIL_PASSER_IKKE")
    profil = next(x for x in profiler["profiler"] if x["trin"] == trin)
    krav(bim._sha(profil["writer_config"]) == profil["profile_sha256"], "FORSLAGSPROFIL_AENDRET")
    krav(type(source_id) is int and 0 < source_id <= bim.SOURCE_ID_MAKS and bim._uuid(import_id), "FORSLAG_IMPORT")
    poster = plan["poster"]
    if trin == "persona":
        omtaler = omtaler or {}
        krav(set(omtaler) == {p["record_key"] for p in poster}, "FORSLAG_OMTALER_PASSER_IKKE")
        nyttelast = [{"source_record_key": p["record_key"], "mention_id": omtaler[p["record_key"]], "mention_text_sha256": sha(p["tekst"])} for p in poster]
    else:
        poster = [p for p in poster if trin != "forslag" or p["forslag"]]
        nyttelast = [{"kilde": _kilde, "klausul": _klausul, "forslag": _forslag}[trin](plan, p) for p in poster]
    if trin != "forslag":       # de samme prøver, som manifestbyggeren selv laver
        nyttelast = [_genprov(trin, x) for x in nyttelast]
    operationer = sorted((_element(trin, p["record_key"], x) for p, x in zip(poster, nyttelast)), key=lambda o: o["element_key"])
    ud = {"source": {"id": source_id, "profile_id": profil["profile_id"], "profile_sha256": profil["profile_sha256"]}, "operationsklasse": "skelet",
          "expected_counts": {"source_evidence": 0, "person_creates": 0, "canonical_delta": 0} | {TRIN[trin][1]: len(operationer)}, "operations": operationer,
          "import": {"id": import_id, "package_sha256": plan["plan_sha256"]}, "provenance": {"generator": FORMAT, "trin": trin, "plan_sha256": plan["plan_sha256"]}}
    return ud | {"manifest_content_sha256": bim._sha(ud)}


def _genprov(trin: str, x: dict) -> dict:
    klasse, g = TRIN[trin][0], dict(x)
    e = {"dependency_class": klasse, "noegle": {"record_key": x["source_record_key"]}}
    if trin == "kilde":
        g.pop("disposition")
    if trin == "persona":
        e["database"] = {"mention_id": g.pop("mention_id")}
    return bim.PAYLOAD_BYGGERE[klasse]({**e, "grundlag": g}, {}, {})


# ---------------------------------------------------------------- kommandolinjen

def _laes(sti: Path):
    return json.loads(sti.read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = ap.add_subparsers(dest="hvad", required=True)
    a = under.add_parser("plan")
    a.add_argument("eksport", type=Path)
    a.add_argument("--poster", type=Path, required=True)
    a.add_argument("--foer", type=Path, help="eksporten, før nogen blev udeladt; kræves, når nogen er det")
    a.add_argument("--set-efter", action="append", default=[])
    a.add_argument("--navnebror", action="append", default=[])
    a.add_argument("--slaegtsnavn", action="append", default=[])
    b = under.add_parser("profiler")
    b.add_argument("plan", type=Path)
    b.add_argument("--navn", required=True)
    b.add_argument("--citat", required=True)
    b.add_argument("--praedikater", required=True)
    c = under.add_parser("manifest")
    c.add_argument("plan", type=Path)
    c.add_argument("--trin", choices=list(TRIN), required=True)
    c.add_argument("--profiler", type=Path, required=True)
    c.add_argument("--source-id", type=int, required=True)
    c.add_argument("--import-id", required=True)
    c.add_argument("--omtaler", type=Path)
    for x in (a, b, c):
        x.add_argument("--ud", type=Path, required=True)
    v = ap.parse_args(argv)
    try:
        if v.hvad == "plan":
            eksport = _laes(v.eksport)
            ud = lav_plan(eksport, _laes(v.poster))
            if eksport.get("udeladt"):
                krav(v.foer, "FORSLAG_UDELAD_IKKE_EFTERPROEVET")
                foer = _laes(v.foer)
                krav(kontrolsum(foer) == eksport["udeladt"]["foer_sha256"], "FORSLAG_UDELAD_IKKE_EFTERPROEVET")
                skriv(v.ud, ud)
                try:
                    presens_udelad.efterproev(foer, eksport, v.ud, v.set_efter, tuple(v.slaegtsnavn) or presens_udelad.SLAEGTSNAVNE, v.navnebror)
                except BaseException:
                    v.ud.unlink()       # en plan med et spor af en udeladt må ikke blive liggende
                    raise
        elif v.hvad == "profiler":
            ud = lav_profiler(laes_plan(_laes(v.plan)), v.navn, v.citat, v.praedikater.split(","))
        else:
            ud = lav_manifest(_laes(v.plan), v.trin, _laes(v.profiler), source_id=v.source_id, import_id=v.import_id, omtaler=_laes(v.omtaler) if v.omtaler else None)
        skriv(v.ud, ud)
    except (TillaegFejl, presens_udelad.EksportFejl, bim.ManifestFejl) as e:
        print(f"FEJL {getattr(e, 'kode', None) or e}", file=sys.stderr)
        return 2
    print(json.dumps({"plan": lambda: {"poster": len(ud["poster"]), "vielser_i_kilden": ud["vielser_i_kilden"], "forslag": ud["antal"],
                                       "ikke_foreslaaet": dict(Counter(t["grund"] for t in ud["ikke_foreslaaet"]))},
                      "profiler": lambda: {"profiler": len(ud["profiler"])}, "manifest": lambda: ud["expected_counts"]}[v.hvad](), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
