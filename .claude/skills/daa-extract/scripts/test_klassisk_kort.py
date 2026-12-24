"""En ældre udgaves regler i importens kort: dødsregel 2, svaret »kan leve«, mor pr. barn og poster, hvis tekst aldrig vises. Opdigtede data."""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path

import pytest

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import bogtekst_vaern as bv  # noqa: E402
import build_import_manifest as bim  # noqa: E402
import klassiske_regler as kr  # noqa: E402
import kort_ark as ka  # noqa: E402
import model_tilladelse as mt  # noqa: E402
import relation_marriage_sheet_v3 as ark_v3  # noqa: E402
import relation_persona_extract_v3 as v3  # noqa: E402
import relation_persona_klassisk as klassisk  # noqa: E402
import run_import_chain as ric  # noqa: E402
import test_family_create_manifest as fc  # noqa: E402
import test_kort_ark as tk  # noqa: E402
from test_relation_persona_extract_v3 import row as vr  # noqa: E402

P, G = tk.P, tk.G
VALG = {"doedsregel_version": 2, "kan_leve": True, "mor_af_overskrift": True, "persona_key_prefix": P}


def _v2(noegle, aar=(), foedt=(), faktum=False):
    return kr.doedsgrundlag_v2(noegle, sorted({*aar, *foedt}), list(foedt), faktum, G)


def _kilder(udelukkede=(), alle=None):
    """test_kort_ark's poster under en profil med de ældre regler; I-2 er født efter grænsen."""
    k = tk.kilder()
    for d in k["godkendelse"]["doedsgrundlag"]:
        rk = d["noegle"]["record_key"]
        aar = d["grundlag"]["aarstal"]
        d["grundlag"] = _v2(P + rk, aar, [G + 5] if rk == "I-2" else aar[:1])
    for a in k["tillaeg"]["aegtefaeller"]:
        a["doedsgrundlag"] = _v2(a["persona_key"])
    k["visning"]["personaer"][P + "I-2"]["foedt"] = str(G + 5)
    k["valg"] = dict(VALG)
    if udelukkede:
        s = frozenset(udelukkede)
        k["godkendelse"] = bv.godkendelse(k["godkendelse"], bv.Vaern(s, frozenset(alle or tk.TEKSTER)))
        k["tillaeg"] = bv.tillaeg(k["tillaeg"], s, P)
        k["visning"] = bv.visning(k["visning"], k["tillaeg"]["aegtefaeller"], s, P)
        k["udelukkede"] = sorted(s)
    return k


# --- dødsreglen og svaret »kan leve« ------------------------------------------------------------------------------------------

def test_regel_2_genkendes_og_versionen_skal_vaere_profilens():
    g = _v2("p", [1700, 1790], [1700])
    assert bim._doedsgrundlag_ens(g) and not bim._doedsgrundlag_ens({**g, "foedselsaar": [1701]})
    assert not bim._doedsgrundlag_ens({**g, "regel": 3})
    bim._kraev_regelversion(g, VALG)
    bim._kraev_regelversion(tk._dg("p"), {})
    for grundlag, valg in ((g, {}), (tk._dg("p"), VALG)):
        with pytest.raises(bim.ManifestFejl, match="MANIFEST_DOEDSREGEL_AFVIGER"):
            bim._kraev_regelversion(grundlag, valg)


def _person(valg):
    return {"dependency_class": "person_from_persona", "noegle": {"record_key": "I-2"}, "grundlag": {
        "record_key": "I-2", "persona_key": P + "I-2", "identitet_version": 0, "placering": {"art": "uden_koordinat", "slaegt_id": 1, "noegle": "I-2"},
        "doedsgrundlag": {"basis": "kort", "noegle": "I-2", "valg": valg}}}


