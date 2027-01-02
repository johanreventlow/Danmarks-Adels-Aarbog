# Slægtens data gemt på Vercel (#622)

**Status:** på hylden 2/1-2027, til siden får rigtige gæster (`docs/decisions.md` 2027-01-02). Intet er kodet, og de to valg nedenfor er ikke truffet.

## Kort fortalt

Gæster får slægtens data fra en gemt kopi på Vercel i stedet for at få databasen til at samle dem forfra ved hvert besøg. Databasen skal da
normalt højst samle en slægts data én gang i timen, uanset hvor mange der kigger, og kun én slægts ad gangen. Redaktører og andre, der er logget ind, henter stadig direkte.

Der kræves ingen databaseændring. Det fjerner det opslag, der oftest bliver afvist, men det beviser ikke, hvorfor databasen går i stå.

## To valg, kun projektejeren kan træffe

### 1. Må filen bygges, før betalingen er på plads?

Den 25/12 blev det besluttet, at færdigbyggede sider venter på betalingen, fordi de ville ligge åbent og skulle laves om. Denne fil ligger også åbent.

- **For:** præcis de samme data kan gæster allerede hente direkte i databasen. Filen viser intet nyt. Den er én funktion, som kan fjernes igen, og
  hjemmesiden henter så direkte som i dag.
- **Imod:** når betalingen kommer, skal filen lukkes eller sættes bag login. Det er en opgave mere på den liste.

**Anbefaling:** ja, som en undtagelse for data, gæster i forvejen kan hente. Beslutningen skrives i `docs/decisions.md`.

### 2. Hvor gammel må kopien blive?

Grænsen gælder også, når en person gøres privat. I kopien står navn, titel, køn, årstal, slægtled, fødenavn, familie, skilsmisse og i enkelte
tilfælde et kort kildecitat. Det kan blive stående i slægtens lister. Personens egen side henter direkte og lukker, når siden indlæses på ny.
Blade med biografi og hændelser om personen skal ikke kunne blive stående; se »Bladene på slægtens side«.

Oven i grænsen kommer højst ca. 10 min (CDN og den åbne fane) og den tid, læseren lader siden stå.

| Højst | Følge |
|---|---|
| **24 timer (anbefales)** | Som forsidens fil, hvor det blev valgt 24/11. Hjælper også på dage med få besøg. |
| 1 time | Rettelser slår hurtigere igennem, men er der over en time mellem besøgene, venter næste gæst på databasen som i dag. |

Ved begge valg hentes en ny kopi, når den gamle er over en time, og nogen besøger siden. Haster det at fjerne en person, skal kopierne kunne
slettes med det samme; hvordan, prøves i trin 1. En skjult **slægt** forsvinder inden for ca. 10 min ved begge valg.

## Det, vi ved

- Ét opslag ad gangen: 14 af 14 gik godt (0,7-1,3 s). To eller tre samtidige hænger af og til i 2-3 s, og grænsen er 3 s.
- Slægtens opslag og besiddelsernes slægter er de to tungeste af sidens ca. 25 kald.
- Størrelser målt som gæst 2/1:

| Svar | Rå | Komprimeret (gzip) |
|---|---|---|
| Ahlefeldt | 1.075 kB | 71 kB |
| Reventlow | 980 kB | 80 kB |
| Bardenfleth | 449 kB | 39 kB |
| Revenfeld | 448 kB | 40 kB |
| Walstorp | 46 kB | 3 kB |
| Muggele | 16 kB | 1 kB |
| Besiddelsernes slægter | 16 kB | 1 kB |

**Det, vi ikke ved:** hvor mange gæster siden har, og om mangel på hukommelse er den egentlige årsag. Alle målinger er vores egne besøg.

## Hvorfor forsidens metode ikke er nok

Forsidens fil gemmes kun i Vercels CDN. Ifølge Vercels dokumentation:

- **Kopien gælder kun den udgave af siden, den blev lavet til.** Hver udgivelse begynder forfra. De seneste to uger har der været 1-56 merges til
  main om dagen, så kopien ville ofte mangle.
- **Samtidige besøg på en manglende kopi samles ikke.** Tre gæster giver tre opslag, og det er netop det, der får databasen til at gå i stå.

Forsidens klient venter desuden 2 s og spørger så selv databasen, mens filen stadig bygges. Med slægtens opslag ville det give to samtidige, tunge opslag.

## Løsningen

```
gæst → /api/slaegt-udsnit/<id> → CDN (5 min) → funktion i Frankfurt → Runtime Cache → databasen, kun når kopien mangler eller er over en time
```

Vercels **Runtime Cache** er et lager, funktionen selv læser og skriver. Det er fælles for alle gæster i funktionens region og overlever udgivelser.

### Funktionen (`web/api/`)

