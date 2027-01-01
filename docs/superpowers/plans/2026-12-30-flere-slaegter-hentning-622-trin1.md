# Udsnit af registret, trin 1: databasen (#622 punkt 1b)

> **For den, der udfører planen:** brug superpowers:subagent-driven-development, opgave for opgave. Trinene er afkrydsningsfelter.

> **Status 31/12: opgave 1 er udført, og porten er nået** (se »Resultat af måleporten«). Projektejeren valgte ét tjek. **Opgave 2-8 er udført.** Opgave 9 venter på projektejerens ja.

**Mål:** Fire opslag, som giver en gæst én slægt, to personers aner, navnelisten eller besiddelsernes slægter uden at hente hele registret.

**Opbygning:** Anekreds, navneliste og alle fakta og kilder læses `SECURITY INVOKER` under tabellernes egne regler. Slægtsudsnittets grundlag (udvælgelse, personer, familierækker, dobbelte poster og
slægtled) og besiddelsernes slægter er `SECURITY DEFINER`, fordi de læser lukkede tabeller og kun skal prøve hver person én gang. Alt ligger i én navngiven blok, `udsnit-622`, sidst i `db-migrations.sql`, ordret som i `schema.sql`.

**Teknik:** PostgreSQL 17 (plpgsql), bash og python3 til tests, vitest til paritet med appens kode.

**Design:** [flere slægter, hentning](../specs/2026-12-30-flere-slaegter-hentning-622-design.md). Klienterne bruger ikke opslagene endnu; det er trin 2 og frem.

## Regler for alle opgaver

- Ingen ny tabel, kolonne, politik eller indeks. Ingen eksisterende funktion ændres.
- Alle funktioner: `STABLE`, `SET search_path=pg_catalog`, `plan_cache_mode=force_generic_plan`, svar med `version` 1. Tomme lister er `[]`, aldrig `null`.
- Adgang: `REVOKE ALL … FROM PUBLIC,anon,authenticated,service_role`, derefter `GRANT EXECUTE … TO anon,authenticated`.
- Synlighed i en `SECURITY DEFINER`-krop: `v_red OR public.entitet_offentlig('person', id)`, prøvet **før** der gås videre gennem personen. Slægter: `v_red OR status IN ('active','historical')`.
- Ugyldigt input giver `22023`. Et svar afkortes aldrig. En ukendt og en skjult person eller slægt giver samme svar: `NULL`.
- Roller sammenlignes med små bogstaver. Forældre er `partner`-rækkerne i den familie, hvor personen er `barn`, som i `byggFamilier`.
- `samme_som` tæller kun med en afklaret konklusion, i begge retninger, til gruppen er udtømt.
- Testdata er opdigtede. Prøvekopien bruges kun til antal og tider, og prototyper rulles tilbage.
- Prod røres ikke i denne plan. Hver opgave er én commit. Ingen push af en halv PR.

## Aftalen: navne og svar

| Funktion | Svar |
|---|---|
| `public_slaegt_udsnit_grundlag(p_slaegt_id bigint, p_person_id bigint) returns jsonb` (DEFINER) | `ider`, `kant`, `slaegter`, `koordinater`, `slaegter_uden_linje`, `personer`, `familiemedlemmer`, `samme_som`, `postmarkeringer` |
| `public_slaegt_udsnit(p_slaegt_id bigint DEFAULT NULL, p_person_id bigint DEFAULT NULL) returns jsonb` | grundlaget uden `ider`, og rækkefelterne nedenfor |
| `public_ane_kreds(p_person_ids bigint[]) returns jsonb` | rækkefelterne, `koordinater`, `slaegter_uden_linje` |
| `public_navneliste(p_del integer) returns jsonb` | del 0: `del`, `dele`, `samme_som`, `kontrolraekker`; del 1 og frem: `del`, `personer` (med `er_barn`), `koordinater`, `slaegter_uden_linje` |
| `public_besiddelse_slaegter() returns jsonb` (DEFINER) | `besiddelser`: `[{estate_id, slaegter: [id]}]` efter `estate_id` |

**Rækkefelterne** har samme kolonner og orden som `public_slaegt_personer` og `public_slaegt_familier`, begrænset til udsnittet: `personer`, `familiemedlemmer`, `ugifte_familier`, `samme_som`,
`postmarkeringer`, `skilsmisser`, `foedenavne`, `adelsnavne`, `foraeldre_ukendt`. En familierække er med, når personen er med. `adelsnavne` gælder alle linjer.

- **`kant`**: id'er i udsnittet, der ikke er i kernen. Kun de kan mangle ægtefæller, børn eller søskende. Deraf bygger trin 2 `ikkeHeltHentet`.
- **`slaegter`**: de slægter, personen vises under. Kun udfyldt ved opslag på en person; ellers `[p_slaegt_id]`.
- **`koordinater`**: kolonner og orden som `public_person_koordinater_for`, uden dubletter og med stifteren for hver linje i hver bog, også når han ikke er i udsnittet. Navnelistens dele har kun stifterne for delens egne linjer.
- **`kontrolraekker`**: `family_id, person_id, rolle` for (a) familier, hvor en post i en gruppe er barn: forældrene og gruppens poster; (b) familier, hvor mindst to partnere er i grupper: alle familiens partnere.
- **`dele`**: antallet af persondele, `1 + (højeste id, kalderen kan se) / 4000`. Del *n* fra 1 dækker id `(n-1)*4000` til `(n-1)*4000+3999`. Del 0 er hovedet og har ingen personer.

