# Prod-runbook: blokken `redaktion-etape1` (PR 2 i redaktionens etape 1, #552)

Du lægger en ændring på databasen i prod. Bagefter kan databasen vise en posts historik i almindelige ord, huske, hvilken
handling i Redaktionen en ændring kom fra, og sige nej, når nogen prøver at slette et udsagn fra bogen.

**Det mærkes med det samme:**
- Bogens udsagn om, hvilke godser, embeder og begivenheder en person er knyttet til, kan ikke længere slettes, hverken på web
  eller mobil. Det samme gælder et gods, der hører under et andet. Ejerforhold, redaktionen selv har tilføjet, kan stadig slettes.
- Alt andet er usynligt, indtil PR 3 kommer på web.

Alle kommandoer køres i dit eget Terminal-vindue, stående i det checkout, som PR'en er godkendt fra. Kør én kommando ad gangen,
og læs svaret, før du går videre. Scriptet viser kun tal, OK-linjer og koder. Står der `STOP`, så gå til afsnit 5.

Begynd med at gå til mappen. Gør det igen, hvis du åbner et nyt vindue.

```sh
cd /Users/johanreventlow/TypeScript/danmarksadelsaarbog/.claude/worktrees/redaktion-etape1-design
```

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
med filens navn i. Går den i stykker undervejs, får den halve fil navnet `….ufuldstaendig`. Brug den ikke; tag en ny backup.

## 3. Generalprøve på din egen maskine

Prøven indlæser backuppen i en ny, lokal database og kører hele forløbet på den: før-måling, ændringen, kontrol, måling af
hastigheden, tilbagerulning og ændringen igen. Prod røres ikke. Kopiér kommandoen fra backuppen; den ser sådan ud:

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --generalproeve ~/.private/redaktion-etape1/daa-prod-<tid>-foer-redaktion-etape1.dump
```

**Diskplads:** regn med op til ca. 300 MB, og hav mindst 2 GB fri. Scriptet stopper selv under 2 GB.

| | Målt på den syntetiske prøve | Ventet for prod |
|---|---|---|
| Databasen, der tages backup af | 69 MB | 147 MB |
| Backupfilen | 6 MB | ca. 22 MB (som 20/12) |
| Den lokale kopi | 59 MB, og stadig 59 MB til sidst | højst ca. 147 MB |
| Disken i alt under prøven | 59-116 MB | 150-250 MB |

Resten af de 2 GB er luft til Postgres' egne arbejdsfiler, som kan fylde op til 1 GB.

**Du skal kun se på slutningen.** Scriptet holder selv tallene op mod grænserne:
- Står der `OK generalproeve`, er alt i orden. Står der også `BEMÆRK E1_TAL`, så se nedenfor.
- Står der `STOP`, må ændringen ikke udrulles. Prod er ikke rørt.

Det kontrollerer scriptet:

| Linje | Grænse |
|---|---|
| `ANTAL restore_fejl` | Et lille tal er i orden (9 den 20/12): Supabases egne dele findes ikke på din maskine. Rører en fejl vores data, eller bliver indlæsningen ikke færdig, kommer `STOP E1_GP_RESTORE` |
| `MAAL blok` | Højst 1000 ms, ellers `STOP E1_BLOK_LANGSOM` |
| `ANTAL laas_…` | Må kun nævne `change_set`, ellers `STOP E1_LAASE` |
| `MAAL historik_…_median` | Højst **700 ms**, ellers `STOP E1_LANGSOM` |
| `ANTAL uden_subjekt_ufundet`, `ANTAL handling_flere_poster`, `ANTAL handling_faa_poster_…` | 0, ellers `BEMÆRK E1_TAL`; se nedenfor |

**Se selv efter ét tal:** `ANTAL bogens_uden_for_spaerring` skal være **7** (4 `henviser_til`, 2 `fejlpost_af`, 1 `gren_af`). Det er
bogens forbindelser, som spærringen ikke dækker. Er tallet et andet, så vis det; det stopper ikke udrulningen, men skal afgøres før PR 3.

**De 700 ms** er et groft skøn, fordi din maskine ikke er prods. Det rigtige krav er 1 sekund og måles i prod bagefter. Kommer
`E1_LANGSOM`, går opgaven tilbage til udvikling (Task 9: måske et indeks). Så kommer der en ny version med nye kontroltal og en ny
CI-kørsel, og du begynder forfra.

**Fire indstillinger afgøres her.** Funktionen `historik_saet_for_post` har fire indstillinger, der styrer, hvordan databasen søger
(`enable_nestloop`, `enable_mergejoin`, `enable_memoize`, `jit`). De er valgt ud fra opdigtede data. Tallene fra din kopi afgør, om de
også passer til de rigtige: er alle medianer under 700 ms, bliver de stående. Er en af dem over, er de det første, der skal ses på.

**Står der `BEMÆRK E1_TAL`:** du kan godt udrulle PR 2. Notér tallene, og vis dem. (For de to
`handling_`-tal er det afgjort 2026-12-22, `docs/decisions.md`.) De handler om:
- `handling_flere_poster` og `handling_faa_poster_…`: nogle gamle, samlede ændringer ligner én enkelt handling. PR 3 skal have en
  »Fortryd«-knap på enkelte handlinger. De sæt får knappen, men altid med et spørgsmål først.
- `uden_subjekt_ufundet`: nogle ændringer kan ikke findes under nogen post, så historikken ville mangle dem.

**Når du har noteret tallene, sletter du kopien.** Den rummer oplysninger om nulevende, og der ligger allerede ni ældre prod-kopier i
karantæne. Scriptet skriver kommandoen med det rigtige navn som sidste linje, også når prøven stopper, eller du afbryder den med Ctrl-C.
Navnet står også i linjen `OK kopi_navn`, før indlæsningen begynder. Kommandoen ser sådan ud:

```sh
dropdb e1_gp_<tid>
```

Nåede du at lukke vinduet, viser denne kommando navnene på de kopier, der ligger der. (Navne med `e1_gptest_` er opdigtede prøvedata.)

```sh
psql -X -At -d postgres -c "SELECT datname FROM pg_database WHERE datname ~ '^e1_gp_[0-9]'"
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

