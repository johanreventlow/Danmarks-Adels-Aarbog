# Ny udgave gennem importvejen: Bardenfleth (DAA 1948)

Status: godkendt af projektejeren 2026-12-24 efter tre reviews; fundene er rettet. Samlet spec for de 13 mangler i
[forundersøgelsen](../../evidensbaseret-genimport/bardenfleth-forundersoegelse/README.md) og tre, der er fundet siden (14, 15 og 16).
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
titel, udgave, år, slags, `ekstern=false` og sidekort. Kildens endelige id skal findes, før den rigtige Claude-kørsel, fordi
kørselsmanifestet binder det. Den er varig og overlever en fortrydelse, ligesom resten af bogens lag.
Import-enheden kræver en kilde og må ikke selv skrive en, så et trin i kæden ville kræve en ombygning af 7b's kerne.

**8. Postnøgler (nu).** Ny fil `flok_s1.py` forbinder `segment_flok.segmenter()` med `kildetekst_af_ocr.postspaend()` på adressen
og leverer S1's postform.

- Nøglen er `<slægt>-<linje>.<slægtled>.<flok>-<nummer>`. Uden flok skrives `0`, uden nummer `U`: `BF-B.6.I-4b`, `BF-A.2.0-4`,
  `BF-B.1.0-U`. Opdelingens dublet `4` og `4/2` bliver `4a` og `4b` i bogens rækkefølge. Slægtens kode skal med, fordi
  nøgler og linjekoder er entydige pr. **kilde**, og DAA 1948 har flere slægter.
- S1 danner nøglen som `linje-nr_label`. Adapteren lægger linje, slægtled og flok i det første felt, så S1 ikke skal ændres.
  Bogens linjekode, slægtled, flok og trykte nummer følger med i egne felter til S4.
- Nøglen vises for læsere som postens mærke og kan ikke ændres bagefter uden en revision.
- De 7 ældre led får linjekoden `I` (indledningen) og leddets nummer som slægtled: `BF-I.3.0-U`.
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
- Følgen står midt i indledningen, og slægtsteksten skal være ét sammenhængende stykke. Den beholder derfor følgen, så læseren får
  hele teksten. Oplysninger om personer tages kun fra de 7 poster; dem, udtrækket finder i slægtsteksten, afvises af den
  eksisterende afvisningsregel.
- Et par uden bogens antal afhænger af D6.

**S4 (efter 7b).** `build_creation_preview.py` kalder i dag den generelle overskriftslæser og segmenter direkte. Den får et
profilvalg, `record_key_of` læser en færdig nøgle, og en post uden nummer får tomt `printed_number`.

### Udtræk

**5. Hvem må sendes til en model (nu).** En positivliste: kun poster på listen kan sendes, og alt andet er udelukket.

- Listen ligger lokalt med postnøgle, tekstens sha og grundlag (dødskors, død i ord, født senest 1906 eller projektejerens
  afgørelse). Repoet har kun listens sha og antal: ventet 90 tilladte (82 poster, 7 ældre led og slægtsteksten) og 6 udelukkede.
- Også andre i teksten skal være døde: en ægtefælle, som opdelingen ikke regner for død, et fødselsår efter 1906 eller en vielse efter 1920 i en
  parentes kræver en afgørelse pr. post, ellers sendes posten ikke. Målt 2026-12-24: to poster rammes, og bogen afklarer begge. Tallene er uændrede.
- Ændres en posts tekst, falder den ud. Kontrollen sker umiddelbart før hvert kald.
- Udgaven føjes ikke til `POLICY_EDITION`, så Codex-kørslen ikke kan danne et gyldigt grundlag for den.
- En JSON-fil i `references/` siger, hvilken leverandør en kilde må sendes til. Claude-kørslen læser den nu; Codex-kørslen efter 7b.
- **Input** dannes lokalt af de forberedte S1- og S2-manifester, ikke af databaseeksporten `export_model_eligibility.R`, som er bundet
  til de gamle politikker. Udelukkede poster fjernes, før inputfilen skrives. Hver post bindes til nøgle, tekst-sha og klausul-sha,
  og S3-frysningen sammenligner dem med samme manifester.

