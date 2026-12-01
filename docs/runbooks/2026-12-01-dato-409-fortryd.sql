-- #409: fortryd 1939's læste datogrænser. Finder selv sættene i databasen (ingen udskrift nødvendig).
-- Kør som ejer-rollen (psql, ikke Supabases SQL-editor: filen bruger psql-variabler):
--   alle resterende:  psql -X -v ON_ERROR_STOP=1 -f 2026-12-01-dato-409-fortryd.sql
--   ét sæt:           psql -X -v ON_ERROR_STOP=1 -v saet=6886 -f 2026-12-01-dato-409-fortryd.sql
--   et id-interval:   psql -X -v ON_ERROR_STOP=1 -v fra=6204 -v til=6500 -f 2026-12-01-dato-409-fortryd.sql
--   prøve (rulles tilbage): -f 2026-12-01-dato-409-fortryd-proeve.sql (sætter proeve og kører denne fil)
-- Valg: change_set med operation 'red_ret_datolaesning' og summary 'datolaesning-v1: …', som endnu ikke er fortrudt (intet
-- sæt har reverterer_id = sættet). Fortrydes nyeste først. Idempotent: en ny kørsel finder 0 sæt og lykkes. Kan en kørsel
-- ikke nå det hele inden for loftet (110 s), er den rullet tilbage; kør igen med -v fra/til i mindre bidder.
-- Journalrækkerne (paastand_korrektion) slettes ikke; de står som fortrudt. Samtidige redaktørskrivninger kan deadlocke
-- (40P01, #397 R37B-6): kør kun, når ingen anden redigerer. Kræver projektejerens ja.
\if :{?saet} \else \set saet '' \endif
\if :{?fra} \else \set fra '' \endif
\if :{?til} \else \set til '' \endif
BEGIN;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '110s';
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
SELECT set_config('d409.saet', :'saet', true), set_config('d409.fra', :'fra', true), set_config('d409.til', :'til', true);
DO $d409f$
DECLARE
  v_saet text := nullif(current_setting('d409.saet', true), '');
  v_fra text := nullif(current_setting('d409.fra', true), '');
  v_til text := nullif(current_setting('d409.til', true), '');
  v_ids bigint[]; v_id bigint; v_r jsonb; v_n int := 0; v_div int := 0;
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'DATO409_FORTRYD_AKTOER: aktøren er ikke redaktion — intet fortrudt';
  END IF;
  IF v_saet IS NOT NULL AND (v_fra IS NOT NULL OR v_til IS NOT NULL) THEN
    RAISE EXCEPTION 'DATO409_FORTRYD_VALG: brug enten saet eller fra/til';
  END IF;
  SELECT coalesce(array_agg(cs.id ORDER BY cs.id DESC), ARRAY[]::bigint[]) INTO v_ids
    FROM public.change_set cs
   WHERE cs.operation = 'red_ret_datolaesning' AND cs.summary LIKE 'datolaesning-v1: %'
     AND cs.reverterer_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)
     AND (v_saet IS NULL OR cs.id = v_saet::bigint)
     AND (v_fra IS NULL OR cs.id >= v_fra::bigint)
     AND (v_til IS NULL OR cs.id <= v_til::bigint);
  IF v_saet IS NOT NULL AND cardinality(v_ids) = 0 THEN
    RAISE NOTICE 'DATO409_FORTRYD: sæt % findes ikke som ufortrudt datolaesning-sæt — intet at gøre', v_saet;
  END IF;
  FOREACH v_id IN ARRAY v_ids LOOP
    SET LOCAL ROLE authenticated;
    v_r := public.red_fortryd_change_set(v_id);
    RESET ROLE;
    v_n := v_n + 1;
    IF coalesce((v_r->>'divergenser')::int, 0) <> 0 THEN v_div := v_div + 1; END IF;
  END LOOP;
  IF v_div > 0 THEN
    RAISE EXCEPTION 'DATO409_FORTRYD: % af % sæt gav divergenser — intet fortrudt', v_div, v_n;
  END IF;
  RAISE NOTICE 'DATO409_FORTRYD: % sæt fortrudt, 0 divergenser', v_n;
END $d409f$;
SELECT count(*) AS resterende_ufortrudte_saet FROM public.change_set cs
 WHERE cs.operation = 'red_ret_datolaesning' AND cs.summary LIKE 'datolaesning-v1: %' AND cs.reverterer_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id);
\if :{?proeve}
ROLLBACK;
\else
COMMIT;
\endif
