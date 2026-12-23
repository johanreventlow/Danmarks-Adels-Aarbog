# Prod-runbook: personens kreds i ét kald (#622 trin 4, del B)

Databasen får to nye funktioner, så en personside senere kan hente personen og familien i ét kald i stedet for hele slægten. **Intet ændrer
sig for læserne nu:** hjemmesiden bruger først funktionerne, når den næste PR er lagt ud. Ingen politik eller eksisterende
funktion røres, og der gemmes ingen nye data. Den eneste tabel, der røres, er den private med de færdigberegnede slægtled
(`private.person_kilde_koordinat`): den får et indeks, så linjernes stiftere kan slås op uden at sortere hele tabellen.

Redaktionen kan arbejde som normalt, men der må ikke være en import i gang. Mens indekset lægges på, kan ingen skrive i den tabel. Den bygges
om, når redaktionen gemmer en rettelse i slægtled, bognumre eller placeringer. Gemmes der netop imens, venter det, til udrulningen er færdig, højst nogle
sekunder. Er en sådan rettelse selv ved at blive gemt, venter udrulningen højst 2 sekunder og stopper så uden at have ændret noget. Læserne
mærker intet.

Kommandoerne køres i Terminal fra mappen `.worktrees/feat-622-kreds`, én ad gangen. Scriptet viser kun tal, OK-linjer og koder, og dem må
du gerne dele. **Del aldrig filerne i `~/.private/person-kreds-622/`;** de kan rumme oplysninger om nulevende.

## 1. Før du begynder

1. **Varsl alle sessioner, der arbejder på maskinen eller med databasen, og vent på svar.** Ingen må ændre databasen imens, og
   generalprøven kræver en rolig maskine: hvert trin har en tidsgrænse på 30 sekunder.
2. **Trin 3 (§109) og navnerensningen (§110) skal være i prod.** Ændringen er prøvet på prods SQL efter §110, `main`
   `ba76542d22228f34937307524064fe74b906392e`. Scriptet stopper selv med `PKR_FOER_TRIN3`, hvis trin 3 mangler.
3. **`main` skal være uændret for databasen.** Denne kommando skal svare med ingenting. Skriver den noget, så stop.

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

4. **CI på PR'en er grøn,** og mappen står på det godkendte commit uden lokale ændringer.

## 2. Backup

```sh
zsh tools/person-kreds-622-ddl/koer-blok.zsh --backup
```

## 3. Generalprøve på din egen maskine

Kopiér kommandoen, som backuppen skriver til sidst. Den indlæser backuppen lokalt, lægger ændringen på, ruller den tilbage og lægger den
på igen. Slutningen skal være `OK generalproeve`.

```sh
zsh tools/person-kreds-622-ddl/koer-blok.zsh --generalproeve ~/.private/person-kreds-622/daa-prod-<tid>-foer-person-kreds-622.dump
```

**Slet kopien** med den `dropdb`-kommando, scriptet skriver som sidste linje. Gør det, før du går videre, også hvis generalprøven fejlede.

## 4. Udrulning

```sh
zsh tools/person-kreds-622-ddl/koer-blok.zsh --foer
```

Skal skrive `OK foer` og `OK backup_passer`. Står der `BEMÆRK PKR_NYE_DATA`, så tag en ny backup.

```sh
zsh tools/person-kreds-622-ddl/koer-blok.zsh --jeg-mener-det
```

Skal slutte med `OK udrulning`. Undervejs skal der stå `OK gaest` og `OK gaest_kreds`:

- en gæst får de samme slægtled og bognumre før og efter
- i et fast udsnit af højst 60 personer rummer svarene kun personer, familiemedlemskaber og numre, som gæsten selv kan læse
- en person, gæsten ikke må se, giver intet svar

Går en kontrol galt, er intet ændret.

```sh
zsh tools/person-kreds-622-ddl/koer-blok.zsh --efter
```

Skal slutte med `OK efter`.

## 5. Efter udrulningen

1. Kør Supabases `get_advisors` (Claude kan gøre det). Den nævner, at gæster kan kalde en `SECURITY DEFINER`-funktion,
   `public_person_koordinater_for`. Det er ventet: funktionen prøver hver række med samme adgangskontrol som det nuværende koordinatkald.
