# Steder fase 4: kørsel af de godkendte stedafgørelser — implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Byg den generator, datablok, fortryd-runbook og test, der fører de 328 godkendte stedafgørelser ind i prod
gennem de eksisterende writere, alt-eller-intet og fortrydeligt.

**Architecture:** En Python-generator (kun stdlib, `python3 -I`) læser de private input, opløser afgørelserne til
writer-kald, simulerer writerne for at forudsige eftertilstanden og skriver `plan.json` + `datablok.sql`. Blokken
kører i én transaktion som ejer med redaktørens uid. Den skriver facit i generalprøven og sammenligner med facit i
prod. En separat fortryd-SQL bruger kørslens kvittering. Ingen DDL.

**Tech Stack:** Python 3 (stdlib), PostgreSQL 17 / plpgsql, bash-testscripts som de eksisterende i `tests/sql/`.

**Spec:** `docs/superpowers/specs/2026-12-11-steder-fase4-koersel-design.md` (skrevet efter
`docs/superpowers/specs/2026-12-10-steder-navneform-design.md`; writerne i `schema.sql`).

## Global Constraints

- Ingen DDL og ingen ændring i `schema.sql`, `db-migrations.sql`, `db-rls.sql` eller `db-verify.sql`.
- Generator, fortryd og hjælpescripts kører med `python3 -I` og bruger kun stdlib. Søskendemoduler indlæses via sti,
  som `tools/kort-wikidata/runbook.py:_laes_modul`.
- Private filer: ud-stier skal ligge under `~/.private/` og uden for ethvert git-checkout. Mapper får 0700 og filer
  0600. Overtrædes det, afvises kørslen med `STEDER_FASE4_STI`. Det gælder plan, SQL, facit, kvittering, psql-udskrift,
  log og backup. Filer overskrives aldrig.
- Testdata er opdigtede: negative id'er og navne som »Testrup Kirke«. Ingen rigtige personer eller steder fra
  afgørelserne må stå i repoet, i fixtures eller i commit-beskeder.
- SQL-filerne har ingen BEGIN/COMMIT og ingen psql-metakommandoer. Hver fil starter med kortrunbookens
  transaktionsvagt (`tools/kort-wikidata/runbook.py:612-626`): markøren `steder_fase4.transaktion` sættes
  transaktionslokalt til `pg_current_xact_id()` og læses i næste sætning. Afviger den, rejses
  `STEDER_FASE4_IKKE_EN_TRANSAKTION`; er `standard_conforming_strings` ikke `on`, rejses
  `STEDER_FASE4_STANDARD_STRINGS`.
- Fejlkoder (præfiks i `RAISE EXCEPTION`-teksten):
  - `STEDER_FASE4_IKKE_EN_TRANSAKTION`
  - `STEDER_FASE4_STANDARD_STRINGS`
  - `STEDER_FASE4_TILSTAND`
  - `STEDER_FASE4_FOERBILLEDE`
  - `STEDER_FASE4_EFTER`
  - `STEDER_FASE4_FORTRYD_KVITTERING`
  - `STEDER_FASE4_STI` (kun Python)
  - `STEDER_FASE4_REGEL` (kun Python, med reglens nummer)
- Beviset er sidste udskriftslinje og har formen
  `STEDER_FASE4_BEVIS tilstand=<skriv|sammenlign> input=<sha>,<sha>,<sha>,<sha> plan=<sha> kald=<n> saet=<n> foerste=<id> sidste=<id> detaljer=<n> offentlige=<n>`.
- Tilstand: blokken *sammenligner*, når den midlertidige tabel `pg_temp.steder_fase4_facit` findes og ikke er tom. Den
  *skriver* facit, når tabellen mangler og `current_setting('app.steder_fase4_generalproeve', true) = 'ja'`. Ellers
  rejser den `STEDER_FASE4_TILSTAND`.
