# #883 opgave 11a: udgiver eller fortryder ét tillæg i én transaktion. Hentes af apply_reimport.R, når det får --tillaeg; kernen for ét manifest og kaldene
# til basen står i apply_reimport_helpers.R. Pakken bygges af build_import_manifest.py --tillaeg.
#
# Forløbet: redaktørens id slås op, transaktionen åbnes med en tidsgrænse, og red_tillaeg_laas tager alle låse som første kald. Så tælles det, en gæst og et
# medlem kan se; manifesterne køres i rækkefølge; der tælles igen; red_tillaeg_afslut prøver det hele; COMMIT. En prøvekørsel gør det samme og ruller tilbage.
#
# Udskriften kan blive kopieret: den bærer kun koder, elementnøgler, tabelnavne, id'er og antal. En fejltekst fra basen eller R kan citere et navn eller
# bogens ord, så den gemmes i en fil med rettigheden 600 ved siden af pakken, og kun filens sti vises.

tillaeg_felter <- c("import_id", "formaal", "maal", "ark_sha256", "tilstand", "manifester", "forventet_vaekst")
tillaeg_maal_arter <- c("personer", "familier", "godser", "organisationer", "steder", "fortolkninger")
tillaeg_trin <- c("godkendelse", "person", "accept", "faktum", "vielse")
tillaeg_dele <- c("person", "family", "estate", "organisation", "place", "fact", "relation", "assertion", "conclusion", "family_member", "citation")
tillaeg_laasetrin <- c("P0", "P1", "P1a", "P1b", "P2", "P3", "P4", "P6", "P7", "P8", "P9", "P11", "P12", "P13", "MAAL")
tillaeg_taellinger <- c("personer", "fakta", "paastande", "konklusioner", "citationer", "familier", "medlemsraekker", "billeder", "person_fakta",
                        "familie_kilder", "kreds", "slaegt_familier")
tillaeg_maks_oplysninger <- 800L
tillaeg_slutstatus <- c(udgiv = "publiceret", fortryd = "fortrudt")

tillaeg_forklaring <- c(
  TILLAEG_LAAS_OPTAGET = "en anden arbejder i basen lige nu; samme pakke kan køres igen",
  TILLAEG_GRUNDLAG_AENDRET = "basen er ændret, siden arket blev lavet; lav et nyt ark",
  TILLAEG_ALLEREDE_SKREVET = "tillægget er skrevet i forvejen",
  TILLAEG_TIDSGRAENSE = "serveren stoppede ved tidsgrænsen; samme pakke kan køres igen",
  TILLAEG_FORBINDELSE_AFBRUDT = "forbindelsen blev afbrudt; samme pakke kan køres igen",
  TILLAEG_STATUS_UKENDT = "forbindelsen blev afbrudt, og basen svarer ikke; læs red_tillaeg_status, før pakken køres igen",
  TILLAEG_FOR_MANGE_OPLYSNINGER = "del listen i flere tillæg med hver sit ark; højst 800 oplysninger i hvert",
  TILLAEG_VAEKST = "det, en gæst eller et medlem kan se, vokser ikke præcis som ventet",
  TILLAEG_AUTORISATION_MANGLER = "hvert manifest skal have en autorisation; de udstedes efter prøvekørslen",
  REIMPORT_WRITER_AUTHORIZATION_INVALID = "autorisationen er udløbet (10 minutter), brugt eller udstedt til et andet manifest; udsted en ny",
  KAEDE_MAAL_AFVIGER = "programmet rammer en anden base end den, der er nævnt i --forventet-maal; se ~/.Renviron",
  KAEDE_LOKAL_KOPI_AFVIST = "basen er ikke en lokal kopi",
  TILLAEG_LOKAL_KOPI_KRAEVER_SOCKET = "--lokal-kopi kræver, at PGHOST er en mappe på maskinen, og at PGHOSTADDR og PGSERVICE er tomme")

# --- fejl ------------------------------------------------------------------------------------------------------------

# En fejl fra programmet selv. `detalje` må kun være ord fra programmet, nøgler, id'er og antal.
tillaeg_betingelse <- function(kode, detalje = "", klasse = NULL, sqlstate = NULL)
  structure(class = c(klasse, "tillaeg_stop", "error", "condition"), list(message = kode, call = NULL, detalje = detalje, sqlstate = sqlstate))
