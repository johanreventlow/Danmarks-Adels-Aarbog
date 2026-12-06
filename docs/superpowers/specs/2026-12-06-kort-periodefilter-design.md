# Kortets periodefilter — årstal på alle kortpunkter, vælger i web og mobil

> Projektejeren (PE) 6/12: valg A — periodefilteret og dets data nu, i web og mobil; resten af spor 4 i #652.
> Bygger på kortdesignet `docs/superpowers/specs/2026-12-02-kortvisning-design.md` (spor 4, »Periodevælger« og
> »Uden årstal«) og mobilkortets design `docs/superpowers/specs/2026-12-05-mobil-kort-design.md` (»Periodefilter«).
> Markering: **(PE)** = projektejerens afgørelse, **(D)** = mit valg, som PE kan rette.

## Hvorfor

Kortet skal kunne svare på »hvad skete der, og hvem ejede hvad, i en bestemt periode«: vælg 1700–1750 og se kun de
godser, der var ejet i perioden, og de begivenheder, der skete i den. I dag har kun fødsel, død og vielse et årstal på
kortpunktet; dåb og begravelse har intet, og godsernes ejerperioder hentes ikke. Et filter på de data ville skjule en
tredjedel af begivenhederne og alle godser — derfor bygges datadelen først (PE 5/12: ét rigtigt filter frem for et halvt).

## Mål

1. Alle kortpunkter får et **årsspænd** (fra–til), når kilderne giver et.
2. **Mobil:** pillen `Periode ▾` i kortets pillerække; **web:** en periodevælger på Slægtens kort (`OverviewMapView`).
3. Punkter uden årstal vises **dæmpet**, ikke skjult, når en periode er valgt **(PE, spor 4 valg 1)**.

## Ikke-mål

- Alt i #652: lagvælger, tegnene ✱ ⚭ †, samling pr. sted med tal, stedside `/sted/<id>`, personsidens minikort,
  slægtsfilter, webs dobbelte punkter for samme person.
- Ingen databaseændring, ingen datarettelse af de ca. 289 »s.å.«-datoer i evidenslaget, ingen ny RPC eller anon-grant.
- Periodevælgeren på webs besiddelseskort (`EstatesView`, `?visning=kort`) — kun Slægtens kort.
- Perioden står ikke i URL'en (robots, CLAUDE.md); den er komponenttilstand, som linjefilteret.

## Anti-mål (ville være en fejl, selv om det virker)

- Et gods eller en begivenhed forsvinder fra kortet, fordi årstallet mangler — de skal vises dæmpet.
- Et gættet år præsenteres som sikkert: et spænd fra en omtrentlig kilde (»ca.«, ejerens levetid) skal kunne ses som
  omtrentligt (invariant 5 og 7).
- Datoer for personer, som læseren ikke må se, hentes eller vises (invariant 8): kun fakta, `buildGeo` gør til punkter.

## Tal (prod 6/12, alle fakta med sted)

| Punkter | I alt | Dato i valgt påstand | Kun tekst (»s.å.« o.l.) | Ingen dato |
|---|---|---|---|---|
| Fødsel | 532 | 529 | – | 3 |
| Død | 534 | 523 | – | 11 |
| Vielse | 292 | 291 | – | 1 |
| Dåb | 229 | 65 | 158 | 6 |
| Begravelse/bisættelse | 291 | 29 | 130 | 132 |

Ejerskaber (person → gods, rolle `ejer`/`medejer`/`panthaver`): 792, heraf 503 med læst periode
(`relation.ejerperiode_*`, spor 3): `until_event` 192, `closed` 125, `floruit` 110, `open_start` 47, `open_end` 29.
289 uden periode. Godser med ejere: 269; 228 har mindst én ejerperiode, 41 ingen. Anon kan læse
`relation.ejerperiode_*`, `fact.id`, `conclusion.valgt_assertion_id` og `assertion.date_raw` (målt 6/12).

## Fremgangsmåder

1. **Alt i appen (valgt, kortdesignet 2/12 »Mellemvejen«, og D).** Datoerne hentes ad de eksisterende læseveje
   (`fact` → `conclusion` → valgt `assertion`; `relation.ejerperiode_*`), fortolkes i `@daa/core` og lægges på
   kortpunktet. Ingen DB-ændring.
