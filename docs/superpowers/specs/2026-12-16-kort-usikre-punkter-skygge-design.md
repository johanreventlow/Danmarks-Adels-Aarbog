# Kort: usikre punkter får en blød skygge (#627)

Status: godkendt af projektejeren 2026-12-16 (løsning og »ingen skygge på eget groft punkt med eget ID«).
Hører under #652 (kortets spor 4, rest). Ingen databaseændring.

## Hvorfor

Invariant 7: kortet skal *vise* usikkerhed. I dag viser et hult segl kun, at placeringen er omtrentlig, men ikke
hvor omtrentlig. Et gods, der står i sognets punkt, ser lige så præcist ud som en kirke, der står i byens punkt.
Skyggen siger »et sted i området«, og dens størrelse siger hvor bredt.

**Ændret 16/12 efter preview (projektejeren):** »født i København« så ud som født på Rådhuspladsen. Den usikkerhed,
projektejeren især vil vise, er »byen, men vi ved ikke hvor«. Derfor får **områder** (bydel, by, sogn, herred, amt)
altid en skygge efter typen, også med sikkert punkt og eget Wikidata-ID. Godser findes næsten altid inden for få
hundrede meter og får ingen skygge med sikkert punkt; sogne er en mellemting. Skyggen betyder dermed to ting: punktet
er usikkert, eller stedet er et område. Det hule segl er det eneste, der viser, at selve punktet er tvivlsomt.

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
| Eget punkt på et **område** (type bydel/by/sogn/herred/amt), uanset sikkerhed, QID og kilde (går forud for rækkerne nedenfor) | ja | stedets egen type |
| Lånt levende fra overordnet sted (`effektivKoordinat`, ét led) | ja | långiverens type |
| Gods placeret via sognet (`buildGeo`, sted_id) | ja | långiverens type: sognets egen långiver, hvis sognet selv låner, ellers sognets type |
| Eget punkt, `koord_sikkerhed = 'omtrentlig'`, **uden** `wikidata_qid`, `koord_kilde = 'redaktoer'` | ja | fast 300 m (redaktøren kender stedet, fx gaden; PE 16/12 efter preview) |
| Eget punkt, `koord_sikkerhed = 'omtrentlig'`, **uden** `wikidata_qid`, anden kilde | ja | stedets egen type (gemt lån fra importen; långiveren er ikke gemt) |
| Eget punkt, omtrentlig, **med** eget `wikidata_qid` (36 i prod) | nej | — punktet er stedets eget; enten rigtigt eller forkert |
| Eget sikkert punkt, ikke område (gods, kirke, bygning, gade, `null`) | nej | — |

Hult segl gælder uændret for alle omtrentlige punkter (også de 36).

**Ændret 17/12 (projektejeren): områder får hult segl.** Bydel, by, sogn, herred og amt tegnes hule, også med sikkert
punkt, så seglet alene viser, at det præcise sted er ukendt (`EffektivKoordinat.omtrentlig` = `koord_sikkerhed =
'omtrentlig'` eller `erOmraade(type)`). Følger: popup/boks siger »omtrentlig placering« ved fx København; mobilens
»Vis vej« spørger »Placeringen er omtrentlig. Vis vej alligevel?«. Begge accepteret som sande for »et sted i byen«.
Gods, kirke, bygning og steder uden type med sikkert punkt forbliver fulde.

**Klynger og slør (projektejeren 17/12):** klyngerne kom for tæt på (de sluttede ved zoom 14, kvartersniveau). Nu
slutter de ved `KLYNGE_MAX_ZOOM` = 12 (11, 8, 10 og 11/30 px prøvet; ved 8 lå København oven i hinanden) med `KLYNGE_RADIUS_PX` = 30 (før 50, så 35) på alle tre kort, og sløret vises fra `SKYGGE_MIN_ZOOM` = 13 (alle i
`@daa/map-style`), så sløret aldrig står alene tilbage, når seglet er rykket ind i en klynge. Langt ude bærer det
hule segl usikkerheden alene. Web-minikortet (højst zoom 10.5) viser ingen slør. Mobilens store kort bruger
`KLYNGE_MAX_ZOOM + 1` som klyngernes sidste udfoldning; `KLYNGE_LOFT_ZOOM` (15) er kun indflyvningen til et valgt
sted og er uændret.