stop_tillaeg <- function(kode, detalje = "") stop(tillaeg_betingelse(kode, detalje))
tillaeg_krav <- function(ok, kode, detalje = "") if (!isTRUE(ok)) stop_tillaeg(kode, detalje)

# Kun disse kendte begyndelser regnes for en kode: et navn med store bogstaver i en fejltekst må ikke ligne en.
tillaeg_kode_re <- "^(TILLAEG|REIMPORT|IMPORT|KAEDE|INTERPRETATION|EVIDENCE|IDENTITY|PERSON|FAMILY|FACT|PAASTAND|RELATION|PLACE|PUBLICATION|NARRATIVE|BOGTEKST|FORTRYD|REDAKTION)(_[A-Z0-9]+)+"
tillaeg_pg_tilstande <- c(
  "due to transaction timeout" = "25P04", "due to lock timeout" = "55P03", "could not obtain lock" = "55P03", "due to statement timeout" = "57014", "due to user request" = "57014",
  "deadlock detected" = "40P01", "could not serialize access" = "40001", "due to administrator command" = "57P01", "due to idle-in-transaction timeout" = "25P03",
  "current transaction is aborted" = "25P02", "duplicate key value violates" = "23505", "violates foreign key constraint" = "23503", "violates check constraint" = "23514",
  "null value in column" = "23502", "permission denied" = "42501", "violates row-level security" = "42501", "invalid input syntax" = "22P02")

# Koden i en fejltekst og de dele af DETAIL, der står på programmets egen liste. Alt andet er `skjult` og vises aldrig.
tillaeg_laes_fejl <- function(betingelse) {
  if (inherits(betingelse, "tillaeg_stop"))
    return(list(kode = conditionMessage(betingelse), detalje = betingelse$detalje, sqlstate = betingelse$sqlstate, skjult = NULL))
  raa <- paste(conditionMessage(betingelse), collapse = "\n")
  linjer <- strsplit(raa, "\n", fixed = TRUE)[[1L]]
  linjer <- if (length(linjer)) linjer else ""
  besked <- sub("^.*?(ERROR|FATAL|PANIC):\\s+", "", linjer[[1L]], perl = TRUE)
  kode <- regmatches(besked, regexpr(paste0(tillaeg_kode_re, "(?=$|:|\\s)"), besked, perl = TRUE))
  native <- names(tillaeg_pg_tilstande)[vapply(names(tillaeg_pg_tilstande), grepl, TRUE, x = besked, fixed = TRUE)]
  sqlstate <- if (length(native) && !length(kode)) tillaeg_pg_tilstande[[native[[1L]]]] else NULL
  detalje <- sub("^DETAIL:\\s+", "", grep("^DETAIL:", linjer, value = TRUE))
  detalje <- if (length(kode) && length(detalje)) tillaeg_ren_detalje(kode, detalje[[1L]]) else list(tekst = "", sqlstate = NULL)
  if (identical(kode, "TILLAEG_LAAS_OPTAGET")) detalje$sqlstate <- "55P03"
  list(kode = if (length(kode)) kode else "TILLAEG_UKENDT_FEJL", detalje = detalje$tekst, sqlstate = if (is.null(detalje$sqlstate)) sqlstate else detalje$sqlstate,
       skjult = if (length(kode) && identical(raa, as.character(kode))) NULL else raa)
}

