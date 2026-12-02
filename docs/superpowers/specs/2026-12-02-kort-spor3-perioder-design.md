# Kortvisning spor 3: ejerperioder som årstal — delspec

Dato 2026-12-02 · overordnet design `2026-12-02-kortvisning-design.md` (spor 3, godkendt af PE) · projektejerens
afgørelser er markeret (PE), byggerens valg (D).

## Hvorfor

Periodevælgeren i spor 4 skal kunne spørge »ejede slægten dette gods i 1700–1750?«. I dag står ejerperioden kun som
bogens tekst (`relation.periode_raw`: »1676-†«, »-1353-«, »1712–38«); de strukturerede felter
`start_min/start_max/end_min/end_max/period_type` er tomme på alle 2.823 relationer. Designet valgte vej 3 (PE):
perioden læses **i databasen**, så læsningen bor ved data og ikke i hver app.

## Måling (prod 2026-12-02, læseadgang)

535 ejerforhold (roller ejer, medejer, panthaver, forpagter, lejer → gods) har en periodetekst; 251 ejer-relationer
har ingen. Den valgte påstands `date_raw` er lig `periode_raw` på alle 535, og ingen påstand på en relation har
`date_min`. Klasser efter normalisering (bindestreg/en-dash/em-dash/U+2011 → »-«; dag og måned fjernes: »1331 (25.
marts)« → 1331, »3. okt. 1685-†« → 1685-†):

