# Plan: slægtens side, kort og stamtræ henter kun deres egen slægt (#622 punkt 1b, trin 2)

> Design: [flere slægter: hent kun det, siden viser](../specs/2026-12-30-flere-slaegter-hentning-622-design.md). Bygger på [trin 1](2026-12-30-flere-slaegter-hentning-622-trin1.md), som er i prod
> (`docs/database-historik.md` §140). Opgaverne udføres én ad gangen med superpowers:executing-plans.

**Mål:** tre slags sider på hjemmesiden, slægtens side, slægtens kort og stamtræet, henter én slægt i stedet for hele registret. Læseren ser det samme som i dag, bare hurtigere.

**Ikke med:** forsiden (trin 3), søgning, personvælger, bogmærker og besiddelseslisten (trin 4), »Er vi i familie?« og »Slægtskab med dig« (trin 5), appen på telefonen (trin 6). De henter stadig alt,
indtil deres trin kommer. Ingen ændring i databasen.

**To PR'er,** så den svære del kan vurderes for sig:

1. **PR A** (opgave 1-6): udsnittet i klienten, slægtens side og kortet.
2. **PR B** (opgave 7-10): stamtræet, hvor en læser kan gå ud over udsnittets kant.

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
| `/slaegt/<slug>/stamtrae`, med eller uden `?fokus=` | **to udsnit**, se nedenfor |
| `/stamtrae?fokus=<id>` uden slægt | personen, for at finde slægten. Giver `visesUnder` på udsnittet præcis én slægt, erstattes adressen med slægtens. Ellers hentes hele registret som i dag, indtil trin 4; det gælder ca. 20 personer |
| alle andre sider | som i dag |

**Stamtræet har to udsnit, som oftest er det samme:**

- **Sidens:** slægten i adressen. Det styrer slægtsbjælken, søgningen, linjefiltret, »Start fra« og, hvem der er »her«.
- **Fokus':** det, træet og panelet til højre tegnes af. Det er sidens, når personen er i kernen og enten har sidens slægt eller ingen. Ellers er det personens eget. Det er nødvendigt, fordi listerne over mulige forældre
  og børn (`unknownParentRing`, `unknownChildSection`) læser alle i linjen, og et udsnit kun har hele linjer for sin egen slægt. Træet får alle udsnittets personer i `persons`, ikke kun slægtens egne.

**Kolonnerne tegnes af ankerets udsnit,** ikke fokus', til der vælges et nyt anker: ankeret bliver stående, mens hvert valg flytter fokus, og i fokus' udsnit kan ankeret mangle eller stå på kanten. Kun visningen »Fokus« og
panelet følger fokus. En person på kanten eller fra en anden slægt får i kolonnerne »Vis flere«, som gør hende til anker.

**Id'er og links:** `canon` slår op i fokus' udsnit og derefter i sidens. Det samlede id-kort går også til `useBookmarks` og skal være memoiseret, ellers hentes bogmærkerne ved hver tegning. `traeSlug` får fokus' udsnit
som model og sidens personer som »her«. »Viser <navn>« i `StartFra` tager navnet fra fokus' udsnit.

Databasens felt `slaegter` bruges ikke til at vælge adresse: det kan rumme en slægt for meget (fem personer i testdata). `visesUnder` afgør det.

**Kan slægtslisten ikke hentes,** er der intet id at spørge med. Så hentes hele registret, og Reventlows sider virker som i dag.

## Steder, hvor fejlen ville være tavs

Typetjekket er prøvet med et udsnit i stedet for hele modellen: det stopper omkring 20 steder i `Folgesvend.tsx`, deriblandt kortstrømmen, stamtræet, panelet til højre, bogmærkesiden og besiddelserne. Disse fanger
det **ikke**. Hver har sin test i opgaven i parentes.

1. **Besiddelser uden for udsnittet.** Findes ejeren ikke i modellen, giver `besiddelsensSlaegter` standardslægten: alle Reventlows godser kunne stå på Reventlows side, og intet sige, at et Ahlefeldt-gods var
   placeret forkert (opgave 4).
