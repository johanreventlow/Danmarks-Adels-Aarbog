# Historisk billedlaboratorium

Et selvstændigt, lokalt testlaboratorium til at sammenligne teknikker, der får billeder til at ligne
varme, monokrome, bogtrykte illustrationer og graveringer — med originalen ved mouseover/tryk.
Formålet er at vælge teknologi og æstetiske parametre **før** der bygges en produktionskomponent
(`HistoricalImage`) til websitet. Intet her er koblet til produktionssitet.

- Originalbillederne ændres aldrig; al behandling sker i browseren.
- Ingen eksterne AI-API'er, ingen løbende omkostninger.
- Laboratoriet ligger uden for monorepoets npm-workspaces og har sin egen `package-lock.json`.

## Kom i gang

Kræver Node 22.

```sh
cd labs/historisk-billede
npm ci
npm run dev          # http://localhost:5390
```

### Web-appens egne billeder (valgfrit, anbefalet)

Laboratoriets standardbillede er web-appens våben »Den grevelige linje af 1673«. Det og et udvalg
af web-appens øvrige billeder (våben, godser, portrætter af afdøde, segl, medalje) hentes lokalt —
de ligger ikke i git, fordi rettighederne for de fleste er »ukendt«:

```sh
DAA_SUPABASE_URL=https://<projekt-ref>.supabase.co \
DAA_SUPABASE_ANON_KEY=<den offentlige anon-/publishable-nøgle> \
node scripts/hent-webapp-billeder.mjs
```

Scriptet bruger kun den offentlige nøgle (samme adgang som en anonym besøgende). Uden disse
billeder starter laboratoriet på det medfølgende grundvåben.

### Egne billeder

- Upload direkte i laboratoriet (knappen »Upload eget billede« eller træk-og-slip). Uploads forlader
  ikke browseren.
- Eller læg filer i `public/samples/lokal/` med et `manifest.json` (format: se
  `public/samples/KILDER.md`). Mappen er gitignoreret.

## Kommandoer

| Kommando | Hvad |
|---|---|
| `npm run dev` | Udviklingsserver |
| `npm run build` | Typecheck + produktionsbygning til `dist/` |
| `npm run preview` | Server den byggede udgave (port 5391) |
| `npm run typecheck` | TypeScript |
| `npm test` | Enhedstests (vitest) for den rene billedbehandlingskerne |
| `npm run screenshots -- --project=chromium` | Skærmbilleder af Sammenlign-fanen til `skaermbilleder/` (også `firefox`, `webkit`; kræver `npx playwright install`) |

## Brugerfladen

- **Sammenlign** — alle metoder side om side. Mouseover (eller tryk på mobil / Mellemrum på
  tastaturet) viser originalen. Forstør og eksportér PNG pr. metode.
- **Før/efter** — skyder mellem original og valgt metode.
- **Størrelser** — valgt metode i 64, 128, 256, 512 og 1024 px. En mærkat advarer, når kilden er
  mindre end visningen (så er resultatet opskaleret og bør ikke bedømmes).
- **Ydeevne** — simuleret side med 20 eller 100 billeder: tid, cache og hukommelse.
- **Om/reference** — originalvåbnet og den AI-genererede reference med den oprindelige instruktion.
- Kontrolpanel: billeder, presets (indbyggede + egne i `localStorage`), JSON-eksport/-import af
  indstillinger og alle parametre. Global kontakt »Slå alle filtre fra« og valg af flade.
- **Adelsårbogens tema.** Laboratoriet bruger kun temaet fra `packages/theme` (importeret, ikke kopieret):
  brugerfladens farver og skrifter, og billedernes farver. Fladen er `raised`, `ground`, `sunken` eller
  `inverse` (mørk flade: billedet er et indsat tryk på `surfaceRaised` med normal blanding og en tynd
  guldkant). Blæk vælges blandt `ink`, `inkSecondary`, `goldInk` og `bordeaux`; lavering og tonplade blandt
  `gold`, `goldInk`, `inkMutedOnInverse`, `surfaceSunken` og `bordeauxTint`. Indstillingsfiler (version 2)
  gemmer tokennavne; version 1-filer med hex-farver migreres ved indlæsning (ukendte nuancer bliver
  nærmeste temafarve, og der vises en advarsel).

## Arkitektur

```
src/
  engine/        Framework-fri kerne (ingen React) — det, der senere bliver produktionskomponenten
    methods/     Én fil pr. metode (A original, B CSS-filtre, C SVG-gradientkort, D skravering,
                 E gravering, F heraldisk)
    gl/          Én delt WebGL-kontekst til alle billeder + tredjepartsnoter
    palette.ts   Gradientpalet → 256-trins LUT (bruges af SVG, canvas og shaders)
    profiles.ts  Profiler til HistoricalImage: monochrome, heraldic, portrait-engraving,
                 architectural, original-print
  components/    HistoricalImage-prototypen (React)
  lab/           Laboratoriets brugerflade
```

Se `docs/METODER.md` (metoderne), `docs/BIBLIOTEKER-OG-LICENSER.md` (afhængigheder og licenser) og
`docs/ANBEFALINGER.md` (foreløbige anbefalinger og målinger).

## Testet i

Se `docs/ANBEFALINGER.md` for hvilke browsere der faktisk er afprøvet. Playwright-WebKit er ikke
identisk med Safari, og iOS/Android er ikke afprøvet på fysiske enheder.
