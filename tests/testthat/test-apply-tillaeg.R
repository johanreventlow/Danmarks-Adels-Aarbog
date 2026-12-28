# #883 opgave 11a: programmet, der udgiver og fortryder et tillæg. Basen er en attrap her; tests/sql/test-tillaeg-program.sh kører programmet mod en rigtig base.
# Alle navne, datoer og summer er opdigtede.
library(testthat)
tt_mappe <- file.path(normalizePath(file.path(getwd(), "../.."), mustWork = TRUE), ".claude/skills/daa-extract/scripts")
source(file.path(tt_mappe, "apply_reimport_helpers.R"), local = TRUE)
source(file.path(tt_mappe, "apply_tillaeg.R"), local = TRUE)

tt_hex <- function(tegn) paste(rep(tegn, 64L), collapse = "")
tt_import <- "5555aaaa-5555-4555-8555-55555555aaaa"
tt_ark <- tt_hex("e")
tt_navn <- "Ottilia Opdigtsen"
tt_batch <- "33333333-3333-4333-8333-333333333333"
tt_auth <- "22222222-2222-4222-8222-222222222222"

tt_manifest <- function(klasse, elementer, profil = "proeve-a") {
  m <- list(source = list(id = 17L, profile_id = profil, profile_sha256 = tt_hex("b")),
    expected_counts = c(list(source_evidence = 0L, person_creates = 0L, canonical_delta = 0L), stats::setNames(list(length(elementer)), klasse)),
    operations = lapply(elementer, function(e) {
      o <- list(element_id = e, dependency_class = klasse, element_key = paste0(klasse, ":", digest::digest(e, algo = "sha256", serialize = FALSE)))
      if (startsWith(e, "tillaeg:godkendelse:")) o <- c(o, list(ark_sha256 = tt_ark, tilstand_sha256 = tt_hex("f")))
      o
    }), import = list(id = tt_import, package_sha256 = tt_hex("9")))
  m$manifest_content_sha256 <- reimport_manifest_content_sha256(m)
  m
}

tt_nul <- function() lapply(c(anon = 1, medlem = 1), function(l) lapply(c(nulevende = 1, andre = 1), function(h) as.list(stats::setNames(rep(0L, length(tillaeg_taellinger)), tillaeg_taellinger))))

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
        stop(f$tekst, call. = FALSE)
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
        tillaeg_tael = as.character(jsonlite::toJSON(c(list(rolle = args[[3L]]), tt_nul()$anon), auto_unbox = TRUE)),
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

tt_efter_start <- c("begin", "tillaeg_start", "tillaeg_laas", "tillaeg_grundlag", "tillaeg_tael", "tillaeg_tael")

