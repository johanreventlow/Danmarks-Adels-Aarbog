# Steder: redaktøren retter og fjerner en navneforms detalje (#602, opgave 13's databasedel)

Status: udkast 12/12, godkendt i chatten af projektejeren (tilgang A, »ret og fjern, ikke tilføj«, bindende rettelse).
Bygger på [steder-navneform](2026-12-10-steder-navneform-design.md) (fase 3) og lukker behovet fra #695 (lukket 12/12
som overengineering; en detalje pr. faktum er fravalgt).

## Hvorfor

En navneforms detalje (»koret«, »Det Reventlowske Kapel«) vises ved begivenheden i livsrejsen og på kortet:
»Testrup Kirke (koret)«. I dag skal detaljen stå i formens egen bogtekst (`PLACE_DETALJE_UDENFOR_ORDLYD`), og den kan
hverken rettes eller fjernes. Det har allerede givet tvungne valg i fase 4 (eksemplerne er opdigtede, mønstret er
virkeligt):

- Samme kor står i to former: »koret i Testrup Kirke« → »koret« og »Testrup Kirkes Kor« → »Kor«. Læseren ser to
  forskellige detaljer om samme kor, og »Kor« kan ikke rettes til »koret«, fordi »koret« ikke står i formens tekst.
- »det Reventlowske gravsted på X Kirkegård« og »Reventlowske gravsted på X Kirkegård« giver detaljer med og uden
  »Det« om samme gravsted.
- Én kirke har både »Det Reventlowske Kapel« og »Familiebegravelsen«; viser det sig at være samme sted, skal den ene
  kunne rettes til den anden.

Projektejeren (11/12 og 12/12): en redaktør skal altid kunne rette og fjerne detaljen. En rettelse gælder **alle**
begivenheder, der bruger formen; i prod 12/12 har 32 former en detalje, 12 er delt af op til 7 fakta (typisk et
gravkapel, som er ét fysisk sted).

## Mål

1. Redaktøren kan **rette** en eksisterende detalje til fri tekst og **fjerne** den.
2. Rettelsen og fjernelsen er **bindende**: hverken sammenlægning, flytning af fakta eller en senere import (7b's S9,
   genimport) kan overskrive eller genudfylde den. Kun redaktøren selv (samme writer) og fortryd kan ændre den.
3. Ét ændringssæt pr. rettelse, kan fortrydes. Fortryd af en fortrydelse findes ikke (`red_fortryd_change_set`
   afviser sæt med `operation = 'fortryd'`); vil redaktøren have rettelsen igen, skriver hun den igen.
4. Bogens detaljer er uændret beskyttet af ordlydsreglen.

## Tillidsmodel (hvorfor fri tekst ikke er en ny læk)

Ordlydsreglen fra fase 3 håndhæver kun, at en umarkeret detalje er et udsnit af formens egen tekst, og at formens
tekst er låst, mens formen er koblet. Writer-kontrakten (koble kun et faktum til en form, hvis tekst hører til
faktummet) sikrer derudover, at bogtekst ikke **automatisk** overføres fra ét faktum til et andet; de eksisterende
writere kan genbruge en allerede udfyldt bogdetalje på en form med samme tekst. Reglen stopper ikke redaktøren og har
aldrig skullet det: redaktøren kan i dag skrive vilkårlig tekst i stedets navn
(`red_ret_sted`), og `place` er offentlig for anon og authenticated (`db-rls.sql`, referencetabeller med
`USING true`). En redaktørskrevet detalje er steddata med **samme** tillidsmodel som `place.navn`: den vises ved alle
synlige fakta, der bruger formen, overlever personsletning som stednavnet gør, og indeholder ikke personoplysninger,
fordi redaktøren ikke skriver dem dér (skærmen: »Detaljen beskriver stedet, ikke personen«). Derfor:
- **en markeret rettelse er godkendt som offentlig stedtekst** ved alle nuværende og fremtidige koblinger, også når
  formen i øjeblikket kun bruges af skjulte fakta (den bliver synlig, når et synligt faktum senere kobles til formen ved
  sammenlægning, flytning eller fortryd). Forskellen til `place.navn` er kun tidspunktet: stednavnet er offentligt fra
  skrivningen, detaljen fra den første synlige kobling;
