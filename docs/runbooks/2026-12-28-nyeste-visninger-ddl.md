# Hurtige opslag på nyeste version: udrulning i prod

Blokken `nyeste-visninger` i `db-migrations.sql` skriver to visninger om, `private.interpretation_current` og
`private.interpretation_party_current`, og tilføjer et indeks på `source_persona_id` på hver af de to tabeller bag dem. Den hjælper også opslaget af en
forælders ægteskaber: et indeks på `private.interpretation_observation(observation_id)`, et realistisk rækkegæt på `private.relation_marriage_ordinals`
og højere planlægningsgrænser på `private.foraelder_vielser`.

**Hvorfor:** visningerne brugte `DISTINCT ON`, så hele tabellen blev sorteret ved hvert opslag på én person. Importen slår op tusindvis af gange,
og enkelte opslag for Ahlefeldt tog op til 9 minutter på en lokal kopi. Prod er langsommere, og grænsen er 15 minutter. Tiden vokser også med hver
ny bog. Opslaget, der finder familierne, var stadig langsomt med de nye visninger (374 sekunder på kopien) og tager 23 med de tre øvrige ændringer.

**Hvad ændres ikke:** rækkerne. Versionen er entydig, så »ingen nyere version findes« giver præcis den samme række. Verify-enheden sammenligner de to
former, hver gang den kører. De to funktioners kroppe er uændrede, og familieopslaget
gav byte for byte det samme svar før og efter. Ingen data, rettigheder eller politikker ændres.

**Låse:** de tre tabeller kan ikke skrives, og de to visninger ikke læses, fra blokkens start til den er gemt (33-36 ms på en kopi, før det tredje indeks kom til; generalprøven måler den endelige tid; prod kan være langt
langsommere). Personsider læser den ene visning og venter imens. Opnås låsen ikke på 2 sekunder, stopper scriptet, og intet er ændret. Ingen må
gemme i Redaktionen eller fortryde en import, mens blokken kører: blokken og en samtidig handling kan låse hinanden fast, og så afbryder databasen den ene af dem.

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
  eller visningerne eller de to funktioner er ændret), `NYESTE_FOER_NOEGLE` (versionen er ikke entydig) eller `NYESTE_FOER_IMPORT` (en import er i gang). Udskriften ligger i
  `~/.private/nyeste-visninger/`.
- `FEJL SQLSTATE 40P01` (fastlåsning med en samtidig handling) eller `55P03` (låsen kom ikke inden for 2 sekunder): alt er rullet tilbage; kør igen.
- `STOP NYESTE_UDFALD_UKENDT`: kør `--foer`, og læs svaret efter, hvad der blev afbrudt:
  - **udrulningen:** grøn betyder, at intet blev lagt på, og at den kan køres igen; `NYESTE_FOER_FORM` betyder, at blokken er på plads: kør `--efter`.
  - **tilbagerulningen:** grøn betyder, at den lykkedes; `NYESTE_FOER_FORM` betyder, at blokken stadig er der: kør `fortryd-ddl` igen.
- `STOP NYESTE_GP_ROLLER`: den lokale server mangler Supabases roller. Kør `tests/sql/evidence-promotion-bootstrap.sql` i en tom lokal testbase; den
  opretter rollerne for hele serveren. Prod er ikke rørt.
- **Tilbagerulning:** `zsh tools/nyeste-visninger-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Visningerne fra før gælder igen, indekserne fjernes, og funktionernes hint nulstilles.