**Kerne, kant og aner** i `public_slaegt_udsnit_grundlag`:

**En post »har slægt«,** når posten selv enten har en slægtledskoordinat med linjekode i en slægt, kalderen kan se, eller står i »medlemmer uden linje«. Det er appens regel (`personensSlaegter`).
Medlemskabstabellen alene duer ikke: 505 medlemskaber på kopien hører til poster, som appen ikke regner til nogen slægt, og dér ville databasen standse for tidligt.

1. Kernen begynder med alle poster, der har den valgte slægt efter reglen ovenfor eller efter `person_slaegt_membership`, og med alle poster for de samme personer.
2. **En person er alle sine poster.** Findes én post, kommer personens øvrige med i samme led, og de havner altid samlet i enten kerne eller kant. Der gås videre fra **hver** post, som ikke selv har slægt,
   til alle i postens familier. En post med slægt er med i kernen, men der gås ikke videre fra den.
3. Ét led mere omkring kernen og derefter alle aner til alle i kerne og kant. Alle, der kommer til her, er `kant`.

**`slaegter` og besiddelsernes slægter har deres egen, strengere regel**, `visesUnder` på personniveau: har én af personens poster slægt, er svaret personens egne slægter, og der gås ikke videre. Ellers
følges ægtefæller, forældre og børn (rollen `barn`), men ikke søskende direkte, som i `naermeste`, og der standses ved hver person, hvor én af posterne har slægt. Kernens gavmilde vandring må ikke bruges til det: den kan finde en slægt for meget. Er der præcis én slægt, vises den slægts
udsnit. Ellers begynder kernen med personen.

Lofter: grundlaget 8.000 poster (`UDSNIT_STOR`), 100 led i alt for kerne og aner tilsammen (`UDSNIT_LED`; Reventlow bruger ca. 20); anekredsen 600 poster (`ANE_KREDS_STOR`), 60 led (`ANE_KREDS_LED`). De 600 er loftet i
`public_person_koordinater_for`, som anekredsen genbruger; den største målte kreds for et par er 172. Forkerte parametre: `UDSNIT_INPUT`, `ANE_KREDS_INPUT`, `NAVNELISTE_INPUT`.

## Det skal prøves særskilt

Fem tilfælde, der let overses. Hver har en test i den nævnte opgave.

1. Tabellen med gemte slægtled venter på at blive bygget om, fx midt i en import: samme svar, beregnet højst én gang pr. kald (opgave 3).
2. En gæst spørger om en slægt, der er importeret, men ikke udgivet: `NULL`, også når nogle af dens personer er synlige (opgave 3).
3. To spurgte personer, hvor den ene er skjult: hele svaret er `NULL`, aldrig den synlige alene (opgave 4).
4. Et id-spænd uden synlige personer: tomme lister, ikke fejl, og klienten kan fortsætte (opgave 5).
5. Et gods, hvis eneste ejer er skjult: godset har `slaegter: []`, og svaret røber ikke ejeren (opgave 6).

---

### Opgave 1: Måleporten (afgør, om resten bygges)

**Filer:** `tools/udsnit-622/kontrol.py` (facit og måling) i transaktioner, der ender med `ROLLBACK`. Prototypen og `maal.sql` udgik med opgave 3. Kør mod en lokal kopi over unix-socket.

- [x] Skriv prototypen af `public_slaegt_udsnit_grundlag` og `public_slaegt_udsnit` med **alle** felter fra aftalen. Slægtled læses direkte fra `private.person_kilde_koordinat` for de id'er, funktionen
      allerede har prøvet. Genbrug af `public_person_koordinater_for` er fravalgt: 71 ms for 1.321 poster i bidder à 600, målt 30/12, mod 62 ms for hele registret.
- [x] Mål som gæst med prods indstillinger (`jit=off`, `random_page_cost=1.1`, `work_mem='2184kB'`, `max_parallel_workers_per_gather=0`): bedste af fem og første kald i en ny session, for hver slægt,
      og i samme kørsel de tre nuværende kald.
- [x] Mål de nuværende kald og udsnittene **skiftevis i samme kørsel**, ni runder. Tal fra forskellige kørsler må ikke sammenlignes; maskinens belastning flytter dem til det dobbelte.
- [x] **Porten:** for både Ahlefeldt og Reventlow højst 60 % af de tre nuværende kald tilsammen (30/12: 185 ms, altså ca. 110). Skøn med én prøve: 26-30 ms udvælgelse, ca. 10 ms rækker og ca. 35 ms
      evidens, plus slægtled og dobbelte poster, som ikke er målt for sig.
