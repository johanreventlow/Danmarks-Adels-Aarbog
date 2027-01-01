# Skriveren til øvrige oplysninger (7b L2): udrulning i prod

**Kørt i prod 1. januar 2027** ([§141](../database-historik.md)), og importen af L2 samme dag (§142).

Blokken `tillaeg-l2` i `db-migrations.sql`. Bagefter kan et tillæg også skrive »nævnt«, dåb, begravelse og dekoration med bogens egne ord som datoens tekst.
**Ingen oplysninger om personer ændres af kørslen.** De kommer først med selve importen (afsnit 6), som kræver sit eget ja. Rækkefølgen er database først, merge bagefter.

Blokken ændrer ti funktioner, tilføjer en ny, udvider en regel og et view, og lægger fire regler ind.

**Hvad gæster mærker:** hjemmesiden virker hele tiden. I et kort øjeblik venter opslag af personfakta, fordi reglernes tabel er låst. Generalprøven stopper, hvis det tager over
1 sekund; på en lokal prøvebase var det under 0,02 sekund. Kan scriptet ikke få låsen med det samme, giver det op efter 0,3 sekund, lader gæsterne komme til og prøver igen, højst 10 gange.
Gem ikke i Redaktionen, og hav ingen import i gang imens.

## 1. Før du begynder

1. Varsl alle sessioner, der arbejder med databasen, og vent på svar.
2. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
3. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop, og se afsnit 2:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

## 2. Er en anden blok kommet i prod først?

Så skal denne blok bygges om på den, før noget køres:

1. Flet `main` ind i grenen. `tillaeg-l2` skal stadig stå sidst i `db-migrations.sql` og `db-verify.sql`.
2. Ret linjen `PROD_SQL=` i `tests/sql/test-tillaeg-l2-upgrade.sh` til det commit, hvis SQL nu er i prod.
3. Lad `byg.py` skrive resten: de gamle kroppe, summerne og SHA-linjerne.

```sh
python3 tools/tillaeg-l2-ddl/byg.py
```

4. Kør de to prøver, og vent på grøn CI:

```sh
PGHOST=/tmp bash tests/sql/test-tillaeg-l2-upgrade.sh <nyt præfiks>
```

```sh
PGHOST=/tmp bash tools/tillaeg-l2-ddl/proev-lokalt.sh <nyt præfiks> <ny mappe uden for git>
```

Har den anden blok ikke rørt de ti funktioner, reglen eller viewet, svarer `byg.py` »alt er ens«, og kun linjen med `PROD_SQL` er ændret.

## 3. Forløb

Én kommando ad gangen fra mappens rod. Scriptet viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del aldrig filerne i `~/.private/tillaeg-l2/`;** de kan
rumme oplysninger om nulevende.

1. Backup til generalprøven:

```sh
zsh tools/tillaeg-l2-ddl/koer-blok.zsh --backup
```

2. Generalprøven: backuppen skriver kommandoen til sidst. Kør den linje. Den skal slutte med `OK generalproeve`. Slet derefter kopien med den `dropdb`-kommando, scriptet skriver.

3. Frisk sikkerhedskopi:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

4. Før-kontrol; skal skrive `OK foer` og `OK backup_passer`:

```sh
zsh tools/tillaeg-l2-ddl/koer-blok.zsh --foer
```

5. Selve ændringen; skal slutte med `OK udrulning`:

```sh
zsh tools/tillaeg-l2-ddl/koer-blok.zsh --jeg-mener-det
```

6. Efterkontrol, med det samme; skal slutte med `OK efter`:

```sh
zsh tools/tillaeg-l2-ddl/koer-blok.zsh --efter
```

**Det ser du undervejs:** `ANTAL udrulning_forsoeg` er, hvor mange gange scriptet måtte prøve. `MAAL laas_til_commit` er tiden, gæster kan have ventet.
`ANTAL laas_AccessExclusiveLock_…` skal nævne præcis to: `interpretation_promotion_rule` og `interpretation_predicate_promotable`.
`ANTAL funktioner_service_role_maa_kalde` er 1 eller mere i prod og 0 på en testbase; begge dele er i orden.

**Det kan generalprøven ikke vise,** fordi den kører på en kopi uden besøgende: hvor længe scriptet må vente på låsen i prod, hvad nettet og forbindelsespuljen koster, om
funktionerne i prod har den rigtige ejer (det ser `--foer` efter), og at siden henter det nye skema. Prod har før holdt låse mange gange længere end en kopi; derfor afbryder
databasen selv hver sætning efter 1 sekund, og så er intet ændret.

