-- tests/sql/import-kontrol/indholdshash.sql — id-fri indholdshash af en imports skriveliste (7b L0 Task 9; spec §6.2).
-- Beviser »samme resultat to gange«: samme import på to forskellige baser giver samme TOTAL, selvom alle id'er er
-- forskellige. KUN på kopier og testbaser. Læser kun; skriver intet uden for midlertidige objekter (rulles tilbage).
-- Brug: psql -X -v import_id=<uuid> [-v vis=1] -d <base> -f .../indholdshash.sql
--
-- Udskrift (tuples, unaligned):
--   én linje pr. (tabel, pk) på importens skriveliste med nettoeffekt NY, ÆNDRET eller SLETTET og en klasse ≠ audit:
--     <tabel>|<klasse>|<nettoeffekt>|<idfri_sha>
--   sorteret bytevis (COLLATE "C") på hele linjen; dubletter (to rækker med samme id-frie indhold) bevares. Derefter
--     TOTAL|<sha256>
--   hvor sha256 tages af linjerne (uden TOTAL) samlet med ét linjeskift (U+000A) imellem og intet efter den sidste,
--   kodet som UTF-8 (»ÆNDRET« er ikke ASCII), hex med små bogstaver. Ingen linjer → sha256 af den tomme streng.
--   Rækkefølgen er: [RAEKKE-linjer], listens linjer, opsummeringen »INDHOLDSHASH: …«, »INDHOLDSHASH_OK: …« og til
--   sidst TOTAL-linjen (briefen: »til sidst TOTAL«). Med -v vis=1 skrives først én linje
--   »RAEKKE|<tabel>|<nettoeffekt>|<id-fri kanonisk json>« pr. linje (til fejlfinding, når TOTAL afviger).
--   <tabel> har skrivelistens form: »person« for public, »private.xxx« for private.
--   Ved et fund (se fejlkoderne nederst) skrives ingen TOTAL, og exit ≠ 0.
--
-- Nettoeffekten er samme regel som sammenlign.sql (nettoeffekt.sql), over hele importen (alle batches, inkl. replays).
-- Nettoeffekt »ingen« (fx kvitteringerne) indgår ikke.
-- Klassen er tabellens klasse fra private.creation_import_tabelklasse() (ikke listerækkens: en fanget UPDATE logges som
-- projektion); en nøgle med en listerække i klassen audit regnes også som audit. Klassen audit indgår IKKE i TOTAL: den
-- bærer nonce, expires_at og database_identity (med basens navn), som altid er forskellige mellem to kørsler.
-- Audit-nøglerne tælles kun (audit= i opsummeringen).
--
-- idfri_sha = import_kontrol.kanonisk_sha(to_jsonb(rækken) minus de fjernede kolonner) for den aktuelle række
-- (NY og ÆNDRET). kanonisk_sha (hjaelpere.sql) sorterer json-nøgler COLLATE "C", så TOTAL er den samme på baser med
-- forskellig kollation (C, glibc, macOS-libc, ICU som prod); skemaets reimport_canonical_json_sha256 sorterer med basens
-- kollation og bruges ikke her (L1a Task 1, testen samme_total_paa_tvaers_af_kollation). Fjernede kolonner, beregnet fra
-- pg_catalog pr. tabel:
--   pk_default   PK-kolonner med default (identity eller fx gen_random_uuid());
--   uuid         alle kolonner af typen uuid (også UNIQUE-referencer med default og referencer uden default);
--   fk           alle kolonner i en fremmednøgle (pg_constraint contype 'f');
--   polymorf     _id-kolonnen i hvert par fra private.creation_import_polymorf();
--   timestamptz  alle kolonner af typen timestamptz, også dem uden default, som sættes i kode;
--   aktoer       kolonner, der hedder principal_id eller actor_id eller ender på _by;
--   cache        projektion art cache fra private.creation_import_projektion() (visning_* m.fl.);
--   undtagelse   den navngivne undtagelsesliste nedenfor (ih_undtagelse), af enhver type, hver med begrundelse.
-- Sessionsindstillingerne låses som i private.creation_import_after_sha (timezone UTC, extra_float_digits 1,
-- IntervalStyle postgres, bytea_output hex), så resultatet ikke afhænger af sessionen.
--
-- SLETTET: rækken findes ikke længere, så idfri_sha = import_kontrol.kanonisk_sha('{"_slettet":true}'); linjen siger
-- altså kun »én række i <tabel> (klasse) er slettet«, ikke hvilken.
-- Findes rækken bag en NY/ÆNDRET-nøgle (uden for audit) ikke, er det en fejl, ikke en lovlig tilstand: rækken er
-- slettet uden om listen (fx af en anden session efter importen), eller listen nævner en række, der aldrig blev skrevet.
-- Det er netop en afvigelse, som sammenlign.sql skal fange; hashen må ikke tavst blive ens, så værktøjet giver
-- INDHOLDSHASH_RAEKKE_MANGLER og ingen TOTAL. Det samme gælder en listerække, hvis tabel ikke kan opløses til en relation
-- i public/private med primærnøgle (INDHOLDSHASH_TABEL_UKENDT, alle klasser).
--
-- Kendte grænser — videregives til L1a:
--   1. Grafstrukturen (planens designvalg 4): hvilket faktum der hænger på hvilken person, sammenlignes ikke af den
--      id-fri hash. FK-, uuid- og polymorfe id-kolonner fjernes, så to imports, der giver samme rækker, men hænger dem
--      på forskellige personer, giver samme TOTAL. L0's bevis dækker kun indhold, ikke tilhørsforhold.
--   2. Id-frit indhold INDE I de undtagne kolonner er usynligt for hashen, fordi hele kolonnen fjernes. Konkret i dag:
--      payloadens name (person_create gemmer det ellers kun i audit-hændelsen reimport_event.payload og i de undtagne
--      sha'er structural_fingerprint og authorized_payload_sha256; visning_* er cache); placement_basis_sha256,
--      placement_review_sha256 og placement_decision_sha256 (kun i source_persona_placement_decision.evidence og audit);
--      profile_sha256 (i extraction_run.manifest og identitetens evidence); og evidensen fra den menneskelige
--      identitetsafgørelse (fx {"basis":"human_sheet","note":…} i source_persona_identity[_event].evidence). To imports,
--      der kun adskiller sig i personernes navne, giver derfor i dag samme TOTAL. Navnet bliver først synligt, når L1a
--      gemmer det som faktum eller påstand (eller undtagelserne erstattes af en uuid-stripper inde i jsonb).
--   3. SLETTET-rækkers indhold og audit-rækkernes indhold indgår ikke.
--   4. Undtagelsen for private.extraction_run.run_key/input_sha256 fjerner hele kolonnen, men kun L0's klasser er
--      id-afledte; write_interpretation_proposal, write_header_evidence og write_relation_persona skriver id-frit indhold
--      dér. L1 skal indsnævre (kun en manifest-sha) eller erstatte undtagelsen, før de klasser føres gennem en import,
--      ellers kan to imports med forskelligt indhold give samme TOTAL (se undtagelseslisten og README.md).
-- Fejlkoder (exit ≠ 0 via SELECT 1/0): INDHOLDSHASH_VARIABEL_MANGLER, INDHOLDSHASH_IMPORT_UKENDT og, én linje pr. fund
-- »<KODE>: <tabel> <pk> (<detalje>)« efterfulgt af »INDHOLDSHASH_FEJL: <n> fund«: INDHOLDSHASH_TABEL_UKENDT,
-- INDHOLDSHASH_RAEKKE_MANGLER.
\set ON_ERROR_STOP on
\set QUIET on
\if :{?import_id}
\else
  \echo 'INDHOLDSHASH_VARIABEL_MANGLER: angiv -v import_id=<uuid>'
  SELECT 1/0 AS import_id_mangler;
\endif
\if :{?vis}
\else
  \set vis 0
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL client_min_messages = warning;
SET LOCAL timezone = 'UTC';
SET LOCAL extra_float_digits = 1;
SET LOCAL IntervalStyle = 'postgres';
SET LOCAL bytea_output = 'hex';

SELECT :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       AND EXISTS (SELECT 1 FROM private.creation_import i
                    WHERE :'import_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                      AND i.id::text=:'import_id') AS import_kendt \gset
\if :import_kendt
\else
  \echo 'INDHOLDSHASH_IMPORT_UKENDT:' :import_id
  SELECT 1/0 AS import_ukendt;
\endif

-- import_kontrol.kanonisk_tekst/kanonisk_sha (idempotent; rulles tilbage med resten).
\ir hjaelpere.sql

-- Hele importen: vinduet (-1, max(id)].
SELECT -1 AS g_foer, coalesce(max(id),-1) AS g_efter FROM private.creation_import_write \gset
\ir nettoeffekt.sql

-- Undtagelseslisten: kolonner, der indlejrer eller er afledt af id'er (jsonb med id'er, skalære hashes over id-holdig
-- tilstand), af enhver type. Hver række SKAL have en begrundelse, der peger på den kode, der beregner værdien
-- (fil:funktion). En række uden begrundelse er et reviewfund. Listen startede tom; hver række nedenfor er tilføjet,
-- fordi TOTAL afveg mellem to friske baser med samme import (testen samme_resultat_to_baser), og kun pga. id'er.
CREATE TEMP TABLE ih_undtagelse(tabel text, kolonne text, begrundelse text NOT NULL CHECK (btrim(begrundelse)<>''),
                                PRIMARY KEY (tabel, kolonne)) ON COMMIT DROP;
INSERT INTO ih_undtagelse(tabel, kolonne, begrundelse) VALUES
  ('private.extraction_run', 'manifest',
   'jsonb med batchens uuid: jsonb_build_object(''batch_id'',p_batch_id,''profile_sha256'',…) i '
   'schema.sql:private.ensure_reimport_source_evidence'),
  -- Task 12 (Ruling 28): fundet af test-import-ende-til-ende.sh's samme_total_to_baser (eneste afvigende linje).
  -- Undtagelsen fjerner HELE kolonnen for alle rækker, men kun L0's to klasser er id-afledte i dag. Otte funktioner i
  -- schema.sql skriver private.extraction_run (fix-runde 1, I1; bekræftet med grep »INSERT INTO private.extraction_run«):
  --   id-afledt (L0, prøvet i e2e'en): private.ensure_reimport_source_evidence (source_evidence + person_create):
  --     run_key = run_key_prefix||manifest_sha256, input_sha256 = manifest_sha256;
  --   samme form (prefix||manifest_sha256 / manifest_sha256), id-afledt kun hvis klassens manifest bærer id'er; ikke i
  --     L0's importvej i dag: private.migrate_legacy_narrative_record, private.clause_write_prepare,
  --     private.write_publication_persona, private.write_record_persona;
  --   id-FRIT indhold, som undtagelsen ville skjule, hvis klassen kom gennem en import:
  --     private.write_interpretation_proposal (run_key 'interpretation-proposal:'||runner_manifest_sha256, input_sha256 =
  --     payloadens runner_manifest_sha256), private.write_header_evidence (run_key og input_sha256 fra kalderens p_run) og
  --     private.write_relation_persona (run_key med payloadens profilnavn: 'relation-persona:'||profile||':'||manifest-sha;
  --     input_sha256 = manifest-sha).
  -- L1 skal indsnævre eller erstatte undtagelsen, før de klasser føres gennem en import (README, »Kendte grænser« 4).
  ('private.extraction_run', 'run_key',
   'id-afledt i L0: run_key_prefix||manifest_sha256 i schema.sql:private.ensure_reimport_source_evidence. Manifestets '
   'sha dækker person_create-payloadens source_record_placement_id (databasens uuid) og import.id '
   '(build_import_manifest.py, docstring: »Manifestets sha er ikke ens mellem kopi og prod«). Andre skrivere af kolonnen: '
   'migrate_legacy_narrative_record, clause_write_prepare, write_publication_persona, write_record_persona (samme '
   'prefix||manifest-sha-form) og write_interpretation_proposal, write_header_evidence, write_relation_persona (id-frit '
   'indhold: runner_manifest_sha256, kalderens run_key, profilnavn), som undtagelsen ville skjule; se kommentaren ovenfor'),
  ('private.extraction_run', 'input_sha256',
   'id-afledt i L0: batchens manifest_sha256 i schema.sql:private.ensure_reimport_source_evidence (samme INSERT som run_key; '
   'placeringens uuid og import.id i manifestet, build_import_manifest.py''s docstring). Andre skrivere: samme fire med '
   'manifest-sha og write_relation_persona (manifest-sha); write_interpretation_proposal (payloadens '
   'runner_manifest_sha256) og write_header_evidence (kalderens p_run->>input_sha256) er id-frit indhold, som '
   'undtagelsen ville skjule; se kommentaren ovenfor'),
  ('private.source_record_occurrence', 'structural_fingerprint',
   'sha256 af elementets payload::text i schema.sql:private.ensure_reimport_source_evidence, kaldt fra både '
   'public.red_apply_reimport_person_create og public.red_apply_reimport_source_evidence. Kolonnen fjernes for alle '
   'rækker. person_create-payloaden rummer source_record_placement_id (uuid på en række i basen) og source_persona_id, '
   'så sha''en er id-afledt. source_evidence-payloaden (disposition, source_record_key, source_span, page_evidence, '
   'verbatim_text, rendition_content_sha256) har ingen uuid, men fjernelsen er tabsfri i dag: felterne står i hashede '
   'kolonner (occurrence: char_from/to, page_from/to, verbatim_text, occurrence_key; source_record.record_key; '
   'source_rendition.content_sha256; source_observation, også category → observation_kind), og disposition er tvunget '
   'til retain_source_only (red_apply_reimport_source_evidence). Payloaden har ingen nøgle-whitelist: en nøgle ud over '
   'disse ville kun stå i audit og i denne sha og er usynlig for hashen'),
  ('private.source_record_anchor_event', 'evidence',
   'jsonb med batchens uuid: jsonb_build_object(''batch_id'',p_batch_id,''element_id'',…) i '
   'schema.sql:private.ensure_reimport_source_evidence'),
  ('private.source_persona_placement_decision', 'evidence',
   'jsonb med batchens uuid og authorized_payload_sha256 (reimport_canonical_json_sha256 af payloaden med uuid''er): '
   'propose_source_persona_placement- og red_decide_source_persona_placement-kaldene i '
   'schema.sql:public.red_apply_reimport_person_create'),
  ('private.source_persona_identity', 'evidence',
   'jsonb med batchens og persona-placementens uuid (batch_id, placement_id): decide_source_persona_identity-kaldet i '
   'schema.sql:public.red_apply_reimport_person_create; samme kolonne som identitetsevents'''),
  ('private.source_persona_identity_event', 'evidence',
   'jsonb med batch_id og placement_id (uuid''er): decide_source_persona_identity-kaldet i '
   'schema.sql:public.red_apply_reimport_person_create, skrevet af schema.sql:private.decide_source_persona_identity'),
  ('private.narrative_publication_event', 'before_state',
   'jsonb fra schema.sql:private.narrative_publication_state (person_id, narrative_id, binding_id, source_record_id, '
   'placement- og anker-uuid''er), skrevet af schema.sql:private.mutate_person_narrative_record'),
  ('private.narrative_publication_event', 'after_state',
   'som before_state: schema.sql:private.narrative_publication_state via private.mutate_person_narrative_record'),
  ('private.narrative_publication_event', 'before_state_sha256',
   'sha256 af den id-holdige publiceringstilstand (narrative_publication_state::text): publication_state_sha256 fra '
   'schema.sql:private.narrative_record_state, skrevet af schema.sql:private.mutate_person_narrative_record'),
  ('private.narrative_publication_event', 'after_state_sha256',
   'sha256 af after_state::text (id-holdig) i schema.sql:private.mutate_person_narrative_record (v_after_hash)');

-- Relationerne (relkind r/p) i public/private med skrivelistens tabelnavneform.
CREATE TEMP TABLE ih_rel ON COMMIT DROP AS
SELECT CASE WHEN n.nspname='public' THEN c.relname::text ELSE n.nspname||'.'||c.relname END AS tabel, c.oid AS relid
  FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname IN ('public','private') AND c.relkind IN ('r','p');

-- De fjernede kolonner pr. tabel og reglen (en kolonne kan rammes af flere regler).
CREATE TEMP TABLE ih_fjern ON COMMIT DROP AS
SELECT r.tabel, a.attname::text AS kolonne, v.regel
  FROM ih_rel r
  JOIN pg_catalog.pg_attribute a ON a.attrelid=r.relid AND a.attnum>0 AND NOT a.attisdropped
 CROSS JOIN LATERAL (VALUES
   ('pk_default', (a.attidentity<>'' OR a.atthasdef)
                  AND EXISTS (SELECT 1 FROM pg_catalog.pg_index i WHERE i.indrelid=r.relid AND i.indisprimary
                                                                    AND a.attnum=ANY(i.indkey))),
   ('uuid', a.atttypid='pg_catalog.uuid'::regtype),
   ('fk', EXISTS (SELECT 1 FROM pg_catalog.pg_constraint k WHERE k.conrelid=r.relid AND k.contype='f'
                                                             AND a.attnum=ANY(k.conkey))),
   ('timestamptz', a.atttypid='pg_catalog.timestamptz'::regtype),
   ('aktoer', a.attname IN ('principal_id','actor_id') OR a.attname LIKE '%\_by')
 ) v(regel, gaelder)
 WHERE v.gaelder
UNION ALL
SELECT p.tabel, p.id_kolonne, 'polymorf' FROM private.creation_import_polymorf() p
UNION ALL
SELECT p.tabel, p.kolonne, 'cache' FROM private.creation_import_projektion() p WHERE p.art='cache'
UNION ALL
SELECT u.tabel, u.kolonne, 'undtagelse' FROM ih_undtagelse u;

-- Den aktuelle række med nøglen p_pk som jsonb (som creation_import_after_sha finder den); NULL, hvis den ikke findes.
-- Kaldes kun for en relation med primærnøgle (ih_noegle.tabel_ok); ellers rejser den.
CREATE FUNCTION pg_temp.ih_raekke(p_tabel text, p_pk jsonb) RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE v_rel regclass:=to_regclass(CASE WHEN p_tabel LIKE 'private.%' THEN p_tabel ELSE 'public.'||p_tabel END);
  v_where text; v_j jsonb;
BEGIN
  SELECT string_agg(format('t.%I=($1->>%L)::%s',a.attname,a.attname,format_type(a.atttypid,a.atttypmod)),' AND ')
    INTO v_where
    FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=ANY(i.indkey)
   WHERE i.indrelid=v_rel AND i.indisprimary;
  IF v_rel IS NULL OR v_where IS NULL THEN RAISE EXCEPTION 'INDHOLDSHASH_TABEL_UKENDT' USING DETAIL=p_tabel; END IF;
  EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE %s',v_rel,v_where) INTO v_j USING p_pk;
  RETURN v_j;
END $$;

-- Nøglerne med klasse, tabelstatus og aktuel række (kun NY/ÆNDRET i en opløselig tabel).
CREATE TEMP TABLE ih_noegle ON COMMIT DROP AS
SELECT x.*,
       CASE WHEN x.tabel_ok AND x.netto IN ('NY','ÆNDRET') THEN pg_temp.ih_raekke(x.tabel,x.pk) END AS raekke
  FROM (SELECT l.tabel, l.pk, l.netto,
               CASE WHEN l.audit THEN 'audit' ELSE coalesce(k.klasse,'ukendt') END AS klasse,
               CASE WHEN r.relid IS NULL THEN 'relationen findes ikke i public/private'
                    WHEN NOT EXISTS (SELECT 1 FROM pg_catalog.pg_index i WHERE i.indrelid=r.relid AND i.indisprimary)
                      THEN 'relationen har ingen primærnøgle' END AS tabel_fejl,
               r.relid IS NOT NULL
                 AND EXISTS (SELECT 1 FROM pg_catalog.pg_index i WHERE i.indrelid=r.relid AND i.indisprimary) AS tabel_ok
          FROM ik_liste l
          LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=l.tabel
          LEFT JOIN ih_rel r ON r.tabel=l.tabel
         WHERE l.netto<>'ingen') x;

-- Fund: en listerække, hvis tabel ikke kan opløses (alle klasser), og en NY/ÆNDRET-nøgle uden for audit, hvis række
-- ikke findes. Begge giver exit ≠ 0 og ingen TOTAL.
CREATE TEMP TABLE ih_fund ON COMMIT DROP AS
SELECT 'INDHOLDSHASH_TABEL_UKENDT'::text AS kode, n.tabel, n.pk, n.tabel_fejl AS detalje
  FROM ih_noegle n WHERE NOT n.tabel_ok
UNION ALL
SELECT 'INDHOLDSHASH_RAEKKE_MANGLER', n.tabel, n.pk,
       format('nettoeffekt %s, men rækken findes ikke (slettet uden om listen?)', n.netto)
  FROM ih_noegle n WHERE n.tabel_ok AND n.klasse<>'audit' AND n.netto IN ('NY','ÆNDRET') AND n.raekke IS NULL;

CREATE TEMP TABLE ih_linje ON COMMIT DROP AS
SELECT n.tabel, n.klasse, n.netto, j.idfri, import_kontrol.kanonisk_sha(j.idfri) AS idfri_sha
  FROM ih_noegle n
 CROSS JOIN LATERAL (SELECT CASE WHEN n.netto='SLETTET' THEN '{"_slettet":true}'::jsonb
                                 ELSE n.raekke - coalesce((SELECT array_agg(DISTINCT f.kolonne) FROM ih_fjern f
                                                            WHERE f.tabel=n.tabel),'{}'::text[]) END AS idfri) j
 WHERE n.klasse<>'audit' AND n.tabel_ok AND (n.netto='SLETTET' OR n.raekke IS NOT NULL);
ALTER TABLE ih_linje ADD COLUMN linje text;
UPDATE ih_linje SET linje=tabel||'|'||klasse||'|'||netto||'|'||idfri_sha;

SELECT (SELECT count(*) FROM ih_linje) AS n_linjer,
       (SELECT count(*) FROM ih_linje WHERE netto='NY') AS n_ny,
       (SELECT count(*) FROM ih_linje WHERE netto='ÆNDRET') AS n_aendret,
       (SELECT count(*) FROM ih_linje WHERE netto='SLETTET') AS n_slettet,
       (SELECT count(*) FROM ih_fund WHERE kode='INDHOLDSHASH_RAEKKE_MANGLER') AS n_mangler,
       (SELECT count(*) FROM ih_fund WHERE kode='INDHOLDSHASH_TABEL_UKENDT') AS n_tabel_ukendt,
       (SELECT count(*) FROM ih_noegle WHERE klasse='audit') AS n_audit,
       (SELECT count(*) FROM ik_liste WHERE netto='ingen') AS n_ingen,
       (SELECT count(*) FROM ih_undtagelse) AS n_undtagelse,
       (SELECT count(*) FROM ih_fund) AS n_fund,
       (SELECT count(*)>0 FROM ih_fund) AS har_fund,
       (SELECT coalesce(string_agg(f.kode||': '||f.tabel||' '||f.pk::text||' ('||f.detalje||')',E'\n'
                                   ORDER BY f.kode, f.tabel, f.pk::text),'') FROM ih_fund f) AS fund_tekst,
       (SELECT encode(sha256(convert_to(coalesce(string_agg(linje,E'\n' ORDER BY linje COLLATE "C"),''),'UTF8')),'hex')
          FROM ih_linje) AS total \gset

\pset tuples_only on
\pset format unaligned
\if :vis
SELECT 'RAEKKE|'||tabel||'|'||netto||'|'||import_kontrol.kanonisk_tekst(idfri) FROM ih_linje
 ORDER BY linje COLLATE "C", import_kontrol.kanonisk_tekst(idfri) COLLATE "C";
\endif
SELECT linje FROM ih_linje ORDER BY linje COLLATE "C";
\pset tuples_only off
\pset format aligned
\echo 'INDHOLDSHASH: linjer=':n_linjer '(NY=':n_ny 'ÆNDRET=':n_aendret 'SLETTET=':n_slettet') mangler=':n_mangler 'tabel_ukendt=':n_tabel_ukendt 'audit=':n_audit 'ingen=':n_ingen 'undtagelser=':n_undtagelse 'fund=':n_fund
\if :har_fund
  \echo :fund_tekst
  \echo 'INDHOLDSHASH_FEJL: ':n_fund 'fund (ingen TOTAL)'
  SELECT 1/0 AS indholdshash_fejlede;
\endif
ROLLBACK;
\echo 'INDHOLDSHASH_OK: import=':import_id
\echo 'TOTAL|':total
