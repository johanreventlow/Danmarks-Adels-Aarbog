"""Projektejerens klik-ark (7b L1b): kort -> ark -> svar -> afgørelsespakke. Alle navne, tekster og årstal er opdigtede."""
import copy
import hashlib
import json
import os
import random
import re
import shutil
import stat
import subprocess
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path[:0] = [str(HER), str(HER.parents[3] / "tools" / "afgoerelsespakke")]
import afgoerelsespakke as ap  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import kandidatgate as kg  # noqa: E402
import kort_ark as ka  # noqa: E402
import run_import_chain as rc  # noqa: E402
import rygrad_udvaelg as ru  # noqa: E402
from reimport_profile import load_profile  # noqa: E402

REF = HER.parent / "references" / "reimport-profiles"
PROFILER = [load_profile(REF / f"daa-2018-20-r2-{n}-v1.json") for n in ("rygrad", "relation-persona")]
KP = bim.kaedeprofil(PROFILER[0])
G = KP["doedsgraense"]
P = "r2:"
LOES = "record-00000000-0000-5000-8000-000000000001"   # en post uden nummer
H = lambda x: hashlib.sha256(x.encode()).hexdigest()  # noqa: E731

TEKSTER = {
    "I-1": "1. Asger Prøvesen, til Tænkestrup og Opdigtegaard, nævnes 1391 og 1404, hvor han sad i retten; pantsatte 1407 Tænkestrup til sin broder og "
           "levede endnu 1412. Gift med Marine Eksempelsdatter, som var enke 1419 og da solgte sin part af gaarden.",
    "I-2": "2. Bodil Prøvesdatter, nonne i et opdigtet kloster.",
    "I-3": "3. En datter, nævnt uden navn i broderens skifte.",
    "I-4": "4. Claus Prøvesen, var 1433 vidne paa et opdigtet ting.",
    "I-5": "5. Ditlev Prøvesen, faldt i striden ved Tænkestrup. Gift med NN.",
    "I-6": "6. Esge Prøvesen, skrev sig 1440 til Opdigtegaard. Gift med NN, som overlevede ham.",
    "II-7": "7. Folmer Prøvesen. Gift 1. gang med Gyda Fiktivsdatter eller Hylleborg Fiktivsdatter, om hvem intet videre vides.",
    "II-8": "8. Ingeborg Prøvesdatter, antages at være datter af Esge.",
    LOES: "Klaus Prøvesen nævnes 1433 som væbner; hans plads i slægten er ukendt.",
    "slaegt-tekst:proevesen": "Slægten Prøvesen førte i vaabnet en opdigtet stjerne. Slægtens første mand skal have været gift ind i slægten Fiktiv.",
}


def _dg(noegle, aar=(), faktum=False):
    return bim.doedsgrundlag(noegle, list(aar), faktum, G)


def _kl(medlemmer, udfald, prod=(), egne=(), aarsag=()):
    return {"klynge_id": H("k" + "".join(medlemmer)), "medlemmer": list(medlemmer), "klynge_udfald": "sikker", "uden_navn": "uden_navn" in aarsag, "aarsag": list(aarsag),
            "udfald": udfald, "prod_kandidater": [{"person_id": p, "score": s} for p, s in prod],
            "egne_kandidater": [{"person_id": 900 + i, "persona_keys": [k], "score": 0.7} for i, k in enumerate(egne)], "kort_hash": H("h" + "".join(medlemmer) + str(prod) + str(egne))}


def _gate(led, klynger, registrering=()):
    return {"gate_version": "import-gate-2", "led": led, "cfg": {"kandidat": 0.5, "sikker": 0.7}, "klynger": klynger, "registrering": list(registrering)}


def _reg(persona_id, person, signaler):
    return {"source_persona_id": persona_id, "candidate_person_id": person, "rank": 1, "score": 0.8, "tier": "review", "basis": {"signals": signaler}}


MARINE, GYDA, HYLLE = "I-1#rel-marriage-120-24", "II-7#rel-marriage-30-20", "II-7#rel-marriage-55-24"   # ægtefællens nøgle har ikke hovedpostens præfiks


def _vielse(n):
    return f"0000000{n}-0000-5000-8000-000000000000#{H('v%d' % n)}"


def _par(barn, foraelder):
    """Et godkendt forældrepar fra krydstjekket (godkendelse-input.json)."""
    klausul = {"occurrence_key": "source-evidence:" + foraelder, "char_from": 0, "char_to": 9, "ref": {"sex": "ukendt"}}
    return {"art": "foraeldre_par", "noegle": f"{barn}:{foraelder}", "vaerdi": {"input_sha256": H(barn + foraelder), "konfidens": "sikker", "kuld": None, "klausuler": [klausul]}}


def _hustru(persona, navn, hovedpost, n):
    tekst = TEKSTER[hovedpost]
    return {"persona_key": persona, "navn": navn, "hovedperson_egen": True, "antal_vielser": 1, "doedsgrundlag": _dg(persona),
            "vielser": [{"noegle": _vielse(n), "hovedperson": P + hovedpost, "klausul": tekst[tekst.index("Gift"):]}]}


def kilder():
    """Alle kortarter med opdigtede poster: samme form som kædens frosne filer og kort_ark_visning.sql."""
    poster = [r for r in TEKSTER if not r.startswith("slaegt-tekst")]
    aar = {"I-1": (1391, 1404, 1407, 1412), "I-4": (1433,), "I-6": (1440,), LOES: (1433,)}
    regel = lambda r: r in aar  # noqa: E731
    a = {P + "I-1": _kl([P + "I-1"], "kort", prod=((71, 0.9), (72, 0.8)), aarsag=["prod_kandidat"]),
         P + "I-3": _kl([P + "I-3"], "kort", aarsag=["uden_navn"]),
         P + "I-4": _kl([P + "I-4"], "kort", aarsag=["graensepar", "usikker_klynge"]),
         P + LOES: _kl([P + LOES], "kort", aarsag=["graensepar", "usikker_klynge"])}
    gate_a = _gate("A", [a.get(P + r) or _kl([P + r], "ny_person") for r in poster], [_reg("id-I-1", 71, ["name", "death"]), _reg("id-I-1", 72, ["name"])])
    gate_b = _gate("B", [_kl([MARINE], "kort", prod=((73, 0.7),), aarsag=["prod_kandidat"]), _kl([GYDA], "ny_person"), _kl([HYLLE], "ny_person")],
                   [_reg("id-marine", 73, ["name"])])
    tekst = lambda r: [TEKSTER[r]]  # noqa: E731
    hul = lambda r, uden, frie: {"record_key": r, "uden_person": uden, "uden_klausuler": False, "forekomster": [  # noqa: E731
        {"occurrence_key": "source-evidence:" + r, "frie": frie, "klausuler": [TEKSTER[r][TEKSTER[r].lower().index("gift"):]]}]}
    udvaelg = {"import_id": "00000000-0000-4000-8000-000000000001", "koersel": 1, "kort": [], "disposition": [], "par": [], "oprettelsesposter": {}, "s3_manifester": [],
               "doedsgrundlag": [{"noegle": {"record_key": r, "klasse": "person_from_persona"}, "grundlag": _dg(P + r, aar.get(r, ())), "tekster": [] if regel(r) else tekst(r)}
                                 for r in poster],
               "slaegt": [{"record_key": LOES, "struktur_noegler": ["fiktiv", "proevesen"]}],
               "stamtavle_personas": [P + r for r in poster if r != LOES],
               "huller": [hul("I-5", False, 1), hul("I-6", False, 1), hul("slaegt-tekst:proevesen", True, 1)],
               "noegler": {"poster": list(TEKSTER), "forekomster": {"source-evidence:" + r: int(r in ("I-5", "I-6", "slaegt-tekst:proevesen")) for r in TEKSTER},
                           "vielser": [{"noegle": _vielse(n), "forekomster": ["source-evidence:" + r], "poster": [r], "aegtefaeller": []}
                                       for n, r in ((1, "I-1"), (2, "II-7"), (3, "II-7"))]}}
    tillaeg = {"import_id": udvaelg["import_id"], "koersel": 1, "kort": [], "udeladt": 0, "base": {"afgoerelse_sha256": H("b"), "s3_pakke_sha256": H("s")},
               "hovedposter": {P + r: {"grundlag": "ny_person"} for r in poster},
               "aegtefaeller": [_hustru(MARINE, "Marine Eksempelsdatter", "I-1", 1), _hustru(GYDA, "Gyda Fiktivsdatter", "II-7", 2), _hustru(HYLLE, "Hylleborg Fiktivsdatter", "II-7", 3)]}
    navne = {"I-1": "Asger Prøvesen", "I-2": "Bodil Prøvesdatter", "I-3": None, "I-4": "Claus Prøvesen", "I-5": "Ditlev Prøvesen", "I-6": "Esge Prøvesen", "II-7": "Folmer Prøvesen",
             "II-8": "Ingeborg Prøvesdatter", LOES: "Klaus Prøvesen"}
    visning = {"slaegter": {"proevesen": "Prøvesen", "fiktiv": "Fiktiv"},
               "poster": {r: {"side_fra": 11 if r.startswith("I-") else 12, "side_til": 12, "slaegt": None if r == LOES or r.startswith("slaegt") else "proevesen", "tekster": tekst(r)}
                          for r in TEKSTER},
               "personaer": {**{P + r: {"id": "id-" + r, "navn": n, "foedt": None, "doed": None} for r, n in navne.items()},
                             MARINE: {"id": "id-marine", "navn": "Marine Eksempelsdatter", "foedt": None, "doed": None},
                             GYDA: {"id": "id-gyda", "navn": "Gyda Fiktivsdatter", "foedt": None, "doed": None},
                             HYLLE: {"id": "id-hylle", "navn": "Hylleborg Fiktivsdatter", "foedt": None, "doed": None}},
               "personer": {"71": {"vises": True, "skjult": False, "navn": "Asker Prøvesen", "foedt": "ca. 1360", "doed": "efter 1412", "aegtefaeller": ["Marine Eksempelsdatter"],
                                   "foraeldre": ["Troels Prøvesen"]},
                            "72": {"vises": False}, "73": {"vises": True, "skjult": False, "navn": "Marine Eksempelsdatter", "foedt": None, "doed": None, "aegtefaeller": [], "foraeldre": []}}}
    return {"import_id": udvaelg["import_id"], "koersel": 1, "gate_a": gate_a, "gate_b": gate_b, "godkendelse": udvaelg, "tillaeg": tillaeg,
            "par": [_par("I-2", "I-1"), _par("II-7", "I-4")], "navnepar": [{"barn": "II-8", "foraelder": "I-6"}], "visning": visning, "doedsgraense": G,
            "profiler": [{"profile_id": p["profile_id"], "profile_sha256": p["profile_sha256"]} for p in PROFILER]}


TOVE, RIKKE = "II-8#rel-marriage-20-10", "I-5#rel-marriage-40-10"


def kilder_klynger():
    """Som kilder(), men med grupper: én, projektejeren selv skal svare på (I-4, LOES, III-9), én, programmet har dannet (III-10, III-11, III-12), og
    ægtefæller, der kan være samme person som en post i importen: Gyda og Hylleborg (III-13), Rikke (I-5's, måske II-8) og Tove (II-8's, afgjort som I-5)."""
    k = kilder()
    poster = {"III-9": ("9. Klaus Prøvesen, nævnt som væbner.", "Klaus Prøvesen", True, (1435,)), "III-10": ("10. Mogens Prøvesen, uden aar.", "Mogens Prøvesen", True, ()),
              "III-11": ("Mogens Prøvesen nævnes i et opdigtet brev.", "Mogens Prøvesen", False, ()), "III-12": ("Mogens Prøvesen nævnes igen.", "Mogens Prøvesen", False, ()),
              "III-13": ("13. Gyda Prøvesdatter, nævnt 1450.", "Gyda Prøvesdatter", True, (1450,))}
    u, v = k["godkendelse"], k["visning"]
    for rk, (tekst, navn, placeret, aar) in poster.items():
        u["doedsgrundlag"].append({"noegle": {"record_key": rk, "klasse": "person_from_persona"}, "grundlag": _dg(P + rk, aar), "tekster": [] if aar else [tekst]})
        u["stamtavle_personas"] += [P + rk] if placeret else []
        u["slaegt"] += [] if placeret else [{"record_key": rk, "struktur_noegler": ["fiktiv", "proevesen"]}]
        u["noegler"]["poster"].append(rk)
        u["noegler"]["forekomster"]["source-evidence:" + rk] = 0
        v["poster"][rk] = {"side_fra": 13, "side_til": 13, "slaegt": "proevesen" if placeret else None, "tekster": [tekst]}
        v["personaer"][P + rk] = {"id": "id-" + rk, "navn": navn, "foedt": None, "doed": None}
    k["gate_a"]["klynger"] = [x for x in k["gate_a"]["klynger"] if x["medlemmer"][0] not in (P + "I-4", P + LOES)] + [
        _kl([P + "I-4", P + LOES, P + "III-9"], "kort", aarsag=["usikker_klynge"]), _kl([P + "III-10", P + "III-11", P + "III-12"], "ny_person"), _kl([P + "III-13"], "ny_person")]
    b = {x["medlemmer"][0]: x for x in k["gate_b"]["klynger"]}
    k["gate_b"]["klynger"] = [b[MARINE], *(_kl([m], "kort", egne=(P + "III-13",), aarsag=["egen_kandidat"]) for m in (GYDA, HYLLE)),
                              _kl([RIKKE], "kort", egne=(P + "II-8",), aarsag=["egen_kandidat"]), _kl([TOVE], "samme_klynge", egne=(P + "I-5",))]
    for m, navn, post, n in ((RIKKE, "Rikke Prøvesdatter", "I-5", 4), (TOVE, "Tove Opdigtet", "II-8", 5)):
        k["tillaeg"]["aegtefaeller"].append({"persona_key": m, "navn": navn, "hovedperson_egen": True, "antal_vielser": 1, "doedsgrundlag": _dg(m),
                                             "vielser": [{"noegle": _vielse(n), "hovedperson": P + post, "klausul": f"Gift med {navn}."}]})
        v["personaer"][m] = {"id": "id-" + m, "navn": navn, "foedt": None, "doed": None}
        u["noegler"]["vielser"].append({"noegle": _vielse(n), "forekomster": ["source-evidence:" + post], "poster": [post], "aegtefaeller": []})
    return k


