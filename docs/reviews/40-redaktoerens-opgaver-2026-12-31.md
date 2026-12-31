# Review 40: redaktørens opgaver fra start til slut (2026-12-31)

**Grundlag:** main @ `c39ac9017` og kladden #1015 (etape 3c) @ `9ae1198b6`. Intet er rettet; rapporten er kun fund og forslag. Bestilt i #552.

**Sådan er det prøvet:** Redaktionen kørte lokalt i en browser mod en lokal testdatabase bygget af `schema.sql` og `db-rls.sql`, med 72 opdigtede personer i to
udgaver. Rettelserne blev altså gemt og fortrudt af databasens egne funktioner, ikke af attrapper. Prøvet i 1280 px og 390 px. Den rigtige database er ikke rørt.

## 1. Kort fortalt

De fem opgaver fra #552 kan alle løses, og »Fortryd« virkede hver gang. Den samlede personside er god: få trin, og den siger før »Gem«, hvad læserne ser.

Svaghederne ligger **omkring** rettelsen: når redaktøren skal vælge en anden person, når noget usandsynligt gemmes, og når kilden ikke er registreret.
Det vigtigste fund er vinduet, hvor man vælger et barn, en partner eller »samme person«. Det finder dårligere end resten af redaktionen og opfordrer så til at oprette
personen igen (R40-01).

#1015 løser det største problem på telefon: menuen dækker ikke længere siden. Der er ikke fundet noget i #1015, der taler imod at merge den.

## 2. Opgaverne

| Opgave | Trin | Resultat |
|---|---|---|
| Ret en læsefejl, fra læsersiden | 4 klik: »Ret denne side«, »Ret«, »Vi har læst bogen forkert«, »Gem« | Virker. Leveårene følger med, og kvitteringen siger det |
| Tilføj en bedre oplysning med kilde | »Ret«, »Jeg har en bedre oplysning«, felter, »Gem« | Virker, når kilden er registreret i forvejen (R40-05) |
| Ret et embede | »Ret«, felter, »Gem« | Virker for rolle og periode. Forkert organisation kan ikke rettes; det siger siden selv |
| Find og fortryd en ændring | #1015: 1 klik fra Overblik. Main: find først personen, derefter historikken | Virker. #1015 er en klar forbedring |
| Håndtér en person, der står i to udgaver | »Sammenlign udgaver«, »Bekræft«, »Bekræft som samme person« | Virker, men kan ikke startes fra den samlede personside (R40-07) |
| Læg to stavemåder af et gods sammen | Vælg det andet gods, »Læg sammen« | Virker, og teksten forklarer, hvad der sker |
| Opret en ægtefælle fra personen | »+ Nyt partnerskab«, opret, gemmes og kobles | Virker. Kan fortrydes i to skridt, koblingen først (R40-02, R40-04) |
| Læsefejl på telefon, fra søgning | #1015: 6 tryk, hvoraf 1 er en omvej (R40-11). Main: menuen fylder over halvdelen af skærmen | Virker i #1015 |

## 3. Fund i både main og #1015

Hvert fund er set i browseren i mindst den ene udgave, medmindre andet står; den anden er sammenholdt i koden. Linjenumre er fra main.

