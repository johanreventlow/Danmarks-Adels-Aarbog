\set ON_ERROR_STOP on
-- #389 kildevælgeren: omvendt sidekort (trykt side -> PDF-side) og citation-byggeren til redaktørens writers.
-- Opdigtede kilder med negative id'er; hvert afsnit kører i sin egen transaktion og rulles tilbage.

-- ---------- hjælpere: private.source_pdf_side og private.red_kildecitation ----------
BEGIN;
INSERT INTO public.source(id,slags,titel,udgave,aar,sidekort) VALUES
  (-38901,'DAA-udgave','Test 1939','DAA T1939',1939,
   '[{"pdf_fra":490,"pdf_til":545,"trykt_fra":1},{"pdf_fra":547,"pdf_til":548,"trykt_fra":57},{"pdf_fra":550,"pdf_til":555,"trykt_fra":59},{"pdf_fra":571,"pdf_til":598,"trykt_fra":65}]'),
  (-38902,'DAA-udgave','Test uden kort','DAA T2000',2000,NULL),
  (-38903,'genealogi-database','Test database',NULL,NULL,NULL),
  (-38904,'DAA-udgave','Test flertydig','DAA T1900',1900,
   '[{"pdf_fra":10,"pdf_til":19,"trykt_fra":1},{"pdf_fra":30,"pdf_til":39,"trykt_fra":1}]'),
  -- trykt_fra stiger ikke: trykte s. 20-29 ligger på PDF 10-19, trykte s. 1-10 på PDF 20-29
  (-38905,'DAA-udgave','Test ikke-monoton','DAA T1800',1800,
   '[{"pdf_fra":10,"pdf_til":19,"trykt_fra":20},{"pdf_fra":20,"pdf_til":29,"trykt_fra":1}]'),
  -- #424 (gyldige kort: sorteret efter PDF uden overlap, men trykt_fra stiger ikke):
  -- begge ender stiger, men midten ligger et andet sted: trykte s. 12-22 på PDF 50-60, før PDF 100-130
  (-38906,'DAA-udgave','Test midte andetsteds','DAA T1700',1700,
   '[{"pdf_fra":50,"pdf_til":60,"trykt_fra":12},{"pdf_fra":100,"pdf_til":110,"trykt_fra":1},{"pdf_fra":120,"pdf_til":130,"trykt_fra":23}]'),
  -- trykte s. 1-22 er sammenhængende på PDF 100-110 og 120-130, men PDF 111-115 er trykte s. 50-54
  (-38907,'DAA-udgave','Test fremmed midte','DAA T1600',1600,
   '[{"pdf_fra":100,"pdf_til":110,"trykt_fra":1},{"pdf_fra":111,"pdf_til":115,"trykt_fra":50},{"pdf_fra":120,"pdf_til":130,"trykt_fra":12}]'),
  -- ikke-monotont (trykte s. 50-59 først i PDF'en), men trykte s. 1-20 ligger i rækkefølge på PDF 100-109 og
  -- 111-120 med en tavle (PDF 110) imellem: et interval over de to afsnit omregnes
  (-38908,'DAA-udgave','Test krydser afsnit','DAA T1500',1500,
   '[{"pdf_fra":10,"pdf_til":19,"trykt_fra":50},{"pdf_fra":100,"pdf_til":109,"trykt_fra":1},{"pdf_fra":111,"pdf_til":120,"trykt_fra":11}]');

-- omregning trykt -> PDF
DO $t$
DECLARE r record; v text; n int := 0;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    (-38901::bigint,'55','544'),(-38901,'90','596'),(-38901,' 5 5 ','544'),(-38901,'055','544'),
    (-38901,'55–56','544-545'),(-38901,'55-55','544'),(-38901,'56-58','545-548'),
    (-38901,'10','499'),(-38901,'055-056','544-545'),(-38901,'9-10','498-499'),(-38901,'1','490'),(-38901,'92','598'),
    (-38905,'25','15'),(-38905,'5','24'),(-38905,'21-25','11-15'),
    -- #424: et interval inden for ét afsnit, eller over afsnit der ligger i rækkefølge, omregnes stadig
    (-38906,'5-11','104-110'),(-38906,'12-22','50-60'),(-38906,'23-25','120-122'),(-38906,'5','104'),
    (-38907,'50-54','111-115'),(-38907,'5-11','104-110'),(-38907,'12-15','120-123'),
    (-38908,'5-15','104-115'),(-38908,'1-20','100-120'),(-38908,'50-59','10-19'),
    (-38901,'55-58','544-548'),(-38901,'50-70','539-576'),
    (-38902,'0012','12'),(-38902,'12-14','12-14'),(-38902,'12 – 014','12-14'),
    (-38901,NULL,NULL),(-38902,NULL,NULL)
  ) AS x(src,inp,outp) LOOP
    v := private.source_pdf_side(r.src, r.inp);
    IF v IS DISTINCT FROM r.outp THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: source_pdf_side(%,%) = % (forventet %)', r.src, r.inp, v, r.outp;
    END IF;
    n := n + 1;
  END LOOP;
  RAISE NOTICE 'OK: % omregninger trykt -> PDF', n;
END $t$;

-- fejlkoder fra source_pdf_side
DO $t$
DECLARE r record; n int := 0; v text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    (-38901::bigint,'93','KILDE_SIDE_UDEN_FOR_SIDEKORT'),
    (-38901,'92-93','KILDE_SIDE_UDEN_FOR_SIDEKORT'),
    (-38904,'5','KILDE_SIDE_FLERTYDIG'),
    -- hver ende findes én gang, men 5 -> PDF 24 og 25 -> PDF 15: et omvendt PDF-interval gættes ikke
    (-38905,'5-25','KILDE_SIDE_FLERTYDIG'),
    -- også omvendt: 11 -> PDF 110, 12 -> PDF 50 (den gamle regel, ikke #424's)
    (-38906,'11-12','KILDE_SIDE_FLERTYDIG'),
    -- #424: 5 -> PDF 104 og 25 -> PDF 122 stiger, men trykte s. 12-22 ligger på PDF 50-60, uden for 104-122
    (-38906,'5-25','KILDE_SIDE_FLERTYDIG'),
    -- #424: 5-15 -> PDF 104-123 rummer PDF 111-115, som er trykte s. 50-54
    (-38907,'5-15','KILDE_SIDE_FLERTYDIG'),
    (-38901,'0','KILDE_SIDE_UGYLDIG'),(-38901,'xii','KILDE_SIDE_UGYLDIG'),(-38901,'56-55','KILDE_SIDE_UGYLDIG'),(-38901,'','KILDE_SIDE_UGYLDIG'),
    (-38902,'0','KILDE_SIDE_UGYLDIG'),(-38902,'xii','KILDE_SIDE_UGYLDIG'),(-38902,'56-55','KILDE_SIDE_UGYLDIG'),(-38902,'','KILDE_SIDE_UGYLDIG'),
    (-38902,'   ','KILDE_SIDE_UGYLDIG'),(-38902,'12-','KILDE_SIDE_UGYLDIG'),(-38902,'1234567890','KILDE_SIDE_UGYLDIG'),
    (-38902,'0-5','KILDE_SIDE_UGYLDIG'),(-38902,'s. 12','KILDE_SIDE_UGYLDIG'),
    (-99999,'12','KILDE_UKENDT')
  ) AS x(src,inp,kode) LOOP
    BEGIN
      v := private.source_pdf_side(r.src, r.inp);
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: source_pdf_side(%,%) gav % i stedet for %', r.src, quote_literal(r.inp), v, r.kode;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM NOT LIKE r.kode || ':%' THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: source_pdf_side(%,%) kastede »%« (forventet %)', r.src, quote_literal(r.inp), SQLERRM, r.kode;
      END IF;
      n := n + 1;
    END;
  END LOOP;
  RAISE NOTICE 'OK: % afvisninger fra source_pdf_side', n;