def kilder_familie():
    """Som kilder_klynger(), men med familieled, som svarene kan gøre umulige: III-9 er barn af LOES (de kan være samme person), I-2 står som barn hos både
    I-1 og I-3, og II-7 er forælder til III-13, som ægtefællerne Gyda og Hylleborg kan være samme person som. Person 71 er kandidat for både I-1 og I-3, og
    person 73 for II-7 og gruppen med hans far I-4."""
    k = kilder_klynger()
    for kl in k["gate_a"]["klynger"]:
        if (m := kl["medlemmer"][0]) in (P + "I-3", P + "I-4", P + "II-7"):
            pid = 71 if m == P + "I-3" else 73
            kl.update(udfald="kort", aarsag=[*kl["aarsag"], "prod_kandidat"], prod_kandidater=[{"person_id": pid, "score": 0.8}], kort_hash=H(f"d{m}{pid}"))
    k["par"] += [_par("III-9", LOES), _par("I-2", "I-3"), _par("III-13", "II-7")]
    return k


FIXTURER = {"enkle": kilder, "klynger": kilder_klynger, "familie": kilder_familie, "koen": lambda: kilder_koen()}


def ark(k=None, **kw):
    return ka.byg_ark(k or kilder(), **{"opdigtet": False, **kw})


def spm(a, art=None, **noegle):
    ud = [q for k in a["kort"] for q in k["spoergsmaal"] if art in (None, q["art"]) and noegle.items() <= q["noegle"].items()]
    return ud


def _pakke(a, svarfil_, *, aktuelt, **kw):
    """Én svarrunde; flere runder: ka.pakke_af_svar([(ark, svarfil), ...], aktuelt=...)."""
    return ka.pakke_af_svar([(a, svarfil_)], aktuelt=aktuelt, **kw)


def svarfil(a, valg, bekraeft=(), tid=1000):
    """Som arkets »Hent svar«: valget, tidspunktet og kortets binding pr. spørgsmål. `valg` {id: valg}; et ukendt id får en tom binding."""
    bindinger = {q["id"]: q["binding_sha256"] for q in spm(a)}
    return {"skema": ka.SVAR_SKEMA, "ark_sha256": ka.ark_sha256(a), "opdigtet": a["opdigtet"],
            "svar": {i: {"valg": v, "tid": tid, "binding": bindinger.get(i, H("ukendt"))} for i, v in valg.items()}, "bekraeftelser": {g: {"valg": "ja", "tid": tid, "binding": g} for g in bekraeft}}


def alle(a, **over):
    """Første svar på hvert spørgsmål, som ikke er spærret (over: {spørgsmålets id: valg})."""
    return {q["id"]: over.get(q["id"]) or next(v["valg"] for v in q["valg"] if not v.get("spaerret")) for q in spm(a)}


GRP = lambda a: [g["id"] for g in a["grupper"]]  # noqa: E731


def test_arket_har_praecis_kaedens_kort_med_kaedens_sha():
    k, a = kilder(), ark()
    tom = {"schema_version": ap.SCHEMA_VERSION, "import_key": "x", "profiles": k["profiler"], "runner_output": [], "afgoerelser": []}
    for led in ("a", "b"):
        for c in kg.aabne_kort(k["gate_" + led], kg.gate_til_pakke(k["gate_" + led], tom)):
            q, = spm(a, "identitet", persona_key=c["persona_key"])
            assert q["input_sha256"] == c["input_sha256"]
    assert {art: len(spm(a, art)) for art in ka.ARTER} == {"identitet": 5, "doedsgrundlag": 8, "slaegt": 1, "klausul": 3, "hovedpost": 1, "navnepar": 1, "koen": 0}   # kønskortene opstår først efter S5
    assert len({q["id"] for q in spm(a)}) == len(spm(a))


def _koen_element(persona, *titler):
    """Udvælgerens element for en oprettet person med titler (udvaelg_koen_rule.sql)."""
    kilder_ = [{"art": "titelord", "noegle": f"00000000-0000-4000-8000-0000000000{i:02d}", "vaerdi": t, "status": "proposed", "praedikat": "person.title", "vaerdi_form": "streng" if isinstance(t, str) else "objekt",
                "skrevet_af_importen": True} for i, t in enumerate(titler, 1)]
    return {"dependency_class": "koen_rule", "noegle": {"persona_key": persona}, "grundlag": {"persona_key": persona, "er_oprettelsespersona": True, "kort_samme": False, "kilder": kilder_}}


def kilder_koen():
    """Som kilder(), men efter S5: I-1's titler er uenige om kønnet, Marines er ulæselig; I-2's er entydig og giver intet kort."""
    k = kilder()
    return {**k, "koen": [_koen_element(P + "I-1", "Ridder", "Fru"), _koen_element(P + "I-2", "Fru"), _koen_element(MARINE, {"opdigtet": 1})]}


def test_koenskortet_kan_besvares_i_arket():
    """Uden for en lokal kopi tager kæden kun svar fra arket, så et kort, arket ikke kan stille, ville standse importen efter S5."""
    k = kilder_koen()
    a, vent = ark(k), ru.koen_kort(k["koen"])
    assert [(q["noegle"], q["input_sha256"]) for q in spm(a, "koen")] == [(c["noegle"], c["input_sha256"]) for c in sorted(vent, key=lambda c: c["noegle"]["persona_key"] == MARINE)]
    q, = spm(a, "koen", persona_key=P + "I-1")
    assert [v["valg"] for v in q["valg"]] == [*rc.KORT_VALG["koen"], ka.VED_IKKE] and "Ridder" in q["hjaelp"][0] and "Fru" in q["hjaelp"][0]
    foer = {q["id"]: q["binding_sha256"] for q in spm(ark())}   # de andre kort er uændrede, så svarene fra før S5 gælder stadig
    assert {i: b for i, b in ((q["id"], q["binding_sha256"]) for q in spm(a)) if i in foer} == foer and len(spm(a)) == len(foer) + 2
    pakke, o = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    givet = {json.dumps(x["noegle"], sort_keys=True): (x["valg"], x["input_sha256"]) for x in pakke["afgoerelser"]}
    assert o["ubesvarede"] == 0 and all(givet[json.dumps(c["noegle"], sort_keys=True)] == ("lad_staa_tom", c["input_sha256"]) for c in vent)
    assert ("koen", MARINE, "lad_staa_tom") in {(h, n, v) for h, n, v in rc.svar_i_pakken(pakke)}
    pakke, o = _pakke(a, svarfil(a, alle(a, **{q["id"]: ka.VED_IKKE}), GRP(a)), aktuelt=a)
    assert o["stilles_igen"] == {"ved_ikke": 1} and len([x for x in pakke["afgoerelser"] if x["noegle"].get("klasse") == "koen_rule"]) == 1


def test_et_koenskort_om_en_ukendt_person_stopper_arket():
    with pytest.raises(ka.ArkFejl, match="ARK_KOEN_UKENDT"):
        ark({**kilder(), "koen": [_koen_element(P + "XX-9", "Ridder", "Fru")]})


def test_flere_spoergsmaal_om_samme_person_staar_paa_eet_kort():
    a = ark()
    k, = [k for k in a["kort"] if k["persona_key"] == P + "I-3"]
    assert [q["art"] for q in k["spoergsmaal"]] == ["identitet", "doedsgrundlag"]
    k, = [k for k in a["kort"] if k["persona_key"] == P + LOES]
    assert [q["art"] for q in k["spoergsmaal"]] == ["identitet", "slaegt"]
    k, = [k for k in a["kort"] if k["persona_key"] == P + "II-8"]
    assert [q["art"] for q in k["spoergsmaal"]] == ["doedsgrundlag", "navnepar"]


def test_poster_der_minder_om_hinanden_vises_sammen():
    q, = spm(ark(), "identitet", persona_key=P + "I-4")
    assert ["".join(s[0] for s in t["dele"]) for t in q["ekstra_tekster"]] == [TEKSTER[LOES]] and "Klaus Prøvesen" in q["hjaelp"][0]


def test_raekkefoelge_hovedposter_foer_aegtefaeller():
    typer = [k["type"] for k in ark()["kort"]]
    assert typer == sorted(typer, key=["post", "slaegtstekst", "samlet", "aegtefaelle"].index)
    assert [k["persona_key"] for k in ark()["kort"]][:1] == [P + "I-1"]   # identitetskortene er de første


def test_kortene_viser_bogens_fulde_tekst_med_passagen_fremhaevet():
    a = ark()
    for k in a["kort"]:
        for t in k["tekster"]:
            assert "".join(s[0] for s in t["dele"]).strip(), k["id"]
    k, = [k for k in a["kort"] if k["persona_key"] == GYDA]
    assert "".join(s[0] for s in k["tekster"][0]["dele"]) == TEKSTER["II-7"]
    assert "".join(s[0] for s in k["tekster"][0]["dele"] if "passage" in s[1]).startswith("Gift 1. gang")
    assert "Gyda Fiktivsdatter" in [s[0] for s in k["tekster"][0]["dele"] if "navn" in s[1]]


def test_intet_svar_er_forvalgt_og_ved_ikke_er_altid_muligt():
    a = ark()
    for q in spm(a):
        assert q["valg"][-1]["valg"] == ka.VED_IKKE
        assert all(v["konsekvens"].endswith(".") for v in q["valg"])
        assert "forvalgt" not in json.dumps(q) and "svar" not in q
    assert "checked = true" not in ka.ark_html(a)


def test_kandidat_der_ikke_er_registreret_som_afdoed_vises_kun_med_nummer():
    k = kilder()
    k["visning"]["personer"]["72"] = {"vises": False, "navn": "Må Ikke Vises", "foedt": "1999"}   # også hvis udtrækket skulle give mere
    a = ark(k)
    q, = spm(a, "identitet", persona_key=P + "I-1")
    c = next(c for c in q["kandidater"] if c["person_id"] == 72)
    assert set(c) == {"person_id", "vises", "tekst"} and c["tekst"] == ka.KAN_VAERE_NULEVENDE
    tekst = ka.ark_html(a)
    assert "Må Ikke Vises" not in tekst and "1999" not in tekst
    v = next(v for v in q["valg"] if v["valg"] == "kort_samme:72")
    assert v["spaerret"]   # kæden ville stoppe med KAEDE_MAALPERSON_IKKE_AFDOED


def test_skjult_kandidat_kan_ikke_vaelges():
    """Serveren binder kun til en person, læserne kan se, i begge led (IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG, IMPORT_REGEL_ORIGIN_INVALID). Vendt 23/12: arket lod
    før en hovedpost vælge en skjult person."""
    k = kilder()
    k["visning"]["personer"]["73"]["skjult"] = k["visning"]["personer"]["71"]["skjult"] = True
    a = ark(k)
    v = {x["valg"]: x for q in spm(a, "identitet") for x in q["valg"] if x["valg"].startswith("kort_samme")}
    for nr in ("71", "73"):
        assert all(x in v["kort_samme:" + nr]["spaerret"] for x in ("skjult for læserne", "synlig i Redaktionen", "Opret ikke personen")), nr
    for m in (MARINE, P + "I-1"):
        assert spm(a, "identitet", persona_key=m)[0]["binding_sha256"] != spm(ark(), "identitet", persona_key=m)[0]["binding_sha256"]
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_UGYLDIGT"):
        _pakke(a, svarfil(a, {_id(a, "identitet", persona_key=P + "I-1"): "kort_samme:71"}), aktuelt=a, delvist=True)


