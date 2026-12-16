# Mobil: tegn og lag på slægtens kort (#688) — design

> Mobilens del af kort spor 4, del 1. Webbens design gælder og gentages ikke her:
> `docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md` (web i PR #689, småfund i PR #703).
> Projektejeren 12/12: lagene vælges i et ark bag én »Lag«-pille (valg A).

## Hvorfor

Web og mobil skal vise samme kort med samme tal. I dag tæller mobilen på sin egen måde: dubletter fra to udgaver
tælles dobbelt, og »uden årstal« tæller rå punkter. Den viser også runde prikker i stedet for segl og har ingen lag.

## Mål

1. **Samme tal som web.** Mobilen bruger `samlKortSteder` fra `@daa/core` i stedet for `grupperKortSteder`
   (`mobile/src/data/kort.ts`). Det giver antal = personer + godser efter fletning, grå steder, `lagtal` og `udenAar`.
2. **Samme tegn som web.** Mobilens WebView-kort (`daaKortHtml.ts`) får segl fra `@daa/map-style/tegn`:
   - hule segl ved usikre punkter;
   - grå steder i egen kilde uden klynger, med tal;
   - små tegn på samlede steder;
   - klynger, der viser summen af `antal`.

   Lag- og kilde-id'er er de samme som på web: `kort-steder`, `kort-graa`, `kort-klynger` og `kort-minitegn-*`.
3. **Lag.** En pille »Lag« i `KortPiller` åbner et ark med fem kontakter: Fødsel, Vielse, Død, Begravelse og Godser.
   - Hver række viser lagets segl (`SvgXml` fra `react-native-svg`) og lagets tal (`lagtal`).
   - Pillen erstatter pillerne »Besiddelser« og »Personer«. Godser svarer til det gamle »Besiddelser«, og de fire
     begivenhedslag til det gamle »Personer«, bare finere opdelt.
   - Pillens tekst viser, når lag er slået fra (fx »Lag · 3 af 5«), og et lag slået fra tæller med i `filtreAktive`.
4. **Forklaring af usikkerhed** (invariant 7). Med kernens regel er et segl hult, så snart stedet har et usikkert
   punkt (`omtrentlig !== 'ingen'`). I dag er det kun, når alle punkter er usikre. Mobilen har ingen forklaring på
   hovedkortet i dag, så der kommer to:
   - lagarket får en linje »Hult punkt = omtrentlig placering« (samme tekst som web og mobilens `KORT_FORKLARING`);
   - kortet viser samme lille forklaring som web (`visForklaring` i `web/src/components/GeoMap.tsx`), når et synligt
     sted er usikkert.

## Ikke-mål

- **Arket ved tryk** (»hvad skete her«, `stedetsIndhold`) bevares. Det viser allerede mere end webbens boks: år,
  ægtefæller og ejerrækker. Det skal kun følge de valgte lag (se Afgørelser). Begivenhedslinjerne får ikke segl i
  denne runde.
- **Linjefiltret** ændres ikke. Mobilens `filtrerKortPunkter` beholder en vielse, når en af parterne hører til
  linjen. Det er samme regel som webbens filter via `partnere`.
- **Stedsiden** og »Se hele stedet« kommer efter steder-fase 3.
- **Filtrene gemmes ikke.** De er komponenttilstand i `KortSkaerm` (`useState`), som på web.

## Afgørelser

**Projektejerens:**
- Lagvælger: pillen »Lag« åbner et ark (valg A, 12/12).
- **Minikortet** (personsidens og godssidens lille kort, `GeoMap.tsx` / `geoMapHtml.ts`) får segl uden tal og uden
  klynger, som webbens `mode='mini'` (valg A, 12/12). Det bruger `samlKortSteder` og samme segl. Tryk og
  forklaringsteksten opfører sig som i dag.
- **Fokus-tilstand** (én person på det store kort) viser ingen tal på segl og klynger, som webbens kort med én
  persons steder (valg A, 12/12). Lagarkets tal og listernes tal bliver.

**Mine egne, som kan rettes:**

- **Lag i filtrene.** `KortFiltre` får `lag: KortLag[]`, som standard alle fem. `besiddelser` og `personer` udgår.
  - Søgningens godsliste bliver `lag.includes('gods') ? linjensGodser : []` (`KortSkaerm.tsx`).
  - Alle lag må slukkes, som på web. Kortet viser så samme tomme besked som web (»Ingen steder med de valgte lag«,
    med periode-varianten fra PR #703).
  - Mobilens gamle lås (man kunne ikke slukke både Besiddelser og Personer) udgår.
- **Hvilke punkter kernen får.** `samling = samlKortSteder(punkterFoerPeriode, { lag, periode, visUdenAar })`, hvor
  `punkterFoerPeriode` kun er linjefiltreret. Det er kernen, der anvender perioden, så den ikke filtreres to gange, og
  grå steder opstår.
  - `lagtal` og `udenAar` kommer fra samme kald.
  - Periodearkets forhåndstal for en periode, der endnu ikke er valgt, er
    `samlKortSteder(punkterFoerPeriode, { lag, periode: valg }).udenAar`. Tallet tæller forskellige personer og
    godser med udaterede punkter på steder uden daterede punkter i perioden (kernens definition).
- **Arkets punkter.** `indhold(noegle)` bruger fortsat de **rå** punkter grupperet pr. stedsnøgle
  (`punkterVedNoegle`), nu filtreret på `lag` og periode/visUdenAar som før, ikke `KortStedSamlet.punkter`. Kernens
  punkter er flettede kopier, og arkets »også«-navne og ejergrupper ville miste oplysninger.
  - Arkets overskrift bliver kernens `sted.navn`, så kortets navn og arkets overskrift er ens. »Også«-listen beholder
    mobilens indhold.
- **`KortSted` til søgning, »i nærheden« og udsnit.** `KortSted` afledes af `steder ∪ graa`:
  - `slags = lag.includes('gods') ? 'gods' : 'sted'`;
  - `daempet = stedet kommer fra graa`;
  - `antal`, `omtrentlig`, `navn`, `noegle`, `lat` og `lon` direkte fra kernen.

  `kortSoeg`, `iNaerheden`, `stederIUdsnit`, `useValgtSted`, fokus-tilstandens `skjulteSteder` og
  `DANMARK_HJOERNER` (`KortSkaerm.tsx`) følger typen. `grupperKortSteder` fjernes, når ingen kalder den.
- **Listernes tal.** `StedRaekke` (»i nærheden« og »i udsnittet«) viser i dag `antalPersoner` fra arket. Den skal vise
  samme tal som seglet, delt op i ord: `KortSted` får `personer` og `godser` (talt fra kernens punkter som `antal`;
  `personer + godser = antal`), og rækken skriver fx »3 personer · 1 gods« og udelader nuller. Ellers kan liste og
  segl vise forskellige tal for samme sted.
- **Beskeden til WebView'et.** `steder`-beskeden sender flade felter som webbens `stedFeature`: `noegle, lat, lon,
  navn, antal, art, variant, graa, visTal, l_foedsel … l_gods`. Den sender ikke hele `KortStedSamlet` med `punkter`,
  da broen ellers får store data ved hvert filterskift, og arrays ikke kan bruges i MapLibre-udtryk.
  `daaKortProtokol.ts` (`TilKort`) og dens tests opdateres.
- **Segl i WebView'et.** Seglene registreres via `styleimagemissing` med SVG-data-URL'er og
  `addImage(id, billede, { pixelRatio: 2 })`. Lagene tilføjes synkront i `load`, så `klar` sendes som i dag. Det
  mønster kører allerede i mobilens WebView for træmønstrene (`geoMapHtml.ts`, `traeRegistreringJs`), så data-URL'er
  og `Image` er afprøvet på begge platforme.
- **Tryk.** `tryk()` bruger de nye kilde- og lag-id'er (`isSourceLoaded`, `getSource`), tager minitegn-lagene med, og
  grå steder taber til synlige, som de dæmpede gør i dag. `stedTryk` og `klyngeTryk` beholder deres protokol.
- **Klynger.** `clusterProperties: { sum: ['+', ['get', 'antal']] }`, og klyngeteksten viser `sum`, som på web.
- **Valgt sted.**
  - Markeringen gøres med `icon-size` lidt større, styret af data (`case` på `noegle`).
  - Navnelaget filtreres på `noegle` som i dag. På samlede segl (`art == 'samlet'`) får navnet en større afstand, så
    det ikke rammer rækken af små tegn.
- **Egen placering** og nøjagtighedscirklen er uændrede.

## Overvejede veje

1. **Kernen + segl i WebView (valgt).** Samme vej som webben, så tal og tegn bliver ens.
2. **Behold `grupperKortSteder` og ret kun tallene.** Fravalgt: så skal to optællinger holdes ens i hånden.
3. **Lag som en ekstra række chips (valg B).** Fravalgt af projektejeren: tager plads fra kortet på små telefoner.

## Bevis

- **Jest for `kort.ts` og `useKortData`:**
  - en dublet tæller én gang;
  - `udenAar` følger kernens definition;
  - lag-filteret virker på både steder og ark;
  - arket bruger rå punkter;
  - `StedRaekke` viser `sted.antal`.
- **Jest for `daaKortHtml`:**
  - de fire lag-id'er og de nye kilde-id'er findes;
  - `styleimagemissing` og `addImage` med `pixelRatio: 2`;
  - minitegn er med i tryk;
  - klynger summerer `antal`.
- **Jest for `KortPiller` og lagarket:**
  - »Lag«-pillen og dens tekst;
  - arket slår lag til og fra;
  - tallene står i arket;
  - forklaringslinjen findes;
  - tom besked, når alle lag er slukket.
- **Opløsning:** at Jest og Metro kan finde `@daa/map-style/tegn` (en understi, som mobilen ikke har importeret før).
- **Typetjek og øvrige suiter:** mobilens `tsc --noEmit`, plus core- og web-testene, hvis kernen røres.
- **Telefontest** hos projektejeren før merge. Mobilen er kun til udvikling, ikke i prod.
