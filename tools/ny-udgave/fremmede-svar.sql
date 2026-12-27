-- KUN LÆSNING. Hvor mange af svarenes personer er oprettet af en anden import, som stadig kan fortrydes?  Et svar må ikke pege på dem: så ville den ene
-- import spærre for den andens fortrydelse. Fristen er den samme som i private.kortred_7b_aaben. Brug: -v noegle=<import_key> -v ider=<JSON-liste>
SET default_transaction_read_only = on;
SELECT count(DISTINCT w.pk->>'id') FROM private.creation_import_write w JOIN private.creation_import i ON i.id = w.import_id
 WHERE w.tabel = 'person' AND w.op = 'INSERT' AND w.pk->>'id' IN (SELECT jsonb_array_elements_text(:'ider'::jsonb)) AND i.import_key <> :'noegle'
   AND i.status <> 'fortrudt' AND i.vindue_lukket_at IS NULL AND (i.publiceret_at IS NULL OR i.publiceret_at + interval '14 days' > now());
