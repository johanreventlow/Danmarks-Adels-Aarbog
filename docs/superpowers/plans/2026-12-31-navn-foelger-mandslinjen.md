# Et slægtsnavn, der følger mandslinjen — plan

Design: `docs/superpowers/specs/2026-12-30-navn-foelger-mandslinjen-design.md`. Godkendt af projektejeren 2026-12-31 (»Ja, byg det efter PR 990«). Eksemplerne er
opdigtede. Én PR: databaseblokken `slaegtsnavn-mandslinje` og feltet i Redaktionen (web). Blokken køres i prod, før PR'en merges.

## Enklere end designet

| Designet | Planen | Hvorfor |
|---|---|---|
| Egen skriver `red_tilfoej_slaegtsnavn`; de fire almindelige afviser typerne | Ingen ny skriver. De to typer oprettes, rettes, udtages og fortrydes som enhver anden oplysning på en person, med kildevælgeren | Vejen findes og er prøvet. En skrivemåde på en linje havde ingen; det har en person |
| Triggerkroppene fra #990 udvides | Egne triggere, der kun kalder den nye genberegning | PR #991 ændrer de samme kroppe; så er rækkefølgen ligegyldig |
| Værdien vises i ændringsloggen | Loggen siger, at et slægtsnavn er registreret, men ikke hvilket | Ét ord i en funktion på 380 linjer, der skulle med i blok og tilbagerulning |
| Forhåndsvisning viser antallet, også ved sletning og flytning | Udgår. Navnet kan ses på efterkommerne straks og fortrydes samlet | Tre funktioner mere, én med kontrolsum. Tages op, hvis det savnes |

## Databasen

`vocab`: `slægtsnavn` og `slægtsnavn_personligt`. Alle nye funktioner i `private`, uden EXECUTE til nogen klientrolle.

| Funktion | Gør |
|---|---|
| `person_linjenavn(person)` ny | Den nuværende krop af `person_slaegtsnavn`: linjens navn og former |
| `slaegtens_far(person, linjenavn)` ny | Faren efter designets regel: fødselsfamiliens eneste mand, eller eneste partner uden kendt køn, når der ingen mand er; altid med samme ene linjenavn; aldrig en omstridt forbindelse |
| `person_slaegtsnavn(person)` ændret | Linjenavnet. Har personen præcis ét, og findes der et af de to fakta på nogen person: eget personligt navn, ellers eget, ellers nærmeste opad. `former` er designets, hver med bindestreg og med mellemrum. Standser ved en ring |
| `regen_mandslinje(personer)` ny | Genberegner personerne og alle deres efterkommere, hvis gemte navn ikke følger reglen, i id-orden. Går også gennem døtre; det koster kun opslag |
| `trg_regen_mandslinje()` ny | Se nedenfor |
| `slaegtsnavne_registreret()` ny | Alle værdier af de to typer, også fra ændringsloggen |
| `navn_i_log_navne`, `bogtekst_soegenavne` ændret | Får de værdier lagt til for en person med mindst ét linjenavn. Intet ord tages væk |

**Triggeren** sidder på `conclusion` (kun de to typer), `assertion` (det samme), `family_member`, `person.koen`, `person_lineage_membership` og `person_external_id`.
De to sidste, fordi farens linjenavn afgør, om navnet går videre. Den gør intet, når der ikke findes et `slægtsnavn` på nogen person (ét indeksopslag). Ellers går den kun
nedad, når personen, dens forældre eller de gamle eller nye familiers partnere har et opad i slægten. Ved `conclusion` og `assertion` går den altid nedad.

`lineage`-ændringer genberegner allerede alle medlemmer, og opslaget læser kilderne og ikke de gemte navne, så rækkefølgen er ligegyldig.

Uden fakta af de to typer er alle viste navne uændrede, så blokken kræver ingen genberegning, og kørslen prøver, at alle gemte navne stadig følger reglen.

## Klienterne

- `packages/core`: betegnelserne »Slægtsnavn« og »Slægtsnavn (kun personen)« (personens side i begge apps).
- web: to felter i `FELT_FAKTATYPE` og på listen »Tilføj oplysning«: »Slægtsnavn, også for efterkommerne« og »Slægtsnavn, kun personen«. Mobilen får ikke feltet.

## Ændret efter review og under bygningen

- Planens review (Claude Fable) fandt den kunne bygges efter rettelser. Et navn uden bogstaver eller med parentes springes over i opslaget. Er farens køn ukendt, tæller han
  kun, når han er den eneste partner i slægten.
- Hjælpere tilføjet: `bindestregsformer` og `person_eget_slaegtsnavn`.
- »Tilføj« lægger navnet på personen i den nyeste udgave. Har den, navnet begynder ved, også en nyere udgaves person, skal det ses efter, før navnene oprettes.
- Redaktionen tilbyder kun de to felter for født i slægten, og kun i den samlede visning.
- Slutreviewet (Claude Fable) fandt, at enhver rettelse tidligt i et stort træ blev langsom, så snart der fandtes ét navn: 3,4 sekunder for et køn på roden af 1.300
  opdigtede. `slaegtsnavn_opad` afgør nu billigt, om der er et navn på eller over personen, før noget genberegnes; samme rettelse tager 1-2 millisekunder.

**Kendte grænser** (valgt fra, tages op ved behov):

- Slettes den person, navnet begynder ved, helt, fjernes navnet også fra ændringsloggen. Slettes en efterkommer senere også helt, søges der derfor ikke på det navn.
- Ændres en linjes eget slægtsnavn direkte i databasen, genberegnes efterkommere i andre linjer ikke; verify-enheden melder det. Ingen skærm kan gøre det.
- Linjen under en hustrus navn (»gift grevinde Prøvefleth«) bruger stadig linjens navn, ikke mandens eget.
- Ved fuld sletning søges der på alle registrerede slægtsnavne, også andre slægters. Det kan give flere forslag, aldrig færre.

## Prøver og kørsel

- `tests/sql/test-slaegtsnavn-mandslinje.sql`: designets afsnit 6, på opdigtede navne, gennem de almindelige skrivere og med fortrydelse af hvert kald.
- Verify-enhed: funktionernes form og rettigheder, triggerne, og at alle gemte navne følger reglen.
- `tests/sql/test-slaegtsnavn-mandslinje-upgrade.sh` på prods SQL; afløser `test-navneformer-upgrade.sh`.
- Fart: 1.300 opdigtede medlemmer; import af dem med og uden et `slægtsnavn` mod i dag.
- `tools/slaegtsnavn-mandslinje-ddl/`: `koer-blok.zsh`, `foer.sql` og `fortryd.sql` efter mønstret fra `navneformer-ddl`. Tilbagerulningen afvises, når der findes et af de to fakta.

## Rækkefølge

PR #991 venter på sin generalprøve og må komme først eller sidst: kroppene er ikke fælles. Den, der kommer sidst, skifter `PROD_SQL` og paragrafnummer.
