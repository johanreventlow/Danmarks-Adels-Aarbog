-- Efterkontrol af blokken tillaeg-kerne: kan tillæggets opsætning læses for hver eneste import? private.import_tillaeg_config kaldes, når en import vises,
-- skjules eller fortrydes, og den fejler, hvis en import nævner en profil, der ikke findes. Køres af koer-blok.zsh i en READ ONLY-transaktion.
-- Udskriver kun antal; ved fejl kun importens id. Fejlkoder (ERRCODE 55000):
--   TK_EFTER_PROFIL    for de nævnte importer kan opsætningen ikke læses; de kan hverken skjules eller fortrydes
--   TK_EFTER_TILLAEG   en import er allerede et tillæg, eller der ligger et udgivelsesbevis; lige efter blokken må der ikke være nogen
\set ON_ERROR_STOP on
DO $tk_efter$
DECLARE r record; v_fejl text[] := '{}'; v_tillaeg text[] := '{}'; v_antal integer := 0; v_kort integer := 0;
BEGIN
  FOR r IN SELECT i.id, EXISTS (SELECT 1 FROM private.creation_import_disposition d WHERE d.import_id = i.id AND d.person_id IS NOT NULL) AS kort FROM private.creation_import i ORDER BY i.id LOOP
    v_antal := v_antal + 1; v_kort := v_kort + r.kort::integer;
    BEGIN
      IF private.import_tillaeg_config(r.id) IS NOT NULL THEN v_tillaeg := v_tillaeg || r.id::text; END IF;
    EXCEPTION WHEN raise_exception OR object_not_in_prerequisite_state THEN v_fejl := v_fejl || r.id::text;
    END;
  END LOOP;
  IF v_fejl <> '{}' THEN RAISE EXCEPTION 'TK_EFTER_PROFIL: %', array_to_string(v_fejl, ', ') USING ERRCODE = '55000'; END IF;
  IF v_tillaeg <> '{}' OR EXISTS (SELECT 1 FROM private.tillaeg_udgivelse) THEN
    RAISE EXCEPTION 'TK_EFTER_TILLAEG: %', coalesce(nullif(array_to_string(v_tillaeg, ', '), ''), 'udgivelsesbevis') USING ERRCODE = '55000'; END IF;
  PERFORM set_config('tkddl.importer', v_antal::text, true), set_config('tkddl.kort', v_kort::text, true);
END
$tk_efter$;
SELECT 'ANTAL importer ' || current_setting('tkddl.importer');
SELECT 'ANTAL importer_med_personkort ' || current_setting('tkddl.kort');
SELECT 'OK efter_kerne: opsætningen kan læses for alle importer, og ingen af dem er et tillæg';