tillaeg_ren_detalje <- function(kode, detalje) {
  liste <- strsplit(detalje, ", ", fixed = TRUE)[[1L]]
  hoved <- sub(":.*$", "", detalje)
  if (kode == "TILLAEG_LAAS_OPTAGET") return(list(tekst = if (detalje %in% tillaeg_laasetrin) detalje else "", sqlstate = NULL))
  if (kode == "TILLAEG_GRUNDLAG_AENDRET") return(list(tekst = if (all(liste %in% tillaeg_dele)) detalje else "", sqlstate = NULL))
  if (kode == "TILLAEG_MAAL_UGYLDIG") return(list(tekst = if (hoved %in% tillaeg_maal_arter) hoved else "", sqlstate = NULL))
  ord <- strsplit(detalje, " ", fixed = TRUE)[[1L]]
  form <- c("^element=(tillaeg:[a-z_]+:(?!.*[A-Z][a-z]{2})[A-Za-z0-9]([A-Za-z0-9._:#-]|/[vf][0-9]){0,199}|import-(activate|hide|reverse):[A-Za-z0-9._-]{1,200})$",
            "^trin=[a-z_]{1,40}$", "^sqlstate=[0-9A-Z]{5}$", "^regel=[a-z0-9_]{1,63}$", "^tabel=[a-z_]{1,40}(\\.[a-z_]{1,63})?$")
  ord <- ord[vapply(ord, function(o) any(vapply(form, grepl, TRUE, x = o, perl = TRUE)), TRUE)]
  tilstand <- sub("^sqlstate=", "", grep("^sqlstate=", ord, value = TRUE))
  list(tekst = paste(grep("^sqlstate=", ord, value = TRUE, invert = TRUE), collapse = " "), sqlstate = if (length(tilstand)) tilstand[[1L]] else NULL)
}

# Kan forbindelsen bruges igen? Ja efter serverens egen ERROR og programmets egne stop: den er åben, og et ROLLBACK virker. Alt andet regnes for tabt, for
# RPostgres åbner tavst en ny forbindelse uden transaktion ved næste kald.
tillaeg_tabt <- function(betingelse) !inherits(betingelse, "tillaeg_stop") && !grepl("(^|: *)ERROR: ", conditionMessage(betingelse)[[1L]]) &&
  !grepl(paste0(tillaeg_kode_re, "(?=$|:|\\s)"), conditionMessage(betingelse)[[1L]], perl = TRUE)

# Teksten gemmes i en ny fil, som kun ejeren kan læse fra første byte. Returnerer stien eller NULL.
tillaeg_gem_fejl <- function(tekst, mappe) tryCatch({
  foer <- Sys.umask("077")
  on.exit(Sys.umask(foer))
  sti <- tempfile("tillaeg-fejl-", mappe, ".txt")
  if (!file.create(sti) || !identical(as.character(file.info(sti)$mode), "600")) return(NULL)
  writeLines(enc2utf8(tekst), sti, useBytes = TRUE)
  sti
}, error = function(e) NULL, warning = function(w) NULL)

# --- pakken ----------------------------------------------------------------------------------------------------------

tillaeg_laes_fil <- function(sti, sum, kode, detalje = "") {
  stoerrelse <- file.info(sti)$size
  tillaeg_krav(!is.na(stoerrelse) && !dir.exists(sti), kode, detalje)
  raa <- readBin(sti, "raw", n = stoerrelse)
  tillaeg_krav(reimport_hash(sum) && identical(digest::digest(raa, algo = "sha256", serialize = FALSE), sum), kode, detalje)
  rawToChar(raa)
}

tillaeg_kun_en <- function(vaerdi, proeve) is.character(vaerdi) && length(vaerdi) == 1L && isTRUE(proeve(vaerdi))

