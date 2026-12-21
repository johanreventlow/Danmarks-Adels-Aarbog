-- Redaktion etape 1 (#552): hvor hurtig er historikken? Køres efter blokken redaktion-etape1, uden -1/--single-transaction:
--   psql -X -d <base> -f tools/redaktion-etape1-ddl/maal.sql
-- Læser kun (to READ ONLY-transaktioner) og udskriver KUN linjer på formen
--   MAAL <navn> <tal> ms      og      ANTAL <navn> <helt tal>
-- aldrig id'er, navne, tekst eller JSON: en kopi af prod rummer oplysninger om nulevende. Fejl vises kun som SQLSTATE
-- (VERBOSITY sqlstate), fordi en fejltekst kan bære data. Målene vælges af scriptet selv og står kun i psql-variabler.
--   Fejlkoder: E1M01 = et mål mangler (basen har ikke data nok til målingen), E1M02 = et målt kald gav intet svar.
--   Findes der ingen redaktør i profiles, stopper psql med »no rows returned for \gset«.
--
-- MAAL historik_foerste_kald   det allerførste kald i en ny forbindelse (kompilering og planlægning med); ét tal.
-- MAAL <navn>_median/_maks     5 kald i træk i samme forbindelse, efter det første.
--   historik_person/gods/sted  posten med flest hændelser: side 1 (50 sæt) og side 2 (kun når den findes)
--   historik_stoerste_saet     siden med det sæt øverst, der har en handling og flest poster (alle poster kommer med)
--   historik_uden_handling     siden med det sæt uden handling øverst, hvis hændelser vedrører flest personer
--   historik_publicering       siden med det sæt øverst, der har flest tekstpubliceringer
--   historik_gods_ejerforhold  godset med flest af bogens ejerforhold
--   relation_oprindelse        red_relation_oprindelse med 500 ejerforhold (godset ovenfor først)
--   min_handling_ukendt        red_min_handling med en tilfældig nøgle
--   min_handling_almindelig    red_min_handling på redaktørens nyeste sæt med en nøgle; findes intet (en frisk prod-kopi), måles
--                              det samme opslag på det nyeste sæt med en handling (ANTAL min_handling_med_noegle siger hvilket)
-- ANTAL <navn>_saet/_byte       sæt i svaret og svarets størrelse; resten er forklaret, hvor de udskrives.
\set ON_ERROR_STOP on
\set QUIET on
\set ECHO none
\set ECHO_HIDDEN off
\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
\timing off
\pset pager off
\pset format unaligned
\pset tuples_only on

-- =====================================================================================================================
-- 1. Vælg målene. Det sker i sin egen forbindelse, fordi valget selv bruger historikkens funktioner.
-- =====================================================================================================================
-- \gset fjerner variablen, når værdien er NULL; derfor bliver et manglende mål til en tom streng.
BEGIN READ ONLY;
SET LOCAL statement_timeout = '110s';
SET LOCAL client_min_messages = error;
SELECT set_config('request.jwt.claim.sub', p.id::text, true) AS maal_uid
  FROM public.profiles p WHERE p.rolle = 'redaktion'
 ORDER BY EXISTS (SELECT 1 FROM public.change_set cs WHERE cs.actor_id = p.id AND cs.handling_noegle IS NOT NULL) DESC, p.id LIMIT 1 \gset

-- Posten med flest hændelser pr. type (kun poster, der findes).
WITH antal AS (
  SELECT h.post_type AS t, h.post_id AS i, count(DISTINCT h.event_id) AS n
    FROM private.historik_event_poster(NULL) h WHERE h.post_type IN ('person','estate','place') GROUP BY 1, 2
), bedst AS (
  SELECT DISTINCT ON (a.t) a.t, a.i, a.n FROM antal a WHERE private.historik_post_findes(a.t, a.i) ORDER BY a.t, a.n DESC, a.i DESC
)
SELECT coalesce(max(b.i) FILTER (WHERE b.t = 'person')::text, '') AS maal_person, coalesce(max(b.n) FILTER (WHERE b.t = 'person'), 0) AS maal_person_n,
       coalesce(max(b.i) FILTER (WHERE b.t = 'estate')::text, '') AS maal_gods, coalesce(max(b.n) FILTER (WHERE b.t = 'estate'), 0) AS maal_gods_n,
       coalesce(max(b.i) FILTER (WHERE b.t = 'place')::text, '') AS maal_sted, coalesce(max(b.n) FILTER (WHERE b.t = 'place'), 0) AS maal_sted_n
  FROM bedst b \gset

-- De brede sæt. Et sæt måles ved at hente siden, der begynder med det (p_foer_id = sættets id + 1), set fra en person i det.
WITH ep AS MATERIALIZED (
  SELECT DISTINCT h.change_set_id AS cs, h.post_type AS t, h.post_id AS i FROM private.historik_event_poster(NULL) h
   WHERE h.post_type IN ('person','estate','place','organisation','media') AND private.historik_post_findes(h.post_type, h.post_id)
), handling AS MATERIALIZED (
  SELECT h.change_set_id AS cs FROM private.historik_handling_for((SELECT array_agg(cs.id) FROM public.change_set cs)) h
), bredde AS (
  SELECT ep.cs, count(*) AS n, count(*) FILTER (WHERE ep.t = 'person') AS personer, max(ep.i) FILTER (WHERE ep.t = 'person') AS person
    FROM ep GROUP BY ep.cs
), stoerst AS (
  SELECT b.* FROM bredde b WHERE b.cs IN (SELECT handling.cs FROM handling) AND b.person IS NOT NULL ORDER BY b.n DESC, b.cs DESC LIMIT 1
), uden AS (
  SELECT b.* FROM bredde b WHERE b.cs NOT IN (SELECT handling.cs FROM handling) AND b.person IS NOT NULL ORDER BY b.personer DESC, b.cs DESC LIMIT 1
), publ AS (
  SELECT ev.change_set_id AS cs, count(*) AS n, max(n.subjekt_id) AS person
    FROM private.narrative_publication_event ev JOIN public.narrative n ON n.id = ev.narrative_id AND n.subjekt_type = 'person'
   GROUP BY 1 ORDER BY 2 DESC, 1 DESC LIMIT 1
)
SELECT coalesce((SELECT cs::text FROM stoerst), '') AS maal_st_cs, coalesce((SELECT person::text FROM stoerst), '') AS maal_st_p,
       coalesce((SELECT n FROM stoerst), 0) AS maal_st_n,
       coalesce((SELECT cs::text FROM uden), '') AS maal_ud_cs, coalesce((SELECT person::text FROM uden), '') AS maal_ud_p,
       coalesce((SELECT personer FROM uden), 0) AS maal_ud_n,
       coalesce((SELECT cs::text FROM publ), '') AS maal_pu_cs, coalesce((SELECT person::text FROM publ), '') AS maal_pu_p,
       coalesce((SELECT n FROM publ), 0) AS maal_pu_n \gset

-- Godset med flest af bogens ejerforhold, og 500 ejerforhold med en uforanderlig påstand (godsets egne først).
WITH bog AS MATERIALIZED (
  SELECT r.id, r.objekt_id AS gods FROM public.relation r
   WHERE r.subjekt_type = 'person' AND r.objekt_type = 'estate'
     AND EXISTS (SELECT 1 FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = r.id AND a.uforanderlig IS NOT FALSE)
), gods AS (
  SELECT bog.gods, count(*) AS n FROM bog GROUP BY 1 ORDER BY 2 DESC, 1 DESC LIMIT 1
)
SELECT coalesce((SELECT gods.gods::text FROM gods), '') AS maal_eg, coalesce((SELECT gods.n FROM gods), 0) AS maal_eg_n,
       coalesce((SELECT array_agg(x.id)::text FROM (SELECT bog.id FROM bog ORDER BY (bog.gods = (SELECT gods.gods FROM gods)) DESC, bog.id LIMIT 500) x),
                '') AS maal_rel \gset

-- Et almindeligt sæt til red_min_handling: redaktørens nyeste med en nøgle, og det nyeste med en handling og højst fem hændelser.
SELECT coalesce((SELECT cs.handling_noegle::text FROM public.change_set cs WHERE cs.actor_id = auth.uid() AND cs.handling_noegle IS NOT NULL
                  ORDER BY cs.id DESC LIMIT 1), '') AS maal_noegle,
       coalesce((SELECT h.change_set_id::text
                   FROM private.historik_handling_for((SELECT array_agg(x.id) FROM (SELECT cs.id FROM public.change_set cs ORDER BY cs.id DESC LIMIT 2000) x)) h
                  WHERE (SELECT count(*) FROM public.change_event ce WHERE ce.change_set_id = h.change_set_id) <= 5
                  ORDER BY h.change_set_id DESC LIMIT 1), '') AS maal_alm \gset
SELECT gen_random_uuid() AS maal_tilfaeldig \gset
-- Et tomt mål må ikke blive til en hurtig måling af ingenting.
SELECT format('DO $m$ BEGIN IF %L::boolean THEN RAISE EXCEPTION USING ERRCODE = ''E1M01''; END IF; END $m$',
  '' IN (:'maal_person', :'maal_gods', :'maal_sted', :'maal_st_cs', :'maal_ud_cs', :'maal_pu_cs', :'maal_eg', :'maal_rel', :'maal_alm')) \gexec
-- Side 2 begynder, hvor side 1 slutter; tom, når posten har højst 50 sæt.
SELECT coalesce(public.red_historik('person', :'maal_person')->>'naeste_foer_id', '') AS maal_person_2,
       coalesce(public.red_historik('estate', :'maal_gods')->>'naeste_foer_id', '') AS maal_gods_2,
       coalesce(public.red_historik('place', :'maal_sted')->>'naeste_foer_id', '') AS maal_sted_2 \gset
COMMIT;

-- =====================================================================================================================
-- 2. Mål, i en ny forbindelse, som ikke har kaldt noget af det endnu.
-- =====================================================================================================================
\connect
BEGIN READ ONLY;
SET LOCAL statement_timeout = '110s';
SET LOCAL client_min_messages = error;
SELECT set_config('request.jwt.claim.sub', :'maal_uid', true) AS maal_uid \gset

SELECT format($f$DO $m$
DECLARE t timestamptz := clock_timestamp(); v text;
BEGIN
  v := public.red_historik('person', %L)::text;
  PERFORM set_config('maal.ud', round(1000 * extract(epoch FROM clock_timestamp() - t), 1)::text, true);
  IF v IS NULL THEN RAISE EXCEPTION USING ERRCODE = 'E1M02'; END IF;
END $m$$f$, :'maal_person') \gexec
SELECT 'MAAL historik_foerste_kald ' || current_setting('maal.ud')::numeric || ' ms';

-- Hver måling er to sætninger: 5 kald på tid, derefter linjerne.
SELECT format($f$DO $m$
DECLARE t timestamptz; v text; ms numeric[] := '{}';
BEGIN
  FOR i IN 1..5 LOOP
    t := clock_timestamp();
    v := %1$s;
    ms := ms || round(1000 * extract(epoch FROM clock_timestamp() - t), 1);
  END LOOP;
  IF v IS NULL THEN RAISE EXCEPTION USING ERRCODE = 'E1M02'; END IF;
  PERFORM set_config('maal.median', (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY x) FROM unnest(ms) x)::numeric::text, true),
          set_config('maal.maks', (SELECT max(x) FROM unnest(ms) x)::text, true),
          set_config('maal.byte', octet_length(v)::text, true),
          set_config('maal.saet', CASE WHEN %2$L LIKE 'historik%%' THEN jsonb_array_length(v::jsonb->'saet')::text ELSE '' END, true);
END $m$$f$, m.kald, m.navn),
       format($f$SELECT 'MAAL %1$s_median ' || round(current_setting('maal.median')::numeric, 1) || ' ms'
  UNION ALL SELECT 'MAAL %1$s_maks ' || current_setting('maal.maks')::numeric || ' ms'
  UNION ALL SELECT 'ANTAL %1$s_saet ' || current_setting('maal.saet')::int WHERE current_setting('maal.saet') <> ''
  UNION ALL SELECT 'ANTAL %1$s_byte ' || current_setting('maal.byte')::int$f$, m.navn)
  FROM (VALUES
    (1, 'historik_person_side1', format('public.red_historik(''person'', %L)::text', :'maal_person'), true),
    (2, 'historik_person_side2', format('public.red_historik(''person'', %L, %L)::text', :'maal_person', :'maal_person_2'), :'maal_person_2' <> ''),
    (3, 'historik_gods_side1', format('public.red_historik(''estate'', %L)::text', :'maal_gods'), true),
    (4, 'historik_gods_side2', format('public.red_historik(''estate'', %L, %L)::text', :'maal_gods', :'maal_gods_2'), :'maal_gods_2' <> ''),
    (5, 'historik_sted_side1', format('public.red_historik(''place'', %L)::text', :'maal_sted'), true),
    (6, 'historik_sted_side2', format('public.red_historik(''place'', %L, %L)::text', :'maal_sted', :'maal_sted_2'), :'maal_sted_2' <> ''),
    (7, 'historik_stoerste_saet', format('public.red_historik(''person'', %L, %L)::text', :'maal_st_p', :'maal_st_cs'::bigint + 1), true),
    (8, 'historik_uden_handling', format('public.red_historik(''person'', %L, %L)::text', :'maal_ud_p', :'maal_ud_cs'::bigint + 1), true),
    (9, 'historik_publicering', format('public.red_historik(''person'', %L, %L)::text', :'maal_pu_p', :'maal_pu_cs'::bigint + 1), true),
    (10, 'historik_gods_ejerforhold', format('public.red_historik(''estate'', %L)::text', :'maal_eg'), true),
    (11, 'relation_oprindelse', format('(SELECT string_agg(o.oprindelse, '' '') FROM public.red_relation_oprindelse(%L) o)', :'maal_rel'), true),
    (12, 'min_handling_ukendt', format('public.red_min_handling(%L)::text', :'maal_tilfaeldig'), true),
    (13, 'min_handling_almindelig', CASE WHEN :'maal_noegle' <> '' THEN format('public.red_min_handling(%L)::text', :'maal_noegle')
         ELSE format('(SELECT j.saet FROM private.historik_side_json(ARRAY[%L]::bigint[], NULL, NULL) j)::text', :'maal_alm') END, true)
  ) m(nr, navn, kald, med) WHERE m.med ORDER BY m.nr \gexec

