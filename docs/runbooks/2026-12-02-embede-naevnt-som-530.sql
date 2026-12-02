-- #530: embeder, hvis dato kun er et belæg (»var 1675 ritmester«, »1333 beseglede som landstingshører«), markeres som
-- floruit og vises som »nævnt som …« (projektejeren 2026-12-02; docs/decisions.md samme dato).
--
-- Grundlag: projektejerens afgørelsesark (job-tmp 530/ark-530.html, kun afdøde og ikke-private), svarfil med
-- data_sha256 og svar_sha256 nedenfor i målblokken. Kun rækker med valget »nævnt som« står i målblokken.
--
-- Pr. række (evidenskæden, invariant 1: intet overskrives):
--   1. Ny påstand på relationen: samme vaerdi_tekst og date_raw/date_min/date_max som den valgte, date_qualifier
--      'floruit', uforanderlig = false (redaktionens læsning af bogens tekst).
--   2. Citation kopieret fra den valgte påstand (samme kilde, side, tekst og kvalitet), som red_ret_ejerforhold.
--   3. Konklusionen peger på den nye påstand; den gamle påstand og dens citation bevares.
--   4. relation.period_type = 'floruit' (læserens visningsfelt, som red_ret_ejerforhold opdaterer rolle/periode_raw).
--      periode_raw røres ikke.
-- Fail-closed: hver række er låst på indhold (relation-id, valgt påstands-id, rolle, periode_raw, ingen kvalifikator på
-- den valgte påstand, præcis én citation, period_type tom). Afviger én, rulles alt tilbage (EMBEDE530_DRIFT).
--
-- Skrivevej: alle rækker i ÉT ændringssæt (begin_change_set 'embede_naevnt_som_530'), fortrydes samlet med
-- red_fortryd_change_set(<id>). Kræver current_rolle() = 'redaktion' (aktøren som psql-variabel, aldrig i filen).
--
-- Kørsel via psql (projektejerens shell):
--   psql "$DSN" -v redaktoer_uid=<uuid> -f docs/runbooks/2026-12-02-embede-naevnt-som-530.sql            -- prøve: ROLLBACK
--   psql "$DSN" -v redaktoer_uid=<uuid> -v skriv=1 -f docs/runbooks/2026-12-02-embede-naevnt-som-530.sql -- skriv: COMMIT
-- Output: ÉN jsonb (embede530_rapport) med antal, relation-id'er og ændringssættets id.
-- Idempotent: efter skrivning har målrækkerne period_type 'floruit' og en anden valgt påstand, så en gentagelse
-- afvises af drift-vagten (intet skrives to gange).
\set ON_ERROR_STOP on
\if :{?skriv}
\else
  \set skriv false
\endif
\if :{?redaktoer_uid}
\else
  \echo 'EMBEDE530_FEJL: angiv -v redaktoer_uid=<uuid>'
  SELECT 1/0 AS mangler_redaktoer_uid;
\endif

-- ===== BEGIN-MARKØR (ren SQL herfra) =====
BEGIN;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '60s';
SELECT set_config('request.jwt.claim.sub', :'redaktoer_uid', true) IS NOT NULL AS aktoer_sat;  -- AKTØRLINJE

DO $aktoer$ BEGIN
  IF current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'EMBEDE530_FEJL: aktøren har ikke rollen redaktion (rolle: %)', current_rolle();
  END IF;
END $aktoer$;

CREATE TEMP TABLE embede530_maal (
  relation_id bigint PRIMARY KEY,
  valgt_assertion_id bigint NOT NULL,
  rolle text NOT NULL,
  periode_raw text NOT NULL
) ON COMMIT DROP;
-- MAAL-START (genereret fra svarfilen; rediger ikke i hånden)
-- data_sha256: (ikke genereret endnu)  svar_sha256: (ikke genereret endnu)
-- MAAL-SLUT

DO $skriv$
DECLARE
  m record; v_r relation; v_a assertion; v_c citation; v_valgt bigint; v_n int; v_ny bigint; v_antal int;
