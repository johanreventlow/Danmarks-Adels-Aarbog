# Ahlefeldt (DAA 1929) ind i databasen

Køreplan fra den sidste prøve til udgivelsen. Alt, der skriver i prod, køres af projektejeren i en rigtig terminal. Importen kræver ét samlet ja, og udgivelsen kræver sit eget.
Læserne ser intet nyt før trin 5. Baggrund: [planen](../superpowers/plans/2026-12-24-ahlefeldt-import.md) og [vejledningen til nye udgaver](../evidensbaseret-genimport/ny-udgave/README.md).

## Før vi begynder

- [ ] Bardenfleth er importeret i prod, kontrolleret og udgivet, og den session har givet besked.
- [ ] Ingen anden databaseændring er på vej. PR 976 venter, til Ahlefeldt er udgivet.
- [ ] Importværktøjerne på main ændres ikke mere. Skal noget rettes, sker det nu og før kopien; bagefter kræver det en ny prøve på cirka to timer.
- [ ] Arbejdsmappen har sine egne pakker (`npm ci`). Mangler de, bruger prøven hovedmappens, og de kan være en anden version.

## 1. Kopien (projektejeren)

Kopien skal laves **efter** Bardenfleths import, for prøven skal måles på den database, bogen kommer ind i. Der skal bruges to: én til facit og én til øvelsen.

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

```bash
zsh tools/ny-udgave/lav-kopi.zsh
```

Fra kopien, til importen er skrevet, må der ikke oprettes personer eller rettes navne og datoer i Redaktionen. Mulige dubletter findes ud fra personerne i databasen, så
nye navne kan give andre forslag end i prøven, og så stopper importen. Andet arbejde i Redaktionen er i orden, til importen begynder.

Den sidste kommando køres to gange. Hver gang skriver den kopiens navn, `nyudg_<tid>`.

## 2. Den sidste prøve

- [ ] Hastigheden måles på kopien, før bogen er importeret (`tools/maal-import-hastighed/maal.py`).
- [ ] Hele importen køres i kopien. Den tog knap to timer på en ældre kopi.
- [ ] Projektejeren godkender tre ting: listen over dem, der regnes for døde uden en sikker dødsdato, teksterne, der kunne nævne en, der kan leve, og tiden for hvert trin
  over fem minutter (`aftalt_tid`). Afviger listerne fra dem, der er vist, vises forskellen igen.
- [ ] Facit måles med `proeveimport.py … --facit`. Kopien udgives, og det prøves, hvad gæst og medlem kan se.
- [ ] Hastigheden måles igen. Tager et kald over 1,5 sekund, eller er tiden mere end fordoblet og over 0,1 sekund, ser projektejeren tallene før udgivelsen i prod.
- [ ] Facitfilen læses igennem af en uafhængig reviewer og lægges på main. Den rummer hverken navne eller antal nulevende.

## 3. Øvelsen på den anden kopi

Hele vejen med `bogstart.py lokal:<kopi>`: `klargoer`, `--foer`, `importer`, `udgiv`, `skjul`, `udgiv`, `skjul` og `fortryd`. Antal i alle tabeller skal være som før.

- Sæt `BOGSTART_PRIVAT_ROD` til en kort sti uden for repoet (højst cirka 30 tegn, kun læsbar for ejeren). Er stien for lang, stopper `kandidater` med `KAEDE_GATE_FEJL`.
- I prod må variablen ikke være sat.

## 4. Importen i prod (projektejeren)

Kør fra arbejdsmappen på det commit, facit er målt med. Kør i en rigtig terminal uden `| tee`, for programmet spørger undervejs.

Først kopieres kilder og svar til bogens private mappe, og der tages en frisk sikkerhedskopi. Navnet er den kopi, facit er målt på.

```bash
python3 tools/ny-udgave/bogstart.py prod klargoer --bog .claude/skills/daa-extract/references/udgaver/daa-1929-ahlefeldt.json --opsaetning work_1929_ahlefeldt/import/opsaetning.json --kopi <kopiens navn>
```

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

Før-kontrollen læser kun. Den skal være grøn, før de tre vagter åbnes lokalt (`PROD_SKRIVNING_TILLADT` i `bogstart.py` og de to i `run_import_chain.py`). Åbningen committes ikke.

```bash
python3 tools/ny-udgave/bogstart.py prod --foer --bog .claude/skills/daa-extract/references/udgaver/daa-1929-ahlefeldt.json
```

Derefter hele importen. Programmet spørger én gang og kører så de otte trin i træk. Hver skrivning kontrolleres mod prøven, og enhver afvigelse i importens egne tal, kode eller kilder stopper.

```bash
caffeinate -i python3 tools/ny-udgave/bogstart.py prod importer --bog .claude/skills/daa-extract/references/udgaver/daa-1929-ahlefeldt.json --jeg-mener-det
```

`caffeinate -i` holder Mac'en vågen imens; låget skal være åbent, strømmen sat til, og terminalvinduet må ikke lukkes. Standses importen, sker det med Ctrl-C. Trinnene kan også køres enkeltvis (`opret`, `kilder`, `laesning`, `placering`,
`kandidater`, `personer`, `aegtefaeller` og `familier`), og så spørger programmet før hver skrivning.

- Bliver importen afbrudt, køres den samme kommando igen. Programmet spørger igen og fortsætter, hvor det slap. Det, der er skrevet, skrives ikke to gange.
- Stopper et trin med en kode, så ret ikke noget i hånden. Koden siger, hvad der afveg fra prøven, og importen er stadig skjult.
- Gem ikke noget i Redaktionen, mens importen kører. Sikkerhedskopien gælder ikke længere, når der er kommet nye ændringer (`KOPI_NYE_DATA`).

## 5. Gennemsyn og udgivelse

- [ ] Gennemsyn i Redaktionen: tyve tilfældige poster holdes op mod bogen, og de tre største familier ses i træet.
- [ ] Ny sikkerhedskopi lige før udgivelsen. Den fra trin 4 tæller ikke længere, når der er kommet nye data.

```bash
python3 tools/ny-udgave/bogstart.py prod udgiv --bog .claude/skills/daa-extract/references/udgaver/daa-1929-ahlefeldt.json --jeg-mener-det
```

- [ ] Som gæst: slægten vises, søgning, stamtræ og slægtskab svarer hurtigt, og ingen, der kan leve, kan ses.
- [ ] Tæl vielser uden synlig dato (læser kun):

```bash
zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael
```

## Vejen tilbage

`skjul` tager bogen væk fra læserne med det samme. `fortryd` fjerner den helt og kan bruges i 14 dage. Begge køres som trinnene ovenfor.

- Den skjulte bog kan kun udgives igen, så længe databasens funktioner er dem, facit er målt med.
- Bagefter må ingen forbinde bogens personer med andre, før de 14 dage er gået, eller det er sikkert, at den ikke skal fortrydes.

## Bagefter

- [ ] Vagterne lukkes, og arbejdsmappen er ren.
- [ ] Ændringen skrives i `docs/database-historik.md` og `docs/database-current-state.md`.
- [ ] Sessionen med PR 976 får besked og importens commit.
- [ ] Egne prøvekopier slettes, når prods `klargoer` er kørt, og importen er kontrolleret.
- [ ] I Redaktionen: forbindelser mellem dubletter, ægtefæller uden læsbart navn og børn, hvor bogen kun nævner den ene forælder.
