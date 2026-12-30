-- Prototype af slægtsudsnittet (#622 punkt 1b, trin 1, opgave 1). Indlæses af maal.sql og kontrol.py i en transaktion, der rulles tilbage.
-- Må aldrig køres mod prod. Ikke med: opslag på en person, loftet på antal poster og vejen, når de gemte slægtled er forældede (stopper i stedet).

-- Synlige poster blandt v og alle poster for de samme personer. Hver post prøves én gang, før der gås videre gennem den.
CREATE FUNCTION public.udsnit_proto_poster(v bigint[], kendt bigint[], v_red boolean)
RETURNS bigint[] LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET plan_cache_mode=force_generic_plan AS $$
DECLARE k bigint[]; n bigint[];
BEGIN
  n:=ARRAY(SELECT x FROM unnest(v) x WHERE v_red OR public.entitet_offentlig('person',x)); k:=n;
  WHILE n<>'{}' LOOP
    n:=ARRAY(SELECT y.id FROM (
        SELECT x.id FROM (
          SELECT r.objekt_id AS id,r.id AS rid FROM public.relation r
           WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=ANY(n)
          UNION ALL
          SELECT r.subjekt_id,r.id FROM public.relation r
           WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.objekt_id=ANY(n)) x
         WHERE EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=x.rid AND c.status='afklaret')
        EXCEPT SELECT unnest(k||kendt)) y
      WHERE v_red OR public.entitet_offentlig('person',y.id));
    k:=k||n;
  END LOOP;
  RETURN k;
END $$;

