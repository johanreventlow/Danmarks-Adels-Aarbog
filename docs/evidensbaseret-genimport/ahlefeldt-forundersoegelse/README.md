# Ahlefeldt (DAA 1929): forundersøgelse

Målt 2026-12-24 mod `origin/main` bd9c03d3. Ingen databaseændring. Beslutning: `docs/decisions.md` 2026-12-24. Bogtekst og navne ligger kun
lokalt i `work_1929_ahlefeldt/` i hovedcheckouten. **Status: hele stamtavlen er læst (projektejerens ja 2026-12-24), teksten er
kontrolleret og delt op i poster, og alle personer er udtrukket. Udtrækket er ikke klar til import. DAA 1982-84 er fravalgt nu.**

## Resultat

| | Antal |
|---|---|
| Sider læst af både Opus og Sonnet | 224 af 224 |
| Linjer i den samlede tekst | 9.373 |
| Poster / linjer i stamtavlen / flokke | 1.380 / 15 / 336 |
| Linjer, opdelingen ikke kan placere | 0 |
| Flokke uden forælder, henvisninger uden flok | 0 og 0, efter 14 rettelser af bogens henvisninger |
| Mulige nulevende slægtsmedlemmer | 60 |
| Mulige nulevende ægtefæller | 3 |

**Tekst.** De to modeller var reelt uenige på 46-47 linjer, og på 27 steder afveg et ciffer fra tekstlaget. 436 linjer blev valgt ud, og 320 af dem er
set på scanningen; resten fulgte en klar regel. Én læsning er stadig usikker: et årstal på PDF 603 (1655, måske 1635). 72 tilfældige linjer, som
ingen havde set efter, blev til sidst holdt op mod scanningen: 0 fejl (loft ca. 4 % af linjerne med 95 % sikkerhed). Kontrollen er lavet af Claude,
ikke af et menneske. Bogens egne trykfejl er bevaret i teksten.

**Årstal.** Fødsel, død, vielse og forældre er regnet efter for umulige rækkefølger. Tre steder, der ser forkerte ud (PDF 547, 564 og 567), er set på
scanningen og står sådan i bogen. De øvrige udslag kommer mest af ægtefællers andre ægteskaber.

**Opdeling.** `segment_flok.py --form fortloebende` med to låste filer uden navne: `rettelser-daa-1929-ahlefeldt.json` (trykfejl i henvisninger) og
`facit-daa-1929-ahlefeldt.json`. Standardformen er uændret; Bardenfleths tre facit består.

```
python3 .claude/skills/daa-extract/scripts/segment_flok.py work_1929_ahlefeldt/verificeret-samlet.txt --form fortloebende \
  --rettelser .claude/skills/daa-extract/references/segment-profiles/rettelser-daa-1929-ahlefeldt.json \
  --facit .claude/skills/daa-extract/references/segment-profiles/facit-daa-1929-ahlefeldt.json
```

**Mod bogens egne tal (side 537):**

| | Bogen | Opdelingen |
|---|---|---|
| Linje IV | 75 | 75 |
| Linje XIII | 263 | 263 |
| Linje XV | 211 | 203 |
| Hele stamtavlen | 1.405 | 1.366 (1.380 minus 14 stamfædre, der står to steder) |

Bogen opgiver også antal nulevende i 1929. Det er en stærkere kontrol, for den viser, om en levende person er overset:

| Nulevende i 1929 | Bogen | Opdelingen |
|---|---|---|
| Linje IV | 9 | 9 |
| Linje XIII | 90 | 91 |
| Linje XV | 84 | 85 |

Ingen linje har færre nulevende end bogen. De 8, der mangler i linje XV, er derfor efter alt at dømme døde før 1929 og påvirker ikke listen over mulige
nulevende. Hvem de er, og hvorfor resten af stamtavlen er 31 under bogens tal, er ikke forklaret. Der er ikke fundet en tabt post: antallet af
nummererede begyndelser er sammenlignet med tekstlaget side for side, de ni sider med flere numre i tekstlaget er set efter (alle var almindelig tekst), og
numrene i flokkene er uden huller. Bogen kan have talt anderledes. Tre dublerede numre er trykfejl i bogen.

**Mulige nulevende.** 60 slægtsmedlemmer: 59 med egen post og én, som bogen kun nævner i en henvisning til en flok, der ikke er trykt. Dertil 3
ægtefæller uden fødselsår i bogen. Listen ligger kun lokalt (`mulige-nulevende.md`)
og skal bruges, når en senere import afgør, hvem der er skjult. De er udtrukket som alle andre (projektejerens beslutning 2026-12-24).

