# Mobilkortet som opdagelsesværktøj — design

Dato: 2026-12-05. Status: udkast til projektejerens godkendelse.
Afgjort af projektejeren er markeret **(PE)**; designerens egne valg er markeret **(D)** og kan rettes.
Bygger på `docs/superpowers/specs/2026-12-04-mobil-navigation-design.md` (fanen Kort = »her hvor jeg står«) og
`docs/design/2026-12-05-mobil-navigation-overdragelse.md` (fase 6), samt kortdesignet
`docs/superpowers/specs/2026-12-02-kortvisning-design.md` (stil, tegn, spor 4).

## Hvorfor

Fanen Kort skal kunne bruges, hvor man står: foran et gods, i en landsbykirke, på en tur. Man åbner kortet og ser,
hvem i Aarbogen der hører til stedet, og hvad der skete her — og kan blive vist vej til andre steder i nærheden.
Det er opdagelse, ikke navigation **(PE)**.

I dag (telefontest 5/12) viser kortet hele Europa, kender ikke ens placering, zoomer uheldigt, og et tryk på et punkt
springer direkte til én person eller ét gods — står flere ting på samme sted, får man kun fat i det ene. Filteret
ligger over kortet og skubber det ned.

## Mål

1. **Kortet fylder hele skærmen** over fanebjælken; alt andet ligger ovenpå **(PE)**.
2. **Et ark nedefra, der altid er der** (Apple Maps' model, PE), i tre højder: lille, halv, hel. Arket har samme
   udseende og opførsel som Slægterne-arket.
3. **Tryk på et sted** viser stedet i arket med **alle** personer og godser, der hører til det **(PE)**.
4. **»I nærheden«:** uden valgt sted viser arket de nærmeste steder med afstand og retning (»2,4 km nordvest«) **(PE)**.
5. **»Min placering«** som svævende knap; din placering bliver på telefonen **(PE)**.
6. **»Vis vej«** overfører stedet til Apple Maps eller Google Maps **(PE)**.
7. **Søgning** på person, sted eller gods, fx »Conrad Reventlow« → hans steder på kortet og som liste i arket **(PE)**.
8. **Piller** i en vandret række, der kan scrolles: linje, besiddelser, steder knyttet til personer; senere slægt **(PE)**.
9. **Bedre start:** Danmark eller din placering, aldrig hele Europa; rolige, hurtige zoom-overgange **(PE, telefontest)**.

## Ikke-mål

- Rutevejledning, ankomsttid, trafik og 3D — det klarer Apple Maps og Google Maps **(PE)**.
- Glas-effekt (slørede paneler): papir med blød skygge, som designsystemet **(D)**.
- Billede-nåle, lydguide, karrusel der styrer kortet — måske senere **(D)**.
- Periodevælger og det fulde tegnsæt fra kortdesignets spor 4 (✱ ⚭ †, gods med guldvimpel). De bygges i spor 4 for
  web og mobil sammen; denne leverance bruger et forenklet sæt (se »Tegn«) **(D)**.
- Ændringer af databasen. Alt bygger på data, appen allerede henter.

## Anti-mål (en fiasko, selv om det virker)

- Din placering sendes til vores database eller gemmes. Den bruges kun på telefonen **(D, invariant 8-ånden)**.
- Appen beder om placering, før brugeren har bedt om noget, der kræver den **(D)**.
- Et omtrentligt punkt (placeret ved sognet) præsenteres som en præcis adresse — særligt i »Vis vej« **(D, invariant 7)**.
- Levende personer dukker op i arket for medlemmer, der ikke må se dem. Arket viser kun det, kortet allerede viser
  (samme port som `buildGeo`) **(D)**.
- Kortet bliver rodet: kun kurerede punkter, ingen kommercielle steder **(PE, via inspiration)**.

## Tilgange

| | Tilgang | Vurdering |
|---|---|---|
| **A** | Kortet bliver i den nuværende WebView (MapLibre GL JS, DAA-stil); ark, søgning, piller og knapper er appens egne og ligger ovenpå; kort og app taler sammen begge veje via `postMessage` | **Valgt (PE).** Genbruger stil, Protomaps-løsningen (`KORT_ORIGIN`) og klynger; arket deler kode med Slægterne-arket |
| B | MapLibre Native | Glattere og indbygget »du er her«, men Protomaps-nøglens domæneliste kan ikke opfyldes uden selvhostede fliser (#397 C12); større ombygning. Kan vælges senere (se »Grænsefladen«) |
| C | Alt inde i WebView'en, også arket | Fravalgt: arket bliver fremmed for resten af appen og dårligere for skærmlæsere |

**Skift til MapLibre Native senere (PE spurgte):** muligt. Stilen i `packages/map-style` er en almindelig
MapLibre-stil og kan læses natively; træmønstret (i dag tegnet med `addImage` i JavaScript) skal da være en PNG, og
evt. kartouche/kompas tegnes som app-elementer. Forudsætningen er selvhostede fliser.

## Design

### Skærmen

```
┌──────────────────────────────┐
│ ☰                       ◎    │  ← menu · min placering (svæver)
│        (kortet, fuld skærm)  │
│     ●        ③               │  ← punkt · klynge med tal
│          ◉ du er her         │
│ ╭──────────────────────────╮ │
│ │ ── (træk)                │ │
│ │ 🔍 Søg person, sted, gods│ │
│ │ [Linje▾][Besiddelser]…→  │ │  ← piller, vandret scroll
│ │ I NÆRHEDEN               │ │
│ │ Pederstrup   2,4 km NV   │ │
│ ╰──────────────────────────╯ │
│  🏰    🛡    🌳    🗺    🔍  │
└──────────────────────────────┘
```

- **Topbjælken** smelter sammen med kortet: ☰ og »Min placering« som svævende runde knapper med papirbaggrund og blød
  skygge (designsystemets `surface-raised` + skygge) **(D)**. Bogmærke-knappen udgår på denne skærm (den findes i
  menuen) **(D)**. Kortet går helt op under statuslinjen.
- **Arket** ligger over fanebjælken. Højder **(D)**: lille ≈ søgefelt + piller + første linje (ca. 150 pt),
  halv ≈ 50 % af skærmen, hel ≈ fuld højde minus statuslinje. Arket kan aldrig lukkes helt (Apple-modellen) **(PE)**.
- **Kortet får plads til arket:** når arket er på halv højde, flyttes kortets midte op, så det valgte sted ikke skjules
  (MapLibres `padding`) **(D)**.

### Arkets tilstande

1. **Udgangspunkt (intet valgt):** søgefelt, piller og »I nærheden«.
   - Med placering: de nærmeste steder (fx 10) sorteret efter afstand, hver med navn, type, afstand og retning og
     antal personer. Tryk → stedet vælges, kortet flyver dertil.
   - Uden placering: én linje »Vis steder nær mig« (beder om tilladelse ved tryk), og under den steder i det udsnit,
     kortet viser **(D)**.
2. **Et sted er valgt:** arket glider op til halv højde og viser stedet (se »Stedets indhold«). En ×/»Tilbage« fører
   til udgangspunktet. Det valgte punkt bliver større og får navnet skrevet på kortet **(PE)**.
3. **Søgning:** når søgefeltet får fokus, går arket til hel højde med forslag (personer, steder, godser). Valg af en
   person → kortet viser **kun personens steder**, zoomer ud til dem, og arket viser dem som liste
   (»Conrad Reventlow · 4 steder«); tryk på en linje → stedet vælges. En tydelig »× Ryd søgning« fører tilbage
   **(PE/D)**.

### Stedets indhold (godkendt 5/12, PE)

```
LILLE   Pederstrup                    ☆
        Gods · Lolland · 2,4 km NV
        7 personer · ejet af slægten 1780–1920
        [Vis vej]
HALV    EJERE
          Christian Ditlev Reventlow   1784–1827
        BEGIVENHEDER HER
          ✱ født   Conrad Reventlow       1785
          † død    …                      1827
        ◌ Omtrentlig placering (ved sognet)
HEL     Hele listen · »Åbn godset« · Andre steder inden for 10 km
```

- **Ejere før begivenheder** på et gods — de forklarer, hvorfor slægten var der **(PE)**. Ejerrækken bygges som på
  besiddelsessiden (`aux.ownersByEstate` → `byggEjerraekke`), samme rækkefølge og samme regel om ejere, læseren ikke
  må se.
- **Begivenheder her:** alle kortpunkter på stedet (fødsel, dåb, vielse, død, begravelse, bisættelse) med person og år,
  sorteret efter år; uden år sidst **(D)**.
- **Andre steder end godser** (sogn, by, kirke) har samme ark uden ejersektion **(PE)**.
- **Hvad er »samme sted«:** punkter med **samme koordinat** samles til ét kortpunkt og ét ark — også når et gods og et
  sogns begivenheder deler koordinat, fordi godset er placeret ved sognet. Arket viser da gods og sted som hver sin
  gruppe **(D)**. Godsets navn er overskrift, hvis der kun er ét gods; ellers stednavnet.
- **Omtrentlig:** står der et omtrentligt punkt (`omtrentlig` / `laantFra`), siges det i arket med stednavnet, koordinaten
  er lånt fra (invariant 7).
- **Tryk på en person** → personsiden; **»Åbn godset«** → `/besiddelse/<id>`.
- **☆ (gem sted)** er vist i skitsen, men **bygges ikke nu** — appen har kun bogmærker for personer. Kommer evt. med
  egen beslutning **(D)**.
- **Andre steder inden for 10 km** (hel højde): fra samme afstandsberegning som »I nærheden« **(D)**.

### »Vis vej« (PE)

- Et tryk åbner et lille valg: **Apple Maps** / **Google Maps** (på Android kun Google Maps). Appen åbner kortappen med
  stedets koordinat som mål; den sender intet andet **(D)**.
  - Apple: `https://maps.apple.com/?daddr=<lat>,<lon>`; Google: `comgooglemaps://?daddr=<lat>,<lon>` hvis appen findes,
    ellers `https://www.google.com/maps/dir/?api=1&destination=<lat>,<lon>` (byggeren verificerer formaterne).
- **Omtrentligt punkt:** valget viser først »Placeringen er omtrentlig — ved [sogn]. Vis vej alligevel?« **(D)**.

### Placering (PE: bliver på telefonen)

- Ny pakke `expo-location`. Appen beder om tilladelse **»Mens appen er i brug«**, først når brugeren trykker på
  »Min placering« eller »Vis steder nær mig« **(D)**. Teksten i tilladelsesdialogen (iOS `NSLocationWhenInUseUsageDescription`):
  »Bruges til at vise steder fra Aarbogen nær dig. Din placering forlader ikke telefonen.«
- Afstand og retning regnes på telefonen (storcirkelafstand + 8 kompasretninger: N, NØ, Ø, SØ, S, SV, V, NV) **(D)**.
- Placeringen vises som en blå/bordeaux prik med nøjagtighedscirkel i kortet (sendes ind via grænsefladen) **(D)**.
- Afvist tilladelse: knappen forklarer, hvordan det slås til i Indstillinger; resten af kortet virker **(D)**.

### Start og zoom (telefontest)

- **Første visning:** har appen tilladelse, og er man i Danmark → kortet centreres på en, zoom ≈ 11. Ellers Danmark
  (fast udsnit), **aldrig** `fitBounds` over alle punkter (det gav Europa) **(D)**.
- **Overgange:** `flyTo`/`easeTo` på ca. 0,5–0,8 s; ingen overgang længere end 1 s **(D)**. Tryk på en klynge zoomer
  til klyngens udfoldning (som i dag), men højst til zoom 14.
- Kortet husker sit udsnit, mens appen er åben (ikke mellem opstarter) **(D)**.

### Piller (PE: vandret scroll)

Rækkefølge **(D)**: `Linje ▾` · `Besiddelser` · `Personer` · (senere) `Slægt ▾`.

- **Linje ▾** åbner en liste over slægtens linjer (som dagens linjefilter); valgt linje står i pillen
  (»Christian-linjen ×«). Personpunkter filtreres efter linje; godser vises fortsat (som i dag, `includeNonPerson`) **(D)**.
- **Besiddelser** / **Personer:** to slå-til/fra-piller; begge til som standard. Begge fra er ikke muligt — den sidste
  kan ikke slås fra **(D)**.
- **Slægt ▾** kommer med fase 4 (#622), når der er mere end én slægt i appen.
- Filtre er tilstand i skærmen, ikke i adressen (CLAUDE.md: ingen crawlbare URL-rum; mobilen har dog ingen robotter —
  holdt ens med web) **(D)**.
- Søgning og piller virker sammen: søg »Conrad« med linjefilter = kun Conrads punkter i den linje.

### Tegn (forenklet til spor 4)

- **Gods:** bordeaux, udfyldt. **Sted med begivenheder:** blæk (mørk), udfyldt. **Omtrentlig:** hul ring i samme farve
  (som i dag). **Flere ting på samme sted:** tal i tegnet. **Valgt:** 1,3× større + navnet på kortet **(D)**.
- Klynger som i dag (bordeaux med tal).

### Skovens træer vokser med zoom (PE, 5/12)

Telefontest: træerne i skoven bliver mindre og »rykker væk«, når man zoomer ind. Årsag: `fill-pattern` tegnes i fast
skærmstørrelse (16 pt) og nulstilles ved hvert helt zoomtrin. Løsning **(D)**: mønstret findes i tre størrelser, og
laget `skov_traer` vælger efter zoom (`['step', ['zoom'], 'traer', 11, 'traer-mellem', 13, 'traer-stor']`):
z8–10 som i dag; z11–12 større; z13+ store og lidt mere spredte. Ændringen ligger i `packages/map-style`
(`moenster.ts`, `stil.ts`) og registreringen af billederne i web (`web/src/components/traeMoenster.ts`) og mobil
(`geoMapHtml.ts`) — **slår derfor også igennem på web** og prøves på en Vercel-preview og i e2e lokalt. Kommer med i PR 1.

### Slægtens kort

`/slaegt/<slug>/besiddelser?visning=kort` bruger i dag samme komponent som fanen. Det fortsætter: samme kort og ark,
men låst til slægten og uden »I nærheden« som udgangspunkt (viser i stedet slægtens punkter med linjepille) **(D)**.
Periodevælgeren fra spor 4 lægges senere her.

### Grænsefladen mellem app og kort (krav for at kunne skifte til native)

Ark, søgning, piller, placering og afstand bygges **uden kendskab til WebView'en**. De taler med kortet gennem én
komponent med en lille, fast grænseflade **(D)**:

```ts
<DaaKort
  punkter={GeoPoint[]}          // allerede filtreret af appen
  valgt={stedsnøgle | null}     // fremhæves + navn
  minPlacering={{lat, lon, noejagtighed} | null}
  bundPadding={number}          // arkets højde, så kortets midte flyttes op
  ref → { flyvTil(lat, lon, zoom?), visUdsnit(punkter) }
  onStedTryk={(stedsnøgle) => …}
  onUdsnitAendret={(bbox) => …} // til »steder i udsnittet«
/>
```

- WebView-udgaven sender **ændringer** ind med `postMessage` — kortet genindlæses aldrig ved filter, søgning eller valg
  (i dag bages punkterne ind ved opstart) **(D)**.
- **Stedsnøgle** = afrundet koordinat (fx 5 decimaler); gruppering sker i appen (ren funktion i `mobile/src/data/`,
  testet), ikke i kortet **(D)**.

### Data

Ingen nye databasekald. Kilder: `geo.points` (`buildGeo`), `aux.ownersByEstate`, modellens personer. Alt er hentet i
forvejen. Afhænger ikke af #622 — undtagen pillen »Slægt« **(D)**.

## Begrænsninger

- Expo SDK 56, React Native-versionerne i `mobile/package.json` (reanimated 4.3, gesture-handler 2.31).
- **Arket:** prøv `@gorhom/bottom-sheet`, hvis det er kompatibelt med reanimated 4.3; ellers eget ark på
  gesture-handler + reanimated. Slægterne-arket flyttes til samme løsning, hvis det er billigt; ellers følger det i en
  senere PR **(D)**.
- Nye pakker: `expo-location` (+ evt. bottom-sheet). Ingen andre.
- Mobilen er dev-only; telefontest via Release-build (`~/.private/daa/telefon-build.sh`).
- Kun tokens fra `mobile/src/theme/tokens.ts`; ingen tekst under 11 px.
- CSP og Protomaps-nøgle er uændrede (WebView'ens `KORT_ORIGIN`).

## Rækkefølge (to PR'er, D)

1. **Fuld skærm og ark:** `DaaKort`-grænsefladen + `postMessage` ind, arket i tre højder, tryk på sted (gruppering),
   stedets indhold, »I nærheden«, »Min placering«, »Vis vej«, start/zoom, forenklede tegn, træer der vokser med zoom (rører web via `packages/map-style` — mobil-linje, preview og lokal e2e). Baggrundsrettelsen
   (`fix/mobil-faner-baggrund`, 606e8742) lægges ind.
2. **Søgning og piller:** søgning (person/sted/gods), linjepille, Besiddelser/Personer, samspil med søgning.

Hver PR: telefontest, Opus-slutkontrol, `[MERGE IKKE – afventer telefontest]` indtil testen.

## Til byggeren

- Arkets præcise højder, skygger og animationskurver inden for designsystemet.
- Hvordan WebView'ens tryk-mål gøres store nok på telefon (min. 44 pt).
- URL-formater for Apple Maps/Google Maps verificeres på enhed.
- Antal i »I nærheden« og grænsen »inden for 10 km« kan justeres efter data (387 steder har koordinat i prod 5/12).

## Åbne punkter til projektejeren

Ingen kendte — alle (PE)-punkter er afgjort i samtalen 5/12.
