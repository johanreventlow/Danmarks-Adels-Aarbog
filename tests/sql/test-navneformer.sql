-- Navneformer: skriveren, det viste navn, fortrydelse og søgeordene. Opdigtede data, alt rulles tilbage. Kræver en frisk eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-navneformer.sql        (fra repo-roden)
\set ON_ERROR_STOP on
\set eksempler `cat tests/fixtures/navneformer-eksempler.json`
BEGIN;
-- 1) Reglen. TypeScript-udgaven prøves på de samme eksempler.
SELECT set_config('nf.eksempler', :'eksempler', true) IS NOT NULL AS laest \gset
DO $regel$
DECLARE r record; v_n int := 0;
BEGIN
  FOR r IN SELECT * FROM jsonb_to_recordset(current_setting('nf.eksempler')::jsonb) x(navn text, former text[], staar_der boolean, hvad text) LOOP
    v_n := v_n + 1;
    IF private.slaegtsnavn_i_navn(r.navn, r.former) IS DISTINCT FROM r.staar_der THEN RAISE EXCEPTION 'NAVNEFORMER: reglen svarer forkert på »%«', r.hvad; END IF;
  END LOOP;
  IF v_n < 19 THEN RAISE EXCEPTION 'NAVNEFORMER: kun % eksempler læst', v_n; END IF;
END $regel$;

INSERT INTO auth.users(id, email) VALUES ('73000000-0000-0000-0000-000000000001', 'navneform@proeve.invalid');
INSERT INTO profiles(id, rolle, email) VALUES ('73000000-0000-0000-0000-000000000001', 'redaktion', 'navneform@proeve.invalid') ON CONFLICT (id) DO UPDATE SET rolle = 'redaktion';
INSERT INTO source(id, slags, titel) VALUES (-73001, 'bog', 'Prøvebogen'), (-73002, 'bog', 'Den anden prøvebog');
-- Roden -73101 »Prøvefleth« · grenen -73102 uden eget navn · grenen -73103 »Grenholt« · en anden slægt -73104.
INSERT INTO lineage(id, source_id, kode, navn, slaegtsnavn, parent_lineage_id) VALUES (-73101, -73001, 'P', 'Prøveslægten', 'Prøvefleth', NULL),
  (-73102, -73001, 'P1', 'Første gren', NULL, -73101), (-73103, -73001, 'P2', 'Anden gren', 'Grenholt', -73101), (-73104, -73001, 'X', 'Den anden slægt', 'Andersholt', NULL),
  (-73105, -73002, 'P', 'Prøveslægten i den anden bog', 'Prøvefleth', -73101);
INSERT INTO person(id, levende, privat, staged) SELECT -g, false, false, false FROM generate_series(73201, 73210) g;
-- 1-3 i roden, 4 i grenen uden navn (kun linjekode), 5 i grenen med eget navn, 6 i to slægter, 7 i roden i begge bøger, 8 uden slægt.
INSERT INTO person_lineage_membership(person_id, lineage_id, role) VALUES (-73201, -73101, 'member'), (-73202, -73101, 'member'), (-73203, -73101, 'member'),
  (-73205, -73103, 'member'), (-73206, -73101, 'member'), (-73206, -73104, 'member'), (-73207, -73101, 'member'), (-73207, -73105, 'member'), (-73209, -73101, 'member'), (-73210, -73101, 'member');
INSERT INTO person_external_id(person_id, source_id, linje, nr) VALUES (-73204, -73001, 'P1', '1');
CREATE FUNCTION pg_temp.navngiv(p_id bigint, p_type text, p_navn text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_f bigint; v_a bigint;
BEGIN
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype) VALUES ('person', p_id, p_type) RETURNING id INTO v_f;
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst) VALUES ('fact', v_f, p_navn) RETURNING id INTO v_a;
  INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', v_f, v_a, 'afklaret');
END $$;
SELECT pg_temp.navngiv(id, 'navn', navn) FROM (VALUES (-73201, 'Ole'), (-73202, 'Per von Prøveflet'), (-73203, 'Ib [Prøvefleth] til Prøvegaard'), (-73204, 'Bo Prøveflet'),
  (-73205, 'Jens Prøveflet'), (-73206, 'Kaj Prøveflet'), (-73207, 'Lars Prøveflet'), (-73208, 'Mads Prøveflet'), (-73209, 'Nis Prøvefleth'), (-73210, 'Oda Prøveflet Hansen')) t(id, navn) \g /dev/null
SELECT pg_temp.navngiv(-73202, 'fødenavn', 'Fødeholt') \g /dev/null

