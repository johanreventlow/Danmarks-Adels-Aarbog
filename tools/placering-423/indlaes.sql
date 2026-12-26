-- #423 punkt 13: placering af V-82..V-92 som tillæg til trin 5c-1. Design: docs/superpowers/specs/
-- 2026-12-23-placering-v82-v92-423-design.md. Fælles start for skriv.sql og fortryd.sql: åbner transaktionen, læser
-- poster.json og slår record, anker, helpost, hovedperson, person og linje op. Den kaldende slutter med COMMIT/ROLLBACK.
-- Brug: psql -X -At -v ON_ERROR_STOP=1 -v poster_path=<fil> -v poster_sha=<sha256> -f indlaes.sql -f skriv.sql -c COMMIT
-- Fejltekster bærer kun koder og antal, aldrig navne.
\set QUIET on
\set ON_ERROR_STOP on
\set m `cat :'poster_path'`
BEGIN;
SET LOCAL statement_timeout = '15min';
SET LOCAL lock_timeout = '10s';
DO $t$ BEGIN
  IF current_setting('statement_timeout')<>'15min' THEN RAISE EXCEPTION 'FIX423_PRE_TIMEOUT'; END IF;
  -- De gemte koordinater bygges kun om ved COMMIT i read committed (private.koordinat_genopbyg).
  IF current_setting('transaction_isolation')<>'read committed' THEN RAISE EXCEPTION 'FIX423_PRE_ISOLATION'; END IF;
END $t$;
SELECT set_config('fix423.m', :'m', true), set_config('fix423.sha', :'poster_sha', true),
       set_config('request.jwt.claim.sub', coalesce((SELECT p.id::text FROM public.profiles p
         WHERE p.rolle='redaktion' ORDER BY p.id LIMIT 1),''), true) \g /dev/null
SELECT :'m'::jsonb->>'source_id' AS src, coalesce(:'m'::jsonb->>'slaegt','') AS slaegt \gset

CREATE TEMP TABLE fix423_post ON COMMIT DROP AS
SELECT p->>'record_key' AS record_key, p, r.id AS record_id, a.n AS ankre, h.n AS helposter, h.obs AS basis_obs,
       h.char_from, pe.person_id, e.id AS entry_id, s.n AS personaer, s.persona_id,
       i.canonical_person_id AS identitet,
       (SELECT rp.id FROM private.source_record_placement rp WHERE rp.source_record_id=r.id ORDER BY rp.id LIMIT 1) AS rp,
       (SELECT pp.id FROM private.source_persona_placement pp WHERE pp.source_persona_id=s.persona_id ORDER BY pp.id LIMIT 1) AS pp
  FROM jsonb_array_elements(:'m'::jsonb->'poster') p
  LEFT JOIN private.source_record r ON r.source_id=:src AND r.record_key=p->>'record_key'
  LEFT JOIN public.person_external_id pe ON pe.source_id=:src AND pe.record_key=p->>'record_key'
  -- Kilden kan have flere slægters stamtavler (trin 7b); linjekoden slås kun op i filens egen slægt.
  LEFT JOIN (public.lineage_scheme ls JOIN public.slaegt sl ON sl.id=ls.slaegt_id AND sl.navn=:'slaegt')
    ON ls.source_id=:src AND ls.kind='stamtavle'
  LEFT JOIN public.lineage_scheme_entry e ON e.scheme_id=ls.id AND e.code=p->>'entry_code'
  LEFT JOIN LATERAL (SELECT count(*) AS n FROM private.source_record_anchor_current ac
                      WHERE ac.source_record_id=r.id AND ac.decision_status='accepted') a ON true
  LEFT JOIN LATERAL (SELECT count(*) AS n, min(o.id::text)::uuid AS obs, min(o.char_from) AS char_from
                       FROM private.source_record_anchor_current ac
                       JOIN private.source_observation o ON o.occurrence_id=ac.occurrence_id
                        AND o.parent_observation_id IS NULL AND o.observation_kind='person_post'
                      WHERE ac.source_record_id=r.id AND ac.decision_status='accepted') h ON true
  LEFT JOIN LATERAL (SELECT count(*) AS n, min(spm.persona_id::text)::uuid AS persona_id
                       FROM private.source_mention sm
                       JOIN private.source_persona_mention spm ON spm.mention_id=sm.id AND spm.mention_role='primary'
                      WHERE sm.observation_id=h.obs) s ON true
  LEFT JOIN private.source_persona_identity i ON i.source_persona_id=s.persona_id AND i.decision_status='accepted';
