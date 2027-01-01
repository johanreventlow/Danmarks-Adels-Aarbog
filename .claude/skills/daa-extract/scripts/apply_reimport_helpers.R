reimport_hash_re <- "^[0-9a-f]{64}$"
reimport_uuid_re <- "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"

stop_reimport <- function(code) stop(code, call. = FALSE)

reimport_hash <- function(value) {
  is.character(value) && length(value) == 1L && !is.na(value) &&
    grepl(reimport_hash_re, value)
}

reimport_uuid <- function(value) {
  is.character(value) && length(value) == 1L && !is.na(value) &&
    grepl(reimport_uuid_re, value)
}

reimport_named <- function(value, expected) {
  is.list(value) && identical(sort(names(value)), sort(expected))
}

# --- 7b L0 Task 12: importstien -------------------------------------------------------------------------------------
# Et manifest med feltet import = {id, package_sha256} (build_import_manifest.py) udføres under en import-enhed:
# red_begin_import_batch i stedet for red_begin_reimport, set_element før hvert writerkald og red_finalize_import_batch
# i stedet for red_finalize_reimport. Et manifest uden import udføres præcis som før (golden-testen).
# element_key er afgørelsespakkens nøgle for elementet: afgoerelse_noegle_tekst(art, noegle) i
# tools/afgoerelsespakke/afgoerelsespakke.py, altså kanonisk JSON {"art":…,"noegle":{…}} med kun pakkens nøglefelter.
# Den bliver app.creation_import_element og dermed creation_import_write.element_id. Skrivelisten må aldrig rumme navne,
# datoer eller bogtekst (planens M4, designvalg 8), så runneren afviser alt andet end en gyldig pakkenøgle.
reimport_pakke_arter <- c("kort", "redaktoerkoe", "gennemsyn")
# `klasse` (7b L1a Task 11, designvalg 12) adskiller to afgørelsesklasser på samme post; det identificerer ikke alene.
reimport_noegle_felter <- c("record_key", "persona_key", "praedikat", "indhold_sha256", "klasse")
reimport_noegle_identificerende <- c("record_key", "persona_key", "indhold_sha256")
# Nøglekontrakten pr. klasse (designvalg 12), spejlet af build_import_manifest.NOEGLEKONTRAKT (en test sammenligner
# dem). En klasse, der kræver en afgørelse, nøgles på pakkens form (JSON); en deterministisk klasse uden afgørelse har
# nøgleformen <klasse>:<sha256 af de navnefrie nøglefelter>. De tre nye afgørelsesklasser bærer klasse=<klassen> i nøglen.
reimport_noegle_kontrakt <- list(
  source_evidence = list(kraever_afgoerelse = TRUE, noegle_felter = c("record_key")),
  person_create = list(kraever_afgoerelse = TRUE, noegle_felter = c("record_key")),
  clause_evidence = list(kraever_afgoerelse = TRUE, noegle_felter = c("klasse", "record_key")),
  record_persona_create = list(kraever_afgoerelse = TRUE, noegle_felter = c("klasse", "record_key")),
  record_placement = list(kraever_afgoerelse = TRUE, noegle_felter = c("klasse", "record_key")),
  structure_create = list(kraever_afgoerelse = FALSE, noegle_felter = c("slug_sha256", "source_id")),
  header_evidence = list(kraever_afgoerelse = FALSE, noegle_felter = c("char_from", "rule_version")))
# Runnerens egne felter på en operation; de er ikke en del af writerens payload eller den autoriserede payload.
reimport_runner_felter <- c("element_id", "dependency_class", "element_key")

# En JSON-streng som Pythons json.dumps(ensure_ascii=False): kun " \ og tegn under U+0020 escapes
# (\b \t \n \f \r med kort form, resten som \u00XX); alt andet, også æøå, / og U+2028, skrives som det er.
reimport_python_json_string <- function(value) {
  value <- enc2utf8(value)
  # Hurtig vej uden tegn under U+0020: kun \ og " escapes (samme resultat som tegn-for-tegn-vejen nedenfor).
  if (!grepl("[\x01-\x1f]", value, useBytes = TRUE))
    return(paste0("\"", gsub("\"", "\\\"", gsub("\\", "\\\\", value, fixed = TRUE), fixed = TRUE), "\""))
  kort <- c("8" = "\\b", "9" = "\\t", "10" = "\\n", "12" = "\\f", "13" = "\\r", "34" = "\\\"", "92" = "\\\\")
  tegn <- vapply(utf8ToInt(enc2utf8(value)), function(cp) {
    key <- as.character(cp)
    if (!is.na(kort[key])) return(kort[[key]])
    if (cp < 32L) return(sprintf("\\u%04x", cp))
    intToUtf8(cp)
  }, character(1))
  paste0("\"", paste(tegn, collapse = ""), "\"")
}

# afgoerelse_noegle_tekst(art, noegle): nøglerne sorteret (ASCII, som Pythons sort_keys), ingen mellemrum.
reimport_element_key_text <- function(art, noegle) {
  felter <- sort(names(noegle), method = "radix")
  enc2utf8(paste0("{\"art\":", reimport_python_json_string(art), ",\"noegle\":{",
    paste0(vapply(felter, reimport_python_json_string, character(1)), ":",
           vapply(felter, function(felt) reimport_python_json_string(noegle[[felt]]), character(1)), collapse = ","),
    "}}"))
}

