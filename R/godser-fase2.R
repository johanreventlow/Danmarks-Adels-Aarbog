# Godsernes oprydning, fase 2 (#471): udfør projektejerens godkendte plan_fase2.json (fra
# `python3 -I tools/godser-471/fase2.py --flet <svar.json> --plan-ud <plan_fase2.json>`) gennem redaktørens RPC'er i
# blokken godser-fase2 (db-migrations.sql), så hver ændring står i historikken og kan fortrydes.
#
# Rækkefølgen er fast: FØRST red_nulstil_erhvervelsesmaade over nulstil_erhverv (bidder à højst 2000, hver bid sit eget
# ændringssæt), SÅ red_ret_ejerforhold for hver ret-post (ét ændringssæt pr. række; app.change_set_id nulstilles mellem
# kaldene, som i fase 1). Fortryd sammenligner hele relationsrækken med sættets efter-tilstand; derfor skal
# erhvervelsesmåden være nulstillet, FØR rækkesættene logger rækken, ellers kan ét rækkesæt ikke fortrydes uden force.
# Fortrydelse: rækkesættene baglæns, derefter nulstillingssættene baglæns (docs/runbooks/2026-11-30-godser-fase2-fortryd.md).
#
# Hele planen køres i ÉN transaktion; kontrollen køres i samme transaktion før COMMIT, og fejler én, rulles alt tilbage.
#
# Før der skrives: planfilens sha256 = PLAN_GODKENDT_SHA256 (tom = kun --db mod en lokal g471f2_…-base); planens
# kilde_hash (alle tre nøgler) = basens, både før og inde i transaktionen efter låsene. estate/relation er fase 1's
# udtryk (hentet fra R/godser-fase1.R); fase2 er SQL_KILDE_HASH_FASE2, som R ikke holder en kopi af, men henter med
# `python3 -I tools/godser-471/fase2.py --print-hash-sql` (én kilde, ren ASCII). Udtrykket kalder person_gruppe_skjult
# og læser tabeller med RLS, så forbindelsens rolle skal være ejer-klassen (ingen RLS, EXECUTE på funktionen); ellers
# ville den lydløst hashe et udsnit, og scriptet stopper.
#
# Ingen genkørsel: efter en gennemført kørsel passer kilde_hash ikke længere, og scriptet stopper uden at skrive
# (red_ret_ejerforhold afviser en uændret række, så en anden kørsel kan ikke være en no-op).
#
# Samtidighed som fase 1: fortryd/slet-låsen (delt) tages på sessionen før BEGIN; REPEATABLE READ; tabellåse (SHARE ROW
# EXCLUSIVE) på de tabeller, hash og kontrol læser, straks efter BEGIN; lock_timeout 10 s og statement_timeout 110 s.
#
# Brug (fra repo-roden):
#   Rscript R/godser-fase2.R --db <g471f2_…> [--plan <sti>] [--plan-sha <h>] [--log <sti>]
#                                       # lokal base over standard-socket'en: kører planen og COMMITTER (prøve af hel
#                                       # kørsel og fortryd); --plan-sha erstatter konstanten, kun lokalt
#   Rscript R/godser-fase2.R --db <g471f2_…> --proev-binding   # lokalt, men ROLLBACK
#   Rscript R/godser-fase2.R --proev-binding   # prod: hele planen, kontrol, ROLLBACK (kræver PLAN_GODKENDT_SHA256)
#   Rscript R/godser-fase2.R --jeg-mener-det   # prod: skriver (kræver PLAN_GODKENDT_SHA256)
# Loggen (id'er og tal, ingen navne eller tekst) skrives ved prod-kørsler til ~/.private/godser-471/ (chmod 600),
# lokalt kun med --log.

godser_f2_rod <- function() {
  for (k in c(getOption("godser.rod"), ".")) {
    if (file.exists(file.path(k, "R", "godser-fase1.R")) && file.exists(file.path(k, "tools", "godser-471", "fase2.py"))) {
      return(normalizePath(k))
    }
  }
  stop("ROD: kør fra repo-roden (R/godser-fase1.R og tools/godser-471/fase2.py findes ikke her)", call. = FALSE)
}

# Fase 1's byggesten genbruges (samme lås, samme fejlklassifikation, samme forbindelse, samme estate/relation-hash).
GODSER_F1 <- local({
  e <- new.env()
  sys.source(file.path(godser_f2_rod(), "R", "godser-fase1.R"), envir = e)
  e
})
invisible(list2env(mget(c("godser_stop", "laes_plan", "er_id", "id_tekst", "tekst_eller_na", "ids_param", "klassificer_fejl",
                "med_fortryd_laas", "frigiv_laas", "tjek_samme_session", "tjek_pooler_port", "forbind",
                "GODSER_REDAKTOER_UUID"), envir = GODSER_F1), envir = environment()))

# Projektejerens godkendte plan. IKKE SAT: planen findes først, når arket er besvaret. Sæt den til planfilens sha256
# (står i planens udskrift), når projektejeren har godkendt netop den fil. Tom = kun --db mod en lokal base.
PLAN_GODKENDT_SHA256 <- ""

