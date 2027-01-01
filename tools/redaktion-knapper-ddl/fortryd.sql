-- TILBAGERULNING af blokken redaktion-knapper (db-migrations.sql, #552, #555). Kan køres to gange. De tre funktioner og vagten på våben fjernes, og historikkens liste over
-- handlinger bliver som før. Ingen data ændres: et våben, der er oprettet, og et forhold, der er fjernet, bliver, som de er.
-- Viser hjemmesiden allerede de to knapper, skal den udgave rulles tilbage først.
\set ON_ERROR_STOP on
SET LOCAL lock_timeout='3s';
DROP TRIGGER IF EXISTS trg_vaaben_slet_i_brug ON public.coat_of_arms;
DROP FUNCTION IF EXISTS private.vaaben_slet_i_brug();
DROP FUNCTION IF EXISTS public.red_slet_familie(bigint);
DROP FUNCTION IF EXISTS public.red_opret_vaaben(text,text);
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
    ('red_tilfoej_navneform', ARRAY['fact','assertion','citation','conclusion'], 'assertion', 1),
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
SET LOCAL lock_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
