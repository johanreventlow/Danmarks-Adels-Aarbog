-- 7b L1b: vagten bag kædens flag --lokal-kopi. Køres i SAMME session som arbejdet, før det: psql får den som første -f, og apply_reimport.R kører
-- den på hver ny forbindelse. Læser kun; skriver intet ud. Fejler, medmindre serveren selv svarer, at
--   * forbindelsen er en unix-socket (inet_server_addr er tom; en socket, der er en tunnel til en server over TCP, afvises dermed),
--   * rollen er superbruger (det er rollen på en lokal kopi; Supabase giver aldrig brugeren en superbruger), og
--   * basen ikke er `postgres` eller en skabelon (prods base hedder `postgres`; en kopi har sit eget navn).
DO $vagt$
BEGIN
  IF inet_server_addr() IS NOT NULL OR inet_client_addr() IS NOT NULL THEN
    RAISE EXCEPTION 'KAEDE_LOKAL_KOPI_AFVIST: serveren svarer ikke over en lokal unix-socket';
  ELSIF current_setting('is_superuser') <> 'on' THEN
    RAISE EXCEPTION 'KAEDE_LOKAL_KOPI_AFVIST: rollen er ikke superbruger, som den er på en lokal kopi';
  ELSIF current_database() IN ('postgres','template0','template1') THEN
    RAISE EXCEPTION 'KAEDE_LOKAL_KOPI_AFVIST: basen skal være en kopi med sit eget navn';
  END IF;
END
$vagt$;
