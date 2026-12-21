-- Redaktion etape 1, PR 2 (#552): står databasen, som blokken redaktion-etape1 forventer? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal være
-- grøn igen (fortryd-ddl).
--
-- Læser kun og sætter hverken transaktionstilstand eller tidsgrænser; det gør scriptet. Udskriver to tal og en OK-linje, eller
-- fejler med ERRCODE 55000 og én besked med alle afvigelser. Beskeden rummer kun koder og navne på funktioner og roller:
--   E1_FOER_VERSION         serveren er ældre end PostgreSQL 16 (begin_change_set bruger pg_input_is_valid)
--   E1_FOER_BLOK_FINDES     hele blokken er allerede i databasen
--   E1_FOER_BLOK_DELVIS     en del af blokkens kolonne, indeks og 19 nye signaturer findes; hører ikke til nogen kendt tilstand
--   E1_FOER_MANGLER         en af de syv funktioner, blokken erstatter, findes ikke
--   E1_FOER_MD5             dens krop er ikke a76db943's (prods SQL efter §100); blokken ville overskrive en nyere rettelse
--   E1_FOER_INDSTILLINGER   dens proconfig (search_path) er ikke a76db943's
--   E1_FOER_EJER            den ejes ikke af forbindelsens rolle (i prod: postgres)
--   E1_FOER_RETTIGHEDER     PUBLIC eller anon kan kalde den, eller authenticated kan ikke det, den skal (kun de fem red_*)
--   E1_FOER_SERVICE_ROLE    service_role kan kalde en af de seks, eller kan ikke kalde begin_change_set (målt i prod 21/12)
\set ON_ERROR_STOP on
DO $e1_foer$
DECLARE v_findes int; v_afvig text;
BEGIN
  IF current_setting('server_version_num')::int < 160000 THEN
    RAISE EXCEPTION 'E1_FOER_VERSION: serveren er version %, blokken kræver mindst 160000', current_setting('server_version_num') USING ERRCODE = '55000';
  END IF;

  SELECT count(*) FILTER (WHERE to_regprocedure(n.sig) IS NOT NULL)
       + (to_regclass('public.ix_change_set_handling_noegle') IS NOT NULL)::int
       + (EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = to_regclass('public.change_set') AND a.attname = 'handling_noegle' AND NOT a.attisdropped))::int
    INTO v_findes FROM unnest(ARRAY[
    'private.historik_dato(date,date,text)',
    'private.historik_event_poster(bigint[])',
    'private.historik_handling(bigint)',
    'private.historik_handling_for(bigint[])',
    'private.historik_handling_regel()',
    'private.historik_linjer(bigint,text,bigint)',
    'private.historik_linjer_for(bigint[],text,bigint)',
    'private.historik_navn(text,bigint)',
    'private.historik_post_findes(text,bigint)',
    'private.historik_saet_for_post(text,bigint)',
    'private.historik_saet_json(bigint,text,bigint)',
    'private.historik_side_json(bigint[],text,bigint)',
    'private.relation_oprindelse(bigint)',
    'private.relationers_oprindelse(bigint[])',
    'public.red_historik(text,bigint,bigint,integer)',
    'public.red_min_handling(uuid)',
    'public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)',
    'public.red_relation_oprindelse(bigint[])',
    'public.red_saet_estate(bigint,text,text,text,text)'
    ]) AS n(sig);
  IF v_findes = 21 THEN
    RAISE EXCEPTION 'E1_FOER_BLOK_FINDES: blokken redaktion-etape1 er allerede i databasen (21 af 21 nye objekter)' USING ERRCODE = '55000';
  ELSIF v_findes > 0 THEN
    RAISE EXCEPTION 'E1_FOER_BLOK_DELVIS: % af blokkens 21 nye objekter findes allerede', v_findes USING ERRCODE = '55000';
  END IF;

  WITH base(sig, body, config, klient, service) AS (VALUES
    ('private.person_purge_undtagelser()', '6af894f57100e5bb098025bbc4d7154c', 'search_path=pg_catalog, public, private', '', false),
    ('public.begin_change_set(text,text,text,bigint)', 'af6740b5c13705b95bf8b5d9c60a0832', 'search_path=public', '', true),
    ('public.red_placer_sted(bigint,double precision,double precision,text,boolean)', '99f1da694e9dffe3529921fe8b6cd114', 'search_path=public', 'authenticated', false),
    ('public.red_publicer_udgave(bigint)', '2de336f90be9467dbc4eb4189afa389d', 'search_path=public', 'authenticated', false),
    ('public.red_saet_estate(bigint,text,text)', '68941b988fa09be01c9730764b45ca2d', 'search_path=public', 'authenticated', false),
    ('public.red_sammenlaeg_estate(bigint,bigint)', '114d0cc25ce15e9a20f2f7e83a4e5555', 'search_path=public', 'authenticated', false),
    ('public.red_slet_relation(bigint)', '7f76f5108d7d8ebd79121ada902930e6', 'search_path=public', 'authenticated', false)
  ), nu AS (
    SELECT b.*, p.oid, md5(p.prosrc) AS krop, array_to_string(p.proconfig, ', ') AS indst, p.proowner,
           (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE "C"), '') FROM (
              SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS navn
                FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               WHERE x.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole)) r) AS har,
           EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x WHERE x.grantee = 'service_role'::regrole) AS har_service
      FROM base b LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
  )
  SELECT string_agg(format('%s %s%s', f.kode, nu.sig, f.detalje), '; ' ORDER BY nu.sig, f.kode) INTO v_afvig
    FROM nu CROSS JOIN LATERAL (VALUES
      ('E1_FOER_MANGLER', nu.oid IS NULL, ''),
      ('E1_FOER_MD5', nu.krop <> nu.body, ' har md5 ' || nu.krop),
      ('E1_FOER_INDSTILLINGER', nu.oid IS NOT NULL AND nu.indst IS DISTINCT FROM nu.config, ''),
      ('E1_FOER_EJER', nu.proowner <> (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user), format(' ejes af %s, forbindelsen er %s', nu.proowner::regrole, current_user)),
      ('E1_FOER_RETTIGHEDER', nu.oid IS NOT NULL AND nu.har <> nu.klient, format(' kan kaldes af »%s«, forventet »%s«', nu.har, nu.klient)),
      ('E1_FOER_SERVICE_ROLE', nu.oid IS NOT NULL AND nu.har_service <> nu.service, CASE WHEN nu.har_service THEN ' kan kaldes af service_role' ELSE ' kan ikke kaldes af service_role' END)
    ) AS f(kode, afviger, detalje)
   WHERE f.afviger;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION '%', v_afvig USING ERRCODE = '55000';
  END IF;
END
$e1_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: databasen står på a76db943 (7 funktioner med krop, indstillinger, ejer og rettigheder); blokken er der ikke';