FASE2_ROLLER <- c("ejer", "medejer", "panthaver", "forpagter", "lejer")
BESIDDELSER <- c("ejer", "medejer", "panthaver")
NULSTIL_BID <- 2000L
LOKAL_PREFIKS <- "^g471f2_"
# Tabellerne, hash og kontrol læser (RLS må ikke gælde for rollen), og som låses under kørslen.
HASH_TABELLER <- c("estate", "relation", "person", "assertion", "conclusion", "citation", "haendelse")

GODSER_RPC_F2 <- list(
  red_nulstil_erhvervelsesmaade = c(p_relation_ids = "bigint[]"),
  red_ret_ejerforhold = c(p_relation_id = "bigint", p_rolle = "text", p_periode_raw = "text")
)

GODS_WHERE <- sprintf("subjekt_type = 'person' AND objekt_type = 'estate' AND rolle IN (%s)",
                      paste0("'", FASE2_ROLLER, "'", collapse = ","))

# ---------------------------------------------------------------------------------------------------------------
# Hash-udtrykkets ene kilde og rollen
# ---------------------------------------------------------------------------------------------------------------

valider_hash_sql <- function(tekst, status) {
  if (!identical(as.integer(status), 0L)) godser_stop("HASH_SQL", "fase2.py --print-hash-sql fejlede (status %s)", status)
  if (!length(tekst) || !nzchar(trimws(tekst))) godser_stop("HASH_SQL", "fase2.py --print-hash-sql gav intet")
  if (any(charToRaw(tekst) >= as.raw(128L))) godser_stop("HASH_SQL", "SQL_KILDE_HASH_FASE2 er ikke ren ASCII")
  if (!grepl("md5(", tekst, fixed = TRUE)) godser_stop("HASH_SQL", "fase2.py --print-hash-sql gav ikke et md5-udtryk")
  tekst
}

hent_hash_sql_fase2 <- function(rod = godser_f2_rod(), python = Sys.which("python3")) {
  if (!nzchar(python)) godser_stop("HASH_SQL", "python3 findes ikke; SQL_KILDE_HASH_FASE2 kan ikke hentes fra fase2.py")
  ud <- suppressWarnings(system2(python, c("-I", shQuote(file.path(rod, "tools", "godser-471", "fase2.py")),
                                           "--print-hash-sql"), stdout = TRUE, stderr = ""))
  status <- attr(ud, "status")
  valider_hash_sql(paste(ud, collapse = "\n"), if (is.null(status)) 0L else status)
}

# r: list(rolle, fn = EXECUTE på person_gruppe_skjult, rls = navngiven logisk vektor: row_security_active pr. tabel).
tjek_hash_rolle <- function(r) {
  if (!isTRUE(r$fn)) {
    godser_stop("HASH_ROLLE", "rollen %s må ikke kalde public.person_gruppe_skjult; kilde_hash kræver ejer-rollen (som fase2.py's psql)",
                r$rolle)
  }
  med_rls <- names(r$rls)[is.na(r$rls) | r$rls]
  if (length(med_rls)) {
    godser_stop("HASH_ROLLE", "RLS gælder for rollen %s på %s; kilde_hash ville lydløst hashe et udsnit. Brug ejer-rollen",
                r$rolle, paste(med_rls, collapse = ", "))
  }
  TRUE
}

hent_hash_rolle <- function(con) {
  rls <- vapply(HASH_TABELLER, function(t) {
    DBI::dbGetQuery(con, "SELECT row_security_active($1::regclass) AS a", params = list(paste0("public.", t)))$a[[1]]
  }, logical(1))
  list(rolle = DBI::dbGetQuery(con, "SELECT current_user::text AS r")$r[[1]],
       fn = DBI::dbGetQuery(con, "SELECT has_function_privilege('public.person_gruppe_skjult(bigint)', 'EXECUTE') AS f")$f[[1]],
       rls = rls)
}

hent_kilde_hash_f2 <- function(con, hash_sql) {
  en <- function(sql) { v <- DBI::dbGetQuery(con, sql)[[1]][[1]]; if (is.null(v)) NA_character_ else as.character(v) }
  list(estate = en(GODSER_F1$SQL_HASH_ESTATE), relation = en(GODSER_F1$SQL_HASH_RELATION), fase2 = en(hash_sql))
}

# ---------------------------------------------------------------------------------------------------------------
# Planen (ingen DB)
# ---------------------------------------------------------------------------------------------------------------

