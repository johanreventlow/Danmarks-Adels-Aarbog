-- #883, opgave 1 i tillægskernens plan: forprøven fortryd_forventning_stabil. Kør fra repo-roden mod en EGEN kopi af databasen:
--   createdb -T reimport_legacy_empty_153 fortryd_forventning
--   psql -X -v ON_ERROR_STOP=1 -d fortryd_forventning -f tests/sql/test-fortryd-forventning.sql
-- Spørgsmålet: kan forventningen til en fortrydelse regnes i en prøvekørsel, der rulles tilbage, og stadig passe, når det sker rigtigt senere?
-- Derfor to rigtige transaktioner efter hinanden (ikke savepoints): importen skjules, private.import_fortryd_beregn regnes, alt rulles
-- tilbage; mindst et sekund senere det samme igen. Begge svar er krav:
--   uden publicerede biografier er begge summer ens: det er dem, et tillæg må have, og fortrydelsen kan bindes til dem;
--   med publicerede biografier er de forskellige, og KUN i private.narrative_publication_event: skjulningen skriver der tilbagetrækninger med
--   nyt id, tidspunkt og nummer på ændringssættet. Derfor afviser red_tillaeg_afslut et tillæg med biografier (TILLAEG_BIOGRAFI). Bliver de
--   ens en dag, eller skifter en anden tabel, skal den regel vurderes igen; ret ikke bare prøven.
-- Fixturen gemmes (COMMIT), så begge kørsler har samme udgangspunkt; derfor egen kopi.
-- Alle data er opdigtede. Prøven stiller ingen krav til, hvor hurtig databasen er.
\set ON_ERROR_STOP on
\set QUIET on
SET client_min_messages=warning;

