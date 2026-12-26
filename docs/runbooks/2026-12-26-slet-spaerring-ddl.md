# Spærring for fortrydelig personsletning: udrulning i prod (#860 R39-56)

Blokken `slet-spaerring` i `db-migrations.sql` tilføjer `private.person_slet_spaerring` og skifter kroppen i `red_slet_person` og
`red_slet_person_preview`. Ingen tabeller, data, rettigheder eller politikker ændres. Kræver projektejerens ja.

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/slet-spaerring-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                     # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/slet-spaerring-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/slet-spaerring/
zsh tools/slet-spaerring-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/slet-spaerring-ddl/koer-blok.zsh --foer
zsh tools/slet-spaerring-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/slet-spaerring-ddl/koer-blok.zsh --efter
```

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet begge, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md`. Først derefter merges PR'en.

Kommer en anden databaseændring i prod først, skal `PROD_SQL` i `tests/sql/test-slet-spaerring-upgrade.sh` skiftes, og blokken stå sidst i
`db-migrations.sql`.

## Hvis noget går galt

- `STOP SLET_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP SLET_RULLET_TILBAGE`: hele transaktionen er rullet tilbage. `SLET_SPAERRING_FOER_FINDES`: blokken er allerede lagt på.
  `SLET_SPAERRING_FOER_KROP`: en af funktionerne er ændret siden §121.
- `STOP SLET_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `SLET_SPAERRING_FOER_FINDES` betyder, at det blev det: kør `--efter`.
- **Tilbagerulning:** `zsh tools/slet-spaerring-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Apps, der kender den nye årsag, virker stadig.
