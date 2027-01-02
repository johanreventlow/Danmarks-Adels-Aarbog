# #883 opgave 11a: programmet, der udgiver og fortryder et tillæg. Basen er en attrap her; tests/sql/test-tillaeg-program.sh kører programmet mod en rigtig base.
# Alle navne, datoer og summer er opdigtede.
library(testthat)
tt_mappe <- file.path(normalizePath(file.path(getwd(), "../.."), mustWork = TRUE), ".claude/skills/daa-extract/scripts")
source(file.path(tt_mappe, "apply_reimport_helpers.R"), local = TRUE)
source(file.path(tt_mappe, "tillaeg_koder.R"), local = TRUE)
source(file.path(tt_mappe, "apply_tillaeg.R"), local = TRUE)
source(file.path(tt_mappe, "../../../../tests/sql/import-kontrol/rpostgres-150.R"), local = TRUE)
source(file.path(tt_mappe, "byg_tillaeg_koder.R"), local = TRUE)

# Serverens fejl har to former: én tekst (RPostgres indtil 1.4) og en betingelse med felter (fra 1.5.0, dannet efter dens kildekode i rpostgres-150.R).
# Prøverne skriver teksten, tt_kast giver den i den form, der er slået til, og tt_begge kører en hel prøve i dem begge.
tt_form <- "1.4"
tt_kast <- function(tekst, felter = list(), warnings = NULL) if (tt_form == "1.4") stop(tekst, call. = FALSE) else rp150_fejl(tekst, felter, warnings)
tt_begge <- function(navn, kode) {
  kode <- substitute(kode); miljoe <- parent.frame()
  for (form in c("1.4", "1.5.0")) { tt_form <<- form; eval(bquote(test_that(.(paste0(navn, " [RPostgres ", form, "]")), .(kode))), miljoe) }
  tt_form <<- "1.4"
}

tt_hex <- function(tegn) paste(rep(tegn, 64L), collapse = "")
tt_import <- "5555aaaa-5555-4555-8555-55555555aaaa"
tt_ark <- tt_hex("e")
tt_navn <- "Ottilia Opdigtsen"
tt_batch <- "33333333-3333-4333-8333-333333333333"
tt_auth <- "22222222-2222-4222-8222-222222222222"

# En overgang bærer den status, importen skal have før den.
tt_foer <- list(import_activate = "skrevet", import_hide = "publiceret", import_reverse = "skjult igen")
tt_manifest <- function(klasse, elementer, profil = "proeve-a", status_foer = tt_foer[[klasse]]) {
  m <- list(source = list(id = 17L, profile_id = profil, profile_sha256 = tt_hex("b")),
    expected_counts = c(list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L), stats::setNames(list(length(elementer)), klasse)),
    operations = lapply(elementer, function(e) {
      o <- list(element_id = e, dependency_class = klasse, element_key = paste0(klasse, ":", digest::digest(e, algo = "sha256", serialize = FALSE)))
      if (startsWith(e, "tillaeg:godkendelse:")) o <- c(o, list(ark_sha256 = tt_ark, tilstand_sha256 = tt_hex("f")))
      if (!is.null(status_foer)) o$status_foer <- status_foer
      o
    }), import = list(id = tt_import, package_sha256 = tt_hex("9")))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  m
}

# Det, tællingen svarer: antallene og de personer, læseren kan se.
tt_set <- function(rolle, t = tt_nul()$anon, synlige = list(-5, -6)) as.character(jsonlite::toJSON(c(list(rolle = rolle), t, list(synlige = synlige)), auto_unbox = TRUE))
tt_nul <- function() lapply(c(anon = 1, medlem = 1), function(l) lapply(c(nulevende = 1, andre = 1), function(h) as.list(stats::setNames(rep(0L, length(tillaeg_taellinger)), tillaeg_taellinger))))

# Gør en pakke til en med forhold: de tre ekstra tællinger og rækkerne, afslutningen skal melde.
tt_med_forhold <- function(antal = list(relation = 1L), forhold = 0L, godser = 0L) function(p) {
  for (l in names(p$forventet_vaekst)) for (h in names(p$forventet_vaekst[[l]])) p$forventet_vaekst[[l]][[h]] <- c(p$forventet_vaekst[[l]][[h]],
    list(forhold = if (h == "andre") forhold else 0L, godser = if (h == "andre") godser else 0L, organisationer = 0L))
  c(p, list(skrevne_raekker = antal))
}

# Skriver en pakke og giver {sti, sha}. `aendr` retter pakken, før den får sin sum; `elementer` er elementerne i de to første manifester.
tt_skriv <- function(formaal = "udgiv", manifester = NULL, aendr = identity, autoriseret = TRUE, efter = function(mappe) NULL) {
  mappe <- tempfile("tillaeg-"); dir.create(mappe)
  if (is.null(manifester)) manifester <- if (formaal == "udgiv") list(
    tt_manifest("tillaeg", c("tillaeg:godkendelse:proeve", "tillaeg:person:p1", "tillaeg:accept:a1", "tillaeg:accept:a2")),
    tt_manifest("tillaeg", c("tillaeg:faktum:a1", "tillaeg:vielse:a2"), "proeve-b"), tt_manifest("import_activate", "import-activate:proeve"))
    else list(tt_manifest("import_hide", "import-hide:proeve"), tt_manifest("import_reverse", "import-reverse:proeve"))
  raekker <- lapply(seq_along(manifester), function(nr) {
    fil <- file.path(mappe, sprintf("%02d.json", nr))
    writeLines(jsonlite::toJSON(manifester[[nr]], auto_unbox = TRUE, null = "null"), fil)
    list(sti = basename(fil), sha256 = digest::digest(file = fil, algo = "sha256"), preview_sha256 = tt_hex(as.character(nr)), autorisation = if (autoriseret) list(id = tt_auth))
  })
  vaekst <- tt_nul()
  pakke <- aendr(list(import_id = tt_import, formaal = formaal, maal = list(personer = list(-5), familier = list(), godser = list(), organisationer = list(), steder = list(),
    fortolkninger = list()), ark_sha256 = tt_ark, tilstand = if (formaal == "udgiv") list(samlet = tt_hex("f"), dele = list(fact = tt_hex("a"))), manifester = raekker,
    forventet_vaekst = vaekst))
  sti <- file.path(mappe, "pakke.json")
  writeLines(jsonlite::toJSON(pakke, auto_unbox = TRUE, null = "null", digits = NA), sti)
  sha <- digest::digest(file = sti, algo = "sha256")
  efter(mappe)
  list(sti = sti, sha = sha)
}
tt_pakke <- function(..., mode = "apply", formaal = "udgiv") { f <- tt_skriv(formaal = formaal, ...); tillaeg_laes_pakke(f$sti, f$sha, mode, formaal) }

# En base, der noterer hvert kald. `fejl`: liste af {kald, nr, forbindelse, tekst}; `svar`: navngivne funktioner, der erstatter et svar.
tt_base <- function(fejl = list(), svar = list(), status = list(status = "publiceret", ark_sha256 = tt_ark)) {
  log <- list(); forbindelser <- 0L; sover <- numeric(); ud <- character()
  ny <- function() {
    forbindelser <<- forbindelser + 1L
    min <- forbindelser; antal <- integer(); aabent <- NULL
    list(call = function(name, ...) {
      args <- list(...)
      antal[[name]] <<- if (name %in% names(antal)) antal[[name]] + 1L else 1L
      log[[length(log) + 1L]] <<- list(forbindelse = min, kald = name, args = args)
      for (f in fejl) if (identical(f$kald, name) && antal[[name]] == (if (is.null(f$nr)) 1L else f$nr) && min %in% (if (is.null(f$forbindelse)) 1L else f$forbindelse))
        tt_kast(f$tekst)
      if (!is.null(svar[[name]])) return(svar[[name]](args, antal[[name]]))
      switch(name,
        preflight = { aabent <<- args[[1L]]; list(database_identity = "proeve:1", actor_id = "11111111-1111-4111-8111-111111111111", transaction_read_only = "off",
          source = args[[1L]]$source, locked_payload_count = length(args[[1L]]$operations)) },
        authorize = list(id = tt_auth),
        preflight_authorization = list(authorization_id = args[[1L]]$id, database_identity = "proeve:1", source = aabent$source, manifest_sha256 = aabent$manifest_content_sha256,
          preview_sha256 = args[[3L]]),
        begin_batch = , begin_import_batch = , begin_import_overgang = tt_batch,
        batch_result = list(batch_id = tt_batch, status = "open", replayed = FALSE, person_id_map = list()),
        finalize = , finalize_import_batch = list(status = "finalized", skriveliste = list(a = 1L)),
        import_activate = list(status = "publiceret"), import_hide = list(status = "skjult igen"), import_reverse = list(status = "fortrudt"),
        tillaeg_samlet = data.frame(nr = seq_along(args[[2L]]), element = vapply(args[[2L]], `[[`, "", "element_id"), kvittering = "{\"status\":\"skrevet\"}"),
        tillaeg_grundlag = "{}",
        tillaeg_tael = tt_set(args[[3L]]),
        tillaeg_fortryd_sum = tt_hex("7"),
        tillaeg_afslut = "{\"antal\":{\"fact\":2},\"visning_aendret\":[{\"person_id\":-5,\"felt\":\"visning_doed\"}]}",
        tillaeg_status = as.character(jsonlite::toJSON(status, auto_unbox = TRUE)),
        invisible(NULL))
    })
  }
  list(ny = ny, kald = function(f = NULL) vapply(Filter(function(l) is.null(f) || l$forbindelse == f, log), `[[`, "", "kald"), log = function() log,
       forbindelser = function() forbindelser, sover = function() sover, ud = function() ud,
       sov = function(s) sover <<- c(sover, s), skriv = function(...) ud <<- c(ud, paste0(...)))
}
tt_sql <- tillaeg_laes_taelling(tt_mappe)
tt_faelles <- tt_pakke()
tt_koer <- function(base, pakke = tt_faelles, mode = "apply") tryCatch(koer_tillaeg(pakke, mode, base$ny, tt_sql, base$skriv, base$sov), error = identity)
tt_kode <- function(svar) if (inherits(svar, "condition")) tillaeg_laes_fejl(svar)$kode else svar$status

# Hele programmet omkring et forløb: udskrift, exitkode og de filer, der blev gemt.
tt_program <- function(koer, mappe = { m <- tempfile("fejl-"); dir.create(m); m }) {
  ud <- character()
  kode <- tillaeg_hovedprogram(koer, mappe, function(...) ud <<- c(ud, paste0(...)), function(...) ud <<- c(ud, paste0(...)))
  filer <- list.files(mappe, "^tillaeg-fejl-", full.names = TRUE)
  list(kode = kode, ud = paste(ud, collapse = "\n"), filer = filer, gemt = paste(unlist(lapply(filer, readLines)), collapse = "\n"))
}

# Udskriften uden filens navn, som er tilfældigt og kan rumme hvad som helst.
tt_uden_sti <- function(ud) gsub("/[^ ]*tillaeg-fejl-[A-Za-z0-9]+[.]txt", "<fil>", ud)

tt_efter_start <- c("begin", "tillaeg_start", "tillaeg_laas", "tillaeg_grundlag", "tillaeg_tael", "tillaeg_tael")

test_that("rækkefølgen: låsekaldet er første kald efter tidsgrænsen, alt sker i én transaktion, og batchene er U1, »skrevet« og U2", {
  base <- tt_base(); svar <- tt_koer(base)
  expect_identical(svar$status, "publiceret")
  kald <- base$kald()
  expect_identical(kald[1:8], c("connect", "tillaeg_aktoer", tt_efter_start))
  expect_identical(kald[9:16], c("advisory_lock", "preflight", "authorize", "preflight_authorization", "begin_import_batch", "batch_result", "tillaeg_samlet", "finalize_import_batch"))
  expect_identical(kald[kald %in% c("begin", "commit", "rollback", "tillaeg_laas", "tillaeg_samlet", "tillaeg_skrevet", "begin_import_overgang", "import_activate", "tillaeg_koordinater", "tillaeg_tael", "tillaeg_afslut", "luk")],
    c("begin", "tillaeg_laas", "tillaeg_tael", "tillaeg_tael", "tillaeg_samlet", "tillaeg_samlet", "tillaeg_skrevet", "begin_import_overgang", "import_activate", "tillaeg_koordinater", "tillaeg_tael", "tillaeg_tael", "tillaeg_afslut", "commit"))
  expect_identical(base$forbindelser(), 1L)
  laas <- Filter(function(l) l$kald == "tillaeg_laas", base$log())[[1L]]$args
  expect_identical(laas[[2L]], "udgiv")
  expect_identical(as.character(laas[[3L]]), "[{\"source_id\":17,\"profile_id\":\"proeve-a\"},{\"source_id\":17,\"profile_id\":\"proeve-b\"}]")
  expect_identical(laas[[5L]], tt_ark)
  expect_match(laas[[6L]], tt_hex("f"), fixed = TRUE)
  # Hvert manifest prøves med sin egen sum og pakkens autorisation. I »apply« giver gatewayens authorize kun den autorisation tilbage, den får; den udsteder ingen.
  auth <- Filter(function(l) l$kald == "preflight_authorization", base$log())
  expect_identical(vapply(auth, function(l) l$args[[3L]], ""), c(tt_hex("1"), tt_hex("2"), tt_hex("3")))
  expect_identical(lapply(Filter(function(l) l$kald == "authorize", base$log()), function(l) l$args[3:4]), rep(list(list("apply", list(id = tt_auth))), 3L))
})

