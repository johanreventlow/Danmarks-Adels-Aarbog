-- Vielsesreglen: al tekst, gæster får at se ved de vielser og skilsmisser, der bliver synlige, og navnene på de skjulte børn. Køres af
-- koer-blok.zsh --fritekst, før blokken lægges på, og igen efter en import, der føjer skjulte børn til familier. Læser kun. Udskriften rummer nulevende: den skrives til en fil, som projektejeren selv læser.
\set ON_ERROR_STOP on
SELECT f.faktatype AS art, f.id AS faktum, f.subjekt_id AS familie,
       (SELECT string_agg(coalesce(p.visning_navn, '?'), ' / ' ORDER BY p.id) FROM public.family_member m JOIN public.person p ON p.id = m.person_id
         WHERE m.family_id = f.subjekt_id AND m.rolle <> 'partner' AND NOT public.person_offentlig(p.id)) AS skjulte_boern,
       (SELECT string_agg(concat_ws(' ¦ ', a.date_raw, a.vaerdi_tekst, a.objekt_type || ' ' || a.objekt_id), ' || ' ORDER BY a.id) FROM public.assertion a
         WHERE a.target_type = 'fact' AND a.target_id = f.id) AS dato_og_tekst,
       (SELECT s.navn FROM public.place s WHERE s.id = f.sted_id) AS sted,
       (SELECT string_agg(concat_ws(' ¦ ', n.navneform, n.detalje), ' || ') FROM public.fact_stedform x JOIN public.place_navneform n ON n.id = x.navneform_id
         WHERE x.fact_id = f.id) AS sted_i_bogen
  FROM public.fact f
 WHERE f.subjekt_type = 'family' AND f.faktatype IN ('vielse', 'skilsmisse') AND NOT public.family_offentlig(f.subjekt_id)
   AND NOT EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'tilbagetrukket')
   AND (SELECT count(*) >= 2 AND bool_and(public.person_offentlig(m.person_id)) FROM public.family_member m
         WHERE m.family_id = f.subjekt_id AND m.rolle = 'partner')
 ORDER BY f.id;
