# Bardenfleth C: importværktøjerne til en ældre udgave

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Trin med afkrydsning.

**Goal:** En flok-stamtavle kan køres gennem hele 7b's kæde (S0-S8) på en lokal base med databaseudkastet, først med opdigtede poster.

**Architecture:** Kæden, driveren og formaterne er 7b's. Alt nyt vælges i profildata; uden valget er hvert artefakt byte for byte det samme.
Flokformens læsning ligger i egne moduler, og de fælles filer får kun det sted, hvor formen vælges.

**Tech Stack:** Python 3.11 (standardbibliotek), PostgreSQL 17, R til skriverne.

**Spec:** `docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md` (afsnit 4 og kolonnen »Følger med i Python« i afsnit 5).

## Global Constraints

- Arbejdet ligger på en egen gren oven på en kopi af PR #872 (projektejerens ja 2026-12-24). 7b-sessionens gren og import røres ikke, og intet
  merges uden et særskilt ja. Ændres #872, hentes den ind igen.
- Koden nævner hverken slægt eller udgave. Formen hedder `flok`, sprogformen `klassisk`.
- Grenen lever i sin egen worktree og kommer ikke i main, før 7b er kørt: `reimport_profile.py` og `build_import_manifest.py` er med i 7b's
  kode-hash, så en ændring på main får 7b's runner til at afvise sit eget manifest. Faktaudtrækket køres fra klargøringsgrenen og påvirkes ikke.
- 7b's bytes: ingen ny standardværdi skrives ind i en profil, et manifest eller en eksport. En ny nøgle findes kun, når profilen har valgt den.
  `KORT_VALG`, `OPERATIONSKLASSE` og trinlisten udvides kun gennem valget, og en gammel henvisning får aldrig `form`.
- Trinnenes filnavne er nummererede (`f"{nr:02d}-{navn}.json"`). Et nyt trin får derfor et fast navn uden for rækken og må ikke flytte de andre.
- Alle tests bruger opdigtede poster. De 6 poster, der kan handle om nulevende, vises kun som antal og postnøgle.
- Kædemappen for en kilde med mulige nulevende rummer håndens tekst (`runner_output`, godkendelsens payload, `sidste-fejl.txt`, kortfiler). Den
  ligger under `work_1948_bardenfleth/kaede/`, 0700, og læses aldrig af en model; status hentes kun gennem driverens tal.
- 7b's tests skal være grønne uden ændret facit. Nye tal får egne tests.
- Ingen kommando må kunne nå prod: baser oprettes i egne engangsklynger, og arvede `PG*` fjernes.

## Review Focus

1. En post får forkert forælder eller mor, og intet stopper (flok i en anden linje, dublet `4a`/`4b`, barn uden overskrift).
2. En nulevende person når kort, log eller den fælles forslagsfil som tekst.
3. Kortets svar og databasens grundlag er uenige om dødsreglens version, så sha'en aldrig passer.
4. En godkendt »samme person« bliver ikke skrevet, og importen ser alligevel færdig ud.
5. Et profilvalg mangler på én af de profiler, der skal have det, og den gamle regel bruges uden varsel.

---

### Opgave 1: Gren, profiler og validator

**Files:** Modify `scripts/reimport_profile.py` (287-296, 398, 455, 493, 522), `scripts/prepare_import_chain.py` (255-266); Test `test_reimport_profile.py`

**Produces:** Profilen kan bære det, udkastets `validate_reimport_writer_config` tillader, med samme regler som serveren. Opdelingens form vælges i
`prepare_import_chain`; `segment.py` røres ikke, for den er med i udtrækkets kode-hash.

- [ ] Ny worktree, gren `feat/klassisk-importvaerktoejer`; flet klargøringsgrenen og #872 ind, og kør begge siders tests før første ændring.
- [ ] `writer_config` får valgfri `doedsregel_version` (kun `2`, kræver `doedsgraense` og `uafklarede_forslag` eller `forslag_ophav`), `kan_leve`,
  `uafklarede_forslag`, `mor_af_overskrift` (kun `true`) og `forslag_ophav` (kun serverens værdi). Hver ugyldig kombination i SQL-testens gruppe
  `profil` har en Python-række med samme udfald.
