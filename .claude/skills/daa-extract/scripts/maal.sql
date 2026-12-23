-- KUN LÆSNING (7b L1b). Hvilken database svarer? Kædedriveren spørger med psql, og apply_reimport.R spørger på hver ny forbindelse og sammenligner
-- (--forventet-maal), så de to altid rammer samme base. En kopi i samme klynge har samme system_identifier, så navn og oid er med.
-- Én sætning uden psql-kommandoer: R læser den samme fil. Output: ÉT JSON-objekt {base, base_oid, system_identifier}, alle som tekst.
SELECT jsonb_build_object('base', d.datname, 'base_oid', d.oid::text, 'system_identifier', (pg_control_system()).system_identifier::text)::text
  FROM pg_database d WHERE d.datname = current_database();
