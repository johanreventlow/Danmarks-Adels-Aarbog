-- #564 datogrænser: FORTRYD blokken `datograenser-564` (db-migrations.sql). Genskaber prods to funktioner, som de var
-- før blokken, dvs. ved SQL-basen 65c97c27 (prod efter §70). Afprøvet af tests/sql/test-datograenser-fortryd.sh (CI).
--
-- Kørsel: ÉN transaktion, kun på projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-02-datograenser-564-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- Bagefter: NOTIFY pgrst, 'reload schema' (signaturerne skifter), og verify-enheden `datograenser-564` skal være RØD igen
-- med »VERIFY_FAILED: datograenser-564: public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text) mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: blokken skal være deployet (begge nye signaturer). Ellers DATOGRAENSER_FORTRYD_IKKE_DEPLOYET (SQLSTATE
--      55000), og hele transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet (afprøvet).
--   3. DROP de to nye signaturer (red_edit_oplysning med 10 argumenter, red_opret_person med 12). Ingen CASCADE.
--   4. CREATE de gamle (red_edit_oplysning med 7 argumenter, red_opret_person med 6) med ACL som i 65c97c27: kun
--      authenticated (og ejeren); PUBLIC, anon og service_role intet.
-- Kroppene er trukket mekanisk med pg_get_functiondef fra en base bygget som prod (bootstrap + 65c97c27's schema.sql +
-- db-migrations.sql to gange + db-rls.sql). Deres md5(pg_get_functiondef) er målt lig prods (2/12, før blokken):
--   red_edit_oplysning(bigint,text,text,text,bigint,text,boolean)  c34f54d8833afe93301d637eaeef4f45
--   red_opret_person(text,text,boolean,text,text,text)  066a949ace252dcb7ff86d5cd015d5a4
-- Testen viser, at kataloget efter blok + fortryd er lig kataloget før blokken (inspect-catalog-parity.sql, ingen
-- undtagelser), og at de to md5-værdier er prods.
--
-- Data skrevet efter blokken bliver stående: påstande med grænser fra web. Efter fortrydelsen kopierer
-- red_edit_oplysning igen de gamle grænser, når datoteksten ændres (fejlen i #564), og »Opret person« gemmer igen
-- fødsel og død uden grænser.
-- Den nye web sender de nye parametre (p_date_min … ved redigering, p_foedt_date_min … ved »Opret person«); PostgREST
-- finder ingen funktion med dem efter fortrydelsen. Fortryd derfor kun sammen med en tilbagerulning af web (eller før
-- web-PR'en er merget), ellers fejler Redaktions gem af en dato og »Opret person« med en dato.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_564_vagt$
BEGIN
  IF to_regprocedure('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)') IS NULL
     OR to_regprocedure('public.red_opret_person(text,text,boolean,text,text,text,date,date,text,date,date,text)') IS NULL THEN
    RAISE EXCEPTION 'DATOGRAENSER_FORTRYD_IKKE_DEPLOYET: blokken datograenser-564 er ikke (helt) i basen — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_564_vagt$;
DROP FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text);
DROP FUNCTION public.red_opret_person(text,text,boolean,text,text,text,date,date,text,date,date,text);

-- 65c97c27: public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean)
CREATE OR REPLACE FUNCTION public.red_edit_oplysning(p_assertion_id bigint, p_vaerdi text, p_date_raw text DEFAULT NULL::text, p_kilde_fritekst text DEFAULT NULL::text, p_source_id bigint DEFAULT NULL::bigint, p_side_trykt text DEFAULT NULL::text, p_bogens_ord boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_old assertion; v_new bigint; v_cit bigint; v_k record;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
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
  PERFORM begin_change_set('red_edit_oplysning', format('Rettede oplysning %s', p_assertion_id), NULL, NULL);

  -- Review trin B (1d.1-03): date_certainty følger kun med, når datoteksten er uændret (web sender altid
  -- p_date_raw = værdien; rettes '147(5?)' til '1475', må 'uncertain' ikke arves). Kendt begrænsning: date_min/max
  -- kopieres også, når p_date_raw ændres (NULL betyder »åben« og kan ikke bruges som nulstilling; kræver parsede
  -- grænser fra web).
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst, date_min, date_max,
                        date_qualifier, date_raw, calendar, date_certainty, uforanderlig)
    VALUES (v_old.target_type, v_old.target_id,
            p_vaerdi, v_old.date_min, v_old.date_max, v_old.date_qualifier,
            coalesce(p_date_raw, v_old.date_raw), v_old.calendar,
            CASE WHEN p_date_raw IS NULL OR p_date_raw IS NOT DISTINCT FROM v_old.date_raw THEN v_old.date_certainty END,
            false)
    RETURNING id INTO v_new;

  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_new, v_k.source_id, v_k.side, v_k.citat_tekst, v_k.kvalitet)
    RETURNING id INTO v_cit;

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

  RETURN jsonb_build_object('ny_assertion_id', v_new, 'citation_id', v_cit);
END $function$
;
REVOKE ALL ON FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean) TO authenticated;

-- 65c97c27: public.red_opret_person(text,text,boolean,text,text,text)
CREATE OR REPLACE FUNCTION public.red_opret_person(p_navn text, p_koen text DEFAULT NULL::text, p_levende boolean DEFAULT false, p_foedt_raw text DEFAULT NULL::text, p_doed_raw text DEFAULT NULL::text, p_titel_raw text DEFAULT NULL::text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_id bigint;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM begin_change_set('red_opret_person', format('Oprettede person %s', p_navn), NULL, NULL);
  IF nullif(btrim(p_navn),'') IS NULL THEN RAISE EXCEPTION 'Navn er påkrævet'; END IF;
  IF p_koen IS NOT NULL AND p_koen NOT IN ('mand','kvinde','ukendt')
    THEN RAISE EXCEPTION 'Ugyldigt køn %', p_koen; END IF;
    INSERT INTO person(levende, privat, koen) VALUES (p_levende, true, p_koen) RETURNING id INTO v_id;
  PERFORM red_upsert_fakta('person', v_id, 'navn', p_navn);
  IF nullif(btrim(p_foedt_raw),'') IS NOT NULL THEN
    PERFORM red_upsert_fakta('person', v_id, 'fødsel', p_foedt_raw, p_date_raw => p_foedt_raw);
  END IF;
  IF nullif(btrim(p_doed_raw),'') IS NOT NULL THEN
    PERFORM red_upsert_fakta('person', v_id, 'død', p_doed_raw, p_date_raw => p_doed_raw);
  END IF;
  IF nullif(btrim(p_titel_raw),'') IS NOT NULL THEN
    PERFORM red_upsert_fakta('person', v_id, 'titel', p_titel_raw);
  END IF;
  RETURN v_id;
END $function$
;
REVOKE ALL ON FUNCTION public.red_opret_person(text,text,boolean,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_opret_person(text,text,boolean,text,text,text) TO authenticated;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
