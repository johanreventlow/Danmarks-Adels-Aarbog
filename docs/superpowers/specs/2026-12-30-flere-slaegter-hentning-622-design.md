# Søgning, stamtræ og slægtskab uden hele registret (#622 punkt 1b)

> Status: udkast til review. Intet er bygget. Bygger videre på [den samlede hentning](2026-12-23-samlet-hentning-622-design.md) og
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
| **I dag:** personer + familier + slægtled | 99 + 189 + 62 ms | 92 + 39 + 28 = 159 kB |
| Navneliste, 2.000 ad gangen | 42 ms pr. kald | ca. 84 kB for alle |
| Slægtsudsnit, Ahlefeldt (2.073 poster) | 125 ms | 68 kB |
| Slægtsudsnit, Reventlow (1.723-1.737 poster) | 128 ms | 74 kB |
| Slægtsudsnit, Bardenfleth (ca. 155 poster) | 10 ms | 7 kB |
| Anekreds for to personer (højst 172 poster) | typisk 7 ms, højst 23 | højst ca. 5 kB |

Udsnittenes tid er uden slægtled og oplysninger om skilsmisse, fødenavn og »forældre ukendt«. Udsnittenes størrelse er med slægtled, men uden de øvrige oplysninger.

**I prod som gæst** (slægtssiden, 29 kald, fire runder 30/12): de tre store kald er de langsomste med op til 1,45 s. De øvrige 26 kald tager højst 0,32 s,
når de tre er fjernet. Tidligere samme dag nåede 2 af 24 rolige besøg gæstens grænse på 3 s; i de fire runder skete det ikke. Fejlen afhænger altså af belastningen,
og de tre kald er det, der skal gøres mindre.

**Samme svar.** Appens egen kode er kørt på hele registret og på udsnittene:

- Alle seks slægter: de samme personer på slægtens sider, og ingen afvigelser i forældre, børn, antal ægteskaber, navn eller årstal.
- 1.500 par af personer, heraf 1.082 med en forbindelse: samme slægtskab og samme »Slægtskab med dig« i alle.
- Navnelisten: samme sammenlægning af poster som med hele registret, og samme navn, årstal og titel for alle.

## Hvad det giver, og hvad det ikke giver

- **Små slægter bliver næsten gratis**, og en ny slægt gør ikke længere de andre slægters sider langsommere. Det er hovedgevinsten.
- **Reventlow og Ahlefeldt** henter ca. det halve af i dag.
- **Et direkte link til »Er vi i familie?«** henter ca. 5 kB i stedet for 159.
- **Søgningen får den mindste gevinst:** ca. det halve i størrelse, og listen vokser stadig med registret. Ved 20.000 personer er den ca. 400 kB, altså godt 2 s på et
  langsomt mobilnet. Se »Grænsen for navnelisten«.

## De tre udsnit

### Fælles regler

- Hvert kald returnerer ét `jsonb`-objekt med `version` og rækker i samme form som `public_slaegt_personer` og `public_slaegt_familier`, i samme orden.
- **Rækkerne læses `SECURITY INVOKER`**, altså med den spørgendes egne rettigheder. Udsnittet kan derfor ikke vise mere end i dag.
- En ukendt eller skjult person eller slægt giver `null`. Svaret siger ikke, hvilken af delene det er, og nævner aldrig et antal skjulte.
- Lofter afviser med `22023`. Et svar afkortes aldrig.

### 1. Navnelisten: `public_navneliste(p_efter_id bigint, p_antal integer)`

Pr. post: id, de to visningsnavne, født, død, »nævnes«, titel, køn, privat, levende, om posten er barn i en familie, og linjekoden pr. kilde. Dertil det, som sammenlægningen af poster
for samme person kræver, i første kald: de afklarede `samme_som`-kanter og de familierækker, kontrollen bruger.

- **Kontrollen er ufravigelig:** uden den kunne to personer blive til én. Den kræver forældrene til poster i en gruppe og de ægteskaber, hvor begge parter
  er i en gruppe: 2.009 af 5.378 rækker.
- **Kendt rest:** en ring gennem personer uden for grupperne kan kun ses med hele registret. Personens kreds har den samme rest. Der er ingen i dag, og `tools/dataaudit` skal
  efterprøve det efter hver import.
