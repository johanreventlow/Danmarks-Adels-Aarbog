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
tillaeg_trin <- c("godkendelse", "ny_person", "person", "accept", "ny_familie", "nyt_barn", "faktum", "vielse", "nyt_maal", "forhold")
# Det, en ny familie må lægge til om andre: familien selv og den kendte partners række, også i de to samlede læseres svar.
tillaeg_ny_familie_maa <- c("familier", "medlemsraekker", "kreds", "slaegt_familier")
tillaeg_dele <- c("person", "family", "estate", "organisation", "place", "fact", "relation", "assertion", "conclusion", "family_member", "citation")
tillaeg_laasetrin <- c("P0", "P1", "P1a", "P1b", "P2", "P3", "P4", "P6", "P7", "P8", "P9", "P11", "P12", "P13", "MAAL")
tillaeg_taellinger <- c("personer", "fakta", "paastande", "konklusioner", "citationer", "familier", "medlemsraekker", "billeder", "person_fakta",
                        "familie_kilder", "kreds", "slaegt_familier")
# Kun en pakke med forhold nævner og måler dem; alle andre pakker måles præcis som før.
tillaeg_taellinger_forhold <- c("forhold", "godser", "organisationer")
# Rækkerne i et forhold og i et nyt mål, som afslutningen tæller dem.
tillaeg_forholdstabeller <- c("relation", "assertion", "citation", "conclusion", "private.interpretation_promotion", "estate", "organisation")
tillaeg_maks_oplysninger <- 800L
# Serveren tager kun imod et tillægs batche, når importen har en af disse (private.begin_import_kerne).
tillaeg_startstatus <- c("forberedt", "delvist skrevet")
tillaeg_slutstatus <- c(udgiv = "publiceret", fortryd = "fortrudt")

