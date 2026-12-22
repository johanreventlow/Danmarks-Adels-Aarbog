# Plan: trin 4, del A – mindre at hente fra start (#622)

> Design: [personsiden henter kun sine egne data](../specs/2026-12-22-egne-data-622-design.md). Kun `web/`. Ingen databaseændring.
> Rettet 22/12 efter planreview. Den første udgave blev prøvebygget og gjorde personsiden ca. 0,5 s langsommere; se »Prøvebyg« nederst.

**Mål:** det, alle sider henter fra start, falder fra ca. 247 kB til højst 185 kB (gzip), siden i adressen hentes samtidig med det, og personsiden
henter ikke besiddelser, den ikke viser. Ingen synlig ændring ud over hastigheden.

**Regler:** én commit pr. opgave, dansk Conventional Commit, `git add <filer>`. Test først. Ingen ændring i `packages/` eller `mobile/`.

## Opgave 1: hver side i sin egen fil

**Filer:** ny `web/src/sider.ts`, ny `web/src/components/Side.tsx`, ændret `web/src/Folgesvend.tsx`, ny `web/src/__tests__/sider.test.tsx`.

- `sider.ts` har én post pr. visning: `{ person: () => import('./components/PersonSide'), … }`. **Kun appen må importere `sider.ts`, aldrig
  startfilen** (opgave 2). Ellers deler Rollup alt det fælles ud i omkring 35 små filer.
