# Review 39: teknisk helhedsreview af kode, database og drift (2026-12-23)

**Grundlag:** main @ `7f9e2f7a8cb317180b8d08ce5a5ebe9bbad1108a`. Intet er rettet; rapporten er kun fund og forslag. Redaktørens oplevelse af
redaktionen er ikke med; den får sit eget review (40), når etape 2 er bygget. Fundene følges i #860.

## 1. Kort fortalt

Koden er i god stand til det, den bruges til i dag: én slægt, én redaktør og gratis læsning. Alle tests består, fejl og
tomme svar holdes for det meste adskilt, og databasen har stærke vagter. Der er ikke fundet noget kritisk, men ét sikkerhedsfunds alvor afventer en optælling i prod. Svaghederne viser sig, når der
kommer **flere redaktører**, **flere slægter** eller **dårligt net på telefonen**, og når nogen skal **ændre databasen**.

**1. Kan en ny udvikler eller Claude-session ændre koden uden at ødelægge noget?** Ja, i apperne. Ja, men dyrt, i databasen: en
ændring rører typisk 21 filer, og migrationsfilen er firedoblet siden 1. oktober. I importmappen er det svært at se, hvad der lever: 88 af
354 kodefiler er i brug, og kun få af de øvrige er mærket som historik.

**2. Holder den til flere slægter, betalende medlemmer og en redaktør nummer to?**
- *Flere slægter:* i hovedsagen ja. Nogle lister og kildehenvisninger kan blive tavst ufuldstændige over 1.000 rækker, og præsenslisten
  bliver meget langsom. En ny *udgave* kræver ny kode i importen.
- *Redaktør nummer to:* nej, ikke endnu. To redaktører kan overskrive hinandens rettelser uden besked og låse hinanden.
- *Betalende medlemmer:* nej, ikke endnu. Adgang efter betaling er ikke bygget, og der er ingen fast sikkerhedskopi.

**3. Hvilke strukturændringer betaler sig?** Fem, og alle kan begynde småt (afsnit 6). Det meste andet bør blive, som det er (afsnit 7).

**De ti vigtigste ting:**

1. Gennemgå sikkerhedsfundene, som projektejeren har fået særskilt (afsnit 5.6).
2. Brug kun »Bekræft samme« på web, indtil mobilen vender koblingen rigtigt (R39-03).
3. Afvis en rettelse, når en anden har ændret det samme imens (R39-01).
4. Lad ikke et tabt svar på telefonen give to ens personer (R39-02).
5. Fjern de sidste veje, hvor fortryd og rettelser låser hinanden (R39-04).
6. Ret de hentninger, der tavst taber rækker over 1.000 (R39-08, R39-09).
7. Tag en fast, øvet sikkerhedskopi, også af billederne (R39-38).
8. Kør testene på main efter hvert merge; det er gratis, så længe repoet er offentligt (R39-34, R39-35).
9. Giv databaseændringer et nulpunkt og én fast opgraderingstest (R39-25, R39-36).
10. Skriv ned, hvilke filer importen bruger, og hvordan den køres (R39-28, R39-29).

**Antal fund:** 0 kritiske · 4 høje · 34 middel · 20 lave. Sikkerhedsfund tælles for sig i afsnit 5.6.

**Sådan læses fundene.** Mærket er NY, KENDT eller DELVIST (med issue). Størrelsen er S (under en dag), M eller L. Grundlaget er [målt],
[genskabt] = fremkaldt lokalt med opdigtede data, [kode] = læst i koden, [formodning] = ikke bevist. ✔ = efterprøvet af hovedsessionen.
»Etape« betyder, at fundet bør tages med i redaktionens ombygning (afsnit 11).

**Efterprøvning.** Alle høje fund er efterprøvet af hovedsessionen: tre er genskabt i en lokal database, og ét (R39-02) er bekræftet i koden.
En uafhængig modpart (Codex) forsøgte at modbevise middel-fundene uden at kende begrundelserne. Af 42 påstande i
to runder holdt 23, 16 blev strammet, og 3 kunne den ikke afgøre; de tre er efterprøvet af hovedsessionen. Ingen faldt. Enkelte målte eller genskabte
fund har ikke været forbi den. Modparten ville sætte R39-05, 07, 11, 13, 38 og 39 til høj. De er holdt lavere, fordi de kræver sjældent sammenfald,
en konkret fejl, som ingen har set, eller data, der endnu ikke er talt.

## 2. Målinger

