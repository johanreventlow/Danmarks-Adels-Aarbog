# Kortvisning spor 2: koordinater fra Wikidata — delspec

Dato 2026-12-03 · overordnet design `2026-12-02-kortvisning-design.md` (spor 2, godkendt af PE) · brainstorm
2026-12-02/03 med projektejeren (PE). Projektejerens afgørelser er markeret (PE), designerens valg (D) og kan rettes.
Opfølgning: #602 (redaktør placerer steder på kort).

## Hvorfor

»Slægtens kort« skal være en vej ind i data (formål A), men er næsten tomt: prod har 3 af 886 steder og 0 af 450
godser med egen koordinat. Det overordnede design forbyder at kalde kortet færdigt uden dette spor (anti-mål 1).
Designet 2/12 valgte TNG som kilde; **PE skiftede 2/12 til Wikidata (CC0)**, fordi den dækker steder uden for
slægtens TNG-database og er frit genbrugelig. Resten af designets spor 2 står ved magt: koordinaten er en
arbejdsværdi på stedet (ikke en påstand), PE afgør undtagelser i et interaktivt ark, og skrivningen sker i
ændringssæt, der kan fortrydes, med kilden noteret.

## Måling (prod 2/12, læseadgang; Wikidata 2–3/12)

Hele målingen med scripts og kandidatlister ligger i `~/.private/kort-spor2-wikidata/` (README forklarer kæden).
Kerneområdet (53–58°N × 8–15,5°E: Danmark, Slesvig-Holsten, Mecklenburg, Skåne) er hentet i bulk via SPARQL
(213.896 emner med koordinat); rækker uden match dér er søgt i hele Europa med Wikidatas søge-API (hårdt
begrænset: ~10 kald/min). Match kræver eksakt navnelighed efter normalisering (`norm` i `wd_local.py`).

**Afgrænsning, som målingen ikke havde:** målingen slog alle 886 stednavne op i Wikidata — også 136 steder, der kun
bruges af fakta om levende eller private personer (kun navnene blev sendt, uden personer eller udvælgelsesgrund), og
66 steder, som intet bruger. Importen gør det ikke (se D.0).

| Niveau | Godser (450) | Steder (886) | Stedernes andel af fakta om afdøde |
|---|---|---|---|
| 1 Sikker: Wikidata-typen passer (herregård/slot for gods; kirke, by, gods for steder) | 131 | 254 | 46 % |
| 2 Omtrentlig: kun navnet passer (typisk landsbyen af samme navn) eller fundet uden for kernen | 88 | 118 | 11 % |
| 3 Kræver valg: flere mulige steder, eller kun svage kandidater (gade, bygning, skib, land) | 93 | 189 | 25 % |
| 4 Intet match | 138 | 325 | 18 % |

**Præcision i stikprøver:** niveau 1 godser 20/20 rigtige (også gamle navne: Egneborg → Bernstorffsminde, Drage →
Friedrichsruh); niveau 2 ~3 af 4; søgefund uden for kernen ~7 af 10. **Fejltyper:** navnefælle i kernen for et
udenlandsk sted (Wittenberg → landsby ved Hamborg, 20 fakta; Paris → landsby i Jylland; Hannover, Polen, Ruhleben,
Königsberg, Teplitz; ~57 fakta i alt); konteksten i navnet ignoreret (»Osterhof ved Itzehoe« → Bayern, »Sankt Jacobs
Kirke, Lübeck« → Stockholm). **Årsager til »intet match«:** forkortelser og henvisninger i vores egne data
(»Kbhvn.«, »Jordløse K.«, »smst.«), gamle stavemåder (»Ekernförde«) og steder uden koordinat i Wikidata
(holstenske godser som Tresdorf, Birkenmoor; »Theophili Skov«).

**Godsernes sted i dag:** 143 godser har `estate.sted_id`, og det er i praksis **sognet** (»Brunsholm → Sterup S.,
Flensborg Landkreds«; 116 forskellige steder, op til 4 godser pr. sogn). 307 har intet sted. Kortet placerer et gods på
`sted_id` (`packages/core/src/buildGeo.ts`), og godssiden viser stedets navn som beliggenhed
(`web/src/data/public.ts` `fetchEstateInfo`, `mobile/src/data/besiddelser.ts`). Mange godser findes også som
selvstændige steder, som fakta peger på (»død på Clausholm«).

## Mål

