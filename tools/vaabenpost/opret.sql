-- Opret en tom våbenpost til én slægt og kobl den til slægten, som i blokken slaegtens-vaaben (historik §90).
-- Køres af koer.zsh i én transaktion. Kræver psql-variablen slug. Stopper, hvis slægten er ukendt eller allerede har et våben.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
SELECT set_config('vaabenpost.slug', :'slug', true) \g /dev/null
DO $$
DECLARE v_slaegt bigint; v_vaaben bigint;
BEGIN
  SELECT id INTO v_slaegt FROM public.slaegt WHERE slug = current_setting('vaabenpost.slug') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'VAABENPOST_SLAEGT_UKENDT'; END IF;
  IF EXISTS (SELECT 1 FROM public.relation WHERE subjekt_type='slaegt' AND subjekt_id=v_slaegt AND rolle='vaaben') THEN
    RAISE EXCEPTION 'VAABENPOST_FINDES_ALLEREDE';
  END IF;
  INSERT INTO public.coat_of_arms(blasonering, note) VALUES (NULL, NULL) RETURNING id INTO v_vaaben;
  INSERT INTO public.relation(subjekt_type, subjekt_id, objekt_type, objekt_id, rolle)
    VALUES ('slaegt', v_slaegt, 'coat_of_arms', v_vaaben, 'vaaben');
END $$;
SELECT 'OK vaabenpost: slægten ' || s.slug || ' har våben nr. ' || r.objekt_id
  FROM public.slaegt s JOIN public.relation r ON r.subjekt_type='slaegt' AND r.subjekt_id=s.id AND r.rolle='vaaben'
 WHERE s.slug = :'slug';
