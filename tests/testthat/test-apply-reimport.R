library(testthat)

root <- normalizePath(file.path(getwd(), "../.."), mustWork = TRUE)
source(file.path(root, ".claude/skills/daa-extract/scripts/apply_reimport_helpers.R"), local = TRUE)

sha <- function(letter) paste(rep(letter, 64L), collapse = "")

reimport_manifest <- function() {
  list(
    manifest_content_sha256 = sha("a"),
    source = list(
      id = 17L,
      profile_id = "test-reimport-profile-v1",
      profile_sha256 = sha("b")
    ),
    expected_counts = list(source_evidence = 1L, person_creates = 0L, canonical_delta = 0L),
    operations = list(list(
      element_id = "source-evidence:fixture-1",
      dependency_class = "source_evidence",
      source_record_key = "fixture-1",
      payload_sha256 = sha("c")
    ))
  )
}

reimport_gateway <- function(manifest, preflight = NULL) {
  calls <- list()
  sql <- c(
    preflight = "SELECT current_database(), current_setting('transaction_read_only')",
    authorize = "SELECT public.red_authorize_reimport($1,$2,$3,$4,$5,$6,$7::jsonb,$8::jsonb,$9,$10)",
    preflight_authorization = "SELECT public.red_preflight_reimport_authorization($1,$2,$3)",
    begin_batch = "SELECT public.red_begin_reimport($1,$2,$3)",
    batch_result = "SELECT public.red_reimport_batch_result($1,$2)",
    source_evidence = "SELECT public.red_apply_reimport_source_evidence($1,$2,$3::jsonb)",
    person_create = "SELECT public.red_apply_reimport_person_create($1,$2,$3::jsonb)",
    finalize = "SELECT public.red_finalize_reimport($1)"
  )
  gateway <- list(call = function(name, ...) {
    statement <- if (name %in% names(sql)) sql[[name]] else name
    calls[[name]] <<- c(calls[[name]], statement)
    if (identical(name, "preflight")) {
      return(preflight %||% list(
        database_identity = "reimport-test:system-1",
        actor_id = "11111111-1111-4111-8111-111111111111",
        transaction_read_only = "off",
        source = manifest$source,
        locked_payload_count = 1L
      ))
    }
    if (identical(name, "authorize")) return(list(id = "22222222-2222-4222-8222-222222222222"))
    if (identical(name, "preflight_authorization")) return(list(
      authorization_id = "22222222-2222-4222-8222-222222222222",
      database_identity = "reimport-test:system-1", source = manifest$source,
      manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = list(...)[[3L]]
    ))
    if (identical(name, "begin_batch")) return("33333333-3333-4333-8333-333333333333")
    if (identical(name, "batch_result")) return(list(
      batch_id = "33333333-3333-4333-8333-333333333333", status = "open",
      replayed = FALSE, person_id_map = list()))
    if (identical(name, "person_create")) return(91L)
    if (identical(name, "finalize")) return(list(status = "finalized"))
    invisible(NULL)
  })
  list(gateway = gateway, calls = function() calls)
}

`%||%` <- function(x, y) if (is.null(x)) y else x

test_that("reimport manifest rejects incomplete or malformed profile identity before gateway use", {
  manifest <- reimport_manifest()
  missing <- manifest
  missing$source$profile_id <- NULL
  gateway <- reimport_gateway(manifest)
  expect_error(execute_reimport(missing, sha("d"), "dry-run", gateway$gateway),
    "REIMPORT_MANIFEST_PROFILE_INVALID")
  expect_length(gateway$calls(), 0L)

  malformed <- manifest
  malformed$source$profile_sha256 <- "not-a-sha256"
  expect_error(execute_reimport(malformed, sha("d"), "dry-run", gateway$gateway),
    "REIMPORT_MANIFEST_PROFILE_INVALID")
  expect_length(gateway$calls(), 0L)
})