tillaeg_forklaring <- c(
  TILLAEG_LAAS_OPTAGET = "en anden arbejder i basen lige nu; samme pakke kan køres igen",
  TILLAEG_GRUNDLAG_AENDRET = "basen er ændret, siden arket blev lavet; lav et nyt ark",
  TILLAEG_ALLEREDE_SKREVET = "tillægget er skrevet i forvejen",
  TILLAEG_TIDSGRAENSE = "serveren stoppede ved tidsgrænsen; samme pakke kan køres igen",
  TILLAEG_FORBINDELSE_AFBRUDT = "forbindelsen blev afbrudt; samme pakke kan køres igen",
  TILLAEG_FORBINDELSE_SKIFTET = "forbindelsen til basen blev skiftet ud undervejs, så transaktionen gik tabt; samme pakke kan køres igen",
  TILLAEG_STATUS_UKENDT = "kørslen blev afbrudt, og det vides ikke, om basen har gemt; læs red_tillaeg_status, før pakken køres igen",
  TILLAEG_AFBRUDT = "programmet blev afbrudt fra tastaturet; samme pakke kan køres igen",
  TILLAEG_GEMT_UDEN_SVAR = "kørslen lykkedes, og basen har gemt alt; kun svaret kunne ikke skrives ud. Kør ikke pakken igen",
  TILLAEG_PROEVET_UDEN_SVAR = "prøvekørslen lykkedes, og intet er gemt; kun svaret kunne ikke skrives ud. Kør den igen for at se svaret",
  TILLAEG_TRIN_AFBRUDT = "et trin ventede på en optaget lås eller blev stoppet af serveren; samme pakke kan køres igen",
  IMPORT_FORTRYD_AFVIGELSE = "noget er ændret eller bygget ovenpå, siden tillægget blev skrevet, og fortrydelsen må ikke tage det med; listen står i filen. Ret eller fjern det først, og lav en ny pakke",
  TILLAEG_FORTRYD_MAAL_MANGLER = "tillæggets rækker kan ikke føres tilbage til en person, familie eller et gods, for eksempel fordi personen siden er slettet; tillægget kan ikke fortrydes med programmet",
  TILLAEG_FOR_MANGE_OPLYSNINGER = "del listen i flere tillæg med hver sit ark; højst 800 oplysninger i hvert",
  TILLAEG_VAEKST = "det, en gæst eller et medlem kan se, vokser ikke præcis som ventet; arket eller forslagene kan være forældede: hent forslagene igen, lav et nyt ark og prøvekør det, og sig til, hvis tallene stadig afviger. Nævnes en person, der bliver synlig eller skjult, er det listens fødsels- eller dødsdato, der ændrer det: skriv datoen i Redaktionen først",
  TILLAEG_NY_SYNLIG = "en gæst eller et medlem kan se noget om en ny person; intet er gemt",
  TILLAEG_NY_IKKE_OPRETTET = "serveren har ikke kvitteret for hver ny person og familie",
  TILLAEG_VIRKNING_UFORKLARET = "de nye bånd ændrer noget andet, end kortene forklarer; se tallene og ret arket",
  TILLAEG_VIRKNING_KRAEVER_KOPI = "--maal-virkning kører kun mod en lokal kopi (--lokal-kopi)",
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

# Kun en kode fra den faste liste (tillaeg_koder.R) vises: et navn med store bogstaver og understreger må ikke ligne en.
tillaeg_kode <- function(besked) {
  kode <- sub("^([A-Z][A-Z0-9]*(_[A-Z0-9]+)+)(:.*|[[:space:]].*)?$", "\\1", besked)
  if (kode %in% tillaeg_koder) kode else NULL
}
tillaeg_pg_tilstande <- c(
  "due to transaction timeout" = "25P04", "due to lock timeout" = "55P03", "could not obtain lock" = "55P03", "due to statement timeout" = "57014", "due to user request" = "57014",
  "deadlock detected" = "40P01", "could not serialize access" = "40001", "due to administrator command" = "57P01", "due to idle-in-transaction timeout" = "25P03",
  "current transaction is aborted" = "25P02", "duplicate key value violates" = "23505", "violates foreign key constraint" = "23503", "violates check constraint" = "23514",
  "null value in column" = "23502", "permission denied" = "42501", "violates row-level security" = "42501", "invalid input syntax" = "22P02", "division by zero" = "22012")
# Med disse koder lukker serveren forbindelsen: den blev bedt om det, den går ned, eller en tidsgrænse for hele transaktionen eller sessionen er nået.
tillaeg_lukker <- "^(08...|57P0[1235]|25P0[34])$"
# Den linje i CONTEXT, der kun siger, hvor i en funktion fejlen kom. Alle andre linjer kan citere en sætning med værdier i.
tillaeg_kodelinje <- "^PL/pgSQL function [A-Za-z0-9_.]+(\\([A-Za-z0-9_ ,.\\[\\]\"]*\\))? line [0-9]+ at [A-Za-z ]+$"

# En fejl i sine led, uanset hvordan den er dannet: {art, besked, sqlstate, detail, context, rest, raa}. Kun her læses en fejls tekst. RPostgres indtil 1.4
# giver serverens fejl som én tekst med »ERROR:« og »DETAIL:«. Fra 1.5.0 er den en betingelse med felter, og teksten har ingen af ordene.
# `art` er »server« (basen sagde nej, og forbindelsen er åben), »tabt«, »afbrudt« (fra tastaturet) eller »andet«: en fejl i R selv, hvor ingen ved det.
tillaeg_led <- function(betingelse) {
  # En tekst, der er klippet midt i et tegn, kan R ikke søge i. De ødelagte bytes vises som <f8>.
  ren <- function(v) iconv(paste(v, collapse = "\n"), "UTF-8", "UTF-8", sub = "byte")
  raa <- gsub("\033\\[[0-9;]*m", "", ren(conditionMessage(betingelse)))
  felt <- function(navn) { v <- betingelse[[navn]]; if (is.character(v) && length(v) && !anyNA(v)) ren(v) }
  uden_trin <- sub("^[^:\n]{1,80} : ", "", raa, perl = TRUE)
  linjer <- strsplit(uden_trin, "\n", fixed = TRUE)[[1L]]
  linjer <- if (length(linjer)) linjer else ""
  sqlstate <- if (inherits(betingelse, "RPostgres_error")) felt("sqlstate")
  if (!is.null(sqlstate)) {
    # Efter serverens egne ord følger felterne som punkter, det første altid SQLSTATE.
    foerste_punkt <- grep("^[^ ]{1,8} SQLSTATE: ", linjer)
    besked <- if (length(foerste_punkt)) linjer[seq_len(max(foerste_punkt[[1L]] - 1L, 1L))] else linjer
    context <- strsplit(paste0(felt("context"), ""), "\n", fixed = TRUE)
    context <- if (length(context)) context[[1L]] else character()
    # En RAISE i en funktion kan selv vælge en af de koder, og en hjælpeproces' FATAL sendes videre som en almindelig fejl. Så er forbindelsen åben.
    lukker <- grepl(tillaeg_lukker, sqlstate) && is.null(tillaeg_kode(besked[[1L]])) && !any(grepl("(RAISE|parallel worker)$", context[seq_len(min(1L, length(context)))]))
    return(list(art = if (lukker) "tabt" else "server", besked = besked[[1L]], sqlstate = sqlstate, detail = felt("detail"), context = context, raa = raa,
      rest = c(besked[-1L], unlist(lapply(c("hint", "position", "internal_query", "internal_position", "schema", "table", "column", "datatype", "constraint", "warnings"), felt)))))
  }
  if (grepl("^(ERROR|FATAL|PANIC):", uden_trin)) {
    besked <- sub("^[A-Z]+:\\s*", "", linjer[[1L]])
    led <- "rest"; dele <- list(rest = character(), DETAIL = character(), CONTEXT = character())
    for (l in linjer[-1L]) {
      navn <- regmatches(l, regexpr("^(DETAIL|CONTEXT|HINT|QUERY|LOCATION|LINE [0-9]+)(?=:)", l, perl = TRUE))
      if (length(navn)) led <- if (navn %in% names(dele)) navn else "rest"
      dele[[led]] <- c(dele[[led]], if (led == "rest") l else sub(paste0("^", led, ":\\s*"), "", l))
    }
    kendt <- names(tillaeg_pg_tilstande)[vapply(names(tillaeg_pg_tilstande), grepl, TRUE, x = besked, fixed = TRUE)]
    return(list(art = if (startsWith(uden_trin, "ERROR:")) "server" else "tabt", besked = besked, sqlstate = if (length(kendt)) tillaeg_pg_tilstande[[kendt[[1L]]]],
      detail = if (length(dele$DETAIL)) paste(dele$DETAIL, collapse = "\n"), context = dele$CONTEXT[nzchar(dele$CONTEXT)], rest = dele$rest[nzchar(trimws(dele$rest))], raa = raa))
  }
  # libpq's egne fejl har intet SQLSTATE: forbindelsen røg, eller den kom aldrig i stand. Et »FATAL:« længere inde i teksten kan være serverens sidste ord.
  libpq <- inherits(betingelse, "RPostgres_error") ||
    grepl("^(Failed to|Lost connection|COPY returned error|Connection error|select\\(\\)|connection to server|could not (connect|translate|receive|send)|server closed|SSL )", raa, ignore.case = TRUE)
  kendt <- names(tillaeg_pg_tilstande)[vapply(names(tillaeg_pg_tilstande), grepl, TRUE, x = raa, fixed = TRUE)]
  list(art = if (grepl("^Interrupted\\.", raa)) "afbrudt" else if (libpq) "tabt" else "andet", besked = linjer[[1L]], rest = linjer[-1L], raa = raa,
    sqlstate = if (libpq && grepl("FATAL: ", raa, fixed = TRUE) && length(kendt)) tillaeg_pg_tilstande[[kendt[[1L]]]])
}

# Det, resten af programmet får at vide om en fejl: {art, kode, detalje, sqlstate, skjult}. `skjult` er hele teksten, når noget i den ikke må vises; ellers NULL.
# Kan fejlen ikke læses, ved ingen, hvad der skete, så forbindelsen tæller som tabt; så slår programmet status op.
tillaeg_laes_fejl <- function(betingelse) tryCatch({
  if (inherits(betingelse, "tillaeg_stop"))
    return(list(art = if (inherits(betingelse, "tillaeg_afbrudt")) "afbrudt" else "program", kode = conditionMessage(betingelse), detalje = betingelse$detalje,
                sqlstate = betingelse$sqlstate, skjult = betingelse$skjult))
  led <- tillaeg_led(betingelse)
  kode <- tillaeg_kode(led$besked)
  if (is.null(kode)) return(list(art = led$art, kode = if (led$art == "afbrudt") "TILLAEG_AFBRUDT" else "TILLAEG_UKENDT_FEJL", detalje = "", sqlstate = led$sqlstate, skjult = led$raa))
  detalje <- if (is.null(led$detail)) list(tekst = "", sqlstate = NULL, rest = FALSE) else tillaeg_ren_detalje(kode, led$detail, betingelse$elementer)
  # P0001 er enhver RAISE uden sin egen SQLSTATE og siger intet, når koden er der.
  sqlstate <- c(detalje$sqlstate, setdiff(led$sqlstate, "P0001"), if (kode == "TILLAEG_LAAS_OPTAGET") "55P03")
  skjult <- led$besked != kode || detalje$rest || length(led$rest) || !all(grepl(tillaeg_kodelinje, led$context, perl = TRUE))
  # En kode fra apply_reimport_helpers.R er programmets egen og siger intet om, at forbindelsen er tabt.
  list(art = if (led$art == "andet") "program" else led$art, kode = kode, detalje = detalje$tekst, sqlstate = if (length(sqlstate)) sqlstate[[1L]], skjult = if (skjult) led$raa)
}, error = function(e) list(art = "tabt", kode = "TILLAEG_UKENDT_FEJL", detalje = "", skjult = "fejlen kunne ikke læses"))

# De dele af serverens DETAIL, der må vises. `rest` er sand, når noget blev udeladt.
tillaeg_ren_detalje <- function(kode, detalje, elementer = NULL) {
  svar <- function(tekst, sqlstate = NULL, rest = !identical(tekst, detalje)) list(tekst = tekst, sqlstate = sqlstate, rest = rest)
  liste <- strsplit(detalje, ", ", fixed = TRUE)[[1L]]
  hoved <- sub(":.*$", "", detalje)
  if (kode == "TILLAEG_LAAS_OPTAGET") return(svar(if (detalje %in% tillaeg_laasetrin) detalje else ""))
  if (kode == "TILLAEG_GRUNDLAG_AENDRET") return(svar(if (all(liste %in% tillaeg_dele)) detalje else ""))
  if (kode == "TILLAEG_MAAL_UGYLDIG") return(svar(if (hoved %in% tillaeg_maal_arter) hoved else ""))
  if (kode == "IMPORT_FORTRYD_AFVIGELSE") return(svar(tillaeg_afvigelser(detalje), rest = TRUE))
  alle <- strsplit(detalje, " ", fixed = TRUE)[[1L]]
  form <- c("^trin=[a-z_]{1,40}$", "^sqlstate=[0-9A-Z]{5}$", "^regel=[a-z0-9_]{1,63}$", "^tabel=[a-z_]{1,40}(\\.[a-z_]{1,63})?$",
            # Et forslag hedder altid sit uuid og et nyt mål sin sum. Importens egen nøgle vises kun, når den står i pakken.
            "^element=tillaeg:(accept|faktum|vielse|forhold):[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", "^element=tillaeg:nyt_maal:[0-9a-f]{64}$")
  ord <- alle[vapply(alle, function(o) any(vapply(form, grepl, TRUE, x = o)) || (grepl("^element=(tillaeg:(godkendelse|ny_person|ny_familie|nyt_barn)|import-(activate|hide|reverse)):", o) && sub("^element=", "", o) %in% elementer), TRUE)]
  tilstand <- sub("^sqlstate=", "", grep("^sqlstate=", ord, value = TRUE))
  svar(paste(grep("^sqlstate=", ord, value = TRUE, invert = TRUE), collapse = " "), if (length(tilstand)) tilstand[[1L]], length(ord) < length(alle))
}

# Fortrydelsens afvigelser som art, tabel og nøgle. Alt andet i dem, og enhver værdi, der ikke er et tal, et id eller en rolle, udelades.
tillaeg_afvigelser <- function(detalje) {
  liste <- tryCatch(jsonlite::fromJSON(detalje, simplifyVector = FALSE), error = function(e) NULL)
  ord <- function(v, form) if (is.character(v) && length(v) == 1L && grepl(form, v)) v
  linje <- function(a) {
    art <- ord(a[["art"]], "^[A-Z_]{1,40}$")
    if (is.null(art)) return(NULL)
    pk <- a[["pk"]] %||% a[["fra_pk"]]
    noegle <- unlist(lapply(names(pk), function(n) {
      v <- pk[[n]]
      v <- if (is.numeric(v) && length(v) == 1L) format(v, scientific = FALSE, trim = TRUE) else ord(v, "^([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|partner|barn)$")
      if (!is.null(v) && grepl("^[a-z_]{1,40}$", n)) paste0(n, "=", v)
    }))
    paste(c(art, ord(a[["tabel"]] %||% a[["fra_tabel"]], "^[a-z_]{1,40}(\\.[a-z_]{1,63})?$"), noegle), collapse = " ")
  }
  linjer <- unlist(lapply(liste, function(a) if (is.list(a)) linje(a)))
  paste(c(utils::head(linjer, 20L), if (length(linjer) > 20L) paste("og", length(linjer) - 20L, "mere")), collapse = "; ")
}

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
  # Kun et tillæg med nye har feltet; uden det er pakken, som den var.
  felter <- c(tillaeg_felter, intersect(c("nye_virkning", "skrevne_raekker"), names(pakke)))
  tillaeg_krav(reimport_named(pakke, felter) && tillaeg_kun_en(pakke$import_id, reimport_uuid) && tillaeg_kun_en(pakke$ark_sha256, reimport_hash) &&
    reimport_named(pakke$maal, tillaeg_maal_arter) && is.list(pakke$manifester) && length(pakke$manifester), "TILLAEG_PAKKE_UGYLDIG", "felter")
  tillaeg_krav(identical(pakke$formaal, formaal), "TILLAEG_PAKKE_FORMAAL", "en fortrydelse kræver --fortryd og en pakke til en fortrydelse")
  raekker <- pakke$skrevne_raekker
  tillaeg_krav(is.null(raekker) || (is.list(raekker) && length(raekker) && !is.null(names(raekker)) && all(names(raekker) %in% tillaeg_forholdstabeller) &&
    all(vapply(raekker, function(n) is.numeric(n) && length(n) == 1L && !is.na(n) && n > 0 && n == round(n), TRUE))), "TILLAEG_PAKKE_UGYLDIG", "skrevne_raekker")
  tillaeg_kraev_vaekst(pakke$forventet_vaekst, tillaeg_slags(pakke))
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
    uden_sum <- is.null(r$preview_sha256) && klasser[[nr]] == "import_reverse" && mode != "apply"
    tillaeg_krav(uden_sum || tillaeg_kun_en(r$preview_sha256, reimport_hash), "REIMPORT_PREVIEW_HASH_INVALID", paste0("manifest ", nr))
    if (mode == "apply") tillaeg_krav(is.list(r$autorisation) && tillaeg_kun_en(r$autorisation$id, reimport_uuid), "TILLAEG_AUTORISATION_MANGLER", paste0("manifest ", nr))
  }
  c(pakke[setdiff(felter, "manifester")], list(raekker = pakke$manifester, manifester = manifester, klasser = klasser,
    profiler = unique(lapply(manifester, function(m) list(source_id = m$source$id, profile_id = m$source$profile_id)))))
}