## 4. Efter udrulningen

1. Merge PR'en.
2. Kør Supabases rådgiver (`get_advisors`); der må ikke være nye fund.
3. Skriv det næste afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md`.
4. Slet mappen `~/.private/tillaeg-l2/`: dumpet rummer oplysninger om nulevende.

## 5. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `L2_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `L2_SHA`, `L2_UDTRAEK` | En fil er ikke den godkendte. Intet er kørt | Stop, og vis linjerne |
| `L2_RULLET_TILBAGE` | Hele ændringen er rullet tilbage; koden over linjen siger hvorfor | Se koden |
| `SQLSTATE 55P03` eller `57014` | En lås eller et trin tog for lang tid. Intet er ændret | Se, om en backup kører, og vent på den. Bliver koden ved, så se efter en gammel `idle in transaction` i `pg_stat_activity`: en afsluttet backup kan efterlade sin forbindelse åben (§141). Den lukkes kun efter projektejerens ja |
| `VERIFY_FAILED` | En kontrol fandt noget uventet. Før COMMIT er intet ændret | Stop, og vis linjerne. Kommer den fra `--efter`, er blokken på plads |
| `L2_FOER_BLOK_FINDES` | Ændringen er der allerede. Intet er sket | Kør `--efter` |
| `L2_FOER_DELVIST` | Noget af blokken er der, men ikke det hele | Stop, og vis linjerne |
| `L2_FOER_KROP` | En funktion i prod er ikke den, blokken er bygget på | Stop: blokken skal bygges om (afsnit 2) |
| `L2_FOER_ADGANG` | Andre end ventet må kalde en af funktionerne | Stop, og vis linjerne |
| `L2_FOER_IMPORT` | En import er midt i en udgivelse eller er skjult | Vent, til den er afsluttet |
| `L2_LAASE`, `L2_GP_KATALOG`, `L2_GP_DATA`, `L2_GP_RUNDTUR` | Generalprøven så andet end ventet på kopien | Stop, og vis linjerne |
| `L2_LAAS_LANG`, `L2_SVARTID` | Kopien var for langsom | Sørg for ro på maskinen, og kør generalprøven igen. Bliver den ved, så stop |
| `L2_UDFALD_UKENDT` | Forbindelsen røg, så det vides ikke, om ændringen blev gemt | Kør `--foer`: `OK foer` = databasen er som før; `L2_FOER_BLOK_FINDES` = ændringen er der |
| `L2_STADIG_I_GANG` | Den forrige kørsel arbejder stadig i basen | Vent et par minutter, og kør `--foer` |
| `L2_AFBRUDT_EFTER`, `L2_OK_MANGLER` | Ændringen er gemt, men kørslen blev ikke færdig med at sige det | Kør `--efter`; kør ikke ændringen igen |
| `L2_EFTER`, `L2_MAAL`, `L2_MAAL_TOM` | Ændringen er gemt, men efterkontrollen er rød | Stop, og vis linjerne |
| Andre med `L2_GP_`, `L2_BACKUP`, `L2_FORBINDELSE`, `L2_CHECKOUT`, `L2_IKKE_LOKAL`, `L2_TESTFLAG` | Scriptet kom ikke i gang, eller kopien duer ikke. Prod er ikke ændret | Læs teksten efter koden, ret det, og kør igen |
| `L2_FORTRYD_BRUGT` | Reglerne er i brug; linjen siger af hvad. Intet er rullet tilbage | Nævner den `importer` eller `paastande`: fortryd importen først. Nævner den kun `bindinger`: stop (»Vejen tilbage« nedenfor) |
| `L2_FORTRYD_DRIFT` | En senere ændring bygger på blokken. Intet er rullet tilbage | Stop, og vis linjerne |

### Vejen tilbage

Tilbagerulningen giver de ti funktioner deres tidligere kroppe og fjerner den nye funktion, de fire regler og den nye form. Den kræver også en frisk sikkerhedskopi, og gæster
kan vente et øjeblik på samme måde. Den er kun til, hvis noget er gået galt, og står derfor ikke som en blok, der kan kopieres: scriptet med `fortryd-ddl --jeg-mener-det`.

**Er der skrevet data med reglerne,** nægter den med `L2_FORTRYD_BRUGT` og siger, hvad der er i vejen: `bindinger`, `importer` eller `paastande`. Scriptet låser, før det ser
efter, så ingen kan nå at skrive imens. Vejen er da:

1. Fortryd importen ([tillægskernen](2026-12-26-tillaegskerne-ddl.md), afsnit 7). Det kan kun ske, så længe importens frist er åben, og ingen har rettet i dens oplysninger.
2. Nævner en anden importprofil, fx L3's, også et af de fire prædikater (floruit, dåb, begravelse, dekoration), og er den begyndt, skal den fortrydes på samme måde.
3. Kør tilbagerulningen.

Er fristen lukket, kan blokken ikke rulles tilbage uden at miste data. Så er svaret en rettelse fremad: en ny blok.

**Står der kun `bindinger`** og hverken `importer` eller `paastande`, kommer de ikke fra en import, og der er ingen import at fortryde. En redaktør har selv knyttet en af bogens
læsninger til en oplysning, fx en dekoration. Den kobling kan ikke fortrydes eller slettes; databasen gemmer den altid, så man kan se, hvad der blev besluttet. Gør sådan:

1. Stop, og lad blokken ligge. Koblingen har ikke ændret oplysningen, og blokken skriver ikke noget af sig selv.
2. Sig det til projektejeren med linjen fra scriptet. Den viser kun antal.
3. Slå ikke databasens spærring fra, og slet ikke koblingen i hånden. Skal noget i blokken ændres, sker det fremad: en ny blok.

**En adgang gives ikke tilbage.** I prod må Supabases egen rolle `service_role` i dag kalde `red_ret_ocr_paastand`, fordi Supabases standard gav alle rettigheder, da funktionen blev
lavet. Blokken fjerner den adgang. Reglen i `db-rls.sql` er, at kun indloggede redaktører må, hjemmesiden, appen og gæster bruger ikke rollen, og adgangen var aldrig et valg.
At give den tilbage ville genåbne noget, ingen har bedt om. Det er den eneste rettighed, der er anderledes efter blok og tilbagerulning.

## 6. Importen af L2 bagefter

Kræver projektejerens særskilte ja. Der er endnu intet program til den; rækkefølgen er prøvet trin for trin på en kopi af prod 1/1-2027, undtagen fortryd og udgiv igen (trin 2), som
kun er prøvet med opdigtede data. Alt arbejde med arket sker i en privat mappe (`chmod 700`) uden for git, og prøves på en kopi, før det gøres i prod. Scripts uden sti ligger i
`.claude/skills/daa-extract/scripts/`. `<L2>` er den nye imports nøgle, `<grundbog>` nøglen på den import, der oprettede personerne.

**A. På en frisk kopi af prod, taget efter blokken:**

1. **Bind både L2 og L3, før L2 skrives.** L2 lægger oplysninger på de samme personer, og når de er skrevet, kan L3's plan ikke laves igen. Gør dette i hver sin mappe for
   `L2` og `L3`: `faktatillaeg.py udtraek --import-key <grundbog>`, læg det godkendte `udsnit.json` ind, `faktatillaeg.py plan`, og
   `faktatillaeg_binding.py --godkendt <det godkendte ark> --leverance L2` (eller `L3`). Stopper bindingen, er der rettet noget i prod, siden arket blev godkendt: lav et nyt ark.
2. **Øv hele forløbet på kopien, og brug en kopi af mapperne.** Kopiér begge mapper (`cp -Rp <mappe> <mappe>-oevelse`), og øv kun i kopierne. `faktatillaeg_binding.py --efter-import`
   skriver nemlig oven i `binding-L3.json` og kan kun gøre det én gang; er den brugt i øvelsen, stopper den rigtige fornyelse (trin 17). Øvelsen er:
   - trin 5-7 og hele C, D og E, som de står (sikkerhedskopierne i trin 13 hører kun til prod),
   - **fortryd** (»Skal L2 tages tilbage« nederst). Kør så `synlige.sql`: filen skal være ens med den fra før udgivelsen,
   - **udgiv igen:** `public.red_genaabn_import(<L2's id>)` som redaktør, hent forslag og tal igen, byg pakken af samme ark, og udgiv. Trin 14 og 15 skal give det samme som første gang.

   Først når alt er grønt dér, gøres det i prod med de rigtige mapper.

**B. Gør klar i prod:**

3. **Varsl alle sessioner**, der arbejder med databasen, og vent på svar. Ingen anden ændring i prod, før trin 19 er færdigt. Sig til redaktørerne: **gem ikke i Redaktionen imens.**
   En rettelse undervejs kan stoppe udgivelsen, og en rettelse bagefter kan lukke for fortrydelsen.