def test_kortet_siger_hvilke_forbindelser_der_skal_laves_i_redaktionen():
    """Reviewets fund 1: samme person på en hovedpost udelader familien; kortet nævner børn, forældre og ægteskaber ved navn og post."""
    q, = spm(ark(), "identitet", persona_key=P + "I-1")
    assert q["forbindelser"] == ["Barn: Bodil Prøvesdatter (post I-2)", "Ægteskab med Marine Eksempelsdatter"]
    k = kilder()
    k["par"].append(_par("I-1", "II-7"))
    q2, = spm(ark(k), "identitet", persona_key=P + "I-1")
    assert "Forælder: Folmer Prøvesen (post II-7)" in q2["forbindelser"] and q2["binding_sha256"] != q["binding_sha256"]
    foer = kilder()   # i prod findes ægtefællernes navne først efter hovedgodkendelsen: antallet vises, og svaret kan stadig genbruges
    foer.update(gate_b=None, tillaeg=None)
    q3, = spm(ark(foer), "identitet", persona_key=P + "I-1")
    assert "1 ægteskab" in q3["forbindelser"] and q3["binding_sha256"] == q["binding_sha256"]
    assert spm(ark(), "identitet", persona_key=P + "I-3")[0]["forbindelser"] == []   # ingen kandidat: intet at vælge


def test_proeven_forudser_de_forbindelser_importen_udelader():
    k, a = kilder(), ark()
    opgaver = []
    pakke, _ = _pakke(a, svarfil(a, {**alle(a), _id(a, "identitet", persona_key=P + "I-1"): "kort_samme:71", _id(a, "identitet", persona_key=MARINE): "kort_samme:73"},
                                           GRP(a)), aktuelt=a)
    assert ka.proev(k, pakke, opgaver) == []
    assert opgaver == [{"art": "foraelder_mangler", "barn": "I-2", "foraelder": "I-1", "findes": ["I-1"]}, {"art": "aegteskab_mangler", "post": "I-1", "antal": 1}]


def test_aegteskab_med_en_post_der_findes_i_forvejen_staar_paa_kortet_og_som_opgave():
    """Programmet har afgjort, at II-8's ægtefælle Tove er posten I-5. Er I-5 »samme person« som en i databasen, laver importen ikke det ægteskab: det skal
    stå på I-5's kort og som en opgave, ikke kun forsvinde."""
    k = kilder_klynger()
    gl, = [x for x in k["gate_a"]["klynger"] if x["medlemmer"] == [P + "I-5"]]
    k["gate_a"]["klynger"][k["gate_a"]["klynger"].index(gl)] = _kl([P + "I-5"], "kort", prod=((71, 0.8),), aarsag=["prod_kandidat"])
    a = ark(k)
    q, = spm(a, "identitet", persona_key=P + "I-5")
    assert "Ægteskab med Ingeborg Prøvesdatter (post II-8)" in q["forbindelser"] and any("Rikke" in x for x in q["forbindelser"])
    valg = {**alle_gyldige(a), **_valg(a, **{"I-5": "kort_samme:71", TOVE: "klynge", RIKKE: "opret_ikke"})}
    assert ka.udled(a, valg, GRP(a))["tilstand"][_id(a, "identitet", persona_key=TOVE)] == ["overfloedig", "post_optaget"]
    opgaver = []
    pakke, _ = _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=a)
    assert ka.proev(k, pakke, opgaver) == []
    assert [x for x in opgaver if x["art"] == "aegteskab_mangler"] == [{"art": "aegteskab_mangler", "post": "I-5", "antal": 2}]
    # er hovedpersonen II-8 selv taget ud, er ægteskabet ikke en opgave; er ægtefællens post oprettet af importen, bliver det lavet
    for svar, antal in (({"I-5": "kort_samme:71", RIKKE: "opret_ikke", "d:II-8": "nej"}, 1), ({"I-5": "ny_person", RIKKE: "opret_ikke"}, 0)):
        valg = {**alle_gyldige(a), **_valg(a, **svar)}
        opgaver = []
        pakke, _ = _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=a)
        ka.proev(k, pakke, opgaver)
        assert sum(x["antal"] for x in opgaver if x["art"] == "aegteskab_mangler") == antal, svar


def test_boern_fra_forskellige_steder_i_teksten_opdages_af_proeven():
    k = kilder()
    andet = _par("I-3", "I-1")
    andet["vaerdi"]["klausuler"][0]["char_from"] = 5
    k["par"].append(andet)
    a = ark(k)
    pakke, _ = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    with pytest.raises(rc.KaedeFejl, match="KAEDE_FAMILIE_UENS_KLAUSULER"):
        ka.proev(k, pakke)


def test_kilder_uden_par_afvises():
    k = kilder()
    del k["par"]
    with pytest.raises(ka.ArkFejl, match="ARK_KILDER_UGYLDIGE"):
        ark(k)


def test_svarenes_tekst_lover_ikke_mere_end_importen_goer():
    """Reviewets fund 3: importen skriver intet på en person, der findes i forvejen, og kun oprettelsespostens oplysninger kommer på siden."""
    tekst = json.dumps([[v["tekst"], v["konsekvens"]] for q in spm(ark()) for v in q["valg"]], ensure_ascii=False)
    assert "lægges på" not in tekst and "føjes intet til siden" in tekst


def test_visningen_laeser_kun_og_maskerer_selv():
    sql = re.sub(r"--.*", "", ka.VISNING_SQL.read_text(encoding="utf-8"))
    assert "BEGIN READ ONLY;" in sql and sql.rstrip().endswith("ROLLBACK;")
    # hver læsning af person går gennem den ene maskerede mængde
    assert re.findall(r"public\.person\b[^)]*", sql) == ["public.person p WHERE p.levende = false"]


def test_ukendt_person_maskeres():
    k = kilder()
    del k["visning"]["personer"]["71"]
    q, = spm(ark(k), "identitet", persona_key=P + "I-1")
    assert not any(c["vises"] for c in q["kandidater"])


def test_doedskort_forklarer_at_afdoed_goer_synlig():
    q, = spm(ark(), "doedsgrundlag", record_key="I-2")
    # »også uden login« gælder i dag; formuleringen følger person_offentlig (og ti-års-reglen, #909) og er ikke et løfte om fremtidens adgang (beslutning 22/12)
    assert "synlig for læserne" in q["valg"][0]["konsekvens"] and "uden login" in q["valg"][0]["konsekvens"] and "seneste ti år" in q["valg"][0]["konsekvens"] and q["valg"][0]["valg"] == "afdoed"


def test_kort_uden_bogens_tekst_stilles_ikke():
    k = kilder()
    k["tillaeg"]["aegtefaeller"][1]["vielser"][0]["klausul"] = None
    with pytest.raises(ka.ArkFejl, match="MANIFEST_KLAUSULTEKST_MANGLER|ARK_TEKST_MANGLER"):
        ark(k)


def test_et_kort_arket_ikke_kender_stopper():
    k = kilder()
    k["godkendelse"]["kort"] = [{"art": "ny_art", "noegle": {"record_key": "I-1", "klasse": "ny"}}]
    with pytest.raises(ka.ArkFejl, match="ARK_KORT_UKENDT"):
        ark(k)


# --- afhængigheder --------------------------------------------------------------------------------------------------------

def udled(a, **svar):
    return ka.udled(a, svar, [])


def _id(a, art, **n):
    return spm(a, art, **n)[0]["id"]


def test_opret_ikke_goer_de_afhaengige_kort_overfloedige():
    a = ark()
    u = udled(a, **{_id(a, "identitet", persona_key=P + "I-1"): "opret_ikke"})
    for q in (*spm(a, "identitet", persona_key=MARINE), *spm(a, "doedsgrundlag", persona_key=MARINE)):
        assert u["tilstand"][q["id"]][0] == "overfloedig"
    u = udled(a, **{_id(a, "identitet", persona_key=P + "I-3"): ka.VED_IKKE})
    assert u["tilstand"][_id(a, "doedsgrundlag", record_key="I-3")][0] == "overfloedig"


def test_nej_paa_doedskort_tager_personen_ud():
    a = ark()
    u = udled(a, **{_id(a, "doedsgrundlag", record_key="II-7"): "nej"})
    assert u["tilstand"][_id(a, "doedsgrundlag", persona_key=GYDA)][0] == "overfloedig"
    assert P + "II-7" in u["ude"]
    u = udled(a, **{_id(a, "doedsgrundlag", record_key="II-8"): "nej"})
    assert u["tilstand"][_id(a, "navnepar", record_key="II-8:I-6")][0] == "overfloedig"


def test_samme_person_paa_hovedposten_spaerrer_ny_aegtefaelle():
    a = ark()
    marine = _id(a, "identitet", persona_key=MARINE)
    svar = {_id(a, "identitet", persona_key=P + "I-1"): "kort_samme:71", marine: "ny_person"}
    assert udled(a, **svar)["tilstand"][marine][0] == "umulig"
    assert udled(a, **svar)["spaerret"][marine] == {"ny_person": "hovedperson_findes"}
    assert udled(a, **{**svar, marine: "kort_samme:73"})["tilstand"][marine][0] == "besvaret"


def test_slaegtstekst_uden_person_goer_dens_aegteskabsmarkoer_overfloedig():
    a = ark()
    u = udled(a, **{_id(a, "hovedpost", record_key="slaegt-tekst:proevesen"): "ikke_oprettet"})
    assert u["tilstand"][_id(a, "klausul", record_key="source-evidence:slaegt-tekst:proevesen")][0] == "overfloedig"


def test_delt_tekst_kraever_bekraeftelse_ved_ja_til_begge():
    a = ark()
    g, = a["grupper"]
    assert sorted(g["personer"]) == sorted([GYDA, HYLLE])
    ja = {_id(a, "doedsgrundlag", persona_key=p): "afdoed" for p in (GYDA, HYLLE)}
    assert ka.udled(a, ja, [])["mangler_bekraeftelse"] == [g["id"]]
    assert ka.udled(a, ja, [g["id"]])["mangler_bekraeftelse"] == []
    assert ka.udled(a, {**ja, _id(a, "doedsgrundlag", persona_key=HYLLE): "nej"}, [])["mangler_bekraeftelse"] == []


def test_bogens_eller_kan_besvares_uden_at_sige_at_personen_lever():
    a = ark()
    d = {p: spm(a, "doedsgrundlag", persona_key=p)[0] for p in (GYDA, HYLLE, MARINE)}
    assert [kg.OPRET_IKKE in [v["valg"] for v in d[p]["valg"]] for p in (GYDA, HYLLE, MARINE)] == [True, True, False]
    valg = {**alle(a), d[HYLLE]["id"]: kg.OPRET_IKKE}
    pakke, _ = _pakke(a, svarfil(a, valg), aktuelt=a)   # ingen bekræftelse: kun den ene oprettes
    assert [(x["noegle"]["klasse"], x["valg"]) for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") == HYLLE] == [("identity_rule", kg.OPRET_IKKE)]
    assert ka.proev(kilder(), pakke) == []


# --- svar -> pakke ----------------------------------------------------------------------------------------------------------

def test_fuldt_ark_giver_en_pakke_kaeden_tager_uden_aabne_kort():
    k, a = kilder(), ark()
    pakke, o = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    ap.validate_package(pakke)
    assert ka.proev(k, pakke) == []
    assert o["genbrugt"] == len(pakke["afgoerelser"]) - o["afledt"] and o["stilles_igen"] == {}
    assert all(x["begrundelse"].startswith("projektejerens svar") and ka.ark_sha256(a) in x["begrundelse"] for x in pakke["afgoerelser"])
    assert "måling" not in json.dumps(pakke, ensure_ascii=False)


@pytest.mark.parametrize("fixtur", FIXTURER)
def test_tilfaeldige_svar_giver_altid_en_pakke_kaeden_tager(fixtur):
    """Ethvert sæt svar, arket regner for færdigt, skal kunne bygges af kædens egne funktioner; ellers opdages fejlen først i importen. Er noget
    ubesvaret (»ved ikke« uden for personerne), står netop det tilbage i kæden."""
    k = FIXTURER[fixtur]()
    a = ark(k)
    hele = {"faerdig": 0, "ved_ikke": 0, "modsiges": 0}
    for seed in range(1500):
        r = random.Random(seed)
        # klynge-svar vejer tungere: med lige vægt er næsten alle tilfældige sæt modstridende, og reglerne ville ikke blive prøvet
        valg = {q["id"]: r.choice([x for v in q["valg"] if not v.get("spaerret") for x in [v["valg"]] * (4 if v["valg"].startswith("klynge") else 2 if v["valg"] == "afdoed" else 1)])
                for q in spm(a)}
        u = ka.udled(a, valg, GRP(a))
        if u["konflikter"] or any(t == "umulig" for t, _ in u["tilstand"].values()):
            with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MODSIGES"):
                _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=a)
            hele["modsiges"] += 1
            continue
        pakke, o = _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=a)
        aabne = ka.proev(k, pakke)
        assert bool(aabne) == bool(o["stilles_igen"].get("ved_ikke")), (seed, aabne, o)
        hele["ved_ikke" if aabne else "faerdig"] += 1
    assert min(hele.values()) >= 20, hele


