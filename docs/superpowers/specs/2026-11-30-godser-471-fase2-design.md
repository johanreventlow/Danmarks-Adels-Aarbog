# Godser #471, fase 2: parentesen ind i ejerforholdet — design

Dato 2026-11-30 · issue #471 · beslutning `docs/decisions.md` »godsernes fase 2 — en besiddelse er ejet, medejet eller i
pant« (2026-11-30), som ændrer to punkter i »godserne ryddes op i to niveauer« (2026-11-26). Fase 1 er i prod
(`docs/database-current-state.md` §61).

## Hvorfor

- **Ejere uden årstal.** Godssiden (`byggEjerraekke`, `packages/core/src/ejerraekke.ts`) lægger ejere uden årstal i
  blokken »Uden årstal i bogen«. For 1939-udgaven står årstallet i parentesen i bogens navneform, som fase 1 gemte som
  citat på ejerforholdet — ikke i `relation.periode_raw`, som appen læser. 188 af 343 1939-ejerforhold har en parentes.
- **Web's personside viser ingen perioder ved »Besiddelser«** (telefontest 29/11, issue-kommentar); mobilen gør.
- **Forhold, der ikke er besiddelser, står som ejere:** forpagtning og leje.
- **`erhvervelsesmaade = 'født/arvet'` er hardkodet** af importen på alle 795 ejerforhold og er derfor ofte forkert.

## Mål

1. Et godkendt ejerforhold får perioden efter **årsreglen** (nedenfor).
2. Et godkendt ejerforhold får sin **ejerform**: ejer, medejer eller panthaver er besiddelser; forpagter og lejer er
   det ikke (forlenet afgøres pr. række).
3. **»Besiddelser« viser kun besiddelser** — godssidens ejerrække og ejertal OG personsiden, i web og mobil.
4. **Web's personside viser perioden** ved hver besiddelse, som mobilen.
5. **Erhvervelsesmåden nulstilles** til ukendt (NULL) på alle ejerforhold.
6. Redaktionen får en **genbrugelig skrivevej**, der retter et ejerforholds rolle og periode evidensbaseret
   (`red_ret_ejerforhold`). Fase 3 og trin 7a skal også rette ejerforhold.

## Ikke-mål

- Hændelser (køb, salg, arv, pris, modpart) som strukturerede data. De står i biografien og i citatet. Projektejeren:
  ved »Wittenberg (solgt 1708 paa hans vegne af Broderen … for 11.333 Rdlr.)« skal læseren kun se »Wittenberg«.
- At vise citatet eller parentesens tekst for læseren.
- Visning af forpagtning og leje (data bevares til senere).
- Medejer-/pant-mærke på linjen (markeringen gemmes, men vises ikke).
- De 15 `ikke_gods`-rækker (embeder og forleninger som len, høvedsmand og hofmester) — de venter til #393 (1939-embeder).
- Sted og andet navn fra parentesen (»Strø S.«, »senere Ditlevslyst«) flyttes ikke til godset nu; de hører til fase 3's
  navneformer og står i citatet. *(Projektejeren 2026-11-30; 2026-11-26 lagde dem i fase 2.)*
- Placering af reelt udaterede ejere efter dødsår (issue-kommentar 27/11, kommer efter fase 2).
- Udgavemærke på ejerlinjer (fase 3).

## Anti-mål (ville være en fiasko, selv om det virker)

- **Et gæt, der ligner bogens tal** (invariant 7): en periode, hvor bogens årstal ikke er ejerperioden (»udskilt 1909
  af Rudbjerggaard«).
- **En klassifikation, der vender betydningen:** »Wendischen Zülow (bortpantet 1490)« betyder, at personen *ejede* og
  pantsatte godset — den må aldrig blive panthaver.
- **Tabt evidens:** den importerede påstand overskrives eller slettes (invariant 1).
- **Levende persondata** i arket, i en modelprompt eller i et citat (invariant 8).
- **Paritetsbrud:** web og mobil viser forskellige besiddelser for samme person.

## Data i dag (prod, målt 2026-11-30)

- 795 relationer person → estate, alle `rolle='ejer'`, alle `erhvervelsesmaade='født/arvet'`, `kvalifikator` NULL,
  ingen strukturerede periodefelter (`start_*`/`end_*`). 391 har intet årstal i `periode_raw`.
