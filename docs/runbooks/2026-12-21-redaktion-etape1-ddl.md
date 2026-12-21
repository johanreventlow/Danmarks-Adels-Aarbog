# Prod-runbook: blokken `redaktion-etape1` (PR 2 i redaktionens etape 1, #552)

Du lægger en ændring på databasen i prod. Bagefter kan databasen vise en posts historik i almindelige ord, huske, hvilken
handling i Redaktionen en ændring kom fra, og sige nej, når nogen prøver at slette et udsagn fra bogen.

**Det mærkes med det samme:**
- Bogens udsagn om, hvilke godser, embeder og begivenheder en person er knyttet til, kan ikke længere slettes, hverken på web
  eller mobil. Det samme gælder et gods, der hører under et andet. Ejerforhold, redaktionen selv har tilføjet, kan stadig slettes.
- Alt andet er usynligt, indtil PR 3 kommer på web.

Alle kommandoer køres i dit eget Terminal-vindue, stående i det checkout, som PR'en er godkendt fra. Kør én kommando ad gangen,
og læs svaret, før du går videre. Scriptet viser kun tal, OK-linjer og koder. Står der `STOP`, så gå til afsnit 5.

**Send aldrig filerne i `~/.private/redaktion-etape1/` til nogen eller ind i en chat.** De kan rumme oplysninger om nulevende.
Det, scriptet skriver på skærmen, må du gerne dele.

## 1. Før du begynder

- CI på PR'en er grøn, og du har sagt ja til netop det commit.
- Ingen andre ændrer databasen imens. Sig det til de andre sessioner.
- Der må ikke være kommet nye databaseændringer i `main`, siden PR'en blev lavet. De to næste kommandoer viser det. Den sidste skal
  svare med ingenting; skriver den noget, så stop.

```sh
git fetch
```

```sh
git log --oneline a76db943..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

Prøv så scriptet uden forbindelse til noget. Det skal slutte med `OK toerloeb`, og `checkout` skal være det commit, du godkendte.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh
```

## 2. Backup

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --backup
```

Kommandoen læser kun. Notér linjerne `OK backup` og `OK backup_sha256`; de skal i §101 til sidst. Den skriver også næste kommando
med filens navn i.

## 3. Generalprøve på din egen maskine

Prøven indlæser backuppen i en ny, lokal database og kører hele forløbet på den: før-måling, ændringen, kontrol, måling af
hastigheden, tilbagerulning og ændringen igen. Prod røres ikke. Kopiér kommandoen fra backuppen; den ser sådan ud:

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --generalproeve ~/.private/redaktion-etape1/daa-prod-<tid>-foer-redaktion-etape1.dump
```

**Diskplads:** regn med ca. 170 MB, og hav mindst 2 GB fri. Scriptet stopper selv under 2 GB.

| | Målt på den syntetiske prøve | Ventet for prod |
|---|---|---|
| Databasen, der tages backup af | 69 MB | 147 MB |
| Backupfilen | 6 MB | ca. 22 MB (som 20/12) |
| Den lokale kopi | 59 MB, og stadig 59 MB til sidst | højst ca. 147 MB |
| Disken i alt under prøven | 59-78 MB | ca. 150 MB |

Resten af de 2 GB er luft til Postgres' egne arbejdsfiler, som kan fylde op til 1 GB.

**Se på disse linjer:**

| Linje | Skal være |
|---|---|
| `ANTAL restore_fejl` | Et lille tal er i orden (9 den 20/12): Supabases egne dele findes ikke på din maskine. Rører en fejl vores data, stopper scriptet selv |
| `OK foer` | Skal stå der. `ANTAL change_set` og `ANTAL change_event` skal være som i prod (afsnit 4, trin 1) |
| `MAAL blok` | Under 1000 ms. Er den over, så stop, og vis tallet |
| `ANTAL laas_…` | Må kun nævne `change_set` |
| `MAAL historik_…_median` | Alle under **700 ms**. Ellers stopper scriptet med `E1_LANGSOM`, og ændringen må ikke udrulles |
| `ANTAL uden_subjekt_ufundet`, `ANTAL handling_flere_poster`, `ANTAL handling_faa_poster_…` | 0. Ellers skriver scriptet `BEMÆRK E1_TAL`; se nedenfor |
| `OK tilbagerulning` og `OK generalproeve` | Skal stå der |

**De 700 ms** er et groft skøn, fordi din maskine ikke er prods. Det rigtige krav er 1 sekund og måles i prod bagefter. Kommer
`E1_LANGSOM`, går opgaven tilbage til udvikling (Task 9: måske et indeks). Så kommer der en ny version med nye kontroltal og en ny
CI-kørsel, og du begynder forfra.

**Fire indstillinger afgøres her.** Funktionen `historik_saet_for_post` har fire indstillinger, der styrer, hvordan databasen søger
(`enable_nestloop`, `enable_mergejoin`, `enable_memoize`, `jit`). De er valgt ud fra opdigtede data. Tallene fra din kopi afgør, om de
også passer til de rigtige: er alle medianer under 700 ms, bliver de stående. Er en af dem over, er de det første, der skal ses på.

