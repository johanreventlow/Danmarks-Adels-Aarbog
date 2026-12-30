-- Navneformer: tilbagerulning af blokken. Køres af koer-blok.zsh fortryd-ddl i én transaktion: de ændrede funktioner får deres kroppe fra før blokken,
-- de viste navne genberegnes efter den gamle regel, og de nye funktioner fjernes. Skrivemåder, der er oprettet, og faktatypen bliver stående. Kan køres igen.
--   NF_FORTRYD_IMPORT  en import er åben; vent, til den er afsluttet
--   NF_FORTRYD_KROP    en funktion er ændret efter blokken; tilbagerulningen ville fjerne den nyere ændring
\set ON_ERROR_STOP on
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path TO public;
DO $nf_vagt$
DECLARE v_n int;
BEGIN
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'NF_FORTRYD_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
  -- Hver funktion skal have kroppen fra før blokken eller fra blokken.
  SELECT count(*) INTO v_n FROM (VALUES
      ('public.regen_person_visning(bigint)', '2e28089e83d387a9f3cdf6e77c51959d', '44d0d329d7b2ea559ca6b539854b7600'),
      ('public.trg_regen_from_conclusion()', 'fe689c9ef34b98872d3aa6f067a24f2b', '02af16c616559a4ffaafaa89b1cbc258'),
      ('public.trg_regen_from_assertion()', 'baf3032ace06a70e6bb8b77a61db78b9', 'c69b0e8f828e3b035716f01ad3e4311c'),
      ('public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)', 'f0adffcbb03db9d81c50e02f06b865b5', 'f0f9682c0a849941283529d3658a2506'),
      ('public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text,bigint,text,boolean)', 'f7b4687631c11d4c4bb8564d08d6644c', '46845a11bab67b72824679d99b0f11fd'),
      ('public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)', '40d48c9bc62e21f45e1d62d0f6546dbf', '18c47b802cf2896c0d14506f88a46396'),
      ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)', 'b288d5946b1a0c1142f3d4302dc28907', 'c1524cce6b457df8f0bcd5b09a0059a2'),
      ('private.historik_linjer_for(bigint[],text,bigint)', 'cd2880b6068f408c771e648326332b4d', '72109123332437457b722211b607e29d'),
      ('private.historik_handling_regel()', '7d2292e20bc49399e558f4380ed32c4c', 'acc6d65cdec57dff8683c0cb6ea9a40b'),
      ('private.navn_i_log_navne(bigint)', 'b4b7d2a56c5e429f9bfcf67f33430836', 'de4e01d6eadf0674a6199c51009335a4'),
      ('private.bogtekst_soegenavne(bigint,uuid[])', '4be479b016a3e7730fa4e6ed7c4d68f0', '972010a597a677c349d961b45ba1f888')) v(sig, foer, blok)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(v.sig) WHERE md5(p.prosrc) IS DISTINCT FROM v.foer AND md5(p.prosrc) IS DISTINCT FROM v.blok;
  IF v_n > 0 THEN RAISE EXCEPTION 'NF_FORTRYD_KROP: % funktioner er ændret efter blokken', v_n USING ERRCODE = '55000'; END IF;
END $nf_vagt$;

CREATE OR REPLACE FUNCTION regen_person_visning(pid BIGINT)
RETURNS void LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_n_distinct INT; v_slaegtsnavn TEXT;
BEGIN
  -- Review 37 D1: linjerne kommer fra både linjekoden (person_external_id.linje) og linjemedlemskabet
  -- (person_lineage_membership, role 'member'), som evidenskædens personer kun har. UNION: samme linje tæller én gang.
  SELECT count(DISTINCT sn.v), min(sn.v) INTO v_n_distinct, v_slaegtsnavn
  FROM (SELECT l.id FROM person_external_id pei
          JOIN lineage l ON l.source_id = pei.source_id AND l.kode = pei.linje
         WHERE pei.person_id = pid
        UNION
        SELECT plm.lineage_id FROM person_lineage_membership plm
         WHERE plm.person_id = pid AND plm.role = 'member') x
  CROSS JOIN LATERAL (SELECT lineage_effective_slaegtsnavn(x.id) AS v) sn;

  WITH navn_agg AS (
    SELECT
      max(v.vaerdi) FILTER (WHERE v.faktatype='navn')   AS navn,
      max(v.vaerdi) FILTER (WHERE v.faktatype='fødsel') AS foedt,
      max(v.vaerdi) FILTER (WHERE v.faktatype='død')    AS doed,
      max(v.vaerdi) FILTER (WHERE v.faktatype='titel')  AS titel
    FROM unnest(ARRAY['navn','fødsel','død','titel']) AS t(faktatype)
    -- Højst én række pr. type: det viste faktum. Review trin B (1d.1-04): kun en afklaret konklusion vises (en
    -- omstridt/forældet/tilbagetrukket indgår ikke).
    CROSS JOIN LATERAL (
      SELECT t.faktatype, CASE WHEN t.faktatype IN ('fødsel','død') THEN a.date_raw ELSE a.vaerdi_tekst END AS vaerdi
        FROM conclusion c JOIN assertion a ON a.id = c.valgt_assertion_id
       WHERE c.target_type = 'fact' AND c.status = 'afklaret'
         AND c.target_id = private.person_visnings_fakt(pid, t.faktatype)) v
  ),
  final AS (
    SELECT
      navn_agg.navn, navn_agg.foedt, navn_agg.doed, navn_agg.titel,
      CASE
        WHEN navn_agg.navn IS NULL THEN NULL
        WHEN coalesce(v_n_distinct,0) <> 1 THEN NULL
        WHEN slaegtsnavn_suffiks_match(navn_agg.navn, v_slaegtsnavn) THEN NULL
        ELSE v_slaegtsnavn
      END AS efternavn,
      CASE
        WHEN navn_agg.navn IS NULL THEN NULL
        WHEN coalesce(v_n_distinct,0) <> 1 THEN navn_agg.navn
        WHEN slaegtsnavn_suffiks_match(navn_agg.navn, v_slaegtsnavn) THEN navn_agg.navn
        ELSE navn_agg.navn || ' ' || v_slaegtsnavn
      END AS fuldt
    FROM navn_agg
  )
  UPDATE person p SET
    visning_navn = final.navn, visning_foedt = final.foedt, visning_doed = final.doed,
    visning_titel = final.titel, visning_efternavn = final.efternavn, visning_fuldt_navn = final.fuldt
  FROM final
  WHERE p.id = pid
    AND (p.visning_navn, p.visning_foedt, p.visning_doed, p.visning_titel, p.visning_efternavn, p.visning_fuldt_navn)
        IS DISTINCT FROM (final.navn, final.foedt, final.doed, final.titel, final.efternavn, final.fuldt);

  IF v_n_distinct > 1 THEN
    INSERT INTO slaegtsnavn_karantaene(person_id, n_distinct) VALUES (pid, v_n_distinct)
      ON CONFLICT (person_id) DO UPDATE SET n_distinct=excluded.n_distinct, noteret_at=now();
  ELSE
    DELETE FROM slaegtsnavn_karantaene WHERE person_id = pid;
  END IF;
  -- visning-floruit: læser den netop skrevne visning_foedt/visning_doed.
  PERFORM regen_person_floruit(pid);
END $$;

CREATE OR REPLACE FUNCTION trg_regen_from_conclusion()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_subjekt_id BIGINT; v_type TEXT;
BEGIN
  SELECT f.subjekt_id, f.subjekt_type INTO v_subjekt_id, v_type FROM fact f
    WHERE f.id = coalesce(NEW.target_id, OLD.target_id)
      AND coalesce(NEW.target_type, OLD.target_type)='fact'
      AND f.subjekt_type IN ('person','family');
  IF v_type = 'person' THEN PERFORM regen_person_visning(v_subjekt_id);
  ELSIF v_type = 'family' THEN PERFORM regen_familie_partnere(v_subjekt_id);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION trg_regen_from_assertion()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_subjekt_id BIGINT; v_type TEXT;
BEGIN
  SELECT f.subjekt_id, f.subjekt_type INTO v_subjekt_id, v_type FROM fact f
    JOIN conclusion c ON c.target_type='fact' AND c.target_id=f.id
    WHERE c.valgt_assertion_id = NEW.id AND f.subjekt_type IN ('person','family');
  IF v_type = 'person' THEN PERFORM regen_person_visning(v_subjekt_id);
  ELSIF v_type = 'family' THEN PERFORM regen_familie_partnere(v_subjekt_id);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION red_upsert_fakta(
  p_subjekt_type text, p_subjekt_id bigint, p_faktatype text, p_vaerdi text,
  p_date_min date DEFAULT NULL, p_date_max date DEFAULT NULL,
  p_date_qualifier text DEFAULT NULL, p_date_raw text DEFAULT NULL,
  p_kilde_fritekst text DEFAULT NULL,
  p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_fact bigint; v_assert bigint; v_cit bigint; v_concl bigint; v_k record;
BEGIN
  IF current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'Kun redaktion må skrive fakta (din rolle: %)', current_rolle();
  END IF;
  IF p_faktatype = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Brug red_tilfoej_foraeldre_paastand / red_vaelg_foraeldre til forældrefamilie';
  END IF;
  -- #389: kilde, trykt side og bogens ord valideres, før et ændringssæt åbnes.
  SELECT * INTO v_k FROM private.red_kildecitation(p_source_id, p_side_trykt, p_bogens_ord, p_kilde_fritekst);
  -- Review 37 D5: et omvendt datointerval og en ukendt kvalifikator afvises, før et ændringssæt åbnes (blok 3:
  -- samme regel som tabel-CHECK'erne, i private.kraev_gyldig_datering).
  PERFORM private.kraev_gyldig_datering(p_date_min, p_date_max, p_date_qualifier);
  PERFORM begin_change_set('red_upsert_fakta', format('Opdaterede %s på %s/%s', p_faktatype, p_subjekt_type, p_subjekt_id), p_subjekt_type, p_subjekt_id);
  -- Review 37 D3: på en person rammes det viste faktum (samme regel som visningscachen); findes intet afklaret,
  -- genbruges det første i bogens orden (genaktiverer fx en tilbagetrukket forældre_ukendt-markering).
  IF p_subjekt_type = 'person' THEN
    v_fact := private.person_visnings_fakt(p_subjekt_id, p_faktatype);
  ELSE
    SELECT id INTO v_fact FROM fact
      WHERE subjekt_type=p_subjekt_type AND subjekt_id=p_subjekt_id AND faktatype=p_faktatype LIMIT 1;
  END IF;
  IF v_fact IS NULL THEN
    INSERT INTO fact(subjekt_type, subjekt_id, faktatype)
      VALUES (p_subjekt_type, p_subjekt_id, p_faktatype)
      RETURNING id INTO v_fact;
  END IF;
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst,
                        date_min, date_max, date_qualifier, date_raw, uforanderlig)
    VALUES ('fact', v_fact, p_vaerdi,
            p_date_min, p_date_max, p_date_qualifier, p_date_raw, false)
    RETURNING id INTO v_assert;
  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_assert, v_k.source_id, v_k.side, v_k.citat_tekst, v_k.kvalitet)
    RETURNING id INTO v_cit;
  INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('fact', v_fact, v_assert,
            'afklaret', 'Redaktør', current_date)
    ON CONFLICT (target_type, target_id)
    DO UPDATE SET valgt_assertion_id=excluded.valgt_assertion_id, status='afklaret',
                  blaastemplet_af='Redaktør', blaastemplet_naar=current_date
    RETURNING id INTO v_concl;
  RETURN jsonb_build_object('fact_id',v_fact,'assertion_id',v_assert,'citation_id',v_cit,'conclusion_id',v_concl);
