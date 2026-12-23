-- Opdigtet 7b L1b-fixture til gruppen familie (Task 12a, S8 element 1: family_create). Indlæses efter rygrad-fixture.sql, hjaelpere.sql,
-- person-fixture.sql, identitet-fixture.sql, fakta-fixture.sql og aegtefaelle-fixture.sql. Posterne kommer som p_extra til pf_scenarie;
-- spec par (se person-fixture.sql) giver B14-dispositionerne. Børneposterne står først i listen (parrenes nøgle kræver barnets record_key).
--
-- Poster (nøgle: formål). Alle personer er ny_person (S5 opretter dem med fk_personer), medmindre andet er sagt:
--   fm-c1..fm-c9, fm-c12, fm-c14..fm-c20 børn (ingen klausuler)
--   fm-a   ét ægteskab (familie-valg), to børn: c1 sikker, c2 sandsynlig (usikker klausul)
--   fm-b   to ægteskaber (begge familie-valg), ét barn c3 uden kuld: eneforælderfamilie
--   fm-c   ingen ægteskaber, ét barn c4: eneforælderfamilie
--   fm-d   ét ægteskab (familie-valg); c5 har et godkendt par, c6 har intet
--   fm-f   som fm-a-barn c1 igen (barn_konflikt)
--   fm-u   hovedperson uden identitet (ingen S5)
--   fm-v   ét ægteskab UDEN familie-valg
--   fm-n   ét ægteskab med disposition nn (ingen familie); c12 hører i eneforælderfamilien (B37l)
--   fm-pp  hovedpersonen er en prod-person (bindes i testen); fm-qq barnet c8 er en prod-person; fm-rr ægtefællen er en prod-person (B37m)
--   fm-m   g. 1° m. N.N. (disposition nn), g. 2° m. Anna (familie); barnet c16: eneforælderfamilien, ikke Annas (B37q)
--   fm-w   g. 1° m. Una (status unresolved, ingen disposition), g. 2° m. Vera (familie); barnet c17: eneforælderfamilien (ikke-afvist tæller, B37r)
--   fm-p   ét ægteskab (familie-valg); ægtefællen bindes i testen til en offentlig prod-person (12b: udskyd_partner)
--   fm-g   eneforælder med to børn c14, c15 (genkørsel med anden børnemængde, B37n)
--   fm-l   som bogen: ét langt afsnit med tre kulds henvisninger i samme klausul; c18, c19 hører til kuld II (»2 børn«: sex er null, section er »II«)
--   fm-s   »Søn:« står først i sin klausul, så spændet begynder med mellemrummet mellem klausulerne (eksportens mønster); barnet c20
--   Par-spændet er i alle poster et ægte udsnit af klausulen, målt i forekomstens tekst (pf_spaend, person-fixture.sql).
--   fm-b har desuden barnet c9 med kuld II; fm-a's c2 har kuld III (B37l: kuld bruges ikke til at vælge familie)
CREATE FUNCTION pg_temp.fm_extra() RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(ARRAY[
    '{"key":"fm-c1","interps":[["person.birth","f. 1730"]],"gate":"ny_person"}'::jsonb,
    '{"key":"fm-c2","interps":[["person.birth","f. 1731"]],"gate":"ny_person"}',
    '{"key":"fm-c3","interps":[["person.birth","f. 1732"]],"gate":"ny_person"}',
    '{"key":"fm-c4","interps":[["person.birth","f. 1733"]],"gate":"ny_person"}',
    '{"key":"fm-c5","interps":[["person.birth","f. 1734"]],"gate":"ny_person"}',
    '{"key":"fm-c6","interps":[["person.birth","f. 1735"]],"gate":"ny_person"}',
    '{"key":"fm-c7","interps":[["person.birth","f. 1736"]],"gate":"ny_person"}',
    '{"key":"fm-c8","interps":[["person.birth","f. 1737"]],"gate":"ny_person"}',
    '{"key":"fm-c9","interps":[["person.birth","f. 1738"]],"gate":"ny_person"}',
    '{"key":"fm-c12","interps":[["person.birth","f. 1739"]],"gate":"ny_person"}',
    '{"key":"fm-c14","interps":[["person.birth","f. 1740"]],"gate":"ny_person"}',
    '{"key":"fm-c15","interps":[["person.birth","f. 1741"]],"gate":"ny_person"}',
    '{"key":"fm-c16","interps":[["person.birth","f. 1742"]],"gate":"ny_person"}',
    '{"key":"fm-c17","interps":[["person.birth","f. 1743"]],"gate":"ny_person"}',
    '{"key":"fm-c18","interps":[["person.birth","f. 1744"]],"gate":"ny_person"}',
    '{"key":"fm-c19","interps":[["person.birth","f. 1745"]],"gate":"ny_person"}',
    '{"key":"fm-c20","interps":[["person.birth","f. 1746"]],"gate":"ny_person"}',
    '{"key":"fm-l","text":"Lo Timmerdug, f. 1700. Boede i Nordby og siden i Vesterby. Af 1. kuld: 3 døtre: femte slægtled, I, nr. 1–3. Af 2. kuld: 2 børn: femte (tolvte) slægtled, II, nr. 4–5. Af 3. kuld: Søn: femte slægtled, III, nr. 6. Boet blev delt i Nordby.",
      "klausuler":["Lo Timmerdug, f. 1700.","Boede i Nordby og siden i Vesterby. Af 1. kuld: 3 døtre: femte slægtled, I, nr. 1–3. Af 2. kuld: 2 børn: femte (tolvte) slægtled, II, nr. 4–5. Af 3. kuld: Søn: femte slægtled, III, nr. 6.","Boet blev delt i Nordby."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "par":[{"barn":"fm-c18","klausul":1,"udsnit":"2 børn: femte (tolvte) slægtled, II, nr. 4–5","kuld":"II"},
             {"barn":"fm-c19","klausul":1,"udsnit":"2 børn: femte (tolvte) slægtled, II, nr. 4–5","kuld":"II"}]}',
    '{"key":"fm-s","text":"Siv Malurthøj, f. 1700. Søn: femte slægtled, nr. 7. Boede i Sønderby.",
      "klausuler":["Siv Malurthøj, f. 1700.","Søn: femte slægtled, nr. 7. Boede i Sønderby."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "par":[{"barn":"fm-c20","klausul":1,"udsnit":" Søn: femte slægtled, nr. 7"}]}',
    '{"key":"fm-a","text":"Spire Malurthøj, f. 1700. g. m. Anna Alfa, f. 1702. Børn: to børn.",
      "klausuler":["Spire Malurthøj, f. 1700.","g. m. Anna Alfa, f. 1702.","Børn: to børn."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Anna Alfa, f. 1702.","navn":"Anna Alfa","aar":"f. 1702","gate":"ny_person","disp":{"valg":"familie"}}],
      "par":[{"barn":"fm-c1","klausul":2,"ref":"2 børn","konfidens":"sikker"},
             {"barn":"fm-c2","klausul":2,"ref":"2 børn","konfidens":"sandsynlig","kuld":"III"}]}',
    '{"key":"fm-b","text":"Revle Timmerdug, f. 1700. g. 1° m. Bo Beta, f. 1704. g. 2° m. Cai Cee, f. 1706. Søn: Ole.",
      "klausuler":["Revle Timmerdug, f. 1700.","g. 1° m. Bo Beta, f. 1704.","g. 2° m. Cai Cee, f. 1706.","Søn: Ole."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. 1° m. Bo Beta, f. 1704.","navn":"Bo Beta","aar":"f. 1704","gate":"ny_person","disp":{"valg":"familie"}},
             {"klausul":2,"raw":"g. 2° m. Cai Cee, f. 1706.","navn":"Cai Cee","aar":"f. 1706","gate":"ny_person","disp":{"valg":"familie"}}],
      "par":[{"barn":"fm-c3","klausul":3,"ref":"Søn"},{"barn":"fm-c9","klausul":3,"ref":"Søn","kuld":"II"}]}',
    '{"key":"fm-c","text":"Pil Malurthøj, f. 1700. Datter: Una.","klausuler":["Pil Malurthøj, f. 1700.","Datter: Una."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "par":[{"barn":"fm-c4","klausul":1,"ref":"Datter"}]}',
    '{"key":"fm-d","text":"Dan Timmerdug, f. 1700. g. m. Ida Iris, f. 1701. Børn: to børn.",
      "klausuler":["Dan Timmerdug, f. 1700.","g. m. Ida Iris, f. 1701.","Børn: to børn."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Ida Iris, f. 1701.","navn":"Ida Iris","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}],
      "par":[{"barn":"fm-c5","klausul":2,"ref":"2 børn"}]}',
    '{"key":"fm-f","text":"Vind Timmerdug, f. 1700. Søn: Ole igen.","klausuler":["Vind Timmerdug, f. 1700.","Søn: Ole igen."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "par":[{"barn":"fm-c1","klausul":1,"ref":"Søn"}]}',
    '{"key":"fm-n","text":"Nis Timmerdug, f. 1700. g. m. N.N. Søn: Mads.","klausuler":["Nis Timmerdug, f. 1700.","g. m. N.N.","Søn: Mads."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. N.N.","navn":"N.N.","gate":"ny_person","disp":{"valg":"disposition","grund":"nn"}}],
      "par":[{"barn":"fm-c12","klausul":2,"ref":"Søn"}]}',
    '{"key":"fm-pp","text":"Pia Malurthøj, f. 1700. Søn: Per.","klausuler":["Pia Malurthøj, f. 1700.","Søn: Per."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person","par":[{"barn":"fm-c7","klausul":1,"ref":"Søn"}]}',
    '{"key":"fm-qq","text":"Quist Malurthøj, f. 1700. Søn: Poul.","klausuler":["Quist Malurthøj, f. 1700.","Søn: Poul."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person","par":[{"barn":"fm-c8","klausul":1,"ref":"Søn"}]}',
    '{"key":"fm-rr","text":"Rolf Timmerdug, f. 1700. g. m. Rut Rho, f. 1701.","klausuler":["Rolf Timmerdug, f. 1700.","g. m. Rut Rho, f. 1701."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Rut Rho, f. 1701.","navn":"Rut Rho","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"fm-g","text":"Gro Malurthøj, f. 1700. Børn: to børn.","klausuler":["Gro Malurthøj, f. 1700.","Børn: to børn."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "par":[{"barn":"fm-c14","klausul":1,"ref":"2 børn"},{"barn":"fm-c15","klausul":1,"ref":"2 børn"}]}',
    '{"key":"fm-m","text":"Mia Timmerdug, f. 1700. g. 1° m. N.N. g. 2° m. Anna Mu, f. 1702. Søn: Mik.",
      "klausuler":["Mia Timmerdug, f. 1700.","g. 1° m. N.N.","g. 2° m. Anna Mu, f. 1702.","Søn: Mik."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. 1° m. N.N.","navn":"N.N.","gate":"ny_person","disp":{"valg":"disposition","grund":"nn"}},
             {"klausul":2,"raw":"g. 2° m. Anna Mu, f. 1702.","navn":"Anna Mu","aar":"f. 1702","gate":"ny_person","disp":{"valg":"familie"}}],
      "par":[{"barn":"fm-c16","klausul":3,"ref":"Søn"}]}',
    '{"key":"fm-w","text":"Wal Timmerdug, f. 1700. g. 1° m. Una Uvis. g. 2° m. Vera Vik, f. 1702. Søn: Wim.",
      "klausuler":["Wal Timmerdug, f. 1700.","g. 1° m. Una Uvis.","g. 2° m. Vera Vik, f. 1702.","Søn: Wim."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. 1° m. Una Uvis.","navn":"Una Uvis","gate":"ny_person","status":"unresolved"},
             {"klausul":2,"raw":"g. 2° m. Vera Vik, f. 1702.","navn":"Vera Vik","aar":"f. 1702","gate":"ny_person","disp":{"valg":"familie"}}],
      "par":[{"barn":"fm-c17","klausul":3,"ref":"Søn"}]}',
    '{"key":"fm-p","text":"Pol Timmerdug, f. 1700. g. m. Pia Pil, f. 1701.","klausuler":["Pol Timmerdug, f. 1700.","g. m. Pia Pil, f. 1701."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Pia Pil, f. 1701.","navn":"Pia Pil","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"fm-u","text":"Uri Timmerdug, f. 1700.","klausuler":["Uri Timmerdug, f. 1700."],"interps":[["person.birth","f. 1700"]]}',
    '{"key":"fm-v","text":"Vis Timmerdug, f. 1700. g. m. Eva Epsilon, f. 1701.","klausuler":["Vis Timmerdug, f. 1700.","g. m. Eva Epsilon, f. 1701."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Eva Epsilon, f. 1701.","navn":"Eva Epsilon","aar":"f. 1701","gate":"ny_person"}]}']::jsonb[])
