# Livsrejse-kortet: fuldskærm på mobil og startzoom på landsdelsniveau

Dato: 2026-12-20 · Størrelse: lille ændring (kort design) · Gren: `feat/mobil-kort-fuld-skaerm`

## Hvorfor

Kortet »Livsrejse« på mobilens personside er låst (ingen zoom/træk, 160 pt højt) og starter på byniveau
(`MINI_MAX_ZOOM = 10.5`). Har personen kun ét sted, ser man gården og nabolandsbyerne, men ikke hvor i landet det er.
Projektejeren vil have et kort, der føles interaktivt, og som aldrig starter så tæt på, at man mister orienteringen.

## Mål

- Mobil: tryk på minikortet åbner kortet i fuld skærm med knib-zoom, træk og tryk på punkter.
- Web og mobil: minikortet og fuldskærmskortet starter højst på **landsdelsniveau (zoom 8)**.
- Tryk på et punkt i fuldskærm virker som minikortets tryk i dag: viser stedets begivenheder eller hopper til en
  anden person (projektejeren 20/12).

## Ikke-mål

- Zoom direkte i minikortet (valgt fra: kolliderer med sidens rulning).
- Fuldskærm på godssiderne (kun personsiden er bestilt).
- Ændring af kortfanen (`KortSkaerm`/`daaKortHtml`) eller web's oversigts- og godskort, som stadig må tilpasse sig
  helt ind til zoom 15.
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

1. **Landsdelsniveau = zoom 8** for alle minikort: `MINI_MAX_ZOOM` i `packages/map-style` går fra 10.5 til 8.
   Rammer også godssidernes minikort på web og mobil (samme konstant) — ønsket, samme problem ved ét punkt.
   Projektejeren 20/12: »landsdel, og web skal følge med«.
2. **Fuldskærmskortet starter også højst på zoom 8**, men kan zoomes frit ind derfra. Kræver et nyt, valgfrit
   startloft, så explorer-kortene i øvrigt (oversigt, godsliste) beholder 15:
   - mobil: `geoMapHtml(points, mode, noegle, { startMaxZoom })` og samme prop på `GeoMap`;
   - web: prop `startMaxZoom` på `GeoMap`, sat af `MapLightbox` (web's fuldskærm skal følge med).
3. **Mobilens minikort bliver en trykflade** (ny komponent, fx `LivsrejseKort`): hele minikortet er én `Pressable`
   (WebView'et får `pointerEvents="none"`), med et lille »⤢ Forstør«-mærke øverst til højre som web — *min beslutning*:
   det er det synlige tegn på, at kortet kan bruges.
4. **Fuldskærmslaget**: `Modal` (fuld skærm, fade som `Lightbox`), `GeoMap mode="explorer"` med startloft 8,
   ✕-knap øverst til højre, Androids tilbage-knap lukker (`onRequestClose`). Klynger, +/−-knapper og forklaringen
   af hule punkter følger med explorer-tilstanden.
5. **Punkt-tryk i fuldskærm**: samme handler som i dag. Hop til en anden person lukker laget **før**
   `router.push` (anti-mål 2); begivenheds-`Alert` vises oven på laget.
6. **Testdata**: de otte opdigtede kanttilfælde i `packages/core/src/__tests__/livsrejseKortFixtures.ts`
   (commit 97f592b0) driver testene på web og mobil.

## Overladt til den, der bygger

- Komponentnavn og placering (`mobile/src/components/`), mærkets præcise udseende inden for appens tokens.
- Om fuldskærmslaget viser personens navn som overskrift (gør det det, skal 87-tegns-navnet ombrydes, ikke klippes).
- Testform for Modal-adfærden (jest + RN Testing Library, som de øvrige komponenttests).

## Færdig når

- Mobiltesten `geoMapLivsrejse.test.ts` er grøn (8 tilfælde) og har en grøn fuldskærmsvariant i stedet for `it.todo`.
- Web: test for at `MapLightbox` sender startloftet, og at minikortet bruger 8.
- Telefon (iPhone, Release-build): de otte virkelige personer fra 20/12 åbnet på mobilen; ét sted viser landsdelen;
  knib/træk virker; tryk på punkt viser begivenheder; tryk på anden persons punkt lukker laget og åbner personen.
- PR'en har »mobil:«-linje (følger med her). Ingen databaseændring; web-ændringen går i prod ved merge.
