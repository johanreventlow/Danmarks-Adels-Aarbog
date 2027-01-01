# Søgning, stamtræ og slægtskab uden hele registret (#622 punkt 1b)

> Status: rettet efter review (GO med rettelser, 30/12). Intet er bygget. Bygger videre på [den samlede hentning](2026-12-23-samlet-hentning-622-design.md) og
> [personens kreds](2026-12-22-egne-data-622-design.md). Slægtens afgrænsning er den, der er besluttet i
> [visning af flere slægter](2026-12-25-flere-slaegter-visning-design.md).

## Kort fortalt

Alle sider undtagen personsiden henter i dag alle slægters personer og familier. Efter importen af Ahlefeldt er registret mere end fordoblet, og siderne er
blevet langsommere for alle, også for den, der kun ser på Reventlow.

Designet deler det ene store udtræk i tre mindre, og hver side henter kun det, den bruger:

| Udsnit | Indhold | Bruges af |
|---|---|---|
| **Navneliste** | alle synlige personer med navn, årstal, titel og linje; ingen familier | søgning, personvælger, bogmærker, Min side |
| **Slægtsudsnit** | én slægts personer og familier | stamtræ, »gennemse hele slægten«, slægtens side, kort |
| **Anekreds** | en eller to personers aner | »Er vi i familie?«, »Slægtskab med dig« |

Reglerne for søgning, sammenlægning af poster og slægtskab ændres ikke. De kører på mindre data i den samme kode.

## Målt

Kopi af prod fra 28/12 med Ahlefeldt: 4.081 personer synlige for en gæst, 5.378 familierækker. Tiderne er databasens egne, som gæst, bedste af tre. De kan
kun sammenlignes med hinanden; de samme kald tager ca. 4-8 gange så lang tid i prod.

| Hentning | Databasens tid | Pakket størrelse |
|---|---|---|
| **I dag:** personer + familier + slægtled | 50 + 104 + 31 = 185 ms | 92 + 39 + 28 = 159 kB |
| Slægtsudsnit, Ahlefeldt (2.073 poster) | 26 + 49 = 75 ms | ca. 68 kB |
| Slægtsudsnit, Reventlow (1.763 poster) | 30 + 48 = 78 ms | ca. 74 kB |
| Slægtsudsnit, Bardenfleth (227 poster) | 4 + 6 = 10 ms | under 15 kB |
| Anekreds for to personer (højst 172 poster) | typisk 7 ms, højst 23 * | højst ca. 5 kB |
| Navneliste (målt efter opgave 5: hoved og tre dele) | 94 + 87 + 79 + 26 = 286 ms, altså mere end i dag | 127 kB for alle; 84 kB var kun personernes egne felter |

De fire øverste rækker er målt skiftevis i samme kørsel, bedste af ni. Tal med * er fra en tidligere kørsel på en mere belastet maskine og er sandsynligvis for høje. For udsnittene er det første tal
udvælgelsen og det andet personer og familierækker. **Slægtled, dobbelte poster og oplysninger om skilsmisse, fødenavn og »forældre ukendt« er ikke med i udsnittenes tid.** Planreviewets
prototype med alle felter tog 195 ms for Ahlefeldt og 212 for Reventlow, altså ikke mindre end i dag. Den var ikke optimeret.

**Det meste af tiden er synlighedsprøven.** Udvælgelsen prøver hver person én gang, og når rækkerne læses, prøver tabellernes regler de samme personer igen. Læses de samme rækker uden den anden
prøve, tager det 11 ms for Ahlefeldt og 9 for Reventlow i stedet for 49 og 48. Derfor afhænger databasens gevinst for de to store slægter af valget i »Synligheden: én prøve eller to«.

**I prod som gæst** (slægtssiden, 29 kald, fire runder 30/12): de tre store kald er de langsomste med op til 1,45 s. De øvrige 26 kald tager højst 0,32 s,
når de tre er fjernet. Tidligere samme dag nåede 2 af 24 rolige besøg gæstens grænse på 3 s; i de fire runder skete det ikke. Fejlen afhænger altså af belastningen,
og de tre kald er det, der skal gøres mindre.

**Samme svar.** Appens egen kode er kørt på hele registret og på udsnittene:

- Alle seks slægter: de samme personer på slægtens sider, og ingen afvigelser i forældre, børn, antal ægteskaber, navn eller årstal.
- 1.500 par af personer, heraf 1.082 med en forbindelse: samme slægtskab og samme »Slægtskab med dig« i alle.
- Navnelisten: samme sammenlægning af poster som med hele registret, og samme navn, årstal og titel for alle.
- **Sammenlægningen under pres:** 250 runder med hver ca. 50 tilfældige, bevidst forkerte `samme_som`-kanter. Med alle aner i udsnittet blev 36.637 poster (6.901 afviste) dømt
  præcis som i hele registret. Uden anerne blev 548 dømt anderledes.