**6. Claude-kørslen (nu, kun opdigtede data).** Nye filer: `claude_runner.py`, `run_evidence_claude.py`, politikmodulet, en ny
promptversion for klassisk sprogform, egen profilfil og tests. Ingen af filerne i `RUNNER_CODE_FILES` røres.

- `claude -p` uden værktøjer, MCP eller gemt session, med fast modelnavn og uden reservemodel. Posten gives på stdin, så den ikke
  ses i proceslisten.
- To uafhængige kørsler med Sonnet 5.6. Er de uenige, afgør Opus 5.6.
- Genbruges ved import: svarskema, inputform, klausulkontrol, validering af påstande og svarlager fra `evidence_runner.py`. Eget:
  kald af modellen, positivliste, leverandørkontrol og kørselsmanifest i samme form, så S3 kan læse resultatet.
- Resultatformens pladser hedder `terra-1`, `terra-2` og `sol`, og regelnavnet er `to-terra-sol`; manifestet angiver leverandør,
  modelnavn og CLI-version.
- **Første skridt er en prøve på opdigtet tekst** af login, isolation (ingen CLAUDE.md, memory eller hooks), svarskema uden værktøjer
  og spor på disken. Fejler den, bruges Anthropics API med samme adapterflade; det kræver en nøgle fra projektejeren.
- Prompten får regler for årstal foran »g.«, »g. sst.«, »2° …« uden »gift«, ældre stavemåder, »?« og årstal i parentes.
- S2's klausulregler for udgaven ligger i en låst fil og føjes til efter 7b.

**De 6 i hånden (nu: værktøj; DDL: ny gren).** Projektejeren indtaster navn, fødsel og køn og en eventuel vielse i et lokalt
værktøj, som skriver samme form som udtrækket.

- Skriveren mærker i dag alt som modelsvar. Den får en gren, der mærker rækkerne som menneskelig afgørelse
  (`human_judgement`, som databasen allerede tillader).
- De 6 får deres egen forslagsprofil med eget kørselsmanifest og egen inputfil, som kun læses lokalt. Forslagsbyggeren tager fortsat ét
  manifest pr. profil; S3-frysningen fordeler posterne efter, hvilken af de to profiler de hører til (efter 7b).
- Værktøj, log og kort viser kun postnøgler for de 6. Ingen agent åbner filerne med deres tekst.

### Personer

**2. Levende (DDL).** Kortet får svaret `kan_leve`, når profilen tillader det. Personen oprettes med `levende=true` og
`privat=true`, som Redaktionen gør det i dag. »Nej« betyder stadig »opret ikke«.

Bekræftes en død senere, åbner redaktøren posten i tre skridt med de funktioner, der findes: `red_set_levende(false)`,
`red_set_privat(false)` og udgivelse af biografikladden. Sker det inden for importens 14 dages fortrydelse, lukker det fortrydelsen,
som enhver anden rettelse i Redaktionen. Når kladden er udgivet, kan importen heller ikke længere skjules samlet.

Er et barn levende, skjuler de gældende regler også forældrenes vielsesoplysninger. Det ændres ikke.

**14. Aktivering (DDL, nyt fund).** Aktiveringen udgiver alle biografikladder og ruller helt tilbage, hvis én person er levende.
Når profilen tillader `kan_leve`, skal den springe en kladde over, hvis personen er **både** levende og privat. Alle andre spærringer stopper stadig. Antallet skrives kun i
kvitteringen, når det er over 0, så 7b's kvittering er uændret. Skjul og ny aktivering skal springe de samme kladder over.

**3. Ægtefæller.** Ingen ny skriver; dødsreglen gælder også dem. Skriveren for ægtefæller får ikke `kan_leve`: ingen i denne slægt
behøver det. De op til 8 kort uden årstal besvares ud fra bogen.

**16. Ægtefællens navn (navnereglen nu; tilkobling efter 7b; nyt fund).** Reglen, der finder navnet i en vielse, kender kun »med« og
»Gift« med årstal. Af »Gift 1° 4 Maj 1860 m. N N« læser den navnet som »Maj«, og af »2° 5 Juni 1870 m. N N« og »1602 g. m. N N« intet.
Forkerte navne ville blive foreslået uden varsel.