# Læser pakken og alle dens manifester og prøver alt, der kan prøves uden basen. Der er endnu ingen forbindelse.
tillaeg_laes_pakke <- function(sti, sum, mode, formaal) {
  pakke <- jsonlite::parse_json(tillaeg_laes_fil(sti, sum, "TILLAEG_PAKKE_SUM"), simplifyVector = FALSE)
  tillaeg_krav(reimport_named(pakke, tillaeg_felter) && tillaeg_kun_en(pakke$import_id, reimport_uuid) && tillaeg_kun_en(pakke$ark_sha256, reimport_hash) &&
    reimport_named(pakke$maal, tillaeg_maal_arter) && is.list(pakke$manifester) && length(pakke$manifester), "TILLAEG_PAKKE_UGYLDIG", "felter")
  tillaeg_krav(identical(pakke$formaal, formaal), "TILLAEG_PAKKE_FORMAAL", "en fortrydelse kræver --fortryd og en pakke til en fortrydelse")
  tillaeg_kraev_vaekst(pakke$forventet_vaekst)
  manifester <- lapply(seq_along(pakke$manifester), function(nr) {
    r <- pakke$manifester[[nr]]
    hvor <- paste0("manifest ", nr)
    tillaeg_krav(reimport_named(r, c("sti", "sha256", "preview_sha256", "autorisation")) && tillaeg_kun_en(r$sti, function(s) grepl("^[A-Za-z0-9][A-Za-z0-9._-]*$", s)),
                 "TILLAEG_PAKKE_UGYLDIG", hvor)
    m <- reimport_manifest_from_json(tillaeg_laes_fil(file.path(dirname(sti), r$sti), r$sha256, "TILLAEG_MANIFEST_SUM", hvor))
    validate_reimport_manifest(m)
    tillaeg_krav(identical(m$import$id, pakke$import_id), "TILLAEG_PAKKE_MODSTRID", paste0(hvor, ": en anden import"))
    m
  })
  klasser <- vapply(manifester, function(m) paste(unique(vapply(m$operations, `[[`, "", "dependency_class")), collapse = "+"), "")
  tillaeg_krav(if (formaal == "udgiv") identical(klasser, c(rep("tillaeg", length(klasser) - 1L), "import_activate")) && length(klasser) > 1L
               else klasser[[length(klasser)]] == "import_reverse" && length(klasser) <= 2L && identical(klasser[-length(klasser)], rep("import_hide", length(klasser) - 1L)),
               "TILLAEG_PAKKE_UGYLDIG", "manifesternes rækkefølge")
  tillaeg_krav(length(unique(vapply(manifester, function(m) as.character(m$source$id), ""))) == 1L, "TILLAEG_PAKKE_MODSTRID", "flere kilder")
  if (formaal == "udgiv") tillaeg_kraev_trin(pakke, manifester[-length(manifester)])
  else tillaeg_krav(is.null(pakke$tilstand), "TILLAEG_PAKKE_UGYLDIG", "en fortrydelse har ingen tilstand")
  for (nr in seq_along(manifester)) {
    r <- pakke$manifester[[nr]]
    # Fortrydelsens sum kan først regnes, når importen er skjult. Prøvekørslen skriver den ud, og den endelige pakke bærer den.
    uden_sum <- is.null(r$preview_sha256) && klasser[[nr]] == "import_reverse" && mode == "dry-run"
    tillaeg_krav(uden_sum || tillaeg_kun_en(r$preview_sha256, reimport_hash), "REIMPORT_PREVIEW_HASH_INVALID", paste0("manifest ", nr))
    if (mode == "apply") tillaeg_krav(is.list(r$autorisation) && tillaeg_kun_en(r$autorisation$id, reimport_uuid), "TILLAEG_AUTORISATION_MANGLER", paste0("manifest ", nr))
  }
  c(pakke[setdiff(tillaeg_felter, "manifester")], list(raekker = pakke$manifester, manifester = manifester, klasser = klasser,
    profiler = unique(lapply(manifester, function(m) list(source_id = m$source$id, profile_id = m$source$profile_id)))))
}

# Trinnenes orden, loftet og at pakken, godkendelsen og arket er det samme.
tillaeg_kraev_trin <- function(pakke, manifester) {
  operationer <- unlist(lapply(manifester, `[[`, "operations"), recursive = FALSE)
  trin <- vapply(operationer, function(o) strsplit(o$element_id, ":", fixed = TRUE)[[1L]][[2L]], "")
  oplysninger <- sum(trin %in% c("faktum", "vielse"))
  tillaeg_krav(oplysninger <= tillaeg_maks_oplysninger, "TILLAEG_FOR_MANGE_OPLYSNINGER", paste(oplysninger, "oplysninger"))
  nr <- match(trin, tillaeg_trin)
  tillaeg_krav(!anyNA(nr) && !is.unsorted(nr) && sum(nr == 1L) == 1L, "TILLAEG_PAKKE_UGYLDIG", "trinnenes rækkefølge")
  tillaeg_krav(!anyDuplicated(vapply(operationer, `[[`, "", "element_id")), "TILLAEG_PAKKE_UGYLDIG", "samme element to gange")
  g <- operationer[[1L]]
  tillaeg_krav(is.list(pakke$tilstand) && identical(g$ark_sha256, pakke$ark_sha256) && identical(g$tilstand_sha256, pakke$tilstand$samlet), "TILLAEG_PAKKE_MODSTRID",
               "godkendelsens ark eller tilstand er ikke pakkens")
}

