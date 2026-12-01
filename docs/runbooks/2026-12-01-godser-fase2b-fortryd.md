# Runbook: fortryd godsernes fase 2b (#471) i prod

**Fase 2b fortrydes før fase 2** (`2026-11-30-godser-fase2-fortryd.md`) og dermed før fase 1: fase 2b's ændringssæt er
nyere og rører de samme ejerforhold. Ellers afviser fase 2's fortrydelse med
`FEJL: nyere ændring rører relation/{"id": …} — afvist (brug force)`. Brug **ikke** `force`; ret rækkefølgen.

Kun hvis **hele** fase 2b skal rulles tilbage. Er én rettelse forkert, fortryd netop dens sæt med
`red_fortryd_change_set(<id>)`, fx fra redaktionens historik. Sættene er uafhængige: hvert rører kun sin egen relation,
dens konklusion og den nye påstand med citation. Kræver projektejerens ja. Ingen DDL at fjerne: fase 2b bruger kun
`red_ret_ejerforhold` fra fase 2.

## Hvad der skal fortrydes

Runbooket (`2026-12-01-godser-fase2b.sql`, genereret af `tools/godser-471/fase2b.py --runbook` fra
`tools/godser-471/plan_fase2b.json`) kører hele planen i én transaktion og skriver **ét ændringssæt pr. række**, alle
med operationen `red_ret_ejerforhold`. Til sidst udskriver det tabellen `nr | relation | art | change_set` i
kørselsrækkefølge. **Gem udskriften** (fx `~/.private/godser-471/fase2b-koersel-<stempel>.txt`); listen derfra er
facit for fortrydelsen. Antallet af sæt noteres i `database-current-state.md` efter kørslen.

Hvert sæt indeholder:

- **A-række** (bogens periode fra overskriften): ny påstand, ny citation (kopi af DAA 2018-20-citationen),
  konklusionen peget om og relationens `periode_raw`, i alt 4 hændelser.
- **B-række** (udledt af forgængerens død): de samme 4 hændelser plus en femte. Runbooket rydder i **samme**
  ændringssæt den nye citations `source_id`, `side` og `kvalitet` og sætter `citat_tekst` til
  »Udledt af redaktionen: forgængerens død (†<år>)«. Den udledte periode tilskrives altså ikke DAA. Opdateringen sker,
  før `app.change_set_id` nulstilles, så log-triggeren lægger den i rækkens sæt. Derfor fjerner én fortrydelse af
  sættet både den nye påstand og citationen.

Fortrydelsen går baglæns: **nyeste sæt først**, hvert i sin egen transaktion som redaktør. Brug altid udskriftens
liste, aldrig et interval. Et andet ændringssæt kan i princippet ligge imellem, hvis kørslen ikke var alene; runbooket
låser dog relation, conclusion, assertion og citation i SHARE ROW EXCLUSIVE, så det kræver en skrivning uden for de
fire tabeller.

```sh
# fortryd-ids.txt: udskriftens change_set-kolonne baglæns, ét id pr. linje
wc -l < ~/.private/godser-471/fase2b-fortryd-ids.txt   # = antal rækker i plan_fase2b.json's ret
```

### Nødvej: udskriften er tabt

Hele kørslen er én transaktion, så alle dens sæt har samme `created_at`. Find dem som ejer-rollen, kun læsning:

```sql
SELECT cs.id, cs.created_at, cs.summary, (SELECT count(*) FROM change_event e WHERE e.change_set_id = cs.id) AS haendelser
  FROM change_set cs
 WHERE cs.operation = 'red_ret_ejerforhold'
   AND cs.created_at BETWEEN :'fra'::timestamptz AND :'til'::timestamptz
   AND cs.reverterer_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM change_set f WHERE f.reverterer_id = cs.id)
 ORDER BY cs.id;
```

Tjek, før noget fortrydes:

- alle sæt har **samme `created_at`**;
- antallet er antallet af `ret`-rækker i `plan_fase2b.json`;
- `summary` nævner netop planens relationer;
- A-sæt har 4 hændelser og B-sæt 5.

Passer noget ikke, så stop og spørg projektejeren. Fase 2's sæt har samme operation, men en anden `created_at`.

