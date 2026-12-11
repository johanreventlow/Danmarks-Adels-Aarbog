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

Status: rettet efter planreview runde 1 (Opus, 24 fund) og runde 2 (3 nye fund + 3 tekstrettelser).

## Global Constraints

- Ingen DDL og ingen ændring i `schema.sql`, `db-migrations.sql`, `db-rls.sql` eller `db-verify.sql`.
- Generator, fortryd og hjælpescripts kører med `python3 -I` og bruger kun stdlib. Søskendemoduler indlæses via sti,
  som `tools/kort-wikidata/runbook.py:_laes_modul`. Der er ingen `__init__.py` (bindestreg i mappenavnet).
- Private filer: ud-stier skal ligge under `~/.private/` og uden for ethvert git-checkout. Om stien er i et checkout,
  afgøres ved om en forælder har `.git` (`exists()`, for i en worktree er `.git` en fil). Mapper får 0700 og filer
  0600. Overtrædes det, afvises kørslen med `STEDER_FASE4_STI`. Det gælder plan, SQL, facit, kvittering,
  psql-udskrift, log og backup. Filer overskrives aldrig. Kun testene må flytte roden, via miljøvariablen
  `STEDER_FASE4_PRIVAT_ROD`.
- Testdata er opdigtede: negative id'er og navne som »Testrup Kirke«. Ingen rigtige personer eller steder fra
  afgørelserne må stå i repoet, i fixtures eller i commit-beskeder.
- **Udskrift fra kørsler med rigtige data** (generalprøve, prod, fortryd) går altid direkte til en privat fil. Kun
  bevislinjen må vises. FACIT- og KVITTERING-linjer parrer faktum-id'er med bogens ordlyd og må aldrig ind i en
  model-kontekst.
- SQL-filerne har ingen BEGIN/COMMIT og ingen psql-metakommandoer. Hver fil starter med kortrunbookens
  transaktionsvagt (`tools/kort-wikidata/runbook.py:612-626`): markøren `steder_fase4.transaktion` sættes
  transaktionslokalt til `pg_current_xact_id()` og læses i næste sætning. Afviger den, rejses
  `STEDER_FASE4_IKKE_EN_TRANSAKTION`; er `standard_conforming_strings` ikke `on`, rejses
  `STEDER_FASE4_STANDARD_STRINGS`.
- Fejlkoder (præfiks i `RAISE EXCEPTION`-teksten):
  - `STEDER_FASE4_IKKE_EN_TRANSAKTION`
  - `STEDER_FASE4_STANDARD_STRINGS`
  - `STEDER_FASE4_TILSTAND`
  - `STEDER_FASE4_AKTOER`
  - `STEDER_FASE4_FOERBILLEDE`
  - `STEDER_FASE4_EFTER`
  - `STEDER_FASE4_FORTRYD_KVITTERING`
  - `STEDER_FASE4_STI` (kun Python)
  - `STEDER_FASE4_REGEL <n>` (kun Python)
- Beviset er sidste udskriftslinje og har formen
  `STEDER_FASE4_BEVIS tilstand=<skriv|sammenlign> input=<sha>,<sha>,<sha>,<sha> plan=<sha> kald=<n> saet=<n> foerste=<id> sidste=<id> detaljer=<n> offentlige=<n>`.
- **Tilstand:**
  - blokken *sammenligner*, når den midlertidige tabel `pg_temp.steder_fase4_facit` findes og ikke er tom;
  - den *skriver* facit, når tabellen mangler og `current_setting('app.steder_fase4_generalproeve', true) = 'ja'`;
  - ellers rejser den `STEDER_FASE4_TILSTAND`.
- **Synlighed:** et faktum er offentligt, når `public.entitet_offentlig(f.subjekt_type, f.subjekt_id)` er sand.
  `entitet_offentlig('fact', …)` giver altid false (`db-rls.sql:294-314`) og må ikke bruges.
- Låserækkefølge i blokken:
  1. `pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0))`;
  2. `private.steder_struktur_laas()`;
  3. godser `FOR NO KEY UPDATE`, steder `FOR UPDATE` og fakta `FOR NO KEY UPDATE`, hver mængde i stigende id-orden.
- Låserækkefølge i fortryd:
  1. narrativkontraktlåsen delt: `hashtextextended('daa-narrative-record-contract',0)`;
  2. `daa-fortryd-slet` eksklusiv;
  3. strukturlåsen.
- Blokken og fortrydelsen kører som sessionens ejer. `request.jwt.claim.sub` sættes til redaktørens uid fra
  `plan.json` (`redaktoer_uid`, sha-bundet). Har uid'en ikke en profil med rolle `redaktion`, rejses
  `STEDER_FASE4_AKTOER`. Anon-kontrollen sker med `SET LOCAL ROLE anon`, mens claim'en er tom, og bagefter
  `RESET ROLE`.
- Ændringssæt: `set_config('app.change_set_id','',true)` før hvert muterende kald, og blokken beviser, at den er tom.
  Hvert kald får sit eget sæt med operation `steder`.
- `change_event`-kolonner: `change_set_id`, `seq`, `tabel`, `op`, `row_pk` (jsonb), `foer`, `efter`
  (`schema.sql:12378-12387`).
