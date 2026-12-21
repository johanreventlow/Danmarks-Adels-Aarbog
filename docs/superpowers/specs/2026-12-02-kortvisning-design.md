# Kortvisning: Slægtens kort på Protomaps i DAA-stil — design

Dato 2026-12-02 · brainstorm 2026-12-01/02 med projektejeren (PE) · ingen issue endnu. Projektejerens afgørelser er
markeret (PE); designerens egne valg er markeret (D) og kan rettes.

## Hvorfor

Kortet på personsiden, godssiderne og »Slægtens kort« kører i dag på MapLibre med `demotiles.maplibre.org` — en
demostil uden detaljer, der ikke ligner DAA. Review 37 noterede det som C12
(`docs/reviews/37-helhedsreview-kodebase-2026-11-19.md:174`); i #397 blev C12 udskudt med begrundelsen »PMTiles før
lancering« (projektejerens valg 27/11). Samtidig er kortet næsten tomt: prod 2026-12-01 har **3 af 886 steder**
og **1 af 450 godser** med koordinater; 135 fakta kan vises, og 130 af dem er København.

PE vil have kortet til at være **en vej ind i data**: læseren skal kunne se **slægtens geografiske udbredelse og hvordan
den flytter sig over tid** (formål A). Kortet skal have DAA's grafiske udtryk med en gammeldags fornemmelse.

## Mål

1. Grundkortet skifter fra demostilen til Protomaps i en **DAA-kobberstiksstil** (»fuldt 1700-tal«), delt af web og
   mobil.
2. Stederne kortlægges: koordinater fra TNG's `tng_places` kobles på vores steder efter menneskelig godkendelse.
3. Godsernes ejerperioder bliver **strukturerede perioder**, så kortet kan filtrere på dem.
4. »Slægtens kort« får **lagvælger** (godser + hver livsbegivenhedstype), **periodevælger** (vindue) og **samling pr.
   sted**, og klik fører videre til person, gods eller en ny **stedside**.

## Ikke-mål

- **»Her hvor jeg står«** (formål B: geolokation, »har stedet forbindelse til min slægt?«) — udskudt (PE); eget issue.
- Arealer (grevskabers udstrækning, amter/herreder som polygoner) — kun punkter.
- Selvhosting af kortfliser (PMTiles på R2) — først før lancering (PE), se Begrænsninger.
- Historiske rasterkort (Videnskabernes Selskabs kort som baggrundslag) — kun inspiration til stilen.
- Afspilning (vinduet glider over århundrederne) — senere skive.
- Nye anon-RPC'er til kortdata (vej 2) — først når foreningens data kræver det.

## Anti-mål (en fiasko, selv om det virker)

- Et kort, der er smukt, men tomt: spor 1 alene uden spor 2 må ikke stå som »færdigt«.
- Personer på kortet, i tal pr. sted eller i stedsiden, som brugeren ikke må se i resten af appen (invariant 8). Kortet
  viser præcis de personer, brugeren må se — levende med, når brugeren må se levende (projektejeren 5/12,
  `2026-12-05-mobil-kort-design.md`). Tallet »† 12« må ikke tælle skjulte begivenheder med.