- Ny fil med en klassisk navneregel, som profilen vælger. Den kender »m.«, dato mellem »Gift« og »m.«, »2° …« uden »g.« og årstal foran »g.«.
- Den leverer samme form som den nuværende regel. Den nuværende ændres ikke.
- Facit er de 53 vielser, som `vielser_klassisk.py` allerede finder: hver får et navn eller en udtrykkelig parkering, og et månedsnavn er aldrig et navn.

**4. Dødsreglen (DDL).** I dag afviser et årstal efter 1906 personen, også når det er dødsåret. Regelversion 2 vælges i profilen.
En person er død, hvis mindst ét gælder:

1. Der er et dødsfaktum med status foreslået eller godkendt.
2. Der er et afklaret fødselsår senest 1906, og intet andet fødselsår efter 1906, heller ikke et uafklaret. Ligger et andet årstal på
   personen mere end 105 år efter det tidligste fødselsår, er et af dem fejllæst, og posten får et kort (tilføjet efter slutreviewet). Fødselsåret læses kun
   af `person.birth`, som regelfunktionen ikke skelner i dag.
3. Dagens regel er opfyldt.

Regelversionen indgår i grundlagets sha under version 2. `check_import_regel` bruger samme version som profilen, men kræver stadig,
at en person, der bindes til, er registreret som død.

Udtrækket kan bytte ægtefællens og hovedpersonens død om. Derfor sammenlignes hvert dødsfaktum fra modellen, begge veje, med
opdelingens dødstegn eller bogens dødsord, og hvert fødselsår med opdelingens. Er de uenige, skrives oplysningen som uafklaret
(`unresolved`). Den tæller ikke som bevis i databasen, så serveren selv kræver et kort. Version 2 må kun vælges i en profil, der har den kontrol;
databasen afviser andre profiler og afviser en fødsels- eller dødsoplysning, der mangler krydstjekkets svar.
Bekræftelsen gemmes på selve oplysningen. Et dødsfaktum tæller kun i punkt 1, når det bærer den eller er et menneskes læsning; en maskinel
godkendelse er ikke nok. En ægtefælles dødsår læses uden krydstjek og beviser derfor intet alene.

Tilføjet efter faktaudtrækket: modellen gengiver kun ægtefællens navn, så fødselsåret og vielsens nummer læses af klausulen med en regel,
som serveren selv gentager. En ægtefælle uden kendt fødselsår er desuden død, når vielsen senest skete i 1906: det tidligste af vielsens
år og hovedpersonens bekræftede dødsår. Et årstal tæller kun, når teksten om det har en kendt form (»4 Maj 1840 i
Prøveby«); ethvert ukendt ord, forbehold eller ekstra årstal giver et kort, og et navn inde i en parentes er en andens ægtefælle og parkeres. Målt på udtrækkets 56 vielser giver det 9 kort (uden vielsesreglen 20) og ni vielser, hvis ægtefælle
importen ikke opretter: to, hvis navn reglen ikke kan læse helt, og syv med en titel inde i navnet (»Else Baronesse Prøve«); et halvt navn oprettes aldrig, og en titel er ikke
et navn. De ni oprettes i Redaktionen. Specens tidligere tal, 0 ekstra kort og to vielser, var forkerte.

**11. Samme person to steder (DDL).** Posten bliver sin egen personrække og forbindes med `samme_som`. Det er sådan udgaver forbindes i
dag; læseren ser én person, og begge tekster bevares. To tilfælde:

| Tilfælde (opdelingens adresser) | Grundlag |
|---|---|
| `B.1.-.U` og `A.2.-.4` | Projektejerens afgørelse 2026-12-22: én person. Bogens »maa være« gemmes som begrundelse |
| Slægtsnavnets to kendte forekomster i prod | Navn, fødselsdato og ægtefælle er ens; ellers et kort |

- **Importen skriver selv forbindelsen,** med en ny skriver på skrivelisten. En ændring i Redaktionen (`red_samme_som`,
  `red_set_familie_konfidens`) lukker nemlig importens fortrydelse for altid, også før aktiveringen og også hvis ændringen trækkes tilbage.
