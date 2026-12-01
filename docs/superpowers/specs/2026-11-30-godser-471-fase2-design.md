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
2. Et godkendt ejerforhold får sin **ejerform** som rolle: `ejer`, `medejer` og `panthaver` er besiddelser; `forpagter`
   og `lejer` er det ikke (forlening afgøres pr. række).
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
- Medejer-/pant-mærke på linjen (rollen gemmes, men vises ikke).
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

- **Ejerformen er rollen** (designerens valg efter review 30/11; erstatter `kvalifikator`-markeringen):
  - Besiddelser: `ejer`, `medejer` og `panthaver`.
  - Ikke-besiddelser: `forpagter` og `lejer`.
  - De nye koder kommer i `vocab` (scheme `rolle`); labels er bygherrens. Så står ejerformen i den valgte påstands
    `vaerdi_tekst` og er kildebundet (invariant 1), og assert'en i afsnit 4 dækker den.
  - `kvalifikator` bruges ikke.
  - Intet håndhæver `relation.rolle` mod `vocab` i dag, så RPC'en hvidlister selv.
- **Ingen rolle `forlenet`.** Den ene række (»andel af Ziesendorf (forlenet 1397)«) får i arket valget »ejer« eller
  »ingen ændring nu«. Embeder og forleninger modelleres i #393.
- **Rettelsen** følger invariant 1 som `red_edit_oplysning` (ny påstand og konklusion), ikke OCR-vejen B12: bogen er
  ikke fejllæst, importen fortolkede forkert. Fravigelsen fra 2026-11-26 (»mønster B12«) står i `decisions.md`.
  - En ny påstand på relationen: `vaerdi_tekst` = rollen, `date_raw` = den nye periodetekst, `uforanderlig = false`.
    `date_min`/`date_max`/`date_qualifier` forbliver NULL.
  - Præcis én citation til den nye påstand: samme `source_id`, `side` og `kvalitet` som den valgte påstands citation,
    og `citat_tekst` = bogens fulde form, kopieret derfra.
  - Konklusionen re-peges på den nye påstand (`afklaret`, `blaastemplet_af` fx »Redaktør (godsoprydning fase 2)«).
  - Relationens projektion opdateres i samme transaktion: `rolle` og `periode_raw` (= `date_raw`).
  - Den importerede påstand og dens citation røres ikke.
  - Enhver rettelse giver en ny påstand.
- **Kun tekst, ingen strukturerede datoer** (designerens valg efter review). Rettelsen skriver kun `periode_raw` og
  `date_raw`. `start_*`/`end_*`/`period_type` og påstandens `date_min`/`date_max` forbliver NULL, som på alle 795 i dag.
  - Appen læser kun teksten (`aarSpaend`).
  - Et enkelt årstal (»1728«) bliver ikke til en lukket periode 1728–1728. Det ville være et gæt, der ligner bogens tal.
  - De strukturerede felter udfyldes senere med en egentlig periode-parser, ikke her.
- **Periodens tekstform:**
  - et rent årstal eller spænd står som i bogen (»1712–38«)
  - et startår skrives »1755–«, et slutår »–1643«
  - »Aakær og Dybvad (1802 Medejer, 1816-1836 Eneejer)« er én undtagelse besluttet af projektejeren 2026-11-30: ét
    forhold, `ejer`, »1802–1836«. Arket foreslår netop det for den række.
  - Et slutår sorteres som et startår af `aarSpaend`. Det accepteres: rækkefølgen er stadig kronologisk på det eneste
    kendte år.

### 2. Årsreglen (godkendt 2026-11-30, skærpet efter review)

