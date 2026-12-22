# Forundersøgelse: Bardenfleth (DAA 1948) gennem importvejen

Godkendt af projektejeren 2026-12-22 (»gå i gang med de fire punkter«, alle poster med). Kort design; ingen database.

| Adgangskrav (roadmap) | Svar |
|---|---|
| 1. Roadmapmål | Forberedelse af næste slægt efter 7b. Ændrer ikke det aktive mål |
| 2. Led i kæden | Kilde og segmentering (S1), tørt. Grundlag for personer (S5) og familier (S6) |
| 3. Generel / profil | Generel segmenter for DAA's klassiske stamtavleform; udgaven er kun parametre og facit |
| 4. Værdi | Projektejeren kan afgøre de uafklarede personer nu, og 7b's huller er kendt, før næste import planlægges |
| 5. Færdigbevis | Alle poster placeret, 0 ulæste linjer, hver børneflok har præcis én forælder, tal låst i facit |
| 6. Erstatter | Intet. Frosne loadere bruges ikke |
| 7. Reviewbudget | Én Claude-review af diffen. Ingen Codex på bogtekst; koden må Codex gerne se |

## Mål

1. Beslutningen om kandidaten (`docs/decisions.md` 2026-12-22).
2. En tør segmentering af alle poster, som kan gentages og kontrolleres.
3. En lokal liste over alle poster med bogens livsoplysning, hvor projektejeren afgør de uafklarede.
4. En mangelliste til 7b-vejen.

Ikke-mål: DDL, profilregistrering, faktaudtræk, prøveimport og ægtefæller som egne poster. En fiasko ville være en post,
der falder ud uden at stå på en liste, eller bogtekst i det offentlige repo.

## Bogens form

Numrene starter forfra i hver børneflok. En adresse er derfor (linje, slægtled, flok, nr.), ikke (linje, nr.), som 7b's
generelle segmenter bruger. En flok med ét barn har intet nummer. Forælderens post ender med en henvisning til flokken,
fx »Børn: Sjette Slægtled II«. Henvisningen giver forældreleddet uden gæt og er samtidig kontrollen.

## Tilgange

- **A. Udvide 7b's generelle segmenter.** Den kræver entydige numre pr. linje, og filen ligger midt i 7b's kæde. Fravalgt.
- **B. Bruge 1939-segmenteren.** Samme bogform, men bygget til en anden OCR-kilde uden markering af skrifttyper. Fravalgt.
- **C. Nyt, lille modul til den verificerede tekst med markeringer (valgt).** Markeringerne (`{sp:…}` om navnet, `**…**` om
  flokkens overskrift) gør reglerne få og strenge. Prisen er en segmenter mere; om den skal samles med 1939's, afgøres,
  når en udgave mere er læst på samme måde.

## Regler

- Alt, reglerne ikke genkender, tælles som ulæst og stopper kørslen. Intet gættes.
- Et dubleret trykt nummer bevares og får et løbenummer i nøglen.
- Livsoplysningen læses kun af personens egen del af posten, aldrig af ægtefællens. Er det tvetydigt, går posten til
  projektejeren.
- Udskrift til skærmen er kun antal. Lister skrives med `private_io` (0600) i `work_1948_bardenfleth/`.
