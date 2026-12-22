-- Opdigtet 7b L1b-fixture til gruppen aegtefaelle (Task 11, S6: spouse_name og spouse_create, dispositioner og dækningsgaten).
-- Indlæses efter rygrad-fixture.sql, hjaelpere.sql, person-fixture.sql og fakta-fixture.sql. Posterne kommer som p_extra til
-- pf_scenarie; deres klausuler, ægteskabsfortolkninger og ægtefælle-personas skrives i setup-batchen (pf_post), så de står på
-- importens skriveliste, som S2b/S3 ville gøre. Ægtefællens persona står i scenariets records som pseudo-posten '<nøgle>#<i>'.
--
-- Poster (nøgle: formål). Alle hovedpersoner er ny_person, medmindre andet er sagt (S5 opretter dem med fk_personer):
--   ag-a   to ægteskaber, begge ægtefæller ny_person med fødselsår (hovedflowet, S7a, replay og drift)
--   ag-b   ægtefællens navn indeholder en titel (»Greve Ib Iota«)
--   ag-c   ægtefællen er NN: aegteskabsdisposition nn, ingen identitetsrække
--   ag-d   hovedposten oprettes ikke (hovedpostdisposition ikke_oprettet); ægteskabet har intet andet
--   ag-g   grøn: ét ægteskab, ægtefællen ny_person (kører spouse_create bagefter)
--   ag-m   B13: to ægteskaber, kun det første dækkes
--   ag-k   køpost: ét ægteskab uden andet, en udskudt partner (Task 4) skrives af testen
--   ag-l   led B: ægtefællen bindes bagefter til en anden posts person
--   ag-p   hovedpersonen er bundet til en offentlig person (ikke importens egen); ægtefællen ny_person
--   ag-q   hovedpersonen har ingen identitet; ægtefællen ny_person
--   ag-s   ægtefælle uden sikker oprettelsesgate i kort-sagen: ny_person, fødselsår 1850 (over profilens grænse 1800)
CREATE FUNCTION pg_temp.ag_extra(p_former jsonb DEFAULT '[]'::jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_res jsonb; v_f jsonb; v_i integer:=0;
BEGIN
  v_res:=to_jsonb(ARRAY[
    '{"key":"ag-a","text":"Spire Malurthøj, f. 1700. g. 1° m. Anna Alfa, f. 1702. g. 2° m. Bo Beta, f. 1704.",
      "klausuler":["Spire Malurthøj, f. 1700.","g. 1° m. Anna Alfa, f. 1702.","g. 2° m. Bo Beta, f. 1704."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. 1° m. Anna Alfa, f. 1702.","navn":"Anna Alfa","aar":"f. 1702","gate":"ny_person","disp":{"valg":"familie"}},
             {"klausul":2,"raw":"g. 2° m. Bo Beta, f. 1704.","navn":"Bo Beta","aar":"f. 1704","gate":"ny_person","disp":{"valg":"familie"}}]}'::jsonb,
    '{"key":"ag-b","text":"Rim Malurthøj, f. 1701. g. m. Greve Ib Iota, f. 1700.",
      "klausuler":["Rim Malurthøj, f. 1701.","g. m. Greve Ib Iota, f. 1700."],
      "interps":[["person.birth","f. 1701"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Greve Ib Iota, f. 1700.","navn":"Greve Ib Iota","aar":"f. 1700","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"ag-c","text":"Pyre Malurthøj, f. 1702. g. m. NN.",
      "klausuler":["Pyre Malurthøj, f. 1702.","g. m. NN."],
      "interps":[["person.birth","f. 1702"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. NN.","navn":"NN","disp":{"valg":"disposition","grund":"nn"}}]}',
    '{"key":"ag-d","text":"Dis Malurthøj. g. m. Eva Epsilon.",
      "klausuler":["Dis Malurthøj.","g. m. Eva Epsilon."],"hdisp":{"grund":"ikke_oprettet"},
      "aeg":[{"klausul":1,"raw":"g. m. Eva Epsilon.","navn":"Eva Epsilon"}]}',
    '{"key":"ag-g","text":"Vind Timmerdug, f. 1700. g. m. Fie Fi, f. 1703.",
      "klausuler":["Vind Timmerdug, f. 1700.","g. m. Fie Fi, f. 1703."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Fie Fi, f. 1703.","navn":"Fie Fi","aar":"f. 1703","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"ag-m","text":"Revle Timmerdug, f. 1700. g. 1° m. Gro Gamma, f. 1701. g. 2° m. Hans Hotel, f. 1702.",
      "klausuler":["Revle Timmerdug, f. 1700.","g. 1° m. Gro Gamma, f. 1701.","g. 2° m. Hans Hotel, f. 1702."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. 1° m. Gro Gamma, f. 1701.","navn":"Gro Gamma","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}},
             {"klausul":2,"raw":"g. 2° m. Hans Hotel, f. 1702.","navn":"Hans Hotel","aar":"f. 1702"}]}',
    '{"key":"ag-k","text":"Dan Timmerdug, f. 1700. g. m. Ida Iris, f. 1701.",
      "klausuler":["Dan Timmerdug, f. 1700.","g. m. Ida Iris, f. 1701."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Ida Iris, f. 1701.","navn":"Ida Iris","aar":"f. 1701"}]}',
    -- led B: ægtefællens egen hovedpost (ag-lk, klynge_eget); ægtefællen i ag-l er medlem af samme klynge (identity_rule binder).
    '{"key":"ag-lk","text":"Kim Kappa, f. 1700.","interps":[["person.birth","f. 1700"]],"gate":"klynge_eget"}',
    '{"key":"ag-l","text":"Ole Timmerdug, f. 1700. g. m. Kim Kappa, f. 1700.",
      "klausuler":["Ole Timmerdug, f. 1700.","g. m. Kim Kappa, f. 1700."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Kim Kappa, f. 1700.","navn":"Kim Kappa","aar":"f. 1700","gate":"klynge","klynge_post":"ag-lk","disp":{"valg":"familie"}}]}',
    '{"key":"ag-p","text":"Lis Timmerdug, f. 1700. g. m. Mo Mu, f. 1701.",
      "klausuler":["Lis Timmerdug, f. 1700.","g. m. Mo Mu, f. 1701."],
      "interps":[["person.birth","f. 1700"]],
      "aeg":[{"klausul":1,"raw":"g. m. Mo Mu, f. 1701.","navn":"Mo Mu","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"ag-q","text":"Nis Timmerdug, f. 1700. g. m. Pia Pi, f. 1701.",
      "klausuler":["Nis Timmerdug, f. 1700.","g. m. Pia Pi, f. 1701."],
      "interps":[["person.birth","f. 1700"]],
      "aeg":[{"klausul":1,"raw":"g. m. Pia Pi, f. 1701.","navn":"Pia Pi","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    '{"key":"ag-s","text":"Ravn Timmerdug, f. 1700. g. m. Sol Sigma, f. 1850.",
      "klausuler":["Ravn Timmerdug, f. 1700.","g. m. Sol Sigma, f. 1850."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Sol Sigma, f. 1850.","navn":"Sol Sigma","aar":"f. 1850","gate":"ny_person","disp":{"valg":"familie"}}]}',
    -- B36f: ét ægteskab midt i klausulen efter ». – « (som S1 giver det): klausulen starter ikke med markøren.
    '{"key":"ag-o","text":"Orm Timmerdug, f. 1700. – Gift m. Ria Ro, f. 1701.",
      "klausuler":["Orm Timmerdug, f. 1700. – Gift m. Ria Ro, f. 1701."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":0,"raw":"Gift m. Ria Ro, f. 1701.","navn":"Ria Ro","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    -- B36f: to ægteskaber i én klausul (ingen splitning ved ». – «), kun det første har et S3-forslag.
    '{"key":"ag-n","text":"Rolf Timmerdug, f. 1700. – Gift 1° m. Xan Xi, f. 1701. – Gift 2° m. Yan Yo, f. 1702.",
      "klausuler":["Rolf Timmerdug, f. 1700.","– Gift 1° m. Xan Xi, f. 1701. – Gift 2° m. Yan Yo, f. 1702."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"Gift 1° m. Xan Xi, f. 1701.","navn":"Xan Xi","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    -- B36f: klausulen er præcis det, S1's segmenter giver på denne opdigtede tekst med profilen daa-2018-20-r2-v1 (clause-rules-
    -- 2018-20-r2-v1): ÉN klausul med to ægteskaber (kørt med t11-tmp/segment_demo.py). S3 fandt kun det første (to markører, ét forslag).
    '{"key":"ag-r","text":"Spire Malurthøj, f. 1700, købmand i Lima. – Gift 1° 1721 med Anna Alfa. – Gift 2° 1730 med Bo Beta.",
      "klausuler":["Spire Malurthøj, f. 1700, købmand i Lima. – Gift 1° 1721 med Anna Alfa. – Gift 2° 1730 med Bo Beta."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":0,"raw":"Gift 1° 1721 med Anna Alfa.","navn":"Anna Alfa","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}}]}',
    -- Minor 8: en post uden accepteret ankring (og uden placering) skal stå som hul på hovedposten i gaten.
    '{"key":"ag-ua","ankring":"ingen","plac":"ingen","text":"Uro Timmerdug, f. 1700."}',
    -- N2: som ag-ua, men redaktøren har bevidst valgt ikke at oprette hovedposten (disposition ikke_oprettet): klausuler-hullet er lukket.
    '{"key":"ag-uo","ankring":"ingen","plac":"ingen","text":"Ulf Timmerdug, f. 1700.","hdisp":{"grund":"ikke_oprettet"}}',
    -- C-I6: en ankret post helt uden S1-klausuler (clause_evidence sprunget), men med et ægteskab i helposten: fail-closed hul (art klausuler).
    '{"key":"ag-nk","text":"Nok Timmerdug, f. 1700. g. m. Eva El, f. 1701."}',
    -- B36h: familievalget for en vielse, men ægtefællen oprettes aldrig (ingen identitetsrække): hul.
    '{"key":"ag-h","text":"Ibe Timmerdug, f. 1700. g. m. Lis Lu, f. 1701.",
      "klausuler":["Ibe Timmerdug, f. 1700.","g. m. Lis Lu, f. 1701."],
      "aeg":[{"klausul":1,"raw":"g. m. Lis Lu, f. 1701.","navn":"Lis Lu","aar":"f. 1701","disp":{"valg":"familie"}}]}',
    -- B36g: klausuldisposition uden forslag (S3 overså ægteskabet): daekker 1 lukker det; ag-j har daekker 3 over antallet (tæller ikke).
    '{"key":"ag-i","text":"Ulf Timmerdug, f. 1700. – Gift m. Zed Zo.",
      "klausuler":["Ulf Timmerdug, f. 1700. – Gift m. Zed Zo."],"kdisp":{"valg":"klausul","grund":"overset_godkendt","daekker":1}}',
    '{"key":"ag-j","text":"Vil Timmerdug, f. 1700. – Gift m. Zeb Zu.",
      "klausuler":["Vil Timmerdug, f. 1700. – Gift m. Zeb Zu."],"kdisp":{"valg":"klausul","grund":"overset_godkendt","daekker":3}}',
    -- B36j: som ag-m (to markører, to forslag, kun det første dækket) med en klausuldisposition daekker 1: loftet er 0 (begge
    -- markører har et ikke-afvist forslag), så dispositionen lukker intet; efter afvisning af det andet forslag er loftet 1.
    '{"key":"ag-mk","text":"Mia Timmerdug, f. 1700. g. 1° m. Ola Ol, f. 1701. g. 2° m. Pia Po, f. 1702.",
      "klausuler":["Mia Timmerdug, f. 1700.","g. 1° m. Ola Ol, f. 1701.","g. 2° m. Pia Po, f. 1702."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person","kdisp":{"valg":"klausul","grund":"overset_godkendt","daekker":1},
      "aeg":[{"klausul":1,"raw":"g. 1° m. Ola Ol, f. 1701.","navn":"Ola Ol","aar":"f. 1701","gate":"ny_person","disp":{"valg":"familie"}},
             {"klausul":2,"raw":"g. 2° m. Pia Po, f. 1702.","navn":"Pia Po","aar":"f. 1702"}]}',
    -- B36j: to forekomster af samme record, hver med en markør uden forslag; klausuldispositionen (nøglen = første forekomst)
    -- lukker kun den forekomsts frie markører, selv med daekker 5.
    '{"key":"ag-oc","text":"Ove Timmerdug, f. 1700. – Gift m. Rut Ro.","occ2":"Gift m. Siv Si.",
      "klausuler":["Ove Timmerdug, f. 1700. – Gift m. Rut Ro."],"kdisp":{"valg":"klausul","grund":"overset_godkendt","daekker":5}}',
    -- B36g: en prod-hovedpost dækker ikke sine ægteskaber (hovedpostdisposition prod_person).
    '{"key":"ag-u","text":"Gus Timmerdug, f. 1700. g. m. Eli El, f. 1701.",
      "klausuler":["Gus Timmerdug, f. 1700.","g. m. Eli El, f. 1701."],"hdisp":{"grund":"prod_person"},
      "aeg":[{"klausul":1,"raw":"g. m. Eli El, f. 1701.","navn":"Eli El","aar":"f. 1701"}]}',
    -- B36b: kort-grundlag for en ægtefælle født 1850 (over grænsen 1800): ok = rigtigt dødskort, forkert = forældet.
    '{"key":"ag-v","text":"Kai Timmerdug, f. 1700. g. m. Sol Sa, f. 1850.",
      "klausuler":["Kai Timmerdug, f. 1700.","g. m. Sol Sa, f. 1850."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Sol Sa, f. 1850.","navn":"Sol Sa","aar":"f. 1850","gate":"ny_person","kort":"ok","disp":{"valg":"familie"}}]}',
    '{"key":"ag-w","text":"Lau Timmerdug, f. 1700. g. m. Sam Su, f. 1850.",
      "klausuler":["Lau Timmerdug, f. 1700.","g. m. Sam Su, f. 1850."],
      "interps":[["person.birth","f. 1700"]],"gate":"ny_person",
      "aeg":[{"klausul":1,"raw":"g. m. Sam Su, f. 1850.","navn":"Sam Su","aar":"f. 1850","gate":"ny_person","kort":"forkert","disp":{"valg":"familie"}}]}']::jsonb[]);
  -- Én post pr. form i relation-book-ordinal.json: hovedpostens første klausul + formen som anden klausul, uden ægteskabsforslag.
  -- Den tomme form kan ikke stå som klausul og springes over (testes direkte mod private.aegteskab_markoerer).
  FOR v_f IN SELECT value FROM jsonb_array_elements(p_former) LOOP
    v_i:=v_i+1;
    CONTINUE WHEN btrim(v_f->>'raw')='';
    v_res:=v_res||jsonb_build_array(jsonb_build_object('key','ag-f'||v_i,'text','Pyre Malurthøj, f. 1700. '||(v_f->>'raw'),
      'klausuler',jsonb_build_array('Pyre Malurthøj, f. 1700.',v_f->>'raw'),'interps',jsonb_build_array(jsonb_build_array('person.birth','f. 1700'))));
  END LOOP;
  RETURN v_res;
END $$;

-- Payloaden til spouse_create for en ægtefælle-pseudopost (s.records.<nøgle>#<i>). Hovedpersonens persona_key afledes af posten.
CREATE FUNCTION pg_temp.ag_create(p_s jsonb,p_key text,p_doeds jsonb DEFAULT '{"basis":"regel"}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('source_id',-990061,'source_persona_id',p_s#>>ARRAY['records',p_key,'persona'],
    'principal_persona_key',p_s#>>ARRAY['records',split_part(p_key,'#',1),'persona_key'],'doedsgrundlag',p_doeds)
$$;

-- Payloaden til spouse_name: mentionens observation og span (ingen bogtekst).
CREATE FUNCTION pg_temp.ag_name(p_s jsonb,p_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('persona_key',p_s#>>ARRAY['records',p_key,'persona_key'],'observation_id',m.observation_id,
    'name_from',m.char_from,'name_to',m.char_to)
  FROM private.source_persona_mention pm JOIN private.source_mention m ON m.id=pm.mention_id
   WHERE pm.persona_id=(p_s#>>ARRAY['records',p_key,'persona'])::uuid AND pm.mention_role='spouse'
$$;

-- Elementnøglen: spouse-create:<persona_key> / spouse-name:<persona_key>.
CREATE FUNCTION pg_temp.ag_element(p_klasse text,p_payload jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT replace(p_klasse,'_','-')||':'||coalesce(p_payload->>'persona_key',
    (SELECT persona_key FROM private.source_persona WHERE id=(p_payload->>'source_persona_id')::uuid))
$$;

-- Én batch under importen med ét element pr. payload (som kn_koer). p_klasse: 'spouse_create' | 'spouse_name'. Ved en forventet
-- fejl ruller undertransaktionen alt tilbage. Returnerer {kvitteringer, finalize, batch}.
CREATE FUNCTION pg_temp.ag_koer(p_import uuid,p_klasse text,p_tryk text,p_payloads jsonb,p_forventet_fejl text DEFAULT NULL,
  p_aendret jsonb DEFAULT NULL,p_gange integer DEFAULT 1,p_uden_import boolean DEFAULT false,p_element text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_antal integer:=jsonb_array_length(p_payloads); v_elements jsonb:='{}'; v_manifest text:=pg_temp.rygrad_sha('ag-koer:'||p_tryk);
  v_preview text:=pg_temp.rygrad_sha('ag-preview:'||p_tryk); v_batch uuid; v_auth uuid; v_res jsonb:='[]'; v_fejl text;
  v_payload jsonb; v_i integer:=0; v_kvit jsonb; v_g integer; v_fin jsonb; v_el text;
BEGIN
  FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
    v_elements:=v_elements||jsonb_build_object(coalesce(p_element,pg_temp.ag_element(p_klasse,v_payload)),v_payload);
  END LOOP;
  BEGIN
    v_auth:=pg_temp.rygrad_autoriser(v_manifest,v_preview,
      jsonb_build_object('person_creates',0,'source_evidence',0,p_klasse,v_antal),v_elements);
    IF p_uden_import THEN
      v_batch:=public.red_begin_reimport(v_auth,v_manifest,v_preview);
    ELSE
      v_batch:=public.red_begin_import_batch(p_import,v_auth,v_manifest,v_preview);
    END IF;
    FOR v_payload IN SELECT value FROM jsonb_array_elements(p_payloads) LOOP
      v_i:=v_i+1;
      v_el:=coalesce(p_element,pg_temp.ag_element(p_klasse,v_payload));
      PERFORM set_config('app.creation_import_element',p_klasse||':'||pg_temp.rygrad_sha(p_tryk||v_i),true);
      FOR v_g IN 1..p_gange LOOP
        IF p_klasse='spouse_create' THEN
          v_kvit:=public.red_apply_reimport_spouse_create(v_batch,v_el,coalesce(p_aendret,v_payload));
        ELSE
          v_kvit:=public.red_apply_reimport_spouse_name(v_batch,v_el,coalesce(p_aendret,v_payload));
        END IF;
      END LOOP;
      v_res:=v_res||jsonb_build_array(v_kvit);
    END LOOP;
    IF p_uden_import THEN
      v_fin:=public.red_finalize_reimport(v_batch);
    ELSE
      v_fin:=public.red_finalize_import_batch(v_batch);
    END IF;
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

-- En ægtefælles gældende person.name-fortolkning (kun spouse_name skriver dem).
CREATE FUNCTION pg_temp.ag_navn(p_s jsonb,p_key text) RETURNS private.interpretation_current LANGUAGE sql AS $$
  SELECT i FROM private.interpretation_current i
   WHERE i.source_persona_id=(p_s#>>ARRAY['records',p_key,'persona'])::uuid AND i.predicate='person.name'
$$;

-- Dækningsrækken for en post og art (NULL, hvis rækken ikke findes).
CREATE FUNCTION pg_temp.ag_daekning(p_import uuid,p_post text,p_art text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT to_jsonb(d) FROM private.import_daekning(p_import) d WHERE d.record_key=p_post AND d.art=p_art
$$;
