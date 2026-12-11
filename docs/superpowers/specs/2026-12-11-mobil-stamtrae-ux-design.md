# Mobil »Dit stamtræ« og »Slægtens stamtræ«: roligere skærm, samme funktioner

Dato: 2026-12-11 · Revision 2 (11/12, efter telefontest af trin 1) · Status: revision til projektejerens
godkendelse · Kun mobil (`mobile/`)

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
   - Står man allerede der, er forslaget slået fra og siger det.
   - Det skifter ikke visning.
   - **Stamfaderen i Slægtens stamtræ** er stamfaderen for den linje, Generationer viser for fokus. Hører fokus til
     flere linjer (`Lineage.byPerson` er en liste), bruges linjen fra slægtens side, hvis man kom den vej, og
     ellers den første i listens rækkefølge. Uden for linjerne er det `slaegtensStamfader`. *Claudes valg.*
4. **Et skift af Fra flytter ikke træet.** I trin 1 er `setDitStart` ændret, så den ikke længere kalder
   `setFocus`.
5. **»Senest set« opdateres, når man forlader Generationer eller Slægtled**, med det fokus man står ved. Man
   forlader dem ved at skifte visning eller forlade fanen. Et valg i »Gå til person« (også hjem) noterer det fokus,
   man forlod. Det skal ikke ske ved hvert
   stryg, for så fyldes listen op. I Familie noterer `setFocus` og profilbesøg som i dag. At åbne en profil
   forlader ikke visningen: profilen lægger sig over fanen, og tilbage lander samme sted.
6. **Navigationen har én ejer.**
   - Visningen gemmes pr. træ i storen (`visning: 'familie' | 'generationer' | 'slaegtled'`), men ikke på disken.
     Koldstart åbner Familie med det gemte fokus, som i dag (`useStore.ts:157`).
   - »Vis i stamtræ« fra en profil sætter fokus og skifter til Familie.
   - Et tryk på den aktive fane skifter også til Familie og beholder fokus. *Claudes valg:* det svarer til
     revision 1, hvor et tryk førte tilbage til Fokus.
   - Et nyt valg af identitet flytter fokus til den nye identitet, som `setMe` gør i dag.
   - Visningen i Slægtens stamtræ hører til træet `slaegt` og blandes ikke med Dit stamtræ (`aktiverTrae`).

## Bundlinjen *(rev. 2)*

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
  - Hver knap har en `accessibilityLabel` med en beskrivende sætning, også når navnet ikke står synligt:
    »Familien omkring personen«, »Op og ned gennem generationerne«, »Slægtled som kolonner« og
    »Slægtskab – er vi i familie?«.
- **Navne i pillen:** »Familie«, »Generationer« og »Slægtled«.
  - Navnet »Generationer« er valgt (projektejeren 11/12; visningen hed før Spor og kortvarigt Stamlinje).
  - Visningens navn står også som overskrift øverst i visningen.
- **Ikonerne** (projektejeren 11/12; lærredet »Bundlinjens ikoner – runde 2«) tegner hver visnings form. En person
  er en cirkel, og personen i fokus er udfyldt.
  - Fælles stil: streg i 24-viewBox, `stroke-width` 1.6, runde ender og hjørner, farve = `currentColor`.
  - »Svag« betyder `opacity` 0.45.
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
- søskende i Generationer.

- **Pilene:** ‹ og › er runde, halvgennemsigtige pile, der ligger over rækkens kanter som overlag, som ved et
  opslag på Instagram.
  - Den synlige cirkel er ca. 32 pt, men trykfladen er mindst 44 pt.
  - Ved rækkens ende skjules pilen i den retning.
- **Et tryk** ruller til den forrige eller næste person.
  - I »Denne generation« og i Generationer bliver personen fokus.
  - I »Børn og grene« ruller pilen kun rækken. Et tryk på et barn gør det til fokus.
- **VoiceOver:** Pilene læses som »Forrige søskende: [navn]« / »Næste søskende: [navn]« (»barn« i børnerækken).
  Positionen læses op (»2 af 4 søskende«).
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
- **Fokuskortets »Åbn profil«** er mindst 44 pt.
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

### Generationer (var Spor) *(rev. 2)*

- **Øverst** under søgefeltet står linjens navn som en lille overskrift. Under den står vejviseren mod dig, når
  den findes.
- **Ingen bjælker:** Ingen »‹ Fokus«-linje og ingen generations- eller mor-bjælke over kortene.
- **»7. led«:** Fokuskortet har et lille mærke med slægtledstallet, når bogen har et entydigt tal for personen.
  Ellers vises intet mærke.
- **Sporets vej er uændret:** `buildSnapPath` går fra den ældste kendte ane (via `parentId`, ikke nødvendigvis
  linjens stamfader) ned gennem fokus. For en person uden forældre i data starter sporet ved personen selv.