test_that("en prøvekørsel gør det samme, udsteder autorisationerne selv og ruller tilbage", {
  rigtig <- tt_base(); tt_koer(rigtig)
  base <- tt_base(); svar <- tt_koer(base, mode = "dry-run")
  expect_identical(svar$status, "prøvet")
  expect_identical(sub("commit", "rollback", rigtig$kald()), base$kald()); expect_false("commit" %in% base$kald())
  expect_identical(unique(lapply(Filter(function(l) l$kald == "authorize", base$log()), function(l) l$args[[3L]])), list("dry-run"))
})

test_that("fortrydelsen skjuler først og regner summen, når importen er skjult", {
  base <- tt_base(status = list(status = "fortrudt", ark_sha256 = tt_ark))
  uden_sum <- function(p) { p$manifester[[2L]]["preview_sha256"] <- list(NULL); p }
  svar <- tt_koer(base, tt_pakke(formaal = "fortryd", mode = "dry-run", aendr = uden_sum), "dry-run")
  expect_identical(svar$status, "prøvet")
  expect_identical(svar$fortryd_preview_sha256, tt_hex("7"))
  kald <- base$kald()
  expect_lt(match("import_hide", kald), match("tillaeg_fortryd_sum", kald))
  expect_lt(match("tillaeg_fortryd_sum", kald), match("import_reverse", kald))
  expect_false("tillaeg_skrevet" %in% kald)
  laas <- Filter(function(l) l$kald == "tillaeg_laas", base$log())[[1L]]$args
  expect_identical(laas[[2L]], "fortryd"); expect_true(all(vapply(laas[4:6], is.null, TRUE)))
  # Den endelige kørsel kræver summen, og regner den ikke selv.
  expect_error(tt_pakke(formaal = "fortryd", aendr = uden_sum), "REIMPORT_PREVIEW_HASH_INVALID")
  base <- tt_base(); expect_identical(tt_koer(base, tt_pakke(formaal = "fortryd"))$status, "fortrudt")
  expect_false("tillaeg_fortryd_sum" %in% base$kald())
  # Er importen skjult i forvejen, er der kun ét manifest.
  expect_identical(tt_koer(tt_base(), tt_pakke(formaal = "fortryd", manifester = list(tt_manifest("import_reverse", "import-reverse:proeve"))))$status, "fortrudt")
})

tt_optaget <- "Failed to fetch row : ERROR:  TILLAEG_LAAS_OPTAGET\nDETAIL:  P7\nCONTEXT:  PL/pgSQL function red_tillaeg_laas"

tt_begge("laas_nye_forsoeg: optaget to gange og så fri giver tre hele forsøg med hver sin forbindelse og 5 sekunder imellem", {
  base <- tt_base(list(list(kald = "tillaeg_laas", forbindelse = 1:2, tekst = tt_optaget)))
  svar <- tt_koer(base)
  expect_identical(svar$status, "publiceret"); expect_identical(svar$forsoeg, 3L)
  expect_identical(base$sover(), c(5, 5))
  for (f in 1:2) expect_identical(base$kald(f), c("connect", "tillaeg_aktoer", "begin", "tillaeg_start", "tillaeg_laas", "rollback"))
  expect_identical(sum(base$kald(3L) == "commit"), 1L)
  expect_identical(grep("^FORSØG", base$ud(), value = TRUE), paste("FORSØG", 1:3, "af 3"))
  expect_length(grep("^OPTAGET P7: intet er skrevet; prøver igen om 5 sekunder$", base$ud()), 2L)
})

tt_begge("laas_nye_forsoeg: optaget hele vejen stopper efter tre forsøg med koden, låsen og ingen skrivning", {
  base <- tt_base(list(list(kald = "tillaeg_laas", forbindelse = 1:9, tekst = tt_optaget)))
  p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_identical(p$kode, 1L); expect_match(p$ud, "^STOP TILLAEG_LAAS_OPTAGET: P7: SQLSTATE 55P03: ")
  expect_identical(base$forbindelser(), 3L); expect_identical(base$sover(), c(5, 5))
  expect_false(any(c("tillaeg_samlet", "commit", "tillaeg_status") %in% base$kald()))
})

tt_begge("laas_nye_forsoeg: ændret grundlag og en optaget lås i et senere trin giver intet nyt forsøg", {
  tilfaelde <- list(list("tillaeg_laas", "ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  fact, conclusion", "TILLAEG_GRUNDLAG_AENDRET"),
    list("tillaeg_samlet", "ERROR:  TILLAEG_LAAS_OPTAGET\nDETAIL:  P7", "TILLAEG_LAAS_OPTAGET"),
    list("finalize_import_batch", "REIMPORT_BATCH_RESULT_INVALID: kvitteringen", "REIMPORT_BATCH_RESULT_INVALID"),
    list("import_activate", "ERROR:  canceling statement due to lock timeout", "TILLAEG_UKENDT_FEJL"),
    list("tillaeg_laas", "ERROR:  canceling statement due to lock timeout", "TILLAEG_UKENDT_FEJL"))
  for (t in tilfaelde) {
    base <- tt_base(list(list(kald = t[[1L]], tekst = t[[2L]])))
    expect_identical(tt_kode(tt_koer(base)), t[[3L]], info = t[[2L]])
    expect_identical(base$forbindelser(), 1L); expect_length(base$sover(), 0L)
    expect_identical(utils::tail(base$kald(), 1L), "rollback")
  }
})

tt_fatal <- "Failed to fetch row : FATAL:  terminating connection due to administrator command\nserver closed the connection unexpectedly"

tt_begge("forbindelse_afbrudt: status læses på en ny forbindelse, og den gamle bruges aldrig igen", {
  for (sted in list(list("tillaeg_laas", 1L), list("tillaeg_samlet", 1L), list("tillaeg_skrevet", 1L), list("tillaeg_afslut", 1L), list("commit", 1L))) {
    fejl <- list(list(kald = sted[[1L]], nr = sted[[2L]], tekst = tt_fatal))
    base <- tt_base(fejl); svar <- tt_koer(base)
    expect_identical(svar$status, "publiceret", info = sted[[1L]])
    foerste <- base$kald(1L); expect_identical(foerste[(match(sted[[1L]], foerste) + 1L):length(foerste)], "luk", info = sted[[1L]])
    expect_identical(base$kald(2L), c("connect", "tillaeg_aktoer", "tillaeg_status", "luk"))
    for (s in list(list(status = "forberedt"), list(status = "delvist skrevet", ark_sha256 = tt_ark))) {
      base <- tt_base(fejl, status = s)
      p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
      expect_match(p$ud, "^STOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet: SQLSTATE 57P01: ")
      expect_identical(base$forbindelser(), 2L)
    }
  }
})

tt_begge("forbindelse_afbrudt: svarer basen ikke, stopper programmet uden nyt forsøg og siger, at udfaldet er ukendt", {
  base <- tt_base(list(list(kald = "commit", tekst = tt_fatal), list(kald = "connect", forbindelse = 2L, tekst = "could not connect to server: No such file or directory")))
  p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_identical(p$kode, 1L); expect_match(p$ud, "^STOP TILLAEG_STATUS_UKENDT: SQLSTATE 57P01: "); expect_no_match(p$ud, "intet er skrevet")
  expect_identical(base$forbindelser(), 2L)
  # Kunne der slet ikke forbindes, er der intet begyndt og intet at slå op.
  base <- tt_base(list(list(kald = "connect", tekst = "could not connect to server: No such file or directory")))
  expect_identical(tt_kode(tt_koer(base)), "TILLAEG_FORBINDELSE_AFBRUDT"); expect_identical(base$kald(), c("connect", "luk"))
})

tt_begge("en prøvekørsel kan aldrig have gemt noget og slår ingen status op", {
  base <- tt_base(list(list(kald = "tillaeg_samlet", tekst = tt_fatal)))
  expect_identical(tt_kode(tt_koer(base, mode = "dry-run")), "TILLAEG_FORBINDELSE_AFBRUDT")
  expect_identical(base$forbindelser(), 1L)
})

tt_begge("tidsgraense: serverens afbrydelse får sin egen kode, og grænsen sættes i hvert forsøg", {
  base <- tt_base(list(list(kald = "tillaeg_laas", tekst = tt_optaget), list(kald = "tillaeg_tael", nr = 3L, forbindelse = 2L,
    tekst = "Failed to fetch row : FATAL:  terminating connection due to transaction timeout")), status = list(status = "delvist skrevet"))
  p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_match(p$ud, "^STOP TILLAEG_TIDSGRAENSE: intet er skrevet: SQLSTATE 25P04: ")
  start <- Filter(function(l) l$kald == "tillaeg_start", base$log())
  expect_identical(lapply(start, function(l) l$args), list(list(360000L), list(360000L)))
  # Opslaget venter længere end den gamle transaktion kan leve.
  expect_identical(Filter(function(l) l$kald == "tillaeg_status", base$log())[[1L]]$args[[3L]], "365000ms")
})

tt_afbryd <- function(...) stop(structure(class = c("interrupt", "condition"), list(message = "", call = NULL)))
tt_linje <- function(base, mode = "apply", pakke = tt_faelles) tt_program(function() koer_tillaeg(pakke, mode, base$ny, tt_sql, base$skriv, base$sov))
test_that("tastaturets afbrydelse: én linje med en kode, uanset hvor den rammer, og aldrig »intet er skrevet«, når det ikke vides", {
  # Midt i transaktionen: forbindelsen lukkes, og status læses.
  base <- tt_base(svar = list(tillaeg_afslut = tt_afbryd), status = list(status = "delvist skrevet")); p <- tt_linje(base)
  expect_match(p$ud, "^STOP TILLAEG_AFBRUDT: intet er skrevet: programmet blev afbrudt"); expect_length(p$filer, 0L); expect_identical(p$kode, 1L)
  expect_identical(utils::tail(base$kald(1L), 1L), "luk"); expect_true("tillaeg_status" %in% base$kald(2L))
  # Var COMMIT nået frem, er tillægget udgivet.
  base <- tt_base(svar = list(commit = tt_afbryd)); expect_identical(tt_koer(base)$status, "publiceret")
  # Under opslaget efter et brud, også mens der forbindes igen.
  for (sted in c("tillaeg_status", "luk", "connect")) {
    brud <- list(list(kald = "commit", tekst = "Failed to fetch row : FATAL:  terminating connection due to administrator command"))
    base <- tt_base(brud, svar = stats::setNames(list(function(args, antal) if ("commit" %in% base$kald()) tt_afbryd()), sted))
    if (sted == "tillaeg_status") base <- tt_base(brud, svar = list(tillaeg_status = tt_afbryd))
    p <- tt_linje(base); expect_identical(p$kode, 1L)
    expect_match(p$ud, "^STOP TILLAEG_STATUS_UKENDT: .*læs red_tillaeg_status", info = sted); expect_no_match(p$ud, "intet er skrevet")
  }
  # I pausen mellem to forsøg er intet skrevet, og der er intet at slå op.
  base <- tt_base(list(list(kald = "tillaeg_laas", forbindelse = 1:3, tekst = tt_optaget))); base$sov <- tt_afbryd; p <- tt_linje(base)
  expect_match(p$ud, "^STOP TILLAEG_AFBRUDT: intet er skrevet: "); expect_identical(base$forbindelser(), 1L)
  # En prøvekørsel kan ikke have gemt noget. Uden for selve kørslen svarer hovedprogrammet.
  base <- tt_base(svar = list(tillaeg_samlet = tt_afbryd)); p <- tt_linje(base, "dry-run"); expect_match(p$ud, "^STOP TILLAEG_AFBRUDT: intet er skrevet: "); expect_identical(base$forbindelser(), 1L)
  p <- tt_program(tt_afbryd); expect_match(p$ud, "^STOP TILLAEG_AFBRUDT: .*læs red_tillaeg_status først$"); expect_identical(p$kode, 1L)
})

