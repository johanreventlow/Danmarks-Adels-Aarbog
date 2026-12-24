# Ny udgave gennem importvejen: Bardenfleth (DAA 1948)

Status: udkast til review. Intet er bygget. Samlet spec for de 13 mangler i
[forundersøgelsen](../../evidensbaseret-genimport/bardenfleth-forundersoegelse/README.md) og to, der er fundet siden (14 og 15).
Beslutning: `docs/decisions.md` 2026-12-22. Bogtekst, navne og adresser på mulige nulevende står ikke her.

## 1. Kobling til roadmappen

| Spørgsmål | Svar |
|---|---|
| Roadmapmål | Forberedelse af næste slægt efter 7b. Det aktive mål (7b) er uændret |
| Led i værdikæden | Kilde og tekst → klausuler → udtræk → personer → familier → aktivering |
| Leverancetype | Generelle regler, der vælges i profildata. Kun profilerne og de lokale facitfiler er udgavens egne |
| Værdi | 94 slægtsmedlemmer fra en ny udgave, og en vej, andre ældre udgaver kan bruge (DAA 1929 er den næste kendte) |
| Færdigbevis | Afsnit 8 |
| Erstatter | Håndoprettelse i Redaktionen. Ingen eksisterende vej fjernes |
| Reviewbudget | Spec: ét review. Plan: ét. Kode: ét pr. PR. DDL-pakken: ét ekstra med high. Reviews af bogtekst kun ved Claude |

## 2. Mål og ikke-mål

**Mål**

- Alle 88 poster og de 7 ældre led kommer med. Ingen post udelades stiltiende.
- De 6, der kan leve i dag, oprettes som levende og er skjult. Deres oplysninger når aldrig en model.
- Børn får den rigtige forælder og den mor, bogen nævner.
- 7b's profiler giver præcis samme resultat, sha'er og kort som før.

**Ikke-mål**

- Ingen DDL i prod, profilregistrering eller prøveimport, før 7b's første import er kørt i prod.
- Ingen samtykkemodel, ingen ændring af synlighedsreglerne, ingen ny visning i apps.
- Ingen generel ombygning af importkæden.

## 3. Bærende valg

1. **Alt nyt vælges i profildata.** Mangler nøglen, gælder dagens regel. Kode navngives efter form (»flok«, »klassisk«,
   »positivliste«), ikke efter udgave.
2. **Nye søsterfunktioner frem for ændrede.** Hvor en skriver alligevel skal ændres, får den ny md5-pin og nye tests; 7b's
   testvektorer skal være uændrede.
3. **Bogens egne ord går forud for udledning.** Henvisninger, flokke og ægteskabsoverskrifter bruges; navnegæt bruges ikke.
4. **Tvivl bliver synlig:** lavere konfidens, et kort eller en navngiven liste.

### Fravalgte tilgange

| Tilgang | Hvorfor ikke |
|---|---|
| Særskilt importvej for 1948 | To veje at vedligeholde; mister 7b's skriveliste, dækningskontrol og fortrydelse |
| Håndoprettelse i Redaktionen | Ingen kildepost, placering eller samlet fortrydelse for 95 poster |
| Ændre 7b's regler for alle udgaver | Ændrer 7b's kort og sha'er, så godkendelser skal gives om |

## 4. Løsning pr. mangel

»Nu« = egne, nye filer efter ja til specen. »DDL« = udkast, kun prøvet i syntetisk testbase. »Efter 7b« = rører filer, der er låst
af 7b's kørsel eller PR #872.

### Kilde og tekst

**1. Kilden (efter 7b, script klar nu).** `source`-rækken oprettes før importen af et lille idempotent script med `import_key`,
titel, udgave, år, slags, `ekstern=false` og sidekort. Den er varig og overlever en fortrydelse, ligesom resten af bogens lag.
Import-enheden kræver en kilde og må ikke selv skrive en, så et trin i kæden ville kræve en ombygning af 7b's kerne.