def _valg(a, **svar):
    """{persona eller post: valg} -> {id: valg}; identitet slås op på persona, dødskort på `d:<post eller persona>`."""
    ud = {}
    for n, v in svar.items():
        if n.startswith("d:"):
            m = n[2:]
            ud[(spm(a, "doedsgrundlag", record_key=m) or spm(a, "doedsgrundlag", persona_key=m))[0]["id"]] = v
        else:
            ud[_id(a, "identitet", persona_key=n if "#" in n else P + n)] = v
    return ud


def _konflikter(a, **svar):
    return [g for g, _ in udled(a, **_valg(a, **svar))["konflikter"]]


def _tving(k, a, grund=None, **svar):
    """Kædens svar på et sæt svar, arket selv ville afvise: hvert svar bliver til en afgørelse uden arkets regler (`grund`: svar, arket godt må se)."""
    pakke, _ = _pakke(a, svarfil(a, {**alle_gyldige(a), **_valg(a, **(grund or {}))}, GRP(a)), aktuelt=a)
    q = {q["id"]: q for q in spm(a)}
    for i, v in _valg(a, **svar).items():
        pakke["afgoerelser"] = [x for x in pakke["afgoerelser"] if x["noegle"] != q[i]["noegle"]]
        pakke["afgoerelser"].append({"noegle": q[i]["noegle"], "art": kg.KORT_ART, "valg": v, "input_sha256": q[i]["input_sha256"], "profile_id": PROFILER[0]["profile_id"],
                                     "begrundelse": "prøve"})
    return ka.proev(k, pakke)


def alle_gyldige(a):
    """Et fuldt sæt svar uden modstrid: ingen er den samme, og alle er døde."""
    def valg(q):
        mulige = [v["valg"] for v in q["valg"] if not v.get("spaerret")]
        return next(x for x in ("ny_person", "klynge", "afdoed", *mulige) if x in mulige)
    return {q["id"]: valg(q) for q in spm(a)}


def test_blandede_svar_i_en_gruppe_er_en_modstrid():
    """Reviewets fund 8. Gruppen: I-4 (plads i stamtavlen), LOES (uden nummer), III-9 (plads i stamtavlen)."""
    k = kilder_klynger()
    a = ark(k)
    assert _konflikter(a, **{"I-4": "klynge", LOES: "ny_person", "III-9": "ny_person"}) == ["klynge_alene"]
    assert _konflikter(a, **{"I-4": "klynge", LOES: "klynge", "III-9": "opret_ikke"}) == []
    assert _konflikter(a, **{"I-4": "ny_person", LOES: "klynge", "III-9": "klynge"}) == ["klynge_uden_post"]   # to med plads er stadig med
    assert _konflikter(a, **{"I-4": "opret_ikke", LOES: "klynge", "III-9": "klynge"}) == []
    assert _konflikter(a, **{"I-4": "klynge"}) == []   # de andre er ikke besvaret endnu
    for svar in ({"I-4": "ny_person", LOES: "klynge", "III-9": "klynge"}, {"I-4": "opret_ikke", LOES: "klynge", "III-9": "opret_ikke"}):
        with pytest.raises(bim.ManifestFejl, match="MANIFEST_OPRETTELSESPOST_MANGLER"):
            _tving(k, a, **svar)


def test_nej_paa_doedskortet_tager_posten_ud_af_gruppen():
    k = kilder_klynger()
    a = ark(k)
    # gruppen, redaktøren har svaret på: LOES er kun med, så længe I-4 er det
    assert _konflikter(a, **{"I-4": "opret_ikke", LOES: "klynge", "III-9": "opret_ikke"}) == ["klynge_alene"]
    # gruppen, programmet selv har dannet (III-10 har pladsen, III-11 og III-12 ikke)
    for svar, ventet in (({"d:III-10": "nej", "d:III-11": "afdoed", "d:III-12": "afdoed", "III-11": "klynge", "III-12": "klynge"}, ["klynge_uden_post"]),
                         ({"d:III-10": "nej", "d:III-11": "afdoed", "d:III-12": "afdoed", "III-11": "klynge", "III-12": "opret_ikke"}, []),
                         ({"d:III-10": "nej", "d:III-11": "nej", "d:III-12": "afdoed", "III-12": "klynge"}, []),
                         ({"d:III-10": "afdoed", "d:III-11": "nej", "d:III-12": "afdoed"}, [])):
        assert _konflikter(a, **svar) == ventet, svar
    u = udled(a, **_valg(a, **{"d:III-10": "afdoed"}))
    assert u["tilstand"][_id(a, "identitet", persona_key=P + "III-11")] == ["overfloedig", "gruppen_holder"]


def test_slaegtskort_til_en_post_i_gruppen_er_overfloedigt():
    a = ark(kilder_klynger())
    u = udled(a, **_valg(a, **{"I-4": "klynge", LOES: "klynge", "III-9": "opret_ikke"}))
    assert u["tilstand"][_id(a, "slaegt", record_key=LOES)] == ["overfloedig", "i_gruppen"]


def test_to_aegtefaeller_som_samme_post_er_en_modstrid():
    """Gyda og Hylleborg er begge nævnt som gift med II-7; de kan ikke begge være posten III-13."""
    k = kilder_klynger()
    a = ark(k)
    begge = {GYDA: f"klynge:{P}III-13", HYLLE: f"klynge:{P}III-13"}
    assert _konflikter(a, **begge) == ["samme_par"]
    assert _konflikter(a, **{**begge, HYLLE: "ny_person"}) == []
    assert _tving(k, a, **begge)[0]["art"] == "identitet"


def test_samme_aegteskab_i_begge_aegtefaellers_poster_er_en_modstrid():
    """I-5 er gift med II-8 (Rikke er II-8), og II-8's egen post nævner I-5 (Tove er I-5, afgjort af programmet): det er ét ægteskab."""
    k = kilder_klynger()
    a = ark(k)
    assert _konflikter(a, **{RIKKE: f"klynge:{P}II-8", TOVE: "klynge"}) == ["samme_par"]
    assert _konflikter(a, **{RIKKE: f"klynge:{P}II-8", TOVE: "opret_ikke"}) == []
    assert _konflikter(a, **{RIKKE: "ny_person", TOVE: "klynge"}) == []
    kort = _tving(k, a, **{RIKKE: f"klynge:{P}II-8", TOVE: "klynge", "d:" + TOVE: "afdoed"})
    assert {x["noegle"]["persona_key"] for x in kort} == {RIKKE, TOVE} and "samme par" in kort[0]["grund"]


@pytest.mark.parametrize("svar, konflikt, kode", [
    ({"I-4": "klynge", LOES: "klynge", "III-9": "klynge"}, None, None),   # to med plads: reglen om gruppen kommer først
    ({"I-4": "opret_ikke", LOES: "klynge", "III-9": "klynge"}, "barn_er_foraelder", "KAEDE_FAMILIE_SAMME_PERSON"),
    ({"I-4": "ny_person", LOES: "ny_person", "III-9": "ny_person", "I-1": "ny_person", "I-3": "ny_person", "d:I-3": "afdoed", "d:I-2": "afdoed"}, "barn_to_gange", "KAEDE_FAMILIE_TO_FORAELDRE"),
    ({"I-1": "kort_samme:71", "I-3": "ny_person", "d:I-3": "afdoed", "d:I-2": "afdoed"}, None, None),   # kun det ene led bliver skrevet
    ({"I-1": "ny_person", "I-3": "opret_ikke"}, None, None),
    ({GYDA: f"klynge:{P}III-13", "I-3": "opret_ikke", "II-7": "ny_person"}, "barn_som_aegtefaelle", "KAEDE_FAMILIE_SAMME_PERSON"),
])
def test_umulige_familier_er_en_modstrid_i_arket_og_et_stop_i_kaeden(svar, konflikt, kode):
    """Serveren afviser dem først i S8 (FAMILY_CREATE_BARN_KONFLIKT, FAMILY_MARRIAGE_AFVIGER), når godkendelserne er låst."""
    k = kilder_familie()
    a = ark(k)
    fundet = [g for g in _konflikter(a, **svar) if g.startswith("barn_")]
    assert fundet == ([konflikt] if konflikt else [])
    if kode:
        with pytest.raises(rc.KaedeFejl, match=kode):
            _tving(k, a, {"I-3": "opret_ikke"}, **svar)


def test_to_poster_bundet_til_samme_person_skal_bekraeftes():
    """To af bogens poster kan godt være den samme person i databasen, men det skal være et valg: ellers er det en tastefejl, ingen opdager."""
    a = ark(kilder_familie())
    g, = [g for g in a["grupper"] if g["art"] == "samme_person" and set(g["personer"]) == {P + "I-1", P + "I-3"}]
    assert g["person_id"] == 71 and g["navne"] == ["Asger Prøvesen (post I-1)", "uden navn (post I-3)"]
    assert all(g["id"] in k["deler"] for k in a["kort"] if k["persona_key"] in g["personer"])
    begge = _valg(a, **{"I-1": "kort_samme:71", "I-3": "kort_samme:71"})
    assert ka.udled(a, begge, [])["mangler_bekraeftelse"] == [g["id"]] and ka.udled(a, begge, [g["id"]])["mangler_bekraeftelse"] == []
    assert ka.udled(a, begge, [])["konflikter"] == []
    for andet in ({"I-3": "ny_person"}, {"I-3": "kort_samme:71", "d:I-3": "nej"}):   # kun den ene bliver bundet
        assert ka.udled(a, {**begge, **_valg(a, **andet)}, [])["mangler_bekraeftelse"] == []
    valg = {**alle_gyldige(a), **begge, **_valg(a, **{MARINE: "kort_samme:73"})}
    with pytest.raises(ka.ArkFejl, match="ARK_BEKRAEFTELSE_MANGLER"):
        _pakke(a, svarfil(a, valg, [x["id"] for x in a["grupper"] if x is not g]), aktuelt=a)
    assert _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=a)


def test_foraelder_og_barn_bundet_til_samme_person_er_en_modstrid():
    """II-7 er barn af I-4, og person 73 er kandidat for dem begge: det kan ikke bekræftes, kun rettes."""
    k = kilder_familie()
    a = ark(k)
    assert not [g for g in a["grupper"] if set(g["personer"]) == {P + "I-4", P + "II-7"}]
    svar = {"I-4": "kort_samme:73", "II-7": "kort_samme:73", "I-3": "opret_ikke"}
    assert _konflikter(a, **svar) == ["barn_er_foraelder"]
    with pytest.raises(rc.KaedeFejl, match="KAEDE_FAMILIE_SAMME_PERSON"):
        _tving(k, a, {"I-3": "opret_ikke"}, **{x: svar[x] for x in ("I-4", "II-7")})


def test_bekraeftelsen_af_to_poster_gaelder_kun_de_kort_der_blev_laest():
    k = kilder_familie()
    foer = {g["id"] for g in ark(k)["grupper"] if g["art"] == "samme_person"}
    k["visning"]["personer"]["71"]["doed"] = "1415"
    assert foer - {g["id"] for g in ark(k)["grupper"] if g["art"] == "samme_person"}


def test_umulig_familie_uden_kort_siges_naar_arket_bygges():
    """Afgør programmet selv alle tre, kan intet svar løse det: parret skal rettes i krydstjekket."""
    k = kilder_klynger()
    k["par"] += [_par("III-13", "I-5"), _par("III-13", "I-6")]
    for d in k["godkendelse"]["doedsgrundlag"]:
        if d["noegle"]["record_key"] == "I-5":
            d.update(grundlag=_dg(P + "I-5", (1440,)), tekster=[])
    with pytest.raises(ka.ArkFejl, match="ARK_FAMILIE_UMULIG"):
        ark(k)


def test_en_post_der_ikke_oprettes_kan_ikke_vaere_aegtefaellen():
    a = ark(kilder_klynger())
    rikke = _id(a, "identitet", persona_key=RIKKE)
    u = udled(a, **_valg(a, **{RIKKE: f"klynge:{P}II-8", "d:II-8": "nej"}))
    assert u["tilstand"][rikke][0] == "umulig" and u["spaerret"][rikke] == {f"klynge:{P}II-8": "post_optaget"}


