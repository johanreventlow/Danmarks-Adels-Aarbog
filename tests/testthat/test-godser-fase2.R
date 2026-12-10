# Godsernes oprydning, fase 2 (#471): R/godser-fase2.R kører den godkendte plan_fase2.json gennem
# red_nulstil_erhvervelsesmaade og red_ret_ejerforhold. Her uden DB: planens form, godkendelsen (sha), kilde_hash,
# hash-udtrykkets ene kilde, rollens forudsætning, kaldrækkefølgen og kontrollens regler.

root <- normalizePath(file.path(getwd(), "..", ".."))
options(godser.rod = root)
source(file.path(root, "R", "godser-fase2.R"))

KH <- list(estate = "e1", relation = "r1", fase2 = "f1")

mini_plan <- function() {
  list(
    version = 1L, kilde_db = "x", kilde_hash = KH,
    grundlag = list(plan_forslag_sha256 = strrep("a", 64), svar_sha256 = strrep("b", 64)),
    nulstil_erhverv = list(11L, 12L, 13L),
    ret = list(list(relation = 11L, rolle = "medejer", periode = "1802–1836"),
               list(relation = 12L, rolle = "forpagter", periode = NULL),
               list(relation = 14L, rolle = "ejer", periode = "1712–38"))
  )
}
skriv_plan <- function(p) {
  f <- tempfile(fileext = ".json")
  writeLines(jsonlite::toJSON(p, auto_unbox = TRUE, null = "null"), f, useBytes = TRUE)
  f
}

test_that("hash-udtrykket har én kilde: R henter det fra fase2.py og holder ingen kopi", {
  kode <- paste(readLines(file.path(root, "R", "godser-fase2.R"), encoding = "UTF-8"), collapse = "\n")
  expect_true(grepl("--print-hash-sql", kode, fixed = TRUE))
  expect_false(grepl("string_agg(id || '|' || valgt", kode, fixed = TRUE))
  skip_if(!nzchar(Sys.which("python3")), "python3 findes ikke")
  s <- hent_hash_sql_fase2()
  expect_true(all(utf8ToInt(s) < 128L))
  expect_true(grepl("coalesce(periode_raw, '<NULL>')", s, fixed = TRUE))
  expect_true(grepl("public.person_gruppe_skjult", s, fixed = TRUE))
})

test_that("hash-udtrykket afvises, hvis Python fejler, er tomt eller ikke er ren ASCII", {
  expect_error(valider_hash_sql("SELECT md5('x')", status = 1L), "HASH_SQL")
  expect_error(valider_hash_sql("", status = 0L), "HASH_SQL")
  expect_error(valider_hash_sql("SELECT md5(coalesce(x, '∅'))", status = 0L), "HASH_SQL.*ASCII")
  expect_error(valider_hash_sql("SELECT 1", status = 0L), "HASH_SQL")
  expect_identical(valider_hash_sql("\nSELECT md5('x')\n", status = 0L), "\nSELECT md5('x')\n")
})

test_that("rollen skal være ejer-klassen: RLS må ikke gælde, og person_gruppe_skjult skal kunne kaldes", {
  ok <- list(rolle = "postgres", fn = TRUE, rls = c(person = FALSE, relation = FALSE, citation = FALSE))
  expect_true(tjek_hash_rolle(ok))
  uden_fn <- ok; uden_fn$fn <- FALSE
  expect_error(tjek_hash_rolle(uden_fn), "HASH_ROLLE.*person_gruppe_skjult")
  rls <- ok; rls$rls[["person"]] <- TRUE
  expect_error(tjek_hash_rolle(rls), "HASH_ROLLE.*person")
})

test_that("en gyldig plan godtages, og sha256 er filens bytes", {
  f <- skriv_plan(mini_plan())
  p <- laes_plan(f)
  expect_silent(valider_plan_form_f2(p))
  expect_identical(attr(p, "sha256"), digest::digest(file = f, algo = "sha256"))
  expect_null(p$ret[[2]]$periode)
})

