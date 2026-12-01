-- Henvisnings- og fejlposter i prod (#541). Spec docs/superpowers/specs/2026-12-01-henvisningsposter-design.md, tabellen
-- »Klassifikation af de 17 grupper« og afsnittet »Ceremoni i prod«; forløb og fortryd i
-- docs/runbooks/2026-12-01-henvisningsposter.md. Forudsætter, at blokken `henvisningsposter` fra db-migrations.sql er i
-- basen (red_marker_post, trg_postmarkering_vagt, trg_postmarkering_udskudt, vocab-rollerne).
--
-- Ceremonien (ÉN transaktion, som redaktør; hvert kald får sit eget ændringssæt, fordi app.change_set_id ryddes før hvert
-- kald — begin_change_set genbruger ellers transaktionens sæt):
--   1. red_samme_som(58, 137)                                   2018-20: henvisningsposten I-29 kobles til hovedopslaget
--   2. red_marker_post(178, 298, 'henviser_til', 1, <citat>)    2018-20
--   3. red_marker_post(255, 392, 'henviser_til', 1, <citat>)    2018-20
--   4. red_marker_post(1772, 1035, 'henviser_til', 3, <citat>)  1939
--   5. red_marker_post(58, 137, 'henviser_til', 1, <citat>)     2018-20
--   6. red_marker_post(1355, 1359, 'fejlpost_af', NULL, <begrundelse>)  1939 (samme komponent)
--   7. red_marker_post(1235, 1237, 'fejlpost_af', NULL, <begrundelse>)  1939 (ukoblet; ingen samme_som)
--   <citat> = henvisningspostens egen ordlyd: narrative.tekst for (person = fra, kilde = udgaven), præcis én række, læst i
--   SQL og givet direkte videre (writeren trimmer den). <begrundelse> = 'DAA 2018-20 kender kun den rigtige post;
--   projektejeren 2026-12-01'. Ingen narrativtekst forlader basen: rapporterne har kun id'er, antal og md5.
--
-- Trin (psql -v trin=…). Hvert trins SIDSTE udsagn bærer svaret, fordi MCP execute_sql kun returnerer det sidste
-- resultat (og ingen NOTICE):
--   maal    MÅL     forhåndsvagt (a) + oversigt-accept (b); slutter med RAISE EXCEPTION 'MÅL OK: {…}' (intet skrives).
--   proeve  PRØVE   MÅL's vagter + ceremonien + SET CONSTRAINTS ALL IMMEDIATE + kontrol; slutter med
--                   RAISE EXCEPTION 'PRØVE OK: {…}', så alt rulles tilbage.
--   skriv   SKRIV   præcis samme tekst som PRØVE, men gemmer rapporten i en sessions-GUC, laver COMMIT og slutter med
--                   SELECT af rapporten (efter COMMIT).
--   anon    ANON-TJEK (efter SKRIV) som anon uden uid: count(*) af de to roller = 6; slutter med
--                   RAISE EXCEPTION 'ANON OK: {…}'.
--   Under psql afslutter MÅL, PRØVE og ANON derfor med kode 3 og »… OK:«; det er forventet. Kun SKRIV giver kode 0.
--
-- Aktøren slås op i SQL (AKTØRLINJE: den eneste profil med rolle = 'redaktion'; ellers HP_AKTOER_FEJL), så dens uuid
-- aldrig står i teksten, i en kommando eller i et svar. psql og MCP bruger samme tekst.
-- Kørsel via psql (projektejerens shell):
--   psql "$DSN" -X -v trin=maal   -f docs/runbooks/2026-12-01-henvisningsposter.sql
--   psql "$DSN" -X -v trin=proeve -f docs/runbooks/2026-12-01-henvisningsposter.sql
--   psql "$DSN" -X -v trin=skriv  -f docs/runbooks/2026-12-01-henvisningsposter.sql
--   psql "$DSN" -X -v trin=anon   -f docs/runbooks/2026-12-01-henvisningsposter.sql
-- Kørsel via Supabase MCP execute_sql (ét kald pr. trin): de markerede stykker i filens rækkefølge, uden psql-linjerne
-- (de starter med »\«); intet skal erstattes:
--   MÅL    = FÆLLES + MÅL-HALE                 (svaret er en fejl, der begynder med »MÅL OK:«)
--   PRØVE  = FÆLLES + CEREMONI + PRØVE-HALE    (svaret er en fejl, der begynder med »PRØVE OK:«)
--   SKRIV  = FÆLLES + CEREMONI + SKRIV-HALE    (svaret er rapporten)
--   ANON   = ANON-TJEK                         (svaret er en fejl, der begynder med »ANON OK:«)
-- Fejlkoder: HP_AKTOER_FEJL, HP_MAAL_FEJL (forhåndsvagt), HP_OVERSIGT_FEJL (oversigt-accept), HP_CEREMONI_FEJL,
-- HP_KONTROL_FEJL, HP_ANON_FEJL. Enhver af dem stopper trinnet; intet er skrevet.
\set ON_ERROR_STOP on
\if :{?trin}
\else
  \echo 'HP_FEJL: angiv -v trin=maal|proeve|skriv|anon'
  SELECT 1/0 AS mangler_trin;
\endif
SELECT :'trin' IN ('maal','proeve','skriv','anon') AS hp_kendt,
       :'trin' IN ('maal','proeve','skriv') AS hp_faelles,
       :'trin' = 'maal' AS hp_maal,
       :'trin' IN ('proeve','skriv') AS hp_ceremoni,
       :'trin' = 'proeve' AS hp_proeve,
       :'trin' = 'skriv' AS hp_skriv,
       :'trin' = 'anon' AS hp_anon \gset
\if :hp_kendt
\else
  \echo 'HP_FEJL: ukendt trin; brug maal, proeve, skriv eller anon'
  SELECT 1/0 AS ukendt_trin;
\endif
\if :hp_faelles
-- ===== BEGIN-MARKØR FÆLLES (MÅL, PRØVE og SKRIV; ren SQL herfra) =====
BEGIN;
-- AKTØRLINJE: aktøren er den eneste redaktør-profil; uuid'en læses og sættes i SQL og vises aldrig.
DO $hp_aktoer$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.profiles p WHERE p.rolle = 'redaktion';
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'HP_AKTOER_FEJL: % profiler har rollen redaktion (forventet præcis 1)', v_n;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion'), true);
END $hp_aktoer$;
SET LOCAL lock_timeout = '5s';

-- Hjælpere (pg_temp; forsvinder med transaktionen ved ROLLBACK, ellers med forbindelsen).
-- Komponentens rod (mindste id) for én række: samme_som-kanter med afklaret konklusion, begge retninger, uden
-- synlighedsfilter (som private.postmarkering_tjek).
CREATE OR REPLACE FUNCTION pg_temp.hp_rod(p_id bigint) RETURNS bigint LANGUAGE sql STABLE AS $hp_rod$
  WITH RECURSIVE e AS (
    SELECT r.subjekt_id AS a, r.objekt_id AS b FROM public.relation r
     WHERE r.rolle = 'samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'
       AND EXISTS (SELECT 1 FROM public.conclusion c
                    WHERE c.target_type = 'relation' AND c.target_id = r.id AND c.status = 'afklaret')
  ), u AS MATERIALIZED (SELECT a, b FROM e UNION SELECT b, a FROM e),
  reach(pid) AS (SELECT p_id UNION SELECT u.b FROM reach JOIN u ON u.a = reach.pid)
  SELECT min(pid) FROM reach
$hp_rod$;

-- Komponentens rod for alle rækker, der indgår i en afklaret samme_som-kant (andre er deres egen rod).
CREATE OR REPLACE FUNCTION pg_temp.hp_komp() RETURNS TABLE(person_id bigint, rod bigint) LANGUAGE sql STABLE AS $hp_komp$
  WITH RECURSIVE e AS (
    SELECT r.subjekt_id AS a, r.objekt_id AS b FROM public.relation r
     WHERE r.rolle = 'samme_som' AND r.subjekt_type = 'person' AND r.objekt_type = 'person'
       AND EXISTS (SELECT 1 FROM public.conclusion c
                    WHERE c.target_type = 'relation' AND c.target_id = r.id AND c.status = 'afklaret')
  ), u AS MATERIALIZED (SELECT a, b FROM e UNION SELECT b, a FROM e),
  reach(start, pid) AS (SELECT DISTINCT u.a, u.a FROM u UNION SELECT reach.start, u.b FROM reach JOIN u ON u.a = reach.pid)
  SELECT reach.start, min(reach.pid) FROM reach GROUP BY reach.start
$hp_komp$;

-- Klientens oversigtsregel (packages/core/src/editionFacts.ts, postKlasser): en række X med koordinat i udgave K er
-- oversigt, når koordinatens herkomst er legacy_external_id, og X's komponent har præcis én række med en placement-
-- koordinat i K. Som klienten: markeringer (henviser_til/fejlpost_af), hvor begge ender er i komponenten med koordinat i
-- K, udelukker deres ender, og er placement-rækken selv markeret (fra), foldes intet. Før ceremonien er der ingen.
-- Komponenterne er som klientens (web/src/data/sammeSomKanter.ts og mobilens load.ts): samme_som med afklaret konklusion.
CREATE OR REPLACE FUNCTION pg_temp.hp_oversigt_regel() RETURNS TABLE(person_id bigint, source_id bigint)
LANGUAGE sql STABLE AS $hp_regel$
  WITH k AS (SELECT DISTINCT c.person_id, c.source_id, c.provenance_kind FROM public.public_person_source_coordinates() c),
  kk AS (SELECT k.person_id, k.source_id, k.provenance_kind, coalesce(m.rod, k.person_id) AS rod
           FROM k LEFT JOIN pg_temp.hp_komp() m ON m.person_id = k.person_id),
  mk AS (SELECT r.subjekt_id AS fra, r.objekt_id AS til, a.source_id
           FROM public.relation r
           JOIN kk a ON a.person_id = r.subjekt_id
           JOIN kk b ON b.person_id = r.objekt_id AND b.source_id = a.source_id AND b.rod = a.rod
          WHERE r.rolle IN ('henviser_til','fejlpost_af') AND r.subjekt_type = 'person' AND r.objekt_type = 'person'),
  pl AS (SELECT kk.rod, kk.source_id, min(kk.person_id) AS p, count(DISTINCT kk.person_id) AS n
           FROM kk WHERE kk.provenance_kind = 'placement' GROUP BY kk.rod, kk.source_id)
  SELECT DISTINCT kk.person_id, kk.source_id
    FROM kk JOIN pl ON pl.rod = kk.rod AND pl.source_id = kk.source_id AND pl.n = 1
   WHERE kk.provenance_kind = 'legacy_external_id'
     AND NOT EXISTS (SELECT 1 FROM mk WHERE mk.source_id = kk.source_id AND mk.fra = pl.p)
     AND NOT EXISTS (SELECT 1 FROM mk WHERE mk.source_id = kk.source_id AND kk.person_id IN (mk.fra, mk.til))
$hp_regel$;

-- Serverens oversigtsomtaler (private.overview_mention_narratives) for alle rækker med koordinat, begrænset til
-- (person, kilde), hvor rækken har en koordinat i kilden.
CREATE OR REPLACE FUNCTION pg_temp.hp_oversigt_server() RETURNS TABLE(person_id bigint, source_id bigint)
LANGUAGE sql STABLE AS $hp_server$
  WITH k AS MATERIALIZED (SELECT DISTINCT c.person_id, c.source_id FROM public.public_person_source_coordinates() c)
  SELECT DISTINCT o.person_id, o.source_id
    FROM private.overview_mention_narratives(ARRAY(SELECT DISTINCT k.person_id FROM k)) o
   WHERE EXISTS (SELECT 1 FROM k WHERE k.person_id = o.person_id AND k.source_id = o.source_id)
$hp_server$;

-- (a) Forhåndsvagt. Gentages ordret før ceremonien i PRØVE og SKRIV, så en skrivning aldrig hviler på en ældre måling.
DO $hp_forhaand$
DECLARE
  v_ids constant bigint[] := ARRAY[58,137,178,298,255,392,1772,1035,1355,1359,1235,1237];
  v_ud  constant bigint[] := ARRAY[1,1,1,1,1,1,3,3,3,3,3,3];  -- forventet udgave pr. id, samme orden
  v_mangler bigint[]; v_levende bigint[]; v_skjult bigint[]; v_uden_koord bigint[]; v_alias bigint[];
  v_koord jsonb; v_komp jsonb := '{}'; v_cit jsonb := '{}'; v_n int; v_md5 text; v_len int; v_priv boolean; r record;
BEGIN
  IF public.current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: aktøren har ikke rollen redaktion (rolle: %)', public.current_rolle();
  END IF;
  IF to_regprocedure('public.red_marker_post(bigint,bigint,text,bigint,text)') IS NULL
     OR (SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'public.relation'::regclass
          AND t.tgname IN ('trg_postmarkering_vagt','trg_postmarkering_udskudt')) <> 2
     OR (SELECT count(*) FROM public.vocab v WHERE v.scheme = 'rolle' AND v.code IN ('henviser_til','fejlpost_af')) <> 2 THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: blokken henvisningsposter er ikke i basen (red_marker_post, triggerne eller vocab mangler)';
  END IF;
  IF (SELECT count(*) FROM public.source s WHERE s.id IN (1,3) AND s.slags = 'DAA-udgave') <> 2 THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: kilde 1 og 3 er ikke begge DAA-udgaver';
  END IF;

  -- Rækkerne findes, er afdøde og offentlige (anon skal kunne se markeringerne).
  SELECT array_agg(i ORDER BY i) INTO v_mangler FROM unnest(v_ids) i
   WHERE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id = i);
  SELECT array_agg(p.id ORDER BY p.id) INTO v_levende FROM public.person p
   WHERE p.id = ANY(v_ids) AND p.levende IS DISTINCT FROM false;
  SELECT array_agg(p.id ORDER BY p.id) INTO v_skjult FROM public.person p
   WHERE p.id = ANY(v_ids) AND NOT public.person_offentlig(p.id);
  IF v_mangler IS NOT NULL OR v_levende IS NOT NULL OR v_skjult IS NOT NULL THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: rækker mangler %, er ikke levende = false %, er ikke offentlige %',
      coalesce(v_mangler::text, '{}'), coalesce(v_levende::text, '{}'), coalesce(v_skjult::text, '{}');
  END IF;

  -- Koordinater (med redaktørens øjne) i den forventede udgave.
  SELECT coalesce(jsonb_object_agg(x.person_id::text, x.k), '{}') INTO v_koord
    FROM (SELECT c.person_id, jsonb_agg(c.source_id || ':' || c.provenance_kind ORDER BY c.source_id, c.provenance_kind) AS k
            FROM public.public_person_source_coordinates() c WHERE c.person_id = ANY(v_ids) GROUP BY c.person_id) x;
  SELECT array_agg(u.i ORDER BY u.i) INTO v_uden_koord FROM unnest(v_ids, v_ud) u(i, k)
   WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(coalesce(v_koord -> (u.i::text), '[]')) e
                      WHERE split_part(e, ':', 1)::bigint = u.k);
  IF v_uden_koord IS NOT NULL THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: rækker uden koordinat i den forventede udgave: % (koordinater: %)', v_uden_koord, v_koord;
  END IF;

  -- samme_som: 58 er ukoblet; 137 er kanonisk for netop 937 og 1804; de fire par er samme komponent; 1235/1237 er ikke.
  IF EXISTS (SELECT 1 FROM public.relation rl WHERE rl.rolle IN ('samme_som','ikke_samme_som') AND rl.subjekt_type = 'person'
              AND rl.objekt_type = 'person' AND 58 IN (rl.subjekt_id, rl.objekt_id)) THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: 58 har allerede en samme_som/ikke_samme_som-relation';
  END IF;
  SELECT array_agg(rl.subjekt_id ORDER BY rl.subjekt_id) INTO v_alias FROM public.relation rl
   WHERE rl.rolle = 'samme_som' AND rl.subjekt_type = 'person' AND rl.objekt_type = 'person' AND rl.objekt_id = 137;
  IF v_alias IS DISTINCT FROM ARRAY[937,1804]::bigint[]
     OR EXISTS (SELECT 1 FROM public.relation rl WHERE rl.rolle = 'samme_som' AND rl.subjekt_type = 'person'
                 AND rl.objekt_type = 'person' AND rl.subjekt_id = 137) THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: 137 er ikke kanonisk for netop {937,1804} (aliaser: %)', coalesce(v_alias::text, '{}');
  END IF;
  FOR r IN SELECT * FROM (VALUES (178::bigint, 298::bigint, true), (255, 392, true), (1772, 1035, true),
                                 (1355, 1359, true), (1235, 1237, false)) v(a, b, samme) LOOP
    v_komp := v_komp || jsonb_build_object(r.a || '_' || r.b, pg_temp.hp_rod(r.a) = pg_temp.hp_rod(r.b));
    IF (pg_temp.hp_rod(r.a) = pg_temp.hp_rod(r.b)) IS DISTINCT FROM r.samme THEN
      RAISE EXCEPTION 'HP_MAAL_FEJL: % og % er % samme samme_som-komponent (forventet: %)',
        r.a, r.b, CASE WHEN r.samme THEN 'ikke i' ELSE 'i' END, CASE WHEN r.samme THEN 'samme' ELSE 'forskellige' END;
    END IF;
  END LOOP;

  -- Ingen markeringer endnu.
  SELECT count(*) INTO v_n FROM public.relation rl WHERE rl.rolle IN ('henviser_til','fejlpost_af');
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'HP_MAAL_FEJL: der findes allerede % markeringer (henviser_til/fejlpost_af)', v_n;
  END IF;

  -- Citatkilderne: præcis én narrativ pr. (henvisningspost, udgave), ikke tom, ikke privat. Kun md5 og længde ud.
  FOR r IN SELECT * FROM (VALUES (178::bigint, 1::bigint), (255, 1), (1772, 3), (58, 1)) v(p, k) LOOP
    SELECT count(*), max(md5(btrim(n.tekst))), max(char_length(btrim(n.tekst))), bool_or(coalesce(n.privat, false))
      INTO v_n, v_md5, v_len, v_priv
      FROM public.narrative n WHERE n.subjekt_type = 'person' AND n.subjekt_id = r.p AND n.source_id = r.k;
    IF v_n <> 1 OR coalesce(v_len, 0) = 0 OR v_priv THEN
      RAISE EXCEPTION 'HP_MAAL_FEJL: citatkilden (person %, kilde %) har % narrativer (forventet 1), længde %, privat %',
        r.p, r.k, v_n, v_len, v_priv;
    END IF;
    v_cit := v_cit || jsonb_build_object(r.p || '@' || r.k, jsonb_build_object('md5', v_md5, 'laengde', v_len));
  END LOOP;

  PERFORM set_config('hp.maal', jsonb_build_object(
    'personer', cardinality(v_ids), 'koordinater', v_koord, 'samme_komponent', v_komp,
    'aliaser_for_137', to_jsonb(v_alias), 'markeringer_foer', 0, 'citatkilder', v_cit)::text, true);
