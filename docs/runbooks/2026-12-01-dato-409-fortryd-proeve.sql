-- #409: PRØVE af fortrydelsen (rulles tilbage). Kør: psql -X -v ON_ERROR_STOP=1 -f 2026-12-01-dato-409-fortryd-proeve.sql
-- Sætter proeve og kører fortryd-filen, som så slutter med ROLLBACK i stedet for COMMIT.
\set proeve 1
\ir 2026-12-01-dato-409-fortryd.sql