**8. Postnøgler (nu).** Ny fil `flok_s1.py` forbinder `segment_flok.segmenter()` med `kildetekst_af_ocr.postspaend()` på adressen
og leverer S1's postform.

- Nøglen er slægt, linje, slægtled, flok og nummer, fx `BF-B.6.I-4b`; en post uden nummer får `U`. Slægtens kode skal med, fordi
  nøgler og linjekoder er entydige pr. **kilde**, og DAA 1948 har flere slægter.
- S1 danner nøglen som `linje-nr_label`. Adapteren lægger linje, slægtled og flok i det første felt, så S1 ikke skal ændres.
  Bogens linjekode, slægtled, flok og trykte nummer følger med i egne felter til S4.
- Nøglen vises for læsere som postens mærke og kan ikke ændres bagefter uden en revision.
- `segment_flok.py`, `kildetekst_af_ocr.py` og de tre facitfiler ændres ikke.

**9. Dublet (nu).** Trykt nummer bliver `4a` og `4b`. Feltet er tekst, så der kræves ingen DDL. Bogens »4« står i kildeteksten.

**10. Kildetekst (nu; profil efter 7b).** Adapteren omsætter sidekortet til databasens form. Profilvalidatoren kræver i dag
PDF-felter og får en gren for `ocr_text`. Teksten registreres som OCR, ikke som PDF-tekst.

**12. Ældre følge (profil og S4 efter 7b).** De 7 led får deres egen linje, »Ældre slægtsfølge«, og én placering pr. slægtled uden
trykt nummer. Så får de tekst, led og linje uden DDL.

- Placeringen kræver en linjeoverskrift. Bogen har ingen, så sætningen, der indleder følgen, udpeges. Regelversionen siger det
  udtrykkeligt.
- Leddene erklæres i profilen som par med forælderens egen tekst som belæg. Det sidste led peger på linje A's stamfader. Alle par
  får konfidens `sandsynlig`, fordi bogen gengiver et ældre værk.
- Årstal i parentes er »nævnt« og bliver `person.floruit`, aldrig fødsel eller død. De vises ikke som fakta endnu, men står i teksten.
- Følgens sætninger holdes ude af slægtsteksten, så de ikke udtrækkes to gange.

**S4 (efter 7b).** `build_creation_preview.py` kalder i dag den generelle overskriftslæser og segmenter direkte. Den får et
profilvalg, `record_key_of` læser en færdig nøgle, og en post uden nummer får tomt `printed_number`.

### Udtræk

**5. Hvem må sendes til en model (nu).** En positivliste: kun poster på listen kan sendes, og alt andet er udelukket.

- Listen ligger lokalt med postnøgle, tekstens sha og grundlag (dødskors, død i ord, født senest 1906 eller projektejerens
  afgørelse). Repoet har kun listens sha og antal: ventet 89 tilladte og 6 udelukkede.
- Ændres en posts tekst, falder den ud. Kontrollen sker umiddelbart før hvert kald.
- Udgaven føjes ikke til `POLICY_EDITION`, så Codex-kørslen ikke kan danne et gyldigt grundlag for den.
- En lille tabel siger, hvilken leverandør en kilde må sendes til. Claude-kørslen læser den nu; Codex-kørslen efter 7b.

**6. Claude-kørslen (nu, kun opdigtede data).** Nye filer: `claude_runner.py`, `run_evidence_claude.py`, politikmodulet, en ny
promptversion for klassisk sprogform, egen profilfil og tests. Ingen af filerne i `RUNNER_CODE_FILES` røres.

- `claude -p` uden værktøjer, MCP eller gemt session, med fast modelnavn og uden reservemodel. Posten gives på stdin, så den ikke
  ses i proceslisten.
- To uafhængige kørsler med Sonnet 5.6. Er de uenige, afgør Opus 5.6.
- Samme skema, validering, svarlager og resultatform som i dag, så S3 kan læse resultatet. Resultatformens pladser hedder `terra`
  og `sol`; manifestet angiver leverandør, modelnavn og CLI-version.