END $t$;

-- ombytning: source_trykt_side(source_pdf_side(t)) = t for alle trykte sider i kortet
DO $t$
DECLARE t int; v text;
BEGIN
  FOR t IN 1..92 LOOP
    v := public.source_trykt_side(-38901, private.source_pdf_side(-38901, t::text));
    IF v IS DISTINCT FROM t::text THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: ombytning for trykt side % gav %', t, v;
    END IF;
  END LOOP;
  IF public.source_trykt_side(-38901, private.source_pdf_side(-38901,'56-58')) IS DISTINCT FROM '56-58' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: ombytning af interval hen over PDF-hul';
  END IF;
  RAISE NOTICE 'OK: ombytning 1..92';
END $t$;

-- red_kildecitation: gyldige kombinationer
DO $t$
DECLARE r record; c record; n int := 0;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    (NULL::bigint,NULL::text,NULL::boolean,NULL::text, NULL::bigint,NULL::text,'(kilde mangler)',NULL::text),
    (NULL,NULL,NULL,'DAA 1939 s. 3',                   NULL,NULL,'DAA 1939 s. 3',NULL),
    (NULL,NULL,NULL,'',                                NULL,NULL,'',NULL),
    (-38901,'55',true,NULL,                            -38901,'544',NULL,'primær'),
    (-38901,'55',false,'nr. 5',                        -38901,'544','nr. 5','sekundær'),
    (-38901,'55',true,'',                              -38901,'544',NULL,'primær'),
    (-38903,'7',NULL,'   ',                            -38903,'7',NULL,'sekundær'),
    (NULL,NULL,NULL,'   ',                             NULL,NULL,'   ',NULL),
    (-38903,'7',NULL,NULL,                             -38903,'7',NULL,'sekundær'),
    (-38903,'7',true,NULL,                             -38903,'7',NULL,'sekundær'),
    (-38901,NULL,true,NULL,                            -38901,NULL,NULL,'primær'),
    (-38902,'012–014',false,NULL,                      -38902,'12-14',NULL,'sekundær')
  ) AS x(i_src,i_side,i_bog,i_note,o_src,o_side,o_tekst,o_kval) LOOP
    SELECT * INTO c FROM private.red_kildecitation(r.i_src, r.i_side, r.i_bog, r.i_note);
    IF c.source_id IS DISTINCT FROM r.o_src OR c.side IS DISTINCT FROM r.o_side
       OR c.citat_tekst IS DISTINCT FROM r.o_tekst OR c.kvalitet IS DISTINCT FROM r.o_kval THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_kildecitation(%,%,%,%) = (%,%,%,%) (forventet (%,%,%,%))',
        r.i_src, r.i_side, r.i_bog, r.i_note, c.source_id, c.side, c.citat_tekst, c.kvalitet,
        r.o_src, r.o_side, r.o_tekst, r.o_kval;
    END IF;
    n := n + 1;
  END LOOP;
  RAISE NOTICE 'OK: % citationer bygget', n;
END $t$;

-- red_kildecitation: fejlkoder
DO $t$
DECLARE r record; c record; n int := 0;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    (-38901::bigint,'55'::text,NULL::boolean,NULL::text,'KILDE_BOGENS_ORD_MANGLER'),
    (-38901,'55',NULL,'nr. 5',                     'KILDE_BOGENS_ORD_MANGLER'),
    (-38902,NULL,NULL,NULL,                        'KILDE_BOGENS_ORD_MANGLER'),
    (NULL,'55',NULL,NULL,                          'KILDE_SIDE_UDEN_KILDE'),
    (NULL,'55',true,'x',                           'KILDE_SIDE_UDEN_KILDE'),
    (NULL,NULL,true,NULL,                          'KILDE_SIDE_UDEN_KILDE'),
    (NULL,NULL,false,NULL,                         'KILDE_SIDE_UDEN_KILDE'),
    (-99999,'55',true,NULL,                        'KILDE_UKENDT'),
    (-99999,NULL,NULL,NULL,                        'KILDE_UKENDT'),
    (-38901,'93',true,NULL,                        'KILDE_SIDE_UDEN_FOR_SIDEKORT'),
    (-38904,'5',false,NULL,                        'KILDE_SIDE_FLERTYDIG'),
    (-38901,'xii',true,NULL,                       'KILDE_SIDE_UGYLDIG'),
    (-38903,'0',NULL,NULL,                         'KILDE_SIDE_UGYLDIG')
  ) AS x(i_src,i_side,i_bog,i_note,kode) LOOP
    BEGIN
      SELECT * INTO c FROM private.red_kildecitation(r.i_src, r.i_side, r.i_bog, r.i_note);
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_kildecitation(%,%,%,%) kastede ikke %', r.i_src, r.i_side, r.i_bog, r.i_note, r.kode;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM NOT LIKE r.kode || ':%' THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_kildecitation(%,%,%,%) kastede »%« (forventet %)',
          r.i_src, r.i_side, r.i_bog, r.i_note, SQLERRM, r.kode;
      END IF;
      n := n + 1;
    END;
  END LOOP;
  RAISE NOTICE 'OK: % afvisninger fra red_kildecitation', n;
END $t$;

-- beskeden nævner kilden og den indtastede side
DO $t$
BEGIN
  PERFORM private.source_pdf_side(-38901,'93');
  RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: 93 blev ikke afvist';