4. **Frisk sikkerhedskopi**, før noget skrives: `zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi`.
5. Gem, hvem gæster og medlemmer kan se nu: `tools/praesensliste-import/synlige.sql`.
6. Registrér, at grundbogens frist er lukket: `public.red_luk_import_vindue(<grundbogens id>)` som redaktør. Den skriver kun noget, hvis fristen allerede er udløbet. Svarer den
   `"lukket": false`, så stop: basen afviser et tillæg oven på en bog, der stadig kan fortrydes (`TILLAEG_GRUNDLAG_FRIST_AABEN`).
7. Opret profilen og importen: grundbogens profil med et tilføjet `tillaeg` (`grundlag` = `<grundbog>`, `bogtekst` = `ingen`, `praedikater` = titel, tilnavn, dekoration, floruit, dåb,
   begravelse og vielse), og så `public.red_create_import`.

**C. Ark og pakke:**

8. Hent forslagene med `tillaeg_forslag.sql`, læg `afgoerelser.json` ind, og lav arket: `faktatillaeg_ark.py --godkendt … --mappe …`. Alle datokort skal være besvaret.
9. **Gennemse datoerne linje for linje mod bogens ord, før pakken bygges.** Programmet kan se, at en dato ikke passer til ordene, men ikke, at den er læst forkert.
   - `datoer.json`: hver linje har bogens ord og de læste grænser. Passer år, dag og »før«, »efter« eller »omkring«? Er det datoen for netop den hændelse?
   - `datoer-sammenhaeng.json`: de datoer, som ikke står i ordene selv, fx »25. s.m.«. Slå hver af dem op i bogen; året står før i posten. `hvorfor` er grunden fra udsnittet.

   Er en linje forkert, så ret `udsnit.json` i det godkendte ark, få arket godkendt igen, og begynd forfra med trin 1. Ret aldrig i `ark.json`.
10. Hent tallene med `maal.sql`, og byg pakken: `build_import_manifest.py --tillaeg ark.json --forslag forslag.json --ud-mappe pakke`.
11. Opdatér databasens statistik: `tools/praesensliste-import/analyse.sql`.
12. Prøv hele pakken uden at gemme: `apply_reimport.R --tillaeg … --pakke-sha256 … --forventet-maal … --dry-run`. Se tid og antal.

**D. Udgiv:**

13. **Endnu en frisk sikkerhedskopi** lige før udgivelsen (samme kommando som i trin 4), så trin 6 og 7 er med i den. Giv så hver del af pakken sin tilladelse med
    `tools/7b-importstart/autoriser.R`, og kør kommandoen fra trin 12 med `--apply` i stedet for `--dry-run`. Pakken med tilladelser er en ny fil, så
    `--pakke-sha256` skal være dens sum. En tilladelse gælder i 10 minutter.
14. Kør `synlige.sql` igen med det samme. Filen skal være ens med den fra trin 5. **Er den ikke ens, så stop:** gå ikke videre, fortryd importen nu (»Skal L2 tages tilbage« nederst), kør `synlige.sql` en gang til,
    og sig det til projektejeren. Vent ikke på at finde årsagen først. Filerne må ikke deles eller lægges i et issue.
15. Sammenlign hver gemt oplysning med arket (ord, datogrænser og én kildehenvisning), og se et par af dem som gæst.

**E. Lige bagefter:**

16. Tag en frisk kopi af prod til fornyelsen; kopien fra trin 1 har ikke L2.
17. Forny L3's binding på den nye kopi, i den rigtige mappe for L3: `faktatillaeg_binding.py --leverance L3 --efter-import <L2>`. Gør det, før nogen retter i L2's oplysninger; en
    rettelse stopper fornyelsen.
18. Kør `analyse.sql` igen, så siden ikke bliver langsom af de nye rækker.
19. Se efter, at ingen vielse har mistet noget, og giv så besked om, at Redaktionen må bruges igen:

```sh
zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael
```

**Skal L2 tages tilbage:** det virker, så længe importens frist er åben, og ingen har rettet i dens oplysninger.

1. Hent forslagene igen med `tillaeg_forslag.sql` til en ny fil, og hent tallene igen med `maal.sql`. De gamle filer passer ikke længere.
2. Byg fortrydelsens pakke af samme ark i en ny mappe: `build_import_manifest.py --tillaeg ark.json --forslag <den nye fil> --ud-mappe pakke-fortryd --fortryd`.
3. Prøv den: `apply_reimport.R --tillaeg … --pakke-sha256 … --forventet-maal … --fortryd --dry-run`. Gem den sum, den skriver (`fortryd_preview_sha256`).
4. Giv tilladelserne med den sum, og kør samme kommando med `--apply` i stedet for `--dry-run` og den nye pakkes sum.
5. Importen skal nu stå som `fortrudt` i `red_tillaeg_status`.
