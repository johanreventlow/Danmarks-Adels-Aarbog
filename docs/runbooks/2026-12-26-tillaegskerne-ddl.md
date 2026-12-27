# Tillægskernen: udrulning i prod (#883)

> **`tillaeg-status` er kørt i prod 2026-12-27:** se [§127](../database-historik.md).

Runbooken dækker indtil videre én blok, `tillaeg-status` (opgave 5a i [planen](../superpowers/plans/2026-12-26-tillaegskerne.md)). Blokkene fra opgave
5b og frem føjes til her og i `tools/tillaeg-kerne-ddl/`.

Blokken `tillaeg-status` i `db-migrations.sql` tilføjer to funktioner, der kun læser:

- `private.tillaeg_tilstand`: en kontrolsum over alt det, et tillæg bygger på. Kan ikke kaldes udefra.
- `public.red_tillaeg_status`: viser redaktøren summen, og hvor en import står.

**Ingen data, tabeller eller andre funktioner ændres, og hjemmesiden og appen mærker intet.** Kræver projektejerens ja, og at blokken
`vielse-tekst` (#958, §126) er i prod og er den nyeste databaseændring dér (ellers: afsnit 3). Før-kontrollen stopper, hvis den mangler.
Blokken er prøvet på det SQL, der står som `PROD_SQL` i `tests/sql/test-tillaeg-upgrade.sh` (nu `6a83dd2f5`, fletningen af #958).

**Låse:** ingen tabel låses, så ingen læser eller redaktør venter. Blokken, verify-enheden og COMMIT sendes som én besked til serveren. Hver sætning har
højst 1 sekund, og en optaget lås venter scriptet højst 300 ms på; så rulles alt tilbage, og det prøves igen, højst 10 gange (`ANTAL udrulning_forsoeg`).
Generalprøven udskriver tiden som `MAAL blok_til_commit` og stopper over 1 sekund. Lokalt er den målt til 16 ms (tilbagerulningen 3 ms). COMMIT selv er ikke målt og har ingen grænse.

Scriptet viser kun tal, OK-linjer og koder. **Send aldrig filerne i `~/.private/tillaeg-kerne/` til nogen:** fejltekster og kopier kan rumme
oplysninger om nulevende.

## 1. Forløb

CI på PR'en er grøn, ingen anden session ændrer databasen imens, og PR'en er ikke merget endnu. Fra roden af et rent checkout af det
godkendte commit, én kommando ad gangen:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                             # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --backup             # dump til generalprøven, ~/.private/tillaeg-kerne/
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --generalproeve <dumpfil>
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --foer
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --efter
```

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet begge, når udrulningen er bekræftet.

`--generalproeve` og `--efter` måler kontrolsummen over 400 af basens personer. Kravet er under 2 sekunder. `BEMÆRK TILLAEG_LANGSOM` betyder, at det ikke er
overholdt: funktionerne må blive, men sig det til den, der bygger opgave 5b, for summen regnes dér to gange under lås.

Bagefter:

1. Kør Supabases sikkerhedstjek. Den eneste nye linje må være `authenticated_security_definer_function_executable` for `red_tillaeg_status`.
2. Skriv et afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md` og `docs/changelog.md`. Først derefter merges PR'en.

## 2. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `TILLAEG_INGEN_FRISK_KOPI` | Kopien mangler, er for gammel, eller der er gemt noget siden. Intet er ændret | Tag en ny kopi, og kør igen |
| `TILLAEG_STATUS_FOER_FORGAENGER` | Blokken `vielse-tekst` er ikke i databasen. Intet er ændret | Læg den på først ([runbook](2026-12-26-vielse-tekst-ddl.md)) |
| `TILLAEG_STATUS_FOER_FINDES` | Funktionerne ligger der allerede | Kør `--efter` |
| `TILLAEG_STATUS_FOER_AFVIGER` | Databasen er ændret, siden blokken blev prøvet. Intet er ændret | Stop, og vis linjerne |
| `TILLAEG_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; linjen `FEJL` ovenover siger hvorfor | Ved `SQLSTATE 55P03` (låsen kom ikke efter 10 forsøg) eller `57014` (en sætning tog over sin grænse): intet er ændret; vent et minut, og kør igen. Ellers stop, og vis linjerne |
| `TILLAEG_UDFALD_UKENDT` | Forbindelsen røg, eller fejlen kom under eller efter COMMIT, så ændringen kan være gennemført | Kør `--foer`. `OK foer`: intet er lagt på. `TILLAEG_STATUS_FOER_FINDES`: den er lagt på (ved en udrulning: kør `--efter`; ved en tilbagerulning: kør den igen) |
| `TILLAEG_GP_ROLLER` | Den lokale PostgreSQL mangler en af rollerne `anon`, `authenticated`, `service_role` og `postgres`. Prod er ikke rørt | Opret den, der mangler, med `createuser --no-login <navn>`, og kør generalprøven igen |
| `TILLAEG_SHA`, `TILLAEG_UDTRAEK` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Stop |
| `TILLAEG_STATUS_FORTRYD_KERNE` | Kernen (opgave 5b) er lagt på og bruger funktionen. Intet er ændret | Rul blokken `tillaeg-kerne` tilbage først |

**Tilbagerulning.** Fjerner de to funktioner; ingen data røres. Kræver også en frisk kopi:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status fortryd-ddl --jeg-mener-det
```

## 3. Når en anden databaseændring kommer først

Kommer en anden databaseændring imellem: flet main ind, og sørg for, at blokken og verify-enheden stadig står sidst. Skift `PROD_SQL` til det, der nu er i
prod, pensionér den andens opgraderingstest (`tests/ikke-i-ci.txt`), og lad trin 5 rulle den nye ændring tilbage først. Har ændringen rørt en af de tre
funktioner i `foer.sql`, så ret md5 dér og `SHA_FOER` i `koer-blok.zsh`. Får en af de elleve tabeller en ny kolonne, er den med i summen af sig selv; ark fra
før skal laves om. Kommer der en ny tabel, bliver `test-tillaeg-kerne.sql` rød, indtil det er besluttet, om den skal dækkes. Bruger en funktion dynamisk SQL,
skal den også stå i `tests/sql/tillaeg-laase-inventar.py`. Projektejeren skal sige ja til det nye commit.
