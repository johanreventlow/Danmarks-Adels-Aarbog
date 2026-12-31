-- Efterkontrol af blokken tillaeg-nye-personer: kan tillæggets opsætning stadig læses for hver eneste import, og siger redaktionens rollekontrol nej til gæst
-- og medlem? Funktionen, der lukker en frist, kaldes ikke her: en lukket frist kan aldrig åbnes igen. Verify-enheden kontrollerer dens krop og rettigheder, og
-- det første, den gør, er rollekontrollen. Resten af det, gæst og medlem kan se og kalde, prøver gaest-tillaeg-kerne.sql. Køres af koer-blok.zsh i en READ ONLY-
-- transaktion. Der må gerne være tillæg i basen: kernen kan have været i brug, før blokken kom. Udskriver kun antal; ved fejl kun importens id eller kalderens
-- navn. Fejlkoder (ERRCODE 55000):
--   TN_EFTER_PROFIL   for de nævnte importer kan opsætningen ikke læses; de kan hverken skjules eller fortrydes
--   TN_EFTER_ADGANG   rollekontrollen lader en gæst eller et medlem komme igennem
\set ON_ERROR_STOP on
DO $tn_efter$
DECLARE r record; v_fejl text[] := '{}'; v_tillaeg integer := 0; v_antal integer := 0; v_kalder text;
BEGIN
  FOR r IN SELECT id FROM private.creation_import ORDER BY id LOOP
    v_antal := v_antal + 1;
    BEGIN
      IF private.import_tillaeg_config(r.id) IS NOT NULL THEN v_tillaeg := v_tillaeg + 1; END IF;
    EXCEPTION WHEN raise_exception OR object_not_in_prerequisite_state THEN v_fejl := v_fejl || r.id::text;
    END;
  END LOOP;
  IF v_fejl <> '{}' THEN RAISE EXCEPTION 'TN_EFTER_PROFIL: %', array_to_string(v_fejl, ', ') USING ERRCODE = '55000'; END IF;
  FOREACH v_kalder IN ARRAY ARRAY['gæst', 'medlem'] LOOP
    -- Medlemmet: en uid uden profil, som current_rolle() giver rollen medlem.
    PERFORM set_config('request.jwt.claim.sub', CASE v_kalder WHEN 'gæst' THEN '' ELSE '00000000-0000-0000-0000-000000000001' END, true), set_config('request.jwt.claims', '', true);
    BEGIN
      PERFORM private.require_reimport_writer_editor();
      RAISE EXCEPTION 'TN_EFTER_ADGANG: %', v_kalder USING ERRCODE = '55000';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'REIMPORT_WRITER_ROLE_FORBIDDEN' THEN RAISE; END IF;
    END;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', '', true), set_config('tkddl.importer', v_antal::text, true), set_config('tkddl.tillaeg', v_tillaeg::text, true);
END
$tn_efter$;
SELECT 'ANTAL importer ' || current_setting('tkddl.importer');
SELECT 'ANTAL importer_der_er_tillaeg ' || current_setting('tkddl.tillaeg');
SELECT 'OK efter_nye: opsætningen kan læses for alle importer, og rollekontrollen siger nej til gæst og medlem';
