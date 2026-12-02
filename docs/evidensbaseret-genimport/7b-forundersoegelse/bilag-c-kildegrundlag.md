# Trin 7b: kildegrundlag for von Walstorp (VI, VII) og von Muggele (VIII)

Læse-kun forundersøgelse. Intet er skrevet i repoet, i `work*` eller i databasen (kun SELECT mod prod). Mellemfilerne lå i sessionens midlertidige mappe og er ikke bevaret (se README). Kode er læst fra worktree'en `docs-7b-ny-slaegt` (stier nedenfor er relative til den).

Kort fortalt: s. 370-384 kan komme ind uden at røre de 591 hash-pinnede 2018-20-poster, hvis de får **deres egen rendition-nøgle** og **egne profiler**. Den nuværende segmentering klarer posttællingen (68 nummererede poster), men ikke linje-kontekst, 5 unummererede personer eller billedtekster. Alle 12 krydshenvisninger til Reventlow-personer findes i prod. Ingen Walstorp-/Muggele-personer findes i prod i forvejen.

---

## 1. Rendition- og records-model

### 1.1 Kan én source have flere renditions?
Ja. `private.source_rendition` (`schema.sql:499-512`) har `UNIQUE (source_id, rendition_key)` og intet loft pr. source. Prod har i dag én rendition pr. source (source 1: `daa-2018-20-pdftotext-r1`, 857 forekomster = 591 `source-evidence:*` + 266 `header:*` fra køren `header-2018-20-v1`, sider 93-247. Source 3: `daa-1939-calamari-r6-clean`, 1035 forekomster).

Writeren opretter rendition automatisk (`schema.sql:4156-4159`, `private.ensure_reimport_source_evidence`):
`INSERT … ON CONFLICT (source_id, rendition_key) DO NOTHING`, derefter et drift-tjek. Er nøglen genbrugt med andet `content_sha256`, `rendition_kind` eller `metadata`, kaster den `REIMPORT_WRITER_RENDITION_DRIFT`. En **ny nøgle** giver altså en ny, uafhængig rendition. Den eksisterende rør­es ikke.

Forekomster (`source_record_occurrence`, `schema.sql:528-544`) hører til en rendition og har egne tegn- og sideintervaller (`page_from >= 1`, `char_from/char_to`). Tegnintervaller gælder derfor pr. rendition. Sidetal er absolutte PDF-sider (= trykte sider).

### 1.2 Hvordan nøgles source records?
- `private.source_record`: `UNIQUE (source_id, record_key)` (`schema.sql:514-526`). `record_kind` for 2018-20 er `person_post`.
- Nøglen er `"{linje}-{nr_label}"`, fx `I-1` … `V-99` (`build_source_evidence_manifest.py:100-108`, `build_source_evidence_rendition.py:90`). Forekomstnøglen er `source-evidence:{record_key}` (`…manifest.py:145`).
- Ankre: `source_record_anchor_event` (forslag/accepteret, versioneret; `schema.sql:546-567`). Revisioner mellem records: `source_record_revision_event` (`split_into`/`merged_from`/`replaced_by`; `schema.sql:569-593`).
- Prod: source 1 har kun nøglerne `I-1`…`V-99` (591 stk.). `VI-1`, `VII-1` og `VIII-1` er frie. `person_external_id` for source 1 har kun linje I-V (136/35/126/94/200). Source 3 har linje `VI` (26 rækker), men nøglen er pr. source, så der er ingen kollision. Se dog 5.4.

### 1.3 Hvad pinner antal og hashes?
Profilerne i `.claude/skills/daa-extract/references/reimport-profiles/` (8 filer, alle `daa-2018-20-*`). Alle peger på `rendition_key = daa-2018-20-pdftotext-r1` og, hvor relevant, `raw_text_sha256 = 2dd5cf84…`:

| Profil | Pin |
|---|---|
| `…-source-evidence-v1.json:5-31` | `pdf_sha256 3beadfc1…`, `raw_text_sha256`, `segment_version segment.py@2018-20-v1`, `expected_counts.source_evidence = 591`, `pdftotext_args` (layout, side 93-247, markør `### PAGE {page} ###`) |
| `…-clause-evidence-v1.json:21-23` | samme hash, `clause_evidence = 591` |
| `…-legacy-migration-v1.json:20-21` | samme hash, `legacy_migrations = 587` |
| `…-source-text-revision-v1.json:22-27` | samme hash, `source_text_revision = 10` |
| `…-clause-revision-v1.json`, `…-interpretation-proposal-v1.json` | samme rendition, egne tællere |