END $$;

CREATE OR REPLACE FUNCTION red_tilfoej_oplysning(
  p_fact_id bigint, p_vaerdi text,
  p_date_min date DEFAULT NULL, p_date_max date DEFAULT NULL,
  p_date_qualifier text DEFAULT NULL, p_date_raw text DEFAULT NULL,
  p_kilde_fritekst text DEFAULT NULL,
  p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_assert bigint; v_cit bigint; v_k record;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF (SELECT faktatype FROM fact WHERE id=p_fact_id) = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Brug red_tilfoej_foraeldre_paastand til forældrefamilie-slottet';
  END IF;
  -- #389: kilde, trykt side og bogens ord valideres, før et ændringssæt åbnes.
  SELECT * INTO v_k FROM private.red_kildecitation(p_source_id, p_side_trykt, p_bogens_ord, p_kilde_fritekst);
  -- Review 37 D5: et omvendt datointerval og en ukendt kvalifikator afvises, før et ændringssæt åbnes (blok 3:
  -- samme regel som tabel-CHECK'erne, i private.kraev_gyldig_datering).
  PERFORM private.kraev_gyldig_datering(p_date_min, p_date_max, p_date_qualifier);
  PERFORM begin_change_set('red_tilfoej_oplysning', format('Tilføjede oplysning til fakta %s', p_fact_id), NULL, NULL);
  IF NOT EXISTS (SELECT 1 FROM fact WHERE id = p_fact_id) THEN
    RAISE EXCEPTION 'Fact % findes ikke', p_fact_id;
  END IF;
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst,
                        date_min, date_max, date_qualifier, date_raw, uforanderlig)
    VALUES ('fact', p_fact_id, p_vaerdi,
            p_date_min, p_date_max, p_date_qualifier, p_date_raw, false)
    RETURNING id INTO v_assert;
  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_assert, v_k.source_id, v_k.side, v_k.citat_tekst, v_k.kvalitet)
    RETURNING id INTO v_cit;
  RETURN jsonb_build_object('assertion_id', v_assert, 'citation_id', v_cit);
END $$;

CREATE OR REPLACE FUNCTION red_opret_fakta(
  p_subjekt_type text, p_subjekt_id bigint, p_faktatype text, p_vaerdi text,
  p_date_min date DEFAULT NULL, p_date_max date DEFAULT NULL,
  p_date_qualifier text DEFAULT NULL, p_date_raw text DEFAULT NULL,
  p_kilde_fritekst text DEFAULT NULL,
  p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_fact bigint; v_assert bigint; v_cit bigint; v_k record;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF p_faktatype = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Brug red_tilfoej_foraeldre_paastand / red_vaelg_foraeldre til forældrefamilie';
  END IF;
  -- #389: kilde, trykt side og bogens ord valideres, før et ændringssæt åbnes.
  SELECT * INTO v_k FROM private.red_kildecitation(p_source_id, p_side_trykt, p_bogens_ord, p_kilde_fritekst);
  -- Review 37 D5: et omvendt datointerval og en ukendt kvalifikator afvises, før et ændringssæt åbnes (blok 3:
  -- samme regel som tabel-CHECK'erne, i private.kraev_gyldig_datering).
  PERFORM private.kraev_gyldig_datering(p_date_min, p_date_max, p_date_qualifier);
  PERFORM begin_change_set('red_opret_fakta', format('Oprettede %s på %s/%s', p_faktatype, p_subjekt_type, p_subjekt_id), p_subjekt_type, p_subjekt_id);
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype)
    VALUES (p_subjekt_type, p_subjekt_id, p_faktatype)
    RETURNING id INTO v_fact;
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst,
                        date_min, date_max, date_qualifier, date_raw, uforanderlig)
    VALUES ('fact', v_fact, p_vaerdi,
            p_date_min, p_date_max, p_date_qualifier, p_date_raw, false)
    RETURNING id INTO v_assert;
  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_assert, v_k.source_id, v_k.side, v_k.citat_tekst, v_k.kvalitet)
    RETURNING id INTO v_cit;
  INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('fact', v_fact, v_assert,
            'afklaret', 'Redaktør', current_date);
  RETURN jsonb_build_object('fact_id', v_fact, 'assertion_id', v_assert, 'citation_id', v_cit);
END $$;

CREATE OR REPLACE FUNCTION red_edit_oplysning(
  p_assertion_id bigint, p_vaerdi text, p_date_raw text DEFAULT NULL, p_kilde_fritekst text DEFAULT NULL,
  p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL,
  p_date_min date DEFAULT NULL, p_date_max date DEFAULT NULL, p_date_qualifier text DEFAULT NULL,
  p_erstat_egen boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_old assertion; v_new bigint; v_cit bigint; v_k record;
  v_datotekst_aendret boolean; v_graenser_fra_kald boolean;
  v_erstat boolean := false;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  -- Kun en erstatning sletter; den tager fortryd/slet-låsen (delt) før første rækkelås (review 37 D9; se red_fortryd_change_set).
  IF p_erstat_egen THEN
    PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  END IF;
  IF (SELECT f.faktatype FROM assertion a JOIN fact f ON f.id=a.target_id AND a.target_type='fact' WHERE a.id=p_assertion_id) = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Forældrefamilie-slottets påstande redigeres ikke (uforanderlige) — brug red_tilfoej_foraeldre_paastand';
  END IF;
  SELECT * INTO v_old FROM assertion WHERE id=p_assertion_id;
  IF v_old.id IS NULL THEN RAISE EXCEPTION 'Ukendt assertion %', p_assertion_id; END IF;
  -- #389: en kilde bindes kun til fakta-påstande (kildevælgeren findes kun dér); afvises før kildetjekket og
  -- ændringssættet, så også en ufuldstændig DAA-kilde på en relation melder KILDE_KUN_FAKTA.
  IF v_old.target_type <> 'fact' AND p_source_id IS NOT NULL THEN
    RAISE EXCEPTION 'KILDE_KUN_FAKTA: kilden % kan kun bindes til en oplysning på et faktum, ikke til %-påstand % (side »%«)',
      p_source_id, v_old.target_type, p_assertion_id, coalesce(p_side_trykt, '')
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_k FROM private.red_kildecitation(p_source_id, p_side_trykt, p_bogens_ord, p_kilde_fritekst);
  -- #564 / review 37 D5: et omvendt datointerval og en ukendt kvalifikator afvises, før et ændringssæt åbnes (samme
  -- regel som tabel-CHECK'erne og søskendefunktionerne).
  PERFORM private.kraev_gyldig_datering(p_date_min, p_date_max, p_date_qualifier);
  PERFORM begin_change_set('red_edit_oplysning', format('Rettede oplysning %s', p_assertion_id), NULL, NULL);

  -- #564: grænsereglen (se kommentaren over funktionen).
  v_datotekst_aendret := p_date_raw IS NOT NULL AND p_date_raw IS DISTINCT FROM v_old.date_raw;
  v_graenser_fra_kald := v_datotekst_aendret
    OR (v_old.date_min IS NULL AND v_old.date_max IS NULL AND (p_date_min IS NOT NULL OR p_date_max IS NOT NULL));
  -- Review trin B (1d.1-03): date_certainty følger kun med, når datoteksten er uændret (web sender altid
  -- p_date_raw = værdien; rettes '147(5?)' til '1475', må 'uncertain' ikke arves).
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst, date_min, date_max,
                        date_qualifier, date_raw, calendar, date_certainty, uforanderlig)
    VALUES (v_old.target_type, v_old.target_id, p_vaerdi,
            CASE WHEN v_graenser_fra_kald THEN p_date_min ELSE v_old.date_min END,
            CASE WHEN v_graenser_fra_kald THEN p_date_max ELSE v_old.date_max END,
            CASE WHEN v_graenser_fra_kald THEN p_date_qualifier ELSE v_old.date_qualifier END,
            coalesce(p_date_raw, v_old.date_raw), v_old.calendar,
            CASE WHEN NOT v_datotekst_aendret THEN v_old.date_certainty END,
            false)
    RETURNING id INTO v_new;

  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_new, v_k.source_id, v_k.side, v_k.citat_tekst, v_k.kvalitet)
    RETURNING id INTO v_cit;

  -- Konklusionen låses, så en anden fane ikke kan vælge om mellem læsningen og sletningen.
  IF p_erstat_egen AND v_old.target_type = 'fact' AND v_old.uforanderlig IS FALSE THEN
    PERFORM 1 FROM conclusion c
      WHERE c.target_type = v_old.target_type AND c.target_id = v_old.target_id AND c.valgt_assertion_id = p_assertion_id FOR UPDATE;
    v_erstat := FOUND AND NOT EXISTS (SELECT 1 FROM citation x WHERE x.assertion_id = p_assertion_id AND x.kvalitet = 'primær');
  END IF;

  -- intern re-peg (ikke RPC): kun hvis den gamle påstand var den valgte
  UPDATE conclusion SET valgt_assertion_id=v_new, blaastemplet_naar=current_date
    WHERE target_type=v_old.target_type AND target_id=v_old.target_id
      AND valgt_assertion_id=p_assertion_id;
  -- Review trin B (1d.1-03): kun et faktum uden konklusion får én; en konklusion på en anden oplysning bliver stående.
  IF NOT FOUND THEN
    INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
      VALUES (v_old.target_type, v_old.target_id,
              v_new, 'afklaret', 'Redaktør', current_date)
    ON CONFLICT (target_type, target_id) DO NOTHING;
  END IF;

  -- Først nu: conclusion.valgt_assertion_id må ikke pege på den slettede.
  IF v_erstat THEN
    DELETE FROM citation  WHERE assertion_id = p_assertion_id;
    DELETE FROM assertion WHERE id = p_assertion_id;
  END IF;

  RETURN jsonb_build_object('ny_assertion_id', v_new, 'citation_id', v_cit, 'erstattet', v_erstat);
