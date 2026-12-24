# Redaktionen, etape 2, PR 2 »Embeder og godser« (database, web, mobil) — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Godkendt af projektejeren 2026-12-22; PR 1 er merget (#867, 23/12), og projektejeren har 23/12 sagt ja til at bygge denne lokalt med underagenter. Kørslen i prod er **ikke** godkendt.

**Goal:** Redaktøren kan tilføje, rette og fjerne egne embeder med kilde, rette ejerforhold og rette sin egen oplysning igen uden at efterlade den gamle hos læseren.

**Architecture:** Én navngiven blok `redaktion-etape2` sidst i `db-migrations.sql` med to nye funktioner efter samme mønster som ejerforholdene og én ny parameter på `red_edit_oplysning`. Webben bygger videre på PR 1's side og formular. Blokken køres i prod efter grøn CI og før merge, fra projektejerens shell.

**Tech Stack:** PostgreSQL 17 (plpgsql), bash/zsh, TypeScript, React, React Native (kun én tekst), vitest, jest, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-22-redaktion-arbejdsgange-design.md`, afsnit 7.3 (»Rettes redaktørens egen oplysning igen«), 7.4, 7.6 og 7.7. Bygger på PR 1: `2026-12-22-redaktion-etape2-pr1-samlet-web.md`.

## Global Constraints

- Starter først, når PR 1 er merget. Gren: `feat/redaktion-etape2-embeder`.
- **Prod røres ikke uden projektejerens ja til netop den kørsel.** Godkendelsen af designet dækker ikke prod.
- `schema.sql` er source of truth. Hver ny eller ændret funktion står ordret ens dér og i blokken. Blokken kan køres to gange.
- Blokramme: `-- BEGIN redaktion-etape2` / `SET LOCAL lock_timeout = '2s';` / `SET LOCAL statement_timeout = '30s';` / `SET LOCAL search_path TO public;` … nulstilling af de tre / `NOTIFY pgrst, 'reload schema';` / `-- END redaktion-etape2`. Ingen BEGIN/COMMIT. Verify-enhed `redaktion-etape2` sidst i `db-verify.sql` med `VERIFY_FAILED:`- og `OK:`-linjer.
- Nye klientfunktioner er `SECURITY DEFINER`, `SET search_path=public`, afviser alle andre end redaktionen, `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`, `GRANT EXECUTE … TO authenticated`. De står på de **tre** lister: `red_allow_list` i `db-rls.sql`, `$public_red_acl_verify$` i `db-verify.sql` og ACL-blokken i `db-migrations.sql`. Ingen anon-adgang.
- Bogens påstand ændres eller slettes aldrig af disse funktioner. Intet ændringssæt åbnes, før al validering er bestået.
- Ændringssættets tekst rummer kun id'er; rolle og periode må ikke stå der.
- `red_tilfoej_relation`, `red_ret_ejerforhold`, `red_slet_relation`, `red_slet_oplysning` og `red_fortryd_change_set` ændres ikke.
- Lokal base som i PR 1-planens Task 1, nyt navn hver gang, aldrig `dropdb`. Efter hver blokændring: `run-db-verify-disposable.sql` uden `VERIFY_FAILED`, dækningsguarden og de opgraderingstests, CI kører på HEAD's hele `db-migrations.sql`.
- Testdata, commits og forbudte filer som i PR 1.

## Kontrakten

```sql
red_tilfoej_embede(p_person_id bigint, p_organisation_id bigint, p_rolle text, p_periode_raw text, p_naevnt_som boolean,
                   p_source_id bigint, p_side_trykt text, p_citat text) RETURNS bigint   -- relationens id
red_ret_embede(p_relation_id bigint, p_rolle text, p_periode_raw text, p_naevnt_som boolean, p_forventet jsonb) RETURNS bigint  -- ny påstand
  -- p_forventet = {"rolle", "periode_raw", "period_type", "valgt_assertion_id"}; alle fire nøgler er påkrævet
