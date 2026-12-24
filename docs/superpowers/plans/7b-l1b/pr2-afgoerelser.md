# PR 2: afgørelser efter preflight (B1-B20)

Grundlag: `preflight-pr2-svar.md` (Codex, NO-GO som skrevet). Afgørelserne er bindende for implementere og reviewere i
PR 2 og går forud for planteksten, hvor de afviger. Spec'en er stadig den øverste autoritet. Prod-basen for opgradering
er main med §91 (#602 kortredaktør) og L1a (§89) i prod.

## Rækkefølge og ejerskab

**B1. Ny Task 4a »Fælles grundlag« før Task 4.** Den ejer:
- testskelettet `tests/sql/test-import-rygrad.sql` (grupper som `test-import-evidens.sql`);
- den opdigtede fixture `tests/sql/import-kontrol/rygrad-fixture.sql`, inkl. en opdigtet relationsprofil i
  `writer_config`;
- opgraderingsscriptet `tests/sql/test-import-rygrad-upgrade.sh` efter mønstret i `test-import-evidens-upgrade.sh`, med
  base = prods commit;
- verify-enheden `import-rygrad-l1b` med md5-pins, som udvides pr. task;
- `private.kraev_egen_person` / `kraev_egen_persona`;
- R1's lagring: `creation_import.koersel`, autorisationsnøglerne `koersel` og `operationsklasse` i
  `validate_reimport_authorization_payload` for importbatches samt R-transport i
  `.claude/skills/daa-extract/scripts/apply_reimport_helpers.R`. Kontrollen før replay forbliver Task 15 og testes dér
  med en gammel `slettes`-autorisation efter genåbning;
- R2: tabellen `private.creation_import_godkendelse` og `red_godkend_import_pakke`;
- den generelle afgørelsestabel fra B2.

Opdeles i to commits, hvis det giver mening (R1/R2 for sig).

**B2. Én generel afgørelsestabel, oprettet i 4a:**
- `private.creation_import_disposition(id, import_id, koersel, art, noegle, vaerdi jsonb, pakke_sha256, afgjort_af,
  afgjort_at)`;
- `art` ∈ (`slaegt`, `identitet`, `aegteskab`, `prod_person`, `uden_familie`, …), som Task 11's liste og Task 7's
  slægtskort (R3, med `vaerdi.slaegt_id`) samt Task 8's klynge- og kortvalg;
- én række pr. (import, kørsel, art, nøgle);
- klasse `skelet`, fordi menneskets valg skal overleve fortrydelse; projektion klassificeret;
- skrives kun af `red_godkend_import_pakke` fra afgørelsespakken.

Writere i 5-13 slår deres afgørelse op dér og bruger aldrig payloaden som bevis.

**B3. R2's binding.** S3-autorisationen for importbatches får nøglen `package_sha256`, som valideres server-side (ny
nøgle som R1). `red_godkend_import_pakke` kræver, at hver angivet batch er en finaliseret S3-batch i importen, og at
dens autorisation bærer den samme `package_sha256`.
- Koster: L1a's S3-kørsler på kopi 3 har ikke nøglen, og kopibeviset i PR 4 kører alligevel S3 forfra på en frisk
  prod-kopi.

**B4. Task 4 bliver smallere.** Task 4 bygger:
- køtabellen med `fjernet` i CHECK'en til senere brug;
- `udskyd_partner`;
- `udskudte_skriv` som privat kerne;
- purge-blokeringen.

Ændringer i forhold til planen:
- Køen gemmer den eksakte vielsesfortolkning (id og version), og ved `skriv` de oprettede rækkenøgler (family_member,
  promotion-id).
- `udskyd_partner` kalder `kraev_egen_person`, før den returnerer `false`, så en fremmed staged person giver
  `IMPORT_PERSON_FREMMED`.
- Låseordenen er som de eksisterende `samme_som`-writere (`schema.sql:9575-9592`), testet med en gruppeændring
  undervejs.
- Testen `foerste_promotion_ved_aktivering` hedder i PR 2 `foerste_promotion_ved_skriv` og kører i en åben L0-batch.
  Aktiveringsbeviset kommer i Task 15.
- **`udskudte_fjern` og testene `skriv_og_fjern_rundtur` / `skriv_fjern_skriv` flyttes til Task 16**, fordi promotion
  er append-only (`trg_interpretation_promotion_append_only`), og sletteadgangen bygges dér.
- `purge_blokeres_af_udskudt` er fuldt grøn i Task 4. Den kræver inventarrække, rækkeudvælgelse i
  `person_purge_plan_fra_historik` og opdateret inventarhash, og den beviser, at preview viser blokeringen, og at purge
  afviser.

**B5. Rækkefølgen er 4a → 4 → 5 → (4b-beslutning) → 6 … 14.** Blokken er lokal, så hvis 4b bygges, rettes
`CREATE TABLE` direkte (`art`, valgfri `family_id`, status `afvist`, grund). 4b bygges efter Task 8 (identitetens
kontrakt).
- Detaljer for 4b, hvis den bygges: hver post skrives i et savepoint, så en afvist publicering ruller postens
  eksterne id og narrativ tilbage, og køposten får `afvist` og en grund. Reversal-kvitteringen ejes af Task 15.

## Identitet (Task 5, 7, 8)

**B6. Task 5's klyngning.**
- `buildScored`'s blocking (navn/årsvindue) er en del af kontrakten. »Alle par« betyder ingen top-K og ingen selvpar
  inden for blocking. Det dokumenteres i koden.
- En klynge er `sikker` kun, hvis **alle** medlemspar er ≥ `cfg.sikker` (komplet kobling). Ellers er den `usikker`, og
  udfaldet bliver `kort`. Koster: flere kort, aldrig en forkert sammenlægning.
