#!/usr/bin/env Rscript
args <- commandArgs(trailingOnly = TRUE)
flags <- args[grepl("^--", args)]
# --tillaeg (#883): et tillæg til en udgivet import har sin egen pakke og sine egne flag, og intet fra den må ende som R's egen fejludskrift.
if ("--tillaeg" %in% flags) {
  script_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])))
  source(file.path(script_dir, "apply_reimport_helpers.R"))
  source(file.path(script_dir, "tillaeg_koder.R"))
  source(file.path(script_dir, "apply_tillaeg.R"))
  quit(status = tillaeg_cli(args, script_dir))
}
allowed <- c("--manifest", "--manifest-sha256", "--preview-sha256", "--dry-run", "--apply", "--authorization", "--lokal-kopi", "--forventet-maal", "--tidsgraense-min", "--proev-forbindelse")
if (any(!flags %in% allowed) || anyDuplicated(flags)) stop("REIMPORT_CLI_INVALID", call. = FALSE)
value <- function(flag) {
  index <- match(flag, args)
  if (is.na(index) || index == length(args) || grepl("^--", args[[index + 1L]])) stop("REIMPORT_CLI_INVALID", call. = FALSE)
  args[[index + 1L]]
}
# --proev-forbindelse (importstart.py --foer): kun runnerens egen forbindelse, vagt, mål og tidsgrænse, og en læsning. Intet manifest, ingen skrivning.
proev <- "--proev-forbindelse" %in% flags
if (proev && (!"--forventet-maal" %in% flags || any(c("--manifest", "--manifest-sha256", "--preview-sha256", "--dry-run", "--apply", "--authorization") %in% flags))) stop("REIMPORT_CLI_INVALID", call. = FALSE)
if (!proev && !all(c("--manifest", "--manifest-sha256", "--preview-sha256") %in% flags)) stop("REIMPORT_CLI_INVALID", call. = FALSE)
mode <- if (proev) "proev" else if ("--dry-run" %in% flags) "dry-run" else if ("--apply" %in% flags) "apply" else stop("REIMPORT_CLI_INVALID", call. = FALSE)
if (all(c("--dry-run", "--apply") %in% flags) || (identical(mode, "apply") != ("--authorization" %in% flags))) stop("REIMPORT_CLI_INVALID", call. = FALSE)
script_arg <- grep("^--file=", commandArgs(), value = TRUE)[1L]
script_dir <- dirname(normalizePath(sub("^--file=", "", script_arg)))
source(file.path(script_dir, "apply_reimport_helpers.R"))
if (!proev) {
  manifest_path <- value("--manifest")
  size <- file.info(manifest_path)$size
  if (is.na(size)) stop("REIMPORT_CLI_INVALID", call. = FALSE)
  raw <- readBin(manifest_path, "raw", n = size)
  if (!identical(digest::digest(raw, algo = "sha256", serialize = FALSE), value("--manifest-sha256"))) stop("REIMPORT_MANIFEST_HASH_INVALID", call. = FALSE)
}
authorization <- if (identical(mode, "apply")) jsonlite::fromJSON(value("--authorization"), simplifyVector = FALSE) else NULL
# --lokal-kopi (run_import_chain.py): hver ny forbindelse skal selv svare, at den er en lokal kopi, før den bruges til noget.
lokal_vagt <- if ("--lokal-kopi" %in% flags) paste(readLines(file.path(script_dir, "lokal_kopi_vagt.sql"), encoding = "UTF-8"), collapse = "\n") else NULL
# --tidsgraense-min (importstart.py ved skjul og fortryd; run_import_chain.py altid): et kald må ikke spærres af basens almindelige grænse på 2 minutter,
# når serveren har travlt, eller slægten er stor.
tidsgraense <- if ("--tidsgraense-min" %in% flags) value("--tidsgraense-min") else NULL
if (!is.null(tidsgraense) && !grepl("^([1-9]|[12][0-9]|30)$", tidsgraense)) stop("REIMPORT_CLI_INVALID", call. = FALSE)
# --forventet-maal (run_import_chain.py): den database, driverens psql svarede fra. ~/.Renviron kan have peget denne proces et andet sted hen, så hver ny
# forbindelse skal selv svare det samme, før den bruges til noget. Fejlen nævner kun felternes navne.
maal_felter <- c("base", "base_oid", "system_identifier")
forventet_maal <- if ("--forventet-maal" %in% flags) jsonlite::fromJSON(value("--forventet-maal"), simplifyVector = FALSE) else NULL
if (!is.null(forventet_maal) && !(is.list(forventet_maal) && setequal(names(forventet_maal), maal_felter) && all(vapply(forventet_maal, is.character, TRUE)))) stop("REIMPORT_CLI_INVALID", call. = FALSE)
maal_sql <- if (is.null(forventet_maal)) NULL else paste(readLines(file.path(script_dir, "maal.sql"), encoding = "UTF-8"), collapse = "\n")
kraev_maal <- function(con) {
  svar <- jsonlite::fromJSON(DBI::dbGetQuery(con, maal_sql, immediate = TRUE)[[1L]], simplifyVector = FALSE)
  afviger <- maal_felter[!vapply(maal_felter, function(f) identical(svar[[f]], forventet_maal[[f]]), TRUE)]
  if (length(afviger)) stop("KAEDE_MAAL_AFVIGER: runneren rammer en anden database end psql (", paste(afviger, collapse = ", "), " afviger); se ~/.Renviron", call. = FALSE)
}
connection_factory <- function() {
  con <- DBI::dbConnect(RPostgres::Postgres(), dbname = Sys.getenv("PGDATABASE"), host = Sys.getenv("PGHOST"), port = Sys.getenv("PGPORT"), user = Sys.getenv("PGUSER"), password = Sys.getenv("PGPASSWORD"),
    keepalives_idle = "30", keepalives_interval = "10", keepalives_count = "3")   # som psql i run_import_chain.py (#860 R39-31)
  if (!is.null(lokal_vagt)) tryCatch(DBI::dbExecute(con, lokal_vagt, immediate = TRUE), error = function(e) { DBI::dbDisconnect(con); stop(e) })
  if (!is.null(forventet_maal)) tryCatch(kraev_maal(con), error = function(e) { DBI::dbDisconnect(con); stop(e) })
  if (!is.null(tidsgraense)) DBI::dbExecute(con, sprintf("SET statement_timeout = '%smin'", tidsgraense), immediate = TRUE)
  con
}
if (proev) {
  con <- connection_factory()
  svar <- DBI::dbWithTransaction(con, {
    DBI::dbExecute(con, "SET TRANSACTION READ ONLY", immediate = TRUE)
    DBI::dbGetQuery(con, "SELECT current_setting('statement_timeout') AS tidsgraense, has_function_privilege('public.red_begin_import_batch(uuid,uuid,text,text)', 'EXECUTE') AS maa_skrive")
  })
  DBI::dbDisconnect(con)
  cat(jsonlite::toJSON(c(list(status = "forbindelse_ok"), as.list(svar)), auto_unbox = TRUE), "\n")
  quit(status = 0L)
}
result <- execute_reimport(reimport_manifest_from_json(rawToChar(raw)), value("--preview-sha256"), mode, new_reimport_dbi_gateway(connection_factory), authorization)
cat(jsonlite::toJSON(result, auto_unbox = TRUE, pretty = TRUE), "\n")
