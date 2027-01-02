# #883 (B9): terminaldelen af apply_reimport.R --luk-frist, uden database. Selve funktionen prøves i tests/sql/test-tillaeg-kerne.sql, gruppen frist_lukkes.
library(testthat)
lf_rod <- normalizePath(file.path(getwd(), "../.."), mustWork = TRUE)
lf_mappe <- file.path(lf_rod, ".claude/skills/daa-extract/scripts")
source(file.path(lf_mappe, "luk_frist.R"), local = TRUE)

lf_noegle <- "proeve-liste-1"
lf_import <- list(id = "5555aaaa-5555-4555-8555-55555555aaaa", navn = "Opdigtet årbog, proeve-liste-1", status = "publiceret", udgivet = "01.02.2030",
  grund = NA_character_, personer = 3L, koersel = 2L, base = "proevebase", vaert = "proeve.example")
lf_svar <- paste(lf_noegle, "4711")

# Kører luk_frist med en attrap og en fast kode. Giver exit-koden, udskriften, spørgsmålene, de kald, der gik til basen, og udskriften, da koden blev lavet.
lf_koer <- function(svar = lf_svar, terminal = TRUE, import = lf_import) {
  log <- new.env(); log$kald <- character(); log$spurgt <- character(); log$ud <- character(); log$foer_kode <- NULL
  gateway <- list(
    hent = function(noegle) { log$kald <- c(log$kald, "hent"); import },
    luk = function(id, noegle, koersel) { log$kald <- c(log$kald, paste("luk", id, noegle, koersel)); list(grund = "redaktoer_valg") })
  status <- luk_frist(lf_noegle, terminal, gateway, function(tekst) { log$spurgt <- c(log$spurgt, tekst); svar },
    skriv = function(...) log$ud <- c(log$ud, paste0(...)), kode = function() { log$foer_kode <- log$ud; "4711" })
  list(status = status, ud = paste(log$ud, collapse = "\n"), spurgt = log$spurgt, kald = log$kald, foer_kode = log$foer_kode)
}
lf_luk_kaldt <- function(r) any(startsWith(r$kald, "luk"))

test_that("nøglen og koden lukker den viste kørsel, og intet andet vises end base, navn, dag og antal", {
  r <- lf_koer()
  expect_identical(r$status, 0L)
  expect_identical(r$kald, c("hent", paste("luk", lf_import$id, lf_noegle, 2L)))
  expect_match(r$ud, "Database:           proevebase på proeve.example", fixed = TRUE)
  expect_match(r$ud, lf_import$navn, fixed = TRUE)
  expect_match(r$ud, "01.02.2030", fixed = TRUE)
  expect_match(r$ud, "Oprettede personer: 3", fixed = TRUE)
  expect_match(r$ud, "Importen kan derefter aldrig fortrydes. Fejl skal rettes person for person.", fixed = TRUE)
  expect_length(r$spurgt, 1L)
  expect_match(r$spurgt, paste0('"', lf_svar, '"'), fixed = TRUE)
  # Koden laves først, når alt om importen står på skærmen.
  expect_true(any(grepl("aldrig fortrydes", r$foer_kode, fixed = TRUE)))
})

test_that("også en ukendt nøgle viser, hvilken base der er spurgt", {
  r <- lf_koer(import = list(base = "proevebase", vaert = "proeve.example"))
  expect_identical(r$status, 1L)
  expect_match(r$ud, "Database:           proevebase på proeve.example", fixed = TRUE)
  expect_match(r$ud, "Der findes ingen import med den nøgle", fixed = TRUE)
  expect_length(r$spurgt, 0L)
  expect_false(lf_luk_kaldt(r))
})

test_that("uden en vært står der lokal socket", {
  for (vaert in list("", NA_character_, NULL)) {
    r <- lf_koer(import = modifyList(lf_import, list(vaert = if (is.null(vaert)) "" else vaert)))
    expect_match(r$ud, "Database:           proevebase på lokal socket", fixed = TRUE)
  }
})

test_that("uden en kode som argument laves der en ny med fire cifre hver gang", {
  koder <- vapply(1:20, function(i) {
    spurgt <- NULL
    luk_frist(lf_noegle, TRUE, list(hent = function(noegle) lf_import, luk = function(...) stop("må ikke kaldes")),
      function(tekst) { spurgt <<- tekst; "" }, skriv = function(...) NULL)
    sub(paste0('^.*"', lf_noegle, ' ([0-9]{4})".*$'), "\\1", spurgt)
  }, "")
  expect_true(all(grepl("^[0-9]{4}$", koder)))
  expect_gt(length(unique(koder)), 10L)
})

test_that("uden en terminal sker der intet, heller ikke en læsning", {
  r <- lf_koer(terminal = FALSE)
  expect_identical(r$status, 1L)
  expect_length(r$kald, 0L)
  expect_length(r$spurgt, 0L)
})

test_that("et tomt, forkert eller kendt-på-forhånd svar lukker ikke", {
  for (svar in list("", character(), "ja", lf_noegle, "4711", paste(lf_noegle, "4712"), paste0(lf_svar, " "), toupper(lf_svar),
      paste("proeve-liste-2", "4711"), NA_character_)) {
    r <- lf_koer(svar = svar)
    expect_identical(r$status, 1L)
    expect_false(lf_luk_kaldt(r))
  }
})

test_that("ukendt, ikke udgivet og allerede lukket import giver intet spørgsmål", {
  for (tilfaelde in list(list(import = list(base = "proevebase", vaert = ""), status = 1L), list(import = modifyList(lf_import, list(status = "skjult igen")), status = 1L),
      list(import = modifyList(lf_import, list(grund = "14_dage")), status = 0L))) {
    gateway_import <- tilfaelde$import
    r <- lf_koer(import = gateway_import)
    expect_identical(r$status, tilfaelde$status)
    expect_length(r$spurgt, 0L)
    expect_false(lf_luk_kaldt(r))
  }
})

