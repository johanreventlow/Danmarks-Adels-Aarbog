# Ny udgave i klassisk form (Bardenfleth, DAA 1948), plan B: databaseudkast

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ét afprøvet SQL-udkast med D1-D9, der lader en opdigtet slægt i klassisk form gå fra importens start til aktivering, skjul og fortrydelse i en syntetisk testbase.

**Architecture:** Udkastet er én selvstændig fil oven på `schema.sql`. Nye regler er søsterfunktioner; ændrede funktioner vælger mellem gammel og ny regel ud fra profilen eller en ny disposition. Et script bygger en engangsklynge, kører 7b's tests før og efter udkastet og sammenligner.

**Tech Stack:** PostgreSQL 17, plpgsql, psql, Bash/Python til prøvescriptet.

**Spec:** [`docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md`](../specs/2026-12-24-ny-udgave-bardenfleth-design.md), afsnit 4, 5 og 8. De egne filer er plan A.

**Kobling til roadmap:** forberedelse af næste slægt efter 7b; værdikædeled personer → familier → aktivering. Erstatter ingen eksisterende arbejdsgang.

## Global Constraints

- Ingen forbindelse til prod. Kun en engangsklynge, som prøvescriptet selv opretter på en ledig lokal port, aldrig 5432. Arvede `PG*`-variabler fjernes, før `psql` kaldes.
- Intet flyttes til `schema.sql`, `db-migrations.sql`, `db-rls.sql` eller `db-verify.sql`. Det sker først efter 7b's import i prod og projektejerens særskilte ja.
- Uden profilvalg eller ny disposition er enhver sha, kvittering og fejlkode uændret.
- 7b's testfiler og fixturer ændres ikke. Eneste tilladte forskel efter udkastet er de md5-pins, opgave 9 navngiver.
- Ingen nye tabeller og ingen nye rettigheder til `anon`. Nye `private`-funktioner: `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`. Den nye `red_*`-funktion får præcis samme rettigheder som `red_apply_reimport_family_create`.
- Alle funktioner sætter `search_path` som den funktion, de er søster til.
- Testdata er opdigtede; navne genbruges fra `tests/sql/import-kontrol/`.
- Udkastet må ikke nævne slægt eller udgave.
- Commits: Conventional Commits på dansk, én pr. opgave, uden attribution.

## Review Focus

1. En person med dødskryds, der hører til ægtefællen: må ikke blive offentlig (opgave 2, `uafklaret_doed_kraever_kort`).
2. Anden aktivering efter et skjul, når én person er levende: samme resultat som første (opgave 3, `levende_skjul_aktiver_igen`).
3. En import uden de nye valg, der alligevel skriver `samme_som`: afvises stadig (opgave 8, `samme_som_uden_skriver_afvises`).
4. Fortrydelse, når importens person er forbundet med en person, der fandtes i forvejen: den gamle person er uændret (opgave 8, `fortryd_bevarer_eksisterende_person`).
5. Et sent »ja« til andet ægteskab, efter at børnene er skrevet: afvises, før noget flyttes (opgave 5, `sent_ja_flytter_ikke_barn`).

## Filer

| Fil | Ansvar |
|---|---|
| `docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql` | hele udkastet, afsnit D1-D9 i afhængighedsorden |
| `docs/evidensbaseret-genimport/ny-udgave/README.md` | hvad udkastet ændrer, pinlisten, og hvad der skal følge med ved indførelsen |
| `tests/sql/test-ny-udgave-klassisk.sql` | tests i grupper (`-v gruppe=<navn>`) |
| `tests/sql/import-kontrol/klassisk-fixture.sql` | profil og opdigtede poster til grupperne |
| `tools/ny-udgave/proev_udkast.py` | engangsklynge, før- og efterkørsel, sammenligning |
| `tools/ny-udgave/opret-kilde.sql` | kilderækken (spec pkt. 1) |

Testfilen skrives på `tests/ikke-i-ci.txt` med grunden »kræver udkastet docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql, som ikke er i schema.sql; køres af tools/ny-udgave/proev_udkast.py«.

## Profilvalg og dispositioner