- ingen publiceringsgrænse ud over den eksisterende (`fact_steddetalje` under `fact`'s RLS, kolonne-grants uændret);
- fortryd af en flytning, der genkobler et faktum til en form med en redaktørdetalje, viser formens nuværende detalje
  (som ved stednavnet) og er ikke en divergens;
- personsletning rydder ikke formens detalje eller dens historik (som for `place.navn`).

## Ikke-mål

- **Tilføje** en detalje til en form, der ingen har (intet virkeligt tilfælde endnu; tages op, hvis behovet viser sig).
  En fjernet detalje genskabes med fortryd.
- En detalje pr. faktum (#695, fravalgt).
- Ændringer i `fact`, i læsestien (`fact_steddetalje`) eller i anon-grants.
- Web-skærmen: den hører til opgave 13's web-PR (efter denne del i prod).

## Anti-mål

- Ingen redaktørrettelse må kunne forsvinde lydløst (sammenlægning, flytning, import eller fortryd uden force).
- Ingen ny læsevej for anon; anon ser stadig kun `detalje` via viewet under `fact`'s RLS.
- Ingen fortrydelse af ældre ændringssæt må fejle med rå 23514 på grund af den nye kolonne.

## Tilgange

- **A (valgt): markør i rækken.** Ny kolonne `place_navneform.detalje_redaktion boolean NOT NULL DEFAULT false`.
  Sand = detaljen (eller dens fravær) er redaktørens valg. Ordlydsreglen gælder kun umarkerede rækker. Markøren
  følger rækken, så triggeren, sammenlægning, flytning, fortryd og importen ser den.
- B: fjerne ordlydsreglen. Fravalgt: importens beskyttelse forsvinder (en detalje fra ét fakta's bogtekst kunne vises
  ved andre fakta på en delt form).
- C: undtagelse kun i den nye writer (sessionsflag). Fravalgt: triggeren rammer også fortryd og sammenlægning, så en
  redaktørdetalje, der flytter form eller genskabes, ville give rå 23514.

## Design

### Kolonne og regel

- `ALTER TABLE public.place_navneform ADD COLUMN IF NOT EXISTS detalje_redaktion boolean NOT NULL DEFAULT false`.
  Alle eksisterende rækker får `false` (prod 12/12: 32 detaljer, alle fra bogen).
- `private.validate_place_navneform_detalje()`:
  - `PLACE_DETALJE_TOM` gælder altid (også markerede rækker).
  - `PLACE_DETALJE_UDENFOR_ORDLYD` gælder kun, når `NOT NEW.detalje_redaktion`.
  - `PLACE_NAVNEFORM_LAAST` uændret.
- Triggeren `trg_place_navneform_detalje` bliver `BEFORE INSERT OR UPDATE OF navneform, detalje, detalje_redaktion`,
  så det at slå markøren fra på en fri detalje også afvises.
- Datablokken (`place_navneform_detalje_data`) og verify-assertet undtager markerede rækker fra ordlydskravet (ikke
  fra tomhedskravet).
- Kommentaren over triggeren omskrives: garantien er nu »detaljen er et udsnit af formens tekst, **eller** redaktøren
  har skrevet den (markeret)«. Writer-kontrakten om koblinger gælder uændret for bogens detaljer.

### Writer `red_ret_navneform_detalje(p_navneform_id bigint, p_detalje text) RETURNS jsonb`

- Returnerer altid samme felter, også ved no-op: `{id, place_id, detalje, detalje_redaktion, antal_fakta}`.
- `p_detalje` normaliseres med `nullif(btrim(p_detalje), '')`; `NULL` (også kun almindelige mellemrum) = fjern.
- Rækkefølge (fejlprioritet): `current_rolle() = 'redaktion'` (`Kun redaktion`) → `private.steder_isolation_vagt`
  (`PLACE_ISOLATION`, 0A000) → `daa-fortryd-slet` delt → `private.steder_struktur_laas()` → formens række
  `FOR NO KEY UPDATE` (`PLACE_NAVNEFORM_UKENDT`, P0002) → 7b for formen (`PLACE_7B_LAAST`, 55000; også ved et kald,
  der ville være no-op, som i `red_ret_sted`) → `PLACE_DETALJE_INGEN` (22023), når formens nuværende detalje er `NULL`
  (tilføjelse udelukket; gælder også gentaget fjernelse og en markeret form uden detalje) → no-op, når
  `v_detalje IS NOT DISTINCT FROM detalje` (eksakt; intet ændringssæt, markøren røres ikke) →
  `PLACE_DETALJE_FOR_LANG` (22023), når `char_length(v_detalje) > 200` → ændringssæt → UPDATE. `PLACE_DETALJE_TOM`
  (23514) kommer fra triggeren (fx kun tabulator eller blød bindestreg).
- `begin_change_set('steder', <beskrivelse med formens og stedets id>, 'place', place_id)`, så
  `UPDATE … SET detalje = v_detalje, detalje_redaktion = true`. Klienten kalder writeren som én RPC pr. transaktion;
  kaldes den inden i et aktivt ændringssæt, indgår den i det som andre writere (`begin_change_set` genbruger sættet).
- Skærmen viser »gælder N begivenheder« fra `antal_fakta` (tæller også skjulte fakta, som i `red_sted_navneformer`).
- De tre lister for en ny `red_*`: `db-rls.sql`, `db-verify.sql` (c1/red_*-vagten), `db-migrations.sql`' ACL-blok.

### Fast regel for de andre writere

**En markeret række ændres kun af `red_ret_navneform_detalje` og af fortryd.** Bindingen gælder rækkens tekst og
markør, ikke det enkelte faktums kobling: redaktøren må flytte et faktum væk fra en markeret form (et eksplicit valg i
`red_flyt_fakta_sted`), og formen står uændret tilbage. Tilladte overgange:

| Før (detalje, markør) | Efter (detalje, markør) | Hvem |
|---|---|---|
| (D, `false`), D ikke `NULL` | (D′ eller `NULL`, `true`), D′ ≠ D | `red_ret_navneform_detalje` |
| (D, `true`), D ikke `NULL` | (D′ eller `NULL`, `true`), D′ ≠ D | `red_ret_navneform_detalje` |
| målform G (X, `false`) | (X, `true`), samme X, også `NULL` | sammenlægning, når kildeformen F er (X, `true`) |
| kildeform F (X, `true`) | slettet | sammenlægning, når G har samme X (markøren overføres til G) |
| enhver tilstand | snapshottets tilstand, via UPDATE, INSERT eller DELETE | fortryd (inkl. genskabelse af en markeret fjernelse eller rettelse) |
| (X, `false`) eksisterende | (Y, `true`), alle Y inkl. X og `NULL` | **aldrig** af importen (S9/genimport); importen skriver heller aldrig en markeret række |

Fortryd, der ville ændre markøren fra `true` til `false`, kræver force, hvis der findes en `change_event` på samme
række (`tabel`, `row_pk`) med højere `change_event.id` end sættets egen sidste hændelse på rækken, i et sæt, der
hverken er det sæt, der fortrydes, eller er fortrudt (redaktøren har truffet et nyere valg, også hvis det endte med
samme tekst). »Nyere« defineres ved hændelsens globale id, ikke ved `seq` (nulstilles pr. sæt) og ikke ved sættenes id
eller oprettelsestid, fordi et sæt kan være åbnet før og genbrugt efter (`begin_change_set`). Testes også med et allerede åbent sæt. Det generelle
mønster »rettet frem og tilbage til samme værdi« passerer ellers divergenstjekket overalt i fortryd; det er en kendt
rest uden for denne leverance.

Konkret:

- `red_sammenlaeg_sted`, når kildens form F lægges sammen med målets form G (samme normaliserede tekst): er F eller G
  markeret, skal `F.detalje IS NOT DISTINCT FROM G.detalje`, ellers `PLACE_DETALJE_KONFLIKT` med en hint, der siger,
  hvilken form der skal rettes (er den ene side en umarkeret form uden detalje, kan den ikke rettes med den nye writer;
  hinten siger da, at den markerede side skal fortrydes eller formerne ikke lægges sammen). Går det igennem, bliver G
  markeret, hvis F eller G var. Udfyldningen af G's tomme detalje sker aldrig, når G er markeret. Målformens 7b-vagt
  dækker også en ændring, hvor kun markøren skifter.
- `red_sammenlaeg_sted` (kildens navn som form på målet) og `red_flyt_fakta_sted` (målformen): er den eksisterende
  form markeret, må `p_detalje` kun være `NULL` eller lig formens detalje; ellers `PLACE_DETALJE_KONFLIKT`. En markeret
  form udfyldes aldrig.
- Importen (7b's S9, genimport) må aldrig skrive `detalje` eller `detalje_redaktion` på en markeret række, aldrig
  indsætte en række med markøren sat, aldrig slette en markeret række og aldrig udføre en `false → true`-overgang
  (heller ikke samtidig med en rettelse eller fjernelse af detaljen). Det er et acceptkrav for S9 og genimporten;
  besked sendes til 7b-sessionen (S9 er ikke bygget endnu). Triggeren håndhæver ikke, *hvem* der skriver (det ville
  være tilgang C); kontrakten håndhæves af writerne, testene og S9's acceptkrav. `supabase_load.R` er historisk og
  køres aldrig mod prod (CLAUDE.md).

### Fortryd og gamle snapshots

- `detalje_redaktion` står **ikke** i `skip_cols`: nye snapshots har den med, så fortryd af en rettelse genskaber
  både bogens detalje og `false` i én UPDATE (triggeren ser hele `NEW`-rækken på én gang).
- **Ældre snapshots mangler nøglen.** Divergenstjekket (Review 37 D2) sammenligner kun nøgler på begge sider, så et
  gammelt sæt kunne ellers slette eller overskrive en markeret række, hvis redaktøren har rettet detaljen tilbage til
  samme tekst. Regel i `red_fortryd_change_set` for `place_navneform`: en manglende `detalje_redaktion` i `foer`/`efter`
  tælles som `false`, både ved sammenligningen (en nuværende markør `true` mod et snapshot uden nøglen er en divergens)
  og ved genskabelsen (snapshottet suppleres med `false` før `_version_upsert_row`). Uden force afvises fortryd af et
  ældre sæt på en markeret række; med force genskabes bogens tilstand helt (detalje og `false`).
- Force kræver `p_force IS TRUE`; i dag slipper et eksplicit `p_force = NULL` forbi `IF NOT p_force` (rettes her).
- Måles i prod før DDL: antal `change_event`-snapshots for `place_navneform` (pr. op), og at ingen bryder den nye regel.
- Tests: gamle INSERT-, UPDATE- og DELETE-snapshots uden nøglen, herunder detalje rettet tilbage til samme tekst og
  markeret `NULL`; fortryd af rettelsen; `p_force = NULL`.

### Katalog, GDPR og 7b

- GDPR-kolonneregistret (`schema.sql` ~26082) får `detalje_redaktion` på `place_navneform`-linjen.
- Kolonne-grants: den nye kolonne gives **ikke** til anon/authenticated (verify-listen ~15558 er uændret).
- 7b: tabelklassen (`slettes`) er uændret; kolonnen er redaktionel, ikke cache (ingen linje i
  `creation_import_projektion()`). 7b hasher hele rækken minus cache, så en ny kolonne ændrer hashen for 7b-registrerede
  navneformer med et levende efterbillede. **Før-DDL-bevis:** antallet af sådanne efterbilleder er 0 (prod 10/12:
  `private.creation_import` tom). Er det ikke 0, stoppes DDL'en.
- `red_sted_navneformer` returnerer også `detalje_redaktion` (skærmen viser »rettet af redaktionen«).
- **Fase 4-værktøjerne** (`tools/steder-fase4/`: `foer.sql`, simulator, facit) kender ikke markøren og er pensioneret
  til nye kørsler efter DDL'en (fase 4 er kørt 12/12). Kvitteringen fra 12/12 kan stadig fortrydes via
  `red_fortryd_change_set`, som med reglen ovenfor afviser at røre en markeret række uden force.

### Migrationer og verify

- Den nye blok `steder-navneform-detalje` står sidst og tilføjer kolonnen, erstatter triggerfunktionen og triggeren,
  opdaterer `red_sammenlaeg_sted`, `red_flyt_fakta_sted`, `red_sted_navneformer` og `red_fortryd_change_set` og
  opretter writeren.
- **Fuld genkørsel** af `db-migrations.sql` sker kun på isolerede baser (CI, stand-in), der først bruges efter grøn
  slutverify; prod tager kun navngivne blokke. Fase 3-blokken geninstallerer den gamle trigger og kører sin dataassert,
  før den nye blok nås. Fase 3-blokkens dataassert undtager derfor markerede rækker fra **ordlydstjekket**, når
  kolonnen findes (kontrolleret via kataloget, så blokken stadig kører på en base uden kolonnen); tomhedstjekket gælder
  i begge grene. Mellem de to blokke skrives intet. Testes med gemt fri tekst og markeret `NULL`.
- **Opgraderingstests:** fase 3's enkeltbloktest og DDL-fortryd fastlåses til fase 3's egne referencefiler (som
  `test-steder-kontekst-upgrade.sh` gør), den nye blok testes separat fra en installeret fase 3-base, og begge blokke
  samlet sammenlignes med nutidens schema og verify.
- `db-verify.sql`: triggerens kolonneliste bliver `detalje,detalje_redaktion,navneform`; markørens type (`boolean`),
  default (`false`) og `NOT NULL` kontrolleres; ordlydsassertet undtager markerede rækker; writeren står på
  c1/red_*-listen.
- DDL-fortryd-runbook: afviser, hvis en række er markeret, eller et `change_event`-snapshot har nøglen
  `detalje_redaktion` (ellers kan historikken ikke genskabes under den gamle regel).

### Læk

Se »Tillidsmodel«. Skjulte fakta giver stadig ingen række i `fact_steddetalje`. Garantien er det, triggeren
kontrollerer: en umarkeret detalje står i **formens** ordlyd (ikke nødvendigvis i hvert koblet faktums egen kildetekst;
flyttewriteren kan med `p_detalje = NULL` koble et faktum til en form med en bogdetalje). En markeret detalje er
redaktørens stedtekst. Decisions-linjen fra 10/12 får en tilføjelse med netop den formulering.

## Leverance og prod

- Egen DB-PR med blokken `steder-navneform-detalje` sidst i `db-migrations.sql`, opgraderingstest fra prods commit,
  DDL-fortryd-runbook, generalprøve på frisk kopi, prod via projektejerens shell efter grøn CI og ja, `get_advisors`
  bagefter. Den præcise deploykommando (låsefil, før-fil, eksklusiv-fil og blokudsnit i én transaktion) står i
  `docs/runbooks/2026-12-12-steder-navneform-detalje.md`, som er autoritativ for ceremonien.
- Tests: rettelse, fjernelse, no-op, `PLACE_DETALJE_INGEN`, for lang, tom, 7b-lås, ikke-redaktør; ordlydsreglen stadig
  aktiv for umarkerede rækker; markøren kan ikke slås fra på en fri detalje; sammenlægning og flytning afviser at ændre
  eller udfylde en markeret række og lader ens detaljer gå igennem (markøren følger); flytning væk fra en markeret form
  efterlader formen uændret; fortryd af rettelsen; fortryd af ældre snapshots uden nøglen (se ovenfor); fuld genkørsel
  af migrationerne med markerede rækker; anon og et almindeligt medlem ser intet nyt (ingen ny kolonne, skjulte fakta
  giver ingen række).
- Første brug efter prod: redaktøren retter de to virkelige par fra fase 4.
- Web: opgave 13's web-PR får »Ret« og »Fjern« i navneformlisten (efter denne del i prod).

## Overladt til implementeringen

Beskrivelsesteksten i ændringssættet, fejltekstformuleringer, testfilernes opdeling og præcis placering i
`schema.sql` (i navneformblokken).
