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
  tjekker begge sæt, de 15 funktioners krop (md5), SECURITY DEFINER/INVOKER og search_path og operations-CHECK'ens
  eksakte mængde (de seksten gamle og de fire nye operationer).

De fire writere skriver kun under en import og kun på importens egne rækker (records, rendition, slægt og entries).
**En afbrudt import kan derfor kun genoptages i samme import** (samme `import_key`; `red_create_import` giver samme id).
En ny import oven på en halvt skrevet kæde afvises fail-closed med `STRUCTURE_SLAEGT_NOT_IMPORT`,
`RECORD_PERSONA_CREATE_RECORD_NOT_IMPORT`, `HEADER_EVIDENCE_RENDITION_NOT_IMPORT` eller
`RECORD_PLACEMENT_RECORD_NOT_IMPORT`/`_ENTRY_NOT_IMPORT` (PR 2-slutkontrol I2 og M7). Det gælder først, når en import
kører (PR 3 og senere); selve ceremonien skriver ingen import.

Den eneste `ALTER TABLE` sker inde i `ensure_reimport_operations`: CHECK'en droppes og genskabes. Begge sætninger tager
`ACCESS EXCLUSIVE` på `private.reimport_event`, og låsen holdes til `COMMIT` eller `ROLLBACK`. Derfor står kaldet
(`$import_evidens_operations$`) sidst i blokken, så låsen holdes kortest muligt. Blokkens driftvagt afviser før første
ændring, hvis CHECK'en hverken er `7ab5f377`'s seksten eller blokkens tyve operationer. Blokken sætter
`lock_timeout='2s'` og `statement_timeout='30s'` lokalt og nulstiller begge til sidst.

## Bindende rækkefølge og stopporte

