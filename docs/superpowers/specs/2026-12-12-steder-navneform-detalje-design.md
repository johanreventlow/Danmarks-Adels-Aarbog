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
3. Ét ændringssæt pr. rettelse, kan fortrydes; fortryd af fortrydelsen genskaber rettelsen.
4. Bogens detaljer er uændret beskyttet af ordlydsreglen.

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

- Returnerer `{id, place_id, detalje, detalje_redaktion, antal_fakta}`.
- `p_detalje` normaliseres med `nullif(btrim(p_detalje), '')`; `NULL` = fjern.
- Låse og vagter i `red_ret_sted`'s rækkefølge: `current_rolle() = 'redaktion'` → `private.steder_isolation_vagt` →
  `daa-fortryd-slet` delt → `private.steder_struktur_laas()` → formens række `FOR NO KEY UPDATE`.
- Fejl: `Kun redaktion`; `PLACE_NAVNEFORM_UKENDT` (P0002); `PLACE_DETALJE_INGEN` (22023): formen har ingen detalje
  (tilføjelse understøttes ikke; gælder også en markeret form uden detalje); `PLACE_DETALJE_FOR_LANG` (22023) over
  200 tegn; `PLACE_DETALJE_TOM` (fra triggeren, 23514); `PLACE_7B_LAAST` (55000) for formen.
- Uændret detalje (`IS NOT DISTINCT FROM`, eksakt sammenligning): intet ændringssæt, markøren røres ikke.
- Ellers: `begin_change_set('steder', <beskrivelse med formens og stedets id>, 'place', place_id)`, så
  `UPDATE … SET detalje = v_detalje, detalje_redaktion = true`.
- Skærmen viser »gælder N begivenheder« fra `antal_fakta` (tæller også skjulte fakta, som i `red_sted_navneformer`).
- De tre lister for en ny `red_*`: `db-rls.sql`, `db-verify.sql` (c1/red_*-vagten), `db-migrations.sql`' ACL-blok.

### Fast regel for de andre writere

**En markeret række ændres kun af `red_ret_navneform_detalje` og af fortryd.** Konkret:

- `red_sammenlaeg_sted`, når kildens form F lægges sammen med målets form G (samme normaliserede tekst): er F eller G
  markeret, skal `F.detalje IS NOT DISTINCT FROM G.detalje`, ellers `PLACE_DETALJE_KONFLIKT` med en hint om at rette
  detaljen først. Går det igennem, bliver G markeret, hvis F eller G var. Udfyldningen af G's tomme detalje sker aldrig,
  når G er markeret.
- `red_sammenlaeg_sted` (kildens navn som form på målet) og `red_flyt_fakta_sted` (målformen): er den eksisterende
  form markeret, må `p_detalje` kun være `NULL` eller lig formens detalje; ellers `PLACE_DETALJE_KONFLIKT`. En markeret
  form udfyldes aldrig.
- Importen (7b's S9, genimport) må aldrig skrive `detalje` eller `detalje_redaktion` på en markeret række. Besked
  sendes til 7b-sessionen (S9 er ikke bygget endnu).

### Fortryd og gamle snapshots

- `detalje_redaktion` står **ikke** i `skip_cols`: nye snapshots har den med, så fortryd af en rettelse genskaber
  både bogens detalje og `false`, og fortryd af fortrydelsen genskaber rettelsen og `true` i samme UPDATE.
- Ældre snapshots (fase 3 og 4) mangler nøglen. `_version_upsert_row` skriver kun snapshottets nøgler, så en
  UPDATE-genskabelse beholder rækkens nuværende markør, og en DELETE-genskabelse giver standardværdien `false`. Alle
  ældre snapshots har bestået ordlydsreglen, så de genskabes uden fejl. Fortryd af et ældre sæt på en række, redaktøren
  siden har rettet, afvises af divergenstjekket (detaljen er ændret); kun force genskaber bogens detalje, og så forbliver
  rækken markeret (harmløst: en markeret bogdetalje).
- Måles i prod før DDL: antal `change_event`-snapshots for `place_navneform`, og at ingen af dem bryder den nye regel.

### Katalog, GDPR og 7b

- GDPR-kolonneregistret (`schema.sql` ~26082) får `detalje_redaktion` på `place_navneform`-linjen.
- Kolonne-grants: den nye kolonne gives **ikke** til anon/authenticated (verify-listen ~15558 er uændret).
- 7b: tabelklassen (`slettes`) er uændret; kolonnen er redaktionel, ikke cache (ingen linje i
  `creation_import_projektion()`). Implementeringen kontrollerer, at verify-enheden `creation-import-l0` og
  katalogvagten er grønne med den nye kolonne.
- `red_sted_navneformer` returnerer også `detalje_redaktion` (skærmen viser »rettet af redaktionen«).
- `tools/steder-fase4/foer.sql` og `fortryd.py` vælger kolonner eksplicit og påvirkes ikke.

### Læk

Redaktørens tekst er stedets data og vises ved alle synlige fakta på formen, som enhver detalje i dag. Skjulte fakta
giver stadig ingen række i `fact_steddetalje`. Skærmen siger »Detaljen beskriver stedet, ikke personen«. Garantien
»detaljen stammer fra bogens tekst for netop formens fakta« gælder nu kun umarkerede rækker; decisions-linjen fra 10/12
får en tilføjelse herom.

## Leverance og prod

- Egen DB-PR med blokken `steder-navneform-detalje` sidst i `db-migrations.sql`, opgraderingstest fra prods commit,
  DDL-fortryd-runbook, generalprøve på frisk kopi, prod via projektejerens shell efter grøn CI og ja, `get_advisors`
  bagefter.
- Tests: rettelse, fjernelse, no-op, `PLACE_DETALJE_INGEN`, for lang, tom, 7b-lås, ikke-redaktør; ordlydsreglen stadig
  aktiv for umarkerede rækker; markøren kan ikke slås fra på en fri detalje; sammenlægning og flytning afviser at ændre
  eller udfylde en markeret række og lader ens detaljer gå igennem (markøren følger); fortryd og fortryd af fortrydelsen;
  fortryd af et ældre snapshot uden nøglen; anon ser intet nyt.
- Første brug efter prod: redaktøren retter de to virkelige par fra fase 4.
- Web: opgave 13's web-PR får »Ret« og »Fjern« i navneformlisten (efter denne del i prod).

## Overladt til implementeringen

Beskrivelsesteksten i ændringssættet, fejltekstformuleringer, testfilernes opdeling og præcis placering i
`schema.sql` (i navneformblokken).
