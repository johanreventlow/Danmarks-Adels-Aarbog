# Præsenslister som kilde og løbende korrektur — koncept

Status: **foreslået**; venter på projektejeren. Sag: #883. Tal og metode: [forundersøgelsen](../../evidensbaseret-genimport/praesenslister-forundersoegelse/README.md).

**Anbefaling: fortsæt, men justér rækkefølgen.** Udtræk og sammenligning virker på alle seks lister for Reventlow (1997-2014). Det, der mangler, er
importvejen: den kan i dag hverken skrive om nulevende eller om personer, vi allerede har. Næste skridt er derfor
[tillægget](2026-12-24-praesenslister-kendte-personer-design.md) efter 7b's første import, ikke flere udtræk.

**Rettet 2026-12-24 efter merge:** den første udgave overså, at importvejen ikke kan skrive om kendte personer, og sagde, at alt fra en liste er usynligt, til det
publiceres. Begge dele er rettet her og i mangellisten.

| Adgangskrav (roadmap) | Svar |
|---|---|
| 1. Roadmapmål | Forberedelse. Listerne er en ny udgave af en kendt slægt, altså roadmappets 7a. Det aktive mål (7b) ændres ikke |
| 2. Led i kæden | Kilde, kildeposter og påstande er løst tørt. Kobling, godkendelse og publicering er kun beskrevet |
| 3. Generel / profil | Generel parser for listernes opstilling siden 1997, men kun prøvet på Reventlow. Udgaven er parametre, sidetal og en rettelsesfil |
| 4. Værdi | Slægter med en gammel stamtavle får nye personer, dødsfald og vielser; redaktøren får en liste over det, bøgerne er uenige om |
| 5. Færdigbevis | 313 af 313 poster placeret, 0 ulæste linjer, alle familiebånd kontrolleret, forskelle fordelt på fem udfald, ark til projektejeren |
| 6. Erstatter | `load_presens.R` og trin ③-⑤ i `/daa-presens`; julidesignets »indlæs først, forbind bagefter« (se Kobling) |
| 7. Reviewbudget | Én Claude-review af grenen (spec og kode). Ingen Codex på bogtekst |

## Hvad listerne er værd

- **De udfylder et hul.** Af 142 nulevende slægter i registret er ca. 101 sidst trykt med fuld stamtavle før 1960 (skøn).
- **De fylder det godt.** Holdt op mod Reventlow-stamtavlen fra 1939 gav listerne 75-80 af 114 personer, som den ikke havde, og om de kendte bl.a. 22
  dødsdatoer og 24 vielsesdatoer, som var nye eller mere præcise. Alle 114 findes i stamtavlen fra 2018-20.
- **De er næsten rigtige.** 188 af 196 datoer (96 %) stemmer med 2018-20. To af de otte afvigelser afgør 1939 til stamtavlens fordel; seks er åbne.
- **De retter sig selv.** Hver ny liste gav ca. 12 nye eller ændrede oplysninger om kendte personer. Tre gange blev en dato rettet, og hver
  gang gav 2018-20 den nyeste liste ret.

Tallene har to forbehold. Stamtavlen 2018-20 kan bygge på listerne, så enighed er ikke et uafhængigt bevis. Og seks lister, der gentager samme dato, er ét
vidne: de afviger samlet fra stamtavlen i flere tilfælde.

## Regler

**Kilde.** Hver liste er sin egen kilde med bog, side og linje. Posten gemmes ordret, men bopælen er maskeret. Kursiv betyder afdød. Overskrifter som
»Brødre« er set fra grenens overhoved og skifter, når overhovedet dør; de gemmes som kildetekst, og de faktiske familiebånd udledes. Listernes linje- og
grennumre har aldrig fulgt stamtavlernes. De er en adresse i bogen og må ikke blive en placering i stamtavlen.

**Kobling.** En kildepost bindes til højst én person i evidenskæden. Julidesignet ville oprette alle på ny og forbinde dem med `samme_som`; for Reventlow
ville det give mindst 114 dubletter og 0 nye personer. Koblingen kræver samme fulde fødselsdato og fælles navn, eller et familiebånd og fælles navn. Resten
vises som mulige træf og kobles ikke. For Reventlow blev der 0 tilbage mod 2018-20 og ét, da kun 1939 var kendt.

