# Ti år efter dødsfaldet: udrulning i prod (#909)

Blokken `ti-aar-efter-doeden` i `db-migrations.sql` skjuler en person for gæster og medlemmer, til der er gået ti år efter dødsfaldet
([plan](../superpowers/plans/2026-12-26-ti-aar-efter-doeden.md)). Redaktøren ser personen som før. Er dødsåret usikkert, tæller den seneste mulige dato.

**Hvad den gør:** tre nye og fjorten ændrede funktioner, og `person.visning_floruit` regnes om. Ingen påstande, konklusioner eller tabeller ændres.
Læserne ser færre personer, og vielser med en skjult ægtefælle forsvinder.

## 1. Forudsætninger

- Projektejerens ja til det bestemte commit, grøn CI på PR'en, og PR'en er ikke merget endnu.
- **Ingen import er i gang**, og ingen anden session ændrer databasen imens. Før-kontrollen stopper ved en åben import (`TA_FOER_IMPORT`).
- Blokken `navneformer` ([§134](../database-historik.md)) er den nyeste databaseændring i prod. Blokken er prøvet på det SQL, der står som `PROD_SQL` i
  `tests/sql/test-ti-aar-efter-doeden-upgrade.sh` (nu `e7a8131b0`). Ellers: afsnit 5.

**Låse:** ingen tabel låses, så ingen venter. Kun personer, hvis `visning_floruit` ændrer sig, får deres række låst, til blokken er færdig.

Scriptet viser kun tal, OK-linjer og koder. **Send aldrig filerne i `~/.private/ti-aar/` til nogen:** fejltekster og kopier kan rumme oplysninger om
nulevende.

## 2. Forløb

Fra roden af et rent checkout af det godkendte commit, én kommando ad gangen:

```bash
zsh tools/ti-aar-ddl/koer-blok.zsh                             # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi               # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/ti-aar-ddl/koer-blok.zsh --backup                    # dump til generalprøven, ~/.private/ti-aar/
zsh tools/ti-aar-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/ti-aar-ddl/koer-blok.zsh --foer
zsh tools/ti-aar-ddl/koer-blok.zsh --jeg-mener-det             # kalder selv kraev-frisk
zsh tools/ti-aar-ddl/koer-blok.zsh --efter
```

Vent med at åbne hjemmesiden, til `--efter` er færdig: målingen belaster basen.

Hvad man ser:

- `ANTAL skjules_doed_inden_for_ti_aar` og `ANTAL skjules_doedsaar_ukendt`: hvor mange personer gæster mister. 26/12 var det 4 i alt, før Bardenfleth og Ahlefeldt kom ind.
  **Er tallet meget større, så stop, og find ud af hvorfor, før blokken lægges på.**
- `ANTAL familier_hvis_vielse_skjules`: vielser, gæster mister (26/12: 2).
- `MAAL personliste` og `MAAL person_facts`: svartiden for en gæst. Reglen gør begge langsommere. Generalprøven stopper, hvis en af dem bliver over 500 ms langsommere.
- Efter udrulningen skal `ANTAL skjulte_af_ti_aars_reglen` være det samme som `ANTAL skjules_raekker` før. Det tæller poster, så det kan være større end antallet af personer.

Bagefter:

1. Kør Supabases sikkerhedstjek. Der skal ikke være nye linjer.
2. Slet generalprøvens kopi og dumpet; de rummer oplysninger om nulevende.
3. Skriv et afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md` og `docs/changelog.md`. Først derefter merges PR'en.

Flytning af ældre biografier (`red_apply_reimport_legacy_migration`) stopper med `LEGACY_MIGRATION_PUBLICATION_GATE_MISMATCH`, hvis personen er skjult af
reglen. Intet bliver skrevet eller vist; sådan en biografi må vente eller få en særskilt løsning.

Forsiden hos en gæst kan vise en skjult person i op til en time, og telefonens lokale kopi i op til 30 dage.

## 3. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `TA_INGEN_FRISK_KOPI` | Kopien mangler, er for gammel, eller der er gemt noget siden. Intet er ændret | Tag en ny kopi, og kør igen |
| `TA_FOER_IMPORT` | En import er i gang. Intet er ændret | Gør importen færdig først |
| `TA_FOER_UVALGT` | En synlig person har en nyere døds- eller fødselsdato, som ingen konklusion har valgt, og reglen ville overse den. Intet er ændret | Stop, og vis tallet: datoen skal vælges i redaktionen først |
| `TA_FOER_FINDES` | Blokken ligger der allerede | Kør `--efter` |
| `TA_FOER_AFVIGER` | En af de fjorten funktioner er ikke den, blokken er prøvet på. Intet er ændret | Stop, og vis linjerne |
| `TA_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; linjen `FEJL` ovenover siger hvorfor | Stop, og vis linjerne |
| `TA_UDFALD_UKENDT` | Forbindelsen røg, eller fejlen kom under eller efter COMMIT, så ændringen kan være gennemført | Kør `--foer`. `OK foer`: blokken er der ikke. `TA_FOER_FINDES`: den er der. Ved en udrulning skal den være der; ved en tilbagerulning skal den være væk |
| `TA_SVARTID`, `TA_LANG` | Kopien blev for langsom. Prod er ikke rørt | Kør generalprøven igen, når maskinen er i ro. Gentager det sig, så udrul ikke |
| `TA_LAASE` | Blokken låste noget uventet på kopien. Prod er ikke rørt | Stop, og vis linjerne |
| `TA_GAEST_FORSKEL`, `TA_GAEST_LAEK` | Gæsten ser andre personer end ventet | Stop, og vis linjerne. Er det efter udrulningen: afsnit 4 |
| `TA_GAEST_TOM`, `TA_MAAL_TOM` | Gæsten ser ingen personer eller ingen oplysninger, så intet er kontrolleret | Stop, og vis linjerne |
| `TA_GP_ROLLER` | Den lokale PostgreSQL mangler en af rollerne `anon`, `authenticated`, `service_role` og `postgres`. Prod er ikke rørt | Opret den, der mangler, med `createuser --no-login <navn>`, og kør generalprøven igen |
| `TA_EFTER`, `TA_MAAL`, `TA_OK_MANGLER` | En kontrol efter ændringen er ikke grøn, eller den nåede ikke til ende | Stop, og vis linjerne |
| `TA_FORBINDELSE`, `TA_BACKUP` | Forbindelsen eller kopien mislykkedes. Prod er ikke ændret | Ret det, linjen siger, og kør igen |
| `TA_SHA`, `TA_UDTRAEK` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Stop |

## 4. Tilbagerulning

**Kun hvis noget er gået galt.** Sætter de fjorten gamle funktioner tilbage, fjerner de tre nye og regner `visning_floruit` om. Gæster kan derefter se de
skjulte personer igen. Kræver en frisk kopi. Kommandoen er `koer-blok.zsh` med argumenterne `fortryd-ddl --jeg-mener-det`. Den nægter, og intet er ændret, med:

- `TA_FORTRYD_TRANSAKTION`: filen blev kørt uden om scriptet og uden `-1`.
- `TA_FORTRYD_IMPORT`: en import er i gang.
- `TA_FORTRYD_DRIFT`: en senere ændring har rørt en af funktionerne.

## 5. Når en anden databaseændring kommer først

Flet main ind, og sørg for, at blokken og verify-enheden stadig står sidst. Skift `PROD_SQL` til det, der nu er i prod, pensionér den andens
opgraderingstest (`tests/ikke-i-ci.txt`), og lad trin 5 rulle den nye ændring tilbage først. Har ændringen rørt en af de fjorten funktioner, så lav kroppen i
blokken, md5-summerne i `foer.sql` og kroppen i tilbagerulningen om, og ret `SHA_*` i `koer-blok.zsh`. Projektejeren skal sige ja til det nye commit.

**#976 (tillægskernen)** gendanner `private.check_import_regel` med `person_offentlig`. Den af de to, der kommer sidst, skal bruge
`private.person_grundregel` dér; ellers kan en import ikke binde til en nyligt død. Verify-enheden `ti-aar-efter-doeden` bliver rød, hvis det glemmes.
