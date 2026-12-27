-- Før aktivering: står navnet på en af dem, der kan leve i dag, i en tekst, som udgives sammen med importen?  Viser kun antal, aldrig navne.
-- Brug: psql -X -v import_key=… -v antal=<antal, der kan leve, efter bogens låste private liste> -f tools/ny-udgave/udelukkede-navne.sql
-- Fejler, hvis antallet af levende ikke passer, hvis en af dem mangler et fornavn, der kan søges på (så er intet efterprøvet), eller hvis et navn findes.
-- Et navn på flere ord søges i alle importens tekster; hvert fornavn for sig kun hos den nærmeste familie, hvor det ikke kan være en anden.  Også med
-- ejefalds-s.  Hedder den, teksten handler om, selv det samme, kan fornavnet være hans eget: de tekster tælles som `skal_ses` og skal ses af et menneske.
-- Med -v liste=ja stopper et træf ikke: i stedet svares {"levende", "tekster", "fund": [{post, art, tekst_sha256}]}, også for dem, der skal ses.  Så kan
-- hvert træf forelægges, og et godkendt træf bindes til netop den tekst hos netop den post.  Listen må kun ligge i bogens private mappe.
\set ON_ERROR_STOP on
\if :{?liste}
\else
  \set liste nej
\endif
\set QUIET on
BEGIN READ ONLY;
SELECT set_config('un.key',:'import_key',true),set_config('un.antal',:'antal',true),set_config('un.liste',:'liste',true) \g /dev/null
DO $un$
DECLARE v_id uuid:=(SELECT id FROM private.creation_import WHERE import_key=current_setting('un.key')); v_alle bigint[]; v_levende bigint[]; v_kilde bigint; v_uden bigint; v_traef bigint;
  v_tekster bigint; v_ses bigint; v_fund jsonb;
