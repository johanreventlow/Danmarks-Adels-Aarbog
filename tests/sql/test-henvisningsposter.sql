\set ON_ERROR_STOP on

-- Henvisnings- og fejlposter (#541): rollerne henviser_til og fejlpost_af, vagterne trg_postmarkering_vagt (straks) og
-- trg_postmarkering_udskudt (udskudt) og writeren red_marker_post. Den udskudte vagt fyres i testen med
-- pg_temp.hp_udskudt() (SET CONSTRAINTS … IMMEDIATE og tilbage til DEFERRED), som den ellers ville ved COMMIT. Kør på en frisk base efter schema.sql og db-rls.sql (eller den fulde migrationssti). Alt rulles
-- tilbage. Eksempeldata er opdigtede (navne, numre og citater). Koordinaterne er legacy-rækker i person_external_id,
-- som public_person_source_coordinates() giver én koordinat pr. (person, kilde) for; en placement-kæde er ikke nødvendig.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

-- Kør p_sql som p_kalder (rolle OG uid, som kalder-matrix) i et frisk ændringssæt; returnér sættets id (NULL = intet sæt).
CREATE FUNCTION pg_temp.hp_som(p_kalder text, p_sql text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_uid text; v_cs text;
BEGIN
  v_uid := CASE p_kalder WHEN 'gaest' THEN ''
                         WHEN 'uden_profil' THEN '11000000-0000-0000-0000-00000000ca01'
                         WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02'
                         WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03' END;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', v_uid, true);
  EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
  EXECUTE p_sql;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_cs := nullif(current_setting('app.change_set_id', true), '');
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v_cs::bigint;
END
$f$;

-- Fyr den udskudte vagts ventende tjek nu (som ved COMMIT) og gør den udskudt igen.
CREATE FUNCTION pg_temp.hp_udskudt() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  SET CONSTRAINTS public.trg_postmarkering_udskudt IMMEDIATE;
  SET CONSTRAINTS public.trg_postmarkering_udskudt DEFERRED;
END
$f$;

-- Kræv en bestemt SQLSTATE og (valgfrit) en tekst forrest i fejlen, når p_sql køres som p_kalder (NULL = som ejeren,
-- uden uid: den direkte skrivevej uden om writeren).
CREATE FUNCTION pg_temp.hp_afvist(p_kalder text, p_sql text, p_state text, p_kode text, p_hvad text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_msg text;
BEGIN
  BEGIN
    IF p_kalder IS NULL THEN
      PERFORM set_config('request.jwt.claim.sub', '', true);
      EXECUTE p_sql;
    ELSE
      PERFORM pg_temp.hp_som(p_kalder, p_sql);
    END IF;
    -- Også den udskudte vagt skal have sagt sit (som ved COMMIT); en afvisning skal komme straks eller her.
    PERFORM pg_temp.hp_udskudt();
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
  END;
  IF v_state IS DISTINCT FROM p_state OR (p_kode IS NOT NULL AND strpos(v_msg, p_kode) <> 1) THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER: % som % blev ikke afvist med % % (fik %, %)',
      p_hvad, coalesce(p_kalder, 'ejer'), p_state, p_kode, v_state, v_msg;
  END IF;
  IF current_user <> session_user THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER: rollen blev ikke nulstillet efter %', p_hvad;
  END IF;
END
$f$;

-- Kald red_marker_post som redaktion; returnér relationens id og ændringssættets id.
CREATE FUNCTION pg_temp.hp_marker(p_fra bigint, p_til bigint, p_rolle text, p_source bigint, p_citat text,
                                  OUT id bigint, OUT cs bigint) LANGUAGE plpgsql AS $f$
BEGIN
  cs := pg_temp.hp_som('redaktion', format('SELECT set_config(%L, public.red_marker_post(%s, %s, %L, %s, %L)::text, true)',
                                           'hp.id', p_fra, p_til, p_rolle, coalesce(p_source::text, 'NULL'), p_citat));
  id := nullif(current_setting('hp.id'), '')::bigint;
  PERFORM pg_temp.hp_udskudt();  -- den udskudte vagt godtager markeringen
END
$f$;

-- En relation med al dens evidens (påstande, konklusioner, citationer), som jsonb.
CREATE FUNCTION pg_temp.hp_evidens(p_rel bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object(
    'relation',   (SELECT to_jsonb(r) FROM public.relation r WHERE r.id = p_rel),
    'assertion',  (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.assertion a
                    WHERE a.target_type = 'relation' AND a.target_id = p_rel),
    'conclusion', (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.conclusion c
                    WHERE c.target_type = 'relation' AND c.target_id = p_rel),
    'citation',   (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.citation c
                    JOIN public.assertion a ON a.id = c.assertion_id
                   WHERE a.target_type = 'relation' AND a.target_id = p_rel));
$f$;

-- Den direkte skrivevej (som ejeren, uden om writeren): relationen p_fra → p_til og, efter p_evidens, dens evidens.
--   'ingen'     kun relationen (som red_relation)
--   'fuld'      påstand + afklaret konklusion + citation (som red_marker_post)
--   'uciteret'  påstand + afklaret konklusion, ingen citation
--   'omstridt'  påstand + citation, men konklusionen er omstridt
--   'fremmed'   konklusionen vælger en citeret påstand om en anden relation (p_fremmed)
-- Returnerer relationens id.
CREATE FUNCTION pg_temp.hp_direkte(p_fra bigint, p_til bigint, p_rolle text, p_evidens text, p_fremmed bigint DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_r bigint; v_ass bigint; v_valgt bigint;
BEGIN
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('person', p_fra, 'person', p_til, p_rolle) RETURNING id INTO v_r;
  IF p_evidens = 'ingen' THEN RETURN v_r; END IF;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst)
    VALUES ('relation', CASE WHEN p_evidens = 'fremmed' THEN p_fremmed ELSE v_r END, p_rolle) RETURNING id INTO v_ass;
  IF p_evidens <> 'uciteret' THEN
    INSERT INTO public.citation(assertion_id, source_id, citat_tekst, kvalitet)
      VALUES (v_ass, NULL, '__hp_direkte begrundelse__', 'sekundær');
  END IF;
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status)
    VALUES ('relation', v_r, v_ass, CASE WHEN p_evidens = 'omstridt' THEN 'omstridt' ELSE 'afklaret' END);
  RETURN v_r;
END
$f$;

-- Fixturens id'er under navn.
CREATE TEMP TABLE hp_id(navn text PRIMARY KEY, id bigint NOT NULL);
CREATE FUNCTION pg_temp.hp(p_navn text) RETURNS bigint LANGUAGE sql STABLE AS $f$
  SELECT id FROM pg_temp.hp_id WHERE navn = p_navn $f$;

-- ---------- 0. Fixtur ----------
-- To udgaver (U1, U3). A og B er samme person (samme_som med afklaret konklusion) med koordinat i U1. C og D er ukoblede
-- med koordinat i U3. E har koordinat i U1 og er alene i sin komponent. F og G har koordinat i U1 og en samme_som, hvis
-- konklusion er omstridt (ikke afklaret). H og I er ukoblede med koordinat i U3 (den direkte skrivevej).
DO $fix$
DECLARE u1 bigint; u3 bigint; p bigint; r bigint; ass bigint; k text;
BEGIN
  INSERT INTO public.source(slags, titel) VALUES ('DAA-udgave', '__hp_udgave_1__') RETURNING id INTO u1;
  INSERT INTO public.source(slags, titel) VALUES ('DAA-udgave', '__hp_udgave_3__') RETURNING id INTO u3;
  INSERT INTO pg_temp.hp_id VALUES ('U1', u1), ('U3', u3);
  FOREACH k IN ARRAY ARRAY['A','B','C','D','E','F','G','H','I'] LOOP
    INSERT INTO public.person(levende) VALUES (false) RETURNING id INTO p;
    INSERT INTO pg_temp.hp_id VALUES (k, p);
    INSERT INTO public.person_external_id(person_id, source_id, linje, nr)
      VALUES (p, CASE WHEN k IN ('C','D','H','I') THEN u3 ELSE u1 END, '__hp_' || k || '__', ascii(k));
  END LOOP;
  -- A → B og F → G: samme_som med hver sin konklusion.
  FOREACH k IN ARRAY ARRAY['A','F'] LOOP
    INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
      VALUES ('person', pg_temp.hp(k), 'person', pg_temp.hp(CASE k WHEN 'A' THEN 'B' ELSE 'G' END), 'samme_som')
      RETURNING id INTO r;
    INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst) VALUES ('relation', r, 'samme_som') RETURNING id INTO ass;
    INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status)
      VALUES ('relation', r, ass, CASE k WHEN 'A' THEN 'afklaret' ELSE 'omstridt' END);
  END LOOP;
  -- Forhåndstjek af fixturen: koordinaterne findes som ventet.
  IF (SELECT count(*) FROM public.public_person_source_coordinates() c
       WHERE c.person_id IN (SELECT id FROM pg_temp.hp_id WHERE navn ~ '^[A-I]$')) <> 9 THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_FIX: fixturen giver ikke ni koordinater';
  END IF;
