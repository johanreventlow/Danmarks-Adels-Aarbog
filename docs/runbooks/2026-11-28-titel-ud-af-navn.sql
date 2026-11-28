-- Titel ud af navnet (spec docs/superpowers/specs/2026-11-28-titel-ud-af-navn-design.md, afsnit »Data (prod-skrivning,
-- runbook)«; decisions 2026-10-03 og 2026-11-28).
--
-- Regel: kandidater = personens VISTE navne-faktum (private.person_visnings_fakt — det red_upsert_fakta også rammer),
-- hvis afklarede, VALGTE påstand har et titelord fra den lukkede liste (hele ord, versaler ligegyldige): greve, grevinde,
-- komtesse, comtesse, lensgreve, lensgrevinde, baron, baronesse, friherre, friherreinde, rigsgreve, rigsgrevinde,
-- rigsfriherre, fürst, fürstin, hertug, hertuginde, prins, prinsesse. Kun den valgte påstand ses; andre navne-fakta røres ikke.
-- Entydigt (udfald 'skrevet') er `<fornavne> <titelord> <slægtsnavn>` (regex ^(.+?)\s+(titelord)\s+(.+)$, i) med præcis ét
-- titelord, uden komma, begge sider ikke-tomme, og titelordet ikke fürst/fürstin/hertug/hertuginde/prins/prinsesse
-- (de står ikke på ADELS_TITLER, så titlen ville forsvinde fra siden). Ellers redaktørliste, udfald:
--   komma | flere_titelord | fyrste_prins | titel_foerst_sidst | til_gods (slægtsnavn-delen har ordet »til«:
--   »til <gods>« er aldrig en del af navnet, decisions 2026-10-03; godser håndteres andetsteds; intet skrives)
-- og ud fra eksisterende oplysninger (afklaret værdi sammenlignet uden versaler):
--   eksisterende_titel      personen har en titel-oplysning, der ikke er samme afklarede værdi (uanset status)
--   eksisterende_foedenavn  personen har en fødenavn-oplysning, der ikke er samme afklarede værdi som slægtsnavnet
--   tjek_aegteskabstitel    kvinde ('kvinde') hvis eksisterende titel er den feminine form af en ægtefælles titel
--                           (greve>grevinde, lensgreve>lensgrevinde, baron>baronesse, friherre>friherreinde,
--                           rigsgreve>rigsgrevinde; gælder alle køn, den feminine titel indebærer kvinden); har forrang for de to eksisterende_*-udfald og skriver intet
-- Har personen samme afklarede titel/fødenavn, springes den post over (navnet ryddes stadig).
-- Alle udfald beregnes ÉN gang, før første skrivning.
--
-- Skrivevej (kun udfald 'skrevet'): red_upsert_fakta('person', id, faktatype, værdi, NULL x4, kilde) —
--   (mellemrum normaliseres til ét)
--   navn      = <fornavne> <slægtsnavn>   (ny påstand; den gamle bevares; konklusionen flyttes til den nye)
--   titel     = titelordet med stort begyndelsesbogstav, resten små (Comtesse forbliver Comtesse); bogens stavning (Comtesse forbliver Comtesse)
--   fødenavn  = <slægtsnavn>
-- red_upsert_fakta vælger via private.person_visnings_fakt det viste faktum (kandidatens eget) og peger dets konklusion
-- om; begin_change_set genbruger transaktionens sæt -> ALLE skrivninger i ÉT ændringssæt (id i rapporten), som kan
-- fortrydes samlet med red_fortryd_change_set(<id>).
--
-- Output: én jsonb (titel_rapport) med antal pr. udfald og person-id'er for de ikke-skrevne (aldrig navne).
--
-- Kørsel via psql (projektejerens shell; aktøren gives som variabel og står aldrig i filen):
--   psql "$DSN" -v redaktoer_uid=<uuid> -f docs/runbooks/2026-11-28-titel-ud-af-navn.sql            -- prøve: ROLLBACK
--   psql "$DSN" -v redaktoer_uid=<uuid> -v skriv=1 -f docs/runbooks/2026-11-28-titel-ud-af-navn.sql -- skriv: COMMIT
-- Kørsel via Supabase MCP execute_sql (returnerer kun rækkerne fra ÉT resultatgivende udsagn; NOTICE returneres ikke):
--   indsæt teksten mellem »BEGIN-MARKØR« og »SLUT-MARKØR«, erstat aktørlinjen (markeret AKTØRLINJE) med
--   SELECT set_config('request.jwt.claim.sub', '<uuid>', true) IS NOT NULL AS aktoer_sat;
--   og tilføj til sidst `ROLLBACK;` (prøve) eller `COMMIT;` (skriv). Rapporten er ÉN jsonb i det sidste SELECT.
-- Idempotent: efter en skrivning har den valgte navne-påstand ikke længere et titelord, så en gentagelse skriver 0.
\set ON_ERROR_STOP on
\if :{?skriv}
\else
  \set skriv false
