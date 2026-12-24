# Ahlefeldt (DAA 1929): forundersøgelse

Målt 2026-12-24 mod `origin/main` bd9c03d3. Ingen databaseændring. Beslutning: `docs/decisions.md` 2026-12-24. Bogtekst og navne ligger kun
lokalt i `work_1929_ahlefeldt/`. **Status: omfang og prøve er færdige; resten læses først efter projektejerens ja.**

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
| Opus | 0 fundet (13 tvivlsmærker) | 0 % |
| Sonnet | 2 (2 tvivlsmærker) | ca. 0,02 % |
| Tekstlaget | ca. 119 | ca. 1,3 % |

- Ingen tabte eller dublerede linjer. De to modeller var uenige i 3 linjer, alle om tegnsætning.
- 48 tilfældige linjer, som begge modeller var enige om, er efterprøvet i zoom: 0 fejl (loft ca. 6 % af linjerne med 95 % sikkerhed). Kontrollen
  er lavet af samme modelfamilie, så den udelukker ikke fejl, en model konsekvent overser.
- Sonnet satte fed skrift om tre kursive overskrifter; det retter en regel.
- `ocr_ark.py`'s triage ville give 57 kort på de 5 sider (ca. 2.200 i alt), næsten alle fejl i tekstlaget. Ingen af dem krævede projektejeren.

## Opsætning i forhold til 1948

Ens: slægtled, flokke med romertal, numre, der starter forfra i hver flok, `Børn: Femte Slægtled II`, spatierede navne og kursivt kaldenavn.

Anderledes, og kræver valgfrie regler i `segment_flok.py` (standarden og Bardenfleths facit skal være uændret):

- 15 linjer med romertal, eget navn og en henvisning til siden, hvor stamfaderen først står. Linjens romertal ligner en floks romertal.
- Stamfaderen til en linje kan derfor stå to steder i bogen (samme spørgsmål som mangel 11 for Bardenfleth).
- Der er ingen overskrift `Stamtavle`; stamrækken begynder på side 537.
- Dødskorset står uden komma foran, og vielser skrives `gift`, ikke `g. m.` (rammer `vielser_klassisk.py`).
- Overskriften over hver flok nævner forældrene og kan bruges som ekstra kontrol af forældreleddet.
- Mange ægteskaber inden for slægten med `se S. n`; begge parter har så en post.
