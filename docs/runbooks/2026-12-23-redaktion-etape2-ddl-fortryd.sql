\set ON_ERROR_STOP on
-- Redaktion etape 2 (#552): tilbagerulning af blokken redaktion-etape2. Bringer funktionerne tilbage til 6207b77d (prods SQL før
-- blokken): 4 erstattede funktioner får basens krop, indstillinger og rettigheder (1 af dem med sin gamle signatur), og 2
-- nye funktioner fjernes. Ingen data ændres.
--
-- GENERERET af tools/redaktion-etape2-ddl/gen-fortryd.sh; redigér ikke i hånden. Opgraderingstesten sammenligner med generatoren.
--
-- KØRES I ÉN TRANSAKTION: psql -X -1 -v ON_ERROR_STOP=1 -f <denne fil>. Så ruller enhver fejl alt tilbage, og intet står halvt.
-- Filen har ingen BEGIN/COMMIT og stopper før den første ændring, hvis den ikke køres i en transaktion.
-- KUN MED PSQL: første linje er en psql-kommando, så filen kan ikke køres gennem MCP (supabase-write) eller Supabases SQL-editor.
-- Projektejerens vej er zsh tools/redaktion-etape2-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det (runbookens afsnit 6).
--
-- EMBEDER: findes der embeder, som redaktionen selv har tilføjet med red_tilfoej_embede, stopper filen med antallet. Basens
-- private.relationers_oprindelse kender dem ikke og ville kalde dem bogens, og så kunne de aldrig fjernes.
-- HISTORIK: gemte rettelser (red_ret_embede) og erstatninger (p_erstat_egen) bliver stående med deres data, men basens regel kender
-- dem ikke som handlinger: »Fortryd« forsvinder fra dem, til blokken lægges på igen. koer-blok.zsh skriver antallet.
-- KLIENTEN: web fra denne PR kalder de tre nye signaturer. Rul web tilbage FØR denne fil.
-- LÅSE: fortryd/slet-låsen tages alene (højst 2 s ventetid, ellers 55P03 og intet ændret), så intet embede kan komme til mellem
-- optællingen og COMMIT. Et kald, der allerede venter på låsen, går igennem bagefter; derfor må ingen gemme imens.
--
-- Stopper med ERRCODE 55000, uden at noget er ændret:
--   REDAKTION_ETAPE2_FORTRYD_TRANSAKTION  filen køres ikke i én transaktion
--   REDAKTION_ETAPE2_FORTRYD_DRIFT        en af blokkens funktioner mangler, er ændret siden eller ejes af en anden rolle (også når
--                                         blokken ikke er kørt, eller filen allerede er)
--   REDAKTION_ETAPE2_FORTRYD_EMBEDER      der findes embeder, som ellers blev umulige at fjerne
--   REDAKTION_ETAPE2_FORTRYD_SLUT         slutkontrollen finder ikke basens funktioner og rettigheder
SET LOCAL redaktion_etape2.fortryd = 'i_transaktion';
DO $fortryd_transaktion$
BEGIN
  IF current_setting('redaktion_etape2.fortryd', true) IS DISTINCT FROM 'i_transaktion' THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE2_FORTRYD_TRANSAKTION: filen skal køres i én transaktion (psql -1) — intet ændret' USING ERRCODE = '55000';
  END IF;
END
$fortryd_transaktion$;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog, public;