test_that("forkert sha stopper; tom godkendelse tillader kun en lokal base", {
  expect_error(tjek_plan_godkendt("abc", "abd", lokal = TRUE), "PLAN_SHA_AFVIGER")
  expect_error(tjek_plan_godkendt("abc", "abd", lokal = FALSE), "PLAN_SHA_AFVIGER")
  expect_true(tjek_plan_godkendt("ABC", "abc", lokal = FALSE))
  expect_error(tjek_plan_godkendt("abc", "", lokal = FALSE), "PLAN_IKKE_GODKENDT")
  expect_error(tjek_plan_godkendt("abc", NA_character_, lokal = FALSE), "PLAN_IKKE_GODKENDT")
  expect_true(tjek_plan_godkendt("abc", "", lokal = TRUE))
})

test_that("planens form: ukendt rolle, manglende nulstil_erhverv, dubletter og manglende felter stopper", {
  p <- mini_plan(); p$ret[[1]]$rolle <- "forlenet"
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*forlenet")
  p <- mini_plan(); p$nulstil_erhverv <- NULL
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*nulstil_erhverv")
  p <- mini_plan(); p$nulstil_erhverv <- list()
  expect_silent(valider_plan_form_f2(p)) # en tom liste er gyldig (intet at nulstille)
  p <- mini_plan(); p$ret <- NULL
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*ret")
  p <- mini_plan(); p$ret[[3]]$relation <- 11L
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*11.*flere gange")
  p <- mini_plan(); p$nulstil_erhverv <- list(11L, 11L)
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*nulstil_erhverv")
  p <- mini_plan(); p$ret[[1]] <- p$ret[[1]][c("relation", "rolle")]
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*periode")
  p <- mini_plan(); p$ret[[1]]$periode <- "  "
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*periode")
  p <- mini_plan(); p$ret[[1]]$periode <- "omkring dengang"
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*årstal")
  p <- mini_plan(); p$kilde_hash$fase2 <- NULL
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*kilde_hash")
  p <- mini_plan(); p$version <- 2L
  expect_error(valider_plan_form_f2(p), "PLAN_FORM.*version")
  p <- mini_plan(); p$ret[[1]]$relation <- "ny:1"
  expect_error(valider_plan_form_f2(p), "PLAN_FORM")
})

test_that("kilde_hash: alle tre nøgler skal passe, ellers stoppes uden at skrive", {
  expect_true(tjek_kilde_hash(mini_plan(), KH))
  expect_error(tjek_kilde_hash(mini_plan(), modifyList(KH, list(fase2 = "x"))), "KILDE_HASH_AFVIGER.*fase2")
  expect_error(tjek_kilde_hash(mini_plan(), modifyList(KH, list(relation = "x"))), "KILDE_HASH_AFVIGER.*relation")
  expect_error(tjek_kilde_hash(mini_plan(), modifyList(KH, list(estate = NA_character_))), "KILDE_HASH_AFVIGER.*estate")
})

# Fake ops, der optager kaldene og nulstillingen af ændringssættet i rækkefølge.
optag <- function() {
  e <- new.env(); e$kald <- list(); e$n <- 0L; e$trin <- character()
  e$ops <- list(
    rpc = function(navn, args) {
      e$kald[[length(e$kald) + 1L]] <- list(navn = navn, args = args)
      e$trin <- c(e$trin, navn)
      if (navn == "red_nulstil_erhvervelsesmaade") as.character(length(strsplit(gsub("[{}]", "", args$p_relation_ids), ",")[[1]]))
      else "9000"
    },
    nyt_saet = function() { e$n <- e$n + 1L; e$trin <- c(e$trin, "nyt_saet"); as.character(e$n) }
  )
  e
}

