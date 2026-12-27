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
- `tools/ny-udgave/udelukkede-navne.sql` og `udelukkede-synlighed.sql`: persondatatjekkene før og efter aktivering (spec afsnit 7). De viser kun antal og navne på tabeller og funktioner.
  Synlighedstjekket finder selv tabellerne i kataloget og stopper, hvis der er kommet en ny læserfunktion til. Navnetjekkets `skal_ses` er tekster, hvor
  fornavnet også er personens eget; dem skal et menneske se på.
- Efter hver import i prod: `zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael` (læser kun) tæller vielser, hvis dato gæster ikke ser, og ukendte stempler.
- `tests/sql/test-ny-udgave-proeveimport.py`: samme bog gennem `proeveimport.py`, med stop og genoptagelse. Køres med `--fuld`, i en base med og en uden blokken.
- `tests/sql/test-ny-udgave-kaede.py`: en opdigtet bog fra korrekturlæst tekst til skrevet import gennem den rigtige driver, derefter
  aktivering, skjul og fortrydelse. Køres med `--fuld`.
- `tests/sql/test-ny-udgave-kaede-1929.py`: samme kæde med en bog i 1929-årbogens form (fortløbende romertal, alle poster må læses, en vielse uden læsbart navn).
- `tests/sql/test-ny-udgave-klassisk.sql`: egne tests med opdigtede data. Uden de nye profilvalg skal alt være uændret. Køres også i CI.
