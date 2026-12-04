# 7b L1a Task 10 (rettelsesrunde 1): eligibility-ledgeren exclusion-2018-20-v2 mod en base. Alt syntetisk; ledgerne
# ligger i en privat temp-mappe, og posttekst printes aldrig.
#
#   I1  en record uden person frikendes KUN, hvis den er importens egen (oprettet af den kørsel, der forankrede den
#       i r2-renditionen). En record, hvis person er slettet (red_slet_person sletter person_external_id, ikke
#       source_record), har også ingen person men er udelukket; det samme gælder en record forankret i en anden
#       rendition. Antallet af importens egne records uden person er et påkrævet, kontrolleret argument.
#   M3  dødsgrænsen er profilens (rendition_metadata.doedsgraense, default 1906); et givet flag skal være lig den;
#       strenge heltal; Python (load_ledger/check_ledger_edition) accepterer den skrevne ledger.
#
# Kræver en base som runner-input-integrationen (schema + db-rls). Python: /usr/bin/python3.
suppressPackageStartupMessages({ library(DBI); library(RPostgres); library(jsonlite) })

root <- normalizePath(file.path(dirname(sub("^--file=", "",
  grep("^--file=", commandArgs(), value = TRUE)[1L])), "../.."), mustWork = TRUE)
scripts_dir <- file.path(root, ".claude/skills/daa-extract/scripts")
stopifnot(nzchar(Sys.getenv("PGHOST")), nzchar(Sys.getenv("PGPORT")),
  nzchar(Sys.getenv("PGDATABASE")), nzchar(Sys.getenv("PGUSER")))
Sys.setenv(R_ENVIRON_USER = "/dev/null")
con <- dbConnect(Postgres(), dbname = Sys.getenv("PGDATABASE"), host = Sys.getenv("PGHOST"),
  port = Sys.getenv("PGPORT"), user = Sys.getenv("PGUSER"), password = Sys.getenv("PGPASSWORD"))
on.exit(dbDisconnect(con), add = TRUE)
q <- function(sql, params = list()) if (length(params)) dbGetQuery(con, sql, params = params) else dbGetQuery(con, sql)
e <- function(sql, params = list()) invisible(if (length(params)) dbExecute(con, sql, params = params) else dbExecute(con, sql))
run <- function(cmd, args) {
  out <- suppressWarnings(system2(cmd, args, stdout = TRUE, stderr = TRUE))
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = paste(out, collapse = "\n"))
}
sha_text <- function(x) digest::digest(x, algo = "sha256", serialize = FALSE)
PII <- "Syntetisk|Alfa|Bravo|Proevested"
R2_KEY <- "daa-2018-20-pdftotext-r2"

actor <- "6c150000-0000-4000-8000-000000000010"
e("INSERT INTO auth.users(id,email) VALUES($1,'t10f-elig@example.invalid') ON CONFLICT(id) DO NOTHING", list(actor))
e("INSERT INTO public.profiles(id,email,rolle,navn) VALUES($1,'t10f-elig@example.invalid','redaktion','Task 10 eligibility') ON CONFLICT(id) DO UPDATE SET rolle='redaktion'", list(actor))

repeat { source_id <- 167950000L + sample.int(800000L, 1L); if (nrow(q("SELECT 1 FROM public.source WHERE id=$1", list(source_id))) == 0L) break }
e("INSERT INTO public.source(id,titel,udgave,slags) VALUES($1,'Syntetisk eligibility v2','synthetic','DAA-udgave')", list(source_id))
new_run <- function(tag) q("INSERT INTO private.extraction_run(source_id,run_key,schema_version,extractor_version,profile_version,input_sha256,manifest) VALUES($1,$2,'fixture','fixture','fixture',$3,'{}') RETURNING id",
  list(source_id, paste0("t10f-", tag, "-", source_id), strrep("1", 64L)))$id[[1L]]
