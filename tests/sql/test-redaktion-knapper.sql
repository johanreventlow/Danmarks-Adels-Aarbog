\set ON_ERROR_STOP on

-- Fjern et forhold, redaktionen selv har oprettet, og opret et våben (#552, #555, blok redaktion-knapper).
-- Kør fra repo-roden på en frisk base efter schema.sql og db-rls.sql (CI: også efter db-migrations.sql). Alt rulles tilbage.
-- Eksempeldata er opdigtede.

BEGIN;

\ir fixtures/kalder-matrix.sql
SELECT pg_temp.km_kaldere();

CREATE FUNCTION pg_temp.rk_kald(p_sql text, p_kalder text DEFAULT 'redaktion') RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('request.jwt.claim.sub', CASE p_kalder WHEN 'redaktion' THEN '11000000-0000-0000-0000-00000000ca03'
    WHEN 'medlem' THEN '11000000-0000-0000-0000-00000000ca02' ELSE '' END, true);
  EXECUTE format('SET LOCAL ROLE %I', CASE WHEN p_kalder = 'gaest' THEN 'anon' ELSE 'authenticated' END);
  EXECUTE 'SELECT (' || p_sql || ')::text' INTO v;
  RESET ROLE;
  PERFORM set_config('rk.cs', coalesce(current_setting('app.change_set_id', true), ''), true);
  PERFORM set_config('app.change_set_id', '', true);
  RETURN v;
END
$f$;
CREATE FUNCTION pg_temp.rk_afvist(p_navn text, p_sql text, p_kode text, p_detalje text DEFAULT NULL, p_kalder text DEFAULT 'redaktion')
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_msg text; v_det text;
BEGIN
  BEGIN
    PERFORM pg_temp.rk_kald(p_sql, p_kalder);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT, v_det = PG_EXCEPTION_DETAIL;
  END;
  RESET ROLE;
  IF v_msg IS NULL THEN RAISE EXCEPTION 'FEJL: % blev ikke afvist', p_navn; END IF;
  IF strpos(v_msg, p_kode) <> 1 OR (p_detalje IS NOT NULL AND v_det IS DISTINCT FROM p_detalje) THEN
    RAISE EXCEPTION 'FEJL: % gav »%« (%), ventede % (%)', p_navn, v_msg, v_det, p_kode, p_detalje;
  END IF;
END
$f$;
CREATE FUNCTION pg_temp.rk_sandt(p_navn text, p boolean) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN IF p IS NOT TRUE THEN RAISE EXCEPTION 'FEJL: %', p_navn; END IF; END
$f$;

INSERT INTO public.person(id, levende) SELECT -g, false FROM generate_series(56001, 56006) g;
INSERT INTO public.source(id, titel) VALUES (-56001, 'Eksempelkilde');
SELECT set_config('request.jwt.claim.sub', '11000000-0000-0000-0000-00000000ca03', true) IS NOT NULL AS sub;

DO $familie$
DECLARE v_f bigint; v_bog bigint; v_cs bigint; v_foer jsonb; v_slet text; r record;
BEGIN
  v_f := pg_temp.rk_kald($q$public.red_opret_union(-56001, -56002, 'vielse')$q$)::bigint;
  v_slet := format('public.red_slet_familie(%s)', v_f);

  -- Rettigheder og ukendt forhold.
  PERFORM pg_temp.rk_afvist('medlem', v_slet, 'Kun redaktion', NULL, 'medlem');
  PERFORM pg_temp.rk_afvist('gæst', v_slet, 'permission denied', NULL, 'gaest');
  PERFORM pg_temp.rk_afvist('ukendt', 'public.red_slet_familie(-999999)', 'FAMILIE_UKENDT');

  -- Bogens forhold kan ikke fjernes, heller ikke når det er tomt.
  INSERT INTO public.family(type) VALUES ('vielse') RETURNING id INTO v_bog;
  PERFORM pg_temp.rk_afvist('bogens', format('public.red_slet_familie(%s)', v_bog), 'FAMILIE_IKKE_REDAKTIONENS');
  PERFORM pg_temp.rk_kald(format($q$public.red_set_familie_type(%s, 'ugift union')$q$, v_bog));
  PERFORM pg_temp.rk_afvist('bogens, rettet af redaktionen', format('public.red_slet_familie(%s)', v_bog), 'FAMILIE_IKKE_REDAKTIONENS');

  -- Et barn af hver slags spærrer.
  FOR r IN SELECT unnest(ARRAY['barn','adopteret_barn','plejebarn','stedbarn']) AS rolle LOOP
    INSERT INTO public.family_member(family_id, person_id, rolle) VALUES (v_f, -56003, r.rolle);
    PERFORM pg_temp.rk_afvist(r.rolle, v_slet, 'FAMILIE_HAR_BOERN');
    DELETE FROM public.family_member WHERE family_id = v_f AND person_id = -56003;
  END LOOP;

  -- Alt, der kan pege på en familie, spærrer. Hver henvisning rulles tilbage igen.
  FOR r IN SELECT * FROM (VALUES
    ('fact.subjekt=1', $q$INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype) VALUES ('family', %s, 'eksempel')$q$),
    ('relation.subjekt=1', $q$INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('family', %s, 'person', -56004, 'eksempel')$q$),
    ('note.target=1', $q$INSERT INTO public.note(target_type, target_id, indhold) VALUES ('family', %s, 'Eksempel')$q$),
    ('story.maerke=1', $q$INSERT INTO public.story(titel, tekst, subjekt_type, subjekt_id) VALUES ('Eksempel', 'Se [[family:%s|forholdet]]', 'person', -56004)$q$),
    ('feed_pin.kort=1', $q$INSERT INTO public.feed_pin(kort_noegle, handling) VALUES ('forbundet:%s', 'pin')$q$),
    ('assertion.objekt=1', $q$INSERT INTO public.fact(id, subjekt_type, subjekt_id, faktatype) VALUES (-56010, 'person', -56004, 'forældrefamilie');
       INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst, objekt_type, objekt_id, uforanderlig) VALUES ('fact', -56010, 'barn', 'family', %s, true)$q$)
  ) v(henv, sql) LOOP
    BEGIN
      EXECUTE format(r.sql, v_f);
      PERFORM pg_temp.rk_afvist(r.henv, v_slet, 'FAMILIE_HAR_HENVISNINGER', r.henv);
      RAISE EXCEPTION 'rul tilbage';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM <> 'rul tilbage' THEN RAISE; END IF;
    END;
  END LOOP;

  -- Listen i funktionen dækker hvert polymorft par, databasen kender.
  FOR r IN SELECT p.tabel, p.type_kol, p.id_kol FROM private.place_henvisning_par() p LOOP
    PERFORM pg_temp.rk_sandt(format('%s.%s mangler i red_slet_familie', r.tabel, r.type_kol),
      strpos(pg_get_functiondef('public.red_slet_familie(bigint)'::regprocedure),
        format('FROM public.%s WHERE lower(%s) = ''family'' AND %s = p_family_id', r.tabel, r.type_kol, r.id_kol)) > 0);
  END LOOP;

  -- Med to partnere og ingen henvisninger fjernes det, og fortrydelsen giver præcis det samme igen.
  SELECT jsonb_agg(to_jsonb(m) ORDER BY m.person_id) INTO v_foer FROM public.family_member m WHERE m.family_id = v_f;
  PERFORM pg_temp.rk_kald(v_slet);
  v_cs := current_setting('rk.cs')::bigint;
  PERFORM pg_temp.rk_sandt('forholdet er væk', NOT EXISTS (SELECT 1 FROM public.family WHERE id = v_f) AND NOT EXISTS (SELECT 1 FROM public.family_member WHERE family_id = v_f));
  PERFORM pg_temp.rk_sandt('personerne er der', (SELECT count(*) = 2 FROM public.person WHERE id IN (-56001, -56002)));
  PERFORM pg_temp.rk_afvist('to gange', v_slet, 'FAMILIE_UKENDT');
  PERFORM pg_temp.rk_afvist('ny henvisning bagefter', format($q$public.red_tilfoej_partner(%s, -56004)$q$, v_f), '');
  PERFORM pg_temp.rk_kald(format('public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.rk_sandt('fortrudt', (SELECT type = 'vielse' FROM public.family WHERE id = v_f)
    AND (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.person_id) FROM public.family_member m WHERE m.family_id = v_f) = v_foer);

  -- Det, Johan mødte: den ene partner er taget ud, og forholdet står tomt tilbage.
  PERFORM pg_temp.rk_kald(format($q$public.red_slet_familie_link(%s, -56002, 'partner')$q$, v_f));
  PERFORM pg_temp.rk_kald(v_slet);
  PERFORM pg_temp.rk_sandt('en partner', NOT EXISTS (SELECT 1 FROM public.family WHERE id = v_f));
  v_f := pg_temp.rk_kald('public.red_opret_foraeldrefamilie(-56005)')::bigint;
  PERFORM pg_temp.rk_kald(format('public.red_slet_familie(%s)', v_f));
  PERFORM pg_temp.rk_sandt('forældrefamilie', NOT EXISTS (SELECT 1 FROM public.family WHERE id = v_f));