- [x] Fakta, konklusioner og kilder må **ikke** flyttes til grundlaget; dér er tabellernes regler det sidste værn.
- [x] **Stop her i alle tilfælde**, og læg tallene frem for projektejeren. Under 60 %: fortsæt med opgave 2. Over: vælg mellem at fortsætte for størrelsens og de små slægters skyld eller at tage
      designet op igen.
- [x] Mål den pakkede størrelse af svarene. Skriv alle tal i PR'en. Commit: `test(db): mål udsnit af registret på en lokal kopi (#622)`

### Resultat af måleporten (31/12, lokal kopi, ét tjek)

Porten er **nået**: 33 % for Reventlow og 29 % for Ahlefeldt mod kravet på højst 60 %. Målt som gæst, skiftevis i samme kørsel, bedste af ni; alle felter er med.

| Kald | Tid | Af i dag | Første kald på ny forbindelse | Pakket |
|---|---|---|---|---|
| I dag, tre kald | 195 ms | 100 % | 210-236 ms | 146 kB |
| Reventlow (1.763 poster) | 65 ms | 33 % | 79-86 ms | 76 kB |
| Ahlefeldt (2.073) | 56 ms | 29 % | 70-208 ms | 65 kB |
| Revenfeld (764) | 33 ms | 17 % | 44-45 ms | 38 kB |
| Bardenfleth (767) | 32 ms | 16 % | 44-48 ms | 37 kB |
| Walstorp (77) | 3 ms | 2 % | 10-11 ms | 3 kB |
| Muggele (18) | 2 ms | 1 % | 8-9 ms | 1 kB |

- **Indholdet er kontrolleret** af `tools/udsnit-622/kontrol.py`: alle 12 felter er lig et uafhængigt facit regnet af dagens kald for alle seks slægter, og kernen mangler ingen, som appens regel finder.
  Det samme gælder, efter at 234 personer er gjort levende i samme transaktion (341 skjulte i alt): ingen af dem står i noget udsnit.
- **Kernen er større end nødvendigt for Revenfeld og Bardenfleth** (539 mod 50 og 634 mod 153 efter appens regel). Vandringen går videre fra en post uden slægt, også når personens anden post har en, og når
  derfor ind i Reventlow. Det er den sikre retning. Standser den i stedet ved personen, bliver udsnittene små, men for små, hvis `validateGroups` afviser gruppen. Afgøres i opgave 3.
- **Ikke med i prototypen:** opslag på en person, loftet på antal poster og vejen, når de gemte slægtled er forældede.

### Opgave 2: Testdata og facit

**Filer:** opret `tests/sql/fixtures/udsnit-622-data.sql`, `tests/sql/udsnit_622_facit.py`, `tests/sql/test-udsnit-622.sh <præfiks>`.

Byg efter `tests/sql/test-person-kreds-622.sh`: to baser, gæst, medlem og redaktør, baserne slettes til sidst, og scriptet nægter at køre, hvis en af dem findes. Facit regnes i python af tabellernes rækker
(`pk.fuld()`), hentet som samme kalder, og medlemskaber hentet som ejer. Det må ikke kalde de nye funktioner.

- [x] Testdata oven på `person-kreds-622-data.sql`, id'er fra 920000, tre slægter A og B (udgivet) og C (ikke udgivet):

| Tilfælde | Skal vise |
|---|---|
| A-medlem gift med person uden slægt, hvis far er B-medlem | faderen er i A's kerne, hans øvrige børn kun i kanten, hans aner er med |
| `samme_som` mellem en A-post og en B-post | personen er i begge udsnit med begge poster |
| Person med medlemskab i A og B | begge udsnit; `slaegter` har to; træet begynder hos personen |
| Person uden slægt og uden vej til en | `slaegter` er `[]`, og udsnittet er familien |
| Skjult (levende) person mellem to synlige | der gås ikke gennem ham, og hans id står ingen steder |
| Synlig person, hvis eneste slægt er C | for gæst: uden slægt, vandringen går videre. For redaktør: standser |
| Gruppe med to poster, den ene uden slægt | vandringen går videre fra posten uden; `slaegter` gør ikke |
| Person uden slægt med to poster, hvor vejen videre kun går gennem den anden | begge poster og familien bag er i kernen |
| Medlemskab i en linje, men ingen koordinat | posten »har ikke slægt«; vandringen går videre |
| Koordinat med linjekode, men intet medlemskab | posten »har slægt« og er i kernen |
| Familie med tre partnere, to af dem i grupper | alle tre i `kontrolraekker` |
| Gruppe, der skal afvises, fordi forældrene er forskellige, og hvor kun en `samme_som` tre led oppe afgør det | samme dom i udsnit og helt register |
| Ring i forældrene | funktionen standser |
| Gods ejet af en B-person, ét ejet af en ægtefælle uden slægt, ét kun af en skjult, ét uden ejer | B, ægtefællens slægt, `[]`, `[]` |