tillaeg_kraev_vaekst <- function(vaekst) {
  heltal <- function(v) is.numeric(v) && length(v) == 1L && !is.na(v) && v == round(v)
  ok <- reimport_named(vaekst, c("anon", "medlem")) && all(vapply(vaekst, function(l) reimport_named(l, c("nulevende", "andre")) &&
    all(vapply(l, function(t) reimport_named(t, tillaeg_taellinger) && all(vapply(t, heltal, TRUE)), TRUE)), TRUE))
  tillaeg_krav(ok, "TILLAEG_PAKKE_UGYLDIG", "forventet_vaekst")
  # En pakke, der venter, at en gæst får mere at se om nulevende, må aldrig køre, heller ikke når tællingen passer.
  tillaeg_krav(!any(unlist(vaekst$anon$nulevende) > 0), "TILLAEG_VAEKST", "pakken venter vækst om nulevende hos gæsten")
}

# --- én transaktion -------------------------------------------------------------------------------------------------

tillaeg_laes_taelling <- function(mappe) {
  linjer <- readLines(file.path(mappe, "tillaeg_taelling.sql"), encoding = "UTF-8")
  del <- grep("^-- del: ", linjer)
  stopifnot(identical(linjer[del], c("-- del: grundlag", "-- del: taelling")))
  list(grundlag = paste(linjer[(del[[1L]] + 1L):(del[[2L]] - 1L)], collapse = "\n"), taelling = paste(linjer[(del[[2L]] + 1L):length(linjer)], collapse = "\n"))
}

tillaeg_tael <- function(call, sql, maal) {
  grundlag <- call("tillaeg_grundlag", sql$grundlag, jsonlite::toJSON(maal, auto_unbox = TRUE))
  svar <- lapply(c(anon = "anon", medlem = "authenticated"), function(rolle) {
    t <- jsonlite::fromJSON(call("tillaeg_tael", sql$taelling, grundlag, rolle), simplifyVector = FALSE)
    tillaeg_krav(identical(t$rolle, rolle), "TILLAEG_TAELLING_ROLLE", rolle)
    lapply(t[c("nulevende", "andre")], function(x) unlist(x)[tillaeg_taellinger])
  })
  svar
}

tillaeg_kraev_forventet <- function(foer, efter, forventet) {
  afvigelser <- character()
  vaekst <- lapply(c(anon = "anon", medlem = "medlem"), function(laeser) lapply(c(nulevende = "nulevende", andre = "andre"), function(hvem) {
    maalt <- efter[[laeser]][[hvem]] - foer[[laeser]][[hvem]]
    ventet <- unlist(forventet[[laeser]][[hvem]])[tillaeg_taellinger]
    forkert <- which(is.na(maalt) | maalt != ventet)
    afvigelser <<- c(afvigelser, sprintf("%s %s %s: %s, ventet %s", laeser, hvem, tillaeg_taellinger[forkert], maalt[forkert], ventet[forkert]))
    as.list(maalt)
  }))
  tillaeg_krav(!length(afvigelser), "TILLAEG_VAEKST", paste(afvigelser, collapse = "; "))
  vaekst
}

