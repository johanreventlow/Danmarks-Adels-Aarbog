# Review 38: helhedsreview af web og mobil med læseren først (2026-12-22)

**Grundlag:** main @ `36756638923d7ce6b37663e4e6a92bb43077255c`. Produktionen kørte samme web-, mobil- og databasekode.
Intet er rettet; rapporten er kun fund og forslag.

## 1. Kort fortalt

Aarbogen er i god stand. Alle tests består, søgningen tåler gamle stavemåder, svaret i »Er vi i familie?« er klart, og
der er ikke fundet nogen vej, hvor en gæst kan åbne en person, der er markeret nulevende. Svaghederne ligger tre steder:
**at vælge de rigtige personer** i »Er vi i familie?«, **hvad der sker, når noget fejler**, og **ventetid og hop på telefonen**.

**De ti vigtigste ting at gøre:**

1. Lad ikke et kort, der fejler, fjerne hele siden (R38-01).
2. Gør det muligt at finde og vælge alle personer i »Er vi i familie?« på web og mobil (R38-02, R38-04).
3. Sig »nulevende vises ikke« i stedet for »findes ikke i Aarbogen« (R38-03).
4. Lad ikke et »ca.« foran et dødsår slette båndet mellem mor og søn (R38-10).
5. Lad skærmlæsere læse forsidens kort op (R38-05).
6. Gennemgå sikkerhedsfundene, som projektejeren har fået særskilt (afsnit 9).
7. Skriv »kunne ikke hentes« i stedet for »0 besiddelser« og lignende, når en hentning fejler (R38-12).
8. Lad Tilbage føre til det sted på siden, man kom fra (R38-16).
9. Stop hoppene på telefonen, og vis biografien før billederne (R38-21, R38-23).
10. Få besked, når siden fejler hos en læser (R38-34).

**Antal fund:** 0 kritiske · 6 høje og 1, der bliver høj før udgivelse af appen · 33 middel · 20 lave. Sikkerhedsfund tælles for sig
i afsnit 9.

**Sådan læses fundene.** Mærket er NY, KENDT eller DELVIST (med issue). Størrelsen er S (under en dag), M eller L. Grundlaget er
[målt] = tal eller prøve, [set] = set i browser, [kode] = læst i koden, [formodning] = ikke bevist. ✔ = efterprøvet af hovedsessionen.
En uafhængig modpart forsøgte desuden at modbevise 42 af påstandene uden at kende begrundelserne: 33 holdt, 8 blev strammet, 1 viste sig
at være et bevidst valg, og ingen faldt helt. Webrapportens fund kom til bagefter og er ikke alle med dér (R38-19 og dele af R38-12).

## 2. Målinger

Hovedsessionen målte på produktionssiden som gæst, én side ad gangen. »Telefon, langsomt net« er 390 px bredde, langsomt 4G og en
processor, der er bremset fire gange. LCP = hvornår det største indhold er vist (god: under 2,5 s). CLS = hvor meget siden hopper
(god: under 0,1; dårlig: over 0,25). Blokering = hvor længe siden ikke reagerer.

Median af tre målinger; tal i parentes er laveste og højeste.

| Side | Computer: LCP | Computer: CLS | Computer: blokering | Telefon, langsomt net: LCP | Telefon: CLS |
|---|---|---|---|---|---|
| Forside | 0,4 s (0,4-1,3) | 0,003 | 0 s | 6,0 s (5,9-6,2) | 0,004 |
| Person | 2,4 s (2,4-6,4) | 0,002 (én gang 0,21) | 1,3 s (0,9-1,4) | 4,4 s (4,2-5,3) | **0,35** |
| Slægt | 0,6 s (0,6-3,5) | 0,10 | 0 s | 3,4 s (2,9-5,7) | **0,39** |
| Stamtræ | 0,4 s (0,3-0,4) | 0,003 | 0 s | 4,4 s (4,3-4,4) | 0,004 |
| Er vi i familie? | 1,6 s (1,5-1,6) | 0,001 | 0 s | 4,2 s (4,2-4,3) | 0,003 |
| Kort | 0,4 s (kun teksten) | 0,004 (én gang 0,04) | 3,7 s (2,5-3,8) | 2,1 s (kun teksten); ro efter 12 s | 0,03 |

**Læs tallene med forbehold.** Browseren tegnede kortet uden grafikkort, så blokeringen på kort- og personsiden er for høj i forhold til en almindelig
computer. Forsidens 1,3 sekunder er første besøg efter en udgivelse; dér var der først ro efter 15 sekunder. En første runde computermålinger blev kasseret,
fordi maskinen var overbelastet. Tallene er fra én maskine i Danmark, ikke fra rigtige læsere.

Databasekald pr. side (hurtigt net): ukendt adresse 0 · slægtskab, søgning og Min side 35 · stamtræ 52 · slægt 59-63 · forside 47-59 (107-110 lige
efter en udgivelse) · besiddelser og kort 67 · våben 79 · person 97.

