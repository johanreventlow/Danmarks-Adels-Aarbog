# #883 (B9): en redaktør lukker fortrydelsesfristen for én udgivet import. Hentes af apply_reimport.R, når det får --luk-frist <importnøgle>.
# Handlingen kan ikke gøres om, så den kræver en rigtig terminal, og at redaktøren skriver nøglen og en kode, der først laves lige før spørgsmålet.
# Svaret kan derfor ikke være tastet eller indsat på forhånd. Der er intet flag og ingen miljøvariabel, der springer spørgsmålet over eller fastlægger koden.
# Udskriften viser basen, importens navn, udgivelsesdagen og antal oprettede personer, aldrig personers navne og aldrig bruger eller adgangskode.

luk_frist_advarsel <- "Importen kan derefter aldrig fortrydes. Fejl skal rettes person for person."

luk_frist_kode <- function() sprintf("%04d", sample.int(10000L, 1L) - 1L)

# gateway: hent(noegle) giver list(base, vaert) og, når nøglen findes, også id, navn, status, udgivet, grund, personer og koersel; luk(id, noegle, koersel) giver serverens
# svar og lukker kun den kørsel, der blev vist. `spoerg` læser svaret; `kode` er kun et argument, så prøven kan kende den.
# Giver exit-koden: 0, når fristen er lukket (nu eller i forvejen), ellers 1.
luk_frist <- function(noegle, terminal, gateway, spoerg, skriv = function(...) cat(..., "\n", sep = ""), kode = luk_frist_kode) {
  if (!isTRUE(terminal)) {
    skriv("--luk-frist skal køres i en terminal, hvor du selv kan svare. Intet er ændret.")
    return(1L)
  }
  import <- gateway$hent(noegle)
  skriv("Database:           ", import$base, " på ", if (length(import$vaert) && !is.na(import$vaert) && nzchar(import$vaert)) import$vaert else "lokal socket")
  if (is.null(import$id)) {
    skriv("Der findes ingen import med den nøgle. Intet er ændret.")
    return(1L)
  }
  if (!is.na(import$grund)) {
    skriv("Fristen for ", noegle, " er allerede lukket (", import$grund, "). Intet er ændret.")
    return(0L)
  }
  if (!identical(import$status, "publiceret")) {
    skriv("Kun en udgivet import har en frist, der kan lukkes. ", noegle, " har status ", import$status, ". Intet er ændret.")
    return(1L)
  }
  skriv("Import:             ", import$navn)
  skriv("Udgivet:            ", import$udgivet)
  skriv("Oprettede personer: ", import$personer)
  skriv(luk_frist_advarsel)
  forventet <- paste(noegle, kode())
  svar <- spoerg(paste0("Skriv \"", forventet, "\" for at lukke fristen: "))
  if (!identical(svar, forventet)) {
    skriv("Svaret er ikke importnøglen og koden. Intet er ændret.")
    return(1L)
  }
  resultat <- gateway$luk(import$id, noegle, import$koersel)
  skriv("Fristen er lukket (", resultat$grund, ").")
  0L
}

# Spørger på skærmen og læser én linje fra programmets egen indgang (readline() svarer altid tomt under Rscript).
luk_frist_spoerg <- function(tekst) {
  cat(tekst)
  flush(stdout())
  ind <- file("stdin")
  on.exit(close(ind))
  readLines(ind, n = 1L, warn = FALSE)
}

# Aktøren sættes i hver transaktion, som for runneren: DAA_REIMPORT_ACTOR_ID eller den ene redaktør. Serveren kræver selv rollen.
luk_frist_gateway <- function(con) {
  i_transaktion <- function(kode) DBI::dbWithTransaction(con, {
    query <- function(sql, params = NULL) DBI::dbGetQuery(con, sql, params = params)
    aktoer <- Sys.getenv("DAA_REIMPORT_ACTOR_ID")
    if (!nzchar(aktoer)) aktoer <- resolve_import_actor(query)
    if (!reimport_uuid(aktoer)) stop_reimport("REIMPORT_ACTOR_REQUIRED")
    query("SELECT set_config('request.jwt.claim.sub',$1,true)", list(aktoer))
    kode(query)
  })
  list(
    hent = function(noegle) i_transaktion(function(query) {
      r <- query(paste(
        "SELECT i.id::text AS id, concat_ws(', ', nullif(s.titel,''), nullif(s.udgave,''), i.import_key) AS navn, i.status,",
        "to_char(i.publiceret_at AT TIME ZONE 'Europe/Copenhagen','DD.MM.YYYY') AS udgivet, i.vindue_lukket_grund AS grund,",
        "cardinality(private.import_personer(i.id)) AS personer, i.koersel",
        "FROM private.creation_import i JOIN public.source s ON s.id=i.source_id WHERE i.import_key=$1"), list(noegle))
      # Basen er den, serveren selv nævner, og værten den, forbindelsen faktisk går til, ikke den, miljøet bad om.
      c(if (nrow(r)) as.list(r), list(base = query("SELECT current_database() AS base")$base, vaert = DBI::dbGetInfo(con)$host))
    }),
    luk = function(id, noegle, koersel) i_transaktion(function(query)
      jsonlite::fromJSON(query("SELECT public.red_luk_import_vindue_nu($1::uuid,$2,$3::integer)::text AS svar", list(id, noegle, koersel))$svar[[1L]])))
}

# Kun koden vises af en fejl fra basen. Indtil selve lukningen er sendt, er intet forsøgt.
luk_frist_cli <- function(noegle, connection_factory, terminal = isatty(stdin())) {
  if (!terminal) return(luk_frist(noegle, FALSE, NULL, NULL))
  forsoegt <- FALSE
  tryCatch({
    con <- connection_factory()
    on.exit(DBI::dbDisconnect(con))
    gateway <- luk_frist_gateway(con)
    send <- gateway$luk
    gateway$luk <- function(...) {
      forsoegt <<- TRUE
      send(...)
    }
    luk_frist(noegle, terminal, gateway, luk_frist_spoerg)
  }, error = function(e) {
    kode <- regmatches(conditionMessage(e), regexpr("(IMPORT|REIMPORT|KAEDE)_[A-Z_]+", conditionMessage(e)))
    cat(if (length(kode)) kode else "LUK_FRIST_FEJL", if (forsoegt) ": fristen blev ikke bekræftet lukket. Kør kommandoen igen for at se, hvordan importen står."
      else ": Intet er forsøgt, og intet er ændret. Tjek, at forbindelsen går til den rigtige base.", "\n", sep = "")
    1L
  })
}
