-- KUN LÆSNING (#883). De person-id'er, en gæst og et medlem kan se, gennem læsereglerne selv. Medlemmet er en bruger uden profilrække; current_rolle() giver 'medlem'.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT set_config('request.jwt.claim.sub','',true) \g /dev/null
SET LOCAL ROLE anon;
SELECT coalesce(jsonb_agg(id ORDER BY id),'[]')::text AS gaest FROM public.person \gset
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000000',true) \g /dev/null
SET LOCAL ROLE authenticated;
SELECT public.current_rolle()::text AS rolle,coalesce(jsonb_agg(id ORDER BY id),'[]')::text AS medlem FROM public.person \gset
RESET ROLE;
SELECT jsonb_build_object('rolle',:'rolle','gaest',:'gaest'::jsonb,'medlem',:'medlem'::jsonb)::text;
ROLLBACK;