END $fix$;

-- ---------- 1. Rollerne i vocab ----------
DO $t1$
BEGIN
  IF (SELECT count(*) FROM public.vocab v WHERE v.scheme = 'rolle'
       AND (v.code, v.label) IN (('henviser_til','henviser til'), ('fejlpost_af','fejlpost af'))) <> 2 THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T1: vocab rolle mangler henviser_til eller fejlpost_af';
  END IF;
END $t1$;

-- ---------- 2. Komponentkravet, før A har en udgående markering ----------
DO $t2$
BEGIN
  -- A og E deler udgave U1, men er ikke samme person.
  PERFORM pg_temp.hp_afvist('redaktion', format('SELECT public.red_marker_post(%s, %s, %L, %s, %L)',
    pg_temp.hp('A'), pg_temp.hp('E'), 'henviser_til', pg_temp.hp('U1'), '__hp_E, se II.__'),
    '23514', 'POSTMARKERING_KOMPONENT', 'henviser_til A → E (anden komponent)');
  -- F og G er koblet, men samme_som-konklusionen er omstridt: ikke samme komponent.
  PERFORM pg_temp.hp_afvist('redaktion', format('SELECT public.red_marker_post(%s, %s, %L, %s, %L)',
    pg_temp.hp('F'), pg_temp.hp('G'), 'henviser_til', pg_temp.hp('U1'), '__hp_F, se II.__'),
    '23514', 'POSTMARKERING_KOMPONENT', 'henviser_til F → G (samme_som ikke afklaret)');
  -- A og B er samme komponent og deler U1, men ingen af dem har koordinat i U3: forkert udgave.
  PERFORM pg_temp.hp_afvist('redaktion', format('SELECT public.red_marker_post(%s, %s, %L, %s, %L)',
    pg_temp.hp('A'), pg_temp.hp('B'), 'henviser_til', pg_temp.hp('U3'), '__hp_A, se IV.__'),
    '23514', 'POSTMARKERING_KOORDINAT', 'henviser_til A → B med en udgave, hvor rækkerne ikke har koordinat');
  -- Begge retninger: B → A går mod samme_som-kantens retning og er samme komponent; den skrives og fortrydes i afsnit 3.
