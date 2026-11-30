# Runbook: fortryd godsernes fase 2 (#471) i prod

Kun hvis **hele** fase 2 skal rulles tilbage. Er én rettelse forkert, så fortryd netop det rækkesæt
(`red_ret_ejerforhold`) med `red_fortryd_change_set(<id>)`, fx fra redaktionens historik. Det virker uden `force`,
fordi erhvervelsesmåden blev nulstillet i sine egne sæt FØR rækkesættene (prøvet, se nederst).

**Fase 2 fortrydes før fase 1** (`2026-11-29-godser-fase1-fortryd.md`): fase 2's sæt er nyere og rører de samme
ejerforhold.

Kræver projektejerens ja. DDL'en (rollerne i vocab, `red_ret_ejerforhold`, `red_nulstil_erhvervelsesmaade`) bliver
liggende; den er harmløs uden data.

## Hvad der skal fortrydes

Datakørslen (`Rscript R/godser-fase2.R --jeg-mener-det`) skriver to slags ændringssæt. Id'erne står i kørslens
udskrift (»Ændringssæt: nulstil A–B · ret C–D«) og i loggen i `~/.private/godser-471/`. **Udfyldes efter
prod-kørslen** (`database-current-state.md` §62):

| operation | antal | id |
|---|---|---|
| `red_nulstil_erhvervelsesmaade` | (én pr. bid à højst 2000) | A–B |
| `red_ret_ejerforhold` | (én pr. rettet række) | C–D |

Nulstillingssættene kommer først, så rækkesættene. Fortrydelsen går den anden vej: **rækkesættene baglæns (D ned til
C), derefter nulstillingssættene baglæns (B ned til A)**, hvert i sin egen transaktion som redaktør.

Fortryd sammenligner hele relationsrækken med sættets efter-tilstand. Fortrydes et nulstillingssæt, mens et rækkesæt
stadig står, afvises det med `FEJL: nyere ændring rører relation/{"id": …} — afvist (brug force)`. Brug **ikke**
`force`; ret rækkefølgen.

## Før

1. **Senere ændringer, der rører de samme rækker.** Fortryd afviser et sæt, hvis rækken er ændret siden. Find dem
   (kun læsning) og afgør dem først:

   ```sql
   WITH g AS (SELECT DISTINCT tabel, row_pk FROM change_event WHERE change_set_id BETWEEN :A AND :D)
   SELECT ce.change_set_id, cs.operation, ce.tabel, count(*)
     FROM change_event ce JOIN change_set cs ON cs.id = ce.change_set_id
     JOIN g ON g.tabel = ce.tabel AND g.row_pk = ce.row_pk
    WHERE ce.change_set_id > :D
    GROUP BY 1, 2, 3 ORDER BY 1;
   ```

2. **Backup** (`pg_dump -Fc` til `~/.private/godser-471/`), og et vindue uden redigering.

## Kørsel

Én linje pr. sæt: D ned til C, så B ned til A. Aktøren slås op, så uuid'en aldrig står i teksten:

```sql
BEGIN;
SELECT set_config('request.jwt.claim.sub', (SELECT id::text FROM profiles WHERE rolle = 'redaktion' LIMIT 1), true);
SET LOCAL ROLE authenticated;
SELECT public.red_fortryd_change_set(:D);
COMMIT;
-- … gentaget for D-1, …, C, og derefter B, …, A
```

Hvert kald skal returnere `"divergenser": 0`. Stop ved første afvisning.

## Efter

- Rollerne er tilbage som før (kun `ejer` på de rettede forhold), perioderne som før, og erhvervelsesmåden står igen på
  alle forhold i planens `nulstil_erhverv`.
- `kilde_hash` er planens igen, alle tre nøgler: `estate`/`relation` med fase 1's udtryk (`SQL_HASH_ESTATE`/
  `SQL_HASH_RELATION` i `R/godser-fase1.R`) og `fase2` med udtrykket fra
  `python3 -I tools/godser-471/fase2.py --print-hash-sql`, kørt som ejer-rollen (det kalder `person_gruppe_skjult`).
  `relation` og `fase2` skal være lig `plan_fase2.json`'s `kilde_hash`.
- Derefter kan fase 1 fortrydes efter sin egen runbook.

## Prøvet 2026-11-30

Lokalt på en **syntetisk** base (`g471f2_t10_a`, bygget som CI: bootstrap, `schema.sql`, `db-migrations.sql`,
`db-rls.sql`), med opdigtede personer (alle `levende = false`): 2.110 ejerforhold med én påstand, én citation og
afklaret konklusion, erhvervelsesmåde »født/arvet«, 8 med parentes i citatet (æ/ø/å, tankestreg, NULL-periode), en
hændelse på ét af dem og et `samme_som`-par. Ikke en prod-kopi; prod-id'erne udfyldes efter kørslen.

1. `fase2.py` lavede forslaget og (med opdigtede svar) planen: 7 rettelser, 2.110 at nulstille.
   `Rscript R/godser-fase2.R --db g471f2_t10_a --plan …` kørte den: kilde_hash passede (R's beregning = Python's),
   2 nulstillingssæt (2.000 + 110) og 7 rækkesæt, alle kontroller grønne.
2. **Hel fortryd** efter runbooken (7 rækkesæt baglæns, så 2 nulstillingssæt baglæns): 9 af 9 med
   `"divergenser": 0`. Bagefter var **godser, relationer, påstande, konklusioner, citationer, hændelser, personer og
   narrativer række for række identiske** med tilstanden før kørslen (md5 over hele rækkerne og antallet pr. tabel),
   og R-scriptet fandt planens kilde_hash igen.
3. **Ét rækkesæt uden `force`** på en kopi (`g471f2_t10_b`) efter hel kørsel: det midterste rækkesæt gav
   `"divergenser": 0`; relationen fik sin rolle og periode tilbage, erhvervelsesmåden forblev nulstillet, og
   naborækkerne var urørte. Et nulstillingssæt før rækkesættene blev afvist (»nyere ændring … brug force«), som
   ventet. Resten fortrudt baglæns gav igen række-identiske tabeller.
