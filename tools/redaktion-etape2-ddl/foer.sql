-- Redaktion etape 2 (#552): står databasen, som blokken redaktion-etape2 forventer? Køres af koer-blok.zsh: alene i en READ
-- ONLY-transaktion (--foer), lige før blokken i samme transaktion (--jeg-mener-det) og efter tilbagerulningen, hvor den skal
-- være grøn igen (fortryd-ddl).
--
-- Læser kun kataloget og sætter hverken transaktionstilstand eller tidsgrænser; det gør scriptet. Udskriver én OK-linje, eller
-- fejler med ERRCODE 55000 og én besked med alle afvigelser. Beskeden rummer kun koder og navne på funktioner og roller:
--   E2_FOER_BLOK_FINDES     blokkens tre nye signaturer er allerede i databasen
--   E2_FOER_BLOK_DELVIS     en eller to af dem findes; hører ikke til nogen kendt tilstand
--   E2_FOER_FLERE_FORMER    red_edit_oplysning findes i mere end én form; et kald med ti argumenter ville være flertydigt
--   E2_FOER_MANGLER         en af de fire funktioner, blokken erstatter, findes ikke
--   E2_FOER_MD5             dens krop er ikke PROD_SQL's; blokken ville overskrive en nyere rettelse
--   E2_FOER_INDSTILLINGER   dens proconfig er ikke PROD_SQL's
--   E2_FOER_EJER            den ejes ikke af forbindelsens rolle (i prod: postgres)
--   E2_FOER_RETTIGHEDER     andre end dem, der skal, kan kalde den (kun red_edit_oplysning, og kun authenticated)
-- PROD_SQL er det commit, hvis SQL er i prod. De fire md5 nedenfor er dets.
\set ON_ERROR_STOP on
\set PROD_SQL fe9be2c5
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

  WITH base(sig, body, config, klient) AS (VALUES
    ('private.historik_handling_regel()', '3c2515a2df1d8469811f96d1cd15c58c', 'search_path=pg_catalog, public, private', ''),
    ('private.historik_linjer_for(bigint[],text,bigint)', 'cfd71c1c747fc6d4b50ec7d932c25fed', 'search_path=pg_catalog, public, private, enable_nestloop=off, jit=off', ''),
    ('private.relationers_oprindelse(bigint[])', 'c7b824ebea9a0b4c2089b6560a6e5260', 'search_path=pg_catalog, public, private', ''),
    ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text)', 'ace97a5606c8938314900497d0a36905', 'search_path=public', 'authenticated')
  ), nu AS (
    SELECT b.*, p.oid, md5(p.prosrc) AS krop, array_to_string(p.proconfig, ', ') AS indst, p.proowner,
           (SELECT coalesce(string_agg(r.navn, ',' ORDER BY r.navn COLLATE "C"), '') FROM (
              SELECT CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS navn
                FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               WHERE x.grantee IN (0, 'anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)) r) AS har,
           (SELECT count(*) FROM pg_proc q WHERE q.pronamespace = p.pronamespace AND q.proname = p.proname) AS former
      FROM base b LEFT JOIN pg_proc p ON p.oid = to_regprocedure(b.sig)
  )
  SELECT string_agg(format('%s %s%s', f.kode, nu.sig, f.detalje), '; ' ORDER BY nu.sig, f.kode) INTO v_afvig
    FROM nu CROSS JOIN LATERAL (VALUES
      ('E2_FOER_MANGLER', nu.oid IS NULL, ''),
      ('E2_FOER_FLERE_FORMER', nu.former > 1, format(' findes i %s former', nu.former)),
      ('E2_FOER_MD5', nu.krop <> nu.body, ' har md5 ' || nu.krop),
      ('E2_FOER_INDSTILLINGER', nu.oid IS NOT NULL AND nu.indst IS DISTINCT FROM nu.config, ''),
      ('E2_FOER_EJER', nu.proowner <> (SELECT r.oid FROM pg_roles r WHERE r.rolname = current_user), format(' ejes af %s, forbindelsen er %s', nu.proowner::regrole, current_user)),
      ('E2_FOER_RETTIGHEDER', nu.oid IS NOT NULL AND nu.har <> nu.klient, format(' kan kaldes af »%s«, forventet »%s«', nu.har, nu.klient))
    ) AS f(kode, afviger, detalje)
   WHERE f.afviger;
  IF v_afvig IS NOT NULL THEN
    RAISE EXCEPTION '%', v_afvig USING ERRCODE = '55000';
  END IF;
END
$e2_foer$;
SELECT 'OK foer: databasen står på ' || :'PROD_SQL' || ' (4 funktioner med krop, indstillinger, ejer og rettigheder); blokken er der ikke';