- En gættet periode, der ligner bogens tal (fase 2's regel: »1728« er ikke 1728–1728).
- En påstand, der overskrives uden journal (invariant 1), eller en projektion, der redigeres direkte (invariant 4).
- Et crawlbart uendeligt URL-rum (filtre/periode i stier); en ekstern kilde, der mangler i CSP'en og fejler lydløst i
  prod.

## Afgjort i brainstormen

- **Protomaps' hostede tjeneste** i POC'en (PE): gratis til ikke-kommercielt brug; selvhost før lancering (= C12).
- **Formål A** først; B udskudt (PE).
- **Periodevælger = vindue** (PE): 1700–1750 viser kun godser ejet af en slægtning i perioden og begivenheder i
  perioden — ikke alt indtil 1750.
- **Stil** (PE, visuel companion runde 1-5): kobberstik (»B«) i »fuldt 1700-tal«:
  - papirfarvet land, havet en anelse mørkere; tynd blækkyst med forskudte **vandlinjer** kun ude i vandet;
  - moderne støj fjernet: POI, bygninger, småveje, vejnumre, tunneler, lufthavne, industri, skoler, hospitaler og
    **administrative zoner** (militære skydeområder, fredninger, nationalparker — de gav blå pletter til søs);
  - skov som **tætte små træer** (mønster) fra zoom 7;
  - regions- og landenavne i spærrede versaler, bynavne og vandnavne i skråskrift (serif);
  - **kartouche** (»Danmarks Adels Aarbog · Slægtens Kort · over Steder og Herregaarde«), **kompasrose**, **målestok**;
  - **gods** = bordeaux prik med guldvimpel (PE; skjoldet var nr. 2). **Kirketegnet** (cirkel med kors) fra
    prøverne udskydes (D): vi har ingen kirkedata (`place.type` er NULL), og OSM's kirker er moderne POI'er;
  - **nærbillede** (runde 6, Svendborg zoom 11-14): byer som en svagt mørkere, blækindrammet flade fra zoom 10;
    kommune-/regionsgrænser fjernet (kun landegrænsen); søomrids kun om søer (`kind_detail` lake/reservoir/pond) —
    ellers tegnes havbugters kunstige polygonkanter som lige streger over vandet. Færgeruter bør skjules (D);
  - **livsbegivenheder i blæk med slægtstegn:** fødsel/dåb ✱, vielse ⚭, død †, begravelse/bisættelse † over en
    gravhøj; **ring** = flere slags på samme sted; **tal** ved stedet; nabosteder samles i en **talcirkel** ved udzoom.
- **Lagvælger** pr. begivenhedstype + godser (PE). Småjusteringer af stilen undervejs er forventet (PE).
- **Vej 3** (PE), se Tilgange.
- **Udaterede punkter vises dæmpet** med afkrydsning (PE, 2026-12-02), se spor 4.

## Tilgange

1. **Alt i browseren.** Filtrering, samling og fortolkning af `periode_raw` i appen. Hurtigst, ingen DB-ændring ud over
   koordinater — men fortolkningen lever kun i klienten, gentages i mobil, og skalerer ikke til foreningens data.
2. **Alt i databasen.** Ny anon-RPC »kortpunkter for typer og periode« med samling server-side. Skalerer — men kræver
   anon-grant med begrundelse, `c1`-listen, inputlofter og prod-DDL for en POC med ca. 2.000 begivenheder.
3. **Mellemvejen — valgt (PE).** Perioderne læses **én gang i databasen** (evidensbaseret, som #409); filtrering og
   samling sker **i klienten**; kortpunkternes form designes, så samlingen senere kan flyttes server-side uden at kortet
   ændres. Rigtigt dér, hvor det er dyrt at ændre senere (data); billigt dér, hvor det er nemt (visning).

## Design

Fire spor. Hvert spor er sin egen plan og PR; rækkefølge nederst.

### Spor 1 — Grundkort og delt stil

- **Delt stilpakke** (D): ny DOM/RN-fri pakke, fx `packages/map-style`, der bygger MapLibre-stilen fra
  `@protomaps/basemaps` (`layers(...)` + DAA-flavor) og efterbehandler lagene som i prøverne (fjern-liste, vandlinjer,
  kyst, skovmønster, skrifter, filter på `landuse_park`). Farver fra `packages/theme`. Ét kald som
  `daaKortStil({ fliseKilde, glyphs, variant: 'fuld' | 'mini' })`.
- **Signaturer** (gods, ✱, ⚭, †, grav, ring, træ) som filer (SVG → sprite eller `addImage`) i pakken. v1 må
  genbruge tegningerne fra prøverne; de kan senere skiftes til tegnede signaturer uden andre ændringer (D).
- **Skrift** (D): kortskrift-filer (glyph-PBF) bygges af DAA's egen serif (Cormorant/EB Garamond) med
  `maplibre/font-maker` og serveres fra samme domæne (`web/public/…`) — ingen ny ekstern kilde. Prøverne brugte Libre
  Baskerville fra versatiles.org; den bruges **ikke** i prod.
- **Flisekilde:** Protomaps' hostede API (`api.protomaps.com`), nøgle i `VITE_PROTOMAPS_KEY` (offentlig som anon-nøglen;
  beskyttes af nøglens domæneliste). Kræver en Protomaps-konto (PE opretter).
- **Web:** `web/src/components/GeoMap.tsx` skifter `DEMO_STYLE` ud. Kartouche, kompasrose og målestok kun på det store
  kort (»Slægtens kort«, lysboksen); minikortet på person-/godssiden får stilen uden pynt (D).
- **Mobil:** `mobile/src/components/GeoMap.tsx` (WebView) bruger i dag demostilens **URL**; den skifter til at få
  stil-JSON'en fra pakken bagt ind i HTML'en (som punkterne bages ind i dag). WebView'et har ingen web-origin, så
  skrift og signaturer hentes med **absolut URL fra prod-domænet** med CORS-header for netop de stier i
  `web/vercel.json` (D; mobilen er dev-only, så afhængigheden af Vercel er acceptabel).
- **CSP** (`web/vercel.json`): `api.protomaps.com` i `connect-src`; ingen andre nye kilder. `demotiles.maplibre.org`
  fjernes, når intet længere bruger den.
- **Kildeangivelse:** »© OpenStreetMap · Protomaps« synlig.
- **`docs/decisions.md`:** linje om hostet tjeneste som midlertidig (vilkår: ikke-kommerciel; selvhost før lancering).

### Spor 2 — Koordinater fra TNG

- **Kilde:** `tng_places` (6.788 rækker: fritekst-hierarki `place`, `latitude`/`longitude`, `placelevel`) — besluttet
  2026-07-03 (memory tng-backlog-prioritering). DIGDAG fravalgt.
- **Data:** `jr_tng_reventlow.sql` (gitignoreret MySQL-dump i repo-roden, samme som `R/tng-qa`).
- **Udbyg `R/geo-enrich/` — byg ikke nyt (D).** Den findes som udkast og gør allerede koblingen: læser `tng_places`,
  sorterer i auto/review/none (`data/geo-crosswalk.csv`), styrker med personbelæg (`04-person-corroboration.R`) og har
  tests (`tests/testthat/test-geo-enrich.R`). Matcher og tests beholdes; to ting skiftes ud:
  - **Gennemgangen:** CSV'en bliver et **interaktivt afgørelsesark** (valg i arket, filter, gem/eksport — jf. memory
    afgoerelsesark-skal-vaere-interaktivt); PE godkender; arket hash-bindes.
  - **Skrivevejen:** `--apply`'s rå `UPDATE place … WHERE lat IS NULL` erstattes af en skrivning i et **ændringssæt,
    der kan fortrydes**, med TNG som proveniens.