valider_plan_form_f2 <- function(plan) {
  if (!identical(suppressWarnings(as.integer(plan$version)), 1L)) godser_stop("PLAN_FORM", "ukendt version %s", format(plan$version))
  for (k in c("estate", "relation", "fase2")) {
    v <- plan$kilde_hash[[k]]
    if (!is.character(v) || length(v) != 1L || !nzchar(v)) godser_stop("PLAN_FORM", "planen mangler kilde_hash.%s", k)
  }
  g <- plan$grundlag
  if (!is.list(g) || !is.character(g$plan_forslag_sha256) || !is.character(g$svar_sha256)) {
    godser_stop("PLAN_FORM", "planen mangler grundlag (sha256 af forslag og svar)")
  }
  if (!("nulstil_erhverv" %in% names(plan)) || !is.list(plan$nulstil_erhverv)) {
    godser_stop("PLAN_FORM", "planen mangler listen nulstil_erhverv (den nulstilles før ret)")
  }
  if (!all(vapply(plan$nulstil_erhverv, er_id, logical(1)))) godser_stop("PLAN_FORM", "nulstil_erhverv har et ugyldigt id")
  nul <- vapply(plan$nulstil_erhverv, id_tekst, character(1))
  if (anyDuplicated(nul)) godser_stop("PLAN_FORM", "nulstil_erhverv har relation %s flere gange", nul[duplicated(nul)][1])
  if (!("ret" %in% names(plan)) || !is.list(plan$ret)) godser_stop("PLAN_FORM", "planen mangler listen ret")
  for (o in plan$ret) {
    if (!is.list(o) || !er_id(o$relation)) godser_stop("PLAN_FORM", "ret med ugyldigt relation-id")
    id <- id_tekst(o$relation)
    if (!is.character(o$rolle) || length(o$rolle) != 1L || !(o$rolle %in% FASE2_ROLLER)) {
      godser_stop("PLAN_FORM", "ret relation %s: ukendt rolle %s (mulige: %s)", id, format(o$rolle), paste(FASE2_ROLLER, collapse = ", "))
    }
    if (!("periode" %in% names(o))) godser_stop("PLAN_FORM", "ret relation %s mangler periode (null = ingen periode)", id)
    if (!is.null(o$periode)) {
      if (!is.character(o$periode) || length(o$periode) != 1L || !nzchar(trimws(o$periode))) {
        godser_stop("PLAN_FORM", "ret relation %s: periode skal være tekst med årstal eller null (ikke tom tekst)", id)
      }
      if (!grepl("[0-9]{3,4}", o$periode)) godser_stop("PLAN_FORM", "ret relation %s: perioden »%s« har intet årstal", id, o$periode)
    }
  }
  ret <- vapply(plan$ret, function(o) id_tekst(o$relation), character(1))
  if (anyDuplicated(ret)) godser_stop("PLAN_FORM", "relation %s står flere gange i ret", ret[duplicated(ret)][1])
  if (!length(ret) && !length(nul)) godser_stop("PLAN_FORM", "planen er tom (hverken nulstil_erhverv eller ret)")
  invisible(TRUE)
}

# godkendt: konstanten (eller --plan-sha lokalt). Tom/NA = ikke godkendt: kun en lokal base må bruges.
tjek_plan_godkendt <- function(sha, godkendt, lokal) {
  if (is.null(godkendt) || is.na(godkendt) || !nzchar(godkendt)) {
    if (isTRUE(lokal)) {
      message("PLAN_GODKENDT_SHA256 er ikke sat: kun en lokal base (g471f2_…) kan bruges.")
      return(TRUE)
    }
    godser_stop("PLAN_IKKE_GODKENDT", "PLAN_GODKENDT_SHA256 er ikke sat; intet skrives (planens sha256 er %s)", sha)
  }
  if (!identical(tolower(sha), tolower(godkendt))) {
    godser_stop("PLAN_SHA_AFVIGER", "planfilens sha256 %s er ikke den godkendte %s", sha, godkendt)
  }
  TRUE
}

tjek_kilde_hash <- function(plan, live) {
  afv <- Filter(function(k) !identical(plan$kilde_hash[[k]], live[[k]]), c("estate", "relation", "fase2"))
  if (length(afv)) {
    godser_stop("KILDE_HASH_AFVIGER", paste("basen passer ikke med planen (%s) — intet skrevet. Er planen allerede kørt,",
                                            "eller er basen ændret, siden arket blev lavet?"), paste(afv, collapse = ", "))
  }
  TRUE
}

tjek_lokal_navn <- function(navn) {
  if (!is.character(navn) || length(navn) != 1L || !grepl(LOKAL_PREFIKS, navn)) {
    godser_stop("DB_MILJOE", "%s er ikke en lokal prøvebase (g471f2_…); intet skrevet", format(navn))
  }
  TRUE
}

# Kaldlisten: nulstillingens bidder FØR rettelserne.
byg_kaldliste_f2 <- function(plan, bid = NULSTIL_BID) {
  ids <- vapply(plan$nulstil_erhverv, id_tekst, character(1))
  bidder <- if (length(ids)) unname(split(ids, ceiling(seq_along(ids) / bid))) else list()
  c(lapply(bidder, function(b) list(op = "nulstil", ids = b)), lapply(plan$ret, function(o) list(op = "ret", o = o)))
}

