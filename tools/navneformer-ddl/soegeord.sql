-- Navneformer, kun generalprøven på en LOKAL kopi: -v trin=foer gemmer søgeordene for hver person før blokken, -v trin=efter kræver, at intet er gået tabt.
-- Ordene er dem, en sletning gennemsøger ændringsloggen og bogens tekst med.
\set ON_ERROR_STOP on
SELECT :'trin' = 'foer' AS foer \gset
CREATE TEMP VIEW nf_ord AS
  SELECT p.id, 'log ' || x AS ord FROM public.person p, private.navn_i_log_navne(p.id) n, unnest(n.fulde || n.korte) x
  UNION SELECT p.id, 'bog ' || x FROM public.person p,
    jsonb_each(private.bogtekst_soegenavne(p.id, ARRAY(SELECT source_persona_id FROM private.source_persona_identity i WHERE i.canonical_person_id = p.id AND i.decision_status = 'accepted'))) e,
    jsonb_array_elements_text(e.value) x WHERE e.key <> 'ikke_soegt';
\if :foer
CREATE TABLE private.nf_ord_foer AS SELECT * FROM nf_ord;
SELECT 'ANTAL soegeord_foer ' || count(*) FROM private.nf_ord_foer;
\else
DO $nf_ord$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM (SELECT * FROM private.nf_ord_foer EXCEPT SELECT * FROM nf_ord) x;
  IF v_n > 0 THEN RAISE EXCEPTION 'NF_SOEGEORD_TABT: % søgeord er gået tabt', v_n USING ERRCODE = '55000'; END IF;
END $nf_ord$;
DROP TABLE private.nf_ord_foer;
SELECT 'OK soegeord: ingen søgeord er gået tabt';
\endif