EXCEPTION WHEN invalid_parameter_value THEN
  IF SQLERRM NOT LIKE '%DAA T1939%' OR SQLERRM NOT LIKE '%93%' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: beskeden mangler kilde eller side: %', SQLERRM;
  END IF;
END $t$;

-- ingen klient-EXECUTE på hjælperne
DO $t$
DECLARE r text; f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['private.source_pdf_side(bigint,text)','private.red_kildecitation(bigint,text,boolean,text)'] LOOP
    FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
      IF has_function_privilege(r, f, 'EXECUTE') THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: % har EXECUTE på %', r, f;
      END IF;
    END LOOP;
  END LOOP;
  IF (SELECT provolatile FROM pg_proc WHERE oid='private.source_pdf_side(bigint,text)'::regprocedure) <> 's'
     OR (SELECT provolatile FROM pg_proc WHERE oid='private.red_kildecitation(bigint,text,boolean,text)'::regprocedure) <> 's' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: hjælperne skal være STABLE';
  END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid='private.source_pdf_side(bigint,text)'::regprocedure)
     OR (SELECT prosecdef FROM pg_proc WHERE oid='private.red_kildecitation(bigint,text,boolean,text)'::regprocedure) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: hjælperne skal være SECURITY INVOKER';
  END IF;
  RAISE NOTICE 'OK: ACL og form';
END $t$;
ROLLBACK;

-- ---------- writers: red_upsert_fakta, red_tilfoej_oplysning, red_opret_fakta, red_edit_oplysning ----------
BEGIN;
INSERT INTO public.source(id,slags,titel,udgave,aar,sidekort) VALUES
  (-38901,'DAA-udgave','Test 1939','DAA T1939',1939,
   '[{"pdf_fra":490,"pdf_til":545,"trykt_fra":1},{"pdf_fra":547,"pdf_til":548,"trykt_fra":57},{"pdf_fra":550,"pdf_til":555,"trykt_fra":59},{"pdf_fra":571,"pdf_til":598,"trykt_fra":65}]'),
  (-38903,'genealogi-database','Test database',NULL,NULL,NULL);
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000038901','kv389-writers@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000038901','redaktion','kv389 writers','kv389-writers@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-38911,false,false),(-38912,false,false);

-- Kalder én writer med kildevælgerens fire felter og returnerer citationens id.
CREATE FUNCTION pg_temp.kv_skriv(p_writer text, p_fact bigint, p_assert bigint,
  p_src bigint, p_side text, p_bog boolean, p_note text) RETURNS bigint LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  RETURN (CASE p_writer
    WHEN 'red_upsert_fakta' THEN red_upsert_fakta('person',-38911,'titel','X', p_kilde_fritekst=>p_note,
      p_source_id=>p_src, p_side_trykt=>p_side, p_bogens_ord=>p_bog)
    WHEN 'red_tilfoej_oplysning' THEN red_tilfoej_oplysning(p_fact,'X', p_kilde_fritekst=>p_note,
      p_source_id=>p_src, p_side_trykt=>p_side, p_bogens_ord=>p_bog)
    WHEN 'red_opret_fakta' THEN red_opret_fakta('person',-38911,'titel','X', p_kilde_fritekst=>p_note,
      p_source_id=>p_src, p_side_trykt=>p_side, p_bogens_ord=>p_bog)
    WHEN 'red_edit_oplysning' THEN red_edit_oplysning(p_assert,'X', p_kilde_fritekst=>p_note,
      p_source_id=>p_src, p_side_trykt=>p_side, p_bogens_ord=>p_bog)
  END ->> 'citation_id')::bigint;
END $f$;
-- standard-EXECUTE er fjernet i public (review 37 ceremoni 1); testhjælperen kaldes som authenticated
GRANT EXECUTE ON FUNCTION pg_temp.kv_skriv(text,bigint,bigint,bigint,text,boolean,text) TO authenticated;

