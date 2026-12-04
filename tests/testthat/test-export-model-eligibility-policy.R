# Eligibility-politikken exclusion-2018-20-v2 (7b L1a Task 10): den rene R-afgørelse, uden en base.
# Samme fixture-sager som Python (test_eligibility_politik_v2.py); parity på litteralerne tjekkes dér.
# Alle data er opdigtede. GDPR-vagt: alt, der ikke er et eksplicit positivt svar, udelukker.
root <- normalizePath(file.path(testthat::test_path(), "../.."))
scripts <- file.path(root, ".claude/skills/daa-extract/scripts")
source(file.path(scripts, "export_model_eligibility_policy.R"))
cases <- jsonlite::fromJSON(file.path(scripts, "fixtures", "eligibility-v2-cases.json"),
                            simplifyVector = FALSE)

as_facts <- function(facts) {
  # JSON null -> NULL i listen; reasons-funktionen læser dem som »ikke givet«.
  facts
}

test_that("fixture-sagerne giver præcis de forventede årsager (som i Python)", {
  expect_identical(cases$default_graense, 1906L)
  for (sag in cases$cases) {
    graense <- if (is.null(sag$graense)) cases$default_graense else sag$graense
    forventet <- as.character(unlist(sag$forventet))
    forventet <- if (length(forventet) == 0L) character(0) else forventet
    faktisk <- eligibility_reasons_v2(as_facts(sag$facts), graense)
    expect_identical(faktisk, forventet, info = sag$navn)
  }
})

test_that("politik_v2_udelukker_aar_over_graense", {
  expect_identical(DOEDSGRAENSE_DEFAULT, 1906L)
  expect_true(tekstaar_over_graense("d. 1907.", 1906L))
  expect_false(tekstaar_over_graense("d. 1906.", 1906L))
  expect_false(tekstaar_over_graense("d. 1905, nævnt 1623.", 1906L))
  expect_true(tekstaar_over_graense("1801-1931", 1906L))
  expect_true(tekstaar_over_graense("d.1920", 1906L))
  expect_true(tekstaar_over_graense("d. l9l5", 1906L))   # OCR-tolerant
  expect_false(tekstaar_over_graense("d. IS1O", 2000L))
  expect_false(tekstaar_over_graense("19070 og 2500", 1906L))
  expect_true(tekstaar_over_graense("æ1920ø", 1906L))     # nabotegn uden for ASCII er en grænse, ikke et skjold
  expect_error(tekstaar_over_graense(NA_character_, 1906L), "EXPORT_TEKST_INVALID")
  for (ugyldig in list(0, 999, 2101, TRUE, "1906", 1906.5, NA)) {
    expect_error(tekstaar_over_graense("d. 1907", ugyldig), "EXPORT_DOEDSGRAENSE_INVALID")
  }
})

test_that("politik_v2_uden_person_fail_closed", {
  ren <- "Alfa Bravo, f. 1801, d. 1860."
  for (art in c("person_post", "slaegt_tekst")) {
    expect_identical(eligibility_reasons_v2(list(person_status = "none", record_kind = art, text = ren)),
                     character(0))
  }
  for (facts in list(
    list(person_status = "none", record_kind = "noget_andet", text = ren),
    list(person_status = "none", record_kind = NULL, text = ren),
    list(person_status = "none", record_kind = "person_post", text = NA_character_),
    list(person_status = "none", record_kind = "person_post", text = ""),
    list(person_status = NA_character_, record_kind = "person_post", text = ren),
    list(person_status = "maaske", record_kind = "person_post", text = ren),
    list(record_kind = "person_post", text = ren),
    list()
  )) {
    expect_identical(eligibility_reasons_v2(facts), "principal_living")
  }
  expect_error(eligibility_reasons_v2(NULL), "EXPORT_FACTS_INVALID")
})

test_that("politikfilens litteraler: lukket sæt, recordarter og tre politikker", {
  expect_identical(EXCLUSION_REASONS_V2,
                   c("principal_living", "relative_living", "spouse_undated_marriage",
                     "birth_year_text_filter", "tekstaar_over_doedsgraense"))
  expect_identical(RECORD_KINDER_UDEN_PERSON, c("person_post", "slaegt_tekst"))
  expect_identical(unname(POLICY_EDITION[c("exclusion-2018-20-v1", "exclusion-2018-20-v2", "exclusion-1939-v1")]),
                   c("2018-20", "2018-20", "1939"))
  expect_length(POLICY_EDITION, 3L)
})

test_that("eksporten kender v2 og binder politikfilens hash", {
  hoved <- paste(readLines(file.path(scripts, "export_model_eligibility.R"), warn = FALSE), collapse = "\n")
  expect_match(hoved, 'source(file.path(script_dir, "export_model_eligibility_policy.R"))', fixed = TRUE)
  expect_match(hoved, "rules_policy_sha256", fixed = TRUE)
  expect_match(hoved, "SQL_2018_20_V2", fixed = TRUE)
  # v1's og 1939's forespørgsler er uændrede: v1's COALESCE(principal.hit, TRUE) findes stadig i v1-SQL'en.
  expect_match(hoved, "COALESCE(principal.hit, TRUE)", fixed = TRUE)
})
