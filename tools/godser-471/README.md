# Godser #471, fase 1: forslagsark og plan

Foreslår, hvordan de 430 rækker i `estate` skal ryddes op i gårde og majorater (grevskab, baroni, stamhus), jf.
`docs/decisions.md` »BESLUTTET: godserne ryddes op i to niveauer — majorat og gård (#471, 2026-11-26)«.
Værktøjet ændrer intet i databasen. Det skriver et HTML-ark til projektejeren og en plan-fil, som Task 10
(`R/godser-fase1.R`) udfører, når projektejeren har svaret.

## Kørsel

```bash
python3 -I tools/godser-471/forslag.py \
  --db <prod-kopi på standard-socket'en> \
  --ark <sti UDEN FOR repo'et>/471-forslagsark.html \
  --plan tools/godser-471/plan.forslag.json
```

- Læser kun: værktøjet sætter selv `PGOPTIONS='-c default_transaction_read_only=on'` og stopper, hvis
  `transaction_read_only` ikke er `on`. Forbindelsen følger ellers `PGHOST`/`PGPORT` fra miljøet.
- `--ark` inde i repo'et afvises.
- `kilde_hash` (estate + gods-relationer) beregnes med præcis samme SQL som målingen af prod; sammenlign med prod,
  før arket vises.
- Udskriver optællingen (grupper, sammenlægninger, nye gårde, kopier, spørgsmål) som JSON.

Tests (uden database): `/usr/bin/python3 -m pytest tools/godser-471/test_forslag.py`.

## Persondata

Værktøjet læser aldrig personnavne. Det eneste opslag i `person` er `levende`-flaget (`SQL_LEVENDE_EJER`), og det
returnerer kun gods-id'er; en test sikrer, at ingen anden forespørgsel rører `person`. Har et gods med fritekst i
navnet (parentes, »af«, »til« …) en levende ejer, stopper værktøjet, så en nulevendes navn ikke ender i et citat.
Arket og planen indeholder gods-, relations- og medie-id'er, godsnavne, perioder og udgaver — aldrig hvem.

## Sådan dannes forslaget

1. **Nøgle** pr. række: navnet uden parentes, `[…]`, »til« foran/bagved og formord, med små bogstaver og uden
   bindestreg og mellemrum; formordet (grevskab/baroni/stamhus, også bestemt form og flertal) giver arten.
   Gårde og majorater med samme navn er hver sin nøgle (`gård:christianssæde` ≠ `grevskab:christianssæde`).
2. **»X med Y, Z«**: rækken hører til X's gruppe, og hvert ejerforhold kopieres til Y og Z (eksisterende gruppe
   eller ny gård, `ny:<navn>`). »med landsbyerne …« og »sammen med …« giver ingen kopi (flages).
   **»Grevskaberne X og Y«** giver tilsvarende en kopi til majoratet Y. **»X og Y«** (uden »med«) er sin egen
   gruppe med valget »del op« / »behold« — aldrig forvalgt.
3. **Navneskift** i parentesen (»fra 1741 Christianssæde«, »senere Ditlevslyst«) samler gruppen med det nye navns.
4. **Den række, der bliver stående**: rækken med et slettet ejerforhold i `change_event` (den må aldrig lægges
   sammen væk); ellers en række med ejerforhold fra DAA 2018-20, med sted, med rent navn, med flest koblinger.
   **Navnet** er den nyeste udgaves form (2018-20 før 1939), uden parentes; majoratet får formordet med stort
   (»Grevskabet Christianssæde«). Ingen automatisk aa→å.
5. **Kort navn**: står der mere end godsets navn (parentes, komma, tankestreg, »til«), tilbydes navnet før første
   parentes/komma (»Below«). Det er forslaget, når det er utvetydigt (1-3 ord med stort, ingen tal, ingen
   »og«-liste); ellers er der intet forvalg. Bogens fulde navn gemmes som citat på ejerforholdene, når navnet ændres.
   Hver gruppe har en linje »Hvad er problemet?«, og hvert valg siger, hvad siden viser.
6. **Billeder af bygninger** (`media.slags='gods'`) på et majorat flyttes til gården, når titlen nævner en gård,
   der findes som række.