**Databasen, seneste døgn (alle brugere):** hændelsesfeedet fejlede i 35 af 394 kald (9 %), biografierne i 53 af 2.686 (2 %), fakta i 36 af 1.701
(2 %) og koordinaterne i 8 af 307 (2,6 %). Næsten alle fejl er tidsudløb. I hovedsessionens første 60 sideindlæsninger, én ad gangen, kom der tre
fejl, alle fra koordinaterne.

**Tests og byg:** kernen 1.898, feed 212, kortstil 50, tema 5, mobil 1.980 og web ca. 3.400 tests: alle består. e2e 32 af 32. Web-testene er
følsomme for en travl maskine (R38-35). Web-lint: 0 fejl og 10 advarsler. Mobil-lint: 63 fejl og 150 advarsler, men ingen af fejlene
vurderes at kunne mærkes af læseren. `npm audit` for produktionspakker: 12 høje og 6 moderate, alle i Expos byggeværktøj.

## 3. Høje fund

### R38-01 · Et kort, der ikke kan starte, fjerner hele siden ✔
web · NY · S-M · [målt] på produktionen

- **For læseren:** Man åbner en person og får kun »Noget gik galt. Siden stødte på en uventet fejl«. Navn, familie og biografi er væk, selv om
  det kun var det lille kort nederst, der fejlede. Læsere, hvis browser ikke kan vise 3D-grafik (WebGL), kan aldrig åbne
  personer med steder; for dem hjælper genindlæsning ikke.
- **Belæg:** Den eneste fejlgrænse ligger om hele appen (`web/src/main.tsx:33-39`). `web/src/components/GeoMap.tsx:179-187` opretter kortet uden
  `try/catch`, og `lazyMaps.tsx:8-10` henter kortfilen uden nyt forsøg. Prøvet på person- og kortsiden, både uden WebGL og
  med en kortfil, der ikke kan hentes: hele siden forsvandt alle fire gange. Efter en udgivelse findes de gamle kodefiler ikke længere på
  adressen (svarer 404), så en fane, der har stået åben, kan ramme det samme [formodning].
- **Rettelse:** Fejlgrænse om hvert kort (»Kortet kan ikke vises her«) i `lazyMaps.tsx`, ét genforsøg ved manglende fil, og nulstil den ydre
  fejlgrænse ved sideskift. Tilføj en e2e-prøve med en afbrudt kortfil.

