# Kort spor 2: read-only udtræk af steder og godser til Wikidata-matcheren (spec D.0 og B).
#
# Afgrænsning (invariant 8, spec D.0):
#   - steder, der bruges af mindst ét faktum på en person med public.person_offentlig(id) eller en familie med
#     public.family_offentlig(id) (vielser), eller som sted_id for et gods i B, samt deres overordnede steder
#     (parent_id-kæden, højst 32 led);
#   - godser: alle estate-rækker undtagen slags = 'ikke_gods' og undtagen sammenlagte (subjekt i en relation med
#     rolle = 'sammenlagt_i').
# Ud går kun stednavne, gemte stedværdier og ANTAL offentlige fakta pr. sted — ingen personer, ingen familier, ingen
# tal for ikke-offentlige fakta.
#
# Offentlighedsfunktionerne kaldes én gang pr. person/familie (CTE), ikke pr. faktum: prods statement_timeout er 2 min.
# Kolonnerne fra kort spor 2's DDL (place.koord_kilde/wikidata_qid/koord_sikkerhed, estate.godssted_id) læses, hvis de
# findes; ellers udtrækkes de som NULL (udtrækket kan køres før DDL'en er i prod). Id'er og tal castes til int4 i SQL,
# så jsonlite ikke skal skrive integer64 (et id over int4 fejler højlydt i stedet for at blive forvansket).
#
# Kør fra repo-roden:  Rscript tools/kort-wikidata/udtraek.R <mappe>     (privat mappe uden for repoet)
# Skriver <mappe>/steder.json, <mappe>/godser.json og <mappe>/alle_steder.json (alle steder, kun til genbrug) samt
# <mappe>/kontekst.json (Task 6: pr. sted højst 8 synlige fakta med visningsnavn, faktatype og år; kun D.0-gatede).
suppressPackageStartupMessages({ library(DBI); library(RPostgres); library(jsonlite) })
source("R/tng-qa/02-pull-ours.R")

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 1 || !nzchar(args[1])) stop("Brug: Rscript tools/kort-wikidata/udtraek.R <privat mappe>")
out <- normalizePath(path.expand(args[1]), mustWork = FALSE)
repo <- normalizePath(getwd())
if (out == repo || startsWith(out, paste0(repo, .Platform$file.sep)))
  stop("Mappen ligger i repoet — brug en privat mappe uden for repoet (fx ~/.private/kort-spor2-wikidata/…)")
dir.create(out, recursive = TRUE, showWarnings = FALSE)

con <- connect_readonly(); assert_readonly(con)
on.exit(dbDisconnect(con), add = TRUE)

