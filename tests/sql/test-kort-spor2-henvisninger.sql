\set ON_ERROR_STOP on

-- Kortets koordinater, spor 2 (Wikidata), task 3: henvisningsinventaret private.place_henvisninger og
-- private.place_henvisning_par (spec docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md, G.4). Inventaret
-- tæller alt, der kan pege på en place-række, så en senere fortrydelse kan nægte at slette et sted i brug.
-- Afsnit 1: ét sted med én henvisning af hver art giver hver sin kilde med antal = 1; et urørt sted giver 0 rækker.
-- Afsnit 2: inventarvagten — hvert (X_type, X_id)-par i public skal stå i place_henvisning_par() eller på en lukket
-- undtagelsesliste med begrundelse; en ny tabel med foo_type/foo_id gør vagten rød (mutationstest i en undertransaktion).
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede (generiske stednavne).

BEGIN;

-- ---------- Vagten ----------
-- Selvstændig plpgsql-krop (mellem BEGIN og END): kan løftes ordret ind i en DO-blok (db-verify, task 4).
CREATE FUNCTION pg_temp.k2_hv_vagt() RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_udaekket text; v_fk_udaekket text;
BEGIN
  SELECT string_agg(p.tabel || '(' || p.type_kol || ',' || p.id_kol || ')', ', ' ORDER BY p.tabel, p.type_kol)
    INTO v_udaekket
    FROM (SELECT t.table_name::text AS tabel, t.column_name::text AS type_kol, i.column_name::text AS id_kol
            FROM information_schema.columns t
            JOIN information_schema.tables tb
              ON tb.table_schema = t.table_schema AND tb.table_name = t.table_name AND tb.table_type = 'BASE TABLE'
            JOIN information_schema.columns i
              ON i.table_schema = t.table_schema AND i.table_name = t.table_name
             AND i.column_name = substr(t.column_name, 1, length(t.column_name) - 5) || '_id'
           WHERE t.table_schema = 'public' AND t.column_name ~ '_type$') p
   WHERE NOT EXISTS (SELECT 1 FROM private.place_henvisning_par() d
                      WHERE d.tabel = p.tabel AND d.type_kol = p.type_kol AND d.id_kol = p.id_kol)
     -- Lukket undtagelsesliste (hver med begrundelse). Ændres kun ved en beslutning.
     AND NOT EXISTS (SELECT 1 FROM (VALUES
           ('change_set',   'subjekt_type', 'subjekt_id', 'historik: loggen over hvem der ændrede hvad; følger stedet og blokerer ikke en sletning'),
           ('text_mention', 'kilde_type',   'kilde_id',   'kilde-enden er altid narrative eller note, aldrig et sted; stedet er maal-enden (dækket)'),
           ('entity_description', 'subjekt_type', 'subjekt_id', 'trg_entity_description_subject afviser place som subjekt; stedet nævnes kun via klikbart mærke i teksten (dækket)')
         ) u(tabel, type_kol, id_kol, begrundelse)
          WHERE u.tabel = p.tabel AND u.type_kol = p.type_kol AND u.id_kol = p.id_kol);
  IF v_udaekket IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: kort-spor2 henvisningspar udækket: %', v_udaekket
      USING HINT = 'Føj parret til private.place_henvisning_par() og place_henvisninger() (eller til undtagelseslisten med begrundelse).';
  END IF;
  -- Kolonner uden _type-makker: hver fremmednøgle til place skal være en af de tre kendte (fact.sted_id, estate.sted_id,
  -- estate.godssted_id); en ny FK skal også tælles i place_henvisninger().
  SELECT string_agg(c.conrelid::regclass::text || '(' || a.attname || ')', ', ' ORDER BY c.conrelid::regclass::text, a.attname)
    INTO v_fk_udaekket
    FROM pg_constraint c
    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey)
   WHERE c.contype = 'f' AND c.confrelid = 'public.place'::regclass
     AND (c.conrelid::regclass::text, a.attname::text) NOT IN (('estate','sted_id'), ('estate','godssted_id'), ('fact','sted_id'));
  IF v_fk_udaekket IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: kort-spor2 henvisningspar udækket: fremmednøgle til place: %', v_fk_udaekket;
  END IF;
