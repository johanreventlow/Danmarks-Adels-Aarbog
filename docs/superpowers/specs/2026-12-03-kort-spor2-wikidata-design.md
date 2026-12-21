# Kortvisning spor 2: koordinater fra Wikidata — delspec

Dato 2026-12-03 (udgave 2, efter dual review) · overordnet design `2026-12-02-kortvisning-design.md` (spor 2, godkendt
af PE) · brainstorm 2026-12-02/03 med projektejeren (PE) · review `docs/reviews/2026-12-03-kort-spor2-spec-review.md`
(Opus H1-H12, Claude C1, Codex NY1-NY5; NO-GO på udgave 1). Projektejerens afgørelser er markeret (PE), designerens
valg (D) og kan rettes. Opfølgning: #602 (redaktør placerer steder på kort).

**Ændret fra udgave 1:** godset får sit sted gennem en **ny kolonne `estate.godssted_id`** i stedet for at flytte
`estate.sted_id` (review H2: ældre ændringssæt ville ellers kun kunne fortrydes med force, og force ville flytte godset
tilbage). Typerne `bygning`, `bydel`, `gade` er tilføjet, og fallback til det overordnede steds punkt gælder alle steder
(PE). Sikker/omtrentlig er omdefineret (C1, H3), ændringssættene er klynger (H1), og fortrydelsen tjekker indgående
henvisninger (NY1). Synligheden følger `person_offentlig`/`family_offentlig` (NY2, NY4).

## Hvorfor

»Slægtens kort« skal være en vej ind i data (formål A), men er næsten tomt: prod har 3 af 886 steder med koordinat, og
ingen godser har deres egen. Det overordnede design forbyder at kalde kortet færdigt uden dette spor (anti-mål 1).
Designet 2/12 valgte TNG som kilde; **PE skiftede 2/12 til Wikidata (CC0)**, fordi den dækker steder uden for slægtens
TNG-database og er frit genbrugelig. Resten af designets spor 2 står ved magt: koordinaten er en arbejdsværdi på stedet
(ikke en påstand), PE afgør undtagelser i et interaktivt ark, og skrivningen sker i ændringssæt, der kan fortrydes, med
kilden noteret.

## Måling (prod 2/12, læseadgang; Wikidata 2–3/12)

Hele målingen med scripts og kandidatlister ligger i `~/.private/kort-spor2-wikidata/` (README forklarer kæden).
Kerneområdet (53–58°N × 8–15,5°E: Danmark, Slesvig-Holsten, Mecklenburg, Skåne) er hentet i bulk via SPARQL (213.896
emner med koordinat); rækker uden match dér er søgt i hele Europa med Wikidatas søge-API (~10 kald/min). Match kræver
eksakt navnelighed efter normalisering (`norm` i `wd_local.py`).

**Målingens afgrænsning var for bred:** den slog alle 886 stednavne op — også 136 steder, der kun bruges af fakta om
levende eller private personer (kun navnene blev sendt, uden personer eller udvælgelsesgrund), og 66 ubrugte. Den talte
kun personfakta (vielser på familier manglede, NY4) og alle 450 `estate`-rækker, også sammenlagte skaller og
»ikke et gods«. Importen bruger afgrænsningen i D.0; byggeren måler tallene igen på den.

| Niveau (målingens regler) | Godser (450 rækker) | Steder (886) | Stedernes andel af fakta om afdøde |
|---|---|---|---|
| 1 Wikidata-typen passer | 131 | 254 | 46 % |
| 2 Kun navnet passer, eller fundet uden for kernen | 88 | 118 | 11 % |
| 3 Flere mulige steder, eller kun svage kandidater | 93 | 189 | 25 % |
| 4 Intet match | 138 | 325 | 18 % |

**Præcision i stikprøver:**
- Godser på niveau 1: 20/20.
- Steder på niveau 1: 39/40 med rigtig koordinat (C1). Mange var dog reelt omtrentlige: en kirke uden eget emne → byen,
  et godsnavn → kommunen. Der var typefejl med rigtigt punkt: »Kiel« (57 fakta) → forbundsdagsvalgkredsen.
