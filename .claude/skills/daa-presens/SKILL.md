---
name: daa-presens
description: >-
  Parser en DAA-PRÆSENSLISTE (periodisk liste over NULEVENDE familiemedlemmer,
  fx Reventlow i DAA 2012-2014) til den evidensbaserede Supabase-datamodel.
  Brug ALTID når brugeren vil udtrække/parse/importere en præsensliste,
  nulevende-medlemsliste, "presens", eller en almindelig årbogs-families-
  opslag (modsat den store stamtavle — brug /daa-extract til stamtavler).
  Pipeline: én Claude-læsning af sider på allowlisten i `ocr_forbered.py`
  (listen handler om nulevende, invariant 8), deterministisk parser, kobling og
  sammenligning med stamtavlen og eksport uden bopæl. Import til databasen
  går gennem tillægskernen og dækker kun personer, vi allerede har.
---

# DAA-præsensliste → datamodel

## Hvornår denne vs. /daa-extract

- **/daa-extract** = stor **stamtavle** (sekventielle løbenumre, slægtled,
  historiske/døde personer). Reventlow-særudgaven 2018-20, s.93-247.
- **/daa-presens** (denne) = **præsensliste** (nulevende, relations-træ per
  gren-hoved, slægtskabs-sektioner SØSTRE/FARFARS FARBROR, OCR-støjet kilde).
  Reventlow i DAA 2012-2014, s.360-362.

Begge er bare `source`s i samme graf — evidensmodellen forener dem. UI'et kan
toggle mellem stamtavle-view (træ, historisk dybde) og præsensliste-view
(nulevende, slægtskab relativt til fokus-person, adresse/erhverv).

**Læs `docs/daa-presens-archetype.md` før udtræk** — kontrakt, OCR-tolerance,
hvad der IKKE udtrækkes. Skema: `references/presens-schema.json`.

## Gældende vej (fra 2026-12-24, #883)

**I en cloudsession:** bøger, stamtavlefiler og udtræk ligger i det private repo `johanreventlow/danmarks-adels-aarbog-kilder` (`boeger/`,
`stamtavle/`, `work_praesensliste_*/`). Tilføj det med `add_repo` (adgang `push`), læs dets `CLAUDE.md`, brug dets mapper i kommandoerne nedenfor, og
push til dets `main` efter hvert trin. Import til databasen sker kun fra projektejerens Mac.

Koncept: `docs/superpowers/specs/2026-12-24-praesenslister-koncept-design.md`. Resultat og mangelliste:
`docs/evidensbaseret-genimport/praesenslister-forundersoegelse/README.md`.

1. `ocr_forbered.py` (daa-extract) laver sidebilleder af siderne på allowlisten. Én Claude-læser (Opus) læser dem efter
   `ocr_laesning_brief.md` og `references/laesning-tillaeg.md` til `laesning/opus/`. `presens_tekstlag.py <liste> --ud <liste>/kontrol` holder
   læsningen op mod PDF'ens tekstlag; Claude ser de udpegede linjer (og `⟨?…⟩`) efter på `ark-N.png` → `verificeret.txt`. Tjek selv, at
   afsnittets første og sidste linje er med. Skal over 30 % af linjerne ses efter, er tekstlaget for dårligt: brug to læsere (`ocr_sammenlign.py`).
2. `presens_parser.py` deler teksten i poster med familiebånd. Bogens trykfejl og fejlplacerede poster rettes kun i
   `rettelser.json`, hver med en grund. Den skal ende med 0 ulæste linjer og 0 afvigelser.
   `FORAELDERS_DOEDSKORS_TVIVL`: et dødskors i forældrenes note kan være ægtefællens, så ingen er læst som død. Slå op på siden.
   Er det forælderens eget, så ret både `doed` og `afdoed` for forælderen; ellers godkendes afvigelsen med en grund.
