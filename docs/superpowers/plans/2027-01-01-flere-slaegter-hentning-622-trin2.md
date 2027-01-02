# Plan: slægtens side, kort og stamtræ henter kun deres egen slægt (#622 punkt 1b, trin 2)

> Design: [flere slægter: hent kun det, siden viser](../specs/2026-12-30-flere-slaegter-hentning-622-design.md). Bygger på [trin 1](2026-12-30-flere-slaegter-hentning-622-trin1.md), som er i prod
> (`docs/database-historik.md` §140). Opgaverne udføres én ad gangen med superpowers:executing-plans.

**Mål:** tre slags sider på hjemmesiden, slægtens side, slægtens kort og stamtræet, vises af én slægts data i stedet for at vente på hele registret. Læseren ser det samme som i dag, bare hurtigere.

**Ikke med:** forsiden (trin 3), søgning, personvælger, bogmærker og besiddelseslisten (trin 4), »Er vi i familie?« og »Slægtskab med dig« (trin 5), appen på telefonen (trin 6). De henter stadig alt,
indtil deres trin kommer. Ingen ændring i databasen.

**To PR'er,** så den svære del kan vurderes for sig:

1. **PR A** (opgave 1-6): udsnittet i klienten, slægtens side og kortet.
2. **PR B** (opgave 7-10): stamtræet, hvor en læser kan gå ud over udsnittets kant. Skrevet om 2/1-2027, fordi træet er lavet om til ét stort træ (`StortTrae.tsx`).

## Regler for alle opgaver

- Test først. Kun opdigtede data. Én commit pr. opgave, dansk Conventional Commit, `git add <filer>`.
- Alle læsere bruger udsnittet, også redaktøren (rettet 2/1-2027: hun er den eneste, der bruger siden nu, og databasen svarer hende med det, kun hun ser). Findes hele registret allerede i hukommelsen, bruges det.
- Kun når databasen ikke kender funktionen (`erUkendtFunktion`), hentes hele registret i stedet. Enhver anden fejl giver ét genforsøg og derefter »Prøv igen«.
- `null` fra databasen betyder »findes ikke« og er ikke en fejl.
- Et svar må aldrig nå en anden læser end den, det er hentet for: login og logout kasserer både gemte udsnit og svar på vej.
- `citat_tekst` i svaret må ikke bruges. #552 fjerner gæsters adgang til feltet.
- Startfilen højst 5 kB, appen højst 175 kB i højst 3 filer (`web/scripts/byg.test.mjs`). Ny kode, der ikke bruges ved start, lægges i en fil, der hentes ved behov.

## Aftalen

**`web/src/data/udsnit.ts`**

```ts
export type UdsnitModel = FamilieModel & {
  personerIUdsnit: ModelPerson[];          // ikke `persons`: så kan en funktion, der kræver hele registret, ikke få et udsnit
  slaegtIder: readonly string[];           // databasens `slaegter`; én ved opslag på en slægt
  ikkeHeltHentet: ReadonlySet<string>;     // kanten, kanoniske id'er
} & Pick<AppModel, 'loadGeo' | 'ufuldstaendig'>;
export type UdsnitNoegle = { slaegtId: string } | { personId: string };
export type UdsnitSvar = { udsnit: UdsnitModel } | { findesIkke: true } | { brugFuld: true };
export function hentUdsnit(sb: Sb, noegle: UdsnitNoegle): Promise<UdsnitSvar>;   // afviser ved andre fejl, efter ét genforsøg
export function slaegtsModel(m: UdsnitModel | Model, slaegtId: string): Model;   // kun slægtens egne i `persons`; det, siderne får
```

- Kaldet er et GET, `sb.rpc('public_slaegt_udsnit', { p_slaegt_id }, { get: true })`, så startfilens svar kan genbruges (`hentMedTidlige` ser kun på GET).
- De små fælles tabeller (linjer, skemaer, kilder, navneformer) hentes som i dag. `estate` hentes først, når kortet skal bruge den. Modellen bygges af `bygModel` med samme trin som i dag.
- En person er på kanten, når **alle** personens poster i udsnittet står i `kant`.

**`web/src/data/useUdsnit.ts`** følger `useKreds`: `{ tilstand, udsnit, langsomt, proevIgen, glem, saetGeo }`. Højst fire udsnit gemmes, lige så længe som en kreds. Et opslag på en person slår først op i de
gemte udsnit, hvor personen er med, **ikke er på kanten og har udsnittets slægt eller ingen**. De gemte kasseres ved login, logout, og når slægtslisten ændrer sig. Et udsnit med `ufuldstaendig` vises med den nuværende besked, men gemmes ikke, og
»Prøv igen« henter det forfra.

**Hvilken model en side får**

