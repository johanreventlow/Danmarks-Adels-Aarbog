-- Redaktion etape 2c (#552): kildetekster, læserne kommer til at se ved »Redaktionens oplysning«. Køres af hent.zsh.
-- Læser kun. Én række pr. forskellig tekst på personers oplysninger, undtagen tomme tekster og standardteksten »(kilde mangler)«.
-- Med er tekster uden registreret kilde og tekster på redaktørens egne påstande; importens afskrifter af bogen er ikke med.
-- Resultatet kan nævne nulevende: det må kun læses af projektejeren (invariant 8).
\set ON_ERROR_STOP on
BEGIN READ ONLY;
SET LOCAL statement_timeout = '30s';
WITH tekster AS (
  SELECT btrim(c.citat_tekst) AS tekst, f.id AS fakta_id, f.subjekt_id AS person_id,
         -- NULL tæller som ikke synlig
         coalesce(p.levende = false AND p.privat = false AND p.staged IS NOT TRUE, false) AS synlig
    FROM public.citation c
    JOIN public.assertion a ON a.id = c.assertion_id AND a.target_type = 'fact'
    JOIN public.fact f ON f.id = a.target_id AND f.subjekt_type = 'person'
    JOIN public.person p ON p.id = f.subjekt_id
   WHERE btrim(coalesce(c.citat_tekst, '')) NOT IN ('', '(kilde mangler)')
     AND (c.source_id IS NULL OR a.uforanderlig = false)
)
SELECT t.tekst AS "Kildetekst", count(DISTINCT t.fakta_id) AS "Antal oplysninger",
       count(DISTINCT t.fakta_id) FILTER (WHERE t.synlig) AS "Heraf på personer, gæster kan se",
       array_to_string((array_agg(DISTINCT t.fakta_id))[1:5], ', ') AS "Fakta-id (op til fem)",
       array_to_string((array_agg(DISTINCT t.person_id))[1:5], ', ') AS "Person-id (op til fem)"
  FROM tekster t GROUP BY t.tekst ORDER BY 3 DESC, 2 DESC, 1;
COMMIT;
