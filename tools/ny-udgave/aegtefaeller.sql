-- KUN LÆSNING.  Antallet af ægtefæller, importen har oprettet.  »Personer minus poster« duer ikke: en post kan være en person, basen kendte i forvejen.
-- Brug: -v noegle=<import_key>
SET default_transaction_read_only = on;
SELECT count(*) FROM private.creation_import i JOIN private.creation_import_batch c ON c.import_id = i.id
  JOIN private.reimport_event e ON e.batch_id = c.batch_id AND e.operation = 'spouse_create' WHERE i.import_key = :'noegle';