- [x] Prøv, at facittet selv er følsomt: fjern én regel ad gangen i python, og se en forskel. Kør testen: rød med »funktionen findes ikke«.
- [x] Commit: `test(db): testdata og facit til udsnit af registret (#622)`

**Udført 31/12.** Facittet er prøvet mod svar skrevet i hånden og ved at slå 22 regler fra én ad gangen; hver giver et andet svar. Testen er rød med `UDSNIT_MANGLER`, til opgave 3-6 er bygget, og står
derfor i `tests/ikke-i-ci.txt`. Opgave 8 flytter den til CI. `pk.fuld()` ligger nu i `tests/sql/fixtures/pk-fuld.sql`, fælles med `test-person-kreds-622.sh`. `--skriv` kommer med opgave 7, som bruger filen.

### Opgave 3: Slægtsudsnittet

**Filer:** `schema.sql` lige efter `GRANT` for `public_slaegt_familier`; testen fra opgave 2. **Giver:** `public_slaegt_udsnit_grundlag` og `public_slaegt_udsnit` som i aftalen.

- [x] Tilføj påstandene, og se dem fejle: for hver slægt og hver person i testdata er alle felter lig facit, i samme orden, for de tre roller. Mængden `ider` må i facit være regnet af rækkerne og skal være
      **lig**, ikke blot rumme.
- [x] Parametre: begge sat, ingen sat → `22023 UDSNIT_INPUT`. Ukendt og skjult person, ukendt slægt og C som gæst → `NULL`; C som redaktør → svar.
- [x] Samme svar, mens `private.koordinat_foraeldet` har en række, og `person_kilde_koordinat_beregn` kaldes højst én gang.
- [x] Lofterne: 8.000 poster går, 8.001 giver `UDSNIT_STOR`; kædelængden tilsvarende.
- [x] Skriv funktionerne. Den tredobbelte evidensløkke følger `public_slaegt_familier`, med id-lister som i `public_person_kreds`.
- [x] Som gæst og medlem er `personer`, `familiemedlemmer`, `samme_som` og `postmarkeringer` lig tabellernes rækker for de samme id'er, læst med kalderens egne rettigheder. Prøven gentages, efter at en
      person i kernen, en i kanten og en ane er gjort levende i samme transaktion.
- [x] Mutationer i hånden, noteret i PR'en: fjern synlighedsprøven i vandringen, i anerne og i `samme_som`; fjern anerne; fjern ét `ORDER BY`. Hver skal gøre testen rød.
- [x] Commit: `feat(db): én slægts personer og familier i ét opslag (#622)`

**Udført 31/12.** Lig facit felt for felt for hver slægt og person i begge testbaser, i tre roller og fire tilstande (som de er, mens slægtleddene venter på ombygning, med personer gjort levende, uden indeks).
- Hjælperen `private.udsnit_poster` er den ene fælles prøve: alt, der læses uden tabellernes regler, er gået igennem den. Verify-enheden i opgave 8 skal også dække den.
- **Mutationer, 29 brud ét ad gangen, 28 røde:** synlighedsprøverne for personer, slægter og stiftere, begge ender af `samme_som` og af postmarkeringer, personfiltrene, uafklaret `samme_som`, anerne, valget
  mellem skemaindgange, to `ORDER BY` og lofterne. Det 29., ledloftet i søgningen efter personens slægt, kan ikke ses: kernen går derefter samme vej og standser selv.
- **Uafhængigt review (Opus): GO med rettelser**, ingen skjulte oplysninger i svaret. Tre fund rettet og dækket af testen: ledloftet talte skjulte personer med og kunne røbe dem; en `samme_som` fra en synlig til en
  ikke udgivet post var ikke dækket; og stod en linjekode i to skemaer over samme bog, valgte databasen en anden slægt end klienten. Rettelserne er ikke gennemgået igen; det sker i opgave 9.
- **Til `docs/decisions.md` i opgave 8:** kernen kan antyde, at en synlig person er medlem af slægten uden at have en koordinat (505 medlemskaber på kopien).
- **Fundet undervejs:** en stifter uden for udsnittet fik rækker fra sine øvrige kilder med, og en familie på 8.000 tog 22 sekunder, fordi hver person slog alle de andre op (nu 0,4). Begge har en test.
- **Målt på kopien** (`tools/udsnit-622/kontrol.py`, som nu tager funktionerne fra `schema.sql`): Reventlow 64 ms og Ahlefeldt 53 ms mod 197 i dag, altså 32 og 27 %. Første kald 69-89 ms, ét på 233.
- **Kernen for Revenfeld og Bardenfleth** forbliver gavmild: den sikre retning, og kaldet tager 32 ms.
- **Til opgave 7:** en post med en linje i en slægt, der ikke er udgivet, har for gæsten ingen slægt her. Appen læser linjerne uden at se på slægtens status, så `visesUnder` kan svare anderledes. Afgør dér, om
  det er appen, der skal rettes. Der er ingen upublicerede slægter på kopien i dag.

### Opgave 4: Anekredsen

**Giver:** `public_ane_kreds(bigint[])`.

