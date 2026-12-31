-- KUN på generalprøvens lokale kopi; skriver, og rulles altid tilbage af koer-blok.zsh. Køres før og efter blokken tillaeg-kerne, og de to udskrifter skal være
-- ens: kan hver udgivet import stadig fortrydes, og sletter fortrydelsen præcis det samme? Linjerne (kun i udskriftsfilen; id'er, tabelnavne, antal og summer):
--   BEREGN <import> <preview> <sæt> <afvigelser>        private.import_fortryd_beregn, som den svarer nu
--   HELT <import> <tabel> <rækker tilbage> <deres sum> <nye rækker>     efter skjul og fortryd med databasens egne writere, i en indre transaktion
--   HELT <import> AFVIST <kode>                         fortrydelsen blev afvist (fx fordi en rettelse eller 14 dage har lukket den)
-- Skjul og fortryd køres som en redaktør, der findes på kopien; intet af det bliver stående.
--   TK_GP_IKKE_KOPI  filen er kørt mod andet end generalprøvens kopi
--   TK_GP_REDAKTOER  kopien har ingen bruger med rollen redaktion
\set ON_ERROR_STOP on
CREATE FUNCTION pg_temp.tk_raekker(p_til text) RETURNS void LANGUAGE plpgsql SET timezone = 'UTC' AS $$
DECLARE r record;
BEGIN
  FOR r IN SELECT format('%I.%I', n.nspname, c.relname) AS rel FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname IN ('public', 'private') AND c.relkind IN ('r', 'p') AND NOT c.relispartition LOOP
    -- Uden tomme felter: blokken giver private.creation_import_godkendelse to kolonner, der er tomme for en bog.
    EXECUTE format('INSERT INTO pg_temp.%I SELECT %L, md5(jsonb_strip_nulls(to_jsonb(t))::text), count(*) FROM %s t GROUP BY 2', p_til, r.rel, r.rel);
  END LOOP;
END $$;
DO $tk_fortryd$
DECLARE i private.creation_import%ROWTYPE; v_uid uuid; v_ud text := ''; v jsonb; v_op text; v_el jsonb; v_m text; v_p text; v_auth uuid; v_batch uuid; v_kode text; v_del text; v_helt integer := 0; v_n integer := 0;
BEGIN
  IF inet_server_addr() IS NOT NULL OR current_database() !~ '_gp_[0-9]{14}$' THEN RAISE EXCEPTION 'TK_GP_IKKE_KOPI' USING ERRCODE = '55000'; END IF;
  SELECT id INTO v_uid FROM public.profiles WHERE rolle = 'redaktion' ORDER BY id LIMIT 1;
  IF v_uid IS NULL THEN RAISE EXCEPTION 'TK_GP_REDAKTOER' USING ERRCODE = '55000'; END IF;
  PERFORM set_config('request.jwt.claim.sub', v_uid::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_uid)::text, true);
  CREATE TEMP TABLE tk_foer(tabel text, sum text, n bigint) ON COMMIT DROP;
  CREATE TEMP TABLE tk_efter(tabel text, sum text, n bigint) ON COMMIT DROP;
  PERFORM pg_temp.tk_raekker('tk_foer');
  FOR i IN SELECT * FROM private.creation_import WHERE status = 'publiceret' ORDER BY id LOOP
    v_n := v_n + 1;
    v := private.import_fortryd_beregn(i.id);
    v_ud := v_ud || format(E'BEREGN %s %s %s %s\n', i.id, v->>'preview_sha256', v->>'saet_sha256',
      (SELECT coalesce(string_agg(art || '=' || n, ',' ORDER BY art), 'ingen') FROM (SELECT coalesce(a->>'art', '?') || coalesce('/' || (a->>'grund'), '') AS art, count(*) AS n FROM jsonb_array_elements(v->'afvigelser') a GROUP BY 1) q));
    v_del := '';
    BEGIN
      FOREACH v_op IN ARRAY ARRAY['hide', 'reverse'] LOOP
        v_el := jsonb_build_object('import-' || v_op || ':' || i.import_key, jsonb_build_object('status_foer', (SELECT status FROM private.creation_import WHERE id = i.id),
          'overgang_nr', (SELECT count(*) FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id JOIN private.reimport_authorization a ON a.id = b.authorization_id
                           WHERE c.import_id = i.id AND a.expected_counts ?| ARRAY['import_activate', 'import_hide', 'import_reverse'])));
        v_m := encode(sha256(convert_to('generalproeve:' || v_op || i.id, 'UTF8')), 'hex');
        v_p := CASE v_op WHEN 'reverse' THEN public.red_fortryd_import_preview(i.id)->>'preview_sha256' ELSE v_m END;
        v_auth := public.red_authorize_import_reimport(v_m, v_p, jsonb_build_object('database_name', current_database(), 'system_identifier', (pg_control_system()).system_identifier::text)::text,
          i.source_id, i.profiles#>>'{0,profile_id}', i.profiles#>>'{0,profile_sha256}', jsonb_build_object('person_creates', 0, 'source_evidence', 0, 'import_' || v_op, 1), v_el,
          gen_random_uuid(), clock_timestamp() + interval '1 hour', i.id, NULL, NULL);
        v_batch := public.red_begin_import_overgang(i.id, v_auth, v_m, v_p);
        EXECUTE format('SELECT public.red_apply_reimport_import_%s($1, $2, $3)', v_op) USING v_batch, 'import-' || v_op || ':' || i.import_key, v_el->('import-' || v_op || ':' || i.import_key);
        PERFORM public.red_finalize_import_batch(v_batch);
      END LOOP;
      SET CONSTRAINTS ALL IMMEDIATE;
      PERFORM pg_temp.tk_raekker('tk_efter');
      SELECT string_agg(format(E'HELT %s %s %s %s %s\n', i.id, tabel, tilbage, coalesce(sum, '-'), nye), '' ORDER BY tabel COLLATE "C") INTO v_del FROM (
        SELECT coalesce(f.tabel, e.tabel) AS tabel, coalesce(sum(least(f.n, e.n)) FILTER (WHERE f.n IS NOT NULL AND e.n IS NOT NULL), 0) AS tilbage, md5(string_agg(f.sum || least(f.n, e.n), '' ORDER BY f.sum) FILTER (WHERE f.n IS NOT NULL AND e.n IS NOT NULL)) AS sum,
               sum(greatest(coalesce(e.n, 0) - coalesce(f.n, 0), 0)) AS nye
          FROM tk_foer f FULL JOIN tk_efter e ON (e.tabel, e.sum) = (f.tabel, f.sum) GROUP BY 1) q;
      RAISE EXCEPTION 'TK_RULLES_TILBAGE';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM = 'TK_RULLES_TILBAGE' THEN v_helt := v_helt + 1;
      ELSE v_del := format(E'HELT %s AFVIST %s\n', i.id, coalesce(substring(SQLERRM FROM '^[A-Z][A-Z0-9_]+'), SQLSTATE)); END IF;
    END;
    v_ud := v_ud || v_del;
  END LOOP;
  PERFORM set_config('tkddl.fortryd', v_ud || format(E'ANTAL importer_beregnet %s\nANTAL importer_fortrudt_helt %s', v_n, v_helt), true);
END
$tk_fortryd$;
SELECT current_setting('tkddl.fortryd');
SELECT 'OK fortryd_import: hver udgivet import er beregnet';
