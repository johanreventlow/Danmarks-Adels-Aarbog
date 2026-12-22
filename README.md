# Danmarks Adels Aarbog: digital følgesvend

Et søgbart supplement til det trykte Danmarks Adels Aarbog. Læseren kan slå personer op, følge stamtræet, se slægtens besiddelser på kort og få svar på: **Er vi i familie?**

Projektet er en prøve (proof of concept) med én slægt, Reventlow. Hjemmesiden er <https://danmarks-adels-aarbog.vercel.app>. Nulevende personer vises ikke offentligt.

## Hvad ligger hvor

| Mappe eller fil | Indhold |
|---|---|
| [`web/`](web/README.md) | Hjemmesiden, både for læsere og redaktion (React, Vite) |
| [`mobile/`](mobile/README.md) | Appen til iPhone og Android (React Native, Expo). Under udvikling, ikke udgivet |
| `packages/` | Kode, som hjemmesiden og appen deler: slægtskab og søgning (`core`), forsidens strøm (`feed`), farver og skrifter (`theme`) og kortets stil (`map-style`). `identity-candidates` hører til importen |
| `schema.sql`, `db-*.sql` | Databasen (Supabase/Postgres): skema, ændringer, adgangsregler og kontroller |
| `.claude/skills/daa-*`, `R/`, `tools/` | Udtræk fra den trykte bog, indlæsning, kontrol og hjælpeværktøjer |
| [`docs/`](docs/README.md) | Dokumentation. Begynd med indekset |

Hver oplysning gemmes som en kildes påstand og med en redaktionel konklusion ovenpå, så uenige udgaver kan stå side om side. Se [`datamodel-oversigt.md`](datamodel-oversigt.md).

## Kom i gang

Kræver Node 22. Installér altid fra roden; der er én fælles låsefil.

```bash
npm ci
npm run test -w web        # kræver hverken database eller nøgler
```

Start derefter [hjemmesiden](web/README.md) eller [appen](mobile/README.md).

| Test | Kommando fra roden |
|---|---|
| Hjemmesiden | `npm run test -w web` |
| Appen | `npm test -w mobile` |
| Delt kode | `npm run test -w @daa/core` (tilsvarende `@daa/feed`, `@daa/theme`, `@daa/map-style`) |
| R | `Rscript run-tests.R` |
| Hele CI lokalt | `python3 tools/ci-lokalt/ci_lokalt.py` |

## Før du ændrer noget

- Læs reglerne i [`CLAUDE.md`](CLAUDE.md). De gælder også for mennesker.
- Pull requests følger [`docs/pull_request_template.md`](docs/pull_request_template.md). Et merge til `main` udgiver hjemmesiden.
- Repoet er offentligt. Nøgler, databasekopier og oplysninger om nulevende må aldrig committes, og testdata skal være opdigtede.
