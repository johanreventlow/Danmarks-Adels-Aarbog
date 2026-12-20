# Ejerforhold kun med kilde: personsiden henviser til godset (#749)

Dato: 2026-12-20 · Issue #749 · Forgænger: PR #750 (byejendom og `red_tilfoej_ejerforhold`)
Revideret efter spec-review (Opus) 20/12.

## Hvorfor

PR #750 gav ejerforhold en kildebundet vej (`red_tilfoej_ejerforhold`: relation + uforanderlig påstand + kilde med
bogens ord + konklusion i ét ændringssæt). Men personsiden i redaktionen kan stadig tilføje en ejer uden kilde
(`tilfoejRelation`, rolle `ejer`, web og mobil), og skrivelaget kan stadig bygge kildeløse godsrelationer. Det bryder
invariant 1 (evidensbaseret). Projektejeren 20/12: **fjern den kildeløse vej, og henvis til godsets side.**

## Mål

1. Der findes kun én måde at tilføje en ejer på: »Tilføj ejer« på godsets side, med kilde og bogens ord. Det gælder
   både i brugerfladen og i skrivelaget i begge apps.
2. Personsidens »+ Tilføj gods« (web og mobil) fører redaktøren til godsets side med personen forvalgt i »Tilføj ejer«.
3. Mobilen får »Tilføj ejer« på godsets skærm (i dag kun materiale/billeder), med samme felter, regler og danske
   fejltekster som web.
4. Godssiden viser ejerne i begge apps, så resultatet af »Tilføj ejer« kan ses.
5. Felterne »Kilde«, »Bogens ordlyd« og »Periode« står to gange på web-godssiden (»Hører under« og »Tilføj ejer«); de
   får entydige tilgængelige navne.

## Ikke-mål

- Ingen databaseændring. `red_tilfoej_relation` bliver i prod og bruges stadig til hverv (organisation, rolle `medlem`).
- Hverv/embeder får ikke kildekrav her.
- Eksisterende kildeløse ejerforhold ryddes ikke op.
- Ingen ret/slet af ejerforhold fra ejerlisten. Personsidens 🗑 bliver. Kendt rest (eget issue): `red_slet_relation`
  sletter et ejerforholds uforanderlige påstand og kilde uden vagt, og ændringssættet står ikke i godsets historik.

## Design

### Skrivelaget (begge apps)

- `buildRpcCall` returnerer `null` for `tilfoejRelation` med `objektType: 'estate'` og for de gamle arter
  `relation`/`gods`/`hverv`, når objektet er et gods. Web: `tilfoejRelation` kommer på `KRAEVER_GYLDIGT_KALD`, så et
  ugyldigt kald kaster i stedet for at blive et forslag. Mobil har intet forslagslag; `submitChange` kaster allerede,
  når `buildRpcCall` giver `null`. Mobilens test (`redaktionWrite.test.ts` ved `tilfoejRelation` estate/ejer) vendes
  til at forvente afvisning.
- Mobil får `art: 'tilfoejEjerforhold'` med en literal `buildRpcCall`-gren, der spejler webs (samme argumentnøgler
  `p_person_id, p_estate_id, p_rolle, p_periode_raw, p_source_id, p_side_trykt, p_citat`; trim; tom periode/side →
  `null`; tom citat/rolle eller manglende id → `null`). Argumenterne bygges i hver app for sig, fordi paritetstestens
  del (b) kun ser literal `args` i `redaktionWrite.ts`.
- **Delt i `@daa/core`:** listen over ejerroller med etiketter (i dag `EJER_ROLLER` i `GodsRedigering.tsx`), et lille
  »kan gemmes«-tjek og `godsFejlTekst(message): string | null` bygget af webs nuværende regex for
  `ESTATE_*|EJERFORHOLD_*|KILDE_*|PERSON_FINDES_IKKE`. Webs `oversaetFejl` kalder den, så web opfører sig som før;
  mobilens `oversaetFejl` kalder den også.
- Paritetstesten skal **ikke** have `red_tilfoej_ejerforhold` på `RPCER` (skrive-RPC'er kaldes via `client.rpc(call.fn)`
  og står ikke dér; en tilføjelse gør CI rød). Del (b) tjekker mobilens nøgler mod `schema.sql` af sig selv.

