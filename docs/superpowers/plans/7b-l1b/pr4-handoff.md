# Handoff: 7b L1b PR 4 — kæden, kortene og kopibeviset (2026-12-20)

Skrevet til en ny session, fx Claude Code i skyen, som hverken har lokal hukommelse, `~/.private` eller prod-adgang.
Læs først CLAUDE.md og de fire styringsdokumenter i `docs/evidensbaseret-genimport/` (vision, roadmap,
teknisk-maalarkitektur, status). `status.md` er fra 7/12 og siger »næste L1b«; den opdateres i Task 21.

## Hvor vi er

- **L1b PR 2 (#725) og PR 3 (#732) er merget og i prod 20/12.** Blokkene `import-rygrad-l1b` og `import-fortryd-l1b`:
  `docs/database-current-state.md` §100. Ingen import er kørt i prod endnu.
- Planen: `docs/superpowers/plans/2026-12-07-7b-l1b-rygrad.md`, afsnit »PR 4« (linje ~1031): Task 20 og Task 21.
- Afgørelser, der binder PR 4: `docs/superpowers/plans/7b-l1b/pr2-afgoerelser.md`, `pr3-afgoerelser.md` (især §15:
  vinduets anker, 14-dagesreglen, genåbning = ny kørsel, kendte rester a-j) og `docs/decisions.md` 2026-12-20.
- Rundturens værktøj fra Task 18 ligger i `tests/sql/import-kontrol/` (tilstand, skelet, audit, indholdshash, uberoert).

## Næste skridt

1. **Task 20 (kan laves i skyen; ren Python + tests, ingen DDL):** gren `feat/7b-l1b-kaede` fra `main`.
   Filer: `.claude/skills/daa-extract/scripts/{prepare_import_chain,run_import_chain,build_import_manifest}.py`,
   `tools/afgoerelsespakke/afgoerelsespakke.py`, r2-profilerne og testene ved siden af (`test_*.py`).
   Kørselsrækkefølge, `KLASSER_MED_AFGOERELSE`, profilfelter og de 8 navngivne tests står i planen. Lukker PR 1's kendte
   rest: krydstjekkets port laver selv eksporten (`foraeldre_par_eksport.sql`) mod databasen lige før porten.
   Verifikation: `python3 -m pytest .claude/skills/daa-extract/scripts tools/afgoerelsespakke -q`; den fulde kommando
   med udelukkelser står i CI's python-job (`.github/workflows/ci.yml`, trinnet »pipeline · pytest«).
2. **Task 21 (kræver projektejerens Mac):** frisk prod-dump i `~/.private`, ny kopi, kør L1a + L1b's kæde, kortene
   afgøres med projektejeren (krydstjek, identitet A og B, dødsgrundlag ca. 29, køn). Stop ved hvert kortsæt.
   Kopibevis i `docs/superpowers/plans/7b-l1b/kopibevis.md`. Kan ikke laves i skyen.

3. **Valgfri opgave 2 (kan laves i skyen, egen PR ved siden af PR 4):** L1b's tre rester i én lille PR, gren
   `fix/7b-l1b-rester` fra `main`. PR 4 må ikke have DDL (planen), derfor en separat PR. Den giver en ny navngiven
   DDL-blok (fx `import-l1b-rester`) sidst i `db-migrations.sql`, samme mønster som `import-fortryd-l1b`: ens krop i
   `schema.sql`, verify-enhed i `db-verify.sql`, opgraderingstest fra prods commit (main efter #732, `a76db943`; se
   `tests/sql/test-import-fortryd-upgrade.sh` for mønstret) og en DDL-fortryd. **Prod-DDL'en kører projektejeren på sin
   Mac efter grøn CI og en generalprøve** (runbook-mønster: `docs/runbooks/2026-12-20-7b-l1b-import-ddl.md`,
   `tools/7b-l1b-ddl/koer-blok.zsh`).
   - **(a) Indeks på tre fremmednøgler:** `private.creation_import(source_id)`,
     `private.creation_import_fortrydelse(batch_id)`, `private.creation_import_udskudt(interpretation_id)`. Tabellerne er
     tomme i prod, så `CREATE INDEX` (ikke `CONCURRENTLY`) i blokken er billigt.
   - **(b) Hurtigere `private.import_vindue_vurder(uuid, boolean)`** (`schema.sql` ~linje 35216). Værste fald er en
     sekventiel gennemgang af `change_event` i intervallet; generalprøven målte 134 s ved 1,2 mio. syntetiske hændelser
     (prods statement_timeout er 2 min). Find et indeks eller en omskrivning, der gør opslaget uafhængigt af
     historikkens længde, og mål med testen i `tests/sql/` (vinduesmålingen i `docs/runbooks/2026-12-20-7b-l1b-maaling.sql`
     og `docs/runbooks/2026-12-20-7b-l1b-generalproeve.zsh`). Funktionens adfærd må ikke ændres; kun tiden.
   - **(c) Forældreløs børneklausul:** efter en fortrydelse står én `boerneklausul-v1`-fortolkning (v1, `proposed`)
     tilbage pr. fortrudt kørsel (`pr3-afgoerelser.md` §15 rest a, og B50a). Analysér først, om fortrydelsen skal
     fjerne den, eller om den skal markeres død, så den ikke vises i arket. Fremlæg valget for projektejeren før kode.
     Skelet-invarianten i `tests/sql/import-kontrol/skelet.sql` skal følge med.

## Arbejdsform (projektejerens valg)

- Plan-udførelse med subagenter: Sonnet koder, Opus (effort high) reviewer hver opgave, Fable til slutreview af hele
  grenen (stående ja, se CLAUDE.md). Codex `gpt-6.2-sol` til ekstra review; aldrig `gpt-6.2-astra`.
- **I skyen er Codex ikke til rådighed** (pluginet kører projektejerens lokale Codex-CLI og login). Brug Opus som
  ekstra reviewer dér, og notér i PR'en, at Codex-reviewet mangler; det tages på projektejerens Mac før merge.
- Projektejerens »stående tilladelser« fra 17/12 (ingen pause mellem opgaver, egne afgørelser) gjaldt PR 3. **Spørg,
  om de også gælder PR 4**, før du kører flere opgaver i træk.
- Commit atomisk pr. opgave; push af feature-gren er stående ja; merge, prod og tags kræver ja. Draft-PR. Ingen
  Claude-attribution og ingen Claude-Session-linje i commits eller PR'er.
- CI kører kun på PR'er og koster minutter: push samlet, når en PR er klar.
- Ret aldrig en tests forventning for at få den grøn uden at kunne pege på den kodeændring, der begrunder det.
- Eksempeldata i tests og docs skal være opdigtede (repoet er offentligt).

## Kendte rester fra L1b (detaljer i opgave 2 ovenfor; resten af listen i `pr3-afgoerelser.md` §15)

- Tre fremmednøgler uden indeks: `creation_import.source_id`, `creation_import_fortrydelse.batch_id`,
  `creation_import_udskudt.interpretation_id` (Supabase performance-advisor, INFO).
- `import_vindue_vurder` er langsom ved ~1,5 mio. `change_event` (prod: 21.538).
- En død række i børneklausul-arket pr. fortrudt kørsel.

## Arkiv

Ledger, reviews og agent-noter fra L1b ligger lokalt hos projektejeren (`.superpowers/sdd/arkiv-7b-l1b/`, gitignoreret)
og findes ikke i repoet.