test_that("reimport refuses a database profile mismatch before authorization", {
  manifest <- reimport_manifest()
  gateway <- reimport_gateway(manifest, list(
    database_identity = "reimport-test:system-1",
    actor_id = "11111111-1111-4111-8111-111111111111",
    transaction_read_only = "off",
    source = utils::modifyList(manifest$source, list(profile_sha256 = sha("e"))),
    locked_payload_count = 1L
  ))
  expect_error(execute_reimport(manifest, sha("d"), "dry-run", gateway$gateway),
    "REIMPORT_DATABASE_PROFILE_MISMATCH")
  expect_true("preflight" %in% names(gateway$calls()))
  expect_false("authorize" %in% names(gateway$calls()))
})

test_that("reimport rejects an authorization whose server profile differs from the manifest", {
  manifest <- reimport_manifest()
  gateway <- reimport_gateway(manifest)
  original <- gateway$gateway$call
  gateway$gateway$call <- function(name, ...) {
    if (identical(name, "preflight_authorization")) return(list(
      authorization_id = "22222222-2222-4222-8222-222222222222",
      database_identity = "reimport-test:system-1",
      source = utils::modifyList(manifest$source, list(profile_sha256 = sha("f"))),
      manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = sha("d")
    ))
    original(name, ...)
  }
  expect_error(execute_reimport(manifest, sha("d"), "dry-run", gateway$gateway),
    "REIMPORT_AUTHORIZATION_BINDING_INVALID")
  expect_false("begin_batch" %in% names(gateway$calls()))
})

test_that("reimport rejects an authorization preflight bound to a different database identity", {
  manifest <- reimport_manifest()
  gateway <- reimport_gateway(manifest)
  original <- gateway$gateway$call
  gateway$gateway$call <- function(name, ...) {
    if (identical(name, "preflight_authorization")) return(list(
      authorization_id = "22222222-2222-4222-8222-222222222222",
      database_identity = "reimport-test:other-system", source = manifest$source,
      manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = sha("d")
    ))
    original(name, ...)
  }
  expect_error(execute_reimport(manifest, sha("d"), "dry-run", gateway$gateway),
    "REIMPORT_AUTHORIZATION_BINDING_INVALID")
  expect_false("begin_batch" %in% names(gateway$calls()))
})

test_that("reimport gateway uses only generic writer RPCs", {
  manifest <- reimport_manifest()
  gateway <- reimport_gateway(manifest)
  result <- execute_reimport(manifest, sha("d"), "dry-run", gateway$gateway)
  calls <- gateway$calls()
  expect_identical(result$status, "finalized")
  expect_match(calls[["authorize"]], "red_authorize_reimport")
  expect_false(any(grepl("1939_v50|source_id=3", unlist(calls))))
})

test_that("reimport projects canonical-delta validation out of writer counts", {
  manifest <- reimport_manifest()
  expect_identical(reimport_writer_expected_counts(manifest),
    list(person_creates = 0L, source_evidence = 1L))
})

test_that("reimport accepts semantically identical expected counts in another JSON key order", {
  manifest <- reimport_manifest()
  manifest$expected_counts <- list(
    canonical_delta = 0L,
    person_creates = 0L,
    source_evidence = 1L
  )

  expect_no_error(validate_reimport_manifest(manifest))
})

test_that("reimport rejects malformed public batch-result envelopes", {
  result <- list(batch_id = "33333333-3333-4333-8333-333333333333",
    status = c("open", "finalized"), replayed = FALSE, person_id_map = list())
  expect_error(validate_reimport_batch_result(result, result$batch_id),
    "REIMPORT_BATCH_RESULT_INVALID")
})

