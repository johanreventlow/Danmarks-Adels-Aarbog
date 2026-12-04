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
- genfastsætter ACL: de fire nye `red_apply_reimport_*` og de to erstattede offentlige rammefunktioner
  (`red_finalize_reimport`, `red_reimport_batch_result`) kan kun kaldes af `authenticated`; private funktioner (også de
  to erstattede `validate_reimport_*`) er lukket for PUBLIC, `anon`, `authenticated` og `service_role`. Verify-enheden
  tjekker begge sæt og operations-CHECK'ens eksakte mængde (de seksten gamle og de fire nye operationer).

Den eneste `ALTER TABLE` sker inde i `ensure_reimport_operations`: CHECK'en droppes og genskabes. Begge sætninger tager
`ACCESS EXCLUSIVE` på `private.reimport_event`, og låsen holdes til `COMMIT` eller `ROLLBACK`. Blokken sætter
`lock_timeout='2s'` og `statement_timeout='30s'` lokalt og nulstiller begge til sidst.

## Bindende rækkefølge og stopporte

1. Varsl andre sessioner.
2. Tjek merge-klar gren og prod-base.
3. Tag dump fra projektejerens shell.
4. Generalprøve på en kopi: katalog før → verify rød → blok 2× → verify grøn → fem grupper (fire writergrupper og acl)
   → fortryd-filen (katalog som før blokken) → blok igen (katalog som efter blokken) → fuld db-verify sidst.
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

Kør præcis denne bevisrækkefølge. Fuld verify (`run-db-verify-disposable.sql`) står sidst, fordi den ændrer grants og
tilføjer hjælpefunktioner; en katalogsammenligning efter den er ugyldig.

1. Gem kopiens katalog før blokken:
   `psql -X -Atq -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f tests/sql/inspect-catalog-parity.sql > kat-foer.txt`.
2. Verify-enheden før blokken. Den skal fejle med `FEJL: import-evidens-l1a …`.
3. Blokken i én transaktion: `psql -X -1 -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f import-evidens-l1a-blok.sql`.
4. Blokken en gang til med samme kommando. Anden kørsel skal være grøn og må ikke tilføje dubletter. Gem kataloget
   som `kat-blok.txt` (som i punkt 1).
5. Verify-enheden. Den skal give præcis én `NOTICE: OK: import-evidens-l1a — …`.
6. Alle fem grupper (acl beviser, at verify-enheden bliver rød ved ACL-drift på de nye funktioner og de fire
   rammefunktioner og ved en operations-CHECK, der ikke er den eksakte mængde). Grupperne ruller tilbage:

   ```zsh
   for g in register struktur persona placering acl; do
     psql -X -v ON_ERROR_STOP=1 -v gruppe="$g" -d ie_l1a_generalproeve \
       -f tests/sql/test-import-evidens.sql
   done
   ```

7. Fortrydelsen (opgraderingstesten automatiserer den på en prod-formet base):
   `psql -X -1 -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql`.
   Den skal være grøn; kataloget skal være byte-identisk med `kat-foer.txt` (`cmp`), og verify-enheden skal igen være
   rød med `FEJL: import-evidens-l1a — public.red_apply_reimport_structure_create(uuid,text,jsonb) mangler`.
8. Fortryd-filen en gang til: den skal afvise med `IMPORT_EVIDENS_FORTRYD_IKKE_DEPLOYET` og intet ændre.
9. Blokken igen (punkt 3): grøn; kataloget skal være byte-identisk med `kat-blok.txt`, og verify-enheden giver igen
   præcis én OK-linje. Sammenlign nu `kat-blok.txt` med en frisk base fra den samme merge-klare `schema.sql` via
   `tests/sql/check-catalog-parity.sh` (opgraderingstesten automatiserer denne sammenligning).
10. Til sidst fuld verify i disposable-form:

    ```zsh
    PGDATABASE=ie_l1a_generalproeve psql -X -v ON_ERROR_STOP=1 \
      -f tests/sql/run-db-verify-disposable.sql
    ```

Notér den røde førfejl, bloktiderne, OK-linjerne, gruppernes OK-linjer, fortrydelsens resultat, de tre
katalogsammenligninger og fuld-verifys slutlinje.

## 4. Låsemåling på en frisk kopi

Brug en ny restore, hvor blokken ikke har kørt, så målingen er prod-kørslens første kørsel (ikke en genkørsel med
varme cacher og allerede udvidet CHECK).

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
  -- Alle sessioner i basen, der venter på en lås (blokeret af bloksessionen eller af noget andet).
  SELECT count(*) FILTER (WHERE application_name='ie_l1a_ventevagt'
                            AND pg_blocking_pids(pid) && ARRAY(SELECT pid FROM b)) AS probe,
         count(*) FILTER (WHERE application_name IS DISTINCT FROM 'ie_l1a_ventevagt') AS oevrige,
         count(*) AS ventende,
         string_agg(application_name||':'||pid::text, ', ' ORDER BY pid) AS sessioner
    FROM pg_stat_activity
   WHERE datname=current_database() AND wait_event_type='Lock' AND pid<>pg_backend_pid()
)
SELECT (SELECT count(*) FROM b) AS bloksessioner,l.ax,w.probe,w.oevrige,w.ventende,w.sessioner,
       ((SELECT count(*) FROM b)=1 AND l.ax=1 AND w.probe=1 AND w.oevrige=0 AND w.ventende=1) AS bestaaet
  FROM l CROSS JOIN w;