def test_kan_leve_kun_med_profilvalget():
    assert bim.doedsvalg({}) == ("afdoed",) and bim.doedsvalg(VALG) == ("afdoed", "kan_leve")
    p = bim.byg_person_from_persona(_person("kan_leve"), None, {"source_id": 1, "valg": VALG})
    assert p["doedsgrundlag"] == {"basis": "kort", "noegle": "I-2", "valg": "kan_leve"}
    with pytest.raises(bim.ManifestFejl, match="MANIFEST_GRUNDLAG_UGYLDIG"):
        bim.byg_person_from_persona(_person("kan_leve"), None, {"source_id": 1})


def test_en_aegtefaelle_oprettes_aldrig_som_levende():
    raekke = {"art": "doedsgrundlag", "noegle": "p#1", "vaerdi": {"valg": "kan_leve", "grundlag_sha256": "a" * 64}}
    with pytest.raises(bim.ManifestFejl, match="kun som afdød"):
        bim.byg_import_godkendelse_tillaeg("a" * 64, "b" * 64, "c" * 64, [raekke])
    a = ka.byg_ark(_kilder())
    svar = {q["noegle"].get("persona_key") or q["noegle"]["record_key"]: [v["valg"] for v in q["valg"]] for q in tk.spm(a, "doedsgrundlag")}
    assert "kan_leve" in svar["I-2"] and "kan_leve" not in svar[tk.GYDA]


def test_uden_profilvalget_er_kortet_som_foer():
    a = tk.ark()
    assert all("kan_leve" not in [v["valg"] for v in q["valg"]] for q in tk.spm(a, "doedsgrundlag"))
    assert "valg" not in tk.kilder() and ric.laes_udelukkede({}, None) == bv.Vaern()


def _pakke(a, **over):
    """Alle svar, »kan leve« på I-2 og I-3's identitet som en ny person."""
    ider = {q["noegle"]["record_key"]: q["id"] for q in tk.spm(a, "doedsgrundlag") if "record_key" in q["noegle"]}
    return tk._pakke(a, tk.svarfil(a, tk.alle(a, **{ider["I-2"]: "kan_leve"}, **over), tk.GRP(a)), aktuelt=a)[0]


def test_svaret_gaar_gennem_arket_og_kaedens_egne_regler():
    k = _kilder()
    a = ka.byg_ark(k)
    pakke = _pakke(a)
    assert ka.proev(k, pakke) == []
    disp = bim.dispositioner_fra_pakke(ka.kg.gate_til_pakke(k["gate_a"], pakke), gate=k["gate_a"], doedsgraense=G, valg=VALG,
                                       doedsgrundlag=k["godkendelse"]["doedsgrundlag"], slaegt=k["godkendelse"]["slaegt"])
    doeds = {d["noegle"]: d["vaerdi"]["valg"] for d in disp if d["art"] == "doedsgrundlag"}
    assert doeds["I-2"] == "kan_leve" and set(doeds.values()) == {"afdoed", "kan_leve"}
    # Samme svar uden profilvalget lukker ikke kortet.
    with pytest.raises(bim.ManifestFejl):
        bim.dispositioner_fra_pakke(ka.kg.gate_til_pakke(k["gate_a"], pakke), gate=k["gate_a"], doedsgraense=G,
                                    valg={"doedsregel_version": 2}, doedsgrundlag=k["godkendelse"]["doedsgrundlag"], slaegt=k["godkendelse"]["slaegt"])


