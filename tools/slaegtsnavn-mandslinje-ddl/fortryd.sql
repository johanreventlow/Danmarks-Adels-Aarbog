-- Tilbagerulning af blokken slaegtsnavn-mandslinje. Køres af koer-blok.zsh fortryd-ddl i én transaktion: triggerne og de nye funktioner fjernes, og de tre
-- ændrede funktioner får deres kroppe fra før blokken. Faktatyperne bliver stående. Kan køres igen.
--   NM_FORTRYD_IMPORT  en import er åben; vent, til den er afsluttet
--   NM_FORTRYD_KROP    en funktion er ændret efter blokken; tilbagerulningen ville fjerne den nyere ændring
--   NM_FORTRYD_NAVNE   der er oprettet slægtsnavne på personer; slet dem først i Redaktionen, ellers ville de viste navne ikke følge reglen
\set ON_ERROR_STOP on
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path TO public;
DO $nm_vagt$
DECLARE v_n int;
BEGIN
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'NM_FORTRYD_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM (VALUES
      ('private.person_slaegtsnavn(bigint)', 'a4326958bf705400422758d6ff3500f5', '07cf1690881322a0b8076603b25f1d5c'),
      ('private.navn_i_log_navne(bigint)', 'de4e01d6eadf0674a6199c51009335a4', 'ebea0199d73809a122183013c7368dac'),
      ('private.bogtekst_soegenavne(bigint,uuid[])', '972010a597a677c349d961b45ba1f888', '080cf789acf73a16fa8a8518a76fee20')) v(sig, foer, blok)
    JOIN pg_proc p ON p.oid = to_regprocedure(v.sig) AND md5(p.prosrc) IN (v.foer, v.blok);
  IF v_n <> 3 THEN RAISE EXCEPTION 'NM_FORTRYD_KROP: kun % af 3 funktioner er fra før blokken eller fra blokken', v_n USING ERRCODE = '55000'; END IF;
  IF EXISTS (SELECT 1 FROM public.fact f JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
              WHERE f.subjekt_type = 'person' AND f.faktatype IN ('slægtsnavn', 'slægtsnavn_personligt')) THEN
    RAISE EXCEPTION 'NM_FORTRYD_NAVNE: der er oprettet slægtsnavne på personer' USING ERRCODE = '55000';
  END IF;
END $nm_vagt$;

DROP TRIGGER IF EXISTS trg_mandslinje_regen ON conclusion;
DROP TRIGGER IF EXISTS trg_mandslinje_regen ON assertion;
DROP TRIGGER IF EXISTS trg_mandslinje_regen ON family_member;
DROP TRIGGER IF EXISTS trg_mandslinje_regen ON person;
DROP TRIGGER IF EXISTS trg_mandslinje_regen ON person_lineage_membership;
DROP TRIGGER IF EXISTS trg_mandslinje_regen ON person_external_id;

CREATE OR REPLACE FUNCTION private.person_slaegtsnavn(p_person_id bigint, OUT antal int, OUT navn text, OUT former text[])
RETURNS record LANGUAGE plpgsql STABLE SET search_path = pg_catalog, public AS $$   -- plpgsql: planen genbruges, når mange personer genberegnes
#variable_conflict use_column
BEGIN
  WITH baerer AS (
    SELECT DISTINCT b.id, b.slaegtsnavn
      FROM (SELECT l.id FROM person_external_id pei JOIN lineage l ON l.source_id = pei.source_id AND l.kode = pei.linje WHERE pei.person_id = p_person_id
            UNION
            SELECT plm.lineage_id FROM person_lineage_membership plm WHERE plm.person_id = p_person_id AND plm.role = 'member') x
      CROSS JOIN LATERAL (SELECT l.id, l.slaegtsnavn FROM unnest(lineage_ancestors(x.id)) WITH ORDINALITY a(id, nr) JOIN lineage l ON l.id = a.id
                           WHERE l.slaegtsnavn IS NOT NULL ORDER BY a.nr LIMIT 1) b
  ), n AS (SELECT count(DISTINCT slaegtsnavn)::int AS antal, min(slaegtsnavn) AS navn FROM baerer)
  SELECT n.antal, CASE WHEN n.antal = 1 THEN n.navn END,
         CASE WHEN n.antal = 1 THEN array_prepend(n.navn, ARRAY(
           SELECT a.vaerdi_tekst FROM fact f
             JOIN conclusion c ON c.target_type = 'fact' AND c.target_id = f.id AND c.status = 'afklaret'
             JOIN assertion a ON a.id = c.valgt_assertion_id
            WHERE f.subjekt_type = 'lineage' AND f.faktatype = 'navneform' AND f.subjekt_id IN (SELECT id FROM baerer))) END
    INTO antal, navn, former FROM n;
