# Import af ældre udgaver

Databaseændringerne og værktøjerne til import af en ældre, klassisk opstillet stamtavle
(spec: `docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md`, plan B samme dato).

**Databaseændringen er i prod siden 2026-12-27 (§128).** Den står i `schema.sql` (afsnittene `klassisk-import-regler` og `klassisk-import-boern` samt 23 ændrede funktioner på
deres egne pladser) og som blokken `klassisk-import` sidst i `db-migrations.sql`. Blokken, dens kontroller og dens tilbagerulning dannes af schema.sql:

```bash
python3 tools/klassisk-import-ddl/synk.py            # skriv dem om efter en rettelse i schema.sql
python3 tools/klassisk-import-ddl/synk.py --tjek     # fejler, hvis noget ikke passer
```

De ændrede funktioner med deres gamle kontrolsummer står i `tools/klassisk-import-ddl/foer.sql`. Udrulningen til prod: [runbook](../../runbooks/2026-12-26-klassisk-import-ddl.md).

Prøv reglerne i en engangsklynge, som programmet selv opretter og sletter:

```bash
python3 tools/ny-udgave/proev_udkast.py
```

Med `--fuld` køres også CI's importtests, `db-verify.sql`, udvælgerne, hele kæden gennem driveren og prøveimporten (kræver npm og R). Selve opgraderingen
af prods base blev prøvet af `tests/sql/test-klassisk-import-upgrade.sh`, der er pensioneret, efter at blokken kom i prod (§128).

- `tools/ny-udgave/opret-kilde.sql`: opretter en ny udgave som selvstændig kilde.
- `tools/ny-udgave/opret-relationsprofil.sql`: siger, hvordan kildens ægteskaber læses (efter kilderækken og databaseændringerne).
- `tools/ny-udgave/lav-kopi.zsh`: laver den lokale kopi af den nyeste sikkerhedskopi. Kun projektejeren kører den; den forbinder ikke til prod og viser kun antal.
- `tools/ny-udgave/proeveimport.py`: kører hele importen af en bog i en **lokal kopi** af databasen. Den kan ikke pege på prod. Mangler kopien
  databaseændringen, kontrollerer den de gamle funktioner og lægger blokken `klassisk-import` i; har kopien den, kontrolleres den. Den stopper, når et
  menneske skal svare; samme kommando fortsætter. Den bygger på 7b's `importstart.py`, som ikke er ændret.
  `opret-import.sql` registrerer profilerne og opretter importen.
  Med `--facit` udgives kopien, og det prøves, hvad gæst og medlem kan se. Derefter skrives `<bogfil>-facit.json`: kontrollens antal, tider og summer, som den
  rigtige import skal ramme. Projektejeren skal først have godkendt dødslisten og de tekster, der kan nævne en levende.
- `tools/ny-udgave/bogstart.py`: fører bogen ind i databasen, som facit siger, med et ja ved hvert skrivetrin og `skjul` og `fortryd` som vejen tilbage.
  Skrivning i prod er lukket med konstanten `PROD_SKRIVNING_TILLADT`, til projektejeren åbner den; `skjul` og `fortryd` virker uden. Fælles kode med prøveimporten ligger i `bogimport.py`.
- `tools/ny-udgave/udelukkede-navne.sql` og `udelukkede-synlighed.sql`: persondatatjekkene før og efter aktivering (spec afsnit 7). De viser kun antal og navne på tabeller og funktioner.
  Synlighedstjekket finder selv tabellerne i kataloget og stopper, hvis der er kommet en ny læserfunktion til. Navnetjekkets `skal_ses` er tekster, hvor
  fornavnet også er personens eget; dem skal et menneske se på.
- Efter hver import i prod: `zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael` (læser kun) tæller vielser, hvis dato gæster ikke ser, og ukendte stempler.
- `tests/sql/test-ny-udgave-proeveimport.py`: samme bog gennem `proeveimport.py`, med stop og genoptagelse. Køres med `--fuld`, i en base med og en uden blokken.
- `tests/sql/test-ny-udgave-bogstart.py`: en lidt større opdigtet bog fra prøve og facit til `bogstart.py` på en anden kopi, med afbrydelser i hvert trin,
  udgivelse, skjul og fortrydelse. Køres med `--fuld`. Værnene uden database er `test_bogstart.py` og `test_bogstart_bundet.py` i skillens scripts.
- `tests/sql/test-ny-udgave-kaede.py`: en opdigtet bog fra korrekturlæst tekst til skrevet import gennem den rigtige driver, derefter
  aktivering, skjul og fortrydelse. Køres med `--fuld`.
- `tests/sql/test-ny-udgave-kaede-1929.py`: samme kæde med en bog i 1929-årbogens form (fortløbende romertal, alle poster må læses, en vielse uden læsbart navn).
- `tests/sql/test-ny-udgave-klassisk.sql`: egne tests med opdigtede data. Uden de nye profilvalg skal alt være uændret. Køres også i CI.

## En bog ind i databasen med bogstart.py

Alt undtagen `--foer`, `--status`, `klargoer` og `kontrol` skriver i databasen og kræver `--jeg-mener-det`; i prod spørger programmet også ved terminalen.

1. Kør `proeveimport.py … --facit` på en frisk kopi. Facit skal reviewes og committes ved bogfilen. Filen siger hverken, hvem der kan leve, eller hvor mange;
   listerne med postnøgler ligger i prøvens private kædemappe, og facit har kun deres antal og sum. Antallene pr. trin står kun som summer med salt; tallene selv er i prøvens `maaling.json`.