2. **Antal ejere.** `antalEjere` springer ejere over, som modellen ikke har, og tallet bliver for lavt (opgave 4).
3. **»Det er mig«** i sidehovedet og i stamtræets »Start fra« forsvinder, når læserens egen person ikke er i udsnittet (opgave 5).
4. **Links til stamtræet** for en person på kanten uden egen slægt: `traeSlug` regner slægten af familien, som dér er ufuldstændig (opgave 8).
5. **Bogmærker** slås op gennem modellens id'er. Et udsnit kender ikke alle; gemte id'er, det ikke kender, må hverken ændres eller slettes (opgave 5).
6. **»Senest set«** i »Start fra« springer personer over, som modellen ikke har (`synligeSenestSet`), så besøgte fra andre slægter forsvinder (opgave 8).
7. **Godsernes årstal på kortet.** `buildGeo` springer et ejerskab over, når ejeren ikke er i modellen, og godset kan forsvinde i en valgt periode (opgave 5).
8. **Søskende i kernen:** »3 søskende«, »Søskende 1 af 3« og »Ingen søskende registreret endnu« er forkerte, når en forælder er på kanten (opgave 7 og 8).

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

- [ ] Test hooken: samme slægt igen henter ikke; femte slægt skubber den ældste ud; svar efter `glem()` kasseres; første svar vinder efter »Prøv igen«; redaktør og `harModel` giver tilstanden `fuld` uden kald.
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
- [ ] Test: slægten findes ikke i listen → intet udsnit hentes. Hører loginet til en redaktør, kasseres svaret, og hele registret hentes som i dag.
- [ ] e2e som gæst: slægtens side og kort for to slægter, med optælling af kald; funktionen mangler (`PGRST202`) → siden virker med hele registret; `57014` to gange → »Prøv igen« virker.
- [ ] Alt grønt: `npm run test -w web`, `-w @daa/core`, `-w @daa/feed`, `npx tsc --noEmit`, lint, `npm run build -w web`, `node --test web/scripts/byg.test.mjs`, og lokalt `CI=1 PLAYWRIGHT_PORT=5293 npx playwright test`.
- [ ] Prøveudgave (`git push origin HEAD:preview/622-trin2a`): sammenlign slægtens side og kort med den nuværende for alle seks slægter, som gæst. Antal personer, linjer, besiddelser og kortpunkter skal være ens.
- [ ] PR A `[MÅ MERGES]` med »mobil: følger i #622 punkt 1b, trin 6«. Skriv i den, at skiftet fra slægtens side til
      stamtræet henter hele registret første gang, indtil PR B er ude; det er langsommere end i dag. Uafhængigt review (Opus, high). Efter merge: mål igen med programmet fra opgave 1. **Stop, og vis tallene, før PR B.**

---

## PR B: stamtræet

### Opgave 7: Kanten i de fælles regler

**Filer:** `packages/core/src/types.ts` (`FamilieModel.ikkeHeltHentet?: ReadonlySet<string>`), `fokusTrae.ts`, `tree.ts`, deres tests.

For en person på kanten ved vi ikke, om der er flere ægtefæller, børn eller søskende. Anerne er altid hele.

- [ ] `FokusRaekker` får `soeskendeMangler: boolean`: sand, når en af de viste forældre er på kanten. Test med en mor fra en anden slægt, som har børn med en anden mand.
- [ ] `buildBidirectionalColumns`: en person på kanten foldes ikke ud nedad, og kolonnen får mærket `mangler: true` for hende. Opad er uændret. Test begge.
- [ ] Test, at alt er uændret, når feltet ikke er sat: mobilen, personsiden og redaktionen bruger samme kode.
- [ ] Test over hele `udsnit-622.json`: for hver person i kernen er rækkerne lig hele registrets, bortset fra søskende, hvor `soeskendeMangler` er sand. **Mangler der en søskende, og er mærket falsk, fejler testen.**
      I dag mangler ingen i testdata, så testen siger intet. Føj derfor en mor på kanten med børn af en anden mand, uden for udsnittet, til `udsnit-622-data.sql`, lav filen igen, og kræv, at mindst ét tilfælde rammes.
- [ ] Commit: `feat(core): stamtræet ved, hvem der ikke er hentet helt (#622)`

### Opgave 8: Stamtræet på udsnittet

**Filer:** `web/src/Folgesvend.tsx`, `web/src/components/TreeView.tsx`, `FokusTrae.tsx`, `packages/core/src/slaegtsvisning.ts` (`traeSlug`).

- [ ] **Et fokus er aldrig på kanten.** Vælges en person på kanten, hentes personens eget udsnit først. Imens bliver træet stående med »Henter …« ved personen, og adressen skifter først, når svaret er der.
      Fejler det, bliver fokus, hvor det var, med »Prøv igen«.
- [ ] Kolonnerne over en slægtsgrænse, begge veje: fra en mand over hans datter til hendes barn i en anden slægt, og tilbage. Kolonnerne bliver stående, til et nyt anker vælges. Føj personerne til testdata; de nuværende
      18 skift af den slags knækker ikke, og testen skal først ses fejle.