Selve profilen er forankret i DB: `private.reimport_writer_profile` er append-only, primærnøgle `(source_id, profile_id)`, `profile_sha256` = kanonisk hash af `writer_config` (`schema.sql:3832-3846`, trigger `:3997-4002`). Seed-INSERTs står i `schema.sql:4006-4054`. Writer-config accepterer kun en lukket nøgleliste (`:3808-3815`). En ny profil kræver derfor en DB-ændring (ny række), ikke kun en JSON-fil.

Andre gates, som en ny rendition på source 1 berører:
- `export_reimport_preview_helpers.R:48-62` tæller `source_rendition`, `source_record`, `source_record_occurrence`, ankre og `extraction_run` pr. **source** før/efter. Før-tallene for source 1 ændres, så preview-/authorization-tællere for senere kørsler på source 1 skal regnes om.
- `preview_record_key_coverage` (`:73-`) sammenligner manifestets nøgler med **alle** `person_external_id.record_key` på source 1. Et manifest med kun `VI-*`…`VIII-*` skal håndtere, at de 591 eksisterende nøgler ikke er i det.
- `segment_parity` / `baseline_lokal_ids` i `build_source_evidence_rendition.py:46-66` kræver, at de producerede id'er er lig med en baseline-mappe (default `work/extracted-2026-06-18`) og med `expected_count`. En ny profil skal have egen baseline eller dispensation fra dette tjek.
- `verify_pdf` (`:30`) pinner hele PDF'ens sha (uændret, samme fil). `verify_rendition` (`:37`) pinner renditionens sha, som er pr. profil.

### 1.4 Tre veje

**A. Ny rendition `daa-2018-20-pdftotext-r2-walstorp` på source 1 (kun s. 370-384).** Egen nøgle, egen `content_sha256` (rå udtræk af 370-384, se 2.1: `6c733744…`), egne profiler `daa-2018-20-walstorp-*-v1`. Records `VI-*`, `VII-*`, `VIII-*` på source 1.
- Rører: ny række i `source_rendition`; ≈ 68-73 nye records/forekomster/ankre; ny `extraction_run`; nye `reimport_writer_profile`-rækker (DDL i schema + migrations + prod-blok); preview-tællere for source 1.
- Rører ikke: r1, de 591 records, 984 klausuler, profilerne med hash `2dd5cf84…`, `person_external_id` I-V.
- Fordel: samme source = samme »DAA 2018-20«-citation; krydshenvisninger mellem Reventlow og Walstorp er inden for én source. Det er den mest naturlige model, fordi bogen er ét værk.
- Ulempe: alle source-brede tællere og baseline-tjek skal tåle to renditions. Tegnintervaller er pr. rendition, så sidetallene skal stå som absolutte PDF-sider.

**B. Udvid r1 til 93-384 (ny hash).** Frarådes. `raw_text_sha256 = 2dd5cf84…` står i 6 profiler og i prod; en udvidet fil har en ny hash, og så skal alle de verificerede profiler pinnes om. Det er netop det, målet siger ikke må ske. `rendition_key` + `content_sha256` + `metadata` er desuden uforanderlige (drift-tjekket).

**C. Egen source for Walstorp/Muggele-delen** (fx `daa:2018-20-walstorp`, evt. også Muggele).
- Rører: ny række i `public.source`, ny rendition, nye profiler, men **ingen** source-brede tællere for source 1.
- Fordel: nul risiko for de verificerede data og tællere.
- Ulempe: `source.import_key` (`daa:2018-20`) og citationer (`DAA 2018-20 side n`) skal opfindes på ny. Reventlow-krydshenvisningerne går på tværs af to sources, og læserfladen/`person_external_id` viser to kilder for samme trykte værk. Skal besluttes i `docs/decisions.md`.

Anbefaling til diskussion: A, og tag C op, hvis source-brede tællere viser sig dyre. Under alle omstændigheder skal Muggele (s. 383-384) have en eksplicit beslutning om linjenavn, se 2.4.

---

## 2. Segmentering (tør kørsel, intet skrevet i repoet)