- Identitetsvagten tæller hver ændring op i `private.identity_mutation_generation`, som en import ikke må røre i dag. Forbuddet
  består, men den nye skriver får lov, mens den skriver sin ene forbindelse. Så kører vagten uændret og beskytter fortsat andre samtidige skrivere,
  og enhver anden vej afvises som i dag. Triggeren ændres ikke.
- Skriveren kræver `READ COMMITTED`, og at begge personer og resten af målets gruppe er døde og ikke private. Ellers ville en levende person
  skjule den anden.
- En godkendt forbindelse, der ikke er skrevet, er et hul i importens dækning, så importen kan ikke blive færdig uden den.
- Påstanden kan fjernes af en redaktør bagefter (som ved `red_samme_som`), hvis forbindelsen viser sig at være forkert.
- `B.1.-.U` er henvisningen og peger på `A.2.-.4`.
- Forbindelsen skrives før aktiveringen. Læseren kan ikke se den, før begge personer er offentlige.
- Findes personen i prod, peger den nye række på gruppens kanoniske række. Kortet får svaret »ny række, samme person«, så det ikke
  forveksles med en ny person.
- En klynge blev fravalgt: driveren afviser to placerede poster i samme klynge, og den ene posts tekst og linje ville gå tabt.
- Identitetsporten må ikke selv slå to personer sammen på navn og ét årstal. Bogens rygradsprofil sætter derfor tærsklen `klynge.sikker` til `"1"`; alt andet end fuldt
  sammenfald bliver et kort.
- Forundersøgelsens »må ikke oprettes igen« læses som: læseren må ikke se to personer. Udgavens egen vielse oprettes også, som for
  1939; klienten samler familier med samme par.
- Vielsen, der er afgjort som sandsynlig, får konfidensen fra sin egen godkendte disposition (D9). Kun »sandsynlig«
  og »formodet« kan vælges: en omstridt vielse får ingen kildebinding og kan ikke skrives som familie. Vielsens egen disposition er uændret,
  fordi flere steder i kæden kræver den ordret. Konfidensen sættes på begge partnerrækker, også når den ene først skrives ved aktiveringen.
- Mærket »henvisning« på `B.1.-.U` kan sættes i Redaktionen, når fortrydelsesfristen er udløbet. Det er ikke nødvendigt for resultatet.

### Familier

**7. Børnehenvisninger (efter 7b).** Ny henvisningsform `flok`, valgt i profilen. Børnene er alle i den nævnte flok i næste slægtled
i samme linje. Formerne »Børn: Sjette Slægtled II«, »Døtre: …«, »Datter: …«, »Søn:« og »Børn:« uden henvisning læses.

- Navnesporet er slået fra i denne form, fordi numrene starter forfra i hver flok.
- Bogen skriver ikke antallet, så feltet er tomt i stedet for at vise et optalt tal som bogens. Formkontrollen
  `foraeldre_par_vaerdi_ok` tillader derfor en ekstra nøgle i `ref`, `"form":"flok"`, og kun sammen med den må `count` være `null` (DDL).
- Henvisningen læses i databasen, og teksten sendes ikke videre. `private.relation_child_ref` kræver i dag et nummer og får derfor en
  søster til flok-formen (DDL), som `foraeldre_par_eksport.sql` bruger. En flok uden henvisning er en fejl, ikke et tomt resultat.
- Facit er opdelingens egne forældre: alle 22 flokke skal være ens.
- »?« i en henvisning giver konfidens `formodet`. Et »?« på et sted, reglen ikke kender, giver et kort.
- En forælder uden placering eller et barn uden forælder står på en navngiven, lokal liste. Listen skal være tom.
- »Børn« siger intet om køn. Køn tages fra udtrækket eller ægtefællen, ellers bliver det et kort.

**15. Mor, når en forælder har flere ægteskaber (DDL, nyt fund).** I dag lægges børnene i en familie uden mor. Bogen nævner ægteskabet
i en overskrift over børnene, og databasen kan allerede forankre den (`header_aegteskab`).

- Reglen gælder **pr. barn**: en flok kan have børn af begge ægteskaber. Barnets egen overskrift afgør, hvilken vielse det hører til.
- Overskriftens nummer (»af første/andet/1. Ægteskab«) sammenlignes med **bogens** nummer på forælderens vielser, ikke med deres
  rækkefølge i udtrækket. Første ægteskab er det uden nummer, når det andet har »2°«. Nævner overskriften et navn, skal efternavnet passe;
  fornavne staves forskelligt.