# Kanonisk JSON som build_import_manifest.py's _kanonisk: json.dumps(obj, ensure_ascii=False, sort_keys=True,
# separators=(",", ":")), over en værdi læst med jsonlite::fromJSON(simplifyVector = FALSE). Et objekt er en liste med
# names (også tom: {}), et array en liste uden (også tom: []). Nøglerne sorteres efter kodepunkt (radix = C-orden på
# UTF-8-bytes, som Pythons str-orden). Heltal skrives som base-10-tokens: integer direkte, en double (jsonlite læser
# heltal over 2^31-1 som double) kun hvis den er hel og inden for JSON-safe-intervallet. Alt, der ikke kan gengives
# entydigt (ikke-hele tal, NA, dublerede nøgler, vektorer), giver REIMPORT_MANIFEST_SHA_AFVIGER: manifestet kan så ikke
# bindes til sin sha, og runneren gætter ikke. S3-importen bevarer Pythons decimaltokens gennem indlæsningen,
# da selv konvertering til en R-double kan ændre sidste ciffer eller miste forskellen på fx 1 og 1.0.
reimport_manifest_from_json <- function(raw) {
  manifest <- jsonlite::parse_json(raw, simplifyVector = FALSE)
  if (!reimport_has_import(manifest) || !"interpretation_proposals" %in% names(manifest$expected_counts))
    return(manifest)

  # Spring JSON-strenge over. Citér kun decimaltokens og tal med eksponent i den anden læsning.
  # Sammenhold de to typer, så en vilkårlig JSON-streng aldrig bliver til et tal.
  # Manifestværdier skal bruges uændret efter indlæsning: R-aritmetik kan bevare det gamle token.
  tokens <- gsub(r"{(?x) "(?:\\.|[^"\\])*" (*SKIP)(*F) | (-?(?:0|[1-9][0-9]*)(?:\.[0-9]+(?:[Ee][+-]?[0-9]+)?|[Ee][+-]?[0-9]+)) }",
                 '"\\1"', raw, perl = TRUE)
  attach_tokens <- function(value, token) {
    if (is.list(value) && length(value)) return(Map(attach_tokens, value, token))
    if (is.numeric(value) && is.character(token)) attr(value, "reimport_decimal") <- token
    value
  }
  manifest <- attach_tokens(manifest, jsonlite::parse_json(tokens, simplifyVector = FALSE))
  # B21: udsnittet af runnerens artefakt, inklusive whitespace og sidste LF.
  attr(manifest, "reimport_manifest_text") <- raw
  manifest
}

reimport_python_canonical_json <- function(value) {
  if (is.null(value)) return("null")
  if (is.list(value)) {
    felter <- names(value)
    if (is.null(felter))
      return(paste0("[", paste(vapply(value, reimport_python_canonical_json, character(1)), collapse = ","), "]"))
    if (!length(value)) return("{}")
    if (anyNA(felter) || anyDuplicated(felter)) stop_reimport("REIMPORT_MANIFEST_SHA_AFVIGER")
    orden <- order(enc2utf8(felter), method = "radix")
    return(paste0("{", paste0(vapply(felter[orden], reimport_python_json_string, character(1)), ":",
      vapply(value[orden], reimport_python_canonical_json, character(1)), collapse = ","), "}"))
  }
  if (length(value) != 1L || is.na(value)) stop_reimport("REIMPORT_MANIFEST_SHA_AFVIGER")
  if (is.character(value)) return(reimport_python_json_string(value))
  if (is.logical(value)) return(if (value) "true" else "false")
  decimal <- attr(value, "reimport_decimal", exact = TRUE)
  if (!is.null(decimal) && is.finite(value)) return(decimal)
  if (is.integer(value)) return(sprintf("%d", value))
  if (is.double(value) && is.finite(value) && value == trunc(value) && abs(value) <= reimport_json_safe_max)
    return(sprintf("%.0f", value))
  stop_reimport("REIMPORT_MANIFEST_SHA_AFVIGER")
}

# manifest_content_sha256 som build_import_manifest.py beregner den: sha256 af den kanoniske JSON (UTF-8) over hele
# manifestet uden feltet selv.
reimport_manifest_content_sha256 <- function(manifest) {
  manifest$manifest_content_sha256 <- NULL
  digest::digest(charToRaw(enc2utf8(reimport_python_canonical_json(manifest))), algo = "sha256", serialize = FALSE)
}

# Er værdien en gyldig pakkenøgle? Samme regler som afgoerelsespakke._tjek_noegle (kun de fire felter med ikke-tomme
# tekster, mindst ét identificerende felt, ingen uuid eller rent heltal, undtagen en indhold_sha256 på 64 hex-tegn),
# og teksten skal være den kanoniske form (ellers kunne samme nøgle stå med to forskellige element-id'er).
# `klasse` er operationens dependency_class: en deterministisk klasse accepterer KUN <klasse>:<hex64>, en afgørelsesklasse
# KUN pakkens JSON-form (og de nye klasser kun med klasse=<klassen> i nøglen). Uden klasse (eller en ukendt) gælder
# JSON-formen som hidtil.
reimport_element_key_valid <- function(key, klasse = NULL) {
  if (!is.character(key) || length(key) != 1L || is.na(key) || !nzchar(key) || !validUTF8(key)) return(FALSE)
  # S3 afspiller frosset runner_output gennem sin egen manifestbygger.
  if (identical(klasse, "interpretation_proposal"))
    return(grepl("^interpretation_proposal:[0-9a-f]{64}$", key))
  if (identical(klasse, "import_godkendelse"))
    return(grepl("^import_godkendelse:[0-9a-f]{64}$", key))
  if (identical(klasse, "interpretation_accept"))
    return(grepl("^interpretation_accept:[0-9a-f]{64}$", key))
  if (identical(klasse, "person_from_persona"))
    return(grepl("^person_from_persona:[0-9a-f]{64}$", key))
  if (identical(klasse, "identity_rule"))
    return(grepl("^identity_rule:[0-9a-f]{64}$", key))
  if (identical(klasse, "fact_create"))
    return(grepl("^fact_create:[0-9a-f]{64}$", key))
  if (identical(klasse, "koen_rule"))
    return(grepl("^koen_rule:[0-9a-f]{64}$", key))
  if (identical(klasse, "spouse_name"))
    return(grepl("^spouse_name:[0-9a-f]{64}$", key))
  if (identical(klasse, "spouse_create"))
    return(grepl("^spouse_create:[0-9a-f]{64}$", key))
  if (identical(klasse, "family_create"))
    return(grepl("^family_create:[0-9a-f]{64}$", key))
  if (identical(klasse, "family_marriage"))
    return(grepl("^family_marriage:[0-9a-f]{64}$", key))
  if (identical(klasse, "membership_create"))
    return(grepl("^membership_create:[0-9a-f]{64}$", key))
  if (identical(klasse, "samme_som"))
    return(grepl("^samme_som:[0-9a-f]{64}$", key))
  if (identical(klasse, "tillaeg"))
    return(grepl("^tillaeg:[0-9a-f]{64}$", key))
  # 7b L1b Task 20g: relationspersonaer (skelet); elementets id er relation-persona:<interpretation_key>.
  if (identical(klasse, "relation_persona"))
    return(grepl("^relation_persona:[0-9a-f]{64}$", key))
  # 7b L1b Task 15a (K1): importens overgange (aktivér, skjul, fortryd).
  if (is.character(klasse) && length(klasse) == 1L && !is.na(klasse) &&
      klasse %in% c("import_activate", "import_hide", "import_reverse"))
    return(grepl(paste0("^", klasse, ":[0-9a-f]{64}$"), key))
  kontrakt <- if (is.character(klasse) && length(klasse) == 1L && !is.na(klasse)) reimport_noegle_kontrakt[[klasse]] else NULL
  if (!is.null(kontrakt) && !isTRUE(kontrakt$kraever_afgoerelse))
    return(grepl(paste0("^", klasse, ":[0-9a-f]{64}$"), key))
  # Kun en JSON-tekst parses: jsonlite::fromJSON læser ellers en streng, der ligner en sti eller en URL, som fil/URL.
  if (!startsWith(key, "{\"art\":") || !isTRUE(jsonlite::validate(key))) return(FALSE)
  parsed <- tryCatch(jsonlite::fromJSON(key, simplifyVector = FALSE), error = function(e) NULL)
  if (!reimport_named(parsed, c("art", "noegle"))) return(FALSE)
  art <- parsed$art
  noegle <- parsed$noegle
  if (!is.character(art) || length(art) != 1L || !art %in% reimport_pakke_arter) return(FALSE)
  felter <- names(noegle)
  if (!is.list(noegle) || !length(noegle) || is.null(felter) || anyDuplicated(felter) ||
      !all(felter %in% reimport_noegle_felter) || !any(felter %in% reimport_noegle_identificerende)) return(FALSE)
  for (felt in felter) {
    vaerdi <- noegle[[felt]]
    if (!is.character(vaerdi) || length(vaerdi) != 1L || is.na(vaerdi) || !nzchar(vaerdi)) return(FALSE)
    if (identical(felt, "indhold_sha256") && grepl("^[0-9a-fA-F]{64}$", vaerdi)) next
    if (grepl("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", trimws(vaerdi)) ||
        grepl("^[+-]?[0-9]+$", trimws(vaerdi))) return(FALSE)
  }
  if (!is.null(kontrakt)) {
    # De nye afgørelsesklasser: præcis record_key og klasse=<klassen>; L0's to klasser har ingen klasse i nøglen.
    ny <- !identical(kontrakt$noegle_felter, "record_key")
    if (ny && (!setequal(felter, kontrakt$noegle_felter) || !identical(noegle[["klasse"]], klasse))) return(FALSE)
    if (!ny && "klasse" %in% felter) return(FALSE)
  }
  identical(reimport_element_key_text(art, noegle), enc2utf8(key))
}

# Codex-review af #786, fund 7: en relationspersonas element_key er afledt af payloadens interpretation_key, som
# byg_relationspersona_manifest.py gør det (deterministisk_noegle_tekst("relation_persona", {"interpretation_key": ...}):
# "relation_persona:" + sha256 af den kanoniske JSON). Formen alene er ikke nok: runneren mærker skrivelisten med nøglen.
reimport_relation_persona_key <- function(interpretation_key) {
  paste0("relation_persona:", digest::digest(charToRaw(enc2utf8(reimport_python_canonical_json(
    list(interpretation_key = interpretation_key)))), algo = "sha256", serialize = FALSE))
}

# #883: elementet i et tillæg er tillaeg:<trin>:<nøgle> med serverens form (private.tillaeg_element_led). Navnet gemmes i databasen og må ikke rumme et
# navn eller en dato. Formen kan ikke se dem alle; resten afviser serveren ved autorisationen (TILLAEG_NOEGLE_UKENDT). Fælles eksempler med SQL og Python: tests/sql/import-kontrol/tillaeg-noegler.json.
reimport_tillaeg_element_ok <- function(operation) {
  if (!identical(operation$dependency_class, "tillaeg")) return(TRUE)
  id <- operation$element_id
  is.character(id) && length(id) == 1L && !is.na(id) &&
    grepl("^tillaeg:[a-z_]+:[A-Za-z0-9](?:[A-Za-z0-9._:#-]|/[vf][0-9]){0,199}\\z", id, perl = TRUE) &&
    !grepl("[A-Z][a-z]{2}", id, perl = TRUE)
}

reimport_relation_persona_key_ok <- function(operation) {
  if (!identical(operation[["dependency_class"]], "relation_persona")) return(TRUE)
  ik <- operation[["interpretation_key"]]
  is.character(ik) && length(ik) == 1L && !is.na(ik) && nzchar(ik) &&
    identical(operation[["element_key"]], reimport_relation_persona_key(ik))
}

# Writerens payload og den autoriserede payload: operationen uden runnerens felter. Begge steder bruger DENNE funktion,
# så de altid er ens (ellers REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED).
reimport_operation_payload <- function(operation) {
  for (felt in reimport_runner_felter) operation[[felt]] <- NULL
  # En tom payload skal nå serveren som {} og ikke som [].
  if (!length(operation)) return(stats::setNames(list(), character()))
  operation
}

reimport_has_import <- function(manifest) "import" %in% names(manifest)

# R1-metadata er manifestfelter og indgår i dets kanoniske hash. De transporteres uden for counts og elementmap.
reimport_import_authorization_args <- function(manifest) {
  metadata <- manifest[intersect(c("operationsklasse", "koersel"), names(manifest))]
  manifest_text <- attr(manifest, "reimport_manifest_text", exact = TRUE)
  # En overgang (aktivér, skjul, fortryd) hører altid til en import og autoriseres importbundet, også uden R1-metadata og tekst (I7).
  overgang <- is.list(manifest$operations) && any(vapply(manifest$operations, function(operation)
    is.list(operation) && isTRUE(operation[["dependency_class"]] %in% c("import_activate", "import_hide", "import_reverse")), logical(1)))
  if (!overgang && !length(metadata) && is.null(manifest_text)) return(list())
  list(manifest$import$id,
       if (length(metadata)) jsonlite::toJSON(metadata, auto_unbox = TRUE) else NA_character_,
       if (!is.null(manifest_text)) manifest_text else NA_character_)
}

# Aktøren, når DAA_REIMPORT_ACTOR_ID ikke er sat (kun importstien): den ene redaktør. Ingen eller flere giver
# REIMPORT_ACTOR_TVETYDIG; runneren gætter aldrig.
resolve_import_actor <- function(query) {
  rows <- query("SELECT id::text AS id FROM public.profiles WHERE rolle='redaktion'")
  if (!is.data.frame(rows) || nrow(rows) != 1L || !reimport_uuid(as.character(rows$id[[1L]])))
    stop_reimport("REIMPORT_ACTOR_TVETYDIG")
  as.character(rows$id[[1L]])
}

validate_reimport_manifest <- function(manifest) {
  required <- c("manifest_content_sha256", "source", "expected_counts", "operations")
  # "provenance" (#148 4.1c) er en ikke-autoriserende blok, der binder manifestet til
  # ledgerfilens og renditionens hashes. Den sendes aldrig til databasen; den gør det
  # muligt at se, hvilket artefakt et manifest er bygget af.
  # "import" (7b L0 Task 12) = {id, package_sha256} fra build_import_manifest.py: manifestet udføres under importen.
  optional <- c("dispositions", "provenance", "import", "koersel", "operationsklasse")
  if (!is.list(manifest) || !all(required %in% names(manifest)) ||
      !all(names(manifest) %in% c(required, optional)) || anyDuplicated(names(manifest)) ||
      !reimport_hash(manifest$manifest_content_sha256) ||
      !reimport_named(manifest$source, c("id", "profile_id", "profile_sha256")) ||
      !is.integer(manifest$source$id) || length(manifest$source$id) != 1L ||
      is.na(manifest$source$id) || manifest$source$id <= 0L ||
      !is.character(manifest$source$profile_id) || length(manifest$source$profile_id) != 1L ||
      is.na(manifest$source$profile_id) || !nzchar(manifest$source$profile_id) ||
      !reimport_hash(manifest$source$profile_sha256))
    stop_reimport("REIMPORT_MANIFEST_PROFILE_INVALID")
  # 7b L1b Task 15a (M9): en overgang hører til en import; et manifest uden import afvises med en tydelig kode før SQL.
  if (!reimport_has_import(manifest) && is.list(manifest$operations) &&
      any(vapply(manifest$operations, function(operation)
        is.list(operation) && any(identical(operation$dependency_class, "import_activate"),
          identical(operation$dependency_class, "import_hide"), identical(operation$dependency_class, "import_reverse")),
        logical(1))))
    stop_reimport("REIMPORT_OVERGANG_IMPORT_KRAEVET")
  r1_fields <- intersect(c("operationsklasse", "koersel"), names(manifest))
  if (length(r1_fields) &&
      (!reimport_has_import(manifest) ||
       !(identical(manifest$operationsklasse, "skelet") && !"koersel" %in% r1_fields) &&
       !(identical(manifest$operationsklasse, "slettes") && is.integer(manifest$koersel) &&
         length(manifest$koersel) == 1L && !is.na(manifest$koersel) && manifest$koersel > 0L)))
    stop_reimport("REIMPORT_MANIFEST_IMPORT_METADATA_INVALID")
  count_names <- names(manifest$expected_counts)
  base_counts <- c("source_evidence", "person_creates", "canonical_delta")
  if (!is.list(manifest$expected_counts) ||
      !(identical(sort(count_names), sort(base_counts)) ||
        identical(sort(count_names), sort(c(base_counts, "legacy_migrations"))) ||
        identical(sort(count_names), sort(c(base_counts, "clause_evidence"))) ||
        identical(sort(count_names), sort(c(base_counts, "interpretation_proposals"))) ||
        identical(sort(count_names), sort(c(base_counts, "clause_revisions"))) ||
        identical(sort(count_names), sort(c(base_counts, "source_text_revision"))) ||
        identical(sort(count_names), sort(c(base_counts, "structure_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "record_persona_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "header_evidence"))) ||
        identical(sort(count_names), sort(c(base_counts, "record_placement"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse"))) ||
        identical(sort(count_names), sort(c(base_counts, "interpretation_accept"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona"))) ||
        identical(sort(count_names), sort(c(base_counts, "identity_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "identity_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "fact_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "fact_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "fact_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "koen_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "koen_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "fact_create", "koen_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "koen_rule"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule"))) ||
        # 7b L1b Task 11 (S6): ægtefælleoperationerne alene og sammen med resten af rygraden.
        identical(sort(count_names), sort(c(base_counts, "spouse_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "spouse_name"))) ||
        identical(sort(count_names), sort(c(base_counts, "spouse_name", "spouse_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "spouse_name", "spouse_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "fact_create", "spouse_name", "spouse_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "fact_create", "koen_rule", "spouse_name", "spouse_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule", "spouse_name", "spouse_create"))) ||
        # 7b L1b Task 12a (B37): familieelementet alene og sammen med resten af rygraden.
        identical(sort(count_names), sort(c(base_counts, "family_create"))) ||
        # 7b L1b Task 12b (B37h): ægteskabselementet (element 3) alene og sammen med resten af rygraden.
        identical(sort(count_names), sort(c(base_counts, "family_marriage"))) ||
        identical(sort(count_names), sort(c(base_counts, "family_create", "family_marriage"))) ||
        identical(sort(count_names), sort(c(base_counts, "family_create", "interpretation_accept", "family_marriage"))) ||
        identical(sort(count_names), sort(c(base_counts, "interpretation_accept", "family_marriage"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule", "spouse_name", "spouse_create", "family_create", "family_marriage"))) ||
        # 7b L1b Task 20g: relationspersonaerne (skelet) står alene i deres manifest; tællingen hedder som serverens.
        identical(sort(count_names), sort(c(base_counts, "relation_personas"))) ||
        # 7b L1b Task 13 (B38): medlemskabselementet alene og sammen med resten af rygraden.
        identical(sort(count_names), sort(c(base_counts, "membership_create"))) ||
        # Samme person i to poster: forbindelserne står alene i deres manifest.
        identical(sort(count_names), sort(c(base_counts, "samme_som"))) ||
        # #883: et tillægs elementer står alene i deres manifest.
        identical(sort(count_names), sort(c(base_counts, "tillaeg"))) ||
        # 7b L1b Task 15a (K1): en overgang (aktivér, skjul eller fortryd) er præcis ét element og står alene i sit manifest.
        identical(sort(count_names), sort(c(base_counts, "import_activate"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_hide"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_reverse"))) ||
        identical(sort(count_names), sort(c(base_counts, "person_from_persona", "membership_create"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule", "membership_create", "spouse_name", "spouse_create", "family_create", "family_marriage"))) ||
        identical(sort(count_names), sort(c(base_counts, "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule", "spouse_name", "spouse_create", "family_create")))) ||
      any(!vapply(manifest$expected_counts, function(value) is.integer(value) && length(value) == 1L &&
        !is.na(value) && value >= 0L, logical(1))) || !is.list(manifest$operations))
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  if (!all(vapply(manifest$operations, function(operation)
    is.list(operation) && is.character(operation$element_id) && length(operation$element_id) == 1L &&
      nzchar(operation$element_id) &&
      operation$dependency_class %in% c("source_evidence", "person_create", "legacy_migration",
                                        "clause_evidence", "interpretation_proposal", "clause_revision",
                                        "source_text_revision", "structure_create", "record_persona_create",
                                        "header_evidence", "record_placement", "import_godkendelse",
                                        "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule",
                                        "spouse_name", "spouse_create", "family_create", "family_marriage", "membership_create", "samme_som", "tillaeg", "relation_persona",
                                        "import_activate", "import_hide", "import_reverse"),
    logical(1))) || anyDuplicated(vapply(manifest$operations, `[[`, "", "element_id")))
    stop_reimport("REIMPORT_MANIFEST_OPERATIONS_INVALID")
  counts <- c(
    source_evidence = sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "source_evidence"), logical(1))),
    person_creates = sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "person_create"), logical(1))),
    canonical_delta = 0L
  )
  has_legacy_migration_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "legacy_migration"), logical(1)))
  if ("legacy_migrations" %in% count_names) {
    counts[["legacy_migrations"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "legacy_migration"), logical(1)))
  } else if (has_legacy_migration_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  has_clause_evidence_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "clause_evidence"), logical(1)))
  if ("clause_evidence" %in% count_names) {
    counts[["clause_evidence"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "clause_evidence"), logical(1)))
  } else if (has_clause_evidence_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  has_clause_revision_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "clause_revision"), logical(1)))
  if ("clause_revisions" %in% count_names) {
    counts[["clause_revisions"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "clause_revision"), logical(1)))
  } else if (has_clause_revision_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  # Kildetekst-revision (trin 6a): tællingen hedder som basens (source_text_revision, ental).
  has_source_text_revision_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "source_text_revision"), logical(1)))
  if ("source_text_revision" %in% count_names) {
    counts[["source_text_revision"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "source_text_revision"), logical(1)))
  } else if (has_source_text_revision_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  has_proposal_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "interpretation_proposal"), logical(1)))
  if ("interpretation_proposals" %in% count_names) {
    counts[["interpretation_proposals"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "interpretation_proposal"), logical(1)))
  } else if (has_proposal_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  # 7b L1a Task 5: structure_create (tællingen hedder som basens, ental).
  has_structure_create_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "structure_create"), logical(1)))
  if ("structure_create" %in% count_names) {
    counts[["structure_create"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "structure_create"), logical(1)))
  } else if (has_structure_create_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  # 7b L1a Task 6: record_persona_create (tællingen hedder som basens, ental).
  has_record_persona_create_ops <- any(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "record_persona_create"), logical(1)))
  if ("record_persona_create" %in% count_names) {
    counts[["record_persona_create"]] <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, "record_persona_create"), logical(1)))
  } else if (has_record_persona_create_ops) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  # 7b L1a Task 7: header_evidence og record_placement (S4; tællingerne hedder som basens, ental).
  for (klasse in c("header_evidence", "record_placement", "import_godkendelse", "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule", "spouse_name", "spouse_create", "family_create", "family_marriage", "membership_create", "samme_som", "tillaeg", "import_activate", "import_hide", "import_reverse")) {
    antal <- sum(vapply(manifest$operations, function(operation)
      identical(operation$dependency_class, klasse), logical(1)))
    if (klasse %in% count_names) {
      counts[[klasse]] <- antal
    } else if (antal > 0L) {
      stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
    }
  }
  # 7b L1b Task 20g: klassen hedder relation_persona, men tællingen relation_personas (serverens navn).
  antal_relationspersonaer <- sum(vapply(manifest$operations, function(operation)
    identical(operation$dependency_class, "relation_persona"), logical(1)))
  if ("relation_personas" %in% count_names) {
    counts[["relation_personas"]] <- antal_relationspersonaer
  } else if (antal_relationspersonaer > 0L) {
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  }
  if (!all(vapply(names(counts), function(name)
    identical(manifest$expected_counts[[name]], counts[[name]]), logical(1))))
    stop_reimport("REIMPORT_MANIFEST_COUNTS_INVALID")
  if ("import_godkendelse" %in% count_names && !reimport_has_import(manifest))
    stop_reimport("REIMPORT_MANIFEST_IMPORT_INVALID")
  if (!is.null(manifest$dispositions) && !is.list(manifest$dispositions))
    stop_reimport("REIMPORT_MANIFEST_DISPOSITIONS_INVALID")
  if (reimport_has_import(manifest)) {
    if (!reimport_named(manifest$import, c("id", "package_sha256")) || !reimport_uuid(manifest$import$id) ||
        !reimport_hash(manifest$import$package_sha256))
      stop_reimport("REIMPORT_MANIFEST_IMPORT_INVALID")
    keys <- lapply(manifest$operations, `[[`, "element_key")
    if (!all(vapply(manifest$operations, function(op) reimport_element_key_valid(op[["element_key"]], op[["dependency_class"]]),
                    logical(1))) || anyDuplicated(unlist(keys)))
      stop_reimport("REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
    if (!all(vapply(manifest$operations, reimport_relation_persona_key_ok, logical(1))))
      stop_reimport("REIMPORT_MANIFEST_ELEMENT_KEY_INVALID")
    # Det indre felt genberegnes (Codex HØJ1): autorisationen og batchen binder manifest_content_sha256, så et manifest,
    # hvor import.id, package_sha256, provenance eller en operation er ændret uden at feltet er fulgt med, må ikke
    # kunne genbruge en autorisation. Før ethvert gatewaykald (validate_reimport_manifest kaldes først i
    # execute_reimport). Manifester uden import (dagens byggere) kontrolleres ikke her; golden-testen er uændret.
    if (!identical(reimport_manifest_content_sha256(manifest), manifest$manifest_content_sha256))
      stop_reimport("REIMPORT_MANIFEST_SHA_AFVIGER")
  }
  if (!all(vapply(manifest$operations, reimport_tillaeg_element_ok, logical(1))))
    stop_reimport("REIMPORT_MANIFEST_ELEMENT_ID_INVALID")
  for (operation in manifest$operations) {
    if (identical(operation$dependency_class, "interpretation_proposal") &&
        (!is.list(operation$claims) || !all(vapply(operation$claims, reimport_proposal_claim_valid, logical(1)))))
      stop_reimport("REIMPORT_MANIFEST_PROPOSAL_VALUE_INVALID")
  }
  invisible(manifest)
}