- Målingen kører efter implementeringen, med den algoritme og de tærskler, der faktisk bruges.
- Led B testes syntetisk i Task 5. Den rigtige kørsel sker i PR 4.
- Registreringen omsætter klyngens prod-kandidater til `red_record_identity_candidates`' format pr. persona
  (`rank.ts` `Candidate`).

**B7. Task 7.**
- Payloadens `placering` uden koordinat er `{art:'uden_koordinat', slaegt_id, noegle}`, og writeren kræver
  slægtskortet i B2-tabellen.
- Én oprettelsespost pr. sikker klynge: medlemmet med en stamtavleplacering. Har flere eller ingen medlemmer en
  placering, bliver udfaldet `kort`.
- Kun oprettelsesposten får eksternt id. De øvrige bindes i Task 8 (`klynge`).
- Profilværdier som dødsgrænsen slås op via `(source_id, profile_id, profile_sha256)` i den registrerede
  `writer_config`.
- Målingen af 50 personer sker efter implementeringen.

**B8. Task 8.** `klynge`, `kort_samme` og `ny_person` kræver en matchende række i B2 (`art='identitet'`, nøgle
`persona_key`, samme kørsel og pakke-sha). Testen `aegtefaelle_med_egen_post_samme_person` isolerer kernen med en
fixture, og integrationen sker i Task 11.

## Fortolkninger, fakta og køn (Task 6, 9, 10)

**B9. Task 6.**
- `accepted` følger den eksisterende acceptvejs krav: `decided_by_name`, `decided_at` og kopi af forslagets
  observationslinks. Genbrug den interne funktion, og byg ikke en parallel.
- `relationspersona-accept-v1` kræver oprindelsesbevis fra `year_interpretation_ids`.
- Testene for ægtefælleår og vielse bruger fixture-rækker. Integrationen sker i 11/12.

**B10. Vielse, accept og familie.**
- `familie-accept-v1` kræver en B2-række `art='aegteskab'` med valget `familie` for præcis den fortolkningsversion.
- I S8-manifestet står vielsens accept-element før familie-elementet i samme batch. Familiewriteren (Task 12) kræver
  den accepterede version med reglen `familie-accept-v1`.
- Den udskudte vielse følger samme vej, men promotionen sker i `udskudte_skriv`.

**B11. Task 9.** Writeren afleder selv datogrænserne fra `date_raw` med den eksisterende serverfunktion (samme som
`red_ret_datolaesning`) og binder `rule_key`/version, datatype og gældende fortolkningsversion. `har_sted` læses af
fortolkningens værdi. Payloaden bærer kun nøgler og sha.

**B12. Task 10.**
- Kønskilderne (`kilder[].noegle`) skal være personens egne gældende fortolkninger eller et godkendt par fra B14.
- Ingen kæde fra modpartens afledte køn: kun uafhængigt belæg fra egen post. Koster: flere `koen IS NULL`.
- Samme regeludfald ved genkørsel genbruges.

## Ægtefæller, familier og medlemskab (Task 11, 12, 13)

**B13. Task 11.**
- Dækningen er én pr. gældende ægteskabsklausul. Køpost og disposition er særskilte gyldige udfald.
- Ordinal-fixturens forventninger deles i markør og nummer, og én fælles parser for ægteskabspræfikset bruges begge
  steder.
- Positive kontroller: to vielser på samme post, præcis én dækket. Både en ægtefælle uden egen post og en, der er
  bundet til egen hovedpost.

**B14. Forældre-barn-par til S8.** Kæden eksporterer de afgørelsesfiltrerede, godkendte par:
- uden de par, der er afgjort `par_forkert`, og uden records holdt tilbage;
- med fuld kildeidentitet (klausulliste, `occurrence_id`/span/`ref`, for navnepar S3-fortolkningens nøgle) og
  input-sha;
- bundet i B2 (`art='foraeldre_par'`).

Task 12 læser kun dem. Et par med flere klausuler giver ét familieled med al evidens. Test: et afvist par, hvor
barnets placering bliver stående, giver 0 familieled. Python-siden (eksport fra `krydstjek_port`) hører til Task 12.

**B15. Task 12.**
- Genbrug læserens `relation_binding_state`-form.
- Testen af kildens bortfald kræver en gyldig binding før barnets ændring og en ugyldig efter. Anon-testen bruger et
  publiceret narrativ.

**B16. Task 13.**
- `editorial` uden koordinat, `agnatic` kun med gældende placering. Genbrug `membership_state` på begge rækker.
- Flere poster om samme person giver ét medlemskab: samme række genbruges, og en konflikt giver en fejl.
- Testen `fremmed_placering_afvist` (input) erstatter beviset i `fremmede_placeringer_uroerte`.

## Blok og CI (Task 14 og løbende)

**B17. #602's opgraderingsscript** (`tests/sql/test-kortredaktoer-upgrade.sh`) gøres rækkefølge-robust: det tester sin
egen blok fra prods base og kræver ikke, at blokken står sidst i filen. Ændringen sker i Task 14 og holder CI-jobbet
grønt.

**B18. L1a's eksakte operationsmængde og md5-pins** (`db-verify.sql:15032-15038`, `15073-15097`) opdateres i den task,
der ændrer dem (6 og frem), ikke samlet i 14.

**B19. `genkoersel_efter_fortryd`** testes i PR 2 som skelet-replay: rollback af `slettes`-rækker i fixturen og
genkald. Den rigtige fortrydelsesvej testes i Task 16. Testnavnet i PR 2 er `genkoersel_skelet_replay`.

## Proces

