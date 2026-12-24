# Task 20 — delplan (7b L1b PR 4, gren `feat/7b-l1b-kaede`)

Skrevet 2026-12-20 efter læsning af planen (linje 1-206, 1031-1071), `pr2-afgoerelser.md`, `pr3-afgoerelser.md`,
`pr4-handoff.md` (ligger kun på grenen `origin/docs/7b-pr4-handoff`, ikke på `main`), `schema.sql` og scripts.
Forkortelser: `ric` = `run_import_chain.py`, `bim` = `build_import_manifest.py`, `ap` = `afgoerelsespakke.py`,
`rp` = `reimport_profile.py`, `R` = `apply_reimport_helpers.R`. Udgangspunkt: 318 tests grønne i de berørte filer.

## 0. Konklusion

Task 20 kan bygges som Python + pytest, så de 8 navngivne tests er grønne, og porten selv laver eksporten. Men
**kørselsrækkefølgen i planen kan ikke køres mod databasen, som den står i prod**, og kæden kan derfor ikke nå
`red_import_skrevet` i Task 21 uden tre ting, der ligger uden for »ren Python«:

- **F1 (blokerer, kræver DDL eller en ny afgørelse).** Der er præcis én godkendelse pr. kørsel, og den bærer alle
  dispositioner. En anden payload i samme kørsel giver `IMPORT_GODKENDELSE_DRIFT` (`schema.sql:31272-31279`), og
  hver writer læser »den nuværende kørsels godkendelse« (`31923`, `33123`). Led B's identitetsvalg kan ikke stå i
  den: `spouse_create` kræver rækken `art='identitet'`, `ny_person` for ægtefællens persona (`33166-33168`),
  led B's eksport kræver, at relationspersonaerne findes (`kandidatgate_eksport.sql:17-19`), relationspersonaer
  kræver hovedpersonens accepterede identitet (`22365-22367`), og S5 kræver godkendelsen (`31923-31924`). Ringen
  kan ikke brydes i Python. Det samme gælder ægtefællernes dødsgrundlagskort.
- **F2 (R, ikke DDL; uprøvet mod databasen).** R-runneren kender ikke klassen `relation_persona` eller tællingen
  `relation_personas` (`R:306-311`, `R:262-303`). Den eneste vej i dag er `relation_persona_apply.sql`, som bruger
  `red_begin_reimport` uden for importen (linje 50). Så kommer personaen ikke på skrivelisten, og
  `kraev_egen_persona` afviser den (`schema.sql:31111-31120`). Ingen test har kørt `red_apply_reimport_relation_persona`
  i en importbatch (rygrad-testen indsætter personas direkte, `test-import-rygrad.sql:50`).
- **F3 (udvælgerne findes ikke).** Byggerne tager et færdigt `grundlag`, men intet læser databasen og laver det.
  Der findes kun `foraeldre_par_eksport.sql` og `kandidatgate_eksport.sql`. Hvert L1b-trin kræver en læsning efter
  det forrige trin (fx `interpretation_key` + `version` til accept, `schema.sql:31624-31628`;
  `source_record_placement_id` til S5, `bim:527-531`). Det er ca. 10 SQL-udvælgere og er den største del af arbejdet.

Derudover afviger koden fra planteksten fire steder (afsnit 5: Å3-Å6). Delplanen bygger det, der kan bygges nu,
og lader F1-F3 stå som åbne spørgsmål med en anbefaling.

## 1. Kørselsrækkefølgen trin for trin

»Kæden« er i dag kun L1a: S0-S4 i en hash-bundet kædefil, S3 kontrolleret som replay (`ric:443-478`) og porten
(`ric:632-665`). Ingen L1b-klasse er registreret (`bim:1131-1166`). Autorisationer udstedes af et menneske
(service_role, `R:813-829` udsteder kun i `--dry-run`) og skrives i kørselskopien; det ændrer Task 20 ikke.

| # | Trin | Klasse / kald | Element-id (server) | Findes | Mangler |
|---|---|---|---|---|---|
| 1 | S3 | `interpretation_proposal`, to batches uden for kæden; kæden kræver `already_applied` | `interpretation-proposal:` | ja (`ric:443`) | manifestet skal have `operationsklasse: skelet` (R1); ikke undersøgt i `build_import_proposal_manifest.py` |
| 2 | Krydstjek | psql: `foraeldre_par_eksport.sql -v import_id` → `krydstjek_port` | – | porten, afgørelsesfil | frisk eksport ved porten (20a) |
| 3 | S4 | `header_evidence`, `record_placement` | som i dag | ja | – |
| 4 | Godkendelse (R2, B22) | `import_godkendelse`: `{s3_pakke_sha256, afgoerelse_sha256, s3_manifester:[{batch_id, manifest_text}], dispositioner}` (`schema.sql:31225-31233`) | `import-godkendelse:` | writer, R | bygger; **alle** kørslens dispositioner skal være kendt her (F1) |
| 5 | Accept | `interpretation_accept`, `regel: pakke-accept-v1` (`31624-31635`) | `interpretation-accept:` | writer, R | bygger + udvælger |
| 6 | Klynge A + gate | psql: `kandidatgate_eksport.sql` → `cli.ts import-gate --led A` → `kandidatgate.gate_til_pakke`; registrering: `red_record_identity_candidates(run, candidates)` i egen transaktion | – | eksport, gate, `kandidatgate.py` | kædens kald; **skal ligge før trin 4**, fordi valgene er dispositioner (Å3) |
| 7 | S5 | `person_from_persona` | `person-from-persona:` | writer, R, `byg_person_from_persona` | registrering, udvælger, dødsgrundlagskort |
| 8 | Identitetsregel | `identity_rule` (`klynge`, `kort_samme`; `32220-32238`) | `identity-rule:` | writer, R | bygger + udvælger; efter S5 (serveren kræver oprettelsespostens person) |
| 9 | S7a | `fact_create` | `fact-create:` | writer, R, `byg_fact_create` | registrering, udvælger (B34i) |
| 10 | Køn | `koen_rule` | `koen-rule:<persona_key>` | writer, R, `byg_koen_rule` | registrering, udvælger (B35i), kortledning (B35f) |
| 11 | Relationspersonas | `red_apply_reimport_relation_persona` + ny række i `private.relation_persona_profile` | `relation-persona:<interpretation_key>` | writer; `relation_persona_extract_v2.py` | F2; profilrækken er et seed på kopien (Task 21) |
| 12 | Ægtefællenavn + accept | `spouse_name`; `interpretation_accept` med `relationspersona-accept-v1` | `spouse-name:` | writer, R, `byg_spouse_name` | registrering, udvælger |
| 13 | Klynge B + gate | som 6 med `--led B` | – | som 6 | F1 |
| 14 | S6 | `spouse_create` | `spouse-create:` | writer, R, `byg_spouse_create` | registrering, udvælger |
| 15 | S7a (ægtefæller) | `fact_create` (B36i) | `fact-create:` | som 9 | som 9 |
| 16 | Dispositioner | ingen writer (B36a): rækker i trin 4's payload | – | `byg_disposition`, `byg_klausul_disposition`, `foraeldre_par_dispositioner` | samling i godkendelsen (F1 for ægtefællerne) |
| 17 | Dækningsgate | psql: `red_import_daekning(import_id)`; `hul>0` → `venter_paa_daekning` | – | funktion (`32934`) | kædens kald |
| 18 | S8 | pr. vielse `family_create` → `interpretation_accept` (`familie-accept-v1`, `family_ref`) → `family_marriage` (B37h, B32); derefter `membership_create` | `family_create:<hex>`, `family_marriage:<hex>` (understreg), `membership-create:` | writere, R, byggere, id-funktioner (`bim:843, 974, 1029`) | registrering, udvælgere |
| 19 | Skrevet | psql: `SELECT public.red_import_skrevet(import_id)` (`34222`) | – | funktion | kædens kald |

Uden for kæden i dag og fremover: autorisationerne, S3's modelkørsler, `import-gate` (node), profilseeds på kopien
og kortenes afgørelse. Trin 6, 13, 17 og 19 er nye psql-kald. Trin 4-5, 7-12, 14-15 og 18 er runner-kald med
manifester, som først kan bygges, når det forrige trin er anvendt. De kan derfor ikke ligge i `import-chain-v2`
med fase 1's hash-bundne grundlag (`ric:209-242`); se 20e.

Tælleværdier, R tillader (`R:262-303`): hver L1b-klasse alene, og `family_create + interpretation_accept +
family_marriage` sammen. Ét manifest pr. trin passer.

## 2. Afgrænsning

**I Task 20** (det mindste, der opfylder færdigbeviset):
- porten laver selv eksporten, og kvitteringsvagt (b) fjernes;
- `KLASSER_MED_AFGOERELSE` får de fire klasser; `venter_paa_<art>`;
- L1b-klasserne registreres, og de tre manglende byggere skrives (`import_godkendelse`, `interpretation_accept`,
  `identity_rule`);
- `operationsklasse`/`koersel` i manifestet (R1);
- profilfelterne og én L1b-profilfil;
- rygradsdriveren med injiceret runner og psql-kalder, og trinrækkefølgen som data;
- udvælgerkontrakterne som Python-validering med de pytests, B35i og B34i kræver.

**Ikke i Task 20:**
- SQL-udvælgerne (F3): egen opgave før Task 21, med psql-test mod `rygrad-fixture.sql` (anbefaling, Å2);
- R-runnerens `relation_persona` (F2): R + testthat, samme opgave som udvælgerne;
- F1's DDL: hører til `fix/7b-l1b-rester` (opgave 2 er allerede en DDL-PR), ikke PR 4;
- `import_activate`/`hide`/`reverse` og `overgang_nr` (B41b): rundturen er Task 21;
- seeds, målinger og kopibevis: Task 21;
- ingen ændring i `apply_reimport*.R`, `schema.sql`, `packages/identity-candidates`, kortvisning eller CLI-pynt.

## 3. Delopgaver

Rækkefølgen holder suiten grøn efter hver. Verifikation hver gang:
`python3 -m pytest .claude/skills/daa-extract/scripts tools/afgoerelsespakke -q`.

### 20a — Frisk eksport ved porten (≈ +120 / −150 linjer)

Filer: `ric`, `test_prepare_import_chain.py`, `prepare_import_chain.py` (kun modulteksten, linje 9-14).

- Ny type og standard i `ric` (afsnit 4): `PsqlKalder`, `standard_psql`.
- `_frisk_eksport(psql: PsqlKalder, kaede: dict) -> tuple[dict, str]`: kører `HER / "foraeldre_par_eksport.sql"` med
  `{"import_id": kaede["import_id"]}`; returkode ≠ 0 eller ikke-streng JSON → `KAEDE_KRYDSTJEK_EKSPORT_FEJL` (ny
  kode, første stderr-linje som `_fejllinje`); returnerer eksporten og sha256 af stdout (kun til rapporten).
- `_krydstjek(basis, filer, kaede, pakke, placeringstrin, psql, afgoerelser_sti, afgoerelser_sha)`: `eksport_sti` og
  `eksport_sha` udgår. `_tjek_eksport` og vagt (a) `KAEDE_KRYDSTJEK_ALLEREDE_PLACERET` er uændrede (`ric:658-660`).
- Fjernes: vagt (b) (`ric:648-653`), `KVITTERINGER`, `KVITTERING_*`, `EKSPORT_FORAELDET`, `laes_kvitteringer`,
  `_kvitter` (`ric:707-741`), kaldene i `koer_kaede` (`ric:881-903`), parametrene `krydstjek_eksport[_sha]` og
  CLI-flagene `--krydstjek-eksport[-sha256]`. Modulteksten `ric:26-60` rettes. `koer_kaede` får `psql: PsqlKalder =
  standard_psql`.
- Tests: `_eksport(...)` (`test_prepare_import_chain.py:850`) laves om til en fake kalder, der returnerer eksportens
  JSON; `_koer` sender `psql=`. `test_foraeldet_eksport_efter_s4_afvises` (1083) og
  `test_kvittering_fra_anden_import_afvises` (1120) slettes, fordi koden, de tester, er væk.
