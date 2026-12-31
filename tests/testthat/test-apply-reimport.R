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

test_that("a finalized relation-persona batch may carry the server's relation_results", {
  # private.relation_batch_results lægger nøglen på en finaliseret batch; en åben batch og en tom liste har den ikke.
  id <- "33333333-3333-4333-8333-333333333333"
  result <- list(batch_id = id, status = "finalized", replayed = TRUE, person_id_map = list(),
    relation_results = list(list(operation = "relation_persona", elements = 8L)))
  expect_no_error(validate_reimport_batch_result(result, id))
  expect_error(validate_reimport_batch_result(utils::modifyList(result, list(status = "open", replayed = FALSE)), id),
    "REIMPORT_BATCH_RESULT_INVALID")
  result$relation_results <- list()
  expect_error(validate_reimport_batch_result(result, id), "REIMPORT_BATCH_RESULT_INVALID")
  result$relation_results <- "x"
  expect_error(validate_reimport_batch_result(result, id), "REIMPORT_BATCH_RESULT_INVALID")
  result$relation_results <- NULL
  expect_error(validate_reimport_batch_result(c(result, list(andet = 1L)), id), "REIMPORT_BATCH_RESULT_INVALID")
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

# --- 7b L1a Task 5: structure_create og operationsregistret (Codex H3) -------------------------------------------------
# Opdigtet struktur (testslaegt-r); elementnøglen er structure-create: + sha256 af slug (designvalg 12).
structure_manifest <- function(counts = list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L,
                                              structure_create = 1L), dependency_class = "structure_create") {
  list(
    manifest_content_sha256 = sha("a"),
    source = list(id = 17L, profile_id = "test-structure-profile-v1", profile_sha256 = sha("b")),
    expected_counts = counts,
    operations = list(list(
      element_id = paste0("structure-create:", digest::digest("testslaegt-r", algo = "sha256", serialize = FALSE)),
      dependency_class = dependency_class,
      slaegt = list(navn = "Testslaegt-r", sorteringsnavn = "testslaegt-r", slug = "testslaegt-r"),
      rod = list(navn = "Testslaegt-r", slaegtsnavn = "Testslaegt-r"),
      linjer = list(list(kode = "I", navn = "testslaegt-r linje I", canonical_label = "testslaegt-r I", sort_order = 1L)),
      skema = list(kind = "stamtavle", label = "testslaegt-r stamtavle")
    ))
  )
}

structure_gateway <- function(manifest, receipt = list(status = "oprettet")) {
  seen <- character()
  sent <- NULL
  base <- reimport_gateway(manifest)
  inner <- base$gateway$call
  list(seen = function() seen, sent = function() sent, gateway = list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, "structure_create")) { sent <<- list(...)[[3L]]; return(receipt) }
    inner(name, ...)
  }))
}

test_that("structure_create kalder sin egen writer og tælles som structure_create", {
  manifest <- structure_manifest()
  expect_identical(names(reimport_writer_expected_counts(manifest)),
                   c("person_creates", "source_evidence", "structure_create"))
  for (status in c("oprettet", "genbrugt")) {
    g <- structure_gateway(manifest, list(status = status))
    result <- execute_reimport(manifest, sha("e"), "dry-run", g$gateway)
    expect_identical(result$status, "finalized")
    expect_true("structure_create" %in% g$seen())
    expect_false("person_create" %in% g$seen())
    # Payloaden er operationen uden runnerens felter; ingen source_id (skemaets kilde er batchens).
    expect_identical(sort(names(g$sent())), c("linjer", "rod", "skema", "slaegt"))
  }
  json <- jsonlite::fromJSON(reimport_authorized_payloads_json(manifest), simplifyVector = FALSE)
  expect_identical(json[[1L]]$linjer[[1L]]$sort_order, 1L)
})

test_that("en structure_create uden sin tælling, med flertalsnavnet eller med forkert antal afvises", {
  expect_error(validate_reimport_manifest(structure_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L))), "REIMPORT_MANIFEST_COUNTS_INVALID")
  expect_error(validate_reimport_manifest(structure_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L, structure_creates = 1L))),
    "REIMPORT_MANIFEST_COUNTS_INVALID")
  expect_error(validate_reimport_manifest(structure_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L, structure_create = 2L))),
    "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("en kvittering uden oprettet/genbrugt stopper kæden", {
  manifest <- structure_manifest()
  for (receipt in list(NULL, list(status = "ukendt"), list(slaegt_id = 1L))) {
    g <- structure_gateway(manifest, receipt)
    expect_error(execute_reimport(manifest, sha("e"), "dry-run", g$gateway),
                 "REIMPORT_WRITER_STRUCTURE_RECEIPT_INVALID")
  }
})

test_that("en ukendt operation falder aldrig igennem til person_create", {
  manifest <- structure_manifest(list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L),
                                 dependency_class = "header_evidence_ukendt")
  # Valideringen afviser den først ...
  expect_error(validate_reimport_manifest(manifest), "REIMPORT_MANIFEST_OPERATIONS_INVALID")
  # ... men dispatchen må heller ikke selv falde igennem: kør executoren med valideringen slået fra, så en
  # operation, valideringen en dag skulle kende uden en dispatch-gren, når dispatchen.
  udfoer <- execute_reimport
  miljoe <- new.env(parent = environment(execute_reimport))
  miljoe$validate_reimport_manifest <- function(manifest) invisible(manifest)
  environment(udfoer) <- miljoe
  g <- structure_gateway(manifest)
  expect_error(udfoer(manifest, sha("e"), "dry-run", g$gateway), "REIMPORT_MANIFEST_OPERATIONS_INVALID")
  expect_false("person_create" %in% g$seen())
  expect_false("finalize" %in% g$seen())
  expect_true("rollback" %in% g$seen())
})

# --- 7b L1a Task 6: record_persona_create (S2b) --------------------------------------------------------------------
# Opdigtet helpost (record-nøgle testslaegt-r-p1); payloaden er {source_record_key, mention_id, mention_text_sha256}.
record_persona_create_manifest <- function(counts = list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L,
                                                          record_persona_create = 1L),
                                           dependency_class = "record_persona_create") {
  list(
    manifest_content_sha256 = sha("a"),
    source = list(id = 17L, profile_id = "test-persona-profile-v1", profile_sha256 = sha("b")),
    expected_counts = counts,
    operations = list(list(
      element_id = "record-persona-create:testslaegt-r-p1",
      dependency_class = dependency_class,
      source_record_key = "testslaegt-r-p1",
      mention_id = "11111111-2222-4333-8444-555555555555",
      mention_text_sha256 = sha("c")
    ))
  )
}

record_persona_create_gateway <- function(manifest, receipt = list(status = "oprettet")) {
  seen <- character()
  sent <- NULL
  base <- reimport_gateway(manifest)
  inner <- base$gateway$call
  list(seen = function() seen, sent = function() sent, gateway = list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, "record_persona_create")) { sent <<- list(...)[[3L]]; return(receipt) }
    inner(name, ...)
  }))
}

test_that("record_persona_create kalder sin egen writer og tælles som record_persona_create", {
  manifest <- record_persona_create_manifest()
  expect_identical(names(reimport_writer_expected_counts(manifest)),
                   c("person_creates", "source_evidence", "record_persona_create"))
  for (status in c("oprettet", "genbrugt")) {
    g <- record_persona_create_gateway(manifest, list(status = status))
    result <- execute_reimport(manifest, sha("e"), "dry-run", g$gateway)
    expect_identical(result$status, "finalized")
    expect_true("record_persona_create" %in% g$seen())
    expect_false("person_create" %in% g$seen())
    # Payloaden er operationen uden runnerens felter: ingen person, intet ark, intet source_id.
    expect_identical(sort(names(g$sent())), c("mention_id", "mention_text_sha256", "source_record_key"))
  }
})

test_that("en record_persona_create uden sin tælling, med flertalsnavnet eller med forkert antal afvises", {
  expect_error(validate_reimport_manifest(record_persona_create_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L))), "REIMPORT_MANIFEST_COUNTS_INVALID")
  expect_error(validate_reimport_manifest(record_persona_create_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L, record_persona_creates = 1L))),
    "REIMPORT_MANIFEST_COUNTS_INVALID")
  expect_error(validate_reimport_manifest(record_persona_create_manifest(
    list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L, record_persona_create = 2L))),
    "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("en record_persona_create-kvittering uden oprettet/genbrugt stopper kæden", {
  manifest <- record_persona_create_manifest()
  for (receipt in list(NULL, list(status = "ukendt"), list(source_persona_id = "x"))) {
    g <- record_persona_create_gateway(manifest, receipt)
    expect_error(execute_reimport(manifest, sha("e"), "dry-run", g$gateway),
                 "REIMPORT_WRITER_RECORD_PERSONA_CREATE_RECEIPT_INVALID")
    expect_false("finalize" %in% g$seen())
  }
})