- [x] Påstande: for alle par blandt 40 personer i testdata er svaret lig facit. Kredsen er: de spurgte, deres poster, deres ægtefæller og disses poster, og alle aner til dem alle.
- [x] Input: `NULL`, `{}`, tre id'er eller `NULL` i listen → `ANE_KREDS_INPUT`. Samme id to gange = én person. Én skjult af to → `NULL`.
- [x] Lofter: 600 poster går, 601 giver `ANE_KREDS_STOR`; 60 led går, 61 giver `ANE_KREDS_LED`; en ring standser uden fejl.
- [x] Skriv funktionen (INVOKER). Commit: `feat(db): to personers aner i ét opslag (#622)`

**Udført 31/12.** Lig facit for hver person i begge testbaser, alene og sammen med den næste, og for alle par blandt 41 udvalgte, i tre roller og fire tilstande.
- **Tilstanden uden indeks** prøver kun hver 60. person i den store testbase: med gæstens egne regler og alle indeks slået fra koster ét kald dér 1,5-3 sekunder. Den lille base, som har de svære tilfælde, prøves helt.
- **Mutationer, 22 brud ét ad gangen, 21 røde.** Det 22., filteret på objektet i `samme_som`, kan ikke ses: kredsen rummer altid alle synlige poster om samme person.
- **På kopien** (`tools/udsnit-622/kontrol_gaest.py`): 400 par, også med personer gjort levende, alle lig facit og ingen skjulte. Pakket fylder svaret 3 kB, højst 7. Alle 4.081 synlige personer én ad gangen: midterst 5-6 ms,
  99 % under 23, langsomst 31 i den ene kørsel og 144 i den anden, største kreds 102 poster mod loftet på 600.

### Opgave 5: Navnelisten

**Giver:** `public_navneliste(integer)`.

- [x] Påstande: delene lagt sammen giver præcis alle synlige personer én gang, i id-orden, og `koordinater` og `slaegter_uden_linje` svarer til hele registrets, når dubletter af stiftere er fjernet.
- [x] `kontrolraekker` er lig facit. Kun hovedet, del 0, har `dele`, `samme_som` og `kontrolraekker`. Tomt spænd og en del efter den sidste → tomme lister. `NULL`, `-1`, `1000` → `NAVNELISTE_INPUT`.
- [x] `dele` røber ikke en skjult: gør den højeste person levende, og se tallet følge den højeste synlige.
- [x] `koordinater` for et spænd kan være over 600 poster. Hent dem i bidder à 600 gennem `public_person_koordinater_for`, eller filtrér `public_person_source_coordinates()`; vælg den hurtigste på kopien,
      og skriv tallet i PR'en. En del må højst tage 120 ms på kopien.
- [x] Skriv funktionen (INVOKER). Commit: `feat(db): navnelisten i dele (#622)`

**Udført 31/12.** Lig facit for alle dele, tomme dele og en del efter den sidste, i begge testbaser, tre roller og fire tilstande. En opdigtet del med 1.301 personer prøver, at intet afkortes ved 600.
- **Ændret undervejs:** aftalen havde både 4.000 personer og gruppekontrollen i del 0, som tog 200 ms på kopien. Nu er del 0 et hoved uden personer. Klienten kan hente del 0 og 1 samtidig og resten, når `dele` kendes.
- **Slægtleddene** filtreres ud af `public_person_source_coordinates()`: 25 ms mod 60 i bidder à 600, og 105 mod 414, mens de venter på ombygning. De beregnes højst én gang pr. kald.
- **Målt på kopien,** skiftevis med dagens kald (`tools/udsnit-622/kontrol_gaest.py`): hoved 94 ms, del 1-3 87, 79 og 26 ms. Dagens tre kald: 52, 107 og 32.
- **Samlet er listen dyrere for databasen end i dag:** 287 ms mod 191, og 537 mod 276, mens slægtleddene venter på ombygning, fordi hver del beregner dem for sig. Hvert kald er kort, men søgesiden sparer
  ikke databasen for noget ved første besøg. Gevinsten ligger på de sider, der ikke længere henter hele registret.
- **Til opgave 8 og 9:** gæstemålingen skal have hele listen med, også mens slægtleddene venter. Vej dér, om slægtleddene hellere skal hentes én gang gennem det nuværende samlede kald, så delene kun har personer.
- **Størrelse, pakket:** 12 + 65 + 49 + 1 = 127 kB for 4.081 personer mod 146 i dag. Designets 84 kB var kun personernes egne felter. Søgesiden henter altså næsten lige så meget som nu ved første besøg.
  Grænsen på 300 kB nås ved omkring 9.500 personer, før designets anden grænse på 15.000.
- **Mutationer, 25 brud ét ad gangen, 24 røde.** Det 25., sorteringen af `koordinater`, kan ikke ses, fordi kaldet, de hentes fra, allerede sorterer.

### Opgave 6: Besiddelsernes slægter

**Giver:** `public_besiddelse_slaegter()`.

