# Slægtens medlemmer uden linje: udrulning i prod

Blokken `slaegtsmedlem-uden-linje` i `db-migrations.sql`. Bogen regner nogle personer til en slægt uden at give dem en linje; databasen ved det,
men hjemmesiden og appen kan ikke læse det. Ændringen giver de to kald, siderne allerede laver (`public_slaegt_personer()` og
`public_person_kreds()`), ét felt mere med person og slægt. Ingen data, tabel eller politik ændres. Kræver projektejerens ja.

**Intet ændrer sig for læserne, før PR'en er merget:** den nuværende hjemmeside læser ikke feltet. Rækkefølgen er derfor database først, merge bagefter.

Læsere og redaktion kan arbejde som normalt, men der må ikke være en import i gang.

## 1. Før du begynder

1. Varsl alle sessioner, der arbejder på maskinen eller med databasen, og vent på svar. Kun én må ændre databasen ad gangen.
2. Prod har også blokken `redaktion-etape3` (#931, lagt på 26/12), som i skrivende stund ikke er på `main`. De to ændringer rører ikke hinanden, og
   denne er prøvet på begges SQL. Er #931 merget, så skal `main` først flettes ind i denne PR (blokken sidst, `PROD_SQL` skiftet, CI grøn igen).
3. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
4. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Forløb

Én kommando ad gangen fra mappens rod. Scriptet viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del aldrig filerne i
`~/.private/slaegtsmedlem-uden-linje/`;** de kan rumme oplysninger om nulevende.

```sh
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                          # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh --backup             # dump til generalprøven
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh --generalproeve <dumpfil>   # backuppen skriver kommandoen til sidst
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh --foer
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh --efter
```

- **Generalprøven** skal slutte med `OK generalproeve`. Slet derefter kopien med den `dropdb`-kommando, scriptet skriver, også hvis prøven fejlede.
- **`--foer`** skal skrive `OK foer` og `OK backup_passer`.
- **`--jeg-mener-det`** skal slutte med `OK udrulning`. Undervejs står `ANTAL gaest_uden_linje`: det var 7 den 26/12. Går en kontrol galt, er intet ændret.
- **`--efter`** skal slutte med `OK efter`. Den måler begge kald som gæst; grænsen er 1,5 sekund.

## 3. Efter udrulningen

1. Kør Supabases `get_advisors` (Claude kan gøre det). Den kan nævne `public_slaegtsmedlemmer_uden_linje` som en funktion, gæster kan kalde med ejerens
   rettigheder; det er meningen (`docs/decisions.md` 2026-12-26).
2. Merge PR'en, og se en af de syv personer og slægtens side som gæst. Forsidens færdige fil fornyes af sig selv.
3. Skriv det næste afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og slet dumpet, når udrulningen er bekræftet.

## 4. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `SUL_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `SUL_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; koden over linjen siger hvorfor | Stop, og vis linjerne |
| `SUL_FOER_BLOK_FINDES` | Ændringen er der allerede | Kør `--efter` |
| `SUL_FOER_KROP` | Et af de to kald er ændret siden §111 og §113 | Stop, og vis linjerne: blokken skal bygges om |
| `SUL_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `SUL_GAEST_TOM` | Der var intet at prøve | Stop, og vis linjerne |
| `SUL_GAEST_FORSKEL`, `SUL_GAEST_SKJULT`, `VERIFY_FAILED` | Kaldene svarer ikke som ventet. Ved `--jeg-mener-det` er intet ændret | Vis linjerne. Kom det fra `--efter`, så rul tilbage |
| `SUL_KALD_LANGSOMT` | Et kald tog over 1,5 sekund | I generalprøven: sørg for ro på maskinen, og kør igen. Ved `--efter`: rul tilbage |
| `SUL_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = databasen er som før; `SUL_FOER_BLOK_FINDES` = ændringen er der |
| `SQLSTATE 55P03` eller `57014` | En lås eller et trin tog for lang tid. Intet er ændret | Vent lidt, og kør igen |

**Tilbagerulning:** giver de to kald deres gamle kroppe og fjerner den nye funktion. Ingen data går tabt, og hjemmesiden og appen viser personerne som før.

```sh
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```
