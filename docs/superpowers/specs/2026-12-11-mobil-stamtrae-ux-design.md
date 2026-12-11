# Mobil »Dit stamtræ« og »Slægtens stamtræ«: roligere skærm, samme funktioner

Dato: 2026-12-11 · Status: udkast til projektejerens godkendelse (review: builder-check + Codex 11/12 + Codex-kontrol indarbejdet) · Kun mobil (`mobile/`)

## Hvorfor

Projektejeren tester »Dit stamtræ« på telefonen (11/12) og synes, at der sker for meget på én gang.
Skærmen er svær at navigere i. Funktionerne er han til gengæld tilfreds med.

Fem lag kontroller ligger over træet:
- topbjælken med »fra … ▾«,
- feltet »Er vi i familie med …?«,
- segmentvalget Fokus | Kolonner | Spor,
- linjeknapperne,
- og i Spor en bjælke med generation og mor.

Tilsammen fylder de ca. 325 pt, før træet begynder.

To uafhængige reviews (Codex gpt-6.2-sol high og Fable, 11/12) fandt desuden:
- **Tre slags centrum:** Skærmen har tre forskellige »centrum«-begreber. Det er startpunktet for sammenligningen
  (`ditStartId`, vist som »fra …«), træets fokus (`focusId`) og Kolonners anker (`anchorId`).
- **Samme tryk, forskellig virkning:** Et tryk betyder noget forskelligt i Fokus, Kolonner og Spor.
- **Svag vej tilbage:** Sammenligningsresultatet erstatter træet, og den eneste vej tilbage er et lille ×.

Skærmen skal bruges til:
- at se sig selv og den nærmeste familie,
- at gå tilbage gennem anerne,
- at finde en bestemt person,
- at forstå, hvordan man er i familie med en bestemt person, og hvordan to personer er i familie med hinanden.

Projektejerens prioritering af visningerne: Fokus, derefter Spor og så Kolonner.

## Mål, ikke-mål og anti-mål

**Mål**
- Træet får skærmen. Der er højst én linje kontroller over det, nemlig topbjælken.
- Der er én måde at bevæge sig på pr. skærm og én regel for, hvem der er i centrum.
- Der er altid en synlig vej hjem til dig (i Dit stamtræ) eller til stamfaderen (i Slægtens stamtræ).
- Ingen funktion forsvinder. Funktioner må gerne flytte, foldes ind eller lægges sammen.

**Ikke-mål**
- Web (`web/src/components/FokusTrae.tsx`, `TreeView.tsx`). Web har sit eget stamtræ og er ikke med her.
- At følge eller registrere sin mødrene slægt, også når moderen er borgerlig. Det kræver brugerindtastede data
  uden for Aarbogen og rører ved evidensmodellen, GDPR og redaktionens rolle. Designet må ikke spærre for det.
- Ændringer i data, skema eller RLS. Ingen prod-DDL.

**Anti-mål (forslaget fejler, selv om det virker teknisk)**
- **Fokus taber sin træform.** Projektejeren holder af den nuværende form med aner øverst, kort med streger og
  søskende sidelæns. En listevisning blev overvejet og fravalgt.
- **Ting, der kun kan nås med gestus.** Stryg og træk er genveje. Der findes altid synlige knapper ved siden af.
- **Usikkerhed bliver usynlig.** Konfidens, »formodet«, »Kun i …« og bogens forbehold skal stadig vises
  (invariant 7).

## Fremgangsmåde

Tre veje blev overvejet:

| Vej | Indhold | Afgørelse |
|---|---|---|
| 1. Ét stort ombyg | `TraeSkaerm.tsx` (784 linjer) skrives om i én PR | Fravalgt: svær at reviewe og teste på telefonen |
| **2. Trin for trin** | 5 PR'er, som hver kan testes på telefonen for sig | **Valgt af projektejeren 11/12** |
| 3. Hurtige rettelser først | Små rettelser i den nuværende skærm, redesign senere | Fravalgt: arbejde i kode, der skrives om |

Om selve Fokus blev to varianter tegnet:
- **Fokus som rækker:** person, forældre, søskende og børn som listerækker.
- **Fokus som i dag med ryddet omkring.**

Begge reviews anbefaler den anden, og den er valgt. Rækkevarianten gjorde søskende og børn til tællere med et
ekstra tryk.

