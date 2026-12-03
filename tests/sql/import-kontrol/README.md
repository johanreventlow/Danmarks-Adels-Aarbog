# Import-kontrol: tabeldækkende før/efter-sammenligning (7b L0 Task 8)

Et uafhængigt psql-værktøj, der beviser, at en imports skriveliste (`private.creation_import_write`) er fuldstændig:
hver række, der er ændret mellem to øjebliksbilleder, står på listen med samme nettoeffekt og samme indhold, og listen
nævner intet, der ikke skete (spec `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md` §6.2).
Diffen bygges fra `pg_catalog` og hele rækkers sha og afhænger hverken af tabelklassekataloget eller af fangsttriggeren.

**Kun på kopier og testbaser — aldrig i prod.** `snapshot.sql` opretter skemaet `import_kontrol` (det står ikke i
`schema.sql`) og afviser en base, der hedder `postgres` (Supabase-prods navn).

## Filer

| Fil | Indhold |
|---|---|
| `snapshot.sql` | Øjebliksbillede `import_kontrol.snapshot(navn, tabel, pk, sha)` af alle relationer (relkind r/p) i `public`/`private`, skrivelistens grænse `import_kontrol.snapshot_graense(navn, max_write_id)` og kontroltabellen `private.creation_import` som hele rækker i `import_kontrol.snapshot_kontrolraekke(navn, tabel, pk, raekke)`. Variabel: `navn`. |
| `sammenlign.sql` | Sammenligner to snapshots med importens listerækker i vinduet. Variabler: `foer`, `efter`, `import_id`. |
| `nettoeffekt.sql` | Nettoeffekten pr. (tabel, pk) på listen (`ik_liste`), delt af `sammenlign.sql` og `indholdshash.sql` med `\ir`. |
| `hjaelpere.sql` | Fælles hjælpere i skemaet `import_kontrol` (idempotent, `CREATE OR REPLACE`), indlæst med `\ir` af `snapshot.sql`, `sammenlign.sql` og `indholdshash.sql`, så hvert script kan køre alene: `import_kontrol.kanonisk_tekst(jsonb)` og `import_kontrol.kanonisk_sha(jsonb)` (sha256 hex). Se »Kanonisering og kollation« nedenfor. |
| `indholdshash.sql` | Id-fri indholdshash af importens skriveliste (Task 9): én linje `tabel\|klasse\|nettoeffekt\|idfri_sha` pr. nøgle og `TOTAL\|<sha256>`. Variabler: `import_id`, valgfrit `vis=1`. |
| `syntetisk-hjaelpere.sql`, `syntetisk-fixture.sql`, `syntetisk-import.sql` | Den syntetiske import med de rigtige writere, delt af `test-creation-import.sql` (gruppe syntetisk, ruller tilbage) og testen her (committer). |
| `test-*.sql` | Testens egne trin (committet fixture, import, replay, en batch der ændrer/sletter rækker fra før vinduet, efterladt batch). Kun på testscriptets engangsbaser. |
| `lokal-forbindelse.sh` | Den fælles fail-closed miljøvagt, som begge testscripts sourcer før første forbindelse (se »Miljøet« nedenfor). |
| `e2e-bootstrap.sql`, `e2e-fixture.sql`, `e2e_pakke.py`, `e2e_autoriser.R` | Ende-til-ende-beviset (Task 12, `tests/sql/test-import-ende-til-ende.sh`): bootstrap (kun friske baser), fixture med positiv kilde 990041 og `antal` personposter, opdigtet afgørelsespakke/profil/preview, og udstedelse af en autorisation med runnerens egen gateway. Se »Ende-til-ende« nedenfor. |

Testen: `bash tests/sql/test-import-sammenligning.sh <præfiks> [logmappe]` fra repo-roden (CI: writer-jobbet). Den
opretter og dropper kun `<præfiks>_t`, `_a`, `_u`, `_c`, `_m`, `_r`, `_f`, `_e`, `_e1`, `_e2`, `_s`, `_ha`, `_hb`,
`_hc`, `_kr`, `_kc`, `_ki` og skriver `OK <tilfælde>` for tolv tilfælde. Hver gren køres mindst én gang: NY (alt_fundet), ÆNDRET med en
rigtig writer på en række fra før vinduet, SLETTET (testkonstruktion: importens egen række fra en tidligere batch
slettes under indstillingen), ÆNDRET uden diff (frem og tilbage), audit NY og audit ÆNDRET, nettoeffekt »ingen« lovlig
og ulovlig, samt alle indholds-, liste- og snapshotkoder (`aendret_slettet_audit`, `midlertidig_kun_paa_listen` m.fl.).
Den id-fri hash dækkes af `samme_resultat_to_baser`, `aendring_opdages`, `manglende_raekke_fejler` og
`samme_total_paa_tvaers_af_kollation` (se nedenfor).

## Operatørens fremgangsmåde på en kopi

Forudsætninger: en lokal kopi (restore af et prod-dump, derefter `ANALYZE`), en rolle der er superbruger eller har
BYPASSRLS (ellers skjuler RLS rækker; `IMPORT_SNAPSHOT_ROLLE`), og **ingen andre skrivninger** mens der måles: intet må
køre mellem `foer` og importen ud over importen selv, og intet mellem `efter` og `sammenlign.sql`
(indholdskontrollen læser de aktuelle rækker; en ændring dér giver `IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT`).