Den skal skrive `OK foer` og derefter `OK backup_passer`. Står der i stedet `BEMÆRK E1_NYE_DATA`, har nogen gemt noget siden backuppen, og
ved `BEMÆRK E1_INGEN_BACKUP` mangler den helt. Så tag en ny backup (afsnit 2). Generalprøven behøver du ikke gentage for det.

**Trin 2.** Læg ændringen på prod.

```sh
zsh tools/redaktion-etape1-ddl/koer-blok.zsh --jeg-mener-det
```

Den skal slutte med `OK udrulning`. Før-måling, ændring og kontrol sker samlet: går én af dem galt, er intet ændret.
`MAAL blok` må gerne være større her end i generalprøven. Grænsen på 1000 ms gælder kun dér; i prod tæller turen over nettet med.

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

**Stopper `--generalproeve`, uanset kode: prod er ikke rørt. Udrul ikke, vis linjerne, og slet kopien.** Resten af afsnittet gælder så ikke.

Ellers: scriptet skriver `FEJL` og `STOP` med en kode. Find koden her, oppefra. Står den der ikke, så stop, og vis linjerne.

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `E1_RULLET_TILBAGE` eller `E1_FOER` med `FEJL SQLSTATE 55P03` | Nogen brugte tabellen. Intet er ændret | Vent et minut, og kør samme kommando igen. Sker det tre gange, så stop og spørg |
| `E1_FOER_BLOK_FINDES` | Ændringen ligger der allerede, og intet nyt er sket | Kør `--efter` (afsnit 4, trin 3) |
| En anden `E1_FOER_…` | Prod står ikke, som ændringen forventer. Koden nævner funktionen. Intet er ændret | Stop, og vis linjerne. Kør ikke igen |
| `E1_RULLET_TILBAGE` med en anden `FEJL` | Intet er ændret | Stop, og vis linjerne |
| `E1_UDFALD_UKENDT` | Forbindelsen røg, så vi ved ikke, om ændringen nåede frem | Se nedenfor |
| `E1_SHA` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Stop. Du står nok i et forkert checkout |
| `E1_CHECKOUT`, `E1_UDTRAEK` | Scriptet kan ikke finde sine filer, eller de er ikke hele. Intet er kørt | Kør `cd`-linjen øverst igen. Hjælper det ikke, så stop og spørg |
| `E1_TESTFLAG`, `E1_IKKE_LOKAL` | Vinduet har en indstilling, der hører til prøverne eller til en anden database. Intet er kørt | Åbn et nyt Terminal-vindue, kør `cd`-linjen, og prøv igen |
| `E1_FORBINDELSE` | Ingen forbindelse til databasen. Intet er kørt | Tjek netværket, og prøv igen |
| `E1_BACKUP` | Der er ingen brugbar backup. En halv fil hedder nu `….ufuldstaendig` | Udrul ikke, før en backup er lykkedes |
| `E1_EFTER` | Kontrollen eller målingen i prod stoppede. Intet er ændret af den | Vis linjerne. Merge ikke |
| `E1_OK_MANGLER` | Ændringen er lagt på, men kontrollen svarede ikke | Kør `--efter` |