- **I bidder:** 1-2.000 poster pr. kald efter stigende id. Så vokser antallet af kald og ikke varigheden af det enkelte. Bidderne hentes højst to ad gangen, og
  søgefeltet kan først bruges, når alle er landet. En halv liste ville vise »ingen fundet« om en person, der findes.
- Godserne til søgningen hentes som i dag.

### 2. Slægtsudsnittet: `public_slaegt_udsnit(p_slaegt_id bigint)`

Afgrænsningen er `slaegtensPersoner` i `packages/core/src/slaegtsregister.ts`: slægtens medlemmer og deres familie gennem personer uden slægt, til og med det første medlem
af en anden slægt. Udsnittet rummer desuden:

- alle poster for de samme personer,
- slægtled, bognumre og markeringer, skilsmisser, fødenavne og »forældre ukendt« for posterne.

Databasens udvalg må gerne være for stort, men aldrig for lille. Appen anvender selv den nøjagtige regel bagefter, så reglen kun findes ét sted i sin præcise form.

**Udvalget kræver sin egen funktion.** Følges familierne med gæstens rettigheder, prøves synligheden af de samme personer igen i hvert led. Det tog 290 ms for Ahlefeldt,
og så er udsnittet dyrere end hele registret. En smal hjælpefunktion, `public_slaegt_udsnit_ider(p_slaegt_id)`, er derfor `SECURITY DEFINER`: den prøver hver person **én gang**
og går aldrig videre gennem en skjult. Det tog 36 ms. Den giver kun id'er på personer, kalderen selv kan se, og kun for udgivne slægter; redaktionen får alle. Mønsteret er det samme som i
`public_slaegtsmedlemmer_uden_linje`. Hjælpefunktionen er nødvendig af endnu en grund: medlemskabstabellen er lukket for klienterne og skal forblive det.

**Personen i kanten.** Det første medlem af en anden slægt er med, men ikke hans øvrige familie. Han mærkes som i `KredsModel`, så »ingen børn« aldrig vises om en person, hvis børn
ikke er hentet. Går læseren videre til ham i stamtræet, hentes hans egen slægt.

### 3. Anekredsen: `public_ane_kreds(p_person_ids bigint[])`

En eller to personer, deres ægtefæller og alle deres aner, med poster for samme person i hvert led, og familierne mellem dem. Ægtefællerne er med, fordi »Slægtskab med dig« også prøver
dem (`slaegtskabsKontekst`).

- Loft: 1-2 id'er, 60 led og 1.000 poster. Målt over alle personer er det største antal aner til én person 76 (101 poster).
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
| Besiddelser | alt | godser og ejerforhold som i dag, navne fra navnelisten |
| Præsensliste | alt | slægtsudsnit |
| Forside | alt | **uændret i første omgang**, se trin 5 |
| Redaktion | alt, uden sammenlægning | uændret; redaktøren ser også poster, der er ved at blive importeret |

`tidligeKald.ts` sender i dag de tre store kald på næsten alle sider, før appen er hentet. Listen skal følge tabellen, ellers forsvinder gevinsten uden fejl.

**Stamtræet fra et link** kender kun personen. Appen finder slægten med `visesUnder` på personens kreds, som er lille, og henter så slægtens udsnit. Hører personen under flere slægter,
bruges slægten i adressen, ellers den første i slægtslisten.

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
- **Navnelisten overtager sammenligningen:** den rummer alle synlige poster. Mangler en post fra kopien på en fuldstændig ny liste, slettes kopien, før andet vises fra den. En ufuldstændig
  liste beviser intet. Familier, hændelser, historier og billeder kontrolleres fortsat mod det udsnit, de hører til; er udsnittet ikke hentet på ny, vises de ikke fra kopien efter fristen på 30 dage.
- Kopien får et nyt versionsnummer og gemmer navnelisten og de udsnit, læseren har åbnet. Den gamle kopi kasseres ved opdatering.
- Appen følger efter webben i sin egen PR. Indtil da bruger den de nuværende kald, som derfor bliver i databasen.

## Grænsen for navnelisten

Når listen er over 300 kB pakket, eller registret er på 15.000 synlige personer, skal søgningen flyttes til databasen. Det er fravalgt nu af samme grund som 23/12: reglerne for stavemåder,
titler og årstal ville findes to steder. Grænsen skrives i #622 og måles efter hver import.