END $hp_forhaand$;

-- (b) Oversigt-accept: klientens regel = serverens oversigtsomtaler (som mængder af (person, kilde)) = de 12 kendte.
DO $hp_oversigt$
DECLARE
  -- Redaktørens øjne (aktøren er redaktion): 12 offentlige + 967 og 1014, som er staged (kun redaktionen ser dem; prod 1/12).
  v_forv constant bigint[] := ARRAY[942,944,948,967,974,977,978,991,992,1013,1014,1017,1021,1802];
  v_kun_regel jsonb; v_kun_server jsonb; v_par jsonb; v_ids bigint[];
BEGIN
  CREATE TEMP TABLE hp_ov_regel ON COMMIT DROP AS SELECT * FROM pg_temp.hp_oversigt_regel();
  CREATE TEMP TABLE hp_ov_server ON COMMIT DROP AS SELECT * FROM pg_temp.hp_oversigt_server();
  SELECT coalesce(jsonb_agg(jsonb_build_array(x.person_id, x.source_id) ORDER BY x.person_id, x.source_id), '[]')
    INTO v_kun_regel FROM (SELECT * FROM hp_ov_regel EXCEPT SELECT * FROM hp_ov_server) x;
  SELECT coalesce(jsonb_agg(jsonb_build_array(x.person_id, x.source_id) ORDER BY x.person_id, x.source_id), '[]')
    INTO v_kun_server FROM (SELECT * FROM hp_ov_server EXCEPT SELECT * FROM hp_ov_regel) x;
  SELECT coalesce(jsonb_agg(jsonb_build_array(x.person_id, x.source_id) ORDER BY x.person_id, x.source_id), '[]'),
         array_agg(DISTINCT x.person_id ORDER BY x.person_id)
    INTO v_par, v_ids FROM hp_ov_regel x;
  IF v_kun_regel <> '[]' OR v_kun_server <> '[]' OR v_ids IS DISTINCT FROM v_forv THEN
    RAISE EXCEPTION 'HP_OVERSIGT_FEJL: kun i klientreglen %, kun i overview_mention_narratives %, forventede %, reglen gav %',
      v_kun_regel, v_kun_server, v_forv, coalesce(v_ids::text, '{}');
  END IF;
  PERFORM set_config('hp.oversigt_foer', v_par::text, true);
  PERFORM set_config('hp.maal', (current_setting('hp.maal')::jsonb
    || jsonb_build_object('oversigt', jsonb_build_object('antal', cardinality(v_ids), 'ids', to_jsonb(v_ids),
                                                         'par', v_par, 'regel_lig_server', true)))::text, true);