### 2.1 Udtræk
`.claude/skills/daa-extract/scripts/extract_text.sh <pdf> 370 384` (som 2018-20-renditionen: `pdftotext -layout` side for side, markør `### PAGE n ###`, `pdftotext 26.07.0` = profilens version). Resultat: `raw_370_384.txt` (58.507 byte, 863 linjer, sha256 `6c7337443b4b75056292566901afe6dbb12710be36f499cf0e0bebbe0e5d5046`).

NB: `extract_text.sh:25-30` fjerner kun sidehoveder af formen `von Reventlow – i linje`. Walstorp-hovederne (`von Reventlow – von Walstorp – vi linje`, 9 stk. på s. 371-379, `… – vii linje` s. 382, `von Reventlow – von Muggele – VIII linje` s. 384) bliver stående og må fjernes af segmenteringens støjregel eller af en ny filterregel. Titellinjerne `von WALSTORP` (s. 370) og `von MUGGELE` (s. 383) er ikke støj for nogen regel, men havner ikke i poster, fordi de står før en post/linjeskift.

### 2.2 Kørsel
`segment.py raw_370_384.txt` (default-profil `2018-20`, støjregel `anywhere`) og `--udgave 2018-20-v2` (støjregel `page_header`). Begge: **68 poster**, men **0 poster har linje-kontekst** (advarsel: »68 poster uden linje-kontekst«).

Årsag: linjeheaderen genkendes kun som VERSAL-tekst med »LINJE« (`segment.py:37` `LINJE_NAME`). Her står `Den holstenske linje` / `Den danske linje` i blandet skrift, og linje VIII (Muggele) har slet ingen »Den … linje«-overskrift. Romertallene VI/VII/VIII tolkes derfor som **kuld**-markører (`segment.py:233-247`), og `linje`/`lokal_id` bliver `None`. Det kræver en ny udgaveprofil i `UDGAVE_PROFILER` (`segment.py:931, 989`), som er en kodeændring, ikke kun data.

**Støjregel (vigtigt):** `anywhere` fjerner en prosalinje i VI-5 (77 tegn): linje 53 i udtrækket, `von Reventlow (von Reventlow. I. Den holstenske linje, nr. 5 og nr. 11), var`. Den matcher `NOISE_RE` (`segment.py:34`). `page_header` (v2) bevarer den. Brug v2-reglen. Det er samme fælde som A6b i decisions 2026-10-27/-28.

### 2.3 Optælling (v2-segmentering, `posts_v2.json`)

| | VI holstenske (s. 370-380) | VII danske (s. 381-382) | VIII Muggele (s. 383-384) | I alt |
|---|---|---|---|---|
| Nummererede poster | 43 | 10 | 15 | **68** |
| Slægtled-overskrifter (fordeling) | 1:1, 2:3, 3:4, 4:15, 5:3, 6:3, 7:2, 8:6, 9:6 | 1:2, 2:1, 3:1, 4:2, 5:4 | 1:1, 2:2, 3:4, 4:1, 5:3, 6:3, 7:1 | |
| Poster uden navn | 0 (men VI-22 hedder bogstaveligt »NN«) | 0 | 0 | |
| Usikker (`?`-præfiks) | 11, 38 | – | – | |
| Poster med »Gift …« | 19 (21 forekomster; heraf 12 »med NN«, 1 med 1°/2°) | 6 (0 NN) | 5 (4 NN) | 30 |
| Poster med `(DAA …)`-henvisning til ægtefælles slægt | 8 | 2 | 1 | 11 |
| Poster med krydshenvisning til Reventlow | 7 | 0 | 2 | 9 (19 henvisninger) |
| Poster med eget dobbelt ægteskab (Gift 1°/2°) | VI-30 (Ide von Sested, Abel von Ahlefeldt) | – | – | |
| Poster hvor ægtefællen tidligere/senere var gift (»gift 1°/2° med …«) | VI-9, VI-43 | VII-4, VII-6 | – | |
| Sider pr. post, længste poster | VI-8 (3.288 tegn), VI-30 (3.911), VI-31 (3.276), VI-19, VI-37 | – | – | |

(Sidetal: poster over sidegrænser står som fx `371-372`; 19 forskellige sidestrenge i VI.) Slægtled-fordelingen er optalt fra `slaegtled`-feltet, som segmenteren udleder korrekt, selv om linjen mangler.

