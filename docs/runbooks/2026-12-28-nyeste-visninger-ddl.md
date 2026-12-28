# Hurtige opslag på nyeste version: udrulning i prod

Blokken `nyeste-visninger` i `db-migrations.sql` skriver to visninger om, `private.interpretation_current` og
`private.interpretation_party_current`, og tilføjer et indeks på `source_persona_id` på hver af de to tabeller bag dem.

**Hvorfor:** visningerne brugte `DISTINCT ON`, så hele tabellen blev sorteret ved hvert opslag på én person. Importen slår op tusindvis af gange,
og enkelte opslag for Ahlefeldt tog op til 9 minutter på en lokal kopi. Prod er langsommere, og grænsen er 15 minutter. Tiden vokser også med hver
ny bog.

**Hvad ændres ikke:** rækkerne. Versionen er entydig, så »ingen nyere version findes« giver præcis den samme række. Verify-enheden sammenligner de to
former, hver gang den kører. Ingen data, rettigheder eller politikker ændres.

**Låse:** de to tabeller kan ikke skrives, og de to visninger ikke læses, fra blokkens start til den er gemt (33-36 ms på en kopi; prod kan være langt
langsommere). Opnås låsen ikke på 2 sekunder, stopper scriptet, og intet er ændret.

Kræver projektejerens ja, og at ingen import er forberedt eller delvist skrevet.

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/nyeste-visninger-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                  # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/nyeste-visninger-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/nyeste-visninger/
zsh tools/nyeste-visninger-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/nyeste-visninger-ddl/koer-blok.zsh --foer
zsh tools/nyeste-visninger-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/nyeste-visninger-ddl/koer-blok.zsh --efter
```

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md`.

Kommer en anden databaseændring i prod først, skal `PROD_SQL` i `tests/sql/test-nyeste-visninger-upgrade.sh` skiftes, og blokken stå sidst i
`db-migrations.sql`. Scriptets fire SHA-256 ændres ikke af det.

## Hvis noget går galt

- `STOP NYESTE_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP NYESTE_RULLET_TILBAGE`: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor: `NYESTE_FOER_FORM` (blokken er allerede lagt på,
  eller visningerne er ændret), `NYESTE_FOER_NOEGLE` (versionen er ikke entydig) eller `NYESTE_FOER_IMPORT` (en import er i gang). Udskriften ligger i
  `~/.private/nyeste-visninger/`.
- `STOP NYESTE_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `NYESTE_FOER_FORM` betyder, at det blev det: kør `--efter`.
- **Tilbagerulning:** `zsh tools/nyeste-visninger-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Visningerne fra før gælder igen, og indekserne fjernes.
