# Hele slægten i få, kompakte kald (#622 trin 4, del C)

Søgning, »Er vi i familie?«, personvælgeren, Min side og stamtræet henter i dag hele slægten række for række i sider à 1.000. Med flere slægter bliver
de ubrugeligt langsomme. Designet lader dem hente **de samme rækker i to kompakte kald**, og alt efter hentningen er uændret.

Afløser retningen i `2026-12-22-egne-data-622-design.md`, »Del C« (navneopslag + opslag på to personers aner). Se »Fravalgt«.

## Målingerne bag

Lokal målestand, opdigtede personer med realistiske navnelængder, gæst, telefon med langsomt net (1,6 Mbit/s, 150 ms, CPU 4x). »Klar« er, når begge
personfelter kan bruges, eller søgeresultaterne står der. Det største element (LCP) siger intet her: det er 1,6 s, mens siden stadig er ubrugelig.

| | I dag | Prototype |
|---|---|---|
| »Er vi i familie?« og søgning klar, 2.000 personer | 3,8 s | 3,1 s |
| »Er vi i familie?« klar, 20.000 personer | 17,5-19,7 s | 9,0 s |
| Kald på »Er vi i familie?«, 2.000 / 20.000 personer | 24 / 72 | 15 / 15 |

På hjemmesiden (gæst, 1.726 synlige personer, 23/12) er begge sider klar efter 3,9 s i dag.

Hvor ventetiden bliver af: `family_member` hentes i 25 sider og `person` i 20, og hver side venter på den forrige. Fødenavne hentes i tre led, hvor id'erne
sendes med i adressen (over 40 kB pr. kald). Beregningen på telefonen er ca. 3 s.

Databasens tid som gæst ved 20.000 personer: 0,45 s for personerne og 0,7 s for familierne. Gæstens grænse er 3 s.

Målestanden pakker data som Supabase (gzip), og navnene fylder 23 byte pr. person komprimeret mod 26 for de rigtige.

## Løsningen

### Databasen

To nye funktioner, `STABLE`, **`SECURITY INVOKER`**, uden parametre. Hver returnerer ét `jsonb`-objekt med `version` og rækkerne i samme form som `public_person_kreds`:

- **`public_slaegt_personer()`**: de kolonner fra `person`, som `loadModel` henter, som rækker sorteret på `id`.
- **`public_slaegt_familier()`**: `family_member` (samme orden som i dag), afklarede `samme_som`-kanter, postmarkeringer, og rækkerne
  bag skilsmisser, fødenavne, adelsnavne og »forældre ukendt« (fakta, afklaret konklusion, valgt påstand, kildehenvisning).

Fast `search_path`, ingen adgang for `PUBLIC`, og udtrykkelig adgang for `anon` og `authenticated`. Rækkerne læses under de samme regler som i dag. Funktionerne kan derfor ikke vise mere, end den, der spørger, allerede kan læse i tabellerne.
De er delt i to, så hver har god afstand til gæstens grænse på 3 s, og så de kan hentes samtidig.

Slægtled og bognumre hentes som nu (`public_person_source_coordinates_samlet`). De små tabeller (linjer, skemaer, kilder, ejendomme) hentes som nu.

Egen navngiven blok med opgraderingstest; begge på den faste liste (`c1`); gæsteadgangen begrundes i `docs/decisions.md`. Når web og app kommer bag
betaling, lukkes de samme sted som tabellerne.

### Klienten

- **`loadModel`** bruger de to kald og den afkodning, kredsen allerede har (`modelRaekker` i `web/src/data/kreds.ts`). `bygModel`, sammenfoldningen,
  slægtskabsberegningen og søgereglerne ændres ikke.
- **Tilbagefald til tabellerne kun, når funktionen mangler** (`PGRST202`, `42883`) eller versionen er ukendt, og da straks, uden genforsøg. Hjemmesiden kan
  derfor merges før og efter databaseændringen.
- **Alle andre fejl** giver ét genforsøg (ud over Supabase-klientens egne ved netudfald og 503; derfor hentes de to funktioner med GET) og derefter fejlskærmen med »Prøv igen«, som `person` og `family_member` gør i dag. Et tilbagefald ville svare på en
  travl database med 24-72 ekstra kald og skjule en varig fejl.
- **Tilbagefaldet fjernes fra webben**, når funktionerne har været i prod i 30 dage uden problemer. Punktet står i #622.
- **Tilbagefaldet flyttes til sin egen fil**, der kun hentes, når det bruges. Appens fil er 184,0 kB mod loftet på 185, så den må ikke vokse.
- **Skilsmisser:** alt i det samlede kald lykkes eller fejler på én gang, så »ukendt« kan ikke blive til »ingen«. Tilbagefaldet beholder sin regel.
- **Fødenavne, adelsnavne, postmarkeringer og »forældre ukendt«** kunne før mangle hver for sig, uden at siden fejlede. Nu fejler de sammen med resten.
  Det er prisen for ét kald og grunden til tidskravet nedenfor.
- **Nye felter** i et svar er tilføjelser. En ændring, som gamle faner eller installerede apps ikke kan læse, får et nyt funktionsnavn.
- **Redaktøren** bruger de samme kald. Reglerne i databasen giver redaktøren de samme ekstra rækker som i dag.