- Bogens nummer læses i dag kun efter »g.« eller »gift«. En klassisk søster til `private.relation_book_ordinal` og dens tvilling i Python
  læser også »2° …«. Kontrollen i `write_relation_persona` bruger kildens form.
- Et sent »ja« til en vielse afvises, når det ville flytte et barn, hvis familie allerede er skrevet. I dag afvises det kun, når vielsen er den eneste.
- Forælderen får én familie pr. ægteskab. Begge bruger samme henvisning som belæg, men hver families fortolkning nævner kun dens egne
  børn; ellers vises kilden ikke.
- Mangler overskriften, gælder dagens regel. Peger den ikke på præcis én vielse, der oprettes, får barnet ingen mor; heller ikke den eneste
  kendte, når bogen nævner en anden. Begge slags børn står på listen.
- Målt på posterne uden for de 6: 5 forældre har både flere ægteskaber og børn, og alle deres børn har en overskrift.
  Ingen af overskrifterne ligger inde i en posts tekst.

**13. Optælling af vielser (DDL).** Optællingen får en form pr. kilde. »Klassisk« tæller også »1602 g. m.«, »g. sst.« og hvert
»2° …« uden »g.«. Formen læses af kildens relationsprofiler: klassisk, hvis mindst én af kildens rækker siger det, ellers som i dag.
Vielser i parentes tælles ikke; de er ægtefællens andre ægteskaber. Facit er 53. 2018-20 og 1939 bruger fortsat den gamle form, og en måling pr. klausul skal vise nul ændringer.

**Indbyrdes gifte.** Før godkendelsen laves en krydsliste mellem poster og ægtefæller. Er to poster gift med hinanden, bærer den ene
vielsen. Der er ingen kendte tilfælde i de undersøgte poster.

## 5. Databaseudkastet

| # | Indhold | Berører i databasen | Følger med i Python og SQL-filer (efter 7b) |
|---|---|---|---|
| D1 | Dødsregel version 2 | ny regelfunktion; `red_apply_reimport_person_from_persona`, `red_apply_reimport_spouse_create`, `check_import_regel` | `build_import_manifest.doedsgrundlag` |
| D2 | `kan_leve` | `red_apply_reimport_person_from_persona`; `red_apply_reimport_import_godkendelse`, der i dag ikke lukker dødskortets form | dødskortets form i `build_import_manifest.py`, `run_import_chain.py`, `kort_ark`, `udvaelg_person_from_persona.sql` |
| D3 | Aktivering med levende | `red_apply_reimport_import_activate` | ingen |
| D4 | Menneskelige og uafklarede forslag | `write_interpretation_proposal` | S3-frysning og forslagsbygger |
| D5 | Mor pr. barn | nye søstre til `family_barn_ordinal` og `relation_book_ordinal`; `red_apply_reimport_family_create`, `write_relation_persona`, `import_godkendelse_tillaeg` | `book_ordinal` og fixturen `relation-book-ordinal.json`, `udvaelg_familie.sql`, `build_import_manifest.py`, fixturen `familie-barn-ordinal.json` |
| D6 | Flok-form uden antal | `foraeldre_par_vaerdi_ok`; ny søster til `relation_child_ref` | `foraeldre_par_eksport.sql`, `foraeldre_par.py`, `_ref_gyldig` i `run_import_chain.py` |
| D7 | Vielsesform pr. kilde | ny variant af `aegteskab_markoerer`; kolonne på `relation_persona_profile`; `import_daekning` | `udvaelg_godkendelse.sql`, `build_import_manifest.aegteskab_markoerer`; ændres samtidig med databasen |
| D8 | `samme_som` skrevet af importen | ny skriver; ny art i `creation_import_disposition`, dens formkontrol og reglen for `person_id`; operationen i `reimport_event`, `validate_reimport_authorization_payload`, `red_finalize_reimport` og `red_reimport_batch_result`; undtagelsen i `creation_import_capture`; dækningen i `import_daekning` | manifestbygger, kort og driver |
| D9 | Konfidens på en vielse | ny art i `creation_import_disposition` og dens formkontrol; `red_apply_reimport_family_create`, `red_apply_reimport_family_marriage` og kaldet af `udskyd_partner` | manifestbygger |

