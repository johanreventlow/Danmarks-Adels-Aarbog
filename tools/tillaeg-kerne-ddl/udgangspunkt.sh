# shellcheck shell=bash
# Det, blokken tillaeg-nye-personer lægges oven på (#883). Det ENESTE sted, udgangspunktet står; prøverne, synk.py og CI læser det her, og filen må kun rumme
# tildelinger. Kommer en anden databaseændring i prod først, så ret her og kør `python3 tools/tillaeg-kerne-ddl/synk.py`; hele vejledningen står i
# docs/runbooks/2026-12-26-tillaegskerne-ddl.md, afsnittet »Når udgangspunktet skifter«.

# Commit'et med den SQL, der er i prod: main efter slaegtsnavn-mandslinje (docs/database-historik.md §137; lagt på fra 28763bed3, samme SQL). Hele id'et på én linje (CI henter commit'et).
PROD_SQL=3fe6affa4d4937931a7f1ab5d4fb818b862e02a4
# Commit'et med de programmer, bøgerne er ført ind med (tools/ny-udgave, .claude/skills/daa-extract, packages). Prøven tests/sql/test-tillaeg-bog.sh fortryder en
# bog med dem, efter blokken er lagt på. Prøveimporten (tools/ny-udgave/proeveimport.py) afviser en base, der er nyere end den selv, så har en blok i prod erstattet en af importens funktioner
# (som ti-aar-efter-doeden), skal det være et commit med den blok. Med 76acfd3b4, som Ahlefeldt er ført ind med, var prøven grøn på §134;
# skjul og fortryd bruger ikke prøveimporten.
BOG_COMMIT=3fe6affa4d4937931a7f1ab5d4fb818b862e02a4

# De blokke, der skal være lagt på før tillaeg-nye-personer: navn|noget, kun den blok har lagt på (en funktion med argumenttyper). Før-kontrollen læser dem.
FORGAENGERE='tillaeg-status|private.tillaeg_tilstand(jsonb,uuid)
tillaeg-binding|private.family_event_binding_ok(uuid)
tillaeg-kerne|public.red_tillaeg_laas(uuid,text,jsonb,jsonb,text,jsonb)
slaegtsnavn-mandslinje|private.person_linjenavn(bigint)'

# Alle tidligere blokke, der stadig kan rulles tilbage på PROD_SQL, NYESTE FØRST: navn|tilbagerulning|før-kontrol|det, en grøn før-kontrol skriver.
# En ny blok i prod får sin linje øverst. synk.py og trin 0 stopper, hvis en blok i prod fra og med TIDLIGERE_FRA ikke står her, eller den nyeste ikke står øverst.
TIDLIGERE_FRA=fakta-laeseregel
TIDLIGERE='slaegtsnavn-mandslinje|tools/slaegtsnavn-mandslinje-ddl/fortryd.sql|tools/slaegtsnavn-mandslinje-ddl/foer.sql|^OK foer: 
tillaeg-kerne|docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql|tools/tillaeg-kerne-ddl/foer-tillaeg-kerne.sql|^OK foer: 
ti-aar-efter-doeden|docs/runbooks/2026-12-28-ti-aar-efter-doeden-ddl-fortryd.sql|tools/ti-aar-ddl/foer.sql|^OK foer: 
navneformer|tools/navneformer-ddl/fortryd.sql|tools/navneformer-ddl/foer.sql|^OK foer: 
nyeste-visninger|docs/runbooks/2026-12-28-nyeste-visninger-ddl-fortryd.sql|docs/runbooks/2026-12-28-nyeste-visninger-foer.sql|^OK foer: 
tillaeg-binding|docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql|tools/tillaeg-kerne-ddl/foer-tillaeg-binding.sql|^OK foer: 
klassisk-import|docs/runbooks/2026-12-26-klassisk-import-ddl-fortryd.sql|tools/klassisk-import-ddl/foer.sql|^OK foer: 
tillaeg-status|docs/runbooks/2026-12-26-tillaegskerne-ddl-fortryd.sql|tools/tillaeg-kerne-ddl/foer.sql|^OK foer: 
vielse-tekst|docs/runbooks/2026-12-26-vielse-tekst-ddl-fortryd.sql|tools/vielse-tekst-ddl/foer.sql|^OK foer: 
slaegtsmedlem-uden-linje|tools/slaegtsmedlem-uden-linje-ddl/fortryd.sql|tools/slaegtsmedlem-uden-linje-ddl/foer.sql|^OK foer: 
bogtekst-sletning|docs/runbooks/2026-12-26-bogtekst-sletning-ddl-fortryd.sql|tools/bogtekst-sletning-ddl/foer.sql|^OK foer: 
ugift-union|docs/runbooks/2026-12-26-ugift-union-ddl-fortryd.sql|docs/runbooks/2026-12-26-ugift-union-foer.sql|^OK foer: 
slet-spaerring|docs/runbooks/2026-12-26-slet-spaerring-ddl-fortryd.sql|docs/runbooks/2026-12-26-slet-spaerring-foer.sql|^OK foer: 
vielse-synlighed|docs/runbooks/2026-12-26-vielse-synlighed-ddl-fortryd.sql|tools/vielse-synlighed-ddl/foer.sql|^OK foer: 
import-dato-omkring|docs/runbooks/2026-12-25-import-dato-omkring-ddl-fortryd.sql|docs/runbooks/2026-12-25-import-dato-omkring-foer.sql|IMPORT_DATO_FOER_OK
redaktion-etape3|docs/runbooks/2026-12-26-redaktion-etape3-ddl-fortryd.sql|tools/redaktion-etape3-ddl/foer.sql|^OK foer: 
fakta-laeseregel|docs/runbooks/2026-12-25-fakta-laeseregel-ddl-fortryd.sql|tools/fakta-laeseregel-ddl/foer.sql|^OK foer: 
import-maaling|docs/runbooks/2026-12-23-7b-maaling-ddl-fortryd.sql|docs/runbooks/2026-12-23-7b-maaling-foer.sql|^IMPORT_MAALING_FOER_OK$'
