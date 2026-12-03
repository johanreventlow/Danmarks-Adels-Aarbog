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
`samme_total_paa_tvaers_af_kollation` (se nedenfor). (Tallene her er L0's; scriptets hoved har den aktuelle liste over
baser og tilfælde.) L1a Task 4 tilføjer klonerne `_ec` (af `_e`) og `_ub` (af `_a`) og tilfældene
`fremmed_cache_aendring_opdages`, `uberoert_nul_i_l1a`, `uberoert_cache_afvist_uden_tilladelse` og
`uberoert_tilladelsesliste` (se »Kolonnediffen« og »Reventlow uberørt« nedenfor).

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

Udskrift, sorteret efter tabel og pk:

```
FREMMED|<ÆNDRET|SLETTET>|<tabel>|<pk>|{<ændrede kolonner>}|<element>|<tilladt|afvist>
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
| `IMPORT_UBEROERT_AFVIGER` | En fremmed række, der ikke er tilladt. Nøgle `<tabel> <pk>`; detaljen: `kolonner {…}; uden tilladelse {…}; element …` (SLETTET: `rækken er slettet og kan ikke tillades`; manglende kolonnebillede: et fund med den forklaring). |
| `IMPORT_UBEROERT_TILLAD_UGYLDIG` | Tilladelsesfilen kan ikke læses (nøgle `fil <sti>`), eller en linje overholder ikke formatet (nøgle `linje <n>`: forkert antal felter, tom tabel, pk ikke et json-objekt, grund mangler, kolonnen er ikke cache). |
| `IMPORT_UBEROERT_VARIABEL_MANGLER`, `…_SNAPSHOT_MANGLER`, `…_IMPORT_UKENDT` | Kaldet er forkert (som `sammenlign.sql`). |

**Uden `tillad`** afvises enhver fremmed række (L1a). **Med `-v tillad=<fil>`** (L1b, spec §10.3: »kun en opregnet
liste over eksisterende personer, som importen peger på, må få ændret cache, og hver ændring forklares«) er en ÆNDRET
række tilladt, når hver ændret kolonne er opregnet som (tabel, pk, kolonne). En SLETTET række kan aldrig tillades.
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
importens første autorisation (som e2e'en og den anbefalede fremgangsmåde ovenfor gør), så står den som NY og er ikke
med.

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
- `uberoert_slettet_fremmed`: en fremmed `slaegtsnavn_karantaene`-række slettet → `AFVIGER` med `{*}`, også med en
  gyldig tilladelse.

Hver af de fail-closed-grene er vist rød ved en mutation af værktøjet (rapporten for Task 4).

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
Task 3) `*_by_name` (redaktørens navn, fx `decided_by_name`, `promoted_by_name`); projektion art `cache`; og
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
3. Slettede rækkers indhold og audit-rækkernes indhold indgår ikke (undtagen `reimport_event`'s payload, pkt. 2).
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
  `state_sha256`, `publication_state_sha256`: sha'er over id-holdig tilstand; `result_receipt`: writerens kvittering
  over rækker, der selv hashes, med row_sha256 over id'er og tidsstempler). **Fix-runde 1 (review I2):** en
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
  og prod ikke skal køres af samme redaktør. Det fjerner også writer-konstanter som `reimport writer` og `evidence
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
på `_id`/`_ids` (fx et array af person-id'er; `result_receipt` fjernes helt), kan projektionen ikke kende; ende-til-ende-testen med to baser fanger det for de klasser,
den kører. Tekst-FK'en `private.text_revision_reconciliation.revision_element_id` → `reimport_event` (art ingen) giver
stadig `INDHOLDSHASH_NOEGLEREGEL_MANGLER`, hvis en import skriver den. Uuid-kolonner uden FK (`stream_ref`,
`record_ref`) fjernes stadig.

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
