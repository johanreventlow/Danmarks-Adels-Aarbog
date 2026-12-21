# Godsernes oprydning, fase 1 (#471): udfør projektejerens godkendte plan (plan.json fra
# `python3 -I tools/godser-471/forslag.py --flet <svar.json> --plan-ud <plan.json>`) gennem redaktørens RPC'er i
# blokken godser-fase1 (db-migrations.sql), så hver ændring står i historikken og kan fortrydes.
#
# Rækkefølgen er fast, fordi citaterne afhænger af den (bogens navneform lægges på citationerne, FØR et navn ændres
# eller et ejerforhold flyttes): opret → saet → sammenlaeg → kopier → hoerer_under → flyt. »ny:…«-nøgler opløses til
# de id'er, opret gav.
#
# Hele planen køres i ÉN transaktion med ét ændringssæt pr. operation (app.change_set_id nulstilles mellem kaldene), så
# en fejl undervejs efterlader basen urørt, og hvert sæt kan fortrydes for sig med red_fortryd_change_set. Kontrollerne
# køres i samme transaktion før COMMIT; fejler én, rulles alt tilbage.
#
# Før der skrives: planfilens sha256 = PLAN_GODKENDT_SHA256; planens kilde_hash (estate + relation, samme udtryk som
# forslag.py) = basens; hver slags findes i ordlisten estate_slags; ingen sammenlaeg.fra er blandt de godser, et slettet
# ejerforholds snapshot i change_event peger på (fortryd skal kunne genskabe dem).
#
# Idempotent: efter en gennemført kørsel passer kilde_hash ikke længere. Så køres planen igen i en transaktion, der
# altid rulles tilbage, og den godtages kun som »allerede udført«, når intet kald skaber et ændringssæt (opret finder
# sin række på navn+slags blandt rækker oprettet af red_opret_estate, sammenlaeg springes over, når fra allerede er
# lagt sammen i til, kopier/hoerer_under/saet/flyt er no-ops i SQL). Ellers stopper scriptet.
#
# Samtidighed: fortryd/slet-låsen (delt) tages først, som i fortryd/slet og red_* (på sessionen, før BEGIN, så
# øjebliksbilledet ikke fastlåses for tidligt), derefter strukturlåsen daa-steder-struktur (eksklusiv, også på sessionen før
# BEGIN: stedwriterne godtager så REPEATABLE READ, og en stedsammenlægning kan ikke baglåse med tabellåsene; slippes før
# fortryd/slet-låsen); transaktionen er REPEATABLE READ og låser estate og relation IN SHARE
# ROW EXCLUSIVE MODE straks efter BEGIN (læsere blokeres ikke; andre skrivninger til de to tabeller venter, til planen er færdig), FØR kilde_hash
# tjekkes igen i transaktionen. Så kan ingen omdøbning eller ny kobling komme imellem tjekket og skrivningerne, og
# »bogens navneform« i citaterne er bogens, ikke en samtidig redaktørs. Transaktionen skal køre på den server-session,
# der holder låsen (pg_backend_pid tjekkes; en transaction-pooler på port 6543 stoppes — brug session-pooleren, 5432).
# lock_timeout 10 s og statement_timeout 110 s (prods er 2 min); en låse-timeout, serialiseringsfejl eller baglås meldes som »en anden ændring kom imellem — kør
# igen« og en statement-timeout som »tog for lang tid«; i begge tilfælde er intet skrevet.
#
# Kør i et aftalt vindue uden redigering: en fortryd/slet, der venter på planens delte fortryd/slet-lås, stiller alle
# senere red_*-kald (også andre redaktørers) i kø bag sig, til planen er færdig.
#
# Brug (fra repo-roden, i projektejerens shell):
#   Rscript R/godser-fase1.R [--plan <sti>]   # plan: læser prod, tjekker og tæller, skriver intet
#   Rscript R/godser-fase1.R --proev-binding  # hele planen i én transaktion, kontrol, ROLLBACK (kræver PLAN_GODKENDT_SHA256)
#   Rscript R/godser-fase1.R --jeg-mener-det  # skriver til prod (kræver PLAN_GODKENDT_SHA256)
#   ... --db <navn>   en lokal prøvekopi over standard-socket'en i stedet for prod (kun baser, der hedder g471_…,
#                     må skrives til, også ved --proev-binding); --plan-sha <h> erstatter konstanten, men kun ved
#                     --proev-binding mod en sådan kopi; --log <sti> skriver kaldloggen (id'er, ingen navne).
# NB: --proev-binding mod prod SKRIVER planen og ruller den tilbage: samme låse i samme tid som den rigtige kørsel, og
# sekvensværdier (id'er) bruges op. Den er derfor ikke en READ ONLY-probe som i R/media-slags-flytning.R.

GODSER_REDAKTOER_UUID <- "ba4ce28d-42a0-48af-a47c-773c26934236" # samme som R/billeder-2018-20-load.R

# Projektejerens godkendte plan. IKKE SAT endnu: planen findes først, når arket er besvaret. Sæt den til planfilens
# sha256 (står i planens udskrift), når projektejeren har godkendt netop den fil.
PLAN_GODKENDT_SHA256 <- "725cb75a5ffa0f8f3de901a274a257b8f14b1969c706be1f510cb9b1c3de419a"  # projektejeren godkendte planen 2026-11-29

GODSER_OPS <- c("opret", "saet", "sammenlaeg", "kopier", "hoerer_under", "flyt")

# Samme udtryk som SQL_HASH_ESTATE/SQL_HASH_RELATION i tools/godser-471/forslag.py (testen holder dem ens).
SQL_HASH_ESTATE <- paste0("select md5(string_agg(id||'|'||coalesce(navn,'∅')||'|'||coalesce(slags,'∅')||'|'||",
                          "coalesce(sted_id::text,'∅'), '#' order by id)) from estate")
SQL_HASH_RELATION <- paste0("select md5(string_agg(id||'|'||subjekt_type||subjekt_id||'|'||objekt_type||objekt_id||'|'||",
                            "rolle||'|'||coalesce(periode_raw,'∅'), '#' order by id)) from relation ",
                            "where objekt_type='estate' or subjekt_type='estate'")

# Samme mængde som SQL_SNAPSHOTS i forslag.py: godser, som en slettet relation i change_event peger på.
SQL_SNAPSHOTS <- "
select distinct x.id::text as id from (
  select (foer->>'objekt_id')::bigint id from change_event
   where tabel = 'relation' and op = 'DELETE' and foer->>'objekt_type' = 'estate'
  union
  select (foer->>'subjekt_id')::bigint from change_event
   where tabel = 'relation' and op = 'DELETE' and foer->>'subjekt_type' = 'estate') x
 where x.id is not null"

