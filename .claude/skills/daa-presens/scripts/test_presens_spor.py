"""Alle personer her er opdigtede (repoet er offentligt)."""
import hashlib
import json

import pytest

import presens_spor as sp
from test_presens_tillaeg import aegte, liste, post

# posten efter a begynder på samme side, så a fylder kun side 7
UD = liste(post("a", "Annine Oda", gift=[aegte("Eva Nord")]), post("c", "Carl Ege"), post("b", "Bodil Kirk"))
UD["poster"][0]["pdfside"], UD["poster"][1]["pdfside"], UD["poster"][2]["pdfside"] = 7, 7, 70

#: sti → (indhold, det ventede fund for L1#a)
FILER = {
    "L1/poster.json": (json.dumps(UD, ensure_ascii=False), "navn,noegle"),
    "L1/verificeret.txt": ("1) Annine\nOda, f. 1981.", "navn,side"),
    "L1/abbyy/s7.txt": ("Anmne Oda", "side"),                    # læst forkert: kun siden røber den
    "L1/abbyy/s70.txt": ("Bodil Kirk", ""),
    "L1/laesning/s6-8.txt": ("intet", "side"),
    "L1/laesning/s07/a.txt": ("intet", "side"),
    "L1/rettelser.json": ('{"trykfejl": [{"tekstlinje": 3, "trykt": "1918"}]}', "side"),
    "sider/L1_s7.png": (b"\x89PNG\xff\x00", "side"),
    "L1/linjer.jsonl": ('{"t": "Hos\\nAnnine\\nOda"}\n{"t": "x"}\n', "navn"),
    "L1/laesning/a/s007.txt": ("intet", "side"),
    "L1/laes/kort.json": ('{"noegle": "L1#a/v1"}', "noegle"),
    "L1/sider/s7.png": (b"\x89PNG\xff\x00", "side"),
    "L1/sider/s70.png": (b"\x89PNG\xff\x00", ""),
    "L1/importklar.json": ('{"record_key": "L1#a", "navn": "Annine Oda"}', "navn,noegle"),
    "L1/tillaeg.json": ('{"noegler": ["L1#a"]}', "noegle"),
    "L1/svar.json": ('{"UDEN_BAAND:L1#a": 1}', "noegle"),
    "L1/kobling.json": ('{"samme": [{"a": "L1#a"}]}', "noegle"),
    "L1/udelad.json": ('{"poster": ["L1#a"]}', "noegle"),
    "L1/tillaeg-ark.html": ("<p>Annine Oda (1981)</p>", "navn"),
    "L1/ark.html": ("<p>Bodil Kirk</p>", ""),
    "sammenligning-2.json": ('{"identitet": {"L1#a": 1, "L1#a10": 2}}', "noegle"),
    "anden.json": ('{"noegle": "L1#a10", "navn": "Annine Odahl"}', ""),
}


def _mappe(tmp):
    rod = tmp / "work"
    for sti, (indhold, _) in FILER.items():
        f = rod / sti
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(indhold if isinstance(indhold, bytes) else indhold.encode("utf-8"))
    (tmp / "basis-1.json").write_text('{"navn": "Annine Oda"}', encoding="utf-8")
    return rod


def _sum(tmp):
    return {str(f): hashlib.sha256(f.read_bytes()).hexdigest() for f in tmp.rglob("*") if f.is_file()}


def test_filerne_med_spor_vises_og_intet_aendres(tmp_path, capsys):
    rod = _mappe(tmp_path)
    foer = _sum(tmp_path)
    assert sp.main([str(rod), str(tmp_path / "basis-1.json"), "--noegle", "L1#a"]) == 0
    ud = capsys.readouterr().out
    fundet = dict(x.split("\t") for x in ud.splitlines())
    assert fundet == {s: f for s, (_, f) in FILER.items() if f} | {str(tmp_path / "basis-1.json"): "navn"}
    assert not any(x in ud for x in ("Annine", "Oda", "Eva", "Bodil", "1981"))
    assert _sum(tmp_path) == foer


def test_en_aegtefaelle_findes_paa_sit_navn_og_sin_noegle(tmp_path, capsys):
    rod = _mappe(tmp_path)
    (rod / "L1/x.txt").write_text("g. m. Eva Nord", encoding="utf-8")
    assert sp.main([str(rod), "--noegle", "L1#a/v1"]) == 0
    fundet = dict(x.split("\t") for x in capsys.readouterr().out.splitlines())
    assert fundet["L1/x.txt"] == "navn" and fundet["L1/laes/kort.json"] == "noegle" and fundet["L1/sider/s7.png"] == "side"
    assert "L1/udelad.json" not in fundet                  # postens egen nøgle er ikke ægtefællens