# Trinnenes orden, loftet og at pakken, godkendelsen og arket er det samme.
tillaeg_kraev_trin <- function(pakke, manifester) {
  operationer <- unlist(lapply(manifester, `[[`, "operations"), recursive = FALSE)
  trin <- vapply(operationer, function(o) strsplit(o$element_id, ":", fixed = TRUE)[[1L]][[2L]], "")
  oplysninger <- sum(trin %in% c("faktum", "vielse", "forhold"))
  tillaeg_krav(oplysninger <= tillaeg_maks_oplysninger, "TILLAEG_FOR_MANGE_OPLYSNINGER", paste(oplysninger, "oplysninger"))
  tillaeg_krav(length(unique(c(any(trin %in% c("nyt_maal", "forhold")), !is.null(pakke$skrevne_raekker), length(tillaeg_slags(pakke)) > length(tillaeg_taellinger)))) == 1L,
               "TILLAEG_PAKKE_UGYLDIG", "skrevne_raekker og optællingen af forhold hører til en pakke med forhold, og kun til den")
  nr <- match(trin, tillaeg_trin)
  tillaeg_krav(!anyNA(nr) && !is.unsorted(nr) && sum(nr == 1L) == 1L, "TILLAEG_PAKKE_UGYLDIG", "trinnenes rækkefølge")
  tillaeg_krav(!anyDuplicated(vapply(operationer, `[[`, "", "element_id")), "TILLAEG_PAKKE_UGYLDIG", "samme element to gange")
  g <- operationer[[1L]]
  tillaeg_krav(is.list(pakke$tilstand) && identical(g$ark_sha256, pakke$ark_sha256) && identical(g$tilstand_sha256, pakke$tilstand$samlet), "TILLAEG_PAKKE_MODSTRID",
               "godkendelsens ark eller tilstand er ikke pakkens")
}