```

`bestaaet` skal være `t`: præcis én bloksession, én tildelt `AccessExclusiveLock` på
`private.reimport_event`, præcis én ventende session, og den er proben `ie_l1a_ventevagt`, blokeret af bloksessionen.
En fremmed ventende session (`oevrige>0`) eller en manglende probe gør målingen ugyldig, også maskinelt. Notér
sessionlisten. Når blokken committer, skal probe-læsningen afsluttes. Notér `\timing` for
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
2. ACL for de fire `public.red_apply_reimport_*` og for `red_finalize_reimport`/`red_reimport_batch_result`:
   `authenticated` har EXECUTE; PUBLIC, `anon` og `service_role` har ikke. De syv private writer-/planfunktioner og de
   to `validate_reimport_*` har ingen klient-EXECUTE.
3. `reimport_event_operation_check` er valideret og er præcis de tyve operationer (de seksten fra før og de fire nye).
4. `slaegt_tekst` og de syv prædikater findes præcis som verify-enheden forventer.
5. De relevante L0-klasser er `skelet`, og `private.reimport_event` er `audit`.
6. Ingen person-, familie-, fakta-, relation-, narrative-, source-record-, persona- eller placement-række er oprettet
   af DDL-ceremonien. Kun vocab/prædikat-konfigurationen er data.
7. Kør Supabase `get_advisors` for security og performance. Nye fund eller ændret alvorlighed er stopport.

Registrér i `docs/database-current-state.md` §`<tildeles ved ceremonien>`: base-commit, blokhash, dump- og age-hash,
rød førverify, generalprøve, låsetid, ventende sessioner, skrivehastighed, prod-prøve, commit-tid, verify-OK, ACL og
advisors. Opdatér changelog og meld DDL-vinduet lukket.

## Fortryd

Fortrydelsen er den transaktionelle fil `docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql` (ingen
BEGIN/COMMIT; køres med `psql -X -1 -v ON_ERROR_STOP=1 -f …` eller `supabase-write` `apply_migration`, ikke
`execute_sql`). Kør den kun efter en separat generalprøve på en kopi (§3, punkt 7-9, på en kopi af prod, hvor blokken står) og projektejerens ja.
`tests/sql/test-import-evidens-upgrade.sh` prøver den: blok → fortryd → katalog og funktions-md5/ACL byte-identiske med
basen før blokken → fortryd igen afvist → blok igen = samme katalog og md5 som efter blokken.

Før første ændring kræver filen den eksakte L1a-eftertilstand og afviser ellers med `IMPORT_EVIDENS_FORTRYD_DRIFT`
(SQLSTATE 55000, intet ændret):

- alle blokkens 15 funktioner har præcis blokkens krop (md5 af `prosrc`), og `ensure_reimport_operations` har
  `7ab5f377`'s fulde definition;
- de 15 har præcis blokkens klient-ACL: kun `authenticated` på de seks offentlige, ingen klientrolle på de ni private;
- `reimport_event_operation_check` er præcis blokkens tyve operationer;
- ingen anden funktion i public/private nævner en af de elleve funktioner, filen dropper.

Har en senere blok ændret en af rammefunktionerne, deres ACL eller operationsmængden, ville filen skrive `7ab5f377`'s
tilstand hen over den; byg i så fald en ny fortrydelse oven på den nye tilstand. Filen afviser desuden med
`IMPORT_EVIDENS_FORTRYD_I_BRUG`, hvis L1a er brugt: en `reimport_event`-række med en af de fire operationer, en
autorisation eller batch, hvis forventede tællinger nævner dem, en writerprofil med `writer_kind` (en strukturprofil
ville bryde den gamle `validate_reimport_writer_config`, som profilernes CHECK kalder), en `source_observation` med
`slaegt_tekst` eller en fortolkning på et af de syv prædikater. En import har så skrevet evidens og audit, som de nye
funktioner er nødvendige for, og en simpel DDL-fortrydelse er ikke tilladt. Er blokken ikke deployet, afviser filen med
`IMPORT_EVIDENS_FORTRYD_IKKE_DEPLOYET`, så en anden kørsel fejler rent.

Derefter, i samme transaktion:

1. de fire rammefunktioner genskabes ordret fra `7ab5f377`'s `db-migrations.sql` (sidste definitioner) med samme ACL
   som før blokken;
2. de fire offentlige `red_apply_reimport_*` og de syv private writer-/planfunktioner droppes (ingen CASCADE);
3. `reimport_event_operation_check` genskabes som de seksten operationer fra før blokken, i samme form som
   `ensure_reimport_operations` skriver.

Vocab-rækken `observation_kind.slaegt_tekst` og de syv `introduced_in='trin7b-l1a'`-prædikater bliver bevidst stående:
begge tabeller er append-only (`trg_vocab_append_only`, `trg_interpretation_predicate_mutation`), og filen slår ingen
trigger fra og bruger ikke `session_replication_role`. Rækkerne er konfigurationsdata uden writer (ingen
promotionsregel; L1a's writere er droppet), de er ikke en del af katalogpariteten, og blokken godtager dem uændret ved
en ny kørsel. Skal de fjernes, sker det i en særskilt, reviewet ceremoni.

Punkt 3 tager igen `ACCESS EXCLUSIVE` på `private.reimport_event`; fortrydelsen kræver samme låsemåling og et roligt
vindue. Ingen tabeller droppes, og der er ingen persondata fra selve blokken at slette eller restore. Efter fortrydelsen:
`NOTIFY pgrst, 'reload schema'`; verify-enheden skal være rød med
`FEJL: import-evidens-l1a — public.red_apply_reimport_structure_create(uuid,text,jsonb) mangler`, kataloget matche
`7ab5f377`, og advisors genkøres.