- [ ] `rendition_kind = "ocr_text"` kræver `kilde_sha256` for den korrekturlæste tekst og sider, og afviser PDF-felterne. `pdf_text_layer` er uændret.
- [ ] `--fortolkningsprofil` slår op med `claude_profil.load_profile`, når id'et står i `extraction-profiles-claude.json`; klausulreglerne kommer fra
  `klausulregler-klassisk.json`.
- [ ] Facit for »uændret«: 7b's profiler og manifester bygget før og efter er byte-ens.

### Opgave 2: Rækken i `relation_persona_profile`

**Files:** Create `tools/ny-udgave/opret-relationsprofil.sql`; Modify `udvaelg_familie.sql`, `build_import_manifest.py`; Test i gruppen `vielsesform`

**Produces:** Kildens `vielsesform` findes ét sted, databasen. Udvælgerne giver den videre, og Python læser den derfra, aldrig fra en profilfil
(den har ingen nøgle i serverens lukkede liste).

- [ ] Scriptet opretter rækken én gang, kan køres igen og afviser et andet indhold, som `opret-kilde.sql`.
- [ ] Udvælgeren giver `vielsesform` og `overskrift` med, kun når formen er `klassisk`.

### Opgave 3: Forhåndsvisningen for flokformen (S4)

`flok_s4.py` er bygget (klargøringsgrenen). Her kobles den på.

**Files:** Modify `prepare_import_chain.build_preview`, `krydstjek_placering.py`

- [ ] Er opdelingens form `flok`, kaldes `flok_s4.build_preview`; ellers den nuværende. Placeringerne er enige med opdelerens adresse.

### Opgave 4: Dødsregel 2, »kan leve« og kortet uden bogtekst

**Files:** Modify `build_import_manifest.py` (`_doedsgrundlag_ens` 1475-1480, `tillaeg_dispositioner` 1737, kortet 1581, 562, 1210, 1242, 1265),
`udvaelg_godkendelse.sql`, `udvaelg_person_from_persona.sql`, `udvaelg_spouse_create.sql` (31), `udvaelg_tillaeg.sql` (76), `run_import_chain.KORT_VALG`,
`kandidatgate.py` (49), `kort_ark.py`/`.html`

- [ ] `klassiske_regler.doedsgrundlag_v2` bruges, når profilen har valgt version 2, for hovedpersoner **og** ægtefæller, også i tillægget. Rækkerne i
  `tests/fixtures/doedsregel-v2.json` læses allerede af begge sider.
- [ ] Udvælgerne giver fødselsår og bekræftet dødsfaktum med fra `private.doedsgrundlag_for_persona`; Python regner ikke selv, hvem der er bekræftet.
- [ ] Kortet får svaret `kan_leve` kun med profilvalget. »Nej« er stadig »opret ikke«. Uden valget er arket byte for byte det samme.
- [ ] Ny kortform for poster på listen over udelukkede: kun postnøgle og side, ingen tekst, og ingen fejl, fordi teksten mangler. Kæden får listen som
  argument, og en post på den kan aldrig få et almindeligt kort. Test: en opdigtet posts navn, år og sted findes hverken i ark, kortfil, konsol eller log.
- [ ] Et kort, hvis ægtefællestykke eller ægteskabsoverskrift nævner en mulig nulevende, følger samme form.

### Opgave 5: Forslag fra to profiler, krydstjek og et menneskes læsning

**Files:** Modify `build_import_proposal_manifest.py`, `prepare_import_chain.py` (`s3_profile_files` 112-118, `freeze_s3` 186 og 195-196),
`run_import_chain.py` (`S3_PROFILER` 127, `_registrerede_s3_profiler` 562-594, `_s3_replay` 597-636)

- [ ] Med `uafklarede_forslag` får hver fødsels-, døds- og begravelsesoplysning `uafklaret` true/false fra `livskrydstjek`; mangler svaret, stopper byggeren.
- [ ] S3 kan have to forslagsprofiler for personposter: modellens og håndens. Alle fem steder ovenfor kender begge, og 7b's ene profil giver samme
  bytes som før. Hver post hører til præcis én; de udelukkede kun til håndens.