- **`test_krydstjek_eksport_frisk_ved_porten`**: `_s3_kaede` + kopi; kørsel 1 anvender S4 (FakeDB). Slet alt lokalt
  spor af kørslen, læg en ældre eksportfil (uden `placerede`) i mappen, og giv en afgørelse `hold_tilbage` på en
  placeret record. Den fake psql svarer med databasens aktuelle tilstand (`placerede` = S4's records). Forvent:
  status `stoppet` med `KAEDE_KRYDSTJEK_ALLEREDE_PLACERET`, `krydstjek.uafklaret` findes ikke, psql kaldt én gang med
  `foraeldre_par_eksport.sql` og kædens `import_id`, og den gamle fil er ikke læst (dens indhold er ugyldig JSON).
  En negativ søster: psql med returkode 1 → `KAEDE_KRYDSTJEK_EKSPORT_FEJL`, ingen runnerkald for S4.

### 20b — Pakkens kortklasser, registrering og R1 (≈ 300 linjer)

Filer: `ap`, `bim`, `test_afgoerelsespakke.py`, `test_build_import_manifest.py`, `test_kandidatgate.py`,
`test_{family_create,family_marriage,membership_create}_manifest.py`.

- `ap`: `KLASSER_MED_AFGOERELSE += ("identity_rule", "person_from_persona", "koen_rule", "disposition")`. README
  linje 43 rettes. `test_kandidatgate.py:76` (monkeypatch) fjernes.
- `bim`: L1b-klasserne har R's element_key-form `<klasse>:<hex64>` (`R:140-163`), altså den deterministiske form.
  De registreres derfor med `kraever_afgoerelse: False` i `NOEGLEKONTRAKT` med nøglefelter pr. klasse
  (`persona_key`/`record_key`/`interpretation_key`/`ordinal`), og kortet lukkes af pakken, ikke af element_key.
  `test_noeglekontrakten_og_pakkens_klasser_er_ens` (`:1526`) rettes til: pakkens klasser = L1a's tre + de fire
  kortklasser (begrundelse: de fire er pakkeklasser uden egen JSON-nøgle i manifestet).
- `bim`: `PAYLOAD_BYGGERE`, `KLASSE_RAEKKEFOELGE`, `TAELLING` (klassens navn), `ELEMENT_PRAEFIKS` (bindestreg,
  undtagen `family_create:` og `family_marriage:`, `schema.sql:5221-5222`) og `_element_id` (de tre eksisterende
  id-funktioner) udvides med `person_from_persona`, `fact_create`, `koen_rule`, `spouse_name`, `spouse_create`,
  `family_create`, `family_marriage`, `membership_create`. `NYE_KLASSER`-reglen »højst én ny klasse« gælder ikke
  S8-manifestet; tillad præcis R's kombination.
- `bim.build_manifest`: en bygger må returnere `None` (allerede `byg_fact_create`, `byg_koen_rule`, `byg_spouse_*`,
  `bim:606, 671, 772`); elementet tælles i `provenance.afgoerelser.sprunget_over`. Ny valgfri parameter
  `koersel: int | None`: `OPERATIONSKLASSE[klasse] == "slettes"` → manifestet får `operationsklasse: "slettes"` og
  `koersel`; `"skelet"` → `operationsklasse: "skelet"` og ingen `koersel`; L1a-klasser uden parameter er uændrede
  (ingen af nøglerne, som i dag). Begge nøgler indgår i `manifest_content_sha256` (`R:199-207`).
- `OPERATIONSKLASSE` (ny konstant): `skelet` = `relation_persona`; `slettes` = alle øvrige L1b-klasser, også
  `import_godkendelse`, `interpretation_accept` og `spouse_name` (Å4).
- De tre `assert "<klasse>" not in bim.PAYLOAD_BYGGERE` (`test_family_create_manifest.py:110`, `…marriage…:84`,
  `…membership…:140`) vendes til `in`.
- **`test_koersel_kun_for_slettes`**: parametriseret over alle klasser; `slettes` → begge nøgler, `koersel` = det
  givne heltal > 0; `skelet` og L1a → ingen `koersel`; `slettes` uden `koersel` → `MANIFEST_KOERSEL_MANGLER`;
  `skelet` med `koersel` → `MANIFEST_KOERSEL_UVENTET`. Formen er den, R kræver (`R:232-238`).
- **`test_ukendt_klasse_afvist`**: (1) pakke med `noegle.klasse = "family_create"` → `PAKKE_KLASSE_UKENDT`; de fire
  nye godtages; (2) previewelement med `dependency_class` uden for registret → `MANIFEST_KLASSE_UKENDT`;
  (3) rygradstrin med ukendt klasse → `KAEDE_KLASSE_UKENDT` (den del flyttes til 20e, hvis driveren ikke findes endnu).

### 20c — Godkendelse, accept og identitetsregel fra pakken (≈ 350 linjer)

Filer: `bim`, ny testfil `test_godkendelse_manifest.py`.

- `byg_interpretation_accept(element, afgoerelse, profil) -> dict`: grundlag `{interpretation_key, version,
  predicate, value_sha256, regel, family_ref?}`; payload = grundlaget + `package_sha256` (S3-pakkens sha fra
  profilargumentet). Formen er `schema.sql:31624-31638`.
- `byg_identity_rule(element, afgoerelse, profil) -> dict | None`: `klynge` → `{grundlag, identitet_version, klynge,
  rule, source_id, source_persona_id}`; `kort_samme` → med `noegle` og `person_id`; `ny_person` → `None`
  (`schema.sql:32220-32238`).
- `dispositioner_fra_pakke(pakke: dict, *, gate: dict, doedsgrundlag: list[dict], par: list[dict], valg: list[dict])
  -> list[dict]`: samler én sorteret liste (art, nøgle) af: identitet (gatens udfald + kortvalg; `klynge` med
  `klynge` og `oprettelsespost`, `kort_samme` med `person_id`), `doedsgrundlag`, `slaegt` (R3), `hovedpost`,
  `aegteskab` (`byg_disposition`, `byg_klausul_disposition`) og `foraeldre_par`
  (`krydstjek_placering.foraeldre_par_dispositioner`). Et åbent kort i en af arterne giver
  `ManifestFejl("MANIFEST_KORT_AABENT", art=…)`; dublet (art, nøgle) giver `MANIFEST_DISPOSITION_DUBLET`.
  Formerne er dem, serveren validerer (`schema.sql:31290-31330`).
- `byg_import_godkendelse(s3_pakke_sha256, afgoerelse_sha256, s3_manifester, dispositioner) -> dict`: payloaden;
  `s3_manifester` sorteret på `batch_id`; `afgoerelse_sha256` = `package_sha256(pakken med afgørelser)`.
- **`test_pakke_afspilles_to_gange_ens`**: samme pakke, gate og udvælgerdata to gange, anden gang med alle
  inputlister i omvendt orden → byte-ens payload og samme `manifest_content_sha256` for godkendelse, accept og
  identitetsregel. Modbevis: ét ændret kortvalg ændrer payloadens sha (det er den ændring, serveren ville melde
  som `IMPORT_GODKENDELSE_DRIFT`).
- Øvrige tests: lukkede former afvist (ukendt art, uuid som nøgle, `person_id` på forkert art), åbent kort stopper.

### 20d — Profilfelter og L1b-profilen (≈ 200 linjer)

Filer: `rp`, `bim` (`PROFILSKEMA_KLASSE`), ny `references/reimport-profiles/daa-2018-20-r2-rygrad-v1.json`,
`test_reimport_profile_r2.py`.

- `rp.WRITER_CONFIG_OPTIONAL_KEYS += {"doedsgraense"}` (heltal 1000-1906, som `schema.sql:4823-4826`); mangler i
  dag (`rp:86`).
- `rp.RENDITION_METADATA_OPTIONAL_KEYS += {"rygrad"}`: lukket objekt `{"klynge": {"kandidat": 0.5, "sikker": 0.7,
  "gate_version": "import-gate-2"}, "relation_profile": "<rækkens navn>", "regler": {"accept": "pakke-accept-v1",
  "relationspersona_accept": "relationspersona-accept-v1", "familie_accept": "familie-accept-v1", "koen": "koen-v1",
  "dato": "datolaesning-v1", "boerneklausul": "boerneklausul-v1"}}`. Det ligger i `rendition_metadata`, fordi
  `writer_config` er et lukket nøglesæt i SQL (`schema.sql:4806-4808`), og `profile_sha256` kun dækker
  `writer_config` (`schema.sql:4844`); samme begrundelse som `tekstaar_regel` (`rp:95-97`).
- Ny profilskemaversion `reimport-rygrad-profile-v1` og **én** L1b-profil med `persona_key_prefix: "r2:"`,
  `helpost_observation_kind`, `doedsgraense: 1906`, `citation_label_template` (læses af S5, S7a og S6 fra batchens
  egen profil: `schema.sql:31916-31921`, `32436-32437`, `33126-33128`). L1a's r2-profiler røres ikke, så L1a's
  hashes står (Å5).
- **`test_doedsgraense_i_profilhash`**: to profiler, kun `doedsgraense` forskellig → forskellig `profile_sha256`;
  det samme for `rygrad.klynge.sikker` og en regelnøgle; `doedsgraense` 1907, tekst og bool afvises
  (`PROFILE_WRITER_CONFIG_INVALID`); en v1-profil uden nøglerne har uændret sha (som
  `test_v1_profil_uden_nye_noegler_har_uaendret_hash`); `byg_person_from_persona`/`doedsgrundlag` får grænsen fra
  profilen og ikke fra `STANDARD_DOEDSGRAENSE` (`bim:486`).

### 20e — Rygradsdriveren (≈ 400 linjer)

Filer: `ric` (ny funktion og CLI-flag `--rygrad`), `test_run_import_chain.py` (eller ny `test_rygrad_kaede.py`).

- `RYGRAD_TRIN: tuple[dict, ...]`, data i den rækkefølge, afsnit 1 viser (med Å3's flytning af klynge A). Hvert trin:
  `{"navn", "art": "runner"|"psql"|"gate", "klasser": (…), "udvaelger": "<fil>.sql" | None, "kort": "<art>" | None}`.
- `koer_rygrad(sti: Path, *, modus: str, runner: Runner = standard_runner, psql: PsqlKalder = standard_psql,
  s3_pakke_sha: str, afgoerelser: Path, afgoerelser_sha: str, gate: Callable[[dict, str], dict] | None = None) -> dict`.
  Forudsætning: L1a-kæden er `faerdig` (kaldes efter `koer_kaede` i samme proces; ellers `KAEDE_RYGRAD_FOER_S4`).
- Pr. `runner`-trin: (1) psql kører udvælgeren → `{elementer, kort}`; (2) åbne kort, som pakken ikke lukker →
  `{"status": "venter_paa_<art>", "stoppet_ved", "aabne_kort"}`; (3) `bim.build_manifest(…, koersel=…)`, skrevet
  privat og atomisk til `rygrad/<nn>-<navn>.json` (`write_private_replace`); et trin uden operationer springes
  over (`trin_tomt`); (4) prøve `--dry-run`; `already_applied` → næste; (5) `finalized` → autorisation fra
  `rygrad-autorisationer.json` (`{"<navn>": {"manifest_sha256", "authorization": {"id"}}}`); mangler den, eller er
  sha'en en anden → `venter_paa_autorisation`; (6) `--apply`.
- `koersel` og status læses én gang med psql (`rygrad_tilstand.sql`: `{import_id, koersel, status}`); status uden
  for (`forberedt`, `delvist skrevet`) → `KAEDE_IMPORT_STATUS`.
- Skelet efter genåbning: svarer prøven på et `skelet`-trin med fejl, hvis første stderr-linje indeholder
  `IMPORT_REPLAY_GAMMEL_KOERSEL`, er trinnet færdigt i en tidligere kørsel (status `skelet_fra_tidligere_koersel`).
  Serveren rejser kun den kode, når en finaliseret batch med samme kilde, profil, manifest- og preview-sha findes i
  importen (`schema.sql:34183-34193`). Samme gren i `koer_kaede` for S0-S4 og i `_s3_replay` (Å6). For et
  `slettes`-trin er koden en fejl (`stoppet`).
- `EXIT` får `venter_paa_identitet: 6` (flyttes fra `kandidatgate.EXIT_IDENTITET`), `venter_paa_doedsgrundlag: 7`,
  `venter_paa_koen: 8`, `venter_paa_disposition: 9`, `venter_paa_daekning: 10`.
- Sidste trin: `psql` med `rygrad_skrevet.sql` (`SELECT public.red_import_skrevet(:'import_id'::uuid)`); kun i
  `--apply`; fejl → `stoppet` med serverens kode (fx `IMPORT_SKREVET_DAEKNING_MANGLER`).
- **`test_kaede_raekkefoelge`**: fake psql giver ét opdigtet element pr. udvælger, fake runner svarer `finalized`;
  forvent runner- og psql-kaldene i præcis `RYGRAD_TRIN`'s orden, godkendelsen før første accept, `family_create`
  før `familie-accept` før `family_marriage` i S8-manifestet (B32/B37h), `red_import_skrevet` sidst og kun én gang;
  i `--dry-run` aldrig.
- **`test_stop_ved_kort`**: parametriseret over de fem arter; udvælgeren giver ét kort uden afgørelse → status
  `venter_paa_<art>`, rigtig exitkode, ingen runnerkald for trinnet eller senere trin; med afgørelsen i pakken
  fortsætter kæden; en afgørelse med forældet `input_sha256` lukker ikke kortet.
- **`test_skeletbatch_afspilles_efter_genaabning`**: tilstand `koersel=2`; fake runner svarer
  `IMPORT_REPLAY_GAMMEL_KOERSEL` på L1a-trinnenes og S3's prøver og på relationspersona-trinnet, og `finalized` på
  `slettes`-trinnene. Forvent: kæden går igennem, skelettrinnene får ingen autorisation og intet `--apply`,
  `slettes`-manifesterne bærer `koersel: 2` og har en anden sha end kørsel 1's. Modbevis: samme kode på et
  `slettes`-trin → `stoppet`.

### 20f — Udvælgerkontrakterne (≈ 300 linjer)

Filer: `bim` (eller ny `rygrad_udvaelg.py`), ny `test_rygrad_udvaelg.py`.

- `valider_udvaelg(klasse: str, data: Any) -> list[dict]`: lukket form pr. klasse for udvælgerens JSON
  (`{"import_id", "koersel", "elementer": [{noegle, grundlag}], "kort": [{art, noegle, grund, input_sha256}]}`);
  alt ukendt afvises med `KAEDE_UDVAELG_UGYLDIG` og elementets indeks, som `_tjek_eksport` (`ric:530-559`).
- B35i: en pytest pr. flag (`status`, `praedikat`, `vaerdi_form`, `skrevet_af_importen`, `er_oprettelsespersona`,
  `kort_samme`); `unresolved` og ukendt status tæller som signal; objektform uden `raw` → kort; udvælgeren må
  ikke selv frasortere (kontrakten afviser et grundlag uden de ikke-efterprøvelige kilder, når `antal_kilder`
  ikke stemmer).
- B34i: klyngemedlem (`klynge` med `oprettelsespost` ≠ egen nøgle) giver intet `fact_create`-element.
- B37r/B37q: `kun_navnepar` og `aegteskaber` leveres uændret til `byg_family_create` (`bim:874-894`).
- Køn-kortet (B35f): `byg_koen_rule`'s `None` med grund bliver et kort af arten `koen` i trinnets resultat.

SQL-filerne selv er ikke med (Å2).

## 4. Hvordan kæden kører psql

```python
#: (returkode, stdout, stderr) for et psql-kald med en SQL-fil og dens -v variabler; kan erstattes i tests.
PsqlKalder = Callable[[Path, dict], "tuple[int, str, str]"]

def standard_psql(fil: Path, variabler: dict) -> "tuple[int, str, str]":
    argv = ["psql", "-q", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1"]
    for navn, vaerdi in sorted(variabler.items()):
        argv += ["-v", f"{navn}={vaerdi}"]
    r = subprocess.run([*argv, "-f", str(fil)], capture_output=True, text=True)
    return r.returncode, r.stdout, r.stderr
```

- **Forbindelsen** kommer kun fra libpq's miljø (`PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD` eller
  `PGSERVICE`/`~/.pgpass`), præcis som runneren (`apply_reimport.R:23`). Ingen forbindelsesflag, ingen URL og ingen
  hemmelighed i kode, kædefil eller rapport. psql og Rscript arver samme miljø og rammer derfor samme database.
- Variablerne valideres, før de sendes (`import_id` mod `UUID_RE`, `actor` ligeså); kun faste filnavne under `HER`.
- Aktøren: de skrivende psql-kald (`red_import_skrevet`, `red_record_identity_candidates`) sætter
  `request.jwt.claim.sub` fra `DAA_REIMPORT_ACTOR_ID`, samme variabel som runneren (`R:796`); mangler den →
  `KAEDE_AKTOER_MANGLER`.
- stdout parses med `strict_json_loads`; stdout skrives aldrig i rapporten (eksporten rummer fornavne), kun dens
  sha. Fejl giver `_fejllinje`'s form (første stderr-linje, højst 200 tegn).
- Læsende filer kører `BEGIN READ ONLY` som `foraeldre_par_eksport.sql:35`. En test i stil med
  `test_eksport_sql_er_laese_kun` (`test_model_gennemgang.py:17`) kræver det af hver ny udvælger.
- Tests bruger en `FakePsql` ved siden af `FakeDB` (`test_run_import_chain.py:40`): registrerer `(filnavn,
  variabler)` og svarer med opdigtet JSON pr. filnavn.

## 5. Åbne spørgsmål til projektejeren

- **Å1 (F1) — led B og den ene godkendelse pr. kørsel.** Planens rækkefølge (godkendelse efter S3, klynge B efter
  S5) kan ikke køres mod serveren. Valg: (a) lille DDL i `fix/7b-l1b-rester`: en tillægsgodkendelse i samme kørsel,
  som kun må tilføje `identitet`- og `doedsgrundlag`-rækker for relationspersonaer; (b) to kørsler med fortryd og
  genåbning imellem; (c) forhåndserklære alle ægtefæller `ny_person` og droppe gate B. **Anbefaling: (a).** (b) er
  tung og rammer Å6; (c) fjerner den kontrol, ⚑5 bestilte. Indtil svaret stopper 20e med `venter_paa_identitet`
  før trin 13.
- **Å2 (F2 + F3) — hører udvælgerne og relationspersona-klassen i R til Task 20?** Handoff'en kalder Task 20
  »ren Python + tests«, men uden dem kan Task 21 ikke køre. **Anbefaling:** egen opgave »20g« i PR 4 efter 20f:
  ca. 10 læse-kun SQL-filer med psql-test mod `rygrad-fixture.sql` i CI's PG-job, plus `relation_persona` i
  `R` med testthat. Det er 3-4 sessioner og ændrer R, ikke DDL.
- **Å3 — klynge A skal ligge før godkendelsen**, ikke efter accept som i planen: identitetsvalgene er
  dispositioner i godkendelsen (`schema.sql:31969-31974`), og accepten kræver godkendelsen. **Anbefaling:** S4 →
  klynge A + gate + dødsgrundlags- og slægtskort → godkendelse → accept → S5. Kræver, at led A's eksport ikke
  afhænger af accepterede forslag; det skal prøves på kopien.
- **Å4 — hvilke klasser er `skelet`?** Planen (R1) siger accept, `spouse_name` og regelfortolkninger. Men pr. §15
  (»kørslen får sit eget skelet«) og serverens replay-vagt gør, at et manifest uden `koersel` ikke kan skrives igen
  i kørsel 2 (samme sha → `IMPORT_REPLAY_GAMMEL_KOERSEL`). Det gælder også `import_godkendelse`. **Anbefaling:**
  kun L1a, S3 og relationspersonaer er `skelet`; alt andet i L1b er `slettes` med `koersel`. Serveren sammenligner
  i øvrigt ikke autorisationens `koersel` med importens; `koersel` virker kun gennem manifestets sha.
- **Å5 — profilfelternes plads.** Kun `doedsgraense` kan stå i `writer_config` uden DDL. Klyngetærskler,
  relationsprofil og regelnøgler kan kun komme i profil-sha'en via `rendition_metadata`. **Anbefaling:** det, og én
  ny L1b-profil i stedet for at ændre L1a's r2-profiler (hvis hashes er godkendt i L1a's kopibevis). Alternativet er
  at lægge `doedsgraense` i `…-r2-persona-v1.json`; så skifter S2b's profil-sha.
