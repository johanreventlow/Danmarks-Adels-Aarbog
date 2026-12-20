# Livsrejse-kortet: fuldskærm på mobil og startzoom på landsdelsniveau

Dato: 2026-12-20 · Størrelse: lille ændring (kort design) · Gren: `feat/mobil-kort-fuld-skaerm`

## Hvorfor

Kortet »Livsrejse« på mobilens personside er låst (ingen zoom/træk, 160 pt højt) og starter på byniveau
(`MINI_MAX_ZOOM = 10.5`). Har personen kun ét sted, ser man gården og nabolandsbyerne, men ikke hvor i landet det er.
Projektejeren vil have et kort, der føles interaktivt, og som aldrig starter så tæt på, at man mister orienteringen.

## Mål

- Mobil: tryk på minikortet åbner kortet i fuld skærm med knib-zoom, træk og tryk på punkter.
- Web og mobil: minikortet og fuldskærmskortet starter højst på **landsdelsniveau (zoom 7)**. (Først zoom 8; projektejeren bad efter telefontesten 20/12 om lidt mere ud ved ét punkt.)
- Mobil: tryk på et punkt i fuldskærm virker som minikortets tryk i dag (projektejeren 20/12). Web's fuldskærm
  forbliver »ren betragter« (`MapLightbox`, beslutning 2026-07-05) — tilføj ikke punkt-navigation dér.

## Ikke-mål

- Zoom direkte i minikortet (valgt fra: kolliderer med sidens rulning).
- Ny fuldskærm på mobilens godsside (kun personsiden er bestilt).
- Ændring af kortfanen (`KortSkaerm`/`daaKortHtml`, egen konstant) eller web's oversigts- og godslistekort, som stadig
  må tilpasse sig helt ind til zoom 15.
- Rettelse af udgavekonflikter i vielsessteder (to udgaver uenige om samme ægteskab; tilfældet `udgaverUenige`) — eksisterende, #731-slags.

## Anti-mål

- Siden må ikke blive sværere at rulle (minikortet forbliver låst; hele fladen er én trykflade).
- Et punkt-tryk i fuldskærm må ikke efterlade et usynligt, åbent lag over den næste side.

## Fremgangsmåder (valgt: A)

- **A. Lag over siden (RN `Modal`)** — samme mønster som mobilens billed-`Lightbox` og web's `MapLightbox`. Lille,
  personsiden bliver liggende under. Ulempe: tilbage fra en anden person lander på personsiden, ikke i kortet.
  **Valgt af projektejeren 20/12.**
- B. Egen rute `/person/[id]/kort` — gratis tilbage-strygning, men ny navigationsflade og andet mønster end billederne.
- C. Zoom i selve minikortet — fravalgt (rulning).

## Det besluttede

1. **Landsdelsniveau = zoom 7** (først 8, rettet efter telefontest) for alle minikort: `MINI_MAX_ZOOM` i `packages/map-style` går fra 10.5 til 7
   (kommentarerne om »byniveau« i `index.ts` og web `GeoMap.tsx` rettes). Konstanten bruges kun i mobilens
   `geoMapHtml.ts` og web's `GeoMap.tsx`, så den rammer person- og godssidernes minikort på web og mobil — ønsket,
   samme problem ved ét punkt. Projektejeren 20/12: »landsdel, og web skal følge med«.
2. **Fuldskærmskortet åbner også højst på zoom 7** og kan zoomes frit ind derfra. Nyt valgfrit tilpasningsloft
   `tilpasMaxZoom` (loftet for `fitBounds`, ikke for brugerens zoom), så de øvrige explorer-kort beholder 15:
   - mobil: `geoMapHtml(points, mode, noegle, { tilpasMaxZoom })` og samme prop på `GeoMap` (med i `useMemo`-deps);
   - web: prop `tilpasMaxZoom` på `GeoMap`, sat af `MapLightbox`. Web's `ExpandableMiniMap` bruges også på
     godssiden, så web's gods-fuldskærm åbner også på 8 — accepteret (*min beslutning*: samme problem ved ét gods).
