# Godsernes oprydning, fase 1 (#471): R/godser-fase1.R udfører den godkendte plan. Her uden DB: planens form,
# forudsætningerne (sha, kilde_hash, slags, snapshots) og rækkefølgen med »ny:«-opløsning.

root <- normalizePath(file.path(getwd(), "..", ".."))
source(file.path(root, "R", "godser-fase1.R"))

HASH <- list(estate = "e1", relation = "r1")

mini_plan <- function() {
  list(
    version = 1L, kilde_db = "x", kilde_hash = HASH,
    opret = list(list(noegle = "ny:G1:Nygaard", navn = "Nygaard", slags = "gård", gruppe = 1L)),
    saet = list(list(estate = 10L, navn = "Aagaard", slags = "gård", gruppe = 1L),
                list(estate = 12L, navn = "Ukendt", slags = NULL, gruppe = 2L)),
    sammenlaeg = list(list(fra = 11L, til = 10L, gruppe = 1L)),
    kopier = list(list(relation = 100L, til = "ny:G1:Nygaard", citat = "Aagaard med Nygaard", gruppe = 1L)),
    hoerer_under = list(list(gaard = "ny:G1:Nygaard", majorat = 20L, periode = NULL, source = 1L, citat = "under", gruppe = "H1")),
    flyt = list(list(relation = 200L, til = "ny:G1:Nygaard", gruppe = 1L))
  )
}
skriv_plan <- function(p) {
  f <- tempfile(fileext = ".json")
  writeLines(jsonlite::toJSON(p, auto_unbox = TRUE, null = "null"), f, useBytes = TRUE)
  f
}
VOCAB <- c("baroni", "grevskab", "gård", "ikke_gods", "stamhus")

test_that("hash-udtrykkene er de samme som i forslag.py", {
  py <- paste(readLines(file.path(root, "tools", "godser-471", "forslag.py"), encoding = "UTF-8"), collapse = "\n")
  saml <- function(navn) {
    m <- regmatches(py, regexpr(sprintf("%s = \\((\"[^\n]*\"\\s*)+\\)", navn), py))
    paste(regmatches(m, gregexpr("\"[^\"]*\"", m))[[1]] |> gsub(pattern = "^\"|\"$", replacement = ""), collapse = "")
  }
  expect_identical(SQL_HASH_ESTATE, saml("SQL_HASH_ESTATE"))
  expect_identical(SQL_HASH_RELATION, saml("SQL_HASH_RELATION"))
})

test_that("en gyldig plan godtages, og sha256 er filens bytes", {
  f <- skriv_plan(mini_plan())
  p <- laes_plan(f)
  expect_silent(valider_plan_form(p))
  expect_identical(attr(p, "sha256"), digest::digest(file = f, algo = "sha256"))
  expect_true(tjek_forudsaetninger(p, attr(p, "sha256"), attr(p, "sha256"), HASH, VOCAB, character()))
  expect_null(p$saet[[2]]$slags) # JSON null → NULL; udførelsen sender NA (ukendt), ikke »uændret«
})

test_that("forkert sha eller ikke-sat godkendelse stopper", {
  p <- mini_plan()
  expect_error(tjek_forudsaetninger(p, "abc", NA_character_, HASH, VOCAB, character()), "PLAN_IKKE_GODKENDT")
  expect_error(tjek_forudsaetninger(p, "abc", "abd", HASH, VOCAB, character()), "PLAN_SHA_AFVIGER")
  expect_true(tjek_forudsaetninger(p, "ABC", "abc", HASH, VOCAB, character()))
})

