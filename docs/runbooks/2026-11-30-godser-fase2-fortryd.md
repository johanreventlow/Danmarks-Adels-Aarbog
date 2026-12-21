# Runbook: fortryd godsernes fase 2 (#471) i prod

Kun hvis **hele** fase 2 skal rulles tilbage. Er én rettelse forkert, så fortryd netop det rækkesæt
(`red_ret_ejerforhold`) med `red_fortryd_change_set(<id>)`, fx fra redaktionens historik. Det virker uden `force`,
fordi erhvervelsesmåden blev nulstillet i sine egne sæt FØR rækkesættene (prøvet, se nederst).

**Fase 2 fortrydes før fase 1** (`2026-11-29-godser-fase1-fortryd.md`): fase 2's sæt er nyere og rører de samme
ejerforhold.

Kræver projektejerens ja. DDL'en (rollerne i vocab, `red_ret_ejerforhold`, `red_nulstil_erhvervelsesmaade`) bliver
liggende; den er harmløs uden data.

## Hvad der skal fortrydes

Datakørslen (`Rscript R/godser-fase2.R --jeg-mener-det`) skriver to slags ændringssæt:

- `red_nulstil_erhvervelsesmaade`: ét pr. bid à højst 2000;
- `red_ret_ejerforhold`: ét pr. rettet række.

De præcise id'er står i kørslens log i `~/.private/godser-471/` (`fase2-skriv-<stempel>.json`):

- `saet.nulstil` og `saet.ret`: kaldenes sæt i rækkefølge;
- `fortryd_raekkefoelge`: rækkesættene baglæns og derefter nulstillingssættene baglæns;
- `saet_array`: alle sæt som Postgres-array.

**Brug altid loggens liste, aldrig et interval.** Et andet ændringssæt kan være committet midt i kørslen og ligge
imellem, og et hul i sekvensen ville få en løkke over et interval til at fejle halvvejs. Scriptet advarer højt efter
COMMIT, hvis en slags sæt ikke er sammenhængende. Logfilen og antallet af sæt noteres efter prod-kørslen
(`database-current-state.md` §64).

Fortrydelsen går den modsatte vej af kørslen, hvert sæt i sin egen transaktion som redaktør: **først rækkesættene
baglæns, derefter nulstillingssættene baglæns**. Fortryd sammenligner hele relationsrækken med sættets efter-tilstand. Fortrydes et
nulstillingssæt, mens et rækkesæt stadig står, afvises det med
`FEJL: nyere ændring rører relation/{"id": …} — afvist (brug force)`. Brug **ikke** `force`; ret rækkefølgen.

Id'erne hentes fra loggen (kun læsning af filen):

```sh
LOG=~/.private/godser-471/fase2-skriv-<stempel>.json
Rscript -e 'l <- jsonlite::read_json(commandArgs(TRUE)[1]); cat(unlist(l$fortryd_raekkefoelge), sep = "\n")' "$LOG" \
  > ~/.private/godser-471/fase2-fortryd-ids.txt
IDS=$(Rscript -e 'cat(jsonlite::read_json(commandArgs(TRUE)[1])$saet_array)' "$LOG")   # fx {10,11,12,…}
wc -l < ~/.private/godser-471/fase2-fortryd-ids.txt   # = antal nulstillingssæt + antal rækkesæt
```

### Nødvej: loggen er tabt

Brug kun denne vej, hvis logfilen er væk. Sættene kan så findes i `change_set` (kun læsning, som ejer-rollen), med
kørslens konsoludskrift som facit. Konsollen viser:

- `Ændringssæt: nulstil … · ret …`, altså id'erne;
- `Fortryd i denne rækkefølge …`;
- antallet af rettede rækker og nulstillingsbidder (»Kontrol: … rettet«, »… nulstillet i … bidder«).

Hele kørslen er én transaktion, og `begin_change_set` lader `created_at` stå til standarden `now()`. Derfor har alle
kørslens sæt samme `created_at`, nemlig transaktionens starttid. Tidsvinduet tages fra kørslens tidspunkt i terminalen
med et par minutters luft. Står der kun en dato i `database-current-state.md` §64, kan vinduet være hele døgnet;
optællingerne nedenfor afgør, hvilke sæt der er kørslens:

```sql
SELECT cs.id, cs.operation, cs.created_at, cs.actor_navn, cs.summary
  FROM change_set cs
 WHERE cs.operation IN ('red_ret_ejerforhold','red_nulstil_erhvervelsesmaade')
   AND cs.created_at BETWEEN :'fra'::timestamptz AND :'til'::timestamptz
   AND cs.reverterer_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM change_set f WHERE f.reverterer_id = cs.id)   -- ikke allerede fortrudt
 ORDER BY cs.id;
```

(`psql -v fra='…' -v til='…' …`.) Tjek resultatet, før noget fortrydes:

- Alle sæt skal have **samme `created_at`**. Ellers er der kommet sæt med fra en anden transaktion i vinduet, typisk en
  redaktørs rettelse. De skal ud af listen.
- Antallet af `red_nulstil_erhvervelsesmaade` skal være konsollens antal bidder.
- Antallet af `red_ret_ejerforhold` skal være konsollens antal rettede rækker, og antallet skal passe med `ret` i
  `plan_fase2.json`.
- Id'erne skal være konsollens, hvis udskriften findes.

Passer noget ikke, så stop og spørg projektejeren; fortryd ikke på et gæt. Passer det, skrives listen i
fortrydelsesrækkefølgen til `fase2-fortryd-ids.txt`: `red_ret_ejerforhold` med faldende id, derefter
`red_nulstil_erhvervelsesmaade` med faldende id. `IDS` sættes som `{id,id,…}`, og resten af runbooken følges uændret.

## Før

1. **Sættene er netop kørslens.** Alle id'er i listen skal findes med en af de to operationer:

   ```sql
   SELECT count(*) FROM change_set
    WHERE id = ANY (:'ids'::bigint[]) AND operation IN ('red_ret_ejerforhold','red_nulstil_erhvervelsesmaade');
   -- skal være lig antallet af linjer i fase2-fortryd-ids.txt
   ```

2. **Senere ændringer, der rører de samme rækker.** Fortryd afviser et sæt, hvis rækken er ændret siden. Find dem
   (kun læsning) og afgør dem først. Kørslens egne sæt regnes ikke med:

   ```sql
   WITH vore AS (SELECT id FROM change_set
                  WHERE id = ANY (:'ids'::bigint[])
                    AND operation IN ('red_ret_ejerforhold','red_nulstil_erhvervelsesmaade')),
        g AS (SELECT DISTINCT ce.tabel, ce.row_pk FROM change_event ce JOIN vore ON vore.id = ce.change_set_id)
   SELECT ce.change_set_id, cs.operation, ce.tabel, count(*)
     FROM change_event ce JOIN change_set cs ON cs.id = ce.change_set_id
     JOIN g ON g.tabel = ce.tabel AND g.row_pk = ce.row_pk
    WHERE ce.change_set_id > (SELECT min(id) FROM vore)
      AND NOT (ce.change_set_id = ANY (:'ids'::bigint[]))
    GROUP BY 1, 2, 3 ORDER BY 1;
   ```

   (`psql -v ids="$IDS" …`.)

3. **Backup** (`pg_dump -Fc` til `~/.private/godser-471/`), og et vindue uden redigering.

## Kørsel

Gem dette som `~/.private/godser-471/fortryd-et-saet.sql`. Aktøren slås op, så uuid'en aldrig står i teksten.
Sættet fortrydes kun, hvis det er en af fase 2's to operationer. Det tjekkes som ejer-rollen, før `SET ROLE`, fordi
`authenticated` ikke må læse `change_set`. Er det ikke fase 2's, fejler scriptet (exit 3), og løkken stopper:

```sql
\set ON_ERROR_STOP on
SELECT count(*) = 1 AS fase2 FROM change_set
 WHERE id = :cs AND operation IN ('red_ret_ejerforhold','red_nulstil_erhvervelsesmaade') \gset
\if :fase2
BEGIN;
SELECT set_config('request.jwt.claim.sub', (SELECT id::text FROM profiles WHERE rolle = 'redaktion' LIMIT 1), true) \gset
SET LOCAL ROLE authenticated;
SELECT :cs AS saet, public.red_fortryd_change_set(:cs)::text AS svar;
COMMIT;
\else
\echo 'STOP: sæt' :cs 'er ikke et af fase 2''s ændringssæt; intet fortrudt'
SELECT 'IKKE_FASE2_SAET'::int;
\endif
```

Kør det for hvert id i loggens rækkefølge (én transaktion pr. sæt):

```sh
while read cs; do
  psql -XAtq -v ON_ERROR_STOP=1 -v cs="$cs" -f ~/.private/godser-471/fortryd-et-saet.sql || break
done < ~/.private/godser-471/fase2-fortryd-ids.txt
```

Hver linje skal vise sættets id og `"divergenser": 0`. Løkken stopper ved første afvisning.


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
4. **Igen efter rettelsen af runbooken** (loggens id'er i stedet for et interval): ny kørsel på a og b med `--log`.
   - Id'erne kom fra loggen med R-linjerne ovenfor, og før-tjekket med `:'ids'` fandt 9 egne sæt og ingen senere
     ændringer.
   - Løkken med `fortryd-et-saet.sql` gav 9 af 9 med `"divergenser": 0` og række-identiske tabeller.
   - På b blev ét rækkesæt fortrudt alene, uden `force`, før resten af loggens liste.
   - Et sæt, der ikke var fase 2's, stoppede scriptet med exit 3, uden at noget blev fortrudt.
