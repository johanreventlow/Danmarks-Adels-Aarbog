# Prod-runbook: blokken `redaktion-etape2` (embeder, #552)

Du lægger en ændring på databasen i prod. Bagefter kan Redaktionen tilføje, rette og fjerne embeder, og en rettelse af redaktionens
egen oplysning kan erstatte den gamle i stedet for at lægge en ny ved siden af.

**Det mærkes med det samme:** ingenting. Funktionerne bruges først, når den nye web er ude. Den web, der kører nu, virker uændret:
dens kald har de samme ti argumenter som før, og de er prøvet mod den nye database.

Ændringen rører kun funktioner. Ingen data ændres, og ingen tabeller låses.

Alle kommandoer køres i dit eget Terminal-vindue, stående i det checkout, som PR'en er godkendt fra. Kør én ad gangen, og læs svaret,
før du går videre. Scriptet viser kun tal, OK-linjer og koder. Står der `STOP`, så gå til afsnit 5.

```sh
cd /Users/johanreventlow/TypeScript/danmarksadelsaarbog/.claude/worktrees/redaktion-samlet-design
```

**Send aldrig filerne i `~/.private/redaktion-etape2/` til nogen eller ind i en chat.** Fejltekster fra databasen kan rumme oplysninger
om nulevende. Det, scriptet skriver på skærmen, må du gerne dele.

## 1. Før du begynder

- CI på PR'en er grøn, og du har sagt ja til netop det commit.
- Ingen andre ændrer databasen imens. Sig det til de andre sessioner.
- PR'en er ikke merget endnu. Databasen skal ændres først; ellers kalder web funktioner, der ikke findes.
- Der må ikke være kommet andre databaseændringer i prod, siden ændringen blev prøvet. De næste to kommandoer viser det for `main`. Den
  sidste skal svare med ingenting.

```sh
git fetch
```

```sh
git log --oneline 6207b77d..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

Skriver den noget, eller er en anden ændring kørt i prod uden at være merget, så stop: ændringen skal prøves igen oven på den nye database. Det er udviklingsarbejde og står i afsnit 7.

Prøv så scriptet uden forbindelse til noget. Det skal slutte med `OK toerloeb`, og `checkout` skal være det commit, du godkendte.

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh
```

**Tag en fuld backup af databasen, og læg den uden for repoet.** Ændringen rører ingen data, så det er en anbefaling, ikke et krav. Du tager den
selv, på den måde du plejer; dette script gør det ikke. Filen rummer oplysninger om nulevende: læg den aldrig i repoet, og send den ikke til nogen.

## 2. Før-måling

Kommandoen læser kun.

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh --foer
```

Den skal slutte med `OK foer_samlet`. Undervejs viser den:
- **To røde kontroller,** `redaktion-etape1` og `redaktion-etape2`, begge med »er rød, som den skal være før blokken«. Kontrollerne i
  checkoutet beskriver databasen, som den skal være bagefter. Er en af dem rød af en anden grund, stopper scriptet.
- **Fire grønne kontroller.**
- **Tal** for ændringssæt, embeder og ejerforhold. `embeder_redaktion` og de tre `saet_…` skal være 0, før ændringen er lagt på.

Hele `db-verify.sql` er også rød mod checkoutet indtil da. Den må ikke køres mod prod, fordi den skriver prøvedata. Scriptet kører derfor kun
de seks navngivne dele, der handler om de ændrede funktioner. Filens fælles rettighedskontrol af alle `red_*`-funktioner er ikke med; den
nævner også de tre nye signaturer og kører kun lokalt. At hele filen går fra rød til grøn, er prøvet på en lokal, opdigtet base.

## 3. Udrulning

Gem ikke noget i Redaktionen, mens du gør det.

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh --jeg-mener-det
```

Den skal slutte med `OK udrulning`. Det sker i denne rækkefølge:
1. Før-målingen fra afsnit 2 igen.
2. De fire funktioner, der bliver erstattet, gemmes med ejer og rettigheder i `~/.private/redaktion-etape2/`. Notér linjerne `OK backup` og
   `OK backup_sha256`. Det er ikke en backup af databasen; se afsnit 1.