- `Side.tsx`: `lavSide(hent, vaelg)` giver en komponent, der
  - gengiver direkte, når filen allerede er hentet (ikke `React.lazy`: den viser ventetilstanden et øjeblik, også når filen er klar)
  - ellers viser »Henter …« i samme stil som i dag. Lander filen mellem gengivelsen og effekten, skal effekten selv udløse en ny gengivelse; et bart
    `if (Klar) return` ville blive hængende på »Henter …«
  - ved fejl viser `Tilstand` med »Siden kunne ikke hentes« og »Genindlæs siden«. Chrome henter ikke samme fil igen, før siden genindlæses
    (målt i #820, `KortGraense.tsx`), så »Prøv igen« uden genindlæsning ville altid fejle. Fejlen forsvinder, når læseren går til en anden side.
- `Folgesvend.tsx` bruger de nye komponenter for PersonSide, HomeView, TreeView, RelateView, EstatesView, SlaegtensArmsView, AboutView, BookmarksView,
  MinSide, OverviewMapView, PresensView og SoegView.
- **StartFra og DetailPanel** får ikke deres egen fil (1,5 og 4,7 kB). De ligger i stamtræets fil. Panelet sidder uden for `<main>`, og med egen
  ventetilstand ville træet hoppe.
- **De øvrige sider hentes i baggrunden,** når browseren er ledig, og ikke ved »spar data«. På personsiden først, når personens detaljer er landet
  eller fejlet; ellers deler hentningen linjen med biografien. `PresensView` hentes ikke i baggrunden for gæster. Uden `requestIdleCallback` (Safari)
  bruges en timer på 2 sekunder.

**Tests:** en hentet side vises i første gengivelse; en side, der lander mellem gengivelse og effekt, vises; en fejl viser beskeden, og hovedet bliver
stående; skift til en anden side rydder fejlen. De eksisterende tests må ikke svækkes: hent siderne i testopsætningen, så en gemt side i én test ikke
afgør den næste, og kræv, at siden er synlig, før en test påstår, at noget mangler på den.

## Opgave 2: en lille startfil

**Filer:** ny `web/src/start.ts`, `web/src/main.tsx` → `web/src/app.tsx`, `web/index.html`, `web/vite.config.ts`, ny `web/scripts/byg.test.mjs`,
`web/src/__tests__/main.maaling.test.tsx`, `.github/workflows/ci.yml`.

- `start.ts` henter stilark og skrifter (så de fortsat ligger som `<link>` i siden) og begynder `import('./app')`. Det er dens eneste `import()`.
- **Sidens egen fil:** et lille Vite-tillæg skriver, hvilke filer hver side består af, som data i `index.html` (sidens fil og de almindelige imports,
  appen ikke selv har). `start.ts` finder siden med `parseFolgesvendPath(sti, search)` fra `data/nav.ts`, som ingen imports har, og tilføjer
  `<link rel="modulepreload">` for dens filer. Der skrives ingen kopi af adressereglerne.
- Tillægget skriver også `<link rel="modulepreload">` for appens fil med almindelige imports og `<link rel="preconnect" crossorigin>` til databasens
  adresse. Adressen læses fra `configResolved().env`, ikke `process.env` (CI lægger den i `web/.env.local`). Mangler den, udelades linket.
- Kan appens fil ikke hentes, skriver `start.ts` en kort besked med »Genindlæs siden« i `#root`. Ellers ville siden være hvid.
- `byg.test.mjs` (node:test) kører efter bygget i CI og kræver:
  - appens fil **plus alle dens almindelige imports** er højst 185 kB (gzip) i højst 3 filer
  - startfilen er højst 3 kB (gzip) uden almindelig `import` af en anden fil
  - alle sidefiler nævnt i `index.html` findes, og personsiden er blandt dem
  - `index.html` har stilark, `modulepreload` og et `preconnect` med en gyldig adresse, og intet kørbart script er skrevet direkte i siden (CSP)

**Tests:** `byg.test.mjs`; en test af startfilens valg af filer; en browsertest **mod den byggede udgave**, hvor appens fil og en sides fil svarer 404.

## Opgave 3: hent kun besiddelser, hvor de vises

**Filer:** `web/src/Folgesvend.tsx`, `web/src/components/SoegView.tsx`, `web/src/__tests__/Folgesvend.detaljeHentning.test.tsx`, søgningens test.

- `fetchEstates` kaldes kun på forsiden, slægtssiden, besiddelser og søgning. Går læseren dertil, hentes de dér.
- **Kun ét kald:** en ref husker, at kaldet er i gang, og nulstilles ved fejl og »Prøv igen«. Betingelsen `estates === null` er ikke nok, hvis læseren
  skifter væk og tilbage imens.
- **Søgningen må ikke svare forkert, mens besiddelserne hentes.** I dag bliver `null` til en tom liste, så der kan stå »Ingen resultater« og
  »Besiddelser (0)«. `null` vises som »Henter …«.
- **Tests:** personsiden, stamtræet og »Er vi i familie?« kalder ikke `fetchEstates`; klik til besiddelser gør; skift væk og tilbage midt i kaldet giver
  ét kald; søgningen viser »Henter …«, til besiddelserne er landet.

## Opgave 4: mål og afslut

- Før og efter på en bygget udgave med komprimering: fire sider, tre besøg, telefon med langsomt net, maskinen i ro. Hop, første tekst, LCP og kald.
  **Forsiden måles særligt:** prøvebygget viste overskriften ca. 115 ms senere dér. Bliver en side mærkbart langsommere, findes årsagen før PR'en.
- Hele webtesten, typetjek, lint, bygtest og hele browsertesten lokalt.
- Uafhængigt review af grenen. Draft-PR `[MÅ MERGES]` efter skabelonen; **mobil:** ikke relevant, fordi mobilappen er én fil på telefonen.

## Udgår

**Kontraktversionen ved opstart** (tidligere opgave 4). Personens forhåndshentning slår den allerede op, mens modellen hentes, så der er næsten intet at
vinde på en direkte personside.

## Prøvebyg (planreview 22/12)

Lokalt, opdigtet database med 300 ms svartid, 1,6 Mbit/s, median af 5. Tallene er kun til sammenligning.

| | I dag | Første udgave | Denne plan |
|---|---|---|---|
| Appen med almindelige imports | 1 fil, 247,1 kB | 35 filer, 187,6 kB | 2 filer, 175,9 kB |
| JS-filer på en personside | 1 | 47 | 14 |
| Overskrift på en personside | 2372 ms | 2858 ms | 2133 ms |

## Risici

| Risiko | Kontrol |
|---|---|
| En ny udgave af hjemmesiden fjerner gamle filer, mens en fane er åben | besked og genindlæsning; browsertest med 404 på den byggede udgave |
| Siden hopper, når dens fil lander | CLS måles før og efter; »Henter …« står, hvor den også står i dag |
| Fokus og rulning ved sideskift (#820, R38-16) | `router-historik.spec.ts` og `web-rest.spec.ts` skal være grønne |
| Det fælles deles ud i mange små filer | `byg.test.mjs` har loft på både størrelse og antal |
