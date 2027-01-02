# Slægtens data gemt på Vercel (#622)

**Status:** forslag til projektejeren, 2/1-2027. Intet er kodet, og intet må kodes, før de to valg nedenfor er truffet.

## Kort fortalt

Gæster får slægtens data fra en gemt kopi på Vercel i stedet for at få databasen til at samle dem forfra ved hvert besøg. Databasen skal da
højst samle en slægts data én gang i timen, uanset hvor mange der kigger. Redaktører og andre, der er logget ind, henter stadig direkte.

Der kræves ingen databaseændring. Det fjerner det opslag, der oftest bliver afvist, men det beviser ikke, hvorfor databasen går i stå.

## To valg, kun projektejeren kan træffe

### 1. Må filen bygges, før betalingen er på plads?

Den 25/12 blev det besluttet, at færdigbyggede sider venter på betalingen, fordi de ville ligge åbent og skulle laves om. Denne fil ligger også åbent.

- **For:** præcis de samme data kan gæster allerede hente direkte i databasen. Filen viser intet nyt. Den er én funktion, som kan fjernes igen, og
  hjemmesiden henter så direkte som i dag.
- **Imod:** når betalingen kommer, skal filen lukkes eller sættes bag login. Det er en opgave mere på den liste.

**Anbefaling:** ja, som en undtagelse for data, gæster i forvejen kan hente. Beslutningen skrives i `docs/decisions.md`.

### 2. Hvor gammel må kopien blive?

Kopien er højst så gammel, også når en person gøres privat. Personens egen side henter altid direkte og lukker med det samme. Det er navn,
årstal og familie i slægtens lister, der kan blive stående.

| Højst | Følge |
|---|---|
| **24 timer (anbefales)** | Som forsidens fil, hvor det blev valgt 24/11. Hjælper også på dage med få besøg. |
| 1 time | Rettelser slår hurtigere igennem, men er der over en time mellem besøgene, venter næste gæst på databasen som i dag. |