tillaeg_slags <- function(pakke) c(tillaeg_taellinger, if ("forhold" %in% names(pakke$forventet_vaekst$anon$andre)) tillaeg_taellinger_forhold)

tillaeg_kraev_vaekst <- function(vaekst, slags = tillaeg_taellinger) {
  heltal <- function(v) is.numeric(v) && length(v) == 1L && !is.na(v) && v == round(v)
  ok <- reimport_named(vaekst, c("anon", "medlem")) && all(vapply(vaekst, function(l) reimport_named(l, c("nulevende", "andre")) &&
    all(vapply(l, function(t) reimport_named(t, slags) && all(vapply(t, heltal, TRUE)), TRUE)), TRUE))
  tillaeg_krav(ok, "TILLAEG_PAKKE_UGYLDIG", "forventet_vaekst")
  # En pakke, der venter, at en gæst får mere at se om nulevende, må aldrig køre, heller ikke når tællingen passer.
  tillaeg_krav(!any(unlist(vaekst$anon$nulevende) > 0), "TILLAEG_VAEKST", "pakken venter vækst om nulevende hos gæsten")
}

# --- én transaktion -------------------------------------------------------------------------------------------------

tillaeg_laes_taelling <- function(mappe) c(tillaeg_laes_dele(mappe, "tillaeg_taelling.sql"), list(nye = tillaeg_laes_dele(mappe, "tillaeg_nye_synlige.sql")))

tillaeg_laes_dele <- function(mappe, fil) {
  linjer <- readLines(file.path(mappe, fil), encoding = "UTF-8")
  del <- grep("^-- del: ", linjer)
  navne <- sub("^-- del: ", "", linjer[del])
  stopifnot(identical(utils::head(navne, 2L), c("grundlag", "taelling")), length(navne) == 2L || identical(navne[-(1:2)], "egne"))
  stats::setNames(Map(function(fra, til) paste(linjer[(fra + 1L):til], collapse = "\n"), del, c(del[-1L] - 1L, length(linjer))), navne)
}

tillaeg_grundlag_svar <- function(call, sql, maal) call("tillaeg_grundlag", sql$grundlag, jsonlite::toJSON(maal, auto_unbox = TRUE))

# `familier` er kun sat ved en måling: id'erne (eller »alle«) på de familier, hvis rækker også tælles hver for sig.
tillaeg_tael <- function(call, sql, grundlag, familier = NULL, slags = tillaeg_taellinger) {
  if (length(slags) > length(tillaeg_taellinger)) grundlag <- sub("^\\{", "{\"forhold\":true,", grundlag)
  if (!is.null(familier)) grundlag <- sub("^\\{", paste0("{\"virkningsfamilier\":", jsonlite::toJSON(if (is.numeric(familier)) I(familier) else familier, auto_unbox = TRUE), ","), grundlag)
  lapply(c(anon = "anon", medlem = "authenticated"), function(rolle) {
    t <- jsonlite::fromJSON(call("tillaeg_tael", sql$taelling, grundlag, rolle), simplifyVector = FALSE)
    tillaeg_krav(identical(t$rolle, rolle), "TILLAEG_TAELLING_ROLLE", rolle)
    tillaeg_krav(is.list(t$synlige), "TILLAEG_VAEKST", "tællingen siger ikke, hvem der kan ses")
    c(lapply(t[c("nulevende", "andre")], function(x) unlist(x)[slags]), list(synlige = as.numeric(unlist(t$synlige)), familie = t$familie))
  })
}

# De nyes egen vækst er fast nul. Den prøves med kvitteringernes id'er, før noget gemmes, og kan hverken ventes i pakken eller måles.
tillaeg_kraev_usynlige <- function(call, sql, maal, personer, familier) {
  ids <- function(v) I(as.numeric(unlist(v)))
  grundlag <- tillaeg_grundlag_svar(call, sql$nye, list(personer = ids(personer), familier = ids(familier), maalpersoner = ids(maal$personer), maalfamilier = ids(maal$familier)))
  tillaeg_krav(isTRUE(jsonlite::fromJSON(grundlag)$set == length(personer)), "TILLAEG_NY_IKKE_OPRETTET", "programmets rolle ser ikke alle nye")
  for (rolle in c("anon", "authenticated")) {
    t <- jsonlite::fromJSON(call("tillaeg_tael", sql$nye$taelling, grundlag, rolle), simplifyVector = FALSE)
    tillaeg_krav(identical(t$rolle, rolle), "TILLAEG_TAELLING_ROLLE", rolle)
    tillaeg_krav(isTRUE(t$synlige == 0), "TILLAEG_NY_SYNLIG", paste(rolle, "rækker", as.integer(t$synlige)))
  }
}

# Id'erne fra serverens kvitteringer for et trin, navngivet med elementets nøgle. Mangler der ét, kan intet prøves.
tillaeg_oprettede <- function(kvitteringer, elementer, trin, felt) {
  moenster <- paste0("^tillaeg:", trin, ":")
  ventet <- grep(moenster, elementer, value = TRUE)
  svar <- do.call(rbind, lapply(kvitteringer, function(k) k[c("element", "kvittering")]))
  i <- which(svar$element %in% ventet)
  fundet <- stats::setNames(lapply(svar$kvittering[i], function(k) jsonlite::fromJSON(k, simplifyVector = FALSE)[[felt]]), svar$element[i])
  tillaeg_krav(all(ventet %in% names(fundet)) && all(vapply(fundet[ventet], is.numeric, TRUE)), "TILLAEG_NY_IKKE_OPRETTET", trin)
  stats::setNames(as.numeric(unlist(fundet[ventet])), sub(moenster, "", ventet))
}

