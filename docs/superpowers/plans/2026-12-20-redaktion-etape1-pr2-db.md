# Redaktionen, etape 1, PR 2 (database) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Databasen kan vise en posts fulde historik i almindelige værdier, binde en gemt ændring til klientens handling, nægte at slette bogens udsagn (men lade redaktionens egne ejerforhold trækkes tilbage) og afvise en ændring af sted eller gods, der er ændret imens.

**Architecture:** Én navngiven blok `redaktion-etape1` sidst i `db-migrations.sql`, bygget op opgave for opgave, så en CI-bygget base (schema → migrations → rls) er grøn efter hver opgave. Historikken udledes ved læsning af `change_event` gennem private hjælpere; de offentlige funktioner er tynde, gatede indpakninger. Prod-kørslen sker fra projektejerens shell med et hash-bundet script efter grøn CI; merge først efter prod.

**Tech Stack:** PostgreSQL 17 (`schema.sql`, `db-migrations.sql`, `db-verify.sql`, `db-rls.sql`), plpgsql-tests i `tests/sql/` (dblink til samtidighed), bash/zsh, TypeScript (`packages/core`, vitest/jest) for fejlteksterne.

**Spec:** `docs/superpowers/specs/2026-12-20-redaktion-etape1-tillid-design.md` — afsnit 1, 2, 3, 3b, 3c, 4 (nøgle og `red_min_handling`), »Rækkefølge« (PR 2), »Sikkerhed«, »Test«. Faktaark: `.superpowers/sdd/pr2-faktaark.md` (linjenumre gælder `a76db943` og passer på HEAD).

**Afgrænsning:** `historikTekst` og listen over handlinger med »Fortryd« i `packages/core` hører til PR 3. Specens PR 2-punkt nævner kun databasen, paritetstesten flyttes først i PR 3, og teksterne kan ikke ses uden PR 3's panel; PR 2 leverer i stedet den lukkede `handling`-liste og JSON-kontrakten nedenfor, som PR 3 bygger på. Eneste klientændring i PR 2 er oversættelsen af de nye fejlkoder (Task 4), fordi mobilen allerede kan ramme spærringen (spec »Mobil«).

## Global Constraints