END $hp_oversigt$;
-- ===== SLUT-MARKØR FÆLLES =====
\endif

\if :hp_maal
-- ===== BEGIN-MARKØR MÅL-HALE =====
DO $hp_maal$ BEGIN
  RAISE EXCEPTION 'MÅL OK: %', current_setting('hp.maal')::jsonb || jsonb_build_object('trin', 'maal');
END $hp_maal$;
-- ===== SLUT-MARKØR MÅL-HALE =====
\endif

\if :hp_ceremoni
-- ===== BEGIN-MARKØR CEREMONI (PRØVE og SKRIV; ren SQL herfra) =====
-- De syv kald. Hvert kald: ryd app.change_set_id, kald, gem sættets id. Citatet læses i SQL og gives direkte videre.
DO $hp_ceremoni$
DECLARE
  v_cs bigint[] := '{}'; v_rel bigint[] := '{}'; v_id bigint; v_c text; v_tekst text; v_n int; r record;
  v_begrundelse constant text := 'DAA 2018-20 kender kun den rigtige post; projektejeren 2026-12-01';
BEGIN
  PERFORM set_config('app.change_set_id', '', true);
  v_id := public.red_samme_som(58, 137);
  v_c := nullif(current_setting('app.change_set_id', true), '');
  IF v_c IS NULL THEN
    RAISE EXCEPTION 'HP_CEREMONI_FEJL: red_samme_som(58, 137) åbnede intet ændringssæt';
  END IF;
  v_cs := v_cs || v_c::bigint;
  PERFORM set_config('hp.samme', v_id::text, true);

  FOR r IN SELECT * FROM (VALUES
      (1, 178::bigint, 298::bigint, 'henviser_til', 1::bigint),
      (2, 255, 392, 'henviser_til', 1),
      (3, 1772, 1035, 'henviser_til', 3),
      (4, 58, 137, 'henviser_til', 1),
      (5, 1355, 1359, 'fejlpost_af', NULL),
      (6, 1235, 1237, 'fejlpost_af', NULL)) v(nr, fra, til, rolle, kilde) ORDER BY v.nr LOOP
    IF r.rolle = 'henviser_til' THEN
      SELECT count(*) INTO v_n FROM public.narrative n
       WHERE n.subjekt_type = 'person' AND n.subjekt_id = r.fra AND n.source_id = r.kilde;
      IF v_n <> 1 THEN
        RAISE EXCEPTION 'HP_CEREMONI_FEJL: citatkilden (person %, kilde %) har % narrativer', r.fra, r.kilde, v_n;
      END IF;
      SELECT n.tekst INTO v_tekst FROM public.narrative n
       WHERE n.subjekt_type = 'person' AND n.subjekt_id = r.fra AND n.source_id = r.kilde;
    ELSE
      v_tekst := v_begrundelse;
    END IF;
    PERFORM set_config('app.change_set_id', '', true);
    v_id := public.red_marker_post(r.fra, r.til, r.rolle, r.kilde, v_tekst);
    v_c := nullif(current_setting('app.change_set_id', true), '');
    IF v_id IS NULL OR v_c IS NULL THEN
      RAISE EXCEPTION 'HP_CEREMONI_FEJL: red_marker_post(%, %, %) gav relation % i ændringssæt %', r.fra, r.til, r.rolle, v_id, v_c;
    END IF;
    v_cs := v_cs || v_c::bigint;
    v_rel := v_rel || v_id;
  END LOOP;
  PERFORM set_config('app.change_set_id', '', true);
  PERFORM set_config('hp.cs', array_to_string(v_cs, ','), true);
  PERFORM set_config('hp.rel', array_to_string(v_rel, ','), true);
