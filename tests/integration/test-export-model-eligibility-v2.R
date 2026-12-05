# 7b L1a Task 10 (rettelsesrunde 1): eligibility-ledgeren exclusion-2018-20-v2 mod en base. Alt syntetisk; ledgerne
# ligger i en privat temp-mappe, og posttekst printes aldrig.
#
#   I1  en record uden person frikendes KUN, hvis den er importens egen (oprettet af den kørsel, der forankrede den
#       i r2-renditionen). En record, hvis person er slettet (red_slet_person sletter person_external_id, ikke
#       source_record), har også ingen person men er udelukket; det samme gælder en record forankret i en anden
#       rendition. Antallet af importens egne records uden person er et påkrævet, kontrolleret argument.
#   M3  årstalsreglen er profilens (rendition_metadata.tekstaar_regel; default aktiv med 1906); en grænse over 1906
#       kræver begrundelse og afgjort; strenge heltal; intet kommandolinjeflag.
#   F2  ledgeren binder writerprofilens id og sha256, og Python henter reglen fra netop den profilfil
#       (load_writer_profile + check_ledger_edition), ikke fra et argument.
#   F4  aktiv:false gælder kun records, hvor import_record er TRUE; ledgerens rækker bærer import_record.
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
R2_KEY <- "daa-2018-20-pdftotext-r2-7b"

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
P_1950 <- new_profile("t10f-1950", "person_post",
  regel_md('{"doedsgraense":1950,"begrundelse":"Opdigtet begrundelse.","afgjort":"Opdigtet afgoerelse"}'))
P_1700 <- new_profile("t10f-1700", "person_post", regel_md('{"doedsgraense":1700}'))
P_OFF <- new_profile("t10f-slaaet-fra", "person_post",
  regel_md('{"aktiv":false,"begrundelse":"Opdigtet begrundelse.","afgjort":"Opdigtet afgoerelse"}'))
ugyldige <- list(
  streng = '{"doedsgraense":"1906"}', decimal = '{"doedsgraense":1906.5}', heltal_som_decimal = '{"doedsgraense":1906.0}',
  for_lav = '{"doedsgraense":999}', ukendt = '{"doedsgraense":1906,"andet":1}', tom = '{}', json_null = 'null',
  uden_begrundelse = '{"aktiv":false,"afgjort":"x"}', tom_begrundelse = '{"aktiv":false,"begrundelse":"","afgjort":"x"}',
  graense_og_fra = '{"doedsgraense":1906,"aktiv":false,"begrundelse":"b","afgjort":"x"}',
  over_1906_uden_begrundelse = '{"doedsgraense":1907}', graense_2100_uden_begrundelse = '{"doedsgraense":2100}',
  over_1906_kun_begrundelse = '{"doedsgraense":1950,"begrundelse":"b"}',
  nbsp_begrundelse = '{"aktiv":false,"begrundelse":"\u00a0","afgjort":"x"}',
  nbsp_afgoerelse = '{"doedsgraense":1950,"begrundelse":"b","afgjort":"\u00a0\u3000"}')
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
mk("A-11", "person_post", txt("A-11", ", d. 1930"), run = run_old, occ_run = run_new, person = new_person())  # F4: ikke importens egen, afdød person, årstal over grænsen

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
stopifnot(identical(l$policy_version, "exclusion-2018-20-v2"), length(l$records) == 11L,
          identical(l$tekstaar_regel, list(aktiv = TRUE, doedsgraense = 1906L)), identical(l$uden_person_antal, 2L),
          grepl("^[0-9a-f]{64}$", l$rules_policy_sha256),
          identical(l$writer_profile_id, P_DEF),
          identical(l$writer_profile_sha256,
                    q("SELECT profile_sha256 FROM private.reimport_writer_profile WHERE source_id=$1 AND profile_id=$2",
                      list(source_id, P_DEF))$profile_sha256[[1L]]))
stopifnot(identical(l$records[["A-1"]]$import_record, TRUE), identical(l$records[["A-3"]]$import_record, FALSE),
          identical(l$records[["A-11"]]$import_record, FALSE), identical(reasons_of(l, "A-11"), "tekstaar_over_doedsgraense"))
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
cat("I1: kun A-1 og A-7 er eligible; A-2/A-9/A-11 på årstal; A-3..A-6 udelukket\n")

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
          identical(reasons_of(l, "A-8"), "principal_living"),
          # F4: aktiv:false gælder kun importens egne records; A-11 (ikke importens egen) udelukkes stadig på årstallet
          identical(reasons_of(l, "A-11"), "tekstaar_over_doedsgraense"), identical(l$records[["A-11"]]$status, "excluded"))