test_that("reimport returns an existing finalized batch without replaying operations", {
  manifest <- reimport_manifest()
  calls <- character()
  gateway <- list(call = function(name, ...) {
    calls <<- c(calls, name)
    switch(name,
      connect = invisible(NULL), begin = invisible(NULL), advisory_lock = invisible(NULL),
      preflight = list(database_identity = "reimport-test:system-1",
        actor_id = "11111111-1111-4111-8111-111111111111", transaction_read_only = "off",
        source = manifest$source, locked_payload_count = 1L),
      authorize = list(id = "22222222-2222-4222-8222-222222222222"),
      preflight_authorization = list(authorization_id = "22222222-2222-4222-8222-222222222222",
        database_identity = "reimport-test:system-1", source = manifest$source,
        manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = sha("d")),
      begin_batch = "33333333-3333-4333-8333-333333333333",
      batch_result = list(batch_id = "33333333-3333-4333-8333-333333333333",
        status = "finalized", replayed = TRUE, person_id_map = list("fixture-1" = 91L)),
      commit = invisible(NULL), rollback = invisible(NULL),
      stop("unexpected gateway operation", call. = FALSE)
    )
  })
  result <- execute_reimport(manifest, sha("d"), "apply", gateway,
    list(id = "22222222-2222-4222-8222-222222222222"))
  expect_identical(result$status, "already_applied")
  expect_identical(result$person_id_map, list("fixture-1" = 91L))
  expect_true("batch_result" %in% calls)
  expect_false("source_evidence" %in% calls)
})

# --- 4.4: klausul-niveauet er ikke dækket af expected_counts ------------------
# Batchens expected_counts tæller ELEMENTER. Writeren returnerer
# interpretations_written pr. element, og kun den kontrol fanger et tabt claim.
proposal_manifest <- function() {
  list(
    manifest_content_sha256 = sha("a"),
    source = list(id = 17L, profile_id = "test-proposal-profile-v1", profile_sha256 = sha("b")),
    expected_counts = list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L,
                           interpretation_proposals = 1L),
    operations = list(list(
      element_id = "interpretation-proposal:fixture-1",
      dependency_class = "interpretation_proposal",
      source_record_key = "fixture-1",
      runner_manifest_sha256 = sha("c"),
      model_version = "test-model",
      prompt_version = sha("d"),
      claims = list(list(claim_id = "c1"), list(claim_id = "c2"))
    ))
  )
}

proposal_gateway <- function(manifest, written) {
  base <- reimport_gateway(manifest)
  inner <- base$gateway$call
  list(gateway = list(call = function(name, ...) {
    if (identical(name, "interpretation_proposal"))
      return(list(interpretations_written = written, clauses_dispositioned = 1L,
                  run_id = "44444444-4444-4444-8444-444444444444"))
    inner(name, ...)
  }))
}

test_that("interpretation_proposal afstemmer writerens claim-antal mod manifestets", {
  manifest <- proposal_manifest()
  expect_error(
    execute_reimport(manifest, sha("e"), "dry-run", proposal_gateway(manifest, 1L)$gateway),
    "REIMPORT_WRITER_INTERPRETATION_COUNT_MISMATCH")

  result <- execute_reimport(manifest, sha("e"), "dry-run", proposal_gateway(manifest, 2L)$gateway)
  expect_identical(result$status, "finalized")
  expect_false(result$committed)
})

# --- Omsegmentering: clause_revision er en selvstændig operation ---------------
revision_manifest <- function(counts = list(source_evidence = 0L, person_creates = 0L,
                                            canonical_delta = 0L, clause_revisions = 1L)) {
  list(
    manifest_content_sha256 = sha("a"),
    source = list(id = 17L, profile_id = "test-revision-profile-v1", profile_sha256 = sha("b")),
    expected_counts = counts,
    operations = list(list(
      element_id = "clause-revision:fixture-1",
      dependency_class = "clause_revision",
      source_record_key = "fixture-1",
      replaces_clause_set_seq = 1L,
      replaces_clause_set_sha256 = sha("c")
    ))
  )
}