- `schema.sql` er source of truth; hver ny/ændret funktion står ordret ens i schema.sql og i blokken. Blokken er idempotent og kan køres to gange.
- Blokramme som `byejendom-ejerforhold` (`db-migrations.sql:62581-62807`): `-- BEGIN redaktion-etape1` / `SET LOCAL lock_timeout = '2s';` / `SET LOCAL statement_timeout = '30s';` / `SET LOCAL search_path TO public;` … `SET LOCAL search_path TO DEFAULT;` / `SET LOCAL lock_timeout TO DEFAULT;` / `SET LOCAL statement_timeout TO DEFAULT;` / `NOTIFY pgrst, 'reload schema';` / `-- END redaktion-etape1`. Ingen BEGIN/COMMIT. Står efter `-- END import-fortryd-l1b`.
- Verify-enhed `-- BEGIN-VERIFY redaktion-etape1` … `-- END-VERIFY redaktion-etape1` sidst i db-verify.sql; rød besked `VERIFY_FAILED: redaktion-etape1 — …`, grøn `OK: redaktion-etape1 — …`. Hver opgave udvider den.
- Prods SQL = `a76db94358ca2ac310eeb0bb61deb54a422d4395` (main efter #732, §100). DB-filerne er identiske i `55213ca7` (målt: `git diff --stat a76db943 55213ca7 -- schema.sql db-migrations.sql db-rls.sql db-verify.sql tests/sql` er tom).
- Nye klientfunktioner: `public.red_historik(text,bigint,bigint,integer)`, `public.red_min_handling(uuid)`, `public.red_relation_oprindelse(bigint[])` — alle `SECURITY DEFINER`, `STABLE`, `SET search_path = pg_catalog, public, private`, gate `auth.uid() IS NOT NULL AND public.current_rolle() = 'redaktion'` ellers `RAISE EXCEPTION 'Kun redaktion' USING ERRCODE = '42501'`; `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role; GRANT EXECUTE … TO authenticated`. TRE lister: `db-rls.sql` `red_allow_list` (702-870), `db-verify.sql` `$public_red_acl_verify$` v_authenticated (~3070), `db-migrations.sql` `$public_red_revoke$` v_authenticated (~18807) som `to_regprocedure('…'),  -- redaktion-etape1, defineres sidst`. Ingen anon-grant.
- Nye private hjælpere: `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`, ingen grants.
- `red_fortryd_change_set` ændres ikke (md5-pin `a0f40381…` i db-verify:16076 består). Skrivere, der indsætter i `change_set` uden om `begin_change_set` (fortrydelsen, narrativ-cutoveren), lader `handling_noegle` stå NULL.
- Ingen nye tabeller, ingen nye skrivninger til `change_event`. `handling_noegle` er ikke afledt: den kommer **ikke** i `private.creation_import_projektion()` (pins i db-verify:15919, test-creation-import:430, test-import-rygrad:556 står urørt); den kommer i `private.person_purge_undtagelser()`.
- Valideringsfejl i læsefunktionerne: SQLSTATE `22023`. Spærringen: `RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.` (SQLSTATE `23514`). Versionsvagt: `STED_AENDRET_IMENS: …` / `GODS_AENDRET_IMENS: …` (SQLSTATE `PT409`); modstridende eller halv forventning `STED_FORVENTNING_MODSTRIDENDE: …` / `GODS_FORVENTNING_MODSTRIDENDE: …` (forventet slags uden forventet navn; SQLSTATE `22023`).
- Lokal testbase (én kommando pr. Bash-kald, nyt unikt navn hver gang, aldrig `dropdb`): `createdb e1_tN` → `psql -X -v ON_ERROR_STOP=1 -d e1_tN -f tests/sql/evidence-promotion-bootstrap.sql` → `… -c 'CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA extensions'` → `… -f schema.sql` → `… -f db-migrations.sql` → `… -f db-rls.sql` → `… -f tests/sql/run-db-verify-disposable.sql` (ingen `VERIFY_FAILED`, sidste linje `OK: full db-verify.sql completed`).
- Dækningsguarden efter hver opgave: `python3 -m pytest .claude/skills/daa-extract/scripts/test_ci_sql_r_coverage.py -q -p no:cacheprovider` → grøn.
- Efter hver opgave, der ændrer blokken (1, 2, 3, 5-9): de opgraderingstests i CI, der kører HEAD's hele `db-migrations.sql` to gange og sammenligner med en frisk base, skal være grønne: `bash tests/sql/test-steder-kontekst-upgrade.sh e1_sk_tN 7d7e8519`, `bash tests/sql/test-person-purge-upgrade.sh e1_pu_tN f9f2cd9c` og `bash tests/sql/test-steder-navneform-upgrade.sh e1_nf_tN a2ce435c` (dens trin 3, linje 246-252, kører arbejdstræets `db-migrations.sql` to gange og kræver katalog = frisk HEAD-base; trin 2, 4 og 5 bruger dens eget commit `7e712234` og rettes ikke). Desuden blokkens egen `bash tests/sql/test-redaktion-etape1-upgrade.sh e1_up_tN a76db94358ca2ac310eeb0bb61deb54a422d4395` (skelet fra Task 1); hver opgave, der laver en ny testfil eller -gruppe, føjer den til scriptets liste over tests på den opgraderede base i samme commit.
- Testdata er opdigtede: negative id'er, navne med »Eksempel« (»Eksempelgård«, »Eksempelby«, »Anna Eksempel«). Redaktør-uid via `tests/sql/fixtures/kalder-matrix.sql`. Hver testfil åbner `BEGIN;`, slutter `ROLLBACK;` og `\echo OK <filnavn uden .sql>`.
- Ingen `.env*`, ingen `~/.private` (heller ikke `ls`), ingen `work_presens*`, ingen prod-forbindelse. Aldrig `dropdb`.
- Commits: dansk Conventional Commits med `(#552)`, én pr. opgave, `git add` og `git commit` som to kald, ingen push, ingen attributionslinjer.

## Kontrakten (PR 3 planlægges ud fra den)

`red_historik(p_type text, p_id bigint, p_foer_id bigint DEFAULT NULL, p_limit integer DEFAULT 50) RETURNS jsonb`:

```
{ "saet": [ { "id", "tidspunkt", "aktoer", "operation", "handling", "reverteret_af", "reverterer_id",
              "antal_poster", "poster": [ {"type","id","navn"} ],
              "linjer": [ {"slags","op","om","modpart","felt","foer","efter"} ], "antal_linjer",
              "tekstpublicering": [ {"event_id","event_type","source_record_ref","legacy_publication_ref","kan_fortrydes","blokering"} ] } ],
  "naeste_foer_id": <bigint | null> }
```

- `aktoer` = `change_set.actor_navn`. `summary` returneres aldrig. `reverteret_af` = højeste id blandt sæt med `reverterer_id = id`.
- `poster.type` ∈ {`person`, `estate`, `place`, `organisation`, `media`}; `poster` rummer kun poster, der findes nu (en slettet post, også sættets eget subjekt, udelades); `navn`: person `coalesce(visning_fuldt_navn, visning_navn)`, ellers `navn` (media: `titel`), NULL kun hvis den levende post ikke har noget navn. `poster` er fuld, når sættet har en `handling`; er `handling` null (samlede ændringer, importer, cutoveren), rummer den højst de 10 første efter type og id. `antal_poster` = det samlede antal poster, også når listen er skåret (sættets eget subjekt tæller med, hvis det er en af typerne og findes). Modpartsnavne i `linjer` er noget andet: der står en slettet modpart som `'en slettet post'` (Task 6).
- Sættets eget subjekt knytter kun sættet til en post, der findes: `red_historik('person', <slettet id>)` finder ingen sæt alene, fordi `change_set.subjekt_id` peger på id'et (fuld personsletning bevarer blandede sæt med `subjekt_type='person'`, `subjekt_id=P`, S52b, schema.sql:27460 og 28809-28810). Hændelser i `change_event` knytter fortsat sættet til posten, også når posten er slettet (fx en almindelig sletning med en logget `DELETE`).
- `linjer`: højst 10 i `seq`-orden for den valgte post; `antal_linjer` = det samlede antal. `slags` ∈ {`person`, `oplysning`, `relation`, `familie`, `tekst`, `sted`, `gods`, `organisation`, `billede`, `kilde`, `vaaben`, `linje`, `slaegt`}; `op` ∈ {`INSERT`, `UPDATE`, `DELETE`} (tilføjet ud over specens fire nøgler: uden den kan »Tilføjede« og »Rettede fra tom« ikke skelnes). `felt` = faktatype, rolle eller kolonnenavn; `felt = 'tekst'` med `foer = efter = null` betyder »tekst ændret«. `foer`/`efter` er tekst eller null. `om` = hvad linjen handler om: målets faktatype (oplysning), rolle (relation, familie), ellers null; udfyldt på alle linjer om et mål, også når `felt` er et kolonnenavn som `dato`, `status` eller `konfidens`. `modpart` = den anden endes navn (relation, familie) set fra den valgte post, `'en slettet post'`, eller null. Former, PR 3 skal kende: `foer = efter` (kun kilden er rettet); værdi → null (den nye datotekst blev ikke forstået, ikke »fjernet«); begge null med `felt` = faktatype (fritekst-oplysning). For `navn`, `tilnavn`, `titel`, `fødenavn` og `adelsnavn` vises teksten, og datoen i parentes, når den findes: `'lensgreve (1760)'`. **Skjult tekst** (slutreviewet 21/12): `foer` og `efter` viser hver for sig kun en navne- eller titeltekst, når netop den tekst stadig står i en levende række (og en faktatype eller rolle kun, når ordet er kendt); prisen er, at den gamle ordlyd af en slettet eller stavefejlsrettet titel ikke vises i historikken. PR 3 skal derfor regne med: null i `foer` eller `efter` kan betyde »skjult« og ikke kun »tom«; en dato vises stadig, også uden teksten; er der intet at vise, er `felt = 'tekst'`; og `om` er også null, når typen eller rollen selv er skjult.
- `handling` ∈ den lukkede liste i Task 7 eller null. En handling betyder ikke »kan fortrydes«: klientens liste i PR 3 afgør knappen (fx får `red_erstat_media_fil` en handling, så teksten kan sige »Erstat filen igen«, men aldrig »Fortryd«). `tekstpublicering` er `[]` uden publiceringshændelser.
- `red_min_handling(p_noegle uuid) RETURNS jsonb` = `{"saet": [<samme objekt>], "antal": n}` (højst 20 sæt, faldende id); `linjer` dækker alle sættets poster.
- `red_relation_oprindelse(p_relation_ids bigint[]) RETURNS TABLE(relation_id bigint, oprindelse text)`, `oprindelse` ∈ {`bog`, `redaktion`, `ingen`}.

## Review Focus

1. En redaktør trækker sit eget ejerforhold tilbage, mens en import (uden ændringssæt) lægger en bogpåstand på samme relation: sletningen afvises bagefter med `RELATION_BOGENS_UDSAGN`, aldrig lydløst (Task 2, `samtidig_ny_paastand_foerst`).
2. Fuld sletning af en person, hvis navn står i en anden posts gamle historietitel og i et blandet sæts resumé, og som er subjekt for et bevaret blandet sæt: intet af navnet eller id'et når frem i `red_historik` eller `red_min_handling`, og `red_historik('person', <slettet id>)` er tom (Task 6, `purge_ingen_rester`).
3. En gammel klient (mobil, web før PR 3) kalder `red_placer_sted`/`red_saet_estate` med de gamle argumenter: kaldet virker som i dag (Task 3, `gammelt_kald_virker`).
4. `x-daa-handling` med skrald (`"abc"`, `""`, `"\u0000"`, JSON uden nøglen, ugyldig JSON i `request.headers`): skrivningen gemmes, nøglen er NULL (Task 1, `ugyldig_noegle_stopper_ikke`).
5. Udgavepublicering med mange personer på første side: hele `poster` kommer med, og siden holder tidskravet (Task 9, målingen `historik_stoerste_saet`).

---

### Task 1: Handlingsnøglen på ændringssættet (blokkens start)

**Files:**
- Modify: `schema.sql` (`change_set` 12545: ny sidste kolonne `handling_noegle uuid`; nyt indeks efter 12684; `begin_change_set` 12700; `private.person_purge_undtagelser()` ~26430)
- Modify: `db-migrations.sql` (ny blok sidst: `ALTER TABLE public.change_set ADD COLUMN IF NOT EXISTS handling_noegle uuid`, `CREATE INDEX IF NOT EXISTS`, de to funktioner ordret)
- Modify: `db-verify.sql` (ny enhed; md5-pin for `person_purge_undtagelser()` på 16028 opdateres med kommentaren `-- redaktion-etape1: handling_noegle`)
- Create: `tests/sql/test-tillid-noegle.sql`; `tests/sql/test-redaktion-etape1-upgrade.sh` (skelet; model `tests/sql/test-import-fortryd-upgrade.sh`, fejlpræfiks `REDAKTION_ETAPE1_UPGRADE_FAIL:`)
- Modify: `.github/workflows/ci.yml` (job `narrative-record-contract-db` efter »Byejendom og ejerforhold med kilde« ~1156: trin »Redaktionens tillid: nøgle« med `grep -qx 'OK test-tillid-noegle'`; i job `writer-1939-v50-db` erstattes trinnene 945-951 (7b L1b · rygrad og · fortryd) af ét trin, og kommentaren 938-939 nævner de to som pensionerede, »Opgradering fra prods skema (redaktion-etape1)« med kommentaren `# a76db943 = prods SQL efter 20/12 §100 (7b L1b)` og `run: bash tests/sql/test-redaktion-etape1-upgrade.sh ci_e1_upgrade a76db94358ca2ac310eeb0bb61deb54a422d4395`), `tests/ikke-i-ci.txt` (to linjer i samme form som `test-biografi-forlaengelse-upgrade.sh`: `test-import-rygrad-upgrade.sh` og `test-import-fortryd-upgrade.sh` — »engangstest før deploy af 7b L1b (i prod 20/12 §100); afløst af test-redaktion-etape1-upgrade.sh, der bygger på a76db943 (prods SQL efter §100). Rød fra blokken redaktion-etape1, fordi testen sammenligner kataloget med en frisk HEAD-base og kører HEAD's fulde verify«)

**Interfaces:**
- Produces: kolonnen `change_set.handling_noegle uuid NULL`; indeks `ix_change_set_handling_noegle ON change_set(handling_noegle) WHERE handling_noegle IS NOT NULL`; `begin_change_set(text,text,text,bigint)` med uændret signatur, der ved INSERT sætter nøglen fra headeren `x-daa-handling`.

- [ ] **Step 1: Tests** i `test-tillid-noegle.sql` (header sættes med `set_config('request.headers', '{"x-daa-handling":"…"}', true)`):
  - `noegle_gemmes`: header `00000000-0000-4000-8000-0000000000e1` → `red_set_koen` på en Eksempel-person → sættets `handling_noegle = '00000000-0000-4000-8000-0000000000e1'`.
  - `genbrugt_saet_beholder_noeglen`: i én transaktion: `begin_change_set` med nøgle …e1, header skiftes til …e2, `begin_change_set` igen → samme id, nøgle stadig …e1.
  - `ugyldig_noegle_stopper_ikke`: for hver `request.headers` af `'{"x-daa-handling":"abc"}'`, `'{"x-daa-handling":""}'`, `'{"x-daa-handling":"\u0000"}'` (gyldig `json`, men `::json->>` ville kaste »unsupported Unicode escape sequence«; ugyldig `jsonb`), `'{"x-daa-handling":5}'`, `'{}'`, `'{"x-daa-handling":null}'` og `'ikke json'`: writeren lykkes, nøglen er NULL.
  - `uden_header_null`: ingen `request.headers` → NULL.
  - `fortrydelse_uden_noegle`: `red_fortryd_change_set` med header sat → fortrydelsessættets nøgle er NULL.
  - `hist_for_subjekt_uaendret`: `hist_for_subjekt('person', p)` giver stadig sættet (kolonnen følger med).
  - I `tests/sql/test-person-purge.sql`: `pg_temp.umatchede()` er tom (handling_noegle står i undtagelserne).
  - Skelettet `test-redaktion-etape1-upgrade.sh <præfiks> <base>`: base-hash er præcis 40 hex-tegn; basens `db-migrations.sql` slutter med `-- END import-fortryd-l1b`; blok-vagt (præcis ét `-- BEGIN redaktion-etape1`/`-- END redaktion-etape1`-par, og blokken står sidst i HEAD's `db-migrations.sql`; præcis én verify-enhed); byg base fra hashens schema+migrations+rls; enheden er rød med `VERIFY_FAILED: redaktion-etape1` før blokken; kør blokken (`psql -X -1 -v ON_ERROR_STOP=1`) to gange, anden kørsel ændrer ikke kataloget; katalog = frisk HEAD-base (`tests/sql/check-catalog-parity.sh`); enheden grøn; `test-tillid-noegle.sql` grøn på den opgraderede base; sidste linje `OK test-redaktion-etape1-upgrade`. Udvides i Task 2-9 (nye testfiler/-grupper) og Task 10 (pins, fuld verify, tilbagerulning).
- [ ] **Step 2: Se dem fejle** på en lokal testbase (kolonnen findes ikke).
- [ ] **Step 3: Implementér.** Nøglen læses uden undtagelsesblok (ingen subtransaktion pr. skrivning): `v_h := current_setting('request.headers', true)`; kun hvis `pg_input_is_valid(v_h,'jsonb')` og værdien `v_h::jsonb->>'x-daa-handling'` består `pg_input_is_valid(v,'uuid')`, castes den; ellers NULL (`jsonb` begge steder: `jsonb` afviser `\u0000` ved indlæsningen, `json` gør ikke). Kun i INSERT-grenen; genbrugsgrenen er uændret. Første forekomst af ordet `BEGIN` i kroppen skal fortsat være plpgsql-blokkens (krogen i `tests/sql/person-purge-concurrent-hooks.sql:33-38` indsætter efter den). Undtagelsen: `('change_set', ARRAY['handling_noegle'], 'tilfældig klientnøgle pr. handling; intet person-id')`. Verify-enheden: kolonnen findes som `uuid` uden NOT NULL, indekset findes, `begin_change_set` indeholder `x-daa-handling`, `handling_noegle` står ikke i `creation_import_projektion()`. Ikke-i-ci-linjer, upgrade-skelettet og ci.yml i samme commit (de to pensionerede tests og deres afløser skifter i samme commit, så CI aldrig mangler en opgraderingstest fra prods SQL).
- [ ] **Step 4: Kør** testbasen hele vejen, `psql -X -v ON_ERROR_STOP=1 -d e1_tN -f tests/sql/test-tillid-noegle.sql` → sidste linje `OK test-tillid-noegle`; `bash tests/sql/test-person-purge.sh e1_purge_tN` → grøn; `bash tests/sql/test-redaktion-etape1-upgrade.sh e1_up_tN a76db94358ca2ac310eeb0bb61deb54a422d4395` → `OK test-redaktion-etape1-upgrade`; opgraderingstestene fra Global Constraints; dækningsguarden → grøn.
- [ ] **Step 5: Commit** `feat(db): ændringssættet husker klientens handlingsnøgle (#552)`

### Task 2: Bogens udsagn kan ikke slettes; redaktionens egne ejerforhold kan (afsnit 3 og 3b)

**Files:**
- Modify: `schema.sql` (ny `private.relation_oprindelse` før `red_slet_relation` 10444; `red_slet_relation`; ny `public.red_relation_oprindelse` efter den; fejlteksten `ESTATE_HOERER_UNDER_INDBYRDES` i `red_sammenlaeg_estate` 8413), `db-migrations.sql` (blokken + ACL-listen; `red_sammenlaeg_estate` ordret i blokken, de historiske blokke røres ikke), `db-rls.sql`, `db-verify.sql` (ACL-listen + enheden)
- Create: `tests/sql/test-tillid-spaerring.sql`; ci.yml-trin »Redaktionens tillid: spærring« (`OK test-tillid-spaerring`)
- Modify: `tests/sql/test-kort-perioder.sql` (7c, 581-613), `tests/sql/test-godser-fase1.sql` ((f), 739-747; 727/729 får også en tekst-assertion), `tests/sql/test-redaktion-etape1-upgrade.sh` (listen: `test-tillid-spaerring.sql`)
- Modify: `CLAUDE.md` (invariant 1: ny sætning efter `red_slet_oplysning`-sætningen), `docs/decisions.md` (post 2026-12-20)

**Interfaces:**
- Produces: `private.relation_oprindelse(p_relation_id bigint) RETURNS text` (`'bog'|'redaktion'|'ingen'`; ukendt id → `'ingen'`); `public.red_relation_oprindelse(bigint[])` som i Kontrakten; afvisningen i `red_slet_relation`; `red_sammenlaeg_estate(bigint,bigint)` med uændret signatur og ny fejltekst.

Regel (spec 3b, tre krav): en påstand med `uforanderlig IS NOT FALSE` på relationen er **redaktionens**, når der i ét og samme sæt med `operation='red_tilfoej_ejerforhold'` findes (1) `change_event` med `tabel='assertion'`, `op='INSERT'`, `row_pk = jsonb_build_object('id', a.id)`, (2) `tabel='relation'`, `op='INSERT'`, `row_pk = jsonb_build_object('id', relationen)`, og (3) `tabel='conclusion'`, `op='INSERT'`, `efter->>'target_type' = 'relation'`, `(efter->>'target_id')::bigint = relationen` og `efter->>'blaastemplet_af' = 'Redaktør (ejerforhold)'` (kun `red_tilfoej_ejerforhold` skriver den værdi, schema.sql:8974; `conclusion` har ingen `skip_cols`). Krav 3 lukker for en kopi, der genbruger et aktivt `red_tilfoej_ejerforhold`-sæt i samme transaktion: `red_kopier_ejerforhold` indsætter relation og påstand i det genbrugte sæt (8568-8577), men stempler konklusionen `'Redaktør (godsoprydning)'` (8580; `red_hoerer_under` ligeså, 8635). Ellers bogens. Opslaget går fra `change_set` (operationen) til `change_event` via `ix_change_event_set`; intet nyt indeks.

- [ ] **Step 1: Tests** i `test-tillid-spaerring.sql` (fixture: Eksempel-person, »Eksempelgård«, »Eksempelorden« (organisation), en historisk begivenhed, en opdigtet kilde):
  - `bog_afvises`: person→estate `ejer` med importeret påstand (INSERT uden ændringssæt, default `uforanderlig`) → `red_slet_relation` fejler med SQLSTATE `23514` og `RELATION_BOGENS_UDSAGN`; relation, påstand, citation består; intet nyt ændringssæt. Samme for person→organisation, person→historical_event og estate→estate (`hører_under`).
  - `redaktionens_kan_traekkes_tilbage`: `red_tilfoej_ejerforhold` → `relation_oprindelse = 'redaktion'` → `red_slet_relation` lykkes → fortryd af sletningen genskaber relationen med samme id → stadig `'redaktion'` → slet igen lykkes.
  - `kendt_rest_dublet`: træk tilbage, tilføj igen (nyt id), fortryd tilbagetrækningen → to relationer med samme person/gods/rolle/periode; begge `'redaktion'`.
  - `kopi_og_hoerer_under_er_bog`: `red_kopier_ejerforhold` og `red_hoerer_under` → `'bog'`, sletning afvist.
  - `kopi_i_genbrugt_saet_er_bog`: i én transaktion `red_tilfoej_ejerforhold` (relation R1) og derefter `red_kopier_ejerforhold` af en bogrelation til et andet Eksempel-gods (relation R2; kopien genbruger sættet med operationen `red_tilfoej_ejerforhold`, og både R2's relation- og påstands-INSERT står i det) → `relation_oprindelse(R1) = 'redaktion'`, `relation_oprindelse(R2) = 'bog'`; `red_slet_relation(R2)` afvises med `RELATION_BOGENS_UDSAGN`.
  - `genbrugt_saet_er_bog`: relation fra `red_tilfoej_relation` (ingen påstand, `'ingen'`); i én transaktion `red_tilfoej_ejerforhold` på en anden relation og derefter rå INSERT af en uforanderlig påstand på den første (logges i samme sæt) → den første er `'bog'`.
  - `importeret_paastand_goer_bog`: redaktionens relation + rå INSERT af en uforanderlig påstand uden ændringssæt → `'bog'`.
  - `uden_logget_oprettelse_er_bog`: relation og uforanderlig påstand indsat uden ændringssæt → `'bog'`.
  - `syvb_paastand_er_bog`: relation og påstand indsat under et sæt med operationen `'import_skriv'` (begge INSERT-hændelser logget) → `'bog'`.
  - `foranderlig_paastand_taeller_ikke`: kun `uforanderlig=false` → `'ingen'`, sletning lykkes; `red_ret_ejerforhold` på redaktionens relation → stadig `'redaktion'`.
  - `ikke_ramt`: person→media `afbildet`, person→person `samme_som` (via `red_samme_som`), person→estate uden påstand (`red_tilfoej_relation`) → sletning lykkes; ukendt id → lydløst som i dag.
  - `invariant_1_uaendret`: `red_slet_oplysning` på redaktionens påstand afvises stadig.
  - `oprettelse_kan_fortrydes`: (a) en kopi fra `red_kopier_ejerforhold` er `'bog'` og kan ikke slettes, men `red_fortryd_change_set(kopiens sæt, false)` fjerner relationen, påstanden, konklusionen og citationen og sætter kildens `citat_tekst` tilbage (fixturen lader kildecitationens `citat_tekst` være NULL før kopien, for kun da skriver kopien den, schema.sql:8574) (spærringen griber ikke ind, fordi fortrydelsen ikke går gennem `red_slet_relation`, og al evidens står i sættet); (b) en relation fra `red_tilfoej_ejerforhold` uden senere påstande → `red_fortryd_change_set(oprettelsen, false)` fjerner den og al dens evidens.
  - `oprettelse_med_bogpaastand_fortrydes_ikke`: relation fra `red_tilfoej_ejerforhold`, derefter en rå bogpåstand uden ændringssæt (relationen er nu `'bog'`, sletning afvist) → `red_fortryd_change_set(oprettelsen, false)` og `red_fortryd_change_set(oprettelsen, true)` fejler hver med SQLSTATE `P0001` og en besked, der indeholder `har evidens og kan ikke slettes direkte` (`guard_relation_evidence_delete`, schema.sql:10520: fortrydelsen sletter kun sættets egne rækker, `_version_delete_row` 12847-12853, og bogpåstanden står ikke i sættet). Bagefter består relationen, begge påstande, konklusionen og citationen, og der findes intet sæt med `reverterer_id = oprettelsen`. Det er den rigtige adfærd; `red_fortryd_change_set` ændres ikke (md5-pin). I Step 2 bekræftes, at netop denne fejl er den første (ingen divergens-afvisning før).
  - `samtidig_sletning_foerst` / `samtidig_ny_paastand_foerst` (dblink som `tests/sql/test-godser-samtidighed.sql`): A sletter redaktionens relation og holder; B indsætter en bogpåstand → B venter (`pg_blocking_pids`), og efter A's COMMIT fejler B (relationen er væk). Omvendt: B indsætter og holder; A's sletning venter ved prelocken; efter B's COMMIT afvises A med `RELATION_BOGENS_UDSAGN`. Ingen `40P01`.
  - I `test-godser-fase1.sql` 727/729: ud over koden `ESTATE_HOERER_UNDER_INDBYRDES` indeholder beskeden `fortryd oprettelsen` og ikke `fjern den relation`.
  - `laesefunktion`: `red_relation_oprindelse(ARRAY[r_bog, r_red, r_ingen, -999999])` → præcis tre rækker med `bog`, `redaktion`, `ingen`; 501 id'er → `22023`; anon, gæst, medlem, uden_profil → afvist (kalder-matrix).
- [ ] **Step 2: Se dem fejle.**
- [ ] **Step 3: Implementér.** Tjekket i `red_slet_relation` ligger efter `END IF` og før `PERFORM _delete_relation_evidence`: genlæs rækken som `SELECT r.subjekt_type, r.objekt_type, r.rolle INTO … FROM relation r WHERE r.id = p_relation_id` (prelocken holder allerede FOR UPDATE), lås påstandene `PERFORM 1 FROM assertion WHERE target_type='relation' AND target_id=p_relation_id FOR UPDATE`, og afvis, når `(subjekt_type = 'person' AND objekt_type IN ('organisation','estate','historical_event')) OR (subjekt_type = 'estate' AND objekt_type = 'estate')` og `private.relation_oprindelse(p_relation_id) = 'bog'`. **De tilføjede linjer (også kommentarer og fejltekst) må ikke nævne `begin_change_set` eller `prelock_identity_relation_delete`, og må ikke indeholde `SELECT rolle INTO v_role FROM relation WHERE id=p_relation_id`** (regex-vagterne db-verify:1909-1916 og `tests/sql/test-1939-v50-c3-identity-invariants.sql:191-197` tæller dem). Ingen `max(id)`-opslag (`tests/sql/test-1939-v50-c3-identity-deploy-contract.sql:55-70` afviser dem i `red_slet_relation`). Et ukendt id gennemføres fortsat lydløst, og `red_slet_oplysning` ændres ikke (dens tjek uden lås er kendt, faktaarkets overraskelse 12). 7c og (f) opretter deres ejerforhold med `red_tilfoej_ejerforhold` (som redaktion; 7c med periode `'1745-1760'`) i stedet for rå INSERT/`kp_ejerforhold`; resten af testene er uændrede. CLAUDE.md: »`red_slet_relation` kan slette et ejerforhold, hvis uforanderlige påstande alle er redaktionens egne (`private.relation_oprindelse`, decisions 2026-12-20); påstanden overskrives ikke, hele udsagnet slettes i ét fortrydeligt sæt.« decisions.md: reglen, grunden til de tre krav, at kopier og »hører under« forbliver spærret, at en oprettelse med en senere bogpåstand ikke kan fortrydes (`guard_relation_evidence_delete`), kendt rest (dublet). `red_sammenlaeg_estate`: kun beskeden ændres til `'ESTATE_HOERER_UNDER_INDBYRDES: gods % og gods % hører under hinanden; er relationen tilføjet af redaktionen, fortryd dens oprettelse under Historik, før de lægges sammen'` (»fjern den relation« peger på `red_slet_relation`, som nu afviser den); koden, SQLSTATE `23514` og resten af kroppen er uændret, så verify-tjekket db-verify:14088-14092 består. Den er dermed den syvende erstattede funktion (tilbagerulningen og `--foer`, Task 10-11).
- [ ] **Step 4: Kør** testbasen, `test-tillid-spaerring.sql`, `test-kort-perioder.sql`, `test-godser-fase1.sql`, `test-godser-samtidighed.sql`, `test-henvisningsposter.sql`, `test-byejendom-ejerforhold.sql`, `tests/sql/test-1939-v50-c3-identity-invariants.sql` → hver sin `OK`-linje; opgraderingstestene fra Global Constraints; dækningsguarden → grøn.
- [ ] **Step 5: Commit** `feat(db): bogens udsagn kan ikke slettes; redaktionens egne ejerforhold kan trækkes tilbage (#552)`

### Task 3: Versionsvagt på sted og gods (afsnit 3c)

**Files:**
- Modify: `schema.sql` (`red_saet_estate` 8231-8268, `red_placer_sted` 30863-30938), `db-migrations.sql` (blokken: `DROP FUNCTION IF EXISTS public.red_saet_estate(bigint,text,text)` og `public.red_placer_sted(bigint,double precision,double precision,text,boolean)`, så de nye; ACL-listen 18973/18975 får de nye signaturer ved siden af de gamle), `db-rls.sql` (813, 815), `db-verify.sql` (3220, 3222, 14027, 14033, 15439), `tests/sql/test-kortredaktoer.sql` (99, 124; ny §9c-§9e), `tests/sql/test-godser-fase1.sql` (ny gruppe for gods)
- De nye signaturer, ordret i alle pins ovenfor: `public.red_saet_estate(bigint,text,text,text,text)` og `public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)`.
- Uændret (afvigelse fra 3c, der nævner `test-godser-fase2-upgrade.sh`): de pensionerede `test-godser-fase1-upgrade.sh`, `test-godser-fase2-upgrade.sh` og `test-kortredaktoer-upgrade.sh` står i `tests/ikke-i-ci.txt` og prøver historiske baser. `test-steder-navneform-upgrade.sh` pinner den gamle signatur (linje 311) kun på sin egen `7e712234`-base i trin 5 og rettes ikke; men dens trin 3 kører arbejdstræets `db-migrations.sql` to gange og kræver katalog = frisk HEAD-base, så den står på kørelisten nedenfor. `test-godser-samtidighed.sql` kalder kun `red_sammenlaeg_estate` og køres for fejlteksten; positionelle kald i `test-steder-navneform.sql` og `test-kort-spor2-kerne.sql` virker uændret (standardværdier) og køres også.
- Ændringen af verify-enheden `kortredaktoer-602` (15439) og `import-fortryd-l1b` (Task 1 og 7) flytter SHA-256'erne i `tools/7b-l1b-ddl/koer-blok.zsh`; det script og dets `fortryd-ddl` er pensioneret fra denne blok (står i runbooken, Task 11).

**Interfaces:**
- Produces: `public.red_saet_estate(p_estate_id bigint, p_navn text, p_slags text, p_forventet_navn text DEFAULT NULL, p_forventet_slags text DEFAULT NULL) RETURNS void`; `public.red_placer_sted(p_place_id bigint, p_lat double precision, p_lon double precision, p_sikkerhed text, p_fjern_qid boolean DEFAULT false, p_forventet_lat double precision DEFAULT NULL, p_forventet_lon double precision DEFAULT NULL, p_forventet_sikkerhed text DEFAULT NULL, p_forventet_qid text DEFAULT NULL, p_forventet_tom boolean DEFAULT false) RETURNS void`.

Regel: gods afvises med `GODS_FORVENTNING_MODSTRIDENDE`, når `p_forventet_slags` er givet (også tom) uden `p_forventet_navn`; gods kontrolleres, når `p_forventet_navn IS NOT NULL`; så sammenlignes `btrim` af navn og `nullif(btrim(slags),'')` med `IS DISTINCT FROM` (NULL = forventet tom). Sted kontrolleres, når mindst én af de fire `p_forventet_*` er ikke-NULL; så sammenlignes alle fire: koordinater afviger, når netop én side er NULL eller `abs(forventet - nu) > 1e-9`; sikkerhed og QID med `IS DISTINCT FROM`. `p_forventet_tom` (NULL læses som `false`): `true` betyder »stedet forventes tomt«, dvs. `lat`, `lon`, `koord_sikkerhed` og `wikidata_qid` er alle NULL; ellers `STED_AENDRET_IMENS`. `true` sammen med en ikke-NULL `p_forventet_*` er modstridende og afvises med SQLSTATE `22023` og beskeden `STED_FORVENTNING_MODSTRIDENDE: p_forventet_tom udelukker p_forventet_lat/lon/sikkerhed/qid`, før noget ændres. Kontrollen ligger lige efter rækkelåsen og `NOT FOUND`-tjekket; låserækkefølgen er uændret. Dermed kan det almindelige forløb »placér et uplaceret sted« også vogtes (controllerens afgørelse 20/12; projektejeren præsenteres for den og kan fravælge den). **Kendt rest:** et kald uden nogen forventning (gamle klienter, ceremonier) vogtes ikke, som i dag.

- [ ] **Step 1: Tests**:
  - `test-kortredaktoer.sql` §9c `fjernet_punkt_fortrydes`: sæt punkt (55.5, 10.5, `sikker`), fjern det (`p_lat` NULL), fortryd fjernelsen uden force → lat/lon/sikkerhed/kilde som før.
  - §9d `sted_aendret_imens`: forventet (55.5, 10.5, `sikker`, NULL) mens stedet står på (55.6, 10.5) → SQLSTATE `PT409`, `STED_AENDRET_IMENS`, intet sæt; forventet (55.5 + 1e-10, …) mod 55.5 → lykkes; forventet QID `'Q1'` mod NULL → afvist.
  - §9e `forventet_tom`: et sted med punkt (55.5, 10.5, `sikker`) og `p_forventet_tom => true` → `PT409`, `STED_AENDRET_IMENS`, intet sæt; et sted med kun QID `'Q1'` (uden punkt) og `true` → afvist på samme måde; et tomt sted og `true` → lykkes og har bagefter punktet; `p_forventet_tom => NULL` på et placeret sted → lykkes (ingen kontrol); `true` sammen med `p_forventet_lat => 55.5` → `22023`, `STED_FORVENTNING_MODSTRIDENDE`, intet sæt.
  - `test-godser-fase1.sql` `gods_aendret_imens`: forventet `'Eksempelgård'`/`'gård'` mod `'Eksempelgård '`/`'gård'` → lykkes; mod `'Nyt navn'` → `PT409`, `GODS_AENDRET_IMENS`; forventet slags NULL mod `'gård'` → afvist.
  - `gammelt_kald_virker`: `red_placer_sted(id, 55.5, 10.5, 'sikker')`, `red_placer_sted(id, NULL, NULL, NULL, true)` og `red_saet_estate(id, 'Eksempelgård', 'gård')` → lykkes; `to_regprocedure` af de gamle signaturer er NULL.
- [ ] **Step 2: Se dem fejle.**
- [ ] **Step 3: Implementér.** Verify-enheden: gamle signaturer findes ikke; nye (de to ordrette signaturer ovenfor, med `p_forventet_tom` som tiende parameter på `red_placer_sted`) har DEFINER, `search_path=public`, kun `authenticated`.
- [ ] **Step 4: Kør** testbasen, `test-kortredaktoer.sql`, `test-godser-fase1.sql`, `test-godser-fase2.sql`, `test-godser-samtidighed.sql`, `test-steder-navneform.sql`, `test-kort-spor2-kerne.sql`, `bash tests/sql/test-steder-struktur-samtidig.sh e1_ss_tN`, `bash tests/sql/test-kort-spor2-datablok.sh e1_ks_tN`, `psql … -v gruppe=kortred_aaben_lukker_efter_14_dage -f tests/sql/test-import-fortryd.sql` (kalder `red_placer_sted` med fire argumenter, 3306/3315), opgraderingstestene fra Global Constraints (særligt `test-steder-navneform-upgrade.sh e1_nf_tN a2ce435c`) → grønt; dækningsguarden.
- [ ] **Step 5: Commit** `feat(db): sted og gods afviser en ændring, der er ændret imens (#552)`

### Task 4: Fejlkoderne på dansk i web og mobil

**Files:**
- Modify: `packages/core/src/ejerforhold.ts` (`godsFejlTekst` 21-25: regex udvides med `RELATION_BOGENS_UDSAGN|STED_AENDRET_IMENS|GODS_AENDRET_IMENS`), `packages/core/src/__tests__/ejerforhold.test.ts`, `mobile/src/data/__tests__/redaktionWrite.test.ts` (~298), `web/src/data/__tests__/` (den test, der dækker `oversaetFejl`)

**Interfaces:**
- Consumes: DB-teksterne fra Task 2 og 3. Produces: uændret signatur `godsFejlTekst(message: string): string | null`.

- [ ] **Step 1: Tests**: `godsFejlTekst('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.')` → `'Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'`; `STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det` → `'Stedet er ændret af en anden, siden du åbnede det.'`; tilsvarende `GODS_AENDRET_IMENS: godset …`; mobilens og webbens `oversaetFejl` giver samme tekst for den fulde PostgREST-besked.
- [ ] **Step 2: Se dem fejle** (`npm run test -w @daa/core -- ejerforhold`).
- [ ] **Step 3: Implementér** (kun regex'en; DB-teksterne i Task 3 skrives, så de passer).
- [ ] **Step 4: Kør** `npm run typecheck -w @daa/core`, `npm run test -w @daa/core`, `npm run test -w web -- redaktionWrite`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`, `npm --workspace mobile exec -- tsc --noEmit`, `npm test -w mobile -- redaktionWrite` → grønt.
- [ ] **Step 5: Commit** `feat(core): bogens udsagn og ændret-imens på dansk i web og mobil (#552)`

### Task 5: Historikken finder sættene (afsnit 1, uden linjer)

**Files:**
- Modify: `schema.sql` (ny sektion efter `hist_events` 13366), `db-migrations.sql`, `db-rls.sql`, `db-verify.sql` (ACL + enheden)
- Create: `tests/sql/test-tillid-historik.sql` (grupper via `-v gruppe=…` som `test-import-fortryd.sql:11-98`); ci.yml: ét trin pr. gruppe i `narrative-record-contract-db`; `tests/sql/test-redaktion-etape1-upgrade.sh` (listen: gruppe `find`; Task 6 og 7 tilføjer `linjer` og `handling`)

**Interfaces:**
- Produces:
  - `private.historik_event_poster(p_change_set_ids bigint[]) RETURNS TABLE(change_set_id bigint, event_id bigint, post_type text, post_id bigint)` — specens tabel (afsnit 1) for hver hændelse; NULL = alle sæt. Mål, der er slettet, findes i `change_event` (`foer`/`efter` for fact-, relation- og assertion-rækker), ellers i den levende række; værdier læses fra både `foer` og `efter`. Fakta på et sted og godsers `sted_id`/`godssted_id` giver også stedet; `haendelse` giver den levende rækkes subjekt, ellers sættets eget. Ud over specens tabel: `feed_pin` → `private.feed_pin_maal(kort_noegle)` (person/familie).
  - `private.historik_saet_for_post(p_type text, p_id bigint) RETURNS TABLE(change_set_id bigint)` — sættets eget subjekt (kun når posten findes, jf. Kontrakten), hændelserne ovenfor, fortrydelser via `reverterer_id`, for `place` også sæt for godser med `sted_id` eller `godssted_id` = stedet, for `person` også `private.narrative_publication_event.change_set_id` for personens narrativer.
  - `private.historik_saet_json(p_change_set_id bigint, p_type text, p_id bigint) RETURNS jsonb` — ét sætobjekt (Kontrakten; `poster` kun med poster, der findes); i denne opgave `linjer = []`, `antal_linjer = 0`, `handling = null`, `tekstpublicering = []`.
  - `public.red_historik(text,bigint,bigint,integer)`: gate; `p_type` uden for {person, estate, family, organisation, place, source, coat_of_arms, media, lineage, slaegt}, NULL `p_id` eller `p_limit` uden for 1-200 → `22023`; sæt med `id < coalesce(p_foer_id, max)` i faldende id-orden; `naeste_foer_id` = sidste id, hvis der er flere.

- [ ] **Step 1: Tests** (gruppe `find`):
  - `alle_25_kaldesteder`: ét sæt fra hver af de 22 + 3 kaldesteder i faktaarkets §2 findes på den rette post (`saet[].id` indeholder sættet). `feed_pin` står ikke i specens tabel; den kortlægges til personen/familien via den eksisterende `private.feed_pin_maal(kort_noegle)` (læst fra `foer`/`efter`), så `red_set_feed_pin`/`red_fjern_feed_pin` findes på personen. De tre ceremonielle (`red_apply_reimport_cases`, `red_apply_reimport_import_reverse`, `red_promote_placement_memberships`) og `red_upload_media` laves syntetisk: et sæt med deres operation og den hændelsesform, deres krop skriver; alle andre med den rigtige writer.
  - `ejerforhold_begge_ender`: `red_tilfoej_ejerforhold` findes på både personen og godset; `red_slet_relation` af det findes også på begge efter sletningen.
  - `slettet_faktum`: `red_slet_oplysning` + slet af faktaet → sættet findes stadig på personen.
  - `fortrydelse_foelger`: fortrydelsen af et sæt uden subjekt findes på samme post; originalens `reverteret_af` = fortrydelsens id.
  - `sted_med_gods`: sæt med subjekt estate, hvis gods står på stedet, findes på stedet.
  - `antal_poster`: et sæt, der rører to personer, ét gods og én familie → `antal_poster = 3`, `poster` sorteret efter type og id.
  - `slettet_post_udelades`: et syntetisk sæt med subjekt (`'person'`, -999999) uden hændelser → `red_historik('person', -999999)` har `saet = []`; et syntetisk sæt med subjekt (`'person'`, -999998, findes ikke) og en `fact`-hændelse på en Eksempel-person → sættet findes på Eksempel-personen med `antal_poster = 1`, og -999998 står ikke i `poster`; for en Eksempel-person slettet i et sæt med en logget `person`-`DELETE`-hændelse findes det sæt stadig under `red_historik('person', <personens id>)` via hændelsen.
  - `side_og_cursor`: 7 sæt, `p_limit = 3` → 3, 3, 1 sæt; `naeste_foer_id` null på sidste side; ingen dubletter.
  - `graenser_og_roller`: `p_limit` 0 og 201 → `22023`; `p_type = 'fact'` → `22023`; anon, gæst, medlem, uden_profil → afvist; redaktion → svar.
  - `ingen_dataaendring`: kataloghash og rækkeantal i `change_set`/`change_event` er ens før og efter 20 kald.
- [ ] **Step 2: Se dem fejle.**
- [ ] **Step 3: Implementér** som én mængdebaseret forespørgsel med hash-joins over `change_event` (ingen opslag pr. række). Intet nyt indeks i denne opgave (Task 9 måler).
- [ ] **Step 4: Kør** testbasen og `psql … -v gruppe=find -f tests/sql/test-tillid-historik.sql` → `OK test-tillid-historik find`; opgraderingstestene fra Global Constraints; dækningsguarden.
- [ ] **Step 5: Commit** `feat(db): red_historik finder alle sæt, der vedrører en post (#552)`

### Task 6: Linjer uden fritekst (afsnit 1)

**Files:**
- Modify: `schema.sql`/`db-migrations.sql` (nye hjælpere; `private.historik_side_json` udfylder `linjer`; `red_historik` og `historik_saet_json` bygger begge på den; `summary` må heller ikke stå i dens krop, og verify kræver det), `tests/sql/test-tillid-historik.sql` (gruppe `linjer`), `tests/sql/test-person-purge.sql` (ny blok efter den fulde sletning; dens `red_min_handling`-del tilføjes i Task 8, når funktionen findes), `tests/sql/test-redaktion-etape1-upgrade.sh` (listen: gruppe `linjer`)

**Interfaces:**
- Produces: `private.historik_dato(p_min date, p_max date, p_qualifier text) RETURNS text`; `private.historik_navn(p_type text, p_id bigint) RETURNS text` (Kontraktens `navn`; linjen skriver `'en slettet post'` kun når posten ikke findes; en levende post uden navn giver NULL); `private.historik_linjer(p_change_set_id bigint, p_type text, p_id bigint) RETURNS jsonb` (`{linjer, antal_linjer}`; NULL-post = alle sættets poster).

Feltlisten (alt andet er »tekst ændret« eller springes over):

| Tabel → `slags` | Felter, der vises |
|---|---|
| person → person | `levende`, `privat`, `staged`, `koen` |
| fact → oplysning | `faktatype` (felt), `sted_id` → stedets navn |
| assertion → oplysning/relation (efter målet) | dato (`date_min`, `date_max`, `date_qualifier` som ét felt `dato`), `vaerdi_tekst` kun for faktatyperne `navn`, `tilnavn`, `titel`, `fødenavn`, `adelsnavn`; `objekt_type/objekt_id` → navn |
| conclusion → som målet | `status`; ændret `valgt_assertion_id` → felt = faktatype/rolle, `foer`/`efter` = den gamle og den nye valgte påstands visningsværdi (tilladt `vaerdi_tekst` med datoen i parentes, ellers dato, ellers null). En påstand, som sættet selv indsætter og vælger, giver ingen egen linje |
| relation → relation | `rolle` (felt), modpart → navn, `start_*`/`end_*`/`period_type` som felt `periode` via `historik_dato`, `konfidens`, `erhvervelsesmaade` |
| family / family_member → familie | `type`; `rolle`, `ordinal`, `konfidens`; modpart = personens navn, når den valgte post er familien |
| place / place_navneform → sted | `navn`, `type`, `lat`, `lon`, `koord_sikkerhed`, `wikidata_qid`, `parent_id` → navn; `navneform` |
| estate → gods | `navn`, `slags`, `sted_id`/`godssted_id` → navn |
| organisation, coat_of_arms, lineage, slaegt, source | `navn` (source: `titel`) |
| media → billede | `slags` |
| haendelse → tekst | `status` |
| person_external_id → person | `linje`, `nr`, `slaegtled_lokal`, `slaegtled_gennem` |
| person_*_membership → person | modpart (slægt/linje) → navn |
| story → tekst | `status` |
| narrative → tekst | `privat` |
| narrative, story, note, citation (tekstkolonner), `date_raw`, `periode_raw`, `detalje`, `person.status` | kun `felt = 'tekst'` |

`historik_dato`: hele år (1/1–31/12 samme år) → `'1760'`; samme dag → `'1761-03-04'`; ellers `'<min>–<max>'`; præfiks for kvalifikator `about` `'ca. '`, `before` `'før '`, `after` `'efter '`, `floruit` `'fl. '`; begge NULL → NULL. citation, note, fact_stedform og story_kilde giver ingen linje (de tæller stadig til at finde sættet).

- [ ] **Step 1: Tests** (gruppe `linjer`):
  - `doedsaar`: ret dødsår 1760 → 1761 med `red_edit_oplysning` (som skriver ny påstand, citation og flytter konklusionen) → præcis én linje `{slags:'oplysning', op:'UPDATE', felt:'død', foer:'1760', efter:'1761'}`.
  - `slettet_ejerforhold`: `red_slet_relation` af »Eksempelgård«/`ejer` set fra personen → linje `{slags:'relation', op:'DELETE', felt:'ejer', foer:'Eksempelgård', efter:null}`.
  - `modpart_slettet`: modparten slettet bagefter → `foer:'en slettet post'`.
  - `historik_dato`: de fem former ovenfor med eksakte strenge.
  - `hoejst_ti`: et sæt med 14 linjer for posten → 10 linjer, `antal_linjer = 14`.
  - `kanarie`: skriv `§KANARIE§` i `change_set.summary`, narrativ-, story- (titel og tekst), note- og citattekst, `date_raw`, `periode_raw`, `place_navneform.detalje`, `person.status` og `vaerdi_tekst` for et `erhverv`-faktum, alt i sæt på samme Eksempel-person → `red_historik(...)::text` indeholder ikke `§KANARIE§`, og mindst én linje har `felt = 'tekst'`.
  - I `test-person-purge.sql`, `purge_ingen_rester`: før den fulde sletning af fixturens person P med navnet »Eksempel Slettesen« lægges en historie med titlen »Om Eksempel Slettesen« på en anden Eksempel-person A, og et blandet sæt S oprettes med header-nøglen `00000000-0000-4000-8000-0000000000e9`: i én transaktion `begin_change_set('red_set_koen', 'Rettede køn for Eksempel Slettesen', 'person', P)` (writernes egne resuméer bærer id'er, ikke navne), derefter `red_set_koen` på P og `red_set_koen` på A i det genbrugte sæt; før sletningen kræves, at S's `summary` indeholder `Slettesen` → efter sletningen: S findes stadig med `subjekt_type='person'`, `subjekt_id=P` (S52b; forudsætning, så testen prøver det rigtige); `red_historik('person', A)` finder S, og dens `::text` indeholder ikke `Slettesen`; P's id står ikke i nogen `poster`; `red_historik('person', P)` har `saet = []`; (tilføjes i Task 8) `red_min_handling('00000000-0000-4000-8000-0000000000e9')` (samme redaktør) giver S uden P i `poster` og uden `Slettesen` i `::text`.
- [ ] **Step 2: Se dem fejle.**
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** gruppen `linjer`, gruppen `find`, `bash tests/sql/test-person-purge.sh e1_purge_tN`, opgraderingstestene fra Global Constraints → grønt.
- [ ] **Step 5: Commit** `feat(db): historikkens linjer viser strukturerede værdier, aldrig fritekst (#552)`

### Task 7: Handling, tekstpublicering og udgavens subjekt (afsnit 1 og 2)

**Files:**
- Modify: `schema.sql`/`db-migrations.sql` (`red_publicer_udgave` 11113: `begin_change_set('red_publicer_udgave', format('Publicerede udgave %s', p_source_id), 'source', p_source_id)`; nye hjælpere), `db-verify.sql` (md5-pin 16080 opdateres med kommentaren `-- redaktion-etape1: kilden som subjekt`; D7-tjekket 8355-8360 kræver `subjekt_type='source' AND subjekt_id=-937101`), `tests/sql/test-tillid-historik.sql` (gruppe `handling`), `tests/sql/test-redaktion-etape1-upgrade.sh` (listen: gruppe `handling`)

**Interfaces:**
- Produces: `private.historik_handling_regel() RETURNS TABLE(prioritet int, handling text, operation text, tabeller text[], kraever text, hovedtabel text, maks int)`; `private.historik_handling(p_change_set_id bigint) RETURNS text`; `private.historik_side_json` udfylder `handling` og skærer `poster` til 10, når `handling` er null (test `poster_skaeres_uden_handling`: et syntetisk sæt med 12 poster uden handling → 10 poster, `antal_poster = 12`; `red_publicer_udgave` med 12 personer → alle poster), og `tekstpublicering`.

Regel: `handling` er NULL for fortrydelser (`reverterer_id` sat eller `operation='fortryd'`), for sæt uden hændelser og for sæt med publiceringshændelser (de bruger deres egen vej). Ellers er det den første række i `historik_handling_regel()` (laveste prioritet) med sættets operation, hvor hver hændelses `tabel` står i `tabeller` og `kraever` (`'tabel:OP'`) findes blandt hændelserne, hvis den er sat, og hvor sættet højst rører `maks` forskellige rækker (`row_pk`) i `hovedtabel` (NULL = intet loft, kun publicering af personer og udgave); ingen række → NULL. `hovedtabel` kan også skrives `tabel:OP` (kun rækker med den operation) eller `tabel.ende` (forskellige ejere/mål i stedet for rækker), når rækker ikke kan skille ét kald fra to. Loftet skiller én brugerhandling fra en ceremoni, der kalder samme skriver mange gange i ét sæt. Delte operationsnavne opdeles:

| operation | handling (kræver) |
|---|---|
| `steder` | `sted_sammenlaeg` (`place:DELETE`), `sted_opret` (`place:INSERT`), `sted_flyt_fakta` (`fact:UPDATE`), `sted_navneform_detalje` (kun `place_navneform`), `sted_ret` (`place:UPDATE`) |
| `kortredaktoer` | `kort_placer_gods` (`place:INSERT`), `kort_placer_sted` (`place:UPDATE`) |

Alle andre: `handling = operation` for netop disse operationer (web's skrivere): `red_edit_oplysning`, `red_tilfoej_oplysning`, `red_set_konklusion`, `red_slet_oplysning`, `red_tilbagetraek_fakta`, `red_upsert_fakta`, `red_opret_fakta`, `red_ret_ocr_paastand`, `red_ret_ocr_felt`, `red_set_koen`, `red_set_levende`, `red_set_privat`, `red_set_feed_pin`, `red_fjern_feed_pin`, `red_set_haendelse_status`, `red_relation`, `red_tilfoej_relation`, `red_slet_relation`, `red_tilfoej_ejerforhold`, `red_kopier_ejerforhold`, `red_ret_ejerforhold`, `red_hoerer_under`, `red_saet_estate`, `red_sammenlaeg_estate`, `red_opret_estate`, `red_opret_kilde`, `red_opret_person`, `red_opret_union`, `red_tilfoej_barn`, `red_tilfoej_partner`, `red_flyt_barn`, `red_slet_familie_link`, `red_set_familie_ordinal`, `red_set_familie_konfidens`, `red_vaelg_foraeldre`, `red_tilfoej_foraeldre_paastand`, `red_samme_som`, `red_ikke_samme_som`, `red_fjern_samme_som`, `red_fjern_ikke_samme_som`, `red_opret_story`, `red_rediger_story`, `red_slet_story`, `red_set_story_status`, `red_set_story_kilder`, `red_upsert_narrativ`, `red_saet_portraet`, `red_saet_vaaben`, `red_saet_vaabenmaerke`, `red_opdater_media`, `red_fjern_media`, `red_genopret_media`, `red_set_media_rettigheder`, `red_erstat_media_fil`, `red_upload_media`, `red_bekraeft_media_upload`, `red_udrens_media`, `red_slet_medierelation_uden_evidens`, `red_publicer_personer`, `red_publicer_udgave` (60 operationer; alle findes som `begin_change_set`-operation i schema.sql, målt 20/12). `tabeller` for hver læses af writerens krop og de triggere, den udløser; en for snæver profil giver ingen knap (fejler mod sikkerhed), og testen `alle_handlinger` kører hver writer, så den opdages. Personsletning, importer, ceremonier og `narrative_record_*` står ikke på listen.

`tekstpublicering` (kun for `p_type='person'` og i `red_min_handling`): for sættets rækker i `private.narrative_publication_event` på personens narrativer, med `kan_fortrydes`/`blokering` fra `red_person_narrative_publication_history(p_person_id)`, ét kald pr. side. Ingen `before_text`/`after_text`. Cursoren er `change_set.id`: hver publiceringshændelse har et sæt (NOT NULL FK), så »publiceringer uden generisk sæt« læses som sæt, der kun findes via publiceringshændelsen; en side deler aldrig et sæt.

- [ ] **Step 1: Tests** (gruppe `handling`):
  - `alle_handlinger` (tabeldrevet): testen har en liste med én række pr. handling, i alt 67 (de 60 operationer ovenfor + 5 fra `steder` + 2 fra `kortredaktoer`); hver række kalder den rigtige writer på Eksempel-data og kræver præcis den forventede `handling` (fx `red_placer_sted` → `kort_placer_sted`, `red_placer_gods` → `kort_placer_gods`, `red_ret_sted` → `sted_ret`, `red_sammenlaeg_sted` → `sted_sammenlaeg`, `red_opret_sted` → `sted_opret`, øvrige `handling = operation`). Kun writere, der kræver Storage-objekter, som testbasen ikke har (`red_upload_media` og evt. `red_bekraeft_media_upload`, `red_erstat_media_fil`, `red_udrens_media`), må laves syntetisk med netop den hændelsesform, kroppen skriver; testen navngiver dem og begrunder hvert. Til sidst: `SELECT count(DISTINCT handling) FROM private.historik_handling_regel()` = 67, og mængden af afprøvede handlinger er lig mængden i `historik_handling_regel()` (ingen mangler, ingen ekstra). En for snæver `tabeller` fanges her.
  - `fremmed_tabel_null`: i én transaktion `red_edit_oplysning` og derefter en rå UPDATE af en `place`-række (logges i det genbrugte sæt; `place` står ikke i `red_edit_oplysning`'s `tabeller`) → `handling` NULL.
  - `blandet_saet_null`: i én transaktion `red_set_koen` og derefter en rå UPDATE af et gods (logges i samme sæt) → NULL.
  - `fortrydelse_null`, `tomt_saet_null` (kun `begin_change_set`), `ukendt_operation_null` (`'test_ukendt'`).
  - `publicering_taeller_personer`: `red_publicer_udgave` med 4 Eksempel-personer → `handling='red_publicer_udgave'`, `antal_poster = 4`, sættet findes under `red_historik('source', kilde)` og på hver person.
  - `tekstpublicering`: en publiceret Eksempel-tekst → sættet har `handling = null`, én `tekstpublicering` med `event_id`, `kan_fortrydes`, og `::text` indeholder ikke tekstens ord.
  - `faelles_cursor`: 3 generiske sæt og 2 publiceringssæt, `p_limit = 2` → 2, 2, 1, i faldende id-orden.
- [ ] **Step 2: Se dem fejle.**
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** grupperne `find`, `linjer`, `handling`, fuld verify (D7 og `import-fortryd-l1b` grønne), `test-import-fortryd.sql` grupperne `publicer_udgave_springer_import_over` og `publicer_uden_import_bitidentisk`, opgraderingstestene fra Global Constraints → grønt.
- [ ] **Step 5: Commit** `feat(db): historikken siger hvilken handling et sæt er; udgavepublicering får kilden som subjekt (#552)`

### Task 8: `red_min_handling` (afsnit 4)

**Files:**
- Modify: `schema.sql`/`db-migrations.sql`, `db-rls.sql`, `db-verify.sql` (ACL + enhed), `tests/sql/test-tillid-noegle.sql`, `tests/sql/test-person-purge.sql` (`purge_ingen_rester`: `red_min_handling`-delen fra Task 6)

**Interfaces:**
- Consumes: `handling_noegle` (Task 1), `private.historik_saet_json(id, NULL, NULL)` (Task 5-7). Produces: `public.red_min_handling(uuid)` som i Kontrakten; kun sæt med `actor_id = auth.uid()`; NULL-nøgle → `{"saet":[],"antal":0}`.

- [ ] **Step 1: Tests**:
  - `en_handling_et_saet`: nøgle …e1 + `red_set_koen` → `antal = 1`, `handling = 'red_set_koen'`.
  - `to_faner`: fane A (…a1) kalder `red_saet_estate` uden ændring (intet sæt), fane B (…b1) ændrer → `red_min_handling(a1).antal = 0`, `red_min_handling(b1).antal = 1`.
  - `to_saet_en_handling`: historie gemt med tekst og kilder i to kald med samme nøgle → `antal = 2`.
  - `anden_redaktoer`: redaktør 2's sæt med samme nøgle → 0 for redaktør 1.
  - `roller`: anon, gæst, medlem, uden_profil → afvist.
  - `slettet_post_udelades`: med nøgle …c1, i én transaktion `begin_change_set('test_blandet', 'x', 'person', -999997)` (findes ikke) og `red_set_koen` på en Eksempel-person i det genbrugte sæt → `antal = 1`, sættets `poster` er netop Eksempel-personen, -999997 står ikke i `poster` (Kontrakten).
- [ ] **Step 2: Se dem fejle.** **Step 3: Implementér** (opslag via `ix_change_set_handling_noegle`). **Step 4: Kør** `test-tillid-noegle.sql` → `OK test-tillid-noegle`; `bash tests/sql/test-person-purge.sh e1_purge_tN`; opgraderingstestene fra Global Constraints; dækningsguarden.
- [ ] **Step 5: Commit** `feat(db): red_min_handling finder netop den gemte handling (#552)`

### Task 9: Tidskravet målt og afgjort

**Files:**
- Create: `tools/redaktion-etape1-ddl/maal.sql` (læser kun; skriver kun linjer på formen `MAAL <navn> <tal> ms` og `ANTAL <navn> <tal>`), `tests/sql/maal-historik-syntetisk.sql` (syntetisk last)
- Modify: `tests/ikke-i-ci.txt` (begge filer: »måling, ikke test; køres lokalt og i generalprøven«); evt. `schema.sql`/blokken (omlægning, se Step 2)

**Interfaces:**
- Consumes: alle læsefunktioner. Produces: beslutningen om omlægning.

`maal.sql` sætter selv `request.jwt.claim.sub` til en redaktør-uid fra `profiles` (aldrig udskrevet), vælger selv målene og udskriver aldrig id'er, navne eller JSON: personen, godset og stedet med flest hændelser (`historik_event_poster`), posten i sættet med flest `poster`, og 500 ejerforhold med bogens påstande (dyreste vej). Første kald i en ny session måles for sig (`MAAL historik_foerste_kald`); derefter hver måling 5 gange; median og maks. Den kører i en `READ ONLY`-transaktion. Mål for første side (`p_limit=50`) og næste side, `red_min_handling` med en tilfældig uuid og `red_relation_oprindelse` med 500 id'er; `ANTAL uden_subjekt_ufundet` = sæt med `subjekt_id IS NULL`, en af de 25 kaldesteders operationer og mindst én hændelse i en kortlagt tabel, som `historik_event_poster` ikke finder nogen post til (forventet 0; tomme sæt, fx `red_slet_relation` på et ukendt id, tælles som `ANTAL uden_subjekt_tomme`). Desuden `ANTAL handling_flere_poster` = sæt med en `handling` (undtagen publicering), hvis hændelser vedrører mere end 5 forskellige poster, `ANTAL handling_faa_poster_<handling>` = sæt med 2-5 poster for `sted_flyt_fakta`, `red_set_media_rettigheder`, `red_vaelg_foraeldre` og `red_flyt_barn` (kald af samme skriver på flere poster kan holde sig under loftet), og svartiden for en person i det største sæt uden handling (prod har et med 614 personer).

- [ ] **Step 1:** `maal-historik-syntetisk.sql` laver 6 000 sæt og 25 000 hændelser fordelt som prod (21 538 hændelser, §100), heraf 3 000 på én Eksempel-person, 20 tekstpubliceringer på samme person et udgavesæt med 800 personer og et cutover-sæt uden handling med 1 200 publiceringshændelser på lige så mange personer (prod: 1 112 i ét sæt, målt 21/12), heriblandt den målte person, kører `ANALYZE` og `maal.sql`. Prod-kopien måles først i generalprøven (Task 11); er den over grænsen dér, går arbejdet tilbage hertil. Kør på en lokal testbase.
- [ ] **Step 2: Beslutning:** median for alle `MAAL historik_*` ≤ 300 ms lokalt (prod-kravet er 1 s; margin for prods mindre maskine). Ellers omlægges opslaget: find først postens fakta, relationer, påstande og narrativer, derefter kun deres hændelser (evt. med et indeks, der er målt at hjælpe netop den form). Et indeks på `(tabel, (row_pk->>'id'))` alene hjælper ikke den nuværende form (målt 212 mod 217 ms, review af Task 5) og tilføjes ikke uden omlægningen.
- [ ] **Step 3: Kør** testbasen hele vejen og grupperne fra Task 5-7 → grønt; kom der en ændring i blokken, også opgraderingstestene fra Global Constraints.
- [ ] **Step 4: Commit** `perf(db): målt historikkens svartid; <opslaget omlagt|ingen omlægning nødvendig> (#552)` (beskeden nævner medianerne)

### Task 10: Verify-enheden låst, opgraderingstest og tilbagerulning

**Files:**
- Modify: `db-verify.sql` (enheden får md5-pins af `prosrc` for alle nye og ændrede funktioner i blokken, mønster db-verify:16076-16099, med signatur, `search_path` og klient-ACL)
- Create: `docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql`, `tools/redaktion-etape1-ddl/gen-fortryd.sh`
- Modify: `tests/sql/test-redaktion-etape1-upgrade.sh` (skelettet fra Task 1, udvidet i Task 2-9; CI-trinnet står allerede fra Task 1)

**Interfaces:**
- Consumes: hele blokken. Produces: tilbagerulningsfilen, som runbooken bruger.

Tilbagerulningsfilen genereres af `gen-fortryd.sh` fra en lokal base bygget af `a76db943`: `pg_get_functiondef` + REVOKE/GRANT for de syv erstattede funktioner (`begin_change_set`, `red_slet_relation`, `red_sammenlaeg_estate`, `red_publicer_udgave`, `red_placer_sted` og `red_saet_estate` med gamle signaturer, `private.person_purge_undtagelser`), derefter `DROP FUNCTION` af de nye signaturer og de nye hjælpere, `DROP INDEX` af blokkens indeks og til sidst `ALTER TABLE change_set DROP COLUMN handling_noegle`. Filen har egen ramme (`SET LOCAL lock_timeout`, `NOTIFY pgrst`), ingen BEGIN/COMMIT.

- [ ] **Step 1: Udvid testen** (skelettets trin står allerede: hash, basens sidste blok, blok-vagt, rød enhed før, blokken to gange, katalogparitet, grøn enhed, testlisten `test-tillid-noegle.sql`, `test-tillid-spaerring.sql` og grupperne `find`, `linjer`, `handling` i `test-tillid-historik.sql`): blok-vagten skærpes til, at blokkens funktioner er ordret de tilsvarende schema.sql-afsnit; enhedens md5-pins er grønne, og en ændret krop i én af dem giver præcis `VERIFY_FAILED: redaktion-etape1`; fuld `run-db-verify-disposable.sql` grøn på den opgraderede base; kør tilbagerulningsfilen → katalog = basens og md5 af de syv erstattede funktioner = basens; kør blokken igen → katalog = frisk.
- [ ] **Step 2: Kør** `bash tests/sql/test-redaktion-etape1-upgrade.sh ci_e1_upgrade a76db94358ca2ac310eeb0bb61deb54a422d4395` → sidste linje `OK test-redaktion-etape1-upgrade`; dækningsguarden.
- [ ] **Step 3: Commit** `test(db): verify-pins og tilbagerulning for redaktion-etape1 fra prods SQL (#552)`

### Task 11: Prod-scriptet og runbooken

**Files:**
- Create: `tools/redaktion-etape1-ddl/koer-blok.zsh` (model: `tools/7b-l1b-ddl/koer-blok.zsh`, samme hærdning: præcise argumenter, SHA-256 af blok/før-fil/tilbagerulning/verify-enhed/`maal.sql` som konstanter, `--jeg-mener-det`, timeouts i transaktionen, `UDFALD UKENDT` ved mistet forbindelse, `E1_DDL_TEST=1` mod lokal socket), `tools/redaktion-etape1-ddl/foer.sql` (læser kun og sætter ikke selv transaktionstilstand; udskriver `ANTAL change_set <n>` og `ANTAL change_event <n>` og fejler med en kode, medmindre `server_version_num >= 160000`, md5 af de syv erstattede funktioner = værdierne fra `a76db943`, og kolonnen og de nye funktioner ikke findes), `docs/runbooks/2026-12-21-redaktion-etape1-ddl.md`
- Modify: `docs/database-current-state.md` (»kodeklar, ikke i prod« under en ny §101-overskrift), `tests/ikke-i-ci.txt` (scriptets lokale prøve)

Former: `koer-blok.zsh` (tørløb: udtræk + SHA-kontrol), `--backup` (pg_dump -Fc til `~/.private/redaktion-etape1/`, 0600, sha256), `--generalproeve <dumpfil>` (lokal `createdb e1_gp_<UTC>`, pg_restore, `ANALYZE`, `foer.sql` som før-måling (`maal.sql` kan ikke køre før blokken, fordi den kalder funktioner, blokken først opretter), blokken med tid og låserapport, verify-enheden, `maal.sql` efter, tilbagerulning og blokken igen. Basen er en prod-kopi med levende personer: ingen agent forbinder til den, scriptet udskriver kun tal og koder, og projektejeren dropper den selv efter målingen; scriptet minder om det til sidst med basens navn), `--foer` (`foer.sql` i en `READ ONLY`-transaktion), `--jeg-mener-det` (`foer.sql`, blokken og verify-enheden i én `psql -X -1`), `--efter` (READ ONLY: verify-enheden, `maal.sql` mod prod), `fortryd-ddl [--jeg-mener-det]`. Al udskrift er OK-linjer, `MAAL`/`ANTAL`-tal og fejlkoder.

- [ ] **Step 1: Prøv scriptet lokalt** med `E1_DDL_TEST=1` på en syntetisk base bygget af `a76db943` (aldrig en prod-kopi): tørløb, `--foer` (OK), `--jeg-mener-det` (OK), anden kørsel stoppet af `--foer`, `--efter` (OK, `ANTAL uden_subjekt_ufundet 0`), `fortryd-ddl --jeg-mener-det` (katalog = basens). Ukendt argument → exit 2.
- [ ] **Step 2: Runbook**: rækkefølge (grøn CI → PE's ja → `--backup` → `--generalproeve` → PE ser tallene → `--foer` → `--jeg-mener-det` → `--efter` → `get_advisors` (forventet kun `authenticated_security_definer_function_executable` for de tre nye) → opdatér §101 → merge), stopkriterier (i `--generalproeve`: en `MAAL historik_*`-median > 700 ms på prod-kopien på projektejerens maskine → stop før prod; tilbage til Task 9 med indeks, ny blok-SHA og ny CI-kørsel. De 700 ms er en grov sigte, fordi maskinen ikke er prods; det reelle krav (1 s) måles først i `--efter`: median > 1000 ms → PR 3 merges ikke, før det er rettet; funktionerne er rene læsere og rulles ikke tilbage for det), at `e1_gp_<UTC>` droppes af projektejeren efter målingen (allerede ni prod-kopier i karantæne), tilbagerulning, og at `tools/7b-l1b-ddl/koer-blok.zsh` og dens `fortryd-ddl` ikke må køres efter denne blok (de ville genskabe eller afvise de ændrede `red_publicer_udgave` og `person_purge_undtagelser`).
- [ ] **Step 3: Commit** `docs(runbook): prod-kørsel af redaktion-etape1 med generalprøve og måling (#552)`

---

## Efter planen (controller og projektejer, ikke implementer)

- **CORS-forprøve: KØRT 20/12 (controller).** OPTIONS mod `…/rest/v1/rpc/hist_for_subjekt` med `Access-Control-Request-Headers: authorization,apikey,content-type,x-daa-handling` gav `access-control-allow-headers: authorization,apikey,content-type,x-daa-handling` og `allow-origin: *`. Headeren holder; PR 3's design står.
- **Prods Postgres: 17.6** (`server_version_num` 170006, læst 20/12 via read-only MCP). `--foer`-kontrollen `>= 160000` beholdes som vagt.
- Hele CI-jobbene lokalt (node + SQL); draft-PR med titlen `[MERGE IKKE – prod-DDL først] feat(db): redaktionens tillid, databasedelen (#552)` og linjen »mobil: fejlkoden `RELATION_BOGENS_UDSAGN` oversættes via @daa/core her; nyt historikpanel og øvetilstand følger i issue #…« (issue oprettes). Skriv i #397, at fuld personsletning ikke rydder navne i andres gamle tekster i `change_event` (spec »Sikkerhed«).
- Opus-review af hele grenen før prod (projektets regel). Tjek `origin/main` for nye DB-ændringer før push og før prod-DDL.
- Projektejeren kører runbooken. Merge først efter `--efter` er grøn; derefter PR 3.
