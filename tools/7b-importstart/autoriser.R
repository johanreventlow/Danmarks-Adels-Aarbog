#!/usr/bin/env Rscript
# Udsteder autorisationen til ét manifest, efter at operatøren har sagt ja (importstart.py spørger; dette script spørger ikke selv).
# Runnerens EGEN gateway: connect → begin → advisory_lock → preflight → authorize i prøvepolitikken → commit. Autorisationen lever i 10 minutter
# og gælder kun netop dette manifest og denne prøve. Skriver {"id": "<uuid>"} i --ud.
# Brug: Rscript --vanilla autoriser.R --manifest <fil> --manifest-sha256 <hex> --preview-sha256 <hex> --forventet-maal <json> --ud <fil>
args <- commandArgs(trailingOnly = TRUE)
value <- function(flag) {
  i <- match(flag, args)
  if (is.na(i) || i == length(args)) stop("IMPSTART_AUTORISER_CLI: ", flag, call. = FALSE)
  args[[i + 1L]]
}
script_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])))
kode <- file.path(script_dir, "../../.claude/skills/daa-extract/scripts")
source(file.path(kode, "apply_reimport_helpers.R"))
raw <- readBin(value("--manifest"), "raw", n = file.info(value("--manifest"))$size)
if (!identical(digest::digest(raw, algo = "sha256", serialize = FALSE), value("--manifest-sha256"))) stop("REIMPORT_MANIFEST_HASH_INVALID", call. = FALSE)
manifest <- reimport_manifest_from_json(rawToChar(raw))
validate_reimport_manifest(manifest)
maal <- jsonlite::fromJSON(value("--forventet-maal"), simplifyVector = FALSE)
maal_sql <- paste(readLines(file.path(kode, "maal.sql"), encoding = "UTF-8"), collapse = "\n")
gateway <- new_reimport_dbi_gateway(function() {
  con <- DBI::dbConnect(RPostgres::Postgres(), dbname = Sys.getenv("PGDATABASE"), host = Sys.getenv("PGHOST"), port = Sys.getenv("PGPORT"),
                        user = Sys.getenv("PGUSER"), password = Sys.getenv("PGPASSWORD"))
  svar <- jsonlite::fromJSON(DBI::dbGetQuery(con, maal_sql, immediate = TRUE)[[1L]], simplifyVector = FALSE)
  for (f in c("base", "base_oid", "system_identifier")) if (!identical(svar[[f]], maal[[f]])) {
    DBI::dbDisconnect(con)
    stop("KAEDE_MAAL_AFVIGER: ", f, call. = FALSE)
  }
  con
})
call <- gateway$call
call("connect")
ok <- FALSE
tryCatch({
  call("begin")
  call("advisory_lock", manifest$source)
  validate_reimport_preflight(call("preflight", manifest), manifest)
  authorization <- call("authorize", manifest, value("--preview-sha256"), "dry-run", NULL)
  validate_reimport_authorization(authorization)
  call("commit")
  ok <- TRUE
}, finally = if (!ok) try(call("rollback"), silent = TRUE))
writeLines(as.character(jsonlite::toJSON(list(id = authorization$id), auto_unbox = TRUE)), value("--ud"))