# --- 7b L1a Task 7: header_evidence og record_placement (S4) ------------------------------------------------------
# Opdigtede payloads. header_evidence: {run_key, rendition_content_sha256, header {…}}; record_placement: placeringens
# felter for record-nøglen testslaegt-r-p1 (section_path er en liste, så den sendes som et JSON-array).
s4_operation <- function(dependency_class) {
  if (identical(dependency_class, "header_evidence")) {
    list(element_id = "header-evidence:testregel-v1:120", dependency_class = "header_evidence",
         run_key = "testregel-v1", rendition_content_sha256 = sha("d"),
         header = list(kind = "header_linje", element_id = "header:120", char_from = 120L, char_to = 140L,
                       page_from = 3L, page_to = 3L, verbatim_text = "Testlinje I.", verbatim_sha256 = sha("f")))
  } else {
    list(element_id = "record-placement:testslaegt-r-p1", dependency_class = "record_placement",
         source_record_key = "testslaegt-r-p1", slaegt_slug = "testslaegt-r", entry_code = "I", printed_number = "1",
         generation_local = 1L, generation_global = NULL, generation_label_raw = NULL, kuld_label = NULL,
         section_path = list("header:120"), header_run_key = "testregel-v1", header_char_from = 120L)
  }
}

s4_manifest <- function(dependency_class, counts = NULL) {
  if (is.null(counts)) {
    counts <- list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L)
    counts[[dependency_class]] <- 1L
  }
  list(
    manifest_content_sha256 = sha("a"),
    source = list(id = 17L, profile_id = "test-s4-profile-v1", profile_sha256 = sha("b")),
    expected_counts = counts,
    operations = list(s4_operation(dependency_class))
  )
}

s4_gateway <- function(manifest, dependency_class, receipt = list(status = "oprettet")) {
  seen <- character()
  sent <- NULL
  base <- reimport_gateway(manifest)
  inner <- base$gateway$call
  list(seen = function() seen, sent = function() sent, gateway = list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, dependency_class)) { sent <<- list(...)[[3L]]; return(receipt) }
    inner(name, ...)
  }))
}

test_that("header_evidence og record_placement kalder hver sin writer og tælles under deres egen nøgle", {
  forventede_noegler <- list(
    header_evidence = c("header", "rendition_content_sha256", "run_key"),
    record_placement = c("entry_code", "generation_global", "generation_label_raw", "generation_local",
                         "header_char_from", "header_run_key", "kuld_label", "printed_number", "section_path",
                         "slaegt_slug", "source_record_key"))
  for (klasse in names(forventede_noegler)) {
    manifest <- s4_manifest(klasse)
    expect_identical(names(reimport_writer_expected_counts(manifest)), c("person_creates", "source_evidence", klasse))
    for (status in c("oprettet", "genbrugt")) {
      g <- s4_gateway(manifest, klasse, list(status = status))
      result <- execute_reimport(manifest, sha("e"), "dry-run", g$gateway)
      expect_identical(result$status, "finalized")
      expect_true(klasse %in% g$seen())
      expect_false("person_create" %in% g$seen())
      expect_identical(sort(names(g$sent())), forventede_noegler[[klasse]])
    }
  }
})

test_that("en header_evidence eller record_placement uden sin tælling, med flertalsnavnet eller forkert antal afvises", {
  for (klasse in c("header_evidence", "record_placement")) {
    expect_error(validate_reimport_manifest(s4_manifest(klasse,
      list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L))), "REIMPORT_MANIFEST_COUNTS_INVALID")
    flertal <- list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L)
    flertal[[paste0(klasse, "s")]] <- 1L
    expect_error(validate_reimport_manifest(s4_manifest(klasse, flertal)), "REIMPORT_MANIFEST_COUNTS_INVALID")
    forkert <- list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L)
    forkert[[klasse]] <- 2L
    expect_error(validate_reimport_manifest(s4_manifest(klasse, forkert)), "REIMPORT_MANIFEST_COUNTS_INVALID")
  }
})