BEGIN
  SELECT count(*) INTO v_antal FROM embede530_maal;
  IF v_antal = 0 THEN RAISE EXCEPTION 'EMBEDE530_FEJL: målblokken er tom'; END IF;
  PERFORM begin_change_set('embede_naevnt_som_530',
    format('Embeder kun belagt på datoen markeret »nævnt som« (%s embeder, #530)', v_antal), NULL, NULL);
  FOR m IN SELECT * FROM embede530_maal ORDER BY relation_id LOOP
    SELECT * INTO v_r FROM relation WHERE id = m.relation_id FOR UPDATE;
    SELECT k.valgt_assertion_id INTO v_valgt FROM conclusion k
     WHERE k.target_type = 'relation' AND k.target_id = m.relation_id AND k.status = 'afklaret' FOR UPDATE;
    SELECT * INTO v_a FROM assertion WHERE id = v_valgt;
    SELECT count(*) INTO v_n FROM citation WHERE assertion_id = v_valgt;
    IF v_r.id IS NULL OR v_r.subjekt_type <> 'person' OR v_r.objekt_type <> 'organisation'
       OR v_r.rolle IS DISTINCT FROM m.rolle OR v_r.periode_raw IS DISTINCT FROM m.periode_raw
       OR v_r.period_type IS NOT NULL
       OR v_valgt IS DISTINCT FROM m.valgt_assertion_id
       OR v_a.target_type <> 'relation' OR v_a.target_id <> m.relation_id OR v_a.date_qualifier IS NOT NULL
       OR v_n <> 1 THEN
      RAISE EXCEPTION 'EMBEDE530_DRIFT: relation % afviger fra afgørelsesarket (rolle %, periode %, period_type %, valgt %, citationer %)',
        m.relation_id, v_r.rolle, v_r.periode_raw, v_r.period_type, v_valgt, v_n;
    END IF;
    SELECT * INTO v_c FROM citation WHERE assertion_id = v_valgt;
    INSERT INTO assertion(target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, date_qualifier,
                          calendar, date_certainty, uforanderlig)
      VALUES ('relation', m.relation_id, v_a.vaerdi_tekst, v_a.date_raw, v_a.date_min, v_a.date_max, 'floruit',
              coalesce(v_a.calendar, 'gregoriansk'), v_a.date_certainty, false)
      RETURNING id INTO v_ny;
    INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
      VALUES (v_ny, v_c.source_id, v_c.side, v_c.citat_tekst, v_c.kvalitet);
    UPDATE conclusion SET valgt_assertion_id = v_ny, status = 'afklaret',
           blaastemplet_af = 'Redaktør (#530 nævnt som)', blaastemplet_naar = current_date
     WHERE target_type = 'relation' AND target_id = m.relation_id;
    UPDATE relation SET period_type = 'floruit' WHERE id = m.relation_id;
  END LOOP;
END $skriv$;

-- Kontrol: hver målrække har nu period_type floruit og en valgt påstand med floruit og én citation; intet andet
-- embede har fået floruit.
DO $kontrol$ DECLARE v_fejl int; v_andre int; BEGIN
  SELECT count(*) INTO v_fejl FROM embede530_maal m
    JOIN relation r ON r.id = m.relation_id
    JOIN conclusion k ON k.target_type = 'relation' AND k.target_id = m.relation_id
    JOIN assertion a ON a.id = k.valgt_assertion_id
   WHERE r.period_type IS DISTINCT FROM 'floruit' OR a.date_qualifier IS DISTINCT FROM 'floruit'
      OR a.id = m.valgt_assertion_id OR (SELECT count(*) FROM citation c WHERE c.assertion_id = a.id) <> 1
      OR r.periode_raw IS DISTINCT FROM m.periode_raw;
  SELECT count(*) INTO v_andre FROM relation r
   WHERE r.period_type = 'floruit' AND r.objekt_type = 'organisation'
     AND r.id NOT IN (SELECT relation_id FROM embede530_maal);
  IF v_fejl <> 0 OR v_andre <> 0 THEN
    RAISE EXCEPTION 'EMBEDE530_FEJL: % målrækker ikke som forventet, % andre embeder med floruit', v_fejl, v_andre;
  END IF;
END $kontrol$;

SELECT jsonb_pretty(jsonb_build_object(
  'markeret_naevnt_som', count(*),
  'relation_ids', coalesce(jsonb_agg(relation_id ORDER BY relation_id), '[]'),
  'change_set_id', nullif(current_setting('app.change_set_id', true), '')
)) AS embede530_rapport FROM embede530_maal;
-- ===== SLUT-MARKØR (ren SQL) =====

\if :skriv
COMMIT;
\echo 'EMBEDE530: COMMIT'
\else
ROLLBACK;
\echo 'EMBEDE530: ROLLBACK (prøve — kør med -v skriv=1 for at skrive)'
\endif