test_that("fejler forbindelsen eller målet, siger beskeden, at intet er forsøgt", {
  for (fejl in c("KAEDE_MAAL_AFVIGER: runneren rammer en anden database end psql", "ERROR: KAEDE_LOKAL_KOPI_AFVIST: rollen er forkert", "could not connect to server")) {
    status <- NULL
    ud <- capture.output(status <- luk_frist_cli(lf_noegle, function() stop(fejl), terminal = TRUE))
    expect_identical(status, 1L)
    expect_match(paste(ud, collapse = "\n"), "Intet er forsøgt, og intet er ændret.", fixed = TRUE, useBytes = TRUE)
  }
})

# Programmet selv med en rørledning som indgang: ingen terminal, så der oprettes ingen forbindelse, og nøglen på indgangen tæller ikke.
lf_program <- function(flag, input = lf_noegle) suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
  c(shQuote(file.path(lf_mappe, "apply_reimport.R")), flag), stdout = TRUE, stderr = TRUE, input = input, env = "PGHOST=/findes-ikke"))

test_that("apply_reimport.R --luk-frist uden terminal slutter med fejl", {
  r <- lf_program(c("--luk-frist", lf_noegle, "--lokal-kopi"))
  expect_identical(attr(r, "status"), 1L)
  expect_match(paste(r, collapse = "\n"), "i en terminal", fixed = TRUE, useBytes = TRUE)
})

test_that("--luk-frist kræver præcis ét målflag, og intet flag springer spørgsmålet over", {
  noeglen <- c("--luk-frist", lf_noegle)
  lokal <- c(noeglen, "--lokal-kopi")
  maal <- c("--forventet-maal", shQuote('{"base":"b","base_oid":"1","system_identifier":"2"}'))
  for (flag in list(noeglen, c(lokal, maal), c(lokal, "--ja"), c(lokal, "--apply"), c(lokal, "ja"), c(lokal, "--lokal-kopi"), c("--luk-frist", "--lokal-kopi"),
      c(paste0("--luk-frist=", lf_noegle), "--lokal-kopi"), c(lokal, "--tillaeg"), c("--tillaeg", lokal), c(noeglen, "--forventet-maal", "/findes-ikke.json"))) {
    r <- lf_program(flag)
    expect_identical(attr(r, "status"), 1L)
    expect_match(paste(r, collapse = "\n"), "REIMPORT_CLI_INVALID: intet er forsøgt.", fixed = TRUE, useBytes = TRUE, info = paste(flag, collapse = " "))
  }
})

# Planens aldrig_automatisk: ingen anden fil i repoet nævner funktionen eller flaget. En ny fil her skal være set af et menneske.
test_that("ingen anden kode kalder funktionen eller programmet med --luk-frist", {
  filer <- system2("git", c("-C", shQuote(lf_rod), "ls-files", "--cached", "--others", "--exclude-standard"), stdout = TRUE)
  expect_gt(length(filer), 100L)
  naevner <- function(fil) {
    sti <- file.path(lf_rod, fil)
    file.exists(sti) && !dir.exists(sti) && any(grepl("red_luk_import_vindue_nu|luk-frist|luk_frist", readLines(sti, warn = FALSE, skipNul = TRUE), useBytes = TRUE))
  }
  fundet <- filer[vapply(filer, naevner, TRUE)]
  tilladt <- c("schema.sql", "db-migrations.sql", "db-rls.sql", "db-verify.sql", ".claude/skills/daa-extract/scripts/luk_frist.R",
    ".claude/skills/daa-extract/scripts/apply_reimport.R", "tests/testthat/test-luk-frist.R", "tests/sql/test-tillaeg-kerne.sql",
    "tests/sql/test-luk-frist-terminal.sh", "tests/sql/import-kontrol/luk_frist_terminal.py",
    "tests/sql/tillaeg-laase-inventar.tsv", "tests/sql/tillaeg-laase-inventar.py", ".github/workflows/ci.yml",
    # Før-kontrollen og tilbagerulningen af blokken: navnet står på listen over blokkens funktioner og i DROP FUNCTION.
    "tools/tillaeg-kerne-ddl/foer-tillaeg-nye-personer.sql", "docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql",
    # Prøven med to lister lukker fristen for den første i sin egen testbase, i en pseudoterminal som et menneske; dens script kører kun mod en lokal server.
    "tests/sql/import-kontrol/tillaeg_to_lister.py",
    # Prøven med to tillæg efter hinanden om det samme nye gods, også i sin egen testbase på en lokal server.
    "tests/sql/import-kontrol/tillaeg-l3-afslut.sql")
  expect_identical(setdiff(fundet[!grepl("^docs/.*\\.md$", fundet)], tilladt), character())
  # I SQL-filerne må navnet kun stå, hvor funktionen defineres, får rettigheder og føres på lister: aldrig i et kald.
  for (fil in c("schema.sql", "db-migrations.sql", "db-rls.sql", "db-verify.sql", "tools/tillaeg-kerne-ddl/foer-tillaeg-nye-personer.sql",
      "docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql")) {
    linjer <- grep("red_luk_import_vindue_nu", readLines(file.path(lf_rod, fil), warn = FALSE), value = TRUE, useBytes = TRUE)
    expect_false(any(grepl("\\b(SELECT|PERFORM|CALL)\\b.*red_luk_import_vindue_nu", linjer, ignore.case = TRUE, useBytes = TRUE)), info = fil)
  }
})