- **Op og ned med synlige knapper:**
  - De nærmeste kort over og under fokus kan trykkes på og bliver fokus. De læses op som »Gå op til [navn]« og
    »Gå ned til [navn]«.
  - Desuden ligger en rund pil ▲ i sporets øverste kant og en ▼ i den nederste, i samme stil som rækkepilene.
  - Ved sporets ende skjules pilen. VoiceOver siger, at vejen stopper.
  - Pil, kort og stryg lander altid samme sted, fordi de læser den aktuelle `snapPath`. Næste kan være en datter.
- **Søskende** står sidelæns med rækkepilene.
- **Mor** står som sin egen trykflade ved faderens kort, med profil som handling.
  - Har hun egne forældre i data, står der også »Hendes slægt ›«, som i dag.
  - Mor læses fra fokuspersonens egne forældre (`parentsOf`).
- **Bevares i Dit stamtræ:**
  - Vejviseren mod dig (»▲ 3 slægtled · 2 til siden«).
  - Den røde rute og ★ DIG-mærket.
  - Vejviser og rød rute bruger samme kontrol af identitet og farbar vej. Kan der ikke findes en vej til dig, vises
    ingen af dem.
- **»Åbn profil«** står på fokuskortet. Hjælpeteksten må ikke love »tryk for profil« på kort, der ikke kan det.
- **Gestus:** Stryg mellem søskende må ikke kollidere med tilbagestryg fra skærmkanten.

### Slægtled (afløser Kolonner)

- **Ét slægtled i fuld bredde.** Intet afskæres, og overskrifterne knækker ikke midt i ordet.
- **Startpunkt og vej** (projektejeren 11/12):
  - Visningen begynder ved den person, man stod ved, da man skiftede til den.
  - Øverst står vejen fra startpunktet til den liste, man ser, fx »Start: [navn] › far › farfar«. Hvert led kan
    trykkes på og fører tilbage dertil.
  - Startpunktet hører kun til Slægtled og påvirker ingen andre visninger.
  - *Claudes valg (rev. 2):* Hvert skift til Slægtled starter forfra ved fokus.
- **Startlisten** er fokus' søskendeflok med fokus valgt. Har fokus ingen kendt forælder, er listen fokus alene.
- **Fokus er altid den valgte i listen.** Den valgte har en synlig »Åbn profil« på mindst 44 pt.
  - »‹ Forældre til [fokus]« viser forælderens slægtled og vælger forælderen.
  - En separat knap »[N] børn ›« (mindst 44 pt) viser børneflokken under overskriften »Børn af [navn]« og vælger
    det første barn i bogens rækkefølge.
  - Et tryk på et navn vælger personen.
- **»⌖ Centrér«** gør den valgte til nyt startpunkt.
- **Overskrift:** Bogens slægtledstal, hvor data har et entydigt tal.
- **Bevares:**
  - Afsnittene med mulige slægtled (kuld og kilde) og uforbundne personer med kilde og forbehold.
  - Afsnittene har synlige indgange også ved nul dokumenterede forbindelser:
    - Mangler dokumenterede forældre, står »Mulige forældre ›«.
    - Mangler dokumenterede børn, står »Uforbundne i næste led ›«, når der findes nogen.
  - De kaldes aldrig »Børn af …«.

### Slægtskab (var »Er vi i familie?«, ark, kun Dit stamtræ)

- **Åbning:** Arket åbnes:
  - af Slægtskab i bundlinjen,
  - direkte fra en profil,
  - fra et link med `?til=`.
- **Arkets titel** er »Slægtskab«. Spørgsmålet »Er vi i familie?« står som indledning. *Claudes valg.*
- **Fra og Til** står øverst, hver med sin »Skift«, som læses op med navn.
  - Fra er forudfyldt med dig.
  - *(rev. 2)* Fra vises kun her.
- **Svaret** står i ord og dækker alle tilstande, koden kender i dag (`data/ditStamtrae.ts`):
  - før valg,
  - samme person,
  - blodsforbindelse med trin,
  - ægteskab,
  - »Ingen blodsforbindelse i Aarbogen«.
- **Vejen:** Trinnene er links til profiler og viser led og årstal. Forbeholdet står på det konkrete led.
- **Rulning:** Arket kan rulle, så knapperne ikke dækker vejen, også med stor tekst og tastatur.
- **Handlinger:**
  - »Vis [Til] i træet« lukker arket, sætter fokus til Til og skifter til Familie.
  - Én lukkevej: »Luk« eller stryg ned. Begge gendanner træets præcise placering og visning.
- **`?til=` er en engangsindgang:**
  - Parameteren ryddes, når den er brugt. Det samme link åbner arket igen efter Luk (testen i
    `slaegtsnavigation.test.tsx` bevares).
  - Fra nulstilles til dig ved et link, men ikke når man selv genåbner arket.
  - Et ukendt Til åbner arket med »før valg«.
  - VoiceOver får arkets titel som fokus.
