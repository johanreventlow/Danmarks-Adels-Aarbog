# Slægtens medlemmer uden linje: udrulning i prod

Blokken `slaegtsmedlem-uden-linje` i `db-migrations.sql`. Bogen regner nogle personer til en slægt uden at give dem en linje; databasen ved det,
men hjemmesiden og appen kan ikke læse det. Ændringen giver de to kald, siderne allerede laver (`public_slaegt_personer()` og
`public_person_kreds()`), ét felt mere med person og slægt. Ingen data, tabel eller politik ændres. Kræver projektejerens ja.

**Intet ændrer sig for læserne, før PR'en er merget:** den nuværende hjemmeside læser ikke feltet. Rækkefølgen er derfor database først, merge bagefter.

Læsere og redaktion kan arbejde som normalt, men der må ikke være en import i gang.

## 1. Før du begynder

1. Varsl alle sessioner, der arbejder på maskinen eller med databasen, og vent på svar. Kun én må ændre databasen ad gangen.
2. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
3. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

4. Se efter ændringer, der er i prod uden at være merget. `main` viser dem ikke. Kommandoen viser de åbne PR'er, der ændrer
   databasen; læs deres tekst, og spørg de andre sessioner:

```sh
gh pr list --state open --limit 100 --json number,title,files --jq '.[] | select(any(.files[]; .path | test("^(schema|db-[a-z]+)[.]sql$"))) | "#\(.number) \(.title)"'
```

   Er der én, så prøv først blokken på dens SQL også. `--foer` opdager kun en ændring af de to kald, ikke af andre funktioner.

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
2. Merge PR'en, når #950 er merget (blokken bygger på dens SQL), og se en af de syv personer og slægtens side som gæst. Forsidens færdige fil fornyes af sig selv.
3. Skriv det næste afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og slet dumpet, når udrulningen er bekræftet.

## 4. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `SUL_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `SUL_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; koden over linjen siger hvorfor | Stop, og vis linjerne |
| `SUL_FOER_BLOK_FINDES` | Ændringen er der allerede | Kør `--efter` |
| `SUL_FOER_KROP` | Et af de to kald er ikke det, blokken er bygget på: personens kreds efter `ugift-union` (#950) og slægtens personer fra §113 | Stop, og vis linjerne: blokken skal bygges om |
| `SUL_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `SUL_GAEST_TOM` | Der var intet at prøve | Stop, og vis linjerne |
| `SUL_GAEST_FORSKEL`, `SUL_GAEST_SKJULT`, `VERIFY_FAILED` | Kaldene svarer ikke som ventet. Ved `--jeg-mener-det` er intet ændret | Vis linjerne. Kom det fra `--efter`, så rul tilbage |
| `SUL_KALD_LANGSOMT` | Et kald tog over 1,5 sekund | I generalprøven: sørg for ro på maskinen, og kør igen. Ved `--efter`: kør den igen et par gange. Bliver den ved, så rul tilbage |
| `SUL_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = databasen er som før; `SUL_FOER_BLOK_FINDES` = ændringen er der |
| `SQLSTATE 55P03` eller `57014` | En lås eller et trin tog for lang tid. Intet er ændret | Vent lidt, og kør igen |

**Tilbagerulning:** giver de to kald deres gamle kroppe og fjerner den nye funktion. Ingen data går tabt, og hjemmesiden og appen viser personerne som før.

De ældre tilbagerulninger af de samme to kald (`person-kreds-622` §111, `slaegt-samlet-622` §113 og `ugift-union`, #950) kan først køres, når denne er rullet tilbage: de kender ikke den nye
funktion.

```sh
zsh tools/slaegtsmedlem-uden-linje-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```