## Hvad det giver, og hvad det ikke giver

- **Små slægter bliver næsten gratis**, og en ny slægt gør ikke længere de andre slægters sider langsommere. Det er hovedgevinsten.
- **Reventlow og Ahlefeldt** henter ca. det halve af i dag. Om databasen også bruger mindre tid på dem, afgøres af valget om synlighed.
- **Et direkte link til »Er vi i familie?«** henter ca. 5 kB i stedet for 159.
- **Søgningen får den mindste gevinst:** ca. det halve i størrelse, og listen vokser stadig med registret. Ved 20.000 personer er den ca. 400 kB, altså godt 2 s på et
  langsomt mobilnet. Se »Grænsen for navnelisten«.

## De tre udsnit

### Fælles regler

- Hvert kald returnerer ét `jsonb`-objekt med `version` og rækker i samme form som `public_slaegt_personer` og `public_slaegt_familier`, i samme orden.
- **Anekreds og navneliste læses `SECURITY INVOKER`**, altså med den spørgendes egne rettigheder, og kan ikke vise mere end i dag. For slægtsudsnittet gælder det efter valget nedenfor.
- En ukendt eller skjult person eller slægt giver `null`. Svaret siger ikke, hvilken af delene det er, og nævner aldrig et antal skjulte.
- Lofter afviser med `22023`. Et svar afkortes aldrig.
- **Slægtsudsnit og anekreds er altid lukkede opad:** for hver person er alle poster for samme person og alle aner med. Kontrollen af `samme_som` ser kun på gruppens egne poster,
  deres ægteskaber indbyrdes og deres aner. Dommen bliver derfor den samme som med hele registret, og samme person kan ikke være én på én side og to på en anden. Reglen er
  ufravigelig og har sin egen test.

### Synligheden: én prøve eller to

**Besluttet af projektejeren 31/12: én prøve.** Målt på kopien med alle felter: Reventlow 33 % og Ahlefeldt 29 % af dagens tid.

| | To prøver | Én prøve (anbefalet) |
|---|---|---|
| Personer, familierækker og dobbelte poster | tabellernes regler prøver dem igen | læses for netop de personer, udvælgelsen lige har prøvet med den samme regel |
| Fakta, konklusioner og kilder | tabellernes regler | tabellernes regler, uændret |
| Databasens tid for Ahlefeldt og Reventlow | skøn: 80-115 % af i dag | målt: 29-33 % af i dag |
| Hvis der er en fejl i den nye funktion | tabellernes regler fanger den | en skjult persons navn og årstal kunne blive vist |

Den ene prøve er den samme regel, `entitet_offentlig`, som tabellerne bruger. `public_person_koordinater_for` virker allerede sådan. Værnene er: rækkerne læses kun ud fra den prøvede liste i samme
kald, verify-enheden sammenligner som gæst hvert udsnit med tabellerne række for række, også i prod ved udrulningen, og testen ændrer synligheden midt i data.

### 1. Navnelisten: `public_navneliste(p_del integer)`

| Del | Felter |
|---|---|
| Pr. post | id, de to visningsnavne, født, død, »nævnes«, titel, køn, privat, levende, om posten er barn i en familie |
| Pr. post og kilde | linjekode, nummer, nummertekst og slægtled i linjen (linjens stamfader regnes af dem), samt slægt for medlemmer uden linje |
| Kun i del 0, hovedet, som ikke har personer | antal dele, de afklarede `samme_som`-kanter og de familierækker, kontrollen bruger |

- **Kontrollen er ufravigelig:** uden den kunne to personer blive til én. Den kræver forældrene til poster i en gruppe og de ægteskaber, hvor begge parter
  er i en gruppe: 2.009 af 5.378 rækker.
- **Kendt rest:** en ring gennem personer uden for grupperne kan kun ses med alle aner. Personens kreds har den samme rest. Der er ingen i dag, og `tools/dataaudit` skal
  efterprøve det efter hver import.
- **I dele:** hver del fra 1 dækker et fast spænd på 4.000 id'er. Så vokser mest antallet af kald. Lidt vokser også det enkelte: hver del læser hele registrets
  slægtled (ca. 26 ms, og ca. 105, mens de venter på ombygning), og del 0 læser alle dobbelte poster. Del 0 siger, hvor mange dele der er, regnet af det højeste
  id, kalderen selv kan se. Resten hentes to ad gangen. Søgefeltet kan først bruges, når alle er landet: en halv liste ville vise »ingen fundet« om en person, der findes.
