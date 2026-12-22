# PR 3-afgørelser (Task 15-18), 7b L1b

Preflight 17/12 (Opus) af planens PR 3-tekst mod koden efter PR 2 (#725). Afgørelserne går forud for planteksten.

## 1. Konflikttabel

| # | Task | Plantekst (kort) | Virkelighed (fil:linje) | Konsekvens |
|---|---|---|---|---|
| K1 | 15/16 | Aktivér, skjul og fortryd som operationer under en importbatch; ingen writer-navne | Operationsregistrering kræver `public.red_apply_reimport_<op>(uuid,text,jsonb)`, CHECK-listen `reimport_event_operation_check` (schema.sql:4892), `validate_reimport_authorization_payload` (5070), `red_finalize_reimport` (6503), `red_reimport_batch_result` (6574), R-hjælperne og db-rls×3/db-verify/`$public_red_revoke$` (testgruppen `register`, tests/sql/test-import-evidens.sql:30-215) | Tre nye operationer rører fire prod-funktioner, som ikke står i planens Architecture-liste. Listen og md5-pins skal udvides, og hver operation skal registreres alle steder |
| K2 | 15 | Kerne/overgang i `red_begin_import_batch` | `red_begin_reimport` (5259) læser ikke `import_metadata`; Codex 4a F1 (task-4a-review-codex.md:18) parkeret til T15; replay-grenen (5273-5280) returnerer gammel batch uden kørselstjek | Uden fix kan en importbundet S3-autorisation forbruges uden for importen, og replay kan kvittere for et forældet sæt. Skal ligge i T15's første del, før aktivering bygger på `skrevet` |
| K3 | 15 | Ny status `skrevet` via `red_import_skrevet` | `red_finalize_import_batch` (29529) flytter kun forberedt → delvist skrevet; intet sætter `skrevet`; `red_begin_import_batch` (29382) afviser alt andet end forberedt/delvist skrevet | Aktivering kan ikke åbne en batch via begin på en `skrevet` import. Kernen skal have en særskilt overgangstabel pr. operation (aktivér/skjul/fortryd), ikke genbrug af begins statusvagt |
| K4 | 15 | Låseorden: `change_set` ACCESS EXCLUSIVE → personer → `udskudte_skriv` (advisory) | Redaktørens samme_som-writere: advisory → `begin_change_set` (12564, ROW EXCLUSIVE); narrativvejen `narrative_record_state` (19250): kontrakt → `source_record FOR UPDATE` → `change_set` AE → person; purge `red_slet_person_helt` (28284): L6b change_set-rækker FOR UPDATE før L7 advisory, L8 ROW EXCLUSIVE »må IKKE styrkes«; PR 2's `family_create` (33108/33277) og `family_marriage` (33377/33488) tager allerede AE før advisory | Planens orden giver 40P01 mod `red_set_privat`/`red_samme_som` og mod enhver narrativ-writer (aktivering forlåser personer før record-låsene). Ingen orden, der holder AE, er fri af purge |
| K5 | 15 | `import_hide` i Task 15 | Skjul kræver `udskudte_fjern` og slettetilladelse; B4 lagde begge i Task 16 | Afhængighedsinversion. Kræver opdeling (se §3) |
| K6 | 15 | Genaktivering efter skjul | `udskudte_skriv` (31231) tager kun `status='forberedt'`; CHECK `(status='forberedt')=(skrevet_at IS NULL AND promotion_id IS NULL)` (31115); `RELATION_PROMOTION_ALREADY_APPLIED` → `UDSKUDT_MAAL_AENDRET`, kommentar udskyder til T16 | `fjernet`-rækker skrives aldrig igen; aktivér → skjul → aktivér fejler. Writer og evt. ny kolonne (`fjernet_at`) skal i `creation_import_projektion()` |
| K7 | 15/16 | Aktiveringssæt og fortrydsæt »importens personer og narrativer« | `creation_import_write` (29230) og `creation_import_batch` (28858) har ingen `koersel`; metadata-validatoren (30858) accepterer manglende koersel for skelet | Ingen kørselsdiskriminator: INSERT-rækker fra en gammel kørsel overlever genåbning. Aktivering, fortryd og replay-vagten skal dele én regel for, hvilke rækker der tæller |
| K8 | 15 | Trin 6 »pr. person« narrativ publiceres | `person_from_persona` (31570) laver kun narrativudkast for S5-stamtavleposter; `uden_koordinat` får intet (kvittering `udskudt_uden_koordinat`); spouse_create-narrativ ikke verificeret | Aktiveringen skal styres af narrativ-INSERT-rækker på skrivelisten, ikke af personlisten. Ellers fejler den på personer uden narrativ |
| K9 | 15 | Aktivering sætter `staged=false` | Writere af `person.staged`: `red_activate_reimport_batch` (7167), `red_publicer_udgave` (11009), `red_publicer_personer` (11040), fortryd-restore (via change_event-snapshot, ikke verificeret) | C-I1: de to `red_publicer_*` er uden importvagt og kaldes fra web (`web/src/data/redaktionWrite.ts:763,768`). En vagt ændrer to prod-funktioner, som Architecture-listen siger er uændrede |
| K10 | 16 | »Kopiér purge-låsesekvensen ordret« | Sekvensen indeholder `guard_identity_mutation_snapshot` (skriver `identity_mutation_generation`, klasse `aldrig`) og R31 sletter change_sets | Under en importbatch giver det `IMPORT_TABEL_FORBUDT`; `udskudte_skriv` udelader den af samme grund. Fortryd skal beholde change_sets som audit. Kopien må ikke være ordret |
| K11 | 16 | Ny tabel `creation_import_slettetilladelse` | `creation_import_tabelklasse()` (28924), triggerløkken (29616-29640), katalogvagt; `person_purge_manifest` er `aldrig` | Uden klasse og trigger bliver katalogvagten og verify `creation-import-l0` røde. Manifestet kan ikke genbruges |
| K12 | 16 | To `reject_*`-funktioner får DELETE-gren | `interpretation_promotion` og `identity_event` står under `reject_evidence_mutation`, som også vogter al skeletevidens; `narrative_publication_event` under `reject_narrative_publication_event_mutation`; `reimport_event` under `reject_reimport_writer_mutation` | DELETE-grenen skal afgrænses til en lukket tabelliste, ellers åbnes skeletevidensen. Slettes familie-accept-v1 (K13), skal `interpretation`/`_observation`/`_party` også med |
| K13 | 16/18 | Skelet uændret: S1=S4=S6 | Ledger Task 6 N2: familie-accept-v1 (skelet) peger på slettet familie efter fortryd | Skeletinvarianten holder ikke uden en afgørelse om accept-versionerne |
| K14 | 16 | »evt.« afvis i `red_fortryd_change_set` | `red_fortryd_change_set` (12720) afviser kun `operation='fortryd'`/reverterer_id og narrativpubliceringssæt | Importens change_sets kan fortrydes enkeltvis. Afvisningen er en sikker prod-funktionsændring og skal på listen |
| K15 | 16 | Tjek indgående referencer (polymorf) | `creation_import_polymorf()` (29094) inkluderer `change_set.subjekt` | Importens egne audit-change_sets ville blokere. Audit-klassen skal undtages; brugertabeller blokerer fortsat |
| K16 | 16 | Fortryd sletter importens personer | `bookmark.person_id ON DELETE CASCADE` (3742); `person_create_receipt` CASCADE (14312); `haendelse` CASCADE fra narrativ (7444); `fact_stedform.fact_id` CASCADE (3825); bookmarks klasse ikke verificeret | Cascade under en fanget batch rammer andres rækker (bogmærker, redaktørens navneformbinding). Preview skal liste dem som afvigelser og afvise, ikke crashe i fangsten |
| K17 | 16 | Purge-inventar uændret | `L1b-disposition` blokér og `L1b-udskudt` blokér uden statusfilter (26159-26160) | I1 og I2 fra slutreviewet kræver ændring af inventaret og dets hash én gang |
| K18 | 16 | Testliste | B4: `skriv_og_fjern_rundtur`, `skriv_fjern_skriv`; ledger: fact_stedform-cascade, identitetsstrøm (`genkoersel_efter_fortryd`), Task 13 M3; B37n: `FAMILY_MARRIAGE_AFVIGER` efter aktivering | Mangler i planens liste |
| K19 | 15 | Testliste | B38e `uden_koordinat_synlig_paa_slaegtssiden`; B37g `boernekilde_vises_efter_aktivering` | Mangler i planens liste |
| K20 | 15 | kort_samme-narrativgren | B33: 4b udskudt | Grenen findes ikke; tests om 4b (og B29's positive prod_person-tests) er ikke relevante. M4 bliver moot (B43) |
| K21 | 17 | Vinduet: fremmed change_set på importens rækker | `change_event` har kun indeks på `(change_set_id, seq)` (tabel ved 12535); `kortred_7b_aaben` (30407) bruger `vindue_lukket_at` | Opslag på `(tabel,row_pk)` er sekventielt. Pk-form (`_row_pk` vs `creation_import_pk`) ikke verificeret ens |
| K22 | 15/16/17 | Delt grundlag (blok `import-fortryd-l1b`, verify-enhed, pins, opgraderingsscript) | Står i Task 19 trin 1, som er uden for PR 3 | PR 3 mangler en grundlagsopgave i stil med 4a (B1, B39) |
| K23 | 15 | S11 slægtsnarrativ privat | Ikke i L1b (L4) | Kun note |
| K24 | 15 | Slægtsstatus | `slaegt.status='historical'` hårdkodet (ikke verificeret linje) | Generalitet, minor |
| K25 | 15 | `import_hide` »skjuler« uden narrativmekanisme | `reverse_narrative_publication_event` (20534) vender kun den seneste event (`NARRATIVE_PUBLICATION_EVENT_NOT_LATEST`, ca. 20649), tilføjer en reversal-event og afviser kun genpublicering af en forgænger, hvis personen er levende/privat/staged (ca. 20671-20673); publish efter reversal ikke verificeret | Skjul skal vende narrativpubliceringen før `staged=true`; genaktivering skal publicere på ny oven på en reversal. Om publish → reversal → publish er lovligt, er ikke verificeret |
| K26 | 16 | Fortryd sletter narrativer | `haendelse.narrative_id ON DELETE CASCADE` (7444) og `haendelse` er klasse `aldrig` (tabelklasse, 28924ff); `bookmark` ligeså `aldrig` (CASCADE 3742) | En cascade under fanget batch rejser `IMPORT_TABEL_FORBUDT` i fangsten. Fortryd skal finde rækkerne før første DELETE |

**Antal konflikter: 26** (K23-K24 er noter, ikke blokerende).

## 2. Foreslåede afgørelser

**B40 — Grundlagsopgave 15a.** PR 3 begynder med en 4a-lignende opgave: blok `import-fortryd-l1b` i
db-migrations, verify-enhed, md5-pins, opgraderingsscript, registrering af operationerne `import_activate`,
`import_hide`, `import_reverse` overalt (K1), koersel-tjek i startkernen inkl. replay (K2, Codex F1/F3),
overgangstabel og `red_import_skrevet`. *Hvorfor:* Task 19 trin 1 er uden for scope, og 15-17 kan ikke
testes uden blokken. *Pris hvis forkert:* hver opgave opfinder sin egen blokdel, og pins driver.

**B41 — Sættene er kørselsuafhængige; koersel kun til replay.** Aktiverings- og fortrydsættet er alle
INSERT-rækker på importens skriveliste, hvis række stadig findes, uanset kørsel. `creation_import_batch`
får `koersel` udelukkende til replay-vagten (K2): en batch fra en tidligere kørsel må ikke genafspilles.
Ingen kode i schema.sql hæver i dag `creation_import.koersel` (grep: kun læsninger, fx 31009, 31389); at
genåbning (Task 17) hæver den, er ikke verificeret og skal stå i 17. *Hvorfor:* K7; en tidligere kørsels
rækker, der overlevede, er stadig importens og skal med i fortryd. *Pris:* en gammel batch genafspilles
under ny godkendelse, eller en overlevende række glemmes.

**B42 — Aktiveringssæt.** Personer = INSERT på `person` i skrivelisten, som stadig findes (S5 + spouse_create).
Narrativer = INSERT på `narrative` joinet til `narrative_record_publication` → (person, source_id, record_key),
krydstjekket mod `person_from_persona`-kvitteringerne i `reimport_event`. kort_samme- og klyngepersoner: intet.
`uden_koordinat`: intet narrativ. *Hvorfor:* writerne er persona-nøglede, 4b udskudt, ikke alle har narrativ (K8).
*Pris:* forkert sæt publicerer fremmede eller glemmer importens.

**B43 — Task 8 M4.** Moot i L1b: aktivering skriver intet på kort_samme-personer, og `udskudte_skriv` tjekker
allerede `person_offentlig` for partnere. Test `aktivering_roerer_ikke_kort_samme` (bitidentisk). Genåbnes i 4b.
*Hvorfor:* M4 handlede om at publicere oven på en offentlig person; uden 4b-grenen sker det ikke.
*Pris:* en offentlighedsfejl i 4b slipper igennem, hvis genåbningen glemmes.

**B44 — Låseorden for aktivér/skjul/fortryd.** Global orden: kontrakt delt → (`daa-fortryd-slet` delt ved
fortryd) → importens `source_record`-rækker FOR UPDATE i id-orden → samme_som advisory → `change_set` AE →
`creation_import`-rækken → personer (id-orden) → familier → udskudt-rækker. Narrativkald genindtræder i allerede
holdte låse. Tests mod `red_set_privat`, `red_samme_som` og en narrativ-writer. Purge (L6b RowShare før L7)
dokumenteres som kendt rest-40P01 (rollback, gentag; én redaktør, R37B-6). Anbefaling, betinget af
projektejeren (§5.3): PR 2's `family_create`/`family_marriage` (AE før advisory) rettes til samme orden i
15a. *Hvorfor:* K4; record-først følger narrativvejen, advisory før `change_set` følger samme_som-writerne,
så kun purge står tilbage. *Pris:* deadlock i prod under aktivering, mens læsere står i kø bag AE.

**B45 — Ingen egen change_set til staged/slaegt-opdateringer.** Aktivering/skjul skriver `staged` uden
change_set (som `red_activate_reimport_batch`, 7167); kun narrativpubliceringen får change_sets via sin
egen vej. Historikken bærer skrivelisten. *Alternativ:* change_set + afvisning i `red_fortryd_change_set`.
*Hvorfor:* en change_set på staged-opdateringen ville kunne fortrydes enkeltvis (K14) og ramme vinduet (K21)
som »fremmed«. *Pris:* fortryd-UI viser ikke aktiveringen; redaktøren må bruge importens skjul.

**B46 — Genaktivering (K6).** Skjul sætter importens udskudt-rækker tilbage til `forberedt` med
`skrevet_at`/`promotion_id` = NULL (overholder CHECK'en ved schema.sql:31134), efter at `udskudte_fjern` har
fjernet familiemedlemmet og promotionen; `fjernet` bruges kun ved fortryd/purge. Så kan `udskudte_skriv`
genaktivere med uændret statusfilter, og `ALREADY_APPLIED` på importens egen promotion kan ikke opstå. Får
rækken skjul-historik (fx `fjernet_at`), står den nye kolonne i `creation_import_projektion()`. *Hvorfor:* den
mindste ændring, der respekterer CHECK'en og den eksisterende writer. *Pris:* skjul er envejs, eller skjul og
fortryd kan ikke skelnes i rækken.

**B47 — Opdeling skjul/fortryd-infrastruktur (K5).** `udskudte_fjern`, slettetilladelsestabellen og
DELETE-grenene flyttes til 16a, før 15b (aktivér + skjul). *Hvorfor:* B4 placerede dem i 16, men skjul
bruger dem. *Pris:* skjul bygges på en writer, der ikke findes.

**B48 — Slettetilladelse (K11).** Ny tabel `private.creation_import_slettetilladelse`, klasse `midlertidig`,
nøglet på (xid, backend_pid, tabel, pk) som purge-manifestet, med L0-trigger og TRUNCATE-vagt, og en
purge-inventarrække. *Hvorfor:* `person_purge_manifest` er `aldrig` og kan ikke skrives under en batch.
*Pris:* katalogvagt rød, eller tilladelsen lækker mellem transaktioner.

**B49 — DELETE-grene (K12).** `reject_evidence_mutation` og `reject_narrative_publication_event_mutation`
får en DELETE-gren, der kræver en slettetilladelsesrække og en lukket tabelliste: `interpretation_promotion`,
`identity_event`-strøm (hel), `narrative_publication_event` (importens strømme), familie-accept-v1's
`interpretation`/`_observation`/`_party`. `reject_reimport_writer_mutation` røres ikke: `reimport_event` er
audit og bevares. *Hvorfor:* samme funktion vogter al skeletevidens. *Pris:* åben grind til skeletevidens.

**B50 — Familie-accept-v1 slettes (K13, ledger N2).** Accept-versioner, hvis evidens peger på en familie
fra importen, behandles som `slettes` (som promotions). Task 18's skeletinvariant justeres til
»S1=S4=S6 minus importens accept-versioner«. *Alternativ:* genåbningsversion. *Hvorfor:* spec-reglen for
promotions gælder samme slags spor. *Pris:* skelet peger på slettede familier.

**B51 — Identitetsstrøm ved fortryd.** Hele `identity_event`-strømmen for importens nyoprettede personer
slettes (person_create/spouse_create er version 0); `guard_identity_mutation_snapshot` udelades som i
`udskudte_skriv` (K10). Test `genkoersel_efter_fortryd` ad den rigtige vej. *Hvorfor:* de udskudte
konsistenstriggere kræver hel strøm. *Pris:* deferred konsistenstrigger fejler ved commit.

**B52 — `red_fortryd_change_set` afviser importens sæt (K14).** Ny kode `IMPORT_FORTRYD_KRAEVET` for
change_sets på importens skriveliste (audit-klassen). Prod-funktion på listen + md5 + opgraderingstest.
*Hvorfor:* spec §6.2 kræver, at importen fortrydes som helhed. *Pris:* enkeltvis fortryd efterlader halv import.

**B53 — Indgående referencer (K15, K16, K26).** Tjekket undtager importens audit-change_sets; brugertabeller
(bookmark, note, suggestion), `haendelse` (aldrig, cascade fra narrativ) og fremmede cascade-rækker
(`fact_stedform` fra redaktøren) blokerer og vises i preview som afvigelser. Fortryd fejler før første
DELETE. *Hvorfor:* en cascade ind i en `aldrig`-tabel rejser `IMPORT_TABEL_FORBUDT` midt i fangsten, og spec
§6.2 tillader kun sletning efter skrivelistens pk. *Pris:* fremmede data slettes stille, eller fortryd crasher
halvvejs.

**B54 — I1.** Purge-inventaret ændrer `L1b-disposition` fra blokér til `nulstil` på `person_id`
(rækken bevares som audit). Ændres i 16b sammen med B55, én hash. *Hvorfor:* dispositionen er en afgørelse,
ikke persondata, og må ikke låse en person fast. *Pris:* purge af personen blokeres for evigt.

**B55 — I2 (betinget af projektejeren, §5.2).** `L1b-udskudt` blokerer kun ved `status='forberedt'`.
`skrevet`/`fjernet`-rækker får `person_id` nulstillet af purge; purgens change_set lukker vinduet, så fortryd
stoppes alligevel. `family_id`-grenen (importens egne familier) forbliver blokér; brug fortryd. Test: en
`fjernet`-række blokerer ikke. (Bemærk: `person_id` er i dag NOT NULL, schema.sql:31121; nulstilling kræver
at kolonnen bliver nullable, alternativt slettes rækken.) *Hvorfor:* en gennemført vielse er historik, ikke en
ventende skrivning. *Pris:* purge af en offentlig partner ændrer en åben import.

**B56 — C-I4.** By design (B15 bortfald; ingen persondata). Test i 16b: en udefra kommende purge af et barn
lukker vinduet og stopper fortryd. *Hvorfor:* vinduet (§5.6) er netop stoppet for fremmede ændringer.
*Pris:* ingen ud over dokumentationen.

**B57 — C-I1 (betinget af projektejeren, §5.1).** Filter, ikke afvisning, i `red_publicer_udgave` og
`red_publicer_personer`: personer på skrivelisten for en import med status ≠ `publiceret` springes over, og
antallet returneres. Begge på listen + md5 + opgraderingstest; mobil-linje »ikke relevant« (web kalder dem).
*Alternativ:* kun runbook. *Hvorfor:* en afvisning ville blokere udgavepublicering for hele kilden.
*Pris:* web kan publicere staged importpersoner uden om importens aktivering.

**B58 — `red_import_skrevet` kræver** dækning hul=0 (dækker uafklarede kort for hovedposter og ægteskaber),
ingen åben/ufinaliseret batch, godkendelse for nuværende koersel, og alle importens udskudt-rækker i
`forberedt`. Der findes ingen server-side korttabel; kort ud over dækningen er kædens ansvar (Task 20).
*Hvorfor:* `skrevet` er porten til aktivering. *Pris:* en halvskrevet import kan aktiveres.

**B59 — 60 s-tidsstoppet.** Aktivering er én sætning, så prods `statement_timeout` (2 min) gælder, og AE
holdes hele vejen. Lokalt måles en syntetisk kørsel i 7b-størrelse (~101 hovedposter + ægtefæller, ~100
narrativer, udskudte) med samtidig redaktørsession; total og AE-holdetid rapporteres. Den lokale tærskel er en
pladsholder, som generalprøven (Task 19) fastsætter ud fra målt forhold lokal/prod; ingen faktor er
dokumenteret i dag. Kopi 3 (levende data) kun controller. *Hvorfor:* prods faktor kan ikke måles lokalt, men
holdetid og skalering kan. *Pris:* læsere låses ude i op til minutter.

**B60 — Vindues-opslag (K21).** Afgrænset af `change_set_id ≥` importens første change_set (monoton
sekvens) i stedet for et nyt prod-indeks; pk-formen normaliseres via én hjælper. *Hvorfor:* bruger det
eksisterende indeks `(change_set_id, seq)`. *Pris:* langsomt opslag eller falsk lukket vindue.

**B61 — Skjul af narrativer (K25).** Skjul vender importens narrativpubliceringer med
`reverse_narrative_publication_event` (seneste event pr. strøm) FØR `staged=true`; genaktivering publicerer
på ny med en ny event oven på reversal. Har en redaktør publiceret ovenpå (`NOT_LATEST`), stopper skjul
(vinduet er lukket). At publish efter reversal er lovligt, er ikke verificeret; 15b skal bevise det med testen
`aktiver_skjul_aktiver`, før resten bygges. *Hvorfor:* reversal afviser kun genpublicering for en staged
person, så rækkefølgen reversal → staged er den eneste, der ikke rammer vagten. *Pris:* skjulte personer
forbliver synlige gennem narrativet, eller genaktivering er umulig.

**Antal afgørelser: 22 (B40-B61).**

## 3. Opdeling

- **15a** Grundlag (B40, B41, B44's rettelse af PR 2-writerne, B58).
- **16a** Slettetilladelse, DELETE-grene, `udskudte_fjern`, genindtrædende `udskudte_skriv` (B46-B49).
- **15b** Aktivér + skjul (B42, B43, B45, B61; første test `aktiver_skjul_aktiver`) + tests K19.
- **16b** Fortryd (B50-B53; K26), purge-inventar I1/I2 (B54-B56), afvisning i `red_fortryd_change_set` + tests K18.
- **15c** C-I1-filter (B57), kan stå alene.
- **17** Vindue/genåbn (B60).
- **18** Værktøjer (`tilstand.sql`, `skelet.sql`, `audit.sql`) + rundtur, med B50's justerede skeletinvariant.

## 4. Rækkefølge og forbud

Rækkefølge: 15a → 16a → 15b → 16b → 15c → 17 → 18. 15c kan køres parallelt efter 15a.

PR 3 må IKKE: køre prod-DDL eller prod-skrivning, køre generalprøve, udføre Task 19 (runbook, md5 af
`red_set_koen` i prod, steder-runbooks), pushe til eller merge i main. Stop før Task 19. L1b-fortryd skal
kunne køre før L1a-fortryd (ledger Task 7), men det prøves først i Task 19.

## 5. Kræver projektejeren

1. **C-I1 (B57):** vagt i to prod-funktioner, som web bruger, eller kun runbook.
2. **I2 (B55):** må purge af en offentlig partner ændre en åben import (nulstil udskudt-rækker), eller skal
   purge blokere? Kan ikke udledes af spec §6.2 eller invariant 8.
3. **B44:** skal PR 2's `family_create`/`family_marriage` rettes til den nye låseorden nu (rører PR 2's kode),

## 6. Controllerens afgørelser om §5 (17/12)

Projektejeren gav 17/12 controlleren lov til selv at træffe afgørelser og se dem igennem bagefter. Afgørelserne
B40-B61 ovenfor går forud for planteksten til Task 15-18, ligesom B1-B39 for PR 2.

- **§5.1 (B57) – bekræftet:** filter, ikke afvisning, i `red_publicer_udgave`/`red_publicer_personer`. Opgave 15c.
- **§5.3 (B44) – bekræftet:** PR 2's `family_create`/`family_marriage` rettes til den globale låseorden i 15a.
  *Hvorfor:* PR 2 er ikke merget, og en kendt deadlock-orden må ikke nå prod. *Pris:* PR 3 ændrer to PR 2-funktioner
  (nye md5-pins).
- **§5.2 (B55) – foreløbig, projektejeren ser den igennem:** purge af en offentlig partner må ændre en åben import.
  `L1b-udskudt` blokerer kun ved `status='forberedt'`; ved `skrevet`/`fjernet` nulstiller purge `person_id`
  (kolonnen bliver nullable; rækken bevares som revisionsspor). *Hvorfor:* invariant 8's ret til sletning vejer
  tungere end importens bekvemmelighed, og purgens change_set lukker vinduet, så fortryd stopper alligevel.
  *Pris:* en import, hvis partner er slettet, kan ikke fortrydes automatisk; redaktøren må rydde den.
- **§5.4 (B61):** fejler 15b's første test `aktiver_skjul_aktiver`, stopper controlleren og spørger projektejeren.

Rækkefølge: 15a → 16a → 15b → 16b → 15c → 17 → 18. Stop før Task 19.

## 7. Afgørelser fra review af 15a (17/12)

- **B44a.** samme_som-advisory'en tages én gang i `private.begin_import_kerne` for hver importbatch og overgang (efter
  `creation_import`-rækken), før nogen writer kan tage `change_set` AE. Writernes egne kald er genindtrædende.
  *Hvorfor:* writerne kører i samme transaktion i manifestets rækkefølge, så en pr.-funktion-rettelse holdt ikke.
  *Pris:* importbatches serialiseres mod samme_som-writerne hele batchen igennem.
- **B41a.** Overgange bruger aldrig replay. Et replay-match afvises før autorisationen forbruges
  (`IMPORT_OVERGANG_KRAEVER_NY_AUTORISATION`).
- **B41b (bindes i 15b).** Overgangselementets værdi er præcis `{"status_foer", "overgang_nr"}`. `begin_import_kerne`
  kontrollerer den mod importens nuværende status og antallet af tidligere overgangsbatches, før autorisationen
  forbruges (`IMPORT_OVERGANG_TILSTAND_AFVIGER`). Tests: forældet autorisation afvist; forkert `overgang_nr` afvist.
  *Hvorfor:* en autorisation udstedt i status `skrevet` kan ellers bruges efter aktivér → skjul. *Pris:* kæden (Task 20)
  skal kende overgangsnummeret.
- **15b skal også:** bevise `aktiver_skjul_aktiver` gennem de rigtige writere (ikke indsatte batches); en
  to-sessionstest med de rigtige writere, der også kontrollerer session B's resultat (N4); og en test af, at
  `udskudte_skriv` selv tager advisory'en, uafhængigt af kernen (N2).
- **Til Task 19:** runbooken skal sige, at personsletning ikke må køre, mens en importbatch er åben (kendt 40P01 med
  purge, nu mulig hele batchen igennem, N3); drift-vagt for erstattede prod-kroppe før blokken (M8).

## 8. Afgørelser fra review af 16a (17/12)

16a godkendt (0 kritiske, 0 vigtige). Bindende for 15b og 16b:
- **B48a.** `slettetilladelse_giv` kræver en åben importbatch, der er begyndt i samme transaktion, så enhver tilladt
  sletning lander på skrivelisten (16a M1).
- **B48b.** `udskudte_fjern` (og senere 16b's fortryd) rydder kun de tilladelser, den selv har givet, ikke alle
  kalderens (16a M2).
- Kan tages med i 15b/16b: egne fejlkoder i stedet for rå 23503 fra `relation_reopen`/`text_revision_reconciliation`
  (M3); den forældede kommentar uden for `udskudte_skriv`'s krop (M4); testhullerne i M5. M6 (rækken er stadig
  importens) sikres af vinduet i Task 17.

## 9. Afgørelser fra Codex' review af 15a og 16a (17/12)

Codex (gpt-6.2-sol, high) fandt 0 kritiske, 7 vigtige og 1 mindre fund. Opus har afvejet dem (`opus-afvej-codex-15a16a.md` i SDD-mappen). Alle er ægte, men ingen kan udløses af dagens kaldere.
- **Rettes før 16b i en egen rettelse:** I6 (`IS DISTINCT FROM` for manifest- og preview-hash i `begin_reimport_kerne`, test `start_null_hash_afvist`) og I7 (R autoriserer altid overgange importbundet).
- **B48c (til 16b).** Slettetilladelsen bindes til batch-id (`batch_id` i nøglen). `slettetilladelse_tilladt` kræver, at GUC-batchen er åben, er begyndt i samme xid og er tilladelsens batch. Tests `slettetilladelse_efter_finalize_afvist` og `slettetilladelse_anden_batch_afvist`. *Pris:* en glemt tilladelse kan bruges efter finalize eller i en anden batch i samme transaktion.
- **B52a (til 16b).** `red_fortryd_change_set` tager samme_som-advisory'en (betinget, som i dag) før `LOCK TABLE change_set IN ACCESS SHARE`. `begin_import_kerne` tager `daa-fortryd-slet` delt lige efter P1 for alle overgange, før P2. P-listen rettes. Test `fortryd_samme_som_under_import` (to sessioner, rigtige writere). *Hvorfor:* B44a indførte en cyklus mellem redaktørens fortryd af et samme_som-sæt og en åben import, og den kan ramme med én redaktør. *Pris:* 40P01 under import.
- **M1 (til 16b).** Blokkens verify-enhed kontrollerer `tgenabled`, funktion, type og WHEN for `trg_creation_import` og TRUNCATE-vagten for blokkens tabeller, som L0-vagten gør.
- **Kendte rester (kommentarblok, PR-beskrivelse og Task 19-runbook):** I3 (runnerens preflight tager P4 før P1, så importer startes kun gennem runneren) og I4 (`person_from_persona` tager P7 før sin egen post P6; ingen redaktørvej når posten; rettes i PR 3, hvis en sådan vej opstår). I2 er dækket af B48b.
- **Task 19-runbook:** Mens en importbatch er åben, må der ikke køres personsletning og ikke fortrydes samme_som-sæt i redaktionen, før B52a er i prod.

## 10. Afgørelser fra review af 15b (17/12)

- **B62 (foreløbig, projektejeren ser den igennem).** Referencetabellerne `slaegt`, `lineage` og `family` er offentlige efter et bevidst design (db-rls.sql §1: »ikke personfølsomme«), også for en import før aktivering. Anon kan derfor se den nye slægts navn og familierækker (kun id'er) før aktiveringen. Personer, `family_member`, fakta, relationer og narrativer er stadig skjult. PR 3 ændrer ikke RLS på de tre tabeller. Testen må ikke skjule det bag et filter på `slaegt.status`. Den skal vise eksplicit, hvad anon ser i de fire tilstande (før, under, efter aktivering og efter skjul), og fixturen skal have fakta, familier og familiefakta. *Hvorfor:* en RLS-ændring på tre prod-referencetabeller, som web læser overalt, ligger uden for PR 3 og ville kræve en egen beslutning. *Pris:* i importvinduet kan en tom slægt og tomme familier ses gennem REST, og web kan vise slægtens navn uden personer. Kendt begrænsning i PR-beskrivelsen.

## 11. Afgørelser fra review af 16b (17/12)

Opus' review (`task-16b-review.md`) har vurderet Codex' adversariale review (`codex-16b-rapport.md`, NO-GO) og to fund fra det automatiske sikkerhedsreview. Det giver 1 kritisk og 5 vigtige fund.
- **B63 (C1, invariant 8).** Personsletningen skal kunne fjerne alle spor af en person, som fortrydelsen selv har slettet. `red_slet_person_helt` og dens preview accepterer et id uden `person`-række, når id'et har spor i fortrydelsens kopier, i `reimport_event.canonical_person_id` eller i historikken. Planen tager kun disse spor, under samme lås-, preview- og manifestkontrakt. Kopitabellen får `person_ids bigint[]` (GIN) i stedet for `person_id`. Id'erne beregnes ved kopieringen gennem hele kæden: faktum, relation (begge ender), familie (medlemmer), påstand/konklusion → faktum/relation, citation → påstand, text_mention og promotion. *Hvorfor:* uden en slettevej bliver persondata liggende for altid i revisionssporet. *Pris:* GDPR-sletning er umulig efter en fortrydelse.
- **B50a (I2).** B50 udvides. Fortrydelsens sæt omfatter alle accepterede fortolkninger, som importen har indsat, når deres `decision_evidence->>'family_id'` er en af importens familier. Det gælder mindst `familie-accept-v1` og `boerneklausul-v1` med observation og part. Skeletinvarianten i Task 18 justeres tilsvarende. *Pris:* en accepteret fortolkning kan pege på en slettet familie.
- **B52b (I4).** `red_slet_person_helt` tager `daa-fortryd-slet` delt lige efter kontraktlåsen (L1) og før strukturlåsen. Så serialiseres personsletningen mod redaktørens fortryd, som tager låsen eksklusivt. Kommentaren ved L1b rettes: den sagde, at sletningen ikke tager låsen, men det var en beskrivelse, ikke et krav. *Hvorfor:* B52a's ombytning gav en ny 40P01 mellem personsletning og almindelig fortryd af et samme_som-sæt, også uden for en import. *Pris:* personsletning venter på en igangværende fortryd (sjældent; begge er redaktørhandlinger).
- **B53a (I3).** B53's tjek af indgående referencer omfatter `feed_pin` via `private.feed_pin_maal`. Det øvrige purge-inventar gennemgås mod preview. *Pris:* et fastgjort kort i feedet peger på en slettet familie eller person.
- **B44b (I5).** `begin_import_kerne` tager strukturlåsen lige efter `daa-fortryd-slet` og før P2 for alle overgange. Fortrydelsen tager P8/P9 efter P7 og før P11. P-listen rettes. Personsletning mod en åben importbatch forbliver kendt rest (N3/§7).
- **I1:** pins og opgraderingstest for `red_fortryd_change_set` og `red_slet_person_helt` (B52 krævede det allerede).
- **Til Task 17:** vinduet håndhæves i fortrydelsens beregning, og fristen gælder også efter skjul (Codex I5). Genbrug af familietrinnet (S8) går på nettoeffekt (Codex I7, del 2). Genåbning og `fjernet`. Redaktionens narrativ-undo på importens narrativer lukker vinduet (Codex I8).
- **Codex I2** (person-id i godkendelsens autorisation efter personsletning): det er kun et id uden personoplysninger, ligesom S44a-resten. Kendt rest i PR-beskrivelsen.

## 12. Afgørelser fra review af 16b, runde 2 (17/12)

- **B55a (foreløbig, projektejeren ser den igennem; invariant 8).** Personsletningens S39f-blokering (`anden_promotion`) viger for importens egne promotions, dvs. promotions hvis INSERT står på en imports skriveliste. Personsletningen sletter dem som en del af personens spor. Purgens change_set lukker importens vindue (B56), så fortryd stoppes bagefter. *Hvorfor:* en ægtefælle, som importen selv har oprettet, kunne ellers kun slettes efter en fortrydelse, og fortrydelse er ikke altid mulig (vinduet kan være lukket, og B53-afvigelser kan spærre). *Pris:* en slettet persons importvielse fjernes midt i en aktiveret import, og redaktøren må rydde resten af importen.
- **B63a (N1).** Spøgelsesfamilier begrænses til familier, der har en kopi i fortrydelsens revisionsspor (`tabel='family'`). `change_event`-grenen udgår. Live-reglen (højst én anden partner, ingen andre medlemmer) gælder også for kopiens medlemmer. *Pris:* personsletning af én person sletter andre medlemmers historik om en familie, som en redaktør har slettet.
- **B63's udvidelse af gaten** (et id uden `person`-række med spor i kopier, `canonical_person_id` eller historik) ændrer adfærd i prod. Den skal stå i PR-beskrivelsen og i `docs/decisions.md`, når PR 3 merges.

## 13. Afgørelser fra review af 16b, runde 3 (18/12)

- **B63b (N2, erstatter B63a's genkendelse).** En spøgelsesfamilie genkendes ud fra personens egen medlemskopi (`tabel='family_member'` i fortrydelsens kopier). Kopien beviser også, at importens fortrydelse slettede familien. Live-reglen anvendes på de medlemskopier, der er tilbage. Når familiens sidste medlem personslettes, er historikken om familiens indhold væk. Test: personslet alle medlemmer efter hinanden, og kontrollér, at noteloggen er væk efter det sidste.
- **B55b (foreløbig, projektejeren ser den igennem; udvider B55a).** S39b viger også for importskrevne promotions på en familie, der slettes. De slettes sammen med familien som `egen`. *Hvorfor:* en ægtefælle, som importen har oprettet, i et barnløst importægteskab kunne ellers kun slettes efter en fortrydelse.
- **Inventar og pins.** B55a og B55b får deres egen inventarrække i stedet for genbrug af `Prom_egen_fam`, med et bevidst skift af purge-hashen. `person_purge_tilladt` md5-pinnes, fordi den er en sikkerhedsvagt, der ændres i prod.

## 14. Afgørelser fra review af 16b, runde 4 (18/12)

- **B63c.** En spøgelsesfamilie kræver også bevis for, at importen selv oprettede familien. Beviset er, at fortrydelsens import har en `INSERT` på `family` med familiens id på sin skriveliste. Skrivelisten bliver hverken slettet af personsletning eller af fortrydelse, og den rummer ingen persondata. Negativ test: en familie, som en redaktør har slettet, og som importen ikke har oprettet, må ikke blive en spøgelsesfamilie, heller ikke selv om importen har tilføjet et medlem. *Hvorfor:* uden beviset kan en fremtidig writer, der tilføjer medlemmer til eksisterende familier, åbne N1-skaden igen.
- **B55b's afgrænsning.** B55b dækker kun promotions på selve familien. L1b's writere skriver ikke promotions på en families fakta, relationer eller påstande. En fremtidig writer af den slags bliver blokeret af S39b, så afgrænsningen fejler lukket.
- **Testens begrænsning (B63c).** `purge_fremmed_familie_ikke_spoegelse` lægger medlemskopien ind direkte, fordi ingen L1b-writer kan tilføje et medlem til en familie, importen ikke selv har oprettet. Testen beviser vagten, ikke en skrivevej. Den skal erstattes af en test gennem den rigtige writer, når en writer begynder at tilføje medlemmer til eksisterende familier.

## 15. Afgørelser fra Task 17 og 18 og slutreviewet (20/12)

Controllerens afgørelser under 17/12-tilladelsen. Foreløbige afgørelser kan projektejeren omgøre.

- **B60, ankeret.** Vinduets nedre grænse er den første `change_set` med `created_at` mindst én time før den nuværende kørsels første skrivning (`creation_import_batch.koersel`). Når 14-dagesfristen er passeret, læses kun op til fristen (øvre grænse). Rest: inden for et vindue, der ikke er udløbet, er opslaget stadig lineært i antal hændelser.
- **Kortredaktørens 14-dagesregel (foreløbig, kræver projektejerens ja).** `private.kortred_7b_aaben(text,jsonb)` svarer ikke længere »åben« 14 dage efter `publiceret_at`. Uden reglen ville en import låse sine steder for kortredaktøren for altid, fordi ingen kalder `red_luk_import_vindue` automatisk. En fremmed ændring inden 14 dage låser stadig for meget, hvilket er den sikre retning. Funktionen stammer fra blokken `steder-navneform`, så runbooken til at fortryde den blok (`docs/runbooks/2026-12-10-steder-navneform-ddl-fortryd.sql`) nægter efter denne DDL. Det er korrekt adfærd, og det skal stå i Task 19's runbook.
- **Genåbning er en ny kørsel.** `red_genaabn_import` sætter `koersel+1`. Kørslen får sit eget skelet (godkendelse, dispositioner og regelfortolkninger). Invarianten for skelettet er derfor: S1 = S4 minus importens accept-versioner (B50/B50a), og S4 → S6 har kun kørsel 2's egne nye rækker. En accept-version, der står tilbage efter fortrydelse, er altid et fund (`skelet.sql`).
- **Afledte tabeller i `uberoert.sql`.** En slettet fremmed række i en afledt tabel (`private.creation_import_afledt_tabel`, i dag kun `slaegtsnavn_karantaene`) er en afledning og tillades uden tilladelse. Andre slettede fremmede rækker afvises stadig.
- **Sammenligning kørsel mod kørsel.** TOTAL beregnes kun over klassen `slettes`. Uklassificerede tabeller kommer altid igennem filteret og giver deres fund.
- **Kendte rester (ikke blokerende):**
  - (a) Løst 20/12 (blokken `import-l1b-rester`, projektejerens valg »fjern v1«): fortrydelsen fjerner nu børneklausulens v1 med observation og part; se `docs/decisions.md` 2026-12-20.
  - (b) `INDHOLD_AENDRET` lukker ikke vinduet.
  - (c) Status `fjernet` har ingen writer.
  - (d) `red_genaabn_import` har intet revisionsspor og overskriver `vindue_lukket_*`. Det er uden betydning, fordi kolonnen altid er NULL, når status er `fortrudt`.
  - (e) Tidspunktet for `RAEKKE_VAEK` kan give grunden `14_dage`.
  - (f) Ét læserbogmærke, én note eller ét forslag på en importperson spærrer fortrydelsen (B53, bevidst).
  - (g) Overgangene (aktivér, skjul, fortryd, vinduesluk) tager `change_set` eksklusivt uden `lock_timeout`. Låsetiden måles i Task 19.
  - (h) Afledte tabeller kontrolleres ikke efter en fortrydelse.
  - (i) TOTAL uden filter er rød med 78 fund og bruges ikke.
  - (j) `=fortolkning_afloest` skelner kun én genåbning.
- **Prisen for B52b.** »Slet helt« venter på en igangværende fortrydelse og afvises med `55P03` efter 5 sekunder. Redaktøren prøver igen.
- **Prods tal (20/12, læst):** 0 importer i `private.creation_import`, så tilføjelsen af `publiceret_at` uden efterfyldning er uden betydning. `change_event` har 21.533 rækker, `reimport_event` 5.932 og `narrative_publication_event` 4.707.