def test_kan_leve_bindes_aldrig_til_en_anden():
    k = _kilder()
    k["gate_a"]["klynger"] = [x for x in k["gate_a"]["klynger"] if x["medlemmer"][0] not in (P + "I-2", P + "II-8")] + [
        tk._kl([P + "I-2", P + "II-8"], "ny_person")]
    pakke = ka.kg.gate_til_pakke(k["gate_a"], _pakke(ka.byg_ark(_kilder())))
    d2 = next(d for d in k["godkendelse"]["doedsgrundlag"] if d["noegle"]["record_key"] == "I-2")
    pakke["afgoerelser"] = [x for x in pakke["afgoerelser"] if x["noegle"].get("persona_key") not in (P + "I-2", P + "II-8")]
    pakke = ka.kg.gate_til_pakke(k["gate_a"], pakke)
    with pytest.raises(bim.ManifestFejl) as e:
        bim.dispositioner_fra_pakke(pakke, gate=k["gate_a"], doedsgraense=G, valg=VALG, doedsgrundlag=k["godkendelse"]["doedsgrundlag"],
                                    slaegt=k["godkendelse"]["slaegt"], oprettelsesposter={x["klynge_id"]: P + "I-2" for x in k["gate_a"]["klynger"][-1:]})
    assert d2["grundlag"]["regel_opfyldt"] is False
    assert e.value.art == "identitet" and [x["valg"] for x in e.value.aabne_kort] == [["opret_ikke"]]


# --- poster uden bogtekst -----------------------------------------------------------------------------------------------------

def test_skjult_tekst_binder_stadig_kortet_og_ligner_ikke_et_aarstal():
    a, b = bv.skjul("Opdigtet tekst 1950"), bv.skjul("Opdigtet tekst 1951")
    assert a != b and bv.skjul(a) == a and not ka.AAR_RE.findall(a) and not any(c.isdigit() for c in a)
    assert "Opdigtet" not in a


def test_en_udelukket_posts_navn_aar_og_sted_staar_ingen_steder_i_arket():
    aaben, lukket = ka.byg_ark(_kilder()), ka.byg_ark(_kilder(["I-2", "I-1"]))
    for ord_ in ("Bodil", "nonne", str(G + 5), "Asger", "Marine", "Tænkestrup", "1391", "Troels"):
        i_andre = ord_ in json.dumps([t for r, t in tk.TEKSTER.items() if r not in ("I-1", "I-2")], ensure_ascii=False)
        assert ord_ in json.dumps(aaben, ensure_ascii=False), ord_
        assert i_andre or ord_ not in json.dumps(lukket, ensure_ascii=False), ord_
    kort, = [x for x in lukket["kort"] if x["persona_key"] == P + "I-2"]
    assert kort["titel"] == bv.NAVN and kort["side"] == "side 11-12" and kort["fakta"] == []
    # Posten og dens svar er de samme; kun visningen er væk. Kæden og arket regner stadig ens.
    k = _kilder(["I-2", "I-1"])
    assert ka.proev(k, _pakke(ka.byg_ark(k))) == []
    assert ka.ark_html(lukket).count("Bodil") == 0


def test_listen_og_importen_skal_have_samme_noegler():
    for alle in ({*tk.TEKSTER, "I-99"}, {*tk.TEKSTER} - {"I-4"}, {"I-1"}):   # en anden udgaves eller en ældre læsnings liste
        with pytest.raises(bv.VaernFejl, match="PASSER_IKKE_TIL_IMPORTEN"):
            _kilder(["I-1"], alle)


def test_et_skjult_navn_giver_samme_svar_paa_navnereglen():
    data = {"aegtefaeller": [{"persona_key": "I-1#x", "navn": n, "vielser": []} for n in ("Marine Eksempel", "Komtesse Marine Eksempel", None, " ")]}
    ud = [a["navn"] for a in bv.tillaeg(data, frozenset(["I-1"]), P)["aegtefaeller"]]
    assert "Eksempel" not in json.dumps(ud)
    assert [bim.uden_opretteligt_navn(n) for n in ud] == [bim.uden_opretteligt_navn(a["navn"]) for a in data["aegtefaeller"]]


