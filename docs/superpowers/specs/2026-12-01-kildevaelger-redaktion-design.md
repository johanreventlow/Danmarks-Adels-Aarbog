# Kildevælger i Redaktion: rettelser bindes til bog og side (#389)

Status: godkendelse afventer (1/12-2026). Afklaret med projektejeren, builder-check (Opus) og adversarialt review (Fable)
indarbejdet. Mobil følger i #551.

## Hvorfor

En redaktør kan i dag kun skrive kilden som fritekst. Skrivefunktionerne gemmer den i `citation.citat_tekst` med
`source_id = NULL`, så en redaktionel rettelse har ingen kobling til bogen. Det strider mod invariant 1 (påstande er
kildebundne), og projektejeren har slået fast, at kildebinding er redaktørens arbejde (#389, 18/11).

Konsekvenser i dag:
- Læseren viser »Kilde ikke registreret« under »Andre udsagn« for en redaktionel påstand.
- Udgavevisningen (`packages/core/src/editionFacts.ts`, `erEgen`) gætter en rettelses udgave ud fra, om fritekst
  nævner »DAA 1939« eller »DAA 2018-20«. Med `source_id` bliver det et opslag i stedet for et gæt.

## Mål

1. Redaktøren kan i personredigeringens fire kildefelter (tilføj oplysning, ny oplysning, ret oplysning, »forældre
   ukendt«) vælge en kilde fra `source` og skrive den **trykte** side. Påstandens citation får `source_id` og `side`
   (PDF-siden).
2. Ved en DAA-udgave siger redaktøren **eksplicit**, om påstanden er bogens ord (en rettet læsning) eller redaktørens
   vurdering med henvisning til bogen. Kun bogens ord vises som udgavens tekst (projektejerens valg 2B, 1/12).
3. Omregningen trykt side → PDF-side ligger i databasen og gælder for alle klienter (web nu, mobil i #551).
4. En trykt side, der ikke kan omregnes, afvises med en forståelig besked ved feltet. Den gemmes aldrig lydløst.
5. Redaktøren ser den gemte kilde som »DAA 1939, s. 55« (udgave + trykt side, samme form som læseren), ikke som
   PDF-siden.
6. En redaktionel påstand, der bindes til en udgave, kan aldrig forveksles med udgavens importerede påstand
   (OCR-rettelsen, se nedenfor).

## Ikke-mål

- **Eksisterende fritekst-kilder kobles ikke nu** (projektejerens valg A, 1/12). Prod har 681 citationer uden
  `source_id`, blandt andet 199 billed-kreditlinjer (»DAA 2018-20, s. 54«), 314 navne/fødenavne/titler fra
  titel≠navn-opdelingen (»Udskilt af navnet i bogen …«), 83 uforanderlige forældrefamilie-slots og omkring 30
  redaktørrettelser (listen i #389's kommentar 18/11). Koblingen bliver et senere, målt script, der genbruger den nye
  omregning.
- **Mobil** (projektejerens valg B, 1/12): #551. Kendt hul indtil da: en rettelse af en bundet påstand på mobilen
  sender kun fritekst, så efterfølgeren mister bindingen. Mobilen er ikke i prod (kun projektejerens dev-build); #551
  skal lukke det (forudfyldning + valget »bogens ord / min vurdering«).
- **Medier**: billedfakta (kreditlinje, teknik, licens …; web's `onGemFakta` i medieoverlayet) og
  `red_set_media_rettigheder` beholder fritekst. Deres kilde beskriver billedets proveniens, ikke en bogpåstand.
  *(Afgrænsning godkendt 1/12.)*
- **Medlemsforslag** (`red_suggest`): forslagskøen har ingen anvendelse endnu (#128), så den røres ikke.
- **Postnummer** (»nr. 5«): `citation` har ingen postkolonne. Redaktøren kan skrive det i notefeltet.
- `red_edit_oplysning` på **relationspåstande**: den tager også relationspåstande i dag. Bindingen gælder kun
  faktapåstande; for en relationspåstand afvises `p_source_id` med en fejl. *(Mit valg: ingen skærm retter
  relationspåstande med kilde.)*

## Anti-mål

- En rettelse må aldrig blive bundet til en forkert bog eller side uden at redaktøren har valgt den, og en redaktørs
  vurdering må aldrig blive vist som »bogen siger« (koden kalder et falsk »✓ også i …« projektets værste fejl,
  `editionFacts.ts:1-5`). Derfor ingen forvalgt kilde og intet forvalgt »bogens ord«.
- En side, der gemmes forkert (fx en trykt side gemt som PDF-side), er værre end ingen side. Derfor sker omregningen
  ét sted, i databasen, og fejler højlydt.
- At gem bliver til to skridt (påstand først, kilde bagefter), så en afbrudt gem efterlader en rettelse uden kilde.

## Tilgange (projektejeren valgte 1, 1/12)

1. **Skrivefunktionerne får kilde og trykt side direkte (valgt).** Én fælles hjælper i databasen tjekker kilden og
   omregner siden. Gem er én skrivning i ét ændringssæt, så »Fortryd« virker som i dag. Pris: signaturændring på fire
   `red_*`-funktioner, prod-DDL før web-merge, opgraderingstest.
2. Omregning i browseren via en ny klientkaldbar opslagsfunktion. Fravalgt: reglen kan omgås ved at sende en forkert
   PDF-side, funktionen skal på klientlisten (c1) med begrundelse, og mobilen skal huske kaldet.
3. Særskilt `red_bind_kilde` efter gem. Fravalgt: to ændringssæt pr. rettelse, så »Fortryd« kun fortryder halvdelen,
   og en afbrudt gem giver en rettelse uden kilde.

## Bogens ord eller redaktørens vurdering (valg 2B)

Læseren regner en påstand, hvis citation peger på en udgave, for udgavens egen tekst (`erEgen`,
`editionFacts.ts:155`). Det er rigtigt for importen og for en rettet læsning af bogen (som #388's navne, der blev bundet
til DAA 1939 med script). Det er forkert for en redaktør, der er uenig med bogen.

**Lagring uden ny kolonne:** `citation.kvalitet` (fritekst; i dag `'primær'`, `'sekundær'`, `'tvivlsom'` eller NULL).
- Bogens ord (rettet læsning) → `'primær'`, som importens citationer.
- Min vurdering med henvisning til bogen → `'sekundær'`.
- En bundet kilde, der ikke er en `DAA-udgave` (fx TNG-dumpet), → `'sekundær'`; valget vises ikke.
- **Regel (i databasen):** en citation tæller som udgavens egen, når den peger på udgaven **og** påstanden er
  importeret (`uforanderlig`) **eller** `kvalitet` ikke er `'sekundær'`. En importeret påstand tæller altså altid som
  bogens, uanset `kvalitet`: et senere script, der sætter `'sekundær'` på bogens egne citationer af en anden grund
  (feltet stammer fra TNG's kildekvalitet), kan ikke få bogens tekst til at forsvinde fra udgavevisningen. Kun en
  redaktionel påstand markeret »min vurdering« falder fra. *(Skærpet 1/12 efter et sidefund.)* Målt i prod 1/12: alle 8.652 importerede udgave-citationer er `'primær'`, #388's 22 bundne
  1939-rettelser har NULL (og forbliver udgavens egne, som tilsigtet), og den eneste `'sekundær'` på en udgave hører
  til en relation, ikke et faktum. Reglen ændrer altså intet i nuværende data.
- Samme regel i `udgaveForRaekker` (`editionFacts.ts:136-142`), der placerer en person uden ekstern nøgle i den udgave,
  dens citationer peger på. Ellers kunne én »min vurdering«-binding flytte en redaktøroprettet person mellem
  udgavevisningerne. En »bogens ord«-binding flytter den bevidst: redaktøren har sagt, at bogen nævner det.

**Læserens opslag:** `public_person_facts` får kolonnen `udgavens_ord boolean` = `a.uforanderlig OR c.kvalitet IS
DISTINCT FROM 'sekundær'` (pr. påstand og citation), så reglen står ét sted, i databasen, og klienterne kun læser
flaget. Signaturen (RETURNS TABLE) ændres, så funktionen droppes og genskabes med samme grants og samme input-loft;
ingen ny offentlig funktion. Referencefixturen (`tests/sql/fixtures/public_person_facts_reference.sql`) og
web/mobils rækketype (`PublicPersonFactRow`) får feltet. Flaget er ikke ny information: `citation.kvalitet` og
`assertion.uforanderlig` kan allerede læses af anon (`db-rls.sql:570-583`).

## Design

### Database

**Ny hjælper `private.source_pdf_side(p_source_id bigint, p_trykt text) RETURNS text`** (STABLE, kun til
SECURITY DEFINER-writerne; ingen klient-EXECUTE). Den er den omvendte af `public.source_trykt_side`:
- Input normaliseres: mellemrum fjernes, tankestreg (–) bliver bindestreg, foranstillede nuller fjernes (»055« → »55«),
  og et interval med ens ender (»55-55«) bliver én side. Derefter skal formen være `^[1-9][0-9]{0,8}(-[1-9][0-9]{0,8})?$`
  (side 0 afvises). Et omvendt interval (»56-55«) afvises. Det gælder også kilder uden sidekort, så »s. xii« ikke
  gemmes som side. *(Mine valg.)*
- Kilde uden `sidekort` → den normaliserede side returneres (siderne er allerede trykte sider).
- Kilde med `sidekort` → hver ende omregnes: find det segment, hvor
  `trykt_fra <= t <= trykt_fra + (pdf_til - pdf_fra)`, og giv `pdf_fra + (t - trykt_fra)`.
  - Ingen segmenter rammer → fejl »side uden for bogens sidekort«.
  - **Flere segmenter rammer** (samme trykte side to steder; `sidekort_gyldigt` håndhæver kun PDF-ordenen) → fejl
    »siden er flertydig i bogens sidekort«. Gættes aldrig.
- Ombytning: `source_trykt_side(id, source_pdf_side(id, t)) = t` for alle normaliserede `t` (testes), også et interval
  hen over et PDF-hul.
- Prod 1/12: kun DAA 1939 (source 3) har sidekort, fire segmenter, der dækker trykte s. 1–92 uden overlap. Testes med
  issuets tilfælde (samme form som `tests/sql/test-6e2-sidekort.sql`): 55 → PDF 544, 90 → PDF 596, 93 → afvist.
  Testens sidekort har desuden et flertydigt segment.

**Ny hjælper `private.red_kildecitation(p_source_id bigint, p_side_trykt text, p_bogens_ord boolean,
p_kilde_fritekst text)`** returnerer `(source_id, side, citat_tekst, kvalitet)` til citationens INSERT og kaster ved
fejl. Kaldes efter rolletjekket og før `begin_change_set` (hele kaldet rulles alligevel tilbage ved en fejl).
- `p_source_id` NULL og (`p_side_trykt` eller `p_bogens_ord`) sat → fejl.
- `p_source_id` sat og ikke i `source` → fejl.
- Kilde er en `DAA-udgave` og `p_bogens_ord` NULL → fejl »vælg, om det er bogens ord eller din vurdering«.
- `side` = `source_pdf_side(...)` eller NULL. `citat_tekst` = noten, hvis sat; ellers NULL, når kilden er bundet;
  ellers `'(kilde mangler)'` som i dag. `kvalitet` efter afsnittet ovenfor; uden kilde som i dag (NULL).
- Begge hjælpere: `REVOKE ALL … FROM PUBLIC, anon, authenticated, service_role`.
- Fejlkoder: `22023` med beskeder på dansk, der nævner kilden og den indtastede side.

**Signaturændring** på `red_upsert_fakta`, `red_tilfoej_oplysning`, `red_opret_fakta`, `red_edit_oplysning`: tre nye
parametre sidst, `p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL, p_bogens_ord boolean DEFAULT NULL`.
- Eksisterende kald virker uændret: navngivne (`red_set_media_rettigheder`) og positionelle med op til ni argumenter
  (runbooks, `db-verify.sql`, `red_opret_person`), fordi de nye parametre står sidst med standardværdi.
- `red_edit_oplysning` (fire parametre i dag) afviser `p_source_id` for relationspåstande.
- `red_opret_fakta` har ingen web-kalder (web's »ny oplysning« går til `red_upsert_fakta`), men får parametrene nu, så
  mobilen (#551) kan bruge dem.
- **Én overload pr. navn.** `db-migrations.sql` definerer de tre første writers flere gange (bl.a. `:47161/47212/47244`
  og igen `:47305/47355/47386`), og tidligere blokke genskaber 9- og 4-argument-formerne ved hver kørsel. Den nye blok
  skal stå efter dem alle og droppe de gamle signaturer hver gang. Opgraderingstesten kontrollerer efter kørsel 1 og 2
  af `db-migrations.sql`, at hvert navn har præcis én overload, ikke kun at ACL'en er ens.
- ACL følger **fire** steder: `db-rls.sql`, `db-verify.sql`, `db-migrations.sql`'s ACL-blok og vagten
  `$public_red_revoke$` (`db-migrations.sql:~18807`, `EVIDENCE_PUBLIC_RED_ACL_UNCLASSIFIED`), der skal kende både de
  gamle og de nye signaturer. Opdatér også kommentaren »PoC: kilde er fritekst« over `red_upsert_fakta`.
- `red_tilfoej_foraeldre_paastand` har allerede `p_source_id`/`p_side` (PDF-side), som Redaktions import af en
  udgaves forældrepåstand sender. Den røres ikke i denne leverance.

**OCR-rettelsen må ikke tage en redaktionel påstand for importens.** Tre steder finder »importens påstand« som den
valgte, afklarede påstand, hvis citation peger på udgaven, uden at filtrere på `uforanderlig`:
`red_ret_ocr_felt` (`schema.sql:~2089`), OCR-arket (`selected_assertions`, `schema.sql:~242-249`, brugt ~270 og ~374) og
`red_ret_ocr_paastand`'s gengivelse af samme valg (`schema.sql:~11921-11927`). I dag har redaktionelle påstande
`source_id` NULL, så de rammes aldrig. Efter #389 kunne en bundet redaktørrettelse være den valgte. Alle tre får
`a.uforanderlig` som betingelse **samtidig**, så arket og »Ret læsefejl« er enige. Er en redaktørrettelse valgt, finder
OCR ingen importpåstand og fejler lukket (`OCR_ASSERTION_AMBIGUOUS`), hvilket er korrekt: rettelsen har afløst
importen. Testes parvist med en bundet redaktørrettelse.

**Prod:** én navngivet blok sidst i `db-migrations.sql` (hjælpere, DROP + CREATE af de fire writers og
`public_person_facts`, OCR-betingelsen, ACL), deployet **før** web-merge. Gammel web sender kun `p_kilde_fritekst` og
læser `public_person_facts` uden at bruge `udgavens_ord`, så rækkefølgen DDL → merge er sikker uden nedetid. Ingen data
ændres. `public_person_facts` er læserens hovedopslag med anon-loft på 3 s: blokken måles før/efter som i #546.

### Web (Redaktion)

**Fælles komponent `KildeFelt`** (erstatter fritekst-inputtet de fire steder i personredigeringen,
`web/src/Redaktion.tsx`: tilføj oplysning ~1963, ny oplysning ~1978 (sender `art:'fakta'` → `red_upsert_fakta`),
ret oplysning ~2051, »forældre ukendt« ~2673):

```
Kilde  [ DAA 1939 ▾ ]  s. [ 55 ]
       ( ) Bogen siger dette (rettet læsning)   ( ) Min vurdering, med henvisning til bogen
       [ Note (offentlig — ingen interne bemærkninger), fx »nr. 5« ......................... ]
```

- Bogvælgeren bruger `fetchSources()` (`web/src/data/redaktionRead.ts:707`), alle kilder, nyeste først, vist ved
  udgave (ellers titel). Ingen forvalgt bog. *(Mit valg: listen er data; i dag er der fire kilder.)*
- Sidefeltet og valget »bogens ord / min vurdering« er kun aktive, når en bog er valgt; valget kun for DAA-udgaver.
  Intet forvalg: er en DAA-udgave valgt, kan man ikke gemme, før man har valgt.
- **Ret oplysning** forudfylder bog og trykt side (`side_trykt`) fra den rettede påstands første citation med
  `source_id`, men **ikke** valget »bogens ord / min vurdering«. Ellers ville en rettelse af en importeret påstand
  tabe sin kilde (som i dag) eller stille tale på bogens vegne.
  - Kan den gemte side ikke omregnes (`side_trykt` NULL, `side` sat; eller en ikke-numerisk ældre side), forudfyldes
    bogen, sidefeltet står tomt, og der står ved feltet: »Den gemte side (PDF 544) kunne ikke omregnes. Skriv den
    trykte side.« Aldrig lydløst tab.
  - Notefeltet forudfyldes kun, når den gamle citation er en fritekst-kilde (`source_id` NULL), med dens
    `citat_tekst`; ellers står det tomt.
- **»Forældre ukendt«** forudfylder ved genmarkering også bog og side fra markeringens citation
  (`fetchForaeldreUkendtMarkering`, `redaktionRead.ts:~198`, skal hente `source_id`/`side_trykt`).
- **Fejl ved feltet:** de tre oplysningsformularer lukker i dag uden at vente på `run()`, og `run()` lægger fejl i
  det fælles panel. Formularerne skal vente på `run()` og blive stående med fejlen ved kildefeltet, når databasen
  afviser. I prøvetilstand (dry-run) valideres siden ikke; formularen siger »Siden er ikke kontrolleret i prøvetilstand«.
- **Visning i Redaktion:** i dag `source.titel` (`kildeAf`, `Redaktion.tsx:125`). Den skal vise samme form som
  læseren, `coalesce(udgave, titel)` + trykt side, så noten og ved »min vurdering« ordet »(vurdering)«:
  »DAA 1939, s. 55 · nr. 5« / »DAA 1939, s. 55 (vurdering)«.
- **Noten er offentlig, men vises kun i Redaktion** (projektejerens valg 1A, 1/12). `citation` kan læses af anon
  (`db-rls.sql:579-583`), så noten er ikke hemmelig. Feltets hjælpetekst siger det.

`redaktionWrite.ts`: `kildeSourceId`, `kildeSideTrykt` og `kildeBogensOrd` på ændringen → `p_source_id`,
`p_side_trykt`, `p_bogens_ord`, ved siden af `p_kilde_fritekst`. Paritetstesten udleder parameternavne fra schema.sql
(`paritet.test.ts:259-275`) og kræver ingen ændring; mobilen sender dem ikke endnu (#551).

### Læserfladen

- `erEgen` og `udgaveForRaekker` (`packages/core/src/editionFacts.ts`) bruger reglen »peger på udgaven og ikke
  `'sekundær'`«. Delt kerne, så mobilen får det samme. Testes med fixtures: bogens ord → vises som udgavens tekst;
  min vurdering → under »Andre udsagn« med »DAA 1939, s. 55«, intet »✓ også i DAA 1939« ud fra den.
- **Stamtræets »forældre ukendt«** viser i dag den første citations `citat_tekst` (`web/src/data/model.ts:235` →
  `packages/core/src/generations.ts:44` → `TreeView.tsx:181`; mobil `mobile/src/data/load.ts:643`). For en bundet
  markering uden note ville den blive tom. Opslaget henter også `source_id`, `side_trykt` og kildens udgave, og
  `buildParentsUnknown` viser »DAA 1939, s. 55«, når kilden er bundet, ellers teksten som i dag. Web og mobil
  (delt kerne + begge indlæsere).

## Test og færdigbevis

- SQL: `source_pdf_side` (normalisering, ingen sidekort, i sidekortet, interval, interval over PDF-hul, uden for,
  flertydig, side 0, ugyldigt input, ombytning med `source_trykt_side`); hver writer med bundet kilde og hvert af de
  to valg (citation har `source_id`, PDF-side og `kvalitet`), med DAA-udgave uden valg (afvist), med fritekst alene
  (uændret adfærd) og med afvist side; `red_edit_oplysning` på en relationspåstand med kilde (afvist); »Fortryd«
  fjerner citation og påstand.
- SQL: OCR — de tre steder fejler lukket, når den valgte påstand er en bundet redaktørrettelse, og er enige.
- SQL: `public_person_facts` returnerer `udgavens_ord` (importeret med `'sekundær'` → sand; redaktionel
  `'sekundær'` → falsk; NULL/`'primær'` → sand); referencefixturen opdateret; input-loftet uændret.
- Opgraderingstest fra prods commit: præcis én overload pr. navn efter kørsel 1 og 2, de nye har samme ACL, gamle
  navngivne og positionelle kald virker, `$public_red_revoke$` grøn.
- Kerne: `erEgen`/`udgaveForRaekker`/`buildParentsUnknown` med de nye regler.
- Web: `KildeFelt` (valg, intet forvalg, forudfyldning ved ret, fejlvisning, dry-run-tekst), `redaktionWrite`
  (argumenter), e2e lokalt.
- Prod efter DDL: `get_advisors`; måling af `public_person_facts` som anon før/efter; et prøvekald i en transaktion,
  der rulles tilbage. Første rigtige brug er projektejerens.
- Færdig, når:
  - en redaktør kan tilføje en oplysning som »min vurdering« bundet til DAA 1939 s. 55, og læseren viser den under
    »Andre udsagn« med »DAA 1939, s. 55« uden at kalde den 1939's tekst;
  - en rettelse af en importeret 1939-påstand markeret »bogens ord« beholder bog og side og vises som 1939's tekst,
    med importens oprindelige tekst under »Andre udsagn«;
  - en bundet »forældre ukendt«-markering viser »DAA 1939, s. 55« i stamtræet.

## Overladt til den, der bygger

- Komponentens præcise udseende inden for Redaktions eksisterende stil.
- Navngivning af blokken og fejlbeskedernes ordlyd, inden for reglerne ovenfor.
- Om `KildeFelt` husker sidste valgte bog i sessionen (bekvemmelighed; aldrig valget »bogens ord / min vurdering«).
- En linje i `docs/decisions.md` om reglen »bogens ord / min vurdering« (`kvalitet` + `uforanderlig` → `udgavens_ord`) og læserens `erEgen`.
