-- Syntetisk fixture til tests/sql/test-dataaudit.sh. Alle navne, datoer og steder er opdigtede.
-- plant(o, tilstand) lægger én fejl pr. pålidelig kontrol på personerne o+1 …; kun tilstanden »aaben« skal give træf.
-- De ventede nøgler skrives til dataaudit_forventet, de lukkede personer til dataaudit_lukket.
CREATE TABLE dataaudit_forventet(kontrol text, noegle text);
CREATE TABLE dataaudit_lukket(pid bigint);
-- Databasen spærrer allerede for et barn i to familier (K2-03); spærringen fjernes kun her, så kontrollen kan prøves.
ALTER TABLE public.family_member DROP CONSTRAINT IF EXISTS family_member_en_foedselsfamilie;
INSERT INTO public.source(id, titel) VALUES (1, 'Prøveudgave ny'), (3, 'Prøveudgave gammel') ON CONFLICT (id) DO NOTHING;

-- Ét faktum med påstand, citation og konklusion. Returnerer påstandens id.
CREATE FUNCTION pg_temp.f(pid bigint, ft text, raa text DEFAULT NULL, dmin date DEFAULT NULL, dmax date DEFAULT NULL,
                          val text DEFAULT NULL, cit text DEFAULT NULL, src bigint DEFAULT 1, sted bigint DEFAULT NULL,
                          st text DEFAULT 'person', fam bigint DEFAULT NULL) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v_f bigint; v_a bigint;
BEGIN
  INSERT INTO public.fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES (st, pid, ft, sted) RETURNING id INTO v_f;
  INSERT INTO public.assertion(target_type, target_id, vaerdi_tekst, date_raw, date_min, date_max, objekt_type, objekt_id)
    VALUES ('fact', v_f, val, raa, dmin, dmax, CASE WHEN fam IS NOT NULL THEN 'family' END, fam) RETURNING id INTO v_a;
  INSERT INTO public.citation(assertion_id, source_id, citat_tekst) VALUES (v_a, src, cit);
  INSERT INTO public.conclusion(target_type, target_id, valgt_assertion_id, status) VALUES ('fact', v_f, v_a, 'afklaret');
  RETURN v_a;
END $$;

