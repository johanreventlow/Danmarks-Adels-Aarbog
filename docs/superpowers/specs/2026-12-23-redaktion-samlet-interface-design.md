# Redaktionen som ét samlet interface — design for etape 2-7

Dato: 2026-12-23 · Status: **udkast, afventer projektejerens godkendelse** · Samle-issue: #552 (rører #132, #555, #556, #557, #781, #842, #843, #844)

Bygger videre på [redaktionen efter arbejdet](2026-12-22-redaktion-arbejdsgange-design.md) (»22/12-designet«).
**Gælder stadig derfra:** afsnit 7 (etape 2) og de to godkendte planer, som udføres uændrede. Afsnit 6 her lægger to leverancer til bagefter.
**Afløses ved godkendelse:** rækkefølgen i afsnit 4 og forslagene 5.2 og 5.3. Forslag 5.1 (hvordan et valg mellem udgaver gemmes)
er fortsat åbent og hører til etape 6.
Etape 1 ([design](2026-12-20-redaktion-etape1-tillid-design.md)) er færdig og live.

Review: byggertjek og designreview 23/12 (Fable); fundene er rettet i denne udgave.

Dokumentet er en paraply. Etape 2 kan planlægges herfra. Etape 3-7 får hver et kort eget design, før de planlægges.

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
- Den gamle sidebjælke ligger inde i `Redaktion.tsx`. Etape 3 må ændre filens ydre ramme, men ikke skærmenes adfærd.
- Nuværende adresser under `/redaktion` virker fortsat.

## 5. Intet går tabt

| I dag | Fremover | Hvornår |
|---|---|---|
| Personer | Arbejdsbordet; den gamle skærm er standard, til projektejeren skifter | 2 |
| Kvalitetsark (OCR) | Bliver som visning under Personer; arbejdsbordet bruger dets rettevej for »læst forkert« | uændret |
| Familier | Arbejdsbordet; åbnes fra personen og i søgningen | 4 |
| Godser, Majorater | Arbejdsbordet: navn, art, ejere, majorat, sammenlæg | 4 |
| Steder (kortredaktøren) | Bliver som specialværktøj | uændret |
| Medier | Bliver som specialværktøj | uændret |
| Slægten, Våben, Organisationer, Kilder | Arbejdsbordet | 5 |
| Forældre-konflikter, Kildepersonaer | Bliver; nås fra Overblik med antal ventende | 3, samles i 6 |
| Sammenlign udgaver | Bliver, til resten er afklaret; lukkes derefter med projektejerens ja (afsnit 8) | 6 |
| Feed-styring, Slettede personer | Bliver, under Mere | uændret |

Før en gammel skærm lukkes, får projektejeren en liste over alt, den kan, og hvor det nu findes. Lukningen er sin egen PR efter særskilt ja.

## 6. Etaperne