END $hp_ceremoni$;

-- Den udskudte vagt (trg_postmarkering_udskudt) og andre udskudte tjek fyres nu, ikke først ved COMMIT, så PRØVE også
-- prøver dem.
SET CONSTRAINTS ALL IMMEDIATE;

-- Kontrol: alle afvigelser samles og stopper trinnet; ellers bygges rapporten (kun id'er, antal og md5).
DO $hp_kontrol$
DECLARE
  v_cs constant bigint[] := string_to_array(current_setting('hp.cs'), ',')::bigint[];
  v_rel constant bigint[] := string_to_array(current_setting('hp.rel'), ',')::bigint[];
  v_samme constant bigint := current_setting('hp.samme')::bigint;
  v_begrundelse constant text := 'DAA 2018-20 kender kun den rigtige post; projektejeren 2026-12-01';
  v_fejl text := ''; v_n int; v_ass bigint; v_md5 text; v_forv_md5 text; r record;
  v_ev jsonb := '{}'; v_cit jsonb := '{}'; v_ov_regel jsonb; v_ov_server jsonb; v_ov_foer jsonb;
BEGIN
  -- Syv forskellige ændringssæt: først red_samme_som, så seks red_marker_post, alle af en redaktør.
  IF cardinality(v_cs) <> 7 OR (SELECT count(DISTINCT x) FROM unnest(v_cs) x) <> 7 THEN
    v_fejl := v_fejl || format(' ændringssæt=%s;', v_cs);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.change_set c WHERE c.id = v_cs[1] AND c.operation = 'red_samme_som'
                  AND c.actor_rolle = 'redaktion') THEN
    v_fejl := v_fejl || format(' sæt %s er ikke red_samme_som af redaktion;', v_cs[1]);
  END IF;
  SELECT count(*) INTO v_n FROM public.change_set c
   WHERE c.id = ANY(v_cs[2:7]) AND c.operation = 'red_marker_post' AND c.actor_rolle = 'redaktion';
  IF v_n <> 6 THEN v_fejl := v_fejl || format(' %s af 6 sæt er red_marker_post af redaktion;', v_n); END IF;

  -- samme_som 58 → 137 med én påstand og afklaret konklusion, logget i første sæt.
  IF NOT EXISTS (SELECT 1 FROM public.relation rl WHERE rl.id = v_samme AND rl.rolle = 'samme_som' AND rl.subjekt_type = 'person'
                  AND rl.subjekt_id = 58 AND rl.objekt_type = 'person' AND rl.objekt_id = 137) THEN
    v_fejl := v_fejl || format(' samme_som-relation %s er ikke 58 → 137;', v_samme);
  END IF;
  IF (SELECT count(*) FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_samme
       AND c.status = 'afklaret') <> 1
     OR (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_samme) <> 1 THEN
    v_fejl := v_fejl || ' samme_som-relationen har ikke én påstand og én afklaret konklusion;';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.change_event e WHERE e.change_set_id = v_cs[1] AND e.op = 'INSERT'
                  AND e.tabel = 'relation' AND e.row_pk->>'id' = v_samme::text) THEN
    v_fejl := v_fejl || ' samme_som-relationen er ikke logget i første sæt;';
  END IF;
  IF pg_temp.hp_rod(58) <> pg_temp.hp_rod(137) THEN v_fejl := v_fejl || ' 58 og 137 er ikke samme komponent;'; END IF;
  IF pg_temp.hp_rod(1235) = pg_temp.hp_rod(1237) THEN v_fejl := v_fejl || ' 1235 og 1237 er blevet samme komponent;'; END IF;

  -- De seks markeringer, hver med præcis én påstand, én afklaret konklusion og én citation, logget i eget sæt.
  FOR r IN SELECT * FROM (VALUES
      (1, 178::bigint, 298::bigint, 'henviser_til', 1::bigint),
      (2, 255, 392, 'henviser_til', 1),
      (3, 1772, 1035, 'henviser_til', 3),
      (4, 58, 137, 'henviser_til', 1),
      (5, 1355, 1359, 'fejlpost_af', NULL),
      (6, 1235, 1237, 'fejlpost_af', NULL)) v(nr, fra, til, rolle, kilde) ORDER BY v.nr LOOP
    IF NOT EXISTS (SELECT 1 FROM public.relation x WHERE x.id = v_rel[r.nr] AND x.rolle = r.rolle AND x.subjekt_type = 'person'
                    AND x.subjekt_id = r.fra AND x.objekt_type = 'person' AND x.objekt_id = r.til) THEN
      v_fejl := v_fejl || format(' relation %s er ikke %s %s → %s;', v_rel[r.nr], r.rolle, r.fra, r.til);
    END IF;
    SELECT count(*), max(a.id) INTO v_n, v_ass FROM public.assertion a
     WHERE a.target_type = 'relation' AND a.target_id = v_rel[r.nr] AND a.vaerdi_tekst = r.rolle AND a.uforanderlig;
    IF v_n <> 1 OR (SELECT count(*) FROM public.assertion a WHERE a.target_type = 'relation' AND a.target_id = v_rel[r.nr]) <> 1 THEN
      v_fejl := v_fejl || format(' relation %s har ikke én uforanderlig påstand;', v_rel[r.nr]);
    END IF;
    IF (SELECT count(*) FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_rel[r.nr]) <> 1
       OR NOT EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_rel[r.nr]
                       AND c.status = 'afklaret' AND c.valgt_assertion_id = v_ass) THEN
      v_fejl := v_fejl || format(' relation %s har ikke én afklaret konklusion på påstanden;', v_rel[r.nr]);
    END IF;
    IF r.rolle = 'henviser_til' THEN
      SELECT md5(btrim(n.tekst)) INTO v_forv_md5 FROM public.narrative n
       WHERE n.subjekt_type = 'person' AND n.subjekt_id = r.fra AND n.source_id = r.kilde;
    ELSE
      v_forv_md5 := md5(v_begrundelse);
    END IF;
    SELECT count(*), max(md5(c.citat_tekst)) INTO v_n, v_md5 FROM public.citation c WHERE c.assertion_id = v_ass;
    IF v_n <> 1 OR v_md5 IS DISTINCT FROM v_forv_md5
       OR NOT EXISTS (SELECT 1 FROM public.citation c WHERE c.assertion_id = v_ass
                       AND c.source_id IS NOT DISTINCT FROM r.kilde
                       AND c.kvalitet = CASE r.rolle WHEN 'henviser_til' THEN 'primær' ELSE 'sekundær' END) THEN
      v_fejl := v_fejl || format(' relation %s har ikke én citation med kilde %s og forventet ordlyd;', v_rel[r.nr], r.kilde);
    END IF;
    v_cit := v_cit || jsonb_build_object(v_rel[r.nr]::text, jsonb_build_object('md5', v_md5, 'kilde', r.kilde));
    SELECT count(*) INTO v_n FROM public.change_event e
     WHERE e.change_set_id = v_cs[r.nr + 1] AND e.op = 'INSERT'
       AND (e.tabel, e.row_pk->>'id') IN (('relation', v_rel[r.nr]::text), ('assertion', v_ass::text),
            ('conclusion', (SELECT c.id::text FROM public.conclusion c WHERE c.target_type = 'relation' AND c.target_id = v_rel[r.nr])),
            ('citation', (SELECT c.id::text FROM public.citation c WHERE c.assertion_id = v_ass)));
    IF v_n <> 4 THEN
      v_fejl := v_fejl || format(' sæt %s logger %s af relationens 4 rækker;', v_cs[r.nr + 1], v_n);
    END IF;
  END LOOP;
  SELECT count(*) INTO v_n FROM public.relation x WHERE x.rolle IN ('henviser_til','fejlpost_af');
  IF v_n <> 6 THEN v_fejl := v_fejl || format(' %s markeringer i alt (forventet 6);', v_n); END IF;

  IF v_fejl <> '' THEN RAISE EXCEPTION 'HP_KONTROL_FEJL:%', v_fejl; END IF;

  SELECT jsonb_object_agg(x.id::text, x.n) INTO v_ev
    FROM (SELECT c.id, (SELECT count(*) FROM public.change_event e WHERE e.change_set_id = c.id) AS n
            FROM unnest(v_cs) c(id)) x;
  -- Oversigtsmængderne efter ceremonien (oplysning, ikke vagt): klientreglen skal være uændret; serverens kan få 58 med.
  SELECT coalesce(jsonb_agg(jsonb_build_array(x.person_id, x.source_id) ORDER BY x.person_id, x.source_id), '[]')
    INTO v_ov_regel FROM pg_temp.hp_oversigt_regel() x;
  SELECT coalesce(jsonb_agg(jsonb_build_array(x.person_id, x.source_id) ORDER BY x.person_id, x.source_id), '[]')
    INTO v_ov_server FROM pg_temp.hp_oversigt_server() x;
  v_ov_foer := current_setting('hp.oversigt_foer')::jsonb;

  PERFORM set_config('hp.rapport', jsonb_build_object(
    'change_sets', to_jsonb(v_cs),
    'change_set_operationer', jsonb_build_array('red_samme_som', 'red_marker_post x6'),
    'events_pr_saet', v_ev,
    'samme_som_relation', v_samme,
    'markeringer', jsonb_build_object('henviser_til', to_jsonb(v_rel[1:4]), 'fejlpost_af', to_jsonb(v_rel[5:6])),
    'citater', v_cit,
    'oversigt_efter', jsonb_build_object('regel_uaendret', v_ov_regel = v_ov_foer, 'server_uaendret', v_ov_server = v_ov_foer,
                                         'regel', v_ov_regel, 'server', v_ov_server),
    'fortryd_nyeste_foerst', (SELECT jsonb_agg(format('red_fortryd_change_set(%s)', x) ORDER BY o DESC)
                                FROM unnest(v_cs) WITH ORDINALITY u(x, o)))::text, true);