| Parentes | Periode | Forvalg i arket |
|---|---|---|
| kun årstal/spænd (»1728«, »1673–84«, »-1699«, »til 1780«) | som bogen | ja |
| »købt/arvet/tiltraadt/tilskødet/erhvervet <år>«, »fra/siden <år>« | »<år>–« | ja, når der er præcis ét sådant led, intet andet årstal og ingen modpart |
| »solgt/afhændet/afstaaet <år>« | »–<år>« | ja, på samme betingelse |
| præcis ét start- og ét slutled (»tilskødet 1660, solgt 1672 til …«) | »1660–1672« | ja, uden modpart ved startleddet |
| andre årstal (»udskilt 1909 af …«, »bygget af ham 1688«, »nævnt 1472«, »boede der 1443«) | ingen | nej |
| intet årstal | uændret | — |

**Stopklodser (intet forvalg, rækken står under »Du skal vælge«):**
- Modpart: leddet har »til«, »af« eller »fra« plus et navn eller en slægtsbetegnelse, fx »solgt til ham 1643« eller
  »købt af Broderen 1755«. Retningen kan være vendt.
- »fra <år> <Navn>« (»fra 1741 Christianssæde«) er et navneskift, ikke en periode.
- Tal med tusindtalspunktum eller efterfulgt af en møntenhed (»11.333 Rdlr.«) er ikke årstal.
- Et citat med mere end én parentes.

Har ejerforholdet allerede en periode i `periode_raw` (de 8 fra 2018-20), foreslås ingen ændring af perioden.

### 3. Ejerformen

| Bogens ord | Forslag | Forvalg |
|---|---|---|
| »bortpantet«, »pantsat«, »udlagt« | `ejer` (personen pantsatte) | nej — kortet siger det udtrykkeligt |
| »i Pant«, »pant fra«, »panthaver«, »havde i Pant«, »pantegods« | `panthaver` | nej |
| »i Pant, sammen med Hr. Claus« | `panthaver` (medpanthaver, ikke medejer) | nej |
| »medejer«, »halvpart«, »andel af« | `medejer` | nej |
| »forpagtet <år>« | `forpagter` | nej (kan betyde, at ejeren forpagtede godset ud) |
| »til leje« | `lejer` | nej |
| »forlenet <år>« | `ejer` eller »ingen ændring nu« | nej |
| andet | uændret `ejer` | — |

Ejerformen afgøres aldrig automatisk.

### 4. `red_ret_ejerforhold` (ny RPC)

- **Signatur:** fx `red_ret_ejerforhold(p_relation_id bigint, p_rolle text, p_periode_raw text) RETURNS bigint` (id på
  den nye påstand). Den præcise form er bygherrens.
- **Protokol som fase 1's estate-RPC'er:**
  - `current_rolle() = 'redaktion'`
  - fortryd/slet-låsen taget delt
  - **låserækkefølgen:** godset `FOR SHARE` før relationen, ligesom fase 1. `UPDATE relation` udløser
    `trg_estate_relation_vagt`, som låser godset, og `red_sammenlaeg_estate` låser godset før relationen; en anden
    rækkefølge kan deadlocke.
  - relationen læses, låses og læses igen; en samtidig ændring giver `40001`
  - kun person → estate, ikke et `ikke_gods`-gods, og nuværende og ny rolle i {`ejer`, `medejer`, `panthaver`,
    `forpagter`, `lejer`}
  - perioden er tom eller indeholder et årstal; et startår efter slutåret afvises før ændringssættet
  - en uændret rolle og periode afvises (`…_UAENDRET`, som `red_set_levende`)
  - et eget ændringssæt pr. kald, som `red_fortryd_change_set` kan fortryde
- **Forudsætning:** relationen har en afklaret konklusion, der vælger en påstand med præcis én citation. Ellers
  afvises kaldet. Det generaliserer fase 1's krav om »præcis én påstand«.