- **Ændres data mellem to dele,** kan en gruppe mangle en post. Så foldes den ikke; den foldes aldrig forkert.
- Godserne til søgningen hentes som i dag.

### 2. Slægtsudsnittet: `public_slaegt_udsnit(p_slaegt_id bigint, p_person_id bigint)`

Præcis én af de to parametre er sat; ellers `22023`. Udsnittet bygges i fire skridt:

1. **Kernen** efter `slaegtensPersoner` (`packages/core/src/slaegtsregister.ts`): slægtens medlemmer og deres familie gennem personer uden slægt, til og med det første medlem af en
   anden slægt.
2. **Et led mere** omkring kernen, så alle i kernen har alle ægtefæller og børn med.
3. **Alle aner** til dem, der nu er med (reglen ovenfor). Det kostede ca. 10 ms for de store slægter.
4. For alle poster: slægtled, bognumre og markeringer, medlemskab uden linje, skilsmisser, fødenavne og »forældre ukendt«.

**Fra en person** (link til stamtræet): databasen finder de slægter, personen vises under, og svarer med feltet `slaegter`. Er der én, er svaret den slægts udsnit. Er der ingen eller
flere, begynder kernen hos personen selv, og træet vises uden slægtsbjælke, som besluttet 25/12. I dag vises 20 synlige personer under ingen slægt. Databasen skal svare, fordi personens
kreds ikke altid rummer nok familie til at afgøre det.

**Databasens udvalg må være for stort, men aldrig for lille.** Appen anvender selv den nøjagtige regel bagefter. Vandringen går derfor videre i to tilfælde, hvor den ellers
kunne stoppe for tidligt: gennem en person, hvis slægt ikke er udgivet (for gæsten er han uden slægt), og gennem en post uden slægt, selv om en anden post for samme person har en.

**Udvalget kræver sin egen funktion.** Følges familierne med gæstens rettigheder, prøves synligheden af de samme personer igen i hvert led. Det tog 290 ms for Ahlefeldt mod 36 i samme kørsel, når
hver person prøves **én gang**. En smal hjælpefunktion, `public_slaegt_udsnit_grundlag`, er derfor `SECURITY DEFINER`. Den leverer også slægtled for de samme personer; den nuværende funktion til det prøver synligheden igen og tog 71 ms for Ahlefeldts medlemmer. Den går aldrig videre gennem en skjult person, giver kun oplysninger om personer, kalderen
selv kan se, og kun for udgivne slægter; redaktionen får alle. Den er også nødvendig, fordi medlemskabstabellen er lukket for klienterne og skal forblive det. Mønsteret er `public_slaegtsmedlemmer_uden_linje`.

**Personer i kanten er et nyt begreb i `packages/core`.** Databasen sender deres id'er i feltet `kant`. Anerne er altid fuldstændige, men personer uden for kernen kan mangle ægtefæller, børn og søskende. Modellen får et sæt `ikkeHeltHentet`
med deres id'er. Disse steder skal respektere det: antal børn og efterkommere, stamtræets udfoldning nedad og til siden (`TreeView`, `fokusTrae`, `buildBidirectionalColumns`), søskendelister og
halvsøskende. De viser »Vis flere«, som henter personens eget udsnit, og aldrig »ingen«. `KredsModel` har ikke et sådant mærke i dag; dér kan kun personen selv vises.

### 3. Anekredsen: `public_ane_kreds(p_person_ids bigint[])`

En eller to personer, deres ægtefæller og alle deres aner, med poster for samme person i hvert led, og familierne mellem dem. Ægtefællerne er med, fordi »Slægtskab med dig« også prøver
dem (`slaegtskabsKontekst`).

- Svaret rummer også linjer og slægter for de to personer og deres ægtefæller; teksten ved »ingen forbindelse« bruger dem.
- Loft: 1-2 id'er, 60 led og 600 poster. Målt over alle personer er det største antal aner til én person 76 (101 poster).
- Den kan følge familierne med gæstens egne rettigheder; antallet er lille, og det tog højst 23 ms.
- »Ingen påvist forbindelse« vises kun, når kredsen er hentet helt. Rammes et loft, eller fejler kaldet, vises fejlen, aldrig »ingen forbindelse«.

## Hvad hver side henter