| Navn | Sted | Værdi | Bruges af |
|---|---|---|---|
| `doedsregel_version` | `writer_config` | `2`; kræver `doedsgraense` | D1 |
| `kan_leve` | `writer_config` | `true` | D2 |
| `forslag_ophav` | `writer_config` | `"menneske"` | D4 |
| `uafklarede_forslag` | `writer_config` | `true` | D4 |
| `mor_af_overskrift` | `writer_config` | `true` | D5 |
| `vielsesform` | kolonne på `private.relation_persona_profile` | `'moderne'` (default) eller `'klassisk'` | D5, D7 |
| `samme_person` | `creation_import_disposition.art` | nøgle = postens `record_key` | D8 |
| `vielse_konfidens` | `creation_import_disposition.art` | nøgle = vielsens forekomstnøgle; `{"konfidens": …}` | D9 |

---

### Task 1: Prøvescript, tom ramme og kilderække

**Files:** Create: `tools/ny-udgave/proev_udkast.py`, `tools/ny-udgave/opret-kilde.sql`, `docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql` (kun `validate_reimport_writer_config` og kolonnen `vielsesform`), `tests/sql/test-ny-udgave-klassisk.sql`, `tests/sql/import-kontrol/klassisk-fixture.sql`. Modify: `tests/ikke-i-ci.txt`.

**Interfaces:**
- Produces:
  - `proev_udkast.py [--gruppe NAVN …] [--fuld]`. Uden `--fuld`: byg basen (`tests/sql/evidence-promotion-bootstrap.sql` → `schema.sql` → `db-rls.sql` → `db-migrations.sql` ×2 → `db-rls.sql`), læg udkastet på, og kør de nye grupper. Med `--fuld`: kør desuden alle `psql`-linjer i `.github/workflows/ci.yml`, der peger på `tests/sql/test-import-*.sql`, og `db-verify.sql` både før og efter (linjerne læses af filen, så listen ikke kan blive forældet). Exit 1, hvis noget er rødt i en af kørslerne.
  - `private.validate_reimport_writer_config` godtager de fem nye nøgler med præcis de værdier, tabellen nævner; ellers `false`.
  - `opret-kilde.sql` med `-v import_key= -v titel= -v udgave= -v aar= -v sidekort_fil=`; skriver én række med `slags='DAA-udgave'`, `ekstern=false` og udskriver id'et. Findes nøglen med samme indhold, ændres intet; med andet indhold: `KILDE_FINDES_MED_ANDET_INDHOLD`.

`--fuld` dækker alle linjer i `ci.yml`, der kører `tests/sql/test-import-*.sql`, `test-creation-import*.sql` eller en Python-test mod en base. I efterkørslen bruges midlertidige kopier af `db-verify.sql` og de testfiler, der pinner md5: pinlistens gamle værdier er erstattet af de nye, og den nye `red_*`-funktion er føjet til listerne. **Alt** skal være grønt i begge kørsler. En pin, der ikke står i pinlisten, gør kørslen rød; det gør en linje i pinlisten, der ikke blev brugt, også.

Klyngen genbruger opstarten i `tools/ci-lokalt/ci_lokalt.py` (TCP på en ledig port). Scriptet sætter selv `PGHOST`, `PGPORT`, `PGUSER` og `PGPASSWORD` til klyngen, fjerner alle andre `PG*`-variabler og nægter at køre på port 5432. Grupperne køres parallelt i hver sin kopi af basen (`CREATE DATABASE … TEMPLATE`), højst fire ad gangen.

- [ ] **Step 1: Skriv gruppen `profil`:** hver ny nøgle godtages med gyldig værdi og afvises med `false`, tekst, `null` og ukendt version; en gammel profil giver samme svar som før; `vielsesform` er `'moderne'` for alle eksisterende rækker. Skriv gruppen `kilde`: opret, genkør uden ændring, afvis andet indhold, afvis ugyldigt sidekort.
- [ ] **Step 2: Kør `python3 tools/ny-udgave/proev_udkast.py --gruppe profil --gruppe kilde`; fejler, fordi nøglerne er ukendte**
- [ ] **Step 3: Skriv script, udkastets første afsnit og kildescriptet**
- [ ] **Step 4: Kør igen; begge grønne. Kør `--fuld`;** eneste forskel er pinnen på `validate_reimport_writer_config`
- [ ] **Step 5: Commit** `feat(genimport): prøvebase og ramme til databaseudkast for ældre udgaver`

### Task 2: D1 dødsregel version 2, D2 `kan_leve` og D4 forslagets ophav

**Files:** Modify: `udkast-klassisk.sql`, `test-ny-udgave-klassisk.sql`, `klassisk-fixture.sql`.