Sidehoveder: 11 forekomster i råteksten (se 2.1). 0 er tilbage i `raw_text` efter v2.

**Afvigelser fra Reventlow-formatet (skal ind i en profil eller håndteres manuelt):**
1. **Linje-konteksten** mangler (2.2). Muggele har ingen linjetitel.
2. **VI-43 sluger efterfølgende tekst** (`sider 379-381`, 1.337 tegn): afsnittet »Endvidere forekommer følgende medlemmer af slægten:« med **5 unummererede personer** (Hans von Walstorp, Drude von Walstorp abbedisse, Margaretha von Walstorp, Anna von Walstorp † 1557 g.m. Ernst von Geweszee, Tale von Walstorp g.m. Nicolaus von Denstedt) samt **tre billedtekster** (feltherre Johann von Rantzau og Anna von Walstorp 1509-1581 (VI, 39); støbt sølvmedalje; Gerd von Walstorp ca. 1470-† før 1557 (VI, 32), gravplade i Bad Segeberg). Disse 5 personer er uden løbenummer og bliver ikke poster med `POST_RE`. Der er altså **73 personer** i alt, men 68 poster. Noterne s. 400 nævner Hans og Anna († 1557) med kilde.
3. **Uafsluttet ægteskabsoverskrift:** `af første eller andet ægteskab:` (s. 377) matcher ikke `MARR_RE`, der kræver »med …«. Teksten hænger på slutningen af VI-32.
4. **Postnumre med bindestreg i børnelisten** (»Fjerde slægtled, I, nr. 9-11«): undergrupper I-III under 4. slægtled. De parses som kuld-romertal og er nyttige som `kuld`, men skal skelnes fra linjeromertal (VI/VII/VIII).
5. **Tekstlige uregelmæssigheder:** VII-5 har intet årstal. VII-10 har en bindestregsbrudt årsangivelse over linjeskift (`1646- 1651`). Orddeling ved linjeskift forekommer som i 2018-20. Ingen post er uden navn.
6. VI-1 til VI-4 er »Til denne generation hørte formentlig:«-poster uden forælder. Slægten har ingen sammenhængende stamrække (stamtavlens egen indledning, s. 22).

Segment-digest/`clause_segment.py` er **ikke** kørt: klausulreglerne er profil-bundne til 2018-20 (`clause-rules`), og et tørløb kræver en profil, der ikke findes. Anbefalet som næste skridt, med samme røgtest som i `ny-udgave-erfaringer.md`.

### 2.4 Behov for nye profildata/kode (ikke lavet)
- ny udgaveprofil i `segment.py` med: `noise_rule = page_header`, regex for mixed-case linje-header (`Den holstenske linje`, `Den danske linje`), eksplicit linje VIII for s. 383 (kun romertallet `VIII` står, plus sidehoved `von Muggele – VIII linje`), og afgrænsning af efterskriftsafsnittet i VI-43;
- baseline-ids (`linje.nr`) for 68 poster, `expected_counts.source_evidence = 68` (+ evt. 5 for unummererede);
- beslutning om `record_key` for de 5 unummererede (fx `VI-u1`…) og for billedtekster (ikke poster).

---

## 3. Krydshenvisninger

### 3.1 Henvisninger fra VI-VIII til Reventlow
19 henvisninger i 9 poster, 12 forskellige personer. Mønster `(von Reventlow. I. Den holstenske linje, nr. N)` og `(von Reventlow. II. Linjen Gallentin, nr. 1)`. Parset fra v2-teksten (`xref.py`, `xrefs.json`), og **alle 12 findes i prod** (`person_external_id`, source 1, kun SELECT):

| Henvisning | Fra | Prod `person_id` / navn |
|---|---|---|
| I-3 | VI-1 | 59 Hartwich |
| I-4 | VI-1 | 70 Hinrich |
| I-5 | VI-5 | 82 Iwan |
| I-7 | VI-4 | 104 Hartwich |
| I-10 | VI-8 (3 gange) | 2 Hinrich |
| I-11 | VI-5 | 13 Nicolaus |
| I-26 | VIII-2 | 55 Siegfried |
| I-28 | VI-12 | 57 Hinrich |
| I-36 | VIII-9 | 66 Hartwich |
| I-42 | VI-24 | 74 Hinrich |
| I-43 | VI-30 (2), VI-31 (2) | 75 Nicolaus von Reventlow |
| II-1 (Gallentin) | VI-12, VIII-2 | 137 Gottschalk von Reventlow |

