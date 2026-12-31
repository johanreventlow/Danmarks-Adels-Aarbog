# #883 opgave 11a, ét_manifest_uaendret: vejen for ét manifest har præcis de samme kald i samme orden med samme argumenter som før, tillægget kom til.
# Facit (fixtures/reimport-kaldsekvens.json) er optaget på koden FØR kernen blev delt (a8001f97e) med DAA_OPTAG_KALDSEKVENS=<fil>; det er ikke
# håndskrevet og må kun optages igen, når ét manifests egen vej med vilje ændres.
library(testthat)
root <- normalizePath(file.path(getwd(), "../.."), mustWork = TRUE)
source(file.path(root, ".claude/skills/daa-extract/scripts/apply_reimport_helpers.R"), local = TRUE)

ks_hex <- function(letter) paste(rep(letter, 64L), collapse = "")
ks_batch <- "33333333-3333-4333-8333-333333333333"
ks_auth <- "22222222-2222-4222-8222-222222222222"

# Hver klasse med sin tælling, sin kvittering og en lille opdigtet payload.
ks_klasser <- list(
  source_evidence = list("source_evidence", NULL), person_create = list("person_creates", 91L),
  legacy_migration = list("legacy_migrations", list(status = "ok")), clause_evidence = list("clause_evidence", list(status = "ok")),
  clause_revision = list("clause_revisions", list(status = "ok")),
  source_text_revision = list("source_text_revision", list(clauses_written = 1L, superseded_keys = list("n1"))),
  interpretation_proposal = list("interpretation_proposals", list(interpretations_written = 1L)),
  structure_create = list("structure_create", list(status = "oprettet")), record_persona_create = list("record_persona_create", list(status = "oprettet")),
  header_evidence = list("header_evidence", list(status = "oprettet")), record_placement = list("record_placement", list(status = "oprettet")),
  import_godkendelse = list("import_godkendelse", list(status = "skrevet")), interpretation_accept = list("interpretation_accept", list(status = "accepteret")),
  identity_rule = list("identity_rule", list(status = "bundet")), fact_create = list("fact_create", list(status = "skrevet")),
  koen_rule = list("koen_rule", list(status = "sat")), spouse_name = list("spouse_name", list(status = "accepteret")),
  spouse_create = list("spouse_create", list(status = "oprettet")), family_create = list("family_create", list(status = "oprettet")),
  family_marriage = list("family_marriage", list(status = "oprettet")), membership_create = list("membership_create", list(status = "oprettet")),
  samme_som = list("samme_som", list(status = "oprettet")), tillaeg = list("tillaeg", list(status = "skrevet")),
  relation_persona = list("relation_personas", list(result_receipt_sha256 = ks_hex("a"))),
  person_from_persona = list("person_from_persona", 92L), import_activate = list("import_activate", list(status = "publiceret")),
  import_hide = list("import_hide", list(status = "skjult igen")), import_reverse = list("import_reverse", list(status = "fortrudt")))

ks_noegle <- function(klasse) switch(klasse,
  source_evidence = , person_create = , legacy_migration = , clause_revision = , source_text_revision = "{\"art\":\"kort\",\"noegle\":{\"record_key\":\"post-1\"}}",
  clause_evidence = , record_persona_create = , record_placement =
    sprintf("{\"art\":\"kort\",\"noegle\":{\"klasse\":\"%s\",\"record_key\":\"post-1\"}}", klasse),
  relation_persona = reimport_relation_persona_key("ik-1"),
  paste0(klasse, ":", ks_hex("c")))

# med_import: under en import; uden import findes hverken element_key eller overgange.
ks_manifest <- function(klasse, med_import) {
  operation <- list(element_id = if (klasse == "tillaeg") "tillaeg:proeve:a1" else paste0(klasse, ":element-1"), dependency_class = klasse,
    source_record_key = "post-1", record_key = "post-1", interpretation_key = "ik-1", claims = list(list(value = 1L)),
    clauses = list(list(ordinal = 1L)), expected_superseded_keys = list("n1"))
  if (med_import) operation$element_key <- ks_noegle(klasse)
  taelling <- list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L)
  taelling[[ks_klasser[[klasse]][[1L]]]] <- 1L
  manifest <- list(source = list(id = 17L, profile_id = "proeveprofil", profile_sha256 = ks_hex("b")), expected_counts = taelling, operations = list(operation))
  if (med_import) manifest$import <- list(id = "5555aaaa-5555-4555-8555-55555555aaaa", package_sha256 = ks_hex("9"))
  manifest$manifest_content_sha256 <- if (med_import) reimport_manifest_content_sha256(manifest) else ks_hex("a")
  manifest
}