# Kun det, kortene forklarer: en kendt familie med et nyt medlem kan kun lukke, og en ny familie lægger højst sig selv og den kendte partners række til.
# `fortegn` -1 er fortrydelsen: spejlvendt, og en fjernet ny familie nævnes på sit id.
tillaeg_kraev_virkning <- function(raekker, kendte, fortegn) {
  ref <- function(r) paste(names(r)[[1L]], r[[1L]])
  kort <- vapply(kendte, ref, "")
  nye <- sum(startsWith(kort, "persona_key "))
  fjernede <- 0L
  for (r in raekker) {
    navn <- ref(r$familie)
    ny <- startsWith(navn, "persona_key ")
    fjernet <- fortegn < 0L && !navn %in% kort && nye > 0L && startsWith(navn, "family_id ")
    fjernede <- fjernede + fjernet
    tillaeg_krav(navn %in% kort || fjernet, "TILLAEG_VIRKNING_UFORKLARET", "ingen kort forklarer familien")
    for (laeser in c("anon", "medlem")) {
      nul <- unlist(r[[laeser]]$nulevende) * fortegn
      andre <- unlist(r[[laeser]]$andre) * fortegn
      nul <- nul[nul != 0]
      andre <- andre[andre != 0]
      ok <- if (!ny && !fjernet) all(c(nul, andre) < 0)
        else !length(nul) && all(names(andre) %in% tillaeg_ny_familie_maa) && all(andre == 1)
      tillaeg_krav(ok, "TILLAEG_VIRKNING_UFORKLARET", paste(laeser, navn))
    }
  }
  tillaeg_krav(fjernede <= nye, "TILLAEG_VIRKNING_UFORKLARET", "flere fjernede familier, end kortene har nye")
}

# Virkningen af de nye bånd: det, hver familie på kortene har flyttet sig ud over det, arket selv regner. Resten af væksten skal så passe præcis.
tillaeg_maal_virkning <- function(pakke, foer, efter, nye_familier) {
  udgiv <- identical(pakke$formaal, "udgiv")
  tal <- function(t) vapply(tillaeg_taellinger, function(k) if (is.null(t[[k]])) 0 else as.numeric(t[[k]]), 1)
  kort <- pakke$nye_virkning$familier
  nul <- list(nulevende = list(), andre = list())
  poster <- lapply(kort, function(f) {
    id <- f$familie$family_id
    if (is.null(id) && udgiv) {
      id <- unname(nye_familier[f$familie$persona_key])
      tillaeg_krav(length(id) == 1L && !is.na(id), "TILLAEG_VIRKNING_UFORKLARET", "en ny familie på kortene er ikke oprettet")
    }
    if (!is.null(id)) list(familie = f$familie, id = as.character(id), beregnet = f$beregnet)
  })
  poster <- Filter(Negate(is.null), poster)
  if (!udgiv) {
    findes <- function(t, id) sum(tal(t$medlem$familie[[id]]$nulevende)[["familier"]], tal(t$medlem$familie[[id]]$andre)[["familier"]])
    vaek <- Filter(function(id) findes(foer, id) > 0 && findes(efter, id) == 0, setdiff(names(foer$medlem$familie), vapply(poster, `[[`, "", "id")))
    poster <- c(poster, lapply(vaek, function(id) list(familie = list(family_id = as.numeric(id)), id = id, beregnet = nul)))
  }
  rest <- lapply(c(anon = "anon", medlem = "medlem"), function(laeser) lapply(c(nulevende = "nulevende", andre = "andre"), function(hvem) {
    pr <- lapply(poster, function(p) tal(efter[[laeser]]$familie[[p$id]][[hvem]]) - tal(foer[[laeser]]$familie[[p$id]][[hvem]]) - tal(p$beregnet[[hvem]]))
    uforklaret <- unname(efter[[laeser]][[hvem]] - foer[[laeser]][[hvem]]) - unname(tal(pakke$nye_virkning$beregnet[[hvem]])) - unname(Reduce(`+`, pr, 0 * tal(list())))
    forkert <- which(is.na(uforklaret) | uforklaret != 0)
    tillaeg_krav(!length(forkert), "TILLAEG_VIRKNING_UFORKLARET", paste(sprintf("%s %s %s: %s", laeser, hvem, tillaeg_taellinger[forkert], uforklaret[forkert]), collapse = "; "))
    pr
  }))
  tomt <- function(v) { v <- v[v != 0]; stats::setNames(lapply(unname(v), as.integer), names(v)) }
  raekker <- lapply(seq_along(poster), function(i) {
    r <- lapply(rest, function(l) lapply(l, function(h) tomt(h[[i]])))
    if (length(unlist(r))) c(list(familie = poster[[i]]$familie), r)
  })
  raekker <- Filter(Negate(is.null), raekker)
  tillaeg_kraev_virkning(raekker, lapply(kort, `[[`, "familie"), if (udgiv) 1L else -1L)
  raekker
}

tillaeg_kraev_forventet <- function(foer, efter, forventet) {
  afvigelser <- character()
  vaekst <- lapply(c(anon = "anon", medlem = "medlem"), function(laeser) lapply(c(nulevende = "nulevende", andre = "andre"), function(hvem) {
    maalt <- efter[[laeser]][[hvem]] - foer[[laeser]][[hvem]]
    slags <- names(forventet[[laeser]][[hvem]])
    maalt <- maalt[slags]
    ventet <- unlist(forventet[[laeser]][[hvem]])
    forkert <- which(is.na(maalt) | maalt != ventet)
    afvigelser <<- c(afvigelser, sprintf("%s %s %s: %s, ventet %s", laeser, hvem, slags[forkert], maalt[forkert], ventet[forkert]))
    as.list(maalt)
  }))
  # Et tillæg må aldrig ændre, hvem der kan ses. Bytter to personer plads, er alle antal uændrede, så personerne sammenlignes én for én.
  for (laeser in names(vaekst)) for (art in c("bliver synlig", "bliver skjult")) {
    fra <- if (art == "bliver synlig") foer else efter
    til <- if (art == "bliver synlig") efter else foer
    nye <- setdiff(til[[laeser]]$synlige, fra[[laeser]]$synlige)
    if (length(nye)) afvigelser <- c(afvigelser, sprintf("%s person %s: %s%s", laeser, art, paste(format(utils::head(nye, 20L), scientific = FALSE, trim = TRUE), collapse = ", "),
                                                         if (length(nye) > 20L) sprintf(" og %d til", length(nye) - 20L) else ""))
  }
  tillaeg_krav(!length(afvigelser), "TILLAEG_VAEKST", paste(afvigelser, collapse = "; "))
  vaekst
}

