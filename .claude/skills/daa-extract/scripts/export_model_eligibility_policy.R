# Rene politikdefinitioner for eligibility-ledgeren (7b L1a Task 10). INGEN DB, ingen kommandolinje, ingen
# pakker: filen sources både af export_model_eligibility.R og af testthat, så reglerne kan testes uden en base.
#
# Spejler evidence_runner.py (Python). Det lukkede årsagssæt, recordarterne uden person, dødsgrænsen,
# årstalsmønstrene og OCR-tabellen SKAL være identiske i de to sprog; test_eligibility_politik_v2.py læser
# denne fils litteraler og sammenligner dem med Python, og begge sprog afgør de samme fixture-sager
# (fixtures/eligibility-v2-cases.json). Hold derfor hver definition på sin egen linje i den viste form.
#
# GDPR-vagt: en records tekst må kun nå en model, hvis alle er døde. Alt, der ikke er et eksplicit positivt
# svar, er en udelukkelse (fail-closed).

# Politik -> den udgave (writer_config.rendition_metadata.edition), den gælder for.
POLICY_EDITION <- c(
  "exclusion-2018-20-v1" = "2018-20",
  "exclusion-2018-20-v2" = "2018-20",
  "exclusion-1939-v1" = "1939"
)

# exclusion-2018-20-v2 = v1's fire regler + årstalsreglen. Kanonisk rækkefølge.
EXCLUSION_REASONS_V2 <- c("principal_living", "relative_living", "spouse_undated_marriage", "birth_year_text_filter", "tekstaar_over_doedsgraense")

# Recordarter, der må mangle person (en ny slægt har endnu ingen personer).
RECORD_KINDER_UDEN_PERSON <- c("person_post", "slaegt_tekst")

# Default for profilens dødsgrænse (profildata: rendition_metadata.tekstaar_regel; objektet udeladt = denne).
# En grænse over denne kræver begrundelse og afgjort (en bevidst afgørelse), ellers var en høj grænse en skjult
# slå-fra-knap.
DOEDSGRAENSE_DEFAULT <- 1906L

# En begrundelse/afgørelse, der kun består af disse tegn, er tom. Samme eksplicitte tegnklasse som Python
# (BLANK_TEKST_PATTERN), ikke trimws: blanktegn, NBSP, nul-bredde-tegn, retningsmærker og BOM. (*UTF) tvinger
# UTF-mode, så \x{...} over 255 også virker på ren ASCII-tekst.
BLANK_TEKST_RE <- "(*UTF)^[\\x{9}-\\x{d}\\x{1c}-\\x{20}\\x{85}\\x{a0}\\x{1680}\\x{180e}\\x{2000}-\\x{200f}\\x{2028}-\\x{202f}\\x{205f}-\\x{2064}\\x{3000}\\x{feff}]*$"

# Importens rendition: en record uden person frikendes kun, hvis den er oprettet af den kørsel, der forankrede
# den i denne rendition (import_record). En record, hvis person er slettet (GDPR), har også ingen person, men
# er ikke importens egen og udelukkes.
IMPORT_RENDITION_KEY_V2 <- "daa-2018-20-pdftotext-r2-7b"

import_rendition_key_v2 <- function(key) {
  if (!is.character(key) || length(key) != 1L ||
      !key %in% c(IMPORT_RENDITION_KEY_V2, "daa-2018-20-pdftotext-r2")) {
    stop("EXPORT_IMPORT_RENDITION_INVALID", call. = FALSE)
  }
  key
}

# Årstalsregel (fail-closed, som 1939's): hvert vindue på fire tegn vurderes for sig, så et år indlejret i en
# længere cifferrække eller klistret til et bogstav/ciffer/ikke-ASCII-tegn ikke kan skjule sig (overlappende
# vinduer). Et vindue er et OCR-tolerant tal, hvis første tegn er 1, 2, l eller I og de næste tre er cifre eller
# OCR-forvekslinger (l, I, O, o, S, B). Eksplicitte ASCII-klasser (ikke \d), så R (PCRE) og Python (re) afgør det
# samme. Et tal tæller kun som årstal til og med TEKSTAAR_AAR_MAX.
TEKSTAAR_VINDUE_RE <- r"-(^[12lI][0-9OoSBlI]{3}$)-"
TEKSTAAR_AAR_MAX <- 2199L
TEKSTAAR_OCR_FRA <- "lIOoSB"
TEKSTAAR_OCR_TIL <- "110058"

