# Kortvisning spor 3: ejerperioder som årstal — delspec

Dato 2026-12-02 · overordnet design `2026-12-02-kortvisning-design.md` (spor 3, godkendt af PE) · projektejerens
afgørelser er markeret (PE), byggerens valg (D). Review: 1 Opus-runde på delspec'en (KLAR MED RETTELSER, indarbejdet).

**Redesign 2026-12-02 (PE: »egne felter«).** #530 (§73, ændringssæt 7598) satte samme dag `relation.period_type =
'floruit'` på 27 embede-relationer som redaktionel markering, som web og mobil læser. Første udgave gjorde de
eksisterende fem felter til `skip_cols` for hele `relation` og ville have gjort #530's felt uversioneret (vagten fangede
det før prod-DDL). Læsningen skrives derfor nu i **fem egne kolonner**; de eksisterende `start_*/end_*/period_type`
røres ikke.

## Hvorfor

Periodevælgeren i spor 4 skal kunne spørge »ejede slægten dette gods i 1700–1750?«. I dag står ejerperioden kun som
bogens tekst (`relation.periode_raw`: »1676-†«, »-1353-«, »1712–38«); de strukturerede felter
`start_min/start_max/end_min/end_max` er tomme på alle 2.823 relationer, og `period_type` bruges kun af #530's 27
embede-markeringer. Designet valgte vej 3 (PE):
perioden læses **i databasen**, så læsningen bor ved data og ikke i hver app.

## Måling (prod 2026-12-02, læseadgang; efterprøvet af review)

**Ejerforhold** = relation med `objekt_type = 'estate'` og `rolle` ∈ {ejer, medejer, panthaver, forpagter, lejer}
(795 rækker, alle med en person som subjekt). 535 har en periodetekst, 260 ingen. Den valgte påstands `date_raw` er
lig `periode_raw` på alle 535, og ingen påstand på en relation har `date_min`. Ingen tekst har start > slut eller er
pakket i en ydre parentes.

| Klasse | Form (efter normalisering) | Antal | `period_type` | start_min | start_max | end_min | end_max |
|---|---|---|---|---|---|---|---|
| A | `Y` | 82 | floruit | Y₀ | Y₁ | Y₀ | Y₁ |
| B | `Y-Z` | 123 | closed | Y₀ | Y₁ | Z₀ | Z₁ |
| C | `Y-†` | 184 | until_event | Y₀ | Y₁ | – | – |
| D | `-Z` | 47 | open_start | – | – | Z₀ | Z₁ |
| E | `Y-` | 29 | open_end | Y₀ | Y₁ | – | – |
| F | `-Y-` | 17 | floruit | Y₀ | Y₁ | Y₀ | Y₁ |
| G | `-Y-Z-` | 11 | floruit | Y₀ | Y₁ | Z₀ | Z₁ |
| H | `-Y-Z` | 2 | closed | – | Y₁ | Z₀ | Z₁ |
| I | `-Y-†` | 2 | until_event | – | Y₁ | – | – |
| J | `-†` eller `†` | 6 | until_event | – | – | – | – |
| X | alt andet | 32 | – | – | – | – | – |

Y₀ = 1. januar, Y₁ = 31. december i året Y; »–« = NULL. Y og Z er 3-4 cifre; Z med 2 cifre efter et Y med 4 får Y's
århundrede (»1712-38« → 1738). Alle rækker opfylder den eksisterende CHECK `relation_periode_orden`.

**Læst: 503 af 535 (94 %).** De 32 ulæste er to perioder i én tekst (»1690-1712 og 1744-†«, »medejer …, eneejer …«),
»ca.«, »før/efter/senest«, »1447/1448«, »s.å.«, parenteser med andet end dag og måned (»… (udledt af forgængerens
død)«) og prosa. De vises på kortet som »uden årstal« (dæmpet, PE valg 1).

**Normalisering før klassifikation** (i denne rækkefølge):
1. Bindestreger U+2010–U+2015 (inkl. U+2011) og U+2212 → `-`; mellemrum foldes; `btrim`.
2. En ydre parentes om hele teksten fjernes (som `periodeTekst` i `@daa/core`).
3. En parentes, der **kun** rummer dag og måned, fjernes: `\(\d{1,2}\.?\s*<måned>\.?\)` (»1331 (25. marts)« → 1331).
4. Dag og måned foran et årstal fjernes: `\d{1,2}\.\s*<måned>\.?\s+` før 4 cifre (»3. okt. 1685-†« → 1685-†).
5. `til Y` → `-Y`. Mellemrum omkring `-` fjernes (»1745- 1750«, »1745- †«).

`<måned>` er en lukket liste (store/små bogstaver ligegyldige): jan, januar, feb, febr, februar, mar, marts, apr,
april, maj, jun, juni, jul, juli, aug, august, sep, sept, september, okt, oktober, nov, november, dec, december.

## Mål

1. På ethvert ejerforhold er de fem afledte felter (`ejerperiode_*`) **altid læsningen af `periode_raw`** — efter import, rettelse, kopi,
   sammenlægning, fortrydelse og 7b's promotion — uden at nogen writer skal huske det.
2. De 503 læsbare tekster i prod får felterne udfyldt; de 32 ulæste og de 260 uden tekst har fem NULL.

## Ikke-mål

- **Udledning:** »†« får ikke et slutår her; slutåret findes ved visning fra ejerens dødsår i `@daa/core` (spor 4), som
  `relativeDates.ts` gør for »s. M.«.
- Dag og måned (perioder læses på årsniveau; kortet har 10-års trin). Ulæste klasser (X). `hører_under` (gård →
  majorat, 12) og andre roller.
- **Begivenhedernes årstal på kortet flytter til spor 4 (PE)**, hvor `GeoPoint` alligevel udvides; spor 3 er ren
  database.
- Ændringer i web/mobil.

## Anti-mål

- En læsning, der ligner bogen mere præcist, end bogen er (»1728« som lukket 1728–1728; ydre spænd over to perioder).
- En påstand, konklusion eller periodetekst, der ændres.
- En fortrydelse, der efter denne ændring kræver `force`, hvor den ikke gjorde før.
- Felter, der kan komme ud af takt med teksten.

## Design

### A. Læseren — `private.laes_periode(text)` (D)

- `IMMUTABLE`, plpgsql i skemaet `private` (ingen klient-EXECUTE; uden for `c1`-listen). Returnerer
  `(start_min, start_max, end_min, end_max, period_type, status)`, hvor `status` ∈ `tom` (NULL/tom tekst), `laest`
  (klasse A–J), `ulaest` (X) og `omvendt` (B, G eller H med start > slut). Kun `laest` giver felter; de andre giver
  fem NULL.
- Grammatik og felter = tabellen og normaliseringen ovenfor — ikke andet.

### B. Felterne er en afledt projektion i egne kolonner (PE: »afledt felt«, redesign PE: »egne felter«)

Samme mekanisme som `person.visning_*` (invariant 4):

- **Fem nye kolonner på `relation`** (alle NULL-bare, ingen default): `ejerperiode_start_min date`,
  `ejerperiode_start_max date`, `ejerperiode_end_min date`, `ejerperiode_end_max date`, `ejerperiode_type text`.
  De eksisterende `start_min/start_max/end_min/end_max/period_type` røres ikke af denne ændring — de forbliver
  redaktionelle felter (#530 bruger `period_type`) og versioneres som hidtil.
- **`version_pk_registry`:** `relation` får `skip_cols = {ejerperiode_start_min, ejerperiode_start_max,
  ejerperiode_end_min, ejerperiode_end_max, ejerperiode_type}` — kun de nye kolonner. Så
  logger `log_change` dem ikke, fortryd sammenligner uden dem (`_version_current_row`), og en ren genberegning logges
  ikke (»no-op-skip«). Ældre ændringssæt (i prod: 151 `red_ret_ejerforhold`, 179 `red_sammenlaeg_estate`, 46
  `red_kopier_ejerforhold`, 1 `red_flyt_estate_relation`, 1 `red_nulstil_erhvervelsesmaade`) kan fortsat fortrydes
  i samme rækkefølge som før.
- **Trigger `trg_relation_periode` (BEFORE INSERT OR UPDATE ON relation, FOR EACH ROW):** er rækken et ejerforhold,
  sættes de fem `ejerperiode_*` til `private.laes_periode(NEW.periode_raw)` — altid, så et eksplicit skrevet felt
  overskrives. Er rækken ikke et ejerforhold, sættes de fem til NULL (også ved INSERT). Triggeren skriver aldrig
  `start_*/end_*/period_type`. Navnet sorterer sidst blandt relations
  BEFORE-triggere (navneorden), så triggeren ser den endelige række.
  Dækker alle writers automatisk, også `red_kopier_ejerforhold` (kopierer i dag felterne), `red_relation`,
  `red_tilfoej_relation`, fortrydelsens `_version_upsert_row` og 7b's promotion.
- **`red_ret_ejerforhold`'s validering** bruger læseren i stedet for sin egen regex (der ikke kender U+2011):
  `omvendt` afvises med `EJERFORHOLD_PERIODE` (»slutter før den starter«); en tekst uden årstal afvises som i dag,
  **undtagen** når læseren siger `laest` (klasse J, »-†«); `ulaest` accepteres som bogens tekst. Ingen andre writers
  ændres.
- **Vokabular (invariant 9):** CHECK `relation_period_type_chk` på `period_type` og CHECK
  `relation_ejerperiode_type_chk` på `ejerperiode_type`, begge `IS NULL OR IN ('closed','open_start','open_end',
  'ongoing','floruit','until_event')` (prod: `period_type` er NULL eller 'floruit'; alle change_event-snapshots målt
  før deploy). CHECK `relation_ejerperiode_orden`: samme ordensregel som `relation_periode_orden` på de nye kolonner.
- **Vagt i `db-verify.sql`:** på alle ejerforhold er `ejerperiode_*` lig `private.laes_periode(periode_raw)`; trigger
  og skip_cols findes, og skip_cols for `relation` er **præcis** de fem nye kolonner (aldrig `period_type` eller
  `start_*/end_*`); på alle andre relationer er `ejerperiode_*` NULL.
- **Grants:** ingen nye. `anon` har tabel-SELECT på `relation`, så kolonnerne kan læses af spor 4 under den
  eksisterende RLS; de afledes af `periode_raw`, som allerede er læsbar, så intet nyt eksponeres.

### C. Engangsberegningen (D)

- I samme navngivne DDL-blok, efter triggeren: `UPDATE relation SET periode_raw = periode_raw WHERE <ejerforhold>`
  uden ændringssæt (bulk-sti; de nye kolonner er skip_cols og logges ikke). Triggeren beregner. Ingen ny `red_*`-funktion,
  ingen grants.
- Den skal ikke fortrydes: felterne følger teksten, og teksten er uændret. Fortryder man senere en tekstrettelse,
  genberegner triggeren felterne fra den genskabte tekst.

### D. Repræsentation (D, linje i `docs/decisions.md`)

Påstandene røres ikke. `assertion` har kun ét datointerval og kan ikke bære start og slut; `date_raw` = `periode_raw`
på alle. Relationens fem `ejerperiode_*` er en **projektion af teksten** (invariant 4) og ikke et nyt kildeudsagn — derfor
ingen ny `grund`, ingen undtagelse fra invariant 1 og ingen journalrække i `paastand_korrektion`. Det afviger fra det
overordnede designs »journalført i ændringssæt« (PE valgte afledt felt efter review): det journalførte er teksten.

### E. Én testliste for databasen og `@daa/core` (D)

`@daa/core` læser allerede perioder: `anker()` i `ejerraekke.ts` finder start- og slutår, så samme ejerperiode fra to
udgaver vises én gang.

- **Fælles fil** `tests/fixtures/ejerperioder.json` (uden for `packages/`, så CI's PostgreSQL-jobs kører, når den
  ændres). Hver linje: tekst (opdigtede/generiske årstal, ingen navne), klasse, databasens forventede seks felter og
  kernens forventede anker `{s, e}`.
- SQL-testen indlæser filen (`\set` + `jsonb_array_elements`) og kører læseren; en vitest-test i `@daa/core` kører
  `anker()` (eksporteres som `periodeAnker`) på samme fil.
- De to læsere må være uenige om betydning — `anker()` læser »-1353-« som kun-slut og et ydre spænd på X-tekster,
  fordi den kun bruges til at slå dubletter sammen; begge forventninger står i filen pr. linje. En ny periodeform
  kræver en linje i filen.
- **Ansvarsdeling:** kortet (spor 4) bruger databasens `ejerperiode_*`; `anker()` bruges kun til sammenlægning af dubletter på
  gods- og personsiden, hvor perioden vises som bogens tekst.

### F. Tests

- Læseren: hver klasse, hver normaliseringsregel, `omvendt`, århundredeudvidelse, NULL/tom tekst, X-eksempler; output
  opfylder `relation_periode_orden`.
- Trigger: INSERT og UPDATE via de fire writers; rolle ud af de fem nulstiller; eksplicit forkerte felter overskrives.
- Fortryd: en `red_ret_ejerforhold`- og en `red_nulstil_erhvervelsesmaade`-ændring skrevet **før** blokken →
  blokken (skip_cols + trigger + engangsberegning) → fortryd begge **uden force**; felterne følger den genskabte
  tekst; db-verify grøn.
- **#530-formet fixtur:** en organisation-relation med `period_type = 'floruit'`, sat i et ændringssæt før blokken →
  blokken går på, db-verify grøn, værdien overlever, sættet fortrydes uden `force` (period_type tilbage til NULL), og
  en senere ændring af `period_type` står i `change_event`.
- Opgraderingstest fra prods commit (signatur uændret for `red_ret_ejerforhold`).

## Hvad rammer prod

- **DDL (én navngivet blok sidst i `db-migrations.sql`, efter 7b L0's `creation-import-l0`):** en vagt
  (`KORT_PERIODER_DRIFT`), fem nye kolonner på `relation`, `private.laes_periode`, trigger, skip_cols for de nye
  kolonner, CHECK'er, ny krop af `private.person_purge_undtagelser()` (7b L0's krop + `relation.ejerperiode_type` som
  kontrolleret værdi), ny krop af `private.creation_import_projektion()` (7b L0's krop + de fem `ejerperiode_*` som
  `cache`), ny krop af `red_ret_ejerforhold`, engangsberegningen. Ingen nye tabeller eller grants; anon kan læse de nye
  kolonner via den eksisterende tabel-SELECT. Blokken erstatter tre hele funktioner; vagten afviser den, før noget
  ændres, hvis en af dem har en anden krop end fd944934's eller blokkens egen.
- **Efter blokken:** `NOTIFY pgrst, 'reload schema'` (relation har fem nye kolonner; ingen app læser dem før spor 4,
  men PostgREST's skemacache skal kende dem).
- **Data:** 503 relationer får fem `ejerperiode_*`; #530's 27 `period_type` røres ikke; ingen tekst, påstand eller konklusion ændres. Web/mobil læser ikke felterne
  endnu, så intet synligt ændrer sig før spor 4.
- **Rækkefølge:** tjek `origin/main` for parallelle ændringer af `red_ret_ejerforhold`, `person_purge_undtagelser`,
  `creation_import_projektion` og `version_pk_registry` → mål de tre kroppe i prod (læseadgang):
  `SELECT p.oid::regprocedure, md5(p.prosrc) FROM pg_proc p WHERE p.oid IN
  ('private.person_purge_undtagelser()'::regprocedure, 'private.creation_import_projektion()'::regprocedure,
  'public.red_ret_ejerforhold(bigint,text,text)'::regprocedure)`; de skal være fd944934's
  (`4a04003a2f90ce15de07709c8971224c`, `268693e2a5a1697d8534ec89bf12f353`, `b2dd62e70b97dc2bad4936b288cecef9`), som
  blokkens vagt kender; ellers bygges blokken om oven på prods krop → generalprøve på prod-kopi (blok + fortryd af et
  ældre fase 2-sæt uden force + db-verify) → blokken i prod → `NOTIFY pgrst, 'reload schema'` → db-verify → merge.
- **7b:** promotion af ejerforhold er dækket af triggeren; 7b-sessionen varsles om, at felterne er afledte og ikke må
  skrives som kildeudsagn. De fem står som `cache` i `private.creation_import_projektion()` (CLAUDE.md, Faldgruber), så
  importens kontrol tillader triggerens ændringer, og efterbilledets sha udelader dem.
- **mobil:** ikke relevant — ingen klientændring.