7. **Spørgsmål** uden forvalg:
   - **H** (hører under): majorat og gård med samme (eller lignende) navn. Godsnavnene siger aldrig selv
     »hører under«, så svaret kræver periode, udgave og bogens ord. Undtagelse: Vallø, hvor billedets overskrift
     (»… 1713-1730 hovedsæde i grevskabet Vallø«) er bogens ord. **Krenkerup-mønstret** (gårdens ejerperioder ligger
     inden for majoratets) giver valget »flyt ejerforholdet til majoratet«.
   - **S** (ligner hinanden): grupper, hvis navne er ens efter en grov stavefoldning eller kun adskiller sig ved en
     stedtilføjelse (»ved Slesvig«, », Galten Herred«), samlet i sammenhængende klynger.
8. **Tvivl = intet forvalg**: forskellige steder (sogn), flere rækker med slettede ejerforhold, navne der ikke
   tyder på en gård (len, herred, sogn, fogderi, birk, palæ, hus, kongsgård, kloster, forlening, »o.s.v.« …),
   lister med mærkelige led, kopimål der kun ligner en eksisterende gård, billeder med en anden gårds titel.

## Arket: projektejeren svarer i browseren

Arket er én lokal HTML-fil (ingen netværk, ingen CDN). Hvert kort har radioknapper:

- »Du skal vælge« (grupper uden forvalg, alle S- og H-spørgsmål) har intet valgt på forhånd.
- »Forslag« har forslaget valgt, men det kan ændres.
- Enkle rækker har kun et »ret«, når der findes et alternativ.

H-»ja« kræver udgave og bogens ord; perioden er forudfyldt, hvor værktøjet har den. Standardvisningen viser kun
det, der skal besvares. Der er filtre (Skal afgøres/Forslag/Enkle/Alle), søgning, en fremdriftslinje og taster
(`n` næste ubesvarede, `j`/`k` næste/forrige, `1`-`9` vælger svar). Knappen »Alle ubesvarede S-spørgsmål: nej«
spørger først.

Svarene gemmes i browseren (localStorage, nøglet på `kilde_hash`). Hvert svar bærer postens fingeraftryk
(`valg_hash`: koder og operationer, ikke teksterne), så et nyt ark genbruger svar for uændrede poster og viser en
besked om de poster, hvor valgmulighederne er ændret. »Gem svar« henter
`471-svar.json`, og »Kopiér svar« kopierer samme JSON:

```json
{"version": 1, "kilde_hash": {...}, "plan_forslag_sha256": "...",
 "svar": {"G12": "C", "S3": "nej", "H2": {"svar": "ja", "periode": "1729-1924", "citat": "…", "kilde": 1}}}
```

Svaret indeholder kun besvarede poster og ændrede forslag; uændrede forslag er accepteret. Et S-spørgsmål med
mere end to grupper kan besvares »kun nogle« med flueben: `{"svar": "delvis", "grupper": ["G198", "G199"]}`.
N-spørgsmål (to grupper vil oprette en ny gård med samme navn) besvares `"ja"` (én fælles ny side) eller `"nej"`.
Hvor et kopimål er usikkert (ligner en eksisterende gruppe), er »eksisterende gruppe« og »ny gård« hver sit valg.
**»Fordel rækkerne«** (grupper med flere rækker):
`{"svar": "fordel", "raekker": {"90": {"maal": "her"}, "120": {"maal": "G116"},
"348": {"maal": "ny", "navn": "…", "slags": "gård"}, "334": {"maal": "ikke"}}[, "navn": "Gottesgabe (Lolland)"]}`.

- Den række, der bliver stående, skal blive på gruppens side.
- `her` lægger rækken ind i gruppens side, `G…` ind i en anden gruppes række, `ny` gør rækken til sin egen side
  (omdøbes), og `ikke` skjuler den.
- Rækker med slettede ejerforhold kan ikke lægges sammen væk.

**Kopier ved »Fordel« og »Samme«:** har gruppen »X med Y«- eller »X og Y«-led (`poster.kopidele`), skal svaret have `kopier`, ét valg
pr. led: `{"maal": "ingen" | "ny" | "G…"}`, hvor »G…« er et af leddets mulige mål.

- Ved »Fordel« giver kun rækker, der bliver på gruppens side, kopier; ved »Samme« giver alle gruppens rækker kopier.
- Valget er påkrævet. Har gruppen et forslag, er det forvalgt i arket.
- Ved »Del« udtrykkes kopierne som dele.