\endif
\if :{?redaktoer_uid}
\else
  \echo 'TITEL_FEJL: angiv -v redaktoer_uid=<uuid>'
  SELECT 1/0 AS mangler_redaktoer_uid;
\endif

-- ===== BEGIN-MARKØR (ren SQL herfra) =====
BEGIN;
SELECT set_config('request.jwt.claim.sub', :'redaktoer_uid', true) IS NOT NULL AS aktoer_sat;  -- AKTØRLINJE

DO $aktoer$ BEGIN
  IF current_rolle() <> 'redaktion' THEN
    RAISE EXCEPTION 'TITEL_FEJL: aktøren har ikke rollen redaktion (rolle: %)', current_rolle();
  END IF;
END $aktoer$;

-- Udfald pr. kandidat, beregnet før nogen skrivning.
CREATE TEMP TABLE titel_maal ON COMMIT DROP AS
WITH ord(t) AS (
  VALUES ('greve'),('grevinde'),('komtesse'),('comtesse'),('lensgreve'),('lensgrevinde'),('baron'),('baronesse'),
         ('friherre'),('friherreinde'),('rigsgreve'),('rigsgrevinde'),('rigsfriherre'),('fürst'),('fürstin'),
         ('hertug'),('hertuginde'),('prins'),('prinsesse')
), rx AS (
  SELECT '^(.+?)\s+(' || string_agg(t, '|') || ')\s+(.+)$' AS udtryk, array_agg(t) AS liste FROM ord
), fem(m, k) AS (
  VALUES ('greve','grevinde'),('lensgreve','lensgrevinde'),('baron','baronesse'),('friherre','friherreinde'),
         ('rigsgreve','rigsgrevinde')
), kand AS (
  SELECT f.subjekt_id AS person_id, f.id AS fact_id, trim(a.vaerdi_tekst) AS v
  FROM fact f
  JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
  JOIN assertion a ON a.id = c.valgt_assertion_id
  CROSS JOIN rx
  WHERE f.subjekt_type = 'person' AND f.faktatype = 'navn' AND a.vaerdi_tekst IS NOT NULL
    AND EXISTS (SELECT 1 FROM unnest(regexp_split_to_array(lower(trim(a.vaerdi_tekst)), '[\s,]+')) w WHERE w = ANY(rx.liste))
    AND f.id = private.person_visnings_fakt(f.subjekt_id, 'navn')
), parset AS (
  SELECT k.person_id, k.fact_id, k.v,
         (SELECT count(*) FROM unnest(regexp_split_to_array(lower(k.v), '[\s,]+')) w WHERE w = ANY(rx.liste)) AS n_titelord,
         (SELECT array_agg(w) FROM unnest(regexp_split_to_array(lower(k.v), '[\s,]+')) w WHERE w = ANY(rx.liste)) AS ord_fundet,
         regexp_match(k.v, rx.udtryk, 'i') AS m
  FROM kand k CROSS JOIN rx
)
SELECT p.person_id, p.fact_id,
       pe.koen, regexp_replace(trim(p.m[1]), '\s+', ' ', 'g') AS prefix, p.m[2] AS titel_ord, regexp_replace(trim(p.m[3]), '\s+', ' ', 'g') AS suffix,
       CASE
         WHEN p.v LIKE '%,%' THEN 'komma'
         WHEN p.n_titelord > 1 THEN 'flere_titelord'
         WHEN p.ord_fundet && ARRAY['fürst','fürstin','hertug','hertuginde','prins','prinsesse'] THEN 'fyrste_prins'
         WHEN p.m IS NULL THEN 'titel_foerst_sidst'
         WHEN p.m[3] ~* '\mtil\M' THEN 'til_gods'
         WHEN tj.har_aegteskabstitel THEN 'tjek_aegteskabstitel'
         WHEN ex.titel_anden THEN 'eksisterende_titel'
         WHEN ex.foede_anden THEN 'eksisterende_foedenavn'
         ELSE 'skrevet'
       END AS udfald,
       (NOT coalesce(ex.titel_samme, false)) AS skriv_titel,
       (NOT coalesce(ex.foede_samme, false)) AS skriv_foedenavn