BEGIN
  IF v_id IS NULL THEN RAISE EXCEPTION 'UDELUKKEDE_IMPORT_UKENDT'; END IF;
  v_alle:=private.import_personer(v_id); v_kilde:=(SELECT source_id FROM private.creation_import WHERE id=v_id);
  v_levende:=(SELECT coalesce(array_agg(id),'{}') FROM public.person WHERE id=ANY(v_alle) AND levende);
  IF cardinality(v_levende)<>current_setting('un.antal')::integer THEN RAISE EXCEPTION 'UDELUKKEDE_ANTAL_AFVIGER: % levende i importen',cardinality(v_levende); END IF;
  WITH navn AS (
    SELECT p.id,btrim(regexp_replace(lower(n),'[^[:alpha:]]+',' ','g')) AS n FROM public.person p
      CROSS JOIN LATERAL (SELECT p.visning_navn UNION SELECT p.visning_fuldt_navn
        UNION SELECT CASE WHEN p.visning_navn LIKE '% '||p.visning_efternavn THEN left(p.visning_navn,-char_length(p.visning_efternavn)-1) END) x(n)
     WHERE p.id=ANY(v_levende) AND n ~ '[[:alpha:]]'
  ), fornavn AS (
    SELECT DISTINCT p.id,w AS n FROM public.person p CROSS JOIN LATERAL regexp_split_to_table(btrim(regexp_replace(lower(
        CASE WHEN p.visning_navn LIKE '% '||p.visning_efternavn THEN left(p.visning_navn,-char_length(p.visning_efternavn)-1) ELSE p.visning_navn END),'[^[:alpha:]]+',' ','g')),' ') w
     WHERE p.id=ANY(v_levende) AND char_length(w)>=2 AND NOT w=ANY('{af,de,den,der,og,paa,på,til,van,von,zu}')   -- »Bo« tæller med: hellere et forkert stop end et overset navn
  ), naer AS (
    SELECT DISTINCT a.person_id AS id,b.person_id AS naer FROM public.family_member a JOIN public.family_member b ON b.family_id=a.family_id WHERE a.person_id=ANY(v_levende)
  ), emne AS (   -- alt, der kan bære tekst: (emnets art, id, den person teksten hører til)
    SELECT 'person' AS art,id,id AS person FROM public.person WHERE id=ANY(v_alle) AND NOT id=ANY(v_levende)
    UNION ALL SELECT 'fact',f.id,f.subjekt_id FROM public.fact f WHERE f.subjekt_type='person' AND f.subjekt_id=ANY(v_alle) AND NOT f.subjekt_id=ANY(v_levende)
    UNION ALL SELECT 'fact',f.id,m.person_id FROM public.fact f JOIN public.family_member m ON f.subjekt_type='family' AND m.family_id=f.subjekt_id
               WHERE m.person_id=ANY(v_alle) AND NOT m.person_id=ANY(v_levende)
    UNION ALL SELECT 'relation',r.id,p FROM public.relation r CROSS JOIN LATERAL (VALUES (r.subjekt_type,r.subjekt_id),(r.objekt_type,r.objekt_id)) y(t,p)
               WHERE y.t='person' AND p=ANY(v_alle) AND NOT p=ANY(v_levende)
  ), tekst AS (
    SELECT n.id::text AS kilde,e.person,n.tekst AS t FROM public.narrative n JOIN emne e ON e.art='person' AND n.subjekt_type='person' AND n.subjekt_id=e.id
    UNION ALL SELECT n.id::text,NULL,n.tekst FROM public.narrative n WHERE n.source_id=v_kilde AND n.subjekt_type<>'person'
    UNION ALL SELECT 'p'||p.id,p.id,concat_ws(' ',p.visning_navn,p.visning_fuldt_navn,p.visning_titel,p.visning_foedt,p.visning_doed) FROM public.person p JOIN emne e ON e.art='person' AND e.id=p.id
    UNION ALL SELECT 'a'||a.id,e.person,concat_ws(' ',a.vaerdi_tekst,a.date_raw,(SELECT string_agg(c.citat_tekst,' ') FROM public.citation c WHERE c.assertion_id=a.id))
                FROM public.assertion a JOIN emne e ON e.art IN ('fact','relation') AND a.target_type=e.art AND a.target_id=e.id
    UNION ALL SELECT 'r'||r.id,e.person,concat_ws(' ',r.periode_raw,r.kvalifikator::text) FROM public.relation r JOIN emne e ON e.art='relation' AND e.id=r.id
  ), ren AS (SELECT kilde,person,' '||regexp_replace(lower(t),'[^[:alpha:]]+',' ','g')||' ' AS t FROM tekst)
  , traef AS (
    SELECT ren.kilde,false AS eget FROM ren JOIN navn ON ren.t ~ (' '||navn.n||'s? ') WHERE strpos(navn.n,' ')>0
    UNION ALL
    SELECT ren.kilde,(' '||regexp_replace(lower(concat_ws(' ',p.visning_navn,p.visning_fuldt_navn)),'[^[:alpha:]]+',' ','g')||' ') ~ (' '||f.n||' ')
      FROM ren JOIN naer ON naer.naer=ren.person JOIN fornavn f ON f.id=naer.id AND ren.t ~ (' '||f.n||'s? ') JOIN public.person p ON p.id=ren.person)
  SELECT (SELECT count(*) FROM unnest(v_levende) l WHERE NOT EXISTS (SELECT 1 FROM fornavn WHERE fornavn.id=l)),(SELECT count(DISTINCT kilde) FROM ren),
         (SELECT count(DISTINCT kilde) FROM traef WHERE NOT eget),(SELECT count(DISTINCT kilde) FROM traef WHERE eget),
         (SELECT coalesce(jsonb_agg(DISTINCT f),'[]') FROM (
            SELECT jsonb_build_object('art',CASE WHEN t.kilde ~ '^[0-9]' THEN 'n' ELSE left(t.kilde,1) END,'tekst_sha256',encode(sha256(convert_to(t.t,'UTF8')),'hex'),'post',coalesce(min(
              (SELECT min(coalesce(e.payload->>'record_key',e.payload->>'persona_key')) FROM private.reimport_event e JOIN private.creation_import_batch cb ON cb.batch_id=e.batch_id
                WHERE cb.import_id=v_id AND e.operation IN ('person_from_persona','spouse_create') AND e.canonical_person_id=t.person)),'slaegten')) AS f
              FROM tekst t WHERE t.kilde IN (SELECT kilde FROM traef) GROUP BY t.kilde,t.t) x)
    INTO v_uden,v_tekster,v_traef,v_ses,v_fund;
  IF v_uden>0 THEN RAISE EXCEPTION 'UDELUKKEDE_UDEN_NAVN: %',v_uden; END IF;
  IF v_tekster=0 THEN RAISE EXCEPTION 'UDELUKKEDE_INGEN_TEKSTER'; END IF;
  IF current_setting('un.liste')='ja' THEN
    PERFORM set_config('un.svar',jsonb_build_object('levende',cardinality(v_levende),'tekster',v_tekster,'fund',v_fund)::text,true);
    RETURN;
  END IF;
  IF v_traef>0 THEN RAISE EXCEPTION 'UDELUKKEDE_NAVN_I_TEKST: % tekster',v_traef; END IF;
  RAISE NOTICE 'UDELUKKEDE_NAVNE_OK levende=% tekster=% traef=0 skal_ses=%',cardinality(v_levende),v_tekster,v_ses;
END $un$;
SELECT :'liste'='ja' AS vis \gset
\if :vis
  SELECT current_setting('un.svar');
\endif
ROLLBACK;
