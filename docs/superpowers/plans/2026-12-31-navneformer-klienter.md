# Plan: navneformer i web og app (PR 2)

Design: `docs/superpowers/specs/2026-12-28-navneformer-design.md`, afsnit 3E og 6. Databasen er i prod (`docs/database-historik.md` §134).
Roadmap: formidlingsleddet; erstatter intet workflow. Ingen databaseændring i denne PR. Ingen synlig ændring for læsere, før der er skrivemåder.

## Kernen (`packages/core/src/navneformer.ts`)

- `hentNavneformer(sb)`: `fact` (lineage, `navneform`) → afklaret `conclusion` → `assertion`. Giver `{ factId, linjeId, form }[]`. Tre opslag, men kun ét, når
  der ingen er. Gæster læser allerede linjernes `adelsnavn` samme vej, så der kræves ingen ny rettighed.
- `navneformerPrSlaegt(rows, former)`: slægtens id → skrivemåder på slægtens rod (samme rod som `slaegtsnavnePrSlaegt`). Ny hjælper `slaegtsroedder`
  bruges af begge.
- `andreNavne(model, personId, navn)`: navnet skrevet med slægtens øvrige former. Kun for slægtens egne medlemmer (`personensSlaegter`), kun hele ord,
  ingen træf inde i dobbeltnavne.
- `skrivesOgsaa(former)`: »Skrives også A, B og C«.
- `Model.navneformer` (valgfri). Skjulte slægters former nås aldrig: søgningen går gennem personens synlige slægter, og siden findes ikke.

## Søgning (`soeg.ts`)

`soeg` og `personTraef` (vælgerne) prøver først navnet, som i dag. Kun hvis det ikke rammer, prøves `andreNavne`; rangen er den samme, men intet fremhæves,
fordi ordet ikke står i navnet. `personForslag` følger med, og »Søg i slægten« i webbens stamtræ (`buildBrowse`) får de samme navne.

## Web og app

- Begge henter skrivemåderne sammen med linjerne; fejler det, bliver søgningen som før. Mobilens lokale kopi bærer feltet; en ældre kopi uden det er gyldig.
- »Skrives også …« under slægtens navn: `AboutView.tsx` (web) og `om.tsx` (app).
- Redaktionen (kun web): afsnittet »Skrivemåder af slægtsnavnet …« på »Slægten« ved enhver af slægtens linjer. Skrivemåden gemmes på slægtens rod, som ikke selv
  står på listen, og gælder hele slægten. En ikke udgivet slægts linjer står ikke på »Slægten«, så dér kan ingen skrivemåde oprettes før udgivelsen.
  Felter: skrivemåde og `KildeFelt kunBog`. Gem: ny art `tilfoejNavneform` → `red_tilfoej_navneform`, som ikke kan blive et forslag. Fjern:
  `tilbagetraekFakta`, efter et spørgsmål. Listen hentes igen efter gem og fortrydelse.

## Afvigelser fra specen

- Reglen i 3C (står navnet der allerede?) får ingen TypeScript-udgave. Klienterne sætter ikke navne sammen; det gør databasen. `formelNavneform` bruges ikke
  af nogen flade, og `navnRummerSlaegtsnavn` svarer allerede rigtigt for »von/de + skrivemåde«. Står skrivemåden uden
  småord foran, kan personsiden kalde navnet »Fornavne« i stedet for »Navn«. Eksemplerne bliver derfor kun brugt af SQL-testen.
- Redaktionens personliste og mobilens redaktørliste søger som før kun i navnet, som det står.
- En gren med eget navn og egne skrivemåder vises og søges ikke særskilt. Der er ingen i dag; grenene i Ahlefeldt har deres eget design.

## Prøver

- Kerne: hentning (afklaret, tilbagetrukket, tom), rod, søgning begge veje, ægtefælle og anden slægt rammes ikke, dobbeltnavn rammes ikke, vælgeren.
- Web: `AboutView`, Redaktionens afsnit (tilføj, fejl ved kilde, fjern, øvetilstand), `buildRpcCall`, `handling.test`. App: `om.tsx`, kopien.
- `paritet.test.ts`: `red_tilfoej_navneform` er kun på web. e2e lokalt.

## Review

Fable 2026-12-31: godkendt med ændringer. Rettet: afsnittets plads i Redaktionen, slægtens rod, »Søg i slægten« og de udeladte steder ovenfor.

Koden (fable 2026-12-31): godkendt med småfejl, som er rettet: et træf på en skrivemåde tæller nu på lige fod med et direkte træf, og skrivemåden findes, selv om den
også står i et dobbeltnavn længere fremme. En skjult slægts skrivemåder ligger i modellen, men vises og søges ikke; de er i forvejen læsbare som slægtens navn.
