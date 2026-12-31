# #883 opgave 11a: serverens fejl, som RPostgres 1.5.0 og nyere danner dem. Den ældre form er én tekst med »ERROR:« og »DETAIL:«; den nye er en betingelse med
# felter, og beskeden har hverken »ERROR:« eller »DETAIL:«. Programmet skal svare ens på dem. Filen bruges to steder:
#   * tests/testthat/test-apply-tillaeg.R kører sine fejl i begge former med rp150_fejl().
#   * TILLAEG_FEJLFORM=1.5.0 bash tests/sql/test-tillaeg-program.sh … kører hele programmet med en ældre RPostgres, hvis fejl laves om på vejen ud af DBI.
# rp150_signal følger signal_pq_error() i RPostgres 1.5.0 (R/signal_pq_error.R, MIT) uden udsnittet af sætningen under en position. En rigtig 1.5.0 er ikke
# prøvet her; den henter GitHub.
rp150_felter <- c(sqlstate = "SQLSTATE", detail = "Detail", hint = "Hint", position = "Position", internal_query = "Internal query", internal_position = "Internal position",
                  context = "Context", schema = "Schema", table = "Table", column = "Column", datatype = "Data type", constraint = "Constraint")

rp150_signal <- function(step, message, fields = list(), warnings = NULL) {
  body <- NULL
  if (!is.null(fields$sqlstate)) {
    message <- paste0(step, " : ", fields$primary)
    vaerdier <- fields[names(rp150_felter)]
    sat <- !vapply(vaerdier, is.null, TRUE)
    body <- paste0(rp150_felter[sat], ": ", gsub("\n", "\n  ", unlist(vaerdier[sat]), fixed = TRUE))
  }
  if (length(warnings)) body <- c(body, paste0("Warning: ", gsub("\n", "\n  ", warnings, fixed = TRUE)))
  if (!is.null(body)) names(body) <- rep("i", length(body))
  do.call(rlang::abort, c(list(message, class = c(if (!is.null(fields$sqlstate)) paste0("RPostgres_error_", fields$sqlstate), "RPostgres_error"), call = NULL, body = body),
    stats::setNames(lapply(names(rp150_felter), function(f) fields[[f]]), names(rp150_felter)), list(warnings = warnings)))
}

# SQLSTATE står ikke i den ældre tekst. Her er de fejl, prøverne fremkalder; en kode fra kernens RAISE er P0001.
rp150_tilstande <- c("TILLAEG_LAAS_OPTAGET" = "55P03", "due to transaction timeout" = "25P04", "due to lock timeout" = "55P03", "due to administrator command" = "57P01",
  "division by zero" = "22012", "duplicate key value" = "23505", "violates check constraint" = "23514", "deadlock detected" = "40P01", "in a read-only transaction" = "25006")

# Den ældre tekst i den nye form. `felter` tilføjer eller retter felter, som teksten ikke har.
rp150_fejl <- function(tekst, felter = list(), warnings = NULL) {
  if (!grepl("^(Failed to|Lost connection|COPY returned|Connection error|(ERROR|FATAL|PANIC):)", tekst)) stop(tekst, call. = FALSE)
  if (!grepl(" : ", tekst, fixed = TRUE)) tekst <- paste("Failed to fetch row :", tekst)
  step <- sub(" : .*$", "", tekst)
  rest <- sub("^.*? : ", "", tekst, perl = TRUE)
  if (!grepl("^(ERROR|FATAL|PANIC):", rest)) rp150_signal(step, tekst, warnings = warnings)
  linjer <- strsplit(rest, "\n", fixed = TRUE)[[1L]]
  linjer <- linjer[!grepl("^(\\s*|server closed the connection.*|\tThis probably means.*|\tbefore or while.*)$", linjer)]
  navne <- c(DETAIL = "detail", HINT = "hint", QUERY = "internal_query", CONTEXT = "context")
  led <- "primary"; f <- list()
  for (l in linjer) {
    m <- regmatches(l, regexec("^(ERROR|FATAL|PANIC|DETAIL|HINT|QUERY|CONTEXT):\\s+(.*)$", l))[[1L]]
    if (length(m) && (m[[2L]] %in% names(navne) || is.null(f$primary))) { led <- if (m[[2L]] %in% names(navne)) navne[[m[[2L]]]] else "primary"; f[[led]] <- m[[3L]] }
    else f[[led]] <- paste(c(f[[led]], l), collapse = "\n")
  }
  kendt <- names(rp150_tilstande)[vapply(names(rp150_tilstande), grepl, TRUE, x = f$primary, fixed = TRUE)]
  f$sqlstate <- if (length(kendt)) rp150_tilstande[[kendt[[1L]]]] else if (grepl("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+", f$primary)) "P0001" else "XX000"
  f[names(felter)] <- felter
  rp150_signal(step, NULL, f, warnings)
}

# Læst som R-profil af det rigtige program: DBI's kald giver serverens fejl i den nye form. dbConnect() giver også i 1.5.0 almindelige fejl.
if (identical(Sys.getenv("TILLAEG_FEJLFORM"), "1.5.0") && !nzchar(Sys.getenv("TESTTHAT")) && utils::packageVersion("RPostgres") < "1.5.0") local({
  loadNamespace("RPostgres")   # først, så dens metoder står på de rigtige generiske funktioner
  ns <- asNamespace("DBI")
  for (navn in c("dbGetQuery", "dbExecute", "dbBegin", "dbCommit", "dbRollback", "dbQuoteLiteral")) local({
    kald <- get(navn, ns)
    unlockBinding(navn, ns)
    assign(navn, function(...) tryCatch(kald(...), error = function(e) if (inherits(e, "RPostgres_error")) stop(e) else rp150_fejl(sub("\\s+$", "", conditionMessage(e)))), ns)
    lockBinding(navn, ns)
  })
})