- Hvert ejerforhold har **præcis én påstand** (`vaerdi_tekst='ejer'`, `date_raw = periode_raw`, ingen `date_min/max`)
  med én citation og én afklaret konklusion, der vælger den.
- Parentes i citatet: 188 (DAA 1939, alle uden årstal i `periode_raw`) + 8 (DAA 2018-20). 13 ejerforhold har en levende
  ejer; ingen af dem har citat.
- Parentesens indhold (ca. 150 forskellige):
  - rene årstal (~75): »1712–38«, »1728«, »-1699«
  - hændelse med årstal: »solgt 1643«, »købt 1755«, »tiltraadt 1731«, »arvet efter Faderen, solgt 1719«
  - sted: »Strø S.«, »Skovby H.«, »Barkau Sogn, holdt til tro Haand …«
  - andet navn: »senere Ditlevslyst«, »fra 1741 Christianssæde«
  - ejerform:
    - pant 8: »i Pant fra 1431«, »panthaver«, »pantegods«, men også »bortpantet 1490«
    - forpagtning 3
    - leje 1
    - forlening 1: »andel af Ziesendorf (forlenet 1397)«
    - medeje 5: »medejer fra 1929«, »halvpart«, »1802 Medejer, 1816-1836 Eneejer«
  - importrester: »(til)« ×12
- 3 godser har kun ét ejerforhold, og det er af en ejerform, som kan blive en ikke-besiddelse. Bliver forholdet en
  ikke-besiddelse, står godset med »Ingen ejere registreret« (`web/src/components/EstatesView.tsx:85`; mobil
  `ejerTekst(0)`). Det er acceptabelt; godset skjules ikke.
- `haendelse.relation_id` peger på 46 ejerforhold; ingen af dem har forpagtning, leje eller forlening i citatet (1 har
  parentes). Et rolleskift rammer altså ingen hændelse i dag. Fase 2-værktøjet skal alligevel måle det.
- Apps i dag:
  - Godssidens ejerrække filtrerer på `ejer`: web `public.ts:116`/`:148`, mobil `buildAux.ts:97`.
  - **Personsidens »Besiddelser« filtrerer ikke på rollen** (web `public.ts:360-361` og `:441`, mobil `buildAux.ts:87-96`):
    enhver person → estate-relation undtagen `ikke_gods` vises.

## Tilgange

- **A — redaktør-RPC som i fase 1 (valgt af projektejeren 30/11).** Ny `red_ret_ejerforhold` retter rolle og periode
  som ny påstand og ny konklusion. Et R-script kører den godkendte plan gennem RPC'en, ét ændringssæt pr. række, så hver
  række kan fortrydes for sig. Fase 1's estate-RPC'er udvides til de nye roller. Kræver en DDL-blok i prod.
  Begrundelse: skrivevejen genbruges af redaktionen, fase 3 og trin 7a.
- **B — engangs-dataløb uden ny RPC** (som »titlen ud af navnet« 28/11): mindre arbejde, men redaktøren kan stadig ikke
  rette rolle og periode. Fortryd sker samlet, og forhold med nye roller kan ikke flyttes eller lægges sammen af fase 1's
  RPC'er. Fravalgt.
- **C — kun visning:** appen parser citatet ved visning. Klassifikationen gemmes ingen steder, robotter og begge apps
  skal gentage reglen, og den tvetydige »bortpantet« kan ikke afgøres af et menneske. Fravalgt.

## Design

### 1. Datamodel (ingen nye tabeller, invariant 2)

- **Nye roller i `vocab`** (scheme `rolle`): `forpagter`, `lejer`, `forlenet`. Labels på dansk; den præcise tekst er
  bygherrens.
- **Ejerform på en besiddelse:** `relation.kvalifikator` på et `ejer`-forhold får `{"ejerform": "medeje"}` eller
  `{"ejerform": "pant"}`. Ingen markering betyder almindelig ejer. Kvalifikatoren er relationsniveau, ikke en påstand.