**Interfaces:**
- `private.persona_liv_v2(p_persona uuid) RETURNS TABLE(aar integer[], foedselsaar integer[], faktum boolean)`; negative år er uafklarede, som i `persona_aar_og_faktum`.
- `private.person_from_persona_grundlag_v2(p_persona_key text, p_aar integer[], p_foedselsaar integer[], p_faktum boolean, p_graense integer) RETURNS jsonb` med samme nøgler som version 1. Den kanoniske tekst, der hashes, er `{"aarstal","doedsfaktum","foedselsaar","graense","persona_key","regel":2}`, og uafklarede år står i `aarstal_uafklaret` og `foedselsaar_uafklaret`, når de findes.
- `private.doedsgrundlag_for_persona(p_persona uuid, p_writer_config jsonb) RETURNS jsonb`: vælger version. Kaldes af `red_apply_reimport_person_from_persona`, `red_apply_reimport_spouse_create` og `check_import_regel`, så de aldrig kan bruge hver sin.
- D2: kortets svar `{"valg":"kan_leve","grundlag_sha256":…}` og payloadens `{"basis":"kort","noegle":…,"valg":"kan_leve"}`. Personen skrives `levende=true, privat=true`. `red_apply_reimport_import_godkendelse` lukker formen for `doedsgrundlag` til `afdoed` eller, med profilvalget, `kan_leve`, når importens profil har mindst ét af de nye valg; ellers er kontrollen som i dag.
- D4: med `uafklarede_forslag` skal hovedpersonens claims om fødsel, død og begravelse have nøglen `uafklaret` (`true`/`false`), og andre må; mangler den, afvises posten. `doedsregel_version` kræver `uafklarede_forslag` eller `forslag_ophav`. En claim med `true` skrives med `status='unresolved'`, `decided_by` = batchens redaktør med navn og tidspunkt og `decision_evidence={"regel":"livskrydstjek-v1"}`, som `interpretation_decision_audit_check` kræver. Med `forslag_ophav="menneske"` skrives `derivation_kind='human_judgement'` og `method='haandindtastning'` (kolonnen `method` er fri tekst).

Dødsreglen, version 2: opfyldt, når (a) der er et afklaret dødsfaktum, eller (b) mindst ét afklaret fødselsår ≤ grænsen og intet fødselsår, heller ikke uafklaret, > grænsen, eller (c) version 1 er opfyldt.

- [ ] **Step 1: Skriv testene.** Gruppen `doedsregel` (grænse 1800 i fixturen):

| Test | Fødsel | Andre år | Dødsfaktum | Version 1 | Version 2 |
|---|---|---|---|---|---|
| `doed_efter_graensen` | 1790 | 1850 | ja | nej | ja |
| `foedt_foer_uden_doed` | 1790 | 1830 | nej | nej | ja |
| `foedt_efter` | 1810 | – | nej | nej | nej |
| `to_foedselsaar_uenige` | 1790, 1810 | – | nej | nej | nej |
| `uafklaret_senere_foedselsaar` | 1790, (1810) | – | nej | nej | nej |
| `uafklaret_doed_kraever_kort` | – | – | (ja) | nej | nej |
| `ingen_oplysninger` | – | – | nej | nej | nej |

Desuden: `v1_sha_uaendret` mod vektorerne i `test_person_from_persona.py`; `sha_skifter_med_version`; `kald_bruger_samme_version` (S5, S6 og `check_import_regel` giver samme sha for samme persona); `binding_kraever_registreret_doed`.

Gruppen `kan_leve`: `oprettes_levende_og_privat`; `uden_profilvalg_afvises`; `forkert_sha_afvises`; `kan_leve_paa_opfyldt_regel_afvises`; `anon_og_medlem_ser_intet` (personer, fakta, familier, biografier og koordinater: 0 rækker); `aegtefaelle_kan_ikke_faa_kan_leve`. Gruppen `ophav`: `menneske_maerkes`, `uafklaret_kraever_profilvalg`, `uafklaret_har_afgoerelsesspor`, `model_er_uaendret`.

- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv D1, D2 og D4 i udkastet**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Læg dødsreglens syv rækker som delt vektor** i `tests/fixtures/doedsregel-v2.json`, læst af SQL-gruppen; Python-tvillingen bygges, når `build_import_manifest.py` er fri
- [ ] **Step 6: Commit** `feat(genimport): udkast til dødsregel 2, svaret kan leve og forslagets ophav`

