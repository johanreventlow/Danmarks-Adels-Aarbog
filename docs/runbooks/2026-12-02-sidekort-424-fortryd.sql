-- Fortrydelse af blokken sidekort-424 (#424): genskaber prods private.source_pdf_side fra 65c97c27 (main efter
-- #566, i prod 2/12 §70), hvor et trykt interval omregnes ud fra enderne alene. Samme signatur og ACL; ingen data.
-- Kør i ÉN transaktion mod prod (psql -1 -v ON_ERROR_STOP=1 -f …); NOTIFY pgrst er ikke nødvendig (privat
-- funktion, ingen ny signatur). Web er uændret og rulles ikke tilbage. Afprøvet af tests/sql/test-sidekort-424-upgrade.sh: kataloget efter
-- blok → fortryd er prods katalog før blokken.
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE FUNCTION private.source_pdf_side(p_source_id bigint, p_trykt text)
RETURNS text
LANGUAGE plpgsql STABLE SECURITY INVOKER
SET search_path = public, pg_catalog
AS $$
DECLARE
  v_navn text;
  v_kort jsonb;
  v_norm text;
  v_m text[];
  v_a text;
  v_b text;
  v_ender bigint[];
  v_pdf bigint[] := ARRAY[]::bigint[];
  v_t bigint;
  v_n bigint;
  v_p bigint;
BEGIN
  IF p_trykt IS NULL THEN RETURN NULL; END IF;
  v_norm := replace(regexp_replace(p_trykt, '[[:space:] ]', '', 'g'), '–', '-');
  v_m := regexp_match(v_norm, '^([0-9]+)(?:-([0-9]+))?$');
  IF v_m IS NOT NULL THEN
    v_a := ltrim(v_m[1], '0');
    v_b := ltrim(v_m[2], '0');
    v_norm := CASE WHEN v_m[2] IS NULL OR v_a = v_b THEN v_a ELSE v_a || '-' || v_b END;
  END IF;
  SELECT coalesce(s.udgave, s.titel, s.id::text), s.sidekort INTO v_navn, v_kort
    FROM public.source s WHERE s.id = p_source_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'KILDE_UKENDT: kilden % findes ikke (side »%«)', coalesce(p_source_id::text, 'NULL'), p_trykt
      USING ERRCODE = '22023';
  END IF;
  IF v_m IS NULL OR v_norm !~ '^[1-9][0-9]{0,8}(-[1-9][0-9]{0,8})?$' THEN
    RAISE EXCEPTION 'KILDE_SIDE_UGYLDIG: »%« er ikke en trykt side i % (skriv fx 55 eller 55-56)', p_trykt, v_navn
      USING ERRCODE = '22023';
  END IF;
  v_m := regexp_match(v_norm, '^([0-9]+)(?:-([0-9]+))?$');
  v_ender := ARRAY[v_m[1]::bigint] || CASE WHEN v_m[2] IS NULL THEN ARRAY[]::bigint[] ELSE ARRAY[v_m[2]::bigint] END;
  IF cardinality(v_ender) = 2 AND v_ender[1] > v_ender[2] THEN
    RAISE EXCEPTION 'KILDE_SIDE_UGYLDIG: intervallet »%« i % er omvendt', p_trykt, v_navn
      USING ERRCODE = '22023';
  END IF;
  IF v_kort IS NULL THEN RETURN v_norm; END IF;
  FOREACH v_t IN ARRAY v_ender LOOP
    SELECT count(*), min((e ->> 'pdf_fra')::bigint + v_t - (e ->> 'trykt_fra')::bigint) INTO v_n, v_p
      FROM jsonb_array_elements(v_kort) e
     WHERE v_t BETWEEN (e ->> 'trykt_fra')::bigint
                   AND (e ->> 'trykt_fra')::bigint + (e ->> 'pdf_til')::bigint - (e ->> 'pdf_fra')::bigint;
    IF v_n = 0 THEN
      RAISE EXCEPTION 'KILDE_SIDE_UDEN_FOR_SIDEKORT: side % (af »%«) findes ikke i sidekortet for %', v_t, p_trykt, v_navn
        USING ERRCODE = '22023';
    ELSIF v_n > 1 THEN
      RAISE EXCEPTION 'KILDE_SIDE_FLERTYDIG: side % (af »%«) står flere steder i sidekortet for %', v_t, p_trykt, v_navn
        USING ERRCODE = '22023';
    END IF;
    v_pdf := v_pdf || v_p;
  END LOOP;
  IF cardinality(v_pdf) = 1 THEN RETURN v_pdf[1]::text; END IF;
  -- Et sidekort, hvis trykt_fra ikke stiger, kan vende et stigende trykt interval om i PDF'en. Gættes ikke.
  IF v_pdf[1] > v_pdf[2] THEN
    RAISE EXCEPTION 'KILDE_SIDE_FLERTYDIG: intervallet »%« ligger omvendt i sidekortet for % (PDF % før %)',
      p_trykt, v_navn, v_pdf[2], v_pdf[1]
      USING ERRCODE = '22023';
  END IF;
  RETURN v_pdf[1]::text || '-' || v_pdf[2]::text;
END $$;
REVOKE ALL ON FUNCTION private.source_pdf_side(bigint,text) FROM PUBLIC,anon,authenticated,service_role;
SET LOCAL lock_timeout TO DEFAULT;
SET LOCAL statement_timeout TO DEFAULT;