-- Blokkens 6 funktioner skal være præcis dem, der blev rullet ud: er en af dem ændret siden, ville basens krop overskrive den
-- nyere rettelse.
DO $fortryd_drift$
DECLARE v_afvig text; v_embeder bigint;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('daa-fortryd-slet', 0));
  SELECT string_agg(b.sig || CASE WHEN p.oid IS NULL THEN ' (mangler)' ELSE '' END, ', ') INTO v_afvig FROM (VALUES
    ('private.historik_handling_regel()', '2b7f41af6078f380b5cf5de40baab4bd', 'search_path=pg_catalog, public, private'),
    ('private.historik_linjer_for(bigint[],text,bigint)', 'cd2880b6068f408c771e648326332b4d', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off'),
    ('private.relationers_oprindelse(bigint[])', '15f036f2a8c77aef2b7d65b0b2810e0a', 'search_path=pg_catalog, public, private'),
    ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)', 'b288d5946b1a0c1142f3d4302dc28907', 'search_path=public'),
    ('public.red_ret_embede(bigint,text,text,boolean,jsonb)', '5eb610c9e3daf165996bd43ee9628fc3', 'search_path=public'),
    ('public.red_tilfoej_embede(bigint,bigint,text,text,boolean,bigint,text,text)', '62fe48149dd05996a44978218961c2a8', 'search_path=public')
    ) AS b(sig, body, config)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> b.body OR array_to_string(p.proconfig, ', ') IS DISTINCT FROM b.config
      OR p.proowner <> (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user);
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE2_FORTRYD_DRIFT: afviger fra blokken: % — stop og afklar; intet ændret', v_afvig USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_embeder FROM private.relationers_oprindelse(
      (SELECT array_agg(r.id) FROM public.relation r WHERE r.subjekt_type = 'person' AND r.objekt_type = 'organisation')) o
   WHERE o.oprindelse = 'redaktion';
  IF v_embeder > 0 THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE2_FORTRYD_EMBEDER: % embeder er tilføjet af redaktionen og ville blive umulige at fjerne; intet ændret', v_embeder USING ERRCODE = '55000';
  END IF;
END
$fortryd_drift$;