3. **Mobilens minikort bliver en trykflade** (ny komponent, fx `LivsrejseKort`): en gennemsigtig `Pressable` lagt
   absolut **oven på** kortet (som web's `ExpandableMiniMap`), ikke `pointerEvents` på WebView'et — det respekteres
   ikke af Android-WebView'et. Minikortet får ingen `onPointPress`, så et tryk kun åbner laget. Et »⤢ Forstør«-mærke
   øverst til højre som web — *min beslutning*: det synlige tegn på, at kortet kan bruges.
4. **Fuldskærmslaget**: `Modal` (fade som `Lightbox`), men **ingen luk-ved-tryk** omkring kortet (iOS sender
   WebView-tryk videre til en omsluttende `Pressable`); laget lukkes kun med ✕ og Androids tilbage-knap
   (`onRequestClose`). En topbjælke over kortet med »Livsrejse« og ✕, lagt under den sikre zone
   (`useSafeAreaInsets`, som `TopBar`); kortet fylder resten, og bunden holder fri af home-indikatoren, så
   forklaringen og kildeangivelsen ikke dækkes. Ingen personnavn i bjælken (*min beslutning*: undgår meget lange navne;
   navnet står på siden under). Explorer-tilstanden giver klynger og +/−; **ingen tal på seglene** (`visTal` false som
   web's fuldskærm — *min beslutning*: på én persons kort er tallet næsten altid 1).
5. **Punkt-tryk i fuldskærm**: samme handler som i dag. Livsrejsens punkter har i praksis altid personens eget id
   (vielser har intet), så »hop til anden person« forekommer ikke med nuværende data; grenen bevares, og skulle den
   ramme, lukkes laget **før** `router.push` (anti-mål 2, dækket af en komponenttest med et syntetisk punkt).
   Begivenheds-`Alert` vises oven på laget (iOS lægger den i eget vindue).
6. **Zoom 8 ændrer to ting, man ser** (reviewet 20/12): skyggerne under usikre steder vises først fra zoom 10
   (`SKYGGE_MIN_ZOOM`), så minikortet viser dem ikke længere, og fuldskærm viser dem, når man zoomer ind; steder
   inden for ca. 5 km samles i en klynge ved åbning (`taetPaaHinanden`), og første tryk zoomer ind. Se åbent spørgsmål.
7. **Testdata**: de otte opdigtede kanttilfælde i `packages/core/src/__tests__/livsrejseKortFixtures.ts`
   (commit 97f592b0) driver testene på web og mobil.

## Overladt til den, der bygger

- Komponentnavn og placering (`mobile/src/components/`), mærkets og topbjælkens udseende inden for appens tokens.
- Testform for Modal-adfærden (jest + RN Testing Library, som de øvrige komponenttests).

## Afklaret med projektejeren

- 20/12: skyggerne må forsvinde fra minikortet ved zoom 7 og først komme frem ved indzoom i fuldskærm;
  `SKYGGE_MIN_ZOOM` forbliver 10 (det hule segl bærer usikkerheden). Designet godkendt samme dag.

## Færdig når

- Mobiltesten `geoMapLivsrejse.test.ts` er grøn (8 tilfælde) og har en grøn fuldskærmsvariant i stedet for `it.todo`.
- Den eksisterende `geoMapHtml.test.ts` (hårdkodet `10.5 : 15`) importerer konstanten i stedet.
- Komponenttest: tryk på trykfladen åbner laget; ✕ og `onRequestClose` lukker; et syntetisk fremmed punkt lukker
  laget før navigation.
- Web: test for at `MapLightbox` sender startloftet, og at minikortet bruger 8.
- Telefon (iPhone, Release-build): de otte virkelige personer fra 20/12 åbnet på mobilen; ét sted viser landsdelen;
  knib/træk virker; tryk på punkt viser begivenheder; ✕ og topbjælke står fri af Dynamic Island. Android er ikke
  testet (kendt rest som #715/#718).
- PR'en har »mobil:«-linje (følger med her). Ingen databaseændring; web-ændringen går i prod ved merge.
