#!/usr/bin/env Rscript
# Udsteder autorisationerne til en tillægspakkes manifester i en lokal testbase (#883 opgave 11a). Kun til prøver: i prod skal hver udstedelse have et ja.
#   Rscript --no-environ tillaeg_autoriser.R <manifest> <preview-sha256> [<manifest> <preview-sha256> …]      → JSON-liste med id'er på stdout
# Som e2e_autoriser.R: runnerens egen gateway, hvert manifest i sin egen transaktion, før tillægget begynder.
args <- commandArgs(trailingOnly = TRUE)
script_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L])))
source(file.path(script_dir, "../../../.claude/skills/daa-extract/scripts/apply_reimport_helpers.R"))
stopifnot(length(args) >= 2L, length(args) %% 2L == 0L)
ider <- vapply(seq(1L, length(args), 2L), function(i) {
  manifest <- reimport_manifest_from_json(rawToChar(readBin(args[[i]], "raw", n = file.info(args[[i]])$size)))
  call <- new_default_reimport_dbi_gateway()$call
  call("connect")
  call("begin")
  call("advisory_lock", manifest$source)
  validate_reimport_preflight(call("preflight", manifest), manifest)
  id <- validate_reimport_authorization(call("authorize", manifest, args[[i + 1L]], "dry-run", NULL))$id
  call("commit")
  id
}, "")
cat(jsonlite::toJSON(ider), "\n")
