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
   '[{"pdf_fra":10,"pdf_til":19,"trykt_fra":20},{"pdf_fra":20,"pdf_til":29,"trykt_fra":1}]');

-- omregning trykt -> PDF
DO $t$
DECLARE r record; v text; n int := 0;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    (-38901::bigint,'55','544'),(-38901,'90','596'),(-38901,' 5 5 ','544'),(-38901,'055','544'),
    (-38901,'55–56','544-545'),(-38901,'55-55','544'),(-38901,'56-58','545-548'),
    (-38901,'10','499'),(-38901,'055-056','544-545'),(-38901,'9-10','498-499'),(-38901,'1','490'),(-38901,'92','598'),
    (-38905,'25','15'),(-38905,'5','24'),(-38905,'21-25','11-15'),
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

\echo OK test-kildevaelger
