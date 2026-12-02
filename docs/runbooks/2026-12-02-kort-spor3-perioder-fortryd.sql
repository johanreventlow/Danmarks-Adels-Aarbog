-- Kortvisning spor 3: FORTRYD blokken `kort-spor3-perioder` (db-migrations.sql). Genskaber prods tilstand før blokken,
-- dvs. ved SQL-basen 8863284f (prod efter §72, sidekort-424): ingen trigger, ingen læser, skip_cols for relation tom,
-- ingen CHECK på period_type, de fem periodefelter NULL på alle relationer og red_ret_ejerforhold med sin gamle
-- validering (regex). Afprøvet af tests/sql/test-kort-perioder-upgrade.sh (trin 8).
--
-- Kørsel: ÉN transaktion, kun på projektejerens ja. Filen har ingen BEGIN/COMMIT:
--   psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-02-kort-spor3-perioder-fortryd.sql
--   eller via Supabase-MCP (`supabase-write`) `apply_migration` med filens indhold. Ikke `execute_sql`: den kører i en
--   read-only transaktion.
-- NOTIFY pgrst er ikke nødvendig (red_ret_ejerforhold beholder signatur og ACL; de to droppede funktioner er private).
-- Bagefter skal verify-enheden `kort-spor3-perioder` være RØD igen med
-- »FEJL: kort-spor3-perioder — private.laes_periode(text) eller private.relation_periode_laes() mangler«.
--
-- Hvad filen gør, i rækkefølge:
--   1. lock_timeout 2 s og statement_timeout 30 s (SET LOCAL; nulstilles sidst, så intet efter filen arver dem).
--   2. Vagt: triggeren trg_relation_periode skal findes. Ellers KORT_PERIODER_FORTRYD_IKKE_DEPLOYET (SQLSTATE 55000),
--      og hele transaktionen rulles tilbage. En anden kørsel fejler derfor rent og ændrer intet.
--   3. DROP TRIGGER trg_relation_periode (først, så den ikke genberegner felterne i trin 4).
--   4. De fem felter NULL på alle relationer, hvor et af dem er sat. Mens skip_cols endnu nævner felterne, logger
--      log_change ikke ændringen (som blokkens engangsberegning); ingen ændringssæt.
--   5. skip_cols for relation tilbage til '{}' (som før blokken).
--   6. DROP CONSTRAINT relation_period_type_chk.
--   7. red_ret_ejerforhold som ved 8863284f (sidste definition i db-migrations.sql, ordret), med REVOKE/GRANT som dér.
--   8. DROP private.relation_periode_laes() og private.laes_periode(text). Ingen CASCADE.
-- Testen viser, at kataloget efter blok + fortryd er lig basens katalog før blokken (inspect-catalog-parity.sql, ingen
-- undtagelser), at alle relationsrækker og loggen er som før blokken, og at et ældre red_ret_ejerforhold-sæt fra før
-- blokken (og et sæt skrevet, mens blokken stod) stadig fortrydes uden force. Blokken kan deployes igen bagefter.
--
-- Data skrevet efter blokken bliver stående: tekstrettelser af ejerforhold (periode_raw) og deres påstande. Felterne
-- nulstilles, og loaderen til hændelser læser dem ikke. Web og mobil læser ikke felterne (kortet læser periode_raw i
-- packages/core/src/ejerraekke.ts) og skal ikke rulles tilbage. Den gamle validering afviser igen en periode uden
-- årstal (»-†«, »†«) og kender ikke U+2011 som bindestreg.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
DO $fortryd_kort_spor3_vagt$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.relation'::regclass AND tgname = 'trg_relation_periode') THEN
    RAISE EXCEPTION 'KORT_PERIODER_FORTRYD_IKKE_DEPLOYET: blokken kort-spor3-perioder er ikke i basen (trg_relation_periode mangler) — intet fortrudt'
      USING ERRCODE = '55000';
  END IF;
END $fortryd_kort_spor3_vagt$;
DROP TRIGGER trg_relation_periode ON public.relation;
UPDATE public.relation
   SET start_min = NULL, start_max = NULL, end_min = NULL, end_max = NULL, period_type = NULL
 WHERE start_min IS NOT NULL OR start_max IS NOT NULL OR end_min IS NOT NULL OR end_max IS NOT NULL
    OR period_type IS NOT NULL;
UPDATE public.version_pk_registry SET skip_cols = '{}' WHERE tabel = 'relation';
ALTER TABLE public.relation DROP CONSTRAINT relation_period_type_chk;

