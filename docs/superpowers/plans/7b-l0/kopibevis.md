# 7b L0 — kopibevis (Task 13)

Kun tal og hashes. Kørt 2026-12-02 på en lokal restore af prod efter L0 (§76) og kort spor 3 (§78), med
`tests/sql/test-import-ende-til-ende.sh` i kopi-tilstand (`E2E_KOPI_BASE=l0kopi E2E_ANTAL=200`) på grenen
`feat/7b-l0-vaerktoej` (HEAD `e871ad4c`). Alle records, personer og navne i importen er opdigtede og blev kun skrevet
på kopien. Ingen bogtekst.

## Kopien

| | |
|---|---|
| Dump | `daa-prod-20261202T215924Z-kopibevis-l0.dump`, 21.674.167 B, sha256 `02adb4250a255212d742c8cadbd9f83de1c4df60ee595136cc8b74b7ccc1fac8` (i `~/.private`, ikke i repoet) |
| Restore | `pg_restore --no-owner` exit 1 med 8 fejllinjer (samme kendte Supabase-artefakter som ved L0-ceremonien, §76), derefter `ANALYZE` |
| Paritet mod prod (læst samme aften) | 1.802 personer, 104 `trg_creation_import`, 1 redaktør, seneste `change_set` 7717 — ens; prods `private.creation_import` tom |
| Katalog | 107 tabeller i `public`/`private`; kontrakt v2 |

## Importen

Én import, én batch: 200 `source_evidence` + 200 `person_create` (400 elementer). I antal elementer er det over
L1a/L1b's forventede størrelse for de to slægter (73 personer), men kun med L0's to klasser (se I4 nedenfor).
Skrivelisten fik 5.406 rækker i alt: 5.405 fra batchtransaktionen og 1 fra replayen (autorisationens audit-UPDATE;
tabellens »2 (inkl. replay)«):

| Tabel | Klasse | Op | Rækker |
|---|---|---|---:|
| `change_event` | audit | INSERT | 200 |
| `change_set` | audit | INSERT | 200 |
| `narrative` | slettes | INSERT | 200 |
| `person` | slettes | INSERT | 200 |
| `person_external_id` | slettes | INSERT | 200 |
| `private.extraction_run` | skelet | INSERT | 1 |
| `private.narrative_publication_event` | slettes | INSERT | 200 |
| `private.narrative_record_publication` | slettes | INSERT | 200 |
| `private.person_create_receipt` | midlertidig | INSERT / DELETE | 200 / 200 |
| `private.reimport_authorization` | audit | UPDATE | 2 (inkl. replay) |
| `private.reimport_batch` | audit | INSERT / UPDATE | 1 / 1 |
| `private.reimport_event` | audit | INSERT | 400 |
| `private.source_mention` | skelet | INSERT | 400 |
| `private.source_observation` | skelet | INSERT | 400 |
| `private.source_persona` | skelet | INSERT | 200 |
| `private.source_persona_identity` | slettes | INSERT | 200 |
| `private.source_persona_identity_event` | slettes | INSERT | 200 |
| `private.source_persona_mention` | skelet | INSERT | 200 |
| `private.source_persona_placement` | skelet | INSERT | 200 |
| `private.source_persona_placement_decision` | skelet | INSERT | 400 |
| `private.source_record` | skelet | INSERT | 200 |
| `private.source_record_anchor_event` | skelet | INSERT | 400 |
| `private.source_record_occurrence` | skelet | INSERT | 400 |
| `private.source_rendition` | skelet | INSERT | 1 |

## Resultater

- **Sammenligningen er grøn på et prod-stort katalog:** før → efter 5.004 diffnøgler, alle på listen med samme
  nettoeffekt og samme indhold (`OK skrivning_groen_k`).
- **Id-fri indholdshash:** `TOTAL 7c77a5685a8795131e9894a26e16fff97c11ec76f31772d9c225fb374270fae0` (4.202 linjer).
- **Replay:** `already_applied`, netop én ny audit-række (autorisationen); sammenligningen før → efter replay og før
  første → efter replay er begge grønne.
- **M4:** 400 `element_id`'er = manifestets pakkenøgler; ingen af de 200 opdigtede navne optræder.

## I4 — tid ved realistisk batchstørrelse

| Trin | Tid |
|---|---:|
| `build_import_manifest.py` | 0,18 s |
| Snapshot før / efter | 4,61 s / 5,24 s |
| Batchtransaktion i basen: writere | 7,01 s |
| Batchtransaktion i basen: finalize (kontrol + `after_sha256`) | 1,26 s |
| Batchtransaktion i alt, begin → finalize (uden COMMIT) | 8,27 s |
| Hele runnerkørslen (Rscript, inkl. opstart og COMMIT; øvre grænse) | 10,62 s |
| Sammenligning før → efter | 5,76 s |
| Indholdshash | 1,28 s |
| Replay (Rscript) / sammenligning af replayens vindue | 1,44 s / 2,52 s |

Den længste enkeltsætning er under 8,3 s, langt under prods `statement_timeout` på 2 min. Planen kræver ingen
opdeling i flere batches ved denne størrelse. Tiderne er fra en lokal maskine; prod kan være langsommere, men
marginen er over 14×.

**Planens I4 er kun delvist opfyldt.** I4 kræver en batch af den størrelse, L1a/L1b faktisk skriver (de 73 personer
med fakta, familier og medlemskaber). Målingen her dækker kun L0's to klasser, `source_evidence` og `person_create`;
fakta-, familie- og medlemswriterne findes ikke endnu, så deres pris pr. række (også visningscache-triggere på
fremmede rækker) er ikke målt. Målingen gentages i L1a og L1b med de rigtige writere.

## Hvad beviset ikke dækker

- Tilhørsforhold (hvilket faktum hænger på hvilken person) og id-frit indhold inde i undtagne kolonner, fx et navn,
  der kun står i audit-payloaden: se `tests/sql/import-kontrol/README.md`, »Kendte grænser — videregives til L1a«,
  og planens designvalg 4. L5's kopibevis må ikke regne TOTAL som dækkende, før L1a's strukturtjek findes.
- Kun L0's to klasser (`source_evidence`, `person_create`) er kørt. `extraction_run`-undtagelsen skal indsnævres, før
  L1 fører flere klasser gennem en import.
- Tiden for fakta, familier og medlemskaber (I4 ovenfor): måles igen i L1a/L1b.
- En ulogget kolonneændring på en række, der også har en lovlig listerække, ses ikke af sammenligningen, og hashens
  kolonneregler har kendte huller (README'ens »Kendte grænser«, punkt 5-7; planens bindende videregivelser til L1a).
