-- #389 kildevælgeren: FORTRYD blokken `kildevaelger-389` (db-migrations.sql). Genskaber prods funktioner, som de var før
-- blokken, dvs. ved SQL-basen e1f642ce (prod efter §69). Afprøvet af tests/sql/test-kildevaelger-fortryd.sh (CI).
--
-- Kørsel: ÉN transaktion, kun på projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-01-kildevaelger-389-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion. Atomiciteten af `apply_migration` er set, ikke dokumenteret: rollback-sentinel-prøverne i
--   prod ved §64 og §68 (fejlen rullede alt tilbage) og changelog »Mediehåndtering fase 1+2 … (2026-07-20)«, hvor MCP-
--   forbindelsen faldt midt i et apply, og alt rullede tilbage. `apply_migration` er lukket kildekode; værnet mod
--   worst case er `list_migrations` + md5/ACL (docs/database-current-state.md, »Forhåndstjek«) før og efter prøven, og
--   efter selve kørslen `get_advisors`.
-- Prøve (rulles tilbage), samme vej: filen + sentinel-blokken fra docs/database-current-state.md (#389, »Fortrydelse«),
-- der skal fejle med KILDEVAELGER_FORTRYD_PROEVE_OK; bagefter er verify-enheden stadig grøn (afprøvet i testen).
-- Bagefter: NOTIFY pgrst, 'reload schema' (public_person_facts' returtype skifter tilbage), og verify-enheden
-- `kildevaelger-389` skal være RØD igen med »VERIFY_FAILED: kildevaelger-389: public.red_upsert_fakta(…) mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: blokken skal være deployet (de fire nye writer-signaturer, public_person_facts med udgavens_ord og begge
--      hjælpere). Ellers KILDEVAELGER_FORTRYD_IKKE_DEPLOYET (SQLSTATE 55000), og hele transaktionen rulles tilbage.
--      En anden kørsel fejler derfor rent og ændrer intet (afprøvet).
--   3. DROP de fire nye writer-signaturer (tre parametre sidst: p_source_id, p_side_trykt, p_bogens_ord) og
--      public_person_facts(bigint[]) (returtypen er ændret, så CREATE OR REPLACE kan ikke bruges). Ingen CASCADE.
--   4. CREATE de gamle 9-/7-/9-/4-argument-writers og den gamle public_person_facts med ACL som i e1f642ce (writerne
--      kun authenticated; læseren anon og authenticated; PUBLIC og service_role intet).
--   5. CREATE OR REPLACE de gamle kroppe af red_person_grid_udsnit, red_ret_ocr_felt, red_ret_ocr_paastand og
--      red_ret_paastand (samme signaturer). CREATE OR REPLACE bevarer ACL'en, så prods egne rettigheder står urørt,
--      fx red_ret_ocr_paastand's EXECUTE for service_role (prod: postgres, service_role og authenticated), som repo'et
--      ikke giver, og som blokken heller ikke rører.
--   6. DROP hjælperne private.red_kildecitation og private.source_pdf_side, når intet længere kalder dem.
-- Kroppene er trukket mekanisk med pg_get_functiondef fra en base bygget som prod (bootstrap + 69004974's schema.sql +
-- db-migrations.sql to gange + db-rls.sql), dvs. den sidste definition, prod fik. Ved e1f642ce (efter §69) er de ni
-- funktioners pg_get_functiondef og ACL målt byte-ens med 69004974 (§69 rører dem ikke), så kroppene gælder uændret.
-- Testen viser, at kataloget efter blok + fortryd er lig kataloget før blokken (inspect-catalog-parity.sql, ingen
-- undtagelser).
--
-- Data skrevet efter blokken bliver stående: citationer med source_id, side og kvalitet, og redaktørens påstande
-- (uforanderlig = false). De gamle funktioner ignorerer kvalitet, og de mangler reglen »kun importerede påstande«
-- (uforanderlig IS NOT FALSE). Efter fortrydelsen vil en redaktørbundet påstand derfor igen
--   - tælle som bogens ord hos læseren (den gamle public_person_facts har ingen udgavens_ord, så »min vurdering« vises
--     som bogens),
--   - kunne vælges og rettes som importens i OCR-arket og OCR-rettelserne, og
--   - kunne rettes af red_ret_paastand som en kildepåstand.
-- Den nye web kalder de nye signaturer; fortryd derfor kun sammen med en tilbagerulning af web (eller før web-PR'en er
-- merget), ellers fejler Redaktions gem med en bundet kilde.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_389_vagt$
BEGIN
  IF to_regprocedure('public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)') IS NULL
     OR to_regprocedure('public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text,bigint,text,boolean)') IS NULL
     OR to_regprocedure('public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)') IS NULL
     OR to_regprocedure('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean)') IS NULL
     OR to_regprocedure('private.red_kildecitation(bigint,text,boolean,text)') IS NULL
     OR to_regprocedure('private.source_pdf_side(bigint,text)') IS NULL
     OR (SELECT p.proargnames[array_upper(p.proargnames,1)] FROM pg_proc p
          WHERE p.oid = to_regprocedure('public.public_person_facts(bigint[])')) IS DISTINCT FROM 'udgavens_ord' THEN
    RAISE EXCEPTION 'KILDEVAELGER_FORTRYD_IKKE_DEPLOYET: blokken kildevaelger-389 er ikke (helt) i basen — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_389_vagt$;
DROP FUNCTION public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean);
DROP FUNCTION public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text,bigint,text,boolean);
DROP FUNCTION public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean);
DROP FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean);
DROP FUNCTION public.public_person_facts(bigint[]);

-- e1f642ce: public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text)
CREATE OR REPLACE FUNCTION public.red_upsert_fakta(p_subjekt_type text, p_subjekt_id bigint, p_faktatype text, p_vaerdi text, p_date_min date DEFAULT NULL::date, p_date_max date DEFAULT NULL::date, p_date_qualifier text DEFAULT NULL::text, p_date_raw text DEFAULT NULL::text, p_kilde_fritekst text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_fact bigint; v_assert bigint; v_cit bigint; v_concl bigint;
BEGIN
  IF current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'Kun redaktion må skrive fakta (din rolle: %)', current_rolle();
  END IF;
  IF p_faktatype = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Brug red_tilfoej_foraeldre_paastand / red_vaelg_foraeldre til forældrefamilie';
  END IF;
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
  INSERT INTO citation(assertion_id, source_id, citat_tekst)
    VALUES (v_assert, NULL,
            coalesce(p_kilde_fritekst,'(kilde mangler)'))
    RETURNING id INTO v_cit;
  INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('fact', v_fact, v_assert,
            'afklaret', 'Redaktør', current_date)
    ON CONFLICT (target_type, target_id)
    DO UPDATE SET valgt_assertion_id=excluded.valgt_assertion_id, status='afklaret',
                  blaastemplet_af='Redaktør', blaastemplet_naar=current_date
    RETURNING id INTO v_concl;
  RETURN jsonb_build_object('fact_id',v_fact,'assertion_id',v_assert,'citation_id',v_cit,'conclusion_id',v_concl);
END $function$
;
REVOKE ALL ON FUNCTION public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text) TO authenticated;

-- e1f642ce: public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text)
CREATE OR REPLACE FUNCTION public.red_tilfoej_oplysning(p_fact_id bigint, p_vaerdi text, p_date_min date DEFAULT NULL::date, p_date_max date DEFAULT NULL::date, p_date_qualifier text DEFAULT NULL::text, p_date_raw text DEFAULT NULL::text, p_kilde_fritekst text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_assert bigint; v_cit bigint;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF (SELECT faktatype FROM fact WHERE id=p_fact_id) = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Brug red_tilfoej_foraeldre_paastand til forældrefamilie-slottet';
  END IF;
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
  INSERT INTO citation(assertion_id, source_id, citat_tekst)
    VALUES (v_assert, NULL,
            coalesce(p_kilde_fritekst,'(kilde mangler)'))
    RETURNING id INTO v_cit;
  RETURN jsonb_build_object('assertion_id', v_assert, 'citation_id', v_cit);
END $function$
;
REVOKE ALL ON FUNCTION public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text) TO authenticated;

-- e1f642ce: public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text)
CREATE OR REPLACE FUNCTION public.red_opret_fakta(p_subjekt_type text, p_subjekt_id bigint, p_faktatype text, p_vaerdi text, p_date_min date DEFAULT NULL::date, p_date_max date DEFAULT NULL::date, p_date_qualifier text DEFAULT NULL::text, p_date_raw text DEFAULT NULL::text, p_kilde_fritekst text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_fact bigint; v_assert bigint; v_cit bigint;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF p_faktatype = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Brug red_tilfoej_foraeldre_paastand / red_vaelg_foraeldre til forældrefamilie';
  END IF;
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
  INSERT INTO citation(assertion_id, source_id, citat_tekst)
    VALUES (v_assert, NULL,
            coalesce(p_kilde_fritekst,'(kilde mangler)'))
    RETURNING id INTO v_cit;
  INSERT INTO conclusion(target_type, target_id, valgt_assertion_id, status, blaastemplet_af, blaastemplet_naar)
    VALUES ('fact', v_fact, v_assert,
            'afklaret', 'Redaktør', current_date);
  RETURN jsonb_build_object('fact_id', v_fact, 'assertion_id', v_assert, 'citation_id', v_cit);
END $function$
;
REVOKE ALL ON FUNCTION public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text) TO authenticated;