### Task 3: D3 aktivering med en levende person

**Files:** som opgave 2.

**Interfaces:** `red_apply_reimport_import_activate` springer en kladde over, når personen har `levende=true AND privat=true`, og en af importens profiler har `kan_leve`. Uden profilvalget ruller aktiveringen tilbage som i dag. Kvitteringen får `sprunget_over: <antal>`, kun når antallet er over 0.

- [ ] **Step 1: Skriv gruppen `aktivering`:** `levende_springes_over` (kladden består uudgivet; de andre udgives); `uden_profilvalg_ruller_tilbage`; `kun_levende_stopper` og `kun_privat_stopper` (ruller helt tilbage som i dag); `kvittering_uaendret_uden_levende` (byte-ens); `levende_skjul_aktiver_igen`; `fortryd_efter_levende`; `anon_efter_aktivering` (0 rækker om den levende).
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv D3**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Commit** `feat(genimport): udkast til aktivering af en slægt med nulevende`

### Task 4: D6 flok-henvisning og D7 klassisk vielsesform

**Files:** som opgave 2.

**Interfaces:**
- `private.relation_child_ref_flok(p_raw text) RETURNS jsonb`: `{"form":"flok","count":null,"sex":null|"mand"|"kvinde","uncertain":bool,"gen_local":int,"gen_through":null,"section":"II","nr_from":null,"nr_to":null}`; `NULL`, når teksten ikke er på formen. Børn:, Sønner:, Døtre:, Søn:, Datter: efterfulgt af »<ordenstal> Slægtled« og et romertal, der må mangle. Ældre skrivemåder af ordenstal (»Ottende«, »Syvende«, »Tolvte«) og store bogstaver læses.
- `private.foraeldre_par_vaerdi_ok(jsonb)`: `form` må kun være `"flok"`, og `count: null` kræver den.
- `private.aegteskab_markoerer_klassisk(p_tekst text) RETURNS integer` og `private.kildens_vielsesform(p_source_id bigint) RETURNS text`; `import_daekning` vælger efter kilden.
- `private.relation_book_ordinal_klassisk(p_raw text) RETURNS integer`; `write_relation_persona` vælger efter kilden.

- [ ] **Step 1: Skriv testene.** Gruppen `flok`: hver form ovenfor; »?« giver `uncertain=true`; »Børn:« uden henvisning giver `NULL`; en henvisning med nummer giver `NULL` her og uændret svar i `relation_child_ref`; `count: null` uden `form` afvises. Gruppen `vielsesform`:

| Tekst (opdigtet) | Moderne | Klassisk |
|---|---|---|
| »Gift 1° 4 Maj 1860 m. A. B.; 2° 5 Juni 1870 m. C. D.« | som i dag | 2 |
| »1602 g. m. A. B.« | som i dag | 1 |
| »g. sst. m. A. B.« | som i dag | 1 |
| »Gift m. A. B. (g. 1° m. E. F.)« | som i dag | 1 |
| »Gift m. A. B. (g. 1° m.« og »E. F.) † 1700« i to klausuler | som i dag | 1 og 0 |

`moderne_uaendret`: for alle vielsestekster i 7b's fixturer giver `import_daekning` samme rækker før og efter.
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv D6 og D7.** En parentes, der er åben ved klausulens slutning, tælles som parentes til slutningen; en `)` uden åbning lukker teksten foran.
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Mål lokalt mod de 53 vielser** gennem engangsklyngen (kun antal): posternes tekst sendes som parametre fra et script, og intet skrives i basen
- [ ] **Step 6: Commit** `feat(genimport): udkast til flok-henvisning og klassisk vielsesform`

### Task 5: D5 mor pr. barn

**Files:** som opgave 2.