test_that("nulstillingen kommer før rettelserne, i bidder à højst 2000, hvert kald sit eget sæt", {
  p <- mini_plan()
  p$nulstil_erhverv <- as.list(seq_len(4500))
  e <- optag()
  log <- udfoer_plan_f2(p, e$ops)
  navne <- vapply(e$kald, `[[`, "", "navn")
  expect_identical(navne, c(rep("red_nulstil_erhvervelsesmaade", 3), rep("red_ret_ejerforhold", 3)))
  bidder <- vapply(e$kald[1:3], function(k) length(strsplit(gsub("[{}]", "", k$args$p_relation_ids), ",")[[1]]), 1L)
  expect_identical(bidder, c(2000L, 2000L, 500L))
  expect_identical(e$kald[[1]]$args$p_relation_ids, paste0("{", paste(1:2000, collapse = ","), "}"))
  # app.change_set_id nulstilles efter HVERT kald
  expect_identical(e$trin, as.vector(rbind(navne, "nyt_saet")))
  expect_identical(log$op, c(rep("nulstil", 3), rep("ret", 3)))
  expect_identical(log$change_set, as.character(1:6))
  expect_identical(e$kald[[4]]$args, list(p_relation_id = "11", p_rolle = "medejer", p_periode_raw = "1802–1836"))
  expect_true(is.na(e$kald[[5]]$args$p_periode_raw)) # null-periode sendes som SQL NULL
  expect_identical(log$noegle[1:3], c("1-2000", "2001-4000", "4001-4500"))
})

test_that("ingen nulstilling, når listen er tom", {
  p <- mini_plan(); p$nulstil_erhverv <- list()
  e <- optag()
  udfoer_plan_f2(p, e$ops)
  expect_false("red_nulstil_erhvervelsesmaade" %in% vapply(e$kald, `[[`, "", "navn"))
})

test_that("RPC-SQL har eksplicitte typer og NULL for NA", {
  q <- byg_rpc_sql_f2("red_ret_ejerforhold", list(p_relation_id = "10", p_rolle = "ejer", p_periode_raw = NA_character_))
  expect_identical(q$sql, "SELECT public.red_ret_ejerforhold(p_relation_id => $1::bigint, p_rolle => $2::text, p_periode_raw => $3::text)::text AS v")
  expect_identical(q$params, list("10", "ejer", NA_character_))
  q <- byg_rpc_sql_f2("red_nulstil_erhvervelsesmaade", list(p_relation_ids = "{1,2}"))
  expect_identical(q$sql, "SELECT public.red_nulstil_erhvervelsesmaade(p_relation_ids => $1::bigint[])::text AS v")
  expect_error(byg_rpc_sql_f2("red_saet_estate", list()), "RPC_FORM")
  expect_error(byg_rpc_sql_f2("red_ret_ejerforhold", list(p_relation_id = "1")), "RPC_FORM")
})

test_that("flagene: præcis én tilstand; --db er lokal og skriver; prod-tilstandene kan ikke kombineres med --db", {
  expect_error(parse_args_f2(character()), "FLAG.*--db.*--proev-binding.*--jeg-mener-det")
  expect_error(parse_args_f2(c("--proev-binding", "--jeg-mener-det")), "FLAG")
  expect_error(parse_args_f2(c("--db", "g471f2_x", "--jeg-mener-det")), "FLAG")
  expect_error(parse_args_f2(c("--jeg-mener-det", "--plan-sha", "abc")), "FLAG.*--plan-sha")
  expect_error(parse_args_f2("--ukendt"), "ukendt flag")
  expect_error(parse_args_f2(c("--db")), "kræver en værdi")
  o <- parse_args_f2(c("--db", "g471f2_x", "--plan", "p.json", "--plan-sha", "abc", "--log", "l.json"))
  expect_identical(o[c("db", "plan", "plan_sha", "log", "tilstand")],
                   list(db = "g471f2_x", plan = "p.json", plan_sha = "abc", log = "l.json", tilstand = "lokal"))
  expect_identical(parse_args_f2(c("--db", "g471f2_x", "--proev-binding"))$tilstand, "lokal_proeve")
  expect_identical(parse_args_f2("--proev-binding")$tilstand, "proeve")
  expect_identical(parse_args_f2("--jeg-mener-det")$tilstand, "skriv")
  expect_identical(parse_args_f2("--jeg-mener-det")$plan, file.path("tools", "godser-471", "plan_fase2.json"))
})

test_that("kun lokale baser, der hedder g471f2_…, må bruges med --db", {
  expect_true(tjek_lokal_navn("g471f2_t10_a"))
  expect_error(tjek_lokal_navn("g471_fortryd"), "DB_MILJOE")
  expect_error(tjek_lokal_navn("postgres"), "DB_MILJOE")
  expect_error(tjek_lokal_navn("xg471f2_a"), "DB_MILJOE")
})