test_that("kilde_hash uenig: kun »allerede udført« kan godtages", {
  p <- mini_plan()
  expect_false(tjek_forudsaetninger(p, "a", "a", list(estate = "e1", relation = "andet"), VOCAB, character()))
  expect_false(tjek_forudsaetninger(p, "a", "a", list(estate = "andet", relation = "r1"), VOCAB, character()))
  # Genkørslen godtages kun, når intet kald ville skrive (fake: opret findes ikke → et nyt ændringssæt)
  kald <- character()
  ops <- list(rpc = function(navn, args) { kald <<- c(kald, navn); "1" }, nyt_saet = function() "9",
              find_oprettet = function(navn, slags) character(), sammenlagt_i = function(fra) NA_character_)
  log <- udfoer_plan(p, ops, genkoersel = TRUE)
  expect_true(any(!is.na(log$change_set)))
})

test_that("transaktionens slut: kun en frisk base med --jeg-mener-det committer; en genkørsel skriver aldrig", {
  expect_identical(transaktionens_slut(commit = TRUE, genkoersel = FALSE, nye_saet = 486L), "COMMIT")
  expect_identical(transaktionens_slut(commit = FALSE, genkoersel = FALSE, nye_saet = 486L), "ROLLBACK")
  expect_identical(transaktionens_slut(commit = TRUE, genkoersel = TRUE, nye_saet = 0L), "ROLLBACK")
  expect_error(transaktionens_slut(commit = TRUE, genkoersel = TRUE, nye_saet = 1L), "DELVIS_UDFOERT")
  expect_error(transaktionens_slut(commit = FALSE, genkoersel = TRUE, nye_saet = 3L), "DELVIS_UDFOERT")
})

test_that("ukendt slags stopper (fail closed mod basens ordliste)", {
  p <- mini_plan()
  p$saet[[1]]$slags <- "herregård"
  expect_error(tjek_forudsaetninger(p, "a", "a", HASH, VOCAB, character()), "SLAGS_UKENDT.*herregård")
  # ordlisten uden ikke_gods (fx før 28/11-blokken) afviser en plan med ikke_gods
  p <- mini_plan(); p$saet[[2]]$slags <- "ikke_gods"
  expect_error(tjek_forudsaetninger(p, "a", "a", HASH, setdiff(VOCAB, "ikke_gods"), character()), "SLAGS_UKENDT")
})

test_that("en snapshot-række som sammenlaeg.fra stopper", {
  expect_error(tjek_forudsaetninger(mini_plan(), "a", "a", HASH, VOCAB, c("5", "11")), "SNAPSHOT_I_FRA.*11")
  expect_true(tjek_forudsaetninger(mini_plan(), "a", "a", HASH, VOCAB, c("10"))) # til må gerne have snapshots
})

test_that("planens form: manglende liste, saet uden slags, uopløst ny:, mål der lægges sammen væk", {
  p <- mini_plan(); p$flyt <- NULL
  expect_error(valider_plan_form(p), "PLAN_FORM.*flyt")
  p <- mini_plan(); p$saet[[1]]$slags <- NULL # nøglen helt væk (ikke null): »uændret« findes ikke
  p$saet[[1]] <- p$saet[[1]][names(p$saet[[1]]) != "slags"]
  expect_error(valider_plan_form(p), "mangler slags")
  p <- mini_plan(); p$kopier[[1]]$til <- "ny:G9:Findes ikke"
  expect_error(valider_plan_form(p), "PLAN_FORM")
  p <- mini_plan(); p$flyt[[1]]$til <- 11L
  expect_error(valider_plan_form(p), "lægges selv sammen væk")
  p <- mini_plan(); p$sammenlaeg[[2]] <- list(fra = 11L, til = 12L, gruppe = 2L)
  expect_error(valider_plan_form(p), "mere end én gang")
  p <- mini_plan(); p$saet[[3]] <- list(estate = 11L, navn = "Dublet", slags = "gård", gruppe = 1L)
  expect_error(valider_plan_form(p), "både i saet og som sammenlaeg.fra")
  p <- mini_plan(); p$opret[[2]] <- list(noegle = "ny:G2:Nygaard", navn = "Nygaard", slags = "gård", gruppe = 2L)
  expect_error(valider_plan_form(p), "samme navn og slags")
})