-- e1f642ce: public.red_edit_oplysning(bigint,text,text,text)
CREATE OR REPLACE FUNCTION public.red_edit_oplysning(p_assertion_id bigint, p_vaerdi text, p_date_raw text DEFAULT NULL::text, p_kilde_fritekst text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_old assertion; v_new bigint; v_cit bigint;
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF (SELECT f.faktatype FROM assertion a JOIN fact f ON f.id=a.target_id AND a.target_type='fact' WHERE a.id=p_assertion_id) = 'forældrefamilie' THEN
    RAISE EXCEPTION 'Forældrefamilie-slottets påstande redigeres ikke (uforanderlige) — brug red_tilfoej_foraeldre_paastand';
  END IF;
  PERFORM begin_change_set('red_edit_oplysning', format('Rettede oplysning %s', p_assertion_id), NULL, NULL);
  SELECT * INTO v_old FROM assertion WHERE id=p_assertion_id;
  IF v_old.id IS NULL THEN RAISE EXCEPTION 'Ukendt assertion %', p_assertion_id; END IF;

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

  INSERT INTO citation(assertion_id, source_id, citat_tekst)
    VALUES (v_new, NULL,
            coalesce(p_kilde_fritekst, '(kilde mangler)'))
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
REVOKE ALL ON FUNCTION public.red_edit_oplysning(bigint,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_edit_oplysning(bigint,text,text,text) TO authenticated;

-- e1f642ce: public.public_person_facts(bigint[]) (uden udgavens_ord)
CREATE OR REPLACE FUNCTION public.public_person_facts(p_person_ids bigint[])
 RETURNS TABLE(person_id bigint, fact_id bigint, faktatype text, conclusion_status text, assertion_id bigint, chosen boolean, vaerdi_tekst text, date_raw text, date_min date, date_max date, date_qualifier text, date_certainty text, source_id bigint, source_label text, side text, record_ref uuid, record_label text, citation_label text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
#variable_conflict use_column
DECLARE
  -- POC 2026-11-13 (decisions): redaktionen ser også levende, private og staged personers fakta. Kildehenvisningen
  -- følger fortsat narrativets udgivelsesregel (lab nederst, trin 2).
  v_red boolean:=public.current_rolle()='redaktion';
BEGIN
  -- Review 37 ceremoni 3 (CLAUDE.md, anon-RPC'er): højst 20 id'er pr. kald gennem REST-API'et, 4× den største
  -- samme_som-gruppe i prod-kopien 24/11 (5 personer); webben sender én persons samme_som-medlemmer. PostgREST sætter
  -- request.jwt.claims og request.method i hver forespørgsels transaktion, og en klient kan ikke fjerne dem. Interne
  -- psql-orakler (ceremoni- og målescripts, der hasher læserens visning for alle personer) rammes ikke
  -- (projektejerens valg 2026-11-25, docs/decisions.md).
  IF cardinality(p_person_ids)>20
     AND coalesce(nullif(current_setting('request.jwt.claims',true),''),
                  nullif(current_setting('request.method',true),'')) IS NOT NULL THEN
    RAISE EXCEPTION 'PUBLIC_PERSON_FACTS_FOR_MANGE_ID' USING ERRCODE='22023';
  END IF;
  IF public.narrative_record_contract_version()<2 OR p_person_ids IS NULL THEN RETURN; END IF;
  RETURN QUERY
  WITH f AS (
    SELECT fa.id,fa.subjekt_id,fa.faktatype,cn.status,cn.valgt_assertion_id
      FROM public.fact fa
      JOIN public.conclusion cn ON cn.target_type='fact' AND cn.target_id=fa.id
     WHERE fa.subjekt_type='person' AND fa.subjekt_id=ANY(p_person_ids)
       AND cn.status IN ('afklaret','omstridt')
       AND (v_red OR public.entitet_offentlig('person',fa.subjekt_id))
  ), pr AS (
    -- Personernes assertion-promotions med fortolkningsnøgle.
    SELECT p.id,p.interpretation_id,p.target_id,p.rule_key,p.rule_version,q.interpretation_key
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
     WHERE p.target_type='assertion'
       AND p.target_id IN (SELECT a.id FROM public.assertion a JOIN f ON a.target_type='fact' AND a.target_id=f.id)
  ), cur AS (
    -- interpretation_current én gang for de berørte nøgler (filteret på nøglen skubbes ind under DISTINCT ON).
    SELECT ic.id,ic.interpretation_key,ic.status,ic.source_id,ic.source_persona_id,ic.value
      FROM private.interpretation_current ic
     WHERE ic.interpretation_key=ANY(ARRAY(SELECT pr.interpretation_key FROM pr))
  ), b AS (
    -- Gældende bindinger pr. assertion med deres eneste record (betingelse 1, 2 og 4); gyldigheden som
    -- assertion_binding_current, for alle rækker på én gang.
    SELECT pr.target_id AS assertion_id,pr.id AS promotion_id,cur.source_id,
           -- Review 37 Y4: ankeret slås op pr. occurrence i stedet for at bygge hele view'et pr. binding. OFFSET 0
           -- forhindrer, at planneren flader underforespørgslen ud (så bliver filteret en join-betingelse igen); nu
           -- skubbes filteret på view'ets DISTINCT ON-nøgle ind og bruger UNIQUE(occurrence_id,source_record_id,version).
           (SELECT array_agg(an.source_record_id)
              FROM private.interpretation_observation io
              JOIN private.source_observation o ON o.id=io.observation_id
              CROSS JOIN LATERAL (
                SELECT ac.source_record_id FROM private.source_record_anchor_current ac
                 WHERE ac.occurrence_id=o.occurrence_id AND ac.decision_status='accepted' OFFSET 0) an
             WHERE io.interpretation_id=pr.interpretation_id AND io.evidence_role='supporting') AS recs,
           (SELECT count(*) FROM private.interpretation_observation io
             WHERE io.interpretation_id=pr.interpretation_id AND io.evidence_role='supporting') AS n_support
      FROM pr
      JOIN cur ON cur.interpretation_key=pr.interpretation_key AND cur.id=pr.interpretation_id AND cur.status='accepted'
      JOIN private.interpretation_promotion_rule r ON r.rule_key=pr.rule_key AND r.rule_version=pr.rule_version
      JOIN public.assertion ba ON ba.id=pr.target_id AND ba.target_type='fact'
      JOIN public.fact bf ON bf.id=ba.target_id
      LEFT JOIN private.source_persona_identity i
        ON i.source_persona_id=cur.source_persona_id AND i.decision_status='accepted'
     WHERE bf.faktatype=r.expected_fact_type
       AND (NOT r.requires_persona_identity
            OR (i.canonical_person_id IS NOT NULL AND bf.subjekt_type='person' AND bf.subjekt_id=i.canonical_person_id))
       AND private.binding_value_matches(r.value_kind,cur.value,ba.vaerdi_tekst,ba.date_raw)
  ), bp AS (
    -- Betingelse 2 og 3: én record i fortolkningens kilde, én publiceret narrativ for den.
    SELECT b.assertion_id,sr.public_ref,nrp.id AS binding_id,nrp.narrative_id
      FROM b
      JOIN private.source_record sr ON sr.id=b.recs[1] AND sr.source_id=b.source_id
      JOIN private.narrative_record_publication nrp ON nrp.source_record_id=sr.id AND nrp.status='published'
     WHERE b.n_support=1 AND cardinality(b.recs)=1
       AND (SELECT count(*) FROM private.narrative_record_publication x
             WHERE x.source_record_id=sr.id AND x.status='published')=1
  ), bl AS MATERIALIZED (
    -- Review 37 ceremoni 3 (Y13): narrativets publiceringsgate og etiketterne én gang pr. binding. Før stod de i
    -- hovedforespørgslens LATERAL, hvor planneren kunne bygge hele bp og kalde gaten for hver kombination af
    -- påstandsrække og binding (prod-kopien 24/11: 66 gatekald for 11 rækker og 6 bindinger). Samme betingelser,
    -- samme seneste event; personkoblingen (narrativets subjekt = faktummets person) står fortsat nedenfor. Gaten står i
    -- select-listen, ikke i WHERE: et WHERE-filter kan planneren lægge på scanningen af ALLE narrativer før joinet
    -- (testen så 35 kald for 2 bindinger); select-listen evalueres kun for bp's rækker.
    SELECT bp.assertion_id,n.subjekt_id AS narrativ_person_id,bp.public_ref,
           ev.after_state #>> '{labels,record_label}' AS record_label,
           ev.after_state #>> '{labels,citation_label}' AS citation_label,
           public.person_daa_narrative_publication_allowed(n.id) AS tilladt
      FROM bp
      JOIN public.narrative n ON n.id=bp.narrative_id AND n.subjekt_type='person'
      JOIN LATERAL (SELECT e.after_state FROM private.narrative_publication_event e
                     WHERE e.binding_id=bp.binding_id ORDER BY e.stream_version DESC,e.id DESC LIMIT 1) ev ON true
  ), bn AS (
    -- Entydighed: præcis én gældende binding pr. assertion, ellers ingen.
    SELECT a.id AS assertion_id,
           (SELECT count(*) FROM b WHERE b.assertion_id=a.id) AS n_bind
      FROM public.assertion a JOIN f ON a.target_type='fact' AND a.target_id=f.id
  )
  SELECT f.subjekt_id,f.id,f.faktatype,f.status,a.id,
         coalesce(a.id=f.valgt_assertion_id,false),
         a.vaerdi_tekst,a.date_raw,a.date_min,a.date_max,a.date_qualifier,a.date_certainty,
         s.id,coalesce(s.udgave,s.titel),public.source_trykt_side(s.id,c.side),
         lab.public_ref,lab.record_label,lab.citation_label
    FROM f
    JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
    JOIN bn ON bn.assertion_id=a.id
    LEFT JOIN public.citation c ON c.assertion_id=a.id
    LEFT JOIN public.source s ON s.id=c.source_id
    LEFT JOIN LATERAL (
      SELECT bl.public_ref,bl.record_label,bl.citation_label
        FROM bl
       WHERE bl.assertion_id=a.id AND bn.n_bind=1 AND bl.narrativ_person_id=f.subjekt_id AND bl.tilladt
    ) lab ON true
   ORDER BY f.subjekt_id,f.id,a.id,c.id NULLS LAST;
END $function$
;
REVOKE ALL ON FUNCTION public.public_person_facts(bigint[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.public_person_facts(bigint[]) TO anon,authenticated;

-- e1f642ce: public.red_person_grid_udsnit (samme signatur; CREATE OR REPLACE bevarer prods ACL)
CREATE OR REPLACE FUNCTION public.red_person_grid_udsnit(p_efter bigint DEFAULT NULL::bigint, p_antal integer DEFAULT NULL::integer, p_person_id bigint DEFAULT NULL::bigint)
 RETURNS TABLE(person_id bigint, import_key text, record_key text, source_id bigint, source_titel text, source_udgave text, linje text, nr integer, slaegtled integer, navn text, navn_assertion_id bigint, foedsel_raw text, foedsel_min date, foedsel_max date, foedsel_qualifier text, foedsel_assertion_id bigint, doed_raw text, doed_min date, doed_max date, doed_qualifier text, doed_assertion_id bigint, input_fingerprint jsonb, importeret jsonb, korrigeret jsonb, ocr_context jsonb, kilde_side jsonb, koen text, levende boolean, privat boolean, staged boolean, person_status text, kanonisk_person_id bigint, samme_som_status text, antal_titler integer, antal_familier integer, antal_relationer integer, antal_kilde_assertions integer, qa_koder text[], qa_alvor text, review_status jsonb, kan_rettes jsonb, blokarsager jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
 SET plan_cache_mode TO 'force_custom_plan'
AS $function$
#variable_conflict use_column
DECLARE v_ids bigint[];
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  IF p_antal IS NOT NULL AND (p_antal < 1 OR p_antal > 1000) THEN
    RAISE EXCEPTION 'Udsnittet skal være 1-1000 personer (fik %)', p_antal;
  END IF;
  -- Review 37 Y1 + D8: udsnittets personer i id-orden. Hver rækkes værdier afhænger kun af personens egne data, så et
  -- udsnit giver præcis de samme rækker som det fulde gitter (kontrolleret i tests/sql/test-review37-y1-udsnit.sql).
  -- Filtret ligger i hver basis-CTE (flere bruges to gange og materialiseres) som = ANY(v_ids).
  -- plan_cache_mode = force_custom_plan (funktionshovedet) er bærende: uden den skifter plpgsql efter 5 kald til en
  -- generisk plan, der antager et lille v_ids; efter en stribe enkeltpersonkald tog et vindue à 500 så 22 s i stedet
  -- for 0,3 s (målt på stand-in af prod 23/11). db-verify.sql og testen asserter indstillingen.
  v_ids := ARRAY(SELECT pp.id FROM person pp
                  WHERE (p_person_id IS NULL OR pp.id = p_person_id) AND (p_efter IS NULL OR pp.id > p_efter)
                  ORDER BY pp.id LIMIT p_antal);
  RETURN QUERY
  WITH external_anchor AS (
    SELECT p.id AS grid_person_id, count(pei.person_id)::integer AS anchor_count,
      count(*) FILTER (WHERE s.import_key IS NOT NULL AND pei.record_key IS NOT NULL)::integer AS stable_anchor_count,
      max(s.import_key) AS import_key, max(pei.record_key) AS record_key, max(s.id) AS source_id,
      max(s.titel) AS source_titel, max(s.udgave) AS source_udgave, max(pei.linje) AS linje,
      max(pei.nr) AS nr, max(pei.slaegtled_lokal) AS slaegtled
    FROM person p LEFT JOIN person_external_id pei ON pei.person_id=p.id
      LEFT JOIN source s ON s.id=pei.source_id
    WHERE p.id = ANY(v_ids)
    GROUP BY p.id
  ), selected_assertions AS (
    SELECT f.subjekt_id AS grid_person_id,
      CASE f.faktatype WHEN 'navn' THEN 'navn' WHEN 'fødsel' THEN 'foedsel' WHEN 'død' THEN 'doed' END AS felt,
      a.id AS assertion_id, a.vaerdi_tekst, a.date_raw, a.date_min, a.date_max, a.date_qualifier,
      a.calendar, a.date_certainty
    FROM fact f JOIN conclusion cn ON cn.target_type='fact' AND cn.target_id=f.id
      JOIN assertion a ON a.id=cn.valgt_assertion_id
    WHERE f.subjekt_type='person' AND f.faktatype IN ('navn','fødsel','død') AND cn.status='afklaret'
      AND f.subjekt_id = ANY(v_ids)
  ), resolved_rollup AS (
    -- Ankeruafhængigt display-fallback: den allerede AFKLAREDE evidens (samme kilde som
    -- selected_assertions ovenfor), uden anker-gaten field_candidates lægger nedenfor.
    -- Bevidst IKKE person.visning_*: cachen er en afledt envejsprojektion. regen_person_visning() så tidligere
    -- bort fra conclusion.status; siden review trin B (1d.1-04) bruger den kun afklarede konklusioner, men denne
    -- sti læser fortsat den afklarede evidens direkte frem for at afhænge af cachens aktualitet.
    -- "Præcis 1"-reglen genbruges, så en tvetydig (flere_importerede_facts) situation
    -- forbliver blank her ligesom i den anker-gaterede sti, i stedet for at gætte.
    SELECT grid_person_id,felt,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(vaerdi_tekst) END AS vaerdi_tekst,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_raw) END AS date_raw,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_min) END AS date_min,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_max) END AS date_max,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_qualifier) END AS date_qualifier
    FROM selected_assertions GROUP BY grid_person_id,felt
  ), cited_assertions AS (
    SELECT sa.*, c.source_id, count(c.id)::integer AS citation_count,
      (array_agg(c.citat_tekst ORDER BY c.id))[1] AS ocr_context,
      (array_agg(c.side ORDER BY c.id))[1] AS kilde_side
    FROM selected_assertions sa LEFT JOIN citation c ON c.assertion_id=sa.assertion_id
    GROUP BY sa.grid_person_id,sa.felt,sa.assertion_id,sa.vaerdi_tekst,sa.date_raw,sa.date_min,sa.date_max,
      sa.date_qualifier,sa.calendar,sa.date_certainty,c.source_id
  ), field_candidates AS (
    SELECT ca.grid_person_id,ca.felt,ca.assertion_id,ca.vaerdi_tekst,ca.date_raw,ca.date_min,ca.date_max,
      ca.date_qualifier,ca.ocr_context,ca.kilde_side,
      CASE WHEN ca.felt IN ('foedsel','doed') THEN jsonb_build_object(
        'raw',ca.date_raw,'min',ca.date_min::text,'max',ca.date_max::text,
        'qualifier',ca.date_qualifier,'calendar',coalesce(ca.calendar,'gregoriansk'),'certainty',ca.date_certainty)
      ELSE jsonb_build_object('value',ca.vaerdi_tekst) END AS current_importeret
    FROM cited_assertions ca JOIN external_anchor ea ON ea.grid_person_id=ca.grid_person_id
    WHERE ea.anchor_count=1 AND ea.stable_anchor_count=1 AND ca.source_id=ea.source_id
      AND ca.citation_count > 0
  ), field_rollup AS (
    SELECT grid_person_id,felt,count(DISTINCT assertion_id)::integer AS candidate_count,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(assertion_id) END AS assertion_id,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(vaerdi_tekst) END AS vaerdi_tekst,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_raw) END AS date_raw,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_min) END AS date_min,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_max) END AS date_max,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(date_qualifier) END AS date_qualifier,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(ocr_context) END AS ocr_context,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN min(kilde_side) END AS kilde_side,
      CASE WHEN count(DISTINCT assertion_id)=1 THEN (array_agg(current_importeret ORDER BY assertion_id))[1] END AS current_importeret
    FROM field_candidates GROUP BY grid_person_id,felt
  ), title_counts AS (
    SELECT f.subjekt_id AS grid_person_id,count(*)::integer AS antal_titler FROM fact f
    WHERE f.subjekt_type='person' AND f.faktatype='titel' AND f.subjekt_id = ANY(v_ids) GROUP BY f.subjekt_id
  ), family_counts AS (
    SELECT person_id AS grid_person_id,count(DISTINCT family_id)::integer AS antal_familier FROM family_member WHERE person_id = ANY(v_ids) GROUP BY person_id
  ), relation_counts AS (
    SELECT grid_person_id,count(DISTINCT relation_id)::integer AS antal_relationer FROM (
      SELECT subjekt_id AS grid_person_id,id AS relation_id FROM relation WHERE subjekt_type='person' AND subjekt_id = ANY(v_ids)
      UNION ALL SELECT objekt_id,id FROM relation WHERE objekt_type='person' AND objekt_id = ANY(v_ids)) r GROUP BY grid_person_id
  ), citation_counts AS (
    SELECT f.subjekt_id AS grid_person_id,count(DISTINCT a.id)::integer AS antal_kilde_assertions
    FROM fact f JOIN assertion a ON a.target_type='fact' AND a.target_id=f.id JOIN citation c ON c.assertion_id=a.id
    WHERE f.subjekt_type='person' AND f.subjekt_id = ANY(v_ids) GROUP BY f.subjekt_id
  ), counts AS (
    SELECT p.id AS grid_person_id,coalesce(tc.antal_titler,0) AS antal_titler,coalesce(fc.antal_familier,0) AS antal_familier,
      coalesce(rc.antal_relationer,0) AS antal_relationer,coalesce(cc.antal_kilde_assertions,0) AS antal_kilde_assertions
    FROM person p LEFT JOIN title_counts tc ON tc.grid_person_id=p.id LEFT JOIN family_counts fc ON fc.grid_person_id=p.id
      LEFT JOIN relation_counts rc ON rc.grid_person_id=p.id LEFT JOIN citation_counts cc ON cc.grid_person_id=p.id
    WHERE p.id = ANY(v_ids)
  ), same_as_context AS (
    -- Højst ÉN række pr. person. En person midt i en samme_som-kæde er både alias og
    -- kanonisk; de to rækker adskiller sig på samme_som_status og overlevede derfor
    -- GROUP BY'et i den afsluttende SELECT, så samme fysiske person kom ud af griddet
    -- to gange. (Kæder er ikke hypotetiske: enforce_samme_som_invariants() er BEFORE
    -- INSERT og G4 tjekker kun NEW.subjekt, så indsættes den inderste kant først,
    -- slipper den ydre igennem — én person i prod står sådan.) Alias vinder over
    -- kanonisk: det er det stærkere udsagn om personens identitet, og redaktøren skal
    -- kunne se hvem rækken peger på. Laveste kanoniske id bryder resten deterministisk.
    SELECT DISTINCT ON (grid_person_id) grid_person_id,kanonisk_grid_person_id,samme_som_status
    FROM (
      SELECT r.subjekt_id AS grid_person_id,r.objekt_id AS kanonisk_grid_person_id,'alias'::text AS samme_som_status,1 AS prio
      FROM relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
        AND r.subjekt_id = ANY(v_ids)
      UNION ALL
      SELECT r.objekt_id,r.objekt_id,'kanonisk'::text,2
      FROM relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
        AND r.objekt_id = ANY(v_ids)
    ) s
    ORDER BY grid_person_id,prio,kanonisk_grid_person_id
  ), all_fields AS (
    SELECT p.id AS grid_person_id,v.felt FROM person p CROSS JOIN (VALUES ('navn'::text),('foedsel'),('doed'),('koen')) v(felt)
    WHERE p.id = ANY(v_ids)
  ), field_data AS (
    SELECT af.grid_person_id,af.felt,ea.anchor_count,ea.stable_anchor_count,ea.import_key,ea.record_key,ea.source_id,
      ea.source_titel,ea.source_udgave,ea.linje,ea.nr,ea.slaegtled,fr.candidate_count,fr.assertion_id,fr.vaerdi_tekst,fr.date_raw,
      fr.date_min,fr.date_max,fr.date_qualifier,fr.ocr_context,fr.kilde_side,fr.current_importeret,
      rr.vaerdi_tekst AS resolved_vaerdi_tekst,rr.date_raw AS resolved_date_raw,rr.date_min AS resolved_date_min,
      rr.date_max AS resolved_date_max,rr.date_qualifier AS resolved_date_qualifier,
      CASE WHEN af.felt='koen' THEN jsonb_build_object('value',p.koen) ELSE fr.current_importeret END AS base_importeret,
      CASE WHEN af.felt='koen' THEN p.koen ELSE fr.vaerdi_tekst END AS felt_vaerdi
    FROM all_fields af JOIN person p ON p.id=af.grid_person_id JOIN external_anchor ea ON ea.grid_person_id=af.grid_person_id
      LEFT JOIN field_rollup fr ON fr.grid_person_id=af.grid_person_id AND fr.felt=af.felt
      LEFT JOIN resolved_rollup rr ON rr.grid_person_id=af.grid_person_id AND rr.felt=af.felt
  ), journal AS (
    SELECT fd.*,ik.importeret AS journal_importeret,ik.korrigeret,ik.status AS journal_status,
      ik.input_fingerprint AS journal_fingerprint,
      CASE WHEN fd.anchor_count=1 AND fd.stable_anchor_count=1
             AND (fd.felt='koen' OR fd.candidate_count=1)
        THEN ocr_input_fingerprint(fd.import_key,fd.record_key,fd.felt,coalesce(ik.importeret,fd.base_importeret),fd.ocr_context)
      END AS fingerprint
    FROM field_data fd LEFT JOIN import_korrektion ik
      ON ik.import_key=fd.import_key AND ik.record_key=fd.record_key AND ik.felt=fd.felt
  ), field_state AS (
    SELECT j.*,coalesce(j.journal_importeret,j.base_importeret) AS effective_importeret,
      CASE WHEN j.journal_status IS NULL THEN 'aaben'
           WHEN j.fingerprint IS DISTINCT FROM j.journal_fingerprint
             THEN 'stale' ELSE j.journal_status END AS effective_status,
      CASE WHEN j.anchor_count=0 THEN 'ingen_importanker'
           WHEN j.anchor_count<>1 THEN 'flere_importankre'
           WHEN j.stable_anchor_count<>1 AND j.import_key IS NULL THEN 'import_key_mangler'
           WHEN j.stable_anchor_count<>1 THEN 'record_key_mangler'
           WHEN j.felt='koen' THEN NULL
           WHEN coalesce(j.candidate_count,0)=0 THEN 'ingen_kildebelagt_assertion'
           WHEN j.candidate_count>1 THEN 'flere_importerede_facts'
      END AS blokarsag
    FROM journal j
  ), missing_context AS (
    SELECT DISTINCT sa.grid_person_id FROM selected_assertions sa JOIN external_anchor ea ON ea.grid_person_id=sa.grid_person_id
    WHERE ea.anchor_count=1 AND ea.stable_anchor_count=1 AND NOT EXISTS (
      SELECT 1 FROM citation c WHERE c.assertion_id=sa.assertion_id AND c.source_id=ea.source_id
        AND nullif(btrim(c.citat_tekst),'') IS NOT NULL)
  ), qa_items AS (
    SELECT fs.grid_person_id,'mistænkeligt_ocr_tegn'::text AS kode,'advarsel'::text AS alvor FROM field_state fs
      WHERE coalesce(fs.ocr_context,'') ~ '[?�]'
    UNION ALL SELECT sa.grid_person_id,'dato_ufortolkelig','fejl' FROM selected_assertions sa
      WHERE sa.felt IN ('foedsel','doed') AND sa.date_raw IS NOT NULL AND sa.date_min IS NULL AND sa.date_max IS NULL
    UNION ALL SELECT b.grid_person_id,'foedt_efter_doed','fejl' FROM field_state b JOIN field_state d
      ON d.grid_person_id=b.grid_person_id AND d.felt='doed'
      WHERE b.felt='foedsel' AND b.date_min IS NOT NULL AND d.date_max IS NOT NULL AND b.date_min>d.date_max
    UNION ALL SELECT fs.grid_person_id,'struktureret_afviger_fra_ocr','advarsel' FROM field_state fs
      WHERE fs.felt='navn' AND fs.felt_vaerdi IS NOT NULL AND fs.ocr_context IS NOT NULL AND btrim(fs.felt_vaerdi)<>btrim(fs.ocr_context)
    -- navn_mangler måler PRÆCIS den værdi griddet viser — ikke om rækken kan rettes.
    -- candidate_count/felt_vaerdi er anker-gatede; visningen falder tilbage til
    -- resolved_vaerdi_tekst. Målte koden på de gatede felter, flagede den hver eneste
    -- ikke-redigerbar række, uanset at navnet stod der. Redigerbarhed hører til
    -- kan_rettes/blokarsager; at blande de to gav 1169 falske flag ud af 1757.
    UNION ALL SELECT fs.grid_person_id,'navn_mangler','fejl' FROM field_state fs
      WHERE fs.felt='navn' AND nullif(btrim(coalesce(fs.felt_vaerdi,fs.resolved_vaerdi_tekst)),'') IS NULL
    UNION ALL SELECT fs.grid_person_id,'record_key_mangler','fejl' FROM field_state fs
      WHERE fs.anchor_count=1 AND fs.stable_anchor_count=0 AND fs.record_key IS NULL
    UNION ALL SELECT grid_person_id,'ocr_kontekst_mangler','advarsel' FROM missing_context
    UNION ALL SELECT fs.grid_person_id,'flere_importerede_facts','fejl' FROM field_state fs
      WHERE fs.felt IN ('navn','foedsel','doed') AND fs.candidate_count>1
    UNION ALL SELECT fs.grid_person_id,'kilde_aendret','advarsel' FROM field_state fs WHERE fs.effective_status='stale'
  ), qa AS (
    SELECT grid_person_id,array_agg(DISTINCT kode ORDER BY kode) AS qa_koder,
      CASE WHEN bool_or(alvor='fejl') THEN 'fejl' WHEN bool_or(alvor='advarsel') THEN 'advarsel' ELSE 'info' END AS qa_alvor
    FROM qa_items GROUP BY grid_person_id
  ), field_json AS (
    SELECT grid_person_id,
      jsonb_object_agg(felt,effective_status) AS review_status,
      jsonb_object_agg(felt,(blokarsag IS NULL)) AS kan_rettes,
      coalesce(jsonb_object_agg(felt,blokarsag) FILTER (WHERE blokarsag IS NOT NULL),'{}'::jsonb) AS blokarsager,
      jsonb_object_agg(felt,to_jsonb(fingerprint)) FILTER (WHERE fingerprint IS NOT NULL) AS input_fingerprint,
      jsonb_object_agg(felt,effective_importeret) FILTER (WHERE effective_importeret IS NOT NULL) AS importeret,
      jsonb_object_agg(felt,korrigeret) FILTER (WHERE korrigeret IS NOT NULL) AS korrigeret,
      jsonb_object_agg(felt,to_jsonb(ocr_context)) FILTER (WHERE ocr_context IS NOT NULL) AS ocr_context,
      jsonb_object_agg(felt,to_jsonb(kilde_side)) FILTER (WHERE kilde_side IS NOT NULL) AS kilde_side
    FROM field_state GROUP BY grid_person_id
  )
  SELECT p.id,ea.import_key,ea.record_key,ea.source_id,ea.source_titel,ea.source_udgave,ea.linje,ea.nr,ea.slaegtled,
    coalesce(max(fs.felt_vaerdi) FILTER (WHERE fs.felt='navn'),max(fs.resolved_vaerdi_tekst) FILTER (WHERE fs.felt='navn')),max(fs.assertion_id) FILTER (WHERE fs.felt='navn'),
    coalesce(max(fs.date_raw) FILTER (WHERE fs.felt='foedsel'),max(fs.resolved_date_raw) FILTER (WHERE fs.felt='foedsel')),
    coalesce(max(fs.date_min) FILTER (WHERE fs.felt='foedsel'),max(fs.resolved_date_min) FILTER (WHERE fs.felt='foedsel')),
    coalesce(max(fs.date_max) FILTER (WHERE fs.felt='foedsel'),max(fs.resolved_date_max) FILTER (WHERE fs.felt='foedsel')),
    coalesce(max(fs.date_qualifier) FILTER (WHERE fs.felt='foedsel'),max(fs.resolved_date_qualifier) FILTER (WHERE fs.felt='foedsel')),
    max(fs.assertion_id) FILTER (WHERE fs.felt='foedsel'),
    coalesce(max(fs.date_raw) FILTER (WHERE fs.felt='doed'),max(fs.resolved_date_raw) FILTER (WHERE fs.felt='doed')),
    coalesce(max(fs.date_min) FILTER (WHERE fs.felt='doed'),max(fs.resolved_date_min) FILTER (WHERE fs.felt='doed')),
    coalesce(max(fs.date_max) FILTER (WHERE fs.felt='doed'),max(fs.resolved_date_max) FILTER (WHERE fs.felt='doed')),
    coalesce(max(fs.date_qualifier) FILTER (WHERE fs.felt='doed'),max(fs.resolved_date_qualifier) FILTER (WHERE fs.felt='doed')),
    max(fs.assertion_id) FILTER (WHERE fs.felt='doed'),
    coalesce(fj.input_fingerprint,'{}'::jsonb),coalesce(fj.importeret,'{}'::jsonb),coalesce(fj.korrigeret,'{}'::jsonb),coalesce(fj.ocr_context,'{}'::jsonb),coalesce(fj.kilde_side,'{}'::jsonb),
    p.koen,p.levende,p.privat,p.staged,p.status,sac.kanonisk_grid_person_id,sac.samme_som_status,
    coalesce(ct.antal_titler,0),coalesce(ct.antal_familier,0),coalesce(ct.antal_relationer,0),coalesce(ct.antal_kilde_assertions,0),
    coalesce(q.qa_koder,ARRAY[]::text[]),q.qa_alvor,coalesce(fj.review_status,'{}'::jsonb),coalesce(fj.kan_rettes,'{}'::jsonb),coalesce(fj.blokarsager,'{}'::jsonb)
  FROM person p JOIN external_anchor ea ON ea.grid_person_id=p.id JOIN field_state fs ON fs.grid_person_id=p.id
    LEFT JOIN counts ct ON ct.grid_person_id=p.id LEFT JOIN same_as_context sac ON sac.grid_person_id=p.id
    LEFT JOIN qa q ON q.grid_person_id=p.id LEFT JOIN field_json fj ON fj.grid_person_id=p.id
  WHERE p.id = ANY(v_ids)
  GROUP BY p.id,ea.import_key,ea.record_key,ea.source_id,ea.source_titel,ea.source_udgave,ea.linje,ea.nr,ea.slaegtled,
    p.koen,p.levende,p.privat,p.staged,p.status,sac.kanonisk_grid_person_id,sac.samme_som_status,ct.antal_titler,ct.antal_familier,
    ct.antal_relationer,ct.antal_kilde_assertions,q.qa_koder,q.qa_alvor,fj.input_fingerprint,fj.importeret,fj.korrigeret,
    fj.ocr_context,fj.kilde_side,fj.review_status,fj.kan_rettes,fj.blokarsager
  ORDER BY p.id;