CREATE FUNCTION pg_temp.navne() RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(coalesce(visning_fuldt_navn, '-'), ' | ' ORDER BY id DESC) FROM person WHERE id BETWEEN -73210 AND -73201 $$;
CREATE FUNCTION pg_temp.lig(p_er text, p_skal text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF p_er IS DISTINCT FROM p_skal THEN RAISE EXCEPTION E'NAVNEFORMER %:\n  er:   %\n  skal: %', p_hvad, p_er, p_skal; END IF; END $$;
CREATE FUNCTION pg_temp.fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN EXECUTE p_sql; RETURN 'ingen fejl'; EXCEPTION WHEN others THEN RETURN split_part(SQLERRM, ':', 1); END $$;
-- Søgeordene som én mængde pr. person: hvad loggen og bogens tekst gennemsøges for.
CREATE FUNCTION pg_temp.ordene() RETURNS TABLE(person_id bigint, ord text) LANGUAGE sql AS $$
  SELECT p.id, 'log ' || x FROM person p, private.navn_i_log_navne(p.id) n, unnest(n.fulde || n.korte) x WHERE p.id BETWEEN -73210 AND -73201
  UNION SELECT p.id, 'bog ' || x FROM person p, jsonb_each(private.bogtekst_soegenavne(p.id, '{}')) e, jsonb_array_elements_text(e.value) x WHERE p.id BETWEEN -73210 AND -73201 $$;

CREATE FUNCTION pg_temp.nyt_saet() RETURNS void LANGUAGE sql AS $$ SELECT set_config('app.change_set_id', '', true) $$;
-- Ét kald i sit eget ændringssæt: navnene bagefter, og navnene, når det er fortrudt.
CREATE FUNCTION pg_temp.trin(p_kald text, p_efter text, p_fortrudt text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_cs bigint;
BEGIN
  PERFORM pg_temp.nyt_saet(); EXECUTE 'SELECT ' || p_kald; v_cs := current_setting('app.change_set_id')::bigint;
  PERFORM pg_temp.lig(pg_temp.navne(), p_efter, p_kald);
  PERFORM pg_temp.nyt_saet(); PERFORM red_fortryd_change_set(v_cs);
  PERFORM pg_temp.lig(pg_temp.navne(), p_fortrudt, p_kald || ', fortrudt');
END $$;

DO $navneformer$
DECLARE v_uden text := 'Ole Prøvefleth | Per von Prøveflet Prøvefleth | Ib [Prøvefleth] til Prøvegaard | Bo Prøveflet Prøvefleth | Jens Prøveflet Grenholt | Kaj Prøveflet | Lars Prøveflet Prøvefleth | Mads Prøveflet | Nis Prøvefleth | Oda Prøveflet Hansen Prøvefleth';
  v_med text := 'Ole Prøvefleth | Per von Prøveflet | Ib [Prøvefleth] til Prøvegaard | Bo Prøveflet | Jens Prøveflet Grenholt | Kaj Prøveflet | Lars Prøveflet | Mads Prøveflet | Nis Prøvefleth | Oda Prøveflet Hansen Prøvefleth';
  v_f bigint; v_a bigint; v_a2 bigint; v_j jsonb; r record;
BEGIN
  PERFORM pg_temp.lig(pg_temp.navne(), v_uden, 'uden skrivemåder');
  CREATE TEMP TABLE ord_foer AS SELECT * FROM pg_temp.ordene();

  -- 2) Afvisninger. Ingen af dem skriver noget.
  PERFORM pg_temp.lig(pg_temp.fejl($q$SELECT red_tilfoej_navneform(-73101, 'Prøveflet', -73001)$q$), 'Kun redaktion', 'uden rolle');
  PERFORM set_config('request.jwt.claim.sub', '73000000-0000-0000-0000-000000000001', true);
  FOR r IN SELECT * FROM (VALUES (-73101, 'Prøveflet', NULL::bigint, 'NAVNEFORM_KILDE_MANGLER'), (-73101, 'Prøveflet', -73999, 'KILDE_UKENDT'), (-73102, 'Prøveflet', -73001, 'NAVNEFORM_LINJE'),
      (-73999, 'Prøveflet', -73001, 'NAVNEFORM_LINJE'), (-73101, NULL, -73001, 'NAVNEFORM_UGYLDIG'), (-73101, '  ', -73001, 'NAVNEFORM_UGYLDIG'), (-73101, 'von Prøveflet', -73001, 'NAVNEFORM_UGYLDIG'),
      (-73101, 'De', -73001, 'NAVNEFORM_UGYLDIG'), (-73101, '[Prøveflet]', -73001, 'NAVNEFORM_UGYLDIG'), (-73101, '1939', -73001, 'NAVNEFORM_UGYLDIG'), (-73101, ' prøvefleth ', -73001, 'NAVNEFORM_EGET_NAVN')) t(linje, form, kilde, ventet) LOOP
    PERFORM pg_temp.lig(pg_temp.fejl(format('SELECT red_tilfoej_navneform(%s, %L, %L)', r.linje, r.form, r.kilde)), r.ventet, format('afvisning af »%s«', r.form));
  END LOOP;
  PERFORM pg_temp.lig((SELECT count(*)::text FROM fact WHERE faktatype = 'navneform' AND subjekt_id < -73000), '0', 'afviste kald skrev');

  -- 3) En ny skrivemåde på roden: grenen uden navn arver den, grenen med eget navn, personen i to slægter og personen uden slægt er urørte.
  PERFORM pg_temp.trin($q$red_tilfoej_navneform(-73101, 'Prøveflet', -73001)$q$, v_med, v_uden);
  PERFORM pg_temp.nyt_saet();
  v_j := red_tilfoej_navneform(-73101, ' Prøveflet ', -73001);
  v_f := (v_j->>'fact_id')::bigint; v_a := (v_j->>'assertion_id')::bigint;
  PERFORM pg_temp.lig(pg_temp.navne(), v_med, 'ny skrivemåde');
  PERFORM pg_temp.lig((SELECT vaerdi_tekst FROM assertion WHERE id = v_a), 'Prøveflet', 'formen er trimmet');
  PERFORM pg_temp.lig((SELECT visning_navn FROM person WHERE id = -73202), 'Per von Prøveflet', 'bogens navn');

  -- 4) Søgeordene: intet går tabt for nogen, og skrivemåden er kommet til.
  IF EXISTS (SELECT * FROM ord_foer EXCEPT SELECT * FROM pg_temp.ordene()) THEN
    RAISE EXCEPTION 'NAVNEFORMER: søgeord gik tabt: %', (SELECT string_agg(o::text, ', ') FROM (SELECT * FROM ord_foer EXCEPT SELECT * FROM pg_temp.ordene()) o); END IF;
  PERFORM pg_temp.lig((SELECT count(*)::text FROM pg_temp.ordene() o WHERE o.person_id = -73201 AND o.ord IN ('log Ole Prøveflet', 'log Ole Prøvefleth')), '2', 'Ole søges på begge navne');

  -- 5) De almindelige skrivere er lukkede for typen.
  FOR r IN SELECT * FROM (VALUES ($q$red_opret_fakta('lineage', -73101, 'navneform', 'x')$q$), ($q$red_upsert_fakta('lineage', -73101, 'navneform', 'x')$q$),
      (format($q$red_tilfoej_oplysning(%s, 'x')$q$, v_f)), (format($q$red_edit_oplysning(%s, 'x')$q$, v_a))) t(kald) LOOP
    PERFORM pg_temp.lig(pg_temp.fejl('SELECT ' || r.kald), 'NAVNEFORM_EGEN_SKRIVER', r.kald);
  END LOOP;

  -- 6) Samme form fra en bog mere: samme faktum, den valgte påstand skiftes ikke.
  PERFORM pg_temp.nyt_saet();
  v_j := red_tilfoej_navneform(-73101, 'PRØVEFLET', -73002); v_a2 := (v_j->>'assertion_id')::bigint;
  PERFORM pg_temp.lig(v_j->>'fact_id', v_f::text, 'ekstra kilde på samme faktum');
  PERFORM pg_temp.lig((SELECT valgt_assertion_id::text FROM conclusion WHERE target_type = 'fact' AND target_id = v_f), v_a::text, 'den valgte påstand');

  -- 7) Udtaget, gældende igen, valgt om, slettet og hver især fortrudt.
  PERFORM pg_temp.trin(format('red_tilbagetraek_fakta(%s)', v_f), v_uden, v_med);
  PERFORM pg_temp.nyt_saet(); PERFORM red_tilbagetraek_fakta(v_f);
  PERFORM pg_temp.trin($q$red_tilfoej_navneform(-73101, 'Prøveflet', -73002)$q$, v_med, v_uden);
  PERFORM pg_temp.trin(format('red_set_konklusion(%s)', v_a2), v_med, v_uden);
  PERFORM pg_temp.nyt_saet(); PERFORM red_tilfoej_navneform(-73101, 'Prøveflet', -73002);
  -- En kilde slettes: formen står i den anden. Den sidste slettes: formen er væk.
  PERFORM pg_temp.trin(format('red_slet_oplysning(%s)', v_a), v_med, v_med);
  FOR r IN SELECT id FROM assertion WHERE target_type = 'fact' AND target_id = v_f ORDER BY id OFFSET 1 LOOP
    PERFORM pg_temp.nyt_saet(); PERFORM red_slet_oplysning(r.id);
  END LOOP;
  PERFORM pg_temp.trin(format('red_slet_oplysning(%s)', (SELECT id FROM assertion WHERE target_type = 'fact' AND target_id = v_f)), v_uden, v_med);

  -- 8) En skrivemåde på grenen med eget navn rammer kun den gren.
  PERFORM pg_temp.trin($q$red_tilfoej_navneform(-73103, 'Prøveflet', -73001)$q$, replace(v_med, 'Jens Prøveflet Grenholt', 'Jens Prøveflet'), v_med);
  -- 9) Skifter roden navn, følger de med.
  UPDATE lineage SET slaegtsnavn = 'Nyholt' WHERE id IN (-73101, -73105);
  PERFORM pg_temp.lig((SELECT visning_fuldt_navn FROM person WHERE id = -73201), 'Ole Nyholt', 'nyt slægtsnavn');
  PERFORM pg_temp.lig((SELECT visning_fuldt_navn FROM person WHERE id = -73202), 'Per von Prøveflet', 'skrivemåden gælder stadig');
END $navneformer$;
ROLLBACK;
\echo OK test-navneformer