# Afslutningens egen optælling af skrevne (eller fjernede) rækker mod arkets. Den fanger også det, ingen læser kan se, fx bindingerne.
tillaeg_kraev_raekker <- function(ventet, antal) {
  tal <- function(l) vapply(tillaeg_forholdstabeller, function(t) if (is.null(l[[t]])) 0 else as.numeric(l[[t]]), 1)
  forkert <- which(tal(antal) != tal(ventet))
  tillaeg_krav(!length(forkert), "TILLAEG_VAEKST", paste(sprintf("rækker i %s: %s, ventet %s", tillaeg_forholdstabeller[forkert], tal(antal)[forkert], tal(ventet)[forkert]), collapse = "; "))
}

# Ét forsøg: en ny forbindelse og én transaktion. Kun låsekaldets egen »optaget« må give et nyt forsøg, så den får sin egen klasse her, hvor den opstår.
execute_tillaeg <- function(pakke, mode, gateway, sql, tidsgraense_ms = 360000L) {
  call <- gateway$call
  json <- function(v) if (is.null(v)) NULL else jsonlite::toJSON(v, auto_unbox = TRUE)
  udgiv <- identical(pakke$formaal, "udgiv")
  elementer <- unlist(lapply(pakke$manifester, function(m) lapply(m$operations, `[[`, "element_id")))
  nye <- !is.null(pakke$nye_virkning)
  maaling <- identical(mode, "maal")
  tillaeg_krav(!maaling || nye, "TILLAEG_VIRKNING_UFORKLARET", "pakken har ingen nye personer at måle")
  kvitteringer <- list()
  # Trinnenes kvitteringer gemmes: de nyes id'er findes kun dér.
  kald <- function(navn, ...) {
    svar <- call(navn, ...)
    if (identical(navn, "tillaeg_samlet")) kvitteringer[[length(kvitteringer) + 1L]] <<- svar
    svar
  }
  kendte <- unlist(lapply(pakke$nye_virkning$familier, function(f) f$familie$family_id))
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
    # Fortrydelsen tælles, som udgivelsen blev det: uden de personer og familier, importen selv har oprettet. Ellers ville de nye gøre de dødes familier til
    # nulevendes, og en ny familie med en kendt, der lever, ville skifte fra »andre« til »nulevende«.
    maal <- pakke$maal
    if (nye && !udgiv) {
      egne <- jsonlite::fromJSON(call("tillaeg_grundlag", sql$nye$egne, jsonlite::toJSON(list(import_id = pakke$import_id), auto_unbox = TRUE)))
      maal$uden_personer <- I(as.numeric(unlist(egne$personer)))
      maal$uden_familier <- I(as.numeric(unlist(egne$familier)))
    }
    grundlag <- tillaeg_grundlag_svar(call, sql, maal)
    virkningsfamilier <- if (maaling) { if (udgiv) as.numeric(kendte) else "alle" }
    foer <- tillaeg_tael(call, sql, grundlag, virkningsfamilier, tillaeg_slags(pakke))
    for (nr in seq_along(pakke$manifester)) {
      r <- pakke$raekker[[nr]]
      if (pakke$klasser[[nr]] == "import_activate") call("tillaeg_skrevet", pakke$import_id)
      if (is.null(r$preview_sha256)) r$preview_sha256 <- sum <- call("tillaeg_fortryd_sum", pakke$import_id)
      svar <- reimport_manifest_kerne(kald, pakke$manifester[[nr]], r$preview_sha256, if (identical(mode, "apply")) "apply" else "dry-run", r$autorisation, samlet = TRUE)
      # »already_applied« er en batch fra en tidligere kørsel. Den hører ikke til i en transaktion, der skriver det hele.
      tillaeg_krav(identical(svar$status, "finalized"), "TILLAEG_BATCH_STATUS", paste0("manifest ", nr))
    }
    call("tillaeg_koordinater")
    nye_familier <- numeric()
    if (length(grep("^tillaeg:ny_person:", elementer))) {
      nye_personer <- tillaeg_oprettede(kvitteringer, elementer, "ny_person", "person_id")
      nye_familier <- tillaeg_oprettede(kvitteringer, elementer, "ny_familie", "family_id")
      tillaeg_kraev_usynlige(call, sql, pakke$maal, nye_personer, nye_familier)
    }
    # Med nye tælles der efter med de samme nulevende som før: de nye og deres familier fandtes ikke dér, og de nye er prøvet for sig ovenfor.
    if (!nye) grundlag <- tillaeg_grundlag_svar(call, sql, maal)
    efter <- tillaeg_tael(call, sql, grundlag, if (is.numeric(virkningsfamilier)) c(virkningsfamilier, unname(nye_familier)) else virkningsfamilier, tillaeg_slags(pakke))
    virkning <- NULL
    if (maaling) {
      tillaeg_krav(!any(efter$anon$nulevende - foer$anon$nulevende > 0, na.rm = TRUE), "TILLAEG_VAEKST", "en gæst får mere at se om nulevende")
      virkning <- tillaeg_maal_virkning(pakke, foer, efter, nye_familier)
      vaekst <- lapply(c(anon = "anon", medlem = "medlem"), function(l) lapply(c(nulevende = "nulevende", andre = "andre"), function(h) as.list(efter[[l]][[h]] - foer[[l]][[h]])))
    } else vaekst <- tillaeg_kraev_forventet(foer, efter, pakke$forventet_vaekst)
    afslutning <- jsonlite::fromJSON(call("tillaeg_afslut", pakke$import_id), simplifyVector = FALSE)
    if (!is.null(pakke$skrevne_raekker)) tillaeg_kraev_raekker(pakke$skrevne_raekker, afslutning$antal)
    # Kun »apply« gemmer. En prøvekørsel og en måling rulles altid tilbage.
    call(if (identical(mode, "apply")) "commit" else "rollback")
    c(list(status = switch(mode, apply = tillaeg_slutstatus[[pakke$formaal]], maal = "målt", "prøvet"), taelling = vaekst, afslutning = afslutning,
           fortryd_preview_sha256 = sum, sekunder = round(proc.time()[["elapsed"]] - start, 1)), if (maaling) list(virkning = virkning))
  }, error = function(e) {
    # Før transaktionen er der intet at rulle tilbage. Derefter virker et ROLLBACK efter serverens og programmets eget nej, for da er forbindelsen åben. Ellers lukkes
    # den kun: RPostgres åbner tavst en ny forbindelse uden transaktion ved næste kald. Rammer ROLLBACK ikke den gamle forbindelse, var den også tabt.
    aaben <- tillaeg_laes_fejl(e)$art %in% c("program", "server")
    if (begyndt && aaben) aaben <- !inherits(try(call("rollback"), silent = TRUE), "try-error")
    if (!begyndt || !aaben) try(call("luk"), silent = TRUE)
    stop(tillaeg_maerk(e, begyndt = begyndt, tabt = !aaben, elementer = unlist(lapply(pakke$manifester, function(m) lapply(m$operations, `[[`, "element_id")))))
  }, interrupt = function(i) {
    try(call("luk"), silent = TRUE)
    stop(tillaeg_maerk(tillaeg_betingelse("TILLAEG_AFBRUDT", klasse = "tillaeg_afbrudt"), begyndt = begyndt, tabt = TRUE))
  })
}