| Id | Vægt | Hvad sker der? | Forslag |
|---|---|---|---|
| **R40-01** | Høj | **Valg af barn, partner og »samme person« kan give dubletter og forkerte koblinger.** Vinduet søger kun på præcis tekst i navnet. »christian 1725« og stavemåden »Reventlov« giver »Ingen træffere«, og over det står »+ Findes ikke? Opret …«, selv om personen findes og kan findes med listens egen søgning. En person i to udgaver står som to helt ens linjer uden udgave. Højst 40 vises, uden at det siges *(læst i koden)*. `Redaktion.tsx:4000-4004` | Brug listens søgning, og vis udgave, linje og nummer. Sig til ved flere end 40 |
| **R40-02** | Middel | **Umulige årstal gemmes uden et spørgsmål.** Prøvet: født 1890 og død 1743, en ny person født 1890 og død 1740, og et barn født 1868 af en far født 1692. Appen advarer allerede om barnets alder (`mobile/src/data/eraAdvarsel.ts`); hjemmesiden gør ikke. »31. februar 1690« vises som forstået og afvises først ved »Gem« med »Den nye værdi er ugyldig« | Spørg før »Gem«, men lad redaktøren fortsætte; bogen kan jo skrive det. Flyt appens regel til `@daa/core` |
| **R40-03** | Middel | **»Forældre ukendt« står øverst på alle personer i den gamle visning, også når forældrene er registreret.** Det kan gemmes uden et spørgsmål. Bagefter er personen markeret med ukendte forældre, mens siden stadig viser dem. `Redaktion.tsx:2783` | Flyt den ned til Familie, og spørg, når der er registrerede forældre |
| **R40-04** | Middel | **En familie, redaktøren selv har oprettet, hedder »Fra DAA 2018-20«,** både i listen og på familiearket. Udgaven læses af personerne i familien, ikke af familien selv, så bogen får æren for noget, den ikke siger. `familieArk.ts:25`, `FamilieArkVisning.tsx` | Skriv »Oprettet af redaktionen« |
| **R40-05** | Middel | **En kirkebog eller et skifte kan ikke registreres som kilde.** Den eneste vej til en ny kilde er »+ Ny udgave« ved biografien, og den laver altid en DAA-udgave (`Redaktion.tsx:1373`). Redaktøren kan kun skrive en note, og læserne ser så »Redaktionens oplysning« uden kilde | »+ Ny kilde« i kildefeltet. `red_opret_kilde` findes, så det ventes ikke at kræve en databaseændring |
| **R40-06** | Middel | **Personlisten ved siden af en åben person viser ikke udgaven.** En person i to udgaver står to gange og kan ikke kendes fra hinanden. Familier har allerede fået udgaven på af samme grund. `PostListe.tsx:87` | Vis udgave og nummer også for personer |
| **R40-07** | Middel | **Den samlede personside siger intet om »samme person«.** Står personen kun fra én udgave, er der hverken en knap eller et link til at koble den til den anden; man skal selv kende den gamle visning eller »Sammenlign udgaver« | Et link nu. Forslag til dubletter hører til etape 6 |
| **R40-08** | Lav | »Sammenlign udgaver«: den øverste »Bekræft« spørger »Bekræft uden at se sammenligningen?«, også når sammenligningen er åben. `SammenlignUdgaver.tsx:623` | Spørg kun sådan, når den er lukket |
| **R40-09** | Lav | To beskeder hjælper ikke videre: »Cyklus: barn 21 er ane til en partner i familie 2«, og »Ændringen kan ikke fortrydes herfra, fordi andet bygger på den«, uden at sige hvad | Navne i stedet for numre, og nævn, hvad der skal fortrydes først |
| **R40-10** | Lav | I den gamle visning kan bl.a. oplysningerne, »+ Nyt partnerskab«, »+ Tilføj hverv« og »+ Marker som samme person« kun bruges med mus, fordi de ikke er rigtige knapper | Rettes, når delene flytter til arbejdsbordet i etape 4-6 |

## 4. Fund kun i #1015

| Id | Vægt | Hvad sker der? | Forslag |
|---|---|---|---|
| **R40-11** | Middel | **På telefon fører søgning og lister til den gamle visning, mærket »Bedst på computer«,** selv om den samlede side passer fint til telefonen. Hver rettelse koster et ekstra tryk på »Åbn samlet« | Lad telefonen åbne den samlede side. Den gamle er standard efter aftale, så det er projektejerens valg |
| **R40-12** | Lav | Listerne er 286 px brede på telefon, så cirka en fjerdedel af skærmen står tom, og lange navne kortes af. `PostListe.tsx` | Fuld bredde på telefon |
| **R40-13** | Lav | »Seneste ændringer« viser kun navnet. Fire personer med samme navn kan ikke kendes fra hinanden | Leveår efter navnet. Svaret fra databasen har dem ikke, men browseren har personlisten |

## 5. Kendt i forvejen

Set igen og derfor ikke talt med: menuen, der dækker siden på telefon i main (#868, løst i #1015), koder som `forældre_ukendt` i historikken (#842),
»tekst ændret« ved et embedes periode (#868), organisationer og kilder uden rettelse (#555, etape 5), at udgavernes uenighed ikke kan afgøres (etape 6), og at en
tom familie ikke kan fjernes (#552-samtalen; en netop oprettet familie forsvinder dog med »Fortryd«).

## 6. Hvad det betyder for etape 3-7

1. **Nu, som én lille PR (kun web):** R40-01 og R40-06. De forebygger forkerte data, og begge handler om at vise udgaven og bruge den søgning, der findes.
2. **Derefter:** R40-02, R40-03 og R40-05, også kun web.
3. **Med etape 4 (godser og familier):** R40-04, R40-09 og R40-10.
4. **Med etape 6:** resten af R40-07.
5. R40-11 til R40-13 kan tages i #1015 eller lige efter.

## 7. Ikke dækket

- **Biografier, historier, billeder, kortredaktøren, forældre-konflikter, kildepersonaer og sletning** er ikke gennemgået.
- **En rigtig telefon og appens egen redaktion.** »Telefon« er her en smal browser.
- **Rigtige data:** svartid, lange lister, og hvor tit fundene rammer, er ikke målt.
- **Projektejerens egen brug.** Trin og tvivl er vurderet af en model, der kender koden; en redaktør kan gå i stå andre steder.