def test_arkets_mappe_har_intet_om_de_udelukkede(tmp_path):
    mappe = tmp_path / "ark"
    ka.skriv_ark(mappe, _kilder(["I-2", "I-1"]))
    alt = "".join(f.read_text(encoding="utf-8") for f in mappe.iterdir())
    assert {f.name for f in mappe.iterdir()} == {"ark.json", "ark.html"}
    for ord_ in ("Bodil", "nonne", str(G + 5), "Asger", "Marine", "1391"):
        assert ord_ not in alt, ord_
    privat = tmp_path / "ark-privat"
    kilder = json.loads((privat / "ark-kilder.json").read_text(encoding="utf-8"))
    del kilder["visning"]["personer"]   # kandidaterne fra databasen er ikke bogens tekst
    kilder = json.dumps(kilder, ensure_ascii=False)
    assert privat.stat().st_mode & 0o777 == 0o700 and not any(x in kilder for x in ("Bodil", "Asger", "Marine", "nonne"))
    with pytest.raises(ka.ArkFejl, match="ARK_FINDES"):
        ka.skriv_ark(mappe, _kilder(["I-2"]))
    # Et ark uden skjulte poster har sin kildefil i arkets mappe; et ark, der skjuler, må aldrig lægges oveni.
    gammel = tmp_path / "gammel"
    ka.skriv_ark(gammel, _kilder())
    assert (gammel / "ark-kilder.json").is_file()
    with pytest.raises(ka.ArkFejl, match="ARK_MAPPE_HAR_KILDER"):
        ka.skriv_ark(gammel, _kilder(["I-2"]))
    assert not (tmp_path / "gammel-privat").exists()


def _liste(tmp_path, *udelukkede, antal=None):
    liste = {"schema_version": mt.SCHEMA, "kilde": "proeve", "tilladte": [], "udelukkede": [{"record_key": r, "tekst_sha256": "a" * 64} for r in udelukkede]}
    liste["liste_sha256"] = mt.liste_sha256(liste)
    sti, laas = tmp_path / "liste.json", tmp_path / "laas.json"
    sti.write_text(json.dumps(liste), encoding="utf-8")
    laas.write_text(json.dumps({"kilder": {"proeve": {"liste_sha256": liste["liste_sha256"], "antal_tilladte": 0,
                                                      "antal_udelukkede": len(udelukkede) if antal is None else antal}}}), encoding="utf-8")
    return sti, laas


def test_listen_er_laast_i_repoet(tmp_path):
    sti, laas = _liste(tmp_path, "I-1", "I-2")
    assert bv.laes_udelukkede(sti, leverandoerfil=laas) == bv.Vaern(frozenset(["I-1", "I-2"]), frozenset(["I-1", "I-2"]))
    with pytest.raises(bv.VaernFejl, match="AFVIGER"):
        bv.laes_udelukkede(sti, leverandoerfil=_liste(tmp_path, "I-1", "I-2", antal=3)[1])
    d = json.loads(sti.read_text(encoding="utf-8"))
    d["udelukkede"].pop()
    sti.write_text(json.dumps(d), encoding="utf-8")
    with pytest.raises(bv.VaernFejl, match="AFVIGER"):
        bv.laes_udelukkede(sti, leverandoerfil=laas)
    with pytest.raises(bv.VaernFejl, match="UGYLDIG"):
        bv.laes_udelukkede(tmp_path / "findes-ikke.json", leverandoerfil=laas)


def test_listen_kan_ikke_glemmes(tmp_path):
    with pytest.raises(ric.KaedeFejl, match="KAEDE_UDELUKKEDE_MANGLER"):
        ric.laes_udelukkede({"valg": VALG}, None)
    with pytest.raises(ric.KaedeFejl, match="KAEDE_UDELUKKEDE_UVENTET"):
        ric.laes_udelukkede({}, tmp_path / "liste.json")