De øvrige 209 poster uden eget fødsels- eller dødsår er alle født senest 1850 efter årstal i posten eller hos forældre og børn.

## Udtræk af personerne

Alle 1.380 poster er udtrukket, også mulige nulevende (projektejerens beslutning 2026-12-24). Resultatet ligger kun lokalt i
`work_1929_ahlefeldt/udtraek/resultat/`: `personer.html` (søgbar oversigt med bogens tekst), `personer.csv`, `aegteskaber.csv` og `personer.json`.

| | Antal |
|---|---|
| Poster / personer (14 stamfædre står to steder og er koblet) | 1.380 / 1.366 |
| Mænd / kvinder (poster) | 741 / 639 |
| Med fødsel / med død | 1.007 / 976 |
| Ægteskaber / med navngiven ægtefælle / med ægtefællens forældre | 828 / 826 / 351 |
| Godser / embeder på hovedpersonerne | 819 / 1.777 |
| Poster med en note om tvivl i tolkningen | 233 |

**Metode.** To Sonnet-læsere udtrak hver post uafhængigt med ordrette værdier. Et script kontrollerede, at hver værdi står i posten, og at årstal,
kors og vielser går op. 169 poster, hvor læserne var uenige eller et mærke ikke var dækket, blev afgjort af Opus ud fra posten.

**Kontrol.** Alt er lavet af Claude, intet af et menneske.

- Ingen værdi, der ikke står i bogens tekst, og intet dødsfald hos en mulig nulevende.
- 62 tilfældige poster er læst mod teksten: 0 fejl i navn, fødsel, død og vielser. Embeder og korte omtaler (»nævnes <år>«) kan mangle enkelte steder.
- 22 ægtepar inden for slægten står i begge parters poster og kunne kobles automatisk. Fødsels- og dødsår stemmer hos dem alle.
- 40 kontroludslag og 20 poster med udækkede mærker er tilbage. Alle er set efter mod posten: forlovelser, omtalte tredjepersoner, ægteskaber
  uden ordet »gift« og bogens egne trykfejl.

**Bruges ikke til importen.** Importen kræver, at hver oplysning er bundet til bestemte klausuler i bogens tekst. Dette udtræk er bundet til hele posten
og kan ikke omsættes. Alle poster udtrækkes derfor igen i importens form; det gamle udtræk bruges som uafhængig kontrol af det nye. Forløbet står i
[planen](../../superpowers/plans/2026-12-24-ahlefeldt-import.md) og valgene i [tillægget](../../superpowers/specs/2026-12-24-ahlefeldt-tillaeg-design.md).

## Prøveimport af hele bogen (2026-12-26)

Hele bogen er kørt gennem importkæden på en lokal engangsbase, fra kildetekst til aktivering, skjul og fortryd. Der er intet skrevet i prod.

| | Antal |
|---|---|
| Personer (som ventet ud fra bogen) | 2.132 |
| Heraf mulige nulevende, skjult | 59 |
| Familier / børn i familier | 796 / 1.355 |
| Poster med placering / stamfædre koblet som samme person | 1.380 / 14 |
| Fødsler / dødsfald som datofakta på slægtens egne poster | 932 / 640 |

- **Forældre:** ingen børn har andre forældre end i opdelingen. 94 børn har kun den ene forælder i basen, og 10 (flokkene VI.7.II og X.7.III) har ingen,
  fordi faderens post ikke henviser til dem. De rettes i Redaktionen.
- **Gæst i den aktiverede kopi:** 0 fakta, familierækker, relationer og tekster om de 59.
- **Datoer:** 74 fødsler og 269 dødsfald står kun i teksten: 224 er uafklarede, 107 er ikke en ren dato (fx med sted), og 12 har kun dag og måned.
  De står med bogens ord på en privat liste til Redaktionen. Reglen for poster, hvor alle årstal er senest 1850, giver 206 af datoerne
  (beslutningsudkast i `docs/decisions.md`).