# Modtagergrænsen for proposal-claims (#196). Ethvert tal i en claim-værdi skal være et
# helt tal i JSON-safe-intervallet, så R, jsonlite og SQL bærer præcis samme token.
reimport_json_safe_max <- 9007199254740991

reimport_proposal_value_valid <- function(value) {
  if (is.null(value)) return(TRUE)
  if (is.list(value)) return(all(vapply(value, reimport_proposal_value_valid, logical(1))))
  if (is.character(value) || is.logical(value) || is.integer(value)) return(!anyNA(value))
  if (is.double(value)) return(all(is.finite(value)) && all(value == trunc(value)) &&
    all(abs(value) <= reimport_json_safe_max))
  FALSE
}

reimport_proposal_claim_valid <- function(claim) {
  is.list(claim) && reimport_proposal_value_valid(claim$value)
}

# Den ENE serializer for proposal-payloads. Hele tal skrives som fulde base-10-tokens
# (aldrig eksponent), andre tal med korteste round-trip-repræsentation. jsonlite's
# digits=17 er bevidst fravalgt: den skriver 0.9 som 0.90000000000000002.
reimport_proposal_json_number <- function(x) {
  if (!is.finite(x)) stop_reimport("REIMPORT_PROPOSAL_SERIALIZATION_INVALID")
  decimal <- attr(x, "reimport_decimal", exact = TRUE)
  if (!is.null(decimal)) return(structure(decimal, class = "json"))
  if (x == trunc(x)) {
    if (abs(x) > reimport_json_safe_max) stop_reimport("REIMPORT_PROPOSAL_SERIALIZATION_INVALID")
    return(structure(if (x == 0) "0" else sprintf("%.0f", x), class = "json"))
  }
  for (digits in 15:17) {
    token <- sprintf(paste0("%.", digits, "g"), x)
    if (as.numeric(token) == x) break
  }
  structure(token, class = "json")
}