BEGIN;
\ir import-kontrol/fortryd-alt.sql
-- Skjul importen og regn forventningen. Rækkernes egne summer følger med, så en forskel kan forklares.
CREATE FUNCTION pg_temp.ff_maal(p_import uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','11000000-0000-0000-0000-00000000ca03',true);
  PERFORM pg_temp.ak_overgang(p_import,'hide','ff-skjul');
  v:=private.import_fortryd_beregn(p_import);
  RETURN v||jsonb_build_object('xid',pg_current_xact_id()::text,'tid',now(),
    'status',(SELECT status FROM private.creation_import WHERE id=p_import),
    'raekker',(SELECT jsonb_object_agg(s.tabel||' '||s.pk::text,private.creation_import_after_sha(s.tabel,s.pk)) FROM pg_temp.ik_saet s));
END $$;
-- Tabellerne med rækker, der ikke er ens i de to målinger, og hvor mange der er i hver af dem.
CREATE FUNCTION pg_temp.ff_forskel(a jsonb,b jsonb) RETURNS TABLE(tabeller text[],tekst text) LANGUAGE sql AS $$
  SELECT coalesce(array_agg(q.tabel ORDER BY q.tabel),'{}'),
         coalesce(string_agg(format('%s: %s kun i første, %s kun i anden, %s ændret',q.tabel,q.x,q.y,q.z),' · ' ORDER BY q.tabel),'ingen')
    FROM (SELECT split_part(coalesce(p.key,s.key),' ',1) AS tabel,count(*) FILTER (WHERE s.key IS NULL) AS x,
                 count(*) FILTER (WHERE p.key IS NULL) AS y,count(*) FILTER (WHERE p.value<>s.value) AS z
            FROM jsonb_each_text(a->'raekker') p FULL JOIN jsonb_each_text(b->'raekker') s ON s.key=p.key
           WHERE p.value IS DISTINCT FROM s.value GROUP BY 1) q
$$;
CREATE FUNCTION pg_temp.ff_ens(a jsonb,b jsonb) RETURNS boolean LANGUAGE sql AS $$
  SELECT a->>'preview_sha256'=b->>'preview_sha256' AND a->>'saet_sha256'=b->>'saet_sha256'
$$;
CREATE FUNCTION pg_temp.ff_importer() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_uden uuid; v_med uuid;
BEGIN
  -- Posten »c« har ingen koordinat og får derfor ingen biografi; »alt« har personer, familie, vielse, fakta og biografier.
  v_uden:=(pg_temp.ak_scenarie(84,ARRAY['c'])->>'import')::uuid;
  PERFORM pg_temp.ak_overgang(v_uden,'activate','ff-aktiver-uden');
  v_med:=(pg_temp.ak_alt(83)->>'import')::uuid;
  PERFORM pg_temp.ak_overgang(v_med,'activate','ff-aktiver-med');
  RETURN jsonb_build_object('uden',v_uden,'med',v_med);
END $$;
SELECT i->>'uden' AS uden, i->>'med' AS med FROM (SELECT pg_temp.ff_importer() AS i) q \gset
SET CONSTRAINTS ALL IMMEDIATE;
COMMIT;

-- Målingerne bæres ud i psql-variabler; en tabel ville selv blive rullet tilbage.
BEGIN;
SELECT pg_temp.ff_maal(:'uden') AS uden_1 \gset
ROLLBACK;
BEGIN;
SELECT pg_temp.ff_maal(:'med') AS med_1 \gset
ROLLBACK;

SELECT pg_sleep(1.1) IS NULL AS ventet \gset

BEGIN;
SELECT pg_temp.ff_maal(:'uden') AS uden_2 \gset
ROLLBACK;
BEGIN;
SELECT pg_temp.ff_maal(:'med') AS med_2 \gset
ROLLBACK;

-- Modprøve: rettes ét felt hos importens person, skal summerne skifte. Ellers beviser to ens summer intet.
BEGIN;
UPDATE public.person SET koen=CASE WHEN koen='mand' THEN 'kvinde' ELSE 'mand' END
 WHERE id=(SELECT min((pk->>'id')::bigint) FROM private.creation_import_write WHERE import_id=:'uden' AND tabel='person' AND op='INSERT');
SELECT pg_temp.ff_maal(:'uden') AS uden_rettet \gset
ROLLBACK;

SELECT set_config('ff.maalt',jsonb_build_object('uden_1',:'uden_1'::jsonb,'uden_2',:'uden_2'::jsonb,'uden_rettet',:'uden_rettet'::jsonb,
  'med_1',:'med_1'::jsonb,'med_2',:'med_2'::jsonb,'uden',:'uden','med',:'med')::text,false) IS NOT NULL AS sat \gset
SET client_min_messages=notice;
DO $test$
DECLARE m jsonb:=current_setting('ff.maalt')::jsonb; v text; a jsonb; b jsonb; f record; v_antal int;
BEGIN
  FOREACH v IN ARRAY ARRAY['uden','med'] LOOP
    a:=m->(v||'_1'); b:=m->(v||'_2');
    PERFORM pg_temp.ft_tjek(v||'_to_transaktioner',a->>'xid'<>b->>'xid' AND (b->>'tid')::timestamptz-(a->>'tid')::timestamptz>=interval '1 second');
    PERFORM pg_temp.ft_tjek(v||'_skjult_og_rullet_tilbage',a->>'status'='skjult igen' AND b->>'status'='skjult igen'
      AND (SELECT status FROM private.creation_import WHERE id=(m->>v)::uuid)='publiceret');
    PERFORM pg_temp.ft_tjek(v||'_ingen_afvigelser',a->'afvigelser'='[]'::jsonb AND b->'afvigelser'='[]'::jsonb AND (a->'saet'->>'person')::int>0);
    -- Forskellen vises, før en påstand kan stoppe prøven.
    SELECT * INTO f FROM pg_temp.ff_forskel(a,b);
    RAISE NOTICE '% publicerede biografier: summerne er %; rækker, der skifter: %',v,CASE WHEN pg_temp.ff_ens(a,b) THEN 'ens' ELSE 'forskellige' END,f.tekst;
  END LOOP;
  v_antal:=(m->'med_1'->'saet'->>'narrative')::int;
  PERFORM pg_temp.ft_tjek('fixturerne_er_uden_og_med_biografi',NOT (m->'uden_1'->'saet') ? 'narrative' AND v_antal>0);
  -- Uden biografier: ens, også række for række. Modprøven viser, at summerne kan skifte.
  SELECT * INTO f FROM pg_temp.ff_forskel(m->'uden_1',m->'uden_2');
  PERFORM pg_temp.ft_tjek('uden_biografier_er_summerne_ens',pg_temp.ff_ens(m->'uden_1',m->'uden_2') AND f.tabeller='{}');
  PERFORM pg_temp.ft_tjek('modproeve_en_rettelse_skifter_summerne',m->'uden_1'->>'preview_sha256'<>m->'uden_rettet'->>'preview_sha256'
    AND m->'uden_1'->>'saet_sha256'<>m->'uden_rettet'->>'saet_sha256');
  -- Med biografier: forskellige, og kun i publiceringsloggen, med én tilbagetrækning pr. biografi.
  a:=m->'med_1'; b:=m->'med_2';
  SELECT * INTO f FROM pg_temp.ff_forskel(a,b);
  PERFORM pg_temp.ft_tjek('med_biografier_er_begge_summer_forskellige',
    a->>'preview_sha256'<>b->>'preview_sha256' AND a->>'saet_sha256'<>b->>'saet_sha256');
  PERFORM pg_temp.ft_tjek('med_biografier_skifter_kun_publiceringsloggen',f.tabeller=ARRAY['private.narrative_publication_event']
    AND f.tekst=format('private.narrative_publication_event: %1$s kun i første, %1$s kun i anden, 0 ændret',v_antal));
  RAISE NOTICE 'OK fortryd_forventning_stabil: ens uden biografier, forskellige med, og kun i private.narrative_publication_event';
END $test$;