# Ét forsøg: en ny forbindelse og én transaktion. Kun låsekaldets egen »optaget« må give et nyt forsøg, så den får sin egen klasse her, hvor den opstår.
execute_tillaeg <- function(pakke, mode, gateway, sql, tidsgraense_ms = 60000L) {
  call <- gateway$call
  json <- function(v) if (is.null(v)) NULL else jsonlite::toJSON(v, auto_unbox = TRUE)
  udgiv <- identical(pakke$formaal, "udgiv")
  sum <- NULL
  begyndt <- FALSE
  tryCatch({
    call("connect")
    call("tillaeg_aktoer")
    begyndt <- TRUE
    call("begin")
    call("tillaeg_start", tidsgraense_ms)
    start <- proc.time()[["elapsed"]]
    tryCatch(call("tillaeg_laas", pakke$import_id, pakke$formaal, json(pakke$profiler), if (udgiv) json(pakke$maal), if (udgiv) pakke$ark_sha256, json(pakke$tilstand)),
      error = function(e) {
        fejl <- tillaeg_laes_fejl(e)
        if (identical(fejl$kode, "TILLAEG_LAAS_OPTAGET")) stop(tillaeg_betingelse(fejl$kode, fejl$detalje, "tillaeg_laas_optaget", "55P03"))
        stop(e)
      })
    foer <- tillaeg_tael(call, sql, pakke$maal)
    for (nr in seq_along(pakke$manifester)) {
      r <- pakke$raekker[[nr]]
      if (pakke$klasser[[nr]] == "import_activate") call("tillaeg_skrevet", pakke$import_id)
      if (is.null(r$preview_sha256)) r$preview_sha256 <- sum <- call("tillaeg_fortryd_sum", pakke$import_id)
      svar <- reimport_manifest_kerne(call, pakke$manifester[[nr]], r$preview_sha256, mode, r$autorisation, samlet = TRUE)
      # »already_applied« er en batch fra en tidligere kørsel. Den hører ikke til i en transaktion, der skriver det hele.
      tillaeg_krav(identical(svar$status, "finalized"), "TILLAEG_BATCH_STATUS", paste0("manifest ", nr))
    }
    vaekst <- tillaeg_kraev_forventet(foer, tillaeg_tael(call, sql, pakke$maal), pakke$forventet_vaekst)
    afslutning <- jsonlite::fromJSON(call("tillaeg_afslut", pakke$import_id), simplifyVector = FALSE)
    call(if (identical(mode, "dry-run")) "rollback" else "commit")
    list(status = if (identical(mode, "dry-run")) "prøvet" else tillaeg_slutstatus[[pakke$formaal]], taelling = vaekst, afslutning = afslutning,
         fortryd_preview_sha256 = sum, sekunder = round(proc.time()[["elapsed"]] - start, 1))
  }, error = function(e) {
    # En tabt forbindelse lukkes kun: et ROLLBACK ville tavst åbne en ny.
    if (!begyndt || tillaeg_tabt(e) || inherits(try(call("rollback"), silent = TRUE), "try-error")) try(call("luk"), silent = TRUE)
    e$begyndt <- begyndt
    stop(e)
  }, interrupt = function(i) {
    try(call("luk"), silent = TRUE)
    stop(structure(class = c("error", "condition"), list(message = "afbrudt fra tastaturet", call = NULL, begyndt = begyndt)))
  })
}

# --- hele kørslen ---------------------------------------------------------------------------------------------------

# Hvad blev der af transaktionen, da forbindelsen røg? Den nye forbindelse venter på importens første lås, så den gamle er færdig, før der læses.
tillaeg_efter_brud <- function(pakke, gateway, ventetid) tryCatch({
  gateway$call("connect")
  gateway$call("tillaeg_aktoer")
  svar <- jsonlite::fromJSON(gateway$call("tillaeg_status", pakke$import_id, pakke$profiler, ventetid), simplifyVector = FALSE)
  gateway$call("luk")
  if (identical(svar$status, tillaeg_slutstatus[[pakke$formaal]]) && identical(svar$ark_sha256, pakke$ark_sha256)) "udført" else "intet"
}, error = function(e) "ukendt")

koer_tillaeg <- function(pakke, mode, ny_gateway, sql, skriv = function(...) cat(..., "\n", sep = ""), sov = Sys.sleep, forsoeg = 3L, pause = 5, tidsgraense_ms = 60000L) {
  for (nr in seq_len(forsoeg)) {
    skriv("FORSØG ", nr, " af ", forsoeg)
    svar <- tryCatch(execute_tillaeg(pakke, mode, ny_gateway(), sql, tidsgraense_ms), error = identity)
    if (!inherits(svar, "condition")) return(c(svar, list(forsoeg = nr)))
    if (!inherits(svar, "tillaeg_laas_optaget")) break
    skriv("OPTAGET ", svar$detalje, ": intet er skrevet", if (nr < forsoeg) paste0("; prøver igen om ", pause, " sekunder"))
    if (nr < forsoeg) sov(pause)
  }
  if (!tillaeg_tabt(svar)) stop(svar)
  tekst <- conditionMessage(svar)[[1L]]
  kode <- if (grepl("due to transaction timeout", tekst, fixed = TRUE)) "TILLAEG_TIDSGRAENSE"
    else if (grepl("FATAL|PANIC|connect", tekst)) "TILLAEG_FORBINDELSE_AFBRUDT" else "TILLAEG_UKENDT_FEJL"
  if (identical(mode, "apply") && isTRUE(svar$begyndt)) {
    udfald <- tillaeg_efter_brud(pakke, ny_gateway(), paste0(tidsgraense_ms + 5000L, "ms"))
    if (udfald == "udført") {
      skriv("AFBRUDT: forbindelsen røg, men basen har gemt alt")
      return(list(status = tillaeg_slutstatus[[pakke$formaal]], forsoeg = nr))
    }
    if (udfald == "ukendt") kode <- "TILLAEG_STATUS_UKENDT"
  }
  fejl <- tillaeg_betingelse(kode, if (kode == "TILLAEG_STATUS_UKENDT") "" else "intet er skrevet", sqlstate = tillaeg_laes_fejl(svar)$sqlstate)
  fejl$skjult <- tekst
  stop(fejl)
}