- [ ] Kravet `valgregel == "to-terra-sol"` gælder modellens profil; håndens har `forslag_ophav`.
- [ ] Konsol og fejl viser aldrig håndens tekst.

### Opgave 6: Vielser, mor pr. barn og konfidens

**Files:** Modify `build_import_manifest.py`, `udvaelg_familie.sql`, `udvaelg_godkendelse.sql`

- [ ] `klassiske_regler` (tvillingerne, med fælles eksempler) kaldes med sen import, når udvælgeren siger `klassisk`: tælling, bogens nummer, overskrift, mor.
- [ ] Navnereglen `relation_persona_klassisk` vælges af samme felt; »ukendt« giver et kort, aldrig et gæt.
- [ ] Barnets overskrift følger med eksporten, kun ved valget.
- [ ] Dispositionen for en vielses konfidens (`sandsynlig`/`formodet`) kan komme fra afgørelsespakken.

### Opgave 7: Børnehenvisning til en flok og erklærede par

**Files:** Modify `foraeldre_par_eksport.sql`, `foraeldre_par.py` (94, 139), `byg_godkendelse_input.py`

- [ ] Med flokformen er børnene alle poster i den nævnte flok i næste slægtled i samme linje, også når henvisningen ingen numre har (linje 94 kasserer den
  i dag). Navnesporet er slået fra. `ref` er udkastets form med `"form":"flok"` og `count: null`. `_ref_gyldig` tåler den allerede og røres ikke.
- [ ] »?« giver `formodet` med flokformen (i dag `sandsynlig`). En flok uden forælder, eller med to, er et kort.
- [ ] Et erklæret par i afgørelsespakken nævner barn, forælder, konfidens og 1-20 klausuler hos forælderen, som serveren kræver
  (`schema.sql:35182`, `35489-35494`). Par på tværs af linjer er tilladt, når de er erklæret; reglen søger stadig kun i egen linje.
- [ ] Facit: forældrene er de samme som `segment_flok`'s egne.

### Opgave 8: Samme person

**Files:** Modify `build_import_manifest.py` (1838-1936: `TILLADTE_TAELLINGER`, `OPERATIONSKLASSE`, `NOEGLEKONTRAKT`, `_element_id`), `run_import_chain.py`
(1111, 1271), `kort_ark.py`, `apply_reimport_helpers.R` (134-170, 296-333, 340-346, 416, 532-541); Create `udvaelg_samme_som.sql`

- [ ] Trinnet ligger efter `s7a-aegtefaelle` og før `daekning`, for dækningen stopper ved et hul. Dets filer hedder `90-samme-som.*`, og trinnet findes kun,
  når pakken har en disposition af arten.
- [ ] Dispositionen `samme_person` kommer fra afgørelsespakken (`post` eller `person`) eller kortsvaret »ny række, samme person«. Byggeren afviser en kæde
  med samme regel som serveren og siger, at begge skal pege på den sidste.
- [ ] R-skriveren kender operationen. Genkørsel er en genafspilning, og `findes` (redaktionen har selv forbundet dem) er et gyldigt svar.
- [ ] En godkendt forbindelse, der ikke er skrevet, stopper kæden (dækningen).

### Opgave 9: Hele kæden med en opdigtet bog

**Files:** Create `tests/sql/test-ny-udgave-kaede.py`; Modify `tools/ny-udgave/proev_udkast.py`

- [x] En opdigtet flok-stamtavle med linje, ældre følge, dublet, to ægteskaber, en levende, delte ord og en person i to poster går fra korrekturlæst tekst
  til `red_import_skrevet` gennem den rigtige driver på en base med udkastet. Driveren har ingen aktivering, skjul eller fortryd; de prøves med
  SQL-fixturerne (`ak_overgang`, `fo_fortryd`).
- [x] Facit er personer, familier, børn pr. mor, placeringer og forbindelser, skrevet i hånden.
- [x] Specens to tjek i afsnit 7 er scripts, som prøven kører, og som falder på en bevidst fejl: navnetællingen af de udelukkede i alle tekster før
  aktivering, og RLS set som gæst og som medlem efter aktivering.