- **Uden identitet:** Profilens forskersammenligning (`/slaegtskab`, når `meId` mangler) bevares uændret.
- **Indtil arket findes (trin 1-3)** *(rev. 2)*: Slægtskab i bundlinjen slår den nuværende sammenligning til og
  fra på samme skærm.
  - Til-feltet og Fra-linjen »fra [navn] ▾« står kun der.
  - Et skift til en visning lukker sammenligningen.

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
| Bundlinje | Familie · Generationer · Slægtled · Slægtskab | Familie · Generationer · Slægtled |
| Hjem (først i søgefeltet) | »★ Til dig« / »★ Til din forfar« | »Til stamfaderen« |
| Generationer | Vejviser og rød rute mod dig | Vejviser og rød rute kun, når brugeren har en identitet, og der er en vej i slægten. ★ DIG-mærket bevares |
| Linjer | Ingen linjeknapper | Linjerne bor på slægtens side. Et tryk åbner Slægtens stamtræ ved linjens stamfader, med Generationer valgt |
| Indgiftede | Som i dag; moderen kan følges via »Hendes slægt ›« | **Stop** (se nedenfor) |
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
- Loaderen gemmer et opslag pr. person med de rå `family_member.rolle`-værdier (barn / ægtefælle), og
  klassifikationen bygger på det.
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
- **Offline med et gemt valg:** eksempeltræet med status og »Prøv igen«.
  - Mangler den gemte person i eksemplet, forklarer hjem-forslaget i søgefeltet det.
  - Et valg i eksempeldata må ikke overskrive den gemte identitet.
- **Tom tilstand:** Teksten peger på søgefeltet (»Søg efter en person«).
- **Indgange udefra:**
  - »Vis i stamtræ« fra en profil sætter fokus og viser Familie.
  - `?til=` åbner Slægtskab.

## Detaljekrav

- **Trykflader på mindst 44 × 44 pt.** Det gælder også bedsteforældrepillerne, »Åbn profil«, pilene,
  bundlinjens knapper og »[N] børn ›«.
- **Dynamic Type:**
  - Kort og overskrifter kan vokse, og lange navne får flere linjer.
  - Intet mærke er under `MinimumTypeSize`.
  - Generationers snap-gitter tåler et fokuskort med knap ved stor tekst.
  - Bundlinjens pille må gerne afkorte navnet, men aldrig ikonet.
- **VoiceOver:**
  - Man skal kunne høre fokusperson, relation, usikkerhed og position.
  - Man skal kunne skifte søskende og led med knapper.
  - Arkets svar læses op, og fokus vender tilbage til den knap, der åbnede arket.
  - Bundlinjens visninger har valgt tilstand.
- **Betegnelser** *(rev. 2)*:
  - Visningerne hedder »Familie«, »Generationer« og »Slægtled«. Beregneren hedder »Slægtskab«.
  - »Fokus«, »Spor«, »Stamlinje«, »Kolonner« og »Følg linjen« står ikke i UI.
  - Tilbage-knapper bærer destinationens navn.
  - »Led« bruges kun om slægtled.
- **Ingen pynt, der ligner betjening.** Pile og ▾ står kun ved noget, der kan trykkes på.

## Trinene (én PR hver, testes på telefonen) *(rev. 2)*

1. **Bundlinje, søgefelt og Familie.** Første udgave er bygget og prøvet. Ombygningen omfatter:
   - Bundlinjen (C) skifter `variant` på samme skærm og afløser turknapperne, hjem-knappen og den faste knap.
  - Hjem flytter øverst i »Gå til person«.
   - Slægtskab slår den nuværende sammenligning til og fra med Til og Fra.
   - »‹ Fokus« og den midlertidige Fra-linje under den faste knap fjernes.
   - Søgefeltet afløser undertitlen »navn ▾«.
   - Rækkepilene som overlag afløser knapperne ved siden af rækkerne.
   - `visning` i storen og grundregel 6's skift til Familie (»Vis i stamtræ« og tryk på aktiv fane).
   - Faneikonerne (T3 og skjoldet med hjerte).
   - Slægtens stamtræ får samme bundlinje uden Slægtskab.
   - Familie starter rullet ind, og grundregel 4 (er bygget).

   *Færdig:* Projektejeren kan finde sig selv og forældrene uden at rulle, kan skifte mellem de tre visninger i
   bundlinjen og kommer hjem via søgefeltet. Fra kan kun skiftes i Slægtskab.
2. **Generationer.** Linjenavn og vejviser øverst, »7. led«, kort og pile op og ned, søskendepile, mors trykflade og
   grundregel 1-3 og 5. Vejviser og rød rute bruger samme kontrol af identitet og farbar vej.

   *Færdig:* Grundregel 5 og 6 er testet. Tilbage fra en profil åbnet i Generationer lander i Generationer.
3. **Slægtled.** Afløser Kolonner (`VariantB`) med de navngivne skift og afsnittene for mulige og uforbundne
   personer.
4. **Slægtskab som ark.** Alle svartilstande, trin som links og én lukkevej. Sammenligningen på samme skærm fra
   trin 1 fjernes.
5. **Slægtens udgave.** Linjerne flyttes til slægtens side, hjem-forslaget bliver »Til stamfaderen« for linjen, og
   indgiftede stopper med »Hendes slægt ›«.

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
