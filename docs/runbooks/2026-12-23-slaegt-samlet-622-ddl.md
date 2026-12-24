# Prod-runbook: hele slægten i to kald (#622 trin 4, del C)

Databasen får to nye funktioner, så »Er vi i familie?«, søgningen og stamtræet senere kan hente hele slægten i to kald i stedet for side for side.
**Intet ændrer sig for læserne nu:** hjemmesiden bruger først funktionerne, når den næste PR er lagt ud. Ingen tabel, politik eller eksisterende
funktion røres, og der gemmes ingen data.

Læsere og redaktion kan arbejde som normalt, men der må ikke være en import i gang.

Kommandoerne køres fra mappen med det godkendte commit, én ad gangen. Scriptet viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del
aldrig filerne i `~/.private/slaegt-samlet-622/`;** de kan rumme oplysninger om nulevende.

## 1. Før du begynder

1. **Varsl alle sessioner, der arbejder på maskinen eller med databasen, og vent på svar.** Kun én må ændre databasen ad gangen, og generalprøven
   kræver en rolig maskine.
2. **Personens kreds (§111) og import-maaling (§112) skal være i prod.** Ændringen er prøvet på prods SQL efter §112. Scriptet stopper selv med
   `SSA_FOER_KREDS`, hvis §111 mangler.
3. **`main` skal være uændret for databasen.** Denne kommando skal svare med ingenting. Skriver den noget, så stop.

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

4. **CI på PR'en er grøn,** og mappen står på det godkendte commit uden lokale ændringer.

## 2. Backup

```sh
zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh --backup
```

## 3. Generalprøve på din egen maskine

Kopiér kommandoen, som backuppen skriver til sidst. Den indlæser backuppen lokalt, lægger ændringen på, ruller den tilbage og lægger den på igen.
Hvert af de to kald måles som gæst på en ny forbindelse og må højst tage 1,5 sekunder. Slutningen skal være `OK generalproeve`.

```sh
zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh --generalproeve ~/.private/slaegt-samlet-622/daa-prod-<tid>-foer-slaegt-samlet-622.dump
```

**Slet kopien** med den `dropdb`-kommando, scriptet skriver som sidste linje. Gør det, før du går videre, også hvis generalprøven fejlede.

## 4. Udrulning

```sh
zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh --foer
```

Skal skrive `OK foer` og `OK backup_passer`. Står der `BEMÆRK SSA_NYE_DATA`, så tag en ny backup.

```sh
zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh --jeg-mener-det
```

Skal slutte med `OK udrulning`. Undervejs skal der stå `OK gaest`: alle lister i de to kald rummer præcis de rækker, som gæsten selv kan læse,
og nævner ingen skjult person. Går en kontrol galt, er intet ændret.

```sh
zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh --efter
```

Skal slutte med `OK efter`. Den måler også de to kald i prod. Er et af dem over 1,5 sekunder, så rul tilbage (afsnit 7); ingen side bruger dem endnu.
Tallet kan være lidt for pænt: Supabase genbruger forbindelser til databasen, så kaldet er ikke altid det allerførste.

## 5. Efter udrulningen

1. Kør Supabases `get_advisors` (Claude kan gøre det). Den skal ikke nævne de to nye funktioner.
2. Merge PR'en.
3. Send linjerne til Claude, som skriver det næste afsnit i `docs/database-historik.md` (og nye tal i `docs/database-current-state.md`).

## 6. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `SSA_RULLET_TILBAGE` | Intet er ændret | Stop, og vis linjerne |
| `SQLSTATE 55P03` | En lås kom ikke inden 2 sekunder. Intet er ændret | Vent lidt, og kør igen |
| `SQLSTATE 57014` | Et trin tog over 30 sekunder. Intet er ændret | I generalprøven: sørg for ro på maskinen, og kør igen. I prod: stop, og vis linjerne |
| `SSA_FOER_KREDS` | Personens kreds (§111) er ikke i prod | Kør den først |
| `SSA_FOER_BLOK_FINDES` | Funktionerne findes allerede | Kør `--efter` |
| `SSA_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `SSA_GAEST_TOM` | Der var intet at prøve. Intet er ændret | Stop, og vis linjerne |
| `SSA_GAEST_FORSKEL`, `SSA_GAEST_SKJULT` | De nye funktioner svarer ikke som ventet. Ved `--jeg-mener-det` er intet ændret | Stop, og vis linjerne. Kom den fra `--efter`, så rul tilbage (afsnit 7) |
| `SSA_KALD_LANGSOMT` | Et af de to kald tog over 1,5 sekunder | I generalprøven: sørg for ro på maskinen, og kør igen. Ved `--efter`: rul tilbage (afsnit 7) |
| `VERIFY_FAILED` | Kontrollen af funktionerne fejlede | Ved `--jeg-mener-det` er intet ændret. Stop, og vis linjerne |
| `SSA_EFTER` | `--efter` er ikke grøn | Vis linjerne |
| `SSA_UDFALD_UKENDT` ved `--jeg-mener-det` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = ændringen nåede ikke frem; `SSA_FOER_BLOK_FINDES` = den nåede frem, kør `--efter` |
| `SSA_UDFALD_UKENDT` ved `fortryd-ddl` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = funktionerne er væk, tilbagerulningen lykkedes; `SSA_FOER_BLOK_FINDES` = de er der endnu, kør tilbagerulningen igen |
| `SSA_OK_MANGLER` | En kontrol skrev ikke sin linje | Kør `--efter`, og vis linjerne |
| `SSA_FOER` | Før-kontrollen er ikke grøn. Intet er ændret | Se koden på linjen ovenfor |
| `BEMÆRK SSA_INGEN_BACKUP` | Der er ingen backup fra `--backup` | Tag en, før du går videre |
| `SSA_BACKUP` | Der er ingen brugbar backup | Stop, og vis linjerne |
| `SSA_FORBINDELSE`, `SSA_IKKE_READ_ONLY` | Ingen brugbar forbindelse | Stop, og vis linjerne |
| `SSA_GP_ROLLER` | Din egen database mangler Supabases roller. Prod er ikke rørt | Vis linjerne |
| En anden `SSA_GP…`, `SSA_LAASE`, `SSA_BLOK_LANGSOM`, `SSA_IKKE_LOKAL` | Generalprøven fejlede. Prod er ikke rørt | Udrul ikke. Vis linjerne |
| `SSA_SHA`, `SSA_CHECKOUT`, `SSA_UDTRAEK`, `SSA_TESTFLAG` | Forkert mappe, commit eller miljø. Intet er kørt | Stop |

## 7. Fortryd

Denne kommando fjerner de to funktioner og beder PostgREST genindlæse. Der går ingen data tabt. Den må gerne køres, mens en import er åben. Klienten, der kommer i næste PR, falder tilbage til at
hente side for side, når funktionerne mangler.

```sh
zsh tools/slaegt-samlet-622-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```
