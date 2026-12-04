# Runbook: prod-ceremoni for 7b L1a import-evidens

Grundlag: `docs/superpowers/plans/2026-12-03-7b-l1a-evidens.md`, Task 8. DDL er blokken
`-- BEGIN import-evidens-l1a` … `-- END import-evidens-l1a` sidst i `db-migrations.sql`. Verify-enheden er
`-- BEGIN-VERIFY import-evidens-l1a` … `-- END-VERIFY import-evidens-l1a` i `db-verify.sql`. Opgraderingstesten er:

```zsh
bash tests/sql/test-import-evidens-upgrade.sh <rent-lokalt-præfiks> 7ab5f377
```

`7ab5f377` er kort spor 2's prod-DDL fra 4/12 §87 (DB-filerne er byte-identiske med `4d579a2a`), hvor sidste blok er
`kort-spor2-koordinater`. Testen kan først køres, når den blok er tilbage i main og flettet ind på L1a-grenen.

Blokken opretter ingen tabeller og skriver ingen persondata. Den:

- udvider `private.reimport_event`'s operations-CHECK med `structure_create`, `record_persona_create`,
  `header_evidence` og `record_placement` via `private.ensure_reimport_operations`;
- erstatter fire eksisterende rammefunktioner og opretter fire offentlige `red_apply_reimport_*`-writere samt deres
  private writere/planhjælpere;
- indsætter konfigurationsdata: vocab-rækken `observation_kind.slaegt_tekst` og syv prædikater;
- genfastsætter ACL: de fire nye `red_apply_reimport_*` kan kun kaldes af `authenticated`; private funktioner er
  lukket for PUBLIC, `anon`, `authenticated` og `service_role`.

Den eneste `ALTER TABLE` sker inde i `ensure_reimport_operations`: CHECK'en droppes og genskabes. Begge sætninger tager
`ACCESS EXCLUSIVE` på `private.reimport_event`, og låsen holdes til `COMMIT` eller `ROLLBACK`. Blokken sætter
`lock_timeout='2s'` og `statement_timeout='30s'` lokalt og nulstiller begge til sidst.

## Bindende rækkefølge og stopporte

1. Varsl andre sessioner.
2. Tjek merge-klar gren og prod-base.
3. Tag dump fra projektejerens shell.
4. Generalprøve på en kopi: verify rød → blok 2× → verify grøn → fire writergrupper → fuld db-verify.
5. På en frisk kopi: mål `ACCESS EXCLUSIVE`, tid og ventende sessioner; mål skrivehastighed før/efter.
6. Prod-prøve med `--proeve` (rulles tilbage).
7. Prod-kørsel med `--jeg-mener-det` efter projektejerens nye ja.
8. Efterkontrol, advisors og dokumentation i `docs/database-current-state.md` §`<tildeles ved ceremonien>`.

Stop ved enhver uventet katalogforskel, ACL-forskel, ventende fremmed session, timeout, deadlock, ukendt driftfejl eller
anden blokhash end den generalprøvede. Ingen blind genkørsel.

## Forudsætninger og varsling

- Kort spor 2 er tilbage i main uændret og flettet ind på den merge-klare L1a-gren.
- CI er grøn, herunder opgraderingstesten fra `7ab5f377`.
- Blokken står sidst i `db-migrations.sql`; dens hash er målt på den merge-klare gren.
- L0-objekterne `private.creation_import`, `private.creation_import_batch` og `private.creation_import_write` findes i
  prod. Blokkens egen driftvagt afviser manglende forudsætninger og ukendte kroppe før første ændring.
- Ingen redaktionel skrivning eller import kører under prøve/DDL. Almindelige læsere berøres kun, hvis de læser
  `private.reimport_event`; redaktionelle/importsessioner er den reelle konfliktflade.
- Hvert prod-skridt kræver projektejerens udtrykkelige ja. Skrivning udføres kun fra projektejerens shell.

Før generalprøven: find alle aktive sessioner, der arbejder i DB-filerne eller mod prod, og send:

> 7b L1a import-evidens: DDL-vindue begynder. Ingen ændringer i schema.sql, db-migrations.sql, db-rls.sql eller
> db-verify.sql og ingen prod-skrivninger, før vinduet meldes lukket.

Vinduet meldes først lukket efter efterkontrol og advisors eller efter en fuldt rullet tilbage afbrydelse.

### Bindende genlandingsforudsætning: kort spor 2 (#626)

Kort spor 2's DDL er i prod (§87), men mangler midlertidigt i main og dermed i grenens `schema.sql`. Ceremonien,
upgrade-testen og katalogpariteten må derfor ikke bruges som bevis, før `kort-spor2-koordinater` er genlandet uændret i
main og flettet ind på denne gren. Efter fletningen skal `schema.sql`, `db-migrations.sql` og `db-verify.sql` indeholde
kort spor 2's prod-DDL fra `7ab5f377`; enhver anden DB-ændring siden §87 kræver en ny faktisk prod-base og en ny fuld
generalprøve, låsemåling og skrivehastighedsmåling.

## 1. Tjek gren, base og blok

```zsh
git status --short
git show -s --oneline 7ab5f377
test "$(tail -1 db-migrations.sql)" = '-- END import-evidens-l1a'
awk '$0=="-- BEGIN import-evidens-l1a"{p=1} p{print} $0=="-- END import-evidens-l1a"{p=0}' \
  db-migrations.sql > import-evidens-l1a-blok.sql
awk '$0=="-- BEGIN-VERIFY import-evidens-l1a"{p=1} p{print} $0=="-- END-VERIFY import-evidens-l1a"{p=0}' \
  db-verify.sql > import-evidens-l1a-verify.sql
shasum -a 256 import-evidens-l1a-blok.sql
```

Notér commit og blokhash. Hashen bindes til generalprøve, prod-prøve, kørsel og den nye §. En ændret hash kræver ny
generalprøve. Sammenhold desuden `origin/main` med `7ab5f377` for DB-filerne og bekræft den uændrede genlanding. Nye
prod-DDL-ændringer betyder stop og ny base.

## 2. Dump — kun fra projektejerens shell

Brug samme krypterede, projektejerkontrollerede dump-procedure som ved de foregående ceremonier. Eksempel på formen:

```zsh
mkdir -p ~/.private/import-evidens-l1a && chmod 700 ~/.private/import-evidens-l1a
D=~/.private/import-evidens-l1a/daa-prod-$(date -u +%Y%m%dT%H%M%SZ)-foer.dump
pg_dump -Fc --no-owner "$DSN" -f "$D" && chmod 600 "$D"
shasum -a 256 "$D"
age -r "$AGE_MODTAGER" -o "$D.age" "$D"
shasum -a 256 "$D.age"
```

Sessionen rører ikke dumpmappen. Notér filstørrelse og begge hashes i §`<tildeles ved ceremonien>`. Dumpet indeholder
levende persondata og må aldrig lægges i repo, testlog eller rapport.

## 3. Generalprøve på kopi

Gendan dumpet til en lokal engangsbase og kør `ANALYZE`. Brug et rent lokalt basenavn.

```zsh
createdb ie_l1a_generalproeve
pg_restore --no-owner -d ie_l1a_generalproeve "$D"
psql -X -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -c 'ANALYZE'
```

Kør præcis denne bevisrækkefølge:

1. Verify-enheden før blokken. Den skal fejle med `FEJL: import-evidens-l1a …`.
2. Blokken i én transaktion: `psql -X -1 -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f import-evidens-l1a-blok.sql`.
3. Blokken en gang til med samme kommando. Anden kørsel skal være grøn og må ikke tilføje dubletter.
4. Verify-enheden. Den skal give præcis én `NOTICE: OK: import-evidens-l1a — …`.
5. Alle fire grupper:

   ```zsh
   for g in register struktur persona placering; do
     psql -X -v ON_ERROR_STOP=1 -v gruppe="$g" -d ie_l1a_generalproeve \
       -f tests/sql/test-import-evidens.sql
   done
   ```