def test_driveren_skriver_aldrig_teksten_til_en_kortfil(tmp_path):
    r = object.__new__(ric._Rygrad)
    r.vaern, r.praefiks = bv.Vaern(frozenset(["I-2", "I-1"]), frozenset(tk.TEKSTER)), P
    k = _kilder()
    trin = {t["navn"]: t for t in ric.RYGRAD_TRIN}
    g = r.uden_bogtekst(trin["godkendelse"], k["godkendelse"])
    t = r.uden_bogtekst(trin["tillaeg"], k["tillaeg"])
    assert "Bodil" not in json.dumps(g, ensure_ascii=False) and "Tænkestrup til" not in json.dumps([g, t], ensure_ascii=False)
    assert "Ditlev" in json.dumps(g, ensure_ascii=False)
    r.basis, r.proeve, r.kp, r.pakke = tmp_path, tmp_path / "proeve", {"doedsgraense": G, "valg": VALG}, {}
    r.vis_delte([])
    fejl = bim.ManifestFejl("MANIFEST_KORT_AABENT", "x", art="doedsgrundlag", aabne_kort=[
        {"noegle": {"persona_key": tk.MARINE, "klasse": "person_from_persona"}, "input_sha256": "a" * 64, "valg": ["afdoed", "nej"]}])
    r.gates, r.delte = {"B": k["gate_b"]}, []
    r.tjek_tillaeg_svar = lambda *a: None
    gammel, bim.tillaeg_dispositioner = bim.tillaeg_dispositioner, lambda *a, **kw: (_ for _ in ()).throw(fejl)
    try:
        with pytest.raises(bim.ManifestFejl):
            r._tillaeg_raekker(t)
    finally:
        bim.tillaeg_dispositioner = gammel
    fil = (tmp_path / "proeve" / ric.TILLAEG_KORT).read_text(encoding="utf-8")
    assert "Marine" not in fil and "1419" not in fil and bv.NAVN in fil


# --- mor pr. barn -------------------------------------------------------------------------------------------------------------

OBS = "33333333-3333-4333-8333-333333333333"
TO = [{"ordinal": 1, "valg": "familie", "bogens_nummer": 1, "navn": "Anna Alfa"}, {"ordinal": 2, "valg": "familie", "bogens_nummer": 2, "navn": "Bodil Beta"}]
MOR = {**fc.PROFIL, "valg": {"mor_af_overskrift": True}}


def _barn(n, nummer=None, navn=None, *, klausul=0):
    kl = dict(fc.KLAUSUL, char_from=40 + 100 * klausul, char_to=60 + 100 * klausul, ref=fc.REF)
    o = None if nummer is None else {"observation_id": OBS, "nummer": nummer, "navn": navn}
    return {**fc._barn(f"rygrad:b-{n}/1", f"rygrad:b-{n}", klausuler=[kl]), "overskrift": o}


def _familie(ordinal, born, aegteskaber=TO):
    b = born[0]["par_klausuler"][0]
    e = fc._element(ordinal=ordinal, born=born, aegteskaber=aegteskaber, boerneklausul={f: b[f] for f in ("occurrence_key", "char_from", "char_to")},
                    **({} if ordinal else {"aegtefaelle_persona_key": None, "vielse_aegtefaelle": None, "vielse_noegle": None, "har_familie_valg": False}))
    return bim.byg_family_create(e, None, MOR)


def test_hvert_barn_kommer_i_den_vielse_overskriften_peger_paa():
    born = [_barn(1, 1, "Anna Alfa"), _barn(2, 2, "Bodil Beta", klausul=1), _barn(3, 2, klausul=1), _barn(4, 3, klausul=2)]
    noegler = lambda p: [b["record_key"] for b in p["born"]]  # noqa: E731
    en, to, uden = (_familie(o, born) for o in (1, 2, 0))
    assert noegler(en) == ["rygrad:b-1/1"] and noegler(to) == ["rygrad:b-2/1", "rygrad:b-3/1"] and noegler(uden) == ["rygrad:b-4/1"]
    assert en["born"][0]["overskrift"] == {"observation_id": OBS, "nummer": 1} and "Anna" not in json.dumps(en)
    assert (en["boerneklausul"]["char_from"], to["boerneklausul"]["char_from"], uden["boerneklausul"]["char_from"]) == (40, 140, 240)


