-- Opdigtet profil og hjælpere til testene af databaseudkastet for ældre udgaver (test-ny-udgave-klassisk.sql).
-- Kræver rygrad-fixture.sql først. Alle navne er opdigtede.

-- Rygradsprofilens indstillinger med de nye valg oveni.
CREATE FUNCTION pg_temp.kl_config(p_valg jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT p.writer_config||p_valg FROM pg_temp.rygrad_profil() p
$$;
CREATE FUNCTION pg_temp.kl_tjek(p_navn text,p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'TEST_FAILED: %',p_navn; END IF;
  RAISE NOTICE 'OK %',p_navn;
END $$;
CREATE FUNCTION pg_temp.kl_fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql; RETURN NULL;
EXCEPTION WHEN OTHERS THEN RETURN split_part(SQLERRM,':',1);
END $$;