- Alle nye profilnøgler skal ind i den lukkede liste i `validate_reimport_writer_config` og i `reimport_profile.py` (låst fil).
- D1-D5 og D7-D9 virker kun med profilvalg eller ny disposition. Formkontrollen i D6 og D8's registrering
  af operationen gælder alle, men giver 7b samme resultat.
- Ingen nye tabeller og ingen nye anon-rettigheder. D8 er en ny `red_*`-funktion og skal på de tre lister (`db-rls.sql`,
  `db-verify.sql`, ACL-blokken i `db-migrations.sql`). Ændrede funktioner får nye pins.
- Udkastet er en selvstændig SQL-fil, ikke en ændring i `schema.sql`.
- **Aftalt med 7b-sessionen 2026-12-24 for D1-D7:** ingen overlap, og ingen DDL fra dem før importen. D8, D9 og de ekstra funktioner i D5, D6
  og D8 er kommet til siden og er meldt til dem.

## 6. Rækkefølge

1. **Nu:** prøve af `claude -p` på opdigtet tekst; Claude-kørslen; positivlisten; `flok_s1.py`; indtastningsværktøjet; navnereglen.
2. **Nu:** D1-D9 som udkast med tests i en syntetisk testbase.
3. **Når #872 er merget, og 7b er kørt i prod:** profiler og validator, S2-regler, S4, flok-henvisning, S3 med to kilder, kort og driver.
4. Kilderækken oprettes. Derefter udtræk af de 90 tilladte tekster med Claude, når kontoens dataindstilling er bekræftet.
5. Prøveimport på en lokal kopi, og derefter DDL og import i prod. Hvert skridt kræver projektejerens særskilte ja.

7b's import kan fortrydes i 14 dage efter første udgivelse. DDL'en venter helst, til fristen er udløbet. Skal den i prod før, skal en frisk
kopi vise, at 7b's import stadig kan skjules og fortrydes.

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
- D1-D9 består egne tests i den syntetiske testbase, og 7b's eksisterende SQL- og Python-tests er grønne uden ændrede
  vektorer. Eneste undtagelse er de kontrolsummer af funktionskroppe, som udkastet udtrykkeligt ændrer; de står på en navngiven liste.
- En opdigtet slægt går i databasen hele vejen til aktivering med håndskrevne testdata (kædens driver og kort er låst indtil #872): en levende, en forælder med to ægteskaber og børn af begge, en dublet, en
  post uden nummer, en ældre følge, en person på to poster og en sandsynlig vielse. Skjul, ny aktivering og fortrydelse virker, og
  fortrydelsen giver databasen tilbage som før.

**Hele importen (senere)**

- 95 poster dækket, 22 af 22 flokke med rigtig forælder, 53 vielser fundet i stamrækken, 0 huller.
- 6 levende skjult for anon og medlem, og slægtskabssøgningen finder en vej mellem linje A og B.
- 2018-20 og 1939: 0 ændringer i optælling og kort.

## 9. Åbne punkter

| Punkt | Afgøres af |
|---|---|
| Kontoens indstilling for datalagring og træning, før bogtekst sendes | Projektejeren |
| Tallet for 2018-20: forundersøgelsen siger 50 vielser, 7b-målingen 41 vielser og 50 familier | Måling i D7 |

## 10. Forslag til linje i `docs/decisions.md` efter ja

»Ældre udgaver går gennem 7b's vej med regler valgt i profilen: flok-nøgler, flok-henvisning, klassisk vielsesform, dødsregel
version 2 og svaret »kan leve«. Personer, der kan leve, oprettes som levende og private. Samme person i to poster eller udgaver
forbindes med `samme_som`, skrevet af importen. Modeludtræk kræver, at posten står på en positivliste og kilden er åben for leverandøren.«

Prøvet 2026-12-24 på opdigtet tekst: `claude -p` svarer isoleret i svarskemaet med både Sonnet 5.6 og Opus 5.6, og S1 godtager alle 95 poster.