test_that("en header_evidence- eller record_placement-kvittering uden oprettet/genbrugt stopper kæden", {
  koder <- c(header_evidence = "REIMPORT_WRITER_HEADER_EVIDENCE_RECEIPT_INVALID",
             record_placement = "REIMPORT_WRITER_RECORD_PLACEMENT_RECEIPT_INVALID")
  for (klasse in names(koder)) {
    manifest <- s4_manifest(klasse)
    for (receipt in list(NULL, list(status = "ukendt"), list(placement_id = "x"))) {
      g <- s4_gateway(manifest, klasse, receipt)
      expect_error(execute_reimport(manifest, sha("e"), "dry-run", g$gateway), koder[[klasse]])
      expect_false("finalize" %in% g$seen())
    }
  }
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

test_that("ingen SELECT sendes med dbExecute: RPostgres afbryder så forespørgslen, og gennem en pooler kan afbrydelsen ramme den næste", {
  udfoert <- character()
  testthat::local_mocked_bindings(
    dbExecute = function(conn, statement, ...) { udfoert <<- c(udfoert, statement); 0L },
    dbGetQuery = function(conn, statement, ...) data.frame(id = 1L, value = "{}"), .package = "DBI")
  gateway <- new_reimport_dbi_gateway(function() "fake-con")
  gateway$call("connect")
  navne <- grep("^(source_evidence|person_|identity_|fact_|koen_|spouse_|family_|membership_|samme_|relation_|import_|legacy_|clause_|source_text_|interpretation_|structure_|record_|header_)",
    names(as.list(body(gateway$call)[[3L]])), value = TRUE)
  expect_true(all(c("source_evidence", "clause_evidence", "family_create") %in% navne))
  for (navn in navne) gateway$call(navn, "batch", "element", list(a = 1L))
  expect_identical(udfoert, character())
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

# --- 7b L0 Task 12: importstien --------------------------------------------------------------------------------------
import_id <- "5555aaaa-5555-4555-8555-55555555aaaa"
noegle_tekst <- function(art, record_key) sprintf("{\"art\":\"%s\",\"noegle\":{\"record_key\":\"%s\"}}", art, record_key)

import_manifest <- function() {
  manifest <- golden_person_manifest()
  manifest$operations[[1L]]$element_key <- noegle_tekst("gennemsyn", "fixture-1")
  manifest$operations[[2L]]$element_key <- noegle_tekst("kort", "fixture-2")
  manifest$import <- list(id = import_id, package_sha256 = sha("9"))
  # Importstien genberegner manifest_content_sha256 (Codex HØJ1); hjælperen forsegler derfor manifestet som byggeren.
  manifest$manifest_content_sha256 <- reimport_manifest_content_sha256(manifest)
  manifest
}

# Mock-gateway, der optager navn og argumenter; batch_status styrer red_reimport_batch_result.
import_gateway <- function(manifest, batch_status = "open") {
  seen <- list()
  inner <- reimport_gateway(manifest, list(database_identity = "reimport-test:system-1",
    actor_id = "11111111-1111-4111-8111-111111111111", transaction_read_only = "off", source = manifest$source,
    locked_payload_count = length(manifest$operations)))$gateway$call
  list(seen = function() seen, names = function() vapply(seen, `[[`, "", "name"), gateway = list(call = function(name, ...) {
    seen[[length(seen) + 1L]] <<- list(name = name, args = list(...))
    switch(name,
      begin_import_batch = "33333333-3333-4333-8333-333333333333",
      batch_result = list(batch_id = "33333333-3333-4333-8333-333333333333", status = batch_status,
        replayed = identical(batch_status, "finalized"),
        person_id_map = if (identical(batch_status, "finalized")) list("fixture-2" = 91L) else list()),
      finalize_import_batch = list(status = "finalized", skriveliste = list()),
      set_element = invisible(NULL),
      begin_batch = , finalize = stop("legacy-kald i importstien: ", name, call. = FALSE),
      inner(name, ...))
  }))
}

test_that("import-manifest bruger begin_import_batch og finalize_import_batch", {
  manifest <- import_manifest()
  g <- import_gateway(manifest)
  result <- execute_reimport(manifest, sha("e"), "dry-run", g$gateway)
  expect_identical(g$names(), c("connect", "begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
    "begin_import_batch", "batch_result", "set_element", "source_evidence", "set_element", "person_create",
    "finalize_import_batch", "rollback"))
  expect_identical(result$status, "finalized")
  expect_identical(result$batch_id, "33333333-3333-4333-8333-333333333333")
  begin <- g$seen()[[match("begin_import_batch", g$names())]]$args
  expect_identical(begin[[1L]], list(id = "22222222-2222-4222-8222-222222222222"))
  expect_identical(begin[[2L]]$import$id, import_id)
  expect_identical(begin[[3L]], sha("e"))
  g2 <- import_gateway(manifest)
  execute_reimport(manifest, sha("e"), "apply", g2$gateway, list(id = "22222222-2222-4222-8222-222222222222"))
  expect_identical(tail(g2$names(), 2L), c("finalize_import_batch", "commit"))
})

test_that("set_element kaldes før hvert writerkald med element_id", {
  manifest <- import_manifest()
  g <- import_gateway(manifest)
  execute_reimport(manifest, sha("e"), "dry-run", g$gateway)
  seen <- g$seen()
  writere <- which(g$names() %in% c("source_evidence", "person_create"))
  expect_length(writere, 2L)
  for (i in seq_along(writere)) {
    w <- writere[[i]]
    expect_identical(seen[[w - 1L]]$name, "set_element")
    # set_element får pakkenøglen (element_key), writeren element_id med præfiks; payloaden har ingen runnerfelter.
    expect_identical(seen[[w - 1L]]$args[[1L]], manifest$operations[[i]]$element_key)
    expect_identical(seen[[w]]$args[[2L]], manifest$operations[[i]]$element_id)
    expect_false(any(reimport_runner_felter %in% names(seen[[w]]$args[[3L]])))
  }
  # Den autoriserede payload er den samme som writerens: element_key er fjernet begge steder.
  autoriseret <- jsonlite::fromJSON(reimport_authorized_payloads_json(manifest), simplifyVector = FALSE)
  expect_identical(names(autoriseret), c("source-evidence:fixture-1", "person-create:fixture-2"))
  expect_identical(autoriseret[["person-create:fixture-2"]], seen[[writere[[2L]]]]$args[[3L]])
  expect_false(any(vapply(autoriseret, function(p) "element_key" %in% names(p), logical(1))))
})

test_that("importstien: replay giver already_applied uden set_element og writere", {
  manifest <- import_manifest()
  g <- import_gateway(manifest, batch_status = "finalized")
  result <- execute_reimport(manifest, sha("e"), "apply", g$gateway, list(id = "22222222-2222-4222-8222-222222222222"))
  expect_identical(result$status, "already_applied")
  expect_identical(result$person_id_map, list("fixture-2" = 91L))
  expect_identical(g$names(), c("connect", "begin", "advisory_lock", "preflight", "authorize", "preflight_authorization",
    "begin_import_batch", "batch_result", "commit"))
})

test_that("import-feltet og element_key valideres før ethvert gatewaykald (M4)", {
  tael <- function(manifest, kode) {
    calls <- character()
    gateway <- list(call = function(name, ...) { calls <<- c(calls, name); NULL })
    expect_error(execute_reimport(manifest, sha("e"), "dry-run", gateway), kode)
    expect_length(calls, 0L)
  }
  for (import in list(list(id = import_id), list(id = toupper(import_id), package_sha256 = sha("9")),
                      list(id = import_id, package_sha256 = "x"), NULL,
                      list(id = import_id, package_sha256 = sha("9"), ekstra = 1L))) {
    manifest <- import_manifest()
    manifest["import"] <- list(import)
    tael(manifest, "REIMPORT_MANIFEST_IMPORT_INVALID")
  }
  ugyldige <- list(
    mangler = NULL,
    navn = "{\"art\":\"kort\",\"noegle\":{\"navn\":\"Testine Opdigtsen\",\"record_key\":\"fixture-2\"}}",
    ekstra_top = "{\"art\":\"kort\",\"navn\":\"Testine Opdigtsen\",\"noegle\":{\"record_key\":\"fixture-2\"}}",
    ikke_kanonisk = "{\"art\": \"kort\", \"noegle\": {\"record_key\": \"fixture-2\"}}",
    usorteret = "{\"noegle\":{\"record_key\":\"fixture-2\"},\"art\":\"kort\"}",
    ukendt_art = noegle_tekst("navn", "fixture-2"),
    kun_praedikat = "{\"art\":\"kort\",\"noegle\":{\"praedikat\":\"født\"}}",
    tom = noegle_tekst("kort", ""),
    uuid = noegle_tekst("kort", "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"),
    heltal = noegle_tekst("kort", "12"),
    tal_vaerdi = "{\"art\":\"kort\",\"noegle\":{\"record_key\":12}}",
    ikke_json = "Testine Opdigtsen",
    sti = file.path(root, "run-tests.R"),
    url = "https://example.invalid/noegle.json",
    dublet = noegle_tekst("gennemsyn", "fixture-1"))
  for (navn in names(ugyldige)) {
    manifest <- import_manifest()
    manifest$operations[[2L]]["element_key"] <- list(ugyldige[[navn]])
    tael(manifest, "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
  }
  # Et manifest uden import må gerne mangle element_key (dagens manifester).
  expect_no_error(validate_reimport_manifest(golden_person_manifest()))
})

test_that("element_key-kanoniseringen er byte-ens med afgoerelsespakkens Python-form", {
  # Facit: afgoerelse_noegle_tekst("gennemsyn", {...}) i Python 3 (json.dumps sort_keys, (",",":"), ensure_ascii=False),
  # UTF-8 som hex. Nøglen har æøå, citationstegn, backslash, </, tab, U+0001, U+2028 og U+007F.
  facit_hex <- paste0("7b22617274223a2267656e6e656d73796e222c226e6f65676c65223a7b22696e64686f6c645f736861323536223a22",
    strrep("30", 64L), "222c22706572736f6e615f6b6579223a22703a3161222c227072616564696b6174223a2266c3b86474222c22",
    "7265636f72645f6b6579223a22722dc3a6c3b8c3a5205c22715c22205c5c203c2f785c745c753030303120e280a87f227d7d")
  noegle <- list(record_key = "r-æøå \"q\" \\ </x\t\u0001  \u007f", persona_key = "p:1a",
                 indhold_sha256 = strrep("0", 64L), praedikat = "født")
  tekst <- reimport_element_key_text("gennemsyn", noegle)
  expect_identical(paste(as.character(charToRaw(tekst)), collapse = ""), facit_hex)
  expect_true(reimport_element_key_valid(tekst))
})

# --- Codex HØJ1: manifest_content_sha256 genberegnes på importstien --------------------------------------------------
# Fixturerne er build_import_manifest.py's CLI-uddata (opdigtet; æøå, citationstegn, backslash, linjeskift, tab, et
# heltal over 2^31-1 og en tom operations-liste). test_build_import_manifest.py kræver, at de er byte-ens med det, CLI'en
# bygger nu, så denne test sammenligner R med Pythons aktuelle kanonisering.
fixture_sti <- function(navn) file.path(root, "tests/testthat/fixtures", navn)
laes_manifest <- function(sti) jsonlite::fromJSON(rawToChar(readBin(sti, "raw", n = file.info(sti)$size)),
                                                  simplifyVector = FALSE)

test_that("R's kanoniske JSON er Pythons json.dumps(sort_keys, (',',':'), ensure_ascii=False)", {
  # Facit fra Python 3: json.dumps({...}, ensure_ascii=False, sort_keys=True, separators=(",", ":")) og dens sha256.
  vaerdi <- jsonlite::fromJSON(paste0("{\"g\":[1,{\"Å\":\"x\",\"z\":1,\"y\":\"ø\",\"_\":\"u\"}],\"f\":null,",
    "\"e\":true,\"d\":\"æ\\n\\\"\\\\\",\"c\":3000000000,\"b\":[],\"a\":{}}"), simplifyVector = FALSE)
  tekst <- reimport_python_canonical_json(vaerdi)
  expect_identical(tekst, enc2utf8(paste0("{\"a\":{},\"b\":[],\"c\":3000000000,\"d\":\"æ\\n\\\"\\\\\",\"e\":true,",
    "\"f\":null,\"g\":[1,{\"_\":\"u\",\"y\":\"ø\",\"z\":1,\"Å\":\"x\"}]}")))
  expect_identical(digest::digest(charToRaw(tekst), algo = "sha256", serialize = FALSE),
                   "7a7dfe0ea602b6467c511da088ac5e5addfd818e866bf4015e434470c096528d")
  # Det, der ikke kan gengives entydigt, afvises i stedet for at blive gættet.
  for (ugyldig in list(list(x = 0.5), list(x = 2^60), list(x = NA), list(x = c(1L, 2L)),
                       structure(list(1L, 2L), names = c("a", "a"))))
    expect_error(reimport_python_canonical_json(ugyldig), "REIMPORT_MANIFEST_SHA_AFVIGER")
})

test_that("manifest_content_sha256 genberegnes byte-ens med Python-CLI'ens manifester", {
  for (navn in c("import-manifest-python.json", "import-manifest-python-tom.json")) {
    m <- laes_manifest(fixture_sti(navn))
    expect_true(reimport_has_import(m))
    expect_identical(reimport_manifest_content_sha256(m), m$manifest_content_sha256)
    expect_no_error(validate_reimport_manifest(m))
  }
  fuld <- laes_manifest(fixture_sti("import-manifest-python.json"))
  expect_identical(fuld$source$id, 2147483647L)
  expect_true(is.double(fuld$operations[[1L]]$source_span$char_to))
  expect_identical(laes_manifest(fixture_sti("import-manifest-python-tom.json"))$operations, list())
})

test_that("et ændret importmanifest uden opdateret indre sha afvises før ethvert gatewaykald", {
  aendringer <- list(
    import_id = function(m) { m$import$id <- "5555bbbb-5555-4555-8555-55555555bbbb"; m },
    package_sha256 = function(m) { m$import$package_sha256 <- sha("8"); m },
    provenance = function(m) { m$provenance$generator <- "opdigtet-generator:v9"; m },
    operation = function(m) { m$operations[[1L]]$verbatim_text <- "opdigtet ændret kildetekst"; m },
    source_id = function(m) { m$source$id <- 78L; m })
  for (navn in names(aendringer)) {
    m <- aendringer[[navn]](laes_manifest(fixture_sti("import-manifest-python.json")))
    calls <- character()
    gateway <- list(call = function(name, ...) { calls <<- c(calls, name); NULL })
    expect_error(execute_reimport(m, sha("e"), "dry-run", gateway), "REIMPORT_MANIFEST_SHA_AFVIGER", info = navn)
    expect_error(execute_reimport(m, sha("e"), "apply", gateway, list(id = "22222222-2222-4222-8222-222222222222")),
                 "REIMPORT_MANIFEST_SHA_AFVIGER", info = navn)
    expect_length(calls, 0L)
  }
  # Uden import kontrolleres feltet ikke (dagens manifester; golden er uændret).
  expect_no_error(validate_reimport_manifest(golden_person_manifest()))
})

test_that("CLI: en ændret manifestfil med nyt ydre filhash stoppes af den indre sha før forbindelse", {
  sti <- fixture_sti("import-manifest-python.json")
  tekst <- rawToChar(readBin(sti, "raw", n = file.info(sti)$size))
  fra <- laes_manifest(sti)$import$id
  ny <- tempfile(fileext = ".json")
  on.exit(unlink(ny), add = TRUE)
  writeBin(charToRaw(sub(fra, "5555bbbb-5555-4555-8555-55555555bbbb", tekst, fixed = TRUE)), ny)
  ydre <- digest::digest(file = ny, algo = "sha256")
  ud <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
    c("--no-environ", shQuote(file.path(root, ".claude/skills/daa-extract/scripts/apply_reimport.R")),
      "--manifest", shQuote(ny), "--manifest-sha256", ydre, "--preview-sha256", sha("e"), "--dry-run"),
    stdout = TRUE, stderr = TRUE, env = c("PGHOST=/findes-ikke", "PGDATABASE=findes_ikke", "PGCONNECT_TIMEOUT=1")))
  expect_false(is.null(attr(ud, "status")))
  expect_true(any(grepl("REIMPORT_MANIFEST_SHA_AFVIGER", ud, fixed = TRUE)), info = paste(ud, collapse = "\n"))
  expect_false(any(grepl("connection|findes-ikke|REIMPORT_MANIFEST_HASH_INVALID", ud)), info = paste(ud, collapse = "\n"))
})

test_that("CLI: tidsgrænsen til vejen tilbage er 1-30 hele minutter; alt andet afvises før forbindelse", {
  sti <- fixture_sti("import-manifest-python.json")
  koer <- function(graense) suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
    c("--no-environ", shQuote(file.path(root, ".claude/skills/daa-extract/scripts/apply_reimport.R")),
      "--manifest", shQuote(sti), "--manifest-sha256", digest::digest(file = sti, algo = "sha256"), "--preview-sha256", sha("e"), "--dry-run",
      "--tidsgraense-min", shQuote(graense)),
    stdout = TRUE, stderr = TRUE, env = c("PGHOST=/findes-ikke", "PGDATABASE=findes_ikke", "PGCONNECT_TIMEOUT=1")))
  for (g in c("0", "31", "15min", "5'; SELECT 1 --")) expect_true(any(grepl("REIMPORT_CLI_INVALID", koer(g), fixed = TRUE)), info = g)
  expect_false(any(grepl("REIMPORT_CLI_INVALID", koer("15"), fixed = TRUE)))
})

test_that("CLI: --proev-forbindelse kræver målet og kan aldrig kombineres med et manifest eller en skrivning", {
  koer <- function(...) suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
    c("--no-environ", shQuote(file.path(root, ".claude/skills/daa-extract/scripts/apply_reimport.R")), "--proev-forbindelse", ...),
    stdout = TRUE, stderr = TRUE, env = c("PGHOST=/findes-ikke", "PGDATABASE=findes_ikke", "PGCONNECT_TIMEOUT=1")))
  maal <- c("--forventet-maal", shQuote('{"base":"x","base_oid":"1","system_identifier":"2"}'))
  afvist <- function(ud) any(grepl("REIMPORT_CLI_INVALID", ud, fixed = TRUE))
  expect_true(afvist(koer()))
  for (flag in list("--apply", "--dry-run", c("--authorization", "x"), c("--manifest", "x"))) expect_true(afvist(koer(maal, flag)), info = flag[[1L]])
  ud <- koer(maal)
  expect_false(afvist(ud))
  expect_false(any(grepl("forbindelse_ok", ud, fixed = TRUE)))   # serveren findes ikke
  expect_true(attr(ud, "status") != 0L)
})