# Fake ops, der optager kaldene i rækkefølge.
optag <- function(opret_id = "500", sammenlagt = list(), fundet = character()) {
  e <- new.env(); e$kald <- list(); e$n <- 0L
  e$ops <- list(
    rpc = function(navn, args) {
      e$kald[[length(e$kald) + 1L]] <- list(navn = navn, args = args)
      switch(navn, red_opret_estate = opret_id,
             red_sammenlaeg_estate = '{"flyttet_ejer": 1, "flyttet_afbildet": 0, "flyttet_hoerer_under": 0, "sted": "ingen"}',
             red_kopier_ejerforhold = "900", red_hoerer_under = "901", NULL)
    },
    nyt_saet = function() { e$n <- e$n + 1L; as.character(e$n) },
    find_oprettet = function(navn, slags) fundet,
    sammenlagt_i = function(fra) if (is.null(sammenlagt[[fra]])) NA_character_ else sammenlagt[[fra]]
  )
  e
}

test_that("rækkefølgen er opret → saet → sammenlaeg → kopier → hoerer_under → flyt, og ny: opløses fra opret", {
  e <- optag()
  log <- udfoer_plan(mini_plan(), e$ops)
  expect_identical(vapply(e$kald, `[[`, "", "navn"),
                   c("red_opret_estate", "red_saet_estate", "red_saet_estate", "red_sammenlaeg_estate",
                     "red_kopier_ejerforhold", "red_hoerer_under", "red_flyt_estate_relation"))
  expect_identical(e$kald[[5]]$args$p_til_estate, "500")
  expect_identical(e$kald[[6]]$args$p_gaard, "500")
  expect_identical(e$kald[[7]]$args$p_til_estate, "500")
  expect_identical(e$kald[[3]]$args$p_slags, NA_character_) # null-slags sendes som NULL, argumentet udelades ikke
  expect_true(is.na(e$kald[[6]]$args$p_periode_raw))
  expect_identical(log$op, c("opret", "saet", "saet", "sammenlaeg", "kopier", "hoerer_under", "flyt"))
  expect_identical(attr(log, "nye"), list(`ny:G1:Nygaard` = "500"))
})

test_that("ny: brugt før opret stopper", {
  expect_error(loes_maal("ny:X", list()), "NY_UOPLOEST")
  expect_identical(loes_maal(123L, list()), "123")
})

test_that("genkørsel: opret genfinder sin række, sammenlaeg springes over; andet mål stopper", {
  e <- optag(sammenlagt = list(`11` = "10"), fundet = "777")
  log <- udfoer_plan(mini_plan(), e$ops, genkoersel = TRUE)
  navne <- vapply(e$kald, `[[`, "", "navn")
  expect_false("red_opret_estate" %in% navne)
  expect_false("red_sammenlaeg_estate" %in% navne)
  expect_identical(e$kald[[which(navne == "red_kopier_ejerforhold")]]$args$p_til_estate, "777")
  expect_identical(log$resultat[log$op == "sammenlaeg"], "sprunget_over")
  expect_error(udfoer_plan(mini_plan(), optag(sammenlagt = list(`11` = "99"))$ops), "SAMMENLAGT_ANDETSTEDS")
  expect_error(udfoer_plan(mini_plan(), optag(fundet = c("1", "2"))$ops, genkoersel = TRUE), "OPRET_TVETYDIG")
})

test_that("RPC-SQL har eksplicitte typer og NULL for NA", {
  q <- byg_rpc_sql("red_saet_estate", list(p_estate_id = "10", p_navn = "A", p_slags = NA_character_))
  expect_identical(q$sql, "SELECT public.red_saet_estate(p_estate_id => $1::bigint, p_navn => $2::text, p_slags => $3::text)::text AS v")
  expect_identical(q$params, list("10", "A", NA_character_))
  expect_error(byg_rpc_sql("red_saet_estate", list(p_estate_id = "10", p_navn = "A")), "RPC_FORM")
})