**B20. Codex koder hver task** (`--write`, gpt-6.2-sol, medium; high for 4a, 8 og 12):
- controlleren kører alle psql-tests på egne syntetiske baser og læser diffen, før den committer;
- Codex reviewer hver task read-only;
- Opus laver slutkontrollen af PR 2, inkl. e022cf51 fra PR 1.

## Tillæg efter Codex' tjek (B21-B30; går forud for B1-B20, hvor de afviger)

**B21 (erstatter B3).** Autorisationen ændres **ikke**: counts, elementmap og replay forbliver eksakt som i L1a.
- R2-beviset leveres ved godkendelsen. Operationen modtager hver S3-batchs manifest som tekst, og serveren tjekker, at
  `sha256(tekst)` er lig autorisationens manifesthash.
- Serveren læser derefter `package_sha256` af manifestet og kræver, at sættet af S3-batches er præcis importens
  finaliserede S3-batches i kørslen.
- Hasher autorisationen noget andet end tekstens bytes: brug en særskilt metadatakolonne på autorisationen (aldrig
  counts/elementmap) og notér det i rapporten.

**B22 (præciserer B1/B2).** Godkendelsen er en importoperation `import_godkendelse` og ikke en fri RPC:
- writeren er `red_apply_reimport_import_godkendelse(p_batch_id, p_element_id, p_payload)`, som kører under batch,
  autorisation og finalize, så L0's fangst virker;
- den skriver én række i `creation_import_godkendelse` (`koersel`, `s3_pakke_sha256`, `afgoerelse_sha256`,
  `s3_batch_ids`) og dispositionsrækkerne;
- `red_godkend_import_pakke` udgår som navn;
- en ny `koersel` kræver en ny godkendelse. Genbrug af valg sker i kæden ved, at den samme afgørelsesfil indsendes på
  ny, og serveren tjekker input igen.

**B23 (id-frie nøgler).** Dispositionernes `noegle` og `vaerdi` bruger stabile nøgler: `record_key`, `persona_key`,
slægtens strukturnøgle og klausulens `occurrence_key` + span.
- Ingen lokale id'er i JSON. Den eneste undtagelse er prod-personen for `identitet`/`prod_person`: den står i sin egen
  kolonne `person_id bigint NULL REFERENCES public.person`, med en purge-inventarrække (`blokér`).
- 4a definerer rækkernes indholdsnøgle i `tests/sql/import-kontrol/hjaelpere.sql`-mønstret.

**B24 (flytter B17 og en del af B18 til 4a).** 4a gør #602's opgraderingsscript rækkefølge-robust: det kører sin egen
blok fra prods base og fuld verify på en base med de efterfølgende blokke installeret. 4a opdaterer også de L1a-pins,
4a selv ændrer.

**B25 (oprettelsesgate).** S5 (`person_from_persona`) og `spouse_create` kræver en dispositionsrække
`art='identitet'` med `grundlag='ny_person'` for netop den persona, eller at personaen er den valgte oprettelsespost i
en sikker klynge (B7). Begge forbruger oprettelseskvitteringen som `person_create`.

**B26 (præciserer B7).** Reglen om nul eller flere placeringer gælder kun klynger med mere end ét medlem. En singleton
uden placering, men med et slægtskort (`art='slaegt'`), oprettes `uden_koordinat`.

**B27 (præciserer B9).** Acceptkernen udtrækkes af `public.red_decide_interpretation` (`schema.sql:12072ff`) til en
privat funktion. RPC'en bevarer sin kontrakt, og importwriteren kalder kernen.

