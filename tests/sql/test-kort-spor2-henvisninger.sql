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
-- Selvstændig plpgsql-krop (mellem BEGIN og END): løftet ind i verify-enheden kort-spor2-koordinater (db-verify.sql,
-- punkt 10) med samme logik og hints; kun meddelelsernes præfiks er enhedens. Ret begge steder.
CREATE FUNCTION pg_temp.k2_hv_vagt() RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_udaekket text; v_fk_udaekket text;
BEGIN
  SELECT string_agg(p.tabel || '(' || p.type_kol || ',' || p.id_kol || ')', ', ' ORDER BY p.tabel, p.type_kol)
    INTO v_udaekket
    FROM (SELECT c.relname::text AS tabel, t.attname::text AS type_kol, i.attname::text AS id_kol
            FROM pg_class c
            JOIN pg_attribute t ON t.attrelid = c.oid AND t.attnum > 0 AND NOT t.attisdropped AND t.attname ~ '_type$'
            JOIN pg_attribute i ON i.attrelid = c.oid AND i.attnum > 0 AND NOT i.attisdropped
             AND i.attname = substr(t.attname, 1, length(t.attname) - 5) || '_id'
           WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')) p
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
      USING HINT = 'Føj parret til private.place_henvisning_par() (place_henvisninger() bygger sine polymorfe grene ud fra listen) og en testrække til tests/sql/test-kort-spor2-henvisninger.sql — eller til undtagelseslisten med begrundelse.';
  END IF;
  -- Kolonner uden _type-makker: hver fremmednøgle til place skal være en af de tre kendte (fact.sted_id, estate.sted_id,
  -- estate.godssted_id); en ny FK skal også tælles i place_henvisninger(). Navnet bygges af tabelnavnet (ikke
  -- regclass-tekst), så meddelelsen er ens under enhver search_path (som i verify-enheden kort-spor2-koordinater).
  SELECT string_agg(x.navn, ', ' ORDER BY x.navn) INTO v_fk_udaekket
    FROM (SELECT CASE WHEN n.nspname = 'public' THEN r.relname::text ELSE n.nspname || '.' || r.relname END
                   || '(' || a.attname || ')' AS navn
            FROM pg_constraint c
            JOIN pg_class r ON r.oid = c.conrelid
            JOIN pg_namespace n ON n.oid = r.relnamespace
            JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey)
           WHERE c.contype = 'f' AND c.confrelid = 'public.place'::regclass
             AND NOT ((c.conrelid = 'public.estate'::regclass AND a.attname IN ('sted_id', 'godssted_id'))
                   OR (c.conrelid = 'public.fact'::regclass AND a.attname = 'sted_id')
                   OR (c.conrelid = 'public.place_navneform'::regclass AND a.attname = 'place_id'))) x;
  IF v_fk_udaekket IS NOT NULL THEN
    RAISE EXCEPTION 'FEJL: kort-spor2 henvisningspar udækket: fremmednøgle til place: %', v_fk_udaekket
      USING HINT = 'Tæl fremmednøglen i private.place_henvisninger() (FK''erne er skrevet ud dér), føj den til listen her og i testen, og giv den en testrække.';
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
-- Fylder ét sted med én række af hver art. p_typ er den typetekst, de polymorfe rækker gemmes med ('place' eller en
-- variant med store bogstaver: red_suggest og red_upsert_fakta gemmer typen rå). p_dir_tm: text_mention-rækken
-- skrives direkte (med p_typ som maal_type) i stedet for via en narrative med et mærke.
CREATE FUNCTION pg_temp.k2_hv_fyld(p_pl bigint, p_typ text, p_dir_tm boolean) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_ekstra bigint; v_n bigint;
BEGIN
  -- place.parent_id
  INSERT INTO public.place(navn, type, parent_id) VALUES ('t-k2-hv-barn', 'bydel', p_pl);
  -- estate.sted_id og estate.godssted_id (to forskellige godser, så hver kilde får præcis én række)
  INSERT INTO public.estate(navn, sted_id) VALUES ('t-k2-hv-gods-sted', p_pl);
  INSERT INTO public.estate(navn, godssted_id) VALUES ('t-k2-hv-gods-godssted', p_pl);
  -- Et gods som anden ende af de polymorfe rækker (kun place-enden tælles).
  INSERT INTO public.estate(navn) VALUES ('t-k2-hv-gods-ekstra') RETURNING id INTO v_ekstra;

  -- fact.sted_id (faktum om gods) og fact(subjekt_type, subjekt_id)
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('estate', v_ekstra, 't-k2-hv-sted', p_pl);
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES (p_typ, p_pl, 't-k2-hv-subjekt');
  -- relation subjekt og objekt
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES (p_typ, p_pl, 'estate', v_ekstra, 't-k2-hv-rolle');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('estate', v_ekstra, p_typ, p_pl, 't-k2-hv-rolle');
  -- assertion: objekt og mål; conclusion: mål (ingen hård FK på polymorfe mål)
  INSERT INTO public.assertion(target_type, target_id, objekt_type, objekt_id) VALUES ('estate', v_ekstra, p_typ, p_pl);
  INSERT INTO public.assertion(target_type, target_id) VALUES (p_typ, p_pl);
  INSERT INTO public.conclusion(target_type, target_id) VALUES (p_typ, p_pl);
  -- note med mål; narrative med subjekt
  INSERT INTO public.note(target_type, target_id, indhold) VALUES (p_typ, p_pl, 'ingen mærker her');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, tekst) VALUES (p_typ, p_pl, 'ingen mærker her');
  -- text_mention: via en narrative med et mærke (giver rækken via trigger) eller direkte
  IF p_dir_tm THEN
    INSERT INTO public.text_mention(kilde_type, kilde_id, maal_type, maal_id) VALUES ('note', -p_pl, p_typ, p_pl);
  ELSE
    INSERT INTO public.narrative(subjekt_type, subjekt_id, tekst)
      VALUES ('estate', v_ekstra, format('Ved [[place:%s|Teststed]] lå et gods.', p_pl));
  END IF;
  -- haendelse (kræver narrative_id og noegle) og suggestion
  INSERT INTO public.haendelse(subjekt_type, subjekt_id, narrative_id, noegle, klausul)
    VALUES (p_typ, p_pl, (SELECT n.id FROM public.narrative n WHERE n.subjekt_type = p_typ AND n.subjekt_id = p_pl), 't-k2-hv', 'testklausul');
  INSERT INTO public.suggestion(subjekt_type, subjekt_id) VALUES (p_typ, p_pl);
  -- story: subjekt, samt klikbart mærke i titel og i tekst (hvert på sin story, begge med estate som subjekt)
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst) VALUES (p_typ, p_pl, 'ingen mærker her');
  INSERT INTO public.story(subjekt_type, subjekt_id, titel, tekst)
    VALUES ('estate', v_ekstra, format('Om [[place:%s|Teststed]]', p_pl), 'ingen mærker her');
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('Her står [[place:%s|Teststed]] i teksten.', p_pl));
  -- entity_description: subjektet kan ikke være et sted (undtagelseslisten hviler på det); mærket i teksten kan
  BEGIN
    INSERT INTO public.entity_description(subjekt_type, subjekt_id, kind, tekst) VALUES ('place', p_pl, 'overview', 'ingen mærker her');
    RAISE EXCEPTION 'FEJL: entity_description accepterede subjekt_type place';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'ENTITY_DESCRIPTION_SUBJECT_INVALID' THEN RAISE; END IF;
  END;
  INSERT INTO public.entity_description(subjekt_type, subjekt_id, kind, tekst)
    VALUES ('estate', v_ekstra, 'history', format('Ved [[place:%s|Teststed]].', p_pl));
