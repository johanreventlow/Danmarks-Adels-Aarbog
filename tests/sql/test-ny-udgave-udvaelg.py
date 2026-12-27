"""Udvælgerne og Python-byggerne under en ældre udgaves regler, mod fixturen import-kontrol/klassisk-udvaelg-opsaet.sql.

Det, de rigtige udvælgere og byggere giver, skal være præcis de payloads, skriverne godtager i gruppen ende_til_ende.
Brug: PG*-miljøet peger på basen med fixturen (proev_udkast.py gør det); fejl giver exit 1.  Opdigtede data.
"""
import json
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
SCRIPTS = ROD / ".claude" / "skills" / "daa-extract" / "scripts"
sys.path.insert(0, str(SCRIPTS))
import build_import_manifest as bim  # noqa: E402
import klassiske_regler  # noqa: E402
import relation_persona_extract_v3 as v3  # noqa: E402
import relation_persona_klassisk as klassisk  # noqa: E402
import rygrad_udvaelg as ru  # noqa: E402

ACTOR = "11000000-0000-0000-0000-00000000ca03"
VALG = {"doedsregel_version": 2, "kan_leve": True, "mor_af_overskrift": True}
PROFIL = {"source_id": -990061, "valg": VALG}


def psql(*args: str) -> str:
    r = subprocess.run(["psql", "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", *args], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"UDVAELG_TEST_FEJL: {r.stderr.strip()}")
    return r.stdout