| Side | I dag | Efter |
|---|---|---|
| Person | kreds; hele registret, hvis »Det er mig« er valgt | kreds; anekreds for »mig« og personen |
| Søgning, personvælger, bogmærker, Min side | alt | navneliste |
| »Er vi i familie?« med to personer i adressen | alt | anekreds; navnelisten først, når et felt åbnes |
| Stamtræ, »gennemse hele slægten« | alt | slægtsudsnit |
| Slægtens side, slægtens kort | alt | slægtsudsnit; steder som i dag |
| Våben | alt, men bruger det ikke | intet udsnit |
| Besiddelser | alt | godser og ejerforhold som i dag, navne fra navnelisten, slægt fra databasen (nedenfor) |
| Præsensliste (kun redaktionen) | alt | uændret |
| Forside | alt | eget lille design, se trin 3 |
| Redaktion | alt, uden sammenlægning | uændret; redaktøren ser også poster, der er ved at blive importeret |

`tidligeKald.ts` sender i dag de tre store kald på næsten alle sider, før appen er hentet. Listen skal følge tabellen, ellers forsvinder gevinsten uden fejl.

**Besiddelsens slægt** regnes i dag af ejernes familier i hele registret og falder ellers tilbage til Reventlow (`besiddelsensSlaegter`). Med et udsnit ville det første Ahlefeldt-gods stå under
Reventlow uden fejl. Databasen svarer derfor med slægterne pr. besiddelse, `public_besiddelse_slaegter()`, efter samme regel og kun ud fra synlige ejere. Standardslægten bruges ikke længere som svar på »ved ikke«.

**»Det er mig«** vises i sidehovedet og i stamtræets »Start fra« og slås i dag op i sidens model. Findes personen ikke i udsnittet, hentes navnet med personens kreds, så det ikke forsvinder.

## Klienten

- **Hvert udsnit er sin egen type.** En funktion, der kræver hele registret, kan ikke kaldes med et udsnit; det fanges af typetjekket, som med `KredsModel`. Navnelisten er slet ikke en
  `Model`, for den har ingen familier. `soeg`, `personTraef` og `personForslag` får en smallere parametertype.
- **Alle udsnit går gennem `bygModel`**, så sammenlægning, slægtled og navne regnes ens.
- **Udsnit lægges ikke sammen til en voksende model.** Hvert gemmes for sig i hukommelsen, til siden lukkes, læseren logger ind eller ud, eller slægtslisten ændrer sig.
  At flette dem ville give en model, hvor ingen ved, hvad der mangler.
- **Findes hele modellen allerede** (redaktør, forside), bruges den.
- **Reserve:** mangler funktionen i databasen, hentes hele registret som i dag. Alle andre fejl giver ét genforsøg og derefter »Prøv igen«. En travl database skal ikke mødes med et større kald.

## Appen på telefonen

Appen har én model for alle skærme og gemmer den i en lokal kopi, som vises, mens der hentes nyt. Kopien opdager, at en person er blevet skjult, ved at sammenligne med en fuld hentning.
Det må ikke gå tabt.

- Appen bruger de samme tre kald og den samme afkodning i `packages/core`.
- **Navnelisten hentes ved hver start og overtager sammenligningen:** den rummer alle synlige poster. Mangler en post fra kopien på en fuldstændig ny liste, slettes kopien, før andet vises fra den. En ufuldstændig
  liste beviser intet. Familier, hændelser, historier og billeder kontrolleres fortsat mod det udsnit, de hører til; den nuværende frist på 30 dage gælder fortsat.
- Kopien får et nyt versionsnummer og gemmer navnelisten og de udsnit, læseren har åbnet. Den gamle kopi kasseres ved opdatering.
- Appen følger efter webben i sin egen PR. Indtil da bruger den de nuværende kald, som derfor bliver i databasen.

## Grænsen for navnelisten

Når listen er over 300 kB pakket, eller registret er på 15.000 synlige personer, skal søgningen flyttes til databasen. Det er fravalgt nu af samme grund som 23/12: reglerne for stavemåder,
titler og årstal ville findes to steder. Med de målte 127 kB for 4.081 personer nås 300 kB først, ved omkring 9.500. Grænsen skrives i #622 og måles efter hver import.

## Fravalgt

- **Gemte, færdige svar i databasen.** Aflaster databasen, men browseren henter stadig alt, og problemet vender tilbage med næste store slægt. Databasen fylder desuden 415 MB af de 500, planen
  giver ifølge vores noter. Designet her tilføjer kun funktioner og ingen tabeller.
