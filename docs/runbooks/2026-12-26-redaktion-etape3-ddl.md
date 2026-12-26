# Redaktionens læsefunktioner (etape 3): udrulning i prod

Blokken `redaktion-etape3` i `db-migrations.sql` (#552) tilføjer to funktioner, som kun kan læse, og som kun redaktører kan bruge:

- `red_seneste_aendringer`: de seneste ændringer, der er gemt med en knap. Til »Seneste ændringer« på Overblik.
- `red_sted_navneformer_alle`: stedernes andre navne. Til den fælles søgning.

**Ingen data ændres, ingen tabeller låses, og hjemmesiden og appen mærker intet.** Funktionerne bruges først, når Overblik er bygget.
Kræver projektejerens ja, og at §115 (`fakta-laeseregel`) er den nyeste databaseændring i prod.

Scriptet viser kun tal, OK-linjer og koder. **Send aldrig filerne i `~/.private/redaktion-etape3/` til nogen:** fejltekster fra databasen kan
rumme oplysninger om nulevende.

## 1. Før du begynder

- CI på PR'en er grøn, og du har sagt ja til netop det commit. PR'en er ikke merget endnu.
- Ingen andre sessioner ændrer databasen imens.
- Der er ikke kommet andre databaseændringer på main. Kør de to kommandoer; den anden skal svare med ingenting. Skriver den noget, så
  stop: ændringen skal prøves igen oven på den nye database (afsnit 5).

```bash
git fetch
```

```bash
git log --oneline b8da79468..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

Stå i roden af et rent checkout af det godkendte commit. Prøv først uden forbindelse. Den skal slutte med `OK toerloeb`:

```bash
zsh tools/redaktion-etape3-ddl/koer-blok.zsh
```

Tag en frisk sikkerhedskopi ([vejledning](sikkerhedskopi.md)):

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

## 2. Generalprøve på en lokal kopi

Lav en engangsdatabase af netop den kopi: [»Gendan i en lokal database«](sikkerhedskopi.md#gendan-i-en-lokal-database), trin 1-5. Bliv i samme vindue, hvor
`$U`, `$P` og `$B` er sat, og kør:

```bash
PATH="$B:$PATH" PGHOST="$U" PGPORT=$P PGUSER=postgres PGDATABASE=daa_gendan zsh tools/redaktion-etape3-ddl/koer-blok.zsh --generalproeve
```

Den lægger blokken på kopien, ruller den tilbage og lægger den på igen, og den skal slutte med `OK generalproeve`. Ryd op med trin 6 i samme
vejledning **samme dag**: mappen rummer data om nulevende.

## 3. Udrulning

Gem ikke noget i redaktionen imellem sikkerhedskopien og udrulningen; ellers kræver scriptet en ny kopi. Kør én kommando ad gangen:

```bash
zsh tools/redaktion-etape3-ddl/koer-blok.zsh --foer
```

```bash
zsh tools/redaktion-etape3-ddl/koer-blok.zsh --jeg-mener-det
```

```bash
zsh tools/redaktion-etape3-ddl/koer-blok.zsh --efter
```

De skal slutte med `OK foer`, `OK udrulning` (og næste kommando) og `OK efterkontrol`. Den midterste kører kontrol, blok, verify-enhed og adgangskontrol i én transaktion.

**Svartiden** står i den sidste. Kravet er højst 2 sekunder for det første kald i en ny forbindelse og højst 0,7 sekund for de næste.
Tiden måles inde i databasen, uden netværk. `BEMÆRK E3_LANGSOM` betyder, at kravet ikke er overholdt: funktionerne må blive, men Overblik bygges ikke, før det er afgjort.
Kør `--efter` igen efter nogle minutter; første kald svinger mest. `BEMÆRK E3_VARM_FORBINDELSE` betyder, at første kald ikke er målt i en ny forbindelse: vent
ti minutter, og kør `--efter` igen.

**Bagefter:**

1. Kør Supabases sikkerhedstjek. De eneste nye linjer må være `authenticated_security_definer_function_executable` for de to funktioner.
2. Skriv et afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md` og `docs/changelog.md`, og merge PR'en efter ja.

## 4. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `E3_INGEN_FRISK_KOPI` | Kopien mangler, er for gammel, eller der er gemt noget siden. Intet er ændret | Tag en ny kopi, og kør igen |
| `E3_FOER_BLOK_FINDES` | Funktionerne ligger der allerede | Kør `--efter` |
| `E3_FOER_AFVIGER` | Databasen er ændret, siden blokken blev prøvet. Intet er ændret | Stop, og vis linjerne |
| `E3_EFTER_ADGANG` | En gæst eller et medlem blev ikke afvist. Under udrulningen er intet ændret | Stop, og vis linjerne. Kom den fra `--efter`, så rul tilbage |
| `E3_EFTER_REDAKTOER` | Databasen har ingen redaktør at prøve med | Stop, og vis linjerne |
| `E3_RULLET_TILBAGE` | Intet er ændret; linjen `FEJL` ovenover siger hvorfor | Ved `SQLSTATE 55P03`: vent et minut, og kør igen. Ellers stop, og vis linjerne |
| `E3_UDFALD_UKENDT` | Forbindelsen røg, så vi ved ikke, om ændringen nåede frem | Kør `--foer`. `OK foer`: funktionerne er der ikke. `E3_FOER_BLOK_FINDES`: de er der |
| `E3_KONTROL`, `E3_OK_MANGLER` | En læsende kontrol svarede ikke, som den skulle | Kør den én gang til. Er den stadig rød, så vis linjerne |
| `E3_SHA`, `E3_UDTRAEK` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Stop |
| `E3_FORBINDELSE` | Ingen forbindelse. Intet er kørt | Tjek netværket |
| `E3_TESTFLAG`, `E3_IKKE_LOKAL` | Vinduet har en indstilling, der ikke passer til kommandoen. Intet er kørt | Åbn et nyt vindue |

**Tilbagerulning.** Fjerner de to funktioner; ingen data røres. Er Overblik ude, viser »Seneste ændringer« bagefter »Kunne ikke hentes«. Kræver også en frisk kopi.

```bash
zsh tools/redaktion-etape3-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```

## 5. Når en anden databaseændring kommer først

Flet main ind, og sørg for, at blokken og verify-enheden stadig står sidst. Skift `PROD_SQL` i `tests/sql/test-redaktion-etape3-upgrade.sh` og commit'et i afsnit 1 til det,
der nu er i prod. Har ændringen rørt en af de fire funktioner i `foer.sql`, så ret md5 dér. Kør testen; den siger, hvilken SHA-256 i `koer-blok.zsh` der skal rettes. Projektejeren skal sige ja til det nye commit.
