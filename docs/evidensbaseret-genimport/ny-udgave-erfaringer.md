# Hvad en ny udgave koster — erfaringer fra 1939 gennem den fælles kæde

Levende note, der skrives efter hvert delskridt i trin 6 (projektejerens ønske 2026-10-30). Formålet er at give
beslutningspunktet efter trin 6 (`docs/decisions.md` 2026-10-28; roadmap trin 7a/7b) et konkret grundlag for, hvad
det koster at føre en ny årbogsudgave igennem kæden. Det er **ikke** en opskrift eller et værktøj. Skalering
planlægges ikke før beslutningspunktet. Målarkitekturens krav står uændret: kun profil, kontrolleret vokabular og
dokumenterede mappingregler må ændres (`teknisk-maalarkitektur.md`, »Generalisering er først bevist, når …«).

Hvert afsnit sorterer erfaringerne i tre bunker:

- **Målt:** hvad der skulle måles på udgavens tekst, før der kunne besluttes noget.
- **Indstilling:** hvad der blev løst i profilen (data). Det skal gentages for hver ny udgave.
- **Ny fælles kode:** hvad profilen ikke kunne udtrykke. Mekanismen er generel og kan genbruges, men en ny udgave med
  en ny slags afvigelse vil koste det samme igen.

Sidst i noten: **Faste omkostninger pr. udgave** og **Faldgruber**.

## 6a — klausuler, helpost-regel og kildetekst-revision (2026-10-29/30)