test_that("clause_revision kalder sin egen writer og tælles som clause_revisions", {
  manifest <- revision_manifest()
  expect_identical(names(reimport_writer_expected_counts(manifest)),
                   c("person_creates", "source_evidence", "clause_revisions"))
  seen <- character()
  base <- reimport_gateway(manifest)
  inner <- base$gateway$call
  gateway <- list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, "clause_revision"))
      return(list(clauses = 1L, clauses_replaced = 2L, clause_set_seq = 2L))
    inner(name, ...)
  })
  result <- execute_reimport(manifest, sha("e"), "dry-run", gateway)
  expect_identical(result$status, "finalized")
  expect_true("clause_revision" %in% seen)
  expect_false("clause_evidence" %in% seen)
})

test_that("en clause_revision uden clause_revisions-tælling afvises", {
  manifest <- revision_manifest(list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L))
  expect_error(validate_reimport_manifest(manifest), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

# --- Kildetekst-revision (trin 6a): source_text_revision er en selvstændig operation --------------
text_revision_manifest <- function(counts = list(source_evidence = 0L, person_creates = 0L,
                                                 canonical_delta = 0L, source_text_revision = 1L)) {
  list(
    manifest_content_sha256 = sha("a"),
    source = list(id = 17L, profile_id = "test-text-revision-profile-v1", profile_sha256 = sha("b")),
    expected_counts = counts,
    operations = list(list(
      element_id = "source-text-revision:fixture-1",
      dependency_class = "source_text_revision",
      source_record_key = "fixture-1",
      clauses = list(list(ordinal = 1L), list(ordinal = 2L)),
      expected_superseded_keys = list("0b000000-0000-4000-8000-000000000001"),
      expected_binding_loss = list(list(promotion_id = "2c000000-0000-4000-8000-000000000001",
                                        target_type = "assertion"))
    )),
    dispositions = list(list(record_key = "fixture-2", code = "span_outside"))
  )
}

text_revision_gateway <- function(manifest, receipt) {
  seen <- character()
  sent <- NULL
  base <- reimport_gateway(manifest)
  inner <- base$gateway$call
  list(seen = function() seen, sent = function() sent, gateway = list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, "source_text_revision")) { sent <<- list(...)[[3L]]; return(receipt) }
    inner(name, ...)
  }))
}

test_that("source_text_revision kalder sin egen writer og tælles som source_text_revision", {
  manifest <- text_revision_manifest()
  expect_identical(names(reimport_writer_expected_counts(manifest)),
                   c("person_creates", "source_evidence", "source_text_revision"))
  g <- text_revision_gateway(manifest, list(clauses_written = 2L,
    superseded_keys = list("0b000000-0000-4000-8000-000000000001")))
  result <- execute_reimport(manifest, sha("e"), "dry-run", g$gateway)
  expect_identical(result$status, "finalized")
  expect_true("source_text_revision" %in% g$seen())
  expect_false(any(c("clause_revision", "clause_evidence") %in% g$seen()))
  # Payloaden er operationen uden element_id og dependency_class; dispositions sendes aldrig.
  expect_false(any(c("element_id", "dependency_class") %in% names(g$sent())))
  json <- jsonlite::fromJSON(reimport_authorized_payloads_json(manifest), simplifyVector = FALSE)
  expect_identical(names(json), "source-text-revision:fixture-1")
  expect_identical(json[[1L]]$expected_superseded_keys, list("0b000000-0000-4000-8000-000000000001"))
  expect_identical(json[[1L]]$expected_binding_loss[[1L]]$target_type, "assertion")
})

test_that("en kvittering, der ikke svarer til payloaden, stopper kæden", {
  manifest <- text_revision_manifest()
  for (receipt in list(list(clauses_written = 1L, superseded_keys = list("0b000000-0000-4000-8000-000000000001")),
                       list(clauses_written = 2L, superseded_keys = list()))) {
    g <- text_revision_gateway(manifest, receipt)
    expect_error(execute_reimport(manifest, sha("e"), "dry-run", g$gateway),
                 "REIMPORT_WRITER_SOURCE_TEXT_REVISION_RECEIPT_MISMATCH")
  }
})

