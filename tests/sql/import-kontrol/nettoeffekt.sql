-- tests/sql/import-kontrol/nettoeffekt.sql — skrivelistens nettoeffekt pr. (tabel, pk), delt af sammenlign.sql (Task 8)
-- og indholdshash.sql (Task 9), så de to værktøjer bruger samme regel. Indlæses med \ir inde i kalderens transaktion.
-- Kræver psql-variablerne import_id, g_foer og g_efter (vinduet id > g_foer AND id <= g_efter; indholdshash.sql bruger
-- hele importen). Opretter TEMP TABLE ik_liste (ON COMMIT DROP) med én række pr. (tabel, pk) i vinduet.
-- Nettoeffekten pr. (tabel, pk) på listen, rækkerne ordnet efter id (seq starter forfra pr. batch):
--   første op INSERT, sidste op DELETE                → ingen (kun lovlig for klassen midlertidig i én batch, fx kvitteringerne);
--   første op INSERT, ellers                          → NY;
--   første op UPDATE/DELETE, sidste op DELETE         → SLETTET (rækken fandtes før);
--   ellers (kun UPDATE, eller DELETE … INSERT)        → ÆNDRET.
-- Kolonner: tabel, pk, foerste, sidste, after_sha (seneste listerækkes after_sha256), sidste_id, audit (mindst én
-- listerække har klassen audit), kun_midlertidig, en_batch, n (antal listerækker), netto.
CREATE TEMP TABLE ik_liste ON COMMIT DROP AS
SELECT x.*, CASE WHEN x.foerste='INSERT' AND x.sidste='DELETE' THEN 'ingen'
                 WHEN x.foerste='INSERT' THEN 'NY'
                 WHEN x.sidste='DELETE' THEN 'SLETTET'
                 ELSE 'ÆNDRET' END AS netto
  FROM (SELECT w.tabel, w.pk,
               (array_agg(w.op ORDER BY w.id))[1] AS foerste,
               (array_agg(w.op ORDER BY w.id DESC))[1] AS sidste,
               (array_agg(w.after_sha256 ORDER BY w.id DESC))[1] AS after_sha,
               max(w.id) AS sidste_id,
               bool_or(w.klasse='audit') AS audit,
               bool_and(w.klasse='midlertidig') AS kun_midlertidig,
               count(DISTINCT w.batch_id)=1 AS en_batch,
               count(*) AS n
          FROM private.creation_import_write w
         WHERE w.id>:g_foer AND w.id<=:g_efter AND w.import_id=:'import_id'::uuid
         GROUP BY w.tabel, w.pk) x;
