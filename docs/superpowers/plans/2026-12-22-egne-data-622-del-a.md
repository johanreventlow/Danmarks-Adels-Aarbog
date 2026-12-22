# Plan: trin 4, del A – mindre at hente fra start (#622)

> Design: [personsiden henter kun sine egne data](../specs/2026-12-22-egne-data-622-design.md). Kun `web/`. Ingen databaseændring.

**Mål:** den fælles fil falder fra ca. 247 kB til højst 185 kB (gzip), siden i adressen hentes samtidig med den, og personsiden henter ikke ting, den
ikke viser. Ingen synlig ændring ud over hastigheden.

**Regler:** én commit pr. opgave, dansk Conventional Commit, `git add <filer>`. Test først. Ingen ændring i `packages/` eller `mobile/`.

## Opgave 1: hver side i sin egen fil

**Filer:** ny `web/src/sider.ts`, ny `web/src/components/Side.tsx`, ændret `web/src/Folgesvend.tsx`, ny `web/src/__tests__/sider.test.tsx`.

- `sider.ts` har én post pr. visning: `{ person: () => import('./components/PersonSide'), … }`. Kun `import()`; ingen almindelige imports af
  komponenter eller `@daa/core`, så filen kan ligge i den lille startfil (opgave 2).
- `sideAfSti(sti)` oversætter en adresse til en post i listen med rene tekstsammenligninger. En test løber alle adresseformer i `data/nav.ts` igennem og
  kræver samme svar som `parseFolgesvendPath`.
- `Side.tsx`: `lavSide(hent, vaelg)` giver en komponent, der
  - gengiver direkte, når filen allerede er hentet (ikke `React.lazy` hver gang: den viser ventetilstanden et øjeblik, også når filen er klar)
  - ellers viser »Henter …« i samme stil som i dag
  - ved fejl viser `Tilstand` med »Siden kunne ikke hentes« og »Genindlæs siden«. Chrome henter ikke samme fil igen, før siden genindlæses
    (målt i #820, `KortGraense.tsx`), så »Prøv igen« uden genindlæsning ville altid fejle. Fejlen forsvinder, når læseren går til en anden side.
- `Folgesvend.tsx` bruger de nye komponenter for PersonSide, DetailPanel, HomeView, TreeView, StartFra, RelateView, EstatesView, SlaegtensArmsView,
  AboutView, BookmarksView, MinSide, OverviewMapView, PresensView og SoegView.
- Når modellen er landet og browseren er ledig, hentes de øvrige sider i baggrunden (ikke ved »spar data«). Uden `requestIdleCallback` (Safari) bruges
  en timer på 2 sekunder.

**Tests:** en side, der er hentet, vises i første gengivelse; en fejl viser beskeden, og hovedet bliver stående; skift til en anden side rydder fejlen;
`Folgesvend.*`-testene er grønne uden at blive svækket (kun `getBy` → `findBy`, hvor en side nu kommer et øjeblik senere).

## Opgave 2: en lille startfil

**Filer:** ny `web/src/start.ts`, `web/src/main.tsx` → `web/src/app.tsx`, `web/index.html`, `web/vite.config.ts`, ny `web/scripts/byg.test.mjs`,
`.github/workflows/ci.yml`.

- `start.ts` henter stilark og skrifter (så de fortsat ligger som `<link>` i siden), begynder `import('./app')` og derefter filen for `sideAfSti`.
- Et lille Vite-tillæg skriver `<link rel="modulepreload">` for appens fil og `<link rel="preconnect" crossorigin>` til databasens adresse ind i
  `index.html`. Uden det kommer appens fil først, når startfilen er kørt, altså ét svar senere.
- Kan appens fil ikke hentes, skriver `start.ts` en kort besked med »Genindlæs siden« i `#root`. Ellers ville siden være hvid.
- `byg.test.mjs` (node:test) kører efter bygget i CI og kræver, at startfilen er under 5 kB og ikke har en almindelig `import` af en anden fil, at appens fil
  er højst 185 kB (gzip), at `index.html` har stilark, `modulepreload` og `preconnect`, og at der ikke er et script skrevet direkte i siden.

**Tests:** `byg.test.mjs`; en browsertest, hvor appens fil og en sides fil svarer 404.

## Opgave 3: hent kun besiddelser, hvor de vises

**Filer:** `web/src/Folgesvend.tsx`, `web/src/__tests__/Folgesvend.detaljeHentning.test.tsx`.

- `fetchEstates` kaldes kun på forsiden, slægtssiden, besiddelser og søgning. Går læseren dertil, hentes de dér; de hentes stadig kun én gang.
- **Tests:** personsiden, stamtræet og »Er vi i familie?« kalder ikke `fetchEstates`; klik til besiddelser gør; to skift frem og tilbage giver ét kald.

## Opgave 4: kontraktversionen ved opstart

**Filer:** `web/src/data/public.ts`, `web/src/app.tsx`, testen ved siden af `public.ts`.

- `forhaandsHentKontraktVersion()` bruger den eksisterende gemte forespørgsel (`hentKontraktVersion`) og kaldes ved opstart på personsider og stamtræ. En
  fejl her er stille; den rigtige hentning prøver selv igen og viser fejlen som i dag.
- **Tests:** ét kald i alt ved opstart plus første person; fejler det første, prøver personens hentning igen.

## Opgave 5: mål og afslut

- Før og efter på en bygget udgave med komprimering: fire sider, tre besøg, telefon med langsomt net, maskinen i ro. Hop, første tekst, LCP og kald.
  Forventet på personsiden: 0,3-0,5 s lavere LCP. Bliver en side langsommere, stoppes der og findes en årsag.
- Hele webtesten, typetjek, lint, bygtest og hele browsertesten lokalt.
- Uafhængigt review af grenen. Draft-PR `[MÅ MERGES]` efter skabelonen; **mobil:** ikke relevant, fordi mobilappen er én fil på telefonen.

## Risici

| Risiko | Kontrol |
|---|---|
| En ny udgave af hjemmesiden fjerner gamle filer, mens en fane er åben | besked og genindlæsning; browsertest med 404 |
| Siden hopper, når dens fil lander | CLS måles før og efter; »Henter …« står, hvor den også står i dag |
| Fokus og rulning ved sideskift (#820, R38-16) | `router-historik.spec.ts` og `web-rest.spec.ts` skal være grønne |
| Startfilen vokser ubemærket | `byg.test.mjs` |
