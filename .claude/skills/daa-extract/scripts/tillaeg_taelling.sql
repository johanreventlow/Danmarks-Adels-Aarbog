-- KUN LÆSNING (#883 opgave 11a). Tæller, hvad en gæst og et medlem kan se, før et tillæg skrives, og før det gemmes. apply_reimport.R --tillaeg deler
-- filen ved linjerne »-- del:« og sætter arket mål (:'maal') og svaret på første del (:'grundlag') ind som tekstværdier. Svarene er kun tal og id'er.
-- Nulevende er enhver, der ikke er registreret som død (levende er ikke false). Hvem det er, regnes med programmets egen rolle, for gæsten kan netop
-- ikke se dem: kan gæsten alligevel se en række om dem, tæller den som nulevende. Kan rækkens mål ikke ses, tæller den også som nulevende.
-- En familie regnes to gange: `familier` har mindst ét nulevende medlem, `par` har en nulevende partner (eller et nulevende medlem, når den ingen partnere
-- har). Vielser og skilsmisser må ses, når parret er dødt, selv om et barn lever; rækker om hele familien må ikke.
-- `synlige` er de personer, læseren kan se. Antallet alene er ikke nok: bliver én synlig, mens en anden skjules, er det uændret (#909).

-- del: grundlag
WITH maal AS (SELECT :'maal'::jsonb AS m),
-- `uden_personer` og `uden_familier` er kun sat ved fortrydelse af et tillæg med nye: det, importen har oprettet, regnes ikke med, for det fandtes ikke, da
-- der blev talt før udgivelsen. En ny familie med en kendt, der lever, tælles derfor begge gange blandt »andre«.
levende AS MATERIALIZED (SELECT id FROM public.person WHERE levende IS DISTINCT FROM false
  AND NOT coalesce((SELECT m->'uden_personer' FROM maal),'[]') @> to_jsonb(id)),
medlem AS MATERIALIZED (SELECT f.family_id,m.rolle='partner' AS partner,l.id IS NOT NULL AS lever FROM (SELECT id AS family_id FROM public.family) f
  JOIN public.family_member m USING (family_id) LEFT JOIN levende l ON l.id=m.person_id
  WHERE NOT coalesce((SELECT m->'uden_familier' FROM maal),'[]') @> to_jsonb(f.family_id)),
familier AS MATERIALIZED (SELECT family_id FROM medlem GROUP BY 1 HAVING bool_or(lever)),
par AS MATERIALIZED (SELECT family_id FROM medlem GROUP BY 1 HAVING coalesce(bool_or(lever) FILTER (WHERE partner),bool_or(lever))),
fakta AS MATERIALIZED (SELECT f.id FROM public.fact f WHERE f.faktatype IN ('skilsmisse','fødenavn','forældre_ukendt')
  AND ((f.subjekt_type='person' AND f.subjekt_id IN (SELECT id FROM levende)) OR (f.subjekt_type='family' AND f.subjekt_id IN (SELECT family_id FROM par))))
SELECT jsonb_build_object(
  'maalpersoner',ARRAY(SELECT e::bigint FROM maal,jsonb_array_elements_text(m->'personer') e
    UNION SELECT fm.person_id FROM maal,jsonb_array_elements_text(m->'familier') e JOIN public.family_member fm ON fm.family_id=e::bigint AND fm.rolle='partner' ORDER BY 1),
  'maalfamilier',(SELECT m->'familier' FROM maal),
  'personer',ARRAY(SELECT id FROM levende),'familier',ARRAY(SELECT family_id FROM familier),'par',ARRAY(SELECT family_id FROM par),'fakta',ARRAY(SELECT id FROM fakta),
  'paastande',ARRAY(SELECT a.id FROM public.assertion a WHERE a.target_type='fact' AND a.target_id IN (SELECT id FROM fakta)),
  'billeder',ARRAY(SELECT DISTINCT media_id FROM (
    SELECT CASE WHEN r.subjekt_type='media' THEN r.subjekt_id ELSE r.objekt_id END AS media_id,CASE WHEN r.subjekt_type='media' THEN r.objekt_type ELSE r.subjekt_type END AS art,
      CASE WHEN r.subjekt_type='media' THEN r.objekt_id ELSE r.subjekt_id END AS id FROM public.relation r WHERE 'media' IN (r.subjekt_type,r.objekt_type)) x
    WHERE (art='person' AND id IN (SELECT id FROM levende)) OR (art='family' AND id IN (SELECT family_id FROM familier)))
)::text AS svar

-- del: taelling
WITH g AS MATERIALIZED (SELECT :'grundlag'::jsonb AS g),
p AS MATERIALIZED (SELECT e::bigint AS id FROM g,jsonb_array_elements_text(g->'personer') e),
f AS MATERIALIZED (SELECT e::bigint AS id FROM g,jsonb_array_elements_text(g->'familier') e),
par AS MATERIALIZED (SELECT e::bigint AS id FROM g,jsonb_array_elements_text(g->'par') e),
lf AS MATERIALIZED (SELECT e::bigint AS id FROM g,jsonb_array_elements_text(g->'fakta') e),
lp AS MATERIALIZED (SELECT e::bigint AS id FROM g,jsonb_array_elements_text(g->'paastande') e),
lb AS MATERIALIZED (SELECT e::bigint AS id FROM g,jsonb_array_elements_text(g->'billeder') e),
mp AS MATERIALIZED (SELECT ARRAY(SELECT e::bigint FROM g,jsonb_array_elements_text(g->'maalpersoner') e) AS ider),
mf AS MATERIALIZED (SELECT ARRAY(SELECT e::bigint FROM g,jsonb_array_elements_text(g->'maalfamilier') e) AS ider),
-- Målene for påstande og konklusioner, som læseren selv ser dem. `par`: rækken handler om parret; `hele`: citationen kræver hele familien.
fakta AS MATERIALIZED (SELECT x.id,
    CASE x.subjekt_type WHEN 'person' THEN x.subjekt_id IN (SELECT id FROM p) WHEN 'family' THEN x.subjekt_id IN (SELECT id FROM par) ELSE false END AS lever,
    CASE x.subjekt_type WHEN 'person' THEN x.subjekt_id IN (SELECT id FROM p) WHEN 'family' THEN x.subjekt_id IN (SELECT id FROM f) ELSE false END AS hele,
    CASE WHEN x.subjekt_type='family' THEN x.subjekt_id END AS fam
  FROM public.fact x),
forhold AS MATERIALIZED (SELECT x.id,(x.subjekt_type='person' AND x.subjekt_id IN (SELECT id FROM p)) OR (x.objekt_type='person' AND x.objekt_id IN (SELECT id FROM p))
    OR (x.subjekt_type='family' AND x.subjekt_id IN (SELECT id FROM f)) OR (x.objekt_type='family' AND x.objekt_id IN (SELECT id FROM f)) AS lever,
    CASE WHEN x.subjekt_type='family' THEN x.subjekt_id WHEN x.objekt_type='family' THEN x.objekt_id END AS fam,
    CASE WHEN x.subjekt_type='media' THEN x.subjekt_id WHEN x.objekt_type='media' THEN x.objekt_id END AS media FROM public.relation x),
paastande AS MATERIALIZED (SELECT a.id,coalesce(CASE a.target_type WHEN 'fact' THEN x.lever ELSE r.lever END,true) AS lever,
    coalesce(CASE a.target_type WHEN 'fact' THEN x.hele ELSE r.lever END,true) AS hele,
    CASE a.target_type WHEN 'fact' THEN x.fam ELSE r.fam END AS fam
  FROM public.assertion a LEFT JOIN fakta x ON a.target_type='fact' AND x.id=a.target_id LEFT JOIN forhold r ON a.target_type='relation' AND r.id=a.target_id),
-- De to samlede læseres svar som enkelte rækker (art, del, element). Kredsene overlapper; samme element tæller én gang.
svar AS MATERIALIZED (
  SELECT 'kreds' AS laeser,x.key AS art,x.value AS v FROM mp,unnest(mp.ider) q(id),LATERAL (SELECT public.public_person_kreds(q.id) AS j) k,
    LATERAL jsonb_each(CASE jsonb_typeof(k.j) WHEN 'object' THEN k.j ELSE '{}' END) x
  UNION ALL SELECT 'slaegt_familier',x.key,x.value FROM (SELECT public.public_slaegt_familier() AS j) k,LATERAL jsonb_each(k.j) x),
dele AS (SELECT DISTINCT laeser,art,del,e FROM (
    SELECT laeser,art,'' AS del,e FROM svar,LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(v)='array' THEN v ELSE '[]' END) e
    UNION ALL SELECT laeser,art,d.key,e FROM svar,LATERAL jsonb_each(CASE WHEN jsonb_typeof(v)='object' THEN v ELSE '{}' END) d,
      LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(d.value)='array' THEN d.value ELSE '[]' END) e) y),