- **Rettelsen af rolle og periode** følger invariant 1 (som `red_edit_oplysning`, ikke OCR-vejen B12: bogen er ikke
  fejllæst, importen fortolkede forkert):
  - En ny påstand på relationen: `vaerdi_tekst` = rollen, `date_raw` = den nye periode, `date_min`/`date_max` = årenes
    grænser, `uforanderlig = false`.
  - En citation til den nye påstand: samme `source_id` og `side` som den valgte påstands citation, og `citat_tekst` =
    bogens fulde form, kopieret derfra.
  - Konklusionen re-peges på den nye påstand (`afklaret`, `blaastemplet_af` fx »Redaktør (godsoprydning fase 2)«).
  - Relationens projektion opdateres i samme transaktion: `rolle`, `periode_raw` (= `date_raw`), `start_*`/`end_*` og
    `period_type`.
  - Den importerede påstand og dens citation røres ikke.
  - **Enhver rettelse giver en ny påstand, også når kun ejerformen ændres** (designerens valg). Påstanden har ingen
    plads til ejerformen, men den bærer citatet med bogens ord (»i Pant fra 1431«), og det er evidensen for
    tolkningen. Selve ejerformen står i `relation.kvalifikator` og i `change_event`. Tjekket for »uændret« ser på
    relationens projektion (rolle, `periode_raw`, `kvalifikator`), ikke på påstanden alene.
- **Periodens tekstform** i `periode_raw` (designerens valg):
  - et rent årstal eller spænd står som i bogen (»1712–38«)
  - et startår skrives »1755–«, et slutår »–1643«
  - medejer og eneejer, fx »1802 Medejer, 1816-1836 Eneejer«: perioden er hele spændet »1802–1836«, ejerform ejer og
    ingen medeje-markering. Det er ét forhold, ikke to (projektejeren 2026-11-30).
  - `aarSpaend` læser alle former (`packages/core/src/fields.ts:16`).

### 2. Årsreglen (godkendt 2026-11-30)

| Parentes | Periode | Forvalg i arket |
|---|---|---|
| kun årstal/spænd (»1728«, »1673–84«, »-1699«, »til 1780«) | som bogen | ja |
| »købt/arvet/tiltraadt/tilskødet/erhvervet <år>« | »<år>–« | ja, hvis der er præcis ét sådant led og intet andet årstal |
| »solgt/afhændet/afstaaet <år>« | »–<år>« | ja, på samme betingelse |
| begge dele (»tilskødet 1660, solgt 1672 til …«) | »1660–1672« | ja |
| andre årstal (»udskilt 1909 af …«, »bygget af ham 1688«, »nævnt 1472«, »boede der 1443«) | ingen | nej, »ingen periode« er forslaget, men kan vælges om |
| intet årstal | uændret | — |

Har ejerforholdet allerede en periode i `periode_raw` (de 8 fra 2018-20), foreslås ingen ændring af perioden.

### 3. Ejerformen

| Bogens ord | Forslag | Forvalg |
|---|---|---|
| »bortpantet«, »pantsat«, »udlagt« | ejer (personen pantsatte) | nej — kortet siger det udtrykkeligt |
| »i Pant«, »pant fra«, »panthaver«, »havde i Pant«, »pantegods« | ejer + `pant` | nej |
| »i Pant, sammen med Hr. Claus« | ejer + `pant` (medpanthaver, ikke medejer) | nej |
| »medejer«, »halvpart«, »andel af« | ejer + `medeje` | nej |
| »forpagtet <år>« | forpagter | nej (kan betyde, at ejeren forpagtede godset ud) |
| »til leje« | lejer | nej |
| »forlenet <år>« | forlenet *eller* ejer (adelsgods holdt som len) | nej |
| andet | uændret ejer | — |

Ejerform afgøres aldrig automatisk; hver række med ejerformsord står under »Du skal vælge«.

### 4. `red_ret_ejerforhold` (ny RPC)

- **Signatur:** fx `red_ret_ejerforhold(p_relation_id bigint, p_rolle text, p_periode_raw text, p_ejerform text)
  RETURNS bigint` (id på den nye påstand). Den præcise form er bygherrens.
- **Protokol som fase 1's estate-RPC'er:**
  - `current_rolle() = 'redaktion'`
  - fortryd/slet-låsen taget delt
  - relationen læses, låses og læses igen; samtidig ændring giver `40001`
  - kun person → estate med rolle i {`ejer`, `forpagter`, `lejer`, `forlenet`}
  - `p_ejerform` kun ved `ejer` og i {NULL, `medeje`, `pant`}
  - en uændret rolle, periode og ejerform afvises (`…_UAENDRET`, som `red_set_levende`)
  - et eget ændringssæt pr. kald, som `red_fortryd_change_set` kan fortryde
