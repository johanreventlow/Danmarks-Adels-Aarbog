-- #622: tilbagerulning af adgangsreglen. De tre funktioner ordret fra db-rls.sql i af705c35 (prods kroppe før blokkene).
-- CREATE OR REPLACE bevarer ejer og rettigheder. Køres af koer-blok.zsh fortryd-ddl i én transaktion.
create or replace function public.person_offentlig(pid bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  -- FAIL-CLOSED på levende: 'levende = false' udelukker også NULL (NULL = false → NULL → ej true),
  -- så en person hvor levende aldrig blev sat ikke lækker. privat: NULL behandles som ikke-privat.
  -- staged (K2-kuratering): en ny udgaves poster skjules indtil redaktør har matchet dem; NULL =
  -- ikke-staget = synlig (kun loaderen sætter TRUE, så NULL-default er sikkert her). Cascader til
  -- fact/relation/narrative via entitet_offentlig (F-02c) — ét ændringspunkt for hele PII-fladen.
  -- #415: rækken er desuden skjult, hvis et andet medlem af dens samme_som-gruppe er levende/privat
  -- (person_gruppe_skjult, schema.sql) — en ældre udgaves alias må ikke vise en nulevende. staged smitter ikke.
  select exists (
    select 1 from public.person p
    where p.id = pid and p.levende = false
      and coalesce(p.privat, false) = false
      and coalesce(p.staged, false) = false
  ) and not public.person_gruppe_skjult(pid);
$$;
create or replace function public.family_offentlig(fid bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.family_member fm where fm.family_id = fid
  ) and not exists (
    select 1 from public.family_member fm
    where fm.family_id = fid and not public.person_offentlig(fm.person_id)
  );
$$;
create or replace function public.entitet_offentlig(p_type text, p_id bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select case
    when p_type = 'person' then public.person_offentlig(p_id)
    when p_type = 'family' then public.family_offentlig(p_id)
    -- media: fakta/noter/narrativer/relationer/tekst-henvisninger følger mediets EGEN
    -- synlighed — BEGGE dimensioner. MM-01 (2026-08-06) skærpede grenen fra ubetinget true
    -- til media_rettigheder_ok og tog dermed kun rettighedsdimensionen med; GDPR-dimensionen
    -- faldt bort ét lag inde. Et rettighedsfrigivet billede af en LEVENDE person var derfor
    -- selv usynligt for gæster, mens dets fakta (fotograf, kreditlinje, datering ...) var
    -- læsbare. Nu er reglen den samme som for media-rækken selv (invariant 8, fail-closed).
    -- Målt i prod 2026-09-20 før ændringen: 0 af 13 medier var skjulte, så ingen række
    -- skifter synlighed i dag — men klassen var reel.
    -- Redaktionen ser fortsat alt via det additive redaktion_read-lag.
    when p_type = 'media' then public.media_synlig_anon(p_id)
    -- det faste ikke-PII-entitetssæt (sted/gods/våben/linje/organisation/begivenhed/kilde/arkiv)
    when p_type in ('place','estate','coat_of_arms','slaegt','lineage','organisation',
                    'historical_event','source','repository') then true
    else false  -- ukendt/fejlstavet type → fail-closed
  end;
$$;