-- Hvad der blev målt på: basens størrelse, de valgte posters hændelser og de brede sæts bredde.
SELECT 'ANTAL ' || a.navn || ' ' || a.n::bigint FROM (VALUES
  (1, 'saet', (SELECT count(*) FROM public.change_set)),
  (2, 'haendelser', (SELECT count(*) FROM public.change_event)),
  (3, 'publiceringer', (SELECT count(*) FROM private.narrative_publication_event)),
  (4, 'person_haendelser', :'maal_person_n'::bigint),
  (5, 'gods_haendelser', :'maal_gods_n'::bigint),
  (6, 'sted_haendelser', :'maal_sted_n'::bigint),
  (7, 'stoerste_saet_poster', :'maal_st_n'::bigint),
  (8, 'uden_handling_personer', :'maal_ud_n'::bigint),
  (9, 'publicering_i_et_saet', :'maal_pu_n'::bigint),
  (10, 'gods_ejerforhold', :'maal_eg_n'::bigint),
  (11, 'oprindelse_spurgt', cardinality(:'maal_rel'::bigint[])::bigint),
  (12, 'oprindelse_bog', (SELECT count(*) FROM public.red_relation_oprindelse(:'maal_rel') o WHERE o.oprindelse = 'bog')),
  -- Hver af bogens relationer holdes op mod disse sæt; er der ingen, siger målingen af relation_oprindelse intet.
  (13, 'saet_tilfoej_ejerforhold', (SELECT count(*) FROM public.change_set cs WHERE cs.operation = 'red_tilfoej_ejerforhold')),
  (14, 'min_handling_med_noegle', (:'maal_noegle' <> '')::int::bigint),
  -- Bogens relationer (en uforanderlig påstand), som spærringen i red_slet_relation ikke dækker: andre typepar end dens fire.
  -- samme_som og ikke_samme_som har egne funktioner. Ventet i prod: 7 (runbookens afsnit 3).
  (15, 'bogens_uden_for_spaerring', (SELECT count(*) FROM public.relation r
     WHERE ((r.subjekt_type = 'person' AND r.objekt_type IN ('organisation','estate','historical_event'))
            OR (r.subjekt_type = 'estate' AND r.objekt_type = 'estate')) IS NOT TRUE
       AND (r.rolle IN ('samme_som','ikke_samme_som')) IS NOT TRUE
       AND EXISTS (SELECT 1 FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = r.id AND a.uforanderlig IS NOT FALSE)))
) a(nr, navn, n) ORDER BY a.nr;

