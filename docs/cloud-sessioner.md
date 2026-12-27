# Cloudsessioner: hvad kan køre i skyen, og hvilke regler gælder

Læses først i enhver Claude Code-cloudsession (`CLAUDE_CODE_REMOTE=true`). En cloudsession får repoet med `CLAUDE.md`, skills og
`.claude/settings.json`, men **ikke** projektejerens egne regler, hukommelse, hooks eller plugins fra Mac'en. Det vigtigste derfra står her.
Kilde: [Claude Code's dokumentation](https://code.claude.com/docs/en/cloud-environments), læst 2026-12-25.

## Fordelingen

| Skyen | Kun Mac'en |
|---|---|
| Design, planer, dokumentation, review | Alt, der ændrer eller måler på den rigtige database |
| Kode i `web/`, `mobile/`, `packages/`, R, Python og SQL-filer | Sikkerhedskopier, prøver på en kopi af prod, private filer |
| Tests: `tools/ci-lokalt/i-skyen.sh`, enkelttests, typetjek | Telefonbyg og prøver på en rigtig telefon |
| Playwright med attrapper (se nedenfor) | Prøver med rigtige data som redaktør |
| Draft-PR'er med Codex-review på GitHub | Grundigt Codex-review af database og adgang |

Præsenslister: følg `/daa-presens`; bøger og udtræk ligger i et privat repo, aldrig her.

## Faste regler

1. **Den rigtige database røres ikke.** Projektejerens Supabase-forbindelse kan være med i sessionen (`mcp__claude_ai_Supabase__*`). Brug den
   ikke, heller ikke til at læse. Mangler der et tal, så skriv en færdig læseforespørgsel, som projektejeren kan få kørt på Mac'en.
2. **Merge til main, tags, tvungen push og sletning af grene** kræver projektejerens udtrykkelige ja hver gang. Hooken, der spørger på
   Mac'en, findes ikke i skyen. GitHub afviser et direkte push til main (regel fra 25/12), men ikke en merge uden ja. Push af egen gren og
   `git merge origin/main` ind i den er i orden.
3. **Ingen `--no-verify`, `git reset --hard`, `git clean -f` eller `rm -rf`** uden ja. Før noget slettes, måles det og vises.
4. **Repoet er offentligt.** Ingen oplysninger om nulevende, ingen hemmeligheder, og kun opdigtede navne og datoer i tests og eksempler.
   Finder du et sikkerhedsproblem, der ikke er kendt i repoet, så skriv det til projektejeren i sessionen, ikke i commit, PR eller issue.
5. **Egen gren og draft-PR.** Præfiks `feat/ fix/ refactor/ docs/ test/ chore/`. Conventional Commits på dansk, én commit pr. opgave,
   ingen linjer om Claude eller sessionen. PR efter `docs/pull_request_template.md`; titlen begynder med [MÅ MERGES] eller [MERGE IKKE – årsag].
   Skriv aldrig »fix: #NNN« til et samle-issue; så lukkes det ved merge.
6. **Databaseændringer** bygges og testes i skyen, men PR'en får »MERGE IKKE – prod-DDL først«. Rækkefølgen er: grøn CI, generalprøve og
   DDL fra Mac'en, derefter merge. Omvendt lægger det hjemmesiden ned.
7. **Design før plan, plan før kode.** Begge får et uafhængigt review og projektejerens ja. Et svar fra en agent er aldrig et ja.
8. **Sproget er enkelt dansk.** Konsekvensen først, teknikken bagefter. Ét spørgsmål ad gangen, og sig, hvad hvert valg betyder i praksis.
   Oplys fejl og det, der ikke er prøvet.
9. **Underagenter** får modellen angivet: `haiku` til mekanisk arbejde, `sonnet` til kode, `opus` til review af en opgave og `fable` til
   review af design, plan eller en hel gren. Agenter, der skriver samtidig, får hver sin worktree.

## Praktisk i skyen

- **Test:** `tools/ci-lokalt/i-skyen.sh` med samme argumenter som `ci_lokalt.py` (ikke `--ref` og `--typecheck`). Den kræver projektets
  cloud-miljø. Ellers brug `npm run test -w <pakke>` og CI på GitHub.
- **e2e** kører ikke i CI. Findes Playwrights browser ikke, så prøv `npx playwright install chromium` fra `web/`. Lykkes det ikke på grund af
  netadgangen, så skriv »e2e mangler« i PR'en; så køres den på Mac'en før merge.
- **GitHub:** kun `gh api` virker; `gh pr`, `gh issue` og `gh run` er spærret. Opskrifterne, også til en draft-PR, står i
  [`/ship-issue`](../.claude/skills/ship-issue/SKILL.md) under »I skyen«. Den skill er vejen for et enkelt issue.
- **Codex-review:** skriv `@codex review` på draft-PR'en, når koden er færdig og testet. Gælder kode og databaseændringer, ikke ren
  dokumentation, også uden for `/ship-issue`. Fremgangsmåden står i skill'en under »Codex på PR'en«.
- **Prøveudgave med rigtige data:** push grenen som `preview/<navn>` (én gang pr. behov). Projektejeren ser den selv.
- **Slut sessionen** med, at alt er pushet, og en PR-tekst, der siger, hvad der er færdigt, hvad der mangler, og hvad Mac'en skal gøre.
  Det, der ikke er pushet, er ikke overdraget.

## Tilbage til Mac'en

PR'en er overdragelsen. På Mac'en: e2e, hvis den mangler, Codex-review, når ændringen rører database eller adgang, generalprøve og DDL,
telefonbyg, og merge efter projektejerens ja. En cloudsession kan også fortsættes i terminalen med `claude --teleport`.
