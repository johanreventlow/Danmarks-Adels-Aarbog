# Mobil »Dit stamtræ« og »Slægtens stamtræ«: roligere skærm, samme funktioner

Dato: 2026-12-11 · Revision 8 (16/12: Dit stamtræ med Familie | Slægt, Slægtens stamtræ som Aarbogen, #714; revision 7 16/12: Familie – forældrepar, bedsteforældre og fokuskortet, #718; revision 6 15/12: Far/Mor over fokus i Generationer, #715; revision 5 13/12: Slægtskab-arket efter telefontest; revision 4 12/12: Slægtskab-arket fastlagt til trin 4; revision 3 efter telefontest af trin 2 og valget for trin 3) · Status: revision til
projektejerens godkendelse · Kun mobil (`mobile/`)

**Revision 2 i korte træk.** Projektejeren prøvede første udgave af trin 1 på telefonen og ændrede konceptet:
- Visningerne skiftes med en **fast bundlinje** over fanebjælken, ikke med turknapper og underskærme.
- Visningerne får nye navne: **Familie** (var Fokus), **Generationer** (var Spor), **Slægtled** og **Slægtskab**
  (var »Er vi i familie?«).
- Toppen får et **søgefelt** med fokuspersonens navn.
- Rækkerne får **runde pile som overlag**, som på Instagram.
- **Fra** vises kun i Slægtskab.
- Generationer mister linjen »‹ Fokus« og bjælken over Mor og får mærket »7. led« på fokuskortet.
- **Vejen hjem** (»Til dig«) står øverst i søgefeltets forslag, ikke i bundlinjen (projektejeren 11/12).

Afsnit, der er ændret i revision 2, er mærket *(rev. 2)*. Claudes egne valg er mærket *Claudes valg*.

**Revision 3 i korte træk** (12/12, efter telefontest af trin 2 og projektejerens valg for trin 3). Grundtanken er
nu: *byg ikke en visning om, der virker; læg små rettelser oven på den.*
- **Generationer** beholder den eksisterende visning (`VariantC`) med dens rulning og snap. Kun små tilføjelser
  blev lavet (trin 2, PR #705). Ombygningen med pile op og ned, egen snap-styring, linjenavn øverst og »7. led« er
  fravalgt: Projektejeren prøvede den på telefonen, og rulningen blev værre.
- **Slægtled** beholder kolonnerne (`VariantB`). Listen i fuld bredde med vejen øverst, valg pr. forælder og
  »[N] børn ›« er fravalgt (projektejeren 12/12, efter at have set begge tegnet). Trin 3 retter afskårne navne og
  overskrifter, skriver slægtleddet som i årbogen, sætter linjens navn i et bånd over kolonnerne og fjerner
  overskriften »Slægtled«.
- **Slægtledstal hører til Slægtled.** De vises ikke i Generationer (projektejeren 12/12).
- Afsnit, der er ændret i revision 3, er mærket *(rev. 3)*. Det, der er afløst, står i afsnittene som fravalgt, så
  begrundelsen ikke går tabt.

**Revision 6 i korte træk** (15/12, #715, efter skitser og projektejerens valg 14–15/12):
- I **Generationer** skifter et stryg på rækken over fokus mellem Far og Mor, og hele kolonnen over fokus bliver den
  valgte forælders aner. Rød streg og vejviser går gennem begge forældre. Bjælken »Hendes slægt ›« forsvinder.
- Fokus står lidt lavere efter en regel, så forælderrækken er lettere at nå.
- Gælder begge træer; stoppet ved indgiftede i Slægtens stamtræ kommer stadig med trin 5.
- Nyt afsnit »Far/Mor over fokus« under Generationer og trin 2b. Afsnit, der er ændret, er mærket *(rev. 6)*.

**Revision 7 i korte træk** (15–16/12, #718, telefontestet):
- I **Familie** står far og mor i to lige brede rammer side om side; bedsteforældrene står over deres egen forælder.
- Fokuskortet i Familie har ingen »Åbn profil«-knap: kortet er selv knappen og viser »›«. Slægtled beholder knappen.
- Søskendepositionen skrives med ordenstal: »3. af 7 søskende«. Afsnit, der er ændret, er mærket *(rev. 7)*.

**Revision 8 i korte træk** (16/12, #714, prøvet på telefonen; detaljer i
`2026-12-16-mobil-slaegt-og-aarbogen-design.md`):
- **Dit stamtræ** har to visninger af samme træ: **Familie** (nær) og **Slægt** (fjern; var Generationer). Slægtled
  er væk herfra.
- **Slægtens stamtræ** viser kun **Aarbogen** (var Slægtled) og hedder »Aarbogen« i topbjælken og på slægtens side.
- **Bundlinjen er afløst** i Dit stamtræ af en svævende **skifter** Familie | Slægt og knappen **»I familie?«**
  (Slægtskab-arket). Slægtens stamtræ har ingen af delene.
- Nye **figurikoner** (Familie, Slægt, I familie?) i én stil uden gennemsigtighed.
- Familie har **ingen visningsoverskrift**; børnerækken hedder **»Børn«** (var »Børn og grene«).
- Slægts **bånd** (hjælpetekst, så vejbeskrivelse) står **over** gitteret, under søgefeltet.
- Afsnit nedenfor om bundlinjen, »Familier«-overskriften og »Børn og grene« er historik; revision 8 gælder.

## Hvorfor

Projektejeren tester »Dit stamtræ« på telefonen (11/12) og synes, at der sker for meget på én gang. Skærmen er
svær at navigere i, men funktionerne er gode.

Fem lag kontroller ligger over træet. Tilsammen fylder de ca. 325 pt, før træet begynder:
- topbjælken med »fra … ▾«,
- feltet »Er vi i familie med …?«,
- segmentvalget Fokus | Kolonner | Spor,
- linjeknapperne,
- i Spor en bjælke med generation og mor.

To uafhængige reviews (Codex gpt-6.2-sol high og Fable, 11/12) fandt desuden:
- **Tre slags centrum:** Skærmen har tre forskellige »centrum«-begreber: startpunktet for sammenligningen
  (`ditStartId`, vist som »fra …«), træets fokus (`focusId`) og Kolonners anker (`anchorId`).
- **Samme tryk, forskellig virkning:** Et tryk betyder noget forskelligt i Fokus, Kolonner og Spor.
- **Svag vej tilbage:** Sammenligningsresultatet erstatter træet, og den eneste vej tilbage er et lille ×.

Skærmen skal bruges til fire ting:
- at se sig selv og den nærmeste familie,
- at gå tilbage gennem anerne,
- at finde en bestemt person,
- at forstå, hvordan man er i familie med en bestemt person, og hvordan to personer er i familie.

Projektejerens prioritering af visningerne: Familie, så Generationer og så Slægtled.

## Mål, ikke-mål og anti-mål

**Mål** *(rev. 2)*
- Træet får skærmen.
  - Over træet står kun topbjælken med søgefeltet.
  - Under træet står kun bundlinjen og fanebjælken.
  - Ingen andre faste kontroller.
- Der er én måde at skifte visning på (bundlinjen) og én regel for, hvem der er i centrum.
- Vejen hjem er altid ét tryk i søgefeltet: til dig i Dit stamtræ, til stamfaderen i Slægtens stamtræ.
- Ingen funktion forsvinder. Funktioner må gerne flytte, foldes ind eller lægges sammen.

**Ikke-mål**
- Web (`web/src/components/FokusTrae.tsx`, `TreeView.tsx`). Web har sit eget stamtræ og er ikke med her.
  Webbens slægtsbjælke (`Slaegtsbjaelke.tsx`) er forbillede for bundlinjen, men den ændres ikke.
- At følge eller registrere sin mødrene slægt, også når moderen er borgerlig. Det kræver brugerindtastede data
  uden for Aarbogen og rører ved evidensmodellen, GDPR og redaktionens rolle. Designet må ikke spærre for det.
- Ændringer i data, skema eller RLS. Ingen prod-DDL.

**Anti-mål (forslaget fejler, selv om det virker teknisk)**
- **Familie taber sin træform.** Projektejeren holder af formen med aner øverst, kort med streger og søskende
  sidelæns. En listevisning blev overvejet og fravalgt.
- **Ting, der kun kan nås med gestus.** Stryg og træk er genveje. Der findes altid synlige knapper.
- **Usikkerhed bliver usynlig.** Konfidens, »formodet«, »Kun i …« og bogens forbehold skal stadig vises
  (invariant 7).

## Fremgangsmåde

Tre veje blev overvejet:

| Vej | Indhold | Afgørelse |
|---|---|---|
| 1. Ét stort ombyg | `TraeSkaerm.tsx` skrives om i én PR | Fravalgt: svær at reviewe og teste på telefonen |
| **2. Trin for trin** | 5 PR'er, som hver kan testes på telefonen for sig | **Valgt af projektejeren 11/12** |
| 3. Hurtige rettelser først | Små rettelser i den nuværende skærm, redesign senere | Fravalgt: arbejde i kode, der skrives om |

**Om Familie** blev to varianter tegnet: som rækker, eller som i dag med ryddet omkring. Den anden er valgt.

**Om skift mellem visninger** *(rev. 2)* fandtes to veje:
- **Ture som underskærme** (revision 1): Familie er hjemmet, og Spor og Slægtled skubbes ind med »‹ Dit stamtræ«.
  Projektejerens test viste, at turknapperne og tilbage-linjen fylder og er svære at finde.
- **Fast bundlinje med ligestillede visninger** (valgt 11/12): den svarer til webbens slægtsbjælke og står samme
  sted i alle visninger.

**Om bundlinjen** blev tre udgaver tegnet:
- A: ikon og tekst,
- B: kun tekst plus to handlingsknapper,
- C: kun ikoner, hvor den aktive visning viser sit navn.

Projektejeren valgte C (11/12), med navnet synligt i den valgte knap. Ikonerne blev tegnet om i tre runder,
så hvert ikon viser visningens form.

Skitser ligger på designlærredet »Aarbogen – mobil navigation« (projektejerens private lærred,
<https://claude.ai/artifact/4pABpQRD9ZdYEpGAzuhRm3>):
- `Stamtrae-aktiv-navn` er den valgte bundlinje i sammenhæng, og `Bundlinje-aktiv-sammenlign` viser den med hver
  visning valgt.
- `Ikoner-bundlinje-v2` viser bundlinjens ikoner. De valgte er F3, S5, gitteret og buen.
- `Stamtrae-stamlinje-A` viser Generationers indhold. Dens bundlinje har ældre ikoner. Bundlinjen ovenfor gælder.
- `Stamtrae-soeg-hjem` viser søgefeltet åbnet med »Til dig« øverst.
- `Ikoner-stamtrae-skjold` og `Ikoner-trae-roedder` viser faneikonerne.
- Rækken »Dit stamtræ – forslag 11/12« (revision 1): `Stamtrae-ny-fokus-trae` er grundformen for Familie.

Skitserne viser retningen, ikke slutresultatet. Spec'en går forud for dem.

## Grundregel: centrum og vejen hjem

Fire begreber holdes adskilt. Alle skærme skal kunne tegnes, når de er fire forskellige personer.

| Begreb | Hvad det er | Hvor det vises |
|---|---|---|
| **Fokus** (`focusId`, ét pr. træ) | Personen, træet står ved | Fokuskortet og søgefeltet i toppen |
| **Dig** (`meId` + `meRolle`) | Den registrerede person: »mig« eller »min forfar« | Mærket »Dig« / »Din forfar« og hjem-forslaget i søgefeltet |
| **Fra** (`ditStartId`) | Startpunktet for en sammenligning, som standard dig | Kun i Slægtskab |
| **Til** (`ditTilId`) | Personen, man sammenligner med | Kun i Slægtskab |

Reglerne *(rev. 2)*:
1. **Alle visninger flytter det samme fokus.** Lander man på en person i Generationer eller vælger én i Slægtled,
   bliver personen træets fokus. Sådan virker `moveSnapGen` og `moveSnapSib` allerede i dag.
2. **Et skift af visning beholder fokus.** Skifter man fra Generationer til Familie, står man ved den person, man
   stod ved til sidst.
3. **Hjem er det første forslag i søgefeltet** (projektejeren 11/12: »Til dig« tages ud af bundlinjen, fordi
   man let finder den i søgefeltet).
   - I Dit stamtræ hedder forslaget »★ Til dig« eller »★ Til din forfar« (efter `meRolle`) og sætter fokus til
     `meId`.
   - I Slægtens stamtræ hedder det »Til stamfaderen«.
   - Hjem er to tryk fra træet: søgefeltet, så forslaget. Det skifter ikke visning.
   - Forslaget er synligt, men slået fra (og siger hvorfor), når fokus allerede er hjemmålet, og offline, når
     målet ikke findes i eksempeltræet.
   - **Stamfaderen i Slægtens stamtræ** er slægtens standardstamfader (`hjemMaal` i dag) frem til trin 5. Fra
     trin 5 åbner et linjevalg på slægtens side træet med en kanonisk linjenøgle, stamfader og Generationer valgt.
     Hjemmålet læses af ét opslag: den indgående linje, hvis fokus hører til den, ellers fokuspersonens første
     kanoniske linje, ellers slægtens standardstamfader. *(rev. 3)* Generationer viser ikke linjens navn.
4. **Et skift af Fra flytter ikke træet.** I trin 1 er `setDitStart` ændret, så den ikke længere kalder
   `setFocus`.
5. **»Senest set« følger konkrete handlinger:**
   - I Familie noteres den person, man vælger (som i dag via `setFocus`).
   - I Generationer og Slægtled noteres det fokus, man står ved, én gang, når man forlader visningen:
     - ved et visningsskift,
     - ved at forlade træet (anden fane),
     - ved et valg i »Gå til person« (også hjem).
   - Pile, kort og stryg inden for Generationer og Slægtled flytter kun fokus og noterer ikke. Ellers fyldes listen
     op.
   - Profilbesøg noteres fortsat i Dit stamtræs historik, som i dag.
   - At åbne en profil, søgearket eller slægtsarket tæller ikke som at forlade visningen. Profilen lægger sig over
     fanen, og tilbage lander samme sted.
   - Tests dækker både historikkens rækkefølge og hvilket træ (`dit` / `slaegt`) der får posten.
6. **Navigationen har én ejer.**
   - `visning: 'familie' | 'generationer' | 'slaegtled'` afløser den nuværende `variant` som eneste valgtilstand
     pr. træ, i storen og ikke på disken. Familie viser `VariantA`, Generationer `VariantC` og Slægtled
     `VariantB`. *(rev. 3)* De to sidste ombygges ikke, men får kun rettelser. Initialiseringen, som `setVariant`
     laver i dag ved indgang til B og C (spor og anker), bevares.
   - Koldstart åbner Familie med det gemte fokus, som i dag.
   - »Vis i stamtræ« fra en profil sætter fokus og Familie i `dit`, før den navigerer tilbage.
   - Kun et tryk på den allerede aktive Dit stamtræ-fane nulstiller til Familie og beholder fokus. Første tryk fra
     en anden fane genoptager den gemte visning. Slægterne-fanen åbner slægtsarket som i dag.
   - Et nyt valg af identitet flytter fokus til den nye identitet, som `setMe` gør i dag.
   - Visningen i Slægtens stamtræ hører til træet `slaegt` og blandes ikke med Dit stamtræ (`aktiverTrae`).

## Bundlinjen *(rev. 2; afløst i rev. 8)*

*(rev. 8)* Bundlinjen findes ikke længere. Dit stamtræ har en svævende skifter Familie | Slægt og knappen
»I familie?«; Slægtens stamtræ har intet visningsvalg (se revision 8 øverst). Afsnittet står som historik.

Bundlinjen er en fast linje over fanebjælken og står i alle tre visninger. Træet ruller frit under den med en
blød overgang.

- **Venstre del: visninger.** Familie, Generationer og Slægtled.
  - Ikke-valgte visninger er grå ikoner.
  - Den valgte visning folder sig ud til en bordeaux pille med ikon og navn (projektejeren 11/12).
  - Valgt tilstand sættes med `accessibilityState={{ selected: true }}`.
- **Højre del: Slægtskab** (kun Dit stamtræ), adskilt fra visningerne med afstand. Det er en handling, der
  åbner beregneren. Den står som ikon i bordeaux streg og bliver aldrig »aktiv«.
- **Ingen hjem-knap** i bundlinjen. Hjem står i søgefeltet (grundregel 3).
- **Trykflader og læsning:**
  - Hver knap er mindst 44 × 44 pt.
  - Hver knap har en `accessibilityLabel` med navnet og en beskrivende sætning, også når navnet ikke står synligt:
    »Familie – familien omkring personen«, »Generationer – op og ned gennem generationerne«, »Slægtled – ét
    slægtled ad gangen« og »Slægtskab – er vi i familie?«. *(rev. 3)* Slægtled-teksten passer til den fravalgte
    liste. Trin 3 ændrer den til »Slægtled – slægtleddene side om side«.
- **Navne i pillen:** »Familie«, »Generationer« og »Slægtled«.
  - Navnet »Generationer« er valgt (projektejeren 11/12; visningen hed før Spor og kortvarigt Stamlinje).
  - Visningens navn står også som overskrift øverst i indholdet og ruller med det. Det er ikke en fast bjælke.
    *(rev. 3)* Det gælder kun Familie. Generationer og Slægtled har ingen overskrift (projektejeren 12/12).
  - Bundlinjens fulde visningsnavn og valgte tilstand læses op, også når pillen afkorter navnet.
- **Ikonerne** (projektejeren 11/12; lærredet »Bundlinjens ikoner – runde 2«) tegner hver visnings form. En person
  er en cirkel, og personen i fokus er udfyldt.
  - Fælles stil: streg i 24-viewBox, `stroke-width` 1.6, runde ender og hjørner, farve = `currentColor`.
  - »Svag« betyder `opacity` 0.45.
  - Stregformer har intet fyld. Udfyldte former bruger ikonets farve, som gives videre fra fanen eller knappen.
    Buen i Slægtskab bruger `strokeDasharray={[1.4, 1.9]}`.
  - Ikonerne lægges ét sted (én komponent pr. ikon), så de kan finjusteres senere uden ændring i adfærd.

  | Knap | Ikon | Tegning |
  |---|---|---|
  | Familie | F3: to voksne bag et udfyldt barn | cirkel (5.2, 5.6) r 2.3; `M1.9 18.5V12.84a3.3 2.64 0 0 1 6.6 0V13.4`; cirkel (18.8, 5.6) r 2.3; `M15.5 13.4V12.84a3.3 2.64 0 0 1 6.6 0V18.5`; udfyldt cirkel (12, 13.2) r 1.6; udfyldt `M9.9 21.5V18.08a2.1 1.68 0 0 1 4.2 0V21.5z` |
  | Generationer | S5: forælder over tre søskende, fokus udfyldt i midten | cirkel (12, 4.3) r 2.1; `M12 6.4v3.4M4.5 9.8h15M4.5 9.8v4.8M12 9.8v4.5M19.5 9.8v4.8`; cirkler (4.5, 17.2) r 2.6 og (19.5, 17.2) r 2.6; udfyldt cirkel (12, 17.2) r 2.9 |
  | Slægtled | Gitter: midterkolonnen med fokus, nabokolonner svage | svag `M1.8 6h4.4M1.8 12h4.4M1.8 18h4.4M17.8 6h4.4M17.8 12h4.4M17.8 18h4.4`; `M9 6h6M9 18h6`; udfyldt rektangel x 8.6 y 10.2 b 6.8 h 3.6 rx 1.8 |
  | Slægtskab | To udfyldte personer og en stiplet bue op til fælles ane | cirkel (12, 4) r 1.9; udfyldte cirkler (5, 19) og (19, 19) r 2.4; stiplet (`1.4 1.9`) `M10.4 5.2C7 8 5 11.5 5 16.4M13.6 5.2C17 8 19 11.5 19 16.4` |
- **Slægtens stamtræ** får samme linje med kun de tre visninger. *Projektejeren 11/12: denne beslutning tages op
  igen senere.*

## Toppen: søgefeltet *(rev. 2)*

- **Topbjælken:** menu, titlen og bogmærker, som i dag.
- **Søgefeltet** står lige under topbjælken i fuld bredde og ligner et søgefelt:
  - lup,
  - fokuspersonens navn (langt navn afkortes med …),
  - »Søg« til højre.
- **Tryk** åbner »Gå til person«. Feltets `accessibilityLabel` er »Gå til person. Viser [navn]«.
- **»Gå til person«** genbruger `PersonPicker` med de nuværende forslag:
  - øverst hjem: »★ Til dig« / »★ Til din forfar« (i Slægtens stamtræ »Til stamfaderen«). Slået fra, når fokus
    allerede er der. Offline, når du ikke findes i eksempeltræet, står der »★ Til dig – du findes ikke i
    eksemplet«,
  - linjernes stamfædre og yngste,
  - Senest set,
  - frit søgefelt.

  Valget sætter fokus, ikke Fra. Visningen bevares.
- **I Slægtens stamtræ** står søgefeltet under `TopBar` med ‹ tilbage til slægtens side. Det afløser
  »Viser … Skift ▾«-rækken.

## Pilene på rækkerne *(rev. 2)*

Vandrette rækker ruller i hele skærmens bredde. Det gælder:
- »Denne generation« og »Børn og grene« i Familie,
- søskende i Generationer. *(rev. 3)* Generationer har ingen pile: søskende skiftes ved at rulle, som i dag.

- **Pilene:** ‹ og › er runde, halvgennemsigtige pile, der ligger over rækkens kanter som overlag, som ved et
  opslag på Instagram.
  - Den synlige cirkel er ca. 32 pt, men trykfladen er mindst 44 pt.
  - Begge pile er skjult ved nul eller én person.
- **Søskendepilene** (»Denne generation«) vælger nabopersonen, som bliver fokus, og rækken
  ruller til den. Pilen vises, når fokus har en nabo i den retning, også når begge kort allerede er synlige.
- **Børnepilene** (»Børn og grene«) ruller rækken én kortposition. Pilen vises, når der er en kortposition uden for
  udsnittet i den retning. Et tryk på et barn gør det til fokus.
- **VoiceOver:**
  - Pilene læses med deres mål: »Forrige søskende: [navn]« / »Næste søskende: [navn]«, og »Flere børn« i
    børnerækken.
  - Den nye position læses op (»2. af 4 søskende«; *(rev. 7)* ordenstal, projektejeren 16/12).
  - Forsvinder en pil efter et tryk, flyttes VoiceOver-fokus til det kort, handlingen landede på.
- **Væk:** knapperne ‹ › ved siden af rækkerne fra første udgave af trin 1.

## Visningerne

### Familie

- **Træet** har samme udseende og indhold som `VariantA`:
  - aner øverst og forældre som kort,
  - »Denne generation« sidelæns,
  - børn og grene.
- **Alt, hvad Familie kan i dag, bevares:**
  - halvsøskende,
  - flere ægteskaber og skilsmisser,
  - børn grupperet efter ægteskab og »Ægteskab ikke angivet«,
  - bogens rækkefølge,
  - »Kun i …«, konfidens og bogens forbehold ved usikre eller manglende forældreled.
  - *(rev. 2)* »Formodet« og andre konfidensmarkører vises og læses op ved den relevante kant, også for børn i
    »Børn og grene« (modellen har barnets konfidens).
- *(rev. 7)* **Forældrene** står i to lige brede rammer side om side: far og mor, eller én forælder og bogens
  »… ikke angivet«. Et langt navn ombrydes inde i sin ramme og skubber aldrig den anden ned under. Én ramme står
  centreret. Tre eller flere forældre (udgaverne nævner hver sin anden forælder) ombrydes som før, fordi tredjedele er
  for smalle.
- *(rev. 7)* **Bedsteforældrene** står i en kolonne over den forælder, de hører til, lige så bred som forælderens
  ramme, og med en streg ned til forælderen. Overskriften er »Bedsteforældre« (»Aner«, når ingen kendes). Kortene
  viser kun navnet, fordi pladsen viser siden; rollen (»Farfar: …«) står i VoiceOver-etiketten. Morsidens kolonne
  står tom, når bogen ikke kender hendes forældre. Ved tre eller flere forældre står rollen synligt på igen.
- *(rev. 7)* **Fokuskortet er selv knappen til profilen**, som personkortene på forsiden. Den særskilte »Åbn
  profil«-knap er væk; et lille »›« i kortets nederste højre hjørne viser, at et tryk nu åbner profilen (ved siden af
  navnet pressede det lange navne sammen). For VoiceOver er kortet en knap med hjælpeteksten »Åbner profilen«.
- **Start:** Skærmen åbner rullet, så fokuskortet og begge kendte forældre er synlige i første skærmbillede.
  - Det måles på en iPhone på 393 × 852 pt med standardtekststørrelse.
  - Er der ikke plads til alle tre over bundlinjen, vinder fokuskortet, så faderen, så moderen (mindst delvist
    synlig).
  - Bedsteforældrene nås ved at rulle op.
- **Væk** *(rev. 2)*:
  - turknapperne og den faste »Er vi i familie med …?«-knap (begge i bundlinjen nu),
  - segmentvalget,
  - linjeknapperne,
  - Fra-linjen.

### Generationer (var Spor) *(rev. 3)*

Generationer er den eksisterende visning (`VariantC`) med dens rulning, snap, kortstørrelser, røde rute og
vejviser. Trin 2 (PR #705) lagde kun dette ovenpå:
- **Ingen overskrift og ingen bjælke over Mor.** Overskriften »Generationer« og linje- eller navnebjælken over Mor
  er væk. Navnet står i søgefeltet og på kortet, og slægtled hører til Slægtled. Mors række står derfor øverst,
  »for nu« (projektejeren 12/12).
- **Kun årstal på kortene** (»* 1830 † 1837«), så navnet får plads. De fulde datoer står på profilen
  (`kunAarstal`).
- **Stiplet streg ved usikre forbindelser** (formodet, omstridt), også på den røde rute til dig. Rutens farve
  erstatter aldrig forbeholdet.
- **Vejviser-pillen beskriver stryg-vejen** (»▲ 1 op · 1 til siden · 1 ned«; ét lodret løb: »▼ 9 ned til dig«).
  Hvert tal er antal stryg i rækkefølge, venstre og højre hedder begge »til siden«. Afløser »generationer« (rev. 3),
  som var forkert, fordi tallet gik både op og ned; »slægtled« forveksles med bogens slægtledstal. Slægtskabet via den
  fælles ane vises af den røde streg (projektejeren 15/12, #715).

**Bevares fra i dag:**
- vejviser og rød rute mod dig med ★ DIG-mærket,
- søskende sidelæns,
- »Hendes slægt ›« *(afløst i rev. 6: Mor vælges på rækken over fokus, se Far/Mor over fokus)*,
- tryk på det valgte kort åbner profilen (der er ingen særskilt »Åbn profil«-knap),
- stryg eller tryk på et søskendekort i fokusrækken skifter søskende.

**Fravalgt** (revision 2's form, bygget, prøvet på telefonen og forkastet 12/12, fordi rulningen blev værre og
pilene var unødvendige):
- linjens navn øverst og mærket »7. led«,
- ▲/▼-pile og trykbare nabokort,
- egen snap-styring efter målte korthøjder,
- slægtledstal i topbjælken.

**Kendt rest (skal efterprøves med VoiceOver):** `VariantC` har ingen `accessibilityActions` til at gå et led op
eller ned. Søskende nås kun ved at trykke på kortene (se Detaljekrav). Det løses senere som en tilføjelse oven på
`VariantC`, ikke ved at bygge visningen om.

### Far/Mor over fokus *(rev. 6, #715)*

**Mål.** I Generationer kan man skifte, hvilken forælder der står over fokus, og følge **moderens** slægt opad
generation for generation, med den røde streg og vejviseren til dig hele vejen. Gitterets hurtige lodrette rulning er
visningens stærkeste egenskab og må ikke blive ringere. Værdien vokser med hver ny slægt, fordi flere mødre får deres
egen slægt i data (i dag ca. 5 af 222, prod-måling 8/12). Forudsætter PR #716 (vejviser-pillen som stryg-vej).

Skitser på lærredet »Aarbogen – mobil navigation«, rækken »Far/Mor over fokus«: Mor-1 (bladring), Mor-2 (mor valgt),
Mor-3 (»Vælg mor«), Mor-5 (fokusplacering) og Mor-6 (forælderen falmer). Mor-1 til Mor-5 viser forælderen fast på
75 %; hviletilstanden er Mor-6's (45 %). Mor-4 (stop ved indgiftet mor) hører til trin 5. Navne og år er opdigtede.

**Projektejerens valg (14–15/12):**
- **Betjening:** stryg på rækken over fokus. Stryg mod venstre → Mor, mod højre → Far. Ingen knap.
- **Begge træer ens** (15/12): Mor kan vælges og følges i Dit stamtræ og i Slægtens stamtræ, når hendes forældre står
  i data. Stoppet ved indgiftede (se »To udgaver af samme træ«) kommer med trin 5 og lægges oven på.
- **Mor uden forældre i data:** hun vises alene, og over hende står »Hendes forældre er ikke registreret«.
- **Fast patri-/matrilineær indstilling:** udskudt til version 2. Faderen er standard, som i dag.
- **Markering:** to prikker ● ○ nederst *inde i* forælderkortet, i beige: inaktiv `surface-sunken` (#ece4d6) med kant
  `ink-muted-on-inverse` (#cabfa9), aktiv `ink-muted` (#655d4f). Ikke bordeaux, ikke over kortet (prøvet og fravalgt
  15/12).
- **Forælderen falmer** (Mor-6): kortet er dæmpet som familien i ro og træder frem under stryget (tabellen nedenfor).
- **Fokusplacering efter en regel**, ikke et fast tal (14/12).
- **Efter telefontest 15/12 (PR #717):**
  - *Forælderkortet* har samme linjer som søskendekortene (navn, år, titel), så navnet står i samme højde.
    »FAR«/»MOR« står lige over kortets øverste kant, til venstre, og falmer med kortet. Ved uenige udgaver står
    forbeholdet i stedet for titlen.
  - *Vejbeskrivelsen* står ikke længere som pille mellem forælderrækken og fokus, men øverst i båndet under træet, over
    hjælpeteksten. Mellemrummet over fokus har kun den røde streg, prikkerne og »FAR«/»MOR«. Noten om manglende
    forældre står lige over »FAR«/»MOR«. Hvor spec'en nedenfor siger »pillen«, menes denne linje.

**Sådan ser det ud**
> *(22/12)* Punkt 1's sideorden og punkt 6 er ændret: i Kvindelinje står mor først, og vælgeren Mandslinje | Kvindelinje
> har afløst hjælpeteksten. Se [2026-12-22-kvindelinje-i-slaegt-design.md](2026-12-22-kvindelinje-i-slaegt-design.md).

1. **Rækken over fokus bladrer som én side.** Forælderen og forælderens søskende udgør én side; stryget skifter hele
   siden, med en synlig kant mellem siderne (Mor-1). Det må ikke ligne rul mellem søskende. Far står altid til
   venstre, Mor til højre; ved ukendt køn hedder kortet »FORÆLDER«, og sideordenen står under Regler.
2. **Hele kolonnen over fokus skifter** til den valgte forælders aner. Fokuspersonen og vejen nedad bevares.
3. **Fokusrækken følger den viste forælder:** den viser den forælders børn på tværs af ægteskaber, i bogens
   rækkefølge. Halvsøskende kan derfor skifte, og »halv«-mærket viser det (Mor-2: Niels).
4. **Forælderkortet** har etiketten FAR, MOR eller FORÆLDER og prikkerne. Én prik pr. mulig forælder; er der kun
   én, vises ingen prikker og intet stryg. **Tryk på kortet åbner profilen.** Bjælken »Hendes slægt ›« over gitteret
   (`TraeSkaerm.tsx:719-746`) fjernes i begge træer; dens to veje (moderens slægt og hendes profil) er nu stryget og
   trykket.
5. **Forælderen falmer:**

   | Hvornår | Forælderkort | Prikker |
   |---|---|---|
   | I ro | 45 %, som familien | fuld styrke, dæmpes aldrig |
   | Når et *vandret* stryg er genkendt | op på 75 % (ca. 0,15 s) | |
   | Efter skiftet | bliver på 75 % | den nye side markeres |
   | Ca. 1 s efter slip | ned på 45 % (ca. 0,3 s) | |
   | Vejviseren siger »Vælg mor« | bliver på 75 %, til der er valgt | prikken mod Mor får en svag glorie |
   | Ny berøring inden 1 s | nedtællingen starter forfra, intet blink | |
   | »Reducer bevægelse« | skifter uden overgang | |

   Et lodret rul, der starter på forælderkortet, må ikke få det til at blinke. Prikkerne tegnes uden for kortets
   gennemsigtighed. Tiderne er startværdier og afgøres i telefontesten.
6. **Hjælpeteksten** nederst bliver »↕ generationer · ↔ søskende · ↔ over dig: far / mor«.
7. **VoiceOver og TalkBack:** forælderkortet har `accessibilityActions` »Vis mor« og »Vis far« (»Vis forælder« ved
   ukendt køn) og læser rolle, navn og position (»1 af 2«) op. Kendt rest som i dag: gitteret mangler handlinger for et led op
   eller ned.

**Fokusplacering.** Fokus står så lavt som muligt, men altid med én hel række synlig under, dog højst 60 % nede og
aldrig højere oppe end i dag (50 %):

```
fokusmidte = max(0.50 · h, min(0.60 · h, h − 190))
```

`h` er gitterets målte højde (`size.h` i `VariantC`), og 190 pt er et halvt kort (52) + mellemrum (34) + et helt
kort (104). Skøn: en 844-pt-iPhone (gitter ca. 492 pt) får 60 %, iPhone SE (ca. 414 pt) 54 %. Luften over og under
bliver forskellig; fokusramme, pille, snap og rød streg følger samme anker. Gælder Generationer, også uden et
forældreskift.

**Regler** *(Claudes valg; runde 2 efter Codex' spec-review 15/12)*

*Forældre og sider*
- **Gyldige forældre** til et barn er `parentsOf` (`parentsByChild`): den første fødselsfamilie og familier, hvor
  udgaverne er uenige. Adoptiv-, pleje- og stedforældre er kun ude, når rollen er registreret som sådan (loaderen
  danner kanter af `partner × barn`, `mobile/src/data/load.ts:475-502`). Kun gyldige forældre kan vælges, og kun
  gyldige kanter kan bære en påvist vej (rød streg, pille).
- **Visningskant.** Rækkerne og `nedBarn` bygger på alle kanter (`childrenByUnion`), så et barn kan stå under en
  forælder B, der ikke er gyldig (barnet står som `barn` i to familier uden udgaveuenighed;
  `packages/core/src/buildModel.ts:84-103`). Den viste række er da B's, som i dag. Forælderkortet viser B som
  aktuel side med etiket efter køn, og de gyldige forældre som de andre sider. B kan ikke nås igen ved stryg, når
  man har forladt siden, og B's kant kan ikke bære den røde streg. Planen tæller tilfældene i prod som diagnose;
  adfærden er defineret uanset tallet.
- **Sideorden** (total): fædre før mødre før ukendt køn; inden for samme køn den første fødselsfamilies forælder før
  udgavernes, dernæst kendt udgave i udgavernes rækkefølge, dernæst id. Startvalget er `parentId` (som i dag).
  `compareParentOrder` bruges ikke, fordi den kun ordner partnere i én familie og kan give lighed.
- **Etiket og prikker.** Én prik pr. side. Køn bestemmer kun rollebetegnelsen (FAR/MOR/FORÆLDER). Har kanten
  udgavemærke (`udgaveUenigByEdge`), siger kortet og oplæsningen »Udgaverne er uenige« (`UDGAVERNE_ER_UENIGE`), med
  udgaven, hvis den kendes, uanset køn. Oplæsning af position efter det faktiske antal sider (»2 af 3«). »Halv« beregnes som i core (`udgaveUenig.test.ts:204`: mulige
  helsøskende mærkes ikke »halv«), ikke ud fra den viste side alene.
- **Nul eller én side:** ingen prikker og intet stryg.

*Stien og valget*
- **Stien bestemmer, hvad der vises.** Det faktiske nabopar i `snapPath` (`snapPath[d-1]` over `snapPath[d]`)
  er den viste forælder. Lodret rul (`moveSnapGen`) og søskendeskift (`moveSnapSib`) ændrer kun stien som i dag.
- **Forældreskift** er en ny store-handling `vaelgForaelder(barn, forælder)` (ikke `setFocus`): stien over barnet
  bygges op ad den valgte forælder og derefter ad gemte valg eller `parentId`; barnet og halen under det bevares, og
  `snapPath[snapDepth] === focusId`. Fokus, søgefeltet og »Senest set« ændres ikke.
- **Gemte valg er præferencer** til næste gang, en sti bygges: `foraeldreValg: { [barn]: forælder }` i træets slot
  (`traeer`, også i `aktiverTrae`'s feltliste, `useStore.ts:657`). Et valg, der ikke længere er gyldigt, ignoreres.
- **Visningsskift med uændret fokus genoptager stien** (sti og hale) i stedet for at bygge den forfra
  (`setVisning`, `useStore.ts:694`). Er fokus ændret i en anden visning, bygges stien med de gemte valg. Accepttest:
  A under mor → søskendeskift til halvsøster B (stadig under mor) → Familie → Generationer viser B under mor.
- **Levetid.** Valgene lever i træets slot ved profil → tilbage, visningsskift og skift mellem de to træer. Et
  træs valg nulstilles ved en eksplicit ny indgang til det træ: søgning, link, `gaaHjem`, `gaaTil` og »Vis i
  stamtræ« fra en profil, også når træet er inaktivt og når det er samme person. En ny graf (genindlæsning,
  live/offline-skift) og koldstart starter uden valg. *Kendt rest:* et link til samme person, som skærmen allerede har
  anvendt i samme indlæsning, nulstiller ikke, fordi appen ikke kan skelne det fra profil → tilbage (plan-review 15/12).

*Vejviseren og den røde streg*
- **Én valgt vej** bærer både pillen og stregen. Slægtsvejen går fra fokus op ad gyldige kanter (`parentsOf`) til én
  fælles ane og derfra ned ad gyldige kanter til dig; fokus eller dig kan selv være den fælles ane. Ingen vej går
  ned og op igen (fx via et fælles barn), og hvert trin, også et lodret, følger en gyldig kant. En visningskant kan
  stadig rulles manuelt, men vejviseren bruger den ikke.
- **Handlingerne udledes ved at simulere storens egne overgange** (`moveSnapGen`, `moveSnapSib` med `nedBarn`-hale,
  `vaelgForaelder`), ikke ved at regne på kanterne alene. En vej, der ikke kan udføres, er ingen vej. Fælles aner
  omfatter fokus og dig selv (dig kan være den skjulte mor; dig kan ligge i den bevarede hale).
- **Rangering af udførlige veje:** færrest handlinger (snaptrin, søskendetrin og nabosider; en visningsside tæller
  med, mens den vises); dernæst
  færrest omstridte kanter; dernæst længst fælles stykke med den viste sti; dernæst en stabil orden på hele
  id-følgen. Ingen kant via ægteskab: forældre uden fælles ane giver ingen vej.
- **Første handling er altid den, der kan udføres nu.** Er det et skift, siger pillen »▸ Vælg mor · Ida Lindeborg«
  (»◂ Vælg far · …«, ved ukendt køn »Vælg forælder«). Pilen peger dertil, hvor forælderen står, som ved søskende
  (projektejeren 15/12); ligger skiftet højere oppe, går pillen først op:
  »▲ 2 op · vælg mor · 3 op · 1 ned«. Et skift tæller ikke som »til siden«. Vejviseren skifter aldrig selv gren.
  Er der flere sider med samme rolle, nævner pillen og skærmlæserhandlingen den **næste** side med navn og position
  (»▸ Vælg mor · Else Brun, 3 af 3«), og et skift over flere sider er flere handlinger. `WayStep` får en trin-type
  for ét sideskift med barn, målforælder og retning, og `ruteTekst` (PR #716) skriver den som »vælg
  mor/far/forælder«.
- **Pillen genberegnes efter hver handling.** Følges rådet, nås dig uden at gentage en navigationstilstand. En
  allerede fundet, efterprøvet restvej beholdes, så længe den kan udføres fra den aktuelle tilstand; der skiftes kun
  til en vej med færre resterende handlinger.
- **Stregen** tegnes på den synlige del af vejen frem til første kant, der ikke vises. Dér markeres fortsættelsen:
  kræver vejen et skift ved forælderrækken over fokus, drejer stregen mod den skjulte side med mærket »MOR ›«
  (Mor-3), og den fravalgte kant får ingen rød streg. Ligger skiftet højere oppe, tegnes de synlige, gyldige kanter
  frem til skiftet (fx op til den viste far), og fortsættelsen markeres på den række, hvor skiftet sker. Stiplingen for usikre kanter bevares på hele vejen.
- **Tre tilstande** holdes adskilt: ingen identitet (»Vælg dig selv i en profil«), ingen påvist vej (vejviser skjult)
  og målet nået (»★ Du er her« / »★ Din forfar er her«).
- **Ydelse:** én delt ruteberegning for pille og streg; søgningen har en fast grænse for arbejdet (antal besøgte
  tilstande) og værn mod
  cyklusser og gentagne personer på vejen; anedata genbruges på tværs af en ren biografiopdatering (`withBios`
  udskifter `model` uden at ændre kanterne, `useStore.ts:59-65`). Core's søgning (`relationship.ts:31`) gemmer kun
  én forgænger pr. ane og kan ikke bruges uændret ved anetab. Er grænsen nået uden en efterprøvet vej, skjules
  pillen og stregen (som »ingen påvist vej«); en efterprøvet restvej beholdes efter reglen ovenfor.

*Gestus og layout*
- **Teknisk retning:** rækken over fokus er en vandret `ScrollView` med `pagingEnabled` og én side pr. mulig
  forælder (hver side er hele rækken). Platformen afgør, om et træk er lodret eller vandret.
- **Siden afgøres én gang** ved afsluttet træk, med eller uden momentum (`onScrollEndDrag` og
  `onMomentumScrollEnd`). Brugertræk, afbrudt træk og programmatisk rul holdes adskilt, og hvert event valideres mod
  aktuelt træ, fokus, række og en stiversion, så et sent event fra en gammel sti ikke gør noget. Fremhævningen
  starter først ved bekræftet vandret bevægelse.
- **Synkronisering efter skift:** efter layout svarer det lodrette offset til den nye `snapDepth`, forældresiden til
  det valgte, og søskenderækken til fokuspersonens indeks. Synkronisér eksplicit, også når rækkernes antal og højde
  er uændret (der kommer intet `onContentSizeChange`), og når rækkenøglen genbruges (`contentOffset` gælder ved
  oprettelse; iOS Fabric anvender ændrede værdier igen). Det centrerede kort, søgefeltet og det kort, der åbnes ved
  tryk, er samme person.
- **Fokusplacering i praksis:** én hel række under fokus kræver mindst 380 pt gitter og at der er en række under;
  under 380 pt gælder gulvet på 50 %. Top- og bundluft udledes af kortets midte, så første og sidste snap kan nås.
  Fokusramme og pille forankres til samme kortmidte, stregen til kortkanterne. Bundteksten må ikke ligge oven på
  nederste række. Noten »Hendes forældre er ikke registreret« har intet snaptrin.
- **Den separate forklaring** »sporet følger faderens linje · moderen står øverst« (`TraeSkaerm.tsx:887`) fjernes i
  begge træer sammen med bjælken.

*Tilgængelighed*
- `accessibilityActions` »Vis mor«/»Vis far«/»Vis forælder« bruger samme handling som stryget. Efter et skift
  ligger skærmlæserens fokus på det nye forælderkort, der læser navn, position og eventuelt forbehold. Skjulte sider
  er ikke tilgængelige. Tryk åbner fortsat profilen. Prøves med stor tekst og »Reducer bevægelse«.

- Kun mobil. Ingen databaseændring.

**Ikke med i #715:**
- fast patri-/matrilineær indstilling (version 2),
- stoppet ved indgiftede i Slægtens stamtræ (trin 5),
- valg af forælder højere oppe end rækken over fokus (man går op og vælger dér),
- etiketter som »mormors far«,
- en kort introduktion første gang (idé 15/12: kortet glider et stykke mod Mor og tilbage, vises én gang). Senere.

**Fravalgt** (prøvet på lærredet og fravalgt af projektejeren 14–15/12):
- prikker over kortet og forælderen fuldt dæmpet uden fremhævning: ikke en forbedring;
- bordeaux prikker: beige passer bedre;
- en mørk streg i skærmkanten ved forælderrækken: kanterne viser allerede forælderens søskende, og en streg i venstre
  kant inviterer til iPhonens tilbage-stryg;
- en knap »Far / Mor« (Codex' forslag): stryget beholdes, og forbeholdene løses med bladring, prikker og
  `accessibilityActions`.

### Slægtled (Kolonner beholdes) *(rev. 3)*

Slægtled er de eksisterende kolonner (`VariantB`):
- Kolonner på 166 pt side om side, med forældre til venstre og børn til højre, og vandret rulning.
- Tryk vælger. ‹ og › viser, hvor der er flere led.
- »Åbn profil« står på den valgte, og »⌖ Centrér« findes. Langt tryk gør en person til ny midte.
- Afsnittene med mulige slægtled (kuld og kilde) og de uforbundne med kilde og forbehold.

**Projektejerens valg 12/12** (tavlerne »Slægtled – kolonnerne beholdes, afskæring rettet« og »Slægtled –
linjens navn, tre forslag«). Trin 3 leverer alt nedenfor:
- **Hele navnet står** på alle kort.
- **Årbogens tælling:** slægtleddet skrives som i bogen, »4. (15.) slægtled«.
- **Ingen overskrift »Slægtled«.** Bundlinjen siger allerede, hvilken visning man er i.
- **»X-linjen« udgår.** Linjens navn fra bogen (fx »Den grevelige linje af 1673«) står én gang i et bånd over
  kolonnerne.
- **»Åbn profil« og »⌖ Centrér«** får trykflader på mindst 44 × 44 pt.
- **Sidekolonnerne i kanten** bliver, som de er.
- Fravalgt på tavlerne: overskriften i faste linjer med »V-linjen« (form A alene), linjens navn i hver kolonne og
  »Linje V«.

**Hvilken koordinat der gælder.** Det gælder både slægtledstallene og linjen.
- **Hvad der tæller:**
  - Kun kilder i `model.udgaver` (DAA-udgaver) tæller.
  - Kun koordinater med en kanonisk linje tæller (se næste punkt). Koordinater uden linje springes over, fx
    koden »1939« (#604). Personer uden koordinat springes også over.
- **Kanonisk linje for en koordinat:**
  - Koblingen går fra kanonisk person-id, `sourceId` og trykt kode gennem kildens stamtavleskema til et entydigt
    lineage-id (`LinjeRaekke.lineageId` i `model.linjeRaekkerBy`, `linjeRaekker.ts`).
  - Den kanoniske linje er posten i `model.lineage.list`, hvor `lineageIdAfNoegle(nøgle)` er lig `lineageId`
    (samme mønster som `personensAdelsnavn`, `adelsnavn.ts`). Linjens navn og `headId` læses dér.
  - Den slår ikke rå `lineage`-rækker op på kilde og kode. 1939's IV svarer fx til 2018-20's V.
  - Mangler koblingen, eller er den tvetydig, har koordinaten ingen linje.
- **Én koordinat pr. person og kanonisk linje:**
  - Koordinaten kommer fra den nyeste udgave med et lokalt slægtled i linjen, målt på `model.udgaver[].aar`.
    Ukendt `aar` regnes som ældst, som i `buildLineage`.
  - Har to udgaver samme `aar`, eller har én udgave flere rækker i linjen med forskelligt `lokal`, har personen
    ingen koordinat i den linje.
  - `lokal` og `gennem` hentes altid fra samme koordinat og blandes aldrig på tværs af udgaver.
  - Parentesen vises, når den valgte koordinat har `gennem` (i bogen kun de to linjer med gennemgående tal).
- **En persons koordinat i en bestemt sammenhæng:**
  - Har personen koordinater i flere kanoniske linjer, og er én af dem båndets, bruges den. Det gælder fx en
    linjestamfar, der står i både III og V.
  - Ellers er personens koordinat entydig, når personen har koordinat i præcis én kanonisk linje.
- **Kolonnens slægtled:**
  - Kolonnens personer med en entydig koordinat (efter reglen ovenfor) sammenlignes. De øvrige springes over.
  - Har de samme kanoniske linje og samme `lokal`, vises tallet. Er de kun uenige om `gennem`, vises `lokal`
    alene.
  - Ellers afgør det valgte kort, når dets egen koordinat er entydig. Ellers vises intet tal.
  - Tal fra forskellige udgaver må gerne stå i samme kolonne, når de er enige. Hver person bærer sin nyeste udgaves
    tal.
- **Ankerkolonnen** viser ankerets koordinat i båndets linje. Uden bånd følger den kolonnereglen.

**Linjebåndet:**
- Båndet følger `anchorId`.
  - Ankerets linjer er de kanoniske linjer for dets koordinater efter reglen ovenfor, også rækker uden `lokal`.
    `model.lineage` bruges kun til navn og `headId`, ikke til at finde linjerne (ikke `kanoniskeLinjer` med dens
    reserve uden skema).
  - Har ankeret én linje, er det den.
  - Har det flere, er det den ene linje, hvor ankeret er `headId`: linjens stamfar som linjens hoved i den nyeste
    udgave med rækker.
  - Giver reglen nul eller flere linjer, vises intet bånd og ingen særskilte linjenavne i kolonnerne.
- Båndet står fast over den vandrette rulning og ruller ikke med kolonnerne. Det tager lidt lodret plads fra
  kolonnerne.
- En kolonne viser kun et linjenavn i kursiv under slægtleddet, når dens viste slægtled hører til én kanonisk
  linje, der afviger fra båndets. En blandet eller ukendt kolonne viser intet linjenavn.

**Kolonneoverskriften** består af separate tekstfelter:
- **Almindelige kolonner:**
  - slægtskab: `columnLabel({ kind, depth, slaegtled: null, linje: null })`, fx »Forældre«,
  - slægtled,
  - eventuelt linjenavn.

  Ud over fjerde led udelades betegnelsen (»N× Tipoldeforældre«), når den nye regel giver et slægtled. Så vises
  kun slægtleddet.
- **Ankerkolonnen** viser kun slægtleddet, når det findes.
- **Kandidatkolonnen** bevarer forbehold, kuld og kilde.
  - Den får aldrig en slægtskabsbetegnelse som »Forældre«, for kandidater er ikke dokumenterede forældre.
  - Kun de koordinater, kandidaterne blev fundet på (den markerede persons kilde og `lokal − 1`, `tree.ts`),
    tæller. Det er ikke hver kandidats nyeste udgave.
  - Tal og linjenavn vises kun, når de koordinater siger det samme. Ellers har kolonnen ingen talrække, og
    forbeholdet står øverst.
- **Uforbundne** bevarer deres overskrift og forbehold.
- **Bredde:** De længste ventede linjer, fx »2× Tipoldeforældre« og »14. (25.) slægtled«, har 18 tegn, ca. 137,5 pt
  ved 11 pt mono med 0,1 em spatiering.
  - De skal stå på én linje hver ved standardtekst i 166 pt. Tallet er beregnet, ikke målt på telefonen.
  - Ved største iOS-tekst ombrydes teksten uden afskæring.

**Navnene:**
- `numberOfLines` fjernes i alle tre korttyper (almindelige, kandidater, uforbundne).
- Det rammer hver syvende: 245 af bogens 1.729 afdøde har navne over ca. 34 tegn (prod, 12/12).
- Navnenes faste `lineHeight` må ikke skære bogstaver af ved største tekst.
- Kortene vokser med indholdet. De efterfølgende kort skubbes ned, og kolonnen ruller lodret som i dag.

**Uændret:**
- kolonnebredden,
- den vandrette rulning og centreringen på ankeret,
- den uafhængige lodrette rulning pr. kolonne,
- tryk og langt tryk,
- `anchorId`, `up` og `down`,
- sidekolonnerne, der stikker ind fra kanten.

**Bundlinjens oplæsning:** »Slægtled – ét slægtled ad gangen« passer til den fravalgte liste. Trin 3 ændrer den
til »Slægtled – slægtleddene side om side«.

**Web ændres ikke:**
- Mobilen får `gennem`, den valgte koordinat og linjens navn pr. kolonne fra en ny core-funktion, der kun tilføjer.
  Det er en bevidst undtagelse fra »kun `mobile/`« (projektejerens valg af B 12/12).
- `columnLabel` og webkolonnerne ændres ikke. Deres eksisterende core-tests står uændrede, og paritetstesten er
  grøn.

**Fravalgt** (revision 2's form; projektejeren 12/12, efter at have set den tegnet):
- ét slægtled i fuld bredde og vejen »Start: [navn] › far«,
- valg pr. forælder (»‹ Far: …« og »‹ Mor: …«) og »[N] børn ›«,
- startpunkt pr. indgang,
- at `anchorId`, `up`, `down`, `selectAncestor` og `selectDescendant` slettes.

**Færdig:**
- **Core-test med rigtige kanoniske linjenøgler** (`slaegt:N:lineage:M:scheme:canonical`) dækker:
  - en omnummereret linje på tværs af udgaver (1939's IV ≡ 2018-20's V),
  - uenige tal (`lokal` og `gennem` fra samme udgave),
  - tvetydigt anker og linjestamfar i to linjer (båndet og ankerkolonnens tal i samme linje),
  - ukendt og ens `aar`, og en kilde uden for `model.udgaver`,
  - blandet kolonne, kandidatkolonne og manglende data.

  De eksisterende forventninger til `columnLabel` står uændrede.
- **Mobilens jest-test** kontrollerer:
  - viste tal og linjenavne, og båndet,
  - at overskriften »Slægtled« og tekst med »-linjen« er væk (testen i `slaegtsnavigation.test.tsx`, der i dag
    kræver overskriften, rettes),
  - fulde navne i alle tre korttyper,
  - 44 pt-trykflader og den nye oplæsning i bundlinjen.
- **Telefontest** med release-build på 393 × 852 pt, ved standardtekst og største iOS-tekst, med VoiceOver. Den
  dækker:
  - synlig tekst uden »…«,
  - båndets placering under vandret rulning,
  - 44 pt-trykflader,
  - valg i begge retninger, »⌖ Centrér« og profil → tilbage,
  - at rulningen føles som før.

  For hvert punkt skrives bestået eller afvigelse i PR'en.

### Slægtskab (var »Er vi i familie?«, ark, kun Dit stamtræ) *(rev. 4)*

Revision 4 (12/12) fastlægger arket oven på koden fra trin 1-3 efter Codex' spec-review. Logikken findes allerede i
`mobile/src/data/ditStamtrae.ts` og `TraeSkaerm.tsx`. Arket flytter visningen, ikke beregningen. Der ændres intet i
`packages/core` eller web.

- **Arket** er en RN `Modal` med `presentationStyle="pageSheet"` over Dit stamtræ (RN 0.85.3: nedstrygning via
  `allowSwipeDismissal` og `onRequestClose`; Androids tilbageknap bruger samme lukkehandling).
  - Træet bliver stående under arket med sin visning, sine vandrette og lodrette rullepositioner og bundlinjens valgte
    visning. Baggrunden kan ikke betjenes, mens arket er åbent.
  - Søgefeltets »Gå til person« og hjem bruges fra træet efter luk, ikke inde i arket.
- **Åbning:**
  - Slægtskab i bundlinjen åbner arket. Knappen kan først bruges, når modellen er klar.
  - *(rev. 5, projektejeren 13/12)* Tror appen, at arket allerede er åbent, når knappen trykkes (iOS kan i sjældne
    tilfælde droppe et ark, der vises, mens profilen glider væk), lukker knappen tilstanden og åbner arket igen i
    næste frame. Knappen kan aldrig blive død.
  - Profilens »Slægtskab« med registreret identitet lukker profilen (`dismissTo`, som i dag) og åbner arket over Dit
    stamtræ med profilen som Til. Uden registreret identitet åbner profilknappen fortsat `/slaegtskab?a=<id>`
    (forskersammenligningen), uændret.
  - Et link med `?til=` (se nedenfor).
- **Arkets titel** er »Find familieforbindelse« *(rev. 5, projektejeren 13/12; dækker også ægteskab og passer, når Fra
  ikke er dig)*. Der er ingen indledning under titlen. Slægtskab-knappen i bundlinjen læses op med samme navn. Ved
  største tekst må titlen gå over to linjer; »Luk« står fast til højre.
- **Fra og Til** står øverst, hver med sin »Skift«, som læses op med navn.
  - Fra er forudfyldt med dig. *(rev. 2)* Fra vises kun her.
  - *(rev. 5)* Fra og Til er felter med etiketten (FRA/TIL) over navnet og »Skift« til højre. Til har desuden »Ryd
    valget« som et ×-felt yderst til højre (som feltet før trin 4), ikke som egen linje.
  - »Skift« viser søgevælgeren inde i samme ark. »Annullér« vender tilbage til arket med fokus på det felt, der blev
    skiftet. Et tryk på et søgeresultat virker, mens tastaturet er oppe.
  - *(rev. 5)* Både Fra og Til viser samme genveje over søgningen, mens feltet er tomt (★ Mig/Min forfar, stamfaderen,
    senest set og linjerne).
- **Svaret** står i ord. Rækkefølgen er den, koden har i dag: før valg → samme person → blodsforbindelse → ægteskab →
  »Ingen blodsforbindelse i Aarbogen«.
  - Samme person bruger Fra-etikettens selvtekst, som i dag (»Det er dig selv« / »Det er din forfar« / »Det er startpersonen«), og har ingen trin.
  - Ægteskab omfatter både egen ægtefælle og Til gift med en blodslægtning.
  - *(rev. 5, projektejeren 13/12)* Ægteskab viser også vejen: fra Fra ad den første blodsvej til blodslægtningen,
    derefter Til som sidste trin, mærket »Ægtefælle til <navn>« med en rude i stedet for en prik. Er Til Fras egen
    ægtefælle, er vejen to trin. Ægteskabssvaret har ingen »JA · N LED«-kicker. Trinene kan trykkes som de andre.
  - Blodsforbindelse viser den første vej, som i dag, med forbeholdet på det konkrete led.
  - Et ændret svar læses op én gang.
- **Vejen:** Trinene viser led og årstal og er links til profiler.
  - Et tryk på et trin lukker arket midlertidigt. Når arket er lukket helt, åbnes profilen. På iOS er »helt lukket«
    `onDismiss`. Android har ikke `onDismiss`, så dér åbnes profilen, når modalen er fjernet (`visible` sat til false
    og næste frame tegnet). Telefontesten sker på iPhone; Android afprøves i emulatoren, ellers står det som kendt
    rest i PR'en.
  - »Tilbage« fra profilen genåbner arket med samme Fra, Til og rulleposition, med fokus på det trin, der blev trykket.
    Kun almindeligt »Tilbage« genoptager det midlertidigt lukkede ark. Trykker man på profilens egen »Slægtskab«, er
    det en ny indgang, som erstatter det gamle forløb (ny Til, Fra nulstilles som ved et link).
  - Profilens »Vis i stamtræ« afslutter den midlertidige tilstand: arket genåbnes ikke, Fra og Til bevares til næste
    gang, og Familie vises ved profilpersonen, også uden identitet.
- **Rulning:** Arket kan rulle, så knapperne aldrig dækker vejen, også ved største tekst og med tastaturet oppe. »Luk«
  er altid synlig. *(rev. 5, projektejeren 13/12)* »Luk« står øverst til højre i arkets faste titellinje sammen med
  titlen, som i appens øvrige ark; den ruller ikke med. Arkets indhold har én venstrekant (16 pt); svarkortet og
  vejens trin flugter med felterne.
- **Åben og lukket** *(rev. 2)*: Beregneren har sin egen tilstand (`ditSammenlignAaben`), adskilt fra Til. Manuel
  genåbning beholder Fra og Til.
- **Handlinger:**
  - »Vis [Til] i træet« vises kun ved gyldigt Til. Den lukker arket og bruger samme store-handlinger som profilens »Vis
    i stamtræ«: Til bliver fokus, visningen bliver Familie, og Til centreres, også når personen allerede var fokus
    (samme id skal også udløse centreringen).
  - Én lukkevej: »Luk« eller stryg ned. Begge viser træet præcis, som det stod.
- **Historik (»Senest set«):** Åbning, luk og valg af Fra og Til giver ingen post. En profil åbnet fra vejen noteres som
  et profilbesøg. »Vis [Til] i træet« noterer det udgående fokus og Til hver højst én gang, med Til øverst. Er de samme
  person, noteres personen én gang.
- **VoiceOver:** Fokus går til arkets titel, når arket er vist, og efter luk til den knap, der åbnede det. Kom arket fra
  en profil eller et link, går fokus til »Slægtskab« i bundlinjen, eller træets overskrift, hvis knappen mangler.
- **`?til=` er en engangsindgang:**
  - Linket venter, til modellen er klar og fokuseret, kanoniseres (samme_som) og bruges én gang. `til` fjernes fra
    adressen, og andre parametre bevares. Det samme link kan bruges igen og åbner arket igen efter Luk (testen i
    `slaegtsnavigation.test.tsx` bevares).
  - Fra nulstilles til den tilgængelige identitet ved et link, men ikke når man selv genåbner arket.
  - Findes ingen identitet i den aktuelle model, åbner arket med tomt, valgbart Fra. Luk viser derefter introduktionen,
    som enhver almindelig indgang til Dit stamtræ uden identitet.
  - Et ukendt Til åbner arket med »før valg«. Mangler Til i eksempeldata (offline), står offlineforklaringen ved Til.
    Linkets mål gemmes særskilt (ikke kun som valgt Til, som bliver `null`), så det kan bruges, når de rigtige data er
    klar. Det erstattes af et nyt Til eller »Ryd valget«.
  - Skifter modellen (fx fra eksempeldata til live), valideres både Fra og Til igen, og et gemt linkmål bruges.
- **Uden identitet:** Profilens forskersammenligning (`/slaegtskab`, når `meId` mangler) bevares uændret.
- **Fravalgt i revision 4:** profilen åbnet *over* arket (to view controllers oven på hinanden på iOS) og en separat
  søgevælger-modal oven på arket.
- **Trin 1-3** *(historik)*: Indtil arket fandtes, åbnede Slægtskab en sammenligning på samme skærm. Den fjernes i trin
  4 sammen med dens Til-felt og Fra-linjen »fra [navn] ▾«. Testene for luk via bundlinjen og søgning under
  sammenligningen erstattes af test for arket.

## Faneikoner *(rev. 2)*

- **Dit stamtræ:** Ionicons `git-network-outline` afløses af træet »R3 · Fem rødder i vifte« fra lærredet
  (projektejeren 11/12): lav bølget løvkrone, kort stamme og fem rødder i vifte. Det er tegnet som streg i
  24-viewBox som `BorgIcon` og `SkjoldIcon` (strøg 1.6, runde ender og hjørner), tre stier:
  `M8 12c-2.5 0-4.3-1.5-4.3-3.4 0-1.5 1.1-2.7 2.7-3C6.8 3.8 9.1 2.5 12 2.5s5.2 1.3 5.6 3.1c1.6.3 2.7 1.5 2.7 3 0 1.9-1.8 3.4-4.3 3.4z`,
  `M10 9.2l2 2 2-2M12 12v3.5` og
  `M12 15.5c-1.5 1.4-4 2.2-7 2.4M12 15.5c1.5 1.4 4 2.2 7 2.4M12 15.5c-.8 2-2.2 3.6-4 5M12 15.5c.8 2 2.2 3.6 4 5M12 15.5V21`.
- **Slægterne:** Skjoldet får et lille udfyldt hjerte i samme farve som resten af ikonet (følger fanens farve:
  grå inaktiv, bordeaux aktiv). Valgt variant (projektejeren 11/12): »H1 · lavere« på lærredet, dvs. hjertet
  midt på i bredden og sænket 1,4 enheder i forhold til første udkast. Hjertets sti i 24-viewBox:
  `M12 14.2c-2.3-1.55-3.3-2.7-3.3-3.9a1.65 1.65 0 0 1 3.3-.45a1.65 1.65 0 0 1 3.3.45c0 1.2-1 2.35-3.3 3.9z`.

## To udgaver af samme træ

Samme komponent (`TraeSkaerm`, `trae: 'dit' | 'slaegt'`) med disse forskelle:

| | Dit stamtræ | Slægtens stamtræ |
|---|---|---|
| Starter ved | Dig / din forfar | Slægtens stamfader eller den person, man kom fra (`fokus`) |
| Visningsvalg *(rev. 8)* | Skifter Familie · Slægt + »I familie?« | Intet: kun Aarbogen |
| Hjem (først i søgefeltet) | »★ Til dig« / »★ Til din forfar« | »Til stamfaderen« |
| Generationer | Vejviser og rød rute mod dig | Vejviser og rød rute kun, når brugeren har en identitet, og der er en vej i slægten. ★ DIG-mærket bevares |
| Linjer | Ingen linjeknapper | Linjechips i topbjælken; et tryk sætter linjens stamfader i midten af Aarbogen *(rev. 8)* |
| Indgiftede | *(rev. 6)* Mor vælges på rækken over fokus i Generationer (se Far/Mor over fokus) | **Stop** (se nedenfor; trin 5). *(rev. 6)* Indtil da som Dit stamtræ |
| Topbjælke | Menu, titel, bogmærker + søgefelt | `TopBar` med ‹ tilbage til slægtens side + søgefelt |
| Tryk på aktiv fane | Skifter til Familie | Slægterne-fanen åbner slægtsarket som i dag |
| Første gang | »Det er mig / min forfar« (`DitStamtraeStart`) | — |

**Stop ved indgiftede i Slægtens stamtræ.** Den indgiftede vises med profil, men ikke med sine forældre og
søskende. Det gælder i alle visninger og i »Gå til person«.
- Hører vedkommende til en anden slægt i data, står der »Hendes slægt: [navn] ›«. Knappen skifter til den slægts
  træ med hende i fokus.
- Findes intet tilgængeligt slægtstræ, er stoppet og profilen nok.

**Hvem er indgiftet** (projektejeren 11/12): Stamtavlens egne familier afgør det, ikke navnet.
- En person er indgiftet, hvis vedkommende kun optræder som ægtefælle i slægtens familier og aldrig som barn.
- Loaderen gemmer et opslag pr. slægt og kanonisk person med de rå `family_member.rolle`-værdier (`barn` /
  `partner`). Klassifikationen bygger på det. Bemærk, at loaderen i dag folder personer sammen efter familie
  (`load.ts`), så opslaget skal laves før sammenfoldningen eller tåle den.
- At stå som barn i slægtens stamtavle, at være linjestamfader eller at være uforbunden i slægten vejer tungere end
  partnerstatus.
- **Adoptiv-, pleje- og stedbørn hører ikke til slægten** (projektejeren 12/12). De får stop som indgiftede.
  Adoptivbørn kan ikke arve adelstitlen og regnes strengt taget ikke til slægten. Plejebørn og stedbørn hører til
  deres egen slægt.
  - Kun rollerne `adopteret_barn`, `plejebarn` og `stedbarn` gør et barn til ikke-slægt. Rollen `barn` tæller som
    slægt.
  - I prod (12/12) står der kun `barn` (943) og `partner` (1.319) i `family_member.rolle`. De tre koder findes i
    `vocab`, men bruges ikke. Adoption nævnes kun i fri tekst (5 narrativer, stedbørn i 2). Et adoptivbarn, der er
    registreret som `barn`, tæller derfor som slægt, indtil en genimport giver det den rigtige rolle. Trin 5 skal
    tage de tre roller med i klassifikationen, så det virker uden ny kode, når de dukker op.
- Ét opslag styrer søgevalg, direkte links (`?fokus=`) og alle tre visninger. En indgiftet kan findes og åbnes med
  profil, men vedkommendes aner og søskende kan ikke følges i dette træ.
- Åbnes en indgiftet direkte, vises vedkommende med profil og stop, ikke en fejl.
- **Til slægten hører:**
  - alle, der står som barn,
  - linjernes stamfædre,
  - de uforbundne personer.

  En hustru, der selv er født i slægten, hører altså til. Slægten har ingen fælles stamfader i data, så reglen må
  ikke bygge på en kæde op til én stamfader.
- **Efternavnet** bruges kun som kontrol i testene. Afvigelser markeres til manuel gennemsyn.
- **Beregningen bag Slægtskab** må gerne gå gennem indgiftede. Stoppet gælder kun det, man kan klikke sig rundt i.
- **Med kun Reventlow i appen** ændrer stoppet næsten intet i dag. Reglen bliver vigtig, når flere slægter kommer
  ind.

## Tilstande, der skal med

- **Første gang:** »Det er mig«, »Det er min forfar« og »Spring over – udforsk en slægts stamtræ«. Skift sker via
  Min side.
- **Uden identitet:**
  - En almindelig indgang til Dit stamtræ viser introduktionen (»Det er mig« …).
  - »Vis i stamtræ« åbner Familie ved den valgte person uden at oprette en identitet. Introduktionen må ikke skjule
    det.
  - `?til=` åbner Slægtskab med tomt, valgbart Fra.
  - Profilens forskersammenligning bevares.
- **Offline med et gemt valg:** eksempeltræet med status og »Prøv igen«.
  - Mangler den gemte person i eksemplet, forklarer hjem-forslaget i søgefeltet det.
  - Et identitetsvalg i eksempeldata gælder kun dér. Ved tilbagevenden til live bruges den gemte identitet og
    rolle.
- **Tom tilstand:**
  - Ved klar model uden gyldigt fokus viser alle tre visninger »Søg efter en person« med en fungerende søgeindgang.
  - Ved nul søgbare personer står »Ingen personer tilgængelige«.
- **Indgange udefra:**
  - »Vis i stamtræ« fra en profil sætter fokus og viser Familie.
  - `?til=` åbner Slægtskab.

## Detaljekrav

- **Trykflader på mindst 44 × 44 pt.** Det gælder også bedsteforældrekortene, »Åbn profil« i Slægtled, pilene og
  bundlinjens knapper. *(rev. 3)* I Slægtled er »Åbn profil« ca. 29 pt og »⌖ Centrér« ca. 23 pt høje i dag (se
  Slægtled).
- **Måling:**
  - På 393 × 852 pt testes standardtekst og største iOS-tekst med VoiceOver.
  - Trykflader er mindst 44 × 44 pt, fri af hinanden og af bundlinjen og fanebjælken.
  - Fokusnavn, »Åbn profil« (Slægtled) og forbehold kan læses.
- **Dynamic Type:**
  - Kort og overskrifter kan vokse, og lange navne får flere linjer.
  - Intet mærke er under `MinimumTypeSize`.
  - *(rev. 3)* Generationer beholder sine faste kortmål og snap-afstande (rør ikke den native rulning). Kortene
    viser kun årstal, så navnet har plads.
  - Bundlinjens pille må gerne afkorte navnet, men aldrig ikonet.
- **VoiceOver:**
  - Man skal kunne høre fokusperson, relation, usikkerhed og position.
  - Man skal kunne skifte søskende og led med knapper. *(rev. 3)* Generationer mangler det endnu (kendt rest, se
    Generationer).
  - Arkets svar læses op, og fokus vender tilbage som beskrevet under Slægtskab (rev. 4).
  - Bundlinjens visninger har valgt tilstand.
- **Betegnelser** *(rev. 2)*:
  - Visningerne hedder »Familie«, »Generationer« og »Slægtled«. Beregneren hedder »Slægtskab«.
  - »Fokus«, »Spor«, »Stamlinje«, »Kolonner« og »Følg linjen« står ikke i UI.
  - Tilbage-knapper bærer destinationens navn.
  - »Led« bruges kun om slægtled.
- **Ingen pynt, der ligner betjening.** Pile og ▾ står kun ved noget, der kan trykkes på. *(rev. 3)* Undtaget er
  Generationers vejviser og rutemarkører fra trin 2.

## Trinene (én PR hver, testes på telefonen) *(rev. 2)*

1. **Bundlinje, søgefelt og Familie, i begge træer.** Første udgave er bygget og prøvet. Ombygningen omfatter:
   - `visning` afløser `variant` (grundregel 6). Bundlinjen (C) skifter visning på samme skærm og afløser
     turknapperne, hjem-knappen og den faste knap. Begge træer bruger foreløbig indholdet A/B/C.
   - Slægtskab (kun Dit stamtræ) åbner og lukker den nuværende sammenligning, med Til og Fra og egen åben/lukket
     tilstand.
   - »‹ Fokus« og den midlertidige Fra-linje under den faste knap fjernes. De nye visningsnavne bruges i hele
     betjeningen.
   - Søgefeltet afløser undertitlen »navn ▾« i begge træer. Hjem-forslaget står øverst i »Gå til person«
     (slægtens mål er standardstamfaderen indtil trin 5).
   - Rækkepilene som overlag i Familie.
   - Grundregel 5 og 6, profil → tilbage og tilstandene uden identitet.
   - Faneikonerne: R3 (fem rødder) og skjoldet med H1-hjertet.
   - Familie starter rullet ind, og grundregel 4 (er bygget).
   - Slægtens linjeknapper bliver stående, til linjeindgangen på slægtens side kommer i trin 5.

   *Færdig:* Projektejeren kan finde sig selv og forældrene uden at rulle, kan skifte mellem de tre visninger i
   bundlinjen og kommer hjem via søgefeltet. Fra kan kun skiftes i Slægtskab. Tilbage fra en profil lander i samme
   visning.
2. **Generationer** *(rev. 3)*. Den eksisterende visning med små tilføjelser: ingen overskrift eller bjælke over
   Mor, kun årstal, stiplede usikre kanter og »generationer« i vejviser-pillen (afløst 15/12 af stryg-vejen, se Generationer). Bygget og prøvet på telefonen
   (PR #705).

   **2b. Far/Mor over fokus** *(rev. 6, #715)*. Alt under »Far/Mor over fokus« i afsnittet Generationer, i begge
   træer. Forudsætter PR #716. Gren `feat/mobil-generationer-mor`. Bygget, PR #717 (15/12); telefontestet på iPhone og godkendt af projektejeren 15/12 (Android ikke rapporteret).

   *Færdig:*
   - **Jest:** forældreskift bevarer fokus og vejen nedad og udskifter kolonnen over; stier af samme og forskellig
     længde; Far → Mor → Far giver samme person i ramme, navn og tryk; halvsøskende i fokusrækken; uenige udgaver
     (tre forældre); kun én kendt forælder (ingen prikker, intet stryg); mor uden forældre (noten); valget huskes ved
     visningsskift og profil → tilbage og glemmes ved søgning, link og koldstart; skiftet kommer ikke i »Senest set«;
     fokusplaceringens formel ved 360, 414, 492 og 820 pt; A → søskendeskift til halvsøster under mor → Familie →
     Generationer viser stadig mor; »Vis i stamtræ« fra en profil nulstiller valgene, også i et inaktivt træ og for
     samme person; skift mellem de to træer bevarer hvert træs valg; visningskant (barn i to familier) med defineret
     side, og B → eneste gyldige forælder; to mødre (sideorden, »2 af 3«, ingen falsk »halv«); udgaveuenighed ved
     blandet eller ukendt køn; et sent scroll-event fra en gammel sti ignoreres. Jest kontrollerer id'er,
     offsetmål, rutekanter og afvisning af sene events; den faktiske visning prøves på telefonen.
   - **Jest, vejviser:** følg pillens råd via de samme store-handlinger, som brugergrænsefladen bruger, indtil
     `meId` nås, med ny beregning efter hver handling og uden at gentage en navigationstilstand. Scenarier: mor →
     mormor, kusine via mor, skift højere oppe (»▲ 2 op · vælg mor«), to skift på vejen, dig er den skjulte mor, dig
     ligger i den bevarede hale, halvsøskende, anetab med to lige veje, anetab hvor faderens vej er lang og et skift
     kort (færrest handlinger vinder), omstridt mor, forældre uden fælles ane og et fælles barn (ingen vej),
     visningskant til et mål der også nås gyldigt (pillen beder om det gyldige skift), Far → Ida → Else (to
     sideskift), budget udtømt før og under navigation (pille skjult, henholdsvis restvej beholdt). Hver rød streg
     svarer til en synlig, gyldig kant; ved et skift lige over fokus får den fravalgte forælder ingen rød streg. Et
     tæt syntetisk anetab holder sig inden for arbejdsgrænsen.
   - Eksisterende tests for bogorden, nedstigningsbarn og faldlinje er grønne; `npx tsc --noEmit` og hele
     mobil-jobbet køres lokalt.
   - **Telefontest (iOS og Android, Release):** hurtig lodret rulning startet på forælderkortet, diagonalt træk, kort
     træk uden momentum, langsomt sideskift, afbrudt træk, søskende-stryg lige efter et snap. Forventet: nul
     sideskift ved lodret, diagonalt-lodret eller afbrudt træk; præcis ét ved et gennemført sideskift; samme
     slutperson ved gentagelse. Far → Mor → Far: det centrerede kort, søgefeltet og profilen er samme
     person. Forælderen falmer uden at blinke ved lodret rul. Fokusplaceringen på den mindste understøttede iPhone
     og en Android, uden overlap med bundteksten. Hurtig rulning gennem mindst 20 generationer på samme telefon som
     udgaven før: ingen sprunget eller hængende snap og ingen synlig forsinkelse af pillen. VoiceOver og TalkBack
     med stor tekst og »Reducer bevægelse«: fokus lander på det nye forælderkort, der læser navn, position og
     eventuelt forbehold, også ved to mødre.
3. **Slægtled** *(rev. 3)*. Kolonnerne beholdes, og alt under »Projektejerens valg 12/12« i afsnittet Slægtled
   leveres: hele navne, årbogens tælling, linjebåndet, ingen overskrift, 44 pt-knapper og den nye oplæsning i
   bundlinjen.

   *Færdig:* som under »Færdig« i afsnittet Slægtled (core-test, jest og telefontest med resultat pr. punkt).
4. **Slægtskab som ark.** Alle svartilstande, trin som links og én lukkevej. Sammenligningen på samme skærm fra
   trin 1 fjernes.
5. **Slægtens udgave.** Linjerne flyttes til slægtens side som linjevalg med kanonisk linjenøgle,
   hjem-forslaget bliver »Til stamfaderen« for linjen, og indgiftede stopper med »Hendes slægt ›«.

Hvert trin skal opfylde:
- Mobilens jest-suite og typetjek er grønne (`npx tsc --noEmit` og `-p tsconfig.test.json`).
- Der er nye tests for grundreglerne, med et træ hvor fokus ≠ dig ≠ Fra, og et med to ægteskaber, halvsøskende og
  et formodet led.
- Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) er grøn.
- Release-build er prøvet på telefonen.
- PR'en har linjen »mobil:« efter skabelonen, og web markeres »ikke relevant, fordi …«.

## Overladt til den, der bygger

- **Bundlinjens nøjagtige mål**, overgangen over træet og pillens animation (slået fra ved »Reducer bevægelse«).
- **Hvordan pilene ruller rækken** (`scrollTo` med målte positioner eller `FlatList.scrollToIndex`).
- **Hvordan »Hendes slægt« finder den anden slægt** i data. Den vises kun, når data kan afgøre det.
