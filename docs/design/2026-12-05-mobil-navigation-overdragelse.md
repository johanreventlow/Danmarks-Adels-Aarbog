# Mobilappens navigation — overdragelse til kode (2026-12-05)

Overdragelse af mobilappens nye navigation (`mobile/`). Web, databasen og redaktionsfladen er ikke omfattet.
Mobilen er dev-only og ikke i prod; ingen fase her rører prod, før fase 4 (se »Hvad rammer prod?«).

## Kilder

| Hvad | Hvor |
| --- | --- |
| Design (godkendt 5/12) | `docs/superpowers/specs/2026-12-04-mobil-navigation-design.md` (PR #634) |
| Tegninger | Lærred »Aarbogen – mobil navigation« (https://claude.ai/artifact/4pABpQRD9ZdYEpGAzuhRm3) |
| Designsystem | »Danmarks Adels Aarbog«; værdierne ligger i `packages/theme/src/tokens.json` |
| Hastighed og data pr. slægt | Issue #622 (mobilen er punkt i issuet, kommentar 4/12) |

Tegningernes tekster er foreløbige. Pladsholdere i `[…]` er data, der mangler i tegningen, ikke tekst der skal bygges.
Eksempelpersoner i tegningerne er afdøde Reventlowere fra bogen; tests bruger opdigtede data.

## Valgt på lærredet (5/12)

| Emne | Valg | Tegning |
| --- | --- | --- |
| Forsiden | Hjem A (stort logo, der folder sig sammen) | »Hjem A – øverst«, »Hjem A – scrollet« |
| Fremhævede kort | Beige (`surface-sunken`) med kant, **ikke** sort og ikke bordeaux | »Hjem A – Dagens blad i beige« |
| Slægterne | Ark nedefra; et tryk på fanen åbner **altid** arket | »Slægterne som ark nedefra« |
| Slægtens side | C: A's top (våben i midten) + B's felter (to kolonner) | »Slægtens side C« |
| Ikoner | Borg A (slot med spir og flag), skjold A (rent skjold) | »Borg og skjold – ikonudkast« |
| Menu, Dit stamtræ, Kort | Tegningerne er udgangspunktet | »Venstremenuen«, »Dit stamtræ – …«, »Kort – her hvor jeg står« |

Fravalgte tegninger (Hjem B, bordeaux-kortet, Slægterne som side, slægtens side A og B) bliver stående på lærredet til
sammenligning.

**Bevidst forskel fra web:** designsystemets `surface-inverse` (mørk flade) er på web brugt til slægtskabsresultatet og
citatkort i feedet. Mobilen bruger ikke store mørke flader (projektejeren 5/12): fremhævede kort er `surface-sunken`
med kant (`line-strong`), og slægtskabssvaret er `surface-sunken` med `bordeaux`-kant. Ret ikke mobilen tilbage til web.

## Rækkefølge

Hver fase er én PR med »mobil:«-linjen (»følger med her«), skærmbilleder før og efter, og grøn
`npm test` + `npx tsc --noEmit` i `mobile/`. Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`)
opdateres, hvis mobilen begynder at læse en ny tabel eller RPC.

| Fase | Indhold | Kan bygges nu? |
| --- | --- | --- |
| 1 | Tegninger | **Færdig** 5/12 |
| 2 | Faner, adresser, menu, topbjælke, Slægterne-arket og slægtens side for Reventlow | Ja |
| 3 | Hjem | Ja |
| 5 | Dit stamtræ | Ja |
| 4 | Slægtslisten fra databasen, fastgørelse, sider afgrænset pr. slægt, Din forbindelse trin 1 og 3 | Nej, venter på #622 punkt 1 |
| 6 | Kort »her hvor jeg står« | Ja (PE 5/12): bygges nu bag `useKortData()`, se `docs/superpowers/specs/2026-12-05-mobil-kort-design.md`; kun pillen »Slægt« venter på #622 |
| 7 | Din forbindelse trin 2 (gennem ægteskaber) | Nej, kræver koblinger mellem slægterne |

Byggerækkefølge: 2 → 3 → 5, derefter 4 → 6 → 7.

**Flyttet i forhold til designets §14 (5/12):** Slægterne-arket og slægtens side bygges i fase 2 for Reventlow på dagens
data, fordi fanen Slægterne skal have et mål, så snart den findes. Det, der læser på tværs af slægter (listen fra
databasen, fastgørelse, afgrænsning pr. slægt, Din forbindelse), bliver i fase 4 og venter fortsat på #622.

**Mål, når 7b's første nye slægt er i prod:** mobilen henter hele databasen uden at skelne mellem slægter
(`mobile/src/data/load.ts`). Tjek, om de nye slægters personer dukker op i Reventlows skærme (stamtræets linjer,
strømmen). Sker det, rykker fase 4 frem.

## Fase 2 — faner, adresser, menu og topbjælke

### Faner (`mobile/src/app/(tabs)/_layout.tsx`)

Fem faner i denne rækkefølge: **Hjem · Slægterne · Dit stamtræ · Kort · Søg**. Fanerne Slægtskab og Konto forsvinder.

- Ikonerne Borg A og Skjold A tegnes som egne SVG-komponenter efter mønstret i `BookmarkIcon.tsx`
  (`react-native-svg`, én kilde pr. glyf). De andre tre beholder Ionicons, så længe de passer i stregtykkelse.
  Stierne fra tegningen (viewBox 24, `stroke-width` 1.6, ingen fyld):
  - Borg A (`stroke-linecap` round): `M2.5 21V10L5 6l2.5 4v3H9V9l1.5-3h.75v1h1.5V6h.75L15 9v4h1.5v-3L19 6l2.5 4v11z`, `M2.5 10h5M16.5 10h5M7.5 13h9M7.5 13v8M16.5 13v8`, `M5 6V2.5h2.5v2H5M19 6V2.5h2.5v2H19`, `M10.5 21v-2.5a1.5 1.5 0 0 1 3 0V21`, `M5 14.5v2M19 14.5v2`
  - Skjold A: `M4.5 4h15v7c0 5.2-3.4 8.7-7.5 10-4.1-1.3-7.5-4.8-7.5-10z`
  - Rettet 6/12: de første stier her var fra et tidligere udkast og ikke de valgte A-ikoner.
- Aktiv fane: `bordeaux`; inaktiv: `ink-muted`. Fanetekst på mindst 11 px.

### Slægterne-fanen åbner altid arket

- Et tryk på fanen åbner arket »Vælg slægt« **oven på den skærm, man står på** (fanens `tabPress` med
  `preventDefault`). Fanen skifter ikke skærm af sig selv.
- Arket: håndtag, »Vælg slægt« + »Luk«, søgefelt, »Fastgjorte« øverst (fra fase 4), derefter alle fra A til Å med våben
  eller forbogstav, navn og én linje. Mønstret er dagens `SlaegtPicker.tsx` og `PersonPicker.tsx`
  (`Modal`, `animationType="slide"`, gennemsigtig baggrund, tryk udenfor lukker).
- Valg af slægt lukker arket og åbner slægtens side; fanebjælken står stadig, med Slægterne aktiv.
- »Skift slægt ▾« i topbjælken på slægtens side åbner samme ark.
- Android-tilbageknappen lukker arket.
- Med flere hundrede slægter skal arket kunne trækkes op til hele skærmen. Det er ikke nødvendigt i fase 2 (én slægt);
  valget af bibliotek (fx `@gorhom/bottom-sheet`) træffes i fase 4.
- I fase 2 er listen dagens hårdkodede (Reventlow aktiv, andre som »kommer«). Fase 4 læser den fra databasen.

### Slægtens side (tegning »Slægtens side C«)

Fase 2 bygger siden for Reventlow på dagens data. Antagelsen er, at prod pr. 5/12 kun har Reventlow, så der er intet
at afgrænse. 7b indlæser flere slægter parallelt: når den første er i prod, gælder målingen under »Rækkefølge«, og
viser den nye personer i Reventlows skærme, skal afgrænsningen fra fase 4 med, før fase 2 merges.

- Topbjælke: ☰ · (tom midte, indtil hovedet er scrollet væk) · »Skift slægt ▾« · bogmærke.
- Hoved: våbnet i midten, »SLÆGT · DAA 2018-20«, navnet stort, tallene (personer, linjer) som én linje i mono.
  Når hovedet scrolles væk, står våben + navn i lille udgave i topbjælken, som forsidens mekanik.
- Felter i to kolonner: Stamtræ · Slægtens kort · Besiddelser · Våben · Om slægten · Præsens. Hvert felt har en lille
  etiket (STAMTAVLE, KORT, GODSER, HERALDIK, BOGEN, NULEVENDE), titel og én linje. Præsens kun hvor slægten har
  nulevende.
- Felterne åbner dagens skærme (stamtræet med slægtens start, kortet, besiddelser, våben, om, præsens) på de nye
  adresser.
- »Din forbindelse« kommer i fase 4.

### Adresser

Mobilen bruger webs adresser (`web/src/data/nav.ts`), så et delt link åbner det samme sted. De nye er aftalt i
designets §11.

| Indhold | Adresse | Gammel mobiladresse (omdirigeres) |
| --- | --- | --- |
| Forside | `/` | — |
| Slægterne (som side ved direkte link, se nedenfor) | `/slaegter` | — |
| Slægtens side | `/slaegt/<slug>` | `/about` |
| Slægtens stamtræ | `/slaegt/<slug>/stamtrae[?fokus=id]` | — |
| Besiddelser og slægtens kort | `/slaegt/<slug>/besiddelser[?visning=kort]` | `/estates`, `/kort` |
| Våben | `/slaegt/<slug>/vaaben` | `/arms` |
| Præsens | `/slaegt/<slug>/praesens` | `/praesens` |
| Dit stamtræ | `/dit-stamtrae` | `/tree` |
| Kort her | `/kort-her` | — |
| Søg | `/soeg[?q=]` | `/search` |
| Er vi i familie? (stien) | `/slaegtskab[?a=&b=]` | `/relate` |
| Person | `/person/<id>` | — |
| Besiddelse | `/besiddelse/<id>` | `/estate/<id>` |
| Min side | `/min-side`, `/min-side/bogmaerker` | `/konto`, `/bogmaerker` |

- `/slaegter` nås kun ved et direkte link (fanetrykket åbner arket). Siden viser samme liste som arket, i fuld
  skærm (tegning »Slægterne – fastgjorte øverst«); valg åbner slægtens side.
- **Aldrig** `/stamtrae` eller `/kort` til noget nyt: web omdirigerer de gamle adresser til slægtens sider.
- `/slaegter` og `/slaegt/<slug>` skal ligge under fanen Slægterne, så fanebjælken står. Med Expo Router kan det gøres
  med en gruppe, der ikke tilføjer et URL-led (fx `(tabs)/(slaegter)/slaegter.tsx` og
  `(tabs)/(slaegter)/slaegt/[slug]/…`). Acceptkriteriet er adresserne og den synlige fanebjælke, ikke mappestrukturen.
- Gamle ruter omdirigeres med `replace`, så tilbage-knappen ikke lander på omdirigeringen.

### Dit stamtræ, Kort og Søg i fase 2

- **Dit stamtræ** (`/dit-stamtrae`) viser i fase 2 dagens stamtræ (med Spor) under det nye navn. Den egentlige anetavle
  kommer i fase 5.
- **To træer, to fokus:** fase 2 skaber to indgange til træet (Dit stamtræ og slægtens stamtræ). Dagens fælles
  `focusId` i `useStore` (også læst af forsiden) deles derfor op allerede her: hver indgang har sit eget fokus, så det
  ene træ ikke flytter det andet (grundreglen). `useStore.fokus.test.ts` udvides med det. »Er vi i familie?« (dagens `relate.tsx`) flytter til `/slaegtskab` og nås fra en knap på
  Dit stamtræ og fra personsiden.
- **Kort** (`/kort-her`) viser i fase 2 dagens kortskærm. »Her hvor jeg står« kommer i fase 6.
- **Søg** (`/soeg`) er dagens søgning uden »Er vi i familie?«.

### Topbjælken

- På alle faner: ☰ · titel · bogmærke (med antal). På Kort og Dit stamtræ smelter den sammen med skærmens egen
  titellinje, så der kun er én bjælke.
- Logo (DAA) og våben (slægten) står kun i bjælken på Hjem og på slægtens side, og først når det store hoved er
  scrollet væk (`HomeTopBar`, `showBrand` ved 120 px).
- På slægtens side står slægtens våben + navn i bjælken, ikke DAA's.

### Venstremenuen (`MenuDrawer.tsx`, tegning »Venstremenuen med Min side«)

1. **Min side** øverst: navn og »Medlem«, Bogmærker (antal), »Det er mig« (med »Din forfar i Aarbogen: …« når sat),
   Fastgjorte slægter (fra fase 4), Redaktionen (kun redaktører).
2. Om appen og hjælp · Kilder og rettigheder.
3. Nederst: Log ud og version.

Ingen fane gentages i menuen. »Autoriseret våben« forsvinder (ordet blev droppet 13/11).

### Acceptkriterier fase 2

- Fem faner i den rigtige rækkefølge med Borg A og Skjold A.
- Tryk på Slægterne åbner arket over den aktuelle skærm; valg af Reventlow åbner `/slaegt/reventlow` med fanebjælken.
- Alle gamle mobiladresser i tabellen omdirigerer.
- Menuen har ingen dubletter af faner; Min side står øverst.
- Fanetitler og menu siger ikke »Reventlow« på årbogens niveau (forsidens hoved og topbjælke rettes i fase 3).
- At flytte fokus i slægtens stamtræ ændrer ikke Dit stamtræ, og omvendt.

## Fase 3 — Hjem (tegninger »Hjem A – øverst« og »Hjem A – scrollet«)

Oppefra:

1. **Hovedet, der folder sig sammen** (bevares fra i dag): DAF-logoet stort, »Danmarks Adels Aarbog«, guldstreg og én
   linje (»Slægterne, personerne og stederne fra bogen«). Når det er scrollet væk, står logo + navn i topbjælken.
   Ingen »Slægten Reventlow«, ingen tal, ingen »skift slægt« i hovedet.
2. ~~**Dagens blad**~~ — **fjernet 6/12 (projektejeren)**; »dagens person« er slået fra i strømmen som på web.
   Oprindeligt: ét kort i `surface-sunken` med kant `line-strong`. Etiket i `gold-ink`, portrætcirkel i
   `surface-raised` med `gold`-kant, navn i `ink`, livsdatoer i mono `ink-muted`, én linje tekst i `ink-secondary`.
   Valgt fra alle slægter.
3. **Dine slægter:** vandret række af kort med våben (eller forbogstav) og navn; sidste kort »Fastgør en slægt«
   åbner Slægterne-arket. Uden fastgjorte slægter: ét kort »Find dine slægter«. (Fastgørelse kommer i fase 4; indtil
   da vises Reventlow.)
4. **Strømmen** som i dag (`@daa/feed`). Citatkortet »Fra bogen« bliver `surface-sunken` med kant, citat i `ink`
   kursiv, kilde i mono `ink-muted`.

Hvert navn bærer sit eget mærke: DAA med DAA's logo, en slægt med sit våben.

### Acceptkriterier fase 3

- Hovedet folder sig sammen som i dag, men siger kun DAA; hverken hovedet eller topbjælken på Hjem viser
  »Slægten Reventlow«.
- Dagens blad og strømmen læser på tværs af slægter gennem dataadgangslaget (se »Tværgående krav«), ikke direkte mod
  `useStore().model`.
- Ingen store mørke flader på forsiden.
- Tallene om Reventlow står ikke på forsiden (de står på slægtens side).

## Fase 5 — Dit stamtræ (tegninger »Dit stamtræ – første gang« og »… med sti«)

- **Første gang:** »Hvem er du i Aarbogen?« med søgefelt og to knapper: »Det er mig« (`bordeaux`) og »Det er min
  forfar«. Teksten forklarer, at levende kun vises med samtykke, og at valget kan ændres under Min side.
  »Spring over – udforsk en slægts stamtræ« åbner Slægterne-arket. Aldrig et tomt træ.
- **Startpunkt:** dig, eller din valgte forfar. Under titlen: »fra [navn] ▾« til at skifte startpunkt (også for
  forskere, der vil starte i en anden person).
- **»Er vi i familie med …?«:** felt øverst med valgt person og ×. Svaret er et kort i `surface-sunken` med
  `bordeaux`-kant: etiket »JA · N LED« i `bordeaux`, slægtskabet i ord, og en linje om formodede led.
- **Stien** som lodret liste: prik + streg pr. led, etiket (HANS FAR, HANS SØN …), navn, livsdatoer. Den fælles ane
  har `gold`-prik og etiketten »FÆLLES ANE«. Et formodet led skrives »FORMODET« i etiketten og har stiplet streg
  (invariant 7: ordet bærer betydningen, ikke kun farven).
- Personsiden (»Hvordan er jeg i familie med X?«) og slægtens side (»Vis i Dit stamtræ«) åbner Dit stamtræ med stien
  (`/slaegtskab?a=<dig>&b=<id>`).
- Dit stamtræs fokus (opdelt i fase 2) får sit startpunkt fra »Det er mig« eller den valgte forfar; slægtens
  stamtræ starter ved slægtens start.

### Acceptkriterier fase 5

- Uden valgt person viser fanen valget, ikke et tomt træ.
- Med valgt person starter træet i personen, og »Er vi i familie med …?« tegner stien.
- Slægtens stamtræ og Dit stamtræ påvirker stadig ikke hinandens fokus (opdelt i fase 2).

## Fase 4 — Slægterne fra databasen (venter på #622 punkt 1)

- Slægtslisten læses fra `slaegt` i stedet for at være hårdkodet. Adgang tjekkes; en ny grant kræver en begrundet
  linje i `docs/decisions.md` (udgangspunkt `authenticated`, appen er kun for medlemmer).
- Fastgørelse med nål i arket: fastgjorte øverst, gemt på telefonen som bogmærkerne. Fastgjort = fyldt `bordeaux`
  nål og `aria-pressed="true"`.
- Slægtens side og dens skærme afgrænses pr. slægt (`person_slaegt_membership`, `lineage.slaegt_id`).
- **Din forbindelse** på slægtens side, trin 1 (»din plads i slægten«) og trin 3 (»Aarbogen viser ingen
  forbindelse«; aldrig »I er ikke i familie«). Kortet: `bordeaux-tint` med `bordeaux`-kant, link »Vis i Dit stamtræ ›«.
- Arket skal kunne trækkes op til hele skærmen.

## Fase 6 — Kort »her hvor jeg står« (afløst af `docs/superpowers/specs/2026-12-05-mobil-kort-design.md`, PE 5/12)

Tegning »Kort – her hvor jeg står«. Designets §8 gælder: placeringen sendes ikke til vores database; uden lov til
placering vises hele Danmark og knappen »Vis hvor jeg er«; filter »Alle slægter« + fastgjorte; ark nederst med »Nær
dig · [afstand]«, stedet og hvem i Aarbogen der var knyttet til det. Kun en del af stederne har koordinater (#602).

## Fase 7 — Din forbindelse trin 2

»Din tipoldemor Z var født af denne slægt« + »Vis min forbindelse«. Kræver koblinger mellem slægterne i data og
formentlig stisøgning på serveren (egen delspec med prod-ceremoni).

## Hvad rammer prod?

- Fase 2, 3 og 5: intet. Ren app-kode, og mobilen er ikke i prod.
- Fase 4: læsning af `slaegt` fra appen kan kræve en ny grant (se ovenfor).
- Fase 6 og 7: nye funktioner på serveren → egen delspec med prod-ceremoni.

## Tværgående krav

- **Dataadgang på tværs af slægter (designets §12a):** alt, der læser på tværs af slægter (Dagens blad, strømmen,
  Dit stamtræ, Kort, Søg, slægtslisten), går gennem ét lag, der kan skifte fra dagens helmodel til data pr. side
  (#622) uden at skærmene ændres. Ingen ny skærm læser direkte mod `useStore().model`. Nye serverfunktioner følger
  CLAUDE.md: `c1`-listen i `db-verify.sql`, udgangspunkt `authenticated`, inputlofter.
- **Designsystem:** kun værdier fra `packages/theme`; ingen tekst under 11 px; `gold` aldrig som tekstfarve
  (`gold-ink`); ingen store `surface-inverse`-flader på mobilen.
- **Tilgængelighed:** trykflader mindst 44 px; ark og menu kan lukkes uden gestus (Luk-knap, tilbageknap); status
  siges med ord, ikke kun farve.
- **Data:** usikre datoer som bogen skriver dem; usikkerhed skjules aldrig (invariant 5–7); levende efter invariant 8.

## Åbne punkter

1. **Tekster:** samlet gennemgang af formuleringerne i tegningerne.
2. **»Om appen og hjælp«:** indholdet er ikke skrevet.
3. **Slægtens kort som egen adresse** (`/slaegt/<slug>/kort` eller fortsat `besiddelser?visning=kort`): afgøres med
   kortdesignets spor 4.