# Udskriften, der ikke kan komme ud: modtageren er væk (R's ord, når `| head -1` har lukket), eller nogen trykker Ctrl-C.
tt_lukket <- function(...) stop("ignoring SIGPIPE signal")
test_that("kunne svaret ikke skrives ud, siges det, om basen har gemt, og exitkoden er hverken 0 eller 1", {
  svar <- function(koer, skriv, skriv_fejl = function(...) ud <<- c(ud, paste0(...))) { ud <<- character(); tillaeg_hovedprogram(koer, tempdir(), skriv, skriv_fejl) }
  ud <- character()
  for (stop_her in list(tt_lukket, tt_afbryd)) for (formaal in c("udgiv", "fortryd")) {
    pakke <- if (formaal == "udgiv") tt_faelles else tt_pakke(formaal = "fortryd")
    base <- tt_base(); kode <- svar(function() koer_tillaeg(pakke, "apply", base$ny, tt_sql, base$skriv, base$sov), stop_her)
    expect_identical(kode, 3L); expect_length(ud, 1L); expect_match(ud, "^STOP TILLAEG_GEMT_UDEN_SVAR: .*basen har gemt alt"); expect_true("commit" %in% base$kald())
    base <- tt_base(); kode <- svar(function() koer_tillaeg(pakke, "dry-run", base$ny, tt_sql, base$skriv, base$sov), stop_her)
    expect_identical(kode, 4L); expect_length(ud, 1L); expect_match(ud, "^STOP TILLAEG_PROEVET_UDEN_SVAR: .*intet er gemt"); expect_false("commit" %in% base$kald())
  }
  # Heller ikke stderr kan skrives: exitkoden er den samme.
  for (stop_her in list(tt_lukket, tt_afbryd)) {
    expect_identical(svar(function() list(status = "publiceret"), stop_her, stop_her), 3L); expect_identical(svar(function() list(status = "prøvet"), stop_her, stop_her), 4L)
    expect_identical(svar(function() stop_tillaeg("TILLAEG_PAKKE_SUM"), identity, stop_her), 1L); expect_identical(svar(tt_afbryd, identity, stop_her), 1L)
  }
  # Et svar, der ikke kan gøres til tekst, er også først til efter COMMIT.
  expect_identical(svar(function() list(status = "publiceret", antal = new.env()), function(...) NULL), 3L); expect_match(ud, "^STOP TILLAEG_GEMT_UDEN_SVAR: ")
  # R siger kun ved den første linje, at modtageren er væk; de næste taber den i stilhed.
  nr <- 0L; skriv <- tillaeg_udskrift(function(...) { nr <<- nr + 1L; if (nr == 1L) tt_lukket() }); base <- tt_base()
  expect_identical(svar(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, skriv, base$sov), skriv), 3L)
})

tt_begge("linjerne undervejs kan ikke ændre udfaldet, heller ikke når de ikke kan skrives eller afbrydes fra tastaturet", {
  brud <- list(list(kald = "commit", tekst = tt_fatal)); optaget <- list(list(kald = "tillaeg_laas", forbindelse = 1L, tekst = tt_optaget))
  koer <- function(base, skriv, mode = "apply") tryCatch(koer_tillaeg(tt_faelles, mode, base$ny, tt_sql, skriv, base$sov), error = identity)
  expect_identical(koer(tt_base(), tt_lukket)$status, "publiceret"); expect_identical(koer(tt_base(), tt_lukket, "dry-run")$status, "prøvet")
  base <- tt_base(optaget); expect_identical(koer(base, tt_lukket)$status, "publiceret"); expect_identical(base$forbindelser(), 2L)
  expect_identical(koer(tt_base(brud), tt_lukket)$status, "publiceret")
  ved <- function(ord) function(...) if (startsWith(paste0(...), ord)) tt_afbryd()
  # Basen har svaret, at alt er gemt, så det er svaret.
  expect_identical(koer(tt_base(brud), ved("AFBRUDT"))$status, "publiceret")
  for (t in list(list(tt_base(), "FORSØG"), list(tt_base(optaget), "OPTAGET"))) {
    svar <- koer(t[[1L]], ved(t[[2L]])); expect_identical(tt_kode(svar), "TILLAEG_AFBRUDT"); expect_identical(svar$detalje, "intet er skrevet")
    expect_false("commit" %in% t[[1L]]$kald())
  }
})

tt_begge("en fejltekst med ugyldige tegn skjuler ikke, hvad der blev gemt", {
  # Afbrudt midt i et tegn, i begge former: som libpq's egen fejl og som serverens med felter.
  byte <- "Failed to fetch row : forbindelsen r\xf8g"
  for (tekst in list(byte, enc2native(byte), `Encoding<-`(byte, "UTF-8"))) {
    base <- tt_base(svar = list(commit = function(...) stop(simpleError(tekst)))); expect_identical(tt_koer(base)$status, "publiceret")
    expect_identical(base$kald(2L), c("connect", "tillaeg_aktoer", "tillaeg_status", "luk"))
    base <- tt_base(svar = list(commit = function(...) stop(simpleError(tekst))), status = list(status = "delvist skrevet")); p <- tt_linje(base)
    expect_match(p$ud, "^STOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet: "); expect_length(p$filer, 1L); expect_match(p$gemt, "forbindelsen r<f8>g", fixed = TRUE)
  }
  # Serverens nej med et ugyldigt tegn i detaljen er stadig serverens nej.
  base <- tt_base(list(list(kald = "tillaeg_samlet", tekst = "Failed to fetch row : ERROR:  TILLAEG_FAKTUM_MAAL\nDETAIL:  r\xf8g"))); p <- tt_linje(base)
  expect_match(p$ud, "^STOP TILLAEG_FAKTUM_MAAL: "); expect_identical(utils::tail(base$kald(), 1L), "rollback"); expect_length(p$filer, 1L)
})

test_that("kan fejlen slet ikke læses, tæller forbindelsen som tabt, og status slås op", {
  # En fejl, der selv fejler, når programmet læser den. stop() læser også beskeden, så dér går det godt.
  ulaeselig <- function(...) stop(structure(class = c("ulaeselig", "error", "condition"), list(message = NULL, call = NULL)))
  registerS3method("conditionMessage", "ulaeselig", function(c) if (any(vapply(sys.calls(), function(k) identical(k[[1L]], quote(tillaeg_led)), TRUE))) stop(tt_navn) else "x", envir = asNamespace("base"))
  base <- tt_base(svar = list(commit = ulaeselig)); expect_identical(tt_koer(base)$status, "publiceret"); expect_identical(utils::tail(base$kald(1L), 1L), "luk")
  base <- tt_base(svar = list(commit = ulaeselig), status = list(status = "forberedt")); p <- tt_linje(base)
  expect_match(p$ud, "^STOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet: "); expect_match(p$gemt, "fejlen kunne ikke læses"); expect_no_match(paste(p$ud, p$gemt), tt_navn)
  # Også i låsekaldet, hvor fejlen læses for at finde »optaget«.
  base <- tt_base(svar = list(tillaeg_laas = ulaeselig), status = list(status = "forberedt")); expect_identical(tt_kode(tt_koer(base)), "TILLAEG_FORBINDELSE_AFBRUDT")
  expect_identical(base$kald(1L)[5:6], c("tillaeg_laas", "luk"))
})

tt_begge("en gemt fortrydelse, hvis svar gik tabt, meldes som gemt, uanset hvilket ark pakken er lavet af", {
  brud <- list(list(kald = "commit", tekst = "Failed to fetch row : FATAL:  terminating connection due to administrator command"))
  for (ark in c(tt_ark, tt_hex("0"))) expect_identical(tt_koer(tt_base(brud, status = list(status = "fortrudt", ark_sha256 = ark)), tt_pakke(formaal = "fortryd"))$status, "fortrudt")
  # Uden et ark (importen blev aldrig godkendt) afgør status også.
  expect_identical(tt_koer(tt_base(brud, status = list(status = "fortrudt")), tt_pakke(formaal = "fortryd"))$status, "fortrudt")
  svar <- tt_koer(tt_base(brud, status = list(status = "publiceret", ark_sha256 = tt_ark)), tt_pakke(formaal = "fortryd"))
  expect_identical(tt_kode(svar), "TILLAEG_FORBINDELSE_AFBRUDT"); expect_identical(svar$detalje, "intet er skrevet")
})

# Statusserne i schema.sql (creation_import_status_check).
tt_statusser <- c("forberedt", "delvist skrevet", "skrevet", "publiceret", "skjult igen", "fortrudt")
tt_begge("»intet er skrevet« siges kun, når importen stadig har den status, den skal have før kørslen", {
  brud <- list(list(kald = "commit", tekst = tt_fatal))
  kun_tilbage <- function(foer) tt_pakke(formaal = "fortryd", manifester = list(tt_manifest("import_reverse", "import-reverse:proeve", status_foer = foer)))
  tilfaelde <- c(list(list(tt_faelles, "publiceret", c("forberedt", "delvist skrevet")), list(tt_pakke(formaal = "fortryd"), "fortrudt", "publiceret")),
    lapply(c("delvist skrevet", "skrevet", "skjult igen"), function(foer) list(kun_tilbage(foer), "fortrudt", foer)))
  for (t in tilfaelde) for (status in c(tt_statusser, "helt ny")) {
    svar <- tt_koer(tt_base(brud, status = list(status = status, ark_sha256 = tt_ark)), t[[1L]])
    ventet <- if (status == t[[2L]]) t[[2L]] else if (status %in% t[[3L]]) "TILLAEG_FORBINDELSE_AFBRUDT" else "TILLAEG_STATUS_UKENDT"
    expect_identical(tt_kode(svar), ventet, info = paste(t[[1L]]$formaal, status))
    if (inherits(svar, "condition")) expect_identical(svar$detalje == "intet er skrevet", status %in% t[[3L]])
  }
  # Udgivet med et andet ark, genåbnet til en ny kørsel, eller et svar uden status: ingen af dem siger, hvad der blev af denne kørsel.
  for (s in list(list(status = "publiceret", ark_sha256 = tt_hex("0")), list(status = "publiceret"), list(status = "forberedt", koersel = 2L), list(ark_sha256 = tt_ark)))
    expect_identical(tt_kode(tt_koer(tt_base(brud, status = s))), "TILLAEG_STATUS_UKENDT", info = s$status)
  # Den samme kørsel, som pakken er bygget til.
  koersel <- function(nr) { p <- tt_faelles; p$manifester[[1L]]$koersel <- nr; p }
  expect_identical(tt_kode(tt_koer(tt_base(brud, status = list(status = "forberedt", koersel = 2L)), koersel(2L))), "TILLAEG_FORBINDELSE_AFBRUDT")
  expect_identical(tt_kode(tt_koer(tt_base(brud, status = list(status = "forberedt", koersel = 3L)), koersel(2L))), "TILLAEG_STATUS_UKENDT")
})

test_that("statusserne er dem, schema.sql tillader", {
  sql <- paste(readLines(file.path(tt_mappe, "../../../../schema.sql"), encoding = "UTF-8"), collapse = "\n")
  liste <- regmatches(sql, regexpr("creation_import_status_check\\s+CHECK \\(status IN \\([^)]*\\)", sql))
  expect_setequal(gsub("'", "", regmatches(liste, gregexpr("'[^']+'", liste))[[1L]]), tt_statusser)
})

# En tælling, hvor `efter` lægges til det, der ses efter skrivningen.
tt_taelling <- function(efter) function(args, nr) {
  t <- tt_nul()$anon
  if (nr > 2L) t <- efter(t, args[[3L]])
  tt_set(args[[3L]], t)
}