END $t2$;

-- ---------- 3. henviser_til A → B ----------
DO $t3$
DECLARE v_id bigint; v_cs bigint; v_rel public.relation; v_ass public.assertion; v_cit public.citation;
  v_kon public.conclusion; v_n int; v_bid bigint; v_bcs bigint;
BEGIN
  -- Modsat kantens retning (B → A) godtages også; fortrydes straks, så A → B kan skrives.
  SELECT id, cs INTO v_bid, v_bcs FROM pg_temp.hp_marker(pg_temp.hp('B'), pg_temp.hp('A'), 'henviser_til', pg_temp.hp('U1'), '__hp_B, se I.__');
  IF v_bid IS NULL OR v_bcs IS NULL THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: B → A blev ikke skrevet'; END IF;
  PERFORM pg_temp.hp_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_bcs));
  IF EXISTS (SELECT 1 FROM public.relation WHERE id = v_bid) THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: B → A blev ikke fortrudt'; END IF;

  SELECT id, cs INTO v_id, v_cs FROM pg_temp.hp_marker(pg_temp.hp('A'), pg_temp.hp('B'), 'henviser_til', pg_temp.hp('U1'), '__hp_A, se IV.__');
  IF v_id IS NULL OR v_cs IS NULL THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: ingen relation/sæt (%, %)', v_id, v_cs; END IF;
  INSERT INTO pg_temp.hp_id VALUES ('R_AB', v_id), ('CS_AB', v_cs);
  SELECT * INTO v_rel FROM public.relation WHERE id = v_id;
  IF v_rel.subjekt_type <> 'person' OR v_rel.subjekt_id <> pg_temp.hp('A') OR v_rel.objekt_type <> 'person'
     OR v_rel.objekt_id <> pg_temp.hp('B') OR v_rel.rolle <> 'henviser_til' OR v_rel.periode_raw IS NOT NULL THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: relationen er forkert (%)', to_jsonb(v_rel);
  END IF;
  SELECT count(*) INTO v_n FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id;
  SELECT * INTO v_ass FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id;
  IF v_n <> 1 OR v_ass.vaerdi_tekst IS DISTINCT FROM 'henviser_til' OR v_ass.uforanderlig IS NOT TRUE THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: påstanden er forkert (% stk, %)', v_n, to_jsonb(v_ass);
  END IF;
  SELECT count(*) INTO v_n FROM public.citation c WHERE c.assertion_id = v_ass.id;
  SELECT * INTO v_cit FROM public.citation c WHERE c.assertion_id = v_ass.id;
  IF v_n <> 1 OR v_cit.source_id IS DISTINCT FROM pg_temp.hp('U1') OR v_cit.kvalitet IS DISTINCT FROM 'primær'
     OR v_cit.citat_tekst IS DISTINCT FROM '__hp_A, se IV.__' THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: citationen er forkert (% stk, %)', v_n, to_jsonb(v_cit);
  END IF;
  SELECT count(*) INTO v_n FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_id;
  SELECT * INTO v_kon FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_id;
  IF v_n <> 1 OR v_kon.valgt_assertion_id IS DISTINCT FROM v_ass.id OR v_kon.status IS DISTINCT FROM 'afklaret'
     OR v_kon.blaastemplet_af IS DISTINCT FROM 'Redaktør (henvisningsposter)' OR v_kon.blaastemplet_naar IS DISTINCT FROM current_date THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: konklusionen er forkert (% stk, %)', v_n, to_jsonb(v_kon);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.id = v_cs AND cs.operation = 'red_marker_post'
                  AND cs.subjekt_type = 'person' AND cs.subjekt_id = pg_temp.hp('A')) THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: ændringssættet er forkert';
  END IF;
  -- Ét ændringssæt: relationen, påstanden, konklusionen og citationen er logget i det samme sæt.
  SELECT count(*) INTO v_n FROM public.change_event e
   WHERE e.change_set_id = v_cs AND e.op = 'INSERT'
     AND (e.tabel, e.row_pk->>'id') IN (('relation', v_id::text), ('assertion', v_ass.id::text),
                                        ('conclusion', v_kon.id::text), ('citation', v_cit.id::text));
  IF v_n <> 4 OR (SELECT count(DISTINCT e.change_set_id) FROM public.change_event e
                   WHERE (e.tabel, e.row_pk->>'id') IN (('relation', v_id::text), ('assertion', v_ass.id::text),
                                                        ('conclusion', v_kon.id::text), ('citation', v_cit.id::text))) <> 1 THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T3: de fire skrivninger ligger ikke i ét ændringssæt (% i sættet)', v_n;
  END IF;