- **Første skridt er en prøve på opdigtet tekst** af login, isolation (ingen CLAUDE.md, memory eller hooks), svarskema uden værktøjer
  og spor på disken. Fejler den, bruges Anthropics API med samme adapterflade; det kræver en nøgle fra projektejeren.
- Prompten får regler for årstal foran »g.«, »g. sst.«, »2° …« uden »gift«, ældre stavemåder, »?« og årstal i parentes.
- S2's klausulregler for udgaven ligger i en låst fil og føjes til efter 7b.

**De 6 i hånden (nu: værktøj; DDL: ny gren).** Projektejeren indtaster navn, fødsel og køn og en eventuel vielse i et lokalt
værktøj, som skriver samme form som udtrækket.

- Skriveren mærker i dag alt som modelsvar. Den får en gren, der mærker rækkerne som menneskelig afgørelse
  (`human_judgement`, som databasen allerede tillader). S3-frysningen skal kunne tage to kilder (efter 7b).
- Værktøj, log og kort viser kun postnøgler for de 6. Ingen agent åbner filerne med deres tekst.

### Personer

**2. Levende (DDL).** Kortet får svaret `kan_leve`, når profilen tillader det. Personen oprettes med `levende=true` og
`privat=true`, som Redaktionen gør det i dag. »Nej« betyder stadig »opret ikke«. Bekræftes en død senere, åbner den eksisterende
`red_set_levende` posten.

Er et barn levende, skjuler de gældende regler også forældrenes vielsesoplysninger. Det ændres ikke.

**14. Aktivering (DDL, nyt fund).** Aktiveringen udgiver alle biografikladder og ruller helt tilbage, hvis én person er levende.
Den skal springe levende personers kladder over og tælle dem i kvitteringen. Alle andre spærringer fejler stadig.

**3. Ægtefæller.** Ingen ny kode ud over dødsreglen. Skriveren for ægtefæller får ikke `kan_leve`: ingen i denne slægt behøver det.
De op til 8 kort uden årstal besvares ud fra bogen.

**4. Dødsreglen (DDL).** I dag afviser et årstal efter 1906 personen, også når det er dødsåret. Regelversion 2 vælges i profilen.
En person er død, hvis mindst ét gælder:

1. Der er et dødsfaktum med status foreslået eller godkendt.
2. Der er et afklaret fødselsår senest 1906, og intet andet fødselsår efter 1906, heller ikke et uafklaret.
3. Dagens regel er opfyldt.

Udtrækket kan komme til at lægge ægtefællens død på hovedpersonen. Derfor sammenlignes hvert dødsfaktum fra modellen med
opdelingens eget dødstegn eller bogens dødsord; er de uenige, bliver det et kort. Regel 2 gælder ikke bindinger til personer, der
findes i forvejen; de følger dagens regel og får et kort.

**11. Samme person to steder (ingen DDL).** To tilfælde, samme løsning: posten bliver sin egen person og forbindes med `samme_som`.
Det er sådan udgaver forbindes i dag; læseren ser én person, og begge tekster bevares.

| Tilfælde | Forbindelse |
|---|---|
| `B.1.-.U` og `A.2.-.4` | `sandsynlig`, fordi bogen selv slutter sig til det (»maa være«). `B.1.-.U` markeres desuden som henvisning |
| Slægtsnavnets to kendte forekomster i prod | `sikker`, hvis navn, fødselsdato og ægtefælle er ens; ellers et kort |

- En klynge blev fravalgt: driveren afviser to placerede poster i samme klynge, og den ene posts tekst og linje ville gå tabt.
- Forundersøgelsens »må ikke oprettes igen« læses som: læseren må ikke se to personer. Udgavens egen vielse oprettes også, som for
  1939; klienten samler familier med samme par.
