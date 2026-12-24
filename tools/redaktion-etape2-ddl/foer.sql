-- Redaktion etape 2 (#552): står databasen, som blokken redaktion-etape2 forventer? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal
-- være grøn igen (fortryd-ddl).
--
-- Læser kun kataloget og sætter hverken transaktionstilstand eller tidsgrænser; det gør scriptet. Udskriver én OK-linje, eller
-- fejler med ERRCODE 55000 og én besked med alle afvigelser. Beskeden rummer kun koder og navne på funktioner og roller:
--   E2_FOER_BLOK_FINDES     blokkens tre nye signaturer er allerede i databasen
--   E2_FOER_BLOK_DELVIS     en eller to af dem findes; hører ikke til nogen kendt tilstand
--   E2_FOER_HISTORIK_ANTAL  der er ikke præcis 12 funktioner private.historik_*
-- og for hver af de 25 funktioner nedenfor:
--   E2_FOER_FLERE_FORMER    den findes i mere end én form; et kald ville være flertydigt
--   E2_FOER_MANGLER         den findes ikke
--   E2_FOER_MD5             dens krop er ikke PROD_SQL's
--   E2_FOER_INDSTILLINGER   dens proconfig, volatilitet eller SECURITY DEFINER er ikke PROD_SQL's
--   E2_FOER_EJER            den ejes ikke af forbindelsens rolle (i prod: postgres); kun de fire, blokken erstatter
--   E2_FOER_RETTIGHEDER     andre end dem, der skal, kan kalde den
-- Blokken erstatter de fire første. De 21 andre rører den ikke, men verify-enheden redaktion-etape1 kræver dem bagefter; en afvigelse
-- skal ses her og ikke først under udrulningen. Værdierne er enhedens egne.
-- PROD_SQL er det commit, hvis SQL er i prod. Alle md5 nedenfor er dets.
\set ON_ERROR_STOP on
\set PROD_SQL 6207b77d
DO $e2_foer$
DECLARE v_findes int; v_afvig text;
BEGIN
  SELECT count(*) INTO v_findes FROM unnest(ARRAY[
    'public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)',
    'public.red_ret_embede(bigint,text,text,boolean,jsonb)',
    'public.red_tilfoej_embede(bigint,bigint,text,text,boolean,bigint,text,text)'
    ]) AS n(sig) WHERE to_regprocedure(n.sig) IS NOT NULL;
  IF v_findes = 3 THEN
    RAISE EXCEPTION 'E2_FOER_BLOK_FINDES: blokken redaktion-etape2 er allerede i databasen (3 af 3 nye signaturer)' USING ERRCODE = '55000';
  ELSIF v_findes > 0 THEN
    RAISE EXCEPTION 'E2_FOER_BLOK_DELVIS: % af blokkens 3 nye signaturer findes allerede', v_findes USING ERRCODE = '55000';
  END IF;

  WITH base(sig, body, config, volatil, klient, erstattes) AS (VALUES
    ('private.historik_handling_regel()', '3c2515a2df1d8469811f96d1cd15c58c', 'search_path=pg_catalog, public, private', 's', '', true),
    ('private.historik_linjer_for(bigint[],text,bigint)', 'cfd71c1c747fc6d4b50ec7d932c25fed', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off', 's', '', true),
    ('private.relationers_oprindelse(bigint[])', 'c7b824ebea9a0b4c2089b6560a6e5260', 'search_path=pg_catalog, public, private', 's', '', true),
    ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)', 'ace97a5606c8938314900497d0a36905', 'search_path=public', 'v', 'authenticated', true),
    ('private.historik_dato(date,date,text)', 'b5d4292f8c10b368e43df3233e648b05', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_event_poster(bigint[])', 'fb482782cbe2de9cf75b8c69cdf6cefc', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off', 's', '', false),
    ('private.historik_handling(bigint)', 'f34c2c3c82b5504cdc94b9530eb311ca', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_handling_for(bigint[])', '7b9b1d3a872ef4ded5b52184839d8ce4', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_linjer(bigint,text,bigint)', 'fea15c58580558db7709dbe5f45c9beb', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_navn(text,bigint)', 'c1c168b32d0804aafcaf5c5ad0a0fefa', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_post_findes(text,bigint)', 'a4102077d5c9fc0575b66def0a1ba8af', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_saet_for_post(text,bigint)', '3ba1221c079db203de3e9e4b793c5a0f', 'search_path=pg_catalog, public, private, enable_nestloop=off, enable_mergejoin=off, enable_memoize=off, jit=off', 's', '', false),
    ('private.historik_saet_json(bigint,text,bigint)', 'fa69a35b5b5ee77a0694d6134e1b728f', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.historik_side_json(bigint[],text,bigint)', '2a5f95519704ce8d7e899cd774c49121', 'search_path=pg_catalog, public, private', 's', '', false),
    ('private.person_purge_undtagelser()', '8b0809b74d42b95131e7eb3c66cb21dc', 'search_path=pg_catalog, public, private', 'i', '', false),
    ('private.relation_oprindelse(bigint)', '1a2c0ccb4011a196837ccb07b4d7caf7', 'search_path=pg_catalog, public, private', 's', '', false),
    ('public.begin_change_set(text,text,text,bigint)', 'b8f80fbd23bbc7baa8f0138873a157f4', 'search_path=public', 'v', '', false),
    ('public.red_historik(text,bigint,bigint,integer)', 'e5bbe11eaea7952556832f8b1f1c4687', 'search_path=pg_catalog, public, private', 's', 'authenticated', false),
    ('public.red_min_handling(uuid)', 'f3e559f1eca9a67b84b963d9026b20ee', 'search_path=pg_catalog, public, private', 's', 'authenticated', false),
    ('public.red_placer_sted(bigint,double precision,double precision,text,boolean,double precision,double precision,text,text,boolean)', 'b245d8bb7e902b97b7b8416cbf3b21d1', 'search_path=public', 'v', 'authenticated', false),
    ('public.red_publicer_udgave(bigint)', '14a6d2e301ab0a50b2617997d5fee51a', 'search_path=public', 'v', 'authenticated', false),
    ('public.red_relation_oprindelse(bigint[])', '4c98a53f668668c582cf01e8a4769643', 'search_path=pg_catalog, public, private', 's', 'authenticated', false),
    ('public.red_saet_estate(bigint,text,text,text,text)', '9e12941c9682b41dfbf6ab8810629735', 'search_path=public', 'v', 'authenticated', false),
    ('public.red_sammenlaeg_estate(bigint,bigint)', '524132220962ba79402ebe10f70f2009', 'search_path=public', 'v', 'authenticated', false),
    ('public.red_slet_relation(bigint)', '163e5ea7aad625e822d485f1919737a2', 'search_path=public', 'v', 'authenticated', false)
  ), nu AS (
    SELECT b.*, p.oid, md5(p.prosrc) AS krop, array_to_string(p.proconfig, ', ') AS indst, p.provolatile, p.prosecdef, p.proowner,
           (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE "C"), '') FROM (
              SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS navn
                FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               WHERE x.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)
                 -- Repoet lukker ikke begin_change_set for service_role, og enheden tåler det også.
                 AND NOT (x.grantee = 'service_role'::regrole AND b.sig = 'public.begin_change_set(text,text,text,bigint)')) r) AS har,
           (SELECT count(*) FROM pg_proc q WHERE q.pronamespace = p.pronamespace AND q.proname = p.proname) AS former
      FROM base b LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
  )
  SELECT string_agg(format('%s %s%s', f.kode, nu.sig, f.detalje), '; ' ORDER BY nu.sig, f.kode) INTO v_afvig
    FROM nu CROSS JOIN LATERAL (VALUES
      ('E2_FOER_MANGLER', nu.oid IS NULL, ''),
      ('E2_FOER_FLERE_FORMER', nu.former > 1, format(' findes i %s former', nu.former)),
      ('E2_FOER_MD5', nu.krop <> nu.body, ' har md5 ' || nu.krop),
      ('E2_FOER_INDSTILLINGER', nu.oid IS NOT NULL AND (nu.indst IS DISTINCT FROM nu.config OR nu.provolatile::text <> nu.volatil OR NOT nu.prosecdef), ''),
      ('E2_FOER_EJER', nu.erstattes AND nu.proowner <> (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user), format(' ejes af %s, forbindelsen er %s', nu.proowner::regrole, current_user)),
      ('E2_FOER_RETTIGHEDER', nu.oid IS NOT NULL AND nu.har <> nu.klient, format(' kan kaldes af »%s«, forventet »%s«', nu.har, nu.klient))
    ) AS f(kode, afviger, detalje)
   WHERE f.afviger;
  SELECT count(*) INTO v_findes FROM pg_proc p WHERE p.pronamespace = 'private'::regnamespace AND p.proname LIKE 'historik\_%';
  IF v_findes <> 12 THEN
    v_afvig := concat_ws('; ', v_afvig, format('E2_FOER_HISTORIK_ANTAL: %s funktioner private.historik_*, forventet 12', v_findes));
  END IF;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION '%', v_afvig USING ERRCODE = '55000';
  END IF;
END
$e2_foer$;
SELECT 'OK foer: databasen står på ' || :'PROD_SQL' || ' (25 funktioner med krop, indstillinger og rettigheder, heraf de 4, blokken erstatter); blokken er der ikke';