test_that("en source_text_revision uden sin tælling eller med flertalsnavnet afvises", {
  expect_error(validate_reimport_manifest(text_revision_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L))), "REIMPORT_MANIFEST_COUNTS_INVALID")
  expect_error(validate_reimport_manifest(text_revision_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L, source_text_revisions = 1L))),
    "REIMPORT_MANIFEST_COUNTS_INVALID")
  expect_error(validate_reimport_manifest(text_revision_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L, source_text_revision = 2L))),
    "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("external authorization kræves i begge modes og omgår gateway-authorize", {
  manifest <- reimport_manifest()
  gateway <- reimport_gateway(manifest)
  expect_error(execute_reimport(manifest, sha("e"), "dry-run", gateway$gateway,
    authorization_policy = "external"), "REIMPORT_AUTHORIZATION_REQUIRED")
  expect_error(execute_reimport(manifest, sha("e"), "apply", gateway$gateway,
    authorization_policy = "external"), "REIMPORT_AUTHORIZATION_REQUIRED")

  calls <- character()
  inner <- gateway$gateway$call
  gateway$gateway$call <- function(name, ...) {
    calls <<- c(calls, name)
    inner(name, ...)
  }
  result <- execute_reimport(manifest, sha("e"), "dry-run", gateway$gateway,
    list(id = "22222222-2222-4222-8222-222222222222"), authorization_policy = "external")
  expect_identical(result$status, "finalized")
  expect_false("authorize" %in% calls)
})

test_that("transaction entry kører én gang efter advisory lock og før preflight", {
  manifest <- reimport_manifest()
  calls <- character()
  inner <- reimport_gateway(manifest)$gateway$call
  gateway <- list(call = function(name, ...) {
    calls <<- c(calls, name)
    inner(name, ...)
  })
  entered <- 0L
  result <- execute_reimport(manifest, sha("e"), "dry-run", gateway,
    transaction_entry = function() entered <<- entered + 1L)
  expect_identical(result$status, "finalized")
  expect_identical(entered, 1L)
  expect_lt(match("advisory_lock", calls), match("preflight", calls))
  expect_lt(match("advisory_lock", calls), length(calls))
})

test_that("default policy bevarer den eksisterende kaldsekvens", {
  manifest <- reimport_manifest()
  calls <- character()
  inner <- reimport_gateway(manifest)$gateway$call
  gateway <- list(call = function(name, ...) { calls <<- c(calls, name); inner(name, ...) })
  execute_reimport(manifest, sha("e"), "dry-run", gateway)
  expect_identical(calls, c("connect", "begin", "advisory_lock", "preflight", "authorize",
    "preflight_authorization", "begin_batch", "batch_result", "source_evidence", "finalize", "rollback"))
})

test_that("fejlende transaction entry ruller tilbage og stopper før preflight", {
  manifest <- reimport_manifest()
  calls <- character()
  inner <- reimport_gateway(manifest)$gateway$call
  gateway <- list(call = function(name, ...) { calls <<- c(calls, name); inner(name, ...) })
  expect_error(execute_reimport(manifest, sha("e"), "dry-run", gateway,
    transaction_entry = function() stop("ENTRY_FAILED")), "ENTRY_FAILED")
  expect_identical(calls, c("connect", "begin", "advisory_lock", "rollback"))
  expect_error(execute_reimport(manifest, sha("e"), "dry-run", gateway, transaction_entry = "x"),
    "REIMPORT_TRANSACTION_ENTRY_INVALID")
})

