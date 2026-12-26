-- Tilbagerulning af blokken vielse-tekst: politikkerne anon_read og auth_read på assertion og fact_stedform_laes på fact_stedform får reglen fra
-- §121, redaktion_read på fact_stedform fjernes, og funktionen fjernes. Ingen data røres. Rækkefølgen er bundet: politikkerne først, for de afhænger
-- af funktionen. Skal køres i ÉN transaktion (psql -1, eller tools/vielse-tekst-ddl/koer-blok.zsh fortryd-ddl). Kør ikke db-rls.sql fra en udgave
-- med reglen bagefter.
drop policy if exists anon_read on public.assertion;
create policy anon_read on public.assertion for select to anon
  using (
    (target_type = 'fact'     and exists (select 1 from public.fact f     where f.id = target_id))
    or (target_type = 'relation' and exists (select 1 from public.relation r where r.id = target_id))
  );
drop policy if exists auth_read on public.assertion;
create policy auth_read on public.assertion for select to authenticated
  using (
    (target_type = 'fact'     and exists (select 1 from public.fact f     where f.id = target_id))
    or (target_type = 'relation' and exists (select 1 from public.relation r where r.id = target_id))
  );
drop policy if exists redaktion_read on public.fact_stedform;
drop policy if exists fact_stedform_laes on public.fact_stedform;
create policy fact_stedform_laes on public.fact_stedform for select to anon, authenticated
  using (exists (select 1 from public.fact f where f.id = fact_stedform.fact_id));
DROP FUNCTION IF EXISTS private.er_kun_dato(text);