- [x] Påstande: for hvert gods, kalderen kan se, er `slaegter` foreningen af `visesUnder` for de synlige ejere, sorteret efter id. Ejerrollerne er `BESIDDELSE_ROLLER` i `packages/core`; en test læser
      konstanten og sammenligner med listen i funktionen.
- [x] Skriv funktionen (DEFINER). Vandringen gøres samlet for alle ejere, ikke én ad gangen; højst 150 ms på kopien.
- [x] Commit: `feat(db): hvilke slægter en besiddelse hører til (#622)`

**Udført 31/12.** Lig facit i begge testbaser, tre roller og fire tilstande, og når hver person i basen ejer sit eget gods, så slægterne regnes for alle på én gang (også med hver syvende person som ejer).
- **Rettet i facit:** ejerrollen sammenlignes med små bogstaver, som `erBesiddelse` gør. Testen læser `BESIDDELSE_ROLLER` og sammenligner med funktionen.
- **Alle ejere vandres samlet.** Personer uden slægt, der er ægtefæller eller forælder og barn, har samme svar og samles i grupper (`private.udsnit_grupper`). Familien er selv en knude, så en stor familie ikke
  koster kvadratisk.
- **Reglen om en posts egen slægt** er flyttet fra grundlaget til `private.udsnit_linjer` og `private.udsnit_egne_slaegter`, som begge funktioner bruger. Grundlagets svar, tider og 29 brud er uændrede.
- **Mutationer, 23 brud ét ad gangen, 21 røde.** De to sidste får kun vandringen til at gå længere end nødvendigt; grupperne giver samme svar.
- **På kopien** (`tools/udsnit-622/kontrol_gaest.py`): 450 godser og, når alle personer ejer et, 5.095, alle lig facit. 21 ms, og 106, mens slægtleddene venter på ombygning.
- **Uafhængigt review (Opus) af opgave 4-6 og af rettelserne fra opgave 3: GO med rettelser,** ingen læk og intet forkert svar på kopien. Rettet og dækket af testen: grupperingen kunne tage en runde pr. led
  i en uheldigt nummereret kæde (3.000 led: over 2 sekunder før, 0,08 nu), og en tom del af navnelisten beregnede slægtled. Selve de to rettelser er kun prøvet, ikke gennemgået igen.
- **Til opgave 7, fra reviewet:** facit og databasen følger registrets rækker, men klienten kan afvige: den fjerner en forælder, der er umulig efter årstal, kan afvise en gruppe poster og bruger normalt kun
  barnets første fødselsfamilie. Sammenlign med klientens egen `visesUnder` på data med de tilfælde, og tæl de umulige forældre på kopien.
- **Til opgave 8, fra reviewet:** mål besiddelsernes slægter tæt på loftet på 8.000 poster (med alle 4.081 synlige som ejere tog det ca. 530 ms), prøv `UDSNIT_STOR` for dem, og lad verify-enheden kræve, at
  familie- og personnumre er over 0, for familierne er negative knuder i grupperingen.
- **Til trin 2:** 187 af de 450 godser har ingen slægt i svaret; 185 af dem har slet ingen ejer. Appen viser dem i dag under Reventlow som standard. Vælg, hvordan de skal vises.
- **Til opgave 8:** de fire private hjælpere (`udsnit_poster`, `udsnit_linjer`, `udsnit_egne_slaegter`, `udsnit_grupper`) skal med i verify-enheden og tilbagerulningen.
- **Loft at holde øje med:** ejerne og vejen til deres slægt må højst være 8.000 poster (`UDSNIT_STOR`). Ellers fejler opslaget for alle godser. Mål det efter hver større import.

### Opgave 7: Samme svar i appens egen kode

**Filer:** opret `web/src/data/__tests__/udsnit622.test.ts` og `tests/fixtures/udsnit-622.json` (skrives af testen i opgave 2 med `--skriv`). Ingen produktionskode.

- [x] For hver slægt: `bygModel` på udsnittet og på hele registret giver samme `modelForSlaegt(...).persons`, og for alle i kernen samme navn, årstal, ægtefæller, børn, forældre og slægtled.
- [x] For alle par: samme `computeRelationship` og samme `slaegtskabsKontekst` på anekredsen som på hele registret.
- [x] For udsnit og anekreds: `canonicalIdById` er ens for alle poster i udsnittet, også i 100 runder med tilfældige, forkerte `samme_som`-kanter (fast frø). Uden anerne skal prøven kunne fejle.
- [x] `slaegter` for hver person i testdata er lig `visesUnder` på hele registret.
- [x] `besiddelsensSlaegter` på hele registret giver samme slægter som databasen, når standardslægten ikke regnes med.
- [x] Commit: `test(web): udsnit giver samme svar som hele registret (#622)`