# Dødsgrænsen er et strengt heltal (R-typen integer; 1906 uden L er en double og afvises, som Python afviser en
# float) mellem 1000 og 2100.
.tekstaar_check_graense <- function(graense) {
  if (!is.integer(graense) || length(graense) != 1L || is.na(graense) || graense < 1000L || graense > 2100L) {
    stop("EXPORT_DOEDSGRAENSE_INVALID", call. = FALSE)
  }
  graense
}

# Profilens tekstaar_regel (rendition_metadata) som reglens tilstand; fejl EXPORT_TEKSTAAR_REGEL_INVALID for enhver
# anden form. (Python: tekstaar_regel_tilstand.) `regel` er den parsede JSON (jsonlite, simplifyVector = FALSE);
# NULL = objektet mangler: aktiv med grænsen 1906 (fail-closed). Præcis tre former:
#   list(doedsgraense = <heltal 1000-1906>)                                         -> aktiv med den grænse
#   list(doedsgraense = <heltal 1000-2100>, begrundelse = <udfyldt>, afgjort = <udfyldt>) -> aktiv; en grænse over
#                                                                                      1906 kræver denne form
#   list(aktiv = FALSE, begrundelse = <udfyldt>, afgjort = <udfyldt>)                -> slået fra, bevidst
# Tilstanden er list(aktiv = TRUE, doedsgraense = n) eller list(aktiv = FALSE).
tekstaar_regel_tilstand <- function(regel = NULL) {
  ugyldig <- function() stop("EXPORT_TEKSTAAR_REGEL_INVALID", call. = FALSE)
  if (is.null(regel)) return(list(aktiv = TRUE, doedsgraense = DOEDSGRAENSE_DEFAULT))
  if (!is.list(regel) || is.null(names(regel)) || anyDuplicated(names(regel))) ugyldig()
  navne <- sort(names(regel), method = "radix")
  tekst <- function(x) is.character(x) && length(x) == 1L && !is.na(x) && validUTF8(x) &&
    !grepl(BLANK_TEKST_RE, x, perl = TRUE)
  graense_af <- function() {
    g <- tryCatch(.tekstaar_check_graense(regel[["doedsgraense"]]), error = function(e) NULL)
    if (is.null(g)) ugyldig()
    g
  }
  if (identical(navne, "doedsgraense")) {
    graense <- graense_af()
    if (graense > DOEDSGRAENSE_DEFAULT) ugyldig()
    return(list(aktiv = TRUE, doedsgraense = graense))
  }
  if (identical(navne, c("afgjort", "begrundelse", "doedsgraense")) &&
      tekst(regel[["begrundelse"]]) && tekst(regel[["afgjort"]])) {
    return(list(aktiv = TRUE, doedsgraense = graense_af()))
  }
  if (identical(navne, c("afgjort", "aktiv", "begrundelse")) && .eksplicit(regel[["aktiv"]], FALSE) &&
      tekst(regel[["begrundelse"]]) && tekst(regel[["afgjort"]])) {
    return(list(aktiv = FALSE))
  }
  ugyldig()
}

# Gælder årstalsreglen for en record, og med hvilken grænse? (Python: tekstaar_gaelder.) `regel` er en tilstand fra
# tekstaar_regel_tilstand. En profil kan kun slå reglen fra for importens egne records (import_record præcis TRUE);
# for alle andre gælder den med standardgrænsen, uanset profilen. Returnerer list(gaelder, graense).
tekstaar_gaelder <- function(regel, import_record) {
  if (isTRUE(regel$aktiv)) return(list(gaelder = TRUE, graense = regel$doedsgraense))
  if (.eksplicit(import_record, TRUE)) return(list(gaelder = FALSE, graense = DOEDSGRAENSE_DEFAULT))
  list(gaelder = TRUE, graense = DOEDSGRAENSE_DEFAULT)
}

