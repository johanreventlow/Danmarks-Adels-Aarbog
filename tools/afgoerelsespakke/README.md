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
    validate_package, replay, package_sha256, input_sha256, afgoerelse_noegle_tekst, PakkeFejl,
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
`praedikat`, `indhold_sha256`, med mindst ét af `record_key`, `persona_key`,
`indhold_sha256` (kun `praedikat` eller tom nøgle = `PAKKE_SKEMA_UGYLDIG`).
Ukendt felt = `PAKKE_SKEMA_UGYLDIG`.

`klasse` (7b L1a) er et femte, ikke-identificerende nøglefelt: det adskiller to afgørelsesklasser på samme post
(fx `clause_evidence` og `record_placement`). L0's klasser bruger det ikke.

**Deterministisk nøgleform (L1a, designvalg 12).** Klasser uden afgørelse (`structure_create`, `header_evidence`) har
elementnøglen `<klasse>:<sha256 af de navnefrie nøglefelter>` (`deterministisk_noegle_tekst`, `er_deterministisk_noegle`).
En pakke, hvis `afgoerelser` eller `runner_output` har en nøgleværdi i den form, afvises med
`PAKKE_AFGOERELSE_FOR_DETERMINISTISK`: en klasse uden afgørelse må ikke have en afgørelse i pakken, hverken med den
deterministiske nøgleform eller som `klasse` (`structure_create`, `header_evidence`). `PAKKE_KLASSE_UKENDT`: `klasse` skal
være en af `KLASSER_MED_AFGOERELSE` (`clause_evidence`, `record_persona_create`, `record_placement` og L1b's fire
kortklasser `identity_rule`, `person_from_persona` (dødsgrundlag), `koen_rule` og `disposition`, også slægtsvalget).

## Fejlkoder (`PakkeFejl.kode`, også forrest i beskeden)

- `PAKKE_NOEGLE_USTABIL`: en nøgleværdi er en uuid eller et rent heltal (også som
  streng, fx `"12"`), eller feltnavnet ender på `_id`. En `indhold_sha256` på 64
  hex-tegn er stabil, også hvis den kun består af cifre.
- `PAKKE_SKEMA_UGYLDIG`: forkert form, ukendt art/felt, ukendt `profile_id`.
- `PAKKE_DUBLET`: samme nøgle to gange i samme art, eller samme `profile_id` to gange.

## Kanonisering

Alle hash bruger kanonisk JSON: `sort_keys=True`, `separators=(",",":")`,
`ensure_ascii=False`, UTF-8, sha256 som hex.

- `afgoerelse_noegle_tekst(art, noegle) -> str`: kanonisk JSON af
  `{"art": art, "noegle": noegle}`. Det er nøglen i `aktuelle_input` (samme nøgle kan
  stå i to arter, hver med sin sha), og `gyldige`/`forældede` sorteres på den.
- `input_sha256(art, grundlag) -> str`: sha256 af `{"art": art, "grundlag": grundlag}`.
  Pakken og kalderen bruger den samme formel.
- `package_sha256(pkg) -> str`: sha256 af hele pakken.

## Afspilning

`replay(pkg, aktuelle_input, aktuelle_profiler) -> Afspilning`

- `aktuelle_input`: `afgoerelse_noegle_tekst(art, noegle)` -> aktuel input-sha (beregnet af kalderen).
- `aktuelle_profiler`: `profile_id` -> aktuel profil-sha.
- En afgørelse er forældet, når dens input mangler eller har ændret sha, eller når
  dens profil mangler eller har ændret sha.
- `Afspilning.gyldige` er pakkens afgørelser; `Afspilning.forældede` er nye kort med
  `noegle`, `art`, `profile_id`, `gammel_input_sha256`, `ny_input_sha256`
  (`None` hvis input mangler) samt profil-sha'erne.
- **`runner_output` afspilles ikke og forældelsestjekkes ikke i L0.** `replay` ser kun
  på `afgoerelser`; et `runner_output`-element med forældet `input_sha256` giver hverken
  et kort eller en fejl. Feltet valideres kun for formen og indgår i `package_sha256`.
  Adfærden afgøres i L1a, når runner-output første gang bruges.

## Test

`python3 -m pytest tools/afgoerelsespakke -q`