$$;

-- Elementnøglen (B37b): family_create:<sha256-hex af '<record_key>:<ordinal>'>.
CREATE FUNCTION pg_temp.fm_element(p_payload jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'family_create:'||encode(sha256(convert_to((p_payload->>'record_key')||':'||(p_payload->>'ordinal'),'UTF8')),'hex')
$$;

-- Payloaden til family_create (B37a, B37d): persona-nøgler, ingen person-id'er og ingen bogtekst. p_born er postnøgler; p_spouse er
-- ægtefælle-pseudoposten ('fm-a#1') eller NULL; boerneklausulen er et udsnit af forælderens klausul med indeks p_klausul (nul-baseret), jf. pf_spaend.
CREATE FUNCTION pg_temp.fm_payload(p_s jsonb,p_forelder text,p_ordinal integer,p_born text[] DEFAULT '{}',p_klausul integer DEFAULT NULL,
  p_spouse text DEFAULT NULL,p_udsnit text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_obs uuid;
BEGIN
  IF cardinality(p_born)>0 THEN
    v_obs:=(p_s#>>ARRAY['records',p_forelder,'clauses',p_klausul::text])::uuid;
  END IF;
  RETURN jsonb_build_object('source_id',-990061,'record_key',p_s#>>ARRAY['records',p_forelder,'key'],'ordinal',p_ordinal,
    'foraelder_persona_key',p_s#>>ARRAY['records',p_forelder,'persona_key'],
    'aegtefaelle_persona_key',CASE WHEN p_spouse IS NULL THEN NULL ELSE p_s#>>ARRAY['records',p_spouse,'persona_key'] END,
    'vielse_noegle',CASE WHEN p_ordinal>0 THEN p_s#>>ARRAY['records',p_spouse,'noegle'] END,
    'born',coalesce((SELECT jsonb_agg(jsonb_build_object('record_key',p_s#>>ARRAY['records',b,'key'],
                       'persona_key',p_s#>>ARRAY['records',b,'persona_key']) ORDER BY p_s#>>ARRAY['records',b,'key']) FROM unnest(p_born) b),'[]'::jsonb),
    'boerneklausul',CASE WHEN v_obs IS NULL THEN NULL ELSE
       (SELECT jsonb_build_object('occurrence_key',oc.occurrence_key)||pg_temp.pf_spaend(v_obs,p_udsnit)
          FROM private.source_observation o JOIN private.source_record_occurrence oc ON oc.id=o.occurrence_id WHERE o.id=v_obs) END);
END $$;

-- Én batch under importen med ét family_create-element pr. payload. Ved en forventet fejl ruller undertransaktionen alt tilbage.
-- Returnerer {kvitteringer, finalize, batch}.
CREATE FUNCTION pg_temp.fm_koer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('fm-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('fm-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_kvit jsonb; v_g integer; v_fin jsonb; v_el text;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_element,pg_temp.fm_element(v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'family_create',v_antal),v_elements);
    v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_el:=coalesce(p_element,pg_temp.fm_element(v_payload));
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_family_create(v_batch,v_el,coalesce(p_aendret,v_payload));
      END LOOP;
      v_res:=v_res||jsonb_build_array(v_kvit);
    END LOOP;
    v_fin:=public.red_finalize_import_batch(v_batch);
    v_res:=jsonb_build_object('kvitteringer',v_res,'finalize',v_fin,'batch',v_batch);
  EXCEPTION WHEN OTHERS THEN
    IF p_forventet_fejl IS NULL THEN RAISE; END IF;
    v_fejl:=SQLERRM;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl THEN
    RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_forventet_fejl;
  END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;

-- Familien et element har skrevet (skrivelisten): id eller NULL.
CREATE FUNCTION pg_temp.fm_familie(p_import uuid,p_element text) RETURNS bigint LANGUAGE sql AS $$
  SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w
   WHERE w.import_id=p_import AND w.tabel='family' AND w.op='INSERT' AND w.element_id=p_element ORDER BY w.seq LIMIT 1
$$;

-- ---------------------------------------------------------------------------------------------------------------------
-- Task 12b: element 2 (familie-accept) og element 3 (family_marriage).

-- Marriage-forslagene er skrevet i person-fixturens setup-batch; familie-accept kræver, at de står i en S3-batch fra godkendelsen
-- (B32). Testen flytter forslagenes skriveliste-rækker til godkendelsens S3-batch (replika-rolle kun i denne sætning), som S3 ville have skrevet dem.
CREATE FUNCTION pg_temp.fm_s3_flyt(p_s jsonb) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  SET LOCAL session_replication_role=replica;
  UPDATE private.creation_import_write w SET batch_id=(p_s#>>'{s3,batch_id}')::uuid
   WHERE w.import_id=(p_s->>'import')::uuid AND w.tabel='private.interpretation' AND w.op='INSERT'
     AND (w.pk->>'id')::uuid IN (SELECT id FROM private.interpretation WHERE predicate='relation.marriage');
  SET LOCAL session_replication_role=origin;
END $$;

-- Familie-accept (element 2) for pseudoposten p_vielse ('fm-a#1') med familien fra element 1 (p_family_payload).
CREATE FUNCTION pg_temp.fm_accept(p_s jsonb,p_tryk text,p_vielse text,p_family_payload jsonb,p_forventet_fejl text DEFAULT NULL,
  p_gange integer DEFAULT 1) RETURNS jsonb LANGUAGE sql AS $$
  SELECT pg_temp.accept_koer((p_s->>'import')::uuid,p_tryk,jsonb_build_array(
    pg_temp.accept_payload(jsonb_build_object('id',p_s->'records'->p_vielse->>'interpretation_id'),'familie-accept-v1',p_s->>'pakke',pg_temp.fm_element(p_family_payload))),
    p_forventet_fejl,p_gange=>p_gange)
$$;

-- Elementnøglen for family_marriage (B37h): samme hex som family_create-elementet.
CREATE FUNCTION pg_temp.fm_velement(p_payload jsonb) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT 'family_marriage:'||substr(pg_temp.fm_element(p_payload),length('family_create:')+1)
$$;

-- Payloaden til family_marriage (seks nøgler, ingen person-id'er og ingen bogtekst).
CREATE FUNCTION pg_temp.fm_vpayload(p_s jsonb,p_forelder text,p_ordinal integer,p_spouse text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('source_id',-990061,'record_key',p_s#>>ARRAY['records',p_forelder,'key'],'ordinal',p_ordinal,
    'foraelder_persona_key',p_s#>>ARRAY['records',p_forelder,'persona_key'],
    'aegtefaelle_persona_key',p_s#>>ARRAY['records',p_spouse,'persona_key'],
    'vielse_noegle',p_s#>>ARRAY['records',p_spouse,'noegle'])
$$;

-- Én batch med ét family_marriage-element pr. payload (som fm_koer). Returnerer {kvitteringer, finalize, batch}.
CREATE FUNCTION pg_temp.fm_vkoer(p_import uuid,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('fm-vkoer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('fm-vpreview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_kvit jsonb; v_g integer; v_fin jsonb; v_el text;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_element,pg_temp.fm_velement(v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,'family_marriage',v_antal),v_elements);
    v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_el:=coalesce(p_element,pg_temp.fm_velement(v_payload));
      FOR v_g IN 1..p_gange LOOP
        v_kvit:=public.red_apply_reimport_family_marriage(v_batch,v_el,coalesce(p_aendret,v_payload));
      END LOOP;
      v_res:=v_res||jsonb_build_array(v_kvit);
    END LOOP;
    v_fin:=public.red_finalize_import_batch(v_batch);
    v_res:=jsonb_build_object('kvitteringer',v_res,'finalize',v_fin,'batch',v_batch);
  EXCEPTION WHEN OTHERS THEN
    IF p_forventet_fejl IS NULL THEN RAISE; END IF;
    v_fejl:=SQLERRM;
  END;
  IF v_fejl IS DISTINCT FROM p_forventet_fejl THEN
    RAISE EXCEPTION 'TEST_FAILED: % fik %, forventede %',p_tryk,v_fejl,p_forventet_fejl;
  END IF;
  IF p_forventet_fejl IS NOT NULL THEN RAISE NOTICE 'OK %',p_tryk; END IF;
  RETURN v_res;
END $$;