**Eget navn:** ethvert almindeligt valg kan få et eget navn på gruppens side, `{"svar": "A", "navn": "Gottesgabe
(Lolland)"}`.

- Formen er kun godsets navn, eller godsets navn med et sted i parentes ved navnesammenfald (projektejeren 29/11).
  Årstal og »til« afvises.
- Det samme gælder dele i »Del« og nye sider i »Fordel«.
- En side uden ejerforhold kan ikke omdøbes.
- Arkets konfliktbanner har knappen **»Brug stednavne«**, som udfylder »Eget navn« på begge sider med
  »Navn (sted)«. Stedet hentes fra rækkernes sted (herred/kreds, dansk form, fx »Lolland«, »Nordfrisland«), og
  intet sker uden klik.

En gruppe kan også markeres **»Ikke et gods (skjules)«** (`"ikke"`). Rækkerne beholder navn og ejerforhold og får
`saet` med slags `ikke_gods` (ny vocab-værdi, som DB og app understøtter i en anden opgave). En sådan række må ikke være
mål for sammenlægning, kopi, flytning eller »hører under«; `--flet` afviser det, og arkets søgeliste markerer den. Det
kan ikke kombineres med et S-»ja«. Valget er aldrig forvalgt; navne, der lyder som en oplysning (forlening, skænkede,
pant, arvekrav, andel i/af, forpagter af, bortgivet, ikke i eje), får et hint med én knap.

Enhver gruppe kan desuden **deles op i flere godser** (valget »Del«):
`{"svar": "del", "dele": [{"navn": "Varste-Polle", "slags": "gård", "maal": "ny"},
{"navn": "Koppel", "slags": "gård", "maal": "G167"}]}`.

- **Del 1:** gruppens overlevende række får del 1's navn og slags, og gruppens andre rækker lægges ind i den. Peger del
  1 på en eksisterende gruppe, lægges alle rækkerne i stedet ind i dennes række.
- **Del 2 og frem:** hvert kopierbart ejerforhold i gruppen kopieres til den valgte gruppes række eller til en ny gård
  (`ny:G86:<navn>`), med bogens fulde navn som citat.
- **`--flet` afviser:**
  - færre end to dele;
  - tomme navne og navne, der ikke kun er godsets navn;
  - ukendt slags eller ukendt mål;
  - en del, der peger på gruppen selv, og to dele med samme mål;
  - en del, der peger på en gruppe, som et S-»ja« lægger ind i en anden;
  - del 1 til en eksisterende gruppe, når gruppens række har slettede ejerforhold i historikken.
- Arkets konflikt- og afgørelseslogik regner opdelingen med; JS'en er en ordret kopi (`delAlt`).

## Fletning til plan.json (fail-closed)

```bash
python3 -I tools/godser-471/forslag.py --flet 471-svar.json --plan-ud tools/godser-471/plan.json
```

Fletningen læser `plan.forslag.json` (standard: ved siden af værktøjet; ellers `--plan`) og svarfilen. Den afviser
– og skriver intet – ved:

- ukendte nøgler eller poster;
- forkert `kilde_hash` eller sha256 af `plan.forslag.json`;
- manglende svar på en åben post;
- ugyldige valg;
- H-»ja« uden udgave eller citat;
- et S-»ja«, hvor en af grupperne er valgt »behold rækkerne adskilt«;
- en række, der lægges sammen to steder eller får to navne;
- to overlevende sider med samme navn og slags (navnet sammenlignes uden hensyn til store/små bogstaver,
  bindestregstype og mellemrum) — beskeden nævner grupperne og det S/N-spørgsmål, der kan løse det;
- to »hører under« med samme gård, majorat, periode og udgave, men forskellige citater (`red_hoerer_under` ville
  tabe det ene; ens citater samles til én);
- H-felter af forkert type, og en udgave, der ikke er en af planens `kilder` (DAA-udgaverne);
- `--plan-ud` lig med forslagsfilen;
- en plan, som `valider_plan` afviser.

Et S-»ja« erstatter de øvrige gruppers egne sammenlægninger og navne, og alle mål (kopier, flytninger, »hører
under«), der pegede på deres rækker, peger om på den første gruppes række. Værktøjet udskriver et dansk resumé
(antal pr. operation mod forslaget, ændrede forslag) og planens sha256 til hash-bindingen.

