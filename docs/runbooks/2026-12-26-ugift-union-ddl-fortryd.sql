-- FORTRYD DDL-blokken `ugift-union` (db-migrations.sql): de tre funktioner får kroppene fra før blokken (ordret, prods SQL efter §121), og
-- red_set_familie_type fjernes. Rører ingen data: en familie, der er sat til 'ugift union', bliver stående sådan, men vises igen som gift, og
-- rettelsen kan ikke længere fortrydes i redaktionen. Fortryd derfor sådanne rettelser i redaktionen først, hvis de også skal væk.
--
-- Kørsel: ÉN transaktion (psql -X -1), kun efter projektejerens ja. Bagefter er verify-enhederne `ugift-union` og `redaktion-etape1` i dette
-- checkout RØDE. Afprøvet af tests/sql/test-ugift-union-upgrade.sh.
--
-- Fail-closed (ERRCODE 55000, intet ændret):
--   UGIFT_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion
--   UGIFT_FORTRYD_TILSTAND     blokken er ikke i basen, er allerede fortrudt, eller en funktion er ændret siden
SET LOCAL ugift_union.ddl_fortryd = 'i_transaktion';
DO $ugift_fortryd_transaktion$
BEGIN
  IF current_setting('ugift_union.ddl_fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'UGIFT_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$ugift_fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';

DO $ugift_fortryd_vagt$
DECLARE v_r record;
BEGIN
  FOR v_r IN SELECT * FROM (VALUES
      ('public.red_set_familie_type(bigint,text)','02e55d9c02eeb9bbc84eb0d9912ba666'),
      ('private.historik_handling_regel()','7d2292e20bc49399e558f4380ed32c4c'),
      ('public.public_person_kreds(bigint)','1d4ecdbe2e5149cb3bc0e10514194806'),
      ('public.public_slaegt_familier()','5e2e96d24b5b0fdde2564d3189e8c552')) AS t(f,krop) LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = to_regprocedure(v_r.f) AND md5(prosrc) = v_r.krop) THEN
      RAISE EXCEPTION 'UGIFT_FORTRYD_TILSTAND: % er ikke, som blokken ugift-union lagde den — intet ændret', v_r.f USING ERRCODE = '55000';
    END IF;
  END LOOP;
END
$ugift_fortryd_vagt$;

DROP FUNCTION public.red_set_familie_type(bigint,text);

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