- **Nominatim-fallbacken** (`03-geocode.R`) bruges ikke i denne omgang (D): koordinater kommer kun fra TNG, så
  proveniensen er én kilde. Steder uden TNG-match står som umatchede i arket.
- **Skrivning:** `place.lat/lon` som **arbejdsværdi** — ikke som påstand (D): koordinater er ikke et udsagn om en
  person, og `place` er ikke evidenslag i dag. `place.type` udfyldes ikke nu (kirketegnet er udskudt).
- **Godser:** 450 godser peger via `estate.sted_id` på `place`. Byggeren måler, hvor mange der har `sted_id`; godser
  uden sted er en del af koblingen (TNG har ofte gårde som steder).

### Spor 3 — Perioder og årstal til kortet

- **Ejerperioder:** 531 af 782 ejerforhold har en periode som tekst i `periode_raw` (»1660–1672«, »1865-†«, »–1668«);
  `start_*`/`end_*` er tomme på alle. Fase 2 (#471) udskød bevidst strukturerede perioder til »en egentlig
  periode-parser« — det er dette spor.
- **Mønster:** som #409's `datolaesning-v1`: en **læsning af teksten** — ingen fortolkning — journalført i
  ændringssæt, der kan fortrydes.
- **Stående læsning, ikke et engangsbillede (D).** I dag skriver intet `relation.start_*`/`end_*`, og
  `red_ret_ejerforhold` rører dem bevidst ikke (»kun tekst«). En engangskørsel ville blive forældet ved næste rettelse.
  Derfor: periode-læseren bliver **én databasefunktion**, som både engangskørslen over de 531 og skrivevejene
  (`red_ret_ejerforhold`, ejer-writeren og andre, der sætter `periode_raw` på et ejerforhold) kalder, så de
  strukturerede felter altid følger teksten (invariant 4). Det koster DDL i skrivevejene og en generalprøve mere.
- **Kun læsning, ikke udledning** (som #409): »1865-†« bliver start 1865 og slut `until_event`; slutåret udledes ved
  visning fra ejerens dødsår i `@daa/core` (som `relativeDates.ts`). »1728« forbliver et enkelt årstal (fase 2's regel)
  og tæller i vinduet som »ejet i 1728«.
- **Byggeren afgør** (kræver linje i `docs/decisions.md`): hvordan en periode med start og slut udtrykkes på
  påstanden (`assertion` har ét `date_min/date_max` + `date_qualifier`) og projiceres til relationens fire felter.
- **Begivenheders årstal (flyttet til spor 4, PE 2026-12-02):** `buildGeo` sætter i dag år på fødsel og død (fra `person.born/died`) og vielse (fra
  `union.year`); dåb, begravelse og bisættelse har `null`. Alle typer skal have år fra faktummets læste dato (efter
  #409 er langt flere udfyldt).
- **Læsevej for datoerne (D):** klienten læser i forvejen `fact`; datoerne hentes via de eksisterende anon-læsninger
  (`fact` → `conclusion` → valgt `assertion`), ikke en ny RPC (`public_person_facts` har loft på 20 id'er og dækker kun
  personfakta). Byggeren måler mod anon-loftet på 3 s; går det over, bliver det en ny afgrænset RPC efter CLAUDE.md's
  regler. Ved `omstridt` konklusion bruges den valgte påstands dato, og punktet markeres usikkert (invariant 7).

### Spor 4 — Slægtens kort som indgang

- Bygger videre på `web/src/components/OverviewMapView.tsx` og `packages/core/src/buildGeo.ts`/`geoSelectors.ts`.
- **Lagvælger:** godser · fødsel/dåb · vielse · død · begravelse/bisættelse; antal pr. lag i det valgte vindue.
- **Periodevælger:** fra/til (10-års trin) + århundrede-genveje; vindue = overlap (gods) / indenfor (begivenhed).
  Standard = hele perioden (intet vindue).
- **Uden årstal (PE, valg 1):** godser og begivenheder uden periode/dato **vises dæmpet** (grå udgave af tegnet,
  mærket »uden årstal« i boksen ved klik), når et vindue er valgt. Panelet har afkrydsningen »Vis også dem uden
  årstal« (til som standard) med antal. De tæller ikke med i lagenes vindues-tal. I dag dropper
  `filterByYearRange` dem, så snart en grænse er sat — det ændres.
- **Samling:** ét tegn pr. sted (type eller ring) + tal; klynger ved udzoom (MapLibre-klynger med sum).
- **Filtre som komponenttilstand**, ikke i URL'en (robots, CLAUDE.md). Kortets position må gerne stå i `#hash` (D).
- **Klik:** gods → godsside; sted → **stedside** `/sted/<id>` (ny, endelig URL pr. sted): hvem og hvad skete her, hvilke
  godser ligger her — kun synlige personer (samme port som `buildGeo`).
- **Linjefilter** bevares; når trin 7b (Walstorp, Muggele) lander, skal filtret kunne vælge **slægt** (D).
- **Personsidens minikort** får de nye tegn for personens egne punkter.
- **Kortpunktets form** (`GeoPoint`) udvides med år/periode og type, så en senere server-side samling kan levere samme
  form.

## Begrænsninger

- **Invarianter:** 1 (journal, ingen overskrivning), 4 (projektion), 5 (fuzzy perioder + rå tekst), 7 (usikkerhed
  vises), 8 (samme synlighed som resten af appen — gælder også tal og stedside; PE 5/12).
- **Anon-fladen:** ingen nye anon-grants i spor 1-4 (klienten læser allerede `place`, `fact`, `estate`). Hvis stedsiden
  kræver en ny RPC: begrundelse i `docs/decisions.md`, `c1`-listen, inputlofter.
- **CSP** som ovenfor; prøv på preview, da dev og e2e ikke bruger `vercel.json`.
- **Mobil:** PR'er skal have »mobil:«-linje. Spor 1 tager mobilens stil med (billigt, WebView); spor 4's funktioner
  følger i et mobil-issue (D). Mobilen er dev-only.
- **Protomaps-vilkår:** gratis kun ikke-kommercielt. Nøglens domæneliste skal dække prod + previews; om Protomaps
  tillader jokertegn (`*.vercel.app`) og hvad mobil-WebView'ets origin er, er ikke afklaret — byggeren tester.
- **Bundt:** `maplibre-gl` er allerede lazy-loadet (`lazyMaps.tsx`); stilpakken og `@protomaps/basemaps` skal også
  ligge bag den grænse.
- **e2e** mocker Supabase og kører lokalt før merge; kortfliser skal også mockes/tåles offline.
- **Program:** ikke på genimport-roadmappen (aktivt mål er trin 7b). Ingen editionsnavngivne overflader.

## Rækkefølge

1. **Spor 1** (grundkort + stil) — synlig gevinst på eksisterende kort, ingen DB.
2. **Spor 3** (perioder) — uafhængig af koordinater; datarettelse i prod efter generalprøve.
3. **Spor 2** (koordinater) — størst læserværdi; kræver PE's afgørelser i arket.
4. **Spor 4** (Slægtens kort + stedside) — kan bygges mod de data, der er, men vises først som »færdigt«, når spor 2 er i
   prod (anti-mål 1).

## Til byggeren

- Pakkens navn, API og hvor signaturerne bor; sprite vs. `addImage`.
- Glyph-build (tegnsæt: dansk/tysk/latin + †, ✱, ⚭ hvis de bruges som tekst) og hvor filerne ligger.
- Periode-læserens grammatik ud fra de 531 tekster (mål klasserne som #409 gjorde) og repræsentationen (se spor 3).
- Koblingsalgoritme og tærskler for TNG ↔ `place`; arkets form.
- Klyngeradius, zoomgrænser, tegnstørrelser — prøverne (`byg-proever5.mjs`, scratchpad) er udgangspunkt, ikke facit.

## Åbne punkter til projektejeren

- **Protomaps-konto og nøgle** oprettes af projektejeren (før spor 1).