Alle er `levende = false`. Ingen henvisning går til linje III-V.

**Interne inkonsistenser i bogen, som skal være kendt før ankring:**
- Indledningen s. 21 (dansk) skriver »Hartwich … (VI, 3) og Hinrich von Reventlow … (VI, 4)« og »Johann von Walstorp (VI, 4)«, men stamtavlen (VI-1, s. 370) henviser til I-3/I-4, og den tyske tekst (s. 44) har I-3/I-4. Indledningen blander altså VI og I.
- Indledningen s. 21 og 45: Iwan von Reventlow »(I, 9)«; stamtavlen (VI-5) siger I-5. I-9 og I-5 er forskellige personer i prod (I-5 = Iwan, person 82).
- Den tyske tekst s. 45: »Johann von Muggele (VII, 1)« og s. 21 »(VIII, 1)«: tryk-/oversættelsesfejl.
- Indledningen s. 21: Henneke »(VI, 3)« i den tyske tekst s. 45, men »(VI, 30)« på dansk.

### 3.2 Omvendt: henvisninger fra Reventlow-delen (s. 93-247) til VI/VIII
16 forekomster i `work/raw_full.txt` (de eksisterer allerede i prod-posterne). Fundet med `revxref.py`:

| Reventlow-side | Henvisning | Rammer i den nye tekst |
|---|---|---|
| 93, 94 | Johann von Walstorp (VI, nr. 1) | VI-1 ok |
| 94 | Eler von Walstorp (nr ?) | matcher VI-2 Eler |
| 96 | Volrad von Walstorps (VI nr 5) | VI-5 Volrad ok |
| 96 | Detlef von Walstorp | VI-8 ok |
| **97** | **Volrad von Walstorps (VI, nr. 9)** | **VI-9 er Henneke, Volrad er VI-5: mismatch** |
| 100 | Otte von Muggele (VIII, nr. 2) | VIII-2 Otte ok |
| 103 (2 gange) | Eckhard von Muggele (VIII, nr. 9) | VIII-9 Eckhard ok |
| 103 | Gerd von Walstorp (VI, nr. 24) | VI-24 Gerd ok |
| 104 (4) | Henneke og Otte (VI, nr. 30 og 31) | VI-30/31 ok |
| **122** | **Otte von Muggele (VIII, nr. 21)** | **VIII har kun 15 poster: henvisningen findes ikke** |

To brudte henvisninger i den allerede importerede del, som ikke må »rettes« i 2018-20-data, men skal registreres som tryk-uoverensstemmelser (side 97 og side 122).

### 3.3 Ingifte personer og slægter
Fra »Gift med …« og `(DAA …)`: Sested (Ide VI-30, Otte VI-33 til Kohöft, Moritz til Steindorf og Perdöl VI-43), Ahlefeldt (Abel, VI-30), Rantzau (Catharina VI-32 [von Rantzau?], foged Claus til Ehlerstorf VI-38, feltherre Johann til Breitenburg VI-39), Damme (Dorothea van Damme VI-43), Geweszee, Denstedt til Kunersdorf (VI-43, unummererede), Lange (Alhed Lagesdatter VII-2), Svave og Rantzau (Anne Svave eller Drude Caisdatter von Rantzau, VII-3), Axel (Bodil VII-4), Kahlen til Pederstrup (Erik VII-5), Galde (Bodild til Kambo og Holleby VII-6), en professor (VII-9), Ratlow (Otte, VIII-15), »Abel NN« (VIII-9). Ikke-DAA-slægter: Kahlen, Galde, Svave, Axel, Damme, Geweszee, Denstedt. 12 ægteskaber i VI og 4 i VIII er »med NN« og skal ikke oprettes som personer.

DAA-henvisninger til andre bind (11 stk.): `DAA 1893, 151` · `1901, 246` · `1930, II, 31/40/110` · `1940, II, 118/144/152` · `1982-84, 544/607` · `2015-2017, 543`.