END $t3$;

-- ---------- 4. fejlpost_af C → D ----------
DO $t4$
DECLARE v_id bigint; v_cs bigint; v_ass public.assertion; v_cit public.citation; v_kon public.conclusion; v_n int;
BEGIN
  SELECT id, cs INTO v_id, v_cs FROM pg_temp.hp_marker(pg_temp.hp('C'), pg_temp.hp('D'), 'fejlpost_af', NULL,
                                                       '  __hp_Kun én post i nyere udgave__ ');
  IF v_id IS NULL OR v_cs IS NULL THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T4: ingen relation/sæt'; END IF;
  INSERT INTO pg_temp.hp_id VALUES ('R_CD', v_id);
  IF (SELECT rolle FROM public.relation WHERE id = v_id) IS DISTINCT FROM 'fejlpost_af' THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T4: rollen er forkert';
  END IF;
  SELECT * INTO v_ass FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_id;
  SELECT count(*) INTO v_n FROM public.citation c WHERE c.assertion_id = v_ass.id;
  SELECT * INTO v_cit FROM public.citation c WHERE c.assertion_id = v_ass.id;
  SELECT * INTO v_kon FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_id;
  IF v_ass.vaerdi_tekst IS DISTINCT FROM 'fejlpost_af' OR v_ass.uforanderlig IS NOT TRUE
     OR v_n <> 1 OR v_cit.source_id IS NOT NULL OR v_cit.kvalitet IS DISTINCT FROM 'sekundær'
     OR v_cit.citat_tekst IS DISTINCT FROM '__hp_Kun én post i nyere udgave__'
     OR v_kon.valgt_assertion_id IS DISTINCT FROM v_ass.id OR v_kon.status IS DISTINCT FROM 'afklaret'
     OR v_kon.blaastemplet_af IS DISTINCT FROM 'Redaktør (henvisningsposter)' THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T4: evidensen er forkert (%)', pg_temp.hp_evidens(v_id);
  END IF;