Skitser ligger på designlærredet »Aarbogen – mobil navigation« (projektejerens private lærred,
<https://claude.ai/artifact/4pABpQRD9ZdYEpGAzuhRm3>) i rækken »Dit stamtræ – forslag 11/12«:
- `Stamtrae-ny-fokus-trae` er den valgte Fokus.
- `Stamtrae-ny-spor`, `Stamtrae-ny-slaegtled` og `Stamtrae-ny-sammenlign` viser de øvrige skærme.
- `Stamtrae-ny-fokus` er den fravalgte rækkevariant.

Skitserne viser retningen, ikke slutresultatet. Reviewfundene nedenfor går forud for dem.

## Grundregel: centrum og vejen hjem

Fire begreber holdes adskilt. Alle skærme skal kunne tegnes, når de er fire forskellige personer.

| Begreb | Hvad det er | Hvor det vises |
|---|---|---|
| **Fokus** (`focusId`, ét pr. træ) | Personen, træet står ved | Fokuskortet og topbjælkens undertitel |
| **Dig** (`meId` + `meRolle`) | Den registrerede person: »mig« eller »min forfar« | Mærket »Dig« / »Din forfar« og knappen hjem |
| **Fra** (`ditStartId`) | Startpunktet for en sammenligning, som standard dig | Kun i sammenligningsarket |
| **Til** (`ditTilId`) | Personen, man sammenligner med | Kun i sammenligningsarket |

Reglerne:
1. **Turene flytter fokus.** Det gælder både Spor og Slægtled. Lander man på en person i Spor eller vælger én i
   Slægtled, bliver personen træets fokus. Sådan virker `moveSnapGen` og `moveSnapSib` allerede i dag.
2. **Tilbage beholder fokus.** Fra en tur kommer man tilbage til Fokus på den person, man stod ved til sidst, og
   ikke på den person, man forlod Fokus fra.
3. **Hjem er en navngiven knap.** I Dit stamtræ hedder den »★ Til dig« eller »★ Til din forfar« (efter `meRolle`)
   og sætter fokus til `meId`. I Slægtens stamtræ hedder den »Til stamfaderen«. Står man allerede der, er
   knappen slået fra.
   - **Placering:** I Spor står den i bundens knaprække. I Slægtled står den i topbjælkens højre side. I Fokus
     står den som tredje knap i turrækken, men kun når fokus ikke er hjemmet.
   - **Stamfaderen i Slægtens stamtræ** er stamfaderen for den linje, Spor viser for fokus (samme linje som
     Spors titel). Hører fokus til flere linjer (`Lineage.byPerson` er en liste), bruges linjen fra slægtens side,
     hvis man kom den vej, og ellers den første i listens rækkefølge. Uden for linjerne er det
     `slaegtensStamfader`. *Claudes valg, kan rettes.*
4. **Et skift af Fra flytter ikke træet.** *Det ændrer adfærden:* i dag kalder `setDitStart` også `setFocus`
   (`useStore.ts:544`).
5. **»Senest set« opdateres, når man forlader en tur** (tilbage, hjem-knappen eller faneskift), med det fokus man
   står ved. Det skal ikke ske ved hvert stryg, for så fyldes listen op. Uden for turene noterer `setFocus` og
   profilbesøg som i dag. At åbne en profil fra en tur afslutter ikke turen. Tilbage fra profilen lander i turen,
   på samme sted.
6. **Navigationen har én ejer.**
   - »Vis i stamtræ« fra en profil lander altid i Fokus, også når man kom fra Spor, Slægtled eller arket. Turene
     lukkes (stakken tømmes til Fokus).
   - Turene gemmes ikke. Koldstart og genindlæsning åbner Fokus med det gemte fokus, som i dag
     (`useStore.ts:157`). Et nyt valg af identitet flytter fokus til den nye identitet, som `setMe` gør i dag
     (`useStore.ts:532`). Hjem-knappen er vejen til dig.
   - En tur i Slægtens stamtræ hører til træet `slaegt` og aktiverer det ved indgang, så `aktiverTrae` ikke kan
     blande de to træers tilstand.

## Skærmene

### Fokus (hjemmet)

- **Topbjælke:** menu, titlen og bogmærker. Undertitlen er **fokuspersonens navn ▾**, og et tryk åbner
  »Gå til person«. Den erstatter »fra … ▾«, som blandede fokus og Fra sammen.
- **»Gå til person«** genbruger `PersonPicker` med de nuværende forslag (`TraeSkaerm.tsx:78`):
  - ★ Mig / ★ Min forfar,
  - linjernes stamfædre og yngste,
  - Senest set,
  - frit søgefelt.

  Valget sætter fokus. Det sætter ikke Fra.
- **Træet** har samme udseende og indhold som `VariantA` i dag:
  - aner øverst og forældre som kort,
  - »Denne generation« sidelæns,
  - børn og grene.

  Alt, hvad Fokus kan i dag, bevares, blandt andet:
  - halvsøskende,
  - flere ægteskaber og skilsmisser,
  - børn grupperet efter ægteskab og »Ægteskab ikke angivet«,
  - bogens rækkefølge,
  - »Kun i …«, konfidens og bogens forbehold ved usikre eller manglende forældreled.
- **Fokuskortets »Åbn profil«** findes allerede (`TraeSkaerm.tsx:720`), men er under 44 pt. Den gøres større.
- **Vandrette rækker** (»Denne generation«, »Børn og grene«) får synlige forrige/næste-knapper i stedet for de
  pynte-pile ◂ ▸, der ikke kan trykkes på i dag (`TraeSkaerm.tsx:236`).
- **Start:** Skærmen åbner rullet, så fokuskortet og begge kendte forældre er synlige i første skærmbillede.
  Det måles på en iPhone på 393 × 852 pt med standardtekststørrelse. Er der ikke plads til alle tre over den faste
  knap, vinder fokuskortet, så faderen, så moderen (mindst delvist synlig). Rul efter kortets målte placering. Bedsteforældrene nås ved at rulle op. I dag ruller
  koden til toppen ved hvert fokusskift (`TraeSkaerm.tsx:187`).
- **Turknapperne** »Spor« og »Slægtled« står lige under »Denne generation«. Det er to knapper på mindst 44 pt.
- **I Dit stamtræ** står en fast knap »Er vi i familie med …?« over fanebjælken. Træet kan rulle frit under den
  med en blød overgang. Slægtens stamtræ har ingen sammenligningsknap (som i dag).
- **Væk:** segmentvalget, linjeknapperne og søgefeltet i toppen.

### Spor (tur)

Spor bliver en egen underskærm (rute) i fanens stak. Fanebjælken bliver stående, som iOS plejer, og et tryk på
den aktive fane fører tilbage til Fokus.

- **Topbjælke:** »‹ Dit stamtræ« (eller »‹ Slægtens stamtræ«) og linjens navn. Langt linjenavn må gerne bruge
  to linjer.
- **Hele højden går til sporet.** Ingen generations- eller mor-bjælke ligger oven på kortene. Sporets vej er
  uændret: `buildSnapPath` går fra den ældste kendte ane (via `parentId`, ikke nødvendigvis linjens stamfader)
  ned gennem fokus. For en person uden forældre i data starter sporet ved personen selv.
- **Mor** står som sin egen trykflade under faderens kort, med profil som handling. Har hun egne forældre i data,
  står der også »Hendes slægt ›«, som i dag (`TraeSkaerm.tsx:652`). Mor læses som i dag fra fokuspersonens egne
  forældre (`parentsOf`, `TraeSkaerm.tsx:511`).
- **Søskende** kigger frem i siderne og har synlige knapper til forrige og næste søskende. Antallet læses op.
- **Synlige knapper** ved siden af stryg og træk:
  - »▲ [navn på forælder]«,
  - hjem-knappen fra grundreglen,
  - »▼ [navn på næste]«.

  Ved sporets ende er knappen slået fra og siger, at vejen stopper. Navnene læses fra den aktuelle `snapPath`
  (forrige og næste plads), så knap og stryg altid lander samme sted. Næste kan være en datter.
- **Bevares i Dit stamtræ:** vejviseren mod dig (»▲ 3 slægtled · 2 til siden«), den røde rute og titlen på kortet.
  Hjem-knappen er et spring. Vejviseren hjælper med at følge vejen. Kan der ikke findes en vej til dig, vises
  ingen vejviser.
- **»Åbn profil«** står på fokuskortet. Hjælpeteksten må ikke love »tryk for profil« på kort, der ikke kan det.
- **Gestuskonflikt:** iOS' tilbagestryg må kun virke fra kanten. Sporets sidestryg mellem søskende skal virke
  andre steder.

### Slægtled (tur, afløser Kolonner)

En egen underskærm med samme topbjælke som Spor.

- **Ét slægtled i fuld bredde.** Intet afskæres, og overskrifterne knækker ikke midt i ordet.
- **Startpunkt og vej** (projektejeren 11/12): Turen begynder ved den person, man stod ved i Fokus. Øverst
  står vejen fra startpunktet til den liste, man ser, fx »Start: [navn] › far › farfar«. Hvert led kan trykkes på
  og fører tilbage dertil. Det svarer til Kolonners valgte kæde i dag (`buildBidirectionalColumns` med `up`/`down`).
  Startpunktet hører kun til turen og vises tydeligt som »Start«. Det er ikke et skjult anker og påvirker ingen
  andre skærme.
- **Startlisten** er fokus' søskendeflok med fokus valgt. Har fokus ingen kendt forælder, er listen fokus alene.
- **Fokus er altid den valgte i listen.** Går man tilbage til Fokus, står man ved den person. Den valgte har en
  synlig »Åbn profil« (mindst 44 pt), som i Kolonner i dag (`TraeSkaerm.tsx:384`).
  - »‹ Forældre til [fokus]« viser forælderens slægtled (ham og hans søskende) og vælger forælderen.
  - En separat knap »[N] børn ›« (mindst 44 pt) ved hver person viser børneflokken med overskriften
    »Børn af [navn]« og vælger det første barn i bogens rækkefølge.
  - Et tryk på et navn vælger personen inden for listen. Langt tryk bruges ikke.
- **»⌖ Centrér«** gør den valgte til nyt startpunkt, så vejen begynder forfra (som i dag, `TraeSkaerm.tsx:391`).
- **Overskrift:** Brug bogens slægtledstal, hvor data har et entydigt tal.
- **Bevares:** afsnittene med mulige slægtled (kuld og kilde) og uforbundne personer med kilde og forbehold
  (`TraeSkaerm.tsx:343`, `:401`). De har synlige indgange også ved nul dokumenterede forbindelser: mangler
  dokumenterede forældre, står »Mulige forældre ›« i stedet for »‹ Forældre til …«, og mangler dokumenterede
  børn, står »Uforbundne i næste led ›« i stedet for »[N] børn ›«, når der findes nogen (`tree.ts:151`). De
  kaldes aldrig »Børn af …«.
- **Væk:** prikkerne og den faste hjælpetekst fra skitsen.

### »Er vi i familie?« (ark, kun Dit stamtræ)

- **Åbning:** Arket åbnes af den faste knap i Fokus og direkte fra en profil eller et link med `?til=`.
- **Fra og Til** står øverst, hver med sin »Skift«, som læses op med navn. Fra er forudfyldt med dig.
- **Svaret** står i ord og dækker alle tilstande, koden kender i dag (`data/ditStamtrae.ts`; »samme person«
  håndteres i `TraeSkaerm.tsx:75`):
  - før valg,
  - samme person,
  - blodsforbindelse med trin,
  - ægteskab,
  - »Ingen blodsforbindelse i Aarbogen«.
- **Vejen:** Trinnene er links til profiler og viser led og årstal. Forbeholdet står på det konkrete led, som i
  `DitSlaegtsvej.tsx`.
- **Rulning:** Arket kan rulle, så de faste knapper ikke dækker vejen. Det gælder også med stor tekst og tastatur.
- **Handlinger:**
  - »Vis [Til] i træet« lukker arket og sætter fokus til Til-personen. Det er et bevidst skift.
  - Én lukkevej: »Luk« eller stryg ned. Begge gendanner træets præcise placering.
- **`?til=` er en engangsindgang:** Parameteren ryddes, når den er brugt. Det samme link åbner arket igen efter
  Luk, som i dag (testen i `slaegtsnavigation.test.tsx:625` bevares). Fra nulstilles til dig ved et link, men
  ikke når man selv genåbner arket. Et ukendt Til åbner arket med »før valg«. Ved direkte åbning får VoiceOver
  arkets titel som fokus.
- **Fra uden identitet:** Profilens forskersammenligning (`/slaegtskab`, når `meId` mangler) bevares uændret.

## To udgaver af samme træ

Samme komponent (`TraeSkaerm`, `trae: 'dit' | 'slaegt'`) med disse forskelle:

| | Dit stamtræ | Slægtens stamtræ |
|---|---|---|
| Starter ved | Dig / din forfar | Slægtens stamfader eller den person, man kom fra (`fokus`) |
| Hjem-knap | »★ Til dig« / »★ Til din forfar« | »Til stamfaderen« |
| Spor | Vejen fra ældste kendte ane gennem fokus, med vejviser og rød rute mod dig | Samme vej. Vejviser og rød rute vises kun, når brugeren har en identitet (`meId`), og der findes en vej fra fokus til den i slægten; ellers ingen (projektejeren 11/12). ★ DIG-mærket bevares |
| Linjer | Ingen linjeknapper | Linjerne bor på slægtens side; et tryk åbner Slægtens stamtræ ved linjens stamfader, med linjen valgt i Spor |
| Indgiftede | Som i dag; moderen kan følges via »Hendes slægt ›« | **Stop:** den indgiftede vises med profil, men ikke hendes forældre og søskende, i alle visninger (Fokus, Spor, Slægtled, »Gå til person«). Hører hun til en anden slægt i data, står der »Hendes slægt: [navn] ›«, som skifter til den slægts træ med hende i fokus. Findes intet tilgængeligt slægtstræ, er stoppet og profilen nok |
| Sammenlign | Fast knap + ark | Ingen |
| Topbjælke | Menu, titel, fokusnavn ▾, bogmærker | `TopBar` med ‹ tilbage til slægtens side, titel og fokusnavn ▾ (afløser »Viser … Skift ▾«-rækken) |
| Tryk på aktiv fane | Tilbage til Fokus | Slægterne-fanen åbner slægtsarket som i dag; turene forlades med ‹ |
| Første gang | »Det er mig / min forfar« (`DitStamtraeStart`) | — |

**Hvem er indgiftet** (projektejeren 11/12): Stamtavlens egne familier afgør det, ikke navnet. En person er
indgiftet, hvis vedkommende kun optræder som ægtefælle i slægtens familier og aldrig som barn i dem. Træmodellen
gemmer i dag kun de afledte kanter (`load.ts:470`), og et barn i en familie uden synlig forælder forsvinder som
barn. Loaderen skal derfor gemme et opslag pr. person med de rå `family_member.rolle`-værdier (barn / ægtefælle),
og klassifikationen skal bygge på det. Åbnes en indgiftet direkte (`?fokus=`, søgning, »Gå til person«), vises
vedkommende med profil og stop, ikke en fejl. Til slægten
hører alle, der står som barn, linjernes stamfædre og de uforbundne personer, også når forbindelsen opad mangler.
En hustru, der selv er født i slægten, hører altså til og kan følges helt. Slægten har ingen fælles stamfader i
data (`TraeSkaerm.tsx:83`), så reglen må ikke bygge på en kæde op til én stamfader.

Efternavnet bruges kun som kontrol i testene, ikke som regel. En indgiftet, der bærer slægtens navn, eller et barn,
der ikke gør, skal markeres til manuel gennemsyn. Navnevarianter efter linje, uægte børn og navneskift gør navnet
upålideligt som regel.

Med kun Reventlow i appen ændrer stoppet i praksis næsten intet i dag, fordi indgiftede fra andre slægter ikke
har forældre i data. Reglen bliver vigtig, når flere slægter kommer ind.

Stoppet ved indgiftede gælder kun det, man kan klikke sig rundt i. Beregningen bag »Er vi i familie?« må gerne
gå gennem indgiftede. Ellers kan den ikke finde slægtskaber på tværs af slægter, som er kernefunktionen.

## Tilstande, der skal med

- **Første gang:** »Det er mig«, »Det er min forfar« og »Spring over – udforsk en slægts stamtræ«. Skift sker via
  Min side.
- **Offline med et gemt valg:** eksempeltræet med status og »Prøv igen«. Mangler den gemte person i eksemplet,
  forklarer hjem-knappen det. Et valg i eksempeldata må ikke overskrive den gemte identitet.
- **Tom tilstand:** I dag står der »Vælg en linje eller person.« Den tekst skal pege på »Gå til person«.
- **Indgange udefra:** »Vis i stamtræ« fra en profil sætter fokus og åbner Fokus. `?til=` åbner arket.

## Detaljekrav (fra reviewene)

- **Trykflader på mindst 44 × 44 pt.** Det gælder også bedsteforældrepillerne, »Åbn profil«, søskendeknapper og
  »[N] børn ›«.
- **Dynamic Type:** Kort og overskrifter skal kunne vokse, lange navne får flere linjer, og intet mærke må være
  under den typografiske minimumsstørrelse (`MinimumTypeSize`). Spors faste snap-gitter skal tåle et fokuskort
  med knap ved stor tekst.
- **VoiceOver:** Man skal kunne høre fokusperson, relation, usikkerhed og position, og kunne skifte søskende og
  led med knapper. Arkets svar læses op, og fokus vender tilbage til den knap, der åbnede arket. Valgt tilstand
  sættes på knapper, der kan vælges.
- **Betegnelser:**
  - Visningerne hedder »Spor« og »Slægtled«. »Følg linjen« bruges ikke, fordi det forveksles med de navngivne
    linjer.
  - Tilbage-knapper bærer destinationens navn.
  - »Led« bruges kun om slægtled.
- **Ingen pynt, der ligner betjening.** Pile, ◂ ▸ og ▾ står kun ved noget, der kan trykkes på.

## Trinene (én PR hver, testes på telefonen)

1. **Ryd Fokus.**
   - Topbjælkens undertitel bliver fokusnavn ▾ med »Gå til person«.
   - Segmentvalget bliver til to turknapper, som foreløbig skifter `variant` på samme skærm.
   - Linjeknapperne fjernes fra Dit stamtræ.
   - Sammenligningsknappen flyttes ned og åbner det nuværende resultat.
   - Den faste knap får midlertidigt en linje under sig, »fra [navn] ▾«, som åbner den nuværende Fra-vælger.
     Fra kan dermed vælges, både før og efter Til er valgt, indtil arket i trin 4 afløser linjen.
   - Når Kolonner eller Spor vises, står der midlertidigt »‹ Fokus« over dem, indtil de bliver underskærme i
     trin 2 og 3.
   - Fokus starter rullet ind.
   - Grundregel 4 indføres: Fra flytter ikke træet.

   *Færdig:* Projektejeren kan finde sig selv og forældrene uden at rulle. Alle de tidligere »fra«-forslag kan nås
   via »Gå til person« (som fokus), og Fra kan stadig skiftes via linjen under den faste knap.
2. **Spor som underskærm.** Rute, topbjælke, mors trykflade, synlige knapper, hjem-knap og grundregel 1-3, 5 og 6.
   Vejviseren og den røde rute bevares. Vejviser og rød rute bruger samme kontrol af identitet og farbar vej
   (i dag beregnes de hver for sig, `TraeSkaerm.tsx:450`).

   *Færdig:* Grundregel 6 er testet: »Vis i stamtræ« fra en profil åbnet i Spor lander i Fokus, og koldstart
   lander i Fokus.
3. **Slægtled som underskærm.** Afløser Kolonner (`VariantB`) med de navngivne skift og afsnittene for mulige og
   uforbundne personer.
4. **»Er vi i familie?« som ark.** Alle svartilstande, trin som links og én lukkevej.
5. **Slægtens udgave.**
   - Linjerne flyttes til slægtens side.
   - Hjem-knappen bliver »Til stamfaderen«.
   - Indgiftede stopper med »Hendes slægt ›«.
   - Slægtens stamtræ mister sin »Viser … Skift ▾«-række til fordel for fokusnavn ▾ i sin egen `TopBar`.

Hvert trin skal opfylde:
- Mobilens jest-suite og typetjek er grønne (`npx tsc --noEmit` og `-p tsconfig.test.json`).
- Der er nye tests for grundreglerne. Brug et træ, hvor fokus ≠ dig ≠ Fra, og et med to ægteskaber,
  halvsøskende og et formodet led.
- Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) er grøn.
- Release-build er prøvet på telefonen.
- PR'en har linjen »mobil:« efter skabelonen, og web markeres »ikke relevant, fordi …«.

## Overladt til den, der bygger

- **Rutenavne og stakstruktur** for Spor og Slægtled i expo-router (jf. `mobile/AGENTS.md`: læs Expo v56-docs).
- **Den bløde overgang og afstandene** omkring den faste knap.
- **Hvordan »Hendes slægt« finder den anden slægt** i data. Vises kun, når data kan afgøre det.