| Side | Nøgle |
|---|---|
| `/slaegt/<slug>` og `/slaegt/<slug>/kort` | slægten |
| `/slaegt/<slug>/stamtrae`, med eller uden `?fokus=` | slægten, til hele registret er hentet i baggrunden; derefter hele registret |
| `/stamtrae?fokus=<id>` uden slægt | hele registret, som i dag |
| alle andre sider | som i dag |

**Stamtræet begynder med slægten og får resten bagefter.** Træet tegnes af slægtens udsnit. Når det er vist, hentes hele registret i baggrunden, og siden skifter til det uden at flytte noget. Det gælder alle læsere.
Derfor er der højst ét udsnit ad gangen, og »kanten« betyder kun noget i de sekunder, resten er på vej.

Målt 2/1 på prøvekopien med gæstens data, alle 3.256 personer i de seks slægter som midte, udsnittet mod hele registret:

| Del af træet | Ens | Forskellen |
|---|---|---|
| Familie, hvor kortene står | 3.256 af 3.256 | ingen |
| Familie, alt på kortene | 3.242 af 3.256 | antal søskende hos en person, hvis forælder er på kanten |
| Slægt, tre led op | 3.228 af 3.256 | samme; i ét tilfælde flytter kortene sig også |
| Slægt, seks led op | 3.217 af 3.256 | samme; i syv tilfælde er der flere kort |
| Grene, »Følg fædrene/mødrene«, aner på flere steder | 3.256 af 3.256 | ingen |
| Familien i panelet til højre, og personens adresse i træet | 3.256 af 3.256 | ingen |
| Slægtskab mellem to i slægten | 9.000 af 9.000 par | ingen |
| **Aarbogens kolonner, ét skridt ned** | 3.900 af 3.929 | **24 af de 29 forskelle er hos personer, der ikke selv er på kanten** |

En person på kanten, eller med en forælder på kanten, stod bag hver eneste forskel i træet (0 uden), så mærkerne i opgave 7 dækker dem. I testdata kan også antallet af børn mangle, når et barnebarn selv er på kanten. I kolonnerne findes der ikke en lige så enkel regel, så de venter på hele registret.

**Det, der venter på resten.** Trykker læseren på noget af dette, før resten er der, står træet, med »Henter …« ved knappen eller personen, og handlingen udføres, når den er landet:

- Aarbogens kolonner og »I familie?«
- et valg eller en adresse med `?fokus=` på en person, der ikke er i `slaegtModel.persons` (slægtens egne og deres ægtefæller). `personerHer` er for bred: den har også indgifte familier, og med dem i midten mangler der kort

»Til dig« og »Det er mig« for en læser fra en anden slægt og »Senest set« fra andre slægter kommer frem, når resten lander. De sekunder uden er acceptable; de må bare ikke give en fejl eller glemme noget.

**Hvorfor hentes resten altid, og ikke kun ved behov?** Det er én regel i stedet for mange, og redaktøren skal bruge hele registret alligevel (personsiderne). Prisen er, at databasen leverer det samme som i dag plus
udsnittet; det er ventetiden, der bliver mindre, ikke arbejdet. Skal databasen aflastes, når der kommer gæster, kan betingelsen for baggrundshentningen gøres snævrere ét sted, for de handlinger, der kræver resten, er allerede
udpeget her.

Databasens felt `slaegter` bruges ikke til at vælge adresse: det kan rumme en slægt for meget (fem personer i testdata). `visesUnder` afgør det.

**Kan slægtslisten ikke hentes,** er der intet id at spørge med. Så hentes hele registret, og Reventlows sider virker som i dag.

## Steder, hvor fejlen ville være tavs

Typetjekket er prøvet med et udsnit i stedet for hele modellen: det stopper omkring 20 steder i `Folgesvend.tsx`, deriblandt kortstrømmen, stamtræet, panelet til højre, bogmærkesiden og besiddelserne. Disse fanger
det **ikke**. Hver har sin test i opgaven i parentes.

1. **Besiddelser uden for udsnittet.** Findes ejeren ikke i modellen, giver `besiddelsensSlaegter` standardslægten: alle Reventlows godser kunne stå på Reventlows side, og intet sige, at et Ahlefeldt-gods var
   placeret forkert (opgave 4).
