# Kortredaktøren: detaljeret kort, stedsøgning og stor kortflade (#602-opfølgning)

Dato: 2026-12-07 · Størrelse: lille ændring (kort design)

## Hvorfor

Redaktøren (projektejeren) skal placere steder og godser *præcist* — på den rigtige gård, kirke eller
herregård. Kobberstik-stilen fjerner netop bygninger, POI'er, småveje og bydelsnavne (`FJERN` i
`packages/map-style/src/stil.ts:11`), og kortet er kun 360 px højt. Derfor rammer man ikke godt nok.

## Mål

1. **Detaljeret kort** i kortredaktøren: Protomaps' standardflavor `light` (OSM-data) med bygninger,
   POI-navne (kirker, herregårde), alle veje og stednavne. Samme flisekilde som i dag (ingen ny CSP-post for fliser).
2. **Stedsøgning** (herregårde, landsbyer, kirker) i Danmark, Slesvig/Holsten, Mecklenburg og Sydsverige.
3. **Kortet fylder** mest mulig af højre rude.

## Ikke-mål

- Læserkortene (GeoMap, forside, personside) beholder kobberstik — kun redaktøren ændres.
- Mobil (#664) — ikke relevant her: mobilen har ingen kortredaktør endnu; #664 tager det med.
- Luftfoto/satellit.
- Søgning sætter ikke nålen automatisk — redaktøren klikker selv det præcise punkt.

## Anti-mål

- Søgeord eller andet sendes til en tredjepart ud over selve søgeteksten (ingen personoplysninger).
- Forslag-mens-man-skriver mod Nominatim (forbudt i deres brugsregler).

## Tilgange (valgt: A)

- **A. Nominatim (OSM's egen søgning), søg på Enter** — valgt af projektejeren 7/12. Stabil, officiel, gratis;
  regler: højst 1 kald/s, ingen autocomplete, kildeangivelse. Rigeligt for én redaktør.
- B. Photon (komoot), forslag mens man skriver — samme data, men privat drevet på »fair use« uden faste regler.
- (Fravalgt) Søgning i allerede hentede kortfliser — ingen ny tjeneste, men finder kun i det synlige udsnit.

## Design

**Kortstil.** Ny ren funktion `standardKortStil({ kilde, glyphs })` i `@daa/map-style`: `layers('protomaps',
namedFlavor('light'), { lang: 'da' })` uden filtrering; alle `text-font` ensrettes til DAA's egne glyffer
(EB Garamond — ingen ny skriftkilde), `icon-image` fjernes (ingen sprite → ingen ny kilde). `kortValg` får en
valgfri stil-parameter (`'daa' | 'standard'`, standard `'daa'`); `PlaceringsKort` beder om `'standard'`.

**Søgning.** Ny lille datafunktion i web (`web/src/data/stedsoeg.ts`): `GET
https://nominatim.openstreetmap.org/search?format=jsonv2&q=…&countrycodes=dk,de,se&limit=8&accept-language=da`.
Klientside-spærre: højst ét kald pr. sekund; søg kun på Enter/knap. Resultatliste (navn · type · område) under
feltet; klik → `flyTo` til punktet, zoom 16, med en svag ring som markering (ikke nålen). Feltet er forudfyldt med
rækkens navn + sogn/sub. Fejl/ingen resultater vises i klartekst. Kildeangivelse »Søgning: © OpenStreetMap«.

**Layout.** Højre rude bliver en kolonne: øverst en kompakt bjælke (navn/status, søgefelt, koordinatfelt,
præcis/omtrentlig, Gem/Fjern, advarsler); kortet fylder resten af højden (flex: 1, min. ~400 px); historikken
flyttes ind i et sammenklappeligt »Historik«-panel under kortet (lukket som standard).

**Sikkerhed/drift.** `web/vercel.json` CSP: `connect-src` + `https://nominatim.openstreetmap.org`
(test i `web/src/__tests__/vercelHeaders.test.ts`). Linje i `docs/decisions.md` (ny ekstern kilde, kun
redaktør, kun søgetekst sendes). Ingen DB-ændring, ingen anon-flade.

## Overladt til bygheren

Præcis bjælke-opbygning ved smal skærm; typelabels på dansk for de mest almindelige OSM-typer (herregård,
kirke, landsby, by, gård), resten rå; tests (stil-funktion, stedsøg med mocket fetch, CSP, layout-røgtest).