- **To forskellige digests**, defineret som konstanter i `sqlblok.py`:
  - `HAENDELSE_DIGEST_SQL` bruges **kun** til kvittering og fortryd. Den hasher den rå `row_pk` og rå `foer`/`efter`
    med de rigtige id'er, fordi fortrydelsen kører på den samme database:
  `md5(string_agg(tabel||'|'||op||'|'||row_pk::text||'|'||md5(coalesce(foer,'{}'::jsonb)::text)||'|'||md5(coalesce(efter,'{}'::jsonb)::text), ',' ORDER BY seq, id))`
  - `FACIT_DIGEST` bruges **kun** til facit. Den regnes pr. hændelse som md5 af `foer` og `efter` *efter*
    id-udskiftningen pr. kolonne (se nedenfor), sammen med hændelsens naturlige nøgle i stedet for `row_pk`. Den er
    derfor ens på tværs af kopier. Før referencerne i et sæt oversættes, bindes alle sættets INSERT-id'er (i
    `seq`-orden).
- **Facit sammenlignes pr. kald som en sorteret multimængde** af `(tabel, op, noegle, digest)`, i begge retninger og
  med ens antal. Rækkefølgen inden for et kald indgår ikke: masse-UPDATEs følger den fysiske scanningsorden.
- **Nye id'er erstattes kun i navngivne kolonner**, før facit-digest beregnes:
  - sted-id'er i `place.id`, `place.parent_id`, `fact.sted_id`, `estate.sted_id`, `estate.godssted_id` og
    `place_navneform.place_id`;
  - navneform-id'er i `place_navneform.id` og `fact_stedform.navneform_id`.

  Hvert nyt id bindes til sin nøgle ved dets første INSERT-hændelse. En form, der senere flyttes ved sammenlægning,
  beholder nøglen.

## Review Focus

1. **Afgørelser, der ikke ændrer noget:** fx `behold` med samme navn, type og forælder, eller `red_opret_sted`, der
   genbruger et sted. De åbner intet sæt. Planen skal forudsige det, og efterkontrollen må ikke fejle på et forventet
   manglende sæt. Testes i Task 2 og Task 3.
2. **En kæde A→B→C, hvor A er uden detalje og B har en:** generatoren afviser med `STEDER_FASE4_REGEL 7`. Testes i
   Task 2.
3. **Et faktum, der flyttes ind på et kildested efter `foer.json`:** blokken stopper med `STEDER_FASE4_FOERBILLEDE`, før
   noget er skrevet. Testes i Task 5.
4. **Prod med en anden fysisk rækkeorden og forskudte sekvenser:** facit fra én kopi består på en anden. Testes i
   Task 5.
5. **Et skjult faktum med detalje:** den privilegerede kontrol og anon-kontrollen giver begge præcis den offentlige
   forventning. Testes i Task 5.

---

## Inputformater (opdigtede eksempler; de rigtige filer ligger privat)

`afgoerelser-…-v2.json`. Afgørelsens id er `place_id`:

```json
{"sha256": "…", "antal": 2, "afgoerelser": [
  {"place_id": -10, "navn": "koret i Testrup Kirke",
   "forslag": {"handling": "sammenlaeg", "rent_navn": null, "sammenlaeg_med": -11, "type": null,
               "foraelder": {"id": null, "navn": null}, "nye_steder": [], "fakta": [], "opgaver": []},
   "afgoerelse": {"valg": "godkend", "tid": "…"}},
  {"place_id": -12, "navn": "Testrup Kirke s.st.",
   "forslag": {"handling": "pr_faktum", "rent_navn": null, "sammenlaeg_med": null, "type": "relativ_henvisning",
               "foraelder": {"id": null, "navn": null}, "nye_steder": [],
               "fakta": [{"fact_id": -101, "til_id": -11, "til_navn": "Testrup Kirke", "status": "afklaret",
                          "belaeg": "…", "detalje": "koret"},
                         {"fact_id": -102, "til_id": null, "til_navn": null, "status": "uafklaret", "belaeg": "…"}],
               "opgaver": [{"fact_id": -101, "hvad": "flere steder: …"}]},
   "afgoerelse": {"valg": "godkend", "tid": "…"}}]}
```

- `handling` er én af `behold`, `omdoeb`, `sammenlaeg` og `pr_faktum`.
- `nye_steder[]` er `{navn, type, foraelder_id, foraelder_navn}`.
- `foraelder.id` og `foraelder.navn` kan begge være sat. Så skal navnet passe til id'et (regel 8).
- Kun afgørelser med `afgoerelse.valg == "godkend"` køres; andre giver `STEDER_FASE4_REGEL 0`.

`samlet.json` er en liste af `{"place_id": …, "navn": …, "detaljer": [{"fact_id": …, "detalje": …}], …}`. Andre felter
ignoreres.

`afvigelser.json`. Nøglerne er afgørelses-id'er (= `place_id`):

```json
{"detalje_ret": {"-10": "Kor"}, "sammenlaeg": {"-13": -14},
 "nye_foraeldre": [{"navn": "Testshire", "type": "region", "foraelder_id": -1, "foraelder_navn": "Testland"}],
 "opslag_false": [-15]}
```

`foer.json` kommer fra `foer.sql` (Task 3). Den har én række pr. sted, navneform, kobling, faktum med sted og gods med
sted:

```json
{"taget": "<iso>",
 "steder": [{"id", "navn", "type", "parent_id", "lat", "lon", "wikidata_qid", "norm"}],
 "fakta": [{"id", "sted_id", "subjekt_type", "subjekt_id", "offentlig"}],
 "godser": [{"id", "sted_id", "godssted_id"}],
 "navneformer": [{"id", "place_id", "navneform", "detalje", "opslag", "norm"}],
 "koblinger": [{"fact_id", "navneform_id"}]}
```

`norm` er `private.stedform_norm(...)` fra databasen. `offentlig` er `public.entitet_offentlig(subjekt_type, subjekt_id)`.

## Filer

| Fil | Ansvar |
|---|---|
| `tools/steder-fase4/indlaes.py` | input, sha, stivagt, normalisering (`stedform_norm`, `er_relativ_ordlyd`) |
| `tools/steder-fase4/oploes.py` | regel 0–6 + 8: afgørelser → ordnede kald med stabile nøgler |
| `tools/steder-fase4/simuler.py` | writer-semantik i hukommelsen → eftertilstand, sæt- og returforventninger, regel 5/7 |
| `tools/steder-fase4/sqlblok.py` | `datablok.sql` + `HAENDELSE_DIGEST_SQL` |
| `tools/steder-fase4/generer.py` | CLI: `plan.json`/`datablok.sql` + `.sha256`; `--facit`; `--facit-sql` |
| `tools/steder-fase4/foer.sql` | read-only udtræk → `foer.json` |
| `tools/steder-fase4/fortryd.py` | fortryd-SQL fra kvitteringen (hele kørslen eller én afgørelse) |
| `tools/steder-fase4/prod.zsh.skabelon` | prod-scriptets skabelon (kopieres til `~/.private/steder-fase4/prod.zsh`) |
| `tools/steder-fase4/test_*.py` | pytest, opdigtede data |
| `tests/sql/test-steder-fase4.sh` + `tests/sql/fixtures/steder-fase4/` | blok, facit og fortryd mod en syntetisk base |
| `docs/runbooks/2026-12-11-steder-fase4.md` | operatørens trin |
| `.github/workflows/ci.yml` | `tools/steder-fase4` i pytest-listen (Task 1); SQL-trin i `writer-1939-v50-db` (Task 3) |

---

### Task 1: Input, stivagt og normalisering

**Files:**
- Create: `tools/steder-fase4/indlaes.py`, `tools/steder-fase4/test_indlaes.py`
- Modify: `.github/workflows/ci.yml:226`. Tilføj `tools/steder-fase4` i pytest-listen, ellers fejler
  `test_ci_python_coverage.py::test_every_python_test_file_is_run_or_explicitly_excluded`.

**Interfaces:**
- Produces:
  - `sti_privat(p: Path) -> Path`: roden er `STEDER_FASE4_PRIVAT_ROD` eller `~/.private`. Funktionen afviser med
    `SystemExit('STEDER_FASE4_STI: …')`.
  - `skriv_privat(p: Path, data: bytes) -> str`: opretter mapper med 0700, skriver filen atomisk med 0600 og
    returnerer sha256. Afviser, hvis filen findes.
  - `sha256_fil(p: Path) -> str`.
  - `stedform_norm(s: str) -> str`: samme resultat som `private.stedform_norm`. Tegnsætning bevares; implementøren
    læser SQL-kroppen.
  - `er_relativ_ordlyd(s: str) -> bool`: samme resultat som `private.er_relativ_ordlyd` (`schema.sql:3807`).
  - `Input` (dataclass): `afgoerelser: list[dict]`, `samlet: dict[int, dict]`, `afvigelser: dict`, `foer: dict`,
    `redaktoer_uid: str`, `sha: dict[str, str]` (nøgler `afgoerelser`, `samlet`, `afvigelser`, `foer`).
  - `laes_input(afg: Path, saml: Path, afv: Path, foer: Path, uid: str) -> Input`. En uid, der ikke er en UUID,
    afvises.

  Normaliseringen tjekkes mod databasen: `laes_input` afviser med `STEDER_FASE4_REGEL 9`, hvis
  `stedform_norm(navn)` ≠ `norm` for noget sted eller nogen navneform i `foer.json`. Generatoren bruger databasens
  `norm`.

- [ ] **Step 1: Skriv tests.**
  - `test_sti_uden_for_rod_afvises`.
  - `test_sti_i_git_checkout_afvises`: dækker både en `.git`-mappe og en `.git`-fil.
  - `test_skriv_privat_tilstande`: mappen 0o700, filen 0o600; andet kald afvises.
  - `test_stedform_norm`: mindst 8 par, der dækker store/små bogstaver, flere mellemrum, tab, NBSP (U+00A0),
    orddeling og at tegnsætning bevares. Forventningerne skrives ud fra SQL-kroppen. For NBSP følger
    Python-forventningen Pythons `\s`. Hvad databasen gør, afhænger af dens locale; en forskel fanges af regel 9.
  - `test_er_relativ_ordlyd`: »s.st.«, »smst.«, »Testrup Kirke s.st.« giver True; »Testrup Kirke« giver False.
  - `test_laes_input_sha_og_uid`.
  - `test_norm_afvigelse_mod_foer_afvises` → `STEDER_FASE4_REGEL 9`.
