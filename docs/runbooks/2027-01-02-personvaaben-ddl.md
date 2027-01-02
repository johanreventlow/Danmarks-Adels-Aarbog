# Våben på en person: udrulning i prod

Blokken `personvaaben` i `db-migrations.sql`. Databasen får ét nyt opslag, `public_personvaaben()`, som hjemmesiden og appen læser. Ingen data, tabel eller regel ændres, og ingen
tabel låses. Kræver projektejerens ja. Rækkefølgen er database først, merge bagefter: uden opslaget viser den nye hjemmeside ingen våben.

Læsere og Redaktionen kan arbejde som normalt.

## 1. Før du begynder

1. **Varsl alle sessioner, der arbejder med databasen, og vent på svar.** Der må ikke være en import eller en udgivelse i gang, **og der må heller ikke startes en,
   før PR'en er merget**: importens kontrol på `main` kender ikke det nye opslag endnu og kan stoppe.
2. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
3. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Forløb

Én kommando ad gangen fra mappens rod. Scriptet viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del aldrig filerne i `~/.private/personvaaben/`;** de kan
rumme oplysninger om nulevende.

1. Backup til generalprøven:

```sh
zsh tools/personvaaben-ddl/koer-blok.zsh --backup
```

2. Generalprøven: backuppen skriver kommandoen til sidst. Kør den linje. Den lægger ændringen på en lokal kopi, ruller tilbage og lægger på igen. Den skal slutte med
   `OK generalproeve`. Slet derefter kopien med den `dropdb`-kommando, scriptet skriver, også hvis prøven fejlede.

3. Frisk sikkerhedskopi:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

4. Før-kontrol; skal skrive `OK foer`. `BEMÆRK PV_NYE_DATA` og `BEMÆRK PV_INGEN_BACKUP` handler om dumpet til generalprøven. Du kan gå videre, når kopien fra trin 3 er
   taget, for ændringen rører ingen data:

```sh
zsh tools/personvaaben-ddl/koer-blok.zsh --foer
```

5. Selve ændringen; skal slutte med `OK udrulning`. Kontrollerne kører i samme transaktion; afbryd ikke:

```sh
zsh tools/personvaaben-ddl/koer-blok.zsh --jeg-mener-det
```

6. Efterkontrol; skal slutte med `OK efter`:

```sh
zsh tools/personvaaben-ddl/koer-blok.zsh --efter
```

## 3. Efter udrulningen

1. Merge PR'en **med det samme**, og sig til de andre sessioner, at der må importeres igen.
2. Kør Supabases `get_advisors` (Claude kan gøre det). Opslaget er med vilje SECURITY DEFINER og åbent for gæster; det svarer kun med personer og slægter, kalderen i forvejen kan se (`docs/decisions.md` 2027-01-02).
3. Skriv det næste afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og slet mappen `~/.private/personvaaben/`: dumpet rummer oplysninger om
   nulevende.

## 4. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `PV_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `PV_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; koden over linjen siger hvorfor | Stop, og vis linjerne |
| `PV_FOER_FINDES` | Ændringen er der allerede, helt eller delvist | Kør `--efter` |
| `PV_FOER_MANGLER` | Prod mangler noget, opslaget bruger | Stop, og vis linjerne |
| `PV_FOER_ROLLE` | En person er allerede koblet til et våben, som ville blive vist. Intet er ændret | Stop, og vis linjerne |
| `PV_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `VERIFY_FAILED` | Opslaget er ikke, som det skal være. Ved `--jeg-mener-det` er intet ændret | Stop, og vis linjerne. Kom den fra `--efter`, så rul tilbage |
| `PV_UDFALD_UKENDT` ved `--jeg-mener-det` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = databasen er som før; `PV_FOER_FINDES` = ændringen er der, kør `--efter` |
| `PV_UDFALD_UKENDT` ved `fortryd-ddl` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = opslaget er væk; `PV_FOER_FINDES` = kør tilbagerulningen igen |
| `PV_FORBINDELSE_TABT` | Forbindelsen røg under en læsning. Intet er ændret, og det siger intet om opslaget | Kør samme kommando igen |
| `SQLSTATE 55P03` eller `57014` | Et trin tog for lang tid. Intet er ændret | Vent lidt, og kør igen |
| `PV_SHA`, `PV_CHECKOUT`, `PV_UDTRAEK`, `PV_TESTFLAG` | Forkert mappe, commit eller miljø. Intet er kørt | Stop |
| En anden `PV_…` | Se teksten efter koden | Stop, og vis linjerne |

**Tilbagerulning** fjerner opslaget; våben, der er sat på personer, bliver stående, men vises ikke. Er PR'en merget, skal hjemmesiden rulles tilbage først; ellers vises ingen våben.
Den er kun til, hvis noget er gået galt, og står derfor ikke som en blok, der kan kopieres: scriptet med `fortryd-ddl --jeg-mener-det`.
