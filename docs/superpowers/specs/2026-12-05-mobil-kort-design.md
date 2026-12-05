# Mobilkortet som opdagelsesværktøj — design

Dato: 2026-12-05. Status: **GODKENDT** af projektejeren 5/12 (udkast 2, efter Opus-review).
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
ligger over kortet og skubber det ned. Skovens træer bliver mindre, når man zoomer ind.

## Mål

1. **Kortet fylder hele skærmen** over fanebjælken; alt andet ligger ovenpå **(PE)**.
2. **Et ark nedefra, der altid er der** (Apple Maps' model, PE), i tre højder: lille, halv, hel.
3. **Tryk på et sted** viser stedet i arket med **alle** personer og godser, der hører til det **(PE)**.
4. **»I nærheden«:** uden valgt sted viser arket de nærmeste steder med afstand og retning (»2,4 km nordvest«) **(PE)**.
5. **»Min placering«** som svævende knap **(PE)**.
6. **»Vis vej«** overfører stedet til Apple Maps eller Google Maps **(PE)**.
7. **Søgning** på person, sted eller gods, fx »Conrad Reventlow« → hans steder på kortet og som liste i arket **(PE)**.
8. **Piller** i en vandret række, der kan scrolles: linje, besiddelser, steder knyttet til personer; senere slægt **(PE)**.
9. **Bedre start:** Danmark eller din placering, aldrig hele Europa; rolige, hurtige zoom-overgange **(PE, telefontest)**.
10. **Træerne i skoven bliver ikke for små**, når man zoomer ind **(PE)**.

## Ikke-mål

- Rutevejledning, ankomsttid, trafik og 3D — det klarer Apple Maps og Google Maps **(PE)**.
- Glas-effekt (slørede paneler): papir med blød skygge, som designsystemet **(D)**.
- Billede-nåle, lydguide, karrusel der styrer kortet, »gem sted« — måske senere **(D)**.
- Det fulde tegnsæt fra kortdesignets spor 4 (✱ ⚭ †, gods med guldvimpel). Det bygges i spor 4 for web og mobil
  sammen; denne leverance bruger et forenklet sæt **(D)**.
- Periodefilteret i PR 1-2: det kommer som PR 3 sammen med spor 4 (se »Periodefilter«) **(PE 5/12)**.
- Ændringer af databasen.
- Minikortene (personside, besiddelse, besiddelseslisten) er uændrede: de bruger fortsat `GeoMap` som i dag **(D)**.

## Anti-mål (en fiasko, selv om det virker)

- **Kortet viser andre personer end resten af appen.** Kortet, arket, »I nærheden« og søgningen viser præcis de
  personer, brugeren må se i appen — samme port som `buildGeo` (RLS-filtrerede personer). Må brugeren se levende
  (redaktører i dag, senere medlemmer med samtykke), vises de også på kortet; ellers ikke. Ingen særregel for kortet
  **(PE 5/12)**. Se »Identitetsskift« for, hvordan det sikres, når man logger ind eller ud med kortet åbent.
- Din placering gemmes eller sendes til Aarbogens database **(D)**.
- Appen beder om placering, før brugeren har bedt om noget, der kræver den **(D)**.
- Et omtrentligt punkt præsenteres som en præcis adresse — særligt i »Vis vej« **(D, invariant 7)**.
- Bogens bevidst modstridende ejerperioder slås sammen til én påstået periode **(D, invariant 7)**.
- Kortet bliver rodet: kun kurerede punkter **(PE, via inspiration)**.

## Tilgange

| | Tilgang | Vurdering |
|---|---|---|
| **A** | Kortet bliver i den nuværende WebView (MapLibre GL JS, DAA-stil); ark, søgning, piller og knapper er appens egne og ligger ovenpå; kort og app taler sammen begge veje via `postMessage` | **Valgt (PE).** Genbruger stil, Protomaps-løsningen (`KORT_ORIGIN`) og klynger |
| B | MapLibre Native | Glattere og indbygget »du er her«, men Protomaps-nøglens domæneliste kan ikke opfyldes uden selvhostede fliser (#397 C12); kræver dev client; større ombygning. Kan vælges senere (se »Grænsefladen«) |
| C | Alt inde i WebView'en, også arket | Fravalgt: arket bliver fremmed for resten af appen og dårligere for skærmlæsere |

**Skift til MapLibre Native senere (PE spurgte):** muligt. Stilen i `packages/map-style` er en almindelig
MapLibre-stil og kan læses natively (også `fill-pattern` med zoom); træmønstrene skal da være PNG'er, og evt.
kartouche/kompas tegnes som app-elementer. Forudsætninger: selvhostede fliser og en dev client.

## Design

### Skærmen

```
┌──────────────────────────────┐
│ ☰                     🔖 ◎   │  ← menu · bogmærker · min placering (svæver)
│        (kortet, fuld skærm)  │
│     ●        ③               │  ← punkt · klynge med tal
│          ◉ du er her         │
│ ╭──────────────────────────╮ │
│ │ ── (træk eller tryk)     │ │
│ │ 🔍 Søg person, sted, gods│ │
│ │ [Linje▾][Besiddelser]…→  │ │  ← piller, vandret scroll
│ │ I NÆRHEDEN               │ │
│ │ Pederstrup   2,4 km NV   │ │
│ ╰──────────────────────────╯ │
│  🏰    🛡    🌳    🗺    🔍  │
└──────────────────────────────┘
```

- **Topbjælken** smelter sammen med kortet: ☰ til venstre; bogmærker og »Min placering« til højre, som svævende
  runde knapper med papirbaggrund og blød skygge (`surface-raised`). Bogmærket bliver, jf. overdragelsens
  topbjælke på alle faner **(D, respekterer PE 5/12)**. Kortet går helt op under statuslinjen.
- **Arket** ligger over fanebjælken. Højder **(D)**: lille ≈ søgefelt + piller + første linje (ca. 150 pt),
  halv ≈ 50 % af skærmen, hel ≈ fuld højde minus statuslinje. Arket kan aldrig lukkes helt **(PE)**.
- **Kortet giver plads til arket:** når arket lægger sig fast på en højde, flyttes kortets midte op (MapLibres
  `padding`), så det valgte sted ikke skjules **(D)**.
- **Arket ligner Slægterne-arket** (papir, håndtag, typografi), men er en anden slags ark: altid til stede, tre højder,
  ingen mørk baggrund. Slægterne-arket (`Modal`) forbliver uændret **(D)**.

### Betjening uden gestus (overdragelsens krav)

- Tryk på håndtaget skifter højde (lille → halv → hel → lille); håndtaget har `accessibilityActions` for »større« og
  »mindre« og læser den aktuelle højde op **(D)**.
- Androids tilbage-knap: rydder først søgning, derefter valgt sted, derefter folder arket til lille; først derefter
  normal tilbage **(D)**. ←-knappen øverst (slægtens kort) går altid direkte tilbage, som på iPhone; søgning og valgt
  sted ryddes med deres egne × (projektejeren 5/12).
- Træk i arket må ikke panorere kortet og omvendt: arkets træk gælder kun håndtag og arkets egen flade **(D)**.

### Arkets tilstande

1. **Udgangspunkt (intet valgt):** søgefelt, piller og »I nærheden«.
   - **Med placering:** steder inden for **50 km**, sorteret efter afstand, højst 20; hver med navn, slags, afstand
     og retning og antal personer. Ingen inden for 50 km: »Ingen steder fra Aarbogen inden for 50 km« og knappen
     »Vis Danmark« **(D)**.
   - **Uden placering:** linjen »Vis steder nær mig« (beder om tilladelse ved tryk) og under den »Steder i
     udsnittet«: de steder, kortet viser lige nu, flest personer først, højst 20; »Zoom ind for at se flere«, hvis der er
     flere **(D)**.
2. **Et sted er valgt:** arket glider op til halv højde og viser stedet (»Stedets indhold«). × fører til udgangspunktet.
   Det valgte punkt bliver større og får navnet skrevet på kortet **(PE)**.
3. **Søgning:** når søgefeltet får fokus, går arket til hel højde med forslag (personer, steder, godser). Kilden er
   samme personliste som resten af appen **(D)**.
   - **Person valgt** → kortet viser kun personens steder (`geo.byPerson`, inkl. vielser), zoomer ud til dem, og arket
     viser dem som liste (»Conrad Reventlow · 4 steder«). Godser, personen ejede, tæller med som steder, når de har et
     punkt (fra `aux.ownersByEstate`) **(D)**. Tryk på en linje → stedet vælges.
   - **Person uden steder:** »Aarbogen har ingen kortlagte steder for [navn]« + link til personsiden **(D)**.
   - **Gods eller sted valgt** → kortet flyver dertil, og stedet vælges. **Gods uden punkt:** »[gods] er ikke placeret
     på kortet endnu« + link til godssiden **(D)**.
   - **Ingen resultater:** »Intet i Aarbogen hedder sådan« **(D)**.
   - »× Ryd søgning« fører tilbage.

### Stedets indhold (godkendt 5/12, PE; justeret efter data)

```
LILLE   Pederstrup                    
        Gods · 2,4 km NV
        7 personer · 4 ejere i Aarbogen
        [Vis vej]
HALV    EJERE
          Christian Ditlev Reventlow   1784–1827
        BEGIVENHEDER HER
          ✱ født   Conrad Reventlow       1785
          † død    …                      1827
          ⚭ vielse  … og …
        ◌ Omtrentlig placering (ved sognet)
HEL     Hele listen · »Åbn godset« · Andre steder inden for 10 km
```

- **Ejere før begivenheder** på et gods **(PE)**. Ejerrækken bygges som på besiddelsessiden
  (`aux.ownersByEstate` → `byggEjerraekke`), samme rækkefølge, samme regel om ejere, læseren ikke må se, og bogens
  perioder ordret. Overskriftslinjen siger antal ejere (`ejerTekst`, »N ejere i Aarbogen«) — **ikke** én samlet
  periode, fordi perioderne bevidst kan modsige hinanden (invariant 7) **(D; afløser skitsens »ejet af slægten
  1780–1920«)**.
- **Ingen landsdel** i overskriften (»Lolland«): den findes ikke i kortpunkterne og ville kræve et nyt databasekald.
  Kan komme, når stederne gemmes med overordnet sted **(D; afløser skitsens »Gods · Lolland«)**.
- **Begivenheder her:** alle kortpunkter på stedet med person og år. Kun fødsel og død har år i data i dag; dåb,
  begravelse, bisættelse og vielse vises uden år. Sortering: efter begivenhedens år, ellers personens fødselsår, ellers
  sidst — men **kun kendte år vises** **(D)**.
- **Vielse:** nævn kun partnere, brugeren kan se (`model.byId`); en usynlig partner udelades uden pladsholder.
  »N personer« tæller kun synlige personer **(D)**.
- **Lange lister** (prod 5/12: 130 begivenheder i København, 75 i Kiel): grupperet pr. person (»Conrad Reventlow · født,
  død«) og vist med en virtualiseret liste; halv højde viser de første, hel højde resten **(D)**.
- **Andre steder end godser** (sogn, by, kirke) har samme ark uden ejersektion **(PE)**.
- **Tryk på en person** → personsiden; **»Åbn godset«** → `/besiddelse/<id>`.
- **Andre steder inden for 10 km** (hel højde) **(D)**.
- Arket erstatter på mobil stedsiden `/sted/<id>`, som navigationsdesignet §8 nævner; `/sted/<id>` forbliver en
  web-side i spor 4 **(D)**.

### »Samme sted« (gruppering)

- Kortpunkter med **samme koordinat** (afrundet til 5 decimaler) er ét **kortsted**: ét tegn og ét ark **(D)**.
- Kortstedet kan rumme flere steder og godser (prod 5/12: 29 koordinater deles af flere steder, fx Bordesholm/Bordesholm
  Kirke, Tønningen/Tönningen). Regler **(D)**:
  - **Overskrift:** ét gods → godsets navn; ellers stedet med flest begivenheder; de øvrige navne står i en linje under
    (»også: Bordesholm Kirke«).
  - **Arket** viser en gruppe pr. gods og pr. sted, hver med sin egen usikkerhed.
  - **Tegn:** gods-tegn, hvis kortstedet rummer et gods (`kind === 'estate'` — ikke stedtypen `gods`, fx Selent);
    ellers sted-tegn. **Hult** kun når alle punkter i kortstedet er omtrentlige.
- **Omtrentlig, tekst:** med lån: »Omtrentlig placering — ved [laantFra]«; uden lån (107 steder i prod): »Omtrentlig
  placering« **(D)**.

### »Vis vej« (PE)

- Et tryk åbner et lille valg **(D)**:
  - **iOS:** Apple Maps (`https://maps.apple.com/?daddr=<lat>,<lon>`) og Google Maps (https-linket
    `https://www.google.com/maps/dir/?api=1&destination=<lat>,<lon>`, som åbner appen, hvis den findes).
  - **Android:** én `geo:<lat>,<lon>?q=<lat>,<lon>(<navn>)`-henvisning; telefonen lader brugeren vælge kortapp.
  - Koordinater skrives altid med punktum. Appen sender kun stedets koordinat og navn.
- **Omtrentligt kortsted** (mindst ét omtrentligt punkt): valget viser først »Placeringen er omtrentlig. Vis vej
  alligevel?« **(D)**.

### Placering

- Ny pakke `expo-location` med plugin i `app.json` **(D)**:
  `["expo-location", { "locationWhenInUsePermission": "Bruges til at vise steder fra Aarbogen nær dig. Din placering gemmes ikke og sendes ikke til Aarbogen." }]`.
  Kun »mens appen er i brug«; ingen »Altid«- eller baggrundstilladelse. Byggeren verificerer i det genererede
  iOS-projekt og Android-manifest, at der ikke kommer flere tilladelser med, og vælger grov eller fin placering på
  Android.
- **Teksten lover ikke for meget:** når kortet viser området omkring dig, hentes kortfliserne fra Protomaps; det er
  derfor ikke sandt, at placeringen »aldrig forlader telefonen« **(D, Opus-review)**.
- Appen spørger først, når brugeren trykker på »Min placering« eller »Vis steder nær mig« **(D)**.
- Afstand og retning regnes på telefonen; genbrug `distanceKm`/`nearbyPoints` (`packages/core/src/geoSelectors.ts`).
  Retning i 8 kompasretninger **(D)**.
- **Tilstande (D):**
  - Afvist tilladelse → knappen forklarer, hvordan det slås til i Indstillinger; resten virker.
  - Placeringstjenester slået helt fra → samme forklaring, med henvisning til placeringstjenester.
  - Kun omtrentlig placering (iOS »Præcis« fra, Android grov) eller nøjagtighed dårligere end ca. 1 km → retningen
    skjules, afstanden rundes (»ca. 5 km«).
  - Ingen position inden for ca. 10 s (fx indendørs) → »Kunne ikke finde din placering« + »Prøv igen«.
- Placeringen vises som prik med nøjagtighedscirkel i kortet **(D)**.

### Start og zoom (telefontest)

- **Første visning:** har appen allerede tilladelse, og er man i Danmark → kortet centreres på en, zoom ≈ 11. Ellers
  Danmark (fast udsnit) — **aldrig** `fitBounds` over alle punkter **(D)**.
- **Overgange:** `flyTo`/`easeTo` på ca. 0,5–0,8 s; ingen over 1 s **(D)**.
- **Tryk på en klynge:** zoomer til klyngens udfoldning; kræver udfoldningen mere end zoom 15 (steder inden for
  ca. 275 m, fx et gods og dets kirke), åbner arket i stedet en liste over klyngens steder (`getClusterLeaves`) **(D)**.
- Kortet husker sit udsnit (centrum og zoom i appen, ikke kun i WebView'en), mens appen er åben **(D)**.

### Piller (PE: vandret scroll)

Rækkefølge **(D)**: `Linje ▾` · `Besiddelser` · `Personer` · (senere) `Slægt ▾`.

- **Besiddelser** = punkter med `kind === 'estate'`; **Personer** = alle andre (fødsel, dåb, vielse, død, begravelse,
  bisættelse). Begge til som standard; den sidste kan ikke slås fra **(D)**.
- **Linje ▾**: personpunkter filtreres efter linje; **godser vises, når mindst én synlig ejer hører til linjen** (også i
  søgningen; godser uden ejere og godser kun ejet af indgiftede forsvinder under linjefilteret). Under pillerne står,
  hvad filteret viser: »[linje] · N steder, heraf M godser« (projektejeren 5/12, valg A + C; dæmpning af det, der ikke
  hører til linjen, overvejes sammen med periodefilteret i PR 3). **Vielser** følger linjen, hvis én af de synlige
  partnere hører til den (i dag slipper `filterByLineage` alle vielser igennem, `geoSelectors.ts`) — rettes i en
  mobil-selektor, ikke i `packages/core` **(D)**.
- **Slægt ▾** kommer med fase 4 (#622).
- Filtre er skærmtilstand, ikke adresse **(D)**.
- **Valgt sted forsvinder ved filtrering** (alle dets punkter filtreres fra) → valget ryddes, arket går til
  udgangspunktet **(D)**.
- Søgning og piller virker sammen.

### Tegn (forenklet til spor 4)

- **Gods:** bordeaux, udfyldt. **Sted:** blæk, udfyldt. **Omtrentlig:** hul ring. **Antal i et kortsted:** lille tal
  ved siden af tegnet (adskilt fra klyngens tal, der står inde i en større bordeaux cirkel). **Valgt:** 1,3× større +
  navn **(D)**.
- Trykmål mindst 44 pt (`queryRenderedFeatures` i et område om fingeren) **(D)**.

### Tilstande for kortdata

- **Kortpunkter indlæses:** kortet (grundkortet) vises straks; arket siger »Henter steder…« **(D)**. I dag skjuler
  `KortSkaerm` hele kortet imens.
- **Hentning fejler:** »Kunne ikke hente steder« + »Prøv igen«. Kræver en lille ændring i storen: i dag sluges fejlen,
  og `geoLoaded` låses uden genforsøg (`useStore.ts`) **(D)**.
- **Offline / eksempeldata:** eksempeldata har ingen kortpunkter, og grundkortet kræver net. Vis »Kortet kræver
  internet« i stedet for en blank flade **(D)**.

### Identitetsskift (log ind/ud, rolleskift)

Storen nulstiller i dag `geo` ved identitetsskift (`saetAuth` → `geoGeneration`, `EMPTY_GEO`) og kasserer en hentning
i gang. Kortet skal følge med **(D)**:

- Alt arkets og søgningens indhold **afledes** af `geo`/`model`/`aux` hver gang — ingen gemte kopier af personer.
- Ved identitetsskift: ryd valgt sted og søgning, og send kortet en **fuld erstatning** af stederne (også en tom liste).
- Jest-test: »redaktør logger ud, mens kortet står åbent med et valgt sted, der rummer en levende person« → personen
  forsvinder fra ark og kort.

### Slægtens kort

`/slaegt/<slug>/besiddelser?visning=kort` bruger samme kort og ark. Det kan ikke låses til slægten, før appen kender
slægter (#622); indtil da viser det alle punkter (i dag kun Reventlow) med linjepille, uden »I nærheden« som
udgangspunkt **(D)**.

### Grænsefladen mellem app og kort (krav for at kunne skifte til native)

Ark, søgning, piller, placering og afstand bygges **uden kendskab til WebView'en**. De taler med kortet gennem én
komponent med en lille, fast grænseflade **(D)**:

```ts
type KortSted = {
  noegle: string;                 // afrundet koordinat
  lat: number; lon: number;
  navn: string;                   // overskrift, se »Samme sted«
  slags: 'gods' | 'sted';
  antal: number;                  // synlige personer + godser
  omtrentlig: 'alle' | 'nogle' | 'ingen';
};

<DaaKort
  steder={KortSted[]}             // allerede grupperet og filtreret af appen
  valgt={noegle | null}
  minPlacering={{ lat, lon, noejagtighedM } | null}
  bundPadding={number}            // sendes kun, når arket har lagt sig fast
  ref → { flyvTil(lat, lon, zoom?), visUdsnit(steder), klyngensSteder(id) }
  onStedTryk={(noegle) => …}
  onKlyngeTryk={(noegler) => …}   // når klyngen ikke kan foldes ud
  onUdsnitAendret={(bbox, zoom) => …}   // neddroslet
/>
```

Protokollen (WebView-udgaven) **(D)**:

- Kortet sender »klar«, før appen sender noget; beskeder før det holdes tilbage.
- Appen sender **fuld erstatning** af steder med et versionsnummer — ingen trinvise ændringer. Kortet genindlæses aldrig
  ved filter, søgning eller valg.
- Dør WebView'ens proces (`onContentProcessDidTerminate` på iOS, `onRenderProcessGone` på Android), genindlæses den,
  og appen sender al tilstand igen (steder, valgt, placering, centrum og zoom fra appens hukommelse).

### Kortdata bag ét lag

Skærmene læser ikke `useStore().model`/`geo`/`aux` direkte, men gennem en hook `useKortData()` med rene selektorer
(`mobile/src/data/kort.ts`): gruppering til `KortSted`, filtre, »I nærheden«, søgeforslag, stedets indhold. Samme
mønster som fase 3 (`data/aarbog.ts`) og fase 5 (`data/ditStamtrae.ts`), så #622 senere kan skifte kilden uden at røre
skærmene (overdragelsens krav) **(D)**.

### Skovens træer (egen lille PR)

Telefontest: træerne bliver mindre og »rykker væk«, når man zoomer ind. Årsag: `fill-pattern` tegnes i fast
skærmstørrelse ved hvert helt zoomtrin, skaleres med mellem trinene og springer tilbage ved næste trin.

- **Løsning (D):** mønstret i flere størrelser, valgt med `['step', ['zoom'], …]` på `fill-pattern` (tilladt i
  MapLibre-stilspecifikationen i repoet). Jo flere trin, desto mindre spring: fx én størrelse pr. helt zoomtrin fra z8,
  der vokser ca. 1,3–1,4× pr. trin, så træerne vokser med i stedet for at krympe; større afstand mellem træerne ved høj
  zoom. Rastrene i potenser af 2 (ellers sømme).
- **Forventning, ærligt:** et lille hop ved hvert helt zoomtrin bliver der stadig — sådan tegner MapLibre mønstre.
  Det, der forsvinder, er at træerne bliver mindre og mindre. Prøves i Vercel-preview og på telefon, før den merges.
- Ændringen ligger i `packages/map-style` (`moenster.ts`, `stil.ts`) og i begge registreringer af billederne
  (`web/src/components/traeMoenster.ts`, `mobile/src/components/geoMapHtml.ts`; `styleimagemissing` skal kende alle
  navne). **Rammer web i prod ved merge** — derfor egen PR med preview og lokal e2e, uafhængig af kort-PR'erne.

### Periodefilter (PR 3, sammen med spor 4 — PE 5/12)

- En pille **»Periode ▾«** åbner et lille ark: fra/til i 10-års trin og århundrede-genveje (spor 4's periodevælger).
- **Gods** er med, når en ejerperiode overlapper det valgte; **begivenhed** er med, når dens år ligger inden for.
- **Uden årstal** vises dæmpet med »Vis også dem uden årstal« (til som standard) — PE's valg 1 i spor 4.
- **Datadelen bygges i spor 4 for web og mobil sammen:** i dag har kun fødsel og død år i appen (prod 5/12: 409 fødsel,
  369 død; uden år: 194 vielser, 139 dåb, 117 begravelser), og godsernes læste perioder (`relation.ejerperiode_*`,
  495 af 785 ejerskaber) hentes ikke af appen. Spor 4 udvider kortpunktet med år/periode; derefter bygges pillen i
  web og mobil. Begrundelse: ét rigtigt filter frem for et halvt, hvor en tredjedel af begivenhederne mangler år.

### Afhængighed af #622

Overdragelsen lagde fase 6 efter #622, fordi kortet læser data på tværs af slægter. Med kortdata bag `useKortData()`
kan fase 6 bygges nu på dagens data (kun Reventlow) og flyttes til #622's hentning bagefter; kun pillen »Slægt« og
låsningen af slægtens kort venter **(PE 5/12: ja, hvis intet teknisk taler imod)**. Teknisk: mobilen henter i dag
hele geo-laget på én gang (`loadGeo`, 387 steder med koordinat); det bærer fint for én slægt. Bliver det tungt, når
flere slægter lander, er det netop #622's opgave, og `useKortData()` er stedet, kilden skiftes.

## Begrænsninger

- Expo SDK 56; versionerne i `mobile/package.json` (React Native 0.85, reanimated 4.3, gesture-handler 2.31,
  react-native-webview 13.16).
- **Arket:** `@gorhom/bottom-sheet` 5.x angiver reanimated ≥ 4 som understøttet; prøves på enhed. Virker det ikke,
  bygges et eget ark på gesture-handler + reanimated **(D)**.
- Nye pakker: `expo-location` (+ evt. bottom-sheet). Ingen andre.
- Mobilen er dev-only; telefontest via Release-build (`~/.private/daa/telefon-build.sh`).
- Kun tokens fra `mobile/src/theme/tokens.ts`; ingen tekst under 11 px.
- CSP og Protomaps-nøgle er uændrede (WebView'ens `KORT_ORIGIN`).
- Kortdesignet `2026-12-02-kortvisning-design.md` siger »levende/private ude«; det rettes til PE's regel 5/12 (samme
  synlighed som resten af appen), så web i spor 4 bygger efter samme regel **(D)**.

## Rækkefølge (D)

0. **Træerne** — egen lille PR (web + mobil), preview + lokal e2e + telefon.
1. **Fuld skærm og ark:** `useKortData()`, `DaaKort` + protokol, arket i tre højder med betjening uden gestus,
   gruppering, stedets indhold, »I nærheden«, placering med alle tilstande, »Vis vej«, start/zoom, klynger, forenklede
   tegn, datatilstande, identitetsskift. Baggrundsrettelsen (`fix/mobil-faner-baggrund`, 606e8742) lægges ind.
2. **Søgning og piller:** søgning (person/sted/gods og deres tomme tilstande), linjepille med vielsesreglen,
   Besiddelser/Personer, samspil med søgning og valgt sted.
3. **Periodefilter** — efter spor 4's datadel, sammen med web (se »Periodefilter«).

PR 1 er stor; byggeren må dele den i flere commits/opgaver, men den merges samlet. Hver PR: telefontest,
Opus-slutkontrol, `[MERGE IKKE – afventer telefontest]` indtil testen.

## Til byggeren

- Arkets præcise højder, skygger og animationskurver inden for designsystemet.
- Grov eller fin placering på Android.
- Antal i »I nærheden« (20), radius (50 km) og »inden for 10 km« kan justeres efter data (387 steder har koordinat i
  prod 5/12).
- Træernes præcise størrelser og tæthed pr. zoomtrin, afgjort i preview.

## Åbne punkter til projektejeren

Ingen. Afgjort 5/12: fase 6 bygges nu bag `useKortData()`; periodefilteret kommer som PR 3 sammen med spor 4.
