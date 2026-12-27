-- Måler kontrolsummen på databasen, som den er: et mål med op til 400 personer, 100 godser og 100 organisationer. Køres af koer-blok.zsh i en READ ONLY-
-- transaktion. Udskriver kun antal og tid. Kravet er under 2 s; redaktionens grænse er 8 s.
\set ON_ERROR_STOP on
SELECT jsonb_build_object(
    'personer', (SELECT coalesce(jsonb_agg(x.id ORDER BY x.id), '[]') FROM (SELECT id FROM public.person ORDER BY id LIMIT 400) x),
    'familier', '[]'::jsonb,
    'godser', (SELECT coalesce(jsonb_agg(x.id ORDER BY x.id), '[]') FROM (SELECT id FROM public.estate ORDER BY id LIMIT 100) x),
    'organisationer', (SELECT coalesce(jsonb_agg(x.id ORDER BY x.id), '[]') FROM (SELECT id FROM public.organisation ORDER BY id LIMIT 100) x),
    'steder', '[]'::jsonb, 'fortolkninger', '["00000000-0000-4000-8000-000000000000"]'::jsonb) AS maal \gset
SELECT 'ANTAL personer_i_maalet ' || jsonb_array_length(:'maal'::jsonb->'personer');
SELECT clock_timestamp() AS start \gset
SELECT private.tillaeg_tilstand(:'maal'::jsonb, NULL) ? 'samlet' AS svar \gset
SELECT 'MAAL tilstand ' || round(1000 * extract(epoch FROM clock_timestamp() - :'start'::timestamptz), 1) || ' ms';
SELECT 'OK maal: kontrolsummen svarede' WHERE :'svar'::boolean;
