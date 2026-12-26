-- Én opdigtet import med alle de nye former: fire slægtled, to vielser med hver sit barn, samme mand i to poster og en, der kan leve.
-- Deles af gruppen ende_til_ende (test-ny-udgave-klassisk.sql) og udvælgertesten (klassisk-udvaelg-opsaet.sql).
-- Kræver fortryd-alt.sql og klassisk-fixture.sql først, og at kl_brug_profil er kaldt før et_scenarie.
-- p_sql i en af importens egne batches, så det kommer på skrivelisten.
CREATE FUNCTION pg_temp.et_batch(p_import uuid,p_tryk text,p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_m text:=pg_temp.rygrad_sha('et-m:'||p_tryk); v_p text:=pg_temp.rygrad_sha('et-p:'||p_tryk); v_auth uuid; v_batch uuid;
BEGIN
  v_auth:=pg_temp.rygrad_autoriser(v_m,v_p,'{"person_creates":0,"source_evidence":0}','{}');
  v_batch:=public.red_begin_import_batch(p_import,v_auth,v_m,v_p);
  EXECUTE p_sql;
  PERFORM public.red_finalize_import_batch(v_batch);
END $$;
CREATE FUNCTION pg_temp.et_post(p_navn text,p_led text[],p_aar integer,p_doed integer,p_aeg jsonb DEFAULT '[]') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('key',p_navn,'text',array_to_string(p_led,' '),'klausuler',to_jsonb(p_led),'gate','ny_person','aeg',p_aeg,'interps',
    jsonb_build_array(jsonb_build_array('person.birth','f. '||p_aar))||CASE WHEN p_doed IS NULL THEN '[]'::jsonb
      ELSE jsonb_build_array(jsonb_build_array('person.death','† '||p_doed)) END) $$;
-- Et barn i forælderens flok; henvisningen har intet nummer.
CREATE FUNCTION pg_temp.et_par(p_s jsonb,p_barn text,p_forelder text,p_klausul integer,p_konfidens text DEFAULT 'sikker') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('art','foraeldre_par','noegle',(p_s#>>ARRAY['records',p_barn,'key'])||':'||(p_s#>>ARRAY['records',p_forelder,'key']),
    'vaerdi',jsonb_build_object('input_sha256',pg_temp.rygrad_sha('et-'||p_barn),'konfidens',p_konfidens,'kuld',NULL,'klausuler',jsonb_build_array(
      jsonb_build_object('occurrence_key',p_s#>>ARRAY['records',p_forelder,'occurrence_key'],'ref',private.relation_child_ref_flok(o.verbatim_text))
      ||pg_temp.pf_spaend(o.id))))
    FROM private.source_observation o WHERE o.id=(p_s#>>ARRAY['records',p_forelder,'clauses',p_klausul::text])::uuid $$;

-- Posterne med krydstjekkets svar og overskrifterne over børnene; importen er ikke godkendt endnu.
CREATE FUNCTION pg_temp.et_scenarie(p_nr integer) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE s jsonb; v_imp uuid; v_fam jsonb:='{"gate":"ny_person","disp":{"valg":"familie"}}';
BEGIN
  s:=pg_temp.pf_scenarie(p_nr,0,false,jsonb_build_array(
    pg_temp.et_post('et-g1',ARRAY['Gorm Timmerdug, f. 1650, † 1710.','Søn: Fjerde Slægtled.'],1650,1710),
    pg_temp.et_post('et-g2',ARRAY['Halv Timmerdug, f. 1675, † 1730.','Søn: Femte Slægtled II.'],1675,1730),
    pg_temp.et_post('et-f',ARRAY['Revle Timmerdug, f. 1700, † 1760.','Gift 1° 1725 m. Anna Alfa, f. 1702; 2° 1735 m. Bo Beta, f. 1704.','Børn: Sjette Slægtled II.'],1700,1760,
      jsonb_build_array('{"klausul":1,"raw":"Gift 1° 1725 m. Anna Alfa, f. 1702;","navn":"Anna Alfa","aar":"f. 1702"}'::jsonb||v_fam,
                        '{"klausul":1,"raw":"2° 1735 m. Bo Beta, f. 1704.","navn":"Bo Beta","aar":"f. 1704"}'::jsonb||v_fam)),
    pg_temp.et_post('et-4a',ARRAY['Spire Timmerdug, f. 1730, † 1790.'],1730,1790),
    pg_temp.et_post('et-4b',ARRAY['Dan Timmerdug, f. 1740, † 1799.','1760 g. m. Cia Ceta (g. 1° m. Per Pi), f. 1742.'],1740,1799,
      jsonb_build_array('{"klausul":1,"raw":"1760 g. m. Cia Ceta (g. 1° m. Per Pi), f. 1742.","navn":"Cia Ceta","aar":"f. 1742"}'::jsonb||v_fam)),
    pg_temp.et_post('et-d',ARRAY['Dan Timmerdug, f. 1740, † 1799.','Datter: Syvende Slægtled I.'],1740,1799),
    pg_temp.et_post('et-e',ARRAY['Eg Malurthøj, f. 1710, † 1770.'],1710,1770),
    pg_temp.et_post('et-c',ARRAY['Siv Timmerdug, f. 1850, † 1910.','Søn: Ottende Slægtled I.'],1850,1910),
    pg_temp.et_post('et-l',ARRAY['Lo Timmerdug, f. 1950.'],1950,NULL)));
  v_imp:=(s->>'import')::uuid;
  -- S3: krydstjekkets svar og overskrifterne over børnene, som importen selv skriver dem.
  PERFORM pg_temp.et_batch(v_imp,'bekraeft-'||p_nr,(SELECT string_agg(format('SELECT pg_temp.kl_bekraeft(%L)',s#>>ARRAY['records',n,'persona']),'; ')
    FROM unnest(ARRAY['et-g1','et-g2','et-f','et-4a','et-4b','et-d','et-e','et-c','et-l']) n));
  PERFORM pg_temp.kl_overskrift(s,'et-4a','af første Ægteskab med Anna Alfa:'); PERFORM pg_temp.kl_overskrift(s,'et-4b','af andet Ægteskab med Bo Beta:');
  RETURN s;
END $$;
-- Godkendelsens dispositioner for scenariet.
CREATE FUNCTION pg_temp.et_dispositioner(s jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_disp jsonb; v_imp uuid:=(s->>'import')::uuid;
BEGIN
  -- Godkendelsen: alle arter på én gang. Fixturens egne poster lukkes, så dækningen kun måler slægten.
  v_disp:=(s#>'{payload,dispositioner}')||(SELECT jsonb_agg(jsonb_build_object('art','hovedpost','noegle',r.record_key,'vaerdi','{"grund":"ikke_oprettet"}'::jsonb))
      FROM private.source_record r JOIN private.creation_import_write w ON w.import_id=v_imp AND w.tabel='private.source_record' AND w.op='INSERT' AND w.pk=jsonb_build_object('id',r.id)
     WHERE r.record_key NOT LIKE 'et-%')
    ||jsonb_build_array(pg_temp.et_par(s,'et-g2','et-g1',1,'sandsynlig'),pg_temp.et_par(s,'et-f','et-g2',1,'sandsynlig'),pg_temp.et_par(s,'et-4a','et-f',2),
        pg_temp.et_par(s,'et-4b','et-f',2),pg_temp.et_par(s,'et-c','et-d',1),pg_temp.et_par(s,'et-l','et-c',1),
      jsonb_build_object('art','vielse_konfidens','noegle',s#>>'{records,et-4b#1,noegle}','vaerdi','{"konfidens":"formodet"}'::jsonb),
      jsonb_build_object('art','samme_person','noegle',s#>>'{records,et-d,key}','vaerdi',
        jsonb_build_object('maal','post','record_key',s#>>'{records,et-4b,key}','begrundelse','Bogen siger det selv')),
      jsonb_build_object('art','samme_person','noegle',s#>>'{records,et-e,key}','person_id',-990821,'vaerdi','{"maal":"person","begrundelse":"Samme år og ægtefælle"}'::jsonb),
      jsonb_build_object('art','doedsgrundlag','noegle',s#>>'{records,et-l,key}','vaerdi',jsonb_build_object('valg','kan_leve','grundlag_sha256',
        private.doedsgrundlag_for_persona((s#>>'{records,et-l,persona}')::uuid,(pg_temp.rygrad_profil()).writer_config)->>'sha256')));
  RETURN v_disp;
END $$;