DO $t$
DECLARE
  v_actor uuid := '11000000-0000-0000-0000-000000038901';
  v_fact bigint; a_fact bigint; v_rel bigint; a_rel bigint;
  w text; r record; c record; v_cit bigint; n int := 0; n_cs bigint; n_a bigint; n_c bigint; v_err text; v_seq bigint;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-38911,'titel') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,'gammel',true)
    RETURNING id INTO a_fact;
  INSERT INTO relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle)
    VALUES ('person',-38911,'person',-38912,'bekendt_med') RETURNING id INTO v_rel;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('relation',v_rel,'bekendt',true)
    RETURNING id INTO a_rel;
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);

  -- (a) bundet, kun fritekst og uden kilde: citationen får hjælperens fire værdier, for alle fire writers
  FOREACH w IN ARRAY ARRAY['red_upsert_fakta','red_tilfoej_oplysning','red_opret_fakta','red_edit_oplysning'] LOOP
    FOR r IN SELECT * FROM (VALUES
      (-38901::bigint,'55'::text,false,'nr. 5'::text,       -38901::bigint,'544'::text,'nr. 5'::text,'sekundær'::text),
      (-38901,'55',true,NULL,                                -38901,'544',NULL,'primær'),
      (-38901,'56-58',true,'  ',                             -38901,'545-548',NULL,'primær'),
      (-38903,'7',NULL,NULL,                                 -38903,'7',NULL,'sekundær'),
      (NULL,NULL,NULL,'DAA 1939 s. 3',                       NULL,NULL,'DAA 1939 s. 3',NULL),
      (NULL,NULL,NULL,NULL,                                  NULL,NULL,'(kilde mangler)',NULL)
    ) AS x(i_src,i_side,i_bog,i_note,o_src,o_side,o_tekst,o_kval) LOOP
      SET LOCAL ROLE authenticated;
      v_cit := pg_temp.kv_skriv(w, v_fact, a_fact, r.i_src, r.i_side, r.i_bog, r.i_note);
      RESET ROLE;
      SELECT * INTO c FROM citation WHERE id = v_cit;
      IF c.id IS NULL OR c.source_id IS DISTINCT FROM r.o_src OR c.side IS DISTINCT FROM r.o_side
         OR c.citat_tekst IS DISTINCT FROM r.o_tekst OR c.kvalitet IS DISTINCT FROM r.o_kval THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: %(%,%,%,%) gav citation (%,%,%,%) (forventet (%,%,%,%))',
          w, r.i_src, r.i_side, r.i_bog, r.i_note, c.source_id, c.side, c.citat_tekst, c.kvalitet,
          r.o_src, r.o_side, r.o_tekst, r.o_kval;
      END IF;
      n := n + 1;
    END LOOP;
  END LOOP;
  RAISE NOTICE 'OK: % citationer fra de fire writers', n;

  -- (b) gamle kald (positionelle, som runbooks, db-verify og gammel web): uændret
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  v_cit := (red_upsert_fakta('person',-38911,'navn','X',NULL,NULL,NULL,NULL,'DAA 1939 s. 3')->>'citation_id')::bigint;
  RESET ROLE;
  IF (SELECT (source_id,side,citat_tekst,kvalitet) FROM citation WHERE id=v_cit)
     IS DISTINCT FROM (NULL::bigint,NULL::text,'DAA 1939 s. 3'::text,NULL::text) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: positionelt red_upsert_fakta-kald ændret';
  END IF;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  v_cit := (red_opret_fakta('person',-38911,'titel','X',NULL,NULL,NULL,NULL,NULL)->>'citation_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM red_tilfoej_oplysning(v_fact,'X',NULL,NULL,NULL,NULL,'k');
  PERFORM set_config('app.change_set_id','',true);
  PERFORM red_edit_oplysning(a_fact,'X',NULL,'k');
  RESET ROLE;
  IF (SELECT (source_id,side,citat_tekst,kvalitet) FROM citation WHERE id=v_cit)
     IS DISTINCT FROM (NULL::bigint,NULL::text,'(kilde mangler)'::text,NULL::text) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: positionelt red_opret_fakta-kald uden kilde ændret';
  END IF;
  RAISE NOTICE 'OK: positionelle kald uændrede';

  -- (c) afvist: intet ændringssæt, ingen påstand, ingen citation bliver tilbage. Rækketællingen alene kan ikke fejle
  -- (det afviste kald ruller sin delttransaktion tilbage); change_set-sekvensen rulles ikke tilbage, så den beviser,
  -- at afvisningen sker, før begin_change_set åbner et sæt.
  v_seq := coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set','id')::regclass), 0);
  SELECT count(*) INTO n_cs FROM change_set;
  SELECT count(*) INTO n_a FROM assertion;
  SELECT count(*) INTO n_c FROM citation;
  n := 0;
  FOREACH w IN ARRAY ARRAY['red_upsert_fakta','red_tilfoej_oplysning','red_opret_fakta','red_edit_oplysning'] LOOP
    FOR r IN SELECT * FROM (VALUES
      (-38901::bigint,'55'::text,NULL::boolean,NULL::text,'KILDE_BOGENS_ORD_MANGLER'::text),
      (-38901,'93',true,NULL,                             'KILDE_SIDE_UDEN_FOR_SIDEKORT'),
      (-38901,'s. 5',false,NULL,                          'KILDE_SIDE_UGYLDIG'),
      (NULL,'55',NULL,NULL,                               'KILDE_SIDE_UDEN_KILDE'),
      (-99999,'55',true,NULL,                             'KILDE_UKENDT')
    ) AS x(i_src,i_side,i_bog,i_note,kode) LOOP
      SET LOCAL ROLE authenticated;
      BEGIN
        v_cit := pg_temp.kv_skriv(w, v_fact, a_fact, r.i_src, r.i_side, r.i_bog, r.i_note);
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: %(%,%,%) kastede ikke %', w, r.i_src, r.i_side, r.i_bog, r.kode;
      EXCEPTION WHEN invalid_parameter_value THEN
        IF SQLERRM NOT LIKE r.kode || ':%' THEN
          RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: %(%,%,%) kastede »%« (forventet %)', w, r.i_src, r.i_side, r.i_bog,
            SQLERRM, r.kode;
        END IF;
        n := n + 1;
      END;
      RESET ROLE;
    END LOOP;
  END LOOP;
  IF (SELECT count(*) FROM change_set) <> n_cs OR (SELECT count(*) FROM assertion) <> n_a
     OR (SELECT count(*) FROM citation) <> n_c THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: en afvist skrivning efterlod spor';
  END IF;
  IF coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set','id')::regclass), 0) <> v_seq THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: en afvist skrivning åbnede et ændringssæt (change_set-sekvensen flyttede sig)';
  END IF;
  RAISE NOTICE 'OK: % afvisninger fra de fire writers uden spor', n;

  -- (d) red_edit_oplysning på en relationspåstand: kilde afvises (også før bogens-ord-tjekket); uden kilde som i dag
  FOR r IN SELECT * FROM (VALUES (-38903::bigint,NULL::boolean),(-38901,NULL),(-38901,true)) AS x(i_src,i_bog) LOOP
    SET LOCAL ROLE authenticated;
    BEGIN
      PERFORM set_config('app.change_set_id','',true);
      PERFORM red_edit_oplysning(a_rel,'X', p_source_id=>r.i_src, p_bogens_ord=>r.i_bog);
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: relationspåstand fik kilde %', r.i_src;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM NOT LIKE 'KILDE_KUN_FAKTA:%' THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: relationspåstand kastede »%« (forventet KILDE_KUN_FAKTA)', SQLERRM;
      END IF;
    END;
    RESET ROLE;
  END LOOP;
  IF (SELECT count(*) FROM change_set) <> n_cs OR (SELECT count(*) FROM assertion) <> n_a THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: KILDE_KUN_FAKTA efterlod spor';
  END IF;
  IF coalesce(pg_sequence_last_value(pg_get_serial_sequence('public.change_set','id')::regclass), 0) <> v_seq THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: KILDE_KUN_FAKTA åbnede et ændringssæt (change_set-sekvensen flyttede sig)';
  END IF;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  v_cit := (red_edit_oplysning(a_rel,'kendt', p_kilde_fritekst=>'brev')->>'citation_id')::bigint;
  RESET ROLE;
  IF (SELECT (c2.source_id,c2.side,c2.citat_tekst,c2.kvalitet,a2.target_type,a2.target_id)
        FROM citation c2 JOIN assertion a2 ON a2.id=c2.assertion_id WHERE c2.id=v_cit)
     IS DISTINCT FROM (NULL::bigint,NULL::text,'brev'::text,NULL::text,'relation'::text,v_rel) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_edit_oplysning på relation uden kilde ændret';
  END IF;
  RAISE NOTICE 'OK: KILDE_KUN_FAKTA på relationspåstande';
END $t$;

-- red_set_media_rettigheder (navngivet p_kilde_fritekst gennem red_upsert_fakta) virker uændret
DO $t$
BEGIN
  INSERT INTO media(id,slags,titel,storage_path,upload_status,maa_publiceres)
    VALUES (-38921,'foto','kv389 medie','redaktor/kv/kv389.jpg','klar',false);
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038901',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  PERFORM red_set_media_rettigheder(-38921,'afklaret',false, p_licens=>'CC BY 4.0', p_kilde_fritekst=>'x');
  RESET ROLE;
  IF (SELECT (c.source_id,c.side,c.citat_tekst,c.kvalitet,a.vaerdi_tekst)
        FROM fact f JOIN assertion a ON a.target_type='fact' AND a.target_id=f.id JOIN citation c ON c.assertion_id=a.id
       WHERE f.subjekt_type='media' AND f.subjekt_id=-38921 AND f.faktatype='licens')
     IS DISTINCT FROM (NULL::bigint,NULL::text,'x'::text,NULL::text,'CC BY 4.0'::text) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_set_media_rettigheder skrev ikke licensen med fritekst-kilde';
  END IF;
  RAISE NOTICE 'OK: red_set_media_rettigheder uændret';
END $t$;

-- Fortryd: et bundet red_tilfoej_oplysning fortrydes helt (påstand og citation væk)
DO $t$
DECLARE v_fact bigint; r jsonb; v_cs bigint;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-38912,'titel') RETURNING id INTO v_fact;
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038901',true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r := red_tilfoej_oplysning(v_fact,'Kammerherre', p_source_id=>-38901, p_side_trykt=>'55', p_bogens_ord=>true);
  v_cs := current_setting('app.change_set_id')::bigint;
  RESET ROLE;
  IF NOT EXISTS (SELECT 1 FROM citation WHERE id=(r->>'citation_id')::bigint AND source_id=-38901 AND side='544'
                   AND kvalitet='primær') THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: bundet oplysning ikke skrevet: %', r;
  END IF;
  PERFORM set_config('app.change_set_id','',true);
  SET LOCAL ROLE authenticated;
  PERFORM public.red_fortryd_change_set(v_cs,false);
  RESET ROLE;
  PERFORM set_config('app.change_set_id','',true);
  IF EXISTS (SELECT 1 FROM assertion WHERE id=(r->>'assertion_id')::bigint)
     OR EXISTS (SELECT 1 FROM citation WHERE id=(r->>'citation_id')::bigint) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: fortryd efterlod påstand eller citation';
  END IF;
  RAISE NOTICE 'OK: fortryd af bundet oplysning';