reimport_proposal_json_prepare <- function(value) {
  if (is.list(value)) {
    prepared <- lapply(value, reimport_proposal_json_prepare)
    attributes(prepared) <- attributes(value)
    return(prepared)
  }
  if (is.double(value)) {
    if (length(value) == 1L) return(reimport_proposal_json_number(value))
    return(lapply(value, reimport_proposal_json_number))
  }
  value
}

reimport_proposal_json <- function(value) {
  jsonlite::toJSON(reimport_proposal_json_prepare(value), auto_unbox = TRUE, null = "null",
    json_verbatim = TRUE, digits = NA)
}

reimport_authorized_payloads_json <- function(manifest) {
  payloads <- reimport_authorized_payloads(manifest)
  if ("interpretation_proposals" %in% names(manifest$expected_counts))
    reimport_proposal_json(payloads)
  else jsonlite::toJSON(payloads, auto_unbox = TRUE, null = "null")
}

reimport_authorized_payloads <- function(manifest) {
  validate_reimport_manifest(manifest)
  payloads <- lapply(manifest$operations, reimport_operation_payload)
  names(payloads) <- vapply(manifest$operations, `[[`, "", "element_id")
  payloads
}

reimport_writer_expected_counts <- function(manifest) {
  validate_reimport_manifest(manifest)
  manifest$expected_counts[intersect(
    c("person_creates", "source_evidence", "legacy_migrations", "clause_evidence",
      "interpretation_proposals", "clause_revisions", "source_text_revision", "structure_create",
      "record_persona_create", "header_evidence", "record_placement", "import_godkendelse",
      "interpretation_accept", "person_from_persona", "identity_rule", "fact_create", "koen_rule",
      "spouse_name", "spouse_create", "family_create", "family_marriage", "membership_create", "samme_som", "tillaeg", "relation_personas",
      "import_activate", "import_hide", "import_reverse"),
    names(manifest$expected_counts))]
}