-- 8863284f: red_ret_ejerforhold (sidste definition i db-migrations.sql, ordret).
CREATE OR REPLACE FUNCTION red_ret_ejerforhold(p_relation_id bigint, p_rolle text, p_periode_raw text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $ret_ejerforhold$
DECLARE v_per text := nullif(btrim(p_periode_raw), ''); v_r relation; v_est bigint; v_m text[]; v_a int; v_b int;
        v_valgt bigint; v_n int; v_c citation; v_ny bigint;
        v_roller constant text[] := ARRAY['ejer','medejer','panthaver','forpagter','lejer'];
BEGIN
  IF current_rolle() <> 'redaktion' THEN RAISE EXCEPTION 'Kun redaktion'; END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));
  SELECT * INTO v_r FROM relation r WHERE r.id = p_relation_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RELATION_FINDES_IKKE: relation % findes ikke', p_relation_id USING ERRCODE = 'P0002';
  END IF;
  IF v_r.subjekt_type IS DISTINCT FROM 'person' OR v_r.objekt_type IS DISTINCT FROM 'estate'
     OR v_r.rolle IS NULL OR NOT (v_r.rolle = ANY (v_roller))
     OR p_rolle IS NULL OR NOT (p_rolle = ANY (v_roller)) THEN
    RAISE EXCEPTION 'EJERFORHOLD_ROLLE: kun et forhold person → gods med en af rollerne ejer, medejer, panthaver, forpagter og lejer kan rettes (relation % er % → %, rolle %; ny rolle %)',
      p_relation_id, v_r.subjekt_type, v_r.objekt_type, v_r.rolle, p_rolle USING ERRCODE = '23514';
  END IF;
  v_est := v_r.objekt_id;
  -- Godsets række først, så relationen, som læses igen efter låsen.
  PERFORM 1 FROM estate e WHERE e.id = v_est FOR SHARE;
  SELECT * INTO v_r FROM relation r WHERE r.id = p_relation_id FOR UPDATE;
  IF NOT FOUND OR v_r.objekt_type IS DISTINCT FROM 'estate' OR v_r.objekt_id IS DISTINCT FROM v_est
     OR v_r.subjekt_type IS DISTINCT FROM 'person' OR v_r.rolle IS NULL OR NOT (v_r.rolle = ANY (v_roller)) THEN
    RAISE EXCEPTION 'ESTATE_FLYT_SAMTIDIG: relation % blev ændret undervejs; prøv igen', p_relation_id USING ERRCODE = '40001';
  END IF;
  IF EXISTS (SELECT 1 FROM estate e WHERE e.id = v_est AND e.slags = 'ikke_gods') THEN
    RAISE EXCEPTION 'ESTATE_IKKE_GODS: gods % er markeret »ikke et gods« og kan ikke have ejerforhold rettet', v_est
      USING ERRCODE = '23514';
  END IF;
  IF v_per IS NOT NULL THEN
    IF v_per !~ '\d{3,4}' THEN
      RAISE EXCEPTION 'EJERFORHOLD_PERIODE: perioden »%« indeholder intet årstal', v_per USING ERRCODE = '22023';
    END IF;
    v_m := regexp_match(v_per, '^(\d{4})\s*[-–—]\s*(\d{2}|\d{4})$');
    IF v_m IS NOT NULL THEN
      v_a := v_m[1]::int;
      v_b := CASE WHEN length(v_m[2]) = 2 THEN (v_a / 100) * 100 + v_m[2]::int ELSE v_m[2]::int END;
      IF v_a > v_b THEN
        RAISE EXCEPTION 'EJERFORHOLD_PERIODE: perioden »%« slutter før den starter', v_per USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;
  IF p_rolle = v_r.rolle AND v_per IS NOT DISTINCT FROM v_r.periode_raw THEN
    RAISE EXCEPTION 'EJERFORHOLD_UAENDRET: relation % har allerede rollen % og perioden »%«', p_relation_id, p_rolle, v_per
      USING ERRCODE = '22023';
  END IF;
  -- Kilden: den afklarede konklusions valgte påstand skal have præcis én citation (ellers gætter vi ikke).
  -- Konklusionen låses (FOR UPDATE), så en samtidig omvalg ikke kan slippe forbi mellem læsning og omstilling, og den valgte
  -- påstand skal høre til netop denne relation (en korrupt konklusion må ikke give en andens citation).
  SELECT k.valgt_assertion_id INTO v_valgt FROM conclusion k
   WHERE k.target_type = 'relation' AND k.target_id = p_relation_id AND k.status = 'afklaret' FOR UPDATE;
  IF v_valgt IS NULL THEN
    RAISE EXCEPTION 'EJERFORHOLD_KILDE_UKLAR: ejerforhold % har ingen afklaret konklusion med en valgt påstand', p_relation_id
      USING ERRCODE = '23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM assertion a WHERE a.id = v_valgt AND a.target_type = 'relation' AND a.target_id = p_relation_id) THEN
    RAISE EXCEPTION 'EJERFORHOLD_KILDE_UKLAR: konklusionen for ejerforhold % vælger en påstand, der ikke hører til forholdet', p_relation_id
      USING ERRCODE = '23514';
  END IF;
  SELECT count(*) INTO v_n FROM citation c WHERE c.assertion_id = v_valgt;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'EJERFORHOLD_KILDE_UKLAR: den valgte påstand for ejerforhold % har % citationer; præcis én kræves',
      p_relation_id, v_n USING ERRCODE = '23514';
  END IF;
  SELECT c.* INTO v_c FROM citation c WHERE c.assertion_id = v_valgt;

  PERFORM begin_change_set('red_ret_ejerforhold',
    format('Rettede ejerforhold %s til %s%s', p_relation_id, p_rolle, coalesce(' ' || v_per, '')), 'estate', v_est);
  INSERT INTO assertion(target_type, target_id, vaerdi_tekst, date_raw, uforanderlig)
    VALUES ('relation', p_relation_id, p_rolle, v_per, false)
    RETURNING id INTO v_ny;
  INSERT INTO citation(assertion_id, source_id, side, citat_tekst, kvalitet)
    VALUES (v_ny, v_c.source_id, v_c.side, v_c.citat_tekst, v_c.kvalitet);
  UPDATE conclusion SET valgt_assertion_id = v_ny, status = 'afklaret',
         blaastemplet_af = 'Redaktør (godsoprydning fase 2)', blaastemplet_naar = current_date
   WHERE target_type = 'relation' AND target_id = p_relation_id;
  UPDATE relation SET rolle = p_rolle, periode_raw = v_per WHERE id = p_relation_id;
  RETURN v_ny;
END
$ret_ejerforhold$;
REVOKE ALL ON FUNCTION public.red_ret_ejerforhold(bigint,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.red_ret_ejerforhold(bigint,text,text) TO authenticated;

DROP FUNCTION private.relation_periode_laes();
DROP FUNCTION private.laes_periode(text);
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