- Forbindelserne laves med `red_samme_som`, helst før aktiveringen, så læserne aldrig ser linjerne adskilt. Om det er muligt uden at
  spærre aktivering og fortrydelse, prøves i testbasen. Ellers laves de lige efter, og de skal fjernes før en fortrydelse.
- Vielsen, der skal vises som sandsynlig, sættes samme sted med `red_set_familie_konfidens`.

En egen importskriver for `samme_som` og konfidens på vielser bygges ikke for tre håndteringer. Har DAA 1929 mange, tages den op dér.

### Familier

**7. Børnehenvisninger (efter 7b).** Ny henvisningsform `flok`, valgt i profilen. Børnene er alle i den nævnte flok i næste slægtled
i samme linje. Formerne »Børn: Sjette Slægtled II«, »Døtre: …«, »Datter: …«, »Søn:« og »Børn:« uden henvisning læses.

- Navnesporet er slået fra i denne form, fordi numrene starter forfra i hver flok.
- Bogen skriver ikke antallet, så feltet er tomt i stedet for at vise et optalt tal som bogens. Det kræver, at formkontrollen
  `foraeldre_par_vaerdi_ok` tillader et tomt antal (DDL).
- Facit er opdelingens egne forældre: alle 22 flokke skal være ens.
- »?« i en henvisning giver konfidens `formodet`. Et »?« på et sted, reglen ikke kender, giver et kort.
- En forælder uden placering eller et barn uden forælder står på en navngiven, lokal liste. Listen skal være tom.
- »Børn« siger intet om køn. Køn tages fra udtrækket eller ægtefællen, ellers bliver det et kort.

**15. Mor, når en forælder har flere ægteskaber (DDL, nyt fund).** I dag lægges børnene i en familie uden mor. Bogen nævner ægteskabet
i en overskrift over børnene, og databasen kan allerede forankre den (`header_aegteskab`).

- Reglen gælder **pr. barn**: en flok kan have børn af begge ægteskaber. Barnets egen overskrift afgør, hvilken vielse det hører til.
- Forælderen får én familie pr. ægteskab. Begge må bruge samme henvisning som belæg, for den gælder hele flokken.
- Mangler overskriften, eller peger den på en vielse, der ikke oprettes, gælder dagens regel, og barnet står på listen.
- Målt på posterne uden for de 6: 5 forældre har både flere ægteskaber og børn, og alle deres børn har en overskrift.

**13. Optælling af vielser (DDL).** Optællingen får en form pr. kilde. »Klassisk« tæller også »1602 g. m.«, »g. sst.« og hvert
»2° …« uden »g.«. Vielser i parentes tælles ikke; de er ægtefællens andre ægteskaber. Facit er 53. 2018-20 og 1939 bruger fortsat
den gamle form, og en måling pr. klausul skal vise nul ændringer.

**Indbyrdes gifte.** Før godkendelsen laves en krydsliste mellem poster og ægtefæller. Er to poster gift med hinanden, bærer den ene
vielsen. Der er ingen kendte tilfælde i de undersøgte poster.

## 5. Databaseudkastet

| # | Indhold | Berører | Art |
|---|---|---|---|
| D1 | Dødsregel version 2 | ny regelfunktion; `red_apply_reimport_person_from_persona`, `red_apply_reimport_spouse_create`, tillægsgodkendelsen, `validate_reimport_writer_config` | profilvalg |
| D2 | `kan_leve` | `red_apply_reimport_person_from_persona`, tillægsgodkendelsen, `validate_reimport_writer_config` | profilvalg |
| D3 | Aktivering med levende | `red_apply_reimport_import_activate` | gælder alle; uden levende er resultatet uændret |
| D4 | Menneskelige forslag | `write_interpretation_proposal` | profilvalg |
| D5 | Mor pr. barn | ny søster til `family_barn_ordinal`; `red_apply_reimport_family_create` | profilvalg |
| D6 | Tomt antal i henvisningen | `foraeldre_par_vaerdi_ok` | gælder alle; bruges kun af flok-formen |
| D7 | Vielsesform pr. kilde | ny variant af `aegteskab_markoerer`; `import_daekning`, `udvaelg_godkendelse.sql` | profilvalg |

