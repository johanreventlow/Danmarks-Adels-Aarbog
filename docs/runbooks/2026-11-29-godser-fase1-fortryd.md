# Runbook: fortryd godsernes fase 1 (#471) i prod

> **Er fase 2 kørt, så fortryd den FØRST** (`2026-11-30-godser-fase2-fortryd.md`). Fase 2's ændringssæt er nyere og
> rører de samme ejerforhold, så fase 1's fortrydelse afvises ellers (»nyere ændring … brug force«).

Kun hvis **hele** oprydningen skal rulles tilbage. Er én sammenlægning, kopi eller omdøbning forkert, så fortryd
netop det ændringssæt med `red_fortryd_change_set(<id>)` (fx fra redaktionens historik). Det er afprøvet for hver
slags handling i `tests/sql/test-godser-fase1.sql`.

Kræver projektejerens ja. DDL'en (ordlisten, triggerne, RPC'erne) bliver liggende; den er harmløs uden data.

## Hvad der skal fortrydes

Datakørslen 2026-11-29 (`database-current-state.md` §61) skrev **507 ændringssæt, id 5375–5881**, alle med
`created_at` 2026-11-29 21:13:15 UTC:

| operation | antal | id |
|---|---|---|
| `red_opret_estate` | 20 | 5375–5394 |
| `red_saet_estate` | 246 | 5395–5640 |
| `red_sammenlaeg_estate` | 179 | 5641–5819 |
| `red_kopier_ejerforhold` | 46 | 5820–5865 |
| `red_hoerer_under` | 12 | 5866–5877 |
| `red_flyt_estate_relation` | 4 | 5878–5881 |

Sættene bygger på hinanden (en ny gård oprettes og bruges så i en sammenlægning), så de fortrydes **i omvendt
rækkefølge, nyeste først**, hvert i sin egen transaktion som redaktør.

## Før

1. **Senere ændringer, der rører de samme rækker.** Fortryd afviser et sæt, hvis rækken er ændret siden. Find dem
   (kun læsning) og afgør dem først:

   ```sql
   WITH g AS (SELECT DISTINCT tabel, row_pk FROM change_event WHERE change_set_id BETWEEN 5375 AND 5881)
   SELECT ce.change_set_id, cs.operation, ce.tabel, count(*)
     FROM change_event ce JOIN change_set cs ON cs.id = ce.change_set_id
     JOIN g ON g.tabel = ce.tabel AND g.row_pk = ce.row_pk
    WHERE ce.change_set_id > 5881
    GROUP BY 1, 2, 3 ORDER BY 1;
   ```

   2026-11-29 22:18 UTC kom sæt 5882 (`red_ret_ocr_paastand`, én påstand) til. Det rører ingen af godskørslens rækker.
2. **Backup** (`pg_dump -Fc` til `~/.private/godser-471/`), og et vindue uden redigering.

## Kørsel

Én linje pr. sæt, id 5881 ned til 5375. Aktøren slås op, så uuid'en aldrig står i teksten:

```sql
BEGIN;
SELECT set_config('request.jwt.claim.sub', (SELECT id::text FROM profiles WHERE rolle = 'redaktion' LIMIT 1), true);
SET LOCAL ROLE authenticated;
SELECT public.red_fortryd_change_set(5881);
COMMIT;
-- … gentaget for 5880, 5879, … 5375
```

Hvert kald skal returnere `"divergenser": 0`. Stop ved første afvisning.

## Efter

- Godser 450 → 430. Ingen `sammenlagt_i` eller `hører_under`. `ejer` 795 → 749.
- Fingeraftryk (udtrykket i `R/godser-fase1.R`, `SQL_HASH_ESTATE`/`SQL_HASH_RELATION`): estate
  `651d85e059de4e1ca756cab267b85abe` og relation `c68d86e1c54c5dc8d25c543cf542a3e0`. Det var prods værdier før kørslen.

## Prøvet 2026-11-29

Lokalt på `g471_fortryd`: kopi af stand-in'en med prods fingeraftryk fra før kørslen, plus blokken `godser-fase1`.

1. Planen blev kørt med `Rscript R/godser-fase1.R --db g471_fortryd --jeg-mener-det` og gav samme tal som i prod:
   507 sæt, ejerforhold 749 → 795.
2. Alle 507 sæt blev fortrudt i omvendt rækkefølge som ovenfor: 3 s, 507 af 507 med `"divergenser": 0`.
3. Bagefter var **godser, alle relationer, påstande, konklusioner, citationer og hændelser række for række identiske**
   med tilstanden før kørslen. Det er målt som md5 over hele rækkerne og antallet.

I prod går hvert kald over netværket, så regn med nogle minutter. Ingen lang lås, fordi hvert sæt er sin egen
transaktion.
