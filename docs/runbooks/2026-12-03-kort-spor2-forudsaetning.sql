-- Kortvisning spor 2: FORUDSÆTNING før blokken `kort-spor2-koordinater` (spec
-- docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md, A »Ældre rækker og snapshots«). KUN LÆSNING: én
-- SELECT, ingen midlertidige tabeller, ingen SET, ingen skrivning. Kan køres i en read-only session mod prod (Supabase-MCP
-- `supabase` execute_sql med filens indhold, eller psql -X -At -v ON_ERROR_STOP=1 -f <fil>). Controlleren kører den
-- før generalprøven og igen før prod-DDL. Læser kun kolonner, der fandtes før blokken (og nøgler i snapshots), så den
-- virker både før og efter blokken.
--
-- Udskriver præcis én linje:  KORT_SPOR2_FORUDSAETNING brud=<n> koordinatændringer=<m> live_brud=<k> 7b_finaliseret=<f>
-- Forventet i prod: brud=0 koordinatændringer=0 live_brud=0 7b_finaliseret=0 (ingen writer skriver place i et
-- ændringssæt, de 3 eksisterende koordinater har ingen journal, place.type er NULL overalt, og ingen 7b-batch har
-- finaliseret en skrivning på place/estate). **Er et af de fire tal > 0, stopper byggeren, og spec'en tages op igen
-- (spec A).**
--
-- 7b_finaliseret = antal rækker i private.creation_import_write med tabel place eller estate og gemt after_sha256 (sat af
-- red_finalize_import_batch over hele rækken, creation_import_after_sha). DDL-blokken tilføjer kolonner og backfiller
-- rækker, så en allerede gemt sha ville ikke længere passe, og 7b's fortrydelse ville kræve force. > 0 = DDL'en skulle
-- have gået forud for 7b-finaliseringen: stop. Kræver private.creation_import_write (7b L0, i prod 2/12).
--
-- brud = antal change_event-rækker med tabel = 'place', hvor `foer` eller `efter` bryder mindst én af blokkens nye regler.
-- Et snapshot er det, fortryd ville skrive tilbage; reglerne er derfor målt på hvert snapshot for sig:
--   - domæner: type ∉ place_type, koord_kilde ∉ koord_kilde, koord_sikkerhed ∉ koord_sikkerhed (NULL og manglende nøgle
--     tilladt). Listerne er skrevet ud her, for vocab har dem ikke før blokken;
--   - wikidata_qid uden formen Q + tal (kun hvis nøglen findes);
--   - lat/lon-par: den ene sat uden den anden;
--   - koordinat ⇒ proveniens: lat er sat, men koord_kilde eller koord_sikkerhed er NULL eller mangler som nøgle. Et
--     snapshot fra før blokken (uden nøglerne) med lat tæller altså som brud: fortryd ville genskabe koordinaten under
--     den proveniens, rækken har nu;
--   - land/region med koordinat;
--   - parent_id = id, eller parent_id-cyklus: fra snapshottets parent_id op ad place.parent_id, som det står nu (højst 32
--     led, som triggeren trg_place_domaene), når man tilbage til snapshottets id.
-- koordinatændringer = antal change_event-rækker med tabel = 'place', hvor lat eller lon er forskellig mellem foer og
-- efter (tekstværdien; manglende snapshot eller nøgle = NULL). En INSERT eller DELETE af et sted med koordinat tæller med,
-- et sted uden koordinat gør ikke.
-- live_brud = antal place-rækker, som de står nu, der ville gøre blokken eller verify-enheden kort-spor2-koordinater rød:
-- type ∉ place_type (CHECK'erne dækker ikke type, og triggeren ser kun nye skrivninger), lat/lon-par brudt, land/region
-- med koordinat, eller rækken ligger på en parent_id-cyklus (også parent_id = id; højst 33 led som enheden).
-- Afprøvet af tests/sql/test-kort-spor2-upgrade.sh (trin 2): 0/0/0 på en prod-formet base, og de forventede tal på
-- syntetiske events og rækker, der bryder hver regel for sig (i transaktioner, der rulles tilbage).
WITH RECURSIVE ev AS (
  SELECT e.id, e.foer, e.efter FROM public.change_event e WHERE e.tabel = 'place'
), snap AS (
  SELECT ev.id AS event_id, x.s FROM ev CROSS JOIN LATERAL (VALUES (ev.foer), (ev.efter)) x(s) WHERE x.s IS NOT NULL
), op(event_id, maal, cur, n) AS (
  SELECT snap.event_id, (snap.s->>'id')::bigint, (snap.s->>'parent_id')::bigint, 1
    FROM snap WHERE snap.s->>'parent_id' IS NOT NULL AND snap.s->>'id' IS NOT NULL
  UNION ALL
  SELECT op.event_id, op.maal, p.parent_id, op.n + 1
    FROM op JOIN public.place p ON p.id = op.cur
   WHERE op.cur <> op.maal AND op.n < 32 AND p.parent_id IS NOT NULL
), brud AS (
  SELECT snap.event_id FROM snap
   WHERE (snap.s->>'type' IS NOT NULL AND snap.s->>'type' NOT IN
            ('gods','kirke','bygning','gade','bydel','by','sogn','herred','amt','land','region','andet'))
      OR (snap.s->>'koord_kilde' IS NOT NULL AND snap.s->>'koord_kilde' NOT IN ('wikidata','redaktoer','tng','ukendt'))
      OR (snap.s->>'koord_sikkerhed' IS NOT NULL AND snap.s->>'koord_sikkerhed' NOT IN ('sikker','omtrentlig'))
      OR (snap.s->>'wikidata_qid' IS NOT NULL AND snap.s->>'wikidata_qid' !~ '^Q[1-9][0-9]*$')
      OR ((snap.s->>'lat' IS NULL) <> (snap.s->>'lon' IS NULL))
      OR (snap.s->>'lat' IS NOT NULL AND (snap.s->>'koord_kilde' IS NULL OR snap.s->>'koord_sikkerhed' IS NULL))
      OR (snap.s->>'type' IN ('land','region') AND snap.s->>'lat' IS NOT NULL)
  UNION
  SELECT op.event_id FROM op WHERE op.cur = op.maal
), lop(start, cur, n) AS (
  SELECT p.id, p.parent_id, 1 FROM public.place p WHERE p.parent_id IS NOT NULL
  UNION ALL
  SELECT lop.start, q.parent_id, lop.n + 1
    FROM lop JOIN public.place q ON q.id = lop.cur
   WHERE lop.cur <> lop.start AND lop.n < 33 AND q.parent_id IS NOT NULL
), live AS (
  SELECT p.id FROM public.place p
   WHERE (p.type IS NOT NULL AND p.type NOT IN
            ('gods','kirke','bygning','gade','bydel','by','sogn','herred','amt','land','region','andet'))
      OR ((p.lat IS NULL) <> (p.lon IS NULL))
      OR (p.type IN ('land','region') AND p.lat IS NOT NULL)
  UNION
  SELECT lop.start FROM lop WHERE lop.cur = lop.start
)
SELECT format('KORT_SPOR2_FORUDSAETNING brud=%s koordinatændringer=%s live_brud=%s 7b_finaliseret=%s',
              (SELECT count(DISTINCT b.event_id) FROM brud b),
              (SELECT count(*) FROM ev
                WHERE ev.foer->>'lat' IS DISTINCT FROM ev.efter->>'lat'
                   OR ev.foer->>'lon' IS DISTINCT FROM ev.efter->>'lon'),
              (SELECT count(*) FROM live),
              (SELECT count(*) FROM private.creation_import_write w
                WHERE w.tabel IN ('place','estate') AND w.after_sha256 IS NOT NULL)) AS forudsaetning;