tillaeg_maerk <- function(betingelse, ...) { maerker <- list(...); betingelse[names(maerker)] <- maerker; betingelse }

# --- hele kørslen ---------------------------------------------------------------------------------------------------

# Hvad blev der af transaktionen, da forbindelsen røg? Den nye forbindelse venter på importens første lås, så den gamle er færdig, før der læses.
tillaeg_efter_brud <- function(pakke, gateway, ventetid) tryCatch({
  gateway$call("connect")
  gateway$call("tillaeg_aktoer")
  svar <- jsonlite::fromJSON(gateway$call("tillaeg_status", pakke$import_id, pakke$profiler, ventetid), simplifyVector = FALSE)
  gateway$call("luk")
  # En udgivelse skal være dette arks. En fortrydelse gælder importen, uanset hvilket ark pakken er lavet af, så dér afgør status alene.
  if (identical(svar$status, tillaeg_slutstatus[[pakke$formaal]]) && (pakke$formaal == "fortryd" || identical(svar$ark_sha256, pakke$ark_sha256))) return("udført")
  # Kun den status, importen skal have før kørslen, viser, at intet blev skrevet. En udgivelse gælder én kørsel af importen; er den genåbnet siden, siger status intet.
  # En fortrydelses første manifest bærer selv sin status før, og serveren kræver, at den passer.
  foerste <- pakke$manifester[[1L]]
  foer <- if (pakke$formaal == "udgiv") tillaeg_startstatus else foerste$operations[[1L]]$status_foer
  if (isTRUE(svar$status %in% foer) && (pakke$formaal == "fortryd" || identical(as.integer(svar$koersel), as.integer(foerste$koersel)))) "intet" else "ukendt"
}, error = function(e) "ukendt")

koer_tillaeg <- function(pakke, mode, ny_gateway, sql, skriv = function(...) cat(..., "\n", sep = ""), sov = Sys.sleep, forsoeg = 3L, pause = 5, tidsgraense_ms = 360000L) {
  # Sand, fra en skrivende kørsel begynder, til det vides, at den intet gemte. Afgør, hvad en afbrydelse fra tastaturet må sige.
  maaske_gemt <- FALSE
  # Kørslens svar, fra det er kendt. Så er det svaret, også når en linje undervejs ikke kan skrives eller bliver afbrudt.
  faerdig <- NULL
  linje <- function(...) tryCatch(skriv(...), error = function(e) NULL)
  tryCatch({
    for (nr in seq_len(forsoeg)) {
      linje("FORSØG ", nr, " af ", forsoeg)
      maaske_gemt <- identical(mode, "apply")
      svar <- tryCatch(execute_tillaeg(pakke, mode, ny_gateway(), sql, tidsgraense_ms), error = identity)
      if (!inherits(svar, "condition")) return(faerdig <- c(svar, list(forsoeg = nr)))
      if (!isTRUE(svar$tabt) || !isTRUE(svar$begyndt)) maaske_gemt <- FALSE
      if (!inherits(svar, "tillaeg_laas_optaget") || isTRUE(svar$tabt)) break
      linje("OPTAGET ", svar$detalje, ": intet er skrevet", if (nr < forsoeg) paste0("; prøver igen om ", pause, " sekunder"))
      if (nr < forsoeg) sov(pause)
    }
    if (!isTRUE(svar$tabt)) stop(svar)
    fejl <- tillaeg_laes_fejl(svar)
    kode <- if (identical(fejl$sqlstate, "25P04")) "TILLAEG_TIDSGRAENSE" else if (fejl$art == "tabt") "TILLAEG_FORBINDELSE_AFBRUDT" else fejl$kode
    if (maaske_gemt) {
      udfald <- tillaeg_efter_brud(pakke, ny_gateway(), paste0(tidsgraense_ms + 5000L, "ms"))
      if (udfald == "udført") {
        faerdig <- list(status = tillaeg_slutstatus[[pakke$formaal]], forsoeg = nr)
        linje("AFBRUDT: forbindelsen røg, men basen har gemt alt")
        return(faerdig)
      }
      if (udfald == "ukendt") kode <- "TILLAEG_STATUS_UKENDT"
    }
    stop(tillaeg_maerk(tillaeg_betingelse(kode, if (kode == "TILLAEG_STATUS_UKENDT") "" else "intet er skrevet", sqlstate = fejl$sqlstate), skjult = fejl$skjult))
  }, interrupt = function(i) if (!is.null(faerdig)) faerdig else stop(if (maaske_gemt) tillaeg_betingelse("TILLAEG_STATUS_UKENDT") else tillaeg_betingelse("TILLAEG_AFBRUDT", "intet er skrevet")))
}

# Kun tal, id'er, summer og ord fra programmet kommer med i svaret. Alt andet fra basen er skjult, også hvis serveren en dag lægger mere i sit svar.
tillaeg_ren <- function(v) {
  ren <- function(tekst) ifelse(grepl("^([a-zæøå_.]{1,63}|[0-9a-f-]{36}|[0-9a-f]{64})?$", tekst), tekst, "(skjult)")
  if (!is.null(names(v))) names(v) <- ifelse(grepl("^[a-zæøå][a-zæøå0-9_.]{0,62}$", names(v)), names(v), "(skjult)")
  if (is.list(v)) lapply(v, tillaeg_ren) else if (is.character(v)) ren(v) else v
}

# Udskriften til skærmen. Er modtageren først væk, siger R det kun ved den første linje og taber de næste i stilhed; derfor huskes det her.
tillaeg_udskrift <- function(ud = function(...) cat(..., "\n", sep = "")) {
  lukket <- FALSE
  function(...) {
    if (lukket) stop("udskriften er lukket")
    lukket <<- TRUE
    ud(...)
    lukket <<- FALSE
  }
}

