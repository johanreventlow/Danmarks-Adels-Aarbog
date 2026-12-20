-- Generalprøvens måling af importens overgange (7b L1b, Task 19; slutreview fund 4). KUN på en lokal kopi, ALDRIG i prod.
-- Kræver begge blokke. Én opdigtet import (testfixturerne fra tests/sql/import-kontrol, negative id'er, opdigtede navne) skrives,
-- aktiveres, skjules, previewes og fortrydes gennem de rigtige writere i ÉN transaktion, der rulles tilbage. Udskriver kun
-- tider og tællinger (L1B_MAAL-linjer), aldrig rækkeindhold. Hver overgang holder change_set ACCESS EXCLUSIVE fra sin lås til
-- transaktionens slutning; i drift er en overgang sin egen transaktion, så overgangens tid er den tid, redaktionens writere venter.
--   psql -X -v ON_ERROR_STOP=1 -d <kopi> -f docs/runbooks/2026-12-20-7b-l1b-maaling.sql
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
SET LOCAL client_min_messages = warning;
\ir ../../tests/sql/import-kontrol/fortryd-alt.sql
SET LOCAL client_min_messages = notice;
DO $l1b_maal$
DECLARE s jsonb; v_imp uuid; t timestamptz; v jsonb; v_ms numeric; v_n bigint;
BEGIN
  t := clock_timestamp();
  s := pg_temp.ak_alt(95); v_imp := (s->>'import')::uuid;
  RAISE NOTICE 'L1B_MAAL skriv_import: % ms (personer %, skrivelisten % rækker)',
    round(extract(epoch FROM clock_timestamp() - t) * 1000),
    (SELECT count(*) FROM jsonb_object_keys(s->'personer')),
    (SELECT count(*) FROM private.creation_import_write w WHERE w.import_id = v_imp);

  t := clock_timestamp();
  PERFORM pg_temp.ak_overgang(v_imp, 'activate', 'l1b-maal-a');
  RAISE NOTICE 'L1B_MAAL aktiver (change_set AE): % ms, status %',
    round(extract(epoch FROM clock_timestamp() - t) * 1000), (SELECT status FROM private.creation_import WHERE id = v_imp);

  t := clock_timestamp();
  PERFORM private.import_vindue_vurder(v_imp, false);
  RAISE NOTICE 'L1B_MAAL vindue_vurder: % ms (change_event % rækker)',
    round(extract(epoch FROM clock_timestamp() - t) * 1000), (SELECT count(*) FROM public.change_event);

  t := clock_timestamp();
  PERFORM pg_temp.ak_overgang(v_imp, 'hide', 'l1b-maal-h');
  RAISE NOTICE 'L1B_MAAL skjul (change_set AE): % ms, status %',
    round(extract(epoch FROM clock_timestamp() - t) * 1000), (SELECT status FROM private.creation_import WHERE id = v_imp);

  t := clock_timestamp();
  v := pg_temp.fo_preview(v_imp);
  RAISE NOTICE 'L1B_MAAL preview: % ms (nøgler: %, preview_sha256 %)',
    round(extract(epoch FROM clock_timestamp() - t) * 1000),
    (SELECT string_agg(k, ',' ORDER BY k) FROM jsonb_object_keys(v) k),
    CASE WHEN v->>'preview_sha256' ~ '^[0-9a-f]{64}$' THEN 'sat' ELSE 'MANGLER' END;

  t := clock_timestamp();
  PERFORM pg_temp.fo_fortryd(v_imp, 'l1b-maal-f');
  SELECT count(*) INTO v_n FROM private.creation_import_fortrydelse_raekke r
    JOIN private.creation_import_fortrydelse f ON f.id = r.fortrydelse_id WHERE f.import_id = v_imp;
  RAISE NOTICE 'L1B_MAAL fortryd (change_set AE): % ms, status %, rækkekopier %',
    round(extract(epoch FROM clock_timestamp() - t) * 1000), (SELECT status FROM private.creation_import WHERE id = v_imp), v_n;
  IF (SELECT status FROM private.creation_import WHERE id = v_imp) <> 'fortrudt' THEN
    RAISE EXCEPTION 'L1B_MAAL_FEJL: importen blev ikke fortrudt';
  END IF;
  RAISE NOTICE 'L1B_MAAL_OK';
END
$l1b_maal$;
ROLLBACK;