**Interfaces:**
- Payloadens børn får med profilvalget nøglen `overskrift` pr. barn: `{"observation_id": uuid, "nummer": int|null}`; observationen er `header_aegteskab` over barnets post.
- `private.barn_ordinal_af_overskrift(p_aegteskaber jsonb, p_nummer integer, p_navn text) RETURNS integer`: `p_aegteskaber` er `[{"ordinal","valg","bogens_nummer","navn"}]`. Nummer 1 svarer til bogens 1 eller til den ene uden nummer, når en anden har 2. Efternavnet i overskriften skal stå i ægtefællens navn. Uden nummer: resultatet af `family_barn_ordinal(p_aegteskaber)`. Ikke præcis ét match, eller vielsens valg er ikke `familie`: 0. Serveren læser selv overskriften af barnets placering; payloaden skal svare til den (`FAMILY_CREATE_OVERSKRIFT`).
- `red_apply_reimport_family_create` kontrollerer hvert barns ordinal for sig med profilvalget; samme `ref` må bruges af flere familier, og hver families fortolkning nævner kun dens egne børn.
- `import_godkendelse_tillaeg` afviser med `IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET`, når svaret ville ændre ordinal for et barn, der har en skrevet familie.

- [ ] **Step 1: Skriv gruppen `mor`:** `boern_af_begge_aegteskaber` (én flok, to familier, rigtig mor); `foerste_uden_nummer`; `overskrift_mangler_bruger_dagens_regel`; `ukendt_nummer_bruger_dagens_regel`; `vielse_ikke_familie_bruger_dagens_regel`; `barn_i_forkert_familie_afvises` (`FAMILY_CREATE_BARN_FAMILIE`); `fremmed_overskrift_afvises` (observation fra en anden forekomst); `kilden_vises_pr_familie`; `sent_ja_flytter_ikke_barn`; `sent_ja_uden_flytning_godtages`; `uden_profilvalg_uaendret` (vektorerne i `familie-barn-ordinal.json`).
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv D5**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Commit** `feat(genimport): udkast til mor pr. barn efter bogens overskrift`

### Task 6: D9 konfidens på en vielse

**Files:** som opgave 2.

**Interfaces:** art `vielse_konfidens`, værdi `{"konfidens":"sandsynlig"|"formodet"}` (`omstridt` giver ingen kildebinding og kan ikke skrives som familie), kræver vielsens egen disposition `{"valg":"familie"}`. `family_create` sætter den på hovedpersonens partnerrække, `family_marriage` på ægtefællens, også når rækken udskydes med `udskyd_partner`. Uden disposition: `NULL` som i dag.

- [ ] **Step 1: Skriv gruppen `konfidens`:** `begge_partnere_faar_konfidens`; `udskudt_partner_faar_konfidens_ved_aktivering`; `uden_disposition_null`; `ukendt_vaerdi_afvises`; `uden_vielse_afvises`; `barnets_konfidens_roeres_ikke`; `skjul_og_aktiver_bevarer`.
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv D9**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Commit** `feat(genimport): udkast til usikkerhed på en vielse`

### Task 7: D8 registrering af operationen `samme_som`

**Files:** som opgave 2.

**Interfaces:** `samme_som` tilføjes i CHECK'en på `reimport_event.operation`, `validate_reimport_authorization_payload`, `red_finalize_reimport` og `red_reimport_batch_result`, efter samme mønster som `family_marriage`. `identity_mutation_generation` beholder klassen `aldrig`. `private.creation_import_capture` lader kun en UPDATE af den tabel passere, når den transaktionslokale indstilling `app.import_samme_som` er lig batchens id; ændringen kommer ikke på skrivelisten. Skriveren (opgave 8) sætter indstillingen lige før sin ene INSERT og tømmer den lige efter. Enhver anden vej får `IMPORT_TABEL_FORBUDT` som i dag, også senere i samme transaktion. Begrundelsesteksten i `creation_import_tabelklasse()` rettes til den nye brug.