CREATE OR REPLACE FUNCTION public.public_person_kreds(p_person_id bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE
  v_kreds bigint[]:='{}'; v_nye bigint[]; v_led integer;
  v_egne bigint[]; v_foedt bigint[]; v_familier bigint[];
  v_art text; v_fakta jsonb; v_konklusioner jsonb; v_fakta_ids bigint[]; v_paastand_ids bigint[]; v_evidens jsonb:='{}';
BEGIN
  FOR v_trin IN 1..4 LOOP
    IF v_trin=1 THEN
      v_nye:=ARRAY(SELECT p.id FROM public.person p WHERE p.id=p_person_id);
      IF v_nye='{}' THEN RETURN NULL; END IF;
    ELSIF v_trin=2 THEN
      -- Personens ægteskaber med alle medlemmer, og forældrene i fødselsfamilierne. Roller sammenlignes med små bogstaver, som klienten gør.
      v_egne:=ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_kreds) AND lower(m.rolle)='partner');
      v_foedt:=ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_kreds) AND lower(m.rolle)='barn');
      v_nye:=ARRAY(SELECT DISTINCT m.person_id FROM public.family_member m
                    WHERE m.family_id=ANY(v_egne||v_foedt) AND (m.family_id=ANY(v_egne) OR lower(m.rolle)='partner')
                      AND NOT m.person_id=ANY(v_kreds));
    ELSIF v_trin=3 THEN
      -- Forældrene i fødselsfamilierne for alle, der er fundet indtil nu.
      v_foedt:=ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_kreds) AND lower(m.rolle)='barn');
      v_nye:=ARRAY(SELECT DISTINCT m.person_id FROM public.family_member m
                    WHERE m.family_id=ANY(v_foedt) AND lower(m.rolle)='partner' AND NOT m.person_id=ANY(v_kreds));
    ELSE
      -- Den anden part i en henvisning eller fejlpost.
      v_nye:=ARRAY(SELECT x.id FROM (
          SELECT r.objekt_id AS id FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person'
             AND r.rolle IN ('henviser_til','fejlpost_af') AND r.subjekt_id=ANY(v_kreds)
          UNION SELECT r.subjekt_id FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person'
             AND r.rolle IN ('henviser_til','fejlpost_af') AND r.objekt_id=ANY(v_kreds)) x
        WHERE NOT x.id=ANY(v_kreds));
    END IF;
    -- De fundnes øvrige poster: afklarede samme_som i begge retninger, ét led ad gangen. En ring standser, fordi kun nye id'er følges.
    v_led:=0;
    WHILE v_nye<>'{}' LOOP
      IF v_led>10 THEN RAISE EXCEPTION 'PERSON_KREDS_LED' USING ERRCODE='22023'; END IF;
      v_kreds:=v_kreds||v_nye;
      IF cardinality(v_kreds)>600 THEN RAISE EXCEPTION 'PERSON_KREDS_STOR' USING ERRCODE='22023'; END IF;
      v_nye:=ARRAY(SELECT x.id FROM (
          SELECT r.objekt_id AS id,r.id AS relation_id FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person'
             AND r.objekt_type='person' AND r.subjekt_id=ANY(v_nye)
          UNION ALL SELECT r.subjekt_id,r.id FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person'
             AND r.objekt_type='person' AND r.objekt_id=ANY(v_nye)) x
        WHERE NOT x.id=ANY(v_kreds) AND EXISTS (SELECT 1 FROM public.conclusion c
                WHERE c.target_type='relation' AND c.target_id=x.relation_id AND c.status='afklaret')
        GROUP BY x.id);
      v_led:=v_led+1;
    END LOOP;
  END LOOP;
  v_familier:=v_egne||v_foedt;

  -- Fakta → afklaret konklusion → valgt påstand. Hvert opslag har en id-liste.
  FOREACH v_art IN ARRAY ARRAY['skilsmisser','foedenavne','adelsnavne'] LOOP
    SELECT array_agg(f.id),jsonb_agg(jsonb_build_object('id',f.id,'subjekt_id',f.subjekt_id) ORDER BY f.id) INTO v_fakta_ids,v_fakta
      FROM public.fact f
     WHERE f.subjekt_type=CASE v_art WHEN 'skilsmisser' THEN 'family' WHEN 'foedenavne' THEN 'person' ELSE 'lineage' END
       AND f.faktatype=CASE v_art WHEN 'skilsmisser' THEN 'skilsmisse' WHEN 'foedenavne' THEN 'fødenavn' ELSE 'adelsnavn' END
       AND f.subjekt_id=ANY(CASE v_art WHEN 'skilsmisser' THEN v_familier WHEN 'foedenavne' THEN v_kreds
                                       ELSE ARRAY(SELECT l.id FROM public.lineage l) END);
    SELECT array_agg(c.valgt_assertion_id),
           jsonb_agg(jsonb_build_object('target_id',c.target_id,'valgt_assertion_id',c.valgt_assertion_id)
                     ||CASE v_art WHEN 'skilsmisser' THEN jsonb_build_object('status',c.status) ELSE '{}' END ORDER BY c.id)
      INTO v_paastand_ids,v_konklusioner
      FROM public.conclusion c WHERE c.target_type='fact' AND c.status='afklaret' AND c.target_id=ANY(v_fakta_ids);
    v_evidens:=v_evidens||jsonb_build_object(v_art,jsonb_build_object(
      'fakta',coalesce(v_fakta,'[]'),'konklusioner',coalesce(v_konklusioner,'[]'),
      'paastande',(SELECT coalesce(jsonb_agg(CASE v_art
             WHEN 'skilsmisser' THEN jsonb_build_object('id',a.id,'date_min',a.date_min,'date_max',a.date_max)
             ELSE jsonb_build_object('id',a.id,'vaerdi_tekst',a.vaerdi_tekst) END ORDER BY a.id),'[]')
           FROM public.assertion a WHERE a.id=ANY(v_paastand_ids))));
  END LOOP;

  RETURN jsonb_build_object(
    'version',1,
    'person_id',p_person_id,
    'personer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT p.id,p.visning_navn,p.visning_fuldt_navn,p.visning_foedt,p.visning_doed,p.visning_floruit,p.visning_titel,p.koen,p.privat,p.levende,
               -- BARN_ROLLER i packages/core/src/personNavn.ts: afgør »Unavngivet barn«, også når familien ikke er med i kredsen.
               EXISTS (SELECT 1 FROM public.family_member m WHERE m.person_id=p.id
                        AND lower(m.rolle) IN ('barn','adopteret_barn','plejebarn','stedbarn')) AS er_barn
          FROM public.person p WHERE p.id=ANY(v_kreds)) x),
    -- Ægteskabernes medlemmer og fødselsfamiliernes forældre er alle i kredsen; af fødselsfamiliernes børn kun dem, der er det.
    'familiemedlemmer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.family_id,x.person_id,x.rolle),'[]') FROM (
        SELECT m.family_id,m.person_id,m.rolle,m.ordinal,m.konfidens
          FROM public.family_member m WHERE m.family_id=ANY(v_familier) AND m.person_id=ANY(v_kreds)) x),
    'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',r.subjekt_id,'canonical',r.objekt_id) ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
         AND r.subjekt_id=ANY(v_kreds) AND r.objekt_id=ANY(v_kreds)
         AND EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=r.id AND c.status='afklaret')),
    'koordinater',(SELECT coalesce(jsonb_agg(to_jsonb(k) ORDER BY k.person_id,k.source_id),'[]')
        FROM public.public_person_koordinater_for(v_kreds) k),
    'postmarkeringer',(SELECT coalesce(jsonb_agg(jsonb_build_object('subjekt_id',r.subjekt_id,'objekt_id',r.objekt_id,'rolle',r.rolle)
                                                 ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person' AND r.rolle IN ('henviser_til','fejlpost_af')
         AND r.subjekt_id=ANY(v_kreds) AND r.objekt_id=ANY(v_kreds)),
    'linjer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT l.id,l.source_id,l.kode,l.navn,l.canonical_label,l.slaegt_id,l.slaegtsnavn,l.parent_lineage_id FROM public.lineage l) x),
    'skemaer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT s.id,s.slaegt_id,s.source_id,s.kind FROM public.lineage_scheme s) x),
    'skemaindgange',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT e.id,e.scheme_id,e.code,e.label FROM public.lineage_scheme_entry e) x),
    'skemalinjer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.entry_id,x.lineage_id,x.relation_kind),'[]') FROM (
        SELECT e.entry_id,e.lineage_id,e.relation_kind FROM public.lineage_scheme_entry_lineage e) x),
    'kilder',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT s.id,s.slags,s.titel,s.udgave,s.aar,s.ekstern FROM public.source s) x)
  )||v_evidens;