6. Fuld verify i disposable-form:

   ```zsh
   PGDATABASE=ie_l1a_generalproeve psql -X -v ON_ERROR_STOP=1 \
     -f tests/sql/run-db-verify-disposable.sql
   ```

Notér den røde førfejl, begge bloktider, OK-linjen, gruppernes OK-linjer og fuld-verifys slutlinje. Kør desuden
`tests/sql/inspect-catalog-parity.sql` og sammenlign med en frisk base fra den samme merge-klare `schema.sql` via
`tests/sql/check-catalog-parity.sh` (opgraderingstesten automatiserer denne sammenligning).

## 4. Låsemåling på en frisk kopi

Brug en ny restore, hvor blokken ikke har kørt; ellers returnerer `ensure_reimport_operations` uden `ALTER`, og målingen
beviser intet.

```zsh
createdb ie_l1a_laas
pg_restore --no-owner -d ie_l1a_laas "$D"
psql -X -v ON_ERROR_STOP=1 -d ie_l1a_laas -c 'ANALYZE'
{ printf '\\timing on\n'; cat import-evidens-l1a-blok.sql; echo 'SELECT pg_sleep(30);'; } > import-evidens-l1a-laas.sql
PGAPPNAME=ie_l1a_laasmaaling psql -X -1 -v ON_ERROR_STOP=1 -d ie_l1a_laas \
  -f import-evidens-l1a-laas.sql &
```

Mens bloksessionen sover, start fra en anden terminal en bevidst ventende læsning:

```zsh
PGAPPNAME=ie_l1a_ventevagt psql -X -v ON_ERROR_STOP=1 -d ie_l1a_laas \
  -c 'SELECT count(*) FROM private.reimport_event' &
```

Fra en tredje forbindelse til samme base:

```sql
WITH b AS (
  SELECT pid FROM pg_stat_activity
   WHERE datname=current_database() AND application_name='ie_l1a_laasmaaling'
), l AS (
  SELECT count(*) FILTER (WHERE granted AND mode='AccessExclusiveLock') AS ax
    FROM pg_locks WHERE relation='private.reimport_event'::regclass
      AND pid IN (SELECT pid FROM b)
), w AS (
  SELECT count(*) AS ventende,
         string_agg(application_name||':'||pid::text, ', ' ORDER BY pid) AS sessioner
    FROM pg_stat_activity
   WHERE datname=current_database() AND wait_event_type='Lock'
     AND pg_blocking_pids(pid) && ARRAY(SELECT pid FROM b)
)
SELECT (SELECT count(*) FROM b) AS bloksessioner,l.ax,w.ventende,w.sessioner,
       ((SELECT count(*) FROM b)=1 AND l.ax=1 AND w.ventende>=1) AS bestaaet
  FROM l CROSS JOIN w;
```

`bestaaet` skal være `t`: præcis én bloksession, én tildelt `AccessExclusiveLock` på
`private.reimport_event`, og den bevidste probe skal stå som ventende. Der må ikke være andre ventende sessioner;
notér sessionlisten. Når blokken committer, skal probe-læsningen afsluttes. Notér `\timing` for
`$import_evidens_operations$` (selve CHECK-udvidelsen) og hele blokken uden de 30 sekunders søvn. Rammer den 2 s
`lock_timeout` eller 30 s `statement_timeout`, er generalprøven rød.

## 5. Skrivehastighed på kopi

Mål den tabel, hvis CHECK udvides. På en frisk restore med mindst én `private.reimport_event`-række køres tre gange
før blokken og tre gange efter blokken:

```sql
\timing on
SELECT count(*) AS event_raekker FROM private.reimport_event;
BEGIN;
UPDATE private.reimport_event SET after_sha256=after_sha256;
ROLLBACK;
```

Hver `UPDATE n` skal have `n=event_raekker` og `n>0`; ellers er målingen ugyldig. Notér median og spredning før/efter.
En efter-median mere end 10 % over før-medianen uden tilsvarende spredning er stopport og skal forklares, før prod.
Skrivningerne rulles tilbage; ingen bogtekst eller rigtige data kopieres til filer.

## 6. Prod-scriptets kontrakt, prøve og kørsel

