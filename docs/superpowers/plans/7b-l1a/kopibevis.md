# 7b L1a — kopibevis (Task 13)

Kun tal og hashes. Kørt 2026-12-06/07 på en lokal restore af prod efter L1a's writere (§89) med `main` `9b593654`
(inkl. #651, afvisningsregel v3). Importen skrev kun på kopien. Ingen bogtekst; arbejdsfiler med tekst (stikprøveark,
detaljefiler) ligger lokalt uden for repoet.

Det er tredje kopi. Kopi 1 og 2 stoppede ved S3: alle 44 claims, som afvisningsregel v2 sorterede fra, var
`mention.organization` (z). Projektejeren valgte 6/12 at læse den kendte stavevariant som `mention.organisation`
(afvisningsregel v3, PR #651, issue #650 for prompten). Kopi 3 er kørt forfra på samme dump.

## Kopien

| | |
|---|---|
| Dump | `daa-prod-20261206T073105Z-kopibevis.dump`, 21.812.799 B, sha256 `b9db3bdf8945ca5faffad7d4d20eecb4f8624cacda4f571aac8c260aec486b26` (uden for repoet) |
| Restore | 9 kendte restore-advarsler (samme som generalprøven 4/12); 1.802 personer; 0 importer |
| Base | `ie_l1a_kopibevis3` (unix-socket), import `434f852d-dfca-49f4-96d6-6c842b2ef86e` |
| Afgrænsning | Dumpet er fra før §90 (slægtens våben, i prod 7/12). L1a's writere og værktøj er de samme; §90 er ikke med på kopien |

## Kæden

| Trin | Grundlag |
|---|---|
| 1a | 12 profiler registreret og kontrolleret mod fil; før-snapshot 107 relationer / 154.118 rækker |
| Fase 1 | `FASE1_SHA` `76506c8aec673118b53ff099bbb0fc3293777f4dbaa3a467651ee764e613b667`; tal 3 / 104 / 104 / 101 / 44 / 93; 402 afgørelser alle ja; 8 unummererede uden placering |
| Pakke (trin 2.1) | `package_sha256` `b9ce9cecf34cb900e8bab486891118d8250de7f7946bc0428a6ac5c8ba036fca`, godkendt af projektejeren 6/12 (bytes uændrede i kopi 2 og 3) |
| Fase 2 | `FASE2_SHA` `96f9cf930f590ecc8fdb309e53c42dc09890107b29b41a694a1c74934b51da60`; 101 mentions; S2b → `klar_til_s3` |
| S3-runnermanifester | `person_post` `ed33ddc9547014a6a0a1e53fed4ce2ea066178707e89a1b70850fa5bde193849`, `slaegt_tekst` `c8fc19939fdf12e8fbedf483076674d744cdbbc1444d5a6c9658b1d051820c01` (projektejerens GO 7/12) |
| S3-pakke (trin 2a.1) | `package_sha256` `eabb9b7b008b48322885b896bc6c6b8b1b9577ece0606ef73c94b6f19778b553` (104 records), godkendt af projektejeren 7/12 efter stikprøven |
| S3-manifester | `person_post` fil `e27c981f12e02e082de138c4439bf11ce8944eead05a5105cab4a09d83ccdb18`, preview `b6cc906a105507fab4b62d8992332560ce9aa478dd71fa077defd39138aabf2c` (101 elementer); `slaegt_tekst` fil `4082e7d5ae699a82703161bce93ab020be2223b5d6c9264513827d9bac3c0307`, preview `ae83025d4081df4898ea4c26bc76166fa825e8ab376843d6c26c7f9174fe621d` (3 elementer); begge prøvet med `--dry-run` før apply |
| S4 | `header_evidence` + `record_placement` finalized; kæden `faerdig` |

S0-S2b og S4 er kørt med `run_import_chain.py`; S3 er to særskilte importbatches (én pr. profil) mellem kørslerne.

### Modelkørslen (S3, valgregel `to-terra-sol`)

- Alle svar fra cachen (prompt 1.2.0; runner-input byte-ens med kopi 2): 0 nye modelkald.
- `person_post`: `foerste` 43, `sol` 58; 100 grønne, 1 delvis (1 `VALUE_NOT_VERBATIM`). `slaegt_tekst`: `foerste` 1, `sol` 2.
- Enighed mellem de to Terra-kørsler (andel `valg=foerste`): 44 af 104 (42 %).
- Ukendte prædikater frasorteret: 0. Omskrevne stavevarianter (`mention.organization` → `mention.organisation`): 44.
- Stikprøve af Sols afgørelser (frø 20261207, 10 af 60): 9 i orden, 1 usikker (`slaegt-tekst:walstorp`).
  **Kendt tab:** Sols valg for Walstorps slægtstekst mangler 2 `lineage.introduction`-resuméer, som Terra havde.
  Projektejeren godkendte pakken med tabet noteret.

## Skrivelisten

4.872 rækker:

| Tabel | Klasse | Op | Rækker |
|---|---|---|---:|
| `slaegt` | skelet | INSERT | 3 |
| `lineage` | skelet | INSERT | 7 |
| `lineage_scheme` | skelet | INSERT | 3 |
| `lineage_scheme_entry` | skelet | INSERT | 4 |
| `lineage_scheme_entry_lineage` | skelet | INSERT | 4 |
| `private.source_rendition` | skelet | INSERT | 1 |
| `private.extraction_run` | skelet | INSERT | 10 |
| `private.source_record` | skelet | INSERT | 104 |
| `private.source_record_occurrence` | skelet | INSERT | 148 |
| `private.source_record_anchor_event` | skelet | INSERT | 104 |
| `private.source_observation` | skelet | INSERT | 295 |
| `private.clause_disposition` | skelet | INSERT | 274 |
| `private.source_mention` | skelet | INSERT | 104 |
| `private.source_persona` | skelet | INSERT | 101 |
| `private.source_persona_mention` | skelet | INSERT | 101 |
| `private.interpretation` | skelet | INSERT | 1.409 |
| `private.interpretation_observation` | skelet | INSERT | 1.425 |
| `private.source_record_placement` | skelet | INSERT | 93 |
| `private.source_record_placement_decision` | skelet | INSERT | 93 |
| `private.reimport_batch` | audit | INSERT / UPDATE | 12 / 12 |
| `private.reimport_authorization` | audit | UPDATE | 12 |
| `private.reimport_event` | audit | INSERT | 553 |

0 rækker i `person`, `narrative`, `family`, `family_member`, `fact`, `relation` og `place`.

## Resultater (planens trin 3)

- **Records og personaer:** 101 `person_post` (93 nummererede + 8 unummererede) og 3 `slaegt_tekst`; alle 101
  personposter har en persona (101 personaer). De 8 uden placering ligger på s. 379 (5), 406 (1) og 409 (2, efter
  slutlinjen).
- **Forslag for alle 104:** 1.409 `proposed` (1.387 på personposter, 22 på slægtstekster): event 123, mention 770,
  property 437, relation 79.
- **Placeringer:** 93, alle `accepted`/`ingest`, i de tre nye skemaer (15 / 25 / 53); 0 i skemaer, importen ikke har
  oprettet.
- **Henvisningsposter (S10):** 0 rene henvisningsposter. 3 personposter har en krydshenvisning »se nr. N« i
  biografien; én af dem er en kort unummereret post med en usikker identitetsnote og hører til L1b's klyngning (kort).
- **Reventlows preview = dagens placeringer:** for kilde 1's 580 records med en placering i en slægt, importen ikke
  har oprettet, byggede målescriptet payloads fra r1's overskriftskørsel (`399b953d-aac7-55de-a65e-4325b281077f`,
  rendition `2dd5cf8408943ccc50ac4d89dcbd08ac3b49a90fdabd1ddcbd7b22d218026563`) med S4's egen bygger
  (`build_creation_preview._placement_element`). `record_placement_preview` gav samme semantik og samme
  `header_ids` som `source_record_placement_current` for 580 af 580 (0 afvigelser, 0 fejl). Negativ kontrol: én
  forstyrret payload (`printed_number`) gav 579 ens og 1 afvigelse.