- [x] 7b's egen kæde er grøn på samme base, før og efter (`proev_udkast.py --fuld`: 322 tests, 0 fejl, 2026-12-25).

### Opgave 10: Prøveimport af bogen på en lokal kopi

**Skal være klar, før prøveimporten kan gå hele vejen (fundet 25/12):**

- [x] Importens 13 profiler til bogen: `flok_profiler.py` og `references/udgaver/daa-1948-bardenfleth.json`. Kædeprøven bruger samme kode (filerne er byte-ens med før).
  Bogen er kørt gennem forberedelsens fase 1 uden database: 95 poster, 39 overskrifter, og 90 af 90 tekster og klausulsæt er ens med udtrækkets input.
- [ ] De 6 poster i hånden: `work_1948_bardenfleth/haandark.html` udfyldes af projektejeren i Safari. Uden svarfilen kan S3 ikke skrives. Svarene er bundet til teksten og
  gælder også, når kilden får sit endelige id.
- [x] Et kørselsprogram til de rigtige filer: `tools/ny-udgave/proeveimport.py --base <kopi> --opsaetning work_1948_bardenfleth/opsaetning.json`, med `PGHOST` = mappen med den lokale
  socket. Kun antal og koder på skærmen, alt andet i `kaede/`. Den stopper ved håndarket og ved kort, og samme kommando fortsætter. Den holder også antal ægtefæller op mod antal vielser.
- [ ] En ny kopi af prod efter 7b's import. Kopier tages fra projektejerens backup, som ingen agent må åbne; aftal, hvem der gendanner den.
- [x] Forældre og ægteskaber holdes op mod bogens opdeling, uden om kæden (7b's fund 25/12: overskrifterne over søskendeflokkene blev ikke læst, og 15 personer manglede
  forældre). Bogen har 39 overskrifter: 17 flokke, 13 slægtled, 6 ægteskaber og 3 linjer. 93 børn skal have en forælder (86 af opdelingen og 7 erklærede). 21 børn af 5 forældre har en
  ægteskabsoverskrift, og kun `BF-B.7.I-9` har børn i to ægteskaber. `proeveimport.py` stopper, hvis et barn mangler sin forælder, eller hvis to ægteskaber er blandet.
- [x] Målt 26/12: 0,27 s med `SET LOCAL enable_nestloop=off`, som `rygrad_daekning.sql` og `rygrad_skrevet.sql` har; 58-219 s uden. Kald den aldrig uden linjen. Mål `private.import_daekning` på prøvekopien med `EXPLAIN (ANALYZE, BUFFERS)`, før importstart foreslås (7b's råd 25/12: prods `statement_timeout` er 2 min., og en testgruppe tog
  52-196 s på en belastet maskine). Notér også det langsomste skrivetrin og den tidsgrænse, hvert trin kører med.
- [ ] Forventet uden den anden forælder efter prøveimporten: 19 børn uden D10 (de 7 erklærede par; 10 børn af `BF-B.6.I-4b`, 1 af `BF-B.8.II-1` og `BF-B.8.III-1`, hvis anden forælder
  ikke har et brugbart navn). Med D10 falder de 10 og `BF-B.8.III-1` væk. En parkeret vielse giver aldrig en forkert mor: overskriften kræver både nummer og efternavn, og ingen børn
  uden overskrift har en forælder med flere ægteskaber (Ahlefeldts fund 25/12 i `private.foraelder_vielser`).
- [x] Programmet kontrollerer også, at de 21 børn står hos den mor, overskriften nævner (på efternavnet). Hos 7b blev overskrifterne læst, men familietrinnet brugte dem ikke; her retter
  udkastet reglen (`mor_af_overskrift`). Alle 22 »Børn:«-henvisninger inde i posterne peger på en læst flok.
- [x] Første skridt på kopien: md5 af pinlistens 19 funktioner mod kolonnen »Før« (gøres af `proeveimport.py`). Udkastet er kun prøvet på en base bygget af `schema.sql`, mens prod er bygget af migrationer.
  En afvigelse stopper.
- Identitetskort på en kopi af prod kan vise basens egne personer. En agent må kun se antallet, så dem svarer projektejeren på.

