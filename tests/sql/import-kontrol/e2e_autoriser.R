#!/usr/bin/env Rscript
# tests/sql/import-kontrol/e2e_autoriser.R — udsteder en autorisation til apply_reimport.R --apply (7b L0 Task 12;
# test-import-ende-til-ende.sh). Kun lokalt: kaldes med Rscript --no-environ og et PG*-miljø, som scriptet har sat til
# den lokale base. Brug:
#   Rscript --no-environ e2e_autoriser.R --manifest <fil> --preview-sha256 <hex> --ud <fil>
# Autorisationen udstedes med runnerens EGEN gateway (new_reimport_dbi_gateway): connect → begin → advisory_lock →
# preflight (aktøren: DAA_REIMPORT_ACTOR_ID eller, på importstien, den ene redaktør) → authorize i dry-run-politikken
# (red_authorize_reimport med reimport_writer_expected_counts og reimport_authorized_payloads_json, altså præcis den
# payload-stripning, writerkaldene bruger) → COMMIT. Så er der ingen anden implementering af den autoriserede payload.
# Udskriver {"id": "<uuid>"} i --ud (formen, apply_reimport.R's --authorization læser).
args <- commandArgs(trailingOnly = TRUE)
value <- function(flag) {
  i <- match(flag, args)
  if (is.na(i) || i == length(args)) stop("E2E_AUTORISER_CLI_UGYLDIG: ", flag, call. = FALSE)
  args[[i + 1L]]
}
script_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])))
source(file.path(script_dir, "../../../.claude/skills/daa-extract/scripts/apply_reimport_helpers.R"))
manifest_path <- value("--manifest")
manifest <- jsonlite::fromJSON(rawToChar(readBin(manifest_path, "raw", n = file.info(manifest_path)$size)),
                               simplifyVector = FALSE)
validate_reimport_manifest(manifest)
preview_sha256 <- value("--preview-sha256")
gateway <- new_reimport_dbi_gateway(function() DBI::dbConnect(RPostgres::Postgres(),
  dbname = Sys.getenv("PGDATABASE"), host = Sys.getenv("PGHOST"), port = Sys.getenv("PGPORT"),
  user = Sys.getenv("PGUSER"), password = Sys.getenv("PGPASSWORD")))
call <- gateway$call
call("connect")
ok <- FALSE
tryCatch({
  call("begin")
  call("advisory_lock", manifest$source)
  validate_reimport_preflight(call("preflight", manifest), manifest)
  authorization <- call("authorize", manifest, preview_sha256, "dry-run", NULL)
  validate_reimport_authorization(authorization)
  call("commit")
  ok <- TRUE
}, finally = if (!ok) try(call("rollback"), silent = TRUE))
writeLines(as.character(jsonlite::toJSON(list(id = authorization$id), auto_unbox = TRUE)), value("--ud"))
cat("E2E_AUTORISATION_OK:", authorization$id, "\n")