**Står der `BEMÆRK E1_TAL`:** du kan godt udrulle PR 2. Notér tallene, og vis dem. De skal afgøres, **før PR 3** bygges færdig:
- `handling_flere_poster` og `handling_faa_poster_…`: nogle gamle, samlede ændringer ligner én enkelt handling. PR 3 skal have en
  »Fortryd«-knap på enkelte handlinger, og den må ikke dukke op på en stor oprydning. Det skal afgøres, om de sæt skal undtages.
- `uden_subjekt_ufundet`: nogle ændringer kan ikke findes under nogen post, så historikken ville mangle dem.

**Når du har noteret tallene, sletter du kopien.** Den rummer oplysninger om nulevende, og der ligger allerede ni ældre prod-kopier i
karantæne. Scriptet skriver kommandoen med det rigtige navn som sidste linje, også når prøven stopper undervejs. Den ser sådan ud:

```sh
dropdb e1_gp_<tid>
```

Går en måling galt, kunne Postgres skrive id'er fra databasen i sin egen log på din maskine. Scriptet slår den logning fra på kopien,
før noget indlæses.

Vis tallene, og sig ja eller nej til at fortsætte.

## 4. Udrulning i prod

Gem ikke noget i Redaktionen, mens du gør det. Ændringen låser tabellen med ændringssæt, til den er færdig; det plejer at tage nogle
sekunder.

**Trin 1.** Se efter, om prod står, som den skal. Kommandoen læser kun.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --foer
```

Den skal slutte med `OK foer`. Er `ANTAL change_set` eller `ANTAL change_event` steget siden backuppen, har nogen gemt noget. Så tag en ny
backup (afsnit 2). Generalprøven behøver du ikke gentage for det.

**Trin 2.** Læg ændringen på prod.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --jeg-mener-det
```

Den skal slutte med `OK udrulning`. Før-måling, ændring og kontrol sker samlet: går én af dem galt, er intet ændret.

**Trin 3.** Kontrollér og mål i prod. Kommandoen læser kun.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --efter
```

Den skal slutte med `OK efter`.
- `BEMÆRK E1_LANGSOM` betyder, at historikken er over **1000 ms** i prod. PR 2 bliver stående, og du ruller ikke tilbage for det, for
  ingen bruger historikken endnu. Men **PR 3 merges ikke**, før det er rettet.
- `BEMÆRK E1_TAL` betyder det samme som i afsnit 3.
- Stopper målingen med en fejl, kan id'er stå i Supabases egen log. Den ligger samme sted som resten af data.

**Trin 4.** Kør Supabases sikkerhedstjek (Dashboard → Advisors → Security), eller bed Claude om `get_advisors`. De eneste nye linjer må
være `authenticated_security_definer_function_executable` for `red_historik`, `red_min_handling` og `red_relation_oprindelse`.
`red_saet_estate` og `red_placer_sted` stod der i forvejen. Er der andet nyt, så stop, og vis det.

**Trin 5.** Lad Claude opdatere §101 i `docs/database-current-state.md` og `docs/changelog.md` med commit, backuppens navn og sha256,
tallene fra `--generalproeve`, `--jeg-mener-det` og `--efter` og svaret fra trin 4.

**Trin 6.** Merge PR 2. Web går live ca. 3 minutter efter.

**Bagefter:** kør aldrig `tools/7b-l1b-ddl/koer-blok.zsh` igen, heller ikke dens `fortryd-ddl`. Den hører til databasen, som den var før. Den
ville afvise eller overskrive to funktioner, der nu er ændret (`red_publicer_udgave` og `person_purge_undtagelser`).

## 5. Hvis noget går galt

Scriptet skriver `FEJL` og `STOP` med en kode. Find koden her, oppefra:

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `E1_RULLET_TILBAGE` med `FEJL SQLSTATE 55P03` | Nogen brugte tabellen. Intet er ændret | Vent et minut, og kør samme kommando igen. Sker det tre gange, så stop og spørg |
| `E1_FOER_BLOK_FINDES` | Ændringen ligger der allerede, og intet nyt er sket | Kør `--efter` (afsnit 4, trin 3) |
| En anden `E1_FOER_…` | Prod står ikke, som ændringen forventer. Koden nævner funktionen. Intet er ændret | Stop, og vis linjerne. Kør ikke igen |
| `E1_RULLET_TILBAGE` med en anden `FEJL` | Intet er ændret | Stop, og vis linjerne |
| `E1_UDFALD_UKENDT` | Forbindelsen røg, så vi ved ikke, om ændringen nåede frem | Se nedenfor |
| `E1_SHA` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Stop. Du står nok i et forkert checkout |
| `E1_FORBINDELSE` | Ingen forbindelse til databasen. Intet er kørt | Tjek netværket, og prøv igen |
| `E1_BACKUP` | Der er ingen brugbar backup | Udrul ikke, før en backup er lykkedes |
| `E1_EFTER` | Kontrollen eller målingen i prod stoppede. Intet er ændret af den | Vis linjerne. Merge ikke |
| `E1_OK_MANGLER` | Ændringen er lagt på, men kontrollen svarede ikke | Kør `--efter` |
| `E1_LANGSOM`, `E1_GP…` | Generalprøven stoppede. Prod er ikke rørt | Udrul ikke. Vis linjerne, og slet kopien |
| `E1_GP_ROLLER` | Din lokale Postgres mangler en rolle (alle fire fandtes 21/12) | `createuser --no-login <rolle>` for den, der mangler |

**Ved `E1_UDFALD_UKENDT`** kører du før-målingen:

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --foer
```