def test_gruppe_uden_en_post_med_plads_kan_ikke_samles():
    k = kilder_klynger()
    k["godkendelse"]["stamtavle_personas"] = [m for m in k["godkendelse"]["stamtavle_personas"] if m not in (P + "I-4", P + "III-9")]
    v, = [v for v in spm(ark(k), "identitet", persona_key=P + "I-4")[0]["valg"] if v["valg"] == "klynge"]
    assert "plads i stamtavlen" in v["spaerret"]
    k = kilder_klynger()
    k["godkendelse"]["stamtavle_personas"].remove(P + "III-10")   # programmets egen gruppe: intet kort kan løse det
    with pytest.raises(ka.ArkFejl, match="ARK_KLYNGE_UDEN_OPRETTELSESPOST"):
        ark(k)


def test_aegtefaelle_med_titel_kan_ikke_oprettes_men_faar_sit_spoergsmaal():
    """Kæden opretter ingen ægtefælle med en titel i navnet; ellers kom kortet først efter hovedgodkendelsen, uden at arket havde vist det."""
    k = kilder()
    next(x for x in k["tillaeg"]["aegtefaeller"] if x["persona_key"] == GYDA)["navn"] = "Grevinde Gyda Fiktivsdatter"
    a = ark(k)
    q, = spm(a, "identitet", persona_key=GYDA)
    assert [v["valg"] for v in q["valg"]] == [kg.OPRET_IKKE, ka.VED_IKKE] and "titel" in q["hjaelp"][0]
    pakke, _ = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    assert ka.proev(k, pakke) == []


@pytest.mark.parametrize("navn", ["", "  ", "\u00a0"])
def test_aegtefaelle_uden_navn_kan_ikke_oprettes(navn):
    """S6 kan ikke oprette en person uden navn (SPOUSE_CREATE_NAVN_MANGLER); da var tillægget låst."""
    k = kilder()
    next(x for x in k["tillaeg"]["aegtefaeller"] if x["persona_key"] == GYDA)["navn"] = navn
    a = ark(k)
    q, = spm(a, "identitet", persona_key=GYDA)
    assert [v["valg"] for v in q["valg"]] == [kg.OPRET_IKKE, ka.VED_IKKE] and "uden navn" in q["hjaelp"][0]
    pakke, _ = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    assert ka.proev(k, pakke) == []
    next(x for x in k["tillaeg"]["aegtefaeller"] if x["persona_key"] == MARINE)["navn"] = navn   # hendes kort har en kandidat: kun »opret« er spærret
    q, = spm(ark(k), "identitet", persona_key=MARINE)
    assert "uden navn" in {v["valg"]: v.get("spaerret") or "" for v in q["valg"]}["ny_person"] and not next(v for v in q["valg"] if v["valg"] == "kort_samme:73").get("spaerret")


def test_aegtefaelle_uden_kort_udelades_naar_hovedpersonen_findes_i_forvejen():
    """Er hun afgjort af programmet og af dødsreglen, har hun intet kort; hovedpostens svar tager hende med ud, ellers stod kæden med et åbent kort."""
    k = kilder()
    next(x for x in k["tillaeg"]["aegtefaeller"] if x["persona_key"] == MARINE)["doedsgrundlag"] = _dg(MARINE, (1391,))
    k["gate_b"]["klynger"][0] = _kl([MARINE], "ny_person")
    a = ark(k)
    assert not [x for x in a["kort"] if x["persona_key"] == MARINE]
    valg = {**alle(a), _id(a, "identitet", persona_key=P + "I-1"): "kort_samme:71"}
    pakke, o = _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=a)
    assert ka.proev(k, pakke) == [] and o["afledt"] == 1


def test_spaerret_valg_afvises():
    a = ark()
    q = _id(a, "identitet", persona_key=P + "I-1")
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_UGYLDIGT"):
        _pakke(a, svarfil(a, {**alle(a), q: "kort_samme:72"}, GRP(a)), aktuelt=a)


@pytest.mark.parametrize("aendring, kode", [
    (lambda s: s.update(ark_sha256=H("et andet ark")), "ARK_HASH_AFVIGER"),
    (lambda s: s.update(ekstra=1), "ARK_SVAR_UGYLDIGT"),
    (lambda s: s["svar"].update(findes_ikke=next(iter(s["svar"].values()))), "ARK_SVAR_UGYLDIGT"),
    (lambda s: next(iter(s["svar"].values())).update(valg="sludder"), "ARK_SVAR_UGYLDIGT"),
    (lambda s: next(iter(s["svar"].values())).update(binding=H("en anden")), "ARK_SVAR_UGYLDIGT"),
    (lambda s: next(iter(s["svar"].values())).update(tid="i går"), "ARK_SVAR_UGYLDIGT"),
    (lambda s: s.update(opdigtet=True), "ARK_SVAR_UGYLDIGT"),
    (lambda s: s["svar"].pop(next(iter(s["svar"]))), "ARK_SVAR_MANGLER"),
    (lambda s: s.update(bekraeftelser={}), "ARK_BEKRAEFTELSE_MANGLER"),
    (lambda s: s.update(bekraeftelser={"findes-ikke": {"valg": "ja", "tid": 1, "binding": "findes-ikke"}}), "ARK_SVAR_UGYLDIGT"),
])
def test_indlaesningen_afviser(aendring, kode):
    a = ark()
    s = svarfil(a, alle(a), GRP(a))
    aendring(s)
    with pytest.raises(ka.ArkFejl, match=kode):
        _pakke(a, s, aktuelt=a)


def _forslag(a, godkendt=True, af="en prøveagent", **over):
    """En svarfil, som en anden end projektejeren har skrevet; `godkendt` registrerer hans samlede godkendelse af netop de svar."""
    s = {**svarfil(a, alle(a), GRP(a)), "afsender": {"foreslaaet_af": af, "godkendelse": None}}
    if godkendt:
        s["afsender"]["godkendelse"] = {"af": "projektejeren", "dato": "2031-02-03", "svar_sha256": ka.forslag_sha256(s), **over}
    return s


def test_et_godkendt_forslag_siger_hvem_der_foreslog_og_godkendte():
    a = ark()
    pakke, _ = _pakke(a, _forslag(a), aktuelt=a)
    assert {x["begrundelse"].split("; ")[0] for x in pakke["afgoerelser"]} == {f"foreslået af en prøveagent, samlet godkendt af projektejeren 2031-02-03, i arket {ka.ark_sha256(a)}"}
    uden, _ = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    uden_grund = lambda p: [{**x, "begrundelse": ""} for x in p["afgoerelser"]]  # noqa: E731
    assert uden_grund(pakke) == uden_grund(uden)   # feltet ændrer kun begrundelsen


def test_et_forslag_uden_godkendelse_afvises_undtagen_som_proeve():
    a = ark()
    s = _forslag(a, godkendt=False)
    with pytest.raises(ka.ArkFejl, match=f"ARK_FORSLAG_IKKE_GODKENDT.*{ka.forslag_sha256(s)}"):
        _pakke(a, s, aktuelt=a)
    pakke, _ = _pakke(a, s, aktuelt=a, proeve=True)
    assert pakke["afgoerelser"] and pakke["svarkilde"]["proeve"] is True and all("ikke godkendt" in x["begrundelse"] for x in pakke["afgoerelser"])
    assert not any("projektejerens svar" in x["begrundelse"] for x in pakke["afgoerelser"])


def test_godkendelsen_gaelder_kun_de_svar_den_blev_givet_til():
    a = ark()
    s = _forslag(a)
    s["svar"][next(i for i, x in s["svar"].items() if x["valg"] == "afdoed")]["valg"] = "nej"
    for proeve in (False, True):
        with pytest.raises(ka.ArkFejl, match="ARK_GODKENDELSE_FORAELDET"):
            _pakke(a, s, aktuelt=a, proeve=proeve)


@pytest.mark.parametrize("afsender", [None, "en prøveagent", {}, {"foreslaaet_af": "en prøveagent"}, {"foreslaaet_af": " ", "godkendelse": None}, {"foreslaaet_af": "a\nb", "godkendelse": None},
                                      {"foreslaaet_af": "en prøveagent", "godkendelse": True}, {"foreslaaet_af": "en prøveagent", "godkendelse": {"af": "projektejeren", "dato": "2031-02-03"}},
                                      {"foreslaaet_af": "en prøveagent", "godkendelse": {"af": "projektejeren", "dato": "i går", "svar_sha256": H("x")}}])
def test_en_ugyldig_afsender_afvises(afsender):
    a = ark()
    for proeve in (False, True):
        with pytest.raises(ka.ArkFejl, match="ARK_SVAR_UGYLDIGT"):
            _pakke(a, {**_forslag(a), "afsender": afsender}, aktuelt=a, proeve=proeve)


def test_hvert_svar_baerer_sin_egen_rundes_afsender():
    """Han svarer selv på ét kort efter forslaget: dét er hans eget svar, resten er forslagets."""
    a = ark()
    d = _id(a, "doedsgrundlag", persona_key=GYDA)
    pakke, _ = ka.pakke_af_svar([(a, _forslag(a)), (a, svarfil(a, {d: "afdoed"}, tid=9000))], aktuelt=a)
    hans = [x["noegle"] for x in pakke["afgoerelser"] if x["begrundelse"].startswith("projektejerens svar i arket")]
    assert hans == [next(q["noegle"] for q in spm(a) if q["id"] == d)]


def _runde(s, i=None, valg=None):
    """Kun ét svar af runden (nyere end de andre), eller kun dens hak."""
    return {**s, "svar": {i: {**s["svar"][i], "valg": valg, "tid": 9000}} if i else {}, "bekraeftelser": {} if i else s["bekraeftelser"]}


def _stopper_kaeden(pakke):
    """Kæden tager kun pakken på en lokal kopi, også når begrundelserne intet siger."""
    stum = {**pakke, "afgoerelser": [{**x, "begrundelse": "projektejerens svar"} for x in pakke["afgoerelser"]]}
    stum = rc.forsegl_svarpakke({k: v for k, v in stum.items() if k != rc.SVARKILDE}, proeve=pakke[rc.SVARKILDE]["proeve"], svarfiler=pakke[rc.SVARKILDE]["svarfiler"])
    for p in (pakke, stum):
        rc.tjek_svarpakke(p, True)
        with pytest.raises(rc.KaedeFejl, match="KAEDE_FORSLAG_IKKE_GODKENDT"):
            rc.tjek_svarpakke(p, False)


