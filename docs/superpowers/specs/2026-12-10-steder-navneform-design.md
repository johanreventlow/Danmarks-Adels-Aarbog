# Steder: navneformer, sammenlægning og flytning af fakta (#602, steder fase 3) — design

Dato: 2026-12-10. Udkast. Bygger på steder fase 1 (»Brugt af«, `red_sted_brug`, `docs/database-current-state.md` §92) og
fase 2 (prøvearket, projektejerens godkendelse af 328/328 forslag 10/12; arket ligger uden for repoet, fordi det rummer
bogens ordlyd pr. faktum). Planen: `~/.claude/plans/…284b91db….md` fase 3.

Reviewbudget: 1 Codex-runde på denne spec + 1 på diff'en; Opus afvejer fundene; +1 runde kun ved HØJ.

## Roadmap-kobling (adgangskravene i `roadmap.md`)

1. **Mål:** #602 kortredaktøren (sideløbende spor med egne beslutninger 2026-12-07); leverer samtidig opslagsgrundlaget,
   som 7b's S9 (`lookup_resolve`, L3) skal slå op i (spec 2026-12-01 §S9: »opslag på **alle** gemte navneformer«).
2. **Værdikædeled:** opslagsposter (steder) — identitetsafklaring af stedsangivelser.
3. **Leverancetype:** generel (ingen udgaveprofil, ingen editionsnavngiven overflade).
4. **Værdi:** redaktøren kan rydde op i 1.077 steder (31 dubletgrupper, 21 relative henvisninger, mange navne med
   kreds/herred/adresse i navnet) uden udvikler; læseren ser ét sted pr. kirke/by på kortet og i livsrejsen, med bogens
   detalje bevaret.
5. **Færdigbevis:** writerne i prod (§-afsnit), fortryd-test pr. writer grøn, og fase 4's kørsel af de godkendte forslag
   på en prod-kopi med grøn `db-verify` før prod.
6. **Erstatter:** loaderens »ét sted pr. rå streng« og manuelle SQL-rettelser af `place`.

## Hvorfor

Loaderen oprettede ét `place` pr. rå stedstreng. Prod 10/12: 1.077 steder. Kirker findes både som kirken og som
»koret i …«, »Det Kielmannseckske Gravkapel i …«, »gravkrypt i …«; byer som »Kbhvn.«, »i Kbhvn.«, »Kbhvn. (S)«; sogne
med kreds i navnet. Projektejeren har godkendt 328 forslag (fase 2) og valgt princippet **»kirken er stedet«**: alle
kirkedele lægges sammen med kirken, slægtsgravsteder med kirkegården, og bogens detalje bevares pr. faktum.

**Hvad læseren ser i dag (målt 10/12).** Faktumlinjen (`public_person_facts`) viser `vaerdi_tekst`/`date_raw` og ingen
stedkolonne; for de fleste begravelser er det kun datoen (»bisat 29. juni s.å.«), men enkelte fakta har stedets ordlyd i
`vaerdi_tekst` (fx fakta 2171 »Det Holsteinske Kapel i Ørslev Kirke«), og dem ændrer sammenlægningen ikke.
`citation_label` er kun en sidehenvisning. Stedets *navn* når læseren gennem kortet og livsrejsen
(`packages/core/src/buildGeo.ts` → `geoSelectors.lifeJourney`; web `PersonSide.tsx` »Livsrejse«, mobil
`app/person/[id].tsx`), og kun når stedet har en effektiv koordinat (17 af de 23 kirke-/kirkegårdsmål har punkt).
Efter en sammenlægning ville livsrejsen vise »Slesvig Domkirke« uden »koret«. Derfor skal detaljen gemmes et sted, der
overlever sammenlægningen. (Øvrige læsere — `DetailPanel.tsx`, `Folgesvend.tsx`, mobilens skærme — gennemgås i planen.)

## Projektejerens valg (10/12)

- **Detaljen vises i livsrejsen og på kortet** (punktets navn »Slesvig Domkirke (koret)«), ikke i faktumlinjen. For
  kirker uden koordinat ses den først, når kirken placeres.
- **Detaljen bor på navneformen**, ikke som kolonne på `fact`. `fact` har en bevidst regel om ingen ekstra kolonner
  (`schema.sql` ved `CREATE TABLE fact`, invariant 2).
- **Huse og palæer får ingen adresse i navnet**; byen er forælder, adressen læses i konteksten (»Brugt af«).
- **#332/#334** (to »Reventlowske palæer« under København): uafklaret, begge beholdes (issue #686).

## Ikke-mål