- **Å6 — `skeletbatch_afspilles_efter_genaabning`.** Serveren afviser ethvert replay fra en tidligere kørsel, også
  skelet (`test-import-fortryd.sql:3391-3406`). Planens ordlyd (»afspilles med sin gamle kvittering«) holder ikke.
  **Anbefaling:** kæden læser `IMPORT_REPLAY_GAMMEL_KOERSEL` på et skelettrin som »færdigt i en tidligere kørsel«
  (20e). Alternativet er DDL, der tillader skelet-replay.
- **Å7 — køn-kortet.** Serveren har ingen disposition for køn (`schema.sql:31294`), og `koen_rule` tager kun
  efterprøvelige kilder. Hvad er valgene på kortet? **Anbefaling:** ét valg, `lad_staa_tom` (køn sættes i L2 med
  `red_set_koen`), så kortet er en kvittering for, at uenigheden er set; ægtefællers køn forbliver NULL (B36i).
- **Å8 — de stående tilladelser fra 17/12** (ingen pause mellem opgaver, egne afgørelser): gælder de PR 4?
  Handoff'en beder om, at der spørges.
- **Å9 — antal autorisationer.** L1b giver ca. 12 manifester, hver med sin menneskelige autorisation i Task 21.
  Er det ønsket, eller skal runbooken samle dem? Ingen kodeændring i Task 20 uanset svaret.

## 6. Ikke efterprøvet

- Om `red_apply_reimport_relation_persona` kan køre i en importbatch (F2); ingen test gør det i dag.
- Om S3-manifesterne allerede bærer `operationsklasse: skelet`.
- Element-id-formen for `interpretation-accept`, `identity-rule`, `fact-create`, `spouse-name`, `spouse-create` og
  `membership-create` ud over præfikset: implementeren af 20b/20c læser hver writers kontrol i `schema.sql`.
- Om én fælles L1b-profil går gennem alle writere (rygrad-fixturen bruger én, `rygrad-fixture.sql:9-16`, men den
  er ikke prøvet med en rigtig rendition).
- `docs/decisions.md` er kun læst i overskrifter for 7/12-20/12; `krydstjek-maaling.md` er ikke læst.

## 7. Projektejerens svar (2026-12-20)

- **Å1:** tillægsgodkendelse. Lille DDL i opgave 2's PR (`fix/7b-l1b-rester`): en tillægsgodkendelse i samme kørsel,
  der kun må tilføje `identitet`- og `doedsgrundlag`-rækker for relationspersonaer. Kræver prod-DDL før Task 21.
- **Å2:** ja, udvælgerne og R's `relation_persona` kommer som 20g i PR 4.
- **Å4:** kun L1a, S3 og relationspersonaer er `skelet`. Resten af L1b får `koersel`.
- **Å8:** de stående tilladelser fra 17/12 gælder PR 4. Derfor følges anbefalingerne på Å3 (klynge A før
  godkendelsen), Å5 (`rendition_metadata` og en ny L1b-profil), Å6 (`IMPORT_REPLAY_GAMMEL_KOERSEL` på et skelettrin =
  færdigt i en tidligere kørsel) og Å7 (køn-kortet har ét valg: `lad_staa_tom`). Å9 afgøres i Task 21's runbook.
- **Opgave 2 (c):** fortrydelsen fjerner også børneklausulens v1 (med observation og part), når importen selv har
  indsat den, og dens accept-version står i sættet.

## 8. Controllerens afgørelser under de stående tilladelser (20/12)

- **`kort_samme` med flere prod-kandidater:** valget bærer prod-personens id (`kort_samme:<person_id>`), som skal stå i gatens
  `prod_kandidater` (ændret efter reviewet af 20f, V2: det første forslag, `kort_samme:<rang>` med rang fra 0, svarede ikke til serverens
  rang fra 1, og `aabne_kort` viste ikke kandidaterne). Listen indgår i kortets `input_sha256`, så en ændret kandidatliste gør valget
  forældet (`kandidatgate.valg_gyldigt`/`kort_samme_person`; `prod_kandidater` indgår i `persona_input_sha256`). `aabne_kort` viser nu
  `input_sha256` og `prod_kandidater: [{rang, person_id, score}]` (rang fra 1 som serverens). `kort_samme` uden id lukker kun kortet med
  præcis én kandidat; med ingen eller flere regnes kortet for åbent (M5), så `aabne_kort` og `_identitetsraekker` er enige
  (`MANIFEST_KORT_PERSON_UENTYDIG` er kun byggerens egen vagt).
- **Slægtskortets værdi er `struktur_noegle` (slug)**, ikke `slaegt_id`: serveren afviser `*_id`-nøgler i `vaerdi`
  (`schema.sql`, `import_godkendelse`). Delplanens R3-ordlyd er forældet.
- **Accept, identitetsregel og godkendelse er manifestklasser** (`slettes`), fordi R kører dem som operationer, og S8
  samler `family_create + interpretation_accept + family_marriage` i ét manifest.

- **Rettelser efter review (20/12):** identitetsreglen kører efter S5 (`IDENTITY_RULE_OPRETTELSESPOST_IKKE_OPRETTET`).
  Godkendelsesmanifestet fryses i kørselsmappen, så en ny gate-eksport efter S5 ikke giver DRIFT. Dødsgrundlagets
  grænse skal være profilens. `relation_persona` (skelet) får sin egen profil i 20g. Værdien `relation_profile` i
  rygradsprofilen afgøres sammen med 20g's udvælger, før profilens sha bruges i et kopibevis.
- **Stubs i 20e (rettelser efter review, 20/12):** `KAEDE_KLASSE_UKENDT` dækker kun L1a-kædefilens trin, ikke `RYGRAD_TRIN`. At L1a er færdig
  (S4 kørt) før L1b sikres kun i `main` (`--rygrad` kører efter en `faerdig` L1a); `koer_rygrad` kender ikke L1a-status, og
  `KAEDE_RYGRAD_FOER_S4` findes ikke som kode. Køn-kortet lukkes kun af `lad_staa_tom` (Å7); dækningskort af ingen valg.
- **20f, udvælgerkontrakterne (`rygrad_udvaelg.py`, `test_rygrad_udvaelg.py`):** `valider_udvaelg(klasse, data, *, form)` erstatter stubben
  (`klasse` kan være en tuple, som S8; `form` er `elementer`/`manifest`/`godkendelse`). Elementet er som koden har det, `{noegle,
  dependency_class, grundlag}` (ikke delplanens `{noegle, grundlag}`), og funktionen returnerer kortene. `UdvaelgFejl` (kode
  `KAEDE_UDVAELG_UGYLDIG`) oversættes i driveren til `KaedeFejl` med trinnets navn og elementets indeks. Grundlagets egne felter lukkes
  stadig af byggerne; kontrakten lukker rammen, elementet og noeglefelterne (`NOEGLEKONTRAKT`) samt to ekstra udvælgernøgler, som 20g's
  SQL skal levere: `koen_rule` har `antal_kilder` ({persona_key: antal ikke-afviste `person.title`-fortolkninger i databasen}; grundlagets
  `kilder` med status ≠ rejected skal være lige så mange, B35i), og `fact_create` har `personer` ([{record_key, persona_key,
  oprettelsespost}]; et klyngemedlem, dvs. `oprettelsespost` sat og ≠ persona_key, afvises, B34i).
- **20f, køn-kortet (B35f):** `bim.koen_rule_udfald` giver (payload, kortgrund); `bim.koen_kort_grund` giver kort for `uenig`,
  `ugyldig_kilde` og `ukendt_art`, ikke for `ingen_kilde` (de fleste personer har ingen titel; køn bliver NULL til L2) og ikke for en
  kun-uverificerbar kilde. Kortet er `{art: koen, noegle: {persona_key, klasse: koen_rule}, grund, input_sha256 = sha(grundlaget)}`;
  driveren lægger det til udvælgerens egne kort (`bim.KORT_BYGGERE`, `ru.koen_kort`). B35i-ændring i byggeren: en kilde med
  ulæselig værdi (objektform uden `raw`-streng) giver `ugyldig_kilde` (kort) i stedet for at blive sprunget lydløst over.
- **20f, ikke bygget:** `family_create`'s `{kort: navnepar|flere_klausuler|prod_person}` bliver stadig `MANIFEST_ELEMENT_KORT`
  (stoppet), ikke et kort i trinnets resultat; `KAEDE_KLASSE_UKENDT` og `KAEDE_RYGRAD_FOER_S4` (se stubs ovenfor).
- **20g, SQL-udvælgerne (`udvaelg_*.sql`, læse-kun, ingen DDL).** Bygget: godkendelse, accept, person_from_persona, identitetsregel, fact_create,
  koen_rule, spouse_name, relationspersona_accept, spouse_create, fact_create_aegtefaelle, familie, membership_create. Testet af
  `tests/sql/test-import-udvaelg.py` mod `import-kontrol/udvaelg-opsaet.sql` (committet fixture i en databasekopi; CI-trin ved siden af
  rygrad-grupperne): `valider_udvaelg`, byggerne på hvert element og Pythons dødsgrundlag-sha mod serverens. Huller:
  - `udvaelg_tillaeg.sql` blev først skrevet med tillægstrinnet (22/12, nedenfor). `udvaelg_relationspersona.sql` er ikke skrevet: manifestformen
    kræver et færdigt skelet-manifest med `relation_personas` i expected_counts fra udtrækket (R-klassen), som ikke kan vælges i SQL.
    Den sidste er undtaget i `test_rygrad_udvaelg.test_hver_udvaelger_findes_og_er_laese_kun`.
  - `kort` er altid `[]` (kortenes `input_sha256` er Pythons kanoniske JSON; driveren supplerer, som med `ru.koen_kort`).
  - Godkendelsens SQL leverer kun `doedsgrundlag` og `slaegt` (kandidater: alle slægter med et slægtskema i kilden). `disposition`, `par`,
    `oprettelsesposter` (kræver gatens klynge_id) og `s3_manifester` (manifestteksten gemmes kun som sha på serveren) er tomme og skal
    leveres af driveren.
  - Kontraktændring: `rygrad_udvaelg._element` tillader nøglen `database` på `membership_create` (byg_membership_create kræver
    `database.source_record_placements`).
  - `koen_rule` udvælger kun `titelord`; børneklausul/modpart kræver klausulanalyse. `antal_kilder` = antal ikke-afviste titler.
  - `familie`: `kun_navnepar` og `familie_element` er rettet i 20h (se nedenfor: navneparrene fra inputfilen, `familie_efter_udfald`).
  - `identitetsregel`: `kort_samme` er skrevet, men ikke dækket af fixturen (godkendelsesskriveren kan ikke give den en prod-person dér).