Siger generalprøven `E1_GP_ROLLER`, mangler din lokale Postgres en rolle (alle fire fandtes 21/12). Opret den med
`createuser --no-login <rolle>`, og kør generalprøven igen.

**Ved `E1_UDFALD_UKENDT` fra `--jeg-mener-det`** kører du før-målingen:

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

**Rækkefølgen er vigtig: fra web-delen af #552 (PR 3) er merget, skal web først være rullet tilbage til en version fra før den.**
Web fra PR 3 kalder funktioner, som tilbagerulningen fjerner, og så kan redaktøren ikke gemme godser og steder. Forrige
webudgave gendannes i Vercel; det rører ikke databasen. Før merget er der intet at rulle tilbage på web.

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
| blokken `redaktion-etape1` i `db-migrations.sql` | `4848e03e9913490d97711696f46fb0c2e4baa95497f8920fd7f92d0eba049d97` |
| verify-enheden `redaktion-etape1` i `db-verify.sql` | `db025cc4c72ce341831f4b14118d6ea2b2c65bbab9cc6af608e5b19c3d79c946` |
| `tools/redaktion-etape1-ddl/foer.sql` | `793c4129b160798c2f07395e9fc88ec58f5adcf8f32203f4955e125e033e36d7` |
| `tools/redaktion-etape1-ddl/maal.sql` | `b9be60905c8518152076c673321448e1ef4ff629f7b2b5a7a03800a8a38d0191` |
| `docs/runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql` | `e4f8dba4c5372713b25d068e0426b22d16b0fc1b0b6cce4780877c09ee741fae` |

- Ændres en af dem, opdateres værdien her og i scriptet i samme commit, og `tools/redaktion-etape1-ddl/proev-lokalt.sh` køres igen.
  Tilbagerulningsfilen dannes af `gen-fortryd.sh`; opgraderingstesten kontrollerer den.
- **Udgangspunkt, målt i prod 21/12 med læseadgang:** de syv erstattede funktioner har md5 som i `a76db943`, ejes af `postgres` og er
  lukket for PUBLIC og anon; `service_role` kan kun kalde `begin_change_set`. PostgreSQL 17.6. `foer.sql` kræver netop det.
- **Standardretten i prod:** nye funktioner i `public`, som `postgres` opretter, får EXECUTE til `service_role`. Blokken og
  tilbagerulningen lukker selv for den. Generalprøven giver kopien samme standardret, fordi den ikke følger med til den lokale bruger.
- **Prøvet lokalt 21/12** på en syntetisk base, der ejes af `postgres` (ikke superbruger) med den standardret: alle trin ovenfor, ni
  afvigelser i før-målingen, en låst tabel, en mistet forbindelse, Ctrl-C under indlæsning, blok og måling, en rød verify-enhed, en halv
  backup, en ufuldstændig kopi og brudte grænser. Blokken tog 14-27 ms og
  hele transaktionen 56-86 ms uden netværk; højeste historikmedian var 264 ms.
- **Ikke prøvet:** forbindelsen til prod og et rigtigt Supabase-dump. Scriptet læser `~/.Renviron` som L1b's script, der har kørt i prod.