**Udført 31/12.** Webs egen kode bygger samme model af udsnittet som af hele registret, bortset fra én navngiven afvigelse, der kun findes i testdata.
- **Facitfilen** (195 kB) er databasens egne svar. `test-udsnit-622.sh` kræver, at den er ens med svarene nu; `--skriv` skriver den.
- **Testdata** har fået fire tilfælde, hvor klienten regner anderledes end registrets rækker: en umulig forælder, en afvist sammenlægning, to fødselsfamilier og tre partnere.
- **Alle par begge veje**, 100 runder med forkerte koblinger (0 forskelle; uden anerne går det galt) og alle personer i hvert udsnit. Facitfilen ødelagt på 14 måder, én ad gangen: alle opdaget.
- **På kopien** (kun antal): de seks slægtsudsnit, 4.081 personer, 450 godser og 1.500 tilfældige par gav 0 afvigelser. Der er ingen umulige forældre og ingen afviste sammenlægninger i dag.
- **Afvigelse 1, slægterne:** databasens `slaegter` kan have en slægt for meget (fem testpersoner) og i ét tilfælde en forkert: afviser klienten, at to poster er samme person, kan den ene
  være gift ind i en anden slægt, end databasen regner sig frem til. Et gods kan så stå under den forkerte slægt. På kopien er ingen koblinger afvist i dag; tæl dem efter hver import. Klientens egen `visesUnder` på personens udsnit giver altid det rigtige.
  **Til trin 2:** brug `slaegter` til at vælge udsnit, men lad `visesUnder` på det hentede udsnit afgøre, hvad der vises. Besiddelserne har kun databasens svar.
- **Afvigelse 2, linjens stifter, er rettet i opgave 8.** Slægtsudsnittet og anekredsen sendte kun stifterne for de linjer, de selv brugte. Klienten samler flere bøgers koder til én linje, så stifteren kunne
  blive en anden. Nu sender de stifteren for hver linje, som `public_person_kreds` hele tiden har gjort. På kopien var der 0 forkerte før rettelsen. Navnelistens dele har fortsat kun deres egne linjers
  stiftere: linjelisten er først rigtig, når alle dele er hentet.

### Opgave 8: Blok, vagter og CI

**Filer:** `db-migrations.sql`, `db-verify.sql`, `tests/sql/test-udsnit-622-upgrade.sh`, `.github/workflows/ci.yml`, `tests/ikke-i-ci.txt`, `docs/decisions.md`.

- [x] Blokken `udsnit-622` sidst i `db-migrations.sql`, uden egen transaktion, afsluttet med `NOTIFY pgrst, 'reload schema';`. Kroppene ordret som i `schema.sql`.
- [x] Verify-enheden `udsnit-622` sidst: de fem funktioner og `private.udsnit_poster` findes i én form, rettigheder, `STABLE`, hvem der er DEFINER, og at INVOKER-kroppene hverken nævner `private.`, `_offentlig` eller `current_rolle`.
      Som gæst for hver udgivet slægt: `personer`, `familiemedlemmer`, `samme_som` og `postmarkeringer` er lig tabellernes rækker for udsnittets id'er, og ingen skjult står i `kant` eller `koordinater`.
- [x] Listen `c1` (S9) får de fem funktioner under `begge`.
- [x] Opgraderingstesten efter den levende, `test-nyeste-visninger-upgrade.sh`: rød før, grøn efter, to gange ændrer intet, tilbagerulningen giver prods katalog. Den nye overtager jobbet i `ci.yml` med de
      medbragte prøver, fordi den gamle kræver, at dens egen blok står sidst. Den gamle skrives i `tests/ikke-i-ci.txt` med den dækning, der går tabt. Er #990, #991 eller #976 kommet først, er forbilledet deres test. `PROD_SQL` er det commit, hvis SQL er i
      prod den dag, PR'en åbnes; rækkefølgen er #990 → #991 → #976, så det skifter.
- [x] `test-udsnit-622.sh` ud af `tests/ikke-i-ci.txt` og ind i samme CI-job som `test-person-kreds-622.sh`. 
- [x] `tools/ny-udgave/udelukkede-synlighed.sql`: de fem i `c_kendte` og en tællerække for hver, ellers standser næste import med `UDELUKKEDE_FUNKTION_UKENDT`. Kør `tests/sql/test-ny-udgave-kaede.py` lokalt.
- [x] `tests/testthat/test-reimport-writer-source-inventory.R`: registrér de nye funktioner, hvis deres kroppe bruger faste tal, den tæller.
- [x] `docs/decisions.md`: hvorfor gæster må kalde de fem, hvorfor to er DEFINER, lofterne, og at de lukkes sammen med tabellerne, når web og app kommer bag betaling.
- [x] Hele databasejobbet, `Rscript run-tests.R` og web-testene lokalt. Commit: `feat(db): udsnit-622 som blok med vagter og opgraderingstest (#622)`

**Resultat (31/12):**