validate_reimport_preflight <- function(preflight, manifest) {
  required <- c("database_identity", "actor_id", "transaction_read_only", "source", "locked_payload_count")
  if (!reimport_named(preflight, required) ||
      !is.character(preflight$database_identity) || length(preflight$database_identity) != 1L ||
      is.na(preflight$database_identity) || !nzchar(preflight$database_identity) ||
      !reimport_uuid(preflight$actor_id) ||
      !identical(preflight$transaction_read_only, "off") ||
      !identical(preflight$source, manifest$source) ||
      !is.integer(preflight$locked_payload_count) || length(preflight$locked_payload_count) != 1L ||
      !identical(preflight$locked_payload_count, as.integer(length(manifest$operations))))
    stop_reimport("REIMPORT_DATABASE_PROFILE_MISMATCH")
  invisible(preflight)
}

validate_reimport_authorization <- function(authorization) {
  if (!is.list(authorization) || !reimport_uuid(authorization$id))
    stop_reimport("REIMPORT_AUTHORIZATION_REQUIRED")
  invisible(authorization)
}

validate_reimport_authorization_binding <- function(binding, authorization, manifest, preview_sha256, database_identity) {
  required <- c("authorization_id", "database_identity", "source", "manifest_sha256", "preview_sha256")
  if (!reimport_named(binding, required) || !reimport_uuid(binding$authorization_id) ||
      !identical(binding$authorization_id, authorization$id) ||
      !identical(binding$database_identity, database_identity) ||
      !identical(binding$source, manifest$source) ||
      !identical(binding$manifest_sha256, manifest$manifest_content_sha256) ||
      !identical(binding$preview_sha256, preview_sha256))
    stop_reimport("REIMPORT_AUTHORIZATION_BINDING_INVALID")
  invisible(binding)
}

validate_reimport_batch_result <- function(result, batch_id) {
  required <- c("batch_id", "status", "replayed", "person_id_map")
  # En finaliseret batch med relationspersonaer bærer også relation_results (private.relation_batch_results); uden den
  # undtagelse kan en anvendt relationspersona-batch ikke afspilles, og importkæden går i stå ved trinnet.
  if (is.list(result) && identical(result$status, "finalized") && !is.null(result$relation_results)) {
    if (!is.list(result$relation_results) || !length(result$relation_results))
      stop_reimport("REIMPORT_BATCH_RESULT_INVALID")
    required <- c(required, "relation_results")
  }
  if (!reimport_named(result, required) || !identical(result$batch_id, batch_id) ||
      !is.character(result$status) || length(result$status) != 1L || is.na(result$status) ||
      !result$status %in% c("open", "finalized") || !is.logical(result$replayed) ||
      length(result$replayed) != 1L || is.na(result$replayed) || !is.list(result$person_id_map))
    stop_reimport("REIMPORT_BATCH_RESULT_INVALID")
  map_names <- names(result$person_id_map)
  if (length(result$person_id_map) && (is.null(map_names) || any(!nzchar(map_names)) ||
      anyDuplicated(map_names) || any(!vapply(result$person_id_map, function(value)
        (is.integer(value) || is.numeric(value)) && length(value) == 1L && !is.na(value) && value > 0 &&
          identical(value, as.integer(value)), logical(1)))))
    stop_reimport("REIMPORT_BATCH_RESULT_INVALID")
  if (identical(result$status, "open") && (isTRUE(result$replayed) || length(result$person_id_map)))
    stop_reimport("REIMPORT_BATCH_RESULT_INVALID")
  if (identical(result$status, "finalized") && !isTRUE(result$replayed))
    stop_reimport("REIMPORT_BATCH_RESULT_INVALID")
  invisible(result)
}