## Plan-filen

`plan.forslag.json` har Task 10's format (`version`, `kilde_db`, `kilde_hash`, `opret`, `saet`, `sammenlaeg`,
`kopier`, `hoerer_under`, `flyt`) med **kun de forvalgte** operationer, plus:

- `gruppe` på hver operation;
- `aabne`: grupper og spørgsmål uden forvalg (de står ikke i operationslisterne);
- `forvalg`: det valgte alternativ pr. gruppe;
- `alternativer`: alle alternativer pr. gruppe/spørgsmål med tekst og operationer.

Post-id'er er `G<nr>`, `S<n>` og `H<n>` (i `aabne`, `forvalg`, `alternativer`, `poster`); operationernes `gruppe`
er gruppenummeret (tal) eller `S…`/`H…`. `poster` beskriver gruppernes rækker og overlevende række og S/H-spørgsmålenes
grupper; `snapshots` er rækkerne med slettede ejerforhold. Den endelige `plan.json` laves med `--flet` (ovenfor) og
har kun operationerne plus `grundlag` (sha256 af forslaget og svaret).

`opret` slår Task 10 op på navn + art; `saet` sender altid `slags` (NULL = »art ukendt«, ikke »uændret«).

## Faste rettelser

`faste-rettelser.json` rummer rettelser, projektejeren har godkendt uafhængigt af arket. I dag er der én:
ejerforhold 487 flyttes til række 334 (Gottesgabe ved Egernførde), fordi importen lagde det på Lolland-rækken 90.

- **Ved generering:** filen valideres mod data (relationen er et ejerforhold, målrækken findes, og relationen står
  ikke allerede der). Planen får `faste_rettelser` med relation, nuværende række, mål, periode og sted, men aldrig
  begrundelsens tekst.
- **I arket:** rettelsen vises i de berørte gruppekort. Lægger svarene mål og kilde på samme side, eller markeres
  målet »ikke et gods«, vises en advarsel (`faste_advarsler`, JS = Python).
- **I `--flet`** (`--faste`, standard filen ved siden af værktøjet): filen skal svare præcis til forslagets rettelser.
  Hver rettelse bliver en `flyt` (`"gruppe": "fast"`) til den side, målrækken ender på efter svarene. Ender mål og
  kilde på samme side, afvises planen, og en flytning til en »ikke et gods«-række afvises også. Filens sha256 står
  i `grundlag.faste_rettelser_sha256`.

## Fase 2 i prod (2026-12-01, `docs/database-current-state.md` §64) — rester til fase 3

- **Udgavemærke:** indtil det findes, viser gods- og personsiden samme ejerperiode fra to udgaver én gang
  (`skjulteSammePeriode`, `packages/core/src/ejerraekke.ts`). 11 linjepar, hvor udgaverne er uenige (fx Glasau 1689 mod
  1687-†, Wittenberg 1712–38 mod 1712-1744), vises som to umærkede linjer; udgavemærket løser dem.
