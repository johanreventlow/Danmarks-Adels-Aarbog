-- #622 trin 4, del B: tilbagerulning af blokken person-kreds-622. Fjerner de to nye funktioner; blokken rørte ingen eksisterende funktion,
-- tabel eller politik. PostgREST bedes genindlæse, så kaldet ikke længere tilbydes. Køres af koer-blok.zsh fortryd-ddl i én transaktion.
DROP FUNCTION IF EXISTS public.public_person_kreds(bigint);
DROP FUNCTION IF EXISTS public.public_person_koordinater_for(bigint[]);
NOTIFY pgrst, 'reload schema';
