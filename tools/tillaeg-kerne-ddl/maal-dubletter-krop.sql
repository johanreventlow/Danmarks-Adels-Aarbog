-- Kroppen i målingen (maal-dubletter.sql) og i prøvegruppen nye_dublet. Kræver en transaktion, der rulles tilbage, og psql-variablerne
-- importer og ventet. Lægger udskriften i den midlertidige tabel maal_ud. Vagten står her, så filen også afviser at køre alene: uden en
-- transaktion gemmes vagtens række straks, og udløseren stopper kørslen, før noget er skrevet.
\set ON_ERROR_STOP on
-- En udskudt udløser, der altid fejler: transaktionen kan ikke gemmes, uanset hvordan filen køres.
CREATE FUNCTION pg_temp.maal_gem_aldrig() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'MAAL_MAA_IKKE_GEMMES'; END $$;
CREATE TEMP TABLE maal_vagt(x integer);
CREATE CONSTRAINT TRIGGER maal_gem_aldrig AFTER INSERT ON maal_vagt DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION pg_temp.maal_gem_aldrig();
ALTER TABLE maal_vagt ENABLE ALWAYS TRIGGER maal_gem_aldrig;
INSERT INTO maal_vagt VALUES (1);
SELECT set_config('maal.start',clock_timestamp()::text,true) AS maal_start \gset
-- ALLE målte importers egne påstande holdes ude, ikke kun den, der søges for: ellers finder en person sig selv i en anden listes ord.
-- Søgningen ændres ikke (ved en rigtig import tæller tidligere listers ord). I stedet lægges de andre målte importers skriverækker for påstande
-- også på hver målt import, så søgningens egen regel holder dem ude. Kun påstande: oprettede personer er stadig kandidater for de andre.
-- Rækkerne har negative id'er og forsvinder ved tilbagerulningen.
INSERT INTO private.creation_import_write(id,import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT -row_number() OVER (ORDER BY w.id,i.id),i.id,w.batch_id,w.element_id,
    (SELECT coalesce(max(seq),0) FROM private.creation_import_write)+row_number() OVER (ORDER BY w.id,i.id),w.tabel,w.pk,w.op,w.klasse,w.egen
  FROM private.creation_import_write w JOIN private.creation_import a ON a.id=w.import_id JOIN private.creation_import i ON i.id<>a.id
  WHERE a.import_key LIKE :'importer' AND i.import_key LIKE :'importer' AND w.tabel='assertion' AND w.op='INSERT';
CREATE TEMP TABLE maal_ud AS
WITH RECURSIVE kant AS (
  SELECT subjekt_id AS a,objekt_id AS b FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person' AND objekt_type='person'
), op AS (
  SELECT a AS id,b AS top FROM kant UNION SELECT o.id,k.b FROM op o JOIN kant k ON k.a=o.top
), alias AS (
  SELECT id,min(top) AS hoved FROM op o WHERE NOT EXISTS (SELECT 1 FROM kant k WHERE k.a=o.top) GROUP BY id
), kort AS MATERIALIZED (
  SELECT i.id AS import_id,dense_rank() OVER (ORDER BY i.import_key COLLATE "C") AS liste,d.noegle,d.person_id,i.source_id
  FROM private.creation_import i JOIN private.creation_import_disposition d ON d.import_id=i.id AND d.koersel=i.koersel
  WHERE i.import_key LIKE :'importer' AND d.art='identitet' AND d.person_id IS NOT NULL
), nye AS MATERIALIZED (
  SELECT k.*,coalesce(a.hoved,k.person_id) AS selv,EXISTS (
      SELECT 1 FROM private.source_persona s JOIN private.interpretation_current f ON f.source_persona_id=s.id
      WHERE s.source_id=k.source_id AND s.persona_key=k.noegle AND f.predicate IN ('person.name','person.birth_name') AND f.status IN ('accepted','proposed','unresolved')
        AND jsonb_typeof(f.value)='string' AND private.tillaeg_har_navn(f.value#>>'{}') AND private.tillaeg_navneled(f.value#>>'{}')<>'{}') AS har_navn,
    jsonb_build_object('persona_key',k.noegle,'koen',coalesce(p.koen,'ukendt'),
      'foraeldre',(SELECT jsonb_build_object('personer',jsonb_agg(jsonb_build_object('person_id',v.person_id) ORDER BY v.person_id),'family_id',b.family_id,
            'slaegt_id',(SELECT min(m.slaegt_id) FROM public.person_slaegt_membership m WHERE m.person_id=k.person_id),'lineage_id',NULL)
          FROM public.family_member b JOIN public.family_member v ON v.family_id=b.family_id AND v.rolle='partner'
          WHERE b.person_id=k.person_id AND b.rolle='barn' GROUP BY b.family_id HAVING count(*)=2 ORDER BY b.family_id LIMIT 1),
      'familie',(SELECT jsonb_build_object('med',jsonb_build_object('person_id',v.person_id),'ordinal',NULL,'enlige','[]'::jsonb)
          FROM public.family_member e JOIN public.family_member v ON v.family_id=e.family_id AND v.rolle='partner' AND v.person_id<>e.person_id
          WHERE e.person_id=k.person_id AND e.rolle='partner' ORDER BY e.family_id,v.person_id LIMIT 1)) AS kort
  FROM kort k JOIN public.person p ON p.id=k.person_id LEFT JOIN alias a ON a.id=k.person_id
), traef AS MATERIALIZED (
  SELECT n.liste,n.noegle,n.import_id,l.grund,l.stopper,l.person_id IS NOT DISTINCT FROM n.selv AS selv,l.person_id
  FROM nye n CROSS JOIN LATERAL private.tillaeg_ligner(n.import_id,jsonb_build_array(n.kort)) l WHERE n.har_navn
), pr_person AS (
  SELECT n.liste,n.har_navn,n.kort->'foraeldre'<>'null' AS foraeldre,n.kort->'familie'<>'null' AS familie,
    EXISTS (SELECT 1 FROM traef t WHERE t.import_id=n.import_id AND t.noegle=n.noegle AND t.selv AND t.stopper) AS fandt_sig_selv,
    (SELECT bool_and(t.grund='foraelder_og_aar') FROM traef t WHERE t.import_id=n.import_id AND t.noegle=n.noegle AND t.selv AND t.stopper) AS kun_foraelder,
    (SELECT count(DISTINCT t.person_id) FROM traef t WHERE t.import_id=n.import_id AND t.noegle=n.noegle AND NOT t.selv AND t.stopper) AS andre
  FROM nye n
), pr_liste AS (
  SELECT liste,count(*) AS personer,count(*) FILTER (WHERE har_navn) AS soegt,count(*) FILTER (WHERE har_navn AND NOT fandt_sig_selv) AS uden_selvtraef,
    count(*) FILTER (WHERE kun_foraelder) AS kun_foraelder,
    sum(andre) AS andre,count(*) FILTER (WHERE foraeldre) AS med_foraeldrepar,count(*) FILTER (WHERE familie) AS med_aegtefaelle
  FROM pr_person GROUP BY liste
), i_alt AS (
  SELECT count(DISTINCT selv) FILTER (WHERE har_navn) AS forskellige,count(*) FILTER (WHERE NOT har_navn) AS uden_navn FROM nye
), krav AS (
  SELECT concat_ws('; ',
      CASE WHEN :'ventet' !~ '^[1-9][0-9]*$' THEN 'intet ventet antal (-v ventet=…, mindst 1)'
           WHEN i.forskellige::text IS DISTINCT FROM :'ventet' THEN format('søgte %s forskellige personer, ventet %s',i.forskellige,:'ventet') END,
      CASE WHEN i.forskellige=0 THEN 'ingen søgte personer (mønstret giver intet at måle)' END,
      CASE WHEN i.uden_navn>0 THEN format('%s uden navneforslag',i.uden_navn) END,
      CASE WHEN l.uden_selvtraef>0 THEN format('%s uden stoppende træf på sig selv',l.uden_selvtraef) END,
      CASE WHEN l.andre>floor(l.soegt/5) THEN format('%s stoppende træf på en anden, højst %s i alt',l.andre,floor(l.soegt/5)) END,
      CASE WHEN l.stoerst>20 THEN format('%s stoppende træf på en anden i én liste, højst 20',l.stoerst) END) AS mangler
  FROM i_alt i CROSS JOIN (SELECT coalesce(sum(uden_selvtraef),0) AS uden_selvtraef,coalesce(sum(andre),0) AS andre,coalesce(sum(soegt),0) AS soegt,
      coalesce(max(andre),0) AS stoerst FROM pr_liste) l
)
SELECT nr,orden,linje FROM (
  SELECT 1 AS nr,g.grund AS orden,format('grund %s: træf på sig selv %s, på en anden %s',g.grund,
      count(t.grund) FILTER (WHERE t.selv),count(t.grund) FILTER (WHERE NOT t.selv)) AS linje
  FROM unnest(ARRAY['dato_og_mere','navn_og_aar','soeskende','foraelder_og_aar','partner','navn_delvist','kun_dato']) g(grund) LEFT JOIN traef t ON t.grund=g.grund GROUP BY g.grund
  UNION ALL
  SELECT 2,lpad(liste::text,4,'0'),format('liste %s: %s personer, %s søgt (%s uden navneforslag), %s uden stoppende træf på sig selv, %s finder kun sig selv på foraelder_og_aar, %s stoppende træf på en anden (med forældrepar %s, med ægtefælle %s)',
      liste,personer,soegt,personer-soegt,uden_selvtraef,kun_foraelder,andre,med_foraeldrepar,med_aegtefaelle) FROM pr_liste
  UNION ALL
  SELECT 3,'',format('i alt: %s personer, %s søgt, %s uden stoppende træf på sig selv, %s finder kun sig selv på foraelder_og_aar, %s stoppende træf på en anden (højst %s i én liste; kravet er højst %s i alt og 20 pr. liste)',
      coalesce(sum(personer),0),coalesce(sum(soegt),0),coalesce(sum(uden_selvtraef),0),coalesce(sum(kun_foraelder),0),coalesce(sum(andre),0),coalesce(max(andre),0),floor(coalesce(sum(soegt),0)/5)) FROM pr_liste
  UNION ALL
  SELECT 4,'',format('tid: %s s',round(extract(epoch FROM clock_timestamp()-current_setting('maal.start')::timestamptz),1))
  UNION ALL
  SELECT 5,'',CASE WHEN k.mangler='' THEN 'BESTÅET' ELSE 'IKKE BESTÅET: '||k.mangler END FROM krav k
) u ORDER BY nr,orden;