Først når 7b er kørt i prod. Rækkefølge, vagter og stop følger 7b's prøvekopi. Kun antal og fejlkoder vises. De to tjek fra opgave 9 køres mod kopien.
Udtrækkets svar bruges igen: manifestet bygges om med den endelige kode og det endelige kilde-id (`genbind_svar.py`), og kørslen skal give nul modelkald.
Positivlisten bygges **ikke** igen: den låste liste hører til de gemte svar. Reglerne er strammet siden, så en ny bygning stopper ved fire poster, som skal afgøres på ny:
BF-B.1.0-U (`boern_uden_vielse`), BF-B.5.0-1 og BF-B.7.III-3 (`kun_doedskors`; født 1772 og 1861) og BF-B.8.II-1 (ægtefælle født 1888). Ingen af dem kan leve i dag, og alle 90 tekster er uændrede.
Relationsudtrækket (`relation_persona_extract_v3.py`) skal have `--profile` med kildens relationsprofil; ellers stopper byggeren med `RELPERS_PROFIL_AFVIGER`.
**Alle** vielser, relationsudtrækket parkerer, uanset grunden, får en `aegteskab`-disposition i afgørelsespakken før hovedgodkendelsen; ellers står de som huller i
dækningen. Brug listen fra relationsudtrækket, ikke navnereglen på det tidspunkt: `principal_ok` er da falsk for alle vielser. I 1948 er det 9 af 56:
to `navn_uklart` (BF-A.4.I-1, BF-B.8.II-1) og syv `titel_i_navn`, hvor titlen står inde i navnet (»Else Baronesse Prøve«): BF-A.3.I-5, BF-B.6.I-1, BF-B.6.I-4b, BF-B.6.I-5,
BF-B.7.I-5, BF-B.7.I-9 (første vielse) og BF-B.8.II-2. Grunden er `ikke_oprettet`; `nn` og `uden_navn` ville sige, at bogen intet navn har.
Kendt grænse (decisions 2026-12-25): importen opretter ingen med en titel som navn, og navnet uden titlen er ikke ét sammenhængende stykke tekst. De ni ægtefæller
oprettes i Redaktionen bagefter, og deres børn står med én forælder indtil da. Gøres det inden for de 14 dage, kan importen ikke længere fortrydes. `name_override` bruges
ikke: det ville give et halvt navn.
**BF-B.1.0-U** har børn, men intet vielsesord i teksten. Dækningskontrollen tæller 0 vielser og siger intet, hvis vielsen mangler. Efter prøveimporten slås den derfor op for
sig: ægtefællen findes, og vielsen er `sandsynlig` (D9). `vielser_klassisk.py` melder posten i `boern_uden_vielse`; den er den eneste.
Efter prøveimporten ses en lokal liste igennem over alle, der regnes for døde alene på fødselsår eller `vielse_senest`, og børn uden den anden
forælder, når personen står i to poster. Kendt rest: intet værn mod at erklære et barn og dets forælder som samme person; det kræver et forkert svar.
Dækningskontrollen alene beviser ikke, at alt er med (decisions 2026-12-25). Resultatet holdes derfor op mod tal, der ikke kommer fra importen: opdelingens
poster, floknumre og børnetal, `vielser_klassisk.py`s vielser og ægtefæller (55 med vielsesord hos de 89 poster og BF-B.1.0-U, i alt 56), og de ni parkerede vielser. En forskel forklares, før importen kan foreslås til prod.
**Identitetsportens tærskel er `rygrad.klynge.sikker = "1"` i bogens rygradsprofil** (7b har `"0.7"`). Med 0,7 er ens navn og ét fælles årstal nok. En ægtefælle, der
ligner en af importens egne personer, bliver da slået sammen med vedkommende uden et kort (`samme_klynge`, led B). Med `"1"` skal navn, fødselsår, dødsår og køn alle
passe; resten er kort. Efter prøveimporten tælles grupper med flere medlemmer og udfaldet `ny_person` eller `samme_klynge` i begge led, og hver af dem læses efter i bogen.
**Ingen regel kan alene bevise, at et ord med stort er et sted og ikke et forbehold.** Før prod ser projektejeren derfor listen over alle, der regnes for døde uden en sikker
dødsdato, med hele posten ordret. Øverst står dem, hvor teksten har et tvivlsord, en ukendt parentes eller en anden person foran årstallet, derefter de yngste. En person med et
bekræftet dødsår, men et usikkert fødselsår, er også med. Godkendelsen bindes til listens sha256; ændres teksten, reglen eller listen, skal den ses igen. Ved en ny bog ses den tilsvarende liste, **før** positivlisten til modellen låses.
Listen søger tvivlsord og ukendte parenteser i **hele** posten, også efter vielsen og børnene, og sætter dem øverst, hvor databasens og Pythons regel er uenige. Den endelige liste
laves af prøveimportens egne afgørelser (`private.doedsgrundlag_for_persona`), ikke af en efterligning.