| Etape | Indhold | Hvad rammer prod? |
|---|---|---|
| **2. Personen** | a) Den samlede personside (godkendt plan PR 1). b) Embeder, godser og erstatning af egen oplysning (godkendt plan PR 2). c) Læserne ser redaktionens oplysning (6.1). d) »Ret« ved hver linje på personsiden (6.2) | a, c, d: kun web og app. b: databaseblok, kræver særskilt ja |
| **3. Overblik** | Den nye menu (afsnit 4), forside, fælles søgning, lister med filtre, seneste ændringer | Formentlig én ny læsefunktion til »seneste ændringer« på tværs |
| **4. Godser og familier** | Begge i arbejdsbordet; sted for vielse; ret ejer fra godset; »Ret« på godssiden | Ventes kun web; versionsvagt på sted (#843) kræver databaseændring |
| **5. Organisationer, våben, linjer, kilder** | Ret navn og beskrivelse; læg organisationer sammen; »Ret« på slægtens og våbnets side | Nye skrivefunktioner |
| **6. Næste sag** | Uenige udgaver, mulige dubletter (personer, godser, organisationer), forældre; lukning af »Sammenlign udgaver« | Afgøres i etapens design (22/12-designet 5.1, 5.4, 5.5) |
| **7. Mobil** | #781, »Ret« på appens sider, arbejdsbordet og hurtige afgørelser | Intet nyt forventet |

- **Hvorfor den rækkefølge i etape 2:** b før c, fordi en ny rettelse af redaktørens egen oplysning først da erstatter den gamle. Ellers ville læserne
  se den gamle under »Andre udsagn«, netop når visningen bliver synlig. a og b viser til da »Læserne ser den ikke endnu«, som er sandt.
- Dubletter blandt godser kan lægges sammen allerede nu og i etape 4; organisationer i etape 5. Etape 6 *foreslår* dem.
- Etape 7 kommer sidst, men læservisningen i 6.1 bygges på web og app samtidig. Reglerne lægges i `@daa/core` i hver etape.

**Småtingene fra etape 1.** De tre »mest generende« i #843 (Flyt spærrer, »Læg sammen« åbner sig selv, afkrydsninger ryddes) rettes i
en lille PR før etape 2, fordi kortredaktøren bliver. Historikkens ordlyd i #842 rettes i en lille PR ved siden af 2a. #844's
manglende tests tages med den etape, der rører koden. Resten rettes kun, hvis skærmen bliver, eller når den alligevel ændres;
ellers bortfalder punktet sammen med skærmen.

### 6.1 Læserne ser redaktionens oplysning (etape 2c)

Ændrer beslutningen fra 12/11 om, at redaktionens valg kun ses i navnet øverst og uden markering.

```
Død   1741
      Redaktionens oplysning: 1747. Kilde: kirkebogen for Vesterholt
```

**Reglen**

- Vises under bogens linje, når redaktionen har valgt en anden værdi end den, udgaven skriver. Bogens ord er uændret og står øverst.
- Har udgaven ingen egen værdi, er redaktionens oplysning selve linjen, som i dag. Den får nu mærket »Redaktionens oplysning«.
- Gælder også linjer, der kun står i en anden udgave (»Kun i DAA 1939«). Ellers ville en rettelse dér ikke kunne ses i den nyeste udgave.
- En vurdering med henvisning til en bog (»jf. DAA 1939«) er redaktionens oplysning. En anden bogs egne ord er det ikke; det valg hører til etape 6.
- Samler en linje flere fakta, vises redaktionens oplysning én gang pr. forskellig værdi.
- **Navne er undtaget.** De ses allerede øverst, og 119 navnevalg i prod ville give en ekstra linje.

**Steder er ikke med.** Stedet hører til selve begivenheden og ikke til den enkelte kildes udsagn, så »Stedet er forkert« flytter det for
alle, uden kilde og uden at vise det gamle. Det kan altså rettes og ses straks, men et *andet* sted end bogens kan ikke stå ved siden af bogens.
Det kræver en ændring af datamodellen (#424). Formularen siger det.

**Kilden**

- Bog og side vises som i dag. Redaktørens egen kildetekst vises, som den er skrevet; i dag står der »Kilde ikke registreret«.
- Teksterne er skrevet uden tanke på læserne og kan nævne nulevende (invariant 8). Derfor: de, der vil blive synlige den dag, det går live,
  vises for projektejeren først, og alle formularer, der tager en fri kildetekst (også de gamle og appens), siger »Kilden kan ses af læserne«.
- En kildetekst, der kun nævner den viste udgave, regnes i dag som bogens egne ord og får ikke linjen. Det ændres ikke.

**Omfang**

- En optælling i databasen 23/12 gav én linje (en dåb) uden navne. Den dækker kun linjer, hvor bogen har en anden værdi. Der tælles igen med
  kernens færdige regel, også for de linjer, der kun får mærket, før det merges. Er tallet over 20, ser projektejeren listen først.
- `@daa/core` kender værdien undervejs (`valgtVaerdi` i `editionFacts.ts`), men fjerner den, før læserens output dannes. Værdi og kilde skal føres
  hele vejen, også gennem sammenlægning af linjer og »Kun i«. Det nye felt er valgfrit, så linjer uden redaktionelt valg er uændrede;
  navnelogikken, der bruger `valgtVaerdi`, må ikke ændre adfærd.
- Personens fakta på web og i appen, i samme PR. Samme PR skifter 2a's tekst »Læserne ser den ikke endnu« til »Læserne ser den på siden« og
  retter de tests og det facit, der bygger på den.
- **Embeder og ejerforhold er ikke med.** Læserne ser ingen kilde ved embeder. Læsefejl i dem kan rettes i 2b; en bedre oplysning
  venter til etape 4 (godser) og 5 (embeder), hvor visningen afgøres.

### 6.2 »Ret« fra personsiden (etape 2d)

- Kun redaktører ser »Ret«. Gæster og medlemmer får hverken knappen eller koden bag den i deres første indlæsning.
- Knapperne slås til med **»Ret denne side«** øverst på siden, så redaktøren ellers ser siden som læserne. Valget gælder, til man slår det fra
  eller lukker fanen.
- »Ret« åbner arbejdsbordet på samme person og udgave med linjens formular åben. Efter »Gem« står kvitteringen dér med
  »Tilbage til siden«, og siden viser den nye værdi.
- Linjer, der er beregnet (leveår, antal, slægtskab), får ikke »Ret«, men »Hvor kommer det fra?«, som åbner den linje, de bygger på.
- Linjer, som arbejdsbordet endnu ikke dækker, linker til den gamle skærm. Dækker heller ikke den linjen, står der »Kan ikke rettes endnu«;
  knappen må aldrig føre til en blindgyde. I telefonbredde vises links til de gamle skærme som »Rettes på computer«.
- Links til poster uden for personen (gods, organisation) følger med deres etape.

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

## 7. Plads til nye slags indhold

Projektejeren 23/12: der kan senere blive brug for »artikler og andre tekster om en person eller et sted« (#557). Det bygges ikke nu, men
rammen skal kunne bære det:

- **Én beskrivelse pr. slags post.** Menu, søgning, lister og arbejdsbord læser alle fra én fælles liste, der for hver slags post siger: navn i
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
| Find seneste ændring fra Overblik, og fortryd den | 3 |
| Ret en ejers periode fra godsets side og stedet for en vielse | 4 |
| Læg to stavemåder af samme organisation sammen | 5 |
| Afgør et dødsår, hvor udgaverne er uenige | 6 |

Desuden i hver etape: læsernes nuværende tests er grønne; et tjek af, at en gæst ikke får »Ret«; »mobil:«-linje i PR'en; ingen nye rettigheder til gæster.

Ved godkendelsen skrives i `docs/decisions.md`: den nye rækkefølge (afløser 22/12), 6.1 (ændrer 12/11), og at 15/11 om »Sammenlign udgaver« står.

## 11. Overladt til byggeren

Komponentopdeling og navne; hvordan den fælles liste i afsnit 7 skrives; hvordan de gamle skærme lægges ind i den nye menu; ordlyd af knapper og fejl i almindeligt dansk; hvordan filtre skrives
i adressen; hvordan den gamle skærms dele genbruges uden at ændre dens adfærd.

## 12. Mine valg, som projektejeren ikke har taget stilling til

- »Ret« slås til med »Ret denne side« og er ikke altid synlig for redaktøren.
- Navne er undtaget fra »Redaktionens oplysning«-linjen.
- Den nye menu kommer med Overblik i etape 3, ikke i etape 2.
- Redaktørens frie kildetekst vises for læserne; de eksisterende gennemses først.
- Et sted med en bedre kilde end bogens kan ikke vises ved siden af bogens sted (#424).
- Bedre oplysninger om embeder og ejerforhold ses først af læserne i etape 4 og 5.
- Overblik kommer efter personerne og før godserne.
- De tre værste fejl i kortredaktøren rettes før etape 2.
- Mobilens redaktion kommer sidst, men læservisningen følger med samtidig.