- [ ] **Step 2:** `python3 -m pytest tools/steder-fase4 -q -p no:cacheprovider` → FAIL (modul mangler).
- [ ] **Step 3:** Implementér `indlaes.py`, og ret `ci.yml`.
- [ ] **Step 4:** Kør samme kommando og
  `python3 -m pytest .claude/skills/daa-extract/scripts/test_ci_python_coverage.py -q -p no:cacheprovider` → PASS.
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/indlaes.py tools/steder-fase4/test_indlaes.py .github/workflows/ci.yml`, derefter
  `git commit -m "feat(steder): fase 4-generatorens input, stivagt og normalisering"`.

### Task 2: Opløsning og simulering (regel 0–8)

**Files:**
- Create: `tools/steder-fase4/oploes.py`, `tools/steder-fase4/simuler.py`, `tools/steder-fase4/test_oploes.py`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `Kald` (dataclass): `nr: int`, `afgoerelse: int | str`, `fn: str`, `args: dict`, `noegle_ud: str | None`.
    - `fn` er én af `red_opret_sted`, `red_ret_sted`, `red_sammenlaeg_sted` og `red_flyt_fakta_sted`.
    - `args` kan indeholde stabile nøgler `"ny:<norm>|<type>|<forælder-id eller nøgle>"` i stedet for id'er.
    - `noegle_ud` er nøglen for det id, et `red_opret_sted` returnerer.
  - `oploes(inp: Input) -> tuple[list[Kald], dict[int, dict]]`: returnerer kaldene i kørselsrækkefølge og pr.
    afgørelse `{"handling", "regler": [str], "kald": [nr]}` for **alle** afgørelser, også no-ops.
  - `Forventet` (dataclass):
    - `saet: dict[int, bool]` (kaldnr → om kaldet åbner et sæt);
    - `retur: dict[int, dict]` (kaldnr → forventet returværdi: `id`/`ny`, `navneform_id`-nøgle, `flyttet`, slettede
      kilder);
    - `steder: dict[str, dict | None]` (id eller nøgle → {navn, type, parent}, eller None, når stedet slettes);
    - `fakta: dict[int, str]` (fact_id → sted-id eller nøgle);
    - `navneformer: dict[tuple[str, str], dict]` ((ejer, norm) → {navneform, detalje, opslag});
    - `koblinger: dict[int, tuple[str, str]]`;
    - `detaljer: set[tuple[int, str]]` og `offentlige: set[tuple[int, str]]`.
  - `simuler(inp: Input, kald: list[Kald]) -> Forventet`.

  Regelbrud rejser `SystemExit('STEDER_FASE4_REGEL <n>: …')`.

- **Writer-semantik, som simuleringen skal følge.** Implementøren læser kroppene i `schema.sql` (søg på funktionsnavnet)
  og dækker mindst disse kanttilfælde:
  - **`red_ret_sted`:**
    - intet ændres → no-op uden sæt;
    - det gamle navn bliver navneform, kun når det ikke er NULL eller blankt, ikke er en relativ ordlyd, og ingen af
      de to typer er `relativ_henvisning`. Desuden skal `stedform_norm` være forskellig fra det nye navns;
    - findes formen i forvejen, genbruges den;
    - dublet på (norm, forælder, type) → writeren afviser; generatoren rejser `REGEL 1`.
  - **`red_opret_sted`:**
    - præcis ét match på (norm, forælder, samme type) → genbrug uden sæt;
    - samme navn og forælder med anden type → `REGEL 1`.
  - **`red_sammenlaeg_sted`:**
    - fakta, godser (`sted_id`, `godssted_id`), børn og navneformer går til målet;
    - former slås sammen efter norm. Ved sammenfald vinder `opslag=false`. `PLACE_DETALJE_KONFLIKT` rejses, når
      begge sider har en udfyldt detalje, og de er forskellige, eller når den ene side er tom og har egne koblinger,
      mens den anden har en detalje. Generatoren forudser det og rejser `REGEL 3`;
    - kildens gamle navn bliver form på målet med `p_detalje` og `p_opslag`;
    - ukoblede fakta på kilden *på kaldstidspunktet* kobles til den form, når den har en detalje;
    - kilden slettes.
  - **`red_flyt_fakta_sted`:**
    - højst 200 fakta pr. kald, så generatoren deler i bidder af højst 200;
    - formen slås op på målet efter norm, eller oprettes med detaljen;
    - fakta kobles (`ON CONFLICT DO UPDATE`);
    - en tom relativ kilde slettes.
- **Regler** (spec'ens »Faste opløsningsregler« + afvigelser):
  - **0:** kun godkendte afgørelser.
  - **1, 1b, 2, 3, 4, 4b:** som spec'en. Listen til 4b er `afvigelser.opslag_false` plus afgørelser med en
    »flere steder«-opgave.
  - **5:** omdøbning med detalje. Fakta, der allerede er koblet til en anden form, stopper.
  - **6:** `pr_faktum`. En kilde med børn eller navneformer stopper.
  - **7:** detaljen i hvert modtagende fakts ordlyd. Ordlyden er formteksten, hvis faktummet er koblet, og ellers
    stednavnet i `foer.json`. Reglen evalueres pr. kald på simuleringens aktuelle modtagere.
  - **8:** id ↔ navn. Afgørelsens `navn` skal være lig `foer.steder[place_id].navn`. For en forælder med både id og
    navn skal navnet passe til id'et efter `stedform_norm` (det er tjekket, der fandt Gottesgabe-fejlen 10/12).

- [ ] **Step 1: Skriv tests** på en fiktiv verden (helper `verden()`: steder -1…-20, fakta -101…-140 med blandet
  `offentlig`, to godser og et par navneformer). Hver test hedder efter sin regel:
  - `test_regel0_ikke_godkendt_stopper`.
  - `test_regel1_samme_noegle_eet_sted`.
  - `test_regel1_anden_type_stopper`.
  - `test_regel1b_omdoebt_til_samme_noegle_binder`.
  - `test_regel1b_anden_foraelder_binder_ikke`.
  - `test_regel2_entydig_flertydig_cyklus`.
  - `test_regel3_kaede_dybeste_foerst`: opslag på A giver C.
  - `test_regel4_behold_med_nyt_navn_er_omdoebning`.
  - `test_regel4b_opslag_false`.
  - `test_regel5_omdoeb_med_detalje`: to kald, begge med `saet` True; `retur.flyttet == 0`; detaljen ligger på alle
    stedets fakta.
  - `test_regel5_faktum_koblet_til_anden_form_stopper`.
  - `test_regel6_pr_faktum`: det tomme relative sted er None; et uafklaret faktum bliver stående.
  - `test_regel6_kilde_med_boern_stopper`.
  - `test_regel7_detalje_ikke_i_egen_ordlyd_stopper`.
  - `test_regel7_kaede_A_uden_B_med_detalje_stopper`.
  - `test_regel7_laant_form_med_egen_detalje_ok`.
  - `test_regel8_navn_passer_ikke_til_id_stopper`: forælderen har id -3 og navn »Teststed«, men -3 hedder noget
    andet.
  - `test_ret_sted_gammelt_navn_relativt_giver_ingen_form`.
  - `test_sammenlaeg_former_slaas_sammen_opslag_false_vinder`.
  - `test_flyt_over_200_deles_i_bidder`: 450 fakta giver tre kald.
  - `test_noop_aabner_intet_saet`.
  - `test_afvigelser_anvendes`.
  - `test_alle_afgoerelser_regnskab`.
  - `test_offentlige_er_delmaengde`: kun fakta med `offentlig: true`.
- [ ] **Step 2:** pytest → FAIL.
- [ ] **Step 3:** Implementér. Rækkefølgen af kald:
  1. nye steder (forældre før børn);
  2. omdøbninger og `behold` (inkl. regel 5);
  3. sammenlægninger, dybeste kilde først;
  4. `pr_faktum`.
- [ ] **Step 4:** pytest → PASS.
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/oploes.py tools/steder-fase4/simuler.py tools/steder-fase4/test_oploes.py`, derefter
  `git commit -m "feat(steder): fase 4-opløsning og simulering af writerne"`.