# RPC'ernes signaturer: argumentnavn → SQL-type (eksplicitte casts, så NULL og tekst-id'er binder entydigt).
GODSER_RPC <- list(
  red_opret_estate = c(p_navn = "text", p_slags = "text"),
  red_saet_estate = c(p_estate_id = "bigint", p_navn = "text", p_slags = "text"),
  red_sammenlaeg_estate = c(p_fra = "bigint", p_til = "bigint"),
  red_kopier_ejerforhold = c(p_relation_id = "bigint", p_til_estate = "bigint", p_citat = "text"),
  red_hoerer_under = c(p_gaard = "bigint", p_majorat = "bigint", p_periode_raw = "text", p_source_id = "bigint",
                       p_citat = "text"),
  red_flyt_estate_relation = c(p_relation_id = "bigint", p_til_estate = "bigint")
)

godser_stop <- function(kode, ...) stop(sprintf("%s: %s", kode, sprintf(...)), call. = FALSE)

# ---------------------------------------------------------------------------------------------------------------
# Planen (ingen DB)
# ---------------------------------------------------------------------------------------------------------------

laes_plan <- function(sti) {
  if (!file.exists(sti)) godser_stop("PLAN_FINDES_IKKE", "%s findes ikke", sti)
  raa <- readBin(sti, "raw", file.size(sti))
  plan <- jsonlite::fromJSON(rawToChar(raa), simplifyVector = FALSE)
  attr(plan, "sha256") <- digest::digest(raa, algo = "sha256", serialize = FALSE)
  plan
}

er_ny <- function(x) is.character(x) && length(x) == 1L && startsWith(x, "ny:")
er_id <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x) && x == round(x) && x > 0
tekst_eller_na <- function(x) if (is.null(x)) NA_character_ else as.character(x)
id_tekst <- function(x) format(x, scientific = FALSE, trim = TRUE)

# Formen (som i tools/godser-471/README.md »Til Task 10«): alle seks lister, faste typer, opløselige »ny:«-nøgler.
valider_plan_form <- function(plan) {
  mangler <- setdiff(GODSER_OPS, names(plan))
  if (length(mangler)) godser_stop("PLAN_FORM", "planen mangler listerne %s", paste(mangler, collapse = ", "))
  for (k in GODSER_OPS) if (!is.list(plan[[k]])) godser_stop("PLAN_FORM", "»%s« er ikke en liste", k)
  if (!is.list(plan$kilde_hash) || !is.character(plan$kilde_hash$estate) || !is.character(plan$kilde_hash$relation)) {
    godser_stop("PLAN_FORM", "planen mangler kilde_hash.estate/relation")
  }
  noegler <- vapply(plan$opret, function(o) tekst_eller_na(o$noegle), character(1))
  if (anyNA(noegler) || !all(startsWith(noegler, "ny:"))) godser_stop("PLAN_FORM", "opret uden gyldig »ny:«-nøgle")
  if (anyDuplicated(noegler)) godser_stop("PLAN_FORM", "samme nøgle oprettes to gange: %s", noegler[duplicated(noegler)][1])
  for (o in plan$opret) {
    if (!is.character(o$navn) || !nzchar(trimws(o$navn))) godser_stop("PLAN_FORM", "%s mangler navn", o$noegle)
    if (!("slags" %in% names(o))) godser_stop("PLAN_FORM", "%s mangler slags (null = ukendt)", o$noegle)
  }
  par <- vapply(plan$opret, function(o) paste(o$navn, tekst_eller_na(o$slags), sep = "\r"), character(1))
  if (anyDuplicated(par)) godser_stop("PLAN_FORM", "to oprettelser har samme navn og slags (%s)", noegler[duplicated(par)][1])
  for (s in plan$saet) {
    if (!er_id(s$estate)) godser_stop("PLAN_FORM", "saet uden gyldigt estate-id")
    if (!is.character(s$navn) || !nzchar(trimws(s$navn))) godser_stop("PLAN_FORM", "saet %s mangler navn", id_tekst(s$estate))
    if (!("slags" %in% names(s))) godser_stop("PLAN_FORM", "saet %s mangler slags (null = ukendt, ikke uændret)", id_tekst(s$estate))
  }
  maal_ok <- function(x) er_id(x) || (er_ny(x) && x %in% noegler)
  for (s in plan$sammenlaeg) {
    if (!er_id(s$fra) || !er_id(s$til)) godser_stop("PLAN_FORM", "sammenlaeg kræver heltal i fra og til")
  }
  fra <- vapply(plan$sammenlaeg, function(s) s$fra, numeric(1))
  begge <- intersect(vapply(plan$saet, function(s) id_tekst(s$estate), character(1)), vapply(fra, id_tekst, character(1)))
  if (length(begge)) godser_stop("PLAN_FORM", "række %s står både i saet og som sammenlaeg.fra", begge[1])
  if (anyDuplicated(fra)) godser_stop("PLAN_FORM", "række %s lægges sammen mere end én gang", id_tekst(fra[duplicated(fra)][1]))
  for (k in plan$kopier) {
    if (!er_id(k$relation) || !maal_ok(k$til)) godser_stop("PLAN_FORM", "kopier med ugyldig relation/til (%s)", format(k$til))
    if (!is.character(k$citat) || !nzchar(trimws(k$citat))) godser_stop("PLAN_FORM", "kopi af %s mangler citat", id_tekst(k$relation))
  }
  for (h in plan$hoerer_under) {
    if (!maal_ok(h$gaard) || !maal_ok(h$majorat)) godser_stop("PLAN_FORM", "hoerer_under med ugyldig gaard/majorat")
    if (!er_id(h$source) || !is.character(h$citat) || !nzchar(trimws(h$citat))) {
      godser_stop("PLAN_FORM", "hoerer_under %s → %s mangler kilde eller citat", format(h$gaard), format(h$majorat))
    }
  }
  for (f in plan$flyt) {
    if (!er_id(f$relation) || !maal_ok(f$til)) godser_stop("PLAN_FORM", "flyt med ugyldig relation/til (%s)", format(f$til))
  }
  fl <- vapply(plan$flyt, function(f) f$relation, numeric(1))
  if (anyDuplicated(fl)) godser_stop("PLAN_FORM", "relation %s flyttes flere gange", id_tekst(fl[duplicated(fl)][1]))
  # Ingen kopi, flytning eller hører_under må ramme en række, der lægges sammen væk (vagten ville afvise den).
  maal <- c(lapply(plan$kopier, `[[`, "til"), lapply(plan$flyt, `[[`, "til"),
            lapply(plan$hoerer_under, `[[`, "gaard"), lapply(plan$hoerer_under, `[[`, "majorat"),
            lapply(plan$sammenlaeg, `[[`, "til"))
  ramt <- intersect(vapply(Filter(er_id, maal), id_tekst, character(1)), vapply(fra, id_tekst, character(1)))
  if (length(ramt)) godser_stop("PLAN_FORM", "række %s er mål, men lægges selv sammen væk", ramt[1])
  invisible(TRUE)
}