- **Assert i `db-verify.sql`:** for hver relation person → estate med en afklaret konklusion er relationens rolle lig
  den valgte påstands `vaerdi_tekst`, og `periode_raw` er lig dens `date_raw`.
  - Andre skriveveje, der kan bryde overensstemmelsen, lukkes ikke i fase 2 og noteres i #529:
    - `red_tilfoej_relation`/`red_relation` opretter forhold uden påstand og tager enhver rolletekst.
    - `red_set_konklusion`/`red_edit_oplysning`/`red_slet_oplysning` på relationspåstande; redaktionsfladen viser i dag
      kun fakta-påstande.
- **Grants:** kun `authenticated` (red_*-allow-listen). Husk de tre lister: `db-rls.sql`, `db-verify.sql` og
  `db-migrations.sql`'s ACL-blok med `to_regprocedure(...)`, fordi funktionen defineres sidst. Ingen anon-grant.
- **Erhvervelsesmåden** er en relationskolonne, ikke en påstand.
  - Den nulstilles i **ét samlet ændringssæt, der køres FØR rækkernes ændringssæt** (fortryd sammenligner hele
    relationsrækken; `relation` har ingen skip-kolonner, `schema.sql:10307`). Ellers kan et enkelt rækkesæt ikke
    fortrydes uden `force`.
  - Om det sker via en egen lille `red_*`-funktion eller på anden vis, er bygherrens valg. Kriteriet er, at ingen
    ny klientkaldbar funktion åbner for mere end redaktionen.

### 5. Fase 1-funktionerne og de nye roller

Disse kender i dag kun `ejer`:

- `red_flyt_estate_relation` (`schema.sql:6821`)
- `red_sammenlaeg_estate` (`:6922-6926` `ESTATE_HAR_ANDRE_KOBLINGER`, og `:6944`, der tæller alt andet end `ejer`
  som `afbildet` i returnøglerne)
- `red_kopier_ejerforhold` (`:6995`, og kravet om præcis én påstand ved `:7020`)
- `red_saet_estate` (citat ved omdøbning kun for `ejer`, `:6796`)
- `tools/godser-471/forslag.py:80/109/148` og `R/godser-fase1.R:311/340`

Skal udvides:

- Flyt og sammenlæg håndterer de fem roller som `ejer`, og sammenlæggets returnøgler tæller dem rigtigt.
- Omdøbning sætter citat på alle fem.
- Kopiering må kopiere et rettet forhold af alle fem roller.
  - Kravet bliver »den valgte påstand har præcis én citation«.
  - Kopien bærer kun den valgte påstand og arver dens `uforanderlig`. Det hardkodede `true` (`:7057`) ville gøre en
    redaktørtolkning til et »uforanderligt kildeudsagn«.
  - Idempotensen tager rollen med.
- Fase 1-værktøjerne (`forslag.py`, `R/godser-fase1.R`) opdateres, så deres kontroller ikke fejler ved en genkørsel.

Kommer et kald fra fase 1's værktøj igen, må det ikke bryde. Ændringerne ligger i fase 2's DDL-blok.

### 6. Forslagsark og plan (`tools/godser-471/fase2.py`)

