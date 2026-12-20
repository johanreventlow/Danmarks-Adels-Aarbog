\set ON_ERROR_STOP on
SET search_path = public, extensions;

-- Godsernes fase 1, reviewets rester (#529): samtidigheden i redaktør-RPC'erne, bevist med to dblink-sessioner.
-- Kør på en frisk base efter schema.sql, db-migrations.sql og db-rls.sql, med dblink i extensions (som
-- run-db-verify-disposable.sql). Fixturerne skrives og committes gennem en tredje forbindelse (dblink-sessionerne kan
-- ikke se denne sessions ucommittede rækker) og fjernes igen til sidst, også ved fejl. Kun lokalt/CI.
--
-- S1-S5 (og S4b) er røde på kroppene fra før #529 (prods 946be96f) og grønne efter; S6 er grøn på begge (den beviser
-- låseordens-påstanden i blokken godser-fase1, ikke en regression):
--   S1 to sammenlægninger ind i samme gods uden sted: den anden venter i stedet for baglås (40P01).
--   S1b en kopi/»hører under« af en gård, der står åben, blokerer ikke en sammenlægning, som omskriver gårdens
--       hører_under (den låser gården FOR SHARE uden for id-orden); en skrivende lås på gården gav baglås.
--   S2 to identiske red_kopier_ejerforhold: ét ejerforhold, det andet kald returnerer det første kalds id.
--   S3 to identiske red_hoerer_under: én relation, samme id.
--   S4 et faktum på dubletten under en igangværende sammenlægning venter og afvises (ESTATE_ER_SAMMENLAGT).
--   S4b et link (tekstomtale) til dubletten under en igangværende sammenlægning venter og ender på den overlevende.
--   S5 en sammenlægning under en igangværende kobling venter og afvises (ESTATE_HAR_ANDRE_KOBLINGER).
--   S6 A → B og B → C samtidigt kan ikke begge lykkes, i begge rækkefølger (kommentaren i blokken godser-fase1).
--   S8 to identiske red_tilfoej_ejerforhold: ét ejerforhold, samme id, ét ændringssæt (kombinationslåsen).
--   S7 (#471 fase 2) en nulstilling af erhvervelsesmåden på et ejerforhold på dubletten under en igangværende
--       sammenlægning venter på godset og afvises rent (ESTATE_FLYT_SAMTIDIG, 40001); et nyt forsøg lykkes. Rød (baglås,
--       40P01) på kroppen fra før task 10c, der låste relationen før godset.
-- Barrieren er adfærd, ikke tid: B skal stå i pg_blocking_pids bag A, før A går videre. lock_timeout i
-- dblink-sessionerne gør en hængning til en fejl.

-- Kør p_sql i en dblink-session og returnér 'OK:<værdi>' eller 'ERR:<sqlstate>:<tekst>' (undertransaktion: sessionens
-- transaktion kan fortsætte efter en fejl). Oprettes i hver dblink-session (pg_temp er pr. session).
CREATE FUNCTION pg_temp.g529_proev_def() RETURNS text LANGUAGE sql AS $f$ SELECT $d$
CREATE FUNCTION pg_temp.proev(p_sql text) RETURNS text LANGUAGE plpgsql AS $p$
DECLARE v text;
BEGIN
  BEGIN
    EXECUTE p_sql INTO v;
    RETURN 'OK:' || coalesce(v, '');
  EXCEPTION WHEN OTHERS THEN
    RETURN 'ERR:' || SQLSTATE || ':' || SQLERRM;
  END;
END $p$
$d$ $f$;

CREATE FUNCTION pg_temp.g529_conn() RETURNS text LANGUAGE sql AS $f$
  SELECT format('dbname=%s port=%s host=%s', current_database(), current_setting('port'),
                split_part(current_setting('unix_socket_directories'), ',', 1));
$f$;

-- Fjern alt, testen kan have skrevet (også efter en afbrudt kørsel). Kører uden triggere (replica), så de uforanderlige
-- påstande og ændringssættene kan fjernes; rækkefølgen respekterer fremmednøglerne.
CREATE FUNCTION pg_temp.g529_ryd_sql() RETURNS text LANGUAGE sql AS $f$ SELECT $r$
DO $ryd$
DECLARE e bigint[] := ARRAY[-952931,-952932,-952941,-952942,-952951,-952952,-952961,-952962,-952963,-952964,-952971,-952972,
                            -952981,-952982,-952983,-952984,-952985,-952986,-952991,-952992,-952993,-952994,-952995,-952996,-952997];
BEGIN
  PERFORM set_config('session_replication_role', 'replica', true);
  CREATE TEMP TABLE g529_rel ON COMMIT DROP AS SELECT r.id FROM public.relation r
   WHERE (r.subjekt_type = 'estate' AND r.subjekt_id = ANY(e)) OR (r.objekt_type = 'estate' AND r.objekt_id = ANY(e))
      OR (r.subjekt_type = 'person' AND r.subjekt_id IN (-952911));
  CREATE TEMP TABLE g529_ass ON COMMIT DROP AS SELECT a.id FROM public.assertion a
   WHERE (a.target_type = 'relation' AND a.target_id IN (SELECT id FROM g529_rel))
      OR (a.target_type = 'fact' AND a.target_id IN (SELECT f.id FROM public.fact f WHERE f.subjekt_type = 'estate' AND f.subjekt_id = ANY(e)));
  -- Nulstillingens sæt har intet subjekt; det findes gennem sine hændelser på testens relationer.
  CREATE TEMP TABLE g529_cs ON COMMIT DROP AS SELECT cs.id FROM public.change_set cs
   WHERE (cs.subjekt_type = 'estate' AND cs.subjekt_id = ANY(e))
      OR (cs.operation = 'red_nulstil_erhvervelsesmaade' AND EXISTS (
            SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = cs.id AND ce.tabel = 'relation'
               AND (ce.row_pk->>'id')::bigint IN (SELECT id FROM g529_rel)));
  DELETE FROM public.change_event WHERE change_set_id IN (SELECT id FROM g529_cs);
  DELETE FROM public.change_set WHERE id IN (SELECT id FROM g529_cs);
  DELETE FROM public.citation WHERE assertion_id IN (SELECT id FROM g529_ass);
  DELETE FROM public.conclusion WHERE valgt_assertion_id IN (SELECT id FROM g529_ass)
     OR (target_type = 'relation' AND target_id IN (SELECT id FROM g529_rel));
  DELETE FROM public.assertion WHERE id IN (SELECT id FROM g529_ass);
  DELETE FROM public.relation WHERE id IN (SELECT id FROM g529_rel);
  DELETE FROM public.fact WHERE subjekt_type = 'estate' AND subjekt_id = ANY(e);
  DELETE FROM public.text_mention WHERE kilde_type = 'narrative' AND kilde_id = -952911;
  DELETE FROM public.narrative WHERE id = -952911;
  DELETE FROM public.estate WHERE id = ANY(e);
  DELETE FROM public.place WHERE id IN (-952921, -952922);
  DELETE FROM public.person WHERE id IN (-952911);
  DELETE FROM public.source WHERE id = -952901;
  DELETE FROM public.profiles WHERE id = '00000000-0000-0000-0000-0000000529a1';
  DELETE FROM auth.users WHERE id = '00000000-0000-0000-0000-0000000529a1';
END $ryd$
$r$ $f$;

-- Synkront kald i en dblink-session gennem proev.
CREATE FUNCTION pg_temp.g529_q(p_conn text, p_sql text) RETURNS text LANGUAGE sql AS $f$
  SELECT r FROM dblink(p_conn, format('SELECT pg_temp.proev(%L)', p_sql)) AS t(r text);
$f$;

-- Ny transaktion i en dblink-session med lås- og sætningsloft.
CREATE FUNCTION pg_temp.g529_begynd(p_conn text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM dblink_exec(p_conn, 'BEGIN');
  PERFORM dblink_exec(p_conn, 'SET LOCAL lock_timeout = ''5s''');
  PERFORM dblink_exec(p_conn, 'SET LOCAL statement_timeout = ''20s''');
END
$f$;

-- Vent til B står bag A i låsekøen. Er B færdig først, ventede B ikke på A (det er netop fejlen før #529).
CREATE FUNCTION pg_temp.g529_vent(p_hvad text, p_conn_b text, p_pid_a int, p_pid_b int) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_frist timestamptz := clock_timestamp() + interval '5 seconds'; v_r text;
BEGIN
  LOOP
    EXIT WHEN p_pid_a = ANY(pg_blocking_pids(p_pid_b));
    IF dblink_is_busy(p_conn_b) = 0 THEN
      SELECT r INTO v_r FROM dblink_get_result(p_conn_b) AS t(r text);
      PERFORM * FROM dblink_get_result(p_conn_b) AS t(r text);
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: % — B ventede ikke på A (B: %)', p_hvad, v_r;
    END IF;
    IF clock_timestamp() > v_frist THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: % — B stod ikke bag A i låsekøen efter 5 s', p_hvad;
    END IF;
    PERFORM pg_sleep(0.02);
  END LOOP;
END
$f$;

-- Hent B's svar (efter A's COMMIT), afgrænset i tid.
CREATE FUNCTION pg_temp.g529_hent(p_hvad text, p_conn text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_frist timestamptz := clock_timestamp() + interval '15 seconds'; v_r text;
BEGIN
  WHILE dblink_is_busy(p_conn) = 1 LOOP
    IF clock_timestamp() > v_frist THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: % — B blev ikke færdig efter 15 s', p_hvad; END IF;
    PERFORM pg_sleep(0.02);
  END LOOP;
  SELECT r INTO v_r FROM dblink_get_result(p_conn) AS t(r text);
  PERFORM * FROM dblink_get_result(p_conn) AS t(r text);
  RETURN v_r;
END
$f$;

-- A kører p_a synkront (transaktionen står åben), B sender p_b og skal vente på A; så committer A, og B's svar returneres
-- (B's transaktion committes også). p_forvent_a: præfiks, A's svar skal have.
CREATE FUNCTION pg_temp.g529_par(p_hvad text, p_a text, p_b text, p_pid_a int, p_pid_b int, OUT ra text, OUT rb text)
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.g529_begynd('g529_a');
  ra := pg_temp.g529_q('g529_a', p_a);
  IF ra NOT LIKE 'OK:%' THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: % — A fejlede: %', p_hvad, ra; END IF;
  PERFORM pg_temp.g529_begynd('g529_b');
  PERFORM dblink_send_query('g529_b', format('SELECT pg_temp.proev(%L)', p_b));
  PERFORM pg_temp.g529_vent(p_hvad, 'g529_b', p_pid_a, p_pid_b);
  PERFORM dblink_exec('g529_a', 'COMMIT');
  rb := pg_temp.g529_hent(p_hvad, 'g529_b');
  PERFORM dblink_exec('g529_b', 'COMMIT');
END
$f$;

DO $g529$
DECLARE
  v_uid text := '00000000-0000-0000-0000-0000000529a1';
  pa int; pb int; ra text; rb text; v_n bigint; c text;
  v_fejl text;
BEGIN
  IF to_regprocedure('dblink_connect(text,text)') IS NULL THEN
    RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: dblink mangler (CREATE EXTENSION dblink WITH SCHEMA extensions)';
  END IF;
  BEGIN
    PERFORM dblink_connect('g529_setup', pg_temp.g529_conn() || ' application_name=g529_setup');
    PERFORM dblink_exec('g529_setup', pg_temp.g529_ryd_sql());
    -- Fixturerne (committet). Godserne har faste negative id'er; RPC'ernes egne rækker fjernes via godserne.
    PERFORM dblink_exec('g529_setup', format($s$
      INSERT INTO auth.users(id, email) VALUES (%1$L, 'g529@test.invalid');
      INSERT INTO public.profiles(id, rolle, email) VALUES (%1$L, 'redaktion', 'g529@test.invalid');
      INSERT INTO public.source(id, slags, titel) VALUES (-952901, 'bog', '__g529_kilde__');
      INSERT INTO public.place(id, navn) VALUES (-952921, '__g529_sted_a__'), (-952922, '__g529_sted_b__');
      INSERT INTO public.person(id, levende) VALUES (-952911, false);
      INSERT INTO public.narrative(id, subjekt_type, subjekt_id, tekst) VALUES (-952911, 'person', -952911, '__g529_bærer__');
      INSERT INTO public.estate(id, navn, slags, sted_id) VALUES
        (-952931, '__g529_s1_til__', 'gård', NULL), (-952932, '__g529_s1_fra__', 'gård', -952922),
        (-952941, '__g529_s2_kilde__', 'gård', NULL), (-952942, '__g529_s2_til__', 'gård', NULL),
        (-952951, '__g529_s3_gaard__', 'gård', NULL), (-952952, '__g529_s3_majorat__', 'grevskab', NULL),
        (-952961, '__g529_s4_fra__', 'gård', NULL), (-952962, '__g529_s4_til__', 'gård', NULL),
        (-952963, '__g529_s4b_fra__', 'gård', NULL), (-952964, '__g529_s4b_til__', 'gård', NULL),
        (-952971, '__g529_s5_fra__', 'gård', NULL), (-952972, '__g529_s5_til__', 'gård', NULL),
        (-952981, '__g529_s6_a__', 'gård', NULL), (-952982, '__g529_s6_b__', 'gård', NULL), (-952983, '__g529_s6_c__', 'gård', NULL),
        (-952984, '__g529_s6r_a__', 'gård', NULL), (-952985, '__g529_s6r_b__', 'gård', NULL), (-952986, '__g529_s6r_c__', 'gård', NULL),
        (-952991, '__g529_s1b_gaard__', 'gård', NULL), (-952992, '__g529_s1b_fra__', 'grevskab', NULL),
        (-952993, '__g529_s1b_til__', 'grevskab', NULL), (-952994, '__g529_s1b_andet__', 'baroni', NULL),
        (-952995, '__g529_s7_fra__', 'gård', NULL), (-952996, '__g529_s7_til__', 'gård', NULL),
        (-952997, '__g529_s8_byejendom__', 'byejendom', NULL);
      INSERT INTO public.relation(id, subjekt_type, subjekt_id, objekt_type, objekt_id, rolle, periode_raw, erhvervelsesmaade)
        VALUES (-952941, 'person', -952911, 'estate', -952941, 'ejer', '1700-1720', NULL),
               (-952991, 'estate', -952991, 'estate', -952992, 'hører_under', '1700-1750', NULL),
               (-952995, 'person', -952911, 'estate', -952995, 'ejer', '1760-1780', 'født/arvet');
      INSERT INTO public.assertion(id, target_type, target_id, vaerdi_tekst, uforanderlig) VALUES (-952941, 'relation', -952941, 'ejer', true);
      INSERT INTO public.conclusion(id, target_type, target_id, valgt_assertion_id, status) VALUES (-952941, 'relation', -952941, -952941, 'afklaret');
      INSERT INTO public.citation(id, assertion_id, source_id, citat_tekst, kvalitet) VALUES (-952941, -952941, -952901, NULL, 'primær');
    $s$, v_uid));

    FOREACH c IN ARRAY ARRAY['g529_a', 'g529_b'] LOOP
      PERFORM dblink_connect(c, pg_temp.g529_conn() || ' application_name=' || c);
      PERFORM dblink_exec(c, pg_temp.g529_proev_def());
      PERFORM * FROM dblink(c, format('SELECT set_config(''request.jwt.claim.sub'', %L, false)', v_uid)) AS t(v text);
    END LOOP;
    SELECT pid INTO pa FROM dblink('g529_a', 'SELECT pg_backend_pid()') AS t(pid int);
    SELECT pid INTO pb FROM dblink('g529_b', 'SELECT pg_backend_pid()') AS t(pid int);

    -- S1: A holder målet, som den første sammenlægning gjorde før #529 (FOR SHARE), og B lægger sammen ind i det. B
    -- skal vente ved sin første lås; før #529 tog B også en delt lås, og A's og B's opgradering (stedet »overtages«)
    -- gav baglås.
    PERFORM pg_temp.g529_begynd('g529_a');
    ra := pg_temp.g529_q('g529_a', 'SELECT id::text FROM public.estate WHERE id = -952931 FOR SHARE');
    IF ra IS DISTINCT FROM 'OK:-952931' THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1 — A låste ikke målet: %', ra; END IF;
    PERFORM pg_temp.g529_begynd('g529_b');
    PERFORM dblink_send_query('g529_b', format('SELECT pg_temp.proev(%L)', 'SELECT public.red_sammenlaeg_estate(-952932, -952931)::text'));
    PERFORM pg_temp.g529_vent('S1', 'g529_b', pa, pb);
    ra := pg_temp.g529_q('g529_a', 'UPDATE public.estate SET sted_id = -952921 WHERE id = -952931 RETURNING id::text');
    IF ra IS DISTINCT FROM 'OK:-952931' THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1 — A kunne ikke opdatere stedet (baglås?): %', ra; END IF;
    PERFORM dblink_exec('g529_a', 'COMMIT');
    rb := pg_temp.g529_hent('S1', 'g529_b');
    PERFORM dblink_exec('g529_b', 'COMMIT');
    IF rb NOT LIKE 'OK:%' OR (substr(rb, 4)::jsonb)->>'sted' IS DISTINCT FROM 'konflikt' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1 — sammenlægningen efter ventetiden gav % (forventet sted »konflikt«)', rb;
    END IF;

    -- S1b: en »hører under« for gården står åben; sammenlægningen af gårdens majorat omskriver gårdens hører_under og
    -- låser gården FOR SHARE (uden for id-orden). Den må ikke vente på A: en skrivende lås på gården i kopi/»hører
    -- under« gav en baglås, når A derefter ventede på majoratet.
    PERFORM pg_temp.g529_begynd('g529_a');
    ra := pg_temp.g529_q('g529_a', 'SELECT public.red_hoerer_under(-952991, -952994, ''1800-1850'', -952901, ''under baroniet'')::text');
    IF ra NOT LIKE 'OK:%' THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1b — A fejlede: %', ra; END IF;
    PERFORM pg_temp.g529_begynd('g529_b');
    PERFORM dblink_send_query('g529_b', format('SELECT pg_temp.proev(%L)', 'SELECT public.red_sammenlaeg_estate(-952992, -952993)::text'));
    DECLARE v_frist timestamptz := clock_timestamp() + interval '5 seconds';
    BEGIN
      WHILE dblink_is_busy('g529_b') = 1 LOOP
        IF pa = ANY(pg_blocking_pids(pb)) THEN
          RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1b — sammenlægningen ventede på en åben »hører under« for en af majoratets gårde';
        END IF;
        IF clock_timestamp() > v_frist THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1b — sammenlægningen blev ikke færdig efter 5 s'; END IF;
        PERFORM pg_sleep(0.02);
      END LOOP;
    END;
    rb := pg_temp.g529_hent('S1b', 'g529_b');
    PERFORM dblink_exec('g529_b', 'COMMIT');
    PERFORM dblink_exec('g529_a', 'COMMIT');
    IF rb NOT LIKE 'OK:%' OR (substr(rb, 4)::jsonb)->>'flyttet_hoerer_under' IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S1b — sammenlægningen gav %', rb;
    END IF;

    -- S2: to identiske kopier af et ejerforhold → ét ejerforhold; B returnerer A's id.
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S2',
      'SELECT public.red_kopier_ejerforhold(-952941, -952942, ''Kilde med Til'')::text',
      'SELECT public.red_kopier_ejerforhold(-952941, -952942, ''Kilde med Til'')::text', pa, pb);
    SELECT count(*) INTO v_n FROM public.relation r
     WHERE r.subjekt_type = 'person' AND r.subjekt_id = -952911 AND r.objekt_type = 'estate' AND r.objekt_id = -952942 AND r.rolle = 'ejer';
    IF rb IS DISTINCT FROM ra OR v_n <> 1 THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S2 — to samtidige kopier gav % ejerforhold (A: %, B: %)', v_n, ra, rb;
    END IF;

    -- S3: to identiske »hører under« → én relation; B returnerer A's id.
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S3',
      'SELECT public.red_hoerer_under(-952951, -952952, ''1700-1800'', -952901, ''under grevskabet'')::text',
      'SELECT public.red_hoerer_under(-952951, -952952, ''1700-1800'', -952901, ''under grevskabet'')::text', pa, pb);
    SELECT count(*) INTO v_n FROM public.relation r
     WHERE r.subjekt_type = 'estate' AND r.subjekt_id = -952951 AND r.objekt_type = 'estate' AND r.objekt_id = -952952 AND r.rolle = 'hører_under';
    IF rb IS DISTINCT FROM ra OR v_n <> 1 THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S3 — to samtidige »hører under« gav % relationer (A: %, B: %)', v_n, ra, rb;
    END IF;

    -- S4: et faktum på dubletten, mens sammenlægningen står åben → venter og afvises.
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S4',
      'SELECT public.red_sammenlaeg_estate(-952961, -952962)::text',
      'INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES (''estate'', -952961, ''opført'') RETURNING id::text', pa, pb);
    SELECT count(*) INTO v_n FROM public.fact f WHERE f.subjekt_type = 'estate' AND f.subjekt_id = -952961;
    IF rb NOT LIKE 'ERR:23514:ESTATE_ER_SAMMENLAGT%' OR v_n <> 0 THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S4 — et faktum under sammenlægningen gav % (% faktum på dubletten)', rb, v_n;
    END IF;

    -- S4b: et link til dubletten, mens sammenlægningen står åben → venter og ender på den overlevende.
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S4b',
      'SELECT public.red_sammenlaeg_estate(-952963, -952964)::text',
      'INSERT INTO public.text_mention(kilde_type, kilde_id, maal_type, maal_id) VALUES (''narrative'', -952911, ''estate'', -952963) RETURNING maal_id::text', pa, pb);
    IF rb IS DISTINCT FROM 'OK:-952964' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S4b — et link under sammenlægningen gav % (forventet omtale af den overlevende)', rb;
    END IF;

    -- S5: en sammenlægning, mens et faktum på dubletten står åbent → venter og afvises.
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S5',
      'INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES (''estate'', -952971, ''opført'') RETURNING id::text',
      'SELECT public.red_sammenlaeg_estate(-952971, -952972)::text', pa, pb);
    IF rb NOT LIKE 'ERR:23514:ESTATE_HAR_ANDRE_KOBLINGER%'
       OR EXISTS (SELECT 1 FROM public.relation r WHERE r.rolle = 'sammenlagt_i' AND r.subjekt_type = 'estate' AND r.subjekt_id = -952971) THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S5 — sammenlægningen under en åben kobling gav %', rb;
    END IF;

    -- S6: A → B og B → C samtidigt; den anden afvises (kæde), i begge rækkefølger.
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S6',
      'SELECT public.red_sammenlaeg_estate(-952981, -952982)::text',
      'SELECT public.red_sammenlaeg_estate(-952982, -952983)::text', pa, pb);
    IF rb NOT LIKE 'ERR:23514:ESTATE_SAMMENLAGT_KAEDE%' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S6 — B → C under A → B gav %', rb;
    END IF;
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S6r',
      'SELECT public.red_sammenlaeg_estate(-952985, -952986)::text',
      'SELECT public.red_sammenlaeg_estate(-952984, -952985)::text', pa, pb);
    IF rb NOT LIKE 'ERR:23514:ESTATE_ER_SAMMENLAGT%' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S6r — A → B under B → C gav %', rb;
    END IF;

    -- S7 (#471 fase 2): A har låst begge godser, som sammenlægningen gør først (FOR NO KEY UPDATE, id-orden), og B
    -- nulstiller erhvervelsesmåden på et ejerforhold på dubletten. B skal vente på godset, FØR den låser relationen;
    -- så flytter A's sammenlægning relationen uden at vente på B, og B afvises rent (40001), fordi relationen nu står på
    -- et andet gods. Før task 10c låste B relationen først og ventede så på godset i relationsvagten, mens A ventede
    -- på relationen: baglås (40P01).
    PERFORM pg_temp.g529_begynd('g529_a');
    ra := pg_temp.g529_q('g529_a',
      'SELECT count(*)::text FROM (SELECT 1 FROM public.estate WHERE id IN (-952995, -952996) ORDER BY id FOR NO KEY UPDATE) s');
    IF ra IS DISTINCT FROM 'OK:2' THEN RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S7 — A låste ikke godserne: %', ra; END IF;
    PERFORM pg_temp.g529_begynd('g529_b');
    PERFORM dblink_send_query('g529_b', format('SELECT pg_temp.proev(%L)', 'SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[-952995]::bigint[])::text'));
    PERFORM pg_temp.g529_vent('S7', 'g529_b', pa, pb);
    ra := pg_temp.g529_q('g529_a', 'SELECT public.red_sammenlaeg_estate(-952995, -952996)::text');
    IF ra NOT LIKE 'OK:%' OR (substr(ra, 4)::jsonb)->>'flyttet_ejer' IS DISTINCT FROM '1' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S7 — sammenlægningen under en ventende nulstilling gav % (baglås?)', ra;
    END IF;
    PERFORM dblink_exec('g529_a', 'COMMIT');
    rb := pg_temp.g529_hent('S7', 'g529_b');
    PERFORM dblink_exec('g529_b', 'COMMIT');
    IF rb NOT LIKE 'ERR:40001:ESTATE_FLYT_SAMTIDIG%' THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S7 — nulstillingen under sammenlægningen gav % (forventet ESTATE_FLYT_SAMTIDIG, 40001)', rb;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id = -952995 AND r.objekt_type = 'estate' AND r.objekt_id = -952996
                     AND r.erhvervelsesmaade = 'født/arvet') THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S7 — ejerforholdet blev ikke flyttet urørt (erhvervelsesmåden skulle stå)';
    END IF;
    -- Et nyt forsøg efter afvisningen lykkes (relationen står nu på det overlevende gods).
    PERFORM pg_temp.g529_begynd('g529_b');
    rb := pg_temp.g529_q('g529_b', 'SELECT public.red_nulstil_erhvervelsesmaade(ARRAY[-952995]::bigint[])::text');
    PERFORM dblink_exec('g529_b', 'COMMIT');
    IF rb IS DISTINCT FROM 'OK:1'
       OR NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.id = -952995 AND r.erhvervelsesmaade IS NULL) THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S7 — nyt forsøg efter afvisningen gav %', rb;
    END IF;

    -- S8 (byejendom-ejerforhold): to identiske red_tilfoej_ejerforhold → ét ejerforhold, samme id, ét ændringssæt;
    -- B ventede bag A (kombinationslåsen daa-gods-kopi, som red_kopier_ejerforhold).
    SELECT * INTO ra, rb FROM pg_temp.g529_par('S8',
      'SELECT public.red_tilfoej_ejerforhold(-952911, -952997, ''ejer'', ''1708-1720'', -952901, NULL, ''Palæet, købt 1708'')::text',
      'SELECT public.red_tilfoej_ejerforhold(-952911, -952997, ''ejer'', ''1708-1720'', -952901, NULL, ''Palæet, købt 1708'')::text', pa, pb);
    SELECT count(*) INTO v_n FROM public.relation r
     WHERE r.subjekt_type = 'person' AND r.subjekt_id = -952911 AND r.objekt_type = 'estate' AND r.objekt_id = -952997 AND r.rolle = 'ejer';
    IF rb IS DISTINCT FROM ra OR v_n <> 1 THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S8 — to samtidige red_tilfoej_ejerforhold gav % ejerforhold (A: %, B: %)', v_n, ra, rb;
    END IF;
    SELECT count(*) INTO v_n FROM public.change_set cs
     WHERE cs.operation = 'red_tilfoej_ejerforhold' AND cs.subjekt_type = 'estate' AND cs.subjekt_id = -952997;
    IF v_n <> 1 THEN
      RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: S8 — forventede ét ændringssæt, fandt %', v_n;
    END IF;

    PERFORM dblink_disconnect('g529_a');
    PERFORM dblink_disconnect('g529_b');
    PERFORM dblink_exec('g529_setup', pg_temp.g529_ryd_sql());
    PERFORM dblink_disconnect('g529_setup');
  EXCEPTION WHEN OTHERS THEN
    v_fejl := SQLERRM;
    -- Afbryd, rul tilbage og luk; luk er den sidste garanti for, at en hængende fjernforespørgsel rulles tilbage.
    FOREACH c IN ARRAY ARRAY['g529_a', 'g529_b'] LOOP
      IF c = ANY(coalesce(dblink_get_connections(), ARRAY[]::text[])) THEN
        BEGIN PERFORM dblink_cancel_query(c); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN PERFORM dblink_disconnect(c); EXCEPTION WHEN OTHERS THEN NULL; END;
      END IF;
    END LOOP;
    IF 'g529_setup' = ANY(coalesce(dblink_get_connections(), ARRAY[]::text[])) THEN
      BEGIN
        PERFORM pg_sleep(0.2);
        PERFORM dblink_exec('g529_setup', pg_temp.g529_ryd_sql());
      EXCEPTION WHEN OTHERS THEN v_fejl := v_fejl || ' [oprydning fejlede: ' || SQLERRM || ']';
      END;
      PERFORM dblink_disconnect('g529_setup');
    END IF;
    RAISE EXCEPTION '%', v_fejl;
  END;

  -- Intet står tilbage: hverken fixturer eller sessioner (pg_stat_activity fryses i transaktionen; ryd snapshottet).
  FOR i IN 1..50 LOOP
    PERFORM pg_stat_clear_snapshot();
    EXIT WHEN NOT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND application_name LIKE 'g529\_%');
    PERFORM pg_sleep(0.1);
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND application_name LIKE 'g529\_%') THEN
    RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: en dblink-session stod tilbage efter 5 s';
  END IF;
  IF EXISTS (SELECT 1 FROM public.estate WHERE id BETWEEN -952997 AND -952931)
     OR EXISTS (SELECT 1 FROM public.person WHERE id = -952911)
     OR EXISTS (SELECT 1 FROM public.narrative WHERE id = -952911)
     OR EXISTS (SELECT 1 FROM public.source WHERE id = -952901)
     OR EXISTS (SELECT 1 FROM public.change_set WHERE subjekt_type = 'estate' AND subjekt_id BETWEEN -952997 AND -952931)
     OR EXISTS (SELECT 1 FROM public.relation WHERE id = -952995) THEN
    RAISE EXCEPTION 'GODSER_SAMTIDIG_FAIL: fixturer stod tilbage efter oprydningen';
  END IF;
END
$g529$;

\echo OK test-godser-samtidighed