CREATE FUNCTION pg_temp.p(id_ bigint, tilstand text, navn text DEFAULT 'Prøve Testesen', k text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO public.person(id, levende, privat, staged, koen)
    VALUES (id_, CASE tilstand WHEN 'levende' THEN true WHEN 'ukendt' THEN NULL ELSE false END,
            tilstand = 'privat', tilstand = 'staged', k);
  IF navn IS NOT NULL THEN PERFORM pg_temp.f(id_, 'navn', val => navn); END IF;
  IF tilstand <> 'aaben' THEN INSERT INTO dataaudit_lukket VALUES (id_); END IF;
END $$;

CREATE FUNCTION pg_temp.fam(fid bigint, partnere bigint[], boern bigint[] DEFAULT '{}') RETURNS void LANGUAGE sql AS $$
  INSERT INTO public.family(id) VALUES (fid);
  INSERT INTO public.family_member(family_id, person_id, rolle) SELECT fid, x, 'partner' FROM unnest(partnere) x;
  INSERT INTO public.family_member(family_id, person_id, rolle) SELECT fid, x, 'barn' FROM unnest(boern) x;
$$;

CREATE FUNCTION pg_temp.vent(tilstand text, k text, n text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO dataaudit_forventet SELECT k, n WHERE tilstand = 'aaben';
$$;

CREATE FUNCTION pg_temp.plant(o bigint, t text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE a bigint; n bigint; s bigint; fo bigint := o + 500;  -- familie-id'er holdes ude af person-id'ernes område
BEGIN
  PERFORM pg_temp.p(o + i, t) FROM generate_series(1, 4) i;
  -- K1-01 født efter død, K1-02 døbt før fødsel, K1-09 årstal uden for grænserne, K1-10 forældet visning
  PERFORM pg_temp.f(o+1, 'fødsel', '1800', '1800-01-01', '1800-12-31'); PERFORM pg_temp.f(o+1, 'død', '1750', '1750-01-01', '1750-12-31');
  PERFORM pg_temp.vent(t, 'K1-01', (o+1) || ':foedt');
  PERFORM pg_temp.f(o+2, 'fødsel', '1700', '1700-01-01', '1700-12-31'); PERFORM pg_temp.f(o+2, 'dåb', '1690', '1690-01-01', '1690-12-31');
  PERFORM pg_temp.vent(t, 'K1-02', (o+2) || ':daab_foer_foedsel');
  a := pg_temp.f(o+3, 'fødsel', '1701', '1710-01-01', '1710-12-31');
  PERFORM pg_temp.vent(t, 'K1-09', a || ':aarstal_uden_for_graenser');
  PERFORM pg_temp.f(o+4, 'fødsel', '1720', '1720-01-01', '1720-12-31');
  UPDATE public.person SET visning_foedt = '1999' WHERE id = o+4;
  PERFORM pg_temp.vent(t, 'K1-10', (o+4) || ':foedt');
  -- K1-05 født efter moderens død, K1-06 gift efter partnerens død
  PERFORM pg_temp.p(o+5, t, k => 'kvinde'); PERFORM pg_temp.p(o+6, t); PERFORM pg_temp.p(o+7, t, k => 'mand');
  PERFORM pg_temp.f(o+5, 'fødsel', '1660', '1660-01-01', '1660-12-31'); PERFORM pg_temp.f(o+5, 'død', '1690', '1690-01-01', '1690-12-31');
  PERFORM pg_temp.f(o+6, 'fødsel', '1700', '1700-01-01', '1700-12-31');
  PERFORM pg_temp.fam(fo+1, ARRAY[o+5, o+7], ARRAY[o+6]);
  PERFORM pg_temp.vent(t, 'K1-05', (fo+1) || ':' || (o+6) || ':' || (o+5) || ':foedt_efter_moders_doed');
  PERFORM pg_temp.f(fo+1, 'vielse', '1695', '1695-01-01', '1695-12-31', st => 'family');
  PERFORM pg_temp.vent(t, 'K1-06', (fo+1) || ':' || (o+5) || ':vielse_efter_doed');
  -- K2-01 forældrepåstand uden barn-række, K2-03 barn i to familier, K2-04 barn og partner, K2-05 sin egen ane
  PERFORM pg_temp.p(o + i, t) FROM generate_series(10, 16) i;
  PERFORM pg_temp.fam(fo+2, '{}'); PERFORM pg_temp.f(o+10, 'forældrefamilie', fam => fo+2);
  PERFORM pg_temp.vent(t, 'K2-01', 'p' || (o+10) || ':f' || (fo+2));
  PERFORM pg_temp.fam(fo+3, '{}', ARRAY[o+11]); PERFORM pg_temp.fam(fo+4, '{}', ARRAY[o+11]);
  PERFORM pg_temp.vent(t, 'K2-03', 'p' || (o+11));
  PERFORM pg_temp.fam(fo+5, ARRAY[o+12], ARRAY[o+12]);
  PERFORM pg_temp.vent(t, 'K2-04', 'p' || (o+12) || ':f' || (fo+5)); PERFORM pg_temp.vent(t, 'K2-05', 'g' || (o+12));
  PERFORM pg_temp.fam(fo+6, ARRAY[o+13], ARRAY[o+14]); PERFORM pg_temp.fam(fo+7, ARRAY[o+14], ARRAY[o+13]);
  PERFORM pg_temp.vent(t, 'K2-05', 'g' || (o+13)); PERFORM pg_temp.vent(t, 'K2-05', 'g' || (o+14));
  -- K2-08 samme par i to familier, K2-09 partnere af samme køn, K3-09 to køn i samme samme_som-gruppe
  PERFORM pg_temp.fam(fo+8, ARRAY[o+15, o+16]); PERFORM pg_temp.fam(fo+9, ARRAY[o+15, o+16]);
  PERFORM pg_temp.vent(t, 'K2-08', 'p' || (o+15) || ':' || (o+16));
  PERFORM pg_temp.p(o+17, t, k => 'mand'); PERFORM pg_temp.p(o+18, t, k => 'mand'); PERFORM pg_temp.fam(fo+10, ARRAY[o+17, o+18]);
  PERFORM pg_temp.vent(t, 'K2-09', 'f' || (fo+10) || ':' || (o+17) || '/' || (o+18));
  PERFORM pg_temp.p(o+19, t, k => 'mand'); PERFORM pg_temp.p(o+20, t, k => 'kvinde');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', o+20, 'person', o+19, 'samme_som');
  PERFORM pg_temp.vent(t, 'K3-09', (o+19) || '-' || (o+20));
  -- K4-01 citat fra en anden persons tekst, K4-02 ægtefællens dødsdato, K4-10 barn uden for nummerrækken
  PERFORM pg_temp.p(o + i, t) FROM generate_series(21, 25) i;
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst) VALUES
    ('person', o+21, 1, 'Prøve Testesen til Prøvegård ' || o || ' nævnes i tingbogen uden årstal.'),
    ('person', o+22, 1, 'Anden Testesen ' || md5(o::text) || ' ' || md5((o+1)::text) || '.'),
    ('person', o+23, 1, 'Tredje Testesen skrev sig til Fantasigård. Gift med Opdigtet Hustru (F.: Ene og Anden), † 1760 i Påfund. 4 børn.'),
    ('person', o+24, 1, 'Fjerde Testesen til Papirgård. – 3 børn: Niende slægtled, I, nr. 18-20.');
  a := pg_temp.f(o+21, 'titel', val => 'amtsskriver', cit => md5(o::text) || ' ' || md5((o+1)::text));
  PERFORM pg_temp.vent(t, 'K4-01', a::text);
  a := pg_temp.f(o+23, 'død', '1760', '1760-01-01', '1760-12-31', cit => '† 1760 i Påfund');
  PERFORM pg_temp.vent(t, 'K4-02', a::text);
  PERFORM pg_temp.fam(fo+11, ARRAY[o+24], ARRAY[o+25]);
  INSERT INTO public.person_external_id(person_id, source_id, linje, nr) VALUES (o+25, 1, 'I', 40);
  PERFORM pg_temp.vent(t, 'K4-10', (fo+11) || '/' || (o+25));
  -- K5-01 blød bindestreg, K5-02 synlig orddeling, K5-03 linjeskift, K5-05 ciffer i navn, K5-09 sted med dato,
  -- K5-10 person uden navn, K5-11 blød bindestreg i citat
  PERFORM pg_temp.p(o + i, t) FROM generate_series(30, 32) i; PERFORM pg_temp.p(o+34, t); PERFORM pg_temp.p(o+36, t);
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst) VALUES ('person', o+30, 1, E'Femte var kam\u00ADmerherre.') RETURNING id INTO n;
  PERFORM pg_temp.vent(t, 'K5-01', 'narr:' || n);
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst) VALUES ('person', o+31, 3, E'Sjette var kam-\nmerherre ved Hof- og Slotskirken.') RETURNING id INTO n;
  PERFORM pg_temp.vent(t, 'K5-02', 'narr:' || n || ':1');
  a := pg_temp.f(o+32, 'titel', val => E'opdigtet\nLandraad'); PERFORM pg_temp.vent(t, 'K5-03', 'ass:' || a);
  PERFORM pg_temp.p(o+33, t, NULL); a := pg_temp.f(o+33, 'navn', val => 'Pr0ve Testesen'); PERFORM pg_temp.vent(t, 'K5-05', 'ass:' || a);
  INSERT INTO public.place(navn) VALUES ('Påfund, dbt. 1 Marts') RETURNING id INTO s;
  a := pg_temp.f(o+34, 'dåb', '1 Marts', sted => s);
  PERFORM pg_temp.vent(t, 'K5-09', 'sted:' || s || ':' || (SELECT target_id FROM public.assertion WHERE id = a));
  PERFORM pg_temp.p(o+35, t, NULL); PERFORM pg_temp.vent(t, 'K5-10', 'person:' || (o+35));
  a := pg_temp.f(o+36, 'titel', val => 'kammerherre', cit => E'kam\u00ADmerherre');
  PERFORM pg_temp.vent(t, 'K5-11', 'cit:' || (SELECT id FROM public.citation WHERE assertion_id = a));