END $hp_kontrol$;
-- ===== SLUT-MARKØR CEREMONI =====
\endif

\if :hp_proeve
-- ===== BEGIN-MARKØR PRØVE-HALE =====
DO $hp_proeve$ BEGIN RAISE EXCEPTION 'PRØVE OK: %', current_setting('hp.rapport'); END $hp_proeve$;
-- ===== SLUT-MARKØR PRØVE-HALE =====
\endif

\if :hp_skriv
-- ===== BEGIN-MARKØR SKRIV-HALE =====
-- Rapporten gemmes i en sessions-GUC (is_local = false), som overlever COMMIT, og vises som sidste udsagn.
SELECT set_config('hp.rapport_ud', current_setting('hp.rapport'), false) IS NOT NULL AS rapport_gemt;
COMMIT;
SELECT current_setting('hp.rapport_ud')::jsonb || jsonb_build_object('trin', 'skriv', 'commit', true) AS hp_rapport;
-- ===== SLUT-MARKØR SKRIV-HALE =====
\endif

\if :hp_anon
-- ===== BEGIN-MARKØR ANON-TJEK (efter SKRIV; ren SQL herfra) =====
BEGIN;
SELECT set_config('request.jwt.claim.sub', '', true) IS NOT NULL
   AND set_config('request.jwt.claims', '', true) IS NOT NULL AS uid_ryddet;