| Mål | Resultat |
|---|---|
| Tests lokalt: node (web, mobil, pakker; tests, typetjek, lint, byg) | Grøn, 15,1 min. Web vitest 418 s, mobil jest 182 s |
| Tests lokalt: R og Python | Grønne, 27,7 og 7,1 min |
| Tests lokalt: de fire databasejobs | Grønne: 7,0, 26,8, 26,1 og 1,3 min |
| Tests lokalt: e2e i browser (web) | Grøn, 87 af 87 på 2,7 min |
| Største filer, og hvor tit de er ændret siden 19/11 | `Redaktion.tsx` 4.631 linjer, 107 gange · `redaktionRead.ts` (web) 1.959, 26 · `redaktionWrite.ts` (web) 1.468, 44 · `useStore.ts` 1.353, 54 · `TraeSkaerm.tsx` 1.236, 69 |
| SQL | `schema.sql` 37.564 linjer · `db-migrations.sql` 81.412 (19.568 den 1/10) · `db-verify.sql` 16.915 · `db-rls.sql` 2.204 |
| Afløste funktionsudgaver i migrationsfilen | ca. 49 % af linjerne (to uafhængige optællinger) |
| Kode, der findes både på web og mobil | 11,1 % af web-koden; 57 funktioner er helt ens |
| Undertrykte advarsler (uden tests) | `eslint-disable` web 25, mobil 12 · `as unknown as` web 16, mobil 14 · ingen `@ts-ignore` · mobil-lint 69 fejl, 156 advarsler |
| Cirkulære afhængigheder | Ingen i web, mobil og pakker |
| Importmappen | 354 kodefiler, 94.319 linjer; heraf 88 filer, 28.190 linjer i den levende kæde |
| CI | 7.646 jobminutter på 20 dage · 31 af 300 kørsler røde, 14 af dem på typefejl i testfiler |
| Afhængigheder i produktion | 14 høje og 5 moderate advarsler. De høje kommer fra Expos byggeværktøj og `react-native-svg`; ingen er vist udnyttelige i appen |
| Bagud på hovedversion | Bl.a. maplibre-gl 5→6, vite 6→8, vitest 4→5, typescript 5→7. Ingen haster |
| Databasen i prod (kun optællinger) | Største tabeller 24 MB · 66 fremmednøgler uden indeks · 18 tabeller med to overlappende læseregler · 14 ubrugte indeks |

Maskinen var belastet af andre sessioner, så tiderne er for høje. Testresultaterne påvirkes ikke.

**Vækst, målt på opdigtede træer** (én kørsel pr. tal på en Mac):

| Beregning | 2.000 personer | 20.000 personer |
|---|---|---|
| Saml udgaver til én person | 107 ms | 287 ms |
| Byg slægtsmodellen | 73 ms | 379 ms |
| 100 slægtskabsberegninger | 14 ms | 42 ms |
| Præsenslisten | 0,5 s | 113 s (R39-17) |

## 3. Høje fund

### R39-01 · To redaktører kan overskrive hinandens rettelser uden besked ✔
Skrivesikkerhed · **høj** · DELVIST (kendt rest i redaktionens design) · M · [genskabt] · etape
- **Konsekvens:** Anna og Bo har samme person åben. Anna retter dødsåret. Bo retter det samme og får »gemt«, men læserne ser stadig Annas
  værdi. Ved historier, slægtstekster og medier er det omvendt: Bos version vinder, og Annas forsvinder. Ingen får besked. Med én
  redaktør kan det ske med to faner.
- **Belæg:** `red_edit_oplysning` (`schema.sql:9918-9979`) flytter kun konklusionen, hvis den er uændret, men svarer ens i begge tilfælde.
  `red_set_konklusion` (9881), `red_upsert_fakta` (9754), `red_rediger_story` (10178), `red_upsert_narrativ` (10458) og `red_opdater_media`
  (12257) kontrollerer ikke, hvad brugeren så. Steder, godser og de nyeste rettefunktioner gør.
- **Rettelse:** Send den værdi, brugeren så, med, og afvis med en fast fejlkode, hvis den er ændret. Lad `red_edit_oplysning` svare, om værdien
  blev valgt. Skriv kravet på listen »Før en redaktør nummer to« i `CLAUDE.md`. Uden det opdages tabte rettelser kun ved at læse ændringsloggen.