- Låserækkefølge i blokken:
  1. `pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))`;
  2. `private.steder_struktur_laas()`;
  3. godser `FOR NO KEY UPDATE`, steder `FOR UPDATE` og fakta `FOR NO KEY UPDATE`, hver mængde i stigende id-orden.
- Låserækkefølge i fortryd:
  1. narrativkontraktlåsen delt: `hashtextextended('daa-narrative-record-contract',0)`;
  2. `daa-fortryd-slet` eksklusiv;
  3. strukturlåsen.
- Blokken kører som sessionens ejer. `request.jwt.claim.sub` sættes til redaktørens uid, som generatoren får som
  argument. Anon-kontrollen sker med `SET LOCAL ROLE anon`, mens claim'en er tom, og bagefter `RESET ROLE`.
- Ændringssæt: `set_config('app.change_set_id','',true)` før hvert muterende kald, og blokken beviser, at den er tom.
  Hvert kald får sit eget sæt med operation `steder`.

## Review Focus

1. **Afgørelser, der ikke ændrer noget** (`behold` med samme navn, type og forælder; `red_opret_sted`, der genbruger
   et sted): de åbner intet sæt. Planen skal forudsige det, og efterkontrollen må ikke fejle på et forventet manglende
   sæt. Testes i Task 2 og Task 5.
2. **En kæde A→B→C, hvor A er uden detalje og B har en:** generatoren afviser med `STEDER_FASE4_REGEL 7`. Testes i
   Task 2.
3. **Et faktum, der flyttes ind på et kildested efter `foer.json`:** blokken stopper med `STEDER_FASE4_FOERBILLEDE`, før
   noget er skrevet. Testes i Task 5.
4. **Prod-kopi med forskudte sekvenser:** facit fra én kopi består på en anden, hvor nye id'er er anderledes. Testes i
   Task 5.
5. **Et skjult faktum med detalje:** den privilegerede kontrol og anon-kontrollen giver begge præcis den offentlige
   forventning. Testes i Task 5.

---

## Filer

| Fil | Ansvar |
|---|---|
| `tools/steder-fase4/indlaes.py` | input, sha, stivagt, normalisering (`stedform_norm` i Python) |
| `tools/steder-fase4/oploes.py` | regel 1–4b + 6's opsætning: afgørelser → ordnede kald med stabile nøgler |
| `tools/steder-fase4/simuler.py` | writer-semantik i hukommelsen → eftertilstand, sæt-forventninger, regel 5/7-vagter |
| `tools/steder-fase4/sqlblok.py` | `datablok.sql` (låse, før-billede, kald, facit, efterkontrol, anon, bevis) |
| `tools/steder-fase4/generer.py` | CLI, der binder det hele og skriver `plan.json`/`datablok.sql` + `.sha256` |
| `tools/steder-fase4/foer.sql` | read-only udtræk → `foer.json` (kør med `psql -At`) |
| `tools/steder-fase4/fortryd.py` | fortryd-SQL fra kvitteringen |
| `tools/steder-fase4/test_*.py` | pytest, opdigtede data |
| `tests/sql/test-steder-fase4.sh` | blok + fortryd mod en syntetisk base |
| `docs/runbooks/2026-12-11-steder-fase4.md` | operatørens trin (generering, generalprøve, godkendelse, prod, fortryd) |
| `.github/workflows/ci.yml` | `tools/steder-fase4` i pytest-listen; nyt trin i jobbet `writer-1939-v50-db` |

---

### Task 1: Input, stivagt og normalisering

**Files:**
- Create: `tools/steder-fase4/indlaes.py`, `tools/steder-fase4/test_indlaes.py`, `tools/steder-fase4/__init__.py` (tom)