**Endelige værdier (projektejeren 18.–19/12, afprøvet med midlertidige skydere på preview):** `KLYNGE_MAX_ZOOM` = 11,
`KLYNGE_RADIUS_PX` = 30, `SKYGGE_MIN_ZOOM` = 10 (ét trin *før* klyngerne opløses: ved zoom 10–11 kan et svagt slør
stå under en klynge, valgt efter øjemål). Sløret vokser jævnt fra 80 px ved zoom 13 til 120 px ved zoom 17
(`SKYGGE_PX_Z13`/`SKYGGE_PX_Z17`), `circle-blur` 0.8, `circle-opacity` 0.25. Skyderne (`web/src/components/SloerProeve.tsx`)
er fjernet, men ligger i git-historikken og kan hentes frem med en revert. Brugerindstillinger: #733.

Kendt og accepteret (16/12):
- Under zoom 8 er skyggen skjult, og en sikker by har fuldt segl; ved landszoom ses »et sted i byen« derfor ikke.
- Én radius pr. type: København og en landsby får begge 2 km, Berlin/Hamburg er for små. Radius pr. sted: #723.
- Sogn (3 km) er større end by (2 km). I prod ligger kun 1 begivenhed direkte på et sogn; sogneskyggen ses næsten
  kun på godser via sognet (18), hvor 3 km passer.
- Steder uden type får ingen områdeskygge; de ~5 byer blandt dem rettes i data (type `by`), ikke i koden.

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
| amt | 8 000 |
| alt andet og `null` | 2 000 |

Kendt og accepteret: låner et sted fra en långiver, der selv er groft placeret (fx et gods uden eget ID), lægges
usikkerhederne ikke sammen; skyggen følger långiverens type alene.

Begrundelse: by/bydel/sogn/herred fra issuet. En kirke uden eget ID står i byens punkt (by-klasse); et gods uden eget
ID står typisk i sognets punkt (sogn-klasse); et gods som långiver (2 i prod) dækker godsets jorder (sogn-klasse).
Prod 2026-12-16: gemte omtrentlige uden ID = gods 40, kirke 25, null 4, bygning 2; långivere = by 14, sogn 13, gods 2.

## Design

### Kerne (`@daa/core`)

- `RawPlace` får `wikidata_qid?: string | null`. Begge apps tilføjer `wikidata_qid` til `place`-selecten
  (`web/src/data/model.ts`, `mobile/src/data/load.ts`) og opdaterer konstanten `STED` i paritetstesten
  (`packages/core/src/__tests__/paritet.test.ts`), som har selecten skrevet ind. Anon har allerede SELECT på
  kolonnen (målt) → ingen grant.
- `EffektivKoordinat` får `skyggeM: number | null` (påkrævet; bygges kun i `effektivKoordinat` og `buildGeo`).
  `GeoPoint` får `skyggeM?: number | null` (valgfri, som `partnere`, så de ~20 testfiler med GeoPoint-literaler ikke
  skal røres; manglende = ingen skygge). `buildGeo`'s `mkPoint` tilføjer `skyggeM` til sin `Omit`-liste og kopierer
  `pl.skyggeM`. `effektivKoordinat` sætter den efter tabellen ovenfor; gods-via-sogn sætter
  `sted.skyggeM ?? radius(sted.type)`. Gods via godssted arver godsstedets `skyggeM` uændret.
- Fletning (`flet` i `kortSteder.ts`): `skyggeM` = største af de flettede. `KortStedSamlet` får `skyggeM` = største
  blandt stedets punkter (`null`, hvis ingen har).
- Ny ren funktion `kortSkygger(steder: { lat: number; lon: number; skyggeM?: number | null }[])` →
  `{ lat, lon, r22 }[]`, én pr. element med `skyggeM`, hvor `r22 = skyggeM / (0.018661 · cos(lat))` (meter pr.
  pixel ved zoom 22 med 512-px-fliser). Strukturel type, så både web (`KortStedSamlet`) og mobilens `KortSted` kan
  bruge den. Kalderen giver kun de viste steder (ikke de grå). Ét sted = én koordinat, så én skygge pr. koordinat
  med største radius følger af `samlKortSteder`'s gruppering.

### Kortstil (`@daa/map-style`)

