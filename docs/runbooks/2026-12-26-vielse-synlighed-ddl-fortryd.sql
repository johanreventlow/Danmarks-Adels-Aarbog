-- Tilbagerulning af blokken vielse-synlighed: politikkerne anon_read og auth_read på fact, citation og note får reglen fra §115, og funktionen
-- fjernes. Ingen data røres. Rækkefølgen er bundet: politikkerne først, for de afhænger af funktionen. Skal køres i ÉN transaktion (psql -1, eller
-- tools/vielse-synlighed-ddl/koer-blok.zsh fortryd-ddl). Kør ikke db-rls.sql fra en udgave med reglen bagefter.
drop policy if exists anon_read on public.fact;
create policy anon_read on public.fact for select to anon
  using (public.entitet_offentlig(subjekt_type, subjekt_id)
    and not (id = any ((select private.fakta_tilbagetrukne())::bigint[])));
drop policy if exists auth_read on public.fact;
create policy auth_read on public.fact for select to authenticated
  using (public.entitet_offentlig(subjekt_type, subjekt_id)
    and not (id = any ((select private.fakta_tilbagetrukne())::bigint[])));
drop policy if exists anon_read on public.citation;
create policy anon_read on public.citation for select to anon
  using (exists (select 1 from public.assertion a where a.id = assertion_id));
drop policy if exists auth_read on public.citation;
create policy auth_read on public.citation for select to authenticated
  using (exists (select 1 from public.assertion a where a.id = assertion_id));
drop policy if exists anon_read on public.note;
create policy anon_read on public.note for select to anon
  using (
    coalesce(privat, false) = false
    and case
      -- note på et faktum/relation arver targetets synlighed (cascade gennem dets RLS)
      when target_type = 'fact'     then exists (select 1 from public.fact f     where f.id = target_id)
      when target_type = 'relation' then exists (select 1 from public.relation r where r.id = target_id)
      -- note på en entitet (person/family/sted/…): entitets-reglen, fail-closed på ukendt
      else public.entitet_offentlig(target_type, target_id)
    end
  );
drop policy if exists auth_read on public.note;
create policy auth_read on public.note for select to authenticated
  using (
    coalesce(privat,false)=false
    and case
      when target_type = 'fact'     then exists (select 1 from public.fact f     where f.id = target_id)
      when target_type = 'relation' then exists (select 1 from public.relation r where r.id = target_id)
      else public.entitet_offentlig(target_type, target_id)
    end
  );
DROP FUNCTION IF EXISTS private.family_par_offentligt(bigint);
