# #883 opgave 11a: danner tillaeg_koder.R, den faste liste over de koder, tillæggets program må vise. En fejltekst kan ligne en kode og være et navn, så
# en kode vises kun, når den står på listen. Kør fra repo-roden, når schema.sql eller programmet får en ny kode (R-prøven »koderne« siger til):
#   Rscript .claude/skills/daa-extract/scripts/byg_tillaeg_koder.R
tillaeg_dan_koder <- function(rod) {
  mappe <- file.path(rod, ".claude/skills/daa-extract/scripts")
  find <- function(fil, moenster) {
    tekst <- readLines(fil, encoding = "UTF-8", warn = FALSE)
    substring(unlist(regmatches(tekst, gregexpr(moenster, tekst, perl = TRUE))), 2L)
  }
  # En kode er en tekst i anførselstegn, der begynder med store bogstaver og mindst én understreg. Efter den kommer citatets slutning, et kolon eller et mellemrum.
  kode <- "[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+(?=%s|:|\\s)"
  koder <- c(find(file.path(rod, "schema.sql"), paste0("'", sprintf(kode, "'"))),
    unlist(lapply(c("lokal_kopi_vagt.sql", "maal.sql"), function(f) find(file.path(mappe, f), paste0("'", sprintf(kode, "'"))))),
    unlist(lapply(c("apply_reimport_helpers.R", "apply_tillaeg.R"), function(f) find(file.path(mappe, f), paste0("\"", sprintf(kode, "\""))))))
  # Navne på miljøvariabler har samme form.
  sort(unique(koder[!startsWith(koder, "DAA_")]), method = "radix")
}

tillaeg_kodefil <- function(koder) c("# Dannet af byg_tillaeg_koder.R af koderne i schema.sql og i programmet selv. Ret den ikke i hånden.",
                                     "tillaeg_koder <- strsplit(\"", koder, "\", \"\\n\", fixed = TRUE)[[1L]][-1L]")

if (sys.nframe() == 0L) {
  sti <- file.path(getwd(), ".claude/skills/daa-extract/scripts/tillaeg_koder.R")
  koder <- tillaeg_dan_koder(getwd())
  writeLines(tillaeg_kodefil(koder), sti)
  cat(length(koder), "koder i", sti, "\n")
}
