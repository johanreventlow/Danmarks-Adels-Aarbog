-- Et slægtsnavn på en person, der går til efterkommerne i mandslinjen. Opdigtede data, alt rulles tilbage. Kræver en frisk eller opgraderet base:
--   psql -X -q -v ON_ERROR_STOP=1 -d <base> -f tests/sql/test-slaegtsnavn-mandslinje.sql
\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id, email) VALUES ('75000000-0000-0000-0000-000000000001', 'mandslinje@proeve.invalid');
INSERT INTO profiles(id, rolle, email) VALUES ('75000000-0000-0000-0000-000000000001', 'redaktion', 'mandslinje@proeve.invalid') ON CONFLICT (id) DO UPDATE SET rolle = 'redaktion';
INSERT INTO source(id, slags, titel) VALUES (-75001, 'bog', 'Prøvebogen');
INSERT INTO lineage(id, source_id, kode, navn, slaegtsnavn) VALUES (-75001, -75001, 'P', 'Prøveslægten', 'Prøvefleth'), (-75002, -75001, 'X', 'Den anden slægt', 'Andersholt');
-- Mandslinjen 1 → 2 → 3 → 4. 5 er 2's datter, 6 hendes søn. 7 er 2's yngre søn. 8 er 3's adoptivbarn. 9 er 3's hustru uden for slægten. 10 er 5's mand af den
-- anden slægt. 11 er 1's søn og 12 hans søn; 11 har ukendt køn. 13 er søn af 2, men forbindelsen er omstridt. 14 og 15 er 4's sønner; bogen skriver et navn på dem.
INSERT INTO person(id, levende, privat, staged, koen) SELECT -75100 - nr, false, false, false, koen
  FROM unnest(ARRAY['mand','mand','mand','mand','kvinde','mand','mand','mand','kvinde','mand',NULL,'mand','mand','mand','mand']) WITH ORDINALITY x(koen, nr);
INSERT INTO person_lineage_membership(person_id, lineage_id, role) SELECT -75100 - nr, CASE nr WHEN 10 THEN -75002 ELSE -75001 END, 'member' FROM generate_series(1, 15) nr WHERE nr <> 9;
INSERT INTO family(id, type) SELECT -75200 - nr, 'ægteskab' FROM generate_series(1, 6) nr;
INSERT INTO family_member(family_id, person_id, rolle, konfidens) SELECT -75200 - f, -75100 - p, r, k FROM (VALUES
  (1, 1, 'partner', NULL), (1, 2, 'barn', NULL), (1, 11, 'barn', NULL), (2, 2, 'partner', NULL), (2, 3, 'barn', NULL), (2, 5, 'barn', NULL), (2, 7, 'barn', NULL), (2, 13, 'barn', 'omstridt'),
  (3, 3, 'partner', NULL), (3, 9, 'partner', NULL), (3, 4, 'barn', NULL), (3, 8, 'adopteret_barn', NULL), (4, 5, 'partner', NULL), (4, 10, 'partner', NULL), (4, 6, 'barn', NULL),
  (5, 11, 'partner', NULL), (5, 12, 'barn', NULL), (6, 4, 'partner', NULL), (6, 14, 'barn', NULL), (6, 15, 'barn', NULL)) t(f, p, r, k);
INSERT INTO fact(id, subjekt_type, subjekt_id, faktatype) SELECT -75100 - nr, 'person', -75100 - nr, 'navn' FROM generate_series(1, 15) nr;
INSERT INTO assertion(id, target_type, target_id, vaerdi_tekst) SELECT -75100 - nr, 'fact', -75100 - nr, navn
  FROM unnest(ARRAY['Aa','Bo','Cai','Dan','Eva','Finn','Gert','Hans','Ida Hansen','Jon','Kim','Leif','Mads','Nis Prøvefleth','Ole von Prøvefleth Holm']) WITH ORDINALITY x(navn, nr);
INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status) SELECT 'fact', -75100 - nr, -75100 - nr, 'afklaret' FROM generate_series(1, 15) nr;