END $$;

CREATE OR REPLACE FUNCTION private.navn_i_log_navne(p_person_id bigint)
RETURNS TABLE(fulde text[], korte text[], renset boolean) LANGUAGE sql STABLE SET search_path = pg_catalog, public, private SET jit = off AS $navn_i_log$
  WITH navnefakta AS (
    SELECT f.id::text AS id, f.faktatype FROM public.fact f
     WHERE f.subjekt_type = 'person' AND f.subjekt_id = p_person_id AND f.faktatype IN ('navn', 'fødenavn')
    UNION
    SELECT ce.row_pk->>'id', v.j->>'faktatype' FROM public.change_event ce CROSS JOIN LATERAL (VALUES (ce.foer), (ce.efter)) v(j)
     WHERE ce.tabel = 'fact' AND v.j->>'subjekt_type' = 'person' AND v.j->>'subjekt_id' = p_person_id::text
       AND v.j->>'faktatype' IN ('navn', 'fødenavn')
  ), raa AS (
    SELECT 'navn' AS slags, p.visning_navn AS navn FROM public.person p WHERE p.id = p_person_id
    UNION ALL
    SELECT n.faktatype, a.vaerdi_tekst FROM public.assertion a JOIN navnefakta n ON a.target_type = 'fact' AND a.target_id::text = n.id
    UNION ALL
    SELECT n.faktatype, v.j->>'vaerdi_tekst' FROM public.change_event ce CROSS JOIN LATERAL (VALUES (ce.foer), (ce.efter)) v(j)
      JOIN navnefakta n ON v.j->>'target_type' = 'fact' AND v.j->>'target_id' = n.id
     WHERE ce.tabel = 'assertion'
  ), rene AS (
    -- En renset tekst (#783 trin 2) er ikke et navn.
    SELECT DISTINCT slags, btrim(regexp_replace(navn, '\s+', ' ', 'g')) AS navn FROM raa WHERE navn ~ '\S' AND strpos(navn, '[tekst fjernet]') = 0
  ), linje AS (
    SELECT btrim(regexp_replace(p.visning_efternavn, '\s+', ' ', 'g')) AS navn FROM public.person p
     WHERE p.id = p_person_id AND p.visning_efternavn ~ '\S'
  ), delt AS (
    -- fornavne + efternavn. Har linjen et slægtsnavn, som navnet ikke ender på, er hele navnet fornavne; ellers er sidste ord efternavnet.
    SELECT n.navn AS fornavne, l.navn AS efternavn FROM rene n JOIN linje l ON NOT right(lower(' ' || n.navn), length(l.navn) + 1) = lower(' ' || l.navn)
     WHERE n.slags = 'navn'
    UNION
    SELECT regexp_replace(n.navn, ' [^ ]+$', ''), split_part(n.navn, ' ', -1) FROM rene n
     WHERE n.slags = 'navn' AND n.navn LIKE '% %'
       AND NOT EXISTS (SELECT 1 FROM linje l WHERE NOT right(lower(' ' || n.navn), length(l.navn) + 1) = lower(' ' || l.navn))
    UNION
    -- Slægtens navn og skrivemåder lægges kun til: visning_efternavn er tom, når navnet står i bogens navn med en anden skrivemåde eller i klammer.
    SELECT n.navn, f.form FROM rene n CROSS JOIN (SELECT btrim(regexp_replace(x, '\s+', ' ', 'g')) AS form FROM private.person_slaegtsnavn(p_person_id) s, unnest(s.former) x) f
     WHERE n.slags = 'navn' AND NOT right(lower(' ' || n.navn), length(f.form) + 1) = lower(' ' || f.form)
  ), alle AS (
    SELECT fornavne, efternavn FROM delt
    UNION
    SELECT d.fornavne, n.navn FROM (SELECT fornavne FROM delt UNION SELECT navn FROM rene WHERE slags = 'navn' AND navn NOT LIKE '% %') d
      JOIN rene n ON n.slags = 'fødenavn'
    UNION
    -- Bogens slægtsnavn kan være på flere ord (»von …«): alle begyndelser af navnet på mindst to ord + fødenavnet.
    SELECT array_to_string(o.ord[1:k], ' '), n.navn FROM (SELECT string_to_array(navn, ' ') AS ord FROM rene WHERE slags = 'navn') o
      CROSS JOIN LATERAL generate_series(2, cardinality(o.ord) - 1) k JOIN rene n ON n.slags = 'fødenavn'
  ), som_staar AS (
    -- Navne, som de står: et tidligere navn eller et giftenavn kan have et andet slægtsnavn end linjens. Er sidste ord en andens fornavn,
    -- er navnet nok kun fornavne; det søges så kun, når der ikke er et slægtsnavn fra linjen. Altid et muligt fund.
    SELECT n.navn FROM rene n CROSS JOIN LATERAL (SELECT EXISTS (SELECT 1 FROM public.person a
        WHERE lower(split_part(a.visning_navn, ' ', 1)) = lower(split_part(n.navn, ' ', -1))
          AND (a.visning_navn LIKE '% %' OR a.visning_efternavn IS NOT NULL)) AS kun_fornavne) x
     WHERE n.slags = 'navn' AND n.navn LIKE '% %' AND CASE WHEN x.kun_fornavne THEN NOT EXISTS (SELECT 1 FROM linje)
       ELSE NOT EXISTS (SELECT 1 FROM public.person p WHERE p.id = p_person_id
         AND btrim(regexp_replace(coalesce(p.visning_fuldt_navn, p.visning_navn), '\s+', ' ', 'g')) = n.navn) END
  ), kort AS (
    -- Første fornavn + hver slutning af navnet. Så er slægtsnavnet med, uanset hvor mange ord det er på (»von …«).
    SELECT o.ord[1] || ' ' || array_to_string(o.ord[k:], ' ') AS navn
      FROM (SELECT string_to_array(fornavne || ' ' || efternavn, ' ') AS ord FROM alle UNION SELECT string_to_array(navn, ' ') FROM som_staar) o
      CROSS JOIN LATERAL generate_series(2, cardinality(o.ord)) k
  ), fuld AS (
    -- Kun det nuværende fulde navn er et sikkert fund.
    SELECT btrim(regexp_replace(coalesce(p.visning_fuldt_navn, p.visning_navn), '\s+', ' ', 'g')) AS navn FROM public.person p WHERE p.id = p_person_id
    INTERSECT SELECT fornavne || ' ' || efternavn FROM alle
    EXCEPT SELECT navn FROM som_staar)
  SELECT ARRAY(SELECT navn FROM fuld ORDER BY navn COLLATE "C"),
         ARRAY(SELECT navn FROM kort EXCEPT SELECT navn FROM fuld ORDER BY 1),
         EXISTS (SELECT 1 FROM raa WHERE strpos(navn, '[tekst fjernet]') > 0);
$navn_i_log$;

CREATE OR REPLACE FUNCTION private.bogtekst_soegenavne(p_person_id bigint, p_personaer uuid[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, private AS $bogtekst_soegenavne$
  WITH oplysning AS MATERIALIZED (SELECT f.faktatype,a.vaerdi_tekst AS tekst,a.date_min,a.date_max FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
      WHERE f.subjekt_type='person' AND f.subjekt_id=p_person_id AND f.faktatype IN ('navn','tilnavn','fødenavn','adelsnavn','fødsel')),
  profil AS (SELECT * FROM public.person WHERE id=p_person_id),
  foed AS (SELECT tekst FROM oplysning WHERE faktatype IN ('fødenavn','adelsnavn')
      UNION SELECT v#>>'{}' FROM private.interpretation i CROSS JOIN LATERAL jsonb_path_query(i.value,'strict $.** ? (@.type() == "string")') v WHERE i.source_persona_id=ANY(p_personaer) AND i.predicate='person.birth_name'),
  navne AS MATERIALIZED (SELECT navn AS tekst FROM private.bogtekst_personanavne(p_personaer) UNION SELECT tekst FROM oplysning WHERE faktatype<>'fødsel' UNION SELECT unnest(ARRAY[visning_navn,visning_fuldt_navn,visning_efternavn]) FROM profil),
  -- »Malurthøj, Zaxaria« begynder ikke med et fornavn; derfor kun det før kommaet, og kun ord med endnu et navn efter sig (også »Zo Å. Malurthøj«).
  egne AS MATERIALIZED (SELECT ord,foerste FROM (SELECT o.*,max(o.nr) FILTER (WHERE o.slags='navn') OVER (PARTITION BY n.tekst) AS sidste FROM (SELECT DISTINCT split_part(tekst,',',1) AS tekst FROM navne) n
      CROSS JOIN LATERAL private.bogtekst_navneord(ARRAY[n.tekst]) WITH ORDINALITY o(ord,slags,sammen,foerste,nr)) o WHERE o.slags='navn' AND o.nr<o.sidste),
  slaegt AS (SELECT o.ord FROM private.bogtekst_navneord(ARRAY(SELECT navn FROM public.slaegt UNION SELECT slaegtsnavn FROM public.lineage UNION SELECT visning_efternavn FROM profil)) o WHERE o.slags='navn' AND o.ord NOT IN (SELECT ord FROM egne WHERE foerste)
      UNION SELECT o.ord FROM private.bogtekst_navneord(ARRAY(SELECT tekst FROM foed)) o WHERE o.slags='navn' AND o.ord NOT IN (SELECT ord FROM egne)),
  ord AS MATERIALIZED (SELECT DISTINCT o.ord,o.slags,o.sammen FROM private.bogtekst_navneord(ARRAY(SELECT tekst FROM navne)) o WHERE o.slags<>'smaat'),
  aar AS (SELECT extract(year FROM date_min)::int::text AS aar FROM oplysning WHERE faktatype='fødsel' AND extract(year FROM date_min)=extract(year FROM date_max)
      UNION SELECT m[1] FROM (SELECT visning_foedt AS tekst FROM profil UNION SELECT i.value::text FROM private.interpretation i WHERE i.source_persona_id=ANY(p_personaer) AND i.predicate='person.birth') t CROSS JOIN LATERAL regexp_matches(t.tekst,'(?<![0-9])(1[0-9]{3}|20[0-9]{2})(?![0-9])','g') m)
  SELECT jsonb_build_object('fornavne',coalesce((SELECT jsonb_agg(DISTINCT ord) FROM ord WHERE slags='navn' AND ord NOT IN (SELECT ord FROM slaegt)),'[]'),
    -- Slægtens navn og skrivemåder lægges til, også når bogens navn gør visning_efternavn tom.
    'slaegtsnavne',coalesce((SELECT jsonb_agg(DISTINCT ord) FROM (SELECT ord FROM ord WHERE slags='navn' AND ord IN (SELECT ord FROM slaegt)
      UNION SELECT o.ord FROM private.bogtekst_navneord(ARRAY(SELECT unnest(s.former) FROM private.person_slaegtsnavn(p_person_id) s)) o WHERE o.slags='navn') x),'[]'),
    'sammensatte',coalesce((SELECT jsonb_agg(DISTINCT sammen) FROM ord WHERE sammen IS NOT NULL AND ord NOT IN (SELECT ord FROM slaegt) AND substr(sammen,char_length(ord)+1) NOT IN (SELECT ord FROM slaegt)),'[]'),
    'foedselsaar',coalesce((SELECT jsonb_agg(DISTINCT aar) FROM aar),'[]'),
    'ikke_soegt',coalesce((SELECT jsonb_agg(DISTINCT ord) FROM ord WHERE slags='forkortet'),'[]'))
$bogtekst_soegenavne$;

DROP FUNCTION IF EXISTS private.person_linjenavn(bigint), private.slaegtens_far(bigint,text), private.bindestregsformer(text), private.person_eget_slaegtsnavn(bigint,text), private.slaegtsnavn_opad(bigint[]),
  private.regen_mandslinje(bigint[]), private.trg_regen_mandslinje(), private.slaegtsnavne_registreret();