END $t$;

-- præcis én overload pr. writer, og klientadgangen er som før (authenticated, ikke anon)
DO $t$
DECLARE w text; v_sig text;
BEGIN
  FOREACH w IN ARRAY ARRAY['red_upsert_fakta','red_tilfoej_oplysning','red_opret_fakta','red_edit_oplysning'] LOOP
    IF (SELECT count(*) FROM pg_proc WHERE proname=w AND pronamespace='public'::regnamespace) <> 1 THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: % har ikke præcis én overload', w;
    END IF;
    SELECT oid::regprocedure::text INTO v_sig FROM pg_proc WHERE proname=w AND pronamespace='public'::regnamespace;
    -- #564: red_edit_oplysning har siden fået datogrænserne efter kildeparametrene (date,date,text) og #552's
    -- p_erstat_egen (boolean) sidst.
    IF v_sig NOT LIKE '%,bigint,text,boolean)'
       AND NOT (w = 'red_edit_oplysning' AND v_sig LIKE '%,bigint,text,boolean,date,date,text,boolean)') THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: % mangler de tre nye parametre sidst (%)', w, v_sig;
    END IF;
    IF NOT has_function_privilege('authenticated', v_sig, 'EXECUTE') OR has_function_privilege('anon', v_sig, 'EXECUTE')
       OR has_function_privilege('service_role', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: forkert EXECUTE på %', v_sig;
    END IF;
  END LOOP;
  RAISE NOTICE 'OK: én overload pr. writer med kun authenticated-EXECUTE';
END $t$;
ROLLBACK;

-- ---------- ocr: OCR-rettelsen rammer kun importerede påstande ----------
-- Tre steder vælger »importens påstand«: kvalitetsarket (red_person_grid_udsnit), »Ret læsefejl« (red_ret_ocr_felt) og
-- red_ret_ocr_paastand's henvisning til arket. En bundet redaktørpåstand citerer udgaven ligesom importen; den skal
-- opføre sig, som den samme påstand gjorde ubundet før #389 (kilde NULL), og de tre steder skal være enige.
-- -38931: importens navn er rettet af redaktøren med bundet kilde (rettelsen er valgt).
-- -38932: importens navn på ét faktum + et nyt, bundet redaktørfaktum 'navn' (begge valgt).
-- -38933: kontrol, kun importen. -38934: kontrol, import med uforanderlig NULL (kolonnens default er sand).
BEGIN;
INSERT INTO public.source(id,slags,titel,udgave,aar,sidekort,import_key) VALUES
  (-38901,'DAA-udgave','Test 1939','DAA T1939',1939,'[{"pdf_fra":10,"pdf_til":20,"trykt_fra":1}]','kv389:ocr');
INSERT INTO auth.users(id,email) VALUES ('11000000-0000-0000-0000-000000038931','kv389-ocr@example.invalid');
INSERT INTO profiles(id,rolle,navn,email)
  VALUES ('11000000-0000-0000-0000-000000038931','redaktion','kv389 ocr','kv389-ocr@example.invalid');
INSERT INTO person(id,levende,privat) VALUES (-38931,false,false),(-38932,false,false),(-38933,false,false),
  (-38934,false,false);
INSERT INTO person_external_id(person_id,source_id,record_key) VALUES
  (-38931,-38901,'kv389-ocr-1'),(-38932,-38901,'kv389-ocr-2'),(-38933,-38901,'kv389-ocr-3'),(-38934,-38901,'kv389-ocr-4');

-- Importeret, valgt navnepåstand citeret af udgaven (som loaderen skriver den).
CREATE FUNCTION pg_temp.ko_import(p_person bigint, p_navn text, p_uforanderlig boolean DEFAULT true)
RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_fact bigint; v_a bigint;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',p_person,'navn') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,p_navn,p_uforanderlig)
    RETURNING id INTO v_a;
  INSERT INTO citation(assertion_id,source_id,side,citat_tekst,kvalitet) VALUES (v_a,-38901,'12',p_navn,'primær');
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,v_a,'afklaret');
  RETURN v_a;
END $f$;

