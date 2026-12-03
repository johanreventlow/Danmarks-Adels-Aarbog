-- Kortvisning spor 2: FORTRYD DDL-blokken `kort-spor2-koordinater` (db-migrations.sql), FØR der er skrevet data med den.
-- Genskaber prods katalog før blokken, dvs. ved SQL-basen c482e3c2 (main efter #580, prod efter §78): ingen
-- koord_kilde/wikidata_qid/koord_sikkerhed på place, ingen godssted_id på estate, ingen CHECK'er, triggere, indeks eller
-- private funktioner fra blokken og ingen vocab-rækker i place_type/koord_kilde/koord_sikkerhed. Afprøvet af
-- tests/sql/test-kort-spor2-upgrade.sh (trin 8).
--
-- Hvornår: kun hvis DDL'en skal ud igen, før datablokken (spec G.3) har skrevet. Har et gods et godssted_id, eller har
-- et sted en anden proveniens end blokkens backfill (koord_kilde ≠ 'ukendt', koord_sikkerhed ≠ 'sikker' eller et
-- wikidata_qid), afviser filen (KORT_SPOR2_DATA_FINDES); så bliver DDL'en liggende, og data fortrydes klynge for klynge med
-- fortryd-runbooken (spec G.4-5). Koordinater med backfillens proveniens ('ukendt'/'sikker') fandtes før blokken og bliver
-- stående (kun proveniens-kolonnerne forsvinder). Web og mobil rulles tilbage FØR denne fil køres, hvis en klientversion læser de nye
-- kolonner (spec G.5, review H12); ellers fejler deres forespørgsler, når kolonnerne forsvinder.
--
-- Kørsel: ÉN transaktion, kun på projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-03-kort-spor2-ddl-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- NOTIFY pgrst, 'reload schema' bagefter: place og estate mister kolonner, som PostgREST's skemacache ellers stadig kender.
-- Bagefter skal verify-enheden `kort-spor2-koordinater` være RØD igen med
-- »FEJL: kort-spor2-koordinater — place.koord_kilde/wikidata_qid/koord_sikkerhed (text) og estate.godssted_id (bigint)
-- mangler eller er ikke NULL-bare uden default«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: alle fire kolonner skal findes. Ellers KORT_SPOR2_FORTRYD_IKKE_DEPLOYET (SQLSTATE 55000), og hele
--      transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet.
--   3. LOCK TABLE place, estate IN SHARE ROW EXCLUSIVE MODE (under lock_timeout 2 s): ingen writer kan skrive et
--      godssted eller en proveniens mellem vagten og DROP'erne. Står efter vagt 2, så en ikke-deployet base afvises uden lås.
--   3b. Vagt (egen sætning, så den først læser kolonnerne, når de findes): ingen data må gå tabt. Afviser med
--      KORT_SPOR2_DATA_FINDES (SQLSTATE 55000), intet ændret, hvis et gods har godssted_id, eller et sted har en
--      koord_kilde ≠ 'ukendt', et wikidata_qid eller en koord_sikkerhed ≠ 'sikker'. Blokkens egen backfill
--      (eksisterende koordinater → 'ukendt'/'sikker') er ikke data: den forsvinder med kolonnerne og kan gentages.
--   4. DROP TRIGGER trg_place_domaene og trg_estate_godssted.
--   5. DROP de seks private funktioner (inventaret, kernen og triggerfunktionerne). Ingen CASCADE.
--   6. DROP INDEX estate_godssted_id_idx.
--   7. DROP CONSTRAINT place_latlon_par, place_koord_proveniens, place_omraade_uden_koord, place_qid_form og
--      place_ikke_egen_foraelder.
--   8. DROP COLUMN estate.godssted_id (fremmednøglen estate_godssted_id_fkey følger med) og place.koord_kilde,
--      wikidata_qid og koord_sikkerhed.
--   9. Vokabularets tre schemes (place_type, koord_kilde, koord_sikkerhed) slettes; c482e3c2 har ingen af dem. Uden
--      ændringssæt (som blokkens INSERT), så intet logges.
-- place.type bliver stående (kolonnen fandtes før blokken); værdierne i den røres ikke. Ændringssæt skrevet, mens blokken
-- stod, fortrydes fortsat uden force: fortryd skriver kun snapshottets kolonner, der findes (testen fortryder et
-- red_saet_estate-sæt med godssted_id i snapshottet efter denne fil). Blokken kan deployes igen bagefter.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_kort_spor2_vagt$
BEGIN
  IF (SELECT count(*) FROM pg_attribute a
       WHERE (a.attrelid, a.attname) IN (('public.place'::regclass, 'koord_kilde'), ('public.place'::regclass, 'wikidata_qid'),
                                         ('public.place'::regclass, 'koord_sikkerhed'), ('public.estate'::regclass, 'godssted_id'))
         AND a.attnum > 0 AND NOT a.attisdropped) <> 4 THEN
    RAISE EXCEPTION 'KORT_SPOR2_FORTRYD_IKKE_DEPLOYET: blokken kort-spor2-koordinater er ikke i basen (kolonnerne mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_kort_spor2_vagt$;
LOCK TABLE public.place, public.estate IN SHARE ROW EXCLUSIVE MODE;
DO $fortryd_kort_spor2_data$
DECLARE v_godser bigint; v_steder bigint;
BEGIN
  SELECT count(*) INTO v_godser FROM public.estate e WHERE e.godssted_id IS NOT NULL;
  SELECT count(*) INTO v_steder FROM public.place p
   WHERE p.koord_kilde IS DISTINCT FROM 'ukendt' AND p.koord_kilde IS NOT NULL
      OR p.wikidata_qid IS NOT NULL
      OR (p.koord_sikkerhed IS NOT NULL AND p.koord_sikkerhed <> 'sikker');
  IF v_godser > 0 OR v_steder > 0 THEN
    RAISE EXCEPTION 'KORT_SPOR2_DATA_FINDES: % godser har godssted_id, og % steder har en koordinat-proveniens fra efter blokken — intet fortrudt',
      v_godser, v_steder
      USING ERRCODE = '55000',
            HINT = 'Fortryd først datablokkens klynger (fortryd-runbooken, spec G.4), eller lad DDL''en ligge (spec G.5).';
  END IF;
END $fortryd_kort_spor2_data$;
DROP TRIGGER trg_place_domaene ON public.place;
DROP TRIGGER trg_estate_godssted ON public.estate;
DROP FUNCTION private.place_henvisninger(bigint);
DROP FUNCTION private.place_henvisning_par();
DROP FUNCTION private.opret_godssted(bigint[],text,bigint,text,bigint);
DROP FUNCTION private.saet_stedkoordinat(bigint,double precision,double precision,text,text,text,text);
DROP FUNCTION private.validate_estate_godssted();
DROP FUNCTION private.validate_place_domaene();
DROP INDEX public.estate_godssted_id_idx;
ALTER TABLE public.place DROP CONSTRAINT place_latlon_par;
ALTER TABLE public.place DROP CONSTRAINT place_koord_proveniens;
ALTER TABLE public.place DROP CONSTRAINT place_omraade_uden_koord;
ALTER TABLE public.place DROP CONSTRAINT place_qid_form;
ALTER TABLE public.place DROP CONSTRAINT place_ikke_egen_foraelder;
ALTER TABLE public.estate DROP COLUMN godssted_id;
ALTER TABLE public.place
  DROP COLUMN koord_kilde,
  DROP COLUMN wikidata_qid,
  DROP COLUMN koord_sikkerhed;
DELETE FROM public.vocab WHERE scheme IN ('place_type','koord_kilde','koord_sikkerhed');
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