END
$f$;

-- Forventet antal pr. kilde for sted p_pl (kun rækker med antal > 0), som tekst 'kilde=antal' i kildens rækkefølge.
CREATE FUNCTION pg_temp.k2_hv_set(p_pl bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT coalesce(string_agg(kilde || '=' || antal, ' ' ORDER BY kilde COLLATE "C"), '') FROM private.place_henvisninger(p_pl)
$f$;

-- ---------- 0. Rettigheder og form ----------
DO $t0$
DECLARE f regprocedure; v_rolle text;
BEGIN
  FOREACH f IN ARRAY ARRAY['private.place_henvisninger(bigint)'::regprocedure,
                           'private.place_henvisning_par()'::regprocedure] LOOP
    FOREACH v_rolle IN ARRAY ARRAY['public','anon','authenticated','service_role'] LOOP
      IF v_rolle = 'public' THEN
        IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                    WHERE p.oid = f AND a.grantee = 0 AND a.privilege_type = 'EXECUTE') THEN
          RAISE EXCEPTION 'FEJL: % kan kaldes af PUBLIC', f;
        END IF;
      ELSIF has_function_privilege(v_rolle, f, 'EXECUTE') THEN
        RAISE EXCEPTION 'FEJL: % kan kaldes af %', f, v_rolle;
      END IF;
    END LOOP;
    IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = f) THEN
      RAISE EXCEPTION 'FEJL: % er ikke SECURITY DEFINER', f;
    END IF;
    IF NOT (SELECT 'search_path=pg_catalog, public, private' = ANY(p.proconfig) FROM pg_proc p WHERE p.oid = f) THEN
      RAISE EXCEPTION 'FEJL: % har ikke search_path = pg_catalog, public, private', f;
    END IF;
    IF (SELECT p.provolatile FROM pg_proc p WHERE p.oid = f) <> 's' THEN
      RAISE EXCEPTION 'FEJL: % er ikke STABLE', f;
    END IF;
  END LOOP;
END
$t0$;

-- ---------- 1. Én henvisning af hver art ----------
DO $t1$
DECLARE
  v_pl bigint; v_rent bigint; v_barn bigint; v_est bigint; v_est2 bigint; v_ekstra bigint;
  v_forventet text;