**Fem udfald, og hvem der afgør:**

| Udfald | Hvad der sker | Godkendelse |
|---|---|---|
| Bekræftet | Endnu en kilde på samme oplysning; konklusionen er uændret | Samlet pr. liste |
| Nyt | Ny påstand og konklusion | Samlet pr. type; nye personer vises med navn |
| Ændret (stilling, titel) | Et nyt faktum med udgaven som kilde; det gamle bevares | Samlet pr. liste |
| Modstrid (fødsel, død, vielse, forælder) | Begge påstande gemmes; konklusionen står, til et menneske ændrer den | Ét kort pr. styk |
| Ikke genfundet | Kun en note. **Aldrig** »død« | Ingen |

Hver samlet godkendelse bindes til arkets kontrolsum, så indholdet ikke kan skifte bagefter. For Reventlow blev det 7 kort i alt.

**Standard ved modstrid.** Stamtavlen beholder pladsen, indtil nogen afgør andet: den har kilder og detaljer, som listen mangler. Den nyeste liste vinder
kun over ældre lister.

## Nulevende

- **Synligheden ændres ikke.** `person.levende` og RLS afgør den. En påstand har intet kladdefelt: om en afdød, synlig person er den synlig, så snart den er
  skrevet. Derfor godkendes hele arket først, og alt, der kan ses, udgives i én transaktion, hvor der før commit tælles som gæst: 0 levende.
- **Børn med, bopæl ikke** (projektejeren 2026-12-24). Eksporten stopper, hvis en del af en bopæl står andre steder end der, hvor den også er trykt.
  Værnet kan kun kende en bopæl, der står i `[ ]`, som bogen skriver den; det gjorde den hver gang i de seks lister. Det fanger også bøjede, i to delte,
  spatierede og de fleste sammensatte former, men ikke et postnummer delt i to grupper.
  Håndskrevne rettelser skal derfor stadig ses efter.
- **Livsstatus gættes ikke, og den forældes.** Dødstegn giver »afdød«, en post uden dødstegn »levende, da bogen udkom«. Ægtefæller og forældre uden
  dødstegn er »uoplyst« og skjules som levende. En liste må aldrig gøre en person med kendt død levende: 2 af de 48 »levende« i 2012-14 er siden døde.
- **Importvejen har mindst fem låse**, der hver især stopper en nulevende: godkendelsen og bindingen kræver begge en offentlig person, bindingen kræver
  `levende=false`, kildeposten skal selv have et dødsgrundlag, og nye personer oprettes altid som døde. De må kun åbnes sammen med et værn, der sætter og bevarer `levende`, og en test, der tæller som gæst.

## Rækkefølge

1. **7b's første import** (aktivt mål, uændret).
2. **Tillægget:** [én import pr. liste, der opdaterer dem, vi har, og opretter nye](2026-12-24-praesenslister-kendte-personer-design.md). Dækker mangel 0, 2, 2a, 3, 3a, 5, 6 og 8 i
   [mangellisten](../../evidensbaseret-genimport/praesenslister-forundersoegelse/README.md#mangelliste). Mangel 9 skal løses først. Oprettelsen bygger oven på Bardenfleths ændringer.
3. **Reventlow 2012-14** som første liste. Alle 89 personer i den findes i stamtavlen 2018-20, så importen skal ikke oprette nogen,
   men den kræver punkt 2. Derefter de fem ældre.
4. **Bardenfleth:** stamtavlen 1948 først, så dens lister ovenpå. Listerne kræver tillæggets anden del, hvor nye børn og ægtefæller oprettes. Listerne kan måske også vise, hvem af de seks mulige nulevende der lever.
   Kræver, at databehandlingen er afklaret (#630).

## Det skal projektejeren afgøre

1. **Placering:** afgjort 2026-12-25: punkt 2-3 er næste mål efter 7b (`docs/decisions.md`).
2. **Databehandling (#630 punkt 1):** aftale, region og lagring/træning, før andre slægter end Reventlow læses.
3. **Dødslisterne:** bøgerne fra 2003-05 og frem har også en samlet liste over døde. Den ville forklare, hvem der er faldet ud. Den er ikke frigivet til læsning.

## Ikke med

Databaseændringer, import, nye skærmbilleder, andre slægter og automatisk godkendelse.
