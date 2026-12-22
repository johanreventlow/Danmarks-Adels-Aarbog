# Hastighed trin 4: personsiden henter kun sine egne data (#622)

Del af #622. Trin 1 er merget (#825), trin 2 er #831, trin 3 er #839. Afgør #423 punkt 22: slægtsmodellen hentes direkte fra databasen.

## Problemet

Personsiden henter hele slægten, før navnet kan vises. Det tager ca. 2 sekunder i dag og vokser med hver ny slægt i Aarbogen.

## Målt på hjemmesiden 22/12

Telefon (390 px), 1,6 Mbit/s, 150 ms forsinkelse, processoren bremset fire gange, som gæst, tre besøg pr. side, median. LCP er tidspunktet, hvor
sidens største element vises. Målet er højst 2,5 s.

| Side | Første tekst | LCP | Kald til databasen |
|---|---|---|---|
| Forside | 2,1 s | 2,1 s | 47 |
| Person (306) | 2,1 s | **4,0 s** | 75 |
| Slægten Reventlow | 2,1 s | 2,6 s | 58 |
| »Er vi i familie?« | 2,1 s | 2,1 s | 35 |

På forsiden og »Er vi i familie?« er det største element en fast tekst. Forsidens kort og personvælgerens navne kommer senere; de måles for sig.

**Tiden på personsiden:** HTML 0,35 s, JavaScript 1,3-1,5 s (248 kB overført), opstart ca. 0,4 s, databasekald efter hinanden ca. 2 s.

**Væksten:** gæsten henter 1.726 personer og 2.166 familiemedlemmer, 1.000 ad gangen, én side efter den anden (`packages/core/src/getAll.ts`). Med ti
gange så mange personer bliver det ca. 18 og 22 kald efter hinanden.

**Færre kald alene er ikke nok.** Første databasekald går først efter ca. 2,1 s, og et svar tager mindst 0,3 s. Data skal derfor hentes samtidig med
JavaScript-filen, ikke efter.

## Budget for personsiden

| Post | I dag | Mål |
|---|---|---|
| HTML og JavaScript hentet | 1,65-1,9 s | 1,5 s (fælles fil 175 kB i stedet for 247 kB, målt i et prøvebyg med gzip) |
| Opstart | 0,4 s | 0,4 s |
| Vente på data efter opstart | 2,0 s | højst 0,3 s (hentningen begynder efter ca. 0,4 s) |
| **LCP** | **4,0 s** | **højst 2,3 s** |

## Del A: kun klienten

Kan merges uafhængigt af trin 2 og 3. Ingen databaseændring og ingen ny adgang.

1. **Hver side i sin egen fil.** Visningerne i `Folgesvend.tsx` hentes med `lazy`, som kortene allerede gør. Siden i adressen begynder at blive hentet
   med det samme, ikke først når appen er startet. De andre hentes, når browseren er ledig, så et klik ikke venter.
   Kan en fil ikke hentes (fx efter en ny udgave af hjemmesiden), vises en besked med »Prøv igen«, og resten af siden bliver stående.
   Ventetilstanden holder sidens højde, så intet hopper.
2. **Forbindelsen til databasen åbnes tidligt** (`preconnect` i `index.html`).
3. **Personsiden henter ikke længere alle besiddelser og ejerforhold.** De bruges kun på forsiden, slægtssiden, besiddelser og søgning.
4. **Personens detaljer venter ikke unødigt:** kontraktversionen hentes ved opstart og ikke midt i kæden.

Forventet: LCP på personsiden ca. 0,3-0,5 s lavere. Del A når ikke målet alene.

## Del B: personens kreds i ét opslag

Bygger på trin 3's tabel og derfor oven på #839.

### Hvad kredsen rummer

Kredsen er det mindste udsnit, der foldes og vises som den fulde model:

1. **Personen** og alle poster for samme person (alle led af afklarede `samme_som`).
2. **Alle familier** for de poster, med alle medlemmer, og medlemmernes øvrige poster.
3. **Fødselsfamilierne** for alle i 2 (børnenes anden forælder, uenige udgaver) og **forældrenes familier** (søskende i stamtræet), med medlemmer og
   disses øvrige poster.
4. For alle rækker i 1-3: personrække, hovedpost, slægtled og bognumre, skilsmisse, fødenavn, »forældre ukendt« og henvisning/fejlpost med målets navn.
5. **De små fælles tabeller** for de slægter, kredsen rører: linjer, skemaer, kilder, linjernes adelsnavn og linjernes stifterkandidater.

Målt i prod (kun antal): største gruppe er 6 poster, største familiekreds i ét led 30 personer, 95 % har højst 16.

### Databasen

- **`public_person_kreds(p_person_id bigint) returns jsonb`**, `STABLE`, **`SECURITY INVOKER`**. Rækkerne læses under de samme regler som i dag, så
  funktionen kan ikke vise mere, end den, der spørger, allerede kan læse. Den har ingen egen kopi af synlighedsreglen.
- **Slægtled og bognumre på en liste af personer:** en lille `SECURITY DEFINER`-funktion ved siden af `public_person_source_coordinates()`, med samme
  adgangskontrol og samme »tvivl betyder regn forfra«. Loft på antallet af id'er.
- **Linjernes stifterkandidater:** de laveste slægtled pr. kilde og linje fra trin 3's tabel, også kun de synlige. Klientens nuværende regel vælger
  mellem dem (`compareLineHead`), så reglen ikke skrives to gange.
- **Lofter:** ét id pr. kald; højst 10 led `samme_som`; højst 600 personrækker i svaret, ellers fejl `22023` og aldrig et afkortet svar.
- Et id uden synlig person giver `null`. Svaret siger ikke, om personen findes, men er skjult.
- **Ingen familie nævnes uden synlige medlemmer**, og svaret rummer ikke antal af skjulte.
- Begge funktioner på den faste liste (`c1`), gæsteadgang begrundet i `docs/decisions.md`, egen navngiven blok med opgraderingstest.

**Adgangen:** gæster må kalde kredsen, fordi den erstatter læsning, de allerede har. Det åbner intet nyt. Når hele web og app kommer bag betaling, lukkes
den samme sted som tabellerne.

### Klienten

- **Fælles bygger i `packages/core`.** Vejen fra rå rækker til `Model` flyttes ud af `web/src/data/model.ts`. `loadModel` og kredsen bruger den samme.
  Flytningen er en ren omlægning i sin egen commit, uden ændret resultat.
- **Databasen siger, hvem der er samme person.** På en kreds kan klientens kontrol af grupperne ikke bruges: den sammenligner forældre, der kan ligge
  uden for kredsen, og kan derfor både godkende og afvise forkert. Kredsen foldes derfor efter databasens svar uden kontrol.
  Det svarer til den fulde model, så længe ingen gruppe afvises. Som gæst afvises ingen i dag (målt 22/12). Redaktørens tal er ikke målt.
  **Vagt:** kontrollen køres på hele slægten, når redaktionen åbnes, og viser en besked, hvis en gruppe ikke kan foldes. Importen får samme kontrol.
- **En kreds er sin egen type** (`KredsModel`). Funktioner, der kræver hele slægten (søgning, præsens, stamtræets Kolonner, strømmen), kan ikke kaldes
  med den; det fanges af typetjekket. Personer i kanten er mærket, så »ingen børn« aldrig vises for en person, hvis børn ikke er hentet.
- **Tre svar holdes adskilt:** kredsen er på vej, personen kan ikke vises, og kredsen kunne ikke hentes. Ved fejl, eller hvis funktionen mangler,
  bruges den fulde model som i dag.
- **Tidlig start:** en meget lille fil begynder hentningen af kreds, biografi og fakta, før appen er hentet. Kun for gæster: er der gemt et login i
  browseren, begynder hentningen som i dag, når brugeren er kendt. Et svar hentet som gæst vises aldrig for en, der er logget ind, og omvendt.