**Ændret 17/12 (projektejeren): fast slør på skærmen, ikke meter.** Sløret siger kun »her er vi usikre«, ikke hvor
bredt. Radius 36 px (seglet er 26 px; 30 før), `circle-blur` 1, `circle-opacity` 0.45 (0.35 før; begge PE 17/12), ingen `minzoom` og ingen udtoning:
samme slør ved alle zoomniveauer, så byens usikkerhed også ses langt ude og helt inde. Det krymper ikke ved indzoom
(det ville se mere præcist ud tæt på). Typens radius (tabellen ovenfor) bestemmer nu kun *hvem* der får slør; `r22`
er fjernet (8af72127). Størrelse, tydelighed og blødhed er siden justeret (se »Endelige værdier« ovenfor).
Afløser punkterne herunder om radius, opacity og minzoom.

- Ny eksport `skyggeLag(farve: string)` fra pakkens hovedindgang (`@daa/map-style`, `src/index.ts` eller en ny fil
  re-eksporteret derfra; web og mobil importerer allerede fra den). Ren JSON-værdi, så mobilen kan indlejre den i
  HTML'en. Et MapLibre `circle`-lag med
  - `circle-radius: ['interpolate', ['exponential', 2], ['zoom'], 0, 0, 22, ['get', 'r22']]`
  - `circle-color`: bordeaux (`T.bordeaux` / `Colors.bordeaux`), `circle-blur` 0.5 (efter preview), ingen `circle-stroke`
  - `circle-opacity`: 0.25 (efter preview) til zoom 12, toner lineært ud til 0 ved zoom 15 (en skygge på 3 km fylder ellers hele
    skærmen fra zoom ~14)
  - `minzoom: 8`.
- Laget hedder `kort-skygger` og læser kilden `kort-skygger` (GeoJSON, `cluster: false`).

### De tre kort

- Kilden `kort-skygger` tilføjes, og laget lægges **under** alle segllag og ikke i nogen kliklisten:
  - web `GeoMap.tsx`: første lag i `tilfoejLag` (før `kort-graa`);
  - mobilens lille kort `geoMapHtml.ts`: første lag i `map.on('load')` (før `kort-klynger`/`kort-steder`);
  - mobilens store kort `daaKortHtml.ts`: før `noejagtighed` (brugerens egen nøjagtighedscirkel ligger ovenpå).
- Data opdateres hver gang de viste steder ændres (lag, periode, linjefilter) — samme sted som `kort-steder` får data.
  Web: `kortSkygger(samling.steder)`. Mobilens lille kort: indlejret konstant ligesom `FEATURES`.
- Mobilens store kort: `KortSted` (`mobile/src/data/kort.ts`) får `skyggeM: number | null` fra `s.skyggeM`, `null`
  for grå steder. `DaaKort.tsx` regner `kortSkygger(steder.filter((s) => !s.daempet))` og sender dem i
  protokolbeskeden `steder` som nyt felt `skygger: { lat, lon, r22 }[]` (`daaKortProtokol.ts`); WebView'en sætter
  det på kilden.
- **Klynger (min beslutning):** skyggen tegnes også, når stedets segl er gemt i en klynge (op til zoom 14). Den viser
  så stadig, at der ligger usikre steder i området. Vurderes ved øjemålet; ser det forvirrende ud, skjules skyggen
  for klyngede steder i en opfølger.

### Forklaring

Når mindst ét **vist** sted (ikke gråt) har `skyggeM`, bliver teksten under kortet: »Hult punkt = omtrentlig
placering · skygge = et sted i området«; ellers uændret. Uafhængigt af zoom (også under zoom 8,
hvor skyggen er skjult). Forklaringen vises, når mindst ét sted er omtrentligt **eller** har skygge (ikke i
minikortet). Mobilens lagark viser altid skyggeteksten.
Teksten findes tre steder: web `GeoMap.tsx` (`KORT_FORKLARING`), mobil `geoMapHtml.ts` (`KORT_FORKLARING`) og
mobilens store kort, hvor den er bagt ind i `daaKortHtml.ts`. Det store kort får et nyt protokolfelt
`skyggeForklaring: boolean` ved siden af `forklaring`, og WebView'en skifter teksten i DOM'en.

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
  HTML-strenge indeholder laget, at protokolbeskeden bærer `skygger` og `skyggeForklaring`, og at `kortSteder`
  giver grå steder `skyggeM: null`.
- Øjemål: web-preview og telefon ved zoom 7 (ingen skygge), 9, 12 (skygge vokser med zoom, fylder samme meter) og
  14-15 (toner ud). Se også web-minikortet (160 px højt, zoom ≤ 10.5), nabosteder med overlappende skygger og
  skygger under klynger.
- Paritetstesten grøn efter opdateret `STED`.