- **Forudsætning:** relationen har en afklaret konklusion, der vælger en påstand med en citation. Ellers afvises kaldet.
  Det generaliserer fase 1's krav om »præcis én påstand«.
- **Rollen i den nye påstand og i relationen skal stemme overens.** `db-verify.sql` får en assert, der gælder for hver
  relation person → estate **med en afklaret konklusion**: relationens rolle er lig den valgte påstands
  `vaerdi_tekst`, og `periode_raw` er lig dens `date_raw` (designerens valg). Andre skriveveje, der kan bryde
  overensstemmelsen, lukkes ikke i fase 2. Det gælder `red_tilfoej_relation`/`red_relation`, som opretter forhold uden
  påstand og tager enhver rolletekst, og `red_set_konklusion`/`red_edit_oplysning`/`red_slet_oplysning` på
  relationspåstande. De noteres i #529, så DDL-blokken ikke rører RPC'er, som apps bruger.
- **Grants:** kun `authenticated` (red_*-allow-listen). Husk de tre lister: `db-rls.sql`, `db-verify.sql` og
  `db-migrations.sql`'s ACL-blok. Ingen anon-grant.
- **Nulstilling af erhvervelsesmåden:** en relationskolonne, ikke en påstand, så den giver ingen ny påstand. Den skal
  kunne fortrydes, og ét samlet ændringssæt for alle 795 er acceptabelt. Om det sker via en parameter, en egen lille
  `red_*`-funktion eller i R-scriptets kald, er bygherrens valg. Kriteriet er, at ingen ny klientkaldbar funktion
  åbner for mere end redaktionen.

### 5. Fase 1-funktionerne og de nye roller

Disse funktioner kender i dag kun `ejer`:

- `red_flyt_estate_relation` (`schema.sql:6821`)
- `red_sammenlaeg_estate` (`:6922-6926`, `ESTATE_HAR_ANDRE_KOBLINGER`)
- `red_kopier_ejerforhold` (`:6995`, og kravet om præcis én påstand ved `:7020`)
- `red_saet_estate` (citat ved omdøbning kun for `ejer`, `:6796`)
- `tools/godser-471/forslag.py:109`

Skal udvides:

- Flyt og sammenlæg håndterer `forpagter`/`lejer`/`forlenet` som `ejer`.
- Omdøbning sætter citat på alle fire roller.
- Kopiering må kopiere et rettet ejerforhold af alle fire roller. Kravet bliver »den valgte påstand har præcis én
  citation«, ikke »præcis én påstand«.
  - Kopien bærer kun den valgte påstand og arver dens `uforanderlig` (designerens valg). En redaktørtolkning må ikke
    blive til et »uforanderligt kildeudsagn«, som det hardkodede `true` (`schema.sql:7056`) ville gøre.
  - Kopien arver også relationens `kvalifikator`, som i dag.
  - Idempotensen tager rollen med.

Kommer et kald fra fase 1's værktøj igen, må det ikke bryde. Ændringerne ligger i fase 2's DDL-blok.

### 6. Forslagsark og plan (`tools/godser-471/fase2.py`)

**Læsning:**
- Fra en prod-kopi, read-only (`default_transaction_read_only`), som fase 1.
- Rækkerne er person → estate-forhold, hvis citat har en parentes.
- Forhold med en levende ejer springes over og tælles kun. Værktøjet læser aldrig personnavne for levende.
- `kilde_hash` over de læste rækker.
- **Hændelser:** peger en `haendelse` på et forhold, som svarene gør til en ikke-besiddelse, afviser `--flet` planen
  med besked om hvilke (fail-closed, designerens valg). I dag findes ingen; afvisningen sker, hvis det ændrer sig.

**Kortet pr. række:**
- bogens fulde form og den nuværende periode
- foreslået periode og ejerform, med begrundelse (»rent årstal«, »solgt → slutår«)
- **biografisætningen med udgave og side**, hvor den kan findes i `narrative` (kun afdøde; memory: et kort uden posttekst
  og side kan ikke afgøres)

**Afgørelsen:**
- Valgene er radioknapper: periode (forslag / ingen / eget), ejerform (tabellen ovenfor) og »ingen ændring«.
- Rækker uden noget at gøre (importrester, sted, andet navn) står under »Enkle« med »ingen ændring« forvalgt.
- Arket er interaktivt som i fase 1, med filtre (Skal afgøres/Forslag/Enkle/Alle), autosave i localStorage nøglet på
  `kilde_hash`, »Gem svar«/»Kopiér svar« og tastatur.
