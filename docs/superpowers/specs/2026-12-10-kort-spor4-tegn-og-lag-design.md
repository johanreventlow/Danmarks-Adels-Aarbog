# Kort spor 4, del 1: tegn og lag på Slægtens kort (web)

Dato: 2026-12-10 · Issue: #652 (del af) · Overordnet design: `docs/superpowers/specs/2026-12-02-kortvisning-design.md`
(»Spor 4 — Slægtens kort som indgang«).

## Hensigt

Kortet skal kunne *læses*: man skal se, **hvad** der skete hvor (fødsel, vielse, død, begravelse, godser), og kunne
slå de slags til og fra. Det er kortdesignets formål A — slægtens geografiske udbredelse over tid — nu med indhold i
punkterne. Periodevælgeren (vindue, dæmpede punkter uden årstal) og begivenhedernes årstal er allerede bygget
(commits 69aaf020, a19ce24b); denne del lægger tegn, lag og samling pr. sted ovenpå.

I dag er alle punkter ens bordeaux cirkler, og et klik åbner det øverste punkts person eller gods. Webben samler kun
punkter, der ligger tæt (MapLibre-klynger), ikke pr. sted.

## Mål

1. **Tegn (valgt: »B · Segl«, projektejeren 10/12):** fyldte bordeaux segl med hvidt tegn.
   - ✱ fødsel/dåb · ⚭ vielse · † død · † over en lille gravhøj for begravelse/bisættelse (kortdesignets »†+grav«).
   - Gods = bordeaux prik med guldvimpel (som i kortdesignet).
   - Et sted med **flere slags** begivenheder: et større segl med guldkant og **tallet** i midten, og små tegn for de
     slags, der er sket der, ovenover.
   - Et sted med **én slags**: det tegn + et lille tal, når tallet er over 1 (fx † med »3«).
   - **Usikre** steder: hult segl — papirfyld, bordeaux kant og bordeaux tegn. Et sted tegnes kun fyldt, når *alle*
     dets punkter er sikre; er blot ét omtrentligt/lånt (`GeoPoint.omtrentlig`), er stedet hult (invariant 7: hellere
     vise usikkerhed for meget end skjule den). *(Min afgørelse.)*
   - **Uden årstal** i et valgt vindue: gråt segl, halv gennemsigtighed (se mål 3 om blandede steder).
   - **Tallet = antal personer + godser** på stedet (projektejeren 10/12), ikke antal begivenheder: én person, der er
     født, død og begravet ved samme kirke, tæller 1. En vielse tæller begge (synlige) parter. Det svarer til linjerne
     i boksen ved klik (mål 6) og til mobilens nuværende tal.
2. **Lagvælger:** chips i samme stil som linjechipsene, ved periodevælgeren — »✱ Fødsel 34 · ⚭ Vielse 12 · † Død 41 ·
   ⚰ Begravelse 9 · Godser 22« (tegnet + navn + antal). Hver kan slås til og fra; alle er til som standard. Chipsenes
   antal er **begivenheder** pr. slags (godser: antal godser) i det valgte tidsvindue og den valgte linje, efter
   dubletfjernelse (mål 4); punkter uden årstal tæller ikke med (som kortdesignet). Dåb tæller under fødsel, bisættelse
   under begravelse. Lagene styrer, hvem der tæller på et sted: slås »Død« fra, tæller en person kun på stedet, hvis
   vedkommende har en anden synlig begivenhed dér.
3. **Ét tegn pr. sted med tal.** Begivenheder og godser med samme koordinat (stedsnøgle) samles til ét tegn.
   - **Blandede steder** (nogle punkter i vinduet, andre uden årstal): ét tegn. Tallet tæller kun personer/godser med
     punkter i vinduet; stedet er kun gråt, hvis *ingen* punkter ligger i vinduet (som mobilens `grupperKortSteder`).
     Lagene skjuler også de grå. *(Min afgørelse.)*
   - **Klynger** ved udzoom viser **summen** af stedernes tal (MapLibre `clusterProperties`) i et bordeaux segl med
     guldkant, uden små tegn og altid fyldt (usikkerheden vises på stedet). En person med punkter to steder tæller med
     på begge — acceptabelt i overblikket (projektejeren informeret 10/12). *(Min afgørelse om udseendet.)*