test_that("vaekst_nulevende: alt andet end den ventede vækst stopper før COMMIT, for hver læser og hver tælling", {
  for (laeser in c("anon", "authenticated")) for (hvem in c("nulevende", "andre")) for (slags in tillaeg_taellinger) for (retning in c(1L, -1L)) {
    base <- tt_base(svar = list(tillaeg_tael = tt_taelling(function(t, rolle) { if (rolle == laeser) t[[hvem]][[slags]] <- retning; t })))
    svar <- tt_koer(base)
    expect_identical(tt_kode(svar), "TILLAEG_VAEKST"); expect_identical(utils::tail(base$kald(), 1L), "rollback")
    expect_identical(svar$detalje, sprintf("%s %s %s: %d, ventet 0", if (laeser == "anon") "anon" else "medlem", hvem, slags, retning))
  }
  # Ventet vækst, der udebliver, stopper også; og den, der passer, går igennem.
  vokser <- tt_pakke(aendr = function(p) { p$forventet_vaekst$anon$andre$fakta <- 2L; p$forventet_vaekst$medlem$andre$fakta <- 3L; p })
  expect_identical(tt_kode(tt_koer(tt_base(), vokser)), "TILLAEG_VAEKST")
  base <- tt_base(svar = list(tillaeg_tael = tt_taelling(function(t, rolle) { t$andre$fakta <- if (rolle == "anon") 2L else 3L; t })))
  svar <- tt_koer(base, vokser); expect_identical(svar$status, "publiceret")
  expect_identical(svar$taelling$medlem$andre$fakta, 3L)
  # Mangler en tælling i svaret, er den ikke nul.
  base <- tt_base(svar = list(tillaeg_tael = tt_taelling(function(t, rolle) { t$andre$kreds <- NULL; t })))
  expect_identical(tt_kode(tt_koer(base)), "TILLAEG_VAEKST")
})

test_that("bytter to personer plads, stopper det, selv om alle antal er uændrede", {
  byt <- function(rolle, synlige) tt_koer(tt_base(svar = list(tillaeg_tael = function(args, nr) tt_set(args[[3L]], synlige = if (nr > 2L && args[[3L]] == rolle) synlige else list(-5, -6)))))
  for (rolle in c("anon", "authenticated")) {
    hvem <- if (rolle == "anon") "anon" else "medlem"
    svar <- byt(rolle, list(-5, -1234567))
    expect_identical(tt_kode(svar), "TILLAEG_VAEKST")
    expect_identical(svar$detalje, sprintf("%s person bliver synlig: -1234567; %s person bliver skjult: -6", hvem, hvem))
    expect_identical(tt_kode(byt(rolle, list(-6, -5))), "publiceret")  # rækkefølgen betyder intet
    expect_match(byt(rolle, as.list(c(-5, -6, 1:23)))$detalje, "19, 20 og 3 til$")
  }
  # Siger svaret ikke, hvem der kan ses, er der intet at sammenligne.
  svar <- tt_koer(tt_base(svar = list(tillaeg_tael = function(args, nr) as.character(jsonlite::toJSON(c(list(rolle = args[[3L]]), tt_nul()$anon), auto_unbox = TRUE)))))
  expect_identical(tt_kode(svar), "TILLAEG_VAEKST")
})

test_that("tællingen kræver, at rollen faktisk skiftede", {
  base <- tt_base(svar = list(tillaeg_tael = function(args, nr) tt_set("postgres")))
  expect_identical(tt_kode(tt_koer(base)), "TILLAEG_TAELLING_ROLLE"); expect_false("tillaeg_samlet" %in% base$kald())
})

test_that("samlede_kald: ét kald pr. manifest med alle elementer i orden, og én kvittering pr. element i samme orden", {
  base <- tt_base(); tt_koer(base)
  samlet <- Filter(function(l) l$kald == "tillaeg_samlet", base$log())
  expect_identical(lapply(samlet, function(l) vapply(l$args[[2L]], `[[`, "", "element_id")),
    list(c("tillaeg:godkendelse:proeve", "tillaeg:person:p1", "tillaeg:accept:a1", "tillaeg:accept:a2"), c("tillaeg:faktum:a1", "tillaeg:vielse:a2")))
  expect_false("tillaeg" %in% base$kald())
  forkerte <- list(kortere = function(d) d[-1L, ], ombyttet = function(d) d[rev(seq_len(nrow(d))), ], tom = function(d) { d$kvittering[[1L]] <- NA; d }, dobbelt = function(d) { d$element[[1L]] <- d$element[[2L]]; d })
  for (navn in names(forkerte)) {
    base <- tt_base(svar = list(tillaeg_samlet = function(args, nr) forkerte[[navn]](data.frame(nr = seq_along(args[[2L]]), element = vapply(args[[2L]], `[[`, "", "element_id"), kvittering = "{\"status\":\"skrevet\"}"))))
    svar <- tt_koer(base); expect_s3_class(svar, "condition"); expect_false("commit" %in% base$kald(), info = navn)
  }
})

test_that("en batch, der var skrevet i forvejen, stopper tillægget", {
  base <- tt_base(svar = list(batch_result = function(...) list(batch_id = tt_batch, status = "finalized", replayed = TRUE, person_id_map = list())))
  expect_identical(tt_kode(tt_koer(base)), "TILLAEG_BATCH_STATUS"); expect_false("commit" %in% base$kald())
})