-- navne(): »nr=navn« for dem, der hedder andet end uden et registreret navn.
CREATE TEMP TABLE uden AS SELECT id, visning_fuldt_navn AS navn FROM person WHERE id BETWEEN -75115 AND -75101;
CREATE FUNCTION pg_temp.navne() RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(-75100 - p.id || '=' || coalesce(p.visning_fuldt_navn, '-'), ' | ' ORDER BY p.id DESC), 'som før')
    FROM person p LEFT JOIN uden u USING (id) WHERE p.id BETWEEN -75115 AND -75101 AND p.visning_fuldt_navn IS DISTINCT FROM u.navn $$;
CREATE FUNCTION pg_temp.lig(p_er text, p_skal text, p_hvad text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF p_er IS DISTINCT FROM p_skal THEN RAISE EXCEPTION E'MANDSLINJE %:\n  er:   %\n  skal: %', p_hvad, p_er, p_skal; END IF; END $$;
-- Ét kald i sit eget ændringssæt; svarer med sættets id. Bagefter følger alle gemte navne reglen.
CREATE FUNCTION pg_temp.gem(p_kald text, p_skal text) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.change_set_id', '', true); EXECUTE 'SELECT ' || p_kald;
  PERFORM pg_temp.lig(pg_temp.navne(), p_skal, p_kald);
  RETURN nullif(current_setting('app.change_set_id'), '')::bigint;
END $$;
-- Det samme, og fortrudt igen.
CREATE FUNCTION pg_temp.trin(p_kald text, p_skal text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_foer text := pg_temp.navne(); v_cs bigint := pg_temp.gem(p_kald, p_skal);
BEGIN
  PERFORM pg_temp.gem(format('red_fortryd_change_set(%s)', v_cs), v_foer);
END $$;

-- Det, loggen og bogens tekst gennemsøges for, når 3 slettes.
CREATE FUNCTION pg_temp.ordene() RETURNS TABLE(ord text) LANGUAGE sql AS $$
  SELECT 'log ' || x FROM private.navn_i_log_navne(-75103) n, unnest(n.fulde || n.korte) x
  UNION SELECT 'bog ' || lower(x) FROM jsonb_each(private.bogtekst_soegenavne(-75103, '{}')) e, jsonb_array_elements_text(e.value) x $$;

DO $mandslinje$
DECLARE v_arv text := '2=Bo Prøvefleth-Holm | 3=Cai Prøvefleth-Holm | 4=Dan Prøvefleth-Holm | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm';
  v_opret text := $q$red_opret_fakta('person', %s, %L, %L, p_source_id => -75001)$q$; v_f bigint; v_f3 bigint; v_a bigint; v_n bigint; r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '75000000-0000-0000-0000-000000000001', true);
  PERFORM pg_temp.lig((SELECT string_agg(navn, ' | ' ORDER BY id DESC) FROM uden),
    'Aa Prøvefleth | Bo Prøvefleth | Cai Prøvefleth | Dan Prøvefleth | Eva Prøvefleth | Finn Prøvefleth | Gert Prøvefleth | Hans Prøvefleth | Ida Hansen | Jon Andersholt | Kim Prøvefleth | Leif Prøvefleth | Mads Prøvefleth | Nis Prøvefleth | Ole von Prøvefleth Holm Prøvefleth', 'uden navne');

  -- 1) Sønner og døtre får navnet i alle led; datterens søn, adoptivbarnet, hustruen og den omstridte søn gør ikke. Skriver bogen et navn fra slægten, står det:
  --    »Nis Prøvefleth« er linjens eget, »Ole von Prøvefleth Holm« er det nye med mellemrum.
  PERFORM pg_temp.trin(format(v_opret, -75102, 'slægtsnavn', 'Prøvefleth-Holm'), v_arv || ' | 15=Ole von Prøvefleth Holm');
  v_arv := v_arv || ' | 15=Ole von Prøvefleth Holm';
  -- 2) Kun personen.
  PERFORM pg_temp.trin(format(v_opret, -75102, 'slægtsnavn_personligt', 'Prøvefleth-Holm'), '2=Bo Prøvefleth-Holm');
  -- 3) Et tomt navn, et med parenteser og et uden for slægten tæller ikke.
  FOR r IN SELECT * FROM (VALUES (-75102, NULL), (-75102, '  '), (-75102, '(Holm)'), (-75102, '1808'), (-75109, 'Prøvefleth-Holm')) t(id, navn) LOOP
    PERFORM pg_temp.trin(format(v_opret, r.id, 'slægtsnavn', r.navn), 'som før');
  END LOOP;
  -- 4) Forfaderens navn når gennem en søn med ukendt køn, når han er den eneste partner.
  PERFORM pg_temp.trin(format(v_opret, -75111, 'slægtsnavn', 'Prøvefleth-Kvist'), '11=Kim Prøvefleth-Kvist | 12=Leif Prøvefleth-Kvist');

  -- 5) Far og ældste søn: faren har det for sig selv, sønnen giver det videre, og de yngre beholder det ældre navn.
  PERFORM pg_temp.gem(format(v_opret, -75102, 'slægtsnavn', 'Prøvefleth-Holm'), v_arv);
  SELECT id INTO v_f FROM fact WHERE subjekt_id = -75102 AND faktatype = 'slægtsnavn';
  PERFORM pg_temp.gem(format(v_opret, -75103, 'slægtsnavn', 'Prøvefleth-Holm-Lund'), replace(replace(v_arv, 'Cai Prøvefleth-Holm', 'Cai Prøvefleth-Holm-Lund'), 'Dan Prøvefleth-Holm', 'Dan Prøvefleth-Holm-Lund'));
  SELECT id INTO v_f3 FROM fact WHERE subjekt_id = -75103 AND faktatype = 'slægtsnavn';
  PERFORM pg_temp.trin(format(v_opret, -75102, 'slægtsnavn_personligt', 'Prøvefleth-Holm-Lund'),
    '2=Bo Prøvefleth-Holm-Lund | 3=Cai Prøvefleth-Holm-Lund | 4=Dan Prøvefleth-Holm-Lund | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm | 15=Ole von Prøvefleth Holm');
  PERFORM pg_temp.gem(format('red_tilbagetraek_fakta(%s)', v_f3), v_arv);

  -- 6) Rettet, udtaget og slettet.
  SELECT valgt_assertion_id INTO v_a FROM conclusion WHERE target_type = 'fact' AND target_id = v_f;
  PERFORM pg_temp.trin(format($q$red_edit_oplysning(%s, 'Prøvefleth-Bjerg')$q$, v_a), replace(replace(v_arv, 'Holm', 'Bjerg'), ' | 15=Ole von Prøvefleth Bjerg', ' | 15=Ole von Prøvefleth Holm Prøvefleth-Bjerg'));
  PERFORM pg_temp.trin(format('red_tilbagetraek_fakta(%s)', v_f), 'som før');
  PERFORM pg_temp.trin(format('red_slet_oplysning(%s)', v_a), 'som før');

  -- 7) Slægtskabet ændres: et barn flyttes, en far fjernes, faren skifter køn, forbindelsen bliver omstridt, og en mand mere kommer til.
  PERFORM pg_temp.trin('red_flyt_barn(-75202, -75201, -75103)', '2=Bo Prøvefleth-Holm | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm');
  PERFORM pg_temp.trin($q$red_slet_familie_link(-75202, -75102, 'partner')$q$, '2=Bo Prøvefleth-Holm');
  PERFORM pg_temp.trin($q$red_set_koen(-75102, 'kvinde')$q$, '2=Bo Prøvefleth-Holm');
  -- Hele familien slettes i én sætning.
  CREATE TEMP TABLE fam AS SELECT * FROM family_member WHERE family_id = -75203;
  DELETE FROM family_member WHERE family_id = -75203;
  PERFORM pg_temp.lig(pg_temp.navne(), '2=Bo Prøvefleth-Holm | 3=Cai Prøvefleth-Holm | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm', 'familien slettet');
  INSERT INTO family_member SELECT * FROM fam;
  PERFORM pg_temp.lig(pg_temp.navne(), v_arv, 'familien tilbage');
  -- Navnet står to led over det barn, der kommer til.
  CREATE TEMP TABLE barn AS SELECT * FROM family_member WHERE person_id = -75104 AND rolle = 'barn';
  DELETE FROM family_member WHERE person_id = -75104 AND rolle = 'barn';
  PERFORM pg_temp.lig(pg_temp.navne(), '2=Bo Prøvefleth-Holm | 3=Cai Prøvefleth-Holm | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm', 'barnebarnet taget ud');
  INSERT INTO family_member SELECT * FROM barn;
  PERFORM pg_temp.lig(pg_temp.navne(), v_arv, 'barnebarnet tilbage');
  UPDATE family_member SET konfidens = 'omstridt' WHERE family_id = -75202 AND person_id = -75103;
  PERFORM pg_temp.lig(pg_temp.navne(), '2=Bo Prøvefleth-Holm | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm', 'omstridt søn');
  UPDATE family_member SET konfidens = NULL WHERE family_id = -75202 AND person_id = -75103;
  UPDATE person SET koen = 'mand' WHERE id = -75109;
  PERFORM pg_temp.lig(pg_temp.navne(), '2=Bo Prøvefleth-Holm | 3=Cai Prøvefleth-Holm | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm', 'to mænd i familien');
  UPDATE person SET koen = NULL WHERE id IN (-75109, -75103);
  PERFORM pg_temp.lig(pg_temp.navne(), v_arv, 'begge køn ukendt: den i slægten er faren');
  UPDATE person SET koen = 'mand' WHERE id = -75103;
  -- Faren skifter slægt: navnet går ikke over i den anden slægt.
  UPDATE person_lineage_membership SET lineage_id = -75002 WHERE person_id = -75103;
  PERFORM pg_temp.lig(pg_temp.navne(), '2=Bo Prøvefleth-Holm | 3=Cai Andersholt | 5=Eva Prøvefleth-Holm | 7=Gert Prøvefleth-Holm', 'far i en anden slægt');
  UPDATE person_lineage_membership SET lineage_id = -75001 WHERE person_id = -75103;
  PERFORM pg_temp.lig(pg_temp.navne(), v_arv, 'far tilbage i slægten');
  -- En ring i forældrene standser: 1 bliver barn af 4.
  INSERT INTO family_member(family_id, person_id, rolle) VALUES (-75206, -75101, 'barn');
  PERFORM pg_temp.lig(pg_temp.navne(), '1=Aa Prøvefleth-Holm | ' || replace(v_arv, ' | 15=', ' | 11=Kim Prøvefleth-Holm | 12=Leif Prøvefleth-Holm | 15='), 'ring');
  DELETE FROM family_member WHERE family_id = -75206 AND person_id = -75101;
  PERFORM pg_temp.lig(pg_temp.navne(), v_arv, 'uden ring');

  -- 8) Søgeordene ved sletning: barnet søges stadig på navnet, når faren og oplysningen er væk.
  CREATE TEMP TABLE ord_foer AS SELECT * FROM pg_temp.ordene();
  v_n := pg_temp.gem('red_slet_person(-75102)', 'som før');
  IF NOT EXISTS (SELECT 1 FROM ord_foer WHERE ord = 'log Cai Prøvefleth-Holm') OR NOT EXISTS (SELECT 1 FROM ord_foer WHERE ord LIKE 'bog %holm%')
     OR EXISTS (SELECT * FROM ord_foer EXCEPT SELECT * FROM pg_temp.ordene()) THEN
    RAISE EXCEPTION 'MANDSLINJE: søgeord mangler eller gik tabt: %', (SELECT string_agg(ord, ', ') FROM (SELECT * FROM ord_foer EXCEPT SELECT * FROM pg_temp.ordene()) x); END IF;
  PERFORM pg_temp.gem(format('red_fortryd_change_set(%s)', v_n), v_arv);
END $mandslinje$;
ROLLBACK;
\echo OK test-slaegtsnavn-mandslinje