2. **Ret »s.å.«-datoerne i databasen først** (`red_ret_datolaesning`-vejen). Rigtigst i evidenslaget, men en
   prod-datarettelse med generalprøve; personsiden løser i dag samme problem ved læsning. Fravalgt nu.
3. **Ny anon-RPC »kortpunkter med år«.** Skalerer, men kræver decisions-linje, `c1`-liste og inputlofter. Fravalgt;
   kan komme med #622's server-side hentning.

## Design

### Datamodel (`@daa/core`)

- `GeoPoint` får `aar: AarSpaend[]` og `aarOmtrentlig: boolean` **(D)**:
  `type AarSpaend = { fra: number | null; til: number | null }` (helår; `null` = åben ende). Tom liste = uden årstal.
  - **Begivenhed:** højst ét spænd.
  - **Gods:** ét spænd pr. ejerskab, så »ejet 1520–1561 og igen 1667–1668« ikke bliver til 1520–1668.
  - `year` bevares uændret (bruges af eksisterende flader).
- `buildGeo` får to valgfrie input: `begivenhedsDatoer` (fact-id → `{ date_min, date_max, date_raw }`) og
  `ejerskaber` (ejerskabsrelationer med `ejerperiode_*`). Uden dem opfører den sig som i dag (bagudkompatibel; tests og
  offline-seed).
- **Begivenheders spænd:**
  - Fødsel/død: personens `born`/`died` (som i dag) → `{ fra: år, til: år }`.
  - Vielse: `union.year` (som i dag).
  - Dåb, begravelse, bisættelse: den valgte påstands `date_min`/`date_max` → årene. Har påstanden kun tekst, opløses
    den med `oploesRelativDato` (`relativeDates.ts`) mod referencen **dåb ← fødsel, begravelse/bisættelse ← død**,
    samme regel som `editionFacts.ts` (omkring linje 557). Kan teksten ikke opløses sikkert, er punktet uden årstal.
  - `aarOmtrentlig` = påstanden er »ca.«/`about`/`between` med forskellige år, eller usikker (`date_certainty`).
  - Omstridt konklusion: den valgte påstands dato bruges, og punktet er omtrentligt (kortdesignet 2/12, invariant 7).