3. Et uafhængigt syn: læsere, der ikke ser parserens svar, bestemmer forælder, kuld og ægtefæller for alle poster.
4. `presens_sammenlign.py` kobler personer på tværs af lister og stamtavle og fordeler forskellene på fem udfald. Afgørelser og
   forklarede forskelle står i `kobling.json`. `ubrugte_koblinger` er dem, der nævner en post uden for kørslen; andet end 0 er som regel et
   forkert id eller en liste, der mangler.
   **Dødslister** (`work_doedslister/`) læses på samme måde som i trin 1. `doedsliste_parser.py 1997-99=<fil> … --ud doedslister.json` tager alle
   årbøger på én gang, så en person, der står under to slægter eller i to årbøger, får ét nummer (`person`).
   En ældre stamtavle med børneflokke (1948, 1929) oversættes først: `flok_til_clean.py poster.json vielser.json --ud clean.json`.
5. `presens_eksport.py` skriver importklare filer uden bopæl.
6. Tillægget (design: `docs/superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md`) afgør, hvad listen betyder for dem, vi
   har. Listerne tages én ad gangen, den ældste først, og `sammenligning.json` skal rumme stamtavlen (`--gammel-stamtavle`) og alle listerne:

   ```bash
   S=.claude/skills/daa-presens/scripts
   python3 $S/presens_basis.py clean.json --udgave daa:1939 --sammenligning sammenligning.json --ud basis-0.json
   python3 $S/presens_tillaeg.py <liste>/importklar.json --poster <liste>/poster.json --basis basis-0.json \
     --sammenligning sammenligning.json --ud <liste>/tillaeg.json
   python3 $S/presens_tillaeg_ark.py byg <liste>/tillaeg.json --eksport <liste>/importklar.json --basis basis-0.json --ud <liste>/tillaeg-ark.html
   # kort? svar i arket, og del svarene; blev »samme person« valgt, står det i kobling.json: kør da trin 4 igen med --rettelser kobling.json
   python3 $S/presens_tillaeg_ark.py svar <liste>/tillaeg.json arksvar.json --kobling kobling.json --ud-svar svar.json --ud-kobling kobling.json
   # lav planen igen med svarene, og byg arket igen; gentag, til der ingen kort er
   python3 $S/presens_tillaeg.py <liste>/importklar.json --poster <liste>/poster.json --basis basis-0.json \
     --sammenligning sammenligning.json --svar svar.json --ud <liste>/tillaeg.json
   # godkend eller afvis hver del i arket; først da laves det, næste liste holdes op mod
   python3 $S/presens_tillaeg_ark.py godkend <liste>/tillaeg.json godkendelse.json --eksport <liste>/importklar.json \
     --poster <liste>/poster.json --basis basis-0.json --sammenligning sammenligning.json --ny-basis basis-1.json
   ```

   Basis-1 rummer kun det, der bliver skrevet: en afvist person eller oplysning findes ikke i den, så næste liste spørger igen. Et svar, der ikke
   længere rammer et kort, eller som peger på noget, der er væk, stopper ikke planen, men står øverst i arket, og kortet stilles igen. Det gælder
   også alle svar om en person, hvis kobling er rettet. Planen må ikke rettes i hånden (`PLAN_AENDRET`). `KOBLET_MED_SIN_EGEN_FAMILIE:<post>`
   betyder, at en person er koblet sammen med sin egen forælder eller ægtefælle eller med overhovedets søskende: ret `kobling.json` (`samme` eller `forskellige`).