Ingen nye tabeller, ingen nye klientkaldbare funktioner og ingen nye anon-rettigheder. Nye private funktioner får `REVOKE` som de
øvrige, og ændrede funktioner får nye pins i `db-verify.sql`. Udkastet ligger som en selvstændig SQL-fil, ikke i `schema.sql`, og
flettes ind efter 7b. Alle syv aftales med sessionen »DAA - import Walstorp og Muggele«; **status: sendt til dem, afventer svar**.

## 6. Rækkefølge

1. **Nu:** prøve af `claude -p` på opdigtet tekst; Claude-kørslen; positivlisten; `flok_s1.py`; indtastningsværktøjet.
2. **Nu:** D1-D7 som udkast med tests i en syntetisk testbase.
3. **Når #872 er merget, og 7b er kørt i prod:** profiler og validator, S2-regler, S4, flok-henvisning, S3 med to kilder, kort og driver.
4. Udtræk af de 89 poster med Claude, når kontoens dataindstilling er bekræftet.
5. Prøveimport på en lokal kopi, og derefter DDL og import i prod. Hvert skridt kræver projektejerens særskilte ja.

## 7. Persondata

- Kun Claude må læse bogteksten. Codex bruges ikke på denne gren, heller ikke til review: den kan læse lokale filer.
- Tests bruger kun opdigtede navne og datoer. Bogtekst, navne, positivliste og facit med adresser på de 6 ligger lokalt.
- Før aktivering tæller et lokalt tjek, om navnene på de 6 står i tekster, der udgives. Det viser kun antallet, som skal være 0.
- RLS prøves som anon og som medlem: 0 rækker om de 6 i personer, fakta, familier, biografier og koordinater.

## 8. Færdigbevis

**Trin 1 og 2 (denne opgave)**

- Claude-kørslen gennemfører en opdigtet stamtavle fra post til S3-form, med uenighed, afvist svar og genoptagelse.
- En post uden for positivlisten, en ændret tekst og en forkert leverandør stopper før kaldet.
- `flok_s1.py` giver lokalt 95 entydige nøgler, og 7b's `build_manifest` godtager dem alle.
- D1-D7 består egne tests i den syntetiske testbase, og 7b's eksisterende SQL- og Python-tests er grønne uden ændrede vektorer.
- En opdigtet slægt går hele vejen til aktivering med: en levende, en forælder med to ægteskaber og børn af begge, en dublet, en
  post uden nummer, en ældre følge og en person på to poster. Fortrydelsen giver databasen tilbage som før.

**Hele importen (senere)**

- 95 poster dækket, 22 af 22 flokke med rigtig forælder, 53 vielser fundet i stamrækken, 0 huller.
- 6 levende skjult for anon og medlem, og slægtskabssøgningen finder en vej mellem linje A og B.
- 2018-20 og 1939: 0 ændringer i optælling og kort.

## 9. Åbne punkter

| Punkt | Afgøres af |
|---|---|
| Kontoens indstilling for datalagring og træning, før bogtekst sendes | Projektejeren |
| Kan `samme_som` laves før aktiveringen? | Testbasen |
| Virker `claude -p` isoleret med svarskema? | Første prøve |
| Tallet for 2018-20: forundersøgelsen siger 50 vielser, 7b-målingen 41 vielser og 50 familier | Måling i D7 |

## 10. Forslag til linje i `docs/decisions.md` efter ja

»Ældre udgaver går gennem 7b's vej med regler valgt i profilen: flok-nøgler, flok-henvisning, klassisk vielsesform, dødsregel
version 2 og svaret »kan leve«. Personer, der kan leve, oprettes som levende og private. Samme person i to poster eller udgaver
forbindes med `samme_som`. Modeludtræk kræver, at posten står på en positivliste og kilden er åben for leverandøren.«