### Ejerlisten (begge apps)

- Ny redaktørlæsning i `web/src/data/redaktionRead.ts` og `mobile/src/data/redaktionRead.ts`: alle relationer person
  → gods med de fem ejerroller (ejer, medejer, panthaver, forpagter, lejer) for ét gods, med `relationId`, person,
  rolle, `periode_raw` og udgave (relation → assertion med `target_type='relation'` → citation → source; flere
  forespørgsler, ingen indlejring). Ingen citation → udgave »—«. Redaktørens session læser levende ejere via
  `redaktion_read`. `fetchEstateOwners` og `aux.ownersByEstate` bruges ikke (de taber forpagter/lejer og mangler felter).
- Læsningen er kun for redaktionen og må aldrig indgå i mobilens lokale gæstekopi.
- Ingen narrativlæsning; R-suitens lukkede liste over narrativ-læsere er uberørt.

### Web

- **Personsiden** (`web/src/Redaktion.tsx`, »Godser & besiddelser«): »+ Tilføj gods« vises kun for redaktionen.
  Godsvælgeren viser ikke godser med arten `ikke_gods`. Når et gods vælges, sendes **ingen ændring**; redaktionen åbner
  godsets side med personen forvalgt. `koblingsAendring` mister grenen `gods`. Knappen hedder »+ Tilføj gods (med
  kilde)«, vælgerens titel »Vælg gods — kilden udfyldes på godsets side«.
- **Forvalg:** Redaktion holder `{ estateId, personId }` i state og giver `forvalgtPersonId` til `GodsRedigering` kun,
  når `estateId === curRecord.id`. Det ryddes ikke i `[path]`-effekten (den kører efter navigationen). `TilfoejEjerForm`
  starter med personen valgt og navnet i søgefeltet og ruller formularen i syne. Genindlæsning af siden taber
  forvalget; det er i orden.
- **Ejerliste** over »Tilføj ejer«: #id, navn, år, rolle, periode, udgave; hver række linker til personens
  redaktionsside. Genhentes efter en LIVE »Tilføj ejer« (via `godsRevision`).
- **Tilgængelige navne:** felterne får `aria-label` med formularens navn (fx »Kilde for ejerforholdet«, »Kilde for
  hører under«); `<label for>` bevares, så testenes `getByLabelText` med id-selector virker.

### Mobil

- **Personsiden** (`mobile/src/app/redaktion/person/[id].tsx`): »+ Tilføj gods« åbner `EntitetPicker` (uden
  `ikke_gods`); ved valg navigeres til `/redaktion/entitet/materiale` med `type=gods`, `id`, `navn` og
  `forvalgtPersonId`. `RelTilfoejSheet` bruges ikke længere til gods.
- **Godsets skærm** (`mobile/src/app/redaktion/entitet/materiale.tsx`, kun `type=gods`): arten hentes fra
  `aux.godsListe` efter id. Ny sektion »Ejere« med ejerlisten og »+ Tilføj ejer« (skjult for `ikke_gods`), som åbner et
  ark med person (`PersonPicker`), rolle, periode, kilde (`aux.kildeListe`), trykt side og bogens ordlyd; bekræftelse
  via `SkrivePreviewSheet` som andre skrivninger.
- **Efter LIVE:** `loadRedaktionModel(true)`, så personskærmen og godslistens ejertal ikke er forældede; ejerlisten
  genhentes.
- Ændret under udførelse (20/12): ingen auto-åbning på mobil; godsets skærm viser en fremhævet knap »+ Tilføj <navn>
  som ejer« (InteractionManager er en stub i RN 0.85.3, så auto-åbning kunne ikke gøres sikker).

## Rammer

- Ingen nye anon-grants, ingen ny RPC, ingen DB-ændring.
- Testdata opdigtet.
- »mobil:«-linje: følger med i denne PR.
- e2e køres lokalt før merge (web).

## Det, bygherren afgør

- Om et majorat åbnes som entiteten `majorat` eller `estate` fra personsiden.
- Om ejerlisten ligger i `GodsRedigering` (med en `onOpenPerson`-prop) eller i `Redaktion.tsx`.
- Om mobilens `PersonPicker` får #id og markering af nulevende/private som web.
- Placering og udseende af mobilens sektion »Ejere«.