### R39-02 · Et tabt svar på telefonen kan give to ens personer ✔
Skrivesikkerhed, mobil · **høj** · NY på mobil (løst på web, #552) · M · [kode] · etape
- **Konsekvens:** Redaktøren opretter en person på dårligt net. Databasen gemmer, men svaret når ikke frem. Boksen viser en fejl og er klar til
  et nyt tryk, som opretter personen igen. Det gælder også godser, kilder, oplysninger og historier.
- **Belæg:** `mobile/src/data/redaktionWrite.ts:573-615` har hverken handlingsnøgle, frist eller opslag; `SkrivePreviewSheet.tsx:28-42` tillader
  straks et nyt forsøg; `red_opret_person` (`schema.sql:12114`) har ingen dubletvagt. Web har løsningen (`web/src/data/redaktionWrite.ts:1073-1150`).
- **Rettelse:** Første skridt (S): vis webs besked »Vi ved ikke, om ændringen er gemt«, og spær det direkte genforsøg. Derefter flyttes webs regler
  til en delt pakke. Uden det skal dubletter findes og ryddes i hånden.

### R39-03 · Mobilens »Sammenlign udgaver« kobler i den forkerte retning ✔
Delt kode, mobil · **høj** · NY · S · [genskabt] · etape
- **Konsekvens:** Trykker redaktøren »Bekræft samme« på telefonen, lægges 2018-20-posten ind under 1939-posten. Læserne ser så 1939's navn, titel
  og årstal forrest på web og mobil. Projektejerens regel fra 15/11 er den modsatte.
- **Belæg:** `mobile/src/app/redaktion/sammenlign.tsx:112-113` sender altid den valgte (nyeste) udgave som den, der lægges ind. Web fik
  `sammeSomRetning` (`web/src/data/sammenlign.ts:22-29`), mobilen gjorde ikke. Databasen gemte retningen, som den blev sendt.
- **Rettelse:** Flyt `sammeSomRetning` til `@daa/core`, og brug den begge steder. I prod er ingen af de 532 koblinger, hvor begge udgavers år
  kendes, vendt forkert; for 286 mangler året på mindst én side, så de kan ikke afgøres sådan. En forkert kobling kan fjernes igen.

### R39-04 · Fortryd og almindelige rettelser kan stadig låse hinanden ✔
Database · **høj** før redaktør nummer to · DELVIST #397 R37B-6 · M · [genskabt]
- **Konsekvens:** Fortryder én redaktør, mens en anden retter det samme, får den ene en teknisk fejl, og ændringen går tabt. Et nyt forsøg virker.
- **Belæg:** Nyt er, at den aftalte løsning »lad alle tage låsen« ikke er nok, når låsen tages for sent. `red_vaelg_foraeldre` skriver først
  konklusionen (`schema.sql:11924`) og beder først om låsen inde i `red_slet_familie_link` (11497). To samtidige sessioner gav `deadlock detected`.
- **Rettelse:** Tag den delte lås som første sætning i den yderste funktion, og lad en katalogtest kræve det af alle skrivende `red_*`.
  Rækkefølgen skal gennemgås pr. funktion, fordi nogle tager andre låse først.

## 4. Fælles årsager

1. **Rettelser når kun den ene app.** R39-02, 03, 11, 13 og 19 er alle løst på web, men ikke på mobil. Paritetstesten ser navne på kald, ikke regler.
2. **Skrivefunktionerne er vokset frem én ad gangen.** Lås, kontrol af gammel værdi og ærligt svar findes i de nyeste, men ikke i de ældste
   (R39-01, 04, 05, 06, 07).
3. **Fejl og »intet« ligner stadig hinanden enkelte steder** (R39-09, 12, 13, 14).
4. **Historikken ligger sammen med det levende**: i migrationsfilen, importmappen, runbooks og statusdokumentet (R39-25, 28, 29, 37).
5. **Engangsløsninger kopieres** i stedet for at blive genbrugt: prod-scripts og opgraderingstests (R39-30, 36).

## 5. Fund pr. dimension

### 5.1 Arkitektur og ansvar

- **R39-26 · Redaktionens arbejdsbord er én funktion på ca. 3.900 linjer** · middel · DELVIST R38-39 · L i små trin · [målt] · etape
  - En ændring ét sted kan nulstille noget helt andet. `Arbejdsbord` (`web/src/Redaktion.tsx:400`) har 107 tilstande, 34 refs og 35 effekter i samme
    rum. Del den ikke for dens egen skyld; etape 3-7 afløser store dele. Træk skrivemotoren ud først (afsnit 6, nr. 2).
- **R39-33 · En ny slags oplysning i importen kræver ændringer ca. ni steder** · middel · NY · L · [målt]
  - Samme navn og feltliste står i Python, R og SQL. Glemmes ét, stopper kæden først under prøven. `run_import_chain.py` er vokset til 2.365 linjer
    på 19 dage. Del den i tre moduler efter 7b; lav ikke en generel motor, før slægt nummer to viser behovet.
- **R39-27 · En ny udgave kræver ny kode i importen** · middel · DELVIST (Bardenfleths mangelliste) · L · [kode]
  - En ny slægt i en kendt udgave klares med profiler. En ny udgave (DAA 1948) kræver kode i reglen for, hvem en model må læse om
    (`export_model_eligibility.R:222, 340, 428`, tre særskilte forespørgsler). Opdeling og overskrifter kun, når grammatikken er ny. Kæden stopper;
    den skriver ikke forkert. Saml udelukkelsesreglen til én forespørgsel med profildata. Ændrer låst kode og venter på 7b.

### 5.2 God praksis i TypeScript og React

- **R39-11 · Én fejl i et panel fjerner hele redaktionen på web og hele appen på mobil** · middel · DELVIST R38-01 · S · [kode] · etape
  - Ugemt tekst går tabt. Web har én fejlgrænse i roden (`app.tsx:37`) og én om kortene; mobil har kun roden (`mobile/src/app/_layout.tsx:24-36`), og den
    viser den engelske fejltekst. Sæt en grænse om hvert panel og hver hovedrute
    ([React](https://react.dev/reference/react/Component#catching-rendering-errors-with-an-error-boundary),
    [Expo](https://docs.expo.dev/router/error-handling/)).
- **R39-13 · Mobilens redaktion taber ugemt tekst ved genindlæsning og låser efter én fejl** · middel · NY · S · [kode] · etape
  - Tilføjer man et gods fra en person, forsvinder en ugemt biografitekst, fordi modellen sættes til »henter« (`mobile/src/store/useStore.ts:1186-1204`).
    Fejler en hentning, er person- og oversigtsskærmene lukket uden »Prøv igen« (`redaktion/_layout.tsx:12`). Behold modellen under genindlæsning, og
    tilføj en genprøvningsknap; det løser begge.
- **R39-14 · Mobilens privat-kontakt kan vise noget, der ikke er gemt** · middel · NY · S · [kode] · etape
  - Fortryder redaktøren, står kontakten stadig på »privat« (`mobile/src/app/redaktion/person/[id].tsx:347-354`). Redaktøren kan tro, at en person er
    skjult. Vis altid den gemte værdi.
- **R39-10 · Et rettet navn eller årstal står forkert i webredaktionens lister** · middel · DELVIST R37P11-2 · S · [kode] · etape
  - Overskrift, liste og sletteboksen viser det gamle, til listen hentes igen (`Redaktion.tsx:976-981, 1524-1530`). Hent personens række efter en rettelse.
- **R39-12 · »Forældre«-felterne skjuler hentefejl** · middel · NY · S · [kode] · etape
  - Fejler opslaget, forsvinder boksen om uenige forældre (`Redaktion.tsx:4528-4535`). Ved »Forældre ukendt« vises en standardgrad, som kan blive gemt
    ved et uheld (web `redaktionRead.ts:222-227`, mobil `:196-200`). Kast fejlen, og vis en fejllinje. Den særskilte konfliktliste har fejltilstand.
- **R39-16 · Mobilens lint vokser, og de største skærme springes over af React Compiler** · middel · KENDT #397 C5 med nyt indhold · M · [målt] ✔
  - 69 fejl (63 i review 38). Compileren er slået til, men springer 23 af 230 funktioner over, bl.a. stamtræet og kortet. Ingen viser forkert i dag.
    **Fælde:** fjernes `eslint-disable` på personsiden, husker compileren `canonicalId` på funktion og id alene, så et gammelt link kan ende i »ikke
    fundet«; det er set i compilerens udskrift. Sæt loft i CI på dagens tal, og ret refs, når filen alligevel røres.
- **R39-22 · Databasens felter kontrolleres ikke, når koden bygges eller testes** · middel · DELVIST R38-38 · S, derefter M · [målt]
  - Omdøbes et felt, er begge appers tests for de fleste tabeller stadig grønne, og læseren finder fejlen. I dag passer alt: en prototype tjekkede 2.039
    feltnavne på under fem sekunder uden rigtige fejl. Læg den i paritetstesten nu. Tilføj senere genererede typer og ét CI-trin, der kalder appens
    læsefunktioner mod en rigtig PostgREST.

### 5.3 Dobbelt og død kode

- **R39-21 · 11 % af web-koden findes også på mobil, og testen ser ikke forskelle i regler** · middel · DELVIST R38-37 · M · [målt]
  - R39-03 og R39-19 er to konkrete følger. Flyt kun regler, der afgør et svar, og hentefunktioner, der er ens på nær klienten.
- **R39-19 · Mobilens arbejdsliste viser andre tal end web** · lav · NY · S-M · [genskabt] · etape
  - Er alle forslag afvist, er personen »ny« på web, men »afklaret« på mobil. `mobile/src/data/sammenlign.ts` mangler fire rettelser fra november, som var
    en bevidst midlertidig ændring på web. Flyt webs regler til kernen, eller fjern skærmen fra mobilen.
- **R39-28 · Tre ud af fire scripts i importmappen er afsluttet arbejde** · middel · KENDT #397 A15 med ny måling · S-M · [målt]
  - 266 af 354 filer ligger uden for den levende kæde, og navnene vildleder: `run_evidence_43b.py` er den generelle modelkørsel, mens
    `apply_name_completion.R` er historik. Skriv en `README.md` med kædens filer pr. trin. At flytte de gamle filer er projektejerens valg.

### 5.4 Datamodel og SQL

- **R39-07 · Intet forhindrer to »forældre«-rubrikker på samme person** · middel · NY · S · [genskabt] ✔
  - Registrerer to redaktører hver sin kildes forældre samtidig, opstår to rubrikker, og senere valg rammer en tilfældig. Koden finder eller opretter uden
    lås (`schema.sql:11841-11851`). Der er ingen dubletter i prod i dag, så et unikt indeks kan tilføjes uden oprydning. Selve stamtræet er beskyttet af en anden regel.
- **R39-05 · Personens viste navn eller år kan falde tilbage til en gammel værdi** · middel · NY · S · [genskabt] ✔
  - To næsten samtidige rettelser af samme person lykkes begge, men lister og søgning viser det gamle. Den gemte konklusion er rigtig.
    `regen_person_visning` (`schema.sql:9431-9494`) låser ikke personen, før den regner
    ([PostgreSQL](https://www.postgresql.org/docs/current/transaction-iso.html#XACT-READ-COMMITTED)). Lås rækken først, og prøv det i to sessioner.
- **R39-20 · En kort omtale kan vinde over personens egen post i en ældre bog** · middel · NY · S · [genskabt]
  - `sammeSomRetning` ser kun på årstal. Er en person nævnt som ægtefælle i 2018-20 og har sin egen post i 1948, vises omtalen forrest, når databasen
    ikke selv kan afgøre retningen. Lad en egen post gå forud. Ændrer reglen fra 15/11, så projektejeren skal sige ja, før Bardenfleth kobles.
- **R39-18 · En kvinde kan få sin egen slægts navn til ægtemandens titel** · middel · DELVIST (7b, trin S13) · S · [genskabt]
  - »Gift grevinde Ettal« i stedet for mandens slægt, når hans linje ikke har sit eget adelsnavn (`packages/core/src/statuslinje.ts:46-53`). Desuden står
    »Slægten Reventlow« og »2018-20« fast i enkelte tekster. Føj det til S13.
- **R39-25 · Migrationsfilen vokser hurtigere end databasen** · middel · NY · M · [målt]
  - 81.412 linjer; ca. halvdelen er afløst længere nede i samme fil, og én funktion står 14 gange. Med decembers fart er den over 150.000 linjer i
    marts. Se afsnit 6, nr. 3.

### 5.5 Skrivesikkerhed

R39-01, 02 og 04 står i afsnit 3. Desuden:

- **R39-06 · En ny periode på et eksisterende hverv forsvinder, mens mobilen melder »gemt«** · middel · DELVIST · S · [genskabt] ✔ · etape
  - `red_tilfoej_relation` (`schema.sql:11378-11403`) ser ikke på perioden og returnerer det gamle forhold. Web sender aldrig en periode. Tag den med i
    sammenligningen. At et gentaget kald ikke laver dubletter, er et bevidst valg og skal blive.
- **R39-56 · »Slet (kan fortrydes)« kan ende i en rå databasefejl** · middel · NY · S-M · [genskabt] ✔ · etape
  - Er personen nogensinde foreslået som match til en bogpost, siger forhåndsvisningen, at sletningen kan lade sig gøre, men databasen afviser den på engelsk.
    Det gælder op til 170 synlige personer i dag. Intet ødelægges, men eneste vej videre er »Slet helt«, som ikke kan fortrydes. `red_slet_person` (`schema.sql:10318`) kender ikke
    `source_persona_identity_candidate` (1785). Lad forhåndsvisningen sige det på dansk; slet ikke forslagene, for de er en del af sporet.
- **R39-15 · »Flyt barn op/ned« flytter forkert og ændrer intet for læseren** · middel · NY · S · [målt] · etape
  - Uden tal på søskende hopper barnet øverst, og læserens stamtræ følger bogens numre. Anbefalet: fjern pilene på web og mobil.
- **R39-31 · Mistes forbindelsen under en import, kan driveren hænge uden besked** · middel · DELVIST #397 A10 · S · [kode]
  - Ingen keepalive i `run_import_chain.py:156-165` og `apply_reimport.R:37`, og udfaldet meldes ikke som ukendt. Genkørsel er sikker. Venter på 7b.

### 5.6 Sikkerhed og persondata

Repoet er offentligt, så detaljerne er kun givet til projektejeren. **Intet kritisk fundet; alvoren af ét højt fund afventer en optælling i prod.** Der er ikke fundet nogen vej, hvor en gæst eller et medlem
selv kan hente en person, der er markeret nulevende, eller give sig selv redaktørens rettigheder.

| Alvor | Nye | Kendte, stadig åbne |
|---|---|---|
| Høj | 1, og 1 der bliver høj, når betaling bygges | 1 |
| Middel | 2 (den ene bliver høj ved redaktør nummer to) | 1 |
| Lav | 3 | 2 |

Fire af de nye er efterprøvet lokalt med opdigtede data.

### 5.7 Hastighed i stor skala

- **R39-08 · Lister over godser og ejere hentes i sider uden fast rækkefølge** · middel · DELVIST #397 Y6 · S · [kode] ✔
  - Over 1.000 rækker kan en ejer mangle eller stå to gange. Der er 795 ejerforhold, så næste slægt passerer sandsynligvis grænsen.
    `packages/core/src/getAll.ts:5-9` kræver `.order`, som mangler i `web/src/data/public.ts:117-120, 149`. Under en times arbejde med en test, der fanger det.
- **R39-09 · Familiearket kan tavst mangle kilder over 1.000** · middel · NY · S · [kode] ✔ · etape
  - `web/src/data/familieArk.ts:152-155` henter alle kildehenvisninger til vielser i ét kald uden sider. Der er 560 i prod, så intet mangler i dag; næste slægter kan nå grænsen.
- **R39-17 · Præsenslisten fryser ved flere personer** · middel · NY · S · [målt] · etape
  - 0,5 s ved 2.000 personer, 9 s ved 8.000. `parSkilsmisse` (`packages/core/src/skilsmisse.ts:40-55`) løber alle ægteskaber igennem for hver ægtefælle. Byg ét
    opslag pr. model. Kun redaktører ser siden.
- **R39-23 · Et manglende indeks gør importen langsommere for hver udgave** · middel · NY · S · [målt] ✔
  - `private.source_observation(occurrence_id)` (`schema.sql:604`). Med 100.000 opdigtede rækker: 17,5 ms pr. opslag uden indeks, 0,05 ms med.
- **R39-24 · En gemt biografi eller placering genberegner alle slægter** · middel ved flere slægter · DELVIST #622 · M · [kode]
  - Ca. ét sekund i dag; vokser med antallet af personer [formodning]. Gemmer to samtidig, kan det gemte blive ved med at være forældet, og læserne betaler for
    beregningen, til næste rettelse. Svaret er rigtigt, bare langsomt. Tilføj en kontrol, der bygger færdigt.

### 5.8 Tests

- **R39-36 · Hver databaseændring kræver en ny engangstest** · middel · NY · M · [målt]
  - 55 af 66 opgraderingstests er pensioneret, fordi de er bundet til blokkens plads i filen. En skemaændring rører 21 filer (median). Lav én fast test, der
    lægger alle blokke efter prods version på.
- **R39-34 · Hver tredje kode-PR merges sammen med kode, den ikke er testet med** · middel · DELVIST #397 C4 · S · [målt]
  - I 79 af 240 merges havde main fået ny kode efter PR'ens sidste grønne kørsel, og main testes ikke automatisk bagefter (`ci.yml:20-28`). Det er gået galt mindst én
    gang (`bae2abb0`). 79 er utestede kombinationer, ikke fejl. Kør CI ved push til main.

Testene er i øvrigt gode: 226 af 232 redaktørfunktioner kaldes af mindst én databasetest, der er ingen snapshot-tests, og vi fandt ingen trin, der er grønne
uden at have kørt. Hullet er forbindelsen mellem app og database (R39-22).

### 5.9 Drift og vedligehold

- **R39-38 · Der er ingen fast sikkerhedskopi og ingen samlet vejledning til et totalt tab** · middel, høj når medlemmer betaler · DELVIST #622 trin 4 · S-M · [kode]
  - Kopier er kun beskrevet som et trin før en ændring, og gendannelse i et nyt projekt er kun skitseret i en ældre runbook. Der er ingen beskrevet kopi af billedfilerne, og de nyere prod-scripts har ikke trinet med en kopi uden for maskinen, som
    beslutningen fra 27/10 kræver. Supabase kopierer [ikke filerne i Storage](https://supabase.com/docs/guides/platform/backups). Lav ét ugentligt
    script, og øv gendannelse i et tomt projekt én gang. Om kopier er taget uden at være noteret, kan koden ikke vise.
- **R39-35 · CI er skåret efter et minutbudget, der ikke gælder** · middel · NY · S · [målt] ✔
  - Repoet er offentligt, og dér er [standardmaskiner gratis](https://docs.github.com/en/billing/concepts/product-billing/github-actions). Gøres det
    privat som planlagt, svarer decembers forbrug til ca. 11.500 minutter om måneden mod 2.000 gratis. Ret teksten i `ci.yml:13` og `CLAUDE.md`, og tag
    prisen med, før repoet gøres privat.
- **R39-37 · Dokumentet om, hvad der er i prod, begynder med gamle oplysninger** · middel · NY · S · [kode] ✔
  - `docs/database-current-state.md` åbner med tal fra september og anbefaler i §2 en loader, der er lukket. Del den i en kort side med nutid og en historik.
- **R39-29 · Der er ingen vejledning til den import, der bruges i dag** · middel · NY · S-M · [kode]
  - `SKILL.md` nævner ikke `run_import_chain.py` og slutter ved den lukkede loader. `CLAUDE.md` og `SKILL.md` svarer forskelligt på, om en model må læse
    `work/`. Sæt en ramme øverst, og få reglen afklaret.
- **R39-30 · Prod-scriptet til databaseændringer kopieres for hver ændring** · middel · NY · M · [målt]
  - Seks udgaver på i alt 1.874 linjer siden 20/12, og kontrollerne er allerede forskellige. Det viser ikke, at en kørsel har været usikker, men en rettelse
    når kun den nyeste kopi. Lav ét fælles script med en lille datafil pr. ændring.
- **R39-32 · Forbindelsen til databasen åbnes i mange udgaver** · middel · KENDT #397 A9 og E10, nu målt · M · [målt]
  - 44 R-filer åbner den selv efter to skikke; kun nogle værktøjer deler en læsende forbindelse. Begynd med de tre levende filer efter 7b.

### Lave fund

| Id | Fund | Mærke |
|---|---|---|
| R39-39 | Rettes en historie, nulstilles koblinger til faktum, relation og historisk begivenhed (`schema.sql:10178`; web og mobil sender dem ikke). Der er ingen historier i prod endnu, så intet er tabt | NY, etape |
| R39-40 | Et langsomt svar kan lægge en netop slettet person tilbage på redaktionens liste (`Redaktion.tsx:971, 1818-1819`) | NY, etape |
| R39-41 | Sessionslogikken findes to gange på web (`Folgesvend.tsx:110-224`, `Redaktion.tsx:277-360`) | NY |
| R39-42 | Fejler billedopslaget, mangler billeder i teksten uden besked (`NarrativRenderer.tsx:64`) | NY |
| R39-43 | Ubrugt kode: ca. ti funktioner på web og en del af kernens eksporter | NY |
| R39-44 | Mobil: person- og godssidens kort kan blive tomt og forblive det (`GeoMap.tsx:50-63`) | NY |
| R39-45 | Mobil: redaktionen henter hele læserens datasæt og smider det meste væk (`useStore.ts:1194`) | DELVIST #622 |
| R39-46 | To samtidige rettelser kan gøre to personer til hinandens forældre ✔ [genskabt]. Høj ved redaktør nummer to | KENDT, bevidst valg |
| R39-47 | En konklusion kan pege på en anden oplysnings påstand; kun engangsscripts kan gøre det (`schema.sql:4768`) | NY |
| R39-48 | Én gemt biografi spærrer ændringsloggen for alle andre, så længe den gemmes (`schema.sql:20754`) | DELVIST #397 A4 |
| R39-49 | Kodelåsen kræver ny godkendelse for ændringer, der ikke rører modelkørslen (`build_43b_manifest.py:30-36`) | DELVIST #397 E14 |
| R39-50 | Præsens-loaderen er ikke lukket i koden som de andre gamle loadere | DELVIST |
| R39-51 | En ny `red_*`-funktion skal skrives ind i tre lister i hånden | NY |
| R39-52 | Værnet mod typefejl i tests (`.githooks/pre-push`) er ikke slået til | NY |
| R39-53 | En deadlock i CI 21/12 blev kørt om, men aldrig forklaret | NY |
| R39-54 | Ændringer i `docs/` springer CI over, selv om fire tests kører SQL derfra | NY |
| R39-55 | Reglen for, hvem der er samme person, står to steder i databasen, og ingen test sammenligner dem (`schema.sql:9314, 11524`) | NY |
| R39-57 | En kønsrettelse uden værdi tømmer feltet i stedet for at blive afvist (`schema.sql:2117`). Ingen knap gør det i dag | NY, som #397 A11 |
| R39-58 | En placering, der er afvist ved en fejl, kan ikke godkendes igen (`schema.sql:2291-2297`). Ingen skærm bruger det i dag | NY |

## 6. Fem strukturændringer, der betaler sig

| Nr. | Ændring | Gevinst | Risiko | Første lille skridt |
|---|---|---|---|---|
| 1 | **Én fast indgang til redaktørens rettelser:** lås, kontrol af gammel værdi, ændringssæt | Løser R39-01 og 04 med ét mønster. Skøn: 15-20 små ændringer, 3-5 dage | Forkert låserækkefølge | `red_edit_oplysning` alene, med de to forsøg før og efter |
| 2 | **Regler og skrivemotor ét sted:** svarregler i `@daa/core`, webs skrivemotor ud af `Redaktion.tsx` | Rettelser når begge apps; etape 3-7 kan bygge på den, og den gamle fil kan slettes | Lille; 34 testfiler dækker | Flyt `sammeSomRetning` (R39-03), derefter vagterne om sene svar til `useSkrivemotor.ts` |
| 3 | **Nulpunkt for migrationsfilen og én fast opgraderingstest** | 81.412 linjer bliver til kun åbne blokke; færre filer pr. ændring. Skøn: 3-5 dage | Glemt forskel mellem prod og `schema.sql` | Sammenlign kataloget i prod med en frisk base. Læsende, ½ dag, ikke midt i 7b |
| 4 | **Skil levende importkode fra afsluttet, og lav ét prod-script** | Fra 94.000 til 28.000 linjer at forstå; ca. 320 linjer mindre pr. databaseændring | Tests peger på stierne | `scripts/README.md`; fælles script ved næste ændring |
| 5 | **CI efter det rigtige budget** | Fejl på main ses med det samme; kortere ventetid på database-PR'er | Koster penge, hvis repoet bliver privat | Kør ved push til main; del derefter det dyreste job |

## 7. Lad være med at lave om

- **Påstand/konklusion-modellen og den fælles relationstabel.** Fundene handler om låse og nøgler, ikke modellen.
- **Den håndskrevne router og tilstanden uden bibliotek** på web. Problemet er én stor funktion, ikke et manglende værktøj.
- **De mange tællere, der kasserer gamle svar.** Hver har en grund og en test.
- **Opdeling af `TraeSkaerm.tsx`, `editionFacts.ts` og `schema.sql` på grund af længden.** De er tæt testet, og rækkefølgen er bærende i den sidste.
- **Personskærm, godser og menu i den nuværende redaktion.** De bliver afløst.
- **Skift til et migrationsværktøj.** Navngivne blokke med prøvekørsel er strengere. Problemet er den gamle tekst i filen.
- **Fælles skærmkode for web og mobil.** Forskellene er bevidste; det er reglerne, der skal deles.
- **Ét manifest og én godkendelse pr. importtrin.** Tungt, men det gør en afbrudt import sikker at køre igen.
- **Tests, der læser kildekoden som tekst, og de faste lister over åbne funktioner.** De vogter aftaler, ingen anden test kan se.
- **De mange advarsler om `SECURITY DEFINER`.** Næsten alle er redaktørfunktioner, der selv kontrollerer rollen.

## 8. Godt, skal bevares

- Webs håndtering af tabte svar og ugemt tekst (`handling.ts`, `ugemt.ts`).
- Reglen »en fejl må ikke ligne et tomt svar«.
- Fortrydelsen, der låser alle berørte rækker og afviser, hvis noget er ændret siden, og tests med rigtige samtidige sessioner.
- Cachen for slægtled, der hellere er langsom end forkert.
- Mobilens lokale kopi, der siger nej ved tvivl.
- Importdriveren: databasen afgør, om et trin er færdigt, og den nævner ingen slægt eller udgave.
- Alle prod-ændringer øves på en kopi med udrulning, kontrol og tilbagerulning.
- Ingen hårdkodede kilde- eller linje-id'er i de delte pakker.

## 9. Status på kendte, åbne punkter

30 tekniske punkter er efterprøvet i koden: 22 er stadig åbne, 4 er delvist løst, og 4 er løst uden at være krydset af. Ingen er blevet mere alvorlige.

| Issue | Stadig åbent, uændret | Ændret |
|---|---|---|
| #397 | A3, A4, A6, A12, E9, E13, E14, Y11, Y12, M9, R37B-6 (R39-04), Y6 (R39-08), C5 (R39-16), A9+E10 (R39-32), A10 (R39-31), låserækkefølgen og 40P01-teksten på web, forældet registertekst | **Sænkes til lav:** A5 (bevidst valg med vagt), A7 (forkert valg afvises), A8 (nye udgaver er dækket). **Kan lukkes:** A14 (koden er slået fra). **Delvist løst:** A11, C12. **C4:** se R39-34. **`calendar`:** samme fejl også i `red_edit_oplysning` (`schema.sql:9957`) |
| #820 | R38-06, 24, 34, 36, 37 (R39-21), 38 (R39-22), 39 (R39-26), lav 1 og 2 | **Løst i koden:** R38-21 (mål hoppet, før det lukkes), R38-23, R38-25, lav 4. **R38-22:** løst på web; mobilen henter stadig hele slægtens steder, når en person åbnes. **R38-24:** var betinget af, at #622 punkt 1 blev udskudt; det blev det ikke |

#397 P8 (generalprøven af filoprydningen) kræver en kørsel mod rigtig Storage og er ikke efterprøvet.

## 10. Rækkefølge i bølger

Et forslag, ikke en beslutning. Sikkerhedsfundenes plads står i det materiale, projektejeren får særskilt.

**Nu (små, uafhængige):** R39-03, R39-08, R39-34, R39-35, R39-37 og R39-28's README.
**Før næste slægt:** R39-09, 17, 18, 20, 23, 27, 29, 31, 33.
**Før redaktør nummer to:** R39-01, 04, 05, 07, 46, 48, 56 og de sikkerhedsfund, der hører til.
**Før betalende brugere:** R39-24, 38 og de sikkerhedsfund, der hører til.
**Ved redaktionens etaper:** se afsnit 11.
**Når det passer ind:** R39-16, 21, 22, 25, 30, 32, 36 og de øvrige lave. R39-25 og 36 bliver dyrere, jo længere de venter.

## 11. Fund til redaktionens etape 3-7

- **Fælles for alle nye sider:** skrivemotoren (R39-26), kontrol af gammel værdi (R39-01), en fejlgrænse om hver del (R39-11), og navn og år læst fra den friske
  person, ikke fra listen (R39-10, R39-40).
- **Køen (etape 3-4):** fejltilstand i forældrefelterne (R39-12), sider på kildehenvisninger (R39-09), arbejdslistens regler fra kernen (R39-19) og præsenslisten
  (R39-17).
- **Sletning:** forhåndsvisningen skal sige, når en person ikke kan slettes (R39-56).
- **Oplysninger og familie:** perioden på hverv (R39-06), pilene »op/ned« fjernes i stedet for at blive bygget igen (R39-15), og historiens koblinger sendes med
  (R39-39).
- **Mobil (etape 4 og 7, #854):** tabt svar (R39-02), koblingsretning (R39-03), genindlæsning (R39-13) og privat-kontakten (R39-14).

## 12. Ikke dækket

- **Redaktørens oplevelse** er review 40. **Telefon og Android** er kun vurderet i koden; intet er kørt på en enhed.
- **Fra review 37 §7:** `schema.sql` 440-2775 og 4680-5424 og den gamle `red_slet_person` er nu læst. Stadig ikke læst linje for linje:
  de fleste skrivefunktioner efter linje 17500, `db-verify.sql`, 1939-scripts, ark-scripts, `R/tng-qa` og enkelte store skærme på web og mobil. De er for
  omfattende til ét review og blev valgt fra til fordel for koden, der ændres mest. Prods rettigheder er set som optællinger og advisors, ikke politik for politik. Den private runner i `~/.private` må ikke læses.
- **`Redaktion.tsx`:** ca. en tredjedel er kun set med søgning.
- **Importen:** kæden er ikke kørt, og de gamle SQL-ceremonier er ikke efterprøvet enkeltvis.
- **Testdækning i procent** er ikke målt, og tests er ikke prøvet ved at ødelægge kode med vilje.
- **Vercels og Supabases indstillinger**, og om der findes kopier uden for maskinen, kan ikke ses fra koden.
- **Optællinger i prod:** kørt 23/12 (kun antal, læsende) mellem to små slægtsimporter, så tallene kan stige lidt. Én optælling mangler; den kan ændre
  alvoren af ét sikkerhedsfund.