test_that("transaktionens slut: lokal og --jeg-mener-det committer, prøverne ruller tilbage", {
  expect_identical(transaktionens_slut_f2("lokal"), "COMMIT")
  expect_identical(transaktionens_slut_f2("skriv"), "COMMIT")
  expect_identical(transaktionens_slut_f2("lokal_proeve"), "ROLLBACK")
  expect_identical(transaktionens_slut_f2("proeve"), "ROLLBACK")
})

test_that("loggen: prod skriver til ~/.private/godser-471/, lokalt kun med --log", {
  expect_null(log_sti_f2(list(log = NULL, tilstand = "lokal")))
  expect_identical(log_sti_f2(list(log = "x.json", tilstand = "lokal")), "x.json")
  s <- log_sti_f2(list(log = NULL, tilstand = "skriv"), stempel = "20261130")
  expect_identical(s, file.path(path.expand("~/.private/godser-471"), "fase2-skriv-20261130.json"))
})

test_that("periodeTekst og periodeNoegle er som i packages/core (ejerraekke.ts)", {
  expect_identical(periode_tekst("(1744-†, lagt under Frisenvold)"), "1744-†, lagt under Frisenvold")
  expect_identical(periode_tekst(" 1712–38 "), "1712–38")
  expect_identical(periode_noegle("1712–38"), periode_noegle("1712-1738"))
  expect_false(identical(periode_noegle("1712–38"), periode_noegle("1713-1738")))
  expect_identical(periode_noegle("1783‑†"), periode_noegle("1783-†"))
  expect_identical(periode_noegle("1600− 1610"), "1600- 1610") # minus + hårdt mellemrum, som JS' \s
  expect_identical(periode_noegle("1783  -  †"), "1783 - †")
  expect_identical(periode_noegle("17123-38"), "17123-38") # kun et 4-cifret startår
})

test_that("linjenøglen: periodeNoegle(periodeTekst(periode ?? '')), også med hårdt mellemrum og ydre parentes", {
  nbsp <- intToUtf8(0x00A0)
  expect_identical(ejerlinje_noegle(NA_character_), "")
  expect_identical(ejerlinje_noegle(paste0(nbsp, "1712", intToUtf8(0x2013), "38", nbsp)), "1712-1738")
  expect_identical(ejerlinje_noegle("(1712-1738)"), "1712-1738")
  expect_identical(ejerlinje_noegle(paste0("(", nbsp, "1755", intToUtf8(0x2013), " )")), "1755-")
  expect_identical(ejerlinje_noegle(paste0(nbsp, " ", nbsp)), "")
})

lin <- function(canon, estate, relation, periode) {
  data.frame(canon = canon, estate = estate, relation = relation, periode = periode, stringsAsFactors = FALSE)
}

test_that("dobbeltlinjer: par (ejer, gods) med 2+ synlige linjer efter byggEjerraekke's regel", {
  d <- lin(canon = c("1", "1", "1", "2", "2", "3", "3", "4", "4", "5", "5"),
           estate = c("9", "9", "9", "9", "9", "9", "8", "9", "9", "9", "9"),
           relation = as.character(c(11, 12, 13, 21, 22, 31, 32, 41, 42, 51, 52)),
           periode = c("1712–38", "1712-1738", "(1712-1738)", "1755–", "1760-1780", "1600", "1600",
                       NA, "1650-60", NA, "Bredenberg S."))
  p <- dobbeltlinje_par(d)
  # 1: én linje (ens nøgler) · 2: »1755–« og »1760-1780« er to linjer (forskelligt startår, intet fælles anker;
  # appens skjulteSammePeriode, valg B) · 3: hvert sit gods · 4: den tomme linje skjules
  # ved siden af en dateret · 5: tom linje + udateret tekst er to linjer
  expect_identical(p$par, c("2|9", "5|9"))
  expect_identical(p$relationer, c("21,22", "51,52"))
  expect_identical(p$linjer, c(2L, 2L))
  expect_identical(nrow(dobbeltlinje_par(d[0, ])), 0L)
})

