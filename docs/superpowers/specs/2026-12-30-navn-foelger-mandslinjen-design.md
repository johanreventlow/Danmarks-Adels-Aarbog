# Et slægtsnavn, der følger en person og efterkommerne

**Status:** reviewet 2026-12-30 (godkendt med rettelser, som er indarbejdet), afventer projektejeren. Bygger på [navneformer](2026-12-28-navneformer-design.md) (PR #990) og ændrer ikke den.

## 1. Problemet

I DAA 1929 fører nogle af slægten Ahlefeldt navnet Ahlefeldt-Laurvig, Ahlefeldt-Laurvig-Lehn, Ahlefeldt-Laurvig-Bille eller Ahlefeldt-Dehn. Bogen skriver
som regel kun fornavne på posterne, og databasen sætter slægtens navn på. Derfor står omkring 175 personer i linje XV som »Ahlefeldt«, selv om bogens indledning siger,
at deres gren hedder noget andet (talt i udtrækket, ikke i databasen).

- **Navnet følger ikke en trykt linje.** Linje XV begynder med »Ahlefeldt« og skifter ved én person i fjerde led. Lehn og Bille begynder ved hver sin person længere nede.
- **Hvem navnet gælder, står i bogen og er ikke ens:** nogle fik det for sig og efterkommerne på mandssiden, andre kun for sig selv. Én far fik det sammen med sin ældste
  søn, men ikke med de yngre.

`lineage.slaegtsnavn` kan ikke udtrykke det: den gælder alle i linjen. En skrivemåde (`navneform`) kan heller ikke: den forhindrer kun en gentagelse og retter ikke navnet.

| Kobling | |
|---|---|
| Roadmapmål | Visning af flere slægter (#622) |
| Led i værdikæden | Publicering: fra bogens navn til det, læseren ser |
| Leverancetype | Generel; ingen regel for en bestemt slægt eller udgave |
| Værdi | Personer i grene med eget navn får det navn, bogen giver dem |
| Færdigbevis | Afsnit 6 |
| Erstatter | Håndrettelse af hvert enkelt navn |

## 2. Løsningen

**Et slægtsnavn kan være en oplysning på en person, med bog og side.** To faktatyper i `vocab`, ingen ny tabel eller kolonne (invariant 2 og 3):

| Faktatype | Betyder |
|---|---|
| `slægtsnavn` | personen fører navnet, og det går videre til efterkommerne i mandslinjen |
| `slægtsnavn_personligt` | kun personen selv fører navnet |

**Opslaget** `private.person_slaegtsnavn(person)` fra PR #990 er allerede det ene sted, visning, sletning og søgeord spørger. Det svarer fremover med det første, der findes:

1. personens eget `slægtsnavn_personligt`, ellers personens eget `slægtsnavn`;
2. det nærmeste `slægtsnavn` opad fra far til far;
3. linjens navn og skrivemåder som i dag.

- **Far** er den ene mandlige partner i personens fødselsfamilie (`rolle = 'barn'`). Mangler kønnet hos en partner, tæller vedkommende kun som far, når det er den eneste partner, der er medlem af
  slægten. Adoptiv-, pleje- og stedbørn arver ikke. Er forbindelsen `omstridt`, standser opslaget, og linjens navn gælder. En datter får navnet; hendes børn gør ikke.
- **Navnet krydser ikke til en anden slægt:** opslaget standser, når farens linjenavn er et andet end personens. Dubletter (`samme_som`) giver ikke navnet videre til hinanden.
- **1 og 2 gælder kun personer, linjen giver præcis ét navn i dag.** Uden for slægten sættes stadig intet på, og flere forskellige navne giver stadig karantæne.
- Kun en afklaret konklusion tæller. Er flere afklarede af samme type, gælder den første (laveste `fact.id`), som for navn og titel.
- `former` er navnet selv, hvert `slægtsnavn` længere oppe i farslinjen (alle med bindestreg og med mellemrum) og linjens eget navn og dets skrivemåder. Skriver bogen udtrykkeligt et
  af de navne på en person, vises bogens ord, og intet sættes på.

Reglen for, om navnet allerede står der (`private.slaegtsnavn_i_navn`), er uændret. Bogens ord ændres aldrig; kun det viste navn.

**Én skriver:** `red_tilfoej_slaegtsnavn(person, navn, nedarves, kilde, side)`, kun for redaktionen, med samme krav til navn og kilde som `red_tilfoej_navneform`. De fire
almindelige skrivere afviser de to typer. Den tages ud med `red_tilbagetraek_fakta` og kan fortrydes.

**Genberegning:** når et `slægtsnavn` ændres, genberegnes personen og efterkommerne i mandslinjen. Det samme sker, når et barn eller en partner flyttes, eller en persons køn rettes (ny trigger på `person.koen`). Kun personer,
hvis viste navn faktisk ændres, skrives. Triggeren på familier, køn og fakta dækker hver for sig, så rækkefølgen ved sletning og fortrydelse er ligegyldig.

**Importens fart:** opslaget går kun opad, når personen har præcis ét linjenavn, og der overhovedet findes et `slægtsnavn` på en person. Triggerne går kun nedad, når den gamle eller nye
farslinje bærer et. Uden sådanne oplysninger koster ændringen derfor ét opslag i et indeks.

**Ændringslog:** de to typer kommer på listen over typer, hvis tekst vises, og den nye skriver på listen over det, der kan fortrydes.

## 3. Synlighed og sletning

- Navnet står på samme række som i dag, så en skjult person er lige så skjult.
- Faktaene følger personens egne regler for synlighed. En efterkommer kan altså vise et navn, hvis kilde står hos en skjult far. Det er bogens slægtsnavn og ikke en oplysning om faren.
- **Sletning og søgeord må ikke afhænge af, om farslinjen stadig er hel.** Slettes faren først, kan barnets arvede navn ikke længere slås op. De to søgninger får derfor alle værdier af de to typer
  hos slægtens medlemmer lagt til dagens søgeord, uanset status, og også dem, der kun står i ændringsloggen. Ingen søgeord tages væk.
- Slettes eller flyttes en far i kæden, får efterkommerne under ham linjens navn. Forhåndsvisningen før en almindelig sletning, før »Slet helt« og før en flytning siger, hvor mange det gælder.

## 4. Fravalgt

| Mulighed | Hvorfor ikke |
|---|---|
| En ny gren i `lineage` for hvert navn | Bogen har ikke de linjer. De ville stå på slægtens side som trykte linjer, hvert medlem skulle meldes ind, og en ny datter eller søn kunne glemmes |
| Skriv navnet på hver person | Omkring 175 rettelser, der ikke følger med, når en familie flyttes, og som ligner bogens egne ord |
| Kun ét faktum, der altid nedarves | Navne givet kun til én person ville skulle ophæves hos hvert barn |
| Lad importen finde navnet | Indledningens tekst om navne er for forskellig fra bog til bog. En redaktør læser den bedre |

## 5. Levering

Egen databaseblok efter #990, og ikke en del af den: #990 er prøvet og venter kun på kørslen, og PR #991 venter på den. Feltet i Redaktionen (web) kommer sammen med feltet til
skrivemåder.

| Trin | Virkning |
|---|---|
| Databaseblok | Ingen synlig ændring, før der er en oplysning |
| Felt på personens side i Redaktionen: navn, »gælder også efterkommerne«, bog og side. Viser antallet, det rammer, og dem, arven ikke når på grund af manglende køn, far eller en omstridt forbindelse, før der gemmes | Projektejeren kan selv oprette navnene |
| Data: navnene fra bogens indledning | Personerne i grenene får deres rigtige navn |

**Data venter på Ahlefeldt-importens fortrydelsesfrist** (14 dage fra 2026-12-30), eller på projektejerens ord om, at importen ikke skal fortrydes.

## 6. Færdigbevis

Test på opdigtede navne: arv gennem tre led; datter får, datters børn får ikke; nyt navn længere nede vinder; personligt navn går ikke videre; far og ældste søn alene; bogen skriver et navn fra længere oppe i kæden; yngre søn beholder det ældre navn;
adoptivbarn, ukendt far, omstridt far og ukendt køn; far fra en anden slægt; to mandlige partnere; person uden for slægten; bindestreg og mellemrum; bogens korte navn; ring i forældrene standser; flytning af barn,
kønsrettelse, udtagning, fortrydelse og sletning; ændringslog og søgeord, også når faren slettes før barnet. Farten måles på 1.300 opdigtede medlemmer, og en import af 1.300 personer måles
med og uden en oplysning mod i dag. Uden oplysninger er alle viste navne uændrede.

Begge apps får en læsbar betegnelse til de to typer, fordi de kan stå på personens side.

mobil: det viste navn følger med af sig selv. Søgningen prøves i begge apps på slægtens korte navn. Feltet kun på web.