END $$;

-- Ren tvilling: de samme mønstre, men rigtige. Ingen pålidelig kontrol må ramme den.
CREATE FUNCTION pg_temp.ren(o bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.p(o+1, 'aaben', 'Far Renesen', 'mand'); PERFORM pg_temp.p(o+2, 'aaben', 'Mor Renesen', 'kvinde'); PERFORM pg_temp.p(o+3, 'aaben', 'Barn Renesen');
  PERFORM pg_temp.p(o+4, 'aaben', 'Far Renesen', 'mand');
  PERFORM pg_temp.f(o+1, 'fødsel', '1660', '1660-01-01', '1660-12-31', cit => 'f. 1660');
  PERFORM pg_temp.f(o+1, 'død', '1730', '1730-01-01', '1730-12-31', cit => '† 1730 i Påfund');
  PERFORM pg_temp.f(o+2, 'fødsel', '1670', '1670-01-01', '1670-12-31'); PERFORM pg_temp.f(o+2, 'død', '1740', '1740-01-01', '1740-12-31');
  PERFORM pg_temp.f(o+3, 'fødsel', '1700', '1700-01-01', '1700-12-31'); PERFORM pg_temp.f(o+3, 'dåb', '1700', '1700-01-01', '1700-12-31');
  PERFORM pg_temp.fam(o+1, ARRAY[o+1, o+2], ARRAY[o+3]); PERFORM pg_temp.f(o+3, 'forældrefamilie', fam => o+1);
  PERFORM pg_temp.f(o+1, 'vielse', '1695', '1695-01-01', '1695-12-31', st => 'family');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst) VALUES
    ('person', o+1, 1, 'Far Renesen, f. 1660, † 1730 i Påfund. Gift med Mor (F.: En og To), † 1740. Hof- og Slotskirken. – 1 barn: Niende slægtled, I, nr. 7.');
  INSERT INTO public.person_external_id(person_id, source_id, linje, nr) VALUES (o+3, 1, 'I', 7);
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', o+4, 'person', o+1, 'samme_som');
END $$;