- [ ] Test `canon` med en kopi, som kun fokus' udsnit kender, og at bogmærkerne ikke hentes igen ved et nyt fokus.
- [ ] »Vis flere« ved ufuldstændige søskende og i kolonner fører til den person på kanten, der mangler familie. Ordet »ingen« og et antal børn vises aldrig for en person på kanten.
      Er `soeskendeMangler` sand, står der »Søskende« uden antal, pilene har ingen »1 af 3«, og »Ingen søskende registreret endnu« erstattes af »Vis flere«.
- [ ] En person med en anden slægt end sidens tegnes af sit eget udsnit (»Aftalen«). Test, at mulige forældre og børn er de samme som med hele registret for en sådan person, og at slægtsbjælken bliver stående.
- [ ] »Senest set«: navne på de højst fem gemte id'er, som sidens udsnit ikke har, hentes med læserens rettigheder i ét kald og glemmes ved login og logout. Test med en besøgt person fra en anden slægt.
- [ ] `traeSlug`: en person på kanten uden egen slægt får linket `/stamtrae?fokus=<id>` uden slægt, og siden finder den selv (»Aftalen«). Test, at linket ender på samme adresse
      og i samme træ som med hele registret, for alle personer i testdata.
- [ ] `?fokus=` med et id, der ikke er i slægtens udsnit: spørg på personen. Findes personen heller ikke dér, gælder den nuværende nødløsning (træets startperson).
- [ ] Test, at Tilbage gennem to slægter viser de gemte udsnit uden nye kald, og at »Tilbage til …« har navnet.
- [ ] Træets søgning dækker slægtens egne personer, som i dag. Test, at den giver de samme fund.
- [ ] Panelet til højre: test, at familien er den samme som med hele registret for en person i kernen, hvis mor er på kanten.
- [ ] Commit: `feat(web): stamtræet henter kun slægten (#622)`

### Opgave 9: Startfilen og e2e for stamtræet

- [ ] `tidligeKald.ts`: `tree` med slægt som opgave 6; `/stamtrae?fokus=<id>` uden slægt sender `public_slaegt_udsnit?p_person_id=<id>` med det samme. Kaldene låses med test.
- [ ] e2e: åbn Ahlefeldts træ, gå over en ægtefælle til Reventlow og tilbage; link til en person uden slægt; fejl midt i et skift; tastatur og skærmlæsertekst på »Vis flere«; smal skærm.
- [ ] Commit: `test(web): stamtræet på tværs af slægter (#622)`

### Opgave 10: Samlet kontrol

- [ ] Samme testkommandoer som i opgave 6. Prøveudgave, og gennemgå mindst ti skift mellem slægter som gæst.
- [ ] PR B `[MÅ MERGES]` med mobil-linje og uafhængigt review (Opus, high), særligt om kanten.
- [ ] Efter merge: 100 åbninger af hver af de fire sider. Skriv tallene i #622, `docs/changelog.md` og her, og opdatér `docs/decisions.md` 2026-12-25 om, hvad der stadig venter.

## Færdigt, når

- [ ] 100 rolige åbninger af hver af de fire sider giver ingen `57014`.
- [ ] En slægts side henter ikke hele registrets personer, og hver slægt i testdata viser præcis det samme som før.
- [ ] Et login- eller logout-skift viser aldrig den tidligere læsers udsnit.
- [ ] **20.000 personer:** der findes ingen færdig testbase af den størrelse. Før PR B merges, laves den lokalt af opdigtede slægter, og stamtræet i en slægt på 2.000 måles mod designets krav på højst 3,5 s. Ahlefeldt har
      allerede 2.073 poster, så den tid, læseren mærker, måles i prod uanset.

## Givet videre til trin 4

**Navnelisten tog 0,4-1,4 s pr. del i prod.** Alle opslag er 4-5 gange langsommere dér end på kopien, så det er ikke kun den. Men den er den dyreste, fordi del 0 prøver synligheden af de samme personer flere gange. Trin 4
begynder med at prøve hver person én gang, som slægtsudsnittet gør, og måle igen. Før det må ingen side vente på den. Trin 2 bruger den ikke.

## Review Focus

Det, der mest sandsynligt rammer en læser, og hvor det er prøvet:

1. En person fra en anden slægt vises med for få børn eller søskende uden et ord om det (opgave 7 og 8).
2. Et gammelt link til en person, der har skiftet id eller står uden for slægten (opgave 8).
3. Login midt i hentningen (opgave 3).
4. Langsomt net: skift af slægt to gange hurtigt efter hinanden; kun det sidste valg må vises (opgave 3, samme generationstæller).
5. Databasen er travl: siden siger det og kan prøves igen; den henter ikke det større svar (opgave 2 og 6).
