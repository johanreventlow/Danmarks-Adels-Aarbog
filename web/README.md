# Hjemmesiden

Læsernes side og redaktionens arbejdsbord (`/redaktion`) i samme React-app, bygget med Vite. Browseren taler direkte med Supabase; databasens adgangsregler afgør, hvad den enkelte må se.

## Start

```bash
npm ci                                    # fra repoets rod
cp web/.env.local.example web/.env.local  # udfyld derefter filen
npm run dev -w web
```

| Variabel | Bruges til |
|---|---|
| `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` | Databasen. Uden dem starter siden ikke |
| `VITE_PROTOMAPS_KEY` | Grundkortet. Uden den viser kortene kun en tom papirflade |

Alt med `VITE_` ender i browseren og er offentligt. Brug kun anon-nøglen, aldrig `service_role`.

## Test

| Hvad | Kommando fra `web/` |
|---|---|
| Enhedstests | `npm test` |
| Browserprøver | `CI=1 PLAYWRIGHT_PORT=5293 npx playwright test --retries=0` |
| Typetjek, også af tests | `npx tsc --noEmit -p tsconfig.test.json` |
| Lint | `npm run lint` |

Testene bruger attrap-nøgler og rører aldrig en rigtig database. Browserprøverne kører ikke i CI, så kør dem før merge. Første gang skal browseren hentes med `npx playwright install chromium`. Kør dem ikke samtidig med de andre testsæt: på en travl maskine giver det falske fejl.

## Struktur

| Sti | Indhold |
|---|---|
| `src/Folgesvend.tsx` | Læsernes side: vælger visning ud fra adressen |
| `src/Redaktion.tsx` | Redaktionens arbejdsbord |
| `src/data/nav.ts` | Alle adresser på siden, også de gamle, der omdirigeres |
| `src/data/` | Læsning og skrivning mod databasen |
| `src/components/` | Visninger og byggesten |
| `api/forside-data.ts` | Vercel-funktion, der pakker forsidens data og gemmer dem i Vercels cache |
| `e2e/` | Browserprøver |

Logik, som appen også bruger, hører hjemme i `packages/`, ikke her.

## Udgivelse

Vercel udgiver hvert merge til `main`. Andre grene bygges ikke. Skal en gren ses med rigtige data, så push den som `preview/<navn>`; hvert push bruger ét af døgnets byg.

`vercel.json` styrer også, hvilke fremmede adresser siden må hente fra (CSP). En ny kilde, fx til kort eller billeder, skal tilføjes dér. Ellers bliver den blokeret på hjemmesiden, selv om den virker lokalt.