SELECT pg_temp.ren(900000);
\if :{?plant}
  SELECT pg_temp.plant(910000, 'aaben');
  SELECT pg_temp.plant(920000, 'levende');
  SELECT pg_temp.plant(930000, 'ukendt');
  SELECT pg_temp.plant(940000, 'staged');
  SELECT pg_temp.plant(950000, 'privat');
  -- Afdød ifølge databasen, men født 1950 uden dødsoplysning: porten lukker.
  SELECT pg_temp.p(960001, 'aaben'); SELECT pg_temp.f(960001, 'fødsel', '1950', '1950-01-01', '1950-12-31');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst) VALUES ('person', 960001, 1, E'Syvende er kam\u00ADmerherre.');
  INSERT INTO dataaudit_lukket VALUES (960001);
  -- Åben række, hvis samme_som-række er levende: hele gruppen er lukket.
  SELECT pg_temp.p(960002, 'aaben', 'Pr0ve Alias'); SELECT pg_temp.p(960003, 'levende');
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle) VALUES ('person', 960003, 'person', 960002, 'samme_som');
  INSERT INTO dataaudit_lukket VALUES (960002);
  -- K4-01 med levende donor: fundet vises, donorens id og tekst gør ikke.
  SELECT pg_temp.p(960004, 'aaben'); SELECT pg_temp.p(960005, 'levende');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst) VALUES
    ('person', 960004, 1, 'Ottende Testesen nævnes uden nærmere oplysninger i et opdigtet skifte.'),
    ('person', 960005, 1, 'Niende HEMMELIGTEKST arbejder som fyrpasser på en opdigtet ø i havet.');
  INSERT INTO dataaudit_forventet SELECT 'K4-01', pg_temp.f(960004, 'titel', val => 'HEMMELIGTEKST-fyrpasser', cit => 'HEMMELIGTEKST arbejder som fyrpasser på en opdigtet ø')::text;
  -- K5-06: et enestående navn, der ligner to hyppige, er ét fund med begge (nøglen må ikke gentages).
  SELECT pg_temp.p(970000 + i, 'aaben', (ARRAY['Prarlen', 'Prarmen'])[1 + i % 2] || ' Testesen') FROM generate_series(1, 8) i;
  SELECT pg_temp.p(970009, 'aaben', 'Prarsen Testesen');
  -- Privat narrativ på en åben person: ingen kontrol må vise teksten.
  SELECT pg_temp.p(960006, 'aaben');
  INSERT INTO public.narrative(subjekt_type, subjekt_id, source_id, tekst, privat) VALUES
    ('person', 960006, 1, E'HEMMELIGTEKST var kam\u00ADmerherre og kam- merjunker. Gift med En (F.: To), † 1700 i Skjultby og', true);
  SELECT pg_temp.f(960006, 'død', '1700', '1700-01-01', '1700-12-31', cit => '† 1700 i Skjultby');
  -- K2-10 hængende reference: faktum på en person, der ikke findes. Triggerne spærrer for den, så de slås fra her.
  SET session_replication_role = replica;
  SELECT pg_temp.f(999999, 'titel', val => 'ingen');
  INSERT INTO dataaudit_forventet SELECT 'K2-10', 'fact.subjekt:' || id FROM public.fact WHERE subjekt_id = 999999;
  RESET session_replication_role;
\endif
