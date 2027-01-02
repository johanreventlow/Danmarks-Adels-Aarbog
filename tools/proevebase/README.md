# Prøvebasen: mange opdigtede slægter i en rigtig, lokal database

De små testdata (8-20 personer) viser, om en knap virker. De viser ikke, hvad der sker med tusindvis af personer og hundredvis af usikre
steder. Den 2. januar 2027 stod kortets skygger som én stor rød plet på hjemmesiden, mens alle test var grønne. Prøvebasen viser pletten.

**Alt er opdigtet.** Tallene er valgt efter antallene i `docs/database-current-state.md`; ingen række er hentet fra den rigtige database.

```bash
tools/proevebase/proevebase.sh start     # cirka 25 sekunder; i skyen og på en Mac med postgresql@17 og postgrest fra brew (Mac er ikke prøvet)
(cd web && npx playwright test -c playwright.proevebase.config.ts)   # siderne på stor skærm og telefon, billeder i /tmp/daa-proevebase/billeder
tools/proevebase/proevebase.sh stop
```

Åbn hvert billede. Testene fanger fejl, vandret rulning og den røde plet, ikke om siden ligner det, der er godkendt.

- **Selv klikke rundt:** `start` skriver kommandoen til hjemmesiden og den opdigtede redaktørs login. Redaktøren kan rette rigtigt; en ny `start` begynder forfra.
- **Appen:** byg den som i [`/verify`](../../.claude/skills/verify/SKILL.md), men med `EXPO_PUBLIC_SUPABASE_URL=http://localhost:54321` og `EXPO_PUBLIC_SUPABASE_ANON_KEY=proeve`.
  Kortet virker ikke i appens webudgave.

## Hvad der er i den

Cirka 4.800 personer i seks slægter, hvoraf to er store, én står i to udgaver, og én har 15 linjer. 924 steder, 469 godser og 200 portrætter. Roden er med vilje:

- usikre og manglende datoer, steder uden punkt på kortet, næsten halvdelen af landstederne kun omtrentligt placeret
- manglende køn, personer uden linje, meget lange navne, »NN«, op til 15 børn og fire ægteskaber, ægteskaber på tværs af slægterne
- udgaver, der er uenige, omstridte oplysninger, godser med samme navn, portrætter, hvis fil mangler
- nulevende og private personer, som en gæst ikke må se

Databasens egne regler, funktioner og tidsgrænser gælder (`schema.sql` og `db-rls.sql`), så svarene er de samme, som hjemmesiden ville få.

| Fil | Gør |
|---|---|
| `lav_data.py` | Laver data; det samme hver gang. Ret her, når en ny slags rod skal med |
| `steder.csv` | Opdigtede steder, der ligger på land; kun de største byer findes |
| `indlaes.sql` | Lægger data ind og lader databasen regne de afledte felter ud |
| `server.mjs` | Spiller resten af Supabase: login og tegnede billeder |

**Ikke med:** præsenslister, historier, tekst om slægterne, kortets baggrund og evidenskædens interne poster (biografierne står derfor som »Overgangsdata«).