- **En gemt kolonne for synlighed.** Fravalgt 22/12: en glemt opdatering kunne vise en nulevende.
- **Også at læse fakta og kilder uden tabellernes regler.** Reglerne dér ser på mere end personen, og de koster kun omkring 35 ms.
- **Stamtræet hentet led for led.** Mindre data, men et kald ved hvert klik, og »gennemse hele slægten« skal have hele slægten alligevel.
- **Opdeling efter udgave eller linje.** En person står i flere udgaver, og linjerne giftes ind i hinanden.

## Risici

| Risiko | Modtræk |
|---|---|
| Et udsnit mangler en person, og siden viser det som »ingen« | personer i kanten er mærket; test sammenligner hvert udsnit med hele registret |
| Samme person dømmes forskelligt på to sider | udsnit er lukkede opad; testen med tilfældige, forkerte kanter bliver en fast test |
| Reglen for slægtens afgrænsning findes i SQL og TypeScript | SQL må kun være for stor; testen kræver, at den rummer alt, `slaegtensPersoner` giver |
| Slægterne hænger tættere sammen senere | I dag går ingen `samme_som` på tværs, og ingen har to slægter. Testdata skal have begge dele. 16 par dobbelte poster fra Ahlefeldt venter på at blive forbundet |
| Hjælpefunktionen viser et skjult id | test som gæst, medlem og redaktør; skjult person midt i en kæde og en ikke-udgivet slægt |
| Tidstallene fra kopien holder ikke i prod | hvert trin måles i prod lige efter; ellers rulles blokken tilbage |
| Robotter kalder udsnittene | faste lofter, og slægt som eneste parameter; trin 1 kræver, at det dyreste kald er billigere end dagens |

## Færdigt, når

- **En gæst får ingen levende, private eller ikke-udgivne personer** i noget udsnit, heller ikke som id.
- Slægtsudsnit giver samme personer, familier, slægtled og navne som hele registret for **alle** slægter i testdata, og anekredsen samme svar for alle par i testdata.
  Testdata har en person i to slægter og en i ingen, poster for samme person på tværs af slægter, en skjult person midt i en kæde, en synlig person i en ikke-udgivet slægt, en afvist gruppe, hvis grund ligger flere led oppe, og et gods ejet af en anden slægt end Reventlow.
- Søgningens resultater er uændrede på testdata.
- **Porten efter trin 1:** det hele slægtsudsnit for Ahlefeldt og Reventlow, med alle oplysninger, tager på kopien højst 60 % af de tre nuværende kald tilsammen, målt skiftevis i samme kørsel. Ellers standser arbejdet, og designet tages op igen.
- I prod som gæst tager hvert nyt kald højst 1,5 s alene (samme loft som 23/12). Slægtens side og stamtræet for både Reventlow og Ahlefeldt åbnes 100 gange hver i roligt tempo uden `57014`.
  Før ændringen måles det samme, så der er noget at sammenligne med; 30/12 var det 2 af 24.
- På målestanden med 20.000 personer i mange slægter: stamtræ i en slægt på 2.000 er klar på højst 3,5 s, og »Er vi i familie?« fra et link på højst 3 s. I dag er
  det ca. 9 s. Søgningen måles og må ikke blive langsommere.
- Kaldene i `tidligeKald.ts` svarer til tabellen »Hvad hver side henter«, låst med en test.
- Paritetstesten kender kaldene for web og mobil. Appens filer holder sig under de nuværende lofter.

## Rækkefølge

Hvert trin er en PR for sig og kan stoppe dér.

1. **Databasen:** funktionerne i én navngiven blok med opgraderingstest, faste liste `c1`, begrundelse for gæsteadgangen i `docs/decisions.md` og generalprøve. Porten ovenfor afgør, om vi går videre.
   Prod kræver ja og kommer før merge af de følgende trin.
2. **Web: slægtens side, stamtræ og kort.** Slægtsudsnit og mærket for personer i kanten. Det er her, langsomheden er målt.
3. **Web: forsiden.** De fleste besøg begynder dér, og den henter alt, så længe den ikke er med. Den bruger mest personlisten, men også børn og forældre til enkelte kort og til stamfædrene.
   Den får sit eget lille design, før trin 4 begynder.
4. **Web: søgning, personvælger, bogmærker og besiddelser.** Navneliste.
5. **Web: slægtskab.** Anekreds til »Er vi i familie?« og »Slægtskab med dig«.
6. **Appen:** alle udsnit og den nye lokale kopi. Derefter telefonprøve.
7. **Oprydning:** de gamle samlede kald bruges så kun af redaktionen og af ældre appudgaver. De lukkes for gæster, når ingen installeret app bruger dem.

Menuen og siderne for flere slægter er ikke med; det koncept tages om (PR 998).
