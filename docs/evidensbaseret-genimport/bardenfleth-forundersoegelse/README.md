# Bardenfleth (DAA 1948): forundersøgelse før næste import

> **Slægten er importeret og udgivet 2026-12-28** ([historik §130](../../database-historik.md)). Resten af siden er forundersøgelsen, som den så ud før importen.

Målt 2026-12-22 mod `origin/main` a71f5b4a. Ingen databaseændring. Beslutning: `docs/decisions.md` 2026-12-22.
Bogtekst, navne og personlisten ligger kun lokalt i `work_1948_bardenfleth/`.

## Kort fortalt

- Hele stamrækken er delt op: **88 poster** i to linjer (A 20, B 68), 0 ulæste linjer. Alle 22 børneflokke har præcis én
  forælder efter bogens egen henvisning.
- **88 poster er 87 personer.** Stamfaderen i linje B (`B.1.-.U`) er efter bogens indledning samme mand som `A.2.-.4`.
  Det er det eneste led mellem de to linjer; oprettes han to gange, finder slægtskabssøgningen ikke forbindelsen.
- **66 poster har et dødskors i bogen.** To mere (`A.2.-.3`, `A.3.I.7`) har døden beskrevet med ord. Af de sidste 20 er 10
  født senest 1906, 4 har intet årstal om personen selv, og **6 er født senere og kan leve i dag**.
- **I alt skal 94 slægtsmedlemmer med:** de 87 og de 7 led i indledningens ældre slægtsfølge. Bogen knytter den ældre
  følge til linje A's stamfader, så hele slægten hænger sammen.
- **53 vielser i stamrækken, og ingen af ægtefællerne kan leve i dag.** 35 har et dødskors, 10 er født senest 1906 (den
  yngste i 1902), og 8 uden fødsels- eller dødsår levede i 1600- og 1700-tallet. Den ældre følge og `B.1.-.U` har desuden 4 kvinder.
- 7b's vej kan ikke tage slægten, som den er. De største huller er personer uden kendt død, hvem der må
  udtrække fakta, og at bogen skriver børnehenvisninger på en anden måde.

## Prøveopdelingen

`segment_flok.py` læser den verificerede OCR-tekst; tallene er låst i
`references/segment-profiles/facit-daa-1948-bardenfleth.json` sammen med tekstens sha256:

    python3 .claude/skills/daa-extract/scripts/segment_flok.py <work>/verificeret-samlet.txt --facit <facit>

To værktøjer mere bygger videre på den, hver med sit facit (`…-vielser.json`, `…-kildetekst.json`):

- `vielser_klassisk.py` finder ægtefællerne og grunden til, at hver af dem må være død. Uden en grund står personen som
  mulig nulevende, og et dødskors alene er ikke nok. `betegnelse` er bogens ord med titel og gods, ikke et rent navn.
- `kildetekst_af_ocr.py` laver importkædens tekst (`### PAGE n ###`) uden markeringer og med en positionstabel. 7b's egen
  kode (`project_rendition`) finder alle 88 poster og de 7 ældre led ordret, i rækkefølge og på de rigtige sider. De 7
  gives med `--ekstra poster-indledning.json` (lokal fil, afgrænset i hånden og efterprøvet i review). 28 linjer billedtekst på plancherne er udeladt og hører til billedsporet.

Teksten findes ikke i CI, så CI prøver kun reglerne på en opdigtet stamtavle. Facit skal køres lokalt.

| | Antal |
|---|---|
| Poster (nummererede + eneste barn uden nummer) | 88 (83 + 5) |
| Børneflokke inkl. de to stamfædre | 24 |
| Dubleret trykt nummer | 1 (B, sjette slægtled, flok I, nr. 4) |
| Plancher uden stamtavletekst | 7 |
| Vielser | 53 (47 poster, 6 med to ægteskaber) |
| Linjer, der ligner en ny post, men er løbende tekst (læst igennem af Claude og låst i facit) | 7 |

Indledningen (s. 6) har desuden en ældre slægtsfølge på 7 led uden numre. Den er delt op i `poster-indledning.json` (lokalt) og
skal med som personer. Andre middelalderlige navne i indledningen (s. 4) står uden slægtskab og bliver i teksten.

## Bygget i egne filer (2026-12-24)

Spec: `docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md`. Alt er kun prøvet på opdigtede poster; ingen bogtekst er
sendt til faktaudtræk, og intet er koblet til kæden endnu. Filerne ligger i `.claude/skills/daa-extract/`.