1. Steder og godser på niveau 1 og 2 får koordinat, kilde (Wikidata-QID), sikkerhed (sikker/omtrentlig) og type —
   efter PE's godkendelse af en stikprøve. Det svarer til ~57 % af fakta om afdøde.
2. Et lille ark med de ~40 mest brugte steder på niveau 3 lader PE vælge kandidat; sigtet er ~70 % af fakta.
3. **Hvert gods får sit eget sted** (PE, valg A): et sted for herregården med sognet som overordnet sted. Findes
   stedet allerede, genbruges det. Gods og »død på Clausholm« bliver ét punkt.
4. Koordinater skrives gennem **én fælles kerne i databasen**, som #602's redaktørknap senere bruger (PE, tilgang 2).
5. Kortet viser usikkerhed: omtrentlige placeringer og by/sogn-punkter siges som sådan (invariant 7).

## Ikke-mål

- Redaktørens kortflade (placér, ret, opret, sammenlæg steder) — #602.
- Sammenlægning af dublet-steder (»Kbhvn.« og »København«) og omdøbning — #602 (foreslået: sammenlæg, så kildens
  ordlyd bevares).
- Arealer, bygrænser og historiske udstrækninger — kun punkter (hoveddesignet).
- Visuel ring om by/sogn-punkter, lagvælger, stedside — spor 4.
- Nominatim, TNG og andre kilder. `R/geo-enrich/` (TNG) bruges ikke og røres ikke.
- Steder på niveau 3 uden for arkets top ~40, og niveau 4 — de venter på #602.

## Anti-mål

- **Lande og regioner som punkter** (PE): Italien, Pommern, Schlesien får type, men ingen koordinat; de står fortsat
  som tekst på personsiden.
- En omtrentlig placering, der ser lige så sikker ud som en sikker (invariant 7).
- En navnefælle, der sendes igennem som »sikker« (Wittenberg-fælden).
- En fortrydelse, der efter denne ændring kræver `force`, hvor den ikke gjorde før.
- Godssiden, der viser »Brunsholm« som godsets beliggenhed i stedet for sognet.
- Levende personers steder eller fakta i arket, i repoet eller i committede filer (invariant 8; repoet er offentligt).

## Afgjort i brainstormen

- **Kilde: Wikidata (CC0)** (PE 2/12), ikke TNG.
- **Godset får sit eget sted** under sognet, genbrug af eksisterende sted (PE, valg A af A/B/C; B = koordinat på
  `estate`, C = sognets midte).
- **Automatik: sikker + omtrentlig + lille ark** (PE): niveau 1 og 2 skrives efter godkendt stikprøve (~30);
  omtrentlige mærkes; ~40 mest brugte på niveau 3 i et ark.
