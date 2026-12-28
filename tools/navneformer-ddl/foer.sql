-- Navneformer: står databasen, som blokken navneformer forventer? Køres af koer-blok.zsh: alene i en READ ONLY-transaktion (--foer) og lige før
-- blokken i samme transaktion (--jeg-mener-det). Læser kun. Udskriver tal og en OK-linje, eller fejler med ERRCODE 55000 og en kode:
--   NF_FOER_BLOK_FINDES  blokken er allerede lagt på
--   NF_FOER_KROP         en funktion har en anden krop end den, blokken er bygget på og tilbagerulningen giver igen
--   NF_FOER_IMPORT       en import er åben; vent, til den er afsluttet
--   NF_FOER_STIKPROEVE   en stikprøve i identitetsafstemningen er forseglet, men ikke afgjort; den sammenligner fulde navne
--   NF_FOER_DRIFT        et gemt navn følger ikke den nuværende regel, så ændringen kan ikke måles
\set ON_ERROR_STOP on
DO $nf_foer$
DECLARE v_n int;
BEGIN
  IF to_regprocedure('private.person_slaegtsnavn(bigint)') IS NOT NULL THEN
    RAISE EXCEPTION 'NF_FOER_BLOK_FINDES: blokken er allerede lagt på' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM (VALUES
      ('public.regen_person_visning(bigint)', '2e28089e83d387a9f3cdf6e77c51959d'),
      ('public.trg_regen_from_conclusion()', 'fe689c9ef34b98872d3aa6f067a24f2b'),
      ('public.trg_regen_from_assertion()', 'baf3032ace06a70e6bb8b77a61db78b9'),
      ('public.red_upsert_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)', 'f0adffcbb03db9d81c50e02f06b865b5'),
      ('public.red_tilfoej_oplysning(bigint,text,date,date,text,text,text,bigint,text,boolean)', 'f7b4687631c11d4c4bb8564d08d6644c'),
      ('public.red_opret_fakta(text,bigint,text,text,date,date,text,text,text,bigint,text,boolean)', '40d48c9bc62e21f45e1d62d0f6546dbf'),
      ('public.red_edit_oplysning(bigint,text,text,text,bigint,text,boolean,date,date,text,boolean)', 'b288d5946b1a0c1142f3d4302dc28907'),
      ('private.historik_linjer_for(bigint[],text,bigint)', 'cd2880b6068f408c771e648326332b4d'),
      ('private.historik_handling_regel()', '7d2292e20bc49399e558f4380ed32c4c'),
      ('private.navn_i_log_navne(bigint)', 'b4b7d2a56c5e429f9bfcf67f33430836'),
      ('private.bogtekst_soegenavne(bigint,uuid[])', '4be479b016a3e7730fa4e6ed7c4d68f0')) v(sig, md5)
    JOIN pg_proc p ON p.oid = to_regprocedure(v.sig) AND md5(p.prosrc) = v.md5;
  IF v_n <> 11 THEN RAISE EXCEPTION 'NF_FOER_KROP: kun % af 11 funktioner er dem, blokken er bygget på', v_n USING ERRCODE = '55000'; END IF;
  IF EXISTS (SELECT 1 FROM private.creation_import_batch c JOIN private.reimport_batch b ON b.id = c.batch_id WHERE b.status = 'open') THEN
    RAISE EXCEPTION 'NF_FOER_IMPORT: en import er åben' USING ERRCODE = '55000';
  END IF;
  IF EXISTS (SELECT 1 FROM private.identity_control_event e WHERE e.status = 'sealed'
              AND NOT EXISTS (SELECT 1 FROM private.identity_control_event a WHERE a.control_run_id = e.control_run_id AND a.status IN ('passed', 'failed'))) THEN
    RAISE EXCEPTION 'NF_FOER_STIKPROEVE: en stikprøve er åben' USING ERRCODE = '55000';
  END IF;
  SELECT count(*) INTO v_n FROM public.person p JOIN (
      SELECT p.id, CASE WHEN n.antal = 1 AND p.visning_navn IS NOT NULL AND NOT public.slaegtsnavn_suffiks_match(p.visning_navn, n.navn) THEN n.navn END AS efternavn
        FROM public.person p CROSS JOIN LATERAL (
          SELECT count(DISTINCT s.v) AS antal, min(s.v) AS navn
            FROM (SELECT l.id FROM public.person_external_id e JOIN public.lineage l ON l.source_id = e.source_id AND l.kode = e.linje WHERE e.person_id = p.id
                  UNION SELECT m.lineage_id FROM public.person_lineage_membership m WHERE m.person_id = p.id AND m.role = 'member') x
            CROSS JOIN LATERAL (SELECT public.lineage_effective_slaegtsnavn(x.id) AS v) s) n) r USING (id)
   WHERE p.visning_efternavn IS DISTINCT FROM r.efternavn OR p.visning_fuldt_navn IS DISTINCT FROM p.visning_navn || coalesce(' ' || r.efternavn, '');
  IF v_n > 0 THEN RAISE EXCEPTION 'NF_FOER_DRIFT: det gemte navn følger ikke den nuværende regel for % personer', v_n USING ERRCODE = '55000'; END IF;
END $nf_foer$;
SELECT 'ANTAL change_set ' || count(*) FROM public.change_set;
SELECT 'ANTAL change_event ' || count(*) FROM public.change_event;
SELECT 'OK foer: funktionerne er de ventede, og de gemte navne følger den nuværende regel';