new_rend <- function(key) q("INSERT INTO private.source_rendition(source_id,rendition_key,rendition_kind,content_sha256,metadata) VALUES($1,$2,'pdf_text_layer',$3,'{}') RETURNING id",
  list(source_id, key, strrep("2", 64L)))$id[[1L]]
run_old <- new_run("old"); run_new <- new_run("new")
rend_r2 <- new_rend(R2_KEY); rend_r1 <- new_rend("syntetisk-r1")

# profil: metadata_json = rendition_metadata (JSON-tekst). Profilens rendition_key er r2.
new_profile <- function(profile_id, kind, metadata_json) {
  cfg <- sprintf(paste0('{"citation_label_template":"Syntetisk side {page_from}","extractor_version":"fixture",',
    '"observation_extraction_method":"clause_segment_v1","rendition_key":"%s","rendition_kind":"pdf_text_layer",',
    '"rendition_metadata":%s,"run_key_prefix":"fixture:","schema_version":"fixture-v1","helpost_observation_kind":"%s"}'),
    R2_KEY, metadata_json, kind)
  sha <- q("SELECT private.reimport_canonical_json_sha256($1::jsonb) h", list(cfg))$h[[1L]]
  e("INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) VALUES($1,$2,'fixture',$3,$4::jsonb)",
    list(source_id, profile_id, sha, cfg))
  profile_id
}
P_DEF <- new_profile("t10f-default", "person_post", '{"edition":"2018-20"}')
regel_md <- function(regel_json) sprintf('{"edition":"2018-20","tekstaar_regel":%s}', regel_json)
P_1950 <- new_profile("t10f-1950", "person_post", regel_md('{"doedsgraense":1950}'))
P_OFF <- new_profile("t10f-slaaet-fra", "person_post",
  regel_md('{"aktiv":false,"begrundelse":"Opdigtet begrundelse.","afgjort":"Opdigtet afgoerelse"}'))
ugyldige <- list(
  streng = '{"doedsgraense":"1906"}', decimal = '{"doedsgraense":1906.5}', heltal_som_decimal = '{"doedsgraense":1906.0}',
  for_lav = '{"doedsgraense":999}', ukendt = '{"doedsgraense":1906,"andet":1}', tom = '{}', json_null = 'null',
  uden_begrundelse = '{"aktiv":false,"afgjort":"x"}', tom_begrundelse = '{"aktiv":false,"begrundelse":"","afgjort":"x"}',
  graense_og_fra = '{"doedsgraense":1906,"aktiv":false,"begrundelse":"b","afgjort":"x"}')
for (n in names(ugyldige)) new_profile(paste0("t10f-ugyldig-", n), "person_post", regel_md(ugyldige[[n]]))

