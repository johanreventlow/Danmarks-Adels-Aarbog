# Tydeligere redaktørkort + kobberstik med detaljer ved høj zoom (#602-opfølgning)

## Context

Projektejeren har afprøvet PR #675 (detaljekort + søgning i Redaktion → Steder): »det fungerer fint«. Før luftfoto
vil PE have to ting:

1. **Redaktørens kort er utydeligt** (PE's svar): kortet er for blegt, teksterne er svære at læse, og man kan ikke
   skifte til læserens kobberstik for at se, hvordan punktet vil se ud.
2. **Læsernes kobberstik-kort peger på ingenting, når man zoomer helt ind**: `FJERN` i
   `packages/map-style/src/stil.ts:11` fjerner bygninger, POI'er, gårdnavne/bydele (`places_subplace`) og
   småveje/stier. PE vil have alle fire tilbage ved høj zoom, tegnet i kobberstik-stil: bygninger, navne på kirker og
   herregårde, gårdnavne og bydele, småveje og markveje.

**Fund under undersøgelsen:** Protomaps' eget `pois`-lag filtrerer `place_of_worship` (kirker) og `castle`/`manor`
(historic=*) FRA — derfor viser heller ikke redaktørens nye detaljekort kirke- og herregårdsnavne i dag. Fliserne har
dem (kind fra `amenity=place_of_worship` og `historic=<værdi>`, min_zoom typisk 13–15; pois-fliser går til z15 og
overzoomes). Løsningen er ét fælles, eget navnelag.

Luftfoto er udskudt (eget forløb bagefter). Ingen ny ekstern kilde, ingen CSP- eller DB-ændring.

## Rækkefølge og grene

0. **PR #675 merges først** (PE har godkendt på preview; denne plan beder samtidig om ja til merge — merge er gated).
   Ingen prod-DDL, så merge er sikkert.
1. Ny gren fra main efter merge: `feat/kort-detaljer-hoej-zoom` (ny worktree eller den eksisterende
   `kort-spor2-wikidata`). Én PR med to dele (begge rører `@daa/map-style`), atomiske commits pr. task.

## Del A — fælles: kirke- og herregårdsnavne (nyt lag)

- Ny fil `packages/map-style/src/navnelag.ts`: `kirkerOgHerregaarde({ kilde, skrift, farve, glorie, minzoom }):
  LayerSpecification` — symbol-lag på `source-layer: 'pois'`, filter
  `['in', ['get','kind'], ['literal', ['place_of_worship','castle','manor','ruins']]]`, `text-field` = navn
  (samme `name:da`/`name`-coalesce som Protomaps' egne labels bruger — kopiér udtrykket fra `layers()`'s `pois`-lag),
  ingen ikon, `minzoom` 13, `text-size` interpolate 13→11, 18→16.
- Bruges af både `daaKortStil` (kursiv, sepia, papirglorie) og redaktørens stil (mørk, hvid glorie).

## Del B — læsernes kobberstik ved høj zoom (`packages/map-style/src/stil.ts`)

- Fjern `buildings`, `places_subplace`, `roads_other`, `roads_minor_service.*` fra `FJERN` (behold resten: moderne
  støj som `pois` (erstattes af Del A), adresser, envejspile, vejskilte, lufthavn osv.).
- **Bygninger:** genbrug laget, `minzoom: 14`, fyld `#e3d7bd` (papirtone lidt mørkere end `byflade`), + nyt linjelag
  `bygning_omrids` (`source-layer: 'buildings'`, `KORT_BLAEK`, bredde 0.6, opacity interpolate 14→0, 15→0.8).
- **Småveje/markveje:** `roads_other` (stier/markveje) som stiplet blæklinje (`line-dasharray [3,2]`, bredde 0.6,
  minzoom 13); `roads_minor_service` som tynd blæklinje; tilføj bredder i `VEJBREDDE`.
- **Gårdnavne/bydele:** `places_subplace` beholdes (kursiv via den eksisterende symbol-løkke), minzoom 13.
- Indsæt Del A's lag (kursiv, `KORT_SEPIA`).
- Gælder automatisk web (GeoMap) og mobil (`mobile/src/components/kort/daaKortHtml.ts`, `geoMapHtml.ts` bruger samme
  pakke). Mini-kortene er låst til `MINI_MAX_ZOOM` 10,5 og påvirkes ikke.
- Tests (`packages/map-style/src/__tests__/stil.test.ts`): opdatér »fjerner moderne støj« (buildings/subplace/stier er
  nu med, pois/address_label/roads_shields stadig væk); nye: bygninger har minzoom ≥ 14 og et omridslag; navnelaget
  findes med kursiv DAA-skrift; `validateStyleMin` = [].

## Del C — redaktørens kort tydeligere (`packages/map-style/src/standard.ts`, `PlaceringsKort.tsx`)

- **Mindre blegt:** egen flavor oven på `namedFlavor('light')` (som `daaKortStil` gør med `KORT_FARVER`):
  mørkere `buildings` (fx `#b8b0a3`, opacity 0.85 via paint-overskrivning) + omridslag, tydeligere vand/skov/park,
  vejkanter (`*_casing`) mørkere grå, `earth` lys men ikke grå. Nye konstanter `REDAKTOER_FARVER` i `farver.ts`.
- **Læsbare tekster:** alle symbol-lag: tekstfarve mørkere (`color.ink`-nær), hvid glorie bredde ≥ 1.5, størrelse
  ×1.2. NB: zoom-udtryk skal være øverst — gang derfor *udgangsværdierne* i `interpolate`/`step` med faktoren
  (rekursiv hjælper; tal → tal×f, ikke-tal-udgang → `['*', udtryk, f]`), aldrig `['*', ['interpolate', …], f]`.
  `places_subplace` og Del A-laget med fra zoom 12–13.
- **Skift kort:** lille knapgruppe øverst til venstre i `PlaceringsKort` — »Detaljekort« / »Læserens kort«.
  `map.setStyle(kortValg(..., stil).style)`; egne kilder/lag (`naboer`, `fokus`) flyttes fra `map.on('load')` til en
  funktion `tilfoejEgneLag(map)` kaldt på `'style.load'` (fyrer også efter `setStyle`), så de overlever skiftet.
  Valget huskes i `localStorage` (`daa.kortredaktoer.stil`). Nålen (Marker) er DOM og overlever selv.
- Tests: `standard.test.ts` (tekststørrelser er skaleret og zoom-udtryk stadig øverst → `validateStyleMin` = [];
  navnelaget findes; bygningsomrids findes); `PlaceringsKort.test.tsx` (knappen kalder `setStyle` med kobberstik-stil;
  `style.load` gen-tilføjer `naboer`/`fokus`; valget læses fra localStorage).

## Kritiske filer

- `packages/map-style/src/stil.ts` (FJERN, VEJBREDDE, symbol-løkke) · `standard.ts` · `farver.ts` · ny `navnelag.ts`
  · `index.ts`
- `web/src/components/kortredaktoer/PlaceringsKort.tsx` · `web/src/components/kortValg.ts` (uændret API)
- Tests: `packages/map-style/src/__tests__/{stil,standard}.test.ts`,
  `web/src/components/kortredaktoer/__tests__/PlaceringsKort.test.tsx`
- `docs/decisions.md`: kort post øverst (kobberstik viser bygninger/stier/gårdnavne/kirker fra z13–14; redaktørens
  egen kontraststil + stilskifter).

## Udførelse

Som #675: Codex (`gpt-6.2-sol`, effort medium) implementerer Del A→B→C efter en kort plan i
`docs/superpowers/plans/`; jeg læser diffen, kører tests og committer atomisk pr. del; Opus slutkontrol; draft-PR med
`mobil:`-linje »følger med via `@daa/map-style` (mobilens kort bruger samme stil); ingen mobil-UI-ændring«.

## Verifikation

- `npm run test -w @daa/map-style`; `VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=dummy npm run test -w web`;
  `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`; `npm run build -w web`; mobil `npm test` +
  `npm --workspace mobile exec -- tsc --noEmit` (pakkeændring); e2e lokalt (9/9).
- **Visuelt på preview** (fliser kræver nøglen; kun `daa-kort-preview.vercel.app` er på listen — PE kører
  `npx vercel alias set <deployment> daa-kort-preview.vercel.app --scope reventlow` i egen terminal):
  1. Læserkort på en personside, zoom helt ind ved en herregård/kirke: bygning med omrids, kirkenavn i kursiv,
     markveje stiplede, gårdnavne synlige; ved zoom ≤ 12 ser kortet ud som før.
  2. Redaktion → Steder: kortet mindre blegt, tekster læsbare, kirke/herregårdsnavne vises; skift til »Læserens kort«
     og tilbage — nabopunkter, ring og nål består.
- Risiko at måle på preview: om `historic=manor` faktisk når fliserne som `kind: 'manor'` (ikke verificeret i
  dokumentationen); ellers vises herregårde kun via `castle` eller bygningsnavnet.