- **20g, `relation_persona` i R og egen profil (R-delen):** R-runneren kender klassen `relation_persona` (nøgle `relation_persona:<hex64>`,
  element-id `relation-persona:<interpretation_key>`, writer `red_apply_reimport_relation_persona`, kvittering `{result_receipt_sha256}`
  uden `status`; tællingen hedder `relation_personas` som serverens, og den står alene i sit manifest, som Python's
  `TILLADTE_TAELLINGER`). Skelet kræver ingen R-særregel: `operationsklasse: skelet` uden `koersel` er den eksisterende R1-kontrol.
  Egen profil: `references/reimport-profiles/daa-2018-20-r2-relation-persona-v1.json` (skema `reimport-relation-persona-profile-v1`,
  to basistællinger, `rendition_metadata.relation_profile` påkrævet og bundet i profil-sha'en; ingen `rygrad`, ingen dødsgrænse).
  **`relation_profile`-valget: `relation-persona-2018-20-v3`** (den profilrække, `relation_marriage_sheet_v3` og
  `profiles/relation-persona-2018-20.json` bruger, og som db-verify seeder), i både den nye profil og rygradsprofilen (var `-v1`, som
  ikke var den række, nogen kæde bruger). Rygradsprofilens sha ændres derfor; ingen test pinner den, og den er ikke brugt i et kopibevis.
  Udvælgeren (`udvaelg_relationspersona.sql`) skal levere `expected_counts.relation_personas`, ikke `relation_persona`.
  `PROFILSKEMA_KLASSE` i `bim` er ikke udvidet (klassen har ingen bygger); driveren må selv bære den nye profil til trinnet.

- **Rettelser efter review af 20e/20f (20g, del A):** K1: `import-gate` udsender `registrering_run` med serverens fem nøgler
  (`config` = `{kandidat, sikker, led}`, `generator_version` = `GATE_VERSION`, `input_sha256`, `input_spec`, `source_id`; `klynge.ts`
  `registreringRun`, vitest) og driveren afviser en gate, hvis `registrering_run` ikke har den form, før `write-candidates.sql` kaldes
  (`KAEDE_REGISTRERING_FEJL`; testen holder nøglesættet mod `schema.sql`). V1: `antal_kilder` tæller kun `titelord` med prædikatet
  `person.title` og status ≠ rejected. V3: godkendelsen er ikke længere undtaget fra `KAEDE_PAKKE_AENDRET`. M1: en frossen, ikke anvendt
  fil bygget af en anden pakke (og en frossen gate med forkert `registrering_run`) giver en fejl, der nævner filen; vejen ud er at slette
  `rygrad/k<n>/<fil>`, så trinnet bygges igen (indeksrækken overskrives). Det er det eneste udgangsspor; gate-filen er frosset ved
  `--apply`, så en gate, der skal eksporteres igen, kræver samme sletning. M2: godkendelsens åbne kort samles (`ManifestFejl.aabne_kort`,
  alle af den første art, med `input_sha256`), og `tjek_kort` og `kandidatgate.aabne_kort` tager `input_sha256` med. M4: `--stop-foer-s4`
  sammen med `--rygrad` afviser `--s3-pakke-sha256`.
- **20g, integrationen i driveren (del B).** Godkendelsen udfyldes af driveren (`_Rygrad.godkendelse_element`):
  - `s3_manifester`: SQL leverer serverens egne S3-batches som `[{batch_id, manifest_text_sha256}]` (de finaliserede batches med
    `interpretation_proposals` og deres forbrugte autorisations tekst-sha); driveren parrer dem med de S3-manifester, kæden får som filer
    (`--s3-manifest`, de samme som L1a's replay; også i tør kørsel med `--rygrad`) og sender `[{batch_id, manifest_text}]`. Mangler en fil:
    `KAEDE_S3_MANIFEST_MANGLER`. Virker også i kørsel 2, hvor S3-batchene er finaliseret i en tidligere kørsel (batch_id kommer af databasen).
  - `oprettelsesposter`: SQL leverer `stamtavle_personas` (importens hovedpost-personaer med en accepteret record-placering); en klynge
    med flere medlemmer og netop ét sådant medlem får det som oprettelsespost (B7). Ellers står klyngen ikke i dicten, og byggeren stopper med
    `MANIFEST_OPRETTELSESPOST_MANGLER`, hvis valget `klynge` kræver den (der gættes ikke).
  - `disposition` og `par` kan ikke fås af databasen eller af eksisterende kode: redaktørens dispositioner (hovedpost, ægteskab, klausul) er
    afgørelser, og forældreparrene kræver `foraeldre_par_dispositioner`, som skal bruge krydstjekkets eksport, S4-placeringerne og en
    `occurrence_noegler` (occurrence_id -> occurrence_key), som ingen eksport giver i dag. Driveren tager dem derfor fra en sha-pinnet fil,
    `--godkendelse-input` (`{"disposition": [...previewelementer af klassen disposition...], "par": [...foraeldre_par-rækker...]}`),
    og stopper uden den (`KAEDE_GODKENDELSE_INPUT_MANGLER`; to tomme lister er et eksplicit »ingen«). Værktøjet,
    der skriver filen, er `byg_godkendelse_input.py` (20h, nedenfor). En manglende disposition viser sig ellers først som et dækningshul efter
    godkendelsen, derfor stoppet.
  - Kort: køn-kortet (`ru.koen_kort`), identitetskortene (gaten, nu med `input_sha256` og `prod_kandidater`) og godkendelsens kort (dødsgrundlag,
    slægt; `bim.dispositioner_fra_pakke` samler alle åbne kort med `input_sha256` i `ManifestFejl.aabne_kort`) er alle supplerede af
    driveren. Udvælgerne leverer stadig `kort: []`. Dækningen har ingen kort.
  - `relationspersona`: ingen SQL-udvælger (`udvaelg_relationspersona.sql` findes ikke og forventes ikke); manifestet kommer fra udtrækket som
    fil (`--relationspersona-manifest` + `--relationspersona-manifest-sha256`; filens bytes er manifestet, og sha'en er pinnet som de andre
    frosne input). Kontrol: manifestformen (`valider_udvaelg(..., form="manifest")`: skelet, kørslens import, kun `relation_persona`,
    intet `koersel`), `source` = relationsprofilen (`profiler/relationspersona.json` ved siden af kædefilen, som rygradsprofilen; dens
    `profile_id`/sha skal stå i afgørelsespakken, ellers `KAEDE_PROFIL_AFVIGER`) og `expected_counts` = profilens to basistællinger +
    `relation_personas` = antallet af operationer (`KAEDE_TAELLING_AFVIGER`). Pakke-sha'en i manifestets `import` kontrolleres ikke (den er
    udtrækkets). `--rygrad` kræver nu også `--godkendelse-input(-sha256)` og `--relationspersona-manifest(-sha256)`.
  - `familie` (lukket i 20h): `kun_navnepar` og `familie_element` følger nu byggerens udfald. `udvaelg_familie.sql` tager navneparrene fra
    psql-variablen `navnepar` (`[{barn, foraelder}]`, standard `[]`; et barn uden en `foraeldre_par`-disposition for samme par og med et
    navnepar får `kun_navnepar=true`, ingen klausuler og `par_godkendt=false`). Navneparrene står som tredje liste, `navnepar`, i
    `--godkendelse-input` (`krydstjek_placering.foraeldre_navnepar`: parrene uden børneklausul, med de samme udelukkelser som `par`); driveren
    sender dem til `s8-familie` (loft `NAVNEPAR_MAKS` = 100 kB, ellers `KAEDE_GODKENDELSE_INPUT_UGYLDIG`; `s8-familie` indgår i `input_shas`).
    Byggerens eget udfald `kort: navnepar` er den eksisterende stopmekanisme (`MANIFEST_ELEMENT_KORT`): barnet udelades ikke længere stille.
    `familie_element` på `family_marriage` sættes af `_Rygrad.familie_efter_udfald` ud fra `PAYLOAD_BYGGERE["family_create"]` (en payload,
    ikke None og ikke et kort), og en `familie-accept-v1` for en familie, der ikke skrives, tages ud (ellers `INTERPRETATION_ACCEPT_FAMILIE_FREMMED`).
    Ingen ny kortart. Filen skal nu have præcis nøglerne `disposition`, `par` og `navnepar`.
  - **Task 20h, værktøjet til godkendelsens inputfil: `byg_godkendelse_input.py`** (`--kaede --fase1-sha256 [--fase2-sha256]
    [--krydstjek-afgoerelser(-sha256)] --afgoerelser --afgoerelser-sha256 --ud`). Det bruger kædens egne kontroller (fase-hashes, S4-manifester,
    krydstjekkets eksport via psql og afgørelsesfil) og skriver filen privat, deterministisk og atomisk; stdout er kun antal og sha256.
    `foraeldre_par_eksport.sql` giver nu `occurrence_key` pr. record (læse-kun, uændret ellers). Stopkoder (exit 2, intet skrevet):
    `BYG_INPUT_EKSPORT_UDEN_OCCURRENCE_KEY`, `BYG_INPUT_KRYDSTJEK_AABEN` (en åben afvigelse: parrene er ikke godkendt),
    `BYG_INPUT_PAR_UDEN_OCCURRENCE_KEY`, `BYG_INPUT_PLACERINGSTRIN_MANGLER` og kædens egne koder. Dispositionerne er redaktørens kort-
    afgørelser af klassen `disposition` i L1b's afgørelsespakke (sha-pinnet som kæden læser den) med nøglen
    `{record_key: K, praedikat: hovedpost|aegteskab|klausul, klasse: "disposition"}` og `input_sha256 = input_sha256("kort", {"art": P, "noegle": K})`.
    K er record_key, vielse_noegle (`uuid#hex64`) eller occurrence_key; valgene står i modulets doc. Forældet sha, ukendt nøgle, ukendt valg,
    anden profil eller art end `kort` stopper med `BYG_INPUT_DISPOSITION_FORAELDET` / `_UKENDT_NOEGLE` / `_UGYLDIG`; slægtskortene (uden
    `praedikat`) springes over. **Begrænsning:** værktøjet kan ikke vide, hvilke dispositioner der mangler (det afhænger af byggerens
    dækning); en manglende disposition viser sig som et dækningshul (`red_import_daekning`), ikke som et værktøjsstop. Redaktøren skal skrive
    disposition-kortene i afgørelsespakken med sha'en ovenfor; der er intet værktøj til at skrive dem endnu.
  - Tillægstrinnet stod bag `TILLAEG_UNDERSTOETTET=False`; det er bygget 22/12 (nedenfor).
- **Rettelser efter review af a3eed07..e4895a7 (20g, del C).** V-a: indekset gemmer `input_sha256` for de pinnede input pr. frosset trin
  (`godkendelse`: `{godkendelse_input, s3_filer}`, sha'erne af filernes bytes, S3-filerne sorteret; `relationspersona`: `{relationspersona}`).
  Ved en genkørsel af et frosset, ikke anvendt trin (`not frisk and proeve == "finalized"`) beregnes sha'erne igen af de filer, kørslen får;
  en afvigelse (også en fil, der ikke kan læses eller mangler) er `KAEDE_INPUT_AENDRET` med samme vej ud som `KAEDE_PAKKE_AENDRET` (slet
  `rygrad/k<n>/<fil>`). Et anvendt trin (`already_applied`) tjekkes ikke, som for pakken. Et indeks uden `input_sha256` (frosset før
  denne rettelse) springes over. Godkendelsens manifest har desuden `provenance.input_sha256` (`bim.build_manifest(..., inputfiler=)`): R
  tillader en vilkårlig `provenance`-blok (`validate_reimport_manifest`, »ikke-autoriserende«, sendes aldrig til databasen) og serveren
  læser den ikke (`IMPORT_AUTORISATION_MANIFEST_UGYLDIG` trækker `provenance` fra), men `manifest_content_sha256` binder den, så en autorisation
  er bundet til inputfilerne. Relationspersona-manifestet er selv filen, så dets provenance er udtrækkets; filens sha står i indekset.
  MINDRE 1: sti uden sha er `KAEDE_RELATIONSPERSONA_UGYLDIG` også i API'et. MINDRE 2: et skelet-manifest uden operationer (og
  `relation_personas: 0`) er gyldigt og giver `trin_tomt` (intet sendes til runneren; R tæller 0 og tillader en tom liste i
  `validate_reimport_manifest`, men serverens svar på en tom skelet-batch er ikke prøvet, så den sendes ikke). MINDRE 3: godkendelsens
  rækker og kort bygges før filerne kræves (en manglende fil giver først fejlen, når ingen kort står åbne). MINDRE 4: identitetskort fra
  godkendelsen har formen `{art, noegle, grund, input_sha256}`; gatens rigere kort (kandidater) vises af gate-trinnet. MINDRE 5:
  `--rygrad --stop-foer-s4` er en `parser.error`. MINDRE 6: `KORT_SAMME_PERSON_RE` tillader `-`. MINDRE 7: relationsprofilens `source_id`
  skal være rygradsprofilens (`KAEDE_PROFIL_AFVIGER`). **V-b er ikke rørt** (analyseres særskilt).
- **Rettelser efter review af 72b1247..3af64e5 (20h).**
  - **V1:** kæden afleder selv dispositionerne af den L1b-pakke, den kører med (`run_import_chain.dispositioner_fra_afgoerelser(pakke, kp, None)`,
    flyttet fra `byg_godkendelse_input.py`, som kalder samme funktion med krydstjekkets eksport), og kræver, at filens `disposition` er præcis dem
    (som mængde); ellers `KAEDE_GODKENDELSE_INPUT_FORAELDET`. Det rammer både en håndskrevet fil og en fil skrevet til en ældre pakke. Kæden
    har ingen eksport og tjekker derfor ikke, at nøglerne findes; det gør kun værktøjet. `par` og `navnepar` kan ikke afledes af pakken og
    bindes kun af filens sha (og, for `par`, af serverens dækning).
  - **MINDRE 1:** et frisk `s8-familie` kræver samme `godkendelse_input`-sha som godkendelsens indeksrække (frosset eller anvendt), ellers `KAEDE_INPUT_AENDRET`.
  - **MINDRE 2:** har et trin pinnede input (`har_pinnede_input`: godkendelse, `s8-familie`, relationspersona), kræves indeksrækkens `input_sha256`
    ved en genkørsel af et frosset, ikke anvendt trin (en række uden den er `KAEDE_INPUT_AENDRET`, ikke sprunget over); fejlteksten bærer koden fra
    `input_shas`; indekset gemmer `m["provenance"]["input_sha256"]` (relationspersona: filens sha, manifestet er selv filen).
  - **MINDRE 3:** kæden gemmer sha'en af krydstjekkets afgørelsesfil i `krydstjek-bundet.json` ved kædefilen, når porten før S4 er passeret
    (`--apply`; `null` = ingen fil). Den skrives én gang: en anden fil i en senere kørsel stopper med `KAEDE_KRYDSTJEK_AFGOERELSER_AENDRET`
    (slet filen, hvis S4 ikke er anvendt). `byg_godkendelse_input.py` kræver den samme sha: `KAEDE_KRYDSTJEK_UBUNDET` (kæden har ikke
    passeret porten) og `BYG_INPUT_KRYDSTJEK_AFVIGER`.
  - **MINDRE 4:** vielsesnøglen tjekkes fortsat kun på formen `<uuid>#<hex64>` (et opslag kræver en ny SQL mod S3-fortolkningerne, og serveren
    tjekker heller kun formen). Fejlteksten og modulets docstring siger det nu; en forkert, men velformet nøgle viser sig som et dækningshul.
  - **MINDRE 5:** dispositionskortets `input_sha256` (`input_sha256("kort", {art, noegle})`) binder kun nøglen, ikke data. `BYG_INPUT_DISPOSITION_FORAELDET`
    fanger derfor kun en tastefejl i sha'en, aldrig ændrede data; det er acceptabelt, fordi record_key, occurrence_key og vielsesnøglen (`uuid#hex64`)
    står fast inden for en import, og serveren afkorter `daekker` (B36j). Det er V1's afledning, der binder filen til pakkens valg.
  - **MINDRE 6:** før `udvaelg_familie.sql` kører med et ikke-tomt `navnepar`, kører kæden `navnepar_kontrol.sql` (læse-kun), der giver de
    `barn`/`foraelder`, som ikke er records importen selv har indsat; ellers `KAEDE_GODKENDELSE_INPUT_NAVNEPAR_UKENDT`.
  - **Gatens version:** `GATE_VERSION` i `packages/identity-candidates/src/klynge.ts` er `import-gate-2` og begynder med `import-gate-`
    (serveren sorterer gatekørsler fra på præfikset; DDL på en anden gren). Kontrakttest i `klynge.test.ts` og i `test_rygrad_kaede.py`.
  - **Lukket 23/12 (MINDRE 7; målt til 2 børn i 1 familie):** kæden stiller nu et kort pr. navnepar, før hovedgodkendelsen fryses (`venter_paa_navnepar`, exit 13), med bogens tekst til begge poster i
    `navnepar-kort.json`. Svaret `uden_foraelder_i_importen` ligger i L1b-pakken med nøglen `{record_key: "<barn>:<forælder>", praedikat: "navnepar", klasse: "disposition"}` og er bundet til teksterne. Barnet oprettes uden
    forælderled, og leddet står i rapportens `opgaver`. Før rettelsen: `kort: navnepar` giver `MANIFEST_ELEMENT_KORT`, et hårdt `stoppet`, og der er ingen kortart, redaktøren kan lukke det
    med (B37o/B37r). **Antallet af bundne børn, der kun har et navnepar, skal måles (B37o) før kørslen**; er det over 0, sidder Reventlow-kørslen
    fast i `s8-familie`, til de børn får en klausul eller udelades af et nyt valg. Ingen kode ændret.
- **Slutreview, K1 og K2 (21/12).** K1: relationspersona-manifestets `expected_counts` er profilens to basistællinger + `canonical_delta: 0` +
  `relation_personas` (R kræver `canonical_delta`, `apply_reimport_helpers.R:309`); testen holder navnene lig `bim.BASIS_TAELLINGER | {relation_personas}`.
  K2: `GATE_REGISTRERING_UNDERSTOETTET = False` stopper kæden med `venter_paa_ddl` (exit 12) før `registrer` kalder serveren (gaten er da frosset og
  `registreret: false`; en genkørsel registrerer den). DDL'en er i prod siden 22/12, men vagten bliver stående af en anden grund (runbookens §8.4); se »Vagterne og `--lokal-kopi`« nedenfor.
- **Slutreview, V1 (21/12): L1b-profilerne i importens profilsæt.** `prepare_import_chain.py` fase 1 (og `--kun-profiler`) tager `--rygrad-profil` og
  `--relationspersona-profil` (begge eller ingen; `FORBEREDELSE_L1B_PROFIL_AFVIGER`): filerne skrives som `profiler/rygrad.json` og
  `profiler/relationspersona.json` (de navne, kæden læser), indgår i `import-profiler.json` og i fase 1's grundlag, og fase 2 bærer dem uændret.
  `_registrerede_s3_profiler` tillader dem. **Seed:** de øvrige r2-profiler (persona, header, placering m.fl.) er data, der skrives i
  `private.reimport_writer_profile` ved ceremonien på kopien (Task 21) og i prod med L5, og `test-reimport-writer-source-inventory.R` kræver,
  at ingen DDL seeder dem. L1b-profilerne følger samme vej og er føjet til den test; der er hverken seed i `db-verify.sql`, `schema.sql` eller
  `db-migrations.sql`. **Forudsætning for Task 21:** rygrads- og relationsprofilen skal være registreret i `private.reimport_writer_profile`
  (samme ceremoni som de øvrige profiler), før `red_create_import` kaldes med det samlede sæt, og fase 1 skal køres med de to flag.
- **Tillægsautorisationen og `import_id` (koordinatorens bemærkning):** rester-DDL'en kræver `import_metadata->>'import_id' = p_import_id` for tillægsgodkendelsen
  (ellers `IMPORT_GODKENDELSE_TILLAEG_KOERSEL`). Kædens autorisationer bærer allerede `import_id`: `red_authorize_import_reimport` sætter
  det selv (`schema.sql:31195`, `import_metadata || {import_id: p_import_id}`), og R sender `manifest$import$id` som `p_import_id` (`reimport_import_authorization_args`). Tillæggets
  autorisation udstedes ad samme vej (prøvet i `test-import-tillaeg.py`).
- **Slutreview, V2 (21/12): udvælgerne vælger rygradsprofilen.** Driveren sender `-v rygrad_profil=<rygradsprofilens profile_id>` til hver udvælger, og
  CTE'en `pr` (og den indlejrede i `udvaelg_spouse_create.sql`) vælger `w.profile_id = :'rygrad_profil'` i stedet for »første profil med
  `persona_key_prefix`« (`LIMIT 1`): den rigtige import har både persona- og rygradsprofilen med præfikset `r2:`, og persona-profilen har ingen dødsgrænse.
  `udvaelg-opsaet.sql` giver alle fixturens importer en ekstra persona-profil (`rygrad-persona-v1`, uden grænse, sorterer først); testen kræver grænsen 1800
  og viser, at profilvalget styrer den. Uden rettelsen fejler `test-import-udvaelg.py` (kontrolleret).
- **Slutreview, V3 (21/12): værktøjet til relationspersonaernes skelet-manifest, `byg_relationspersona_manifest.py`** (`--udtraek --profil --pakke --preview
  --v1-input --import-id --ud`). Det bygger manifestet af `relation_persona_extract_v3.py`s udtræk og relationsprofilen: `operations` med `element_key`
  `relation_persona:` + sha af `{"interpretation_key": k}` (`deterministisk_noegle_tekst`), element-id `relation-persona:<k>`, elementets felter som payload,
  `operationsklasse: skelet`, `import` (kørslens id og L1a-pakkens sha), `source` (relationsprofilen), `expected_counts` (to basistællinger,
  `canonical_delta: 0`, `relation_personas`), `provenance.database_preview_sha256` og `manifest_content_sha256`. `database_preview_sha256` kræver ikke et
  nyt preview: det er L1a's fase 2-`preview.json`, hashet af den nye `bim.preview_sha256` (samme udtryk som `build_manifest` binder; udtrukket til en
  funktion). Udtrækkets egen fil-sha står i `provenance.udtraek_sha256`. Afvises med `RELPERS_*`-koder (exit 2). Testen sender manifestet gennem driverens
  `relationspersona_manifest`; at R's `validate_reimport_manifest` tager det, dækker V6. **Stadig ikke prøvet** (delplanens F2): at
  `red_apply_reimport_relation_persona` kan køre i en importbatch mod en database.