- **Sted i faktumlinjen** (»Bisat 29. juni 1700 · Slesvig Domkirke (koret)«): issue #687, efter fase 4, så læseren ikke
  ser rå stednavne. Genbruger detaljen herfra og en regel mod gentagelse (mønster `staarITeksten`).
- Geokodning (spor 2/#659), opdeling af »flere steder«-fakta, og faktumopgaverne i #686.

## Invariant 1 (decisions-linje)

At flytte et faktums `sted_id` — ved sammenlægning eller flytning — er **identitetsafklaring af en opslagspost**, ikke en
ny påstand: påstanden (kildens udsagn) og citatet er uændrede; kun hvilket `place` stedsangivelsen peger på, afklares.
Bogens ordlyd bevares i citatet og som navneform (med detalje). Ændringen står i et ændringssæt og kan fortrydes.

## Vokabular

- **`relativ_henvisning` tilføjes til `place_type`** (findes ikke i dag; `trg_place_domaene` ville afvise fase 2's
  forslag). Steder af typen kan ikke være forælder, sammenlægges eller få navneform; deres fakta flyttes pr. faktum.
  Et relativt sted, hvis fakta alle er flyttet, slettes af `red_flyt_fakta_sted` i samme kald; uafklarede bliver stående.

## Datamodel

### `place_navneform` — stedets kendte navneformer

| Kolonne | Type | Betydning |
|---|---|---|
| `id` | bigint identity PK | |
| `place_id` | bigint NOT NULL → `place(id)` ON DELETE CASCADE | stedet formen betegner |
| `navneform` | text NOT NULL | bogens/kildens ordlyd, fx »koret i Slesvig Domkirke« |
| `detalje` | text NULL | kort præcisering ud over stedet, fx »koret«, »Det Kielmannseckske Gravkapel« |
| `oprindelse` | text NOT NULL CHECK IN (`import`, `redaktion`) | |

- **Unik pr. (`place_id`, normaliseret form)**, ikke globalt: godkendte steder deler navn (Sandby Sogn 433/435,
  Bornhöved Sogn 399/415, Gottesgabe ×3). Normalisering: `lower`, blød bindestreg/linjeskift fjernet, mellemrum
  sammenpresset, `btrim`; én ny implementering i `private` (`stedform_norm`). **`sted_kerneord` genbruges ikke:** den er
  bevidst tabsgivende (fjerner præposition og skærer ved første komma/semikolon/parentes, så »Sandby S., Tybjerg H.« og
  »Sandby S., Lolland Sønder H.« bliver ens) — rigtig til tekstopslag, forkert til unikhed.
- **Backfill:** hvert steds nuværende `navn` → én navneform med `oprindelse='import'`, `detalje` NULL.
- 7b S9 slår op på normaliseret form på tværs af steder: ét sted → bind; flere steder → redaktørkø (som spec §S9).

### `fact_stedform` — hvilken navneform et faktum blev angivet med

| Kolonne | Type | Betydning |
|---|---|---|
| `fact_id` | bigint PK → `fact(id)` ON DELETE CASCADE | |
| `navneform_id` | bigint NOT NULL → `place_navneform(id)` | |

- Invariant (trigger, udskudt til commit): navneformens `place_id` = faktummets `sted_id`. Flyttes et faktum uden ny
  form, slettes koblingen af writeren i samme transaktion.
- Kun fakta, hvis stedsangivelse afviger fra stedets navn, får en række (de sammenlagte og flyttede). Ingen backfill.
- **Læsning:** livsrejsen/kortpunktet for et faktum viser `place.navn` + `(detalje)` når koblingens navneform har en
  detalje. Det kræver, at `buildGeo` får `fact_id → detalje` (nyt felt på geo-punktet, ikke ny navngivning af stedet).

### Fælles for begge tabeller

- Klassificeres i `private.creation_import_tabelklasse()`, får `trg_creation_import` + TRUNCATE-vagten (CLAUDE.md,
  7b L0). Ingen afledte kolonner.
- Versioneres (`version_pk_registry`, `pk_cols={id}` / `{fact_id}`, ingen `skip_cols`) og fortrydes med ændringssættet.
- **Læseadgang:** web (`web/src/data/model.ts:190`) og mobil bulk-loader alle fakta med sted som anon via REST, så et
  id-array-RPC passer ikke. Læsningen følger loaderen: `fact_stedform` læses i samme bulk som `fact`, med RLS, der
  **genbruger `fact`'s egen synlighedsregel** (politik med `EXISTS` mod `fact`, så også familiers vielsesfakta følger
  reglen), og kun kolonnerne `fact_id` + detaljen via et view/join til `place_navneform.detalje`. Den præcise form
  (view vs. to tabel-selects) afgøres i planen ud fra web- og mobilloaderen. Ny anon-læsning kræver en decisions-linje;
  RLS verificeres som anon (0 levende). `place_navneform` i øvrigt: ingen anon-adgang ud over detaljen.
