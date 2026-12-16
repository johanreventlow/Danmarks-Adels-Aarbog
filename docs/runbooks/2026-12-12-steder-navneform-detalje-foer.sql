-- Før-målinger for steder-navneform-detalje. Kør med psql -X -v ON_ERROR_STOP=1 før DDL.
-- Hver snapshotside skal have 0 tomme detaljer og 0 umarkerede detaljer uden for ordlyden.
-- Kendt rest: change_event(tabel,row_pk) har intet indeks. Fortryd søger efter nyere hændelser
-- i den sjældne gren, hvor rækken er markeret og før-snapshottets markør er false.

SELECT op, count(*) AS antal
  FROM public.change_event
 WHERE tabel = 'place_navneform'
 GROUP BY op ORDER BY op;

-- Fingeraftryk af detaljerne til efterkontrollen: samme tal før og efter DDL.
SELECT count(*) AS navneformer_med_detalje,
       md5(coalesce(string_agg(id::text || ':' || detalje, E'\n' ORDER BY id), '')) AS detalje_md5
  FROM public.place_navneform
 WHERE detalje IS NOT NULL;

DO $nulvagt_snapshot$
DECLARE
  v_foer bigint;
  v_efter bigint;
BEGIN
  SELECT count(*) FILTER (WHERE s.side = 'foer'), count(*) FILTER (WHERE s.side = 'efter')
    INTO v_foer, v_efter
    FROM public.change_event e
   CROSS JOIN LATERAL (VALUES ('foer', e.foer), ('efter', e.efter)) AS s(side, snapshot)
   WHERE e.tabel = 'place_navneform'
     AND s.snapshot->>'detalje' IS NOT NULL
     AND (private.stedform_norm(s.snapshot->>'detalje') = ''
          OR (s.snapshot->'detalje_redaktion' IS DISTINCT FROM 'true'::jsonb
              AND coalesce(position(private.stedform_norm(s.snapshot->>'detalje')
                                   IN private.stedform_norm(s.snapshot->>'navneform')), 0) = 0));
  IF v_foer <> 0 OR v_efter <> 0 THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_DETALJE_FOER_SNAPSHOT: foer_ugyldige_detaljer=%, efter_ugyldige_detaljer=%', v_foer, v_efter
      USING ERRCODE = '55000';
  END IF;
  RAISE NOTICE 'foer_ugyldige_detaljer=%, efter_ugyldige_detaljer=%', v_foer, v_efter;
END
$nulvagt_snapshot$;

-- Samme grundlag som private.kortred_7b_aaben. Antallet er en selvstændig oplysning.
SELECT count(DISTINCT n.id) AS navneformer_med_aabent_7b_vindue
  FROM private.creation_import_write w
  JOIN private.creation_import i ON i.id = w.import_id
  JOIN public.place_navneform n ON w.pk = jsonb_build_object('id', n.id)
 WHERE w.tabel = 'place_navneform'
   AND i.status <> 'fortrudt'
   AND i.vindue_lukket_at IS NULL;

DO $maal_markoer$
DECLARE v_antal bigint;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_attribute a
              WHERE a.attrelid = 'public.place_navneform'::regclass
                AND a.attname = 'detalje_redaktion' AND NOT a.attisdropped) THEN
    SELECT count(*) INTO v_antal FROM public.place_navneform WHERE detalje_redaktion;
    RAISE NOTICE 'Markerede navneformer: %', v_antal;
  END IF;
END
$maal_markoer$;

-- Finalize gemmer hash på den sidste logrække pr. batch og nøgle. Kolonnen ændrer
-- hashen for eksisterende rækker, også med false og også ved et lukket vindue.
DO $nulvagt_7b$
DECLARE v_antal bigint;
BEGIN
  SELECT count(*) INTO v_antal
    FROM (SELECT DISTINCT ON (w.batch_id, w.pk) w.pk, w.after_sha256
            FROM private.creation_import_write w
           WHERE w.tabel = 'place_navneform'
           ORDER BY w.batch_id, w.pk, w.seq DESC) AS seneste
    JOIN public.place_navneform n ON seneste.pk = jsonb_build_object('id', n.id)
   WHERE seneste.after_sha256 IS NOT NULL;
  RAISE NOTICE '7b-efterhash på eksisterende navneformer: %', v_antal;
  IF v_antal <> 0 THEN
    RAISE EXCEPTION 'STEDER_NAVNEFORM_DETALJE_7B_HASH: % gemte efterhashes for eksisterende navneformer', v_antal
      USING ERRCODE = '55000';
  END IF;
END
$nulvagt_7b$;