- **Slutreview, V4 (del, 21/12): `udeladt`.** `udvaelg_person_from_persona.sql` leverer `udeladt` (antal poster uden gyldig placering eller dødsgrundlag, kun et tal),
  kontrakten (`rygrad_udvaelg.KLASSE_NOEGLER["person_from_persona"]`) kræver et heltal ≥ 0, og driveren lægger tallet i trinnets rapportpost (`udeladt`). Tallet vises
  kun, når trinnet bygges (et frosset trin bygges ikke igen). Resten af V4 (hullerne selv) er en målekørsel, se »Før Task 21«.
- **Slutreview, V6 (21/12): R-kontrakttest for de Python-byggede L1b-manifester.** `byg_l1b_kontrakt_fixtures.py` bygger ét opdigtet manifest pr. L1b-klasse (de elleve
  klasser med byggere plus `relation_persona` via V3's værktøj) til `tests/testthat/fixtures/l1b-manifest-<klasse>.json`; `test_l1b_kontrakt_fixtures.py` kræver, at de committede
  filer er byte-ens med det, byggerne giver nu. `tests/testthat/test-l1b-manifest-kontrakt.R` læser dem som runneren (`reimport_manifest_from_json`) og kræver, at R genberegner
  `manifest_content_sha256`, at `validate_reimport_manifest` accepterer dem, at tællingsnavnet og `canonical_delta` er R's, at nøgleformerne er gyldige og at operationsklassen/`koersel`
  er den rigtige (K1 var blevet fanget af tællingskontrollen på `relation_persona`-fixturen). R-testen er grøn og kører i CI's r-job. Fixturerne indeholder ingen tomme objekter eller decimaltal (R's kanonisering af `{}` og decimaler er en kendt forskel).
- **Slutreview, MINDRE (21/12).** `PrivateIOError`/`OSError` i `standard_gate` og `OSError` fra psql i `registrer` er `KaedeFejl` (`KAEDE_GATE_FEJL` / `KAEDE_REGISTRERING_FEJL`),
  ikke traceback. En test holder profilens `rygrad.regler` (accept, relationspersona_accept, familie_accept, koen, dato, klynge) lig `bim`'s konstanter og
  `rygrad.relation_profile` lig relationsprofilens; `boerneklausul` har ingen konstant i byggerne. `bim.doedsgrundlag_for_profil` er fjernet (kun brugt af tests; testene med).
  Øvrige YAGNI-punkter er ikke rørt.
- **Vagterne og `--lokal-kopi` (23/12).** `GATE_REGISTRERING_UNDERSTOETTET` og `TILLAEG_UNDERSTOETTET` står `False` og bliver stående: efter importens første kandidatkørsel i
  prod kan blokken `import-l1b-rester` ikke rulles tilbage, så importstarten kræver projektejerens **særskilte ja** (runbook `2026-12-20-7b-l1b-import-ddl.md` §8.4). Uden flag stopper
  kæden med `venter_paa_ddl` og `venter_paa_tillaeg`. På en lokal kopi åbner `--lokal-kopi` begge, også i `byg_godkendelse_input.py`. Det afvises med `KAEDE_LOKAL_KOPI_AFVIST`, medmindre:
  - miljøet peger på én lokal unix-socket: `PGHOST` er en mappe med serverens socket, `PGDATABASE` er kopiens navn, `PGSERVICE`, `PGSERVICEFILE` og `PGHOSTADDR` er ikke sat, og ingen
    `PG*`-variabel eller `DATABASE_URL` nævner Supabase eller prods projekt-id (fejlen nævner variablen, aldrig værdien);
  - serveren selv svarer, at forbindelsen er en unix-socket, at rollen er superbruger, og at basen ikke hedder `postgres`. Det spørges der om i **samme session** som arbejdet, ved hvert
    psql-kald og på hver forbindelse i `apply_reimport.R`. En socket, der er en tunnel til en server over TCP, afvises dermed.

  Underprocesserne får kun de kontrollerede forbindelsesvariabler. R startes med `--vanilla`, fordi `~/.Renviron` ellers overskriver dem, og gaten (node) får ingen forbindelse. Kendt rest: en
  tunnel til en fremmed servers egen unix-socket kan ikke skelnes fra en lokal server; Supabase giver ikke den adgang. Test: `test_lokal_kopi.py` og `tests/sql/test-lokal-kopi.py` (egen server).
- **Tilstanden er bundet til databasen (sikkerhedsfund, rettet 23/12).** Efter en øvelse stod gaten som registreret i kædemappen, så en senere kørsel uden flaget i samme mappe gik uden om vagten og kunne
  bruge øvelsens svar i prod. `rygrad/k<n>/maal.json` rummer nu base, basens oid, serverens `system_identifier` og om `--lokal-kopi` var givet; det kontrolleres, før noget læses eller skrives (også før
  L1a), og igen før hver autorisation. Afvigelse eller manglende binding: `KAEDE_FROSSEN_AFVIGER`, ingen opgradering. Vagten ved gaten ser desuden ikke længere på `index.json`: uden flag og uden ja går
  `--apply` aldrig forbi led A, heller ikke med en gate uden kandidater. Gendannes prod fra en backup, kan oid eller `system_identifier` skifte, og så stopper kæden også; det er tilsigtet.
- **Alle forbindelser rammer samme database (review af e83fb713, 23/12).** `main` spørger databasen, hvem den er (`maal.sql`), før L1a, og hvert runnerkald bærer svaret
  (`--forventet-maal`); `apply_reimport.R` sammenligner på hver ny forbindelse, også i prøven, og stopper med `KAEDE_MAAL_AFVIGER`. Uden `--lokal-kopi` læser Rscript `~/.Renviron`: den må gerne
  give runneren adgangskoden, men ikke en anden base. Gaten (node) får ingen forbindelse. L1a's første `--apply` binder også selve kædemappen (`l1a-maal.json`), med eller uden `--rygrad`; en tør
  kørsel binder ikke, og en brugt mappe uden filen afvises (`KAEDE_FROSSEN_AFVIGER`).
- **Fejltekster (review af e83fb713, 23/12).** Fejler psql, runneren eller gaten, viser kæden kun exit-kode, programmets egne koder og SQLSTATE. Hele teksten, som kan citere en værdi fra bogen eller
  basen, står i `sidste-fejl.txt` i kædemappen (0600, kun den seneste fejl).