# Rummer teksten et årstal over dødsgrænsen? (Python: tekstaar_over_graense)
tekstaar_over_graense <- function(text, graense = DOEDSGRAENSE_DEFAULT) {
  graense <- .tekstaar_check_graense(graense)
  if (!is.character(text) || length(text) != 1L || is.na(text)) stop("EXPORT_TEKST_INVALID", call. = FALSE)
  if (!validUTF8(text)) return(TRUE)   # fail-closed: tekst, der ikke kan læses, kan ikke frikendes
  text <- enc2utf8(text)
  n <- nchar(text, type = "chars")
  if (n < 4L) return(FALSE)
  vinduer <- substring(text, seq_len(n - 3L), seq_len(n - 3L) + 3L)
  vinduer <- vinduer[grepl(TEKSTAAR_VINDUE_RE, vinduer, perl = TRUE)]
  if (length(vinduer) == 0L) return(FALSE)
  aar <- as.integer(chartr(TEKSTAAR_OCR_FRA, TEKSTAAR_OCR_TIL, vinduer))
  any(aar > graense & aar <= TEKSTAAR_AAR_MAX)
}

# Skalar-hjælpere: NA/NULL/ikke-logisk er hverken eksplicit TRUE eller eksplicit FALSE.
.eksplicit <- function(x, vaerdi) is.logical(x) && length(x) == 1L && !is.na(x) && identical(x, vaerdi)

# Udelukkelsesårsagerne for én record under exclusion-2018-20-v2; character(0) = eligible. (Python:
# eligibility_reasons_v2.) `facts`: list(person_status = "linked" | "none", record_kind, text, import_record, og
# for linked de fire v1-regler).
eligibility_reasons_v2 <- function(facts, graense = DOEDSGRAENSE_DEFAULT, aar_regel_aktiv = TRUE) {
  if (!is.list(facts)) stop("EXPORT_FACTS_INVALID", call. = FALSE)
  graense <- .tekstaar_check_graense(graense)
  if (!(identical(aar_regel_aktiv, TRUE) || identical(aar_regel_aktiv, FALSE))) {
    stop("EXPORT_TEKSTAAR_REGEL_INVALID", call. = FALSE)
  }
  text <- facts[["text"]]
  har_tekst <- is.character(text) && length(text) == 1L && !is.na(text) && nzchar(text)
  status <- facts[["person_status"]]
  status <- if (is.character(status) && length(status) == 1L && !is.na(status)) status else ""
  kind <- facts[["record_kind"]]
  kind <- if (is.character(kind) && length(kind) == 1L && !is.na(kind)) kind else ""
  hit <- character(0)
  if (!har_tekst) hit <- c(hit, "principal_living")
  if (identical(status, "linked")) {
    if (!.eksplicit(facts[["principal_living"]], FALSE)) hit <- c(hit, "principal_living")
  } else if (identical(status, "none")) {
    # Kun importens egne records (import_record præcis TRUE) af en kendt art frikendes uden person.
    if (!kind %in% RECORD_KINDER_UDEN_PERSON || !.eksplicit(facts[["import_record"]], TRUE)) {
      hit <- c(hit, "principal_living")
    }
  } else {
    hit <- c(hit, "principal_living")
  }
  for (regel in c("relative_living", "spouse_undated_marriage", "birth_year_text_filter")) {
    if (.eksplicit(facts[[regel]], TRUE)) hit <- c(hit, regel)
  }
  if (aar_regel_aktiv && har_tekst && tekstaar_over_graense(text, graense)) hit <- c(hit, "tekstaar_over_doedsgraense")
  EXCLUSION_REASONS_V2[EXCLUSION_REASONS_V2 %in% hit]
}