Ved begge valg hentes en ny kopi, når den gamle er over en time, og nogen besøger siden. Haster det at fjerne en person, skal kopierne kunne
slettes med det samme; hvordan, afgøres i trin 1.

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
- Svarer kun på `GET` for et slægts-id (1-9 cifre uden foranstillet nul) eller det faste navn `besiddelser`. Alt andet giver 404 uden at spørge databasen.
  Kald med query omdirigeres som i `forside-data.ts` (#462), så der ikke opstår et uendeligt adresserum.
- **Nøglen** i lageret er miljø, formatversion og id. Lageret overlever udgivelser, så formatversionen skal hæves, når svarets form ændres; ellers
  får ny kode gamle svar. En test låser versionen til det `version`-tal, som `udsnit.ts` accepterer.
- **Indholdet** er det rå svar, gzip-komprimeret, og tidspunktet for hentningen. Et element må højst fylde 2 MB, og Ahlefeldt fylder allerede 1 MB ukomprimeret.
- **Alder:**

| Kopien er | Funktionen gør |
|---|---|
| under 1 time | svarer med den |
| 1 time til grænsen | svarer med den og henter en ny i baggrunden |
| ældre eller mangler | henter, gemmer og svarer |

- **Kun én henter ad gangen.** Den første sætter et kort mærke (10 s) i lageret. De andre venter op til 4 s på kopien og spørger først derefter selv.
  Mærket er ikke en rigtig lås, så to kan nå det i samme øjeblik. Det er sjældnere end i dag, men ikke umuligt.
- **Fejl:** databasens afvisning giver 503 med `no-store`, og en gemt kopi inden for grænsen bevares. En kopi over grænsen bruges aldrig, heller ikke når databasen er nede.
- **Slægten findes ikke** (databasen svarer `null`): 404, gemt i CDN'et i 5 min, men ikke i lageret. En slægts kopi slettes samtidig, så en slægt, der skjules, forsvinder ved næste hentning.
- CDN'et gemmer i 5 min (`s-maxage=300`) uden at give ældre svar videre. Den samlede alder er derfor højst grænsen plus 5 min.

### Browseren

- **Kun når der intet login er gemt.** Er der et login, eller er det uklart (`gemtLogin()` giver andet end `null`), hentes direkte som i dag. Redaktøren ser
  derfor altid sine rettelser.
- **Aldrig to opslag på én gang.** Browseren venter på filen i op til 10 s. Funktionen bruger højst ca. 7 s (4 s ventetid og databasens grænse på 3 s), så dens opslag er slut inden da.
- Ved 503, netfejl, forkert form eller udløbet tid spørges databasen direkte **én gang**. Det giver højst to forsøg som i dag. Derefter vises »Prøv igen«.
- »Prøv igen« spørger direkte og ikke filen.
- 404 fra funktionen giver »Findes ikke«. Et svar, der ikke er JSON (den lokale udviklingsserver), giver direkte hentning.
- Startfilen (`tidligeKald.ts`) sender kaldet til filen i stedet for til databasen på slægtens side og kort. Som i dag bruges svaret højst én gang.
- Login midt i hentningen: svaret kasseres som i dag (`glem()`).

### Hvad det koster

Runtime Cache er gratis op til 1.000.000 læseenheder og 200.000 skriveenheder om måneden. En enhed er 8 kB.

- **Skrivning:** alle syv svar hver time hele måneden er ca. 30.000 enheder, når de er komprimeret. Ukomprimeret ville det være ca. 270.000 og over grænsen.
- **Læsning:** højst ca. 14 enheder pr. svar, altså mindst ca. 70.000 svar om måneden. CDN'et tager en del af dem.
- Overskrides grænsen, sættes lageret på pause. Funktionen skal da svare ved at spørge databasen, ikke fejle.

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
   - Hvordan slettes en kopi med det samme, både i lageret og i CDN'et?
   - **Virker lageret ikke, stoppes her,** og projektejeren får det at vide.
2. **Funktionen med test.**
3. **Browseren med test,** derefter prøveudgave, uafhængigt review og PR.
4. **Måling efter udgivelse.** Derefter stamtræet (del 2), som kan bruge samme fil.

## Det skal prøves

- Hver aldersgruppe, især lige over grænsen: kopien må ikke bruges, heller ikke når databasen fejler.
- Ti samtidige kald uden kopi giver ét opslag i den almindelige situation.
- Lageret er utilgængeligt eller på pause: siden virker stadig.
- Gammel formatversion bruges ikke.
- Med et gemt login, også et udløbet, kaldes filen aldrig.
- Ved 503 og ved udløbet tid sendes højst ét direkte opslag, og aldrig mens funktionens kører.
- Svaret fra filen er lig databasens eget svar for alle seks slægter, og det indeholder ingen skjulte personer fra testdata.
- En person gøres privat i testdata: væk ved næste hentning.

## Færdigt, når

- Gammel og ny udgave er åbnet **skiftevis** mindst 30 gange pr. side, og `public_slaegt_udsnit` bliver ikke afvist i den nye.
- Det samme er målt lige efter en udgivelse og med tre samtidige gæster.
- Slægtens side er ikke langsommere end i dag, når kopien mangler, ud over højst 0,3 s.

## Det løser ikke

- Sidens øvrige ca. 23 kald går stadig direkte til databasen og kan stadig blive afvist, blot sjældnere, hvis slægtens opslag er det, der presser den.
- Første gæst, når kopien mangler eller er for gammel, venter som i dag.
- Læsere med login, mobilappen og stamtræet har ingen gavn af det endnu. Stamtræet henter hele registret, til del 2 er bygget.
- Forsidens egen fil mangler fortsat efter hver udgivelse og tager ca. 11 s at bygge. Virker lageret, kan den senere flyttes dertil.

## Kilder

Vercels dokumentation, læst 2/1-2027: [CDN Cache](https://vercel.com/docs/caching/cdn-cache), [sletning](https://vercel.com/docs/caching/cdn-cache/purge),
[samling af samtidige kald](https://vercel.com/docs/incremental-static-regeneration/request-collapsing), [Runtime Cache](https://vercel.com/docs/runtime-cache),
[Edge](https://vercel.com/docs/functions/runtimes/edge). Målinger: `docs/superpowers/plans/2027-01-01-flere-slaegter-hentning-622-trin2.md`, opgave 1.
