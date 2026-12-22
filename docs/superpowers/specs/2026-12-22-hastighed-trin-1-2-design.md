# Hastighed, trin 1 og 2: måling, hop, tekst før billeder, kort ved behov (#622, review 38)

Dækker R38-21, R38-22 (web), R38-23 og måling af rigtige brugere. Ingen databaseændring, ingen nye rettigheder.
Mobilens del af R38-22 følger i #820.

## Målt grundlag (22/12)
- 192 af 2.025 personer har et billede, og 810 har et stedfaktum. Reviewets forslag (vis altid portrættets ramme, og fjern den, hvis der
  intet er) ville derfor give et nyt hop for ca. 9 ud af 10 personer. Pladsen må kun reserveres, når vi ved, at der kommer noget.
- Livsrejsens punkter kommer kun fra personens egne stedfakta og fra vielser (`buildGeo.byPerson`), aldrig fra godser.

## D1. Tekst før billeder (R38-23)
- `fetchPersonDetail` henter personens billedkoblinger (`relation`, rolle `afbildet`) sammen med teksten. Er der ingen, er `media` straks `[]`.
- Er der koblinger, og billederne ikke er færdige, returneres `media: null` og `mediaSenere` (billeder + `mediaFejl`). Billederne hentes fra
  det øjeblik, koblingerne er kendt, og venter ikke på teksten.
- `media: null` betyder »på vej«, `[]` betyder »ingen«. Siden må aldrig skrive »Intet portræt i Aarbogen«, mens billederne er på vej.
- Cachen sætter billederne ind i den gemte detalje, når de lander, under samme generationsvagt som teksten (glemmes ved log ind/ud).
  Folgesvend skifter den viste detalje ud, hvis det stadig er samme person og hentning. Fejler billederne, siger siden »Billederne kunne ikke hentes.«, og detaljen gemmes ikke.
- En fornyelse for redaktøren beholder de viste billeder, til de nye er der.
- Signeringen starter, når stierne er kendt, og venter ikke på billedernes metadata.
- Telefonens miniature (92 px) bruger den lille udgave (500 px bred); computeren uændret.

## D2. Ingen hop på telefonen (R38-21)
Personsiden (kun smal skærm, hvor intet andet er nævnt):
- Navneblokken har intet mindstemål (det ville give luft hos de 9 ud af 10 uden billede). Rammen vises, når koblingerne siger, at der er et billede.
- Så længe detaljen mangler, vises kun hoved, knapper og pladsholdere for fakta og biografi. Familie og resten tegnes sammen med teksten,
  så de ikke skubbes ud af skærmen. Fejler detaljen, vises de som i dag, og de vises
  altid senest efter 3 sekunder, så et kald, der hænger, ikke skjuler familien.
- Miniaturens billedtekst er højst to linjer. Hele krediteringen (krav ved CC-licenser) står altid synligt nederst ved kilderne.
- Udgavevælgerens række reserveres, når modellen kender personen fra mindst to udgaver.

Slægtssiden (alle bredder):
- Våbnet får en fast ramme i forholdet 3:4 (de tre våben er 0,71-0,75) med hele billedet inden i. Rammen fjernes kun, hvis slægten intet våben har.
- Tallinjen har plads fra start. »Linjerne«, »Redaktionen foreslår« og »Fra Aarbogen« tegnes først, når modellen, indledningen og de
  fastgjorte kort er hentet; dog senest 3 sekunder efter modellen.

## D3. Kort og steder ved behov (R38-22, web)
- Personsiden viser »Livsrejse« med kortets højde reserveret, når personen har et sted: `faktaInput.stedForFakta` eller de vielsessteder, siden
  allerede henter. Kunne et af de to opslag ikke gennemføres, er svaret »måske«, og stederne hentes. Uden steder hentes intet.
  Afsnittet vises først sammen med teksten; før den er siden så kort, at kortet altid ville være tæt på skærmen.
- Afsnittet beder om stederne og kortprogrammet, når det er 400 px fra skærmen (`IntersectionObserver`; findes den ikke, straks).
- Har stederne ingen brugbar koordinat, står der »Stederne kan ikke vises på et kort.« Boksen forsvinder ikke.
- Kunne stederne ikke hentes, står der »Kortet kunne ikke hentes.« med »Prøv igen«. `loadGeo` melder derfor `fejl`.
- Besiddelseslisten henter først steder, når »Kort« vælges. En enkelt besiddelse og slægtens kort henter som i dag.
- Folgesvends vagter (#444) er uændrede; kun betingelsen for at begynde og fejltilstanden er nye.

## D4. Måling af rigtige brugere
- `@vercel/speed-insights` 2.x, kun i produktionsbygget. Scriptet og svarene går gennem sidens egen adresse, så CSP'en er uændret.
- **Ingen navne eller id'er forlader siden:** adressen skrives om til sidetypen (`/person/[id]`, `/slaegtskab`, `/soeg`) uden query, og redaktionen
  måles ikke. Kan sidetypen ikke afgøres, sendes intet. `Referrer-Policy` er `strict-origin`, så browseren heller ikke sender adressen med.
- **Begrænsning:** den gratis udgave viser kun en samlet score pr. sidetype for 7 dage, højst 10.000 målinger på 30 dage. LCP og CLS hver for
  sig kræver Vercel Pro og Speed Insights Plus. Projektejeren slår målingen til i Vercel; indtil da sker der intet.
- Fejlmeldinger fra læserne (R38-34) er ikke med. De kræver et sted at gemme dem, og det er ikke valgt.

## Færdigbevis
- Samme side, samme telefonopsætning og samme rigtige gæstedata før og efter: CLS under 0,1 på person (med og uden portræt) og slægt; antal kald og
  kB på en person uden steder; tid til biografi. Vitest, e2e og typetjek grønne.
- Målescriptets faktiske indhold er set i en browser: ingen id'er, intet søgeord.