END $t4$;

-- ---------- 5. Læsning: gæst, medlemmer og redaktion (kalder-matrix sætter rolle OG uid) ----------
DO $t5$
DECLARE v_sql text := format('SELECT 1 FROM public.relation WHERE rolle IN (%L,%L) AND subjekt_id IN (%s,%s)',
                             'henviser_til', 'fejlpost_af', pg_temp.hp('A'), pg_temp.hp('C'));
BEGIN
  PERFORM pg_temp.km_forvent('markeringer, alle offentlige', v_sql, 2, 2);
  UPDATE public.person SET levende = true WHERE id = pg_temp.hp('D');
  PERFORM pg_temp.km_forvent('markeringer, D levende', v_sql, 1, 2);
  UPDATE public.person SET levende = false WHERE id = pg_temp.hp('D');
  PERFORM pg_temp.km_forvent('markeringer, D afdød igen', v_sql, 2, 2);
END $t5$;

-- ---------- 6. Afvisninger fra writeren ----------
DO $t6$
DECLARE a bigint := pg_temp.hp('A'); b bigint := pg_temp.hp('B'); e bigint := pg_temp.hp('E');
  u1 bigint := pg_temp.hp('U1'); v_n bigint;
  f text := 'SELECT public.red_marker_post(%s, %s, %L, %s, %L)';
