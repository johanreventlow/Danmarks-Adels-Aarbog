-- #883 B0: hvilke rækker kan kalderen læse? Én linje »tabel|id« pr. række, sorteret. psql -At -v rolle=<anon|authenticated> -v uid=<uid eller tom>.
\set ON_ERROR_STOP on
BEGIN TRANSACTION READ ONLY;
SELECT set_config('request.jwt.claim.sub', :'uid', true) \g /dev/null
SET LOCAL ROLE :rolle;
SELECT l FROM (
  SELECT 'fact|' || id AS l FROM fact UNION ALL SELECT 'assertion|' || id FROM assertion
  UNION ALL SELECT 'conclusion|' || target_type || target_id FROM conclusion UNION ALL SELECT 'citation|' || id FROM citation
  UNION ALL SELECT 'note|' || id FROM note UNION ALL SELECT 'fact_stedform|' || fact_id FROM fact_stedform
  UNION ALL SELECT 'place_navneform|' || id FROM place_navneform UNION ALL SELECT 'text_mention|' || kilde_type || kilde_id FROM text_mention
  UNION ALL SELECT 'person|' || id FROM person UNION ALL SELECT 'family_member|' || family_id || '-' || person_id || rolle FROM family_member
  UNION ALL SELECT 'relation|' || id FROM relation UNION ALL SELECT 'narrative|' || id FROM narrative
  UNION ALL SELECT 'haendelse|' || id FROM haendelse UNION ALL SELECT 'story|' || id FROM story UNION ALL SELECT 'media|' || id FROM media) x ORDER BY l COLLATE "C";
ROLLBACK;