- Arket skrives uden for repo'et.

**Planen:**
- `--flet` bygger `plan.json` fail-closed: forkert hash, ukendte poster, manglende svar, ugyldig periode og ejerform på
  en ikke-ejer afvises.
- Projektejerens godkendelse hash-bindes (`PLAN_GODKENDT_SHA256` i R-scriptet).

**Tests:** uden database, som `test_forslag.py`. Bl.a. at »bortpantet« aldrig får forvalg som panthaver, at ingen
forespørgsel læser navne, og at JS og Python giver samme resultat, hvis logik deles.

### 7. Kørsel (`R/godser-fase2.R`)

- Samme mønster som `R/godser-fase1.R`: `--db <lokal>`, `--proev-binding` og `--jeg-mener-det`.
- Planen læses og verificeres mod hash.
- Hver række kaldes gennem `red_ret_ejerforhold` i én transaktion, ét ændringssæt pr. række. Derefter nulstilles
  erhvervelsesmåden.
- Kontrol bagefter: antal pr. rolle og ejerform, ejerforhold uden årstal før og efter, 0 relationer hvor rolle ≠ den
  valgte påstand, og ingen hændelse på en ikke-besiddelse.
- En runbook for hel fortryd prøves lokalt, som `docs/runbooks/2026-11-29-godser-fase1-fortryd.md`.

### 8. Apps (web og mobil, paritet)

- **`packages/core`:** én funktion, fx `erBesiddelse(rolle)` (sand for `ejer`), som begge apps bruger til personsidens
  »Besiddelser«, godssidens ejerrække og ejertallet. `paritet.test.ts` (og evt. en ny test) sikrer, at ingen app viser
  en ikke-besiddelse.
- **Web `PersonSide`:** »Besiddelser« viser perioden pr. besiddelse, som mobilen. Har samme person flere perioder på
  samme gods (dedup-nøglen er i dag person + gods, `public.ts:444`), er visningen bygherrens valg, men ingen periode må
  forsvinde lydløst.
- Godssidens ejerrække ændres ellers ikke; den sorterer allerede efter periodens første årstal.
- Appen kræver ingen DDL og virker før og efter datakørslen (filtret er sandt for alle forhold indtil da).
- PR'en får en »mobil:«-linje (følger med her).

### 9. Hvad rammer prod — og i hvilken rækkefølge

Hvert trin kræver sit eget ja:

1. **DDL-blok `godser-fase2`** sidst i `db-migrations.sql`, med opgraderingstest fra prods commit. Prods DB-filer svarer
   til `946be96f`; `git fetch` og diff af DB-filerne igen lige før. Prøven er blokken plus en sentinel-rollback som i
   fase 1. Derefter `apply_migration`, `get_advisors` og RLS som anon.
2. **Merge** af PR'en, efter DDL'en. Appens filter er bagudkompatibelt.
3. **Data:** backup til `~/.private/godser-471/`, derefter `--proev-binding` og så `--jeg-mener-det`.
4. **Dokumentation:** `docs/database-current-state.md` §62 og changelog.

## Overladt til bygherren

- RPC'ens præcise signatur, fejlkoder og labels.
- Hvordan erhvervelsesmåden nulstilles (inden for kriterierne i afsnit 4).
- Arkets layout ud over kravene i afsnit 6, og om `fase2.py` genbruger dele af `forslag.py`.
- Visningen af flere perioder for samme gods på web's personside.
- Hvor biografisætningen findes (søgning i `narrative` efter godsnavnet nær årstallet). Findes den ikke, siger kortet det.

## Designerens valg (projektejeren kan rette dem)

1. Startår skrives »1755–« og slutår »–1643«.
2. Godser, der mister deres eneste ejerforhold, vises med »Ingen ejere registreret« og skjules ikke.
3. Enhver rettelse giver en ny påstand, også når kun ejerformen ændres (afsnit 1).
4. En kopi af et rettet ejerforhold arver tolkningens `uforanderlig` (afsnit 5).
5. Assert'en gælder kun forhold med en afklaret konklusion; andre skriveveje noteres i #529 (afsnit 4).
6. `--flet` afviser en plan, hvor en hændelse peger på en ikke-besiddelse (afsnit 6).