@pytest.mark.parametrize("foerst", ["ejer", "forslag"])
@pytest.mark.parametrize("hvad", ["ens_svar", "kun_hak", "nej_paa_doedskort"])
def test_en_runde_uden_godkendelse_goer_hele_pakken_til_en_proeve(foerst, hvad):
    """Sikkerhedstjek af 9c963890: ens svar fik den første rundes begrundelse, et hak satte intet spor, og en afledt afgørelse nævnte kun ejeren."""
    a = ark()
    d = _id(a, "doedsgrundlag", persona_key=HYLLE)
    ejer, forslag = svarfil(a, alle(a), GRP(a)), _forslag(a, godkendt=False)
    if hvad == "kun_hak":
        ejer, forslag = {**ejer, "bekraeftelser": {}}, _runde(forslag)
    elif hvad == "nej_paa_doedskort":
        forslag = _runde(forslag, d, "nej")
    runder = [(a, f) for f in ((ejer, forslag) if foerst == "ejer" else (forslag, ejer))]
    with pytest.raises(ka.ArkFejl, match="ARK_FORSLAG_IKKE_GODKENDT"):
        ka.pakke_af_svar(runder, aktuelt=a)
    pakke, o = ka.pakke_af_svar(runder, aktuelt=a, proeve=True)
    assert pakke["svarkilde"]["proeve"] is True and o["proeve"] is True and len(pakke["svarkilde"]["svarfiler"]) == 2
    _stopper_kaeden(pakke)
    if hvad == "ens_svar":
        assert all("projektejerens svar" in x["begrundelse"] and "ikke godkendt" in x["begrundelse"] for x in pakke["afgoerelser"])
    if hvad == "nej_paa_doedskort":
        om_hende = [x for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") == HYLLE]   # dødskortet og det afledte »opret ikke«
        assert len(om_hende) == 2 and all("ikke godkendt" in x["begrundelse"] for x in om_hende)


def test_en_identitet_aendret_af_et_foreslaaet_doedskort_siger_det():
    """Han svarede »ny person«; forslagets »nej« på dødskortet gør det til »opret ikke«, og det må ikke stå som hans svar."""
    a = ark()
    pk = P + "I-3"
    assert alle(a)[_id(a, "identitet", persona_key=pk)] == "ny_person"
    runder = [(a, svarfil(a, alle(a), GRP(a))), (a, _runde(_forslag(a, godkendt=False), _id(a, "doedsgrundlag", record_key="I-3"), "nej"))]
    pakke, _ = ka.pakke_af_svar(runder, aktuelt=a, proeve=True)
    x = next(x for x in pakke["afgoerelser"] if x["noegle"] == kg.persona_noegle(pk))
    assert x["valg"] == kg.OPRET_IKKE and "ikke godkendt" in x["begrundelse"] and x["begrundelse"].endswith("følger af et andet svar")


def test_hans_eget_nej_i_sin_egen_runde_staar_som_hans_ogsaa_paa_den_afledte_afgoerelse():
    """Forslaget lader dødskortet stå åbent, og han svarer selv på netop det: begge afgørelser om hende er hans, resten er forslaget, og pakken er en prøve."""
    a = ark()
    d = _id(a, "doedsgrundlag", persona_key=HYLLE)
    forslag = _forslag(a, godkendt=False)
    hans = _runde(svarfil(a, alle(a), GRP(a)), d, "opret_ikke")
    del forslag["svar"][d]
    for runder in ([(a, forslag), (a, hans)], [(a, hans), (a, forslag)]):
        pakke, _ = ka.pakke_af_svar(runder, aktuelt=a, proeve=True)
        om_hende = [x for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") == HYLLE]
        assert [(x["valg"], x["begrundelse"]) for x in om_hende] == [(kg.OPRET_IKKE, f"projektejerens svar i arket {hans['ark_sha256']}; følger af et andet svar")]
        assert all("ikke godkendt" in x["begrundelse"] for x in pakke["afgoerelser"] if x not in om_hende)
        _stopper_kaeden(pakke)


def test_pakkens_felt_om_svarenes_kilde_kan_ikke_fjernes_eller_aendres():
    a = ark()
    ejer, _ = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    proeve, _ = _pakke(a, _forslag(a, godkendt=False), aktuelt=a, proeve=True)
    godkendt, _ = _pakke(a, _forslag(a), aktuelt=a)
    for p in (ejer, godkendt):
        assert p["svarkilde"]["proeve"] is False
        rc.tjek_svarpakke(p, False)
    uden = {k: v for k, v in proeve.items() if k != "svarkilde"}
    with pytest.raises(rc.KaedeFejl, match="KAEDE_SVARKILDE_MANGLER"):
        rc.tjek_svarpakke(uden, False)
    rc.tjek_svarpakke({**uden, "afgoerelser": []}, False)   # den tomme pakke, kæden startes med
    for falsk in ({**proeve, "svarkilde": {**proeve["svarkilde"], "proeve": False}}, {**proeve, "svarkilde": ejer["svarkilde"]}, {**proeve, "svarkilde": None},
                  {**ejer, "afgoerelser": ejer["afgoerelser"][1:]}, {**ejer, "svarkilde": {**ejer["svarkilde"], "ekstra": 1}}):
        for lokal in (False, True):
            with pytest.raises(rc.KaedeFejl, match="KAEDE_SVARKILDE_BRUDT"):
                rc.tjek_svarpakke(falsk, lokal)


def test_et_forslag_bliver_ikke_til_hans_egne_svar_i_et_nyt_ark():
    a = ark()
    with pytest.raises(ka.ArkFejl, match="ARK_FORSLAG_IKKE_HANS"):
        ka.tidligere_svar([(a, _forslag(a))])
    assert "if (erForslag(x))" in ka.SKABELON.read_text(encoding="utf-8")   # og arket i browseren tager det heller ikke


def test_delvist_ark_kan_kun_indlaeses_udtrykkeligt():
    a = ark()
    s = svarfil(a, {})
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MANGLER"):
        _pakke(a, s, aktuelt=a)
    pakke, o = _pakke(a, s, aktuelt=a, delvist=True)
    assert pakke["afgoerelser"] == [] and o["ubesvarede"] == len(spm(a))


def test_opdigtet_ark_bliver_aldrig_til_en_pakke():
    a = ark(opdigtet=True)
    assert a["opdigtet"] and "Opdigtede eksempler" in ka.ark_html(a)
    with pytest.raises(ka.ArkFejl, match="ARK_OPDIGTET"):
        _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)


# --- genbrug fra kopi til prod ------------------------------------------------------------------------------------------------

def test_sha_er_uafhaengig_af_import_koersel_og_databaseid():
    """Punkt 1: samme bog, S3-pakke og profil i en anden database giver de samme kort."""
    k = kilder()
    for d in (k, k["godkendelse"], k["tillaeg"]):
        d.update(import_id="99999999-0000-4000-8000-000000000009", koersel=3)
    for p in k["visning"]["personaer"].values():   # personaernes id'er bruges kun til at slå gatens signaler op
        p["id"] += "-prod"
    for g in (k["gate_a"], k["gate_b"]):
        for r in g["registrering"]:
            r["source_persona_id"] += "-prod"
        for kl in g["klynger"]:
            for e in kl["egne_kandidater"]:
                e["person_id"] += 5000
    k["godkendelse"]["s3_manifester"] = [{"batch_id": "x", "manifest_text_sha256": H("x")}]
    k["tillaeg"]["base"]["afgoerelse_sha256"] = H("anden godkendelse")
    a, b = ark(), ark(k)
    assert {(q["id"], q["input_sha256"], q["binding_sha256"]) for q in spm(a)} == {(q["id"], q["input_sha256"], q["binding_sha256"]) for q in spm(b)}
    pakke, o = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=b)
    assert o["stilles_igen"] == {} and ka.proev(k, pakke) == []


def test_aendret_kandidat_stiller_kun_det_kort_igen():
    k = kilder()
    kl = next(x for x in k["gate_a"]["klynger"] if x["medlemmer"] == [P + "I-1"])
    kl["prod_kandidater"].append({"person_id": 74, "score": 0.6})
    kl["kort_hash"] = H("ny kandidat")
    a, b = ark(), ark(k)
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MANGLER: 1 kort er ikke besvaret, heraf 1 fordi kortet er ændret"):   # siden v2 tælles det aktuelle ark
        _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=b)
    pakke, o = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=b, delvist=True)
    assert o["stilles_igen"] == {"aendret": 1} and P + "I-1" not in json.dumps([x["noegle"] for x in pakke["afgoerelser"] if x["noegle"]["klasse"] == "identity_rule"])


@pytest.mark.parametrize("art, noegle, post", [("klausul", {"record_key": "source-evidence:I-5"}, "I-5"), ("slaegt", {"record_key": LOES}, LOES),
                                               ("hovedpost", {"record_key": "slaegt-tekst:proevesen"}, "slaegt-tekst:proevesen")])
def test_aendret_bogtekst_stiller_ogsaa_de_kort_igen_hvis_sha_ikke_binder_teksten(art, noegle, post):
    """Kædens sha for dækning og slægt binder kun nøglen (og slægterne): arkets egen binding fanger, at teksten er en anden end den, der blev vist."""
    k = kilder()
    k["visning"]["poster"][post]["tekster"] = ["En helt anden opdigtet tekst. Gift med NN."]
    a, b = ark(), ark(k)
    qa, qb = spm(a, art, **noegle)[0], spm(b, art, **noegle)[0]
    assert qa["input_sha256"] == qb["input_sha256"] and qa["binding_sha256"] != qb["binding_sha256"]
    _, o = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=b, delvist=True)
    assert o["stilles_igen"]["aendret"] >= 1


def test_kort_der_ikke_findes_i_importen_endnu_holdes_ude_af_pakken():
    """I prod kommer ægtefællernes kort først efter hovedgodkendelsen: deres svar venter i arket, til kortene findes."""
    k = kilder()
    k.update(gate_b=None, tillaeg=None)
    a, b = ark(), ark(k)
    pakke, o = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=b)
    assert o["stilles_igen"] == {"findes_ikke_i_importen": 4} and "#" not in json.dumps([x["noegle"] for x in pakke["afgoerelser"] if "persona_key" in x["noegle"]])
    assert ka.proev(k, pakke) == []


def _andre_baser():
    """Den samme import i en base, hvor noget er anderledes: en ny kandidat, en rettet tekst, en opfyldt dødsregel, og før ægtefællerne findes."""
    kandidat, tekst, regel, foer = (kilder() for _ in range(4))
    kl = next(x for x in kandidat["gate_a"]["klynger"] if x["medlemmer"] == [P + "I-1"])
    kl.update(prod_kandidater=[*kl["prod_kandidater"], {"person_id": 74, "score": 0.6}], kort_hash=H("ny kandidat"))
    i3 = lambda k: next(d for d in k["godkendelse"]["doedsgrundlag"] if d["noegle"]["record_key"] == "I-3")  # noqa: E731
    i3(tekst)["tekster"] = ["3. En datter, en rettet opdigtet tekst."]
    i3(regel).update(grundlag=_dg(P + "I-3", (1390,)), tekster=[])
    foer.update(gate_b=None, tillaeg=None)
    return {"kandidat": kandidat, "tekst": tekst, "regel": regel, "foer": foer}


@pytest.mark.parametrize("base", ["tekst", "regel"])
def test_et_svar_der_ikke_genbruges_virker_heller_ikke_gennem_et_andet(base):
    """»Nej« på et dødskort, der er ændret eller ikke stilles i prod, må ikke tage personen ud: kun de svar, der genbruges, tæller."""
    a, k = ark(), _andre_baser()[base]
    i, d = _id(a, "identitet", persona_key=P + "I-3"), _id(a, "doedsgrundlag", record_key="I-3")
    pakke, _ = _pakke(a, svarfil(a, {**alle(a), i: "ny_person", d: "nej"}, GRP(a)), aktuelt=ark(k), delvist=True)
    assert [x["valg"] for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") == P + "I-3"] == ["ny_person"]
    assert not [x for x in pakke["afgoerelser"] if x["noegle"].get("record_key") == "I-3"]


@pytest.mark.parametrize("base", ["kandidat", "tekst", "regel", "foer"])
def test_tilfaeldige_svar_i_en_anden_base_stiller_kun_de_manglende_kort(base):
    a, k = ark(), _andre_baser()[base]
    b, proevet = ark(k), 0
    for seed in range(150):
        r = random.Random(seed)
        valg = {q["id"]: r.choice([v["valg"] for v in q["valg"] if not v.get("spaerret")]) for q in spm(a)}
        try:
            pakke, _ = _pakke(a, svarfil(a, valg, GRP(a)), aktuelt=b, delvist=True)
        except ka.ArkFejl as fejl:
            assert fejl.kode == "ARK_SVAR_MODSIGES"
            continue
        givet = [x["noegle"] for x in pakke["afgoerelser"]]
        assert not [c for c in ka.proev(k, pakke) if c.get("noegle") in givet], seed
        proevet += 1
    assert proevet > 100


def test_navnenes_raekkefoelge_i_databasen_stiller_ikke_kortet_igen():
    k = kilder()
    k["visning"]["personer"]["71"]["aegtefaeller"] = ["Åse Opdigtet", "Marine Eksempelsdatter", "Ase Opdigtet"]
    b = copy.deepcopy(k)
    b["visning"]["personer"]["71"]["aegtefaeller"].reverse()   # prod sorterer med ICU, en lokal kopi med libc
    assert ka.ark_sha256(ark(k)) == ka.ark_sha256(ark(b))


def test_forkert_profil_afvises():
    k = kilder()
    k["profiler"][0]["profile_sha256"] = H("en anden profil")
    a = ark()
    with pytest.raises(ka.ArkFejl, match="ARK_PROFIL_AFVIGER"):
        _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=ark(k))


# --- flere runder, forudfyldt ark ----------------------------------------------------------------------------------------------