# ops: rpc(navn, args) → værdi; nyt_saet() → id på det ændringssæt, det seneste kald skabte (NA hvis intet), og
# nulstiller app.change_set_id, så næste kald får sit eget.
udfoer_plan_f2 <- function(plan, ops, bid = NULSTIL_BID) {
  log <- vector("list", 0L)
  noter <- function(op, noegle, resultat, saet) {
    log[[length(log) + 1L]] <<- data.frame(op = op, noegle = noegle, resultat = if (is.null(resultat)) "" else as.character(resultat),
                                           change_set = saet, stringsAsFactors = FALSE)
  }
  for (k in byg_kaldliste_f2(plan, bid)) {
    if (k$op == "nulstil") {
      r <- ops$rpc("red_nulstil_erhvervelsesmaade", list(p_relation_ids = ids_param(k$ids)))
      noter("nulstil", paste(k$ids[1], k$ids[length(k$ids)], sep = "-"), r, ops$nyt_saet())
    } else {
      o <- k$o
      r <- ops$rpc("red_ret_ejerforhold", list(p_relation_id = id_tekst(o$relation), p_rolle = o$rolle,
                                               p_periode_raw = tekst_eller_na(o$periode)))
      noter("ret", id_tekst(o$relation), r, ops$nyt_saet())
    }
  }
  if (length(log)) do.call(rbind, log) else
    data.frame(op = character(), noegle = character(), resultat = character(), change_set = character())
}

byg_rpc_sql_f2 <- function(navn, args) {
  typer <- GODSER_RPC_F2[[navn]]
  if (is.null(typer) || !setequal(names(args), names(typer))) godser_stop("RPC_FORM", "forkerte argumenter til %s", navn)
  args <- args[names(typer)]
  dele <- sprintf("%s => $%d::%s", names(typer), seq_along(typer), unname(typer))
  list(sql = sprintf("SELECT public.%s(%s)::text AS v", navn, paste(dele, collapse = ", ")),
       params = unname(lapply(args, function(x) if (is.null(x) || (length(x) == 1L && is.na(x))) NA_character_ else as.character(x))))
}

parse_args_f2 <- function(args) {
  opt <- list(plan = file.path("tools", "godser-471", "plan_fase2.json"), db = NULL, log = NULL, plan_sha = NULL)
  proev <- FALSE; skriv <- FALSE
  i <- 1L
  while (i <= length(args)) {
    a <- args[[i]]
    if (a %in% c("--plan", "--db", "--log", "--plan-sha")) {
      if (i == length(args)) godser_stop("FLAG", "%s kræver en værdi", a)
      opt[[sub("-", "_", sub("^--", "", a))]] <- args[[i + 1L]]; i <- i + 2L
    } else if (a == "--jeg-mener-det") { skriv <- TRUE; i <- i + 1L
    } else if (a == "--proev-binding") { proev <- TRUE; i <- i + 1L
    } else godser_stop("FLAG", "ukendt flag %s", a)
  }
  if (skriv && proev) godser_stop("FLAG", "--proev-binding kan ikke kombineres med --jeg-mener-det")
  if (skriv && !is.null(opt$db)) godser_stop("FLAG", "--jeg-mener-det skriver til prod; --db skriver allerede til den lokale base")
  if (is.null(opt$db) && !skriv && !proev) {
    godser_stop("FLAG", "vælg én tilstand: --db <lokal g471f2_…> | --proev-binding | --jeg-mener-det")
  }
  if (!is.null(opt$plan_sha) && is.null(opt$db)) {
    godser_stop("FLAG", "--plan-sha gælder kun --db (lokal base); mod prod kræves PLAN_GODKENDT_SHA256")
  }
  opt$tilstand <- if (!is.null(opt$db)) (if (proev) "lokal_proeve" else "lokal") else if (proev) "proeve" else "skriv"
  opt
}

transaktionens_slut_f2 <- function(tilstand) if (tilstand %in% c("lokal", "skriv")) "COMMIT" else "ROLLBACK"

log_sti_f2 <- function(opt, stempel = format(Sys.time(), "%Y%m%dT%H%M%S")) {
  if (!is.null(opt$log)) return(opt$log)
  if (opt$tilstand %in% c("lokal", "lokal_proeve")) return(NULL)
  file.path(path.expand("~/.private/godser-471"), sprintf("fase2-%s-%s.json", opt$tilstand, stempel))
}

skriv_log_f2 <- function(sti, indhold) {
  mappe <- dirname(sti)
  if (!dir.exists(mappe)) dir.create(mappe, recursive = TRUE, mode = "0700")
  jsonlite::write_json(indhold, sti, auto_unbox = TRUE, pretty = TRUE, na = "null")
  Sys.chmod(sti, "600")
  invisible(sti)
}

# ---------------------------------------------------------------------------------------------------------------
# Kontrollens regler (ingen DB)
# ---------------------------------------------------------------------------------------------------------------

# Som periodeTekst/periodeNoegle i packages/core/src/ejerraekke.ts (JS' \s omfatter Unicodes mellemrum).
periode_tekst <- function(raw) {
  t <- trimws(raw)
  ifelse(grepl("^\\([^()]*(\\([^()]*\\)[^()]*)*\\)$", t, perl = TRUE), trimws(substr(t, 2L, nchar(t) - 1L)), t)
}
# Tegnene står som \u-escapes (ikke \x{…}), så mønstret er UTF-8 og PCRE kører i UTF-8-tilstand, også når teksten er ASCII.
JS_MELLEMRUM <- "[\\s   -     　﻿]+"
periode_noegle <- function(p) {
  x <- gsub("[‐-―−]", "-", enc2utf8(p), perl = TRUE)
  x <- trimws(gsub(JS_MELLEMRUM, " ", x, perl = TRUE), whitespace = JS_MELLEMRUM)
  x <- tolower(x)
  gsub("\\b(\\d{2})(\\d{2})-(\\d{2})\\b(?!\\d)", "\\1\\2-\\1\\3", x, perl = TRUE)
}