test_that("dobbeltlinjer: samme ejerperiode er én synlig linje (appens skjulteSammePeriode, valg B)", {
  p <- dobbeltlinje_par(lin(c("1", "1", "2", "2"), c("9", "9", "9", "9"), c("1", "2", "3", "4"),
                            c("1712", "1712-1744", "1708", "1708-†")))
  expect_identical(nrow(p), 0L)
  # uenige slutår (Wittenberg) er to linjer; tre linjer: den åbne skjules, de to uenige står — som appen
  w <- dobbeltlinje_par(lin(c("1", "1"), c("5", "5"), c("20", "2503"), c("1712-1744", "1712–38")))
  expect_identical(w$linjer, 2L)
  for (ord in list(c("1708", "1708-1750", "1708-1720"), c("1708-1720", "1708", "1708-1750"),
                   c("1708-1750", "1708-1720", "1708"))) {
    t3 <- dobbeltlinje_par(lin(c("1", "1", "1"), c("9", "9", "9"), c("1", "2", "3"), ord))
    expect_identical(t3$linjer, 2L)
  }
  # en skjult linje skjuler ikke andre: uenige startår vises begge i alle rækkefølger (som appen)
  for (ord in list(c("1620-1643 eneejer", "–1643 solgt", "1628-1643"), c("–1643 solgt", "1628-1643", "1620-1643 eneejer"),
                   c("1628-1643", "1620-1643", "–1643 abcd"), c("–1643 abcd", "1620-1643", "1628-1643"))) {
    t4 <- dobbeltlinje_par(lin(c("1", "1", "1"), c("9", "9", "9"), c("1", "2", "3"), ord))
    expect_identical(t4$linjer, 2L)
  }
  # rent slutår + enkelt årstal deler intet anker; parentes og usikre cifre som appen
  expect_identical(dobbeltlinje_par(lin(c("1", "1"), c("9", "9"), c("1", "2"), c("–1643", "1643")))$linjer, 2L)
  expect_identical(nrow(dobbeltlinje_par(lin(c("1", "1"), c("9", "9"), c("1", "2"), c("(–1643)", "1628-1643")))), 0L)
  expect_identical(nrow(dobbeltlinje_par(lin(c("1", "1"), c("9", "9"), c("1", "2"), c("171(2?)", "1712-1740")))), 0L)
  q <- dobbeltlinje_par(lin(c("1", "1", "2", "2"), c("9", "9", "9", "9"), c("1", "2", "3", "4"),
                            c("1628-1643", "–1643", "1628-†", "–1668")))
  expect_identical(q$par, "2|9")
})

test_that("dobbeltlinjer: nye = efter ∖ før, forsvundne = før ∖ efter; kun gods- og relations-id'er", {
  foer <- dobbeltlinje_par(lin(c("1", "1", "2", "2"), c("9", "9", "8", "8"), c("1", "2", "3", "4"),
                               c("1700", "1710-", "1600", "1601")))
  efter <- dobbeltlinje_par(lin(c("1", "1", "2", "2", "3", "3"), c("9", "9", "8", "8", "7", "7"),
                                c("1", "2", "3", "4", "5", "6"), c("1700", "1700", "1600", "1601", "1755–", "1760-1780")))
  f <- dobbeltlinje_forskel(foer, efter)
  expect_identical(c(f$foer, f$efter, f$nye_antal, f$forsvundne_antal), c(2L, 2L, 1L, 1L))
  expect_identical(f$nye, list(list(estate = "7", relationer = "5,6")))
  expect_identical(f$forsvundne, list(list(estate = "9", relationer = "1,2")))
  expect_message(skriv_dobbeltlinjer(f), "stopper ikke.*2 → 2.*nye 1: gods 7 \\(relationer 5,6\\).*forsvundne 1: gods 9")
})