3. Samlet, alt eller intet: kontrol, tælling, ændringen, tælling igen og alle seks kontroller. Tallene `foer_…` og `efter_…` skal være ens.
   Har et embede eller et ejerforhold skiftet mellem »bogens« og »redaktionens«, rulles alt tilbage.

Kontrollér til sidst. Kommandoen læser kun, og alle seks kontroller skal nu være grønne. Den måler også, hvor hurtig historikken er.

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh --efter
```

Den skal slutte med `OK efter`. Står der `BEMÆRK E2_LANGSOM`, er historikken over 1000 ms, samme grænse som i etape 1. Ændringen bliver stående, men
vis linjerne, og merge ikke, før det er afgjort.

## 4. Bagefter

1. Kør Supabases sikkerhedstjek (Dashboard → Advisors → Security), eller bed Claude om `get_advisors`. De eneste nye linjer må være
   `authenticated_security_definer_function_executable` for `red_tilfoej_embede` og `red_ret_embede`. `red_edit_oplysning` stod der i forvejen.
2. Lad Claude skrive udrulningen i `docs/database-current-state.md` og `docs/changelog.md` med commit, tallene og backuppens sha256.
3. Merge PR'en. Web går live ca. 3 minutter efter.
4. Brug ikke `tools/redaktion-etape1-ddl/koer-blok.zsh` mere, heller ikke dens `fortryd-ddl`. Den hører til databasen, som den var før.

## 5. Hvis noget går galt

Find koden her, oppefra. Står den der ikke, så stop, og vis linjerne.

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `FEJL SQLSTATE 55P03` | Nogen brugte databasen. Intet er ændret | Vent et minut, og kør samme kommando igen. Sker det tre gange, så spørg |
| `E2_FOER_BLOK_FINDES` | Ændringen ligger der allerede | Kør `--efter` |
| En anden `E2_FOER_…` | Prod står ikke, som ændringen forventer. Intet er ændret | Stop, og vis linjerne. Er en anden ændring kommet i prod, gælder afsnit 7 |
| `VERIFY_FAILED: …` | En kontrol er rød af en anden grund end ventet. Intet er ændret, undtagen hvis koden kom fra `--efter` | Stop, og vis linjerne |
| `E2_OPRINDELSE` | Nogen gemte imens, eller en post skiftede ejer. Intet er ændret | Sørg for, at ingen gemmer, og prøv én gang til. Kommer den igen, så stop |
| `E2_UDFALD_UKENDT` | Forbindelsen røg, så vi ved ikke, om ændringen nåede frem | Kør `--foer`: `OK foer` = den nåede ikke frem, kør igen. `E2_FOER_BLOK_FINDES` = den nåede frem, kør `--efter`. Ved en tilbagerulning er det omvendt |
| `E2_RULLET_TILBAGE` | Intet er ændret; linjen `FEJL` ovenover siger hvorfor | Stop, og vis linjerne |
| `E2_BACKUP` | De fire funktioner kunne ikke gemmes. Intet er ændret | Stop, og vis linjerne |
| `E2_SHA`, `E2_UDTRAEK`, `E2_CHECKOUT` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Kør `cd`-linjen igen. Hjælper det ikke, så stop |
| `E2_TESTFLAG`, `E2_IKKE_LOKAL` | Vinduet har en indstilling fra prøverne. Intet er kørt | Åbn et nyt vindue |
| `E2_FORBINDELSE` | Ingen forbindelse. Intet er kørt | Tjek netværket |
| `E2_EFTER`, `E2_OK_MANGLER` | Ændringen ligger der, men en kontrol svarede ikke, som den skulle | Kør `--efter` én gang til. Er den stadig rød, så vis linjerne. Merge ikke |

## 6. Tilbagerulning

**Er det web, der driller, så rul kun web tilbage** (forrige udgave i Vercel). Den gamle web virker med den nye database. Databasen skal kun
rulles tilbage, hvis funktionerne i sig selv gør skade.

Rækkefølgen er vigtig, for egne embeder kan kun fjernes, mens både den nye web og den nye database kører:

**Trin 1. Fjern egne embeder.** Kør `--efter`, og se på `ANTAL eftertal_embeder_redaktion`. Den skal være **0**. Er den ikke, så fjern i Redaktionen de
embeder, redaktionen selv har tilføjet, og kør `--efter` igen. Vil du beholde dem, så rul ikke databasen tilbage.

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh --efter
```

