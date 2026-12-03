-- Kort spor 2 (Wikidata): FORTRYD datablokken (spec G.4). Generisk, uden data: finder selv sættene i databasen.
-- Sættene: change_set med operation 'kort_spor2' og summary 'kort-spor2: <art> <id>' (tools/kort-wikidata/runbook.py;
-- tabellen har ingen kolonne »beskrivelse«), som ikke selv er en fortrydelse og endnu ikke er fortrudt. Nyeste først.
-- DDL'en (blokken kort-spor2-koordinater) bliver stående; den fortrydes af 2026-12-03-kort-spor2-ddl-fortryd.sql.
--
-- Kør som ejer-rollen (psql, ikke Supabases SQL-editor: filen bruger psql's \if), kun på projektejerens ja:
--   prøve (rulles tilbage): psql -X -v ON_ERROR_STOP=1 -v proeve=1 -f docs/runbooks/2026-12-03-kort-spor2-fortryd.sql
--   kørsel:                  psql -X -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-03-kort-spor2-fortryd.sql
-- Idempotent: en ny kørsel finder kun de sæt, der endnu ikke er fortrudt.
--
-- Hvad filen gør, i rækkefølge (alt i ÉN transaktion):
--   1. Aktøren er den første redaktionsprofil (KORT_SPOR2_FORTRYD_AKTOER, hvis der ingen er); inventaret
--      private.place_henvisninger skal findes (KORT_SPOR2_FORTRYD_DDL_MANGLER).
--   2. Ingen aktive redaktører (spec G.4): LOCK TABLE public.change_set IN SHARE MODE NOWAIT. Et ændringssæt, en anden
--      session har åbnet og ikke committet, holder ROW EXCLUSIVE på change_set; så afvises kørslen straks med
--      KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER, og intet er fortrudt. Låsen holdes til COMMIT: ingen ny redaktørskrivning
--      (alle red_* åbner et ændringssæt) kan begynde, mens filen tjekker henvisninger og fortryder. Læsere påvirkes ikke.
--   3. Pr. sæt, nyeste først:
--      a. Har sættet indsat steder (place-INSERT), tjekkes hvert steds indgående henvisninger med
--         private.place_henvisninger (kaldt som ejer). Sættets egne rækker trækkes fra pr. kilde: estate.godssted_id fra
--         sættets godser og place.parent_id fra sættets steder, som stadig peger på stedet. Er resten > 0 (fx et senere
--         faktum med sted_id = stedet), springes sættet over med NOTICE KORT_SPOR2_FORTRYD_AFVIST. Et sted-id, der
--         mangler (NULL) i hændelsen, afvises også: place_henvisninger(NULL) giver 0 rækker og ville se »frit« ud.
--      b. public.red_fortryd_change_set(sæt) UDEN force. Afviser den sættet, fordi en nyere ændring rører en af dets
--         rækker (»FEJL: nyere ændring rører …«), eller fordi en fremmednøgle stadig peger på et sted, det ville slette
--         (23503), springes sættet over med NOTICE KORT_SPOR2_FORTRYD_DIVERGENS; dets delvise fortrydelse rulles tilbage
--         (undertransaktion). Enhver anden fejl (lock timeout, baglås …) stopper hele kørslen, og intet er fortrudt.
--   4. Til sidst listen over sprungne sæt og linjen KORT_SPOR2_FORTRYD fortrudt=<n> sprunget=<m> <fuld|delvis>:
--      »fuld« kun når m = 0; ellers »delvis«, og de sprungne sæt står i listen.
BEGIN;
SET LOCAL lock_timeout = '10s';
SET LOCAL statement_timeout = '110s';
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $kortspor2f$
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'KORT_SPOR2_FORTRYD_AKTOER: aktøren er ikke redaktion — intet fortrudt' USING ERRCODE = '42501';
  END IF;
  IF to_regprocedure('private.place_henvisninger(bigint)') IS NULL THEN
    RAISE EXCEPTION 'KORT_SPOR2_FORTRYD_DDL_MANGLER: private.place_henvisninger findes ikke — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
  BEGIN
    LOCK TABLE public.change_set IN SHARE MODE NOWAIT;
  EXCEPTION WHEN lock_not_available THEN
    RAISE EXCEPTION 'KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER: en anden session har et aktivt ændringssæt — kør i et vindue uden aktive redaktører; intet fortrudt'
      USING ERRCODE = '55P03';
  END;
END $kortspor2f$;
CREATE TEMP TABLE ks2f_sprunget (saet bigint PRIMARY KEY, kode text NOT NULL, grund text NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE ks2f_fortrudt (saet bigint PRIMARY KEY, reversal bigint NOT NULL) ON COMMIT DROP;
DO $kortspor2f$
DECLARE
  v_id bigint; v_p record; v_k record; v_egne bigint; v_rest bigint; v_afvist text; v_r jsonb; v_msg text;
  v_state text;
BEGIN
  FOR v_id IN
    SELECT cs.id FROM public.change_set cs
     WHERE cs.operation = 'kort_spor2' AND cs.summary LIKE 'kort-spor2: %'
       AND cs.reverterer_id IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)
     ORDER BY cs.id DESC
  LOOP
    v_afvist := NULL;
    -- a. Indgående henvisninger til de steder, sættet har indsat.
    FOR v_p IN
      SELECT DISTINCT (ce.row_pk->>'id')::bigint AS id FROM public.change_event ce
       WHERE ce.change_set_id = v_id AND ce.tabel = 'place' AND ce.op = 'INSERT'
       ORDER BY 1
    LOOP
      IF v_p.id IS NULL THEN
        v_afvist := coalesce(v_afvist || '; ', '') || 'et indsat steds id mangler i hændelsen';
        CONTINUE;
      END IF;
      v_rest := 0;
      FOR v_k IN SELECT h.kilde, h.antal FROM private.place_henvisninger(v_p.id) h LOOP
        v_egne := 0;
        IF v_k.kilde = 'estate.godssted_id' THEN
          SELECT count(*) INTO v_egne FROM public.estate e
           WHERE e.godssted_id = v_p.id
             AND e.id IN (SELECT (ce.row_pk->>'id')::bigint FROM public.change_event ce
                           WHERE ce.change_set_id = v_id AND ce.tabel = 'estate');
        ELSIF v_k.kilde = 'place.parent_id' THEN
          SELECT count(*) INTO v_egne FROM public.place p
           WHERE p.parent_id = v_p.id
             AND p.id IN (SELECT (ce.row_pk->>'id')::bigint FROM public.change_event ce
                           WHERE ce.change_set_id = v_id AND ce.tabel = 'place');
        END IF;
        IF v_k.antal - v_egne > 0 THEN
          v_rest := v_rest + (v_k.antal - v_egne);
          v_afvist := coalesce(v_afvist || '; ', '')
                      || format('sted %s har %s henvisning(er) fra %s uden for sættet', v_p.id, v_k.antal - v_egne, v_k.kilde);
        END IF;
      END LOOP;
    END LOOP;
    IF v_afvist IS NOT NULL THEN
      RAISE NOTICE 'KORT_SPOR2_FORTRYD_AFVIST sæt %: %', v_id, v_afvist;
      INSERT INTO pg_temp.ks2f_sprunget VALUES (v_id, 'KORT_SPOR2_FORTRYD_AFVIST', v_afvist);
      CONTINUE;
    END IF;
    -- b. Fortryd uden force; kun divergens og en fremmednøgle i brug springer sættet over.
    BEGIN
      v_r := public.red_fortryd_change_set(v_id, false);
      IF coalesce((v_r->>'divergenser')::int, -1) <> 0 OR (v_r->>'reversal_change_set') IS NULL THEN
        RAISE EXCEPTION 'KORT_SPOR2_FORTRYD_KONTROL: sæt % gav %', v_id, v_r;
      END IF;
      INSERT INTO pg_temp.ks2f_fortrudt VALUES (v_id, (v_r->>'reversal_change_set')::bigint);
    EXCEPTION
      WHEN foreign_key_violation OR raise_exception THEN
        GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_state = RETURNED_SQLSTATE;
        IF v_state = '23503' OR v_msg LIKE 'FEJL: nyere ændring rører %' THEN
          RAISE NOTICE 'KORT_SPOR2_FORTRYD_DIVERGENS sæt %: %', v_id, v_msg;
          INSERT INTO pg_temp.ks2f_sprunget VALUES (v_id, 'KORT_SPOR2_FORTRYD_DIVERGENS', v_msg);
        ELSE
          RAISE;
        END IF;
    END;
  END LOOP;
  RAISE NOTICE 'KORT_SPOR2_FORTRYD fortrudt=% sprunget=% %', (SELECT count(*) FROM pg_temp.ks2f_fortrudt),
    (SELECT count(*) FROM pg_temp.ks2f_sprunget),
    CASE WHEN EXISTS (SELECT 1 FROM pg_temp.ks2f_sprunget) THEN 'delvis' ELSE 'fuld' END;
END $kortspor2f$;
SELECT format('%s sæt %s: %s', kode, saet, grund) AS sprunget FROM pg_temp.ks2f_sprunget ORDER BY saet DESC;
SELECT format('KORT_SPOR2_FORTRYD fortrudt=%s sprunget=%s %s', (SELECT count(*) FROM pg_temp.ks2f_fortrudt),
              (SELECT count(*) FROM pg_temp.ks2f_sprunget),
              CASE WHEN EXISTS (SELECT 1 FROM pg_temp.ks2f_sprunget) THEN 'delvis' ELSE 'fuld' END) AS resultat;
\if :{?proeve}
ROLLBACK;
\else
COMMIT;
\endif