def main() -> None:
    trin = {t["navn"]: t for t in json.loads(psql("-c", "SELECT jsonb_agg(to_jsonb(t)) FROM public.klassisk_udvaelg_test t"))}

    def udvaelg(fil: str, navn: str, klasse, form: str = "elementer") -> dict:
        t = trin[navn]
        data = json.loads(psql("-v", f"import_id={t['import_id']}", "-v", f"actor={ACTOR}", "-v", "koersel=1", "-v", f"rygrad_profil={t['profil']}",
                               "-f", str(SCRIPTS / fil)))
        ru.valider_udvaelg(klasse, data, form=form)
        return data

    def byg(data: dict, klasse: str) -> list:
        return [bim.PAYLOAD_BYGGERE[klasse](e, None, PROFIL) for e in data["elementer"] if e["dependency_class"] == klasse]

    # Godkendelsen: dødsreglen er version 2 for alle, og markørerne tælles som dækningsgaten gør i kildens sprogform.
    post = {navn: {p["key"]: k for k, p in t["scenarie"]["records"].items() if "#" not in k} for navn, t in trin.items()}
    data = udvaelg("udvaelg_godkendelse.sql", "godkendelse", "import_godkendelse", "godkendelse")
    grund = {post["godkendelse"][d["noegle"]["record_key"]]: d["grundlag"] for d in data["doedsgrundlag"] if d["noegle"]["record_key"] in post["godkendelse"]}
    assert all(g["regel"] == 2 and bim._doedsgrundlag_ens(g) for g in grund.values()), "dødsgrundlaget er ikke Pythons regel 2"
    assert {k for k, g in grund.items() if k.startswith("et-") and not g["regel_opfyldt"]} == {"et-l"}, "kun den, der kan leve, får et dødskort"
    gate = dict(x.split("|") for x in psql("-c", "SELECT record_key,antal FROM private.import_daekning('%s') WHERE art='aegteskab'" % trin["godkendelse"]["import_id"]).splitlines())
    vielser = {post["godkendelse"][k]: int(a) for k, a in gate.items() if k in post["godkendelse"] and post["godkendelse"][k].startswith("et-")}
    assert vielser == {"et-f": 2, "et-4b": 1}, f"gatens ægteskaber: {vielser}"
    huller = [h for h in data["huller"] if post["godkendelse"].get(h["record_key"], "").startswith("et-") and h["forekomster"]]
    assert huller == [], "den ældre form giver frie markører"

    # Personerne: byggerens payloads er dem, skriveren tager, også den, der kan leve.
    noegle = lambda p: (p["record_key"], p.get("ordinal", 0))  # noqa: E731
    personer = [p for p in byg(udvaelg("udvaelg_person_from_persona.sql", "forud", "person_from_persona"), "person_from_persona")
                if post["forud"][p["record_key"]].startswith("et-")]
    assert sorted(personer, key=noegle) == sorted(trin["forud"]["forventet"], key=noegle), "personerne er ikke skriverens payloads"
    assert [p["doedsgrundlag"]["valg"] for p in personer if p["doedsgrundlag"]["basis"] == "kort"] == ["kan_leve"]
    bogens = byg(udvaelg("udvaelg_spouse_create.sql", "kaede", "spouse_create"), "spouse_create")
    assert bogens == [], "ægtefællerne er oprettet"

    # Familierne: hvert barn hos sin mor, og klausulen følger med.
    familier = byg(udvaelg("udvaelg_familie.sql", "kaede", ("family_create", "interpretation_accept", "family_marriage")), "family_create")
    familier = [f for f in familier if f is not None]   # None: posten skal ikke have en familie
    familier = [f for f in familier if "kort" in f or post["kaede"][f["record_key"]].startswith("et-")]
    assert not [f for f in familier if "kort" in f], "familierne kræver kort"
    afviger = [(post["kaede"][a["record_key"]], f, a.get(f), b.get(f)) for a, b in zip(sorted(familier, key=noegle), sorted(trin["kaede"]["forventet"], key=noegle))
               for f in sorted({*a, *b}) if a.get(f) != b.get(f)]
    assert len(familier) == len(trin["kaede"]["forventet"]) and not afviger, f"familierne er ikke skriverens payloads: {afviger}"

    # Børnehenvisningerne: eksporten finder hver flokhenvisning med dens spænd; uden valget er den, som den altid har været.
    kaede = trin["kaede"]["import_id"]
    eksport = json.loads(psql("-v", f"import_id={kaede}", "-v", "flok=1", "-f", str(SCRIPTS / "foraeldre_par_eksport.sql")))
    gammel = json.loads(psql("-v", f"import_id={kaede}", "-f", str(SCRIPTS / "foraeldre_par_eksport.sql")))
    refs = {post["kaede"].get(k["record_key"]): k for k in eksport["klausuler"]}
    tekster = {"et-g1": "Søn: Fjerde Slægtled", "et-g2": "Søn: Femte Slægtled II", "et-f": "Børn: Sjette Slægtled II", "et-d": "Datter: Syvende Slægtled I", "et-c": "Søn: Ottende Slægtled I"}
    assert {k: v["ref"] for k, v in refs.items() if k in tekster} == {k: klassiske_regler.barneref_flok(t) for k, t in tekster.items()}
    assert all(refs[k]["char_to"] - refs[k]["char_from"] == len(t) for k, t in tekster.items()), "spændet er ikke henvisningens"
    assert eksport["form"] == "flok" and all(r["laengde"] > 0 and len(r["tekst_sha256"]) == 64 for r in eksport["records"])
    assert "form" not in gammel and all(set(r) == {"record_key", "occurrence_id", "occurrence_key"} for r in gammel["records"])
    assert not [k for k in gammel["klausuler"] if post["kaede"].get(k["record_key"]) in tekster] and gammel["s3_navne"] == eksport["s3_navne"]

    # Samme person i to poster: kun den godkendte forbindelse, og kun så længe den mangler; reglen er dækningens.
    for navn, mangler in (("samme", True), ("samme_skrevet", False), ("samme_fjernet", True)):
        fundet = byg(udvaelg("udvaelg_samme_som.sql", navn, "samme_som"), "samme_som")
        assert fundet == (trin[navn]["forventet"] if mangler else []), f"{navn}: forbindelserne er ikke dem, der mangler"
        hul = psql("-c", "SELECT coalesce(sum(hul),0) FROM private.import_daekning('%s') WHERE art='samme_person'" % trin[navn]["import_id"]).strip()
        assert hul == str(int(mangler)), f"{navn}: dækningen og udvælgeren er uenige"

    # Rækkefilen til ægteskabsarket bærer kildens sprogform, og reglen finder navnene i den.
    rows = json.loads(psql("-v", f"actor={ACTOR}", "-v", "source=-990061", "-f", str(SCRIPTS / "relation_v3_rows.sql")))
    assert rows["vielsesform"] == "klassisk" and v3.navneregel(rows) is klassisk.propose
    print(f"OK udvælgerne under de ældre regler: {len(personer)} personer, {len(familier)} familier")


if __name__ == "__main__":
    main()