- **Loftet på 8.000 holdt ikke for besiddelserne.** Med 8.000 ejere tog `public_besiddelse_slaegter()` 4,2 sekunder på Mac'en, og gæster afbrydes efter 3. Den faste plan regnede med ti
  personer. De to tunge forespørgsler lægger nu deres plan ud fra det rigtige antal: 0,40 sekunder ved 8.000 ejere, 17 ms med dagens data (22 før) og 100 ms, mens slægtleddene venter (105
  før), målt skiftevis. En plan pr. kald for hele funktionen gav 125 ms, fordi listen over ventende slægtled så skulle med i planen i hver runde. `test-udsnit-622.sh` kræver højst 2
  sekunder og dumper den gamle udgave. Slægtsudsnittet tog 0,36-0,41 sekunder med 7.773 personer.
- **Navnelisten, mens slægtleddene venter:** 528 ms i alt mod 272 for dagens tre kald, fordi hver del regner slægtleddene selv; ellers 288 ms mod 191. Ventetiden findes kun fra en ændring til næste
  ombygning. Det accepteres i trin 1. Tager et kald i prod over 1,5 sekund i opgave 9, hentes slægtleddene én gang i det nuværende samlede kald i stedet.
- **Ændret efter reviewet i opgave 6, til det næste review:** stifterne for alle linjer (slægtsudsnit og anekreds), lige og ulige numre for personer og familier i besiddelsernes grupper, planvalget i
  `public_besiddelse_slaegter`, `RETURNS record` på `udsnit_linjer` og hele verify-enheden.
- **Opgraderingstesten** bygger på prods SQL efter §137 (`ead54bbed`, slægtsnavne i mandslinjen) og afløser `test-slaegtsnavn-mandslinje-upgrade.sh`. Kommer en anden blok i prod først, skal `PROD_SQL` skiftes, og
  den nye bloks tilbagerulning føjes til trin 5.
- **Importkæderne** (`proev_udkast.py --fuld`): fem af seks er grønne, også de to, der kører `udelukkede-synlighed.sql` med de nye opslag. Som gæst gav `public_ane_kreds` for alle 4.645 personer på
  kopien ingen fejl og højst 102 personer. »Prøveimport uden blokken« er rød, og det skyldes ikke denne ændring: den bygger på prods SQL fra 27/12, og `kort_ark_visning.sql` har siden 28/12 brugt
  `private.person_grundregel`, som ikke fandtes dengang. Prøven skal have et nyere udgangspunkt eller fjernes.
- `tools/udsnit-622-ddl/foer.sql` og `fortryd.sql` er skrevet her, fordi testen bruger dem. Resten af mappen hører til opgave 9.

### Opgave 9: Prod-script og generalprøve på kopien

**Filer:** `tools/udsnit-622-ddl/{koer-blok.zsh,foer.sql,fortryd.sql,gaest.sql}`, `docs/runbooks/2026-12-30-udsnit-622-ddl.md`, bygget efter `tools/nyeste-visninger-ddl/`.

- [x] Kontrolsummer, tørløb, `--generalproeve`, `kraev-frisk` før prod, én transaktion med blok og verify-enhed. Tilbagerulningen er `DROP FUNCTION` for de fem.
- [x] Gæstemålingen kører i en ny session: hvert kald højst 1,5 s ved første kald, for alle slægter og alle dele af navnelisten.
- [x] Generalprøve på en lokal kopi. Uafhængigt review (Opus, high) af hele PR'en med særlig vægt på de to DEFINER-kroppe og på det, der er ændret efter reviewet i opgave 6.
- [x] Kladde-PR med titlen `[MERGE IKKE – prod-DDL først] feat(db): udsnit af registret (#622)` og målingerne fra opgave 1.

**Uafhængigt review (Opus), to omgange 1/1:** GO uden lækager. Kontrolenheden blev skærpet undervejs. Kendt rest til næste gang enheden alligevel ændres: vælg først naboer til
skjulte, der ikke selv har præcis én slægt; i dag er den faste prøve af koden (»springer synlighedsprøven over«) det stærkeste værn på personvejene.

**Generalprøven 1/1 på en frisk kopi af prod (efter §137):** alle trin grønne. Blokken tager 4-6 ms og låser ingen tabel; med alle kontroller er transaktionen åben i 16 s.
Første kald som gæst på en ny forbindelse, 4.076 synlige og 569 skjulte personer:

| Kald | Tid | Mens slægtled venter | Tegn |
|---|---|---|---|
| Slægtsudsnit, seks slægter | 12-141 ms | 186-365 ms | 17.000-1.100.000 |
| Navnelisten, del 0-3 | 91-307 ms | 179-363 ms | 11.000-880.000 |
| Besiddelsernes slægter | 46 ms | 138 ms | 16.000 |
| To personers aner | 48 ms | 142 ms | 43.000 |

**I prod 1/1-2027** (`docs/database-historik.md` §140, med svartiderne). Planen er færdig.

**Til planen for trin 2:**
- Navnelisten tog 0,4-1,4 s pr. del i prod mod 0,1-0,3 s på kopien; alle opslag er 4-5 gange langsommere dér. Trin 4, som er det første, der bruger den, begynder med at gøre den billigere.
- Brug ikke `citat_tekst` fra `public_slaegt_udsnit` og `public_ane_kreds`: #552 tager gæsters adgang til feltet væk og retter selv de to opslag.