- **Nyt FK-barn af `fact`:** personsletning (`red_slet_person_helt`), `red_slet_oplysning` og deres lukkede lister over
  tabeller skal tage `fact_stedform` med (CASCADE dækker databasen, men sletteplanerne og deres tests skal kende den).

## Writere

Alle: `current_rolle()='redaktion'`, `pg_advisory_xact_lock_shared('daa-fortryd-slet')`, afvis 7b-låste rækker
(`private.kortred_7b_aaben`), ét ændringssæt pr. kald (operation `steder`), på de **tre lister** (`db-rls.sql`,
`db-verify.sql`, ACL-blokken i `db-migrations.sql`).

| Writer | Gør | Afviser |
|---|---|---|
| `red_ret_sted(p_id, p_navn, p_type, p_parent_id)` | Omdøb/type/forælder. Det gamle navn gemmes som navneform (`redaktion`), hvis det ikke findes. | cyklus (eksisterende trigger), `relativ_henvisning` som forælder, tomt navn |
| `red_opret_sted(p_navn, p_type, p_parent_id)` | Opretter; **findes et sted med samme normaliserede navn under samme forælder, returneres det** (`{id, ny:false}`) i stedet for en dublet. Generaliserer `opret_godssted`. | ugyldig type |
| `red_sammenlaeg_sted(p_fra, p_til, p_detalje text DEFAULT NULL)` | Se nedenfor. | samme sted, et af dem `relativ_henvisning`, `p_til` er efterkommer af `p_fra`, 7b-lås |
| `red_flyt_fakta_sted(p_fact_ids bigint[], p_til, p_navneform text DEFAULT NULL, p_detalje text DEFAULT NULL)` | Flytter fakta (fx s.st. pr. faktum, »flere steder«). Med `p_navneform`: opret/genbrug navneform på `p_til` og kobl fakta til den. | `cardinality > 200`, mål `relativ_henvisning`, ukendte fakta-id'er |

### `red_sammenlaeg_sted` i detaljer

Mønster: `red_sammenlaeg_estate` (låserækkefølge efter id, forud-tjek med fejlkoder, ét ændringssæt).

1. Lås begge `place`-rækker i id-orden.
2. `p_fra`'s navneformer flyttes til `p_til` (sammenfaldende normaliseret form → behold `p_til`'s, flyt koblinger). Hvis
   `p_fra`'s eget navn ikke allerede er en navneform, oprettes den med `detalje = p_detalje`.
3. Alle `fact` med `sted_id = p_fra` får `sted_id = p_til` og en `fact_stedform`-række til `p_fra`'s navneform, når den
   har en detalje (ellers ingen række: »Kbhvn.« → København behøver ingen).
4. Øvrige henvisninger omhænges: `estate.sted_id`, `estate.godssted_id` (respekterer `trg_estate_godssted`: et område
   kan ikke være godssted → fejl), `place.parent_id` (børn får ny forælder), de polymorfe par i
   `private.place_henvisning_par()`, og `[[place:ID|…]]`-mærker i `story.titel/tekst` og `entity_description.tekst`.
