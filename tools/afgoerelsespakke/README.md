# Afgørelsespakke (trin 7b L0)

Rent Python-modul (kun stdlib, ingen database, ingen model, ingen I/O) der gemmer
menneskets og runnerens afgørelser med stabile nøgler. En import kan så afspilles
fra kopi til prod uden at afgørelserne træffes igen, og forældede afgørelser
(ændret input eller profil) bliver til nye kort.

## Import

Modulet er ikke en installeret pakke. Kalderen tilføjer mappen til `sys.path`:

```python
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[N] / "tools" / "afgoerelsespakke"))
from afgoerelsespakke import (
    validate_package, replay, package_sha256, input_sha256, noegle_tekst, PakkeFejl,
)
```

## Format (`schema_version = "creation-import-decision-package-v1"`)

- `import_key`
- `profiles: [{profile_id, profile_sha256}]`
- `runner_output: [{noegle, model, forslag, input_sha256}]`
- `afgoerelser: [{noegle, art, valg, input_sha256, profile_id, begrundelse}]`
  - `art` er `kort`, `redaktoerkoe` eller `gennemsyn`.
  - `profile_id` er den profil, afgørelsens input er dannet under.

`noegle` er et objekt med en delmængde af `record_key`, `persona_key`,
`praedikat`, `indhold_sha256`. Ukendt felt = `PAKKE_SKEMA_UGYLDIG`.

## Fejlkoder (`PakkeFejl.kode`, også forrest i beskeden)

- `PAKKE_NOEGLE_USTABIL`: en nøgleværdi er en uuid eller et rent heltal (også som
  streng, fx `"12"`), eller feltnavnet ender på `_id`. En `indhold_sha256` på 64
  hex-tegn er stabil, også hvis den kun består af cifre.
- `PAKKE_SKEMA_UGYLDIG`: forkert form, ukendt art/felt, ukendt `profile_id`.
- `PAKKE_DUBLET`: samme nøgle to gange i samme art.

## Kanonisering

Alle hash bruger kanonisk JSON: `sort_keys=True`, `separators=(",",":")`,
`ensure_ascii=False`, UTF-8, sha256 som hex.

- `noegle_tekst(noegle) -> str`: kanonisk JSON af nøgleobjektet. Det er nøglen i
  `aktuelle_input`, og `gyldige`/`forældede` sorteres på `(art, noegle_tekst)`.
- `input_sha256(art, grundlag) -> str`: sha256 af `{"art": art, "grundlag": grundlag}`.
  Pakken og kalderen bruger den samme formel.
- `package_sha256(pkg) -> str`: sha256 af hele pakken.

## Afspilning

`replay(pkg, aktuelle_input, aktuelle_profiler) -> Afspilning`

- `aktuelle_input`: `noegle_tekst` -> aktuel input-sha (beregnet af kalderen).
- `aktuelle_profiler`: `profile_id` -> aktuel profil-sha.
- En afgørelse er forældet, når dens input mangler eller har ændret sha, eller når
  dens profil mangler eller har ændret sha.
- `Afspilning.gyldige` er pakkens afgørelser; `Afspilning.forældede` er nye kort med
  `noegle`, `art`, `profile_id`, `gammel_input_sha256`, `ny_input_sha256`
  (`None` hvis input mangler) samt profil-sha'erne.

## Test

`python3 -m pytest tools/afgoerelsespakke -q`