- **Klik videre i familien:** navn og årstal findes allerede i kredsen og vises straks; resten hentes. Er den fulde model hentet i forvejen, bruges den.
- **»Slægtskab med dig«** kræver begge personers aner og dermed den fulde model. Den hentes kun, hvis læseren har valgt »Det er mig«, og først når siden
  er vist. Afløses af del C.
- **Billedtekster** med personer uden for kredsen slår navnene op på en id-liste.

### Hvad del B ikke ændrer

Stamtræ, søgning, »Er vi i familie?«, forsidens strøm, præsens, kort og redaktionen bruger fortsat den fulde model. Den hentes, når læseren går dertil.

## Del C: søgning og slægtskab uden hele slægten

Får sit eget design, når del B er målt. Retning: et slankt navneopslag til personvælger og søgning, og et opslag på to personers aner. Siderne
overholder tidsmålet i dag; del C handler om væksten.

## Mobil

- Den fælles bygger i `packages/core` bruges også af mobilen.
- **Mobilen bliver ved med at hente hele modellen i trin 4.** Den lokale kopi opdager, at en person er blevet skjult, ved at sammenligne med en fuld
  hentning (`mobile/src/data/lokalKopi/foraeldet.ts`). Med kredse alene kan »skjult« ikke skelnes fra »ikke hentet«, og en skjult person kunne blive på
  telefonen. Mobilens personskærm kræver først en ny måde at trække personer tilbage på. Eget issue.

## Fravalgt

- **Tabelopslag fra klienten i stedet for én funktion:** 6-8 kald efter hinanden.
- **Reglerne for sammenlægning i SQL også:** to udgaver af samme regel, der skal holdes ens. Tages op, hvis en gruppe afvises.
- **Vis navn og biografi fra personens egen række, før resten er klar:** adressen kan pege på en 1939-post, så navn og leveår kunne skifte for øjnene af
  læseren. Kredsen giver det rigtige svar første gang.
- **Gem kredse i Vercels cache:** en skjult person kunne ses, til cachen fornyes.
- **Udskift Supabases klientbibliotek:** ca. 85 kB af filen (før komprimering) bruges ikke af læsersiderne. Hører til trin 6 og kræver sin egen måling.

## Risici

| Risiko | Modtræk |
|---|---|
| Personsiden og resten af appen er uenige om en person | Test: kreds = fuld model for hver person i testdata, som gæst, medlem og redaktør |
| Et glemt opslag ligner »ingen data« | Testens efterligning af databasen fejler på ukendte kald |
| Kredsen er langsom på store familier | Måles på 20.000 opdigtede personer med kolde og varme data |
| En ny udgave af hjemmesiden, mens en fane er åben | Besked og »Prøv igen«; prøves i browsertesten |

## Færdigt, når

- **Del A:** den fælles fil er højst 185 kB (gzip), og et prøvebyg over grænsen fejler i en test. En fil, der ikke kan hentes, giver besked.
- **Kreds = fuld model** for alt, personsiden viser, for hver person i testdata: aliasser i flere led, halvsøskende, uenige udgaver, skilsmisse, fejlpost,
  flere ægteskaber, levende, private og staged personer. Som gæst, medlem og redaktør.
- **Gæsten får ikke flere personer** at se gennem kredsen end gennem tabellerne (sammenlignet række for række).
- **Personsidens antal kald og mængde data er ens** med 2.000 og 20.000 opdigtede personer.
- LCP på personsiden er højst 2,5 s på telefon med langsomt net, og CLS under 0,1. Forside, slægt og »Er vi i familie?« er ikke blevet langsommere.
- Alle tests og browsertests er grønne, og del A og B har hver sit uafhængige review.

## Rækkefølge

1. Del A (egen PR fra main).
2. Fælles bygger i core (egen commit, forrest i del B).
3. Kredsen i databasen med tests (oven på #839), derefter klienten.
4. Mål, og skriv derefter designet af del C.