test_that("ændringssættene: loggens præcise id'er, fortryd baglæns, og advarsel om huller", {
  log <- data.frame(op = c("nulstil", "nulstil", "ret", "ret", "ret"), noegle = c("1-2000", "2001-2110", "7", "8", "9"),
                    resultat = c("2000", "110", "900", "901", "902"), change_set = c("10", "11", "12", "14", "15"),
                    stringsAsFactors = FALSE)
  s <- saet_fra_log(log)
  expect_identical(s$nulstil, c("10", "11"))
  expect_identical(s$ret, c("12", "14", "15"))
  expect_identical(s$fortryd, c("15", "14", "12", "11", "10"))
  expect_identical(s$array, "{10,11,12,14,15}")
  expect_true(saet_sammenhaengende(s$nulstil))
  expect_false(saet_sammenhaengende(s$ret)) # 13 er et fremmed sæt eller et hul
  expect_true(saet_sammenhaengende(character()))
  log$change_set[2] <- NA # en bid uden noget at nulstille
  expect_identical(saet_fra_log(log)$nulstil, "10")
})

test_that("loggen forberedes før forbindelsen: mode 600, skrivbar mappe, ingen overskrivning", {
  mappe <- file.path(tempfile("godser-log-"), "under")
  sti <- file.path(mappe, "fase2.json")
  forbered_log_f2(sti)
  expect_true(file.exists(sti))
  expect_identical(file.size(sti), 0)
  expect_identical(format(file.mode(sti)), "600")
  skriv_log_f2(sti, list(a = 1L))
  expect_identical(format(file.mode(sti)), "600")
  expect_identical(jsonlite::read_json(sti)$a, 1L)
  expect_error(forbered_log_f2(sti), "LOG.*findes allerede")
  laast <- tempfile("godser-laast-")
  dir.create(laast, mode = "0500")
  on.exit(Sys.chmod(laast, "0700"), add = TRUE)
  expect_error(forbered_log_f2(file.path(laast, "x.json")), "LOG.*ikke skrivbar")
  expect_error(skriv_log_f2(file.path(mappe, "uforberedt.json"), list()), "LOG.*ikke forberedt")
})

# Fakes til kontrollens vurdering (ingen DB): før-måling, efter-måling og kaldlog, der passer med mini_plan.
kontrol_fakes <- function() {
  p <- mini_plan()
  gods <- data.frame(id = c("11", "12", "13", "14"), rolle = "ejer", periode = c("1802", NA, "1600-1610", NA),
                     erhverv = c(TRUE, TRUE, TRUE, FALSE), stringsAsFactors = FALSE)
  maal <- function(gods, afv = 0L, hb = 0L, erh = 3L, cs = 100L, a = 500L, c = 500L, dobbelt = dobbeltlinje_par(lin(character(), character(), character(), character()))) {
    list(gods = gods, afviger_paastand = afv, haendelse_ikke_besiddelse = hb, erhverv_ikke_null = erh,
         dobbelt = dobbelt, change_sets = cs, assertion = a, citation = c)
  }
  foer <- foer_fra_maaling(maal(gods), p)
  ny <- gods
  ny$rolle <- c("medejer", "forpagter", "ejer", "ejer"); ny$periode <- c("1802–1836", NA, "1600-1610", "1712–38")
  ny$erhverv <- FALSE
  efter <- maal(ny, erh = 0L, cs = 104L, a = 503L, c = 503L)
  log <- data.frame(op = c("nulstil", "ret", "ret", "ret"), noegle = c("11-13", "11", "12", "14"),
                    resultat = c("3", "900", "901", "902"), change_set = c("101", "102", "103", "104"),
                    stringsAsFactors = FALSE)
  list(plan = p, foer = foer, efter = efter, log = log, maal = maal)
}

test_that("kontrollen: grøn på en korrekt kørsel; dobbeltlinjer udskrives og stopper ikke", {
  k <- kontrol_fakes()
  r <- suppressMessages(vurder_kontrol_f2(k$plan, k$foer, k$efter, k$log))
  expect_identical(r$pr_rolle_efter, c(ejer = 2L, forpagter = 1L, medejer = 1L))
  expect_identical(c(r$uden_aar_foer, r$uden_aar_efter, r$nulstillet), c(2L, 1L, 3L))
  # nye dobbeltlinjer stopper ikke, men står i resultatet og udskrives før vurderingen
  k$efter$dobbelt <- dobbeltlinje_par(lin(c("1", "1"), c("9", "9"), c("14", "15"), c("1755–", "1760-1780")))
  expect_message(r <- vurder_kontrol_f2(k$plan, k$foer, k$efter, k$log), "nye 1: gods 9 \\(relationer 14,15\\)")
  expect_identical(r$dobbeltlinjer$nye_antal, 1L)
})