```sh
psql -X -d <kopi> -v navn=foer  -f tests/sql/import-kontrol/snapshot.sql
#   … importen: red_create_import (før eller efter snapshottet); pr. batch red_authorize_reimport (gatewayen kan
#     udstede den i en tidligere transaktion, se M5 nedenfor) og én transaktion
#     red_begin_import_batch → writere → red_finalize_import_batch → COMMIT
psql -X -d <kopi> -v navn=efter -f tests/sql/import-kontrol/snapshot.sql
psql -X -d <kopi> -v foer=foer -v efter=efter -v import_id=<uuid> -f tests/sql/import-kontrol/sammenlign.sql
```

Grøn: sidste linje `IMPORT_SAMMENLIGNING_OK: …`, exit 0. Rød: én linje pr. fund `<KODE>: <tabel> <pk> (<detalje>)`,
derefter `IMPORT_SAMMENLIGNING_FEJL: <n> fund` og exit ≠ 0 (SELECT 1/0). Begge scripts sætter selv `ON_ERROR_STOP`.
Før fundene står én linje pr. diffrække (`NY|ÆNDRET|SLETTET <tabel> <pk>`) og en opsummering
(`IMPORT_SAMMENLIGNING: vindue=(a,b] diffnoegler=… listeraekker=… listenoegler=… (ingen=…) …`).

Snapshot-vinduet er `id > grænse(foer) AND id <= grænse(efter)`. Et snapshot før importens første batch giver hele
importens kumulative nettoeffekt; et snapshot før en replay giver kun replayens egne rækker. Snapshottet afvises, mens en
committet koblet batch står `open` (`IMPORT_SNAPSHOT_AABEN_BATCH`); en igangværende import i en anden transaktion kan
værktøjet ikke se, så kør aldrig et snapshot, mens en import kører.

## Reglerne

Nettoeffekten pr. (tabel, pk) på listen, rækkerne i id-orden: første op INSERT og sidste DELETE → ingen; første op
INSERT ellers → NY; sidste op DELETE ellers → SLETTET; ellers → ÆNDRET. Diffen giver NY (kun i efter), SLETTET (kun i
før) eller ÆNDRET (forskellig sha).

| Kode | Betydning |
|---|---|
| `IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN` | Diffnøgle uden samme nettoeffekt på listen (en skrivning uden om fangsten, en fremmed session). |
| `IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN` | Listen siger NY/SLETTET, men diffen har intet; eller nettoeffekten er »ingen« uden at alle nøglens listerækker har klassen `midlertidig` og ligger i samme batch (planens designvalg 2, Ruling 23). Undtaget: `midlertidig` indsat og slettet i én batch (kvitteringerne) og ÆNDRET uden diff (en UPDATE, der endte på samme værdi). |
| `IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER` | Diffnøgle med nettoeffekt NY/ÆNDRET, hvor `private.creation_import_after_sha` af den aktuelle række ≠ `after_sha256` på nøglens seneste listerække i vinduet. Gælder alle klasser, også audit (fx en fremmed UPDATE efter finalize). |
| `IMPORT_SAMMENLIGNING_SHA_MANGLER` | Nøglens seneste listerække i vinduet har `after_sha256` NULL. |
| `IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT` | Rækken er ændret mellem `efter` og sammenligningen. |
| `IMPORT_SAMMENLIGNING_KONTROLTABEL` | `private.creation_import`, `_batch` eller `_write` (ikke med i diffen) er vokset med andet end importens egne rækker, eller en eksisterende række er ændret eller slettet. Undtaget er kun importens egen `creation_import`-række, når den præcis har gjort det, `red_finalize_import_batch` gør: status `forberedt` → `delvist skrevet` og `updated_at`. Kolonnerne læses af `import_kontrol.snapshot_kontrolraekke` (hele rækken som jsonb, gemt af `snapshot.sql`); enhver anden ændret kolonne (fx `import_key`, `source_id`, `profiles`) eller et manglende kolonnebillede er et fund (testen `kontrolraekke_aendret` prøver `import_key` og `source_id`; grenene »kolonnebillede mangler« og »egen række slettet« har ingen test). |
| `IMPORT_SAMMENLIGNING_VARIABEL_MANGLER`, `…_SNAPSHOT_MANGLER`, `…_IMPORT_UKENDT` | Kaldet er forkert. |
| `IMPORT_SNAPSHOT_NAVN_MANGLER`, `…_NAVN_FINDES`, `…_FORBUDT_BASE`, `…_ROLLE`, `…_L0_MANGLER`, `…_AABEN_BATCH` | snapshot.sql afviser. |

En nøgle er **audit**, når mindst én af dens listerækker i vinduet har klassen `audit` (fra listerækken, ikke fra
tabelklassekataloget). For audit sammenlignes kun (tabel, pk), ikke nettoeffekten; indholdet kontrolleres stadig.

### Autorisationsrækken (M5) — hvad der gælder for operatøren

