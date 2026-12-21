"""Task 20g: kører hver SQL-udvælger (L1b-kæden) mod den committede fixture (import-kontrol/udvaelg-opsaet.sql) og validerer outputtet med
rygrad_udvaelg.valider_udvaelg og byggerne i build_import_manifest. Brug: PG*-miljø peger på databasen med fixturen;
python3 tests/sql/test-import-udvaelg.py. Fejl giver exit 1."""
import json
import os
import subprocess
import sys
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
SCRIPTS = ROD / ".claude" / "skills" / "daa-extract" / "scripts"
sys.path.insert(0, str(SCRIPTS))
import build_import_manifest as bim  # noqa: E402
import rygrad_udvaelg as ru  # noqa: E402

ACTOR = "11000000-0000-0000-0000-00000000ca03"
PROFIL = {"source_id": -990061, "writer_config": {"persona_key_prefix": "rygrad:", "doedsgraense": 1800}}
#: (fil, importnavn, klasse(r), form, forventet mindsteantal elementer)
FORVENTET = [
    ("udvaelg_godkendelse.sql", "godkendelse", "import_godkendelse", "godkendelse", None),
    ("udvaelg_accept.sql", "accept", "interpretation_accept", "elementer", 1),
    ("udvaelg_relationspersona_accept.sql", "accept", "interpretation_accept", "elementer", 1),
    ("udvaelg_person_from_persona.sql", "forud", "person_from_persona", "elementer", 10),
    ("udvaelg_identitetsregel.sql", "kaede", "identity_rule", "elementer", 1),
    ("udvaelg_fact_create.sql", "kaede", "fact_create", "elementer", 3),
    ("udvaelg_koen_rule.sql", "kaede", "koen_rule", "elementer", 2),
    ("udvaelg_spouse_name.sql", "kaede", "spouse_name", "elementer", 1),
    ("udvaelg_spouse_create.sql", "kaede", "spouse_create", "elementer", 1),
    ("udvaelg_fact_create_aegtefaelle.sql", "kaede", "fact_create", "elementer", 1),
    ("udvaelg_familie.sql", "kaede", ("family_create", "interpretation_accept", "family_marriage"), "elementer", 3),
    ("udvaelg_membership_create.sql", "kaede", "membership_create", "elementer", 1),
]


def psql(sql: str, *args: str) -> str:
    r = subprocess.run(["psql", "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", *args, *(["-c", sql] if not sql.endswith(".sql") else ["-f", sql])],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"UDVAELG_TEST_FEJL: psql {sql}: {r.stderr.strip()}")
    return r.stdout


def main() -> None:
    importer = {}
    for linje in psql("SELECT navn || ' ' || import_id FROM public.udvaelg_test").splitlines():
        n, i = linje.split()
        importer[n] = i
    for fil, navn, klasse, form, mindst in FORVENTET:
        raa = psql(str(SCRIPTS / fil), "-v", f"import_id={importer[navn]}", "-v", f"actor={ACTOR}", "-v", "koersel=1").strip()
        assert "\n" not in raa, f"{fil}: output er ikke én linje"
        data = json.loads(raa)
        assert data["import_id"] == importer[navn] and data["koersel"] == 1, f"{fil}: ramme"
        ru.valider_udvaelg(klasse, data, form=form)
        assert json.loads(psql(str(SCRIPTS / fil), "-v", f"import_id={importer[navn]}", "-v", f"actor={ACTOR}", "-v", "koersel=1")) == data, \
            f"{fil}: output er ikke deterministisk"
        if form == "elementer":
            assert len(data["elementer"]) >= mindst, f"{fil}: {len(data['elementer'])} elementer, forventede mindst {mindst}"
            for e in data["elementer"]:   # byggeren lukker grundlaget; en grundlagsfejl her er en udvælgerfejl
                bim.PAYLOAD_BYGGERE[e["dependency_class"]](e, None, PROFIL)
        else:
            for d in data["doedsgrundlag"]:
                g = d["grundlag"]
                assert bim._doedsgrundlag_ens(g), f"{fil}: dødsgrundlaget er ikke Pythons"
                assert bim.doedsgrundlag(g["persona_key"], g["aarstal"], g["doedsfaktum"], g["graense"]) == g, f"{fil}: sha afviger fra Pythons"
            assert data["doedsgrundlag"] and data["slaegt"], f"{fil}: tomme inputlister"
            # S3-batchene (serverens mængde) og stamtavlepersonaerne (oprettelsespost-valget) kommer fra databasen; driveren supplerer resten
            assert data["s3_manifester"] and data["stamtavle_personas"], f"{fil}: ingen S3-batches eller stamtavlepersonaer"
            assert data["disposition"] == [] and data["par"] == [] and data["oprettelsesposter"] == {}, f"{fil}: driverens felter er ikke tomme"
        print(f"OK {fil}: {len(data.get('elementer', data.get('doedsgrundlag')))}")
    # fakta-formens ekstra nøgler er validerede ovenfor; en tom import giver tomme lister, ikke fejl
    tom = json.loads(psql(str(SCRIPTS / "udvaelg_accept.sql"), "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}", "-v", "koersel=1"))
    assert tom["elementer"] == []
    print("UDVAELG_TEST_OK")


main()