**Trin 2. Rul web tilbage** til forrige udgave i Vercel. Fra nu af må ingen gemme i Redaktionen, før trin 3 er færdigt.

**Trin 3. Rul databasen tilbage.** Først prøven uden forbindelse, så den rigtige.

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh fortryd-ddl
```

```sh
zsh tools/redaktion-etape2-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det
```

Den skal slutte med `OK fortryd-ddl`. Ingen data ændres. Kør derefter `--foer`: `foertal_embeder_bog` skal være det samme tal
som `efter_embeder_bog` i tilbagerulningens udskrift. Er det større, blev et embede gemt, netop mens der blev rullet tilbage, og den gamle database
tæller det som bogens. Læg så ændringen på igen.

### Hvad sker der med det, redaktøren har gemt i mellemtiden?

De gamle funktioner kender ikke de nye slags rettelser. Alle svarene er prøvet i opgraderingstesten.

| Gemt med den nye database | Efter tilbagerulningen |
|---|---|
| **Et embede, redaktionen selv har tilføjet** | **Tilbagerulningen stopper** med `REDAKTION_ETAPE2_FORTRYD_EMBEDER: <antal>`. Den gamle database ville tro, at embedet stod i bogen, og så kunne det aldrig fjernes. Fjern dem først (trin 1), eller lad ændringen blive |
| **Et rettet embede** (`red_ret_embede`) | Rettelsen gælder stadig og ses i historikken, men uden »Fortryd«-knap |
| **En erstattet oplysning** (`p_erstat_egen`) | Erstatningen gælder stadig. Historikken viser den som to linjer, en rettet og en slettet, uden »Fortryd«-knap |
| **Et eget embede, der er fjernet igen** | Det er stadig væk. Fortryd ikke fjernelsen: embedet kom tilbage som »bogens« og kunne ikke fjernes, før ændringen er lagt på igen |
| Alt fra før ændringen og redaktionens egne ejerforhold | Uændret, også »Fortryd« |

Intet af det sker i stilhed. Tilbagerulningen skriver antallet i `BEMÆRK E2_UDEN_FORTRYD` og `BEMÆRK E2_FJERNEDE_EMBEDER`, og `--efter` viser de
samme tal på forhånd: `saet_ret_embede`, `saet_erstat_egen` og `saet_fjernet_embede`. `embeder_redaktion` er antallet, der stopper den.

Hvorfor stopper den ikke også ved rettelser og erstatninger? Fordi intet går tabt. Databasens egen fortrydelse
(`red_fortryd_change_set`) er ikke ændret og sætter stadig rækkerne tilbage, når den kaldes; det er kun knappen, der mangler. Lægges
ændringen på igen, er knapperne og den samlede linje tilbage.

Filen kan kun køres gennem scriptet eller `psql`, ikke i Supabases SQL-editor.

## 7. For den, der vedligeholder scriptet

### Når en anden ændring er kommet i prod først

Trinnene er brugt to gange:

| Ændring, der kom først | `PROD_SQL` blev skiftet |
|---|---|
| PR #864, `import-maaling` (§112) | `6716a4cf` → `fe9be2c5` |
| PR #871, `slaegt-samlet-622` (§113) | `fe9be2c5` → `6207b77d` |


`PROD_SQL` er det commit, hvis SQL er i prod. Øvelsen gælder kun oven på det. Gør sådan, i denne rækkefølge:

1. Vent, til den anden PR er merget, og flet `origin/main` ind i grenen. Blokken `redaktion-etape2` og dens verify-enhed skal stadig stå
   sidst i `db-migrations.sql` og `db-verify.sql`.
2. Skift `PROD_SQL` til det nye commit fem steder: de første otte tegn i `foer.sql`, `gen-fortryd.sh`, `koer-blok.zsh` og `proev-lokalt.sh`, alle
   40 tegn i `tests/sql/test-redaktion-etape2-upgrade.sh`. Skift det også i `git log`-kommandoen i afsnit 1.
3. Har den anden ændring rørt en af de fire funktioner, så ret først blokken og `schema.sql`, derefter md5 i `foer.sql` og i verify-enhederne. Har den
   rørt en af de 21 andre i `foer.sql`, så ret kun md5 dér; den skal være den samme som i enheden `redaktion-etape1`.
4. Kør testen med et nyt præfiks. Den stopper ved trin 0, hvis `PROD_SQL` mangler en blok, som grenen har, ikke står ens alle steder, eller
   en SHA-256 i `koer-blok.zsh` ikke passer; den skriver den rigtige værdi. Ret værdien dér og i tabellen nedenfor, og kør igen.

```sh
bash tests/sql/test-redaktion-etape2-upgrade.sh <præfiks>
```

5. Ved trin 6 stopper den, fordi tilbagerulningsfilen nævner det gamle commit, og skriver kommandoen, der danner filen igen. Kør den, og ret
   filens SHA-256 (`shasum -a 256 <fil>`) de samme to steder. Kommandoen ser sådan ud:

```sh
bash tools/redaktion-etape2-ddl/gen-fortryd.sh <præfiks>_b <præfiks>_p docs/runbooks/2026-12-23-redaktion-etape2-ddl-fortryd.sql
```

6. Kør testen igen, og prøv scriptet på en ny base:

```sh
bash tools/redaktion-etape2-ddl/proev-lokalt.sh <nyt præfiks> <præfiks>_b <ny arbejdsmappe>
```

7. Kør den anden ændrings egen upgrade-test. Er den rød, fordi den sammenligner med hele grenen, så pensionér den i `tests/ikke-i-ci.txt`.
8. Alt i ét commit, og et nyt ja fra projektejeren til det commit.

### Kontroltal

| Fil | SHA-256 (står også i `koer-blok.zsh`) |
|---|---|
| blokken `redaktion-etape2` i `db-migrations.sql` | `bfd0fe123c0481b0935c0d4182441bb4b15bdddf1389eb494aca4f2b80ff79bb` |
| de seks verify-enheder i `db-verify.sql`, i filens rækkefølge | `0c8a04cd03a6912cb3f4f2744e0327492e50086c18e139ffc4f6615abb24ea89` |
| `tools/redaktion-etape2-ddl/foer.sql` | `a16bd794e09cf3934a4ea50adef92a1f72a2893e38d7fac4529e7d0a1d1ad922` |
| `tools/redaktion-etape2-ddl/maal.sql` | `c49321c9c4832eb34f8943bb99dae280bad27f83880bb313ab4d35473ceb39f3` |
| `tools/redaktion-etape1-ddl/maal.sql` (historikkens hastighed) | `b9be60905c8518152076c673321448e1ef4ff629f7b2b5a7a03800a8a38d0191` |
| `docs/runbooks/2026-12-23-redaktion-etape2-ddl-fortryd.sql` | `3bdd1a745ba6ded1859ec1330ee2c77652e488eeaa7e790df1d380de03819081` |

### Prøvet og ikke prøvet

- **Prøvet lokalt 24/12 oven på `6207b77d`** på opdigtede data (6.000 ændringssæt), i en base ejet af `postgres` uden superbruger: alle trin ovenfor, elleve
  afvigelser i før-målingen, Ctrl-C, en mistet forbindelse og en rød kontrol. Blokken tog 7-25 ms og hele transaktionen 0,2-1,5 s uden
  netværk (det høje tal på en travl maskine).
- **Historikkens hastighed:** langsomste median var 263 ms både før og efter blokken, målt på en rolig maskine oven på
  `fe9be2c5`; `slaegt-samlet-622` rører ikke historikken. På en travl maskine
  svinger tallene flere sekunder, også uden blokken; mål igen, før et højt tal tillægges blokken.
- **Prods standardrettigheder:** nye funktioner i `public`, som `postgres` opretter, får EXECUTE til `service_role` (målt i prod 21/12, etape 1). Blokken
  og tilbagerulningen lukker selv for den. Prøven er strengere og giver retten til alle tre klientroller; testen prøver også uden.
- **Ikke prøvet:** forbindelsen til prod, og om de fire kontroller uden for etape 1 og 2 er grønne mod prods egne data. Er en af dem rød,
  viser `--foer` det, før noget er ændret.
- **Fravalgt i forhold til etape 1:** `--backup` af hele databasen og `--generalproeve` på en kopi. Blokken ændrer ingen data, og en kopi af prod
  ville lægge oplysninger om nulevende på maskinen.
