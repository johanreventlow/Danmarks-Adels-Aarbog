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


RYGRAD_PROFIL = "rygrad-relation-v1"   #: V2: driveren sender rygradsprofilens id som -v rygrad_profil; importerne har også en persona-profil uden dødsgrænse


def psql(sql: str, *args: str) -> str:
    standard = ["-v", f"rygrad_profil={RYGRAD_PROFIL}"] if sql.endswith(".sql") else []
    r = subprocess.run(["psql", "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", *standard, *args, *(["-c", sql] if not sql.endswith(".sql") else ["-f", sql])],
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
        # Codex-review af #786, fund 3: `koersel` i svaret er importrækkens, ikke et ekko af -v koersel (driveren sammenligner det med sin)
        anden = json.loads(psql(str(SCRIPTS / fil), "-v", f"import_id={importer[navn]}", "-v", f"actor={ACTOR}", "-v", "koersel=7"))
        assert anden["koersel"] == 1, f"{fil}: koersel er et ekko af variablen, ikke importens"
        if fil == "udvaelg_person_from_persona.sql":   # V4: antallet af udeladte poster (uden navne); valider_udvaelg har kontrolleret typen
            print(f"   udeladt: {data['udeladt']}")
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
            # V2: dødsgrænsen kommer fra rygradsprofilen (1800), ikke fra den første præfiksprofil (persona-profilen har ingen)
            assert {d["grundlag"]["graense"] for d in data["doedsgrundlag"]} == {1800}, f"{fil}: dødsgrænsen er ikke rygradsprofilens"
            # S3-batchene (serverens mængde) og stamtavlepersonaerne (oprettelsespost-valget) kommer fra databasen; driveren supplerer resten
            assert data["s3_manifester"] and data["stamtavle_personas"], f"{fil}: ingen S3-batches eller stamtavlepersonaer"
            assert data["disposition"] == [] and data["par"] == [] and data["oprettelsesposter"] == {}, f"{fil}: driverens felter er ikke tomme"
            # Codex-review af #786, fund 6: slægtskortet tilbyder kun slægter, importen selv har skrevet (S5: PERSON_FROM_PERSONA_SLAEGT_FREMMED
            # ellers). Fixturens andre importer har hver sin slægt med skema i samme kilde (pf-902, pf-904); de er ikke valgbare her.
            egen = psql("SELECT scenarie->>'slug' FROM public.udvaelg_test WHERE navn = '%s'" % navn).strip()
            assert {tuple(s["struktur_noegler"]) for s in data["slaegt"]} == {(egen,)}, f"{fil}: slægtskortet tilbyder fremmede slægter"
        print(f"OK {fil}: {len(data.get('elementer', data.get('doedsgrundlag')))}")
    # Task 20h: navneparrene. `-v navnepar` (driveren, fra godkendelsens inputfil) gør børn, hvis eneste par er et navnepar, til børn med
    # kun_navnepar (uden klausuler og uden at røre boerneklausul); byggeren giver så kortet `navnepar` for hele familien (B37r).
    kaede = importer["kaede"]
    skema = json.loads(psql("SELECT scenarie->'records' FROM public.udvaelg_test WHERE navn = 'kaede'"))
    noegle = lambda k: skema[k]["key"]   # noqa: E731
    familie = str(SCRIPTS / "udvaelg_familie.sql")
    ramme = ["-v", f"import_id={kaede}", "-v", f"actor={ACTOR}", "-v", "koersel=1"]
    uden = json.loads(psql(familie, *ramme))
    assert json.loads(psql(familie, *ramme, "-v", "navnepar=[]")) == uden, "navnepar=[] skal være som uden variablen"
    par = [{"barn": noegle("fm-c4"), "foraelder": noegle("fm-a")}, {"barn": noegle("fm-c6"), "foraelder": noegle("fm-a")},
           {"barn": noegle("fm-c1"), "foraelder": noegle("fm-a")}]   # fm-c1 har et klausulpar med fm-a: ikke et navnepar
    med = json.loads(psql(familie, *ramme, "-v", "navnepar=" + json.dumps(par)))
    ru.valider_udvaelg(("family_create", "interpretation_accept", "family_marriage"), med, form="elementer")
    assert psql(familie, *ramme, "-v", "navnepar=" + json.dumps(par)) == psql(familie, *ramme, "-v", "navnepar=" + json.dumps(par)), "ikke deterministisk"
    fam = {(e["grundlag"]["record_key"], e["grundlag"]["ordinal"]): e for e in med["elementer"] if e["dependency_class"] == "family_create"}
    foer = {(e["grundlag"]["record_key"], e["grundlag"]["ordinal"]): e for e in uden["elementer"] if e["dependency_class"] == "family_create"}
    for ordinal in (0, 1):
        born = {b["record_key"]: b for b in fam[(noegle("fm-a"), ordinal)]["grundlag"]["born"]}
        assert born[noegle("fm-c4")] == {**born[noegle("fm-c4")], "kun_navnepar": True, "par_godkendt": False, "par_klausuler": [],
                                         "bundet": True, "egen": True}
        assert born[noegle("fm-c6")]["kun_navnepar"] and born[noegle("fm-c6")]["bundet"] is False
        assert not born[noegle("fm-c1")]["kun_navnepar"] and born[noegle("fm-c1")]["par_godkendt"]
        assert fam[(noegle("fm-a"), ordinal)]["grundlag"]["boerneklausul"] == foer[(noegle("fm-a"), ordinal)]["grundlag"]["boerneklausul"]
    assert bim.byg_family_create(fam[(noegle("fm-a"), 1)], None, PROFIL) == {"kort": "navnepar"}      # børnene hører til vielsesfamilien
    assert bim.byg_family_create(foer[(noegle("fm-a"), 1)], None, PROFIL)["ordinal"] == 1            # uden navnepar: payload som før
    # Eksporten bærer occurrence_key (Task 20h: godkendelsens par bygges af den); occurrence_id -> occurrence_key er en funktion.
    eksport = json.loads(psql(str(SCRIPTS / "foraeldre_par_eksport.sql"), "-v", f"import_id={kaede}"))
    assert eksport["records"] and all(isinstance(r["occurrence_key"], str) and r["occurrence_key"] for r in eksport["records"])
    ved_id = {}
    for r in eksport["records"]:
        assert ved_id.setdefault(r["occurrence_id"], r["occurrence_key"]) == r["occurrence_key"]
    assert all(k["occurrence_id"] in ved_id for k in eksport["klausuler"])
    print("OK navnepar og occurrence_key")
    # Fund 11: fm-k1 er bundet af identity_rule (klyngemedlem), ikke oprettet af sin egen post. Serveren afviser barnet
    # (FAMILY_CREATE_BARN_PERSONA), så udvælgeren flager det, og byggeren giver et kort.
    fk = next(e for e in uden["elementer"] if e["dependency_class"] == "family_create" and e["grundlag"]["record_key"] == noegle("fm-k"))
    assert [(b["record_key"], b["bundet"], b["egen"], b["fra_egen_post"]) for b in fk["grundlag"]["born"]] == [(noegle("fm-k1"), True, True, False)]
    assert bim.byg_family_create(fk, None, PROFIL) == {"kort": "klyngebarn"}
    assert all(b["fra_egen_post"] for k, e in foer.items() if k[0] == noegle("fm-a") for b in e["grundlag"]["born"] if b["bundet"])
    print("OK klyngebarn")
    # Fund 12: titler fra ALLE personaer med accepteret identitet på personen (her kun klyngemedlemmet fm-k1), og skrivelisten
    # prøves på alle versioner af interpretation_key (kn-a's titel har fået en ny version uden for importen).
    koen = json.loads(psql(str(SCRIPTS / "udvaelg_koen_rule.sql"), *ramme))
    kilder = {e["grundlag"]["persona_key"]: e["grundlag"]["kilder"] for e in koen["elementer"]}
    a_pk, kn_a = skema["k"]["persona_key"], skema["kn-a"]["persona_key"]   # fm-k1 hører til k's klynge
    assert [(k["vaerdi"], k["skrevet_af_importen"]) for k in kilder.get(a_pk, [])] == [("greve", True)], kilder.get(a_pk)
    assert koen["antal_kilder"][a_pk] == 1
    assert [(k["status"], k["skrevet_af_importen"]) for k in kilder[kn_a]] == [("accepted", True)], kilder[kn_a]
    print("OK koen: klyngemedlemmets titel og ny version")
    # Fund 6: kørsel 2 efter fortryd og genåbning. Kørsel 1's membership_create-hændelser består; de nye personer skal have medlemskab.
    g = json.loads(psql("SELECT scenarie->'records' FROM public.udvaelg_test WHERE navn = 'genaabnet'"))
    k2 = json.loads(psql(str(SCRIPTS / "udvaelg_membership_create.sql"), "-v", f"import_id={importer['genaabnet']}",
                         "-v", f"actor={ACTOR}", "-v", "koersel=2"))
    assert k2["koersel"] == 2, k2["koersel"]
    valgt = [e["grundlag"]["persona_key"] for e in k2["elementer"]]
    assert valgt == sorted([g["a"]["persona_key"], g["b"]["persona_key"]]), f"medlemskab i kørsel 2: {valgt}"
    print("OK medlemskab i kørsel 2")
    # Fund 9: hovedgodkendelsen tager kun hovedposter; gaten for led A kun primary-personaer, led B kun ægtefæller; tom mængde
    # giver et mærket tomt svar uden serverens kandidatkald (som afviser en tom liste).
    for navn in ("godkendelse", "forud"):
        data = json.loads(psql(str(SCRIPTS / "udvaelg_godkendelse.sql"), "-v", f"import_id={importer[navn]}", "-v", f"actor={ACTOR}",
                               "-v", "koersel=1"))
        assert all("record_key" in d["noegle"] for d in data["doedsgrundlag"]), f"{navn}: ægtefæller i hovedgodkendelsen"
    eksport = str(SCRIPTS / "kandidatgate_eksport.sql")
    keys = {}
    for led in ("A", "B"):
        e = json.loads(psql(eksport, "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}", "-v", f"led={led}"))
        keys[led] = [p["persona_key"] for p in e["input"]["personas"]]
    assert keys["A"] and not [k for k in keys["A"] if "#" in k], f"led A: {keys['A'][:5]}"
    assert keys["B"] and all("#" in k for k in keys["B"]), f"led B: {keys['B'][:5]}"
    for led in ("A", "B"):
        e = json.loads(psql(eksport, "-v", f"import_id={importer['tom']}", "-v", f"actor={ACTOR}", "-v", f"led={led}"))
        assert e == {"led": led, "tom": True}, e
    print("OK led A/B og tom gate-population")
    # MINDRE 6: navnepar_kontrol.sql giver de record_keys i navnepar, som ikke er records importen selv har indsat (sorteret, uden gentagelser).
    kontrol = str(SCRIPTS / "navnepar_kontrol.sql")
    gyldig = [{"barn": noegle("fm-c4"), "foraelder": noegle("fm-a")}]
    assert json.loads(psql(kontrol, "-v", f"import_id={kaede}", "-v", "navnepar=" + json.dumps(gyldig))) == {"ukendte": []}
    assert json.loads(psql(kontrol, "-v", f"import_id={kaede}", "-v", "navnepar=[]")) == {"ukendte": []}
    ukendt = [{"barn": "findes-ikke-b", "foraelder": noegle("fm-a")}, {"barn": noegle("fm-c4"), "foraelder": "findes-ikke-a"},
              {"barn": "findes-ikke-b", "foraelder": "findes-ikke-a"}]
    assert json.loads(psql(kontrol, "-v", f"import_id={kaede}", "-v", "navnepar=" + json.dumps(ukendt))) == {"ukendte": ["findes-ikke-a", "findes-ikke-b"]}
    # en record fra en anden import er ikke en record i denne
    assert json.loads(psql(kontrol, "-v", f"import_id={importer['accept']}", "-v", "navnepar=" + json.dumps(gyldig)))["ukendte"] == \
        sorted({noegle("fm-c4"), noegle("fm-a")})
    print("OK navnepar_kontrol")
    # fakta-formens ekstra nøgler er validerede ovenfor; en tom import giver tomme lister, ikke fejl
    tom = json.loads(psql(str(SCRIPTS / "udvaelg_accept.sql"), "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}", "-v", "koersel=1"))
    assert tom["elementer"] == []
    # V2: importen har to præfiksprofiler; med persona-profilen som valg bliver grænsen null (det var fejlen, da udvælgerne tog den første)
    forkert = json.loads(psql(str(SCRIPTS / "udvaelg_godkendelse.sql"), "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}",
                              "-v", "koersel=1", "-v", "rygrad_profil=rygrad-persona-v1"))
    assert {d["grundlag"]["graense"] for d in forkert["doedsgrundlag"]} == {None}, "profilvalget styrer ikke grænsen"
    assert json.loads(psql("SELECT count(*) FROM private.creation_import i, jsonb_array_elements(i.profiles) WHERE i.id = '%s'" % importer["kaede"])) == 2
    print("UDVAELG_TEST_OK")


main()