-- Sæt uden subjekt fra de 25 kaldesteder (24 operationer), der åbner et sæt uden id. uden_subjekt_ufundet: sættet har en hændelse
-- i en tabel, historikken kender, men ingen post (forventet 0). uden_subjekt_tomme: sættet har ingen sådan hændelse.
WITH kandidat AS MATERIALIZED (
  SELECT cs.id, EXISTS (SELECT 1 FROM public.change_event ce WHERE ce.change_set_id = cs.id
           AND ce.tabel IN ('person','estate','family','organisation','place','source','coat_of_arms','media','lineage','slaegt','haendelse',
             'fact','narrative','story','relation','assertion','conclusion','note','citation','fact_stedform','place_navneform',
             'family_member','person_external_id','person_slaegt_membership','person_lineage_membership','feed_pin')) AS kendt
    FROM public.change_set cs
   WHERE cs.subjekt_id IS NULL
     AND cs.operation IN ('red_nulstil_erhvervelsesmaade','red_tilfoej_oplysning','red_set_konklusion','red_edit_oplysning','red_slet_oplysning',
       'red_tilbagetraek_fakta','red_set_feed_pin','red_fjern_feed_pin','red_slet_relation','red_slet_medierelation_uden_evidens',
       'red_fjern_samme_som','red_fjern_ikke_samme_som','red_publicer_udgave','red_publicer_personer','red_opret_person','red_opret_estate',
       'red_opret_kilde','red_opret_organisation','red_apply_reimport_cases','placement_membership','creation_import_fortryd','steder',
       'red_opret_media','red_upload_media')
), fundet AS MATERIALIZED (
  SELECT DISTINCT h.change_set_id AS id FROM private.historik_event_poster((SELECT array_agg(k.id) FROM kandidat k WHERE k.kendt)) h
)
SELECT 'ANTAL uden_subjekt_ufundet ' || count(*) FILTER (WHERE k.kendt AND f.id IS NULL)
       || E'\nANTAL uden_subjekt_tomme ' || count(*) FILTER (WHERE NOT k.kendt)
       || E'\nANTAL uden_subjekt ' || count(*)
  FROM kandidat k LEFT JOIN fundet f ON f.id = k.id;

