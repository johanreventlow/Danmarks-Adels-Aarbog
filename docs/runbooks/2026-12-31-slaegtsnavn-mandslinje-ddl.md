# Slægtsnavne, der følger mandslinjen: udrulning i prod

Blokken `slaegtsnavn-mandslinje` i `db-migrations.sql`. Bagefter kan et slægtsnavn, fx »Prøvefleth-Holm«, stå på en person og gå til efterkommerne i mandslinjen.
**Ingen viste navne ændres af kørslen**; det sker først, når redaktøren opretter et navn. Kræver projektejerens ja. Rækkefølgen er database først, merge bagefter.

Læsere kan bruge siden som normalt. Gem ikke i Redaktionen, og hav ingen import i gang, mens ændringen kører.

## 1. Før du begynder

1. Varsl alle sessioner, der arbejder med databasen, og vent på svar. Kommer en anden blok i prod først, skal denne bygges om.
2. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
3. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Forløb

Én kommando ad gangen fra mappens rod. Scriptet viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del aldrig filerne i
`~/.private/slaegtsnavn-mandslinje/`;** de kan rumme oplysninger om nulevende.

1. Backup til generalprøven:

```sh
zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --backup
```

2. Generalprøven: backuppen skriver kommandoen til sidst. Kør den linje. Den skal slutte med `OK generalproeve`. Slet derefter kopien med den `dropdb`-kommando,
   scriptet skriver.

3. Frisk sikkerhedskopi:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

4. Før-kontrol; skal skrive `OK foer` og `OK backup_passer`:

```sh
zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --foer
```

5. Selve ændringen; skal slutte med `OK udrulning`:

```sh
zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --jeg-mener-det
```

6. Efterkontrol; skal slutte med `OK efter`:

```sh
zsh tools/slaegtsnavn-mandslinje-ddl/koer-blok.zsh --efter
```

## 3. Efter udrulningen

1. Merge PR'en.
2. Skriv det næste afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og slet mappen `~/.private/slaegtsnavn-mandslinje/`: dumpet rummer
   oplysninger om nulevende.

Ahlefeldts navne oprettes først, når importen ikke længere skal kunne fortrydes (efter 13/1), eller når projektejeren siger til.

## 4. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `NM_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `NM_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; koden over linjen siger hvorfor | Stop, og vis linjerne |
| `NF_SOEGEORD_TABT`, `VERIFY_FAILED` | En kontrol fandt noget uventet | Stop, og vis linjerne |
| `NM_FOER_BLOK_FINDES` | Ændringen er der allerede | Kør `--efter` |
| `NM_FOER_KROP` | En funktion i prod er ikke den, blokken er bygget på | Stop, og vis linjerne: blokken skal bygges om |
| `NM_FOER_DRIFT` | Et gemt navn var allerede forkert efter den nuværende regel | Stop, og vis linjerne |
| `NM_FOER_IMPORT` | En import er åben | Vent, til den er afsluttet |
| `NM_NAVN_LANGSOM` | Et nyt navn tog over 4 sekunder på kopien | Sørg for ro på maskinen, og kør generalprøven igen. Bliver den ved, så stop |
| `NM_FORTRYD_KROP` | En funktion er ændret efter denne blok. Intet er rullet tilbage | Stop, og vis linjerne |
| `NM_FORTRYD_NAVNE` | Der er oprettet slægtsnavne på personer. Intet er rullet tilbage | Slet dem i Redaktionen først |
| `NM_UDFALD_UKENDT` | Forbindelsen røg undervejs | Kør `--foer`: `OK foer` = databasen er som før; `NM_FOER_BLOK_FINDES` = ændringen er der |
| `SQLSTATE 55P03` eller `57014` | En lås eller et trin tog for lang tid. Intet er ændret | Vent lidt, og kør igen |

**Tilbagerulning** fjerner det nye og giver de tre ændrede funktioner deres gamle kroppe. Læserne kan vente et øjeblik imens, højst to sekunder. Den er kun til, hvis noget er gået galt, og står derfor ikke som en blok, der kan
kopieres: scriptet med `fortryd-ddl --jeg-mener-det`. Tilbagerulningen af `navneformer` må ikke køres, mens denne blok er på. Er `tillaeg-nye-personer` (#883) lagt på, så rul den
tilbage først ([dens vejledning](2026-12-26-tillaegskerne-ddl.md#8-blokken-tillaeg-nye-personer)): den bruger en af funktionerne herfra, og scriptet nægter ikke af sig selv.