# Kun tal, id'er, summer og ord fra programmet kommer med i svaret. Alt andet fra basen er skjult, også hvis serveren en dag lægger mere i sit svar.
tillaeg_ren <- function(v) {
  ren <- function(tekst) ifelse(grepl("^([a-zæøå_.]{1,63}|[0-9a-f-]{36}|[0-9a-f]{64})?$", tekst), tekst, "(skjult)")
  if (!is.null(names(v))) names(v) <- ifelse(grepl("^[a-zæøå][a-zæøå0-9_.]{0,62}$", names(v)), names(v), "(skjult)")
  if (is.list(v)) lapply(v, tillaeg_ren) else if (is.character(v)) ren(v) else v
}

# Alt, der kan gå galt efter dette punkt, også i R selv, ender som én linje med en kode. Returnerer programmets exitkode.
tillaeg_hovedprogram <- function(koer, mappe, skriv = function(...) cat(..., "\n", sep = ""), skriv_fejl = function(...) cat(..., "\n", sep = "", file = stderr())) {
  tryCatch(withCallingHandlers({
    skriv(jsonlite::toJSON(tillaeg_ren(koer()), auto_unbox = TRUE, pretty = TRUE, null = "null"))
    0L
  }, warning = function(w) invokeRestart("muffleWarning"), message = function(m) invokeRestart("muffleMessage")), error = function(e) {
    fejl <- tryCatch(tillaeg_laes_fejl(e), error = function(e2) list(kode = "TILLAEG_UKENDT_FEJL", detalje = "", skjult = ""))
    raa <- if (is.null(e$skjult)) fejl$skjult else e$skjult
    forklaring <- if (fejl$kode %in% names(tillaeg_forklaring)) tillaeg_forklaring[[fejl$kode]] else ""
    dele <- c(fejl$detalje, if (!is.null(fejl$sqlstate)) paste("SQLSTATE", fejl$sqlstate) else if (!is.null(raa)) "SQLSTATE ukendt", forklaring)
    if (!is.null(raa)) {
      sti <- tillaeg_gem_fejl(raa, mappe)
      dele <- c(dele, if (is.null(sti)) "fejlens tekst kunne ikke gemmes" else paste0("fejlens tekst kan rumme navne og står kun i ", sti))
    }
    skriv_fejl(paste(c(paste("STOP", fejl$kode), dele[nzchar(dele)]), collapse = ": "))
    1L
  })
}

# --- kommandolinjen --------------------------------------------------------------------------------------------------

