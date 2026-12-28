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
| `snapshot.sql` | Øjebliksbillede `import_kontrol.snapshot(navn, tabel, pk, sha, kolonner)` af alle relationer (relkind r/p) i `public`/`private` (`kolonner`, L1a Task 4: `{kolonnenavn: kanonisk_sha(værdien)}` for hver kolonne, også cache og NULL), skrivelistens grænse `import_kontrol.snapshot_graense(navn, max_write_id)` og kontroltabellen `private.creation_import` som hele rækker i `import_kontrol.snapshot_kontrolraekke(navn, tabel, pk, raekke)`. Variabel: `navn`. |
| `sammenlign.sql` | Sammenligner to snapshots med importens listerækker i vinduet, også kolonnevis for ÆNDRET-nøgler (L1a Task 4). Variabler: `foer`, `efter`, `import_id`. |
| `uberoert.sql` | »Reventlow uberørt« (L1a Task 4, spec §10.3): den opregnede liste over eksisterende rækker uden for importen, der er ændret mellem to snapshots; fejler ved enhver, der ikke er tilladt. Variabler: `foer`, `efter`, `import_id`, valgfrit `tillad=<fil>`. Se »Reventlow uberørt« nedenfor. |
| `nettoeffekt.sql` | Nettoeffekten pr. (tabel, pk) på listen (`ik_liste`), delt af `sammenlign.sql` og `indholdshash.sql` med `\ir`. |
| `hjaelpere.sql` | Fælles hjælpere i skemaet `import_kontrol` (idempotent, `CREATE OR REPLACE`), indlæst med `\ir` af `snapshot.sql`, `sammenlign.sql`, `indholdshash.sql` og `uberoert.sql`, så hvert script kan køre alene: `import_kontrol.kanonisk_tekst(jsonb)` og `import_kontrol.kanonisk_sha(jsonb)` (sha256 hex). Se »Kanonisering og kollation« nedenfor. |
| `indholdshash.sql` | Id-fri indholdshash af importens skriveliste (Task 9): én linje `tabel\|klasse\|nettoeffekt\|idfri_sha` pr. nøgle og `TOTAL\|<sha256>`. Variabler: `import_id`, valgfrit `vis=1`. |
| `tilstand.sql`, `skelet.sql`, `audit.sql`, `rundtur.sql` | 7b L1b Task 18: id-fri tilstands-sha uden for skelet og audit, skeletklassen og auditklassen mellem to snapshots, og den syntetiske rundtur S0..S6 (`tests/sql/test-import-rundtur.sh`). `indholdshash.sql` får `-v klasse=<klasse>` (TOTAL kun over klassen slettes mellem to kørsler). Se »Tilstand, skelet, audit og rundturen (L1b Task 18)« nedenfor. |
| `syntetisk-hjaelpere.sql`, `syntetisk-fixture.sql`, `syntetisk-import.sql` | Den syntetiske import med de rigtige writere, delt af `test-creation-import.sql` (gruppe syntetisk, ruller tilbage) og testen her (committer). |
| `struktur-hjaelpere.sql`, `struktur-fixture.sql`, `struktur-import.sql`, `struktur-byttet.sql` | L1a Task 5: `structure_create` med den rigtige writer. Hjælperne (fixture med sekvens-id'er, payload, batch) deles af `tests/sql/test-import-evidens.sql` (gruppe struktur, ruller tilbage) og testen her (committer; se »structure_create med den rigtige writer« nedenfor). |
| `persona-hjaelpere.sql`, `persona-fixture.sql`, `persona-import.sql`, `persona-byttet.sql` | L1a Task 6: S1 (`source_evidence`) og S2b (`record_persona_create`) med de rigtige writere. Hjælperne deles af `tests/sql/test-import-evidens.sql` (gruppe persona, ruller tilbage) og testen her (committer; se »record_persona_create med den rigtige writer« nedenfor). |
| `placering-hjaelpere.sql`, `placering-fixture.sql`, `placering-import.sql`, `placering-evidens.sql` | L1a Task 7: S0, S1 og S4 (`header_evidence`, `record_placement`) med de rigtige writere og en fremmed slægt med placeringer på samme kilde. Hjælperne deles af `tests/sql/test-import-evidens.sql` (gruppe placering, ruller tilbage) og testen her (committer; se »header_evidence og record_placement med de rigtige writere« nedenfor). |
| `test-*.sql` | Testens egne trin (committet fixture, import, replay, en batch der ændrer/sletter rækker fra før vinduet, efterladt batch). Kun på testscriptets engangsbaser. |
| `test-snapshot-statistik.sh` | `bash tests/sql/import-kontrol/test-snapshot-statistik.sh` bruger en lokal engangsbase og kræver, at planner-statistikken kender det nye snapshotnavn uden autoanalyze. Køres også i CI. |
| `lokal-forbindelse.sh` | Den fælles fail-closed miljøvagt, som testscriptene sourcer før første forbindelse (se »Miljøet« nedenfor). |
| `e2e-bootstrap.sql`, `e2e-fixture.sql`, `e2e_pakke.py`, `e2e_autoriser.R` | Ende-til-ende-beviset (Task 12, `tests/sql/test-import-ende-til-ende.sh`): bootstrap (kun friske baser), fixture med positiv kilde 990041 og `antal` personposter, opdigtet afgørelsespakke/profil/preview, og udstedelse af en autorisation med runnerens egen gateway. Se »Ende-til-ende« nedenfor. |
| `tillaeg-opsaet.sql`, `tillaeg-genaabn.sql` | 7b L1b, tillægstrinnet (`tests/sql/test-import-tillaeg.py`, CI: jobbet interpretation-proposal-db): committet fixture med to opdigtede importer, som L1a efterlader dem, og fortryd + genåbn med de rigtige writere. |
| `tillaeg_to_sessioner.py`, `tillaeg-to-sessioner-opsaet.sql`, `tillaeg-to-sessioner-laase.sql`, `tillaeg-to-sessioner-stop.sql` | #883 opgave 11b (`tests/sql/test-tillaeg-to-sessioner.sh`): importprogrammet og en redaktør på samme tid, begge som `authenticated`, og hver lås i `red_tillaeg_laas` for sig. En ny lås i funktionen skal have en linje i `TABELLER`, `RAEKKER` eller `ADVISORY` i driveren og en række i `…-laase.sql`. Standsepunkterne ligger i skemaet `daa_teststop` og må kun findes i testbaserne; scriptet fejler, hvis navnet står i en fil til den rigtige base. |

Testen: `bash tests/sql/test-import-sammenligning.sh <præfiks> [logmappe]` fra repo-roden (CI: writer-jobbet). Den
opretter og dropper kun `<præfiks>_t`, `_a`, `_u`, `_c`, `_m`, `_r`, `_f`, `_e`, `_e1`, `_e2`, `_s`, `_ha`, `_hb`,
`_hc`, `_kr`, `_kc`, `_ki` og skriver `OK <tilfælde>` for tolv tilfælde. Hver gren køres mindst én gang: NY (alt_fundet), ÆNDRET med en
rigtig writer på en række fra før vinduet, SLETTET (testkonstruktion: importens egen række fra en tidligere batch
slettes under indstillingen), ÆNDRET uden diff (frem og tilbage), audit NY og audit ÆNDRET, nettoeffekt »ingen« lovlig
og ulovlig, samt alle indholds-, liste- og snapshotkoder (`aendret_slettet_audit`, `midlertidig_kun_paa_listen` m.fl.).
Den id-fri hash dækkes af `samme_resultat_to_baser`, `aendring_opdages`, `manglende_raekke_fejler` og
`samme_total_paa_tvaers_af_kollation` (se nedenfor). (Tallene her er L0's; scriptets hoved har den aktuelle liste over
baser og tilfælde.) L1a Task 4 tilføjer klonerne `_ec` (af `_e`) og `_ub` (af `_a`) og tilfældene
`fremmed_cache_aendring_opdages`, `uberoert_nul_i_l1a`, `uberoert_cache_afvist_uden_tilladelse` og
`uberoert_tilladelsesliste` (se »Kolonnediffen« og »Reventlow uberørt« nedenfor).

## Operatørens fremgangsmåde på en kopi

Forudsætninger: en lokal kopi (restore af et prod-dump, derefter `ANALYZE`), en rolle der er superbruger eller har
BYPASSRLS (ellers skjuler RLS rækker; `IMPORT_SNAPSHOT_ROLLE`), og **ingen andre skrivninger** mens der måles: intet må
køre mellem `foer` og importen ud over importen selv, og intet mellem `efter` og `sammenlign.sql`
(indholdskontrollen læser de aktuelle rækker; en ændring dér giver `IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT`).
Det er en del af kontrakten for begge værktøjer (fix-bølgen, A3): en anden sessions ændring af en eksisterende række,
som den selv ruller tilbage inden `efter`, efterlader samme sha og ingen listerække og kan ikke ses af noget værktøj.

**Ét krav om rækkefølgen for begge værktøjer (fix-bølgen, B5; Ruling 10): `foer` tages før importens første
autorisation** (`red_authorize_reimport`), helst før hele importen. Tages `foer` senere, er en committet autorisation
en eksisterende række, som importen ikke har oprettet; `uberoert.sql` afviser den (`IMPORT_UBEROERT_AFVIGER`,
fail-closed), og snapshottet skal tages om. Se »Autorisationsrækken (M5)« nedenfor.

```sh
psql -X -d <kopi> -v navn=foer  -f tests/sql/import-kontrol/snapshot.sql
#   … importen: red_create_import (før eller efter snapshottet); pr. batch red_authorize_reimport (EFTER foer) og én
#     transaktion red_begin_import_batch → writere → red_finalize_import_batch → COMMIT
psql -X -d <kopi> -v navn=efter -f tests/sql/import-kontrol/snapshot.sql
psql -X -d <kopi> -v foer=foer -v efter=efter -v import_id=<uuid> -f tests/sql/import-kontrol/sammenlign.sql
psql -X -d <kopi> -v foer=foer -v efter=efter -v import_id=<uuid> -f tests/sql/import-kontrol/uberoert.sql
#   (L1b: … -v tillad=<tilladelsesfil> -f tests/sql/import-kontrol/uberoert.sql)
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
| `IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN` | (L1a Task 4) ÆNDRET-diffnøgle på listen, hvis ændrede kolonner ikke alle står i foreningen af listens `kolonner` for nøglen i vinduet. Detaljen: `kolonner {<overskydende>} ikke på listen {<listens>}`. Cache-kolonner er ikke undtaget. Et manglende kolonnebillede (snapshot taget med en ældre `snapshot.sql`) er også et fund. Se »Kolonnediffen« nedenfor. |
| `IMPORT_SAMMENLIGNING_KONTROLTABEL` | `private.creation_import`, `_batch` eller `_write` (ikke med i diffen) er vokset med andet end importens egne rækker, eller en eksisterende række er ændret eller slettet. Undtaget er kun importens egen `creation_import`-række, når den præcis har gjort det, `red_finalize_import_batch` gør: status `forberedt` → `delvist skrevet` og `updated_at`. Kolonnerne læses af `import_kontrol.snapshot_kontrolraekke` (hele rækken som jsonb, gemt af `snapshot.sql`); enhver anden ændret kolonne (fx `import_key`, `source_id`, `profiles`) eller et manglende kolonnebillede er et fund (testen `kontrolraekke_aendret` prøver `import_key` og `source_id`; grenene »kolonnebillede mangler« og »egen række slettet« har ingen test). |
| `IMPORT_SAMMENLIGNING_VARIABEL_MANGLER`, `…_SNAPSHOT_MANGLER`, `…_IMPORT_UKENDT` | Kaldet er forkert. |
| `IMPORT_SNAPSHOT_NAVN_MANGLER`, `…_NAVN_FINDES`, `…_FORBUDT_BASE`, `…_ROLLE`, `…_L0_MANGLER`, `…_AABEN_BATCH` | snapshot.sql afviser. |

En nøgle er **audit**, når mindst én af dens listerækker i vinduet har klassen `audit` (fra listerækken, ikke fra
tabelklassekataloget). For audit sammenlignes kun (tabel, pk), ikke nettoeffekten; indholdet kontrolleres stadig.

### Autorisationsrækken (M5) — hvad der gælder for operatøren

`red_authorize_reimport` indsætter autorisationsrækken uden indstilling (den står ikke som INSERT på listen);
`red_begin_import_batch` logger dens forbrug som en audit-UPDATE. Valget er **eksplicit audit-nøgle**, og kravet er
**ét for begge værktøjer: før-snapshottet tages før importens første `red_authorize_reimport`** (anbefalet: før hele
importen; fix-bølgen B5, Ruling 10). Autorisationen står da i diffen som NY og på listen som en audit-UPDATE; da nøglen
er audit, matches den på (tabel, pk), og dens indhold kontrolleres mod `after_sha256` (sat af finalize, for en replay af
replay-logningen). `vindue_kun_egne_raekker` (replayens autorisation udstedes og forbruges efter før-snapshottet; i
`alt_fundet` det samme for importens tre autorisationer) og e2e'en (`foer` før autorisationen, `UBEROERT_OK 0`) følger
kravet.

Et før-snapshot taget **mellem en committet autorisation og batchen** (gatewayens apply-tilstand) er **ikke en gyldig
rækkefølge**, selvom `sammenlign.sql` er grøn dér (diffen siger ÆNDRET, og audit-nøglen matcher på (tabel, pk) med samme
indholdskrav; `aendret_slettet_audit` prøver netop sammenligningen i den tilstand, også med en fremmed UPDATE af
autorisationen bagefter → `IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER`): `uberoert.sql` afviser autorisationen som en fremmed
række (`IMPORT_UBEROERT_AFVIGER`, element `∅`). Tag `foer` om før autorisationen.

Følge for operatøren: en autorisation, der udstedes i vinduet, men **ikke** forbruges af en batch under importen (fx en
kørsel, hvis batchtransaktion rullede tilbage efter en committet autorisation), er en skrivning uden listerække og giver
`IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN` for `private.reimport_authorization`. Det er korrekt (rækken er ikke importens),
men skal forklares i kopibeviset eller undgås ved at tage et nyt før-snapshot.

### Kolonnediffen (L1a Task 4)

`snapshot.sql` gemmer pr. række også `kolonner` = `{kolonnenavn: import_kontrol.kanonisk_sha(værdien)}` for hver
kolonne i `to_jsonb(r)`, også cache-kolonner og NULL (sha af json `null`). Skalarer regnes direkte som
`sha256(jsonb::text)`, hvilket er det samme som `kanonisk_sha` (dens tekst for en skalar er `jsonb::text`); objekter og
arrays går gennem `kanonisk_sha`. Kolonnen tilføjes med `ADD COLUMN IF NOT EXISTS`, så en base med ældre snapshots
virker; deres `kolonner` er NULL.

`sammenlign.sql` kræver for hver ÆNDRET-diffnøgle, der står på listen, at mængden af ændrede kolonner (nøgler, hvor
`foer.kolonner` og `efter.kolonner` afviger) er ⊆ foreningen af `kolonner` på importens listerækker for nøglen i
vinduet; ellers `IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN`. Valg:

- **Cache er ikke undtaget.** `after_sha256` udelader cache-kolonner, så en fremmed ændring af fx `visning_navn` på en
  logget række var usynlig; nu er den et fund (`fremmed_cache_aendring_opdages`).
- **En INSERT eller DELETE på nøglen i vinduet dækker hele rækken** (DELETE … INSERT giver nettoeffekt ÆNDRET med
  `kolonner` NULL på listen; en audit-række oprettet i vinduet har heller ingen kolonnemængde).
- **Kun nøgler på listen prøves.** En ÆNDRET-nøgle uden listerække er allerede `IKKE_PAA_LISTEN`.
- **Et manglende kolonnebillede er et fund** (fail-closed), når nøglen ellers skulle prøves.
- **Følge:** en fremmed UPDATE af en kolonne, listen ikke nævner, giver nu to fund, hvis den også ændrer indholdet
  (`INDHOLD_AFVIGER` og `KOLONNE_IKKE_PAA_LISTEN`); `aendret_slettet_audit` kræver begge for autorisationens
  `expires_at`.

**Kendt rest:** NY-nøgler prøves ikke kolonnevis. En fremmed ændring af en cache-kolonne på en række, importen selv har
oprettet i vinduet, er stadig usynlig (indholdskontrollen udelader cache, og en NY-række har ingen før-kolonner at
sammenligne med). Rækken er importens egen, så den rører ikke »Reventlow uberørt«; den er ikke blokerende for L1a.

## Reventlow uberørt: `uberoert.sql` (L1a Task 4)

Spec §10.3 og planens designvalg 13: i L1a peger ingen writer ind i eksisterende personer, så **ingen** eksisterende
række uden for importen må ændre sig, heller ikke i cache-kolonner.

```sh
psql -X -d <kopi> -v foer=foer -v efter=efter -v import_id=<uuid> [-v tillad=<fil>] -f tests/sql/import-kontrol/uberoert.sql
```

**Fremmede rækker** er (tabel, pk) i snapshot `foer`, som er ÆNDRET (anden sha i `efter`) eller SLETTET (mangler i
`efter`), og som importen ikke har skabt: importens **første** listerække for nøglen blandt id ≤ grænse(`foer`) er ikke
en INSERT (eller der er ingen). Importens sletninger og ændringer logges altid, så en række, hvis første listerække er
en DELETE eller UPDATE, fandtes før importen. Rækker, importen skabte i en tidligere batch før `foer`, er dens egne. En
række fra før importen, som importen har slettet og indsat igen (DELETE … INSERT, fx `slaegtsnavn_karantaene` via
`regen_person_visning`), er stadig fremmed, uanset om det skete før `foer` eller i vinduet, og står med sit element
(Task 4 fix-runde 1, C1; `uberoert_genindsat_foer_foer`). `sammenlign.sql` har ingen tilsvarende regel: den prøver
listens fuldstændighed i vinduet, og en logget ændring af en fremmed række er dér korrekt grøn. Det er `uberoert.sql`,
der opregner den. De tre kontroltabeller er ikke med (dem
kontrollerer `sammenlign.sql`), og nye rækker heller ikke (en fremmed NY-række er `sammenlign.sql`'s
`IKKE_PAA_LISTEN`). Kolonnerne læses af kolonnebilledet.

**RØRT (fix-bølgen, A3; Ruling 12):** »uberørt« betyder, at importen slet ikke har skrevet til en fremmed række, ikke kun
at sluttilstanden er den samme. En fremmed række med samme sha i `foer` og `efter`, som importen har listerækker for i
vinduet (fx en UPDATE frem og tilbage, eller DELETE … INSERT med samme indhold), står derfor også i listen, med effekten
`RØRT`. Kolonnerne er foreningen af listerækkernes `kolonner`; har nøglen en INSERT- eller DELETE-listerække, er de
`{*}`. `sammenlign.sql` er uændret (ÆNDRET uden diff er dér lovligt: listen er fuldstændig). En anden sessions ændring
og tilbagerulning **uden** listerække ser værktøjet ikke (samme sha, ingen listerække). Derfor er det en del af
kontrakten, at vinduet `foer` → `efter` køres uden fremmede writere (`uberoert_roert_uden_nettoeffekt` dokumenterer
resten med `UBEROERT_OK 0`).

Udskrift, sorteret efter tabel og pk:

```
FREMMED|<ÆNDRET|SLETTET|RØRT>|<tabel>|<pk>|{<ændrede eller rørte kolonner>}|<element>|<tilladt|afvist>
TILLAD_UBRUGT|linje <n>|<tabel>|<pk>|<kolonne>
IMPORT_UBEROERT: vindue=(a,b] eksisterende=… fremmede=… tilladt=… afvist=… listeraekker=… tilladelser=… ubrugte=… fund=…
<KODE>: <nøgle> (<detalje>)            (ved fund, derefter IMPORT_UBEROERT_FEJL: <n> fund og exit ≠ 0)
UBEROERT_OK <antal fremmede rækker>    (grøn: sidste linje, exit 0)
```

`element` er `element_id` på importens listerækker for nøglen i vinduet (kommasepareret; `∅` for NULL eller ingen
listerække, fx en ændring fra en anden session). For SLETTET er kolonnerne `{*}`. `eksisterende` er antallet af rækker
i `foer` uden for kontroltabellerne, som importen ikke har oprettet (beviser, at kontrollen ikke var tom).

| Kode | Betydning |
|---|---|
| `IMPORT_UBEROERT_AFVIGER` | En fremmed række, der ikke er tilladt. Nøgle `<tabel> <pk>`; detaljen: `kolonner {…}; uden tilladelse {…}; element …` (SLETTET: `rækken er slettet og kan ikke tillades`; RØRT: `rørt uden nettoeffekt; uden tilladelse {…}`, eller med `{*}` `rørt uden nettoeffekt med INSERT/DELETE på listen; kan ikke tillades`; manglende kolonnebillede: et fund med den forklaring). |
| `IMPORT_UBEROERT_TILLAD_UGYLDIG` | Tilladelsesfilen kan ikke læses (nøgle `fil <sti>`), eller en linje overholder ikke formatet (nøgle `linje <n>`: forkert antal felter, tom tabel, pk ikke et json-objekt, grund mangler, kolonnen er ikke cache). |
| `IMPORT_UBEROERT_VARIABEL_MANGLER`, `…_SNAPSHOT_MANGLER`, `…_IMPORT_UKENDT` | Kaldet er forkert (som `sammenlign.sql`). |

**Uden `tillad`** afvises enhver fremmed række (L1a). **Med `-v tillad=<fil>`** (L1b, spec §10.3: »kun en opregnet
liste over eksisterende personer, som importen peger på, må få ændret cache, og hver ændring forklares«) er en ÆNDRET
eller RØRT række tilladt, når hver ændret (rørt) kolonne er opregnet som (tabel, pk, kolonne). En RØRT række med `{*}`
kan aldrig tillades, og en SLETTET række kan kun tillades, når den ligger i en **afledt tabel**
(`private.creation_import_afledt_tabel`, L1b Task 18: fx `slaegtsnavn_karantaene`, som `regen_person_visning` sletter
fra også for en fremmed person); den kræver ingen tilladelse.
Filformatet (tab-adskilt, én tilladelse pr. linje; filen læses af psql på klientsiden, ikke af serveren):

```
# kommentar; tomme linjer springes over
<tabel>	<pk som json-objekt>	<kolonne>	<grund>
person	{"id": 1234}	visning_navn	L1b: ny ægtefælle peger på personen; etiketten genberegnes
```

- `tabel` i skrivelistens form (public uden skema, private med `private.`);
- `pk` sammenlignes som jsonb (mellemrum og nøgleorden er ligegyldige);
- `kolonne` skal være `art = 'cache'` for tabellen i `private.creation_import_projektion()` (en tilladelse kan altså
  aldrig dække en ikke-cache-kolonne);
- `grund` må ikke være tom.

En ugyldig linje er et fund (fail-closed), også når resten af filen er gyldig. Tilladelser, som ingen tilladt række
brugte, udskrives som `TILLAD_UBRUGT` og tælles i `ubrugte=`, men er ikke et fund (en forventet ændring, der ikke skete,
er ikke en skade; kopibeviset bør forklare dem).

**Autorisationen** følger samme regel som alt andet: en `private.reimport_authorization`, der er committet **før**
snapshot `foer` (gatewayens apply-tilstand, M5) og forbruges i vinduet, er en eksisterende række, importen ikke har
oprettet, og står derfor som fremmed (ÆNDRET, element `∅`, ikke cache) → `IMPORT_UBEROERT_AFVIGER`. Tag `foer` før
importens første autorisation (det fælles krav for begge værktøjer, B5; e2e'en gør det og kræver `UBEROERT_OK 0`,
fix-bølgen C4), så står den som NY og er ikke med.

Testene: `uberoert_nul_i_l1a` (`_a`, foer → efter: `UBEROERT_OK 0`, 221 eksisterende rækker prøvet, 69 listerækker i
vinduet), `uberoert_cache_afvist_uden_tilladelse` og `uberoert_tilladelsesliste` (`_ub`: en anden forbindelse ændrer
`visning_navn` på fixturens linkperson; uden fil → `AFVIGER`; opregnet med grund → `UBEROERT_OK 1`; en fil, der kun
opregner `visning_foedt` → `AFVIGER` med `TILLAD_UBRUGT`; en linje uden grund og en linje med `koen` →
`TILLAD_UGYLDIG`; opdigtede DELETE+INSERT-listerækker for linkpersonen i vinduet → stadig `AFVIGER` med elementet).
Fix-runde 1 tilføjer:
- `uberoert_tillad_formatfejl`: en fil, der ikke findes, fem felter, og pk som array eller ikke-json → `TILLAD_UGYLDIG`;
- `uberoert_genindsat_foer_foer`: DELETE+INSERT før et nyt `foer` og en logget ændring i vinduet → `sammenlign.sql`
  grøn, `uberoert.sql` `AFVIGER`;
- `kolonnebillede_mangler`: `kolonner` sat til NULL i `foer` → begge scripts melder »kolonnebilledet mangler«;
- `uberoert_slettet_fremmed` (L1b Task 18 ændret): en fremmed `slaegtsnavn_karantaene`-række (afledt tabel) slettet →
  `SLETTET` og tilladt; en fremmed `note`-række (ikke afledt) slettet → `AFVIGER` med `{*}`, også med en gyldig
  tilladelse.

Hver af de fail-closed-grene er vist rød ved en mutation af værktøjet (rapporten for Task 4). Fix-bølgen tilføjer
`uberoert_roert_uden_nettoeffekt` (`_er`): opdigtede UPDATE-listerækker ændrer `koen` på linkpersonen frem og tilbage
(en rigtig batch afvises af finalize med `IMPORT_KONTROL_FREMMED_RAEKKE`) → `sammenlign.sql` grøn, `uberoert.sql`
`FREMMED|RØRT|…|{koen}|test-roert-fremmed|afvist` (før: `UBEROERT_OK 0`); samme mønster med `visning_navn` → `AFVIGER`
uden og `UBEROERT_OK 1` med tilladelse; en anden forbindelses ændring og tilbagerulning uden listerække →
`UBEROERT_OK 0` (den dokumenterede rest).

**Kendt rest (efterfølgende fremmed ændring af en tilladt eller logget cache-kolonne):**
- Ændrer importen selv en cache-kolonne på en ÆNDRET-nøgle, og ændrer en anden session den igen bagefter, ser ingen af
  værktøjerne det. Kolonnen står på listen, så ⊆-tjekket er opfyldt, og `after_sha256` udelader cache.
- Det samme gælder i `uberoert.sql` for en tilladt kolonne.
- Det kan ikke lukkes uden DDL, fordi listen ikke gemmer cache-værdier. Det er ⚠️ til L1b.

**Til L1b:** `regen_person_visning` sletter karantænerækker for fremmede personer, og det giver en SLETTET fremmed række,
som `tillad` aldrig kan tillade. L1b skal derfor have en tilladelsesform for sletning i afledte tabeller
(`private.creation_import_afledt_tabel`). Den mangler i L1a, men det er bevidst.

## Id-fri indholdshash: »samme resultat to gange« (Task 9)

`indholdshash.sql` beviser, at samme import på to forskellige baser giver samme indhold, selvom id'erne er forskellige:

```sh
psql -X -d <base> -v import_id=<uuid> -f tests/sql/import-kontrol/indholdshash.sql            # [-v vis=1]
```

Udskrift: én linje `tabel|klasse|nettoeffekt|idfri_sha` pr. (tabel, pk) på importens skriveliste med nettoeffekt NY,
ÆNDRET eller SLETTET (samme regel som `sammenlign.sql`, over hele importen; »ingen« indgår ikke), bytevis sorteret
(dubletter bevares), derefter opsummeringen `INDHOLDSHASH: linjer=… mangler=… tabel_ukendt=… audit=… auditpayload=…
ingen=… undtagelser=… fund=…`, `INDHOLDSHASH_OK: …` og **til sidst** `TOTAL|<sha256>` af linjerne samlet med `\n` (UTF-8,
intet efter den sidste). Klassen er tabellens klasse fra `creation_import_tabelklasse()`. **Klassen audit indgår
ikke i TOTAL som rækker** (nonce, `expires_at`, `database_identity` med basens navn); audit-nøglerne tælles kun.
**Undtagelse (L1a Task 3, Ruling 2):** writerens payload i `private.reimport_event` indgår som egen linjetype
`AUDITPAYLOAD|private.reimport_event|<operation>|<element_id>|<sha>` (se »Indhold, der var usynligt« nedenfor; tælles
som `auditpayload=`, ikke i `linjer=`). Med `vis=1` skrives først den id-fri kanoniske json pr. linje (`RAEKKE|…`), så
en afvigende kolonne kan findes.

Fejl (exit ≠ 0, ingen TOTAL; én linje `<KODE>: <tabel> <pk> (<detalje>)` pr. fund og `INDHOLDSHASH_FEJL: <n> fund`):
`INDHOLDSHASH_RAEKKE_MANGLER` (en NY/ÆNDRET-nøgle uden for audit, hvis række ikke findes: slettet uden om listen eller
aldrig skrevet; det er en afvigelse, som `sammenlign.sql` skal fange, så hashen nægter at blive tavst ens) og
`INDHOLDSHASH_TABEL_UKENDT` (en listerække, hvis tabel ikke er en relation i `public`/`private` med primærnøgle). Desuden
`INDHOLDSHASH_VARIABEL_MANGLER` og `INDHOLDSHASH_IMPORT_UKENDT`.

`idfri_sha` = `import_kontrol.kanonisk_sha` af den id-fri række (se »Kanonisering og kollation«), og `RAEKKE|`-linjerne
viser `import_kontrol.kanonisk_tekst`. Id-fri række = `to_jsonb(r)` uden: PK-kolonner med default; alle `uuid`-kolonner; alle FK-kolonner; `_id`-kolonnen i
hvert par fra `creation_import_polymorf()`; alle `timestamptz`-kolonner; `principal_id`, `actor_id`, `*_by` og (L1a
Task 3; fix-bølgen C1 som eksplicit liste) `created_by_name`, `decided_by_name`, `promoted_by_name` og
`reopened_by_name` (redaktørens navn; et andet `*_by_name` i en tabel med hashede linjer er
`INDHOLDSHASH_AKTOERNAVN_UKENDT`); projektion art `cache`; og
undtagelseslisten i filen (`ih_undtagelse`, af enhver type, hver med begrundelse og den kode, der beregner værdien).
Kolonnelisten beregnes fra `pg_catalog`; sessionsindstillingerne låses som i `creation_import_after_sha`.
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
(publiceringstilstanden med person-, narrativ- og bindings-id'er og sha'er over den). Task 12 (Ruling 28) undtog
`private.extraction_run.run_key` og `.input_sha256` helt: `private.ensure_reimport_source_evidence` skriver batchens
manifest-sha i begge (`run_key_prefix||manifest_sha256`), og manifestets sha er id-afledt (den dækker
person_create-payloadens `source_record_placement_id` og `import.id`, se `build_import_manifest.py`'s docstring).
**L1a Task 3 har indsnævret det** (pkt. 4 nedenfor): de to kolonner er ikke længere på listen; kun en værdi lig en
`private.reimport_batch.manifest_sha256` (som suffiks i `run_key`, hele værdien i `input_sha256`) normaliseres til
`<manifest_sha256>` (`import_kontrol.manifest_normaliseret`, prefixet bevares), alt andet hashes.

SLETTET (fix-bølgen, A2; Ruling 12): en nøgle uden for audit med nettoeffekt SLETTET er et fund,
`INDHOLDSHASH_SLETTET_NOEGLE_MANGLER`, og der kommer ingen TOTAL (tælles som `SLETTET=` i opsummeringen). Linjen skulle
bære den slettede rækkes stabile nøgle, men den kan ikke dannes: rækken findes ikke længere, listens DELETE-række har
intet før-billede (`creation_import_write_update_check` tvinger `foer` NULL for andet end UPDATE), og snapshottet gemmer
kun sha'er og findes ikke i prod. Før blev hver sletning til sha'en af `{"_slettet":true}`, så to baser kunne slette hver
sin række i samme tabel og få samme TOTAL (`slettet_raekke_fejler`). En NY/ÆNDRET-nøgle, hvis række mangler, er en fejl
(`INDHOLDSHASH_RAEKKE_MANGLER`, se ovenfor). Det gælder også (C3) en `private.reimport_event`-nøgle (audit), hvis række
mangler eller er slettet på listen (nettoeffekt SLETTET eller »ingen«); detaljen begynder med `AUDITPAYLOAD:`
(`haendelse_slettet_fejler`; før forsvandt hændelsens AUDITPAYLOAD-linje tavst).

**Kendte grænser — videregives til L1a:**

1. **Grafstrukturen (planens designvalg 4): lukket i L1a Task 2** for FK-kolonner og polymorfe `_id`'er (stabile
   nøgler; `byttede_tilhoersforhold_opdages`). Tilbage: uuid-kolonner uden FK (`stream_ref`, `record_ref`) fjernes
   stadig. For tabeller med et anker i nøglereglen (`person`, `private.extraction_run`) står rækkens egen nøgle i
   linjen som `_noegle` (fix-runde 1). Uden den kunne en persons egne kolonner (`levende`, `privat`, `koen`, `staged`;
   GDPR-felterne) byttes mellem to importpersoner uden ændret TOTAL, fordi personnøglen (de eksterne id'er) ikke er en
   del af personens kolonner (`egne_felter_byttet_opdages`). For andre tabeller består nøglen af kolonner, der allerede
   står i linjen; to rækker, der er id-frit ens med samme referencer, giver derfor to ens linjer (en reference til dem
   afvises som tvetydig). Id'er i tekst og `place.parent_id`: **lukket i L1a Task 3** (pkt. 7).
2. **Id-frit indhold inde i undtagne kolonner: lukket i L1a Task 3 for writerens input.** Før var bl.a. payloadens
   `name` usynlig (person_create gemmer det kun i audit-hændelsen `reimport_event.payload` og i de undtagne sha'er
   `structural_fingerprint` og `authorized_payload_sha256`), så to imports, der kun adskilte sig i navnene, gav samme
   TOTAL. Nu indgår payloaden id-frit som `AUDITPAYLOAD`-linje (navn, `placement_basis/review/decision_sha256`,
   `narrative.text`; `kun_navn_aendret_opdages`). **Tilbage** (står kun i undtagne kolonner og er stadig usynligt):
   `profile_sha256` (`extraction_run.manifest`, identitetens `evidence`); evidensen fra den menneskelige
   identitetsafgørelse (fx `{"basis":"human_sheet","note":…}` i `source_persona_identity[_event].evidence`); og
   `narrative_publication_event.before_state`/`after_state` (de rummer fx `identity_people: [<person-id>]`, som en
   uuid-/`_id`-stripper ikke kan kende, så de forbliver undtaget som helhed).
3. Audit-rækkernes indhold indgår ikke (undtagen `reimport_event`'s payload, pkt. 2). En slettet række er et fund
   (fix-bølgen A2, ovenfor).
4. **Undtagelsen for `private.extraction_run.run_key`/`input_sha256`: indsnævret i L1a Task 3.** Kolonnerne står i
   linjen; kun en værdi lig en `private.reimport_batch.manifest_sha256` (suffiks i `run_key`: L0's
   `run_key_prefix||manifest-sha`, `write_relation_persona`'s `'relation-persona:'||profil||':'||manifest-sha`; hele
   `input_sha256`) normaliseres til `<manifest_sha256>`, prefixet bevares. Et mønster alene (`<prefix>:<64 hex>`) er
   ikke nok: `interpretation-proposal:<runner_manifest_sha256>` har samme form og er id-frit indhold, der hashes.
   `run_key` (normaliseret) er nu en del af kørslens nøgleregel, og tvillingesøgningen sammenligner på den
   normaliserede værdi (`koersel_run_key_synlig`, `koersler_uden_poster_entydige`, `manifestkoersler_tvetydige`).
5. **Navnet er bevist synligt (L1a Task 3):** `kun_navn_aendret_opdages` ændrer kun person_create-payloadens navne og
   kræver forskellig TOTAL med uændrede listelinjer. (Før: Codex HØJ2, `aendring_opdages` beviste det kun med `koen`.)
6. **Ulogget kolonneændring på en række med en lovlig listerække (Codex HØJ3 = Fable I2): lukket i L1a Task 4** for
   ÆNDRET-nøgler (»Kolonnediffen« ovenfor; `fremmed_cache_aendring_opdages`). Rest: NY-nøgler prøves ikke kolonnevis.
   Den oprindelige beskrivelse: `snapshot.sql` gemmer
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
7. **Kolonnereglerne i den id-fri hash (Fable I3): lukket i L1a Task 3.** Før fjernede FK-reglen tekst-FK'er til
   opslag (`private.interpretation.predicate`/`.interpretation_kind`, `private.interpretation_promotion.rule_key`), og
   efter L1a Task 2 gav de `INDHOLDSHASH_NOEGLEREGEL_MANGLER`; `[[person:<id>|…]]` i tekst og `place.parent_id`
   hashedes med id'et (falsk rød mellem kopi og prod); `decided_by_name` hashedes (samme redaktør krævet). Nu: se
   »Indhold, der var usynligt, og hashreglerne (L1a Task 3)« nedenfor. Fortolkningerne selv og deres parter kunne efter
   Task 3 stadig ikke hashes korrekt (ingen nøgleregel for `private.interpretation`: NOEGLEREGEL_MANGLER for hver
   rigtig forslagsimport; `interpretation_party.interpretation_key` fjernet: byttede parter gav samme TOTAL, falsk
   grøn). **Lukket i Task 3's fix-runde 1** (»Fortolkninger og deres parter« nedenfor). Promotioner kan stadig ikke
   hashes (se »Rester«).

Testene: `samme_resultat_to_baser` bygger to friske baser (`_ha`, `_hb`; ikke kloner, så også fixturens uuid'er er
forskellige), rykker i `_hb` alle sekvenser i `public`/`private` 1000 frem før importen og kræver ens TOTAL, en
deterministisk hash, linjeantal = en uafhængig optælling og disjunkte bigint-nøgler. `aendring_opdages` sætter i `_hc`
én importpersons `koen` i en fjerde batch (`test-import.sql -v aendring=1`) og kræver en anden TOTAL med præcis én
afvigende person-linje; en opdigtet listerække dækker derefter grenen ÆNDRET, som den syntetiske import ikke giver
(SLETTET prøves i `slettet_raekke_fejler`, fix-bølgen A2). `manglende_raekke_fejler` sletter importens `text_mention` uden om listen og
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
fixturens linkperson: `INDHOLDSHASH_NOEGLE_TVETYDIG` for importens `text_mention` og, fra L1a Task 3, for person 1's
narrativ og person_create-payload, der linker til linkpersonen: tre fund). De opdigtede ændringer står i
`test-noegler.sql`. TOTAL for den syntetiske import ændrede sig fra `77ffdef7…` til `38529688…` (referencerne), i
fix-runde 1 til `04c53bd7…` (`_noegle` på person- og kørselslinjerne) og i L1a Task 3 til `3d631450…`.

**Kendte rester:** `change_set`s nøgle (operation, subjekt) bliver tvetydig, hvis en import laver to ændringssæt med
samme operation på samme subjekt; en `extraction_run`, der ikke skabte kildeposter eller personaer, er kun entydig,
hvis ingen anden kørsel på kilden med samme versioner heller gjorde; en person uden eksterne id'er er kun entydig, hvis
den er den eneste i basen; og et narrativ kun, hvis subjektet ikke har to narrativer fra samme kilde og side. Alle
giver `INDHOLDSHASH_NOEGLE_TVETYDIG` (fail-closed), ikke en forkert TOTAL; L1-klasser, der rammer dem, skal skærpe
reglen. (L1a Task 3: en `extraction_run` uden kildeposter og personaer er nu entydig, når dens normaliserede `run_key`
er det; se nedenfor.)

### Indhold, der var usynligt, og hashreglerne (L1a Task 3)

- **Audit-payload (Ruling 2).** For hver NY/ÆNDRET `private.reimport_event` på listen skrives
  `AUDITPAYLOAD|private.reimport_event|<operation>|<element_id>|<sha>`; sha'en er `kanonisk_sha` af `{operation,
  element_id, source_record_key, canonical_person (personens stabile nøgle eller null), payload}`, hvor payloaden er
  `import_kontrol.payload_idfri(payload)`: rekursivt uden nøgler, der ender på `_id`/`_ids`, uden uuid-strenge (en uuid
  inde i en længere streng, fx `element_id` `reversal:<uuid>`, bliver `<uuid>`), uden nøglerne med regel `fjern` i
  `import_kontrol.payload_noegler()` og med id'er i tekst erstattet (nedenfor). `payload_noegler()` har en regel med
  begrundelse pr. nøgle: **behold** (`rendition_content_sha256`, `placement_basis/review/decision_sha256`,
  `runner_manifest_sha256`, `verbatim_sha256`) og **fjern** (`authorized_payload_sha256`, `source_payload_sha256`,
  `state_sha256`, `publication_state_sha256`: sha'er over id-holdig tilstand). `result_receipt` blev indtil fix-bølgen
  fjernet helt; nu projiceres den rekursivt (se »PR 1's fix-bølge« nedenfor). **Fix-runde 1 (review I2):** en
  `*sha256`-nøgle uden regel fjernes ikke længere tavst, men giver `INDHOLDSHASH_PAYLOAD_SHA_UKENDT` (fail-closed), så en
  ny klasse skal tage stilling (`payload_sha_ukendt_fejler`). `runner_manifest_sha256` er tjekket mod
  `build_43b_manifest.build_manifest`: manifestet rummer records, ledger-sha, profil, prompt, model, `restore_identity`
  og kildens `source_id`, men ingen række-id'er fra målbasen, og det afspilles uændret på kopi og prod; det beholdes.
  Audit-rækkerne selv (også autorisationen og batchen med nonce, `expires_at`, `database_identity`) tælles stadig kun.
  `kun_navn_aendret_opdages`, `kun_basis_aendret_opdages` (fix-runde 1, review I1: behold-grenen prøvet med
  `placement_basis_sha256`).
- **Opslagstabeller (vocab/prædikat).** De tre tekst-FK-mål får en naturlig nøgleregel:
  `private.interpretation_predicate(predicate)`, `private.interpretation_promotion_rule(rule_key, rule_version)` og
  `private.interpretation_promotion_rule_line(rule_key)`. FK-reglen er uændret: `interpretation.predicate` og
  `.interpretation_kind` erstattes af prædikatrækkens nøgle (sha af `{_tabel, predicate}`), så et andet prædikat giver en
  anden linje. Valgt frem for at bevare teksten direkte, fordi `interpretation_promotion`'s FK også har `rule_version`
  (integer), som ellers stadig skulle have en regel, og fordi det ikke kræver en ny regel i FK-logikken.
  `vocab_fk_bevares`.
- **Id'er i tekst.** Hvert token `[[<type>:<id>|` (parse_mentions' grammatik og typer) i enhver strengværdi i den id-fri
  række (også i jsonb) og i payloaden erstattes af `[[<type>:<stabil nøgle>|` (`import_kontrol.tekst_idfri`).
  Konsekvens (accepteret, fail-closed): et link til en person uden eksterne id'er, som har en tvilling, giver
  `INDHOLDSHASH_NOEGLE_TVETYDIG` (som i `ens_eksisterende_rækker_tvetydige`, der nu har tre fund: text_mention,
  narrativets tekst og payloadens narrative.text); et link til en række, der ikke findes, giver
  `INDHOLDSHASH_REFERENCE_MANGLER`; en type uden nøgleregel (fx `estate`) `INDHOLDSHASH_NOEGLEREGEL_MANGLER`.
  `tekst_id_fri`.
- **`place.parent_id`** (bigint uden FK) står på `import_kontrol.id_referencer()` og behandles overalt som en FK
  (fjernes med reglen `idref` og erstattes af stedets stabile nøgle; i en nøgleregel en reference). `place` har fået
  sorteringsnøglen `(navn, type, parent_id)`; to steder med samme navn og type under samme sted er tvetydige.
  `sted_parent_reference`.
- **`*_by_name`** (`decided_by_name`, `promoted_by_name`, `reopened_by_name`, `created_by_name`) fjernes som aktør, så kopi
  og prod ikke skal køres af samme redaktør. Fix-bølgen (C1): listen er eksplicit; et andet `*_by_name` er et fund
  (`aktoernavn_ukendt_fejler`). Det fjerner også writer-konstanter som `reimport writer` og `evidence
  ingest`; `decision_origin` bærer stadig forskellen på menneske og maskine. `aktoernavn_fjernes`.
- **`extraction_run.run_key`/`input_sha256`** (pkt. 4 ovenfor): normaliseret i linjen og i nøglen
  (`source_id, run_key, schema_version, extractor_version, profile_version` + ankrene); tvillingesøgningen
  sammenligner på den normaliserede værdi (`import_kontrol.normaliseret_kolonne`), så to manifest-afledte kørsler
  uden ankre med samme prefix er tvetydige i stedet for tavst ens. `koersel_run_key_synlig`,
  `koersler_uden_poster_entydige`, `manifestkoersler_tvetydige`.
- **Fortolkninger og deres parter (fix-runde 1, Ruling 7 og 8).** `interpretation_key` er en deterministisk uuid af
  materiale med `source_id` (`interpretation_proposal_key_material_v2`), altså ikke ens på kopi og prod, og bruges ikke.
  `private.interpretation` har fået sorteringsnøglen `(source_id, predicate, version, value, supersedes_id,
  =fortolkning_citater)`. Den sidste er en **beregnet komponent** (ny komponentform `=navn`,
  `import_kontrol.beregnede_komponenter()`/`beregnet_komponent()`): de citerede klausuler fra
  `interpretation_observation` (observationens stabile nøgle, `evidence_role`, `ordinal`). Observationens nøgle bærer
  posten (forekomst, helpost) og klausulen (klausulsæt, ordinal, tekst), dvs. det, writerens nøglemateriale binder
  forslaget til, minus `source_id`. Tvillinger sammenlignes på den beregnede værdi efter de billige betingelser
  (OFFSET 0-underforespørgsel). Som ved ankre står rækkens egen nøgle i linjen (`_noegle`), fordi citaterne ikke er
  rækkens kolonner. `interpretation_party.interpretation_key` og de øvrige `interpretation_key`-kolonner uden FK
  (`marriage_ordinal_correction`, `relation_classification_event`, `relation_reopen`, `identity_control_parent_card`,
  `identity_control_sample`, `text_revision_reconciliation.old_/new_interpretation_key`) samt
  `paastand_korrektion.interpretation_id` står på `import_kontrol.id_referencer()` (nu med målkolonne og -betingelse):
  en `interpretation_key` nøgles som fortolkningsfamiliens version 1. `fortolkning_med_observation` (samme TOTAL på
  to baser med andre id'er; citat fra en anden post giver en anden TOTAL), `parter_byttet_opdages`.

Linjernes og nøglernes komponenter bruger samme værdi (`import_kontrol.vaerdi_idfri`). TOTAL for den syntetiske import
ændrede sig fra `04c53bd7…` til `3d631450…` (AUDITPAYLOAD-linjerne, kørslens `run_key` i nøglen og linjen,
`decided_by_name` ude, narrativets link som nøgle), e2e's fra `a816fd0a…` til `76df51b1…`.

**Rester:** en promotion (`private.interpretation_promotion`) kan stadig ikke hashes: `interpretation_id` nøgles nu,
men `batch_id` → `interpretation_promotion_batch` (audit) og målet (`target_type`/`target_id`, fx `assertion`) har ingen
nøgleregel, så en importeret promotion giver `INDHOLDSHASH_NOEGLEREGEL_MANGLER` (fail-closed; promotioner er ikke L1a's
writere). To fortolkninger med samme kilde, prædikat, værdi, version, forgænger og citater er tvetydige (writeren
afviser samme nøglemateriale to gange). Den beregnede komponent prøver hele tabellens kandidater med samme kilde,
prædikat, version og værdi; I4 er ikke målt på en stor base. Heltals-id'er i en payload under nøgler, der ikke ender
på `_id`/`_ids` (fx et array af person-id'er) kan projektionen ikke kende, medmindre nøglen har en `fjern`-regel (fx
`family_member_keys`); ende-til-ende-testen med to baser fanger det for de klasser, den kører. Tekst-FK'en `private.text_revision_reconciliation.revision_element_id` → `reimport_event` (art ingen) giver
stadig `INDHOLDSHASH_NOEGLEREGEL_MANGLER`, hvis en import skriver den. Uuid-kolonner uden FK (`stream_ref`,
`record_ref`) fjernes stadig.

### PR 1's fix-bølge: nye regler og fejlkoder

Efter Codex' slutreview og Ruling 9-12 (`.superpowers/sdd/2026-12-03-7b-l1a-evidens/fixboelge-report.md`). Hvert punkt
har en test, der var rød på 7c831952 (eller et mutationsbevis), i `test-import-sammenligning.sh`; de opdigtede data står
i `test-noegler.sql` (`-v trin=…`) og `test-batch-aendret.sql` (`-v trin=roert`).

| Punkt | Regel | Fejlkode / test |
|---|---|---|
| A1 | `lineage` har sorteringsnøglen `(source_id, kode, slaegt_id, slaegtsnavn)`: en udgaves linjer er entydige ved `UNIQUE (source_id, kode)`, en slægtsrod (begge NULL) ved `lineage_slaegtsrod_uidx` og sin slægt. `source_id` og `slaegt_id` er referencer og indgår som kildens og slægtens stabile nøgler (ikke som tal). `parent_lineage_id` står som forælderens nøgle i linjen. `lineage_scheme_entry_lineage` har PK'en som naturlig nøgle. Ruling 12's `(source_id, kode)` alene gjorde to rødder tvetydige. | `struktur_samme_total` (Task 5-struktur på to baser med forskellige linje-, kilde- og slægts-id'er: samme TOTAL; underlinje under en anden forælder: anden TOTAL) |
| A2 | En SLETTET-nøgle uden for audit er et fund (intet før-billede; se ovenfor). | `INDHOLDSHASH_SLETTET_NOEGLE_MANGLER`; `slettet_raekke_fejler` |
| A3 | `uberoert.sql` opregner fremmede rækker, importen har rørt uden nettoeffekt (`RØRT`). | `IMPORT_UBEROERT_AFVIGER`; `uberoert_roert_uden_nettoeffekt` |
| B1 | `private.clause_disposition.evidence` projiceres med en lukket nøgleliste (`import_kontrol.json_kolonne_regler()`): `batch_id` og `extraction_run_id` fjernes, `manifest_sha256` normaliseres efter værdien (`import_kontrol.manifest_vaerdi`), `element_id`, `clause_rules_version` og `replaced_by_clause_set_seq` beholdes. | `INDHOLDSHASH_JSON_NOEGLE_UKENDT` (ukendt nøgle eller ikke et objekt), `INDHOLDSHASH_MANIFEST_UKENDT` (værdien er ikke en batchs manifest_sha256); `disposition_evidens_idfri` |
| B2 | `result_receipt` projiceres rekursivt med samme regler som resten af payloaden (før: fjernet helt, så fx `relation_person_create`'s `deceased_basis` var usynlig). Nøgler, der ender på `_at`, fjernes (tidsstempler). Nye regeltyper i `payload_noegler()`: `manifest` (`manifest_sha256`) og `maengde` (arrays, writeren ordner efter en uuid: `clause_dispositions`, `parties_dropped`, `binding_loss`; elementerne sorteres kanonisk). `value_sha256` beholdes, `row_sha256`, `key_material_sha256` og `family_member_keys` (heltals-id'er) fjernes. | `payload_kvitteringer` |
| B3 | Sha-nøglerne i L1a-writernes payloads og kvitteringer har en regel: behold `ledger_sha256`, `parent_verbatim_sha256`, `rendition_projection_sha256`, `replaces_`/`before_`/`after_clause_set_sha256`, `clause_set_sha256`, `before_`/`after_text_sha256`, `mention_text_sha256`; fjern `sheet_sha256` (kortarkets manifest bærer person-, mention- og observations-id'er). Gennemgået: source_evidence, person_create, clause_evidence/clause_revision/source_text_revision, interpretation_proposal, record_persona, relation_persona, relation_person_create; write_header_evidence skriver ingen reimport_event. | `INDHOLDSHASH_PAYLOAD_SHA_UKENDT` for resten; `payload_kvitteringer` |
| B4 | Fortolkningens nøgle har ingen egen `text_version`: klausulsættet bærer den (en tekstrevision skriver altid et nyt sæt, og observationens nøgle har `clause_set_seq`). Reglen er uændret, begrundelsen rettet. | `fortolkning_efter_tekstrevision` (mutationsbevis: uden `clause_set_seq` → TVETYDIG) |
| B5 | Ét krav for begge værktøjer: `foer` før første autorisation (»Operatørens fremgangsmåde«, M5). | – |
| C1 | Aktørnavnene er en eksplicit liste (`created_by_name`, `decided_by_name`, `promoted_by_name`, `reopened_by_name`). | `INDHOLDSHASH_AKTOERNAVN_UKENDT` (pk `{"kolonne": …}`); `aktoernavn_ukendt_fejler` |
| C2 | `tekst_idfri` har samme NULL-vagt som id-reference-grenen. | `INDHOLDSHASH_NOEGLEREGEL_UGYLDIG`; `tekst_idfri_sammensat_pk` |
| C3 | En `reimport_event`-nøgle uden række eller slettet på listen er et fund. | `INDHOLDSHASH_RAEKKE_MANGLER` (`AUDITPAYLOAD: …`); `haendelse_slettet_fejler` |
| C4 | `test-import-ende-til-ende.sh` kører `uberoert.sql` efter hver skrivning og kræver `UBEROERT_OK 0`. | `skrivning_groen_a/_b` |

TOTAL for den syntetiske import (`3d631450…`) og e2e'en (`76df51b1…`) er uændrede af fix-bølgen.

### Kendte rester efter fix-bølgen (C5)

Alt nedenfor er usynligt for værktøjet eller giver kun fail-closed; intet giver en falsk grøn TOTAL, medmindre andet
står.

- **Sletning af en række, der fandtes før importen, giver ingen TOTAL** (A2). Den stabile nøgle kan først dannes, når
  listen gemmer et før-billede ved DELETE (DDL; uden for PR 1). Det rammer L1b: `regen_person_visning` sletter
  karantænerækker (`slaegtsnavn_karantaene`) for fremmede personer, og `tillad` kan heller ikke tillade en SLETTET
  række i `uberoert.sql` (M5 ovenfor).
- **En fremmed sessions ændring og tilbagerulning uden listerække** (A3) er usynlig for både `sammenlign.sql` og
  `uberoert.sql`; kontrakten er, at vinduet køres uden fremmede writere.
- **Efterfølgende fremmed ændring af en cache-kolonne, importen selv ændrede, eller af en tilladt kolonne** (Task 4's
  M4, »Kendt rest« under `uberoert.sql`) er usynlig; ⚠️ L1b, kræver DDL.
- **`sheet_sha256` er en navnekollision** (B3): id-afledt i `write_record_persona` (kortarkets manifest), måske id-fri i
  `write_relation_persona` (navnegrundlagets ark). `payload_noegler()` er nøglet på navnet alene, så begge fjernes:
  tab af synligt indhold for relation_persona, ikke falsk rød.
- **Writere uden for L1a, hvis payload og kvittering ikke er gennemgået** (B3): `publication_persona`,
  `publication_identity`, `relation_disposition`, `canonical_delta`, `activation` og `reversal`. En ukendt sha-nøgle
  giver `PAYLOAD_SHA_UKENDT` (fail-closed); heltals-id'er eller tidsstempler under andre nøgler kan give falsk rød
  mellem kopi og prod, og heltals-id'er kan ikke kendes (de er ikke fjernet).
- **B2/B3 er prøvet med opdigtede hændelser i writernes form**, ikke med rigtige kørsler af interpretation_proposal,
  relation_persona og relation_person_create gennem importen (PR 2/3's e2e skal bekræfte det).
- **`maengde` taber rækkefølgen** i `clause_dispositions` (og PR 2's `parter`/`reference_maengde` i `parties_dropped`
  og `personas_on_old_set`): den er uuid-afledt.
- **`source_person_create_element_id`** og andre nøgler, der ender på `_id`, fjernes af payload-projektionen, også når
  værdien er en id-fri elementnøgle; `element_id` i en dispositions evidence i en kvittering fjernes af samme grund
  (i kolonnen `clause_disposition.evidence` beholdes den).
- **Promotioner** (`private.interpretation_promotion`) kan stadig ikke hashes (`INDHOLDSHASH_NOEGLEREGEL_MANGLER`; »Rester«
  ovenfor).
- **Menneskelige klausuldispositioner** har andre evidence-nøgler end maskinens; de giver
  `INDHOLDSHASH_JSON_NOEGLE_UKENDT`, hvis en import skriver dem (importen skriver kun maskinelle).
- **Den generelle regel »en rå uuid i jsonb er et fund« gælder kun de lukkede projektioner** (PR 2, se nedenfor):
  `json_kolonne_regler()`-kolonnerne, partsprojektionen og payload-referencerne. I resten af payload-projektionen
  fjernes uuid-strenge og uuid-elementer stadig tavst: håndhævet generelt blev `payload_kvitteringer` rød på
  `write_interpretation_proposal`'s kvittering (`claims[].interpretation_key`), og `write_relation_persona`'s
  `party_keys` ([uuid, rolle, version]) har samme form. Begge er L1a-writere (PR 3), der endnu ikke går gennem
  importen; de skal have specialprojektioner (fortolkningsfamiliens nøgle), før reglen kan gøres generel. Andre
  jsonb-kolonner end de lukkede og de undtagne hashes, som de er.
- **En promotion i en revisions binding_loss** giver `INDHOLDSHASH_NOEGLEREGEL_MANGLER` (regel `promotioner`): en
  `source_text_revision`, der ugyldiggør bindinger, får ingen TOTAL, før promotioner har en stabil nøgle.

### source_text_revision gennem importen (L1a PR 2, N1/N2; Codex' runde 2 på fix-bølgen, Ruling 13)

`import-kontrol/test-tekstrevision.sql` kører den **rigtige** writer under en import: fixturen (en post med to
klausuler, et ægteskabsforslag med to parter og ægtefællens mention på klausul 2; ingen binding) og
`red_begin_import_batch` → `red_apply_reimport_source_text_revision` → `red_finalize_import_batch` i en READ
COMMITTED-transaktion. Writeren skriver tekstversionen, forælder de afhængige fortolkninger, skriver et nyt klausulsæt
og `erstattet` på det gamle og en hændelse med kvittering.

**N1 — lukkede projektioner af evidenskolonnerne** (`import_kontrol.json_kolonne_regler()`, nu med kolonnen `maal`):

| Kolonne | Regler |
|---|---|
| `private.clause_disposition.evidence` | som B1, plus `text_id` → `reference` (den nye tekstversions stabile nøgle) |
| `private.source_observation_text.evidence` | `batch_id`, `actor_name` fjern; `manifest_sha256` manifest; `before_text_id` reference; `element_id`, `profile_id`, `profile_sha256`, `projection_rule`, `segmenter_version`, `before_/after_text_sha256` behold |
| `private.interpretation.decision_evidence` (`supersede_for_text_revision`) | `batch_id` fjern; `manifest_sha256` manifest; `text_id_before`/`text_id_after` reference; `element_id`, `text_version_after`, `before_/after_text_sha256`, `basis` behold |

`reference` omsætter en uuid til den refererede rækkes stabile nøgle (`import_kontrol.json_reference`;
`source_observation_text` har nøglen (helpost, rendition, version)). **Generel regel for de lukkede projektioner:** en
nøgle uden regel er `INDHOLDSHASH_JSON_NOEGLE_UKENDT`, og en rå uuid under `behold` (også inde i en streng) er
`INDHOLDSHASH_JSON_UUID_RAA`; en reference, der ikke kan omsættes, er `INDHOLDSHASH_JSON_UUID_RAA` eller
`INDHOLDSHASH_REFERENCE_MANGLER`. Test: `tekstrevision_samme_total` (to friske baser, sekvenserne rykket i den ene:
samme TOTAL; før `INDHOLDSHASH_JSON_NOEGLE_UKENDT` for `text_id`).

**Elementnøgler og `record-<uuid>` (Codex' smalle runde på N1/N2).** De fem unummererede posters `record_key` er
`record-` + `private.deterministic_uuid(…)` (planens designvalg 8): en stabil nøgle, ikke en database-id. `element_id`
i de lukkede projektioner har derfor sin egen regel, `elementnoegle` (`import_kontrol.elementnoegle`): værdien skal
have formen `<operation>:<record_key>` (ellers `INDHOLDSHASH_ELEMENTNOEGLE_UGYLDIG`), og en uuid i nøglen er kun
tilladt som præcis `record-<uuid>` med små hex-cifre (ellers `INDHOLDSHASH_JSON_UUID_RAA`); værdien bevares eksakt.
Payload-projektionen og AUDITPAYLOAD-elementet erstatter stadig uuid'er i længere strenge med `<uuid>`, men ikke en uuid
lige efter `record-` (`import_kontrol.uuid_pladsholder`), så to unummererede poster ikke falder sammen. Test:
`record_uuid_noegler` (source_text_revision og source_evidence → clause_evidence → interpretation_proposal med
`record-<uuid>` på to baser med forskudte id'er: samme TOTAL; en anden nøgle: anden TOTAL; nøglen står eksakt i
AUDITPAYLOAD-linjerne; før: `INDHOLDSHASH_JSON_UUID_RAA` og ingen TOTAL).

**N2 — kvitteringens tilhørsforhold** (`import_kontrol.payload_referencer()`, anvendt FØR `_id`- og uuid-mønstrene):
`parent_observation_id`, `run_id`, `text_id`, `before_text_id` → stabile nøgler (`reference`); `personas_on_old_set`
→ sorteret mængde af personaernes stabile nøgler; `superseded_keys`/`expected_superseded_keys` → sorteret mængde af
fortolkningsfamiliernes stabile nøgler (`import_kontrol.fortolkning_noegle`: familiens version 1);
`parties_dropped` → lukket partsprojektion (`import_kontrol.part_idfri`: fortolkning, persona, rolle, version,
ægteskabsnummer, offset, oprindelse; `origin_ref` og `created_at` fjernet), sorteret EFTER omsætningen;
`binding_loss`/`expected_binding_loss` → `[]`, eller `INDHOLDSHASH_NOEGLEREGEL_MANGLER`, hvis listen ikke er tom.
Test: `tekstrevision_tilhoer_opdages` (parterne peger på hinandens persona, eller ægtefællens mention tilhører en anden
persona: hver sin TOTAL, kun revisionens AUDITPAYLOAD-linje afviger; før: samme TOTAL). `payload_kvitteringer` bruger
nu rigtige rækker for de omsatte referencer.

### structure_create med den rigtige writer (L1a PR 2, Task 5; udførelsens Ruling 14 og 16)

PR 1's `struktur_samme_total` byggede strukturrækkerne i hånden. `test-import-sammenligning.sh` kører nu
`red_apply_reimport_structure_create` under importen `testslaegt-st-import` (egen kilde med id fra sekvensen, egen
strukturprofil; `IMP_NOEGLE` vælger importen) på en klon af `_ha` og en af `_hb` (forskudte kilde-, slægts- og
linje-id'er) og kræver:

| Tilfælde | Krav |
|---|---|
| `struktur_under_import_groen` | `sammenlign.sql` grøn mellem `st_foer` (taget efter den committede fixture, før første autorisation) og `st_efter`. |
| `struktur_ingen_fremmed_aendring` | `uberoert.sql`: `UBEROERT_OK 0`. Kørslen rummer et afvist forsøg med linjekoden IX, som fixturens eksisterende person har som `person_external_id.linje` i kilden (`STRUCTURE_KODE_KOLLISION: IX`; ellers ville `trg_regen_from_lineage` regenerere personens visning og karantænerække). Personen har en bevidst forældet `visning_navn`, så en regenerering ville ændre rækken: med en mutant uden kollisionstjekket og en committet kørsel med koden IX giver `uberoert.sql` `IMPORT_UBEROERT_AFVIGER: person … (kolonner {visning_navn} …)` (prøvet lokalt 2026-12-03). |
| `struktur_writer_samme_total` | Samme TOTAL på de to baser; ni strukturlinjer (1 slægt, 3 linjer, 1 skema, 2 entries, 2 brorækker) og én `AUDITPAYLOAD`-linje for `structure_create`. |
| `struktur_writer_byttet_opdages` | Samme kørsel på en tredje klon, hvorefter linje II hænges under linje I (`struktur-byttet.sql`, replica): anden TOTAL, kun én `lineage`-linje afviger. |

Værktøjet behøvede ingen ny regel: lineage og brotabellen havde nøgleregler fra fix-bølgen (A1), og writerens payload
og kvittering har ingen `*sha256`-nøgle; kvitteringens heltals-id'er står kun under nøgler på `_id`/`_ids`
(`slaegt_id`, `rod_lineage_id`, `lineage_ids`, `scheme_id`, `entry_ids`), som payload-projektionen fjerner, og `status`
(`oprettet`/`genbrugt`) beholdes.

### record_persona_create med den rigtige writer (L1a PR 2, Task 6; udførelsens Ruling 16)

`test-import-sammenligning.sh` kører S1 (`red_apply_reimport_source_evidence`) og S2b
(`red_apply_reimport_record_persona_create`) under importen `testslaegt-pc-import` (egen kilde med id fra sekvensen;
`IMP_NOEGLE` vælger importen) på en klon af `_ha` og en af `_hb`. S1 skriver to personposter, den unummererede post med
record-nøglen `record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706` (designvalg 8; en fast, opdigtet værdi, ens på begge baser)
og en `slaegt_tekst`-record; S2b skriver personas for personpost 1 og den unummererede post. Fixturen har en fremmed
kildepost med helpost, mention og persona (som en tidligere slægts), skrevet før importen.

| Tilfælde | Krav |
|---|---|
| `persona_under_import_groen` | `sammenlign.sql` grøn mellem `pc_foer` (efter den committede fixture, før første autorisation) og `pc_efter`. |
| `persona_ingen_fremmed_aendring` | `uberoert.sql`: `UBEROERT_OK 0`; den fremmede persona står i før-snapshottet, og et afvist S2b-forsøg (`RECORD_PERSONA_MENTION_DRIFT`) efterlod ingen persona. |
| `persona_writer_samme_total` | Samme TOTAL på de to baser med forskellige kilde-id'er og persona-uuid'er (de afledes af kilden); listens linjer (2 kørsler, 1 rendition, 4 records, 4 forekomster, 4 ankre, 4 observationer, 4 mentions, 2 personas, 2 personamentions) og to `AUDITPAYLOAD`-linjer for `record_persona_create`, den ene med elementnøglen `record-persona-create:record-<uuid>`. |
| `persona_writer_byttet_opdages` | Samme kørsel på en tredje klon, hvorefter de to personaers nøgler byttes (`persona-byttet.sql`, replica; primærnøglerne er uændrede), så personaen `pc:testslaegt-pc-p1` står på den unummererede posts mention: anden TOTAL, og kun `source_persona_mention`-linjer afviger (personaernes egne linjer er ens som mængde, fordi de kun adskiller sig ved nøglen). |

Værktøjet behøvede ingen ny regel. Writerens tabeller (`extraction_run`, `source_persona`, `source_persona_mention`)
havde nøgleregler; `source_persona_mention`'s linje bærer personaens stabile nøgle (kilde, `persona_key`) og mentionens
(observation, art, tegnspænd, tekst), så et byttet tilhørsforhold ændrer linjen. Payloaden `{source_record_key,
mention_id, mention_text_sha256}`: `mention_text_sha256` havde allerede reglen `behold`, `mention_id` fjernes (`_id`).
Kvitteringen `{status, source_persona_id, mention_id, persona_key}` har uuid'er kun under nøgler på `_id`; `status` og
`persona_key` (som rummer record-nøglen, også `record-<uuid>`, der bevares af `uuid_pladsholder`) beholdes.

### header_evidence og record_placement med de rigtige writere (L1a PR 2, Task 7; udførelsens Ruling 16)

`test-import-sammenligning.sh` kører S0, S1 og S4 (`red_apply_reimport_header_evidence` og
`red_apply_reimport_record_placement`) under importen `testslaegt-pl-import` på en klon af `_ha` og en af `_hb`
(`placering-fixture.sql`, `placering-import.sql`). Kilden har allerede en fremmed slægt med to placeringer, skrevet før
importen med ceremoniens egne funktioner (`write_header_evidence` + `write_record_placement`, origin `migration`). S4
skriver to overskriftskørsler (seks og én overskrift) og placerer fire poster, heraf den unummererede
`record-3c9e2a1d-7b48-4f05-a6d2-91e8b7c40f53`, i to stamtavleskemaer på samme kilde.

| Tilfælde | Krav |
|---|---|
| `placering_under_import_groen` | `sammenlign.sql` grøn mellem `pl_foer` og `pl_efter`. |
| `placering_ingen_fremmed_aendring` | `uberoert.sql`: `UBEROERT_OK 0`; de fremmede placeringer står i før-snapshottet og har stadig kun deres v1-afgørelse (`migration`), og et afvist forsøg på den fremmede post (`RECORD_PLACEMENT_RECORD_NOT_IMPORT`) efterlod intet. Gruppe `placering` afviser desuden en importeret post rettet mod den fremmede slægts entry (`RECORD_PLACEMENT_ENTRY_NOT_IMPORT`) og kræver uændrede placeringer, afgørelser og hændelser. |
| `placering_writer_samme_total` | Samme TOTAL på de to baser med forskellige kilde-id'er og placerings-uuid'er; listens linjer (bl.a. 11 forekomster og 11 observationer: 4 poster + 7 overskrifter, 4 placeringer, 4 afgørelser), 7 `AUDITPAYLOAD`-linjer for `header_evidence` og 4 for `record_placement`, én med `record-placement:record-<uuid>`. |
| `placering_writer_byttet_opdages` | Samme import på en tredje klon, men p1 og p2 har byttet nummer og slægtled (`-v byttet=1`, rigtig writer): anden TOTAL, og kun placerings- og afgørelseslinjerne afviger (afgørelsens linje bærer placeringens stabile nøgle). |
| `placering_overskrift_tilhoersforhold_opdages` | En klon af writerens output, hvor p1's `header_ids.slaegtled` bagefter peger på den anden gyldige slægtledsobservation ved tegn 150: anden TOTAL end udgangspunktet, og kun p1's afgørelseslinje afviger. En mutant, der erstatter alle `overskrift_ids`-værdier med en konstant, skal gøre testen rød. |
| `placering_evidens_lukket` | En klon, hvor p1's afgørelse bagefter (replica) får en ukendt evidence-nøgle eller et ukendt niveau i `header_ids` (`INDHOLDSHASH_JSON_NOEGLE_UKENDT`) eller en tekst i stedet for en observations-uuid (`INDHOLDSHASH_JSON_UUID_RAA`), præcis ét fund hver. |

Ny regel: `private.source_record_placement_decision.evidence` har en lukket projektion (`import_kontrol.json_kolonne_regler`):
`rule_version` beholdes, `element_id` er en elementnøgle (`record-placement:<record_key>`, også `record-<uuid>`), og
`header_ids` har den nye regel `overskrift_ids`: et objekt med højst niveauerne `linje`, `slaegtled`, `kuld` og
`aegteskab`, hvis værdier er observations-uuid'er, der erstattes af observationens stabile nøgle
(`import_kontrol.overskrift_ids`). Uden den hashede afgørelseslinjen header-observationernes uuid'er, som afledes af
renditionens id (pr. base), så TOTAL afveg mellem `_hrp1` og `_hrp2` (rødt løb før reglen). Ceremoniens øvrige
evidence-nøgler (`basis`, `record_key`, `manifest_sha256`, …) har ingen regel: de står ikke i importens afgørelser, og
en sådan nøgle i en importafgørelse er et fund. Placeringens egen linje (`source_record_placement`) og overskrifternes
(`extraction_run`, `source_record_occurrence`, `source_observation`) havde allerede nøgleregler; kørslens `run_key` og
`input_sha256` (renditionens sha) er id-fri og hashes uændret. Payloaderne har kun én sha-nøgle med regel i forvejen
(`rendition_content_sha256`, `verbatim_sha256`); kvitteringerne `{status, occurrence_id, observation_id}` og `{status,
placement_id}` har uuid'er kun under nøgler på `_id`.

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
`sha256(jsonb::text)` (jsonb's tekstform ordner nøgler efter længde og bytes, uafhængigt af kollation; snapshottets
kolonnebillede fra L1a Task 4 bruger `kanonisk_sha` pr. kolonne), og
indholdskontrollen mod `after_sha256` bruger `private.creation_import_after_sha` som finalize. Fixturernes
`profile_sha256` bliver ved `private.reimport_canonical_json_sha256`, fordi skemaets CHECK kræver netop den.

`hjaelpere.sql` kører inde i scriptets transaktion: i `sammenlign.sql`, `indholdshash.sql` og `uberoert.sql` rulles den tilbage (de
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

`snapshot.sql` opdaterer planner-statistikken før commit. For ældre snapshots kan operatøren på kopien køre
`ANALYZE import_kontrol.snapshot;` før kontrollen, samt `ANALYZE import_kontrol.snapshot_kontrolraekke;` hvis tabellen findes.
Task 13 målte ca. 154.000 før- og 164.000 efterrækker. Uden frisk statistik blev RØRT afbrudt efter 9.292 s og ramte
120 s timeout ved gentagelse med autovacuum slået fra. Efter 1 s `ANALYZE` tog hele `uberoert.sql` 6 s. Snapshots tog
18 s og 90 s (ca. 318.000 rækker i tabellen efter det andet). Årsagen til forskellen er uafklaret. Med
rettelsen og autovacuum slået fra tog et tredje snapshot 21 s og `uberoert.sql` bagefter 5 s.

## Ende-til-ende (Task 12)

`bash tests/sql/test-import-ende-til-ende.sh <præfiks> [logmappe]` fra repo-roden (CI: writer-jobbet) kører hele kæden
med de rigtige værktøjer og writere: opdigtet afgørelsespakke (`e2e_pakke.py`) → `build_import_manifest.py` →
`apply_reimport.R --apply` (importstien: `red_begin_import_batch`, `set_element` før hvert writerkald,
`red_finalize_import_batch`) → snapshot/`sammenlign.sql` grøn og (fix-bølgen C4) `uberoert.sql` med `UBEROERT_OK 0` →
`indholdshash.sql` med samme TOTAL på to friske baser →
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

## Tilstand, skelet, audit og rundturen (L1b Task 18)

Task 18 beviser hele cyklussen på en syntetisk fixture, før nogen prod-DDL: skrevet, aktiveret, skjult, fortrudt, genåbnet,
genkørt og fortrudt igen. `bash tests/sql/test-import-rundtur.sh <præfiks>` fra repo-roden (CI: writer-jobbet) bygger
`<præfiks>_a` (bootstrap + `schema.sql` + `db-rls.sql`), kører `rundtur.sql` i én psql-session og derefter værktøjerne på
de gemte snapshots. Hver kontrol skriver `OK <navn>`; en rød kontrol skriver `TEST_FAILED: <navn> (<detalje>)`, og scriptet
slutter med exit 1.

| Trin | Hvad | Hvad der sammenlignes |
|---|---|---|
| S0 før | fixturen er indlæst | – |
| S1 skrevet | `ak_alt`: S3-skelet, S5-personer, ægtefælle, familie, accept, vielse, fakta | `TOTAL` (klasse slettes) |
| S2 aktiveret, S3 skjult | `ak_overgang` activate/hide | skelet S1 mod S2: kun `slaegt.status` |
| S4 fortrudt | `fo_fortryd` | tilstand S4 = S0; skelet S1 mod S4 |
| S5 genåbnet | `red_genaabn_import`, NY godkendelse for kørsel 2 (`rygrad_godkend`), hele S8 igen | `TOTAL` S5 = S1 med nye person-id'er |
| S6 fortrudt igen | `fo_fortryd` (den anden fortrydelse) | tilstand S6 = S0; skelet S4 mod S6 |

- **`tilstand.sql`** (`-v navn=<navn>`): pr. tabel i klasserne slettes, midlertidig og aldrig (afledte tabeller og de tre
  kontroltabeller undtaget) antal og sha over rækkerne uden de id-holdige kolonner (identity/sekvens-pk, uuid, FK, polymorfe
  id'er, id-referencer), tids- og cache-kolonner. Gemmer `import_kontrol.tilstand` (til diff) og sætter `:tilstand`.
  Sammenlignes kun i samme base før og efter (S0 mod S4); et id i en jsonb- eller tekstværdi står uændret. Mellem to
  kørsler (nye id'er) bruges `indholdshash.sql`.
- **`indholdshash.sql -v klasse=slettes`**: linjer og alle fund begrænses til klassen; skelet (kildelaget, fortolkninger)
  sammenlignes i `skelet.sql`, audit (`reimport_event` m.fl.) i `audit.sql`. Task 18 tilføjer nøglereglerne for `fact`,
  `assertion`, `citation`, `conclusion`, `relation`, `interpretation_promotion` (fortolkningens nøgle + regel + målets art og
  nøgle; `batch_id` er undtaget, evidensen indgår via en lukket jsonb-regel), personens persona-anker (en importeret
  ægtefælle uden eksterne id'er) og `=fortolkning_afloest` på fortolkninger (en genåbnet kørsels version 1 har samme
  indhold som den forrige kørsels, der overlever fortrydelsen). En samlet TOTAL uden `klasse` dækker stadig ikke skelet- og
  auditrækker med jsonb-nøgler uden regel (`basis`, fixturens `fixture`, payload-sha'er). Rækker i en uklassificeret tabel
  (klasse `ukendt`) filtreres aldrig væk af `klasse`: deres fund (`INDHOLDSHASH_TABEL_UKENDT`) står altid.
  **Kendt blind plet (`=fortolkning_afloest`):** komponenten er én bit (findes en afløsende version?). Er der tre eller flere
  kørsler, er kørsel 1's og kørsel 2's version-1-forslag ombyttelige i nøglen (begge `false`). En accept i kørsel 2, der
  fejlagtigt afløste kørsel 1's overlevende forslag i stedet for sit eget, giver derfor samme TOTAL og samme skelettal.
  Tvillingerne giver kun `INDHOLDSHASH_NOEGLE_TVETYDIG` (fail-closed), hvis en række i klassen slettes refererer dem. En
  robust nøgle ville bruge kørslen (`interpretation_key`-materialet med koersel), hvis den kan gøres id-fri.
- **`skelet.sql`** (`-v foer -v efter -v import_id [-v nyt=1]`): skeletrækker er kun ændret i `slaegt.status`; slettede
  skeletrækker er kun importens accept-versioner (accepteret, version over 1, `decision_evidence.family_id`, med observation og
  part) på fortrydelsens egen liste (`creation_import_fortrydelse_raekke`); nye skeletrækker kun med `nyt=1` og kun med en
  INSERT på skrivelisten i vinduet (genkørslens godkendelse, dispositioner og regelfortolkninger). Er en ny række en
  accept-version (læst fra den levende tabel), er den et fund, også med `nyt=1`: en genkørsels accept-versioner skal være
  fjernet igen af den anden fortrydelse (`skelet_s5_lig_s6_minus_accept`, `skelet_glemt_accept_version_opdages`).
- **`audit.sql`** (`-v foer -v efter`): ingen auditrække forsvinder; en eksisterende ændres kun i `reimport_authorization`
  (`status`, `consumed_at`) og `reimport_batch` (`status`, `finalized_at`, `observed_counts`); nye rækker tælles pr. tabel.
- **`uberoert.sql`**: en slettet fremmed række i en afledt tabel (`slaegtsnavn_karantaene`) er tilladt (se »Reventlow uberørt«).

Modbeviserne (en kontrol, der aldrig kan blive rød, er ingen test): `tilstand_aendring_aendrer_tilstand`,
`promotionsevidens_aendring_aendrer_total` og `indholdsnoegle_aendring_aendrer_total` ændrer én række i basen og viser, at
sammenligningen vender (og at en tilbageføring stiller den tilbage); `promotionsevidens_familiereference_aendrer_total`
(referencenøglen `family_id`), `persona_noegle_aendring_aendrer_total` (kun synlig gennem `=person_persona`) og
`promotionsevidens_ukendt_noegle_er_fund` (en evidensnøgle uden regel) dækker nøglereglerne; `klasse_filter_skjuler_ikke_ukendt_tabel`
viser, at `-v klasse` ikke kan skjule en uklassificeret tabel; for `skelet.sql`, `audit.sql` og `uberoert.sql`
ændres, slettes eller indsættes én række i en kopi af et snapshot (`skelet_aendring_opdages`,
`skelet_slettet_raekke_opdages`, `skelet_ny_raekke_opdages`, `audit_slettet_opdages`, `audit_aendring_opdages`,
`uberoert_ikke_afledt_slettet_afvist`).