Prod (kun navnesøgning i `person`): 0 personer med navn Walstorp/Muggele/Valstorp. Rantzau findes mange gange (op mod 60 rækker, mange dubletter fra TNG/1939, bl.a. Hinrich von Rantzau, Ove, Margaretha, Anna, Ide). Ahlefeldt 33, Sested 2 (Adolf Friedrich, Wulf), Damme 2, Ratlow 1 (Moritz). Der er ingen sikker identitet mod VI-VIII uden evidenskæden (identitetsafstemning); VI-38/39 (Claus og Johann von Rantzau, f. ca. 1507/1492) og Hinrich von Rantzau (statholder, 1526-1598) står ikke tydeligt i prod.

### 3.4 Steder og godser
`estate` har 450 rækker. Fra postoverskrifter (»til …«) og tekst:

| Sted | Hvor | `estate` |
|---|---|---|
| Belau | VI-8 (Detlef) | **findes** (id 68, gård) |
| Glasau | VI-36, 37, 40, 41 | **findes** (id 118; plus årsvarianter 320/335/337/403) |
| Ehlerstorf | VI-38 (ægtefælle) | **findes** (id 63) |
| Neudorf / Neudorff | VI-32 (svigerfar) | findes (262, 106) |
| Quarnbek | VI-38 (ægtefælles far) | findes (127) |
| Pederstrup | VII-5 (ægtefælle) | findes (367) |
| Perdöl | VI-30, 41, 42 | **mangler** |
| Wahlstorf | VI-40; slægtens stamsæde (s. 21) | **mangler** |
| Mönkeberg, Dietrichsdorf | VI-13, 14 | **mangler** |
| Sønderby, Koslev/Kosel, Weseby/Veseby | VI-25, 31 | **mangler** |
| Sønder Urup | VII-2 | **mangler** |
| Nordskov | VII-3 | **mangler** |
| Skottebølle | VII-3, VII-6 | **mangler** |
| Vedtoftegaard (nu Brahesholm), andel | VII-3 | **mangler** |
| Kambo, Holleby | VII-6 (ægtefælle; Henning sad 1610 på Kambo) | **mangler** |
| Røgelhede | VII-10 (Anna, »ejer af«) | **mangler** |
| Schwienkuhl, Siblin | VIII-12, 13 | **mangler** |
| Steindorf, Kohöft, Breitenburg, Kunersdorf (ægtefæller) | VI-43, VI-33, VI-39 | mangler |
| Søgaard (søskendedel 1497) | VI-30 | mangler |

