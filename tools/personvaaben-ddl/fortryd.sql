-- TILBAGERULNING af blokken personvaaben (db-migrations.sql). Kan køres to gange. Ingen data ændres: våben, der er sat på personer, bliver stående, men vises ikke.
-- Bruger hjemmesiden allerede opslaget, skal den udgave rulles tilbage først; ellers vises ingen våben.
\set ON_ERROR_STOP on
SET LOCAL lock_timeout='3s';
DROP FUNCTION IF EXISTS public.public_personvaaben();
SET LOCAL lock_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
