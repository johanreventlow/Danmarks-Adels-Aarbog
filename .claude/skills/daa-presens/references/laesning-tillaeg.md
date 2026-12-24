# Tillæg til læsevejledningen: præsenslister

Gælder sammen med `daa-extract/scripts/ocr_laesning_brief.md`. Hvor de to er uenige, gælder tillægget. Eksemplerne er opdigtede.

## Hvilke linjer

- Læs hele siden, men skriv kun linjer fra det afsnit, opgaven nævner (fx REVENTLOW). Naboslægters linjer springes over, også
  når de står øverst eller nederst på samme side. Afsnittet slutter ved næste slægts overskrift (REVENTLOW CRIMINIL er en
  anden slægt).
- Hver side er delt i tre udsnit med overlap (`-0` øverst, `-1` midt, `-2` nederst). En linje, der står i to udsnit, skrives én gang.
- Oversigtstavlen (navne forbundet med streger) skrives linje for linje som `#tavle <tekst>`.

## Skrifttyper bærer betydning

| I bogen | Skriv |
|---|---|
| KAPITÆLER i et navn (kaldenavnet) | `{sp:Hans}` med almindelig stor og lille skrift |
| kapitæler i et navn, der står i kursiv | `{spk:Hans}` |
| *kursiv* (personen er død) | `{k:tekst}` |
| overskrift midt på linjen, fx II LINJE, 1. GREN, SØSTRE, FARFARS FARBROR | `**II LINJE**` |
| kursiv kuldoverskrift, fx *af 1. ægteskab:* | `{k:af 1. ægteskab:}` |

Kursiv kan begynde og slutte midt i en post: en afdød mand gift med en nulevende har kun sin egen del i kursiv. Markér præcis
det, der er kursivt, og se efter på hver linje. Markeringer lægges ikke inden i hinanden:
`{k:Greve }{spk:Hans}{k: Peter, * 1. maj 1901, † 2. juni 1970,} g. 3. juli 1930 m. {sp:Karen} Holm`.

## Tegn

- `*` foran en fødselsdato er fødselstegnet. Et lille hævet `°` efter et navn skrives `°`; det er et andet tegn end `1°`.
- Et stort mellemrum eller `...` for en ukendt dato skrives som trykt.
- Postnumre skrives præcis, som de står: `1.`, `a.`, `1)`, `a)`, `(1`, `(2`. En indrykning skrives ikke.
- Bopæl står i `[ ]`, sogn og forældre i `( )`. Begge skrives med.