test_that("rækkefølgen: låsekaldet er første kald efter tidsgrænsen, alt sker i én transaktion, og batchene er U1, »skrevet« og U2", {
  base <- tt_base(); svar <- tt_koer(base)
  expect_identical(svar$status, "publiceret")
  kald <- base$kald()
  expect_identical(kald[1:8], c("connect", "tillaeg_aktoer", tt_efter_start))
  expect_identical(kald[9:16], c("advisory_lock", "preflight", "authorize", "preflight_authorization", "begin_import_batch", "batch_result", "tillaeg_samlet", "finalize_import_batch"))
  expect_identical(kald[kald %in% c("begin", "commit", "rollback", "tillaeg_laas", "tillaeg_samlet", "tillaeg_skrevet", "begin_import_overgang", "import_activate", "tillaeg_tael", "tillaeg_afslut", "luk")],
    c("begin", "tillaeg_laas", "tillaeg_tael", "tillaeg_tael", "tillaeg_samlet", "tillaeg_samlet", "tillaeg_skrevet", "begin_import_overgang", "import_activate", "tillaeg_tael", "tillaeg_tael", "tillaeg_afslut", "commit"))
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

test_that("laas_nye_forsoeg: optaget to gange og så fri giver tre hele forsøg med hver sin forbindelse og 5 sekunder imellem", {
  base <- tt_base(list(list(kald = "tillaeg_laas", forbindelse = 1:2, tekst = tt_optaget)))
  svar <- tt_koer(base)
  expect_identical(svar$status, "publiceret"); expect_identical(svar$forsoeg, 3L)
  expect_identical(base$sover(), c(5, 5))
  for (f in 1:2) expect_identical(base$kald(f), c("connect", "tillaeg_aktoer", "begin", "tillaeg_start", "tillaeg_laas", "rollback"))
  expect_identical(sum(base$kald(3L) == "commit"), 1L)
  expect_identical(grep("^FORSØG", base$ud(), value = TRUE), paste("FORSØG", 1:3, "af 3"))
  expect_length(grep("^OPTAGET P7: intet er skrevet; prøver igen om 5 sekunder$", base$ud()), 2L)
})

test_that("laas_nye_forsoeg: optaget hele vejen stopper efter tre forsøg med koden, låsen og ingen skrivning", {
  base <- tt_base(list(list(kald = "tillaeg_laas", forbindelse = 1:9, tekst = tt_optaget)))
  p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_identical(p$kode, 1L); expect_match(p$ud, "^STOP TILLAEG_LAAS_OPTAGET: P7: SQLSTATE 55P03: ")
  expect_identical(base$forbindelser(), 3L); expect_identical(base$sover(), c(5, 5))
  expect_false(any(c("tillaeg_samlet", "commit", "tillaeg_status") %in% base$kald()))
})

test_that("laas_nye_forsoeg: ændret grundlag og en optaget lås i et senere trin giver intet nyt forsøg", {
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

test_that("forbindelse_afbrudt: status læses på en ny forbindelse, og den gamle bruges aldrig igen", {
  for (sted in list(list("tillaeg_laas", 1L), list("tillaeg_samlet", 1L), list("tillaeg_skrevet", 1L), list("tillaeg_afslut", 1L), list("commit", 1L))) {
    fejl <- list(list(kald = sted[[1L]], nr = sted[[2L]], tekst = tt_fatal))
    base <- tt_base(fejl); svar <- tt_koer(base)
    expect_identical(svar$status, "publiceret", info = sted[[1L]])
    foerste <- base$kald(1L); expect_identical(foerste[(match(sted[[1L]], foerste) + 1L):length(foerste)], "luk", info = sted[[1L]])
    expect_identical(base$kald(2L), c("connect", "tillaeg_aktoer", "tillaeg_status", "luk"))
    for (s in list(list(status = "skrevet", ark_sha256 = tt_ark), list(status = "publiceret", ark_sha256 = tt_hex("0")), list(status = "delvist skrevet"))) {
      base <- tt_base(fejl, status = s)
      p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
      expect_match(p$ud, "^STOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet: SQLSTATE 57P01: ")
      expect_identical(base$forbindelser(), 2L)
    }
  }
})

test_that("forbindelse_afbrudt: svarer basen ikke, stopper programmet uden nyt forsøg og siger, at udfaldet er ukendt", {
  base <- tt_base(list(list(kald = "commit", tekst = tt_fatal), list(kald = "connect", forbindelse = 2L, tekst = "could not connect to server: No such file or directory")))
  p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_identical(p$kode, 1L); expect_match(p$ud, "^STOP TILLAEG_STATUS_UKENDT: SQLSTATE 57P01: "); expect_no_match(p$ud, "intet er skrevet")
  expect_identical(base$forbindelser(), 2L)
  # Kunne der slet ikke forbindes, er der intet begyndt og intet at slå op.
  base <- tt_base(list(list(kald = "connect", tekst = "could not connect to server: No such file or directory")))
  expect_identical(tt_kode(tt_koer(base)), "TILLAEG_FORBINDELSE_AFBRUDT"); expect_identical(base$kald(), c("connect", "luk"))
})

test_that("en prøvekørsel kan aldrig have gemt noget og slår ingen status op", {
  base <- tt_base(list(list(kald = "tillaeg_samlet", tekst = tt_fatal)))
  expect_identical(tt_kode(tt_koer(base, mode = "dry-run")), "TILLAEG_FORBINDELSE_AFBRUDT")
  expect_identical(base$forbindelser(), 1L)
})

test_that("tidsgraense: serverens afbrydelse får sin egen kode, og grænsen sættes i hvert forsøg", {
  base <- tt_base(list(list(kald = "tillaeg_laas", tekst = tt_optaget), list(kald = "tillaeg_tael", nr = 3L, forbindelse = 2L,
    tekst = "Failed to fetch row : FATAL:  terminating connection due to transaction timeout")), status = list(status = "skrevet"))
  p <- tt_program(function() koer_tillaeg(tt_faelles, "apply", base$ny, tt_sql, base$skriv, base$sov))
  expect_match(p$ud, "^STOP TILLAEG_TIDSGRAENSE: intet er skrevet: SQLSTATE 25P04: ")
  start <- Filter(function(l) l$kald == "tillaeg_start", base$log())
  expect_identical(lapply(start, function(l) l$args), list(list(60000L), list(60000L)))
  # Opslaget venter længere end den gamle transaktion kan leve.
  expect_identical(Filter(function(l) l$kald == "tillaeg_status", base$log())[[1L]]$args[[3L]], "65000ms")
})

test_that("tastaturets afbrydelse lukker forbindelsen og læser status", {
  base <- tt_base(svar = list(tillaeg_afslut = function(...) stop(structure(class = c("interrupt", "condition"), list(message = "", call = NULL)))), status = list(status = "skrevet"))
  expect_identical(tt_kode(tt_koer(base)), "TILLAEG_UKENDT_FEJL")
  expect_identical(utils::tail(base$kald(1L), 1L), "luk"); expect_true("tillaeg_status" %in% base$kald(2L))
})

# En tælling, hvor `efter` lægges til det, der ses efter skrivningen.
tt_taelling <- function(efter) function(args, nr) {
  t <- tt_nul()$anon
  if (nr > 2L) t <- efter(t, args[[3L]])
  as.character(jsonlite::toJSON(c(list(rolle = args[[3L]]), t), auto_unbox = TRUE))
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

test_that("tællingen kræver, at rollen faktisk skiftede", {
  base <- tt_base(svar = list(tillaeg_tael = function(args, nr) as.character(jsonlite::toJSON(c(list(rolle = "postgres"), tt_nul()$anon), auto_unbox = TRUE))))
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

test_that("udskriften bærer kun kode, element og SQLSTATE; teksten står kun i en fil, som kun ejeren kan læse", {
  e <- "tillaeg:faktum:613c6e99-4339-4081-9e4b-0da194e02b3a"
  tilfaelde <- list(
    list(paste0("Failed to fetch row : ERROR:  TILLAEG_FORSLAG_UGYLDIG\nDETAIL:  element=", e, " sqlstate=23514 regel=fact_ck tabel=public.fact\nHINT:  ", tt_navn, "\nCONTEXT:  ", tt_navn),
         paste0("STOP TILLAEG_FORSLAG_UGYLDIG: element=", e, " regel=fact_ck tabel=public.fact: SQLSTATE 23514")),
    list(paste0("ERROR:  duplicate key value violates unique constraint \"person_navn\"\nDETAIL:  Key (navn)=(", tt_navn, ") already exists."), "STOP TILLAEG_UKENDT_FEJL: SQLSTATE 23505"),
    list(paste0("ERROR:  noget helt andet om ", tt_navn, ", f. 4. maj 1712"), "STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt"),
    list(paste0("ERROR:  IMPORT_FEJL_X: ", tt_navn), "STOP IMPORT_FEJL_X: SQLSTATE ukendt"),
    list(paste0("ERROR:  ", toupper(gsub(" ", "_", tt_navn)), "\nDETAIL:  P7"), "STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt"),
    list(paste0("ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  fact, ", tt_navn), "STOP TILLAEG_GRUNDLAG_AENDRET: SQLSTATE ukendt: basen er ændret"),
    list("ERROR:  TILLAEG_GRUNDLAG_AENDRET\nDETAIL:  fact, family_member", "STOP TILLAEG_GRUNDLAG_AENDRET: fact, family_member: SQLSTATE ukendt: basen er ændret"),
    list(paste0("ERROR:  TILLAEG_MAAL_UGYLDIG\nDETAIL:  personer: ", tt_navn), "STOP TILLAEG_MAAL_UGYLDIG: personer: SQLSTATE ukendt"),
    list(paste0("ERROR:  TILLAEG_TRIN\nDETAIL:  element=tillaeg:faktum:Ottilia sqlstate=", tt_navn), "STOP TILLAEG_TRIN: SQLSTATE ukendt"),
    list(paste0("lexical error: invalid char in json text. ", tt_navn), "STOP TILLAEG_UKENDT_FEJL: SQLSTATE ukendt"))
  for (t in tilfaelde) {
    p <- tt_program(function() stop(t[[1L]]))
    expect_identical(p$kode, 1L); expect_true(startsWith(p$ud, t[[2L]]), info = p$ud)
    expect_no_match(p$ud, "Ottilia|Opdigtsen|OTTILIA|1712")
    expect_length(p$filer, 1L); expect_identical(as.character(file.info(p$filer)$mode), "600"); expect_identical(p$gemt, t[[1L]])
    expect_match(p$ud, p$filer, fixed = TRUE)
  }
  # En fejl fra programmet selv har ingen skjult tekst og ingen fil.
  p <- tt_program(function() stop_tillaeg("TILLAEG_PAKKE_SUM")); expect_identical(p$ud, "STOP TILLAEG_PAKKE_SUM"); expect_length(p$filer, 0L)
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