**Læsning:**
- Fra en prod-kopi, read-only (`default_transaction_read_only`), som fase 1.
- Rækkerne er person → estate-forhold, hvis citat har en parentes, **undtagen godser med `slags = 'ikke_gods'`** (#393).
- `kilde_hash` over de læste rækker.

**Persondata, fail-closed:** et forhold springes over og tælles kun, hvis personen ikke klart kan vises. Det gælder
`levende IS NOT FALSE` (også NULL), `privat`, og at personens `samme_som`-gruppe er skjult (`person_gruppe_skjult`,
`schema.sql:7142`). `forslag.py:148` filtrerer kun på `levende` og er fail-open ved NULL; fase 2 må ikke arve det.
Værktøjet læser aldrig personnavne for skjulte personer.

**Hændelser:** peger en `haendelse` på et forhold, som svarene gør til en ikke-besiddelse, afviser `--flet` planen med
besked om hvilke (fail-closed). I dag findes ingen.

**Kortet pr. række:**
- bogens fulde form og den nuværende periode
- foreslået periode og rolle med begrundelse (»rent årstal«, »solgt → slutår«, »modpart — vælg selv«)
- **biografisætningen med udgave og side.** Den hentes kun fra *personens egne* publicerede narrativer: personens
  `samme_som`-gruppe, ikke-privat, gruppen ikke skjult. Der søges aldrig bredt i `narrative`, for prod har kladder om
  levende. Findes sætningen ikke, siger kortet det.

**Afgørelsen:**
- Radioknapper for periode (forslag / ingen / eget), rolle (tabellen i afsnit 3) og »ingen ændring«.
- Rækker uden noget at gøre (importrester, sted, andet navn) står under »Enkle« med »ingen ændring« forvalgt.
- Arket er interaktivt som i fase 1: filtre (Skal afgøres/Forslag/Enkle/Alle), autosave i localStorage nøglet på
  `kilde_hash`, »Gem svar«/»Kopiér svar« og tastatur. Det skrives uden for repo'et.

**Planen:**
- `--flet` bygger `plan.json` fail-closed: forkert hash, ukendte poster, manglende svar, ugyldig periode eller rolle,
  og start efter slut afvises.
- Planen indeholder kun tekst (rolle, periode); RPC'en validerer igen.
- Projektejerens godkendelse hash-bindes (`PLAN_GODKENDT_SHA256` i R-scriptet).

**Tests:** uden database, som `test_forslag.py`. De skal bl.a. vise:
- »bortpantet« får aldrig forvalg som panthaver
- modpart, »fra 1741 Christianssæde« og »11.333 Rdlr.« giver intet forvalg
- ingen forespørgsel læser navne
- JS og Python giver samme resultat, hvis logik deles

### 7. Kørsel (`R/godser-fase2.R`)

- Samme mønster som `R/godser-fase1.R`: `--db <lokal>`, `--proev-binding` og `--jeg-mener-det`.
- Planen læses og verificeres mod hash.
- Rækkefølge i én transaktion:
  1. erhvervelsesmåden nulstilles i ét ændringssæt
  2. hver række kaldes gennem `red_ret_ejerforhold`, ét ændringssæt pr. række (`app.change_set_id` nulstilles mellem
     kaldene, som fase 1)
- Kontrol bagefter:
  - antal pr. rolle
  - ejerforhold uden årstal før og efter
  - 0 relationer, hvor rollen ≠ den valgte påstand
  - ingen hændelse på en ikke-besiddelse
  - antal nye synlige dobbeltlinjer (afsnit 8)
- **Fortrydelse:**
  - En runbook for hel fortryd prøves lokalt, som `docs/runbooks/2026-11-29-godser-fase1-fortryd.md`: rækkesættene
    baglæns, derefter erhvervelsesmåde-sættet.
  - Fase 1's runbook får en note: fase 2 skal fortrydes først.

### 8. Apps (web og mobil, paritet)

- **`packages/core`:** én funktion, fx `erBesiddelse(rolle)` (sand for `ejer`, `medejer`, `panthaver`). Begge apps bruger
  den til personsidens »Besiddelser«, godssidens ejerrække og ejertallet, og godsopslagene skifter fra
  `.eq('rolle','ejer')` til de tre roller.
  - Også `forside/kilder.ts:173` (nævnt-grundlaget), som i dag er ufiltreret, tages med.
  - `paritet.test.ts` ser kun databasekald, så en egen test viser, at begge apps bruger `erBesiddelse`.
- **Web `PersonSide`:** »Besiddelser« viser perioden pr. besiddelse, som mobilen. Mobilens `godserTilVisning`
  (`mobile/src/data/personGodser.ts`) flyttes til `@daa/core`, så web og mobil viser perioderne ens. Ingen periode må
  forsvinde lydløst, når samme person har flere perioder på samme gods (`public.ts:444` nøgler i dag på person + gods).
- **Dobbeltlinjer på godssiden:** `byggEjerraekke` skjuler i dag 1939's tomme linje, når samme ejer har årstal fra
  2018-20 (`ejerraekke.ts:52-56`). Når 1939 får »1712–38« ved siden af 2018-20's »1712-1738«, giver nøglen to linjer.
  - `periodeNoegle` udvider derfor 2-cifrede slutår (»1712–38« ≡ »1712-1738«).
  - Kørslens kontrol måler de dobbeltlinjer, der stadig kommer, før merge.
- Appen kræver ingen DDL og virker før og efter datakørslen.
- PR'en får en »mobil:«-linje (følger med her).

### 9. Test og CI

- **Fase 1's upgradetest pensioneres** (`tests/ikke-i-ci.txt`, som ved review 37-blokkene). `ci.yml:758` kører
  `test-godser-fase1-upgrade.sh`, som kræver, at fase 1-blokken står sidst. Den erstattes af
  `tests/sql/test-godser-fase2-upgrade.sh` med base = prods commit for DB-filerne (`946be96f` i dag; tjek igen lige før).
- **`tests/sql/test-godser-fase1.sql`** opdateres. Den kræver i dag, at `forpagter` afvises af flyt, sammenlæg og kopi
  (`:449`, `:640`, `:924`), og at kopi afviser to påstande (fra `:917`). Begge dele ændres bevidst; testen skal vise den
  nye regel.
- En ny `tests/sql/test-godser-fase2.sql` dækker:
  - RPC'ens protokol og afvisninger
  - fortrydelse pr. række og samlet, i den rigtige rækkefølge
  - assert'en
  - kopi af et rettet forhold
- Kør hele CI-jobbet lokalt, ikke kun egne testfiler.

### 10. Hvad rammer prod — og i hvilken rækkefølge

Hvert trin kræver sit eget ja:

1. **DDL-blok `godser-fase2`** sidst i `db-migrations.sql`, med opgraderingstest fra prods commit. `git fetch` og diff
   af DB-filerne lige før. Prøven er blokken plus en sentinel-rollback som i fase 1. Derefter `apply_migration`,
   `get_advisors` og RLS som anon. PR-titlen mærkes »[MERGE IKKE – prod-DDL først]«.
2. **Merge** af PR'en, efter DDL'en. Appens filter er bagudkompatibelt.
3. **Data:** backup til `~/.private/godser-471/`, derefter `--proev-binding` og så `--jeg-mener-det`.
4. **Dokumentation:** `docs/database-current-state.md` §64 og changelog.

## Overladt til bygherren

- RPC'ens præcise signatur, fejlkoder og labels.
- Hvordan erhvervelsesmåden nulstilles (inden for kriterierne i afsnit 4).
- Arkets layout ud over kravene i afsnit 6, og om `fase2.py` genbruger dele af `forslag.py`.
- Hvordan biografisætningen findes inden for personens egne narrativer.

## Designerens valg (projektejeren kan rette dem)

1. Ejerformen er rollen (`medejer`, `panthaver`), ikke en markering i `kvalifikator`. Den bliver dermed kildebundet.
2. Ingen rolle `forlenet`; den ene række afgøres som `ejer` eller »ingen ændring nu«.
3. Kun periodetekst; ingen strukturerede datoer. Et enkelt år bliver ikke til en lukket periode.
4. Startår skrives »1755–« og slutår »–1643«.
5. Godser, der mister deres eneste besiddelse, viser »Ingen ejere registreret« og skjules ikke.
6. Enhver rettelse giver en ny påstand. En kopi af et rettet forhold arver tolkningens `uforanderlig`.
7. Assert'en gælder kun forhold med en afklaret konklusion; andre skriveveje noteres i #529.
8. `--flet` afviser en plan, hvor en hændelse peger på en ikke-besiddelse.
9. Erhvervelsesmåden nulstilles før rækkerne, og fase 2 fortrydes før fase 1.