**B28 (erstatter B11's funktionshenvisning).** Datogrænserne afledes af Python's `derive_date_info` i manifestet under
reglen `datolaesning-v1`, samme tillidsmodel som `red_ret_datolaesning`.
- Serveren kræver, at `date_raw` er lig fortolkningens rå værdi, at grænserne er gyldige (min ≤ max), og at reglen
  står i payloaden.
- `har_sted` = fortolkningsværdiens stedfelt er ikke tomt.
- Citationens label og side læses af kildens registrerede profil.

**B29 (Task 10, 12, 13).**
- Et gældende `proposed person.title` i den godkendte S3-pakke må bruges som kønssignal uden accept.
- S8 og medlemskab slår personen op fra `record_key` → personaens accepterede identitet på serveren.
- En ægtefælle med egen hovedpost får medlemskab fra sin egen placering. En ægtefælle uden egen post får intet.
- S8 slår kun køposter med `art='partner'` op og kræver dér `family_id`. `prod_person`-dækning gælder, uanset om
  narrativet springes over, afvises eller publiceres. Positive tests for aktivering og skjul ligger i Task 15/16.

**B30 (proces).** Der kommer ikke flere Codex-runder på afgørelserne (stopreglen). Resterende uklarheder afgøres i
hver tasks brief, og task-reviewet er nettet.

**B31. Task 5's prod-kandidatregel (projektejeren 10/12, efter måling på kopi 3).** Standardskalaen (`scorePair`, som
L1a's kopibevis kalibrerede; ikke evidens-normaliseret). En persona har en prod-kandidat, når et par har score ≥ 0,5
OG enten fødsels-/dødsår overlapper, ELLER personaens navn har mindst to ord og samme efternavn (sidste ord i
navnenøglen) som kandidaten. Et navn på ét ord uden årstal giver aldrig en prod-kandidat. Målt: ca. 15 personas mod 92
som først bygget. Kandidattærsklen er 0,5; sikker-tærsklen for klyngning forbliver en parameter (0,7). Planens test
`positiv_kontrol_navn_uden_aar` bruger et opdigtet navn med samme efternavn (standardscore ≈0,556 → `kort`). L1a's
egentlige kontrol (ægteskab med en offentlig Reventlow) ligger i relationsforslagene og hører til Task 11.

**B32 (controller 10/12, ændrer B10's rækkefølge; Task 6-review I1).** En accepteret version kan ikke ændres
bagefter, og ægteskabets læsere (`udskyd_partner`, promotionen, genåbning, rettelse af ægteskabsnummer) kræver
`family_id` og `method` i `decision_evidence`. Derfor:
- I S8-manifestet står familie-elementet **før** vielsens accept-element. Familiewriteren (Task 12) autoriseres af
  B2-dispositionen (`art='aegteskab'`, valget `familie`), ikke af en accepteret version.
- `familie-accept-v1`'s payload får en id-fri familiereference. Serveren slår familien op blandt de familier, importen
  selv har indsat (skrivelisten) i kørslen, og skriver `family_id` og `method` (samme værdi, som ægteskabets eksisterende
  læsere forventer) i `decision_evidence`.
- Dispositionens nøgle for `aegteskab` identificerer **én** vielse (fortolkningens `interpretation_key` og værdiens
  sha), ikke klausulen (Task 6-review C1), og `familie-accept-v1` kræver samme pakkebevis som `pakke-accept-v1`.
- Genbrug ved genkørsel gælder kun en accepteret version, som importen selv har indsat (skrivelisten), med samme regel
  og pakke-sha (Task 6-review I2).

## Postens tekst på en prod-person (Task 4b)

**B33. Task 4b's ramme (udskudt 16/12 af projektejeren; gælder, når 4b tages op ved en senere slægt).**
- 4b bygger køens `art` (partner-kolonnerne kræves kun for `partner`, status `afvist`, `grund`, `kvittering`), writeren
  `red_apply_reimport_narrativ_paa_prod_person` (operation `narrativ_prod_person`, element `narrativ-prod-person:<persona_key>`)
  og narrativ-grenen i `udskudte_skriv`. `udskudte_fjern`s narrativdel og testene `skjul_fjerner_narrativ_og_id` og
  `fortryd_efter_skjul` hører til Task 16 (som B4: sletteadgangen bygges dér).
- Testen `narrativ_paa_prod_person_ved_aktivering` hedder `..._ved_skriv` og kører i en åben L0-batch (som B4).
- Writeren skriver intet på personen. Den kræver en `kort_samme`-afgørelse og Task 8's accepterede `import_regel`-identitet
  til samme person; den sikrer personaens hovedplacering på recorden som S5 (R7d: ellers er identiteten ingen autoritet).
- Skriv behandler narrativrækker efter partnerne, hver i sit savepoint. Fejl giver `afvist` + grund og stopper ikke de
  øvrige; partnerne beholder alt-eller-intet. Teksten afledes fra recorden ved skriv, aldrig gemt i køen. Kvitteringen
  står i køens `kvittering`; aktiveringen samler sin kvittering og L2-listen derfra. Låseordenen må ikke vende
  `change_set`-låsen mod personlåsene.

## Kernefakta (Task 9)

**B34. Task 9's payload og grænser.**
- Ingen `person_id`: S5 opretter personen i samme kørsel, så serveren afleder den fra personaens accepterede identitet og
  kræver `kraev_egen_person` (en `kort_samme`-person eller en fremmed person afvises).
- Fortolkningen angives med `interpretation_key`, ikke id: hver afgørelse giver en ny række, og accepten sker i samme
  kørsel. Serveren tager den gældende, accepterede version, som importen selv har accepteret.
- Ingen bogtekst i payloaden: værdien står som `vaerdi_sha256`; side og etiket kommer fra kildens profil (B28).
- `har_sted` er en fælles, fail-closed »kun dato«-grammatik i Python og SQL med én delt eksempelliste
  (`tests/sql/import-kontrol/fact-create-har-sted.json`). Alt andet springes over til S7b. Python springer også
  datoformer over, som serveren ville afvise (ingen grænse, ugyldig dato), så én værdi ikke vælter batchen.
- **B34i.** Fakta skrives kun fra den persona, der oprettede personen (S5's `person_from_persona`). Et klyngemedlem
  afvises (`FACT_CREATE_IKKE_OPRETTELSESPERSONA`). Udvælgeren i Task 11/20 skal springe klyngemedlemmer over
  (disposition `klynge` med `oprettelsespost` ≠ egen nøgle) og have en pytest for det. Medlemmernes ekstra påstande på
  samme faktum er en kendt begrænsning.

## Køn (Task 10)

**B35. Task 10's payload og kilder (controller 16/12, samme lærdom som B34).**
- **B35a — ingen person_id.** Payload `{persona_key, koen, rule:'koen-v1', kilder}`; element `koen-rule:<persona_key>`.
  `persona_key` er den persona, der oprettede personen (S5-hændelsen `person_from_persona`). Serveren afleder personen
  derfra og kræver `kraev_egen_person`; et klyngemedlem eller en `kort_samme`-persona afvises.
- **B35b — kilder er nøgler, ikke tekst (B23).** `kilder[].noegle` er `interpretation_key` for en gældende fortolkning
  på en persona, hvis accepterede identitet er netop denne person (B12: personens egne). `boerneklausul` må kun bruges,
  hvis serveren kan efterprøve signalet i PR 2's data; ellers udsender Python den ikke, og serveren afviser den.
- **B35c — serveren regner selv.** Serveren udleder kønnet af hver kilde (titelordene som delt, lukket JSON-liste
  for Python og SQL, som Task 9's `har_sted`) og kræver, at alle kilder giver samme køn som payloadens `koen`.
  `modpart` er rolleordet i personens egen post (fx som hustru i en vielse), aldrig modpartens afledte køn (B12).
- **B35d — køn sat i forvejen.** `koen IS NOT NULL` vælter ikke batchen: kvittering med status `uaendret` og intet
  skrives. Samme payload igen → gemt kvittering; anden payload på samme element → driftfejl.
- **B35e — skrivning.** Via `red_set_koen`'s interne vej (change_event), ikke en parallel UPDATE. Hændelsen bærer
  `canonical_person_id`, så personsletningen finder den.
- **B35f — kort.** Python's `{kort: grund}` bliver ikke en payload; ledningen til kortfilen er Task 20.
- **B35g — kilden bindes på nøglen (controller 16/12, Task 10-review I2).** En kilde er importens egen, når en version af
  dens `interpretation_key` står som INSERT på importens skriveliste; status og værdi læses af den gældende version.
  En redaktørs senere accept, rettelse eller normalisering af forslaget (`red_decide_interpretation`,
  `red_ret_forslag`, `red_normaliser_forslag`) tæller derfor som kilde. Er køn sat i forvejen, svarer serveren
  `uaendret`, så snart B35a-tjekkene er bestået, før kilderne efterprøves. Bindingen er til importen, ikke til den
  aktuelle kørsel: `godkendelse.s3_batch_ids` rummer alle importens S3-batches, så en kildeversion fra en fortrudt
  kørsel tæller med vilje.
- **B35h — uenighed regnes på alle kilder (Task 10-rereview N1).** Python regner kønnet af alle personens ikke-afviste
  `person.title`-fortolkninger, også dem, serveren ikke kan efterprøve (ikke skrevet af importen eller i objektform med
  `raw`). Kun de efterprøvelige sendes. En uenig, ikke-efterprøvelig titel giver derfor `kort: 'uenig'` i stedet for at
  blive skjult.
- **B35i — selektorkontrakt til Task 20 (controller 16/12, Task 10-rereview 2).** Udvælgeren leverer alle personens
  ikke-afviste `person.title`-fortolkninger med flagene `status`, `praedikat`, `vaerdi_form`, `skrevet_af_importen`
  samt `er_oprettelsespersona` og `kort_samme`; byggeren regner kønnet af dem alle og sender kun de efterprøvelige
  (højst 8, sorteret på nøgle). Udvælgeren må ikke selv sortere ikke-efterprøvelige kilder fra. Task 20 får en pytest
  pr. flag og pinner, at `unresolved` og ukendte statusværdier tæller som signal (fail-safe: flere kort), og at en
  objektform uden `raw`-streng giver `kort` i stedet for at blive sprunget lydløst over.

## Ægtefæller, dispositioner og dækning (Task 11)

**B36. Task 11 (controller 16/12; samme lærdom som B34/B35; går forud for planens Task 11, hvor de afviger).**
- **B36a — ingen dispositionswriter.** Dispositionerne er rækker i B2-tabellen og skrives kun af `import_godkendelse`
  fra afgørelsespakken (B2, B22); planens `red_apply_reimport_disposition` og kolonnen `grund` bygges ikke. Grunden
  står i `vaerdi`:
  - `art='hovedpost'`, `noegle=<record_key>`, `vaerdi={"grund":"ikke_oprettet"|"prod_person"}`;
  - `art='aegteskab'`, `noegle=<vielsens nøgle efter B32>`, `vaerdi={"valg":"disposition","grund":<nn|uden_navn|
    ikke_oprettet|prod_person|hovedpost_ikke_oprettet>}`; det udelukker `{"valg":"familie"}` for samme vielse (én række
    pr. nøgle).
  Godkendelsen validerer formerne pr. art og afviser andre. Python's `byg_disposition` bygger pakkens rækker
  (registreres i kæden i Task 20). Et ægteskabsforslag med disposition forbliver `proposed`.
- **B36b — `spouse_create` uden lokale id'er.** Payload bærer `source_persona_id` (S3-id'er findes før kørslen, som i
  S5) og hovedpersonens `persona_key` i stedet for `principal_person_id`; serveren afleder hovedpersonen af den
  accepterede identitet og kræver `kraev_egen_person`. `grundlag` og `identitet_version` udgår af payloaden:
  oprettelsen kræver B25's dispositionsrække `art='identitet'`, `grundlag='ny_person'` for ægtefællens `persona_key`
  (writeren bruger aldrig payloaden som bevis). Dødsgrundlaget genberegnes med `private.person_from_persona_grundlag`
  som i Task 7. Titelforbuddet giver `SPOUSE_CREATE_NAME_TITLE`. Hændelsen bærer `canonical_person_id`.
- **B36c — `spouse_name` uden bogtekst.** Payload bærer kun nøgler (mentionens observation og span); serveren læser det
  ordrette navn af observationen efter `name_from`/`name_to` og accepterer via acceptkernen (B27) med
  `method='relationspersona-navn-v1'`, `derivation_kind='deterministic'`.
- **B36d — dækningsgaten** følger planen og B13: én pr. gældende ægteskabsklausul talt af S1 (ikke S3); dækket af en
  relationspersona med person eller identitet, en køpost (Task 4, `art='partner'`) eller en disposition — køpost og
  disposition er særskilte gyldige udfald. `private.aegteskab_klausul` er den ene fælles parser for ægteskabspræfikset
  og genbruger `relation_book_ordinal`'s former; testes mod hele `tests/fixtures/relation-book-ordinal.json`.
- **B36e — Python sender intet, serveren afviser.** Byggerne springer over det, serveren ville afvise (titel i navn,
  manglende identitetsrække, ukendt hovedperson), og giver i stedet en disposition eller et kort.
- **B36f — gaten tæller markører inde i klausulen (controller 17/12, Task 11-review C1; erstatter B36d's antagelse om,
  at markøren står forrest).** S1 splitter ikke ved `». – Gift …«` eller `»; gift …«`, så et ægteskab står ofte midt i en
  klausul, og en klausul kan rumme flere. Den ene fælles parser tæller ægteskabsmarkører ved sætningsgrænser i klausulen:
  klausulens start og efter `– `, `; ` og `. `. Forekomster inde i en parentes tæller ikke (ægtefællens tidligere
  ægteskab). En markør er `gift` (alle kasus) eller `g.` efterfulgt af ciffer, `°`/`º`, `m.` eller `med` (strammet mod
  OCR-fejl som et barnenummer læst som »G.«). Klausulens antal = antal markører; den er dækket, når mindst så mange
  ikke-afviste forslag med klausulen som støtte hver er dækket (eller klausulen har en klausuldisposition, B36g). Den
  delte fixture udvides med formerne `"X. – Gift med Y"`, `"…; gift 2. gang …"` og `"X (gift 1° med Y)"` (0), og en
  SQL-test bruger klausulgrænser, som segmenteren faktisk giver.
- **B36g — klausuldisposition og hovedpostens rækkevidde (Task 11-review I2).** Ny lukket form:
  `art='aegteskab'`, `noegle='klausul:<occurrence_key>'`, `vaerdi={"valg":"klausul","grund":"ikke_aegteskab"|
  "overset_godkendt","daekker":<1..antal>}`. Den lukker markører uden brugbart forslag (S3 overså, eneste forslag
  afvist, falsk markør). En hovedpostdisposition dækker kun postens ægteskaber med `grund='ikke_oprettet'`; en
  prod-hovedpersons ægteskaber dækkes af køen (B29) eller en klausul-/vielsesdisposition.
- **B36h — kun dispositionen dækker (Task 11-review I1).** En `art='aegteskab'`-række dækker en vielse kun med
  `valg='disposition'`; `{"valg":"familie"}` dækker kun via ægtefællens person/identitet eller en køpost.
- **B36i — fact_create's oprettelseshændelse (tillæg til B34i).** En `spouse_create`-hændelse i importen for samme
  person og persona tæller som oprettelseshændelse på linje med `person_from_persona`. `koen_rule` (B35a) udvides ikke:
  ægtefæller får `koen IS NULL` i PR 2 (afgøres i Task 20/PR 4).
- **B36j — klausuldispositionen lukker kun frie markører (controller 17/12, Task 11-rereview N1; B36g's læsning
  stadfæstes, B36f's parentes præciseres).** Et ikke-afvist forslag er brugbart og skal dækkes af ægtefællens
  person/identitet, en køpost eller en vielsesdisposition — eller afvises. Frie markører pr. klausul =
  `greatest(0, markører − ikke-afviste forslag på klausulen)`; loftet for en klausuldisposition er summen af frie
  markører i klausulerne under den forekomst, nøglen navngiver (ikke recordens antal), og flere dispositioner på
  samme record tælles pr. forekomst. Effektiv dækning = `least(daekker, loft)`.
- **B36k — bredere markørgrænser (controller 17/12, Task 11-rereview N2; tillæg til B36f, fail-closed).** `gift`
  tæller ved enhver ordgrænse uden for parentes (ordgrænse + lookahead udelukker `ugift`, `medgift`, `giftermål` o.l.).
  `g.` beholder det strammede efterled (ciffer, `°`/`º`, `m.`, `med`), men tæller også efter `,`, `:`, ` - ` og `—`
  ud over B36f's grænser. Fixtureformen `"Søn: g. 1° m. Hans"` tæller nu 1 (samme form som 1939's `†: g.`).
  NBSP normaliseres til mellemrum før optællingen i begge tvillinger. Falske markører (fortællende `gift`, `s.å.`)
  lukkes med klausuldispositionen `ikke_aegteskab`; mængden måles på 7b-kilden før PR 4 (kendt begrænsning).

## Familier (Task 12)

**B37. Task 12's ramme (controller 17/12; samme lærdomme som B34-B36).**
- **B37a — ingen lokale person-id'er i payloaden.** Planens `foraelder_person_id`, `aegtefaelle_person_id` og
  `born[].person_id` kendes ikke, når manifestet bygges (personerne oprettes i samme kørsel). Payloaden bærer i stedet
  persona-nøgler: `foraelder_persona_key`, `aegtefaelle_persona_key|null` og `born[].persona_key` (plus `record_key`).
  Serveren slår personen op via personaens gældende identitetsbinding — både personer, importen selv har oprettet
  (Task 7/11), og prod-personer bundet af Task 8 (`kort_samme`). En persona uden binding afvises
  (`FAMILY_CREATE_PERSONA_UBUNDET`). Den offentlige partners række går gennem `udskyd_partner` (Task 4).
- **B37b — elementet er skrivelistens familienøgle.** Task 6's `familie-accept-v1` slår familien op med
  `family_ref ~ '^family_create:[0-9a-f]{64}$'` mod skrivelistens `element_id`. Elementet er derfor
  `family_create:<sha256-hex af '<record_key>:<ordinal|0>'>` (ikke planens `family-create:<record_key>:<ordinal>`), og
  writeren kontrollerer, at element-id'et svarer til payloadens `record_key` og `ordinal`, og sætter
  `app.creation_import_element` til netop den nøgle. Familie-elementet står før vielsens accept-element (B32).
- **B37c — autorisation fra afgørelsespakken, ikke fra payloaden.** En vielsesfamilie kræver B2-rækken
  `art='aegteskab'` med `{"valg":"familie"}` for præcis den vielse (B32's nøgle). Hvert barneled kræver et godkendt
  B14-par (`art='foraeldre_par'`); par afgjort `par_forkert` og tilbageholdte records giver 0 familieled. Ordinal
  beregnes af serveren med `relation_marriage_ordinals` i samme batch (parkeret fra Task 6); payloadens `ordinal` skal
  stemme, ellers `FAMILY_CREATE_ORDINAL`.
- **B37d — ingen bogtekst i payloaden.** `boerneklausul` bærer kun klausulens kildeidentitet fra B14-parret
  (`occurrence_key`/observation og span); serveren læser `ref` og børnelisten af observationen og regelfortolkningen.
- **B37e — kvittering og hændelser.** Hændelsen bærer `canonical_person_id` for hver berørt person (personsletningen);
  kvitteringen bærer ingen person-id uden for personsletningens inventar (Task 11-review I4).
- **B37f — Python sender intet, serveren afviser.** `byg_family_create` springer over (og giver kort/disposition):
  persona uden binding, par uden B14-godkendelse, vielse uden `familie`-række. Python-eksporten af B14-parrene fra
  `krydstjek_port` laves her som funktion med pytests; koblingen ind i kæden sker i Task 20.
- **B37g — afgrænsning.** Testen `boernekilde_vises_efter_aktivering` skrives i Task 15 (kræver aktivering).
  Køn fra »Søn«/»Datter« i barneklausulen bygges ikke i PR 2 (følger ægtefællernes køn til Task 20/PR 4); kendt
  begrænsning. Task 4's parkerede punkt løses her: familie-nøgleregel i indholdshashen, og `family_id`-undtagelsen
  fjernes.
- **B37h — tre elementer i S8, ikke én writer (controller 17/12, Task 12-implementerens stop; præciserer B32).**
  `udskyd_partner` og ægteskabets promotion kræver en accepteret vielse med `family_id`, og `familie-accept-v1`
  kræver familien først. S8-rækkefølgen pr. vielse er derfor:
  1. `family_create` (element `family_create:<hex>`, B37b): familien, hovedpersonens række, ikke-offentlig
     ægtefælles række og barnerækkerne; barneklausulens regelfortolkning (`boerneklausul-v1`) med accept og
     promotion (`state_sha256` fra `relation_binding_state`).
  2. Vielsens accept (`familie-accept-v1`, Task 6) med `family_ref` = elementet fra 1.
  3. **Ny operation** `family_marriage`, `public.red_apply_reimport_family_marriage(p_batch_id, p_element_id, p_payload)`,
     element `family_marriage:<samme hex>`: kræver familien fra 1 i skrivelisten og den accepterede vielse fra 2 med
     samme `family_id`; promoverer ægteskabet (target `family`, `state_sha256`) og sender en offentlig ægtefælle
     gennem `udskyd_partner`. Eneforælderfamilier har intet element 2 og 3.
  Ingen konvergerende to-kalds-writer: hvert element har én betydning, og genkørsel giver samme kvittering.
- **B37i — barneklausulens værdi.** `value={ref, boern:[{record_key, persona_key}]}` sorteret efter `record_key`
  (afviger fra planens `[record_key]`; personaen er nødvendig for bindingens state). Bindingens state = hovedpersonens
  identitet + børnenes identiteter + netop denne klausuls barnerækker; NULL hvis et barn er ubundet, mangler
  `barn`-række, eller mængderne afviger.
- **B37j — B14-parrets disposition.** `art='foraeldre_par'`, `noegle='<barn record_key>:<forælder record_key>'`,
  `vaerdi={"klausuler":[{"occurrence_key","char_from","char_to","ref"}], "input_sha256", "konfidens", "kuld"|null}`
  (ingen id-nøgler). `import_godkendelse` får formvalidering for den (som B36a). Eksporten fra `krydstjek_port`
  mapper `occurrence_id` til `occurrence_key`.
- **B37k — opdeling.** Task 12 laves i to commits med hver sit review: **12a** = B37a-g + B37i-j for element 1
  (`family_create`, barneklausul, `relation_binding_state`-grenen, B14-dispositionens form, B14-eksporten);
  **12b** = element 3 (`family_marriage`, ægteskabets promotion, `udskyd_partner`) og testene, der kræver hele kæden
  (`vielse_med_ordinal_og_state_sha`, `offentlig_partner_udskydes`, `familie_accept_finder_familien`).
- **B37l — `kuld` er ikke ægteskabet (controller 17/12, Task 12a-review C1 og I2; erstatter planens »kuld angiver
  ægteskabet« og B37c's ordinaltjek for børn).** B14-parrets `kuld` er slægtleddets romertalsgruppe, ikke
  ægteskabsnummeret, og bruges ikke til at vælge familie. Børnenes familie vælges af én fælles, fail-closed regel
  (SQL og Python, delt eksempelliste i `tests/sql/import-kontrol/`): har forælderen i denne kørsel præcis ét ægteskab
  med `{"valg":"familie"}`, kommer børnene i den familie; ellers (0 eller flere) i eneforælderfamilien. Der gættes
  ikke på en mor. Ægteskaber med en anden disposition tæller ikke. Koster: børn af en forælder med flere ægteskaber får
  ingen mor i PR 2 (kendt begrænsning; et ægteskabssignal fra overskriftsniveauet `aegteskab` måles før PR 4).
- **B37m — prod-personer i familien (Task 12a-review I1; præciserer B37a).** En hovedperson, et barn eller en
  ikke-offentlig ægtefælle, der er en prod-person (`kort_samme`, Task 8), afvises af writeren
  (`IMPORT_PERSON_FREMMED`, fail-closed), fordi en direkte `family_member`-række ville ændre en offentlig persons
  familie før aktivering. Python får flaget og giver et kort i stedet for payloaden. Kendt begrænsning: et nyt barn
  under en prod-forælder skrives ikke i PR 2 (7b's forældremåling fandt ingen bekræftede prod-forældre); køudvidelse
  til hovedperson/barn er en senere opgave.
  **Rettet 23/12 (klik-arkets review):** kortet kunne ingen svare på, og det kom, efter at godkendelsen var låst. En hovedperson, der findes i forvejen, får nu familien
  udeladt, og et sådant barn udelades af familien; leddene står i kædens `opgaver` (`run_import_chain.familie_udfald`). Kun en skjult ægtefælle giver stadig kortet, som
  bagstopper: kæden afviser svaret, før tillægget fryses.
- **B37n — genbrug efter fuld kontrol (Task 12a-review I3).** Writerens genbrugsgren kører først efter alle
  autorisations-, par-, ordinal- og klausulkontroller og kræver præcis samme børnemængde, samme ægtefællerække og samme
  pakke-sha (som `fact_create`). Ellers `FAMILY_CREATE_AFVIGER`. At genbrugsgrenen efter et rigtigt fortryd peger på en
  slettet familie, hører til Task 16. Det samme gælder `family_marriage`: genkøres element 3 i en ny kørsel, efter at en offentlig ægtefælle er aktiveret (kø-rækken ikke længere `forberedt`), afvises det med `FAMILY_MARRIAGE_AFVIGER` (fail-closed; Task 15/16 skal tage højde for det).
- **B37o — én klausul pr. familie-element (Task 12a-review I4, M8).** Spænder en families børn over flere klausuler,
  eller hører et barn kun til via et navnepar, giver Python et kort for hele familien i stedet for payloaden (aldrig et
  delvist familieled). Python spejler desuden serverens kontroller for klausul/`ref`, dubletter og ægtefællens part.
  Kendt begrænsning; antallet måles på 7b før PR 4.
- **B37p — rettelse af B37e.** Hændelsen bærer forælderens `canonical_person_id` (`UNIQUE(batch_id, element_id)`
  tillader én). Personsletningen mister intet: barnets og ægtefællens rækker findes via `family_member.person_id`.
- **B37q — rettelse af B37l (Task 12a-rereview N1).** Bortfald af disponerede ægteskaber gættede en mor
  (»g. 1° m. N.N.; g. 2° m. Anna« gav alle børn til Anna). Reglen er nu: har forælderen præcis ét ikke-afvist ægteskab
  i alt, og har det `{"valg":"familie"}`, kommer børnene i den familie; ellers (0, flere, eller det ene er disponeret
  uden familie) i eneforælderfamilien. Den delte eksempelliste får formen ovenfor.
- **B37r — navneparbørn uden for filteret (Task 12a-rereview N2; præciserer B37o).** Grundlaget får pr. barn et
  eksplicit signal, der ikke afhænger af `par_godkendt`: et barn, som placeringen sætter under forælderen, men som kun
  har et navnepar (ingen godkendt klausulpar og ikke afgjort `par_forkert`), giver kortet `navnepar` for hele familien.
  Kontrollen ligger før filteret. Et barn afgjort `par_forkert` udelukkes som før og blokerer ikke. Selektorkontrakten
  for Task 20 (som B35i) fastlægger, hvordan signalet og byggerens `aegteskaber` dannes (serverens kriterier: status
  `<> 'rejected'` (som `relation_marriage_ordinals`; rettet 17/12, rereview 2 R1), forælderens persona som principal, ordinal fra `relation_marriage_ordinals`, B2-rækken med
  samme pakke-sha).

## Medlemskaber og blokken (Task 13, 14)

**B38. Task 13's ramme (controller 17/12; samme lærdomme som B34-B37, supplerer B16).**
- **B38a — ingen lokal person-id.** Planens `person_id` erstattes af `persona_key`; serveren afleder personen af den
  persona, der oprettede den (`kraev_egen_person`, som i Task 9-10). Prod-personer (`kort_samme`, Task 8) og
  ægtefæller får intet medlemskab og afvises (prod-person: den fælles kode `IMPORT_PERSON_FREMMED` fra `kraev_egen_person`; ægtefælle: `MEMBERSHIP_CREATE_IKKE_OPRETTELSESPERSONA`); Python sender dem ikke.
- **B38b — grundlagets nøgler.** `stamtavle` peger på placeringen med dens stabile nøgle, hvis placeringen har en
  (ellers med det id, manifestet læser af databasen før kørslen; implementeren dokumenterer valget med file:line).
  Serveren kontrollerer, at placeringen er gældende og hører til samme persona. `uden_koordinat.noegle` er nøglen på
  B2-rækken med kortvalget (Task 7, R3); serveren læser slægt og evt. linje derfra, aldrig fra payloaden.
- **B38c — genbrug og konflikt (B16).** Flere poster om samme person giver ét medlemskab: samme række genbruges, en
  konflikt giver en fejl. `editorial` uden koordinat, `agnatic` kun med gældende placering. »Ét medlemskab« gælder pr. kilde (samme grænse som promotionens FOREIGN_SOURCE): et medlemskab fra en anden kilde ved siden af er ikke en konflikt (Task 13-rereview N2).
- **B38d — hændelser og kvittering** følger B37e (`canonical_person_id`; ingen person-id uden for inventaret).
- **B38e — afgrænsning.** `uden_koordinat_synlig_paa_slaegtssiden` skrives i Task 15 (kræver aktivering).
  `red_promote_placement_memberships` røres ikke. Byggeren registreres ikke i `PAYLOAD_BYGGERE` (Task 20).

**B39. Task 14 (controller 17/12).** Blokken `import-rygrad-l1b` er bygget løbende siden Task 4a. Task 14 er derfor
en fuldstændighedskontrol, ikke en ny samling: hver funktion, tabel og kolonne fra Task 4-13 står i blokken
byte-ens med `schema.sql`, har ACL på de tre lister og md5-pin i verify-enheden (også `decide_source_persona_identity`
og `relation_binding_state`); katalogvagten er tom; B17 er allerede lavet i Task 4a (B24) og kontrolleres kun; alle
fire lokale PG-jobs fra `ci.yml` køres og er grønne.
