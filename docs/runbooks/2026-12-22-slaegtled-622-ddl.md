# Prod-runbook: gemte slægtled og bognumre (#622 trin 3)

Databasen gemmer bogens numre og slægtled færdigberegnet, i stedet for at regne dem ud ved hver sidevisning. **Ingen kan se mere eller
mindre end før:** om en gæst må se en person, afgøres stadig ved hver læsning. Biografier, personer og påstande røres ikke.

Mens ændringen lægges på, kan redaktionen ikke gemme i nogle sekunder. Læserne mærker intet. Der må ikke være en import i gang.

Kommandoerne køres i Terminal fra mappen `.worktrees/feat-622-slaegtled`, én ad gangen. Scriptet viser kun tal, OK-linjer og koder, og dem
må du gerne dele. **Del aldrig filerne i `~/.private/slaegtled-622/`;** de kan rumme oplysninger om nulevende.

## 1. Før du begynder

- **Trin 2 (PR #831) skal være i prod.** Scriptet stopper selv med `SLG_FOER_TRIN2`, hvis den mangler.
- CI på PR'en for trin 3 er grøn, og ingen andre ændrer databasen imens.
- Denne kommando skal svare med ingenting. Skriver den noget, er der kommet nye databaseændringer i `main`; så stop.

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Backup

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh --backup
```

## 3. Generalprøve på din egen maskine

Kopiér kommandoen, som backuppen skriver til sidst. Den indlæser backuppen lokalt, lægger ændringen på, ruller den tilbage og lægger den
på igen. Slutningen skal være `OK generalproeve`. Slet bagefter kopien med den `dropdb`-kommando, scriptet skriver som sidste linje.

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh --generalproeve ~/.private/slaegtled-622/daa-prod-<tid>-foer-slaegtled-622.dump
```

## 4. Udrulning

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh --foer
```

Skal skrive `OK foer` og `OK backup_passer`. Står der `BEMÆRK SLG_NYE_DATA`, så tag en ny backup.

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh --jeg-mener-det
```

Skal slutte med `OK udrulning` og vise `ANTAL maerke_sat 1`. Scriptet sammenligner gæstens svar før og efter. Er der den mindste forskel, eller går noget andet galt,
er intet ændret. Til sidst laver det en prøvegemning, som ikke ændrer noget, men viser, at redaktionen stadig kan gemme.

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh --efter
```

Skal slutte med `OK efter`. Gem derefter en lille rettelse i redaktionen, og tjek, at den bliver gemt. Kan den ikke gemmes, så kør
`fortryd-ddl` nederst. Send linjerne til Claude, som opdaterer `docs/database-current-state.md`. Derefter kan PR'en merges.

## 5. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `SLG_RULLET_TILBAGE` | Intet er ændret | Stop, og vis linjerne |
| `SQLSTATE 55P03` | Nogen gemte samtidig, så låsen kom ikke inden 2 sekunder. Intet er ændret | Vent lidt, og kør igen |
| `SLG_GAEST_FORSKEL` | En gæst ville få et andet svar end før. Intet er ændret | Stop, og vis linjerne |
| `SLG_FOER_TRIN2` | Trin 2 er ikke i prod endnu | Kør trin 2 først |
| `SLG_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `SLG_FOER_BLOK_FINDES` | Ændringen ligger der allerede | Kør `--efter` |
| En anden `SLG_FOER_…` | Prod står ikke, som ændringen forventer. Intet er ændret | Stop, og vis linjerne |
| `SLG_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = den nåede ikke frem; `SLG_FOER_BLOK_FINDES` = den nåede frem, kør `--efter` |
| `KOORDINAT_MAERKE_STAAR` eller `KOORDINAT_OPTAGET` ved `--efter` | Nogen gemte samtidig. Læserne får rigtige svar imens | Gem en rettelse af et bognummer, eller kør `SELECT private.koordinat_genopbyg();`, og kør `--efter` igen |
| `BEMÆRK KOORDINAT_GENOPBYG_FEJL …` | Ændringen er på, og svarene er rigtige, men ombygningen virker ikke, så der er ingen gevinst | Vis linjerne |
| `SLG_OK_MANGLER` | Ændringen er på, men en kontrol skrev ikke sin linje | Kør `--efter`, og vis linjerne |
| `SLG_GAEST_TOM` | En gæst får ingen numre, heller ikke før ændringen. Intet er ændret | Stop, og vis linjerne |
| `SLG_BACKUP` | Der er ingen brugbar backup | Stop, og vis linjerne |
| `SLG_GP_ROLLER` | Din egen database mangler Supabases roller. Prod er ikke rørt | Vis linjerne |
| En anden `SLG_GP_…`, `SLG_LAASE`, `SLG_BLOK_LANGSOM` | Generalprøven fejlede. Prod er ikke rørt | Udrul ikke. Vis linjerne |
| `SLG_SHA`, `SLG_CHECKOUT`, `SLG_UDTRAEK` | Forkert mappe eller commit. Intet er kørt | Stop |

**Fortryd ændringen:** denne kommando lægger de forrige funktioner tilbage og fjerner de tre nye tabeller. De rummer kun afledte tal, som
kan regnes ud igen. Tilbagerulningen spærrer kort for læsning, så kør den på et stille tidspunkt.

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```

## 6. Drift bagefter

- Tabellen bygges om af sig selv, hver gang redaktionen gemmer noget, der ændrer et bognummer eller slægtled. Går det galt, gemmes
  rettelsen stadig, databasen regner svaret ud som før, og næste rettelse bygger tabellen om.
- **Kontrol:** `SELECT count(*) FROM private.koordinat_foraeldet;` skal være 0, når ingen gemmer. Bliver tallet stående, er siderne lige så
  langsomme som før ændringen, men svarene er rigtige. Det sker efter et importtrin i `REPEATABLE READ`; kør så `SELECT private.koordinat_genopbyg();`
  bagefter, eller lad næste rettelse i redaktionen gøre det.
- **Efter en genindlæsning af en backup, eller hvis en af de syv funktioner bag beregningen ændres,** skal tabellen bygges én gang. Glemmes
  det, regnes svaret forfra, til nogen gemmer:

```sql
SELECT private.koordinat_genopbyg();  -- skal svare »bygget«
```

- **Efter `pg_restore --disable-triggers` eller `ALTER TABLE … ENABLE TRIGGER USER`** står mærketriggerne ikke længere til »altid«. Kør blokken
  `DO $koordinat_altid$ … $koordinat_altid$` fra `schema.sql` igen, derefter genopbygningen ovenfor og `--efter`.
