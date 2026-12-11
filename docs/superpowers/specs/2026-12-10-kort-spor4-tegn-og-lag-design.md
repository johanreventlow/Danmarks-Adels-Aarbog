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
   - **Uden årstal** i et valgt vindue: gråt segl, halv gennemsigtighed; et gråt sted med et omtrentligt/lånt punkt er
     gråt **og hult** (som i dag, `GeoMap.tsx:74-77`). Se mål 3.
   - **Tallet = antal personer + godser** på stedet (projektejeren 10/12), ikke antal begivenheder: én person, der er
     født, død og begravet ved samme kirke, tæller 1. En vielse tæller begge (synlige) parter. Det svarer til linjerne
     i boksen ved klik (mål 6). Kernen fastlægger reglen; mobilens tal (som i dag også tæller punkter uden for vinduet
     og godser på rå `estateId`) ændres til den i mobil-issuet.
2. **Lagvælger:** chips i samme stil som linjechipsene, ved periodevælgeren — fx »✱ Fødsel 34 · ⚭ Vielse 12 · † Død 41
   · [†+grav] Begravelse 9 · [gods] Godser 22«, hvor tegnet er **samme billede som på kortet** (chipsene er
   tegnforklaringen). Hver kan slås til og fra; alle er til som standard. Chipsenes antal er **begivenheder** pr. slags
   (godser: antal godser) i den valgte linje, efter dubletfjernelse (mål 4). **Uden vindue** tæller alt; **med vindue**
   tæller kun punkter i vinduet (punkter uden årstal tæller ikke, som kortdesignet). Dåb tæller under fødsel,
   bisættelse under begravelse. Lagene styrer, hvem der tæller på et sted: slås »Død« fra, tæller en person kun på
   stedet, hvis vedkommende har en anden synlig begivenhed dér. Lagene skjuler også grå steder.
   - **Linjefiltret** skal også virke på vielser: en vielse beholdes, når mindst én partner hører til linjen (i dag
     slipper alle vielser igennem, `geoSelectors.ts:61-70` med `includeNonPerson`). Godser vises fortsat uanset linje
     (uændret; godspunktet kender ikke ejerne). *(Min afgørelse.)*
   - Sidens overskrift (»N steder kortlagt«) tæller **steder** efter samlingen, ikke punkter.
3. **Ét tegn pr. sted med tal.** Begivenheder og godser med samme koordinat (stedsnøgle) samles til ét tegn.
   - **Grå steder i egen kilde:** et sted med mindst ét punkt i vinduet er et almindeligt sted; tallet tæller kun
     personer/godser med punkter i vinduet. Et sted uden et eneste punkt i vinduet er **gråt** og ligger — som i dag —
     i en **separat kilde uden klynger**; dets tal er antal personer/godser uden årstal. Så kommer grå steder aldrig ind
     i klyngernes sum, og en klynge viser aldrig »0«.
   - **Klynger** ved udzoom (kun almindelige steder) viser **summen** af stedernes tal (MapLibre `clusterProperties`
     med `['+', …]`) i et bordeaux segl med guldkant, uden små tegn og fyldt. En person med punkter to steder tæller
     med på begge — acceptabelt i overblikket (projektejeren informeret 10/12). *(Min afgørelse om udseendet;
     klyngen gøres ikke hul ved usikre medlemmer — ved udzoom ville næsten alle klynger blive hule, fordi godser ofte
     låner sognets punkt; usikkerheden vises på stedet, så snart man zoomer ind.)*
   - **Navn** på et samlet sted: mobilens regel — ét gods → godsets navn, ellers det hyppigste stednavn; de øvrige
     navne vises som »også: …« i boksen (`mobile/src/data/kort.ts` `opsummer`/`stedetsIndhold`). Et godspunkts `navn`
     er godsets navn, ikke stedets.
   - **Synlighed:** stedlagene sættes med `icon-allow-overlap`, `text-allow-overlap` og `icon-ignore-placement`, så
     segl og tal ikke forsvinder bag grundkortets navne eller hinanden (symbollag har kollision, cirkellag havde ikke).
