# Kort: usikre punkter får en blød skygge (#627)

Status: godkendt af projektejeren 2026-12-16 (løsning og »ingen skygge på eget groft punkt med eget ID«).
Hører under #652 (kortets spor 4, rest). Ingen databaseændring.

## Hvorfor

Invariant 7: kortet skal *vise* usikkerhed. I dag viser et hult segl kun, at placeringen er omtrentlig, men ikke
hvor omtrentlig. Et gods, der står i sognets punkt, ser lige så præcist ud som en kirke, der står i byens punkt.
Skyggen siger »stedet ligger et sted her omkring«, og dens størrelse siger hvor bredt.

Projektejeren besluttede 4/12: blød bordeaux skygge, ingen ringe, ingen arealer, ingen animation. Det hule segl
bliver, så usikkerheden stadig ses langt ude, hvor skyggen er skjult.

## Mål og ikke-mål

- **Mål:** skygge under usikre punkter i alle tre kort (web `GeoMap` i begge tilstande, mobilens store kort
  `daaKortHtml`, mobilens lille kort `geoMapHtml`). Størrelse i meter, ens på web og mobil (regnet i `@daa/core`).
- **Ikke-mål:** ingen nye data i databasen, ingen ændret popup-/boks-tekst, ingen ændret klyngelogik, ingen skygge på
  grå steder (uden for perioden).
- **Anti-mål:** skyggen må ikke antyde »tæt på« dér, hvor punktet kan være helt forkert; ti godser i samme sognepunkt
  må ikke blive en mørk plet; skyggen må ikke skjule eller tage tryk fra seglene.

## Hvilke punkter får skygge

| Punkt | Skygge | Størrelse efter |
|---|---|---|
| Lånt levende fra overordnet sted (`effektivKoordinat`, ét led) | ja | långiverens type |
| Gods placeret via sognet (`buildGeo`, sted_id) | ja | långiverens type: sognets egen långiver, hvis sognet selv låner, ellers sognets type |
| Eget punkt, `koord_sikkerhed = 'omtrentlig'`, **uden** `wikidata_qid` | ja | stedets egen type (gemt lån fra importen; långiveren er ikke gemt) |
| Eget punkt, omtrentlig, **med** eget `wikidata_qid` (36 i prod) | nej | — punktet er stedets eget; enten rigtigt eller forkert |
| Eget sikkert punkt | nej | — |

Hult segl gælder uændret for alle omtrentlige punkter (også de 36). Skygge ⇒ hult, ikke omvendt.

### Radius (meter)

Én tabel i `@daa/core`, slået op på typen (långiverens eller stedets egen, jf. ovenfor):

| Type | Radius |
|---|---|
| bydel | 1 000 |
| by | 2 000 |
| kirke | 2 000 |
| sogn | 3 000 |
| gods | 3 000 |
| herred | 8 000 |
| alt andet og `null` | 2 000 |

Begrundelse: by/bydel/sogn/herred fra issuet. En kirke uden eget ID står i byens punkt (by-klasse); et gods uden eget
ID står typisk i sognets punkt (sogn-klasse); et gods som långiver (2 i prod) dækker godsets jorder (sogn-klasse).
Prod 2026-12-16: gemte omtrentlige uden ID = gods 40, kirke 25, null 4, bygning 2; långivere = by 14, sogn 13, gods 2.

## Design

### Kerne (`@daa/core`)

- `RawPlace` får `wikidata_qid?: string | null`. Begge apps tilføjer `wikidata_qid` til `place`-selecten
  (`web/src/data/model.ts`, `mobile/src/data/load.ts`). Anon har allerede SELECT på kolonnen (målt) → ingen grant.
- `EffektivKoordinat` og `GeoPoint` får `skyggeM: number | null`. `effektivKoordinat` sætter den efter tabellen
  ovenfor; `buildGeo`'s gods-via-sogn sætter `sted.skyggeM ?? radius(sted.type)`. Gods via godssted arver
  godsstedets `skyggeM` uændret.
- Fletning (`flet` i `kortSteder.ts`): `skyggeM` = største af de flettede. `KortStedSamlet` får `skyggeM` = største
  blandt stedets punkter (`null`, hvis ingen har).
- Ny ren funktion `kortSkygger(steder: KortStedSamlet[])` → `{ noegle, lat, lon, r22 }[]`, én pr. sted med
  `skyggeM`, hvor `r22 = skyggeM / (0.018661 · cos(lat))` (meter pr. pixel ved zoom 22 med 512-px-fliser).
  Kortene kalder den kun med de viste steder (ikke de grå). Ét sted = én koordinat, så én skygge pr. koordinat
  med største radius følger af `samlKortSteder`'s gruppering.

### Kortstil (`@daa/map-style`)

- Ny eksport `skyggeLag(farve: string)` i en lille fil uden tung import (skal kunne indlejres i mobilens HTML som
  JSON): et MapLibre `circle`-lag med
  - `circle-radius: ['interpolate', ['exponential', 2], ['zoom'], 0, 0, 22, ['get', 'r22']]`
  - `circle-color`: bordeaux (`T.bordeaux` / `Colors.bordeaux`), `circle-opacity` ≈ 0.12, `circle-blur` ≈ 0.7
  - `minzoom: 8`, ingen `circle-stroke`.
- Laget hedder `kort-skygger` og læser kilden `kort-skygger` (GeoJSON, `cluster: false`).

### De tre kort

- Kilden `kort-skygger` tilføjes og laget lægges **under** alle segllag (før `kort-graa`, og over grundkortet), så
  segl, tal og minitegn ligger ovenpå. Laget er ikke i nogen kliklisten.
- Data opdateres hver gang de viste steder ændres (lag, periode, linjefilter) — samme sted som `kort-steder` får data.
- Mobilens store kort: protokolbeskeden `steder` får et felt `skygger: { lat, lon, r22 }[]`; WebView'en sætter det
  på kilden. Mobilens lille kort indlejrer skyggerne som konstant ligesom `FEATURES`.

### Forklaring

Når mindst én skygge vises, bliver teksten under kortet: »Hult punkt = omtrentlig placering · skygge = stedet ligger
et sted her omkring«; ellers uændret. Samme regel som i dag for, hvornår forklaringen vises (ikke i minikortet).
Konstanten findes i to kopier (web `GeoMap.tsx`, mobil `geoMapHtml.ts`); begge opdateres.

## Hvad rammer prod

Kun web-koden (Vercel efter merge). Ingen DDL, ingen ny grant; én ekstra kolonne læses af anon, som allerede har
adgang. Mobil er dev-only.

## Overladt til den, der bygger

- Præcis opacity/blur inden for ≈-værdierne efter øjemål i preview og på telefon.
- Om typetabellen eksporteres eller er intern (test skal kunne ramme den via `effektivKoordinat`).
- Testfixtures med opdigtede steder og koordinater (repoet er offentligt).

## Verifikation

- Kerne: enhedstest for de fem rækker i »Hvilke punkter«, gods via sogn (sogn låner selv / sogn har eget punkt),
  fletning (største radius), `kortSkygger` (r22-formel, grå steder udeladt, ét sted = én skygge).
- Web: test at laget og kilden findes under segllagene, og at forklaringsteksten skifter. Mobil: jest på at begge
  HTML-strenge indeholder laget, og at protokolbeskeden bærer `skygger`.
- Øjemål: web-preview og telefon ved zoom 7 (ingen skygge), 9 og 12 (skygge vokser med zoom, fylder samme meter).
- Paritetstesten skal stadig være grøn (samme select i begge apps).