## Før

1. **Sættene er netop kørslens:** `SELECT count(*) FROM change_set WHERE id = ANY (:'ids'::bigint[]) AND operation =
   'red_ret_ejerforhold'` skal være lig antallet af linjer i id-filen.
2. **Senere ændringer på de samme rækker:** samme forespørgsel som i fase 2's runbook (afsnit »Før«, punkt 2) med
   fase 2b's id'er. Fortryd afviser et sæt, hvis rækken er ændret siden; afgør dem først.
3. **Backup** (`pg_dump -Fc` til `~/.private/godser-471/`) og et vindue uden redigering.

## Kørsel

Gem som `~/.private/godser-471/fortryd-et-saet-2b.sql`. Aktøren slås op, så uuid'en aldrig står i teksten. Sættet
fortrydes kun, hvis det er et `red_ret_ejerforhold`-sæt. Det tjekkes som ejer-rollen før `SET ROLE`, fordi
`authenticated` ikke må læse `change_set`. Ellers fejler scriptet (exit 3), og løkken stopper.

```sql
\set ON_ERROR_STOP on
SELECT count(*) = 1 AS fase2b FROM change_set
 WHERE id = :cs AND operation = 'red_ret_ejerforhold' \gset
\if :fase2b
BEGIN;
SELECT set_config('request.jwt.claim.sub', (SELECT id::text FROM profiles WHERE rolle = 'redaktion' ORDER BY id LIMIT 1), true) \gset
SET LOCAL ROLE authenticated;
SELECT :cs AS saet, public.red_fortryd_change_set(:cs)::text AS svar;
COMMIT;
\else
\echo 'STOP: sæt' :cs 'er ikke et red_ret_ejerforhold-sæt; intet fortrudt'
SELECT 'IKKE_FASE2B_SAET'::int;
\endif
```

```sh
while read cs; do
  psql -XAtq -v ON_ERROR_STOP=1 -v cs="$cs" -f ~/.private/godser-471/fortryd-et-saet-2b.sql || break
done < ~/.private/godser-471/fase2b-fortryd-ids.txt
```

Hver linje skal vise sættets id og `"divergenser": 0`.

## Efter

- Relationerne har igen deres periode fra før fase 2b. For B-rækken er den igen tom. Konklusionerne peger på de gamle
  påstande, og de nye påstande og citationer er væk, også den udledte citation.
- `kilde_hash.fase2b` er igen planens: `python3 -I tools/godser-471/fase2b.py --print-hash-sql`, kørt som ejer-rollen.
- Derefter kan fase 2 fortrydes efter sin egen runbook.

## Prøvet 2026-12-01

Lokalt på en kopi af prod-kopien `g471f2b_prodkopi_20261201071631` (`g471f2b_t_e2e`), med en opdigtet svarfil. Den
godtog alle forvalgte forslag plus B-forslaget og lod resten stå uændret.

- **Plan og runbook:** 11 rækker (10 A og 1 B). Runbooket var byte-identisk ved to genereringer.
- **Prøven** (`…-proeve.sql`): alle kontroller bestod, og den endte med den forventede fejl `FASE2B_PROEVE`. Tabellerne
  var bagefter uændrede.
- **Kørslen:** 11 ændringssæt, ét pr. række. A-sættene havde 4 hændelser hver. B-sættet havde 5:
  `assertion INSERT, citation INSERT, conclusion UPDATE, relation UPDATE, citation UPDATE`. B-rækkens valgte citation
  havde `source_id`, `side` og `kvalitet` NULL og teksten »Udledt af redaktionen: forgængerens død (†2002)«.
  A-rækkerne beholdt DAA 2018-20 som kilde.
- **Hel fortryd** (11 sæt baglæns, løkken ovenfor) gav 11 af 11 med `"divergenser": 0`. Bagefter var relation,
  assertion, citation, conclusion, estate, person og narrative række for række identiske med før kørslen (md5 over
  hele rækkerne og antal). Ingen citation med »Udledt af redaktionen« var tilbage, og B-rækken var igen uden periode
  med sin gamle valgte påstand.