- **Det langsomme trin er forklaret og rettet i udkastet (26/12).** Skrivningen af de 2.950 navne og datoer tog 54 minutter i én transaktion. Målt på kopier af basen
  lige før trinnet, på en travl maskine, var der to årsager:
  - `private.validate_interpretation_promotion_items` fandt den nyeste version af alle fortolkninger, hver gang den skulle bruge én. Prisen vokser med hele
    basen og rammer derfor også prod. Rettet i udkastet: 0 forskelle i 1.965 svar mod den gamle udgave. Alene uden prøven først: 814 sekunder før rettelsen.
  - Prøven ruller sine rækker tilbage, og autovacuum noterer så 0 rækker i `fact`, `assertion` og `conclusion`. Databasen læser dem derefter helt igennem ved
    hvert faktum. Det sker kun, når tabellerne er tomme i forvejen, som i den syntetiske base; det skal bekræftes på en kopi af prod.
  - Med rettelsen og uden den forkerte statistik: 323 sekunder for hele trinnet efter en prøve, heraf ca. 50-90 sekunder til afslutningen.

## DAA 1982-84

Ikke undersøgt. Filen findes ikke i `Årbøger/`, og projektejeren sagde 2026-12-24 nej til at gå videre med den nu. 1929 rummer intet om tiden efter 1929,
heller ikke hvad der siden skete med de 183, bogen regner for nulevende.

## Placering i roadmappet

Forberedelse, ikke et aktivt programmål (7b er uændret, og Bardenfleth er næste slægt). Værdikædeled: kildetekst og afgrænsning af poster.
Færdigbevis for forundersøgelsen: verificeret tekst, en opdeling, der går op med bogens egne tal, og en liste over mulige nulevende.

## Omfang

| | Ahlefeldt 1929 | Bardenfleth 1948 |
|---|---|---|
| PDF-sider | 499-722 (224) | 516-542 (27) |
| Tekstsider / billedsider | 194 / 30 (499-525, 644, 683, 704) | 20 / 7 |
| Linjer / tegn uden mellemrum | ca. 9.000 / 352.000 | 909 / 34.600 |
| Poster | ca. 1.400 (bogen opgiver 1.405 fødte medlemmer) | 88 |
| Linjer i stamtavlen | 15 (I-XV) | 2 (A, B) |
| Mulige nulevende (født efter 1906, uden kendt død) | ca. 50 | 6 |

Tabellen er fra før læsningen; de endelige tal står under Resultat. De ca. 1.400 poster og ca. 50 mulige nulevende er grove tal fra det urettede tekstlag. Bogen oplyser selv antal medlemmer i alt og nulevende i
1929 for hver af de tre hovedlinjer; de tal bruges som kontrol af opdelingen.

## Scanning og tekstlag

- 1-bit-scanning på 900 dpi (1948: ca. 300 dpi) med ABBYY-tekstlag på alle tekstsider. Billederne skaleres til 300 dpi gråtone, før de læses.
- Skriften er fed: store F/P og G/O/Q har næsten samme form. Læserne får et tillæg til briefen om det.
- Tekstlaget har ikke ét eneste rigtigt dødskors; det skriver `t`, `f` eller `+`. De fede overskrifter over børneflokkene er dårligt læst.

## Prøven

Fem sider (532, 541, 600, 668, 715: indledning, middelalder, 1600-tallet, 1800-tallet, nyere tid), 240 linjer, ca. 9.100 tegn. Opus og Sonnet læste
hver for sig; uenigheder og tvivl er afgjort af Claude mod scanningen i fuld opløsning, ikke af et menneske.

| Vidne | Tegn, der afviger | Andel |
|---|---|---|
| Opus | 0-2 (13 tvivlsmærker) | højst ca. 0,02 % |
| Sonnet | 1-3 (2 tvivlsmærker) | højst ca. 0,03 % |
| Tekstlaget | ca. 119 | ca. 1,3 % |

- Ingen tabte eller dublerede linjer. De to modeller var uenige i 3 linjer, alle om tegnsætning; i to
  af dem er det uklart, om en plet er tryk eller snavs. Prøven kan ikke rangordne modellerne.
- Intet menneske har efterprøvet tallene endnu.
- 48 tilfældige linjer, som begge modeller var enige om, er efterprøvet i zoom: 0 fejl (loft ca. 6 % af linjerne med 95 % sikkerhed). Kontrollen
  er lavet af samme modelfamilie, så den udelukker ikke fejl, en model konsekvent overser.
- Sonnet satte fed skrift om tre kursive overskrifter; det retter en regel.
- `ocr_ark.py`'s triage ville give 57 kort på de 5 sider: 39 er kun bogstavfejl i tekstlaget, 10 er en models tvivlsmærke, 3 er
  uenighed mellem modellerne, 4 skyldes, at prøvesiderne ikke er i træk, og 1 er skrifttype. Kun de 13 (tvivl og uenighed) kræver en afgørelse,
  dvs. ca. 500 steder i hele stamtavlen, og Claude kunne afgøre alle 13 mod scanningen.

