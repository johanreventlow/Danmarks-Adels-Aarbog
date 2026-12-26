# »o. 1550« og »falden 1500« i importen: udrulning i prod

Blokken `import-dato-omkring` i `db-migrations.sql` skifter én funktionskrop, `private.fact_create_har_sted`. Reglen bruges kun, når en import
skriver fødsler og dødsfald. Ingen tabeller, data, rettigheder eller politikker ændres, og blokken låser ingen tabeller. Kræver
projektejerens ja, og at ingen import er forberedt eller delvist skrevet.

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/import-dato-omkring-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                     # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/import-dato-omkring-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/import-dato-omkring/
zsh tools/import-dato-omkring-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/import-dato-omkring-ddl/koer-blok.zsh --foer
zsh tools/import-dato-omkring-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/import-dato-omkring-ddl/koer-blok.zsh --efter
```

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md`.

Kommer en anden databaseændring i prod først, skal `PROD_SQL` i `tests/sql/test-import-dato-omkring-upgrade.sh` skiftes, og blokken stå sidst i
`db-migrations.sql`. Scriptets fire SHA-256 ændres ikke af det.

## Hvis noget går galt

- `STOP DATO_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP DATO_RULLET_TILBAGE`: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor: `IMPORT_DATO_FOER_KROP` (blokken er allerede
  lagt på, eller funktionen er ændret) eller `IMPORT_DATO_FOER_IMPORT` (en import er i gang). Udskriften ligger i `~/.private/import-dato-omkring/`.
- `STOP DATO_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `IMPORT_DATO_FOER_KROP` betyder, at det blev det: kør `--efter`.
- **Tilbagerulning:** `zsh tools/import-dato-omkring-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Reglen fra før gælder igen; datoer, en færdig
  import har skrevet, bliver stående. Den afviser (`IMPORT_DATO_FORTRYD_DATA`), mens en import er i gang.