END $$;

CREATE OR REPLACE FUNCTION private.historik_linjer_for(p_event_ids bigint[], p_type text, p_id bigint)
RETURNS TABLE(change_set_id bigint, linjer jsonb, antal_linjer bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private
SET enable_nestloop = off SET jit = off AS $$
BEGIN
  RETURN QUERY
  WITH felter(tab, slags, kol, felt, nr, vis, art, post) AS (VALUES
    -- vis: 'raekke' = linjen for rækken ved INSERT/DELETE, 'udfyldt' = ved INSERT/DELETE, når feltet er sat (et falsk flag
    -- er ikke sat), 'ret' = kun ved UPDATE. art: 'vaerdi' vises, som den er logget (et tal, et flag eller en lukket liste, som
    -- basen håndhæver); 'navn' kun, når en levende række bekræfter det; 'kode' kun, når ordet er kendt; 'post' er et id, der vises som navnet på post.
    ('person',                    'person',       'levende',           'levende',           1, 'udfyldt', 'vaerdi', NULL),
    ('person',                    'person',       'privat',            'privat',            2, 'udfyldt', 'vaerdi', NULL),
    ('person',                    'person',       'staged',            'staged',            3, 'udfyldt', 'vaerdi', NULL),
    ('person',                    'person',       'koen',              'koen',              4, 'udfyldt', 'vaerdi', NULL),
    ('person_external_id',        'person',       'linje',             'linje',             1, 'udfyldt', 'vaerdi', NULL),
    ('person_external_id',        'person',       'nr',                'nr',                2, 'udfyldt', 'vaerdi', NULL),
    ('person_external_id',        'person',       'slaegtled_lokal',   'slaegtled_lokal',   3, 'ret',     'vaerdi', NULL),
    ('person_external_id',        'person',       'slaegtled_gennem',  'slaegtled_gennem',  4, 'ret',     'vaerdi', NULL),
    ('person_slaegt_membership',  'person',       'slaegt_id',         'slaegt_id',         1, 'raekke',  'post',   'slaegt'),
    ('person_lineage_membership', 'person',       'lineage_id',        'lineage_id',        1, 'raekke',  'post',   'lineage'),
    ('fact',                      'oplysning',    'faktatype',         'faktatype',         1, 'ret',     'kode',   NULL),
    ('conclusion',                NULL,           'status',            'status',            2, 'ret',     'vaerdi', NULL),
    ('relation',                  'relation',     'rolle',             'rolle',             1, 'ret',     'kode',   NULL),
    ('relation',                  'relation',     'konfidens',         'konfidens',         4, 'ret',     'vaerdi', NULL),
    ('relation',                  'relation',     'erhvervelsesmaade', 'erhvervelsesmaade', 5, 'ret',     'kode',   NULL),
    ('family',                    'familie',      'type',              'type',              1, 'raekke',  'kode',   NULL),
    ('family_member',             'familie',      'rolle',             'rolle',             2, 'ret',     'vaerdi', NULL),
    ('family_member',             'familie',      'ordinal',           'ordinal',           3, 'ret',     'vaerdi', NULL),
    ('family_member',             'familie',      'konfidens',         'konfidens',         4, 'ret',     'vaerdi', NULL),
    ('place',                     'sted',         'navn',              'navn',              1, 'raekke',  'navn',   NULL),
    ('place',                     'sted',         'type',              'type',              2, 'ret',     'vaerdi', NULL),
    ('place',                     'sted',         'lat',               'lat',               3, 'ret',     'vaerdi', NULL),
    ('place',                     'sted',         'lon',               'lon',               4, 'ret',     'vaerdi', NULL),
    ('place',                     'sted',         'koord_sikkerhed',   'koord_sikkerhed',   5, 'ret',     'vaerdi', NULL),
    ('place',                     'sted',         'wikidata_qid',      'wikidata_qid',      6, 'ret',     'vaerdi', NULL),
    ('place',                     'sted',         'parent_id',         'parent_id',         7, 'ret',     'post',   'place'),
    ('place_navneform',           'sted',         'navneform',         'navneform',         1, 'raekke',  'navn',   NULL),
    ('estate',                    'gods',         'navn',              'navn',              1, 'raekke',  'navn',   NULL),
    ('estate',                    'gods',         'slags',             'slags',             2, 'ret',     'vaerdi', NULL),
    ('estate',                    'gods',         'sted_id',           'sted_id',           3, 'ret',     'post',   'place'),
    ('estate',                    'gods',         'godssted_id',       'godssted_id',       4, 'ret',     'post',   'place'),
    ('organisation',              'organisation', 'navn',              'navn',              1, 'raekke',  'navn',   NULL),
    ('lineage',                   'linje',        'navn',              'navn',              1, 'raekke',  'navn',   NULL),
    ('slaegt',                    'slaegt',       'navn',              'navn',              1, 'raekke',  'navn',   NULL),
    ('source',                    'kilde',        'titel',             'titel',             1, 'raekke',  'navn',   NULL),
    ('media',                     'billede',      'slags',             'slags',             1, 'raekke',  'vaerdi', NULL),
    ('haendelse',                 'tekst',        'feed_status',       'status',            1, 'raekke',  'vaerdi', NULL),
    ('story',                     'tekst',        'status',            'status',            1, 'ret',     'vaerdi', NULL),
    ('narrative',                 'tekst',        'privat',            'privat',            1, 'ret',     'vaerdi', NULL)
  ), tekster(tab, slags, kol, raekke) AS (VALUES
    -- raekke: teksten er rækkens indhold, så INSERT/DELETE giver også linjen.
    ('narrative',       'tekst',    'tekst',       true),
    ('story',           'tekst',    'titel',       true),
    ('story',           'tekst',    'tekst',       true),
    ('story',           'tekst',    'date_raw',    true),
    ('coat_of_arms',    'vaaben',   'blasonering', true),
    ('coat_of_arms',    'vaaben',   'note',        true),
    ('person',          'person',   'status',      false),
    ('relation',        'relation', 'periode_raw', false),
    ('place_navneform', 'sted',     'detalje',     false),
    ('media',           'billede',  'titel',       false),
    ('media',           'billede',  'kunstner',    false),
    ('media',           'billede',  'datering',    false),
    ('source',          'kilde',    'udgave',      false)
  ), h AS MATERIALIZED (
    -- f = før, e = efter, r = den nyeste af dem; mt/mi er påstandens eller konklusionens mål.
    SELECT ce.change_set_id AS cs, ce.seq, ce.id AS ev, ce.tabel AS tab, ce.op, ce.foer AS f, ce.efter AS e, coalesce(ce.efter, ce.foer) AS r,
           CASE WHEN ce.tabel IN ('fact','relation','assertion','place','place_navneform','estate','organisation','lineage','slaegt','source')
             THEN (ce.row_pk->>'id')::bigint END AS id,
           CASE WHEN ce.tabel IN ('assertion','conclusion') THEN lower(coalesce(ce.efter, ce.foer)->>'target_type') END AS mt,
           CASE WHEN ce.tabel IN ('assertion','conclusion') THEN (coalesce(ce.efter, ce.foer)->>'target_id')::bigint END AS mi,
           CASE WHEN ce.tabel IN ('assertion','conclusion')
             THEN CASE lower(coalesce(ce.efter, ce.foer)->>'target_type') WHEN 'fact' THEN 'oplysning' ELSE 'relation' END END AS maalslags
      FROM unnest(p_event_ids) AS u(id) JOIN public.change_event ce ON ce.id = u.id
     WHERE ce.tabel IN ('person','person_external_id','person_slaegt_membership','person_lineage_membership','fact','assertion','conclusion',
                        'relation','family','family_member','place','place_navneform','estate','organisation','lineage','slaegt','source',
                        'media','haendelse','narrative','story','coat_of_arms')
  ), samme_relation AS (
    SELECT DISTINCT h.cs, h.id, h.op FROM h WHERE h.tab = 'relation' AND h.op <> 'UPDATE'
  ), samme_evidens AS (
    SELECT DISTINCT h.cs, h.mi AS id, h.op FROM h WHERE h.tab IN ('assertion','conclusion') AND h.mt = 'fact' AND h.op <> 'UPDATE'
  ), valgt AS (
    -- Påstande, sættet selv vælger (INSERT) eller sletter sammen med konklusionen (DELETE). Den tredje del er en erstatning: den
    -- slettede var valgt, og sættet flytter valget til en påstand, det selv indsætter; konklusionens linje siger det hele. Flyttes
    -- valget til en påstand, der fandtes i forvejen, er det en sletning med sin egen linje.
    SELECT DISTINCT h.cs, (h.e->>'valgt_assertion_id')::bigint AS id, 'INSERT' AS op FROM h WHERE h.tab = 'conclusion' AND h.op <> 'DELETE'
    UNION
    SELECT h.cs, (h.f->>'valgt_assertion_id')::bigint, 'DELETE' FROM h WHERE h.tab = 'conclusion' AND h.op = 'DELETE'
    UNION
    SELECT h.cs, (h.f->>'valgt_assertion_id')::bigint, 'DELETE'
      FROM h JOIN h ny ON ny.cs = h.cs AND ny.tab = 'assertion' AND ny.op = 'INSERT' AND ny.id = (h.e->>'valgt_assertion_id')::bigint
     WHERE h.tab = 'conclusion' AND h.op = 'UPDATE' AND h.f->>'valgt_assertion_id' IS DISTINCT FROM h.e->>'valgt_assertion_id'
  ), ender AS (
    SELECT h.cs, h.seq, h.ev, h.op, h.r->>'rolle' AS rolle,
           lower(h.f->>'subjekt_type') AS fst, (h.f->>'subjekt_id')::bigint AS fsi, lower(h.f->>'objekt_type') AS fot, (h.f->>'objekt_id')::bigint AS foi,
           lower(h.e->>'subjekt_type') AS est, (h.e->>'subjekt_id')::bigint AS esi, lower(h.e->>'objekt_type') AS eot, (h.e->>'objekt_id')::bigint AS eoi
      FROM h WHERE h.tab = 'relation'
  ), sete AS (
    SELECT x.*, coalesce(x.fst = p_type AND x.fsi = p_id, false) AS f_subj, coalesce(x.fot = p_type AND x.foi = p_id, false) AS f_obj,
           coalesce(x.est = p_type AND x.esi = p_id, false) AS e_subj, coalesce(x.eot = p_type AND x.eoi = p_id, false) AS e_obj,
           -- Kun subjektet er flyttet: set udefra er det dét, der er ændret.
           x.op = 'UPDATE' AND ROW(x.fot, x.foi) IS NOT DISTINCT FROM ROW(x.eot, x.eoi)
             AND ROW(x.fst, x.fsi) IS DISTINCT FROM ROW(x.est, x.esi) AS subj_flyttet
      FROM ender x
  ), modpart AS (
    -- Er posten kun en ende i det ene billede (forholdet er flyttet til eller fra den), er den anden side tom.
    SELECT s.cs, s.seq, s.ev, s.op, s.rolle,
           CASE WHEN s.f_subj THEN s.fot WHEN s.f_obj THEN s.fst WHEN s.e_subj OR s.e_obj THEN NULL WHEN s.subj_flyttet THEN s.fst ELSE s.fot END AS ft,
           CASE WHEN s.f_subj THEN s.foi WHEN s.f_obj THEN s.fsi WHEN s.e_subj OR s.e_obj THEN NULL WHEN s.subj_flyttet THEN s.fsi ELSE s.foi END AS fi,
           CASE WHEN s.e_subj THEN s.eot WHEN s.e_obj THEN s.est WHEN s.f_subj OR s.f_obj THEN NULL WHEN s.subj_flyttet THEN s.est ELSE s.eot END AS et,
           CASE WHEN s.e_subj THEN s.eoi WHEN s.e_obj THEN s.esi WHEN s.f_subj OR s.f_obj THEN NULL WHEN s.subj_flyttet THEN s.esi ELSE s.eoi END AS ei
      FROM sete s
  ), datoer AS (
    -- Rettede datogrænser som tekst: påstandens dato og relationens periode (start til slut).
    SELECT h.cs, h.seq, h.ev, h.tab, h.maalslags,
           private.historik_dato((h.f->>'date_min')::date, (h.f->>'date_max')::date, h.f->>'date_qualifier') AS f,
           private.historik_dato((h.e->>'date_min')::date, (h.e->>'date_max')::date, h.e->>'date_qualifier') AS e,
           h.f->>'vaerdi_tekst' IS DISTINCT FROM h.e->>'vaerdi_tekst' AS med_tekst
      FROM h
     WHERE h.tab = 'assertion' AND h.op = 'UPDATE'
       AND ROW(h.f->>'date_min', h.f->>'date_max', h.f->>'date_qualifier') IS DISTINCT FROM ROW(h.e->>'date_min', h.e->>'date_max', h.e->>'date_qualifier')
    UNION ALL
    SELECT h.cs, h.seq, h.ev, h.tab, NULL,
           private.historik_dato(coalesce(h.f->>'start_min', h.f->>'start_max')::date, coalesce(h.f->>'end_max', h.f->>'end_min')::date, h.f->>'period_type'),
           private.historik_dato(coalesce(h.e->>'start_min', h.e->>'start_max')::date, coalesce(h.e->>'end_max', h.e->>'end_min')::date, h.e->>'period_type'), false
      FROM h
     WHERE h.tab = 'relation' AND h.op = 'UPDATE'
       AND ROW(h.f->>'start_min', h.f->>'start_max', h.f->>'end_min', h.f->>'end_max', h.f->>'period_type')
           IS DISTINCT FROM ROW(h.e->>'start_min', h.e->>'start_max', h.e->>'end_min', h.e->>'end_max', h.e->>'period_type')
  ), linje(cs, seq, ev, nr, slags, op, felt, art, fx, ex, ft, fi, et, ei, fs, es) AS (
    -- art: 'vaerdi', 'navn' og 'kode' (fx/ex er teksten, se felter), 'post' (ft/fi og et/ei er posten), 'paastand' (fi/ei er påstandens id, eller fs/es er
    -- dens billede), 'paastandstekst' (kun teksten er rettet), 'paastandsdato' (tekst og dato i samme hændelse: én linje,
    -- teksten for de fem typer, ellers datoen). felt NULL = målets faktatype eller rolle.
    SELECT h.cs, h.seq, h.ev, k.nr, coalesce(k.slags, h.maalslags), h.op, k.felt,
           k.art,
           CASE WHEN k.post IS NULL THEN h.f->>k.kol END, CASE WHEN k.post IS NULL THEN h.e->>k.kol END,
           k.post, CASE WHEN k.post IS NOT NULL THEN (h.f->>k.kol)::bigint END, k.post, CASE WHEN k.post IS NOT NULL THEN (h.e->>k.kol)::bigint END,
           NULL::jsonb, NULL::jsonb
      FROM h JOIN felter k ON k.tab = h.tab
     WHERE CASE WHEN h.op = 'UPDATE' THEN h.f->>k.kol IS DISTINCT FROM h.e->>k.kol
                WHEN k.vis = 'udfyldt' THEN h.r->>k.kol IS NOT NULL AND h.r->k.kol <> 'false'::jsonb
                ELSE k.vis = 'raekke' END
    UNION ALL
    SELECT DISTINCT h.cs, h.seq, h.ev, 9, t.slags, h.op, 'tekst', 'vaerdi', NULL::text, NULL::text,
           NULL::text, NULL::bigint, NULL::text, NULL::bigint, NULL::jsonb, NULL::jsonb
      FROM h JOIN tekster t ON t.tab = h.tab
     WHERE CASE WHEN h.op = 'UPDATE' THEN h.f->>t.kol IS DISTINCT FROM h.e->>t.kol ELSE t.raekke END
    UNION ALL
    SELECT m.cs, m.seq, m.ev, 2, 'relation', m.op, m.rolle, 'post', NULL, NULL, m.ft, m.fi, m.et, m.ei, NULL, NULL
      FROM modpart m WHERE m.op <> 'UPDATE' OR ROW(m.ft, m.fi) IS DISTINCT FROM ROW(m.et, m.ei)
    UNION ALL
    SELECT d.cs, d.seq, d.ev, 3, coalesce(d.maalslags, 'relation'), 'UPDATE', CASE d.tab WHEN 'relation' THEN 'periode' ELSE 'dato' END,
           'vaerdi', d.f, d.e, NULL, NULL, NULL, NULL, NULL, NULL
      FROM datoer d WHERE d.f IS DISTINCT FROM d.e AND NOT d.med_tekst
    UNION ALL
    -- Familiemedlemmet: navnet, når posten er familien (eller alle poster); er posten personen selv, er rollen nok.
    SELECT h.cs, h.seq, h.ev, 1, 'familie', h.op, h.r->>'rolle', 'post', NULL, NULL,
           CASE WHEN p_type IS DISTINCT FROM 'person' THEN 'person' END, (h.f->>'person_id')::bigint,
           CASE WHEN p_type IS DISTINCT FROM 'person' THEN 'person' END, (h.e->>'person_id')::bigint, NULL, NULL
      FROM h
     WHERE h.tab = 'family_member'
       AND (h.op <> 'UPDATE' OR (p_type IS DISTINCT FROM 'person' AND h.f->>'person_id' IS DISTINCT FROM h.e->>'person_id'))
    UNION ALL
    SELECT h.cs, h.seq, h.ev, 2, 'oplysning', h.op, h.r->>'faktatype', 'post', NULL, NULL,
           'place', (h.f->>'sted_id')::bigint, 'place', (h.e->>'sted_id')::bigint, NULL, NULL
      FROM h LEFT JOIN samme_evidens s ON s.cs = h.cs AND s.id = h.id AND s.op = h.op
     WHERE h.tab = 'fact'
       AND CASE WHEN h.op = 'UPDATE' THEN h.f->>'sted_id' IS DISTINCT FROM h.e->>'sted_id' ELSE h.r->>'sted_id' IS NOT NULL OR s.id IS NULL END
    UNION ALL
    SELECT h.cs, h.seq, h.ev, 1, h.maalslags, h.op, NULL, 'paastand', NULL, NULL,
           NULL, (h.f->>'valgt_assertion_id')::bigint, NULL, (h.e->>'valgt_assertion_id')::bigint, NULL, NULL
      FROM h LEFT JOIN samme_relation s ON h.mt = 'relation' AND s.cs = h.cs AND s.id = h.mi AND s.op = h.op
     WHERE h.tab = 'conclusion' AND s.id IS NULL
       AND (h.op <> 'UPDATE' OR h.f->>'valgt_assertion_id' IS DISTINCT FROM h.e->>'valgt_assertion_id')
    UNION ALL
    SELECT h.cs, h.seq, h.ev, 1, h.maalslags, h.op, NULL, 'paastand', NULL, NULL, NULL, NULL, NULL, NULL, h.f, h.e
      FROM h LEFT JOIN samme_relation s ON h.mt = 'relation' AND s.cs = h.cs AND s.id = h.mi AND s.op = h.op
             LEFT JOIN valgt v ON v.cs = h.cs AND v.id = h.id AND v.op = h.op
     WHERE h.tab = 'assertion' AND h.op <> 'UPDATE' AND s.id IS NULL AND v.id IS NULL
    UNION ALL
    SELECT h.cs, h.seq, h.ev, 1, h.maalslags, 'UPDATE', NULL, CASE WHEN d.ev IS NULL THEN 'paastandstekst' ELSE 'paastandsdato' END,
           NULL, NULL, NULL, NULL, NULL, NULL, h.f, h.e
      FROM h LEFT JOIN datoer d ON d.ev = h.ev AND d.f IS DISTINCT FROM d.e
     WHERE h.tab = 'assertion' AND h.op = 'UPDATE' AND h.f->>'vaerdi_tekst' IS DISTINCT FROM h.e->>'vaerdi_tekst'
    UNION ALL
    SELECT h.cs, h.seq, h.ev, 4, h.maalslags, 'UPDATE', NULL, 'post', NULL, NULL,
           lower(h.f->>'objekt_type'), (h.f->>'objekt_id')::bigint, lower(h.e->>'objekt_type'), (h.e->>'objekt_id')::bigint, NULL, NULL
      FROM h
     WHERE h.tab = 'assertion' AND h.op = 'UPDATE'
       AND ROW(h.f->>'objekt_type', h.f->>'objekt_id') IS DISTINCT FROM ROW(h.e->>'objekt_type', h.e->>'objekt_id')
    UNION ALL
    -- Kun datoens rå tekst er rettet: hverken grænserne eller værdien siger det.
    SELECT h.cs, h.seq, h.ev, 9, h.maalslags, 'UPDATE', 'tekst', 'vaerdi', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL
      FROM h LEFT JOIN datoer d ON d.ev = h.ev AND d.f IS DISTINCT FROM d.e
     WHERE h.tab = 'assertion' AND h.op = 'UPDATE' AND d.ev IS NULL
       AND h.f->>'date_raw' IS DISTINCT FROM h.e->>'date_raw' AND h.f->>'vaerdi_tekst' IS NOT DISTINCT FROM h.e->>'vaerdi_tekst'
  ), nummereret AS (
    SELECT l.*, row_number() OVER (PARTITION BY l.cs ORDER BY l.seq, l.ev, l.nr) AS rn, count(*) OVER (PARTITION BY l.cs) AS antal FROM linje l
  ), vist AS MATERIALIZED (
    SELECT n.* FROM nummereret n WHERE n.rn <= 10
  ), opslag_id AS MATERIALIZED (
    SELECT DISTINCT q.t, q.i, v.ev, v.cs
      FROM vist v JOIN h ON h.ev = v.ev
     CROSS JOIN LATERAL (VALUES (h.mt, h.mi), (CASE v.art WHEN 'paastand' THEN 'assertion' END, v.fi),
                                (CASE v.art WHEN 'paastand' THEN 'assertion' END, v.ei)) AS q(t, i)
     WHERE q.t IN ('fact','relation','assertion') AND q.i IS NOT NULL
  ), medlem AS MATERIALIZED (
    -- Linjer om personens egen plads i en familie: modparten er familiens andre partnere (en ny union: den anden partner;
    -- et barn: forældrene), som de var efter sættet, ved DELETE før det.
    SELECT DISTINCT h.ev, h.cs, h.op, (h.r->>'family_id')::bigint AS fam, (h.r->>'person_id')::bigint AS pers
      FROM vist v JOIN h ON h.ev = v.ev WHERE h.tab = 'family_member' AND p_type = 'person'
  ), forloeb AS MATERIALIZED (
    -- Hver opslået rækkes hændelser (i2 = partneren), sættets første hændelse på rækken og fortrydelsen af sættet. En
    -- fortrydelse logger ingen hændelser; den sætter rækken tilbage til foer i det fortrudte sæts første hændelse.
    SELECT q.t, q.i, q.i2, q.id, q.cs, q.foer, q.efter, r.id AS rev, min(q.id) OVER (PARTITION BY q.t, q.i, q.i2, q.cs) AS foerste
      FROM (SELECT o.t, o.i, 0::bigint AS i2, ce.id, ce.change_set_id AS cs, ce.foer, ce.efter
              FROM (SELECT DISTINCT x.t, x.i FROM opslag_id x) o JOIN public.change_event ce ON ce.tabel = o.t AND (ce.row_pk->>'id')::bigint = o.i
             WHERE ce.tabel IN ('fact','relation','assertion')
            UNION ALL
            SELECT 'family_member', m.fam, (ce.row_pk->>'person_id')::bigint, ce.id, ce.change_set_id, ce.foer, ce.efter
              FROM (SELECT DISTINCT x.fam FROM medlem x) m JOIN public.change_event ce ON (ce.row_pk->>'family_id')::bigint = m.fam
             WHERE ce.tabel = 'family_member' AND ce.row_pk->>'rolle' = 'partner') q
      LEFT JOIN public.change_set r ON r.reverterer_id = q.cs
  ), greb AS (
    -- For hver linje: rækkens første hændelse efter linjen og den sidste til og med den, og de samme to for fortrydelserne.
    SELECT x.ev, x.t, x.i, x.i2, min(x.id) FILTER (WHERE x.senere) AS n, max(x.id) FILTER (WHERE NOT x.senere) AS p,
           min(x.rev) FILTER (WHERE x.rev > x.saet) AS rn, max(x.rev) FILTER (WHERE x.rev < x.saet) AS rp
      FROM (SELECT o.ev, o.cs AS saet, f.t, f.i, f.i2, f.id, f.rev, f.id > o.ev AS senere
              FROM opslag_id o JOIN forloeb f ON f.t = o.t AND f.i = o.i
            UNION ALL
            SELECT m.ev, m.cs, f.t, f.i, f.i2, f.id, f.rev,
                   CASE WHEN m.op = 'DELETE' THEN f.id > m.ev OR f.cs = m.cs ELSE f.id > m.ev AND f.cs <> m.cs END
              FROM medlem m JOIN forloeb f ON f.t = 'family_member' AND f.i = m.fam AND f.i2 <> m.pers) x
     GROUP BY x.ev, x.t, x.i, x.i2
  ), dengang AS MATERIALIZED (
    -- Rækken, som den var ved linjen (s; NULL = den fandtes ikke): foer i den næste hændelse, når ingen fortrydelse kom
    -- før den, ellers resultatet af det sidste, der skete. uroert: intet er sket siden, så den levende række er facit.
    SELECT g.ev, g.t, g.i, g.i2, g.n IS NULL AND g.rn IS NULL AS uroert,
           CASE WHEN n.cs < g.rn OR (g.n IS NOT NULL AND g.rn IS NULL) THEN n.foer WHEN g.rp > p.cs THEN u.foer ELSE p.efter END AS s,
           coalesce(p.foer, p.efter, n.efter) AS ellers
      FROM greb g
      LEFT JOIN forloeb n ON n.id = g.n
      LEFT JOIN forloeb p ON p.id = g.p
      LEFT JOIN forloeb u ON u.rev = g.rp AND u.t = g.t AND u.i = g.i AND u.i2 = g.i2 AND u.id = u.foerste
  ), opslag AS MATERIALIZED (
    SELECT o.t, o.i, o.ev, to_jsonb(re) AS nu,
           coalesce(CASE WHEN d.uroert IS NOT FALSE THEN coalesce(to_jsonb(a), to_jsonb(fa), to_jsonb(re)) END, d.s, d.ellers) AS s
      FROM opslag_id o
      LEFT JOIN dengang d ON d.t = o.t AND d.i = o.i AND d.ev = o.ev
      LEFT JOIN public.assertion a ON o.t = 'assertion' AND a.id = o.i
      LEFT JOIN public.fact fa ON o.t = 'fact' AND fa.id = o.i
      LEFT JOIN public.relation re ON o.t = 'relation' AND re.id = o.i
  ), laest AS MATERIALIZED (
    -- om og modpartens post (pt/pi); mp er relationens ender, m billedet af påstandens eller konklusionens mål.
    SELECT v.*, h.tab, h.id, coalesce(v.fs, pf.s) AS fp, coalesce(v.es, pe.s) AS ep,
           CASE WHEN h.tab = 'fact' OR h.mt = 'fact' THEN coalesce(m.s, h.r)->>'faktatype'
                WHEN h.tab IN ('relation','family_member') OR h.mt = 'relation' THEN coalesce(m.s, h.r)->>'rolle' END AS om,
           coalesce(h.mt = 'fact' AND m.s->>'faktatype' IN ('navn','tilnavn','titel','fødenavn','adelsnavn'), false) AS tekst_ok,
           CASE WHEN h.tab = 'relation' THEN CASE WHEN mp.ei IS NOT NULL THEN mp.et ELSE mp.ft END
                WHEN h.tab = 'family_member' AND p_type IS DISTINCT FROM 'person' THEN 'person'
                WHEN h.mt = 'relation' THEN lower(CASE WHEN er.objekt THEN m.s->>'subjekt_type' ELSE m.s->>'objekt_type' END) END AS pt,
           CASE WHEN h.tab = 'relation' THEN CASE WHEN mp.ei IS NOT NULL THEN mp.ei ELSE mp.fi END
                WHEN h.tab = 'family_member' AND p_type IS DISTINCT FROM 'person' THEN (h.r->>'person_id')::bigint
                WHEN h.mt = 'relation' THEN (CASE WHEN er.objekt THEN m.s->>'subjekt_id' ELSE m.s->>'objekt_id' END)::bigint END AS pi
      FROM vist v
      JOIN h ON h.ev = v.ev
      LEFT JOIN modpart mp ON mp.ev = v.ev
      LEFT JOIN opslag m ON m.t = h.mt AND m.i = h.mi AND m.ev = v.ev
      LEFT JOIN opslag pf ON pf.t = 'assertion' AND v.art = 'paastand' AND pf.i = v.fi AND pf.ev = v.ev
      LEFT JOIN opslag pe ON pe.t = 'assertion' AND v.art = 'paastand' AND pe.i = v.ei AND pe.ev = v.ev
      -- Er posten objektet? Er forholdet flyttet til posten efter linjen, passer ingen ende: så gælder enden nu, ellers typen.
     CROSS JOIN LATERAL (SELECT CASE WHEN lower(m.s->>'subjekt_type') = p_type AND (m.s->>'subjekt_id')::bigint = p_id THEN false
                                     WHEN lower(m.s->>'objekt_type') = p_type AND (m.s->>'objekt_id')::bigint = p_id THEN true
                                     WHEN lower(m.nu->>'subjekt_type') = p_type AND (m.nu->>'subjekt_id')::bigint = p_id THEN false
                                     WHEN lower(m.nu->>'objekt_type') = p_type AND (m.nu->>'objekt_id')::bigint = p_id THEN true
                                     ELSE lower(m.s->>'objekt_type') = p_type AND lower(m.s->>'subjekt_type') <> p_type END AS objekt) er
  ), partner_nu AS (
    SELECT m.ev, fm.person_id AS i FROM medlem m JOIN public.family_member fm ON fm.family_id = m.fam WHERE fm.rolle = 'partner' AND fm.person_id <> m.pers
  ), partner AS MATERIALIZED (
    SELECT coalesce(d.ev, pn.ev) AS ev, coalesce(d.i2, pn.i) AS i
      FROM (SELECT x.ev, x.i2, x.uroert, x.s IS NOT NULL AS med FROM dengang x WHERE x.t = 'family_member') d
      FULL JOIN partner_nu pn ON pn.ev = d.ev AND pn.i = d.i2
     WHERE d.med OR (d.uroert IS NOT FALSE AND pn.i IS NOT NULL)
  ), levende_paastand AS MATERIALIZED (
    -- Bekræftelsen: påstandens tekst, rækkens navn og ordene for typer og roller, som de står i de levende rækker nu.
    SELECT a.id, nullif(btrim(a.vaerdi_tekst), '') AS tekst FROM public.assertion a
     WHERE a.id = ANY (ARRAY(SELECT (x.billede->>'id')::bigint FROM laest l CROSS JOIN LATERAL (VALUES (l.fp), (l.ep)) x(billede) WHERE l.tekst_ok))
  ), levende_navn AS MATERIALIZED (
    SELECT q.tab, q.id, CASE WHEN q.tab = 'place_navneform' THEN n.navneform ELSE private.historik_navn(q.tab, q.id) END AS navn
      FROM (SELECT DISTINCT l.tab, l.id FROM laest l WHERE l.art = 'navn') q
      LEFT JOIN public.place_navneform n ON q.tab = 'place_navneform' AND n.id = q.id
  ), kendt_ord AS MATERIALIZED (
    -- Typer og roller, der må vises: ordlisten, appens og importens egne ord, og en rolle, som en levende påstand om et forhold har
    -- (bogens embeder). Alt andet kan være fritekst: basen begrænser ikke faktatype og rolle.
    SELECT v.scheme AS felt, v.code AS ord FROM public.vocab v WHERE v.scheme IN ('faktatype','rolle')
    UNION
    SELECT e.felt, e.ord FROM (VALUES ('faktatype', 'navn'), ('faktatype', 'tilnavn'), ('faktatype', 'titel'), ('faktatype', 'dekoration'),
      ('faktatype', 'dødsårsag'), ('faktatype', 'klosterindgang'), ('faktatype', 'vielse'), ('faktatype', 'skilsmisse'), ('faktatype', 'erhverv'),
      ('faktatype', 'embede'), ('faktatype', 'uddannelse'), ('faktatype', 'bopæl'), ('faktatype', 'konfirmation'), ('faktatype', 'licens'),
      ('faktatype', 'kildehenvisning'), ('faktatype', 'gengivelsestilladelse'),
      ('rolle', 'ejer'), ('rolle', 'medlem'), ('rolle', 'deltager'), ('rolle', 'afbildet'), ('rolle', 'hører_under'), ('rolle', 'sammenlagt_i'),
      ('rolle', 'gren_af'), ('rolle', 'samme_som'), ('rolle', 'partner'), ('rolle', 'barn'), ('rolle', 'adopteret_barn'), ('rolle', 'plejebarn'),
      ('rolle', 'stedbarn'), ('erhvervelsesmaade', 'født/arvet'), ('erhvervelsesmaade', 'tildelt'), ('erhvervelsesmaade', 'knyttet_til_ejendom'),
      ('type', 'vielse'), ('type', 'partnerskab'), ('type', 'ugift union')) e(felt, ord)
    UNION
    SELECT 'rolle', a.vaerdi_tekst FROM public.assertion a
     WHERE a.target_type = 'relation' AND a.vaerdi_tekst = ANY (ARRAY(SELECT o.ord FROM laest l CROSS JOIN LATERAL (VALUES (l.om), (l.fx), (l.ex)) o(ord)
                                                                       WHERE l.slags = 'relation' AND o.ord IS NOT NULL))
  ), bekraeftet AS MATERIALIZED (
    -- fv/ev_tekst: påstandens tekst; fx/ex: linjens egen værdi. skjult: mindst én tekst er ikke bekræftet; om_skjult: typen er det ikke.
    SELECT l.cs, l.rn, l.antal, l.ev, l.slags, l.op, l.felt, l.art, l.ft, l.fi, l.et, l.ei, l.tab, l.fp, l.ep, l.tekst_ok, l.pt, l.pi,
           ko.ord AS om, l.om IS NOT NULL AND ko.ord IS NULL AS om_skjult,
           CASE WHEN l.art NOT IN ('navn','kode') OR l.fx = ln.navn OR kf.ord IS NOT NULL THEN l.fx END AS fx,
           CASE WHEN l.art NOT IN ('navn','kode') OR l.ex = ln.navn OR ke.ord IS NOT NULL THEN l.ex END AS ex,
           CASE WHEN t.f = lf.tekst THEN t.f END AS fv, CASE WHEN t.e = le.tekst THEN t.e END AS ev_tekst,
           (t.f IS NOT NULL AND t.f IS DISTINCT FROM lf.tekst) OR (t.e IS NOT NULL AND t.e IS DISTINCT FROM le.tekst)
             OR (l.art IN ('navn','kode') AND ((l.fx IS NOT NULL AND l.fx IS DISTINCT FROM ln.navn AND kf.ord IS NULL)
                                            OR (l.ex IS NOT NULL AND l.ex IS DISTINCT FROM ln.navn AND ke.ord IS NULL))) AS skjult
      FROM laest l
     CROSS JOIN LATERAL (SELECT CASE WHEN l.tekst_ok THEN nullif(btrim(l.fp->>'vaerdi_tekst'), '') END AS f,
                                CASE WHEN l.tekst_ok THEN nullif(btrim(l.ep->>'vaerdi_tekst'), '') END AS e) t
      LEFT JOIN levende_paastand lf ON lf.id = (l.fp->>'id')::bigint
      LEFT JOIN levende_paastand le ON le.id = (l.ep->>'id')::bigint
      LEFT JOIN levende_navn ln ON l.art = 'navn' AND ln.tab = l.tab AND ln.id = l.id
      LEFT JOIN kendt_ord ko ON ko.felt = CASE WHEN l.tab = 'fact' OR l.slags = 'oplysning' THEN 'faktatype' ELSE 'rolle' END AND ko.ord = l.om
      LEFT JOIN kendt_ord kf ON l.art = 'kode' AND kf.felt = l.felt AND kf.ord = l.fx
      LEFT JOIN kendt_ord ke ON l.art = 'kode' AND ke.felt = l.felt AND ke.ord = l.ex
  ), dateret AS (
    SELECT l.*, private.historik_dato((l.fp->>'date_min')::date, (l.fp->>'date_max')::date, l.fp->>'date_qualifier') AS fd,
           private.historik_dato((l.ep->>'date_min')::date, (l.ep->>'date_max')::date, l.ep->>'date_qualifier') AS ed
      FROM bekraeftet l
  ), udfyldt AS (
    SELECT l.cs, l.rn, l.antal, l.ev, l.slags, l.op, l.om, l.pt, l.pi, l.skjult,
           -- Linjens felt er selv typen eller rollen, og den er ikke bekræftet.
           l.om_skjult AND (l.felt IS NULL AND l.art <> 'paastandsdato' OR l.art = 'post' AND l.tab IN ('fact','relation')) AS felt_skjult,
           coalesce(l.felt, CASE WHEN l.tekst_ok OR l.art IN ('paastand','post') THEN l.om WHEN l.art = 'paastandsdato' THEN 'dato' ELSE 'tekst' END) AS felt,
           CASE WHEN l.art IN ('vaerdi','navn','kode') THEN l.fx
                WHEN l.art IN ('paastand','paastandsdato') OR (l.art = 'paastandstekst' AND l.tekst_ok) THEN coalesce(l.fv || coalesce(' (' || l.fd || ')', ''), l.fd) END AS f,
           CASE WHEN l.art IN ('vaerdi','navn','kode') THEN l.ex
                WHEN l.art IN ('paastand','paastandsdato') OR (l.art = 'paastandstekst' AND l.tekst_ok) THEN coalesce(l.ev_tekst || coalesce(' (' || l.ed || ')', ''), l.ed) END AS e,
           CASE l.art WHEN 'post' THEN l.ft WHEN 'paastand' THEN lower(l.fp->>'objekt_type') END AS ft,
           CASE l.art WHEN 'post' THEN l.fi WHEN 'paastand' THEN (l.fp->>'objekt_id')::bigint END AS fi,
           CASE l.art WHEN 'post' THEN l.et WHEN 'paastand' THEN lower(l.ep->>'objekt_type') END AS et,
           CASE l.art WHEN 'post' THEN l.ei WHEN 'paastand' THEN (l.ep->>'objekt_id')::bigint END AS ei
      FROM dateret l
  ), vaerdi AS MATERIALIZED (
    -- »tekst ændret«: feltet må ikke vises, eller en tekst er skjult, og der er hverken en anden værdi eller et objekt at vise.
    SELECT u.cs, u.rn, u.antal, u.ev, u.slags, u.op, u.om, u.pt, u.pi, CASE WHEN x.kun_tekst THEN 'tekst' ELSE u.felt END AS felt,
           CASE WHEN NOT x.kun_tekst THEN u.f END AS f, CASE WHEN NOT x.kun_tekst THEN u.e END AS e,
           CASE WHEN NOT x.kun_tekst THEN u.ft END AS ft, CASE WHEN NOT x.kun_tekst THEN u.fi END AS fi,
           CASE WHEN NOT x.kun_tekst THEN u.et END AS et, CASE WHEN NOT x.kun_tekst THEN u.ei END AS ei
      FROM udfyldt u
     CROSS JOIN LATERAL (SELECT u.felt_skjult OR (u.skjult AND u.f IS NULL AND u.e IS NULL AND u.fi IS NULL AND u.ei IS NULL) AS kun_tekst) x
  ), post_id AS (
    SELECT v.ft AS t, v.fi AS i FROM vaerdi v WHERE v.ft IS NOT NULL AND v.fi IS NOT NULL
    UNION
    SELECT v.et, v.ei FROM vaerdi v WHERE v.et IS NOT NULL AND v.ei IS NOT NULL
    UNION
    SELECT v.pt, v.pi FROM vaerdi v WHERE v.pt IS NOT NULL AND v.pi IS NOT NULL
    UNION
    SELECT 'person', p.i FROM partner p
  ), post_navn AS MATERIALIZED (
    -- En ukendt type er ikke bevis for, at posten er slettet: den giver intet navn.
    SELECT p.t, p.i, coalesce(private.historik_navn(p.t, p.i), CASE
             WHEN p.t IN ('person','estate','family','organisation','place','source','coat_of_arms','media','lineage','slaegt')
               THEN CASE WHEN NOT private.historik_post_findes(p.t, p.i) THEN 'en slettet post' END
             WHEN p.t = 'historical_event' AND NOT EXISTS (SELECT 1 FROM public.historical_event x WHERE x.id = p.i) THEN 'en slettet post' END) AS navn
      FROM post_id p
  ), partner_navn AS (
    SELECT p.ev, string_agg(DISTINCT n.navn COLLATE "C", ' og ' ORDER BY n.navn COLLATE "C") AS navn FROM partner p JOIN post_navn n ON n.t = 'person' AND n.i = p.i GROUP BY p.ev
  )
  SELECT v.cs, jsonb_agg(jsonb_build_object('slags', v.slags, 'op', v.op, 'om', v.om, 'modpart', coalesce(nm.navn, pa.navn), 'felt', v.felt,
                                            'foer', coalesce(v.f, nf.navn), 'efter', coalesce(v.e, ne.navn)) ORDER BY v.rn), max(v.antal)
    FROM vaerdi v
    LEFT JOIN post_navn nf ON nf.t = v.ft AND nf.i = v.fi
    LEFT JOIN post_navn ne ON ne.t = v.et AND ne.i = v.ei
    LEFT JOIN post_navn nm ON nm.t = v.pt AND nm.i = v.pi
    LEFT JOIN partner_navn pa ON pa.ev = v.ev
   GROUP BY v.cs;
END $$;

CREATE OR REPLACE FUNCTION private.historik_handling_regel()
RETURNS TABLE(prioritet int, handling text, operation text, tabeller text[], kraever text, hovedtabel text, maks int)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $$
BEGIN
  RETURN QUERY
  -- Delte operationer (hændelserne afgør, hvilken handling det var) og handlinger med mere end én række.
  SELECT v.p, v.h, v.o, v.t, v.k, v.ht, v.m FROM (VALUES
    (1, 'sted_sammenlaeg', 'steder', ARRAY['place','place_navneform','fact','fact_stedform','estate'], 'place:DELETE', 'place:DELETE', 1),
    (2, 'sted_opret', 'steder', ARRAY['place'], 'place:INSERT', 'place', 1),
    -- Ét kald flytter op til 200 fakta til ét sted. Står de der allerede, kobles de kun til én navneform på det.
    (3, 'sted_flyt_fakta', 'steder', ARRAY['fact','fact_stedform','place_navneform','relativ_henvisning'], 'fact:UPDATE', 'fact.sted', 1),
    (3, 'sted_flyt_fakta', 'steder', ARRAY['fact_stedform','place_navneform'], 'fact_stedform:INSERT', 'fact_stedform.navneform', 1),
    (3, 'sted_flyt_fakta', 'steder', ARRAY['fact_stedform','place_navneform'], 'fact_stedform:UPDATE', 'fact_stedform.navneform', 1),
    (4, 'sted_navneform_detalje', 'steder', ARRAY['place_navneform'], NULL, 'place_navneform', 1),
    (5, 'sted_ret', 'steder', ARRAY['place','place_navneform'], 'place:UPDATE', 'place', 1),
    (1, 'kort_placer_gods', 'kortredaktoer', ARRAY['place','estate'], 'place:INSERT', 'place', 1),
    (2, 'kort_placer_sted', 'kortredaktoer', ARRAY['place'], 'place:UPDATE', 'place', 1),
    -- Mediets egen række logges kun, når status eller flag ændres; ellers er sættet op til tre oplysninger (licens,
    -- kildehenvisning og gengivelsestilladelse).
    (1, 'red_set_media_rettigheder', 'red_set_media_rettigheder', ARRAY['media','fact','assertion','citation','conclusion'], 'media:UPDATE', 'media', 1),
    (2, 'red_set_media_rettigheder', 'red_set_media_rettigheder', ARRAY['fact','assertion','citation','conclusion'], NULL, 'assertion', 3),
    -- Sletningen skrev også på en fortælling (databasens kaskade, #784). kraever: er sletningen selv fjernet fra loggen ved en
    -- fuld personsletning, er resten ikke en handling.
    (2, 'red_slet_relation', 'red_slet_relation', ARRAY['relation','assertion','citation','conclusion','note','story'], 'relation:DELETE', 'relation', 1),
    (2, 'red_fjern_samme_som', 'red_fjern_samme_som', ARRAY['relation','assertion','citation','conclusion','note','story'], 'relation:DELETE', 'relation', 1),
    (2, 'red_fjern_ikke_samme_som', 'red_fjern_ikke_samme_som', ARRAY['relation','assertion','citation','conclusion','note','story'], 'relation:DELETE', 'relation', 1),
    (2, 'red_slet_medierelation_uden_evidens', 'red_slet_medierelation_uden_evidens', ARRAY['relation','story'], 'relation:DELETE', 'relation', 1),
    (2, 'red_saet_vaaben', 'red_saet_vaaben', ARRAY['relation','story'], 'relation:DELETE', 'relation.subjekt', 1),
    (2, 'red_slet_story', 'red_slet_story', ARRAY['story','story_kilde'], 'story:DELETE', 'story', 1)
  ) v(p, h, o, t, k, ht, m)
  UNION ALL
  -- Resten har hver sin operation, og handlingen hedder det samme.
  SELECT 1, v.o, v.o, v.t, NULL, v.ht, v.m FROM (VALUES
    -- oplysninger
    -- Loftet tæller den nye påstand: en erstatning sletter også den gamle.
    ('red_edit_oplysning', ARRAY['assertion','citation','conclusion'], 'assertion:INSERT', 1),
    ('red_tilfoej_oplysning', ARRAY['assertion','citation'], 'assertion', 1),
    ('red_set_konklusion', ARRAY['conclusion'], 'conclusion', 1),
    ('red_slet_oplysning', ARRAY['assertion','citation','conclusion'], 'assertion', 1),
    ('red_tilbagetraek_fakta', ARRAY['conclusion'], 'conclusion', 1),
    ('red_upsert_fakta', ARRAY['fact','assertion','citation','conclusion'], 'assertion', 1),
    ('red_opret_fakta', ARRAY['fact','assertion','citation','conclusion'], 'assertion', 1),
    ('red_ret_ocr_paastand', ARRAY['assertion'], 'assertion', 1),
    ('red_ret_ocr_felt', ARRAY['import_korrektion','assertion','person'], 'import_korrektion', 1),
    -- personen selv, feedet og hændelserne
    ('red_set_koen', ARRAY['person'], 'person', 1),
    ('red_set_levende', ARRAY['person'], 'person', 1),
    ('red_set_privat', ARRAY['person'], 'person', 1),
    ('red_set_feed_pin', ARRAY['feed_pin'], 'feed_pin', 1),
    ('red_fjern_feed_pin', ARRAY['feed_pin'], 'feed_pin', 1),
    ('red_set_haendelse_status', ARRAY['haendelse'], 'haendelse', 1),
    -- relationer og ejerforhold
    ('red_relation', ARRAY['relation'], 'relation', 1),
    ('red_tilfoej_relation', ARRAY['relation'], 'relation', 1),
    ('red_slet_relation', ARRAY['relation','assertion','citation','conclusion','note'], 'relation', 1),
    ('red_tilfoej_ejerforhold', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1),
    ('red_tilfoej_embede', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1),
    ('red_ret_embede', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1),
    ('red_kopier_ejerforhold', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1),
    ('red_ret_ejerforhold', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1),
    ('red_hoerer_under', ARRAY['relation','assertion','citation','conclusion'], 'relation', 1),
    -- steder: sletning af et ubrugt sted (#746); kun ét sted pr. kald
    ('red_slet_sted', ARRAY['place','place_navneform','relativ_henvisning'], 'place:DELETE', 1),
    -- godser, kilder og nye personer
    ('red_saet_estate', ARRAY['estate','citation'], 'estate', 1),
    ('red_sammenlaeg_estate', ARRAY['relation','citation','estate'], 'relation:INSERT', 1),
    ('red_opret_estate', ARRAY['estate'], 'estate', 1),
    ('red_opret_kilde', ARRAY['source'], 'source', 1),
    ('red_opret_person', ARRAY['person','fact','assertion','citation','conclusion'], 'person', 1),
    -- familier
    ('red_opret_union', ARRAY['family','family_member'], 'family', 1),
    ('red_tilfoej_barn', ARRAY['family_member','fact','assertion','citation','conclusion'], 'family_member', 1),
    ('red_tilfoej_partner', ARRAY['family_member'], 'family_member', 1),
    -- Ét kald sletter barnets gamle link og opretter det nye.
    ('red_flyt_barn', ARRAY['family_member','fact','assertion','citation','conclusion'], 'family_member', 2),
    ('red_slet_familie_link', ARRAY['family_member','conclusion'], 'family_member', 1),
    ('red_set_familie_ordinal', ARRAY['family_member'], 'family_member', 1),
    ('red_set_familie_type', ARRAY['family'], 'family', 1),
    ('red_set_familie_konfidens', ARRAY['family_member'], 'family_member', 1),
    ('red_vaelg_foraeldre', ARRAY['family_member','conclusion'], 'conclusion', 1),
    ('red_tilfoej_foraeldre_paastand', ARRAY['family_member','fact','assertion','citation','conclusion'], 'assertion', 1),
    -- samme person
    ('red_samme_som', ARRAY['relation','assertion','conclusion'], 'relation', 1),
    ('red_ikke_samme_som', ARRAY['relation','assertion','conclusion'], 'relation', 1),
    ('red_fjern_samme_som', ARRAY['relation','assertion','citation','conclusion','note'], 'relation', 1),
    ('red_fjern_ikke_samme_som', ARRAY['relation','assertion','citation','conclusion','note'], 'relation', 1),
    -- fortællinger og tekst
    ('red_opret_story', ARRAY['story'], 'story', 1),
    ('red_rediger_story', ARRAY['story'], 'story', 1),
    ('red_slet_story', ARRAY['story'], 'story', 1),
    ('red_set_story_status', ARRAY['story'], 'story', 1),
    ('red_set_story_kilder', ARRAY['story_kilde'], 'story_kilde.story', 1),
    ('red_upsert_narrativ', ARRAY['narrative'], 'narrative', 1),
    -- billeder og våben
    ('red_saet_portraet', ARRAY['relation'], 'relation.subjekt', 1),
    ('red_saet_vaaben', ARRAY['relation'], 'relation.subjekt', 1),
    ('red_saet_vaabenmaerke', ARRAY['relation'], 'relation.objekt', 1),
    ('red_opdater_media', ARRAY['media'], 'media', 1),
    ('red_fjern_media', ARRAY['media'], 'media', 1),
    ('red_genopret_media', ARRAY['media'], 'media', 1),
    ('red_erstat_media_fil', ARRAY['media'], 'media', 1),
    ('red_upload_media', ARRAY['media','relation'], 'media', 1),
    ('red_bekraeft_media_upload', ARRAY['media'], 'media', 1),
    ('red_udrens_media', ARRAY['media'], 'media', 1),
    ('red_slet_medierelation_uden_evidens', ARRAY['relation'], 'relation', 1),
    -- publicering af personer
    ('red_publicer_personer', ARRAY['person'], NULL, NULL),
    ('red_publicer_udgave', ARRAY['person'], NULL, NULL)
  ) v(o, t, ht, m);
END $$;

CREATE OR REPLACE FUNCTION private.navn_i_log_navne(p_person_id bigint)
RETURNS TABLE(fulde text[], korte text[], renset boolean) LANGUAGE sql STABLE SET search_path = pg_catalog, public, private SET jit = off AS $navn_i_log$
  WITH navnefakta AS (
    SELECT f.id::text AS id, f.faktatype FROM public.fact f
     WHERE f.subjekt_type = 'person' AND f.subjekt_id = p_person_id AND f.faktatype IN ('navn', 'fødenavn')
    UNION
    SELECT ce.row_pk->>'id', v.j->>'faktatype' FROM public.change_event ce CROSS JOIN LATERAL (VALUES (ce.foer), (ce.efter)) v(j)
     WHERE ce.tabel = 'fact' AND v.j->>'subjekt_type' = 'person' AND v.j->>'subjekt_id' = p_person_id::text
       AND v.j->>'faktatype' IN ('navn', 'fødenavn')
  ), raa AS (
    SELECT 'navn' AS slags, p.visning_navn AS navn FROM public.person p WHERE p.id = p_person_id
    UNION ALL
    SELECT n.faktatype, a.vaerdi_tekst FROM public.assertion a JOIN navnefakta n ON a.target_type = 'fact' AND a.target_id::text = n.id
    UNION ALL
    SELECT n.faktatype, v.j->>'vaerdi_tekst' FROM public.change_event ce CROSS JOIN LATERAL (VALUES (ce.foer), (ce.efter)) v(j)
      JOIN navnefakta n ON v.j->>'target_type' = 'fact' AND v.j->>'target_id' = n.id
     WHERE ce.tabel = 'assertion'
  ), rene AS (
    -- En renset tekst (#783 trin 2) er ikke et navn.
    SELECT DISTINCT slags, btrim(regexp_replace(navn, '\s+', ' ', 'g')) AS navn FROM raa WHERE navn ~ '\S' AND strpos(navn, '[tekst fjernet]') = 0
  ), linje AS (
    SELECT btrim(regexp_replace(p.visning_efternavn, '\s+', ' ', 'g')) AS navn FROM public.person p
     WHERE p.id = p_person_id AND p.visning_efternavn ~ '\S'
  ), delt AS (
    -- fornavne + efternavn. Har linjen et slægtsnavn, som navnet ikke ender på, er hele navnet fornavne; ellers er sidste ord efternavnet.
    SELECT n.navn AS fornavne, l.navn AS efternavn FROM rene n JOIN linje l ON NOT right(lower(' ' || n.navn), length(l.navn) + 1) = lower(' ' || l.navn)
     WHERE n.slags = 'navn'
    UNION
    SELECT regexp_replace(n.navn, ' [^ ]+$', ''), split_part(n.navn, ' ', -1) FROM rene n
     WHERE n.slags = 'navn' AND n.navn LIKE '% %'
       AND NOT EXISTS (SELECT 1 FROM linje l WHERE NOT right(lower(' ' || n.navn), length(l.navn) + 1) = lower(' ' || l.navn))
  ), alle AS (
    SELECT fornavne, efternavn FROM delt
    UNION
    SELECT d.fornavne, n.navn FROM (SELECT fornavne FROM delt UNION SELECT navn FROM rene WHERE slags = 'navn' AND navn NOT LIKE '% %') d
      JOIN rene n ON n.slags = 'fødenavn'
    UNION
    -- Bogens slægtsnavn kan være på flere ord (»von …«): alle begyndelser af navnet på mindst to ord + fødenavnet.
    SELECT array_to_string(o.ord[1:k], ' '), n.navn FROM (SELECT string_to_array(navn, ' ') AS ord FROM rene WHERE slags = 'navn') o
      CROSS JOIN LATERAL generate_series(2, cardinality(o.ord) - 1) k JOIN rene n ON n.slags = 'fødenavn'
  ), som_staar AS (
    -- Navne, som de står: et tidligere navn eller et giftenavn kan have et andet slægtsnavn end linjens. Er sidste ord en andens fornavn,
    -- er navnet nok kun fornavne; det søges så kun, når der ikke er et slægtsnavn fra linjen. Altid et muligt fund.
    SELECT n.navn FROM rene n CROSS JOIN LATERAL (SELECT EXISTS (SELECT 1 FROM public.person a
        WHERE lower(split_part(a.visning_navn, ' ', 1)) = lower(split_part(n.navn, ' ', -1))
          AND (a.visning_navn LIKE '% %' OR a.visning_efternavn IS NOT NULL)) AS kun_fornavne) x
     WHERE n.slags = 'navn' AND n.navn LIKE '% %' AND CASE WHEN x.kun_fornavne THEN NOT EXISTS (SELECT 1 FROM linje)
       ELSE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id = p_person_id
         AND btrim(regexp_replace(coalesce(p.visning_fuldt_navn, p.visning_navn), '\s+', ' ', 'g')) = n.navn) END
  ), kort AS (
    -- Første fornavn + hver slutning af navnet. Så er slægtsnavnet med, uanset hvor mange ord det er på (»von …«).
    SELECT o.ord[1] || ' ' || array_to_string(o.ord[k:], ' ') AS navn
      FROM (SELECT string_to_array(fornavne || ' ' || efternavn, ' ') AS ord FROM alle UNION SELECT string_to_array(navn, ' ') FROM som_staar) o
      CROSS JOIN LATERAL generate_series(2, cardinality(o.ord)) k
  ), fuld AS (
    -- Kun det nuværende fulde navn er et sikkert fund.
    SELECT btrim(regexp_replace(coalesce(p.visning_fuldt_navn, p.visning_navn), '\s+', ' ', 'g')) AS navn FROM public.person p WHERE p.id = p_person_id
    INTERSECT SELECT fornavne || ' ' || efternavn FROM alle
    EXCEPT SELECT navn FROM som_staar)
  SELECT ARRAY(SELECT navn FROM fuld ORDER BY navn COLLATE "C"),
         ARRAY(SELECT navn FROM kort EXCEPT SELECT navn FROM fuld ORDER BY 1),
         EXISTS (SELECT 1 FROM raa WHERE strpos(navn, '[tekst fjernet]') > 0);
$navn_i_log$;

CREATE OR REPLACE FUNCTION private.bogtekst_soegenavne(p_person_id bigint, p_personaer uuid[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_soegenavne$
  WITH oplysning AS MATERIALIZED (SELECT f.faktatype,a.vaerdi_tekst AS tekst,a.date_min,a.date_max FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
      WHERE f.subjekt_type='person' AND f.subjekt_id=p_person_id AND f.faktatype IN ('navn','tilnavn','fødenavn','adelsnavn','fødsel')),
  profil AS (SELECT * FROM public.person WHERE id=p_person_id),
  foed AS (SELECT tekst FROM oplysning WHERE faktatype IN ('fødenavn','adelsnavn')
      UNION SELECT v#>>'{}' FROM private.interpretation i CROSS JOIN LATERAL jsonb_path_query(i.value,'strict $.** ? (@.type() == "string")') v WHERE i.source_persona_id=ANY(p_personaer) AND i.predicate='person.birth_name'),
  navne AS MATERIALIZED (SELECT navn AS tekst FROM private.bogtekst_personanavne(p_personaer) UNION SELECT tekst FROM oplysning WHERE faktatype<>'fødsel' UNION SELECT unnest(ARRAY[visning_navn,visning_fuldt_navn,visning_efternavn]) FROM profil),
  -- »Malurthøj, Zaxaria« begynder ikke med et fornavn; derfor kun det før kommaet, og kun ord med endnu et navn efter sig (også »Zo Å. Malurthøj«).
  egne AS MATERIALIZED (SELECT ord,foerste FROM (SELECT o.*,max(o.nr) FILTER (WHERE o.slags='navn') OVER (PARTITION BY n.tekst) AS sidste FROM (SELECT DISTINCT split_part(tekst,',',1) AS tekst FROM navne) n
      CROSS JOIN LATERAL private.bogtekst_navneord(ARRAY[n.tekst]) WITH ORDINALITY o(ord,slags,sammen,foerste,nr)) o WHERE o.slags='navn' AND o.nr<o.sidste),
  slaegt AS (SELECT o.ord FROM private.bogtekst_navneord(ARRAY(SELECT navn FROM public.slaegt UNION SELECT slaegtsnavn FROM public.lineage UNION SELECT visning_efternavn FROM profil)) o WHERE o.slags='navn' AND o.ord NOT IN (SELECT ord FROM egne WHERE foerste)
      UNION SELECT o.ord FROM private.bogtekst_navneord(ARRAY(SELECT tekst FROM foed)) o WHERE o.slags='navn' AND o.ord NOT IN (SELECT ord FROM egne)),
  ord AS MATERIALIZED (SELECT DISTINCT o.ord,o.slags,o.sammen FROM private.bogtekst_navneord(ARRAY(SELECT tekst FROM navne)) o WHERE o.slags<>'smaat'),
  aar AS (SELECT extract(year FROM date_min)::int::text AS aar FROM oplysning WHERE faktatype='fødsel' AND extract(year FROM date_min)=extract(year FROM date_max)
      UNION SELECT m[1] FROM (SELECT visning_foedt AS tekst FROM profil UNION SELECT i.value::text FROM private.interpretation i WHERE i.source_persona_id=ANY(p_personaer) AND i.predicate='person.birth') t CROSS JOIN LATERAL regexp_matches(t.tekst,'(?<![0-9])(1[0-9]{3}|20[0-9]{2})(?![0-9])','g') m)
  SELECT jsonb_build_object('fornavne',coalesce((SELECT jsonb_agg(DISTINCT ord) FROM ord WHERE slags='navn' AND ord NOT IN (SELECT ord FROM slaegt)),'[]'),
    'slaegtsnavne',coalesce((SELECT jsonb_agg(DISTINCT ord) FROM ord WHERE slags='navn' AND ord IN (SELECT ord FROM slaegt)),'[]'),
    'sammensatte',coalesce((SELECT jsonb_agg(DISTINCT sammen) FROM ord WHERE sammen IS NOT NULL AND ord NOT IN (SELECT ord FROM slaegt) AND substr(sammen,char_length(ord)+1) NOT IN (SELECT ord FROM slaegt)),'[]'),
    'foedselsaar',coalesce((SELECT jsonb_agg(DISTINCT aar) FROM aar),'[]'),
    'ikke_soegt',coalesce((SELECT jsonb_agg(DISTINCT ord) FROM ord WHERE slags='forkortet'),'[]'))
$bogtekst_soegenavne$;

DROP FUNCTION IF EXISTS public.red_tilfoej_navneform(bigint,text,bigint,text);
DROP FUNCTION IF EXISTS private.regen_navneform(bigint);
DROP FUNCTION IF EXISTS private.person_slaegtsnavn(bigint);
DROP FUNCTION IF EXISTS private.slaegtsnavn_i_navn(text,text[]);

DO $nf_genberegn$
DECLARE v_id bigint;
BEGIN
  FOR v_id IN SELECT p.id FROM public.person p JOIN (
      SELECT p.id, CASE WHEN n.antal = 1 AND p.visning_navn IS NOT NULL AND NOT public.slaegtsnavn_suffiks_match(p.visning_navn, n.navn) THEN n.navn END AS efternavn
        FROM public.person p CROSS JOIN LATERAL (
          SELECT count(DISTINCT s.v) AS antal, min(s.v) AS navn
            FROM (SELECT l.id FROM public.person_external_id e JOIN public.lineage l ON l.source_id = e.source_id AND l.kode = e.linje WHERE e.person_id = p.id
                  UNION SELECT m.lineage_id FROM public.person_lineage_membership m WHERE m.person_id = p.id AND m.role = 'member') x
            CROSS JOIN LATERAL (SELECT public.lineage_effective_slaegtsnavn(x.id) AS v) s) n) r USING (id)
     WHERE p.visning_efternavn IS DISTINCT FROM r.efternavn ORDER BY p.id LOOP
    PERFORM public.regen_person_visning(v_id);
  END LOOP;
END $nf_genberegn$;
NOTIFY pgrst, 'reload schema';
