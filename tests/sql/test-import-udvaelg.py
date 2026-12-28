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
            assert data["doedsgrundlag"] and data["slaegt"], f"{fil}: tomme inputlister"
            # Codex' slutreview, fund 5: dødskortet får postens ordrette tekst fra den accepterede forankring, men kun når reglen ikke er opfyldt.
            aabne = [d for d in data["doedsgrundlag"] if not d["grundlag"]["regel_opfyldt"]]
            assert aabne and all(d["tekster"] == [] for d in data["doedsgrundlag"] if d["grundlag"]["regel_opfyldt"]), f"{fil}: tekster"
            for d in aabne:
                bogen = json.loads(psql("SELECT coalesce(jsonb_agg(oc.verbatim_text ORDER BY oc.occurrence_key),'[]') FROM private.source_record r JOIN "
                                        "private.source_record_anchor_current a ON a.source_record_id=r.id AND a.decision_status='accepted' JOIN "
                                        "private.source_record_occurrence oc ON oc.id=a.occurrence_id WHERE r.source_id=%d AND r.record_key='%s' AND NOT EXISTS "
                                        "(SELECT 1 FROM private.source_observation o WHERE o.occurrence_id=oc.id AND o.observation_kind='header')"
                                        % (PROFIL["source_id"], d["noegle"]["record_key"])))
                assert d["tekster"] == bogen, f"{fil}: {d['noegle']['record_key']} uden bogens tekst"
            # En post, hvis helpost ikke er ankret, har kun overskriftens stump: den er ikke postens tekst, så listen er tom, og byggeren stopper.
            uden = {d["noegle"]["record_key"].split("/")[0] for d in aabne if not d["tekster"]}
            assert uden == {"ag-ua", "ag-uo"}, f"{fil}: poster uden bogens tekst: {sorted(uden)}"
            # V2: dødsgrænsen kommer fra rygradsprofilen (1800), ikke fra den første præfiksprofil (persona-profilen har ingen)
            assert {d["grundlag"]["graense"] for d in data["doedsgrundlag"]} == {1800}, f"{fil}: dødsgrænsen er ikke rygradsprofilens"
            # S3-batchene (serverens mængde) og stamtavlepersonaerne (oprettelsespost-valget) kommer fra databasen; driveren supplerer resten
            assert data["s3_manifester"] and data["stamtavle_personas"], f"{fil}: ingen S3-batches eller stamtavlepersonaer"
            assert data["disposition"] == [] and data["par"] == [] and data["oprettelsesposter"] == {}, f"{fil}: driverens felter er ikke tomme"
            # Codex-review af #786, fund 6: slægtskortet tilbyder kun slægter, importen selv har skrevet (S5: PERSON_FROM_PERSONA_SLAEGT_FREMMED
            # ellers). Fixturens andre importer har hver sin slægt med skema i samme kilde (pf-902, pf-904); de er ikke valgbare her.
            egen = psql("SELECT scenarie->>'slug' FROM public.udvaelg_test WHERE navn = '%s'" % navn).strip()
            assert {tuple(s["struktur_noegler"]) for s in data["slaegt"]} == {(egen,)}, f"{fil}: slægtskortet tilbyder fremmede slægter"
            # Hullerne, der vises før godkendelsen, er dækningsgatens: samme poster, samme markørregel og samme antal frie markører. Regnes for alle
            # fixturens importer uafhængigt af udvælgeren: gatens ægteskabsantal pr. post er markørerne, og forslagene trækkes fra pr. klausul.
            i_alt = vielser_i_alt = 0
            for n, imp in importer.items():
                svar = json.loads(psql(str(SCRIPTS / fil), "-v", f"import_id={imp}", "-v", f"actor={ACTOR}", "-v", "koersel=1"))
                h, kendt = {x["record_key"]: x for x in svar["huller"]}, svar["noegler"]
                gate = [x.split("|") for x in psql(f"SELECT record_key,art,antal FROM private.import_daekning('{imp}')").splitlines()]
                antal = {rk: int(a) for rk, art, a in gate if art == "aegteskab"}
                forslag = {x[0]: (int(x[1]), int(x[2])) for x in (l.split("|") for l in psql(
                    "SELECT r.record_key,sum(greatest(0,k.m-k.n)),sum(k.m) FROM private.source_record r JOIN private.source_record_anchor_current a ON a.source_record_id=r.id "
                    "AND a.decision_status='accepted' JOIN LATERAL (SELECT private.aegteskab_markoerer(c.verbatim_text) m,(SELECT count(*) FROM private.interpretation_current ic "
                    "JOIN private.interpretation_observation io ON io.interpretation_id=ic.id AND io.ordinal=1 AND io.evidence_role='supporting' AND io.observation_id=c.id "
                    "WHERE ic.predicate='relation.marriage' AND ic.status<>'rejected') n FROM private.clause_observation_current c WHERE c.occurrence_id=a.occurrence_id "
                    "AND c.clause_classification='record_text') k ON k.m>0 WHERE r.source_id=%d GROUP BY 1" % PROFIL["source_id"]).splitlines())}
                assert antal == {rk: m for rk, (_, m) in forslag.items() if rk in antal}, f"{n}: gatens markører"
                frie = {rk: forslag[rk][0] for rk in antal if forslag[rk][0]}
                assert {rk: sum(f["frie"] for f in x["forekomster"]) for rk, x in h.items() if x["forekomster"]} == frie, f"{n}: frie markører"
                assert {rk for rk, x in h.items() if x["uden_klausuler"]} == {rk for rk, art, _ in gate if art == "klausuler"}, f"{n}: poster uden klausuler"
                assert all(sum(bim.aegteskab_markoerer(k) for k in f["klausuler"]) >= f["frie"] for x in h.values() for f in x["forekomster"]), f"{n}: Pythons markørregel"
                i_alt += sum(frie.values())
                # Nøglerne, redaktørens svar kontrolleres mod: gatens poster, de samme frie markører (også 0) og de vielser, dækningen tæller som forslag.
                assert kendt["poster"] == sorted({rk for rk, art, _ in gate if art == "hovedpost"}), f"{n}: poster"
                assert {o: a for o, a in kendt["forekomster"].items() if a} == {f["occurrence_key"]: f["frie"] for x in h.values() for f in x["forekomster"]}, f"{n}: forekomster"
                egne = {x.split("|")[0]: x.split("|")[1] for x in psql(
                    "SELECT private.import_vielse_noegle(ic.id),r.record_key FROM private.interpretation_current ic JOIN private.interpretation_observation io ON "
                    "io.interpretation_id=ic.id AND io.ordinal=1 AND io.evidence_role='supporting' JOIN private.source_observation o ON o.id=io.observation_id JOIN "
                    "private.source_record_anchor_current a ON a.occurrence_id=o.occurrence_id AND a.decision_status='accepted' JOIN private.source_record r ON "
                    "r.id=a.source_record_id WHERE ic.source_id=%d AND ic.predicate='relation.marriage' AND ic.status<>'rejected'" % PROFIL["source_id"]).splitlines()}
                assert {v["noegle"]: v["poster"] for v in kendt["vielser"]} == {k: [rk] for k, rk in egne.items() if rk in kendt["poster"]}, f"{n}: vielser"
                vielser_i_alt += len(kendt["vielser"])
            assert i_alt > 0 and vielser_i_alt > 0, "fixturen har ingen frie markører eller ingen vielser"
            print(f"OK huller (frie markører i alt: {i_alt})")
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
    s8 = [e["grundlag"] for e in foer.values() if e["grundlag"]["boerneklausul"]]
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
    # (FAMILY_CREATE_BARN_PERSONA), så udvælgeren flager det, og byggeren udelader det.
    fk = next(e for e in uden["elementer"] if e["dependency_class"] == "family_create" and e["grundlag"]["record_key"] == noegle("fm-k"))
    assert [(b["record_key"], b["bundet"], b["egen"], b["fra_egen_post"]) for b in fk["grundlag"]["born"]] == [(noegle("fm-k1"), True, True, False)]
    # Klik-arkets review 23/12 (B37m rettet): barnet udelades (det står i kædens opgaver) i stedet for at stoppe S8 med kortet `klyngebarn`.
    udfald = bim.byg_family_create(fk, None, PROFIL)
    assert udfald is None if fk["grundlag"]["ordinal"] == 0 else udfald["born"] == [], udfald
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
    # S5's to krav til en post uden plads i stamtavlen og til enhver ny post, set før godkendelsen låses: en placering overhovedet, også en, der ikke er
    # accepteret, spærrer slægtskortet (PERSON_FROM_PERSONA_PLACERING), og en post med en person eller et narrativ i forvejen oprettes ikke (_PERSON_FINDES).
    # Randtilfældene sættes direkte (replica-rollen) og fjernes igen.
    def hoved():
        d = json.loads(psql(str(SCRIPTS / "udvaelg_godkendelse.sql"), "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}", "-v", "koersel=1"))
        return [x["record_key"] for x in d["slaegt"]], d["findes"]
    foer = hoved()
    rk = foer[0][0]
    rec = psql(f"SELECT id FROM private.source_record WHERE source_id={PROFIL['source_id']} AND record_key='{rk}'").strip()
    assert foer[1] == [], foer
    for hvad, saet, tilbage, ventet in (
            ("afvist placering", f"INSERT INTO private.source_record_placement(source_record_id,scheme_entry_id,header_observation_id) VALUES ('{rec}',-990999,gen_random_uuid())",
             f"DELETE FROM private.source_record_placement WHERE source_record_id='{rec}'", (foer[0][1:], [])),
            ("person i forvejen", f"INSERT INTO public.person_external_id(person_id,source_id,record_key) VALUES (-990998,{PROFIL['source_id']},'{rk}')",
             "DELETE FROM public.person_external_id WHERE person_id=-990998", (foer[0], [rk])),
            ("narrativ-kladde", f"INSERT INTO private.narrative_record_publication(narrative_id,source_record_id,record_label,citation_label) VALUES (-990997,'{rec}','','opdigtet')",
             "DELETE FROM private.narrative_record_publication WHERE narrative_id=-990997", (foer[0], [rk]))):
        psql("SET session_replication_role=replica; " + saet)
        try:
            nu = hoved()
        finally:
            psql("SET session_replication_role=replica; " + tilbage)
        assert nu == ventet, f"{hvad}: {nu}"
    assert hoved() == foer
    print("OK hovedgodkendelsens krav til posten")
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
    # Tillægsgodkendelsens udvælger: samme ægtefæller som gate B, bogens tekst til dødskortet, hovedpersonens nøgle og Pythons dødsgrundlag.
    # Udvælgeren læser kun, så den virker også uden serverens tillægsgren; hele trinnet prøves i test-import-tillaeg.py.
    tillaeg = str(SCRIPTS / "udvaelg_tillaeg.sql")
    for navn in ("godkendelse", "forud", "kaede", "accept"):
        kald = [tillaeg, "-v", f"import_id={importer[navn]}", "-v", f"actor={ACTOR}", "-v"]
        d = json.loads(psql(*kald, "koersel=1"))
        ru.valider_udvaelg("import_godkendelse", d, form="tillaeg")
        assert psql(*kald, "koersel=1") == psql(*kald, "koersel=1") and json.loads(psql(*kald, "koersel=7"))["koersel"] == 1, navn
        e = json.loads(psql(eksport, "-v", f"import_id={importer[navn]}", "-v", f"actor={ACTOR}", "-v", "led=B"))
        egne = [a["persona_key"] for a in d["aegtefaeller"]]
        assert egne == sorted(egne) and egne == ([] if e.get("tom") else sorted(p["persona_key"] for p in e["input"]["personas"])), f"{navn}: gate B"
        for a in d["aegtefaeller"]:
            g = a["doedsgrundlag"]
            assert g["graense"] == 1800 and bim._doedsgrundlag_ens(g), f"{navn}: dødsgrundlaget er ikke Pythons"
            assert all(v["klausul"].strip() and v["hovedperson"] == a["persona_key"].split("#")[0] for v in a["vielser"]), f"{navn}: vielserne"
        assert (d["base"] is None) == (navn == "godkendelse") and bool(egne) == (navn != "accept"), navn   # ingen hovedgodkendelse endnu
        print(f"OK udvaelg_tillaeg.sql ({navn}): {len(egne)}")
    # Codex' slutreview, fund 6: led B er i begge udvælgere præcis de personaer, serverens tillægsgren tager imod. Randtilfældene kan en normal
    # skrivning ikke lave, så de sættes direkte (replica-rollen springer triggerne over) og fjernes igen.
    def led_b():
        e = json.loads(psql(eksport, "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}", "-v", "led=B"))
        d = json.loads(psql(tillaeg, "-v", f"import_id={importer['godkendelse']}", "-v", f"actor={ACTOR}", "-v", "koersel=1"))
        return [] if e.get("tom") else sorted(p["persona_key"] for p in e["input"]["personas"]), [a["persona_key"] for a in d["aegtefaeller"]], d["udeladt"]
    fuld = led_b()
    assert fuld[0] == fuld[1] and fuld[0], fuld
    pk = fuld[0][0]
    pid = psql(f"SELECT id FROM private.source_persona WHERE source_id={PROFIL['source_id']} AND persona_key='{pk}'").strip()
    raekke = "(source_persona_id,canonical_person_id,decision_status,version,evidence)"
    for hvad, saet, tilbage in (
            ("spouse-mention nr. 2", f"UPDATE private.source_persona_mention SET ordinal=2 WHERE persona_id='{pid}' AND ordinal=1",
             f"UPDATE private.source_persona_mention SET ordinal=1 WHERE persona_id='{pid}' AND ordinal=2"),
            ("foreslået identitet", f"INSERT INTO private.source_persona_identity{raekke} VALUES ('{pid}',NULL,'proposed',1,'{{}}')",
             f"DELETE FROM private.source_persona_identity WHERE source_persona_id='{pid}'"),
            ("identitetshændelse", f"INSERT INTO private.source_persona_identity_event{raekke} VALUES ('{pid}',NULL,'proposed',1,'{{}}')",
             f"DELETE FROM private.source_persona_identity_event WHERE source_persona_id='{pid}'")):
        psql("SET session_replication_role=replica; " + saet)
        try:
            nu = led_b()
        finally:
            psql("SET session_replication_role=replica; " + tilbage)
        assert nu == (fuld[0][1:], fuld[0][1:], fuld[2] + 1), f"{hvad}: gate B har {pk in nu[0]}, tillægget {pk in nu[1]}, udeladt {nu[2]}"
    assert led_b() == fuld
    print(f"OK led B's prædikat (udeladt i forvejen: {fuld[2]})")
    # maalperson_kontrol.sql: levende, uafklarede og ukendte personer afvises, før en godkendelse med kort_samme fryses.
    # `skjulte` (private eller staged afdøde) afvises i begge led. Rigtige rækker, for reglen læser public.person.
    # En nyligt død (990957) er skjult for gæster, men må stadig knyttes (#909).
    replica = "SET session_replication_role=replica; "
    psql(replica + "INSERT INTO public.person(id,staged,levende,privat) VALUES (990951,false,false,false),(990952,false,true,false),(990953,false,NULL,false),"
         "(990955,false,false,true),(990956,true,false,false),(990957,false,false,false)")
    psql(replica + "INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (990957,'person',990957,'død'); INSERT INTO public.assertion(id,target_type,target_id,"
         "date_min,date_max) VALUES (990957,'fact',990957,current_date,current_date); INSERT INTO public.conclusion(id,target_type,target_id,valgt_assertion_id,status) "
         "VALUES (990957,'fact',990957,990957,'afklaret')")
    try:
        assert psql("SELECT public.person_offentlig(990957)").strip() == "f"
        maal = json.loads(psql(str(SCRIPTS / "maalperson_kontrol.sql"), "-v", "personer=[990951,990952,990953,990954,990955,990956,990957,990951]"))
        assert maal == {"ikke_afdoede": [990952, 990953, 990954], "skjulte": [990955, 990956]}, maal
    finally:
        psql(replica + "DELETE FROM public.conclusion WHERE id=990957; DELETE FROM public.assertion WHERE id=990957; DELETE FROM public.fact WHERE id=990957; "
             "DELETE FROM public.person WHERE id BETWEEN 990951 AND 990957")
    assert json.loads(psql(str(SCRIPTS / "maalperson_kontrol.sql"), "-v", "personer=[]")) == {"ikke_afdoede": [], "skjulte": []}
    print("OK maalperson_kontrol")
    # Statistikken før dækningen: listen er præcis basistabellerne bag private.import_daekning, og en rolle uden ejerskab stopper.
    analyse = SCRIPTS / "rygrad_analyse.sql"
    bag = psql("""WITH RECURSIVE f AS (SELECT DISTINCT to_regclass(m[1])::oid AS o FROM pg_proc p, regexp_matches(p.prosrc, '((?:private|public)[.][a-z_]+)', 'g') m
                   WHERE p.oid = 'private.import_daekning(uuid)'::regprocedure),
                 r AS (SELECT o FROM f WHERE o IS NOT NULL UNION SELECT d.refobjid FROM r JOIN pg_rewrite w ON w.ev_class = r.o
                        JOIN pg_depend d ON d.objid = w.oid AND d.classid = 'pg_rewrite'::regclass AND d.refclassid = 'pg_class'::regclass)
                 SELECT string_agg(n.nspname || '.' || c.relname, ' ' ORDER BY c.relname) FROM r JOIN pg_class c ON c.oid = r.o AND c.relkind = 'r'
                   JOIN pg_namespace n ON n.oid = c.relnamespace""").split()
    liste = analyse.read_text(encoding="utf-8").split("string_to_array('", 1)[1].split("'", 1)[0].split()
    assert sorted(liste) == sorted(bag), f"rygrad_analyse.sql: {sorted(set(liste) ^ set(bag))}"
    assert json.loads(psql(str(analyse))) == {"analyseret": len(bag)}
    r = subprocess.run(["psql", "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c", "BEGIN; GRANT USAGE ON SCHEMA private TO authenticated; SET ROLE authenticated",
                        "-f", str(analyse)], capture_output=True, text=True)
    assert r.returncode != 0 and "ANALYSE_RETTIGHED_MANGLER" in r.stderr, r.stderr
    print("OK rygrad_analyse")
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
    # boerneklausul_kontrol.sql: S8's eget opslag, før godkendelsen fryses. De familier, serveren har skrevet, har deres klausul; ellers siges grunden.
    kontrol = str(SCRIPTS / "boerneklausul_kontrol.sql")
    en = {g["record_key"]: {"record_key": g["record_key"], "persona_key": g["foraelder_persona_key"], **g["boerneklausul"]} for g in s8}
    fejl = lambda *k: {x["record_key"]: x["grund"] for x in json.loads(psql(kontrol, "-v", f"import_id={kaede}", "-v", "klausuler=" + json.dumps(k)))["fejl"]}  # noqa: E731
    a = en[noegle("fm-a")]
    assert fejl(*en.values()) == {} and fejl() == {}
    fremmed = {**a, "persona_key": s8[0]["born"][0]["persona_key"]}
    assert fejl({**a, "char_to": 100000}) == {a["record_key"]: "ukendt"} and fejl(fremmed) == fejl({**a, "occurrence_key": "findes-ikke"}) == {a["record_key"]: "fremmed"}
    print("OK boerneklausul_kontrol", len(en))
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