END $function$
;

-- e1f642ce: public.red_ret_ocr_felt (samme signatur; CREATE OR REPLACE bevarer prods ACL)
CREATE OR REPLACE FUNCTION public.red_ret_ocr_felt(p_person_id bigint, p_import_key text, p_record_key text, p_felt text, p_input_fingerprint text, p_korrigeret jsonb, p_status text DEFAULT 'rettet'::text, p_actor_navn text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE s bigint; ap bigint; ac int; pc int; aid bigint; cc int; ctx text; observed jsonb; j import_korrektion%ROWTYPE; imp jsonb; fp text; actor text; dmin date; dmax date; out jsonb;
BEGIN
 IF current_rolle()<>'redaktion' THEN RAISE EXCEPTION 'OCR_ROLE_FORBIDDEN'; END IF;
 IF p_felt NOT IN ('navn','foedsel','doed','koen') THEN RAISE EXCEPTION 'OCR_FIELD_INVALID'; END IF;
 IF p_status NOT IN ('rettet','godkendt','udskudt') OR (p_status='rettet' AND p_korrigeret IS NULL) OR (p_status<>'rettet' AND p_korrigeret IS NOT NULL) THEN RAISE EXCEPTION 'OCR_VALUE_INVALID'; END IF;
 WITH anchor_rows AS (SELECT pei.person_id,src.id AS source_id FROM source src JOIN person_external_id pei ON pei.source_id=src.id WHERE src.import_key=p_import_key AND pei.record_key=p_record_key FOR UPDATE OF src,pei) SELECT count(*),min(person_id),min(source_id) INTO ac,ap,s FROM anchor_rows;
 IF ac<>1 THEN RAISE EXCEPTION 'OCR_IMPORT_ANCHOR_AMBIGUOUS'; END IF; IF ap<>p_person_id THEN RAISE EXCEPTION 'OCR_PERSON_NOT_FOUND'; END IF;
 SELECT count(*) INTO pc FROM person_external_id pei JOIN source src ON src.id=pei.source_id WHERE pei.person_id=p_person_id AND src.import_key IS NOT NULL AND pei.record_key IS NOT NULL;
 IF pc<>1 THEN RAISE EXCEPTION 'OCR_IMPORT_ANCHOR_AMBIGUOUS'; END IF; PERFORM 1 FROM person WHERE id=p_person_id FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'OCR_PERSON_NOT_FOUND'; END IF;
 IF p_felt='koen' THEN SELECT private.ocr_importeret('koen',koen,NULL,NULL,NULL,NULL,NULL,NULL) INTO observed FROM person WHERE id=p_person_id; ctx:=NULL;
 ELSE WITH c AS (SELECT DISTINCT a.id FROM fact f JOIN conclusion cn ON cn.target_type='fact' AND cn.target_id=f.id JOIN assertion a ON a.id=cn.valgt_assertion_id JOIN citation ci ON ci.assertion_id=a.id AND ci.source_id=s WHERE f.subjekt_type='person' AND f.subjekt_id=p_person_id AND cn.status='afklaret' AND f.faktatype=CASE p_felt WHEN 'navn' THEN 'navn' WHEN 'foedsel' THEN 'fødsel' ELSE 'død' END) SELECT count(*),min(id) INTO cc,aid FROM c; IF cc<>1 THEN RAISE EXCEPTION 'OCR_ASSERTION_AMBIGUOUS'; END IF; SELECT private.ocr_importeret(p_felt,a.vaerdi_tekst,a.date_raw,a.date_min,a.date_max,a.date_qualifier,a.calendar,a.date_certainty),ci.citat_tekst INTO observed,ctx FROM assertion a JOIN citation ci ON ci.assertion_id=a.id AND ci.source_id=s WHERE a.id=aid ORDER BY ci.id LIMIT 1 FOR UPDATE OF a,ci; IF NOT FOUND THEN RAISE EXCEPTION 'OCR_ASSERTION_AMBIGUOUS'; END IF; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(concat_ws(chr(31),p_import_key,p_record_key,p_felt),0)); SELECT * INTO j FROM import_korrektion WHERE import_key=p_import_key AND record_key=p_record_key AND felt=p_felt FOR UPDATE; imp:=coalesce(j.importeret,observed); fp:=private.ocr_fingerprint(p_import_key,p_record_key,p_felt,imp,ctx); IF j.id IS NOT NULL AND j.input_fingerprint IS DISTINCT FROM fp THEN RAISE EXCEPTION 'OCR_FINGERPRINT_STALE'; END IF; IF p_input_fingerprint IS DISTINCT FROM coalesce(j.input_fingerprint,fp) THEN RAISE EXCEPTION 'OCR_FINGERPRINT_STALE'; END IF;
 IF p_status='rettet' THEN IF jsonb_typeof(p_korrigeret)<>'object' THEN RAISE EXCEPTION 'OCR_VALUE_INVALID'; END IF; IF p_felt='navn' AND (jsonb_typeof(p_korrigeret->'value')<>'string' OR nullif(btrim(p_korrigeret->>'value'),'') IS NULL) THEN RAISE EXCEPTION 'OCR_VALUE_INVALID'; END IF; IF p_felt='koen' AND p_korrigeret->>'value' NOT IN ('mand','kvinde','ukendt') THEN RAISE EXCEPTION 'OCR_VALUE_INVALID'; END IF; IF p_felt IN ('foedsel','doed') THEN IF jsonb_typeof(p_korrigeret->'raw')<>'string' OR nullif(btrim(p_korrigeret->>'raw'),'') IS NULL THEN RAISE EXCEPTION 'OCR_VALUE_INVALID'; END IF; BEGIN dmin:=nullif(p_korrigeret->>'min','')::date; dmax:=nullif(p_korrigeret->>'max','')::date; EXCEPTION WHEN others THEN RAISE EXCEPTION 'OCR_VALUE_INVALID'; END;
   -- Review 37 D5 (blok 3): omvendt interval/ukendt kvalifikator afvises før ændringssættet og før assertion-CHECK'erne.
   PERFORM private.kraev_gyldig_datering(dmin, dmax, p_korrigeret->>'qualifier'); END IF; END IF;
 SELECT coalesce(pr.navn,pr.email,p_actor_navn,auth.uid()::text,'ukendt') INTO actor FROM profiles pr WHERE pr.id=auth.uid(); actor:=coalesce(actor,p_actor_navn,'ukendt'); PERFORM begin_change_set('red_ret_ocr_felt',format('OCR-%s: %s/%s',p_felt,p_import_key,p_record_key),'person',p_person_id);
 IF p_status='rettet' THEN IF p_felt='navn' THEN UPDATE assertion SET vaerdi_tekst=p_korrigeret->>'value' WHERE id=aid; ELSIF p_felt='koen' THEN UPDATE person SET koen=p_korrigeret->>'value' WHERE id=p_person_id; ELSE UPDATE assertion SET date_raw=p_korrigeret->>'raw',date_min=dmin,date_max=dmax,date_qualifier=p_korrigeret->>'qualifier',calendar=coalesce(p_korrigeret->>'calendar','gregoriansk'),date_certainty=p_korrigeret->>'certainty' WHERE id=aid; END IF; END IF;
 INSERT INTO import_korrektion(import_key,record_key,felt,input_fingerprint,importeret,korrigeret,status,actor_id,actor_navn) VALUES(p_import_key,p_record_key,p_felt,fp,imp,CASE WHEN p_status='rettet' THEN p_korrigeret ELSE NULL END,p_status,auth.uid(),actor) ON CONFLICT(import_key,record_key,felt) DO UPDATE SET input_fingerprint=import_korrektion.input_fingerprint,korrigeret=CASE WHEN excluded.status='rettet' THEN excluded.korrigeret ELSE import_korrektion.korrigeret END,status=excluded.status,actor_id=excluded.actor_id,actor_navn=excluded.actor_navn,opdateret_at=now(); SELECT to_jsonb(g) INTO out FROM red_person_grid_udsnit(NULL,NULL,p_person_id) g; RETURN out;