Controlleren forbereder et engangsscript i jobbets midlertidige mappe; projektejeren kører det fra egen shell. Scriptet:

- udtrækker selv blok og verify-enhed fra den merge-klare gren;
- har den generalprøvede blokhash hardkodet og afviser før forbindelse ved afvigelse;
- kræver præcis ét af `--proeve` og `--jeg-mener-det`;
- kører blok og verify i samme session med `ON_ERROR_STOP`;
- bruger `BEGIN` + blok + verify + `ROLLBACK` for `--proeve`;
- bruger `BEGIN` + blok + verify + `COMMIT` for `--jeg-mener-det`;
- sender `NOTIFY pgrst, 'reload schema'` efter commit og udskriver sætnings- og total tid.

### Prøve

Efter nyt ja kører projektejeren `--proeve`. Forventet: driftvagt grøn, verify grøn inde i transaktionen, rollback.
Kør verify-enheden alene bagefter: den skal igen være rød med egen FEJL-kode. Funktions-md5, ACL, operations-CHECK,
vocab og prædikater skal være uændrede fra før prøven.

### Kørsel

Efter et nyt, udtrykkeligt ja kører projektejeren samme script med `--jeg-mener-det`. Notér commit-tid og
operations-DO'ens tid. Ved 55P03, 57014, 40P01 eller anden fejl rulles hele transaktionen tilbage; stop, mål tilstanden
og afklar årsagen før en eventuel ny kørsel.

## 7. Efterkontrol

Kør read-only:

1. Verify-enheden alene: præcis én OK-linje.
2. ACL for de fire `public.red_apply_reimport_*`: `authenticated` har EXECUTE; PUBLIC, `anon` og `service_role` har
   ikke. De syv private writer-/planfunktioner har ingen klient-EXECUTE.
3. `reimport_event_operation_check` er valideret og indeholder de fire nye operationer.
4. `slaegt_tekst` og de syv prædikater findes præcis som verify-enheden forventer.
5. De relevante L0-klasser er `skelet`, og `private.reimport_event` er `audit`.
6. Ingen person-, familie-, fakta-, relation-, narrative-, source-record-, persona- eller placement-række er oprettet
   af DDL-ceremonien. Kun vocab/prædikat-konfigurationen er data.
7. Kør Supabase `get_advisors` for security og performance. Nye fund eller ændret alvorlighed er stopport.

Registrér i `docs/database-current-state.md` §`<tildeles ved ceremonien>`: base-commit, blokhash, dump- og age-hash,
rød førverify, generalprøve, låsetid, ventende sessioner, skrivehastighed, prod-prøve, commit-tid, verify-OK, ACL og
advisors. Opdatér changelog og meld DDL-vinduet lukket.

## Fortryd

Fortryd kun efter separat generalprøve og projektejerens ja. Den er kun sikker, før nogen 7b-import har brugt de nye
operationer. Blokken har ikke skrevet persondata, men en senere import kan have skrevet evidens og audit, som de nye
funktioner er nødvendige for; i så fald er en simpel DDL-fortrydelse ikke tilladt.

En fuld DDL-fortrydelse skal i én anmeldt ceremoni:

1. genskabe de fire erstattede funktioner fra den verificerede `7ab5f377`-base og genfastsætte deres gamle ACL;
2. droppe de fire offentlige `red_apply_reimport_*` og de syv private writer-/planfunktioner;
3. fjerne de syv `introduced_in='trin7b-l1a'`-prædikater og vocab-rækken `slaegt_tekst` gennem en særskilt reviewet
   sti, der respekterer prædikatkatalogets mutationsvagt;
4. genskabe `reimport_event_operation_check` uden de fire L1a-operationer.

Punkt 4 tager igen `ACCESS EXCLUSIVE` på `private.reimport_event`; fortrydelsen kræver samme låsemåling og et roligt
vindue. Ingen tabeller droppes, og der er ingen persondata fra selve blokken at slette eller restore. Efter fortrydelse
skal verify-enheden være rød med egen FEJL-kode, kataloget matche `7ab5f377`, og advisors genkøres.