**Interfaces:**
- Produces:
  - `sti_privat(p: Path, rod: Path = Path.home()/'.private') -> Path`: returnerer den opløste sti, eller rejser
    `SystemExit('STEDER_FASE4_STI: …')`. Afviser, hvis stien ikke ligger under `rod`, eller hvis en forælder til den
    har `.git`.
  - `skriv_privat(p: Path, data: bytes) -> str`: opretter mapper med 0700, skriver filen atomisk med 0600 og
    returnerer sha256. Afviser med `STEDER_FASE4_STI`, hvis filen findes.
  - `sha256_fil(p: Path) -> str`.
  - `stedform_norm(s: str) -> str`: samme resultat som `private.stedform_norm` i `schema.sql`. Implementøren læser
    SQL-kroppen og gør præcis det samme.
  - `Input` (dataclass): `afgoerelser: list[dict]`, `samlet: dict[int, dict]`, `afvigelser: dict`, `foer: dict`,
    `sha: dict[str, str]` med nøglerne `afgoerelser`, `samlet`, `afvigelser`, `foer`.
  - `laes_input(afg: Path, saml: Path, afv: Path, foer: Path) -> Input`.
- `foer.json`-format (produceres af Task 6's `foer.sql`):
  `{"taget": "<iso>", "steder": [{id,navn,type,parent_id,lat,lon,wikidata_qid}], "fakta": [{id,sted_id,offentlig}], "godser": [{id,sted_id,godssted_id}], "navneformer": [{id,place_id,navneform,detalje,opslag}], "koblinger": [{fact_id,navneform_id}]}`.
- `afvigelser.json`-format:
  `{"detalje_ret": {"548": "…"}, "sammenlaeg": {"334": 332}, "nye_foraeldre": [{"navn","type","foraelder_id","foraelder_navn"}]}`.

- [ ] **Step 1: Skriv tests.**
  - `test_sti_uden_for_private_afvises`: en sti under `tmp_path` med `rod=tmp_path/'p'` giver SystemExit, og
    beskeden starter med `STEDER_FASE4_STI`.
  - `test_sti_i_git_checkout_afvises`: `rod/x/.git` findes → `rod/x/ud` afvises.
  - `test_skriv_privat_tilstande`: mappen får 0o700 og filen 0o600. Kald nr. 2 på samme fil afvises.
  - `test_stedform_norm`: mindst 6 par, der dækker store/små bogstaver, mellemrum, bindestreg/orddeling og
    tegnsætning, sådan som SQL-funktionen gør. Forventningerne skrives ud fra `schema.sql`'s krop.
  - `test_laes_input_sha`: sha'en for hver fil svarer til `hashlib.sha256` af filens bytes.
- [ ] **Step 2:** `python3 -m pytest tools/steder-fase4 -q -p no:cacheprovider` → FAIL (modul mangler).
- [ ] **Step 3:** Implementér `indlaes.py`.
- [ ] **Step 4:** Samme kommando → PASS.
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/__init__.py tools/steder-fase4/indlaes.py tools/steder-fase4/test_indlaes.py`, derefter
  `git commit -m "feat(steder): fase 4-generatorens input, stivagt og normalisering"`.

### Task 2: Opløsning og simulering (regel 1–7)

**Files:**
- Create: `tools/steder-fase4/oploes.py`, `tools/steder-fase4/simuler.py`, `tools/steder-fase4/test_oploes.py`

**Interfaces:**
- Consumes: Task 1 (`Input`, `stedform_norm`).
- Produces:
  - `Kald` (dataclass): `nr: int`, `afgoerelse: int | str`, `fn: str`, `args: dict`, `nogle_ud: str | None`.
    - `fn` er én af `red_opret_sted`, `red_ret_sted`, `red_sammenlaeg_sted` og `red_flyt_fakta_sted`.
    - `args` kan indeholde stabile nøgler `"ny:<norm>|<type>|<forælder>"` i stedet for id'er.
    - `nogle_ud` er nøglen for det id, et `red_opret_sted` returnerer.
  - `oploes(inp: Input) -> tuple[list[Kald], dict[int, dict]]`: returnerer kaldene i kørselsrækkefølge og pr.
    afgørelse `{"handling", "regler": [str], "kald": [nr]}` for alle afgørelser (328 i virkeligheden), også no-ops.
  - `Forventet` (dataclass):
    - `saet: dict[int, bool]` (kaldnr → om kaldet åbner et sæt);
    - `steder: dict[str, dict | None]` (id eller nøgle → {navn, type, parent}, eller None, hvis stedet slettes);
    - `fakta: dict[int, str]` (fact_id → sted-id/nøgle);
    - `navneformer: dict[tuple[str, str], dict]` ((ejer, norm) → {navneform, detalje, opslag});
    - `koblinger: dict[int, tuple[str, str]]`;
    - `detaljer: set[tuple[int, str]]` og `offentlige: set[tuple[int, str]]`.
  - `simuler(inp: Input, kald: list[Kald]) -> Forventet`. Den følger writernes kroppe i `schema.sql`:
    - `red_ret_sted`: det gamle navn bliver navneform, når `stedform_norm` er forskellig og ingen af typerne er
      `relativ_henvisning`. No-op, når intet ændres.
    - `red_opret_sted`: genbrug ved præcis ét stedsmatch.
    - `red_sammenlaeg_sted`: fakta, godser, børn og navneformer går til målet. Ukoblede fakta på kilden kobles til
      kildens form, når den har en detalje. Kilden slettes.
    - `red_flyt_fakta_sted`: formen slås op eller oprettes på målet, og en tom relativ kilde slettes.

  Regelbrud rejser `SystemExit('STEDER_FASE4_REGEL <n>: …')`.

- [ ] **Step 1: Skriv tests** på en lille fiktiv verden (helper `verden()` med steder -1…-20, fakta -101…-140, et
  par godser og navneformer). Én test pr. regel:
  - `test_regel1_samme_noegle_eet_sted`: to afgørelser foreslår samme nye sted → ét `red_opret_sted`.
  - `test_regel1_anden_type_stopper` → `STEDER_FASE4_REGEL 1`.
  - `test_regel1b_omdoebt_til_samme_noegle_binder`: binder, og intet `red_opret_sted` laves.
  - `test_regel1b_anden_foraelder_binder_ikke`: opretter.
  - `test_regel2_entydig_og_flertydig`: flertydig giver `STEDER_FASE4_REGEL 2`.
  - `test_regel2_cyklus_stopper`.
  - `test_regel3_kaede_dybeste_foerst`: A→B→C; kaldet for A kommer før B, og et opslag på A peger på C.
  - `test_regel4_behold_med_nyt_navn_er_omdoebning`.
  - `test_regel4b_opslag_false`: en afgørelse med en »flere steder«-opgave og #-listen giver `p_opslag=false`.
  - `test_regel5_omdoeb_med_detalje`: kaldene er `red_ret_sted` + `red_flyt_fakta_sted(samme sted, gammelt navn,
    detalje)`. Simuleringen giver detaljen på alle stedets fakta, og `saet` er True for begge.
  - `test_regel5_faktum_koblet_til_anden_form_stopper` → `STEDER_FASE4_REGEL 5`.
  - `test_regel6_pr_faktum`: stedet bliver relativt, afklarede fakta flyttes, og det tomme relative sted er
    `None` i `steder`. Et uafklaret faktum bliver stående.
  - `test_regel6_kilde_med_boern_stopper` → `STEDER_FASE4_REGEL 6`.
  - `test_regel7_detalje_ikke_i_egen_ordlyd_stopper`.
  - `test_regel7_kaede_A_uden_B_med_detalje_stopper`.
  - `test_regel7_laant_form_med_egen_detalje_ok`: som #60. Formens tekst står ikke i ordlyden, men detaljen gør.
  - `test_noop_aabner_intet_saet`: `behold` uden ændring giver `saet[nr] is False`; `red_opret_sted`-genbrug ligeså.
  - `test_afvigelser_anvendes`: `detalje_ret`, `sammenlaeg` og `nye_foraeldre` slår igennem i kaldene.
  - `test_alle_afgoerelser_regnskab`: hvert afgørelses-id har en post i det andet returelement.
  - `test_offentlige_er_delmaengde`: `offentlige` ⊆ `detaljer`, og kun fakta med `offentlig: true` er med.
- [ ] **Step 2:** pytest → FAIL.
- [ ] **Step 3:** Implementér `oploes.py` og `simuler.py`. Rækkefølgen af kald:
  1. nye steder (forældre før børn);
  2. omdøbninger og `behold`, herunder regel 5;
  3. sammenlægninger, dybeste kilde først;
  4. `pr_faktum`.

  Regel 7 evalueres pr. kald på simuleringens aktuelle modtagere.
- [ ] **Step 4:** pytest → PASS.
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/oploes.py tools/steder-fase4/simuler.py tools/steder-fase4/test_oploes.py`, derefter
  `git commit -m "feat(steder): fase 4-opløsning og simulering af writerne (regel 1-7)"`.

### Task 3: SQL-blokken og generatorens CLI

**Files:**
- Create: `tools/steder-fase4/sqlblok.py`, `tools/steder-fase4/generer.py`, `tools/steder-fase4/test_generer.py`

**Interfaces:**
- Consumes: Task 1 og Task 2.
- Produces:
  - `byg_blok(inp: Input, kald: list[Kald], forv: Forventet, redaktoer_uid: str, plan_sha: str) -> str`.
  - CLI: `python3 -I tools/steder-fase4/generer.py <afgørelser> <samlet> <afvigelser> <foer.json> <ud-mappe> <redaktør-uid>`.
    Den skriver `plan.json`, `datablok.sql` og deres `.sha256` (format `<sha>  <navn>`) og udskriver de to shaer.
  - `plan.json`: `{"input_sha": {...}, "afgoerelser": {id: {...}}, "kald": [...], "forventet": <Forventet som JSON>}`.
- Blokkens rækkefølge (hver del er sin egen `DO`-sætning, så fejlkoderne kan skelnes):
  1. Transaktionsvagten, og `SET LOCAL lock_timeout = '10s'` og `statement_timeout = '110s'`.
  2. Tilstandsvalget (se Global Constraints). Midlertidige tabeller:
     - `pg_temp.steder_fase4_id(noegle text primary key, id bigint unique)`;
     - `pg_temp.steder_fase4_saet(kald int, afgoerelse text, saet bigint)`;
     - i skrive-tilstand `pg_temp.steder_fase4_facit(kald int, nr int, tabel text, op text, noegle text, digest text)`.
  3. Låsene i den globale rækkefølge, over de id'er fra `foer.json`, som kaldene rører.
  4. Før-billedet. Én forespørgsel pr. del i spec'ens »Før-billedet«, der sammenligner med literaler fra `foer.json`.
     Ved afvigelse rejses `STEDER_FASE4_FOERBILLEDE: <del> <id>`.
  5. Kaldene, ét pr. `DO`-sætning, efter dette mønster:
     - nulstil `app.change_set_id` og bevis, at den er tom;
     - kald writeren med id'er slået op i `steder_fase4_id`;
     - gem det returnerede id under `nogle_ud`;
     - gem sæt-id'et (`current_setting('app.change_set_id')` efter kaldet, eller NULL);
     - tjek forventningen om sæt/intet sæt.

     Hændelser oversættes til `(tabel, op, naturlig nøgle, digest)`. Den naturlige nøgle har formen `<tabel>:<id>`
     for eksisterende rækker, `fact_stedform:<fact_id>`, nyt sted = planens nøgle, og ny navneform =
     `<ejer-nøgle>|<stedform_norm>`. Digest er md5 af før/efter-JSON med nye id'er erstattet af nøgler. Hændelserne
     enten skrives til facit eller sammenlignes med facit. Ved afvigelse rejses
     `STEDER_FASE4_EFTER: kald <nr> facit`.
  6. `SET CONSTRAINTS ALL IMMEDIATE`, derefter efterkontrollen mod `forventet` som literaler. Ved afvigelse rejses
     `STEDER_FASE4_EFTER: <del>`.
  7. Den privilegerede GDPR-kontrol: `(fact_id, detalje)` med `public.entitet_offentlig('fact'…)` sand skal være
     præcis `offentlige`.
  8. Anon-kontrollen: `set_config('request.jwt.claim.sub','',true)` og `SET LOCAL ROLE anon`. Viewet læses for de
     berørte fakta, sammenlignes med literaler, og så `RESET ROLE` og claim'en sættes igen.
  9. Kvitteringen: `SELECT` af `steder_fase4_saet` med pr. sæt et digest af dets hændelser, som
     `md5(string_agg(tabel||op||pk::text||md5(coalesce(foer,'{}')::text)||md5(coalesce(efter,'{}')::text) ORDER BY id))`,
     udskrevet som linjer `STEDER_FASE4_KVITTERING <kald> <afgørelse> <sæt> <digest>`. I skrive-tilstand udskrives
     facit også, som linjer `STEDER_FASE4_FACIT …`.
  10. Beviset.

- [ ] **Step 1: Skriv tests.**
  - `test_blok_har_ingen_begin_commit_eller_metakommandoer`.
  - `test_blok_starter_med_transaktionsvagt`.
  - `test_laase_raekkefoelge`: positionen af `daa-fortryd-slet` < `steder_struktur_laas` < første `FOR`.
  - `test_hvert_kald_nulstiller_saet`: antallet af `set_config('app.change_set_id', ''` er større end eller lig
    antallet af kald.
  - `test_redaktoer_uid_er_literal_og_valideret`: en ikke-UUID giver SystemExit.
  - `test_cli_skriver_sha_filer_og_overskriver_ikke`.
  - `test_cli_afviser_ud_uden_for_private` (brug `rod`-hook via miljøvariablen `STEDER_FASE4_PRIVAT_ROD`, som kun
    testene sætter).
  - `test_sha_deterministisk`: to kørsler giver samme sha.
  - `test_bevis_linje_format`: en regex matcher bevislinjen i Global Constraints.
- [ ] **Step 2:** pytest → FAIL.
- [ ] **Step 3:** Implementér. Alle tekster skrives som dollar-citerede literaler med et tag, der ikke findes i data;
  findes tagget i en tekst, afvises den, som `_tekst` i kortrunbooken.
- [ ] **Step 4:** pytest → PASS.
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/sqlblok.py tools/steder-fase4/generer.py tools/steder-fase4/test_generer.py`, derefter
  `git commit -m "feat(steder): fase 4-datablok og generatorens kommandolinje"`.

### Task 4: Fortryd fra kvitteringen

**Files:**
- Create: `tools/steder-fase4/fortryd.py`, `tools/steder-fase4/test_fortryd.py`

**Interfaces:**
- Consumes: kvitteringslinjerne fra Task 3 (gemt psql-udskrift) og `plan.json`.
- Produces: CLI `python3 -I tools/steder-fase4/fortryd.py <psql-udskrift> <plan.json> <foer.json> <ud.sql>`, som
  skriver `fortryd.sql` + `.sha256`. Filens indhold:
  1. transaktionsvagt;
  2. låsene i fortrydelsens rækkefølge (Global Constraints);
  3. genberegning af hvert sæts digest med samme udtryk som i Task 3, trin 9. Afvigelse rejser
     `STEDER_FASE4_FORTRYD_KVITTERING <sæt>`;
  4. ét `SELECT public.red_fortryd_change_set(<sæt>, false);` pr. sætning, i omvendt rækkefølge, med redaktørens
     claim sat;
  5. sammenligning af de berørte domænerækker med `foer.json` (steder, fakta.sted_id, navneformer, koblinger,
     godser). Afvigelse rejser `STEDER_FASE4_EFTER: fortryd <del>`;
  6. `STEDER_FASE4_FORTRYDT saet=<n>`.

- [ ] **Step 1: Skriv tests.**
  - `test_omvendt_raekkefoelge`.
  - `test_eet_kald_pr_saetning`.
  - `test_laase_raekkefoelge_fortryd`.
  - `test_manglende_kvittering_afvises`: en udskrift uden kvitteringslinjer giver SystemExit.
  - `test_kvittering_med_ukendt_saet_afvises`: et sæt, der ikke står i planens kald, giver SystemExit.
- [ ] **Step 2:** pytest → FAIL. **Step 3:** Implementér. **Step 4:** pytest → PASS.
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/fortryd.py tools/steder-fase4/test_fortryd.py`, derefter
  `git commit -m "feat(steder): fortryd af hele fase 4-kørslen fra kvitteringen"`.

### Task 5: SQL-test mod en syntetisk base, og CI

**Files:**
- Create: `tests/sql/test-steder-fase4.sh`, `tests/sql/fixtures/steder-fase4/` (fiktive input-JSON + seed-SQL)
- Modify: `.github/workflows/ci.yml`: tilføj `tools/steder-fase4` i pytest-listen (linje ~226) og et trin efter
  »Kortets koordinater · datablokken …« i `writer-1939-v50-db` med navnet
  `Steder fase 4 · datablokken, facit og fortryd`, der kører `bash tests/sql/test-steder-fase4.sh ci_steder_fase4`.

**Interfaces:**
- Consumes: Task 1–4's CLI'er. Basen bygges som i `tests/sql/test-kort-spor2-datablok.sh`:
  `evidence-promotion-bootstrap.sql` → `schema.sql` → `db-rls.sql`, plus et fixtur-seed med en redaktørprofil og
  fiktive steder, fakta og personer. Mindst én person er levende/privat og har et faktum, der får en detalje.
- Generatoren peges på en privat testrod via `STEDER_FASE4_PRIVAT_ROD` = en `mktemp -d`-mappe uden for repoet.

- [ ] **Step 1: Skriv scenarierne** (hver på sin kopi af basen, `createdb -T`):
  - **A**:
    - generalprøve i skrive-tilstand giver bevis og facit;
    - på en ny kopi, hvor sekvenserne er rykket med `SELECT setval(…)` +17 på `place` og `place_navneform`: prod i
      sammenligningstilstand giver bevis, og eftertilstanden svarer til planen;
    - fortryd giver `STEDER_FASE4_FORTRYDT`, og domænerækkerne er lig før-kopien (md5 af sorterede udtræk).
  - **B**: et faktum flyttet ind på et kildested efter `foer.json` → `STEDER_FASE4_FOERBILLEDE`, og intet er ændret.
  - **C**: facit med én ændret digest → `STEDER_FASE4_EFTER: kald`, og intet er ændret.
  - **D**: uden facit og uden flag → `STEDER_FASE4_TILSTAND`.
  - **E**: blok eller fortryd uden transaktion (`psql` uden `-1`) → `STEDER_FASE4_IKKE_EN_TRANSAKTION`.
  - **F**: det skjulte faktum har detalje i den privilegerede tabel. Anon ser præcis den offentlige mængde, og blokken
    består.
  - **G**: efter kørslen sletter en personsletning ét af sættenes faktahændelser (`red_slet_person_helt` på en fiktiv
    person med et flyttet faktum). Fortryd → `STEDER_FASE4_FORTRYD_KVITTERING`, og intet er fortrudt.

  Ved succes droppes alle baser, scriptet har oprettet; ved fejl bliver de stående. Exit ≠ 0 ved første fejl.
- [ ] **Step 2:** Kør lokalt mod testklyngen:
  `PGHOST=/private/tmp/claude-501/s/643652472193/scratchpad PGPORT=5501 PGUSER=postgres bash tests/sql/test-steder-fase4.sh lok_sf4`.
  Forventet: `OK: A B C D E F G`, exit 0.
- [ ] **Step 3:** `python3 -m pytest tools/steder-fase4 -q -p no:cacheprovider` → PASS.
- [ ] **Step 4:** Commit:
  `git add tests/sql/test-steder-fase4.sh tests/sql/fixtures/steder-fase4 .github/workflows/ci.yml`, derefter
  `git commit -m "test(steder): fase 4-datablok, facit og fortryd mod syntetisk base"`.

### Task 6: Udtræk og runbook

**Files:**
- Create: `tools/steder-fase4/foer.sql`, `docs/runbooks/2026-12-11-steder-fase4.md`

**Interfaces:**
- `foer.sql`: én read-only `SELECT json_build_object(...)`, der giver formatet fra Task 1 for **alle** steder,
  navneformer og koblinger samt fakta og godser med `sted_id` eller `godssted_id` ≠ NULL. `offentlig` =
  `public.entitet_offentlig('fact', f.id)`. Ingen navne eller tekster om personer.
- Runbook-trin:
  1. `foer.sql` mod prod (read-only) → `~/.private/steder-fase4/foer-<UTC>.json`;
  2. `tjek_idnavn.py`;
  3. generering;
  4. generalprøve på en frisk kopi med `SET app.steder_fase4_generalproeve = 'ja'`, gem udskriften, og skriv
     `facit.json` ud fra `STEDER_FASE4_FACIT`-linjerne med generatorens hjælpekommando `generer.py --facit
     <udskrift>`;
  5. fortryd-prøve på kopien;
  6. anon-REST mod viewet på kopien;
  7. projektejerens godkendelse: en fil `godkendelse.json` med de seks shaer (fire input, `plan.json`,
     `datablok.sql`) + `facit.json`'s sha;
  8. prod-scriptet `~/.private/steder-fase4/prod.zsh`, kun i projektejerens shell. Det tjekker shaerne fra
     `godkendelse.json`, afviser hvis `PGOPTIONS` nævner `steder_fase4_generalproeve`, tager backup, indlæser facit,
     kører blokken med `psql -1` og gemmer udskriften;
  9. §94 + changelog;
  10. oprydning af prod-kopien efter måling og ja.

  Linket fra `foer.json` til prod er højst et døgn gammelt; ellers startes forfra fra trin 1.

- [ ] **Step 1:** Tilføj `--facit <udskrift> <ud>` til `generer.py` (Task 3's fil), og en test
  `test_facit_fra_udskrift` i `test_generer.py`: FACIT-linjerne bliver til JSON-filen, der skrives privat og ikke
  overskrives.
- [ ] **Step 2:** Kør `foer.sql` mod den lokale syntetiske base fra Task 5 (tilføj det som scenarie **A0** i
  testscriptet: udtrækket fra seed-basen svarer til fixturens `foer.json`).
- [ ] **Step 3:** Skriv runbooken med trinene ovenfor og kommandoerne præcis som CLI'erne tager dem.
- [ ] **Step 4:** pytest og SQL-testen → PASS.
- [ ] **Step 5:** Commit: `git add tools/steder-fase4/foer.sql tools/steder-fase4/generer.py
  tools/steder-fase4/test_generer.py tests/sql/test-steder-fase4.sh docs/runbooks/2026-12-11-steder-fase4.md`,
  derefter `git commit -m "docs(steder): runbook og før-udtræk til fase 4"`.

---

## Efter planen (ikke kode; kræver projektejeren)

Merge af PR'en (ingen DDL, så den kan merges, når CI er grøn). Derefter runbookens trin 1–10. Prod kun efter
projektejerens ja til `godkendelse.json`.