FROM parset p
JOIN person pe ON pe.id = p.person_id
LEFT JOIN LATERAL (
  SELECT bool_or(vt.v IS NOT DISTINCT FROM lower(trim(p.m[2]))) FILTER (WHERE vt.faktatype = 'titel') AS titel_samme,
         bool_or(vt.v IS DISTINCT FROM lower(trim(p.m[2]))) FILTER (WHERE vt.faktatype = 'titel') AS titel_anden,
         bool_or(vt.v IS NOT DISTINCT FROM lower(regexp_replace(trim(p.m[3]), '\s+', ' ', 'g'))) FILTER (WHERE vt.faktatype = 'fødenavn') AS foede_samme,
         bool_or(vt.v IS DISTINCT FROM lower(regexp_replace(trim(p.m[3]), '\s+', ' ', 'g'))) FILTER (WHERE vt.faktatype = 'fødenavn') AS foede_anden
  FROM (SELECT f2.faktatype, CASE WHEN c2.status = 'afklaret' THEN lower(trim(a2.vaerdi_tekst)) END AS v
        FROM fact f2
        LEFT JOIN conclusion c2 ON c2.target_type = 'fact' AND c2.target_id = f2.id
        LEFT JOIN assertion a2 ON a2.id = c2.valgt_assertion_id
        WHERE f2.subjekt_type = 'person' AND f2.subjekt_id = p.person_id AND f2.faktatype IN ('titel','fødenavn')) vt
) ex ON true
LEFT JOIN LATERAL (
  SELECT EXISTS (
    SELECT 1
    FROM fact ft
    JOIN conclusion ct ON ct.target_type = 'fact' AND ct.target_id = ft.id AND ct.status = 'afklaret'
    JOIN assertion at ON at.id = ct.valgt_assertion_id
    JOIN family_member fa ON fa.person_id = p.person_id AND fa.rolle = 'partner'
    JOIN family_member fb ON fb.family_id = fa.family_id AND fb.rolle = 'partner' AND fb.person_id <> p.person_id
    JOIN fact fs ON fs.subjekt_type = 'person' AND fs.subjekt_id = fb.person_id AND fs.faktatype = 'titel'
    JOIN conclusion cs ON cs.target_type = 'fact' AND cs.target_id = fs.id AND cs.status = 'afklaret'
    JOIN assertion asp ON asp.id = cs.valgt_assertion_id
    JOIN fem ON fem.m = lower(trim(asp.vaerdi_tekst))
    WHERE ft.subjekt_type = 'person' AND ft.subjekt_id = p.person_id AND ft.faktatype = 'titel'
      AND lower(trim(at.vaerdi_tekst)) = fem.k
  ) AS har_aegteskabstitel
) tj ON true;

-- Skrivning: tre red_upsert_fakta-kald pr. skrevet person (navn, titel, fødenavn; de to sidste kun når de ikke findes).
-- Ét navngivet ændringssæt åbnes først (kun hvis der er noget at skrive); red_upsert_fakta genbruger det.
DO $skriv$
DECLARE m record; v_n int;
  v_kilde text := 'Udskilt af navnet i bogen (titel ≠ navn, decisions 2026-10-03 og 2026-11-28)';
BEGIN
  SELECT count(*) INTO v_n FROM titel_maal WHERE udfald = 'skrevet';
  IF v_n > 0 THEN
    PERFORM begin_change_set('red_upsert_fakta', format('Titel ud af navnet (%s personer)', v_n), NULL, NULL);
    FOR m IN SELECT * FROM titel_maal WHERE udfald = 'skrevet' ORDER BY person_id LOOP
      PERFORM red_upsert_fakta('person', m.person_id, 'navn', m.prefix || ' ' || m.suffix, NULL, NULL, NULL, NULL, v_kilde);
      IF m.skriv_titel THEN
        PERFORM red_upsert_fakta('person', m.person_id, 'titel', upper(left(m.titel_ord, 1)) || lower(substr(m.titel_ord, 2)),
                                 NULL, NULL, NULL, NULL, v_kilde);
      END IF;
      IF m.skriv_foedenavn THEN
        PERFORM red_upsert_fakta('person', m.person_id, 'fødenavn', m.suffix, NULL, NULL, NULL, NULL, v_kilde);
      END IF;
    END LOOP;
  END IF;
END $skriv$;