- [ ] **Step 1: Skriv gruppen `samme_som_ramme`:** `antal_kontrolleres` (forventet 1, skrevet 0 → afvist); `gammelt_antalsobjekt_uaendret` (resultatet uden nøglen er byte-ens); `samme_som_uden_skriver_afvises` og `ikke_samme_som_afvises` (direkte INSERT under en import: `IMPORT_TABEL_FORBUDT`, også når indstillingen har en anden batchs id); skjul og fortryd af en almindelig import er uændret (7b's egne tests under `--fuld`).
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv rammen**
- [ ] **Step 4: Kør `--fuld`; grøn, bortset fra de pins, opgaven ændrer**
- [ ] **Step 5: Commit** `feat(genimport): udkast til operationen samme_som i importen`

### Task 8: D8 skriveren

**Files:** som opgave 2.

**Interfaces:**
- Disposition `samme_person`: nøgle = aliaspostens `record_key`; værdi `{"maal":"post","record_key":…,"begrundelse":…}` eller `{"maal":"person","begrundelse":…}` med `person_id` i kolonnen. `person_id` tillades for arten i tabellens CHECK og i godkendelsen.
- `public.red_apply_reimport_samme_som(p_batch_id uuid, p_element_id text, p_payload jsonb) RETURNS jsonb`; element `samme-som:<record_key>`; payload `{"record_key","source_id"}`. Serveren finder selv begge personer. Kvittering: `{"status":"oprettet"|"genbrugt","alias_id","objekt_id","relation_id"}`. En godkendt, men ikke skrevet forbindelse er et hul i `import_daekning`.
- Skriver `relation`, `assertion` (kildebundet til aliasets post, begrundelsen som tekst), `citation` og `conclusion` (`afklaret`). Retningen er alias → mål; er målet selv et alias, bruges gruppens kanoniske person.
- Fejlkoder: `SAMME_SOM_IMPORT_KRAEVET`, `SAMME_SOM_ISOLATION`, `SAMME_SOM_DISPOSITION_MANGLER`, `SAMME_SOM_PERSON_MANGLER`, `SAMME_SOM_IKKE_AFDOED`, `SAMME_SOM_PRIVAT`, `SAMME_SOM_MODSAGT` (parret er markeret `ikke_samme_som`).
- Rækkefølgen i kæden: efter at begge personer er oprettet, og før aktivering.

- [ ] **Step 1: Skriv gruppen `samme_som`:** `direkte_insert_efter_skriveren_afvises` (samme transaktion, efter en gyldig hændelse); `to_poster_i_samme_import`; `post_og_eksisterende_person`; `maal_er_alias_bruger_kanonisk`; `levende_afvises`; `privat_afvises`; `modsagt_afvises`; `genafspilning_samme_kvittering`; `ikke_synlig_foer_aktivering` (som anon); `synlig_efter_aktivering`; `fortryd_bevarer_eksisterende_person` (rækker for den gamle person og hendes familier byte-ens før import og efter fortrydelse; tælleren i `identity_mutation_generation` er undtaget); `vindue_lukkes_ikke_af_skriveren`; `samtidig_red_samme_som_venter` (to sessioner).
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv skriveren**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Commit** `feat(genimport): udkast til samme person i to poster eller udgaver`

### Task 9: Opdigtet slægt hele vejen, pinliste og overdragelse

**Files:** Modify: `test-ny-udgave-klassisk.sql`, `klassisk-fixture.sql`. Create: `docs/evidensbaseret-genimport/ny-udgave/README.md`.

- [ ] **Step 1: Skriv gruppen `ende_til_ende`.** Én import med: en levende; en forælder med to ægteskaber og børn af begge; dubletten `4a`/`4b`; en post uden nummer; en ældre følge på to led med konfidens `sandsynlig`; én person på to poster; én post, der er samme person som en eksisterende; en vielse med konfidens. Krav: dækning uden huller → `red_import_skrevet` → aktivér → skjul → aktivér → fortryd. Efter fortrydelsen er basen som før (`nettoeffekt.sql`).
- [ ] **Step 2: Kontrollér synligheden** for anon og medlem i hver tilstand: 0 rækker om den levende; slægtskabssøgningen finder vejen gennem den person, der står på to poster
- [ ] **Step 3: Kør `--fuld`.** Skriv i README pinlisten: hver funktion med gammel md5, ny md5 og opgave. Scriptet kræver, at forskellen før/efter er præcis den liste
- [ ] **Step 4: Skriv resten af README:** hvad der gælder alle importer (formkontrollen i D6, D8's ramme); hvilke Python- og SQL-filer der skal følge med; de tre lister for den nye `red_*`-funktion; kravet fra 7b-sessionen om prøve på en frisk kopi, hvis DDL'en kommer inden for deres 14 dage; at blokken skal ind i `schema.sql` og `db-migrations.sql` med endelige kroppe
- [ ] **Step 5: Kør lokal CI** (`python3 tools/ci-lokalt/ci_lokalt.py`); grøn. Den kører uden udkastet og viser kun, at repoet er uskadt; beviset for udkastet er `--fuld`
- [ ] **Step 6: Commit** `docs(genimport): overdragelse af databaseudkastet for ældre udgaver`

## Uden for planen

Python-tvillinger og kædefiler, der er låst indtil PR #872 og 7b's import (listen står i specens afsnit 5). DDL i prod, profilregistrering og prøveimport.