test_that("flagene: --plan-sha kun ved prøve, ikke prøve og skriv sammen", {
  expect_error(parse_godser_args(c("--plan-sha", "abc")), "kun --proev-binding")
  # mod prod (ingen --db) gælder kun den godkendte konstant
  expect_error(parse_godser_args(c("--proev-binding", "--plan-sha", "abc")), "PLAN_GODKENDT_SHA256")
  expect_error(parse_godser_args(c("--proev-binding", "--jeg-mener-det")), "kan ikke kombineres")
  expect_error(parse_godser_args("--ukendt"), "ukendt flag")
  o <- parse_godser_args(c("--proev-binding", "--plan-sha", "abc", "--db", "g471_x", "--plan", "p.json"))
  expect_identical(o[c("plan_sha", "db", "plan", "proev")], list(plan_sha = "abc", db = "g471_x", plan = "p.json", proev = TRUE))
})

test_that("samtidige ændringer og timeout genkendes på serverens tekst eller SQLSTATE, ikke på løse koder", {
  fejl <- function(m, sqlstate = NULL) structure(class = c("error", "condition"),
                                                  list(message = m, call = NULL, sqlstate = sqlstate))
  expect_identical(klassificer_fejl(fejl("Failed to fetch row : ERROR:  canceling statement due to lock timeout\n")), "samtidig")
  expect_identical(klassificer_fejl(fejl("ERROR:  could not serialize access due to concurrent update")), "samtidig")
  expect_identical(klassificer_fejl(fejl("ERROR:  deadlock detected")), "samtidig")
  expect_identical(klassificer_fejl(fejl("ERROR:  ESTATE_FLYT_SAMTIDIG: relation 5 blev ændret undervejs; prøv igen")), "samtidig")
  expect_identical(klassificer_fejl(fejl("Failed to fetch row : ERROR:  canceling statement due to statement timeout\n")), "timeout")
  expect_identical(klassificer_fejl(fejl("noget", sqlstate = "40001")), "samtidig")
  expect_true(is.na(klassificer_fejl(fejl("ERROR:  RELATION_FINDES_IKKE: relation 40001 findes ikke"))))
  expect_true(is.na(klassificer_fejl(fejl("ERROR:  gods 55P03 og 40P01 findes ikke"))))
  expect_true(is.na(klassificer_fejl(fejl("ERROR:  ESTATE_ER_SAMMENLAGT: gods 5 er lagt sammen"))))
})

test_that("transaktionen skal køre på den server-session, der holder fortryd/slet-låsen", {
  expect_true(tjek_samme_session(4711L, "4711"))
  expect_error(tjek_samme_session(4711L, 4712L), "SESSION_SKIFTET.*session-pooler \\(5432\\)")
})

test_that("låsen slippes sikkert: FALSE og en død forbindelse advarer uden at kaste", {
  expect_true(frigiv_laas(function() TRUE))
  expect_warning(expect_false(frigiv_laas(function() FALSE)), "gav FALSE")
  expect_warning(expect_false(frigiv_laas(function() stop("server closed the connection"))), "kunne ikke slippe")
  # den oprindelige fejl overlever en fejlende frigivelse i on.exit
  f <- function() { on.exit(suppressWarnings(frigiv_laas(function() stop("død"))), add = TRUE); stop("OPRINDELIG") }
  expect_error(f(), "OPRINDELIG")
})