END $function$
;

-- e1f642ce: public.red_ret_ocr_paastand (samme signatur; CREATE OR REPLACE bevarer prods ACL)
CREATE OR REPLACE FUNCTION public.red_ret_ocr_paastand(p_assertion_id bigint, p_forventet jsonb, p_ny jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_navn text;
  v_a public.assertion%ROWTYPE;
  v_f public.fact%ROWTYPE;
  v_person bigint;
  v_valgt bigint;
  v_sources bigint[];
  v_null_source boolean;
  v_forv_sources bigint[];
  v_forv_fact bigint;
  v_forv_valgt bigint;
  v_keys text[];
  v_kind text;
  v_new_vaerdi text;
  v_new_raw text;
  v_new_min date;
  v_new_max date;
  v_new_qual text;
  v_new_cert text;
  v_foer jsonb;
  v_efter jsonb;
  v_cs bigint;
  v_kid bigint;
BEGIN
  IF v_actor IS NULL OR public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'PAASTAND_ROLLE_FORBUDT';
  END IF;

  -- Lock order follows red_ret_paastand: person, then assertion and fact.
  SELECT f.subjekt_id INTO v_person
    FROM public.assertion a JOIN public.fact f ON f.id=a.target_id
   WHERE a.id=p_assertion_id AND a.target_type='fact' AND f.subjekt_type='person';
  IF v_person IS NULL THEN RAISE EXCEPTION 'PAASTAND_DRIFT'; END IF;
  PERFORM 1 FROM public.person WHERE id=v_person FOR UPDATE;
  SELECT * INTO v_a FROM public.assertion WHERE id=p_assertion_id FOR UPDATE;
  IF v_a.id IS NULL OR v_a.target_type IS DISTINCT FROM 'fact' THEN RAISE EXCEPTION 'PAASTAND_DRIFT'; END IF;
  SELECT * INTO v_f FROM public.fact WHERE id=v_a.target_id FOR SHARE;
  IF v_f.id IS NULL OR v_f.subjekt_type IS DISTINCT FROM 'person' OR v_f.subjekt_id IS DISTINCT FROM v_person THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- Drift: the target exactly as the editor showed it.
  SELECT c.valgt_assertion_id INTO v_valgt FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id=v_f.id;
  v_sources := ARRAY(SELECT DISTINCT c.source_id FROM public.citation c
                      WHERE c.assertion_id=v_a.id AND c.source_id IS NOT NULL ORDER BY 1);
  v_null_source := EXISTS (SELECT 1 FROM public.citation c WHERE c.assertion_id=v_a.id AND c.source_id IS NULL);
  IF p_forventet IS NULL OR jsonb_typeof(p_forventet)<>'object'
     OR NOT (p_forventet ?& ARRAY['fact_id','faktatype','vaerdi_tekst','date_raw','valgt_assertion_id',
                                   'citation_sources'])
     OR jsonb_typeof(p_forventet->'citation_sources')<>'array' THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;
  BEGIN
    v_forv_fact := (p_forventet->>'fact_id')::bigint;
    v_forv_valgt := (p_forventet->>'valgt_assertion_id')::bigint;
    v_forv_sources := ARRAY(SELECT DISTINCT e::bigint
                              FROM jsonb_array_elements_text(p_forventet->'citation_sources') e ORDER BY 1);
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END;
  IF v_forv_fact IS DISTINCT FROM v_f.id
     OR (p_forventet->>'faktatype') IS DISTINCT FROM v_f.faktatype
     OR (p_forventet->>'vaerdi_tekst') IS DISTINCT FROM v_a.vaerdi_tekst
     OR (p_forventet->>'date_raw') IS DISTINCT FROM v_a.date_raw
     OR v_forv_valgt IS DISTINCT FROM v_valgt
     OR v_forv_sources IS DISTINCT FROM v_sources THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- What can be corrected here: an imported source assertion with exactly one source, not the parent-family slot.
  IF v_f.faktatype='forældrefamilie' THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
  IF v_a.uforanderlig IS FALSE OR cardinality(v_sources)=0 THEN RAISE EXCEPTION 'PAASTAND_IKKE_KILDEPAASTAND'; END IF;
  IF cardinality(v_sources)<>1 OR v_null_source THEN RAISE EXCEPTION 'PAASTAND_KILDE_DELT'; END IF;
  -- The quality sheet's reach: red_person_grid's external_anchor (exactly one anchor, and it is stable) and the
  -- assertion red_ret_ocr_felt would pick (the only chosen, settled assertion of this type cited by the anchor's
  -- source). Only that exact assertion is sent to the sheet; any other source assertion is corrected here, so an
  -- editor is never sent to a sheet that cannot reach it.
  IF v_f.faktatype IN ('navn','fødsel','død') AND EXISTS (
       SELECT 1 FROM (
         SELECT count(*) AS n,
                count(*) FILTER (WHERE s.import_key IS NOT NULL AND pei.record_key IS NOT NULL) AS n_stabil,
                max(pei.source_id) AS source_id
           FROM public.person_external_id pei LEFT JOIN public.source s ON s.id=pei.source_id
          WHERE pei.person_id=v_person) x
        WHERE x.n=1 AND x.n_stabil=1 AND x.source_id=v_sources[1])
     AND v_a.id=(SELECT CASE WHEN count(DISTINCT a2.id)=1 THEN min(a2.id) END
                   FROM public.fact f2
                   JOIN public.conclusion c2 ON c2.target_type='fact' AND c2.target_id=f2.id AND c2.status='afklaret'
                   JOIN public.assertion a2 ON a2.id=c2.valgt_assertion_id
                   JOIN public.citation ci2 ON ci2.assertion_id=a2.id AND ci2.source_id=v_sources[1]
                  WHERE f2.subjekt_type='person' AND f2.subjekt_id=v_person AND f2.faktatype=v_f.faktatype) THEN
    RAISE EXCEPTION 'PAASTAND_BRUG_KVALITETSARK';
  END IF;

  -- The new value: exactly one of the two forms, matching what the assertion holds.
  IF p_ny IS NULL OR jsonb_typeof(p_ny)<>'object' THEN RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG'; END IF;
  v_keys := ARRAY(SELECT k COLLATE "C" FROM jsonb_object_keys(p_ny) k ORDER BY 1);
  IF v_keys=ARRAY['vaerdi_tekst'] THEN
    v_kind := 'text';
    IF v_a.vaerdi_tekst IS NULL OR jsonb_typeof(p_ny->'vaerdi_tekst')<>'string'
       OR nullif(btrim(p_ny->>'vaerdi_tekst'),'') IS NULL THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END IF;
    v_new_vaerdi := p_ny->>'vaerdi_tekst';
    v_new_raw := v_a.date_raw;
    IF v_new_vaerdi=v_a.vaerdi_tekst THEN RAISE EXCEPTION 'PAASTAND_VAERDI_UAENDRET'; END IF;
  ELSIF v_keys=ARRAY['date_certainty','date_max','date_min','date_qualifier','date_raw'] THEN
    v_kind := 'date';
    -- The type checks stand alone: Postgres does not guarantee OR order.
    IF v_a.date_raw IS NULL OR jsonb_typeof(p_ny->'date_raw')<>'string'
       OR nullif(btrim(p_ny->>'date_raw'),'') IS NULL
       OR jsonb_typeof(p_ny->'date_min') NOT IN ('string','null')
       OR jsonb_typeof(p_ny->'date_max') NOT IN ('string','null')
       OR jsonb_typeof(p_ny->'date_qualifier') NOT IN ('string','null')
       OR jsonb_typeof(p_ny->'date_certainty') NOT IN ('string','null') THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END IF;
    BEGIN
      v_new_min := (p_ny->>'date_min')::date;
      v_new_max := (p_ny->>'date_max')::date;
    EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_text_representation THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END;
    v_new_qual := p_ny->>'date_qualifier';
    v_new_cert := p_ny->>'date_certainty';
    -- The qualifiers and certainties the web's normaliserOcrDato can produce (or none).
    IF v_new_min>v_new_max
       OR (v_new_qual IS NOT NULL AND v_new_qual NOT IN ('exact','before','after','between','about','floruit'))
       OR (v_new_cert IS NOT NULL AND v_new_cert NOT IN ('certain','uncertain','ambiguous')) THEN
      RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
    END IF;
    v_new_raw := p_ny->>'date_raw';
    v_new_vaerdi := v_a.vaerdi_tekst;
    IF v_new_raw=v_a.date_raw THEN RAISE EXCEPTION 'PAASTAND_VAERDI_UAENDRET'; END IF;
  ELSE
    RAISE EXCEPTION 'PAASTAND_VAERDI_UGYLDIG';
  END IF;

  -- No silent loss: every currently valid binding on the target must still hold with the new value.
  IF EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
     WHERE p.target_type='assertion' AND p.target_id=v_a.id
       AND private.assertion_binding_current(p.id)
       AND NOT private.binding_value_matches(r.value_kind,cur.value,v_new_vaerdi,v_new_raw)
  ) THEN
    RAISE EXCEPTION 'PAASTAND_BINDING_BRYDES';
  END IF;

  SELECT coalesce(pr.navn,pr.email,v_actor::text) INTO v_actor_navn FROM public.profiles pr WHERE pr.id=v_actor;
  v_actor_navn := coalesce(v_actor_navn,'ukendt');
  v_foer := jsonb_build_object('vaerdi_tekst',v_a.vaerdi_tekst,'date_raw',v_a.date_raw,'date_min',v_a.date_min,
              'date_max',v_a.date_max,'date_qualifier',v_a.date_qualifier,'date_certainty',v_a.date_certainty);
  v_cs := public.begin_change_set('red_ret_ocr_paastand',format('Paastand %s: ocr',v_a.id),'person',v_f.subjekt_id);
  IF v_kind='text' THEN
    UPDATE public.assertion SET vaerdi_tekst=v_new_vaerdi WHERE id=v_a.id;
  ELSE
    UPDATE public.assertion SET date_raw=v_new_raw,date_min=v_new_min,date_max=v_new_max,date_qualifier=v_new_qual,
           date_certainty=v_new_cert
     WHERE id=v_a.id;
  END IF;
  SELECT jsonb_build_object('vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'date_min',a.date_min,
           'date_max',a.date_max,'date_qualifier',a.date_qualifier,'date_certainty',a.date_certainty)
    INTO v_efter FROM public.assertion a WHERE a.id=v_a.id;
  INSERT INTO public.paastand_korrektion(assertion_id,interpretation_id,grund,foer,efter,change_set_id,actor_id,actor_navn)
    VALUES (v_a.id,NULL,'ocr',v_foer,v_efter,v_cs,v_actor,v_actor_navn)
    RETURNING id INTO v_kid;
  RETURN jsonb_build_object('assertion_id',v_a.id,'grund','ocr','foer',v_foer,'efter',v_efter,
    'change_set_id',v_cs,'korrektion_id',v_kid);