BEGIN
  SELECT count(*) INTO v_n FROM public.relation;
  -- Kilden.
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, a, 'henviser_til', 'NULL', '__hp_se I.__'),
    '22023', 'POSTMARKERING_KILDE', 'henviser_til uden kilde');
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, a, 'fejlpost_af', u1, '__hp_begrundelse__'),
    '22023', 'POSTMARKERING_KILDE', 'fejlpost_af med kilde');
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, a, 'fejlpost_af', 'NULL', '   '),
    '22023', 'POSTMARKERING_KILDE', 'fejlpost_af med tomt citat');
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, a, 'henviser_til', u1, NULL),
    '22023', 'POSTMARKERING_KILDE', 'henviser_til uden citat');
  -- Dublet: A har allerede en udgående markering.
  PERFORM pg_temp.hp_afvist('redaktion', format(f, a, e, 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    '23514', 'POSTMARKERING_DUBLET', 'anden udgående fra A');
  -- Kæde: B er mål for A → B; A er kilde til A → B.
  PERFORM pg_temp.hp_afvist('redaktion', format(f, b, e, 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    '23514', 'POSTMARKERING_KAEDE', 'B → E, når A → B findes');
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, a, 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    '23514', 'POSTMARKERING_KAEDE', 'E → A, når A har en udgående');
  -- Rolle og endepunkter.
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, e, 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    '23514', 'POSTMARKERING_ROLLE', 'E → E');
  PERFORM pg_temp.hp_afvist('redaktion', format(f, e, pg_temp.hp('F'), 'samme_som', 'NULL', '__hp_begrundelse__'),
    '23514', 'POSTMARKERING_ROLLE', 'en anden rolle');
  -- Kalderen: anon har ingen EXECUTE; et medlem afvises af rolle-gaten.
  PERFORM pg_temp.hp_afvist('gaest', format(f, e, pg_temp.hp('F'), 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    '42501', NULL, 'gæst');
  PERFORM pg_temp.hp_afvist('medlem', format(f, e, pg_temp.hp('F'), 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    'P0001', 'Kun redaktion', 'medlem');
  PERFORM pg_temp.hp_afvist('uden_profil', format(f, e, pg_temp.hp('F'), 'fejlpost_af', 'NULL', '__hp_begrundelse__'),
    'P0001', 'Kun redaktion', 'authenticated uden profil');
  IF (SELECT count(*) FROM public.relation) <> v_n THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T6: en afvisning skrev en relation'; END IF;
END $t6$;

-- ---------- 7. Den direkte skrivevej (uden om writeren) rammer samme regler ----------
-- ROLLE, DUBLET og KAEDE straks (trg_postmarkering_vagt); KOMPONENT og KOORDINAT først, når den udskudte vagt fyrer.
DO $t7$
DECLARE h bigint := pg_temp.hp('H'); i bigint := pg_temp.hp('I'); v_r bigint; v_est bigint;
  ins text := 'INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES (%L, %s, %L, %s, %L)';
BEGIN
  INSERT INTO public.estate(navn) VALUES ('__hp_gods__') RETURNING id INTO v_est;
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', h, 'estate', v_est, 'fejlpost_af'),
    '23514', 'POSTMARKERING_ROLLE', 'direkte fejlpost_af person → gods');
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', h, 'person', h, 'fejlpost_af'),
    '23514', 'POSTMARKERING_ROLLE', 'direkte fejlpost_af H → H');
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', h, 'person', i, 'henviser_til'),
    '23514', 'POSTMARKERING_KOMPONENT', 'direkte henviser_til H → I');
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', h, 'person', pg_temp.hp('E'), 'fejlpost_af'),
    '23514', 'POSTMARKERING_KOORDINAT', 'direkte fejlpost_af H → E (ingen fælles udgave)');
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', pg_temp.hp('B'), 'person', pg_temp.hp('E'), 'fejlpost_af'),
    '23514', 'POSTMARKERING_KAEDE', 'direkte fejlpost_af B → E');
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', pg_temp.hp('A'), 'person', pg_temp.hp('E'), 'fejlpost_af'),
    '23514', 'POSTMARKERING_DUBLET', 'direkte fejlpost_af A → E');
  -- KOMPONENT kommer ikke ved sætningen, men når den udskudte vagt fyrer.
  BEGIN
    EXECUTE format(ins || ' RETURNING id', 'person', h, 'person', i, 'henviser_til') INTO v_r;
    IF v_r IS NULL THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T7: den direkte henviser_til H → I blev ikke skrevet'; END IF;
    BEGIN
      PERFORM pg_temp.hp_udskudt();
      RAISE EXCEPTION 'HENVISNINGSPOSTER_T7: den udskudte vagt godtog henviser_til H → I';
    EXCEPTION WHEN check_violation THEN
      IF strpos(SQLERRM, 'POSTMARKERING_KOMPONENT') <> 1 THEN RAISE; END IF;
    END;
    RAISE EXCEPTION USING ERRCODE = 'P0004', MESSAGE = 'hp_rul_tilbage';
  EXCEPTION WHEN assert_failure THEN NULL;  -- rul den direkte skrivning tilbage
  END;
  -- En markering, der er fjernet igen, før vagten fyrer, springes over.
  EXECUTE format(ins || ' RETURNING id', 'person', h, 'person', pg_temp.hp('E'), 'fejlpost_af') INTO v_r;
  DELETE FROM public.relation WHERE id = v_r;
  PERFORM pg_temp.hp_udskudt();
  -- KILDE: en markering, der ellers består vagterne, afvises af den udskudte vagt uden evidens (afklaret konklusion, hvis
  -- valgte påstand gælder relationen og er citeret).
  PERFORM pg_temp.hp_afvist(NULL, format('SELECT pg_temp.hp_direkte(%s, %s, %L, %L)', h, i, 'fejlpost_af', 'ingen'),
    '22023', 'POSTMARKERING_KILDE', 'direkte fejlpost_af H → I uden evidens');
  PERFORM pg_temp.hp_afvist(NULL, format('SELECT pg_temp.hp_direkte(%s, %s, %L, %L)', h, i, 'fejlpost_af', 'uciteret'),
    '22023', 'POSTMARKERING_KILDE', 'direkte fejlpost_af H → I uden citation');
  PERFORM pg_temp.hp_afvist(NULL, format('SELECT pg_temp.hp_direkte(%s, %s, %L, %L)', h, i, 'fejlpost_af', 'omstridt'),
    '22023', 'POSTMARKERING_KILDE', 'direkte fejlpost_af H → I med omstridt konklusion');
  PERFORM pg_temp.hp_afvist(NULL, format('SELECT pg_temp.hp_direkte(%s, %s, %L, %L, %s)', h, i, 'fejlpost_af', 'fremmed',
    pg_temp.hp('R_CD')), '22023', 'POSTMARKERING_KILDE', 'direkte fejlpost_af H → I, hvis konklusion vælger en anden relations påstand');
  -- En gyldig direkte skrivning (med evidens) godtages; en UPDATE, der bryder reglerne, afvises.
  v_r := pg_temp.hp_direkte(h, i, 'fejlpost_af', 'fuld');
  PERFORM pg_temp.hp_udskudt();
  PERFORM pg_temp.hp_afvist(NULL, format('UPDATE public.relation SET objekt_id = %s WHERE id = %s', h, v_r),
    '23514', 'POSTMARKERING_ROLLE', 'direkte UPDATE til H → H');
  PERFORM pg_temp.hp_afvist(NULL, format('UPDATE public.relation SET rolle = %L WHERE id = %s', 'henviser_til', v_r),
    '23514', 'POSTMARKERING_KOMPONENT', 'direkte UPDATE til henviser_til H → I');
  PERFORM pg_temp.hp_afvist(NULL, format(ins, 'person', i, 'person', pg_temp.hp('D'), 'fejlpost_af'),
    '23514', 'POSTMARKERING_KAEDE', 'direkte fejlpost_af I → D, når H → I findes');
  -- Evidensen i FK-orden (citation → konklusion → påstand), så relationen.
  DELETE FROM public.citation WHERE assertion_id IN (SELECT id FROM public.assertion WHERE target_type = 'relation' AND target_id = v_r);
  DELETE FROM public.conclusion WHERE target_type = 'relation' AND target_id = v_r;
  DELETE FROM public.assertion WHERE target_type = 'relation' AND target_id = v_r;
  DELETE FROM public.relation WHERE id = v_r;
