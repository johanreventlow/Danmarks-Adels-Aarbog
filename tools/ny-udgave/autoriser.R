#!/usr/bin/env Rscript
# 7b's autoriser.R (samme argumenter) med 15 minutters tidsgrænse på forbindelsen, som alle bogens skrivetrin har.  7b's fil må ikke ændres, til dens
# fortrydelsesfrist er udløbet, og en kopi ville kunne glide fra den; derfor læses den her, og netop én linje sættes ind.
args <- commandArgs(trailingOnly = TRUE)
fil <- file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1L]))), "../7b-importstart/autoriser.R")
linjer <- readLines(fil, encoding = "UTF-8")
her <- grep("DBI::dbGetQuery(con, maal_sql", linjer, fixed = TRUE)
if (length(her) != 1L) stop("BOG_AUTORISER_AFVIGER", call. = FALSE)
eval(parse(text = append(linjer, "  DBI::dbExecute(con, \"SET statement_timeout = '15min'\", immediate = TRUE)", her - 1L), encoding = "UTF-8"), globalenv())
