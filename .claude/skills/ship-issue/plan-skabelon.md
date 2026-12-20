# Plan for #N — <titel>

Skabelonen udfyldes i jobbets tmp-mappe, ikke i repoet. Alle felter er påkrævede. »Ikke relevant« kræver en grund.

## Mål

Skriv 1–2 sætninger i hverdagssprog: hvad kan brugeren eller redaktøren, når det er færdigt?

## Kobling

- Issue: #N. Er det et samle-issue, så skriv hvilken post.
- Gren og worktree-sti.
- Genimport-område: ja/nej. Ved ja: roadmapmål, værdikædeled, leverancetype og det workflow, det erstatter
  (CLAUDE.md, evidensbaseret genimport).

## Acceptkriterier

Hvert kriterium skal kunne observeres og testes.

1. …
2. …

## Tests først

| Kriterium | Testfil · testnavn | Forventet fejl før ændringen | Set fejle (kommando → fejllinje) |
|---|---|---|---|
| 1 | | | |

## Flader

Sæt kryds og giv en grund ved »ikke relevant«:

- [ ] web
- [ ] mobil
- [ ] packages/core, feed, theme, map-style eller identity-candidates
- [ ] DB (schema.sql, db-migrations.sql, db-rls.sql, db-verify.sql)
- [ ] R
- [ ] python

**Mobil-linje:** følger med · følger i #… · ikke relevant, fordi …

## Hvad rammer prod?

1. Kræver det DDL eller en datablok? Hvad er fortrydelsen?
2. Hvilke nye id'er er tilfældige, og indgår de i ark, hashes eller senere skrivninger?
3. Nye anon-grants, public-funktioner, RLS-ændringer eller CSP-kilder?
4. Rammer det levende personer (`person.levende`) eller personsletningen?

→ Merge-mærke: `[MÅ MERGES]` · `[MERGE IKKE – prod-DDL først]` · `[MERGE IKKE – afventer X]`

## Delte typer og DB-felter, der ændres

Navnene her styrer søgningen i trin 4.

| Navn | Slags (type/felt/RPC/kolonne/view) | Steder fundet (antal) | Opdateret |
|---|---|---|---|

## Verifikationstabel

Udfyldes i trin 7. En tom række betyder ikke gjort.

| # | Hvad | Kommando | Forventet | Faktisk (exitkode/tal) | Dato |
|---|---|---|---|---|---|
| V1 | Nye tests fejlede først | se »Tests først« | rød af den rigtige grund | | |
| V2 | Nye tests består | | exit 0 | | |
| V3 | Main flettet ind, hvis rykket | `git fetch origin` · `git merge origin/main` | ingen konflikt | | |
| V4 | Lokal CI på endelig HEAD | `python3 tools/ci-lokalt/ci_lokalt.py` | exit 0 · ALLE GRØNNE | | |
| V5 | e2e (hvis web/) | `PLAYWRIGHT_PORT=5293 … npm --workspace web exec -- playwright test` | ingen nye røde specs mod origin/main | | |
| V6 | Fixture- og mock-søgning (hvis typer/felter ændret) | trin 4 | alle steder opdateret | | |
| V7 | Plan-specifikke målinger | … | … | | |
| V8 | CI på PR'en | `gh pr checks <nr> --watch` | alle grønne | | |
