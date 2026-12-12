# Mobil: tegn og lag på slægtens kort (#688) — design

> Mobilens del af kort spor 4, del 1. Webbens design gælder og gentages ikke her:
> `docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md` (web i PR #689, småfund i PR #703).
> Projektejeren 12/12: lagene vælges i et ark bag én »Lag«-pille (valg A).

## Hvorfor

Web og mobil skal vise samme kort med samme tal. I dag tæller mobilen på sin egen måde: dubletter fra to udgaver
tælles dobbelt, og »uden årstal« tæller rå punkter. Den viser også runde prikker i stedet for segl og har ingen lag.

## Mål

1. **Samme tal som web:** mobilen bruger `samlKortSteder` fra `@daa/core` i stedet for `grupperKortSteder`. Det giver
   antal = personer + godser efter fletning, grå steder, lagtal og `udenAar`.
2. **Samme tegn som web:** segl fra `@daa/map-style/tegn` i mobilens WebView-kort (`daaKortHtml.ts`). Hule segl ved
   usikre punkter, grå steder i egen kilde uden klynger og med tal, små tegn på samlede steder og klynger med sum af
   `antal`. Samme lag-id'er som web: `kort-steder`, `kort-graa`, `kort-klynger` og `kort-minitegn-*`.
3. **Lag:** en pille »Lag« i `KortPiller` åbner et ark med fem kontakter (Fødsel, Vielse, Død, Begravelse, Godser),
   hver med sit tal. Pillen erstatter de to piller »Besiddelser« og »Personer«: Godser er det gamle »Besiddelser«, og
   de fire begivenhedslag er det gamle »Personer«, bare finere. Pillens tekst viser, om lag er slået fra (fx »Lag · 3
   af 5«), og tæller med i `filtreAktive`.

## Ikke-mål

- **Arket ved tryk** (»hvad skete her«, `stedetsIndhold`) bevares. Det viser allerede mere end webbens boks (år,
  ægtefæller og ejerrækker). Det skal kun følge de valgte lag, så et sted ikke viser begivenheder fra et slukket lag.
- Personsidens lille kort (`GeoMap.tsx` / `geoMapHtml`) ændres ikke. Det har allerede ingen tal og intet ark.
- Stedsiden og »Se hele stedet« kommer efter steder-fase 3.
- Linjefiltret ændres ikke. Mobilens `filtrerKortPunkter` beholder en vielse, når en af parterne hører til linjen.
  Det er samme regel som webbens filter via `partnere`.

## Afgørelser

Projektejerens:
- **Lagvælger:** pillen »Lag« åbner et ark (valg A, 12/12).

Mine egne, som kan rettes:
- **Lag i filtrene:** `KortFiltre` får `lag: KortLag[]` (standard: alle fem). `besiddelser` og `personer` udgår og
  afledes, hvor koden bruger dem (søgningens godsliste = `lag` indeholder `gods`). Gemte filtre fra en ældre version
  får standardværdien. Mindst ét lag skal være tændt, ligesom webben forhindrer at slukke det sidste lag (følg
  `LagVaelger`).
- **Søgning og »i nærheden«:** `kortSoeg`, `iNaerheden` og `stederIUdsnit` bruger fortsat en `KortSted`-liste.
  `KortSted` afledes af `KortStedSamlet`, og `daempet` = stedet kommer fra `graa`. Felterne beholdes, så de kaldende
  steder ikke ændres mere end nødvendigt.
- **»Uden årstal (N)« i periodearket:** arket viser tallet for en periode, før den vælges. `antalUdenAar(valg)`
  bliver derfor `samlKortSteder(punkter før periode, { lag, periode: valg }).udenAar`.
- **Segl i WebView:** SVG-strengene indlejres i HTML'en og registreres med `map.addImage(id, billede,
  { pixelRatio: 2 })`, når billederne er indlæst, før lagene tilføjes. Samme mønster som `web/src/components/kortSeglBilleder.ts`.
  Ingen CSP i WebView, så data-URL'er er tilladt.
- **Tryk:** `tryk()` i HTML'en tager `kort-steder`, `kort-graa`, `kort-klynger` og minitegn-lagene med, og grå
  steder taber til synlige, som de dæmpede gør i dag. `klyngeTryk` og `stedTryk` beholder deres protokol.
- **Valgt sted:** markeringen (større radius og navn) virker i dag på cirkler. Med segl bliver det `icon-size` lidt
  større plus samme navnelag, filtreret på `noegle`.
- **Egen placering** og nøjagtighedscirklen er uændrede.

## Overvejede veje

1. **Kernen + segl i WebView (valgt).** Det er samme vej som webben og giver samme tal og tegn.
2. **Beholde `grupperKortSteder` og kun rette tallene.** Fravalgt: to optællinger skal holdes ens med hånden.
3. **Lag som en ekstra række chips (valg B).** Fravalgt af projektejeren: tager plads fra kortet på små telefoner.

## Bevis

- Jest: kort.ts/useKortData med kernens tal: dublet tæller én gang, `udenAar` pr. person, og lag-filter på steder
  og ark.
- Jest: `daaKortHtml` indeholder de fire lag-id'er, `addImage` med `pixelRatio: 2` og tryk på minitegn.
- Jest: KortPiller viser »Lag«, arket slår lag til og fra, og det sidste lag kan ikke slukkes.
- Mobilens `tsc --noEmit`, plus core-testene og web-testene, hvis kernen røres.
- Telefontest hos projektejeren før merge (mobilen er kun til udvikling, ikke i prod).