END
$familie$;

-- En import, hvis fortrydelsesvindue er åbent, har skrevet på forholdet.
DO $laast$
DECLARE v_f bigint; v_imp uuid := gen_random_uuid();
  v_p jsonb := jsonb_build_array(jsonb_build_object('profile_id', 'rk-profil', 'profile_sha256', repeat('d', 64)));
BEGIN
  v_f := pg_temp.rk_kald($q$public.red_opret_union(-56001, -56006, 'vielse')$q$)::bigint;
  SET LOCAL session_replication_role = replica;
  INSERT INTO private.creation_import(id,import_key,source_id,profiles,profiles_sha256,status,principal_id)
    VALUES (v_imp,'rk-' || v_imp,-56001,v_p,private.reimport_canonical_json_sha256(v_p),'skrevet',gen_random_uuid());
  INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen)
    VALUES (v_imp,gen_random_uuid(),1,'family_member',jsonb_build_object('family_id',v_f,'person_id',-56006,'rolle','partner'),'INSERT','slettes',true);
  SET LOCAL session_replication_role = origin;
  PERFORM pg_temp.rk_afvist('7b', format('public.red_slet_familie(%s)', v_f), 'FAMILIE_7B_LAAST');
END
$laast$;

DO $vaaben$
DECLARE v_id bigint; v_cs bigint; v_brug text;
BEGIN
  PERFORM pg_temp.rk_afvist('våben, medlem', $q$public.red_opret_vaaben('Eksempel')$q$, 'Kun redaktion', NULL, 'medlem');
  PERFORM pg_temp.rk_afvist('våben, gæst', $q$public.red_opret_vaaben('Eksempel')$q$, 'permission denied', NULL, 'gaest');
  PERFORM pg_temp.rk_afvist('våben uden tekst', $q$public.red_opret_vaaben('  ')$q$, 'Beskrivelse er påkrævet');
  v_id := pg_temp.rk_kald($q$public.red_opret_vaaben('  En blå stjerne i sølv ', ' ')$q$)::bigint;
  v_cs := current_setting('rk.cs')::bigint;
  PERFORM pg_temp.rk_sandt('våbnet', (SELECT blasonering = 'En blå stjerne i sølv' AND note IS NULL FROM public.coat_of_arms WHERE id = v_id));
  PERFORM pg_temp.rk_sandt('sættet hører til våbnet', (SELECT subjekt_type = 'coat_of_arms' AND subjekt_id = v_id FROM public.change_set WHERE id = v_cs));
  PERFORM pg_temp.rk_kald(format('public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.rk_sandt('våbnet fortrudt', NOT EXISTS (SELECT 1 FROM public.coat_of_arms WHERE id = v_id));
  SET CONSTRAINTS trg_vaaben_slet_i_brug IMMEDIATE; -- intet pegede på det
  -- I brug: fortrydelsen afvises, uanset om det er en relation, en beskrivelse eller et mærke i en tekst; uden brug går den igennem.
  v_id := pg_temp.rk_kald($q$public.red_opret_vaaben('Eksempel')$q$)::bigint;
  v_cs := current_setting('rk.cs')::bigint;
  FOREACH v_brug IN ARRAY ARRAY[
    format($q$INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) VALUES ('slaegt',1,'coat_of_arms',%s,'vaaben')$q$, v_id),
    format($q$INSERT INTO public.note(target_type,target_id,indhold) VALUES ('coat_of_arms',%s,'Eksempel')$q$, v_id),
    format($q$INSERT INTO public.entity_description(subjekt_type,subjekt_id,kind,tekst) VALUES ('coat_of_arms',%s,'overview','Eksempel')$q$, v_id),
    format($q$INSERT INTO public.entity_description(subjekt_type,subjekt_id,kind,tekst) VALUES ('slaegt',1,'overview','Se [[coat_of_arms:%s|våbnet]]')$q$, v_id)] LOOP
    BEGIN
      EXECUTE v_brug;
      PERFORM pg_temp.rk_kald(format('public.red_fortryd_change_set(%s)', v_cs));
      RAISE EXCEPTION 'FEJL: våbnet blev slettet, selv om det er i brug: %', v_brug;
    EXCEPTION WHEN foreign_key_violation THEN
      PERFORM pg_temp.rk_sandt('koden: ' || SQLERRM, SQLERRM LIKE 'VAABEN_I_BRUG: %');
    END;
  END LOOP;
  PERFORM pg_temp.rk_kald(format('public.red_fortryd_change_set(%s)', v_cs));
  PERFORM pg_temp.rk_sandt('våbnet fortrudt igen', NOT EXISTS (SELECT 1 FROM public.coat_of_arms WHERE id = v_id));
END
$vaaben$;

ROLLBACK;
\echo OK test-redaktion-knapper