### Task 3: Datablok, før-udtræk, facit-værktøjer og første kørsel mod en base

**Files:**
- Create:
  - `tools/steder-fase4/sqlblok.py`, `tools/steder-fase4/generer.py`, `tools/steder-fase4/foer.sql`,
    `tools/steder-fase4/test_generer.py`;
  - `tests/sql/test-steder-fase4.sh`;
  - `tests/sql/fixtures/steder-fase4/seed.sql`, `afgoerelser.json`, `samlet.json`, `afvigelser.json`.
- Modify: `.github/workflows/ci.yml`. Tilføj et trin efter »Kortets koordinater · datablokken …« i `writer-1939-v50-db`
  med navnet `Steder fase 4 · datablokken, facit og fortryd`. Trinnet har samme `env` som naboerne og kører
  `run: bash tests/sql/test-steder-fase4.sh ci_steder_fase4`.

**Interfaces:**
- Consumes: Task 1 og Task 2.
- Produces:
  - `HAENDELSE_DIGEST_SQL: str` (Global Constraints).
  - `byg_blok(inp: Input, kald: list[Kald], forv: Forventet, plan_sha: str) -> str`.
  - CLI:
    - `python3 -I tools/steder-fase4/generer.py <afgørelser> <samlet> <afvigelser> <foer.json> <ud-mappe> <redaktør-uid>`
      skriver `plan.json`, `datablok.sql` og deres `.sha256` (`<sha>  <navn>`) og udskriver kun de to shaer;
    - `generer.py --facit <psql-udskrift> <facit.json>` omdanner `STEDER_FASE4_FACIT`-linjerne til JSON;
    - `generer.py --facit-sql <facit.json> <facit.sql>` skriver `CREATE TEMP TABLE pg_temp.steder_fase4_facit(...)` +
      `INSERT`, uden metakommandoer.
  - `plan.json`: `{"input_sha": {...}, "redaktoer_uid": "…", "afgoerelser": {...}, "kald": [...], "forventet": {...}}`.
  - `foer.sql`: én read-only `SELECT json_build_object(...)` i formatet ovenfor. Ingen tekster om personer; fakta
    giver kun id, sted, subjekt-type/-id og `offentlig`.