dbi_trace_gateway <- function(trace, setup = NULL, observed = NULL) {
  testthat::local_mocked_bindings(
    dbBegin = function(conn, ...) { trace$log <- c(trace$log, "dbBegin"); invisible(TRUE) },
    dbRollback = function(conn, ...) { trace$log <- c(trace$log, "dbRollback"); invisible(TRUE) },
    dbDisconnect = function(conn, ...) { trace$log <- c(trace$log, "dbDisconnect"); invisible(TRUE) },
    dbExecute = function(conn, statement, ...) { trace$log <- c(trace$log, statement); 0L },
    dbGetQuery = function(conn, statement, ...) { trace$log <- c(trace$log, statement); data.frame(x = 1L) },
    .package = "DBI", .env = parent.frame())
  new_reimport_dbi_gateway(function() "fake-con", sql_observer = observed, transaction_setup = setup)
}

test_that("gatewayens transaction_setup kører én gang i begin efter dbBegin", {
  trace <- new.env(); trace$log <- character(); seen <- character()
  setup_calls <- 0L
  gateway <- dbi_trace_gateway(trace, function(db) {
    setup_calls <<- setup_calls + 1L
    db$execute("SET LOCAL ROLE authenticated")
  }, observed = function(sql) seen <<- c(seen, sql))
  gateway$call("connect"); gateway$call("begin")
  expect_identical(setup_calls, 1L)
  expect_identical(trace$log, c("dbBegin", "SET LOCAL ROLE authenticated"))
  # SQL-optagelsen afviser en sessionsbred rolleskift: kun SET LOCAL ROLE er tilladt.
  expect_false(any(grepl("^\\s*SET\\s+(SESSION\\s+)?ROLE\\b", seen, ignore.case = TRUE, perl = TRUE)))
  expect_true(any(grepl("^SET LOCAL ROLE authenticated$", seen)))
  expect_error(new_reimport_dbi_gateway(function() NULL, transaction_setup = "x"),
    "REIMPORT_TRANSACTION_SETUP_INVALID")
})

test_that("fejlende transaction_setup ruller tilbage via executoren", {
  trace <- new.env(); trace$log <- character()
  gateway <- dbi_trace_gateway(trace, function(db) stop("SETUP_FAILED"))
  expect_error(execute_reimport(reimport_manifest(), sha("e"), "dry-run", gateway), "SETUP_FAILED")
  expect_identical(trace$log, c("dbBegin", "dbRollback", "dbDisconnect"))
})

test_that("proposal-serializeren skriver fulde heltals-tokens og korteste decimaler", {
  value <- jsonlite::fromJSON(
    '{"raw":"x","n":[9007199254740991,-9007199254740991,1.0,1e0,-0,7],"c":0.9,"d":0.30000000000000004}',
    simplifyVector = FALSE)
  expect_identical(as.character(reimport_proposal_json(value)),
    '{"raw":"x","n":[9007199254740991,-9007199254740991,1,1,0,7],"c":0.9,"d":0.30000000000000004}')
  expect_error(reimport_proposal_json(list(n = 9007199254740992)), "REIMPORT_PROPOSAL_SERIALIZATION_INVALID")
  expect_error(reimport_proposal_json(list(n = Inf)), "REIMPORT_PROPOSAL_SERIALIZATION_INVALID")
})

test_that("proposal-claimværdier uden for JSON-safe-heltal afvises før ethvert gateway-kald", {
  accepted <- c("9007199254740991", "-9007199254740991", "1.0", "1e0", "-0")
  rejected <- c("9007199254740992", "-9007199254740992", "9223372036854775807",
                "-9223372036854775808", "0.5", "1e400", "1.5e0")
  with_value <- function(token) {
    manifest <- proposal_manifest()
    manifest$operations[[1L]]$claims[[1L]]$value <- jsonlite::fromJSON(
      sprintf('{"raw":"x","nested":[{"n":%s}]}', token), simplifyVector = FALSE)
    manifest
  }
  for (token in accepted) expect_silent(validate_reimport_manifest(with_value(token)))
  for (token in rejected) {
    calls <- character()
    gateway <- list(call = function(name, ...) { calls <<- c(calls, name); NULL })
    expect_error(execute_reimport(with_value(token), sha("e"), "dry-run", gateway),
      "REIMPORT_MANIFEST_PROPOSAL_VALUE_INVALID", info = token)
    expect_length(calls, 0L)
  }
})