# SQL-udtrykket for en kolonne, der måske ikke findes endnu: "<alias>.<kolonne>" eller "NULL::<type>".
kolonne <- function(tabel, alias, navn, type) {
  findes <- dbGetQuery(con, "
    SELECT count(*)::int4 AS n FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = $1 AND column_name = $2", params = list(tabel, navn))$n > 0
  if (findes) sprintf("%s.%s", alias, navn) else {
    message(sprintf("BEMÆRK: %s.%s findes ikke endnu (DDL ikke i basen) — udtrækkes som NULL", tabel, navn))
    sprintf("NULL::%s", type)
  }
}
pl_kilde <- kolonne("place", "pl", "koord_kilde", "text")
pl_qid   <- kolonne("place", "pl", "wikidata_qid", "text")
pl_sikk  <- kolonne("place", "pl", "koord_sikkerhed", "text")
es_gsted <- kolonne("estate", "es", "godssted_id", "int4")

godser_cte <- "
  godser AS (
    SELECT es.* FROM public.estate es
    WHERE es.slags IS DISTINCT FROM 'ikke_gods'
      AND NOT EXISTS (SELECT 1 FROM public.relation r
                      WHERE r.subjekt_type = 'estate' AND r.subjekt_id = es.id AND r.rolle = 'sammenlagt_i'))"

godser <- dbGetQuery(con, paste0("WITH", godser_cte, "
  SELECT es.id::int4 AS id, es.navn, es.slags, es.sted_id::int4 AS sted_id, ", es_gsted, "::int4 AS godssted_id
  FROM godser es ORDER BY es.id"))

steder <- dbGetQuery(con, paste0("WITH RECURSIVE", godser_cte, ",
  offp AS MATERIALIZED (SELECT p.id FROM public.person p WHERE public.person_offentlig(p.id)),
  offf AS MATERIALIZED (SELECT f.id FROM public.family f WHERE public.family_offentlig(f.id)),
  brug AS (
    SELECT f.sted_id, count(*) AS n FROM public.fact f
    WHERE f.sted_id IS NOT NULL
      AND ((f.subjekt_type = 'person' AND f.subjekt_id IN (SELECT id FROM offp))
        OR (f.subjekt_type = 'family' AND f.subjekt_id IN (SELECT id FROM offf)))
    GROUP BY f.sted_id),
  direkte AS (
    SELECT sted_id AS id FROM brug
    UNION SELECT sted_id FROM godser WHERE sted_id IS NOT NULL),
  op(id, dybde) AS (
    SELECT id, 0 FROM direkte
    UNION
    SELECT pl.parent_id, op.dybde + 1 FROM op JOIN public.place pl ON pl.id = op.id
    WHERE pl.parent_id IS NOT NULL AND op.dybde < 32),
  med AS (SELECT DISTINCT id FROM op)
  SELECT pl.id::int4 AS id, pl.navn, pl.type, pl.parent_id::int4 AS parent_id, pl.lat, pl.lon,
         ", pl_kilde, " AS koord_kilde, ", pl_sikk, " AS koord_sikkerhed, ", pl_qid, " AS wikidata_qid,
         coalesce(b.n, 0)::int4 AS n_offentlige,
         (SELECT count(*) FROM godser es WHERE es.sted_id = pl.id)::int4 AS n_godser
  FROM med JOIN public.place pl ON pl.id = med.id
  LEFT JOIN brug b ON b.sted_id = pl.id
  ORDER BY pl.id"))

# Alle steder — kun som genbrugsmål for godssteder (spec B.1; controllerens afgørelse (a), fix-runde 1). Ingen
# kobling til personer eller fakta, og matcheren slår dem aldrig op i Wikidata. lat/lon er med, så Task 7 kan
# tjekke førtilstanden på et genbrugt sted, der ikke er i D.0.
alle_steder <- dbGetQuery(con, "
  SELECT pl.id::int4 AS id, pl.navn, pl.type, pl.parent_id::int4 AS parent_id, pl.lat, pl.lon
  FROM public.place pl ORDER BY pl.id")

skriv <- function(df, fil) {
  # na = 'null': NA → JSON null; digits = NA: koordinater med fuld præcision; auto_unbox: skalarer, ikke [x].
  jsonlite::write_json(df, file.path(out, fil), dataframe = "rows", na = "null", null = "null",
                       auto_unbox = TRUE, digits = NA)
}
skriv(steder, "steder.json")
skriv(godser, "godser.json")
skriv(alle_steder, "alle_steder.json")
# Kontekst til ark-siden (Task 6): pr. sted højst N_FAKTA synlige fakta med personens visningsnavn, faktatype og år.
# Kun D.0-synlige personer/familier; en familie vises uden navn. FAIL CLOSED: findes offentlighedsfunktionerne ikke
# (eller kan rollen ikke kalde dem), skrives ingen kontekst. Filen bærer gate-mærket, som byg_ark.py kræver.
N_FAKTA <- 8L
# En gammel kontekst.json fjernes først, så en fejlet gate/forespørgsel aldrig efterlader en forældet fil.
unlink(file.path(out, "kontekst.json"))
gates <- dbGetQuery(con, "
  SELECT count(*)::int4 AS n FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname IN ('person_offentlig', 'family_offentlig')")$n
if (gates < 2L) stop("Offentlighedsfunktionerne public.person_offentlig/family_offentlig findes ikke — kontekstfilen skrives ikke (fail closed)")
fakta <- dbGetQuery(con, "
  WITH offp AS MATERIALIZED (SELECT p.id FROM public.person p WHERE public.person_offentlig(p.id)),
       offf AS MATERIALIZED (SELECT f.id FROM public.family f WHERE public.family_offentlig(f.id)),
       r AS (
         SELECT f.sted_id, f.faktatype,
                CASE WHEN f.subjekt_type = 'person' THEN (SELECT p.visning_navn FROM public.person p WHERE p.id = f.subjekt_id) END AS person,
                extract(year FROM a.date_min)::int4 AS aar,
                row_number() OVER (PARTITION BY f.sted_id ORDER BY a.date_min NULLS LAST, f.id) AS rk
         FROM public.fact f
         LEFT JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
         LEFT JOIN public.assertion a ON a.id = c.valgt_assertion_id
         WHERE f.sted_id IS NOT NULL
           AND ((f.subjekt_type = 'person' AND f.subjekt_id IN (SELECT id FROM offp))
             OR (f.subjekt_type = 'family' AND f.subjekt_id IN (SELECT id FROM offf))))
  SELECT sted_id::int4 AS sted_id, faktatype, person, aar FROM r WHERE rk <= 8 ORDER BY sted_id, rk")
kontekst <- list(version = 1L, gate = "person_offentlig+family_offentlig", n_fakta_max = N_FAKTA, steder = list())
for (i in seq_len(nrow(steder))) {
  sid <- as.character(steder$id[i])
  f <- fakta[fakta$sted_id == steder$id[i], , drop = FALSE]
  kontekst$steder[[sid]] <- list(
    n = steder$n_offentlige[i],
    fakta = lapply(seq_len(nrow(f)), function(j)
      list(person = if (is.na(f$person[j])) NULL else f$person[j], faktum = f$faktatype[j],
           aar = if (is.na(f$aar[j])) NULL else f$aar[j])))
}
write_json(kontekst, file.path(out, "kontekst.json"), na = "null", null = "null", auto_unbox = TRUE, digits = NA)

cat(nrow(steder), "steder,", nrow(godser), "godser,", nrow(alle_steder), "steder i alt (kun genbrug) →", out, "\n")