-- Kontrol: for skrevne personer har det viste navn intet titelord, og skrevet titel/fødenavn er det viste; intet er
-- skrevet for andre end de skrevne.
DO $kontrol$ DECLARE v_navn int; v_titel int; v_foede int; v_for_meget int; BEGIN
  SELECT count(*) INTO v_navn FROM titel_maal m
   WHERE m.udfald = 'skrevet' AND (
     (SELECT lower(trim(a.vaerdi_tekst)) FROM fact f
        JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
        JOIN assertion a ON a.id = c.valgt_assertion_id
       WHERE f.id = private.person_visnings_fakt(m.person_id, 'navn'))
     IS DISTINCT FROM lower(trim(m.prefix || ' ' || m.suffix)));
  SELECT count(*) INTO v_titel FROM titel_maal m
   WHERE m.udfald = 'skrevet' AND m.skriv_titel AND (
     (SELECT lower(trim(a.vaerdi_tekst)) FROM fact f
        JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
        JOIN assertion a ON a.id = c.valgt_assertion_id
       WHERE f.id = private.person_visnings_fakt(m.person_id, 'titel'))
     IS DISTINCT FROM lower(trim(m.titel_ord)));
  SELECT count(*) INTO v_foede FROM titel_maal m
   WHERE m.udfald = 'skrevet' AND m.skriv_foedenavn AND (
     (SELECT lower(trim(a.vaerdi_tekst)) FROM fact f
        JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
        JOIN assertion a ON a.id = c.valgt_assertion_id
       WHERE f.id = private.person_visnings_fakt(m.person_id, 'fødenavn'))
     IS DISTINCT FROM lower(trim(m.suffix)));
  SELECT count(*) INTO v_for_meget
    FROM citation ci
    JOIN assertion a ON a.id = ci.assertion_id AND a.target_type = 'fact'
    JOIN fact f ON f.id = a.target_id AND f.subjekt_type = 'person'
   WHERE ci.citat_tekst LIKE 'Udskilt af navnet i bogen (titel ≠ navn%'
     AND f.subjekt_id NOT IN (SELECT person_id FROM titel_maal WHERE udfald = 'skrevet')
     AND ci.xmin::text = (txid_current() % 4294967296)::text;  -- kun denne transaktions påstande
  IF v_navn <> 0 OR v_titel <> 0 OR v_foede <> 0 OR v_for_meget <> 0 THEN
    RAISE EXCEPTION 'TITEL_FEJL: % uden rent navn, % uden forventet titel, % uden forventet fødenavn, % uden for reglen',
      v_navn, v_titel, v_foede, v_for_meget;
  END IF;
END $kontrol$;

-- Rapport: ÉN jsonb (kun antal og id'er, aldrig navne). Sidste udsagn før COMMIT/ROLLBACK.
SELECT jsonb_pretty(jsonb_build_object(
  'kandidater', count(*),
  'skrevet', count(*) FILTER (WHERE udfald = 'skrevet'),
  'titel_skrevet', count(*) FILTER (WHERE udfald = 'skrevet' AND skriv_titel),
  'foedenavn_skrevet', count(*) FILTER (WHERE udfald = 'skrevet' AND skriv_foedenavn),
  'titel_foerst_sidst', count(*) FILTER (WHERE udfald = 'titel_foerst_sidst'),
  'komma', count(*) FILTER (WHERE udfald = 'komma'),
  'flere_titelord', count(*) FILTER (WHERE udfald = 'flere_titelord'),
  'fyrste_prins', count(*) FILTER (WHERE udfald = 'fyrste_prins'),
  'eksisterende_titel', count(*) FILTER (WHERE udfald = 'eksisterende_titel'),
  'eksisterende_foedenavn', count(*) FILTER (WHERE udfald = 'eksisterende_foedenavn'),
  'tjek_aegteskabstitel', count(*) FILTER (WHERE udfald = 'tjek_aegteskabstitel'),
  'til_gods', count(*) FILTER (WHERE udfald = 'til_gods'),
  'change_set_id', nullif(current_setting('app.change_set_id', true), ''),
  'ikke_skrevet', jsonb_build_object(
    'titel_foerst_sidst', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'titel_foerst_sidst'), '[]'),
    'komma', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'komma'), '[]'),
    'flere_titelord', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'flere_titelord'), '[]'),
    'fyrste_prins', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'fyrste_prins'), '[]'),
    'eksisterende_titel', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'eksisterende_titel'), '[]'),
    'eksisterende_foedenavn', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'eksisterende_foedenavn'), '[]'),
    'tjek_aegteskabstitel', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'tjek_aegteskabstitel'), '[]'),
    'til_gods', coalesce(jsonb_agg(person_id ORDER BY person_id) FILTER (WHERE udfald = 'til_gods'), '[]'))
)) AS titel_rapport FROM titel_maal;
-- ===== SLUT-MARKØR (ren SQL) =====

\if :skriv
COMMIT;
\echo 'TITEL: COMMIT'
\else
ROLLBACK;
\echo 'TITEL: ROLLBACK (prøve — kør med -v skriv=1 for at skrive)'
\endif
