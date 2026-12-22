# Overdragelse: 7b L1b PR 4 og rester-blokken, fra cloud-session til lokal session (2026-12-22)

Skrevet til den lokale session på projektejerens Mac, som overtager #786 og #787. Cloud-sessionen er færdig og
ændrer ikke mere på grenene. Den følger heller ikke længere PR'erne. Forrige handoff: `pr4-handoff.md` (samme mappe).
Delplanen for Task 20 med alle afgørelser og »Før Task 21«: `docs/superpowers/plans/7b-l1b/task20-delplan.md` på
`feat/7b-l1b-kaede` (§8, ~linje 500-560).

## Status ved overdragelsen

| PR | Gren | Head | CI | Mergebar |
|---|---|---|---|---|
| [#787](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/pull/787) rester-DDL | `fix/7b-l1b-rester` | `f1c0d1fe` | alle 9 jobs grønne (PG17, R, node, python) | ja |
| [#786](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/pull/786) L1b-kæden | `feat/7b-l1b-kaede` | `c3decf77` | alle 9 jobs grønne | ja |

- Begge er draft og har titel/afsnit »MERGE IKKE – afventer CI og Codex«. **Merge-rækkefølge: #787 før #786**, kun med projektejerens ja.
- **Prod-base for #787:** `686f65c1`, dvs. main efter #780 red-opret-foraeldrefamilie, `docs/database-current-state.md` §102.
  Main er siden gået videre (#798, #800, #802), men uden ændringer i `schema.sql`/`db-*.sql`. Tjek, at ingen ny
  DDL-blok er kommet i prod, før generalprøven. Er der det, skal rester-blokken igen flyttes, så den står sidst. Mønstret
  er commits `09b75d29` og `5f578ecc`: upgrade-testens base og slutblok, CI-trinnets base og pensionering i `tests/ikke-i-ci.txt`.
- **Rester-blokkens tal ved `f1c0d1fe`:**
  - Blokkens sha256 er `df941e71352434026f706e9db15e3070a74a219587dece50a5da12507a8f4ae5` (2.089 linjer).
  - `SHA_ENHEDER` er `7647dd7fef7fff96f27900fff8e2bd0da07b2c569f183c007f41da94f1b31f9e`.
  - Blokken overskriver 17 eksisterende funktioner, og før-kontrollen pinner basens md5 for alle 17.
  - Begge sha'er står i `tools/7b-l1b-ddl/koer-blok.zsh` og i runbookens tabel (`docs/runbooks/2026-12-20-7b-l1b-import-ddl.md`).
  - **De ændres igen, hvis du rører blokken.** Genberegn dem én gang, når alle DDL-rettelser er inde.
- **Fortryd-rækkefølge i prod:** rester-blokkens DDL-fortryd (`docs/runbooks/2026-12-20-7b-l1b-rester-ddl-fortryd.sql`)
  skal køre før L1b-importens. DDL-fortrydelsen tager nu `LOCK TABLE ... IN SHARE MODE` på kandidatkørsler og
  dispositioner fra datatjek til commit. Mens den kører, blokeres kandidatregistrering.

## Hvad der er lavet siden handoff'en

**#786, Task 20 (20a-20h):**
- **Kæden:** rygradsdriveren og manifestklasserne.
- **SQL:** 12 udvælgere (`udvaelg_*.sql`) med test mod en fixtur.
- **R:** klassen `relation_persona` med egen profil.
- **Værktøjer:** til godkendelsesinputtet (`byg_godkendelse_input.py`) og til relationspersona-manifestet.
- **Reviews:** Opus/Fable-reviews og slutreviewet er rettet.
- **Codex-reviewet ved `322f30e0` (NO-GO, 7 fund):** alle 7 er reelle og rettet i `a6b1c7c6..c3decf77`, hvert med en test,
  der var rød før rettelsen og er det igen i mutationsprøven. Tabellen over fund og løsning står i PR-teksten.
  Restvinduet fra fund 3 er lukket server-side i #787 (`begin_import_kerne`).

**#787, opgave 2, blokken `import-l1b-rester`:**
- (a) FK-indeks.
- (b) Hurtigere `import_vindue_vurder` med GIN-indeks.
- (c) Fortrydelsen fjerner børneklausul v1.
- (d) Tillægsgodkendelse og K2.
- (e) `private.gaeldende_kandidatkoersel`, der springer gatekørsler over i 13 opslag i 10 funktioner.
- **Codex-reviewet ved `e15aa00e` (NO-GO, 6 fund):** alle er reelle og rettet i `7b89967a..f1c0d1fe`:
  - låsen i DDL-fortryd;
  - personsletning af v1-kopien;
  - tillæggets oprindelsesbevis;
  - datavagt mod udestående K2-tillæg;
  - replay-kvittering;
  - kort_samme-testen gjort ægte.
- **Desuden:** `begin_import_kerne` afviser `IMPORT_BATCH_KOERSEL_AFVIGER`, når autorisationens `koersel` ikke er den låste
  rækkes. Én testforventning er derfor ændret (`tl-gammel-koersel`), med begrundelse i commit `83101551`.

## Åbent, og hvem der tager det

1. **Din egen Codex-runde.** Den blev efterprøvet mod lokal PG17 og R og er ikke dækket af ovenstående:
   - S5 i R slår op på `source_record_key` frem for `record_key`.
   - Et nej-kort på et klyngemedlem stopper ikke bindingen.
   - Kørsel 2 får ingen medlemskaber.
   - En relationspersona kan skrive på fremmede poster i samme kilde.
   - `identity_rule` mangler efter tillægget.
   - Gate-eksporten kender ikke led A/B.
   - Klyngebørn vælter S8.
   - Tillægstrinnet er ikke bygget.

   Byg dem oven på `f1c0d1fe` / `c3decf77`. Dine tre DDL-punkter går i rester-blokken. Cloud-sessionens
   `83101551` og `8079cada` har allerede rørt `begin_import_kerne` og tillæggets klynge-oprindelse, så rebaser dine ændringer på dem.
2. **Nyt Codex-review på de endelige heads** af begge grene (`gpt-6.2-sol`, effort `high`).
3. **Generalprøve af #787** med den endelige blok-sha. Kør først før-kontrollen
   (`docs/runbooks/2026-12-21-7b-l1b-rester-foer.sql`).
4. **Merge** #787, derefter prod-DDL efter runbooken. Opdatér `docs/database-current-state.md` med næste ledige §, sandsynligvis §103.
   Merge derefter #786.
5. **Efter prod-DDL:** slå kædens to vagter til, `GATE_REGISTRERING_UNDERSTOETTET` og `TILLAEG_UNDERSTOETTET` i
   `run_import_chain.py`. Indtil da stopper kæden med `venter_paa_ddl` (exit 12).
6. **Før Task 21** (delplanens §8):
   - Redaktøren afgør dispositionerne i en sha-pinnet afgørelsespakke. Intet værktøj skriver dispositionskortene endnu.
   - Mål antallet af bundne børn, der kun har et navnepar (B37o). Er det over 0, sidder kørslen fast i `s8-familie`.

## Kendte begrænsninger i kæden (står også i #786's PR-tekst)

- **Fund 4 (kandidatdrift):** ved genkørsel med en frossen gate køres kandidatporten igen før hovedgodkendelsen, og
  hele dens udfald sammenlignes. Prisen er en ekstra gatekørsel pr. genkørsel.
- **Fund 5:** godkendelsesinputtet er bundet til importen og krydstjekkets afgørelser, men ikke til krydstjekeksporten
  eller S4-manifesterne. Kæden kan ikke efterprøve dem på det tidspunkt.
- **CI-node:** web-testen `Redaktion.ekstraFelter.test.tsx` gav to gange en vitest-teardown-fejl på #786, selv om alle
  tests bestod. Den var grøn i seneste kørsel. Main har siden rettet en anden ustabil web-test (#800).

## Regler, der stadig gælder

- Ingen force-push og ingen history-rewrite på grenene. Projektejeren har valgt at lade forfatteren `Claude` og
  attributionslinjerne i `be9a9c9c` stå.
- Ændr aldrig en testforventning uden en kodeændring, der begrunder den. Spring ingen tests over. Testdata skal være opfundet (repoet er offentligt).
- `work_presens*/` må aldrig sendes til en model (invariant 8).
- Merge, prod og tags kun med projektejerens ja.
