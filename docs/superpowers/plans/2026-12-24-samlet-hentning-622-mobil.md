# Mobilen henter hele slægten i to kald (#622 trin 4, del C, PR 3)

Design: `docs/superpowers/specs/2026-12-23-samlet-hentning-622-design.md` (afsnittet »Mobilen«). Webben er i drift (#874), og de to funktioner er i prod
(`docs/database-current-state.md` §113).

**Mål:** Appen åbner hurtigere og sender færre kald, uden at vise andet end før. Den fulde hentning bevares, så den lokale kopi stadig opdager skjulte
personer.

## Valg

1. **Ingen reservevej via tabellerne.** Webben har en, fordi siden kunne komme ud før databasen. Her er databasen klar, appen er ikke i prod, og en lokal
   database fra `schema.sql` har også funktionerne. Mangler funktionen, eller er versionen ukendt, fejler indlæsningen som ved enhver anden fejl, og appen
   viser den lokale kopi eller »Prøv igen«.
2. **Afkodningen flyttes fra `web/` til `@daa/core`**, så de to apps ikke kan læse svaret forskelligt. Flytningen ændrer ingen adfærd på webben.
3. **Alt eller intet, som på webben.** Postmarkeringer, skilsmisser, fødenavne, adelsnavne og »forældre ukendt« kommer i samme svar som familierne og
   fejler sammen med dem. Før degraderede de hver for sig. Begrundelse: samme svar, samme databasetid; en halv slægt er sværere at opdage end en fejl.
4. **GET**, så Supabase-klienten selv prøver igen ved netudfald og 503. Derudover appens eget ene genforsøg efter 500 ms.

## Opgaver

### 1. Kernen: `packages/core/src/slaegtSamlet.ts`

- Flyt fra web: typerne for svarene, `evidensRaekker` (bruges også af webbens `kreds.ts`), `KanIkkeBruges` (hedder `SlaegtKanIkkeBruges`, eksporteres) og
  selve hentningen: `hentSlaegtSamlet(sb, medGenforsoeg, kanGaaOver): Promise<SlaegtRaekker>`. Appens egne genforsøg gives med, fordi deres advarsler
  nævner appens egen indlæser. `sb` er en smal type med kun `rpc`.
- Rækketyperne for personer og familiemedlemmer flyttes med; `ModelPersonRaekke` og `ModelMedlemRaekke` i `web/src/data/bygModel.ts` bliver aliaser.
- Webbens `slaegtSamlet.ts` bliver en skal: kalder kernen, og `SlaegtKanIkkeBruges` → `console.warn` + `null` som nu.
- **Bevis:** webbens tests er uændrede og grønne, også øjebliksbilledet af modellen. Startpakken holder loftet på 185 kB.

### 2. Facit for mobilen, før noget ændres

- Ny test `mobile/src/data/__tests__/loadFacit.test.ts`: `loadFromSupabase` mod `tests/fixtures/person-kreds-622.json` (rækker fra en rigtig database med
  opdigtede personer), både med og uden `collapse`. Øjebliksbilledet tages med **den nuværende** hentning og committes for sig, før opgave 3.
- Den opdigtede klient svarer både på tabelopslagene og de to nye kald. Mængderne nævnes i testen (antal personer, foldede, postmarkeringer, skilsmisser,
  fødenavne, »forældre ukendt«), så et tomt billede ikke kan bestå.

### 3. Mobilen: `mobile/src/data/load.ts`

- `hentSlaegtSamlet(sb, medGenforsoeg, kanGaaOver)` erstatter seks hentninger: `person`, `family_member`, samme_som, postmarkeringer, »forældre ukendt« og
  de tre evidenskæder (adelsnavne, skilsmisser, fødenavne). Den startes sammen med de øvrige kald på den klient, kalderen gav (`opts.klient`), så
  gæstevisningen til den lokale kopi stadig hentes uden login.
- `collapse: false` (redaktionen): samme_som-kanterne kommer med i svaret, men må ikke bruges; `edges` er da `[]`.
- `raaPersonFlag` bygges fortsat af alle hentede personer, og `null` bevares.
- Slet, hvad der ikke bruges mere: `sammeSomKanter.ts`, `skilsmisser.ts`, `foedenavne.ts`, `fetchLinjeAdelsnavne` og `fetchParentsUnknownRows` samt deres
  tests. Kernens byggere og webbens egne tests dækker fortsat afkodningen.
- Godser, kilder, medier, våben, linjer, koordinater, hændelser, historier og biografier hentes som før.

### 4. Tests

- Facit fra opgave 2 er **uændret** efter opgave 3.
- `loadGenforsoeg` og `loadRobusthed`: den opdigtede klient svarer på de to kald. Nye tilfælde: ét genforsøg og så succes; to fejl → indlæsningen
  afviser; manglende funktion → afviser uden genforsøg; ingen opslag i `person` eller `family_member` ved opstart; kaldene er GET; gæsteklienten bruges til
  de to kald; `collapse: false` folder ikke.
- Paritetslisten: de to linjer »mobilen følger« fjernes.
- Hele mobilpakken, kernen, webben, typetjek i alle tre.

### 5. Måling

- Antal kald og tid fra start til færdig model, før og efter, som gæst mod de rigtige data fra Node med samme klient (skiftevis, median af fem).
  Kun antal og tider skrives ud. En måling på selve telefonen kræver et byg og ejerens telefon; den tages med ved næste telefonbyg.

## Færdigt, når

- Facit er uændret, alle tests er grønne, uafhængigt review er GO, og draft-PR'en har før/efter-tal.