tt_n <- function(n) {
  a <- sprintf("tillaeg:faktum:a%04d", seq_len(n)); foerste <- a[seq_len(n %/% 2L)]
  list(tt_manifest("tillaeg", "tillaeg:godkendelse:proeve"), tt_manifest("tillaeg", foerste), tt_manifest("tillaeg", c(setdiff(a, foerste)[-1L], "tillaeg:vielse:v1")), tt_manifest("import_activate", "import-activate:proeve"))
}
test_that("for_mange_oplysninger: 801 oplysninger over to manifester stopper, før programmet forbinder; 800 går videre", {
  f <- tt_skriv(manifester = tt_n(801L)); base <- tt_base()
  p <- tt_program(function() koer_tillaeg(tillaeg_laes_pakke(f$sti, f$sha, "apply", "udgiv"), "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_match(p$ud, "^STOP TILLAEG_FOR_MANGE_OPLYSNINGER: 801 oplysninger: "); expect_length(base$kald(), 0L)
  expect_identical(tt_koer(tt_base(), tt_pakke(manifester = tt_n(800L)))$status, "publiceret")
})

test_that("loftet tæller også godser og embeder, og de nye mål kommer før dem", {
  maal <- paste0("tillaeg:nyt_maal:", tt_hex("a")); slut <- tt_manifest("import_activate", "import-activate:proeve")
  pakke <- function(n) list(tt_manifest("tillaeg", "tillaeg:godkendelse:proeve"),
    tt_manifest("tillaeg", c("tillaeg:faktum:a1", maal, sprintf("tillaeg:forhold:f%04d", seq_len(n)))), slut)
  stop <- function(m, aendr = tt_med_forhold()) tryCatch({ tt_pakke(manifester = m, aendr = aendr); "gik igennem" }, error = function(e) e$detalje)
  # Et nyt mål er ikke en oplysning for sig.
  expect_identical(stop(pakke(800L)), "801 oplysninger"); expect_identical(stop(pakke(799L)), "gik igennem")
  expect_identical(stop(list(tt_manifest("tillaeg", c("tillaeg:godkendelse:proeve", "tillaeg:forhold:f1", maal)), slut)), "trinnenes rækkefølge")
  expect_match(stop(pakke(1L), identity), "^skrevne_raekker")
  expect_match(stop(list(tt_manifest("tillaeg", c("tillaeg:godkendelse:proeve", "tillaeg:faktum:a1")), slut)), "^skrevne_raekker")
})

test_that("en halvt skrevet import med forhold kan fortrydes: tællingerne nævner forhold, og rækkerne har intet fast antal", {
  uden <- function(p) { p <- tt_med_forhold()(p); p$skrevne_raekker <- NULL; p }
  for (aendr in list(uden, tt_med_forhold())) expect_no_error(tt_pakke(formaal = "fortryd", aendr = aendr))
  kald <- tt_base(svar = list(tillaeg_tael = function(args, nr) { t <- tt_nul()$anon; for (h in names(t)) t[[h]] <- c(t[[h]], forhold = 0L, godser = 0L, organisationer = 0L); tt_set(args[[3L]], t) }))
  expect_identical(tt_koer(kald, tt_pakke(formaal = "fortryd", aendr = uden))$status, "fortrudt")
})

test_that("en pakke med forhold måler også forhold, godser og organisationer, og afslutningens rækker skal være pakkens", {
  m <- list(tt_manifest("tillaeg", c("tillaeg:godkendelse:proeve", paste0("tillaeg:nyt_maal:", tt_hex("a")), "tillaeg:forhold:f1")), tt_manifest("import_activate", "import-activate:proeve"))
  tael <- function(forhold) function(args, nr) { t <- tt_nul()$anon; for (h in names(t)) t[[h]] <- c(t[[h]], forhold = 0L, godser = 7L, organisationer = 7L)
    if (nr > 2L) { t$andre$forhold <- forhold; t$andre$godser <- 8L }; tt_set(args[[3L]], t) }
  antal <- list(relation = 1L, assertion = 1L, citation = 1L, conclusion = 1L, private.interpretation_promotion = 1L, estate = 1L)
  koer <- function(forhold = 1L, a = antal) {
    base <- tt_base(svar = list(tillaeg_tael = tael(forhold), tillaeg_afslut = function(args, nr) as.character(jsonlite::toJSON(list(antal = a, visning_aendret = list()), auto_unbox = TRUE))))
    svar <- tt_koer(base, tt_pakke(manifester = m, aendr = tt_med_forhold(antal, forhold = 1L, godser = 1L)))
    if (tt_kode(svar) != "publiceret") expect_false("commit" %in% base$kald())
    paste(tt_kode(svar), svar$detalje)
  }
  expect_match(koer(), "^publiceret")
  # Kun en pakke med forhold beder tællingen om de tre ekstra slags.
  for (forhold in c(TRUE, FALSE)) {
    bedt <- character()
    base <- tt_base(svar = list(tillaeg_tael = function(args, nr) { bedt <<- c(bedt, args[[2L]]); (if (forhold) tael(1L) else function(args, nr) tt_set(args[[3L]], tt_nul()$anon))(args, nr) }))
    try(tt_koer(base, if (forhold) tt_pakke(manifester = m, aendr = tt_med_forhold(antal, forhold = 1L, godser = 1L)) else tt_pakke()), silent = TRUE)
    expect_true(length(bedt) > 0L && all(startsWith(bedt, "{\"forhold\":true,") == forhold))
  }
  expect_match(koer(forhold = 2L), "anon andre forhold: 2, ventet 1", fixed = TRUE)
  expect_match(koer(a = replace(antal, "private.interpretation_promotion", list(0L))), "TILLAEG_VAEKST rækker i private.interpretation_promotion: 0, ventet 1", fixed = TRUE)
  expect_match(koer(a = c(antal, organisation = 1L)), "rækker i organisation: 1, ventet 0", fixed = TRUE)
})

test_that("fejlens element vises for forhold og nye mål, når det kun er en nøgle", {
  vist <- function(e) tillaeg_ren_detalje("TILLAEG_FORHOLD_FINDES", paste0("element=", e))$tekst
  for (e in c("tillaeg:forhold:5555aaaa-5555-4555-8555-55555555aaaa", paste0("tillaeg:nyt_maal:", tt_hex("a")))) expect_identical(vist(e), paste0("element=", e))
  for (e in c("tillaeg:forhold:ottilia", "tillaeg:nyt_maal:ottilia", paste0("tillaeg:nyt_maal:", tt_hex("a"), "b"))) expect_identical(vist(e), "")
})

test_that("pakken prøves, før programmet forbinder", {
  u1 <- function(...) tt_manifest("tillaeg", c(...)); u2 <- tt_manifest("import_activate", "import-activate:proeve"); g <- "tillaeg:godkendelse:proeve"
  fremmed <- tt_manifest("tillaeg", g); fremmed$import$id <- "6666aaaa-5555-4555-8555-55555555aaaa"; fremmed$manifest_content_sha256 <- reimport_manifest_content_sha256(fremmed)
  anden_kilde <- u2; anden_kilde$source$id <- 18L; anden_kilde$manifest_content_sha256 <- reimport_manifest_content_sha256(anden_kilde)
  saet <- function(...) { sti <- c(...); function(p) { p[[sti[-length(sti)]]] <- sti[[length(sti)]]; p } }
  tilfaelde <- list(
    "TILLAEG_MANIFEST_SUM: manifest 2" = list(efter = function(m) cat(" ", file = file.path(m, "02.json"), append = TRUE)),
    "TILLAEG_MANIFEST_SUM: manifest 1" = list(efter = function(m) file.remove(file.path(m, "01.json"))),
    "TILLAEG_PAKKE_SUM: " = list(efter = function(m) cat(" ", file = file.path(m, "pakke.json"), append = TRUE)),
    "TILLAEG_PAKKE_UGYLDIG: felter" = list(aendr = function(p) { p$bemaerkning <- "ekstra"; p }),
    "TILLAEG_PAKKE_UGYLDIG: felter" = list(aendr = function(p) { p$maal$steder <- NULL; p }),
    "TILLAEG_PAKKE_UGYLDIG: felter" = list(aendr = function(p) { p$ark_sha256 <- "kort"; p }),
    "TILLAEG_PAKKE_UGYLDIG: manifest 1" = list(aendr = function(p) { p$manifester[[1L]]$sti <- "../01.json"; p }),
    "TILLAEG_PAKKE_MODSTRID: manifest 1: en anden import" = list(manifester = list(fremmed, u2)),
    "TILLAEG_PAKKE_MODSTRID: flere kilder" = list(manifester = list(u1(g), anden_kilde)),
    "TILLAEG_PAKKE_UGYLDIG: manifesternes rækkefølge" = list(manifester = list(u2, u1(g))),
    "TILLAEG_PAKKE_UGYLDIG: manifesternes rækkefølge" = list(manifester = list(u1(g))),
    "TILLAEG_PAKKE_UGYLDIG: manifesternes rækkefølge" = list(manifester = list(u2)),
    "TILLAEG_PAKKE_UGYLDIG: manifesternes rækkefølge" = list(manifester = list(u1(g), tt_manifest("import_hide", "import-hide:proeve"))),
    "TILLAEG_PAKKE_UGYLDIG: trinnenes rækkefølge" = list(manifester = list(u1(g, "tillaeg:faktum:a1", "tillaeg:accept:a1"), u2)),
    "TILLAEG_PAKKE_UGYLDIG: trinnenes rækkefølge" = list(manifester = list(u1("tillaeg:person:p1", "tillaeg:accept:a1"), u2)),
    "TILLAEG_PAKKE_UGYLDIG: trinnenes rækkefølge" = list(manifester = list(u1(g), u1("tillaeg:godkendelse:to"), u2)),
    "TILLAEG_PAKKE_UGYLDIG: trinnenes rækkefølge" = list(manifester = list(u1(g, "tillaeg:andet:a1"), u2)),
    "TILLAEG_PAKKE_UGYLDIG: samme element to gange" = list(manifester = list(u1(g, "tillaeg:accept:a1"), u1("tillaeg:accept:a1"), u2)),
    "TILLAEG_PAKKE_MODSTRID: godkendelsens ark eller tilstand er ikke pakkens" = list(aendr = function(p) { p$ark_sha256 <- tt_hex("0"); p }),
    "TILLAEG_PAKKE_MODSTRID: godkendelsens ark eller tilstand er ikke pakkens" = list(aendr = function(p) { p$tilstand$samlet <- tt_hex("0"); p }),
    "TILLAEG_PAKKE_MODSTRID: godkendelsens ark eller tilstand er ikke pakkens" = list(aendr = function(p) { p["tilstand"] <- list(NULL); p }),
    "REIMPORT_PREVIEW_HASH_INVALID: manifest 1" = list(aendr = function(p) { p$manifester[[1L]]["preview_sha256"] <- list(NULL); p }),
    "TILLAEG_AUTORISATION_MANGLER: manifest 1" = list(autoriseret = FALSE),
    "TILLAEG_VAEKST: pakken venter vækst om nulevende hos gæsten" = list(aendr = function(p) { p$forventet_vaekst$anon$nulevende$billeder <- 1L; p }),
    "TILLAEG_PAKKE_UGYLDIG: forventet_vaekst" = list(aendr = function(p) { p$forventet_vaekst$medlem$andre$kreds <- NULL; p }),
    "TILLAEG_PAKKE_UGYLDIG: forventet_vaekst" = list(aendr = function(p) { p$forventet_vaekst$medlem$andre$kreds <- 1.5; p }))
  for (nr in seq_along(tilfaelde)) {
    f <- do.call(tt_skriv, tilfaelde[[nr]])
    fejl <- tryCatch(tillaeg_laes_pakke(f$sti, f$sha, "apply", "udgiv"), error = identity)
    expect_identical(if (inherits(fejl, "tillaeg_stop")) paste0(conditionMessage(fejl), ": ", fejl$detalje) else class(fejl), names(tilfaelde)[[nr]], info = nr)
  }
  # --fortryd og pakkens formål skal passe sammen, begge veje. En prøvekørsel behøver ingen autorisation.
  f <- tt_skriv(); expect_error(tillaeg_laes_pakke(f$sti, f$sha, "apply", "fortryd"), "TILLAEG_PAKKE_FORMAAL")
  f <- tt_skriv("fortryd"); expect_error(tillaeg_laes_pakke(f$sti, f$sha, "apply", "udgiv"), "TILLAEG_PAKKE_FORMAAL")
  f <- tt_skriv("fortryd", aendr = function(p) { p$tilstand <- list(samlet = tt_hex("f")); p }); expect_error(tillaeg_laes_pakke(f$sti, f$sha, "apply", "fortryd"), "TILLAEG_PAKKE_UGYLDIG")
  f <- tt_skriv("fortryd", manifester = list(tt_manifest("import_reverse", "import-reverse:p"), tt_manifest("import_hide", "import-hide:p"))); expect_error(tillaeg_laes_pakke(f$sti, f$sha, "apply", "fortryd"), "TILLAEG_PAKKE_UGYLDIG")
  expect_length(tt_pakke(mode = "dry-run", autoriseret = FALSE)$manifester, 3L)
})

tt_begge("målets fejl: kun navnet på en af de seks lister vises, aldrig serverens ord efter det eller i stedet for det", {
  for (t in list(list("personer: findes ikke: Ottilia", "STOP TILLAEG_MAAL_UGYLDIG: personer: fejlens tekst"), list("Ottilia: findes ikke: 1712", "STOP TILLAEG_MAAL_UGYLDIG: fejlens tekst"),
                 list("Ottilia Opdigtsen", "STOP TILLAEG_MAAL_UGYLDIG: fejlens tekst"))) {
    p <- tt_program(function() tt_kast(paste0("ERROR:  TILLAEG_MAAL_UGYLDIG\nDETAIL:  ", t[[1L]])))
    expect_true(startsWith(p$ud, t[[2L]]), info = p$ud); expect_no_match(tt_uden_sti(p$ud), "Ottilia|1712|findes"); expect_match(p$gemt, t[[1L]], fixed = TRUE)
  }
})

test_that("fejlfilen skrives kun, når ingen andre kan læse den", {
  # På et drev uden rettigheder bliver filen ikke 600, uanset hvad der bedes om. Så må teksten ikke skrives.
  mappe <- tempfile("fejl-"); dir.create(mappe)
  program <- tillaeg_gem_fejl; environment(program) <- list2env(list(file.create = function(sti) { ok <- base::file.create(sti); Sys.chmod(sti, "644", use_umask = FALSE); ok }), parent = environment(tillaeg_gem_fejl))
  expect_null(program(tt_navn, mappe)); expect_length(unlist(lapply(list.files(mappe, full.names = TRUE), readLines)), 0L)
  sti <- tillaeg_gem_fejl(tt_navn, mappe); expect_identical(as.character(file.info(sti)$mode), "600"); expect_identical(readLines(sti), tt_navn)
})

tt_e <- "tillaeg:faktum:613c6e99-4339-4081-9e4b-0da194e02b3a"
tt_raise <- "\nCONTEXT:  PL/pgSQL function red_apply_reimport_tillaeg(uuid,text,jsonb) line 40 at RAISE"
# Hvert tilfælde er {serverens tekst, udskriftens begyndelse med »stat« for SQLSTATE i de to former, om der skal ligge en fil}.
tt_begge("udskriften bærer kun kode, element og SQLSTATE; teksten står kun i en fil, som kun ejeren kan læse", {
  tilfaelde <- list(
    list(paste0("ERROR:  TILLAEG_TRIN_FEJL\nDETAIL:  element=", tt_e, " sqlstate=23514 regel=fact_ck tabel=public.fact\nHINT:  ", tt_navn, "\nCONTEXT:  ", tt_navn),
         paste0("STOP TILLAEG_TRIN_FEJL: element=", tt_e, " regel=fact_ck tabel=public.fact: SQLSTATE 23514"), TRUE),
    list(paste0("ERROR:  duplicate key value violates unique constraint \"person_navn\"\nDETAIL:  Key (navn)=(", tt_navn, ") already exists."), "STOP TILLAEG_UKENDT_FEJL: SQLSTATE 23505", TRUE),
    list(paste0("ERROR:  noget helt andet om ", tt_navn, ", f. 4. maj 1712"), c("STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt", "STOP TILLAEG_UKENDT_FEJL: SQLSTATE XX000"), TRUE),
    list(paste0("ERROR:  TILLAEG_FAKTUM_MAAL: ", tt_navn), "STOP TILLAEG_FAKTUM_MAAL", TRUE),
    # Et navn, der ligner en kode, står ikke på listen.
    list("ERROR:  TILLAEG_OTTILIA_OPDIGTSEN", c("STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt", "STOP TILLAEG_UKENDT_FEJL: SQLSTATE P0001"), TRUE),
    list("ERROR:  OTTILIA_OPDIGTSEN\nDETAIL:  P7", c("STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt", "STOP TILLAEG_UKENDT_FEJL: SQLSTATE P0001"), TRUE),
    list(paste0("ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  fact, ", tt_navn), "STOP TILLAEG_GRUNDLAG_AENDRET: basen er ændret", TRUE),
    list(paste0("ERROR:  TILLAEG_MAAL_UGYLDIG\nDETAIL:  personer: ", tt_navn), "STOP TILLAEG_MAAL_UGYLDIG: personer", TRUE),
    # En nøgle vises kun i de former, programmet selv danner: et forslag er et uuid, og importens nøgle skal stå i pakken.
    list("ERROR:  TILLAEG_FAKTUM_MAAL\nDETAIL:  element=tillaeg:faktum:ottilia-opdigtsen-1712", "STOP TILLAEG_FAKTUM_MAAL", TRUE),
    list("ERROR:  TILLAEG_FAKTUM_MAAL\nDETAIL:  element=tillaeg:godkendelse:ottilia-opdigtsen", "STOP TILLAEG_FAKTUM_MAAL", TRUE),
    list("ERROR:  TILLAEG_FAKTUM_MAAL\nDETAIL:  element=tillaeg:person:ottilia-opdigtsen-1712", "STOP TILLAEG_FAKTUM_MAAL", TRUE),
    list(paste0("ERROR:  TILLAEG_FAKTUM_MAAL\nDETAIL:  trin=faktum ", tt_navn), "STOP TILLAEG_FAKTUM_MAAL: trin=faktum", TRUE),
    # Kendt kode, og alt, hvad serveren sagde, står allerede på skærmen: hverken »ukendt« eller en fil.
    list("ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  fact, family_member", "STOP TILLAEG_GRUNDLAG_AENDRET: fact, family_member: basen er ændret", FALSE),
    list(paste0("ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  assertion", tt_raise), "STOP TILLAEG_GRUNDLAG_AENDRET: assertion: basen er ændret", FALSE),
    list(paste0("ERROR:  TILLAEG_FAKTUM_MAAL\nDETAIL:  element=", tt_e, tt_raise), paste0("STOP TILLAEG_FAKTUM_MAAL: element=", tt_e), FALSE),
    list(paste0("ERROR:  TILLAEG_TRIN_FEJL\nDETAIL:  element=", tt_e, " sqlstate=22012", tt_raise), paste0("STOP TILLAEG_TRIN_FEJL: element=", tt_e, ": SQLSTATE 22012"), FALSE),
    # Dele af CONTEXT, der citerer en sætning, er skjult, også når resten er kendt.
    list(paste0("ERROR:  TILLAEG_FAKTUM_MAAL", tt_raise, "\nSQL statement \"SELECT '", tt_navn, "'\""), "STOP TILLAEG_FAKTUM_MAAL", TRUE),
    # Flere linjer i selve beskeden: kun den første læses.
    list(paste0("ERROR:  a\nDETAIL: element=", tt_e, " ", tt_navn, "\nERROR: TILLAEG_FAKTUM_MAAL"), c("STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt", "STOP TILLAEG_UKENDT_FEJL: SQLSTATE XX000"), TRUE))
  for (t in tilfaelde) {
    p <- tt_program(function() tt_kast(t[[1L]]))
    ventet <- t[[2L]][[if (length(t[[2L]]) == 1L || tt_form == "1.4") 1L else 2L]]
    expect_identical(p$kode, 1L); expect_true(startsWith(p$ud, ventet), info = p$ud)
    skaerm <- tt_uden_sti(p$ud)
    expect_no_match(skaerm, "Ottilia|Opdigtsen|OTTILIA|ottilia|1712|ERROR|DETAIL|Detail|Context")
    # Enten er der en fil med hele teksten, eller også er der intet skjult.
    if (!t[[3L]]) { expect_length(p$filer, 0L); expect_no_match(p$ud, "ukendt|fejlens tekst"); next }
    expect_length(p$filer, 1L); expect_identical(as.character(file.info(p$filer)$mode), "600"); expect_match(p$ud, p$filer, fixed = TRUE)
    for (linje in strsplit(sub("^ERROR:  ", "", t[[1L]]), "\n")[[1L]]) expect_match(p$gemt, sub("^(DETAIL|HINT|CONTEXT): *", "", linje), fixed = TRUE)
  }
  # En fejl fra programmet selv har ingen skjult tekst og ingen fil. En fejl i R har altid begge dele.
  p <- tt_program(function() stop_tillaeg("TILLAEG_PAKKE_SUM")); expect_identical(p$ud, "STOP TILLAEG_PAKKE_SUM"); expect_length(p$filer, 0L)
  p <- tt_program(function() stop_reimport("REIMPORT_ACTOR_REQUIRED")); expect_identical(p$ud, "STOP REIMPORT_ACTOR_REQUIRED"); expect_length(p$filer, 0L)
  p <- tt_program(function() stop(paste0("lexical error: invalid char in json text. ", tt_navn)))
  expect_match(p$ud, "^STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt: "); expect_no_match(tt_uden_sti(p$ud), "Ottilia"); expect_match(p$gemt, tt_navn, fixed = TRUE)
})

test_that("RPostgres 1.5.0: ingen af felterne, farverne eller punkttegnene når skærmen, og de står alle i filen", {
  for (valg in list(list(cli.num_colors = 256L, cli.unicode = TRUE), list(cli.num_colors = 1L, cli.unicode = FALSE), list(cli.num_colors = 1L, cli.unicode = TRUE))) {
    gammel <- options(valg)
    felter <- stats::setNames(paste0(tt_navn, " ", seq_along(rp150_felter[-1L])), names(rp150_felter)[-1L])
    for (tekst in c("ERROR:  TILLAEG_FAKTUM_MAAL", "ERROR:  TILLAEG_UKENDT")) {
      p <- tt_program(function() rp150_fejl(tekst, c(as.list(felter)), warnings = paste(tt_navn, "advarsel")))
      expect_match(p$ud, if (grepl("MAAL", tekst)) "^STOP TILLAEG_FAKTUM_MAAL: fejlens tekst kan rumme navne" else "^STOP TILLAEG_UKENDT_FEJL: SQLSTATE P0001: fejlens")
      expect_no_match(tt_uden_sti(p$ud), "Ottilia|[\u001b\u2139]"); expect_no_match(p$gemt, "\u001b")
      for (f in c(felter, "advarsel")) expect_match(p$gemt, f, fixed = TRUE)
      # Hvert felt for sig er nok til, at noget er skjult.
      for (f in names(felter)) expect_length(tt_program(function() rp150_fejl("ERROR:  TILLAEG_FAKTUM_MAAL", stats::setNames(list(tt_navn), f)))$filer, 1L)
      expect_length(tt_program(function() rp150_fejl("ERROR:  TILLAEG_FAKTUM_MAAL", warnings = tt_navn))$filer, 1L)
    }
    options(gammel)
  }
})

# Hvad er forbindelsen værd efter fejlen? {tekst eller betingelse, art, kode, SQLSTATE i de to former}.
tt_begge("serverens nej er aldrig en tabt forbindelse, og en tabt forbindelse er aldrig serverens nej", {
  lukket <- "\nserver closed the connection unexpectedly\n\tThis probably means the server terminated abnormally\n\tbefore or while processing the request."
  n <- NULL
  tilfaelde <- list(
    list("Failed to fetch row : ERROR:  TILLAEG_LAAS_OPTAGET\nDETAIL:  P7", "server", "TILLAEG_LAAS_OPTAGET", "55P03", "55P03"),
    list("Failed to fetch row : ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  fact", "server", "TILLAEG_GRUNDLAG_AENDRET", n, n),
    list("ERROR:  KAEDE_LOKAL_KOPI_AFVIST: basen er noget andet", "server", "KAEDE_LOKAL_KOPI_AFVIST", n, n),
    list("Failed to fetch row : ERROR:  division by zero", "server", "TILLAEG_UKENDT_FEJL", "22012", "22012"),
    list("Failed to fetch row : ERROR:  canceling statement due to lock timeout", "server", "TILLAEG_UKENDT_FEJL", "55P03", "55P03"),
    # 57014 er også en 57-kode, men kun kaldet er stoppet; forbindelsen er åben.
    list("Failed to fetch row : ERROR:  canceling statement due to statement timeout", "server", "TILLAEG_UKENDT_FEJL", "57014", "57014", list(sqlstate = "57014")),
    list("Failed to fetch row : ERROR:  canceling statement due to user request", "server", "TILLAEG_UKENDT_FEJL", "57014", "57014", list(sqlstate = "57014")),
    list("Failed to fetch row : ERROR:  deadlock detected", "server", "TILLAEG_UKENDT_FEJL", "40P01", "40P01"),
    # En servers fejl må gerne nævne en forbindelse, en FATAL eller en af lukningens koder.
    list("Failed to fetch row : ERROR:  could not connect to server\nDETAIL:  FATAL:  terminating connection due to administrator command", "server", "TILLAEG_UKENDT_FEJL", n, "XX000"),
    list("Failed to fetch row : ERROR:  connect\nCONTEXT:  PL/pgSQL function f() line 1 at RAISE", "server", "TILLAEG_UKENDT_FEJL", n, "57P01", list(sqlstate = "57P01")),
    list("Failed to fetch row : ERROR:  TILLAEG_TRIN_AFBRUDT", "server", "TILLAEG_TRIN_AFBRUDT", n, "57P01", list(sqlstate = "57P01")),
    list("Failed to fetch row : ERROR:  terminating connection due to administrator command\nCONTEXT:  parallel worker", "server", "TILLAEG_UKENDT_FEJL", "57P01", "57P01"),
    list(paste0("Failed to fetch row : FATAL:  terminating connection due to administrator command", lukket), "tabt", "TILLAEG_UKENDT_FEJL", "57P01", "57P01"),
    list("Failed to fetch row : FATAL:  terminating connection due to administrator command\nCONTEXT:  SQL statement \"SELECT 1\"\nPL/pgSQL function f() line 1 at PERFORM", "tabt",
         "TILLAEG_UKENDT_FEJL", "57P01", "57P01"),
    list("Failed to fetch row : FATAL:  terminating connection due to transaction timeout", "tabt", "TILLAEG_UKENDT_FEJL", "25P04", "25P04"),
    list("Failed to fetch row : FATAL:  terminating connection due to idle-in-transaction timeout", "tabt", "TILLAEG_UKENDT_FEJL", "25P03", "25P03", list(sqlstate = "25P03")),
    list(paste0("Failed to fetch row : FATAL:  the database system is shutting down", lukket), "tabt", "TILLAEG_UKENDT_FEJL", n, "57P03", list(sqlstate = "57P03")),
    list("Failed to fetch row : FATAL:  crash shutdown", "tabt", "TILLAEG_UKENDT_FEJL", n, "57P02", list(sqlstate = "57P02")),
    # libpq's egne fejl: uden SQLSTATE i begge udgaver, og også når serverens sidste ord står inde i teksten.
    list(sub("^\n", "Failed to fetch row : ", lukket), "tabt", "TILLAEG_UKENDT_FEJL", n, n),
    list("Failed to send query : no connection to the server\n", "tabt", "TILLAEG_UKENDT_FEJL", n, n),
    list("Failed to fetch row : SSL SYSCALL error: EOF detected", "tabt", "TILLAEG_UKENDT_FEJL", n, n),
    list("Failed to fetch row : could not receive data from server: Operation timed out", "tabt", "TILLAEG_UKENDT_FEJL", n, n),
    list("Failed to send query : server closed\nFATAL:  terminating connection due to transaction timeout", "tabt", "TILLAEG_UKENDT_FEJL", "25P04", "25P04"),
    list("Lost connection to database", "tabt", "TILLAEG_UKENDT_FEJL", n, n))
  for (t in tilfaelde) {
    fejl <- tillaeg_laes_fejl(tryCatch(tt_kast(t[[1L]], if (length(t) > 5L) t[[6L]] else list()), error = identity))
    expect_identical(fejl[c("art", "kode")], list(art = t[[2L]], kode = t[[3L]]), info = t[[1L]])
    expect_identical(fejl$sqlstate, t[[if (tt_form == "1.4") 4L else 5L]], info = t[[1L]])
  }
})

test_that("de fejl, der ser ens ud i alle udgaver: forbindelsen, programmets egne stop, tastaturet og R", {
  tilfaelde <- list(
    list("connection to server on socket \"/x/.s.PGSQL.5432\" failed: FATAL:  database \"x\" does not exist", "tabt", "TILLAEG_UKENDT_FEJL"),
    list("connection to server at \"db.eksempel.dk\" failed: Connection refused", "tabt", "TILLAEG_UKENDT_FEJL"), list("could not connect to server: No such file or directory", "tabt", "TILLAEG_UKENDT_FEJL"),
    list("REIMPORT_BATCH_RESULT_INVALID", "program", "REIMPORT_BATCH_RESULT_INVALID"), list("REIMPORT_BATCH_RESULT_INVALID: kvitteringen", "program", "REIMPORT_BATCH_RESULT_INVALID"),
    list("Interrupted.", "afbrudt", "TILLAEG_AFBRUDT"), list("subscript out of bounds", "andet", "TILLAEG_UKENDT_FEJL"), list("", "andet", "TILLAEG_UKENDT_FEJL"))
  for (t in tilfaelde) expect_identical(tillaeg_laes_fejl(simpleError(t[[1L]]))[c("art", "kode")], list(art = t[[2L]], kode = t[[3L]]), info = t[[1L]])
  # Klassen er nok: fra 1.5.0 er enhver RPostgres_error uden SQLSTATE libpq's egen, også med ord, ingen har set før.
  expect_identical(tillaeg_laes_fejl(tryCatch(rp150_signal("x", "helt nye ord fra libpq"), error = identity))$art, "tabt")
  afbrudt <- tryCatch(rp150_signal("Interrupted.", "Interrupted."), error = identity); expect_identical(tillaeg_laes_fejl(afbrudt)$art, "afbrudt")
})

test_that("kun ét sted læser en fejls tekst", {
  # tillaeg_laes_fejl må kende programmets egen betingelse, hvis besked er koden.
  linjer <- readLines(file.path(tt_mappe, "apply_tillaeg.R"), encoding = "UTF-8")
  linjer <- linjer[!grepl("^\\s*#", linjer)]
  expect_length(grep("conditionMessage(", linjer, fixed = TRUE), 2L)
  led <- paste(deparse(tillaeg_led), collapse = "\n"); laes <- paste(deparse(tillaeg_laes_fejl), collapse = "\n")
  expect_match(led, "conditionMessage(betingelse)", fixed = TRUE); expect_match(laes, "conditionMessage(betingelse)", fixed = TRUE)
  expect_length(grep("geterrmessage|\\$message", linjer), 0L)
})

test_that("koderne: listen er præcis koderne i schema.sql og programmet, og hver forklaring står på den", {
  rod <- normalizePath(file.path(tt_mappe, "../../../.."))
  expect_identical(tillaeg_koder, tillaeg_dan_koder(rod), info = "kør: Rscript .claude/skills/daa-extract/scripts/byg_tillaeg_koder.R")
  expect_identical(setdiff(names(tillaeg_forklaring), tillaeg_koder), character())
  # Koder, der kun findes i en variabel i schema.sql, er med; et navn, der ligner en kode, er ikke.
  expect_true(all(c("TILLAEG_LAAS_OPTAGET", "TILLAEG_TRIN_AFBRUDT", "TILLAEG_KONKLUSION_FREMMED", "KAEDE_LOKAL_KOPI_AFVIST", "REIMPORT_ACTOR_TVETYDIG") %in% tillaeg_koder))
  expect_null(tillaeg_kode("TILLAEG_OTTILIA_OPDIGTSEN")); expect_null(tillaeg_kode("TILLAEG_LAAS_OPTAGET_X")); expect_null(tillaeg_kode("TILLAEG_LAAS_OPTAGETx"))
  for (kode in c("TILLAEG_VAEKST", "IMPORT_FORTRYD_AFVIGELSE", "TILLAEG_FORTRYD_MAAL_MANGLER", "TILLAEG_AFBRUDT", "TILLAEG_STATUS_UKENDT", "TILLAEG_FORBINDELSE_SKIFTET")) expect_true(nzchar(tillaeg_forklaring[[kode]]))
  expect_match(tillaeg_forklaring[["TILLAEG_VAEKST"]], "arket eller forslagene kan være forældede.*lav et nyt ark")
})

tt_begge("rammer ROLLBACK ikke den gamle forbindelse, var den tabt: status slås op, og serverens egen kode bliver stående", {
  fejl <- list(list(kald = "commit", tekst = "Failed to fetch row : ERROR:  TILLAEG_FAKTUM_MAAL"), list(kald = "rollback", tekst = "TILLAEG_FORBINDELSE_SKIFTET"))
  base <- tt_base(fejl, status = list(status = "delvist skrevet")); svar <- tt_koer(base)
  expect_identical(tt_kode(svar), "TILLAEG_FAKTUM_MAAL"); expect_identical(svar$detalje, "intet er skrevet")
  expect_identical(utils::tail(base$kald(1L), 3L), c("commit", "rollback", "luk")); expect_identical(base$kald(2L), c("connect", "tillaeg_aktoer", "tillaeg_status", "luk"))
  expect_identical(tt_koer(tt_base(fejl))$status, "publiceret")
  # Virker ROLLBACK, er svaret serverens, og der er intet at slå op.
  base <- tt_base(fejl[1L]); expect_identical(tt_kode(tt_koer(base)), "TILLAEG_FAKTUM_MAAL"); expect_identical(base$forbindelser(), 1L)
})

test_that("gatewayen: et tillægs COMMIT og ROLLBACK rammer kun den serverproces, transaktionen begyndte i", {
  proces <- 1L; kaldt <- character()
  noter <- function(navn, svar = TRUE) function(...) { kaldt <<- c(kaldt, navn); svar }
  testthat::local_mocked_bindings(dbBegin = noter("BEGIN"), dbCommit = noter("COMMIT"), dbRollback = noter("ROLLBACK"), dbDisconnect = noter("luk"),
    dbGetInfo = function(...) list(pid = proces), dbGetQuery = noter("spørg", data.frame(svar = "11111111-1111-4111-8111-111111111111", id = "11111111-1111-4111-8111-111111111111")), .package = "DBI")
  ny <- function(tillaeg) { g <- new_reimport_dbi_gateway(function() "forbindelse"); g$call("connect"); if (tillaeg) g$call("tillaeg_aktoer"); g$call("begin"); g }
  for (slut in c("commit", "rollback")) {
    proces <- 1L; kaldt <- character(); g <- ny(TRUE); g$call(slut); expect_identical(utils::tail(kaldt, 2L), c(toupper(slut), "luk"))
    proces <- 1L; kaldt <- character(); g <- ny(TRUE); proces <- 2L
    expect_error(g$call(slut), "TILLAEG_FORBINDELSE_SKIFTET"); expect_false(toupper(slut) %in% kaldt)
    # Den almindelige importvej er uændret.
    proces <- 1L; kaldt <- character(); g <- ny(FALSE); proces <- 2L; g$call(slut); expect_true(toupper(slut) %in% kaldt)
  }
})

test_that("R's egne advarsler, beskeder og fejl i fejlhåndteringen lækker intet, og kan filen ikke skrives, står det dér", {
  # testthat fanger selv advarsler og beskeder, så de samles her: intet må nå ud af programmet. RPostgres sender også serverens NOTICE og WARNING den vej.
  sluppet <- character()
  gem <- function(b) { sluppet <<- c(sluppet, conditionMessage(b)); tryInvokeRestart("muffleWarning"); tryInvokeRestart("muffleMessage") }
  p <- withCallingHandlers(tt_program(function() { warning(tt_navn); message(tt_navn); as.integer(tt_navn); list(status = "prøvet") }), warning = gem, message = gem)
  expect_identical(p$kode, 0L); expect_identical(sluppet, character()); expect_no_match(p$ud, "Ottilia")
  p <- tt_program(function() stop(tt_navn), mappe = file.path(tempdir(), "findes-ikke"))
  expect_match(p$ud, "^STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt: fejlens tekst kunne ikke gemmes$")
  # Svaret selv: en tekst eller en nøgle fra basen, der ikke er et tabelnavn, id eller en sum, vises ikke.
  p <- tt_program(function() list(status = "prøvet", antal = stats::setNames(list(2L, "Ottilia Opdigtsen"), c("private.interpretation", tt_navn)), sum = tt_hex("a")))
  expect_no_match(p$ud, "Ottilia"); expect_match(p$ud, "\"private.interpretation\": 2"); expect_match(p$ud, tt_hex("a"))
})

test_that("--lokal-kopi afviser alt andet end en lokal socket, før programmet forbinder", {
  miljoe <- function(...) { v <- c(PGHOST = "/tmp/klynge", ...); function(navn) if (navn %in% names(v)) v[[utils::tail(which(names(v) == navn), 1L)]] else "" }
  maal <- list(base = "x", base_oid = "1", system_identifier = "1")
  for (v in list(c(PGHOST = ""), c(PGHOST = "localhost"), c(PGHOST = "127.0.0.1"), c(PGHOST = "db.eksempel.dk"), c(PGHOST = "/tmp/a,db.eksempel.dk"), c(PGHOST = "db.eksempel.dk,/tmp/a"),
                 c(PGHOSTADDR = "192.0.2.1"), c(PGSERVICE = "prod"), c(PGSERVICEFILE = "/tmp/f")))
    expect_error(tillaeg_forbindelse(tt_mappe, maal, TRUE, do.call(miljoe, as.list(v))), "TILLAEG_LOKAL_KOPI_KRAEVER_SOCKET", info = paste(names(v), v))
  expect_type(tillaeg_forbindelse(tt_mappe, maal, TRUE, miljoe()), "closure")
  expect_type(tillaeg_forbindelse(tt_mappe, maal, FALSE, miljoe(PGHOST = "db.eksempel.dk")), "closure")
})

test_that("kommandolinjen: målet er altid påkrævet, flagene er udtømmende, og en ødelagt fil citeres aldrig", {
  f <- tt_skriv(); maal <- file.path(dirname(f$sti), "maal.json"); writeLines("{\"base\":\"x\",\"base_oid\":\"1\",\"system_identifier\":\"1\"}", maal)
  program <- function(args) {
    ud <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("--no-environ", shQuote(file.path(tt_mappe, "apply_reimport.R")), shQuote(args)), stdout = TRUE, stderr = TRUE,
      env = "PGHOST=/findes/ikke"))
    list(ud = paste(ud, collapse = "\n"), kode = attr(ud, "status"))
  }
  fuldt <- c("--tillaeg", f$sti, "--pakke-sha256", f$sha, "--apply", "--forventet-maal", maal, "--lokal-kopi")
  forkert <- list(fuldt[-(6:7)], fuldt[-5L], c(fuldt, "--dry-run"), c(fuldt, "--ukendt"), c(fuldt, "--apply"), fuldt[-(3:4)], fuldt[-2L], c(fuldt, "ekstra"), c(fuldt, "--manifest", "x"))
  for (args in forkert) { p <- program(args); expect_identical(p$kode, 1L); expect_match(p$ud, "^STOP REIMPORT_CLI_INVALID: ", info = paste(args, collapse = " ")) }
  p <- program(sub(maal, file.path(dirname(maal), "nej.json"), fuldt, fixed = TRUE)); expect_match(p$ud, "^STOP REIMPORT_CLI_INVALID: --forventet-maal er ikke en fil")
  # Alt er i orden, men der er ingen server: først nu forbinder programmet.
  p <- program(fuldt); expect_match(p$ud, "FORSØG 1 af 3\nSTOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet"); expect_identical(p$kode, 1L)
  writeLines(paste0("{\"navn\": ", tt_navn, "}"), maal); p <- program(fuldt)
  expect_match(p$ud, "^STOP TILLAEG_UKENDT_FEJL"); expect_no_match(p$ud, "Ottilia")
  # Pakkens egen fil er ødelagt, men har den oplyste sum.
  writeLines("{\"base\":\"x\",\"base_oid\":\"1\",\"system_identifier\":\"1\"}", maal); writeLines(paste0("{\"navn\": ", tt_navn, "}"), f$sti)
  fuldt[[4L]] <- digest::digest(file = f$sti, algo = "sha256"); p <- program(fuldt); expect_match(p$ud, "^STOP TILLAEG_UKENDT_FEJL"); expect_no_match(p$ud, "Ottilia")
})