# DBI-mock med svar pr. sætning, så den rigtige new_reimport_dbi_gateway kan køre hele importstien.
import_dbi_gateway <- function(manifest, log, profiler = "11111111-1111-4111-8111-111111111111") {
  claim <- ""
  svar <- function(statement, params) {
    p <- if (length(params)) params else list()
    if (grepl("FROM public.profiles", statement, fixed = TRUE)) return(data.frame(id = profiler))
    if (grepl("request.jwt.claim.sub',$1", statement, fixed = TRUE)) { claim <<- p[[1L]]; return(data.frame(x = "")) }
    if (grepl("AS database_identity", statement, fixed = TRUE))
      return(data.frame(database_identity = "reimport-test:system-1", actor_id = claim, transaction_read_only = "off"))
    if (grepl("gen_random_uuid", statement, fixed = TRUE)) return(data.frame(id = "44444444-4444-4444-8444-444444444444"))
    if (grepl("red_authorize_import_reimport", statement, fixed = TRUE)) {
      log$authorized_counts <- p[[7L]]
      log$authorized <- p[[8L]]
      log$import_args <- p[10:12]
      return(data.frame(id = "22222222-2222-4222-8222-222222222222"))
    }
    if (grepl("red_authorize_reimport", statement, fixed = TRUE)) {
      log$authorized <- p[[8L]]
      return(data.frame(id = "22222222-2222-4222-8222-222222222222"))
    }
    if (grepl("red_preflight_reimport_authorization", statement, fixed = TRUE))
      return(data.frame(value = as.character(jsonlite::toJSON(list(authorization_id = "22222222-2222-4222-8222-222222222222",
        database_identity = "reimport-test:system-1", source = manifest$source,
        manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = p[[3L]]), auto_unbox = TRUE))))
    if (grepl("red_begin_import_batch", statement, fixed = TRUE)) return(data.frame(id = "33333333-3333-4333-8333-333333333333"))
    if (grepl("red_reimport_batch_result", statement, fixed = TRUE))
      return(data.frame(value = "{\"batch_id\":\"33333333-3333-4333-8333-333333333333\",\"status\":\"open\",\"replayed\":false,\"person_id_map\":{}}"))
    if (grepl("red_apply_reimport_person_create", statement, fixed = TRUE)) return(data.frame(id = 91L))
    if (grepl("red_apply_reimport_interpretation_proposal", statement, fixed = TRUE)) {
      log$proposal <- p[[3L]]
      return(data.frame(value = '{"interpretations_written":6}'))
    }
    if (grepl("red_apply_reimport_import_godkendelse", statement, fixed = TRUE)) {
      log$godkendelse <- p[[3L]]
      return(data.frame(value = '{"status":"oprettet"}'))
    }
    if (grepl("red_apply_reimport_interpretation_accept", statement, fixed = TRUE)) {
      log$accept <- p[[3L]]
      return(data.frame(value = '{"status":"accepteret"}'))
    }
    if (grepl("red_finalize_import_batch", statement, fixed = TRUE))
      return(data.frame(value = "{\"status\":\"finalized\",\"skriveliste\":{}}"))
    data.frame(x = "")
  }
  testthat::local_mocked_bindings(
    dbBegin = function(conn, ...) { log$sql <- c(log$sql, "BEGIN"); invisible(TRUE) },
    dbCommit = function(conn, ...) { log$sql <- c(log$sql, "COMMIT"); invisible(TRUE) },
    dbRollback = function(conn, ...) { log$sql <- c(log$sql, "ROLLBACK"); invisible(TRUE) },
    dbDisconnect = function(conn, ...) invisible(TRUE),
    dbExecute = function(conn, statement, params = list(), ...) 1L,
    dbGetQuery = function(conn, statement, params = list(), ...) svar(statement, params),
    .package = "DBI", .env = parent.frame())
  new_reimport_dbi_gateway(function() "fake-con", sql_observer = function(sql) log$sql <- c(log$sql, sql))
}

