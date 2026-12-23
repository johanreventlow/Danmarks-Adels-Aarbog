-- #622 trin 4, del B: tilbagerulning af blokken person-kreds-622. Fjerner de to nye funktioner og indekset på private.person_kilde_koordinat;
-- blokken rørte ingen eksisterende funktion eller politik og ingen data. PostgREST bedes genindlæse, så kaldet ikke længere tilbydes.
-- Køres af koer-blok.zsh fortryd-ddl i én transaktion. Indekset fjernes til sidst: låsen spærrer også for læsning af tabellen til COMMIT.
DROP FUNCTION IF EXISTS public.public_person_kreds(bigint);
DROP FUNCTION IF EXISTS public.public_person_koordinater_for(bigint[]);
NOTIFY pgrst, 'reload schema';
DROP INDEX IF EXISTS private.ix_person_kilde_koordinat_stifter;