Spec: `docs/superpowers/specs/2026-10-29-trin6a-klausuler-og-kildetekst-revision-design.md`. DB-delen er merget
(#281); scripts-delen er i PR 2.

### Målt

- **Tør kørsel af segmenteringen** på de 584 helposter med 2018-20's regler (kun antal; spec §2.2): klausuler pr.
  post, brud på mellemrumsreglen, ukendte forkortelser, sideombrud og orddelinger.
  - Granulariteten svarede til 2018-20's (ca. 1,7 klausuler pr. post). Bogens sætningsmønster var altså ikke
    problemet.
  - 77 poster krydser et sideskift; 48 af ombruddene står midt i en sætning. 641 orddelinger ved linjeskift.
- **Ukendte forkortelser:** tokentælling efter reglerne. 15 forkortelser med mindst 3 forekomster blev taget ind;
  `unknown_abbreviation` faldt fra 324 til 62 klausuler, og 3 forkerte opdelinger forsvandt (1028 → 1025 klausuler).
  Ordenstal, initialer, bynavne og tvetydige enkeltbogstaver blev holdt ude ved skøn.
- **Røgtest:** 2 × 20 tilfældige poster om personer død før 1800 blev læst klausul for klausul. Første runde fandt
  fejlsnit, som tokentællingen ikke kunne se (`Aarb.`, `Kbhvn.`, dato og herred i parentes eller efter bindestreg);
  anden runde kun enkeltstående. Rettelserne fjernede 71 forkerte opdelinger (1025 → 954 klausuler) og halverede
  næsten `unbalanced_parentheses` (126 → 74). Tokentællingen alene var altså ikke nok; læsningen var nødvendig.
- **Records og forekomster:** 592 records, 584 med en helpost og 8 uden. En record kan have flere forekomster, så
  det skulle afgøres, hvilken der er personens egen post.
- **Renditionens fingeraftryk** (`raw_text_sha256`) blev bekræftet mod en eksport fra prod-kopien.

### Indstilling (profil)

- `clause_rules` (`clause-rules-1939-v1`): terminatorer inkl. `".\n"` og `";\n"`, `gap_charset` med linjeskift,
  forkortelseslisten, mønster for sidemarkøren `### PAGE n ###` og for mulig sidestøj.
- `text_form` = `raw` (B7): 1939 bruges som den står i OCR-renditionen; 2018-20 renses for sidehoveder
  (`folded_projection@…`). Formen erklæres pr. udgave, og writeren tjekker den.
- `helpost_observation_kind` = `person`.
- `rendition_metadata` (udgave, rendition-art) og `expected_counts` (584 klausul-evidenser).
- Profilen hæves (1.1.0 → 1.2.0), når røgtesten ændrer reglerne, så ledgeren kan skelne regelsættene.

### Ny fælles kode

- **Sidemarkør og mulig sidestøj som valgfri regler** i segmenteringen (`clause_segment.py`). Uden reglerne er
  2018-20's resultat byte-identisk.
- **Rå tekstform** i klausul-manifestet og et offset-tjek i DB-writeren (`CLAUSE_EVIDENCE_RAW_OFFSET_MISMATCH`).
  Tekstformer er en lukket liste; en ny form kræver kode, og ukendte former afvises (`CLAUSE_TEXT_FORM_UNSUPPORTED`).
- **Helpost-reglen** (`private.record_helpost_status`): basen vælger helposten for records med flere forekomster;
  eksporten følger den.
- **Tekstversioner af helposten og kildetekst-revision.** Bygget for 2018-20's 11 A6b-poster, men generelt:
  en udgave kan senere få renset eller rettet tekst, uden at gamle klausuler mister deres tekst.

### Erfaring

1939's afvigelser var i **tekstens form** (OCR, sidemarkører, linjeskift), ikke i sætningerne. Indstillingerne var
billige at finde med den tørre kørsel. Den fælles kode var dyrere, men skulle kun skrives én gang. En udgave med PDF-
tekstlag (som 2018-20) vil sandsynligvis kunne nøjes med indstillinger; en ny OCR-kilde eller en anden opsætning
(fx to spalter) vil kræve ny kode. Det sidste er ikke målt.

## 6b — identitet: personas og publicerings-identitet (2026-10-31 til 11-02)

Spec: `docs/superpowers/specs/2026-10-31-trin6b-identitet-design.md`. Prod: ceremoni A og B 2026-11-01 (PR #285-#289, DCS §18);
ceremoni C (identiteterne) blev først kørt med 6c-1 den 2026-11-02 (DCS §20).

### Målt

- **Records og personer** (stand-in = prod efter 6a, spec §2.1): 592 records, 584 helposter, 8 uden helpost (6
  `structural_context`, 2 `cross_reference`). 563 helposter med publiceret narrativbinding, 21 uden. 8 personas fandtes
  (v50). **555 helposter skulle have persona.** Præcis én `person`-mention pr. helpost, men 1-5 forankringer (349 / 178 /
  45 / 11 / 1).
- **Kan 149b's migrering genbruges?** Tre gates målt på de 584 helposter: én forankring 349, `record_key` lig
  `person_external_id.record_key` 8, ingen publiceringsbinding 21; **alle tre: 0** (spec §2.2). 1939's gamle
  `record_key` har en anden form end evidenslagets. »Genbruges, hvor den gælder« gjaldt ingen post.
- **`samme_som` og navnefæller** (spec §2.3): 469 af 563 koblet til en 2018-20-person, 93 alene. 239 af 561 ikke-staged har
  en navnefælle i en anden klynge (103 har fem eller flere), så navn alene kan ikke afgøre dem. Alle 719 `samme_som` har
  `konfidens` NULL.
- **Generatorens input:** 1939's `person`-mention dækker hele posten (7 af 584 under 50 tegn, 115 over 400, op til 3.931),
  og 1939 havde ingen fortolkninger før 6c. Kørt som den var ville generatoren have sammenlignet en hel post med et navn.
  Årstal: 18 af 370 fødselspåstande havde `date_min/max`.
- **Kalibrering mod 2018-20** (`identitet-6b-kalibrering.md`): 587 accepterede identiteter som facit, 1.571 kontrafaktiske
  par; `controlMargin` 0,05 (mindste fejlfri værdi plus ét trin). Årstalsreserven fra `date_raw` løftede de 563 bundne
  personer fra 45 til 433 med mindst ét år i matcherens frames.

### Indstilling (profil)

- Profilrækken `daa-1939-publication-v1` (DCS §18); `year_fallback = date_raw-v1` og `controlMargin` i generatorens kørsel
  (kalibreringsrapport).
- Helpost-reglens profilværdi og navnenøgle `'1939:' || record_key` for personas (spec §2.2; 6c-1 §2.2 pkt. 2).

### Ny fælles kode

- **Publication-operationer** i den generelle writer: persona for en helpost og identitetskontrol/afgørelse. DDL-blok
  med 19 nye funktioner (5 `public.red_*`), 8 erstattede, 4 indekser og en constraint-trigger (DCS §18).
- **Generator 1.2:** årstal fra `date_raw` og kandidatvisning; kalibrerings- og kortark-script (PR #286).
- **Genkørselsvej for C** efter fortrydelse (PR #287; DEC 2026-10-31).
- Codex-diffrunden (6B-01..05) gav rettelser i selve koden: C kræver hele kontrolmængden og READ COMMITTED, identitetsarket
  kræver sammenhængende input og loft i manifestet, generatorversionen i kørslens config (commits 2026-10-31).

### Erfaring

6b var det første delskridt, hvor 1939 ikke kunne bruge en eksisterende mekanisme uden ændring: migreringsvejen fra 149b
passede på 0 af 584 poster, og generatoren forudsatte, at en mention er et navn. Begge fund kom af en måling på stand-in'en
før specen blev skrevet, ikke af en kørsel. 555 personas og de 8 gamle blev skrevet på én dag, men **identiteterne (C)
kunne ikke afgøres før runneren havde lagt fortolkninger** (navn og årstal), så 6b's endelige leverance faldt ind i 6c-1.
En ny udgave bør regne med, at »identitet« og »fortolkning« deler kritisk sti.

---

## 6c — fortolkning, rettelse og binding (2026-11-01 til 11-08)

6c blev delt i tre (DEC 2026-11-01 og 2026-11-02), og 6m blev indsat mellem 6c-2 og 6c-3 (DEC 2026-11-06). Begrundelse for
delingen: én samlet 6c ville have samlet syv leverancer bag én spec, så intet kom i prod før alt var færdigt.

### 6c-1 — runneren på 1939 og 6b's identiteter (prod 2026-11-02)

Spec: `…/2026-11-01-trin6c1-runner-og-identitet-design.md`; PR #290-#295; DCS §19, §20; pilotrapport `runner-1939-pilot.md`.

#### Målt

- **Hvad virkede ikke for 1939** (spec §2.2): forslagswriteren afviste 235 af 584 helposter (kræver præcis én forankring);
  runner-input koblede persona på `persona_key = record_key`, men 6b's nøgle er `'1939:' || record_key`, så alle 555 fik tom
  `persona_id`; eligibility-ledgeren fandt hovedperson via `person_external_id.record_key` (8 matcher); runnerens
  kvotefejl blev klassificeret `unknown`; profilen `daa-1939-v1` havde ingen prompt.
- **Eligibility** (spec §2.3, prøveregel): streng tekstregel (årstal ≥ 1915 et vilkårligt sted) udelukker 63 og tillader
  500; alternativ regel 28/535. Restrisiko (en levende slægtning nævnt uden årstal) accepteret (DEC 2026-11-01).
- **Pilot** (2026-11-01, 30 poster): 163 gyldige claims, 0 fejl, 0 `tool_use`; **13 af 176 claims afvist (7,4 %) mod
  2018-20's 5,1 %**; 557.079 input-tokens; første forsøg 30/30 `unknown` med 0 tokens, fordi `codex` på PATH var en
  terminal-shim, Seatbelt-profilen spærrer. Fuld kørsel anslået fra piloten til ca. 8,7 mio. input-tokens (18.600 pr. post)
  mod 2018-20's 6,2 mio.; det faktiske forbrug står ikke i de læste kilder (ukendt).
- **C's kort:** øvelsen gav 550 kort; efter retning 2 (C3-bindingen bliver identiteten) 124 kort (stikprøve 20) på 553
  elementer.

#### Indstilling (profil)

- Eligibility-politikken `exclusion-1939-v1` (500 `eligible`, 92 udelukket: 63 privatlivsregler, 21 uden publiceret
  binding, 8 uden helpost).
- Runnerprofil `daa-1939-v2` 1.4.0, prompt 1.1.0 (navneregel: titel og »til <gods>« ude af navnet; »var †[dato], da …«),
  model `gpt-5.6-terra`; forslagsprofil `daa-1939-interpretation-proposal-v1` (DCS §19).

#### Ny fælles kode

- Forslagswriteren følger helpost-reglen (DDL, ceremoni A); runner-input kobler persona via den primære mention; runnerens
  kvotefejl genkendes; kontrakt 1.4 (PR #291).
- Retning 2 for C (PR #293): klassifikator og writer ændret efter at øvelsen gav 550 kort. Fik en ekstra Codex-diffrunde
  (GO, 0 fund; DEC 2026-11-02, budgetoverskridelse).
- **Kortværktøjet** (lokalt, uden for repo'et): de renderede tekstkort var ubrugelige for et menneske (kun fornavn, »?–?«,
  intern record-id). Et læse-kun værktøj hentede bogtekst omkring posten, side, forældre/ægtefælle/børn og andre udgavers
  tekst og byggede en HTML-side (DCS §20).

#### Erfaring

Første udgave uden facit fra en tidligere indlæsning: runner, prompt og eligibility skulle alle tilpasses, og pilotens
afvisningsandel lå over referencen. Den dyreste del var **menneskets kortgennemgang** (124 kort, 123 S, 1 F, 0 U) og
værktøjet, der skulle til for at gøre den mulig. C's 553 identiteter gav efter ceremonien 13 personer med tom navnepåstand
(navnet tabt ved den oprindelige indlæsning; 10 stod på kortene), som måtte rettes bagefter (DCS §20).

### 6c-2 — 1939's fakta bundet til bogen (prod 2026-11-05/06)

Spec: `…/2026-11-02-trin6c2-1939-bundet-til-bogen-design.md`; runbook `docs/runbooks/trin6c2-prod.md`; PR #296, #297. Der
findes endnu ikke et DCS-afsnit for 6c-2 (DCS §21 nævner mangel); tal fra status og runbook.

#### Målt

- **Kontrolmodellens klassifikation af 1.248 forslag i kontrolfeltet** (spec §2.2): `MATCH` 544, `SKRIVEMAADE` 579,
  `REAL_DIFF` 100, `NO_FACT` 23, `NO_IDENTITY` 2. **Datoerne var et formatartefakt:** forslagsprompten skrev markøren med
  (`f. …`, `† …`), importens `date_raw` kun datoen. Efter fjernelse af markør og samling af mellemrum blev 481 af 579
  `MATCH`, 70 matchede kun hvis importens linjeskift midt i datoen også samles, 22 var stadig forskellige.
- Alle 100 `REAL_DIFF` har ét mål, og kun kilde 3 citerer det, så alle kan rettes.
- **Læserens tid:** `public_person_facts` kostede op til ~1,9 s for de tungeste personer mod anons 3 s, fordi hvert
  bindingstjek læser `interpretation_current` (~130 ms pr. kald i prod). Hver ny 1939-binding ville lægge til.
- **Øvelser på prod-kopi** (2026-11-04, runbook »Øvelse«): tre ydelsesfejl fundet, som hver ville have stoppet en prod-
  ceremoni (kvadratisk CTE-join 33 s → 0,4 s; rækkeeksport over 120 min → 11 s; bindingstælling uden `ANALYZE`).
- **Resultat i prod:** 1.106 forslag accepteret (1.073 maskinelt), 83 påstande rettet efter bogen (70 i 3b, 13 i ceremoni 4),
  25 forslag tilbage (23 uden faktum, 2 uden identitet) (status).

#### Indstilling (profil)

- Normaliseringsregler som data: `dato-markoer-v1` (574 kandidater) og `linjeskift-v1` (70 påstande) i ceremoni 3a/3b
  (runbook). Kontrolmodellens tærskler og klassifikations-SQL uændrede.
- Projektejerens fire svar på kortene (bogen har ret / databasen har ret / ved ikke / forkert person).

#### Ny fælles kode

- **Vej B:** set-baseret bindingstjek i `public_person_facts` (egen DDL-ceremoni; resultatet skal være identisk med før).
- **Deterministisk ny forslagsversion**, rettelsesvej med eksplicit mål (også titel), `unresolved` identitet gennem kort,
  én gældende binding pr. påstand; kontrol v2 og kortværktøjet ind i repo'et (PR #296, #297; spec §1.3 og §4).
- Runnerens fem trin og GO-koder bundet til commit og filer; dump krævet højst 12 timer gammelt før hver skrivning.

#### Erfaring

Her blev kontrolmodellen testet på en udgave uden gammel kobling, og **formatforskelle mellem forslag og importens tekst
udgjorde 579 af 1.248 forslag** uden at være reelle uenigheder. Normaliseringsregler som data løste det uden kode.
Ydelsesfejlene blev fundet kun fordi øvelsen kørte på en prod-kopi med prods indstillinger. Projektejerens kortarbejde:
planen var 150 felter på 119-120 personas (runbook), og resultatet førte straks til ønsket om modelhjælp (se 6m).

### 6m — modelgennemgang af 1939 (del 1 og 2, prod 2026-11-07)

Spec: `…/2026-11-05-trin6m-modelgennemgang-1939-design.md`; DEC 2026-11-05 (tekst fra 1939 må sendes til en model, fordi
bogens personer lever ikke) og 2026-11-06 (6m indsat); DCS §21, §22; PR #298-#304.

#### Målt

- Udgangspunkt: 592 records, 576 narrativer (ca. 166.000 tegn), 2.774 forslag (1.106 accepteret, 1.551 `proposed`, 63
  `rejected`, 54 `unresolved`); 1.526 forslag lå uden for 6c-2's kontrolunivers (spec §2). 6c-2's 150 kortfelter dækkede
  altså knap 6 % af forslagene.
- Modelgennemgang: 24 Opus-underagenter à 25 poster med sidebilleder (88 sider, 150 dpi); 592/592 poster og 2.774/2.774
  forslag besvaret. 651 tekstrettelser, 142 i tvivl, 241 markerede faktaforslag, 1.121 »manglende fakta« (DCS §21).
- Projektejerens svar: 606 L-svar (side 1-8 enkeltvis, side 9-15 ved samlet beslutning; DEC 2026-11-06).
- Del 2: klasser VERSION 56, BIND 23, RET_OG_BIND 14, SPÆRRET 4 (DCS §22).

#### Indstilling (profil)

- Intet profilindhold; gennemgangen er et værktøj med kilde-id som parameter. Rettelsernes vidneevidens
  (`menneske-laesning-v1`) er en fast kilde-/forfatter-markering.

#### Ny fælles kode

- Genbrugeligt gennemgangsværktøj (modelinput, svar, oversigt, ark).
- **`red_ret_forslag`** (DDL 6m-a): ny `proposed`-version med menneskets læsning af bogen; bindingskontrol udskudt til
  commit, så genåbnede 6c-2-afgørelser genbindes i samme transaktion; ny `red_decide_interpretation` og trigger
  `interpretation_forslag_binding` (DCS §22).
- Resultat: 268 narrativer revideret (`red_revider_publiceret_person_narrative_record`), 93 forslagsversioner, 14 påstande
  rettet, 37 afgørelser bundet; bindinger 1.106 → 1.136, rettelser 83 → 97.

#### Erfaring

Modelgennemgang mod sidebilleder erstattede, at projektejeren læste bogen linje for linje, og fandt OCR-fejl, der ellers var
svære at se (spec §1.6 og §2). Menneskets arbejde blev til 606 svar fordelt over to uger; kortrunden i 6c-2 kunne ikke
skalere. Gennemgangen blev først mulig, da DEC 2026-11-05 afgjorde, at 1939-tekst må til en model; en ny udgave med levende
personer i teksten (jf. invariant 8) ville ikke have haft den vej. Sidefund: 1939's datoer uden punktum efter dagen får
årsgrænser (»8 Okt. 1746«), som senere blev #409 (DCS §22; DEC 2026-11-07).

### 6c-3 — 2018-20's A6b-rest: første brug af kildetekst-revisionen (prod 2026-11-08)

Spec: `…/2026-11-07-trin6c3-a6b-resten-design.md`; `kildetekst-revision-6c3-prod.md`; DCS §23; PR #305, #307-#309.

#### Målt

- 10 poster, 58 nøgler der forældes (74 rækker), 16 bindinger der falder ud (9 assertion, 7 family) (spec §2.1).
- Fable-review af specen: NO-GO, 12 fund, bl.a. at komparatoren og ægteskabernes genbinding krævede DDL og at der manglede en
  kvitteringstabel (DEC 2026-11-07).
- Resultat: 10 tekstversioner, 75 nye forslag, afstemning 14 genbundet, 2 tilbagetrukket, 30 genfundet, 28 ikke genfundet;
  narrativ- og publiceringshash uændrede.

#### Indstilling (profil)

- 2018-20's eksisterende profiler (`daa-2018-20-source-text-revision-v1`); ingen ny profil.

#### Ny fælles kode

- Ny tabel `private.text_revision_reconciliation` (append-only) og writer; ændrede relation-persona-funktioner (DDL 6c-3a).
- Forælderark og afstemningsværktøj (PR #307). Vinduesvagt i den private runner efter Codex-diffreview.

#### Erfaring

Mekanismen fra 6a virkede på rigtige data, men **modelsvaret var ikke stabilt**: kørsel 1 alene gav 10 genbundne og 6 tilbagetrukne
kildehenvisninger, det sammensatte svar 14 og 2, og svaret blev sammensat pr. post efter en regel valgt efter kørslerne (DEC 2026-11-08; projektejeren
valgte A). Hvis genkørsel pr. post bliver normal, skal valgreglen fastlægges før kørslen. Kun 10 poster, men 1 dag fra
spec til prod, 3 reviews og to ceremonier; omkostningen er altså næsten uafhængig af antal poster.

---

## 6d — placement, medlemskab og relationer (2026-11-08 til 11-11)

6d blev delt i 6d-1, 6d-2 (senere 6d-2a og 6d-2b) og 6d-3 (DEC 2026-11-08, 2026-11-09). 6d-2b blev indsnævret til en
tilbagetrækning uden kode.

### 6d-1 — overskrifter, placement og medlemskab (prod 2026-11-09)

Spec: `…/2026-11-08-trin6d-placement-relationer-medlemskab-design.md`; `placement-6d1-prod.md`; DCS §24; PR #310-#311.

#### Målt

- Records: 349 `person`, 72 `marriage`, 101 `fact`, 62 `relationship`, 6 `structural_context`, 2 `cross_reference`. 0
  `header_*`-observationer for 1939 (2018-20: 5/61/99/101). Overskriftstyper hardkodet fire steder. 1939 er bygget om
  grene og slægtled, ikke linjerne I-V; løbenumre er gruppelokale (spec §2).
- **Calamari-renditionen har mistet centreringen:** grammatikken finder 5 linjeoverskrifter, 5 slægtled og 0
  gruppe-romertal, hvor raw.txt har 6, 48 og 75 (DEC 2026-11-08, Gate A). Tekst genfindes dog: linje 6/6, slægtled
  44/48, gruppebeskrivelser 68/77, romertal 29/75.
- Records uden nummereret post: først målt 37 via Calamari, efter raw.txt-segmentering 83 (18 oversigtsposter, 18
  stamfædre, 4 med OCR-ødelagt nummer, 43 uparrede); endelig 53 efter oversigtszoner (DEC 2026-11-08 og 2026-11-09).
- Kortrunden: 66 kort (20 K, 21 GK, 20 SK, 5 NK); Opus enig på 54, projektejeren besvarede 12 undtagelser og 5 kontroller
  (DEC 2026-11-09).
- Generalprøven fandt tre fejl (helpost-regel, henvisningspost, staged biografier) (DEC 2026-11-09).
- Resultat: 528 af 592 records placeret (414 maskinelt, 114 via kort), 138 overskrifter, ledger 528 `mapped` + 48
  `retained_legacy`, 441 `corroborated`, 3 `conflict`. De 64 uden placement: 53 uden nummereret post, 7 ikke parret, 3 ikke
  alignet, 1 nummer tabt.

#### Indstilling (profil)

- 1939's linjeskema med 8 grene som entries, hver med præcis én `canonical` linje; overskriftsmønstre i profilen med
  raw.txt som guide og `CALAMARI_R6_TO_PDF_V1` (592/592 sider = recordens `page_from`).

#### Ny fælles kode

- Overskriftsscanner styret af profil; ledger-kobling via identitet; afledt komponenttilstand for medlemskab
  (`private.membership_component_states()`); `private.membership_is_current`; placement-ceremoni med 11 paritetshashes.
- Kortværktøj med blind modelbesvarelse (Opus læser PDF-siden uden guidens værdi; placements med basis
  `model_page_review`) (DEC 2026-11-09).

#### Erfaring

**Efter min vurdering det dyreste delskridt i kode og beslutninger**, og igen skyldtes det bogens form (rendition uden centrering, to
nummereringssystemer, oversigtszoner), ikke fakta. Specen blev tre gange målt forkert (37 → 83 → 53 uden nummer) og
rettet; den blev kun nået på en dag, fordi målingerne kørte læse-kun på stand-in. Fable-review af udkastet gav 10 fund
(budgetoverskridelse, DEC 2026-11-08). Læserens tid røg op (koordinat-RPC 0,55 → 1,25 s) og blev først rettet i 6e-2.

### 6d-2a og 6d-2b — oversigtsregel, identiteter og tilbagetrukne tekster (prod 2026-11-10)

Specs: `…/2026-11-09-trin6d2a-oversigtsregel-identitet-design.md`, `…/2026-11-09-trin6d2-oversigter-narrativer-tekst-design.md`;
DCS §25, §26; PR #312-#314.

#### Målt

- Hvilke 1939-tekster læseren tilbydes som biografi, når personen kun omtales i en nedstigningsoversigt; tre personas uden
  identitet (kort 122 og to uden identitetsrække).
- 6d-2b: 13 af 576 narrativer ubundne; 5 oversigtsomtaler; 38 tekstrettelser (8 er normaliseringer, 7 på poster uden helpost,
  23 ændrer længden); 6 grænsefejl; 14 af de 15 poster uden narrativ, persona eller placement (DEC 2026-11-10).
- **Biografilæseren med alle personer: 12,7 → ca. 25 s** (anon-grænse 3 s pr. kald; personsidens kald 209-487 ms). Brud på
  tidsbudgettet accepteret, optimering udskudt til før projektets afslutning (DEC 2026-11-10).

#### Indstilling (profil)

- Intet profilindhold. Tre redaktionelle afgørelser (kobling 1014 → 1048 og tre identiteter) og fire tilbagetrækninger.

#### Ny fælles kode

- Oversigtsregel i biografilæserne (`private.overview_mention_narratives`), retning af `samme_som` efter data
  (`private.samme_som_data_direction`), `public.red_overview_mentions` (DCS §25).
- 6d-2b: ingen kode. De tre mekanismer, 6d-2a §9 havde planlagt (binding af viste tekster, 1939-profil til kildetekst-
  revision, grænsemekanisme), droppet efter måling: de ville næsten intet ændre for læseren.

#### Erfaring

Specen blev **indsnævret efter måling, ikke bygget færdig**: tre planlagte mekanismer blev til fire tilbagetrækninger med
eksisterende redaktørhandling. Kendte begrænsninger (38 tekstrettelser, 6 grænsefejl, afstemningswriterens fejl) står i
status. En ny udgave skal regne med, at **grænsefejl i posterne ikke har en writer** (heller ikke for 2018-20).

### 6d-3 — relationer (prod 2026-11-11)

Spec: `…/2026-11-10-trin6d3-relationer-design.md`; DEC 2026-11-10; DCS §27; PR #315-#316.

#### Målt

- 271 ægteskabsforslag, 6 forælder, 4 barn (alle `proposed`); 1939's ægteskaber uden position 59 → 10 efter DDL.
- Resultat: 115 elementer, 69 bindinger (68 ægteskaber, 1 forælder); 42 `samme_som` fjerner den dobbelte ægtefælle (42 → 0);
  203/5/4 forbliver `proposed`: 161 ægteskaber parkeret af navnereglen (`navn_uklart` 89, `partner_ligner` 52, `navn_afkortet`
  8, `intet_vindue` 6, `flere_klausuler` 6), 42 ikke egnede. Stikprøve 19 af 20 rigtige (grundlag for en 1939-navneregel).
- Kilde 1 udgik af 6d-3 efter måling i plan-Task 0 (I-103 og V-159 kunne ikke få persona).

#### Indstilling (profil)

- **Writerens profiler blev data** (`private.relation_persona_profile`, 4 seeds), og 1939 fik én profil
  `relation-persona-1939` med foldning af linjeskift, orddelinger og sidemarkører, også i ægteskabsnummeret.

#### Ny fælles kode

- Profiltabel og tekstfoldning (`relation_fold_raw_text`, `relation_ordered_windows`, `relation_text_form`,
  `relation_name_compare_text`); læserens familiekilde slår modparten op kanonisk (spor L); 9 funktioner (DCS §27).

#### Erfaring

Profilerne var literaler i koden (`relation-persona-2018-20-v1..v3`), så første udgave uden dem kostede en omskrivning, der
nu gør næste udgave til en profil. Størstedelen af ægteskaberne blev **ikke** bundet (203 af 271 `proposed`): nøglen til
at binde dem er en navneregel til 1939, der ikke er bygget (backlog). **Dyreste reviewforløb:** tre Codex-runder på spec,
to på plan, én på diff; budgettet overskredet med to runder (DEC 2026-11-10).

---

## 6e — læserflade (2026-11-12 til 11-14)

Spec: `…/2026-11-12-trin6e-laeserflade-design.md` (inkl. tillæg §12 af 2026-11-13); DEC 2026-11-12, 2026-11-13;
`laeserflade-6e1-prod.md`, `laeserflade-6e2-prod.md`; DCS §30; PR #318-#320, #345-#348.

### 6e-1 — valgt udgave forrest, den anden som note (prod 2026-11-12, kun klient)

#### Målt

- Målerapport `laeserflade-6e1-maaling.md`; relative datoer: 273 opløses, 91 vises som bogens tekst (forsigtig regel).
  Stikprøve af falske par: projektejeren dømte 46 + 14 par korrekte.
- Browsertjek som anon: seks sider, 0 forekomster af `record-<uuid>` og `legacy-source:` (bevis §(b)).

#### Indstilling (profil)

- Ingen. Ingen DDL, ingen dataskrivning; navnevalget (to konklusioner og en overflødig redaktørpåstand) rettet i Redaktion
  af projektejeren efter deploy.

#### Ny fælles kode

- Klienten (`packages/core`, `web/`): udgavevælgeren styrer biografi, fakta og linjer; hver oplysning står én gang i den
  valgte udgaves ord, den anden som »✓ også i …«, »… skriver: …« eller »Kun i …« (DEC 2026-11-12, visning C).

#### Erfaring

Visning C blev valgt frem for den oprindeligt specificerede visning A, fordi A skjuler enighed og uenighed mellem udgaver,
og målarkitekturen kræver, at projektionen ikke skjuler uenighed. Merge, deploy og færdigbevis samme dag; mobilen blev
backlog.

### 6e-2 — kildeetiket, trykte sider og koordinater (prod 2026-11-14)

#### Målt

- 561 bindinger med `record-`-etiket (33 uden placement), 2 staged sprunget over; 87 grupper (194 af 528 placements) deler
  etiket (DEC 2026-11-13).
- Koordinat-RPC 1.261 → 306 ms pr. kald (begge sider 2,5 → 0,6 s); stikprøve 5/5 mod bogens trykte side; højeste 1939-side 92.
- DB-review: 0 Critical, 0 Important, 7 Minor; tre generalprøver (GP3 efter fletning med #342).

#### Indstilling (profil)

- **Sidekort som data på kilden** (`public.source.sidekort`, omregning PDF-side til særtrykkets trykte side) — en lille
  udgaveprofil, som justerer spec'ens »ingen ny udgaveprofil« (DEC 2026-11-13). Linjeskemaets OCR-etiketter rettet til bogens
  ordlyd (5 rettet). Etiketten skrives som ny publiceringshændelse (561 genpubliceret).

#### Ny fælles kode

- `source_trykt_side`/`side_trykt`, læsbar postetiket for poster uden bogtrykt nøgle, entydig koordinat-RPC med `printed_page`
  og mængdebaseret linjemedlemskab; 12 funktioner (DCS §30). Klient: linjenavn og trykt side i »Kilde i Aarbogen« (PR #345).

#### Erfaring

6e (begge delskridt) har 81 commits med »6e« i emnelinjen 2026-11-12 til 11-14 (47 den 11-13); 6e-2 havde to
review-runder inden DDL. Tvetydige etiketter blev accepteret (valg A) frem for at opfinde nøgler. Klientdeploy før DDL
(accepteret overgang: 26 legacy-personer viste et løbenummer som bognummer natten over). **Læserens tid skal planlægges
sammen med hver ny udgave:** 6d-1 gjorde koordinat-RPC'en ca. 2,3-2,7 gange dyrere, 6e-2 gjorde den billigere end før.

## Tidsforbrug og ceremonier (trin 6, 2026-10-29 til 11-22)

Kalenderdage er forskellen mellem spec'ens første commit (git, `--diff-filter=A`) og prod-datoen (status/DCS), regnet
med datoer, ikke timer. »Spec → prod« indeholder således ikke projektejerens forudgående afklaring. PR-tal er mergede PR'er
med delskridtets navn i titlen (`gh pr list`, merged 2026-10-28 til 11-15); et PR rummer ofte både spec, plan og kode.
Dumps og ceremonier er talt fra DCS; for 6c-2 efter runbook, fordi DCS endnu ikke har et afsnit (kvitteringer ukendt).

| Delskridt | Spec → prod (dage) | Prod-dato(er) | PR'er | Dumps | Skrivende ceremonier (GO) | Review (Fable/Codex) |
|---|---|---|---|---|---|---|
| 6-master | 0 (spec og beslutninger 10-29) | – | 1 (#280) | – | – | builder-check + Codex r1 (NO-GO, 7 fund) |
| 6a | 1 | 10-30 | 4 (#281-#284) | 2 | 2 (DDL, data) | Fable (GO m. rettelser, 12 fund); Codex spec+plan; diff ukendt |
| 6b | 1 (A, B); 2 (C) | 11-01 (A, B); C 11-02 | 5 (#285-#289) | 2 | 2 (C kørt i 6c-1) | Codex spec (NO-GO, 11 fund); Codex spec+plan; Codex diff (5 fund) |
| 6c-1 | 1 | 11-02 | 6 (#290-#295) | 2 (C: ingen) | 5 (A, B, C-ddl, control, C) | Codex spec+plan (NO-GO, 11 fund); Codex diff; Codex retning 2 (GO, 0 fund) |
| 6c-2 | 4 | 11-05/06 | 2 (#296-#297) | 4 (runbook) | 5 (1, 2, 3a, 3b, 4) | Codex (8 fund); Fable (§9); diff ukendt |
| 6m (del 1+2) | 2 | 11-07 | 7 (#298-#304) | 3 | 3 (B; DDL; A) | Codex på plan; øvrige ukendt |
| 6c-3 | 1 | 11-08 | 4 (#305, #307-#309) | 2 | 2 (DDL, data) | Fable (NO-GO, 12 fund); Codex spec+plan (10 fund); Codex diff (2 fund) |
| 6d-1 | 1 | 11-09 | 2 (#310-#311) | 2 | 2 (DDL, data) | Fable (10 fund); Codex plan (8 fund); Codex diff + runner |
| 6d-2a | 1 | 11-10 | 2 (#312-#313) | 2 | 2 (DDL, data) | Codex på plan, runbook og gren (mindst 3 omtaler) |
| 6d-2b | 0 | 11-10 | 1 (#314) | 0 | 1 (ingen DDL) | Codex på beslutningen (2 fund) |
| 6d-3 | 1 | 11-11 | 2 (#315-#316) | 2 | 2 (DDL, data) | 3 Codex-runder spec, 2 plan, 1 diff (budget +2) |
| 6e-1 | 0 | 11-12 | 2 (#318-#319; #320 er en senere rettelse) | 0 | 0 (kun klient) | Codex 2 runder spec, 1 plan (7 fund) |
| 6e-2 | 2 fra spec; 1 fra tillæg og plan | 11-14 | 4 (#345-#348) | 2 | 2 (DDL, data) | Codex r1 tillæg+plan (7 fund); DB-review 0/0/7 |
| **I alt** | **16 dage fra master-spec til sidste prod (11-14); 24 til færdigbevis (11-22)** | 13 prod-poster på 11 dage | 42 | ca. 23 | ca. 28 | – |

Opgørelsen er afledt; `ca.` fordi 6c-2's dumps og ceremonier er efter runbook, og fordi PR-nummer #306 ikke optræder blandt
de mergede.

**Typisk delskridt** (6a, 6b, 6c-1, 6c-3, 6d-1, 6d-2a, 6d-3, 6e-2): 1 dag fra spec til prod, 2 PR'er (4-6, hvis runbook og
færdigbevis lægges i egne PR'er), 2 dumps med ekstern kopi og 2 skrivende ceremonier (DDL, derefter data), 1-3 review-runder.
**Afvigere:** 6c-2 (4 dage, 5 ceremonier, 4 dumps), 6m (7 PR'er, to ceremoniepar), 6d-2b og 6e-1 (ingen dump).

**Tid i prod pr. ceremoni** (DCS): DDL 11,9-27,3 s; data 35 s til ca. 9 min (6a-B 150,6 s, 6b-B 143,4 s, 6c-1-B ca. 9 min,
6c-1-C 326,5 s, 6c-3 168 s, 6d-1 129 s, 6d-2a 105,3 s, 6d-3 R 330 s, 6e-2 180,6 s); dump 94-162 s plus mål 28-83 s. Ingen
enkelt sætning nåede prods `statement_timeout` på 2 min.

**Hvad var dyrest** (rangeret efter forbrug af kalenderdage og menneskelig tid, ud fra kilderne ovenfor):

1. **Menneskets afgørelser på kort og ark:** 6c-1 C 124 kort, 6c-2 ca. 150 felter, 6m 606 svar (15 sider), 6d-1 66 kort (12
   undtagelser + 5 kontroller). Hver gang endte det med et værktøj eller en modelbesvarelse for at holde menneskets tid nede
   (kortværktøj 6c-1, modelgennemgang 6m, Opus mod PDF-sider 6d-1).
2. **Bogens form, ikke fakta:** 6d-1's overskrifter og nummerering (specen rettet tre gange), 6c-2's formatartefakt på 579
   af 1.248 forslag, 6a's sideombrud og orddelinger.
3. **Review- og scope-ændringer:** 6c, 6d og 6e blev delt i hhv. 3, 4 og 2; 6m blev indsat; B13-budgettet blev overskredet
   ved 6a, 6b, 6c-1, 6c-3, 6d og 6d-3 (DEC »review-budget … overskredet«). Hver runde gav konkrete fund (7 til 12 pr. NO-GO).
4. **Ydelse i prod:** faktor 25-40 for mange små writerkald mod stand-in'en (6a 150,6 mod 3,9 s; 6b 27×; 6c-1 25×), faktor
   2-3 for store forespørgsler; læserens grænse (3 s anon) tjekket efter hvert skridt.
5. **Kode:** 6e (flest commits), 6c-2 (vej B, ny forslagsversion, rettelsesvej) og 6d-1 (scanner, ledger, medlemskab).

## Godser og ejerforhold — fejl fundet i 1939- og 2018-20-importen (#471 fase 1-2b, 2026-11-26/12-01)

Godserne står uden for genimport-kæden (trin 7a, `docs/decisions.md` 2026-11-26 punkt 5). Oprydningen i fase 1-2b
(prod §61, §62, §64, §67) fandt disse fejl i den oprindelige import. **En ny udgave eller trin 7a skal undgå dem fra
start**, ellers skal oprydningen gentages.

### Målt

- **Navne:** importen lavede ét gods pr. formulering (get-or-create på det præcise navn): 430 rækker, 179 dubletter,
  9 Wittenberg-rækker. 1939 lagde ejerens årstal og hændelse i navnet (»Wittenberg (1712–38)«).
- **Perioder i parentes:** 188 af 343 ejerforhold fra 1939 havde perioden og ejerformen (pant, forpagtning, leje,
  medeje) i navnets parentes, ikke i perioden.
- **2018-20's overskrifter:** »X med Y (P)« gav kun Y perioden; »(1496-†)« blev afkortet til »1496«; perioder som
  »(-1353)« og »(-1419-1428-)« blev aldrig læst. 32 rækker rettet i fase 2b; nogle havde fået et årstal fra
  brødteksten (»Solgte 1414«) i stedet for overskriftens »-1414«.
- **Erhvervelsesmåde:** »født/arvet« var hardkodet på alle 795 ejerforhold.
- **Citat:** 2018-20's ejerforhold fik ikke bogens navneform som citat, så den oprindelige formulering skulle findes
  igen i biografien.

### Krav til næste import (tjekliste)

- Slå et gods op på alle gemte navneformer, før et nyt oprettes; ukendte former går i en redaktørkø (beslutning
  2026-11-26 punkt 5).
- Godsets navn er kun godsets eget navn; parentesens årstal, ejerform, sted og andet navn hører på ejerforholdet
  (periode, rolle) eller på godset (sted, navneform).
- Læs overskriftens perioder ordret, inkl. »-†«, »-1428-« og »ca.«; »X med Y (P)« giver begge P; »X og Y (P)« er
  tvetydig og skal afgøres; tag aldrig et årstal fra brødteksten som ejerperiode.
- Gem bogens fulde navneform som citat på hvert ejerforhold.
- Sæt ingen erhvervelsesmåde, som bogen ikke selv angiver.
- Ejerform (pant, forpagtning, leje, medeje) er rollen på ejerforholdet; afgøres aldrig automatisk (»bortpantet«
  betyder, at personen ejede).

### Erfaring

- Et interaktivt ark med bogens ord og biografisætningen pr. række, hash-bundet til de viste data, var hurtigt for
  projektejeren og fangede tvetydigheder, som regler ikke kunne afgøre.
- Et genereret SQL-runbook med en forudsætningskontrol pr. række var nok til små rettelser (32 rækker) uden ny DDL
  eller nyt kørselsscript; store kørsler (fase 1-2) fik et R-script med hash-binding og kontroller.

## Scannet udgave: kildetekst fra sidebilleder (OCR-øvelse DAA 1948, 2026-12-02)

En forundersøgelse uden import. Den besvarer 6a's åbne punkt (»en ny OCR-kilde … vil kræve ny kode. Det sidste er ikke
målt.«) for **kildeteksten**. Den segmenterer ikke og udtrækker ikke fakta. Modellæsningen bygger på beslutningen i
`docs/decisions.md` 2026-12-02. Scripts: `.claude/skills/daa-extract/scripts/ocr_*.py`.

### Målt

Én stamtavle i DAA 1948: 27 PDF-sider (20 tekstsider + 7 plancher), 901 linjer og ca. 34.000 tegn. Den har tre vidner
linje for linje:

- PDF'ens eget OCR-lag (ABBYY FineReader)
- Opus, som kun læser sidebilledet
- Sonnet, som kun læser sidebilledet

Fejlene er målt mod en tekst, som et menneske har verificeret:

| Vidne | Tegnfejlrate | Linjer med fejl |
|---|---|---|
| OCR-laget | 0,78 % | ca. 21 % |
| Sonnet | 0,07 % | ca. 2 % |
| Opus | 0,03 % | ca. 1 % |

- **OCR-lagets fejl er systematiske:**
  - `†` læses som `t` eller `+` (116 linjer)
  - `:` læses som `;`, og `I.` som `i.`
  - forvekslede bogstaver og cifre (70 linjer)
  - spatierede linjer deles i flere tekstbokse uden for læserækkefølgen
- **Modellernes fejl ser rigtige ud:**
  - moderniseret stavning (`Linie`/`Linje`, `Mai`/`Maj`)
  - en af bogens egne trykfejl blev »rettet«
  - fine glyfskel som `ö`/`ø` og `â`/`à`
  - et forkert kaldenavn
  - bogbinderens arksignatur blev skrevet med i sidefoden

  Ingen af modellerne tabte eller dublerede linjer.
- **Fælles modelfejl:** tre steder tog begge modeller fejl på samme måde. Det blev kun opdaget, fordi OCR-laget
  læste anderledes.
- **Hel side mod halvdele:** at give en model halve sider gav 0 tegns forskel ved 300 dpi.
- **Menneskets arbejde:**
  - 96 afgørelseskort og 40 vægtede guld-linjer for 27 sider, dvs. ca. 5 kort pr. side
  - derefter en uvægtet stikprøve: 100 tilfældige af de 765 accepterede linjer (ca. 15-20 minutter). Den gav 0 fejl,
    altså under ca. 3 % forkerte accepterede linjer med 95 % sikkerhed. Den vægtede stikprøve (0 i 40) kunne kun
    udelukke 7,5 %.

### Indstilling (pr. udgave)

- PDF'ens sha256 og sideinterval skal godkendes, før en model må læse.
- Projektejeren skal beslutte om nulevende (invariant 8). Fail-closed allowlist i `ocr_forbered.py`.
- Linje-bboxe skal omregnes fra PDF-punkter til billedpixel.

### Ny fælles kode (genbrugelig)

- Linjejustering af tre vidner på en normaliseret nøgle (uden markeringer og mellemrum, så spatiering mødes).
- Triage: kendte OCR-lagsfejl (`†`, tegnsætning), som begge modeller er enige om, accepteres automatisk. Alt andet
  bliver et kort med et scanningsudsnit.
- Fornuftstjek: post-numre, romertal, død før født.
- Et ark uden forudfyldning og med blinde læsninger, hvor eksporten er bundet til arkets hash.
- Verifikation, der bygger tekst og fejlrater ud fra afgørelserne.

### Erfaring

- To modeller alene er ikke nok, og OCR-laget alene er ikke nok. **Tre vidner** fanger begge slags fejl.
- Automatisk accept af de systematiske OCR-lagsfejl halverede antallet af kort.
- En vægtet guld-stikprøve finder fejl, men giver ingen fejlrate. Det gør en **uvægtet** stikprøve på ca. 100 linjer
  pr. udgave (`ocr_ark.py --kun-guld --uvaegtet --udelad <tidligere nøgle>`). Her gav den et loft på ca. 3 %.
- Læserbriefen skal kræve:
  - bevaret gammel stavning og bogens trykfejl
  - at arksignaturer udelades
  - at kaldenavnet er det kursivt spatierede

## 7b — første nye slægt (påbegyndt 2026-12-02)

### L0 — import-enhed, skriveliste og værktøj (prod 2026-12-02, §76)

#### Målt

- Prod-ceremonien: blokken `creation-import-l0` lagde trigger og TRUNCATE-vagt på alle 104 tabeller i 2,70 s (prøve
  3,81 s); ingen målbar ekstra pris på almindelige skrivninger uden import (7.655 `fact`-rækker opdateret før og efter).
- Kopibevis på en prod-kopi ([kopibevis](../superpowers/plans/7b-l0/kopibevis.md)): én batch med 400 elementer
  (200 `source_evidence` + 200 `person_create`) gav 5.405 listerækker i batchtransaktionen (5.406 med replayens audit-række); writere 7,0 s,
  finalize 1,3 s, hele batchen 8,3 s. Snapshot af hele kataloget ca. 5 s, sammenligningen ca. 6 s, indholdshashen ca.
  1,3 s. Målingen dækker kun L0's to klasser, ikke fakta, familier og medlemskaber (planens I4 er derfor kun delvist
  opfyldt); den gentages i L1a/L1b med de rigtige writere.

#### Ny fælles kode

- Skrivelisten (`private.creation_import_write`) med én trigger på alle tabeller og et klassekatalog
  (`slettes`/`skelet`/`audit`/`midlertidig`/`aldrig`), finalize med regel 1 og `after_sha256`.
- `tests/sql/import-kontrol/`: tabeldækkende før/efter-sammenligning, uafhængig af fangsten, og en id-fri indholdshash.
- `tools/afgoerelsespakke/` og `build_import_manifest.py`: afgørelser med stabile nøgler og en generel manifestbygger;
  runnerens importsti i `apply_reimport_helpers.R`.

#### Erfaring

- En ny tabel eller afledt kolonne skal nu også klassificeres i importens katalog (CLAUDE.md, Faldgruber).
- Den id-frie hash ser ikke tilhørsforhold og ikke indhold, der kun står i undtagne kolonner (fx navnet i en
  `person_create`, der i dag kun står i audit-payloaden). L1a skal lukke det, før beviset bruges i L5.

### L1a — evidens for en ny slægt (writere i prod 2026-12-04, §89; kopibevis 2026-12-07)

#### Målt

- Kopibevis på en prod-kopi ([kopibevis](../superpowers/plans/7b-l1a/kopibevis.md)): 3 strukturer, 104 records
  (101 personposter + 3 slægtstekster), 101 personaer, 1.409 forslag, 44 headeroperationer og 93 placeringer; 4.872
  listerækker, 0 i `person`, `narrative`, `family`, `fact`, `relation` og `place`. Sammenligning, »Reventlow uberørt«,
  indholdshash (med L1a's stabile nøgler) og fuld `db-verify` grønne. Reventlows preview er lig dagens
  placeringer for 580 af 580 placerede records. Det ville dog placere 11, som 5c-1 med vilje lod stå uplacerede.
- 12 batches på 0,1-4,0 s (S3-forslag for 101 personposter 4,0 s); snapshot ca. 20 s, sammenligning 4 s,
  `uberoert.sql` 5-29 s, indholdshash 36 s, alt for ca. 160.000 rækker.
- S3 med valgregel `to-terra-sol` (prompt 1.2.0, alt fra cachen): Terra-kørslerne var enige om 44 af 104 poster
  (42 %); Sol afgjorde 60. En stikprøve af 10 Sol-afgørelser gav 9 i orden og 1 usikker (2 manglende resuméer).

#### Ny fælles kode

- Writerne `structure_create`, `record_persona_create`, `header_evidence` og `record_placement` med
  `record_placement_preview` og den semantiske sammenligning `record_placement_semantik` (§89).
- Den generelle importvej i to faser (`prepare_import_chain.py`, `run_import_chain.py`) med S3 gennem
  `run_evidence_43b.py` og `build_import_proposal_manifest.py`; afvisningsregel v3 med en tabel over kendte
  stavevarianter af prædikater i forslagsprofilen.

#### Erfaring

- Et kontrolværktøj, der lægger mange rækker i en tabel og straks læser dem i et join, skal selv opdatere
  planner-statistikken. `uberoert.sql` hang i 9.292 s lige efter et nyt snapshot, før autoanalyze havde set det nye
  navn; nu kører `snapshot.sql` `ANALYZE` før commit.
- Modellen gætter stavemåden på et prædikat, som prompten kun nævner i prosa (`mention.organization` i 44 claims).
  Kendte varianter læses nu som det gyldige navn og tælles; prompten skal nævne navnet (#650).
- Kandidatgeneratoren kan ikke vurdere en modpart, der kun kendes ved navn (højst 0,6 mod grænsen 0,7). En måling af
  udskudte rækker skal derfor have en positiv kontrol, ellers er »0« en målegrænse.
- Et preview-bevis skal også omfatte de records, der i dag står uden placering. De placerede alene kunne ikke vise,
  at planlæggeren mangler 5c-1's forælder-barn-krydstjek (fundet ved Codex-reviewet af kopibeviset).
- Kopien skal efterligne prods kendte ACL-forhold (`service_role` på `red_ret_ocr_paastand`, standardrettigheder for
  funktioner), før fuld `db-verify` kan blive grøn.

## Faste omkostninger pr. udgave (indtil videre)

- **Én profilfil pr. formål** (kildeevidens, klausul-evidens, revision …) under
  `.claude/skills/daa-extract/references/reimport-profiles/`. I dag laves de ved at kopiere en eksisterende og
  rette den til.
- **En DB-migration pr. profil:** profilens fingeraftryk seedes i `schema.sql` og `db-migrations.sql`, så en ny
  udgave er en PR med migration, ikke kun en ny fil.
- **Tør kørsel på bogens tekst lokalt.** Teksten kan handle om levende personer og må ikke sendes til en model
  (invariant 8). Optællingen og skønnet over forkortelser laves derfor af et menneske eller af controlleren på egen
  maskine, kun med antal i output.
- **Postgrænserne** (segmenteringsprofil i `segment.py`) er stadig udgavens egne regler og var det dyreste i 1939's
  tidligere spor (grænsefejl, OCR med manglende sider). Det er ikke berørt af 6a.
- **Én runbook, ét privat runner-script, ét færdigbevis pr. delskridt.** Elleve runbooks (`docs/runbooks/trin6*-prod.md`)
  og et privat script pr. skridt (`~/.private/5ab-overfoersel/25…40`, DCS §17-§30), hver GO-kode bundet til ceremoniens
  navn, commit og filer. Gentages for hver ny udgave, også for en lille.
- **Dump med ekstern `age`-kopi på SFTP og rundtur før hver skrivning** (B1): ca. 100-140 s plus 28-83 s mål pr. dump (DCS
  §18, §19, §30). Fortrydelse sker ved restore, så længe intet andet er skrevet; ellers særskilt handling.
- **Skrivefrys og vinduesvagt** fra dump til verify (DCS §23, §24): bogmærker og tilmeldinger, der skrives imellem, går tabt
  ved restore.
- **Generalprøve på en stand-in fra prod-dump** (alle delskridt): 1-3 pr. skridt, og den fandt rigtige fejl hver gang (6c-2 tre
  ydelsesfejl, 6d-1 tre ceremonifejl, 6d-2b to fejl).
- **Kortgennemgang af uafklarede identiteter, uenigheder og nummerering:** et menneske ser en undtagelsesliste, ikke alle
  poster; kortenes sider (PDF) skal slås op. Mængden afhænger af, hvor mange der ikke kan afgøres maskinelt.
- **Modelgennemgang af hele teksten mod sidebilleder** (6m) kræver, at teksten må sendes til en model (DEC 2026-11-05;
  kun afdøde).
- **Læsertid måles før og efter hvert skridt** som `anon` (3 s pr. kald), også koordinat-RPC og biografilæser.
- **Review-budget B13:** 1 Codex-runde på spec+plan og 1 på diffen; Fable kun efter projektejerens ja. Hver delspec har
  overskredet det mindst én gang (DEC).
- **Datoformater:** hver ny udgave kan have sin egen datoskrivemåde; normaliseringsregler er data (6c-2, `dato-markoer-v1/v2`).

## Faldgruber

- **Repo-vide vagter rammer nye profilseeds.** Writer-inventaret (`test-reimport-writer-source-inventory.R`) tæller
  udgavespecifikke literaler (fx kilde-id) i writer-sektionen, også i kommentarer. 1939-seedet gjorde R-jobbet rødt
  i CI (#281). Hver ny udgaves seed skal klassificeres dér.
- **`segmenter_version` er pinnet i profilerne** som en hash af segmenteringskoden. Ændres koden, skal profilen
  udstedes på ny, før en ny kørsel.
- **Kør hele CI lokalt før push**, også R-jobbet. Flere vagter fanger først nye filer, når de er committet.
- **Opgraderingsstien skal måles med én kørsel og på views.** En ny kolonne på en tabel, som et view læser med `*`,
  kom ikke med i viewet ved én migrationskørsel (6a, `clause_observation_current`). To kørsler skjulte fejlen, og CI
  sammenlignede kun funktioner. Øvelsen på en prod-ækvivalent stand-in fandt den; CI har nu view-paritet.
- **Generelle mekanismer antager, at nøgler matcher.** Runner-input koblede persona på `record_key`, ledgeren fandt hovedperson
  via `person_external_id.record_key`, og 149b-migreringen krævede samme nøgle; for 1939 matchede 8 af 576 (6b §2.2, 6c-1
  §2.2). Tjek nøglefamilier først.
- **Rendition og facit kan afvige:** Calamari mistede centreringen (5 mod 6 linjeoverskrifter, 0 mod 75 gruppe-romertal);
  raw.txt blev guide og kontrol (DEC 2026-11-08, Gate A).
- **Tekst som kort kan være ulæselig for et menneske:** de første kort var ubrugelige (kun fornavn, »?–?«, intern id).
  Byg bogtekst, side og slægt ind i kortet fra start (DCS §20).
- **Format ≠ uenighed:** 579 af 1.248 forslag var kun markørforskelle (6c-2 §2.2). Mål formen, før et menneske ser kort.
- **Målinger på en stand-in gælder ikke prod-tid:** faktor 25-40 for mange små kald (DCS §17, §18, §19, §20). Anslå
  ceremonitid med prods faktor og hold under `statement_timeout` på 2 min.
- **En fælles læser kan ramme anons 3 s:** `public_person_facts` op til ~1,9 s (6c-2), koordinat-RPC 0,55 → 1,25 s (6d-1),
  biografilæseren 12,7 → ca. 25 s (6d-2a, accepteret). Mål efter hvert skridt og planlæg optimering.
- **Overskrifter og nummerering er udgavens egne:** 1939's numre er gruppelokale (53 numre deles af 389 poster), romertal
  betyder forskellige linjer i de to bøger (IV og V byttet); tvetydige etiketter blev accepteret for 194 af 528 placements
  (DEC 2026-11-09, 2026-11-13).
- **Grænsefejl i poster har ingen writer.** 6 grænsefejl og 38 tekstrettelser blev »kendte begrænsninger« (DEC 2026-11-10); en
  ny udgave med samme fejl får dem også.
- **Modelsvar er ikke stabile mellem kørsler** (6c-3: 10 genbundne i kørsel 1 alene, 14 i den sammensatte). Fastlæg valgreglen før
  kørslen (DEC 2026-11-08).
- **Forslag, der ikke bindes, er mange:** 203 af 271 ægteskaber og 25 forslag uden afgørelse stod tilbage efter trin 6 (status).
  Opret-benet (B4) er ikke kørt på rigtige data.
- **Tom navnepåstand efter indlæsning:** 13 af 576 personer (DCS §20); indlæsningen må ikke skrive tomme navne (#388).
- **Klientdeploy før DDL:** 6e-2 lod klienten stå i prod natten over, så 26 legacy-personer viste et løbenummer som bognummer
  (accepteret, DEC 2026-11-13). Aftal rækkefølgen for klient og DDL, når etiketter ændres.
- **Hvert delskridt kan flytte de næste:** en måling i 6d-1 flyttede de 29 records uden narrativbinding til 6d-3 og
  oversigtsomtaler til 6d-2a (DEC 2026-11-10); delingen af 6c-2 og 6c-3 kom, fordi en samlet 6c-2 ville holde 1939 ude af prod.