`red_authorize_reimport` indsætter autorisationsrækken uden indstilling (den står ikke som INSERT på listen);
`red_begin_import_batch` logger dens forbrug som en audit-UPDATE. Valget er **eksplicit audit-nøgle**: før-snapshottet
**må tages før `red_authorize_reimport`** (anbefalet: før hele importen). Autorisationen står da i diffen som NY og på
listen som en audit-UPDATE; da nøglen er audit, matches den på (tabel, pk), og dens indhold kontrolleres mod
`after_sha256` (sat af finalize, for en replay af replay-logningen). Et før-snapshot taget **mellem en committet
autorisation og batchen** (gatewayens apply-tilstand) virker også: diffen siger da ÆNDRET, og audit-nøglen matcher på
(tabel, pk) med samme indholdskrav. Testene dækker begge rækkefølger: `vindue_kun_egne_raekker` (replayens autorisation
udstedes og forbruges efter før-snapshottet; i `alt_fundet` det samme for importens tre autorisationer) og
`aendret_slettet_audit` (autorisationen committet før før-snapshottet → grøn med ÆNDRET; en fremmed UPDATE af
autorisationen bagefter → `IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER`).

Følge for operatøren: en autorisation, der udstedes i vinduet, men **ikke** forbruges af en batch under importen (fx en
kørsel, hvis batchtransaktion rullede tilbage efter en committet autorisation), er en skrivning uden listerække og giver
`IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN` for `private.reimport_authorization`. Det er korrekt (rækken er ikke importens),
men skal forklares i kopibeviset eller undgås ved at tage et nyt før-snapshot.

## Id-fri indholdshash: »samme resultat to gange« (Task 9)

`indholdshash.sql` beviser, at samme import på to forskellige baser giver samme indhold, selvom id'erne er forskellige:

```sh
psql -X -d <base> -v import_id=<uuid> -f tests/sql/import-kontrol/indholdshash.sql            # [-v vis=1]
```

Udskrift: én linje `tabel|klasse|nettoeffekt|idfri_sha` pr. (tabel, pk) på importens skriveliste med nettoeffekt NY,
ÆNDRET eller SLETTET (samme regel som `sammenlign.sql`, over hele importen; »ingen« indgår ikke), bytevis sorteret
(dubletter bevares), derefter opsummeringen `INDHOLDSHASH: linjer=… mangler=… tabel_ukendt=… audit=… ingen=…
undtagelser=… fund=…`, `INDHOLDSHASH_OK: …` og **til sidst** `TOTAL|<sha256>` af linjerne samlet med `\n` (UTF-8,
intet efter den sidste). Klassen er tabellens klasse fra `creation_import_tabelklasse()`. **Klassen audit indgår
ikke i TOTAL** (nonce, `expires_at`, `database_identity` med basens navn); audit-nøglerne tælles kun. Med `vis=1`
skrives først den id-fri kanoniske json pr. linje (`RAEKKE|…`), så en afvigende kolonne kan findes.

Fejl (exit ≠ 0, ingen TOTAL; én linje `<KODE>: <tabel> <pk> (<detalje>)` pr. fund og `INDHOLDSHASH_FEJL: <n> fund`):
`INDHOLDSHASH_RAEKKE_MANGLER` (en NY/ÆNDRET-nøgle uden for audit, hvis række ikke findes: slettet uden om listen eller
aldrig skrevet; det er en afvigelse, som `sammenlign.sql` skal fange, så hashen nægter at blive tavst ens) og
`INDHOLDSHASH_TABEL_UKENDT` (en listerække, hvis tabel ikke er en relation i `public`/`private` med primærnøgle). Desuden
`INDHOLDSHASH_VARIABEL_MANGLER` og `INDHOLDSHASH_IMPORT_UKENDT`.

`idfri_sha` = `import_kontrol.kanonisk_sha` af den id-fri række (se »Kanonisering og kollation«), og `RAEKKE|`-linjerne
viser `import_kontrol.kanonisk_tekst`. Id-fri række = `to_jsonb(r)` uden: PK-kolonner med default; alle `uuid`-kolonner; alle FK-kolonner; `_id`-kolonnen i
hvert par fra `creation_import_polymorf()`; alle `timestamptz`-kolonner; `principal_id`, `actor_id`, `*_by`; projektion
art `cache`; og undtagelseslisten i filen (`ih_undtagelse`, af enhver type, hver med begrundelse og den kode, der beregner
værdien). Kolonnelisten beregnes fra `pg_catalog`; sessionsindstillingerne låses som i `creation_import_after_sha`.
**L1a Task 2:** FK-kolonner og polymorfe `_id`'er fjernes ikke længere, men erstattes af den refererede rækkes stabile
nøgle (se »Stabile nøgler for tilhørsforhold« nedenfor), medmindre kolonnen også rammes af aktør, `timestamptz`, `cache`
eller undtagelseslisten (fx `change_set.actor_id` → `auth.users` forbliver fjernet).