- **Gemte slægtled og bognumre (#622 trin 3, §109) ændrer ikke kædens forudsætninger.** De tre nye tabeller er klassificeret i `creation_import_tabelklasse()`, skrives uden om importens skriveliste og
  har ingen fremmednøgle til `person`, så de hverken spærrer for fortrydelse eller tæller som en fremmed ændring. Hver importbatch bygger dem om ved commit (målt til 55-148 ms i #622's design). Efterprøvet i
  `test-import-tillaeg.py`: efter kæden er de præcis det, beregningen giver; efter fortrydelsen er de som før importen; kørsel 2 giver samme antal.
- **Før Task 21 (tilstand 23/12).** Koden er klar; det, der mangler, er data og svar. Målekørslen (§9) giver tallene.
  1. **Dækningshullerne skal høstes på en engangskopi først.** Hovedgodkendelsen kan ikke ændres bagefter (`IMPORT_GODKENDELSE_DRIFT`), og et hul, der først ses ved `daekning`, koster fortryd,
     genåbning og kørsel 2. Kæden viser nu de huller, kun hovedgodkendelsen kan lukke, før den fryses; parkerede vielser og `udeladt` ses stadig først senere.
  2. **De hårde stop, som intet kort lukker, skal være 0** (eller posten skal have en disposition; målt 0, 23/12): `co_principal` (`MANIFEST_ELEMENT_KORT`) og
     `MANIFEST_OPRETTELSESPOST_MANGLER` (en sikker klynge med nul eller flere stamtavleplacerede medlemmer). **Rettet 23/12 (klik-arkets review):** svaret »samme person« på en
     hovedpost stopper ikke længere S8. Importen skriver intet på en person, der findes i forvejen, så familien hos en sådan hovedperson udelades, og et sådant barn (eller et
     klyngemedlem, der ikke er oprettelsesposten) udelades af familien; søskende og andre familier skrives. Leddene står i rapportens `opgaver`, også før godkendelsen fryses:
     `{art: foraelder_mangler, barn, foraelder, findes}` og `{art: aegteskab_mangler, post, antal}`. Serveren kræver ikke leddene: `red_import_skrevet` ser kun på dækningen
     (hovedposter og ægteskaber), godkendelsen, batches og køen. `flere_klausuler` findes nu før frysningen (`KAEDE_FAMILIE_UENS_KLAUSULER`). En post, hovedpost eller
     ægtefælle, bundet til en person, der er **skjult for læserne**, standser før frysningen i begge led (`KAEDE_MAALPERSON_SKJULT`; `maalperson_kontrol.sql` giver `skjulte`
     efter `public.person_offentlig`, som serveren kræver af enhver målperson). Skjules personen, efter at godkendelsen er låst, stopper identitetsreglen
     (`IMPORT_REGEL_ORIGIN_INVALID`), og kæden går videre, når personen er synlig igen. Bevist gennem driver, R og server i forløbet `svar` (`tests/sql/test-import-tillaeg.py`).
     Projektejerens klik-ark (`kort_ark.py`) spærrer valget og nævner på kortet de forbindelser, importen udelader.
  3. **Prod:** projektejerens særskilte ja, før vagterne slås til. Task 21 på en kopi kræver det ikke.
  4. **Profilerne:** fase 1 med `--rygrad-profil` og `--relationspersona-profil`, og alle 14 profiler registreret i `private.reimport_writer_profile` (ceremoni, ingen DDL) før `red_create_import`.
     Kopi 3's import har kun de 12 fra L1a og kan derfor ikke genbruges.
  5. **Relationspersonaernes manifest** bygges med `byg_relationspersona_manifest.py`, når kæden når trinnet (efter S5).
  6. **Dispositioner, der skal ligge klar (målt på kopi 3, 22/12):** ti personposter har én ægteskabsmarkør og intet relationsforslag, alle »Gift med NN«: VI-4, VI-6,
     VI-7, VI-8, VI-15, VI-24, VI-25, VI-27, VIII-8 og VIII-13. De skal hver have en klausuldisposition; redaktøren vælger mellem `overset_godkendt-1` og `ikke_aegteskab-1`. De tre
     slægtstekster skal have hovedpostdispositionen `ikke_oprettet` (Walstorps har også en markør uden forslag). **VII-3** har to forslag på én markør (to alternative
     ægtefæller). Målt 23/12: de står som to vielser, og et ja til begge giver to ægteskaber. Sig »nej« (`opret_ikke`) til mindst det ene. Kæden viser de ti poster og slægtsteksterne før
     hovedgodkendelsen og VII-3 i tillægget (`deler_klausul_med` på kortet, `delte_klausuler` i rapporten); VI-30 deler også klausul, men dér er begge ægteskaber rigtige.
- **Reviewfund i importkæden (22/12; numrene er dommens, ikke dem fra Codex' #786-runde).** Ingen DDL; serverdelen er i prod (§108).
  - **1:** R's S5-gren nøgler `person_id_map` på payloadens `record_key` (S5 rullede tilbage på første person). Alle tolv fixturer køres nu gennem `execute_reimport`.
  - **2:** `par` må kun bære `foraeldre_par` (`KAEDE_GODKENDELSE_INPUT_UGYLDIG` i driveren, `MANIFEST_GRUNDLAG_UGYLDIG` i byggeren).
  - **3 (Python):** dødskortet »nej« for et medlem af en klynge eller `kort_samme` stopper med **`MANIFEST_IDENTITET_NEJ`**. Vejen ud er »afdoed« eller
    identitetsvalget `opret_ikke`. En klynge, gaten har dannet selv, får kortvalget `opret_ikke` (tillægstrinnet nedenfor), og det gør også en post, der er sin
    egen person (review af e83fb713, fund 1), medmindre redaktøren selv har disponeret hovedposten: S5 opretter den ikke, så hullet sås ellers først ved
    dækningen. Driveren kontrollerer desuden hver hovedpost før frysningen: oprettet, bundet eller disponeret, ellers `venter_paa_daekning` (fx en post uden
    placering og uden slægt i importen, eller med to placeringer).
  - **5:** led A var dækket af `tjek_kandidatgrundlag` (nu med `-v led=A`). Led B får kontrollen sammen med tillægstrinnet.
  - **6:** `udvaelg_membership_create.sql` binder »har allerede medlemskab« til personen, så kørsel 2 får medlemskaberne.
  - **7:** `byg_relationspersona_manifest.py` medtager kun relationer på importens egne poster (`record_persona_create` i L1a-previewet). Ny, krævet
    `--v1-input` (udtrækkets v1-input; `record_key` pr. fortolkning). Koder: **`RELPERS_V1_INPUT_AFVIGER`**, **`RELPERS_EGNE_POSTER_MANGLER`**,
    **`RELPERS_INGEN_EGNE_ELEMENTER`**; svaret tæller `udeladt_fremmede`.
  - **9:** gate-eksporten får `-v led=` (A: `primary`, B: `spouse` uden `primary`). Tom mængde giver `{led, tom: true}` uden serverkald, og trinnet meldes
    `trin_tomt`. Ægtefæller står aldrig i hovedgodkendelsen; de hører til led B og tillægget, også i kørsel 2.
  - **10:** `main --rygrad` læser tilstanden før L1a og svarer `allerede_skrevet` på en skrevet import.
  - **11:** et barn, hvis person ikke er oprettet af barnets egen post (klyngemedlem), gav familiekortet **`klyngebarn`** (`MANIFEST_ELEMENT_KORT`, hårdt
    stop) i stedet for en payload, serveren afviser. Siden 23/12 udelades barnet og står i `opgaver`, medmindre personens oprettelsespost selv har forælderen. At lade barnet
    komme med er en kendt rest (server-DDL).
  - **12:** kønsudvælgeren læser titler fra alle personaer på personen og prøver skrivelisten på alle versioner af `interpretation_key`.
  - **Ny fejl 1:** `--relationspersona-manifest` kræves først, når kæden når trinnet (udtrækket kan først laves efter S5).
- **Tillægstrinnet (22/12).** Dækker også dommens fund 8 og klausulteksten på ægtefællens dødskort (fund 13).
  - **Population:** `udvaelg_tillaeg.sql` giver importens ubundne ægtefælle-personaer i gældende vielser, som ikke allerede er afgjort, med dødsgrundlag,
    vielsesnøgle, hovedpersonens nøgle og bogens klausultekst. Prædikatet står også i `kandidatgate_eksport.sql` (led B); byggeren kræver, at listerne er ens.
  - **Svar:** ny_person, kort_samme (+ `person_id`) og klynge (hovedpostens persona_key) giver identitetsrækken og `aegteskab: familie`. `opret_ikke` eller »nej« på
    dødskortet giver `aegteskab: {disposition, ikke_oprettet}`. Hovedgodkendelsen udelader `familie`-rækker; et svar, der mangler, er et dækningshul, som standser før S8.
  - **`opret_ikke`** er et nyt valg på identitetskortet (led A og B). Et »nej« for et medlem af en klynge, gaten selv har dannet, åbner kortet med netop det valg. I led A
    bliver posten til hovedpost `ikke_oprettet`; er der ét medlem tilbage, er det `ny_person`.
  - **Samme par i to vielser:** har begge ægtefæller egen post, og siger begge vielser »samme person«, opretter S8 to familier, og serveren afviser promotionen
    (`FAMILY_MARRIAGE_PROMOTION_UGYLDIG`). Tillægget kan ikke ændres bagefter, så kæden kræver, at redaktøren tager den ene ud (`opret_ikke`), før det skrives.
  - **Dødskortet** binder grundlaget og klausulteksten. Teksten står kun i `rygrad/k<n>-proeve/tillaeg-kort.json` (0600) og i det frosne grundlag; mangler den, stopper
    kæden med `MANIFEST_KLAUSULTEKST_MANGLER`.
  - **Trinnene:** `identitetsregel-aegtefaelle` er nyt mellem tillægget og S6 (klynge og kort_samme). Et tomt tillæg er `trin_tomt`.
  - **To fejl i kæden, som først en rigtig database viste:** byggeren regnede L1b's `source_persona_id` med uuid5, mens S2b og relationspersonaerne bruger
    `private.content_uuid` (`import_persona_id`; S5, S6 og identitetsreglen ville have fejlet på hver import), og R afviste en anvendt relationspersona-batch ved afspilning,
    fordi serverens svar har `relation_results`.
  - **Test:** `tests/sql/test-import-tillaeg.py` kører hele kæden til `red_import_skrevet` med den rigtige driver, gate, runner og writer. Lokalt går den gennem `--lokal-kopi`; i CI (jobbet
    `interpretation-proposal-db`) svarer serveren over TCP, så dér åbner testen selv vagterne.
  - **Alle hendes vielser:** serveren binder eller opretter kun en ægtefælle, når hver af hendes ikke-afviste vielser har rækken `familie`. Byggeren sender dem altid
    sammen med identitetsrækken. Kan tillægget ikke nå dem alle (en uafklaret vielse), stopper det med `MANIFEST_TILLAEG_VIELSE_MANGLER` uanset svaret, også
    ved »nej« og `opret_ikke` (`antal_vielser` i udvælgeren).
  - **Målpersonen:** serveren binder kun til en person, der er registreret som afdød. `maalperson_kontrol.sql` prøver `kort_samme`-svarene (led A og B), før godkendelsen
    fryses (`KAEDE_MAALPERSON_IKKE_AFDOED`).
  - **Statistik før dækningen:** `import_daekning` gik i stå uden frisk statistik. Driveren kører `rygrad_analyse.sql` (`ANALYZE` af dens 14 basistabeller) før
    `daekning`, kun ved `--apply`. Rollen skal eje tabellerne (i prod `postgres`); ellers stopper kæden med `KAEDE_ANALYSE_FEJL`.
  - **Før Task 21:** udtrækket v3 læser ikke årstal, så næsten hver ægtefælle får et dødskort. Tæl også de vielser, relationsudtrækket parkerer: en vielse
    uden ægtefællepersona kan tillægget ikke afgøre (`IMPORT_GODKENDELSE_TILLAEG_VIELSE`), og hullet ses først ved `daekning`, efter S5-S7. Vejen ud er i dag fortryd og
    kørsel 2 med vielsen disponeret i hovedgodkendelsen.
- **Codex' slutreview af kæden (22/12, ti fund; numrene er rapportens).** Ingen DDL her; fund 1's serverdel er i prod (§108).
  - **1:** årstal fra uafklarede fortolkninger kan kun blokere dødsreglen, ikke opfylde den. `bim.doedsgrundlag` har det valgfri felt `aarstal_uafklaret` som serveren;
    uden uafklarede år er grundlagets sha som før.
  - **2 og 3:** hovedgodkendelsens grundlag fryses som `godkendelse-grundlag.json` (0600) lige før manifestet. Ved genkørsel skal pakken stadig give alle de frosne
    rækker (**`KAEDE_GODKENDELSE_AENDRET`**; identitet beholder `KAEDE_IDENTITET_AENDRET`), og før en frossen, ikke anvendt godkendelse skrives, læses databasens
    grundlag igen (**`KAEDE_GODKENDELSE_GRUNDLAG_AENDRET`**). Målpersonerne kontrolleres også igen, for begge godkendelser. Mellem kontrollen og skrivningen er der
    stadig et kort vindue, som kun serveren kan lukke.
  - **4:** ethvert identitetssvar med forældet sha åbner kortet igen, når gaten ellers selv ville afgøre posten.
  - **5:** hovedpostens dødskort binder nu også bogens tekst (`tekster`: postens ordrette tekst fra den accepterede forankring, uden overskriften), vises i
    `rygrad/k<n>-proeve/godkendelse-kort.json` (0600) og stopper med `MANIFEST_KLAUSULTEKST_MANGLER` uden tekst. **Kortets sha har dermed en ny form:** dødskort
    besvaret før denne ændring skal besvares igen.
  - **6:** led B i `kandidatgate_eksport.sql` og `udvaelg_tillaeg.sql` har serverens prædikat: spouse-mention nr. 1, ingen primary og ingen identitetsrække eller
    -hændelse. Andre ægtefæller uden person tælles i `udeladt` på tillæggets rapportpost; de bliver dækningshuller.
  - **7 og 8:** alle hendes vielser afstemmes uanset svaret (ovenfor), og »samme par« regnes kun på de rækker, der skrives. Et ubesvaret dødskort stilles derfor før
    kortet om samme par.
  - **9:** fejl gengiver aldrig redaktørens frie værdi, kun nøgle, kode og gyldige valg (også i `afgoerelsespakke.py`).
  - **10:** serverens genafspilning af S5 giver et tomt `person_id_map`. Intet i kæden læser det (kun 1939-værktøjet `build_name_completion_manifest_1939_v50.py`,
    som ikke bruger S5); testen genkører efter S5 og når samme slutresultat.
  - **Målt på en lokal kopi 22/12:** 0 af importens 41 vielser er mellem de tre slægter, og 0 af 101 automatiske klynger har flere medlemmer. Samme par med egen post på
    begge sider og klyngemedlemmer som børn rammer derfor ikke denne import, men skal løses, før en slægt med indbyrdes gifte slægtninge importeres.
- **Dækningshuller før hovedgodkendelsen (22/12).** `udvaelg_godkendelse.sql` leverer `huller`: det i dækningsgaten, som kun hovedgodkendelsens dispositioner kan lukke
  (samme poster og samme `private.aegteskab_markoerer` som `import_daekning`). Er noget åbent, stopper kæden, før godkendelsen fryses (også ved prøvekørsel), med
  `venter_paa_daekning` ved trinnet `godkendelse`: `record_key`, art, antal og de svar, der lukker hullet. Klausulteksten står kun i
  `rygrad/k<n>-proeve/godkendelse-huller.json` (0600). Før sås hullerne først ved `daekning`, efter S5-S7, og kostede fortryd og kørsel 2.
  - **»Gift med NN« uden relationsforslag** lukkes med en klausuldisposition på forekomsten (`overset_godkendt-<antal>` eller `ikke_aegteskab-<antal>`). Dækningen bliver grøn, og barnet kommer i en
    familie med den kendte forælder (`test-import-tillaeg.py`, forløbet `huller`).
  - **Slægtstekster er også poster i dækningen.** `import_daekning` ser ikke på `record_kind`, og en slægtstekst har ingen persona (L1a: 101 personaer til 101 personposter
    og 3 slægtstekster), så den giver altid et hul på hovedposten, uanset markører. Uden en undtagelse på serveren (DDL) skal hver af de tre have
    hovedpostdispositionen `ikke_oprettet`; den lukker også Walstorp-tekstens markør. Prøvet med en opdigtet slægtstekst; mål `import_daekning` på kopien.
  - **To alternative ægtefæller på én markør (VII-3):** gaten kræver kun én dækket markør, så den fanger ikke, at begge skrives.
    - Får begge »ja«, eller afgør dødsreglen begge uden kort, får posten **to ægteskaber**.
    - Får ét »ja« og ét »nej« (dødskortet i tillægget eller `aegteskab: ikke_oprettet` i hovedgodkendelsen), skrives kun det ene. Udtrækket v3 læser ikke årstal, så i
      praksis får begge et dødskort.
    - Børnene står i alle tilfælde i familien med posten alene (B37l: to ægteskaber, også når det ene er disponeret).
    - Har de to forslag samme citat, parkerer udtrækket dem begge (`dublet`), og hullet ses først ved `daekning`; én disposition i hovedgodkendelsen lukker det.
- **Dødskortets svar vinder over dødsreglen (22/12).** Er reglen opfyldt, men er kortet på et hvilket som helst grundlag besvaret med andet end »afdoed«, stopper kæden med
  `MANIFEST_DOEDSREGEL_MODSIGER_SVAR` (led A og tillægget). Vejen ud er `opret_ikke` eller at fjerne svaret bevidst.
- **Slægtsteksterne (22/12).** De tre indledende tekster beskriver slægten, ikke en person, og får hovedpostdispositionen `ikke_oprettet`. Ingen undtagelse i `import_daekning`.
- **Ethvert svar har virkning, eller kæden stopper (review af 80200407, 23/12).** Et svar uden læser, uden modpart eller i strid med et andet stopper med nøglen, før hovedgodkendelsen fryses
  (svar om ægtefæller: før tillægget fryses). Undtagelsen er et svar, et andet svar gør overflødigt: det vises som `ubrugte_svar` på trinnets rapportpost (`art`, `noegle`, `grund`).

  | Svar (`klasse`; nøgle) | Læses af | Ved modsigelse eller ukendt nøgle |
  |---|---|---|
  | Identitet, hovedpost (`identity_rule`; persona) | gate A, godkendelsen, S5, identitetsreglen | `ny_person` eller `klynge` sammen med `prod_person` eller `ikke_oprettet`, eller en person sammen med »nej«: kort med de svar, der passer (`kort_samme`, `opret_ikke`) |
  | Identitet, ægtefælle (`identity_rule`; `<post>#rel-…`) | gate B, tillægget, `identitetsregel-aegtefaelle` | Vielsen disponeret eller posten `ikke_oprettet`: `KAEDE_SVAR_MODSIGES`. Ikke i tillægget (også et tomt): `KAEDE_SVAR_UKENDT_NOEGLE` |
  | Dødskort, hovedpost (`person_from_persona`; record) | godkendelsen, S5 | »nej« kræver `opret_ikke` (kort, ellers `MANIFEST_IDENTITET_NEJ`); mod dødsreglen `MANIFEST_DOEDSREGEL_MODSIGER_SVAR`; »afdoed« på en post, der tages ud: ubrugt |
  | Dødskort, ægtefælle (`person_from_persona`; persona) | tillægget | Som ovenfor; »nej« giver `aegteskab: ikke_oprettet`. Ikke i tillægget: `KAEDE_SVAR_UKENDT_NOEGLE` |
  | Slægt (`disposition`; record) | S5, medlemskaber | Stilles kun for poster, der oprettes selv; et svar for en post, der bindes til en anden person eller tages ud: ubrugt |
  | `hovedpost` (`disposition`; record) | godkendelsen, `daekning` | Se identitet. `prod_person` + `opret_ikke` beholder grunden `prod_person` |
  | `aegteskab: <grund>` (`disposition`; vielsesnøgle) | godkendelsen; relationsudvælgerne, tillægget og `daekning` udelader vielsen | Forældet nøgle: `KAEDE_SVAR_UKENDT_NOEGLE` med den nuværende |
  | `aegteskab: familie` | tillægget (skriver selv rækken) | Posten `ikke_oprettet`, eller ægtefællen `opret_ikke`/»nej«: `KAEDE_SVAR_MODSIGES` |
  | `klausul: <grund>-<n>` (`disposition`; forekomst) | godkendelsen, `daekning` | Større end de frie markører: `KAEDE_SVAR_FOR_MANGE_MARKOERER`, som viser vielsen, når klausulen har et forslag; mindre: `venter_paa_daekning` |
  | Køn: `lad_staa_tom` (`koen_rule`; persona) | trinnet `koen` | Giver titlerne nu et entydigt køn: `KAEDE_SVAR_MODSIGES` ved `koen` (rettes i pakken; kønnet er ikke skrevet). Ingen titel eller køn sat: ubrugt |
  | Krydstjek: `hold_tilbage`, `par_forkert` (egen fil; record) | porten før S4, `byg_godkendelse_input.py` | Uden aktuel afvigelse: `KAEDE_KRYDSTJEK_SVAR_FORAELDET` før S4 (før blev posten placeret alligevel) |
  | L1a-afgørelser (previewets nøgler) | manifestbyggerne | `MANIFEST_FORAELDEDE_AFGOERELSER` |
  | Alt andet i L1b-pakken | ingen | `KAEDE_SVAR_UDEN_LAESER` |

  - L1b-pakken og L1a's pakke er altid to filer: L1a's profiler skal være præcis trinnenes (`KAEDE_UFULDSTAENDIG`), og L1b-pakken skal have rygradsprofilen. En L1a-afgørelse i L1b-pakken er derfor en
    fejl; før blev den overset.
  - Kontrollen bruger det nye felt `noegler` i `udvaelg_godkendelse.sql` (kun nøgler og tal). Et grundlag, der er frosset uden feltet, springer nøglekontrollen over; svarene er så skrevet efter den gamle regel.
  - **Frosne godkendelser:** `prod_person` + `opret_ikke` giver nu en anden række, og slægtssvar for bundne poster skrives ikke. En hovedgodkendelse, der er frosset før ændringen med sådanne svar, stopper med
    `KAEDE_GODKENDELSE_AENDRET`; er den ikke skrevet, slettes de frosne filer, og den bygges igen.
  - Tages en post med `prod_person` ud af en klynge, oprettes klyngens øvrige medlemmer stadig. Er de samme person som den i databasen, skal de også have `kort_samme`.
  - **Test:** forløbet `svar` i `test-import-tillaeg.py`: ingen dublet og ingen ægtefælle, og begge udgange af kortet fører til en skrevet import.
- **Serverens krav til et svar, ét for ét (23/12).** Tre gange kunne et svar stoppe importen, efter en godkendelse var låst. Derfor er alle afvisninger i de skrivere, der læser svarene, gennemgået.
  Reglen er: kravet kontrolleres, før manifestet fryses, eller valget kan ikke træffes i klik-arket.
  - **Grundvagten:** driveren kører serverens rigtige skriver i en prøve, før et manifest fryses (`test_manifest_fryses_foerst_efter_en_proeve`). Alle koder fra `import_godkendelse` og
    `import_godkendelse_tillaeg` ses derfor altid før låsen, også en skjult målperson. Et hul kan kun ligge i det, de senere skrivere kræver: tabellen.
  - **Lås:** H = hovedgodkendelsen, T = tillægget. Tests uden filnavn står i `test_rygrad_kaede.py`; »ark« = `test_kort_ark.py`, »gm« = `test_godkendelse_manifest.py`, »sm« = `test_spouse_manifest.py`,
    »DB« = `tests/sql/test-import-tillaeg.py`, »udvælg« = `tests/sql/test-import-udvaelg.py`.

  | Serverkode | Lås | Fanges før låsen af | Test |
  |---|---|---|---|
  | `IMPORT_REGEL_ORIGIN_INVALID`: målpersonen er skjult | H, T | `KAEDE_MAALPERSON_SKJULT`; valget er spærret i arket i begge led **(nyt for H)** | `test_samme_person_som_en_skjult_person_stopper_foer_*`; DB `findes_i_forvejen`, `aegtefaellen_findes_i_forvejen` |
  | `IMPORT_REGEL_ORIGIN_INVALID`: klyngens oprettelsespost er ikke oprettet; `IDENTITY_RULE_OPRETTELSESPOST*` | H, T | `MANIFEST_OPRETTELSESPOST_MANGLER`; ark `klynge_alene`, `klynge_uden_post`, `post_optaget` | `test_oprettelsespost_er_klyngens_medlem_med_stamtavleplacering`; ark |
  | `IMPORT_REGEL_MAALPERSON_IKKE_AFDOED` | H, T | `KAEDE_MAALPERSON_IKKE_AFDOED` | `test_kort_samme_til_en_person_der_ikke_er_afdoed_stopper_foer_godkendelsen` |
  | `IMPORT_REGEL_DOEDSGRUNDLAG`, `*_DOEDSGRUNDLAG`, `*_KORT_MANGLER`, `*_KORT_FORAELDET` (S5, S6) | H, T | `venter_paa_doedsgrundlag`; kortets sha binder grundlag og bogens tekst; grundlaget læses igen før skrivning | `test_nej_paa_hovedpostens_doedskort_afgoeres_foer_godkendelsen_fryses`; DB »forældet dødskort« |
  | `IMPORT_VIELSE_IKKE_FAMILIE` | T | tillægget skriver selv `familie` på alle hendes vielser; `MANIFEST_TILLAEG_VIELSE_MANGLER` | `test_familie_paa_en_aegtefaelle_der_ikke_oprettes_stopper_tillaegget` |
  | `IDENTITY_RULE_DISPOSITION`, `_IDENTITET_*`, `PERSON_FROM_PERSONA_IDENTITET_DRIFT`, `SPOUSE_CREATE_IDENTITET_DRIFT` | H, T | rækken bygges af den låste godkendelse; et ændret svar stopper med `KAEDE_IDENTITET_AENDRET` eller `KAEDE_TILLAEG_AENDRET` | `test_codex1_*`, `test_frosset_tillaeg_foelger_databasen_*` |
  | `PERSON_FROM_PERSONA_PERSON_FINDES` | H | `KAEDE_POST_HAR_PERSON` **(nyt)** | `test_post_der_har_en_person_i_forvejen_stopper_foer_godkendelsen_fryses`; udvælg |
  | `PERSON_FROM_PERSONA_PLACERING` | H | udvælgeren stiller kun slægtskort efter S5's eget krav **(skærpet)**; en post, S5 ikke kan oprette, giver `venter_paa_daekning` | `test_en_hovedpost_s5_ikke_kan_oprette_vises_foer_godkendelsen_fryses`; udvælg |
  | `PERSON_FROM_PERSONA_SLAEGTSKORT_MANGLER`, `_SLAEGT_*`; `MEMBERSHIP_CREATE_SLAEGT*` | H | slægtskortet er en del af hovedgodkendelsen; kun importens egne slægter kan vælges | `test_aabent_doedsgrundlag_og_slaegtkort_fra_godkendelsen_venter` |
  | `SPOUSE_CREATE_HOVEDPERSON_*`, `SPOUSE_CREATE_NAME_TITLE` | T | »opret ny« er spærret (`kan_ikke`) | sm; ark `test_aegtefaelle_med_titel_*` |
  | `SPOUSE_CREATE_NAVN_MANGLER` | T | »opret ny« er spærret uden navn **(nyt)** | ark `test_aegtefaelle_uden_navn_kan_ikke_oprettes` |
  | `FAMILY_CREATE_BARN_KONFLIKT`, `_AFVIGER`: barn og forælder er blevet én person | H, T | `KAEDE_FAMILIE_SAMME_PERSON`; ark `barn_er_foraelder`, `barn_som_aegtefaelle` **(nyt)** | `test_familiens_umulige_svar`, `test_aegtefaelle_som_er_hovedpersonens_barn_*`; ark |
  | `FAMILY_CREATE_BARN_KONFLIKT`: barnet i to familier | H | `KAEDE_FAMILIE_TO_FORAELDRE`; ark `barn_to_gange` **(nyt)** | `test_barn_med_to_foraeldre_stopper_foer_godkendelsen_fryses`; ark |
  | `FAMILY_CREATE_BARN_KLAUSUL`, `_PAR_MANGLER`, `INTERPRETATION_ACCEPT_FAMILIE*` (tekstdel) | H | `KAEDE_FAMILIE_UENS_KLAUSULER`; navneparrene besvares før låsen | `test_uens_boerneklausuler_*`, `test_navnepar_stilles_som_kort_foer_hovedgodkendelsen_fryses` |
  | `FAMILY_CREATE_KLAUSUL_UKENDT`, `_FLERTYDIG`, `_TEKST`, `_FREMMED`: databasen har ingen, flere eller en anden klausul, hvor børnene står | H | `KAEDE_FAMILIE_KLAUSUL` med forældreposten og grunden **(nyt)**: `boerneklausul_kontrol.sql` slår op som S8, for hver familie, S8 skriver | `test_en_boerneklausul_s8_ikke_kan_bruge_*`; udvælg |
  | `IMPORT_PERSON_FREMMED` (S7, S8: posten er bundet til en person, der findes i forvejen) | H, T | leddet udelades og vises som opgave før låsen | DB `findes_i_forvejen`, `aegtefaellen_findes_i_forvejen` |
  | `FAMILY_MARRIAGE_PROMOTION_UGYLDIG`, `_IKKE_AEGTEFAELLE`, `_AFVIGER`: samme par to gange, eller gift med sig selv | T | kortet »samme par« (`_dobbeltpar_kort`); ark `samme_par`, `gift_med_sig_selv` | gm `test_samme_par_*`; ark; DB `fuld` |
  | `FAMILY_CREATE_VIELSE_UDEN_FAMILIE`, `FAMILY_MARRIAGE_VIELSE_UDEN_FAMILIE` | H, T | udvælgeren tager kun vielser med rækken `familie` | DB `fuld`, `svar` |
  | `FACT_CREATE_IKKE_OPRETTELSESPERSONA`, `KOEN_RULE_IKKE_OPRETTELSESPERSONA`, `MEMBERSHIP_CREATE_IKKE_OPRETTELSESPERSONA` | H | udvælgerne tager kun de poster, importen opretter en person af | udvælg; DB `fuld` |
  | `IMPORT_SKREVET_DAEKNING_MANGLER` | H, T | `venter_paa_daekning` (hullerne vises før låsen) | `test_daekningshuller_*`; DB `huller` |

  - **De øvrige koder udløses ikke af et svar.** Listen er regnet af `schema.sql`: alle afvisninger i de 15 funktioner (skrivere og hjælpere) minus tabellen.
    - Form, opsætning og ændret database: alt på `_IMPORT_KRAEVET`, `_ISOLATION`, `_PAYLOAD_UGYLDIG`, `_PROFIL_UGYLDIG`, `_UKENDT`, `_FREMMED`, `_DRIFT` og `_GODKENDELSE_MANGLER`, samt
      `REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED`, `EVIDENCE_ACTOR_REQUIRED`, `KOEN_RULE_FOREIGN_CHANGE_SET`, `IMPORT_STATUS_UGYLDIG`, `IMPORT_SKREVET_BATCH_AABEN`. Trinnets egen prøve afviser dem.
    - Udvælgeren eller byggeren laver elementet efter samme krav, så rækken aldrig sendes: `PERSON_FROM_PERSONA_OPRETTELSESGATE`, `_RECORD_MANGLER`; `SPOUSE_CREATE_OPRETTELSESGATE`, `_IKKE_AEGTEFAELLE`;
      `SPOUSE_NAME_IKKE_AEGTEFAELLE`, `_TITLE`, `_KLAUSUL_FORAELDET`, `_DISPOSITION` (en vielse disponeret `nn` eller `uden_navn` springes over), `_ANDEN_AFGOERELSE`;
      `FAMILY_CREATE_PERSONA_UBUNDET`, `_ORDINAL`, `_AEGTEFAELLE_MANGLER`, `_IKKE_AEGTEFAELLE`, `_BARN_FAMILIE`, `_BARN_PERSONA`, `_BINDING_UGYLDIG`;
      `FAMILY_MARRIAGE_PERSONA_UBUNDET`, `_FAMILIE_MANGLER`, `_FAMILIE_HOVEDPERSON`, `_IKKE_ACCEPTERET`, `_ANDEN_FAMILIE`, `_ORDINAL`;
      `INTERPRETATION_ACCEPT_PAKKE`, `_PRAEDIKAT`, `_VAERDI`, `_OPRINDELSE`, `_VIELSESNUMMER_MANGLER`, `_REDAKTOER_AFGOERELSE`, `_ANDEN_AFGOERELSE`;
      `MEMBERSHIP_CREATE_IDENTITET_MANGLER`, `_PLACERING`, `_KONFLIKT`; `FACT_CREATE_RECORD_MANGLER`, `_IKKE_ACCEPTERET`, `_REGEL`, `_IDENTITET_MANGLER`, `_VAERDI_FORM`, `_VAERDI`, `_DATO_RAW`, `_HAR_STED`,
      `_DATO_UGYLDIG`, `_SIDE`, `_PROMOTION`, `_CACHE_INVALID`; `IMPORT_UDSKUDT_UGYLDIG`, `UDSKUDT_FORTOLKNING_IKKE_GAELDENDE`, `UDSKUDT_FORTOLKNING_FORKERT_FAMILIE`, `IMPORT_SKREVET_UDSKUDT_IKKE_FORBEREDT`.
    - Køn: `KOEN_RULE_IDENTITET_MANGLER`, `_KILDE_ART_IKKE_VERIFICERBAR`, `_KILDE_FREMMED_PERSONA`, `_KILDE_PRAEDIKAT`, `_KILDE_STATUS`, `_KILDE_VAERDI_FORM`, `_KILDE_UDEN_KOEN`, `_KILDE_UENIG`, `_SKRIV_INVALID`. Kortets
      eneste svar er at lade kønnet stå tomt, og det sender ingen række; det kan gives efter låsen.
    - Bogens data, ikke svaret, og ikke kontrolleret før låsen: en post med to navne, to fødsler eller to dødsfald (`FACT_CREATE_FAKTUM_FINDES`), en post uden brødtekst
      (`PERSON_FROM_PERSONA_NARRATIV_UGYLDIG`) og en fremmed stamtavleplads på personaen (`PERSON_FROM_PERSONA_PLACERING_KONFLIKT`). Målekørslen gik igennem uden dem.
  - **Det, kun serveren kan sige:** ændres databasen efter låsen (en person skjules, sættes til levende eller får en person fra anden side), stopper trinnet hos serveren. Skjules en person, går kæden videre, når
    hun er synlig igen (DB `findes_i_forvejen`).
  - **To kendte rester, som ikke kan opstå med de nuværende skrivere:** (1) gate A og dødsgrundlagene læser hver sin population; de er ens, fordi en identitet aldrig skrives som `proposed` (målt på kopien: 101 og 101).
    (2) En ægtefælle-persona i to vielser, hvor den ene er disponeret i hovedgodkendelsen, ville mangle i tillægget; `relation_persona` laver én persona pr. vielse.
  - **Arkets bekræftelse** af, at to poster er samme person i databasen, håndhæves kun ved indlæsning af klik-arket. Kæden kender den ikke, for serveren tager imod begge bindinger (DB `to_poster_til_samme_person`, til
    skrevet import); forælder og barn stopper begge steder.

## 9. Målekørslen på en kopi (køreplan)

**Kørt 23/12.** Resultatet står i `maalekoersel.md`. Tallene nedenfor er rettet efter kørslen; planen kan bruges igen til generalprøven.

Formålet er **kun tal**: hvor mange kort projektejeren får, og hvad der ville standse den rigtige kørsel. Intet svar herfra genbruges. Controlleren kører den fra repo-roden; mapper og logge er 0700/0600
uden for repoet (`KAEDE_MAPPE_I_GIT` stopper en kædemappe i et repo, der ikke ignorerer den; fejlteksterne står i kædemappens `sidste-fejl.txt`), og bogens tekst må hverken i chat, commits eller issues. **Rør ikke prod**, `ie_l1a_*` eller andres baser.

**Øvelsens kædemappe genbruges aldrig til prod.** Hele mappen (`rygrad/`, autorisationer, svar) hører til kopien. Den rigtige kørsel starter i en ny, tom mappe. Kæden afviser øvelsens mappe mod prod, også når
kun L1a har kørt i den (`KAEDE_FROSSEN_AFVIGER`), men reglen gælder også de filer, kæden ikke kan kende igen: pakken med foreløbige svar og `rygrad-autorisationer.json`.

1. **Kopi.** Restore det seneste dump fra efter §110 (`navn-rens`) til en ny base `l1bm_<dato>`. Sæt `PGHOST=/tmp`, `PGPORT=5432`, `PGDATABASE=l1bm_<dato>` og `DAA_REIMPORT_ACTOR_ID`, og intet andet `PG*`. Kør
   `ANALYZE`; en frisk restore har ingen statistik. Alle kald af `run_import_chain.py` og `byg_godkendelse_input.py` nedenfor får `--lokal-kopi`.
2. **Profiler.** `prepare_import_chain.py --kun-profiler` med L1a's 12 profiler plus `--rygrad-profil …/daa-2018-20-r2-rygrad-v1.json` og
   `--relationspersona-profil …/daa-2018-20-r2-relation-persona-v1.json`. Registrér alle 14 som i L1a (`2026-12-03-7b-l1a-evidens.md`, Task 13 trin 1a), kald `red_create_import` med hele listen, og
   tag før-snapshottet.
3. **L1a** som kopi 3 (samme plan, trin 2-2b, og `7b-l1a/kopibevis.md`): fase 1, S0-S2, fase 2, S2b, S3 fra cachen, S4. Nye modelkald er et tegn på, at input er ændret: stop og find årsagen.
   Resultatet skal være kopi 3's tal: 101 personaer, 104 poster, 93 placeringer. Krydstjekkets åbne afvigelser besvares i dets egen afgørelsesfil.
4. **Første L1b-prøve, uden svar.** Skriv en L1b-pakke uden afgørelser, byg inputfilen med `byg_godkendelse_input.py`, og kør kæden med `--dry-run --rygrad`. Den skal stoppe ved `klynge-a` med
   identitetskortene. **Tæl:** identitetskort (målt 18: 14 med en prod-kandidat, som i `gate-maaling.md`, og 4 uden navn eller fra en usikker klynge).
   Hvert trin i svaret viser `udeladt` (udvælgerens antal) og `sprunget_over` (`{klasse: {grund: antal}}`: det, byggeren ikke sender). Notér begge for alle trin på kopien; et uventet
   stort tal er en fejl i input eller regler, og det skal ses, før den rigtige kørsel fryser noget.
5. **De næste kort uden at svare.** Kæden viser én kortart ad gangen. Kør derfor også `udvaelg_godkendelse.sql` direkte (kun læsning, til en 0600-fil) og tæl kun: poster i `doedsgrundlag` med
   `regel_opfyldt = false` (dødskort for hovedposter, målt 26), kort for slægter (målt 8), og `huller`: poster uden person (målt 3, slægtsteksterne) og frie markører (målt 11: de ti »Gift med NN«
   og Walstorps ene). Navneparrene står i inputfilens `navnepar` (målt 2); kæden stiller dem som kort (`venter_paa_navnepar`), når dækningskortene er besvaret. **Her er hovedgodkendelsens kort talt. Vis projektejeren tallene, og stop.**
6. **Resten kræver svar og skriver i basen.** Fortsæt på den samme kopi i den samme kædemappe: L1a's `--apply` har bundet dem til hinanden, så kædemappen kan ikke flyttes til en anden base
   (`KAEDE_FROSSEN_AFVIGER`). Tag først en urørt kopi til opslag (`createdb -T l1bm_<dato> l1bm_<dato>_foer`). Skal punktet køres om, er det en ny restore, en ny kædemappe og L1a igen. Giv foreløbige svar, mærket »måling« i begrundelsen: »afdoed« på dødskort,
   `ny_person` på identitet, `ikke_oprettet` på slægtsteksterne, `overset_godkendt-1` på »Gift med NN« og `uden_foraelder_i_importen` på navneparrene. Kør `--apply`, til trinnet er frosset og venter på
   autorisation; udsted den til manifestets sha, og kør igen med det samme. Prøven gentages ikke, så de 10 minutter bruges kun på kontrollerne og skrivningen. Ved `relationspersona`: `relation_persona_input.sql`,
   `relation_v3_rows.sql`, `relation_persona_extract_v3.py`, `byg_relationspersona_manifest.py`.
7. **Tæl undervejs:**

   | Hvad | Hvor tallet står |
   |---|---|
   | Åbne kort pr. art: identitet A og B, dødsgrundlag (hovedposter, ægtefæller), slægt, køn | driverens `aabne_kort` ved hvert stop |
   | Ægtefællekort: identitet B og dødskort i tillægget | `klynge-b` og `tillaeg`; `udvaelg_tillaeg.sql` giver dødskortene, før identitet B er besvaret |
   | »Gift med NN« og slægtstekster | `venter_paa_daekning` ved `godkendelse` |
   | Parkerede vielser pr. årsag | linjen `RELATION_EXTRACT_OK … parkeret={…}`, kun importens egne poster (træk `udeladt_fremmede` fra) |
   | Udeladte | `udeladt` ved `s5` (uden placering eller dødsgrundlag) og `tillaeg` (ægtefæller uden for tillægget) |
   | Vielser overladt til tillægget | `vielser_til_tillaeg` ved `godkendelse` |
   | Hårde stop, de to i »Før Task 21« punkt 2 og byggernes øvrige | `MANIFEST_OPRETTELSESPOST_MANGLER` ved `godkendelse`, resten ved `s8-familie`; `co_principal` først ved `s8-medlemskab`. Fejlen nævner kun det første element: tæl som nedenfor |
   | Dækningshuller, der er tilbage | `daekning`; hvert er en disposition, hovedgodkendelsen mangler |
   | VII-3: står de to alternativer som to vielser eller som `dublet`? | målt: to vielser. `delte_klausuler` i tillæggets rapport og `deler_klausul_med` på kortene |
   | Tid pr. trin | loggen; `daekning` især |

   De hårde stop tælles for sig, når `daekning` er 0: kør `udvaelg_familie.sql` (`-v navnepar=` er `navnepar` fra inputfilen uden de besvarede par) og `udvaelg_membership_create.sql` til hver sin 0600-fil, og giv
   elementerne til byggerne. Det skriver kun antal pr. stop:

   ```python
   # python3 - <udvælgerens fil> .claude/skills/daa-extract/references/reimport-profiles/daa-2018-20-r2-rygrad-v1.json
   import json, sys
   from collections import Counter
   sys.path.insert(0, ".claude/skills/daa-extract/scripts")
   import build_import_manifest as bim
   from reimport_profile import load_profile
   p = bim.kaedeprofil(load_profile(sys.argv[2]))
   ud = (bim.PAYLOAD_BYGGERE[e["dependency_class"]](e, None, p) for e in json.load(open(sys.argv[1]))["elementer"])
   print(Counter(u["kort"] for u in ud if u and "kort" in u))
   ```

   Stopper kæden på et hårdt stop, så notér antallet, og afslut. Ret ikke data for at komme videre.
8. **Hvor de rigtige kort besvares.** Ikke her og ikke i chatten: projektejeren får ét klikbart HTML-ark (`kort_ark.py`; ingen eksterne kald, 0600, intet forvalgt) med alle kort, samlet pr. person.
   `byg` laver det af kædens frosne filer og en læse-kun visning (`kort_ark_visning.sql`, som selv maskerer enhver, der ikke er registreret som afdød); `indlaes` kontrollerer svarene og skriver
   L1b-pakken. Pakken prøves mod kædens egne funktioner, før den skrives, og bærer arkets hash i hver `begrundelse`. Pakkens sha godkendes som før.
   Er svarene et forslag fra en anden, står det i svarfilens valgfrie felt `afsender` {foreslaaet_af, godkendelse}. Godkendelsen {af, dato, svar_sha256} gælder netop de svar; ændres ét, er den
   forældet (`ARK_GODKENDELSE_FORAELDET`). Uden godkendelse afvises filen (`ARK_FORSLAG_IKKE_GODKENDT`), undtagen med `--proeve-uden-godkendelse`. Så er **hele** pakken en prøve, også når
   andre svarfiler er projektejerens egne: det står i pakkens felt `svarkilde` {proeve, svarfiler, segl_sha256}, som seglet binder til resten af pakken. Uden for `--lokal-kopi` afviser kæden en
   prøve (`KAEDE_FORSLAG_IKKE_GODKENDT`), en pakke med svar uden feltet (`KAEDE_SVARKILDE_MANGLER`) og en ændret pakke (`KAEDE_SVARKILDE_BRUDT`, også på en kopi). En pakke uden svar må mangle
   feltet; den bruges til de første kort. Svarer man på kønskort, sker det også i arket: de opstår først efter S5, så byg et nyt ark, og indlæs begge svarfiler. Et forslag kan ikke forudfylde et nyt ark (`ARK_FORSLAG_IKKE_HANS`).

   *Kan svar fra kopien bruges i prod?* Ja, for alle arter, når bogens tekst, S3-pakken og profilerne er de samme. Ingen sha rummer import-id, kørsel, batch-id eller id'er på importens egne personer.

   | Kort | Sha'en binder | Stilles igen i prod, når |
   |---|---|---|
   | Dødskort | årstal, dødsfaktum, grænse, bogens tekst | en af dem er ændret |
   | Slægt | postens nøgle og slægterne, **ikke teksten** | arkets egen binding afviger |
   | Dækning (hovedpost, klausul) | **kun nøglen** | arkets egen binding afviger |
   | Navnepar | nøglen og begge posters tekst | en af dem er ændret |
   | Identitet A og B | navn, årstal, score og person-id for kandidaterne i basen | en kandidat er kommet til, ændret eller fjernet (kopiens person-id'er er prods) |

   Kædens sha er altså ikke nok for slægt og dækning. Den mindste sikre ændring er arkets `binding_sha256` (nøgle, sha, bogens tekst, svarmuligheder, kandidater); kæden og databasen er uændrede.
   I prod bygges arket igen, og `indlaes --ark <projektejerens> --aktuelt <prods>` tager kun de svar, hvor alt er ens. Resten tælles og stilles igen. En pakke fra kopien må ikke lægges direkte ind i prod.
   Det sker to gange: når kæden stopper ved de første kort, og når den stopper ved ægtefællerne (deres kort findes først dér, og de afhænger af svarene om hovedposterne).

   »Ved ikke« om en person bliver til `opret_ikke`; om alt andet bliver kortet stående åbent. »Samme person« på en hovedpost betyder, at importen ikke kan oprette hendes eller hans ægtefæller
   (`hovedperson_egen`): arket siger det på svaret, og ægteskabet skal tilføjes i Redaktionen. Målesvarene læses aldrig: arket bygges med en tom pakke.
9. **Renset tekst og fortrydelse (#783, §110), på endnu en kopi** (`createdb -T l1bm_<dato> l1bm_<dato>_rens`, når importen er skrevet). Prøven viser, at en tekst, der er fjernet fra ændringsloggen, ikke
   kommer igen, når importen fortrydes bagefter. Kør den i psql; notér kun tal.
   1. *Kan den rigtige rensning ramme importen?* `red_rens_navn_i_log` på et sted i en af importens tekster (fra `red_person_navn_i_log`) skal give `RENS_KAN_IKKE: publiceringshistorik`.
   2. *Efterlign en rensning.* Sæt på kopien `efter.tekst` til `[tekst fjernet]` (uden `fts`) i importens `narrative`-poster i `change_event` og `renset_at` på deres sæt; `koersel2` i
      `tests/sql/test-import-tillaeg.py` viser sætningerne. Tæl posterne.
   3. `red_fortryd_change_set` på et af sættene skal give `FORTRYD_RENSET`, også med `p_force`.
   4. *Fortryd importen* med de rigtige writere (`tests/sql/import-kontrol/tillaeg-genaabn.sql` viser rækkefølgen; aktøren er kopiens). Den skal lykkes. Antallet af rensede poster er uændret,
      ingen `narrative`-post i `change_event` har fået en tekst tilbage eller er ny, og importens tekster er væk fra `narrative`.
   5. *Bagefter* kan den rigtige funktion rense de gamle poster, fordi publiceringshistorikken er slettet med importen. Kørsel 2 skriver derimod bogens tekst igen, også navnet: skal et navn væk for altid,
      er en rensning af loggen ikke nok.

   Prøvet på opdigtede data 23/12: alle fem punkter holder. Importens fortrydelse sletter efter sin egen skriveliste; den læser ikke `change_event` og går ikke gennem `red_fortryd_change_set`.
10. **Aflevér** tallene som `7b-l1b/maalekoersel.md` (kun tal og hashes), og spørg, før kopierne og arbejdsmapperne slettes.