2. **Antal ejere.** `antalEjere` springer ejere over, som modellen ikke har, og tallet bliver for lavt (opgave 4).
3. **»Det er mig«** i sidehovedet og i stamtræets »Start fra« forsvinder, når læserens egen person ikke er i udsnittet (opgave 5).
4. **En adresse med en person, udsnittet ikke har:** dagens kode forkaster id'et og sletter det af adressen. Det må først ske, når hele registret siger det samme (opgave 8).
5. **Bogmærker** slås op gennem modellens id'er. Et udsnit kender ikke alle; gemte id'er, det ikke kender, må hverken ændres eller slettes (opgave 5).
6. **»Senest set«** i »Start fra« springer personer over, som modellen ikke har (`synligeSenestSet`), så besøgte fra andre slægter mangler, til resten er hentet. De må ikke slettes af det gemte (opgave 8).
7. **Godsernes årstal på kortet.** `buildGeo` springer et ejerskab over, når ejeren ikke er i modellen, og godset kan forsvinde i en valgt periode (opgave 5).
8. **Antal søskende og børn:** knapperne er forkerte, når en forælder eller personen selv er på kanten (opgave 7).
9. **Skiftet til hele registret** må ikke flytte midten eller fjerne kort, lukke det, læseren har foldet ud, tømme »‹ Tilbage«, skifte startperson eller hente panelet igen (opgave 8).

---

## PR A: slægtens side og kortet

### Opgave 1: Mål før ændringen

**Filer:** `tools/udsnit-622/maal_sider.mjs`, tal i denne plan.

- [x] Skriv et måleprogram, der som gæst åbner slægtens side og stamtræet for Reventlow og Ahlefeldt i prod, hver side i en ny browser, og skriver antal kald, hentet mængde, tid til siden er klar og antal svar med
      `57014`. Ingen navne i udskriften. `--antal`, `--pause` og `--kun <side>`; standard er 3 åbninger pr. side med 2 s imellem.
- [x] Kør 100 åbninger af hver af de fire sider i roligt tempo, i bidder af højst et minut. Skriv tallene ind her. 30/12 var det 2 fejl af 24.
- [x] Commit: `test(web): mål slægtens side og stamtræet før udsnittene (#622)`

**Målt 1/1-2027** som gæst mod prod (main `488c2d70f`), 60 åbninger af hver side skiftevis over ca. 35 minutter. 60 og ikke 100, fordi en anden ændring i prod ventede, og afvisningerne var hyppige nok til at måle:

| Side | Klar, median | 90 % | Aldrig klar | Åbninger med `57014` | Kald | Hentet |
|---|---|---|---|---|---|---|
| Reventlow | 3,6 s | 4,2 s | 2 | 3 | 32 | 235 kB |
| Ahlefeldt | 4,0 s | 7,6 s | 6 | 18 | 27 | 229 kB |
| Reventlow, stamtræ | 3,6 s | 4,7 s | 4 | 8 | 28 | 209 kB |
| Ahlefeldt, stamtræ | 3,5 s | 4,2 s | 3 | 7 | 27 | 212 kB |

I alt 36 af 240 åbninger (15 %) fik mindst ét kald afvist, og 15 (6 %) viste ikke siden inden for 20 sekunder. Afvisningerne kom i klumper: 1 i anden fjerdedel af målingen, 19 i tredje.