- `OK foer`: ændringen nåede ikke frem. Kør trin 2 igen.
- `E1_FOER_BLOK_FINDES`: den nåede frem. Kør `--efter`.
- Alt andet: stop, og vis linjerne.

Var det en tilbagerulning, der blev afbrudt, er det omvendt: `OK foer` betyder, at den er gennemført, og `E1_FOER_BLOK_FINDES`, at den
ikke er.

## 6. Tilbagerulning

Brug den kun, hvis ændringen i sig selv giver fejl i prod. En langsom historik er ikke en grund.

**Rækkefølgen er vigtig: web skal først være rullet tilbage til en version fra før PR 3.** Web fra PR 3 kalder funktioner, som
tilbagerulningen fjerner, og så kan redaktøren ikke gemme godser og steder. Er PR 3 ikke merget endnu, er der intet at rulle tilbage på web.

Prøv uden forbindelse først. Den skal slutte med `OK toerloeb fortryd-ddl`.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh fortryd-ddl
```

Rul så databasen tilbage. Den skal slutte med `OK fortryd-ddl`.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```

- **Det går tabt:** hvilken handling hver ændring kom fra (`ANTAL tabte_handlingsnoegler`). Selve ændringerne og deres historik bliver.
- **Det bliver stående:** udgaver, der er publiceret efter udrulningen, har stadig kilden noteret i ændringssættet.
- Bogens udsagn kan slettes igen, som før.
- Er en af funktionerne ændret siden udrulningen, eller har nogen fået ekstra adgang til dem, stopper den uden at ændre noget.
- Filen kan kun køres gennem scriptet eller `psql`, ikke gennem Supabases SQL-editor eller Claudes databaseadgang.

## 7. For den, der vedligeholder scriptet

| Fil | SHA-256 (står også i `koer-blok.zsh`) |
|---|---|
| blokken `redaktion-etape1` i `db-migrations.sql` | `18a63c7dc5adefd482cb75408a4bff07bde57e03078aa99915b34bffdc4fe43a` |
| verify-enheden `redaktion-etape1` i `db-verify.sql` | `29006c0b9114f60a878bff081759c40b90c08d10f4fbe7ffba51257c943256e8` |
| `tools/redaktion-etape1-ddl/foer.sql` | `793c4129b160798c2f07395e9fc88ec58f5adcf8f32203f4955e125e033e36d7` |
| `tools/redaktion-etape1-ddl/maal.sql` | `6ae0c1d344efb2ce01aec3b6f07909840a91dc04146009dc9e36f2c85e2541c7` |
| `docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql` | `c670b554dc37369765974b0de40ca10a25180afa20e58a30ee06e994e223b055` |

- Ændres en af dem, opdateres værdien her og i scriptet i samme commit, og `tools/redaktion-etape1-ddl/proev-lokalt.sh` køres igen.
  Tilbagerulningsfilen dannes af `gen-fortryd.sh`; opgraderingstesten kontrollerer den.
- **Udgangspunkt, målt i prod 21/12 med læseadgang:** de syv erstattede funktioner har md5 som i `a76db943`, ejes af `postgres` og er
  lukket for PUBLIC og anon; `service_role` kan kun kalde `begin_change_set`. PostgreSQL 17.6. `foer.sql` kræver netop det.
- **Standardretten i prod:** nye funktioner i `public`, som `postgres` opretter, får EXECUTE til `service_role`. Blokken og
  tilbagerulningen lukker selv for den. Generalprøven giver kopien samme standardret, fordi den ikke følger med til den lokale bruger.
- **Prøvet lokalt 21/12** på en syntetisk base, der ejes af `postgres` (ikke superbruger) med den standardret: alle trin ovenfor, ni
  afvigelser i før-målingen, en låst tabel, en mistet forbindelse, en ufuldstændig kopi og en for lav grænse. Blokken tog 14-27 ms og
  hele transaktionen 56-86 ms uden netværk; højeste historikmedian var 264 ms.
- **Ikke prøvet:** forbindelsen til prod og et rigtigt Supabase-dump. Scriptet læser `~/.Renviron` som L1b's script, der har kørt i prod.