4. **Fejlen med to udgaver (#652):** samme kanoniske person med samme slags begivenhed på samme koordinat fra to
   udgaver giver i dag to punkter, så tal og klynger tæller én for meget. Dubletnøglen er (**lag**, deltager,
   stedsnøgle): fødsel og dåb for samme person på samme sted er én; begravelse og bisættelse ligeså. For vielser er
   deltageren **parret** (sorterede kanoniske partner-id'er), ikke `unionId` — to udgaver kan have hver sin
   familierække for samme par. Forskellige koordinater for samme person og lag bevares (udgaverne kan være uenige, og
   det skal kunne ses). *(Min afgørelse.)*
5. **Minikortene** (personside og godsside via `ExpandableMiniMap`/`MapLightbox`) får tegnene gratis, fordi de bruger
   samme `GeoMap`. Alle lag er til, ingen chips; den faste forklaring af hule punkter er uændret. *(Min afgørelse.)*
6. **Klik på et sted (valg A, projektejeren 10/12):** en lille boks ved stedet med stedets navn og en liste — én linje
   pr. person (tegnene for vedkommendes begivenheder dér + navn + år) og pr. gods — hvor hver linje fører til personen
   eller godset. Et sted med kun én person eller ét gods må gerne åbne direkte som i dag. Boksen er en let udgave af
   mobilens »hvad skete her«-ark og får senere linket »Se hele stedet«, når stedsiden kommer. Klik på en klynge zoomer
   ind som i dag.

## Ikke-mål

- **Stedside** `/sted/<id>` — efter stedoprydningens fase 3 (dubletsteder ville give halve sider).
- **Slægtsfilter** — efter trin 7b.
- **Blød skygge om usikre punkter** (#627) — selvstændig, kan komme bagefter.
- **Mobilen** — følger i et eget issue (projektejeren 10/12). Denne del lægger dog den delte logik og tegnene, så
  mobilen kan genbruge dem.
- Afspilning af perioden.
- Ingen DB-ændring, ingen ny RPC, ingen nye anon-grants.

## Anti-mål

- **Tal, der lyver:** et tal må ikke tælle personer/begivenheder, som brugeren ikke må se (invariant 8: samme port som
  `buildGeo`), og ikke tælle samme begivenhed to gange (fejlen i mål 4).
- **Skjult usikkerhed** (invariant 7): et samlet sted med en blanding af sikre og usikre punkter må ikke se sikkert
  ud.
- **Klik der forsvinder:** et samlet sted må ikke gøre det umuligt at nå de personer/godser, der lå bag de gamle
  enkeltpunkter.
- Ingen filtre i URL'en (robots, CLAUDE.md); de er komponenttilstand.

## Begrænsninger

- Invarianter 7 og 8 (ovenfor). Ingen ændring af `buildGeo`'s synlighedsport.
- **CSP:** ingen nye eksterne kilder (tegnene genereres lokalt; `addImage` med data fra canvas/SVG).
- **Bundt:** `maplibre-gl` og `@daa/map-style` ligger bag lazy-grænsen i `lazyMaps.tsx`; tegnkoden skal også.
- **e2e** kører lokalt før merge (CLAUDE.md); kortfliser mockes.
- PR'en skal have en »mobil:«-linje: »følger i issue #…« (opret issuet).

## Tilgange

1. **Tegn som billeder + samling i kernen (valgt, projektejeren 10/12).** Hvert segl tegnes i `@daa/map-style` og lægges
   ind med `map.addImage`; et symbollag vælger billede efter stedets art. Samling pr. sted, tal og lagtal beregnes i
   `@daa/core` (bygget på mobilens `grupperKortSteder`), så web og mobil tæller ens og logikken kan testes uden kort.
   Klynger bliver i MapLibre med sum.
2. **Tegn som skrifttegn** i en cirkel (symbol `text-field`). Fravalgt: EB Garamond har næsten intet i området for ⚭
   (`9728-9983.pbf` er 2,6 KB), så det kræver en ny glyphbygning (`glyphs-v2`), og tegnene centreres dårligt.
3. **HTML-markører.** Fravalgt: mister MapLibre-klynger, langsomt med hundredvis af steder, og mobilens WebView-kort
   skulle bygge det hele om.

## Sådan (afgjort)

### Kerne (`packages/core`)

- Ny ren funktion, fx `samlKortSteder(points, { lag, periode })` i `geoSelectors.ts` (eller egen fil), der tager de
  linjefiltrerede `GeoPoint`s (linjefiltret sker før, som i dag) og:
  - fjerner dubletter efter mål 4;
  - grupperer pr. **stedsnøgle** = koordinat afrundet til 5 decimaler (mobilens `stedsnoegle`, flyttes til kernen);
  - returnerer pr. sted: koordinat, navn, de lag der er sket dér, **antal personer + godser** (mål 1), `omtrentlig`
    ('alle' | 'nogle' | 'ingen'), `daempet` og de underliggende `GeoPoint`s (til boksen i mål 6);
  - returnerer også **lagtallene** (begivenheder pr. lag, mål 2), så chips og kort kommer fra samme beregning.
- Personerne på et sted tælles ud fra punkternes deltagere: `personId`, og for vielser parrets partner-id'er. `GeoPoint`
  får derfor et felt med vielsens (synlige, kanoniske) partner-id'er, sat i `buildGeo`, så kernen ikke behøver
  modellen, og synlighedsporten forbliver `buildGeo` alene. *(Min afgørelse.)*
- `GeoKind` → lag: fødsel+dåb → `foedsel`; vielse; død; begravelse+bisættelse → `begravelse`; estate → `gods`.
- Mobilens `grupperKortSteder` flyttes ikke i denne runde (mobilen følger i eget issue), men kernefunktionen skal kunne
  erstatte den: samme stedsnøgle og samme tal.

### Kortpakke (`packages/map-style`)

- Seglene som funktioner, der returnerer billeddata (fx SVG-strenge + størrelse), så både web (`addImage` via
  `Image`/canvas) og senere mobilens WebView kan registrere dem. Varianter: fuld, hul (usikker), grå (dæmpet), samlet
  (guldkant). Tegnenes farver fra `@daa/theme` (`bordeaux`, `gold`, `goldInk`, papir).

### Web (`web/src/components`)

- `GeoMap.tsx` tager samlede steder (eller samler selv via kernen) og tegner:
  - symbollag med `icon-image` efter stedets art (ét lag eller flere slags) og variant;
  - tal som tekstlag (cifre findes i EB Garamond);
  - klynger med `clusterProperties` (sum af stedernes antal) og samme seglstil;
  - grå segl for dæmpede steder (i samme kilde som de øvrige, jf. mål 3).
- **Boksen (mål 6)** skal bruge personernes navne, som `GeoPoint` ikke har; dem har forælderen (`OverviewMapView`,
  personsiden) via modellen. `GeoMap`'s klik-API ændres derfor fra ét punkt til ét sted (stedets punkter), og boksens
  indhold leveres af forælderen. Klik på en linje navigerer som i dag (`onPickPerson`/`onPickEstate`). Den nuværende
  hover-popup (`kortPopupTekst`) tilpasses steder.
- `OverviewMapView.tsx` får lagvælgeren (komponenttilstand) ved `PeriodeVaelger`.
- Den faste forklaring under kortet (»Hult punkt = omtrentlig placering«) bevares; tegnforklaringen er chipsene selv.

## Overladt til byggeren

- Præcise størrelser, pixelRatio og hvordan SVG rasteriseres til `addImage` (asynkron indlæsning før lagene tilføjes).
- Om samlingen kaldes i `OverviewMapView` eller inde i `GeoMap` (minikortene skal også have den).
- Gravhøjens form under †.
- Hvilket tegn der vises, når et sted kun har godser + én slags begivenhed (guldsegl med de små tegn er udgangspunktet).
- Om boksen er en MapLibre-popup med React-indhold eller et overlejret element; hvor stort features-indholdet må være
  (hundredvis af steder: send helst kun stedsnøglen i feature-egenskaberne og slå punkterne op i forælderen).
- Hvordan `EstatesView` og `MapLightbox` (uden modelnavne i dag) får navne til boksen, eller om de beholder direkte klik.

## Afgjort efter reviewet (10/12)

- Klik: valg A (projektejeren). Tallet: personer + godser (projektejeren, efter anbefaling). Resten markeret
  *(Min afgørelse)* ovenfor — projektejeren kan rette dem ved godkendelsen.

## Følger

- Mobil-issue: tegn, lag, boks og samme tal på mobilens kort (`daaKortHtml.ts`, `grupperKortSteder` → kernen).
- #652 opdateres, så tjeklisten viser, hvad denne del dækker.