def test_flere_noegler_samles(tmp_path, capsys):
    rod = _mappe(tmp_path)
    assert sp.main([str(rod), "--noegle", "L1#a", "--noegle", "L1#b"]) == 0
    fundet = dict(x.split("\t") for x in capsys.readouterr().out.splitlines())
    assert fundet["L1/ark.html"] == "navn" and fundet["L1/sider/s70.png"] == "side"


@pytest.mark.parametrize("mappe,noegle,kode", [("work", "L1#z", "SPOR_UKENDT:L1#z"), ("findes-ikke", "L1#a", "SPOR_INGEN_MAPPE")])
def test_en_ukendt_noegle_eller_mappe_stopper(tmp_path, capsys, mappe, noegle, kode):
    _mappe(tmp_path)
    assert sp.main([str(tmp_path / mappe), "--noegle", noegle]) == 2       # »ingen spor« må ikke kunne skyldes en tastefejl
    ud = capsys.readouterr()
    assert ud.err.strip() == f"FEJL {kode}" and ud.out == ""


def _fund(capsys, *arg):
    assert sp.main(list(arg)) == 0
    return dict(x.split("\t") for x in capsys.readouterr().out.splitlines())


def test_en_post_over_et_sideskift_finder_begge_sider(tmp_path, capsys):
    ud = liste(post("a", "Annine Oda"), post("b", "Bodil Kirk"))
    ud["poster"][0]["pdfside"], ud["poster"][1]["pdfside"] = 7, 8
    rod = tmp_path / "work" / "L1"
    (rod / "sider").mkdir(parents=True)
    (rod / "poster.json").write_text(json.dumps(ud), encoding="utf-8")
    for s in (6, 7, 8, 9, 10):
        (rod / "sider" / f"s{s}.png").write_bytes(b"x")
    a = _fund(capsys, str(tmp_path / "work"), "--noegle", "L1#a")
    assert [s for s in (6, 7, 8, 9, 10) if f"L1/sider/s{s}.png" in a] == [7, 8]
    b = _fund(capsys, str(tmp_path / "work"), "--noegle", "L1#b")            # den sidste post: også siden efter
    assert [s for s in (6, 7, 8, 9, 10) if f"L1/sider/s{s}.png" in b] == [8, 9]


@pytest.mark.parametrize("raa", [
    "1) {spk:Annine}{k: Oda}, f. 1981.", "1) Annine {sp:Ninne} Oda", "1) {spk:Annine} ({sp:Ninne}) {k:Oda}",
    "1) Komtesse Annine komtesse Oda", "Hos An-\nnine Oda.", "Hos {spk:An-}\n{spk:nine} O-\n#pdfside 8\nda.", "Annine° Oda", "Anni⟨?n⟩e Oda",
    '{"raa": "Hos An-\\nnine\\n{k:Oda}"}'])
def test_navnet_findes_gennem_bogens_maerker_og_orddeling(tmp_path, capsys, raa):
    rod = _mappe(tmp_path)
    (rod / "raa.txt").write_text(raa, encoding="utf-8")
    assert _fund(capsys, str(rod), "--noegle", "L1#a")["raa.txt"] == "navn"


def test_et_bindestregsnavn_findes_ogsaa_delt_over_to_linjer(tmp_path, capsys):
    ud = liste(post("a", "Anna-Sofie Oda"))
    rod = tmp_path / "work"
    (rod / "L1").mkdir(parents=True)
    (rod / "L1/poster.json").write_text(json.dumps(ud), encoding="utf-8")
    for nr, raa in enumerate(("{spk:Anna-}\n{spk:Sofie} Oda", "Anna-So-\nfie Oda", "Anna Sofie Oda")):
        (rod / f"{nr}.txt").write_text(raa, encoding="utf-8")
    fundet = _fund(capsys, str(rod), "--noegle", "L1#a")
    assert [fundet.get(f"{nr}.txt") for nr in range(3)] == ["navn"] * 3


def test_udgavens_kilde_vises_altid(tmp_path, capsys):
    rod = _mappe(tmp_path)
    (rod / "L1/verificeret.txt").write_text("1) Annine, rettet siden.", encoding="utf-8")
    assert _fund(capsys, str(rod), "--noegle", "L1#a")["L1/verificeret.txt"] == "side"


@pytest.mark.parametrize("skrevet", ["Annemarie Oda", "Anne-Marie Oda", "A n n e m a r i e  O d a"])
def test_bindestreg_og_spatiering_skjuler_ikke_navnet(tmp_path, skrevet):
    (tmp_path / "poster.json").write_text(json.dumps(liste(post("a", "Anne-Marie Oda"))), encoding="utf-8")
    (tmp_path / "x.txt").write_text(skrevet, encoding="utf-8")
    assert "x.txt" in dict(sp.spor(tmp_path, [], ["L1#a"]))