# Alle slags-værdier i planen (uden NULL = ukendt).
plan_slags <- function(plan) {
  s <- c(vapply(plan$opret, function(o) tekst_eller_na(o$slags), character(1)),
         vapply(plan$saet, function(o) tekst_eller_na(o$slags), character(1)))
  sort(unique(s[!is.na(s)]))
}

# Tjek mod basen (ingen DB: tallene er hentet før kaldet).
#   sha: planfilens sha256; godkendt: den godkendte sha (NA = ikke sat → stop); live_hash: list(estate, relation);
#   vocab: koderne i estate_slags; snapshots: gods-id'er (tekst) med slettede relations-snapshots.
# Returnerer TRUE, når kilde_hash passer (frisk base), FALSE når den ikke gør (kun »allerede udført« kan godtages).
tjek_forudsaetninger <- function(plan, sha, godkendt, live_hash, vocab, snapshots) {
  if (is.na(godkendt) || !nzchar(godkendt)) {
    godser_stop("PLAN_IKKE_GODKENDT", "PLAN_GODKENDT_SHA256 er ikke sat; intet skrives (planens sha256 er %s)", sha)
  }
  if (!identical(tolower(sha), tolower(godkendt))) {
    godser_stop("PLAN_SHA_AFVIGER", "planfilens sha256 %s er ikke den godkendte %s", sha, godkendt)
  }
  ukendt <- setdiff(plan_slags(plan), vocab)
  if (length(ukendt)) godser_stop("SLAGS_UKENDT", "%s findes ikke i ordlisten estate_slags", paste(ukendt, collapse = ", "))
  fra <- vapply(plan$sammenlaeg, function(s) id_tekst(s$fra), character(1))
  snap <- intersect(fra, as.character(snapshots))
  if (length(snap)) {
    godser_stop("SNAPSHOT_I_FRA", "rækker med slettede ejerforhold lægges sammen væk: %s", paste(snap, collapse = ","))
  }
  identical(plan$kilde_hash$estate, live_hash$estate) && identical(plan$kilde_hash$relation, live_hash$relation)
}

# Opløs et mål: et heltal bliver id-teksten, en »ny:«-nøgle det id, opret gav (stop, hvis den ikke er oprettet endnu).
loes_maal <- function(x, nye) {
  if (er_ny(x)) {
    if (is.null(nye[[x]])) godser_stop("NY_UOPLOEST", "%s bruges, før den er oprettet", x)
    return(nye[[x]])
  }
  id_tekst(x)
}

# Kaldlisten i den faste rækkefølge. Målene opløses først ved udførelsen (de afhænger af opret).
byg_kaldliste <- function(plan) {
  ud <- list()
  for (op in GODSER_OPS) for (o in plan[[op]]) ud[[length(ud) + 1L]] <- list(op = op, o = o)
  ud
}

# Udfør kaldlisten. ops: rpc(navn, args) → værdi; nyt_saet() → id'et på det ændringssæt, det seneste kald skabte (NA
# hvis intet), og nulstiller, så næste kald får sit eget; find_oprettet(navn, slags) → id'er oprettet af
# red_opret_estate med det navn og den slags; sammenlagt_i(fra) → det gods, fra er lagt sammen i (NA hvis intet).
# genkoersel: TRUE, når kilde_hash ikke passer (så skal opret finde sin række i stedet for at oprette en ny).
udfoer_plan <- function(plan, ops, genkoersel = FALSE) {
  nye <- list()
  log <- vector("list", 0L)
  noter <- function(op, noegle, resultat, saet) {
    log[[length(log) + 1L]] <<- data.frame(op = op, noegle = noegle, resultat = resultat, change_set = saet,
                                           stringsAsFactors = FALSE)
  }
  for (k in byg_kaldliste(plan)) {
    o <- k$o
    if (k$op == "opret") {
      slags <- tekst_eller_na(o$slags)
      id <- NULL
      if (genkoersel) {
        fundet <- ops$find_oprettet(o$navn, slags)
        if (length(fundet) > 1L) godser_stop("OPRET_TVETYDIG", "%s findes %d gange", o$noegle, length(fundet))
        if (length(fundet) == 1L) id <- fundet[[1]]
      }
      if (is.null(id)) {
        id <- as.character(ops$rpc("red_opret_estate", list(p_navn = o$navn, p_slags = slags)))
        noter("opret", o$noegle, id, ops$nyt_saet())
      } else {
        noter("opret", o$noegle, id, NA_character_)
      }
      nye[[o$noegle]] <- id
    } else if (k$op == "saet") {
      ops$rpc("red_saet_estate", list(p_estate_id = id_tekst(o$estate), p_navn = o$navn, p_slags = tekst_eller_na(o$slags)))
      noter("saet", id_tekst(o$estate), "", ops$nyt_saet())
    } else if (k$op == "sammenlaeg") {
      fra <- id_tekst(o$fra); til <- id_tekst(o$til)
      allerede <- ops$sammenlagt_i(fra)
      if (!is.na(allerede)) {
        if (!identical(allerede, til)) godser_stop("SAMMENLAGT_ANDETSTEDS", "%s er lagt sammen i %s, ikke i %s", fra, allerede, til)
        noter("sammenlaeg", paste(fra, til, sep = "→"), "sprunget_over", NA_character_)
      } else {
        r <- ops$rpc("red_sammenlaeg_estate", list(p_fra = fra, p_til = til))
        noter("sammenlaeg", paste(fra, til, sep = "→"), if (is.null(r)) "" else as.character(r), ops$nyt_saet())
      }
    } else if (k$op == "kopier") {
      til <- loes_maal(o$til, nye)
      id <- ops$rpc("red_kopier_ejerforhold", list(p_relation_id = id_tekst(o$relation), p_til_estate = til, p_citat = o$citat))
      noter("kopier", paste(id_tekst(o$relation), til, sep = "→"), as.character(id), ops$nyt_saet())
    } else if (k$op == "hoerer_under") {
      g <- loes_maal(o$gaard, nye); m <- loes_maal(o$majorat, nye)
      id <- ops$rpc("red_hoerer_under", list(p_gaard = g, p_majorat = m, p_periode_raw = tekst_eller_na(o$periode),
                                             p_source_id = id_tekst(o$source), p_citat = o$citat))
      noter("hoerer_under", paste(g, m, sep = "→"), as.character(id), ops$nyt_saet())
    } else if (k$op == "flyt") {
      til <- loes_maal(o$til, nye)
      ops$rpc("red_flyt_estate_relation", list(p_relation_id = id_tekst(o$relation), p_til_estate = til))
      noter("flyt", paste(id_tekst(o$relation), til, sep = "→"), "", ops$nyt_saet())
    }
  }
  ud <- if (length(log)) do.call(rbind, log) else
    data.frame(op = character(), noegle = character(), resultat = character(), change_set = character())
  attr(ud, "nye") <- nye
  ud
}

