-- LÆSENDE FØR-KONTROL før blokken tillaeg-binding (db-migrations.sql, #883 opgave 2 og 3). Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer)
-- og lige før blokken i samme transaktion. Læser kun kataloget, reglerne og to antal. Fejler med ERRCODE 55000 og en kode:
--   TB_FOER_FORGAENGER  blokkene tillaeg-status og klassisk-import er ikke i basen; blokken er kun prøvet efter dem
--   TB_FOER_FINDES      blokken er allerede lagt på, helt eller delvist
--   TB_FOER_AFVIGER     en funktion, blokken erstatter, mangler eller er ikke den i prods SQL (md5 af prosrc), så tilbagerulningen ville sætte noget andet tilbage
\set ON_ERROR_STOP on
DO $tb_foer$
DECLARE v text;
BEGIN
  IF to_regprocedure('private.tillaeg_tilstand(jsonb,uuid)') IS NULL OR to_regprocedure('private.kildens_vielsesform(bigint)') IS NULL THEN
    RAISE EXCEPTION 'TB_FOER_FORGAENGER: blokkene tillaeg-status og klassisk-import skal lægges på først' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace IN ('public'::regnamespace, 'private'::regnamespace)
               AND proname IN ('tillaeg_har_ordtegn', 'tillaeg_deler_ord', 'tillaeg_udsnit', 'date_span_matches', 'family_event_binding_ok'))
     OR EXISTS (SELECT 1 FROM private.interpretation_promotion_rule_line WHERE rule_key IN ('person-occupation-v1', 'event-marriage-v1', 'event-divorce-v1'))
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'private.interpretation_promotion_rule'::regclass
                  AND conname = 'interpretation_promotion_rule_mode_check' AND strpos(pg_get_constraintdef(oid), 'family_event') > 0) THEN
    RAISE EXCEPTION 'TB_FOER_FINDES: blokken er allerede lagt på, helt eller delvist' USING ERRCODE = '55000';
  END IF;
  SELECT string_agg(b.sig, ', ' ORDER BY b.sig) INTO v FROM (VALUES
    ('private.binding_value_matches(text,jsonb,text,text)', 'ed0340a723a5a17600e7e18a1776c792'),
    ('private.assertion_binding_current(uuid)', '460d531c390b9279ec1a227ca00a1858'),
    ('private.validate_interpretation_promotion_rule_predicate()', 'e5f0324b4d8fbe33ebe904e65f6e43e9'),
    ('private.add_interpretation_promotion_rule_version(text,text,text,text,text,text,boolean,boolean,boolean,text,text)', 'b171bd615c43ba246186186510c84f70'),
    ('private.validate_interpretation_promotion_items(jsonb,boolean)', '40f19d5cd7ae0ad051c53119bd17e51b'),
    ('public.public_person_facts(bigint[])', '80168d6400ef5c65adf0664fa8fcae7b')) AS b(sig, krop)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig) WHERE md5(p.prosrc) IS DISTINCT FROM b.krop;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TB_FOER_AFVIGER: %', v USING ERRCODE = '55000'; END IF;
END
$tb_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: det, blokken erstatter, er prods, og blokken er der ikke' AS resultat;