2. Merge PR'en.
3. Send linjerne til Claude, som skriver afsnit §111 i `docs/database-current-state.md`.

## 6. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `PKR_RULLET_TILBAGE` | Intet er ændret | Stop, og vis linjerne |
| `SQLSTATE 55P03` | En lås kom ikke inden 2 sekunder. Intet er ændret | Vent lidt, og kør igen |
| `SQLSTATE 57014` | Et trin tog over 30 sekunder. Intet er ændret | Sørg for ro på maskinen, og kør igen. Sker det igen, så stop og vis linjerne |
| `PKR_FOER_TRIN3` | Trin 3 er ikke i prod | Kør trin 3 først |
| `PKR_FOER_BLOK_FINDES` | Funktionerne findes allerede | Kør `--efter` |
| `PKR_FOER_INDEKS_FINDES` | Indekset findes, men funktionerne gør ikke. Intet er ændret | Stop, og vis linjerne |
| `PKR_FOER_MD5` | Koordinatfunktionen er en anden, end ændringen er skrevet til. Intet er ændret | Stop, og vis linjerne |
| `PKR_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `PKR_GAEST_TOM` | En gæst får ingen numre, heller ikke før ændringen. Intet er ændret | Stop, og vis linjerne |
| `PKR_GAEST_FORSKEL` | En gæst ville få et andet koordinatsvar end før. Intet er ændret | Stop, og vis linjerne |
| `PKR_GAEST_UDSNIT` | Udsnittet havde intet at prøve. Intet er ændret | Stop, og vis linjerne |
| `PKR_GAEST_SKJULT`, `PKR_GAEST_LAEK`, `PKR_GAEST_KREDS_MANGLER` | De nye funktioner svarer ikke som ventet. Intet er ændret | Stop, og vis linjerne |
| `PERSON_KREDS_LED`, `PERSON_KREDS_STOR` | En kreds er større end funktionens loft. Intet er ændret | Stop, og vis linjerne |
| `VERIFY_FAILED` | Kontrollen af funktionerne fejlede | Ved `--jeg-mener-det` er intet ændret. Stop, og vis linjerne |
| `PKR_EFTER` | `--efter` er ikke grøn | Vis linjerne |
| `PKR_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = den nåede ikke frem; `PKR_FOER_BLOK_FINDES` = den nåede frem, kør `--efter` |
| `PKR_OK_MANGLER` | En kontrol skrev ikke sin linje | Kør `--efter`, og vis linjerne |
| `PKR_FOER` | Før-kontrollen er ikke grøn. Intet er ændret | Se koden på linjen ovenfor |
| `BEMÆRK PKR_INGEN_BACKUP` | Der er ingen backup fra `--backup` | Tag en, før du går videre |
| `PKR_BACKUP` | Der er ingen brugbar backup | Stop, og vis linjerne |
| `PKR_FORBINDELSE`, `PKR_IKKE_READ_ONLY` | Ingen brugbar forbindelse | Stop, og vis linjerne |
| `PKR_GP_ROLLER` | Din egen database mangler Supabases roller. Prod er ikke rørt | Vis linjerne |
| En anden `PKR_GP…`, `PKR_LAASE`, `PKR_BLOK_LANGSOM`, `PKR_IKKE_LOKAL` | Generalprøven fejlede. Prod er ikke rørt | Udrul ikke. Vis linjerne |
| `PKR_SHA`, `PKR_CHECKOUT`, `PKR_UDTRAEK`, `PKR_TESTFLAG` | Forkert mappe, commit eller miljø. Intet er kørt | Stop |

## 7. Fortryd

Denne kommando fjerner de to funktioner og indekset og beder PostgREST genindlæse. Det er sikkert: klienten, der bruger dem, falder tilbage til den
fulde model, når funktionen mangler. Der går ingen data tabt.
Indekset fjernes til sidst i transaktionen, for det spærrer kortvarigt også for læsning af de gemte slægtled: en side, der åbnes netop da,
venter, til tilbagerulningen er færdig, og kan i værste fald mangle slægtled og numre, til den hentes igen.

```sh
zsh tools/person-kreds-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```