SET LOCAL ROLE anon;
SELECT set_config('hp.anon_n', count(*)::text, true) IS NOT NULL
   AND set_config('hp.anon_uid', coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                                          nullif(current_setting('request.jwt.claims', true), ''), ''), true) IS NOT NULL
   AND set_config('hp.anon_rolle', current_user, true) IS NOT NULL AS talt
  FROM public.relation r WHERE r.rolle IN ('henviser_til','fejlpost_af');
RESET ROLE;
DO $hp_anon$
BEGIN
  IF current_setting('hp.anon_uid') <> '' OR current_setting('hp.anon_rolle') <> 'anon' THEN
    RAISE EXCEPTION 'HP_ANON_FEJL: tællingen kørte ikke som gæst (rolle %, med uid: %)',
      current_setting('hp.anon_rolle'), current_setting('hp.anon_uid') <> '';
  END IF;
  IF current_setting('hp.anon_n')::int <> 6 THEN
    RAISE EXCEPTION 'HP_ANON_FEJL: anon ser % markeringer (forventet 6)', current_setting('hp.anon_n');
  END IF;
  RAISE EXCEPTION 'ANON OK: %', jsonb_build_object('trin', 'anon', 'anon_markeringer', current_setting('hp.anon_n')::int);
END $hp_anon$;
-- ===== SLUT-MARKØR ANON-TJEK =====
\endif
