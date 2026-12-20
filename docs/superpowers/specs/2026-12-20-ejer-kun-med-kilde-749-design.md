# Ejerforhold kun med kilde: personsiden henviser til godset (#749)

Dato: 2026-12-20 · Issue #749 · Forgænger: PR #750 (byejendom og `red_tilfoej_ejerforhold`)

## Hvorfor

PR #750 gav ejerforhold en kildebundet vej (`red_tilfoej_ejerforhold`: relation + uforanderlig påstand + kilde med
bogens ord + konklusion i ét ændringssæt). Men personsiden i redaktionen kan stadig tilføje en ejer uden kilde
(`tilfoejRelation`, rolle `ejer`, web og mobil). Det bryder invariant 1 (evidensbaseret). Projektejeren 20/12:
**fjern den kildeløse vej, og henvis til godsets side.**

## Mål

1. Der findes kun én måde at tilføje en ejer på: »Tilføj ejer« på godsets side, med kilde og bogens ord.
2. Personsidens »+ Tilføj gods« (web og mobil) fører redaktøren til godsets side med personen forvalgt i »Tilføj ejer«.
3. Mobilen får »Tilføj ejer« på godsets skærm (i dag kun materiale/billeder), med samme felter, regler og danske
   fejltekster som web.
4. Web-redaktionens godsside viser ejerne, så resultatet af »Tilføj ejer« kan ses.
5. Felterne »Kilde«, »Bogens ordlyd« og »Periode« står to gange på web-godssiden (»Hører under« og »Tilføj ejer«); de
   får entydige tilgængelige navne.

## Ikke-mål

- Ingen databaseændring. `red_tilfoej_ejerforhold` og `red_tilfoej_relation` bliver i prod; `red_tilfoej_relation`
  bruges stadig til hverv (organisation, rolle `medlem`).
- Hverv/embeder får ikke kildekrav her.
- Eksisterende kildeløse ejerforhold ryddes ikke op (måles evt. senere).
- Ingen ret/slet af ejerforhold fra den nye ejerliste ud over det, der findes i dag (personsidens 🗑 bliver).

## Design

### Web

- **Personsiden** (`web/src/Redaktion.tsx`, sektionen »Godser & besiddelser«): »+ Tilføj gods« åbner som i dag
  godsvælgeren. Når et gods vælges, sendes **ingen ændring**; redaktionen åbner godsets side (`openRecord('estate',
  id)`) med personen forvalgt i »Tilføj ejer«. `koblingsAendring` mister grenen `gods`. Teksten på knappen bliver
  »+ Tilføj gods (med kilde)«, og vælgerens titel »Vælg gods — kilden udfyldes på godsets side«.
- **Forvalg:** `GodsRedigering` får en valgfri prop `forvalgtPersonId?: string`. `TilfoejEjerForm` starter med den
  person valgt (som om redaktøren havde valgt den i søgningen) og ruller formularen i syne. Forvalget gælder kun den
  første visning af det gods; skift af gods nulstiller.
- **Ejerliste** på godssiden (over »Tilføj ejer«): person (#id, navn, år), rolle, periode og udgave. Data fra den
  eksisterende `fetchEstateOwners` (public) eller en redaktørlæsning, der også viser levende ejere; listen genhentes
  efter en LIVE »Tilføj ejer«. Hver række linker til personens redaktionsside.
- **Tilgængelige navne:** hver af de to formularer er en `<fieldset>` med `<legend>` (»Hører under« / »Tilføj ejer«),
  eller felterne får `aria-label` med formularens navn (»Kilde for ejerforholdet«). Testene bruger fortsat id'er.

### Mobil

- **Personsiden** (`mobile/src/app/redaktion/person/[id].tsx`): »+ Tilføj gods« åbner `EntitetPicker` som i dag; ved
  valg navigeres til godsets skærm (`/redaktion/entitet/materiale` med `type=gods`, `id`, `navn` og
  `forvalgtPersonId`). `RelTilfoejSheet` bruges ikke længere til gods; ingen `tilfoejRelation` med objektType
  `estate` sendes fra mobil.
- **Godsets skærm** (`mobile/src/app/redaktion/entitet/materiale.tsx`, kun for `type=gods`): ny sektion »Ejere« med
  ejerlisten og »+ Tilføj ejer«, som åbner et ark med samme felter som web (person, rolle, periode, kilde, trykt
  side, bogens ordlyd). Arket sender `{ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId, payload }` via
  mobilens `redaktionWrite` (samme Change-form og samme `buildRpcCall`-regler som web; null ved ugyldigt kald,
  aldrig nedgraderet til forslag). Danske fejltekster som web (`ESTATE_*`, `EJERFORHOLD_*`, `KILDE_*`,
  `PERSON_FINDES_IKKE`). Skjult for `ikke_gods`.
- **Delt logik:** gyldighedsreglerne for arket (påkrævede felter, trim, null for tom periode/side) og
  fejloversættelsen flyttes til `@daa/core`, hvis det kan ske uden at ændre webs opførsel; ellers dubleres de med en
  paritetstest.

## Rammer

- Ingen nye anon-grants, ingen ny RPC. Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) skal kende
  `red_tilfoej_ejerforhold` fra mobil.
- Testdata opdigtet.
- »mobil:«-linje: følger med i denne PR.

## Det, bygherren afgør

- Om ejerlisten bruger `fetchEstateOwners` eller en ny redaktørlæsning (skal vise levende ejere for redaktionen).
- Præcis placering og udseende af mobilens sektion »Ejere«.