raekker(slags,lever,fam) AS (
  SELECT 'personer',x.id IN (SELECT id FROM p),NULL::bigint FROM public.person x
  UNION ALL SELECT 'fakta',lever,fam FROM fakta
  UNION ALL SELECT 'paastande',lever,fam FROM paastande
  UNION ALL SELECT 'konklusioner',coalesce(CASE c.target_type WHEN 'fact' THEN x.lever ELSE r.lever END,true),CASE c.target_type WHEN 'fact' THEN x.fam ELSE r.fam END
    FROM public.conclusion c LEFT JOIN fakta x ON c.target_type='fact' AND x.id=c.target_id LEFT JOIN forhold r ON c.target_type='relation' AND r.id=c.target_id
  UNION ALL SELECT 'citationer',coalesce(a.hele,true),a.fam FROM public.citation c LEFT JOIN paastande a ON a.id=c.assertion_id
  -- Uden familie: målingen familie for familie tæller kun det, en pakke med nye personer kender.
  UNION ALL SELECT 'forhold',coalesce(lever,false),NULL::bigint FROM forhold
  UNION ALL SELECT 'godser',false,NULL::bigint FROM public.estate
  UNION ALL SELECT 'organisationer',false,NULL::bigint FROM public.organisation
  UNION ALL SELECT 'familier',x.id IN (SELECT id FROM f),x.id FROM public.family x
  UNION ALL SELECT 'medlemsraekker',x.person_id IN (SELECT id FROM p),x.family_id FROM public.family_member x
  UNION ALL SELECT 'billeder',x.id IN (SELECT id FROM lb),(SELECT max(h.fam) FROM forhold h WHERE h.media=x.id) FROM public.media x
  UNION ALL SELECT 'person_fakta',x.person_id IN (SELECT id FROM p),NULL::bigint FROM mp,LATERAL public.public_person_facts(mp.ider) x
  UNION ALL SELECT 'familie_kilder',x.family_id IN (SELECT id FROM f) OR x.counterpart_person_id IN (SELECT id FROM p),x.family_id FROM mf,LATERAL public.public_family_sources(mf.ider) x
  UNION ALL SELECT laeser,coalesce(CASE
      WHEN del='konklusioner' THEN (e->>'target_id')::bigint IN (SELECT id FROM lf)
      WHEN del='paastande' THEN (e->>'id')::bigint IN (SELECT id FROM lp)
      WHEN del='henvisninger' THEN (e->>'assertion_id')::bigint IN (SELECT id FROM lp)
      WHEN del='fakta' THEN (e->>'id')::bigint IN (SELECT id FROM lf)
      WHEN art='personer' THEN (e->>'id')::bigint IN (SELECT id FROM p)
      WHEN art='ugifte_familier' THEN (e#>>'{}')::bigint IN (SELECT id FROM f)
      WHEN jsonb_typeof(e)='object' THEN coalesce((e->>'person_id')::bigint IN (SELECT id FROM p),false) OR coalesce((e->>'alias')::bigint IN (SELECT id FROM p),false)
        OR coalesce((e->>'canonical')::bigint IN (SELECT id FROM p),false) OR coalesce((e->>'subjekt_id')::bigint IN (SELECT id FROM p),false)
        OR coalesce((e->>'objekt_id')::bigint IN (SELECT id FROM p),false) END,false),
    CASE WHEN fx.id IS NOT NULL THEN fx.fam WHEN ax.id IS NOT NULL THEN ax.fam WHEN art='ugifte_familier' THEN (e#>>'{}')::bigint ELSE (e->>'family_id')::bigint END
  FROM (SELECT dele.*,CASE del WHEN 'konklusioner' THEN (e->>'target_id')::bigint WHEN 'fakta' THEN (e->>'id')::bigint END AS faktum,
      CASE del WHEN 'paastande' THEN (e->>'id')::bigint WHEN 'henvisninger' THEN (e->>'assertion_id')::bigint END AS paastand FROM dele) d
    LEFT JOIN fakta fx ON fx.id=d.faktum LEFT JOIN paastande ax ON ax.id=d.paastand),
slags(slags) AS (SELECT unnest(ARRAY['personer','fakta','paastande','konklusioner','citationer','familier','medlemsraekker','billeder','person_fakta',
  'familie_kilder','kreds','slaegt_familier'])
  -- Kun når programmet beder om dem (en pakke med forhold); alle andre svar har de tolv.
  UNION ALL SELECT unnest(ARRAY['forhold','godser','organisationer']) FROM g WHERE g.g ? 'forhold'),
antal AS (SELECT s.slags,count(*) FILTER (WHERE r.lever) AS nulevende,count(*) FILTER (WHERE r.lever IS FALSE) AS andre FROM slags s LEFT JOIN raekker r USING (slags) GROUP BY 1),
-- Kun ved en måling: de samme rækker talt familie for familie, for de familier, `virkningsfamilier` nævner (eller »alle«).
pr_familie AS (SELECT y.fam,y.hvem,jsonb_object_agg(y.slags,y.n) AS antal FROM (
    SELECT r.fam,r.slags,CASE WHEN r.lever THEN 'nulevende' ELSE 'andre' END AS hvem,count(*) AS n FROM raekker r,g
    WHERE r.fam IS NOT NULL AND r.lever IS NOT NULL AND (g.g->'virkningsfamilier'='"alle"' OR g.g->'virkningsfamilier' @> to_jsonb(r.fam)) GROUP BY 1,2,3) y GROUP BY 1,2)
SELECT (jsonb_build_object('rolle',current_user,'nulevende',jsonb_object_agg(slags,nulevende),'andre',jsonb_object_agg(slags,andre),
    'synlige',(SELECT coalesce(jsonb_agg(x.id ORDER BY x.id),'[]') FROM public.person x))
  ||CASE WHEN (SELECT g ? 'virkningsfamilier' FROM g) THEN jsonb_build_object('familie',(SELECT coalesce(jsonb_object_agg(x.fam,x.tal),'{}') FROM (
    SELECT fam,jsonb_object_agg(hvem,antal) AS tal FROM pr_familie GROUP BY 1) x)) ELSE '{}' END)::text AS svar FROM antal