Estate-navne i prod har ofte tilføjelser i parentes (»Glasau (1689)«, »Neudorf (arvet efter faderen …)«): navneafstemning skal tage højde for det. Nye gods-rækker er DB-skrivninger og et redaktionelt/projektbeslutningsspørgsmål (jf. godser-fasen #471), ikke en del af kilde-importen.

---

## 4. Øvrigt indhold om VI-VIII i bogen

| Side | Indhold |
|---|---|
| 1 | Titel: »von REVENTLOW / von WALSTORP (†) / von MUGGELE (†)« |
| 4 | Indholdsfortegnelse: s. 21-22 er ikke med som egne punkter; VI s. 370, VII s. 381, VIII s. 383, noter s. 385 |
| 5 | Forord: »slægterne von Reventlow, von Walstorp, von Muggele og Revenfeld blevet beskrevet i sammenhæng« |
| 7-22 | Indledning af Poul Holstein: Reventlow-linjerne og, **s. 21 »von Walstorp, Den holstenske linje« + »Den danske linje«** (slægtens oprindelse, fælles våben/navnenexus Eler-Iwan-Detlef, 1272-dokumentet, Wahlstorf, VI-30/31 Henneke og Otte til Perdöl, VI-39 Anna g.m. Johann Rantzau, VI-32 Gerd gravplade, VII-1/2/3/6/7/8/10 Sønder Urup … Røgelhede), **s. 22 »von Muggele«** (navn efter Mucheln i Rixtorf, VIII-1, VIII-2, VIII-12/13) og »Eftermæle« (omtaler VI-VIII som stam- og våbenbeslægtede linjer, »otte linjer«) |
| 23-27 | Heraldik og standsophøjelser, titel »von Reventlow – von Walstorp – von Muggele«. **Walstorp/Muggele: s. 23** (ældste segl: Johann VI-4 1336, 11 fjer i hjulform; Otte VIII-2 segl 1361 med damasceret øverste felt; Gerd VI-32 gravplade 1562; 1504-privilegiekisten; strid ca. 1530 mellem Iwan I-61 og Lüder I-57 om hjelmtegn Walstorp/Muggele) |
| 28-46 | **Tysk oversættelse** af indledningen (Miriam Reventlow). **Walstorp: s. 44-45; Muggele: s. 45-46** |
| 47-48 | **Tysk heraldik** (Walstorp/Muggele-afsnittene som s. 23) |
| 53-54 | Afsnitsskilt »von Reventlow / von Walstorp / von Muggele« (s. 53) og **»Segl og våbenafbildninger« s. 54**: Johann von Walstorps segl 6. dec. 1336 (VI, 4) og Otto von Muggeles segl 14. juli 1361 (VIII, 2), sammen med Reventlow-sigiller. Ingen portrætter/billedsektion for VI-VIII; billedafsnit findes kun for I, III, IV, V (s. 119-369) |
| 370-384 | Selve stamtavlen (se 2); figurer: s. 379-380 (Johann von Rantzau/Anna von Walstorp medalje; Gerd von Walstorp gravplade) |
| 385 | Noteindledning: »Der mangler endnu … hundrede middelalderlige dokumenter om … den holstenske linje …, slægterne von Walstorp og von Muggele« (kilderne ikke indarbejdet) |
| 388 | Kilder til våbenet: C. J. Milde, Siegel des Mittelalters (Reventlow Nr. 34-36, von Muggele Nr. 37, von Walstorp Nr. 38-40) |
| 400 | »von Walstorp: Litteratur om Slægten« (DAA 1928, II, 143-148; SAH; Stabell 2007) + **noter til VI** (nr. 1-41 med kilder: SHRU, MUB, UBStL, DRB, SHUS, Rep., Stabell, Krüger) + Hans (-1494-1499-), Anna († 1557) |
| 401 | **noter til VII** (nr. 1, 2, 3, 6, 9 + »Fru Kirstine Walstrwp« 1434, uafklaret slægtstilhør) og **noter til VIII** (nr. 1-14) |
| 402 | Tom side |

De trykte noter står pr. postnummer. Noterne dækker ikke alle poster (fx for VI springes nr. 14 og 23 m.fl. over, og noten »27« står to gange på s. 400; noterne til VIII går kun til nr. 14 og dækker ikke nr. 15). Nummerdækningen er set hurtigt og ikke optalt systematisk.

---

## 5. Åbne spørgsmål og risici (til beslutning før 7b)

1. **Rendition-vej** (A/C) og **linjenavn for VIII** (har ingen »Den … linje«; sidehoved siger »VIII linje«).
2. **Unummererede personer** (5 stk. i VI efter nr. 43) og **VI-22 »NN«**: kan ikke ankres som alle andre poster.
3. **To brudte krydshenvisninger i den importerede del** (s. 97 »VI, nr. 9« og s. 122 »VIII, nr. 21«) og indledningens VI/I-forveksling (3.1): skal lægges som kendte tryk-afvigelser uden at ændre 2018-20-poster.
4. **Fælde i `person_external_id.linje`:** source 3 bruger allerede linje `VI` (26 rækker). Funktioner/visninger, der joiner `person_external_id` på `linje` uden `source_id`, kan få en dublet, når source 1 også får `VI`. Kunne ikke efterprøves her; bør grep'es før DDL (schema.sql:204-448 viser en visning med `linje`/`nr`).
5. **Støjregel:** brug `page_header`, ellers mistes en prosalinje i VI-5.
6. **Gods-rækker** (≈ 15 manglende) og **ingifte slægter** er downstream, ikke kilde.
7. Alle personer er døde (senest 1671); teksten er publiceret. Ingen levende-lækage-problem (invariant 8) i s. 370-384.

## Mellemfiler (ikke bevaret; lå i sessionens midlertidige mappe)
- `raw_370_384.txt` (udtræk), `posts_370_384.json` (default-segment), `posts_v2.json` (v2-segment), `segment_*_stderr.txt`
- `analyse.py`, `stats2.py`, `heads.py`, `xref.py`/`xrefs.json`, `revxref.py`, `spouses.py`, `pagegrep.sh`, `ctx.sh`, `heads_pages.sh` (alle læse-kun scripts)