test_that("de korte parametre sættes ind i ét gennemløb og bliver citeret", {
  citer <- function(v) paste0("'", gsub("'", "''", v), "'")
  expect_identical(reimport_indsat("SELECT f($1,$2::jsonb,$1,$3)", list("a$2'b", "{\"x\":\"$1\"}", NA_character_), citer), "SELECT f('a$2''b','{\"x\":\"$1\"}'::jsonb,'a$2''b',NULL)")
  expect_identical(reimport_indsat("SELECT 1", list(), citer), "SELECT 1")
  elleve <- as.list(letters[1:11]); expect_identical(reimport_indsat(paste0("$", 1:11, collapse = ","), elleve, citer), paste0("'", letters[1:11], "'", collapse = ","))
  expect_error(reimport_indsat("SELECT $1", list("a", "b"), citer))
})

# --- nye personer (planens opgave 11) --------------------------------------------------------------------------------

tt_nye_elementer <- c("tillaeg:godkendelse:proeve", "tillaeg:ny_person:p4", "tillaeg:ny_person:p5", "tillaeg:accept:a1", "tillaeg:ny_familie:p4")
tt_nye_manifester <- function() list(tt_manifest("tillaeg", tt_nye_elementer), tt_manifest("tillaeg", c("tillaeg:nyt_barn:p5", "tillaeg:faktum:a1")),
  tt_manifest("import_activate", "import-activate:proeve"))