### Mobilen

Mobilen henter også hele slægten (`mobile/src/data/load.ts`) og kan bruge de samme kald og den samme afkodning. Den fulde hentning bevares, så den lokale
kopi stadig opdager skjulte personer. Egen PR efter webbens, med måling på telefon.

## Hvad det ikke løser

Mængden vokser stadig med antallet af personer. Ved 20.000 er siderne klar efter 9 s, og beregningen på telefonen fylder 3 af dem. Det er en
halvering, men **målet om hurtige sider med ti gange så mange personer nås ikke med dette skridt alene.** Derfor to senere skridt, når der kommer flere slægter:

1. Et direkte link til »Er vi i familie?« med to personer henter kun de to personers aner. I dag er den største kreds af aner 131 personer og 15 led.
2. Søgning og personvælger henter kun navnelisten.

**Grænsen for at gå i gang:** når basen når 5.000 personer, eller når siderne på hjemmesiden er over 4 s om at blive klar (målestanden giver
ca. 4 s ved 5.000). Den, der importerer en ny slægt, måler med det samme script efter importen; det står i #622.

## Fravalgt

- **Én liste pr. kolonne i stedet for rækker.** Sparer 7 kB i dag (ca. 35 ms) og 126 kB ved 20.000 personer (ca. 0,6 s), men kræver ny afkodning og kan
  forskyde en kolonne uden fejl.
- **Større sider** (hæv grænsen på 1.000 rækker). Grænsen gælder hele API'et og beskytter alle tabeller.
- **Hent siderne samtidig i stedet for efter hinanden.** Prøvet med 2, 4 og 8 ad gangen. 15,5-19,4 s ved 20.000 personer. Hver side koster en gennemgang af
  hele tabellen, så gevinsten forsvinder. Et resultat på 11 s viste sig at skyldes et opslag, der fejlede og blev sprunget over.
- **Kun en navneliste til søgningen nu.** 1.594 af 2.223 poster indgår i en gruppe af poster for samme person, og kontrollen af grupperne bruger 2.091 af
  2.820 familierækker. Navnelisten skulle altså have næsten alle familierne med, og stamtræet ville stadig være langsomt.
- **Kun de to personers aner nu.** Hurtigst til direkte links, men personvælgeren kræver stadig alle navne, og de fleste besøg begynder dér.
- **Søgning i databasen.** Reglerne for stavemåder, titler, årstal og rækkefølge ville findes to steder, og hvert tastetryk ville blive et kald.
- **En færdigbygget fil.** Slægten må ikke ligge åbent i en fil (`docs/decisions.md` 2026-12-23), og en skjult person kunne ses, til filen fornyes.

## Risici

| Risiko | Modtræk |
|---|---|
| Et felt eller en række mangler, så modellen ændrer sig uden fejl | Test: rækkerne er ens med tabelvejens, række for række, som gæst, medlem og redaktør |
| Funktionen bliver for langsom i prod | Højst 1,5 s som gæst, målt i generalprøven og lige efter; ellers rulles blokken tilbage, og siden bruger tabellerne |
| Tilbagefaldet ruster, fordi det sjældent bruges | En browsertest tvinger det, og det fjernes efter 30 dage |
| Appens fil vokser over loftet | Byggetesten; tilbagefaldet ligger i sin egen fil |

## Færdigt, når

- **En gæst får ingen levende, private eller staged personer** i nogen af listerne, heller ikke som id i familier, `samme_som` eller fødenavne.
- Rækkerne fra de to kald er **ens med tabelvejens** for hele testdata, som gæst, medlem og redaktør. **Facit er tabelvejen skrevet i SQL**
  (`pk.fuld()` i `tests/sql/test-person-kreds-622.sh`), udvidet med »forældre ukendt« og dens kildehenvisning. Testen, der binder kredsens kolonner til
  `loadModel` (`kredsKolonner.test.ts`), peges mod tilbagefaldsfilen.
- Hver funktion bruger højst 1,5 s som gæst i prod.
- Modellen, søgningens resultater og slægtskabsberegningen er uændrede på testdata.
- På målestanden er »Er vi i familie?« og søgningen klar på højst 3,2 s ved 2.000 personer og højst 9,5 s ved 20.000.
- På hjemmesiden er de målt før og efter og blevet hurtigere. Forside, person og slægt er ikke blevet langsommere.
- Browsertest af den nye vej, af »funktionen mangler« og af en fejl, der giver fejlskærmen. De fælles testsvar kender de to kald, så ingen browsertest
  kører gennem tilbagefaldet uden at sige det.
- Appens fil er højst 185 kB. Alle tests er grønne, og der er et uafhængigt review.

## Rækkefølge

1. Databasen: blok, tests, verify-enhed, `c1`, linje i `docs/decisions.md` (også hvorfor funktionerne ingen parametre og intet loft har), generalprøve. Egen
   PR; prod kræver ja og kommer før merge.
2. Webben: `loadModel`, tilbagefald, paritetstestens liste (`web(...)`, til mobilen følger), måling.
3. Mobilen: samme kald, egen PR.