# --- 7b L0 Task 12: golden for manifester uden import ----------------------------------------------------------------
# Kaldsekvensen (navn; for writerkald også element_id og payloadens feltnavne) og den autoriserede payload-JSON for hvert
# testmanifest i denne fil, i begge modes. Konstanten GOLDEN_KALDSEKVENS er optaget med koden FØR importstien (commit
# »test(extract): golden …«) og må ikke ændres: importstien skal efterlade manifester uden import præcis som før.
# Ud over filens fire manifester: et manifest uden import med source_evidence + person_create (de to L0-klasser).
golden_person_manifest <- function() {
  manifest <- reimport_manifest()
  manifest$expected_counts <- list(source_evidence = 1L, person_creates = 1L, canonical_delta = 0L)
  manifest$operations[[2L]] <- list(element_id = "person-create:fixture-2", dependency_class = "person_create",
    source_record_key = "fixture-2", name = "opdigtet testperson", narrative = list(text = "opdigtet tekst"))
  manifest
}

golden_manifester <- function() list(
  reimport = reimport_manifest(), proposal = proposal_manifest(),
  revision = revision_manifest(), text_revision = text_revision_manifest(), person = golden_person_manifest())

golden_writere <- c("source_evidence", "person_create", "legacy_migration", "clause_evidence", "clause_revision",
                    "source_text_revision", "interpretation_proposal")

golden_trace <- function(manifest, mode) {
  trace <- character()
  inner <- reimport_gateway(manifest, list(database_identity = "reimport-test:system-1",
    actor_id = "11111111-1111-4111-8111-111111111111", transaction_read_only = "off", source = manifest$source,
    locked_payload_count = length(manifest$operations)))$gateway$call
  gateway <- list(call = function(name, ...) {
    args <- list(...)
    trace <<- c(trace, if (name %in% golden_writere)
      paste(name, args[[2L]], paste(sort(names(args[[3L]])), collapse = ","), sep = "|") else name)
    if (identical(name, "interpretation_proposal"))
      return(list(interpretations_written = length(args[[3L]]$claims)))
    if (identical(name, "source_text_revision"))
      return(list(clauses_written = length(args[[3L]]$clauses), superseded_keys = args[[3L]]$expected_superseded_keys))
    inner(name, ...)
  })
  result <- execute_reimport(manifest, sha("e"), mode, gateway,
    if (identical(mode, "apply")) list(id = "22222222-2222-4222-8222-222222222222"))
  c(trace, paste0("status=", result$status))
}

golden_optag <- function() {
  out <- list()
  for (navn in names(golden_manifester())) {
    manifest <- golden_manifester()[[navn]]
    out[[navn]] <- list(dry_run = golden_trace(manifest, "dry-run"), apply = golden_trace(manifest, "apply"),
      authorized_json = as.character(reimport_authorized_payloads_json(manifest)))
  }
  out
}

