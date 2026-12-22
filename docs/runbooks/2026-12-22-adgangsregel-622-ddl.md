# Prod-runbook: adgangsreglen (#622 trin 2, PR #831)

Du skifter den indre kode i de tre regler, der afgør, hvad en gæst må se. Opslag i fakta, forhold, påstande og kilder bliver 2-3 gange
hurtigere. **Ingen kan se mere eller mindre end før.** Ingen tabeller eller data røres.

Kommandoerne køres i Terminal fra mappen `.worktrees/feat-622-adgangsregel`, én ad gangen. Scriptet viser kun tal, OK-linjer og koder,
og dem må du gerne dele. **Del aldrig filerne i `~/.private/adgangsregel-622/`;** de kan rumme oplysninger om nulevende.

## 1. Før du begynder

- CI på PR #831 er grøn, og ingen andre ændrer databasen imens.
- Denne kommando skal svare med ingenting. Skriver den noget, er der kommet nye databaseændringer i `main`; så stop.

```sh
git fetch origin main && git log --oneline af705c35..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Backup

```sh
zsh tools/adgangsregel-622-ddl/koer-blok.zsh --backup
```

## 3. Generalprøve på din egen maskine

Kopiér kommandoen, som backuppen skriver til sidst. Den indlæser backuppen lokalt, lægger ændringen på, ruller den tilbage og lægger
den på igen. Slutningen skal være `OK generalproeve`. Slet bagefter kopien med den `dropdb`-kommando, scriptet skriver som sidste linje.

```sh
zsh tools/adgangsregel-622-ddl/koer-blok.zsh --generalproeve ~/.private/adgangsregel-622/daa-prod-<tid>-foer-adgangsregel-622.dump
```

## 4. Udrulning

```sh
zsh tools/adgangsregel-622-ddl/koer-blok.zsh --foer
```

Skal skrive `OK foer` og `OK backup_passer`. Står der `BEMÆRK ADG_NYE_DATA`, så tag en ny backup.

```sh
zsh tools/adgangsregel-622-ddl/koer-blok.zsh --jeg-mener-det
```

Skal slutte med `OK udrulning`. Scriptet tæller, hvad en gæst kan se, før og efter ændringen. Er der den mindste forskel, eller går noget
andet galt, er intet ændret.

```sh
zsh tools/adgangsregel-622-ddl/koer-blok.zsh --efter
```

Skal slutte med `OK efter`. Send linjerne til Claude, som opdaterer `docs/database-current-state.md`. Derefter kan PR'en merges.

## 5. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `ADG_RULLET_TILBAGE` | Intet er ændret | Stop, og vis linjerne |
| `ADG_GAEST_FORSKEL` | En gæst ville se noget andet end før. Intet er ændret | Stop, og vis linjerne. Kan skyldes, at nogen gemte imens |
| `ADG_FOER_BLOK_FINDES` | Ændringen ligger der allerede | Kør `--efter` |
| En anden `ADG_FOER_…` | Prod står ikke, som ændringen forventer. Intet er ændret | Stop, og vis linjerne |
| `ADG_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = den nåede ikke frem; `ADG_FOER_BLOK_FINDES` = den nåede frem, kør `--efter` |
| `ADG_SHA`, `ADG_CHECKOUT`, `ADG_UDTRAEK` | Forkert mappe eller commit. Intet er kørt | Stop |

**Fortryd ændringen:** denne kommando lægger de forrige regler tilbage. Verify-enheden `adgangsregel-622` er derefter rød, og det er rigtigt.

```sh
zsh tools/adgangsregel-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```
