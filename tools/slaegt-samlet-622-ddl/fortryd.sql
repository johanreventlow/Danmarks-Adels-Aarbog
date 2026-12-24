-- #622 trin 4, del C: tilbagerulning af blokken slaegt-samlet-622. Fjerner de to nye funktioner; blokken rørte ingen eksisterende funktion
-- eller politik og ingen data. PostgREST bedes genindlæse, så kaldene ikke længere tilbydes. Køres af koer-blok.zsh fortryd-ddl i én transaktion.
DROP FUNCTION IF EXISTS public.public_slaegt_personer();
DROP FUNCTION IF EXISTS public.public_slaegt_familier();
NOTIFY pgrst, 'reload schema';
