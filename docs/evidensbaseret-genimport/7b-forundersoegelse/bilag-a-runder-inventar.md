# 7b — runde-inventar: hvilke runder gav Reventlow sine data?

Forundersøgelse til trin 7b (`docs/decisions.md:5-40`, 2026-12-01: von Walstorp og von Muggele som første nye slægt;
punkt 7(a) »runde-inventar«). Kun læsning: kode i worktree `docs-7b-ny-slaegt` (HEAD `096ce159`), prod via read-only
`mcp__supabase__execute_sql` (kun aggregater), docs og projekt-memory. Intet er skrevet i repo eller DB.

**Bevisniveau** (brugt i hele dokumentet):

- **[K]** verificeret i koden med `sed`/`grep` på den citerede linje (kodestier relative til worktree-roden, `X/` =
  `.claude/skills/daa-extract/`; de gitignorerede `work/…` og `work_2018_saerudgave/…` ligger under hoved-repoets rod
  `/Users/johanreventlow/TypeScript/danmarksadelsaarbog/`, ikke i worktree'et). `§N` = afsnit i
  `docs/database-current-state.md`.
- **[DB]** verificeret med en læse-forespørgsel mod prod 2026-12-01.
- **[PDF]** målt på særudgavens PDF (`pdftotext`, kun sidehoveder/antal).
- **[D]** står kun i docs (`docs/…`); **[M]** står kun i projekt-memory. Ikke efterprøvet i kode/DB.
- **[A]** fra en underagents kodelæsning, ikke selv efterprøvet linje for linje. Stikprøver af agenternes fil:linje er
  efterprøvet og stemte (én linje var forskudt og er rettet: `extract_text.sh:18-19`, ikke 16-17).

---

## 1. Hovedfund (det vigtigste først)

1. **Ingen Reventlow-person er oprettet af evidenskæden.** Alle personer, familier, fakta, ejerforhold, embeder og
   narrativer blev skabt af den frosne legacy-loader `load_daa.R` (2018-20: reset-reload 2026-07-02, 922 personer,
   `docs/changelog.md:4693` [D]; 1939: 835 staged personer, `docs/database-current-state.md:140-150` og
   `docs/changelog.md:3496` [D] — at det var `load_daa.R --staged`, er min slutning ud fra loaderens `--staged`-flag og
   C-sporets senere `person_create`, ikke citeret ordret).
   Kæden (trin 1-6) har bagefter **bundet** det eksisterende til kilden. `status.md:92`: »Promotion — oprettelse …
   isoleret implementeret (kun syntetisk bevist; 0 på rigtige data)« [D]. I prod findes ét enkelt
   oprettelsesspor: `private.reimport_event` har 8 `person_create` (2026-08-18, 1939's C3-sager) [DB];
   `private.person_create_receipt` er tom [DB]. Skrivefunktionen findes (`public.red_apply_reimport_person_create`,
   `schema.sql:4258` [K]), men opretter kun person, persona, identitet, placement og narrativ-record — ingen fakta ud
   over navn, ingen familier (afsnit 3, »Oprettelse i kæden i dag«). **7b's opret-ben skal derfor overtage hele
   `load_daa.R`'s rolle**, ikke blot en »manglende runde«.
2. **Kædens promotionsregler dækker kun 8 prædikater** [DB, `private.interpretation_promotion_rule`]:
   `person.name/byname/title/birth/death` og `relation.marriage/parent/child`. Der findes ingen regel for dåb,
   begravelse, dekoration, embede/erhverv, gods/ejerforhold, dødsårsag, floruit, adling, klosterindgang eller
   tilnavn — alle kategorier, Reventlow har fra loaderen. Fortolkningsprædikaterne findes for mange af dem
   (`private.interpretation_predicate`, 50 rækker [DB]): `person.baptism`, `person.burial`, `person.decoration`,
   `person.office`, `person.occupation`, `person.court_office`, `person.education`, `person.rank`,
   `person.military_service`, `person.estate`, `person.residence`, `heraldry.blazon`, `lineage.introduction`,
   `reference.cross_reference`, `event.*` m.fl. Modellen kan altså *foreslå* dem; de kan bare ikke promoveres.
   Uden prædikat: dødsårsag, floruit, adling, klosterindgang, tilnavn (medmindre de dækkes af `person.byname` e.l.).
3. **Walstorp/Muggele ligger i samme kilde (source 1), men uden for prods rendition.** Særudgavens PDF har sha256
   `3beadfc1…` = `source_rendition.metadata.pdf_sha256` for `daa-2018-20-pdftotext-r1` [DB, PDF]. Kilderegnskabets
   profil pinner siderne (`X/references/reimport-profiles/daa-2018-20-source-evidence-v1.json:21-30`:
   `raw_text_sha256`, `person_creates: 0`, `source_evidence: 591`, `first_page: 93`, `last_page: 247`) [K]; de øvrige
   2018-20-profiler pinner samme `rendition_key`, `raw_text_sha256` og deres egne tal (591, 587, 51, 10) [K]. Prods
   `source_record_occurrence` for kilde 1 spænder s. 93-247 [DB]. Ingen person i prod har Walstorp/Muggele i
   `visning_navn`, `visning_efternavn`, `visning_fuldt_navn` eller en navne-/fødenavn-påstand (0) [DB]; 16 narrativer
   nævner dem [DB] — de ingifte optræder altså kun i prosaen, ikke som stubpersoner med det navn.
4. **Bogen nummererer de nye slægter som linje VI, VII og VIII** i Reventlow-stamtavlen (sidehoveder »von Reventlow –
   von Walstorp – vi linje«, s. 371-382; »von Reventlow – von Muggele – VIII linje«, s. 384) [PDF]. Det passer med
   decisions-postens »linje VI … VII … VIII« (`decisions.md:12-13`). Prods nøgler tåler det: `source_record` er unik på
   `(source_id, record_key)` og `lineage` på `(source_id, kode)` [DB], så kilde 1's `VI-1` kolliderer ikke med kilde
   3's lineage VI (»Den fyenske Linje«). Men decisions pkt. 2 kræver **to selvstændige `slaegt`**, mens
   `lineage_scheme` er unik på `(slaegt_id, source_id, kind)` [DB]: der skal altså to nye `lineage_scheme`-rækker
   for kilde 1, og prod har i dag kun `slaegt` 1 (Reventlow) [DB]. **Placement-ceremonien afviser begge dele i dag:**
   `X/scripts/placement_ceremoni.sql:201-205` (`PLC_PRE_FASE`, kilden må ikke have placements i forvejen) og
   `:285-287` (`PLC_PRE_SCHEME`, præcis ét stamtavleskema pr. kilde) [K]. Ingen writer-funktion opretter `slaegt`,
   `lineage` eller `lineage_scheme`; de er seedet i migrationer (`db-migrations.sql:6759`, `:6777`) [K].
5. **Segmenteringen kan ikke læse de nye linjeoverskrifter som de er.** Reventlows linjeoverskrifter står med versaler
   i tekstlaget (»DEN HOLSTENSKE LINJE«, `work/raw_full.txt:6`), Walstorps med små (»Den holstenske linje«, s. 370)
   [PDF]. `X/scripts/segment.py:37` `LINJE_NAME = re.compile(r'^[A-ZÆØÅ0-9 .]*\bLINJEN?\b[A-ZÆØÅ0-9 .]*$')` (uden
   `re.I`) kræver versaler; ellers tolkes romertallet som kuld-markør (agentlæsning af `_segment_2018_20`) [K for
   regex, A for følgen]. **Følgen er udledt, ikke målt:** der er ikke lavet en tør kørsel af `segment.py` på s. 370-384;
   det er den første måling, spec'en bør bestille. Kræver formentlig en ny segmenteringsprofil eller en regel i profilen.
6. **Mange senere runder er datarettelser af loaderens fejl**, ikke berigelser: titel ud af navnet (§60/§63), køn for
   ingifte (§59), skilsmissedatoer (§59), godsernes fase 1-2b (§61-§67), #409's 1939-datoer (§68), #541/#542
   henvisningsposter (§65/§69), datobindingerne (§28). En importvej, der skriver rigtigt fra start, behøver dem ikke
   som runder — men deres **regler** skal ind i opret-benet (tjeklisten i `ny-udgave-erfaringer.md:92-103` for godser).
7. **Flere runders egentlige værktøj ligger ikke i repoet**, men i `~/.private/…` (runnere for datobindinger,
   visning_floruit, hændelsernes `clean.json`), fx `docs/runbooks/2018-20-dato-bindinger-prod.md:18` »Runneren er
   privat: `~/.private/5ab-overfoersel/38-dato-binding…`« [D]. Ikke undersøgt (forbudt område). En samlet importvej
   må ikke afhænge af dem.

---

## 2. Kontekst målt i prod (kilder, struktur, mængder)

[DB] medmindre andet står.

| Emne | Måling |
|---|---|
| `source` | 1 »DAA 2018-20« (`import_key daa:2018-20`), 2 TNG-dump, 3 »DAA 1939« (med `sidekort`), 4 præsens-intro |
| `slaegt` | 1 række: Reventlow |
| `lineage` | 6 = rod »Reventlow« (`slaegtsnavn`), 1-5 = kilde 1's I-V, 7 = kilde 3's VI (fyenske) |
| `lineage_scheme` | 1 (slægt 1, kilde 1, stamtavle), 2 (slægt 1, kilde 3), 3 (præsensliste) |
| `person` | 1.802 (1.725 ikke-levende, 73 levende, 4 staged); `visning_floruit` sat på 239 |
| `person_external_id` | kilde 1: 591, kilde 3: 571 (kolonner `linje, nr, slaegtled_lokal, slaegtled_gennem, kuld, record_key`) |
| `source_record` | kilde 1: 591 `person_post`, nøgler `I-1`…`V-99`; kilde 3: 592 i 6 slags med `record-<uuid>`-nøgler |
| `narrative` | kilde 1: 592, kilde 3: 573, kilde 4: 1 |
| `haendelse` | 3.932, alle `pass_version 2026-07-18-v1`; 2.459 via kilde 1-narrativer, 1.473 via kilde 3 |
| `media` | 212 (portræt 167, våben 23, gods 11, segl 6, medalje 5) |
| `estate` | 450; `place` 886 (3 med koordinater); `organisation` 323; `historical_event` 27; `coat_of_arms` 2 |
| `change_set` | 5.566; ældste 2026-07-02 — **loaden selv har ingen change_set** |
| `private.reimport_writer_profile` | 12 profiler, alle bundet til `source_id` (7 for kilde 1, 5 for kilde 3) |

Fakta pr. type og kilde (citation på påstanden) [DB]:

| Faktatype (person) | i alt | kilde 1 | kilde 3 | uden kilde |
|---|---|---|---|---|
| navn | 1.806 | 922 | 881 | 112 |
| død / fødsel | 1.143 / 1.101 | 678 / 655 | 465 / 446 | 1 / 0 |
| forældrefamilie | 937 | 566 | 356 | 83 |
| titel | 910 | 438 | 368 | 105 |
| begravelse / dåb | 325 / 293 | 237 / 237 | 88 / 56 | 0 / 1 |
| dekoration | 131 | 131 | 0 | 0 |
| fødenavn | 108 | 0 | 0 | 108 (fritekst-kilde, §60) |
| floruit | 105 | 105 | 0 | 0 |
| dødsårsag / klosterindgang / tilnavn / adling | 21 / 8 / 5 / 4 | alle kilde 1 | 0 | 0 |
| familie: vielse / skilsmisse | 472 / 20 | 258 / 14 | 214 / 6 | 0 / 7 |
| lineage: adelsnavn | 2 | 0 | 0 | 2 (fritekst, §56) |

Relationer [DB]: person→estate `ejer` 782 (450 kilde 1, 332 kilde 3) + medejer/panthaver/forpagter 13;
person→organisation (embeder, fritekst-rolle) kun kilde 1 (506 rækker, 215 forskellige rolletekster);
person→historical_event kun kilde 1 (34); person→person `samme_som` 817, `ikke_samme_som` 212, `henviser_til` 4,
`fejlpost_af` 2; estate→estate `sammenlagt_i` 179 (uden påstand), `hører_under` 12; media-koblinger (`afbildet`) uden
påstand.

---

## 3. Runde-inventar

Hver runde har de syv felter: **(1) data**, **(2) værktøj**, **(3) input**, **(4) generel/specifik med bevis**,
**(5) kæde eller direkte**, **(6) menneskelig gennemgang**, **(7) hvad en ny slægt kræver**.

### Oversigt

| # | Runde | Hvornår | Skrev | Kæde? | Genbrug til 7b |
|---|---|---|---|---|---|
| L0 | Tekstudtræk + segmentering (`extract_text.sh`, `segment.py`) | 2026-06 → | filer | — | profil/generalisér |
| L0b | Narrativ-rettelser (2018-20 slægtled-blød, apparat-trim; 1939 bulk) | 2026-07-19/29 | `narrative.tekst` | change_set | nej; fejlklassen skal undgås i profilen |
| L1 | Modeludtræk + validering (`extract-prompt.md`/subagenter, `validate.py`, `escalate_merge.py`) | 2026-06 | filer | — | validate genbruges; selve udtrækket afløses af kædens runner |
| L2 | `load_daa.R` (2018-20; 1939 `--staged`) | 2026-07-02 (2018-20) | ~alt kanonisk | **direkte** | **erstattes af opret-benet** |
| L3 | `post_load_fixup.R` | 2026-07-02 → | lineage, profil, grundlæggerlinks | direkte | erstattes (parametriseret oprettelse af slægt/lineage) |
| L4 | `backfill_slaegtled.R` | 2026-07-05 | slægtled/kuld | change_set | erstattes af placement |
| L5 | Juli-datafix (TNG-QA-etaper, børn multi-union, spøgelsesunioner, I-103, III-85) | 2026-07-02/06 | familier | change_set (engangs) | nej (engangs) |
| L6 | 1939 v50 / C-spor + D-publicering | 2026-08 | 1939-only | blandet | nej (1939-historik) |
| K1 | #152/#153 kontrakt + 149a kilderegnskab | 2026-09-05/06 | source_record, occurrence, ankre | kæde | genbruges, ny profil |
| K2 | 149b narrativ-binding (legacy-migration) | 2026-09-06 | narrativ↔record | kæde | **ikke relevant** (der er intet legacy at migrere); afløses af oprettet narrativ |
| K3 | Klausuler (#148) + omsegmentering + kildetekst-revision | 2026-09-18 → 11-08 | klausul-observationer | kæde | genbruges, ny profil |
| K4 | Fortolkning/forslag + afgørelse + binding (trin 4) | 2026-10-05 | interpretation, promotion (binding) | kæde | genbruges; **promotion skal kunne oprette** |
| K5 | Identitet (5a) | 2026-10-25 | source_persona, identity | kæde | genbruges (identitet = »ny«) |
| K6 | Relationer (5b) | 2026-10-25/26 | relationsbindinger | kæde | genbruges; ny relationsprofil |
| K7 | Placement/membership (5c-1) + læsere (5c-2, B11) | 2026-10-27/29 | placement, lineage-medlemskab | kæde | genbruges; nye lineage/scheme først |
| K8 | A6b + 6c-3 (tekstrevision 2018-20) | 2026-10-28 / 11-08 | narrativ- og kildetekst-revision | kæde | kun som værktøj ved fejl |
| K9 | 2018-20's datobindinger (§28) | 2026-11-12 | 509 bindinger | kæde | indbygges i K4 |
| K10 | `record_persona` (§32) | 2026-11-18 | persona for helpost uden tekstbinding | kæde | genbruges hvis behov |
| T6 | Trin 6 (1939 gennem kæden) 6a-6e | 2026-10-30 → 11-14 | 1939 | kæde | erfaringer, ikke runder |
| E1 | Hændelser #130 (§40) | 2026-11-22 | `haendelse` | direkte (formidlingslag) | **genbruges som det er** |
| E2 | Billeder spor 2 (§50 + runde 2-4) | 2026-11-24 | media, koblinger, kreditlinje | red_* + change_set | generalisér (sideinterval, kilde, kuratering) |
| E3 | `visning_floruit` (§33) | 2026-11-20 | cache-kolonne + trigger | DDL + backfill | automatisk (trigger) |
| E4 | Visningscachens titel-/datoregel #396 (§34) | 2026-11-20 | cache | DDL | automatisk |
| E5 | Faktatype `fødenavn` #401 (§35) | 2026-11-20 | vocab | DDL | automatisk |
| E6 | Linjernes adelsnavn #499 (§56) | 2026-11-26 | `fact adelsnavn` på lineage | red_upsert_fakta + change_set | generalisér (pr. slægt/linje) |
| E7 | Køn for ingifte + skilsmissedatoer (§59) | 2026-11-27 | køn, skilsmisse-fakta | red_* + change_set | regel ind i opret-benet |
| E8 | Titel ud af navnet (§60, §63) | 2026-11-29/30 | navn/titel/fødenavn | red_upsert_fakta + change_set | regel ind i opret-benet |
| E9 | Godser #471 fase 1, 2, 2b (§61, §62, §64, §67) | 2026-11-29 → 12-01 | estate, ejerforhold | red_* + change_set | regler ind i opret-benet; dedup-vej genbruges |
| E10 | #409 1939's datoer (§68) | 2026-12-01 | 1.055 påstandes grænser (kilde 3) | red_ret_datolaesning + change_set | ikke relevant (validate.py gør det ved import) |
| E11 | `samme_som` (redaktionelt, kortceremonier, match 1939↔2018) | 2026-07 → 12-01 | samme_som/ikke_samme_som | red_* + change_set | kun ved overlap |
| E12 | Henvisnings-/fejlposter #541/#542 (§65, §69) | 2026-11-30/12-01 | relationsroller, samme_som | red_* + change_set | regel ind i opret-benet |
| E13 | Geo-berigelse (`R/geo-enrich`) | udkast | `place.lat/lon` | direkte | delvist (kun Nominatim-trinnet) |
| E14 | TNG-QA, forældrematch, dubletter1939 | 2026-06 → 08 | (kun læsning/lister) | — | nej |
| E15 | Levende-flag | ved hver load + §57 | `person.levende` | direkte (load) / red_* | regel ind i opret-benet |
| E16 | Redaktionelle enkeltrettelser (red_upsert_fakta, red_ret_ocr_*, red_ret_paastand …) | løbende | alt | red_* + change_set | redaktionens værktøj efter import |

### L0 — Tekstudtræk og segmentering

1. **Data:** ingen DB. `work/raw_full.txt` (sidemarkør `### PAGE n ###`) og `posts.json` (`linje, nr, nr_label,
   usikker, kuld, slaegtled, slaegtled_lokal, slaegtled_gennem, aegteskab_kontekst, sider, raw_text`); 591 poster for
   2018-20 (`work/posts_full.json`, første post `I-1` s. 93, sidste `V-200` s. 247) [K/fil].
2. **Værktøj:** `X/scripts/extract_text.sh`, `X/scripts/segment.py` (profil `UDGAVE_PROFILER`), `X/scripts/ordinals.py`.
3. **Input:** PDF + sideinterval (pdftotext-tekstlag for 2018-20; Calamari-OCR for 1939).
4. **Generel/specifik:** blandet.
   - `X/scripts/extract_text.sh:18-19` [K]: `grep -vE '\.indd|DAA 2018-20_saer|…'` og
     `grep -vE 'von Reventlow [-–] i linje|^[[:space:]]*Reventlow\.[[:space:]]*$'` — Reventlow-sidehoveder.
   - `X/scripts/segment.py:40` [K]: `NOISE_RE = … (von\s+R\s*E.*|Ridder\s+.+sønner)` — Reventlow-sidehovedet
     (»von R E V E NTLOW«). Med `re.I` matcher mønsteret også »von Reventlow – von Walstorp – vi linje«. Hvor reglen gælder, afhænger af profilen
     (`segment.py:41`: »Støjreglen er versioneret pr. udgaveprofil«; `'2018-20'` har `noise_rule: 'anywhere'`, `'2018-20-v2'`
     `noise_rule: 'page_header'`, `segment.py:986-992`) [K]. En for bred støjregel var netop A6b-fejlen (12 prosalinjer
     tabt), så reglen skal måles på de nye sider.
   - `X/scripts/segment.py:37` [K]: `LINJE_NAME` kræver versaler — se hovedfund 5.
   - `X/scripts/segment.py:1062` [K]: `profile = UDGAVE_PROFILER[udgave or '2018-20']` (default 2018-20).
   - Post-, slægtleds- og ægteskabsregexerne (`POST_RE`, `SLGT_RE`, `MARR_RE`) er bogens grammatik, ikke Reventlows
     [A]; `segment.py:38` `SLGT_RE` [K].
5. **Kæde/direkte:** ingen DB. Kædens kilderegnskab (K1) genbygger renditionen selv med pinned pdftotext-argumenter
   (profilen, `first_page`/`last_page`).
6. **Menneske:** ingen faste ark; 1939 fik grænse-/boundary-ark (`X/scripts/make_boundary_review_1939.py` m.fl.).
7. **Ny slægt:** sideinterval 370-384 (+ evt. noter/heraldik), støjregel for de nye sidehoveder (»Gerd von Walstorp«
   s. 380 er et billede-/sidehoved [PDF]), linjeoverskrift med små bogstaver, `von WALSTORP` som slægtsoverskrift.
   Bedst som en ny version af 2018-20-profilen (`2018-20-v3` e.l.), da det er samme bog. `ny-udgave-erfaringer.md:122`:
   »Postgrænserne … var det dyreste i 1939's tidligere spor« [D].

### L0b — Narrativ-rettelser efter segmenteringsfejl (juli 2026)

1. **Data:** kun `narrative.tekst` (og `side` for 1939) [A]. Change sets `targeted_update_2018_narratives` (1, 2026-07-26),
   `trim_2018_narrativ_apparat` (1, 2026-07-29) og `bulk_update_1939_narratives` (3, 2026-07-19/26) [DB].
2. **Værktøj:** `R/update-2018-narratives.R`, `R/update-1939-narratives.R` [A]; trim-runden uden fundet script.
3. **Input:** JSON-patch i `work/` (`work/patch_2018_slaegtled_bleed.json`) [A].
4. **Specifik:** `R/update-2018-narratives.R:55` `expected_source_id = as.integer(value_after("--expected-source-id", "1"))`
   [K]; matcher på `(linje, nr)` [A].
5. Ét change_set pr. kørsel; kontraktlås [A]. 6. Dry-run-rapport.
7. **Ny slægt:** ikke en runde, men **en fejlklasse, profilen skal undgå**: slægtledsoverskriften blødte ind i forrige
   posts narrativ, og en linjes sidste post slugte efterstillet apparat (linjetillæg, portrætfortegnelse) —
   `docs/changelog.md:2950-2962` [D]: »fire af fem linjers sidste post var ramt«. Walstorp har tre linjer og et
   »Gerd von Walstorp«-billede s. 380 [PDF]; sidste post pr. linje skal kontrolleres.

### L1 — Modeludtræk og validering (legacy-vejen)

1. **Data:** `clean.json`, `review.json`, `escalation.json` + gate-manifest; ingen DB.
2. **Værktøj:** `X/references/extract-prompt.md` (dispatch af subagenter pr. post, ikke et script [A]),
   `X/references/extraction-schema.json`, `X/scripts/validate.py` (R1-R10, `derive_date_info`, `derive_boern`),
   `X/scripts/escalate_merge.py`.
3. **Input:** `posts.json`; sprogmodel (SKILL.md: Sonnet, Opus-fallback [D]); 2018-20 kun poster uden levende.
4. **Generel/specifik:** `validate.py` og `escalate_merge.py` er generelle (ingen slægts- eller kilde-literaler fundet
   [A]). `X/references/forkortelser.json` er bogens forkortelsesliste [A].
5. **Kæde/direkte:** ingen DB; fodrer L2.
6. **Menneske:** `review.json`-køen og `--force-gate` i loaderen.
7. **Ny slægt:** I kæden afløses dette af `evidence_runner.py`/`evidence_extract.py` (`gpt-5.6-terra`, eskalering
   `gpt-5.6-sol`; `X/references/extraction-profiles.json`, profil `daa-2018-20-v2` version 1.4.0,
   `requires_human_go_for_change: true`) [K]. `validate.py`'s datoparser (`derive_date_info`) er den, #409 senere
   brugte til at rette 1939 (`tools/dato-409/maal.py:41` [A]) — den skal bruges ved oprettelse, så datoerne får
   grænser fra start.

### L2 — `load_daa.R` (oprindelig load; frosset)

1. **Data (kanonisk, uden change_set):** `source` (hvis ny), `person` (`levende=FALSE`, `staged`, `koen`),
   `person_external_id` (`linje`, `nr`, `record_key`), `narrative` (fuld prosa), `fact`+`assertion`+`citation`+
   `conclusion` for alle `facts` (navn, titel, fødsel, død, dåb, begravelse, dekoration, floruit, dødsårsag, adling …),
   `family`/`family_member` (`partner`, `barn`, `konfidens`), `fact forældrefamilie`, `relation` til `estate`
   (`ejer`), `organisation` (embedets tekst som rolle) og `historical_event`, get-or-create af `place`/`estate`/
   `organisation`/`historical_event`, `note` på familien for ingifte, `vocab` [A; nøglelinjer K nedenfor].
2. **Værktøj:** `X/scripts/load_daa.R` + `X/scripts/load_helpers.R`.
3. **Input:** `clean.json` (L1) og udgavenavn.
4. **Generel/specifik:** kilde-parametriseret (ingen fast `source_id`), men med indbyggede fejl og Reventlow-antagelser:
   - `X/scripts/load_daa.R:947` [K]: `rel_value("person", pid, "estate", eid, "ejer", raw = g(gd, "periode_raw"), em = "født/arvet", …)`
     — den hardkodede erhvervelsesmåde, som godsernes fase 1-2b siden rettede (`ny-udgave-erfaringer.md:88`).
   - `X/scripts/load_daa.R:774` [K]: `if (f$faktatype %in% c("erhverv", "uddannelse")) next   # foreløbig IKKE rygrad`.
   - `X/scripts/load_daa.R:1046-1057` [K]: global levende-afledning (`UPDATE person SET levende = FALSE` for **alle**,
     derefter TRUE ved fødsel ≥ år−100 uden dødsfakta).
   - `X/scripts/load_helpers.R:438` [K]: `.titler <- c("lensgrevinde","lensgreve","rigsgrevinde",…` — kun
     grevelige/fyrstelige titler; ældre titler (ridder, væbner, »hr.«) bliver i navnet (rodårsagen til E8).
   - `X/scripts/load_daa.R:119` [K]: `coat_of_arms/media populeres ikke af denne loader`.
   - Gods, sted og organisation: get-or-create på navnet → 179 godsdubletter (`ny-udgave-erfaringer.md:81`) [D].
5. **Kæde/direkte:** direkte, ingen change_set. **Frosset:** `X/scripts/load_daa.R:302`
   `stop("NARRATIVE_RECORD_LOADER_MIGRATION_REQUIRED", …)` ved kontrakt v2 [K]; CLAUDE.md og decisions B5.
6. **Menneske:** gate-manifest, `--dry-run`, `--staged` (1939 blev loadet skjult og publiceret i fase D1/D2).
7. **Ny slægt:** kan ikke bruges (frosset, og roadmap 7b siger »uden `load_daa.R`«, `roadmap.md:41-42`). Alt, den
   skrev, skal opret-benet kunne skrive gennem påstand → konklusion med kildeanker.

### L3 — `post_load_fixup.R`

1. **Data:** `lineage` (I-V med navne og slægtsnavn), redaktør-`profiles`, `vocab`, grundlægger-`samme_som`
   (III-58↔V-1, III-104↔IV-1), samt kald af generations-backfill [A].
2. **Værktøj:** `X/scripts/post_load_fixup.R`.
3. **Input:** DB + `work/raw_full.txt` (genkører `segment.py`).
4. **Specifik** [K]:
   - `:76-77` `lineage <- list(I="Den holstenske linje", II="Linjen Gallentin", III="Den mecklenburgske linje", …`
   - `:79` `INSERT INTO lineage (…, slaegtsnavn) VALUES ($1,$2,$3,$4,'Reventlow')`
   - `:121-122` `link_samme_som("III","58","V","1", "Conrad de Reventlow (grundl. linje V)")` og III-104↔IV-1.
   - Hardkodet redaktørprofil (uuid + e-mail) `:84-85` [A].
5. **Kæde/direkte:** direkte SQL.
6. **Menneske:** ingen.
7. **Ny slægt:** erstattes af en parametriseret oprettelse af `slaegt`, rod-`lineage`, linjer VI/VII/VIII,
   `lineage_scheme` pr. slægt, og evt. `gren_af` (prod har `lineage→lineage gren_af` med konfidens på kilde 1 og 3
   [DB]). Decisions pkt. 2: ingen opdigtet fælles stamfar.

### L4 — `backfill_slaegtled.R`

1. **Data:** `person_external_id.slaegtled_lokal/slaegtled_gennem/kuld` [A].
2. **Værktøj:** `X/scripts/backfill_slaegtled.R`. **3. Input:** `segment.py`-output.
4. **Specifik:** `:50` [K] `WHERE linje ~ '^(I|II|III|IV|V)$' ORDER BY source_id` (auto-detektion af kilden).
5. **Kæde:** ét `begin_change_set('backfill_slaegtled', …)` (change_set 2026-07-05 [DB]); vagten `LegacyBackfillFreeze`
   stopper, når der findes placement-dispositioner (#150) [A].
6. **Menneske:** ingen. **7. Ny slægt:** erstattes af placement (K7): slægtled, linje og nr er bogens koordinater på
   `source_record_placement` (5c-2's læsere læser dem derfra; `packages/core/src/placementCoordinates.ts:61-63` [A]).

### L5 — Juli-datafix (engangs)

Change sets 2026-07-02/06 [DB]: `fix_boern_multi_union`, `samme_som_v121_stub`, `slet_ane_spoegelses_unioner`,
`slet_spoegelses_unioner`, `fix_i103_gren`, `fix_iii85_mor_brockdorff`, `fix_person1_104_spoegelse_union`,
`load_tng_source_dato_paastande`. `X/scripts/fix_boern_multi_union.R:1-6` stopper med »retired« [A]. Rodårsagerne
(børn tilknyttet forkert ægteskab, spøgelsesunioner) er rettet i `load_helpers.R`'s `match_barn_union`
(`docs/changelog.md:4538-4544`) [D]. **Ny slægt:** ingen runde; men opret-benets familiedannelse skal have samme
regler (barn → rigtigt ægteskab ud fra `aegteskab_kontekst`).

### L6 — 1939 v50 / C-spor og D-publicering (samlet)

1939 blev loadet `--staged` (835), derefter rettet af C0/C3-sporet (8 `person_create` + `canonical_delta` i
`private.reimport_event` 2026-08-18 [DB]; profil `daa-1939-v50-production-write-v1` [DB]) og publiceret i fase D1/D2
(`docs/database-current-state.md:116-138`) [D]. Ca. 60 scripts med `_1939_v50` i navnet under `X/scripts/` [K/ls].
**Ny slægt:** ikke en runde at genbruge; det er erfaringsgrundlaget for, hvad en anden udgave kostede.

### K1-K10 — Evidenskæden for 2018-20

Fælles for alle led: writerne er generelle SQL-funktioner (`red_apply_reimport_*`, `red_authorize/begin/finalize_reimport`)
med udgaven som **profil = data** (`private.reimport_writer_profile`, 12 profiler, hver med `source_id` [DB]). Testen
`tests/testthat/test-reimport-writer-source-inventory.R` klassificerer udgave-literaler i writer-sektionen (1939's
`3`, `DAA 1939 side`, `reimport-1939-v50:` …) som `generic_invariant`/`profile`/`manifest`/`legacy_wrapper` og hævder,
at de generiske writere er fri for dem [A]. Writer-events: `private.reimport_event` (source_evidence 1.480,
legacy_migration 587, clause_evidence 1.175, clause_revision 51, interpretation_proposal 981, relation_persona 391,
relation_disposition 131, publication_persona 554, publication_identity 553, source_text_revision 10, record_persona 2,
person_create 8, canonical_delta 8) [DB]. Menneskelige trin i alle led: sha-låst manifest, autorisation, GO-hash, og
pr. led et kontrol-/kortark. Alle 2018-20-profiler har `expected_counts.person_creates = 0` [K, fx
`daa-2018-20-source-evidence-v1.json:24`].

**K1 — Kontrakt (#152/#153) og kilderegnskab (149a), `database-current-state.md` §3 (underafsnit #152/#153 og 149a).**
(1) `source_rendition`, `source_record` (591, `person_post`), `source_record_occurrence` (857), observation, mention,
ankre [DB]. (2) `X/scripts/build_source_evidence_rendition.py`, `build_source_evidence_manifest.py`; writer
`private.ensure_reimport_source_evidence`, `red_apply_reimport_source_evidence` [A]. (3) PDF (sha-låst), pdftotext
s. 93-247, `segment.py`. (4) Profil = data, men record-nøglen er linje+nr: `build_source_evidence_manifest.py:106`
`return f"{linje}-{nr_label}"` [K]; renditionen kræver paritet mod en baseline (`--baseline-dir`, default
`work/extracted-2026-06-18`) [A] — findes ikke for en ny slægt. (5) Kæde (writer-events, ingen påstande). (6) GO-hash.
(7) Ny profil for s. 370-384 (ny `rendition_key` og sha, `expected_counts.source_evidence` = 66), baseline-erstatning.
Nøglerne `VI-1` … `VIII-n` kolliderer ikke [DB-constraint].

**K2 — Narrativ-binding (149b, legacy-migration), §3 (underafsnit 149b).**
(1) `narrative_record_publication` (1.151), publiceringsevents [DB]. (2) `apply_reimport.R`,
`build_legacy_migration_manifest.py`, profil `daa-2018-20-legacy-migration-v1` (`legacy_migrations: 587`,
`bound_published 541 / bound_draft 46 / unresolved_text 4`) [A/K]. (5) Kæde. (7) **Ikke relevant**: binder
eksisterende legacy-narrativer. En ny persons narrativ-record skrives af `person_create` selv
(`red_upsert_person_narrative_record`, `schema.sql:~4286` [A]).

**K3 — Klausuler (#148), omsegmentering (S4) og kildetekst-revision (6a/6c-3), §8, §9, §17, §23.**
(1) Klausul-observationer og dispositioner (984 klausuler for 2018-20) [D]. (2) `clause_segment.py`, `clause_set.py`,
`clause_ledger.py`, `build_clause_evidence_manifest.py`; writer `red_apply_reimport_clause_evidence` [A]. (4) Regler som
data i `X/references/extraction-profiles.json` (`clause-rules-2018-20-v2/v3`); profilen pinner 591 og rå-tekst-sha
[K]. Sidehovedmønsteret `"possible_layout_line_pattern": "^\\s*(?:Reventlow\\s*\\.?|\\d{1,4})[\\s.•*]*$"`
(`extraction-profiles.json:278` og `:1040`) [K] er Reventlow-literal i profilen. (7) Ny clause-profil; tør kørsel og
røgtest som 6a (`ny-udgave-erfaringer.md:23-36`).

**K4 — Fortolkning, forslag, afgørelse og binding (trin 4), §8 + `status.md:90-91`.**
(1) `private.interpretation` (10.679; accepted 2.664, proposed 7.822), `interpretation_promotion` (2.621:
`person-name-v1` 611, `person-birth-v1` 637, `person-death-v1` 611, `person-title-v1` 425, `relation-marriage-v1` 314,
`relation-parent-v1` 10, `relation-child-v1` 13) [DB]. (2) `evidence_runner.py`, `evidence_extract.py`,
`interpretation_decision_sheet.py`, `control_model*.py`, `interpretation_*.sql`; profil
`daa-2018-20-interpretation-proposal-v1` (`no_counterpart_denylist` udgavespecifik) [K]. (3) Klausuler + model
(`gpt-5.6-terra`, eskalering `gpt-5.6-sol`). (4) Eligibility-politik pr. udgave: `evidence_runner.py:755`
`"exclusion-2018-20-v1": frozenset({…` (principal_living, relative_living …) [K]. (5) **Kun binding:**
`private.validate_interpretation_promotion` (`schema.sql:1862`) kaster
`EVIDENCE_PROMOTION_TARGET_NOT_FOUND` (`schema.sql:1892`) [K], når målet ikke findes. Der er ingen opret-gren.
(6) Beslutnings- og kontrolark. (7) Forslag kan laves for de 66 poster, men kan ikke promoveres før opret-benet.

**K5 — Identitet (5a), §10-§11.**
(1) `source_persona` 1.507, `source_persona_identity` 1.465, kandidater 5.426 [DB]. (2) `source_persona.py`,
`identity_*sheet.py`, `X/scripts/identitet_ceremoni.sql` (header: »Kildeparametriseret; nævner hverken udgaver,
kilde-id'er eller person-id'er« [A]). (5) `private.decide_source_persona_identity` har en gren
`p_origin='person_create'`, der forbruger en `person_create_receipt`, som kun `private.insert_person_with_receipt`
(`schema.sql:12289`) udsteder [A; funktion K]. (7) Genbruges; identitet »ny person« går via person_create.

**K6 — Relationer (5b), §11-§12, + 1939's 6d-3 (§27).**
(1) Relationspersonas og bindinger (ægteskaber, børneflokke, numre). (2) `relation_persona_extract*.py`,
`X/scripts/relation_persona_apply.sql` (»ingen udgave i sin logik«), profil `X/profiles/relation-persona-2018-20.json`
(data) [A]. (4) `relation_persona_extract.py:19` `PROFILE = "relation-persona-2018-20-v1"` [A]. Opret-sti for
ingifte ægtefæller: `public.red_apply_reimport_relation_person_create` (`schema.sql:23016`) opretter person,
navne-faktum og en `vielse`-familie [K funktion, A indhold], med aldersgrænse `schema.sql:22962`
`… (y#>>'{}')::int>1906` [K]; kun bevist i en kopi, »aldrig i prod«
(`relationspersonas-5b-2b-ii-bevis.md:6`) [A]. (6) D/N-ark med token. (7) Ny relationsprofil; forældre/børn-familier
kan ikke oprettes i dag.

**K7 — Placement og membership (5c-1) og læsere (5c-2 + B11), §13, §16.**
(1) `lineage_scheme(_entry)`, `source_record_placement` 1.110, `source_persona_placement` 1.106,
`legacy_placement_disposition` 1.692, `person_lineage_membership` 1.106, `person_slaegt_membership` 1.106 [DB].
(2) `X/scripts/placement_ceremoni.sql`, `placement_eksport.sql`, `placement_control_sheet.py`, `build_header_manifest.py`,
`red_promote_placement_memberships` [A]; header-profil `X/references/header-profiles/header-2018-20-v1.json`.
(4) Kildeparametriseret, men to blokkere for en ny slægt i kilde 1 [K]:
`placement_ceremoni.sql:201-205` `PLC_PRE_FASE` — stopper, hvis kilden allerede har placements eller medlemskaber
(kilde 1 har); `placement_ceremoni.sql:285-287`
`SELECT count(*) … FROM public.lineage_scheme WHERE source_id=v_src AND kind='stamtavle'; IF v_n<>1 THEN RAISE EXCEPTION 'PLC_PRE_SCHEME'`
— ét stamtavleskema pr. kilde, mens decisions kræver to nye slægter i kilde 1. `schema.sql:2104`
`kode TEXT, -- 'I'..'V'` [K] (kun kommentar). Ingen writer-funktion opretter `slaegt`/`lineage`/`lineage_scheme`; de er
seedet i migrationer (`db-migrations.sql:6759` udleder `slaegt` af `lineage.slaegtsnavn`, `:6777` skemaer pr.
`(slaegt, source)`) [K]. (5) Kæde, change_sets `placement_membership`, `placement_slaegt_active`,
`placement_lineage_scheme` [DB]. (6) Linjeark, kontrolstikprøve, GO. (7) Generalisér ceremonien til »pr. slægt« og
»tilføj records til en kilde, der allerede har placements«; seed/writer for slægt, lineage og skema.

**K8 — A6b og 6c-3 (2018-20's tekstrevisioner), §15, §23.** Narrativ- og kildetekst-revision for 10 poster; generel
mekanisme (`ny-udgave-erfaringer.md:59-60`) [D]. Til 7b kun som rettelsesværktøj.

**K9 — 2018-20's datobindinger, §28.** 565 nye forslagsversioner (`dato-markoer-v2`), 509 fødsler/dødsfald bundet;
runner privat (`docs/runbooks/2018-20-dato-bindinger-prod.md:18`) [D]. Rodårsag: 2018-20's datoforslag havde
`*`/`†`-markører, som normaliseringen ikke kendte [M]. Til 7b: normaliseringen skal være en del af K4.

**K10 — `record_persona`, §32.** `X/scripts/record_persona_ceremoni.sql` (»Kildeparametriseret og editionsneutral«),
`write_record_persona` (`schema.sql:~20437`) [A]: persona for en helpost uden tekst, bundet til en **eksisterende**
person. Ikke oprettelse.

**Oprettelse i kæden i dag (samlet).** `public.red_apply_reimport_person_create` (`schema.sql:4258`) opretter en
staged person med `person_external_id`, persona, mention, persona-placement, identitet (`origin='person_create'`) og
narrativ-record [A], men **kræver præcis én aktuel record-placement først** (`schema.sql:4268-4269`:
`… source_record_placement_current … IF v_record_placement_count<>1 THEN RAISE EXCEPTION 'REIMPORT_WRITER_PERSON_CREATE_INVALID'`)
[K]. Den skriver ingen fakta ud over navn. Den er brugt 8 gange (1939's C3, 2026-08-18) [DB]. Placement-ceremonien
kræver omvendt en accepteret identitet pr. record [A] — rækkefølgen skal designes, så de ikke er hinandens
forudsætning. Redaktørens `red_opret_person`/`red_opret_fakta`/`red_opret_union`/`red_opret_estate` findes, men er
ikke kildebundne kædeoperationer [A].

**T6 — Trin 6 (1939 gennem kæden).** 6a-6e (§17-§30) er samme led på kilde 3; erfaringerne står i
`ny-udgave-erfaringer.md` (kun 6a og godser er udfyldt; »6b — (udfyldes efter 6b)«, `:69-71`) [K].

### E1 — Hændelser #130 (§40)

1. **Data:** `haendelse` (kategori-vocab embede, uddannelse, rejse, krig, ejendom, kirke, hof, familie, personligt,
   andet; `feed_status`) [A]; 3.932 rækker fra 764 narrativer [DB/D].
2. **Værktøj:** `.claude/skills/daa-haendelser/` (`scripts/export_narratives.R`, `validate_haendelser.py` H1-H9,
   `escalate_haendelser.py`, `parker_udaterede.py`, `load_haendelser.R`).
3. **Input:** publicerede narrativer fra DB (gæstens læserflade), Sonnet pr. narrativ + ét Opus-forsøg [D §40].
4. **Generel:** eksporten filtrerer ikke på kilde eller slægt (`export_narratives.R:29-43`: `p.levende = false`,
   `person_offentlig`, ikke staged) [A; linje 29 K]. Kun filstien `work/haendelser/…` er fast [A].
5. **Direkte** INSERT/UPDATE/DELETE i én transaktion, uden change_set — bevidst formidlingslag, ikke evidens [A/D].
6. **Menneske:** `review.json`, `escalation.json`, `parkeret.json` (34 udaterede parkeret, åben i decisions) [D].
7. **Ny slægt:** genbruges som det er, **efter** publicering (staged/private narrativer udelukkes). Kræver at loaden
   kan køre på et udsnit (kun de nye narrativer) uden at røre Reventlows markeringer — loaderen er markerings-
   bevarende merge [D SKILL]; ikke efterprøvet for et delsæt.

### E2 — Billeder, spor 2 (§50, runde 2-4)

1. **Data:** `media` (156 portrætter + 6 segl, 5 medaljer, 20 våben, 11 godsbilleder), varianter, `afbildet`-relationer
   til person/lineage/estate, `kreditlinje`/`teknik`-fakta på media, portrætlåse [D §50, M].
2. **Værktøj:** `X/scripts/billeder_2018_20.py` → manifest i `work_2018_saerudgave/billeder/` → `R/billeder-2018-20-load.R`.
3. **Input:** PDF (pdfimages + billedtekster), regex på billedtekst; ingen model.
4. **Specifik** [K]: `billeder_2018_20.py:24` `FRA_SIDE, TIL_SIDE = 119, 369`; `:212`
   `noegle = f"daa-2018-20-s{side:04d}-…"`; `R/billeder-2018-20-load.R:441` `WHERE source_id = 1`; `:279`
   `"Gengivet fra Danmarks Adels Aarbog 2018-20, s. %d"`; hardkodet redaktør-uuid (`:269` [A]). Kuraterede segl i
   `billeder_2018_20.py:232-243` [A] — her står allerede »Johann von Walstorps segl … (VI, 4)« (s. 54).
   `work_2018_saerudgave/billeder/plan-runde2.csv` markerer Walstorp- og Muggele-segl samt s. 379's medalje som
   »henvisningen findes ikke« (sidelinjerne VI/VIII findes ikke i DB) [fil].
5. **Kæde:** `red_upload_media`, `red_relation`, `red_upsert_fakta`, `red_saet_portraet` med change_set pr. billede [D].
6. **Menneske:** `gennemgang.txt`/HTML-kort for usikre koblinger, `--svar`, `--proev-binding`, `--jeg-mener-det` [D/M].
7. **Ny slægt:** sideinterval (370-384 + heraldik-/indledningssider), kilde via opslag (ikke `1`), kreditlinje fra
   `source`, ingen fast redaktør-uuid. De parkerede Walstorp/Muggele-billeder (s. 54, 379, våben s. 53) er konkrete
   kandidater. Personkoblingen sker på `person_external_id (linje, nr)` — virker kun, hvis opret-benet skriver den
   tabel (eller koblingen flyttes til placement/source_record).

### E3-E5 — Visningscache: floruit (§33), titel-/datoregel #396 (§34), `fødenavn` #401 (§35)

1. **Data:** `person.visning_floruit` + `regen_person_floruit(pid)` og triggere (`schema.sql:140`, `:7361`, kaldt fra
   `:7509`, `:7521`, `:7580` [A]); visningscachens regler; vocab `fødenavn`.
2. **Værktøj:** DDL-blokke i `db-migrations.sql`; privat prod-runner [D §33].
3. **Input:** konklusioner (floruit-fakta, dato-påstande).
4. **Generel:** trigger-drevet, ingen slægts-literaler [A].
5. DDL + backfill, ingen change_set for cachen (cache er envejs-projektion, invariant 4).
6. **Menneske:** ingen. **7. Ny slægt:** intet at køre — sker automatisk, når opret-benet skriver konklusioner.
   Bemærk: 105 floruit-fakta stammer fra loaden (kilde 1) [DB]; personer døde før 1700 vil ofte kun have floruit, så
   opret-benet skal kunne oprette `floruit`-fakta (ingen promotionsregel i dag). Leverance 2 (årstal i biografier
   som kildebundne floruit-påstande) står åben og blev identificeret som »første rigtige brug af opret-benet« [M].

### E6 — Linjernes adelsnavn #499 (§56)

1. **Data:** vocab `adelsnavn`; 2 `fact adelsnavn` på lineage 4 og 5 [DB].
2. **Værktøj:** `docs/runbooks/2026-11-26-linjernes-adelsnavn.sql`; visningen i `@daa/core`.
3. **Input:** bogens patenttekst (læst af menneske/model, ordret i kildeteksten).
4. **Specifik** [K]: `:45` `('IV', 'de Reventlou', …`, `:48` `('V', 'af Reventlow', …`, `:52`
   `WHERE s.udgave = 'DAA 2018-20'`.
5. `red_upsert_fakta` + change_set, fritekst-kilde (ingen `source_id`) [D].
6. **Menneske:** projektejerens valg af navneform [M]. **7. Ny slægt:** én række pr. linje med bogens form (»von
   Walstorp«, »von Muggele«); kan være en del af slægts-/lineage-oprettelsen i stedet for en runbook. Mekanismen
   (regel på lineage, undtagelse som person-`navneform`) er generel [M].

### E7 — Køn for ingifte og skilsmissedatoer (§59)

1. **Data:** `person.koen` for 614 (via `red_set_koen`); skilsmisse-fakta for 7 familier (`red_upsert_fakta`) [D].
2. **Værktøj:** `docs/runbooks/2026-11-27-koen-ingifte.sql`, `…-skilsmissedatoer.sql`.
3. **Input:** DB (ægteskabsregel; regex i biografien).
4. **Generel:** ingen slægts-literaler eller faste id'er fundet; udgaven slås op på `source.udgave IN ('DAA 2018-20', 'DAA 1939')`
   (`2026-11-27-skilsmissedatoer.sql:89`) [K].
5. red_* + change_set. **6.** prøve (ROLLBACK) → ja → skriv. **7. Ny slægt:** reglerne bør ligge i opret-benet
   (køn afledt af ægteskab/titel; skilsmisse med dato), så runbooks ikke skal genkøres.

### E8 — Titel ud af navnet (§60, §63)

1. **Data:** 104 + 1 personer: ny navne-påstand uden titelord, titel- og fødenavn-fakta [D].
2. **Værktøj:** `docs/runbooks/2026-11-28-titel-ud-af-navn.sql` (titelordsliste + regex) [A].
3. **Input:** `person.visning_navn`.
4. **Generel** (ingen slægts-literaler fundet [K grep]), men titelordslisten er moderne/grevelig [A]; 35 tilfælde lod
   den stå (»til <gods>«, rigsfriherre, titel først/sidst) [D].
5. red_upsert_fakta + change_set (ny påstand, gammel bevaret). **6.** prøve, ja, redaktørliste.
7. **Ny slægt:** rodårsagen er `load_helpers.R:438`'s titelliste. Opret-benet skal adskille titel og navn ved
   oprettelsen (kædens `person.title`-prædikat findes allerede); ældre titler (ridder, væbner, hr.) skal med.

### E9 — Godser #471 fase 1, 2, 2b (§61, §62, §64, §67)

1. **Data:** `estate` (sammenlægning 179, ny `slags`, `hører_under` 12, opret 20), ejerforhold (rolle ejer/medejer/
   panthaver/forpagter, periode, citat) [DB change_set: `red_sammenlaeg_estate` 179, `red_saet_estate` 246,
   `red_ret_ejerforhold` 151 …].
2. **Værktøj:** `tools/godser-471/` (`forslag.py`, `fase2.py`, `fase2b.py`, `fase2_regler.py`, plan/svar-JSON),
   `R/godser-fase1.R`, `R/godser-fase2.R`, `docs/runbooks/2026-12-01-godser-fase2b*.sql`.
3. **Input:** DB (read-only) + biografisætning til arket; ingen model.
4. **Specifik** [K]: `tools/godser-471/forslag.py:733` `kilde_2018 = data.get("kilder", {}).get("DAA 2018-20")`,
   `:748` `return "DAA 2018-20" in udgaver(i)`; `fase2b.py:117` (»præcis én citation fra DAA 2018-20«);
   `R/godser-fase1.R:44` hardkodet redaktør-uuid; `faste-rettelser.json` og plan/svar-filer bærer prod-id'er [A].
5. red_* med ét change_set pr. operation; fortryd via `red_fortryd_change_set` (runbooks `2026-11-29/30-…-fortryd.md`).
6. **Menneske:** interaktivt HTML-ark med bogens ord og biografisætning, hash-bundet (`ny-udgave-erfaringer.md:107-108`).
7. **Ny slægt:** fase 1-2b er oprydning af loaderens fejl. Opret-benet skal i stedet følge tjeklisten
   `ny-udgave-erfaringer.md:94-103` (slå gods op på alle navneformer før oprettelse, perioden ordret, ingen
   erhvervelsesmåde bogen ikke angiver, ejerform som rolle, bogens navneform som citat, ukendte former i redaktørkø).
   De nye slægter (1200-1600-tallet, Holsten) vil især have nye godsnavne og kan ramme eksisterende (fx Reventlow-godser).
   Godsredigeringen i redaktionen (#555) er rette sted for køen [D decisions:46-55].

### E10 — #409 1939's datoer (§68)

1. **Data:** `date_min/date_max/date_qualifier/date_certainty` på 1.055 kilde 3-påstande (683 change sets
   `red_ret_datolaesning` 2026-12-01 [DB]).
2. **Værktøj:** `tools/dato-409/maal.py` + genererede runbooks. 3. **Input:** DB + `derive_date_info` fra `validate.py`.
4. **Specifik** [K]: `tools/dato-409/maal.py:29` `KILDE_1939 = 3`; faste påstands-id'er `:30-31` [A].
5. red_* + change_set. 6. rollback-prøve, plan-sha. 7. **Ny slægt:** ikke en runde — sørg for at opret-benet bruger
   parseren ved oprettelse. Nyttigt mønster for »målt rettelse af mange påstande«.

### E11 — `samme_som` og identitet på tværs af udgaver

724 `red_samme_som`, 210 `red_ikke_samme_som`, 43 `samme_som_kort_ceremoni`, `match_1939_2018`, grundlæggerlinks fra L3
[DB]. Værktøj: redaktionen + `X/scripts/samme_som_kort_ceremoni.sql` (manifest-drevet, ingen literaler ifølge
kommentar [A]). **Ny slægt:** relevant hvor en Walstorp/Muggele også nævnes i en Reventlow-post (16 narrativer [DB];
fx »Johann von Walstorp (von Walstorp. VI. Den holstenske linje, …)« i `work/raw_full.txt:52`). Ingen person i prod har
det navn i navnefelter eller navnepåstande (0) [DB], så der er ikke målt nogen eksisterende stub at afstemme mod; men
ingifte kan stå under et andet navn. 7b må afgøre, om omtalerne skal kobles (henvisning/`samme_som`) til de nye personer.

### E12 — Henvisnings- og fejlposter #541/#542 (§65, §69)

Relationsroller `henviser_til` (4) og `fejlpost_af` (2) og `red_marker_post` (6 change sets 2026-12-01) [DB]; koden
ligger på draft-PR #563, ikke på main [M]. **Ny slægt:** krydshenvisninger (»se nr. 9«, »(se I. Den holstenske
linje nr. 29)«) er almindelige i bogen; opret-benet skal kende dem som henvisning, ikke som ny person.

### E13 — Geo-berigelse (`R/geo-enrich`)

`place.lat/lon` direkte (`run-geo-enrich.R:62` [A]); rygraden er Reventlows TNG-dump; kun `03-geocode.R`
(Nominatim) er slægtsuafhængigt [A]. Prod har 3 af 886 steder med koordinater [DB] — runden er reelt ikke kørt.
**Ny slægt:** valgfri, efter publicering.

### E14 — TNG-QA, forældrematch, dubletter1939

Kun læsning og lister. `R/tng-qa/03-normalize.R:25` `surname_raw <- "Reventlow"` [K]; forældrematch hardkoder kilde
1/3 [A]. **Ny slægt:** ikke relevant (ingen anden udgave eller TNG-træ).

### E15 — Levende-flag

Loaden afleder `levende` globalt (`load_daa.R:1046-1057` [K]); redaktøren kan rette det (§57) [D]. **Ny slægt:** alle
døde senest 1671 (`decisions.md:13-14`), men reglen skal ligge i opret-benet, så den ikke rører andre slægter. NB:
2018-20-modelreglen (kun poster uden levende sendes til model) håndhæves af kildens eligibility-ledger
(`check_eligibility`) [A]; de 66 nye poster skal klassificeres i den.

### E16 — Redaktionelle enkeltrettelser

`red_upsert_fakta` 48, `red_edit_oplysning` 38, `red_ret_ocr_felt` 48, `red_ret_paastand` 97, `red_set_konklusion` 6
m.fl. [DB]. Det er redaktionens almindelige værktøj efter import, ikke en importrunde.

---

## 4. Datakategori på personsiden → hvilken runde leverer den

»Oprettet af« = hvem der skabte rækken. »Bundet/beriget af« = senere runder. [DB]-tal fra afsnit 2.

Sidste kolonne: **P** = fortolkningsprædikat findes (modellen kan foreslå), **R** = promotionsregel findes (kan bindes);
intet sted kan kæden i dag *oprette* faktummet (afsnit 3, »Oprettelse i kæden i dag«).

| Kategori | Oprettet af (Reventlow) | Bundet / beriget / rettet af | Prædikat / regel i kæden |
|---|---|---|---|
| Navn | L2 (`fact navn`) | K4 (binding, `person-name-v1`, 611), E8 (titel ud), #537/#538 navnevisning | P+R (`person.name`) |
| Titel | L2 (`split_title`) | K4 (`person-title-v1`, 425), E8 | P+R (`person.title`) |
| Fødenavn | E8 (fritekst-kilde) | E5 (vocab), §65 | ingen (evt. `person.name_part`) |
| Fødsel / død | L2 | K4 (611/637), K9 (509 bindinger), E10 (kun 1939) | P+R (`person.birth/death`) |
| Dåb / begravelse | L2 | — (ingen binding) | P (`person.baptism/burial`), **ingen R** |
| Ægteskaber (vielse, skilsmisse) | L2 (`family`, `vielse`) | K6 (`relation-marriage-v1`, 314), E7 (skilsmissedatoer), L5 | P+R (`relation.marriage`, `structural_family`); skilsmisse: ingen |
| Børn / forældre | L2 (`family_member`, `forældrefamilie`) | K6 (parent 10, child 13), L5 | P+R (`relation.parent/child`) |
| Køn | L2 (delvist) | E7 (614 ingifte), `red_set_koen` | ingen (arbejdsværdi, invariant 4) |
| Embeder / erhverv | L2 (relation → `organisation`, kun kilde 1; erhverv/uddannelse droppet) | — | P (`person.office/occupation/court_office/rank/education/military_service`), **ingen R** |
| Dekorationer / ordener | L2 (`fact dekoration`, 131, kun kilde 1) | — | P (`person.decoration`), **ingen R** |
| Godser / besiddelser | L2 (`relation ejer`, `født/arvet`) | E9 (fase 1-2b) | P (`person.estate`, `event.acquisition`), **ingen R** |
| Steder | L2 (get-or-create `place`) | E13 (3 koordinater) | `mention.place`, `person.residence`; ingen R |
| Våben / segl | E2 runde 2-3 (media → lineage/estate/person); `coat_of_arms` 2 (uden påstand) | P (`heraldry.blazon/description`, `image.caption`), ingen R |
| Narrativ (biografi) | L2 | K1-K2 (record-binding, publicering), K8 (revision), A6b, 6m | narrativ-record-writer kan oprette og publicere (`person_create`, K10) |
| Hændelser | E1 | — | (formidlingslag; generelt) |
| Billeder | E2 | `red_saet_portraet` | (red_*; generelt efter tilpasning) |
| Floruit | L2 (`fact floruit`, 105) + E3 (cache) | — | ingen P, ingen R |
| Linje / slægtled / nr | L2 (`person_external_id`) + L3 (lineage) + L4 (slægtled) | K7 (placement, membership), K7-læserne (koordinater) | `genealogy.generation_header`; placement i kæden; lineage/skema kun seed |
| Adelsnavn / navneform | E6 | — | ingen (fritekst-runbook) |
| Henvisninger / fejlposter | — | E12 | P (`reference.cross_reference`), ingen R |
| Levende-flag | L2 (afledning) | §57 (redaktør) | ingen |
| `samme_som` | L3 + E11 | E11 | (redaktionelt) |

---

## 5. Tværgående fund til spec'en

1. **Opret-benet er hele 7b.** Alt på personsiden kom fra `load_daa.R`. Kædens kendte oprettelse er `person_create`
   (1939-C3's 8, via `daa-1939-v50-production-write-v1` [DB]), `relation_person_create` (kun bevist i kopi) og
   narrativ-records; ingen af dem opretter fakta (ud over navn) eller forældre/børn-familier fra en accepteret
   fortolkning, og promotion kræver et eksisterende mål (`schema.sql:1892`) [K].
2. **Promotionsregler mangler for de fleste kategorier** (hovedfund 2). Uden dem kan en ny slægt kun få navn, titel,
   fødsel, død og familie. Dåb, begravelse, dekoration, embede, gods, floruit m.fl. kræver nye regler (data) — og
   for gods/embede formentlig ny strukturel regeltype (relation til en fælles opslagspost med dedup).
3. **Udgaveprofilerne er pinnet til s. 93-247 og 591 poster.** En udvidelse af kilde 1 kræver ny rendition eller nyt
   profilsæt med nye `expected_counts`, ny `raw_text_sha256`, og writer-inventarets literal-klassifikation
   (`ny-udgave-erfaringer.md:127-129`: »Repo-vide vagter rammer nye profilseeds«) [D]. Om det skal være
   `daa-2018-20-pdftotext-r2` eller en slægtsbundet rendition i samme kilde, er et spec-valg; decisions pkt. 5 forbyder
   slægtsnavngivne permanente overflader (profilnavne er data, men værd at afklare).
4. **Hardkodet redaktør-uuid** i `R/godser-fase1.R:44` [K], `R/billeder-2018-20-load.R:269` [A] og
   `post_load_fixup.R:84-85` [A]. En samlet vej bør slå aktøren op (som runbooks §59-§65 gør: »den ene
   `profiles.rolle='redaktion'`«).
5. **Globale sideeffekter i legacy-koden** (levende-afledning og visnings-UPDATE uden WHERE, `load_daa.R:1038-1057`
   [A/K]) må ikke kopieres.
6. **Model og GDPR:** kædens runner kalder `codex exec` med `gpt-5.6-terra`/`gpt-5.6-sol`
   (`X/scripts/evidence_runner.py:275`, `:359` [A]); SKILL.md'ens »Sonnet/Opus« gælder den gamle vej [A]. Hændelserne
   (E1) brugte Sonnet/Opus [D]. En samlet vej bør afgøre én modelpolitik. Alle 66 poster er døde (decisions), men
   eligibility-ledgeren skal stadig føres.
7. **Privat værktøj** (hovedfund 7): datobindingernes runner, floruit-runneren og hændelsernes input ligger i
   `~/.private`. Det, der skal være en del af den samlede vej, skal ind i repoet (uden data).

---

## 6. FORSLAG — rækkefølge for én samlet importvej

> **Dette er et forslag** til spec'en (decisions 2026-12-01 pkt. 7(b)), ikke en beslutning. Det ændrer ikke
> roadmappet. Spec'en skal stadig besvare roadmappets adgangskrav (`roadmap.md:49-59`, inkl. reviewbudget).

**Trin 0 — Slægt og struktur (ny, generel):** opret `slaegt` (2), rod-`lineage` med slægtsnavn og adelsnavn-faktum,
linjer VI/VII/VIII for kilde 1, `lineage_scheme` pr. slægt, evt. `gren_af` med konfidens. *Erstatter L3 + E6.*

**Trin 1 — Kilderegnskab (K1, genbrug):** ny rendition/profil for s. 370-384 (+ relevante indlednings-, heraldik- og
notesider); segmenteringsprofil med små-bogstavs-linjeoverskrifter og nye støjregler; records `VI-1` … `VIII-n`;
eligibility-ledger. *Erstatter L0.*

**Trin 2 — Klausuler (K3, genbrug):** 2018-20's klausulregler, tør kørsel + røgtest som i 6a.

**Trin 3 — Fortolkning (K4-runner, genbrug):** modelforslag pr. post med prædikater for alle kategorier i afsnit 4,
datoer med `derive_date_info`, titel adskilt fra navn, ejerform/periode ordret, henvisninger som henvisninger.
*Erstatter L1.*

**Trin 4 — Record-placement (K7, generaliseret):** bogens koordinater (linje, slægtled, nr) på `source_record_placement`
for de nye records i de nye skemaer. Kræver at `PLC_PRE_FASE`/`PLC_PRE_SCHEME` gøres slægtsbevidste. Skal ligge før
trin 6, fordi `red_apply_reimport_person_create` kræver én aktuel record-placement (`schema.sql:4268-4269`).
*Erstatter L4.*

**Trin 5 — Identitet (K5, genbrug):** personas; standardudfald »ny person«; afstemning mod eksisterende ingifte
stubpersoner i Reventlow-poster (E11) på kort.

**Trin 6 — Opret-benet (NYT, kernen):** `person_create` (findes) udvidet med promotion, der **opretter** fakta (påstand
→ konklusion med kildeanker), familier og relationer; nye promotionsregler for dåb, begravelse, dekoration, embede,
floruit, dødsårsag, adling, klosterindgang, tilnavn, gods (med navneopslag + redaktørkø), sted; køn og levende afledt
pr. person (ikke globalt). *Erstatter L2, og gør E7, E8, E9, E10, E12, E15 og K9 overflødige som runder (deres regler
bliver opret-benets).*

**Trin 7 — Relationer (K6, genbrug + opret):** ægteskaber, børn, forældre, ægteskabsnumre med ny profil; familier
oprettes (i dag kan kun `relation_person_create` lave en `vielse`-familie for en ingift).

**Trin 7.5 — Medlemskab (K7):** lineage- og slægtsmedlemskab i de nye linjer (`red_promote_placement_memberships`).

**Trin 8 — Narrativ og publicering (K1/K2-writeren, genbrug):** narrativ-record oprettet og publiceret (som K10).

**Trin 9 — Formidling efter publicering:** hændelser (E1, som det er), billeder (E2, generaliseret), evt. geo (E13).
Floruit- og visningscachen (E3-E5) sker automatisk.

**Generalisér vs. genbrug (forslag):**

| Genbrug som det er | Generalisér (parametre/profil) | Erstat (ny vej) | Ikke relevant for 7b |
|---|---|---|---|
| K1, K3, K5, K6, K8 (værktøj), K10, E1, E3-E5, `validate.py` | L0 (segment-/støjprofil), K1-K3-profiler (nye sider/tal, baseline-erstatning, Reventlow-sidehovedmønster), K4 (prædikater, promotionsregler, eligibility-ledger), K7 (placement pr. slægt), `person_create` (fakta/familier), E2 (billeder), E6 (adelsnavn som data), E13 (geo) | L2, L3, L4 (→ trin 0, 5, 7); reglerne fra E7, E8, E9, E12, E15, K9 ind i trin 5 | L5, L6, K2, E10, E14 |

---

## 7. Ikke undersøgt / åbne

- **Ingen tør kørsel af `segment.py` på s. 370-384** (hovedfund 5's følge er udledt). Første måling for spec'en.
- **Præsenslisteruten (`/daa-presens`, `load_presens.R`)** er ikke undersøgt (input må ikke sendes til model, og de nye
  slægter er uddøde), men en generel importvej for fremtidige slægter skal placere den.
- **Felter markeret som udeladt:** for L5, L6, K2, K8-K10 og E11-E16 er kun de relevante af de syv felter udfyldt;
  de øvrige er bevidst »ikke relevant« (runden er engangs, 1939-only eller redaktionel).
- Kode i `~/.private` (forbudt) — runnere for K9, E3 og E1's input.
- Om `load_haendelser.R` kan køre på et delsæt uden at røre eksisterende markeringer (kun docs-påstand).
- Appens klarhed til flere slægter og kildegrundlaget for indledning/heraldik/noter (andre dele af decisions pkt. 7(a)).
- Om de 16 narrativer, der nævner Walstorp/Muggele, peger på ingifte stubpersoner, der skal kobles (kun antal målt).
- Draft-PR #563 (#541) og #389 (kildevælger) er ikke på main.
