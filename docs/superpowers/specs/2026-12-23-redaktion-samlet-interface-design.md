# Redaktionen som ét samlet interface — design for etape 2-7

Dato: 2026-12-23 · Status: **godkendt af projektejeren 2026-12-23** · Samle-issue: #552 (rører #132, #555, #556, #557, #781, #842, #843, #844)

Bygger videre på [redaktionen efter arbejdet](2026-12-22-redaktion-arbejdsgange-design.md) (»22/12-designet«).
**Gælder stadig derfra:** afsnit 7 (etape 2) og de to godkendte planer. Deres opgaver er uændrede, men etapenumrene er nye (tabellen nedenfor),
og planerne er rettet (PR 1 Task 0 Step 4 og PR 2 Task 9). Afsnit 6 her lægger tre leverancer til bagefter.
**Afløst:** rækkefølgen i afsnit 4 og forslagene 5.2 og 5.3. Forslag 5.1 (hvordan et valg mellem udgaver gemmes)
er fortsat åbent og hører til etape 6.

| I 22/12-designet og planerne | Her |
|---|---|
| Etape 3 »Næste sag« | Etape 6. Dog: hvad læserne ser af redaktionens oplysninger, er nu 2c |
| Etape 4 mobil (også issuet i PR 1, Task 0, og »mobil:«-linjerne) | Etape 7. Dog: »+ Tilføj hverv« med kilde er nu 2e |
| Etape 5 resten | Etape 5, uden »Ret« fra siderne, som følger hver etape |

Etape 1 ([design](2026-12-20-redaktion-etape1-tillid-design.md)) er færdig og live.

Review 23/12: byggertjek (Fable), helhedsreview (Fable) og teknisk review af 2c og 2d (Opus), de to sidste med kontrolrunde.
Fundene er rettet i denne udgave.

Dokumentet er en paraply. 2a og 2b har planer; 2c, 2d og 2e kan planlægges herfra. Etape 3-7 får hver et kort eget design, før de planlægges.

## 1. Hvorfor

Projektejerens ord 22/12: »mest en fornemmelse af, at redaktionen ikke passer til indholdet«; det kan være »ret kryptisk
hvordan man skal forstå hvad der sker«; »men mest at der er ting fra web/mobil som jeg ikke kan rette i redaktion - den føles
ikke som et godt og tilpasset værktøj«. Projektejeren vil heller ikke
»mangle funktionalitet og overskueligheden som et samlet redaktionsinterface kan give os«.

Gennemgangen 22/12 (kode og optællinger i prod, ikke klikket igennem) viste disse huller mellem det, læserne ser, og det, der kan rettes:

| Læserne ser | I dag | Kræver databaseændring |
|---|---|---|
| Embeders rolle og periode (506) | Kan ikke rettes. Bogens embeder kan heller ikke fjernes | Ja (22/12-designet 7.4) |
| Ejerforholds rolle og periode (798) | Kan ikke rettes på skærmen; godsets ejerliste kan kun læses | Nej, `red_ret_ejerforhold` findes |
| Stedet for vielse og skilsmisse (292 med sted) | »Stedet kan endnu ikke rettes her«; omvej via Steder | Nej, `red_flyt_fakta_sted` findes |
| Organisationers navn (323) | Hverken ret, sammenlægning eller (på web) oprettelse | Ja, undtagen oprettelse (`red_opret_organisation`) |
| Våbenbeskrivelse og note (3), linjers navn (7), kilders titel (5) | Ingen skrivevej | Ja |
| En bedre oplysning end bogens | Gemmes, men ses kun i navn og leveår, når bogen selv har en værdi; ellers ses den uden mærke | Nej |
| Link fra siden til redaktionen | Web: kun personsiden. Mobil: ingen sider | Nej |

## 2. Mål