test_that("kontrollen stopper ved brud", {
  k <- kontrol_fakes()
  v <- function(f) suppressMessages(vurder_kontrol_f2(k$plan, k$foer, f(k$efter), k$log))
  expect_error(v(function(e) { e$afviger_paastand <- 2L; e }), "KONTROL_PAASTAND: 2 ejerforhold \\(før kørslen 0\\)")
  expect_error(v(function(e) { e$erhverv_ikke_null <- 1L; e }), "KONTROL_ERHVERV")
  expect_error(v(function(e) { e$haendelse_ikke_besiddelse <- 1L; e }), "KONTROL_HAENDELSE")
  expect_error(v(function(e) { e$change_sets <- 105L; e }), "KONTROL_AENDRINGSSAET.*5 nye")
  expect_error(v(function(e) { e$gods$periode[4] <- "1712-1738"; e }), "KONTROL_RAEKKER.*14")
  expect_error(v(function(e) { e$assertion <- 502L; e }), "KONTROL_PAASTANDE")
  log <- k$log; log$change_set[3] <- NA
  expect_error(suppressMessages(vurder_kontrol_f2(k$plan, k$foer, k$efter, log)), "KONTROL_AENDRINGSSAET")
  log <- k$log; log$resultat[1] <- "2"
  expect_error(suppressMessages(vurder_kontrol_f2(k$plan, k$foer, k$efter, log)), "KONTROL_NULSTILLET")
})

test_that("en relation, der allerede afviger fra sin valgte påstand, stopper FØR der skrives", {
  k <- kontrol_fakes()
  expect_true(tjek_foer_f2(k$foer))
  k$foer$afviger_paastand <- 3L
  expect_error(tjek_foer_f2(k$foer), "KONTROL_PAASTAND: 3 ejerforhold afviger allerede FØR kørslen.*intet skrevet")
})

test_that("de forventede tal efter planen regnes pr. relation fra før-tilstanden", {
  foer <- data.frame(id = c("11", "12", "13", "14"), rolle = c("ejer", "ejer", "ejer", "ejer"),
                     periode = c("1802", NA, "1600-1610", NA), stringsAsFactors = FALSE)
  p <- mini_plan() # 11 → medejer 1802–1836 (havde år), 12 → forpagter uden periode, 14 → ejer 1712–38 (fra intet år)
  f <- forventede_tal(foer, p)
  expect_identical(f$pr_rolle, c(ejer = 2L, forpagter = 1L, medejer = 1L))
  expect_identical(f$uden_aar, 1L) # 12 og 14 før; 14 får år
  # kun rollen ændres, perioden står (sådan skriver flet den): antallet uden årstal er uændret
  p$ret <- list(list(relation = 13L, rolle = "panthaver", periode = "1600-1610"))
  expect_identical(forventede_tal(foer, p)$uden_aar, 2L)
  # en periode fjernes: antallet stiger
  p$ret <- list(list(relation = 11L, rolle = "ejer", periode = NULL))
  expect_identical(forventede_tal(foer, p)$uden_aar, 3L)
  p$ret <- list(list(relation = 99L, rolle = "ejer", periode = "1700"))
  expect_error(forventede_tal(foer, p), "KONTROL_UKENDT_RELATION.*99")
})

test_that("samtidighedsfejl genkendes som i fase 1 (samme funktion)", {
  fejl <- structure(class = c("error", "condition"), list(message = "ERROR:  deadlock detected", call = NULL))
  expect_identical(klassificer_fejl(fejl), "samtidig")
})

test_that("runneren tager strukturlåsen på sessionen før BEGIN og slipper den igen (Codex-review PR 1, runde 2)", {
  krop <- paste(deparse(koer_transaktion_f2), collapse = "\n")
  expect_match(krop, "pg_advisory_lock(hashtextextended('daa-steder-struktur',0))", fixed = TRUE)
  expect_match(krop, "pg_advisory_unlock(hashtextextended('daa-steder-struktur',0))", fixed = TRUE)
  expect_match(krop, "laas_struktur", fixed = TRUE)
})