-- Det, redaktøren så (red_ret_ocr_paastand's driftvagt).
CREATE FUNCTION pg_temp.ko_forventet(p_a bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,
           'valgt_assertion_id',c.valgt_assertion_id,
           'citation_sources',(SELECT coalesce(jsonb_agg(DISTINCT ci.source_id ORDER BY ci.source_id)
                                                 FILTER (WHERE ci.source_id IS NOT NULL),'[]'::jsonb)
                                 FROM citation ci WHERE ci.assertion_id=a.id))
    FROM assertion a JOIN fact f ON f.id=a.target_id
    LEFT JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
   WHERE a.id=p_a
$f$;

-- Arkets navnefelt for én person.
CREATE FUNCTION pg_temp.ko_ark(p_person bigint) RETURNS TABLE(navn text, navn_assertion_id bigint, fp text,
  kan_rettes text, blokarsag text, ocr_context jsonb, qa_koder text[]) LANGUAGE sql AS $f$
  SELECT g.navn, g.navn_assertion_id, g.input_fingerprint->>'navn', g.kan_rettes->>'navn', g.blokarsager->>'navn',
         g.ocr_context->'navn', g.qa_koder
    FROM public.red_person_grid_udsnit(NULL,NULL,p_person) g
$f$;
GRANT EXECUTE ON FUNCTION pg_temp.ko_ark(bigint) TO authenticated;

-- »Ret læsefejl« på navnet; returnerer fejlkoden eller NULL ved succes.
CREATE FUNCTION pg_temp.ko_felt(p_person bigint, p_record text, p_fp text, p_ny text) RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.red_ret_ocr_felt(p_person,'kv389:ocr',p_record,'navn',p_fp,jsonb_build_object('value',p_ny));
  PERFORM set_config('app.change_set_id','',true);
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('app.change_set_id','',true);
  RETURN SQLERRM;
END $f$;
GRANT EXECUTE ON FUNCTION pg_temp.ko_felt(bigint,text,text,text) TO authenticated;

-- red_ret_ocr_paastand på navnet; returnerer fejlkoden eller NULL ved succes.
CREATE FUNCTION pg_temp.ko_paastand(p_a bigint, p_forv jsonb, p_ny text) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('app.change_set_id','',true);
  PERFORM public.red_ret_ocr_paastand(p_a,p_forv,jsonb_build_object('vaerdi_tekst',p_ny));
  PERFORM set_config('app.change_set_id','',true);
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('app.change_set_id','',true);
  RETURN SQLERRM;
END $f$;
GRANT EXECUTE ON FUNCTION pg_temp.ko_paastand(bigint,jsonb,text) TO authenticated;

DO $t$
DECLARE
  a1 bigint; r1 bigint; a2 bigint; e2 bigint; a3 bigint; a4 bigint;
  g record; v_err text; v_forv jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000038931',true);
  a1 := pg_temp.ko_import(-38931,'Sophie Reventlou');
  a2 := pg_temp.ko_import(-38932,'Frederik Reventlou');
  a3 := pg_temp.ko_import(-38933,'Christian Reventlou');
  a4 := pg_temp.ko_import(-38934,'Anna Reventlou',NULL);

  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r1 := (red_edit_oplysning(a1,'Rettet',p_source_id=>-38901,p_side_trykt=>'3',p_bogens_ord=>true)
         ->>'ny_assertion_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  e2 := (red_opret_fakta('person',-38932,'navn','Fr. Reventlow',p_kilde_fritekst=>'nr. 5',
          p_source_id=>-38901,p_side_trykt=>'3',p_bogens_ord=>false)->>'assertion_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  RESET ROLE;
  IF NOT EXISTS (SELECT 1 FROM conclusion c JOIN assertion a ON a.id=c.valgt_assertion_id JOIN citation ci
                   ON ci.assertion_id=a.id AND ci.source_id=-38901
                  WHERE a.id=r1 AND c.status='afklaret' AND a.uforanderlig IS FALSE)
     OR NOT EXISTS (SELECT 1 FROM conclusion c JOIN citation ci ON ci.assertion_id=c.valgt_assertion_id
                     AND ci.source_id=-38901 WHERE c.valgt_assertion_id=e2 AND c.status='afklaret') THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: ocr-fixturen har ikke valgte, bundne redaktørpåstande';
  END IF;

  -- (a) -38931: rettelsen er valgt og bundet. Arket viser stadig rettelsen, men tilbyder den ikke som rettelsesmål;
  -- »Ret læsefejl« finder ingen importpåstand; red_ret_ocr_paastand afviser rettelsen og retter importen selv.
  SET LOCAL ROLE authenticated;
  SELECT * INTO g FROM pg_temp.ko_ark(-38931);
  RESET ROLE;
  IF g.navn IS DISTINCT FROM 'Rettet' OR g.navn_assertion_id IS NOT NULL OR g.fp IS NOT NULL
     OR g.kan_rettes IS DISTINCT FROM 'false' OR g.blokarsag IS DISTINCT FROM 'ingen_kildebelagt_assertion'
     OR g.ocr_context IS NOT NULL OR NOT (g.qa_koder @> ARRAY['ocr_kontekst_mangler']) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (a) arket tilbyder redaktørrettelsen som importens påstand: %', to_jsonb(g);
  END IF;
  SET LOCAL ROLE authenticated;
  v_err := pg_temp.ko_felt(-38931,'kv389-ocr-1',g.fp,'Sophie Reventlow');
  RESET ROLE;
  IF v_err IS DISTINCT FROM 'OCR_ASSERTION_AMBIGUOUS' OR (SELECT vaerdi_tekst FROM assertion WHERE id=r1) <> 'Rettet' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (a) red_ret_ocr_felt ramte redaktørrettelsen (fejl: %)', v_err;
  END IF;
  v_forv := pg_temp.ko_forventet(r1);
  SET LOCAL ROLE authenticated;
  v_err := pg_temp.ko_paastand(r1,v_forv,'Sophie Reventlow');
  RESET ROLE;
  IF v_err IS DISTINCT FROM 'PAASTAND_IKKE_KILDEPAASTAND' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (a) red_ret_ocr_paastand på redaktørrettelsen gav %', v_err;
  END IF;
  v_forv := pg_temp.ko_forventet(a1);
  SET LOCAL ROLE authenticated;
  v_err := pg_temp.ko_paastand(a1,v_forv,'Sophie Reventlow');
  RESET ROLE;
  IF v_err IS NOT NULL OR (SELECT vaerdi_tekst FROM assertion WHERE id=a1) <> 'Sophie Reventlow' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (a) red_ret_ocr_paastand på importen gav %', v_err;
  END IF;
  RAISE NOTICE 'OK: ocr (a) valgt, bundet redaktørrettelse tages ikke for importens påstand';

  -- (b) -38932: et bundet redaktørfaktum ved siden af importens. Som ubundet før #389: arket og »Ret læsefejl« rammer
  -- importen (ikke flere_importerede_facts), og red_ret_ocr_paastand sender importen til arket.
  SET LOCAL ROLE authenticated;
  SELECT * INTO g FROM pg_temp.ko_ark(-38932);
  RESET ROLE;
  IF g.navn IS DISTINCT FROM 'Frederik Reventlou' OR g.navn_assertion_id IS DISTINCT FROM a2 OR g.fp IS NULL
     OR g.kan_rettes IS DISTINCT FROM 'true' OR g.blokarsag IS NOT NULL
     OR g.ocr_context IS DISTINCT FROM to_jsonb('Frederik Reventlou'::text)
     OR g.qa_koder @> ARRAY['flere_importerede_facts'] OR NOT (g.qa_koder @> ARRAY['ocr_kontekst_mangler']) THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (b) arket regner det bundne redaktørfaktum som import: %', to_jsonb(g);
  END IF;
  v_forv := pg_temp.ko_forventet(a2);
  SET LOCAL ROLE authenticated;
  v_err := pg_temp.ko_paastand(a2,v_forv,'Frederik Reventlow');
  RESET ROLE;
  IF v_err IS DISTINCT FROM 'PAASTAND_BRUG_KVALITETSARK' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (b) red_ret_ocr_paastand sender ikke importen til arket (gav %)', v_err;
  END IF;
  SET LOCAL ROLE authenticated;
  v_err := pg_temp.ko_felt(-38932,'kv389-ocr-2',g.fp,'Frederik Reventlow');
  RESET ROLE;
  IF v_err IS NOT NULL OR (SELECT vaerdi_tekst FROM assertion WHERE id=a2) <> 'Frederik Reventlow'
     OR (SELECT vaerdi_tekst FROM assertion WHERE id=e2) <> 'Fr. Reventlow' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (b) red_ret_ocr_felt rettede ikke importen (fejl: %)', v_err;
  END IF;
  RAISE NOTICE 'OK: ocr (b) bundet redaktørfaktum gør ikke importens navn flertydigt';

  -- (c) kontroller uden redaktørpåstand (uforanderlig sand og NULL): uændret — arket tilbyder importen,
  -- red_ret_ocr_paastand henviser til arket, og »Ret læsefejl« retter den påstand, arket viste.
  FOR g IN SELECT * FROM (VALUES (-38933::bigint,'kv389-ocr-3'::text,a3),(-38934,'kv389-ocr-4',a4)) x(p,rk,a) LOOP
    DECLARE k record; BEGIN
      SET LOCAL ROLE authenticated;
      SELECT * INTO k FROM pg_temp.ko_ark(g.p);
      RESET ROLE;
      IF k.navn_assertion_id IS DISTINCT FROM g.a OR k.fp IS NULL OR k.kan_rettes IS DISTINCT FROM 'true' THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (c) arket tilbyder ikke importen for %: %', g.p, to_jsonb(k);
      END IF;
      v_forv := pg_temp.ko_forventet(g.a);
      SET LOCAL ROLE authenticated;
      v_err := pg_temp.ko_paastand(g.a,v_forv,'Rettet læsning');
      RESET ROLE;
      IF v_err IS DISTINCT FROM 'PAASTAND_BRUG_KVALITETSARK' THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (c) red_ret_ocr_paastand for % gav %', g.p, v_err;
      END IF;
      SET LOCAL ROLE authenticated;
      v_err := pg_temp.ko_felt(g.p,g.rk,k.fp,'Rettet læsning');
      RESET ROLE;
      IF v_err IS NOT NULL OR (SELECT vaerdi_tekst FROM assertion WHERE id=g.a) <> 'Rettet læsning' THEN
        RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: (c) red_ret_ocr_felt for % (fejl: %)', g.p, v_err;
      END IF;
    END;
  END LOOP;
  RAISE NOTICE 'OK: ocr (c) kontroller uden redaktørpåstand uændrede';
END $t$;
ROLLBACK;

-- ---------- læser: public_person_facts.udgavens_ord ----------
BEGIN;
INSERT INTO public.source(id,slags,titel,udgave,aar,sidekort) VALUES
  (-38901,'DAA-udgave','Test 1939','DAA T1939',1939,'[{"pdf_fra":490,"pdf_til":545,"trykt_fra":1}]');
INSERT INTO person(id,levende,privat) VALUES (-38941,false,false);
-- læseren kræver kontrakt v2 (som test-6e2-sidekort.sql); omdefinitionen rulles tilbage med transaktionen.
CREATE OR REPLACE FUNCTION public.narrative_record_contract_version() RETURNS integer LANGUAGE sql STABLE
  SET search_path=pg_catalog AS $$ SELECT 2 $$;

-- Fem navne-fakta på én afdød, offentlig person; (uforanderlig, kvalitet) er det eneste, der adskiller dem.
CREATE FUNCTION pg_temp.kl_fakta(p_navn text, p_uforanderlig boolean, p_kvalitet text) RETURNS bigint
LANGUAGE plpgsql AS $f$
DECLARE v_fact bigint; v_a bigint;
BEGIN
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',-38941,'navn') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,p_navn,p_uforanderlig)
    RETURNING id INTO v_a;
  INSERT INTO citation(assertion_id,source_id,side,kvalitet) VALUES (v_a,-38901,'12',p_kvalitet);
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,v_a,'afklaret');
  RETURN v_a;