# ---------------------------------------------------------------------------------------------------------------
# Basen
# ---------------------------------------------------------------------------------------------------------------

byg_rpc_sql <- function(navn, args) {
  typer <- GODSER_RPC[[navn]]
  if (is.null(typer) || !setequal(names(args), names(typer))) godser_stop("RPC_FORM", "forkerte argumenter til %s", navn)
  args <- args[names(typer)]
  dele <- sprintf("%s => $%d::%s", names(typer), seq_along(typer), unname(typer))
  list(sql = sprintf("SELECT public.%s(%s)::text AS v", navn, paste(dele, collapse = ", ")),
       params = unname(lapply(args, function(x) if (is.null(x) || (length(x) == 1L && is.na(x))) NA_character_ else as.character(x))))
}

db_ops <- function(con) {
  list(
    rpc = function(navn, args) {
      q <- byg_rpc_sql(navn, args)
      r <- DBI::dbGetQuery(con, q$sql, params = q$params)
      if (nrow(r)) r$v[[1]] else NULL
    },
    nyt_saet = function() {
      v <- DBI::dbGetQuery(con, "SELECT nullif(current_setting('app.change_set_id', true), '') AS v,
                                        set_config('app.change_set_id', '', true) AS nul")$v[[1]]
      if (is.na(v)) NA_character_ else as.character(v)
    },
    find_oprettet = function(navn, slags) {
      DBI::dbGetQuery(con, "
        SELECT DISTINCT e.id::text AS id FROM estate e
          JOIN change_event ce ON ce.tabel = 'estate' AND ce.op = 'INSERT' AND (ce.row_pk->>'id')::bigint = e.id
          JOIN change_set cs ON cs.id = ce.change_set_id AND cs.operation = 'red_opret_estate'
         WHERE e.navn = $1 AND e.slags IS NOT DISTINCT FROM $2::text
           AND NOT EXISTS (SELECT 1 FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = e.id
                              AND r.rolle = 'sammenlagt_i')
         ORDER BY 1", params = list(navn, slags))$id
    },
    sammenlagt_i = function(fra) {
      r <- DBI::dbGetQuery(con, "SELECT objekt_id::text AS til FROM relation WHERE subjekt_type = 'estate'
                                   AND subjekt_id = $1::bigint AND rolle = 'sammenlagt_i'", params = list(fra))
      if (nrow(r)) r$til[[1]] else NA_character_
    }
  )
}

hent_kilde_hash <- function(con) {
  list(estate = DBI::dbGetQuery(con, SQL_HASH_ESTATE)[[1]][[1]], relation = DBI::dbGetQuery(con, SQL_HASH_RELATION)[[1]][[1]])
}

ids_param <- function(x) paste0("{", paste(unique(as.character(x)), collapse = ","), "}")

# Det, kontrollen skal sammenligne med, hentet før første kald.
hent_foer <- function(con, plan) {
  q <- function(sql, ...) if (...length()) DBI::dbGetQuery(con, sql, params = list(...)) else DBI::dbGetQuery(con, sql)
  ejer <- q("SELECT id::text AS id, objekt_id::text AS estate FROM relation WHERE objekt_type = 'estate' AND rolle IN ('ejer','medejer','panthaver','forpagter','lejer')")
  saet <- if (length(plan$saet)) {
    data.frame(estate = vapply(plan$saet, function(s) id_tekst(s$estate), character(1)),
               navn = vapply(plan$saet, function(s) trimws(s$navn), character(1)), stringsAsFactors = FALSE)
  } else data.frame(estate = character(), navn = character())
  nu <- q("SELECT id::text AS estate, btrim(navn) AS navn FROM estate WHERE id = ANY($1::bigint[])", ids_param(saet$estate))
  omdoebt <- saet$estate[saet$navn != nu$navn[match(saet$estate, nu$estate)] & nzchar(nu$navn[match(saet$estate, nu$estate)])]
  fra <- vapply(plan$sammenlaeg, function(s) id_tekst(s$fra), character(1))
  flyt <- vapply(plan$flyt, function(f) id_tekst(f$relation), character(1))
  kilder <- vapply(plan$kopier, function(k) id_tekst(k$relation), character(1))
  beroert <- unique(c(ejer$id[ejer$estate %in% c(omdoebt, fra)], intersect(flyt, ejer$id), kilder))
  list(
    ejer_ids = ejer$id,
    hoerer_ids = q("SELECT id::text AS id FROM relation WHERE rolle = 'hører_under'")$id,
    citat_i_alt = q("SELECT count(*)::int AS n FROM citation WHERE citat_tekst IS NOT NULL")$n,
    # citationer på de berørte ejerforhold, der mangler citat nu: dem skal planen udfylde
    citat_mangler = q("SELECT count(*)::int AS n FROM citation c JOIN assertion a ON a.id = c.assertion_id
                        WHERE a.target_type = 'relation' AND a.target_id = ANY($1::bigint[]) AND c.citat_tekst IS NULL",
                      ids_param(beroert))$n,
    afbildet = q("SELECT count(*)::int AS n FROM relation WHERE objekt_type = 'estate' AND rolle = 'afbildet'")$n,
    change_sets = q("SELECT count(*)::int AS n FROM change_set")$n,
    beroert = beroert,
    omdoebt = omdoebt
  )
}

# Kontrollen (i transaktionen, før COMMIT). Returnerer en liste med tal; stopper ved første brud.
kontroller <- function(con, plan, foer, log) {
  q <- function(sql, ...) if (...length()) DBI::dbGetQuery(con, sql, params = list(...)) else DBI::dbGetQuery(con, sql)
  ejer_efter <- q("SELECT id::text AS id FROM relation WHERE objekt_type = 'estate' AND rolle IN ('ejer','medejer','panthaver','forpagter','lejer')")$id
  kop <- log[log$op == "kopier", , drop = FALSE]
  nye_kopier <- unique(setdiff(kop$resultat, foer$ejer_ids))
  if (length(ejer_efter) != length(foer$ejer_ids) + length(nye_kopier)) {
    godser_stop("KONTROL_EJERFORHOLD", "ejerforhold før %d, efter %d, nye kopier %d", length(foer$ejer_ids),
                length(ejer_efter), length(nye_kopier))
  }
  afb <- q("SELECT count(*)::int AS n FROM relation WHERE objekt_type = 'estate' AND rolle = 'afbildet'")$n
  if (afb != foer$afbildet) godser_stop("KONTROL_BILLEDER", "billeder af godser før %d, efter %d", foer$afbildet, afb)

  if (length(plan$sammenlaeg)) {
    fra <- vapply(plan$sammenlaeg, function(s) id_tekst(s$fra), character(1))
    til <- vapply(plan$sammenlaeg, function(s) id_tekst(s$til), character(1))
    s <- q("
      SELECT f.id::text AS fra,
             (SELECT count(*) FROM relation r WHERE r.objekt_type = 'estate' AND r.objekt_id = f.id
                 AND r.rolle IN ('ejer','medejer','panthaver','forpagter','lejer','afbildet'))::int AS ejer_afb,
             (SELECT count(*) FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = f.id
                 AND r.rolle = 'sammenlagt_i')::int AS n_sammenlagt,
             (SELECT min(r.objekt_id)::text FROM relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = f.id
                 AND r.rolle = 'sammenlagt_i') AS til
        FROM unnest($1::bigint[]) AS f(id)", ids_param(fra))
    s <- s[match(fra, s$fra), , drop = FALSE]
    brud <- which(s$ejer_afb != 0L | s$n_sammenlagt != 1L | s$til != til)
    if (length(brud)) {
      godser_stop("KONTROL_SAMMENLAEG", "%d sammenlægninger er ikke rene (fx fra %s: ejer/billeder %d, sammenlagt_i %d)",
                  length(brud), fra[brud[1]], s$ejer_afb[brud[1]], s$n_sammenlagt[brud[1]])
    }
  }
  # Intet må pege på en sammenlagt række, ud over dens egen udgående sammenlagt_i (en indgående sammenlagt_i i en
  # sammenlagt række er en kæde og tæller med).
  peger <- q("
    WITH sl AS (SELECT subjekt_id AS id FROM relation WHERE subjekt_type = 'estate' AND rolle = 'sammenlagt_i')
    SELECT count(*)::int AS n FROM relation r
     WHERE (r.subjekt_type = 'estate' AND r.subjekt_id IN (SELECT id FROM sl) AND r.rolle <> 'sammenlagt_i')
        OR (r.objekt_type = 'estate' AND r.objekt_id IN (SELECT id FROM sl))")$n
  if (peger != 0L) godser_stop("KONTROL_PEGER_PAA_SAMMENLAGT", "%d relationer peger på en sammenlagt række", peger)

  # Citaterne: hvert berørt ejerforhold (omdøbt gods, flyttet, kopiens kilde, ny kopi) har citat på alle citationer.
  beroert <- unique(c(foer$beroert, nye_kopier))
  cit <- q("
    SELECT r.id::text AS id, count(c.id)::int AS n_cit, count(c.citat_tekst)::int AS n_citat
      FROM unnest($1::bigint[]) AS r(id)
      LEFT JOIN assertion a ON a.target_type = 'relation' AND a.target_id = r.id
      LEFT JOIN citation c ON c.assertion_id = a.id
     GROUP BY r.id", ids_param(beroert))
  uden_citat <- cit$id[cit$n_cit > 0L & cit$n_citat < cit$n_cit]
  if (length(uden_citat)) {
    godser_stop("KONTROL_CITAT", "%d berørte ejerforhold har en citation uden citat_tekst (fx relation %s)",
                length(uden_citat), uden_citat[1])
  }
  # Invariant 1: bogens ordlyd skal kunne bevares på hvert berørt ejerforhold; uden citation er der intet at lægge den på.
  uden_citation <- cit$id[cit$n_cit == 0L]
  if (length(uden_citation)) {
    godser_stop("KONTROL_UDEN_CITATION", "%d berørte ejerforhold har ingen citation, så bogens navneform går tabt (fx relation %s)",
                length(uden_citation), uden_citation[1])
  }
  # Det fulde tal: kun de manglende citater på berørte ejerforhold + de nye kopiers og hører_under's citationer er nye.
  hu <- log[log$op == "hoerer_under", , drop = FALSE]
  nye_hu <- unique(setdiff(hu$resultat, foer$hoerer_ids))
  nye_cit <- q("SELECT count(*)::int AS n FROM citation c JOIN assertion a ON a.id = c.assertion_id
                 WHERE a.target_type = 'relation' AND a.target_id = ANY($1::bigint[])", ids_param(c(nye_kopier, nye_hu)))$n
  citat_i_alt <- q("SELECT count(*)::int AS n FROM citation WHERE citat_tekst IS NOT NULL")$n
  if (citat_i_alt - foer$citat_i_alt != foer$citat_mangler + nye_cit) {
    godser_stop("KONTROL_CITAT_I_ALT", "citationer med citat %d → %d, men planen skulle give +%d (%d manglende + %d nye)",
                foer$citat_i_alt, citat_i_alt, foer$citat_mangler + nye_cit, foer$citat_mangler, nye_cit)
  }
  cs <- q("SELECT count(*)::int AS n FROM change_set")$n
  nye_saet <- sum(!is.na(log$change_set))
  if (cs - foer$change_sets != nye_saet) {
    godser_stop("KONTROL_AENDRINGSSAET", "%d nye ændringssæt, men kaldene meldte %d", cs - foer$change_sets, nye_saet)
  }
  sm <- log[log$op == "sammenlaeg" & log$resultat != "sprunget_over", , drop = FALSE]
  sted <- vapply(sm$resultat, function(x) if (nzchar(x)) jsonlite::fromJSON(x)$sted else NA_character_, character(1))
  list(ejer_foer = length(foer$ejer_ids), ejer_efter = length(ejer_efter), nye_kopier = length(nye_kopier),
       kopier_findes = nrow(kop) - length(nye_kopier),
       afbildet = afb, sammenlagt = length(plan$sammenlaeg), beroerte_ejerforhold = length(beroert),
       beroerte_med_citation = sum(cit$n_cit > 0L), beroerte_uden_citation = sum(cit$n_cit == 0L),
       nye_aendringssaet = nye_saet, citat_foer = foer$citat_i_alt, citat_efter = citat_i_alt,
       citat_udfyldt = foer$citat_mangler, citat_nye = nye_cit,
       sted = table(factor(sted, levels = c("ingen", "beholdt", "overtaget", "konflikt"))),
       sted_konflikt = unname(sm$noegle[!is.na(sted) & sted == "konflikt"]))
}

skriv_kontrol <- function(k) {
  message(sprintf(paste("Kontrol: ejerforhold %d → %d (+%d nye kopier; %d kopier fandtes) · billeder af godser %d uændret",
                        "· %d sammenlægninger rene · 0 relationer på sammenlagte rækker · %d berørte ejerforhold",
                        "(%d med citation, alle med citat; %d uden citation) · %d nye ændringssæt",
                        "· citationer med citat %d → %d (%d udfyldt + %d nye)"),
                  k$ejer_foer, k$ejer_efter, k$nye_kopier, k$kopier_findes, k$afbildet, k$sammenlagt,
                  k$beroerte_ejerforhold, k$beroerte_med_citation, k$beroerte_uden_citation, k$nye_aendringssaet,
                  k$citat_foer, k$citat_efter, k$citat_udfyldt, k$citat_nye))
  message(sprintf("Stedet ved sammenlægning: %s%s", paste(sprintf("%s %d", names(k$sted), as.integer(k$sted)), collapse = ", "),
                  if (length(k$sted_konflikt)) paste0(" · konflikt (beholdt sit eget): ", paste(k$sted_konflikt, collapse = ", ")) else ""))
}

taelling <- function(plan) {
  paste(sprintf("%s %d", GODSER_OPS, vapply(GODSER_OPS, function(k) length(plan[[k]]), integer(1))), collapse = " · ")
}

forbind <- function(db) {
  if (is.null(db)) {
    tjek_pooler_port(Sys.getenv("SUPABASE_PORT", "5432"))
    janitor <- new.env()
    sys.source(file.path("R", "media-janitor.R"), envir = janitor)
    return(janitor$connect_media_janitor_db())
  }
  # Lokal prøvekopi: kun standard-socket'en (ingen vært), aldrig ~/.Renviron's prod-oplysninger.
  for (v in c("PGHOST", "PGHOSTADDR", "PGPORT", "PGSERVICE")) {
    if (nzchar(Sys.getenv(v))) godser_stop("DB_MILJOE", "%s er sat; en lokal prøvekopi bruger kun standard-socket'en", v)
  }
  con <- DBI::dbConnect(RPostgres::Postgres(), dbname = db, bigint = "character")
  if (!is.na(DBI::dbGetQuery(con, "SELECT inet_server_addr()::text AS a")$a[[1]])) {
    DBI::dbDisconnect(con)
    godser_stop("DB_MILJOE", "--db skal være en base på den lokale socket")
  }
  con
}

parse_godser_args <- function(args) {
  opt <- list(plan = file.path("tools", "godser-471", "plan.json"), db = NULL, log = NULL, plan_sha = NULL,
              skriv = FALSE, proev = FALSE)
  i <- 1L
  while (i <= length(args)) {
    a <- args[[i]]
    if (a %in% c("--plan", "--db", "--log", "--plan-sha")) {
      if (i == length(args)) godser_stop("FLAG", "%s kræver en værdi", a)
      opt[[sub("-", "_", sub("^--", "", a))]] <- args[[i + 1L]]; i <- i + 2L
    } else if (a == "--jeg-mener-det") { opt$skriv <- TRUE; i <- i + 1L
    } else if (a == "--proev-binding") { opt$proev <- TRUE; i <- i + 1L
    } else godser_stop("FLAG", "ukendt flag %s", a)
  }
  if (opt$skriv && opt$proev) godser_stop("FLAG", "--proev-binding kan ikke kombineres med --jeg-mener-det")
  if (!is.null(opt$plan_sha) && (!opt$proev || is.null(opt$db))) {
    godser_stop("FLAG", "--plan-sha gælder kun --proev-binding mod en prøvekopi (--db g471_…); mod prod kræves PLAN_GODKENDT_SHA256")
  }
  opt
}

# Kør planen i én transaktion; commit = TRUE skriver, ellers ROLLBACK. genkoersel: se udfoer_plan.
koer_transaktion <- function(con, plan, commit, genkoersel) {
  start <- Sys.time()
  on.exit(message(sprintf("Transaktionen tog %.1f s.", as.numeric(difftime(Sys.time(), start, units = "secs")))), add = TRUE)
  meld <- function(e) {
    m <- conditionMessage(e)
    art <- klassificer_fejl(e)
    if (identical(art, "samtidig")) {
      godser_stop("SAMTIDIG", "en anden ændring kom imellem — kør igen. Intet er skrevet. (%s)", substr(m, 1, 160))
    }
    if (identical(art, "timeout")) {
      godser_stop("TIMEOUT", "et kald tog for lang tid (over 110 s) — intet er skrevet. (%s)", substr(m, 1, 160))
    }
    stop(e)
  }
  # Låserækkefølgen er den fælles (fortryd/slet og red_*): fortryd/slet-låsen FØRST, så tabel- og rækkelåsene. Den
  # tages på sessionen før BEGIN, fordi enhver SELECT i en REPEATABLE READ-transaktion fastlåser øjebliksbilledet, og
  # det skal først tages, når tabellåsene er givet. En ventende fortryd (eksklusiv lås) kan så ikke baglåse med
  # planen: den venter på låsen uden at holde nogen af planens tabeller. Slippes efter transaktionen.
  # Kun lock_timeout gælder for selve låsen (10 s); den sættes tilbage straks efter. Transaktionens tidsgrænser er
  # SET LOCAL i koer_transaktion_indre.
  laas_ops <- list(
    saet_lock_timeout = function() DBI::dbGetQuery(con, "SELECT current_setting('lock_timeout') AS v,
                                                           set_config('lock_timeout', '10s', false)")$v[[1]],
    laas = function() DBI::dbGetQuery(con, "SELECT pg_advisory_lock_shared(hashtextextended('daa-fortryd-slet',0))"),
    laas_struktur = function() DBI::dbGetQuery(con, "SELECT pg_advisory_lock(hashtextextended('daa-steder-struktur',0))"),
    nulstil_lock_timeout = function(gl) DBI::dbGetQuery(con, "SELECT set_config('lock_timeout', $1, false)", params = list(gl)),
    pid = function() DBI::dbGetQuery(con, "SELECT pg_backend_pid() AS pid")$pid[[1]],
    frigiv = function() DBI::dbGetQuery(con, "SELECT pg_advisory_unlock_shared(hashtextextended('daa-fortryd-slet',0)) AS ok")$ok[[1]],
    frigiv_struktur = function() DBI::dbGetQuery(con, "SELECT pg_advisory_unlock(hashtextextended('daa-steder-struktur',0)) AS ok")$ok[[1]]
  )
  tryCatch(med_fortryd_laas(laas_ops, function(pid) koer_transaktion_indre(con, plan, commit, genkoersel, pid)), error = meld)
}

# Tag fortryd/slet-låsen (delt, på sessionen) og kør krop(pid). Frigivelsen registreres, straks efter at låsen er
# givet, så enhver senere fejl (også ved tilbagestillingen af lock_timeout eller pid-opslaget) slipper den igen; den
# kører, før fejlen når kalderens tryCatch.
med_fortryd_laas <- function(ops, krop) {
  gl <- ops$saet_lock_timeout()
  ops$laas()
  on.exit(frigiv_laas(ops$frigiv), add = TRUE)
  # Strukturlåsen (steder fase 3, Codex-review PR 1 runde 2) efter fortryd/slet-låsen og før BEGIN: stedwriterne godtager
  # REPEATABLE READ, når låsen holdes før øjebliksbilledet, og stedsammenlægninger kan ikke baglåse med tabellåsene.
  # Slippes før fortryd/slet-låsen (on.exit, after = FALSE).
  if (!is.null(ops$laas_struktur)) {
    ops$laas_struktur()
    on.exit(frigiv_laas(ops$frigiv_struktur, "strukturlåsen"), add = TRUE, after = FALSE)
  }
  ops$nulstil_lock_timeout(gl)
  # pid hentes NU, uden for transaktionen (en lazy promise ville først blive slået op inde i krop, efter BEGIN).
  pid <- force(ops$pid())
  krop(pid)
}

# Supabase's transaction-pooler (port 6543) giver ikke én fast server-session, så sessionslåsen og transaktionen kan
# ende hvert sit sted. Afvises, før der tages nogen lås.
tjek_pooler_port <- function(port) {
  if (identical(trimws(as.character(port)), "6543")) {
    godser_stop("POOLER", "SUPABASE_PORT=6543 er transaction-pooleren — brug session-pooler (5432). Intet er skrevet.")
  }
  invisible(TRUE)
}

# Låsen er taget på én server-session; transaktionen skal køre på samme. En transaction-pooler (Supabase port 6543)
# kan give hvert kald sin egen session, og så holdes låsen et andet sted end skrivningerne.
tjek_samme_session <- function(pid_laas, pid_nu) {
  if (!identical(as.character(pid_laas), as.character(pid_nu))) {
    godser_stop("SESSION_SKIFTET", paste("forbindelsen skiftede server-session (%s → %s) — kører den gennem",
                                         "transaction-pooler (port 6543)? Brug session-pooler (5432). Intet er skrevet."),
                as.character(pid_laas), as.character(pid_nu))
  }
  invisible(TRUE)
}

# Slip fortryd/slet-låsen. unlock() returnerer serverens TRUE/FALSE. En død forbindelse må ikke skjule den
# oprindelige fejl (try); FALSE betyder, at låsen ikke blev holdt af denne session — det meldes højt.
frigiv_laas <- function(unlock, navn = "fortryd/slet-låsen") {
  ok <- try(unlock(), silent = TRUE)
  if (inherits(ok, "try-error")) {
    warning("FORTRYD_LAAS: kunne ikke slippe ", navn, " (forbindelsen er måske væk; den slippes, når sessionen lukkes): ",
            conditionMessage(attr(ok, "condition")), call. = FALSE)
    return(invisible(FALSE))
  }
  if (!isTRUE(as.logical(ok))) {
    warning("FORTRYD_LAAS: frigivelsen af ", navn, " gav FALSE — låsen blev ikke holdt af denne session. ",
            "Tjek pg_locks for en hængende advisory-lås og kør gennem session-pooleren (5432).", call. = FALSE)
    return(invisible(FALSE))
  }
  invisible(TRUE)
}

# Fejlens art: »samtidig« (låse-timeout 55P03, serialisering 40001, baglås 40P01 eller RPC'ernes ESTATE_FLYT_SAMTIDIG),
# »timeout« (statement_timeout, 57014) eller NA. Bruger betingelsens SQLSTATE, hvis driveren giver den (RPostgres gør
# det i dag ikke), ellers serverens egne beskedtekster — aldrig en løs kode som delstreng i vilkårlig tekst.
klassificer_fejl <- function(e) {
  st <- if (inherits(e, "condition") && !is.null(e$sqlstate)) as.character(e$sqlstate) else NA_character_
  if (!is.na(st)) {
    if (st %in% c("55P03", "40001", "40P01")) return("samtidig")
    if (st == "57014" && grepl("statement timeout", conditionMessage(e), fixed = TRUE)) return("timeout")
  }
  m <- if (inherits(e, "condition")) conditionMessage(e) else as.character(e)
  har <- function(x) grepl(x, m, useBytes = TRUE)
  if (har("ERROR:  could not serialize access") || har("ERROR:  canceling statement due to lock timeout") ||
      har("ERROR:  deadlock detected") || har("ESTATE_FLYT_SAMTIDIG:")) return("samtidig")
  if (har("ERROR:  canceling statement due to statement timeout")) return("timeout")
  NA_character_
}

koer_transaktion_indre <- function(con, plan, commit, genkoersel, pid_laas) {
  DBI::dbExecute(con, "BEGIN ISOLATION LEVEL REPEATABLE READ")
  slut <- "ROLLBACK"
  on.exit(DBI::dbExecute(con, slut), add = TRUE)
  DBI::dbExecute(con, "SET LOCAL lock_timeout = '10s'")
  DBI::dbExecute(con, "SET LOCAL statement_timeout = '110s'")
  # Fortryd/slet-låsen holdes allerede (sessionen, se koer_transaktion). Tabellåsene før første forespørgsel, så
  # REPEATABLE READ's øjebliksbillede tages, efter låsene er givet.
  DBI::dbExecute(con, "LOCK TABLE public.estate, public.relation IN SHARE ROW EXCLUSIVE MODE")
  tjek_samme_session(pid_laas, DBI::dbGetQuery(con, "SELECT pg_backend_pid() AS pid")$pid[[1]])
  if (!genkoersel && !identical(hent_kilde_hash(con), list(estate = plan$kilde_hash$estate, relation = plan$kilde_hash$relation))) {
    godser_stop("KILDE_HASH_AFVIGER", "basen ændrede sig lige før transaktionen — intet skrevet")
  }
  foer <- hent_foer(con, plan)
  # dbGetQuery, ikke dbExecute: set_config ER en SELECT.
  DBI::dbGetQuery(con, "SELECT set_config('request.jwt.claim.sub', $1, true)", params = list(GODSER_REDAKTOER_UUID))
  DBI::dbGetQuery(con, "SELECT set_config('app.change_set_id', '', true)")
  rolle <- DBI::dbGetQuery(con, "SELECT current_rolle() AS r")$r[[1]]
  if (!identical(rolle, "redaktion")) godser_stop("AKTOER", "aktøren er ikke redaktion (%s) — intet skrevet", rolle)
  log <- udfoer_plan(plan, db_ops(con), genkoersel = genkoersel)
  k <- kontroller(con, plan, foer, log)
  slut <- transaktionens_slut(commit, genkoersel, k$nye_aendringssaet)
  list(log = log, kontrol = k)
}

# Afgørelsen efter kald og kontrol: kun en frisk base (kilde_hash passer) med --jeg-mener-det committer. En genkørsel
# (kilde_hash passer ikke) rulles altid tilbage og godtages kun, når intet kald skabte et ændringssæt.
transaktionens_slut <- function(commit, genkoersel, nye_saet) {
  if (genkoersel && nye_saet > 0L) {
    godser_stop("DELVIS_UDFOERT", paste("kilde_hash passer ikke, og planen er ikke allerede udført: %d kald ville skrive",
                                        "(basen har ændret sig, siden planen blev lavet) — rullet tilbage"), nye_saet)
  }
  if (commit && !genkoersel) "COMMIT" else "ROLLBACK"
}

run_godser_fase1 <- function(args = commandArgs(trailingOnly = TRUE), godkendt = PLAN_GODKENDT_SHA256) {
  start <- Sys.time()
  opt <- parse_godser_args(args)
  plan <- laes_plan(opt$plan)
  valider_plan_form(plan)
  sha <- attr(plan, "sha256")
  message(sprintf("Plan %s (sha256 %s): %s", opt$plan, sha, taelling(plan)))

  con <- forbind(opt$db)
  on.exit(DBI::dbDisconnect(con), add = TRUE)
  basen <- DBI::dbGetQuery(con, "SELECT current_database() AS d")$d[[1]]
  skriver <- opt$skriv || opt$proev
  if (!is.null(opt$db) && skriver && !grepl("^g471_", basen)) {
    godser_stop("DB_MILJOE", "%s er ikke en prøvekopi (g471_…); intet skrevet", basen)
  }
  if (!skriver) DBI::dbExecute(con, "SET default_transaction_read_only = on")

  live <- hent_kilde_hash(con)
  vocab <- DBI::dbGetQuery(con, "SELECT code FROM vocab WHERE scheme = 'estate_slags' ORDER BY code")$code
  snapshots <- DBI::dbGetQuery(con, SQL_SNAPSHOTS)$id
  brug <- if (opt$proev && !is.null(opt$db) && !is.null(opt$plan_sha)) opt$plan_sha else godkendt
  if (!skriver) {
    # Planvisning: alle tjek, men en ikke-godkendt plan stopper ikke visningen.
    tryCatch(tjek_forudsaetninger(plan, sha, if (is.na(brug)) sha else brug, live, vocab, snapshots),
                      error = function(e) { message("STOP ved skrivning: ", conditionMessage(e)); NA })
    if (is.na(brug)) message("PLAN_GODKENDT_SHA256 er ikke sat: --jeg-mener-det vil afvise.")
    hash_ok <- identical(plan$kilde_hash$estate, live$estate) && identical(plan$kilde_hash$relation, live$relation)
    message(sprintf("Base %s: kilde_hash %s.", basen, if (hash_ok) "passer" else "passer IKKE (kun en allerede udført plan godtages)"))
    message(sprintf("Planvisning: intet skrevet (læsningen tog %.1f s). --proev-binding kører planen og ruller tilbage; --jeg-mener-det skriver.",
                    as.numeric(difftime(Sys.time(), start, units = "secs"))))
    return(invisible(plan))
  }
  frisk <- tjek_forudsaetninger(plan, sha, brug, live, vocab, snapshots)
  if (!frisk) message("kilde_hash passer ikke: tjekker, om planen allerede er udført (rulles altid tilbage).")
  res <- koer_transaktion(con, plan, commit = opt$skriv, genkoersel = !frisk)
  print(table(op = res$log$op, udfald = ifelse(is.na(res$log$change_set), "intet ændringssæt", "skrevet")))
  skriv_kontrol(res$kontrol)
  if (!is.null(opt$log)) {
    jsonlite::write_json(list(plan_sha256 = sha, base = basen, skrevet = opt$skriv && frisk, kald = res$log),
                         opt$log, auto_unbox = TRUE, pretty = TRUE, na = "null")
  }
  efter <- hent_kilde_hash(con)
  if (!frisk) {
    message("Planen er allerede udført: intet at skrive.")
  } else if (opt$skriv) {
    message(sprintf("SKREVET til %s. Ny kilde_hash: estate %s · relation %s", basen, efter$estate, efter$relation))
  } else {
    if (!identical(efter, live)) godser_stop("ROLLBACK_SPOR", "kilde_hash ændret efter ROLLBACK")
    message(sprintf("Prøvekørsel: alt rullet tilbage (kilde_hash uændret: %s).", basen))
  }
  invisible(res)
}

if (sys.nframe() == 0L) run_godser_fase1()