stopifnot(grepl("årstalsregel slået fra", r$out, fixed = TRUE), grepl("aar_over_graense=1", r$out, fixed = TRUE))
for (n in names(ugyldige)) {
  expect_fail(ledger_run(paste0("t10f-ugyldig-", n), paste0("ug-", n), c("--forventet-uden-person", "2")),
              "EXPORT_TEKSTAAR_REGEL_INVALID")
}
cat("M3: grænse, slået fra og ugyldige former\n")

# ==== F2: Python henter reglen fra netop den profilfil, ledgeren binder =====================================
# Den rigtige profilfil (daa-2018-20-r2-source-evidence-v1) lægges i basen under sit eget id og sin egen sha256
# (beregnet af Python OG af databasen; de skal være ens). Reglen gives aldrig direkte til Python.
S <- deparse(scripts_dir)
py_run <- function(kode, ...) run("/usr/bin/python3", c("-c", shQuote(kode), vapply(list(...), shQuote, "")))
real_dir <- file.path(root, ".claude/skills/daa-extract/references/reimport-profiles")
real_file <- file.path(real_dir, "daa-2018-20-r2-source-evidence-v1.json")
py_laes <- function(sti) {   # id, sha256 og writer_config som Python (load_writer_profile) læser dem
  r <- py_run(paste0("import sys, json; sys.path.insert(0, ", S, "); import evidence_runner as er; ",
    "p = er.load_writer_profile(sys.argv[1]); print(p['profile_id']); print(p['profile_sha256']); ",
    "print(json.dumps(p['writer_config'], sort_keys=True))"), sti)
  if (r$status != 0L) stop("Python kunne ikke læse profilen: ", substr(r$out, 1L, 300L))
  l <- strsplit(r$out, "\n", fixed = TRUE)[[1L]]
  list(id = l[[1L]], sha = l[[2L]], cfg = l[[3L]], path = sti)
}
py_variant <- function(id, regel_json) {   # en kopi af den rigtige profil med et andet id og en anden regel ("-" = ingen)
  dst <- file.path(work_dir, paste0(id, ".json"))
  r <- py_run(paste0("import sys, json; d = json.load(open(sys.argv[1])); d['profile_id'] = sys.argv[3]; ",
    "m = d['writer_config']['rendition_metadata']; ",
    "(m.pop('tekstaar_regel', None) if sys.argv[4] == '-' else m.__setitem__('tekstaar_regel', json.loads(sys.argv[4]))); ",
    "json.dump(d, open(sys.argv[2], 'w'), ensure_ascii=False)"), real_file, dst, id, regel_json)
  if (r$status != 0L) stop("variant fejlede: ", substr(r$out, 1L, 300L))
  dst
}
db_profil <- function(pr) {   # lægger profilen i basen med Python's sha256 og kontrollerer, at databasen får samme
  db_sha <- q("SELECT private.reimport_canonical_json_sha256($1::jsonb) h", list(pr$cfg))$h[[1L]]
  stopifnot(identical(db_sha, pr$sha))
  e("INSERT INTO private.reimport_writer_profile(source_id,profile_id,profile_version,profile_sha256,writer_config) VALUES($1,$2,'fixture',$3,$4::jsonb)",
    list(source_id, pr$id, pr$sha, pr$cfg))
  invisible(pr$id)
}
py_check <- function(ledger_path, profil_sti) {
  py_run(paste0("import sys, json; sys.path.insert(0, ", S, "); import evidence_runner as er; ",
    "l = json.load(open(sys.argv[1])); er.load_ledger(l)\n",
    "try:\n    er.check_ledger_edition(l, '2018-20', er.load_writer_profile(sys.argv[2])); print('PY_OK')\n",
    "except er.EligibilityError as exc:\n    print('PY_ERR', exc)"), ledger_path, profil_sti)
}
py_record <- function(ledger_path, key, tekst) {
  py_run(paste0("import sys, json; sys.path.insert(0, ", S, "); import evidence_runner as er; ",
    "l = json.load(open(sys.argv[1]))\n",
    "try:\n    print(er.check_eligibility(l, sys.argv[2], er.sha256_text(sys.argv[3]), text=sys.argv[3]))\n",
    "except er.EligibilityError as exc:\n    print('PY_ERR', exc)"), ledger_path, key, tekst)
}
forvent <- function(r, kode) {   # den forventede Python-fejlkode, ikke blot et nedbrud
  if (!grepl(paste0("PY_ERR ", kode), r$out, fixed = TRUE)) stop("forventede PY_ERR ", kode, ", fik: ", substr(r$out, 1L, 300L))
}

PR_REAL <- py_laes(real_file)
stopifnot(identical(PR_REAL$id, "daa-2018-20-r2-source-evidence-v1"))
db_profil(PR_REAL)
PR_DEF <- py_laes(py_variant("t10g-uden-regel", "-"));  db_profil(PR_DEF)
PR_1950 <- py_laes(py_variant("t10g-1950", '{"doedsgraense":1950,"begrundelse":"b","afgjort":"x"}')); db_profil(PR_1950)
PR_1700 <- py_laes(py_variant("t10g-1700", '{"doedsgraense":1700}')); db_profil(PR_1700)