4. **Fejlen med to udgaver (#652):** samme kanoniske person med samme slags begivenhed på samme koordinat fra to
   udgaver giver i dag to punkter, så tal og klynger tæller én for meget. Dubletnøglen er (**lag**, deltager,
   stedsnøgle): fødsel og dåb for samme person på samme sted er én; begravelse og bisættelse ligeså. For vielser er
   deltageren **parret** (sorterede kanoniske partner-id'er), ikke `unionId` — to udgaver kan have hver sin
   familierække for samme par. Forskellige koordinater for samme person og lag bevares (udgaverne kan være uenige, og
   det skal kunne ses). **Fletning** af dubletter: `aar` = foreningen af begges spænd, `aarUfuldstaendig` = OR,
   `omtrentlig` = OR (invariant 7), `year` = første ikke-null, og alle `placeId`/stednavne bevares til boksen.
   *(Min afgørelse.)*
5. **Minikortene** (personside og godsside via `ExpandableMiniMap`) og `MapLightbox` får tegnene, fordi de bruger samme
   `GeoMap`. Alle lag er til, ingen chips, **ingen boks** (minikortet er statisk og lightboxen er bevidst en ren
   betragter, `MapLightbox.tsx:5-6`) og **intet tal** i seglet (på én persons kort ville en vielse vise »2«, fordi
   partneren tæller med — det forvirrer mere, end det oplyser). Den faste forklaring af hule punkter er uændret.
   *(Min afgørelse.)*
6. **Klik på et sted (valg A, projektejeren 10/12) — kun på Slægtens kort:** en lille boks ved stedet med stedets navn
   (+ »også: …«) og en liste — én linje pr. person (tegnene for vedkommendes begivenheder dér + navn + år) og pr. gods —
   hvor hver linje fører til personen eller godset. **Året** tages fra `aar` (`year` er null for dåb, begravelse og
   bisættelse, `buildGeo.ts:142`). Et sted med kun én person eller ét gods må gerne åbne direkte som i dag. Boksen er en
   let udgave af mobilens »hvad skete her«-ark og får senere linket »Se hele stedet«, når stedsiden kommer. Klik på en
   klynge zoomer ind som i dag. `EstatesView`'s kort beholder sit direkte klik (ét gods pr. punkt).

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
- **Bundt:** `maplibre-gl` og `@daa/map-style` ligger bag lazy-grænsen i `lazyMaps.tsx`. Chipsene (i
  `OverviewMapView`, som importeres straks i `Folgesvend.tsx:43`) skal vise seglene, men må ikke trække
  `@protomaps/basemaps` ind i startbundtet: seglene får derfor en **egen indgang** i kortpakken (fx
  `@daa/map-style/tegn`, uden basemaps-afhængighed), og pakken markeres `sideEffects: false`.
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
  linjefiltrerede `GeoPoint`s og:
  - fjerner og fletter dubletter efter mål 4;
  - grupperer pr. **stedsnøgle** = koordinat afrundet til 5 decimaler (mobilens `stedsnoegle`, flyttes til kernen);
  - returnerer **almindelige** og **grå** steder hver for sig (mål 3), pr. sted: koordinat, navn + øvrige navne, de lag
    der er sket dér, **antal personer + godser** (mål 1), `omtrentlig` ('alle' | 'nogle' | 'ingen') og de
    underliggende `GeoPoint`s (til boksen i mål 6);
  - returnerer også **lagtallene** (begivenheder pr. lag, mål 2), så chips og kort kommer fra samme beregning.
- Personerne på et sted tælles ud fra punkternes deltagere: `personId`, og for vielser parrets partner-id'er. `GeoPoint`
  får derfor et felt med vielsens (synlige, kanoniske) partner-id'er, sat i `buildGeo`, så kernen ikke behøver
  modellen, og synlighedsporten forbliver `buildGeo` alene. Samme felt bruges af linjefiltret for vielser (mål 2).
  *(Min afgørelse.)*
- `GeoKind` → lag: fødsel+dåb → `foedsel`; vielse; død; begravelse+bisættelse → `begravelse`; estate → `gods`.
- Mobilens `grupperKortSteder` flyttes ikke i denne runde (mobilen følger i eget issue), men kernefunktionen skal kunne
  erstatte den: samme stedsnøgle; mobilens tal rettes til kernens regel i mobil-issuet.

### Kortpakke (`packages/map-style`)

- Seglene som funktioner i egen indgang (`@daa/map-style/tegn`, se Begrænsninger), der returnerer billeddata (fx
  SVG-strenge + størrelse), så både web (`addImage` via data-URL — CSP tillader `img-src data: blob:`,
  `web/vercel.json:15`) og senere mobilens WebView kan registrere dem. Tegnenes farver fra `@daa/theme`.
- **Et lille, fast billedsæt** — ikke ét billede pr. kombination af lag: ét segl pr. lag (5) × varianterne fuld, hul,
  grå, grå+hul, plus det samlede segl med guldkant (fuld, hul, grå, grå+hul). De **små tegn** over et samlet sted
  tegnes som separate symbollag med en fast plads pr. lag (filter på en egenskab pr. lag), ikke som færdige
  kombinationsbilleder. *(Min afgørelse.)*

### Web (`web/src/components`)

- `GeoMap.tsx` tager samlede steder (eller samler selv via kernen) og tegner:
  - symbollag med `icon-image` efter stedets art (ét lag eller flere slags) og variant;
  - tal som tekstlag (cifre findes i EB Garamond);
  - klynger med `clusterProperties` (sum af stedernes antal) og samme seglstil;
  - grå segl for grå steder i den separate, uklyngede kilde (som `daempede` i dag, jf. mål 3);
  - kollisionsflag på stedlagene (mål 3).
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

## Afgjort efter reviewet (10/12)

- Klik: valg A (projektejeren). Tallet: personer + godser (projektejeren, efter anbefaling). Resten markeret
  *(Min afgørelse)* ovenfor — projektejeren kan rette dem ved godkendelsen.
- Uafhængigt designreview (Opus, 10/12), 12 fund, indarbejdet: grå steder i egen uklynget kilde (ingen »0«-klynger);
  ingen påstand om ens tal med mobilen i dag; linjefilter for vielser; fletning af dubletter; lagtal uden vindue;
  kollisionsflag; fast billedsæt + grå+hul; egen indgang til seglene (startbundtet); navneregel ved delt koordinat;
  overskriften tæller steder; år fra `aar`; ingen boks/tal i minikort og lightbox. Afvist: hule klynger ved usikre
  medlemmer (begrundet i mål 3).

## Følger

- Mobil-issue: tegn, lag, boks og samme tal på mobilens kort (`daaKortHtml.ts`, `grupperKortSteder` → kernen).
- #652 opdateres, så tjeklisten viser, hvad denne del dækker.
