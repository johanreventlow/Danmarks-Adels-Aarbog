# Navneformer: udrulning i prod

Blokken `navneformer` i `db-migrations.sql` og en genberegning af de viste navne. Står slægtsnavnet allerede i bogens navn, fx i klammer eller før »til (gods)«,
sættes det ikke på en gang til. Databasen kan bagefter også gemme andre skrivemåder af et slægtsnavn. Bogens ord ændres ikke. Kræver projektejerens ja.

**Læserne ser de rettede navne, så snart ændringen er kørt**, også før PR'en er merget. Rækkefølgen er database først, merge bagefter.

Læsere kan bruge siden som normalt. Gem ikke i Redaktionen, og hav ingen import i gang, mens ændringen kører.

## 1. Før du begynder

1. Varsl alle sessioner, der arbejder med databasen, og vent på svar. Kun én må ændre den ad gangen. PR #976 og #991 har også hver en blok: den, der kommer i prod senere,
   skal bygges om først.
2. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
3. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Forløb

Én kommando ad gangen fra mappens rod. Scriptet viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del aldrig filerne i `~/.private/navneformer/`;** de kan
rumme oplysninger om nulevende.

1. Tørløb: kontrol af filerne:

```sh
zsh tools/navneformer-ddl/koer-blok.zsh
```

2. Frisk sikkerhedskopi:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

3. Backup til generalprøven:

```sh
zsh tools/navneformer-ddl/koer-blok.zsh --backup
```

4. Generalprøven: backuppen skriver kommandoen til sidst. Kør den linje.

5. Før-kontrol:

```sh
zsh tools/navneformer-ddl/koer-blok.zsh --foer
```

6. Selve ændringen: skriv antallet fra generalprøven i stedet for `ANTAL`:

```sh
zsh tools/navneformer-ddl/koer-blok.zsh --jeg-mener-det ANTAL
```

7. Efterkontrol:

```sh
zsh tools/navneformer-ddl/koer-blok.zsh --efter
```

- **Generalprøven** skal slutte med `OK generalproeve` og antallet af navne, der bliver rettet. Det ventes at være mindst 14: så mange er der blandt de personer, gæster
  kan se. Åbn filen, den nævner, og se linjerne med `LISTE` igennem: nummer, navnet før og navnet efter. Efter skal være det samme navn uden gentagelsen, fx
  »Ole [Prøvefleth] Prøvefleth« og »Ole [Prøvefleth]«. Mister nogen et slægtsnavn, de burde have, så stop. Hold især øje
  med navne, hvor slægtsnavnet hører til en anden, fx »Karen [født Prøvefleth]« og »Karen gift med Ole Prøvefleth til Prøvegaard«. Slet derefter kopien med den `dropdb`-kommando, scriptet skriver.
- **`--foer`** skal skrive `OK foer` og `OK backup_passer`.
- **`--jeg-mener-det <antal>`** skal slutte med `OK udrulning`. Er antallet et andet i prod, er intet ændret.
- **`--efter`** skal slutte med `OK efter`.

## 3. Efter udrulningen

1. Se person 925 og 955 som gæst: slægtsnavnet står én gang.
2. Merge PR'en.
3. Skriv det næste afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og slet mappen `~/.private/navneformer/`, når udrulningen er
   bekræftet: både dumpet og listerne bærer navne.

De to personer med en anden skrivemåde (178 og 3616) rettes først, når skrivemåderne er oprettet i Redaktionen efter den næste PR.

## 4. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `NF_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `NF_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; koden over linjen siger hvorfor | Stop, og vis linjerne |
| `NF_GENBEREGN_ANTAL` | Der er et andet antal navne end i generalprøven. Intet er ændret | Tag en ny backup, og kør generalprøven igen |
| `NF_GENBEREGN_INDHOLD`, `NF_GENBEREGN_LOG`, `NF_SOEGEORD_TABT`, `VERIFY_FAILED` | En kontrol fandt noget uventet | Stop, og vis linjerne |
| `VERIFY_FAILED` ved `--efter`, efter `OK udrulning` | Nogen har nok gemt et navn, mens ændringen kørte | Vis linjerne; personen skal genberegnes |
| `NF_FORTRYD_KROP` | En funktion er ændret efter denne blok. Intet er rullet tilbage | Stop, og vis linjerne |
| `NF_FOER_BLOK_FINDES` | Ændringen er der allerede | Kør `--efter` |
| `NF_FOER_KROP` | En funktion i prod er ikke den, blokken er bygget på | Stop, og vis linjerne: blokken skal bygges om |
| `NF_FOER_DRIFT` | Et gemt navn var allerede forkert efter den gamle regel | Stop, og vis linjerne |
| `NF_FOER_IMPORT`, `NF_FOER_STIKPROEVE` | En import eller en stikprøve i identitetsafstemningen er åben | Vent, til den er afsluttet |
| `NF_FORM_LANGSOM` | En ny skrivemåde tog over 2 sekunder på kopien | Sørg for ro på maskinen, og kør generalprøven igen. Bliver den ved, så stop |
| `NF_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = databasen er som før; `NF_FOER_BLOK_FINDES` = ændringen er der |
| `SQLSTATE 55P03` eller `57014` | En lås eller et trin tog for lang tid. Intet er ændret | Vent lidt, og kør igen |

**Tilbagerulning** giver funktionerne deres gamle kroppe og personerne de gamle navne; skrivemåder, der er oprettet, bliver stående. Den er kun til, hvis noget er gået galt,
og står derfor ikke som en blok, der kan kopieres: scriptet med `fortryd-ddl --jeg-mener-det`.

De ældre tilbagerulninger af de samme funktioner (`redaktion-etape2`, `ugift-union` og `bogtekst-sletning`) må ikke køres, mens denne blok er på.