- **Tilgang 2: fælles kerne nu, redaktørknap senere** (PE), se Tilgange.
- **København = ét punkt** (byens midte fra Wikidata) med type `by`; ingen arealer (PE accepterede forslaget).
- **Lande og regioner holdes ude af kortet** (PE).
- **Gods uden egen koordinat vises i sognets punkt**, mærket omtrentligt (PE, efter bygger-tjek 3/12).
- **Ingen fulde afgørelsesark** (PE's stående linje): menneskelig kontrol som stikprøve + undtagelser.

## Tilgange

1. **Engangsblok** (som #409): SQL-blok + fortryd-script. Hurtigst, men #602 må bygge sin egen skrivevej, og reglerne
   for kilde/sikkerhed kan glide fra hinanden.
2. **Fælles kerne nu, redaktørknap senere — valgt (PE).** Interne funktioner i skemaet `private` sætter koordinat med
   kilde og sikkerhed og opretter godssteder; importens prod-blok kalder dem; #602 lægger en `red_*`-indpakning ovenpå
   (samme mønster som spor 3's `private.laes_periode`).
3. **`red_*` først**: mest genbrug, men kræver indlogget redaktør til en masseimport på ~800 rækker og de tre
   red_*-lister nu, før nogen knap bruger dem.

## Design

### A. Datamodel på `place` (D)

- **Nye kolonner** (alle NULL-bare, versioneres som resten af `place` — ingen `skip_cols`; de er redaktionelle
  arbejdsværdier):
  - `koord_kilde text` — `'wikidata' | 'redaktoer' | 'tng' | 'ukendt'`;
  - `wikidata_qid text` — CHECK `~ '^Q[1-9][0-9]*$'`;
  - `koord_sikkerhed text` — `'sikker' | 'omtrentlig'`.
- **`place.type`** (findes, NULL overalt) udfyldes fra Wikidatas P31: `gods`, `kirke`, `by`, `sogn`, `herred`, `amt`,
  `land`, `region`, `andet`. Værdierne skal i `vocab` (invariant 9); byggeren finder den rigtige `scheme`.
- **Regler (CHECK):** `lat` og `lon` begge eller ingen; har stedet koordinat, har det `koord_kilde` og
  `koord_sikkerhed`; `type IN ('land','region')` har ingen koordinat.
- **De 3 eksisterende koordinater** (København, Clausholm, Slesvig-kapel) får `koord_kilde = 'ukendt'`,
  `koord_sikkerhed = 'sikker'`, medmindre importen giver dem en Wikidata-koordinat (så overskrives de i ændringssættet).
- **Fortryd og CHECK (memory »ny CHECK: mål change_event-snapshots«):** ældre snapshots af `place` mangler de nye
  kolonner. Byggeren måler snapshots af `place` med `lat` sat og vælger, så ingen ældre fortrydelse kræver `force`
  (fx at CHECK'en tillader manglende kilde på rækker, hvis `lat` kommer fra et ældre snapshot — eller backfill i
  samme blok). Anti-mål ovenfor er kravet.

### B. Godssteder (PE, valg A)

**Hvilke godser (D):** alle `estate`-rækker undtagen `slags = 'ikke_gods'` (skjult for læsere; `godserPaaKortet`
dropper dem allerede) og godser, der er lagt sammen ind i et andet (`sammenlagt_i` sat). **Majorater**
(grevskab/baroni/stamhus) får også et godssted: er deres Wikidata-match en herregård (»Stamhuset Frisenvold« →
Frijsenvold), deler de hovedgårdens sted og punkt (B.2); er matchet et område (grevskab som enhed), får godsstedet
ingen koordinat — samme regel som lande og regioner.

For hvert af disse godser:

1. **Find godsets sted:** et eksisterende sted med samme normaliserede navn **og** samme Wikidata-QID som godsets
   match (eller, uden QID, præcis ét sted med samme navn, som ikke er et sogn/herred). **Navneregel (D):** et sted,
   hvis normaliserede navn er lig et gods' navn, matches til godsets QID frem for landsbyen af samme navn — i DAA
   betyder »død paa Clausholm« herregården. Ellers ville godset og stedet blive to punkter, og mål 3 fejle.
   Stikprøven (E) dækker reglen. Ellers **opret** et sted:
   `navn` = godsets navn uden tilføjelser (»Stamhuset Frisenvold (1731)« → »Frisenvold«; normaliseringen fra
   målingen), `type = 'gods'`, `parent_id` = godsets nuværende `sted_id` (sognet) eller NULL.
2. **Godser med samme QID deler sted** (»Stamhuset Frisenvold« og »Frisenvold« er to `estate`-rækker for samme gods).
3. **Flyt godset:** `estate.sted_id` := godsstedet. Det gamle `sted_id` (sognet) bevares som godsstedets `parent_id`.
   Genbruges et eksisterende sted uden `parent_id`, får det godsets sogn som `parent_id`.
4. **Godser uden match** (niveau 4) får også et godssted — uden koordinat — så #602 kan placere dem.
5. Alt i samme ændringssæt som koordinaterne.

### C. Kernen i databasen (PE, tilgang 2)

- `private.saet_stedkoordinat(p_place_id, p_lat, p_lon, p_kilde, p_qid, p_sikkerhed, p_type)` — validerer
  (koordinat inden for jorden, kilde/sikkerhed i vokabularet, land/region uden koordinat) og opdaterer `place`.
- `private.opret_godssted(p_estate_id, p_navn, p_place_id_eller_null)` — genbruger eller opretter stedet og flytter
  godset (B.1–3). Returnerer stedets id.
- Begge i `private` (ingen klient-EXECUTE, uden for `c1`-listen) og kræver at være kaldt inde i et ændringssæt, efter
  samme mønster som de eksisterende prod-blokke (#409/spor 3). `log_change` journaliserer `place` og `estate`
  allerede.
- `db-verify.sql`: en verify-enhed for reglerne i A (fx at intet land/region har koordinat) og for kernefunktionerne
  på testdata. **»Et gods' sted har `type = 'gods'`« er tilstanden efter importen, ikke en varig regel (D):**
  `red_opret_estate(p_sted_id)`, mobilens `redaktionWrite.ts`, `load_presens.R` og trin 7b's import kan fortsat
  sætte et gods på et sogn. Godssiden (F) og kortet håndterer begge tilfælde, så vagten er datavilkårlig og skrives
  ikke som et ubetinget krav. At få writerne til at oprette godssteder er en sag for #602/7b.
- #602 tilføjer senere `red_*`-indpakninger (med de tre lister, anon-kontrol og fortryd i UI).

### D. Matcheren (D)

Flyttes fra målingens scratch-scripts ind i repoet som Python (kør med `-I`), med tests. Regler ud over målingen:

0. **Input (D, invariant 8):** kun steder, der bruges af mindst ét faktum om en synlig (ikke levende, ikke privat)
   person, af et gods, eller som er overordnet sted for et sådant sted eller gods. Steder, der kun bruges af levende
   eller private personers fakta, slås ikke op og får ingen koordinat i denne omgang (#602 kan placere dem).
1. **Niveauer** som i Måling. Niveau 1 → `sikker`, niveau 2 → `omtrentlig`. Søgefund uden for kernen er højst niveau 2.
2. **Navnefælle-regel:** før et kernematch på et by-/landsbyniveau accepteres, slås navnet op blandt større byer i
   Europa (SPARQL pr. land; målingens samlede forespørgsel timede ud). Findes en by med ≥ 20.000 indbyggere med samme
   navn uden for kernen, går rækken til niveau 3. Wittenberg, Paris, Hannover skal lande dér.
3. **Kontekst-regel:** en tilføjelse i navnet (»ved X«, »i X«, »…, X«) eller stedets `parent_id` med koordinat giver
   et afstandskrav: kandidaten skal ligge inden for en grænse af konteksten (byggeren måler grænsen; ~25 km er
   udgangspunkt). Ellers niveau 3.
4. **Forkortelser** foldes ud *til matching*, ikke i navnet: »Kbhvn.« → København, »K.« → Kirke, »S.« → Sogn,
   »H.« → Herred (lukket liste, målt mod data). »smst.« og lignende henvisninger matches ikke.
5. **Type** fra P31 → `place.type` efter en lukket tabel (byggeren laver den ud fra målingens typenavne). Land/region
   får type uden koordinat.
6. **Input til prod** er en frossen fil (id, QID, lat, lon, kilde, sikkerhed, type, gods-handling) med sha256 i
   runbooken. Filen og arket ligger i `~/.private/` — **ikke i repoet**: stednavne alene kan pege på levende personers
   bopæl (invariant 8). Repoet får scripts, tests, tal og hashes.

### E. Stikprøve og lille ark (PE)

- **Én lokal HTML** (`file://`, ingen CDN, aldrig publiceret) med to dele (memory »afgørelsesark skal være
  interaktivt«, »kort kræver kontekst«):
  1. **Stikprøve** (~30, tilfældige, fordelt på niveau 1 og 2, gods og sted): godkend/afvis pr. kort.
  2. **Ark** (~40 mest brugte på niveau 3 efter antal fakta om afdøde): vælg kandidat / »ingen af dem« / spring over.
- **Kontekst pr. kort:** stedets fulde navn og overordnede sted; hvor det bruges (antal; nogle afdøde personer med
  begivenhed og år); kandidaterne med navn, type, land, koordinat, afstand til konteksten og link til Wikidata og
  OpenStreetMap.
- Tastaturgenveje, fremdrift, gem/eksport af svar-JSON; et Python-flet skriver svarene ind i inputfilen; arket
  hash-bindes ved godkendelse.
- **Afvises mere end ~2 af stikprøvens 30**, stopper importen, og reglerne tages op igen før en ny stikprøve
  (memory »vis tab før kortrunde«).

### F. Web og mobil (D)

- **Godssiden** (`fetchEstateInfo` i web, `besiddelser.ts` i mobil): har godsets sted `type = 'gods'`, vises
  stedets overordnede sted som beliggenhed (»Sterup S., Flensborg Landkreds«); ellers som i dag.
- **Kortets data** (`web/src/data/model.ts`, `mobile/src/data/load.ts`): `place` hentes med `type` og
  `koord_sikkerhed`; `GeoPoint` får dem; klikboksen viser »(by)« / »(sogn)« og »omtrentlig placering«. Ringen om
  by/sogn-punkter venter til spor 4. Samme kald i begge apps (paritetstesten).
- **Gods-punktets navn:** kortet bruger i dag stedets navn; for et godssted vises godsets navn (som i dag ét gods =
  ét navn).
- **Gods uden egen koordinat vises i sognets punkt (PE):** har godsstedet ingen koordinat, men et overordnet sted med
  koordinat, placeres godset dér, mærket »(sogn) · omtrentlig placering«. Gælder også godser, der (via writerne i C)
  stadig peger direkte på et sogn. Kortets hentning af `place` (i dag kun rækker med `lat`) må derfor også få
  godsstedernes overordnede steder med; `buildGeo` falder tilbage ét led op ad `parent_id`. Godser i samme sogn deler
  punkt.
- **CSP:** ingen ny kilde — Wikidata bruges kun offline.
- mobil: følger med her (to filer + den delte `GeoPoint`).

### G. Prod (D)

1. **DDL-blok** (navngiven §, generalprøve på stand-in fra prods commit, opgraderingstest): kolonner, CHECK'er,
   vokabular, `private`-funktionerne, verify-enhed. `get_advisors` efter.
2. **Merge web/mobil** — først nu, fordi webben læser de nye kolonner (memory »merge før prod-DDL lægger siden ned«).
3. **Datablok** efter PE's godkendte stikprøve og ark: kalder kernen for hvert sted og gods fra den frosne fil (hash
   tjekkes i blokken), med **ét ændringssæt pr. sted og pr. gods** (D, som #409 pr. subjekt), så en senere rettelse
   af ét sted i #602 ikke blokerer fortrydelse af resten — og ingen fortrydelse kræver `force`. Fortryd-runbook + prøve på stand-in. Backup af `place` og `estate` i
   `~/.private/` før kørsel.
4. `docs/database-current-state.md` (§), `docs/changelog.md`, `docs/decisions.md`: Wikidata som koordinatkilde (CC0;
   kildeangivelse »Koordinater: Wikidata« er valgfri — vi viser den i kortets kildelinje (D)); godssted-modellen;
   `place.type`-vokabularet; TNG-sporet i designet 2/12 og #131 er afløst.

## Begrænsninger

- **Invarianter:** 1 (intet overskrives uden journal), 4 (ingen projektion redigeres), 7 (usikkerhed vises), 8
  (levende ude af ark, repo og committede filer), 9 (type i `vocab`).
- **Anon-fladen:** ingen nye grants. `place` læses allerede af anon på tabelniveau; de nye kolonner er offentlige
  stedoplysninger.
- **Wikidatas søge-API** giver 429 ved mere end ~10 kald/min. Matcheren skal bruge SPARQL i bulk og en cache, der
  gemmes løbende; fejlede kald er `fejl`, aldrig »ingen match« (målingens lære).
- **Rækkefølge i prod:** DDL → merge → data (se G).
- **Program:** ikke på genimport-roadmappen; ingen editionsnavngivne overflader.

## Leverancer

1. **PR 1 (DB + matcher + ark):** DDL-blok, kerne, verify, tests; matcher med regler og tests; HTML-ark. Kan merges
   først efter DDL i prod.
2. **PR 2 (web + mobil):** F. Merges efter DDL (kan være samme PR som 1, hvis byggeren foretrækker det).
3. **Datakørsel** efter PE's ark: G.3.

## Til byggeren

- Afstandsgrænsen i kontekst-reglen og navnefælle-reglens befolkningsgrænse (mål mod de kendte fejl).
- Forkortelseslisten (lukket, målt) og P31 → `place.type`-tabellen.
- Hvordan `private`-funktionerne binder sig til ændringssættet (følg #409/spor 3-blokkene).
- CHECK'ernes form ift. ældre snapshots (A, sidste punkt).
- Hvordan `red_sammenlaeg_estate` (kopierer `sted_id`) skal opføre sig, når begge godser har hvert sit godssted:
  udgangspunktet er, at det overlevende gods beholder sit, og det andet godssted står tilbage til #602's
  sammenlægning (D). Tjek også `red_opret_estate`'s sted-parameter.
- Arkets nøjagtige størrelse (~40) efter navnefælle- og kontekstreglerne har flyttet rækker til niveau 3.

## Åbne punkter til projektejeren

- Ingen ud over godkendelse af denne spec, stikprøven og arket.