# En record: kind = record_kind og helpostens observation_kind; run = created_run_id; occ_run/rend = forekomstens kørsel og
# rendition; person: NULL (ingen) eller person-id (kobles via person_external_id).
mk <- function(key, kind, text, run = run_new, rend = rend_r2, occ_run = run, person = NULL, anchored = TRUE) {
  dbBegin(con)
  rec <- q("INSERT INTO private.source_record(source_id,record_key,record_kind,created_run_id) VALUES($1,$2,$3,$4) RETURNING id::text",
    list(source_id, key, kind, run))$id[[1L]]
  if (anchored) {
    to <- nchar(text)
    occ <- q("INSERT INTO private.source_record_occurrence(rendition_id,occurrence_key,page_from,page_to,char_from,char_to,verbatim_text,physical_fingerprint,structural_fingerprint,extraction_run_id) VALUES($1,$2,10,10,0,$3,$4,$5,$6,$7) RETURNING id",
      list(rend, paste0(key, "-occ"), to, text, strrep("3", 64L), strrep("4", 64L), occ_run))$id[[1L]]
    e("INSERT INTO private.source_record_anchor_event(occurrence_id,source_record_id,decision_status,evidence,version,decided_by,decided_by_name) VALUES($1,$2::uuid,'accepted','{\"fixture\":\"t10f\"}'::jsonb,1,$3,'fixture')",
      list(occ, rec, actor))
    ob <- q("INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id) VALUES($1,$2,10,10,0,$3,$4,'clear','fixture',$5) RETURNING id",
      list(occ, kind, to, text, run))$id[[1L]]
    e("INSERT INTO private.source_observation(occurrence_id,observation_kind,page_from,page_to,char_from,char_to,verbatim_text,quality_status,extraction_method,extraction_run_id,parent_observation_id,post_char_from,post_char_to,clause_ordinal,clause_classification,clause_flags,clause_set_seq) VALUES($1,'clause',10,10,0,$2,$3,'clear','clause_segment_v1',$4,$5,0,$6,1,'record_text','[]'::jsonb,1)",
      list(occ, to, text, run, ob, to))
  }
  if (!is.null(person)) e("INSERT INTO public.person_external_id(person_id,source_id,record_key) VALUES($1,$2,$3)", list(person, source_id, key))
  dbCommit(con)
  invisible(rec)
}
new_person <- function(levende = FALSE) q("INSERT INTO public.person(levende,privat,staged) VALUES($1,FALSE,FALSE) RETURNING id", list(levende))$id[[1L]]
txt <- function(k, extra = "") paste0("Syntetisk post ", k, " Alfa Bravo, f. 1801, d. 1860", extra, ".")

# --- fixture: person_post-profilen --------------------------------------------------------------------
mk("A-1", "person_post", txt("A-1"))                                             # importens egen, uden person -> eligible
mk("A-2", "person_post", txt("A-2", ", nævnt 1950"))                              # importens egen, årstal over grænsen
mk("A-3", "person_post", txt("A-3"), run = run_old, occ_run = run_new)            # slettet persons record, genforankret i r2
mk("A-4", "person_post", txt("A-4"), run = run_old, rend = rend_r1)               # slettet persons record, kun i r1
mk("A-5", "person_post", txt("A-5"), rend = rend_r1)                              # egen kørsel, men forankret i en anden rendition
mk("A-6", "person_post", txt("A-6"), anchored = FALSE)                            # ingen forankring -> intet input, ingen helpost
mk("A-7", "person_post", txt("A-7"), person = new_person())                       # med afdød person -> eligible (v1-reglerne)
mk("A-8", "person_post", txt("A-8"), person = new_person(levende = TRUE))         # med levende person -> principal_living
mk("A-9", "person_post", txt("A-9", ", d. 1930"), person = new_person())          # med afdød person, årstal over grænsen
mk("A-10", "person_post", txt("A-10", ", d. 1930"), person = new_person())        # (bruges ved grænsen 1950)

work_dir <- tempfile("export-eligibility-v2-"); dir.create(work_dir, mode = "0700")
on.exit(unlink(work_dir, recursive = TRUE), add = TRUE)
ledger_run <- function(profile, tag, extra = character(0), policy = "exclusion-2018-20-v2") {
  d <- file.path(work_dir, tag); dir.create(d, mode = "0700")
  a <- c(shQuote(file.path(scripts_dir, "export_model_eligibility.R")), "--source-id", source_id, "--output-dir", shQuote(d),
         "--restore-identity", "t10f-fixture", "--policy", policy, "--writer-profile", profile, extra)
  r <- run("Rscript", a)
  p <- file.path(d, "eligibility-ledger-v1.json")
  if (r$status == 0L) {
    raw <- paste(readLines(p, warn = FALSE), collapse = "\n")
    if (grepl(PII, raw) || grepl(PII, r$out)) stop("ledger eller stdout indeholder posttekst (", tag, ")")
  }
  c(r, list(path = p, dir = d))
}
expect_fail <- function(r, code) {
  if (r$status == 0L) stop("forventede fejl ", code, ", men eksporten lykkedes")
  if (!grepl(code, r$out, fixed = TRUE)) stop("forventede ", code, ", fik: ", substr(r$out, 1L, 200L))
  if (grepl(PII, r$out)) stop("fejlbeskeden indeholder posttekst")
  stopifnot(length(list.files(r$dir)) == 0L)
}
ledger_of <- function(r) jsonlite::fromJSON(r$path, simplifyVector = FALSE)
reasons_of <- function(l, k) as.character(unlist(l$records[[k]]$reasons))