5. **Koordinat og QID — writeren overtager aldrig** (beslutningerne 2026-12-07: koordinater skrives kun gennem spor 2's
   kerne; et QID forsvinder aldrig som bivirkning). `p_til` beholder sine. Har `p_fra` et punkt eller QID, som `p_til`
   mangler, **afvises** sammenlægningen (`PLACE_PLACER_MAAL_FOERST`): redaktøren placerer målet først. Har begge
   forskellige QID'er, afvises den (`PLACE_QID_KONFLIKT`). Har begge forskellige punkter, beholdes `p_til`'s, og svaret
   melder afstanden. *Målt 10/12 på de 106 godkendte par:* 0 QID-konflikter, 0 tilfælde hvor punkt eller QID skulle
   overtages, 11 punktforskelle, alle ≤ 0,3 km. Afvisningsreglen rammer altså ingen af fase 4's par, og overtagelse
   bygges ikke. `wikidata_qid` er ikke unik (15 QID'er deles af flere steder, intet unikt indeks); sammenlægningen
   reducerer dem.
6. `p_fra` slettes; `trg_place_slet_i_brug` (udskudt) bevidner, at intet peger på det mere.
7. Svar: `{flyttet_fakta, flyttet_godser, flyttet_boern, flyttet_maerker, navneformer, koordinat}`.

Gamle sted-id'er i URL'er: en søgning i `web/src` fandt ingen `/sted/:id`-rute; mobil og deep links tjekkes i planen.

**Fortryd efter sletning (målt 10/12).** Fase 4 sletter 119 steder (106 sammenlægninger + 13 helt afklarede relative).
Ældre ændringssæt med snapshots af dem: `place` 44 hændelser i 43 sæt (`kort_spor2` INSERT 4 / UPDATE 30,
`kortredaktoer` UPDATE 10), `estate` 17 (`kort_spor2` 9, `red_saet_estate` 8), `fact` 0. Fortrydes et sådant sæt
bagefter, ser `red_fortryd_change_set`'s divergenstjek, at rækken er væk eller peger andetsteds, og afviser
(»nyere ændring rører …, brug force«). Standarden er altså sikker: intet sted genopstår stille. Med `force` ville en
UPDATE-inverse kunne genskabe et slettet sted; det dokumenteres i runbooken og testes (fortryd af et ældre
`kort_spor2`-sæt efter sammenlægning → afvist uden force).

**Kendt rest fra #602:** `red_sammenlaeg_estate` tager ikke `godssted_id` med (decisions, kortvisning spor 2). Løses i
samme PR, da `red_sammenlaeg_sted` alligevel omhænger `estate.godssted_id`.

## UI (StedDetalje i Redaktion → Steder)

- Omdøb / type / forælder (`red_ret_sted`), med teksten »Det gamle navn gemmes som navneform«.
- »Læg sammen med …«: `StedSoeg.tsx` som målvælger, begge steders »Brugt af« side om side, valgfrit felt »Detalje (vises
  på personen)« forudfyldt med den del af navnet, der ikke er målets navn. Teksten siger: bogens ordlyd bevares, og
  sammenlægningen kan fortrydes.
- Afkrydsning pr. faktum i »Brugt af« + »Flyt valgte til …« (`red_flyt_fakta_sted`).
- Navneformer vises som en liste under stedet.

## Fase 4 — kørsel af de godkendte forslag (designkrav, bygges efter fase 3)

Runneren læser `afgoerelser-…-v2.json` (hash-bundet) + `samlet.json` (detaljer) og kalder writerne som redaktør.
Faste opløsningsregler, vist i en tør kørsel og godkendt **én gang** før skrivning:

1. **Nye steder:** samme normaliserede navn + forælder = ét sted (`red_opret_sted` returnerer det eksisterende). Et nyt
   sted, hvis navn et omdøbt eksisterende sted får (fx »Rendsborg-Egernførde Kreis« / #404), bindes til det.
2. **Forælder kun med navn** (#755 »Kiel«, #357 »Møgeltønder«) slås op; entydigt → bind, ellers stop.
3. **Sammenlægningskæder** (377 → 12 → 23; #854's mål 768 → 193) følges til endemålet; kørselsrækkefølgen er
   topologisk.
4. **`behold` med andet `rent_navn`** (#73) behandles som omdøbning, vist særskilt.
5. **`tjek_idnavn.py`** og en levende-tælling (0) kører før den tørre kørsel.

## Test

- SQL: pr. writer positiv sti, hver fejlkode, fortryd (ændringssættet tilbage til før-billedet inkl. navneformer og
  koblinger), 7b-lås, `trg_place_slet_i_brug`, og `fact_stedform`-invarianten.
- Opgraderingstest fra prods commit (`test-steder-navneform-upgrade.sh`), backfill-tælling = antal steder.
- Anon: detaljelæsningen lækker 0 levende (også familiefakta).
- Web/mobil: livsrejsen viser »Kirke (detalje)«; paritetstesten fanger det nye kald i begge apps.

## Rækkefølge og koordinering

DDL-blok `steder-navneform` sidst i `db-migrations.sql` → CI grøn → generalprøve på prod-kopi → prod efter ja → merge
(aldrig merge før DDL). 7b-sessionen får tabelformen, når denne spec er godkendt (S9 skal slå op i
`place_navneform`; begge spor tilføjer blokke til `db-migrations.sql`). Mobil: læsningen følger med i samme PR;
redigerings-UI på mobil i #664.

## Åbne punkter

- Skal `place_navneform` også få formerne fra fakta, der *ikke* sammenlægges, ud fra citaterne (rigere S9-opslag)?
  Foreslået: nej i fase 3; S9 tilføjer former, når den binder.
- Navn på operationen i ændringssættet (`steder` foreslået).