ANALYZE fix423_post;

-- Antal og sha256 over de placeringer i filens slægt, der ikke hører til filens poster (samme tekst som byg.py). Afgørelsernes
-- status og version er med i den anden hash, så også en ændret afgørelse opdages mellem før og efter; den dækker alle
-- slægter i kilden.
CREATE OR REPLACE FUNCTION pg_temp.fix423_oevrige(OUT antal bigint, OUT sha text, OUT afgoerelser text) LANGUAGE sql AS $f$
  SELECT count(*) FILTER (WHERE x.egen),
         encode(extensions.digest(coalesce(string_agg(x.t, E'\n' ORDER BY x.t COLLATE "C") FILTER (WHERE x.egen),''),'sha256'),'hex'),
         md5(string_agg(x.d, E'\n' ORDER BY x.d COLLATE "C"))
    FROM (SELECT concat_ws('|', r.record_key, e.code, coalesce(rp.printed_number,''), coalesce(rp.generation_local::text,''),
                   coalesce(rp.generation_label_raw,''), coalesce(rp.generation_global::text,''), coalesce(rp.kuld_label,''),
                   array_to_string(rp.section_path,',')) AS t,
                 sl.navn=current_setting('fix423.m')::jsonb->>'slaegt' AS egen,
                 (SELECT string_agg(d::text,'#' ORDER BY d.version) FROM private.source_record_placement_decision d
                   WHERE d.placement_id=rp.id) AS d
            FROM private.source_record_placement rp
            JOIN private.source_record r ON r.id=rp.source_record_id
            JOIN public.lineage_scheme_entry e ON e.id=rp.scheme_entry_id
            JOIN public.slaegt sl ON sl.id=e.slaegt_id
           WHERE r.source_id=(current_setting('fix423.m')::jsonb->>'source_id')::bigint
             AND r.record_key NOT IN (SELECT f.record_key FROM pg_temp.fix423_post f)) x
$f$;