-- Får en samlet ændring alligevel en handling? handling_flere_poster: sæt med en handling (ikke publicering), hvis hændelser
-- vedrører mere end 5 poster. handling_faa_poster_*: sæt med 2-5 poster for de fire handlinger, hvor to kald af samme skriver kan holde
-- sig under loftet. Poster tælles som i svaret: person, gods, sted, organisation og medie.
WITH handling AS MATERIALIZED (
  SELECT h.change_set_id AS id, h.handling FROM private.historik_handling_for((SELECT array_agg(cs.id) FROM public.change_set cs)) h
), bredde AS MATERIALIZED (
  SELECT ep.change_set_id AS id, count(DISTINCT (ep.post_type, ep.post_id)) AS n
    FROM private.historik_event_poster((SELECT array_agg(handling.id) FROM handling)) ep
   WHERE ep.post_type IN ('person','estate','place','organisation','media') GROUP BY 1
)
SELECT 'ANTAL ' || l.linje FROM (
  SELECT 0 AS nr, 'handling_flere_poster ' || count(*) AS linje FROM handling h JOIN bredde b ON b.id = h.id
   WHERE b.n > 5 AND h.handling NOT IN ('red_publicer_personer','red_publicer_udgave')
  UNION ALL
  SELECT x.nr, 'handling_faa_poster_' || x.handling || ' ' || (SELECT count(*) FROM handling h JOIN bredde b ON b.id = h.id
           WHERE h.handling = x.handling AND b.n BETWEEN 2 AND 5)
    FROM (VALUES (1, 'sted_flyt_fakta'), (2, 'red_set_media_rettigheder'), (3, 'red_vaelg_foraeldre'), (4, 'red_flyt_barn')) x(nr, handling)
) l ORDER BY l.nr;
COMMIT;