| Trin | Fil | Mangel | Målt på bogen (kun lokalt, uden model) |
|---|---|---|---|
| Postnøgler og S1-form | `scripts/flok_s1.py` | 8, 9, 10 | 95 af 95 poster, 95 entydige nøgler, 0 sideafvigelser |
| Hvem må sendes til hvilken model | `scripts/model_tilladelse.py`, `references/model-leverandoerer.json` | 5 | 90 tilladt, 6 udelukket (inkl. slægtsteksten som én post) |
| Claude som modelklient | `scripts/claude_runner.py`, `scripts/claude_profil.py` | 6 | ikke kørt |
| Manifest og kørsel | `scripts/build_claude_manifest.py`, `scripts/run_evidence_claude.py` | 6 | ikke kørt |
| De 6 i hånden | `scripts/haandark.py` | 2, 6 | ikke kørt |
| Ægtefællens navn | `scripts/relation_persona_klassisk.py`, `references/klassiske-titler.json` | 16 (specen) | 45 af 52 navne fundet, 7 parkeres til afgørelse, 0 månedsnavne |
| Krydstjek af død og fødsel | `scripts/livskrydstjek.py` | 5, 6 | kræver et udtræk |

`test_klassisk_ende_til_ende.py` fører en opdigtet stamtavle hele vejen til S3's forslag.

**Delte ord (2026-12-24).** Importkæden samler bogens linjer med mellemrum, så et ord delt ved linjeskift blev til »Do- rothea«: 123 steder i 44
af 95 poster. Kildeteksten, S1 og positivlisten bygges nu med `--saml-orddeling` (186 ord i hele teksten). Kun bindestreger og mellemrum er
ændret, og de samme 90 poster er tilladt. Afgørelserne om liv er bundet om til den nye tekst efter netop den kontrol.

Tre spærringer skal alle være åbne, før en post kan sendes: den står på positivlisten med uændret tekst, listens sha og antal passer med
`model-leverandoerer.json`, og `koersel_godkendt` nævner netop det kørselsmanifests sha, der skal køres. Den sidste er `null`, til
projektejeren har sagt ja og værktøjet har bestået reviewet. Formen er `{"dato": "ÅÅÅÅ-MM-DD", "manifester": ["<sha>", …]}`, så en
ændring af kode, tekst eller liste kræver et nyt ja. Filen kan ikke skiftes ud fra kommandolinjen.

**Målt før kørslen (2026-12-24).** Ingen af de 6 er nævnt med navn i de 90 tilladte tekster (fuldt navn, eller fornavn med slægtsnavn).
Fødsler efter 1906 nævnes for andre i én post, som er afgjort. Alle samlede ord, der ikke står i en spærret post, er læst igennem; ingen
skulle have beholdt bindestregen, og det ene ord i en spærret post er ikke set. Svarlageret er bundet til inputtets sha.

Kommandoerne:

    model_tilladelse.py <tekst> --slaegtskode BF --slug bardenfleth --kilde daa-1948-bardenfleth --indledning <fil> \
        --segment-facit <facit> --saml-orddeling references/segment-profiles/orddeling-daa-1948-bardenfleth.json \
        --afgoerelser <work>/afgoerelser-liv.json --ud <work>/positivliste.json
    build_claude_manifest.py --help      # binder S1, S2, positivliste, profil, kode og CLI-version
    run_evidence_claude.py --help        # kræver manifestets sha i --approved-sha256
    haandark.py byg|laes --help          # åbn arket i Safari, ikke i en browser, en agent kan læse

## Mangelliste til importvejen

»Spærrer« betyder, at importen ikke kan gennemføres for alle poster uden en ændring.

