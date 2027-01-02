-- Hvilke viste slægtsnavne har kønnene ændret?  Køres sidst i transaktionen.  Kun slægtsnavne og antal.
SELECT coalesce(n.visning_efternavn, '(intet)') AS "slægtsnavn før", coalesce(p.visning_efternavn, '(intet)') AS "efter", count(*) AS personer,
       (array_agg(p.id ORDER BY p.id))[1:5] AS "de første person-id"
  FROM koen_navne n JOIN public.person p USING (id)
 WHERE (n.visning_efternavn, n.visning_fuldt_navn) IS DISTINCT FROM (p.visning_efternavn, p.visning_fuldt_navn) GROUP BY 1, 2 ORDER BY 3 DESC;
SELECT count(*) FILTER (WHERE koen IS NULL) AS "uden køn nu", count(*) FILTER (WHERE koen IS NULL AND levende IS DISTINCT FROM false) AS "heraf måske nulevende" FROM public.person;
