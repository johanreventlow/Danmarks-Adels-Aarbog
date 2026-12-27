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
                 "relation_persona", "samme_som", "tillaeg")

test_that("fixturerne dækker præcis de tretten L1b-klasser og tillægget", {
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

# Fake gateway til execute_reimport: kvitteringerne har serverens form pr. klasse; `log` samler writerkaldene (klasse, element, payload).
l1b_gateway <- function(manifest, log) {
  u <- "11111111-1111-4111-8111-111111111111"
  kvittering <- list(fact_create = list(status = "skrevet"), koen_rule = list(status = "sat"),
    spouse_name = list(status = "accepteret"), spouse_create = list(status = "oprettet"), family_create = list(status = "oprettet"),
    family_marriage = list(status = "oprettet"), membership_create = list(status = "oprettet"),
    import_godkendelse = list(status = "skrevet"), interpretation_accept = list(status = "accepteret"),
    identity_rule = list(status = "bundet"), samme_som = list(status = "oprettet"), tillaeg = list(status = "skrevet"), relation_persona = list(result_receipt_sha256 = strrep("b", 64L)))
  person <- 4240L
  list(call = function(name, ...) {
    args <- list(...)
    if (name %in% l1b_klasser) {
      log$kald <- c(log$kald, list(list(klasse = name, element = args[[2L]], payload = args[[3L]])))
      if (identical(name, "person_from_persona")) { person <<- person + 1L; return(person) }
      return(kvittering[[name]])
    }
    switch(name,
      authorize = args[[4L]],
      preflight = list(database_identity = "x", actor_id = u, transaction_read_only = "off", source = manifest$source,
                       locked_payload_count = length(manifest$operations)),
      preflight_authorization = list(authorization_id = u, database_identity = "x", source = manifest$source,
                                     manifest_sha256 = manifest$manifest_content_sha256, preview_sha256 = strrep("a", 64L)),
      begin_import_batch = u,
      batch_result = list(batch_id = u, status = "open", replayed = FALSE, person_id_map = list()),
      finalize_import_batch = list(status = "finalized", skriveliste = list()),
      NULL)
  })
}

# Validering alene fangede ikke, at S5-grenen læste et felt, Python-payloaden ikke har: hver fixtur køres gennem hele writerforløbet.
for (klasse in l1b_klasser) {
  test_that(paste("execute_reimport kalder writeren for det Python-byggede L1b-manifest for", klasse), {
    m <- l1b_fixtur(klasse)
    log <- new.env()
    res <- execute_reimport(m, strrep("a", 64L), "apply", l1b_gateway(m, log), list(id = "11111111-1111-4111-8111-111111111111"))
    expect_identical(res$status, "finalized")
    expect_identical(vapply(log$kald, `[[`, "", "klasse"), rep(klasse, length(m$operations)))
    expect_identical(vapply(log$kald, `[[`, "", "element"), vapply(m$operations, `[[`, "", "element_id"))
    if (identical(klasse, "person_from_persona")) {
      # S5 returnerer personens id pr. post: kortet er nøglet på payloadens record_key.
      expect_identical(names(res$person_id_map), vapply(m$operations, `[[`, "", "record_key"))
      expect_identical(unname(unlist(res$person_id_map)), 4240L + seq_along(m$operations))
    }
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

test_that("nøglen i et tillægs element har serverens form (listerne deles med SQL og Python)", {
  noegler <- jsonlite::fromJSON(file.path(root, "tests/sql/import-kontrol/tillaeg-noegler.json"), simplifyVector = FALSE)
  med <- function(noegle) {
    m <- l1b_fixtur("tillaeg")
    m$operations[[1L]]$element_id <- paste0("tillaeg:proeve:", noegle)
    m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
    m
  }
  # »kun_serveren« er navne og datoer med nøglens form: dem kan kun databasen afvise, når autorisationen udstedes.
  for (k in c(unlist(noegler$gyldige), unlist(noegler$kun_serveren), strrep("a", 200L))) expect_no_error(validate_reimport_manifest(med(k)))
  expect_true(any(grepl("Kvastebro", unlist(noegler$ugyldige))))
  for (k in c(unlist(noegler$ugyldige), strrep("a", 201L)))
    expect_error(validate_reimport_manifest(med(k)), "REIMPORT_MANIFEST_ELEMENT_ID_INVALID", info = k)
  # Kun tillæg: andre klassers element er uændret.
  expect_true(reimport_tillaeg_element_ok(list(dependency_class = "fact_create", element_id = "fact-create:Zimbelord Kvastebro")))
})