| # | Mangel | Følge for Bardenfleth | Bevis | Art |
|---|---|---|---|---|
| 1 | Kæden opretter ikke selv en kilde; writerne kræver, at `source` og profil findes. Redaktionens `red_opret_kilde` kan oprette rækken, men uden `import_key` og uden for importens skriveliste, så fortrydelsen af importen fjerner den ikke | Intet kan begynde, før DAA 1948 findes som kilde | `write_structure_create`, `ensure_reimport_source_evidence`, `red_opret_kilde` | Afgørelse: kilden oprettes før importen som en varig række, eller som et trin i kæden |
| 2 | Personer oprettes altid som døde. Kortet har kun valget »afdød« | Spærrer de 6, der kan leve; alle er besvaret »ved ikke«, så de skal oprettes som levende | `red_apply_reimport_person_from_persona` (`levende=false`), `build_import_manifest.py:547` | Udvidelse af writer, kort og publicering |
| 3 | Samme regel for ægtefæller | Ingen spærring: ingen ægtefælle kan leve i dag. Op til 8 uden fødsels- eller dødsår skal have et kort (afhænger af udtrækket), og de 7 med dødsår efter 1906 rammer mangel 4 | `red_apply_reimport_spouse_create`, `vielser_klassisk.py` | Kort; ellers som 4 |
| 4 | Dødsreglen afviser ethvert årstal efter 1906, også når bogen har dødsdatoen, og kræver mindst ét eget årstal eller et dødsfaktum | Op til 37 af 88 poster skal have kort eller en ny regel (32 har et årstal efter 1906, 5 har intet eget; målt på hele posten, og serveren ser kun personens egne fakta) | `private.person_from_persona_grundlag` (`regel_opfyldt`), `private.persona_aar_og_faktum` | Regel: kendt dødsdato er nok, og eget fødselsår er nok |
| 5 | Der findes ingen politik for modeludtræk af 1948-udgaven. Politikkerne gælder kun 2018-20 og 1939, og eksporten godtager kun 2018-20's kildetekst | Ingen af de 88 poster kan sendes til udtræk. Med 2018-20's årstalsregel ville op til 32 poster stadig falde fra | `POLICY_EDITION`, `LEDGER_POLICY_EDITION_MISMATCH`, `import_rendition_key_v2` | Ny politik i Python og R, uanset hvem der udtrækker |
| 6 | Udtrækket kører kun gennem Codex (OpenAI) | Afgjort 2026-12-22: Claude udtrækker fakta, og de 6 mulige nulevende indtastes i hånden. Spærrer, til der er en kørsel for Claude | `evidence_runner.py` (`build_argv`) | Ny kørselsvej for Claude med samme manifest, låsning og kontrol |
| 7 | Børnehenvisningen læses kun på formen »N børn: … slægtled, nr. a-b«. Navnesporet antager desuden, at et barn har et højere nummer end forælderen | Bogens egne henvisninger bruges ikke, og navnesporet kan give et **forkert** forældreled med konfidens »sikker«, når numrene starter forfra | `private.relation_child_ref`, `foraeldre_par.py` (`_kandidater`) | Ny form som regel; navnesporet slås fra eller bindes til flokken. `segment_flok.py` har de rigtige led |
| 8 | Stamtavlens segmenter kræver entydige numre pr. linje | Numre gentages i hver flok, så postnøglen skal rumme slægtled og flok | `segmenter_stamtavle_generel`, `record_key_of` | Løst tørt; skal kobles til S1 |
| 9 | To placeringer med samme trykte nummer i samme flok slår bogens koordinater fra for **hele** kilden | Den ene dublet rammer alle 88 poster | »Kildegate«, `schema.sql:3317-3324` | Afgjort: 4a/4b. Det trykte »4« skal bevares som kildens ordlyd |
| 10 | Den verificerede tekst har markeringer og sidemærker, som kæden ikke kender | Løst tørt: 95 af 95 poster findes med 7b's egen projektion | `kildetekst_af_ocr.py` | Kildeteksten skal registreres i en profil |
| 11 | Én person kan stå som to poster i samme udgave (`B.1.-.U` og `A.2.-.4`), og `B.1.-.U` nævner et par, ikke én person | To personer og ingen forbindelse mellem linje A og B | Indledningen s. 5; `krydshenvisninger` i segmenteringens rapport | Begge poster skal bindes til samme person, eller to personer forbindes med `samme_som`; kvinden er en ægtefælle/partner, og vielsen er sandsynlig (afgjort). Bogen slutter sig til identiteten (»maa være«), så leddets konfidens afgøres i specen, sammen med kandidatkort og persona-binding |
| 12 | Personer uden plads i stamrækken (`uden_koordinat`) får hverken linje eller narrativ, og forældreled kræver en placering | De 7 i den ældre følge kan oprettes, men uden bogens tekst, indbyrdes led og led til linje A | `red_apply_reimport_person_from_persona`, `foraeldre_par.py` (`foraelder_uden_placering`) | Egen linje for den ældre følge, eller udvidelse af vejen |
| 13 | Optællingen af vielser overser 8 af 53: de 6 andre ægteskaber (»2° …«) og formerne »1602 g. m.« og »g. sst.« | Dækningskontrollen kan melde alt i orden, selv om en vielse mangler | `private.aegteskab_markoerer`, `private.import_daekning`; `build_import_manifest.aegteskab_markoerer` | Udvid tællingen i SQL og Python; `vielser_klassisk.py` er facit |

Databasen kan allerede rumme adressen (linje, slægtled, flok, nr.): placeringens nøgle har `kuld_label`, og et eneste barn
uden nummer er tilladt. Der kræves altså ikke nye tabeller til stamrækken.

To afdøde personer med slægtsnavnet findes i prod i forvejen (optalt på visningsnavn). De skal gennem kandidatkortene og
må ikke oprettes igen.

## Hvad der skal afgøres

1. ~~Personlisten~~: besvaret 2026-12-22 og ført ind i `docs/decisions.md`. De 16 uden dødskors står uden indvending; 7b's
   regel godtager dem ikke endnu (mangel 4).
2. ~~Hvem der udtrækker fakta~~: Claude (2026-12-22). De 6 mulige nulevende går ikke gennem udtrækket.
3. ~~Ægtefæller~~: ingen kan leve i dag. Projektejeren kan rette i `work_1948_bardenfleth/aegtefaelleliste.html`.

## Rækkefølge

Mangel 1-7 og 11-13 rører database og kæde og venter, til 7b's første import er kørt. De bør samles i én spec: ny udgave
og personer uden kendt død. Mangel 8 og 10 er forberedt uden database.