- Spørger databasen som gæst med den offentlige nøgle. Databasens egne regler afgør indholdet. Aldrig `service_role`, aldrig læserens login.
- **Adresser:** kun `GET` for en udgivet slægts id eller det faste navn `besiddelser`. Funktionen har selv listen over udgivne slægter: et let opslag, gemt i
  lageret i 5 min. Står id'et der ikke, er svaret 404, uden mærke og uden tungt opslag. Robotter, der prøver tal, når derfor hverken databasens tunge
  opslag eller lagerets skrivekvote, og en slægt, der skjules, forsvinder. Kan listen ikke hentes, er svaret »travlt«. Kald med query omdirigeres som i
  `forside-data.ts` (#462), så der ikke opstår et uendeligt adresserum.
- **Nøglen** i lageret er miljø, formatversion og id. Lageret overlever udgivelser, så formatversionen skal hæves, når svarets form ændres; ellers
  får ny kode gamle svar. En test låser den til det `version`-tal, som `udsnit.ts` accepterer.
- **Indholdet** er det rå svar, gzip-komprimeret, og tidspunktet, hentningen begyndte. Et element må højst fylde 2 MB, og Ahlefeldt fylder allerede 1 MB ukomprimeret.

| Kopien er | Funktionen gør |
|---|---|
| under 1 time | svarer med den |
| 1 time til grænsen | svarer med den og henter en ny i baggrunden (`waitUntil`), hvis ingen anden henter |
| ældre eller mangler | henter, gemmer og svarer, hvis ingen anden henter; ellers »travlt« |

- **Kun ét tungt opslag ad gangen, på tværs af alle slægter og besiddelserne.** Den, der henter, sætter ét fælles, kort mærke i lageret. De andre spørger
  **aldrig** selv databasen: de svarer straks »travlt« (503, `no-store`, `Retry-After`). Mærket slettes, når hentningen er slut, og udløber selv efter 15 s.
  Det er ikke en rigtig lås, så to kan sætte det i samme øjeblik. Det sker sjældent, men kan ske.
- **Efter en afvisning** fra databasen bliver mærket stående i 3 s, så næste forsøg ikke kommer oven i et udfald. En gemt kopi inden for grænsen bevares og
  bruges. En kopi over grænsen bruges aldrig, heller ikke når databasen er nede.
- **Samlet frist på 8 s.** Databasens grænse på 3 s dækker hverken ventetid på en forbindelse eller overførsel. Når fristen er gået, er svaret »travlt«, og kaldet afbrydes.
- CDN'et gemmer et godt svar i 5 min (`s-maxage=300`) uden at give ældre svar videre, og 404 lige så længe.

### Browseren

- **Kun når der intet login er gemt.** Er der et login, eller er det uklart (`gemtLogin()` giver andet end `null`), hentes direkte som i dag. Redaktøren ser
  derfor altid sine rettelser.
- **»Travlt«:** browseren spørger filen igen efter 1-2 s (tilfældigt, så gæster ikke kommer i takt), i op til 20 s i alt. Derefter vises »Prøv igen«, som også
  spørger filen. Databasen spørges ikke direkte, for det er netop den, der er presset. Den nuværende besked om ventetid vises efter 10 s, men dens knap må
  ikke starte et ekstra kald, mens et er i gang.
- **Filen virker ikke** (netfejl, 500, forkert form eller ikke JSON som på den lokale udviklingsserver): så hentes direkte som i dag. Det samme gælder, når funktionen
  melder, at **lageret** ikke virker. Siden er da som i dag, ikke i stykker.
- 404 giver »Findes ikke«.
- Startfilen (`tidligeKald.ts`) sender kaldene til filen i stedet for til databasen på slægtens side og kort, først slægten og så besiddelserne, når slægten er
  landet. I dag sendes de samtidig, og det er de to tungeste kald. Som i dag bruges et svar højst én gang.
- Login midt i hentningen: svaret kasseres som i dag (`glem()`).

### Bladene på slægtens side

Forsidens fil må i dag være op til ca. 25 timer gammel, fordi siden selv henter de synlige personer og kun viser blade om dem (decisions 24/11). På slægtens side
kommer personerne fremover også fra en kopi, og så forsvinder det værn: en person, der lige er gjort privat, kunne få vist et blad med biografi.

Derfor spørger browseren direkte, om personerne på de blade, der er ved at blive vist, stadig er synlige. Det er et lille opslag på få id'er. Et blad om en person,
der ikke er med i svaret, vises ikke. Fejler opslaget, vises ingen personblade, før det lykkes.

### Hvad det koster

Runtime Cache er gratis op til 1.000.000 læseenheder og 200.000 skriveenheder om måneden. En enhed er 8 kB.

- **Skrivning:** alle syv svar hver time hele måneden er ca. 30.000 enheder, når de er komprimeret. Ukomprimeret ville det være ca. 270.000 og over grænsen.
- **Læsning:** højst ca. 14 enheder pr. svar, altså ca. 70.000 svar om måneden ud over dem, CDN'et selv klarer. Hver side bruger to svar.
- Overskrides grænsen, sættes lageret på pause, og browseren henter direkte som i dag.

## Fravalgt

- **Kun CDN som forsiden:** se ovenfor. Kan bruges, hvis Runtime Cache ikke virker i trin 1, men hjælper da kun mellem udgivelser.
- **Filer lavet, når siden bygges:** bliver kun nye ved en udgivelse, og en langsom database ville kunne stoppe udgivelsen.
- **Et stempel for »sidst ændret« i databasen,** så kopien straks fornys efter en rettelse: den bedste løsning på alderen, men kræver en ny åben
  databasefunktion og en ændring i prod. Kan lægges til senere uden at lave resten om.
- **Større database:** hjælper måske alle opslag, men koster hver måned, og årsagen er ikke bevist. Udskudt 25/12.

## Trin

1. **Prøve på en prøveudgave, uden at hjemmesiden bruger filen.** Den skal svare på det, dokumentationen ikke siger klart:
   - Virker Runtime Cache fra en funktion i `web/api/`, og i Edge eller Node? Vercel anbefaler Node. Forsidens fil bruger Edge, fordi Node ikke kunne
     finde vores fælles kode. Den nye funktion kan skrives uden den.
   - Virker filnavnet `[id].ts` uden for Next.js? Ellers bruges en omskrivning i `vercel.json`, og så skal det prøves, hvilken adresse CDN'et gemmer under.
   - Overlever kopien en ny udgivelse?
   - Ender id'et i adressens query? Så må omdirigeringen fra #462 ikke ramme de rigtige kald.
   - Bliver en hentning i baggrunden færdig, efter at svaret er sendt (`waitUntil`)?
   - Kan funktionen se forskel på »ingen kopi« og »lageret virker ikke«?
   - Hvordan slettes alle kopier med det samme, både i lageret og i CDN'et? En person kan stå i flere slægters kopier, så alle slettes. Der slettes to gange med
     20 s imellem, så en hentning, der var i gang, ikke lægger de gamle data tilbage.
   - **Virker lageret ikke, stoppes her,** og projektejeren får det at vide.
2. **Funktionen med test.**
3. **Browseren med test,** derefter prøveudgave, uafhængigt review og PR.
4. **Måling efter udgivelse.** Derefter stamtræet (del 2), som kan bruge samme fil.

## Det skal prøves

- Hver aldersgruppe, især lige over grænsen: kopien må ikke bruges, heller ikke når databasen fejler.
- Ti samtidige kald uden kopi, på samme og på forskellige slægter, giver ét tungt opslag ad gangen, talt i funktionens log. Det samme, når det første opslag bliver afvist.
- Lageret er utilgængeligt: siden virker som i dag.
- Gammel formatversion bruges ikke. Ukendte id'er giver hverken mærke eller tungt opslag.
- Med et gemt login, også et udløbet, kaldes filen aldrig.
- »Travlt« fører aldrig til et direkte opslag, og »Prøv igen« giver aldrig to kald på én gang.
- Svaret fra filen er lig databasens eget svar for alle seks slægter, og det indeholder ingen skjulte personer fra testdata.
- En person gøres privat i testdata, mens kopien er gammel: intet blad om personen på slægtens side, og væk fra listerne ved næste hentning.
- En slægt skjules: 404 inden for ca. 10 min.

## Færdigt, når

- Gammel og ny udgave er åbnet **skiftevis** mindst 30 gange pr. side, og slægtens side bliver klar hver gang i den nye.
- **Kopierne er slettet først**, og derefter er målt én gæst, tre samtidige på samme slægt og tre på hver sin. Ellers måles kun lageret og ikke problemet.
- Uden kopi er siden for én gæst højst 0,5 s langsommere end i dag. Samtidige gæster må vente på hinanden, men skal ende med siden og ikke en fejl.
- Kopien findes stadig efter en udgivelse.

## Det løser ikke

- Sidens øvrige ca. 23 kald går stadig direkte til databasen og kan stadig blive afvist, blot sjældnere, hvis slægtens opslag er det, der presser den.
- Første gæst, når kopien mangler eller er for gammel, venter som i dag. Kommer flere på én gang, venter de på den første.
- Læsere med login, mobilappen og stamtræet har ingen gavn af det endnu. Stamtræet henter hele registret, til del 2 er bygget.
- Forsidens egen fil mangler fortsat efter hver udgivelse og tager ca. 11 s at bygge. Virker lageret, kan den senere flyttes dertil.

## Kilder

Vercels dokumentation, læst 2/1-2027: [CDN Cache](https://vercel.com/docs/caching/cdn-cache), [sletning](https://vercel.com/docs/caching/cdn-cache/purge),
[samling af samtidige kald](https://vercel.com/docs/incremental-static-regeneration/request-collapsing), [Runtime Cache](https://vercel.com/docs/runtime-cache),
[Edge](https://vercel.com/docs/functions/runtimes/edge). Målinger: `docs/superpowers/plans/2027-01-01-flere-slaegter-hentning-622-trin2.md`, opgave 1.