END $function$
;

-- e1f642ce: public.red_ret_paastand (samme signatur; CREATE OR REPLACE bevarer prods ACL)
CREATE OR REPLACE FUNCTION public.red_ret_paastand(p_assertion_id bigint, p_forventet jsonb, p_grund text, p_interpretation_id uuid, p_dato jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_navn text;
  v_int private.interpretation%ROWTYPE;
  v_a public.assertion%ROWTYPE;
  v_f public.fact%ROWTYPE;
  v_person bigint;
  v_valgt bigint;
  v_sources bigint[];
  v_forv_sources bigint[];
  v_forv_fact bigint;
  v_forv_valgt bigint;
  v_value_kind text;
  v_n_kinds integer;
  v_new text;
  v_old text;
  v_new_vaerdi text;
  v_new_raw text;
  v_new_min date;
  v_new_max date;
  v_new_qual text;
  v_new_cert text;
  v_foer jsonb;
  v_efter jsonb;
  v_cs bigint;
  v_kid bigint;
BEGIN
  IF v_actor IS NULL OR public.current_rolle() IS DISTINCT FROM 'redaktion' THEN
    RAISE EXCEPTION 'PAASTAND_ROLLE_FORBUDT';
  END IF;
  IF p_grund IS NULL OR p_grund NOT IN ('bogen_har_ret','linjeskift-v1') THEN
    RAISE EXCEPTION 'PAASTAND_GRUND_UGYLDIG';
  END IF;

  -- Lock order follows the promotion writer: interpretation, identity, then person and assertion/fact.
  SELECT * INTO v_int FROM private.interpretation WHERE id=p_interpretation_id FOR SHARE;
  IF v_int.id IS NOT NULL THEN
    PERFORM 1 FROM private.source_persona_identity i WHERE i.source_persona_id=v_int.source_persona_id FOR SHARE;
  END IF;
  SELECT f.subjekt_id INTO v_person
    FROM public.assertion a JOIN public.fact f ON f.id=a.target_id
   WHERE a.id=p_assertion_id AND a.target_type='fact' AND f.subjekt_type='person';
  IF v_person IS NOT NULL THEN
    PERFORM 1 FROM public.person WHERE id=v_person FOR UPDATE;
  END IF;
  SELECT * INTO v_a FROM public.assertion WHERE id=p_assertion_id FOR UPDATE;
  IF v_a.id IS NULL OR v_a.target_type IS DISTINCT FROM 'fact' THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;
  SELECT * INTO v_f FROM public.fact WHERE id=v_a.target_id FOR SHARE;
  IF v_f.id IS NULL OR v_f.subjekt_type IS DISTINCT FROM 'person' OR v_f.subjekt_id IS DISTINCT FROM v_person THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- Drift: the target exactly as the card showed it.
  SELECT c.valgt_assertion_id INTO v_valgt FROM public.conclusion c WHERE c.target_type='fact' AND c.target_id=v_f.id;
  v_sources := ARRAY(SELECT DISTINCT c.source_id FROM public.citation c WHERE c.assertion_id=v_a.id ORDER BY 1);
  IF p_forventet IS NULL OR jsonb_typeof(p_forventet)<>'object'
     OR NOT (p_forventet ?& ARRAY['fact_id','faktatype','vaerdi_tekst','date_raw','valgt_assertion_id',
                                   'citation_sources'])
     OR jsonb_typeof(p_forventet->'citation_sources')<>'array' THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;
  BEGIN
    v_forv_fact := (p_forventet->>'fact_id')::bigint;
    v_forv_valgt := (p_forventet->>'valgt_assertion_id')::bigint;
    v_forv_sources := ARRAY(SELECT DISTINCT e::bigint
                              FROM jsonb_array_elements_text(p_forventet->'citation_sources') e ORDER BY 1);
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END;
  IF v_forv_fact IS DISTINCT FROM v_f.id
     OR (p_forventet->>'faktatype') IS DISTINCT FROM v_f.faktatype
     OR (p_forventet->>'vaerdi_tekst') IS DISTINCT FROM v_a.vaerdi_tekst
     OR (p_forventet->>'date_raw') IS DISTINCT FROM v_a.date_raw
     OR v_forv_valgt IS DISTINCT FROM v_valgt
     OR v_forv_sources IS DISTINCT FROM v_sources THEN
    RAISE EXCEPTION 'PAASTAND_DRIFT';
  END IF;

  -- Fact type: only types with an active assertion rule; the rule table gives the value kind.
  SELECT count(DISTINCT pp.value_kind),min(pp.value_kind) INTO v_n_kinds,v_value_kind
    FROM private.interpretation_predicate_promotable pp WHERE pp.expected_fact_type=v_f.faktatype;
  IF v_n_kinds<>1 OR v_value_kind NOT IN ('text','date_raw') THEN
    RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
  END IF;
  IF v_value_kind='text' THEN
    IF p_grund<>'bogen_har_ret' OR p_dato IS NOT NULL THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
  ELSIF p_grund='linjeskift-v1' THEN
    IF p_dato IS NOT NULL THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
  ELSE
    -- The type check stands alone: Postgres does not guarantee OR order, and jsonb_object_keys fails on a scalar.
    IF p_dato IS NULL OR jsonb_typeof(p_dato)<>'object' THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
    -- date_certainty is optional; every other key is required, and no other key is allowed. The typeof check on
    -- date_certainty only runs when the key is present: jsonb_typeof(NULL) NOT IN (...) is NULL and would pass.
    IF NOT (p_dato ?& ARRAY['date_min','date_max','date_qualifier'])
       OR jsonb_typeof(p_dato->'date_qualifier') NOT IN ('string','null')
       OR jsonb_typeof(p_dato->'date_min') NOT IN ('string','null')
       OR jsonb_typeof(p_dato->'date_max') NOT IN ('string','null')
       OR (p_dato ? 'date_certainty' AND jsonb_typeof(p_dato->'date_certainty') NOT IN ('string','null'))
       OR (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(p_dato - 'date_certainty') k)
            IS DISTINCT FROM ARRAY['date_max','date_min','date_qualifier'] THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END IF;
    BEGIN
      v_new_min := (p_dato->>'date_min')::date;
      v_new_max := (p_dato->>'date_max')::date;
    EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_text_representation THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END;
    IF v_new_min>v_new_max THEN RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG'; END IF;
    v_new_qual := p_dato->>'date_qualifier';
    -- The qualifiers validate.py:derive_date_info can produce (or none).
    IF v_new_qual IS NOT NULL AND v_new_qual NOT IN ('before','after','between','about','floruit') THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END IF;
    -- The certainty validate.py:derive_date_info can produce: 'uncertain' or none. A missing key gives NULL, as in
    -- red_ret_ocr_felt (date_certainty=p_korrigeret->>'certainty'): the correction replaces the parsed reading of the
    -- date, so a stale certainty must not survive it. The original stays in foer.
    v_new_cert := p_dato->>'date_certainty';
    IF v_new_cert IS NOT NULL AND v_new_cert<>'uncertain' THEN
      RAISE EXCEPTION 'PAASTAND_FAKTATYPE_UGYLDIG';
    END IF;
  END IF;

  -- Source: exactly one citing source.
  IF cardinality(v_sources)<>1 THEN RAISE EXCEPTION 'PAASTAND_KILDE_DELT'; END IF;

  -- The proposal: current version, proposed or accepted, this person, a predicate whose active rule gives this type.
  IF v_int.id IS NULL
     OR v_int.status NOT IN ('proposed','accepted')
     OR jsonb_typeof(v_int.value) IS DISTINCT FROM 'string'
     OR NOT EXISTS (SELECT 1 FROM private.interpretation_current ic WHERE ic.id=v_int.id)
     OR NOT EXISTS (SELECT 1 FROM private.interpretation_predicate_promotable pp
                     WHERE pp.predicate=v_int.predicate AND pp.expected_fact_type=v_f.faktatype)
     OR NOT EXISTS (SELECT 1 FROM private.source_persona_identity i
                     WHERE i.source_persona_id=v_int.source_persona_id AND i.decision_status='accepted'
                       AND i.canonical_person_id=v_f.subjekt_id) THEN
    RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS';
  END IF;
  -- One proposal corrects one assertion: no live correction (not undone, as red_paastand_historik defines it) and no
  -- currently valid binding from any version of this proposal on another assertion. Choosing the first pairing is the
  -- ceremony list's responsibility.
  IF EXISTS (SELECT 1 FROM public.paastand_korrektion k JOIN private.interpretation q ON q.id=k.interpretation_id
              WHERE q.interpretation_key=v_int.interpretation_key AND k.assertion_id<>v_a.id
                AND NOT EXISTS (SELECT 1 FROM public.change_set rv WHERE rv.reverterer_id=k.change_set_id))
     OR EXISTS (SELECT 1 FROM private.interpretation_promotion p JOIN private.interpretation q ON q.id=p.interpretation_id
                 WHERE q.interpretation_key=v_int.interpretation_key AND p.target_type='assertion'
                   AND p.target_id<>v_a.id AND private.assertion_binding_current(p.id)) THEN
    RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS';
  END IF;
  IF v_int.source_id IS DISTINCT FROM v_sources[1] THEN RAISE EXCEPTION 'PAASTAND_KILDE_DELT'; END IF;

  -- The new value is never free.
  IF p_grund='bogen_har_ret' THEN
    v_new := v_int.value #>> '{}';
    IF nullif(btrim(v_new),'') IS NULL THEN RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS'; END IF;
  ELSE
    v_new := private.saml_blanktegn_v1(v_a.date_raw);
    -- The collapsed value must equal the proposal exactly as binding validity defines equality.
    IF NOT private.binding_value_matches('date_raw',v_int.value,NULL,v_new) THEN
      RAISE EXCEPTION 'PAASTAND_FORSLAG_UOVERENS';
    END IF;
  END IF;
  v_old := CASE v_value_kind WHEN 'text' THEN v_a.vaerdi_tekst ELSE v_a.date_raw END;
  IF v_new IS NOT DISTINCT FROM v_old OR nullif(v_new,'') IS NULL THEN
    RAISE EXCEPTION 'PAASTAND_VAERDI_UAENDRET';
  END IF;
  IF v_int.predicate='person.name' AND private.navn_forkortes(v_old,v_new) IS TRUE THEN
    RAISE EXCEPTION 'PAASTAND_NAVN_FORKORTES';
  END IF;
  v_new_vaerdi := CASE v_value_kind WHEN 'text' THEN v_new ELSE v_a.vaerdi_tekst END;
  v_new_raw := CASE v_value_kind WHEN 'text' THEN v_a.date_raw ELSE v_new END;

  -- No silent loss: every currently valid binding on the target must still hold with the new value.
  IF EXISTS (
    SELECT 1
      FROM private.interpretation_promotion p
      JOIN private.interpretation q ON q.id=p.interpretation_id
      JOIN private.interpretation_current cur
        ON cur.interpretation_key=q.interpretation_key AND cur.id=p.interpretation_id
      JOIN private.interpretation_promotion_rule r ON r.rule_key=p.rule_key AND r.rule_version=p.rule_version
     WHERE p.target_type='assertion' AND p.target_id=v_a.id
       AND private.assertion_binding_current(p.id)
       AND NOT private.binding_value_matches(r.value_kind,cur.value,v_new_vaerdi,v_new_raw)
  ) THEN
    RAISE EXCEPTION 'PAASTAND_BINDING_BRYDES';
  END IF;

  SELECT coalesce(pr.navn,pr.email,v_actor::text) INTO v_actor_navn FROM public.profiles pr WHERE pr.id=v_actor;
  v_actor_navn := coalesce(v_actor_navn,'ukendt');
  v_foer := jsonb_build_object('vaerdi_tekst',v_a.vaerdi_tekst,'date_raw',v_a.date_raw,'date_min',v_a.date_min,
              'date_max',v_a.date_max,'date_qualifier',v_a.date_qualifier,'date_certainty',v_a.date_certainty);
  v_cs := public.begin_change_set('red_ret_paastand',format('Paastand %s: %s',v_a.id,p_grund),'person',v_f.subjekt_id);
  IF v_value_kind='text' THEN
    UPDATE public.assertion SET vaerdi_tekst=v_new WHERE id=v_a.id;
  ELSIF p_grund='bogen_har_ret' THEN
    UPDATE public.assertion SET date_raw=v_new,date_min=v_new_min,date_max=v_new_max,date_qualifier=v_new_qual,
           date_certainty=v_new_cert
     WHERE id=v_a.id;
  ELSE
    UPDATE public.assertion SET date_raw=v_new WHERE id=v_a.id;
  END IF;
  SELECT jsonb_build_object('vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,'date_min',a.date_min,
           'date_max',a.date_max,'date_qualifier',a.date_qualifier,'date_certainty',a.date_certainty)
    INTO v_efter FROM public.assertion a WHERE a.id=v_a.id;
  INSERT INTO public.paastand_korrektion(assertion_id,interpretation_id,grund,foer,efter,change_set_id,actor_id,actor_navn)
    VALUES (v_a.id,v_int.id,p_grund,v_foer,v_efter,v_cs,v_actor,v_actor_navn)
    RETURNING id INTO v_kid;
  RETURN jsonb_build_object('assertion_id',v_a.id,'grund',p_grund,'foer',v_foer,'efter',v_efter,
    'change_set_id',v_cs,'korrektion_id',v_kid);
END $function$
;

-- Hjælperne til sidst: intet kalder dem længere.
DROP FUNCTION private.red_kildecitation(bigint,text,boolean,text);
DROP FUNCTION private.source_pdf_side(bigint,text);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