END
$f$;

DO $t1$
DECLARE
  v_pl bigint; v_stor bigint; v_rent bigint; v_barn bigint; v_ekstra bigint;
  v_forventet text; v_par record; v_kilde text;
BEGIN
  -- story.skabt_af defaulter til auth.uid(); giv det en (opdigtet) bruger.
  PERFORM set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true);
  -- Et urørt sted: ingen rækker.
  INSERT INTO public.place(navn, type) VALUES ('t-k2-hv-urort', 'by') RETURNING id INTO v_rent;
  IF (SELECT count(*) FROM private.place_henvisninger(v_rent)) <> 0 THEN
    RAISE EXCEPTION 'FEJL: urørt sted gav henvisninger: %', pg_temp.k2_hv_set(v_rent);
  END IF;

  INSERT INTO public.place(navn, type) VALUES ('t-k2-hv-sted', 'by') RETURNING id INTO v_pl;
  INSERT INTO public.place(navn, type) VALUES ('t-k2-hv-sted-stor', 'by') RETURNING id INTO v_stor;
  PERFORM pg_temp.k2_hv_fyld(v_pl, 'place', false);
  PERFORM pg_temp.k2_hv_fyld(v_stor, 'Place', true);
  SELECT id INTO v_ekstra FROM public.estate WHERE navn = 't-k2-hv-gods-ekstra' ORDER BY id LIMIT 1;

  v_forventet := 'entity_description.tekst-maerke=1 estate.godssted_id=1 estate.sted_id=1 '
    || 'fact.sted_id=1 fact.subjekt=1 haendelse.subjekt=1 narrative.subjekt=1 note.target=1 place.parent_id=1 '
    || 'relation.objekt=1 relation.subjekt=1 story.subjekt=1 story.tekst-maerke=1 story.titel-maerke=1 '
    || 'suggestion.subjekt=1 text_mention.maal=1 assertion.objekt=1 assertion.target=1 conclusion.target=1';
  -- Sortér forventet liste på samme måde som k2_hv_set (COLLATE "C").
  SELECT string_agg(x, ' ' ORDER BY x COLLATE "C") INTO v_forventet FROM unnest(string_to_array(v_forventet, ' ')) x;
  IF pg_temp.k2_hv_set(v_pl) IS DISTINCT FROM v_forventet THEN
    RAISE EXCEPTION E'FEJL: henvisninger til sted %\n  fik:     %\n  ventede: %', v_pl, pg_temp.k2_hv_set(v_pl), v_forventet;
  END IF;
  -- Samme række af hver art med typen 'Place': tælles på samme måde (store/små bogstaver er ligegyldige).
  IF pg_temp.k2_hv_set(v_stor) IS DISTINCT FROM v_forventet THEN
    RAISE EXCEPTION E'FEJL: henvisninger med typen Place til sted %\n  fik:     %\n  ventede: %', v_stor, pg_temp.k2_hv_set(v_stor), v_forventet;
  END IF;
  -- Kobling til parlisten: hvert par i place_henvisning_par() skal give sin egen kilde med antal >= 1 (et par, der står på
  -- listen men ikke tælles, gør testen rød). Kildenavnet er tabel.<makker uden _type>.
  FOR v_par IN SELECT * FROM private.place_henvisning_par() LOOP
    v_kilde := v_par.tabel || '.' || regexp_replace(v_par.type_kol, '_type$', '');
    IF NOT EXISTS (SELECT 1 FROM private.place_henvisninger(v_pl) h WHERE h.kilde = v_kilde AND h.antal >= 1)
       OR NOT EXISTS (SELECT 1 FROM private.place_henvisninger(v_stor) h WHERE h.kilde = v_kilde AND h.antal >= 1) THEN
      RAISE EXCEPTION 'FEJL: parret %(%,%) står i place_henvisning_par() men tælles ikke som kilde %',
        v_par.tabel, v_par.type_kol, v_par.id_kol, v_kilde;
    END IF;
  END LOOP;

  -- Et mærke, der IKKE er klikbart (uafsluttet hoved), og et mærke for et andet sted tælles ikke.
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('[[place:%s|aldrig lukket', v_pl));
  INSERT INTO public.story(subjekt_type, subjekt_id, tekst)
    VALUES ('estate', v_ekstra, format('Her står [[place:%s|Et andet sted]].', v_rent));
  IF pg_temp.k2_hv_set(v_pl) IS DISTINCT FROM v_forventet THEN
    RAISE EXCEPTION 'FEJL: et uafsluttet mærke ændrede optællingen: %', pg_temp.k2_hv_set(v_pl);
  END IF;
  -- Det urørte sted fik kun mærket, der pegede på det.
  IF pg_temp.k2_hv_set(v_rent) IS DISTINCT FROM 'story.tekst-maerke=1' THEN
    RAISE EXCEPTION 'FEJL: det andet sted fik %, ventede kun story.tekst-maerke=1', pg_temp.k2_hv_set(v_rent);
  END IF;
  -- Barnet er selv et sted uden henvisninger.
  SELECT id INTO v_barn FROM public.place WHERE parent_id = v_pl;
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