- **Blokkens dele** (hver sin `DO`-sætning):
  1. transaktionsvagten; `SET LOCAL lock_timeout = '10s'` og `statement_timeout = '110s'`; aktørtjek
     (`STEDER_FASE4_AKTOER`);
  2. tilstandsvalget og de midlertidige tabeller:
     - `steder_fase4_id(noegle text primary key, id bigint unique, rum text)`, hvor `rum` er `sted` eller `form`;
     - `steder_fase4_saet(kald int, afgoerelse text, saet bigint)`;
     - i skrive-tilstand `steder_fase4_facit(kald int, tabel text, op text, noegle text, digest text)`;
  3. låsene i den globale rækkefølge;
  4. før-billedet: én forespørgsel pr. del i spec'ens »Før-billedet«, mod literaler fra `foer.json`. Afvigelse giver
     `STEDER_FASE4_FOERBILLEDE: <del> <id>`;
  5. kaldene, ét pr. `DO`:
     - nulstil `app.change_set_id` og bevis, at den er tom;
     - kald writeren, og tjek returværdien mod `forventet.retur`;
     - registrér nye id'er ved deres første INSERT-hændelse;
     - gem sættet, og tjek, om et sæt var forventet;
     - oversæt sættets hændelser til (tabel, op, naturlig nøgle, digest) med id-udskiftning pr. kolonne;
     - skriv dem til facit, eller sammenlign dem med facit som en sorteret multimængde (`STEDER_FASE4_EFTER: kald <nr> facit`);
     - bevis, at sættet har `operation='steder'` og `actor_id` = uid'en;
  6. `SET CONSTRAINTS ALL IMMEDIATE`, derefter efterkontrollen mod `forventet` (`STEDER_FASE4_EFTER: <del>`);
  7. den privilegerede GDPR-kontrol (Global Constraints' synlighedsudtryk);
  8. anon-kontrollen: claim'en tømmes, `SET LOCAL ROLE anon`, viewet læses for de berørte fakta og sammenlignes med
     literaler, derefter `RESET ROLE` og claim'en sættes igen;
  9. kvitteringen:
     `STEDER_FASE4_KVITTERING <kald> <afgørelse> <sæt> <actor_id> <created_at> <digest>`, med digest efter
     `HAENDELSE_DIGEST_SQL`. I skrive-tilstand desuden `STEDER_FASE4_FACIT <kald> <tabel> <op> <noegle> <digest>`;
  10. beviset.
- **Testscriptet** følger `tests/sql/test-kort-spor2-datablok.sh`:
  - basen bygges af `evidence-promotion-bootstrap.sql` → `schema.sql` → `db-rls.sql` → `fixtures/steder-fase4/seed.sql`;
  - seed'en er opdigtet: én redaktørprofil og ca. 20 steder, 40 fakta, to godser og tre navneformer. Mindst én
    person er levende og én er privat, og begge har et faktum, der får en detalje;
  - `foer.json` laves fra seed-basen med `foer.sql` (`psql -At`);
  - generatoren peges på `STEDER_FASE4_PRIVAT_ROD` = `mktemp -d` uden for repoet;
  - ved succes droppes alle baser, scriptet har oprettet, og exit ≠ 0 ved første fejl.
  - Scenarier i denne task:
    - **A1:** skrive-tilstand (flag sat) giver bevis med `tilstand=skriv`, og eftertilstanden svarer til planen;
    - **D:** uden facit og uden flag → `STEDER_FASE4_TILSTAND`, intet ændret;
    - **E:** `psql` uden `-1` → `STEDER_FASE4_IKKE_EN_TRANSAKTION`;
    - **E2:** `standard_conforming_strings=off` sat med `psql -c 'SET standard_conforming_strings = off'` før `-f`
      (testscriptet kører psql med `env -u PGOPTIONS`) → `STEDER_FASE4_STANDARD_STRINGS`;
    - **U:** en uid uden redaktionsprofil → `STEDER_FASE4_AKTOER`.

- [ ] **Step 1: Skriv tests.**
  - `test_blok_har_ingen_begin_commit_eller_metakommandoer`.
  - `test_blok_starter_med_transaktionsvagt`.
  - `test_laase_raekkefoelge`.
  - `test_hvert_kald_nulstiller_saet`.
  - `test_cli_skriver_sha_filer_og_overskriver_ikke`.
  - `test_cli_afviser_ud_uden_for_rod`.
  - `test_sha_deterministisk`.
  - `test_bevis_linje_format`.
  - `test_facit_fra_udskrift_og_facit_sql`: rundtur udskrift → facit.json → facit.sql; filerne skrives privat og
    overskrives ikke.
  - `test_digests_holdes_adskilt`: kvitteringen bruger `HAENDELSE_DIGEST_SQL`, og facit bruger `FACIT_DIGEST`. Facit
    for to fiktive hændelsessæt, der kun adskiller sig ved nye id'er, er ens.
  - Skriv desuden testscriptets scenarier A1, D, E, E2 og U.
- [ ] **Step 2:** pytest → FAIL; scriptet → FAIL.
- [ ] **Step 3:** Implementér. Tekster skrives som dollar-citerede literaler med et tag, der ikke findes i data; findes
  tagget i en tekst, afvises den, som `_tekst` i kortrunbooken.
- [ ] **Step 4:** Kør pytest → PASS. Kør scriptet mod en lokal PG17-klynge:
  1. `initdb -U postgres --auth=trust -D <tmp>/pg`;
  2. `pg_ctl -D <tmp>/pg -o "-p <port> -k <tmp>" start`;
  3. `PGHOST=<tmp> PGPORT=<port> PGUSER=postgres bash tests/sql/test-steder-fase4.sh lok_sf4`.

  Forventet: `OK: A1 D E E2 U`, exit 0.
- [ ] **Step 5:** Commit: `git add tools/steder-fase4/sqlblok.py tools/steder-fase4/generer.py tools/steder-fase4/foer.sql
  tools/steder-fase4/test_generer.py tests/sql/test-steder-fase4.sh tests/sql/fixtures/steder-fase4 .github/workflows/ci.yml`,
  derefter `git commit -m "feat(steder): fase 4-datablok, før-udtræk og facit-værktøjer"`.

### Task 4: Fortryd fra kvitteringen

**Files:**
- Create: `tools/steder-fase4/fortryd.py`, `tools/steder-fase4/test_fortryd.py`
- Modify: `tests/sql/test-steder-fase4.sh` (scenarierne A-fortryd og G)

**Interfaces:**
- Consumes: kvitteringslinjerne fra Task 3, `plan.json` og `foer.json`.
- Produces: CLI
  `python3 -I tools/steder-fase4/fortryd.py <psql-udskrift> <plan.json> <foer.json> <ud.sql> [--afgoerelse <id>]`.
  Den skriver `fortryd.sql` + `.sha256`. Filens indhold:
  1. transaktionsvagt og aktørtjek;
  2. låsene i fortrydelsens rækkefølge;
  3. genberegning af hvert sæts digest med `HAENDELSE_DIGEST_SQL`, importeret fra `sqlblok.py`. Afvigelse giver
     `STEDER_FASE4_FORTRYD_KVITTERING <sæt>`;
  4. ét `SELECT public.red_fortryd_change_set(<sæt>, false);` pr. sætning, i omvendt rækkefølge, med claim'en sat;
  5. sammenligning af de berørte domænerækker med `foer.json`; afvigelse giver `STEDER_FASE4_EFTER: fortryd <del>`.
     Med `--afgoerelse` fortrydes kun den afgørelses sæt i omvendt rækkefølge, og sammenligningen dækker kun dens
     rækker;
  6. `STEDER_FASE4_FORTRYDT saet=<n>`.

- [ ] **Step 1: Skriv tests.**
  - `test_omvendt_raekkefoelge`.
  - `test_eet_kald_pr_saetning`.
  - `test_laase_raekkefoelge_fortryd`.
  - `test_manglende_kvittering_afvises`.
  - `test_kvittering_med_ukendt_saet_afvises`.
  - `test_enkelt_afgoerelse`.
  - Skriv desuden testscriptets scenarier:
    - **A-fortryd:** efter A1 giver fortryd `STEDER_FASE4_FORTRYDT`. Domænerækkerne er lig før-kopien (md5 af
      sorterede udtræk af place, place_navneform, fact_stedform, fact.sted_id og estate).
    - **G:** efter A1 slettes en fiktiv person helt. Følg mønstret i `tests/sql/test-person-purge-concurrent.sh:40`:
      `red_slet_person_helt_preview(id)->>'sha256'`, `blokeringer` tom og tom `app.change_set_id`. Personen har et
      flyttet faktum. Fortryd → `STEDER_FASE4_FORTRYD_KVITTERING`, intet fortrudt.
- [ ] **Step 2:** FAIL. **Step 3:** Implementér. **Step 4:** pytest og scriptet → PASS
  (`OK: A1 A-fortryd D E E2 G U`).
- [ ] **Step 5:** Commit:
  `git add tools/steder-fase4/fortryd.py tools/steder-fase4/test_fortryd.py tests/sql/test-steder-fase4.sh`, derefter
  `git commit -m "feat(steder): fortryd af fase 4-kørslen fra kvitteringen"`.

### Task 5: Sammenligningstilstand, før-billede og GDPR mod basen

**Files:**
- Modify: `tests/sql/test-steder-fase4.sh`, `tests/sql/fixtures/steder-fase4/seed.sql` (kun hvis et scenarie kræver
  flere fiktive rækker)

**Interfaces:**
- Consumes: Task 3 og Task 4's CLI'er.

- [ ] **Step 1: Skriv scenarierne**, hver på sin kopi af basen:
  - **A2:**
    - generalprøve (A1) → `--facit` → `--facit-sql`;
    - på en ny kopi: `setval` +17 på `place` og `place_navneform`. Derefter `UPDATE public.fact SET sted_id = sted_id`
      på de **første** fakta (laveste id'er) på en sammenlægningskilde med mindst tre fakta. Så flytter de tupler bagerst
      på siden, og masse-UPDATE'en i writeren møder dem i en anden orden;
    - indlæs `facit.sql` og kør blokken → bevis med `tilstand=sammenlign`;
    - **kontrol:** den `seq`-ordnede liste af `row_pk` for det kalds `fact`-hændelser skal være forskellig fra A1's.
      Er den ikke det, er scenariet ugyldigt → FAIL (ikke »springer over«).
  - **B:** et faktum flyttet ind på et kildested efter `foer.json` → `STEDER_FASE4_FOERBILLEDE`, intet ændret.
  - **C:** facit med én ændret digest → `STEDER_FASE4_EFTER: kald`, intet ændret.
  - **F:**
    - det levende og det private faktum har detaljer i den privilegerede tabel;
    - anon ser præcis den offentlige mængde, og blokken består;
    - en variant, hvor planens `offentlige` er manipuleret til at omfatte det levende faktum, giver
      `STEDER_FASE4_EFTER` (privilegeret kontrol).
- [ ] **Step 2:** Kør scriptet → forventet `OK: A1 A2 A-fortryd B C D E E2 F G U`, exit 0.
- [ ] **Step 3:** pytest → PASS.
- [ ] **Step 4:** Commit: `git add tests/sql/test-steder-fase4.sh tests/sql/fixtures/steder-fase4`, derefter
  `git commit -m "test(steder): fase 4 i sammenligningstilstand, før-billede og synlighed"`.

### Task 6: Prod-skabelon og runbook

**Files:**
- Create: `tools/steder-fase4/prod.zsh.skabelon`, `docs/runbooks/2026-12-11-steder-fase4.md`
- Modify: `tests/sql/test-steder-fase4.sh` (scenarie P), `.github/workflows/ci.yml` (zsh i SQL-trinnet)

**Interfaces:**
- `prod.zsh.skabelon`: kopieres af operatøren til `~/.private/steder-fase4/prod.zsh`. Kald:
  `zsh prod.zsh <godkendelse.json> [--jeg-mener-det]`. Uden flaget er det en tør kørsel: prøve med `ROLLBACK`, der
  kræver beviset. Mønster: prod-kørslen beskrevet i `docs/database-current-state.md` §93 og kortrunbookens trin
  (`docs/runbooks/2026-12-03-kort-spor2-datablok.md`). Implementøren læser aldrig filer under `~/.private`;
  forbindelsen fra `~/.Renviron`, aldrig i filen. Trin:
  1. alle shaer i `godkendelse.json` (fire input, `plan.json`, `datablok.sql`, `facit.json`) tjekkes mod filerne;
  2. afvis, hvis `PGOPTIONS` eller miljøet nævner `steder_fase4_generalproeve`;
  3. backup med `pg_dump -Fc` (0600), kun med `--jeg-mener-det`;
  4. `facit.sql` og `datablok.sql` køres i én `psql -1 -v ON_ERROR_STOP=1`, og udskriften går til en privat fil;
  5. kræv bevislinjen med `tilstand=sammenlign` og exit 0. Kun bevislinjen vises.

  En miljøvariabel `STEDER_FASE4_PROD_TEST=1` lader testscriptet pege skabelonen mod en lokal base i stedet for
  `~/.Renviron`, og erstatter backuppen med en markørfil (0600). CI's psql-klient er version 16, så `pg_dump` mod en
  17-server fejler (`tests/sql/test-indholds-id-determinism.sh:3`). Uden variablen kræver scriptet prods projekt-id i
  værten, som det eksisterende prod-script, og en `pg_dump` ≥ 17.
- Runbook-trin:
  1. kør `foer.sql` mod prod (read-only), og send udskriften direkte til `~/.private/steder-fase4/foer-<UTC>.json`;
  2. generering (regel 8 erstatter `tjek_idnavn.py`);
  3. generalprøve på en frisk kopi af prod med `SET app.steder_fase4_generalproeve = 'ja'`, udskriften direkte til en
     privat fil, derefter `--facit`;
  4. fortryd-prøve på kopien (hele kørslen);
  5. anon-REST mod viewet på kopien;
  6. projektejerens godkendelse: `godkendelse.json` med de syv shaer;
  7. `prod.zsh` uden og derefter med `--jeg-mener-det`, kun i projektejerens shell;
  8. §94 + changelog;
  9. oprydning af prod-kopien efter måling og ja.

  Er `foer.json` mere end et døgn gammel, eller er en stedwriter brugt i mellemtiden, startes forfra fra trin 1.
  Fortryd af én afgørelse sker med `fortryd.py --afgoerelse`.

- [ ] **Step 1:** Skriv scenarie **P** i testscriptet: skabelonen med `STEDER_FASE4_PROD_TEST=1`:
  - forkert sha i `godkendelse.json` → stop før forbindelse;
  - `PGOPTIONS='-c app.steder_fase4_generalproeve=ja'` → stop;
  - tør kørsel → bevis og intet ændret;
  - `--jeg-mener-det` → bevis med `tilstand=sammenlign`, og markørfilen findes med 0600.

  CI-trinnet installerer zsh først (`sudo apt-get install -y zsh`, i samme trin som testscriptet), så P kører i CI og
  ikke springes over.
- [ ] **Step 2:** Kør → FAIL. **Step 3:** Implementér skabelonen og skriv runbooken. **Step 4:** Kør scriptet og
  pytest → PASS (`OK: A1 A2 A-fortryd B C D E E2 F G P U`).
- [ ] **Step 5:** Commit: `git add tools/steder-fase4/prod.zsh.skabelon docs/runbooks/2026-12-11-steder-fase4.md
  tests/sql/test-steder-fase4.sh .github/workflows/ci.yml`, derefter `git commit -m "docs(steder): prod-skabelon og runbook til fase 4"`.

---

## Efter planen (ikke kode; kræver projektejeren)

Draft-PR → CI grøn → merge (ingen DDL). Derefter runbookens trin 1–9. Prod kun efter projektejerens ja til
`godkendelse.json`.