CREATE FUNCTION public.udsnit_proto_grundlag(p_slaegt_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET plan_cache_mode=force_generic_plan AS $$
DECLARE
  v_red boolean:=public.current_rolle()='redaktion';
  v_linjer text[]; v_egne text[]; v_kerne bigint[]; k bigint[]; n bigint[]; v_led integer:=0; v_stiftere bigint[];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.slaegt s WHERE s.id=p_slaegt_id AND (v_red OR s.status IN ('active','historical'))) THEN RETURN NULL; END IF;
  IF EXISTS (SELECT 1 FROM private.koordinat_foraeldet)
     OR (SELECT t.version=private.koordinat_version() FROM private.koordinat_tilstand t) IS NOT TRUE THEN
    RAISE EXCEPTION 'PROTOTYPE_SLAEGTLED_FORAELDET';
  END IF;

  -- Kildens linjekoder med den slægt, appen giver dem (buildLineage, keyFor): skemaets, når indgangen har præcis én kanonisk linje, ellers linjens.
  WITH kode AS (
    SELECT l.source_id,l.kode,l.slaegt_id,1 AS orden FROM public.lineage l WHERE l.kode<>'' AND l.slaegt_id IS NOT NULL
    UNION ALL
    SELECT sk.source_id,e.code,sk.slaegt_id,0 FROM public.lineage_scheme sk JOIN public.lineage_scheme_entry e ON e.scheme_id=sk.id
     WHERE sk.kind='stamtavle'
       AND (SELECT count(DISTINCT el.lineage_id) FROM public.lineage_scheme_entry_lineage el WHERE el.entry_id=e.id AND el.relation_kind='canonical')=1),
  valgt AS (SELECT DISTINCT ON (source_id,kode) source_id,kode,slaegt_id FROM kode ORDER BY source_id,kode,orden)
  SELECT array_agg(v.source_id||':'||v.kode),array_agg(v.source_id||':'||v.kode) FILTER (WHERE v.slaegt_id=p_slaegt_id) INTO v_linjer,v_egne
    FROM valgt v JOIN public.slaegt s ON s.id=v.slaegt_id WHERE v_red OR s.status IN ('active','historical');

  -- Kernen: slægtens poster og familien, til og med den første post, der selv har slægt.
  k:=public.udsnit_proto_poster(ARRAY(
      SELECT q.person_id FROM private.person_kilde_koordinat q WHERE q.source_id||':'||q.legacy_line_code=ANY(v_egne)
      UNION
      SELECT m.person_id FROM public.person_slaegt_membership m WHERE m.slaegt_id=p_slaegt_id AND m.membership_kind IN ('agnatic','editorial')),'{}',v_red);
  n:=k;
  LOOP
    n:=ARRAY(SELECT b.person_id FROM public.family_member a JOIN public.family_member b ON b.family_id=a.family_id WHERE a.person_id=ANY(n)
             EXCEPT SELECT unnest(k));
    EXIT WHEN n='{}';
    v_led:=v_led+1; IF v_led>100 THEN RAISE EXCEPTION 'UDSNIT_LED' USING ERRCODE='22023'; END IF;
    n:=public.udsnit_proto_poster(n,k,v_red); k:=k||n;
    n:=ARRAY(SELECT x FROM unnest(n) x
      WHERE NOT EXISTS (SELECT 1 FROM private.person_kilde_koordinat q WHERE q.person_id=x AND q.source_id||':'||q.legacy_line_code=ANY(v_linjer))
        AND NOT EXISTS (SELECT 1 FROM public.person_slaegt_membership m JOIN public.slaegt s ON s.id=m.slaegt_id
              WHERE m.person_id=x AND m.membership_kind IN ('agnatic','editorial') AND (v_red OR s.status IN ('active','historical'))
                AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership pl JOIN public.lineage l ON l.id=pl.lineage_id
                                 WHERE pl.person_id=x AND l.slaegt_id=m.slaegt_id)));
  END LOOP;
  v_kerne:=k;

  -- Kanten: ét led mere og derefter alle aner.
  n:=public.udsnit_proto_poster(ARRAY(
      SELECT b.person_id FROM public.family_member a JOIN public.family_member b ON b.family_id=a.family_id WHERE a.person_id=ANY(k)
      EXCEPT SELECT unnest(k)),k,v_red);
  k:=k||n; n:=k;
  LOOP
    n:=ARRAY(SELECT f.person_id FROM public.family_member b JOIN public.family_member f ON f.family_id=b.family_id AND lower(f.rolle)='partner'
              WHERE b.person_id=ANY(n) AND lower(b.rolle)='barn' EXCEPT SELECT unnest(k));
    EXIT WHEN n='{}';
    v_led:=v_led+1; IF v_led>100 THEN RAISE EXCEPTION 'UDSNIT_LED' USING ERRCODE='22023'; END IF;
    n:=public.udsnit_proto_poster(n,k,v_red); k:=k||n;
  END LOOP;

  -- Stifterne af de linjer, udsnittet bruger: den første post, kalderen kan se.
  v_stiftere:=ARRAY(SELECT st.person_id FROM (
      SELECT DISTINCT q.source_id,q.legacy_line_code FROM private.person_kilde_koordinat q WHERE q.person_id=ANY(k) AND q.legacy_line_code<>'') l
    CROSS JOIN LATERAL (SELECT q.person_id FROM private.person_kilde_koordinat q
       WHERE q.legacy_line_code<>'' AND q.source_id=l.source_id AND q.legacy_line_code COLLATE "C"=l.legacy_line_code
         AND (v_red OR public.entitet_offentlig('person',q.person_id))
       ORDER BY q.generation_local NULLS LAST,(q.printed_number IS NOT NULL),q.printed_number,
                coalesce(q.printed_number_label,q.printed_number::text,'') COLLATE "C",q.person_id LIMIT 1) st);

  RETURN jsonb_build_object(
    'version',1,'slaegt_id',p_slaegt_id,'slaegter',jsonb_build_array(p_slaegt_id),
    'ider',to_jsonb(k),
    'kant',(SELECT coalesce(jsonb_agg(x ORDER BY x),'[]') FROM (SELECT unnest(k) x EXCEPT SELECT unnest(v_kerne)) y),
    'personer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT p.id,p.visning_navn,p.visning_fuldt_navn,p.visning_foedt,p.visning_doed,p.visning_floruit,p.visning_titel,p.koen,p.privat,p.levende
          FROM public.person p WHERE p.id=ANY(k)) x),
    'familiemedlemmer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.family_id,x.person_id,x.rolle),'[]') FROM (
        SELECT m.family_id,m.person_id,m.rolle,m.ordinal,m.konfidens FROM public.family_member m WHERE m.person_id=ANY(k)) x),
    'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',r.subjekt_id,'canonical',r.objekt_id) ORDER BY r.id),'[]')
        FROM public.relation r JOIN unnest(k) o(id) ON o.id=r.objekt_id
       WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person' AND r.subjekt_id=ANY(k)
         AND EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=r.id AND c.status='afklaret')),
    'postmarkeringer',(SELECT coalesce(jsonb_agg(jsonb_build_object('subjekt_id',r.subjekt_id,'objekt_id',r.objekt_id,'rolle',r.rolle) ORDER BY r.id),'[]')
        FROM public.relation r JOIN unnest(k) o(id) ON o.id=r.objekt_id
       WHERE r.subjekt_type='person' AND r.objekt_type='person' AND r.rolle IN ('henviser_til','fejlpost_af') AND r.subjekt_id=ANY(k)),
    'koordinater',(SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.person_id,q.source_id),'[]') FROM private.person_kilde_koordinat q
        WHERE q.person_id=ANY(k) OR q.person_id=ANY(v_stiftere)),
    'slaegter_uden_linje',(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',m.person_id,'slaegt_id',m.slaegt_id) ORDER BY m.person_id,m.slaegt_id),'[]')
        FROM public.person_slaegt_membership m JOIN public.slaegt s ON s.id=m.slaegt_id
       WHERE m.person_id=ANY(k) AND m.membership_kind IN ('agnatic','editorial') AND (v_red OR s.status IN ('active','historical'))
         AND NOT EXISTS (SELECT 1 FROM public.person_lineage_membership pl JOIN public.lineage l ON l.id=pl.lineage_id
                          WHERE pl.person_id=m.person_id AND l.slaegt_id=m.slaegt_id)));