# ==== I1: importens egne records uden person er de eneste, der frikendes =============================
r <- ledger_run(P_DEF, "def", c("--forventet-uden-person", "2"))
if (r$status != 0L) stop("eksport fejlede: ", substr(r$out, 1L, 300L))
l <- ledger_of(r)
stopifnot(identical(l$policy_version, "exclusion-2018-20-v2"), length(l$records) == 10L,
          identical(l$tekstaar_regel, list(aktiv = TRUE, doedsgraense = 1906L)), identical(l$uden_person_antal, 2L),
          grepl("^[0-9a-f]{64}$", l$rules_policy_sha256))
stopifnot(identical(l$records[["A-1"]]$status, "eligible"),
          identical(l$records[["A-1"]]$record_input_sha256, sha_text(txt("A-1"))),
          identical(reasons_of(l, "A-2"), "tekstaar_over_doedsgraense"),
          identical(reasons_of(l, "A-3"), "principal_living"),      # I1: uden fix var den eligible
          identical(reasons_of(l, "A-4"), "principal_living"),
          identical(reasons_of(l, "A-5"), "principal_living"),
          identical(reasons_of(l, "A-6"), "principal_living"),
          identical(l$records[["A-7"]]$status, "eligible"),
          identical(reasons_of(l, "A-8"), "principal_living"),
          identical(reasons_of(l, "A-9"), "tekstaar_over_doedsgraense"))
stopifnot(grepl("uden_person_import=2 uden_person_andre=4", r$out, fixed = TRUE))   # A-3, A-4, A-5, A-6
cat("I1: kun A-1 og A-7 er eligible; A-2/A-9 på årstal; A-3..A-6 udelukket\n")

# Optællingen er et påkrævet, kontrolleret argument: for lavt, for højt og manglende stopper eksporten uden en fil.
expect_fail(ledger_run(P_DEF, "antal-3", c("--forventet-uden-person", "3")), "EXPORT_UDEN_PERSON_ANTAL")
expect_fail(ledger_run(P_DEF, "antal-1", c("--forventet-uden-person", "1")), "EXPORT_UDEN_PERSON_ANTAL")
expect_fail(ledger_run(P_DEF, "antal-mangler"), "EXPORT_CLI_INVALID")
expect_fail(ledger_run(P_DEF, "antal-decimal", c("--forventet-uden-person", "2.0")), "EXPORT_CLI_INVALID")
expect_fail(ledger_run(P_DEF, "antal-v1", c("--forventet-uden-person", "2"), policy = "exclusion-2018-20-v1"), "EXPORT_CLI_INVALID")
expect_fail(ledger_run(P_DEF, "doedsflag", c("--forventet-uden-person", "2", "--doedsgraense", "1906")), "EXPORT_CLI_INVALID")
cat("I1: antallet kontrolleres\n")

# ==== M3: årstalsreglen er profilens ======================================================================
r <- ledger_run(P_1950, "g1950", c("--forventet-uden-person", "2"))
if (r$status != 0L) stop("eksport fejlede: ", substr(r$out, 1L, 300L))
l <- ledger_of(r)
stopifnot(identical(l$tekstaar_regel, list(aktiv = TRUE, doedsgraense = 1950L)),
          identical(l$records[["A-2"]]$status, "eligible"),                      # 1950 er ikke over grænsen 1950
          identical(reasons_of(l, "A-9"), character(0)) || identical(l$records[["A-9"]]$status, "eligible"))