red_edit_oplysning(…de ti nuværende…, p_erstat_egen boolean DEFAULT false) RETURNS jsonb  -- + "erstattet": true|false
```

| Fejlkode | SQLSTATE | Hvornår |
|---|---|---|
| `EMBEDE_ROLLE` | 22023 | rollen er tom eller et af systemets egne ord: `afbildet`, `samme_som`, `ikke_samme_som`, `hører_under`, `sammenlagt_i`, `gren_af`, `henviser_til`, `fejlpost_af`. Gælder tilføj og ret; sammenlignes med `lower(btrim(p_rolle))`, så »Afbildet« også afvises |
| `EMBEDE_PERIODE` | 22023 | tilføj: perioden er ikke tom og har intet årstal; begge: perioden slutter, før den starter |
| `EMBEDE_CITAT_TOMT` | 22023 | tilføj uden bogens ordlyd |
| `KILDE_UKENDT` | 22023 | tilføj uden kilde |
| `ORGANISATION_FINDES_IKKE`, `PERSON_FINDES_IKKE`, `RELATION_FINDES_IKKE` | P0002 | ukendt id |
| `EMBEDE_FORKERT_SLAGS` | 23514 | relationen er ikke person → organisation |
| `EMBEDE_KILDE_UKLAR` | 23514 | ret: der er ikke præcis én citation på den valgte påstand |
| `EMBEDE_AENDRET_IMENS` | PT409 | ret: tilstanden er ikke den forventede |
| `EMBEDE_FORVENTNING_MANGLER` | 22023 | ret: `p_forventet` mangler en nøgle |
| `EMBEDE_UAENDRET` | 22023 | ret: intet er ændret |

## Review Focus

1. **Et embede har en anden periodetype end »nævnt som«** (fx `open_end`). En rettelse af rollen må ikke slette den (Task 3, `anden_periodetype_bevares`).
2. **Redaktørens gamle påstand er »bogens ord« fra en anden bog.** Den fjernes ikke, og svaret siger det (Task 1, `primaer_bevares`).
3. **En anden fane har allerede valgt en anden påstand.** Erstatning fjerner da intet (Task 1, `ikke_valgt_bevares`).
4. **En gammel telefonudgave eller en åben, gammel webfane kalder `red_edit_oplysning` med de ti gamle argumenter.** Kaldet virker som i dag (Task 1, `gammelt_kald`).
5. **Redaktøren retter et embede, redaktøren selv har tilføjet, og vil derefter fjerne det.** Det kan stadig fjernes (Task 3, `rettet_eget_kan_fjernes`).

---

### Task 0: Mål udgangspunktet

- [ ] **Step 1:** Læs den nyeste paragraf i `docs/database-current-state.md`, og find det commit, hvis SQL er i prod. Notér det som `PROD_SQL`. Åbne DB-PR'er (22/12: #776, #777, #778, #786 og #787) kan være kommet ind imellem.
- [ ] **Step 2:** Find den sidste blok i `db-migrations.sql`; den nye står efter den. Notér de nuværende md5-pins for `private.relationers_oprindelse(bigint[])` og `private.historik_handling_regel()` i `db-verify.sql`.
- [ ] **Step 3:** `git grep -n "red_edit_oplysning" -- '*.sql' '*.sh' '*.tsv' '*.yml' '*.py'` giver hele listen over steder, der nævner funktionen; nogle scripts skriver signaturen med variabler (`$E10`). Sammenhold med `tests/ikke-i-ci.txt`, og notér de steder, CI kører. Den bruges i Task 1.
- [ ] **Step 4:** Byg en frisk base, og kør hele verify. Expected: `OK: full db-verify.sql completed`.

---

### Task 1: Erstat redaktørens egen oplysning

**Files:**
- Modify: `tests/sql/test-tillid-historik.sql`, `schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql` (også enhederne `kildevaelger-389` og `datograenser-564`, som skal godtage både 10 og 11 argumenter, så de er grønne i prod før og efter blokken), `tests/sql/person-purge-lock-inventory.tsv`, `.github/workflows/ci.yml`, øvrige steder fra Task 0 Step 3
- Create: `tests/sql/test-redaktion-erstat-egen.sql`
- Modify: `tests/sql/test-redaktion-laeservirkning.sql`, `packages/core/src/__tests__/fixtures/laeservirkning.json`

**Regler.** Er `p_erstat_egen` sand, tages fortryd/slet-låsen (delt, som `red_slet_oplysning`) før første rækkelås. Efter at den nye påstand er valgt, slettes den gamles citationer og påstand, når **alle** gælder: påstanden hører til et faktum (`target_type = 'fact'`; ellers ville et rettet embede miste sin evidens); `uforanderlig = false`; ingen af dens citationer har `kvalitet = 'primær'`; den var den valgte. Valget læses under `FOR UPDATE` på konklusionen, efter fortryd/slet-låsen. Ellers gemmes rettelsen uden at slette. Er parameteren falsk, er alt som i dag, også låsene. Den gamle signatur droppes i samme blok. Kendt rest med én redaktør: vælger en anden fane den gamle påstand midt i kaldet, får den en rå databasefejl.

**Historik.** Reglen for `red_edit_oplysning` i `private.historik_handling_regel()` tæller nu påstande. En erstatning rører to og ville miste »Fortryd«. Hovedtabellen ændres til `'assertion:INSERT'` med `maks` 1 (samme form som `'place:DELETE'`), så en samlet kørsel stadig ikke ligner én handling.

`private.historik_linjer_for` ville i dag give to linjer: »rettet« og »slettet«. CTE'en `valgt` udvides, så en slettet påstand udelades, når samme sæt flytter konklusionen fra den til en påstand, sættet selv indsætter. En almindelig sletning, hvor konklusionen flyttes til en påstand, der fandtes i forvejen, viser stadig sin linje. Den gamle **tekst** vises ikke, fordi historikken kun viser tekster, der stadig findes (beskyttelse ved personsletning); det ændres ikke. Datoer vises. Md5-pins for `historik_linjer_for` og `historik_handling_regel` opdateres.

**Låseinventaret.** Rækken for `red_edit_oplysning` i `person-purge-lock-inventory.tsv` får de nye led efter mønsteret i rækken for `red_slet_oplysning`: `assertion:DELETE` og `citation:DELETE` med deres triggere, den delte lås og konklusionens `FOR UPDATE`.

- [ ] **Step 1: Skriv testen:** `egen_erstattes` (én redaktørpåstand tilbage, konklusionen peger på den nye, `erstattet: true`); `bogens_bevares`; `primaer_bevares` (`erstattet: false`, begge findes); `ikke_valgt_bevares`; `standard_uaendret`; `gammelt_kald` med ti navngivne argumenter; `kun_redaktion` for anon, læser og forsker; `fortryd_genskaber` (den gamle påstand og citation er tilbage med samme id og er valgt); `handling_findes` (`private.historik_handling(cs)` = `red_edit_oplysning`); `relation_erstattes_ikke`; `historik_een_linje` for en dato (gammel → ny) og en titel (rettet, uden den gamle tekst); `almindelig_sletning_viser_linje`. Datoen i testen har `date_min`/`date_max`, for historikken viser grænserne og ikke datoteksten. Efter en anden erstatning af en titel viser også den første linje kun, at teksten er ændret; det er forventet og står i testen. Desuden får gruppen `handling` i `test-tillid-historik.sql` et kald, der erstatter (`th_h('red_edit_oplysning', …)`).
- [ ] **Step 2:** Kør på frisk base. Expected: FAIL, parameteren findes ikke. **Step 3:** Implementér i `schema.sql` og blokken.
- [ ] **Step 4:** Tilføj sagen `bedre_to_gange_erstat` til PR 1's facit: efter to rettelser står den første ikke i `facts`. Kør SQL-testen, kernetesterne, `test-tillid-historik.sql` (alle tre grupper) og hele verify. Expected: PASS.
- [ ] **Step 5: Commit** `feat(db): lad redaktøren erstatte sin egen oplysning (#552)`.

---

### Task 2: Tilføj og fjern et embede

**Files:**
- Modify: `schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`, `tests/sql/person-purge-lock-inventory.tsv`, `tests/sql/test-tillid-historik.sql`, `.github/workflows/ci.yml`
- Create: `tests/sql/test-redaktion-embeder.sql`

**Regler.**
- Følger `red_tilfoej_ejerforhold` trin for trin, også låserækkefølgen; kopilåsen hedder `daa-embede:<person>:<organisation>`, og organisationen læses `FOR SHARE`.
- Rollen trimmes og er ellers fri. Påstanden: `vaerdi_tekst` = rollen, `date_raw` = perioden, `uforanderlig = true`, `date_qualifier = 'floruit'` ved »nævnt som«. Relationens `period_type` = `'floruit'` eller NULL i samme indsættelse.
- Citationen laves med `private.red_kildecitation(kilde, side, true, citat)`. Konklusionen stemples `'Redaktør (embede)'`. Ændringssæt: operation `red_tilfoej_embede`, tekst `Tilføjede embede: person <id> → organisation <id>`, subjekt personen.
- Findes samme person, organisation, rolle, periode, »nævnt som« og kilde, returneres den fundne relation uden ændringssæt.
- `private.relationers_oprindelse` genkender parrene (`red_tilfoej_ejerforhold`, `Redaktør (ejerforhold)`) og (`red_tilfoej_embede`, `Redaktør (embede)`). Et sæt med den ene operation og det andet stempel tæller ikke. Fjernelsen er den nuværende `red_slet_relation`.
- `historik_handling_regel` får `('red_tilfoej_embede', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1)`.
- `test-tillid-historik.sql`, gruppen `handling`, kræver et præcist antal handlinger og et rigtigt kald for hver. Kaldet, `v_kan` og antallet (67 før denne PR) opdateres derfor i **samme commit** som reglen.
- Md5-pins og markørtjekket for `relationers_oprindelse` i `db-verify.sql` opdateres.

- [ ] **Step 1: Skriv testen:** `tilfoej_skriver_alt`; `naevnt_som_begge_steder`; hver fejlkode i kontraktens tabel for tilføj, og at ingen af dem efterlader et ændringssæt; `reserveret_rolle_afvises` for hvert ord og for »Afbildet«; `periode_saa_afvises` (»s.å.«); `periode_tom_ok`; `gentaget_kald_samme_id`; `anden_kilde_ny_relation`; `summary_uden_rolle`; `eget_kan_fjernes`; `bogens_kan_ikke_fjernes` (`RELATION_BOGENS_UDSAGN`); `forkert_stempel_er_bogens`; `ejerforhold_uaendret`; `fortryd_tilfoej`; `fortryd_fjern`; `kun_redaktion`; `to_samtidige_kald` via dblink giver én relation.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Testen, `test-tillid-historik.sql`, `test-tillid-spaerring.sql`, `test-byejendom-ejerforhold.sql` og hele verify. Expected: PASS.
- [ ] **Step 5: Commit** `feat(db): tilføj og fjern egne embeder med kilde (#552)`.

---

### Task 3: Ret et embede

**Files:**
- Modify: som Task 2, i samme testfil.

**Regler.**
- Låserækkefølge som `red_ret_ejerforhold`: fortryd/slet-låsen delt, organisationen `FOR SHARE`, relationen `FOR UPDATE`, konklusionen `FOR UPDATE`. Den forventede tilstand sammenlignes **efter** låsene med `IS NOT DISTINCT FROM`; tom tekst og NULL er det samme på begge sider (`nullif(btrim(…), '')`).
- Perioden må være tom, relativ (»s.å.«, »s.m.«) eller have et årstal. Kun en omvendt periode afvises.
- »Nævnt som« til: `date_qualifier` og `period_type` = `'floruit'`. Fra: begge NULL, men kun når `period_type` var `'floruit'`; andre periodetyper bevares.
- Ny påstand med `uforanderlig = false`. Citationen kopieres. Er perioden uændret, kopieres `date_min` og `date_max`; ellers er de NULL. Konklusionen stemples `'Redaktør (embede rettet)'`. Relationens `rolle`, `periode_raw` og `period_type` opdateres i samme sæt.
- Ændringssæt: operation `red_ret_embede`, tekst `Rettede embede <id>`, subjekt personen. Historikreglen har samme form som for tilføj, og `test-tillid-historik.sql` opdateres i samme commit som i Task 2.

- [ ] **Step 1: Skriv testen:** `rolle_rettet_bogens_paastand_uaendret`; `naevnt_som_til_og_fra`; `anden_periodetype_bevares`; `relativ_periode_ok`; `uden_periode_kan_rettes` med både NULL og `''` som forventet; `reserveret_rolle_afvises`; `aendret_imens` for hver af de fire nøgler; hver øvrig fejlkode for ret, uden ændringssæt; `uden_kilde_afvises`; `gods_afvises`; `rettet_eget_kan_fjernes`; `rettet_bogens_kan_ikke_fjernes`; `fortryd_ret`; `samtidig_ret` via dblink, hvor den sidste får `EMBEDE_AENDRET_IMENS`; `kun_redaktion`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Kør også `test-tillid-historik.sql` og hele verify. Expected: PASS.
- [ ] **Step 5: Commit** `feat(db): ret et embede mod bogen (#552)`.

---

### Task 4: »Fortryd«, historiktekster og fejltekster

**Files:**
- Modify: `packages/core/src/fortrydelse.ts` (`HANDLINGER_MED_FORTRYD`), `packages/core/src/historikTekst.ts`, `packages/core/src/ejerforhold.ts` (`godsFejlTekst` genkender også `EMBEDE_*` og `ORGANISATION_*`)
- Test: `fortrydelse.test.ts`, `historikTekst.test.ts` og en test af fejlteksterne i `packages/core/src/__tests__/`

- [ ] **Step 1: Skriv testene:** de to nye handlinger kan fortrydes; historikken siger »Tilføjede embede« og »Rettede embede«; erstatningens ene linje (Task 1) bliver til én sætning, også uden den gamle tekst; hver kode i kontrakten giver en dansk sætning uden koden.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS, også drifttesten mellem kernens liste og databasens.
- [ ] **Step 5: Commit** `feat(redaktion): vis og fortryd embeder i historikken (#552)`.

---

### Task 5: Opgradering fra prod og prod-scriptet

**Files:**
- Create: `tests/sql/test-redaktion-etape2-upgrade.sh`, `tools/redaktion-etape2-ddl/{foer.sql,gen-fortryd.sh,koer-blok.zsh,proev-lokalt.sh}`, `docs/runbooks/<dato>-redaktion-etape2-ddl.md`, `docs/runbooks/<dato>-redaktion-etape2-ddl-fortryd.sql`
- Modify: `.github/workflows/ci.yml`, `tests/ikke-i-ci.txt`

Mønstret er `tools/redaktion-etape1-ddl/` og `test-redaktion-etape1-upgrade.sh`.

- [ ] **Step 1: Skriv opgraderingstesten:** byg `PROD_SQL`, læg data ind, kør blokken to gange, og kræv samme katalog som en frisk HEAD-base (ACL sammenlignes semantisk). De ti gamle argumenter virker efter blokken. Fortryd-SQL'en giver `PROD_SQL`s katalog tilbage; findes der embeder oprettet med den nye funktion, stopper den med antallet i stedet for at gøre dem ufjernelige.
- [ ] **Step 2:** Kør. Expected: PASS. **Step 3:** `koer-blok.zsh` er bundet til blokkens hash, kræver `--jeg-mener-det`, måler før og efter og tager backup af de ændrede funktioners kroppe uden for repoet. `proev-lokalt.sh` prøver hele forløbet lokalt. Expected: grøn.
- [ ] **Step 4: Commit** `test(db): prøv opgradering og udrulning af etape 2 (#552)`.

---

### Task 6: Embeder på den samlede side

**Files:**
- Create: `web/src/redaktion/EmbedeForm.tsx`, `web/src/redaktion/__tests__/EmbedeForm.test.tsx`
- Modify: `web/src/data/redaktionWrite.ts` (`art: 'tilfoejEmbede' | 'retEmbede'`), `web/src/data/aendringTekst.ts`, `web/src/data/redaktionRead.ts` (`PersonRelation` får `rolleRaa`, `periodeRaa` og `valgtAssertionId`, alle `string | null`; `periodType` kom i PR 1), `web/src/redaktion/{LinjeListe,SamletPerson}.tsx`, `web/src/Redaktion.tsx` (»+ Tilføj hverv« åbner samme formular), `packages/core/src/__tests__/paritet.test.ts`

- »Tilføj« lægger på `nyesteId`. Rolleforslag er de forskellige roller, der allerede findes, i en `datalist`; fri tekst er tilladt.
- »Ret« har kun svaret »Vi har læst bogen forkert« og sender den tilstand, formularen blev åbnet med, som `p_forventet`. Under listen står: »Har du en bedre kilde? Det kan først rettes senere.« Er organisationen forkert, linkes til den gamle skærm.
- Er linjen samlet af flere rækker, vælges udgaven først.
- Har embedet ingen påstand (`oprindelse === 'ingen'`, fx lagt ind fra en ældre telefonudgave), er »Ret« erstattet af: »Embedet har ingen kilde og kan ikke rettes. Fjern det, og tilføj det igen med kilde.«
- »Fjern« vises ved `oprindelse === 'ingen'` som i dag og ellers kun ved `oprindelse === 'redaktion'` og bruger den nuværende `sletRelation` med bekræftelse.
- Efter `EMBEDE_AENDRET_IMENS` genhentes linjen, og formularen siger det.

- [ ] **Step 1: Skriv testene:** `tilfoej_sender_alt`; `kilde_og_citat_kraeves`; `saa_afvises_i_tilfoej_men_ikke_i_ret`; `naevnt_som_saettes_og_fjernes`; `ret_sender_forventet`; `uden_periode_kan_rettes`; `uden_paastand_forklares`; `aendret_imens_genhenter`; `fjern_kun_egne`; `samlet_linje_vaelg_udgave`; `gammel_knap_bruger_ny_form`; `oevetilstand_intet_kald`; `ugemt_advarsel`.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): tilføj og ret embeder på den samlede side (#552)`.

---

### Task 7: Godser og redaktørens egen oplysning

**Files:**
- Create: `web/src/redaktion/EjerforholdForm.tsx`, `web/src/redaktion/__tests__/EjerforholdForm.test.tsx`
- Modify: `web/src/data/redaktionWrite.ts` (`art: 'retEjerforhold'` → `red_ret_ejerforhold`; `redigerOplysning` får `erstatEgen?: boolean`), `web/src/data/aendringTekst.ts`, `packages/core/src/redaktionSvar.ts`, `packages/core/src/__tests__/paritet.test.ts` (`red_ret_ejerforhold` kun på web, følger i etape 7), `web/src/redaktion/svar/BedreOplysning.tsx`, `web/src/redaktion/LinjeListe.tsx`

- Ejerforhold: »Ret« spørger, hvilket forhold det gælder, når der er flere. Funktionen kender ikke den forventede tilstand, så formularen genlæser forholdet lige før »Gem« og stopper, hvis det er ændret. Vælges forpagter eller lejer, står der før »Gem«: »Vises ikke for læserne«. »Tilføj« linker til godsets side. »Ikke et gods« har intet »Ret«.
- Egen oplysning: `maalForBedreOplysning` giver nu `{ slags: 'ret', …, erstatEgen: true }` med redaktørens påstand i stedet for `lukket: 'egen'`. PR 1's test af linket til den gamle skærm ændres til den nye adfærd. Den gamle webskærm sender ikke parameteren.
- Svarer databasen `erstattet: false`, siger kvitteringen: »Den tidligere oplysning står stadig, fordi den er en bogs egne ord.«

- [ ] **Step 1: Skriv testene:** `flere_forhold_vaelg`; `forpagter_advarsel`; `forhold_aendret_imens`; `ikke_gods_intet_ret`; `egen_rettes_med_erstat`; `bogens_rettes_uden_erstat`; `erstattet_false_tekst`; `gammel_skaerm_uden_parameter`; og i kernen, at facit `bedre_to_gange_erstat` ikke viser den første værdi hos læseren.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér. **Step 4:** Expected: PASS.
- [ ] **Step 5: Commit** `feat(redaktion): ret ejerforhold og egne oplysninger (#552)`.

---

### Task 8: Mobilens »+ Tilføj hverv«

**Files:**
- Modify: `mobile/src/app/redaktion/person/[id].tsx` (knappen og dens ark), `packages/core/src/__tests__/paritet.test.ts`
- Test: den nuværende test af knappen ændres; `mobile/src/data/__tests__/redaktionWrite.test.ts` er uændret

- [ ] **Step 1: Skriv testen:** teksten »Tilføjes på web med kilde« står, hvor knappen var, og intet ark kan åbnes. Nuværende hverv vises som før, og andre brug af `tilfoejRelation` virker.
- [ ] **Step 2:** Expected: FAIL. **Step 3:** Implementér; kode, som kun knappen brugte, fjernes. **Step 4:** `npm test` og `tsc --noEmit` i `mobile/`. Expected: PASS.
- [ ] **Step 5: Commit** `fix(mobil): tilføj hverv kun på web med kilde (#552)`.

---

### Task 9: Slutkontrol, draft-PR og prod

- [ ] **Step 1:** E2e `tilfoej_ret_fjern_embede` i `web/e2e/redaktion-samlet.spec.ts`. Hele e2e-suiten og `python3 tools/ci-lokalt/ci_lokalt.py`. Expected: grønne.
- [ ] **Step 2:** Uafhængigt slutreview af grenen og et særskilt review af databaseblokken. Fund rettes i egne commits.
- [ ] **Step 3:** Push, og opret draft-PR med titlen `[MERGE IKKE – prod-DDL først] …`. »mobil:«-linjen: »hverv tilføjes kun på web indtil etape 2e (issue #552); resten følger i etape 7 (issue #<nummeret fra PR 1>)«.
- [ ] **Step 4:** Når CI er grøn: `git fetch`, og kontrollér, at origin/main ikke har fået nye DB-blokke siden `PROD_SQL`. Er der kommet nogen, gentages Task 0 og Task 5.
- [ ] **Step 5: Stop, og spørg projektejeren om prod-kørslen.** Efter ja kører projektejeren `koer-blok.zsh` i egen shell. Bagefter: verify-enheden er grøn, `get_advisors` giver intet nyt, og de gamle klienter virker.
- [ ] **Step 6:** Skriv kørslen i `docs/database-current-state.md` og `docs/changelog.md`, ret titlen til `[MÅ MERGES]`, og merge efter projektejerens ja.
- [ ] **Step 7: Projektejerens prøve** på computer og i telefonbredde: tilføj et embede, ret det, fjern det, giv en bedre oplysning to gange på samme linje, og brug »Fortryd«.