END $f$;

DO $t$
DECLARE
  a_pri bigint; a_sek bigint; a_nul bigint; a_min bigint; a_flag bigint;
  r record; n int := 0; v_err text;
BEGIN
  a_pri := pg_temp.kl_fakta('Import primær',true,'primær');
  a_sek := pg_temp.kl_fakta('Import sekundær',true,'sekundær');
  a_nul := pg_temp.kl_fakta('Redaktion NULL',false,NULL);
  a_min := pg_temp.kl_fakta('Redaktion min vurdering',false,'sekundær');
  -- importeret påstand med uforanderlig NULL (kolonnen er nullable): tæller som importeret
  a_flag := pg_temp.kl_fakta('Import NULL-flag',NULL,'sekundær');

  SET LOCAL ROLE anon;
  FOR r IN SELECT * FROM public.public_person_facts(ARRAY[-38941::bigint]) LOOP
    n := n + 1;
    IF r.udgavens_ord IS NULL THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: udgavens_ord er NULL for %', r.assertion_id;
    END IF;
    IF r.udgavens_ord IS DISTINCT FROM (r.assertion_id <> a_min) THEN
      RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: udgavens_ord % for assertion % (min vurdering = %)',
        r.udgavens_ord, r.assertion_id, a_min;
    END IF;
  END LOOP;
  RESET ROLE;
  IF n <> 5 THEN RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: forventede 5 rækker, fik %', n; END IF;
  RAISE NOTICE 'OK: læser udgavens_ord sand/sand/sand/falsk (+ NULL-flag som import)';

  -- inputloftet er uændret: 21 id'er gennem REST afvises, 20 går igennem
  PERFORM set_config('request.method','POST',true);
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.public_person_facts((SELECT array_agg(-39000-g) FROM generate_series(1,21) g));
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  PERFORM public.public_person_facts((SELECT array_agg(-39000-g) FROM generate_series(1,20) g));
  RESET ROLE;
  PERFORM set_config('request.method','',true);
  IF v_err IS DISTINCT FROM 'PUBLIC_PERSON_FACTS_FOR_MANGE_ID' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: 21 id''er gav %', v_err;
  END IF;

  IF NOT has_function_privilege('anon','public.public_person_facts(bigint[])','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.public_person_facts(bigint[])','EXECUTE')
     OR has_function_privilege('service_role','public.public_person_facts(bigint[])','EXECUTE') THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: grants på public_person_facts';
  END IF;
  RAISE NOTICE 'OK: læser input-loft og grants';
