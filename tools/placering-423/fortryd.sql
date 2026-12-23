-- #423 punkt 13: fortryder placeringen af filens poster (runbook 150's rækkefølge). Køres efter indlaes.sql eller, i
-- generalprøven, lige efter skriv.sql. Placeringerne slettes ikke, men får afgørelsen »superseded«; skriv.sql kan
-- derefter ikke køres igen for de samme poster.
DO $pre$ BEGIN
  IF EXISTS (SELECT 1 FROM fix423_post f WHERE f.rp IS NULL OR f.pp IS NULL
       OR (SELECT count(*) FROM private.source_record_placement x WHERE x.source_record_id=f.record_id)<>1
       OR (SELECT count(*) FROM private.source_persona_placement x WHERE x.source_persona_id=f.persona_id)<>1
       OR NOT EXISTS (SELECT 1 FROM private.source_record_placement_current c WHERE c.id=f.rp AND c.decision_status='accepted'
                         AND c.evidence->>'decided_by_name'='#423 punkt 13' AND c.version=1)
       OR NOT EXISTS (SELECT 1 FROM private.source_persona_placement_current c WHERE c.id=f.pp AND c.decision_status='accepted'
                         AND c.version=1)) THEN RAISE EXCEPTION 'FIX423_FORTRYD_FASE'; END IF;
END $pre$;
CREATE TEMP TABLE fix423_fortryd ON COMMIT DROP AS
SELECT f.record_key, f.person_id, f.rp, f.pp, l.lineage_id FROM fix423_post f
  LEFT JOIN public.person_lineage_membership l ON l.person_id=f.person_id AND l.source_basis->>'persona_placement_id'=f.pp::text;
GRANT SELECT ON fix423_fortryd TO authenticated;
DO $m$ BEGIN
  IF EXISTS (SELECT 1 FROM fix423_fortryd WHERE lineage_id IS NULL) THEN RAISE EXCEPTION 'FIX423_FORTRYD_MEDLEMSKAB'; END IF;
END $m$;
SET LOCAL ROLE authenticated;
DO $f$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM pg_temp.fix423_fortryd ORDER BY record_key COLLATE "C" LOOP
    PERFORM set_config('app.change_set_id','',true);
    PERFORM public.red_reverse_placement_membership(r.person_id,r.lineage_id,'#423 punkt 13: fortrudt');
    PERFORM set_config('app.change_set_id','',true);
    PERFORM public.red_decide_source_persona_placement(r.pp,1,'superseded','{"basis":"#423 fortrudt"}');
    PERFORM set_config('app.change_set_id','',true);
    PERFORM public.red_decide_source_record_placement(r.rp,1,'superseded','{"basis":"#423 fortrudt"}');
  END LOOP;
  PERFORM set_config('app.change_set_id','',true);
END $f$;
RESET ROLE;
CREATE TEMP TABLE fix423_reval2 ON COMMIT DROP AS SELECT * FROM pg_temp.fix423_publicering() WHERE status='stale_published';
DO $mid$ BEGIN
  IF EXISTS (SELECT 1 FROM fix423_reval2 WHERE record_key NOT IN (SELECT record_key FROM fix423_post)) THEN
    RAISE EXCEPTION 'FIX423_FORTRYD_ANDRE_FORAELDET'; END IF;
END $mid$;
GRANT SELECT ON fix423_reval2 TO authenticated;
SET LOCAL ROLE authenticated;
\o /dev/null
SELECT format('SELECT set_config(%L,%L,true), public.red_revalider_person_narrative_record(%s,%s,%L,%L)',
              'app.change_set_id','',person_id,:src,record_key,sha) FROM fix423_reval2 ORDER BY record_key COLLATE "C" \gexec
\o
RESET ROLE;
SELECT set_config('app.change_set_id','',true) \g /dev/null
SELECT count(private.record_legacy_disposition(person_id,:src,'unresolved',NULL,
         '{"rule_version":"placement-membership-v1","decided_by_name":"#423 punkt 13","basis":"fortrudt"}')) AS n_fortrudt
  FROM fix423_fortryd \gset
SELECT pg_temp.fix423_laesere('fortrudt') \g /dev/null
DO $post$
DECLARE v_src bigint:=(current_setting('fix423.m')::jsonb->>'source_id')::bigint; v_uens text;
BEGIN
  IF EXISTS (SELECT 1 FROM public.person_lineage_membership l JOIN fix423_post f USING (person_id))
     OR EXISTS (SELECT 1 FROM public.person_slaegt_membership l JOIN fix423_post f USING (person_id))
     OR EXISTS (SELECT 1 FROM private.source_record_placement_current c JOIN fix423_post f ON f.rp=c.id WHERE c.decision_status='accepted')
     OR EXISTS (SELECT 1 FROM fix423_post f WHERE NOT EXISTS (
          SELECT 1 FROM private.legacy_placement_disposition_current d WHERE d.source_id=v_src AND d.person_id=f.person_id
             AND d.disposition='unresolved' AND d.is_current))
     OR (SELECT x::text FROM pg_temp.fix423_oevrige() x) IS DISTINCT FROM (SELECT x::text FROM fix423_oevrige_foer x) THEN
    RAISE EXCEPTION 'FIX423_FORTRYD_POST'; END IF;
  IF EXISTS (SELECT 1 FROM fix423_pub_foer f FULL JOIN pg_temp.fix423_publicering() x USING (record_key,person_id)
              WHERE (f.status,f.eligibility,f.blokeret) IS DISTINCT FROM (x.status,x.eligibility,x.blokeret)) THEN
    RAISE EXCEPTION 'FIX423_FORTRYD_PUBLICERING'; END IF;
  IF EXISTS (SELECT 1 FROM private.membership_component_states() k WHERE k.state='conflict'
               AND NOT EXISTS (SELECT 1 FROM fix423_komp_foer f WHERE f.component_root=k.component_root AND f.state='conflict')) THEN
    RAISE EXCEPTION 'FIX423_FORTRYD_KOMPONENT'; END IF;
  v_uens:=pg_temp.fix423_uens('foer','fortrudt');
  IF v_uens IS NOT NULL THEN RAISE EXCEPTION 'FIX423_FORTRYD_LAESERE %', v_uens; END IF;
END $post$;
\echo FIX423_FORTRUDT poster=:n_fortrudt
