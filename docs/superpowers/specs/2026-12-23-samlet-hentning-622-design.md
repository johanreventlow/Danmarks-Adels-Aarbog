# Hele slægten i få, kompakte kald (#622 trin 4, del C)

Søgning, »Er vi i familie?«, personvælgeren, Min side og stamtræet henter i dag hele slægten række for række i sider à 1.000. Med flere slægter bliver
de ubrugeligt langsomme. Designet lader dem hente **de samme rækker i to kompakte kald**, og alt efter hentningen er uændret.

Afløser retningen i `2026-12-22-egne-data-622-design.md`, »Del C« (navneopslag + opslag på to personers aner). Se »Fravalgt«.

## Målingerne bag

Lokal målestand, opdigtede personer med realistiske navnelængder, gæst, telefon med langsomt net (1,6 Mbit/s, 150 ms, CPU 4x). »Klar« er, når begge
personfelter kan bruges, eller søgeresultaterne står der. Det største element (LCP) siger intet her: det er 1,6 s, mens siden stadig er ubrugelig.

| | I dag | Prototype |
|---|---|---|
| »Er vi i familie?« klar, 2.000 personer | 3,8 s | 3,0 s |
| Søgning klar, 2.000 personer | 3,8 s | 3,0 s |
| »Er vi i familie?« klar, 20.000 personer | 19,7 s | 6,9 s |
| Kald, 20.000 personer | 72 | 15 |
| Data fra databasen, 20.000 personer | 735 kB | 293 kB |

Hvor de 19,7 s bliver af: `family_member` hentes i 25 sider og `person` i 20, og hver side venter på den forrige. Fødenavne hentes i tre led, hvor id'erne
sendes med i adressen (over 40 kB pr. kald). Beregningen på telefonen er ca. 3 s.

Databasens tid som gæst ved 20.000 personer: 0,45 s for personerne og 0,7 s for familierne. Gæstens grænse er 3 s.

**Forbehold:** de opdigtede navne gentager sig mere end de rigtige. Rigtige navne fylder 18 byte pr. person komprimeret (målt som gæst på 1.726 personer),
så 20.000 rigtige personer fylder ca. 370 kB og ikke 90. Det lægger omkring 1,5 s til de 6,9 s.

## Løsningen

### Databasen

To nye funktioner, `STABLE`, **`SECURITY INVOKER`**, uden parametre. Hver returnerer ét `jsonb`-objekt med `version`:

- **`public_slaegt_personer()`**: de kolonner fra `person`, som `loadModel` henter, sorteret på `id`. Én liste pr. kolonne, ikke ét objekt pr. person.
- **`public_slaegt_familier()`**: `family_member` (én liste pr. kolonne, samme orden som i dag), afklarede `samme_som`-kanter, postmarkeringer, og rækkerne
  bag skilsmisser, fødenavne, adelsnavne og »forældre ukendt« (fakta, afklaret konklusion, valgt påstand, kildehenvisning).

Fast `search_path`, ingen adgang for `PUBLIC`, og udtrykkelig adgang for `anon` og `authenticated`. Rækkerne læses under de samme regler som i dag. Funktionerne kan derfor ikke vise mere, end den, der spørger, allerede kan læse i tabellerne.
De er delt i to, så hver har god afstand til gæstens grænse på 3 s, og så de kan hentes samtidig.

Slægtled og bognumre hentes som nu (`public_person_source_coordinates_samlet`). De små tabeller (linjer, skemaer, kilder, ejendomme) hentes som nu.

Egen navngiven blok med opgraderingstest; begge på den faste liste (`c1`); gæsteadgangen begrundes i `docs/decisions.md`. Når web og app kommer bag
betaling, lukkes de samme sted som tabellerne.

### Klienten

- **`packages/core`** får afkodningen: fra listerne tilbage til præcis de rækker, `bygModel` får i dag. Kender den ikke `version`, eller har listerne ikke
  samme længde, er det en fejl og aldrig et halvt svar.
- **`loadModel`** bruger de to kald. `bygModel`, sammenfoldningen, slægtskabsberegningen og søgereglerne ændres ikke.
- **Tilbagefald:** mangler funktionen, er versionen ukendt, eller fejler kaldet efter ét genforsøg, hentes tabellerne som i dag. Hjemmesiden kan derfor
  merges før og efter databaseændringen, og ændringen kan rulles tilbage uden at siden går ned.
- **Tilbagefaldet flyttes til sin egen fil**, der kun hentes, når det bruges. Appens fil er 184,0 kB mod loftet på 185, så den må ikke vokse.
- **Uændret betydning af fejl:** kan skilsmisser ikke læses, er de »ukendt« og ikke »ingen«. Det gælder nu kun i tilbagefaldet, fordi alt i det samlede kald
  lykkes eller fejler på én gang.
- **Redaktøren** bruger de samme kald. Reglerne i databasen giver redaktøren de samme ekstra rækker som i dag.

### Mobilen

Mobilen henter også hele slægten (`mobile/src/data/load.ts`) og kan bruge de samme kald og den samme afkodning. Den fulde hentning bevares, så den lokale
kopi stadig opdager skjulte personer. Egen PR efter webbens, med måling på telefon.

## Hvad det ikke løser

Mængden vokser stadig med antallet af personer. Ved 20.000 er siderne klar efter 7-8 s, og beregningen på telefonen fylder 3 af dem. Det er en stor
forbedring, men ikke målet. Derfor to senere skridt, når der kommer flere slægter:

1. Et direkte link til »Er vi i familie?« med to personer henter kun de to personers aner. I dag er den største kreds af aner 131 personer og 15 led.
2. Søgning og personvælger henter kun navnelisten.

**Grænsen for at gå i gang:** når basen når 5.000 personer, eller når siderne på hjemmesiden er over 3,5 s om at blive klar. Skrives i #622.

## Fravalgt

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
| Afkodningen forskyder en kolonne | Længderne kontrolleres; test med tomme felter i alle kolonner |
| Funktionen bliver for langsom i prod | Måles i generalprøven og som gæst lige efter; tilbagefaldet holder siden i gang |
| Tilbagefaldet ruster, fordi det sjældent bruges | Testen ovenfor bruger det som facit, og en browsertest tvinger det |
| Appens fil vokser over loftet | Byggetesten; tilbagefaldet ligger i sin egen fil |

## Færdigt, når

- **En gæst får ingen levende, private eller staged personer** i nogen af listerne, heller ikke som id i familier, `samme_som` eller fødenavne.
- Rækkerne fra de to kald er **ens med tabelvejens** for hele testdata, som gæst, medlem og redaktør. Testdata har levende, private og staged personer.
- Modellen, søgningens resultater og slægtskabsberegningen er uændrede på testdata.
- På målestanden er »Er vi i familie?« og søgningen klar på højst 3,1 s ved 2.000 personer og højst 8 s ved 20.000.
- På hjemmesiden er de målt før og efter og blevet hurtigere. Forside, person og slægt er ikke blevet langsommere.
- Mangler funktionerne, virker siderne som i dag (browsertest).
- Appens fil er højst 185 kB. Alle tests er grønne, og der er et uafhængigt review.

## Rækkefølge

1. Databasen: blok, tests, generalprøve (egen PR; prod kræver ja).
2. Webben: afkodning i core, `loadModel`, tilbagefald, måling.
3. Mobilen: samme kald, egen PR.