END $t$;
ROLLBACK;

-- ---------- red_ret_paastand: kun importerede påstande (review I3) ----------
-- Før #389 havde redaktørens påstand en citation uden kilde og faldt på PAASTAND_KILDE_DELT. Bundet til en udgave
-- citeres den af præcis forslagets kilde; uden uforanderlig-vagten ville »bogen har ret« rette redaktørens påstand.
BEGIN;
\ir fixtures/relation-5b.sql
\ir fixtures/relation-2a.sql
DO $t$
DECLARE
  v_actor uuid := '11000000-0000-0000-0000-000000038951';
  v_p bigint := -38951; v_s bigint := -38951;
  m jsonb; v_post jsonb; v_fact bigint; a_imp bigint; a_egen bigint; i_titel uuid;
  v_err text; v_state text; r jsonb;
BEGIN
  PERFORM pg_temp.f5b_actor(v_actor);
  INSERT INTO person(id,levende,privat) VALUES (v_p,false,false);
  m := pg_temp.f5b_source(v_s);
  v_post := pg_temp.f5b_post(v_s,m,'P38951','Anna Alfa. Kammerherre.',ARRAY['Anna Alfa.','Kammerherre.'],v_p,v_actor);
  PERFORM pg_temp.f2a_event_for_state((v_post->>'principal')::uuid);
  -- importeret titel, citeret af kilden
  INSERT INTO fact(subjekt_type,subjekt_id,faktatype) VALUES ('person',v_p,'titel') RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type,target_id,vaerdi_tekst,uforanderlig) VALUES ('fact',v_fact,'Kammerherre',true)
    RETURNING id INTO a_imp;
  INSERT INTO conclusion(target_type,target_id,valgt_assertion_id,status) VALUES ('fact',v_fact,a_imp,'afklaret');
  INSERT INTO citation(assertion_id,source_id,citat_tekst,side) VALUES (a_imp,v_s,'kv389','3');
  -- forslaget fra samme kilde (version 1, proposed)
  i_titel := gen_random_uuid();
  INSERT INTO private.interpretation(id,interpretation_key,version,source_id,source_persona_id,interpretation_kind,
    predicate,value,schema_version,derivation_kind,confidence,status,method,extraction_run_id)
    VALUES (i_titel,gen_random_uuid(),1,v_s,(v_post->>'principal')::uuid,'property','person.title',
      to_jsonb('Overhofmarskal'::text),'1.0','source_statement',1,'proposed','fixture',(m->>'run')::uuid);
  INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal)
    VALUES (i_titel,(v_post->'clauses'->>0)::uuid,'supporting',1);

  -- redaktørens egen titel, bundet til samme kilde som »bogens ord«
  PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  a_egen := (red_opret_fakta('person',v_p,'titel','Kammerjunker',p_source_id=>v_s,p_side_trykt=>'3',
              p_bogens_ord=>true)->>'assertion_id')::bigint;
  PERFORM set_config('app.change_set_id','',true);
  RESET ROLE;
  IF (SELECT uforanderlig FROM assertion WHERE id=a_egen) IS DISTINCT FROM false
     OR ARRAY(SELECT DISTINCT source_id FROM citation WHERE assertion_id=a_egen) IS DISTINCT FROM ARRAY[v_s] THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: fixturen har ingen bundet redaktørpåstand';
  END IF;

  -- (a) redaktørens bundne påstand afvises
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM set_config('app.change_set_id','',true);
    PERFORM public.red_ret_paastand(a_egen,
      (SELECT jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'vaerdi_tekst',a.vaerdi_tekst,
                'date_raw',a.date_raw,'valgt_assertion_id',c.valgt_assertion_id,
                'citation_sources',jsonb_build_array(v_s))
         FROM assertion a JOIN fact f ON f.id=a.target_id
         JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id WHERE a.id=a_egen),
      'bogen_har_ret',i_titel);
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE;
  END;
  RESET ROLE;
  IF v_err IS NULL OR v_err NOT LIKE 'PAASTAND_IKKE_KILDEPAASTAND: %' OR v_state IS DISTINCT FROM '22023'
     OR (SELECT vaerdi_tekst FROM assertion WHERE id=a_egen) IS DISTINCT FROM 'Kammerjunker' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_ret_paastand på redaktørens påstand gav % (%)', v_err, v_state;
  END IF;
  RAISE NOTICE 'OK: red_ret_paastand afviser redaktørens bundne påstand';

  -- (b) den importerede påstand rettes stadig
  SET LOCAL ROLE authenticated;
  PERFORM set_config('app.change_set_id','',true);
  r := public.red_ret_paastand(a_imp,
    (SELECT jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'vaerdi_tekst',a.vaerdi_tekst,
              'date_raw',a.date_raw,'valgt_assertion_id',c.valgt_assertion_id,
              'citation_sources',jsonb_build_array(v_s))
       FROM assertion a JOIN fact f ON f.id=a.target_id
       JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id WHERE a.id=a_imp),
    'bogen_har_ret',i_titel);
  PERFORM set_config('app.change_set_id','',true);
  RESET ROLE;
  IF (r->>'assertion_id')::bigint IS DISTINCT FROM a_imp
     OR (SELECT vaerdi_tekst FROM assertion WHERE id=a_imp) IS DISTINCT FROM 'Overhofmarskal' THEN
    RAISE EXCEPTION 'KILDEVAELGER_TEST_FAILED: red_ret_paastand på importen gav %', r;
  END IF;
  RAISE NOTICE 'OK: red_ret_paastand retter stadig den importerede påstand';
END $t$;
ROLLBACK;

\echo OK test-kildevaelger