**Kendte rester i dødsreglen** (uafhængig kontrol 25/12; listen skal fange dem): databasen ser kun vielsens egen klausul, så et forbehold i næste sætning (»f. 1905. Fødselsaaret er
usikkert.«) tæller kun i Python; et forbehold efter »Børn:« eller i næste ægteskab tæller ingen steder; et ukendt ord med stort kan ligne et sted; og et dødskors efter en anden, der er
nævnt uden slægtsord (»opdraget hos Per Digt † 1901«), kan ligne personens eget. Fjerde kontrol (25/12) gav fire rettelser: et »født« tæller som »f.«, og et sent »født« gør
et tidligt »f.« usikkert; forkortede slægtsord (»D. af«, »skilt fra«) er en anden person; flere former for børnelinjen meldes; og »Else Cathr. v. Prøve« parkeres. Bogens tal er
uændrede. Rest: en andens vielse (»hvis Søster var gift m. …«) kan skjule, at posten selv ingen vielse har, og »; Andre har 1926« læses ikke som tvivl. SQL-delen
(`aegtefaelle_foedselsaar`) er prøvet i en testbase (grupperne `tvillinger`, `vielsesform` og `doedsregel`) og mod Python på 600.000 opdigtede tekster. Den fulde databaseprøve og
kædeprøven køres igen, når 7b's import er færdig, og **før** prøveimporten.
**Ægtefæller, der allerede findes:** identitetsporten sammenligner det trykte navn alene. En post hedder tit kun »Jørgen«, mens han som ægtefælle hedder »Jørgen Prøve«; uden et fælles
årstal bliver de aldrig et par, og der kommer intet kort. I denne bog bærer ingen ægtefælle bogens eget slægtsnavn (målt 25/12 på de 90 tilladte poster). Ved prøveimporten holdes
ægtefæller med et slægtsnavn, basen allerede har, op mod basens personer i hånden (kun antal og nøgler vises, aldrig nulevende).

## Første prøveimport (26/12, lokal kopi)

- Hele importen er skrevet: 95 poster, 57 vielser (56 og én fra håndarket), 9 uden brugbart navn, 141 personer (94 af posterne og 47 ægtefæller), 54 familier og 0 huller i dækningen.
- 91 børn har bogens forælder. 16 mangler den anden: de 10 børn af `BF-B.6.I-4b`, `BF-B.8.III-1`, `BF-B.9.I-U` og fire erklærede par. 20 af 21 børn med ægteskabsoverskrift har den mor,
  overskriften nævner.
- Netop de seks fra håndarket står som mulige nulevende, og ingen af importens personer er synlige.
- Kun `BF-B.8.II-2` er en kendt person (839). De 12 ægtefællekort var alle nye personer, og ingen ægtefælle deler for- og efternavn med en kendt.
- `BF-I.7.0-U` blev sprunget over i denne kopi på grund af fejlen nedenfor. Derfor mangler han, hans kone og forbindelsen til `BF-A.1.0-U`.
- 7 dødsfald og 1 fødsel var uafklarede og står kun i teksten. Med datoreglen fra 1929-grenen og den strammere læsning er det 5 dødsfald og 2 fødsler (`BF-B.5.0-1`, `BF-B.6.I-4b`, `BF-B.7.I-5`, `BF-B.7.III-1`, `BF-B.7.III-3` begge, `BF-B.9.II-1`); de står i teksten og kan sættes i Redaktionen.