test_that("importstien udsender ikke SET CONSTRAINTS før finalize_import_batch (Ruling 18(c))", {
  manifest <- import_manifest()
  log <- new.env(); log$sql <- character()
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = "11111111-1111-4111-8111-111111111111")
  gateway <- import_dbi_gateway(manifest, log)
  result <- execute_reimport(manifest, sha("e"), "apply", gateway, list(id = "22222222-2222-4222-8222-222222222222"))
  expect_identical(result$status, "finalized")
  sql <- log$sql
  fin <- grep("red_finalize_import_batch", sql, fixed = TRUE)
  expect_length(fin, 1L)
  # Den udskudte vagt skal affyres ved COMMIT efter finalize; ingen SET CONSTRAINTS i hele transaktionen før den.
  expect_false(any(grepl("SET\\s+CONSTRAINTS", sql[seq_len(fin)], ignore.case = TRUE)))
  expect_false(any(grepl("SET\\s+CONSTRAINTS", sql, ignore.case = TRUE)))
  # Positivt: begin_import → (set_element → writer) pr. element → finalize_import → COMMIT, og aldrig de gamle kald.
  begin <- grep("red_begin_import_batch", sql, fixed = TRUE)
  element <- grep("app.creation_import_element", sql, fixed = TRUE)
  writer <- grep("red_apply_reimport_(source_evidence|person_create)", sql)
  expect_length(begin, 1L); expect_length(element, 2L); expect_length(writer, 2L)
  expect_true(begin < element[[1L]] && element[[1L]] < writer[[1L]] && writer[[1L]] < element[[2L]] &&
              element[[2L]] < writer[[2L]] && writer[[2L]] < fin)
  expect_identical(tail(sql, 1L), "COMMIT")
  expect_false(any(grepl("red_begin_reimport\\(|red_finalize_reimport\\(", sql)))
})

test_that("aktør slås op når env mangler", {
  manifest <- import_manifest()
  log <- new.env(); log$sql <- character()
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = NA)
  gateway <- import_dbi_gateway(manifest, log, profiler = "66666666-6666-4666-8666-666666666666")
  gateway$call("connect"); gateway$call("begin")
  preflight <- gateway$call("preflight", manifest)
  expect_identical(preflight$actor_id, "66666666-6666-4666-8666-666666666666")
  expect_lt(grep("FROM public.profiles", log$sql, fixed = TRUE),
            grep("set_config('request.jwt.claim.sub'", log$sql, fixed = TRUE))
  # Uden import er aktøren stadig påkrævet (dagens adfærd), og profilerne læses ikke.
  log$sql <- character()
  expect_error(gateway$call("preflight", golden_person_manifest()), "REIMPORT_ACTOR_REQUIRED")
  expect_false(any(grepl("FROM public.profiles", log$sql, fixed = TRUE)))
  # resolve_import_actor direkte.
  expect_identical(resolve_import_actor(function(sql) data.frame(id = "66666666-6666-4666-8666-666666666666")),
                   "66666666-6666-4666-8666-666666666666")
})

test_that("to redaktører → REIMPORT_ACTOR_TVETYDIG", {
  manifest <- import_manifest()
  log <- new.env(); log$sql <- character()
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = NA)
  gateway <- import_dbi_gateway(manifest, log,
    profiler = c("66666666-6666-4666-8666-666666666666", "77777777-7777-4777-8777-777777777777"))
  gateway$call("connect"); gateway$call("begin")
  expect_error(gateway$call("preflight", manifest), "REIMPORT_ACTOR_TVETYDIG")
  expect_false(any(grepl("request.jwt.claim.sub", log$sql, fixed = TRUE)))
  expect_error(resolve_import_actor(function(sql) data.frame(id = character())), "REIMPORT_ACTOR_TVETYDIG")
  # En sat DAA_REIMPORT_ACTOR_ID vinder; profilerne læses ikke.
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = "11111111-1111-4111-8111-111111111111")
  log$sql <- character()
  expect_identical(gateway$call("preflight", manifest)$actor_id, "11111111-1111-4111-8111-111111111111")
  expect_false(any(grepl("FROM public.profiles", log$sql, fixed = TRUE)))
})

# --- 7b L1a Task 11: nøglekontrakten pr. klasse (designvalg 12) ------------------------------------------------------
# M4-kontrollen accepterer præcis de to former pr. klasse: en deterministisk klasse uden afgørelse (structure_create,
# header_evidence) har <klasse>:<sha256 af de navnefrie nøglefelter>; en afgørelsesklasse har pakkens JSON-form (de tre
# nye med klasse=<klassen> i nøglen). Registret spejler build_import_manifest.NOEGLEKONTRAKT.
hex_a <- strrep("a", 64L)
klasse_noegle <- function(klasse, record_key = "fixture-1", ekstra = NULL) {
  felter <- c(list(klasse = klasse), ekstra, list(record_key = record_key))
  felter <- felter[order(names(felter))]
  paste0("{\"art\":\"gennemsyn\",\"noegle\":{",
         paste0("\"", names(felter), "\":\"", unlist(felter), "\"", collapse = ","), "}}")
}

test_that("en deterministisk klasse accepterer kun <klasse>:<hex64>, og en afgørelsesklasse kun pakkens form", {
  for (klasse in c("structure_create", "header_evidence")) {
    expect_true(reimport_element_key_valid(paste0(klasse, ":", hex_a), klasse))
    expect_false(reimport_element_key_valid(paste0(klasse, ":", toupper(hex_a)), klasse))   # kun små bogstaver
    expect_false(reimport_element_key_valid(paste0(klasse, ":", strrep("a", 63L)), klasse))
    expect_false(reimport_element_key_valid(paste0(klasse, ":", hex_a, "\n"), klasse))
    expect_false(reimport_element_key_valid(noegle_tekst("gennemsyn", "fixture-1"), klasse))  # JSON-formen er ikke deres
  }
  # Klassens præfiks skal være operationens egen klasse.
  expect_false(reimport_element_key_valid(paste0("header_evidence:", hex_a), "structure_create"))
  expect_false(reimport_element_key_valid(paste0("structure_create:", hex_a), "header_evidence"))
  # En afgørelsesklasse kan ikke have den deterministiske form, og uden klasse gælder kun JSON-formen.
  for (klasse in c("source_evidence", "person_create", "clause_evidence", "record_persona_create", "record_placement"))
    expect_false(reimport_element_key_valid(paste0("structure_create:", hex_a), klasse))
  expect_false(reimport_element_key_valid(paste0("structure_create:", hex_a)))
  expect_false(reimport_element_key_valid(paste0("structure_create:", hex_a), "ukendt_klasse"))
})

test_that("de tre nye afgørelsesklasser kræver klasse=<klassen> i nøglen, og L0's to har ingen klasse", {
  for (klasse in c("clause_evidence", "record_persona_create", "record_placement")) {
    expect_true(reimport_element_key_valid(klasse_noegle(klasse), klasse))
    expect_false(reimport_element_key_valid(noegle_tekst("gennemsyn", "fixture-1"), klasse))        # klasse mangler
    expect_false(reimport_element_key_valid(klasse_noegle("clause_evidence"), "record_placement")) # forkert klasse
    expect_false(reimport_element_key_valid(klasse_noegle(klasse, ekstra = list(persona_key = "p:1")), klasse))
    expect_false(reimport_element_key_valid(klasse_noegle(klasse, record_key = "12"), klasse))      # rent heltal
  }
  for (klasse in c("source_evidence", "person_create")) {
    expect_true(reimport_element_key_valid(noegle_tekst("gennemsyn", "fixture-1"), klasse))
    expect_false(reimport_element_key_valid(klasse_noegle(klasse), klasse))
  }
  expect_true(reimport_element_key_valid(klasse_noegle("clause_evidence")))  # uden klasseargument: JSON-formen som hidtil
})