# Optaget med dput(golden_optag()) på koden før importstien (HEAD c1a30d94); ikke håndskrevet.
GOLDEN_KALDSEKVENS <- list(reimport = list(dry_run = c("connect", "begin", "advisory_lock",
"preflight", "authorize", "preflight_authorization", "begin_batch",
"batch_result", "source_evidence|source-evidence:fixture-1|payload_sha256,source_record_key",
"finalize", "rollback", "status=finalized"), apply = c("connect",
"begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
"begin_batch", "batch_result", "source_evidence|source-evidence:fixture-1|payload_sha256,source_record_key",
"finalize", "commit", "status=finalized"), authorized_json = "{\"source-evidence:fixture-1\":{\"source_record_key\":\"fixture-1\",\"payload_sha256\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\"}}"),
    proposal = list(dry_run = c("connect", "begin", "advisory_lock",
    "preflight", "authorize", "preflight_authorization", "begin_batch",
    "batch_result", "interpretation_proposal|interpretation-proposal:fixture-1|claims,model_version,prompt_version,runner_manifest_sha256,source_record_key",
    "finalize", "rollback", "status=finalized"), apply = c("connect",
    "begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
    "begin_batch", "batch_result", "interpretation_proposal|interpretation-proposal:fixture-1|claims,model_version,prompt_version,runner_manifest_sha256,source_record_key",
    "finalize", "commit", "status=finalized"), authorized_json = "{\"interpretation-proposal:fixture-1\":{\"source_record_key\":\"fixture-1\",\"runner_manifest_sha256\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"model_version\":\"test-model\",\"prompt_version\":\"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"claims\":[{\"claim_id\":\"c1\"},{\"claim_id\":\"c2\"}]}}"),
    revision = list(dry_run = c("connect", "begin", "advisory_lock",
    "preflight", "authorize", "preflight_authorization", "begin_batch",
    "batch_result", "clause_revision|clause-revision:fixture-1|replaces_clause_set_seq,replaces_clause_set_sha256,source_record_key",
    "finalize", "rollback", "status=finalized"), apply = c("connect",
    "begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
    "begin_batch", "batch_result", "clause_revision|clause-revision:fixture-1|replaces_clause_set_seq,replaces_clause_set_sha256,source_record_key",
    "finalize", "commit", "status=finalized"), authorized_json = "{\"clause-revision:fixture-1\":{\"source_record_key\":\"fixture-1\",\"replaces_clause_set_seq\":1,\"replaces_clause_set_sha256\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\"}}"),
    text_revision = list(dry_run = c("connect", "begin", "advisory_lock",
    "preflight", "authorize", "preflight_authorization", "begin_batch",
    "batch_result", "source_text_revision|source-text-revision:fixture-1|clauses,expected_binding_loss,expected_superseded_keys,source_record_key",
    "finalize", "rollback", "status=finalized"), apply = c("connect",
    "begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
    "begin_batch", "batch_result", "source_text_revision|source-text-revision:fixture-1|clauses,expected_binding_loss,expected_superseded_keys,source_record_key",
    "finalize", "commit", "status=finalized"), authorized_json = "{\"source-text-revision:fixture-1\":{\"source_record_key\":\"fixture-1\",\"clauses\":[{\"ordinal\":1},{\"ordinal\":2}],\"expected_superseded_keys\":[\"0b000000-0000-4000-8000-000000000001\"],\"expected_binding_loss\":[{\"promotion_id\":\"2c000000-0000-4000-8000-000000000001\",\"target_type\":\"assertion\"}]}}"),
    person = list(dry_run = c("connect", "begin", "advisory_lock",
    "preflight", "authorize", "preflight_authorization", "begin_batch",
    "batch_result", "source_evidence|source-evidence:fixture-1|payload_sha256,source_record_key",
    "person_create|person-create:fixture-2|name,narrative,source_record_key",
    "finalize", "rollback", "status=finalized"), apply = c("connect",
    "begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
    "begin_batch", "batch_result", "source_evidence|source-evidence:fixture-1|payload_sha256,source_record_key",
    "person_create|person-create:fixture-2|name,narrative,source_record_key",
    "finalize", "commit", "status=finalized"), authorized_json = "{\"source-evidence:fixture-1\":{\"source_record_key\":\"fixture-1\",\"payload_sha256\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\"},\"person-create:fixture-2\":{\"source_record_key\":\"fixture-2\",\"name\":\"opdigtet testperson\",\"narrative\":{\"text\":\"opdigtet tekst\"}}}"))

test_that("golden: manifester uden import giver uændret kaldsekvens", {
  expect_identical(golden_optag(), GOLDEN_KALDSEKVENS)
})