| Klasse | Form | Antal | Læses som |
|---|---|---|---|
| A | `1728` | 82 | nævnt som ejer i året (`floruit`, 1728–1728) — ikke en lukket periode (fase 2's regel) |
| B | `1667-1668`, `1712-38` | 123 | lukket (`closed`) |
| C | `1676-†` | 184 | fra året til ejerens død (`until_event`, slut tom) |
| D | `-1358`, `til 1780` | 47 | kun slut (`open_start`) |
| E | `1731-` | 29 | kun start (`open_end`) |
| F | `-1353-` | 17 | nævnt i året (`floruit`) |
| G | `-1357-1376-` | 11 | nævnt i spændet (`floruit`) |
| H | `-1472-1479` | 2 | senest fra start, slut kendt (`closed`, `start_min` tom) |
| I | `-1490-†` | 2 | senest fra start, til død (`until_event`, `start_min` tom) |
| J | `-†` | 6 | til død, intet årstal (`until_event`, alle datoer tomme) |
| X | resten | 32 | **ikke læst** (alle felter tomme) |

**Læst: 503 af 535 (94 %).** De 32 ulæste er to perioder i én tekst (»1690-1712 og 1744-†«, »medejer …, eneejer …«),
»ca.«, »før/efter/senest«, »1447/1448«, »s.å.«, »afløst …« og prosa. De vises på kortet som »uden årstal« (dæmpet,
PE valg 1). En senere redaktørrettelse af teksten læses automatisk (se B).

## Mål

1. `relation.start_min/start_max/end_min/end_max/period_type` på ejerforhold er altid **læsningen af `periode_raw`**,
   også efter en rettelse, kopi eller ny relation.
2. De 535 eksisterende læses i prod i ændringssæt, der kan fortrydes.

## Ikke-mål

- **Udledning:** »†« får ikke et slutår her; slutåret findes ved visning fra ejerens dødsår i `@daa/core` (spor 4), som
  `relativeDates.ts` gør for »s. M.«.
- Dag og måned (perioder læses på årsniveau; kortet har 10-års trin). Ulæste klasser (X). `hører_under` (gård → majorat,
  12) og andre roller. Begivenhedernes årstal på kortet flytter til spor 4, hvor `GeoPoint` alligevel udvides (D).
- Ændringer i web/mobil.

## Anti-mål

- En læsning, der ligner bogen mere præcist, end bogen er (»1728« som 1728–1728 lukket; ydre spænd over to perioder).
- En påstand eller konklusion, der ændres. Bogens tekst forbliver uændret.
- En fortrydelse, der ikke kan gennemføres uden `force`.

## Design

### A. Læseren — `private.laes_periode(text)` (D)

- `IMMUTABLE`, ren SQL/plpgsql i skemaet `private` (ingen klient-EXECUTE, uden for `c1`-listen). Returnerer
  `(start_min, start_max, end_min, end_max, period_type)`; årsgrænser som `1. jan.`/`31. dec.`.
- Grammatik = tabellens klasser A–J; alt andet giver fem NULL. Start > slut giver også NULL (ulæst, ikke fejl).
  Tocifret slutår får startårets århundrede (»1712-38« → 1738), som `periodeNoegle` i `@daa/core`.
- Fast testsæt (opdigtede/generiske tekster, ingen personnavne) med én linje pr. klasse og grænsetilfælde.

### A2. Én testliste for begge læsere (D)

`@daa/core` læser allerede perioder: `anker()` i `ejerraekke.ts` finder start- og slutår, så samme ejerperiode fra to
udgaver vises én gang. Spor 3 giver en læser nummer to i databasen. For at de ikke glider fra hinanden:

- **Én fælles testliste** `packages/core/src/__tests__/fixtures/ejerperioder.json` (tekst → databasens fem felter og
  `@daa/core`'s anker). SQL-testen indlæser samme fil (`\set` + `jsonb_array_elements`), og en vitest-test kører
  `anker()` på den. Begge skal give de forventede svar; en ny klasse kræver en linje i filen.
- **Regel:** de to læsere skal være enige om **hvilke årstal teksten nævner** (første og sidste). De må være uenige om
  betydningen: `anker()` læser »-1353-« som kun-slut til sammenlægning, databasen som »nævnt i 1353« (`floruit`). Hver
  forskel står i filen med begrundelse.
- **Ansvarsdeling:** kortet (spor 4) bruger **databasens felter**, ikke sin egen læsning. `anker()` bruges kun til
  sammenlægning af dubletter på gods- og personsiden, hvor perioden vises som bogens tekst.

### B. Skrivevejene sætter felterne i samme sætning (D)

Ingen trigger og ingen CHECK: fortryd genskaber `foer` med en almindelig `UPDATE` og sammenligner hele rækken, så en
beregnende trigger ville omskrive den genskabte række, og en CHECK ville afvise snapshots fra før i dag. Derfor sætter
hver writer, der skriver `periode_raw` på et ejerforhold, de fem felter fra `private.laes_periode` i **samme**
`INSERT`/`UPDATE`; `change_event.efter` fanger dem, og fortryd er ordret.

- `red_ret_ejerforhold`: `UPDATE … SET rolle, periode_raw, (fem felter)`. Dens egen periodevalidering
  (`EJERFORHOLD_PERIODE`, start > slut) bruger læseren, så der kun er én grammatik (den nuværende regex kender ikke
  U+2011).
- `red_kopier_ejerforhold`: kopierer i dag felterne fra kilden — læser i stedet teksten (samme resultat efter
  backfill, robust før).
- `red_relation`, `red_tilfoej_relation`: sætter felterne, når objektet er et gods og rollen en af de fem.
- **Vagt i `db-verify.sql`:** for alle ejerforhold er de fem felter lig læsningen af `periode_raw`; for alle andre
  relationer er de tomme. Fanger en writer, der glemmer det (fx 7b's promotion, hvis den skriver ejerforhold).

### C. Engangskørslen (D)

- **Ét ændringssæt pr. gods** (som #409 pr. person/familie), via en `red_*`-funktion med loft på antal (1–2000 id'er,
  `22023`) eller en ceremoni-blok; kun rækker, hvor felterne afviger fra læsningen.
- **Fortryd-prøve (planens første opgave; fejler den, går spec'en tilbage til PE):** gammel
  `red_ret_ejerforhold`-ændring → backfill → fortryd backfill → fortryd den gamle, **uden force**, lokalt.
- Generalprøve på en prod-kopi; tal før/efter i runbooken; backup af de berørte rækker i `~/.private`.

### D. Repræsentation (D, linje i `docs/decisions.md`)

Påstandene røres ikke. `assertion` har kun ét datointerval og kan ikke bære start og slut; `date_raw` = `periode_raw`
på alle. Relationens fem felter er en **projektion af teksten** (invariant 4's mønster: afledt, aldrig redigeret
direkte) og ikke et nyt kildeudsagn — derfor ingen ny `grund`, ingen undtagelse fra invariant 1 og ingen journalrække
i `paastand_korrektion`.

## Hvad rammer prod

- **DDL:** én ny funktion i `private`, fire writer-kroppe, én verify-enhed. Ingen nye tabeller, kolonner eller grants;
  anon-fladen er uændret.
- **Data:** 503 relationer får fem felter udfyldt i ~ét ændringssæt pr. gods; ingen tekst, påstand eller konklusion
  ændres. Læseren (web/mobil) læser ikke felterne endnu, så intet synligt ændrer sig før spor 4.
- **Rækkefølge:** DDL → generalprøve → backfill → merge (CLAUDE.md: DDL før merge).
- **mobil:** ikke relevant — ingen klientændring.