END $$;

-- Grundlaget og, med kalderens egne rettigheder, fakta, konklusioner, påstande og kilder.
CREATE FUNCTION public.udsnit_proto(p_slaegt_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET plan_cache_mode=force_generic_plan AS $$
DECLARE
  g jsonb:=public.udsnit_proto_grundlag(p_slaegt_id); v_ider bigint[]; v_familier bigint[]; v_emner bigint[];
  v_art text; v_fakta jsonb; v_konklusioner jsonb; v_fakta_ids bigint[]; v_paastand_ids bigint[]; v_evidens jsonb:='{}';
BEGIN
  IF g IS NULL THEN RETURN NULL; END IF;
  v_ider:=ARRAY(SELECT x::bigint FROM jsonb_array_elements_text(g->'ider') x);
  v_familier:=ARRAY(SELECT DISTINCT (x->>'family_id')::bigint FROM jsonb_array_elements(g->'familiemedlemmer') x);
  FOREACH v_art IN ARRAY ARRAY['skilsmisser','foedenavne','adelsnavne','foraeldre_ukendt'] LOOP
    v_emner:=CASE v_art WHEN 'skilsmisser' THEN v_familier WHEN 'adelsnavne' THEN ARRAY(SELECT l.id FROM public.lineage l) ELSE v_ider END;
    SELECT array_agg(f.id),jsonb_agg(jsonb_build_object('id',f.id,'subjekt_id',f.subjekt_id) ORDER BY f.id) INTO v_fakta_ids,v_fakta
      FROM public.fact f
     WHERE f.subjekt_type=CASE v_art WHEN 'skilsmisser' THEN 'family' WHEN 'adelsnavne' THEN 'lineage' ELSE 'person' END
       AND f.faktatype=CASE v_art WHEN 'skilsmisser' THEN 'skilsmisse' WHEN 'foedenavne' THEN 'fødenavn' WHEN 'adelsnavne' THEN 'adelsnavn'
                                  ELSE 'forældre_ukendt' END
       AND f.subjekt_id=ANY(v_emner);
    SELECT array_agg(c.valgt_assertion_id),
           jsonb_agg(jsonb_build_object('target_id',c.target_id,'valgt_assertion_id',c.valgt_assertion_id)
                     ||CASE v_art WHEN 'skilsmisser' THEN jsonb_build_object('status',c.status) ELSE '{}' END ORDER BY c.id)
      INTO v_paastand_ids,v_konklusioner
      FROM public.conclusion c WHERE c.target_type='fact' AND c.status='afklaret' AND c.target_id=ANY(v_fakta_ids);
    v_evidens:=v_evidens||jsonb_build_object(v_art,jsonb_build_object(
      'fakta',coalesce(v_fakta,'[]'),'konklusioner',coalesce(v_konklusioner,'[]'),
      'paastande',(SELECT coalesce(jsonb_agg(CASE v_art
             WHEN 'skilsmisser' THEN jsonb_build_object('id',a.id,'date_min',a.date_min,'date_max',a.date_max)
             ELSE jsonb_build_object('id',a.id,'vaerdi_tekst',a.vaerdi_tekst) END ORDER BY a.id),'[]')
           FROM public.assertion a WHERE a.id=ANY(v_paastand_ids)))
      ||CASE v_art WHEN 'foraeldre_ukendt' THEN jsonb_build_object('henvisninger',(SELECT coalesce(jsonb_agg(jsonb_build_object(
             'assertion_id',t.assertion_id,'citat_tekst',t.citat_tekst,'source_id',t.source_id,'side_trykt',public.side_trykt(t),
             'source',(SELECT jsonb_build_object('udgave',s.udgave,'titel',s.titel) FROM public.source s WHERE s.id=t.source_id)) ORDER BY t.id),'[]')
           FROM public.citation t WHERE t.assertion_id=ANY(v_paastand_ids))) ELSE '{}' END);
  END LOOP;
  RETURN (g-'ider')||jsonb_build_object('ugifte_familier',
    (SELECT coalesce(jsonb_agg(f.id ORDER BY f.id),'[]') FROM public.family f WHERE f.type='ugift union' AND f.id=ANY(v_familier)))||v_evidens;
END $$;
GRANT EXECUTE ON FUNCTION public.udsnit_proto_poster(bigint[],bigint[],boolean),public.udsnit_proto_grundlag(bigint),public.udsnit_proto(bigint) TO anon,authenticated;
