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

**Hvad læseren ser i dag (målt 10/12).** Stedets navn når kun læseren gennem kortet og livsrejsen
(`packages/core/src/buildGeo.ts` → `geoSelectors.lifeJourney`; web `PersonSide.tsx` »Livsrejse«, mobil
`app/person/[id].tsx`). Faktumteksten (`public_person_facts`) har intet sted, og `citation_label` er kun en
sidehenvisning. Efter en sammenlægning ville livsrejsen altså vise »Slesvig Domkirke« uden »koret« — detaljen fandtes
kun i det sammenlagte steds navn. Derfor skal detaljen gemmes et sted, der overlever sammenlægningen.

## Projektejerens valg (10/12)

- **Detaljen bor på navneformen**, ikke som kolonne på `fact`. `fact` har en bevidst regel om ingen ekstra kolonner
  (`schema.sql` ved `CREATE TABLE fact`, invariant 2).
- **Huse og palæer får ingen adresse i navnet**; byen er forælder, adressen læses i konteksten (»Brugt af«).
- **#332/#334** (to »Reventlowske palæer« under København): uafklaret, begge beholdes (issue #686).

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
  sammenpresset (samme funktion som `sted_kerneord`'s forbehandling, én implementering i `private`).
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
- **Læseadgang:** livsrejsen læses i dag som anon via REST (`web/src/data/model.ts` `fact`-select). Den nye læsning
  sker gennem en **anon-RPC** frem for tabel-grants: `public_fakta_stedform(p_fact_ids bigint[])` → (`fact_id`,
  `detalje`), med `cardinality`-loft og kun fakta, som anon må se (samme synlighedsregel som `fact`: levende/private
  personers fakta udelades). Kræver en decisions-linje (ny anon-grant) og plads på c1-listen. `place_navneform` får
  ingen anon-adgang (redaktørens og importens opslag).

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
5. **Koordinat:** `p_til` beholder sin; mangler den og har `p_fra` en, overtages `p_fra`'s (lat, lon, kilde, sikkerhed,
   QID). Har begge forskellige, beholdes `p_til`'s og svaret melder `koordinat: 'konflikt'`.
6. `p_fra` slettes; `trg_place_slet_i_brug` (udskudt) bevidner, at intet peger på det mere.
7. Svar: `{flyttet_fakta, flyttet_godser, flyttet_boern, flyttet_maerker, navneformer, koordinat}`.

Gamle sted-id'er i URL'er: web har ingen `/sted/:id`-rute (målt 10/12); kortredaktørens valg nulstilles ved 404.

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
- Anon: `public_fakta_stedform` lækker 0 levende; loft afviser > grænsen med `22023`.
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
