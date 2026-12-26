-- FORÆLDET fra 26/12: ville også fjerne vielsesreglen (blokken vielse-synlighed). Rul først den tilbage (2026-12-26-vielse-synlighed-ddl-fortryd.sql).
-- Tilbagerulning af blokken fakta-laeseregel: politikkerne anon_read og auth_read på fact får reglen fra før, og indekset og funktionen
-- fjernes. Ingen data røres. Rækkefølgen er bundet: politikkerne først, for de afhænger af funktionen. Skal køres i ÉN transaktion
-- (psql -1, eller tools/fakta-laeseregel-ddl/koer-blok.zsh fortryd-ddl). Kør ikke db-rls.sql fra en udgave med reglen bagefter.
drop policy if exists anon_read on public.fact;
create policy anon_read on public.fact for select to anon
  using (public.entitet_offentlig(subjekt_type, subjekt_id));
drop policy if exists auth_read on public.fact;
create policy auth_read on public.fact for select to authenticated
  using (public.entitet_offentlig(subjekt_type, subjekt_id));
DROP INDEX IF EXISTS public.ix_conclusion_fakta_tilbagetrukne;
DROP FUNCTION IF EXISTS private.fakta_tilbagetrukne();