### R38-02 · Webbens »Er vi i familie?« viser kun otte navne, så nogle personer kan ikke vælges ✔
web · NY (beslægtet med #444) · S · [målt] på produktionen

- **For læseren:** Skriver man »Detlef Reventlow«, kommer der otte forslag og intet tegn på, at der er flere. Mindst 22 personer hedder præcis
  det. De øvrige kan ikke findes i feltet, uanset hvad man skriver, for et årstal gør kun, at svaret bliver »Ingen i Aarbogen hedder …«.
  Omvejen er at finde personen i søgningen og trykke »Find slægtskab« på personsiden; det virker for den ene af de to.
- **Belæg:** `personForslag` i `packages/core/src/slaegtskab.ts:29-48` skærer ved 8 og fortæller ikke, hvor mange der var. Fire navne i databasen deles af
  flere end otte personer. Rækkefølgen er også uheldig, fordi mellemrum sorteres efter bogstaver (`packages/core/src/collation.ts`): »Anna« giver
  »Annabel« før »Anna«.
- **Rettelse:** Forstå årstal som i søgningen (`delAarstal`), vis »14 flere. Skriv et årstal«, sortér ens navne efter fødeår, og giv mellemrum en plads før
  bogstaverne.

### R38-03 · »Ingen i Aarbogen hedder …« er forkert, når personen er nulevende ✔
web · DELVIST #444 (rettet for søgesiden i #596) · S · [målt] på produktionen

- **For læseren:** Det første, en gæst skriver, er sit eget eller en forælders navn. Svaret er, at personen ikke findes i Aarbogen. Det er
  forkert, og siden siger ikke, hvad man så kan gøre.
- **Belæg:** Teksten i `web/src/components/PersonVaelger.tsx` fik ikke tilføjelsen `LEVENDE_SKJULT_TEKST`, som søgesiden har. Samme gamle tekst står i
  `TreeSearch.tsx:108`. At gæster ikke ser nulevende, er besluttet og er ikke fundet.
- **Rettelse:** »Nulevende personer vises ikke offentligt. Begynd med en afdød forælder, bedste- eller oldeforælder.«

### R38-04 · Mobilens personvælger finder ikke folk, når man skriver navnet, som man siger det ✔
mobil · NY · S-M · [kode]

- **For læseren:** »Christian Reventlow« finder ikke »Christian Ditlev Reventlow«, »Detlef« finder ikke »Detlev«, og et årstal finder ingen. Findes
  intet, er listen bare tom. Vælgeren er vejen til både »Det er mig« og »Er vi i familie?«, så en ny bruger kan gå i stå med det samme.
- **Belæg:** `mobile/src/data/personValg.ts:11` leder efter teksten som ét sammenhængende stykke. `PersonPicker.tsx` har ingen tekst ved nul træf.
  Søg-fanen bruger kernens søgning og klarer det hele.
- **Rettelse:** Brug kernens `soeg` i vælgeren, og vis »Ingen fundet. Prøv kun fornavnet«.

### R38-05 · Forsidens kort findes ikke for en skærmlæser ✔
begge · NY · S · [kode], på web også [målt] med axe · WCAG 1.3.1 og 2.5.3

- **For læseren:** En blind læser hører »Åbn profil for« og et navn, kort efter kort. Citatet, historien, jubilæet og kilden læses aldrig op.
- **Belæg:** Kortets link har en etiket, der erstatter alt indhold i det: `web/src/components/feed/PersonFeedCardView.tsx:29` og samme fil i mobilen
  (`:37-47`). Ikke prøvet med en rigtig skærmlæser.
- **Rettelse:** Fjern etiketten, så kortets egen tekst bliver læst.

### R38-10 · Et »ca.« eller »efter« foran dødsåret kan slette båndet mellem forælder og barn ✔
begge · DELVIST #397 (M3, sat som løst i #406) · S · [målt] på produktionen

- **For læseren:** Hanns Detlev Reventlow (person 270) har ingen mor på sin side, moderen (718) mangler ham blandt sine børn, og »Er vi i familie?« svarer
  »Aarbogen viser ingen forbindelse« om de to. Databasen har båndet; appen fjerner det uden besked.
- **Belæg:** Moderens dødsår står som »ca.« og ligger seks år før sønnens fødsel. `packages/core/src/fields.ts:17-21` læser kun årstallet og ikke ordet
  foran, og `buildModel.ts:32-33` sletter derefter båndet som umuligt. Det samme sker ved »efter«, »før« og »nævnt«. **Omfang 22/12:** 2 af 1.768
  synlige forælder-barn-par kasseres, begge på grund af et »ca.«, og de er samme mor og søn i to udgaver. 11 andre forældre har »efter« i
  dødsåret, så næste slægt kan ramme flere. Om båndet selv er rigtigt, må redaktionen vurdere; reviewet siger kun, at læseren bør se bogens oplysning.
- **Rettelse:** Lad spændet være åbent eller bredere, når der står et forbehold, og slet kun bånd, der er umulige med sikre årstal. `aarSpaend.test.ts:20-21`
  fastholder dagens læsning i kortets periodefilter, så den test skal der tages stilling til.

### R38-06 · Appen kan ikke udgives, som den er ✔
mobil · **høj før udgivelse, lav i dag** · DELVIST #444, #397 (C12) · M · [kode]

- **For læseren:** Appen hedder »mobile« under ikonet, og ikonet og startskærmen er skabelonens.
- **Belæg:** `mobile/app.json`: `name`, `slug` og `scheme` er »mobile«, startskærmen er `#208AEF`, `android.package` og byggenumre mangler, og der er ingen
  `eas.json`. Privatlivspolitik og »Glemt adgangskode« mangler (#444). Kortprogrammet hentes fra en fremmed server ved hver visning
  (`geoMapHtml.ts:34-38`). Tilladelsesteksterne taler om »Redaktion«. Android er aldrig prøvet.
- **Rettelse:** Ét samlet punkt »klar til butikkerne«. Navn, ikon og startskærm kan tages nu.

## 4. Middel-fund

### 4.1 »Er vi i familie?« og søgning (korrekthed og UX)

| Id | Hvad læseren oplever | Belæg | Rettelse | Mærke · str. |
|---|---|---|---|---|
| R38-07 mobil ✔ | »Slægtskab« på en person giver straks et svar mod en person, man ikke har valgt. Har man selv valgt to, kan de blive skiftet ud, når friske data lander. | [målt] i appens browserudgave: feltet var udfyldt på forhånd. `app/person/[id].tsx:469`, `app/slaegtskab.tsx:44-63`, `store/useStore.ts:691-692` | Start med tomme felter som web, og bevar læserens valg ved den stille opdatering | NY · S |
| R38-08 mobil | Kernefunktionen er svær at finde: ikke i menuen, og i »Dit stamtræ« først, når man har valgt sig selv. Den har tre navne. | [kode] `MenuDrawer.tsx:91-99`. At den ikke har egen fane, er besluttet 5/12. | Linje i menuen og på startskærmen for Dit stamtræ; ét navn overalt | NY · S |
| R38-09 begge ✔ | »grev Christian Ditlev«, »Johan f. 1751« og »1751-1801« giver »Ingen hedder …«, selv om personen findes. Siden viser selv datoer som »* 1751 † 1801«. | [målt] på produktionen. `packages/core/src/soeg.ts:83-97` | Se bort fra titler, tegn og »f./d.« før årstal, og del årstal med streg | NY · S |
| R38-11 begge ✔ | Er udgaverne uenige om moderen, kan to brødre blive til »Dobbelt brødre«, og om svaret kaldes »omstridt«, afhænger af databasens numre. **Målt 22/12: 0 søskendeflokke rammes i dag**, ét barn har to mulige mødre. | [målt] `packages/core/src/relationship.ts:417-499` | Regn to mulige forældre som én linje, og skriv, at udgaverne er uenige | NY · M |
| R38-13 mobil | Personskærmen viser usikre og omstridte forældre som sikre. Web skriver »formodet« og »Udgaverne er uenige«. Brud på invariant 7. | [kode] `app/person/[id].tsx:290-301` mod `PersonSide.tsx:264-277` | Samme regel som web | NY · S |

### 4.2 Når noget fejler (robusthed)

| Id | Hvad læseren oplever | Belæg | Rettelse | Mærke · str. |
|---|---|---|---|---|
| R38-12 begge ✔ | En fejlet hentning bliver til en påstand om bogen: »0 besiddelser«, »Ingen steder kortlagt endnu«, »endnu ingen indledning«, »Blasonering ikke registreret«. Fejler koordinaterne to gange, mister siderne linjer og numre uden besked, og stamtræet starter hos en person fra 1333. På mobil forsvinder hverv og godser, og den mangelfulde kopi kan gemmes som hel. Kortet prøver aldrig igen. | [målt] ved at afbryde kald i egen browser. `web/src/data/public.ts:29-36`, `model.ts:76-80,194-195`, `Folgesvend.tsx:637-649`; `mobile/src/data/load.ts:353,406-425`, `slaegt/[slug]/om.tsx:20` | Skeln mellem tomt og fejlet, og vis »Kunne ikke hentes. Prøv igen«. Mønstret findes i ejerrækken og bogmærkerne. Grenen `fix/444-…-mangler-besked` er begyndt på noget beslægtet; afstem først | DELVIST #444 (3) · M |
| R38-14 begge ✔ | Svarer nettet ikke, står der »Henter …« uden besked. Webben stod sådan efter 9 sekunder. Appen har ingen tidsgrænse. | Web [målt] med afbrudt net; mobil [kode]. `mobile/src/store/useStore.ts:603-609` | »Det tager længere end normalt. Prøv igen« efter ca. 10 s | NY · S |
| R38-15 mobil ✔ | Uden forbindelse ved første start viser appen fem eksempelpersoner. Banneret siger »Offline-visning · begrænset seed-data« og »TypeError: Failed to fetch« med meget lille skrift, og personsiden har intet banner. | [set] i appens browserudgave. `LoadGate.tsx:28-42`, `data/seed.ts` | »Ingen forbindelse til Aarbogen« med »Prøv igen« i stedet for eksempelpersoner | DELVIST #444 · S-M |

### 4.3 Navigation og udseende (UX og UI)

| Id | Hvad læseren oplever | Belæg | Rettelse | Mærke · str. |
|---|---|---|---|---|
| R38-16 web ✔ | Tilbage fører til toppen i stedet for dér, man var. Foldede søgeresultater lukkes. Menupunkter kan åbne en side midt på. Tastaturbrugere mister deres plads, og Page Down virker ikke, før man har klikket. | [målt] på produktionen: 1.800 px → 0, og Page Down gav 0 px. `Folgesvend.tsx:513,775` | Gem placering pr. historikindgang; ellers til toppen og fokus på overskriften; »Spring til indhold« | NY · M |
| R38-17 mobil | Finder man en person i søgningen, kan man ikke gemme den, og på listen »Bogmærker« kan man ikke fjerne noget. Det kan kun ske på forsidens kort. | [kode] `app/(tabs)/index.tsx:55`, `min-side/bogmaerker.tsx:55-72` | Bogmærkeknap på personsiden og i listen | NY · S |
| R38-18 web ✔ | Overskriften på Besiddelser er spredt over hele bredden, og på små telefoner ligger »Kort« delvist eller helt uden for skærmen (320-375 px). | [målt] og [set]. `primitives.tsx:19-25`, `EstatesView.tsx` | Saml `ViewHeader` i ét element, og lad rækken ombryde | NY · S |
| R38-19 web ✔ | Slægtens kort åbner fra Arktis til Afrika, og seglene dækker hinanden. Kortets bund ligger under skærmkanten. | [set] `GeoMap.tsx:310-323`, `OverviewMapView.tsx:61` | Åbn på Danmark og Holsten, og tilbyd »Vis alle steder« | NY · S-M |
| R38-20 mobil | I mørk tilstand kan »E-mail« og »Adgangskode« blive næsten usynlige i loginfelterne; på Android gælder det også det, man skriver. | [kode]; kunne ikke ses i browserudgaven, skal prøves på telefon. `LoginSheet.tsx:31-34`, `app.json` | `userInterfaceStyle: light` og faste farver på felterne | NY · S |

### 4.4 Hastighed

Den store ombygning står i #622 og gentages ikke her. Projektejeren satte den på pause 3/12, men er 22/12 villig til at tage den med. Fundene skal derfor
læses sammen med planen i afsnit 13, som siger, hvad der bør laves nu, og hvad ombygningen alligevel afløser.

| Id | Hvad læseren oplever | Belæg | Rettelse | Mærke · str. |
|---|---|---|---|---|
| R38-21 web ✔ | Person- og slægtssiden hopper på telefonen, når portræt, våben og tekst lander. Man mister stedet eller trykker forkert. | [målt] CLS 0,35 og 0,39. `PersonSide.tsx:197-256`, `AboutView.tsx:82-168` | Reservér plads til billeder og tekst fra start | NY · S |
| R38-22 begge | En personside henter stederne for hele slægten (ca. 20 kald). Har personen steder, hentes også hele kortprogrammet (ca. 1 MB), selv om mange aldrig ruller ned til kortet. | [målt] og [kode]. `Folgesvend.tsx:640`, `PersonSide.tsx:371-378` | Hent kortet, først når det er tæt på skærmen, og stederne på besiddelseslisten, først når »Kort« vælges | DELVIST #622 · S-M |
| R38-23 web | Biografien er klar, men vises først, når billedernes oplysninger er hentet. | [kode] `web/src/data/public.ts:438-480` | Vis tekst og fakta først, og læg billederne til bagefter (kræver R38-21) | NY · S |
| R38-24 web | Alle sider henter samme grundmodel på 35 kald, også Min side. 13 af dem kan blive til 4 uden at ændre arkitekturen. | [målt] og [kode]. `web/src/data/model.ts:58-187` | Saml de fire ens kæder, og hent besiddelser én gang | DELVIST #622 · S |
| R38-25 database | Linjer og numre for hele slægten regnes forfra ved hver sidevisning. Det er det eneste kald, der fejlede, når siderne blev åbnet én ad gangen. | [målt] middel 1,5 s; 3 fejl på 60 indlæsninger | Gem svaret i en fil på samme måde som forsidens, eller i en afledt tabel. **Bør flyttes frem fra #622.** | DELVIST #622 · M |
| R38-26 database | Adgangsreglen regnes række for række og planlægges forfra hver gang. Det gør alle opslag i fakta og relationer langsomme. | [kode], virkningen er [formodning] | Mål med `EXPLAIN` på en lokal kopi, og skriv derefter de to regelfunktioner om med samme indhold | KENDT #397 (Y6), nyt belæg · S-M |

### 4.5 Tilgængelighed (WCAG 2.2 AA)

Fundene er læst i koden og målt med axe, men ikke prøvet med en rigtig skærmlæser.

| Id | Hvad læseren oplever | Belæg | Rettelse | Mærke · str. |
|---|---|---|---|---|
| R38-27 web | Bogstaver, linjevalg, bogmærkefilter og sortering i »Gennemse hele slægten« virker kun med mus. Søgesiden er en omvej. | [kode] `TreeSearch.tsx:63-87`, `primitives.tsx:116-118` | Rigtige knapper med valgt-tilstand | NY · S |
| R38-28 web | På slægtens kort kan intet sted åbnes med tastatur, og der er ingen liste i stedet. | [kode] `GeoMap.tsx:207-237`, `OverviewMapView.tsx` | »Steder i udsnittet« under kortet som på mobil | NY · M |
| R38-29 web ✔ | Stamtræ, kort, besiddelser og våben har ingen overskrift, som en skærmlæser kan springe til, og de fleste sider mangler et hovedområde. | [målt] med axe. `primitives.tsx:14-16` | Gør `H1` til `<h1>`, og sæt ét `<main>` i `Folgesvend.tsx` | NY · S |
| R38-30 begge | Svaret på »Er vi i familie?« læses ikke op, når det kommer. | [kode] `RelateView.tsx:63-101`, `app/slaegtskab.tsx` | Et fast statusfelt på web og en oplæsning i appen | NY · S |
| R38-31 mobil | Med VoiceOver kan man åbne et billede, men ikke bladre. Mange knapper siges ikke at være knapper, og afsnit kan ikke findes som overskrifter. | [kode] `Lightbox.tsx:33-56`, `(tabs)/soeg.tsx`, `app/person/[id].tsx:493-500` | Løft knapperne ud, og giv de få fælles komponenter rolle og tilstand | NY · M |
| R38-32 mobil | I stamtræets generationsvisning er hjælpeteksten næsten usynlig (1,9:1 mod krav 4,5:1), og et tryk på en person i en anden generation gør intet. | [målt] beregnet. `TraeSkaerm.tsx:836,872` | Mørkere tekst, og lad trykket flytte visningen | NY · S-M |
| R38-33 web | Fokusringen kan næsten ikke ses på mørke flader (1,75:1 mod krav 3:1), fx på svarkortet og i billedvisningen. | [målt] beregnet. `web/src/base.css:7-8` | Gylden ring på mørk bund | NY · S |

### 4.6 Kode, tests og drift

| Id | Konsekvens | Belæg | Rettelse | Mærke · str. |
|---|---|---|---|---|
| R38-34 begge | Får ti læsere fejlskærmen i R38-01, opdager redaktionen det kun, hvis nogen skriver. | [kode] `web/src/components/ErrorBoundary.tsx:18`, `mobile/src/app/_layout.tsx:24-38` | Send fejltype, sidetype og version til ét sted, uden navne og id'er | DELVIST #622 (5) · S |
| R38-35 web ✔ | På en travl maskine giver én langsom test ca. 40 røde tests, så man vænner sig til rødt. Uden to attrap-variabler fejler 79 filer i en frisk kopi. | [målt] | Længere tidsgrænse, del `ugemtSteder.test.tsx`, og sæt attrapperne i opsætningen | NY · S |
| R38-36 mobil, redaktion | Skriveboksen kan lukkes, mens der skrives. Fejler skrivningen, får redaktøren det aldrig at vide. | [kode] `SkrivePreviewSheet.tsx` | Bloker lukning, mens der skrives | NY · S |
| R38-37 begge | Ca. 8 % af webbens kode findes som kopi i mobilen, og 104 funktioner med samme navn er forskellige. Fejltekster oversættes fx forskelligt. | [målt] | Flyt i tre små skridt til `packages/core`: billedstier og hændelser, fejltekster, derefter læsefunktioner | NY · L |
| R38-38 begge | Omdøbes en kolonne i databasen, siger bygningen intet; fejlen ses først hos læseren. Ingen fejl i dag: 1.236 kolonnenavne er sammenholdt med `schema.sql`. | [målt] | Generér typer fra skemaet, og brug dem i klienten | NY · M |
| R38-39 web, redaktion | Redaktionen er én funktion på ca. 3.550 linjer og blev rørt i 83 ændringer på en måned. Hver ændring er dyr. | [målt] `web/src/Redaktion.tsx` | Flyt de selvstændige dele ud sammen med den igangværende revision | NY · L |
| R38-40 begge | Mobilen har et lintværktøj med 63 fejl, som ingen kører. En rigtig fejl druknede i advarslerne (se lav 18). | [målt] | Skru de to støjende regler ned, ret resten, og sæt et loft i CI | KENDT #397 (C5) · S |

## 5. Lave fund

1. **Forside efter udgivelse (web):** første læser udløser to ens, tunge hentninger. Bevidst valg 3/12; et mindre greb findes. DELVIST #622.
2. **Første start (mobil):** ca. 20 kald efter navnenes kilder, som kun bruges nederst på en profil. `load.ts:574-576`. DELVIST #622.
3. **Kort (web):** viser kort »0 steder kortlagt« under hentning, og tre skriftfiler mangler (404). NY.
4. **Startfil (web):** alle sider ligger i én fil på 239 kB, og forbindelsen til databasen åbnes sent. DELVIST #622.
5. **»+ N flere hverv« (mobil)** kan ikke åbnes; mindst fire personer har over ti. `app/person/[id].tsx:390-398`. NY.
6. **»På denne dag« (mobil)** bliver stående på gårsdagen, når appen har ligget åben. `(tabs)/index.tsx:100`. NY.
7. **»Personen blev ikke fundet« (mobil)** vises ved direkte links, mens data hentes. Set i browserudgaven. NY. En ukendt adresse i appen giver
   en engelsk side (»Unmatched Route«).
8. **Navnelister (begge):** Johanne før Johan og Christiane før Christian. `collation.ts:10-50`. NY; rettes med R38-02.
9. **Datoer på sammenlagte personer (begge):** »1599 eller 1600« kan blive til »1599«. `fields.ts:30-51`. NY.
10. **Finderen (mobil)** viser kun trinene for den nærmeste forbindelse, og de kan ikke trykkes. NY.
11. **Små trykflader:** bogmærket på web er 14 × 17 px (krav 24). Bogstaverne i appens søgning er ca. 19 × 21. NY.
12. **Smalle spalter på telefon (web):** 40 px luft i siderne på Våben, Besiddelser, Kort og Bogmærker. NY.
13. **Links og kanter (web):** links i brødkrummen kendes kun på farven, og felternes kant er svag. NY.
14. **Kortets knapper (web)** hedder »Zoom in« og »Map« på engelsk. NY.
15. **Besiddelser (web)** står i en rækkefølge, der ser tilfældig ud; mobilen sorterer rigtigt. NY.
16. **Slægtsbjælken (web)** fylder tre linjer på telefon. NY.
17. **To hurtige klik på »Opret gods« (redaktion)** kan give to godser. `Redaktion.tsx:2057`. NY.
18. **Android:** Tilbage lader kortets søgning stå. `KortSkaerm.tsx:192-205`. NY.
19. **e2e** dækker ikke slægtskab, stamtræ, søgning eller login. NY.
20. **README** mangler i roden og i `web/`, og mobilens er forældet. NY.

Småting, der ikke er talt med: »Fastgør en slægt« på appens forside fastgør intet.

## 6. Fælles årsager

- **Fejl bliver til tomme svar.** Hjælperne, der gør en fejl til en tom liste, er fornuftige hver for sig, men skærmene kan ikke se forskel.
  Det forklarer R38-12, R38-15 og en del af R38-14. Lad datalaget melde »fejlet« særskilt, så løses de sammen.
- **Tre forskellige navnesøgninger.** Søgesiden, webbens vælger og mobilens vælger har hver sin regel. Én fælles søgning i kernen løser R38-02,
  R38-04, R38-09 og lav 8.
- **Siden ruller i en indre beholder.** Derfor husker browseren ikke placeringen, og tastaturet ruller ikke (R38-16, dele af R38-29).
- **Siden tegnes uden plads til det, der kommer.** R38-21 skal rettes før R38-23, ellers giver den nye hop.
- **Ord foran årstal ses ikke.** Samme læsning af »efter 1575« bruges til forældrebånd, sammenlægning og periodefilter (R38-10, lav 9).

## 7. Web og mobil: bevidst forskel eller fejl?

| Forskel | Vurdering |
|---|---|
| Mobilen har ingen fane til »Er vi i familie?« | Bevidst (5/12); den skjulte indgang er et fund (R38-08) |
| Forskellige navigationsformer og kortark | Bevidst |
| Personvælgerens søgeregler | Fejl (R38-02, R38-04) |
| Usikre forældre, »Vis alle hverv«, bogmærke på personsiden, tomme startfelter i finderen | Mangler på mobil (R38-13, lav 5, R38-17, R38-07) |
| Liste over steder under kortet, sortering af besiddelser | Mangler på web (R38-28, lav 15) |
| Den lokale kopi ved dårligt net | Findes kun på mobil; på web er det endnu et argument for tydelige fejlbeskeder (R38-12, R38-14) |

## 8. De ni dimensioner

| Dimension | Resultat |
|---|---|
| UX og forståelighed | R38-02 til 04, 07 til 09, 16, 17 |
| UI | R38-18 til 20, lav 12, 15, 16 |
| Tilgængelighed | R38-05, 27 til 33, lav 11, 13, 14. Tekstfarver, dialoger og ombrydning: gennemgået, intet fundet |
| Hastighed | R38-21 til 26, lav 1 til 4 |
| Robusthed | R38-01, 12, 14, 15 |
| Korrekthed | R38-10, 11, 13, lav 6, 8, 9. Slægtskabsord, halvsøskende, adoptivbørn og datovisning: gennemgået, intet fundet |
| Sikkerhed og persondata | Afsnit 9 |
| Kodekvalitet | R38-35 til 40, lav 17 til 20 |
| Klar til flere brugere | R38-06, 34. Privatlivspolitik, kontakt og oprettelse af konto er KENDT (#444, #423) |

## 9. Sikkerhed og persondata

Repoet er offentligt, så detaljerne står ikke her. Projektejeren har dem lokalt. **Antal: 1 høj, 1 middel, 2 lave.** Den høje kræver, at
projektejeren slår nogle få poster op, før alvoren er endelig.

**Gennemgået, intet fundet:** ingen vej, hvor en gæst eller en almindelig bruger kan hente en person, der er markeret nulevende, privat eller ikke
udgivet. Gæster kan ikke skrive i databasen, og alle offentlige tabeller har adgangsregler. Alle 61 nye redaktørfunktioner tjekker rollen. Ingen
fremmed kode kan sættes ind gennem tekster, og ingen hemmelige nøgler ligger i koden. Web-beskyttelsen (CSP) er stram.

Åbne punkter om robotter og misbrug er KENDT (#462) og gentages ikke.

## 10. Godt, skal bevares

- Svaret i »Er vi i familie?«: først i ord, så trin for trin, og med usikkerhed vist i ord.
- Søgningen: tåler stavemåder, forstår årstal og siger, når nulevende er skjult.
- Rigtige links overalt, så deling og nye faner virker. »Personen kan ikke vises« røber ikke, om en skjult person findes.
- Biografi, fakta og bogmærker har gode fejltekster med »Prøv igen«. Brug dem som mønster for R38-12.
- Ét sæt slægtskabs-, navne- og datoregler i `packages/core`.
- Mobilens lokale kopi med »Viser data fra …«.
- Vagterne mod forældede svar, når man skifter person eller login.
- Dialogernes fokusstyring på web.

## 11. Ikke dækket

- **Mobilappen er ikke kørt med rigtige data.** Det kræver en opsætningsfil, som reviewet ikke måtte læse. Appens skærme er set i en browser uden
  forbindelse (forside, person, finder, søgning, slægter, login); søgning fejlede dér på grund af browserudgaven selv. Fund mærket mobil og [kode] bør prøves på
  telefonen, først R38-04, R38-07, R38-20 og R38-31. Appens hastighed er ikke målt.
- **Android, Safari, Firefox og rigtige skærmlæsere** er ikke prøvet.
- **Indlogget som medlem eller redaktør** er kun læst i koden. Redaktionen er kun set igennem for alvorlige fejl.
- Der er ikke lavet belastnings- eller angrebsprøver. Virkningen af R38-26 er ikke målt.
- Importkæden og dataenes faglige rigtighed var ikke med i opgaven.

## 12. Forslag til rækkefølge

**Bølge 1: små rettelser, stor effekt (web og kerne).** R38-01, 02, 03, 09, 10, 18, 21 og lav 8. Dertil sikkerhedsfundene.

**Bølge 2: ærlige beskeder.** R38-12, 14, 15 og 34. Afstem med grenen `fix/444-…-mangler-besked` først.

**Bølge 3: mobilens kernefunktion.** R38-04, 07, 08, 13, 17 og 20, samlet i ét telefonbyg.

**Bølge 4: tilgængelighed.** R38-05, 16, 27, 29, 30 og 33 på web; derefter 28, 31 og 32.

**Bølge 5: hastighed og #622.** Se afsnit 13. Kan køre ved siden af bølge 2-4.

**Når det passer ind:** R38-11 før næste slægt udgives. R38-35, 36 og 40 er små. R38-37 til 39 tages i små skridt sammen med andet
arbejde. R38-06, før appen skal ud til andre.

**Kun projektejeren kan afgøre** (tilføjet til #423): (a) om appen skal vise eksempelpersoner eller en ren fejlskærm uden net (R38-15), og (b) om gæsternes
grundmodel må ligge i en færdig fil. Det kan gøre alle sider markant hurtigere, men så kan en person, der gøres privat, være synlig, indtil filen er fornyet.

## 13. Hastighed: sådan passer fundene ind i #622

#622 har fem punkter. Reviewets målinger bekræfter behovet, men ændrer rækkefølgen lidt og peger på et hul i planen.

| Trin | Hvad | Fra | Hvorfor her |
|---|---|---|---|
| 1 | Måling af rigtige brugere (LCP, CLS, tidsudløb) sammen med fejlmeldinger | #622 punkt 5, R38-34 | Uden tal før ombygningen kan gevinsten ikke vises. Telefonens hop blev først fundet i dette review |
| 2 | Stop hop, vis teksten før billederne, og hent kort og steder, først når de skal bruges | R38-21, 22, 23 | Tre små rettelser i skærmene, som ombygningen ikke afløser |
| 3 | Mål adgangsreglen, og ret de to regelfunktioner, hvis gevinsten holder | R38-26 | Hjælper alle opslag, også de nye. Lille databaseændring |
| 4 | Linjer og numre som færdigberegnede data | #622 punkt 1, R38-25 | Fjerner kaldet, der fejlede. Lav den endelige løsning med det samme i stedet for en midlertidig fil |
| 5 | Hver side henter kun sine egne data | #622 punkt 1 | Den store opgave: design, review og plan først. Fælles for web og mobil |
| 6 | Færdigbyggede sider, og forside-filen bygget af et job | #622 punkt 2 og 3 | Bygger oven på trin 5 |
| Når som helst | Betalt database | #622 punkt 4 | Projektejerens køb. Giver backup, så det bør ske før databaseændringerne i trin 4 og 5 |

**Spring over:** R38-24 (færre småkald) og lav 1 bliver afløst af trin 5 og 6. De er kun værd at lave, hvis trin 5 bliver udskudt igen.

**Hullet i planen:** #622 siger, at hver side henter sine egne data, men »Er vi i familie?«, søgningen og stamtræet skal kunne se hele slægten på én gang. De har
brug for en slank udgave med navne, årstal og familiebånd. Det skal afgøres først i designet af trin 5, for det bestemmer både fart og persondata.
Tre veje: (a) hent den slanke udgave direkte fra databasen, altid frisk; (b) læg den i en færdig fil, hurtigst, men en person, der gøres privat, kan være synlig, indtil
filen er fornyet; (c) regn slægtskab og søgning ud i databasen. Forslag: begynd med (a), mål, og vælg kun (b), hvis (a) ikke er hurtig nok.