END $t7$;

-- ---------- 7b. Sidedøren red_relation: redaktionen kan skrive rollen, men ikke uden kilde ----------
-- red_relation skriver relationen alene (ingen påstand, konklusion eller citation); klienterne folder på rollen, så den
-- udskudte vagt afviser markeringen med POSTMARKERING_KILDE (H → I består ellers alle regler, jf. afsnit 7).
DO $t7b$
DECLARE v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.relation;
  PERFORM pg_temp.hp_afvist('redaktion', format('SELECT public.red_relation(%L, %s, %L, %s, %L)',
    'person', pg_temp.hp('H'), 'person', pg_temp.hp('I'), 'fejlpost_af'),
    '22023', 'POSTMARKERING_KILDE', 'red_relation fejlpost_af H → I');
  IF (SELECT count(*) FROM public.relation) <> v_n THEN RAISE EXCEPTION 'HENVISNINGSPOSTER_T7B: red_relation efterlod en markering'; END IF;
END $t7b$;

-- ---------- 8. Fortryd af A → B's ændringssæt fjerner relation, påstand, citation og konklusion (Review Focus 3) ----------
DO $t8$
DECLARE v_r bigint := pg_temp.hp('R_AB'); v_ass bigint[];
BEGIN
  SELECT array_agg(a.id) INTO v_ass FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_r;
  PERFORM pg_temp.hp_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', pg_temp.hp('CS_AB')));
  IF EXISTS (SELECT 1 FROM public.relation WHERE id = v_r)
     OR EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = v_r)
     OR EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'relation' AND target_id = v_r)
     OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = ANY(v_ass)) THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T8: fortryd efterlod %', pg_temp.hp_evidens(v_r);
  END IF;
  -- Efter fortryd kan A igen markeres (ingen rest blokerer).
  SELECT id INTO v_r FROM pg_temp.hp_marker(pg_temp.hp('A'), pg_temp.hp('B'), 'henviser_til', pg_temp.hp('U1'), '__hp_A, se IV.__');
  IF v_r IS NULL THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T8: A → B kunne ikke skrives igen efter fortryd';
  END IF;
  INSERT INTO pg_temp.hp_id VALUES ('R_AB2', v_r);
END $t8$;

-- ---------- 8b. En markering fjernes med red_slet_relation (evidensen i FK-orden); fortryd af sletningen genskaber den ----------
DO $t8b$
DECLARE v_r bigint := pg_temp.hp('R_AB2'); v_ass bigint[]; v_foer jsonb := pg_temp.hp_evidens(pg_temp.hp('R_AB2')); v_cs bigint;
BEGIN
  SELECT array_agg(a.id) INTO v_ass FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_r;
  v_cs := pg_temp.hp_som('redaktion', format('SELECT public.red_slet_relation(%s)', v_r));
  IF v_cs IS NULL
     OR EXISTS (SELECT 1 FROM public.relation WHERE id = v_r)
     OR EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = v_r)
     OR EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'relation' AND target_id = v_r)
     OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = ANY(v_ass)) THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T8B: red_slet_relation efterlod % (sæt %)', pg_temp.hp_evidens(v_r), v_cs;
  END IF;
  -- Fortryd af sletningen går gennem vagten igen (som redaktion) og genskaber markeringen med al dens evidens.
  PERFORM pg_temp.hp_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.hp_udskudt();  -- som ved COMMIT: evidensen er tilbage, så KILDE holder
  IF pg_temp.hp_evidens(v_r) IS DISTINCT FROM v_foer THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T8B: fortryd af sletningen gav % (før %)', pg_temp.hp_evidens(v_r), v_foer;
  END IF;