- **Sted og andet navn** i parentesen (»Strø S.«, »senere Ditlevslyst«) står kun i citatet (decisions 2026-11-30).
- **Ikke rettet i arket:** »Fogderiet Tørning (i Pant, sammen med Hr. Hartvig)« (ejeren er staged) og de 15
  `ikke_gods`-rækker (#393).
- **Forpagtning og leje** (Lundsgaard, Philipsburg) er i data som `forpagter`; visning er et senere valg.

## Noter til fase 3

- **Stamhuset Krenkerup** blev oprettet af Krenkerup, Rosenlund (Toreby S., Musse H.) og Nørregaard (Slemminge S.,
  Musse H.) (DAA 2018-20). Rosenlund og Nørregaard har ingen rækker endnu.
- **Grevskabet Reventlow** blev oprettet af Sandbjerg med Sottrup og Snogbæk (DAA 2018-20). Sottrup og Snogbæk har
  ingen rækker endnu.
- **Christianssæde (gård)** har også heddet Taastrup/Tostrup og Christiansborg (projektejeren 2026-11-29). Gem dem som
  tidligere navne i fase 3.

## Noter til fase 2

- **G189 Lundsgaard:** 1939 skriver »forpagtet 1700«, mens 2018-20 har en ejer fra 1700. Forpagtning eller eje må
  afgøres ud fra bogens tekst, når parentesen flyttes til ejerforholdet.
- **G188 Lundegaard (projektejeren 2026-11-29):** »Lundegaard« (Branderslev S., Lolland Sønder H.) er det rigtige
  navn; 1939's »Lundsgaard (1736)« (række 346) er samme ejendom og lægges ind i Lundegaard. Gården blev senere omdøbt til
  **Christiansdal** (Baroniet Christiansdal, oprettet 1743) — gem »Christiansdal« som senere navn (fase 3, navneformer)
  og overvej »hører under« Baroniet Christiansdal fra 1743, når baroniet får en række.
- **Embeder og forleninger** (høvedsmand, lensmand, foged, forlenet, pant …) markeres »ikke et gods« i fase 1; fase 2
  laver ejerforholdene om til embeder/forleninger.

### Faste »hører under«

`faste-rettelser.json` kan også have listen `hoerer_under`, hver med `gaard` (række) eller `gaard_ny` (navnet på en ny
gård), `majorat`, `periode`, `kilde` (udgave), `citat`, `begrundelse` og `godkendt`. I dag er der tre: Lungholm (368),
Pederstrup (367) og den nye gård Aalstrup hørte under grevskabet Christianssæde (170) 1729-1924, og Kalø (167),
Løjstrup (359) og Brusgaard (204) hørte under stamhuset Frisenvold (201) fra 1731/1744 (alle DAA 2018-20).
Taastrup = gården Christianssæde dækkes af H2, Frisenvold af H5/H6.

- **Ved generering** valideres rækkerne og udgaven. Planen får `faste_hoerer_under` uden begrundelsen.
- **I `--flet`** følger gård og majorat de sider, rækkerne ender på. For `gaard_ny` findes den nye gård med det navn,
  som svarene opretter. Planen afvises, hvis gården ikke oprettes, oprettes flere gange, eller hvis gårdens side ikke
  er en gård, eller majoratets side ikke er et majorat. Hver rettelse bliver en `hoerer_under` med `"gruppe": "fast"`.
- **Arket** viser notaterne i de berørte kort og advarer live (`faste_advarsler`, JS = Python).

## Til Task 10 (R): planens form

`plan.json` har altid alle seks lister (`opret`, `saet`, `sammenlaeg`, `kopier`, `hoerer_under`, `flyt`), også
tomme. Typerne er faste:

- `estate`, `fra`, `relation` og `majorat` er heltal;
- `til` (i `sammenlaeg` heltal, i `kopier`/`flyt` heltal eller `"ny:…"`) og `gaard` kan være en `"ny:…"`-nøgle fra
  `opret` (enten `"ny:G48:Aalstrup"` pr. gruppe, `"ny:H4:Vallø"` pr. H-spørgsmål eller `"ny:Aalstrup"`, når et
  N-spørgsmål er besvaret ja);
- `gruppe` er et heltal (gruppenummer) eller en streng (`"S3"`, `"H2"`);
- `slags` er en af `gård`, `grevskab`, `baroni`, `stamhus`, `ikke_gods` eller `null`;
- `periode` er en streng eller `null`; `source` er et kilde-id.

`grundlag` rummer sha256 af forslaget og af svarfilens bytes.

# Fase 2: rolle og periode fra bogens parentes

## Fase 2: kørsel

```bash
python3 -I tools/godser-471/fase2.py --db <prod-kopi> \
  --ark <sti UDEN FOR repo'et>/471-fase2-ark.html --plan tools/godser-471/plan_fase2.forslag.json
python3 -I tools/godser-471/fase2.py --flet <471-fase2-svar.json> --plan-ud tools/godser-471/plan_fase2.json
```

- Læser kun, som fase 1 (`default_transaction_read_only`, stop hvis `transaction_read_only` ≠ `on`). `--ark` i
  repo'et afvises, før databasen læses — også under hovedcheckout'en, når værktøjet køres fra en worktree (forælderen
  til `git rev-parse --git-common-dir`).
- **Rækker:** person → gods-forhold med en gods-rolle (`ejer`, `medejer`, `panthaver`, `forpagter`, `lejer`), hvis
  valgte påstand (afklaret konklusion) har præcis én citation, og citationen har en parentes. Godser med
  `slags='ikke_gods'` er udenfor (#393).
- **Persondata, fail-closed:** `person` læses kun gennem porten `_SQL_SYNLIGE` (i `SQL_RAEKKER` og
  `SQL_KILDE_HASH_FASE2`): forholdet er med, når personen er `levende IS FALSE`, `privat IS FALSE`, ikke `staged`
  (`NOT coalesce(p.staged, false)`: skjult for anon og ikke kurateret) og `NOT person_gruppe_skjult(...)`. Andre
  forhold tælles kun (`udelukket_personfilter`): hverken navn, citat eller narrativ læses for dem. Person-id'et forlader
  aldrig forespørgslen, og en test sikrer, at ingen anden forespørgsel rører `person`. Den eneste anden læsning er
  biografiens staged-vagt (`_SQL_GRUPPE_UDEN_STAGED`), der kun læser `staged`: biografien hentes kun, når intet medlem
  af personens `samme_som`-gruppe er staged (fail-closed på manglende række og NULL).
- **Biografisætningen** kommer kun fra narrativer i personens egen `samme_som`-gruppe (sået fra de synlige forhold),
  med `privat IS FALSE` og `person_daa_narrative_publication_allowed(n.id)` — samme port som anon-læsningen af
  `narrative` (privat, offentlig person/gruppe, ikke staged, og i kontrakt v2 publiceringsloggen). Sætningen skal nævne
  godset (bogens navneform før parentesen eller `estate.navn`); den med et af parentesens årstal og fra citatets
  udgave foretrækkes. Ellers står der »ikke fundet«.
  **Sætningen står kun i arket** (uden for repo'et). Planen, som hashes og committes, har ingen narrativ-prosa:
  `biografi` er `{narrative_id, udgave, side, sha256}` (sha256 af den viste sætning). Bogens citat (godsnavnets form med
  parentesen) står i planen som i fase 1.
- **Kort og kategorier** (`fase2_regler.py`): *Forslag* (entydig årsregel, ingen ejerformsord, forvalgt), *Enkle*
  (intet årstal eller har allerede periode, intet ejerformsord: »ingen ændring« forvalgt) og *Skal afgøres* (alt
  andet, intet forvalgt). Et citat med mere end én parentes er altid *Skal afgøres*.
- **`nulstil_erhverv`** er alle person → gods-forhold med en gods-rolle og en erhvervelsesmåde — også uden for arket og
  på `ikke_gods` (spec: »alle ejerforhold«). Kun id'er.
- Udskriver optællingen: antal pr. kategori, periodegrund og foreslået rolle, udeladte (persondata, uden entydig
  kilde, uden parentes) og `ikke_gods`.
- Arkets autosave (localStorage) er nøglet på `kilde_hash` OG forslagets sha256, så et nyt ark aldrig genbruger svar
  fra et ældre.

### `kilde_hash` (kontrakt med `R/godser-fase2.R`)

`kilde_hash` har tre nøgler: `estate` og `relation` (fase 1's udtryk, uændret) og `fase2`, som binder præcis det,
projektejeren godkender. `fase2` er resultatet af **ét** SQL-udtryk, `SQL_KILDE_HASH_FASE2` i `fase2.py`; R-scriptet
holder ingen kopi, men henter udtrykket med `python3 -I tools/godser-471/fase2.py --print-hash-sql`, kører det mod
basen og sammenligner, før det skriver. Udtrykket er ren ASCII (testet), så en klient uden UTF-8 ikke lydløst kan ændre
md5'en. Det kalder `person_gruppe_skjult` og læser tabeller med RLS, så det skal køres som ejer-rollen (som `psql`
her); R-scriptet stopper, hvis rollen er underlagt RLS eller ikke må kalde funktionen. Det er md5 over:

1. arkets rækker i relations-id-orden (porten, afklaret konklusion, præcis én citation på den valgte påstand, `(` i
   citatet): `id|valgt_assertion_id|citat_tekst|rolle|periode_raw (<NULL> for NULL)|antal haendelse`, adskilt af `#`;
2. `##`;
3. alle forhold i `nulstil_erhverv` i id-orden: `id|erhvervelsesmaade`, adskilt af `#`.

Ændres citatteksten, den valgte påstand, en rolle eller periode, antallet af hændelser, listen over nulstillede eller
en erhvervelsesmåde, skifter værdien. Narrativer indgår ikke. `fase2_hash_tekst()` er Python-spejlet; værktøjet stopper,
hvis databasens værdi og spejlets er uenige (fx hvis basen ændres under læsningen).

### Svar og fletning

Svarfilen: `{"version":1,"kilde_hash":…,"plan_forslag_sha256":…,"svar":{"R123":{"periode":"1431–"|null|"uændret",
"rolle":"panthaver"|"uændret"}}}`. Et kort med forvalg uden svar får forvalget. `--flet` skriver intet og afviser ved:
forkert `kilde_hash` eller sha, ukendte poster, manglende svar på et kort uden forvalg, en rolle uden for de fem, en
periode uden årstal eller med start efter slut (også med Unicode-minus og tocifret slutår), en tom periode (brug
`null`), en `haendelse` på et forhold, der bliver `forpagter`/`lejer` (relationerne nævnes), og `--plan-ud` lig med
forslags- eller svarfilen. En uændret periode tjekkes også, når rollen skiftes, for RPC'en tjekker den igen.

`plan_fase2.json`: `version`, `kilde_db`, `kilde_hash`, `grundlag` (sha256 af forslaget og svarfilens bytes),
`nulstil_erhverv` og `ret: [{relation, rolle, periode}]` — kun forhold, hvor rolle eller periode faktisk ændres
(`red_ret_ejerforhold` afviser »uændret«); `periode` er den endelige tekst eller `null`.

Tests (uden database): `/usr/bin/python3 -m pytest tools/godser-471/test_fase2.py`.

# Fase 2b: 2018-20's tabte perioder og udledte perioder

Design: `docs/superpowers/specs/2026-12-01-godser-471-fase2b-design.md` (§A–C). Ingen ny DDL og intet R-script:
planen bliver til et SQL-runbook.

```bash
python3 -I tools/godser-471/fase2b.py --db <prod-kopi> \
  --ark <sti UDEN FOR repo'et>/471-fase2b-ark.html --plan tools/godser-471/plan_fase2b.forslag.json
python3 -I tools/godser-471/fase2b.py --flet <471-fase2b-svar.json> --plan-ud tools/godser-471/plan_fase2b.json
python3 -I tools/godser-471/fase2b.py --runbook tools/godser-471/plan_fase2b.json \
  --ud docs/runbooks/2026-12-01-godser-fase2b.sql      # skriver også …-fase2b-proeve.sql
```

- **Læser kun**, som fase 2. `--ark` i repo'et eller hovedcheckout'en afvises, før databasen læses.
- **A (bogens overskrift):** person → gods-forhold med en besiddelsesrolle (`ejer`, `medejer`, `panthaver`) gennem
  fase 2's port (`_SQL_SYNLIGE`: afdød, ikke privat, ikke staged, ikke i skjult gruppe). Den valgte påstand skal have
  præcis én citation, og den skal være fra DAA 2018-20. Overskriften er personens **egen** publicerede narrativ fra den
  kilde (præcis én, `privat IS FALSE` og `person_daa_narrative_publication_allowed`), til første » – «. Uden » – «
  er der ingen overskrift, så brødteksten aldrig læses som overskrift. Kun overskriften læses
  (`split_part(tekst, ' – ', 1)`).
- **Reglerne** (`positioner` og `vurder_a` i `fase2b.py`) har to lag:
  - *Positionen i overskriften* kan give forvalg:
    - »X (P)« giver X perioden P;
    - »X med Y (P)« giver X og Y perioden P, forvalgt; »X med Y, Z og W (P)« giver hele gruppen P, men uden forvalg
      (formen står ikke i designets liste);
    - »(alle P)« og »(begge P)« giver leddene tilbage til forrige periode P uden forvalg (leddet med parentesen er
      »X (P)«);
    - i »X og Y (P)« får Y P forvalgt, mens X får P som forslag uden forvalg;
    - en parentes med mere end en ren periode (»1744‑†, lagt under Frisenvold«) giver den forreste rene periode uden
      forvalg;
    - ejerformsord ved godset (»medejer af«, »andel i«) giver intet forvalg;
    - en stedsparentes uden årstal er ingen periode.
  - *Rækken* kan kun fjerne forvalget:
    - er der ingen periode nu, bevares forvalget;
    - er den nuværende periode en afkortning af bogens (»1496« mod »1496-†«), bevares det også;
    - er det en anden periode med årstal eller en tekst uden årstal, fjernes forvalget.
  - En række, hvis periode allerede er bogens, er intet kort; streger og mellemrum tæller ikke som forskel.
  - Står godset ikke i overskriften, eller står det der uden periode, er kortet *Enkel* med »ingen ændring«.
  - Godsnavnet findes tolerant:
    - store og små bogstaver, streger og bløde bindestreger tæller ikke (»Ober- Ellguth« = »Ober‑Ellguth«,
      »Brahetrolleborg« = »Brahe-Trolleborg«);
    - betegnelser som »grevskabet« og »stamhuset« springes over;
    - én bogstavforskel godtages, men så uden forvalg;
    - står godset i flere led, foretrækkes det, hvor godset er hovedordet.
- **B (levende ejere):** `person` læses for de levende kun gennem `_SQL_LEVENDE`, og kun `levende`. Fra relationen
  læses id, gods, rolle, `periode_raw` og den valgte påstand, aldrig navn, citat eller narrativ.
  - Kun forhold uden periode er kandidater.
  - Forgængeren er den seneste afdøde ejer på godset (porten), efter dødsår. Dødsåret er det strukturerede, når
    `date_min` og `date_max` ligger i samme år; ellers det eneste årstal i dødsfaktaens tekst, og ellers i
    `visning_doed`.
  - Forgængerens periode skal ende på »†«, og ingen afdød ejer uden kendt dødsår må have en senere startperiode.
  - Forslaget er »<år>– (udledt af forgængerens død)«, aldrig forvalgt. Kortet viser gods, forgængerens navn, periode,
    dødsdato og overskrift, men intet om den levende ejer.
- **Planen** har ingen narrativ-prosa. `overskrift` er `{narrative_id, udgave, side, sha256}`, og der står intet navn
  på levende. `kilde_hash.fase2b` (`SQL_KILDE_HASH_FASE2B`, ren ASCII, `--print-hash-sql`) binder
  `relation|valgt|rolle|periode_raw` for hele A-universet og B-universet. `fase2b_hash_tekst()` er Python-spejlet, og
  værktøjet stopper, hvis de er uenige.
- **Svar:** `{"R123": {"periode": "<tekst>"|"uændret", "rolle": "uændret"}}`. `--flet` afviser:
  - forkert `kilde_hash` eller sha;
  - ukendte eller manglende svar (kort uden forvalg);
  - en rolle, der ikke er `uændret` eller den nuværende (fase 2b ændrer ikke roller);
  - `null` eller en tom periode;
  - en periode uden årstal eller med start efter slut;
  - på en B-række alt andet end forslaget eller `uændret`.

  En periode lig den nuværende springes over. `plan_fase2b.json` har
  `ret: [{pid, art, relation, estate, rolle, valgt, periode_foer, periode, doedsaar (B)}]`.
- **Runbook** (designets §C, deterministisk, ren SQL uden psql-metakommandoer). Det kører én transaktion:
  1. Det sætter tidsgrænser og låser relation, conclusion, assertion og citation (SHARE ROW EXCLUSIVE).
  2. Aktøren er den første `redaktion`-profil (ingen uuid i filen), og `current_rolle()` skal være `redaktion`.
  3. Hver række er én `DO`-blok:
     - som ejer-rollen tjekkes `rolle`, `periode_raw` og den afklarede konklusions `valgt_assertion_id` mod planen;
     - `SET LOCAL ROLE authenticated` og `red_ret_ejerforhold`;
     - `RESET ROLE`;
     - kun B: den nye påstands citation får `source_id`, `side` og `kvalitet` sat til NULL og `citat_tekst`
       »Udledt af redaktionen: forgængerens død (†<år>)«, i samme ændringssæt;
     - sættets id noteres, og `app.change_set_id` nulstilles.
  4. En kontrol tjekker ét sæt pr. række, at hver relation, påstand og citation står som planen siger, og at A
     beholder sin kilde.
  5. Sættene udskrives, og transaktionen afsluttes med `COMMIT`. Prøven (`-proeve.sql`) slutter i stedet med en
     forventet fejl og `ROLLBACK`.

  Fortryd: `docs/runbooks/2026-12-01-godser-fase2b-fortryd.md`.

Tests (uden database): `/usr/bin/python3 -m pytest tools/godser-471/test_fase2b.py`.