-- 1. De 3 erstattede funktioner med uændret signatur.
CREATE OR REPLACE FUNCTION private.historik_handling_regel()
 RETURNS TABLE(prioritet integer, handling text, operation text, tabeller text[], kraever text, hovedtabel text, maks integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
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
    ('red_edit_oplysning', ARRAY['assertion','citation','conclusion'], 'assertion', 1),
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
END $function$
;
REVOKE ALL ON FUNCTION private.historik_handling_regel() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.historik_linjer_for(p_event_ids bigint[], p_type text, p_id bigint)
 RETURNS TABLE(change_set_id bigint, linjer jsonb, antal_linjer bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
 SET enable_nestloop TO 'off'
 SET jit TO 'off'
AS $function$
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
    -- Påstande, sættet selv vælger (INSERT) eller sletter sammen med konklusionen (DELETE).
    SELECT DISTINCT h.cs, (h.e->>'valgt_assertion_id')::bigint AS id, 'INSERT' AS op FROM h WHERE h.tab = 'conclusion' AND h.op <> 'DELETE'
    UNION
    SELECT h.cs, (h.f->>'valgt_assertion_id')::bigint, 'DELETE' FROM h WHERE h.tab = 'conclusion' AND h.op = 'DELETE'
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
END $function$
;
REVOKE ALL ON FUNCTION private.historik_linjer_for(bigint[],text,bigint) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.relationers_oprindelse(p_relation_ids bigint[])
 RETURNS TABLE(relation_id bigint, oprindelse text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private'
AS $function$
BEGIN
  RETURN QUERY
  WITH paastand AS MATERIALIZED (
    SELECT a.target_id AS rel, a.id FROM public.assertion a
     WHERE a.target_type = 'relation' AND a.target_id = ANY (p_relation_ids) AND a.uforanderlig IS NOT FALSE
  ), oprettet AS MATERIALIZED (
    SELECT ce.change_set_id AS cs, ce.tabel AS tab, (ce.row_pk->>'id')::bigint AS id,
           CASE WHEN ce.tabel = 'conclusion' AND ce.efter->>'target_type' = 'relation' AND ce.efter->>'blaastemplet_af' = 'Redaktør (ejerforhold)'
                THEN (ce.efter->>'target_id')::bigint END AS maal
      FROM public.change_set cs JOIN public.change_event ce ON ce.change_set_id = cs.id
     WHERE cs.operation = 'red_tilfoej_ejerforhold' AND ce.op = 'INSERT' AND ce.tabel IN ('assertion','relation','conclusion')
  ), egen AS MATERIALIZED (
    SELECT DISTINCT r.id AS rel, a.id
      FROM oprettet a
      JOIN oprettet r ON r.cs = a.cs AND r.tab = 'relation'
      JOIN oprettet k ON k.cs = a.cs AND k.tab = 'conclusion' AND k.maal = r.id
     WHERE a.tab = 'assertion'
  )
  SELECT x.id, CASE WHEN count(p.id) = 0 THEN 'ingen' WHEN bool_and(e.id IS NOT NULL) THEN 'redaktion' ELSE 'bog' END
    FROM (SELECT DISTINCT u.id FROM unnest(p_relation_ids) AS u(id)) x
    LEFT JOIN paastand p ON p.rel = x.id
    LEFT JOIN egen e ON e.rel = p.rel AND e.id = p.id
   GROUP BY x.id;
END $function$
;
REVOKE ALL ON FUNCTION private.relationers_oprindelse(bigint[]) FROM PUBLIC, anon, authenticated, service_role;

-- 2. Den nye signatur fjernes, før den gamle genskabes, så der aldrig står to. Den genskabte er et nyt objekt og får databasens
--    standardrettigheder; derfor lukkes alle fire roller, før authenticated får EXECUTE.
DROP FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean);

CREATE OR REPLACE FUNCTION public.red_edit_oplysning(p_assertion_id bigint, p_vaerdi text, p_date_raw text DEFAULT NULL::text, p_kilde_fritekst text DEFAULT NULL::text, p_source_id bigint DEFAULT NULL::bigint, p_side_trykt text DEFAULT NULL::text, p_bogens_ord boolean DEFAULT NULL::boolean, p_date_min date DEFAULT NULL::date, p_date_max date DEFAULT NULL::date, p_date_qualifier text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_old assertion; v_new bigint; v_cit bigint; v_k record;
  v_datotekst_aendret boolean; v_graenser_fra_kald boolean;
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
REVOKE ALL ON FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text) TO authenticated;

-- 3. De 2 nye funktioner (uden CASCADE).
DROP FUNCTION public.red_ret_embede(bigint,text,text,boolean,jsonb);
DROP FUNCTION public.red_tilfoej_embede(bigint,bigint,text,text,boolean,bigint,text,text);

-- 4. Slutkontrol: basens 4 kroppe, indstillinger og rettigheder, og ingen af blokkens 3 nye signaturer.
DO $fortryd_slut$
DECLARE v_afvig text;
BEGIN
  SELECT string_agg(b.sig, ', ') INTO v_afvig FROM (VALUES
    ('private.historik_handling_regel()', '3c2515a2df1d8469811f96d1cd15c58c', 'search_path=pg_catalog, public, private', ''),
    ('private.historik_linjer_for(bigint[],text,bigint)', 'cfd71c1c747fc6d4b50ec7d932c25fed', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off', ''),
    ('private.relationers_oprindelse(bigint[])', 'c7b824ebea9a0b4c2089b6560a6e5260', 'search_path=pg_catalog, public, private', ''),
    ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)', 'ace97a5606c8938314900497d0a36905', 'search_path=public', 'authenticated')
    ) AS b(sig, body, config, klient)
    LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
   WHERE p.oid IS NULL OR md5(p.prosrc) <> b.body OR array_to_string(p.proconfig, ', ') IS DISTINCT FROM b.config
      OR b.klient IS DISTINCT FROM (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE "C"), '') FROM (
           SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS navn
             FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
            WHERE x.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)) r);
  SELECT concat_ws(', ', v_afvig, string_agg(n.sig, ', ')) INTO v_afvig FROM unnest(ARRAY[
    'public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)',
    'public.red_ret_embede(bigint,text,text,boolean,jsonb)',
    'public.red_tilfoej_embede(bigint,bigint,text,text,boolean,bigint,text,text)'
    ]) AS n(sig) WHERE to_regprocedure(n.sig) IS NOT NULL;
  IF v_afvig <> '' THEN
    RAISE EXCEPTION 'REDAKTION_ETAPE2_FORTRYD_SLUT: funktionerne eller deres rettigheder er ikke basens: %', v_afvig USING ERRCODE = '55000';
  END IF;
END
$fortryd_slut$;

SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
SET LOCAL search_path TO DEFAULT;
NOTIFY pgrst, 'reload schema';
