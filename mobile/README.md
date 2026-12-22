# Appen

Følgesvenden til iPhone og Android, bygget med React Native og Expo 58. Den bruger samme database og samme delte kode (`packages/`) som [hjemmesiden](../web/README.md). Appen er under udvikling og ikke udgivet.

- **Læsere** får forsiden, slægterne, »Dit stamtræ«, kortet og søgningen som faneblade samt »Er vi i familie?«.
- **Redaktører** får efter login egne skærme under `redaktion/`. De begynder i »Dry-run«, hvor intet gemmes.

Læs [Expo 58-dokumentationen](https://docs.expo.dev/versions/v58.0.0/), før du skriver kode; se `AGENTS.md`.

## Start

```bash
npm ci               # fra repoets rod, ikke fra mobile/
cd mobile
npm run ios          # eller npm run android: bygger og starter appen
npm start            # kun udviklingsserveren, når appen er bygget
```

Lav `mobile/.env`. Den må ikke committes.

| Variabel | Bruges til |
|---|---|
| `EXPO_PUBLIC_SUPABASE_URL`, `EXPO_PUBLIC_SUPABASE_ANON_KEY` | Databasen. Uden dem henter appen intet og siger, at `mobile/.env` mangler |
| `EXPO_PUBLIC_PROTOMAPS_KEY` | Grundkortet |

Alt med `EXPO_PUBLIC_` kan læses i den færdige app. Brug kun anon-nøglen, aldrig `service_role`.

## Test

| Hvad | Kommando fra `mobile/` |
|---|---|
| Tests | `npm test` |
| Typetjek | `npx tsc --noEmit` og for tests `npx tsc --noEmit -p tsconfig.test.json` |
| Lint | `npm run lint` (har kendte fejl) |

Testene bruger attrapper. Skærmlæser, kort og bevægelser skal prøves på en telefon.

## Struktur (`src/`)

| Mappe | Indhold |
|---|---|
| `app/` | Skærme; filens placering er adressen (Expo Router). `(tabs)/` er fanebladene |
| `components/` | Visninger og byggesten |
| `data/` | Læsning og skrivning mod databasen og den lokale kopi på telefonen (`lokalKopi/`) |
| `lib/` | Supabase-klient, login, bogmærker og billeder |
| `store/` | Appens fælles tilstand (Zustand) |
| `hooks/`, `navigation/`, `theme/` | Hjælpere til skærmene, navigation og udseende |

Slægtskab, søgning og datoer beregnes i `packages/core`, ikke her.

## Når noget driller

| Det sker | Sandsynlig årsag |
|---|---|
| »Aarbogen kunne ikke hentes« | Intet net, eller databasen svarede ikke. Nævner beskeden `mobile/.env`, mangler filen i bygget |
| Nulevende mangler | Det skal de for gæster. Redaktører ser dem efter login |
| Kun 1.000 rækker hentet | Kaldet henter ikke side for side med `.range()` |
| Fejl om to udgaver af React | Der er installeret fra `mobile/`. Kør `npm ci` fra roden |
| »Developer Disk Image« ved byg til iPhone | Lås telefonen op, og genstart den |