# Synlige dobbeltlinjer på godssiden: samme kanoniske ejer og gods, perioder med samme årstal (efter nøglen), men
# forskellig periodeNoegle, så byggEjerraekke viser dem som hver sin linje. Rækker uden årstal tælles ikke.
# d: canon, estate, periode. Returnerer antallet af ekstra linjer.
tael_dobbeltlinjer <- function(d) {
  d <- d[!is.na(d$periode), , drop = FALSE]
  if (!nrow(d)) return(0L)
  n <- periode_noegle(periode_tekst(d$periode))
  spaend <- vapply(n, function(x) {
    a <- as.integer(regmatches(x, gregexpr("[0-9]{3,4}", x))[[1]])
    if (length(a)) paste(min(a), max(a)) else NA_character_
  }, character(1), USE.NAMES = FALSE)
  u <- unique(data.frame(canon = d$canon, estate = d$estate, spaend = spaend, noegle = n, stringsAsFactors = FALSE)[!is.na(spaend), ])
  as.integer(nrow(u) - nrow(unique(u[c("canon", "estate", "spaend")])))
}

har_aar <- function(p) !is.na(p) & grepl("[0-9]{3,4}", p)

# foer: gods-relationerne før kørslen (id, rolle, periode). Planen anvendt pr. relation giver tallene efter.
forventede_tal <- function(foer, plan) {
  ny <- foer
  for (o in plan$ret) {
    i <- match(id_tekst(o$relation), ny$id)
    if (is.na(i)) godser_stop("KONTROL_UKENDT_RELATION", "relation %s i ret er ikke et gods-forhold i basen", id_tekst(o$relation))
    p <- tekst_eller_na(o$periode)
    if (!is.na(p)) p <- trimws(p)
    ny$rolle[i] <- o$rolle
    ny$periode[i] <- if (is.na(p) || !nzchar(p)) NA_character_ else p
  }
  list(pr_rolle = pr_rolle(ny$rolle), uden_aar = sum(!har_aar(ny$periode)), raekker = ny)
}

pr_rolle <- function(roller) {
  t <- table(roller)
  v <- setNames(as.integer(t), names(t))
  v[order(names(v))]
}

# ---------------------------------------------------------------------------------------------------------------
# Basen
# ---------------------------------------------------------------------------------------------------------------