**Efter del 1 (PR #1034), målt 2/1-2027.** Først de samme fire sider som ovenfor, 60 åbninger af hver:

| Side | Typisk klar | 90 % | Aldrig klar (20 s) | Åbninger med `57014` | Data |
|---|---|---|---|---|---|
| Reventlow | 2,5 s | 4,5 s | 4 | 12 | 137 kB |
| Ahlefeldt | 2,5 s | 7,6 s | 2 | 16 | 127 kB |
| Reventlow, stamtræ | 3,6 s | 7,5 s | 9 | 24 | 211 kB |
| Ahlefeldt, stamtræ | 3,5 s | 7,3 s | 3 | 8 | 212 kB |

Stamtræet er ikke ændret, men fik også flere afvisninger end før. Databasens travlhed svinger altså for meget til at sammenligne afvisninger fra to tidspunkter. Derfor blev den gamle (main `5eff8f632`) og den nye udgave
åbnet skiftevis, 30 gange hver pr. side:

| Side og udgave | Typisk klar | 90 % | Aldrig klar | Åbninger med `57014` |
|---|---|---|---|---|
| Reventlow, gammel | 2,9 s | 6,9 s | 5 | 8 |
| Reventlow, ny | 2,3 s | 5,9 s | 2 | 5 |
| Ahlefeldt, gammel | 3,3 s | 6,9 s | 1 | 4 |
| Ahlefeldt, ny | 1,8 s | 7,4 s | 2 | 6 |

Ny udgave var hurtigst i 46 af 60 par, typisk med ca. 1 sekund. **Afvisningerne er ikke blevet sjældnere:** 11 af 60 åbninger mod 12 af 60. Det er nu mest `public_slaegt_udsnit` selv, der rammer grænsen på 3 sekunder (14 af 22
afviste kald). Målet om ingen `57014` er ikke nået, og del 2 kan ikke ventes at nå det alene. Mål fremover altid gammel og ny skiftevis.

**Hvorfor databasen stadig afviser kald (undersøgt 2/1-2027, kun læsning):**

- *Målt:* ét kald af `public_slaegt_udsnit` ad gangen gik godt 14 af 14 gange (0,7-1,3 s). To eller tre samtidige gik godt, indtil alle på én gang hang i 2-3 s og derefter var hurtige igen. Det sker uden hjemmesiden og uden andre brugere.
- *Målt:* under udfaldene ventede ingen forespørgsel på lås, disk eller netværk. En ren regneopgave ved siden af gik i normalt tempo ved et udfald, men blev op til 15 gange langsommere, når en hel side blev hentet direkte.
- *Målt:* efter en pause åbnes alle 10 forbindelser på ny i samme øjeblik, når næste besøgende kommer. De første sidefulde er langsommere.
- *Målt:* er `/api/forside-data` ikke gemt (fx lige efter en udgivelse), tager den 10,8 s at bygge, og siden laver ca. 50 kald i stedet for 25.
- *Sandsynligt, ikke bevist:* maskinen mangler hukommelse (224 MB er sat af til databasens egen cache på den mindste størrelse). Supabases egen side over hukommelse og swap kan af- eller bekræfte det.

### Opgave 2: Udsnittet som model

**Filer:** opret `web/src/data/udsnit.ts`; prøv i `web/src/data/__tests__/udsnit622.test.ts` (databasens egne svar i `tests/fixtures/udsnit-622.json`) og `web/src/data/__tests__/udsnit.test.ts`;
registrér `public_slaegt_udsnit` som `web('appen følger i #622 punkt 1b, trin 6')` i `packages/core/src/__tests__/paritet.test.ts`.

- [ ] Test: for hver slægt i testdata er `slaegtsModel(udsnit, id)` lig `modelForSlaegt(heleModellen, id)` i personer, rækkefølge, linjer og slægtsnavn.
- [ ] Test: en samlet person med én post i kernen og én på kanten er **ikke** i `ikkeHeltHentet`.
- [ ] Test af `hentUdsnit`: `null` → `findesIkke`; ukendt funktion → `brugFuld`; `57014` to gange → afvist efter præcis to kald; `57014` og så svar → udsnit; ukendt `version` → `brugFuld`.
- [ ] Typetest (`// @ts-expect-error`): `loadModel`s brugere, fx `buildFeed` og `SoegView`, kan ikke få en `UdsnitModel`.
- [ ] Skriv koden. `npm run test -w web`, `npm run test -w @daa/core`, `npx tsc --noEmit`. Commit: `feat(web): en slægts udsnit som model (#622)`

### Opgave 3: Hook og valg af model

**Filer:** opret `web/src/data/useUdsnit.ts` og `web/src/data/__tests__/useUdsnit.test.tsx`; ret `web/src/Folgesvend.tsx`.

- [ ] Test hooken: samme slægt igen henter ikke; femte slægt skubber den ældste ud; svar efter `glem()` kasseres; første svar vinder efter »Prøv igen«; `harModel` giver tilstanden `fuld` uden kald.
- [ ] Test i `Folgesvend`: slægtens side kalder `public_slaegt_udsnit` én gang og `public_slaegt_personer` ingen gange. Derfra til forsiden hentes hele registret, og tilbage igen uden nyt kald.
- [ ] Test: log ind, mens udsnittet er på vej. Gæstens svar vises aldrig, og der hentes igen.
- [ ] Test: slægten findes ikke for læseren (`null`) → samme »Findes ikke«-side som i dag.
- [ ] Test: slægtslisten fejler → Reventlows side vises med hele registret, ikke »Henter …« for altid. To hurtige skift af slægt → kun det sidste vises.
- [ ] Indfør ét sted, der svarer på »hvilken model bruger denne side«, og lad alle disse læse derfra: `sideModel`, `slaegtModel`, `personerHer`, `feedModel`, `linjeList`, `canon`, `geoHer`, `kortModel`, `estatesVist`,
      `estatesHer`, `backName`, `aboutId` og `arms`. **`modelSynlig` skal være falsk på et udsnit,** ellers hentes hele registret alligevel; fejlskærm, langsom-besked og `UfuldstaendigBesked` får udsnittets
      egne tilstande. `glemAlt` kalder `udsnit.glem()`.
- [ ] Commit: `feat(web): slægtens side bruger slægtens udsnit (#622)`

### Opgave 4: Besiddelsernes slægt og ejertal

**Filer:** `web/src/data/public.ts` (`fetchBesiddelseSlaegter`), `packages/core/src/slaegtsvisning.ts`, `web/src/Folgesvend.tsx`, paritetslisten.

Målt som gæst i prod 1/1: 435 besiddelser. 251 hører til Reventlow, ingen til andre slægter, og **184 har ingen kendt ejer.** De 184 vises i dag på Reventlows sider. Designet siger, at »ved ikke« ikke skal blive til
Reventlow. Gennemføres det, falder tallet på Reventlows side fra 435 til 251. **Her ændres det ikke:** en besiddelse med `slaegter: []` bliver stående hos Reventlow som i dag. Om de skal flyttes, er projektejerens valg og hører til
trin 4, der bygger besiddelseslisten om.

- [ ] `fetchBesiddelseSlaegter(): Promise<Map<string, string[]>>` kalder `public_besiddelse_slaegter` og kører sammen med `fetchEstates`.
- [ ] `besiddelsensSlaegter` får databasens svar som valgfri parameter og bruger det, når det er givet. Kun `[]` giver standardslægten; **mangler godset i svaret, udelades det med en advarsel i konsollen.**
- [ ] Test: med Ahlefeldts udsnit står et Reventlow-gods ikke hos Ahlefeldt, et Ahlefeldt-gods ikke hos Reventlow, og et gods uden ejer hos Reventlow. Samme resultat som med hele registret for alle godser i testdata.
- [ ] Ejertallet vises kun, når alle godsets `ejerIds` findes i modellen; ellers er `ownerCount` 0, som kortene allerede viser uden tal. Test begge, og at tallet er uændret for alle Reventlows godser i testdata.
- [ ] Fejler kaldet, vises besiddelserne med den nuværende fejltekst og »Prøv igen«, ikke som »ingen«.
- [ ] Commit: `feat(web): besiddelsernes slægt kommer fra databasen (#622)`

### Opgave 5: »Det er mig«, bogmærker og kortet

**Filer:** opret `web/src/data/useMig.ts`; ret `web/src/Folgesvend.tsx`, `web/src/components/StartFra.tsx`, `web/src/data/udsnit.ts` (`loadGeo`).

- [ ] `useMig(meId, model)`: `{ id, navn } | null`. Er personen i den viste model, bruges den; ellers hentes personens kreds én gang. Svarer kredsen `brugFuld`, hentes kun navnet fra `person` med læserens rettigheder. En fejl giver `null` uden at stoppe siden. Nulstilles ved login og logout.
- [ ] Test: »Mig« er en Reventlow, siden er Ahlefeldts. Knappen i sidehovedet og »★ Mig« i »Start fra« er der med det rigtige navn.
- [ ] `useBookmarks` får det viste udsnits `canonicalIdById`. Test: to gemte bogmærker, hvoraf det ene er uden for udsnittet; efter besøg på slægtens side er begge stadig gemt uændret. Et bogmærke på en anden post for
      samme person vises som gemt og kan fjernes.
- [ ] Kortet: `loadGeo` for et udsnit bruger `hentSlaegtGeo`. Test, at punkterne for slægten er de samme som med hele registret (`slaegtensGeo`), også godsernes nåle og deres
      `aar`, undtagen når en ejer mangler i udsnittet: da er `aarUfuldstaendig` sand, så godset ikke forsvinder i en valgt periode. Føj et gods med ejere fra to slægter til testen.
- [ ] Commit: `feat(web): dig selv, bogmærker og kort virker på slægtens udsnit (#622)`

### Opgave 6: Startfilen, e2e og måling

**Filer:** `web/src/data/tidligeKald.ts` og dens test, `web/e2e/fixtures.ts`, `web/e2e/slaegtens-udsnit.spec.ts`, `web/scripts/byg.test.mjs` kun hvis en ny sidefil skal kendes.

Startfilen kender adressens navn for slægten, ikke dens id. Derfor sendes slægtslisten først, og når den er landet, sendes udsnittet for det fundne id. Det koster én tur til serveren, men kun en lille tabel. Id'et skrives
ikke i koden.

Startfilen kender kun Reventlow. En anden slægts adresse er dér `slaegtVenter`, uanset om det er siden, kortet eller træet. Den skal derfor selv læse undersiden af adressen. Den læser en kopi af svaret (`clone`), så
appen stadig kan bruge slægtslisten. Appen kan nå at spørge om udsnittet, før startfilen har sendt det; derfor registreres det ventede svar, så snart slægtslisten er sendt, og appen venter på det.

- [ ] Test, at siderne `about` og `kort` sender de små tabeller, slægtslisten, `public_slaegt_udsnit?p_slaegt_id=<id>` og besiddelsernes slægter, men hverken `public_slaegt_personer`, `public_slaegt_familier` eller
      `public_person_source_coordinates_samlet`. De andre sider sender det samme som nu. Adresserne skal være appens egne, tegn for tegn (den eksisterende test udvides).
- [ ] Test det samme for en slægt, startfilen ikke kender, og at udsnittet hentes præcis én gang, også når appen er hurtigst.
- [ ] Test: slægten findes ikke i listen → intet udsnit hentes. En redaktørs login får sit eget svar (rettet 2/1).
- [ ] e2e som gæst: slægtens side og kort for to slægter, med optælling af kald; funktionen mangler (`PGRST202`) → siden virker med hele registret; `57014` to gange → »Prøv igen« virker.
- [ ] Alt grønt: `npm run test -w web`, `-w @daa/core`, `-w @daa/feed`, `npx tsc --noEmit`, lint, `npm run build -w web`, `node --test web/scripts/byg.test.mjs`, og lokalt `CI=1 PLAYWRIGHT_PORT=5293 npx playwright test`.
- [ ] Prøveudgave (`git push origin HEAD:preview/622-trin2a`): sammenlign slægtens side og kort med den nuværende for alle seks slægter, som gæst. Antal personer, linjer, besiddelser og kortpunkter skal være ens.
- [ ] PR A `[MÅ MERGES]` med »mobil: følger i #622 punkt 1b, trin 6«. Skriv i den, at skiftet fra slægtens side til
      stamtræet henter hele registret første gang, indtil PR B er ude; det er langsommere end i dag. Uafhængigt review (Opus, high). Efter merge: mål igen med programmet fra opgave 1. **Stop, og vis tallene, før PR B.**

---

## PR B: stamtræet

### Opgave 7: Træet ved, hvem der ikke er hentet helt

**Filer:** `packages/core/src/types.ts` (`FamilieModel.ikkeHeltHentet?: ReadonlySet<string>`; udsnittet har allerede feltet), `stortTrae.ts` og dens tests, `tests/sql/fixtures/udsnit-622-data.sql`.

- [x] Testdata har allerede begge tilfælde (midte 920002, kortet 920008; midte 920004, kortet 920014), så intet blev føjet til.
- [x] Test over begge filer, for hver person i `slaegtModel.persons` som midte, i fire opsætninger (Familie; Familie på smal skærm; Slægt med tre og med seks led), også med børn og søskende foldet ud: træet af udsnittet er lig træet af hele
      registret, bortset fra det, mærkerne dækker. Testen skal ramme mindst ét af hvert mærke og fejle, når et af dem fjernes.
- [x] Et antal, der ikke kendes, er `undefined`, og så er der ingen foldeknap: `soeskende`, når en af personens forældre er i `ikkeHeltHentet`, og `boern`, når personen selv er. Bygget uden særskilte mærker
      (`soeskendeUkendt`/`boernUkendt`), som planen først havde. Søskende, der står som kort ved midten, bliver stående.
- [x] Test, at alt er uændret, når feltet ikke er sat. Mobilen bruger `byggFokusRaekker` og `tree.ts`, som ikke ændres.
- [x] Commit: `feat(core): stamtræet ved, hvem der ikke er hentet helt (#622)`

### Opgave 8: Stamtræet begynder med slægten

**Filer:** `web/src/Folgesvend.tsx`, `web/src/components/TreeView.tsx`, `StortTrae.tsx`, ny test `web/src/__tests__/Folgesvend.traeUdsnit.test.tsx`.

**Skiftet**

- [x] `udsnitsside` gælder også `tree`, når adressen har en slægt. På stamtræet er `udsnit` null, så snart `model` findes, og `modelSynlig` regnes af det, så beskeden om manglende oplysninger virker efter skiftet. `useUdsnit` selv bliver
      ved det viste udsnit, og det skal slægtens side og kort fortsat gøre.
- [x] Én `traeModel` (`model ?? udsnittets`). Den erstatter `model` i: linjefilteret, andre navne til søgningen, `traePath`, `backName`, effekten, der følger adressen, `TreeView`, `StartFra` og panelet til højre. Typetjekket fanger dem ikke,
      for `null` er tilladt dér. Hver skal ses virke i en test, før resten lander.
- [x] `modelIBaggrund` er også sand for stamtræet, for alle roller, når træet er vist, og panelets biografi er hentet eller panelet er lukket. Aldrig samtidig med udsnittets eget kald.
- [x] Besiddelsernes slægter (`public_besiddelse_slaegter`) hentes kun til slægtens side og kort, ikke til stamtræet, og stamtræet viser ikke deres fejl.
- [x] Test for gæst, medlem og redaktør: ét `public_slaegt_udsnit`, træet vises, derefter ét `loadModel`. Med en ikke-udgivet slægt for redaktøren.
- [x] Test skiftet med en `loadModel`, der holdes tilbage: fold søskende ud, vælg en anden person, skift til Slægt, flyt træet, og lad så resten lande. Midten, udsnittet af fladen, valgt person, »‹ Tilbage« og adresse er uændrede, intet
      kort forsvinder (der må komme flere), og panelets detaljer hentes ikke igen, heller ikke efter mere end ti sekunder som redaktør. Det kræver, at effekten bag panelet følger indholdet af `fokusMedlemmer` og `udgaveKontekst`, ikke objekterne. Derefter virker »‹ Tilbage« gennem alle skridt.
- [x] Test uden `?fokus=`: startpersonen er den samme før og efter skiftet, også når læserens egen person er i en anden slægt.
- [x] Test med »Bogmærker« valgt i træets søgning: listen og knappen bliver stående under skiftet. I dag tømmes bogmærkerne, når id-kortet skifter; behold de viste, til de nye er hentet, men aldrig på tværs af login og logout.
- [x] Udsnit, der ikke findes (`null`), fejler eller giver `brugFuld`: som på slægtens side. Et `brugFuld` henter kun hele registret én gang.

**Det, der venter på resten**

- [x] `Folgesvend` holder på den ventende handling som data, ikke som en funktion, der ville bruge den gamle model: `Ventende` i `web/src/data/traeResten.ts`. Aarbogen og adressen er ikke med: siden ved af sig selv, at de venter. Højst én; en ny erstatter den. Den
      udføres efter den første tegning med hele registret og glemmes ved et nyt valg, en ny side, login og logout. Test hver af de fire.
- [x] Porten ligger, før noget ændres: i `StortTrae` før `egetValg`, `gem` og `onNoter`, også i `aabnGren` og `visVeje`, som selv vælger en person bagefter; i `TreeView` før skiftet til Aarbogen. »Senest set« noteres først, når handlingen udføres.
- [x] Aarbogen og »I familie?« fra træet; et kort på kanten; en indgiftet fra en anden slægt. Hver har en test, hvor svaret er det samme som med hele registret fra start.
- [x] `?fokus=` på en person uden for `slaegtModel.persons`, også på kanten, og et gammelt id: vises et træ allerede, bliver det stående med »Henter …« (ellers fjernes `StortTrae`, og »‹ Tilbage« er tabt); ellers siger siden »Henter …«. Adressen røres ikke, og den nuværende nødløsning (startpersonen) gælder først, når heller ikke hele registret har personen.
- [x] Fejler hentningen i baggrunden, siger siden intet, og træet kan stadig bruges. Trykker læseren derefter på noget, der kræver resten, hentes igen, og en ny fejl vises med »Prøv igen« ved handlingen, ikke som en fejlside.
- [x] »I familie?« siger aldrig »ingen forbindelse« af et udsnit.
- [x] »Senest set« fra en anden slægt kommer frem, når resten lander, og det gemte er uændret imens.
- [x] Træets søgning og linjefilter giver de samme fund før og efter skiftet.
- [x] Commit: `feat(web): stamtræet begynder med slægten (#622)`

### Opgave 9: Startfilen og e2e for stamtræet

- [x] `tidligeKald.ts`: `tree` med slægt sender udsnittet og de små fælles tabeller, men ikke besiddelsernes slægter; uden slægt som i dag. Kaldene låses med test, og startfilen holder sig under 5 kB.
- [x] e2e med et langsomt svar på hele registret: træet kan bruges, mens der ventes; Aarbogen og »I familie?« venter og svarer rigtigt; en ægtefælle fra en anden slægt og tilbage; tastatur og skærmlæsertekst på »Henter …«; smal skærm.
- [x] e2e som redaktør med en ikke-udgivet slægt.
- [x] Commit: `test(web): stamtræet på tværs af slægter (#622)`

### Opgave 10: Samlet kontrol

- [x] Alle web- og core-tests, `tsc`, byggetesten, `test-udsnit-622.sh` og alle e2e. Kør ikke web-testene i to dele samtidig med e2e; det gav seks falske fejl 2/1.
- [x] Gentag målingen ovenfor på en lokal kopi, og kræv 0 forskelle uden mærke. 2/1, den færdige kode, gæstens data: 3.236 personer i seks slægter som midte i fire opsætninger, 111.962 kort: 0 mangler, 0 for meget, 0 forkerte antal, 0 flyttet; 295 antal vises først, når resten er hentet.
- [x] PR B `[MÅ MERGES]` med mobil-linje og uafhængigt review (Opus, high), særligt om skiftet og den ventende handling.
- [ ] Når databasen er fri: prøveudgave, og gennemgå mindst ti skift mellem slægter som gæst og som redaktør. Mål åbningen af træet for Reventlow og Ahlefeldt, gammel og ny skiftevis, til træet er tegnet.
- [ ] Efter merge: 100 åbninger af hver af de fire sider. Skriv tallene i #622, `docs/changelog.md` og her, og opdatér `docs/decisions.md` 2026-12-25 om, hvad der stadig venter.

**Efter del 2 (PR #1055), målt 2/1-2027** i prod som gæst, den gamle (main `97dc17fc2`) og den nye udgave (`4b7a63fa9`) åbnet skiftevis, 12 gange hver pr. træ, mens Mac'en var vågen:

| Stamtræ og udgave | Typisk klar | 75 % | Aldrig klar (20 s) | Åbninger med `57014` | Alt hentet |
|---|---|---|---|---|---|
| Ahlefeldt, gammel | 2,9 s | 3,3 s | 1 | 1 | 3,9 s |
| Ahlefeldt, ny | 1,8 s | 2,3 s | 0 | 4 | 5,3 s |
| Reventlow, gammel | 2,9 s | 3,4 s | 3 | 4 | 4,0 s |
| Reventlow, ny | 1,8 s | 3,4 s | 0 | 3 | 5,2 s |

Afvisninger i baggrunden skjuler ikke længere træet. Prisen er, at hele registret lander 1,2-1,4 s senere. 12 åbninger er for få til at sammenligne sjældne fejl sikkert. En første måling samme dag gav samme retning, men er kasseret, fordi
Mac'en sov undervejs (`pmset -g log`); brug `caffeinate -is`, og hold låget åbent. Som redaktør er der ikke målt: det kræver projektejerens login.

### De tunge kald: undersøgt 2/1-2027, intet bygget

- **Efter hinanden i stedet for samtidig** (`public_slaegt_personer`, `public_slaegt_familier`, koordinaterne): Ahlefeldts træ i prod som gæst, skiftevis, 50 åbninger af hver. Et af kaldene blev afvist (`57014`) i 1 åbning mod 7. Det peger på,
  at det hjælper, men er ikke sikkert (p = 0,06). Prisen: hele registret er hentet efter 6,5 s mod 4,9. `public_slaegt_udsnit` blev afvist 3-4 gange i begge udgaver; det påvirkes ikke.
- **Hvorfor kaldet er så tæt på gæsternes grænse på 3 s:** `public_slaegt_familier` tager 1,9 s i prod helt alene. RLS prøver personens synlighed for hver række og ikke for hver person. Overslag på kopien med én prøve pr. person: familierækker
  og `samme_som` på ca. 60 ms, mod 125-145 ms for hele kaldet i dag, og præcis samme svar (5.378 og 828 rækker). Det kræver en databaseændring med samme slags grundlag som `public_slaegt_udsnit`.
- **Kun gæster betaler.** Som redaktør tager kaldet 16 ms på kopien mod ca. 130 som gæst, for rollen prøves først. Derfor er hverken rækkefølgen eller databaseændringen bygget nu. Tag databaseændringen først, når siden får gæster, og mål igen.
- **Lige efter en udgivelse** mangler `/api/forside-data`. Den tog 14 s at bygge, og imens henter slægtens side selv de samme data i over 17 s med fem afvisninger. Den direkte hentning fortsætter også, når filen er kommet (`FeedStreamView.tsx`).

## Færdigt, når

- [ ] 100 rolige åbninger af hver af de fire sider: ikke flere, der aldrig bliver klar, end med den gamle udgave, målt skiftevis. `57014` i baggrundshentningen tælles og skrives ned; den må ikke kunne ses. Årsagen (flere tunge kald på samme tid) får sin egen ændring.
- [ ] Stamtræet vises hurtigere end i dag, også for redaktøren, målt skiftevis.
- [ ] En slægts side eller stamtræ venter ikke på hele registrets personer, og hver slægt i testdata viser præcis det samme som før.
- [ ] Et login- eller logout-skift viser aldrig den tidligere læsers udsnit.
- [ ] Ahlefeldts træ (2.073 poster) vises inden for designets 3,5 s.

## Givet videre til trin 4

**Prøven med 20.000 opdigtede personer** hører til her: først når trin 4 og 5 er færdige, kan hentningen af hele registret i baggrunden undværes, og indtil da ville den afgøre resultatet.

**Navnelisten tog 0,4-1,4 s pr. del i prod.** Alle opslag er 4-5 gange langsommere dér end på kopien, så det er ikke kun den. Men den er den dyreste, fordi del 0 prøver synligheden af de samme personer flere gange. Trin 4
begynder med at prøve hver person én gang, som slægtsudsnittet gør, og måle igen. Før det må ingen side vente på den. Trin 2 bruger den ikke.

## Review Focus

Det, der mest sandsynligt rammer en læser, og hvor det er prøvet:

1. Resten lander, mens læseren bruger træet: intet må flytte sig eller lukke (opgave 8).
2. Et gammelt link til en person, der har skiftet id eller står uden for slægten (opgave 8).
3. Login midt i hentningen (opgave 3).
4. Langsomt net: skift af slægt to gange hurtigt efter hinanden; kun det sidste valg må vises (opgave 3, samme generationstæller).
5. Databasen er travl: siden siger det og kan prøves igen; den henter ikke det større svar (opgave 2 og 6).