- **Sammenligning:** før → efter 4.860 diffnøgler, alle NY (0 ÆNDRET, 0 SLETTET), alle på listen; 0 fund.
- **Reventlow uberørt:** `uberoert.sql` uden tilladelsesliste: `UBEROERT_OK 0` (154.117 eksisterende rækker, 0 fremmede).
- **Id-fri indholdshash:** `TOTAL 4e6a32a657d2756726578a69648417f0216c6aac5ed33248eb4b7182e0d2b2b7` (4.283 linjer,
  alle NY; 41 nøgleregler, 3.477 nøgler, 0 nøglefund). L1a's strukturtjek (stabile nøgler, L0's videregivelse) er
  dermed med i TOTAL.
- **Udskudte rækker (S8):** se nedenfor; tallet afgør ikke spec-punkt 28.
- **Fuld `db-verify`:** 203 OK, 0 FEJL, 0 sprunget over (54 s), efter de to kendte prod-forhold er efterlignet på
  kopien som i generalprøven 4/12: `service_role`-retten på `red_ret_ocr_paastand` fjernet, og prods
  standardrettigheder for funktioner sat for den lokale ejer.
- **Redaktionens køer** (som redaktøren): `red_source_persona_queue` for kilden viser 933 rækker, heraf alle 101
  importpersonaer (`proposed`, uden person); `red_source_persona_detail` og `…_history` kører for 101 af 101 uden fejl;
  `red_match_personer` kører. Placeringer uden person vises ikke som fejl.