END $t8b$;

-- ---------- 8c. Almindelig personsletning (red_slet_person) og fortryd af den, for hver ende af en henviser_til ----------
-- red_slet_person sletter evidensen før relationerne, så fortryd (omvendt rækkefølge) genskaber markeringen, før
-- samme_som-kantens afklarede konklusion og koordinaterne er tilbage; den udskudte vagt skal først se dem ved slutningen.
DO $t8c$
DECLARE v_r bigint := pg_temp.hp('R_AB2'); v_foer jsonb := pg_temp.hp_evidens(pg_temp.hp('R_AB2')); v_cs bigint; k text;
  v_alle_foer jsonb; v_alle jsonb;
BEGIN
  v_alle_foer := (SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.relation r
                   WHERE r.subjekt_id IN (pg_temp.hp('A'), pg_temp.hp('B')) OR r.objekt_id IN (pg_temp.hp('A'), pg_temp.hp('B')));
  FOREACH k IN ARRAY ARRAY['B','A'] LOOP
    v_cs := pg_temp.hp_som('redaktion', format('SELECT public.red_slet_person(%s)', pg_temp.hp(k)));
    IF v_cs IS NULL OR EXISTS (SELECT 1 FROM public.person WHERE id = pg_temp.hp(k))
       OR EXISTS (SELECT 1 FROM public.relation WHERE id = v_r) THEN
      RAISE EXCEPTION 'HENVISNINGSPOSTER_T8C: red_slet_person(%) fjernede ikke personen og markeringen', k;
    END IF;
    PERFORM pg_temp.hp_udskudt();
    PERFORM pg_temp.hp_som('redaktion', format('SELECT public.red_fortryd_change_set(%s)', v_cs));
    PERFORM pg_temp.hp_udskudt();  -- som ved COMMIT: KOMPONENT og KOORDINAT holder igen
    IF pg_temp.hp_evidens(v_r) IS DISTINCT FROM v_foer THEN
      RAISE EXCEPTION 'HENVISNINGSPOSTER_T8C: fortryd af red_slet_person(%) gav % (før %)', k, pg_temp.hp_evidens(v_r), v_foer;
    END IF;
    v_alle := (SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM public.relation r
                WHERE r.subjekt_id IN (pg_temp.hp('A'), pg_temp.hp('B')) OR r.objekt_id IN (pg_temp.hp('A'), pg_temp.hp('B')));
    IF v_alle IS DISTINCT FROM v_alle_foer THEN
      RAISE EXCEPTION 'HENVISNINGSPOSTER_T8C: A''s og B''s relationer er ikke som før efter fortryd af %', k;
    END IF;
  END LOOP;
END $t8c$;

-- ---------- 9. Personsletning af C fjerner C → D og dens evidens uden FK-fejl (Review Focus 2) ----------
DO $t9$
DECLARE c bigint := pg_temp.hp('C'); v_r bigint := pg_temp.hp('R_CD'); v_ass bigint[]; v_pv jsonb;
BEGIN
  SELECT array_agg(a.id) INTO v_ass FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_r;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  v_pv := public.red_slet_person_helt_preview(c);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_slet_person_helt(c, v_pv->>'sha256');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('app.change_set_id', '', true);
  IF EXISTS (SELECT 1 FROM public.person WHERE id = c)
     OR EXISTS (SELECT 1 FROM public.relation WHERE id = v_r)
     OR EXISTS (SELECT 1 FROM public.assertion WHERE target_type = 'relation' AND target_id = v_r)
     OR EXISTS (SELECT 1 FROM public.conclusion WHERE target_type = 'relation' AND target_id = v_r)
     OR EXISTS (SELECT 1 FROM public.citation WHERE assertion_id = ANY(v_ass)) THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T9: personsletningen efterlod %', pg_temp.hp_evidens(v_r);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.person WHERE id = pg_temp.hp('D')) THEN
    RAISE EXCEPTION 'HENVISNINGSPOSTER_T9: D blev slettet';
  END IF;
END $t9$;
-- Udskudte triggere og FK'er kører nu (filen rulles tilbage, så de ellers aldrig ville køre).
SET CONSTRAINTS ALL IMMEDIATE;

\echo 'OK test-henvisningsposter'
ROLLBACK;