## Fravalgt

- **Gemte, færdige svar i databasen.** Aflaster databasen, men browseren henter stadig alt, og problemet vender tilbage med næste store slægt. Databasen fylder desuden 415 MB af de 500, planen
  giver ifølge vores noter. Designet her tilføjer kun funktioner og ingen tabeller.
- **En gemt kolonne for synlighed.** Fravalgt 22/12: en glemt opdatering kunne vise en nulevende.
- **At læse udsnittets rækker uden at prøve synligheden igen.** Målt til 19 ms i stedet for 89 for Ahlefeldt. Databasens egne regler ville da ikke længere være det sidste værn. Gevinsten er ikke det værd.
- **Stamtræet hentet led for led.** Mindre data, men et kald ved hvert klik, og »gennemse hele slægten« skal have hele slægten alligevel.
- **Opdeling efter udgave eller linje.** En person står i flere udgaver, og linjerne giftes ind i hinanden.

## Risici

| Risiko | Modtræk |
|---|---|
| Et udsnit mangler en person, og siden viser det som »ingen« | personer i kanten er mærket; test sammenligner hvert udsnit med hele registret |
| Reglen for slægtens afgrænsning findes i SQL og TypeScript | SQL må kun være for stor; testen kræver, at den rummer alt, `slaegtensPersoner` giver |
| Slægterne hænger tættere sammen senere | I dag går ingen `samme_som` på tværs, og ingen har to slægter. Testdata skal have begge dele. 16 par dobbelte poster fra Ahlefeldt venter på at blive forbundet |
| Hjælpefunktionen viser et skjult id | test som gæst, medlem og redaktør; skjult person midt i en kæde og en ikke-udgivet slægt |
| Tidstallene fra kopien holder ikke i prod | hvert trin måles i prod lige efter; ellers rulles blokken tilbage |
| Robotter kalder udsnittene | faste lofter, og slægt som eneste parameter; dyreste kald er billigere end dagens |

## Færdigt, når

- **En gæst får ingen levende, private eller ikke-udgivne personer** i noget udsnit, heller ikke som id.
- Slægtsudsnit giver samme personer, familier, slægtled og navne som hele registret for **alle** slægter i testdata, og anekredsen samme svar for alle par i testdata.
  Testdata har en person i to slægter, poster for samme person på tværs af slægter, en skjult person midt i en kæde og en afvist gruppe.
- Søgningens resultater er uændrede på testdata.
- I prod som gæst tager hvert nyt kald højst 1 s alene, og hele sidens kald på én gang giver ingen `57014` i 20 runder.
- På målestanden med 20.000 personer i mange slægter: stamtræ i en slægt på 2.000 er klar på højst 3,5 s, og »Er vi i familie?« fra et link på højst 3 s. I dag er
  det ca. 9 s. Søgningen måles og må ikke blive langsommere.
- Kaldene i `tidligeKald.ts` svarer til tabellen »Hvad hver side henter«, låst med en test.
- Paritetstesten kender kaldene for web og mobil. Appens filer holder sig under de nuværende lofter.

## Rækkefølge

Hvert trin er en PR for sig og kan stoppe dér.

1. **Databasen:** de tre funktioner og hjælpefunktionen i én navngiven blok med opgraderingstest, faste liste `c1`, begrundelse for gæsteadgangen i `docs/decisions.md` og generalprøve. Prod kræver ja og kommer før merge af trin 2-4.
2. **Web: slægtskab.** Anekreds til »Er vi i familie?« og »Slægtskab med dig«. Mindst og bedst afgrænset.
3. **Web: stamtræ, slægtens side og kort.** Slægtsudsnit. Størst virkning på belastningen.
4. **Web: søgning og personvælger.** Navneliste.
5. **Web: forsiden.** Den bruger mest personlisten, men også børn og forældre til enkelte kort og til stamfædrene. Den får sit eget lille design, når trin 2-4 er målt. Først da holder
   alle læsersider op med at hente hele registret.
6. **Appen:** alle tre udsnit og den nye lokale kopi. Derefter telefonprøve.
7. **Oprydning:** de gamle samlede kald bruges kun af redaktionen og af ældre appudgaver og lukkes for gæster, når ingen installeret app bruger dem.

Menuen og siderne for flere slægter er ikke med; det koncept tages om (PR 998).