1. Varsl andre sessioner.
2. Tjek merge-klar gren og prod-base.
3. Tag dump fra projektejerens shell.
4. Generalprøve på en kopi: katalog før → verify rød → blok 2× → verify grøn → seks grupper (fire writergrupper,
   røgtesten `slaegt_tekst` og acl) → fortryd-filen (katalog som før blokken) → blok igen (katalog som efter blokken;
   ændringen er præcis de 15 funktioner og CHECK'en) → fuld db-verify sidst.
5. På en frisk kopi: mål `ACCESS EXCLUSIVE`, tid og ventende sessioner (skrivehastigheden måles ikke; se §5).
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

Kort spor 2's DDL er i prod (§87) og er genlandet uændret i main (PR #631, merge `8b5a4856`). Grenen skal indeholde
den merge, så `schema.sql`, `db-migrations.sql` og `db-verify.sql` har kort spor 2's prod-DDL fra `7ab5f377`. Prods
SQL er `7ab5f377`: enhver anden DB-ændring i main siden §87 kræver en ny faktisk prod-base og en ny fuld generalprøve
og låsemåling. Stopportene er de to kommandoer i §1.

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
generalprøve.

Stopporte for genlandingen (kør efter `git fetch origin`):

```zsh
git merge-base --is-ancestor 8b5a4856 HEAD
git diff --exit-code 7ab5f377 origin/main -- schema.sql db-migrations.sql db-verify.sql db-rls.sql
```

- Første kommando: exit 0 (grøn) = grenen indeholder kort spor 2's merge (PR #631). Exit 1 (rød) = merge'en mangler på
  grenen; flet `origin/main` ind, før noget andet køres.
- Anden kommando: exit 0 og tom diff (grøn) = main har ingen DB-ændring ud over prods SQL (`7ab5f377`). Exit 1 med en
  diff (rød) = main har fået en DB-ændring, som prod ikke har; det kræver en ny prod-base og en ny fuld generalprøve og
  låsemåling.
- Ved rød i en af dem stopper projektejeren ceremonien. Ingen blind genkørsel eller fortsættelse.
- Målt 4/12 på HEAD `31dd18fd` (+ rettelserne): begge exit 0 (`origin/main` = `8b5a4856`, tom diff).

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

Kør præcis denne bevisrækkefølge **fra repo-roden** (grupperne og acl-gruppen læser filer i repoet, fx `db-verify.sql`
og blokken i `db-migrations.sql`). Fuld verify (`run-db-verify-disposable.sql`) står sidst, fordi den ændrer grants og
tilføjer hjælpefunktioner; en katalogsammenligning efter den er ugyldig.

1. Gem kopiens katalog før blokken:
   `psql -X -Atq -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f tests/sql/inspect-catalog-parity.sql > kat-foer.txt`.
2. Verify-enheden alene før blokken (filen fra §1):
   `psql -X -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f import-evidens-l1a-verify.sql`. Den skal fejle (exit 3) med
   `FEJL: import-evidens-l1a — public.red_apply_reimport_structure_create(uuid,text,jsonb) mangler`.
3. Blokken i én transaktion: `psql -X -1 -v ON_ERROR_STOP=1 -d ie_l1a_generalproeve -f import-evidens-l1a-blok.sql`.
4. Blokken en gang til med samme kommando. Anden kørsel skal være grøn og må ikke tilføje dubletter. Gem kataloget
   som `kat-blok.txt` (som i punkt 1).
5. Verify-enheden alene med kommandoen fra punkt 2. Den skal give exit 0 og præcis én
   `NOTICE: OK: import-evidens-l1a — …`.
6. Alle seks grupper. acl beviser, at verify-enheden bliver rød ved ACL-drift på de nye funktioner og de fire
   rammefunktioner, ved en operations-CHECK, der ikke er den eksakte mængde, og ved drift i krop, SECURITY eller
   search_path. `slaegt_tekst` er røgtesten af S2 og S3 på en slægtstekst under en import. Grupperne ruller tilbage:

   ```zsh
   for g in register struktur persona placering slaegt_tekst acl; do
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
   præcis én OK-linje. Kontrollér derefter, at blokkens ændring af kopiens katalog er præcis de 15 funktioner og
   operations-CHECK'en (16 nøgler):

   ```zsh
   diff kat-foer.txt kat-blok.txt | grep '^[<>]' | cut -c3- | cut -d'|' -f1-2 | LC_ALL=C sort -u
   ```

   Forventet, i denne rækkefølge:

   ```text
   con|private.reimport_event.reimport_event_operation_check
   fn|private.record_placement_plan(bigint,jsonb)
   fn|private.record_placement_preview(bigint,jsonb)
   fn|private.record_placement_semantik(jsonb)
   fn|private.validate_reimport_authorization_payload(jsonb,jsonb)
   fn|private.validate_reimport_writer_config(jsonb)
   fn|private.write_header_evidence_import(uuid,text,jsonb)
   fn|private.write_record_persona_create(uuid,text,jsonb)
   fn|private.write_record_placement_import(uuid,text,jsonb)
   fn|private.write_structure_create(uuid,text,jsonb)
   fn|red_apply_reimport_header_evidence(uuid,text,jsonb)
   fn|red_apply_reimport_record_persona_create(uuid,text,jsonb)
   fn|red_apply_reimport_record_placement(uuid,text,jsonb)
   fn|red_apply_reimport_structure_create(uuid,text,jsonb)
   fn|red_finalize_reimport(uuid)
   fn|red_reimport_batch_result(uuid,uuid)
   ```

   Opgraderingstesten kræver samme liste for ændringen på `7ab5f377`-basen. Derfor sammenlignes kopien med sig selv og
   ikke med en frisk `schema.sql`: en prod-restore er aldrig før sammenlignet med en frisk base, og historisk drift uden
   forbindelse til L1a ville give falsk rød uden vejledning (PR 2-slutkontrol M4). Pariteten mellem blokken og frisk
   `schema.sql` bevises i CI af opgraderingstesten på prods SQL-base.
10. Til sidst fuld verify i disposable-form:

    ```zsh
    PGDATABASE=ie_l1a_generalproeve psql -X -v ON_ERROR_STOP=1 \
      -f tests/sql/run-db-verify-disposable.sql
    ```

Notér den røde førfejl, bloktiderne, OK-linjerne, gruppernes OK-linjer, fortrydelsens resultat, de tre
katalogsammenligninger (fortryd = `kat-foer`, blok igen = `kat-blok`, nøglelisten) og fuld-verifys slutlinje.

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

Fra en tredje forbindelse til samme base. Målerollen skal være superbruger eller medlem af `pg_read_all_stats`;
ellers viser `pg_stat_activity` ikke de andre sessioners `application_name` og `wait_event_type`, og målingen er
ugyldig. Den første forespørgsel skal give `kan_maale = t`:

```sql
SELECT rolsuper OR pg_has_role(current_user,'pg_read_all_stats','member') AS kan_maale
  FROM pg_roles WHERE rolname=current_user;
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
         string_agg(coalesce(nullif(application_name,''),backend_type)||':'||pid::text, ', ' ORDER BY pid) AS sessioner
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
sessionlisten. Står der en `autovacuum worker` i `sessioner` (den venter også på låsen på `private.reimport_event`
efter en frisk restore), er rødt falsk rødt: vent, til autovacuum er færdig med tabellen (`pg_stat_progress_vacuum`
er tom), og gentag hele målingen på en ny restore. Slå ikke autovacuum fra. Når blokken committer, skal probe-læsningen afsluttes. Notér `\timing` for
`$import_evidens_operations$` (selve CHECK-udvidelsen) og hele blokken uden de 30 sekunders søvn. Rammer den 2 s
`lock_timeout` eller 30 s `statement_timeout`, er generalprøven rød.

## 5. Skrivehastighed: udgået (PR 2-slutkontrol I1)

Den tidligere måling (`UPDATE private.reimport_event SET after_sha256=after_sha256` før og efter blokken) kan ikke
køres som skrevet: `trg_reimport_event_append_only` afviser første række med `REIMPORT_EVENT_APPEND_ONLY`. Under
`SET LOCAL session_replication_role = replica` i en transaktion, der rulles tilbage, kan den køres (alle triggere på
tabellen er `ENABLE` uden `ALWAYS`, og CHECK'en evalueres stadig: en ukendt operation giver 23514). Målingen er
alligevel ikke meningsfuld, og trinnet er derfor fjernet. Målt 4/12 på en syntetisk base med 6000 opdigtede rækker
(prod har 5932, talt read-only 4/12), fem kørsler før (16 operationer) og fem efter (20):

| Kørsel | Før (ms) | Efter (ms) |
|---|---|---|
| 1 | 196-315, median 235 | 157-304, median 230 |
| 2 | 106-190, median 136 | 90-147, median 111 |

Spredningen inden for én serie (op til ±40 %) er større end forskellen mellem serierne, og efter er i begge kørsler
hurtigere end før. UPDATE'en måler tuplerne, WAL og indekserne, ikke CHECK'en: hele CHECK-valideringen over de 6000
rækker (`ADD CONSTRAINT` med 20 operationer) tog 4,5 ms. Fire ekstra tekstsammenligninger i en `= ANY` pr. række kan
ikke ses i en sådan måling, og trinnet ville kræve superbruger på kopien uden at kunne give en stopport. Den egentlige
driftrisiko ved CHECK-udvidelsen er låsen, og den måles i §4.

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
Kør verify-enheden alene bagefter (`psql -X -v ON_ERROR_STOP=1 "$DSN" -f import-evidens-l1a-verify.sql`, read-only):
den skal igen være rød med egen FEJL-kode. Funktions-md5, ACL, operations-CHECK, vocab og prædikater skal være
uændrede fra før prøven. Kør desuden §7 punkt 6's tælling før prøven, så der er et førtal.

### Kørsel

Efter et nyt, udtrykkeligt ja kører projektejeren samme script med `--jeg-mener-det`. Notér commit-tid og
operations-DO'ens tid. Ved 55P03, 57014, 40P01 eller anden fejl rulles hele transaktionen tilbage; stop, mål tilstanden
og afklar årsagen før en eventuel ny kørsel.

## 7. Efterkontrol

Kør read-only (fra projektejerens shell med `psql -X -v ON_ERROR_STOP=1 "$DSN"` eller via den read-only Supabase-MCP
`execute_sql`). Alle forespørgsler er afprøvet på en syntetisk base med blokken (4/12).

1. Verify-enheden alene: `psql -X -v ON_ERROR_STOP=1 "$DSN" -f import-evidens-l1a-verify.sql`. Exit 0 og præcis én
   `NOTICE: OK: import-evidens-l1a — …`.
2. ACL. Forventet: de seks `public.*` har `authenticated = t` og `f` i de tre andre kolonner; de ni `private.*` har `f`
   i alle fire.

   ```sql
   SELECT f AS funktion,
          has_function_privilege('authenticated',f,'EXECUTE') AS authenticated,
          has_function_privilege('anon',f,'EXECUTE') AS anon,
          has_function_privilege('service_role',f,'EXECUTE') AS service_role,
          EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                   WHERE p.oid=f::regprocedure AND a.grantee=0 AND a.privilege_type='EXECUTE') AS public
     FROM unnest(ARRAY[
       'public.red_apply_reimport_structure_create(uuid,text,jsonb)','public.red_apply_reimport_record_persona_create(uuid,text,jsonb)',
       'public.red_apply_reimport_header_evidence(uuid,text,jsonb)','public.red_apply_reimport_record_placement(uuid,text,jsonb)',
       'public.red_finalize_reimport(uuid)','public.red_reimport_batch_result(uuid,uuid)',
       'private.write_structure_create(uuid,text,jsonb)','private.write_record_persona_create(uuid,text,jsonb)',
       'private.record_placement_semantik(jsonb)','private.record_placement_plan(bigint,jsonb)',
       'private.record_placement_preview(bigint,jsonb)','private.write_header_evidence_import(uuid,text,jsonb)',
       'private.write_record_placement_import(uuid,text,jsonb)','private.validate_reimport_writer_config(jsonb)',
       'private.validate_reimport_authorization_payload(jsonb,jsonb)']) f
    ORDER BY f COLLATE "C";
   ```

3. Operations-CHECK'en. Forventet: én række med `t | t`.

   ```sql
   SELECT convalidated, pg_get_constraintdef(oid) = 'CHECK ((operation = ANY (''{activation,canonical_delta,clause_evidence,clause_revision,header_evidence,interpretation_proposal,legacy_migration,person_create,publication_identity,publication_persona,record_persona,record_persona_create,record_placement,relation_disposition,relation_person_create,relation_persona,reversal,source_evidence,source_text_revision,structure_create}''::text[])))' AS de_tyve
     FROM pg_constraint
    WHERE conrelid='private.reimport_event'::regclass AND conname='reimport_event_operation_check';
   ```

4. Vocab og prædikater. Forventet: én vocab-række og syv prædikater, alle `active` (event.divorce, lineage.adelsnavn,
   person.birth_name, person.cause_of_death, person.convent_entry, person.ennoblement, person.floruit).

   ```sql
   SELECT scheme, code, label FROM private.vocab WHERE scheme='observation_kind' AND code='slaegt_tekst';
   SELECT predicate, interpretation_kind, category, value_kind, status
     FROM private.interpretation_predicate WHERE introduced_in='trin7b-l1a' ORDER BY predicate COLLATE "C";
   ```

5. L0-klasserne. Forventet: 13 rækker, alle `skelet` undtagen `private.reimport_event` (`audit`).

   ```sql
   SELECT tabel, klasse FROM private.creation_import_tabelklasse()
    WHERE tabel IN ('slaegt','lineage','lineage_scheme','lineage_scheme_entry','lineage_scheme_entry_lineage',
                    'private.extraction_run','private.source_persona','private.source_persona_mention',
                    'private.source_record_occurrence','private.source_observation','private.source_record_placement',
                    'private.source_record_placement_decision','private.reimport_event')
    ORDER BY tabel COLLATE "C";
   ```

6. Ingen data fra DDL-ceremonien. Kør tællingen før prøven (§6) og igen nu; alle tal skal være ens. Kun
   vocab/prædikat-konfigurationen er data (punkt 4).

   ```sql
   SELECT 'person' AS tabel, count(*) FROM public.person
   UNION ALL SELECT 'family', count(*) FROM public.family
   UNION ALL SELECT 'family_member', count(*) FROM public.family_member
   UNION ALL SELECT 'fact', count(*) FROM public.fact
   UNION ALL SELECT 'relation', count(*) FROM public.relation
   UNION ALL SELECT 'assertion', count(*) FROM public.assertion
   UNION ALL SELECT 'narrative', count(*) FROM public.narrative
   UNION ALL SELECT 'slaegt', count(*) FROM public.slaegt
   UNION ALL SELECT 'source_record', count(*) FROM private.source_record
   UNION ALL SELECT 'source_observation', count(*) FROM private.source_observation
   UNION ALL SELECT 'source_persona', count(*) FROM private.source_persona
   UNION ALL SELECT 'source_record_placement', count(*) FROM private.source_record_placement
   UNION ALL SELECT 'reimport_event', count(*) FROM private.reimport_event
   UNION ALL SELECT 'creation_import_write', count(*) FROM private.creation_import_write
    ORDER BY 1;
   ```

7. Kør Supabase `get_advisors` for security og performance, før og efter. Forventet (PR 2-slutkontrol M3): præcis fire
   nye forekomster af den kendte lint `authenticated_security_definer_function_executable`, én for hver ny
   `public.red_apply_reimport_*` (alle eksisterende `red_*` står allerede dér, get_advisors security 4/12). Ingen nye
   lint-typer, ingen ændret alvorlighed og ingen nye fund på andre objekter. Et uventet fund efter COMMIT er stopport
   for import, ikke for læserne: notér det, meld vinduet ikke lukket, og afgør med projektejeren enten fortrydelsen
   (afsnittet Fortryd, efter separat generalprøve og nyt ja) eller en opfølgende, reviewet blok. Kør ingen L1a-import,
   før det er afgjort.

Registrér i `docs/database-current-state.md` §`<tildeles ved ceremonien>`: base-commit, blokhash, dump- og age-hash,
rød førverify, generalprøve, låsetid, ventende sessioner, prod-prøve, commit-tid, verify-OK, ACL, før/efter-tællingen
og advisors (skrivehastigheden måles ikke; §5). Opdatér changelog og meld DDL-vinduet lukket.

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
vindue. Låsemålingen for fortrydelsen (PR 2-slutkontrol M5) foregår som §4, men på en frisk restore af et dump taget
**efter** blokken (så kopien har L1a-tilstanden, og fortrydelsens vagter er grønne). Låsen tages af
`ALTER TABLE … DROP/ADD CONSTRAINT` sidst i filen:

```zsh
createdb ie_l1a_fortryd_laas
pg_restore --no-owner -d ie_l1a_fortryd_laas "$D_EFTER"
psql -X -v ON_ERROR_STOP=1 -d ie_l1a_fortryd_laas -c 'ANALYZE'
{ printf '\\timing on\n'; cat docs/runbooks/2026-12-04-import-evidens-l1a-fortryd.sql; echo 'SELECT pg_sleep(30);'; } \
  > import-evidens-l1a-fortryd-laas.sql
PGAPPNAME=ie_l1a_laasmaaling psql -X -1 -v ON_ERROR_STOP=1 -d ie_l1a_fortryd_laas \
  -f import-evidens-l1a-fortryd-laas.sql &
```

Start derefter proben og kør §4's to forespørgsler med `-d ie_l1a_fortryd_laas`. Samme krav: `kan_maale = t`,
`bestaaet = t`, ingen `timeout` (2 s/30 s) og ingen fremmed ventende session. Notér `\timing` for de to
`ALTER TABLE` og hele filen uden søvnen. Bagefter skal kopiens katalog være byte-identisk med `kat-foer.txt` fra §3.
(Afprøvet 4/12 på en syntetisk `7ab5f377`-base med blokken: `bestaaet = t`, katalog efter fortryd = før blokken.) Ingen tabeller droppes, og der er ingen persondata fra selve blokken at slette eller restore. Efter fortrydelsen:
`NOTIFY pgrst, 'reload schema'`; verify-enheden skal være rød med
`FEJL: import-evidens-l1a — public.red_apply_reimport_structure_create(uuid,text,jsonb) mangler`, kataloget matche
`7ab5f377`, og advisors genkøres.