-- Læsernes svar som hash pr. læser: 5c-1's fem læsere plus koordinaterne. Personerne er kildens egne og alle, der er
-- koblet »samme som« med en af posterne. Koordinaternes oprindelse er taget ud for posterne: den er den ventede ændring.
CREATE TEMP TABLE fix423_laeser (fase text, laeser text, hash text, PRIMARY KEY (fase, laeser)) ON COMMIT DROP;
CREATE OR REPLACE FUNCTION pg_temp.fix423_laesere(p_fase text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_src bigint:=(current_setting('fix423.m')::jsonb->>'source_id')::bigint; v_p bigint[]; h text[]; t text;
BEGIN
  WITH RECURSIVE k AS (
    SELECT r.subjekt_id a, r.objekt_id b FROM public.relation r
     WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
  ), g(id) AS (
    SELECT f.person_id FROM pg_temp.fix423_post f
    UNION SELECT CASE WHEN k.a=g.id THEN k.b ELSE k.a END FROM g JOIN k ON g.id IN (k.a,k.b)
  ) SELECT array_agg(u.id ORDER BY u.id) INTO v_p
      FROM (SELECT g.id FROM g UNION SELECT pe.person_id FROM public.person_external_id pe WHERE pe.source_id=v_src) u;
  SET LOCAL ROLE authenticated;
  h[1]:=(SELECT md5(string_agg(g::text,'|' ORDER BY g::text)) FROM public.red_person_grid() g);
  h[2]:=md5(public.red_match_personer()::text);
  RESET ROLE;
  h[3]:=(SELECT md5(string_agg(s::text,'|' ORDER BY s::text))
           FROM public.public_family_sources(ARRAY(SELECT id FROM public.family ORDER BY id)) s);
  h[4]:=(SELECT md5(string_agg(s::text,'|' ORDER BY s::text)) FROM public.public_person_bio_source_versions_v2(v_p) s);
  -- Visningscachen regnes om i en undtagelsesblok, som ruller cachen tilbage.
  BEGIN
    PERFORM public.regen_person_visning(x) FROM unnest(v_p) x;
    t:=(SELECT md5(string_agg(row(p.id,p.visning_navn,p.visning_foedt,p.visning_doed,p.visning_titel,p.visning_efternavn,
                                  p.visning_fuldt_navn)::text,'|' ORDER BY p.id)) FROM public.person p WHERE p.id=ANY(v_p));
    RAISE EXCEPTION 'FIX423_CACHE_ROLLBACK';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'FIX423_CACHE_ROLLBACK' THEN RAISE; END IF;
  END;
  h[5]:=t;
  h[6]:=(SELECT md5(string_agg((CASE WHEN k.source_id=v_src AND k.person_id IN (SELECT f.person_id FROM pg_temp.fix423_post f)
                                     THEN to_jsonb(k)-'provenance_kind' ELSE to_jsonb(k) END)::text,'|'
                               ORDER BY k.person_id,k.source_id)) FROM private.person_kilde_koordinat_beregn() k);
  INSERT INTO pg_temp.fix423_laeser SELECT p_fase, n, coalesce(h[o],'tom')
    FROM unnest(ARRAY['person_grid','match_personer','familiekilder','biografier','visning','koordinater'])
         WITH ORDINALITY u(n,o);
END $f$;

CREATE OR REPLACE FUNCTION pg_temp.fix423_uens(p_a text, p_b text) RETURNS text LANGUAGE sql AS $f$
  SELECT string_agg(a.laeser, ',' ORDER BY a.laeser) FROM pg_temp.fix423_laeser a
    JOIN pg_temp.fix423_laeser b USING (laeser) WHERE a.fase=p_a AND b.fase=p_b AND a.hash<>b.hash
$f$;

-- Publiceringstilstanden for alle kildens poster.
CREATE OR REPLACE FUNCTION pg_temp.fix423_publicering() RETURNS TABLE(record_key text, person_id bigint, status text, eligibility text,
  blokeret boolean, sha text) LANGUAGE sql AS $f$
  SELECT pe.record_key, pe.person_id, s->>'publication_status', s->>'eligibility_status',
         (s->>'blocking_reason') IS NOT NULL, s->>'state_sha256'
    FROM public.person_external_id pe, LATERAL private.narrative_record_state(pe.person_id,pe.source_id,pe.record_key) s
   WHERE pe.source_id=(current_setting('fix423.m')::jsonb->>'source_id')::bigint AND pe.record_key IS NOT NULL
$f$;
CREATE TEMP TABLE fix423_pub_foer ON COMMIT DROP AS SELECT * FROM pg_temp.fix423_publicering();
-- Identitetskomponenternes linjer: kun komponenter med en af posterne må ændre sig (tjekkes i skriv.sql og fortryd.sql).
CREATE TEMP TABLE fix423_komp_foer ON COMMIT DROP AS SELECT * FROM private.membership_component_states();
CREATE TEMP TABLE fix423_oevrige_foer ON COMMIT DROP AS SELECT * FROM pg_temp.fix423_oevrige();

DO $faelles$
BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'FIX423_PRE_ROLE'; END IF;
  IF btrim(coalesce(current_setting('app.change_set_id',true),''))<>'' THEN RAISE EXCEPTION 'FIX423_PRE_GUC'; END IF;
  IF EXISTS (SELECT 1 FROM fix423_pub_foer WHERE status='stale_published') THEN RAISE EXCEPTION 'FIX423_PRE_STALE'; END IF;
  IF (SELECT count(*) FROM fix423_post)=0 OR (SELECT count(*)<>count(DISTINCT record_key) FROM fix423_post)
     OR EXISTS (SELECT 1 FROM fix423_post WHERE record_id IS NULL OR person_id IS NULL OR entry_id IS NULL
                   OR ankre<>1 OR helposter<>1 OR personaer<>1 OR identitet IS DISTINCT FROM person_id) THEN
    RAISE EXCEPTION 'FIX423_PRE_POSTER n=%', (SELECT count(*) FROM fix423_post WHERE record_id IS NULL OR person_id IS NULL
      OR entry_id IS NULL OR ankre<>1 OR helposter<>1 OR personaer<>1 OR identitet IS DISTINCT FROM person_id);
  END IF;
END $faelles$;
SELECT pg_temp.fix423_laesere('foer') \g /dev/null
