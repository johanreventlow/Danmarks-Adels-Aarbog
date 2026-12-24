# Ahlefeldt (DAA 1929): forundersøgelse

Målt 2026-12-24 mod `origin/main` bd9c03d3. Ingen databaseændring. Beslutning: `docs/decisions.md` 2026-12-24. Bogtekst og navne ligger kun
lokalt i `work_1929_ahlefeldt/` i hovedcheckouten. **Status: omfang og prøve er færdige; resten læses først efter projektejerens ja.**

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

De ca. 1.400 poster og ca. 50 mulige nulevende er grove tal fra det urettede tekstlag. Bogen oplyser selv antal medlemmer i alt og nulevende i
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

Anderledes, og kræver valgfrie regler i `segment_flok.py` (standarden og Bardenfleths facit skal være uændret):

- En titel kan stå mellem nummer og navn (»2. Hr. «, »1. Greve «, »4. Comtesse «). `segment_flok.py` genkender derfor kun 22 af 35 poster på fire
  prøvesider.
- 15 linjer med romertal, eget navn og en henvisning til siden, hvor stamfaderen først står. Linjens romertal ligner en floks romertal.
- Stamfaderen til en linje kan derfor stå to steder i bogen (samme spørgsmål som mangel 11 for Bardenfleth).
- Der er ingen overskrift `Stamtavle`; stamrækken begynder på side 537.
- Dødskorset står uden komma foran, og vielser skrives `gift`, ikke `g. m.` (rammer `vielser_klassisk.py`).
- Overskriften over hver flok nævner forældrene og kan bruges som ekstra kontrol af forældreleddet.
- Mange ægteskaber inden for slægten med `se S. n`; begge parter har så en post.

## Spørgsmål, der kan ende hos projektejeren

- **Mulige nulevende:** én samlet liste med ca. 50 slægtsmedlemmer og ca. 13 ægtefæller (6 født efter 1906, ca. 7 uden fødselsår i vielser
  efter 1900). Uden svar regnes de for levende.
- **Poster uden eget årstal om fødsel eller død:** ca. 315, næsten alle ældre. 11 nævner et årstal efter 1906, og 74 har slet intet årstal. Forslag
  til regel: dateres efter flok og forældre; kun resten bliver spørgsmål.
- **Stamfædre, der står to steder (op til 14):** én fælles regel, »én person efter bogens henvisning«.
- **Stikprøve:** ca. 100 tilfældige linjer, den eneste menneskelige kontrol af teksten.

## Uden for det godkendte interval

- PDF 879-884 (»Henvisninger«) og 885-892 (»Tilføjelser og Rettelser«) nævner slægten på 881, 882, 883 og 886. De kan rumme rettelser til stamtavlen og
  kræver en særskilt beslutning. Ikke læst.
- DAA 1982-84 findes ikke i `Årbøger/` (mappen springer fra 1979-81 til 1985-87), så sammenligningen kan ikke laves, før filen er der.
