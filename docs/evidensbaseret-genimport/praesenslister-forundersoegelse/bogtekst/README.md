# Bogens tekst: fakta og tid før byggeriet (#883, opgave 3)

De tre lister er dannet igen 2026-12-26 med sletningens egne tabeller og funktioner (blokken `bogtekst-sletning`), og `laesere.tsv` igen 2026-12-28
med tillæggets (blokken `tillaeg-kerne`). Afsnittene »Adgangskravet« og ned
beskriver commit `87a46ca8b`, før byggeriet. Alt er bygget lokalt (PostgreSQL 17) fra repoets SQL. Byg filerne igen, hvis skemaet ændres.

## Filer

| Fil | Indhold |
|---|---|
| `triggere.tsv` | 441 rækker: alle triggere på de 111 tabeller med tekst- eller JSON-kolonner. `i_afsnit3` markerer designets steder |
| `kolonner.tsv` | 454 kolonner i `public` og `private` med tekst, JSON, `bytea` og arrays af dem |
| `laesere.tsv` | 179 funktioner, der nævner ordene, heraf 15 af sletningens egne. 70 er mærket `sammenligner`, en grov mekanisk markering (`=`, `!=` og kontrolsummer fanges ikke). Hvor hver af de 164 andre prøves på en dækket base, står i `tests/sql/fixtures/bogtekst-laesere.sql` |
| `kolonnevalg.sql` | Kolonneforespørgslen. Testen `register_daekker_katalog` skal bruge samme fil |
| `kortlaeg.sql` | Danner de tre `.tsv` og udskriver signaturer og afvigelser |
| `tidsproeve-fixtur.sql`, `tidsproeve-maal.sql` | Den opdigtede liste og målingen. Brugen står øverst i hver fil |

Kommentarer fjernes før søgningen; det udelader ingen funktion (kontrolleret mod rå `prosrc`).

Gendan (lokal engangsbase, aldrig prod): `createdb`, kør `tests/sql/evidence-promotion-bootstrap.sql`, `schema.sql`,
`db-rls.sql` og `tests/sql/reimport-writer-v2-bootstrap.sql` (det sidste i en transaktion), derefter
`psql -X -q -v ON_ERROR_STOP=1 -v ud=<denne mappe> -d <base> -f kortlaeg.sql`.

## Adgangskravet

Byggeplanen siger, at databasedelen (opgave 3-10) først må begynde, når 7b's første import er kørt i prod. 7b-sessionen har 2026-12-25
meldt, at Walstorp, Muggele og Revenfeld er importeret, men skjult. `docs/database-current-state.md` siger endnu 0 importer og rettes af den
session; se efter dér før prod-DDL. PR 901 er ikke flettet (kladde) og ændrer hverken `schema.sql` eller `db-*.sql`.

Alle ti funktioner findes, hver i netop én udgave:
`private.reject_evidence_mutation()`, `private.reject_reimport_writer_mutation()`, `private.person_purge_inventar()`,
`private.person_purge_kandidatkolonner()`, `private.person_purge_laasemaengder(bigint)`,
`private.person_purge_preview_fra_plan(bigint,jsonb)`, `private.ensure_reimport_source_evidence(uuid,text,jsonb)`,
`public.red_authorize_reimport(text,text,text,bigint,text,text,jsonb,jsonb,uuid,timestamptz)`,
`private.navn_i_log_navne(bigint)`, `private.navn_i_log_traef(text,text[])`.

## Afvigelser fra designets afsnit 3

- Alle de steder, afsnit 3 nævner ved navn, findes.
- **Værn:** af de 25 tabeller i afsnit 3 har 21 et af de to værn. `source_persona_identity` har to andre kontroller
  (tilstandskontrol og en udskudt hændelseskontrol). `reimport_authorization`, `creation_import_disposition` og
  `creation_import_fortrydelse_raekke` har intet værn (kun skrivelistens fangst).
- **Ikke nævnt, men kan bære tekst (vurdering, ikke prøvet); opgave 4 skal give dem en handling:**
  `reimport_case_event.payload`, `reimport_case_authorization.authorized_elements`,
  `narrative_publication_event.before_state/after_state/decision_basis`, `narrative_legacy_publication.baseline_state`,
  `narrative_record_cutover_receipt.result`, `extraction_run.manifest`, `source_rendition.metadata`,
  `source_persona_identity_candidate_run.config/input_spec`, `identity_control_event.reason`,
  `identity_control_exclusion.reason`, `source_record_placement.section_path` (kan rumme en overskrift).
- `creation_import_write.foer/efter` gemmer kun `slaegt.status` ved ændringer og kan ikke bære bogtekst.
- **Ni views** læser ordene (`interpretation_current`, `source_observation_text_current`, `reimport_1939_*` m.fl.).
  De står ikke i `.tsv`-filerne.
- Registret i opgave 4 skal have en handling for alle 451 kolonner.
- **`reimport_event.payload` har postens tekst to steder:** `verbatim_text` og `narrative.text`. Opgave 4's
  `bogtekst_daek_json(…, true)` dækker efter planen kun strenge under `verbatim_text`, så `narrative.text` i hændelser for
  andres poster ville blive stående. Aktiveringen (`red_activate_reimport_batch`) skriver netop `narrative.text` ud i
  `public.narrative`. (Set i koden, ikke prøvet.) Byggeplanen og designet er rettet.
- **Til opgave 7-8:** `aaben_batch` rammer en færdig, ikke aktiveret batch kun, når personen er `person_create` i den.
  Står personen kun i en andens post, kunne dækning ske før aktivering. Byggeplanen siger nu, at det afvises.
- **CHECK-krav:** `reimport_writer_profile.writer_config` og `creation_import.profiles` er bundet til hver sin kontrolsum
  og kan ikke dækkes uden at bryde den. Registret bør give dem `bliver` med den begrundelse.

## Tidsprøven

Liste: 250 opdigtede personer (100 lange poster, 150 korte), 100 familier, hele listen i én godkendelse (ca. 470 KB).
Navnefuldførelsen og aktiveringen har hver sin godkendelse, så der er tre i alt.
Gennem de rigtige skrivere: godkendelse, `person_create`, navnefuldførelse, aktivering, familier. Sat op direkte:
kilde, profil, slægt, records, anker og placering. Listen bygges på ca. 13 sekunder.

Målt koldt (genstartet server, ny session, frisk kopi; operativsystemets filcache er ikke tømt), i ms:

| Kørsel | Sletning alene | Sletning + grov dækning (heraf dækning) |
|---|---|---|
| 1 | 1215 | 1741 (327) |
| 2 | 1346 | 1677 (333) |
| 3 | 2012 | 1644 (317) |

Forhåndsvisningen er et selvstændigt kald (834-1702 ms, ikke målt koldt) og indgår ikke i summen. **Grænsen på 5 sekunder er holdt.**
Dækningen ramte 10 forekomster, 10 observationer, 10 omtaler, 18 hændelser og 2 godkendelser; intet mærke stod tilbage.

**Det viser prøven ikke:**

- Den grove dækning er en undergrænse: triggere slået fra, kun navnemærket erstattet, intet register eller positioner.
- Ikke en 7b-import: ingen fortolkninger, klausuler eller `creation_import_*`-rækker. 250 poster med hver én person, ikke 100 poster med
  250 personer.
- Basen er næsten tom ud over listen. Prod har tusinder af personer og en stor ændringslog, og serveren er en anden.
- Den slettede har id 1, som også rammer mange andre tal. Forhåndsvisningen får derfor 200 rækker til gennemsyn.

Opgave 10 bør gentage målingen med den rigtige dækning.