def test_boern_af_samme_mor_fra_to_steder_er_et_kort():
    assert _familie(1, [_barn(1, 1), _barn(2, 1, klausul=1)]) == {"kort": "flere_klausuler"}


def test_overskriften_foelger_profilvalget():
    e = fc._element(born=[_barn(1, 1)], aegteskaber=TO[:1])
    with pytest.raises(bim.ManifestFejl, match="mor_af_overskrift"):
        bim.byg_family_create(e, None, fc.PROFIL)
    with pytest.raises(bim.ManifestFejl, match="mor_af_overskrift"):
        bim.byg_family_create(fc._element(), None, MOR)
    assert "overskrift" not in json.dumps(bim.byg_family_create(fc._element(), None, fc.PROFIL))
    uden = _familie(1, [_barn(1)], TO[:1])
    assert uden["born"] == [{"record_key": "rygrad:b-1/1", "persona_key": "rygrad:b-1", "overskrift": None}]


@pytest.mark.parametrize("aendring", [{"nummer": 0}, {"nummer": "1"}, {"observation_id": "x"}, {"ekstra": 1}])
def test_ugyldig_overskrift_er_en_grundlagsfejl(aendring):
    b = _barn(1, 1)
    b["overskrift"].update(aendring)
    with pytest.raises(bim.ManifestFejl, match="overskrift"):
        _familie(1, [b])


def test_kaedeprofilen_baerer_kun_valg_der_er_truffet():
    profil = copy.deepcopy(tk.PROFILER[0])
    assert "valg" not in bim.kaedeprofil(profil)
    profil["writer_config"].update(doedsregel_version=2, uafklarede_forslag=True, kan_leve=True)
    assert bim.kaedeprofil(profil)["valg"] == {"doedsregel_version": 2, "kan_leve": True, "persona_key_prefix": P}


# --- ægteskabernes navneregel -------------------------------------------------------------------------------------------------

def test_navnereglen_foelger_kildens_form():
    assert v3.navneregel({}) is v3.propose and v3.navneregel({"vielsesform": "klassisk"}) is klassisk.propose
    with pytest.raises(v3.InputError, match="VIELSESFORM"):
        v3.navneregel({"vielsesform": "gammel"})
    raekke = vr("Gift 1° 4 Maj 1760 m. Anna Beate Prøve, f. 1740 † 1770;", "Gift 1° 4 Maj 1760 m. Anna Beate Prøve, f. 1740 † 1770")
    rows = {"rows": [raekke], "deceased_cutoff_year": 1843}
    # Nyere regler finder ikke navnet i den ældre form; arket bruger den regel, rækkefilen bærer.
    assert "Ægtefællens navn: »Anna Beate Prøve«" not in ark_v3.render_sheet(rows)
    assert "Ægtefællens navn: »Anna Beate Prøve«" in ark_v3.render_sheet({**rows, "vielsesform": "klassisk"})


# --- en vielses konfidens -----------------------------------------------------------------------------------------------------

VIELSE = OBS + "#" + "7" * 64


def _konfidenspakke(valg, art="vielse_konfidens"):
    profil = {"profile_id": "p", "profile_sha256": "a" * 64}
    return {"profiles": [profil], "afgoerelser": [{"art": "kort", "noegle": {"record_key": VIELSE, "praedikat": art, "klasse": "disposition"}, "valg": valg,
                                                   "profile_id": "p", "input_sha256": ric.input_sha256("kort", {"art": art, "noegle": VIELSE})}]}, profil