- Niveau 2: ~3 af 4.
- Søgefund uden for kernen: ~7 af 10.

**Fejltyper:**
- *Identitet* — navnefælle i kernen for et udenlandsk sted: Wittenberg → landsby ved Hamborg (20 fakta), Paris →
  landsby i Jylland, Hannover, Polen, Ruhleben, Königsberg, Teplitz; ~57 fakta.
- *Kontekst ignoreret:* »Osterhof ved Itzehoe« → Bayern, »Skovridergården ved Støvring« → Dyrehaven.
- *Typetabel:* »palace« blev `gods` (Amalienborg); »building« blev svag (Det Holsteinske Palæ).

**Årsager til »intet match«:**
- forkortelser og henvisninger (»Kbhvn.«, »Jordløse K.«, »smst.«);
- gamle stavemåder (»Ekernförde«);
- steder uden koordinat i Wikidata (holstenske godser som Tresdorf, Birkenmoor; »Theophili Skov«).

**Godsernes sted i dag:** 143 godser har `estate.sted_id`, og det er i praksis **sognet** (»Brunsholm → Sterup S.,
Flensborg Landkreds«); 307 har intet. Kortet placerer et gods på `sted_id` (`packages/core/src/buildGeo.ts`), og
godssiden viser stedets navn som beliggenhed (`web/src/data/public.ts`, `mobile/src/data/besiddelser.ts`). Mange godser
findes også som selvstændige steder, som fakta peger på (»død på Clausholm«).

## Mål

1. Steder og godser, hvor identiteten er sikker, får koordinat, kilde (Wikidata-QID), sikkerhed og type — efter PE's
   godkendelse af en lagdelt stikprøve (E). Udgangspunkt: ~57 % af fakta om afdøde.
2. Et lille ark med de ~40 mest brugte steder, der kræver valg, lader PE vælge kandidat; sigtet er ~70 %.
3. **Hvert gods får sit eget sted** (PE, valg A): et sted for herregården med sognet som overordnet sted, knyttet til
   godset med `estate.godssted_id`. Findes stedet allerede, genbruges det, så gods og »død på Clausholm« bliver ét punkt.
   `estate.sted_id` (sognet) røres ikke.
4. Koordinater skrives gennem **én fælles kerne i databasen**, som #602's redaktørknap senere bruger (PE, tilgang 2).
5. Kortet viser usikkerhed (invariant 7): omtrentlige punkter og punkter lånt fra det overordnede sted mærkes, og
   stedets type (by, sogn, bydel) står ved klik.

## Ikke-mål

- Redaktørens kortflade (placér, ret, opret, sammenlæg steder, opbyg stedhierarki) — #602.
- Sammenlægning af dubletsteder (»Kbhvn.« og »København«) og omdøbning — #602 (foreslået: sammenlæg, så kildens
  ordlyd bevares).
- At oprette overordnede steder ud fra navnetekst (»det Holsteinske Palæ i Stormgade, København«) — #602. Matcheren
  bruger kun teksten som afstandskrav (D.3).
- Arealer, bygrænser og historiske udstrækninger; visuel ring om by/sogn-punkter, lagvælger, stedside — spor 4.
- Nominatim, TNG og andre kilder. `R/geo-enrich/` (TNG) bruges ikke; dens `--apply` spærres af CHECK'en i A (ønsket).
- Ændring af `red_sammenlaeg_estate` (se G, kendt rest).

## Anti-mål

- **Lande og regioner som punkter** (PE): Italien, Pommern, Schlesien får type, men ingen koordinat, og de låner heller
  ikke punkt fra noget andet sted.
- En omtrentlig eller lånt placering, der ser lige så sikker ud som en sikker (invariant 7).
- **En identitetsfejl skrevet automatisk** (Wittenberg-fælden). Upræcist punkt er acceptabelt og mærkes; forkert sted
  er ikke.
- En fortrydelse, der efter denne ændring kræver force, hvor den ikke gjorde før — for importens egne sæt *og* for
  ældre sæt.
