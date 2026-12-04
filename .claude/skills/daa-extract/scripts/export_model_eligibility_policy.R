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

# Default for profilens dødsgrænse.
DOEDSGRAENSE_DEFAULT <- 1906L

# Årstalsregel: eksplicitte ASCII-klasser og lookarounds (ikke \b eller \d), så R (PCRE) og Python (re) afgør
# det samme også ved nabotegn som æ/ø/å. Hvert fund vurderes numerisk for sig.
TEKSTAAR_STRICT_RE <- r"-((?<![0-9])[0-9]{4}(?![0-9]))-"
TEKSTAAR_TOLERANT_RE <- r"-((?<![0-9A-Za-z])[1lI][0-9OoSBlI]{3}(?![0-9A-Za-z]))-"
TEKSTAAR_AAR_MAX <- 2199L
TEKSTAAR_OCR_FRA <- "lIOoSB"
TEKSTAAR_OCR_TIL <- "110058"

.tekstaar_check_graense <- function(graense) {
  if (!is.numeric(graense) || length(graense) != 1L || is.na(graense) || graense != trunc(graense) ||
      graense < 1000 || graense > 2100) {
    stop("EXPORT_DOEDSGRAENSE_INVALID", call. = FALSE)
  }
  as.integer(graense)
}

# Rummer teksten et årstal over dødsgrænsen? (Python: tekstaar_over_graense)
tekstaar_over_graense <- function(text, graense = DOEDSGRAENSE_DEFAULT) {
  graense <- .tekstaar_check_graense(graense)
  if (!is.character(text) || length(text) != 1L || is.na(text)) stop("EXPORT_TEKST_INVALID", call. = FALSE)
  text <- enc2utf8(text)
  fund <- regmatches(text, gregexpr(TEKSTAAR_STRICT_RE, text, perl = TRUE))[[1L]]
  aar <- as.integer(fund)
  if (any(aar > graense & aar <= TEKSTAAR_AAR_MAX)) return(TRUE)
  fund <- regmatches(text, gregexpr(TEKSTAAR_TOLERANT_RE, text, perl = TRUE))[[1L]]
  aar <- as.integer(chartr(TEKSTAAR_OCR_FRA, TEKSTAAR_OCR_TIL, fund))
  any(aar > graense & aar <= TEKSTAAR_AAR_MAX)
}

# Skalar-hjælpere: NA/NULL/ikke-logisk er hverken eksplicit TRUE eller eksplicit FALSE.
.eksplicit <- function(x, vaerdi) is.logical(x) && length(x) == 1L && !is.na(x) && identical(x, vaerdi)

# Udelukkelsesårsagerne for én record under exclusion-2018-20-v2; character(0) = eligible. (Python:
# eligibility_reasons_v2.) `facts`: list(person_status = "linked" | "none", record_kind, text, og for
# linked de fire v1-regler).
eligibility_reasons_v2 <- function(facts, graense = DOEDSGRAENSE_DEFAULT) {
  if (!is.list(facts)) stop("EXPORT_FACTS_INVALID", call. = FALSE)
  graense <- .tekstaar_check_graense(graense)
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
    if (!kind %in% RECORD_KINDER_UDEN_PERSON) hit <- c(hit, "principal_living")
  } else {
    hit <- c(hit, "principal_living")
  }
  for (regel in c("relative_living", "spouse_undated_marriage", "birth_year_text_filter")) {
    if (.eksplicit(facts[[regel]], TRUE)) hit <- c(hit, regel)
  }
  if (har_tekst && tekstaar_over_graense(text, graense)) hit <- c(hit, "tekstaar_over_doedsgraense")
  EXCLUSION_REASONS_V2[EXCLUSION_REASONS_V2 %in% hit]
}
