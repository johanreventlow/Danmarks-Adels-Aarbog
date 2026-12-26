-- Tilbagerulning af blokken slaegtsmedlem-uden-linje: de to kald får kroppene fra før (personens kreds ordret som efter ugift-union, #950, med ugifte_familier;
-- slægtens personer ordret §113), uden feltet slaegter_uden_linje, og den nye funktion fjernes. Rækkefølgen er bundet: kaldene først, for de bruger funktionen. Ingen data røres, og adgangen til de to kald er uændret.
-- Hjemmesiden og appen læser et svar uden feltet som før. Køres af koer-blok.zsh fortryd-ddl i én transaktion.
CREATE OR REPLACE FUNCTION public.public_person_kreds(p_person_id bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE
  v_kreds bigint[]:='{}'; v_nye bigint[]; v_led integer;
  v_egne bigint[]; v_foedt bigint[]; v_familier bigint[];
  v_art text; v_fakta jsonb; v_konklusioner jsonb; v_fakta_ids bigint[]; v_paastand_ids bigint[]; v_evidens jsonb:='{}';
BEGIN
  FOR v_trin IN 1..4 LOOP
    IF v_trin=1 THEN
      v_nye:=ARRAY(SELECT p.id FROM public.person p WHERE p.id=p_person_id);
      IF v_nye='{}' THEN RETURN NULL; END IF;
    ELSIF v_trin=2 THEN
      -- Personens ægteskaber med alle medlemmer, og forældrene i fødselsfamilierne. Roller sammenlignes med små bogstaver, som klienten gør.
      v_egne:=ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_kreds) AND lower(m.rolle)='partner');
      v_foedt:=ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_kreds) AND lower(m.rolle)='barn');
      v_nye:=ARRAY(SELECT DISTINCT m.person_id FROM public.family_member m
                    WHERE m.family_id=ANY(v_egne||v_foedt) AND (m.family_id=ANY(v_egne) OR lower(m.rolle)='partner')
                      AND NOT m.person_id=ANY(v_kreds));
    ELSIF v_trin=3 THEN
      -- Forældrene i fødselsfamilierne for alle, der er fundet indtil nu.
      v_foedt:=ARRAY(SELECT DISTINCT m.family_id FROM public.family_member m WHERE m.person_id=ANY(v_kreds) AND lower(m.rolle)='barn');
      v_nye:=ARRAY(SELECT DISTINCT m.person_id FROM public.family_member m
                    WHERE m.family_id=ANY(v_foedt) AND lower(m.rolle)='partner' AND NOT m.person_id=ANY(v_kreds));
    ELSE
      -- Den anden part i en henvisning eller fejlpost.
      v_nye:=ARRAY(SELECT x.id FROM (
          SELECT r.objekt_id AS id FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person'
             AND r.rolle IN ('henviser_til','fejlpost_af') AND r.subjekt_id=ANY(v_kreds)
          UNION SELECT r.subjekt_id FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person'
             AND r.rolle IN ('henviser_til','fejlpost_af') AND r.objekt_id=ANY(v_kreds)) x
        WHERE NOT x.id=ANY(v_kreds));
    END IF;
    -- De fundnes øvrige poster: afklarede samme_som i begge retninger, ét led ad gangen. En ring standser, fordi kun nye id'er følges.
    v_led:=0;
    WHILE v_nye<>'{}' LOOP
      IF v_led>10 THEN RAISE EXCEPTION 'PERSON_KREDS_LED' USING ERRCODE='22023'; END IF;
      v_kreds:=v_kreds||v_nye;
      IF cardinality(v_kreds)>600 THEN RAISE EXCEPTION 'PERSON_KREDS_STOR' USING ERRCODE='22023'; END IF;
      v_nye:=ARRAY(SELECT x.id FROM (
          SELECT r.objekt_id AS id,r.id AS relation_id FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person'
             AND r.objekt_type='person' AND r.subjekt_id=ANY(v_nye)
          UNION ALL SELECT r.subjekt_id,r.id FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person'
             AND r.objekt_type='person' AND r.objekt_id=ANY(v_nye)) x
        WHERE NOT x.id=ANY(v_kreds) AND EXISTS (SELECT 1 FROM public.conclusion c
                WHERE c.target_type='relation' AND c.target_id=x.relation_id AND c.status='afklaret')
        GROUP BY x.id);
      v_led:=v_led+1;
    END LOOP;
  END LOOP;
  v_familier:=v_egne||v_foedt;

  -- Fakta → afklaret konklusion → valgt påstand. Hvert opslag har en id-liste.
  FOREACH v_art IN ARRAY ARRAY['skilsmisser','foedenavne','adelsnavne'] LOOP
    SELECT array_agg(f.id),jsonb_agg(jsonb_build_object('id',f.id,'subjekt_id',f.subjekt_id) ORDER BY f.id) INTO v_fakta_ids,v_fakta
      FROM public.fact f
     WHERE f.subjekt_type=CASE v_art WHEN 'skilsmisser' THEN 'family' WHEN 'foedenavne' THEN 'person' ELSE 'lineage' END
       AND f.faktatype=CASE v_art WHEN 'skilsmisser' THEN 'skilsmisse' WHEN 'foedenavne' THEN 'fødenavn' ELSE 'adelsnavn' END
       AND f.subjekt_id=ANY(CASE v_art WHEN 'skilsmisser' THEN v_familier WHEN 'foedenavne' THEN v_kreds
                                       ELSE ARRAY(SELECT l.id FROM public.lineage l) END);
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
           FROM public.assertion a WHERE a.id=ANY(v_paastand_ids))));
  END LOOP;

  RETURN jsonb_build_object(
    'version',1,
    'person_id',p_person_id,
    'personer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT p.id,p.visning_navn,p.visning_fuldt_navn,p.visning_foedt,p.visning_doed,p.visning_floruit,p.visning_titel,p.koen,p.privat,p.levende,
               -- BARN_ROLLER i packages/core/src/personNavn.ts: afgør »Unavngivet barn«, også når familien ikke er med i kredsen.
               EXISTS (SELECT 1 FROM public.family_member m WHERE m.person_id=p.id
                        AND lower(m.rolle) IN ('barn','adopteret_barn','plejebarn','stedbarn')) AS er_barn
          FROM public.person p WHERE p.id=ANY(v_kreds)) x),
    -- Ægteskabernes medlemmer og fødselsfamiliernes forældre er alle i kredsen; af fødselsfamiliernes børn kun dem, der er det.
    'familiemedlemmer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.family_id,x.person_id,x.rolle),'[]') FROM (
        SELECT m.family_id,m.person_id,m.rolle,m.ordinal,m.konfidens
          FROM public.family_member m WHERE m.family_id=ANY(v_familier) AND m.person_id=ANY(v_kreds)) x),
    -- Forældre, der ikke var gift. Klienten viser dem ikke som ægtefæller.
    'ugifte_familier',(SELECT coalesce(jsonb_agg(f.id ORDER BY f.id),'[]') FROM public.family f WHERE f.type='ugift union' AND f.id=ANY(v_familier)),
    'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',r.subjekt_id,'canonical',r.objekt_id) ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
         AND r.subjekt_id=ANY(v_kreds) AND r.objekt_id=ANY(v_kreds)
         AND EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=r.id AND c.status='afklaret')),
    'koordinater',(SELECT coalesce(jsonb_agg(to_jsonb(k) ORDER BY k.person_id,k.source_id),'[]')
        FROM public.public_person_koordinater_for(v_kreds) k),
    'postmarkeringer',(SELECT coalesce(jsonb_agg(jsonb_build_object('subjekt_id',r.subjekt_id,'objekt_id',r.objekt_id,'rolle',r.rolle)
                                                 ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person' AND r.rolle IN ('henviser_til','fejlpost_af')
         AND r.subjekt_id=ANY(v_kreds) AND r.objekt_id=ANY(v_kreds)),
    'linjer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT l.id,l.source_id,l.kode,l.navn,l.canonical_label,l.slaegt_id,l.slaegtsnavn,l.parent_lineage_id FROM public.lineage l) x),
    'skemaer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT s.id,s.slaegt_id,s.source_id,s.kind FROM public.lineage_scheme s) x),
    'skemaindgange',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT e.id,e.scheme_id,e.code,e.label FROM public.lineage_scheme_entry e) x),
    'skemalinjer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.entry_id,x.lineage_id,x.relation_kind),'[]') FROM (
        SELECT e.entry_id,e.lineage_id,e.relation_kind FROM public.lineage_scheme_entry_lineage e) x),
    'kilder',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
        SELECT s.id,s.slags,s.titel,s.udgave,s.aar,s.ekstern FROM public.source s) x)
  )||v_evidens;
END $$;

CREATE OR REPLACE FUNCTION public.public_slaegt_personer()
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('version',1,'personer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
    SELECT p.id,p.visning_navn,p.visning_fuldt_navn,p.visning_foedt,p.visning_doed,p.visning_floruit,p.visning_titel,p.koen,p.privat,p.levende
      FROM public.person p) x))
$$;
DROP FUNCTION IF EXISTS public.public_slaegtsmedlemmer_uden_linje(bigint[]);
NOTIFY pgrst, 'reload schema';