END $$;

CREATE OR REPLACE FUNCTION public.public_slaegt_familier()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET plan_cache_mode=force_generic_plan AS $$
DECLARE
  v_art text; v_fakta jsonb; v_konklusioner jsonb; v_fakta_ids bigint[]; v_paastand_ids bigint[]; v_evidens jsonb:='{}';
BEGIN
  -- Fakta → afklaret konklusion → valgt påstand, som i public_person_kreds.
  FOREACH v_art IN ARRAY ARRAY['skilsmisser','foedenavne','adelsnavne','foraeldre_ukendt'] LOOP
    SELECT array_agg(f.id),jsonb_agg(jsonb_build_object('id',f.id,'subjekt_id',f.subjekt_id) ORDER BY f.id) INTO v_fakta_ids,v_fakta
      FROM public.fact f
     WHERE f.subjekt_type=CASE v_art WHEN 'skilsmisser' THEN 'family' WHEN 'adelsnavne' THEN 'lineage' ELSE 'person' END
       AND f.faktatype=CASE v_art WHEN 'skilsmisser' THEN 'skilsmisse' WHEN 'foedenavne' THEN 'fødenavn' WHEN 'adelsnavne' THEN 'adelsnavn'
                                  ELSE 'forældre_ukendt' END;
    SELECT array_agg(c.valgt_assertion_id),
           jsonb_agg(jsonb_build_object('target_id',c.target_id,'valgt_assertion_id',c.valgt_assertion_id)
                     ||CASE v_art WHEN 'skilsmisser' THEN jsonb_build_object('status',c.status) ELSE '{}' END ORDER BY c.id)
      INTO v_paastand_ids,v_konklusioner
      FROM public.conclusion c WHERE c.target_type='fact' AND c.status='afklaret' AND c.target_id=ANY(v_fakta_ids);
    v_evidens:=v_evidens||jsonb_build_object(v_art,jsonb_build_object(
      'fakta',coalesce(v_fakta,'[]'),'konklusioner',coalesce(v_konklusioner,'[]'),
      'paastande',(SELECT coalesce(jsonb_agg(CASE v_art
             WHEN 'skilsmisser' THEN jsonb_build_object('id',a.id,'date_min',a.date_min,'date_max',a.date_max)
             ELSE jsonb_build_object('id',a.id,'vaerdi_tekst',a.vaerdi_tekst) END ORDER BY a.id),'[]')
           FROM public.assertion a WHERE a.id=ANY(v_paastand_ids)))
      ||CASE v_art WHEN 'foraeldre_ukendt' THEN jsonb_build_object('henvisninger',(SELECT coalesce(jsonb_agg(jsonb_build_object(
             'assertion_id',t.assertion_id,'citat_tekst',t.citat_tekst,'source_id',t.source_id,'side_trykt',public.side_trykt(t),
             'source',(SELECT jsonb_build_object('udgave',s.udgave,'titel',s.titel) FROM public.source s WHERE s.id=t.source_id)) ORDER BY t.id),'[]')
           FROM public.citation t WHERE t.assertion_id=ANY(v_paastand_ids))) ELSE '{}' END);
  END LOOP;
  RETURN jsonb_build_object(
    'version',1,
    'familiemedlemmer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.family_id,x.person_id,x.rolle),'[]') FROM (
        SELECT m.family_id,m.person_id,m.rolle,m.ordinal,m.konfidens FROM public.family_member m) x),
    'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',r.subjekt_id,'canonical',r.objekt_id) ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
         AND EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=r.id AND c.status='afklaret')),
    'postmarkeringer',(SELECT coalesce(jsonb_agg(jsonb_build_object('subjekt_id',r.subjekt_id,'objekt_id',r.objekt_id,'rolle',r.rolle) ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person' AND r.rolle IN ('henviser_til','fejlpost_af'))
  )||v_evidens;
END $$;

NOTIFY pgrst, 'reload schema';
