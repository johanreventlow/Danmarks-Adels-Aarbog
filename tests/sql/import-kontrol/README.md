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
| `snapshot.sql` | Øjebliksbillede `import_kontrol.snapshot(navn, tabel, pk, sha)` af alle relationer (relkind r/p) i `public`/`private` og skrivelistens grænse `import_kontrol.snapshot_graense(navn, max_write_id)`. Variabel: `navn`. |
| `sammenlign.sql` | Sammenligner to snapshots med importens listerækker i vinduet. Variabler: `foer`, `efter`, `import_id`. |
| `syntetisk-hjaelpere.sql`, `syntetisk-fixture.sql`, `syntetisk-import.sql` | Den syntetiske import med de rigtige writere, delt af `test-creation-import.sql` (gruppe syntetisk, ruller tilbage) og testen her (committer). |
| `test-*.sql` | Testens egne trin (committet fixture, import, replay, en batch der ændrer/sletter rækker fra før vinduet, efterladt batch). Kun på testscriptets engangsbaser. |

Testen: `bash tests/sql/test-import-sammenligning.sh <præfiks> [logmappe]` fra repo-roden (CI: writer-jobbet). Den
opretter og dropper kun `<præfiks>_t`, `_a`, `_u`, `_c`, `_m`, `_r`, `_f`, `_e`, `_e1`, `_e2`, `_s` og skriver
`OK <tilfælde>` for syv tilfælde. Hver gren køres mindst én gang: NY (alt_fundet), ÆNDRET med en rigtig writer på en
række fra før vinduet, SLETTET (testkonstruktion: importens egen række fra en tidligere batch slettes under
indstillingen), ÆNDRET uden diff (frem og tilbage), audit NY og audit ÆNDRET, nettoeffekt »ingen« lovlig og ulovlig,
samt alle indholds-, liste- og snapshotkoder (`aendret_slettet_audit`, `midlertidig_kun_paa_listen` m.fl.).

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
| `IMPORT_SAMMENLIGNING_KONTROLTABEL` | `private.creation_import`, `_batch` eller `_write` (ikke med i diffen) er vokset med andet end importens egne rækker, eller en eksisterende række er ændret (undtagen importens egen `creation_import`-række: status, updated_at). |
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