7. Tillægget til databasen (tillægskernen, #883). Kræver, at kernen er lagt i databasen, og at projektejeren har sagt ja til netop denne import. Vejen
   skriver kun om personer, vi allerede har; **nye personer og nye børn kan den ikke endnu**, og en post kan kun få forslag én gang, så vent med en
   liste, der har nye personer, til de kan komme med (Reventlows seks lister har ingen). Hele rækkefølgen, med de kald til databasen, der mangler her, køres i `tests/sql/import-kontrol/tillaeg_ende_til_ende.py`:

   ```bash
   K() { python3 $S/presens_kernark.py "$@"; }
   # først bopælen: et menneske læser alle poster i filen og svarer i den (se nedenfor); uden den er der ingen plan og intet manifest
   python3 $S/presens_forslag.py bopael <liste>/importklar.json --poster <liste>/poster.json --ud <liste>/bopael.json
   python3 $S/presens_forslag.py plan <liste>/importklar.json --poster <liste>/poster.json --bopael <liste>/bopael.json --ud <liste>/plan.json   # med udeladte: --foer <eksport uden --udelad>
   python3 $S/presens_forslag.py profiler <liste>/plan.json --navn <navn> --citat 'DAA …, s. {page_from}' --praedikater … --ud <liste>/profiler.json
   python3 $S/presens_forslag.py manifest <liste>/plan.json --trin kilde|klausul|persona|forslag --profiler … --source-id … --import-id … --ud …
   psql … -v import_id=… -f $S/presens_omtaler.sql | K gem --ud <liste>/omtaler.json                 # før trin persona, som får --omtaler
   K noder <liste>/plan.json --eksport <liste>/importklar.json --ud <liste>/noder.json
   psql … -v stamtavle=… -v noder="$(cat <liste>/noder.json)" -f $S/presens_kendte.sql | K gem --ud <liste>/kendte.json
   K personer <liste>/plan.json --eksport <liste>/importklar.json --kendte <liste>/kendte.json --ud <liste>/personer.json
   psql … -v import_id=… -v personer="$(jq -c '[.personer[].person_id]|unique' <liste>/personer.json)" \
     -v steder="$(jq -c '[.vielser[].sted|values]|unique' <liste>/plan.json)" -f $S/presens_visning.sql | K gem --ud <liste>/visning.json
   psql … -v import_id=… -v maal="$(jq -c .maal <liste>/visning.json)" -f .claude/skills/daa-extract/scripts/tillaeg_forslag.sql | K gem --ud <liste>/forslag.json
   ARK=(<liste>/plan.json --profiler <liste>/profiler.json --forslag <liste>/forslag.json --visning <liste>/visning.json --personer <liste>/personer.json)
   K byg "${ARK[@]}" --ud <liste>/kernark.html                                                               # til en browser
   K spoergsmaal "${ARK[@]}" --ud <liste>/spoergsmaal.txt --skabelon <liste>/kernesvar.json                  # det samme uden browser
   K ark "${ARK[@]}" --svar <liste>/kernesvar.json --ud <liste>/kerneark.json --begrundelser <liste>/afgoerelser.txt
   # lige før udgivelsen, med et nyt svar fra presens_kendte.sql:
   K efterse <liste>/plan.json --eksport <liste>/importklar.json --kendte <liste>/kendte-nu.json --personer <liste>/personer.json --ark <liste>/kerneark.json
   ```

   Derefter bygges pakken (`build_import_manifest.py --tillaeg`), prøves (`apply_reimport.R --dry-run`) og skrives (`--apply`).

   - **Gem aldrig basens svar med `>`:** filen ville kunne læses af andre. `gem` skriver den privat (0600), afviser et tomt eller afbrudt svar og en mappe,
     git følger (`ARK_MAPPE_I_GIT`).
   - **Bopæl afgøres i `bopael.json`, før det første manifest.** Hele bogteksten går i basen med `--trin kilde`, så et spørgsmål i arket ville komme for sent. Filen
     rummer alle listens poster med nummer, side og netop den tekst, der sendes. At posten har en klamme, beviser ikke, at bopælen står i den: læs dem alle.
     - Under `traef` står hvert mistænkeligt sted for sig: noget, der ligner en adresse, et telefonnummer eller en mail, og hvert ord i en titel eller stilling, der også
       står i en klamme et sted i listen. Hvert skal have `"svar": "ikke bopæl"` og `"hvem"` (`FORSLAG_LIGNER_BOPAEL:<poster>`, `FORSLAG_BOPAEL_UDEN_HVEM:<poster>`).
     - Når alle poster er læst, skrives øverst `"svar": "læst, ingen bopæl uden for klammerne"` og `"hvem"` (`FORSLAG_BOPAEL_IKKE_LAEST`).
     - Er noget en bopæl, så skriv `"svar": "bopæl"` ved posten eller træffet. Planen stopper med `BOPAEL_UDEN_KLAMME:<poster>`: sæt den i klamme i `rettelser.json`, lav
       eksporten igen, og begynd forfra med `bopael`.
     - Svaret gælder netop den tekst; ændres én post, skal listen læses igen (`FORSLAG_BOPAEL_GENNEMSYN_GAMMELT`). Planen bærer svarene, og hvert manifest prøver dem igen,
       både adresser og ord fra en klamme.
   - **`FORSLAG_ANTAL_AEGTESKABER`, `FORSLAG_M_UDEN_PUNKTUM:<post>` og `FORSLAG_UMULIG_DATO`:** parseren har tabt et ægteskab eller en ægtefælle (»m« uden punktum), eller bogen har
     en dag, kalenderen ikke har. Se efter på siden, og ret i `rettelser.json`.
   - **`FORSLAG_FORAELDRE_UDEN_PARENTES:<post>`:** »søn af« eller »datter af« står uden for en parentes, så faderens fødsel kan være læst som personens. Se efter på siden, og sæt
     noten i parentes i `rettelser.json`. `FORSLAG_ORDTRAEF` er en intern kontrol; ses den, så meld det.
   - **`FORSLAG_FLERE_FOEDSLER:<post>` og `FORSLAG_SAMLEVER:<post>`:** der står mere end ét fødselstegn uden for parenteser i en persons eget stykke, eller ordet
     »samlever« står i posten. Så kan parseren have givet personen en andens fødselsdag. Se efter på siden; er den ene fødsel forælderens, så sæt forældrene i parentes i `rettelser.json`.
     En samlever kan vejen ikke skrive endnu: meld posten.
   - **Svarfilen** er `{plan_sha256, svar, spoergsmaal, hvem, begrundelser}`. `spoergsmaal` er teksten ved hvert id fra skabelonen; ret den ikke, for et svar ved et andet
     spørgsmål stopper (`SVAR_ANDET_SPOERGSMAAL:<id>`). `hvem` er en rolle eller initialer og skal være udfyldt. Svarene gælder kun den udgave af arket, de er
     givet på (`SVAR_ANDEN_VERSION`); et ubesvaret kort eller en gruppe uden svar stopper (`KORT_UBESVARET:<id>`), og et nej til en gruppe betyder »lav arket om«
     (`ARK_IKKE_GODKENDT`). Et nej til »Er det samme person?« holder personen ude, og de andre spørgsmål om personen falder væk. Uden browser gælder netop de samme
     regler. `afgoerelser.txt` siger, hvad der blev spurgt, svaret og begrundelsen, og det, der så bliver skrevet og ændret; den rummer data om nulevende og må aldrig i git.
   - **Arket spørger »Er det samme person?«**, når navn eller fødsel ikke er bekræftet begge steder, når årene strider, når bogens forælder er koblet til en anden end vores
     forælder, når antallet af ægteskaber er forskelligt, og når kun navnet peger på en ægtefælle. Hellere et spørgsmål for meget end en oplysning på en forkert person.
     - En fødsel eller vielse bekræfter kun, når årstallet er smalt på begge sider (højst ét år mellem mindste og største). »1950-90« bekræfter ingenting.
     - Et andet antal ægteskaber giver intet spørgsmål, når hele fødselsdagen eller hele vielsesdagen er ens.
     - Kortet viser altid bogens forældre ved siden af vores. Kender vi ikke vores, eller er bogens ikke koblet, står det der, men det giver ikke et spørgsmål alene.
     - Er der mindst fire ægtefæller, hvor kun navnet passer, står de i `spoergsmaal.txt` i én tabel med bogen og os side om side. Hver har stadig sit eget svar.
   - **»Ikke koblet« i arket** og `ikke_koblet` i `personer.json` er de poster i listen, der ikke er fundet hos os; intet skrives om dem. Se listen igennem, før der svares. Skulle
     en af dem være fundet (fx »Frederik« og »Friederich«), så se efter i `sammenligning.json`, ret `kobling.json` (`samme`), og kør trin 4, 5 og resten igen.
   - **`KORT_LOVEDE_ANDET:<id>`:** svarene giver tilsammen noget på siden, som kortet ikke har vist. Det er arket, der ikke har regnet alle kombinationer ud, ikke svarene; meld det.
   - **`GENKENDT_PAA_EN_ANDEN:<post>`:** en ægtefælle er genkendt på en anden hovedperson end den, posten nu er koblet til. Ret også ægtefællens `person_id` og `genkendt_paa` i `personer.json`, eller tag hende ud.
   - **Er en person forkert koblet**, så ret `person_id` under `personer` i `personer.json` (lad `fundet` stå), og lav `visning.json`, `forslag.json` og arket igen.
   - **`KOBLING_FLYTTET:<post>`** fra `efterse`: stamtavlens post er koblet til en anden person, siden arket blev lavet. Lav `kendte.json` og alt efter den igen.
   - **En liste kan ikke rettes og køres igen.** Er listens kilde først skrevet i databasen, stopper en ny læsning af SAMME kilde med `RECORD_HELPOST_AMBIGUOUS`:
     posten har allerede en tekst, og basen vil ikke vælge mellem to. Gør derfor teksten helt færdig (trin 1-5, `bopael.json` besvaret og en plan uden stop) før det første manifest.
     Fejl, der findes bagefter, rettes i Redaktion.
   - **Fortryd den nyeste liste først.** Ligger liste 3 oven på liste 2, kan liste 2 ikke fortrydes, før liste 3 er det. Vent derfor med næste liste, til den forrige er set efter.

### Holde en slettet person ude af en liste (#883)

Design: `docs/superpowers/specs/2026-12-25-sletning-af-bogtekst-design.md` afsnit 6. `poster.json` ændres ikke; eksporten bestemmer, hvem der
er med.

- Arket spørger (`TIDLIGERE_SLETTET`), når en ny står i samme rolle til en kendt som en slettet tekst (`basis.slettede`). Svaret »Nej, hold
  personen helt ude« er intet svar i `svar.json`: kør `presens_tillaeg_ark.py svar … --eksport <liste>/importklar.json --udelad
  <liste>/udelad.json`, og kør derefter eksporten igen med `--udelad <liste>/udelad.json`. De øvrige svar gælder stadig.
- `udelad.json` er `{format: "daa-presens-udelad/1", udgave, tekst_sha256, poster, personer, stykker, daekkede}`. En person med egen post tager
  hele posten med sig. Står personen kun i en andens post, skal dens stykke i `stykker` (bliver til `[udeladt]`):
  `python3 $S/presens_udelad.py <liste>/importklar.json --find <noegle>` giver positionerne (lav filen uden `--udelad` først). Ved
  `UDELAD_FLERTYDIG` sættes stykket i hånden ud fra bogen. `daekkede` bliver til `█` med samme længde.
- `UDELADT_STAAR_STADIG:<kode>:<poster>` standser, til det er rettet eller set efter:
  - `FULDT_NAVN`: personens fulde navn står der endnu. Ret stykkerne, eller udelad også den node, hvor personen er nævnt. Kun når bogen
    viser, at det er en anden med samme navn, gives posten med `--navnebror <record_key>`.
  - `DATO`: en af personens fulde datoer står i den post, personen stod i. `STYKKE`: et stykke tager ikke hele værdien med. Begge rettes
    altid i `udelad.json`.
  - `GENNEMSYN`: et fornavn, årstal eller sted står i posten, eller der er klippet i dens tekst (en skilsmissedato eller forældre læses
    ikke som egne værdier og kan kun ses). `presens_eksport.py … --gennemsyn <privat fil>` skriver teksten i de berørte poster. Læs den, og
    kør igen med `--set-efter <record_key>` for hver, der er i orden. Slet filen bagefter; den kan rumme netop det navn, der skal væk. Regn med 5-7 poster pr. person i en liste som Reventlows.
  Andre slægtsnavne end de faste gives med `--slaegtsnavn`. Rettelser og trykfejlsnoter følger ikke med i en post, der er klippet i.
- `UDELADT_ANDEN_NODE:<noegle>` fra planen: personen står også i en andens post og ville komme ind som ny. Udelad den node også.
- En færdig JSON- eller JSONL-fil prøves for sig: `presens_udelad.py <eksport uden --udelad> --udelad udelad.json --efterproev <fil>`.
  `NOEGLE` betyder, at personens nøgle står i filen. Arket (HTML) laves af planen; prøv planen, og byg arket igen.
- **Kendt grænse:** forbogstaver (»A.O.«) og helt andre stavemåder findes ikke. Læs bogens side, når nogen slettes.

**Efter en sletning: find sporene på computeren.** Værktøjet læser kun og sletter aldrig noget selv; det viser sti og `navn`, `noegle` eller
`side` (alle filer for de PDF-sider, posten kan stå på, og udgavens `verificeret.txt` og `rettelser.json`, fordi en scannet læsning kan have stavet
navnet anderledes), aldrig navne eller tekst:

```bash
python3 $S/presens_spor.py <arbejdsmappe> <basisfiler uden for mappen> --noegle <record_key> [--noegle …]
```

Står personen i flere lister, gives nøglen fra hver. Kør det på hver kopi af mappen: projektmappen, eventuelle worktrees
og det private kilderepo. I kilderepoet gemmer git også de gamle udgaver, så dér skal historikken renses, ikke kun filen. Projektejeren sletter listens mappe, når listen er importeret og dens fortrydelse
lukket; bogen kan læses igen med `udelad.json`.

**GDPR-ramme:** kun Claude læser siderne, og kun dem på allowlisten. Listen handler om nulevende, så intet af den må i git, issues, PR'er eller
tests, og hvem der kan se nulevende i appen, ændres ikke (invariant 8).

Værktøjerne viser kun antal; navne og datoer står i private filer (0600) i `work_praesensliste_*/`.

## Ældre pipeline (erstattet; brug den ikke til nye lister)

```
PDF ──①pdftotext──> raw.txt ──②segment_presens.py──> blocks.json (per gren)
   ──③rekonstruktion per gren──> extracted/gren-N.json ──④validate_presens.py──> {clean,review}
   ──⑤load_presens.R (append)──> Supabase   (HISTORISK: scriptet er lukket)
```

### ① + ② Tekst + grov segmentering (deterministisk)

```bash
.claude/skills/daa-extract/scripts/extract_text.sh "<pdf>" <fra> <til> > work_presens/raw.txt
python3 .claude/skills/daa-presens/scripts/segment_presens.py work_presens/raw.txt \
  --family <Slægtsnavn> > work_presens/blocks.json
```

Segmenterer i **gren-blokke** (`N. GREN`), bærer linje + sider. Slægtskabs-
sektions-headers (SØSTRE …) bevares i blok-teksten — LLM'en bruger dem.

### ③ Rekonstruér relations-træet (kun Claude)

> **GDPR-ramme (decisions 2026-12-24, #883; CLAUDE.md invariant 8).** Den trykte præsensliste må læses og udtrækkes af
> Claude (også Claude-subagenter), men **ingen anden leverandør**, heller ikke Codex i et review.
> - Kun sider, der står på allowlisten `MODEL_TILLADTE_SIDER` i `ocr_forbered.py`. Alle slægters
>   præsenslister og dødslisterne i de seks årbøger 1997-99 til 2012-14 er frigivet (decisions 2026-12-25, #630); en ny årbog kræver en ny post i `docs/decisions.md`.
> - Udtræk ligger i `work_praesensliste_*/` (gitignoreret, 0600). `work_presens*/` er fortsat spærret og røres ikke.
> - Tilladelsen gælder bogens tekst, ikke nulevendes rækker i prod. En sammenligning med prod viser kun antal og id'er.
> - Bopæl bliver i det lokale udtræk og gøres ikke klar til import. Børn kommer med.
> - Trin ⑤ (`load_presens.R`) er den gamle vej. En ny liste går gennem evidenskæden, som endnu ikke kan oprette levende
>   personer; se konceptet i #883.

Kontrakten nedenfor beskriver, hvad rekonstruktionen skal levere, uanset hvem der laver den.

For **hver** gren-blok: udtræk personerne til ét JSON-objekt
`{linje, gren, personer:[…]}` efter `references/presens-schema.json`. Den
flade `personer[]`-liste rekonstruerer træet via `foraelder_lokal_id` (peger
på et andet `lokal_id` i samme blok). Strukturen kommer fra nesting
(a./1)/a)/(1) + `Børn:`/`Søn:` + `af 1./2. ægteskab:`).

Rekonstruktionen bygger på blokkens `raw_text`, `linje`, `gren` og hele
`docs/daa-presens-archetype.md` (især §3 fælder og §4 OCR-tolerance).

Centralt:
- **OCR-rens navne** ("C hristian"→"Christian"), tolk `f`/`j` som dødsdagger.
- **Forældre/svigerforældre** fra `(søn af …)`/`(F.: …)` = `foraeldre_note`/
  `partner_foraeldre`-tekst, ALDRIG nye person-poster.
- **Køn** udledes af titel (Greve/Komtesse) og søn/datter.
- Kollaterale sektioner: sæt `relation_til_hoved` (søster/farfars farbror/…).

Gem ét objekt per gren til `work_presens/extracted/gren-<N>.json`.

### ④ Validering (OCR-tolerant)

```bash
python3 .claude/skills/daa-presens/scripts/validate_presens.py \
  work_presens/blocks.json work_presens/extracted/ \
  --clean work_presens/clean.json --review work_presens/review.json \
  --advisory work_presens/advisory.json
```

Tjekker STRUKTUR (forælder-links gyldige, lokal_id unikke, køn sat, ordinaler
stigende). Dato-verbatim er **advisory, ikke blokerende** — OCR gør streng
match upålidelig. Flaggede blokke loades ikke før review. stderr viser kun antal og
regelkoder; navne, datoer og lokal_id'er står kun i `review.json`/`advisory.json` (E2).

### ⑤ Load (append) til Supabase (HISTORISK, scriptet stopper med en besked)

```bash
# prøvekørsel: hele loaden i én transaktion, rulles tilbage
Rscript .claude/skills/daa-presens/scripts/load_presens.R work_presens/clean.json "DAA 2012-2014" --dry-run
Rscript .claude/skills/daa-presens/scripts/load_presens.R work_presens/clean.json "DAA 2012-2014" --jeg-mener-det
```

**Append som default** (ingen TRUNCATE): præsenslisten er en ny `source` der
sameksisterer med stamtavle-data; id'er allokeres fra `MAX(id)`. Scriptet skriver
til prod: `--jeg-mener-det` (eller `--dry-run`) er obligatorisk, og ukendte flag afvises.
Findes en præsensliste-kilde med samme udgave allerede, stopper loaderen før første
skrivning (review 37, E6): en genkørsel ville dublere alle levende personer.
`person.visning_*` skrives af databasens triggere, aldrig af loaderen (E5, invariant 4). `--reset` er
fjernet (review 2026-10-27, fund 1c-01) — start forfra ved restore af et dump.
Loader personer (`levende=TRUE`) + fakta + forælder-barn/ægtefælle-familier +
kollateral-relation til gren-hoved.

**Forældrefamilie-slot (Problem 2):** hver 'barn'-række ledsages af `member_evidence()`
(slot-`fact('forældrefamilie')` + `assertion(objekt=familien)` + citation + afklaret
conclusion), så slægtskabet er evidens-komplet på tværs af udgaver. **Kræver migreret DB**
(`assertion.objekt_type/objekt_id` + `family_member`-EXCLUDE) — se daa-extract SKILL §⑤.

## Principper

- Præsensliste = én `source` (`slags='præsensliste'`); forenes med stamtavler
  via evidenslaget. Identitetssammenkædning (samme person i stamtavle +
  præsensliste) holdes pragmatisk i PoC.
- Nulevende-data: `person.levende=TRUE`; synligheden styres af RLS (invariant 8).
- `work_presens/` er en ældre git-ignoreret arbejdsmappe med PII: commit den aldrig, og læs den
  ikke i en agent-session. Nye udtræk ligger i `work_praesensliste_*/` (se trin ③).
