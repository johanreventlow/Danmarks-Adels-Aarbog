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
    aktiv <- if (is.null(sag$aar_regel_aktiv)) TRUE else sag$aar_regel_aktiv
    faktisk <- eligibility_reasons_v2(as_facts(sag$facts), graense, aktiv)
    expect_identical(faktisk, forventet, info = sag$navn)
  }
})

test_that("tekstaar_regel: samme formafgørelse som Python (delt fixture regel_cases)", {
  for (sag in cases$regel_cases) {
    # JSON null og fraværende nøgle er begge NULL i R; null-formen afvises i eksporten (jsonb_typeof) og testes dér.
    if (identical(sag$navn, "regel_er_null")) next
    regel <- if (isTRUE(sag$regel_mangler)) NULL else sag$regel
    if (isTRUE(sag$fejl)) {
      expect_error(tekstaar_regel_tilstand(regel), "EXPORT_TEKSTAAR_REGEL_INVALID", info = sag$navn)
    } else {
      forventet <- if (isTRUE(sag$forventet$aktiv)) {
        list(aktiv = TRUE, doedsgraense = sag$forventet$doedsgraense)
      } else {
        list(aktiv = FALSE)
      }
      expect_identical(tekstaar_regel_tilstand(regel), forventet, info = sag$navn)
    }
  }
  for (ugyldig in list(NULL, "ja", 1L, NA)) {
    expect_error(eligibility_reasons_v2(list(), 1906L, if (is.null(ugyldig)) 1 else ugyldig), "EXPORT_TEKSTAAR_REGEL_INVALID")
  }
})

test_that("tekstaar_gaelder: aktiv:false gælder kun importens egne records (delt fixture gaelder_cases)", {
  for (sag in cases$gaelder_cases) {
    regel <- if (isTRUE(sag$regel$aktiv)) {
      list(aktiv = TRUE, doedsgraense = sag$regel$doedsgraense)
    } else {
      list(aktiv = FALSE)
    }
    g <- tekstaar_gaelder(regel, sag$import_record)
    expect_identical(c(g$gaelder, g$graense), c(sag$forventet[[1L]], sag$forventet[[2L]]), info = sag$navn)
  }
})

test_that("begrundelse af blanktegn er tom, også NBSP og nul-bredde-tegn (Unicode-paritet med Python)", {
  tom <- function(x) grepl(BLANK_TEKST_RE, x, perl = TRUE)
  for (x in c("", " ", "\t\n\r", "\u00a0", "\u00a0\u00a0", "\u3000", "\u200b\u200d", "\ufeff", "\u2028")) {
    expect_true(tom(x), info = x)
  }
  for (x in c("b", "\u00a0b\u00a0", "a b", "\u00e6")) expect_false(tom(x), info = x)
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
  # Fail-closed delstrengssøgning (som 1939): et år indlejret i en cifferrække eller klistret til tegn tæller.
  expect_true(tekstaar_over_graense("19070 og 2500", 1906L))
  expect_true(tekstaar_over_graense("note31920", 1906L))
  expect_true(tekstaar_over_graense("æ1920ø", 1906L))     # nabotegn uden for ASCII er en grænse, ikke et skjold
  expect_false(tekstaar_over_graense("12500 og 2200", 1906L))
  expect_true(tekstaar_over_graense("d. 2O1O", 1906L))    # OCR-tolerant også for 20xx
  expect_false(tekstaar_over_graense("d. 2O1O", 2100L))
  expect_error(tekstaar_over_graense(NA_character_, 1906L), "EXPORT_TEKST_INVALID")
  # Heltal valideres strengt (som Python): hverken en kommatalstype (1906 er en double), en streng eller en bool.
  for (ugyldig in list(0L, 999L, 2101L, TRUE, "1906", 1906.5, 1906, NA, NA_integer_, c(1906L, 1907L))) {
    expect_error(tekstaar_over_graense("d. 1907", ugyldig), "EXPORT_DOEDSGRAENSE_INVALID")
  }
})

test_that("I1: uden person frikendes kun importens egne records", {
  ren <- "Alfa Bravo, f. 1801, d. 1860."
  for (art in c("person_post", "slaegt_tekst")) {
    expect_identical(eligibility_reasons_v2(list(person_status = "none", record_kind = art, text = ren,
                                                 import_record = TRUE)), character(0))
    for (ikke_bevis in list(FALSE, NA, NULL, "true", 1L, "ja")) {
      expect_identical(eligibility_reasons_v2(list(person_status = "none", record_kind = art, text = ren,
                                                   import_record = ikke_bevis)), "principal_living")
    }
    expect_identical(eligibility_reasons_v2(list(person_status = "none", record_kind = art, text = ren)),
                     "principal_living")
  }
  expect_identical(IMPORT_RENDITION_KEY_V2, "daa-2018-20-pdftotext-r2-7b")
  expect_identical(import_rendition_key_v2(IMPORT_RENDITION_KEY_V2), IMPORT_RENDITION_KEY_V2)
  expect_error(import_rendition_key_v2("daa-2018-20-pdftotext-r2"), "EXPORT_IMPORT_RENDITION_INVALID")
  expect_error(import_rendition_key_v2("syntetisk-forkert-rendition"), "EXPORT_IMPORT_RENDITION_INVALID")
  expect_error(import_rendition_key_v2(NA_character_), "EXPORT_IMPORT_RENDITION_INVALID")
})

test_that("politik_v2_uden_person_fail_closed", {
  ren <- "Alfa Bravo, f. 1801, d. 1860."
  for (art in c("person_post", "slaegt_tekst")) {
    expect_identical(eligibility_reasons_v2(list(person_status = "none", record_kind = art, text = ren,
                                                 import_record = TRUE)), character(0))
  }
  for (facts in list(
    list(person_status = "none", record_kind = "noget_andet", text = ren, import_record = TRUE),
    list(person_status = "none", record_kind = NULL, text = ren, import_record = TRUE),
    list(person_status = "none", record_kind = "person_post", text = NA_character_, import_record = TRUE),
    list(person_status = "none", record_kind = "person_post", text = "", import_record = TRUE),
    list(person_status = NA_character_, record_kind = "person_post", text = ren, import_record = TRUE),
    list(person_status = "maaske", record_kind = "person_post", text = ren, import_record = TRUE),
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
  expect_match(hoved, "o.extraction_run_id = sr.created_run_id", fixed = TRUE)   # I1: importens egne records
  expect_match(hoved, "--forventet-uden-person", fixed = TRUE)
  # v1's og 1939's forespørgsler er uændrede: v1's COALESCE(principal.hit, TRUE) findes stadig i v1-SQL'en.
  expect_match(hoved, "COALESCE(principal.hit, TRUE)", fixed = TRUE)
})