Undtagelseslisten (fundet ved at sammenligne to friske baser med `vis=1`; kun id-afledte kolonner):
`private.extraction_run.manifest` (batchens uuid), `private.source_record_occurrence.structural_fingerprint` (sha af
payloaden; person_create-payloaden rummer uuid'er; for source_evidence-rækker er fjernelsen tabsfri i dag, fordi
payloadens felter også står i hashede kolonner), `private.source_record_anchor_event.evidence`,
`private.source_persona_placement_decision.evidence`, `private.source_persona_identity.evidence`,
`private.source_persona_identity_event.evidence` (batch- og placement-uuid'er) og
`private.narrative_publication_event.before_state`/`after_state`/`before_state_sha256`/`after_state_sha256`
(publiceringstilstanden med person-, narrativ- og bindings-id'er og sha'er over den). Task 12 (Ruling 28):
`private.extraction_run.run_key` og `.input_sha256`. `private.ensure_reimport_source_evidence` skriver batchens
manifest-sha i begge (`run_key_prefix||manifest_sha256`), og manifestets sha er id-afledt: den dækker
person_create-payloadens `source_record_placement_id` (databasens uuid) og `import.id` (se
`build_import_manifest.py`'s docstring). Task 9's syntetiske import brugte samme opdigtede manifest-sha på begge baser
og så det ikke; `test-import-ende-til-ende.sh` bygger manifestet pr. base med `build_import_manifest.py`, og
`extraction_run` var den eneste afvigende linje, indtil de to kolonner kom på listen.

SLETTET: rækken findes ikke længere, så `idfri_sha` er sha af `{"_slettet":true}`; linjen siger kun, at én række i
tabellen er slettet. En NY/ÆNDRET-nøgle, hvis række mangler, er en fejl (`INDHOLDSHASH_RAEKKE_MANGLER`, se ovenfor).

**Kendte grænser — videregives til L1a:**

1. **Grafstrukturen (planens designvalg 4): lukket i L1a Task 2** for FK-kolonner og polymorfe `_id`'er (stabile
   nøgler; `byttede_tilhoersforhold_opdages`). Tilbage: uuid-kolonner uden FK (`stream_ref`, `record_ref`) fjernes
   stadig. For tabeller med et anker i nøglereglen (`person`, `private.extraction_run`) står rækkens egen nøgle i
   linjen som `_noegle` (fix-runde 1). Uden den kunne en persons egne kolonner (`levende`, `privat`, `koen`, `staged`;
   GDPR-felterne) byttes mellem to importpersoner uden ændret TOTAL, fordi personnøglen (de eksterne id'er) ikke er en
   del af personens kolonner (`egne_felter_byttet_opdages`). For andre tabeller består nøglen af kolonner, der allerede
   står i linjen; to rækker, der er id-frit ens med samme referencer, giver derfor to ens linjer (en reference til dem
   afvises som tvetydig). Id'er i tekst og `place.parent_id` er Task 3 (pkt. 7).
2. **Id-frit indhold inde i undtagne kolonner er usynligt**, fordi hele kolonnen fjernes. Konkret i dag: payloadens
   `name` (person_create gemmer det ellers kun i audit-hændelsen `reimport_event.payload` og i de undtagne sha'er
   `structural_fingerprint` og `authorized_payload_sha256`; `visning_*` er cache); `placement_basis_sha256`,
   `placement_review_sha256` og `placement_decision_sha256` (kun i `source_persona_placement_decision.evidence` og
   audit); `profile_sha256` (i `extraction_run.manifest` og identitetens `evidence`); og evidensen fra den menneskelige
   identitetsafgørelse (fx `{"basis":"human_sheet","note":…}`). **To imports, der kun adskiller sig i personernes navne,
   giver derfor i dag samme TOTAL.** Navnet bliver først synligt, når L1a gemmer det som faktum eller påstand (eller
   undtagelserne erstattes af en uuid-stripper inde i jsonb).
3. Slettede rækkers indhold og audit-rækkernes indhold indgår ikke.
4. **Undtagelsen for `private.extraction_run.run_key`/`input_sha256` (Task 12, Ruling 28) er for bred til L1.** Den
   fjerner hele kolonnen, men kun L0's klasser (`ensure_reimport_source_evidence`: `run_key_prefix||manifest-sha`) er
   id-afledte i dag. Otte funktioner skriver tabellen: `migrate_legacy_narrative_record`, `clause_write_prepare`,
   `write_publication_persona` og `write_record_persona` har samme manifest-sha-form; `write_interpretation_proposal`
   (`runner_manifest_sha256`), `write_header_evidence` (kalderens `run_key`/`input_sha256`) og `write_relation_persona`
   (profilnavnet i `run_key`) skriver id-frit indhold. **Når L1 fører disse klasser gennem en import, skal undtagelsen
   indsnævres (fx kun fjerne værdien, når den er batchens manifest-sha, eventuelt med præfiks) eller erstattes;
   ellers kan to imports med forskelligt indhold give samme TOTAL.**
5. **Navnet er ikke bevist synligt (Codex HØJ2).** Task 9's brief krævede, at en ændret værdi, »fx et navn«, ændrer
   TOTAL; testen `aendring_opdages` beviser det med `koen`, ikke med navnet, og et navn, der kun står i
   audit-payloaden eller i undtagne kolonner (grænse 2), giver samme TOTAL. **Bindende for L1a:** strukturtjekket
   (planens designvalg 4) skal også gøre navne og fakta synlige i TOTAL, og en negativtest, hvor kun navnet er ændret,
   skal give forskellig TOTAL.
6. **Ulogget kolonneændring på en række med en lovlig listerække (Codex HØJ3 = Fable I2).** `snapshot.sql` gemmer
   kun rækkens sha, og `sammenlign.sql` godkender en ÆNDRET/NY-nøgle, når nøglen står på listen, og den aktuelle række
   passer til `after_sha256` (som finalize selv beregner af den aktuelle række, og som udelader cache-kolonner).
   Hvilke kolonner der ændrede sig, sammenlignes ikke med listerækkens `kolonner`. En ulogget ændring (fx en
   cache-kolonne, eller en kolonne ved siden af en logget projektion, skrevet uden om fangsten eller af en anden
   session) på en række, der også har en lovlig listerække, er derfor usynlig. L0 har ingen writer, der rører
   fremmede rækker. **Bindende for L1a, før den første writer rører en fremmed række:** snapshottet skal gemme rækken
   kolonnevis (sha pr. kolonne eller helrækkebillede, også cache), og sammenligningen skal kræve, at de ændrede
   kolonner for hver ÆNDRET-nøgle er en delmængde af listens `kolonner` i vinduet (ny kode, fx
   `IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN`), med en negativtest: en fremmed session ændrer kun en cache-kolonne
   på en importeret eller logget person mellem finalize og efter-snapshottet.
7. **Kolonnereglerne i den id-fri hash (Fable I3):** FK-reglen fjerner også indholdsbærende tekstkolonner, målt på
   en frisk base: `private.interpretation.predicate`, `private.interpretation.interpretation_kind` og
   `private.interpretation_promotion.rule_key` (to imports med forskellige prædikater giver i dag samme TOTAL;
   fortolkninger er L1a's stof). Narrativtekst kan rumme id'er: `[[person:<id>|…]]` i `narrative.tekst` hashes med
   id'et, så et importnarrativ, der linker til en importperson, giver forskellig TOTAL på kopi og prod (falsk rød).
   `place.parent_id` (bigint-id uden FK) slipper igennem reglerne og hashes med id'et, og `decided_by_name` hashes,
   så kopi og prod skal køres af samme redaktør. L1a retter reglerne, før fortolkninger, steder og links går gennem en import.

Testene: `samme_resultat_to_baser` bygger to friske baser (`_ha`, `_hb`; ikke kloner, så også fixturens uuid'er er
forskellige), rykker i `_hb` alle sekvenser i `public`/`private` 1000 frem før importen og kræver ens TOTAL, en
deterministisk hash, linjeantal = en uafhængig optælling og disjunkte bigint-nøgler. `aendring_opdages` sætter i `_hc`
én importpersons `koen` i en fjerde batch (`test-import.sql -v aendring=1`) og kræver en anden TOTAL med præcis én
afvigende person-linje; to opdigtede listerækker dækker derefter grenene ÆNDRET og SLETTET (`{"_slettet":true}`),
som den syntetiske import ikke giver. `manglende_raekke_fejler` sletter importens `text_mention` uden om listen og
kræver `INDHOLDSHASH_RAEKKE_MANGLER`, exit ≠ 0 og ingen TOTAL; en opdigtet listerække i en ukendt tabel giver desuden
`INDHOLDSHASH_TABEL_UKENDT`. (Indtil L1a Task 2 slettede tilfældet person 2's `person_external_id`; den er nu
personens nøgleanker, så sletningen gav også seks `INDHOLDSHASH_NOEGLE_TVETYDIG`.) Alle grønne kørsler kræver
`mangler=0 tabel_ukendt=0 … fund=0` og TOTAL som sidste linje.

### Stabile nøgler for tilhørsforhold (L1a Task 2)

Den id-fri række viser, hvem en oplysning hører til, uden id'er: hver FK-kolonne og hver polymorf `_id`
(`creation_import_polymorf()`) står med den refererede rækkes **stabile nøgle** (`import_kontrol.stabil_noegle(tabel,
pk)` i `hjaelpere.sql`; NULL forbliver NULL). Nøglen er `kanonisk_sha` af `{"_tabel": …, <komponent>: værdi, …}` efter
tabellens **nøgleregel** (`import_kontrol.noegleregler()`, én række pr. tabel med begrundelse; `noegleregel(tabel)`
giver komponenterne):

- **naturlig:** kolonnerne i en UNIQUE-constraint/-indeks eller PK uden egne id-/uuid-kolonner, fx
  `private.source_record(source_id, record_key)`, `private.source_persona(source_id, persona_key)`,
  `private.source_record_occurrence(rendition_id, extraction_run_id, occurrence_key)`, versionerede hændelser
  `(…_id, version)`; referencer i nøglen erstattes rekursivt;
- **sortering:** en fuldt id-fri sorteringsnøgle, hvor der ikke er en naturlig nøgle, fx `private.source_observation`
  (forekomst, forælder, klausulsæt, `clause_ordinal`, art, side, tegnspænd, tekst), `private.source_mention`,
  `narrative` (subjekt, kilde, side; ikke teksten, som kan rumme id'er), `source` (slags, titel, udgave, år,
  import_key) og `change_set` (operation, subjekt). Et **anker** `<tabel.kolonne` bruges, hvor rækken ikke har id-frie
  egne kolonner, der skiller: `person` kendes på sine `person_external_id`'er, `private.extraction_run` på de
  kildeposter og personaer, kørslen skabte (dens `run_key`/`input_sha256` er id-afledte i L0);
- **ingen:** audit-tabeller uden stabil nøgle (`change_event`, `reimport_authorization`, `reimport_batch`,
  `reimport_event`); en reference til dem giver en fejl.

Der bruges aldrig ordinal efter indsættelsesorden eller uuid. Fejl (fund på linjens række, ingen TOTAL):
`INDHOLDSHASH_NOEGLEREGEL_MANGLER` (tabellen har ingen regel eller art ingen; ukendt polymorf type),
`INDHOLDSHASH_NOEGLE_TVETYDIG` (en anden række i **hele** tabellen, ikke kun importens, har samme nøgle; referencer
sammenlignes på id, fordi deres egne nøgler er afprøvet entydige), `INDHOLDSHASH_NOEGLE_CYKLUS`,
`INDHOLDSHASH_REFERENCE_MANGLER` og `INDHOLDSHASH_NOEGLEREGEL_UGYLDIG` (reglerne prøves selv: kolonnen skal findes og
stå i den id-fri række eller være en reference; et anker skal være en fremmednøgle til tabellen, og ankertabellens
regel må ikke pege tilbage). Nøglerne caches pr. kørsel i `pg_temp.import_kontrol_noegle` og beregnes kun for rækker,
der refereres, og for rækker i anker-tabeller (opsummeringens `noegler=`). Cachen ugyldiggøres ikke: ændres data i
samme transaktion efter første kald af `stabil_noegle`, er de cachede nøgler forældede.

**Rækkens egen nøgle (`_noegle`, fix-runde 1):** har tabellens regel et anker (`person`, `private.extraction_run`),
står rækkens egen stabile nøgle i linjen, så rækkens egne kolonner er bundet til dens identitet. **Konsekvens
(accepteret, fail-closed):** en NY- eller ÆNDRET-linje for en person uden eksterne id'er kræver, at personen er den
eneste sådanne i basen. En import, der fx ændrer `koen` på en eksisterende person uden eksterne id'er, giver derfor
`INDHOLDSHASH_NOEGLE_TVETYDIG` (før var den grøn, men en ændring på to sådanne personer kunne ikke skilles ad).

Tilfældene: `byttede_tilhoersforhold_opdages` (klon af `_hb`, hvor de to importpersoners identitetsreferencer er
byttet: TOTAL afviger, kun identitetslinjerne), `byttet_gennem_sorteringsnoegle` (de to persona-placeringers
`basis_observation_id` byttet; målet har sorteringsnøgle: kun placeringslinjerne afviger), `egne_felter_byttet_opdages`
(`levende` på hver sin importperson i to kloner: forskellig TOTAL, kun person-linjerne), `flere_observationer_samme_element`
(to klausulobservationer under samme element, ens bortset fra klausulsættet, og en omtale på hver: to nøgler, fire
forskellige nye linjer) og `ens_eksisterende_rækker_tvetydige` (en eksisterende person uden eksterne id'er ved siden af
fixturens linkperson: `INDHOLDSHASH_NOEGLE_TVETYDIG` for importens `text_mention`). De opdigtede ændringer står i
`test-noegler.sql`. TOTAL for den syntetiske import ændrede sig fra `77ffdef7…` til `38529688…` (referencerne) og i
fix-runde 1 til `04c53bd7…` (`_noegle` på person- og kørselslinjerne).

**Kendte rester:** `change_set`s nøgle (operation, subjekt) bliver tvetydig, hvis en import laver to ændringssæt med
samme operation på samme subjekt; en `extraction_run`, der ikke skabte kildeposter eller personaer, er kun entydig,
hvis ingen anden kørsel på kilden med samme versioner heller gjorde; en person uden eksterne id'er er kun entydig, hvis
den er den eneste i basen; og et narrativ kun, hvis subjektet ikke har to narrativer fra samme kilde og side. Alle
giver `INDHOLDSHASH_NOEGLE_TVETYDIG` (fail-closed), ikke en forkert TOTAL; L1-klasser, der rammer dem, skal skærpe
reglen.

## Kanonisering og kollation (L1a Task 1)

`import_kontrol.kanonisk_tekst(jsonb)` skriver json uden mellemrum med objektets nøgler sorteret
`ORDER BY nøgle COLLATE "C"` (bytevis), arrays i deres egen rækkefølge og skalarer som `jsonb::text`;
`import_kontrol.kanonisk_sha(jsonb)` er sha256 (hex) af teksten som UTF-8. Formatet er skemaets
`private.reimport_canonical_json_text`, men den sorterer nøglerne med basens standardkollation (`ORDER BY 1`), så samme
indhold kan give forskellig tekst under C og ICU (prod) eller glibc (CI) (fx `"B"`/`"a"`, `"_x"`/`"1x"`). Skemaets
funktion ændres ikke (gemte hashes afhænger af den); på en C-base giver de to samme tekst.

Reglen i værktøjet: alt, der kanoniserer json til en sammenligning **på tværs af baser**, bruger `kanonisk_sha`
(`indholdshash.sql`: `idfri_sha`, og dermed TOTAL; `RAEKKE|` med `kanonisk_tekst`). Sammenligninger **inden for samme
base** beholder deres formel: rækkens sha i `snapshot.sql` og `sammenlign.sql`'s `ik_raekke_sha` er
`sha256(jsonb::text)` (jsonb's tekstform ordner nøgler efter længde og bytes, uafhængigt af kollation), og
indholdskontrollen mod `after_sha256` bruger `private.creation_import_after_sha` som finalize. Fixturernes
`profile_sha256` bliver ved `private.reimport_canonical_json_sha256`, fordi skemaets CHECK kræver netop den.

`hjaelpere.sql` kører inde i scriptets transaktion: i `sammenlign.sql` og `indholdshash.sql` rulles den tilbage (de
skriver intet), i `snapshot.sql` committes den med snapshottet. Rollen skal derfor kunne oprette skemaet og funktionerne
(superbruger på kopien, som snapshottet i forvejen kræver).

Testen `samme_total_paa_tvaers_af_kollation` bygger `_kc` (`createdb --locale=C -T template0`) og `_ki`
(`createdb --locale-provider=icu --icu-locale=en-US -T template0`) med samme fixture, hvor profilens
`rendition_metadata` er det opdigtede `{"B":1,"a":2,"_x":3,"1x":4}` (`test-fixture.sql -v rendition_metadata=…`); importen
skriver det i `private.source_rendition.metadata`, som ikke er undtaget. Den kræver, at skemaets
`reimport_canonical_json_text` ordner nøglerne forskelligt på de to baser (ellers kunne testen ikke blive rød), at
`source_rendition` står i hashen, at TOTAL afviger fra `_ha`'s (metadataen er synlig), og at TOTAL er ens på `_kc` og
`_ki`. Med skemaets funktion afveg præcis `source_rendition`-linjen. De øvrige tilfældes TOTAL er uændrede (deres
nøgler ordnes ens i C og ICU).

## I4: tid ved realistisk batchstørrelse

Målingen tages på en prod-kopi (ikke i CI): restore af et prod-dump til en lokal base med et andet navn end `postgres`,
`ANALYZE`, derefter:

1. `time psql -X -d <kopi> -v navn=foer -c '\timing on' -f tests/sql/import-kontrol/snapshot.sql` — `\timing` giver tiden
   pr. relation, `time` den samlede; `IMPORT_SNAPSHOT_OK: … relationer=… raekker=…` giver omfanget.
2. Importens batch (L1a/L1b's faktiske størrelse: de 73 personer med fakta, familier og medlemskaber) i én transaktion
   med `\timing on`: notér tiden for writerne og for `red_finalize_import_batch` hver for sig (finalize kalder
   `creation_import_after_sha` pr. listerække), og batchstørrelsen fra finalize's `skriveliste` og
   `select count(*) from private.creation_import_write where batch_id=…`.
3. Snapshot `efter` og `sammenlign.sql` med `time` og `\timing on` som i trin 1.

Både batchen og finalize skal ligge klart under prods `statement_timeout` på 2 min. Ligger de for tæt på, er det en
planændring (fx flere batches), ikke en timeout-justering. Tal og batchstørrelse noteres i Task 13's kopibevis.

Trin 1-3 kan også køres samlet med ende-til-ende-scriptets kopi-tilstand (nedenfor), som måler tiderne selv.

## Ende-til-ende (Task 12)

`bash tests/sql/test-import-ende-til-ende.sh <præfiks> [logmappe]` fra repo-roden (CI: writer-jobbet) kører hele kæden
med de rigtige værktøjer og writere: opdigtet afgørelsespakke (`e2e_pakke.py`) → `build_import_manifest.py` →
`apply_reimport.R --apply` (importstien: `red_begin_import_batch`, `set_element` før hvert writerkald,
`red_finalize_import_batch`) → snapshot/`sammenlign.sql` grøn → `indholdshash.sql` med samme TOTAL på to friske baser →
replay. Den opretter og dropper kun `<præfiks>_a`, `_b` og `_k` og skriver `OK <trin>` og `TID …`-linjer:
`pakke_uafhaengig_af_basen`, `manifest_pr_base` (manifestets sha er forskellig for A og B, så Ruling 28 prøves),
`dry_run_ruller_tilbage`, `skrivning_groen_a`/`_b`, `samme_total_to_baser` (B's sekvenser rykket 1000 frem),
`replay_already_applied`, `element_id_uden_navne` (M4) og `kopi_tilstand`.

**Autorisation og replay.** `apply_reimport.R --apply` kræver `--authorization <fil med {"id": …}>` (den eksisterende
CLI). `e2e_autoriser.R` udsteder den med runnerens egen gateway i dry-run-politikken (`authorize` →
`red_authorize_reimport` med `reimport_authorized_payloads_json`) og committer, så den autoriserede payload kun har én
implementering. Hver kørsel (første apply og replay) får sin egen autorisation, fordi `red_begin_reimport` forbruger
den, også ved replay. Replayen giver `already_applied`, præcis én ny listerække (audit, `element_id='replay'`,
autorisationen) og ingen forretningsrækker; vinduet før/efter replay ser kun autorisationen (NY), og før første kørsel
→ efter replay er også grøn.

**Miljøet.** Præfikset og `E2E_KOPI_BASE` skal være rene basenavne (`^[a-z][a-z0-9_]*$`), ellers
`IMPORT_E2E_NAVN_UGYLDIG` før enhver forbindelse (Ruling 29: en værdi med `=` eller mellemrum ville blive læst som en
forbindelsesstreng); `test-import-sammenligning.sh`'s præfiks tjekkes på samme måde (`IMPORT_SAMMENLIGNING_NAVN_UGYLDIG`).
Begge testscripts (`test-import-sammenligning.sh` og `test-import-ende-til-ende.sh`) sourcer den fælles fail-closed
vagt `lokal-forbindelse.sh` før første `psql`/`createdb`/`dropdb`/`Rscript`: `PGSERVICE`, `PGSERVICEFILE` og
`PGHOSTADDR` afvises (de kan føre libpq uden om `PGHOST`), `PGOPTIONS` og `PGDATABASE` fjernes, og `PGHOST` skal være
tom, én socket-mappe (absolut sti, intet komma) eller `localhost`/`127.0.0.1` (CI's TCP); alt andet giver
`IMPORT_MILJOE_IKKE_LOKAL` uden forbindelsesforsøg. Efter forbindelsen kræves unix-socket på serversiden
(`inet_server_addr()` NULL), når `PGHOST` er tom eller en sti; kopi-tilstanden kræver unix-socket. E2e-trinnet
`miljoe_valideres` prøver afvisningen i begge scripts. **Kendt, accepteret rest:** over `localhost`/`127.0.0.1` kan en
loopback-tunnel eller proxy til en fjern server ikke skelnes fra en lokal server. Scriptene køres kun af udviklere
lokalt (unix-socket) og i CI (TCP til jobbets egen PostgreSQL-service).
`test-import-ende-til-ende.sh` sætter desuden `PGHOST`/`PGPORT`/`PGUSER` eksplicit, fjerner `DAA_REIMPORT_ACTOR_ID`, og
R startes med `--no-environ` (ingen `~/.Renviron`). På de friske baser er `DAA_REIMPORT_ACTOR_ID` ikke sat, så
runnerens `resolve_import_actor` (den ene redaktør, ellers `REIMPORT_ACTOR_TVETYDIG`) prøves. Begge scripts dropper
med `dropdb --if-exists` en eksisterende base med et af deres egne navne uden at spørge; vælg et præfiks, ingen anden
base bruger.

**Kopi-tilstanden (I4, Task 13).** Med `E2E_KOPI_BASE=<base>` køres kæden mod en eksisterende lokal base, fx en
restoret prod-kopi (`ANALYZE` først):

```sh
E2E_KOPI_BASE=<kopi> E2E_ANTAL=<n> [E2E_AKTOER=<redaktørens uuid>] bash tests/sql/test-import-ende-til-ende.sh kopi [logmappe]
```

- Kun unix-socket: `PGHOST` tom eller en socket-mappe, og `inet_server_addr()` skal være NULL. Ellers stopper scriptet.
- Basen **oprettes og droppes aldrig**; intet andet end fixturen og importen skrives. Bootstrap (`e2e-bootstrap.sql`,
  kontrakt v2) køres ikke: kopien har prods skema.
- `e2e-fixture.sql` lægger kilde 990041, skriverprofilen `l0e2e-profil`, slægt -990041, `E2E_ANTAL` personposter med
  hver én accepteret placering og importen `testslaegt-e2e-import`. Findes kilden eller importen, stopper fixturen med
  `E2E_FIXTURE_FINDES`: én kørsel pr. restore.
- Aktøren er `E2E_AKTOER` eller, hvis den ikke er sat, kopiens ene redaktør (flere giver en fejl, der beder om
  `E2E_AKTOER`). Den gives eksplicit til runneren som `DAA_REIMPORT_ACTOR_ID`.
- Trinene er de samme som på de friske baser, minus B (trin 6-7): snapshot før → apply → snapshot efter →
  sammenlign → indholdshash (TOTAL udskrives) → replay → M4.
- Tiderne: `TID <base> snapshot …`, `TID <base> apply … (Rscript, hele kørslen)` (vægur incl. R-opstart og COMMIT; den
  øvre grænse), `TID <base> batchtransaktion …` med tre tal målt i basen med `clock_timestamp()`: `writere` (første til
  sidste listerække i batchen: `red_begin_import_batch` → finalize's logning af batchrækken), `finalize-hale` (sidste
  listerække → `creation_import.updated_at`: finalize's `after_sha256` pr. listerække og importens status) og
  `i alt begin → finalize` (uden COMMIT); desuden `TID <base> sammenlign …` og `TID <base> indholdshash`. Scriptet
  fejler, hvis `i alt` er 120 s eller mere (prods `statement_timeout`). `finalize-hale` kan kun måles i importens første
  batch (`updated_at` sættes ved `forberedt` → `delvist skrevet`), og det er den, scriptet skriver.
- Slutlinjen er `IMPORT_E2E_KOPI_OK: <base> bevaret`.

Selvtesten `kopi_tilstand` kører kopi-tilstanden mod `<præfiks>_k` (en frisk base, scriptet selv har bygget) og
kræver exit 0, at basen findes bagefter, og at en anden kørsel mod samme base afvises med `E2E_FIXTURE_FINDES`. Den
kører kun ved unix-socket; i CI (TCP til localhost) skriver scriptet `KOPI_TILSTAND_IKKE_PROEVET` i stedet.
