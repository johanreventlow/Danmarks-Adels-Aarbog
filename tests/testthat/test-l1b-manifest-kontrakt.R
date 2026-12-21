library(testthat)

# 7b L1b, slutreview V6: Python-byggede manifester (en pr. L1b-klasse) gennem R's validate_reimport_manifest.
# Fixturerne l1b-manifest-<klasse>.json genereres af .claude/skills/daa-extract/scripts/byg_l1b_kontrakt_fixtures.py (opdigtede data);
# test_l1b_kontrakt_fixtures.py kræver, at de er byte-ens med det, byggerne giver nu. Manifesterne læses som runneren gør (reimport_manifest_from_json).
root <- normalizePath(file.path(getwd(), "../.."), mustWork = TRUE)
source(file.path(root, ".claude/skills/daa-extract/scripts/apply_reimport_helpers.R"), local = TRUE)

l1b_fixtur <- function(klasse) {
  sti <- file.path(root, "tests/testthat/fixtures", paste0("l1b-manifest-", klasse, ".json"))
  reimport_manifest_from_json(rawToChar(readBin(sti, "raw", n = file.info(sti)$size)))
}

l1b_klasser <- c("person_from_persona", "fact_create", "koen_rule", "spouse_name", "spouse_create", "family_create",
                 "family_marriage", "membership_create", "import_godkendelse", "interpretation_accept", "identity_rule",
                 "relation_persona")

test_that("fixturerne dækker præcis de tolv L1b-klasser", {
  filer <- list.files(file.path(root, "tests/testthat/fixtures"), pattern = "^l1b-manifest-.*\\.json$")
  expect_setequal(filer, paste0("l1b-manifest-", l1b_klasser, ".json"))
})

for (klasse in l1b_klasser) {
  test_that(paste("R validerer det Python-byggede L1b-manifest for", klasse), {
    m <- l1b_fixtur(klasse)
    expect_true(reimport_has_import(m))
    # R genberegner det indre hash (kanonisk JSON) til Pythons.
    expect_identical(reimport_manifest_content_sha256(m), m$manifest_content_sha256)
    expect_no_error(validate_reimport_manifest(m))
    # Tællingen hedder klassens navn (relation_persona: relation_personas) og er antallet af operationer; canonical_delta er 0.
    navn <- if (identical(klasse, "relation_persona")) "relation_personas" else klasse
    tal <- reimport_writer_expected_counts(m)
    expect_identical(tal[[navn]], length(m$operations), info = klasse)
    expect_identical(m$expected_counts$canonical_delta, 0L, info = klasse)
    expect_gte(length(m$operations), 1L)
    for (op in m$operations) {
      expect_identical(op$dependency_class, klasse)
      expect_true(reimport_element_key_valid(op$element_key, klasse), info = op$element_key)
    }
    # R1: relationspersonaer er skelet uden koersel; resten er slettes med kørselsnummer.
    if (identical(klasse, "relation_persona")) {
      expect_identical(m$operationsklasse, "skelet")
      expect_null(m$koersel)
    } else {
      expect_identical(m$operationsklasse, "slettes")
      expect_identical(m$koersel, 2L)
    }
    # Payloaden (operationen uden runnerens felter) kan bygges for hver operation.
    expect_no_error(reimport_authorized_payloads(m))
    expect_setequal(names(reimport_authorized_payloads(m)), vapply(m$operations, `[[`, "", "element_id"))
  })
}

test_that("R genberegner relationspersonaens element_key fra interpretation_key (Codex #786, fund 7)", {
  m <- l1b_fixtur("relation_persona")
  # Rs nøgle er Pythons (deterministisk_noegle_tekst) for fixturens fortolkningsnøgle.
  expect_identical(reimport_relation_persona_key("opdigtet-fortolkning-1"),
                   "relation_persona:9f1c118040bfa82924d16eea5ff446ab9bf19b9cef0ba2f8796276a64684b3b5")
  for (op in m$operations) expect_identical(op$element_key, reimport_relation_persona_key(op$interpretation_key))
  # Codex' gengivelse: nøglen erstattet med 64 nuller og manifestets sha genberegnet blev accepteret.
  nuller <- m
  nuller$operations[[1L]]$element_key <- paste0("relation_persona:", strrep("0", 64L))
  nuller$manifest_content_sha256 <- reimport_manifest_content_sha256(nuller)
  expect_error(validate_reimport_manifest(nuller), "REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
})

test_that("et L1b-manifest med forkert tællingsnavn eller manglende canonical_delta afvises af R", {
  m <- l1b_fixtur("relation_persona")
  uden <- m
  uden$expected_counts$canonical_delta <- NULL
  uden$manifest_content_sha256 <- reimport_manifest_content_sha256(uden)
  expect_error(validate_reimport_manifest(uden), "REIMPORT_MANIFEST_COUNTS_INVALID")
  ental <- m
  names(ental$expected_counts)[names(ental$expected_counts) == "relation_personas"] <- "relation_persona"
  ental$manifest_content_sha256 <- reimport_manifest_content_sha256(ental)
  expect_error(validate_reimport_manifest(ental), "REIMPORT_MANIFEST_COUNTS_INVALID")
})