## Før prøveimporten gentages (26/12)

- [x] Flet main ind, når #915 (`fakta-laeseregel`, §115, i prod 26/12) er merget, og byg opgraderingstesten på prods SQL efter §115.
- [x] Hent rettelserne fra `feat/ahlefeldt-importvaerktoejer`: 52ed0775a, c45a8dd64, fe9af0b36, 664bf86a4, 65ca19811, d12097f89 og 56f38d10f (b5b215c3b og 52e2f6f80 har vi selv).
- [x] Kør `--fuld` igen, når maskinen er fri (322 grønne på 8f6aa173f).
- [x] Brug en ny kopi, lavet af en sikkerhedskopi fra efter §115 (den sidste er fra efter §122).
- [x] Skift til `opsaetning-ny.json`: sønnen i `BF-I.6.0-U` har fået sit præcise sted. Posten er to tekststykker, og første prøveimport stoppede på det (`KAEDE_FAMILIE_KLAUSUL`).

## Sidste prøveimport (26/12, kopi fra efter §122): grøn

- Programmet sluttede for første gang uden afvigelse: 95 poster, 57 vielser (2 uden brugbart navn), 150 personer (95 af posterne og 55 ægtefæller), 60 familier og 208 familieled.
- 93 af 93 børn har bogens forælder, og 88 har begge. Hos fire af de fem sidste (`BF-I.2.0-U` til `BF-I.5.0-U`) er den anden forælder ukendt. Alle 21 børn med ægteskabsoverskrift har den mor, overskriften nævner.
- Titelreglen gav syv ægtefæller mere og ti børn deres mor. `BF-I.7.0-U` og hans kone er med; svaret »opret ikke« i de to første kørsler var en nødløsning og må ikke genbruges.
- Netop de seks fra håndarket kan leve, og ingen af importens personer er synlige.
- To forbindelser »samme person«: `BF-B.8.II-2` til person 839, og `BF-B.1.0-U` til `BF-A.2.0-4`.
- **Rest efter importen:** ægtefællen til `BF-B.8.II-2` findes allerede som person 442 med samme navn og fødselsdag, men får intet kort, fordi importen ikke læser hans fødselsår. Han
  oprettes én gang til og forbindes i Redaktionen. En sammenligning af alle hele datoer i de tilladte poster med basens afdøde fandt ingen andre.
- Bekræftelsen ved `BF-B.7.I-9` (to ægteskaber i samme tekst) skal gives i arket: bogen har »1°« og »2°« med hver sin hustru.
- Dødslisten er dannet af `private.doedsgrundlag_for_persona` og ligger i den private mappe til projektejeren.

## Opgave 11: importstart til nye bøger (aftalt med 1929-sessionen 25/12; begynder, når prøveimporten er grøn)

- [ ] Byg oven på klassen i `tools/ny-udgave/proeveimport.py`, med samme `opsaetning.json`. Rør ikke 7b's `importstart.py`. Kørsel mod prod kræver projektejerens særskilte ja og en ny beslutning.
- [x] Alle skrivetrin i prøveimporten kører med 15 minutters tidsgrænse. Importstarten skal have det samme.
- [x] `par`: et valgfrit femte felt med stedet i forælderens post, `[fra, til]`; ellers hele posten, når den er ét tekststykke.
- [ ] Dækningen må kun kaldes med `SET LOCAL enable_nestloop=off`.
- [x] `ikke_par`: `[[barn, begrundelse]]` bliver til svaret `par_forkert`; programmet henter selv `input_sha256` fra krydstjekket. Prøvet med en attrap (`test_proeveimport_par.py`), endnu ikke i en database.
- [x] Kontrollen af forældre læser bogens form og trykfejl fra opsætningens `opdeling` (`{"form": "fortloebende", "rettelser": {…}}`). Profilerne og posterne får dem på 1929-grenen. Indtil de to grene mødes, afvises `opdeling` her (`PROEVE_OPDELING`).
- [ ] Design: `docs/superpowers/specs/2026-12-26-importstart-nye-boeger-design.md`. Bygges først, når prøveimporten er grøn.