# Svaret, som det skrives ud. Væksten er lig den ventede; kun det, der voksede, er med.
tillaeg_vis <- function(svar) {
  if (!is.null(svar$taelling)) svar$taelling <- lapply(svar$taelling, function(laeser) lapply(laeser, function(t) Filter(function(n) n != 0, t)))
  foerst <- intersect(c("status", "formaal", "import_id"), names(svar))
  ud <- tillaeg_ren(svar[c(foerst, setdiff(names(svar), c(foerst, "virkning")))])
  # De målte tal skal kunne kopieres til arket. De bygges kun af tal og af nøgler fra pakkens egne elementer.
  if (!is.null(svar$virkning)) {
    tom <- stats::setNames(list(), character())
    ud$virkning <- lapply(svar$virkning, function(r) lapply(r, function(l) if (is.null(l$nulevende)) l else lapply(l, function(t) if (length(t)) t else tom)))
  }
  jsonlite::toJSON(ud, auto_unbox = TRUE, pretty = TRUE, null = "null")
}

# Alt, der kan gå galt efter dette punkt, også i R selv, ender som én linje med en kode. Returnerer programmets exitkode: 0, når svaret er skrevet ud; 1, når
# kørslen stoppede; 3 (gemt) og 4 (prøvet), når den lykkedes, men svaret ikke kom ud. Koden er rigtig, også når stderr heller ikke kan skrives.
tillaeg_hovedprogram <- function(koer, mappe, skriv = function(...) cat(..., "\n", sep = ""), skriv_fejl = function(...) cat(..., "\n", sep = "", file = stderr())) {
  svar <- NULL
  stop_linje <- function(...) tryCatch(skriv_fejl("STOP ", ...), error = function(e) NULL, interrupt = function(i) NULL)
  uden_svar <- function() {
    # Kun en prøvekørsel svarer »prøvet«.
    kode <- if (isTRUE(svar$status %in% c("prøvet", "målt"))) "TILLAEG_PROEVET_UDEN_SVAR" else "TILLAEG_GEMT_UDEN_SVAR"
    stop_linje(kode, ": ", tillaeg_forklaring[[kode]])
    if (kode == "TILLAEG_GEMT_UDEN_SVAR") 3L else 4L
  }
  tryCatch(withCallingHandlers({
    svar <- koer()
    tekst <- tillaeg_vis(svar)
    skriv(tekst)
    0L
  }, warning = function(w) invokeRestart("muffleWarning"), message = function(m) invokeRestart("muffleMessage")), error = function(e) {
    if (!is.null(svar)) return(uden_svar())
    fejl <- tillaeg_laes_fejl(e)
    forklaring <- if (fejl$kode %in% names(tillaeg_forklaring)) tillaeg_forklaring[[fejl$kode]] else ""
    dele <- c(fejl$detalje, if (!is.null(fejl$sqlstate)) paste("SQLSTATE", fejl$sqlstate) else if (fejl$kode == "TILLAEG_UKENDT_FEJL") "SQLSTATE ukendt", forklaring)
    if (!is.null(fejl$skjult)) {
      sti <- tillaeg_gem_fejl(fejl$skjult, mappe)
      dele <- c(dele, if (is.null(sti)) "fejlens tekst kunne ikke gemmes" else paste0("fejlens tekst kan rumme navne og står kun i ", sti))
    }
    stop_linje(paste(c(fejl$kode, dele[nzchar(dele)]), collapse = ": "))
    1L
  }, interrupt = function(i) {
    if (!is.null(svar)) return(uden_svar())
    # koer_tillaeg svarer selv på en afbrydelse. Her er programmet ved at læse pakken.
    stop_linje("TILLAEG_AFBRUDT: ", tillaeg_forklaring[["TILLAEG_AFBRUDT"]], "; var kørslen begyndt, så læs red_tillaeg_status først")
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
    con <- DBI::dbConnect(RPostgres::Postgres(), dbname = miljoe("PGDATABASE"), host = miljoe("PGHOST"), port = miljoe("PGPORT"), user = miljoe("PGUSER"), password = miljoe("PGPASSWORD"),
      keepalives_idle = "30", keepalives_interval = "10", keepalives_count = "3")   # som apply_reimport.R: en død forbindelse skal fejle, ikke hænge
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
  uden_vaerdi <- c("--dry-run", "--apply", "--maal-virkning", "--fortryd", "--lokal-kopi")
  vaerdi <- function(flag) args[match(flag, args) + 1L]
  pakkefil <- vaerdi("--tillaeg")
  skriv <- tillaeg_udskrift()
  tillaeg_hovedprogram(mappe = if (is.na(pakkefil)) "" else dirname(pakkefil), skriv = skriv, koer = function() {
    ved <- match(med_vaerdi, args)
    ok <- !anyNA(ved) && !anyDuplicated(args[grepl("^--", args)]) && all(args[-c(ved, ved + 1L)] %in% uden_vaerdi) &&
      !anyNA(args[ved + 1L]) && !any(grepl("^--", args[ved + 1L])) && sum(c("--dry-run", "--apply", "--maal-virkning") %in% args) == 1L
    tillaeg_krav(ok, "REIMPORT_CLI_INVALID", "flagene er forkerte")
    # Målingen prøves, før noget læses, så den aldrig kan nå en anden base end en lokal kopi.
    tillaeg_krav(!"--maal-virkning" %in% args || "--lokal-kopi" %in% args, "TILLAEG_VIRKNING_KRAEVER_KOPI")
    mode <- if ("--apply" %in% args) "apply" else if ("--maal-virkning" %in% args) "maal" else "dry-run"
    maal_felter <- c("base", "base_oid", "system_identifier")
    maalfil <- vaerdi("--forventet-maal")
    tillaeg_krav(isTRUE(file.exists(maalfil)), "REIMPORT_CLI_INVALID", "--forventet-maal er ikke en fil")
    maal <- jsonlite::parse_json(paste(readLines(maalfil, warn = FALSE), collapse = "\n"), simplifyVector = FALSE)
    tillaeg_krav(reimport_named(maal, maal_felter) && all(vapply(maal, is.character, TRUE)), "REIMPORT_CLI_INVALID", "--forventet-maal har forkerte felter")
    pakke <- tillaeg_laes_pakke(pakkefil, vaerdi("--pakke-sha256"), mode, if ("--fortryd" %in% args) "fortryd" else "udgiv")
    forbind <- tillaeg_forbindelse(script_dir, maal[maal_felter], "--lokal-kopi" %in% args)
    # Intet arbejde efter kørslen: en fejl dér ville skjule, at basen har gemt.
    c(pakke[c("formaal", "import_id")], koer_tillaeg(pakke, mode, function() new_reimport_dbi_gateway(forbind), tillaeg_laes_taelling(script_dir), skriv))
  })
}