db_ops_f2 <- function(con) {
  list(
    rpc = function(navn, args) {
      q <- byg_rpc_sql_f2(navn, args)
      r <- DBI::dbGetQuery(con, q$sql, params = q$params)
      if (nrow(r)) r$v[[1]] else NULL
    },
    nyt_saet = function() {
      v <- DBI::dbGetQuery(con, "SELECT nullif(current_setting('app.change_set_id', true), '') AS v,
                                        set_config('app.change_set_id', '', true) AS nul")$v[[1]]
      if (is.na(v)) NA_character_ else as.character(v)
    }
  )
}

SQL_GODS <- paste("SELECT id::text AS id, rolle, periode_raw AS periode, erhvervelsesmaade IS NOT NULL AS erhverv",
                  "FROM relation WHERE", GODS_WHERE, "ORDER BY id")

# Samme forespørgsel som db-verify.sql (godser-fase2): rolle og periode er en cache af den valgte påstand.
SQL_AFVIGER_PAASTAND <- "
SELECT count(*)::int AS n FROM relation r
  JOIN conclusion c ON c.target_type = 'relation' AND c.target_id = r.id AND c.status = 'afklaret'
  JOIN assertion a ON a.id = c.valgt_assertion_id
 WHERE r.subjekt_type = 'person' AND r.objekt_type = 'estate'
   AND (r.rolle IS DISTINCT FROM a.vaerdi_tekst OR r.periode_raw IS DISTINCT FROM a.date_raw)"

SQL_HAENDELSE_IKKE_BESIDDELSE <- "
SELECT count(*)::int AS n FROM haendelse h JOIN relation r ON r.id = h.relation_id
 WHERE r.subjekt_type = 'person' AND r.objekt_type = 'estate' AND r.rolle IN ('forpagter','lejer')"

SQL_ERHVERV_IKKE_NULL <- paste("SELECT count(*)::int AS n FROM relation WHERE", GODS_WHERE, "AND erhvervelsesmaade IS NOT NULL")

# Godssidens linjer: besiddelser for personer, læseren kan se (samme port som fase2.py), med kanonisk ejer = mindste
# person-id i samme_som-gruppen. Kun id'er og periodetekst, ingen navne.
SQL_EJERLINJER <- sprintf("
WITH RECURSIVE
ejer AS (
  SELECT r.subjekt_id AS pid, r.objekt_id AS estate, r.periode_raw
    FROM relation r JOIN person p ON p.id = r.subjekt_id
   WHERE r.subjekt_type = 'person' AND r.objekt_type = 'estate' AND r.rolle IN (%s)
     AND p.levende IS FALSE AND p.privat IS FALSE AND NOT coalesce(p.staged, false)
     AND NOT public.person_gruppe_skjult(p.id)
),
kant AS (
  SELECT subjekt_id AS a, objekt_id AS b FROM relation
   WHERE rolle = 'samme_som' AND subjekt_type = 'person' AND objekt_type = 'person'
  UNION
  SELECT objekt_id, subjekt_id FROM relation
   WHERE rolle = 'samme_som' AND subjekt_type = 'person' AND objekt_type = 'person'
),
gruppe(start, pid) AS (
  SELECT DISTINCT pid, pid FROM ejer
  UNION
  SELECT g.start, k.b FROM gruppe g JOIN kant k ON k.a = g.pid
)
SELECT (SELECT min(g.pid) FROM gruppe g WHERE g.start = e.pid)::text AS canon, e.estate::text AS estate,
       e.periode_raw AS periode
  FROM ejer e", paste0("'", BESIDDELSER, "'", collapse = ","))

taelle <- function(con, sql) DBI::dbGetQuery(con, sql)$n[[1]]
antal <- function(con, tabel) DBI::dbGetQuery(con, sprintf("SELECT count(*)::int AS n FROM public.%s", tabel))$n[[1]]

hent_foer_f2 <- function(con, plan) {
  gods <- DBI::dbGetQuery(con, SQL_GODS)
  nul <- vapply(plan$nulstil_erhverv, id_tekst, character(1))
  list(
    gods = gods,
    forventet = forventede_tal(gods[c("id", "rolle", "periode")], plan),
    pr_rolle = pr_rolle(gods$rolle),
    uden_aar = sum(!har_aar(gods$periode)),
    erhverv_i_plan = sum(gods$erhverv & gods$id %in% nul),
    erhverv_uden_for_plan = sum(gods$erhverv & !(gods$id %in% nul)),
    afviger_paastand = taelle(con, SQL_AFVIGER_PAASTAND),
    dobbelt = tael_dobbeltlinjer(DBI::dbGetQuery(con, SQL_EJERLINJER)),
    change_sets = antal(con, "change_set"), assertion = antal(con, "assertion"), citation = antal(con, "citation")
  )
}

# Kontrollen (i transaktionen, før COMMIT). Returnerer tallene; stopper ved første brud.
kontroller_f2 <- function(con, plan, foer, log) {
  gods <- DBI::dbGetQuery(con, SQL_GODS)
  efter_rolle <- pr_rolle(gods$rolle)
  if (!identical(efter_rolle, foer$forventet$pr_rolle)) {
    godser_stop("KONTROL_ROLLER", "pr. rolle efter (%s) er ikke planens (%s)",
                paste(names(efter_rolle), efter_rolle, collapse = ", "),
                paste(names(foer$forventet$pr_rolle), foer$forventet$pr_rolle, collapse = ", "))
  }
  # Hver ret-række har nu præcis planens rolle og periode.
  fv <- foer$forventet$raekker
  ret_ids <- vapply(plan$ret, function(o) id_tekst(o$relation), character(1))
  g <- gods[match(ret_ids, gods$id), , drop = FALSE]
  f <- fv[match(ret_ids, fv$id), , drop = FALSE]
  samme_periode <- (is.na(g$periode) & is.na(f$periode)) |
    (!is.na(g$periode) & !is.na(f$periode) & g$periode == f$periode)
  forkert <- ret_ids[is.na(g$id) | g$rolle != f$rolle | !samme_periode]
  if (length(forkert)) godser_stop("KONTROL_RAEKKER", "%d rettede rækker har ikke planens rolle/periode (fx relation %s)",
                                   length(forkert), forkert[1])
  afv <- taelle(con, SQL_AFVIGER_PAASTAND)
  if (afv != 0L) godser_stop("KONTROL_PAASTAND", "%d ejerforhold, hvor rolle/periode ikke er den valgte påstands", afv)
  uden_aar <- sum(!har_aar(gods$periode))
  if (uden_aar != foer$forventet$uden_aar) {
    godser_stop("KONTROL_UDEN_AAR", "gods-forhold uden årstal %d → %d, men planen giver %d", foer$uden_aar, uden_aar,
                foer$forventet$uden_aar)
  }
  hb <- taelle(con, SQL_HAENDELSE_IKKE_BESIDDELSE)
  if (hb != 0L) godser_stop("KONTROL_HAENDELSE", "%d hændelser peger på forpagter/lejer (en ikke-besiddelse)", hb)
  erh <- taelle(con, SQL_ERHVERV_IKKE_NULL)
  if (erh != 0L) godser_stop("KONTROL_ERHVERV", "%d gods-forhold har stadig en erhvervelsesmåde", erh)
  nul <- log[log$op == "nulstil", , drop = FALSE]
  nulstillet <- sum(as.integer(nul$resultat))
  if (nulstillet != foer$erhverv_i_plan) {
    godser_stop("KONTROL_NULSTILLET", "%d erhvervelsesmåder nulstillet, men planens liste havde %d", nulstillet, foer$erhverv_i_plan)
  }
  dobbelt <- tael_dobbeltlinjer(DBI::dbGetQuery(con, SQL_EJERLINJER))
  # Briefen: skal være 0 efter kørslen (også linjer, der fandtes før; tallet før vises, så de kan kendes fra nye).
  if (dobbelt > 0L) {
    godser_stop("KONTROL_DOBBELTLINJER", "synlige dobbeltlinjer %d → %d; skal være 0", foer$dobbelt, dobbelt)
  }
  # Ændringssættene: hvert ret-kald sit eget sæt, intet sæt delt, og basens antal nye sæt = kaldenes.
  ret <- log[log$op == "ret", , drop = FALSE]
  saet <- log$change_set[!is.na(log$change_set)]
  if (anyNA(ret$change_set) || anyDuplicated(saet)) {
    godser_stop("KONTROL_AENDRINGSSAET", "et ret-kald fik intet eget ændringssæt, eller to kald delte ét")
  }
  if (any(nul$resultat != "0" & is.na(nul$change_set)) || any(nul$resultat == "0" & !is.na(nul$change_set))) {
    godser_stop("KONTROL_AENDRINGSSAET", "en nulstillingsbid ændrede rækker uden ændringssæt (eller omvendt)")
  }
  cs <- antal(con, "change_set")
  if (cs - foer$change_sets != length(saet)) {
    godser_stop("KONTROL_AENDRINGSSAET", "%d nye ændringssæt i basen, men kaldene meldte %d", cs - foer$change_sets, length(saet))
  }
  na <- antal(con, "assertion"); nc <- antal(con, "citation")
  if (na - foer$assertion != nrow(ret) || nc - foer$citation != nrow(ret)) {
    godser_stop("KONTROL_PAASTANDE", "påstande +%d og citationer +%d, men %d rettelser", na - foer$assertion,
                nc - foer$citation, nrow(ret))
  }
  list(pr_rolle_foer = foer$pr_rolle, pr_rolle_efter = efter_rolle, ret = nrow(ret),
       uden_aar_foer = foer$uden_aar, uden_aar_efter = uden_aar,
       afviger_paastand_foer = foer$afviger_paastand, afviger_paastand_efter = afv,
       haendelse_ikke_besiddelse = hb, erhverv_foer = foer$erhverv_i_plan + foer$erhverv_uden_for_plan,
       erhverv_efter = erh, nulstillet = nulstillet, nulstil_bidder = nrow(nul),
       nulstil_saet = sum(!is.na(nul$change_set)), dobbelt_foer = foer$dobbelt, dobbelt_efter = dobbelt,
       nye_aendringssaet = length(saet), nye_paastande = na - foer$assertion, nye_citationer = nc - foer$citation)
}

skriv_kontrol_f2 <- function(k) {
  rl <- function(v) paste(sprintf("%s %d", names(v), v), collapse = ", ")
  message(sprintf("Kontrol: pr. rolle %s → %s · %d rettet · uden årstal %d → %d · afviger fra valgt påstand %d → %d",
                  rl(k$pr_rolle_foer), rl(k$pr_rolle_efter), k$ret, k$uden_aar_foer, k$uden_aar_efter,
                  k$afviger_paastand_foer, k$afviger_paastand_efter))
  message(sprintf(paste("Kontrol: hændelser på forpagter/lejer %d · erhvervelsesmåde %d → %d (%d nulstillet i %d bidder,",
                        "%d sæt) · dobbeltlinjer %d → %d · %d nye ændringssæt · +%d påstande · +%d citationer"),
                  k$haendelse_ikke_besiddelse, k$erhverv_foer, k$erhverv_efter, k$nulstillet, k$nulstil_bidder,
                  k$nulstil_saet, k$dobbelt_foer, k$dobbelt_efter, k$nye_aendringssaet, k$nye_paastande, k$nye_citationer))
}

koer_transaktion_f2 <- function(con, plan, tilstand, hash_sql) {
  start <- Sys.time()
  on.exit(message(sprintf("Transaktionen tog %.1f s.", as.numeric(difftime(Sys.time(), start, units = "secs")))), add = TRUE)
  meld <- function(e) {
    m <- conditionMessage(e)
    art <- klassificer_fejl(e)
    if (identical(art, "samtidig")) godser_stop("SAMTIDIG", "en anden ændring kom imellem — kør igen. Intet er skrevet. (%s)", substr(m, 1, 160))
    if (identical(art, "timeout")) godser_stop("TIMEOUT", "et kald tog for lang tid (over 110 s) — intet er skrevet. (%s)", substr(m, 1, 160))
    stop(e)
  }
  laas_ops <- list(
    saet_lock_timeout = function() DBI::dbGetQuery(con, "SELECT current_setting('lock_timeout') AS v,
                                                           set_config('lock_timeout', '10s', false)")$v[[1]],
    laas = function() DBI::dbGetQuery(con, "SELECT pg_advisory_lock_shared(hashtextextended('daa-fortryd-slet',0))"),
    nulstil_lock_timeout = function(gl) DBI::dbGetQuery(con, "SELECT set_config('lock_timeout', $1, false)", params = list(gl)),
    pid = function() DBI::dbGetQuery(con, "SELECT pg_backend_pid() AS pid")$pid[[1]],
    frigiv = function() DBI::dbGetQuery(con, "SELECT pg_advisory_unlock_shared(hashtextextended('daa-fortryd-slet',0)) AS ok")$ok[[1]]
  )
  tryCatch(med_fortryd_laas(laas_ops, function(pid) koer_transaktion_indre_f2(con, plan, tilstand, hash_sql, pid)), error = meld)
}

koer_transaktion_indre_f2 <- function(con, plan, tilstand, hash_sql, pid_laas) {
  DBI::dbExecute(con, "BEGIN ISOLATION LEVEL REPEATABLE READ")
  slut <- "ROLLBACK"
  on.exit(DBI::dbExecute(con, slut), add = TRUE)
  DBI::dbExecute(con, "SET LOCAL lock_timeout = '10s'")
  DBI::dbExecute(con, "SET LOCAL statement_timeout = '110s'")
  # Tabellåsene før første forespørgsel, så REPEATABLE READ's øjebliksbillede tages, efter låsene er givet.
  DBI::dbExecute(con, sprintf("LOCK TABLE %s IN SHARE ROW EXCLUSIVE MODE", paste0("public.", HASH_TABELLER, collapse = ", ")))
  tjek_samme_session(pid_laas, DBI::dbGetQuery(con, "SELECT pg_backend_pid() AS pid")$pid[[1]])
  tjek_kilde_hash(plan, hent_kilde_hash_f2(con, hash_sql))
  foer <- hent_foer_f2(con, plan)
  DBI::dbGetQuery(con, "SELECT set_config('request.jwt.claim.sub', $1, true)", params = list(GODSER_REDAKTOER_UUID))
  DBI::dbGetQuery(con, "SELECT set_config('app.change_set_id', '', true)")
  rolle <- DBI::dbGetQuery(con, "SELECT current_rolle() AS r")$r[[1]]
  if (!identical(rolle, "redaktion")) godser_stop("AKTOER", "aktøren er ikke redaktion (%s) — intet skrevet", rolle)
  log <- udfoer_plan_f2(plan, db_ops_f2(con))
  k <- kontroller_f2(con, plan, foer, log)
  slut <- transaktionens_slut_f2(tilstand)
  list(log = log, kontrol = k)
}

run_godser_fase2 <- function(args = commandArgs(trailingOnly = TRUE), godkendt = PLAN_GODKENDT_SHA256, hash_sql = NULL) {
  opt <- parse_args_f2(args)
  lokal <- !is.null(opt$db)
  if (lokal) tjek_lokal_navn(opt$db)
  plan <- laes_plan(opt$plan)
  valider_plan_form_f2(plan)
  sha <- attr(plan, "sha256")
  message(sprintf("Plan %s (sha256 %s): nulstil_erhverv %d · ret %d", opt$plan, sha, length(plan$nulstil_erhverv),
                  length(plan$ret)))
  tjek_plan_godkendt(sha, if (lokal && !is.null(opt$plan_sha)) opt$plan_sha else godkendt, lokal)
  log_sti <- log_sti_f2(opt)
  if (is.null(hash_sql)) hash_sql <- hent_hash_sql_fase2()

  con <- forbind(opt$db)
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  basen <- DBI::dbGetQuery(con, "SELECT current_database() AS d")$d[[1]]
  if (lokal) tjek_lokal_navn(basen)
  tjek_hash_rolle(hent_hash_rolle(con))
  live <- hent_kilde_hash_f2(con, hash_sql)
  tjek_kilde_hash(plan, live)
  message(sprintf("Base %s: kilde_hash passer (estate, relation, fase2).", basen))

  res <- koer_transaktion_f2(con, plan, opt$tilstand, hash_sql)
  commit <- identical(transaktionens_slut_f2(opt$tilstand), "COMMIT")
  print(table(op = res$log$op, udfald = ifelse(is.na(res$log$change_set), "intet ændringssæt", "ændringssæt")))
  skriv_kontrol_f2(res$kontrol)
  saet <- function(op) { s <- as.numeric(res$log$change_set[res$log$op == op & !is.na(res$log$change_set)])
                         if (length(s)) sprintf("%s–%s (%d)", id_tekst(min(s)), id_tekst(max(s)), length(s)) else "ingen" }
  message(sprintf("Ændringssæt: nulstil %s · ret %s", saet("nulstil"), saet("ret")))
  if (!is.null(log_sti)) {
    skriv_log_f2(log_sti, list(plan_sha256 = sha, base = basen, tilstand = opt$tilstand, skrevet = commit,
                               kald = res$log, kontrol = lapply(res$kontrol, function(x) if (length(x) > 1L) as.list(x) else x)))
    message("Log: ", log_sti)
  }
  efter <- hent_kilde_hash_f2(con, hash_sql)
  if (commit) {
    message(sprintf("SKREVET til %s. Ny kilde_hash: estate %s · relation %s · fase2 %s", basen, efter$estate,
                    efter$relation, efter$fase2))
  } else {
    if (!identical(efter, live)) godser_stop("ROLLBACK_SPOR", "kilde_hash ændret efter ROLLBACK")
    message(sprintf("Prøvekørsel: alt rullet tilbage (kilde_hash uændret: %s).", basen))
  }
  invisible(res)
}

if (sys.nframe() == 0L) run_godser_fase2()