test_that("R's nøglekontrakt er Pythons NOEGLEKONTRAKT", {
  python <- "/usr/bin/python3"
  skip_if_not(file.exists(python))
  kode <- paste0("import json, sys; sys.path.insert(0, '", file.path(root, ".claude/skills/daa-extract/scripts"), "'); ",
    "import build_import_manifest as b; ",
    "print(json.dumps({k: {'kraever_afgoerelse': v['kraever_afgoerelse'], 'noegle_felter': list(v['noegle_felter'])} ",
    "for k, v in b.NOEGLEKONTRAKT.items()}))")
  ud <- suppressWarnings(system2(python, c("-I", "-c", shQuote(kode)), stdout = TRUE, stderr = FALSE,
                                 env = c("PYTHONDONTWRITEBYTECODE=1")))
  skip_if(!is.null(attr(ud, "status")), "python kunne ikke indlæse byggeren")
  facit <- jsonlite::fromJSON(paste(ud, collapse = ""), simplifyVector = FALSE)
  # 7b L1b Task 20b: L1b-klasserne står kun i Pythons kontrakt (deterministisk nøgle, ingen afgørelse). R genkender deres
  # nøgle <klasse>:<hex64> direkte i reimport_element_key_valid, før den slår kontrakten op.
  # Task 20c: godkendelse, accept og identitetsregel har samme deterministiske nøgle og står også kun i Pythons kontrakt.
  l1b <- c("person_from_persona", "fact_create", "koen_rule", "spouse_name", "spouse_create", "family_create",
           "family_marriage", "membership_create", "samme_som", "import_godkendelse", "interpretation_accept", "identity_rule",
           "tillaeg")
  expect_setequal(names(reimport_noegle_kontrakt), setdiff(names(facit), l1b))
  for (klasse in l1b) {
    expect_false(facit[[klasse]]$kraever_afgoerelse, info = klasse)
    expect_true(reimport_element_key_valid(paste0(klasse, ":", hex_a), klasse), info = klasse)
  }
  for (klasse in names(reimport_noegle_kontrakt)) {
    expect_identical(reimport_noegle_kontrakt[[klasse]]$kraever_afgoerelse, facit[[klasse]]$kraever_afgoerelse, info = klasse)
    expect_setequal(reimport_noegle_kontrakt[[klasse]]$noegle_felter, unlist(facit[[klasse]]$noegle_felter))
  }
})

test_that("tværsprogsfixturerne for de nye klasser genberegnes byte-ens og valideres med begge nøgleformer", {
  for (navn in c("import-manifest-python-struktur.json", "import-manifest-python-persona.json")) {
    m <- laes_manifest(fixture_sti(navn))
    expect_true(reimport_has_import(m))
    expect_identical(reimport_manifest_content_sha256(m), m$manifest_content_sha256, info = navn)
    expect_no_error(validate_reimport_manifest(m))
  }
  s <- laes_manifest(fixture_sti("import-manifest-python-struktur.json"))
  expect_true(grepl("^structure_create:[0-9a-f]{64}$", s$operations[[1L]]$element_key))
  expect_identical(s$operations[[1L]]$dependency_class, "structure_create")
  p <- laes_manifest(fixture_sti("import-manifest-python-persona.json"))
  expect_true(all(vapply(p$operations, function(o) reimport_element_key_valid(o$element_key, "record_persona_create"), logical(1))))
})

test_that("et importmanifest med en forkert nøgleform for sin klasse afvises før ethvert gatewaykald", {
  tael <- function(m) {
    calls <- character()
    gateway <- list(call = function(name, ...) { calls <<- c(calls, name); NULL })
    expect_error(execute_reimport(m, sha("e"), "dry-run", gateway), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
    expect_length(calls, 0L)
  }
  s <- laes_manifest(fixture_sti("import-manifest-python-struktur.json"))
  s$operations[[1L]]$element_key <- noegle_tekst("gennemsyn", "fixture-1")   # JSON-form på en deterministisk klasse
  tael(s)
  p <- laes_manifest(fixture_sti("import-manifest-python-persona.json"))
  p$operations[[1L]]$element_key <- paste0("record_persona_create:", hex_a)   # deterministisk form på en afgørelsesklasse
  tael(p)
  p <- laes_manifest(fixture_sti("import-manifest-python-persona.json"))
  p$operations[[1L]]$element_key <- noegle_tekst("gennemsyn", "fixture-1")    # klasse mangler i nøglen
  tael(p)
})


test_that("S3-importen hasher Python-tal og sender samme decimaler videre", {
  python <- Sys.which("python3")
  code <- paste(
    "import hashlib, json",
    "numbers = (0.9, 0.00001, 0.9999999999999999, 1.0, -0.0, 5e-324)",
    "m = {'import': {'id': '00000000-0000-4000-8000-000000000011', 'package_sha256': 'b'*64},",
    "     'source': {'id': 77, 'profile_id': 'fixture', 'profile_sha256': 'c'*64},",
    "     'expected_counts': {'person_creates': 0, 'source_evidence': 0, 'canonical_delta': 0, 'interpretation_proposals': 1},",
    "     'operations': [{'element_id': 'interpretation-proposal:fixture', 'dependency_class': 'interpretation_proposal',",
    "                    'element_key': 'interpretation_proposal:'+'d'*64,",
    "                    'claims': [{'confidence': n, 'value': r'\"0.9'} for n in numbers]}]}",
    "m['manifest_content_sha256'] = hashlib.sha256(json.dumps(m, sort_keys=True, separators=(',', ':')).encode()).hexdigest()",
    "print(json.dumps(m))", sep = "\n")
  raw <- paste0(system2(python, c("-c", shQuote(code)), stdout = TRUE), "\n")
  m <- reimport_manifest_from_json(raw)
  expect_identical(reimport_manifest_content_sha256(m), m$manifest_content_sha256)
  expect_no_error(validate_reimport_manifest(m))
  payload <- reimport_authorized_payloads_json(m)
  expect_identical(regmatches(payload, gregexpr('"confidence":[^,]+', payload))[[1L]],
                   paste0('"confidence":', c("0.9", "1e-05", "0.9999999999999999", "1.0", "-0.0", "5e-324")))
  log <- new.env()
  log$sql <- character()
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = "11111111-1111-4111-8111-111111111111")
  result <- execute_reimport(m, sha("e"), "dry-run", import_dbi_gateway(m, log))
  expect_identical(result$status, "finalized")
  expect_identical(as.character(log$authorized), as.character(payload))
  expect_identical(log$import_args, list(m$import$id, NA_character_, raw))
  expect_true(endsWith(as.character(log$authorized), paste0(as.character(log$proposal), "}")))
  route <- c("red_begin_import_batch", "app.creation_import_element",
             "red_apply_reimport_interpretation_proposal", "red_finalize_import_batch")
  expect_identical(order(vapply(route, function(part) which(grepl(part, log$sql, fixed = TRUE)), integer(1))),
                   seq_along(route))
  m$operations[[1L]]$claims[[1L]]$confidence <- 0.8
  expect_error(validate_reimport_manifest(m), "REIMPORT_MANIFEST_SHA_AFVIGER")
})

test_that("R1 transporterer operationsklasse og koersel adskilt og kalder godkendelseswritere", {
  m <- import_manifest()
  m$operationsklasse <- "slettes"
  m$koersel <- 2L
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            import_godkendelse = 1L)
  m$operations <- list(list(element_id = "import-godkendelse:rygrad",
    dependency_class = "import_godkendelse", element_key = paste0("import_godkendelse:", sha("d")),
    s3_pakke_sha256 = sha("a"), afgoerelse_sha256 = sha("b"),
    s3_manifester = list(list(batch_id = "44444444-4444-4444-8444-444444444444", manifest_text = "{}")),
    dispositioner = list()))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  log <- new.env()
  log$sql <- character()
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = "11111111-1111-4111-8111-111111111111")
  result <- execute_reimport(m, sha("e"), "dry-run", import_dbi_gateway(m, log))
  expect_identical(result$status, "finalized")
  expect_identical(log$import_args[[1L]], m$import$id)
  expect_identical(jsonlite::fromJSON(log$import_args[[2L]]), list(operationsklasse = "slettes", koersel = 2L))
  expect_identical(log$import_args[[3L]], NA_character_)
  expect_identical(jsonlite::fromJSON(log$authorized_counts),
                   list(person_creates = 0L, source_evidence = 0L, import_godkendelse = 1L))
  expect_identical(jsonlite::fromJSON(log$authorized, simplifyVector = FALSE)[[1L]],
                   jsonlite::fromJSON(log$godkendelse, simplifyVector = FALSE))

  m$operationsklasse <- "skelet"
  expect_error(validate_reimport_manifest(m), "REIMPORT_MANIFEST_IMPORT_METADATA_INVALID")
  m$koersel <- NULL
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
})

