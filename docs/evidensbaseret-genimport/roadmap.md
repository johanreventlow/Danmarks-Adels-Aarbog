# Evidensbaseret genimport — styrende roadmap

**Myndighed:** Autoritativ prioritering for genimportprogrammet
**Status:** Ét aktivt programmål ad gangen

## Aktivt programmål

**Trin 7b — fælles import af von Walstorp, von Muggele og Revenfeld (DAA 2018-20, s. 370–384 og 404–412). De tre slægter er udgivet i prod (2026-12-26); trinnet er ikke færdigt.**
Beslutningspunktet efter trin 6 er lukket med »fortsæt med 7b« (decisions 2026-12-01). Leverancen er én samlet
importvej for en ny slægt, inkl. opret-benet (B4) og de runder Reventlow fik i separate omgange; beviset dækker
oprettelse af en ny slægt, ikke »en tredje årbog«. [Spec'en](../superpowers/specs/2026-12-01-7b-samlet-importvej-design.md)
er godkendt (decisions 2026-12-02). L0 ([plan](../superpowers/plans/2026-12-02-7b-l0-fundament.md)) er færdig: import-enheden og
skrivelisten er i prod (§76, PR #585); før/efter-sammenligningen, den id-frie indholdshash, afgørelsespakken, den
generelle manifestbygger og runnerens importsti er bevist lokalt, i CI (PR #594) og på en
prod-kopi ([kopibevis](../superpowers/plans/7b-l0/kopibevis.md)). L1a ([plan](../superpowers/plans/2026-12-03-7b-l1a-evidens.md)) er færdig: writerne for
S0-S4 er i prod (§89), og hele evidenskæden (3 strukturer, 104 records, 101 personaer, 1.409 forslag, 44
headeroperationer, 93 placeringer) er kørt på en prod-kopi med grøn sammenligning, »Reventlow uberørt«,
indholdshash og fuld `db-verify` ([kopibevis](../superpowers/plans/7b-l1a/kopibevis.md)). To fund er
afgjort af projektejeren 2026-12-07 (decisions): udskudte rækker (S8) er mindst 1, så mekanismen bygges, og
Reventlows preview ville placere 11 records, som 5c-1 med vilje lod stå uplacerede (planlæggeren mangler 5c-1's
forælder-barn-krydstjek). L1b (rygrad og fortrydelse): writerne og fortrydelsen er i prod siden 2026-12-20 (§100), og resterne — sikrere
dødsgrundlag, tillægsgodkendelsen og et hurtigere fortrydelsesvindue — siden 2026-12-22 (§108, PR #787). Importkæden er merget (PR #786), og en målekørsel på en
prod-kopi fandt tre databasefejl, som er rettet i prod 2026-12-23 (§112, PR #864).
**Importen er i prod:** skrevet skjult 2026-12-25 og udgivet 2026-12-26 af projektejeren (137 personer, 92 biografier og 3 slægter, 0 levende),
med en efterfølgende redaktionel rettelse af bl.a. køn, forældreforbindelser og tre datoer ([historik §116](../database-historik.md)). Importen kan
skjules og udgives igen, men ikke længere fortrydes. Visningen pr. slægt (S13) er merget på web, telefon og i Redaktionen; telefonen får den ved
næste telefonbyg.
**L2 er i prod 2027-01-01:** 87 øvrige oplysninger (titler, tilnavne, »nævnt«, dåb, begravelser, en orden og vielser) som tillæg ([historik §141 og §142](../database-historik.md)).
**L3 er i prod 2027-01-02:** 105 oplysninger om godser, embeder, hofembeder, rang og militær tjeneste (109 forhold, 19 nye godser og 34 nye organisationer) som tillæg
([historik §145 og §146](../database-historik.md)).

**Ikke nået:** de sidste adlinger og adelsnavne, slægternes
indledninger (S10) og færdigbeviset i spec'ens §10 som helhed. Trin 6's færdigbevis (a)-(c) blev nået 2026-11-22
([færdigbevis](trin6-faerdigbevis.md)). Status,
modenhed pr. led og gates: [status.md](status.md). Sektionen her og status' »Aktivt programmål« skal sige det samme.

## Styrende rækkefølge

Når C3 har nået sin stopport, er rækkefølgen:

1. Narrativer knyttes entydigt til konkret source record (#152).
2. Permanente writer-/batchmekanismer generaliseres (#153).
3. 2018-20 får fase A-ækvivalent provenance (#149).
4. Den fælles fortolkningskæde og klausulgranularitet færdiggøres (#147/#148).
5. Placement/membership og én identitetsvej konsolideres (#150/#151).
6. Kæden køres ende-til-ende på begge referenceudgaver. Færdigbevis: (a) 1939's
   klausuler, fortolkning, identitet, placement og publicering går gennem de samme
   operationer som 2018-20; (b) læseren ser fakta med kildehenvisning i
   persondetaljen (B11); (c) et medlemskab kan bæres af to kilder — en anden kildes
   placement bekræfter (`corroborated`) i stedet for at give konflikt (B6).
   **Projektets mål slutter her** (decisions 2026-10-28).

   **Beslutningspunkt efter trin 6:** projektejeren vurderer, om PoC'en leverer
   værdi for læser og redaktør, og hvad en fortsættelse koster. Udfaldet
   registreres i `docs/decisions.md`: stop, fortsæt med 7a, eller forelæg
   foreningen en fortsættelse. Trin 7 planlægges ikke før det.
7. *Mulig fortsættelse, ikke en del af projektets mål.* En tredje årbog beviser,
   at kun en lille profil og dokumenterede vokabularudvidelser kræves. Trinnet er
   delt i to (B3), og kandidat-årbogen vælges, før det specificeres. 7b og
   foreningens samlede data forudsætter foreningens accept:
   - **7a** — en ny udgave af en slægt, der allerede findes: identitetsafstemning
     mod den eksisterende bestand med kun profil og vokabular.
   - **7b** — en ny slægt uden eksisterende bestand: segmenteringsprofil, oprettelse
     af personer, familier og fakta, placement og publicering uden `load_daa.R`.
     Kræver spec for opret-benet først (B4).

### Før en ny stamtavle begynder

Besluttet 2026-12-25 (decisions). Gælder stamtavler efter de tre igangværende importer: 7b, Bardenfleth (DAA 1948) og Ahlefeldt (DAA 1929).
Punkterne tages i rækkefølge:

1. **De tre igangværende importer gøres færdige.** Ingen ny slægt begyndes før det.
2. **Én fast godkendelsesprøve, som alle bøger skal bestå.** Den må ikke nøjes med importens egen dækningskontrol; resultatet holdes op mod
   et facit, der er lavet uden om importen.
3. **Genkendelse af samme person på tværs af slægter måles og løses.** En ægtefælle i én stamtavle har ofte sin egen post i en anden.
4. **Én slægt mere fra DAA 1929 eller DAA 1948 som gentagelsesprøve.** Færdigbevis: den importeres med en profil og data, uden ny kode og
   uden databaseændring. Først da må flere slægter fra de samme årbøger tages efter hinanden.

En årbog med en ny opstilling kræver fortsat egen forundersøgelse og tilpasning. Rækkefølgen ændrer ikke det aktive mål eller beslutningen om
præsenslisterne (#883), og den giver ikke lov til import i prod; hver import kræver stadig projektejerens ja.

Den samlede plan (decisions 2027-01-02) bekræfter rækkefølgen og lægger til, hvad der sker efter punkt 4: fire tal fra gentagelsesprøven skrives ned
(projektejerens timer, antal afgørelser, antal kørsler og antal fejl, den faste prøve fangede), og projektejeren vælger retning ud fra dem. Først da afgøres,
om importens styring skal skrives ny.

Roadmaprækkefølgen må kun ændres gennem en begrundet beslutningspost i
`docs/decisions.md`. En implementerende agent må ikke selv omprioritere
programmet.

## Adgangskrav til nye planer

Enhver ny plan eller implementeringsopgave inden for scope skal angive:

1. Hvilket roadmapmål den tilhører.
2. Hvilket led i den fælles værdikæde den lukker.
3. Om leverancen er generel, en udgaveprofil eller midlertidig legacy-afvikling.
4. Hvilken redaktionel eller brugerrettet værdi den muliggør.
5. Hvilket konkret bevis der gør leverancen færdig.
6. Hvilke parallelle eller ældre workflows den erstatter.
7. Sit review-budget (antal runder og modeller) på én linje i spec-hovedet.
   Overskridelse kræver én linje i `docs/decisions.md` (B13).

Kan en opgave ikke besvare disse seks spørgsmål, er den som udgangspunkt uden
for scope og kræver en udtrykkelig beslutning, før den planlægges.

## Modenhedstilstande

Funktionalitet beskrives med præcis én af disse tilstande:

- `specificeret`
- `isoleret implementeret`
- `integreret ende-til-ende`
- `produktionsverificeret`

Tests af et isoleret fundament er ikke bevis for, at den samlede funktion er
færdig. Et roadmapmål flyttes kun til en højere tilstand på grundlag af det
konkrete bevis, som målet selv kræver.

## Kontrollerede afbrydelser

Et akut dataintegritets- eller produktionsproblem må afbryde roadmappet, når
det registreres som en afgrænset hændelse med indgangsgrund, slutkriterium og
tilbagevenden til det aktive mål. Hændelsen må ikke stiltiende blive et nyt
programspor. Den registreres med én linje i `docs/decisions.md` (grund, slutkriterium,
tilbagevenden), når den begynder (B13).

## Hvad der er parkeret

Spor H og M samt nye 1939-undtagelsesfaser er parkerede, medmindre de kræves
af det aktive programmål eller en udtrykkelig beslutning.

## Ændringsmyndighed

Roadmaprækkefølgen må kun ændres ved projektejerens begrundede beslutningspost
i `docs/decisions.md`. Visionen ændres ikke af roadmapet.