r <- ledger_run(P_OFF, "off", c("--forventet-uden-person", "2"))
if (r$status != 0L) stop("eksport fejlede: ", substr(r$out, 1L, 300L))
l <- ledger_of(r)
stopifnot(identical(l$tekstaar_regel, list(aktiv = FALSE)),
          identical(l$records[["A-2"]]$status, "eligible"), identical(l$records[["A-9"]]$status, "eligible"),
          identical(reasons_of(l, "A-3"), "principal_living"),                   # I1 gælder uændret med reglen slået fra
          identical(reasons_of(l, "A-8"), "principal_living"))
stopifnot(grepl("årstalsregel slået fra", r$out, fixed = TRUE), grepl("aar_over_graense=0", r$out, fixed = TRUE))
for (n in names(ugyldige)) {
  expect_fail(ledger_run(paste0("t10f-ugyldig-", n), paste0("ug-", n), c("--forventet-uden-person", "2")),
              "EXPORT_TEKSTAAR_REGEL_INVALID")
}
cat("M3: grænse, slået fra og ugyldige former\n")

# ==== Python læser ledgerne og kontrollerer, at regel og profil stemmer overens =============================
py <- function(ledger_path, regel_json) {
  kode <- sprintf(paste0("import sys, json; sys.path.insert(0, %s); import evidence_runner as er; ",
    "l = json.load(open(%s)); er.load_ledger(l); ",
    "regel = json.loads(%s) if %s else er.REGEL_MANGLER; ",
    "er.check_ledger_edition(l, '2018-20', regel); print('PY_OK')"),
    deparse(scripts_dir), deparse(ledger_path), deparse(regel_json), if (is.null(regel_json)) "False" else "True")
  run("/usr/bin/python3", c("-c", shQuote(kode)))
}
rd <- py(ledger_run(P_DEF, "py-def", c("--forventet-uden-person", "2"))$path, NULL)
stopifnot(grepl("PY_OK", rd$out, fixed = TRUE))
r1950 <- ledger_run(P_1950, "py-1950", c("--forventet-uden-person", "2"))
stopifnot(grepl("PY_OK", py(r1950$path, '{"doedsgraense":1950}')$out, fixed = TRUE),
          !grepl("PY_OK", py(r1950$path, NULL)$out, fixed = TRUE))              # ledger 1950 mod profil uden regel (1906)
roff <- ledger_run(P_OFF, "py-off", c("--forventet-uden-person", "2"))
afslaaet <- '{"aktiv":false,"begrundelse":"b","afgjort":"x"}'
stopifnot(grepl("PY_OK", py(roff$path, afslaaet)$out, fixed = TRUE),
          !grepl("PY_OK", py(roff$path, '{"doedsgraense":1906}')$out, fixed = TRUE))
cat("Python: load_ledger og check_ledger_edition stemmer med R's ledger\n")

# ==== slaegt_tekst-profilen ===============================================================================
P_SLAEGT <- new_profile("t10f-slaegt", "slaegt_tekst", regel_md('{"aktiv":false,"begrundelse":"b","afgjort":"x"}'))
mk("S-1", "slaegt_tekst", txt("S-1", ", nævnt 1950"))                            # slægtstekst, importens egen, uden person
r <- ledger_run(P_SLAEGT, "slaegt", c("--forventet-uden-person", "3"))           # A-1, A-2 (obs-slags person_post, ingen slægtshelpost) + S-1
if (r$status != 0L) stop("eksport fejlede: ", substr(r$out, 1L, 300L))
l <- ledger_of(r)
stopifnot(identical(l$records[["S-1"]]$status, "eligible"),
          identical(reasons_of(l, "A-1"), "principal_living"))                    # ingen slaegt_tekst-helpost: ingen input
cat("OK: eligibility v2 mod base\n")