test_that("R1 validerer interpretation_accept-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            interpretation_accept = 1L)
  m$operations <- list(list(element_id = "interpretation-accept:11111111-1111-4111-8111-111111111111",
    dependency_class = "interpretation_accept", element_key = paste0("interpretation_accept:", sha("d")),
    interpretation_key = "11111111-1111-4111-8111-111111111111", version = 1L, predicate = "person.name",
    value_sha256 = sha("v"), regel = "pakke-accept-v1", package_sha256 = sha("a")))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("interpretation_accept" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "interpretation_accept:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$interpretation_accept <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer person_from_persona-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            person_from_persona = 1L)
  m$operations <- list(list(element_id = "person-from-persona:testpost-0001",
    dependency_class = "person_from_persona", element_key = paste0("person_from_persona:", sha("e")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("person_from_persona" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "person_from_persona:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$person_from_persona <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer identity_rule-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            identity_rule = 1L)
  m$operations <- list(list(element_id = "identity-rule:testpost-0001/0",
    dependency_class = "identity_rule", element_key = paste0("identity_rule:", sha("e")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("identity_rule" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "identity_rule:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$identity_rule <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer fact_create-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            fact_create = 1L)
  m$operations <- list(list(element_id = "fact-create:testpost-0001/0",
    dependency_class = "fact_create", element_key = paste0("fact_create:", sha("f")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("fact_create" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "fact_create:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$fact_create <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer koen_rule-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            koen_rule = 1L)
  m$operations <- list(list(element_id = "koen-rule:testpost-0001",
    dependency_class = "koen_rule", element_key = paste0("koen_rule:", sha("d")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("koen_rule" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "koen_rule:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$koen_rule <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer spouse_name-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            spouse_name = 1L)
  m$operations <- list(list(element_id = "spouse-name:testpost-0001#sp1",
    dependency_class = "spouse_name", element_key = paste0("spouse_name:", sha("d")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("spouse_name" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "spouse_name:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$spouse_name <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer spouse_create-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            spouse_create = 1L)
  m$operations <- list(list(element_id = "spouse-create:testpost-0001#sp1",
    dependency_class = "spouse_create", element_key = paste0("spouse_create:", sha("d")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("spouse_create" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "spouse_create:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$spouse_create <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer family_create-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            family_create = 1L)
  m$operations <- list(list(element_id = "family_create:testpost-0001:0",
    dependency_class = "family_create", element_key = paste0("family_create:", sha("e")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("family_create" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "family_create:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$family_create <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 validerer family_marriage-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            family_marriage = 1L)
  m$operations <- list(list(element_id = "family_marriage:testpost-0001:1",
    dependency_class = "family_marriage", element_key = paste0("family_marriage:", sha("e")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("family_marriage" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "family_marriage:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$family_marriage <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("R1 tillader S8-sammensætningerne af family_create, interpretation_accept og family_marriage (M-1)", {
  for (klasser in list(c("family_create", "interpretation_accept", "family_marriage"),
                       c("interpretation_accept", "family_marriage"))) {
    m <- import_manifest()
    m$operationsklasse <- "skelet"
    m$expected_counts <- c(list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L),
                           setNames(as.list(rep(1L, length(klasser))), klasser))
    m$operations <- lapply(klasser, function(k) list(element_id = paste0(k, ":testpost-0001:1"),
      dependency_class = k, element_key = paste0(k, ":", sha("e")), source_record_key = "testpost-0001"))
    m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
    expect_no_error(validate_reimport_manifest(m))
  }
})

test_that("R1 validerer membership_create-operationen og dens tællinger", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            membership_create = 1L)
  m$operations <- list(list(element_id = "membership-create:testpost-0001",
    dependency_class = "membership_create", element_key = paste0("membership_create:", sha("e")),
    source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  expect_true("membership_create" %in% names(reimport_writer_expected_counts(m)))
  bad <- m
  bad$operations[[1L]]$element_key <- "membership_create:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad))
  bad <- m
  bad$expected_counts$membership_create <- 2L
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

# --- 7b L1b Task 20g: relation_persona (skelet) ------------------------------------------------------------------
# Opdigtet fortolkningsnøgle; elementets id er relation-persona:<interpretation_key>, tællingen hedder relation_personas.
relation_persona_manifest <- function(antal = 1L, counts = NULL) {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- if (is.null(counts)) list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                                                 relation_personas = antal) else counts
  m$operations <- lapply(seq_len(antal), function(i) list(
    element_id = paste0("relation-persona:testfortolkning-", i), dependency_class = "relation_persona",
    element_key = reimport_relation_persona_key(paste0("testfortolkning-", i)), predicate = "relation.marriage",
    profile = "relation-persona-2018-20-v3", interpretation_key = paste0("testfortolkning-", i)))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  m
}

test_that("R1 validerer relation_persona (skelet): nøgle, tælling og writertællinger", {
  m <- relation_persona_manifest(2L)
  expect_no_error(validate_reimport_manifest(m))
  expect_identical(reimport_writer_expected_counts(m)$relation_personas, 2L)
  expect_true(reimport_element_key_valid(paste0("relation_persona:", sha("a")), "relation_persona"))
  expect_false(reimport_element_key_valid("relation_persona:xyz", "relation_persona"))
  expect_false(reimport_element_key_valid(paste0("relation_personas:", sha("a")), "relation_persona"))
  bad <- m
  bad$operations[[1L]]$element_key <- "relation_persona:xyz"
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
  # Samme nøgle to gange afvises.
  bad <- m
  bad$operations[[2L]]$element_key <- bad$operations[[1L]]$element_key
  bad$manifest_content_sha256 <- reimport_manifest_content_sha256(bad)
  expect_error(validate_reimport_manifest(bad), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
})

test_that("relation_persona: element_key genberegnes fra payloadens interpretation_key (Codex #786, fund 7)", {
  m <- relation_persona_manifest(2L)
  expect_no_error(validate_reimport_manifest(m))
  expect_identical(m$operations[[1L]]$element_key, paste0("relation_persona:", digest::digest(
    charToRaw('{"interpretation_key":"testfortolkning-1"}'), algo = "sha256", serialize = FALSE)))
  # En velformet nøgle (64 nuller) med genberegnet manifest-sha afvises.
  nuller <- m
  nuller$operations[[1L]]$element_key <- paste0("relation_persona:", strrep("0", 64L))
  nuller$manifest_content_sha256 <- reimport_manifest_content_sha256(nuller)
  expect_error(validate_reimport_manifest(nuller), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
  # Byttede nøgler: hver er gyldig i formen og unik, men hører til den anden payload.
  byttet <- m
  byttet$operations[[1L]]$element_key <- m$operations[[2L]]$element_key
  byttet$operations[[2L]]$element_key <- m$operations[[1L]]$element_key
  byttet$manifest_content_sha256 <- reimport_manifest_content_sha256(byttet)
  expect_error(validate_reimport_manifest(byttet), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
  # Uden interpretation_key kan nøglen ikke genberegnes.
  uden <- m
  uden$operations[[1L]]$interpretation_key <- NULL
  uden$manifest_content_sha256 <- reimport_manifest_content_sha256(uden)
  expect_error(validate_reimport_manifest(uden), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
})

test_that("relation_persona-tællingen hedder relation_personas; ental, forkert antal og manglende tælling afvises", {
  for (counts in list(
    list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L, relation_persona = 1L),
    list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L, relation_personas = 2L),
    list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L))) {
    expect_error(validate_reimport_manifest(relation_persona_manifest(1L, counts)), "REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  # Tællingen uden operationer er også et brud.
  m <- relation_persona_manifest(1L)
  m$operations <- list()
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_error(validate_reimport_manifest(m), "REIMPORT_MANIFEST_COUNTS_INVALID")
})

test_that("relation_persona er skelet: koersel afvises, og slettes uden koersel afvises", {
  m <- relation_persona_manifest(1L)
  expect_null(m$koersel)
  withkoersel <- m
  withkoersel$koersel <- 2L
  withkoersel$manifest_content_sha256 <- reimport_manifest_content_sha256(withkoersel)
  expect_error(validate_reimport_manifest(withkoersel), "REIMPORT_MANIFEST_IMPORT_METADATA_INVALID")
  slettes <- m
  slettes$operationsklasse <- "slettes"
  slettes$manifest_content_sha256 <- reimport_manifest_content_sha256(slettes)
  expect_error(validate_reimport_manifest(slettes), "REIMPORT_MANIFEST_IMPORT_METADATA_INVALID")
  # Uden import (ingen R1-metadata) afvises R1-nøglerne også.
  uden_import <- m
  uden_import$import <- NULL
  uden_import$manifest_content_sha256 <- reimport_manifest_content_sha256(uden_import)
  expect_error(validate_reimport_manifest(uden_import), "REIMPORT_MANIFEST_IMPORT_METADATA_INVALID")
})

test_that("relation_persona kalder red_apply_reimport_relation_persona og kræver en kvittering med hash", {
  seen <- character()
  sent <- NULL
  m <- relation_persona_manifest(1L)
  g <- import_gateway(m)
  inner <- g$gateway$call
  gateway <- list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, "relation_persona")) { sent <<- list(...)[[3L]]; return(list(result_receipt_sha256 = sha("c"))) }
    inner(name, ...)
  })
  result <- execute_reimport(m, sha("e"), "dry-run", gateway)
  expect_true("relation_persona" %in% seen)
  expect_false("person_create" %in% seen)
  # Payloaden er operationen uden runnerens felter.
  expect_identical(sort(names(sent)), c("interpretation_key", "predicate", "profile"))
  for (receipt in list(NULL, list(), list(result_receipt_sha256 = "xyz"), list(status = "oprettet"))) {
    broken <- list(call = function(name, ...) {
      if (identical(name, "relation_persona")) return(receipt)
      inner(name, ...)
    })
    expect_error(execute_reimport(m, sha("e"), "dry-run", broken), "REIMPORT_WRITER_RELATION_PERSONA_RECEIPT_INVALID")
  }
})

test_that("R1 tillader person_from_persona og membership_create i samme batch (medlemskab efter personens oprettelse)", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  klasser <- c("person_from_persona", "membership_create")
  m$expected_counts <- c(list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L),
                         setNames(as.list(rep(1L, length(klasser))), klasser))
  m$operations <- lapply(klasser, function(k) list(element_id = paste0(k, ":testpost-0001:1"),
    dependency_class = k, element_key = paste0(k, ":", sha("e")), source_record_key = "testpost-0001"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
})

test_that("R1 tillader person_from_persona og identity_rule i samme batch (klyngemedlemmer bindes sammen med oprettelsesposten)", {
  m <- import_manifest()
  m$operationsklasse <- "skelet"
  m$expected_counts <- list(person_creates = 0L, source_evidence = 0L, canonical_delta = 0L,
                            person_from_persona = 1L, identity_rule = 2L)
  m$operations <- list(
    list(element_id = "person-from-persona:testpost-0001", dependency_class = "person_from_persona",
         element_key = paste0("person_from_persona:", sha("e")), source_record_key = "testpost-0001"),
    list(element_id = "identity-rule:testpost-0002/0", dependency_class = "identity_rule",
         element_key = paste0("identity_rule:", sha("a")), source_record_key = "testpost-0002"),
    list(element_id = "identity-rule:testpost-0003/0", dependency_class = "identity_rule",
         element_key = paste0("identity_rule:", sha("b")), source_record_key = "testpost-0003"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  expect_no_error(validate_reimport_manifest(m))
  counts <- reimport_writer_expected_counts(m)
  expect_equal(counts$person_from_persona, 1L)
  expect_equal(counts$identity_rule, 2L)
})

# --- 7b L1b PR 3, Task 15a: importens overgange (aktivér, skjul, fortryd) --------------------------------------------
overgang_manifest <- function(klasse, med_import = TRUE) {
  m <- import_manifest()
  if (!med_import) m$import <- NULL
  m$operationsklasse <- "skelet"
  m$expected_counts <- setNames(list(0L, 0L, 0L, 1L), c("person_creates", "source_evidence", "canonical_delta", klasse))
  m$operations <- list(list(element_id = paste0(gsub("_", "-", klasse), ":import-fixture"),
    dependency_class = klasse, element_key = paste0(klasse, ":", sha("e")), source_record_key = "fixture-1"))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  m
}

overgang_gateway <- function(manifest, klasse, kvittering) {
  seen <- character()
  inner <- reimport_gateway(manifest, list(database_identity = "reimport-test:system-1",
    actor_id = "11111111-1111-4111-8111-111111111111", transaction_read_only = "off", source = manifest$source,
    locked_payload_count = length(manifest$operations)))$gateway$call
  list(names = function() seen, gateway = list(call = function(name, ...) {
    seen <<- c(seen, name)
    if (identical(name, klasse)) return(kvittering)
    switch(name,
      begin_import_overgang = "33333333-3333-4333-8333-333333333333",
      begin_import_batch = , begin_batch = stop("forkert startvej for en overgang: ", name, call. = FALSE),
      batch_result = list(batch_id = "33333333-3333-4333-8333-333333333333", status = "open", replayed = FALSE,
                          person_id_map = list()),
      finalize_import_batch = list(status = "finalized", skriveliste = list()),
      set_element = invisible(NULL),
      inner(name, ...))
  }))
}

test_that("overgange: begin_import_overgang, writerkald og de tre kvitteringsgrene", {
  for (klasse in c("import_activate", "import_hide", "import_reverse")) {
    m <- overgang_manifest(klasse)
    expect_no_error(validate_reimport_manifest(m))
    g <- overgang_gateway(m, klasse, list(status = "ok"))
    result <- execute_reimport(m, sha("e"), "dry-run", g$gateway)
    expect_identical(result$status, "finalized", info = klasse)
    expect_true("begin_import_overgang" %in% g$names(), info = klasse)
    expect_false("begin_import_batch" %in% g$names(), info = klasse)
    expect_true(klasse %in% g$names(), info = klasse)
    kode <- sprintf("REIMPORT_WRITER_%s_RECEIPT_INVALID", toupper(klasse))
    g2 <- overgang_gateway(m, klasse, NULL)
    expect_error(execute_reimport(m, sha("e"), "dry-run", g2$gateway), kode, info = klasse)
    g3 <- overgang_gateway(m, klasse, list(status = c("a", "b")))
    expect_error(execute_reimport(m, sha("e"), "dry-run", g3$gateway), kode, info = klasse)
  }
})

test_that("overgange kræver manifest$import og gatewayet bruger importens id (M9)", {
  for (klasse in c("import_activate", "import_hide", "import_reverse")) {
    m <- overgang_manifest(klasse, med_import = FALSE)
    calls <- character()
    gateway <- list(call = function(name, ...) { calls <<- c(calls, name); NULL })
    expect_error(execute_reimport(m, sha("e"), "dry-run", gateway), "REIMPORT_OVERGANG_IMPORT_KRAEVET", info = klasse)
    expect_length(calls, 0L)
  }
  m <- overgang_manifest("import_activate")
  g <- overgang_gateway(m, "import_activate", list(status = "ok"))
  seen_args <- NULL
  inner_call <- g$gateway$call
  g$gateway$call <- function(name, ...) { if (identical(name, "begin_import_overgang")) seen_args <<- list(...); inner_call(name, ...) }
  execute_reimport(m, sha("e"), "dry-run", g$gateway)
  expect_identical(seen_args[[2L]]$import$id, import_id)
})

# --- 7b L1b PR 3, fix I7: overgange autoriseres altid importbundet ----------------------------------------------------
autoriser_med_dbi <- function(m) {
  log <- new.env(); log$sql <- character()
  withr::local_envvar(DAA_REIMPORT_ACTOR_ID = "11111111-1111-4111-8111-111111111111", .local_envir = parent.frame())
  gw <- import_dbi_gateway(m, log)
  gw$call("connect"); gw$call("begin"); gw$call("preflight", m)
  gw$call("authorize", m, sha("e"), "dry-run", NULL)
  log
}

test_that("en overgang uden R1-metadata autoriseres stadig med red_authorize_import_reimport og importens id (I7)", {
  for (klasse in c("import_activate", "import_hide", "import_reverse")) {
    m <- overgang_manifest(klasse)
    m$operationsklasse <- NULL
    m$koersel <- NULL
    m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
    expect_no_error(validate_reimport_manifest(m))
    args <- reimport_import_authorization_args(m)
    expect_length(args, 3L)
    expect_identical(args[[1L]], m$import$id)
    expect_identical(args[[2L]], NA_character_)
    expect_identical(args[[3L]], NA_character_)
    log <- autoriser_med_dbi(m)
    expect_identical(log$import_args[[1L]], m$import$id, info = klasse)
    expect_true(is.na(log$import_args[[2L]]), info = klasse)
    expect_true(is.na(log$import_args[[3L]]), info = klasse)
  }
})

test_that("et ikke-overgangsmanifest uden metadata bruger stadig red_authorize_reimport (I7)", {
  m <- import_manifest()
  expect_length(reimport_import_authorization_args(m), 0L)
  log <- autoriser_med_dbi(m)
  expect_null(log$import_args)
  expect_false(is.null(log$authorized))
})