tt_nulslags <- function(...) { v <- list(...); t <- tt_nul()$anon; for (s in names(v)) t$andre[[s]] <- v[[s]]; t }
# Arkets kort: en kendt familie (-11) får et nyt barn, og p4 får en ny familie.
tt_virkning_grundlag <- function() list(beregnet = tt_nul()$anon, familier = list(list(familie = list(family_id = -11L), beregnet = tt_nul()$anon),
  list(familie = list(persona_key = "p4"), beregnet = tt_nul()$anon)))
tt_nye_pakke <- function(..., aendr = identity, mode = "apply") tt_pakke(manifester = tt_nye_manifester(), mode = mode, ...,
  aendr = function(p) { p$nye_virkning <- tt_virkning_grundlag(); aendr(p) })
tt_kvitteringer <- function(uden = character()) function(args, nr) {
  e <- vapply(args[[2L]], `[[`, "", "element_id")
  k <- vapply(e, function(x) as.character(jsonlite::toJSON(c(list(status = "skrevet"),
    if (startsWith(x, "tillaeg:ny_person:") && !x %in% uden) list(person_id = if (endsWith(x, "p4")) 901L else 902L),
    if (startsWith(x, "tillaeg:ny_familie:") && !x %in% uden) list(family_id = 801L)), auto_unbox = TRUE)), "")
  data.frame(nr = seq_along(e), element = e, kvittering = unname(k))
}
# Basen for en kørsel med nye: `synlig` er det antal rækker om de nye, læseren finder; `foer` og `efter` er tællingens svar (efter pr. læser).
tt_nye_base <- function(synlig = function(rolle) 0L, foer = list(), efter = list(), kvitteringer = tt_kvitteringer(), set = 2L, ...) {
  taelling <- 0L
  tt_base(svar = list(tillaeg_grundlag = function(args, nr) if (grepl("'set'", args[[1L]], fixed = TRUE)) sub("^\\{", sprintf('{"set":%d,', set), args[[2L]]) else "{}",
    tillaeg_samlet = kvitteringer, tillaeg_tael = function(args, nr) {
    rolle <- args[[3L]]
    if (grepl("'led',", args[[1L]], fixed = TRUE)) return(as.character(jsonlite::toJSON(list(rolle = rolle, synlige = synlig(rolle)), auto_unbox = TRUE)))
    taelling <<- taelling + 1L
    d <- if (taelling > 2L) efter else foer
    as.character(jsonlite::toJSON(c(list(rolle = rolle), tt_nul()$anon, list(synlige = list(-5, -6)), if (length(d)) list(familie = d)), auto_unbox = TRUE))
  }), ...)
}