# Programmets forbindelse: de samme miljøvariabler som apply_reimport.R. Hver ny forbindelse, også efter et brud, skal selv svare, at den er den rigtige base.
tillaeg_forbindelse <- function(script_dir, forventet_maal, lokal_kopi, miljoe = function(navn) Sys.getenv(navn)) {
  if (lokal_kopi) {
    # PGHOSTADDR og en PGSERVICE går forud for PGHOST i libpq, og flere værter skilles med komma.
    tillaeg_krav(grepl("^/[^,]*$", miljoe("PGHOST")) && !any(nzchar(vapply(c("PGHOSTADDR", "PGSERVICE", "PGSERVICEFILE"), miljoe, ""))), "TILLAEG_LOKAL_KOPI_KRAEVER_SOCKET")
    vagt <- paste(readLines(file.path(script_dir, "lokal_kopi_vagt.sql"), encoding = "UTF-8"), collapse = "\n")
  }
  maal_sql <- paste(readLines(file.path(script_dir, "maal.sql"), encoding = "UTF-8"), collapse = "\n")
  function() {
    con <- DBI::dbConnect(RPostgres::Postgres(), dbname = miljoe("PGDATABASE"), host = miljoe("PGHOST"), port = miljoe("PGPORT"), user = miljoe("PGUSER"), password = miljoe("PGPASSWORD"))
    tryCatch({
      # Serverens beskeder kan citere rækker. tillaeg_hovedprogram dæmper dem også; her bliver de slet ikke sendt. Oversættelse (jit) af tællingens forespørgsel koster mere, end den giver.
      DBI::dbExecute(con, "SET client_min_messages=error; SET jit=off", immediate = TRUE)
      if (lokal_kopi) DBI::dbExecute(con, vagt, immediate = TRUE)
      svar <- jsonlite::fromJSON(DBI::dbGetQuery(con, maal_sql, immediate = TRUE)[[1L]], simplifyVector = FALSE)
      afviger <- names(forventet_maal)[!vapply(names(forventet_maal), function(f) identical(svar[[f]], forventet_maal[[f]]), TRUE)]
      tillaeg_krav(!length(afviger), "KAEDE_MAAL_AFVIGER", paste(afviger, collapse = ", "))
    }, error = function(e) { DBI::dbDisconnect(con); stop(e) })
    con
  }
}

# apply_reimport.R --tillaeg <pakke.json> --pakke-sha256 <sum> --dry-run|--apply [--fortryd] --forventet-maal <fil> [--lokal-kopi]
# --forventet-maal er en fil med svaret fra maal.sql på den base, der skal skrives i. Uden den skrives der ingen steder.
tillaeg_cli <- function(args, script_dir) {
  options(warn = -1L)
  med_vaerdi <- c("--tillaeg", "--pakke-sha256", "--forventet-maal")
  uden_vaerdi <- c("--dry-run", "--apply", "--fortryd", "--lokal-kopi")
  vaerdi <- function(flag) args[match(flag, args) + 1L]
  pakkefil <- vaerdi("--tillaeg")
  tillaeg_hovedprogram(mappe = if (is.na(pakkefil)) "" else dirname(pakkefil), koer = function() {
    ved <- match(med_vaerdi, args)
    ok <- !anyNA(ved) && !anyDuplicated(args[grepl("^--", args)]) && all(args[-c(ved, ved + 1L)] %in% uden_vaerdi) &&
      !anyNA(args[ved + 1L]) && !any(grepl("^--", args[ved + 1L])) && sum(c("--dry-run", "--apply") %in% args) == 1L
    tillaeg_krav(ok, "REIMPORT_CLI_INVALID", "flagene er forkerte")
    mode <- if ("--apply" %in% args) "apply" else "dry-run"
    maal_felter <- c("base", "base_oid", "system_identifier")
    maalfil <- vaerdi("--forventet-maal")
    tillaeg_krav(isTRUE(file.exists(maalfil)), "REIMPORT_CLI_INVALID", "--forventet-maal er ikke en fil")
    maal <- jsonlite::parse_json(paste(readLines(maalfil, warn = FALSE), collapse = "\n"), simplifyVector = FALSE)
    tillaeg_krav(reimport_named(maal, maal_felter) && all(vapply(maal, is.character, TRUE)), "REIMPORT_CLI_INVALID", "--forventet-maal har forkerte felter")
    pakke <- tillaeg_laes_pakke(pakkefil, vaerdi("--pakke-sha256"), mode, if ("--fortryd" %in% args) "fortryd" else "udgiv")
    forbind <- tillaeg_forbindelse(script_dir, maal[maal_felter], "--lokal-kopi" %in% args)
    svar <- koer_tillaeg(pakke, mode, function() new_reimport_dbi_gateway(forbind), tillaeg_laes_taelling(script_dir))
    # Væksten er lig den ventede; kun det, der voksede, skrives ud.
    svar$taelling <- lapply(svar$taelling, function(laeser) lapply(laeser, function(t) Filter(function(n) n != 0, t)))
    c(list(status = svar$status, formaal = pakke$formaal, import_id = pakke$import_id), svar[setdiff(names(svar), "status")])
  })
}