BEGIN
  -- story.skabt_af defaulter til auth.uid(); giv det en (opdigtet) bruger.
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  -- Et urørt sted: ingen rækker.
  INSERT INTO public.place(navn, type) VALUES ('t-k2-hv-urort', 'by') RETURNING id INTO v_rent;
  IF (SELECT count(*) FROM private.place_henvisninger(v_rent)) <> 0 THEN
    RAISE EXCEPTION 'FEJL: urørt sted gav henvisninger: %', pg_temp.k2_hv_set(v_rent);
  END IF;

  INSERT INTO public.place(navn, type) VALUES ('t-k2-hv-sted', 'by') RETURNING id INTO v_pl;
  -- place.parent_id
  INSERT INTO public.place(navn, type, parent_id) VALUES ('t-k2-hv-barn', 'bydel', v_pl) RETURNING id INTO v_barn;
  -- estate.sted_id og estate.godssted_id (to forskellige godser, så hver kilde får præcis én række)
  INSERT INTO public.estate(navn, sted_id) VALUES ('t-k2-hv-gods-sted', v_pl) RETURNING id INTO v_est;
  INSERT INTO public.estate(navn, godssted_id) VALUES ('t-k2-hv-gods-godssted', v_pl) RETURNING id INTO v_est2;
  -- Et gods som ikke-sted-ende af polymorfe rækker (kun place-enden tælles).
  INSERT INTO public.estate(navn) VALUES ('t-k2-hv-gods-ekstra') RETURNING id INTO v_ekstra;

  -- fact.sted_id (faktum om gods) og fact(subjekt_type, subjekt_id)
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('estate', v_ekstra, 't-k2-hv-sted', v_pl);
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES ('place', v_pl, 't-k2-hv-subjekt');
  -- relation subjekt og objekt
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('place', v_pl, 'estate', v_ekstra, 't-k2-hv-rolle');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('estate', v_ekstra, 'place', v_pl, 't-k2-hv-rolle');
  -- assertion: objekt og mål; conclusion: mål (ingen hård FK på polymorfe mål)
  INSERT INTO public.assertion(target_type, target_id, objekt_type, objekt_id) VALUES ('estate', v_ekstra, 'place', v_pl);
  INSERT INTO public.assertion(target_type, target_id) VALUES ('place', v_pl);
  INSERT INTO public.conclusion(target_type, target_id) VALUES ('place', v_pl);
  -- note med mål; narrative med subjekt; og en narrative, der nævner stedet med et mærke (giver text_mention via trigger)
  INSERT INTO public.note(target_type, target_id, indhold) VALUES ('place', v_pl, 'ingen mærker her');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, tekst) VALUES ('place', v_pl, 'ingen mærker her');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('Ved [[place:%s|Teststed]] lå et gods.', v_pl));
  -- haendelse (kræver narrative_id og noegle) og suggestion
  INSERT INTO public.haendelse(subjekt_type, subjekt_id, narrative_id, noegle, klausul)
    VALUES ('place', v_pl, (SELECT n.id FROM public.narrative n WHERE n.subjekt_type = 'place' AND n.subjekt_id = v_pl), 't-k2-hv', 'testklausul');
  INSERT INTO public.suggestion(subjekt_type, subjekt_id) VALUES ('place', v_pl);
  -- story: subjekt, samt klikbart mærke i titel og i tekst (hvert på sin story, begge med estate som subjekt)
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst) VALUES ('place', v_pl, 'ingen mærker her');
  INSERT INTO public.story(subjekt_type, subjekt_id, titel, tekst)
    VALUES ('estate', v_ekstra, format('Om [[place:%s|Teststed]]', v_pl), 'ingen mærker her');
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('Her står [[place:%s|Teststed]] i teksten.', v_pl));
  -- entity_description: subjektet kan ikke være et sted (undtagelseslisten hviler på det); mærket i teksten kan
  BEGIN
    INSERT INTO public.entity_description(subjekt_type, subjekt_id, kind, tekst) VALUES ('place', v_pl, 'overview', 'ingen mærker her');
    RAISE EXCEPTION 'FEJL: entity_description accepterede subjekt_type place';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'ENTITY_DESCRIPTION_SUBJECT_INVALID' THEN RAISE; END IF;
  END;
  INSERT INTO public.entity_description(subjekt_type, subjekt_id, kind, tekst)
    VALUES ('estate', v_ekstra, 'history', format('Ved [[place:%s|Teststed]].', v_pl));

  -- Et mærke, der IKKE er klikbart (uafsluttet hoved), og et mærke for et andet sted tælles ikke.
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('[[place:%s|aldrig lukket', v_pl));
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('Her står [[place:%s|Et andet sted]].', v_rent));

  v_forventet := 'entity_description.tekst-maerke=1 estate.godssted_id=1 estate.sted_id=1 '
    || 'fact.sted_id=1 fact.subjekt=1 haendelse.subjekt=1 narrative.subjekt=1 note.target=1 place.parent_id=1 '
    || 'relation.objekt=1 relation.subjekt=1 story.subjekt=1 story.tekst-maerke=1 story.titel-maerke=1 '
    || 'suggestion.subjekt=1 text_mention.maal=1 assertion.objekt=1 assertion.target=1 conclusion.target=1';
  -- Sortér forventet liste på samme måde som k2_hv_set (COLLATE "C").
  SELECT string_agg(x, ' ' ORDER BY x COLLATE "C") INTO v_forventet FROM unnest(string_to_array(v_forventet, ' ')) x;
  IF pg_temp.k2_hv_set(v_pl) IS DISTINCT FROM v_forventet THEN
    RAISE EXCEPTION E'FEJL: henvisninger til sted %\n  fik:     %\n  ventede: %', v_pl, pg_temp.k2_hv_set(v_pl), v_forventet;
  END IF;
  -- Det urørte sted er stadig urørt (mærket for det andet sted ramte kun det).
  IF pg_temp.k2_hv_set(v_rent) IS DISTINCT FROM 'story.tekst-maerke=1' THEN
    RAISE EXCEPTION 'FEJL: det andet sted fik %, ventede kun story.tekst-maerke=1', pg_temp.k2_hv_set(v_rent);
  END IF;
  -- Barnet er selv et sted uden henvisninger.
  IF (SELECT count(*) FROM private.place_henvisninger(v_barn)) <> 0 THEN
    RAISE EXCEPTION 'FEJL: barnestedet gav henvisninger: %', pg_temp.k2_hv_set(v_barn);
  END IF;
  -- Et ikke-eksisterende sted giver ingen rækker.
  IF (SELECT count(*) FROM private.place_henvisninger(-1)) <> 0 THEN
    RAISE EXCEPTION 'FEJL: ikke-eksisterende sted gav henvisninger';
  END IF;