1. Alt, læserne ser, kan enten rettes fra den linje, det står på, eller linjen siger, hvor det kommer fra.
2. Redaktionen har ét fast sted at begynde, én menu og én måde at rette på for alle slags poster.
3. En gemt rettelse kan ses på siden bagefter, eller formularen siger før »Gem«, at den ikke kan (fuldt opfyldt for fakta efter 2c).
4. Ingen funktion i den nuværende redaktion går tabt (afsnit 5).
5. En ny slags indhold, fx artikler, kan tilføjes uden at ændre menuens opbygning eller arbejdsbordets ramme.

**Ikke med:** forslag fra medlemmer (#128); flere samtidige redaktører (#397 R37B-6); en ny matcher; omlægning af genimportens
ceremonier; selve artikelfunktionen (afsnit 7 sikrer kun pladsen).

**Det må ikke ske:** at bogens ord ændres eller skjules; at et menupunkt eller en skærm forsvinder uden projektejerens ja; at en
»Ret«-knap vises for andre end redaktører; at en rettelse virker på web og stille mangler på mobil; at læsersiderne bliver
langsommere for gæster (#622).

## 3. Veje, der blev overvejet

| Vej | Fordel | Ulempe |
|---|---|---|
| 1. »Ret« fører til de nuværende skærme | Hurtigst | Man lander stadig i de gamle skærme og deres opdeling |
| **2. Samme arbejdsbord til alt, med »Ret« fra siden og et fælles overblik** (valgt af projektejeren 23/12) | Ét sted, én måde; bygger på etape 2's dele | Mere arbejde; gamle og nye skærme lever side om side i en periode |
| 3. Ret direkte på læsersiden | Føles enklest | Alle læsersider skal bygges om; mangler et samlet sted til dubletter og overblik |

[Klikbare skitser](https://claude.ai/artifact/PBEdVJ1HqKRc47wkXDa89z) (privat, opdigtede personer): 2 er arbejdsbordet, 2b er overblikket.
Hvor skitse og dokument er uenige, gælder dokumentet; skitsernes menu er enklere end afsnit 4.

## 4. Navigation (godkendt af projektejeren 23/12: »lyder godt«)

```
Redaktionen   Overblik  Personer  Godser  Steder  Billeder  Mere ▾   [Søg]   Til Aarbogen ↗
```

| Plads | Rummer |
|---|---|
| **Overblik** | Forældre-konflikter, kildepersonaer, »Sammenlign udgaver«, mulige dubletter, seneste ændringer |
| **Personer** | Personer og familier; kvalitetsarket som en visning af listen |
| **Godser** | Godser og majorater |
| **Steder** | Kortredaktøren |
| **Billeder** | Medier og rettigheder |
| **Mere** | Slægten og linjer, våben, organisationer, kilder, forsidestyring, slettede personer |

- **Tre niveauer:** overblik eller liste → posten → ret en linje i panelet ved siden af.
- **På tværs:** navne på andre poster er links til posten i redaktionen.
- **Tilbage:** listen har samme filter, søgning og plads på listen som før. Filteret står i adressen, så det kan gemmes og deles.
- **Fra en opgaveliste:** »Næste« og »Forrige« følger listen, som den så ud, da man åbnede den.
- **Til og fra læsersiden:** »Ret« ved en linje åbner posten med linjens formular klar. »Vis som læser« fører til samme side hos læseren.
- **Ugemt tekst:** etape 1's advarsel gælder ved alle disse skift.
- **Telefonbredde:** Overblik, Søg og Mere i bunden; »Mere« rummer da alle punkter. Rettepanelet er et ark nedefra. De gamle skærme har intet
  telefonlayout; punkter, der fører til dem, siger »Bedst på computer«.
- Menuen bygges i **etape 3** sammen med Overblik, så »Overblik« og »Søg« aldrig er tomme. Punkterne åbner de gamle skærme, til de nye findes.
  Familier, Majorater og Kvalitetsark får da en indgang under Personer og Godser. Til etape 3 bruges den nuværende menu.
- **Øvetilstand** og dens bjælke står fast i toppen på alle sider, også de nye. GDPR-udbakken (afventende personsletninger) flytter fra
  sidebjælken til Overblik og »Slettede personer«.
- Den gamle sidebjælke ligger inde i `Redaktion.tsx`. Etape 3 må ændre filens ydre ramme, men ikke skærmenes adfærd.
- Nuværende adresser under `/redaktion` virker fortsat.

## 5. Intet går tabt

Listen er funktioner, ikke kun menupunkter. »Bliver« betyder den nuværende skærm, nået fra den nye menu.

| Funktion i dag | Fremover | Etape |
|---|---|---|
| Personens fakta, embeder, godser | Arbejdsbordet; den gamle skærm er standard, til projektejeren skifter | 2 |
| Forældre, ægtefæller, børn; opret person og familie | Arbejdsbordet | 4 |
| Køn, levende, privat, ikke-publiceret | Vises i arbejdsbordet fra 2a; rettes i den gamle skærm til | 4 |
| Biografi, minihistorier, hændelser og deres plads i feedet | Afsnit i arbejdsbordet; til da link til den gamle skærm | 5 |
| Billeder på posten, portræt | Afsnit i arbejdsbordet; til da link | 5 |
| Kildeposter på personen; kobling til samme person i en anden udgave | Afsnit i arbejdsbordet; til da link | 6 |
| Slet person (også helt), Slettede personer | Bliver; nås fra posten og Mere | uændret |
| GDPR-udbakken (afventende personsletninger) | Overblik og »Slettede personer« | 3 |
| Historik og fortryd | Arbejdsbordet fra 2a; på tværs i Overblik | 2 og 3 |
| Kvalitetsark (OCR) | Bliver som visning under Personer | uændret |
| Godser, Majorater: navn, art, ejere, majorat, sammenlæg | Arbejdsbordet | 4 |
| Steder: kortredaktøren | Bliver | uændret |
| Medier: rettigheder, løse, strandede, papirkurv, dubletter, upload | Bliver, med alle køer | uændret |
| Slægten, Våben (også mærke og tilknytning), Organisationer, Kilder (også opret kilde og ny udgave) | Arbejdsbordet | 5 |
| Oprydning i embedernes roller (invariant 9; findes ikke i dag) | Med organisationerne | 5 |
| Forældre-konflikter, Kildepersonaer | Bliver; antal ventende i Overblik | 3, samles i 6 |
| Sammenlign udgaver: kobling | Bliver, til resten er afklaret | 6 |
| Sammenlign udgaver: publicering af valgte personer | Får sin egen liste under Personer, før siden kan lukkes | 6 |
| Feed-styring | Bliver, under Mere | uændret |
| Direkte adresser, også skjulte som `/redaktion/narrative/<id>` | Virker fortsat | alle |
| Mobilens redaktion (person, familie, slægt, medier, sammenlign, forældre-konflikter, historik) | Bliver, som den er, til etape 7 | 7 |

- Etapens eget design begynder med at tælle funktionerne på de skærme, den erstatter, i koden. Listen her er udgangspunktet, ikke facit.
- Den gamle personskærm kan først lukkes, når alle dens rækker har en plads, altså tidligst efter etape 6.
- Før en gammel skærm lukkes, får projektejeren listen over alt, den kan, og hvor det nu findes. Lukningen er sin egen PR efter særskilt ja.

## 6. Etaperne

| Etape | Indhold | Hvad rammer prod? |
|---|---|---|
| **2. Personen** | a) Den samlede personside (godkendt plan PR 1). b) Embeder, godser og erstatning af egen oplysning (godkendt plan PR 2). c) Læserne ser redaktionens oplysning (6.1). d) »Ret« ved hver linje på personsiden (6.2). e) De hurtige huller (6.4) | a, c, d, e: kun web og app. b: databaseblok, kræver særskilt ja |
| **3. Overblik** | Den nye menu (afsnit 4), forside, fælles søgning, lister med filtre, seneste ændringer | Formentlig én ny læsefunktion til »seneste ændringer« på tværs |
| **4. Godser og familier** | Begge i arbejdsbordet; personens status og familie; »Ret« på godssiden | Ventes kun web; versionsvagt på sted (#843) kræver databaseændring |
| **5. Organisationer, våben, linjer, kilder** | Ret navn og beskrivelse; læg organisationer sammen; »Ret« på slægtens og våbnets side | Nye skrivefunktioner |
| **6. Næste sag** | Uenige udgaver, mulige dubletter (personer, godser, organisationer), forældre; lukning af »Sammenlign udgaver« | Afgøres i etapens design (22/12-designet 5.1, 5.4, 5.5) |
| **7. Mobil** | #781, »Ret« på appens sider, arbejdsbordet og hurtige afgørelser | Intet nyt forventet |

- **Hvorfor den rækkefølge i etape 2:** b før c, fordi en ny rettelse af redaktørens egen oplysning først da erstatter den gamle. Ellers ville læserne
  se den gamle under »Andre udsagn«, netop når visningen bliver synlig. a og b viser til da »Læserne ser den ikke endnu«, som er sandt.
- **Hvorfor Overblik før godserne:** projektejeren vil have ét samlet sted. For at etape 3 ikke skal udsætte det, der ikke kan rettes, tages de
  huller, der ikke kræver databaseændring, allerede i 2e.
- Dubletter blandt godser kan lægges sammen allerede nu og i etape 4; organisationer i etape 5. Etape 6 *foreslår* dem.
- Etape 7 kommer sidst, men læservisningen i 6.1 bygges på web og app samtidig. Reglerne lægges i `@daa/core` i hver etape.

**Småtingene fra etape 1.** De tre »mest generende« i #843 (Flyt spærrer, »Læg sammen« åbner sig selv, afkrydsninger ryddes) rettes i
en lille PR før etape 2, fordi kortredaktøren bliver. Historikkens ordlyd i #842 rettes i en lille PR ved siden af 2a. #844's
manglende tests tages med den etape, der rører koden. Resten rettes kun, hvis skærmen bliver, eller når den alligevel ændres;
ellers bortfalder punktet sammen med skærmen.

### 6.1 Læserne ser redaktionens oplysning (etape 2c)

> **Ændret 2026-12-25 (projektejeren):** læserne ser kun kilden, når den er valgt på kildelisten. Redaktørens egen kildetekst er en arbejdsnote og
> vises aldrig for læserne; uden registreret kilde står mærket »Redaktionens oplysning« alene. Det går forud for teksten herunder, også for
> »Kilde ikke registreret«, »Kilden kunne ikke hentes«, gennemsynet af kildetekster og »Kilden kan ses af læserne«. Se `docs/decisions.md` (2026-12-24, etape 2c).

Ændrer beslutningen fra 12/11 om, at redaktionens valg kun ses i navnet øverst og uden markering.

```
Død   1741
      Redaktionens oplysning: 1747. Kilde: kirkebogen for Vesterholt
```

**Hvad er redaktionens?** En valgt påstand, som enten er en vurdering (`udgavens_ord` falsk), eller som hverken har kilde eller bogpost og er
redaktørens egen (`assertion.uforanderlig = false`). Alt andet er bogens eller importens og får aldrig mærket, heller ikke når systemet
ikke kan afgøre udgaven. En anden bogs egne ord er heller ikke redaktionens; det valg hører til etape 6.

**Reglen:** Redaktionens oplysning gælder personen, ikke én udgave. Den vises derfor, uanset hvilken udgave læseren har valgt, og uanset hvilken
udgaves række den er gemt på.

| Læserens linje i dag | Med en redaktionel oplysning |
|---|---|
| Udgaven har en værdi | Bogens ord øverst, redaktionens oplysning under |
| Udgaverne er enige, eller »DAA 1939 skriver: …« | Samme; redaktionens oplysning står sidst |
| »Kun i DAA 1939« | Samme, under den linje |
| Ingen bog har en værdi | Redaktionens oplysning er selve linjen, med mærket |
| Værdien er den samme som den, linjen selv viser | Ingen ekstra linje |

- Der sammenlignes kun med **linjens egen værdi**, ikke med alle bøger. Skriver 2018-20 »1741« og 1939 »1747«, og vælger redaktionen 1747 ud fra en
  kirkebog, står oplysningen under 1741 i 2018-20-visningen, og 1939-visningen får ingen ekstra linje.
- **Fødsel, dåb, død, begravelse og bisættelse:** oplysningen står på linjen med samme faktum, ellers på den første linje af typen. **Andre typer** (titler, dekorationer m.fl.) kan
  have flere: oplysningen følger det faktum, den er gemt på, og de linjer, kernen allerede samler det med. Ellers er den sin egen linje.
- To forskellige redaktionelle oplysninger vises begge, hver med sin kilde. Ens vises én gang.
- Er bogens ord og redaktionens oplysning samlet i én linje, mærkes kun redaktionens del. Var linjen kun et sted, er stedet stadig bogens.
- Et faktum med en redaktionel oplysning må ikke foldes væk som gentagelse eller dæmpet note uden at give oplysningen videre.
- Relative datoer (»3. juni s.å.«) i redaktionens oplysning vises uopløst, og formularen beder om hele datoen.
- Omstridt med valg viser både mærket »omstridt« og oplysningen. Tilbagetrukne fakta er skjult som i dag.
- **Navn, fødenavn og tilnavn er undtaget** og viser det samme som i dag. De styres af navnereglerne, og 225 linjer mere ville være støj.

**Steder er ikke med.** Stedet hører til selve begivenheden og ikke til den enkelte kildes udsagn, så »Stedet er forkert« flytter det for
alle, uden kilde og uden at vise det gamle. Det kan altså rettes og ses straks, men et *andet* sted end bogens kan ikke stå ved siden af bogens.
Det kræver en ændring af datamodellen (#424). Formularen siger det.

**Kilden**

- En DAA-udgave vises som i dag, og en vurdering beholder »jf. …« med ⓘ. En anden registreret kilde, fx en kirkebog, vises som
  »Kilde: …« uden ⓘ, fordi forklaringen »bogen siger ikke dette ordret« ikke passer. Det ændrer beslutningen fra 1/12 for de kilder.
- Redaktørens egen kildetekst vises, som den er skrevet. Tom tekst og standardteksten »(kilde mangler)« vises som »Kilde ikke registreret«.
- **Nævner kildeteksten en udgave**, tæller oplysningen i dag som den bogs egne ord og ville bytte plads med dem. Det må ikke gælde redaktørens
  egne påstande. Navne er undtaget, så navnelinjerne ikke skifter.
- Web og app henter allerede kildeteksten for valgte påstande. Opslaget udvides med `uforanderlig` og bruges også til »Andre udsagn«. Ingen
  ændring af `public_person_facts`, og intet opslag for personer uden sådanne påstande.
- En note på en registreret kilde vises ikke for læserne; den hører til redaktionen (valg 1A, 1/12).
- Fejler opslaget, vises linjen som i dag uden mærke, med »Kilden kunne ikke hentes«. Bogens og redaktionens må aldrig bytte plads ved en fejl.
- **Gennemsyn (invariant 8):** Alle eksisterende kildetekster på personers oplysninger gennemses af projektejeren snarest og senest før 2c, uanset om personen kan ses i
  dag, og om oplysningen er valgt. Listen laves af et script, som projektejeren selv kører; en model læser den ikke. Der er få forskellige
  tekster (højst 15, talt 23/12). Alle formularer med fri kildetekst, også de gamle og appens, siger »Kilden kan ses af læserne«.

**Omfang, talt i prod 23/12 (kun antal, navne undtaget)**

- Hvor bogen har en anden værdi: **1 linje** (en dåb).
- Hvor redaktionens oplysning er valgt hos personer, gæster kan se: **116** (103 titler, 11 dødsfald, 1 dåb, 1 overhoved). Det er loftet over nye
  mærker. Hos personer, gæster ikke kan se, er der ca. 640, næsten alle vurderinger fra præsenslisterne; dem ser kun redaktionen.
- Før merge laver bygget listen med kernens færdige regel, og projektejeren ser den. Listen viser både nye mærker og **linjer, der bytter plads**,
  fordi en rettelse med en kildetekst, der nævner udgaven, ikke længere tæller som bogens ord. Var rettelsen en læsefejl, rettes den som læsefejl først. Er mærket på titlerne støj, kan det slås fra pr. type.

**Teknik**

- `@daa/core` kender værdien undervejs (`valgtVaerdi` i `editionFacts.ts`), men kun når udgaven har en egen værdi, og fjerner den, før læserens output
  dannes. Reglen kræver, at oplysningen føres med fra alle personens rækker, gennem sammenlægning, »enig«, »skriver« og »Kun i«. Det nye felt er
  valgfrit, så linjer uden redaktionel oplysning er uændrede. Navnelogikken må ikke ændre adfærd.
- **Teksten før »Gem«** (»Læserne ser den …«) beregnes ved at køre samme regel på linjerne før og efter rettelsen, med kilden. Den må ikke være en
  fast tekst, for svaret afhænger af kilde og værdi. 2a's tekst og de tests og det facit, der bygger på den, rettes i samme PR.
- Personens fakta på web og i appen, i samme PR.
- **Embeder og ejerforhold er ikke med.** Læserne ser ingen kilde ved embeder. Læsefejl i dem kan rettes i 2b; en bedre oplysning
  venter til etape 4 (godser) og 5 (embeder), hvor visningen afgøres.
- Testene dækker hver række i tabellen, i begge udgaver, og hvert punkt under den, med opdigtede personer.

### 6.2 »Ret« fra personsiden (etape 2d)

- Kun redaktører ser »Ret«. Gæster og medlemmer får hverken knappen eller koden bag den i deres første indlæsning.
- Knapperne slås til med **»Ret denne side«** øverst på siden, så redaktøren ellers ser siden som læserne. Valget gælder, til man slår det fra
  eller lukker fanen.
- »Ret« åbner altid arbejdsbordet, også mens den gamle personskærm er standard, på samme person og udgave med linjens formular åben. Efter
  »Gem« står kvitteringen dér med »Tilbage til siden«, som fører til samme udgave og viser den nye værdi.
- **Sådan findes linjen:** adressen bærer udgaven og faktummets id, fx `/redaktion/person/<id>/samlet?udgave=…&fakta=…`; embeder og ejerforhold
  bruger relationens id. Læserlinjer, der mangler id i dag (»Kun i«, embeder, godser), får det som valgfrit felt. Samler en linje flere, bærer den
  dem alle, og formularen spørger, hvilken det gælder. Findes id'et ikke mere, åbnes personen med »Linjen er ændret siden«. PR 1-planens test
  `laeserens_output_uden_id` lempes tilsvarende i 2d, ikke før.
- Linjer, der er beregnet (leveår, antal, slægtskab), får ikke »Ret«, men »Hvor kommer det fra?«. Det viser de linjer,
  de bygger på, som links, eller en kort forklaring, når der ikke er nogen enkelt linje (slægtskab, antal).
- Linjer, som arbejdsbordet endnu ikke dækker, linker til den gamle skærm. Dækker heller ikke den linjen, står der »Kan ikke rettes endnu«;
  knappen må aldrig føre til en blindgyde. I telefonbredde vises links til de gamle skærme som »Rettes på computer«.
- Links til poster uden for personen (gods, organisation) følger med deres etape.
- Koden til »Ret« hentes først, når en redaktør slår det til. Størrelsen af gæsternes første indlæsning måles før og efter 2c og 2d og skrives i PR'en.
- 2d planlægges efter 2c, fordi begge ændrer læserlinjens felter.

### 6.3 Overblik (etape 3)

- **Søgning** på tværs af personer, familier, godser, steder, organisationer og kilder på navn og årstal. Søgning i bøgernes tekst (#132)
  er ikke med, men søgefeltet skal kunne få den.
- **Kræver din stilling:** kun lister, der kan tælles pålideligt i dag, med antal: forældre uden afgørelse, kildepersonaer, billeder uden
  rettigheder, godser uden sted, uenige datoer. Uenige datoer er først med, når de er målt med kernens regel; et skøn 22/12 sagde
  22 fødsler og 26 dødsfald.
- **Seneste ændringer** på tværs, i samme sprog og med samme »Fortryd«-regler som historikken i etape 1. Tabellerne bag er lukket for
  klienten, så det kræver en læsefunktion kun for redaktionen, med loft på antal og uden fritekst, som `red_historik`.
- **Lister** har samme opbygning for alle slags poster: navn, nøgleoplysning, hvor den står eller bruges, og hvad der skal ses på.
- Fejler ét opslag, siger den del det, og resten vises. Et tal, der ikke kunne hentes, vises aldrig som 0.

### 6.4 De hurtige huller (etape 2e)

Tre ting, læserne ser, som kan rettes uden databaseændring. De bygges i de nuværende skærme og flytter med i etape 4 og 7:

- **Sted for vielse og skilsmisse** på familiens side, når der allerede er et sted (292); at tilføje et manglende sted kommer i etape 4, med den nuværende »Skift sted« (`red_flyt_fakta_sted`). Har stedet
  en præcisering, henviser den til Steder som i dag.
- **Ejerens rolle og periode fra godsets side**, med formularen fra 2b (`red_ret_ejerforhold`). Den retter kun læsefejl og afviser ejerforhold uden
  kilde eller afklaret valg og »ikke et gods«; det siges i formularen.
- **Mobilens »+ Tilføj hverv«**, som 2b lukker, fordi den gemmer uden kilde, åbnes igen med kilde og bogens ordlyd, som 2b's
  databasefunktion kræver. Ellers ville
  den være lukket helt til etape 7.

## 7. Plads til nye slags indhold

Projektejeren 23/12: der kan senere blive brug for »artikler og andre tekster om en person eller et sted« (#557). Det bygges ikke nu, men
rammen skal kunne bære det:

- **Én beskrivelse pr. slags post** (menu, søgning og lister i etape 3; arbejdsbordets del først i etape 4, når der er mere end én slags). Menu, søgning, lister og arbejdsbord læser alle fra én fælles liste, der for hver slags post siger: navn i
  ental og flertal, plads i menuen, hvordan den hentes og søges, hvilke afsnit posten har, og hvilke handlinger der findes. En ny
  slags er en ny indgang i listen plus dens afsnit. Listen er almindelig kode, ikke en indstilling i databasen.
- **Arbejdsbordet er afsnit.** En persons side består af Liv, Familie, Embeder osv. Et afsnit »Tekster« kan senere sættes på person, gods,
  sted og linje uden at ændre rammen.
- **I menuen** begynder »Tekster« under Mere og får egen plads, når der er indhold nok.
- **Tre slags tekst holdes adskilt** for både redaktør og læser: bogens ord (ændres kun som læsefejl), redaktionens egne tekster (kan
  redigeres) og andres artikler (en kilde, evt. med fil).

**Hvad databasen kan i dag, og hvad der mangler:** `narrative` bærer bogens tekster om enhver slags post. `story` bærer redaktionens
minihistorier, men kun om én post ad gangen og kun med bøgerne som kilde. En artikel kan være en `source`, med filen i `media`.
Det, der mangler, er at én tekst kan handle om flere poster; det passer til den generiske relation (invariant 2). Afgøres i #557's eget design,
herunder ophavsret til andres artikler og regler for tekster, der nævner nulevende (invariant 8).

Prøven på, at rammen holder: i etape 4 tilføjes godser og familier uden ændringer i menuens eller arbejdsbordets fælles kode ud over nye
indgange og afsnit. Holder det ikke, rettes rammen dér.

## 8. »Sammenlign udgaver«

Bliver **ikke** et fast værktøj; beslutningen fra 15/11 om midlertidig afvikling står. 5.3 i 22/12-designet bortfalder.

- Koblingsarbejdet er stort set gjort: 818 »samme person« og 212 »ikke samme person« i prod, seneste kobling 1/12. Nye udgaver kobles
  gennem kildepersonaerne.
- Det faste er, at **forskelle mellem udgaverne** vises på personen i arbejdsbordet (etape 2a), og at uenige datoer kan findes som en liste
  (etape 3 og 6).
- Siden lukkes, når alle kandidater har et ja eller nej, og publicering og historik, som den også rummer, har en ny plads.

## 9. Kobling til genimportens roadmap

| Krav | Svar |
|---|---|
| Roadmapmål | Intet nyt trin; omprioriterer ikke 7b |
| Led i værdikæden | »Menneskelig afgørelse« og offentlig læsning med kildehenvisning |
| Slags leverance | Generel; ingen udgavenavne i overflader |
| Værdi | Redaktøren kan rette det, siden viser, uden ark; læseren ser redaktionens oplysning med kilde |
| Færdigbevis | Afsnit 10 |
| Erstatter | De gamle indholdsskærme én ad gangen (afsnit 5); ark-vejen for organisationer, våben og kilder i etape 5 |

## 10. Færdigbevis

Projektejeren gennemfører opgaverne i preview, når etapens sidste del er klar, med start på læsersiden (etape 3: fra Overblik). Nye skærme prøves
i computer- og telefonbredde:

| Opgave | Etape |
|---|---|
| Ret et dødsår, der er læst forkert, og se det på siden | 2 |
| Tilføj en bedre begravelsesdato, og se den under bogens ord | 2 |
| Ret et embedes periode | 2 |
| Skift til den anden udgave, og se, at rettelsen stadig vises | 2 |
| Tryk »Hvor kommer det fra?« ved leveårene, og find linjen | 2 |
| Ret stedet for en vielse og en ejers periode fra godsets side | 2 |
| Tilføj et hverv med kilde i appen | 2 |
| Find seneste ændring fra Overblik, og fortryd den | 3 |
| Ret et gods' navn og en families oplysninger uden at forlade arbejdsbordet | 4 |
| Læg to stavemåder af samme organisation sammen | 5 |
| Afgør et dødsår, hvor udgaverne er uenige | 6 |

Desuden i hver etape: læsernes nuværende tests er grønne; et tjek af, at en gæst ikke får »Ret«; »mobil:«-linje i PR'en; ingen nye rettigheder til gæster.

Skrevet i `docs/decisions.md` 23/12: den nye rækkefølge (afløser 22/12), 6.1 (ændrer 12/11, og 1/12 for
andre kilder end DAA), at »+ Tilføj hverv« åbnes igen i 2e, og at 15/11 om »Sammenlign udgaver« står.

## 11. Overladt til byggeren

Komponentopdeling og navne; hvordan den fælles liste i afsnit 7 skrives; hvordan de gamle skærme lægges ind i den nye menu; ordlyd af knapper og fejl i almindeligt dansk; hvordan filtre skrives
i adressen; hvordan den gamle skærms dele genbruges uden at ændre dens adfærd.

## 12. Valg truffet i designet, godkendt med det 23/12

- »Ret« slås til med »Ret denne side« og er ikke altid synlig for redaktøren.
- Redaktionens oplysning vises, uanset hvilken udgave læseren har valgt. Navne, fødenavne og tilnavne er undtaget.
- Også oplysninger, som ingen bog har, får mærket (højst 116 linjer i dag).
- De hurtige huller tages i 2e, så Overblik ikke udsætter dem.
- Den nye menu kommer med Overblik i etape 3, ikke i etape 2.
- Redaktørens frie kildetekst vises for læserne; de eksisterende gennemses først.
- Et sted med en bedre kilde end bogens kan ikke vises ved siden af bogens sted (#424).
- Bedre oplysninger om embeder og ejerforhold ses først af læserne i etape 4 og 5.
- Overblik kommer efter personerne og før godserne.
- De tre værste fejl i kortredaktøren rettes før etape 2.
- Mobilens redaktion kommer sidst, men læservisningen følger med samtidig.