test_that("låsen frigives ved enhver fejl efter, at den er taget", {
  laas_fakes <- function(fejl_i = NA) {
    force(fejl_i)
    e <- new.env(); e$trin <- character()
    trin <- function(navn, vaerdi = NULL) function(...) {
      e$trin <- c(e$trin, navn)
      if (identical(fejl_i, navn)) stop("fejl i ", navn)
      vaerdi
    }
    e$ops <- list(saet_lock_timeout = trin("saet", "0"), laas = trin("laas"), nulstil_lock_timeout = trin("nulstil"),
                  pid = trin("pid", 42L), frigiv = trin("frigiv", TRUE))
    e
  }
  e <- laas_fakes()
  # pid slås op, før krop kører (ikke lazily inde i transaktionen)
  expect_identical(med_fortryd_laas(e$ops, function(pid) { e$trin <- c(e$trin, "krop"); e$trin <- c(e$trin, paste0("pid=", pid)); "ok" }), "ok")
  expect_identical(e$trin, c("saet", "laas", "nulstil", "pid", "krop", "pid=42", "frigiv"))
  for (sted in c("nulstil", "pid")) {
    e <- laas_fakes(sted)
    expect_error(med_fortryd_laas(e$ops, function(pid) "ok"), paste("fejl i", sted))
    expect_identical(tail(e$trin, 1), "frigiv")
  }
  e <- laas_fakes()
  expect_error(med_fortryd_laas(e$ops, function(pid) stop("KROP")), "KROP")
  expect_identical(tail(e$trin, 1), "frigiv")
  e <- laas_fakes("laas") # låsen blev aldrig givet: intet at frigive
  expect_error(med_fortryd_laas(e$ops, function(pid) "ok"), "fejl i laas")
  expect_false("frigiv" %in% e$trin)
})

test_that("strukturlåsen tages efter fortryd/slet-låsen og slippes før den (Codex-review PR 1, runde 2)", {
  laas_fakes <- function(fejl_i = NA) {
    force(fejl_i)
    e <- new.env(); e$trin <- character()
    trin <- function(navn, vaerdi = NULL) function(...) {
      e$trin <- c(e$trin, navn)
      if (identical(fejl_i, navn)) stop("fejl i ", navn)
      vaerdi
    }
    e$ops <- list(saet_lock_timeout = trin("saet", "0"), laas = trin("laas"), laas_struktur = trin("struktur"),
                  nulstil_lock_timeout = trin("nulstil"), pid = trin("pid", 42L), frigiv = trin("frigiv", TRUE),
                  frigiv_struktur = trin("frigiv_struktur", TRUE))
    e
  }
  e <- laas_fakes()
  expect_identical(med_fortryd_laas(e$ops, function(pid) { e$trin <- c(e$trin, "krop"); "ok" }), "ok")
  expect_identical(e$trin, c("saet", "laas", "struktur", "nulstil", "pid", "krop", "frigiv_struktur", "frigiv"))
  e <- laas_fakes("struktur") # strukturlåsen blev ikke givet: kun fortryd/slet-låsen slippes
  expect_error(med_fortryd_laas(e$ops, function(pid) "ok"), "fejl i struktur")
  expect_identical(tail(e$trin, 1), "frigiv")
  expect_false("frigiv_struktur" %in% e$trin)
  e <- laas_fakes()
  expect_error(med_fortryd_laas(e$ops, function(pid) stop("KROP")), "KROP")
  expect_identical(tail(e$trin, 2), c("frigiv_struktur", "frigiv"))
  # Runneren tager strukturlåsen på sessionen (før BEGIN) og slipper den igen.
  krop <- paste(deparse(koer_transaktion), collapse = "\n")
  expect_match(krop, "pg_advisory_lock(hashtextextended('daa-steder-struktur',0))", fixed = TRUE)
  expect_match(krop, "pg_advisory_unlock(hashtextextended('daa-steder-struktur',0))", fixed = TRUE)
  expect_warning(expect_false(frigiv_laas(function() FALSE, "strukturlåsen")), "strukturlåsen")
})

test_that("transaction-pooleren (6543) afvises, session-pooleren (5432) godtages", {
  expect_error(tjek_pooler_port("6543"), "POOLER.*session-pooler \\(5432\\)")
  expect_error(tjek_pooler_port(" 6543 "), "POOLER")
  expect_true(tjek_pooler_port("5432"))
})