@pytest.mark.parametrize("konfidens", ["sandsynlig", "formodet"])
def test_en_vielses_konfidens_kommer_fra_pakken(konfidens):
    pakke, kp = _konfidenspakke(konfidens)
    e, = ric.dispositioner_fra_afgoerelser(pakke, {**kp, "valg": VALG}, None)
    raekke = bim.byg_disposition(e, None, {})
    assert raekke == {"art": "vielse_konfidens", "noegle": VIELSE, "vaerdi": {"konfidens": konfidens}}
    assert bim.byg_import_godkendelse("a" * 64, "b" * 64, [], [raekke])["dispositioner"] == [raekke]
    assert ric.svar_i_pakken(pakke) == [("vielse_konfidens", VIELSE, konfidens)]
    with pytest.raises(ric.KaedeFejl, match="ældre udgaves regler"):   # den nuværende database kender ikke arten
        ric.dispositioner_fra_afgoerelser(pakke, kp, None)


@pytest.mark.parametrize("konfidens", ["sikker", "omstridt", "familie", ""])
def test_andre_konfidenser_afvises(konfidens):
    pakke, kp = _konfidenspakke(konfidens)
    with pytest.raises(ric.KaedeFejl, match="BYG_INPUT_DISPOSITION_UGYLDIG"):
        ric.dispositioner_fra_afgoerelser(pakke, {**kp, "valg": VALG}, None)


def test_konfidens_paa_en_fravalgt_vielse_er_en_modstrid():
    r = object.__new__(ric._Rygrad)
    r.pakke_a, _ = _konfidenspakke("formodet")
    data = {"noegler": {"vielser": [{"noegle": VIELSE, "poster": ["I-1"], "aegtefaeller": []}]}}
    r.tjek_modsigelser(data, [])
    for d in ({"art": "aegteskab", "noegle": VIELSE, "vaerdi": {"valg": "disposition", "grund": "nn"}}, {"art": "hovedpost", "noegle": "I-1", "vaerdi": {"grund": "ikke_oprettet"}}):
        with pytest.raises(ric.KaedeFejl, match="KAEDE_SVAR_MODSIGES"):
            r.tjek_modsigelser(data, [d])


def test_boern_uden_mor_trods_overskrift_taelles_en_gang():
    def aeg(ordinal, nummer, valg="familie"):
        return {"ordinal": ordinal, "valg": valg, "bogens_nummer": nummer, "navn": None}

    def familie(ordinal, vielser):
        born = [{"record_key": rk, "overskrift": o and {"observation_id": OBS, "nummer": o, "navn": None}} for rk, o in (("b/1", 1), ("b/2", 2), ("b/3", 3), ("b/4", None))]
        return {"dependency_class": "family_create", "grundlag": {"record_key": "a/1", "ordinal": ordinal, "aegteskaber": vielser, "born": born}}
    to = [aeg(1, 1), aeg(2, 2)]
    assert ric.boern_uden_mor([familie(o, to) for o in (0, 1, 2)]) == 1                      # kun barnet under et tredje ægteskab
    nej = [aeg(1, 1), aeg(2, 2, "disposition")]
    assert ric.boern_uden_mor([familie(o, nej) for o in (0, 1, 2)]) == 2                     # og barnet i den fravalgte vielse


def test_boern_uden_mor_staar_i_rapporten_kun_med_profilvalget(monkeypatch):
    monkeypatch.setitem(bim.PAYLOAD_BYGGERE, "family_create", lambda e, a, p: None)
    e = {"dependency_class": "family_create", "grundlag": {"record_key": "a/1", "ordinal": 0, "aegteskaber": [], "born": [
        {"record_key": "b/1", "overskrift": {"observation_id": OBS, "nummer": 1, "navn": None}}]}}
    for valg, ventet in ((VALG, {"s8-familie": {"family_create": {"barn_uden_mor_trods_overskrift": 1}}}), ({}, {})):
        r = object.__new__(ric._Rygrad)
        r.kp, r.sprunget = {"valg": valg}, {}
        r.familie_efter_udfald([e])
        assert r.sprunget == ventet and all(ric._sprunget_gyldig(v) for v in r.sprunget.values())