- **Godsers spænd, pr. ejerskab (spor 3's typer):**
  - `closed`, `floruit`: `fra` = startårets tidligste, `til` = slutårets seneste.
  - `until_event` (»1667-†«): `til` = ejerens dødsår; ukendt → åben.
  - `open_start` (»-1421«): `fra` = ejerens fødselsår; ukendt → åben.
  - `open_end` (»1716-«): `til` = ejerens dødsår; ukendt → åben.
  - **Ingen periode (289 ejerskaber) — PE 6/12:** ejerens levetid `{ fra: født, til: død }` som yderramme, og
    `aarOmtrentlig = true`. Kender man hverken fødsels- eller dødsår, giver ejerskabet intet spænd.
  - Kun synlige ejere (samme personopslag som `buildGeo`) tæller; en usynlig ejer giver hverken spænd eller tal.
  - Et sammenlagt gods (`aux.estateById`) samler ejerskaberne under det overlevende gods, som linjefilteret gør.

### Filter (`@daa/core`, delt af web og mobil)

- `type Periode = { fra: number; til: number }` (helår, inklusive).
- `periodeStatus(punkt, periode): 'inde' | 'ude' | 'uden-aar'`: `inde`, når mindst ét spænd overlapper perioden
  (åben ende overlapper alt i den retning), `ude` ellers, `uden-aar` ved tom liste.
- Erstatter `filterByYearRange` (bruges ingen steder i appen; fjernes med sine tests).
- Med »Vis også dem uden årstal« slået fra skjules `uden-aar`; ellers vises de dæmpet.

### Hentning (web `web/src/data/model.ts` `loadGeo`, mobil `mobile/src/data/load.ts` `loadGeo`)

- Fakta hentes med `id` (i dag uden).
- **Datoer:** kun for fakta, der bliver punkter for synlige personer, af typen dåb, begravelse eller bisættelse
  (ca. 520): `conclusion` (status `afklaret`/`omstridt`) → `assertion` (`id,date_min,date_max,date_qualifier,
  date_certainty,date_raw`), i bidder à højst 200 id'er (gæsteloftet 3 s; mønster `mobile/src/data/vielser.ts`).
- **Ejerskaber:** `relation` med `subjekt_type='person'`, `objekt_type='estate'`, rolle `ejer`/`medejer`/`panthaver`,
  kolonnerne `subjekt_id,objekt_id,ejerperiode_start_min,ejerperiode_start_max,ejerperiode_end_min,
  ejerperiode_end_max,ejerperiode_type`.
- **Tolerant:** fejler dato- eller ejerskabshentningen, bygges kortet som i dag (punkter uden spænd = uden årstal), og
  der logges en advarsel. Kortet fejler ikke af den grund.
- Byggeren måler den samlede ekstra ventetid som anon mod prod og skriver tallet i PR'en.

### Mobil

- `KortFiltre` får `periode: Periode | null` (standard `null`) og `visUdenAar: boolean` (standard `true`).
- **Pillen** `Periode ▾` står efter `Linje ▾`; med valgt periode `1700–1750 ×` (× fjerner, samme mønster og trykmål som
  linjepillen, 32 pt synlig, ≥ 44 pt trykflade).
- **Arket** (samme stil som `LinjeArk`): overskrift »Periode«; fra og til i 10-års trin mellem første og sidste
  årti, der findes i data; genveje pr. århundrede, der findes i data (»1500-tallet« = 1500–1599); afkrydsning »Vis også
  dem uden årstal (N)«; knappen »Vis periode«; »Hele perioden« nulstiller. `til` kan ikke vælges før `fra`.
- **Kortet:** `uden-aar`-punkter tegnes dæmpet (gråt tegn, lavere opacitet) via et felt i punktets GeoJSON-egenskaber;
  klynger tæller kun ikke-dæmpede **(D)**.
- **Arket for et sted:** ved valgt periode får en begivenhed eller et ejerskab uden årstal etiketten »uden årstal«, og
  et ejerskab, der kun er med på ejerens levetid, får »periode omtrentlig«.
- **Forklaringen under pillerne** (fra linjefilteret) nævner perioden: »1700–1750 · 42 steder, heraf 9 godser«.
- Identitetsskift nulstiller perioden som de øvrige filtre. Slægtens kort får samme pille.

### Web (Slægtens kort, `OverviewMapView`)

- Periodevælger ved siden af linjeknapperne: to valglister (fra/til, 10-års trin), knapper pr. århundrede, »Hele
  perioden«, afkrydsning »Vis også dem uden årstal (N)«.
- Tekstlinjen over kortet nævner perioden og antallet (som i dag for linjen).
- `GeoMap` tegner `uden-aar`-punkter dæmpet (samme regel som mobil).
- Godsets og stedets boks ved klik: »uden årstal« / »periode omtrentlig« som på mobil.

## Begrænsninger

- Invarianter 4 (spændene er en læse-projektion; intet skrives), 5 (fuzzy spænd), 7 (omtrentlig vises), 8 (kun
  synlige personers datoer og ejerskaber).
- Ingen ny ekstern kilde → ingen CSP-ændring.
- Web-PR'en rammer prod ved merge: Vercel-preview og lokal e2e før merge (CLAUDE.md).
- Fælles designværdier: dæmpningens farve/opacitet fra `packages/theme`/`tokens.ts`, ingen nye rå farver.

## Opdeling

1. **PR 1 — data og web:** `@daa/core` (spænd, `periodeStatus`), begge `loadGeo`, web-vælgeren og dæmpning i `GeoMap`.
   Mobilen får data, men intet nyt synligt (punkterne har spænd; ingen pille endnu). Preview + e2e.
2. **PR 2 — mobil:** pillen, arket, dæmpning i `daaKortHtml.ts`, etiketter i stedets ark. Telefontest.

## Til byggeren

- Præcis parsing af `date_min`/`date_max` til år og af »omtrentlig« ud fra `date_qualifier`/`date_certainty`.
- Hvordan referenceteksten til `oploesRelativDato` findes (fødslens/dødens påstand eller personens visningsfelt) —
  samme kilde som personsiden, så de to aldrig er uenige.
- Valglisternes præcise grænser (første/sidste årti i data) og tekst for et spænd med åben ende i boksen.