## Opsætning i forhold til 1948

Ens: slægtled, flokke med romertal, numre, der starter forfra i hver flok, henvisningen til børnenes slægtled og flok sidst i posten, spatierede navne og kursivt kaldenavn.

Anderledes, og dækket af den valgfrie form `fortloebende` i `segment_flok.py` (de to vielsespunkter og stamfædrene er ikke løst):

- En titel kan stå mellem nummer og navn (»2. Hr. «, »1. Greve «, »4. Comtesse «). Standardformen genkendte derfor kun 22 af 35 poster på fire
  prøvesider.
- 15 linjer med romertal, eget navn og en henvisning til siden, hvor stamfaderen først står. Linjens romertal ligner en floks romertal.
- Stamfaderen til en linje kan derfor stå to steder i bogen (samme spørgsmål som mangel 11 for Bardenfleth).
- Der er ingen overskrift `Stamtavle`; stamrækken begynder på side 537.
- Dødskorset står uden komma foran, og vielser skrives `gift`, ikke `g. m.` (rammer `vielser_klassisk.py`).
- Overskriften over hver flok nævner forældrene og kan bruges som ekstra kontrol af forældreleddet.
- Mange ægteskaber inden for slægten med `se S. n`; begge parter har så en post.

## Mangelliste til importvejen

Holdt op mod specen for ældre udgaver. Listen er fra forundersøgelsen; hvordan hvert forhold løses, står i tillægget ovenfor. Tallene er
grove og kommer fra det urettede tekstlag, undtagen nr. 1, 2, 6 og 7, som er målt på den færdige opdeling. »Afgørelse« kræver en ny regel og projektejerens svar; »form« er en sprogform eller et testtilfælde.

| # | Forhold i 1929 | Omfang | Art |
|---|---|---|---|
| 1 | Ægtefæller, der kan leve i dag; specen kan kun oprette slægtsmedlemmer som levende | 3 | Afgørelse |
| 2 | En linjes stamfader står som kort henvisningspost i en ældre linje og med fuld post i sin egen; børnene hører til den fulde | 14 par | Afgørelse |
| 3 | Ægteskaber inden for slægten; begge parter har en post med samme vielse | en del af ca. 78 sidehenvisninger | Afgørelse |
| 4 | Vielser skrives `gift`, `gift 1° … 2° …`; ægtefællens andre ægteskaber kan stå uden for parentes | ca. 80 i parentes, mindst 2 udenfor | Form |
| 5 | Dødskors uden komma, `† s. A.`, `† o.` og `(<år>—†)`, hvor korset slutter en ejerperiode og ikke er en dødsdato | ca. 12, 36 og 8 | Form |
| 6 | Personer uden eget fødsels- eller dødsår; dødsreglens version 2 dækker dem ikke | 210; de 209 er født senest 1850 efter familiens årstal | Afgørelse |
| 7 | Børnehenvisninger uden slægtled eller i løbende tekst | Løst i formen `fortloebende` | Form |
| 8 | Overskriften over hver flok nævner forældrene | ca. 62 nævner også ægteskabets nummer | Dækket af specens D5 |

Punkt 6 er det tungeste: en regel ud fra flokkens eller forældrenes år kan gøre en levende person synlig, hvis den tager fejl, og skal vurderes særskilt.

## Spørgsmål, der kan ende hos projektejeren

- **Mulige nulevende:** én samlet liste med 60 slægtsmedlemmer og 3 ægtefæller. De er udtrukket; spørgsmålet er kun, hvem der skal være skjult ved en
  import. Uden svar er de skjult som levende.
- **Poster uden eget årstal om fødsel eller død:** 210. Familiens årstal viser, at 209 er født senest 1850. En regel om det skal
  vurderes særskilt (mangel 6).
- **Stamfædre, der står to steder (14):** én fælles regel, »én person efter bogens henvisning«.
- **Stikprøve:** ca. 100 tilfældige linjer, den eneste menneskelige kontrol af teksten. Ikke lavet.

## Uden for det godkendte interval

- PDF 879-884 (»Henvisninger«) og 885-892 (»Tilføjelser og Rettelser«) nævner slægten på 881, 882, 883 og 886. Læst 24/12 efter en særskilt beslutning:
  ingen rettelser til stamtavlen i 1929 og én supplerende oplysning (side 886, én afdød person). Den tilføjes i Redaktionen efter en import, med sin egen
  side som kilde.
- DAA 1982-84 findes ikke i `Årbøger/` (mappen springer fra 1979-81 til 1985-87). Fravalgt af projektejeren nu.
