# Ny udgave i klassisk form (Bardenfleth, DAA 1948), plan A: egne filer

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Posterne fra DAA 1948 kan gå ind i importens første trin, og Claude kan udtrække fakta af de tilladte poster i den form, trin S3 læser. Alt prøves på opdigtede data.

**Architecture:** Nye filer lægges oven på de låste moduler og importerer dem uændret. `flok_s1.py` danner S1's postform. `model_tilladelse.py` afgør, hvad der må sendes, og kontrollerer umiddelbart før hvert kald. `claude_runner.py` oversætter `claude -p`'s strøm til den hændelsesform, `evidence_runner.run_record` allerede læser, så validering, svarlager og resultatform genbruges.

**Tech Stack:** Python 3 (kun standardbibliotek), pytest, Claude Code CLI (`claude -p`).

**Spec:** [`docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md`](../specs/2026-12-24-ny-udgave-bardenfleth-design.md), afsnit 4 (4, 5, 6, 8-10 og 16) og 8. Databasedelen er plan B.

**Kobling til roadmap:** etape 7b's mål om nye slægter gennem evidenskæden; værdikædeled kilde → udtræk → forslag. Erstatter ingen eksisterende arbejdsgang; Codex-kørslen består.

## Global Constraints

- Ingen af filerne i `build_43b_manifest.RUNNER_CODE_FILES` ændres. Heller ikke `segment_flok.py`, `kildetekst_af_ocr.py`, `vielser_klassisk.py`, `build_source_evidence_manifest.py`, `run_import_chain.py`, `kort_ark.py`, `build_import_manifest.py` eller `tools/7b-importstart/`.
- Ingen bogtekst, navne eller adresser fra bogen i git, testdata, log eller konsoludskrift. Konsollen viser kun antal, sha, koder og postnøgler.
- `work_1948_bardenfleth/` må kun behandles af scripts, der skriver tal, sha eller private filer (0600). Ingen agent åbner filerne.
- Bogtekst sendes ikke til nogen model i denne plan. Modelprøver bruger opdigtet tekst.
- Modelnavne: `claude-sonnet-5-6` (kørsel 1 og 2) og `claude-opus-5-6` (ved uenighed). Ingen reservemodel.
- Nye tests bruger ikke `pytest.skip` (CI's loft `SKIP_LOFT=45` er nået). Modelkald injiceres; live-prøver ligger i et script uden for testfilerne.
- Koden navngives efter form (`flok`, `klassisk`), ikke efter slægt. Slægt og udgave er data.
- Commits: Conventional Commits på dansk, én pr. opgave, uden attribution.
- Alle stier nedenfor er relative til `.claude/skills/daa-extract/`, når de begynder med `scripts/` eller `references/`. Testkommandoen er `python3 -m pytest -q <fil>` fra repoets rod.

## Review Focus

1. Claude-CLI'en opdaterer sig selv midt i en kørsel: næste kald må ikke sendes (opgave 5, `test_cli_version_skifter_stopper`).
2. Abonnementets kvote løber tør midt i en post: kørslen stopper, og en genoptagelse betaler ikke igen for færdige svar (opgave 5, `test_genoptagelse_efter_kvote`).
3. En OCR-rettelse ændrer en posts tekst efter godkendelsen: posten falder ud af listen (opgave 2, `test_aendret_tekst_afvises`).
4. Modellen svarer med gyldig form, men citerer en klausul, posten ikke har: svaret afvises og gemmes ikke (opgave 5, `test_ukendt_klausul_gemmes_ikke`).
5. En sidste side uden trykt sidetal, eller sidetal der springer: sidekortet må ikke gætte (opgave 1, `test_sidekort_spring_giver_nyt_spand`).

---

### Task 1: Poster til S1 (`flok_s1.py`)

**Files:**
- Create: `scripts/flok_s1.py`, `scripts/test_flok_s1.py`
- Create: `references/segment-profiles/facit-daa-1948-bardenfleth-s1.json`

**Interfaces:**
- Consumes: `segment_flok.segmenter(tekst)["poster"]`; `kildetekst_af_ocr.omform(tekst)`, `.postspaend(resultat, poster)`; `build_source_evidence_manifest.build_manifest(profile, rendition_bytes, posts)`.
- Produces:
  - `class FlokS1Fejl(ValueError)`
  - `noegler(adresser: list[str], *, slaegtskode: str) -> dict[str, dict]`: adresse → `{"linje","nr_label","linjekode","slaegtled","flok","nr_trykt"}` (`slaegtled` heltal; `flok` og `nr_trykt` tekst eller `None`).
  - `s1_poster(verificeret: str, indledning: list[dict], *, slaegtskode: str) -> dict`: `{"poster","kildetekst","kildetekst_sha256","sidekort"}`. En post er nøglens felter plus `adresse`, `raw_text`, `sider`.
  - `sidekort_db(sidekort: dict[int, str | None]) -> list[dict]`: `[{"pdf_fra","pdf_til","trykt_fra"}]`.
  - CLI: `flok_s1.py <verificeret> --indledning <json> --slaegtskode BF [--ud <json>] [--kildetekst-ud <txt>] [--facit <json>]`; exit 1 ved enhver afvigelse.

Regler: `B.6.I.4` → `BF-B.6.I` + `4`; `A.2.-.4` → `BF-A.2.0` + `4`; `B.1.-.U` → `BF-B.1.0` + `U`, `nr_trykt=None`; `I.3` (ældre led) → `BF-I.3.0` + `U`. Findes både `X.4` og `X.4/2`, bliver de `4a` og `4b`, og begge har `nr_trykt="4"`.

- [ ] **Step 1: Skriv testene** (opdigtet tekst fra `test_segment_flok.TEKST`)

```python
def test_noegleform():
    n = noegler(["B.6.I.4", "B.6.I.4/2", "A.2.-.4", "B.1.-.U", "I.3"], slaegtskode="PX")
    assert [(n[a]["linje"], n[a]["nr_label"]) for a in n] == [
        ("PX-B.6.I", "4a"), ("PX-B.6.I", "4b"), ("PX-A.2.0", "4"), ("PX-B.1.0", "U"), ("PX-I.3.0", "U")]
    assert n["B.6.I.4/2"]["nr_trykt"] == "4" and n["B.1.-.U"]["nr_trykt"] is None
    assert n["A.2.-.4"]["flok"] is None and n["B.6.I.4"]["slaegtled"] == 6

def test_enkelt_nummer_faar_ikke_bogstav():      # noegler(["A.2.-.4"]) -> nr_label "4"
def test_ukendt_adresseform_afvises():           # FlokS1Fejl "FLOK_ADRESSE_UKENDT"; beskeden indeholder ikke adressen
def test_kollision_afvises():                    # to ens nøgler -> FlokS1Fejl "FLOK_NOEGLE_DUBLET"
def test_s1_godtager_alle_poster():              # build_manifest(profil, kildetekst, poster): len(operations) == len(poster)
def test_sidehenvisning_en_og_to_sider():        # "51" og "51-52"
def test_sidekort_samles():                      # {10:"7",11:"8",12:None} -> [{"pdf_fra":10,"pdf_til":11,"trykt_fra":7}]
def test_sidekort_spring_giver_nyt_spand():      # {10:"7",11:"9"} -> to spænd
def test_sidekort_uden_tal_afvises():            # {10:"vii"} -> FlokS1Fejl "FLOK_SIDETAL"
def test_konsol_viser_kun_tal(capsys):           # hverken navn, tekst eller adresse fra TEKST i stdout/stderr
```

- [ ] **Step 2: Kør testene; de fejler med `ModuleNotFoundError: flok_s1`**
- [ ] **Step 3: Skriv `flok_s1.py` efter signaturerne.** Rækkefølgen er postens første linjenummer. Private filer skrives med `private_io.write_private_replace`.
- [ ] **Step 4: Kør testene; alle grønne**
- [ ] **Step 5: Kør lokalt på hele udgaven, og lås tallene i facit** (`poster` 95, `noegler_entydige` true, `s1_operationer` 95, `sideafvigelser` 0 og kildetekstens sha256). Kildetekstens sha skal være den i `facit-daa-1948-bardenfleth-kildetekst.json`. Facit indeholder ingen adresser.
- [ ] **Step 6: Commit** `feat(genimport): postnøgler og S1-form for flok-stamtavler`

### Task 2: Hvem må sendes til en model (`model_tilladelse.py`)

**Files:**
- Create: `scripts/model_tilladelse.py`, `scripts/test_model_tilladelse.py`, `references/model-leverandoerer.json`

**Interfaces:**
- Consumes: `s1_poster(...)["poster"]`; `segment_flok`-postens `liv["status"]`; projektejerens svarfil (kun værdien pr. adresse).
- Consumes også: `vielser_klassisk.opgoer(poster)["vielser"]` (`status` pr. ægtefælle).
- Produces:
  - `class TilladelseFejl(ValueError)` med `kode: str`
  - `andre_i_teksten(post: dict, vielser: list[dict]) -> list[str]`: grunde til, at en **anden** person i teksten kan leve: `aegtefaelle_ikke_doed` (status `mulig_nulevende` eller `doedskors_skal_ses`), `foedt_efter_graensen` (fødselsår efter 1906 et sted i teksten), `vielse_efter_1920_i_parentes`
  - `byg_liste(poster: list[dict], livsstatus: dict[str, str], andre: dict[str, list[str]], afgjort_doede: set[str], afgjorte_andre: set[str], aeldre_led: set[str], slaegtstekst: tuple[str, str], *, kilde: str) -> dict`: `{"schema_version":"model-positivliste-1.0","kilde","tilladte":[{"record_key","tekst_sha256","grundlag"}],"udelukkede":[{"record_key","tekst_sha256"}],"liste_sha256"}`.
  - `kontroller(liste: dict, leverandoerer: dict, *, kilde: str, leverandoer: str, record_key: str, tekst: str) -> None`
  - `kontroller_koersel(liste, leverandoerer, *, kilde, leverandoer) -> None`

`grundlag` er ét af `doed_i_bogen`, `foedt_senest_graense`, `projektejer`, `aeldre_led`, `slaegtstekst`. `mulig_nulevende` udelukkes altid, også hvis svarfilen siger død. `uden_eget_aarstal` kræver projektejerens »død«. En post med grunde i `andre` kræver, at adressen står i `afgjorte_andre`; ellers stopper `byg_liste` med `MODEL_POST_SKAL_AFGOERES` og antallet. Ældre led og slægtsteksten går gennem samme kontrol.

`references/model-leverandoerer.json`:

```json
{"schema_version": "model-leverandoerer-1.0",
 "kilder": {"daa-1948-bardenfleth": {"leverandoerer": ["anthropic"], "liste_sha256": "<fra trin 5>",
   "antal_tilladte": 90, "antal_udelukkede": 6, "koersel_godkendt": null}}}
```

`koersel_godkendt` er datoen for projektejerens ja til at sende bogteksten. Så længe den er `null`, afviser `kontroller_koersel` kilden.

- [ ] **Step 1: Skriv testene**

```python
def test_mulig_nulevende_udelukkes_altid():      # også når adressen står i afgjort_doede
def test_uden_aarstal_kraever_projektejeren():
def test_aegtefaelle_der_kan_leve_stopper():     # opdigtet hovedperson † 1940, ægtefælle f. 1925
def test_sent_foedselsaar_stopper():             # også i slægtsteksten og i et ældre led
def test_sen_vielse_i_parentes_stopper():
def test_afgjort_post_godtages():
def test_ukendt_livsstatus_udelukkes():          # en ny status er ikke en tilladelse
def test_post_uden_for_listen_afvises():         # MODEL_POST_IKKE_PAA_LISTEN
def test_aendret_tekst_afvises():                # MODEL_TEKST_AENDRET
def test_forkert_leverandoer_afvises():          # leverandoer="openai" -> MODEL_LEVERANDOER_IKKE_TILLADT
def test_ukendt_kilde_afvises():                 # MODEL_KILDE_UKENDT
def test_aendret_liste_afvises():                # liste_sha256 afviger fra filen i references -> MODEL_LISTE_AFVIGER
def test_koersel_uden_godkendelse_afvises():     # MODEL_KOERSEL_IKKE_GODKENDT
def test_repoets_fil_har_ingen_noegler():        # filen i references/ matcher ikke postnøglens mønster nogen steder
```

- [ ] **Step 2: Kør; fejler på manglende modul**
- [ ] **Step 3: Implementér.** `liste_sha256` er sha256 af kanonisk JSON uden feltet selv, med begge lister sorteret efter nøgle.
- [ ] **Step 4: Kør; alle grønne**
- [ ] **Step 5: Byg den rigtige liste lokalt** til `work_1948_bardenfleth/positivliste.json` (0600). Slægtsteksten er kildeteksten fra første tegn til overskriften, der åbner stamrækken. De to poster, kontrollen standser, er afklaret af bogen (et barn med egen dødsdato; et årstal, der er en årgangshenvisning) og står i den lokale fil `afgoerelser-liv.json`. Kravet er 90 tilladte og 6 udelukkede; andre tal stopper opgaven. Skriv sha og antal i `references/model-leverandoerer.json`.
- [ ] **Step 6: Commit** `feat(genimport): positivliste for hvad der må sendes til en model`

### Task 3: Claude som modelklient (`claude_runner.py`)

**Files:**
- Create: `scripts/claude_runner.py`, `scripts/test_claude_runner.py`, `scripts/fixtures/claude-stroem-opdigtet.jsonl`
- Create: `scripts/proev_claude_live.py` (manuel prøve, ikke en testfil)

**Interfaces:**
- Consumes: `evidence_runner.run_record`, `.parse_usage`, `.tool_items`, `.classify_failure`, `RunnerError`.
- Produces:
  - `MODELLER = ("claude-sonnet-5-6", "claude-opus-5-6")`, `ADAPTER_VERSION = "claude-adapter-1.0"`
  - `claude_cli_version(run=subprocess.run) -> str`; fejler med `RunnerError("RUNNER_CLAUDE_VERSION_UNKNOWN")`
  - `byg_argv(model: str, prompt: str, skema: dict) -> list[str]`
  - `oversaet(stdout: str, *, model: str, cli_version: str) -> tuple[str, str]`: Codex-formens `(events_jsonl, sidste_besked)`
  - `lav_run(model, prompt, skema, post_tekst, *, cli_version, popen=subprocess.run, timeout=300)`: en `run(argv, cwd=None)`, som `run_record` kan kalde

Argumenterne er dem, prøven bestod med: `-p --model M --tools "" --safe-mode --strict-mcp-config --setting-sources "" --no-session-persistence --disable-slash-commands --no-chrome --permission-prompts none --output-format stream-json --verbose --system-prompt P --json-schema S`. `S` er skemaet uden `$schema`, `$id` og `schema_version`. Posten gives på stdin. `cwd` er en tom tempmappe, og miljøet er kun `PATH`, `HOME`, `TMPDIR`, `USER`, `LANG`.

Oversættelse:

| Claude | Codex-form |
|---|---|
| `system`/`init` | `thread.started` + `turn.started`, når `tools == ["StructuredOutput"]`, `mcp_servers == []`, `model` og version er de bestilte; ellers `turn.failed` med `isolation_violation` |
| `assistant` thinking | `item.completed` / `reasoning` |
| `assistant` tool_use `StructuredOutput` | `item.completed` / `agent_message` |
| enhver anden tool_use | `item.completed` med værktøjets navn som type (bliver `tool_use`) |
| `system` (øvrige), `user` med tool_result, `rate_limit_event` | udelades |
| `result` uden fejl | `turn.completed` med `usage`; sidste besked = `structured_output` som JSON |
| `result` med fejl | `turn.failed`: afvisning → `refusal`, kvote → `usage_limit_reached`, intet `structured_output` → `output_schema_violation` |
| ukendt hændelsestype, manglende `init` eller `result`, eller `modelUsage` med andre modeller end den bestilte | `turn.failed` med `isolation_violation` |

`input_tokens` i `usage` er summen af `input_tokens`, `cache_creation_input_tokens` og `cache_read_input_tokens`.

- [ ] **Step 1: Optag fixturen.** Kør den opdigtede prøve, og gem strømmen med faste værdier i stedet for `session_id`, `uuid`, tidspunkter og `credential_expires_at`.
- [ ] **Step 2: Skriv testene**

```python
def test_optaget_stroem_giver_groent_svar(tmp_path):   # gennem den rigtige run_record: status "green", 6 claims
def test_fremmed_vaerktoej_bliver_tool_use():
def test_ekstra_vaerktoej_i_init_stopper():            # tools=["StructuredOutput","Bash"]
def test_mcp_server_i_init_stopper():
def test_anden_model_i_modelusage_stopper():
def test_forkert_cli_version_stopper():
def test_ukendt_haendelse_stopper():
def test_kvote_afvisning_og_manglende_svar():          # quota_exhausted, model_refusal, schema_violation
def test_posten_staar_ikke_i_argv():
def test_miljoe_er_lukket():                           # præcis de fem navne; ANTHROPIC_API_KEY sendes ikke videre
def test_ukendt_model_afvises():                       # byg_argv("claude-haiku-5-5", ...) -> RunnerError
def test_stderr_vises_ikke():                          # exit 1 med tekst i stderr: teksten er ikke i undtagelsen
```

- [ ] **Step 3: Kør; fejler på manglende modul**
- [ ] **Step 4: Implementér**
- [ ] **Step 5: Kør; alle grønne.** Kør derefter `python3 scripts/proev_claude_live.py claude-sonnet-5-6` og `… claude-opus-5-6`; begge skal svare `green`. Scriptet har teksten indbygget og tager ingen filer.
- [ ] **Step 6: Commit** `feat(genimport): Claude som modelklient i evidenskørslen`

### Task 4: Prompt og profil til klassisk sprogform

**Files:**
- Create: `references/evidence-extract-prompt-1.3.0-klassisk.md`, `references/extraction-profiles-claude.json`
- Create: `scripts/claude_profil.py`, `scripts/test_claude_profil.py`

**Interfaces:**
- Consumes: `evidence_extract.resolve_prompt(prompt_file, prompt_sha256)`.
- Produces: `load_profile(profile_id: str, path: Path = PROFILER) -> dict` med `profile_id, edition, version, leverandoer, model_id, escalation_model_id, prompt_version, prompt_file, prompt_sha256, layout, record_identity`. Profilen hedder `daa-1948-klassisk-v1`.

Prompten er 1.2.0 med et nyt afsnit. Alle eksempler er opdigtede:

1. Årstal foran vielsen: »1602 g. m. X« er en vielse med dato 1602.
2. »g. sst.« er en vielse samme sted; stedet gengives, som det står.
3. »2° 1610 X« uden »g.« er andet ægteskab.
4. Ældre stavemåder gengives ordret; de rettes ikke.
5. »?« følger med i værdien, og `confidence` er højst 0,5.
6. Årstal i parentes er »nævnt«: `person.floruit`, aldrig fødsel eller død.
7. Oplysninger i parentesen om en ægtefælle hører til ægtefællen, ikke til hovedpersonen.
8. Ægtefællens andre ægteskaber (i parentes) er ikke hovedpersonens vielser.

- [ ] **Step 1: Skriv testene:** `test_profil_indlaeses`, `test_prompt_sha_bindes` (ændret fil → `EXTRACTION_PROMPT_FILE_DRIFT`), `test_kun_kendte_modeller` (`gpt-5.6-terra` → `CLAUDE_PROFIL_MODEL`), `test_leverandoer_skal_vaere_anthropic`, `test_prompt_naevner_kun_kendte_praedikater` (alle `person.*`, `event.*` og `relation.*` i prompten findes i `interpretation-predicates.json`).
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Skriv prompt, profilfil og indlæser**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Prøv prompten live** på otte opdigtede poster, én pr. regel ovenfor, med begge modeller, gennem `proev_claude_live.py --regler`. Kravet er 8 af 8 for Sonnet i to kørsler. Fejler en regel, rettes prompten, ikke kravet.
- [ ] **Step 6: Commit** `feat(genimport): prompt og profil til ældre udgaver i klassisk form`

### Task 5: Input, manifest og kørsel

**Files:**
- Create: `scripts/build_claude_manifest.py`, `scripts/run_evidence_claude.py`
- Create: `scripts/test_build_claude_manifest.py`, `scripts/test_run_evidence_claude.py`

**Interfaces:**
- Consumes: opgave 2-4; `run_evidence_43b.{vaelg, med_roller, KoerselsCache, runner_output_post, stop_reason, TERRA_MAKS_FORSOEG, TERRA_GENKOER_ERROR_KINDS, KOERSLER, VALGREGEL}`; `build_43b_manifest.{manifest_sha256, valgregel_binding}`; `build_43b_proposal_manifest.stopgrund`; `build_import_manifest.import_persona_id` (kun læsning).
- Produces:
  - `byg_input(s1: dict, s2: dict, kildetekst: str, *, source_id: int, persona_key_prefix: str, liste: dict, leverandoerer: dict, kilde: str) -> dict`: `runner-input-1.0` med kun de tilladte poster
  - `byg_manifest(runner_input: dict, *, profil: dict, forslagsprofil: dict, liste: dict, kilde: str, restore_identity: str, cli_version: str) -> dict`: 43b-manifestets felter plus `leverandoer`, `claude_cli_version`, `adapter_version`, `positivliste_sha256`, `kilde`, `runner_code_sha256`
  - `KODEFILER: tuple[str, ...]` og `kode_sha256() -> str`: de nye filer i denne plan, de låste filer, de importerer, og de JSON- og promptfiler, de læser
  - `koer_post(rec, *, foer_kald, ident, cache_dir, kald, binding, rolle_map, tilstand, stavevarianter=None) -> dict`: samme returform som `koer_valgregel`
  - `main(argv=None, *, kald=None, cli_version=claude_cli_version) -> int`; output `{"valgregel","manifest_sha256","runner_output"}`

`foer_kald()` kaldes umiddelbart før **hvert** modelkald og kontrollerer positivliste, tekst-sha, leverandør, CLI-version og `evidence_runner.check_clauses_within_post`, som `run_record` ikke selv kalder. Den kaldes ikke, når svaret kommer fra lageret, men posten kontrolleres stadig én gang, før lageret læses.

- [ ] **Step 1: Skriv testene**

```python
# build_claude_manifest
def test_udelukket_post_er_ikke_i_input():           # hverken nøgle eller tekst findes i den skrevne fil
def test_klausul_uden_for_posten_stopper():          # check_clauses_within_post, både i byg_input og i foer_kald
def test_klausultekst_skaeres_af_s2():               # verbatim_sha256 == sha256(verbatim_text) for hver klausul
def test_s2_med_anden_tekst_afvises():               # parent_verbatim_sha256 afviger -> CLAUDE_INPUT_TEKST_AFVIGER
def test_tilladt_post_uden_klausuler_afvises():      # CLAUDE_INPUT_DAEKNING
def test_manifest_godtages_af_s3():                  # build_43b_proposal_manifest.verify_runner_manifest
# run_evidence_claude (kald er en falsk klient)
def test_ens_svar_giver_to_kald():
def test_uenighed_kalder_opus():                     # valg == "sol", model == "claude-opus-5-6"
def test_svar_genbruges_ikke_mellem_koersel_1_og_2():
def test_ukendt_klausul_gemmes_ikke():
def test_genoptagelse_efter_kvote():                 # anden kørsel: kun de manglende kald, samme resultatfil
def test_cli_version_skifter_stopper():              # CLAUDE_VERSION_DRIFT, og intet kald derefter
def test_tekst_aendret_mellem_to_kald_stopper():
def test_ikke_godkendt_kilde_stopper_foer_kald():    # 0 kald
def test_kode_aendret_efter_godkendelse_stopper():   # RUNNER_CODE_DRIFT
def test_konsol_viser_kun_noegler_og_antal(capsys):
```

- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Implementér** de to filer. Private filer skrives med `private_io`.
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Commit** `feat(genimport): faktaudtræk med Claude, bundet til positivliste og manifest`

### Task 6: De udelukkede poster i hånden (`haandark.py`)

**Files:**
- Create: `scripts/haandark.py`, `scripts/test_haandark.py`

**Interfaces:**
- Consumes: S1-/S2-manifesterne som i opgave 5; `evidence_runner.partition_record_claims`; `run_evidence_43b.runner_output_post`.
- Produces:
  - `haandark.py byg --s1 … --s2 … --kildetekst … --liste … --ud <html>`: et lokalt ark (0600) med kun de udelukkede poster
  - `haandark.py laes --svar <json> … --ud-input <json> --ud-manifest <json> --ud-output <json>`: samme tre filer som en modelkørsel
  - `byg_ark(records: dict) -> str`, `laes_svar(svar: dict, records: dict, …) -> dict`

Arket er en selvstændig HTML-fil uden netværkskald (CSP `default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'`). Det rigtige ark åbnes i en browser uden agentadgang (Safari), ikke i appens browserpanel eller i Chrome med udvidelsen; arket siger det selv øverst. `laes` godtager kun en svarfil med rettighederne 0600 i en privat mappe (`HAAND_SVARFIL_IKKE_PRIVAT`) og skriver, hvilken kommando der flytter den fra Overførsler. Filen slettes ikke af scriptet. Projektejeren vælger klausul og skriver navn, fødsel, køn og evt. vielse; arket gemmer en JSON-fil. Manifestet har `leverandoer: "menneske"` og modelnavnet `haandindtastning-v1` på alle tre pladser.

- [ ] **Step 1: Skriv testene:** `test_arket_har_kun_udelukkede_poster`, `test_arket_har_ingen_eksterne_kald`, `test_html_i_teksten_koeres_ikke` (`<script>` i en opdigtet post vises som tekst), `test_vaerdi_skal_staa_i_klausulen` (`HAAND_VAERDI_IKKE_I_KLAUSUL`), `test_navn_mangler_afvises`, `test_output_godtages_af_s3`, `test_konsol_viser_kun_noegler`, `test_filer_er_0600`, `test_svarfil_med_aabne_rettigheder_afvises`, `test_csp_tillader_kun_arkets_eget_script`.
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Implementér**
- [ ] **Step 4: Kør; grønne.** Åbn arket for en opdigtet post i browserpanelet, udfyld det, og læs den gemte fil tilbage.
- [ ] **Step 5: Commit** `feat(genimport): lokalt indtastningsark til poster, der ikke må sendes til en model`

### Task 7: Klassisk navneregel (`relation_persona_klassisk.py`)

**Files:**
- Create: `scripts/relation_persona_klassisk.py`, `scripts/test_relation_persona_klassisk.py`, `references/klassiske-titler.json`

**Interfaces:**
- Consumes: `relation_persona_extract_v3.{_name, propose, title_free}` (uændret); `vielser_klassisk.vielser(tekst)`.
- Produces:
  - `navnestart(raw: str) -> int | None`: første tegn efter vielsens dato og bindeord
  - `navn(raw: str) -> tuple[int, int] | None`: spænd i `raw`
  - `bogens_nummer(raw: str) -> int | None`: »2° …« og »Gift 2° …« giver 2; en vielse uden nummer giver `None`
  - `propose(row: dict, cutoff: int, name_override: str | None = None, text_form: str = "raw") -> dict`: samme returform som `relation_persona_extract_v3.propose`, med tegnspænd målt i den oprindelige `raw`

Reglen finder selv navnets begyndelse og slutning. Titler springes over efter listen i `klassiske-titler.json` (hele ord, også sammensatte som »Kammerherre« og »Oberstløjtnant«), og et ord med stort, der ligner en titel, men ikke står på listen, giver parkering. Et enkelt stort bogstav med punktum er en initial og slutter ikke navnet. Navnet slutter ved komma, semikolon, parentes, `f.`, `†`, »til« eller et punktum efter et helt ord. Alt andet (rolle, dødsregel, form) kommer fra `relation_persona_extract_v3.propose` med `name_override`. Er `raw` kun et navn, bruges det uændret.

- [ ] **Step 1: Skriv testene**

```python
@pytest.mark.parametrize("raw, forventet", [
    ("Gift 1° 4 Maj 1860 m. Anna Beate Prøve, f. 1840", "Anna Beate Prøve"),
    ("2° 5 Juni 1870 m. Karen Prøve, f. 1845", "Karen Prøve"),
    ("1602 g. m. Karen Prøve", "Karen Prøve"),
    ("g. sst. 3 Marts 1701 m. Else Fiktiv", "Else Fiktiv"),
    ("Gift 4 Maj 1860 med Anna Beate Prøve, f. 1840", "Anna Beate Prøve"),
    ("Else Fiktiv", "Else Fiktiv"),
    ("Gift 1860 m. Kammerherre Ole Prøve til Prøvegaard", "Ole Prøve")])
def test_navn(raw, forventet):
    fra, til = navn(raw); assert raw[fra:til] == forventet

def test_maanedsnavn_er_aldrig_et_navn():     # alle 12 måneder og deres forkortelser foran »m.«
def test_ukendt_titel_parkeres():              # "Gift 1860 m. Prøvemester Ole Prøve" -> None
def test_vielse_uden_navn_parkeres():         # "Gift 4 Maj 1860." -> None
def test_bogens_nummer():                     # "2° 1610 m. X"->2, "Gift 1° 1602 m. X"->1, "1602 g. m. X"->None
def test_m_i_et_navn_er_ikke_bindeord():      # "Else M. Fiktiv" -> hele navnet
def test_2018_formen_giver_samme_svar():      # de eksisterende eksempler i test_relation_persona_extract_v3 giver ens spænd
```

- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Implementér**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Mål lokalt mod de 53 vielser** (kun antal): fundne navne + parkerede = 53, og 0 månedsnavne. Poster uden for positivlisten tælles af scriptet, men vises aldrig.
- [ ] **Step 6: Commit** `feat(genimport): navneregel for vielser i ældre udgaver`

### Task 8: Krydstjek af død og fødsel (`livskrydstjek.py`)

**Files:**
- Create: `scripts/livskrydstjek.py`, `scripts/test_livskrydstjek.py`

**Interfaces:**
- Consumes: udtrækkets claims (`runner_output[].forslag`) og `segment_flok`-postens `liv` og `tekst`.
- Produces: `uafklarede(claims: list[dict], post: dict) -> set[int]`: indeks på de claims, der skal skrives som `unresolved` (plan B, D4).

Reglen: `person.death`/`person.burial` på hovedpersonen kræver, at `liv.status == "doed_i_bogen"`. `person.birth` med et årstal kræver `liv.foedt == årstal`. Har opdelingen en død eller en fødsel, som udtrækket mangler, melder funktionen `MANGLER_DOED`/`MANGLER_FOEDSEL` i en separat liste `mangler(claims, post) -> list[str]`.

- [ ] **Step 1: Skriv testene:** `test_ens_giver_intet`, `test_aegtefaelles_doed_paa_hovedpersonen_er_uafklaret`, `test_forbyttet_foedselsaar_er_uafklaret`, `test_foedsel_uden_aarstal_i_opdelingen_er_uafklaret`, `test_manglende_doed_meldes`, `test_claims_om_andre_roeres_ikke` (`source_persona_id` er `None`).
- [ ] **Step 2: Kør; fejler**
- [ ] **Step 3: Implementér**
- [ ] **Step 4: Kør; grønne**
- [ ] **Step 5: Commit** `feat(genimport): krydstjek af modellens døds- og fødselsoplysninger`

### Task 9: Hele vejen på opdigtede data

**Files:**
- Create: `scripts/test_klassisk_ende_til_ende.py`
- Modify: `docs/evidensbaseret-genimport/bardenfleth-forundersoegelse/README.md` (kommandoer og status for mangel 5, 6, 8, 9, 10 og 16)

- [ ] **Step 1: Skriv testen.** En opdigtet stamtavle med dublet, post uden nummer, ældre led og en mulig nulevende går gennem `s1_poster` → `build_manifest` (S1) → klausuler → `byg_liste` → `byg_input` → `byg_manifest` → `run_evidence_claude.main` med falsk klient (enighed, uenighed og et afvist svar) → afgørelsespakke (bygget af testen, fordi `prepare_import_chain.py` er låst: `profile_id` og `runner_manifest_sha256` pr. række og to forslagsprofiler med afvisningsregel, én for modelsvar og én for håndsvar) → `build_import_proposal_manifest.build_manifest`, kaldt én gang pr. profil. Krav: hver tilladt post har én `interpretation_proposal`; den mulige nulevendes nøgle og tekst findes i ingen fil fra modelvejen; den nulevendes række kommer fra `haandark`; en forbyttet død findes af `livskrydstjek`.
- [ ] **Step 2: Kør; ret det, sammenkoblingen afslører, i den opgave, der ejer koden**
- [ ] **Step 3: Kør hele Python-jobbet lokalt** med `python3 tools/ci-lokalt/ci_lokalt.py --jobs python`; grønt, og antallet af spring er uændret
- [ ] **Step 4: Commit** `test(genimport): opdigtet stamtavle fra bogtekst til S3-forslag`

## Uden for planen

Kilderækken og alle SQL-udkast (plan B). Profiler til S1-S4, S2-klausulregler, flok-henvisning og kædens driver: efter PR #872 og 7b's import. Kørsel på bogteksten: efter projektejerens særskilte ja.
