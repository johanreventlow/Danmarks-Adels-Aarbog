-- Forældre, der ikke var gift: redaktøren retter forholdets art på en familie, der findes, og gæsten får familien nævnt i begge læsekald.
-- Opdigtede data, alt rulles tilbage. Kræver en frisk eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-ugift-union.sql
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
INSERT INTO auth.users(id, email) VALUES ('72000000-0000-0000-0000-000000000001', 'ugift@proeve.invalid');
INSERT INTO profiles(id, rolle, email) VALUES ('72000000-0000-0000-0000-000000000001', 'redaktion', 'ugift@proeve.invalid')
  ON CONFLICT (id) DO UPDATE SET rolle = 'redaktion';
INSERT INTO person(id, levende, privat, staged) VALUES (-72011, false, false, false), (-72012, false, false, false), (-72013, false, false, false);
INSERT INTO family(id, type) VALUES (-72001, 'union');
INSERT INTO family_member(family_id, person_id, rolle) VALUES (-72001, -72011, 'partner'), (-72001, -72012, 'partner'), (-72001, -72013, 'barn');

DO $ugift$
DECLARE v_fejl text; v_sag record; v_ses boolean; v_kreds jsonb;
BEGIN
  -- Uden redaktionsrolle, med en ukendt art og på en familie, der ikke findes: afvist, og intet er ændret.
  FOR v_sag IN SELECT * FROM (VALUES
      ('', -72001, 'ugift union', 'Kun redaktion'),
      ('72000000-0000-0000-0000-000000000001', -72001, 'forlovet', 'Ugyldig union-type forlovet'),
      ('72000000-0000-0000-0000-000000000001', -72001, NULL, 'Ugyldig union-type <NULL>'),
      ('72000000-0000-0000-0000-000000000001', -72009, 'ugift union', 'Familie -72009 findes ikke')) AS t(uid, familie, art, ventet) LOOP
    PERFORM set_config('request.jwt.claim.sub', v_sag.uid, true);
    v_fejl := 'ingen fejl';
    BEGIN PERFORM public.red_set_familie_type(v_sag.familie, v_sag.art); EXCEPTION WHEN others THEN v_fejl := SQLERRM; END;
    IF v_fejl IS DISTINCT FROM v_sag.ventet THEN RAISE EXCEPTION 'UGIFT_FEJL: »%«, ventede »%«', v_fejl, v_sag.ventet; END IF;
  END LOOP;
  IF (SELECT type FROM family WHERE id = -72001) <> 'union' THEN RAISE EXCEPTION 'UGIFT_FEJL: en afvist rettelse ændrede familien'; END IF;

  -- Hver art kan sættes, og kun 'ugift union' nævnes for gæsten, i begge kald.
  FOR v_sag IN SELECT * FROM (VALUES ('ugift union', true), ('vielse', false), ('ugift union', true), ('partnerskab', false)) AS t(art, ses) LOOP
    PERFORM set_config('request.jwt.claim.sub', '72000000-0000-0000-0000-000000000001', true);
    PERFORM public.red_set_familie_type(-72001, v_sag.art);
    PERFORM set_config('request.jwt.claim.sub', '', true);
    SET LOCAL ROLE anon;
    v_ses := public.public_slaegt_familier()->'ugifte_familier' @> '[-72001]';
    v_kreds := public.public_person_kreds(-72013)->'ugifte_familier';
    RESET ROLE;
    IF v_ses IS DISTINCT FROM v_sag.ses OR v_kreds IS DISTINCT FROM (CASE WHEN v_sag.ses THEN '[-72001]' ELSE '[]' END)::jsonb THEN
      RAISE EXCEPTION 'UGIFT_FEJL: art % giver slægten % og kredsen %', v_sag.art, v_ses, v_kreds;
    END IF;
  END LOOP;

  SET LOCAL ROLE anon;
  BEGIN PERFORM public.red_set_familie_type(-72001, 'vielse'); v_fejl := 'ingen fejl'; EXCEPTION WHEN insufficient_privilege THEN v_fejl := 'afvist'; END;
  RESET ROLE;
  IF v_fejl <> 'afvist' THEN RAISE EXCEPTION 'UGIFT_FEJL: gæsten kan kalde red_set_familie_type'; END IF;
END
$ugift$;
ROLLBACK;
\echo OK test-ugift-union
