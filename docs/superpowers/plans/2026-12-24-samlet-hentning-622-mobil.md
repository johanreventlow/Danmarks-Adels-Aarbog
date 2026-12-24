# Mobilen henter hele slægten i to kald (#622 trin 4, del C, PR 3)

Design: `docs/superpowers/specs/2026-12-23-samlet-hentning-622-design.md` (afsnittet »Mobilen«). Webben er i drift (#874), og de to funktioner er i prod
(`docs/database-current-state.md` §113).

**Mål:** Appen åbner hurtigere og sender færre kald, uden at vise andet end før. Den fulde hentning bevares, så den lokale kopi stadig opdager skjulte
personer.

## Valg

1. **Ingen reservevej via tabellerne.** Webben har en, fordi siden kunne komme ud før databasen. Her er databasen klar, appen er ikke i prod, og en lokal
   database fra `schema.sql` har også funktionerne. Mangler funktionen, eller er versionen ukendt, **sletter appen den lokale kopi** og viser »Appen skal
   opdateres« med »Prøv igen«. Ellers kunne den vise kopien i op til 30 dage uden at opdage, at en person er blevet skjult: kontrollen kører kun efter en
   vellykket indlæsning. Ved alle andre fejl (netudfald, 57014) vises kopien som i dag. Følge: version 1 af de to funktioner skal blive i databasen, så
   længe en installeret app bruger dem; det skrives i `docs/decisions.md` og ved tilbagerulningen i §113.
2. **Afkodningen flyttes fra `web/` til `@daa/core`**, så de to apps ikke kan læse svaret forskelligt. Flytningen ændrer ingen adfærd på webben.
3. **Alt eller intet, som på webben.** Postmarkeringer, skilsmisser, fødenavne, adelsnavne og »forældre ukendt« kommer i samme svar som familierne og
   fejler sammen med dem. Før degraderede de hver for sig. Begrundelse: samme svar, samme databasetid; en halv slægt er sværere at opdage end en fejl.
4. **GET**, så Supabase-klienten selv prøver igen ved netudfald og 503. Derudover appens eget ene genforsøg efter 500 ms. Storen gentager som i dag hele
   indlæsningen én gang efter 1,5 s ved enhver fejl, også når funktionen mangler: API'et kan et øjeblik have glemt den efter en databaseændring.

## Opgaver

### 1. Kernen: `packages/core/src/slaegtSamlet.ts`

- Flyt fra web: typerne for svarene, `evidensRaekker` (bruges også af webbens `kreds.ts`), `KanIkkeBruges` (hedder `SlaegtKanIkkeBruges`, eksporteres) og
  selve hentningen: `hentSlaegtSamlet(sb, medGenforsoeg, kanGaaOver): Promise<SlaegtRaekker>`. Appens egne genforsøg gives med, fordi deres advarsler
  nævner appens egen indlæser. `sb` er en smal type med kun `rpc`.
- Rækketyperne for personer og familiemedlemmer flyttes med; `ModelPersonRaekke` og `ModelMedlemRaekke` i `web/src/data/bygModel.ts` bliver aliaser.
- Webbens `slaegtSamlet.ts` bliver en skal: kalder kernen, og `SlaegtKanIkkeBruges` → `console.warn` + `null` som nu.
- Egen test i kernen, så dækningen ikke forsvinder med webbens reservevej: facit ind → ventede rækker, ét genforsøg pr. kald, ukendt funktion og version
  uden genforsøg, og GET. Testhjælperen `slaegtSvar` flyttes hertil, så begge apps bruger den samme.
- **Bevis:** webbens tests er uændrede og grønne, også øjebliksbilledet af modellen. Startpakken holder loftet på 185 kB.

### 2. Facit for mobilen, før noget ændres

- Ny test `mobile/src/data/__tests__/loadFacit.test.ts`: `loadFromSupabase` mod `tests/fixtures/person-kreds-622.json` (rækker fra en rigtig database med
  opdigtede personer) plus fire opdigtede rækker, filen mangler: levende, privat, `levende = null` og en privat forælder. Tre kørsler: `includePrivat`
  med og uden `collapse` (som storen) og standarden (som den lokale kopi). Udskriften er JSON som webbens, så ændret rækkefølge også ses. `loadBios()` og
  `loadGeo()` kaldes med. Øjebliksbilledet tages med **den nuværende** hentning og committes for sig, før opgave 3.
- Den opdigtede klient svarer både på tabelopslagene og de to nye kald. Mængderne nævnes i testen (antal personer, foldede, postmarkeringer, skilsmisser,
  fødenavne, »forældre ukendt«), så et tomt billede ikke kan bestå.

### 3. Mobilen: `mobile/src/data/load.ts`

- `hentSlaegtSamlet(sb, medGenforsoeg, kanGaaOver)` erstatter seks hentninger: `person`, `family_member`, samme_som, postmarkeringer, »forældre ukendt« og
  de tre evidenskæder (adelsnavne, skilsmisser, fødenavne). Den startes sammen med de øvrige kald på den klient, kalderen gav (`opts.klient`), så
  gæstevisningen til den lokale kopi stadig hentes uden login.
- `collapse: false` (redaktionen): samme_som-kanterne kommer med i svaret, men må ikke bruges; `edges` er da `[]`.
- Storen: `SlaegtKanIkkeBruges` efter storens eget genforsøg → `sletKopi()` og fejlskærm.
- `raaPersonFlag` bygges fortsat af alle hentede personer, og `null` bevares.
- Slet, hvad der ikke bruges mere: `sammeSomKanter.ts`, `skilsmisser.ts`, `foedenavne.ts`, `fetchLinjeAdelsnavne` og `fetchParentsUnknownRows` samt deres
  tests og `orThrow` i `bidder.ts`. Kernens byggere og webbens egne tests dækker fortsat afkodningen.
- Godser, kilder, medier, våben, linjer, koordinater, hændelser, historier og biografier hentes som før.

### 4. Tests

- Facit fra opgave 2 er **uændret** efter opgave 3.
- `loadGenforsoeg` og `loadRobusthed`: den opdigtede klient svarer på de to kald. Nye tilfælde: ét genforsøg og så succes; to fejl → indlæsningen
  afviser; manglende funktion → afviser uden genforsøg; ingen opslag i `person` eller `family_member` ved opstart; kaldene er GET; gæsteklienten bruges til
  de to kald; `collapse: false` folder ikke. En person fjernes fra svaret → kopien er forældet. `useStore.lokalKopi`: manglende funktion sletter kopien,
  57014 og netudfald gør ikke.
- `raaPersonFlag bevarer null` og `includePrivat …` beholder deres forventninger uændret.
- Tilsigtede ændringer: »fejlet markeringsopslag giver tom liste« bliver til »afviser«; `paginationOrder` kræver ingen opslag i `person` og
  `family_member` (rækkefølgen bevises af SQL-testen); `koordinaterSamlet` svarer på de to kald.
- Paritetslisten: de to linjer »mobilen følger« fjernes.
- Hele mobilpakken, kernen, webben, typetjek i alle tre.

### 5. Måling

- Antal kald og tid fra start til færdig model, før og efter, som gæst mod de rigtige data fra Node med samme klient (skiftevis, median af fem).
  Kun antal og tider skrives ud, samt »ens/ikke ens« pr. felt for hele resultatet, gammel mod ny: det dækker sider over 1.000 rækker og de rigtige
  særtilfælde. Telefonens egen beregningstid er ikke med. En måling på selve telefonen kræver et byg og ejerens telefon; den tages med ved næste telefonbyg.

## Færdigt, når

- Facit er uændret, alle tests er grønne, uafhængigt review er GO, og draft-PR'en har før/efter-tal.
