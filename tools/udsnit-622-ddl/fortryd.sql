-- TILBAGERULNING af blokken udsnit-622 (db-migrations.sql, #622 punkt 1b). Kan køres to gange. Blokken har kun nye funktioner, så intet andet sættes tilbage.
-- Læser web eller app allerede fra dem, skal den udgave af klienten rulles tilbage først.
\set ON_ERROR_STOP on
SET LOCAL lock_timeout='3s';
DROP FUNCTION IF EXISTS public.public_slaegt_udsnit(bigint,bigint);
DROP FUNCTION IF EXISTS public.public_slaegt_udsnit_grundlag(bigint,bigint);
DROP FUNCTION IF EXISTS public.public_ane_kreds(bigint[]);
DROP FUNCTION IF EXISTS public.public_navneliste(integer);
DROP FUNCTION IF EXISTS public.public_besiddelse_slaegter();
DROP FUNCTION IF EXISTS private.udsnit_egne_slaegter(bigint[],text[],bigint[],boolean,private.person_kilde_koordinat[],boolean);
DROP FUNCTION IF EXISTS private.udsnit_linjer(boolean);
DROP FUNCTION IF EXISTS private.udsnit_poster(bigint[],bigint[],boolean);
DROP FUNCTION IF EXISTS private.udsnit_grupper(bigint[],bigint[]);
SET LOCAL lock_timeout TO DEFAULT;
NOTIFY pgrst, 'reload schema';