r_real <- ledger_run(PR_REAL$id, "real", c("--forventet-uden-person", "2"))
if (r_real$status != 0L) stop("eksport fejlede: ", substr(r_real$out, 1L, 300L))
lr <- ledger_of(r_real)
stopifnot(identical(lr$writer_profile_id, PR_REAL$id), identical(lr$writer_profile_sha256, PR_REAL$sha),
          identical(lr$tekstaar_regel, list(aktiv = FALSE)))
# Det rigtige opslag: reglen kommer fra profilfilen; ledger og fil stemmer.
stopifnot(grepl("PY_OK", py_check(r_real$path, real_file)$out, fixed = TRUE))
# En anden profil (andet id og anden sha), selv med samme regel, er ikke den, ledgeren binder.
forvent(py_check(r_real$path, PR_DEF$path), "LEDGER_WRITER_PROFIL_MISMATCH")
forvent(py_check(r_real$path, PR_1950$path), "LEDGER_WRITER_PROFIL_MISMATCH")
forvent(py_check(r_real$path, file.path(real_dir, "daa-2018-20-r2-slaegt-tekst-source-evidence-v1.json")),
        "LEDGER_WRITER_PROFIL_MISMATCH")
# Hver af de øvrige profiler: ledger bygget efter profilen -> Python accepterer netop den fil og afviser de andre.
r_def <- ledger_run(PR_DEF$id, "py-def", c("--forventet-uden-person", "2"))
r_1950 <- ledger_run(PR_1950$id, "py-1950", c("--forventet-uden-person", "2"))
r_1700 <- ledger_run(PR_1700$id, "py-1700", c("--forventet-uden-person", "2"))
stopifnot(identical(ledger_of(r_def)$tekstaar_regel, list(aktiv = TRUE, doedsgraense = 1906L)),
          identical(ledger_of(r_1950)$tekstaar_regel, list(aktiv = TRUE, doedsgraense = 1950L)),
          identical(ledger_of(r_1700)$tekstaar_regel, list(aktiv = TRUE, doedsgraense = 1700L)))
for (par in list(list(r_def, PR_DEF), list(r_1950, PR_1950), list(r_1700, PR_1700))) {
  stopifnot(grepl("PY_OK", py_check(par[[1L]]$path, par[[2L]]$path)$out, fixed = TRUE))
}
forvent(py_check(r_1950$path, PR_1700$path), "LEDGER_WRITER_PROFIL_MISMATCH")
forvent(py_check(r_1950$path, PR_DEF$path), "LEDGER_WRITER_PROFIL_MISMATCH")
# Python som sidste led (F4): importens egen record med et årstal over 1906 frikendes under den slåede-fra regel;
# under en aktiv regel (1906) udelukkes den både af R og af Python.
a9 <- txt("A-9", ", d. 1930")
stopifnot(identical(lr$records[["A-9"]]$status, "eligible"), identical(lr$records[["A-9"]]$import_record, TRUE),
          grepl("eligible", py_record(r_real$path, "A-9", a9)$out, fixed = TRUE),
          !grepl("PY_ERR", py_record(r_real$path, "A-9", a9)$out, fixed = TRUE))
forvent(py_record(r_def$path, "A-9", a9), "RECORD_EXCLUDED record=A-9 reasons=tekstaar_over_doedsgraense")
# A-11 er ikke importens egen: ledgeren (reglen slået fra) udelukker den stadig.
stopifnot(identical(lr$records[["A-11"]]$status, "excluded"))
forvent(py_record(r_real$path, "A-11", txt("A-11", ", d. 1930")), "RECORD_EXCLUDED record=A-11")
cat("F2/F4: Python henter reglen fra profilfilen; en anden profil afvises med LEDGER_WRITER_PROFIL_MISMATCH\n")

# ==== slaegt_tekst-profilen ===============================================================================
P_SLAEGT <- new_profile("t10f-slaegt", "slaegt_tekst", regel_md('{"aktiv":false,"begrundelse":"b","afgjort":"x"}'))
mk("S-1", "slaegt_tekst", txt("S-1", ", nævnt 1950"))                            # slægtstekst, importens egen, uden person
r <- ledger_run(P_SLAEGT, "slaegt", c("--forventet-uden-person", "3"))           # A-1, A-2 (obs-slags person_post, ingen slægtshelpost) + S-1
if (r$status != 0L) stop("eksport fejlede: ", substr(r$out, 1L, 300L))
l <- ledger_of(r)
stopifnot(identical(l$records[["S-1"]]$status, "eligible"),
          identical(reasons_of(l, "A-1"), "principal_living"))                    # ingen slaegt_tekst-helpost: ingen input
cat("OK: eligibility v2 mod base\n")