- En fortrydelse, der lykkes og efterlader henvisninger til et slettet sted (NY1).
- Ikke-offentlige personers navne, begivenheder eller antal i input, ark, stikprøve, repo eller committede filer
  (invariant 8; repoet er offentligt).

## Afgjort i brainstormen og efter review

- **Kilde: Wikidata (CC0)** (PE 2/12), ikke TNG.
- **Godset får sit eget sted** under sognet, genbrug af eksisterende sted (PE, valg A af A/B/C). **Gennemføres med
  `estate.godssted_id`** (PE 3/12 efter review; `sted_id` forbliver sognet).
- **Automatik: sikker + omtrentlig + lille ark** (PE).
- **Tilgang 2: fælles kerne nu, redaktørknap senere** (PE).
- **København = ét punkt** (byens midte fra Wikidata) med type `by`; ingen arealer (PE).
- **Lande og regioner holdes ude af kortet** (PE).
- **Gods uden egen koordinat vises i sognets punkt**, mærket omtrentligt (PE).
- **Fallback til det overordnede steds punkt gælder alle steder**, og typerne `bygning`, `bydel`, `gade` tilføjes (PE
  3/12).
- **Ingen fulde afgørelsesark** (PE's stående linje): stikprøve + undtagelser.
- **Stikprøve: 30 kort i fire lag med streng stopregel** (PE 3/12, efter review; ~70 kort i alt med arket).

## Tilgange

1. **Engangsblok** (som #409): hurtigst, men #602 må bygge sin egen skrivevej.
2. **Fælles kerne nu, redaktørknap senere — valgt (PE).** Interne funktioner i `private` sætter koordinat og godssted;
   importens prod-blok kalder dem; #602 lægger en `red_*`-indpakning ovenpå.
3. **`red_*` først**: kræver indlogget redaktør til en masseimport og de tre red_*-lister nu.

## Design

### A. Datamodel

**`place` — nye kolonner** (NULL-bare, versioneres som resten af `place`, ingen `skip_cols`):
- `koord_kilde text` — `wikidata | redaktoer | tng | ukendt`.
- `wikidata_qid text` — `^Q[1-9][0-9]*$`.
- `koord_sikkerhed text` — `sikker | omtrentlig`:
  - **`sikker`** = identiteten er sikker, og punktet er selve stedet (kirken, herregården, byens midte for en by);
  - **`omtrentlig`** = identiteten er sikker, men punktet er et nærliggende større sted: kirke → kirkebyen, gods →
    landsbyen eller kommunen, bygning → bydelen.
  - Er **identiteten** usikker (navnefælle, flere kandidater, uverificeret søgefund), skrives intet automatisk; rækken
    går til niveau 3.

**`place.type`** (findes, NULL overalt) — lukket vokabular:
`gods, kirke, bygning, gade, bydel, by, sogn, herred, amt, land, region, andet`.

**`estate` — ny kolonne `godssted_id bigint REFERENCES place(id)`** (NULL-bar, versioneres). Flere godser må pege på
samme sted (»Stamhuset Frisenvold« og »Frisenvold«). `estate.sted_id` beholder sin betydning: godsets administrative
placering (sognet).

**Domæner håndhæves på tabelniveau** (H10), så også #602, fortryd og rå writere er bundet:
- en trigger efter mønstret `trg_estate_slags`/`validate_estate_slags` (`schema.sql:6798`) mod `vocab` for `type`,
  `koord_kilde` og `koord_sikkerhed`, med NULL tilladt; schemes fx `place_type`, `koord_kilde`, `koord_sikkerhed`,
  verify-låst;
- CHECK: `lat` og `lon` begge eller ingen;
- CHECK: har stedet koordinat, har det `koord_kilde` og `koord_sikkerhed`;
- CHECK: `type IN ('land','region')` har ingen koordinat;
- CHECK: `parent_id <> id`; en trigger afviser cykler i `parent_id` (NY3).

**Ældre rækker og snapshots — generel regel (review K4, NY6):**
- De 3 eksisterende koordinater (København, Clausholm, Slesvig-kapel) får i DDL-blokken `koord_kilde = 'ukendt'`,
  `koord_sikkerhed = 'sikker'`, medmindre importen overskriver dem.
- **Koordinat og proveniens er én enhed:** kernen (C) skriver altid `lat`, `lon`, `koord_kilde`, `koord_sikkerhed` og
  `wikidata_qid` i samme UPDATE. Snapshots efter DDL'en bærer derfor altid proveniensen. Fortryd kan så aldrig
  genskabe en gammel koordinat under en ny proveniens.
- **Forudsætning før DDL (stop ved > 0):** alle `change_event`-rækker for `place` (både `foer` og `efter`) måles mod
  *alle* nye regler: domæner, `lat`/`lon`-par, koordinat ⇒ proveniens, land/region uden koordinat, `parent_id`-cykler.
  Desuden tælles events, hvor `lat`/`lon` ændres. Forventet: 0, fordi ingen writer skriver `place` i et ændringssæt
  (grep i `schema.sql`), og de 3 eksisterende koordinater har ingen journal. Er tallet > 0, stopper byggeren, og
  spec'en tages op igen. Det gælder både genindsættelse efter en gammel DELETE (defaults i stedet for proveniens,
  `schema.sql:11357-11358`) og NY6's forløb.
- `tests/sql/test-creation-import.sql:1116` indsætter et sted med `lat`/`lon` uden kilde og rettes i samme PR.
  `db-verify.sql`'s fiksturer, der bruger `type`, skal bruge værdier fra vokabularet.

**Hvorfor en ny kolonne (review H2, præciseret efter K1):**
- `log_change` gemmer hele rækken.
- Fortryd sammenligner kun kolonner, der findes på begge sider, og skriver kun snapshottets kolonner (Review 37 D2,
  `schema.sql:11539-11549`, `:11330-11353`).
- **Ældre UPDATE-sæt på `estate`** (fx #471's 246 omdøbninger) kan derfor fortrydes som før. Hverken de eller force
  rører `godssted_id`.
- Ældre sæt, der **oprettede eller slettede** en estate- eller place-række, opfører sig sådan:
  - *Fortryd af en gammel oprettelse af et gods* sletter hele rækken, også `godssted_id`. Ønsket: godset fandtes ikke.
  - *Fortryd af en gammel sletning af et gods* genindsætter det med `godssted_id = NULL`. Godset vises så i sognets
    punkt (F).
  - *Fortryd, der vil slette et sted, som et gods har som `godssted_id`*, afvises af FK'en, også med force. Ønsket:
    stedet er i brug.

### B. Godssteder (PE, valg A)

**Hvilke godser:**
- alle `estate`-rækker undtagen `slags = 'ikke_gods'`;
- undtagen godser, der er lagt sammen ind i et andet — dvs. er subjekt i en relation med `rolle = 'sammenlagt_i'`.

**Majorater** (grevskab/baroni/stamhus) får også et godssted:
- matcher Wikidata en herregård (»Stamhuset Frisenvold« → Frijsenvold), deler majoratet hovedgårdens sted;
- matcher Wikidata et område (grevskabet som enhed), får godsstedet `type = 'region'` og ingen koordinat. Godset vises
  så **ikke** på kortet — heller ikke i sognets punkt (F; NY5).

For hvert af disse godser:

1. **Find godsets sted:**
   - Et eksisterende sted med samme normaliserede navn **og** samme Wikidata-QID som godsets match, eller, uden QID,
     præcis ét sted med samme navn, som ikke er `sogn`/`herred`/`amt`/`land`/`region`.
   - Peger godsets `sted_id` allerede på et sådant sted (ikke et sogn), er det godsstedet.
   - **Navneregel (D):** et sted, hvis normaliserede navn er lig et gods' navn, matches til godsets QID frem for
     landsbyen af samme navn. I DAA betyder »død paa Clausholm« herregården. Stikprøven (E) dækker reglen.
   - Ellers **opret** et sted:
     - `navn` = godsets navn uden tilføjelser (»Stamhuset Frisenvold (1731)« → »Frisenvold«);
     - `type = 'gods'` — **undtagen områdemajorater, der får `type = 'region'`** (K3);
     - `parent_id` = godsets `sted_id`, hvis det er et sogn/herred, ellers NULL.
2. **Godser med samme QID deler sted.**
3. **Sæt `estate.godssted_id`.**
4. **Genbrugt sted:**
   - `type` sættes til `gods`; godshandlingen vinder over P31 — **undtagen områdemajorater, der beholder eller får
     `region`** (K3).
   - `parent_id` udfyldes kun, hvis den er NULL og godsets `sted_id` er et sogn/herred.
   - Har stedet en anden forælder end godsets sogn, røres den ikke. Sognet står stadig på godset.
5. **Godser uden match** (niveau 4) får også et godssted uden koordinat, så #602 kan placere dem. Det er ufarligt: kortet
   bruger så sognets punkt (F).

### C. Kernen i databasen (PE, tilgang 2)

**`private.saet_stedkoordinat(p_place_id, p_lat, p_lon, p_kilde, p_qid, p_sikkerhed, p_type)`** — opdaterer `place`.
Domænerne håndhæves af tabellen (A).

**`private.opret_godssted(p_estate_ids bigint[], p_navn, p_place_id_eller_null, p_type)`** — genbruger eller opretter
stedet og sætter `godssted_id` på alle godserne (B). Returnerer stedets id.

Fælles for begge:
- `private`-skema: ingen klient-EXECUTE, uden for `c1`-listen.
- **`RAISE`, hvis `app.change_set_id` er tom.** `log_change` logger ellers lydløst intet (`schema.sql:11252`; H8).
- Tager fortryd/slet-låsen delt (R37B-6-mønstret).

**`db-verify.sql`** (datavilkårlig — vagterne gælder enhver tilstand):
- domæne, `lat`/`lon`, land/region uden koordinat, ingen `parent_id`-cykler;
- `godssted_id` peger aldrig på et sogn/herred/amt/land.

Kernefunktionerne testes på syntetiske data. #602 tilføjer senere `red_*`-indpakninger (tre lister, anon-kontrol,
fortryd i UI).

### D. Matcheren (D)

Flyttes fra målingens scratch-scripts ind i repoet som Python (`-I`), med tests og en SPARQL-cache, der gemmes løbende.
Fejlede kald er `fejl`, aldrig »ingen match«.

0. **Input (invariant 8):** steder, der bruges af mindst ét faktum på en person med `person_offentlig`, på en familie
   med `family_offentlig` (vielser; NY4), eller af et gods i B, samt deres overordnede steder. Andre steder slås ikke
   op og får ingen koordinat (#602 kan placere dem).
1. **Niveauer:**
   - niveau 1 = sikker identitet, punkt på selve stedet → `sikker`;
   - niveau 2 = sikker identitet, punkt på et større nærliggende sted (kirke → by, gods → landsby/kommune, bygning →
     bydel) → `omtrentlig`;
   - niveau 3 = identitet usikker (flere kandidater, navnefælle, kontekstbrud, kun svage kandidater);
   - niveau 4 = intet.
   - Søgefund uden for kernen er højst niveau 2 og udgør et eget stikprøvelag (E).
2. **Navnefælle-regel:** før et kernematch på by-/landsbyniveau accepteres, slås navnet op blandt større byer i Europa
   (SPARQL pr. land). Findes en by med ≥ 20.000 indbyggere med samme navn uden for kernen, går rækken til niveau 3.
   Wittenberg, Paris, Hannover skal lande dér (testtilfælde).
3. **Kontekst-regel:** en tilføjelse i navnet (»ved X«, »i X«, »…, X«) eller stedets overordnede sted med koordinat
   giver et afstandskrav (udgangspunkt ~25 km, byggeren måler). Bryder kandidaten det, går rækken til niveau 3.
   Testtilfælde: Osterhof ved Itzehoe, Skovridergården ved Støvring, Sankt Marien Kirke, Husum.
4. **Forkortelser** foldes ud *til matching*, ikke i navnet: »Kbhvn.« → København, »K.« → Kirke, »S.« → Sogn, »H.« →
   Herred (lukket liste, målt). »smst.« og lignende henvisninger matches ikke.
5. **Type** fra P31 efter en lukket tabel:
   - manor/estate/château/country house → `gods`;
   - palace/castle/building/house/mansion → `bygning` (et godssted får `gods` via B);
   - street/square → `gade`;
   - district/quarter/neighbourhood/Ortsteil i by → `bydel`;
   - church/cathedral/chapel/cemetery → `kirke`;
   - town/city/village/municipality → `by`;
   - parish → `sogn`; country → `land`; region/province/historical region → `region`.
   - Administrative konstruktioner uden fysisk sted (valgkreds) foretrækkes aldrig frem for et by-emne med samme navn
     inden for få km (Kiel).
6. **Output** er en frossen fil (id, QID, lat, lon, kilde, sikkerhed, type, godshandling, forventet førtilstand) med
   sha256. Filen og arket ligger i `~/.private/kort-spor2-wikidata/`, **ikke i repoet**. Repoet får generator, tests,
   tal og hashes.

### E. Stikprøve og lille ark (PE)

**Én lokal HTML** (`file://`, ingen CDN, aldrig publiceret) med to dele (memory »afgørelsesark skal være interaktivt«,
»kort kræver kontekst«):

1. **Lagdelt stikprøve på 30 kort** (PE 3/12), tilfældig inden for hvert lag:
   - 10 sikre steder;
   - 8 sikre godser;
   - 6 omtrentlige;
   - 6 søgefund uden for kernen.

   Pr. kort: godkend / forkert sted (identitet) / rigtigt sted, men for upræcist.
   - **Stopregel (PE: streng):** én identitetsfejl blandt de sikre (steder eller godser), eller mere end én i et af de
     to andre lag, stopper importen. Reglerne rettes, og der tages en ny stikprøve.
   - »For upræcist« stopper ikke, men rækken flyttes til `omtrentlig`.
2. **Ark:** de ~40 mest brugte steder på niveau 3 efter antal offentlige fakta. Valg pr. række: vælg kandidat / »ingen
   af dem« / spring over.

**Kontekst pr. kort:**
- stedets fulde navn og overordnede sted;
- hvor det bruges: antal og nogle personer med begivenhed og år — **kun personer med `person_offentlig` og familier med
  `family_offentlig`** (NY2);
- kandidaterne med navn, type, land, koordinat, afstand til konteksten og links til Wikidata og OpenStreetMap.

**Virkemåde:** tastaturgenveje, fremdrift, gem/eksport af svar-JSON. Et Python-flet skriver svarene ind i inputfilen,
og arket hash-bindes ved godkendelse. Stikprøven tages først, når D.2–D.5 er på plads (memory »vis tab før
kortrunde«).

### F. Web og mobil (D)

**Effektiv koordinat** (én funktion i `@daa/core`, brugt af `buildGeo`):
- et sted med egen koordinat bruger den;
- et sted uden koordinat låner sit overordnede steds koordinat (ét led op) og mærkes **lånt**;
- land og region giver aldrig et punkt og låner aldrig.

**Godspunkt:**
1. godsstedets effektive koordinat;
2. ellers sognets (`estate.sted_id`) effektive koordinat, mærket lånt;
3. er godsstedets type `region`/`land`, intet punkt (NY5).

Navnet på godspunktet er godsets navn.

**Begivenhedspunkt:** faktummets steds effektive koordinat. Huset i Strandgade uden koordinat står i Christianshavns
punkt, mærket.

**Klikboksen viser:**
- stedets type for `by`, `sogn`, `bydel` (»København (by)«);
- »omtrentlig placering« for `omtrentlig` og for lånte punkter, med navnet på det sted, der er lånt fra.

**Data:**
- `place` hentes **helt** (`id, navn, lat, lon, parent_id, type, koord_sikkerhed`; ~1.300 rækker; i dag kun
  `lat IS NOT NULL`, `web/src/data/model.ts:191`, `mobile/src/data/load.ts:496`), så fallback'en kan slå op.
- `estate` hentes med `godssted_id`.
- Samme kald i begge apps (paritetstesten).
- Kerne-tests for fallback, region/land og lånemærket.

**Godssiden** ændres ikke: den viser fortsat `estate.sted_id` (sognet).

**CSP:** ingen ny kilde (Wikidata bruges kun offline). Kortets kildelinje får »Koordinater: Wikidata« (D).

mobil: følger med her (`load.ts` + den delte kerne).

### G. Prod og fortryd (D)

**Rækkefølge** (memory »merge før prod-DDL lægger siden ned«). **Udførelsesrækkefølgen er 1 → 3 → 2: DDL i prod →
data i prod → merge af PR'en** (slutreview M4, PE-valg 3/12). Datablokken kræver kun DDL'en; merges web/mobil først, ser
læserne en mellemtilstand med hule godspunkter (»placeret ved <sogn>«) og en kildelinje »Koordinater: Wikidata« uden
data. Merge FØR DDL lægger godslisten ned (klienterne henter `estate.godssted_id`) og er stadig forbudt. Punkternes
numre er beholdt, fordi andre dokumenter henviser til G.3 (datablok), G.4 (fortryd) og G.5.

1. **DDL-blok** (navngiven §, generalprøve på stand-in fra prods commit, opgraderingstest): kolonner, CHECK'er,
   domænetriggere, vokabular, `private`-funktionerne, verify-enhed. `get_advisors` efter. **DDL'en skal i prod før
   nogen 7b-import finaliseres** (H7): 7b's efterbillede er en sha over hele rækken, så nye kolonner efter
   finaliseringen ville ugyldiggøre dens fortrydelse. Linje om rækkefølgen i begge specs og i decisions.
2. **Merge web/mobil** — efter DDL'en (klienterne læser de nye kolonner) og efter datablokken (punkt 3), så læserne ikke
   ser en mellemtilstand. PR'en bærer `[MERGE IKKE – prod-DDL først]` i titel og beskrivelse og en »mobil:«-linje.
3. **Datablok** (efter DDL'en, før merge) efter PE's godkendte stikprøve og ark:
   - En runner læser den private fil ind i en midlertidig tabel og tjekker sha256. Databasen læser ikke hjemmemappen.
   - **Ét ændringssæt pr. klynge** (H1): et godssted med alle godser, der får det som `godssted_id`, er én klynge (stedets
     INSERT eller UPDATE + godsernes UPDATE). Hvert øvrigt sted er én klynge. Ingen række står i to klynger.
   - Sætmønster som #409 (`docs/runbooks/2026-12-01-dato-409.sql:1149-1161`): afvis et aktivt fremmed sæt, åbn
     klyngens sæt, kontrollér retur-id, nulstil konteksten. `begin_change_set` genbruger et aktivt sæt
     (`schema.sql:11219`), så løkken skal bevise sætgrænserne.
   - **Førtilstand under lås før skrivning** (H8):
     - `place`: `navn`, `lat`, `lon`, `parent_id`, `type` som i den frosne fil;
     - `estate`: `navn`, `slags`, `sted_id`, `godssted_id IS NULL` og ingen `sammenlagt_i`-relation.
     - Afvigelse springer klyngen over og lister den. Godser kan være omdøbt eller sammenlagt siden målingen.
   - Rækker på en 7b-skriveliste, hvis fortrydelsesvindue er åbent, springes over (målt som forudsætning).
   - Backup af `place` og `estate` i `~/.private/` før kørsel.
4. **Fortryd-runbook + prøve på stand-in:**
   - nyeste klynge først; hver klynge kan fortrydes alene uden force;
   - **før en klynge, der har indsat et sted, fortrydes, tjekkes indgående henvisninger** (NY1, K2) med én funktion,
     `private.place_henvisninger(p_place_id)`. Den dækker **alle** veje til et sted:
     - FK'er: `fact.sted_id`, `estate.sted_id`, `estate.godssted_id`;
     - `place.parent_id`;
     - alle polymorfe par (`*_type = 'place'`, `*_id`): `fact` som subjekt, `relation`'s ender, `assertion`'s
       objekt/mål, `conclusion`'s mål, `note`'s mål, `narrative`, `story`, `haendelse`, `suggestion`;
     - `text_mention`;
     - klikbare stedmærker i `story.titel/tekst` og `entity_description.tekst`.

     Historiske `change_event`-rækker tæller ikke.
   - **Inventaret holdes komplet af en verify-test:** den finder alle kolonnepar `X_type`/`X_id` i `public` via
     katalogen og går rød, hvis et par ikke er dækket af funktionen eller udtrykkeligt undtaget (samme princip som
     `c1`-listen). Så kan en ny polymorf kolonne ikke snige sig forbi.
   - findes nogen henvisning uden for klyngen, afvises klyngen og listes (fortrydelsen ville ellers lykkes og efterlade
     henvisninger uden mål; FK'erne fanger kun en del);
   - **fortryd køres kun i et vedligeholdsvindue uden aktive redaktører** (POC: én redaktør). Det lukker hullet mellem
     tjek og sletning operationelt; den fulde låseprotokol hører sammen med #397 R37B-6, før redaktør nummer to får
     adgang;
   - divergerende klynger springes over og listes; runbooken rapporterer delvis fortrydelse, aldrig fuld, når der er
     sprunget over.
5. **DDL bliver liggende ved fortryd** (som godser fase 1). Skal kolonner nogensinde fjernes, rulles begge klienter
   tilbage først (H12).
6. `docs/database-current-state.md` (§), `docs/changelog.md`, `docs/decisions.md`:
   - Wikidata som koordinatkilde (CC0);
   - godssted-modellen med `godssted_id`;
   - `place.type`-vokabularet og sikker/omtrentlig;
   - 7b-rækkefølgen;
   - TNG-sporet i designet 2/12 og #131 er afløst.

**Kendt rest (accepteret, D):**
- `red_sammenlaeg_estate` kopierer `sted_id`, men ikke `godssted_id`. En overlevende uden `godssted_id` falder tilbage
  til sognets punkt, mærket lånt. Godset forsvinder ikke.
- At lade sammenlægningen tage `godssted_id` med er en writer-ændring med egne fortryd-afhængigheder (review H5/Codex);
  den hører til #602 eller et eget issue.
- `red_opret_estate`, mobilens writer, `load_presens.R` og 7b's import sætter ikke `godssted_id`. Deres godser vises i
  sognets punkt.

## Begrænsninger

- **Invarianter:** 1 (intet overskrives uden journal), 4 (ingen projektion redigeres), 7 (usikkerhed og lånte punkter
  vises), 8 (kun offentlige personer i input, ark og stikprøve), 9 (type, kilde og sikkerhed i `vocab`, håndhævet af
  tabellen).
- **Anon-fladen:** ingen nye grants. `place` og `estate` læses allerede af anon på tabelniveau. De nye kolonner er
  offentlige stedoplysninger.
- **Wikidata:** søge-API'et giver 429 ved mere end ~10 kald/min; brug SPARQL i bulk.
- **Program:** ikke på genimport-roadmappen; ingen editionsnavngivne overflader. Rækkefølge mod 7b: se G.1.

## Leverancer

1. **PR 1 (DB + matcher + ark):** DDL-blok, kerne, triggere, verify, tests (inkl. fiksturrettelsen); matcher med regler
   og tests; HTML-ark. Merges efter DDL og datablok i prod (G).
2. **PR 2 (web + mobil):** F. Merges efter DDL og datablok (kan være samme PR som 1).
3. **Datakørsel** efter PE's stikprøve og ark: G.3–G.4.

## Til byggeren

- Afstandsgrænsen i kontekst-reglen og navnefælle-reglens befolkningsgrænse (mål mod de kendte fejl).
- Forkortelseslisten og P31-typetabellen (lukkede, målt mod data og målingens typenavne).
- Snapshot-målingen i A og hvad den kræver.
- Hvordan runneren indlæser den private fil (temp-tabel, `\copy`) og binder den til sha'en.
- Arkets nøjagtige størrelse, når D.2–D.4 har flyttet rækker til niveau 3.

## Åbne punkter til projektejeren

- Ingen ud over godkendelse af denne spec, stikprøven og arket.