- **Anon:** kan læse importens strukturrækker (3 slægter med status `inactive`, 7 linjer, 3 skemaer, 4 entries); har
  ingen `USAGE` på `private`; importen skrev ingen person-, tekst-, familie- eller faktumrækker, så der er intet
  personligt at læse.

### Udskudte rækker (S8)

Relationsforslag: 41 ægteskab, 14 forælder, 24 barn. Forslagenes værdi har kun `raw` (navnet); årstal mangler.

| Måling | Antal |
|---|---:|
| Kandidater med tier `auto`/`review` (generatoren, alle offentlige personer) | 0 |
| Ægteskabsforslag, hvis bedste kandidat har samme efternavn som modparten | 1 |
| Kendt reel udskudt række (positiv kontrol: ægteskab med en offentlig Reventlow; generatoren rangerer den rigtige person som nr. 1, score 0,556) | 1 |

Generatorens review-grænse er 0,7, og et navn uden årstal giver højst 0,6 (`packages/core/src/matchUdgaver.ts`, om
ægtefæller uden årstal). Forældre- og barneforslagene har kun fornavne og ligger i de nye slægter selv. **»0« betyder
derfor, at generatoren ikke kan se dem, ikke at der ingen er.** Mindst 1 række er reel. Om mekanismen for udskudte
rækker skal bygges (spec-punkt 28), afgør projektejeren i L1b.

## Tid

| Trin | Tid |
|---|---:|
| Batches (12, oprettet → finalized i basen) | 0,1-4,0 s (S3 forslag `person_post` 4,0 s) |
| Snapshot før / efter | ikke logget på kopi 3 (16 s på kopi 1, samme dump) / 18 s |
| Sammenligning | 4 s |
| `uberoert.sql` | se nedenfor |
| Indholdshash | 36 s |
| Fuld `db-verify` | 54 s |

**Fund og rettelse — forældet planner-statistik.** Første kørsel af `uberoert.sql` lige efter snapshottet hang i
9.292 s på RØRT-sætningen og blev afbrudt (den læser kun; transaktionen blev rullet tilbage). Samme sætning tog 0,1 s
isoleret. Årsagen er genskabt: med autovacuum slået fra på `import_kontrol.snapshot` ramte samme sætning lige efter et
nyt snapshot `statement_timeout` på 120 s (prods loft); efter `ANALYZE import_kontrol.snapshot` (1 s) tog hele
`uberoert.sql` 6 s. `snapshot.sql` kører nu `ANALYZE` på snapshot-tabellerne før commit (denne PR, med en test, der er
rød uden rettelsen). Genskabelsen med den rettede `snapshot.sql`, autovacuum slået fra og ingen manuel `ANALYZE`:
snapshot 21 s, `uberoert.sql` 5 s uden timeout. Ved normal kørsel tog `uberoert.sql` 29 s efter autoanalyze.

Snapshot-tiden varierede: 18 s, 90 s og 21 s for samme ca. 164.000 rækker (90 s med autovacuum slået fra og ca.
318.000 rækker i tabellen). Årsagen til de 90 s er ikke fundet. Alle målinger er under 2 min.

## Hvad beviset ikke dækker

- Personer, navne, familier, medlemskaber og fortrydelsen: L1b. Rundturen (skriv → aktivér → skjul igen → fortryd →
  genkør) køres først i L1b's kopibevis.
- Udskudte rækker (S8): målegrænse som beskrevet ovenfor.
- Sols 2 manglende resuméer i Walstorps slægtstekst (kendt tab). Prompten skal næste gang nævne
  `mention.organisation` (issue #650); Reventlows organisationsomtaler fra 6c-3 følges op samme sted.
- §90 (slægtens våben) var ikke på kopien.
- Tiderne er fra en lokal maskine.