def test_flere_runder_flettes_og_det_nyeste_svar_vinder():
    a = ark()
    i3, d2 = _id(a, "identitet", persona_key=P + "I-3"), _id(a, "doedsgrundlag", record_key="I-2")
    foerste, anden = svarfil(a, {**alle(a), i3: "ny_person"}, GRP(a), tid=1000), svarfil(a, {i3: "opret_ikke"}, tid=2000)
    for runder in ([(a, foerste), (a, anden)], [(a, anden), (a, foerste)]):   # rækkefølgen er ligegyldig
        pakke, o = ka.pakke_af_svar(runder, aktuelt=a)
        assert [x["valg"] for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") == P + "I-3"] == ["opret_ikke"] and o["runder"] == 2
    slettet = svarfil(a, {}, tid=2000)
    slettet["svar"][d2] = {"valg": None, "tid": 2000, "binding": spm(a, "doedsgrundlag", record_key="I-2")[0]["binding_sha256"]}
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MANGLER"):
        ka.pakke_af_svar([(a, foerste), (a, slettet)], aktuelt=a)


def test_et_nyere_svar_paa_et_aendret_kort_slaar_ikke_et_aeldre_der_stadig_passer():
    k = _andre_baser()["tekst"]   # I-3's tekst er en anden i det andet ark
    a, andet = ark(), ark(k)
    d3 = _id(a, "doedsgrundlag", record_key="I-3")
    pakke, o = ka.pakke_af_svar([(a, svarfil(a, alle(a), GRP(a), tid=1)), (andet, svarfil(andet, {d3: "nej"}, tid=9))], aktuelt=a)
    x, = [x for x in pakke["afgoerelser"] if x["noegle"].get("record_key") == "I-3"]
    assert x["valg"] == "afdoed" and ka.ark_sha256(a) in x["begrundelse"] and o["stilles_igen"] == {}


def test_runder_fra_forskellige_ark_samles_til_ingen_aabne_kort():
    """Prod efter målekørslen: runde 1 på det gamle ark, runde 2 på det nye, hvor kun det ændrede kort er besvaret. Begrundelsen peger på det rigtige ark."""
    k = _andre_baser()["kandidat"]
    a, b = ark(), ark(k)
    i1 = _id(a, "identitet", persona_key=P + "I-1")
    pakke, o = ka.pakke_af_svar([(a, svarfil(a, alle(a), GRP(a))), (b, svarfil(b, {i1: "ny_person"}, tid=5000))], aktuelt=b)
    assert ka.proev(k, pakke) == [] and o["ubesvarede"] == 0
    hvor = {x["noegle"].get("persona_key"): x["begrundelse"] for x in pakke["afgoerelser"]}
    assert ka.ark_sha256(b) in hvor[P + "I-1"] and ka.ark_sha256(a) in hvor[P + "I-3"]


def test_modstrid_mellem_to_runder_opdages_i_det_aktuelle_ark():
    k = kilder_klynger()
    a = ark(k)
    begge = svarfil(a, {**alle_gyldige(a), **_valg(a, **{"I-4": "klynge", LOES: "klynge", "III-9": "opret_ikke"})}, GRP(a), tid=1)
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MODSIGES"):
        ka.pakke_af_svar([(a, begge), (a, svarfil(a, _valg(a, **{LOES: "ny_person"}), tid=2))], aktuelt=a)


def test_nyt_identitetskort_lukkes_aldrig_uden_at_vaere_vist():
    """Reviewets fund 9: i prod har I-2 fået en kandidat og dermed et nyt kort. Et »nej« på det gamle dødskort må ikke svare på det."""
    k = kilder()
    kl = next(x for x in k["gate_a"]["klynger"] if x["medlemmer"] == [P + "I-2"])
    kl.update(udfald="kort", prod_kandidater=[{"person_id": 71, "score": 0.6}], aarsag=["prod_kandidat"], kort_hash=H("ny kandidat"))
    a, b = ark(), ark(k)
    s = svarfil(a, {**alle(a), _id(a, "doedsgrundlag", record_key="I-2"): "nej"}, GRP(a))
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MANGLER"):
        _pakke(a, s, aktuelt=b)
    pakke, o = _pakke(a, s, aktuelt=b, delvist=True)
    assert not [x for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") == P + "I-2" or x["noegle"].get("record_key") == "I-2"]
    assert o["stilles_igen"] == {"aendret": 1} and o["ubesvarede"] == 2   # både det nye kort og dødskortet, der nu betyder noget andet


def test_forudfyldt_ark_viser_de_gamle_svar_og_siger_hvad_der_ikke_kom_med():
    a, k = ark(), _andre_baser()["kandidat"]
    klausul = _id(a, "klausul", record_key="source-evidence:I-5")
    k["tidligere"] = ka.tidligere_svar([(a, svarfil(a, {**alle(a), klausul: ka.VED_IKKE}, GRP(a)))])
    b = ark(k)
    i1 = _id(a, "identitet", persona_key=P + "I-1")
    assert b["tidligere"]["aendret"] == [i1] and b["tidligere"]["ved_ikke"] == [klausul] and b["tidligere"]["findes_ikke"] == 0
    assert set(b["tidligere"]["svar"]) == {q["id"] for q in spm(a)} - {i1, klausul} and set(b["tidligere"]["bekraeftelser"]) == set(GRP(a))
    assert ka.ark_sha256(b) != ka.ark_sha256(ark(_andre_baser()["kandidat"]))
    # kun det nye svar hentes; svarfilen fra det forudfyldte ark bærer også de gamle, som projektejeren havde for øje
    svar = {**{i: x["valg"] for i, x in b["tidligere"]["svar"].items()}, i1: "ny_person", klausul: next(v["valg"] for v in spm(b, "klausul", record_key="source-evidence:I-5")[0]["valg"])}
    pakke, _ = ka.pakke_af_svar([(b, svarfil(b, svar, GRP(b)))], aktuelt=b)
    assert ka.proev(k, pakke) == []


def test_et_fjernet_svar_kommer_ikke_igen_fra_en_gammel_fil(tmp_path):
    """Projektejeren svarer, fortryder svaret, får et nyt ark og læser så sin gamle svarfil ind: kortet skal stadig være ubesvaret. Det samme gælder et
    »ved ikke«, som det nye ark stiller igen, og en bekræftelse, han har taget væk."""
    k, a = kilder(), ark()
    i1, klausul = _id(a, "identitet", persona_key=P + "I-1"), _id(a, "klausul", record_key="source-evidence:I-5")
    gammel = svarfil(a, {**alle(a), klausul: next(v["valg"] for v in spm(a, "klausul", record_key="source-evidence:I-5")[0]["valg"])}, GRP(a))
    ny = copy.deepcopy(gammel)
    ny["svar"][i1].update(valg=None, tid=2000)
    ny["svar"][klausul].update(valg=ka.VED_IKKE, tid=2000)
    ny["bekraeftelser"][GRP(a)[0]].update(valg=None, tid=2000)
    k["tidligere"] = ka.tidligere_svar([(a, gammel), (a, ny)])
    b = ark(k)
    assert not {i1, klausul} & set(b["tidligere"]["svar"]) and set(b["tidligere"]["fjernet"]) == {i1, klausul} and b["tidligere"]["ved_ikke"] == [klausul]
    for fil in (gammel, ny):
        ud, = _node(tmp_path, "S.map((f)=>{const s=start(A.tidligere);return {svar:flet(s.svar,f.svar),bekraeftelser:flet(s.bekraeftelser,f.bekraeftelser)}})", b, [fil], [])
        assert [ud["svar"][i]["valg"] for i in (i1, klausul)] == [None, None] and ud["bekraeftelser"][GRP(b)[0]]["valg"] is None
        assert sum(x["valg"] is not None for x in ud["svar"].values()) == len(b["tidligere"]["svar"])
    hentet = {**svarfil(b, {}), **ud}   # filen fra det nye ark, samlet med de gamle ved indlæsningen
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_MANGLER: 2 kort"):
        ka.pakke_af_svar([(a, gammel), (b, {**hentet, "bekraeftelser": svarfil(b, {}, GRP(b), tid=3000)["bekraeftelser"]})], aktuelt=b)


def test_bekraeftelsen_gaelder_kun_den_tekst_der_blev_laest():
    k = kilder()
    for m in (GYDA, HYLLE):
        next(x for x in k["tillaeg"]["aegtefaeller"] if x["persona_key"] == m)["vielser"][0]["klausul"] = "Gift med enten Gyda eller Hylleborg."
    assert GRP(ark(k)) != GRP(ark())


@pytest.mark.parametrize("felt, aendring", [
    ("hovedperson", lambda k: k["tillaeg"]["aegtefaeller"][0]["vielser"][0].update(hovedperson=P + "I-2")),
    ("forbindelser", lambda k: k["par"].append(_par("I-3", "I-1"))),
    ("gruppens plads", lambda k: k["godkendelse"]["stamtavle_personas"].append(P + LOES)),
])
def test_det_der_aendrer_et_svars_betydning_stiller_kortet_igen(felt, aendring):
    k = kilder_klynger()
    aendring(k)
    a, b = ark(kilder_klynger()), ark(k)
    andre = {q["id"]: q["binding_sha256"] for q in spm(b)}
    ramt = {q["noegle"]["persona_key"] for q in spm(a, "identitet") if andre[q["id"]] != q["binding_sha256"]}
    assert ramt == {"hovedperson": {MARINE}, "forbindelser": {P + "I-1"}, "gruppens plads": {P + "I-4", P + LOES, P + "III-9"}}[felt]


def test_browserens_fletning_er_den_samme_som_indlaesningens(tmp_path):
    r = random.Random(3)
    et = lambda: {str(i): {"valg": r.choice(["a", "b", None]), "tid": r.randint(1, 4), "binding": r.choice(["x", "y"])} for i in range(12) if r.random() < 0.7}  # noqa: E731
    par = [[et(), et()] for _ in range(200)]
    for (x, y), ud in zip(par, _node(tmp_path, "S.map(([x,y])=>flet(x,y))", ark(), par, [])):
        assert ud == ka.flet(x, y) == ka.flet(y, x)


# --- HTML'en --------------------------------------------------------------------------------------------------------------

def test_arket_kalder_intet_eksternt():
    html = ka.ark_html(ark())
    assert "default-src 'none'" in html
    assert not re.search(r"https?://|src\s*=|@import|url\(|fetch\(|XMLHttp|sendBeacon|WebSocket", html)
    assert "innerHTML" not in html and "insertAdjacentHTML" not in html


def test_tekst_fra_bogen_kan_ikke_blive_til_markup():
    k = kilder()
    k["visning"]["poster"]["I-1"]["tekster"] = ["</script><script>alert(1)</script> Gift <!--"]
    html = ka.ark_html(ark(k))
    assert "</script><script>alert" not in html and "<!--" not in html.split("<body", 1)[1]


def _i_browseren(tmp_path, a, saet, bekr):
    return _node(tmp_path, "S.map((s,i)=>udled(A,s,B[i]))", a, saet, bekr)


def _node(tmp_path, udtryk, a, saet, bekr):
    """Arkets eget JavaScript (mellem LOGIK og SLUT) på de samme svar."""
    node = shutil.which("node")
    if node is None and not os.environ.get("CI"):
        pytest.skip("node findes ikke på maskinen")
    logik = re.search(r"/\*LOGIK\*/(.*?)/\*SLUT\*/", ka.ark_html(a), re.S)[1]
    js = tmp_path / "t.js"
    js.write_text(logik + "\nconst [A,S,B]=JSON.parse(require('fs').readFileSync(process.argv[2],'utf8'));console.log(JSON.stringify(" + udtryk + "));", encoding="utf-8")
    (tmp_path / "i.json").write_text(json.dumps([a, saet, bekr]), encoding="utf-8")
    return json.loads(subprocess.run([node, str(js), str(tmp_path / "i.json")], capture_output=True, text=True, check=True).stdout)


def test_browseren_kender_et_forslag_paa_feltet_ikke_paa_vaerdien(tmp_path):
    """Et tomt `afsender` er ikke projektejerens egen fil: indlæsningen afviser det (ARK_SVAR_UGYLDIGT), og arket må heller ikke lægge svarene ind som hans."""
    a = ark()
    fil = svarfil(a, alle(a), GRP(a))
    assert _node(tmp_path, "S.map(erForslag)", a, [fil, _forslag(a, godkendt=False), {**fil, "afsender": None}, {**fil, "afsender": ""}], []) == [False, True, True, True]
    with pytest.raises(ka.ArkFejl, match="ARK_SVAR_UGYLDIGT"):
        _pakke(a, {**fil, "afsender": None}, aktuelt=a)


@pytest.mark.parametrize("fixtur", FIXTURER)
def test_browserens_regler_er_de_samme_som_indlaesningens(tmp_path, fixtur):
    """Arkets JavaScript og indlæseren udleder det samme af de samme svar; ellers kunne arket melde færdigt, og indlæsningen afvise."""
    a, r = ark(FIXTURER[fixtur]()), random.Random(7)
    saet = [{q["id"]: r.choice([v["valg"] for v in q["valg"]]) for q in spm(a) if r.random() < 0.8} for _ in range(600)]
    bekr = [GRP(a) if r.random() < 0.5 else [] for _ in saet]
    for s, b, u in zip(saet, bekr, _i_browseren(tmp_path, a, saet, bekr)):
        assert u == json.loads(json.dumps(ka.udled(a, s, b)))


# --- filer og kommandolinje -------------------------------------------------------------------------------------------------

@pytest.fixture(autouse=True)
def _aktoer(monkeypatch):   # kædens udvælgere læser som redaktøren
    monkeypatch.setenv("DAA_REIMPORT_ACTOR_ID", "00000000-0000-4000-8000-0000000000aa")


def _mappe(tmp_path, k=None):
    k = k or kilder()
    basis = tmp_path / "fase2"
    kn = basis / "rygrad" / "k1"
    for p in (tmp_path, basis, basis / "rygrad", kn, basis / "profiler"):
        p.mkdir(mode=0o700, exist_ok=True)
        p.chmod(0o700)
    w = lambda p, d: p.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")  # noqa: E731
    w(basis / "kaede.json", {"import_id": k["import_id"]})
    for n, f in (("rygrad", "rygrad"), ("relationspersona", "relation-persona")):
        (basis / "profiler" / f"{n}.json").write_bytes((REF / f"daa-2018-20-r2-{f}-v1.json").read_bytes())
    w(kn / rc.MAAL, {**MAAL, "lokal_kopi": False})   # mappens første fil, som i kæden (frys)
    w(kn / "gate-A.json", k["gate_a"])
    w(kn / "gate-B.json", k["gate_b"])
    w(kn / "godkendelse-grundlag.json", {"udvaelg": k["godkendelse"], "par": []})
    w(kn / "tillaeg-grundlag.json", k["tillaeg"])
    for led in (rc._Rygrad._godkendelse_fil(), rc._Rygrad._tillaeg_fil()):   # grundlaget er kun frosset sammen med sit manifest
        w(kn / led, {})
    w(tmp_path / "input.json", {"disposition": [], "par": k["par"], "navnepar": k["navnepar"], "grundlag": {"import_id": k["import_id"], "krydstjek_afgoerelser_sha256": None}})
    return basis / "kaede.json", tmp_path / "input.json"


#: Den base, attrappen svarer fra, og den kædemappen er bundet til (uden --lokal-kopi).
MAAL = {"base": "opdigtet", "base_oid": "1", "system_identifier": "2"}


def _psql(k, personer=(71, 72, 73)):
    def kald(fil, variabler):
        assert Path(fil).name in ("rygrad_tilstand.sql", "kort_ark_visning.sql", "udvaelg_koen_rule.sql")
        if Path(fil).name == "udvaelg_koen_rule.sql":   # spørges hver gang: kønskortene er ikke i en frossen fil
            return 0, json.dumps({"import_id": k["import_id"], "koersel": 1, "kort": [], "elementer": k.get("koen", []),
                                  "antal_kilder": {e["noegle"]["persona_key"]: len(e["grundlag"]["kilder"]) for e in k.get("koen", [])}}), ""
        if Path(fil).name == "rygrad_tilstand.sql":
            return 0, json.dumps({"import_id": k["import_id"], "koersel": 1, "status": "skrevet", "maal": MAAL}), ""
        assert sorted(json.loads(variabler["personer"])) == list(personer)
        return 0, json.dumps(k["visning"]), ""
    return kald


def test_byg_og_indlaes_fra_kommandolinjen(tmp_path, capsys):
    k = kilder()
    kaede, inp = _mappe(tmp_path, k)
    ud = tmp_path / "ark"
    assert ka.main(["byg", "--kaede", str(kaede), "--godkendelse-input", str(inp), "--ud", str(ud)], psql=_psql(k)) == 0
    rapport = json.loads(capsys.readouterr().out)
    assert stat.S_IMODE(ud.stat().st_mode) == 0o700
    assert {p.name for p in ud.iterdir()} == {"ark.html", "ark.json", "ark-kilder.json"} and {stat.S_IMODE(p.stat().st_mode) for p in ud.iterdir()} == {0o600}
    a = json.loads((ud / "ark.json").read_text(encoding="utf-8"))
    assert rapport["ark_sha256"] == ka.ark_sha256(a) and rapport["maskerede_kandidater"] == 1
    assert "Prøvesen" not in json.dumps(rapport, ensure_ascii=False) and "I-1" not in json.dumps(rapport)
    (tmp_path / "svar.json").write_text(json.dumps(svarfil(a, alle(a), GRP(a))), encoding="utf-8")
    argv = ["indlaes", "--ark", str(ud), "--ark-sha256", ka.ark_sha256(a), "--svar", str(tmp_path / "svar.json"), "--ud", str(tmp_path / "pakke.json")]
    assert ka.main(argv) == 2 and "ARK_AKTUELT_MANGLER" in capsys.readouterr().err   # genbrugsmålet skal nævnes
    assert ka.main([*argv, "--aktuelt", str(ud)]) == 0
    o = json.loads(capsys.readouterr().out)
    pakke = json.loads((tmp_path / "pakke.json").read_text(encoding="utf-8"))
    assert o["pakke_sha256"] == hashlib.sha256((tmp_path / "pakke.json").read_bytes()).hexdigest() and o["afgoerelser"] == len(pakke["afgoerelser"])
    assert stat.S_IMODE((tmp_path / "pakke.json").stat().st_mode) == 0o600 and "Prøvesen" not in json.dumps(o, ensure_ascii=False)
    (tmp_path / "svar.json").write_text(json.dumps(_forslag(a, godkendt=False)), encoding="utf-8")
    assert ka.main([*argv, "--aktuelt", str(ud)]) == 2 and "ARK_FORSLAG_IKKE_GODKENDT" in capsys.readouterr().err
    assert ka.main([*argv, "--aktuelt", str(ud), "--proeve-uden-godkendelse"]) == 0
    capsys.readouterr()
    argv[4] = H("et andet ark")
    assert ka.main([*argv, "--aktuelt", str(ud)]) == 2 and "ARK_HASH_AFVIGER" in capsys.readouterr().err


def test_arket_bruger_kun_grundlaget_fra_et_manifest_der_stadig_er_frosset(tmp_path, capsys):
    """Efter KAEDE_GODKENDELSE_GRUNDLAG_AENDRET sletter operatøren kun 01-godkendelse.json. Den gamle grundlagsfil ligger der stadig, og kæden
    spørger databasen igen; det skal arket også, ellers stilles kortene på det forældede grundlag. Det samme for tillægget."""
    k = kilder()
    kaede, inp = _mappe(tmp_path, k)
    kn = kaede.parent / "rygrad" / "k1"
    nu, spurgt = {"udvaelg_godkendelse.sql": k["godkendelse"], "udvaelg_tillaeg.sql": k["tillaeg"]}, []

    def psql(fil, variabler):
        if Path(fil).name in nu:
            spurgt.append(Path(fil).name)
            return 0, json.dumps(nu[Path(fil).name]), ""
        return _psql(k)(fil, variabler)
    argv = lambda n: ["byg", "--kaede", str(kaede), "--godkendelse-input", str(inp), "--ud", str(tmp_path / n)]  # noqa: E731
    assert ka.main(argv("frosset"), psql=psql) == 0 and spurgt == []
    for grundlag in (rc.GODKENDELSE_GRUNDLAG, rc.TILLAEG_GRUNDLAG):   # forældede filer, som kun må bruges sammen med manifestet
        (kn / grundlag).write_text(json.dumps({"foraeldet": True}), encoding="utf-8")
    (kn / rc._Rygrad._godkendelse_fil()).unlink()
    (kn / rc._Rygrad._tillaeg_fil()).unlink()
    capsys.readouterr()
    assert ka.main(argv("igen"), psql=psql) == 0, capsys.readouterr().err
    assert spurgt == ["udvaelg_godkendelse.sql", "udvaelg_tillaeg.sql"]


@pytest.mark.parametrize("bundet", [{**MAAL, "base": "en_anden"}, {**MAAL, "system_identifier": "3"}, {"lokal_kopi": True}, None], ids=["base", "server", "form", "ubundet"])
def test_arket_laeser_kun_den_base_kaedemappen_er_bundet_til(tmp_path, capsys, bundet):
    """Kortene er kædemappens, men navne og tekster læses i databasen: peger psql på en anden base, ville arket blande to baser. Samme kontrol og kode som kæden."""
    k = kilder()
    kaede, inp = _mappe(tmp_path, k)
    maal = kaede.parent / "rygrad" / "k1" / rc.MAAL
    maal.unlink() if bundet is None else maal.write_text(json.dumps({**MAAL, "lokal_kopi": False, **bundet}), encoding="utf-8")
    assert ka.main(["byg", "--kaede", str(kaede), "--godkendelse-input", str(inp), "--ud", str(tmp_path / "ark")], psql=_psql(k)) == 2
    assert "KAEDE_FROSSEN_AFVIGER" in capsys.readouterr().err and not (tmp_path / "ark").exists()


def test_koenskortene_kommer_med_i_et_nyt_ark_efter_s5(tmp_path, capsys):
    k = kilder_koen()
    kaede, inp = _mappe(tmp_path, k)
    assert ka.main(["byg", "--kaede", str(kaede), "--godkendelse-input", str(inp), "--ud", str(tmp_path / "ark")], psql=_psql(k)) == 0, capsys.readouterr().err
    rapport = json.loads(capsys.readouterr().out)
    assert rapport["spoergsmaal"]["koen"] == 2 and "Ridder" not in json.dumps(rapport)


def test_to_runder_fra_kommandolinjen_og_intet_ark_overskrives(tmp_path, capsys):
    """Runde 1 på det gamle ark; importen har fået en ny kandidat; det nye ark er forudfyldt, og `byg` rører ikke det gamle."""
    k, ny = kilder(), _andre_baser()["kandidat"]
    ny["visning"]["personer"]["74"] = {"vises": False}
    kaede, inp = _mappe(tmp_path, k)
    et, to = tmp_path / "ark-1", tmp_path / "ark-2"
    byg = lambda ud, psql, *mere: ka.main(["byg", "--kaede", str(kaede), "--godkendelse-input", str(inp), "--ud", str(ud), *mere], psql=psql)  # noqa: E731
    assert byg(et, _psql(k)) == 0
    a = json.loads((et / "ark.json").read_text(encoding="utf-8"))
    s1, s2, foer = tmp_path / "s1.json", tmp_path / "s2.json", (et / "ark.html").read_bytes()
    s1.write_text(json.dumps(svarfil(a, alle(a), GRP(a))), encoding="utf-8")
    _mappe(tmp_path, ny)
    capsys.readouterr()
    psql = _psql(ny, (71, 72, 73, 74))
    assert byg(et, psql) == 2 and "ARK_FINDES" in capsys.readouterr().err and (et / "ark.html").read_bytes() == foer
    runde1 = ["--tidligere-ark", str(et), "--tidligere-ark-sha256", ka.ark_sha256(a), "--tidligere-svar", str(s1)]
    assert byg(to, psql, *runde1[:4]) == 2 and "ARK_RUNDER_UGYLDIGE" in capsys.readouterr().err
    assert byg(to, psql, *runde1) == 0
    rapport = json.loads(capsys.readouterr().out)
    assert rapport["tidligere"]["aendret"] == 1 and rapport["tidligere"]["svar"] == len(spm(a)) - 1
    assert byg(to, psql, *runde1) == 0   # samme ark igen er uskadeligt
    b = json.loads((to / "ark.json").read_text(encoding="utf-8"))
    s2.write_text(json.dumps(svarfil(b, {_id(b, "identitet", persona_key=P + "I-1"): "ny_person"}, tid=2000)), encoding="utf-8")
    capsys.readouterr()
    ens = ["--aktuelt", str(to), "--ud", str(tmp_path / "pakke.json")]
    par1, par2 = ["--ark", str(et), "--ark-sha256", ka.ark_sha256(a), "--svar", str(s1)], ["--ark", str(to), "--ark-sha256", ka.ark_sha256(b), "--svar", str(s2)]
    assert ka.main(["indlaes", *par1, *ens]) == 2 and "ARK_SVAR_MANGLER" in capsys.readouterr().err
    assert ka.main(["indlaes", *par1, *par2, *ens]) == 0
    o = json.loads(capsys.readouterr().out)
    assert o["runder"] == 2 and o["ubesvarede"] == 0 and o["aabne_i_foerste_stop"] == 0 and o["opgaver"] == []


def test_kaeden_tager_pakken_gennem_driverens_egne_kontroller():
    """tjek_svarnoegler, tjek_modsigelser og tjek_huller er kædens; en pakke, de ville afvise, må arket ikke skrive."""
    k, a = kilder(), ark()
    pakke, _ = _pakke(a, svarfil(a, alle(a), GRP(a)), aktuelt=a)
    forkert = copy.deepcopy(pakke)
    forkert["afgoerelser"] = [x for x in forkert["afgoerelser"] if x["noegle"].get("praedikat") != "klausul"]
    assert [x["art"] for x in ka.proev(k, forkert)] == ["aegteskab", "aegteskab"]
    forkert = copy.deepcopy(pakke)
    forkert["afgoerelser"][0]["noegle"] = {"record_key": "findes-ikke", "klasse": "person_from_persona"}
    with pytest.raises(rc.KaedeFejl, match="KAEDE_SVAR_UKENDT_NOEGLE"):
        ka.proev(k, forkert)