2. `bogstart.py prod klargoer --bog <bogfil> --opsaetning <opsætning> --kopi <kopiens navn>` kopierer kilder og svar til bogens private mappe.
   Er importen begyndt, og har en rettelse i koden krævet en ny prøve, kan `klargoer` køres igen, indtil trinnet `kandidater` begynder; da må kun svarene være nye.
3. `bogstart.py prod --foer --bog <bogfil>`: kode, kilder, databasens funktioner, sikkerhedskopi, forbindelse og retten til at se basen som gæst og medlem. Læser kun.
   Den skal være kørt grønt, før `PROD_SKRIVNING_TILLADT` og de to vagter i `run_import_chain.py` åbnes.
   Kør først `npm ci` i den mappe, der importeres fra. Uden `node_modules` finder Node pakkerne i en mappe længere oppe, og så kommer kandidaterne fra en anden
   udgave af koden, end facit er bundet til. Kør prøven, øvelsen og den rigtige import fra samme mappe.
4. `importer` kører alle otte trin i træk efter ét samlet ja. Hver skrivning kontrolleres stadig mod facit, og enhver afvigelse i importens egne tal, kode eller kilder stopper; næste kørsel spørger igen og tager kun
   det, der mangler. Terminalen skal være åben hele vejen, men ikke passes. Skal importen standses, så brug Ctrl-C; at lukke vagten i filen virker først ved næste kommando.
   Har en anden ændret basen imens, står det som BEMÆRK ved trinnet og stopper ikke; læs linjerne før gennemsynet. Trinnene kan også køres enkeltvis, og så spørger hvert skrivetrin:
   `opret`, `kilder`, `laesning`, `placering`, `kandidater`, `personer`, `aegtefaeller`, `familier`, ét kald ad gangen. Bliver et trin afbrudt, køres samme kommando igen;
   det, der er skrevet, skrives ikke igen. Importen er skjult for alle læsere.
5. Gennemsyn i Redaktionen, og derefter `udgiv`. Den kører selv `kontrol` først. Tag en ny sikkerhedskopi lige før: importen har selv ændret
   basen, så den fra før `opret` bliver afvist. En kopi må højst være 12 timer gammel.

Øves forløbet på en kopi (`lokal:<base>`), så sæt `BOGSTART_PRIVAT_ROD` til en kort sti uden for repoet, højst ca. 30 tegn. Er stien til den midlertidige mappe for lang,
kan node ikke starte, og `kandidater` stopper med `KAEDE_GATE_FEJL`.

Afviger noget fra facit, stopper programmet, og der findes intet svar, der får det videre: vis linjerne, find årsagen, og gentag prøveimporten. `skjul` og derefter
`fortryd` er vejen tilbage i 14 dage fra udgivelsen. De kræver hverken facit, kilder eller svar, kun den rigtige base, den rigtige import, `--jeg-mener-det` og et ja
ved terminalen. Konstanten `PROD_SKRIVNING_TILLADT` spærrer dem ikke; den gælder kun trinnene til og med `udgiv`.

**Det, der bliver tilbage efter en fortrydelse**, er kilden med dens poster, klausuler, personaer og læsninger i de private tabeller, profilerne, kandidatkørslerne, importens
egen række (`fortrudt`) med en kopi af det slettede, navnene på de slægter, importen selv oprettede, og ændringsloggen. Personer, familier, oplysninger, tekster og
medlemskaber er væk. En ny kørsel kræver, at importen genåbnes; det kan programmet ikke, og det er en ny aftale.

Ret intet på importens personer før gennemsynet er slut: en redaktionel ændring lukker for fortrydelsen.

**Når et kort er ændret siden prøven** (`BOG_KORT_AENDRET`). Nogen har rettet en kandidat i basen, så spørgsmålet er et andet. Linjen nævner det nye ark i den private mappe.
Se dér, hvilke kort der mangler svar. Svarene kan ikke bruges direkte, for nye svar giver andre antal: gentag prøveimporten på en frisk kopi, besvar kortene i dens ark, og lav et nyt facit.

**Når serverens certifikat bliver afvist.** Prøv først fra et andet net (ikke et hotel eller en café). Har Supabase skiftet sit rodcertifikat, så hent det nye fra
Supabases egen side, og ret `tools/sikkerhedskopi/supabase-ca.crt` og dets sum i `miljoe.py` i en almindelig PR med review. Kontrollen slås aldrig fra.
Certifikatet tæller med i kodens sum, så før et skrivetrin skal prøveimporten gentages; `skjul` og `fortryd` virker, så snart filen er rettet.

**Når skjul bliver afvist.** Databasen afviser at skjule en biografi, som en redaktør har udgivet på ny (`IMPORT_SKJUL_NARRATIV_AENDRET`), eller en person, der er ændret, mens
biografien er udgivet, fx sat til nulevende (`NARRATIVE_PUBLICATION_EVENT_STATE_DRIFT`). Intet er da skjult. Gør sådan:

1. Er en af personerne nulevende, så slå straks »Levende« til på personen i Redaktionen. Så kan gæster hverken se personen eller biografien.
2. Personernes adresser står i filen, som linjen nævner. Åbn hver af dem i Redaktionen, og tryk »Træk publicering tilbage« ved biografien fra bogen.
3. Kør `skjul` igen. Den skal slutte med `OK skjul`. Importen kan nu skjules, men ikke længere fortrydes.