test_that("trinnene er serverens, i serverens rækkefølge", {
  sql <- paste(readLines(file.path(tt_mappe, "../../../../schema.sql"), encoding = "UTF-8"), collapse = "\n")
  blok <- utils::tail(strsplit(sql, "CREATE OR REPLACE FUNCTION private.tillaeg_trin()", fixed = TRUE)[[1L]], 1L)
  blok <- sub("\\$tillaeg_trin\\$;.*", "", blok)
  fundet <- regmatches(blok, gregexpr("\\('[a-z_]+',[0-9]+,", blok))[[1L]]
  expect_identical(tillaeg_trin, sub("^\\('([a-z_]+)'.*", "\\1", fundet))
})

test_that("trin uden payload sendes som et tomt objekt, ikke en tom liste", {
  o <- list(element_id = "tillaeg:ny_person:p4", dependency_class = "tillaeg", element_key = "tillaeg:0")
  expect_identical(as.character(jsonlite::toJSON(reimport_operation_payload(o), auto_unbox = TRUE)), "{}")
})

test_that("de nyes egen vækst er 0 for gæst og medlem, prøvet med kvitteringernes id'er før gemningen", {
  base <- tt_nye_base()
  svar <- tt_koer(base, tt_nye_pakke())
  expect_identical(tt_kode(svar), "publiceret")
  proev <- Filter(function(l) l$kald == "tillaeg_tael" && grepl("'led',", l$args[[1L]], fixed = TRUE), base$log())
  expect_identical(vapply(proev, function(l) l$args[[3L]], ""), c("anon", "authenticated"))
  grundlag <- Filter(function(l) l$kald == "tillaeg_grundlag", base$log())[[2L]]$args[[2L]]
  expect_identical(jsonlite::fromJSON(as.character(grundlag))[c("personer", "familier")], list(personer = c(901L, 902L), familier = 801L))
  kald <- base$kald()
  expect_lt(max(which(kald == "tillaeg_tael")), match("commit", kald))
  # En synlig række ruller tilbage, også når pakken venter netop den vækst.
  for (laeser in c("anon", "authenticated")) {
    base <- tt_nye_base(synlig = function(rolle) as.integer(rolle == laeser))
    svar <- tt_koer(base, tt_nye_pakke(aendr = function(p) { p$forventet_vaekst$anon$andre$personer <- 1L; p$forventet_vaekst$medlem$andre$personer <- 1L; p }))
    expect_identical(tt_kode(svar), "TILLAEG_NY_SYNLIG"); expect_false("commit" %in% base$kald()); expect_false("tillaeg_afslut" %in% base$kald())
  }
  # Ser programmets egen rolle ikke de nye, er prøven intet værd.
  base <- tt_nye_base(set = 1L)
  expect_identical(tt_kode(tt_koer(base, tt_nye_pakke())), "TILLAEG_NY_IKKE_OPRETTET"); expect_false("commit" %in% base$kald())
  # Uden et id for hver ny kan intet prøves.
  base <- tt_nye_base(kvitteringer = tt_kvitteringer("tillaeg:ny_person:p5"))
  expect_identical(tt_kode(tt_koer(base, tt_nye_pakke())), "TILLAEG_NY_IKKE_OPRETTET"); expect_false("commit" %in% base$kald())
  # Uden nye køres prøven ikke, og der tælles som før.
  base <- tt_base(); tt_koer(base)
  expect_false(any(vapply(Filter(function(l) l$kald == "tillaeg_tael", base$log()), function(l) grepl("'led',", l$args[[1L]], fixed = TRUE), TRUE)))
  expect_identical(sum(base$kald() == "tillaeg_grundlag"), 2L)
  # Med nye tælles der efter med grundlaget fra før; det andet kald er de nyes eget.
  base <- tt_nye_base(); tt_koer(base, tt_nye_pakke())
  expect_identical(sum(base$kald() == "tillaeg_grundlag"), 2L)
})

tt_fam <- function(familie, ...) { v <- list(...); stats::setNames(list(list(nulevende = stats::setNames(list(), character()), andre = v)), familie) }

test_that("virkningen måles familie for familie, altid med ROLLBACK", {
  # Den kendte familie mister en citation, den nye får sin familierække og den kendtes række.
  foer <- tt_fam("-11", citationer = 2L)
  efter <- c(tt_fam("-11", citationer = 1L), tt_fam("801", familier = 1L, medlemsraekker = 1L))
  tael <- 0L
  base <- tt_nye_base(foer = foer, efter = efter)
  svar <- tt_koer(base, tt_nye_pakke(mode = "maal"), "maal")
  # Totalerne er nul i attrappen, så familiernes tal går ikke op med dem: det stopper.
  expect_identical(tt_kode(svar), "TILLAEG_VIRKNING_UFORKLARET"); expect_false("commit" %in% base$kald()); expect_true("rollback" %in% base$kald())
  total_efter <- function(rolle) tt_nulslags(citationer = -1L, familier = 1L, medlemsraekker = 1L)
  nr <- 0L
  base <- tt_base(svar = list(tillaeg_grundlag = function(args, n) if (grepl("'set'", args[[1L]], fixed = TRUE)) '{"set":2}' else "{}",
    tillaeg_samlet = tt_kvitteringer(), tillaeg_tael = function(args, n) {
    rolle <- args[[3L]]
    if (grepl("'led',", args[[1L]], fixed = TRUE)) return(as.character(jsonlite::toJSON(list(rolle = rolle, synlige = 0L), auto_unbox = TRUE)))
    nr <<- nr + 1L
    as.character(jsonlite::toJSON(c(list(rolle = rolle), if (nr > 2L) total_efter(rolle) else tt_nul()$anon, list(synlige = list(-5, -6), familie = if (nr > 2L) efter else foer)), auto_unbox = TRUE))
  }))
  svar <- tt_koer(base, tt_nye_pakke(mode = "maal"), "maal")
  expect_identical(tt_kode(svar), "målt"); expect_false("commit" %in% base$kald()); expect_identical(utils::tail(base$kald(), 1L), "rollback")
  expect_identical(svar$virkning, list(
    list(familie = list(family_id = -11L), anon = list(nulevende = stats::setNames(list(), character()), andre = list(citationer = -1L)),
         medlem = list(nulevende = stats::setNames(list(), character()), andre = list(citationer = -1L))),
    list(familie = list(persona_key = "p4"), anon = list(nulevende = stats::setNames(list(), character()), andre = list(familier = 1L, medlemsraekker = 1L)),
         medlem = list(nulevende = stats::setNames(list(), character()), andre = list(familier = 1L, medlemsraekker = 1L)))))
  p <- tt_program(function() svar)
  expect_match(p$ud, "\"persona_key\": \"p4\""); expect_match(p$ud, "\"citationer\": -1")
})

test_that("maal: en kendt familie kan kun lukke, og kun det, kortene forklarer, må måles", {
  regel <- function(...) tryCatch({ tillaeg_kraev_virkning(...); "ok" }, error = function(e) conditionMessage(e))
  rk <- function(familie, ...) list(list(familie = familie, anon = list(nulevende = list(), andre = list(...)), medlem = list(nulevende = list(), andre = list(...))))
  kendte <- list(list(family_id = -11L), list(persona_key = "p4"))
  expect_identical(regel(rk(list(family_id = -11L), citationer = -1L), kendte, 1L), "ok")
  expect_identical(regel(rk(list(family_id = -11L), citationer = 1L), kendte, 1L), "TILLAEG_VIRKNING_UFORKLARET")
  expect_identical(regel(rk(list(persona_key = "p4"), familier = 1L, kreds = 1L, slaegt_familier = 1L), kendte, 1L), "ok")
  for (forkert in list(list(familier = 2L), list(personer = 1L), list(fakta = 1L), list(medlemsraekker = 2L), list(familier = -1L)))
    expect_identical(regel(list(list(familie = list(persona_key = "p4"), anon = list(nulevende = list(), andre = forkert), medlem = list(nulevende = list(), andre = list()))), kendte, 1L),
                     "TILLAEG_VIRKNING_UFORKLARET")
  # Fortrydelsen spejlvender: den kendte åbner, og en fjernet ny familie forsvinder.
  expect_identical(regel(rk(list(family_id = -11L), citationer = 1L), kendte, -1L), "ok")
  # En fjernet ny familie nævnes på sit id og står blandt de andre, ligesom da den kom.
  fjernet <- function(nul, andre) list(list(familie = list(family_id = 801L), anon = list(nulevende = nul, andre = andre), medlem = list(nulevende = nul, andre = andre)))
  expect_identical(regel(fjernet(list(), list(familier = -1L, medlemsraekker = -1L)), kendte, -1L), "ok")
  expect_identical(regel(fjernet(list(familier = -1L, personer = -1L), list()), kendte, -1L), "TILLAEG_VIRKNING_UFORKLARET")
  expect_identical(regel(rk(list(family_id = 801L), familier = 1L), kendte, -1L), "TILLAEG_VIRKNING_UFORKLARET")
})

test_that("--maal-virkning kræver --lokal-kopi, før pakken læses", {
  ud <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("--no-environ", shQuote(file.path(tt_mappe, "apply_reimport.R")),
    shQuote(c("--tillaeg", "/findes/ikke.json", "--pakke-sha256", tt_ark, "--maal-virkning", "--forventet-maal", "/findes/ikke"))), stdout = TRUE, stderr = TRUE, env = "PGHOST=/findes/ikke"))
  expect_identical(attr(ud, "status"), 1L)
  expect_match(paste(ud, collapse = "\n"), "^STOP TILLAEG_VIRKNING_KRAEVER_KOPI: ")
})

test_that("elementet for et nyt trin vises kun, når pakken har det", {
  d <- tillaeg_ren_detalje("TILLAEG_NY_UFAERDIG", "element=tillaeg:ny_person:p4", c("tillaeg:ny_person:p4"))
  expect_identical(d$tekst, "element=tillaeg:ny_person:p4")
  expect_identical(tillaeg_ren_detalje("TILLAEG_NY_UFAERDIG", "element=tillaeg:ny_person:ottilia", c("tillaeg:ny_person:p4"))$tekst, "")
  expect_identical(tillaeg_ren_detalje("TILLAEG_NY_BAAND_UMULIGT", "element=tillaeg:nyt_barn:p5", "tillaeg:nyt_barn:p5")$tekst, "element=tillaeg:nyt_barn:p5")
})

test_that("fortrydelsens afvigelser vises som art, tabel og nøgle og intet andet", {
  detalje <- as.character(jsonlite::toJSON(list(list(art = "INDHOLD_AENDRET", tabel = "family_member", pk = list(family_id = 801L, person_id = 901L, rolle = "barn")),
    list(art = "INDGAAENDE_FK", fra_tabel = "public.bookmark", fra_pk = list(user_id = "11000000-0000-0000-0000-00000000ca02", person_id = 901L)),
    list(art = "VINDUE_LUKKET", grund = tt_navn), list(art = tt_navn, tabel = tt_navn, pk = list(navn = tt_navn))), auto_unbox = TRUE))
  d <- tillaeg_ren_detalje("IMPORT_FORTRYD_AFVIGELSE", detalje)
  expect_no_match(d$tekst, "Ottilia")
  expect_match(d$tekst, "INDHOLD_AENDRET family_member family_id=801 person_id=901 rolle=barn", fixed = TRUE)
  expect_match(d$tekst, "INDGAAENDE_FK public.bookmark user_id=11000000-0000-0000-0000-00000000ca02 person_id=901", fixed = TRUE)
  expect_true(d$rest)
})