# Ét manifest i en åben transaktion: lås, efterprøvning, autorisation, batch, skrivninger og finalize. Kalderen ejer transaktionen (begin, commit og
# rollback) og alle udskrifter. execute_reimport kører den én gang; et tillæg (apply_tillaeg.R) én gang pr. manifest i samme transaktion og med
# `samlet`: et manifests trin sendes da i ét kald. Svaret: {status, batch_id, person_id_map, authorization, skriveliste}; »already_applied«, når
# batchen var skrevet i forvejen.
reimport_manifest_kerne <- function(call, manifest, preview_sha256, mode, authorization, authorization_policy = "auto_dry_run",
                                    transaction_entry = NULL, samlet = FALSE) {
  call("advisory_lock", manifest$source)
  if (!is.null(transaction_entry)) transaction_entry()
  server_preflight <- call("preflight", manifest)
  validate_reimport_preflight(server_preflight, manifest)
  resolved_authorization <- if (identical(authorization_policy, "external")) authorization else
    call("authorize", manifest, preview_sha256, mode, authorization)
  validate_reimport_authorization(resolved_authorization)
  validate_reimport_authorization_binding(
    call("preflight_authorization", resolved_authorization, manifest, preview_sha256),
    resolved_authorization, manifest, preview_sha256, server_preflight$database_identity)
  # Importstien (manifest$import): red_begin_import_batch kobler batchen til importen og tænder fangsten; et replay
  # (finaliseret batch) logges der som audit (element_id 'replay'). Uden import: præcis dagens kald.
  import_path <- reimport_has_import(manifest)
  # 7b L1b Task 15a (K3): et manifest med en overgang (aktivér, skjul, fortryd) begynder med red_begin_import_overgang.
  overgang <- any(vapply(manifest$operations, function(operation)
    operation$dependency_class %in% c("import_activate", "import_hide", "import_reverse"), logical(1)))
  batch_id <- call(if (overgang) "begin_import_overgang" else if (import_path) "begin_import_batch" else "begin_batch",
    resolved_authorization, manifest, preview_sha256)
  if (!reimport_uuid(batch_id)) stop_reimport("REIMPORT_BATCH_RESULT_INVALID")
  batch_result <- call("batch_result", resolved_authorization, batch_id)
  validate_reimport_batch_result(batch_result, batch_id)
  if (identical(batch_result$status, "finalized"))
    return(list(status = "already_applied", batch_id = batch_id, person_id_map = batch_result$person_id_map, authorization = resolved_authorization))
  person_id_map <- list()
  if (samlet && all(vapply(manifest$operations, `[[`, "", "dependency_class") == "tillaeg"))
    validate_tillaeg_kvitteringer(call("tillaeg_samlet", batch_id, manifest$operations), manifest$operations)
  else for (operation in manifest$operations) {
    payload <- reimport_operation_payload(operation)
    # Elementmærket (pakkenøglen, M4) før writerkaldet: fangsten skriver det i creation_import_write.element_id.
    if (import_path) call("set_element", operation$element_key)
    if (identical(operation$dependency_class, "source_evidence")) {
      call("source_evidence", batch_id, operation$element_id, payload)
    } else if (identical(operation$dependency_class, "legacy_migration")) {
      call("legacy_migration", batch_id, operation$element_id, payload)
    } else if (identical(operation$dependency_class, "clause_evidence")) {
      call("clause_evidence", batch_id, operation$element_id, payload)
    } else if (identical(operation$dependency_class, "clause_revision")) {
      call("clause_revision", batch_id, operation$element_id, payload)
    } else if (identical(operation$dependency_class, "source_text_revision")) {
      # Kvitteringen skal svare til payloaden: alle klausuler skrevet og præcis de forventede nøgler
      # forældet (writeren afviser drift; dette fanger en gateway, der taber noget undervejs).
      receipt <- call("source_text_revision", batch_id, operation$element_id, payload)
      if (!identical(as.integer(receipt$clauses_written), length(operation$clauses)) ||
          !identical(as.character(unlist(receipt$superseded_keys)),
                     as.character(unlist(operation$expected_superseded_keys))))
        stop_reimport("REIMPORT_WRITER_SOURCE_TEXT_REVISION_RECEIPT_MISMATCH")
    } else if (identical(operation$dependency_class, "interpretation_proposal")) {
      # Writeren returnerer interpretations_written pr. element. Batchens
      # expected_counts tæller kun ELEMENTER, så et tabt claim ville slippe
      # igennem serverens finalize. Denne kontrol er den eneste, der er på
      # claim-niveau.
      written <- call("interpretation_proposal", batch_id, operation$element_id, payload)
      if (!identical(as.integer(written$interpretations_written), length(operation$claims)))
        stop_reimport("REIMPORT_WRITER_INTERPRETATION_COUNT_MISMATCH")
    } else if (identical(operation$dependency_class, "structure_create")) {
      # 7b L1a Task 5: kvitteringen siger oprettet eller genbrugt; alt andet er en gateway, der har tabt svaret.
      receipt <- call("structure_create", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_STRUCTURE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "record_persona_create")) {
      # 7b L1a Task 6: en persona uden identitet på helpostens mention; kvitteringen siger oprettet eller genbrugt.
      receipt <- call("record_persona_create", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_RECORD_PERSONA_CREATE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "header_evidence")) {
      # 7b L1a Task 7 (S4): én strukturel overskrift; kvitteringen siger oprettet eller genbrugt.
      receipt <- call("header_evidence", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_HEADER_EVIDENCE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "record_placement")) {
      # 7b L1a Task 7 (S4): importens record placeret i stamtavlen; kvitteringen siger oprettet eller genbrugt.
      receipt <- call("record_placement", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_RECORD_PLACEMENT_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "import_godkendelse")) {
      call("import_godkendelse", batch_id, operation$element_id, payload)
    } else if (identical(operation$dependency_class, "interpretation_accept")) {
      # 7b L1b Task 6 (B27): importens accept af et kerneforslag; kvitteringen siger accepteret eller genbrugt.
      receipt <- call("interpretation_accept", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("accepteret", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_INTERPRETATION_ACCEPT_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "identity_rule")) {
      # 7b L1b Task 8: regelafgørelse for identitet (import_regel); writeren returnerer en kvittering (bundet/genbrugt).
      receipt <- call("identity_rule", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("bundet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_IDENTITY_RULE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "fact_create")) {
      # 7b L1b Task 9: navn, fødsel eller død for en importeret person (S7a); writeren returnerer en kvittering (skrevet/genbrugt).
      receipt <- call("fact_create", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("skrevet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_FACT_CREATE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "koen_rule")) {
      # 7b L1b Task 10: køn for en importeret person (B35); writeren returnerer en kvittering (sat/uaendret).
      receipt <- call("koen_rule", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("sat", "uaendret"))
        stop_reimport("REIMPORT_WRITER_KOEN_RULE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "spouse_name")) {
      # 7b L1b Task 11 (B36c): ægtefællens navneforslag; kvittering accepteret/genbrugt.
      receipt <- call("spouse_name", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("accepteret", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_SPOUSE_NAME_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "spouse_create")) {
      # 7b L1b Task 11 (B36b): ægtefællens person; kvittering oprettet.
      receipt <- call("spouse_create", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !identical(receipt$status, "oprettet"))
        stop_reimport("REIMPORT_WRITER_SPOUSE_CREATE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "family_create")) {
      # 7b L1b Task 12a (B37): familien med forælder, ægtefælle og børn; kvittering oprettet/genbrugt.
      receipt <- call("family_create", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_FAMILY_CREATE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "family_marriage")) {
      # 7b L1b Task 12b (B37h): ægteskabets promotion og ægtefællens række; kvittering oprettet/genbrugt.
      receipt <- call("family_marriage", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_FAMILY_MARRIAGE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "membership_create")) {
      # 7b L1b Task 13 (B38): slægts- og linjemedlemskab for en importeret person; kvittering oprettet/genbrugt.
      receipt <- call("membership_create", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt"))
        stop_reimport("REIMPORT_WRITER_MEMBERSHIP_CREATE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "samme_som")) {
      # Forbindelsen mellem to personrækker for samme person; »findes« er redaktionens egen, der allerede står der.
      receipt <- call("samme_som", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L ||
          !receipt$status %in% c("oprettet", "genbrugt", "findes"))
        stop_reimport("REIMPORT_WRITER_SAMME_SOM_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "tillaeg")) {
      # #883: ét trin i et tillæg. Hvert trin har sine egne statusser; serveren kræver, at der er én, og kender de ord, der må stå.
      receipt <- call("tillaeg", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L)
        stop_reimport("REIMPORT_WRITER_TILLAEG_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "relation_persona")) {
      # 7b L1b Task 20g: relationspersona (skelet); kvitteringen bærer result_receipt_sha256 (writeren har ingen status).
      receipt <- call("relation_persona", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !reimport_hash(receipt$result_receipt_sha256))
        stop_reimport("REIMPORT_WRITER_RELATION_PERSONA_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "import_activate")) {
      # 7b L1b Task 15a (K1): aktivér importen; kvitteringen bærer status (writeren er en stub, til 15b udfylder den).
      receipt <- call("import_activate", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L)
        stop_reimport("REIMPORT_WRITER_IMPORT_ACTIVATE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "import_hide")) {
      # 7b L1b Task 15a (K1): skjul importen igen; kvitteringen bærer status.
      receipt <- call("import_hide", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L)
        stop_reimport("REIMPORT_WRITER_IMPORT_HIDE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "import_reverse")) {
      # 7b L1b Task 15a (K1): fortryd hele importen; kvitteringen bærer status.
      receipt <- call("import_reverse", batch_id, operation$element_id, payload)
      if (!is.list(receipt) || !is.character(receipt$status) || length(receipt$status) != 1L)
        stop_reimport("REIMPORT_WRITER_IMPORT_REVERSE_RECEIPT_INVALID")
    } else if (identical(operation$dependency_class, "person_from_persona")) {
      # 7b L1b Task 7: personen fra en eksisterende persona (S5); writeren returnerer personens id. L1b-payloaden bærer `record_key`.
      person_id_map[[operation$record_key]] <- call("person_from_persona", batch_id, operation$element_id, payload)
    } else if (identical(operation$dependency_class, "person_create")) {
      person_id_map[[operation$source_record_key]] <- call("person_create", batch_id, operation$element_id, payload)
    } else {
      # En ukendt operation må aldrig falde igennem til person_create (operationsregistret, Codex H3).
      stop_reimport("REIMPORT_MANIFEST_OPERATIONS_INVALID")
    }
  }
  # Importstien finaliserer med red_finalize_import_batch (kontrol, after_sha256, markøren). Intet SET CONSTRAINTS
  # før den (Ruling 18(c)): den udskudte vagt trg_creation_import_batch_finaliseret skal affyres ved COMMIT.
  final <- call(if (import_path) "finalize_import_batch" else "finalize", batch_id)
  list(status = final$status, batch_id = batch_id, person_id_map = person_id_map, authorization = resolved_authorization, skriveliste = final$skriveliste)
}

# Ét samlet kald skal give én kvittering pr. element i samme rækkefølge; ellers er noget tabt undervejs.
validate_tillaeg_kvitteringer <- function(svar, operations) {
  ok <- is.data.frame(svar) && identical(as.character(svar$element), vapply(operations, `[[`, "", "element_id")) &&
    all(vapply(as.character(svar$kvittering), function(kvittering) {
      r <- tryCatch(jsonlite::fromJSON(kvittering, simplifyVector = FALSE), error = function(e) NULL)
      is.list(r) && is.character(r$status) && length(r$status) == 1L
    }, logical(1)))
  if (!ok) stop_reimport("REIMPORT_WRITER_TILLAEG_RECEIPT_INVALID")
  invisible(TRUE)
}

execute_reimport <- function(manifest, preview_sha256, mode = c("dry-run", "apply"), gateway,
                             authorization = NULL,
                             authorization_policy = c("auto_dry_run", "external"),
                             transaction_entry = NULL) {
  mode <- match.arg(mode)
  authorization_policy <- match.arg(authorization_policy)
  validate_reimport_manifest(manifest)
  if (!reimport_hash(preview_sha256)) stop_reimport("REIMPORT_PREVIEW_HASH_INVALID")
  if (!is.list(gateway) || !is.function(gateway$call)) stop_reimport("REIMPORT_GATEWAY_INVALID")
  if (!is.null(transaction_entry) && !is.function(transaction_entry))
    stop_reimport("REIMPORT_TRANSACTION_ENTRY_INVALID")
  if (identical(mode, "apply") || identical(authorization_policy, "external"))
    validate_reimport_authorization(authorization)
  call <- gateway$call
  connected <- FALSE
  rolled_back <- FALSE
  rollback_once <- function() {
    if (connected && !rolled_back) {
      rolled_back <<- TRUE
      call("rollback")
    }
  }
  tryCatch({
    call("connect")
    connected <- TRUE
    call("begin")
    svar <- reimport_manifest_kerne(call, manifest, preview_sha256, mode, authorization, authorization_policy, transaction_entry)
    if (identical(mode, "dry-run")) rollback_once() else call("commit")
    import_path <- reimport_has_import(manifest)
    result <- list(mode = mode, status = svar$status, person_id_map = svar$person_id_map,
      authorization = svar$authorization, committed = identical(mode, "apply"))
    if (!import_path) result
    else if (identical(svar$status, "already_applied")) c(result, list(batch_id = svar$batch_id))
    else c(result, list(batch_id = svar$batch_id, skriveliste = svar$skriveliste))
  }, error = function(error) {
    rollback_once()
    stop(conditionMessage(error), call. = FALSE)
  })
}

# Sætter korte parametre ind i teksten som citerede værdier; basen giver dem samme type som en parameter. Alle pladsholdere skiftes i ét gennemløb: en
# værdi, der selv rummer »$1«, bliver aldrig læst som en pladsholder.
reimport_indsat <- function(sql, params, citer) {
  ved <- gregexpr("\\$[0-9]+", sql)
  nr <- as.integer(substring(regmatches(sql, ved)[[1L]], 2L))
  stopifnot(identical(sort(unique(nr)), seq_along(params)))
  regmatches(sql, ved)[[1L]] <- vapply(params, function(v) if (is.na(v)) "NULL" else citer(as.character(v)), "")[nr]
  sql
}

new_reimport_dbi_gateway <- function(connection_factory, sql_observer = NULL, transaction_setup = NULL) {
  if (!is.null(transaction_setup) && !is.function(transaction_setup))
    stop_reimport("REIMPORT_TRANSACTION_SETUP_INVALID")
  con <- NULL
  server_identity <- NULL
  aktoer <- NULL
  # Uden parametre kan hele teksten sendes i ét kald over netværket; med parametre koster hvert kald tre.
  straks <- function(sql) {
    if (is.function(sql_observer)) sql_observer(sql)
    DBI::dbGetQuery(con, sql, immediate = TRUE)
  }
  tekst <- function(vaerdi) as.character(DBI::dbQuoteLiteral(con, vaerdi))
  # Et tillægs kald sendes uden parametre, så hvert kun koster én tur.
  tillaeg <- FALSE
  # RPostgres åbner tavst en ny forbindelse, når den gamle er tabt. Et tillægs COMMIT og ROLLBACK må kun ramme den serverproces, transaktionen begyndte i.
  proces <- NULL
  samme_proces <- function() if (tillaeg && !identical(DBI::dbGetInfo(con)$pid, proces)) stop_reimport("TILLAEG_FORBINDELSE_SKIFTET")
  query <- function(sql, params = list()) {
    if (is.function(sql_observer)) sql_observer(sql)
    if (tillaeg) return(DBI::dbGetQuery(con, reimport_indsat(sql, params, tekst), immediate = TRUE))
    if (length(params)) DBI::dbGetQuery(con, sql, params = params) else DBI::dbGetQuery(con, sql)
  }
  execute <- function(sql, params = list()) {
    if (is.function(sql_observer)) sql_observer(sql)
    if (tillaeg) return(DBI::dbExecute(con, reimport_indsat(sql, params, tekst), immediate = TRUE))
    if (length(params)) DBI::dbExecute(con, sql, params = params) else DBI::dbExecute(con, sql)
  }
  list(call = function(name, ...) {
    args <- list(...)
    switch(name,
      connect = { con <<- connection_factory(); invisible(NULL) },
      begin = {
        DBI::dbBegin(con)
        if (tillaeg) proces <<- DBI::dbGetInfo(con)$pid
        # Transaktionslokal opsætning (fx SET LOCAL ROLE + lokale claims); ses af sql_observer.
        if (!is.null(transaction_setup)) transaction_setup(list(query = query, execute = execute))
        invisible(NULL)
      },
      advisory_lock = {
        source <- args[[1L]]
        query("SELECT pg_advisory_xact_lock(hashtextextended($1,0))", list(
          paste("daa-reimport", source$id, source$profile_id, sep = ":")))
        invisible(NULL)
      },
      preflight = {
        manifest <- args[[1L]]
        actor <- Sys.getenv("DAA_REIMPORT_ACTOR_ID")
        # Importstien slår den ene redaktør op, når env ikke er sat; uden import er env påkrævet som før. Et tillæg har slået hende op, før det låste.
        if (!nzchar(actor) && reimport_has_import(manifest)) actor <- if (is.null(aktoer)) resolve_import_actor(query) else aktoer
        if (!reimport_uuid(actor)) stop_reimport("REIMPORT_ACTOR_REQUIRED")
        query("SELECT set_config('request.jwt.claim.sub',$1,true)", list(actor))
        state <- query("SELECT jsonb_build_object('database_name',current_database(),'system_identifier',(pg_control_system()).system_identifier::text)::text AS database_identity, current_setting('request.jwt.claim.sub',true) AS actor_id, current_setting('transaction_read_only') AS transaction_read_only")
        server_identity <<- state$database_identity[[1L]]
        list(database_identity = state$database_identity[[1L]], actor_id = state$actor_id[[1L]],
          transaction_read_only = state$transaction_read_only[[1L]], source = manifest$source,
          locked_payload_count = as.integer(length(manifest$operations)))
      },
      authorize = {
        manifest <- args[[1L]]
        preview_sha256 <- args[[2L]]
        mode <- args[[3L]]
        supplied <- args[[4L]]
        if (identical(mode, "apply")) return(supplied)
        nonce <- query("SELECT gen_random_uuid() AS id")$id[[1L]]
        params <- list(manifest$manifest_content_sha256, preview_sha256, server_identity, manifest$source$id,
          manifest$source$profile_id, manifest$source$profile_sha256,
          jsonlite::toJSON(reimport_writer_expected_counts(manifest), auto_unbox = TRUE),
          reimport_authorized_payloads_json(manifest), nonce)
        import_args <- reimport_import_authorization_args(manifest)
        id <- if (length(import_args)) {
          query(paste0("SELECT public.red_authorize_import_reimport($1,$2,$3,$4,$5,$6,$7::jsonb,$8::jsonb,$9,",
            "clock_timestamp()+interval '10 minutes',$10::uuid,$11::jsonb,$12::text) AS id"),
            c(params, import_args))$id[[1L]]
        } else {
          query("SELECT public.red_authorize_reimport($1,$2,$3,$4,$5,$6,$7::jsonb,$8::jsonb,$9,clock_timestamp()+interval '10 minutes') AS id",
            params)$id[[1L]]
        }
        list(id = id)
      },
      preflight_authorization = {
        authorization <- args[[1L]]
        jsonlite::fromJSON(query("SELECT public.red_preflight_reimport_authorization($1,$2,$3)::text AS value", list(
          authorization$id, args[[2L]]$manifest_content_sha256, args[[3L]]))$value[[1L]], simplifyVector = FALSE)
      },
      begin_batch = {
        query("SELECT public.red_begin_reimport($1,$2,$3) AS id", list(
          args[[1L]]$id, args[[2L]]$manifest_content_sha256, args[[3L]]))$id[[1L]]
      },
      # Importstien (7b L0): batch under importen manifest$import$id, elementmærket og finalize med kontrol.
      begin_import_overgang = {
        query("SELECT public.red_begin_import_overgang($1,$2,$3,$4) AS id", list(
          args[[2L]]$import$id, args[[1L]]$id, args[[2L]]$manifest_content_sha256, args[[3L]]))$id[[1L]]
      },
      begin_import_batch = {
        query("SELECT public.red_begin_import_batch($1,$2,$3,$4) AS id", list(
          args[[2L]]$import$id, args[[1L]]$id, args[[2L]]$manifest_content_sha256, args[[3L]]))$id[[1L]]
      },
      set_element = {
        query("SELECT set_config('app.creation_import_element',$1,true)", list(args[[1L]]))
        invisible(NULL)
      },
      finalize_import_batch = jsonlite::fromJSON(query("SELECT public.red_finalize_import_batch($1)::text AS value",
        list(args[[1L]]))$value[[1L]], simplifyVector = FALSE),
      batch_result = jsonlite::fromJSON(query("SELECT public.red_reimport_batch_result($1,$2)::text AS value", list(
        args[[1L]]$id, args[[2L]]))$value[[1L]], simplifyVector = FALSE),
      # query, aldrig execute, til en SELECT: RPostgres afbryder et resultat, der ikke er hentet, og gennem en pooler kan afbrydelsen ramme næste kald.
      source_evidence = { query("SELECT public.red_apply_reimport_source_evidence($1,$2,$3::jsonb)", list(
        args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null"))); invisible(NULL) },
      person_create = {
        id <- query("SELECT public.red_apply_reimport_person_create($1,$2,$3::jsonb) AS id", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$id[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        id
      },
      identity_rule = {
        result <- query("SELECT public.red_apply_reimport_identity_rule($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      fact_create = {
        result <- query("SELECT public.red_apply_reimport_fact_create($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      koen_rule = {
        result <- query("SELECT public.red_apply_reimport_koen_rule($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      spouse_name = {
        result <- query("SELECT public.red_apply_reimport_spouse_name($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      spouse_create = {
        result <- query("SELECT public.red_apply_reimport_spouse_create($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      family_create = {
        result <- query("SELECT public.red_apply_reimport_family_create($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      family_marriage = {
        result <- query("SELECT public.red_apply_reimport_family_marriage($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      membership_create = {
        result <- query("SELECT public.red_apply_reimport_membership_create($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      samme_som = {
        result <- query("SELECT public.red_apply_reimport_samme_som($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      tillaeg = {
        result <- query("SELECT public.red_apply_reimport_tillaeg($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      # Et tillægs egne kald (#883, apply_tillaeg.R). Elementerne i ét manifest sendes samlet og i manifestets rækkefølge.
      tillaeg_samlet = {
        liste <- lapply(args[[2L]], function(operation) list(element = operation$element_id, payload = reimport_operation_payload(operation)))
        sql <- paste("SELECT x.nr,x.e->>'element' AS element,public.red_apply_reimport_tillaeg($1,x.e->>'element',x.e->'payload') AS kvittering",
          "FROM jsonb_array_elements($2::jsonb) WITH ORDINALITY x(e,nr) ORDER BY x.nr")
        if (is.function(sql_observer)) sql_observer(sql)
        DBI::dbGetQuery(con, sql, params = list(args[[1L]], jsonlite::toJSON(liste, auto_unbox = TRUE, null = "null")))
      },
      tillaeg_aktoer = {
        tillaeg <<- TRUE
        aktoer <<- Sys.getenv("DAA_REIMPORT_ACTOR_ID")
        if (!nzchar(aktoer)) aktoer <<- resolve_import_actor(straks)
        if (!reimport_uuid(aktoer)) stop_reimport("REIMPORT_ACTOR_REQUIRED")
        invisible(aktoer)
      },
      # Tidsgrænsen er serverens: den slipper også låsene, når programmet dør mellem to kald. Ingen af linjerne tager en lås.
      tillaeg_start = {
        straks(paste0("SET TRANSACTION ISOLATION LEVEL READ COMMITTED; SET LOCAL transaction_timeout=", as.integer(args[[1L]]),
          "; SELECT set_config('request.jwt.claim.sub',", tekst(aktoer), ",true)"))
        invisible(NULL)
      },
      tillaeg_laas = {
        led <- vapply(args, function(v) if (is.null(v)) "NULL" else tekst(v), "")
        straks(paste0("SELECT public.red_tillaeg_laas(", paste0(led, c("::uuid", "", "::jsonb", "::jsonb", "", "::jsonb"), collapse = ","), ")::text AS svar"))$svar[[1L]]
      },
      tillaeg_grundlag = straks(sub(":'maal'", tekst(args[[2L]]), args[[1L]], fixed = TRUE))$svar[[1L]],
      # Tællingen som gæst eller medlem. Et medlem er en, der er logget ind uden at være redaktør. Programmets egen rolle kommer tilbage bagefter.
      # Fælles planer: uden dem planlægger læserne forfra med den enkelte persons id, og tællingen tager halvanden gang så lang tid (målt).
      tillaeg_tael = {
        felter <- c("role", "request.jwt.claim.sub", "request.jwt.claims", "request.method", "plan_cache_mode")
        saet <- function(vaerdier) paste0("set_config('", felter, "',", vapply(vaerdier, tekst, ""), ",true)", collapse = ",")
        foer <- straks(paste0("SELECT ", paste0("coalesce(current_setting('", felter, "',true),'') AS f", seq_along(felter), collapse = ",")))
        straks(paste0("SELECT ", saet(c(args[[3L]], if (identical(args[[3L]], "anon")) "" else "00000000-0000-4000-8000-0000000000aa", "", "", "force_generic_plan"))))
        svar <- straks(sub(":'grundlag'", tekst(args[[2L]]), args[[1L]], fixed = TRUE))$svar[[1L]]
        straks(paste0("SELECT ", saet(unlist(foer[1L, ], use.names = FALSE))))
        svar
      },
      # Skrivningen mærker de gemte koordinater som forældede, og så regner læserne dem forfra i hvert eneste kald. Basen bygger dem om ved COMMIT; her sker det
      # før tællingen, så den ser det samme, som læserne ser bagefter, og ikke regner alle koordinater om for hver målperson. En rolle uden adgang til skemaet
      # private må ikke nævne reglen; så sker det først ved COMMIT, og tællingen er kun langsommere.
      tillaeg_koordinater = {
        straks(paste("DO $$ BEGIN IF has_schema_privilege('private','USAGE') THEN SET CONSTRAINTS private.koordinat_ved_commit IMMEDIATE;",
          "SET CONSTRAINTS private.koordinat_ved_commit DEFERRED; END IF; END $$"))
        invisible(NULL)
      },
      tillaeg_skrevet = { straks(paste0("SELECT public.red_import_skrevet(", tekst(args[[1L]]), "::uuid)::text AS svar")); invisible(NULL) },
      tillaeg_fortryd_sum = straks(paste0("SELECT public.red_fortryd_import_preview(", tekst(args[[1L]]), "::uuid)->>'preview_sha256' AS svar"))$svar[[1L]],
      tillaeg_afslut = straks(paste0("SELECT public.red_tillaeg_afslut(", tekst(args[[1L]]), "::uuid)::text AS svar"))$svar[[1L]],
      # Efter et brud: vent, til den gamle transaktion er færdig (den holder importens første lås), og læs så. Kræver sin egen forbindelse uden BEGIN.
      tillaeg_status = {
        straks(paste0("SELECT set_config('request.jwt.claim.sub',", tekst(aktoer), ",false),set_config('lock_timeout',", tekst(args[[3L]]), ",false)"))
        for (profil in args[[2L]]) straks(paste0("SELECT pg_advisory_xact_lock_shared(hashtextextended(",
          tekst(paste("daa-reimport", profil$source_id, profil$profile_id, sep = ":")), ",0))::text AS svar"))
        straks(paste0("SELECT public.red_tillaeg_status(", tekst(args[[1L]]), "::uuid)::text AS svar"))$svar[[1L]]
      },
      luk = { DBI::dbDisconnect(con); con <<- NULL; invisible(NULL) },
      relation_persona = {
        result <- query("SELECT public.red_apply_reimport_relation_persona($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      import_activate = {
        result <- query("SELECT public.red_apply_reimport_import_activate($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      import_hide = {
        result <- query("SELECT public.red_apply_reimport_import_hide($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      import_reverse = {
        result <- query("SELECT public.red_apply_reimport_import_reverse($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      person_from_persona = {
        id <- query("SELECT public.red_apply_reimport_person_from_persona($1,$2,$3::jsonb) AS id", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$id[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        id
      },
      legacy_migration = {
        result <- query("SELECT public.red_apply_reimport_legacy_migration($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      clause_evidence = {
        result <- query("SELECT public.red_apply_reimport_clause_evidence($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      clause_revision = {
        result <- query("SELECT public.red_apply_reimport_clause_revision($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      source_text_revision = {
        result <- query("SELECT public.red_apply_reimport_source_text_revision($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      interpretation_proposal = {
        result <- query("SELECT public.red_apply_reimport_interpretation_proposal($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], reimport_proposal_json(args[[3L]])))$value[[1L]]
        query("SELECT set_config('app.change_set_id','',true)")
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      structure_create = {
        result <- query("SELECT public.red_apply_reimport_structure_create($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      record_persona_create = {
        result <- query("SELECT public.red_apply_reimport_record_persona_create($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      header_evidence = {
        result <- query("SELECT public.red_apply_reimport_header_evidence($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      record_placement = {
        result <- query("SELECT public.red_apply_reimport_record_placement($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      import_godkendelse = {
        result <- query("SELECT public.red_apply_reimport_import_godkendelse($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      interpretation_accept = {
        result <- query("SELECT public.red_apply_reimport_interpretation_accept($1,$2,$3::jsonb)::text AS value", list(
          args[[1L]], args[[2L]], jsonlite::toJSON(args[[3L]], auto_unbox = TRUE, null = "null")))$value[[1L]]
        jsonlite::fromJSON(result, simplifyVector = FALSE)
      },
      finalize = jsonlite::fromJSON(query("SELECT public.red_finalize_reimport($1)::text AS value", list(args[[1L]]))$value[[1L]], simplifyVector = FALSE),
      rollback = { samme_proces(); DBI::dbRollback(con); DBI::dbDisconnect(con); con <<- NULL; invisible(NULL) },
      commit = { samme_proces(); DBI::dbCommit(con); DBI::dbDisconnect(con); con <<- NULL; invisible(NULL) },
      stop_reimport("REIMPORT_GATEWAY_OPERATION_INVALID")
    )
  })
}

new_default_reimport_dbi_gateway <- function() {
  new_reimport_dbi_gateway(function() DBI::dbConnect(RPostgres::Postgres(),
    dbname = Sys.getenv("PGDATABASE"), host = Sys.getenv("PGHOST"), port = Sys.getenv("PGPORT"),
    user = Sys.getenv("PGUSER"), password = Sys.getenv("PGPASSWORD")))
}
