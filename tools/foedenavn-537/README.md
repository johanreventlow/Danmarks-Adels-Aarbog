# #537: ingiftes fødenavne udskilt af bogens navn

Værktøjet til projektejerens valg 2/12 (issue #537): reglen skriver fødenavne for to entydige grupper, resten afgøres i
et klik-ark. Værktøjet skriver intet i databasen.

Gruppe- og regelbeskrivelsen står i `regel.py`. Fornavne i basen = ordene i født i slægtens navne + ordene foran efternavnet
i hver kandidats navn; antallene kan derfor afvige lidt fra målingen 2/12.

## Kørsel (projektejerens Mac, prod-kopi)

```bash
PGOPTIONS='-c default_transaction_read_only=on' psql "$DSN" -At -f tools/foedenavn-537/eksport.sql > ~/.private/537-kandidater.json
```

```bash
python3 -I tools/foedenavn-537/klikark.py --input ~/.private/537-kandidater.json --ud ~/.private/537
```

1. Åbn `~/.private/537/537-klikark.html`. Stikprøven (40 af reglens resultater) står først med reglens forslag;
   »godkend« det, eller klik på det rigtige ord. Derefter tvivlstilfældene. Fødenavnet slutter før »til« og efter et
   komma. Kun afgjorte rækker tæller og eksporteres; »Gem svar« henter `537-svar.json` til browserens
   downloadmappe: **flyt den straks til `~/.private/537/`** (den rummer navne på levende).
2. Er stikprøven godkendt, skrives `537-regel.json` + `537-svar.json` (et svar går forud for reglen) med et runbook-script (mønster
   `docs/runbooks/2026-11-28-titel-ud-af-navn.sql`: `red_upsert_fakta`, kilde »udskilt af bogens navn«, ét
   ændringssæt). Scriptet er ikke skrevet endnu.

**Persondata:** eksporten, arket og svarene rummer navne på levende personer (invariant 8). De ligger kun uden for
repo'et (`--ud` og `--input` i repo'et afvises) og sendes aldrig til en model.

Tests (opdigtede navne): `python3 -m pytest tools/foedenavn-537 -q`.