# Ét kald pr. linje: navn og de første 16 tegn af argumenternes sum (deres JSON). `fejl_i` lader et kald fejle, og `status` er batchens tilstand.
ks_optag <- function(manifest, mode, status = "open", fejl_i = NULL) {
  linjer <- character()
  klasse <- manifest$operations[[1L]]$dependency_class
  gateway <- list(call = function(name, ...) {
    argumenter <- list(...)
    linjer[[length(linjer) + 1L]] <<- paste(c(name, if (length(argumenter)) substr(digest::digest(
      as.character(jsonlite::toJSON(argumenter, auto_unbox = TRUE, null = "null")), algo = "sha256", serialize = FALSE), 1L, 16L)), collapse = " ")
    if (identical(name, fejl_i)) stop("OPDIGTET_FEJL", call. = FALSE)
    if (identical(name, klasse)) return(ks_klasser[[klasse]][[2L]])
    switch(name,
      preflight = list(database_identity = "proeve:1", actor_id = "11111111-1111-4111-8111-111111111111", transaction_read_only = "off",
        source = manifest$source, locked_payload_count = 1L),
      authorize = list(id = ks_auth),
      preflight_authorization = list(authorization_id = ks_auth, database_identity = "proeve:1", source = manifest$source,
        manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = ks_hex("d")),
      begin_batch = , begin_import_batch = , begin_import_overgang = ks_batch,
      batch_result = list(batch_id = ks_batch, status = status, replayed = identical(status, "finalized"), person_id_map = list()),
      finalize = , finalize_import_batch = list(status = "finalized", skriveliste = list(a = 1L)),
      invisible(NULL))
  })
  svar <- tryCatch(as.character(jsonlite::toJSON(execute_reimport(manifest, ks_hex("d"), mode, gateway,
    if (mode == "apply") list(id = ks_auth) else NULL), auto_unbox = TRUE, null = "null")), error = function(e) paste("FEJL", conditionMessage(e)))
  c(linjer, paste("SVAR", svar))
}

ks_alle <- function() {
  overgange <- c("import_activate", "import_hide", "import_reverse")
  ud <- list()
  for (klasse in names(ks_klasser)) for (med_import in c(TRUE, FALSE)) {
    if (!med_import && klasse %in% c(overgange, "import_godkendelse")) next
    manifest <- ks_manifest(klasse, med_import)
    navn <- paste0(klasse, if (med_import) "/import" else "/uden")
    ud[[paste0(navn, "/dry-run")]] <- ks_optag(manifest, "dry-run")
    ud[[paste0(navn, "/apply")]] <- ks_optag(manifest, "apply")
    ud[[paste0(navn, "/genafspilning")]] <- ks_optag(manifest, "apply", "finalized")
    ud[[paste0(navn, "/fejl")]] <- ks_optag(manifest, "apply", fejl_i = klasse)
  }
  ud
}

test_that("ét_manifest_uaendret: samme kald, orden og argumenter som før for hver klasse, med og uden import", {
  facit <- test_path("fixtures/reimport-kaldsekvens.json")
  nu <- ks_alle()
  if (nzchar(Sys.getenv("DAA_OPTAG_KALDSEKVENS"))) writeLines(jsonlite::toJSON(nu, pretty = TRUE), Sys.getenv("DAA_OPTAG_KALDSEKVENS"), useBytes = TRUE)
  foer <- jsonlite::fromJSON(facit, simplifyVector = TRUE)
  expect_identical(names(nu), names(foer))
  # Alle klasser når deres egen writer; ellers beviser facit ingenting.
  for (navn in names(nu)) expect_identical(nu[[navn]], foer[[navn]], info = navn)
  expect_true(all(vapply(names(ks_klasser), function(k) any(startsWith(nu[[paste0(k, "/import/apply")]], paste0(k, " "))), TRUE)))
  expect_length(nu, 4L * (length(ks_klasser) + length(ks_klasser) - 4L))
})