END
$t1$;

-- ---------- 2. Inventarvagten ----------
-- Ren i dag (alle par dækket eller på undtagelseslisten).
SELECT pg_temp.k2_hv_vagt();

-- Mutation: en ny tabel med foo_type/foo_id gør vagten rød. Subtransaktionen rulles tilbage bagefter.
DO $t2$
DECLARE v_msg text; v_rod boolean := false;
BEGIN
  BEGIN
    CREATE TABLE public.t_k2_hv_foo (foo_type text, foo_id bigint);
    BEGIN
      PERFORM pg_temp.k2_hv_vagt();
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
      v_rod := true;
    END;
    RAISE EXCEPTION 'k2_hv_rul_tilbage';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'k2_hv_rul_tilbage' THEN RAISE; END IF;
  END;
  IF NOT v_rod THEN
    RAISE EXCEPTION 'FEJL: vagten blev ikke rød ved en ny tabel med foo_type/foo_id';
  END IF;
  IF strpos(v_msg, 'FEJL: kort-spor2 henvisningspar udækket: ') <> 1 OR strpos(v_msg, 't_k2_hv_foo(foo_type,foo_id)') = 0 THEN
    RAISE EXCEPTION 'FEJL: vagtens meddelelse var uventet: %', v_msg;
  END IF;
  IF to_regclass('public.t_k2_hv_foo') IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: mutationstabellen blev ikke rullet tilbage';
  END IF;
END
$t2$;

-- Mutation 2: en ny fremmednøgle til place (kolonne uden type-makker) gør også vagten rød.
DO $t3$
DECLARE v_msg text; v_rod boolean := false;
BEGIN
  BEGIN
    CREATE TABLE public.t_k2_hv_fk (sted bigint REFERENCES public.place(id));
    BEGIN
      PERFORM pg_temp.k2_hv_vagt();
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
      v_rod := true;
    END;
    RAISE EXCEPTION 'k2_hv_rul_tilbage';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'k2_hv_rul_tilbage' THEN RAISE; END IF;
  END;
  IF NOT v_rod OR strpos(v_msg, 'FEJL: kort-spor2 henvisningspar udækket: ') <> 1 OR strpos(v_msg, 't_k2_hv_fk(sted)') = 0 THEN
    RAISE EXCEPTION 'FEJL: ny FK til place gav ikke rød vagt: %', coalesce(v_msg, '(ingen fejl)');
  END IF;
END
$t3$;

ROLLBACK;

\echo OK test-kort-spor2-henvisninger
