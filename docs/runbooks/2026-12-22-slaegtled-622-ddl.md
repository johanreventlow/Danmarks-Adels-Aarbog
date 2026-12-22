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

Skal slutte med `OK udrulning`. Scriptet sammenligner gæstens svar før og efter. Er der den mindste forskel, eller går noget andet galt,
er intet ændret.

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh --efter
```

Skal slutte med `OK efter`. Send linjerne til Claude, som opdaterer `docs/database-current-state.md`. Derefter kan PR'en merges.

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
| `SLG_SHA`, `SLG_CHECKOUT`, `SLG_UDTRAEK` | Forkert mappe eller commit. Intet er kørt | Stop |

**Fortryd ændringen:** denne kommando lægger de forrige funktioner tilbage og fjerner de tre nye tabeller. De rummer kun afledte tal, som
kan regnes ud igen. Tilbagerulningen spærrer kort for læsning, så kør den på et stille tidspunkt.

```sh
zsh tools/slaegtled-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```

## 6. Drift bagefter

- Tabellen bygges om af sig selv, hver gang redaktionen gemmer noget, der ændrer et bognummer eller slægtled. Går det galt, gemmes
  rettelsen stadig, databasen regner svaret ud som før, og næste rettelse bygger tabellen om.
- **Efter en genindlæsning af en backup, eller hvis en af de syv funktioner bag beregningen ændres,** skal tabellen bygges én gang:

```sql
SELECT private.koordinat_genopbyg();  -- skal svare »bygget«
```
