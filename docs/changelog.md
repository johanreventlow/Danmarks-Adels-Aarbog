# Changelog

## 2027-01-02 — Aarbogens kolonner stopper ved indgiftede (#792)

I en slægts eget stamtræ viser kolonnerne (»Aarbogen«) den, der er gift ind i slægten, men ikke forældrene. På kortet står »Hendes slægt: …«, som åbner den
slægts stamtræ med samme person i midten. Ens på web og i appen; reglen er fælles (`erIndgiftet` i `@daa/core`). En datters børn og en stamfaders forældre
kan stadig følges. Familie, Slægt og menuens stamtræ går fortsat på tværs af slægter. Ingen databaseændring.

## 2027-01-02 — »Det er min forfar« på web

Den, der ikke selv står i Aarbogen, kan nu vælge sin nærmeste forfar på Min side, som i appen. Stamtræet, kortet, »Er vi i familie?« og personsiderne tager udgangspunkt i forfaren og siger »din forfar«,
aldrig »dig«. Personsiden siger også slægtskabet, fx »Din forfars onkel«; det gør appen ikke endnu. Valget gemmes kun i browseren, og forfarens aner kommer ikke i kortets adresse. Ingen databaseændring.

## 2027-01-02 — Redaktionen spørger, før umulige årstal gemmes (#552, R40-02)

Er en person født efter sin død, eller passer et barns fødselsår ikke med en forælders år, spørger siden før »Gem«. Redaktøren kan altid svare »Gem alligevel«, for kilden kan skrive det sådan.
Der spørges, når man skriver eller retter en fødsel eller død på personens side, opretter en person, og når man tilføjer eller flytter et barn eller tilføjer den anden part. Usikre datoer giver ikke et spørgsmål.
Appens regel er flyttet til `@daa/core` og advarer nu også, når en forælder var over 80 år ved fødslen. En dato, der ikke findes (»31. februar 1690«), vises nu som ikke forstået og gemmes
som tekst uden datogrænser på web og i appen. Ingen databaseændring.

## 2027-01-02 — Kortets valg står i adressen, og Tilbage husker kortet

Kortet på web skriver valgte slægter, en persons steder eller aner og perioden i adressen, så et kort kan deles med et link. »Dine aner« kommer aldrig med; de huskes kun i browserens egen
historik. Browserens Tilbage går ét valg tilbage, og kommer man tilbage fra en personside, står kortet, som man forlod det. Ligger to mødesteder oven i hinanden, bliver det ene en prik, til
man zoomer ind. Ingen databaseændring.

## 2027-01-02 — Stamtræet vises, før alle slægter er hentet

En slægts stamtræ ventede før på hele registret. Nu tegnes det af slægten alene, og resten hentes i baggrunden, også for redaktøren. Når resten kommer, flytter intet sig; højst kommer et antal søskende eller
børn til. Aarbogens kolonner, »I familie?« og personer uden for slægten skal bruge resten. Trykker man på dem før, står der »Henter resten af stamtræet …« over træet, og det sker, når resten er der.
Databasen får ikke mindre at lave, det er ventetiden, der bliver kortere. På en lokal kopi er 111.962 kort i træerne om 3.236 personer de samme som før. Målt i prod som gæst, gammel og ny skiftevis, 12 åbninger af hver: Ahlefeldts træ vises typisk efter 1,8 s mod 2,9 før, Reventlows efter 1,8 s mod 2,9. Det gamle træ kom slet ikke frem i 4 af 24 åbninger, det nye i alle 24. Hele registret er hentet 1,2-1,4 s senere end før (#622). Ingen databaseændring.

## 2027-01-02 — »Forældre ukendt« står under »Familie« i Redaktionen (#552, R40-03)

Feltet stod øverst på alle personer og kunne gemmes uden et spørgsmål, også når forældrene var registreret. Nu står det under »Familie«, og har personen forældre, spørger siden først og nævner dem.
Kun web, ingen databaseændring.

## 2027-01-02 — Kort og stamtræ rettet efter prøverne

På kortet over alle slægter vokser landsdelenes cirkler med antallet. Vælger man en landsdel, bliver naboerne stående som ét tal, og de bedst belyste godser får navn. Vælger man to eller flere
slægter, står våben og antal samlet i klyngerne, mødestederne har navn, og panelet har »Her mødes de«. Nyt i panelet er også »Steder med flest oplysninger«, og et steds panel har stedet som titel,
slægterne knyttet til det og »I nærheden«. Den røde plet, som skyggerne for omtrentlige placeringer samlede sig til langt ude, er væk på web og i appen. I stamtræet får træet på telefon pladsen,
indtil man trykker på et kort, og personer uden våben har en lille grå figur. Spec: `docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`. Ingen databaseændring.

## 2027-01-02 — Ny menu og forside, og kort og stamtræ som i de godkendte prøver

Menuen er nu **Slægter · Stamtræ · Kort · Søg** i samme rækkefølge på web og i appen. `/slaegter` viser alle slægter, og forsiden viser højst seks: dem, man følger, derefter dem, man senest har
besøgt. Kortet på web fylder nu hele fladen: valgene er piller øverst, tidslinjen ligger fast nederst, og panelet til højre fortæller, hvad kortet viser; på telefon er det et ark i bunden.
Stamtræet fylder også hele fladen med valgene i hjørnerne, og personpanelet viser forældre, ægteskaber og børn. »Gennemse hele slægten« er flyttet ind i »Viser«. Appens kort har de samme
piller med de samme ord. Kartouche, kompas og målestok er væk fra de store webkort. Spec: `docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`. Ingen databaseændring.

## 2027-01-02 — Personens side i Redaktionen siger, hvilken årbog den er fra (#552)

Øverst står, hvilken årbog posten er fra. Har personen poster i andre årbøger, er der link til dem, og under »Familie« vises de forhold og børn, der kun står dér. Ægtefæller og børn, der er
koblet som samme person, vises ikke to gange. Gælder kun poster, der er koblet som samme person. Kun web, ingen databaseændring.

## 2027-01-02 — Slægtens side og kort henter kun slægten, også for redaktøren

Før fik kun gæster og medlemmer det lille udsnit; en redaktør hentede alle slægter, hver gang hun åbnede en slægts side eller kort. Nu får hun også kun den slægt, hun ser på, med de skjulte
personer og de slægter, der ikke er udgivet. Databasens egne svar til en redaktør er lagt i `tests/fixtures/udsnit-622-redaktoer.json`, og testen kræver, at siderne bliver de samme som af hele
registret. Hendes personsider bruger stadig hele registret, så det hentes i baggrunden, når slægtens side er vist. De øvrige sider henter stadig alt (#622). Ingen databaseændring.

## 2027-01-02 — Portrætter til Ahlefeldt og Bardenfleth

31 portrætter fra årbøgerne er lagt ind og koblet til personerne: 25 fra DAA 1929 og 6 fra DAA 1948. 13 af dem viser indgiftede hustruer. Billedteksten er skåret fra og bruges som titel.
Billeder kan nu indlæses fra andre udgaver end 2018-20 (#1041). Tal og fremgangsmåde: `docs/database-historik.md` §144.

## 2027-01-02 — Det fælles kort på web

`/kort` viser nu alle slægter på ét kort; før førte adressen til Reventlows eget kort. Det begynder som i appen med ét tal pr. landsdel, så godserne og tættest på alle steder. Under »Alle slægter«
søger man efter et sted, en slægt eller en person og vælger op til fire slægter, en persons egne steder, anerne eller anerne med familier. Våben ved stederne, tidslinjen (også på slægtens eget kort),
»Din forbindelse til …«, mødesteder og godsets ejere gennem tiden er de samme som på mobilen, og »‹ Tilbage« genskaber valg og udsnit. Kortet åbnes fra slægtens kort med »Se alle slægter på kortet«;
menupunktet følger med den nye menu (A2). Appens gamle `/kort` åbner også det fælles kort. Valgene står endnu ikke i adressen. Trin B2 i
`docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`. Ingen databaseændring.

## 2027-01-02 — Mobilens kort: våben, dine aner og stedernes historie

Kortet kan vise en persons egne steder, anernes eller anernes med familier, og »Dine aner« er en genvej. Har man valgt slægter eller aner, står våbnene (op til fire) ved stederne; en slægt uden billede
får sit begyndelsesbogstav. Et steds panel begynder med »Din forbindelse til …« led for led, hvor formodede led siges med ord, og fortæller, hvad det vil sige, at slægterne mødes der. Et gods viser
ejerslægterne gennem tiden på en bjælke; huller står som »Ingen ejer oplyst«. Perioden vælges på en tidslinje, og knapperne til århundrede og årstal er der stadig. »Tilbage til det forrige på kortet«
genskaber valg og udsnit. Reglerne bor i `@daa/core` (`kortHistorie.ts`), så webkortet kan bruge de samme. Trin B1 i `docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`.
Ingen databaseændring.

## 2027-01-02 — Stamtræet på web er ét stort træ

Fokus-visningen på web er afløst af ét stort træ, man flytter, zoomer og folder ud. **Familie** viser de nærmeste, **Slægt** to til seks led op, og de tidligere kolonner hedder nu **Aarbogen**.
Ægtefæller har egne kort, og hvert barn hænger ved sine egne forældre, uanset hvem der står i midten. Når træet bliver for bredt til at læse, samles de ældste led i grene, der åbnes én ad gangen.
»I familie?« tegner vejen i træet og siger slægtskabet på almindeligt dansk. Man kan følge fædrene eller mødrene linje og se alle veje til en ane, der står flere steder; formodede led siges med
ord. Et tryk på et kort vælger personen, »Sæt i midten« bygger træet om, og »‹ Tilbage« genskaber det forrige udsnit. Våbnene står i farve. Trin A3 i
`docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`; startsiden uden valgt person og stop ved indgiftede (#792) følger. Kun web, ingen databaseændring.

## 2027-01-02 — Mobilens fælles kort: vælg slægter, og begynd roligt

Kortet over alle slægter begynder nu med ét tal pr. landsdel. Tættere på kommer godserne i få store klynger, og helt tæt på alle steder. Kortet skriver, når det kun viser godser, og med ét tryk kommer
resten frem. En valgt landsdel bliver stående i panelet, til man vælger hele Danmark. Man kan vælge op til fire slægter, også fra kortets søgefelt. Linjer vælges først, når netop én slægt er valgt.
Et tal på kortet er nu altid antal steder, på web og mobil. En besiddelse uden ejer med slægt står ikke længere hos Reventlow, men kun under alle slægter og i søgningen; det gælder også
web. Trin B1 i `docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`; våben, mødesteder, godsets historie, tidslinje og »Din forbindelse til stedet« følger. Ingen databaseændring.

## 2027-01-02 — Tydeligere forskel på et nyt forhold og den anden part i Redaktionen (#552)

På personens side hedder »+ Nyt partnerskab« nu »+ Opret et nyt forhold«, og »+ Tilføj part« hedder »+ Tilføj den anden part«. Vinduet, der åbner, siger, hvad valget gør, og hvilke børn den
anden part også bliver forælder til. »+ Tilføj den anden part« vises nu kun, når der mangler en part; før stod den også ved fulde forhold, hvor databasen altid afviste den. Ingen databaseændring.

## 2027-01-02 — Slægtens side og kortet henter kun deres egen slægt (#622, web)

Gæster og medlemmer henter ikke længere hele registret for at se én slægts side eller kort. Siden er typisk klar ca. 1 sekund hurtigere og henter godt 40 % mindre. Databasen afviser stadig kald lige så tit som før,
når den er travl. Skiftet fra slægtens side til stamtræet er langsommere første gang, indtil stamtræet også er lavet om. Måletal i `docs/superpowers/plans/2027-01-01-flere-slaegter-hentning-622-trin2.md`. Ingen databaseændring.

## 2027-01-02 — Søgningen kan afgrænses til en eller flere slægter (web og mobil)

Søgningen har nu et valg af slægt. Linjerne vises først, når netop én slægt er valgt. Slægterne er selv med øverst i resultatet med våben og link. »Søg i [slægt]« på slægtens
side åbner søgningen med slægten valgt, og de samme personer tæller med som på slægtens forside. Besiddelserne følger slægten. En person med et kort navn (»NN«) får en linje, der siger, hvem
personen er gift med eller barn af. På web står valget i adressen (`/soeg?slaegt=ask,birk`). Trin A1 i `docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md`. Ingen databaseændring.

## 2027-01-02 — Godser og embeder fra årbogen kan føres ind og tages tilbage igen (#883)

Databasen kan nu tage imod de 105 godkendte oplysninger om godser, embeder, hofembeder, rang og militær tjeneste for Walstorp, Muggele og Revenfeld. De bliver til rigtige forhold mellem personen og godset
eller organisationen med bogens egne ord som kilde. Importen kan fortrydes i 14 dage, og imens kan de nye godser ikke omdøbes eller flyttes. Kræver blokken `tillaeg-l3` i
databasen (`docs/runbooks/2027-01-02-tillaeg-l3-ddl.md`).

De 105 oplysninger er i prod samme dag: 109 forhold på 29 personer, 19 nye godser og 34 nye organisationer (`docs/database-historik.md` §145 og §146).

## 2027-01-01 — Våbnene på forsidens personkort står i blæk

De små våben ved navnene på forsidens personkort vises nu i samme sort-brune tone som portrætterne. Sort er mørkest, derefter rød, blå, guld og hvid, så figurerne kan skelnes. Det lille
våben i bjælken på slægtens sider får samme rettelse. Slægtsregistret, personsiden og våbensiden viser stadig fuld farve. Kun web, ingen databaseændring.

## 2027-01-01 — Et forhold kan fjernes, og et våben kan oprettes i Redaktionen (#552, #555)

Ved et forhold uden børn står nu »Fjern forholdet«. Det virker kun på forhold, der er oprettet i Redaktionen, og som intet andet bruger; bogens forhold bliver
stående. Under »Våben« kan en redaktør skrive en beskrivelse i søgefeltet og trykke »+ Opret våben«. Billede og ejere tilføjes på våbnets side. Begge dele kan
fortrydes. Kræver blokken `redaktion-knapper` i databasen (`docs/runbooks/2027-01-01-redaktion-knapper-ddl.md`).

## 2027-01-01 — Flere oplysninger om Walstorp, Muggele og Revenfeld (#883)

Personsiderne for de tre slægter viser nu 87 oplysninger mere fra årbogen 2018-20: titler, tilnavne, hvornår personen er nævnt, dåb, begravelser, en orden og vielser. De stod før kun i
biografierne. Ingen er blevet mere eller mindre synlig. Godser og embeder følger senere (`docs/database-historik.md` §141 og §142).

## 2027-01-01 — Personens egen post står forrest, når to bøger kobles (#860 R39-20)

Kobles en person med egen post i en ældre bog til en kort omtale i en nyere, står den egne post nu forrest på web og mobil. Leveårene ved navnet tages fra den nyeste bog, der har en fødsel
eller død. Gælder nye koblinger; leveårene gælder alle. Ingen databaseændring.

## 2027-01-01 — Billeder kan lægges op direkte under »Billeder« i Redaktionen (#552)

En redaktør kan trykke »+ Upload billede« på siden Billeder uden først at åbne en person, et gods eller et våben. Billedet gemmes uden tilknytning, ligger i køen »Løse«, og dets filside
åbnes bagefter. Findes billedet allerede, oprettes det ikke igen; i stedet kan dets filside åbnes. Kun web, ingen databaseændring.

## 2027-01-01 — Advarslen øverst bliver ikke stående, når koblingerne er hentet igen (rest af #860 R39-12)

Kan koblingerne til samme person ikke hentes efter et gem i webredaktionen, står fejlen nu kun i de to felter, der bruger dem, med »Prøv igen«. Ingen databaseændring.

## 2027-01-01 — Redaktionen åbner den samlede personside på telefon (#552)

Trykker en redaktør på telefon på en person i personlisten, i søgningen eller under »Seneste ændringer«, åbnes den samlede side med det samme (review 40, R40-11).
Den gamle visning kan stadig vælges derfra, og på computer er intet ændret. Kun web, ingen databaseændring.

## 2027-01-01 — Ti læseregler i Redaktionen deles af web og mobil (#860 R39-21)

Ti regler for, hvordan tidslinje, familie, minihistorier, tekster og billedkøer læses, stod ens på web og mobil og bor nu ét sted: `packages/core/src/redaktionLaes.ts`. Intet ser anderledes
ud. Fejler »Hent linjen igen« endnu en gang, siger webredaktionen det nu (rest af R39-10). Ingen databaseændring.

## 2027-01-01 — Testene fanger et omdøbt felt i databasen (#860 R39-22, #820 R38-38)

Databasens tabeller, felter og funktioner findes nu som typer i `packages/core/src/databaseTyper.ts`, lavet af `schema.sql`, og begge apps bruger dem. Omdøbes et felt, appene bruger, bliver
typetjekket rødt, før en læser ser fejlen. GitHub kontrollerer, at filen passer til skemaet. Undervejs blev ét forkert felt rettet: `source.ekstern` er ja/nej, ikke tekst; ingen skærm brugte
det. Siden og appen virker som før, og databasen er ikke ændret.

## 2027-01-01 — Databasen kan sende én slægt ad gangen (#622)

Databasen har fået fem opslag, der kun henter det, en side skal bruge, i stedet for alle slægter. Læserne mærker ingen forskel endnu; hjemmesiden og appen begynder at bruge dem i
næste trin. Ændringen er i prod (`docs/database-historik.md` §140).

## 2027-01-01 — Siden kan give besked, når den fejler hos en læser, men det er slået fra (#820 R38-34)

Fejler siden eller appen hos en læser, kan den sende en kort melding, som bliver til en mail. Den rummer kun fejlens art, sidetypen og steder i koden, aldrig navne, id'er eller
fejlens tekst. Intet sendes, før projektejeren slår det til efter POC'en. Ingen databaseændring.

## 2027-01-01 — Leveår i »Seneste ændringer« og lister i fuld bredde på telefon (#552)

På Redaktionens overblik står en persons leveår nu efter navnet under »Seneste ændringer«, så navnebrødre kan kendes fra hinanden. På en telefon bruger listerne
hele skærmens bredde (review 40, R40-12 og R40-13). Kun web, ingen databaseændring.

## 2027-01-01 — En præsensliste kan oprette nye børn og ægtefæller (#883)

Mangler databasen et barn eller en ægtefælle, som står i en præsensliste, kan de nu oprettes, når listen føres ind. De er skjult for gæster og medlemmer, til redaktionen gør noget
andet, og ingen er oprettet endnu. Slettes et barn med »Slet helt«, bliver forældrenes vielse stående; før forsvandt den med barnet. Dialogen siger også på forhånd, hvor mange importer
der ikke længere kan fortrydes. I prod 1/1 ([§139](database-historik.md)).

## 2027-01-01 — Seks præsenslister er ført ind for Reventlow (#883)

Oplysningerne fra Reventlows præsenslister i årbøgerne fra 1997-99 til 2012-14 ligger nu i databasen med bogen som kilde: 1.508 oplysninger, heraf 86, vi ikke havde. Resten bekræfter
eller står ved siden af det, vi vidste. Gæster og medlemmer ser de samme personer som før; nulevende ses stadig kun af redaktionen, og bopæl er ikke med. Nye børn og ægtefæller kunne
ikke oprettes endnu. Se [§138](database-historik.md).

## 2026-12-31 — Redaktøren kan finde den rette person, når to skal kobles (#552, review 40)

Vinduet, hvor redaktøren vælger et barn, en partner eller »samme person«, søger nu som personlisten, så »bent 1701« og »Reventlov« også giver træffere. Hver træffer viser årbogens
udgave og nummer, og det gør den smalle personliste ved siden af en post også, så samme person i to udgaver kan kendes fra hinanden. Er der flere end 40 træffere, står det
der. Kun web, ingen databaseændring.

## 2026-12-31 — Redaktionen åbner på et overblik, med fælles søgning og ny menu (#552, etape 3c)

Redaktørens forside viser, hvad der kræver stillingtagen, med antal og link til listen, og de seneste ændringer på tværs af alle poster, som kan fortrydes derfra. Ét søgefelt finder
personer, familier, godser, steder (også på deres andre navne), organisationer og kilder. De 15 menupunkter er samlet i Overblik, Personer, Godser, Steder, Billeder og Mere, og på en
telefon ligger menuen i bunden. Alle gamle adresser virker. Færdiggør man et afbrudt billede i appen, tæller det nu som én handling; det kommer med næste telefonbyg. Ingen databaseændring.

## 2026-12-31 — »2. juledag 1712« læses ikke længere som 2. juli (#1014)

Et ord, der blot begynder som en måned, fx »juledag«, »marskal« eller »Mariager«, blev læst som måneden, når en dato blev skrevet i Redaktionen eller læst af importen. Nu skal
hele ordet være et kendt månedsnavn eller en kendt forkortelse; ellers bruges kun året. Datoer, der allerede er gemt, er ikke ændret. Appen får det ved næste telefonbyg. Ingen
databaseændring.

## 2026-12-31 — Leveår, dåb og begravelser fra en præsensliste kan slettes og fortrydes som resten (#883)

Slettes en person helt, forsvinder også bogens ord og de læste datoer fra de nye slags oplysninger, overalt i databasen; ægtefællen og stederne bliver. Et tillæg med dem kan fortrydes og udgives igen.
Har redaktøren skrevet sin egen oplysning oven på en af dem, skal den slettes først. Bogens ord med en læst dato kan ikke rettes som en læsefejl, for så ville datoen stå forkert; redaktøren skriver en
ny oplysning i stedet. Personsiden henter oplysninger lige så hurtigt som før. Ingen ændring i prod endnu.

## 2026-12-31 — Den godkendte liste over titler, dåb, begravelser og vielser kan pakkes til import (#883)

Et nyt lokalt værktøj laver den godkendte liste om til det, importen læser. Det stopper og spørger, før en titel skifter det, siden viser, før en person får samme ord to gange, og når en dato
ikke dækker bogens ord. Spørgsmålene om titler og datoer besvares i en særskilt fil, hvor hvert svar gentager sit spørgsmål og siger, hvem der har
besluttet. Intet er skrevet i databasen.

## 2026-12-31 — Databasen forberedes til flere slags oplysninger fra en præsensliste (#883)

Et tillæg skal kunne føre leveår, dåb, begravelse og dekorationer ind. Databasen har fået reglerne for de fire. For de tre første gemmes bogens ord og de læste år hver for sig,
så teksten aldrig havner i datofeltet. Intet ser anderledes ud, der er ingen ændring i prod endnu, og selve indførslen kommer i de næste opgaver.

## 2026-12-31 — Fejlbeskeder i Redaktionen er ens på web og telefon (#860)

Databasens afvisninger oversættes nu ét sted. Telefonen viser dansk tekst ved 23 beskeder, der før stod som rå koder, og hjemmesiden gør det, når to ændringer rammer
hinanden, eller databasen er for længe om at svare. Appen får det ved næste telefonbyg. Ingen databaseændring.

## 2026-12-31 — Kort og billeder siger til, når de ikke kan hentes (#860)

Kan et kort på en person- eller godsside i appen ikke hentes, står det der nu, med »Prøv igen«. På hjemmesiden siger teksten til, når dens billeder mangler. I Redaktionen
på telefonen følger listen med forslag til samme person nu samme regler som på hjemmesiden, og en afvist kobling forklares med ord. Appen får det ved næste
telefonbyg. Tekst, der skrives i Redaktionens søgefelt, lige når siden åbnes, forsvinder ikke længere. Ingen databaseændring.

## 2026-12-31 — Redaktionens lister kan søges, filtreres og bladres (#552, etape 3a)

Personer, familier, godser, majorater, organisationer, våben, kilder og slægten har nu samme slags liste i fuld bredde, med antal, søgning og mærker som »Privat« og
»Uden sted«. Søgning og filter står i adressen, så en liste kan gemmes som et link. Fra en post kan redaktøren gå til den forrige eller næste i listen og tilbage til samme sted.
Ingen person åbnes længere af sig selv. Tallet ved »Forældre-konflikter« er nu kun dem, der mangler en afgørelse. Personlisten viser også slægtsnavn og fødenavn, så personer
med samme fornavn kan kendes fra hinanden. Kun web, ingen databaseændring.

## 2026-12-31 — Et slægtsnavn kan følge en person og mandslinjen

Fører en gren af en slægt sit eget navn, fx »Prøvefleth-Holm«, kan redaktøren skrive det på den person, det begynder ved, så får efterkommerne i mandslinjen det også. Et navn
kan også gælde kun personen selv. Findes under »Tilføj en oplysning« i Redaktionen (kun web). Intet vist navn ændres,
før der er oprettet et. I prod 31/12 ([§137](database-historik.md)).

## 2026-12-31 — En præsensliste kan føje oplysninger til personer, vi har (#883)

Databasen kan nu tage imod et »tillæg«: en trykt liste, der lægger nye oplysninger ved siden af dem, en person har i forvejen. Bogens og redaktørens oplysninger overskrives ikke, og et
tillæg kan fortrydes helt. »Slet helt« i Redaktionen finder nu al bogens tekst om personen og viser hvert sted på en liste. Læserne mærker intet, før den første liste er ført ind.
I prod 31/12 ([§136](database-historik.md)).

## 2026-12-31 — Nyligt døde er skjult for gæster i ti år (#909)

En person vises først for gæster og medlemmer, når der er gået ti år efter dødsfaldet. Fem personer og to vielser er skjult nu. Redaktøren ser dem stadig, og
Redaktionen siger, at læserne ikke gør. Gælder straks på siden og i appen, men appens gemte kopi kan vise dem i op til 30 dage. Se [§135](database-historik.md).

## 2026-12-31 — Søgningen finder et slægtsnavn på alle dets skrivemåder

Har en slægt flere skrivemåder, finder en søgning på den ene også dem, der er skrevet med den anden. Slægtens side viser »Skrives også …«. Redaktøren opretter og
fjerner skrivemåderne under »Slægten« i Redaktionen (kun web), med bog og side. Gælder web og app; appen får det ved næste telefonbyg. Ingen databaseændring, og
intet ser anderledes ud, før der er oprettet skrivemåder.

## 2026-12-30 — 1939-importens engangsprogrammer er arkiveret

62 programmer, som kun kunne bruges til Reventlows 1939-data, og deres tests er taget ud. De ligger stadig i historikken; oversigten og kommandoerne til at hente
dem frem står i [arkivets README](../.claude/skills/daa-extract/scripts/arkiv/README.md). Ingen ændring på siden, i appen eller i databasen.

## 2026-12-30 — Slægten Ahlefeldt er på siden (DAA 1929)

Ahlefeldt er den sjette slægt på siden og den største hidtil: 2.132 personer, 796 familier, 15 linjer og 1.321 biografier. Personer, der kan leve i dag, er skjult.
En del dødsdatoer, og alle embeder, ordener og godser, kan foreløbig kun læses i biografierne. Se [§133](database-historik.md).

## 2026-12-28 — Slægtsnavnet står ikke længere dobbelt (#990)

Et slægtsnavn, der står i klammer, før en parentes eller før »til (gods)« i bogens navn, bliver ikke sat på en gang til. Databasen kan også gemme en slægts andre skrivemåder
med bog og side, så de bliver genkendt. Søgning på skrivemåderne og et felt til dem i Redaktionen følger i næste PR. I prod 31/12 ([§134](database-historik.md)).

## 2026-12-28 — Familien siger, når den valgte udgave ikke har en post om et barn

Vælger man en udgave på en persons side, står der nu »Ingen post i DAA 1939« ved de børn, udgaven ikke har en post om. Familien vises stadig samlet fra alle
udgaver. Gælder web og app; appen får det ved næste telefonbyg. Ingen databaseændring.

## 2026-12-28 — Slægten Bardenfleth er på siden (DAA 1948)

Bardenfleth er den femte slægt på siden og den første fra en ældre, klassisk opstillet årbog. Den har 150 personer i 60 familier, tre linjer og 89 biografier.
Personer, der kan leve i dag, er skjult. Embeder, ordener og godser kan foreløbig kun læses i biografierne. Se [§130](database-historik.md).

## 2026-12-27 — Erhverv, vielser og skilsmisser kan bindes til bogens ord (#883, opgave 2 og 3)

Anden del af kernen til »tillæg«. En oplysning kan nu knyttes til bogens egne ord, også når den er et erhverv eller en vielse på en familie. Rettes ordene,
datoen, familien eller personen bagefter, holder forbindelsen op med at gælde. Redaktionens almindelige vej afviser vielser; de skrives kun af kernen, når
den er færdig. Datoen klippes ordret ud af bogens tekst. Ingen synlig ændring, og kontrolarkene får ikke nye kort. Blok `tillaeg-binding`, i prod
27/12 ([§129](database-historik.md)).

## 2026-12-27 — Databasen kan tage imod de ældre årbøger (#965)

Databaseændring, i prod 27/12 ([§128](database-historik.md)). Reglerne for import af en ældre, klassisk opstillet stamtavle (fx Bardenfleth i DAA 1948) er flyttet fra et udkast til
`schema.sql` og lagt i prod som én blok. De gælder kun, når en bogs profil vælger dem; andre importer og alt, læserne ser, er uændret.

- Blok `klassisk-import`; [runbook](runbooks/2026-12-26-klassisk-import-ddl.md). Blokken ændrer ingen data og kan rulles tilbage, til en import har brugt den.

## 2026-12-27 — Et godkendt ark bindes til databasens tilstand (7b, L2 og L3)

- Nyt lokalt værktøj, `faktatillaeg_binding.py`: det prøver på en frisk kopi, om noget er ændret, siden projektejeren godkendte arket med godser, embeder og øvrige
  oplysninger, og henter den kontrolsum, som udgivelsen skal holdes op mod (`red_tillaeg_status`, #883).
- Er noget ændret, stopper det og skriver, hvilke linjer det gælder, så kun de skal ses igen.
- Læserne mærker intet. Oplysningerne skrives først, når skriverne er bygget.

## 2026-12-26 — Kontrolsum over det, et tillæg bygger på (#883, opgave 5a)

Første del af kernen til »tillæg«, hvor en ny liste skal kunne føje oplysninger til personer, siden allerede kender. Databasen kan nu regne en kontrolsum
over netop de personer, familier, godser og oplysninger, et godkendt ark rører. Har nogen rettet noget imellem godkendelse og udgivelse, er summen en anden.
To funktioner, der kun læser, og kun for redaktionen. Ingen synlig ændring. Blok `tillaeg-status`; i prod 2026-12-27 ([§127](database-historik.md),
[runbook](runbooks/2026-12-26-tillaegskerne-ddl.md)).

## 2026-12-26 — Fri tekst på en vielse følger hele familien (#883)

Er et barn skjult, ser gæster og medlemmer forældrenes vielse og skilsmisse med dato og sted. Al anden tekst på vielsen, fx en bemærkning ved datoen eller en gade
ved stedet, ses, når hele familien må ses, ligesom kilden og noterne. Redaktøren ser det hele. Blok `vielse-tekst`, i prod 2026-12-27
([§126](database-historik.md)).

## 2026-12-26 — Forprøver til tillægskernen gav en ny låseform (#883)

To nye prøver undersøger, om et tillæg kan udgives og fortrydes, mens en redaktør arbejder. De ændrer intet i databasen:

- »Flyt barn« og »vælg forældre« tager låsene i en rækkefølge, der kunne støde sammen med udgivelsen, så den ene stoppede med en fejl. Planen er rettet:
  udgivelsen venter kun på sin allerførste lås. Er noget andet optaget, stopper den straks og prøver igen. Prøven bliver rød, hvis en funktion bryder den
  regel, det hviler på.
- Tolv redaktørhandlinger, heraf syv på biografier, låser en række, før de åbner ændringsloggen. Planen nævnte fem. Også de står nu ved navn.
- Den forventning, en fortrydelse bindes til, er den samme to gange for en import uden publicerede biografier, men ikke med. Et tillæg må derfor ikke
  udgive biografier. Prøven kræver begge svar.
- »Slet helt« kunne støde sammen med et tillæg, der begyndte i samme øjeblik, og en import, »flyt barn« og et tillæg kunne vente på hinanden i ring. Den nye
  regel dækker begge, og sletningen af bogens tekst (#943) er regnet med. Dagens importer har stadig risikoen: den ene får en fejl, og intet skrives halvt.

Listerne over, hvem der låser hvad, står i `tests/sql/tillaeg-laase-inventar.tsv` og bliver kontrolleret mod `schema.sql`. Valget står i
[beslutningerne](decisions.md).

## 2026-12-26 — Slægtens medlemmer uden nummer i bogen står nu på slægtens sider

Bogen regner enkelte personer til en slægt uden at give dem et nummer eller en linje. De stod ikke på slægtens sider, og deres egen side sagde ikke,
hvilken slægt de hørte til. Det samme gjaldt deres ægtefæller. Nu står de på slægtens sider, og personens egen side har slægtens navn og våben. Det gælder ti personer i von
Walstorp og Revenfeld og kommer til at gælde de næste slægter. Linjerne og deres tal er uændrede.

- Databaseændringen (blokken `slaegtsmedlem-uden-linje`) er i prod siden 2026-12-26 ([§125](database-historik.md)). Uden den viser hjemmesiden og appen personerne som før.
- Appen på telefonen får det med næste byg.

## 2026-12-26 — Bogens tekst om en slettet nulevende kan også slettes (#883)

Databaseændring, i prod siden 2026-12-26 ([§124](database-historik.md)). Slettes en person helt, dækkes bogens ord om personen med `█` i de kilder, der er mærket til det.
Andre i samme post beholder deres egne oplysninger og henvisninger. Ingen kilde er mærket, så læserne og redaktionen mærker intet nu.

- Før sletningen vises en liste over steder, hvor navnet også kan stå. Redaktøren vælger selv for hvert sted.
- En dækning kan ikke fortrydes, og teksten kan ikke komme ind igen med samme import.
- Stamtavlernes tekst bliver stående, til projektejeren har taget stilling til dem.
- Blok `bogtekst-sletning`; [runbook](runbooks/bogtekst-sletning-prod.md).

## 2026-12-26 — Børnenes pile er væk, og lange lister mangler ikke rækker (#860 R39-08, R39-09, R39-15, R39-17, R39-22)

- Pilene, der flyttede et barn op eller ned, er fjernet i redaktionen. De kunne flytte barnet forkert, og læserne ser børnene i bogens rækkefølge.
  Tillid, »flyt til et andet forhold« og fjernelse er uændret, og gamle flytninger kan stadig ses og fortrydes i historikken.
- Præsenslisten bliver ikke længere langsom, når der kommer flere personer: opslaget af skilte par tog 6,5 sekunder ved 8.000 opdigtede personer og
  tager nu under 0,01 sekund.
- Familiearkets kilder, listerne over konflikter og de udgivne minihistorier kunne tavst mangle rækker over 1.000. Nu hentes de alle.
- En ny test bliver rød, hvis hjemmesiden eller appen læser et felt, der ikke findes i databasens skema.

På telefonen efter næste opdatering af appen. Ingen ændring i databasen.

## 2026-12-26 — En linjegrundlægger vises i sin egen linje, med dens våben

Den, der grundlagde en ny linje, står to gange i bogen: i linjen, han blev født i, og først i sin egen. Personsiden nævnte begge linjer og viste slægtens våben. Nu
viser brødkrummen, kortet med våbnet og forsidens personkort kun hans egen linje. Begge steder i bogen står fortsat under kilderne. På telefonen efter
næste opdatering af appen.

## 2026-12-26 — Tre måletests rydder op efter sig selv (#947)

Testene for record_persona, trin 6d-2a og trin 6d-3 lavede en ny lokal database ved hver kørsel og slettede den aldrig. Nu slettes den, også når testen fejler, og
en fejl i oprydningen gør testen rød. Kontrollerne er uændrede. Ingen ændring for læsere eller i prod.

## 2026-12-26 — Sletteboksen siger på forhånd, når en person ikke kan slettes med fortrydelse (#860 R39-56)

- »Slet (kan fortrydes)« lovede før en sletning, som databasen bagefter afviste, hvis personen var koblet til eller foreslået som match til en post
  i en trykt årbog. Nu står årsagen i boksen, før redaktøren klikker, og knappen er slået fra. Den fulde sletning (»Slet helt«) kan stadig bruges.
- Gælder hjemmesiden og telefonen. Koblinger og forslag bliver stående; de er en del af dokumentationen.
- Forhåndsvisningen og sletningen bruger nu samme regel i databasen, og en kontrol bliver rød, hvis en ny tabel kan spærre uden at stå i reglen.
  I prod 26/12 ([§122](database-historik.md)).

## 2026-12-26 — Forældre, der ikke var gift

En mor eller far til børn født uden for ægteskab kan nu registreres uden at blive vist som ægtefælle. Børnene står under »Med … (uden for ægteskab)« hos begge
forældre, og den anden forælder får ingen titel efter ægteskab. Redaktøren vælger »uden for ægteskab« under Familie, også på en familie, der allerede findes.
Alle andre familier vises som før. Gælder hjemmesiden, og telefonen efter næste opdatering af appen. Databaseændring: blok `ugift-union`.

## 2026-12-26 — En besiddelse står kun under ejerens egen slægt

En fars godser stod også under hans barns slægt, når den var en anden, fordi nær familie vises på slægtens sider. Nu står de kun under hans egen. En ejer uden egen
slægt, fx en ægtefælle, følger stadig familien. Gælder listen over besiddelser og kortet på hjemmesiden; på telefonen efter næste opdatering af appen.

## 2026-12-26 — En slægts personliste har kun slægtens egne og deres ægtefæller

En far eller ægtefælle fra en anden slægt stod på listen og blev talt med. Nu står han kun hos sin egen slægt, men stadig i stamtræet, så man kan se, hvor slægten kommer
fra. En ægtefælle uden egen slægt er med som før. Gælder også slægtens kort og blade fra Aarbogen; på telefonen efter næste opdatering af appen.

## 2026-12-26 — En vielse skjules ikke længere af et barn (#883, B0)

Må begge ægtefæller ses, ser gæster og medlemmer vielse og skilsmisse med dato og sted, også når parret har et barn, der er skjult. Barnet selv,
bogens kilde til vielsen og noterne er fortsat skjult. Lever en af ægtefællerne, er vielsen skjult som før. Blok
`vielse-synlighed`, i prod 26/12 ([§121](database-historik.md)).

## 2026-12-26 — Importen forstår de ældre årbøgers »o. 1550« og »falden 1500«

Databaseændring uden synlig virkning nu. Når en ældre årbog importeres, bliver »o. 1550« til »omkring 1550« og »falden 1500« til et dødsår i stedet for at stå
uden dato. Reglen gælder alle kommende importer; det, der allerede er importeret, er uændret. Blok `import-dato-omkring`, i prod 26/12
([§120](database-historik.md)).

## 2026-12-26 — De sidste elleve personer har fået deres plads i DAA 2018-20 (#423 punkt 13)

Søskendeflokken V-82 til V-92 stod som uafklaret, fordi bogen sætter dem i samme slægtled som deres forælder. Det er rigtigt: faren er gift med sin
brordatter. De er nu placeret i linje V, 6. slægtled, og ingen poster i udgaven er uafklarede længere. Læserne ser de samme numre og slægtled som før.
Data i prod 26/12 ([§118](database-historik.md), #859, #865, #917).

## 2026-12-26 — Databasen er klar til redaktionens Overblik (#552 etape 3b)

Databaseændring. To funktioner, som kun læser, og som kun redaktøren kan bruge: de seneste ændringer og stedernes andre navne. Intet kan ses endnu; de
bruges først, når Overblik og den fælles søgning er bygget. Blok `redaktion-etape3`, i prod 26/12 ([§119](database-historik.md)).

## 2026-12-26 — Tre nye slægter kan nu læses: von Walstorp, von Muggele og Revenfeld (7b)

Slægterne fra Danmarks Adels Aarbog 2018-20 er udgivet: 137 personer og 92 biografier, ingen af dem nulevende. Hjemmesiden viser hver slægt for sig
ved siden af Reventlow. Appen på telefonen viser dem som egne slægter efter næste opdatering af appen.

- Bagefter er køn, forbindelser mellem forældre og børn og enkelte datoer rettet, som importen ikke selv fik med.
- De tre slægter har endnu ingen indledning.
- Nogle personer står uden forbindelse til andre, fordi bogen kun formoder, hvilken generation de hører til.
- En usikker dato kan vises kortere og mere præcist, end bogen har den: »formentlig i 1550'erne« står som »formentlig 1550«.
- Slægterne kan skjules og udgives igen, men importen kan ikke længere fortrydes.

## 2026-12-26 — Redaktionen samler linjerne pr. slægt (7b L4)

De nye slægters linjer stod i Redaktionen, som om de hørte til Reventlow. Nu står de under hver sin slægt på både hjemmesiden og telefonen, mærket »Ikke udgivet«.

- Slægtens øverste række uden kode vises ikke, og en slægt med kun én linje står under sit eget navn.
- Listen »Slægten« har kun linjer i udgivne slægter, for en linjetekst er offentlig med det samme.
- Et våben kan knyttes til en slægt, der ikke er udgivet. Kvalitetsarket siger slægten og kan filtrere på den.
- Sammenligningen af udgaver holder personer ude, når deres slægt kun har linjer i den ene udgave, og siger hvor mange pr. linje. Den, der er gift ind i en
  slægt med begge udgaver, er stadig med.
- Skal en udgivet slægt skjules igen, så gør dens linjetekster private først; bagefter kan de ikke åbnes i Redaktionen.
- »Generelt« hedder nu »Generelt om Reventlow«.

## 2026-12-25 — Redaktøren kan rette fra den side, læserne ser (#552 etape 2d)

- På en personside har redaktører nu kontakten »Ret denne side«. Slås den til, står der »Ret« ved linjerne: fakta, embeder, besiddelser, vielser,
  biografi og billeder. Et tryk åbner arbejdsbordet på netop den linje, og »Tilbage til siden« fører tilbage til samme udgave.
- Ved leveår, statuslinje og slægtskab står »Hvor kommer det fra?«, som viser, hvad de bygger på.
- Øvetilstand holder nu, når redaktøren går ud på personsiden og tilbage igen, indtil den slås fra, eller redaktøren logger ud.
- Noget rettes stadig i de gamle skærme, på telefon står der så »Rettes på computer«.
- Det er kun for redaktører. Læserne og medlemmerne mærker intet, og der er ikke ændret i databasen. Appen får det senere (#781).

## 2026-12-26 — Et tabt svar giver ikke længere to ens personer fra telefonen (#860 R39-02)

Gik svaret på en oprettelse tabt, kunne redaktøren trykke »Prøv igen« og få personen to gange. Nu mærker appen hvert gem med en nøgle, som
hjemmesiden allerede gør. Kommer der intet svar, spørger appen selv databasen, om posten blev gemt, og opretter kun igen, når den ikke gjorde.
Det gælder personer, godser, kilder, organisationer, oplysninger, historier, ægteskaber, børn og relationer. Databasen er ikke ændret.

## 2026-12-25 — Telefonen kan vise flere slægter (7b L4)

Telefonen følger nu hjemmesiden: hver slægt har sin egen forside, sit eget stamtræ, sine egne besiddelser og sit eget kort. For læsere er der intet nyt at
se, før en slægt udgives. Redaktører ser de skjulte slægter, mærket »Ikke udgivet«.

- Søgning, kort, personvælger og bogmærker siger slægten ved linjer og personer, når der er flere.
- Reglerne er flyttet til `@daa/core`, så hjemmesiden og telefonen bruger de samme.
- Telefonens gemte kopi får et nyt format; første opstart efter opdateringen henter alt forfra.
- Telefonens redaktørskærme følger senere.

## 2026-12-25 — Hjemmesiden kan vise flere slægter (7b L4)

Nye slægter blev vist som linjer under Reventlow. Nu læses slægterne fra databasen, og hver får sin egen forside med stamtræ, besiddelser, kort og våben.

- Læsere ser kun udgivne slægter, så der er intet nyt at se for dem, før en slægt udgives. Redaktører ser også de andre, mærket »Ikke udgivet«.
- Personsiden siger personens egen slægt; er en person født i to, nævnes begge. »Vis i stamtræet« går til den rigtige slægts træ, også for en ægtefælle uden linje.
- Søgningen deler linjerne efter slægt og siger slægten ved hvert fund, når der er flere.
- Redaktionens linjevælgere følger i en egen PR.

## 2026-12-25 — Læsereglen for fakta følger konklusionens status

Databaseændring. Et tilbagetrukket faktum ses kun af redaktøren; fortryd bringer det tilbage. Blok `fakta-laeseregel`, i prod 26/12 ([§115](database-historik.md)).

## 2026-12-25 — Hastighedsarbejdet er færdigt for nu (#622)

Den nye app er installeret og prøvet på projektejerens telefon, og login er prøvet på hjemmesiden. Målt på hjemmesiden på en telefon med langsomt net
hopper siderne typisk ikke (CLS højst 0,04 i median). Forsiden og »Er vi i familie?« med to valgte personer når ikke målet på 2,5 s; tallene står i #622.
Færdigbyggede sider og en løsning for mange flere slægter venter, se [beslutningen](decisions.md).

## 2026-12-25 — Et rettet navn eller årstal vises med det samme i telefonens redaktion (#860 R39-10)

Telefonen viste det gamle navn, til appen blev genstartet. Nu hentes redaktionens data igen efter hvert gem på en person, efter en fortrydelse og
efter en sletning, også når svaret på et gem går tabt.
Det gælder også »Til gennemsyn« på forsiden og navnene i sletteboksen. Tekst, der ikke er gemt, bliver stående imens. Kan data ikke hentes, siger appen det og tilbyder »Prøv igen«.

## 2026-12-25 — Tre huller i redaktionen lukket (etape 2e, #552)

Intet er ændret i databasen. Læsere mærker intet.

- Stedet for en vielse eller skilsmisse kan skiftes direkte fra familiearket på web.
- Et ejerforholds rolle og periode kan rettes fra godsets side på web. Her rettes kun læsefejl.
- Appen kan tilføje et hverv fra personsiden med organisation, rolle, kilde og bogens ordlyd. Det kan prøves i øvetilstand først.
- Mister appen forbindelsen, eller kommer der intet svar, står det nu på dansk. Appen siger, at vi ikke ved, om ændringen er gemt, og henter siden igen,
  når du lukker beskeden. Et billede, der ikke kan sendes, låser ikke længere appen.
- Endnu ikke i appen: skift af vielsessted og ret af ejerforhold (etape 7, #781).

## 2026-12-25 — Et rettet navn eller årstal vises med det samme i webredaktionen (#860 R39-10)

Rettede redaktøren en persons navn eller årstal, viste listen, overskriften og sletteboksen det gamle, til siden blev genindlæst. Nu hentes personens
linje igen efter hvert gem, også efter en rettet læsefejl. Kan den ikke hentes, står der en besked øverst, til det lykkes.

## 2026-12-25 — Mangler en oplysning, siger siden kun, at den ikke er registreret

Tomme felter skrev flere steder, at oplysningen »ikke er angivet i bogen«. Det ved siden ikke: oplysningen kan stå i bogen uden at være lagt ind.
Nu står der »Ikke registreret endnu« og lignende på hjemmesiden og telefonen, også ved børn, forældre, vielser, perioder og ejere og på sider, der
ikke findes. En test standser nye tekster af den slags. Redaktionens egne tekster er ikke ændret.

## 2026-12-25 — Redaktionens næste etaper kan bygges i skyen (#552)

Kun dokumentation. [Reglerne for cloudsessioner](cloud-sessioner.md) siger, hvad der kan køre i skyen, og hvad der kræver Mac'en.
[Overdragelsen](superpowers/plans/2026-12-25-redaktion-sky-overdragelse.md) siger, hvilke dele af redaktionens etape 3-7 der kan begynde
hvornår, med startbeskeder. GitHub tager nu kun ændringer på main gennem en PR.

## 2026-12-25 — Læserne ser redaktionens oplysninger (#552 etape 2c)

- Har redaktionen en bedre kilde end bogen, vises oplysningen nu under bogens ord med mærket »Redaktionens oplysning«, på web og i appen.
  Bogens ord står stadig øverst og ændres ikke. Har bogen intet om sagen, står redaktionens oplysning som linjen selv. Navne er undtaget.
- Redaktionen siger før »Gem« præcist, hvad læserne kommer til at se, og i hvilken udgave. Kan det ikke afgøres, siger den det.
- Læserne ser kilden, når den er valgt på kildelisten. Redaktørens noter vises ikke på siden, heller ikke ved »Forældre ukendt« i stamtræet.
  De kan læses i Redaktionen, nu også på den samlede side, og kildefelterne siger, hvad læserne ser.
- Appens gemte kopi af slægten hentes på ny én gang, så stamtræet står ens på web og i appen.
- Databasen er ikke ændret.

## 2026-12-25 — En slettet person kan holdes ude af næste præsensliste (#883)

To lokale værktøjer, ingen database. `presens_udelad.py` tager en person ud af en listes eksport og efterprøver den færdige fil for navn, datoer og steder. `presens_spor.py` viser, hvilke lokale filer der stadig
bærer spor af en slettet person; det sletter intet selv. Arket spørger, når en ny person kan være en, der er slettet før.

## 2026-12-25 — »Forældre«-felterne i redaktionen siger til, når en hentning fejler (#860 R39-12)

Kunne redaktionen ikke hente, om kilderne er uenige om en persons forældre, forsvandt feltet, som om alt var i orden. Ved »Forældre ukendt« kunne en
standardværdi stå i stedet for den gemte og blive gemt ved en fejl. Nu står der en besked med »Prøv igen«, og der kan ikke gemmes, før den rigtige
værdi er hentet. Gælder hjemmesiden og telefonen. På hjemmesiden siger »Samme person« det også, hvis koblingerne ikke kunne hentes.

## 2026-12-25 — Beslutning: bogens tekst fra en præsensliste skal kunne slettes (#883)

Kun dokumentation. Projektejeren har valgt, at bogens tekst om en nulevende skal kunne slettes sammen med profilen, og at det bygges, før den første præsensliste importeres. For stamtavler
bliver bogens tekst stående som hidtil.

[Byggeplanen](superpowers/plans/2026-12-25-sletning-af-bogtekst.md) er skrevet. De to lokale opgaver kan laves nu; databasedelen venter på 7b's første import.

## 2026-12-25 — Rettelse: bogens tekst om en slettet person bliver stående efter en tidligere beslutning (#883)

Kun dokumentation. [Designet](superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md) kaldte det et hul, at bogens ordrette tekst ikke slettes sammen med personen. Projektejeren
besluttede det 14. november, også for en GDPR-slettet person. Designet viser nu tre muligheder for præsenslister, og hvad hver af dem kræver.

## 2026-12-25 — En præsensliste kan blive til ét ark, der godkendes samlet (#883)

Kun lokale værktøjer. Intet er ændret i databasen eller appen, og en godkendt plan kan endnu ikke importeres.

- Værktøjerne sammenligner en liste med det, vi har, og foreslår, hvem der er kendt eller ny, hvilken familie de hører til, og hvilke oplysninger der er nye.
- Tvivl bliver altid et spørgsmål i arket, fx mulige dubletter, modstrid og uenighed om, hvorvidt en person er død. Resten godkendes i samlede dele, og næste liste bygger kun på det, der er godkendt.
- Kørt på Reventlows seks lister, som om kun stamtavlen fra 1939 fandtes: ingen person blev oprettet to gange. Mod stamtavlen fra 2018-20 var alle kendt.
- Bopæl kommer ikke med. Kommandoerne står i [vejledningen](../.claude/skills/daa-presens/SKILL.md), og databasedelen venter efter [planen](superpowers/plans/2026-12-25-praesenslister-tillaeg.md).

## 2026-12-25 — En fejl ét sted fjerner ikke længere hele redaktionen eller appen (#860 R39-11)

Fejlede ét panel, forsvandt hele webredaktionen eller hele telefonappen, også tekst, der ikke var gemt. Nu står der en besked med »Prøv igen« dér, hvor
fejlen er, og resten virker videre: hvert panel og vindue i webredaktionen, hver af læsernes sider på hjemmesiden, hver skærm på telefonen og hvert
afsnit på redaktionens personskærm. Et vindue, der selv gemmer, tilbyder ikke »Prøv igen«, så
intet gemmes to gange. Telefonen viser ikke længere den engelske fejltekst.

## 2026-12-25 — Telefonens redaktion beholder ugemt tekst, når data hentes igen (#860 R39-13)

Tilføjede redaktøren fx en ejer til et gods, hentede appen alt igen og fjernede imens de åbne skærme. En biografi, der ikke var gemt, forsvandt. Nu
bliver skærmene stående med de hidtidige data. Fejler hentningen, kommer der en besked med »Prøv igen«. Fejler den allerførste hentning, har
personen, listerne og oversigten nu også en »Prøv igen«-knap; før var de låst, til appen blev genstartet.

## 2026-12-25 — »Privat« i telefonens redaktion viser det, der er gemt (#860 R39-14)

Fortrød redaktøren i bekræftelsen, blev kontakten stående på »privat«, selv om intet var gemt. Efter et rigtigt gem eller en fortrydelse i Historik
kunne den også vise en gammel værdi. Nu læser kontakten den gemte værdi i databasen ved åbning, efter hvert gem og når skærmen vises igen. Kan den ikke
hentes, står der en fejl med »Prøv igen« i stedet for en kontakt. Hjemmesiden havde ikke fejlen.

## 2026-12-25 — Plan og prøver for tillægget fra præsenslister (#883)

Kun dokumentation. Intet er ændret i databasen eller appen.

- [Planen](superpowers/plans/2026-12-25-praesenslister-tillaeg.md) deler arbejdet i lokale værktøjer, som kan bygges nu, og databasedelen, som venter på 7b's import og Bardenfleths ændringer.
- [Prøver](evidensbaseret-genimport/praesenslister-forundersoegelse/proever/README.md) med opdigtede personer viser, at en liste kan udgives og fortrydes samlet, når låsene tages i fast rækkefølge.

## 2026-12-25 — Én præsensliste skal både opdatere kendte personer og oprette nye (#883)

Kun et design. Intet er ændret i databasen eller appen.

- Projektejeren har valgt [tillægget](superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md) som næste mål efter 7b's første import. Designet er udvidet, så hver liste
  både opdaterer dem, vi har, og opretter nye børn og ægtefæller i én import med ét ark.
- Målt på Reventlow, som om kun stamtavlen fra 1939 fandtes: de seks lister ville give op til 80 nye personer, heraf 54 fra den første liste.

## 2026-12-25 — Importvejen kan læse de ældre årbøger (Bardenfleth, DAA 1948)

Intet er ændret i prod, og ingen slægt er importeret. Læsere og redaktører mærker intet.

- Stamtavler delt i slægtled og flokke kan læses, deles op og føres gennem importen. De nye regler vælges i en udgaves profil; uden valget er importen af de tre
  2018-20-slægter uændret.
- Et årstal beviser kun, at en person er død, når teksten om det har en kendt form. Alt andet giver et kort. Personer, der kan leve i dag, sendes aldrig til en model og
  kan hverken ses af gæster eller medlemmer.
- Én person, der står to steder i bogen, bliver to poster, som er forbundet, så læseren ser én person.
- Databaseændringerne er et [udkast](evidensbaseret-genimport/ny-udgave/README.md), prøvet i en engangsdatabase med opdigtede personer.

## 2026-12-24 — Importen af de tre nye slægter kan køres trin for trin (7b)

Intet er ændret i prod, og importen er ikke startet. Læsere og redaktører mærker intet.

- Ét script fører operatøren gennem hele importen i fast rækkefølge. Det sammenligner antal med kopiprøven, stopper ved afvigelse og spørger om ja før hver skrivning.
  En afbrudt kørsel kan fortsættes, og importen kan fortrydes. Kommandoerne står i [runbooken](runbooks/2026-12-20-7b-l1b-import-ddl.md) §8.7.
- Importen skrives først skjult. Udgivelsen er en særskilt del med sit eget ja, og de nye personer kan skjules igen med én kommando, også når noget er gået galt.
- Projektejerens svar gives på én samlet side (»klik-arket«), også om køn. Et forslag, ingen har godkendt, kan ikke bruges i prod.
- Finder importen ikke det sted i bogen, hvor børnene nævnes, stopper den nu, før hovedgodkendelsen låses.

## 2026-12-24 — Forsiden og slægtssiden vises hurtigere (#622 trin 6)

- Første blad på forsiden vises efter 4,1 s mod 5,6 s, og slægtssidens indledning efter 1,8 s mod 2,3 s (lokalt byg med prods data, telefon med langsomt net,
  median af 5). »Er vi i familie?« og personsiden er uændrede.
- Forsidens færdigpakkede fil er 141 kB mod 324: den bærer kun de biografier, datoer og hændelser, som bladene kan vise de nærmeste dage. Bladene
  er de samme.
- Sidens første kald sendes, så snart appens fil er hentet, og slægtssidens indledning helt fra start.
- Logoet fylder 8 kB mod 36.
- Slægtssiden henter våbentegningen i den størrelse, den vises i (26 kB mod 130), så feedet under den begynder tidligere. Billeder i feedet, på våbensiden,
  besiddelserne og personsiden hentes først, når læseren nærmer sig dem; våbensiden henter 1,0 MB mod 1,45, når den åbnes.
- Besiddelsens tekst og billeder hentes igen, når læseren logger ind eller ud på siden. Før blev de stående fra den tidligere læser.

## 2026-12-24 — Præsenslister kan læses, kobles og sammenlignes (#883)

Seks præsenslister for Reventlow (1997-2014) er læst, delt op og holdt op mod hinanden og mod stamtavlen 2018-20. Alle 114 personer blev genfundet, og
96 % af datoerne stemmer. Syv forskelle venter på projektejeren. Der er tre nye værktøjer i `/daa-presens`. Intet er importeret, og databasen er ikke
ændret: importvejen kan endnu ikke skrive om nulevende eller om personer, vi allerede har. Der er et udkast til en løsning
([tillægget](superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md)).

## 2026-12-24 — Embeder kan tilføjes, rettes og fjernes med kilde (#552 etape 2b)

Databaseændring: blokken `redaktion-etape2`, i prod 24/12, se [§114](database-historik.md).

- På den samlede personside i redaktionen kan et embede tilføjes med kilde og bogens ordlyd, rettes, når bogen er læst forkert, og fjernes, når
  redaktionen selv har tilføjet det. Bogens embeder kan rettes, men ikke fjernes, og det, der stod før rettelsen, kan ses.
- Ejerforhold til godser kan rettes samme sted.
- Rettes en oplysning, som redaktionen selv har skrevet, afløser den nye den gamle, medmindre den er skrevet som bogens ord. Alt kan fortrydes.
- »+ Tilføj hverv« i den gamle visning kræver nu kilde og vises kun for redaktionen. På telefonen er den erstattet af »Tilføjes på web med kilde«.

## 2026-12-24 — Siden om databasen i prod er kort og viser nutiden (#860 R39-37)

`docs/database-current-state.md` var på 3.658 linjer, åbnede med tal fra september og anbefalede en lukket loader. Den er nu en kort side med tal målt
i prod 2026-12-24, adgang, gældende filer og fremgangsmåden for en ændring. Alt det gamle står ordret i `docs/database-historik.md` med uændrede
paragrafnumre. Databasen er ikke ændret.

## 2026-12-24 — Personsiden er lige så hurtig for medlemmer som for gæster (#622)

- Et medlem ventede først på, at rollen blev slået op, og så på personen. Nu hentes de samtidig, og er loginet gyldigt, begynder det, før resten af
  siden er indlæst. På en telefon med langsomt net vises navnet efter 1,8 s mod 2,5 s og biografien efter 2,4 s mod 3,3 s, som hos en gæst. Skal
  loginet først fornyes, er det 2,4 s og 2,9 s mod 2,9 s og 3,7 s.
- Et svar bruges kun til den bruger, det er hentet for, og redaktøren får stadig hele slægten.
- »Log ud« virker nu også, når et udløbet login ikke kan fornys, fx uden net. Før blev brugeren logget ind igen, når nettet kom tilbage. Gælder
  også mobilappen.
- Hjemmesidens startpakke er 168 kB mod 185: kode til live-opdateringer, som siden ikke bruger, er taget ud.
- Kan loginet ikke fornys, siger siden det og tilbyder »Prøv igen« og »Log ud« i stedet for at vise gæstens side.

## 2026-12-24 — Mobilappen henter hele slægten i to kald (#622 trin 4, del C, mobil)

- Appen bruger de samme to kald som hjemmesiden, og aflæsningen er fælles (`@daa/core`). Den viser det samme som før.
- Kildehenvisninger og forsidens datoer hentes samtidig i stedet for på stribe. I alt er slægten klar efter 3,0 s mod 4,2 s og 75 kald mod 98 (målt som
  gæst fra en computer; telefonens egen regnetid er ikke med).
- Fødenavne, adelsnavne, skilsmisser og henvisninger kommer nu sammen med slægten. Fejler hentningen, viser appen den lokale kopi eller »Prøv igen«
  i stedet for en slægt, der mangler dem.
- Kan databasen ikke længere svare en gammel udgave af appen, slettes den lokale kopi, og appen skriver »Appen skal opdateres«. Ellers kunne en
  person, der siden er blevet skjult, blive stående i kopien i op til 30 dage.

## 2026-12-24 — Fast, krypteret sikkerhedskopi af database og billeder (#423 punkt 26)

- `tools/sikkerhedskopi/` tager hele databasen og alle billedfiler, krypterer dem og lægger dem på Mac'en og på en server. Den første rigtige kopi er taget og
  gendannet lokalt med de samme antal som i prod.
- Når projektejeren har kørt `installer`, tager Mac'en selv en kopi hver onsdag kl. 22 og siger til, når noget er galt.
- Der er en vejledning til at genskabe siden i et nyt Supabase-projekt. Den er prøvet lokalt på opdigtede data; øvelsen i et rigtigt projekt mangler.
- Hjemmesiden, appen og databasen er ikke ændret.

## 2026-12-24 — Lange lister hentes altid i fast rækkefølge (#860 R39-08)

Lister på over 1.000 rækker hentes i sider. 16 opslag på hjemmesiden og ét på telefonen havde ingen entydig rækkefølge, så en række kunne mangle
eller stå to gange uden besked. Det gælder godser og ejere, billeder, linjernes våben, sammenlægning af billeder og redaktionens majoratliste.
Reviewet målte 795 ejerforhold, så ingen ejer mangler af den grund i dag. En test i `@daa/core` gennemgår nu alle opslag, der hentes i sider.

## 2026-12-24 — »Er vi i familie?« og søgningen er hurtigere klar (#622 trin 4, del C, web)

- Hjemmesiden henter hele slægten i to kald i stedet for side for side fra tabellerne. »Er vi i familie?« bruger 9 kald mod 32 og er klar efter
  3,4 s mod 4,0 s på en telefon med langsomt net; søgningen 12 mod 35 kald. Siderne viser det samme som før.
- Er databasen presset, prøves der igen, og derefter kommer fejlskærmen med »Prøv igen«. Kun hvis databasen ikke har de to funktioner, bruges
  tabellerne som før (`slaegtTabeller.ts`). Den reserve fjernes 30 dage efter udgivelsen.

## 2026-12-24 — Databasen kan give hele slægten i to kald (#622 trin 4, del C)

- To nye funktioner, `public_slaegt_personer()` og `public_slaegt_familier()`, giver de rækker, som »Er vi i familie?«, søgningen og stamtræet i dag
  henter side for side. I prod, se [§113](database-current-state.md). Læserne mærker først noget, når hjemmesiden tager dem i brug.
- En gæst får præcis de samme rækker som før; det er prøvet række for række i prod under udrulningen.

## 2026-12-23 — Våben på forsidens personkort og linjenavne uden romertal (#423)

Hjemmesiden og appen (#857). Appen viser det efter næste opdatering på telefonen.

- Forsidens personkort viser linjens våben foran navnet, ellers slægtens. Findes intet våben, står navnet alene. Indgiftede får intet våben.
- Personsiden viser linjens navn uden romertal, medmindre to linjer i samme udgave hedder det samme.
- Præsenslistens overskrifter er uændrede.

## 2026-12-23 — Importen af nye slægter finder bogens børn (7b)

Databaseændring (PR #864): blokken `import-maaling`, i prod 2026-12-23 (`docs/database-current-state.md` §112). Læsere og redaktører mærker intet.

- Skriver bogen »2 børn« uden at nævne køn, bliver forældreparret ikke længere afvist.
- Importen finder nu det sted i bogteksten, hvor børnene nævnes, og stopper, hvis stedet ikke er entydigt.
- En kontrol, der kunne få importens tilladelse til at udløbe, er blevet meget hurtigere og giver samme svar.

## 2026-12-23 — »Bekræft samme« på telefonen kobler den rigtige vej (#860 R39-03)

- Telefonens »Sammenlign udgaver« lagde altid den valgte udgaves person ind under den anden. Nu lægges den ældre udgaves person ind under den
  nyeste, uanset hvad der er valgt, som på hjemmesiden. Reglen ligger ét sted, i `@daa/core`. Virker først efter et nyt telefonbyg.
- Hjemmesidens »Sammenlign« viste den omvendte retning af den, der blev gemt. Nu passer teksten.
- Kendes årstallet ikke for begge personer, lægges den valgte udgaves person stadig ind, begge steder.

## 2026-12-23 — Redaktionen kan se og rette en person på én samlet side (#552 etape 2a, web)

Kun web og kun redaktionen. Ingen databaseændring. Den gamle visning er stadig den, der åbner, og læserne ser siderne som før.

- »Åbn samlet« på en person viser alle udgavers oplysninger på samme linjer med bøgernes egne ord ved siden af. Er udgaverne uenige, står det
  på linjen, og én udgave kan vises alene.
- »Ret« på en linje spørger, hvad der er galt: vi har læst bogen forkert, redaktøren har en bedre oplysning, eller stedet er forkert.
  »Tilføj en oplysning« lægger en ny linje til.
- Formularen siger, hvor læserne ser rettelsen, før der gemmes. Kvitteringen kan fortryde den.
- Familie, embeder, godser og billeder vises eller åbnes herfra, men rettes i den gamle visning. Det samme gælder, når udgaverne er uenige.

## 2026-12-23 — Personsiden henter kun personen og familien (#622 trin 4, del B, web)

Personsiden hentede før hele slægten, før den kunne vise én person. Nu henter den personens kreds i ét kald. Målt lokalt med 2.000 opdigtede
personer på telefon med langsomt net: navnet vises efter ca. 1,8 s (før 3,5 s) og biografien efter 2,3-2,5 s (før 3,5-4,4 s).

- Hele slægten hentes først, når læseren går til stamtræet, søgningen eller »Er vi i familie?«. Første klik dertil fra en personside tager
  derfor ca. 2 s. Har læseren valgt »Det er mig«, hentes den i baggrunden.
- Klik videre til en slægtning viser navn og familie, mens teksten hentes.
- Kan databasen ikke give kredsen, hentes hele slægten som før.
- Ved login og logout glemmes alt, der er hentet til den tidligere læser. Tager det mere end 10 sekunder at finde ud af, hvem der er logget
  ind, kommer der en besked med »Prøv igen«.
- Stamtræets sidepanel siger til, hvis besiddelserne ikke kunne hentes.

## 2026-12-23 — Databasen kan samle en person og familien i ét svar (#622 trin 4, del B)

Databaseændring (PR #858): blokken `person-kreds-622`, i prod 2026-12-23 (`docs/database-current-state.md` §111). Læserne mærker ingen forskel, før hjemmesiden tager den i brug (se ovenfor).

- To nye funktioner giver en personside alt om personen og den nærmeste familie i ét kald i stedet for hele slægten.
- Gæster og medlemmer får præcis de rækker, de kan læse i dag, og en skjult person giver intet svar.
- Linjernes stiftere slås op med et indeks, så tiden ikke vokser med antallet af personer.
- Web og mobil bygger nu familierne med samme kode i `@daa/core`.

## 2026-12-23 — Gamle tekster med et navn kan fjernes fra ændringsloggen før en fuld sletning (#783 trin 2, web)

Databaseændring (PR #853): blokken `navn-rens`, i prod 2026-12-23 (`docs/database-current-state.md` §110). Mobilen viser kun, at
en ændring ikke kan fortrydes; rensningen findes i redaktionen på web.

- I »Slet helt« kan redaktøren vælge steder i ændringsloggen og fjerne hele den gamle tekst. Intet er valgt på forhånd, og hvert sted,
  der ikke kan renses, siger hvorfor. Den nuværende tekst om andre ændres ikke.
- De berørte ændringer kan ikke fortrydes bagefter. Historikken på web og mobil siger det.
- Er et navn delt med en anden, eller indgår det i en andens længere navn, står der, at det kan være den anden person (rettelse af trin 1).
- Bogens biografier kan i praksis ikke renses: teksten er også gemt i udgivelsernes historik. Dialogen siger det.
- Kan en slettet person ikke genskabes, fordi en tekst er fjernet, kan den slettes helt fra »Slettede personer«.

## 2026-12-23 — Slægtled og bognumre er regnet ud på forhånd (#622 trin 3)

Databaseændring (PR #839), i prod 2026-12-23 (`docs/database-current-state.md` §109). Gælder web og mobil uden ændringer i dem.

- Databasen gemmer nu bogens numre og slægtled i stedet for at regne dem ud ved hvert besøg. Når redaktionen gemmer noget, der rører dem,
  bygges de om med det samme.
- Ingen kan se mere eller mindre end før: hvem der må ses, afgøres stadig ved hver læsning, og en gæsts svar er ens før og efter.
- Er de gemte tal ikke ajour, regnes svaret forfra som før.

## 2026-12-22 — Importen af nye slægter er sikrere, før den tages i brug (7b L1b-rester)

Databaseændring: blokken `import-l1b-rester` (PR #787), i prod 2026-12-22 (`docs/database-current-state.md` §108). Læsere og redaktører mærker
ingen forskel; der er endnu ingen import i prod.

- **Det er sværere ved en fejl at regne en mulig nulevende for død.** Et årstal, importen er i tvivl om, tæller ikke længere som bevis for, at en person
  er død, og en post kan kun knyttes til en person, der er registreret som afdød. Er bogens oplysninger ikke nok, afgør et menneske det på et
  kort.
- **Et »nej« til at oprette en ægtefælle** kan gøres færdigt i samme import. Før skulle hele importen fortrydes og begyndes forfra.
- **Fortrydelse af en import** efterlader ikke længere en løs oplysning om børnene, og kontrollen af, om der stadig kan fortrydes, bliver ikke
  langsommere, når historikken vokser.
- **Importens egne kontrolkørsler** forstyrrer ikke arbejdet med Reventlows personer.
- Den første import kræver et særskilt ja fra projektejeren: når den er begyndt, kan databaseændringen ikke længere rulles tilbage. Selve
  importen kan stadig fortrydes.

## 2026-12-22 — Hjemmesiden henter mindre fra start (#622 trin 4, del A)

Kun web. Ingen databaseændring, og siderne ser ud som før.

- **Hver side ligger i sin egen fil.** Det, alle sider henter fra start, er faldet fra 247 til 177 kB; personsidens egen del er 23 kB. De
  øvrige sider hentes i baggrunden, når den viste side er på plads.
- **Besiddelserne** hentes kun på forsiden, slægtssiden, besiddelser og søgning, ikke længere på personsiden.
- **Målt** på telefon med langsomt net, tid til det største indhold er vist: forside 2,1 → 1,7 s, »Er vi i familie?« 1,8 → 1,6 s, slægten
  2,7 → 2,4 s. Personsiden 4,2 → 4,1 s: den venter stadig på hele slægten, og det løses i del B.
- **Kan en sides fil ikke hentes,** siger siden det og tilbyder at genindlæse; resten af hjemmesiden virker imens.

## 2026-12-22 — Appen: følg mødrene i Slægt, og ur og batteri kan læses (PR #830, #834, mobil)

Kun mobilappen; ingen databaseændring. Set af projektejeren på iPhone 16 Pro. Android er ikke prøvet.

- I Dit stamtræ → Slægt vælger læseren **Mandslinje** eller **Kvindelinje**. I Kvindelinje står mor først i hvert led, og far nås med et
  swipe. Appen husker valget. Vælgeren afløser hjælpeteksten om, hvordan man swiper.
- Kvindelinjen stopper ved en mor uden registrerede forældre, og det står ved »MOR« (`docs/decisions.md` 2026-12-22).
- Ur og batteri øverst er sorte på appens lyse skærme, også når telefonen er i mørk tilstand, og hvide over et billede i fuld skærm.
- Mangler: lille iPhone, Android, VoiceOver og stor tekst (tjeklisten står i PR #830).

## 2026-12-22 — Databasen afgør hurtigere, hvad en gæst må se (#622 trin 2)

Databaseændring: tre funktioner (PR #831), i prod 2026-12-22 (`docs/database-current-state.md` §107). Gælder web og mobil.

- Opslag i fakta, forhold, påstande og kilder er 2-3 gange hurtigere, målt på opdigtede data. Læseren mærker det kun lidt endnu; den
  lange ventetid på personsiden løses i trin 3 og 4.
- Ingen kan se mere eller mindre end før: en gæsts rækker er sammenlignet i prod før og efter.

## 2026-12-22 — Redaktionen gemmer med det samme, og det kan fortrydes (#552 etape 1, web)

Ingen databaseændring. På web siden 2026-12-22 (PR #838 og #841). Mobilen følger i #781; udskudte småting står i #842, #843 og
#844.

- **Ændringer gemmes med det samme.** »Øvetilstand« er nu noget, redaktøren selv slår til; før var den slået til fra
  start.
- **Fortryd lige efter:** kvitteringen nederst har »Fortryd« og »Se historik«. Det gælder også et slettet sted.
- **Historikken er til at læse:** personer, familier, godser, steder, slægter og linjer, våben, billeder og en ny kilde
  viser, hvem der ændrede hvad, i almindeligt dansk, med »Fortryd«, hvor det kan lade sig gøre. Kortredaktøren bruger den samme kvittering som resten.
- **Ændret af en anden:** har en anden redaktør imens flyttet stedets punkt (eller ændret dets sikkerhed eller Wikidata-id)
  eller rettet godsets navn eller art, siger siden det, og det indtastede bliver stående. OCR-rettelser, udgivelse af
  tekst og afgørelser af kildeposter har deres egne vagter; de fleste andre felter har ingen.
- **Går svaret tabt,** slår siden for de fleste ændringer selv op, om ændringen blev gemt, i stedet for at kalde den en
  fejl. Er den gemt, siger siden det og lukker formularen; ved vi det ikke, siger den det og lader teksten stå.
- **Egne ejerforhold** viser »Tilføjet af redaktionen« med kilde og kan trækkes tilbage. Bogens udsagn kan fortsat ikke
  slettes.
- **Prøvet** med browsertest mod en efterlignet database. Prøven mod den rigtige database gør projektejeren på
  hjemmesiden.

## 2026-12-22 — »Slet helt« viser, hvor navnet bliver stående i ændringsloggen (#783 trin 1)

Databaseændring: blokken `person-navn-i-log` (PR #837), i prod 2026-12-22 (`docs/database-current-state.md` §106). Kun web; fuld
sletning findes ikke i mobilappen.

- Før en fuld sletning ser redaktøren, hvor personens navn stadig står i gamle tekster om andre, med et kort uddrag og et link til den
  person, teksten handler om. Søgningen kan ikke spærre for sletningen, hvis den fejler.
- Dialogen siger selv, hvad der ikke findes: fornavne uden slægtsnavn, stavevarianter og omskrivninger som »hans enke«.
- Kendt rest: afsluttes en import, mens der søges, kan en samtidig sletning blive afvist. Intet er da ændret, og den kan prøves igen.
- Selve rensningen af teksterne er trin 2 og ikke bygget endnu.

## 2026-12-22 — Sletninger, der også rørte en minihistorie, kan fortrydes (#784)

Databaseændring: blokken `fortryd-kaskade` (PR #823), i prod 2026-12-22 (`docs/database-current-state.md` §105).

- Sletning af en minihistorie med kilder, eller af en forbindelse en historie peger på, kan nu fortrydes. Før stoppede
  fortrydelsen med en fejl; intet gik tabt. Prod havde ingen minihistorier og ingen ramte sletninger.
- Samme fejl er rettet for sletning af en oplysning, der er koblet til en bestemt skrivemåde af et stednavn.
- »Fortryd alligevel« giver kun historien dens link igen. En historie, der siden er arkiveret eller gjort privat, forbliver skjult.
- Kendt rest: fortrydes sletningen af en publiceret historie, bliver den offentlig igen, også hvis teksten nævner en person,
  der siden er slettet helt (#783).

## 2026-12-22 — Læseren får besked, når oplysninger ikke kunne hentes (#444 §3)

Ingen databaseændring. Vises, når en af opstartens hentninger fejler to gange, og kun ved fejl, der kan gå over.

- **Web, i prod (PR #818):** en linje under sidehovedet siger, at der kan mangle noget. »Prøv igen« henter igen, mens siden bliver
  stående. Kontrolleret i prod ved at afvise hentningen af kilder i browseren.
- **Mobil (PR #819):** et banner siger det samme og beder læseren lukke appen helt og åbne den igen. Der er ingen »Prøv igen«, fordi
  en ny indlæsning i værste fald kan erstatte de rigtige data med eksempeldata. Ikke prøvet på telefon.
- **Rettet på mobil (PR #819):** en mangelfuld indlæsning blev gemt som en fuldstændig lokal kopi og kunne erstatte en god kopi.
- Kendt rest: hjælpehentninger uden for opstartens samlede kald (fx livsdatoer og adelsnavne) udløser ikke beskeden.

## 2026-12-22 — Kortet: en vielse er én række, livsrejsen kan klikkes, og seglet tæller rækker (PR #798, #801, web i prod)

Ingen databaseændring.

- **Web og mobil:** i stedets boks og mobilens kortark står en vielse som én række (»X / og Y«, hvert navn et link) og ikke som
  to løse personrækker. Samme par gift to gange på samme sted bliver én række. Er ægtefællen privat, står der kun »Viet« + år.
- **Web:** livsrejsen i fuld skærm kan klikkes. Boksen viser personens egne begivenheder (»Født 1748–1750«, »Døbt«, »Viet med
  X«) med ægtefællen som link. Første Escape lukker boksen, anden kortet. Godssidens minikort er uændret.
- **Web og mobil (PR #801):** seglets tal tæller rækkerne i boksen (en vielse = 1). Hover og mobil skriver fx »3 personer ·
  1 vielse · 2 godser«. Filterpanelets persontal er uændret.
- Web og mobil bygger rækkerne med samme kernefunktion (`kortStedRaekker`), holdt ens af en delt testfixture.
- Kendt rest: i fokusvisning kan boksen have flere rækker end seglets tal (personens egne begivenheder vises hver for sig).
  Mobilen er ikke prøvet på telefon.

## 2026-12-22 — Kortredaktøren kan slette et ubrugt sted (#746, web i prod)

Databaseændring: blokken `steder-slet` (PR #777), i prod 2026-12-22 (`docs/database-current-state.md` §104).

- **Web, i prod:** »Slet sted…« i kortredaktøren fjerner et sted, som intet bruger, sammen med dets navneformer. Før kunne det kun
  blive stående eller lægges sammen med et andet sted, og så blev et forkert navn gemt som skrivemåde.
- Bruges stedet stadig, afviser databasen og fortæller på dansk, hvad der bruger det. Skal navnet bevares, henviser dialogen til
  »Læg sammen…«.
- Sletningen er én ændring og kan fortrydes fra kvitteringen; stedet og navneformerne kommer da tilbage.
- Kun redaktionen kan slette (EXECUTE til `authenticated`, ingen anon-grant).
- Kendte rester: kvitteringen forsvinder ved genindlæsning og faneskift, og der er ingen liste over slettede steder. Mobil
  følger i #664.
- **Data, i prod:** de 63 steder, som intet brugte, er slettet (987 → 924). De fleste var rester fra den gamle indlæsning, fx
  »73 Aar gl.« og »Kiel, 86 Aar«. Ingen oplysninger er ændret. Ét ændringssæt (9902), som kan fortrydes samlet.

## 2026-12-22 — Ugyldige id'er henter ingen data, og mobilen prøver igen ved opstart

Ingen databaseændring.

- **Web, i prod (#462, PR #810):** et id i adressen, der ikke er et positivt heltal (fx `/person/abc` og `/besiddelse/abc`), viser
  »Siden findes ikke« uden at hente slægtens data. Kontrolleret i prod: 0 datakald mod 62 før (`/person/abc`).
- **Web, i prod (#462, PR #810):** alle svar har `Cross-Origin-Opener-Policy: same-origin`.
- **Mobil (#444 §3, PR #811):** ti af opstartens hentninger (bl.a. linjer, embeder og våben) prøver igen efter 0,5 s, hvis de
  fejler én gang, som på web. Ikke prøvet på telefon.
- Kendte rester: et ukendt tal (`/person/999999`) henter stadig modellen, og CSP-rapportering mangler (#462); læseren får ingen
  besked, hvis begge forsøg fejler (#444).

## 2026-12-22 — Stamtræet viser, når udgaverne er uenige om et barns forælder (#794, web i prod)

PR #797. Ingen databaseændring.

- **Web og mobil:** står et barn under to ægteskaber, fordi udgaverne er uenige om moderen eller faderen, har barnets kort i
  stamtræet mærket »Udgaverne er uenige«. På web står udgavernes udsagn, når musen holdes over mærket; på mobil læses de op.
  Mobilens personskærm viser mærke og udsagn som tekst, ligesom webs personside. Kontrolleret i prod på web; ikke prøvet på telefon.
- **Rettet på webs personside:** mærket skjulte også »formodet« ved den forælder, udgaverne er enige om.
- **Målt (#424):** 273 par står i flere familier. Hverken Fokus eller Kolonner viser samme ægtefælle to gange (507 personer).
- **Test (#799, PR #800):** `Redaktion.mediaFakta` klikkede, før siden var klar, og gjorde CI rød tilfældigt. Den venter nu på Reacts
  effekter. Kendt rest: under stærk overbelastning kan den og andre `Redaktion.*`-tests stadig få tidsfejl.
- Kendt rest: mærket vises også, når kun én udgave nævner den anden forælder (0 tilfælde i gæsternes data 22/12).

## 2026-12-22 — Ensartede datoer i faktafelterne

- Datoer, der kan læses sikkert, vises ens i fakta og leveår på web og mobil; databasen er uændret (`docs/decisions.md`
  2026-12-22; målt på 914 personer efter sammenlægning (1.726 personrækker): 899 af 5.847 påstande vises anderledes, heraf 12
  kun i mellemrum, 0 afvigende; linjer, ✓ og »skriver« talt over tre visninger pr. person, ingen ✓ tabt).
- Tilføjet: datoer uden årstal vises også ens (»11 Juni« → »11. juni«; 65 på siden), og kortet opløser »s.d.« og »s.å.« fra
  samme læsning af fødsel og død som personsiden.

## 2026-12-22 — Fortryd af store ændringer er hurtigere (#694, i prod)

Databaseændring: blokken `fortryd-d9-694` (PR #778), `docs/database-current-state.md` §103.

- Kontrollen for døde links ved fortryd voksede med kvadratet af antallet af hændelser i sættet: 3000 hændelser tog ca. 7 s mod
  redaktørens loft på 8 s. Nu vokser den lineært (målt lokalt: 3000 hændelser 1,4 s).
- Ingen ændring i, hvad fortryd gør: samme fejl, samme rækkefølge, samme rettigheder. Kun funktionens krop er skiftet.

## 2026-12-22 — Ekstra led i adresser, nyt forsøg ved opstart og danske fejltekster på mobil

Ingen databaseændring.

- **Web, i prod (#462, PR #803):** adresser med ekstra led efter en kendt side (fx `/soeg/a/b` og `/person/1/x`) viser
  »Siden findes ikke« uden at hente slægtens data. Kontrolleret i prod: 0 datakald. Det lukker en af resterne fra PR #793.
- **Web, i prod (#444 §3, PR #805):** fejler hentningen af linjer, kilder, godser eller postmarkeringer én gang ved opstart,
  prøver siden igen efter 0,5 s. Før manglede de uden besked, til siden blev genindlæst. Kontrolleret i prod for kilder og
  godser ved at afvise ét kald i browseren.
- **Mobil (#397, PR #804):** redaktøren får en dansk besked, når databasen er optaget eller for langsom, i stedet for
  Postgres' engelske tekst. Ikke prøvet på telefon.
- Kendte rester: et ukendt person-id henter stadig modellen (#462); mobilens opstart mangler samme genforsøg, og læseren får
  ingen besked, hvis begge forsøg fejler (#444); webbens redaktion viser stadig den engelske tekst (#397).

## 2026-12-22 — Ukendte adresser, »Er vi i familie?« på mobil og test af »Fortryd«

Ingen databaseændring.

- **Web, i prod (#462, PR #793):** en adresse, der ikke findes, viser »Siden findes ikke« uden at hente slægtens data, så en
  robot, der opdigter adresser, ikke bruger datakvoten. Kontrolleret i prod: 0 datakald på `/x/y/z` og på en ukendt slægt.
  `/person`, `/besiddelse`, `/slaegt`, `/estate` og `/gods` uden id viste før forsiden og viser nu også »Siden findes ikke«.
- **Mobil (#444 §2, PR #791):** »Er vi i familie?« bruger samme tekster som web, når to personer ingen fælles ane har:
  »Ægtefæller«, de to linjer, som bogen ikke forbinder, eller »Aarbogen viser ingen forbindelse«. Ikke prøvet på telefon.
- **Test (#397, PR #790):** testen af OCR-rettelser kræver nu, at en fortrydelse genskaber alle fem datokolonner, også
  `date_certainty`. Den fandt ingen fejl.
- Kendt rest: ekstra led efter en kendt side (fx `/soeg/a/b`) og et ukendt person-id henter stadig modellen (#462).

## 2026-12-21 — Redaktion: skift en oplysnings sted fra personsiden (#775, web i prod)

PR #785. Ingen databaseændring: bruger den eksisterende `red_flyt_fakta_sted`.

- **Ny knap:** på personsiden i redaktionen (web og mobil) viser oplysninger som fødsel, dåb, død og begravelse »Sted: …« og
  »Skift sted«. En oplysning uden sted kan få et. Ingen kilde kræves (som i Steder-redaktionen), og hvert skift kan fortrydes.
- **Præcisering:** har oplysningen en stedpræcisering (fx »i slotskapellet«), henvises redaktøren til Steder-redaktionen, så
  præciseringen følger med.
- Mobilens stedsøgning viser overordnet sted og #id, så enslydende steder kan skelnes.
- Kendte rester: mobilen er ikke prøvet på telefon; mobilen advarer ikke, når målstedet har samme navneform med en præcisering.

## 2026-12-21 — Redaktionen kan oprette en forældrefamilie med kun én kendt forælder

Databaseændring: blokken `red-opret-foraeldrefamilie`, i prod 2026-12-21 (`docs/database-current-state.md` §102). Spec:
`docs/superpowers/specs/2026-12-20-red-opret-foraeldrefamilie-design.md`.

- **Ny redaktørfunktion `red_opret_foraeldrefamilie(p_foraelder)`:** opretter en familie af typen `union` med én
  partner og returnerer dens id. Barnet knyttes bagefter med `red_tilfoej_foraeldre_paastand`, og den anden forælder
  kan tilføjes senere med `red_tilfoej_partner`. Ændringen kan fortrydes som andre ændringssæt.
- Kun redaktionen kan kalde den (EXECUTE til `authenticated`, ingen anon-grant). `red_opret_union` er uændret og
  kræver stadig to parter. Ingen klient kalder funktionen endnu.
## 2026-12-21 — Bogens udsagn kan ikke længere slettes fra Redaktionen (#552, i prod)

Databaseændring: blokken `redaktion-etape1` (PR #782), `docs/database-current-state.md` §101. Anden del af etape 1.

- **Ændret med det samme:** bogens udsagn om en persons godser, embeder og begivenheder og om, at et gods hører under et andet, kan
  ikke slettes, hverken på web eller mobil. Ejerforhold, redaktionen selv har tilføjet, kan stadig slettes.
- **Klar til næste del på web:** databasen kan vise en posts historik i almindelige ord, genkende en handling, hvis svar gik tabt, og
  sige fra, når en anden har ændret et gods eller et sted imens. Det ses først, når PR 3 er på web.
- Kendt rest: et slettet navn kan stå tilbage i ændringsloggens gamle tekster om andre (#783).

## 2026-12-21 — Mobil: redaktøren ser også private personer i læseren

En redaktør kunne på mobilen åbne en person, men ikke personens forældre og aner, hvis de var markeret private. Læserens
indlæsning sorterede private personer fra i selve appen, også når databasen havde sendt dem. Nu viser læseren dem, som på
web og som besluttet 2026-11-13 (»Redaktionen ser alt«). Gæster og medlemmer får dem stadig ikke, for det afgør databasens
adgangsregler, og offline-kopien hentes fortsat som gæst. Kun mobil, ingen databaseændring.

## 2026-12-20 — Import af nye slægter kan nu fortrydes som helhed (7b L1b i prod)

Databaseændring: blokkene `import-rygrad-l1b` (PR #725) og `import-fortryd-l1b` (PR #732), `docs/database-current-state.md`
§100.

- **Rygraden for import af en ny slægt:** en import skrives i batches, godkendes og aktiveres som én helhed, og
  hver række, importen skriver, står på dens skriveliste.
- **Fortryd af en hel import** inden for 14 dage efter publicering: preview først, så fortrydelse i én transaktion.
  En fortrudt import kan genåbnes som en ny kørsel. Kortredaktørens spærring af importens steder ophører efter 14 dage.
- **Ændret med det samme:** »Slet helt« venter på en igangværende fortrydelse (afvises med `55P03` efter 5 s), og
  publicering springer en imports personer over, til importen er aktiveret. Uden importer er alt som før.
- Ingen import er kørt endnu. Afgørelser: `docs/decisions.md` 2026-12-20.

## 2026-12-20 — Redaktionen på web: kvittering, spørgsmål før sletning og advarsel før ugemt tekst går tabt (#552)

Redaktøren på web kan nu se, hvad »Gem« gjorde, bliver spurgt, før noget slettes, og mister ikke skrevet tekst ved et
uheld. Første del af etape 1 (`docs/superpowers/specs/2026-12-20-redaktion-etape1-tillid-design.md`); kun web, ingen
databaseændring. Mobil: følger i issue, spærringen kommer til mobilen med databasen i PR 2.

- **Kvittering i almindeligt dansk** efter hver skrivning (»Død rettet«). I øvetilstand står der, hvad der ville ske, og
  at intet er gemt, og formularen med det skrevne bliver stående. RPC-navn og JSON ligger kun foldet sammen under
  »Teknisk«. Båndet øverst hedder »Øvetilstand: intet bliver gemt« med knappen »Slå fra«.
- **Spørgsmål før sletning:** slet oplysning, fjern embede, gods, billede, barn eller part, permanent sletning af en
  person eller et billede, erstat billede, kassér kladde og skift af synlighed (person og historie) viser først, hvad det
  rammer. Fokus står på »Annullér«, og Escape annullerer. Hvor handlingen ikke kan gøres om (slet oplysning, slet
  relation, fjern samme person), står der »Kan endnu ikke fortrydes herfra«, ikke et løfte om historikken. Biografiers
  »Publicér« spørger kun, hvis der er ugemt tekst i posten. »Publicér valgte« og »Publicér hele udgaven« i Sammenlign
  udgaver spørger redaktøren og siger, hvor mange det gælder. »Fjern punkt« på kortet spørger også; er stedet et godssted, og
  har stedet intet overordnet sted med punkt, siger dialogen, at godser på stedet stadig kan blive vist ved sognets eller
  herredets punkt.
- **Bogens embeder og ejerforhold** har ingen fjern-knap i redaktionen. Rækken siger »Fra bogen« og »Bogens udsagn
  slettes ikke. Er det læst forkert, rettes det.« Kan kilden ikke kontrolleres, står det. Et forkert embede fra bogen
  kan derfor hverken slettes eller rettes på skærmen, før senere etaper. En ejer, der er tilføjet i redaktionen på godset,
  gemmes også som bogens udsagn og kan ikke fjernes fra personsiden; en fejl må gøres om i godsets ændringshistorik.
- **Advarsel før ugemt tekst går tabt:** et klik på en anden person, tilbage- eller frem-knappen og lukning af fanen
  spørger, om redaktøren vil blive eller forlade. »Bliv« lader adresse, person og tekst stå. Det gælder personsidens
  formularer, biografier, historier, billedfelter, familie, gods (også »Tilføj ejer« med en forvalgt person),
  våbenejere, kortredaktøren (punkt, navn, flytning), OCR-panelet og begrundelser i feed-styringen.
- **Logout lukker altid:** bliver redaktøren logget ud, eller skifter brugeren, i en anden fane, lukkes arbejdsbordet
  straks, også med ugemt tekst og åbne dialoger, for siden viser oplysninger om nulevende. Et svar, der kommer bagefter,
  åbner intet. »Opret person«, afvisning af flere kandidater og sammenlægning af steder fortsætter ikke i den næste
  brugers navn. Kun redaktørens eget »Log ud« spørger først.
- **Browserprøver (19, tre kørsler i træk):** `web/e2e/redaktion-tillid.spec.ts` og `web/e2e/router-historik.spec.ts`
  trykker rigtigt på tilbage og frem, også hurtigt to gange og efter genindlæsning. »Annullér« og Escape er prøvet med
  øvetilstand slået fra, så et udført kald ville kunne ses. De kører mod en mock, der registrerer og afviser enhver
  skrivning, så »intet skrevet« er et bevis. Alle data er opdigtede.
- **Kendte rester:** øvetilstand er stadig slået til ved hver indlæsning. »Fortryd« i kvitteringen og et nyt
  historikpanel kommer i PR 3. Spærringerne er kun håndhævet i webappen, ikke i databasen (PR 2); mobil og scripts kan
  stadig slette bogens udsagn. To redaktører, der retter samme sted eller gods samtidig, kan stadig overskrive
  hinanden; det kræver en versionsvagt i databasen. Skifter brugeren i en anden fane, mens et billede sendes eller
  erstattes, eller mens »Prøv oprydning igen« kører, kan resten stadig blive sendt i den næste brugers navn (PR 3).
  Svarer databasen aldrig, bliver en bekræftelsesdialog stående til genindlæsning (PR 3). Browserprøverne kører ikke mod en rigtig base, og ændringerne er
  endnu ikke prøvet i preview sammen med projektejeren.

## 2026-12-20 — Redaktionen lukker ved logout i en anden fane; »Sammenlign udgaver« viser bogens forbehold

Ingen ændring for læserne og ingen databaseændring.

- **Logout og brugerskift (PR #770, #763):** stod redaktionen åben i én fane, mens man loggede ud eller skiftede bruger
  i en anden, blev redaktørens data stående, også om levende. Nu lukker arbejdsbordet straks, og login-skærmen forklarer
  hvorfor. Ugemt tekst tabes (beslutning i `docs/decisions.md`). Fornyet login for samme bruger ændrer intet.
- **Data i hukommelsen:** datasættet bag »Sammenlign udgaver« og fold-prognosen ryddes ved logout, ved brugerskift, når
  redaktionen forlades, og efter et forsøg på fuld sletning.
- **Mobil:** personredaktøren og ændringshistorikken lukker ved logout og starter forfra ved brugerskift.
- **»Sammenlign udgaver« (PR #762, #476):** årstal vises med bogens forbehold (»ca.«, »efter«, »ung«) på web og mobil.
  Matchscore og fold-prognose er uændrede. Listen vises kun til redaktører, også når den ligger i hukommelsen.
- **Kendte rester:** er login udløbet, og er man offline ved »Log ud«, kan en genindlæsning logge ind igen. Fejler
  rolleopslaget ved login, netop som en anden logger ind i en anden fane, kan den anden blive logget ud. En person, der
  slettes helt, mens »Sammenlign udgaver« åbnes, kan stå på skærmen, til siden åbnes igen. Mobilens oversigt kan nå at
  tegne én gang med den forrige brugers konflikter. Ikke prøvet med rigtige faner og rigtigt login.

## 2026-12-20 — »Er vi i familie?« kender ægtefæller og forskellige linjer; forsidens datafil og låsetesten rettet

Ingen databaseændring.

- **»Er vi i familie?« (web, PR #768, #444):** har to personer ingen fælles ane, siger siden nu, hvis de er ægtefæller,
  eller hvilken linje de hver især hører til, og at Aarbogen ikke viser, hvordan linjerne hænger sammen. Ellers er
  teksten som før. Regel: `ingenForbindelseTekst` i `packages/core/src/slaegtskab.ts`; beslutning i `docs/decisions.md`.
- **Forsidens datafil (PR #766, #462):** `/api/forside-data?x=…` gav et nyt byg (målt 9,5 s på preview) for hver ny
  query, fordi Vercels cache-nøgle omfatter den. Kald med query får nu en 308 til adressen uden query før byg og
  databasekald (0,2 s). Prøvet i prod.
- **Låsetesten i writer-jobbet (PR #769, #752):** fejlede tilfældigt, fordi `pg_stat_activity` fryses ved første opslag
  i en åben transaktion. Øjebliksbilledet ryddes nu før hvert opslag; en bevidst forsinkelse i testen er regressionsværn.
- **Kendte rester:** mobilens »Er vi i familie?« har stadig den gamle tekst (#444). Den holstenske linje er stadig ikke
  koblet til de øvrige linjer i data.

## 2026-12-20 — Livsrejse-kortet i fuld skærm på mobil; minikort starter på landsdelsniveau

Kortene på person- og godssiderne starter nu højst på landsdelsniveau (zoom 7 frem for 10,5), så man kan se, hvor i
landet et sted ligger, også når der kun er ét punkt. Web og mobil; ingen databaseændring. Spec:
`docs/superpowers/specs/2026-12-20-livsrejse-fuldskaerm-og-startzoom-design.md`.

- **Mobil, personsiden:** et tryk på »Livsrejse«-kortet (mærket »⤢ Forstør«) åbner kortet i fuld skærm med knib-zoom,
  træk, +/− og grupper af nære steder. Tryk på et sted viser stedets begivenheder som før; laget lukkes med ✕ eller
  Androids tilbage. Minikortet selv er stadig låst, så siden ruller som før.
- **Web:** det forstørrede kort (person- og godsside) åbner også på landsdelsniveau; man kan zoome ind derfra.
- **Skygger** under usikre steder vises først fra zoom 10, så minikortet viser dem ikke længere; i fuld skærm kommer de
  frem ved indzoom (projektejeren 20/12).
- **Kendte rester:** Android ikke telefontestet.

## 2026-12-20 — Hele CI lokalt, `/ship-issue` og `/phone-build` (PR #751)

Ingen ændring for læserne. Udviklingsværktøj.

- **`tools/ci-lokalt/ci_lokalt.py`** kører alle jobs fra `.github/workflows/ci.yml` lokalt, hvert i sin egen kopi af
  grenen og med egen engangs-PostgreSQL-klynge (libc i `template0` som CI's container). `--typecheck` kører kun
  typetjekkene og afviser en `node_modules`, der ikke passer til låsefilen. Kun én fuld kørsel ad gangen på maskinen;
  et rødt job under overbelastning mærkes `OVERBELASTET` (kun tidsfejl → lad GitHub-CI afgøre, hæv aldrig en frist).
- **`/ship-issue <N>`** fører et issue til en merge-klar draft-PR: worktree fra `origin/main`, plan og fejlende tests
  først, lokal CI grøn, to uafhængige reviews (korrekthed via Codex, privatliv/GDPR via Opus), højst tre runder.
  Merger, deployer og skriver aldrig i prod uden ja. Prøvet på #476 (PR #762).
- **`/phone-build`** tjekker gren, `mobile/.env` (uden at åbne den), iPhone, udviklerdiskbillede og certifikat; selve
  bygget kører projektejeren med sit eget script.
- **`.githooks/pre-push`** (typetjek før push) er et forslag; slås til med `git config core.hooksPath .githooks`.
- **Kendt rest:** writer-jobbets låsetest fejler tilfældigt; rettet samme dag i PR #769 (#752).

## 2026-12-20 — Dataaudit runde 3: Detlefs biografi er hel, og Henning Pogwischs dødsår står i begge udgaver

- Biografien af Detlef til Lammershagen (person 6) stoppede midt i ægteskabet. Resten af bogens post er føjet til.
- Henning Pogwisch (1526) har nu også 1939-udgavens eget »† 1660«.
- **Databasen:** en biografi med hændelser må forlænges, men det, der allerede står, kan stadig ikke ændres (blokken
  `biografi-forlaengelse`; beslutning i `docs/decisions.md` 2026-12-20). Redaktionsfladen viser stadig teksten som låst.

## 2026-12-20 — Mobil: Expo 56 → 58

- Expo SDK 58, React Native 0.88 og React 19.3. `npm audit` går fra 7 høje sårbarheder til 0.
- **Offline-kopien:** filskrivning er blevet asynkron i SDK 58; koden venter nu på den, og testens mock fejler, hvis det glemmes.
- **Slægtens træ:** »Senest set« noteres nu på hændelsen `removed`, fordi `beforeRemove` er fjernet. Dækket af en navigationstest.
- `react-native-svg` holdes på 15.15.4, til årbogsfotoets tone er set efter på en telefon. Testbiblioteket holdes på 13.3.3.
- Intet er afprøvet på en telefon endnu; tjeklisten står i PR'en.

## 2026-12-20 — Vite 6 og vitest 4 lukker de kritiske sårbarheder i udviklingsværktøjerne

Ingen ændring for læserne. `npm audit` på låsefilen: 3 → 0 kritiske pakker; 7 høje er tilbage.

- `vite` 5.4.21 → 6.4.6, `vitest` 3.2.7 → 4.1.12 i alle workspaces og `zod` 4.4.3 → 4.6.7 (bruges af web's kodetjek).
  React, Expo og mobilens byggeværktøj er urørt.
- npm 10 går ned (`edgesOut`), når den skal beregne låsefilen for vitest 4. Den er derfor beregnet med
  `npx npm@11 install --package-lock-only`; `npm ci` med npm 10 virker uændret.
- **Kendt rest til næste Expo-løft:** `decode-uri-component`, `image-size` og Expo-værktøjets `zod`. En målrettet
  opdatering af `@expo/metro` gav to kopier af metro og fjernede ikke `image-size`. Løftet skal ske senest før
  mobilappen udgives, fordi `decode-uri-component` indgår i appens håndtering af links.

## 2026-12-20 — Ejerforhold kun med kilde; personsiden henviser til godset (PR #758, #749)

En ejer kan nu kun tilføjes med kilde og bogens ord, på godsets side. Web og mobil; ingen databaseændring.

- **Personsiden** (kun redaktion): »+ Tilføj gods (med kilde)« gemmer intet selv, men åbner godsets side med personen
  valgt i »Tilføj ejer«. Godser markeret »Ikke et gods« vises ikke i vælgeren.
- **Godssiden** viser ejerne (navn, år, #id, rolle, periode, udgave) i begge apps. Mobilen får »Tilføj ejer« og, når
  man kommer fra en person, knappen »+ Tilføj <navn> som ejer« (ingen automatisk åbning). Web får feltnavne, som
  skærmlæsere kan skelne.
- **Skrivelaget** i begge apps afviser godsrelationer uden kilde; hverv er uændret.
- **Kendte rester:** databasen tager stadig imod en kildeløs ejer ved direkte kald uden om appen; sletning af et
  ejerforhold efterlader intet spor i godsets historik (#756); mobilflowet er ikke prøvet på en iPhone.

## 2026-12-20 — Dataaudit runde 2: ægtefællerne har fået deres oplysninger

Kørt i prod (`docs/database-current-state.md` §98).

- Joachim von Brockdorff, Anna von Rantzau og Henning Pogwisch har nu selv de døds- og begravelsesoplysninger, som
  første runde fjernede fra deres ægtefæller. Udgavernes uenighed om Joachims dødsår (ca. 1620 mod o. 1625) er med.
- 948 vises ikke længere som død 1746: det år forlod hun et embede som hofdame.
- To titler er uden linjeskift, et forkert vielsessted er fjernet, og et forkert kildecitat er rettet.

## 2026-12-20 — Byejendom og ejerforhold med kilde (PR #750)

Palæer og byhuse får deres egen art, »Byejendom«, i stedet for at blive skjult som »Ikke et gods«, og redaktionen kan
tilføje en ejer med kilde og bogens ord. Databasedelen kom i prod før merge (`docs/database-current-state.md` §97);
beslutning: `docs/decisions.md` 2026-12-20.

- **Byejendom** er synlig for læserne som en gård og kan høre under et grevskab, baroni eller stamhus.
- **»Tilføj ejer«** på godsets side i web-redaktionen: person (med #id og markering af nulevende/private), rolle,
  periode, kilde, trykt side og bogens ordlyd. Ét ændringssæt pr. ejer, som kan fortrydes. Mobilen følger i #749.
- **Data i prod (20/12):** huset i Amaliegade, Det Reventlowske Palæ og det Blomeske Frihus er byejendomme; palæet
  hører under Grevskabet Reventlow 1685–1776; palæet har fået fire ejere efter 2018-20-udgaven (1708, 1738, 1759 og
  1775–1776). Samme dag blev »Grevskabet Sandberg« lagt sammen med Grevskabet Reventlow, og grevskabets kortnål står
  nu på Sandbjerg.

## 2026-12-20 — Uenige vielses- og skilsmissedatoer får en note

Er de to udgaver uenige om, hvornår et par blev gift eller skilt, står den anden udgaves dato nu under ægteskabet:
»DAA 1939 skriver: ⚭ 24. okt. 1708«. Før vandt én dato uden besked. Web og mobil; ingen databaseændring. Fundet af
dataauditten (seks par: 237, 282, 294, 306, 407 og 526).

- Den mest præcise dato vises stadig; er to lige præcise, vinder nyeste udgave.
- Et år og en dag i samme år er ikke uenige, og »ca.« tillader to års afstand.
- Kan datoens udgave ikke afgøres, skrives ingen note. Er stedet også uenigt, står begge dele i samme note.

## 2026-12-20 — Vielsessted på personsiden, flere oplysninger i mobilredaktionen og »Ret læsefejl«

Tre mindre opgaver og et værktøj. Ingen databaseændring.

- **Vielsessted (#737, PR #745), web og mobil:** under »Gift med« står stedet ved vielsens dato. Er to udgaver uenige,
  vises den nyestes sted og en note om den andens. Beslutning: `docs/decisions.md` 2026-12-20.
- **Mobilredaktionen (#558, PR #743)** viser, tilføjer og retter nu ordener, dødsårsag, klosterindgang, tilnavn og
  adling, som web har gjort siden #565. En ny orden lægges ved siden af de andre. Et tømt datofelt beholder den gamle
  dato, og det står under feltet.
- **»Ret læsefejl« (#397, PR #744), kun web:** formularen lukker først, når rettelsen er gemt, så teksten ikke går tabt
  ved en afvisning. Den lukker ved personskift, og en ændret tekst kræver en ny bekræftelse af en ulæselig dato.
- **`tools/worktree/` (PR #742):** `worktree-up` opretter en arbejdsmappe fra `origin/main` og melder manglende
  env-filer. `worktree-down` viser, hvad der slettes, og sletter kun, når grenens navn tastes i en terminal.
- **Kendte rester:** mobildelene er ikke meldt afprøvet på telefon. En dato på en oplysning kan rettes, men ikke fjernes, hverken på web
  eller mobil.

## 2026-12-20 — Dataaudit og ti rettelser

Ny skrivebeskyttet kvalitetskontrol af hele basen, som køres efter hver import (`tools/dataaudit/README.md`): 59
kontroller, heraf 24 pålidelige med en plantet fejl i testen. Første kørsel gav 82 fund. Ti klare fejl er rettet i prod
(`docs/database-current-state.md` §96), bl.a. et barn i forkert ægteskab, en person, der stod to gange, og fire
oplysninger, som tilhørte ægtefællen. Rapport: `docs/reviews/2026-12-20-dataaudit.md`.

## 2026-12-19 — Slægtens kort: filtrene på kortet og fuld skærm (#652, PR #728)

Vælgerne over slægtens kort (linje, periode, lag) ligger nu inde på kortet som tre knapper, der folder ud og lukker
igen, og kortet kan vises i fuld skærm. Kun web; ingen databaseændring. Mobilen havde allerede filtrene som knapper.

- **Knapperne** viser det valgte: »Hele slægten«/linjenavn, »Periode«/»1700–1750«, »Lag«/»Lag · 4 af 5«; ✕ fjerner
  linje- eller periodefilter (periode-✕ slår også »uden årstal« til igen). Én vælger åben ad gangen; Escape eller et
  tryk udenfor lukker, og fokus vender tilbage til knappen. Et tryk på kortet med åben vælger lukker kun vælgeren.
- **Tomt filterresultat** beholder kortet og knapperne; teksten står inde på kortet.
- **Fuld skærm** på slægtens kort og i kortets lysboks; filtre, stedboks og forklaring følger med. iPhone bruger
  kortbibliotekets CSS-fuldskærm.
- **Titelskiltet** står nederst til venstre, og kompasset under zoomknapperne, når kortet har filtre. Filtrene nulstilles
  ved skift af slægt.
- **Kendte rester:** skærmlæser-mønster på udfoldningerne; stedboksen lukker ved iPad-rotation; kortindstillinger: #733.

## 2026-12-19 — Mobilappen starter fra en lokal kopi af gæstedata

Mobilappen gemmer nu en kopi af det, en gæst kan se (kun afdøde), og viser den straks ved næste start. Friske data
hentes i baggrunden og lægges stille ind; levende personer kommer, når hentningen er færdig. Kun mobil; ingen
databaseændring, intet nyt i web. Beslutning: `docs/decisions.md` 2026-12-19.

- **Forsiden** blandes på ny fra kopien og beholder de kort, læseren ser, når de friske data kommer, så længe de
  stadig gælder.
- **Banner** »Viser data fra 3. marts · kunne ikke hente nyt« med »Prøv igen«, når nettet svigter.
- **Dit stamtræ** viser »Henter dit træ …«, når »Dig« er en levende person, der ikke står i kopien.
- **Oprydning:** kopien slettes, så snart noget i den ikke længere er offentligt, og udløber efter 30 dage.

## 2026-12-19 — Uenighed om sted mellem udgaver (#731)

Skrev to udgaver samme dato, men hver sit sted, udelod personsiden stedet, og kortet viste begge. Nu står den valgte
udgaves sted på linjen med en note under: »DAA 1939 har samme dato, men angiver stedet: …«. Kortet og livsrejsen viser kun
nyeste udgaves sted. Web og mobil; ingen databaseændring.

- **Også udgaver, der kun nævner et sted,** uden dato, sammenlignes nu. Før var de usynlige, når en anden udgave havde en dato.
- **Målt på gæsternes data 19/12:** 1.410 personpunkter bliver til 1.133. De 277, der udgår, er præcis dem, en uafhængig
  optælling forventede; de fleste lå oven i nyeste udgaves punkt. Ingen begivenhed har mistet sit årstal.
- **Vielser:** er udgaverne uenige om vielsesstedet (40 par), ses den ældre udgaves sted ikke længere nogen steder, for
  personsiden viser kun vielsens dato. (Ændret 20/12 med #737: personsiden viser nu begge.)
- **Kendte rester:** seks begivenheder er ude af kortet, fordi nyeste udgaves sted intet punkt har. Steder med to
  stavemåder giver en note, indtil de lægges sammen; listen er i `docs/reviews/2026-12-19-dobbelte-steder.md`.

## 2026-12-19 — Kortet viser usikre steder med hult segl og blødt slør (#627, PR #720)

Før så »født i København« ud som en fødsel på Rådhuspladsen, og et gods i sognets punkt så lige så præcist ud som en
kirke. Nu viser web-kortene og begge mobilkort usikkerheden. Ingen databaseændring; i prod kun web.

- **Hvem er usikre:** områder (bydel, by, sogn, herred, amt) får altid hult segl og slør, også med sikkert punkt
  (»et sted i byen«). Lånte punkter og egne omtrentlige punkter uden Wikidata-ID får slør. Sikre godser, kirker og
  steder uden type står skarpt.
- **Sløret** er bordeaux og blødt under seglet og følger skærmen, ikke landskabet: 80 px ved zoom 13, voksende til
  120 px ved zoom 17, tydelighed 0,25, fra zoom 10. Klyngerne opløses efter zoom 11 med 30 px radius (før 14/50).
  Værdierne valgte projektejeren med midlertidige skydere på preview 18.–19/12; skyderne er fjernet, men ligger i
  git-historikken.
- **Forklaringen** hedder »Hult punkt = omtrentlig placering · skygge = et sted i området«.
- **Kendte rester:** værdierne er ikke prøvet på telefon (mobil er dev-only); fem byer uden type får ikke
  områdereglen (rettes i Steder-redaktionen); brugerindstillinger for klynger og usikkerhed: #733.

## 2026-12-15 — Far/Mor over fokus i mobilens Generationer (#715, PR #717)

Generationer viste kun fædrelinjen over fokuspersonen. Nu skifter et vandret stryg på rækken lige over fokus mellem
far og mor, og hele kolonnen over følger den valgte forælder. Kun mobil og et additivt indeks i den delte kerne;
ingen databaseændring, intet nyt i web. Bygger på PR #716; telefontestet på iPhone 15/12.

- **Forælderrækken** bladrer mellem far, mor og ekstra sider, når udgaverne er uenige, med prikker, position
  (»Mor, Else Brun, 3 af 3«) og VoiceOver-handlinger. Kortet har samme linjer som søskendekortene, »FAR«/»MOR«
  står lige over det, og det falmer til 45 % i ro og træder frem under stryget.
- **Valget huskes** pr. træ ved visningsskift og Familie/Slægtled, og glemmes ved søgning, link, »Vis i stamtræ«
  og koldstart.
- **Vejbeskrivelsen og den røde streg** kan gå gennem mor: »▸ Vælg mor · …« peger mod, hvor forælderen står, og
  stregen stiples over usikre kanter, også ved skiftet. Vejbeskrivelsen står nu i båndet under træet i stedet for
  som pille mellem rækkerne.
- **Fokus står lavere** efter en fast regel, så der er plads til forælderrækken.

## 2026-12-12 — Redaktøren kan rette og fjerne en navneforms detalje i databasen (#602 opgave 13, PR #708)

Databasen kan nu huske, at en redaktør har rettet eller fjernet en detalje som »Kor« på en navneform, og den rettelse
holder mod import og sammenlægning. Prod-blok `steder-navneform-detalje` (`docs/database-current-state.md` §95).
Læserne ser intet nyt, før knapperne »Ret« og »Fjern« kommer i opgave 13's web-PR; første brug er at ensrette
Slesvig- og Selent-parrene fra fase 4.

- Rettelsen gælder alle begivenheder på navneformen og er offentlig stedtekst, ligesom stednavnet.
- Fortryd kan ikke fjerne en rettelse, hvis der er en nyere ændring på formen, uden force.

## 2026-12-12 — Tegn og lag på mobilens kort (#688)

Mobilens kort viste ens prikker og talte som før webbens ændring. Nu følger det webbens tegn og lag (#652, PR #689).
Kun mobil og delt kode; ingen databaseændring. Telefontest afventer.

- **Samme tælling som web:** mobilen tæller fra kernen; samme begivenhed fra to udgaver tælles én gang, og »uden
  årstal« tælles pr. person.
- **Det store kort:** segl pr. sted, grå steder, små tegn for steder med flere slags og summer på klyngerne.
- **»Lag«-pille** med ark, tal og forklaring afløser pillerne Besiddelser/Personer. Forklaringen på kortet følger
  arkets højde.
- **Lister:** rækkerne viser personer og godser som seglet; i fokus på en person står der ingen tal, og den tomme tekst
  skelner mellem skjulte lag og skjulte filtre.
- **Minikortet** på person- og godssider viser segl uden tal.
- **Livsrejsen:** trykket på et segl viser alle stedets begivenheder, også dem under en fælles koordinat.
- **Delt kernefunktion** `kortStedEgenskaber` bruges nu også af web (ingen synlig ændring på web).

## 2026-12-12 — De 328 godkendte stedafgørelser er ført ind i prod (#602 fase 4, PR #698)

Stednavnelisten er ryddet op efter projektejerens afgørelser fra fase 2: dubletter er lagt sammen, navne er rettet,
nye forældresteder er oprettet, og 53 begivenheder viser nu bogens detalje ved stedet i Livsrejse og på kortet (fx
»Slesvig Domkirke (Kor)«). Ingen DDL (`docs/database-current-state.md` §94).

- Kørt i én transaktion med før-billede, facit fra generalprøven, efterkontrol og GDPR/anon-kontrol; kan fortrydes helt
  eller afgørelse for afgørelse fra kørslens kvittering.
- Generalprøven afslørede, at prod skriver tal med færre cifre end en lokal kopi; blokken skal låse indstillingen selv
  (#699).

## 2026-12-11 — Steder kan få navneformer og en detalje pr. begivenhed (#602, PR #693)

Fase 3, del 1 af stednavne-oprydningen: databasen kan nu huske, hvilken navneform bogen brugte for et sted, og en
detalje som »koret« eller »Det Kielmannseckske Gravkapel«, når kapellet lægges sammen med kirken (»kirken er stedet«).
Prod-blok `steder-navneform` (`docs/database-current-state.md` §93). Tabellerne er tomme; intet ændrer sig for
læserne, før fase 4 fører de 328 godkendte afgørelser ind, og visningen i Livsrejse og på kortet kommer med PR 2.

- Omdøb, sammenlægning og flytning af fakta mellem steder går gennem én strukturlås og kan fortrydes; en sammenlægning
  bevarer hver kildes detalje.
- Personsletning sletter også personens koblinger til navneformer; navneformerne bliver ved stedet.
- Detaljer ved levende og private personers fakta vises ikke for gæster og medlemmer.
- Opfølgere: fri redaktørdetalje pr. faktum (#695), langsom fortryd af meget store ændringer (#694), sted i
  faktumlinjen (#687).

## 2026-12-10 — Tegn og lag på Slægtens kort (#652, PR #689)

Slægtens kort viste ens bordeaux prikker, så man ikke kunne se, hvad der skete hvor, og samme begivenhed fra to udgaver
blev talt to gange. Kort spor 4, del 1 (design `docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md`).
Kun web; mobilen følger i #688. Ingen databaseændring.

- **Segl pr. sted:** ✱ fødsel/dåb, ⚭ vielse, † død, † over gravhøj for begravelse/bisættelse, gods som prik med
  guldvimpel. Tallet er antal personer + godser; steder med flere slags får et samlet segl med små tegn, og klynger viser
  summen. Usikre steder er hule, steder uden årstal i den valgte periode grå.
- **Lagvælger** ved periodevælgeren med begivenhedstal pr. slags; slukkede chips beholder deres tal. Overskriften tæller
  steder, og »Vis også dem uden årstal« tæller personer + godser på de grå steder.
- **Boks ved klik** med stedets personer (år og tegn) og godser som links; ét sted med én person eller ét gods åbner
  direkte. Gælder også godslisten, når flere godser deler sted.
- **Dubletter:** samme person, slags og sted fra to udgaver tæller én gang (`samlKortSteder` i `@daa/core`).
- **Linjefiltret** viser nu kun vielser, hvor en af parterne hører til linjen.
- Minikort og det forstørrede kort viser ingen tal og ingen boks. Seglene ligger i `@daa/map-style/tegn`, som ikke
  trækker grundkortet ind i startbundtet.

## 2026-12-09 — Steder viser, hvem stedet handler om, og hvad bogen skriver (#602, PR #683)

Første skridt i oprydningen af de snavsede stednavne (»ved Slesvig By«, »Adelgade s.st.«, »Kiel, 86 Aar«). Før kunne
redaktøren placere et sted på kortet uden at se, hvem det handlede om.

- **»Brugt af«** i Redaktion → Steder viser stedets fakta med person-link, faktatype og dato, mærkerne »levende« og
  »tilbagetrukket«, og »Vis tekst« med bogens citat eller et biografiuddrag, hvor stednavnet er fremhævet. Vielser viser
  parret. Godser viser ejere og underordnede steder.
- **Filteret »Kun mistænkelige navne«** viser steder, hvis navn ligner fejl (præposition forrest, tal, forkortelse, »s.st.« m.fl.), med
  årsagen pr. række.
- **Database:** ny læsefunktion `red_sted_brug` kun for redaktionen; ingen data ændret (database-current-state §92).
- Mobil følger i #664.

## 2026-12-07 — Mobilfeedets billeder får årbogsfotoets tone (#665, PR #677)

Webfeedets billeder blev vist som trykte årbogsfotos i #666. Nu gør mobilappens feed det samme.

- **Mobilens billedstribe** viser alle billeder i årbogstonen. Lightboxen viser originalfarverne, som på web. Mobilen har
  intet trykkorn, fordi telefonens SVG-filtre ikke kan lave det.
- **Udviklerskærm** (`/dev/aarbogsfoto`, kun i udviklerbygninger): original, telefonens filter og webfacit side om side.
  Målt i iPhone-simulatoren afviger maleriet 1,8 trin i gennemsnit fra webfacit (skala 0–255). Afprøvet med prod-data på
  en rigtig iPhone; Android er ikke afprøvet på en enhed endnu.
- **Rettet under afprøvningen:** billederne sad i en for smal ramme med beige kant, fordi filtret ikke blev tegnet om,
  når rammen fik billedets bredde.
- **Versionsreserve:** tonens tal passer kun til react-native-svg 15.15.4. Med en anden version viser appen
  originalbillederne, og en test fejler, indtil tonen er afprøvet på telefonerne.

## 2026-12-07 — Uploadede billeder med gennemsigtig baggrund beholder den (#670)

Et våbenskjold i PNG mistede sin gennemsigtige baggrund ved upload i redaktionen: alle tre størrelser blev gemt som JPEG,
som ikke kan være gennemsigtig, så hjørnerne blev fyldt ud.

- **Web og mobil:** billeder fra PNG, WebP og GIF gemmes nu som WebP (gennemsigtig og stadig lille); fotos og HEIC
  forbliver JPEG. Lagerstiens filendelse følger formatet. En browser, der ikke kan lave WebP, gemmer PNG.
- **Ingen databaseændring:** `mime_type` er fri tekst, og lagerspanden har ingen typeliste.
- Slægtens våben er uploadet igen som WebP (media 220, gennemsigtigt; den lille størrelse 25 KB mod 37 KB før).
  Allerede uploadede billeder ændres ikke af sig selv.

## 2026-12-07 — Slægtens og linjernes våben indstilles i redaktionen (#660, #662, #663)

Siden gættede før på slægtens våben: Våben-siden tog databasens første våben (den lensgrevelige linjes), og forsiden og
de små brune mærker brugte faste filer i koden. Nu bestemmer en kobling i databasen det.

- **Data (#660, i prod 7/12, `database-current-state.md` §90):** højst ét våben pr. slægt og pr. linje og højst ét mærke pr. våben. Slægten Reventlow har fået sin egen
  våbenpost uden blasonering; projektejeren lægger farvebillede og mærke på i redaktionen.
- **Redaktion (#662):** våbensiden har »Våben for« med slægten og linjerne (navn + kode), og et våbens billede kan
  sættes som mærke. Mobil-redaktion følger i #661.
- **Visning (web og mobil, #663):** forsiden viser slægtens farvetegning, slægtsbjælken, registret og personsiden det brune
  mærke, og Våben-siden har slægtens våben øverst, så »Linjernes våben«, »Øvrige gengivelser« og bogens galleri. Uden
  kobling vises monogrammet. Billedfilerne fra #654 og #657 er fjernet.
- **Ét billede er nok (web):** de små mærker tegnes gennem årbogsfiltret fra #666 (brun tone, uden korn), så ét
  farvebillede kan være både våben og mærke. Har et våben kun sit mærke, viser Våben-siden og præsenslisten det i
  farver. Mobilen viser mærket i farver, til filtret kommer dér (#665).

## 2026-12-07 — Kortets periodefilter på web og mobil (#653, #656, #658)

Alle kortpunkter har nu årstal, og kortet kan vises for en periode. Resten af kortets spor 4 (bl.a. lagvælgeren) er i #652.

- **Årstal på punkterne (`@daa/core`):** fødsel og død fra personens livsdatoer; dåb, begravelse, bisættelse og vielse
  fra den valgte påstands dato (»s.å.« opløses mod fødsel eller død, ellers intet år). Godser får ét spænd pr. synligt
  ejerskab ud fra ejerperioden; ukendt start/slutning bliver ejerens fødsels-/dødsår, ingen periode ejerens levetid
  (omtrentlig). Personsiden opløser nu også »bisat … s.å.«.
- **Web, Slægtens kort (#656):** periodevælger med fra/til i årtier, århundreder og »Hele perioden«. Punkter uden årstal
  tegnes dæmpet og kan slås fra; svæveteksten siger »uden årstal« eller »periode omtrentlig«.
- **Mobil (#658):** pillen »Periode ▾« med et periodeark, dæmpede steder på kortet og samme etiketter i stedets ark.
  Søgningen følger perioden.
- **Ventetid** (målt som gæst mod prod): kortet er 0,4–0,9 s længere om at tegne; intet opslag over 0,63 s
  (loftet er 3 s). Appens opstart er uændret.

## 2026-12-07 — Feedets billeder vises som trykte årbogsfotos (#666)

Billederne i webforsidens feed vises nu i én samlet tone, som et trykt foto i årbogen: mørk blæk mod papiret med et
strejf af sepia og et let trykkorn. Det gælder alle slags billeder, også våben. Klikker man på et billede, vises
originalen i fuld størrelse og farve. Personside, våbenside og biografiens billeder er uændrede. Mobilappen følger
senere (#665).

Tonen er fundet i et nyt billedlaboratorium (`labs/historisk-billede`, gren `feat/billedlab-historisk`, ikke i main),
hvor ti metoder til historisk billedgengivelse kan sammenlignes på adelsårbogens egne billeder i temaets farver.

## 2026-12-07 — Kortredaktøren: placér steder og godser på kortet (#602 del A)

Redaktører kan nu selv sætte, flytte og fjerne punkter for steder og godser under Redaktion → Steder (PR #667;
databasedelen i prod som §91).

- **Arbejdsliste og kort på én side:** filtrene Mangler på kortet, Lånt punkt, Omtrentlige og Alle; klik på kortet,
  træk nålen eller indsæt en koordinat; præcis eller omtrentlig.
- **Proveniens bevares:** et punkt bliver kun redaktørens, når det flyttes; ændres kun præcis/omtrentlig, beholder et
  Wikidata-punkt sin kilde. Et forkert Wikidata-ID kan fjernes.
- **Godser uden godssted** får et nyt godssted ved første placering; alt kan fortrydes fra historikken på siden.
- **Slettevagt:** et sted, som andre poster stadig henviser til, kan ikke slettes (heller ikke ved fortryd).
- **Kendte rester:** kortet zoomer ud efter Gem; et forkert Wikidata-ID på et sted uden punkt kan ikke fjernes;
  steder fra en 7b-import er låst, indtil 7b registrerer importvinduet lukket. Mobil følger i #664; del B
  (sammenlægning af steder) i næste PR.

## 2026-12-05/06 — Mobilappens nye navigation og kort (fase 2-6)

Mobilappen har fået ny opbygning efter designet fra 4/12. Kun mobilappen er ændret; web får de voksende træer på kortet.

- **Fem faner (#636):** Hjem (borg) · Slægterne (skjold) · Dit stamtræ · Kort · Søg. Slægterne åbner altid et ark
  nedefra; slægtens side samler stamtræ, kort, besiddelser, våben og om slægten. Adresserne er de samme som på web, og
  de gamle sender videre. Topbjælke på alle faner; Min side ligger i venstremenuen.
- **Forsiden (#637, #645):** DAA's hoved, der folder sig sammen til topbjælken, Dine slægter og strømmen af kort.
  Dagens blad er fjernet igen 6/12 efter projektejerens ønske.
- **Dit stamtræ (#638):** starter i dig eller din forfar; »Er vi i familie med …?« tegner stien ind i træet.
- **Kortet (#640, #641, #642):** skovens træer vokser med zoom (også web). Kortet fylder skærmen med et ark i tre
  højder: tryk på et sted viser alle personer og ejere der, »I nærheden« med afstand og retning, »Min placering« og
  »Vis vej« til Apple eller Google Maps. Søgning efter personer, steder og godser og piller for linje, besiddelser og
  personer. Placeringen bruges kun på telefonen.

## 2026-12-06 — Forsidens søgning står i en rosenbrun boks (#647)

Titel og søgning øverst på webforsiden står nu i en boks i en dæmpet rosenbrun med tynd bordeaux-kant, så søgningen
skiller sig ud fra slægtsregistret og feedet. Farven er foreløbig.

## 2026-12-06 — Uendelig rulning og murværk på webforsiden

På hovedsiden og slægtens forside kommer der automatisk op til 12 nye blade nær bunden. Bladene står i op til to spalter, og nye blade lægges i den korteste
spalte, så der er ens afstand mellem bladene i hver spalte. Med »Vis flere blade« kan man også hente næste uddeling
fra tastaturet og fortsætte fra det første nye blad.

## 2026-12-04 — Importen kan skrive en ny slægts struktur, personas, overskrifter og placering (7b L1a, DDL)

Databasen har nu fire nye skrivefunktioner, så en import kan oprette en helt ny slægt: slægtens linjer, en persona til
hver post, bogens overskrifter og hver posts plads i stamtavlen. De virker kun under en aktiv import og kun på importens
egne rækker, så de ikke kan bruges til at ændre eksisterende data. Der er også et nyt vokabular for slægtsindledninger og
syv nye slags oplysninger, som fortolkningen må foreslå (bl.a. fødenavn). Intet ændrer sig for læserne. Walstorp og
Muggele importeres først på en kopi. Se `docs/database-current-state.md` §89.

## 2026-12-04 — Stederne får koordinater fra Wikidata (kort spor 2, data)

387 steder har nu en koordinat, og 254 godser peger på deres herregård (godssted). De fleste koordinater kommer fra
Wikidata. 278 er sikre: stedet selv, med Wikidata-ID. 107 er omtrentlige. Af dem er 39 stedet selv med et groft punkt,
og 68 har lånt punktet fra et større sted, fx en kirke ved kirkebyen eller et gods ved landsbyen. De lånte står uden
Wikidata-ID, og hvor punktet kommer fra, står i ændringssættet. Projektejeren gennemgik to stikprøver og et valgark og
placerede selv tre steder. Hvert sted har sit eget ændringssæt, og alt kan fortrydes. Kortet viser det først, når
genlandingen af kort spor 2 er merget. Se `docs/database-current-state.md` §88.

## 2026-12-04 — Kortet forberedes til stedernes koordinater fra Wikidata (kort spor 2, DDL)

Databasen kan nu gemme, hvor et steds koordinat kommer fra (Wikidata, redaktør, TNG eller ukendt), om placeringen er
sikker eller omtrentlig, og hvilket sted et gods' herregård er (`estate.godssted_id`, mens `sted_id` forbliver
sognet). Stedtyper (by, sogn, gods, kirke, bygning …) er nu et lukket vokabular. Intet ændrer sig for læserne endnu:
koordinaterne skrives først, når projektejeren har gennemgået stikprøven og valgarket, og kortets nye visning (hule
punkter for omtrentlige placeringer, fast forklaring under kortet, »Koordinater: Wikidata«) kommer med samme PR
bagefter. Se `docs/database-current-state.md` §87.

## 2026-12-03 — Gæstegennemgangens småting: søgning med årstal, slægtskabsord, embeder i rækkefølge (#444 m.fl.)

En række små rettelser fra gæstegennemgangen (#444) og de samlede tjeklister, alle uden databaseændringer:

- **Søgning med årstal (#595):** »reventlow 1748« finder dem, der er født eller døde i 1748; usikre datoer tæller i
  hele deres bredde. Søgefelterne nævner nu årstal, og et tomt resultat siger til gæster, at nulevende ikke vises (#596).
- **Slægtskabsord efter en vedtagen konvention (#616, #617; `docs/decisions.md` 2026-12-03):** hvert trin i »Er vi i
  familie?« står i ord (»far til …«, »datter af …«), og »fem slægtled« forklares (»to op … tre ned«). Korte ord så
  langt de er almindelige (tiptipoldefar, derefter »3×tipoldefar«; grandonkel; halvfætter for næstsøskendebarn),
  derefter en beskrivelse gennem den fælles ane (»søster til din 4×tipoldefar«); »forskudt« og »1. grads« er væk.
- **Embeder i kronologisk rækkefølge (#621, rettet i #625):** med to udgaveposter stod kammerherre 1774 før
  kammerjunker 1766. Web og mobil sorterer nu på periodens startår; »s.å. …« og en tom periode arver året fra embedet
  lige før i bogen, så de bliver stående ved det embede, de henviser til.
- **Forsiden og stamtræet (#592):** samlekortet siger »919 personer i registeret uden eget blad« i stedet for »919
  flere«; stamtræet husker kun det fokus, man selv vælger, så en levende person ikke glemmes ved log-ud (#532).
- **Redaktionen (#605):** familiearket viser en tilbagetrukket vielse som »TRUKKET TILBAGE« (#587).
- **Værktøj (#610):** `relation_persona_input.sql` giver ren JSON uden psql-flag, og skill-vejledningen siger, at
  `run_evidence_43b.py --out` er en fil (#424).
- **Data (§86):** to ubrugte redaktørpåstande slettet (#388, #424), og ni datoer trukket tilbage, som udtrækket havde
  givet hustruer, selv om de var mændenes (#476: Abel, og fem kvinder i 2018-20 og 1939).

## 2026-12-03 — Forsiden og personsiden vises hurtigere og uden ryk (#607)

Forsiden kunne tage 18–28 s lige efter en deploy, og på personsiden dukkede fakta-boksen op over biografien og skubbede
teksten ned. Fire PR'er (#608, #613, #615, #618) har rettet det; målt som gæst i prod:

- **Forsidens samlede fil bliver nu gemt** hos Vercel, også når browseren går videre efter 2 s (før blev hentningen
  afbrudt, og filen blev aldrig gemt efter en deploy). Filen hentes fra første øjeblik, og kommer den sent, overtager
  den browserens egen hentning. Den indeholder kun biografier og livsdatoer for personer, der kan komme på forsiden.
  Fra cachen ~0,5–0,9 s; den første besøgende efter en deploy venter nu ~7 s (sammen med #422) mod 18–28 s.
- **Personsiden:** navn, fakta og biografi kommer samtidig (~1,5 s), fakta-boksen holder plads, mens der hentes, og
  tilbage-knappen viser en person, man lige har set, med det samme. En redaktør, der har rettet i en anden fane, får
  den friske udgave hentet i baggrunden.
- **Ikke rettet:** linjen under navnet, vielsesdatoer (⚭) og billeder i biografien kan stadig komme lidt efter; telefonen
  er ikke målt. Hastighedsarbejdet i POC'en stopper her; planen før produktion står i #622.

## 2026-12-03 — Seks børn i den fynske linje har fået deres mor (#609)

Seks børn i DAA 1939's fynske linje stod hos faderen alene, så moderen ikke blev vist, selv om bogen siger, hvilket
ægteskab de er fra. Importen havde parkeret dem, fordi faderen var gift to gange. Nu står de i det rette ægteskab
med bogen som kilde (§85): Henrik og Ove Tagesen (Tage Henriksen og Elsif Kerkendorp), Knud Joachimsen (Joachim
Henriksen og Alhed Moltke), Ingeborg (Joachim Henriksen og Cathrine Frille) samt Anders Jakobsen og Agathe (Jakob
Knudsen og Anne Flemming).

- **Ladt stå:** Ove Tagesens tre børn, fordi bogen ikke nævner, hvilket af hans ægteskaber de er fra.
- **Tilbage (#604):** børnene i hele 1939 sorteres efter importens gamle numre, så de seks døtre fra #536 står sidst
  i børnelisten. Årsagen er ét par (Henrik og Claus), der deler plads i stamtavlen.

## 2026-12-03 — Biografier hentes op til fire gange hurtigere (#422)

Hver gang en personside eller forsidens kort hentede biografier, brugte databasen en fast tid på at tjekke alle
samme_som-koblinger i hele basen, også dem, personen ikke har. Nu tjekkes kun de koblinger, den pågældende person
faktisk har (§84). Svarene er de samme. Målt som gæst: biografien for én person ~0,4 s → ~0,09 s, og forsidens samlede
fil bygges på ~7 s i stedet for ~14 s efter en deploy.

## 2026-12-03 — Seks døtre fra DAA 1939 har fået deres forældre (#536)

Seks kvinder, som bogen nævner som døtre, stod uden forældre, fordi importen kun havde oprettet dem som hustruer. Nu
står de i forældrenes familie med bogen som kilde (side og ordlyd), og de vises i forældrenes børneflok (§83):
Anna (Henrik Jensen og Ingeborg), Kirsten og Margrethe (Knud Joachimsen og Margrethe Urne), Mette (Jakob Knudsen og
Elsebe Ulfeldt), Magdalene (Anders Jakobsen og Sidsel) og Hedevig Maria (Bertram og Anna Margarethe von der Lieth).
Magdalenes mand hedder nu »Henrik Holck« som i bogen (OCR havde læst »Hoick«).

- **Målt og ladt stå:** Anna Sophie (faderen »Wolf R.« er ingen person i bogen), Engelke (ingen forældre nævnt),
  Anna Catharine Reventlow (bogen skriver netop det), Henrik Jensen og Ingeborg (stamfar) og Hartvig ⚭ Abel (korrekt).
- **Tilbage (#609):** i den fynske linje står seks børn i en familie med kun faderen, så moderen vises ikke. De seks
  døtre står desuden sidst i børnelisten i stedet for på bogens plads.

## 2026-12-03 — »Hans Pog wisch« hedder nu »Hans Pogwisch«, og fire tekster kan findes ved søgning (#600, del 2)

Orddelinger fra PDF'en står i nogle tekster som en usynlig blød bindestreg og et mellemrum. Visningen samler allerede
ordene (del 1), men data havde stadig tegnene, så en søgning på fx »Christianssæde« fandt ikke teksten, og navnet på
person 1819 stod som »Hans Pog wisch«. Navnet og fire tekster (247, 571 og to kladder) er nu rettet i prod med
redaktionens almindelige skriveveje (§82). De 14 tekster med hændelser og slægtsintroen kan ikke rettes ad den vej
endnu og venter i #600.

## 2026-12-03 — Claus (935) får sin egen tekst fra DAA 1939 (#587, runde 2)

Claus' post på s. 499 var ikke knyttet til ham, så han havde ingen 1939-tekst. Med `record_persona`, samme ceremoni
som Henrik og Iven fik i november, er posten nu bundet til ham, og han står i stamtavlen under slægtled III (§81).
Projektejeren rettede OCR-fejlene, tilføjede bogens sidste linje (som manglede i kilden), gjorde Claus synlig (han
havde været skjult siden importen) og publicerede teksten. Læserne ser den nu ved 2018-20's Nicolaus med
»DAA 1939, s. 10«.

## 2026-12-03 — Navnet står kun én gang i 1939-visningen hos syv personer (#541, rest)

En måling med personsidens egen kode fandt 8 af 772 sammenlagte personer, hvis navn stod to gange i samme udgave
(alle i 1939-visningen). Syv af dem er rettet.

- **I prod (§80):** hos 27, 232 og 242 havde OCR læst bogens »Ditlev« som »Dillev«. Bogens påstand er rettet med
  OCR-rettelsen; originalen er gemt i historikken.
- **I koden:** et kaldenavn i parentes i personens egen post (»Marie (Mimi) Sophie«) dækker nu omtalens navn uden
  parentesen, så 575 og 544 får én navnelinje. En omtale, der skriver noget nyt, vises stadig.
- **Omtalens navn som note:** når en omtale skriver navnet anderledes end personens egen post (373: »Adelheid (Lilli)
  Margarethe …«, 558: »Geheimekonferensraad …«), står omtalen nu som en grå note under navnet: »DAA 1939 nævner hende
  også på s. 70: …«. Intet forsvinder, og 2018-20-visningen er uændret.
- **Tilbage:** 785 har ingen egen post i 1939, kun tre omtaler. Det løses, når genimporten følger bogens henvisninger.

## 2026-12-02 — Fem 1939-importfejl rettet (#587, runde 1)

Fund fra gennemgangen af 1939-dataene, rettet med redaktionens egne skriveveje; intet af bogens tekst er slettet.

- **I prod (§79):** godset »Kain« hos Conrad (1690) er lagt sammen med Kalø, som bogen skriver; Kaltenhof står kun én
  gang hos Heinrich; »Peter von Ahlefeldt, der nævnes 1456« giver ikke længere en vielse og en fødsel i 1456; noten
  »gift efter en Anetavle« står nu på det ægteskab, bogen taler om (den ældre Henning og Ilsabe von Axekow).
- **Målt og ladt stå:** tomme familier, som importens forældrepåstande peger på; to tekstfragmenter, læserne allerede
  ikke ser; Hemmelmark og Armgards årstal, der står sådan i bogen.
- **Rest i #587:** Claus' og Emekes egne tekster, Redaktionens familieark viser stadig vielsen fra 1456, »Billow« →
  »Bülow« i kvalitetsarket.

## 2026-12-02 — Ejerperioderne læses til årstal (kortvisning spor 3)

Godsernes ejerperioder stod kun som bogens tekst (»1676-†«, »-1353-«). Databasen læser dem nu selv til årstal, så
kortets periodevælger (spor 4) kan spørge »ejede slægten godset i 1700–1750?«.

- **I prod (§78):** 503 af 535 ejerperioder er læst; de 32 andre (fx to perioder i én tekst, »ca.«) vises senere som
  »uden årstal«.
- **Altid i takt:** årstallene står i fem egne kolonner, som databasen regner ud ved hver gemning. Fortryd virker som
  før.
- **#530 urørt:** embedernes »nævnt som«-markering (`period_type`) er stadig redaktionel og versioneret. Første udgave
  ville have gjort den uversioneret; det blev fanget før prod og løst med egne kolonner.
- **Redaktøren** kan ikke længere gemme en baglæns periode (»1745-1712«), men kan gemme »-†«.
- **Ingen synlig ændring** før spor 4 (PR #580).

## 2026-12-02 — Scannede sider læses af tre vidner (OCR-øvelse, DAA 1948)

De fleste kommende udgaver findes kun som scanninger med et OCR-lag. Hvor godt teksten kan komme korrekt ud, er nu
målt på én stamtavle i DAA 1948 (PDF 516-542, 27 sider).

- **Tre vidner:** PDF'ens eget OCR-lag, Opus og Sonnet. Modellerne ser kun sidebilledet.
- **Afgørelsesark:** et menneske afgør kun de steder, hvor læsningerne er uenige eller tvivlsomme, i et ark med udsnit
  af scanningen.
- **Målte fejlrater pr. tegn:**

  | Vidne | Fejlrate |
  |---|---|
  | OCR-laget | 0,78 % |
  | Sonnet | 0,066 % |
  | Opus | 0,026 % |

- **Fælles modelfejl:** tre steder tog begge modeller fejl på samme måde. Det blev kun fanget af OCR-laget.
- **Stikprøve:** ingen fejl i en tilfældig stikprøve på 100 af de automatisk accepterede linjer, dvs. under ca. 3 %.
- **Leverance:**
  - scripts i `.claude/skills/daa-extract/scripts/ocr_*.py`
  - beslutningen om modellæsning i `decisions.md`, 2026-12-02
  - erfaringsnote i `ny-udgave-erfaringer.md`
- **Ikke leveret:**
  - Den verificerede tekst ligger kun lokalt (gitignoreret). Import til Supabase kommer senere.
  - Ingen ændring i database, web eller mobil (PR #579).

## 2026-12-02 — Kortene i kobberstikstil (spor 1)

Kortene på personsiden, godssiden og »Slægtens kort« har fået en gammel landkort-tegning som udseende: papirfarve,
EB Garamond som skrift, skov og vand i kobberstikkens streger. Kartouche, kompas og målestok vises kun på »Slægtens
kort« og i det store billede. Stilen ligger i den nye pakke `@daa/map-style` og bruges af både web og mobil.
Grundkortet kommer fra Protomaps' hostede tjeneste (beslutning 2/12; selvhosting er #397 C12). Nøglen hedder
`VITE_PROTOMAPS_KEY` (web, Vercel) og `EXPO_PUBLIC_PROTOMAPS_KEY` (mobil); uden den vises papirbaggrund med
punkterne. Mobilkortet tegnede desuden aldrig sine punkter, fordi farvenavne røg ind i WebView'en som rå tekst. Det er rettet.
Skrifterne ligger under `/kortfiler/glyphs-v1/` (`docs/kort-glyphs.md`). Web og mobil.

## 2026-12-02 — Renset navn for født i slægten: titlen står ikke længere i navnelinjen

Når redaktøren har renset et navn (fx fjernet titlen), viste personsidens faktaliste for født i slægten stadig bogens egen
tekst, så titlen blev stående (»Fornavne: Hildeborg Sophie Comtesse Reventlow«). Nu står redaktørens navn i linjen, og
bogens tekst står under (»DAA 1939 skriver: …«). Rummer navnet slægtsnavnet, hedder rækken »Navn«, ellers »Fornavne«.
Sammenligningen mellem udgaverne bruger stadig bogens tekst. Ni navnerækker berøres i dag. Web og mobil, kun visning
(#543).

## 2026-12-01 — Samme person to gange i én udgave: hver oplysning står nu én gang

Bogen har nogle gange samme person i to poster i samme udgave: en henvisning (»Detlef lensgreve de Reventlou, se IV.«), en
kort omtale i 1939's nedstigningsoversigt eller, i 1939, et barn opført to gange. Personsiden viste så hver oplysning to
gange. Nu markeres henvisninger og bogens fejlposter som data (med kilde), og oversigtsomtaler udledes. Det, hovedopslaget
siger, vises ikke igen; det, det ikke siger, står som en dæmpet note med side eller postnummer (»DAA 1939 nævner hende også
på s. 76: 1750 (formentlig fejl i bogen)«). Gottschalk (I-29/II-1) er koblet sammen og har fået sine forældre. Et barn, som
1939 har to gange, står i træet med det røde mærke »Formentlig fejl i DAA 1939«. Web og mobil (#563, #541; prod §69).

## 2026-12-01 — 1939's datoer kan bruges som datoer

1939-importen gemte kun bogens tekst for de fleste datoer (»17 Nov. 1773«) og læste dem aldrig som datoer. Derfor kom
1939-personer aldrig med på forsidens »på denne dag«, og vielsesdatoerne kunne ikke sorteres. Nu har 1.055 datoer fra
1939 fået deres læste dag, måned eller år; bogens tekst er uændret, og hver rettelse er journalført og kan fortrydes.
Datoer, som ikke kan læses sikkert (fx »12-13 Jan. 1732«, »6 (5) Jan. 1885«), og relative datoer (»9 s. M.«) er ikke
rørt. Kun databasen (#560, #409; prod `database-current-state.md` §68).

## 2026-12-01 — 2018-20's tabte ejerperioder og ejere uden periode i kronologien

2018-20-importen havde mistet perioder i postens overskrift: »Otto til Wittenberg med Tresdorf (1667-†)« gav kun
Tresdorf et årstal, »(1496-†)« blev til »1496«, og perioder som »(-1419-1428-)« kom aldrig med. Projektejeren har
godkendt 31 rettelser fra bogens overskrifter. Wittenbergs nuværende ejer har fået perioden »2002– (udledt af
forgængerens død)« med redaktionen som kilde (kun synlig for redaktører). På godssiden står ejere uden periode nu i
kronologien efter dødsår med »Periode ikke angivet«; blokken »Uden årstal i bogen« er væk. Web og mobil (#471 fase 2b;
prod §67). Importfejlene er samlet som tjekliste i `docs/evidensbaseret-genimport/ny-udgave-erfaringer.md`.

## 2026-12-01 — Godsernes ejere fra 1939 får deres årstal

1939-udgavens ejere havde årstal og ejerform gemt i en parentes i godsets navn (»Wittenberg (1712–38)«), så godssiden
lagde dem under »Uden årstal i bogen«. Projektejeren har gennemgået 195 ejerforhold i et ark: 110 har fået deres periode,
og 13 har fået deres ejerform (medejer 6, panthaver 5, forpagter 2). »Besiddelser« viser nu kun godser, personen har
ejet, været medejer af eller haft i pant; forpagtning og leje bevares i data, men vises ikke. Web's personside viser
perioderne som mobilen, og forsidens »nævnt« følger samme regel. Samme ejerperiode fra to udgaver vises én gang, indtil
udgavemærket kommer; uenige år vises begge. Den hardkodede erhvervelsesmåde »født/arvet« er nulstillet. Web og mobil
(#544, #471 fase 2; prod §64).

## 2026-12-01 — Biografier og hændelser hentes hurtigere

Gæster mistede biografier og hændelser uden fejlbesked, fordi kaldene ramte gæsteloftet på 3 sekunder (70 gange på et
døgn, målt 30/11). Kontrollen af, om en biografi må vises, slog op i to oversigter over placeringer, som hver gang
sorterede alle beslutninger. Nu slås den seneste beslutning op direkte. Svarene er de samme (kontrolleret for alle 1.166
narrativer), men kontrollen er ca. fem gange hurtigere: biografierne for alle personer tager 1,6 s i stedet for 7,7 s,
og hændelsesfeedet og fakta hentes også hurtigere. Kun databasen; ingen ændring i web eller mobil (PR #546, i prod
2026-12-01, `database-current-state.md` §66).

## 2026-11-30 — En person, der også omtales i ægtefællens post, står én gang

Når to fra slægten gifter sig, gentager bogen hver ægtefælles data i den andens post med en henvisning (»(se nr. 114)«).
Personsiden viste derfor fx navn, fødsel og død to gange. Nu lægges omtalens oplysninger ind under personens egen post,
når egen post siger det samme. For navne gælder det, når forskellen kun er ægtefælle-formens titel, slægtsnavn eller
»til <gods>«. En afvigende dato, en anden stavemåde eller et ekstra fornavn vises stadig. Ingen dataændring. Web og
mobil (#541).

Samme dag i data: Ludwig Ernst Adolph Detlev (V-121) blev koblet til sin egen post, så »Gift med« står én gang, og
fødenavnet for person 178 blev rettet til »Reventlow« (`database-current-state.md` §65; #542).

## 2026-11-30 — En ingifts pigenavn står for sig

På personsiden stod en ingift kvindes navn som »Navn: Anna Hansen«, og pigenavnet blev skjult, fordi det allerede stod
i navnet. Når bogen eller redaktøren har registreret fødenavnet, står der nu »Fornavne: Anna« og »Fødenavn: Hansen«.
Står bogens navn med titel (»Anna komtesse Hansen«), tages fornavnene fra redaktørens rensede navn, og bogens tekst
står lige under (»DAA 2018-20 skriver: Anna komtesse Hansen«).
Navnet deles kun i den udgave, der selv har fødenavnet, og udgaverne sammenlignes stadig på hele navnet, så noterne
»✓ også i …« og »… skriver: …« er uændrede. Uden registreret fødenavn er visningen som før. Ingen dataændring. Web og
mobil (#537).

## 2026-11-29 — Godserne er ryddet op (fase 1)

Slægtens besiddelser stod i 430 rækker, mange som dubletter af samme gods under forskellige stavemåder og med årstal i
navnet (9 forskellige »Wittenberg«). Nu er 179 dubletter lagt sammen med det gods, de hører til. Ejerforhold og
billeder følger med, og bogens oprindelige formulering står som citat ved hvert ejerforhold. Gamle adresser sender
videre. Godserne har fået en art (gård, grevskab, baroni, stamhus). En gård viser »Hørte under Grevskabet
Christianssæde (1729-1924)«, og majoratet viser, hvilke gårde det omfattede. »X med Y, Z« har givet et ejerforhold til
hver gård (46 nye, 20 nye gårde). 15 rækker, som bogen ikke kalder et gods (fx forleninger), er skjult for læserne.
Kortet viser ikke dubletterne. Web og mobil (PR #525); i prod 2026-11-29 (`database-current-state.md` §61).

## 2026-11-29 — Titlen er taget ud af navnet

104 personer havde en adelstitel inde i navnet (»Anna grevinde Holck«). Nu står navnet uden titel, og titlen og
slægtsnavnet ved fødslen er egne, kildebundne oplysninger. Statuslinjen viser dem: en ingift kvinde står som
»Rigsgrevinde von …, gift grevinde af Reventlow«, og en født Reventlow-kvinde gift med en ingift mand med titel får nu
»gift rigsgrevinde von …«. En titel i navnet er personens egen; reglen om ægteskabstitler registreret som egne er væk.
Stamtræet viser de ingiftes titel. Søgning på et titelord rammer ikke længere navnet. 35 navne med »til <gods>«, komma,
fyrste- eller prinsetitler eller titlen først/sidst er ikke rørt og står på en redaktørliste. Web og mobil (PR #521); data
i prod 2026-11-29 (`database-current-state.md` §60).

## 2026-11-27 — Personsiden får én statuslinje, og skilsmisser vises

Under navnet står nu én linje med personens stand og titel, fx »Kammerherre, greve af Reventlow« eller »Komtesse, gift
lensgrevinde af Reventlow«. Den erstatter både titellinjen og »I Aarbogen«. Titlen gennem ægteskab er en regel (hustruen
får mandens titel i feminin form); en kvinde født i slægten beholder sin egen titel. Stamtræet viser kun personens egen
titel, så titlen følger det navn, der står på kortet. Fakta siger »Fornavne« i stedet for »Navn«. Skilsmisser vises nu,
hvor ægteskabet vises (personside, stamtræ, præsensliste), og en skilt kvinde står aldrig som gift — heller ikke hvis
opslaget fejler. Web og mobil. Samme dag i prod: 614 afdøde ingifte fik køn efter ægteskabsreglen, og 7 skilsmisser fik
datoen fra biografien; resten står på redaktørlister (`database-current-state.md` §59, PR #514). Udtrækkene fra 2018-20
med levende personer er taget ud af repoet (PR #517; historikken afgøres i #516).

## 2026-11-27 — Billedernes filnavn og fingeraftryk er kun for redaktionen

Medlemmer kunne teknisk læse det originale filnavn og fingeraftrykket (sha256) på alle billeder, fordi redaktionens
medieliste og dublettjek hentede dem direkte. Nu henter redaktionen dem gennem to funktioner, der kun svarer en redaktør,
og medlemmer ser de samme billedfelter som gæster. Ingen mærker forskel i dag (prod har 0 medlemmer). Samme ændring lader
redaktøren flette billeder, der hænger på en familie eller et sted, ikke kun på godser, våben og linjer. I prod
2026-11-26/27 (`database-current-state.md` §58, #397).

## 2026-11-26 — Redaktøren kan rette, om en person er levende

Før kunne »levende« kun vælges, når en person blev oprettet. Nu har person-editoren knappen »Levende«: at markere en
person som levende skjuler den straks for gæster; at markere den som afdød kræver et »Ja« efter en advarsel om, at
personen kan blive synlig. Begge dele kan fortrydes i historikken. Samme dag: når »Slet helt« rydder filer op, bliver en
fil først kvitteret som slettet, når den faktisk er væk fra lageret. I prod 2026-11-26 (`database-current-state.md`
§57, #397).

## 2026-11-26 — Personsiden viser navnet, som Aarbogen skriver det

Under titlen står nu bogens formelle form, fx »Johan Martin greve af Reventlow« (den grevelige linje af 1673) og
»… greve de Reventlou« (den lensgrevelige linje af 1767), på web og mobil. Partiklen og stavemåden følger linjen og står som
kildebundet oplysning på linjen (bevillingen 1692 og patentet 1767); titelordet følger personen. Stifterne, personer uden
adelstitel og personer i flere linjer får ingen form, frem for en forkert. Tyske former (»Graf zu«/»Graf von«) og
personlige undtagelser venter. I prod 2026-11-26 (`database-current-state.md` §56, PR #499).

## 2026-11-25 — Personsidens fakta hentes op til ti gange hurtigere

Fakta-sektionen tog op til et halvt sekund at hente for en gæst, fordi publiceringstjekket blev gentaget for hver
kombination af faktum og biografi. Nu tjekkes hver biografi én gang: de langsomste personsider henter fakta på 30-50 ms.
Et gæstekald må højst spørge efter 20 personer ad gangen. Samme dag: en fortrydelse kan ikke selv fortrydes (før skete
der tavst ingenting); redaktøren får besked om at gentage den oprindelige ændring. I prod 2026-11-25
(`database-current-state.md` §55, #397).

## 2026-11-25 — »s.å.« og »s.m.« oversættes også midt i teksten

Fakta-sektionen viste fx »døbt 18. aug. s.å. i Vesterborg Kirke«, fordi forkortelserne kun blev oversat, når datoen
stod sidst i teksten. Nu oversættes de også, når datoen står inde i teksten: 24 flere dåb og begravelser i DAA 2018-20
viser rigtige datoer (297 i alt), alle set og godkendt af projektejeren. Kun fakta og kun på skærmen — biografien og
databasen er urørt (`decisions.md` 2026-11-25, #478).

## 2026-11-25 — Billedtypen er motivet og kommer fra én ordliste

Billedtypen blandede motiv og teknik (portræt, maleri, foto …), og redaktørens fire valglister kendte kun halvdelen af
de typer, der var i brug. Nu er typen motivet (portræt, våben, segl, medalje, gods, dokument) fra én ordliste i
`@daa/core` og `vocab`, og databasen afviser andre værdier. 56 billeder flyttes fra maleri/foto/scanning til
portræt/våben, og teknikken gemmes som oplysning, hvor bogen siger den. Våbengalleriet gentager ikke længere
billeder, der står øverst på siden (`decisions.md` 2026-11-25) I prod samme dag: flytning af de 56 billeder og
databasens ordliste og kontrol (`database-current-state.md` §53).

## 2026-11-24 — En dato inde i teksten står ikke længere to gange

Personsiden viste fx »Født: 25. april 1861 på Pederstrup, 25. april 1861«, fordi en gentaget dato kun blev fjernet, når
den stod sidst i teksten. Nu vises den én gang, uanset hvor i teksten den står (113 fakta i prod). Oversættelsen af
»s.å.«/»s.m.« er uændret; den udvidelse er #478 (`decisions.md` 2026-11-24).

## 2026-11-24 — Leveårene ved navnet følger den nyeste udgave og beholder bogens forbehold

Siwert (id 97) stod som »* 1500 † 1575«, men 2018-20 skriver kun »† efter 1575«; fødselsåret var et gæt fra DAA 1939,
og »efter« forsvandt. Tielluf (id 77) stod som død år 147, fordi bogens »147(5?)« blev læst som 147. Nu tager en person,
der står i flere udgaver, sine leveår samlet fra den nyeste udgave, og forbehold som »efter«, »o.« og »(5?)« bevares.
Web og mobil. Ingen DB-ændring (`decisions.md` 2026-11-24).

## 2026-11-24 — Portrætterne fra DAA 2018-20 kommer på personsiderne, og forsiden tæller billeder

Kun 9 personer havde et billede. Nu udtrækkes de 156 billeder i særudgavens portrætafsnit (s. 119-369) med billedtekst,
kunstner og kreditlinje og kobles til de afbildede personer; usikre koblinger (ægtefæller, grupper) gennemgås af
projektejeren først. Billeder af levende er skjult for gæster. Forsiden regner nu et synligt billede som indhold. Ingen
DB-ændring; data skrives via redaktørens RPC'er (`decisions.md` 2026-11-24; plan
`docs/superpowers/plans/2026-11-24-billeder-2018-20.md`). Samme dag fulgte 6 segl og 5 medaljer (runde 2); tre af
dem viser personer fra sidelinjer, der ikke er i databasen, og ligger skjult. Runde 3 tilføjede 20 våben
(elefantridder-skjolde, våben på kirkeinventar, slægts- og rangvåben) og et våbengalleri på våbensiden. Runde 4 gav 11
godser (Wittenberg, Brahetrolleborg, Altenhof …) deres billede fra bogen på godssiden, og Henneke von Reventlows våben
med hans håndskrift fra 1587 kom på hans side og i våbengalleriet.

## 2026-11-24 — Forsiden viser kun personer med noget at fortælle, og hver kun én gang

Forsiden viste fx »(Søn) Reventlow« to gange: et barn, der døde samme dag, som det blev født. Nu kræver forsiden et
rigtigt navn, at personen blev mindst 15 år og døde for mindst 25 år siden, og at der er tekst, titel, embede eller en
hændelse. Hver person får højst ét kort, og »Nævnt i Aarbogen«-kortene er slået fra. Personsiden er uændret. Ingen
DB-ændring (`decisions.md` 2026-11-24).

## 2026-11-24 — Forsiden henter sine data som én færdigpakket fil

Forsiden viste i starten næsten kun »I denne måned«-kort, fordi biografierne og hændelserne tog 10-12 s at hente og
første uddeling sker efter 2,5 s; nogle kald ramte gæsternes 3 s-loft. Nu samler en Vercel-funktion forsidens data i én
fil bag Vercels CDN (højst en time gammel), så de første kort også er portrætter, citater og historier. Kortene blandes
stadig tilfældigt ved hvert besøg. Mangler filen, henter forsiden som før. Ingen DB-ændring
(`decisions.md` 2026-11-24).

## 2026-11-23 — Gæster og indloggede kan kun læse i databasen; skriveret er en eksplicit undtagelse (review 37 R37S8-2)

Supabase havde automatisk givet gæster og indloggede ret til at oprette, ændre, slette og tømme rækker i 29 tabeller og
alle 4 views, og til at ændre id-tællerne. Det var ikke et åbent hul, fordi appens API ikke kan tømme tabeller, og
rækkesikkerheden stoppede al anden skrivning, men den var eneste mur. Nu har de kun læseret (bogmærkerne beholder opret
og slet), ingen adgang til tællerne, og nye tabeller får fremover kun læseret automatisk. Databasekontrollen kræver
desuden rækkesikkerhed på hver tabel. Appen virker som før. PR #455; DDL i prod 23/11 (`database-current-state.md` §49).

## 2026-11-23 — Kvalitetsarket og OCR-rettelsen beregner kun de personer, de viser (review 37 Y1 + D8)

»Genindlæs kilderække« og svaret på en OCR-rettelse henter nu kun den ene persons række (i prod højst 13 ms, før ~350 ms
gennem hele personkontrol-gitteret). Arket hentes i vinduer à 500 personer, og databasen beregner kun vinduets personer;
den samlede indlæsning er omtrent uændret. Søgning og celle-valg genrenderer kun de berørte rækker. Undervejs blev en
planfejl fundet og rettet: efter en stribe enkeltpersonopslag kunne et vindue tage 22 s. PR #453; DDL i prod 23/11
(`database-current-state.md` §48).

## 2026-11-23 — Fortrydelse og sletning kan ikke længere låse hinanden fast (review 37 D9 + R37B-1)

Fortrød én redaktør en ændring, mens en anden slettede en oplysning, relation eller person, som ændringen rørte, kunne
databasen afbryde den ene med »deadlock«. Det samme kunne ske, når en fortrydelse af et linjemedlemskab mødte en anden
handling på samme person. Nu venter de på hinanden: fortrydelse og sletning deler én lås, og fortrydelsen låser personen
først. To fortrydelser kører ikke længere samtidig. Almindelige rettelser er ikke omfattet (rest R37B-6 på #397).
PR #450; DDL i prod 23/11 (`database-current-state.md` §47). Samme dag: R-cachen varmes op på main (#451), så PR'ernes
R-job ikke skal kompilere duckdb.

## 2026-11-22 — »Gør til konklusion« virker igen på en tilbagetrukket konklusion (review 37 blok 4)

Vælger redaktøren en påstand som konklusion, bliver konklusionen nu gyldig, også hvis den før var trukket tilbage;
før forblev den skjult, mens kaldet meldte succes. En ny forældre-påstand på et tilbagetrukket slot giver ikke længere
en falsk konflikt, der satte barnets forældre til »omstridt«. Ret køn, Gør privat og Slet oplysning afviser nu et
ukendt id med en ærlig fejl i stedet for at melde succes uden at have ændret noget. Fejlene kunne kun nås ved direkte
kald; prod havde 0 tilbagetrukne fakta-konklusioner. PR #447; DDL i prod 22/11 (`database-current-state.md` §46).

## 2026-11-22 — Én sletteknap, og gæster ser ikke redaktionens interne felter (review 37 S8, S5, P11)

Redaktøren har nu én knap »Slet person…«, og systemet vælger vejen: en offentlig afdød kan slettes og fortrydes, mens en
nulevende, privat eller ikke-udgivet person kun kan slettes helt, fordi historikken ellers ville gemme oplysningerne.
Dialogen siger hvorfor. En ny side »Slettede personer« i redaktionen viser sletninger, der kan fortrydes, også efter
genindlæsning. Gæster kan ikke længere læse redaktørernes bruger-id'er, uploadens filnavn eller den interne AI-proveniens
på historier; medlemmer heller ikke på historier og fastgjorte opslag. `db-verify` fejler, hvis en storage-bucket bliver
offentlig. PR #442, #445, #443; DDL i prod 22/11 (`database-current-state.md` §45).

## 2026-11-22 — En familie uden medlemmer er ikke længere offentlig (review 37 S3)

Hvis en redaktør fjerner begge partneres kobling til et ægteskab, men lader ægteskabet og dets oplysninger stå (fx en
vielsesdato for en nulevende), skjules oplysningerne nu for gæster i stedet for at blive offentlige. Ingen familier var
tomme i prod, så intet skiftede. PR #440; DDL i prod 22/11 (`database-current-state.md` §44).

## 2026-11-22 — Review 37 blok 3 i prod: billedretning, familie-gate, dato- og liste-CHECKs

Databasen håndhæver nu selv reglerne, som før kun redigeringsfunktionerne tjekkede: et billede kan kun kobles i de seks
tilladte retninger, datointervaller skal være i orden, og datokvalifikator, familierolle, konfidens og konklusionsstatus
skal være fra de faste lister. Billeder af en familie med et nulevende eller privat medlem skjules, også når en person
slettes. Redaktionen får danske fejlbeskeder for de nye afvisninger. Ingen data ændret; 0 billeder skjult i dag. PR #438;
DDL i prod 22/11 (`database-current-state.md` §43).

## 2026-11-22 — Review 37 blok 2 i prod: slægtsnavn fra linjemedlemskab, »Ret« rammer det viste, datotjek

495 personer viser nu deres slægtsnavn, fordi navnet også hentes fra linjemedlemskab og ikke kun fra linjekoden; det
holdes ajour, når medlemskaber og linjer ændres. »Ret« i redaktionen retter den oplysning, læseren faktisk ser, og navn,
fødsel og død vises i bogens orden. Redigering afviser et datointerval, der slutter før det begynder, med en dansk
fejltekst. En mulig fastlåsning mellem medlemskabs-writere og personsletning er fjernet. PR #436; DDL og backfill i prod
22/11 (`database-current-state.md` §42).

## 2026-11-22 — Review 37 blok 1 i prod: fortryd af ældre ændringer, udgavehistorik, bogmærke-værn

Redaktionen kan nu fortryde ældre ændringer, der hidtil kun kunne tvinges igennem, fordi en kolonne var kommet til
siden. Publicering af en hel udgave står i historikken og kan fortrydes. Et medlem kan ikke længere se ud fra en
fejlbesked, om et skjult person-id findes. Seks indeks gør sletning af fakta og relationer billigere efter #130. To
forældede rollback-scripts er arkiveret. PR #434; DDL i prod 22/11 (`database-current-state.md` §41).

## 2026-11-22 — Første hændelser i feedet (#130)

Forsiden viser nu daterede gerninger fra biografierne: 3.932 hændelser fra 764 narrativer, udtrukket af Sonnet (Opus
på 32 flaggede) og valideret deterministisk. »s.å.«, »s.m.« og »s.d.« dateres ud fra den foregående dato i teksten
(259 hændelser); 34 uden nogen datogrænse er lagt til side til senere gennemgang. Alle står som `kandidat` (må vises;
redaktøren kan markere `interessant` eller `skjult`). Første feed-uddeling venter nu højst 2,5 s på biografier og
hændelser (#427). PR #427 + #428; load i prod 22/11 (`database-current-state.md` §40).

## 2026-11-21 — Hændelser ændrer ikke længere en biografis synlighed; feedet henter hændelser i bidder (review 37 A2+Y3)

En publiceret biografi forbliver synlig for gæster, når der indlæses hændelser fra den; hændelserne låser kun
redigeringen af teksten. Forsidens hændelser hentes nu gennem én RPC i bidder (gaten én gang pr. narrativ) i stedet for
at læse hele tabellen: på en stand-in med 5.880 syntetiske hændelser 8 kald og ca. 3 s mod 15,9 s for den gamle vej.
Ingen synlighed ændret ved udrulningen (1.099 narrativer for gæsten før og efter; 1.701 bindinger og grundlinjer med
uændret tilstand). PR #418; DDL i prod 21/11 før merge (`database-current-state.md` §39). Ventetiden måles i prod efter
#130 (#419). Røgtesten afslørede en ældre fejl i biografi-hentningen på forsiden (alle id'er i ét kald rammer
gæsteloftet); rettet samme dag i #420 + #421 (bidder à 50, højst 3 samtidige kald; ~10-12 s samlet, server-side
optimering i #422).

## 2026-11-21 — En ældre udgaves række kan ikke længere vise en nulevende (#415)

Synlighedsreglen afgør nu offentlighed for hele mennesket, ikke række for række. Er en person levende eller privat i
én udgave, er alle personens sammenfoldede rækker fra andre udgaver skjult for gæster — også fakta, narrativer,
relationer og familier, der hænger på dem. En række, som blot ikke er afstemt endnu (staged), skjuler ikke den
offentlige hovedrække. Ingen personer skifter synlighed i dag (generalprøve på stand-in med prod-data: 0 personer,
0 familier, 0 floruit-værdier); reglen forhindrer, at næste sammenfoldning åbner hullet fra 21/11 igen. Gæstens
læsninger bliver 50-480 ms langsommere pr. fuld tabel (alle under 1,1 s). PR #417; DDL i prod 21/11 før merge
(`database-current-state.md` §38).

## 2026-11-21 — Tre 1939-rækker for nulevende er ikke længere offentlige

Tre personer, der lever i dag og står i DAA 2018-20 (381, 453, 454), havde hver en sammenfoldet 1939-række (1434, 1343,
1344) med `levende = false`. Synlighedsreglen `person_offentlig` ser kun på rækken selv, så gæster kunne se navn og
1939-oplysninger (bl.a. fødselsdato) for dem. Fundet ved målingen til mærket »Kun i DAA 1939«. De tre rækker er sat
`levende = true` i prod (prøve + gem fra projektejerens shell, kontrol før og efter, frisk forbindelse bagefter:
ingen offentlig række hører længere til en skjult person). Fortryd: `UPDATE person SET levende=false WHERE id IN
(1434,1343,1344);`. Selve reglen er ikke rettet (`decisions.md` 2026-11-21).

## 2026-11-21 — Pipelinerne sender ikke nulevendes data til en model og skriver ikke forkert ved genkørsel (review 37 E2-E8)

Præsenslistens model-trin er spærret, fordi listen handler om nulevende. Validatoren skriver kun antal og regelkoder
til terminalen. Modelgennemgangen bygger kun input for DAA 1939. Extract-skillen siger nu tydeligt, at 2018-20's
arbejdsmappe aldrig må gives til en model. Geo-`--apply` skriver fra den CSV, mennesket har godkendt, i stedet for at
genberegne og overskrive den. En ny prøvekørsel bevarer godkendelserne, og der gemmes en kopi, når noget forkastes.
Hændelses-loaderen sletter og opdaterer de rigtige rækker (integer64-fælden ramte både DELETE og fact_id), og hver
skrivning skal ramme præcis én række. Præsensloaderen skriver ikke længere selv i visnings-cachen, stopper ved en
genkørsel af samme udgave eller år og har fået `--dry-run`. Ingen prod-ændring. Åbne afgørelser i
`decisions.md` (2026-11-20, NOTERET).

## 2026-11-20 — »Slet helt« af en ikke-offentlig person efterlader intet, der bliver synligt (review 37 P1+P2)

Før kunne sletning af en levende, privat eller ikke-udgivet person gøre et bevaret billede eller en families indhold
offentligt, fordi det netop var personen, der holdt det skjult. Nu låses billeder, personen var afbildet på
(`maa_publiceres=false`), og alt familieindhold på familier, hvor personen var ægtefælle eller barn, slettes med
evidens og historik. Et familiefoto koblet direkte til familien beholder koblingen og låses; et billede, hvis eneste
kobling var slettet familieindhold, slettes. Låste billeder, bevaret evidens og bevarede ændringsbeskrivelser kommer på
redaktørens kontrolliste, og sletdialogen viser hver berørt familie. Uændret for en offentlig person (bortset fra at
forslag på slettede oplysninger nu også slettes). PR #410; DDL i prod efter merge (`database-current-state.md` §37).

## 2026-11-20 — Ret læsefejl i en kildepåstand, også uden importanker

Redaktøren kan nu rette en OCR-læsefejl i en importeret kildepåstand direkte på påstanden (»Ret læsefejl« i
personeditoren). Før lagde editoren en ny påstand ved siden af, så læsefejlen blev stående som alternativ, og
kvalitetsarkets OCR-rettelse nåede kun personer med importanker. Originalen gemmes i `paastand_korrektion` (grund
`ocr`) og kan fortrydes. Udløser: 1559 Sophie von Sperling, født »25 Marts 157« (bogen: 1578). DDL i prod før merge
(`database-current-state.md` §36); generalprøve på frisk stand-in. Kendt begrænsning: datoparseren læser 1939-formatet
uden punktum som år.

## 2026-11-20 — En fuld genkørsel af migrationsfilen åbner ikke længere narrativ-gaten (review 37 A1)

Den tidlige, midlertidige definition af `narrative_record_contract_version()` i `db-migrations.sql` og `schema.sql`
svarede altid 1. Ved en fuld genkørsel mod en base med kontrakt v2 (prod) åbnede det narrativ-gaten og legacy-writerne,
indtil den endelige definition nåede frem. Nu læser den kontrakttabellen, når den findes. Bevist på en lokal kopi af prod
(læsedump 20/11): den gamle definition svarer 1, den nye 2, og hele den rettede fil kører fejlfrit to gange med version 2
bagefter. Ingen prod-ændring er nødvendig; stopreglen om aldrig at køre hele filen mod prod bortfalder ved merge.

## 2026-11-20 — Fødenavn for ingifte

Redaktion har fået feltet »Fødenavn«. Præsenslisten bruger det i »født …«, så en ingift kone ikke ser født ind i
mandens slægt ud, og pigenavnet står ikke længere to gange (»Lensgrevinde … Reventlow, født …«). Personsiden viser
kun fødenavnet, når navnet ikke allerede ender på det. `database-current-state.md` §35, #401.

## 2026-11-20 — Titlen under navnet skifter ikke længere ved redigering

Personer med flere titler viser nu adelstitlen (fx »Greve«), ellers den første titel i bogen. Før kunne titlen skifte
til den alfabetisk sidste, når en redaktør rettede noget på personen; det var sket for Conrad (392, »storkansler«) og
1088 (»Sekltnt.«). Udaterede dødsoplysninger som »ung« vises ikke som dødsdato. Beke Ahlefeldt-Laurvig (852) har fået
sit navn rettet, så titlen »Komtesse« ikke længere står inde i navnet. `database-current-state.md` §34, #396.

## 2026-11-20 — »Nævnes …« for personer uden livsdatoer

Personer uden fødsels- og dødsdato viser nu det tidsrum, Aarbogen dokumenterer dem i, fx »Nævnes 1349–1391« for
Iwan (44), i stedet for »Livsdatoer ikke angivet«. 232 personer har sådan et tidsrum. Det beregnes af afklarede,
daterede fakta og af vielser i offentlige familier, hvor forbindelsen ikke er formodet eller omstridt. Personsiden,
detaljepanelet, Søg og Relatér er ændret; personer uden noget viser ingen årslinje. PR #398 kom i luften før
databaseændringen og blev rullet tilbage i Vercel, til ændringen var i prod. `database-current-state.md` §33.

## 2026-11-18 — Henrik og Iven har deres egen 1939-tekst

Henriks og Ivens hele poster i DAA 1939 (s. 9-10 og s. 10) er bundet til deres personer gennem evidenskæden, med persona, identitet,
placement og medlemskab. Projektejeren har rettet og publiceret teksterne. Læseren viser nu 555 1939-tekster for anon
(før 554): to nye, og 944's korte omtale vises ikke længere på Iwans side, fordi Ivens egen tekst står der. Den samme
prod-ændring installerede personsletningens databasekode, som først tages i brug efter dens egen kørsel. PR #382,
`database-current-state.md` §32.

## 2026-11-17 — 1939-teksterne til Emeke, Henrik, Claus og Iven målt

Afstemningen 1939 ↔ afdøde i 2018-20 er afsluttet: Sammenlign-listen for 1939 har 0 åbne. Backloggen om Hartvigs
tekst på 1939-10/11/12 er målt uden prod-ændring (`decisions.md` 2026-11-17). Læserne ser ingen forkert tekst.
Henriks og Ivens hele poster kan bindes gennem den eksisterende kæde (persona, identitet og placement); det står
åbent. Claus' afkortede post og Emekes sætning i Volrads post venter på en mulig manuel grænsemekanisme.

## 2026-11-16 — 1939-opfølgning: 6 oversete personer fundet i 2018-20

Margrethe (1853) manglede forældre. Det afslørede, at listen over 1939-personer »uden modpart« i 2018-20 var
upålidelig, fordi navneformen var en anden (Claus/Nicolaus, Heinrich/Detlef) eller teksten kun var ét ord. Listen er
gennemgået igen på familie, årstal og sjældne ord i stedet for navne.
- **change_set 4377:** Margrethe (s. 517, intet bog-nr.) er foldet ind i I-91 og hægtet på Otto og Dorothea.
- **change_set 4379:** Heinrich f. 1643 (1939-207) er foldet ind i III-57. Kopien 1939-212 er gjort privat.
- **change_set 4381:** Claus 1939-590 (kanonikat i Slesvig 1348) er foldet ind i I-17.
- **change_set 4383:** Joachim til Elmenhorst 1939-19 → II-9, Iwen 1939-21 → I-16, »5. (?)« 1939-561 → II-22
  (hægtet på forældrene).
- **change_set 4395:** Rensvad Trotte Pedersen var ved en importfejl Henrik 1939-4's ægtefælle og stod derfor på
  III-10. Han er fjernet fra familien og gjort privat.
- **change_set 4404:** tvillingen Christiane Benedicte 1939-312, som 2018-20 udelader, står som `omstridt` barn.
- **change_set 4426:** Emeke 1939-10 → I-15 og Claus 1939-12 → I-11 Nicolaus. Begge bærer stadig 1939-11's forkerte
  tekst, som aldrig er publiceret.
- **Sammenlign:** personer født efter 1939 holdes ude af sammenligningen med 1939 (#371). Kæder af link tæller som
  afklaret (#372). Matcheren kender nu Claus/Nicolaus, Iven/Iwan, Hartvig/Hartwich, Bertram/Bartram og Joachim/Achim
  (#373).
- **change_set 4533:** 1939-25 Marie Elisabeth (hofdame i Plön 1746) → III-126. 2018-20 kalder hende »måske« den
  samme, og 1939's dødsår 1746 står ved siden af 2018-20's 1777.
- **Resultat:** 817 link. Den fynske linje findes ikke i 2018-20 og udgår af matcharbejdet. 29 1939-personer har
  stadig ingen modpart; 1939-212 og 1939-17 er dubletter på slettelisten. Emeke, Henrik og Claus (1939-10/11/12)
  bærer Hartvigs tekst; det er parkeret som backlog i `decisions.md`.

## 2026-11-16 — 1939 matchet mod de afdøde i 2018-20: 45 nye identitetslink, 5 forkerte rettet

Hele 1939-bogen er gennemgået mod de afdøde i 2018-20 (den fynske linje findes kun i 1939). Matcheren kan ikke se
kortposter uden årstal; de fleste fund kom fra tekst, bogens rækkefølge og allerede matchede forældre og ægtefæller.
- **change_set 4277 (15/11):** 41 nye samme_som, 3 forkerte fjernet, 4 rettelser i 1939-familiedata.
- **change_set 4281 (16/11):** Hartvig 1939-2 var to personer i én. Han er nu 1200-tallets Hartvig (I-3), og
  familien er flyttet til 1939-547. 1939-276 er flyttet fra V-2 til V-6, og 1939-573 er linket til V-2.
  13 forældreløse 1939-personer har fået forældre efter bogen.
- **Gruppe C (4282–4283):** Hedevig Ida 1939-432 er foldet ind i IV-5. Kortposten 963 er gjort privat og
  venter sammen med 1791/1795 på fuld personsletning.
- **Kontrol:** 808 link, 0 karantæner, ingen 2018-profil foldet ind i 1939.

1939 er altid alias, så 2018-20-profilen forbliver synlig (#366). Detaljer, metode og åbne punkter står i
`reviews/match-1939-2018-20-2026-11-16.md`.

## 2026-11-15 — review 36, bølge 2: fortrydelse og portrætvalg tåler samtidige redaktører; koordinater i ét kald

Bølge 2 af helhedsreview 36 er merget og i prod. **Web (#359):** personsiden henter ikke længere detaljerne igen, når
stedsdata ankommer (P1); en databasefejl på personsiden vises som fejl i stedet for som en tom person (K4); feedets
ordning er lineær (50.000 personer 55 s → 0,35 s, P11). **Pipeline (#360):** runneren afviser svar, hvor `claims` ikke
er en liste (K2); al privat filskrivning går gennem `private_io.py` (K10); CI kører alle pipeline-testfiler (D3).
**DB (#361):** to redaktører kan ikke længere give en person to primære portrætter (K6), og en fortrydelse låser de
rækker, den tjekker, før den skriver (K5); indeks på `conclusion.valgt_assertion_id` (P6); koordinaterne kommer i ét
jsonb-kald i stedet for sider á 1.000 (P2, 0,31 s som anon); `schema.sql` følger prod i `narrative_record_state` (D1).
Efterkontrol grøn (`database-current-state.md` §31).

## 2026-11-15 — mobil web: personside, søgning, slægtskab og delte links på telefonen (webredesign fase 9)

Ved 390 px fyldte sidehovedet en fjerdedel af skærmen; nu er det én række med en menuknap. Personsidens handlinger
(Vis i stamtræet, Find slægtskab, Del, Det er mig) står under navnet i stedet for nederst, og familien står i én
spalte. »Er vi i familie?« skærer ikke længere de valgte personer af midt i datoen. Felter er mindst 16 px på
telefonen, så iPhone ikke zoomer ind, og skallen bruger `100dvh`. Hver side har sin egen fanetitel (personens,
slægtens eller besiddelsens navn), og »Del« åbner telefonens delemenu. Designtouren måler nu udstikkende elementer og
små felter pr. trin og har trin ved 390 og 320 px. Ren klient, ingen DB-ændring.

## 2026-11-14 — personsiden viser slægtskabet til dig over navnet (webredesign fase 8)

Når »Det er mig« er sat, står slægtskabet over navnet på personsiden: »Din tipoldefar«, »Din 1. grads fætter · 1 gang
forskudt«, »Gift med Christian Reventlow, din onkel«, »Det er dig«, »Din ægtefælle« eller »Aarbogen viser ingen fælles
ane med dig«. Usikre led siges med ord (»Sandsynligvis …«, »Omstridt: …«). »Se vejen« / »Se alle N veje« fører til
»Er vi i familie?«. Nyt i kernen: `slaegtskabTilMig` (ordet set fra mig); i web: `slaegtskabsKontekst` og
`SlaegtskabsLinje`. Intet »Uenige kilder«-mærke (projektejerens valg c, se `decisions.md`). Ren klient, ingen
DB-ændring.

## 2026-11-14 — 28 falske »formodet« fjernet fra 1939-forældreled; 79/80 bekræftet

28 af de 30 forældreled med `formodet` stammede fra udtrækkets OCR-tvivl, ikke fra bogen: ingen af dem har »?« eller
»(?)« på sidebilledet. De er sat til tom konfidens med redaktørhandlingen `red_set_familie_konfidens` (change_set
4245-4272, runner `41-formodet-1939.sh`, verify `0,28,0,2,2,0`). Læseren viser derfor ikke længere fx 458's forældre
som formodede. 79/80 (2018-20) har »?« i bogen og forbliver `formodet` (tjekket af projektejeren); bogens 5 »(?)« om slægtskab står ved
personer uden eget 1939-led; to af dem svarer til 79/80; Magdalene (169) er afklaret af
2018-20 og forbliver uden flag (se `decisions.md`).

## 2026-11-14 — trin 6e-2 i prod: 1939 med bogens nøgle og trykte side; koordinatkaldet 4 × hurtigere

Læseren viser 1939's poster med bogens egen nøgle og særtrykkets trykte side (Conrad: »DAA 1939, s. 52«) og linjens
navn ved begge udgaver. Sidekortet ligger som data på kilden; 561 bindingers etiketter er genpubliceret, så ingen
offentlig binding har `record-`-etiket; linjeskemaets fem etiketter følger bogens ordlyd (»… Ziesendorf.«).
Koordinat-RPC'en som anon 1,26 s → 0,31 s pr. kald. Klient #345, DB #347 (flettet med #342), GO DDL `da5b40a6`, data
`0b9019de`; kilde 1 byte-ens. Færdigbevis: `docs/evidensbaseret-genimport/laeserflade-6e2-prod.md`
(`database-current-state.md` §30). Næste: de 30 »formodet«-forældreled.

## 2026-11-13 — redaktøren ser levendes biografi som kladde (trin 2)

Udgivelsesreglen kan ikke få en redaktør-gren: `publication_allowed` er bagt ind i den hash-bundne udgivelsestilstand,
så en levende, privat eller staged persons biografi aldrig kan udgives (decisions 2026-11-13, rettelse). I stedet henter
personsiden, kun for en redaktør og kun for medlemmer gæster ikke kan se, posterne fra den eksisterende redaktør-RPC
`red_person_narrative_records` (kladde, udgivet eller forældet-udgivet, med tekst) og viser dem med mærkatet »Ikke udgivet — kun synlig
for redaktionen. Kilde: <udgave, side>« (som udgavechip, når der er flere versioner). En fejl logges og koster kun
det berørte medlems kladder. `BioSourceVersion` har et valgfrit
`kunRedaktion`. Læseren får intet ekstra kald; ingen DB-ændring. Målt på stand-in ≈ prod: 48 af de 56 skjulte
personer med biografi får den (46 kladder, 2 udgivne fra før de blev private); 2 tilbagetrukne legacy-tekster
udelades, 6 narrativer uden post i kæden er ikke med. Fakta for levende er fortsat uden posthenvisning.

## 2026-11-13 — redaktionen ser levende i personsidens fakta, familiekilder og koordinater (trin 1)

POC-reglen fra `decisions.md` (2026-11-13): gæster og almindelige indloggede brugere ser fortsat kun offentlige
personer; redaktionen (`current_rolle()='redaktion'`) ser nu også levende, private og staged personer i
`public_person_facts`, `public_family_sources` og `public_person_source_coordinates`. Rolletjekket står i én variabel
pr. kald; gæsternes gate er uændret. `person_offentlig`, `entitet_offentlig`, `family_offentlig` og narrativets
udgivelsesregel er ikke rørt (de bærer gæsternes policies), så redaktøren ser endnu fakta UDEN kildehenvisning og
ingen familiekilder, hvor narrativets subjekt er levende — det kommer med trin 2 (biografiens udgivelsesregel).
`haendelse` havde allerede `redaktion_read` (db-rls.sql-loopet siden 18/7).

Ny blok `redaktoer-ser-levende` sidst i `db-migrations.sql` (genereret fra `schema.sql`), db-verify-blok,
`public_family_sources` i funktionsparitetslisten (63). Testene har en kaldermatrix (`tests/sql/fixtures/kalder-matrix.sql`:
gæst, uid uden profil, medlem, redaktion × afdød/levende/privat/staged/levende ukendt); de eksisterende læse-hjælpere
kalder nu uden uid i stedet for lydløst at arve test-redaktørens. Generalprøve på en kopi af stand-in'en (≈ prod 13/11):
gæst 1111 koordinater / 6469 fakta / 328 familiekilder før og efter; redaktion efter 1167 / 6768 / 328.

## 2026-11-13 — webredesign fase 7: »Besiddelser« og ejerrækken

Læserfladen siger »Besiddelser« (menu, overskrifter, personside, panelets resumé, søgning, feedkort), og adresserne
følger: `/slaegt/<slug>/besiddelser` og `/besiddelse/<id>`; `/slaegt/<slug>/godser`, `/gods/<id>` og
`/soeg?type=godser` omdirigeres eller forstås. `slags` vises ikke, så længe alle ejendomme hedder »gods«, også stamhuse
og grevskaber. Opdelingen i godser/gårde og stamhuse/grevskaber/baronier er backlog i `decisions.md` (2026-11-13): den
kræver et ordforråd for `estate.slags` og en relation »hører under«. Redaktionen er uændret.

Fase 7b giver besiddelsen sin side efter tegningen »Gods · Clausholm«: brødkrumme, ejerrækken kronologisk efter
periodens første årstal med perioden, som bogen skriver den (kun de ydre parenteser fjernet), ejerens leveår og linje,
ejere uden årstal for sig, kilde og et sidefelt med billeder og kort, når de findes. Samme person i flere udgaver er én
række, når perioden er den samme (også med anden bindestreg); »N ejere i Aarbogen« tæller personer, ikke relationer.
Ejere, læseren ikke kan se, udelades i stedet for at stå som »#id«. En fejlet hentning og et ukendt id siges med ord.
Klient-only; ingen DDL.

## 2026-11-13 — webredesign fase 6: Er vi i familie? kan deles, og søgesiden får filtre

`/slaegtskab?a=<id>&b=<id>` bærer de to personer, så et resultat kan deles og åbnes direkte (alias-id'er kanoniseres;
et ukendt id siges ved feltet). Hver plads har sin egen personvælger med leveår og linje, og »Byt om«. Resultatet viser
etiket, fælles ane, antal slægtled og »sandsynligvis«, når vejen går gennem et formodet eller omstridt led; vejen trin
for trin er links til personsiderne med fælles ane, første og anden person mærket og usikre led stiplet med ordet.
Flere linjer vælges med »Vej 1 af N«. Ingen fælles ane hedder »Aarbogen viser ingen forbindelse«. Slægtskab har ikke
længere personpanelet. »Indtast kode« (levende) venter på åbent punkt 3.

Fase 6b gør `/soeg` til en egen søgeside: søgeord og filtre i adressen (`q`, `type`, `linje`, `fra`, `til`, `sort`,
`bm`), personer og godser, søgeordet fremhævet, når det står bogstavret i navnet. Levetid: en person tæller med, når
levetidens spænd rører perioden; en usikker dato tæller i hele sin bredde (`aarSpaend`: »† 1406/1410« → 1406–1410,
»s.å.« opløst mod fødslen), et manglende endepunkt regnes 100 år fra det kendte, og personer uden årstal tælles for
sig. Ingen træffere giver »Mente du …?«; med træffere vises »Andre stavemåder« (Reventlow ↔ Reventlou), som
navnefoldningen ikke gør ens. Uden søgeord er siden personregistret, 25 ad gangen. Klient-only; ingen DDL.

## 2026-11-13 — webredesign fase 5: slægtens forside, panelet som genvej og stamtræet i rækker

Fase 5a (#334) gør `/slaegt/<slug>` til slægtens forside: våben (udskiftelig fil; ingen autorisation, jf.
`decisions.md` 2026-11-13), indledning med kilde og »Læs hele indledningen«, linjerne med antal, stamfader og
linjeindledninger, »Redaktionen foreslår« (kun ved fastgjorte portrætter) og feedet; våbnet i sepia er mærket i
slægtsbjælken, registret og på personsiden. Fase 5b (#336) gør stamtræets panel til en genvej (resumé + »Åbn
personsiden«); livsrejsen, »Det er mig« og »Vis i præsensliste« står nu på personsiden. Fase 5c tegner stamtræets
fokusvisning i rækker — forældre (»Mor ikke angivet i bogen«), hele søskendeflokken (vandret rulning, piletaster),
alle ægteskaber og børn pr. ægteskab, når data angiver det — med usikre led stiplet og med ordet; på smal skærm
mobiltegningens layout med synlige pile og uden panel. Linjesider og romertal venter på åbent punkt 1; Anespor er ikke
bygget. Klient-only; ingen DDL.

## 2026-11-12 — 2018-20's fødsler og dødsfald bundet til bogens post i prod

509 fødsler og dødsfald i 2018-20 viser nu »DAA 2018-20, s. N · <post>« i stedet for kun »DAA 2018-20«, fx Conrad
(392) ved født og død. Regel `dato-markoer-v2` fjerner datomarkøren pr. prædikat (`*`/`f.` ved fødsel, `†` ved død),
så modellens forslag kan sammenlignes med importens dato. Tre ceremonier i prod med hver sin GO: DDL, normalisering
(565 versioner) og kontrol + binding (stikprøve 20/20 `B`, 489 maskinelt, 509 bindinger, 0 tabt). Kilde 1's
koordinat-rækker: fødsler 67 → 334, dødsfald 88 → 330. Læserkaldet er uændret hurtigt (største median 137 ms).
59 skrivemåde-forskelle står `proposed`; del 2 er ikke besluttet. Detaljer i `database-current-state.md` §28 og
`docs/evidensbaseret-genimport/dato-bindinger-2018-20-prod.md`.

## 2026-11-12 — webredesign fase 0–4: ny URL-grammatik, personside og hovedside med feed

Webfladen er bygget om efter overdragelsen (`docs/design/2026-11-12-webredesign-overdragelse.md`), én PR pr. fase med
designtour før/efter. Fase 0 (#323) rettede fejl fundet i touren. Fase 1 (#325) samlede farver, skrifter og afstande i
`@daa/theme` med selvhostede skrifter. Fase 2 (#327) gav adresser under `/slaegt/<slug>` (stamtræ, godser, våben,
præsensliste), nyt sidehoved med Slægter-vælger, slægtsbjælke og søgesiden `/soeg`; gamle stier viderestilles. Fase 3
(#328) gav personen sin egen side `/person/<id>` med etiket fra bogens nummer, udgavevælger, embeder, godser og kilder;
stamtræets panel linker dertil. Fase 4 gør hovedsiden til »Slå op i Aarbogen«: personsøgning, slægtsregistret og feedet,
som nu deler seks blade ud ad gangen bag »Vend seks blade mere« i stedet for uendelig rulning. Personkortene viser bogens
nummer som kilde (§), og den nye korttype »Nævnt i Aarbogen« viser højst én person pr. seks blade, som bogen nævner uden
offentlig tekst, titel, embeder, godser, børn eller hændelser. Overskriften påstår ikke, at bogen intet mere skriver
(klienten kan ikke se upubliceret tekst). »Nyt i Aarbogen« er udeladt (ingen nyhedsdata). Klient-only; ingen DDL.

## 2026-11-12 — trin 6e-1 i prod: læseren viser valgt udgave forrest og den anden som note

Persondetaljen viser hver oplysning én gang i den valgte udgaves ord og kilde; den anden udgave står som note
(»✓ også i DAA 1939«, »DAA 1939 skriver: …«, »Kun i DAA 1939«). Én vælger styrer biografi, fakta og godser og åbner på
nyeste udgave med fuld biografi; ægtefæller uden biografi får et udgaveskift. Relative datoer opløses (dåb←fødsel,
begravelse←død) og vises ellers med bogens tekst. Ingen `record-`/`legacy-source:` i læseren. Klient-only (PR #318);
projektejeren rettede Conrads navnekonklusioner (255/392) i Redaktion. Browsertjek som anon OK; færdigbevis i
`docs/evidensbaseret-genimport/laeserflade-6e1-prod.md`. 6e-2 (læsbar 1939-etiket, koordinater, B6, Ziesendorf) følger.

## 2026-11-11 — trin 6d-3 i prod: 1939's ægteskaber bundet, dobbelt ægtefælle rettet, 1791 skjult

1939's relationer er gået gennem 5b-vejen med writerens profil som data (DDL: profiltabel, tekstfoldning,
ægteskabsnummer). 69 strukturelle bindinger for kilde 3 (68 ægteskaber, 46 maskinelt + 22 kontrolkort, og 1 forælder);
42 `samme_som` fra D-kortene fjerner den dobbelte ægtefælle (42 → 0); 1791 og 1795 er private. Kilde 1 (2018-20) er
uændret (K1-hashes ens i alle faser). Spor L (familiekilden slår modparten op kanonisk) blev deployet før ceremonien.
Codex-reviewet af runneren gav tre rettelser før prod (tabelsæt pr. kædeskridt, vagt før restore, preflight bundet af
GO). Slut-generalprøve fra den mergede commit og prod gik igennem uden stop; browsertjek som anon OK. Ubundne forslag og
fundet »hovedperson ukoblet, ægtefælle koblet« (Claus/Nicolaus) er backlog. Detaljer i `database-current-state.md` §27.

## 2026-11-10 — trin 6d-2b i prod: fire forkert tilskrevne 1939-tekster trukket tilbage

6d-2b blev indsnævret (decisions 2026-11-10). De tre mekanismer fra 6d-2a §9 ville næsten intet ændre for læseren, så
de fire synlige 1939-tekster uden egen post er i stedet trukket tilbage med den eksisterende redaktørhandling: 929
(mest Dosos post), 934 (en omtale i Hartvigs post), 1791 (et stykke af Conrads post) og 1795 (navnløs). Synlige
1939-narrativer 569 → 565. Ingen DDL; generalprøve inkl. fortrydelse på stand-in. De 38 tekstrettelser, de 6
grænsefejl og afstemningswriterens fejl er kendte begrænsninger. Levnspersonen 1791's to partnerskaber og de 29
records uden narrativbinding går til 6d-3. Detaljer i `database-current-state.md` §26.

## 2026-11-10 — trin 6d-2a i prod: oversigtsreglen og 1939's sidste identitetssager

Spec, plan, kode og runbook i PR #312 (slut-generalprøve på stand-in `6d2ae` fra prod-dump-kopien `975285af…`,
Codex-review af grenen og runneren). DDL (GO `41981aa8`): tre nye funktioner, ændrede biografilæsere og
`red_samme_som`. Data (GO `fb102458`): `samme_som` 1014 → 1048 og identitet for tre oversigtspersonas i én transaktion
(`T6D2A_OK kanter=1 identiteter=3 regel=11`). Fakta og koordinater uændrede; ingen ny biografi leveret til
oversigtspersoner. Tidsbudgettet blev brudt for biografilæseren med alle personer (12,7 → ≈25 s; personsidens kald
209-487 ms som anon), accepteret af projektejeren (decisions 2026-11-10). Detaljer i `database-current-state.md` §25.

## 2026-11-09 — trin 6d-1 i prod: 1939's placements og medlemskaber

Spec, plan, kode, runbook og beslutninger i PR #310 (generalprøve på stand-in fra prod-dumpet `1653c8f7…`, Codex-runde
på diffen og på den private runner). DDL (GO `c8f09536`) og data (GO `79609895`): 138 overskrifter fra bogen som
observationer, linjeskema med 8 grene, 528 af 1939's 592 records placeret med bogens egne koordinater (414 maskinelt,
114 via kort), 528 linjemedlemskaber på 1939-personerne, ledgeren 528 `mapped` + 48 `retained_legacy`, 528
publiceringer revalideret og 0 `stale`. Afledt B6: 441 komponenter bekræftet af begge udgaver. 2018-20 og læserens
1939-rækker er byte-ens; koordinat-RPC'en tager nu ≈1,25 s som anon (før ≈0,55 s; 6e retter). Detaljer i
`database-current-state.md` §24 og `evidensbaseret-genimport/placement-6d1-prod.md`.

## 2026-11-08 — trin 6c-3 i prod: 2018-20's A6b-rest, kildetekst og genbinding

Spec og plan i PR #305, kode PR #305 (DB-blok 6c-3a) og #307 (afstemningsværktøjet), runbook og beslutninger PR #308.
Codex' diffreview gav 2 fund: vinduesvagten er tilføjet i den private runner (bogmærker og tilmeldinger kan ikke
længere slettes lydløst af en fortrydelse), og kvitteringswriterens tilbagetræk-vagt er en kendt begrænsning til før
6m's K-sager. DDL (GO `432b5680`) og data (GO `1b94d057`): 10 tekstversioner, 58 nøgler forældet, 75 nye forslag,
16 bindinger kvitteret som 14 genbundet og 2 tilbagetrukket; ingen nye personas, narrativerne uændrede. Trin 6c er
afsluttet. Detaljer i `database-current-state.md` §23 og `evidensbaseret-genimport/kildetekst-revision-6c3-prod.md`.

## 2026-11-07 — trin 6m del 2 i prod: 1939's faktaforslag rettet efter bogen

Plan og kode PR #303. Ny skrivevej `red_ret_forslag` (DDL 6m-a, GO `78b268f0`) giver et forslag en ny `proposed`-version
med projektejerens læsning af bogen; bindingskontrollen er udskudt til commit, så genåbnede 6c-2-afgørelser genbindes
i samme transaktion. Ceremoni A (GO `9b8c7c0b`): 93 forslagsversioner (VERSION 56, BIND 23, RET_OG_BIND 14),
14 påstande rettet efter bogen, 37 afgørelser bundet; bindinger 1.106 → 1.136, rettelser 83 → 97, `k1` uændret,
`verify-a` grøn. Trin 6m er afsluttet. Detaljer i `database-current-state.md` §22.

## 2026-11-07 — trin 6m del 1 i prod: 268 af 1939's narrativer rettet efter bogen

Spec #299, plan #300, kode PR #301. En model (Opus-underagenter, decisions 2026-11-05) gennemgik alle 592 poster og
2.774 forslag mod bogens sidebilleder; projektejeren godkendte 606 rettelser af læserteksten; ceremonien
(GO 6m-B `2351fc44`) reviderede 268 narrativer med `state_sha256`-værn og efterkontrol over alle 563 bundne narrativer
(`afvig=0`). Klausuler, forslag, afgørelser og bindinger er uændrede. Detaljer i `database-current-state.md` §21.

## 2026-11-02 — 6b's ceremoni C i prod efter retning 2: 1939's 553 personas har identitet

Prod-kørsel efter `docs/runbooks/trin6c1-prod.md` »Ceremoni C«, repo `c8d1e2a2` (PR #293), kørt af projektejeren med
`~/.private/5ab-overfoersel/28-trin6c1-c.sh`. Tre ceremonier (DDL, control, C); detaljer i `database-current-state.md`
§20. Trin 6c-1 er dermed afsluttet.

- **C's DDL (GO 6c1-C-ddl `9ec87157`):** retning 2's funktioner; `T6C1_R2_APPLY_DDL_OK foer=enig efter=auto`, 21,4 s.
  Funktionsaftrykket afviger fra øvelsens, fordi det også dækker rettighederne (`proacl`), og ejeren er `postgres` i
  prod mod den lokale rolle på stand-in'en; definitionerne alene er byte-ens med øvelsens (`d098d380…`).
- **Control (GO 6c1-C-control `0e4e5cc4`):** kandidatkørsel `8d2ab8a4`, input og kandidater som øvelsen
  (`7f783822…`, `a2e80259…`), 124 kort.
- **Kortgennemgangen:** projektejeren afviste de renderede tekstark som ubrugelige (kun fornavn, »?–?« og en intern
  record-id). Et lokalt kortværktøj uden for repo'et (`28-c-kort.sh`: læse-kun kontekst fra prod → HTML med bogens
  tekst omkring posten, side, forældre/ægtefælle/børn; svarene flettes ind i de bundne ark) erstattede arbejdet i
  tekstfilerne. Svar: 123 S, 1 F (en oversigtspost om linje B bundet til barnebarnet), 0 U; stikprøven 20 af 20 S.
- **C (GO 6c1-C `df185473`):** 553 identiteter (454 `publication_binding`, 98 `human` S, 1 `human` F →
  `unresolved`); `afventer=0`, `koe_efter=563`, eksisterende og publiceringstilstand uændret; replay
  `already_applied`; `T6C1_APPLY_C_OK tilstand=c tal=2774,494,560,0`. 159 s (326 s inkl. dry-run).
- **Fund:** 13 af 1939's 576 personer har en tom navnepåstand (navnet tabt ved den oprindelige indlæsning); 10 stod på
  kortene. Rettes efter C med nye navnepåstande.

## 2026-11-02 — Trin 6c-1 i prod: forslagswriteren følger helpost-reglen (DDL) og 1939's 2.774 forslag (data)

Prod-kørsel efter `docs/runbooks/trin6c1-prod.md`, repo `20fc2278` (PR #290, #291), kørt af projektejeren med
`~/.private/5ab-overfoersel/27-trin6c1.sh`. To ceremonier; detaljer i `database-current-state.md` §19. 6b's ceremoni C
(identiteterne) venter på retning 2.

- **Kode:** PR #290 (DB: forslagswriteren vælger helposten med helpost-reglen og profilens helpost-slags; profil
  `daa-1939-interpretation-proposal-v1`), #291 (scripts: runnerens hygiejne, prompt 1.1.0 og profil `daa-1939-v2`,
  eligibility-politikken `exclusion-1939-v1`, runner-inputtets eksport for 1939, målingen). Modelkørslen af de 500
  `eligible` poster skete lokalt 2026-11-01 (pilot: `docs/evidensbaseret-genimport/runner-1939-pilot.md`).
- **Ceremoni A (GO 6c1-A `9c69fec2`):** dump før `daa-prod-20261101221444-6c1.dump` (sha `198712b4…`, ekstern
  `1eff634a…`); `T6C1_APPLY_A_OK tilstand=a`, 22,5 s, 2018-20 uændret.
- **Rådgiver:** intet fund på blokkens objekter (kun den private writer); øvrige fund er de kendte fra før.
- **Ceremoni B (GO 6c1-B `2a2ba22b`):** manifest 494 elementer = øvelsens; dump før
  `daa-prod-20261102060018-6c1.dump` (sha `fc15557a…`, ekstern `3f871040…`); eligibility-ledgeren genberegnet mod prod
  før og efter skrivningen, byte-ens med den bundne; `T6C1_APPLY_B_OK forslag=2774 poster=494 status=finalized
  tilstand=b`, 254,2 s (525,9 s inkl. dry-run); kanonisk lag uændret; forslagsdigest `8eadf701…` = øvelsens; replay
  `already_applied`; `T6C1_MAAL_OK tilstand=b`, `k1` uændret.
- **Ydelse:** mange små writer-kald ca. 25× stand-in'en, store enkeltforespørgsler ca. 3× (som 6b-B).

## 2026-11-01 — Trin 6b i prod: publication-operationer (DDL) og 1939's 555 personas (data)

Prod-kørsel efter `docs/runbooks/trin6b-prod.md`, repo `dcae5b34` (PR #285-#288), kørt af projektejeren med
`~/.private/5ab-overfoersel/26-trin6b.sh`. To ceremonier; detaljer i `database-current-state.md` §18. Ceremoni C
(identiteterne) venter på 6c's runner.

- **Kode:** PR #285 (DB: publication-operationer, kontrol, C's fortrydelse, finalize-trigger), #286 (scripts:
  manifest, B-runner), #287 (C kan genkøres efter fortrydelse; køvagten kalder kun fortrydelsestjekket for ventende
  personas), #288 (slutøvelse på `main`: A, manifest 555, B 555/0, fortryd-b og B igen).
- **Ceremoni A (GO 6b-A `3a36017a`):** dump før `daa-prod-20261101112742-6b.dump` (sha `075213af…`, ekstern
  `7bf2937d…`); `T6B_APPLY_A_OK tilstand=a`, 16,3 s, 2018-20 uændret.
- **Rådgiver:** kun de 5 forventede `authenticated`-fund på de nye `public.red_*`; ingen `anon`-fund, ingen nye tabeller.
- **Ceremoni B (GO 6b-B `1c8aade5`):** manifest 555 elementer, indhold `36dfa422…` = øvelsens; dump før
  `daa-prod-20261101122034-6b.dump` (sha `56f9a466…`, ekstern `56f905df…`); første kørsel stoppet af en SFTP-timeout
  før databasen; anden kørsel `T6B_APPLY_B_OK personas=555 identiteter=0 status=finalized tilstand=b`, 143,4 s inkl.
  dry-run; webkøen uændret (8), narrativernes publiceringsstatus uændret, replay `already_applied`; `T6B_MAAL_OK
  tilstand=b`, `k1` uændret.
- **Runbook:** dumpets `tabeller=` tæller tabeller og sekvenser (132, ikke 98); de målte prod-tider er indført.

## 2026-10-30 — Trin 6a i prod: helpost-regel og kildetekst-revision (DDL) og 1939's klausuler (data)

Prod-kørsel efter `docs/runbooks/trin6a-prod.md`, repo `e9a289cf` (PR #281-#283), kørt af projektejeren med
`~/.private/5ab-overfoersel/25-trin6a.sh`. To ceremonier; detaljer i `database-current-state.md` §17.

- **Kode:** PR #281 (DB: helpost-regel, 1939-klausulregler, `private.write_source_text_revision` med READ COMMITTED-vagt
  og `FOR UPDATE`-låse, genkørsel af forslag), #282 (scripts: eksport, manifest, B-runner, samtidighedstest i CI med ren
  ASCII-tekst, fordi R-workere uden `LANG` escaper `ø` på Linux), #283 (slutøvelse på `main`: B-tallene 912/687/225
  forudsagt fra manifestet og ramt; runnerens lydløse stop ved `pipefail` fundet og rettet).
- **Ceremoni A (GO 6a-A `035a4bcc`):** dump før `daa-prod-20261030194417-6a.dump` (sha `8239daf1…`, ekstern
  `92771e2b…`); `T6A_APPLY_A_OK funktioner=12 profiler=2 view=t`, blok 3 s, 2018-20 uændret.
- **Ceremoni B (GO 6a-B `a0524bcd`):** eksport 584 helposter / 8 uden; manifest `3ee3d328…` byte-ens med øvelsen; dump
  før `daa-prod-20261030221325-6a.dump` (sha `352b54a5…`, ekstern `5af5dbbf…`); `T6A_APPLY_B_OK k3_klausuler=912
  k3_poster=584 k3_afventer=687 k3_flagget=225 k3_batch=1 status=finalized committed=TRUE sekunder=150.6`; kanonisk
  lag uændret, replay `already_applied`; `T6A_MAAL_OK tilstand=b`.
- **Ikke anvendt:** kildetekst-revisionen er deployet, men ubrugt indtil A6b-resten i 6c.
- **Rådgiver:** ét fund på et 6a-objekt, det forventede (`red_apply_reimport_source_text_revision` kan kaldes af
  `authenticated`, som de øvrige `red_apply_reimport_*`); ingen nye tabeller, ingen `anon`-fund.

## 2026-10-29 — 5c-2 + B11 i prod: læseren ser placering og fakta med kilde (DDL, ingen data)

Prod-kørsel efter `docs/runbooks/5c2-b11-prod.md`, repo `bd86d833` (PR #275-#277), GO 5c2 `bb1678f9`, kørt af
projektejeren med `~/.private/5ab-overfoersel/24-5c2-b11.sh`; dump før skrivning `daa-prod-20261029180320-5c2.dump`
(sha `0e988082…`, ekstern `age`-kopi `eb1ec566…`).

- **DDL:** `assertion_binding_current`, `public_person_facts`, `public_person_source_coordinates` (blok `97a69759…`).
  Klienten (#277) viser fakta med tre kildevisninger og linjehovedet fra placement. #277 blev merget før ceremonien.
- **Afbrudt:** målingen efter stoppede på prods `statement_timeout` (2 min). Vej A (decisions 2026-10-29): #278 hæver
  grænsen lokalt i målingen; RPC-gaten kalder fakta én person ad gangen (anon: 3 s). Vej B (set-baseret bindingstjek)
  i trin 6.
- **Efter:** `C2B11_MAAL_OK tilstand=efter`; `C2B11_DIFF n=37 noegler=ens genparitet=ok`; `RPC_GATE … resultat=OK`
  (1.113 koordinater, 6.473 fakta, 622 bundet). Browsertjek som anon: alle ja.
- **Rådgiver:** `ADVISORS_TRINB_OK nye=2 forsvundne=0` — ingen nye fund.

## 2026-10-28 — A6b i prod: 10 narrativer får de beskårne prosalinjer (ingen DDL)

Prod-kørsel efter `docs/runbooks/a6b-narrativ-revision-prod.md`, repo `39a812f7` (`main`, PR #273), GO a6b `5522a891`,
kørt af projektejeren med `~/.private/5ab-overfoersel/23-a6b.sh`; dump før skrivning
`daa-prod-20261028224757-a6b.dump` (sha `58351421…`, ekstern `age`-kopi `84b9d988…`).

- **Afgrænsning:** decisions 2026-10-28 — narrativerne nu; kildetekst og klausuler for de 11 poster i trin 6 (ingen
  skrivevej for helpost-tekst; `clause_revision` kan ikke tilføje tekst og afviser 74 fortolkninger). III-129 urørt.
- **Kode:** `segment.py` profil `2018-20-v2` (kun sidehoveder fjernes; v1 frosset og byte-identisk med `main`),
  `build_narrative_revision_manifest.py`, `fix_a6b_maal.sql`, `fix_a6b_narrative_revision.sql`; segmenteringstestene i CI.
  To Codex-runder (plan NO-GO 6 fund, diff NO-GO 3 fund), alle afvejet og rettet.
- **Før:** `A6B_MAAL_OK tilstand=gammel events=3314 change_sets=2069 change_events=9222`.
- **Skrivning:** `B1_A6B_OK`; `A6B_OK retning=frem revideret=10 ubundet=1 change_sets=10 go=5522a891`.
- **Efter:** `A6B_MAAL_OK tilstand=ny events=3324 change_sets=2079 change_events=9232`; øvrige narrativer uændrede.

## 2026-10-28 — Review trin B i prod: fire funktionsrettelser (DDL) og første eksterne dumpkopi

Prod-kørsel efter `docs/runbooks/review-trin-b-prod.md`, repo `f3850eec` (gren `fix/review-trin-b`), GO trinb
`33f99750` (= øvelsens), kørt af projektejeren med `~/.private/5ab-overfoersel/22-trin-b.sh`; dump før skrivning
`daa-prod-20261028184913-trinb.dump` (sha `e253f352…`).

- **Forarbejde:** `age`-nøgle og SFTP-nøgle-login hos projektejerens udbyder sat op (B1). Øvelse på en genskabt kopi af
  prod efter 5c-1: alle afvisninger, blokken idempotent, fuld `db-verify` grøn, fortrydelse af de fire funktioner prøvet.
- **Før:** `MAAL_TRINB_OK ddl=foer`; `ADVISORS_TRINB_OK nye=2`.
- **Ekstern kopi:** `EKSTERN_TRINB_OK … rundtur=ok`; prøvegendannelse `PROEVE_TRINB_OK … personer=1811`.
- **DDL:** `DDL_TRINB_OK` (1d.3b-01, 1d.1-03, 1d.1-02, 1d.1-04); måling 0/0/0 før og efter, ingen data ændret.
- **Efter:** `MAAL_TRINB_OK ddl=efter`; `ADVISORS_TRINB_OK nye=2 forsvundne=0`.

## 2026-10-27 — #150 trin 5c-1 i prod: placement og membership for 2018-20 (DDL + data)

Prod-kørsel efter `docs/runbooks/150-placement-prod.md`, repo `8ac893c5` (PR #269), GO 150 `3e69560f`, kørt af
projektejeren med `~/.private/5ab-overfoersel/21-150-5c.sh`; dump før skrivning `daa-prod-20261027124656-150.dump`
(sha `df49373f9fa7…`).

- **Forarbejde:** kontrolark 20/20 mod PDF'en (efter én rettelse af en forvekslet post, II-1) og 6 kuld-grupper
  godkendt (J) → `APPROVALS_OK kontrol=20 godkendt=37`. Endelig øvelse på frisk stand-in `_5cf` med de bundne filer:
  samme kvitteringer som prod, 77 s.
- **Før:** `MAAL_150_OK ddl150=foer fase=foer`; `ADVISORS_150_OK nye=1` (#248's `relation_reopen`).
- **DDL:** `DDL150_OK`; derefter `ddl150=efter fase=foer` og `ADVISORS_150_OK nye=2` (+
  `private.legacy_placement_disposition`, med vilje).
- **Data:** `FIX150_OK headers=266 placements=580 ledger=1167 memberships=576 revalideret=530`; længste sætning 39,5 s
  under prods 2 min.
- **Efter:** `MAAL_150_OK ddl150=efter fase=bundet`. Opfølgning: V-82..V-92 (barn i forælderens slægtled) står
  uafklaret; 5c-2 skifter læserne.

## 2026-10-26 — #248 rute A i prod: genåbning ved familieskift (DDL + data)

Prod-kørsel efter `docs/runbooks/248-genaabning-prod.md`, repo `db67fb17` (PR #267), GO 248A `d910500c`
(= øvelsens), kørt af projektejeren med `~/.private/5ab-overfoersel/20-248-a.sh`; dump før skrivning
`daa-prod-20261026152510-248a.dump` (sha `ea28e0d8c467…`).

- **Før:** `MAAL_248A_OK ddl248a=foer fase=efter`; `ADVISORS_248A_OK nye=0 forsvundne=0`.
- **DDL:** genåbnings-blokken (tabel `private.relation_reopen`, RPC `red_genaabn_relation_interpretation`, vagten i
  `relation_binding_state`, `post_rivals` i `spouse_exception_projection`) i én transaktion: `DDL248A_OK`; derefter
  `ddl248a=efter fase=efter` og `ADVISORS_248A_OK nye=1` (netop `rls_enabled_no_policy|private.relation_reopen`, med vilje).
- **Data:** de to ægteskaber (person 94, 4°; person 286, 2°) genåbnet, afgjort og bundet til familie 65 og 194:
  `FIX248A_GENAABN_OK genaabnet=2 afgjort=2 bundet=2`.
- **Efter:** `MAAL_248A_OK ddl248a=efter fase=bundet` (1 gældende binding på den rigtige familie, 1 kilderække på
  hver familie, søskendeægteskaberne urørte, 1 række i `relation_reopen` pr. ægteskab). Ingen fortryd-vej for data.

## 2026-10-26 — #248 skridt 1 i prod: to navnefælle-ægtefæller afgjort igen

Prod-kørsel efter `docs/runbooks/fix-248-identitet-prod.md`, repo `1f02d436` (PR #265), GO 248 `cc3d684e`
(= øvelsens), kørt af projektejeren med `~/.private/5ab-overfoersel/19-fix-248.sh`; dump før skrivning
`daa-prod-20261026124140-248.dump` (sha `8d17f579efc0…`).

- **Måling før:** `FIX248 fase=foer` (begge sager: identitet v1 til navnefællen, én gældende binding på den forkerte
  familie, 2 kilderækker der, 0 på den rigtige).
- **Rettelse:** Iwan Reventlows (94) 4° afgjort igen fra 624 til 625, Abel Reventlows (286) 2° fra 744 til 745, med
  `red_afgoer_source_persona` og GO 248-arkets kontekst (`FIX248_IDENTITET_OK identiteter=2 bindinger_ophoert=2
  soeskende_uroert=2`). Kun data, ingen DDL.
- **Måling efter:** `FIX248 fase=efter`: identitet v2, tilstanden på familie 65/194, 0 gældende bindinger, søskende-
  ægteskabernes binding uændret, 1 kilderække tilbage på familie 64/193 og 0 på 65/194.
- **Følge:** de to ægteskaber står `accepted` uden binding, indtil genåbning ved familieskift (rute A) er i prod;
  #248 holdes åben.

## 2026-10-26 — GO 2's ene dubletægteskab rettet i prod

Opfølgning i `docs/runbooks/fix-240-dobbeltfamilier-prod.md` (afsnittet efter trin 9), repo `82039701` (PR #263),
GO 240 `ebffa718` (= generalprøvens), kørt af projektejeren med `~/.private/5ab-overfoersel/18-fix-240.sh`.

- **Måling før:** `MAAL_240_OK ddl151=efter fase=bundet` (sha `576215b99bfe…`, uændret siden #240), `DUBLET_GO2
  fase=foer`.
- **Rettelse:** ægtefællen afgjort igen til familiens post 753 med `red_afgoer_source_persona`; ægteskabet afgjort og
  bundet til familie 202 (`DUBLET_GO2_OK identitet=753 decided=1 promoted=1`). Kun data, ingen DDL.
- **Måling efter:** `MAAL_240_OK ddl151=efter fase=bundet` (samme sha, #240 uberørt), `DUBLET_GO2 fase=efter`.
  GO 2's bindinger er dermed 253, som oprindeligt forventet (252 + 1; decisions 2026-10-25, afgørelse A).

## 2026-10-26 — #240 og dubletreglen i prod

Prod-session efter `docs/runbooks/fix-240-dobbeltfamilier-prod.md`, repo `34a016f2` (PR #261), GO 240 `9e7bfa20`,
kørt af projektejeren med `~/.private/5ab-overfoersel/18-fix-240.sh`.

- **Måling før:** `MAAL_240_OK ddl151=foer fase=pre` (sha `2b1388057151…` = generalprøvens); dump
  `daa-prod-20261026072444-240.dump` (13,56 MB).
- **Dubletreglens DDL (#260):** blokken sidst i `db-migrations.sql` (sha `f2a786da…`) i én transaktion, `DDL151_OK`;
  fingeraftrykket for de 4 funktioner = generalprøvens. Data uændret (`fase=pre`, samme sha).
- **#240:** de 5 par samlet i familien med børn som change_set 2142 (`SAML_240_OK`): 5 tomme familier fjernet, 6 noter
  og 4 vielsespåstande (med citat) flyttet. Derefter de 7 ægteskaber fra 2018-20 afgjort og bundet til den samlede
  familie (`AEGTESKABER_240_OK decided=7 promoted=7`).
- **Måling efter:** `MAAL_240_OK ddl151=efter fase=bundet` (sha `576215b99bfe…` = generalprøvens).
  Rådgiveren: `ADVISORS_240_OK nye=0 forsvundne=0`.
- **Kendte følger:** 2018-20's kontrolkørsel beregnes nu som `failed` (`kandidatinput_aendret`; brugt op, decisions
  #240 punkt 4); par 2's vielse og noter er ikke længere offentlige. Det ene ægteskab, der i GO 2 blev stående
  efter den gamle dubletregel, er ikke omfattet og afgøres separat.

## 2026-10-25 — #151: 5a+5b's data i prod (GO 2)

Data-ceremonien efter `docs/runbooks/transfer-5ab-data-prod.md`, repo `8f52969d`, kørt af projektejeren.

- **Pakken:** arbejdskørsel 3 på en ICU-restore af D1 (`PACK_OK` `46f5d1e5…`, 25 skridt), `CONTENT_OK same=8827
  allowed=51` efter afgørelse A (252 bindinger, ikke 253; decisions 2026-10-25), genspilsprøve `REHEARSAL_OK`.
- **Første forsøg (GO 2 `d66e19f8…`):** skridt 1-2 skrevet, stop ved skridt 3 (`STATEMENT_TIMEOUT`). Prod afbryder
  enkeltsætninger efter 2 min (4.4's G7); 5ab-runneren manglede forhøjelsen, og lokale baser har ingen grænse.
  Den private `lib.zsh` sætter nu `statement_timeout = '15min'` for hvert skridt og stopper med `TIMEOUT_NOT_SET`,
  hvis værdien ikke når sessionen. Bevist på en stand-in med samme grænse (gamle bytes: samme stop; nye: genoptagelse
  til `REPLAY_OK` + `VERIFY_OK`), derefter `RUNNER_OK`, genspilsprøve (771 s), ny GO 1-hashfil og ny GO 2-fil.
- **Genoptagelse (GO 2 `4bd78fa9…`):** fra `PARTIAL` ved skridt 3 (231 s i prod) → `REPLAY_OK steps=25`,
  `VERIFY_OK measure_sha256=92a609f5…`, `ADVISORS_DATA_OK nye=0`, webtjek, `FREEZE_END_OK mode=verify`.
- **Kilde 1 (2018-20):** bindinger 622 → 874, `public_family_sources` 0 → 252, personas og identiteter 587 → 832,
  0 nye personer. Skrivepausen fra 2026-10-22 er slut.

## 2026-10-22 — #151: værktøj til data-ceremonien for 5a+5b (plan B1)

Implementeret efter planen `2026-10-22-trin5ab-overfoersel-b1-vaerktoej.md` på `docs/151-5ab-overfoersel-b1`.

- **Digests:** `transfer_5ab_keymap.sql` (nøglekort), `transfer_5ab_digests.sql` (21 lag; `mode=rows`, `mode=unmapped`),
  `transfer_5ab_untouched_hash.sql` (uberørt og andre kilder) og `transfer_5ab_guards.sql` (nye personer, nummerrettelser,
  bogens »N°«). Alt læse-kun.
- **Skridt-SQL:** `transfer_5ab_step_{profile,decide,bind,disposition,reject,candidates,control,corroborate}.sql` med
  fælles ind- og udgang; eksplicit aktør; `relation_batch_apply.sql` har fået en fejlkrog mellem sine to transaktioner.
- **Python:** `identity_queue_sheet.py` (køens ark), `transfer_answers.py` (svaroverførsel), `transfer_steps.py` (pakken).
- **Tests i CI:** `test-transfer-5ab-digests.sh`, `test-transfer-5ab-steps.sh`, `test-transfer-5ab-del1-steps.sh` og tre
  pytest-filer. Beslutning: decisions 2026-10-22. Prod er uændret.

## 2026-10-22 — #151: 5a+5b's DDL i prod (GO 1)

Ceremonien efter `docs/runbooks/transfer-5ab-ddl-prod.md`, repo `7c645632`, kørt af projektejeren.

- **Fase 0 og D0** (læse-kun): skrivepause, preflight (`locale_compared=true`; DDL-rolle `postgres`, 48 skema-defaults i
  `public`, global række lukker `PUBLIC EXECUTE`), D0 12,8 MB verificeret ved fuld lokal restore.
- **Rehearsal på D0:** første kørsel stoppede på `LOCAL_PARTS_CHANGED (acl, over apply)`: den lokale DDL-rolle manglede prods
  globale funktionsrække, så `db-rls.sql` oprettede den lokalt (i prod findes den). Emuleringen i den private `lib.zsh`
  kopierer nu også den globale række; derefter `REHEARSAL_OK` (apply 1 s, open_exec 26/0/27/0, fortrydelse `0|16`).
- **Sikkerhedsrådgiver:** MCP-connectoren ser ikke DAA-basen, så `supabase db advisors` køres via det nye private
  `08-advisors.sh`. Prod før = rehearsal før (48 linjer identiske); forventet og målt: 12 nye `rls_enabled_no_policy`
  (de 12 nye `private`-tabeller). CLI'en dækker færre lint-typer end dashboardet (fx ikke
  `authenticated_security_definer_function_executable`).
- **GO 1 → `DDL_OK`** (fra `PRE`, `DATA_DELTA_OK changed=3 new=12`), `DDL_VERIFY_OK advisors=ok`, D1 13,1 MB verificeret.

## 2026-10-21 — #151: DDL-ceremonien for 5a+5b-overførslen (plan A)

Implementeret efter planen `2026-10-21-trin5ab-overfoersel-a-ddl.md` på `docs/151-5ab-overfoersel-a`.

- **Repo:** `transfer_catalog_fingerprint.sql` og `transfer_acl_fingerprint.sql` (portabel og prod-lokal del),
  `transfer_table_hashes.sql`, `transfer_ddl.py` (afbrudsfiler, fortrydelsens DROP-liste, datadelta) og
  allow-listen for DDL'ens datadelta. Tests: `test_transfer_ddl.py` og `test-transfer-fingerprints.sh` i CI;
  `test-transfer-5ab-ddl-upgrade.sh` kun lokalt (fra prods træ `b42266e`).
- **Privat ceremoni** (`~/.private/5ab-overfoersel/`) bygget og øvet på stand-in: fase 0, D0/D1 med check-restore,
  rehearsal, DDL, probe og fortrydelse. Runbook: `docs/runbooks/transfer-5ab-ddl-prod.md`.
- **Beslutning:** 5a's 31 kalibreringsafgørelser overføres ikke (decisions 2026-10-21). Prod er uændret.

## 2026-10-21 — #151: id'er af indholdet (forudsætning for overførslen af 5a+5b)

Implementeret efter planen `2026-10-21-trin5ab-indholds-id.md` på `feat/151-indholds-id`.

**Indhold:**
- **Hjælper:** `private.content_uuid(kind, key)` oven på `private.deterministic_uuid`; `kind` og `key_version` adskiller arter og nøgleversioner.
- **8 rækkearter med id af indholdet:** ægtefællepersona og omtale (`write_relation_persona`), identitetshændelse (`decide_source_persona_identity`, alle oprindelser), kandidatkørsel og kandidat (`red_record_identity_candidates`), kontrolkørsel, stikprøve og forældrekort (`red_register_identity_control_run`). Kollision ⇒ `DETERMINISTIC_ID_COLLISION: <art>`, også når den opstår som `unique_violation`.
- **Trækning efter indhold:** `control-sample-v2` og `control-display-v2` (erratum til 5b-spec'ens §23.3 pkt. 4).
- **Arkværktøjer:** 2b-i's `O`-linjer nøgles på fortolkningsnøgle og version (`spouse-exception-rows-v2`; v1 afvises med `SHEET_CONTRACT_UNSUPPORTED`/`SHEET_LINE_INVALID`); v3-arket viser ikke længere datoen for den tidligere afgørelse; kontrolarkets rækkefil har en total rækkefølge; tekstsortering med `COLLATE "C"` og låst `TimeZone`/`search_path`.
- **Migration:** én afsluttende blok i `db-migrations.sql`; CI-paritet mellem ren `schema.sql` og migreret base (`tests/sql/inspect-5ab-function-parity.sql`).

**Bevis (lokalt, ikke prod):**
- Hovedtesten `tests/sql/test-indholds-id-determinism.sh`: samme kæde i to baser (C mod ICU-`da`, UTC mod Pacific/Chatham, forskellig forhistorik). Rød mod den gamle kode (alle 8 arter og alle artefakter afveg), grøn efter.
- Opgradering fra prods træ `140a17b` med migrationerne to gange: 5a/5b-SQL-testene, hovedtesten og db-verify grønne (`tests/sql/test-indholds-id-upgrade.sh`).

Ikke deployet; deployes i overførslens DDL-ceremoni.

## 2026-10-20 — #244: ægteskabsnumrene efter skriverens vindue; 4 numre rettet på ark (#151)

Implementeret efter planen `2026-10-20-244-aegteskabsnumre.md` på `fix/244-aegteskabsnumre`.

**Indhold:**
- **Rodrettelse:** `private.relation_marriage_ordinals` finder påstandens placering med `private.relation_ordered_windows` (samme vindue som skriveren). Årsagen var en parentes midt i klausulen, ikke en overskreden klausulgrænse.
- **Værn:** `private.relation_book_ordinal` læser bogens »g. N°«/»gift N°«; `write_relation_persona` afviser med `…_ORDINAL_BOOK_MISMATCH`, og regelen i `relation_persona_extract_v3.py` giver `U nummer_modsiger_bog`.
- **Rettelse:** tabellen `private.marriage_ordinal_correction` (tilføj-kun) og skriveren `red_ret_aegteskabsnummer`, der skriver en ny ægtefællepart med `origin='ordinal_correction'`. Arket `relation_ordinal_sheet.py` med projektionen `red_marriage_ordinal_correction_input`.

**Bevis i restore (ikke prod):**
- 4 numre rettet via et hash-bundet ark med 4 linjer; 4 genbindinger i samme familie.
- 0 kanonisk delta, `family_member.ordinal` uændret, negativtest 6/6 afviser.

**Kendt begrænsning:** prod-genspil af de autoriserede payloads kræver et valg i overførsels-spec'en.

Rapport: `docs/evidensbaseret-genimport/aegteskabsnumre-244-bevis.md`. Ikke deployet.

## 2026-10-20 — trin 5b del 2b-iii: børneflokkene binder til familien (#151)

Implementeret efter planen `2026-10-20-trin5b-2b-iii-boernehenvisninger.md` på `docs/151-5b-2b-iii`.

**Indhold:**
- **Parser:** `private.relation_child_ref` læser bogens børnehenvisning.
- **Regel:** `private.relation_child_rule` (`relation-child-v1`).
- **Writer:** `red_afgoer_relation_interpretation` får en børnegren, der kun kan bruges via arket og uden familie-id. `RELATION_CHILD_DEFERRED` er fjernet.
- **Binding:** `relation_binding_state` genberegner reglen mod familien, som den ser ud nu.
- **Læser:** `public_family_sources` giver `slags='boern'`.
- **Ark:** `relation_child_sheet.py` med projektionen `red_relation_child_sheet_input`.
- **Web:** viser børneflokkens kilde ved forælder og barn.

**Bevis i restore (ikke prod):**
- 12 bindinger (253 synlige kilderækker) og 12 børnekilder synlige for anonyme læsere.
- 0 kanonisk delta, og negativtest A-D afviser.
- 2 påstande står `proposed`.

**Fund:** en trykfejl i bogen.

Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-2b-iii-bevis.md`. Ikke deployet.

## 2026-10-20 — trin 5b: P-linjens forkerte ægteskabsfortolkning afvist i bevisbasen (#151)

Fortolkningen gik fra `proposed` v1 til `rejected` v2 gennem `red_decide_interpretation`. Kanonisk lag og læsning er uændrede. Se tilføjelsen »Efterfølgende« i `relationspersonas-5b-navneregel-v3-bevis.md`. Ikke deployet.

## 2026-10-20 — trin 5b del 2b-ii runde 2: navneregel v3 over de 12 `U`-ægteskaber (#151)

Implementeret efter planen `2026-10-18-trin5b-2b-ii-runde2-navneregel-v3.md` på `docs/151-5b-navneregel-v3`.

**Indhold:**
- **Navneregel v3** (`relation_persona_extract_v3.py`):
  - lukket titelliste med `rigs-`/`lens-`;
  - partiklerne und/zu/dem/genannt;
  - efternavnsbaseret partnertræf;
  - afkortningsvagt og løst dubletværn før D/N.
- **SQL-tvillingen** `private.relation_name_has_title`.
- **Persona-profil v3** med arkets hash i kvitteringen.
- **`write_relation_person_create`** afviser nu titel i navnet, forældet klausul og forældet fortolkning.
- **Ark v3** (`relation_marriage_sheet_v3.py`) med `navn:`-rettelse og `P`-linjer.
- **Læsefunktionen** `red_relation_persona_v3_input`.

**Bevis i restore (ikke prod):**
- Arket gav S 9 og U 3. P-linjen blev besvaret U, fordi fortolkningen er forkert, og den skal afvises særskilt.
- Kørslen gav 9 nye bindinger (241 synlige kilderækker) og 9 disponerede klausuler.
- 0 kanonisk delta, og negativtest A og C afviser.
- 0 nye personer: oprettelsen er stadig kun bevist på syntetiske data.

**Fund:** systemets ægteskabsnummer bliver forkert, når påstandens tekst rækker ud over klausulen. Det giver 4 falske ordinal-afvigelser, som rettes i en separat runde.

Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-navneregel-v3-bevis.md`. Ikke deployet.

## 2026-10-18 — trin 5b del 2b-ii: nye afdøde ægtefæller, de 14 ægteskaber og klausul-dispositionen (#151)

Implementeret efter planen `2026-10-17-trin5b-2b-ii.md` på `docs/151-5b-2b-ii`. Indhold:
- `family.id` som identity i fersk schema (migrationen løfter kun sekvensen);
- writer-operationen `relation_person_create` (ny afdød ægtefælle efter aldersreglen ≤ 1906, `staged`, `levende=false`) med ny identitetsoprindelse;
- persona-profil v2 med entydigt minimalt ordvindue og et hash-bundet ægteskabsark (`relation_marriage_sheet.py`);
- writer-operationen `relation_disposition` (regel identitet pr. aktør);
- en opgraderingstest.

Bevis i restore (ikke prod): arkets 14 linjer gav S 2 og U 12, efter at projektejeren rettede 10 af regelens forslag. Det gav 2 nye
bindinger (232 synlige kilderækker), 0 nye personer og 122 disponerede klausuler. 0 kanonisk delta, og negativtest A-F afviser.
Fundene til næste runde er titler inde i adelsnavne, partikler i partnersammenligningen, henvisningsår i aldersreglen og
klausulopdelingen. Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-2b-ii-bevis.md`. Ikke deployet.

## 2026-10-13 — trin 5b del 2b-i: genbinding, undtagelsesark for ægtefæller og køen afgjort (#151)

Implementeret efter planen `2026-10-12-trin5b-2b-i.md` på `docs/151-5b-2b-i`. Indhold:
- genbinding efter rettelse (2a-spec §11 pkt. 6, mulighed a) med den nye klassifikation `ordinal_beholdt`;
- hash-bundet undtagelsesark (`spouse_exception_sheet.py` over `private.spouse_exception_projection`);
- webkøen viser årsagen og hovedpersonens faktiske partnere;
- en opgraderingstest fra 2a's head.

Bevis i restore (ikke prod): de 31 ægtefæller fra 2a er afgjort, 22 via arket og 9 via køen (5 samme, 3 uafklaret,
1 ny person). 20 nye bindinger, så der nu er 230 synlige kilderækker. 0 kanonisk delta og 4 negativtests. 7 ægteskaber
fejler lukket på grund af dobbelte familier (#240). Efter Opus' kode-review er to fund rettet: strengsemantikken låst
og tomt ægteskabsnummer. Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-2b-i-bevis.md`. Ikke deployet.

## 2026-10-11 — trin 5b del 2a: afgjorte ægteskaber og forældre bundet, kilden vist (#151)

Implementeret efter planen `2026-10-11-trin5b-2a-binding.md` på `docs/151-5b-2a-binding`: regeltypen
`structural_family` adskilt fra assertion-vejen, `private.relation_binding_state` (én tilstand og hash for
afgørelse, binding og læsning), versionsbundne klassifikationer, kildebundet maskinafgørelse
(`red_preview_relation_decisions`/`red_decide_relation_interpretations`), hash-autoriseret binding med replay
(`red_preview_relation_promotions`/`red_promote_relation_interpretations_batch`), offentlig
`public_family_sources` og kildelinjen i `DetailPanel`. Bevis i en kopi af del 1's bevisbase (ikke prod):
203 afgjort, 210 bundet, 210 synlige kildelinjer, 0 kanonisk delta, 4 negativtests. Rapport:
`docs/evidensbaseret-genimport/relationspersonas-5b-2a-bevis.md`. Ikke deployet.

## 2026-10-11 — trin 5b del 1: ægtefællers personas og maskinel bekræftelse, bevist i restore (#151)

Implementeret efter planen `2026-10-06-trin5b-del1-identitet.md` og tillægget `2026-10-10-trin5b-del1-kontrolkort.md`
på `feat/151-5b-del1` (#237, `ebf2022`): relationsparter og relationspersona-writer, deterministisk udtræk af
ægtefællenavne (kun navne), familiekontekst i kandidatinputtet, kontrolkørsel med blind stikprøve (alle navnefæller +
`K` = 20 tilfældige), kontrolark med ægtefælle- og forældrekort (dublet-svar `1=2`), og den private kerne med den nye
oprindelse `family_corroboration`. Bevis i en kopi af den fulde 2018-20-kørsel (ikke prod): 234 ægtefælle-personas,
203 egnede; arket (30 ægtefællekort, 9 forældrekort) gav 0 afvigelser ⇒ `passed` ⇒ 173 bekræftet maskinelt; øvre
95 %-grænse ca. 13,9 % (advarselslampe). Børn, 31 uoverensstemmelser, nye personer og familiekorrektion er del 2.
Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-del1-bevis.md`. Ikke deployet.

## 2026-10-05 — trin 5a: én identitetsvej, bevist i restore (#151)

Implementeret efter planen `2026-09-24-trin5a-identitetsvej.md` på `feat/151-identitetsvej`: kandidattabeller
og servergenberegnet writer, privat identitetskerne `private.decide_source_persona_identity(…, p_origin)` med
oprettelseskvittering og cutover-blok øverst i `db-migrations.sql`, `red_afgoer_source_persona` med kontekst og
udgangen `new_person_needed`, kø/detalje med kandidater og kollisioner, generatoren `@daa/identity-candidates`,
identitetsarket og webkøen. Bevis i en kopi af den fulde 2018-20-kørsel (ikke prod): kalibrering — std top-1
228/250 navngivne, `auto` 159/159 (øvre grænse: facit er 149b's kobling); blind genbekræftelse 30 + webspor —
25 samme, 0 anden, 6 uafklaret; negativtest ruller atomisk tilbage. Rapport:
`docs/evidensbaseret-genimport/identitetsvej-5a-bevis.md`. Ikke deployet.

## 2026-10-05 — 2018-20's fortolkningskæde overført til prod (#147)

Efter projektejerens GO er hele 2018-20's kæde skrevet i prod efter runbooken
`runbooks/transfer-2018-20-prod.md`: 3.739 forslag, 676 afgørelser (602 maskinelle, 61 A og 13 U fra
kontrolarket) og 622 bindinger fra pakken `07355ccc…`. Skrivepause, preflight og dump (10,7 MB) gik
forud; generalprøven på netop dette dump gav `REHEARSAL_OK` med pakkens tre digests og en øvet
fortrydelse tilbage til `EMPTY`. I prod: `APPLY_OK` i første forsøg (dry-run 186 s og apply 222 s over
poolerens netforbindelse mod 16 s og 12 s lokalt; ingen enkeltsætning nær grænsen), `DECIDE_OK` (36 s),
`BIND_OK` (10 s) og `VERIFY_OK`: tilstand `COMPLETE`, digests `bb808efe…`/`33fc4b56…`/`5762ceaa…` lig
pakken, alle 676 afgørelser med pakkens hash, baseline, uberørte tabeller og grants uændret, `anon`
kan ikke læse kæden. Pausen sluttede med `FREEZE_END_OK mode=verify`. Ingest og afgørelse er nu
`produktionsverificeret` for 2018-20; promotion kun for bindingsdelen. Omsegmenteringens
fortrydelsesvindue er lukket; pausens dump er det nye restorepunkt.

## 2026-10-05 — prod-overførslen af 2018-20 er klar til GO (#147, plan B)

Ceremonien for den samlede overførsel (3.739 forslag, 676 afgørelser, 622 bindinger fra pakken
`07355ccc…`) er bygget som private scripts og øvet mod lokale stand-ins af prod: hele kæden, genkørsel
(`ALREADY_APPLIED`), afbrud midt i forslagene, forkert grundlag, fortrydelse og 11 angrebstest. En
læse-kun probe af prod (2026-10-04) bestod alle gates; prods tidsgrænse på 2 min pr. sætning er
accepteret, fordi hvert trin tager højst 17 s lokalt, og `07`/`08` selv sætter 15 min. Én af 14 øvelser
hang i `07` og blev rullet tilbage af tidsgrænsen; det kunne ikke genskabes og har sin egen stopregel.
Runbook: `runbooks/transfer-2018-20-prod.md`. Intet i prod endnu; ceremonien kræver projektejerens GO.

## 2026-10-03 — hele 2018-20 gennem fortolkningskæden i én base (#147)

Efter projektejerens GO på manifest `f5a76e1b…` er alle 488 tilladte poster i 2018-20 sendt til
`gpt-5.6-terra` (365 nye kald, 123 fra cache) i en lokal kopi af et frisk prod-dump: 488/488 dækket,
3.758 gyldige claims. Ingest gav 3.739 forslag, præcis som forudsagt (#229 sorterede ét claim fra på en
post uden persona). Kontrolmodellen gav 74 kort (20 stikprøve + 54 uoverensstemmelser); projektejeren
afgjorde 61 A og 13 U (ark `25d47d5b…`), 602 blev accepteret maskinelt, og 622 er bundet i ét batch
uden kanonisk delta. Pilotens 34 poster og 46 bindinger er identiske. De 13 U er navne med titel eller
»til <gods>« i værdien — besluttet holdt ude af navnet (decisions 2026-10-03). Fund: runneren kender
ikke codex' nye kvotefejl; 138 navne-assertions i databasen har titelord. Rapport:
`evidensbaseret-genimport/2018-20-fuld-koersel.md`. Intet i prod. Næste: spec for den samlede
prod-overførsel.

## 2026-09-28 — 4.4 genbundet: piloten kørt om på de omsegmenterede klausuler (#147)

Efter P1's værn (#226, `evidence-runner-1.3`) og projektejerens GO på manifest `72b8ac59…` og
runner-input `0b51ed9a…` er de 34 pilotposter sendt til modellen igen fra `main`, i en lokal kopi af et
frisk prod-dump: 34/34 dækket, 0 værktøjsbrug, 597.185 input-tokens. Ingest gav 230 forslag, præcis som
forudsagt før kørslen. Kontrolmodellen gav 24 kort (20 stikprøve + 4 uoverensstemmelser); projektejeren
accepterede alle 24 (ark `2500531c…`), 26 blev accepteret maskinelt, og 46 er bundet i ét batch uden
kanonisk delta. Runnerens nye regler og basens fakta er målt til nul forskel mod 4.5; de to kendte
»var †«-fejllæsninger (I-11, I-7) er væk. Rapport: `evidensbaseret-genimport/genbind-44-pilot-2018-20.md`.
Intet i prod. Næste: 4.4+4.5's prod-GO-pakke (egen GO).

## 2026-09-28 — omsegmentering kørt i prod: 51 poster, `match` (#147, review 35 P3/S4)

#222's DDL (klausulsæt, `clause_revision`, S4 — og #212's hjælpefunktioner, som den bygger på) og 51
revisioner er skrevet til prod efter `docs/runbooks/clause-revision-prod-apply.md`: 116 klausuler
skrevet, 197 markeret `erstattet`, komparatoren `match`, intet kanonisk delta
(`database-current-state.md` §9). Fortrydelse er en ny revision tilbage til 4.1b's opdeling (øvet).

Operatørpakken (`~/.private/omseg-prod/`, privat) gik igennem tre review-runder. R2 fandt en blokker:
EXIT-trap'en i en zsh-funktion slettede adgangskoden straks, og stand-in-testene kunne ikke se det.
R3 fandt to blindgyder efter en afbrudt skrivning. Alle er rettet og testet på stand-ins; genkørslen
af 04 er bevist på en ægte deadlock mellem `db-rls.sql` og autovacuum. En læse-kun prøve i prod fandt,
at anon-hashen over `x::text` afhænger af serverens locale (0xA0 i `à` citeres på macOS, ikke på Linux),
så 03 ville have stoppet på dagen; prod ↔ restore sammenlignes nu med en portabel hash over
`to_jsonb(x)::text`. Næste: 4.4's GO-pakke genbindes til de reviderede klausuler.

## 2026-09-27 — omsegmentering bygget og øvet mod prod-dump: 51 poster, fortrydelse uden restore (#147, review 35 P3/S4)

#222 gav klausulerne sæt: `clause_set_seq` (NULL = sæt 1, så prods 868 klausuler er urørte), et
unikhedsindeks pr. sæt, viewet `clause_observation_current` og fire selvstændige triggere, der holder
invarianterne, også hvis en historisk migrationsblok genskaber gamle funktionskroppe. Den nye
writer-operation `clause_revision` skriver et nyt sæt og markerer det gamle `erstattet`; den afviser, når
et forslag eller et menneske allerede bygger på det aktuelle sæt, og når basen er skredet siden
manifestet. S4: ét forslagsbatch pr. post, og citater kun i det aktuelle sæt. To kodereview-runder gav
GO; seks mindre fund rettet — fem fra første og ét fra anden runde (bl.a. rækkelås i sæt-reglen, bevist med to samtidige sessioner).

Rehearsal mod et frisk læse-kun dump: DDL'en ren to gange, 51 poster revideret (116 klausuler skrevet,
197 erstattet), fortrudt med en ny revision tilbage til 4.1b's opdeling og kørt frem igen — alle tre
`match`, intet kanonisk delta, uændrede anon-hashes. Manifestet var byte-identisk med målingen fra
restore-kopien. Planfilen var aldrig nået `main` (squash-merge før push) og er lagt ind.

## 2026-09-27 — klausulerne segmenteres om før 4.4; runnerens cache kender nu klausulsættet (#147, review 35 P3/P4)

En måling af 2018-20's klausuler (kun tal) viste, at en rettet segmenter ændrer 25-42 af de 101
poster med mere end én klausul, heraf 8 af pilotens 32; begge pilotens kendte fejl ligger i dem.
Projektejeren besluttede at segmentere om før 4.4 med en ny writer-operation frem for restore
(`decisions.md` 2026-09-27). Første skridt, P4, er gennemført: klausulsættet indgår i
runnerens cache-nøgle (`evidence-runner-1.2`, nøglen udledes efter identitetens kontrakt, så
4.5's forslagsmanifest genbygges byte-identisk), runneren afviser en nøgle for en anden
segmentering, og `segmenter_version` afledes af koden i stedet for den hårdkodede `@v1`.

## 2026-09-27 — kontrolmodellen bygget og kørt: samme 43 bindinger med 26 kort i stedet for 243 (#147)

Beslutningen 2026-09-27 er implementeret uden DDL: en læse-kun klassifikation over `proposed`
(`interpretation_control_classification.sql`, bevist enig med målfindingen), rækkeeksporten som fil og
`control_model.py` (deterministisk stikprøve på 20, gate hvor `R` eller `U` i stikprøven er STOP,
maskinel accept som `machine-corroboration-v1`, mængdekontrol før binding). Første kørsel i en kopi af
restoren med 4.5's forslag genafspillet: 43 `MATCH`, 16 skrivemåde, 6 uden faktum, 6 reelle
uoverensstemmelser; 26 kort for projektejeren, 23 maskinelle; bindingerne er identiske med 4.5's.

Den rigtige kørsel fandt en fejl, testene ikke kunne se: stikprøvekontrollen kørte efter rolleskiftet
til `authenticated`, som ikke kan læse `private`, og afviste derfor af forkert grund. Rettet med test.
Projektejeren fandt under gennemlæsningen en fejl mere i 4.5 (I-7, »var † [dato], da …« læst som
dødsdag); 4.5's præcision er rettet til 241/243.

## 2026-09-26 — 4.5-piloten gennemført i restoren: kvaliteten holder, afgørelsesmodellen ikke (#147)

Projektejerens afgørelsesark (243 linjer, hash `98bb9a21…`) er skrevet i arbejdsbasen efter en
negativtest, der beviste fuld rollback ved versionskonflikt på sidste afgørelse. 242
`accepted`, 1 `rejected`; 0 afvisninger blandt 159 nye forslag. Backup før binding, derefter
43 bindinger i ét batch; `fact`/`assertion` uændrede, genkørsel giver 43 `ALREADY_PROMOTED`.
Af 27 uden bindingsmål er 16 skrivemåde, 6 mangler et kanonisk faktum, 5 er reelt forskellige.

Pilotens afgørende måling er menneskets tid: arket tog flere dage, og resten af 2018-20 ville
kræve ≈ 3.450 afgørelser. Dom (udkast): kvalitet GO, fuld kørsel NO-GO med den nuværende
afgørelsesmodel. Kontrolmodel med kun uoverensstemmelser og stikprøve FORESLÅET i
`decisions.md`.

Samme dag: runneren er `evidence-runner-1.1` — et dato-claim afvises, hvis datoen ikke står
ordret i den citerede klausul (review 35, P10). Pilotrapporten havde påstået, at 1.0 gjorde
det; den tjekkede kun formen.

## 2026-09-20 — restpunkterne fra sikkerhedsgennemgangen lukket (#198, #208, #209)

Sidste del af dagen. Sikkerhedsfladen har ingen kendt udestående gate-lækage.

**#198 — db-verify efterlod en forældreløs evidens-kobling.** Årsagen var ikke en glemt
`DELETE`, men et id: dblink-samtidighedstesten kopierer en fortolkning til et
`gen_random_uuid()`-id og hænger `interpretation_observation`-rækker på *det* id, mens
oprydningen kun slettede fire **faste** fixture-id'er. Barnet overlevede hver kørsel med
begge fremmednøgler hængende. Målt med `pg_dump -Fc` + `pg_restore --clean`: 2
fremmednøgler før → 2 restore-fejl → **0** efter; efter rettelsen 2 → 0 fejl → 2.
Oprydningen har fået tre led, hvoraf det tredje også rydder op efter tidligere kørsler.

**Slut-vagt for `red_*`-fladen.** Allow-listen læste som om dens 74 signaturer var hele den
redaktionelle flade; 37 får deres grant af senere, formålsbestemte blokke. Målt mod prod:
126 `red_*`, 111 `authenticated`-kaldbare, 0 anon-kaldbare — og **nul drift** mellem prod og
det, filen producerer. Det var altså ikke et hul; hullet var, at intet efterprøvede summen.
Vagten er versionsbevidst (v1: 102, v2: 111), tjekker **begge** retninger, dækker
`service_role`, og afviser ukendt kontraktversion.

**En ægte CI-flake lukket.** Jobbet "DAA 1939 v50 writer" faldt på
`FEJL: OCR-låseorden efterlod fixture eller dblink-session`. Det er en race:
`pg_stat_activity` tjekkes umiddelbart efter `dblink_disconnect`, men server-backenden kan
ligge et øjeblik endnu. Bevist på to måder — samme fejl fældede `bd68852`, en merge af en
ren dokumentations-PR, og en genkørsel uden kodeændring blev grøn. Rettet med afgrænset
ventetid og påstanden delt i to, så en fremtidig fejl siger hvilken årsag der fyrede.

**Tre Codex-runder, tre NO-GO.** Hver gang på noget, der krævede at måle et sted, jeg ikke
selv havde kigget: en konkurrerende definition i `db-migrations.sql` der degraderede gaten
lydløst, medlems-orakler der overlevede, og en vagt der var versions-blind og ensidig.
Alle lukket med negativ kontrol pr. vej.

**Feed-billeder i naturlig bredde (#210).** Gammelt upushet arbejde fra 6/8, hentet frem
under grenoprydningen. Bredden følger nu billedets eget forhold i stedet for en fast andel
af kortet; højden er uændret fast. 927 web-tests og 450 mobil-tests grønne.

**Grenoprydning.** Otte lokale grene uden remote er pushet som backup efter scan for
PII-stier og credentials (nul træf); `docs/prod-deploy-149b-go1` slettet efter kontrolmåling.
Fase-pakke-grenene (`codex/finish-156-158`, `docs/evidence-phase-gate-156-157`, 13.800
linjer værktøj) står bevidst — `decisions.md` fravalgte eksplicit at merge dem, og de er
ikke delmængder af hinanden.

## 2026-09-20 — rettighedsgaten: medie-tilknyttet indhold følger mediets egen synlighed

Samme dag som medie-indkapslingen (#204), og fortsættelsen af den. Codex' NO-GO på #204
pegede på `media_rettigheder_ok` som et tilbageværende eksistens-orakel. Undersøgelsen
viste, at problemet var større end et orakel.

**Den egentlige lækage.** `entitet_offentlig('media', id)` afgør, om **fakta, noter,
narrativer, relationer og tekst-henvisninger på et medie** er synlige. Den gatede kun på
rettigheder. Et rettighedsfrigivet billede af en levende person var derfor selv skjult for
gæster, mens dets fakta — fotograf, kreditlinje, datering — var læsbare. GDPR-dimensionen
faldt bort ét lag inde. Samme fejlklasse som `MM-01` (2026-08-06) rettede, hvor grenen
ubetinget returnerede `true`; rettelsen dengang tog kun halvdelen med.

Bevist mod prod-kopi med den gamle regel genindsat: `fakta levende anon=1` samtidig med
`levende=0` — faktummet læsbart, mens billedet selv var skjult.

**Ændringen** (PR #206, merget som `036176f`, 10/10 CI-jobs grønne): `entitet_offentlig`s
media-gren gater nu på `media_synlig_anon` — begge dimensioner. `media_synlig_auth` gjort
`SECURITY DEFINER`, og `media_rettigheder_ok` tilbagekaldt fra `public, anon,
authenticated`. `entitet_offentlig`s definition er **flyttet ned** under `media_synlig_anon`
i filen, fordi SQL-kroppe valideres ved `CREATE`.

**Adversarial Codex-review (`gpt-5.6-sol`) fandt to blokerende forhold, som ingen af mine
egne målinger kunne have fanget:**

1. **`db-migrations.sql` genindførte lækagen.** Blokken ved `:10880` overskrev
   `entitet_offentlig` med den gamle gren, og betingelsen krævede kun, at
   `media_rettigheder_ok` fandtes — altid sandt efter `db-rls.sql`. Rækkefølgen
   `db-rls → db-migrations` degraderede derfor gaten **lydløst**; vagten var allerede kørt,
   og CI skjulte det ved altid at køre `db-rls.sql` én gang til bagefter. Negativ kontrol:
   `efter GAMMEL db-migrations: RETTIGHEDER — LÆKAGEN ER TILBAGE`. Definitionerne er nu
   afstemt, og betingelsen kræver `media_synlig_anon`.
2. **`authenticated` beholdt to direkte medie-orakler.** Medlems-politikkerne bruger
   `media_synlig_anon`, så medlemstieren ser præcis det samme som anon indtil
   samtykkemodellen findes. `media_afbilder_privat` og `media_synlig_auth` svarede altså
   mere, end tieren selv kan se. Begge lukket for `authenticated`.

Plus to mindre: readback'en spurgte kun `anon`, og fixturen brugte samme id til person og
medie, så en forkert gren som `person_offentlig(p_id)` ville give identisk resultat.

**Anvendt i prod 2026-09-20** — hele `db-rls.sql` i ÉN transaktion. Hele læsefladen
**uændret** før/efter for både gæst og medlem: 6864 fakta (md5 ens), 2008 relationer
(md5 ens), 1115 narrativer, 987 noter, 13 medier, 33 storage-objekter. Men 0 af 13 medier
er skjulte i prod, **så et uændret før/efter beviser intet af sig selv** — den syntetiske
fixture i `db-verify` Task 8 er prøven.

**Efterprøvet mod prod efter anvendelsen:** 8 anon-kaldbare `SECURITY DEFINER`-funktioner
uden for `red_*` (som forudsagt), 0 medlems-orakler tilbage, billedet hentet som gæst
(HTTP 200, `image/jpeg`, 364 KB), og — det ændringen kunne have skjult ved en fejl — alle
15 medie-fakta stadig synlige for gæster, inkl. begge kreditlinjer og begge fotograf-fakta.

**Rettelse til posten for #204:** påstanden om, at katalog-deltaet dér var målt "med
kropshash på hver funktion", var forkert — indsættelsen af hash'en i snapshot-scriptet
ramte ikke. Målingen er siden genkørt ordentligt: deltaet står stadig på nøjagtig 11 linjer,
og kroppene bekræfter påstanden (`media_synlig_anon` har identisk kropshash før/efter, kun
`prosecdef` vippede).

Runbook: `docs/runbooks/2026-09-20-medie-rettighedsgate.md`. Rapport:
`~/.private/medie-rettighedsgate/rettighedsgate-20260920075338Z.log`.

## 2026-09-20 — medie-indkapsling: de to sidste anon-orakler lukket i prod

Fortsættelsen af anon-hærdningen 19/9 (#202), hvor `media_afbilder_skjult` og
`media_id_for_object` bevidst blev ladt åbne. De kunne ikke lukkes med et revoke alene:
begge blev kaldt fra RLS-politik-kroppe, og et politik-udtryk udføres med **kalderens**
rettigheder. Et revoke ville have slukket billedvisningen for gæster.

**Hvad de lækkede.** `media_afbilder_skjult(mid)` var et PII-orakel — den svarer, om
billede N afbilder en levende eller privat person, uden at vise billedet.
`media_id_for_object(sti)` var et eksistens-orakel over storage-stier og deres `media_id`,
uafhængigt af om objektet var synligt.

**Indkapslingen** (PR #204, merget som `2271d0b`, 10/10 CI-jobs grønne): `media_synlig_anon`
gjort `SECURITY DEFINER` med uændret krop, ny `SECURITY DEFINER`-wrapper
`media_object_synlig_anon(text)` til sti→synlighed, begge storage-politikker skrevet om til
kun at kalde den, og de to funktioner lukket i `$anon_gate_hardening$`. Blokken har fået en
vagt i samme transaktion som revoket: falder `media_synlig_anon` tilbage til INVOKER,
mangler wrapperen, mister en rolle sin EXECUTE, eller kalder en politik ikke wrapperen,
stopper deployet med `MEDIE_INDKAPSLING_BRUDT` i stedet for at slukke billederne.

**Anvendt i prod 2026-09-20** — hele `db-rls.sql` i ÉN transaktion, så alt-eller-intet.
Gæstens flade **uændret** før/efter: 13 medier, 20 varianter, 33 storage-objekter. Direkte
kald til begge funktioner som `anon` giver nu `permission denied`; den lovlige vej gennem
wrapperen svarer uændret.

**Ende-til-ende mod prod, ikke kun mod ACL'en.** Bytes serveres af Storage-API'et, som
rammer RLS ved `createSignedUrl` — det kan databasen ikke selv bevise. Målt med anon-nøglen
mod prod efter anvendelsen: signeret URL mintet, billedet hentet (HTTP 200, `image/jpeg`,
364 KB, 1280×1554), en thumb-variant hentet (HTTP 200, 34 KB, 500×579 — variantgrenen
resolver stadig efter bucket-hærdningen), og en forældreløs sti nægtet (`NoSuchKey`).

**Testdækning, der ikke fandtes.** `db-rls.sql`s storage-blok og `db-verify`s Task 12b er
begge pakket ind i `if exists storage.objects`. I CI findes skemaet ikke, så begge sprang
over — de to gæstevendte politikker var aldrig testet andre steder end i prod. En
storage-shim i bootstrap lukker det (119 → 120 OK-linjer). `db-verify-media.sql`s Task 12b
ryddede op med `DELETE FROM storage.objects` og var derfor ukørbar mod en ægte
Supabase-kopi (`protect_delete`); erstattet af transaktions-udgaven.

**Adversarial Codex-review** (`gpt-5.6-sol`) lukkede tre fund: blank sti og manglende
bucket-korrelation i `media_id_for_object` (begge no-ops på de faktiske data, men tilladt af
datamodellen), og to fixtures, der fælder regressioner Task 12b før sov igennem — et
GDPR-skjult storage-objekt og et objekt i en anden bucket.

**Efterladt bevidst:** `media_rettigheder_ok` er fortsat et eksistens-orakel (svarer `true`
for et rettighedsfrigivet medie, også når det er GDPR-skjult). Målt: 0 af 13 medier er
skjulte, så den lækker 0 i dag. Et revoke rækker ikke — `entitet_offentlig('media', id)`
reproducerer gaten og fodrer politikkerne på `note`, `narrative` og `text_mention`.
Begrundelse og åben opgave i `docs/decisions.md`.

**Advisor-fladen efter anvendelsen:** 9 `SECURITY DEFINER`-funktioner er anon-kaldbare
(ud over `red_*`) — 7 forud-eksisterende bevidst offentlige plus de 2 nye indgangspunkter
`media_synlig_anon` og `media_object_synlig_anon`. Det er hensigten, ikke et nyt hul; noten
står i `db-rls.sql`, så de ikke lukkes i god tro.

Runbook: `docs/runbooks/2026-09-20-medie-indkapsling.md`. Rapport:
`~/.private/medie-indkapsling/medie-indkapsling-20260920070141Z.log`.

## 2026-09-19 — oprydning gik galt, blev omgjort; arbejdsudlæg arkiveret

En oprydning 18/9 slettede mere, end den burde, og på et grundlag der ikke var målt. Alt er
gendannet. Optegnet her, fordi det forklarer to tilstande i arbejdstræet, som ellers ville
virke tilfældige.

**Hvad der gik galt.** Elleve worktrees blev fjernet på kriteriet "branchen er merget i main".
Det er ikke et bevis for, at mappen er undværlig: `git worktree remove` nægter ganske vist
ved ændrede eller *usporede* filer, men **gitignorerede** filer hverken tæller som urene eller
skånes — `work/` og `node_modules` ryger lydløst med. Samtidig blev tre prod-dumps slettet
som "overhalet af nyere", heriblandt `daa-prod-20260917141330.dump`, som er udtrykkeligt
fredet i sessionshukommelsen. Og en sletteliste over lokale baser omfattede
`daa43b_20260912192527`, der bærer 4.4's 84 forslag til brug i 4.5.

**Hvad der blev omgjort.** Alle fire prod-dumps er gendannet fra APFS-snapshot og
hash-verificeret mod målinger fra før sletningen (`c1c13f76…`, `3058d9aa…`, `ee4fd901…`,
`b6cd1b1b…`). Slettelisten blev afvæbnet, før den blev kørt. To uafhængige kontroller —
sessionslogge og Time Machine — viste, at ingen af de elleve worktrees indeholdt en
`work/`-mappe. **Intet gik tabt ud over `node_modules`.**

**Hvad der står tilbage med vilje.** `git worktree remove` fejlede midtvejs på
`evidensbaseret-genimport` med *"Directory not empty"* — det var ikke en beskyttelse: den nåede
at slette 201 sporede filer og afregistrere worktreet, før den gav op. Mappen (494 MB) er
mærket med en `LÆS-MIG-MAPPEN-ER-BRUDT.md` og røres ikke. Alt af værdi er flyttet til
`~/.private/1939-v50-work-arkiv/` (0700, 172 MB): `work/` med 647 filer udtræksudlæg fra
task 16-30 (bytetal efterprøvet), `sdd/` med 385 filer fra 18 august-planer, og to løse
rapporter. Udtrækket er ikke deterministisk, så rapporterne kan ikke genskabes ved at køre
pipelinen igen.

**Regel indført** i de globale arbejdsregler: sletning kræver måling først, og en egenskab ved
*noget andet* — branch merget, nyere fil findes — er aldrig bevis for, at indhold er
undværligt. Se `docs/decisions.md`.

Dagens designreview af record-nøglede person-narrativer (#152, 29/8) er samtidig reddet ind i
`docs/superpowers/reviews/`; det fandtes kun i et worktree, der var på vej til at blive fjernet.

## 2026-09-19 — anon-hærdning: familie-oraklet lukket i prod

Supabase' sikkerhedslinter (0028) flagede 14 `SECURITY DEFINER`-funktioner som kaldbare af
`anon`. Ni er bevidst offentlige og forsvarlige; fem var det ikke. De fem er lukket i prod.

**Den reelle lækage:** `family_offentlig(fid)` svarer `false` præcis når en familie rummer en
skjult (levende/privat/staged) person, og `true` både for offentlige og for ikke-eksisterende
familier. Kaldbar af `anon` var den dermed et eksistens-orakel: en uindlogget kunne gennemløbe
id'er og kortlægge, hvilke grene der har levende medlemmer. Målt før ændringen: **35 af 682
familier** svarede `false`. Identitet lækkede ikke — kun eksistens.

**To ting kun prod kunne vise:** `media_synlig_auth` var kaldbar af `anon`, skønt `db-rls.sql`
kun giver den til `authenticated` (Supabases direkte anon-grant overlever ikke et
`revoke … from public` — rollen skal navngives). Og de tre `hist_*` havde stadig `PUBLIC` i
deres ACL; rollegaten i kroppen beskyttede dem, men grantet var unødigt.

**Bevidst ikke rørt:** `media_afbilder_skjult` og `media_id_for_object`. Storage-politikken
kalder dem gennem `media_synlig_anon`, som er `INVOKER` — `anon` *skal* kunne kalde dem, ellers
holder billeder op med at loade for gæster. De lukkes i en separat ændring, der indkapsler
sti→synlighed i én `SECURITY DEFINER`-funktion og skriver politikkerne om.

**Sikkerheden er efterprøvet mod prod-katalogen, ikke kun mod filerne:** ingen RLS-politik
kalder nogen af de fem, `family_offentlig` kaldes kun fra `entitet_offentlig` (`SECURITY
DEFINER`, så det indre kald kører som ejeren), og web- og mobilfladen kalder ingen af dem.
Forud for prod blev blokken kørt mod en engangskopi af 17/9-dumpet: `anon` mistede adgang til
alle fem, `authenticated` beholdt de fire den skal have, `entitet_offentlig`-kæden svarede
uændret som `anon`, direkte kald gav `permission denied`, blokken er idempotent, og en omdøbt
signatur udløste `ANON_GATE_HARDENING_SIGNATURE_MISSING`.

Blokken bor i `db-rls.sql` (`$anon_gate_hardening$`), er fail-closed på manglende signatur og
har readback i samme transaktion. Fortrydelse: `~/.private/148c-prod/anon-haerdning-fortryd.sql`.

**Udestår fra samme advisor-runde:** indkapslingen af de to medie-funktioner, og leaked
password protection, som er slået fra i Auth.

## 2026-09-18 — 4.1c: klausulerne er skrevet i prod (#148)

Trin 4's **første datakørsel i produktion** er gennemført og afstemt. Prod har nu
klausullaget udfyldt for 2018-20: **591 records, 868 klausuler**, dispositioner 617
`afventer_fortolkning` / 251 `maskinelt_flagget`, 591 `clause_evidence`-hændelser i **én**
`finalized` batch. Klausul-projektionen (#195) svarede `match` mod prods egen målidentitet,
og de fem neutrale lister var uændrede (591/591/587/587/587) — intet kanonisk delta, ingen
`anon`-drift.

**Forløb** efter `docs/runbooks/clause-evidence-prod-apply.md`: skrivepause fra før dumpet →
læse-kun preflight → backup (`b6cd1b1b…`) → restore-rehearsal af netop den backup, inkl.
fortrydelsesøvelse → hash-låst GO → writer-profilrækken som eget skridt med readback → ét
apply → efter-projektion og afstemning → pausen ophævet.

**Rapporter** (private, 0600): preflight, rehearsal `16940a10…`, apply `7541bf7b…`,
verify `8769f9ac…`. Manifest `0b31c5a2…`, profilversion `clause-evidence-v1`, commit
`c296dd9`.

**Fortrydelsesvinduet er åbent:** backuppen fra 2026-09-18 10:19:22Z bevares, indtil
projektejeren lukker det. Fortrydelse er restore af den; alt skrevet i `private` eller
`public` siden da ville gå tabt.

## 2026-09-17 — Klausul-projektion: udgaveneutralt delta-tjek til 4.1c (#195)

Spec §11.1's klausul-projektion er bygget som vej C: en læse-kun projektion (ejer og
`anon` i ét snapshot) og en komparator uden databaseadgang. De beviser, at én
`clause_evidence`-kørsel skrev præcis manifestets klausuler, bundet til én batch og den
godkendte database, og at intet i de navngivne tabeller — heller ikke det offentligheden
ser — ændrede sig. Fortolknings-projektionen er udskudt til #196.

**Review:** Codex `gpt-5.6-sol` gav NO-GO i tre runder; GO i runde 4, efter alle fund var
rettet, overdraget eller indsnævret (decisions 2026-09-17).

**Fund til 4.1c's prod-kørsel:** writer-profilrækken for `daa-2018-20-clause-evidence-v1`
findes ikke i prod; dens indsættelse er en varig prod-skrivning, der hører til 4.1c's GO.

**Rehearsal** mod prod-tilstanden 2026-09-17 (restore + trin 4-migrationer): `match` med
591 records og 868 klausuler; en navngiven kopi gav `TARGET_MISMATCH`, en ændret forekomstnøgle `NEUTRALITY_DRIFT`, en slettet
`family_member`-række `CANONICAL_DRIFT`. Tal: `clause-evidence-148-rehearsal.md`.

**Fund:** 4.1c-rehearsalens »kanonisk lag identisk« var en hash af antal rækker. Den nye
projektion hasher hele rækker.

## 2026-09-17 — Trin 4 i prod: skema og writere, ingen data (#147/#148)

Blokkene 4.1a, 4.1c, 4.2 og 4.4 er deployet til produktionsdatabasen. Prod har nu
klausullaget, prædikat-navnerummet og writerne for klausuler og fortolkningsforslag —
**men ingen af writerne er kørt**. 0 fortolkninger, 1488 observationer, 1811 personer
før og efter. Detaljer: `docs/database-current-state.md` §8.

**Forløb (§5):** læse-kun preflight → backup → restore-rehearsal → GO → apply →
læse-kun verifikation → Security Advisor. Scripts i `~/.private/trin4-prod/`.

**Rækkefølgen er bindende.** 4.1c og 4.4 omdefinerer begge `red_finalize_reimport`,
`red_reimport_batch_result` og `validate_reimport_authorization_payload` med hver sin
lukkede operationsmængde. 4.1c kørt efter 4.4 ville stille fjerne
`interpretation_proposal`. Rehearsal og prod bekræftede, at begge funktioner kender
begge operationer.

**Fund undervejs:**

- **Backuppen blev forældet på to dage.** Dumpet fra 15/9 og det fra 17/9 havde
  identiske tal, men det nye var 15 KB større. Apply-scriptets stopport sammenlignede
  kun antal og ville have godkendt det gamle dump som rollback-punkt. Nyt dump og ny
  rehearsal blev taget, og apply fik en stopport på `change_set` oprettet efter
  backup-start. Den fanger redaktionelle ændringer, ikke loadere eller direkte SQL.
- **`SET TRANSACTION READ ONLY` beskyttede ikke.** I psql's autocommit er den et no-op
  med en WARNING. Læse-kun-scripts bruger nu
  `PGOPTIONS='-c default_transaction_read_only=on'`.
- **`db-migrations.sql` kan ikke køre som én transaktion.** Filen ejer #153's egen
  `BEGIN`/`COMMIT`. `db-rls.sql` kan: den kørte med `--single-transaction` (0,2 s i
  rehearsal), så de fem politik-udskiftninger på `entity_description` blev ét skifte.
- **En verifikationsforespørgsel fejlede efter apply** (`ORDER BY` på en kolonne, der
  ikke fandtes). Skrivningen var gennemført. Den resterende verifikation blev kørt
  separat, efter at forespørgslen var prøvet mod rehearsal-kopien, og var grøn.
  Lære: verifikationsforespørgsler hører i rehearsal, ikke kun i apply.

**Advisors:** 0 ERROR i både security og performance. Security: fire nye linjer, alle
kendte mønstre. Performance: ét nyt fund — `interpretation_predicate_fk` uden indeks, uden
praktisk betydning i dag, men skal indekseres før forslags-writeren kører på skala.
Ældre fund (bl.a. et dobbelt indeks på `private.source_persona_placement`) står i
`database-current-state.md` §8.

**Ikke gjort:** ingen datakørsel. Første datakørsel (4.1c's 868 klausuler) kræver
fortsat fortrydelseskvittering og en klausul-projektion i fase-pakke-runbooken, og
`interpretation_proposal` har ingen prod-fortrydelse (spec åbent punkt 11.5).

## 2026-09-14/15 — Trin 4, dagsværk 4.4: forslagene er i databasen (#147)

84 modeludtrukne claims fra 4.3b står nu som `proposed`-fortolkninger i en restore, bundet
til de klausuler de citerer. Kæden fra bogens prosa til en struktureret, kildebunden påstand
er dermed hel — men afgørelsen er stadig 4.5's, og intet er rørt i prod.

**Regnskabet:** 93 rå claims → 7 kontraktafviste → 2 H1-afviste → 0 dubletter → **84
ingestible** fordelt på 8 elementer. 68 `principal`, 16 `other`. 19 klausuler fik ny maskinel
disposition: 13 `fortolkning_foreslaaet`, 6 `afventer_identitet`. Kanonisk lag uændret.
Replay `already_applied` uden nye rækker.

**Den forventede fordeling blev skrevet ned FØR kørslen** og ramte på alle otte tal. Det er
forskellen på en kontrol og en efterrationalisering.

**Tre fejl i lukkede nøglesæt fældede første kørsel.** Writer-payloaden er defineret som
operationen *minus* `element_id` og `dependency_class`; builderen lagde felterne under en
`payload`-nøgle, som dermed selv blev en payload-nøgle. Autorisationen fangede det ikke —
den sammenligner kun de to sider med hinanden, ikke med formen, så begge var forkerte på
samme måde. Dertil er `writer_config` låst til otte nøgler af
`private.validate_reimport_writer_config` (operationens egne indstillinger flyttet til
`operation_settings`), og R-gateway'en manglede sin `interpretation_proposal`-gren.

**Negativ test (Task 7 Step 5).** Et `principal`-claim på `III-129` — en af fire records uden
entydig primary persona — afvises med `REIMPORT_WRITER_PRINCIPAL_WITHOUT_PERSONA`. Samme
claim med rollen `other` går igennem og rulles tilbage; uden den spejlkørsel kunne
afvisningen være kommet af hvad som helst andet i payloaden.

**`anon`-neutraliteten blev bevist strukturelt, ikke som delta.** Apply var allerede
committet, da hullet blev opdaget, så et før/efter kunne ikke måles bagudrettet. I stedet:
`anon` og `authenticated` har `SELECT = f` på alle seks berørte tabeller, ingen `public`-view
læser dem, og ingen anon-eksekverbar `public`-funktion gør det. Kombineret med det uændrede
kanoniske aggregat kan læsersidens flade ikke have flyttet sig.

**Spec §7.2 fik errata.** Specen kender kun claims om recordens persona og claims i form
`mention`/`relation`. 4.3b målte 8 `event.*`-claims om hovedpersonen uden `person.`-præfiks —
de er ingen af delene, og en regel »ikke `person.*` → `other`« ville stemple deres klausuler
`afventer_identitet`. Valgt vej: eksplicit, versioneret `persona_role_map` i genimportprofilen.
Se `docs/decisions.md`.

**To huller lukket undervejs.** R-klienten kastede writerens `interpretations_written` væk,
selv om kommentaren lovede en afstemning; batchens `expected_counts` tæller kun *elementer*,
så et tabt claim ville slippe gennem serverens finalize. Afstemningen er nu implementeret pr.
element med test. Og builderens klassifikationsregler — det sted hvor det afgøres om et claim
overhovedet kommer med — havde ingen test; ny testfil med 23 tests er føjet til CI.

**Rolleudledningen hærdet:** længste præfiks vinder nu, så et fremtidigt `event.marriage`
under `other` ikke taber til `event.` under `principal` alene på listerækkefølge. Et
selvmodsigende kort rejser frem for at vælge. Output er bit-identisk med det anvendte manifest.

**Miljøfund:** restoren manglede `dblink`, som db-verifys samtidighedstest kræver, og
ACL-revoke'en for klausullagets triggerfunktioner bor i `db-rls.sql` — ikke i
`db-migrations.sql`. En migreret base er altså ikke en verificerbar base før `db-rls.sql`
også er kørt.

**Gates:** R-suite FAIL 0 / PASS 2995 · pytest 225 passed · `db-verify.sql` grøn mod restoren
med de 84 live rækker (119 asserts).

**Rapport:** `docs/evidensbaseret-genimport/proposal-ingest-147-4-4-rehearsal.md` — regnskab,
hashes, forventet vs. målt fordeling, negativ test, gates og udestående. Regnskabet blev
**seks** tal, ikke fem: `persona_role_map` er fail-closed og har sin egen afvisningsgrund
(målt til 0). Og Task 0's uafklarede måling 2 er lukket — en read-only probe fordelte de syv
kontrakt-afviste pr. record, og **alle syv er IV-34's**.

**Ikke lukket:** intet er merget, og restoren `daa43b_20260912192527` skal bevares — 4.5
bruger den, fordi klausul-id'erne er database-genererede. `44-apply.R` re-autoriserer ved
hver kørsel og mangler `--jeg-mener-det`-guard; prod-fortrydelse for operationen findes
stadig ikke (åbent punkt 11.5).

**Task 6 afgjort 2026-09-15 — reviewsignalet bor i menneskearket.** Valget stod mellem en
additiv `proposal_flags jsonb` på `private.interpretation` og bedømmelsesarkets forudfyldte
anbefalingskolonne. Arket vandt, og det afgørende var **rækkefølgen, ikke designet**: ingesten
var allerede kørt, så de 84 forslag stod i den restore, 4.3b-4.5 deler. En kolonne skulle ind
via writerens lukkede payload-nøglesæt, men guarden er fail-closed pr. `interpretation_key` og
replay kortslutter på batch-niveau — kolonnen ville derfor koste enten en genkørsel af hele
4.4 på frisk base eller et `UPDATE` uden om `private.reimport_event`. Dertil foreskriver spec
§8.2 allerede arket, og efter at H2 er opgivet som maskinel regel er alt, et flag kunne bære,
afledeligt af `confidence`, `persona_role`, antal citerede klausuler, `clause_flags` og
`value_kind` (invariant 4). Skrevet som errata til §8.2 med genåbningskriterium; builderen
bærer nu en note om, at H2's fravær er et valg og ikke en mangel.

## 2026-09-13 — Trin 4, dagsværk 4.3b: modellen kan læse bogen (#147)

Første gang ægte DAA-prosa er sendt til en model i dette projekt. Fem poster, valgt
stratificeret fra ledgerens 488 eligible, kørt bag Seatbelt-gaten med adgangstesten bestået
umiddelbart før hvert kald.

**Alle fem tærskler bestået:** præcision 40/41 (98 %), klausulbinding 41/41 (100 %),
ordrethed 9/9 datoer (100 %), dækning 100 % (intet oversprunget noteret), brugbarhed 4/4
biografiske poster. ~17.700 input-tokens pr. post.

**Men de vigtigste fund er dem, tærsklerne ikke fanger.**

*Modellen opfandt en præcision, kilden ikke har.* I-11 fik to dødsclaims: det tvetydige
`† 1342/1353`, som bogen faktisk skriver, og `død 1353 (23. april)`, der vælger det ene år og
tilføjer en dato. Prompten forbyder udtrykkeligt at udlede, og invariant 5 findes netop for
at bære fuzzy datoer. Et claim, der ser MERE præcist ud end kilden, er farligere end et
åbenlyst forkert: det ligner kvalitet.

*Halvdelen af relations-claimene identificerer ingen.* `relation.marriage` = »NN.« og
`relation.child` = »4 sønner« er begge sande og formelt gyldige, men peger ikke på nogen.
Kontrakten kontrollerer form, ikke om et relations-claim udpeger en modpart. Hullet er i
valideringen, ikke i modellen, og det skal lukkes før 4.4's ingest.

*Seks procent af korpus er ikke biografier.* I-29 gav nul claims; projektejeren vurderede den
som en henvisning, og databasen bekræfter det (50 tegn, »se«-henvisning, intet årstal, intet
f./d.). Tavsheden var korrekt. Men 38 af 591 poster ligner den og koster fuld pris i tokens
for garanteret nul udbytte — et filter før modelkaldet ville spare ~6 % af en fuld kørsel.

**Claim-niveau afvisning, fremtvunget af kørslen.** I-11 fejlede først: ét `person.name` med
objekt hvor der skulle stå en streng fældede posten og dens seks korrekte claims. Ved
genkørsel kom alle syv igennem — fejlen er modellens variabilitet, ikke en misforstået
prompt, og man kan ikke skrive sig ud af noget, der kun sker nogle gange. Projektejeren
afgjorde, at et ugyldigt claim kun fælder sig selv; posten markeres `delvis` og tabet står i
logget. Sikkerheden er uændret — et afvist claim lagres aldrig.

**Metodefejl rettet undervejs:** den maskinelle ordrethedsforudfyldning målte alle værdier
(28/34) i stedet for planens nævner »claims m. ordret krav«, altså datoprædikaterne. De seks
afvigelser var titler, modellen med rette havde skåret ud af længere sætninger. Rigtigt tal:
9/9.

**Bundt 2 kørt samme dag.** Samlet over alle ti poster: **86 claims, 99 % præcision (85/86),
100 % klausulbinding (86/86), 100 % ordrette datoer (17/17)**, ingen udeladelser noteret,
8/8 biografiske poster brugbare. 175.840 input-tokens, ~17.600 pr. post.

IV-34 blev den første post, hvor claim-niveau afvisning trådte i kraft: nogle claims kom
igennem, resten blev afvist, posten gik ikke tabt. Under den gamle regel var alle elleve røget.

**4.3b er dermed gennemført, og sporet bærer.** To ting skal lukkes i 4.4 før promotion: et
`relation.*`-claim uden identificerbar modpart må ikke kunne blive et forslag, og et claim,
der er mere præcist end kilden, må ikke kunne promoveres.

To målefejl var mine egne: ordrethed blev først målt på alle værdier (28/34) i stedet for
planens nævner, datoprædikaterne (17/17); og optællingen meldte falsk PENDING, fordi den
talte `green` men ikke `delvis`.

Restoren og artefakterne BEVARES til efter 4.5 (spec §3: 4.3b-4.5 deler én restore). Rapport:
`docs/evidensbaseret-genimport/runner-rehearsal-147-4-3b.md`.

## 2026-09-12 — Trin 4, dagsværk 4.3a: runneren er kørt ende til ende (#147)

Gren `feat/147-eligibility-ledger`. Ingen prod-berøring, ingen rigtige records.

**Hele kæden kørt på én opdigtet post:** eligibility-ledger → preflight → call-dir →
Seatbelt-gate → `codex exec` → usage → claim-validering → cache → gentagelse. Alle otte
krav opfyldt: udelukkede og ukendte records nåede aldrig modellen (sømmen kastede ikke),
`GATE_OK` før kaldet, forbrug rapporteret, outputskemaet holdt med 4 claims, cache-hit ved
gentagelse, kanariestrengen lækkede ikke, 3/3 fejltyper klassificeret.

**Modellen udtrak det rigtige.** `person.birth` »f. 21. Juni 1710«, `mention.place`
»Fiktivborg«, `person.title` »Kammerjunker«, `person.death` »Død 4. Maj 1789« — datoerne
**ordret**, ikke omskrevet til ISO, og stedet klassificeret som omtale frem for
fødselsfaktum. Hvert claim citerer sin klausul. Forbrug: 17.376 input / 352 output / 177
reasoning mod 15.266 i probens baseline, så prompt + post koster ~2.100 tokens.

**To fejl, kun kørslen kunne finde.** Kontraktfilen validerede fint i Python og blev afvist
to gange af API'et: `oneOf` er ikke tilladt i et structured-output-skema (rettet til
`anyOf`), og **alle** felter skal stå i `required` — valgfrihed udtrykkes med `null`, ikke
med fravær. Begge er nu kommenteret i skemaet med måledato, så de ikke »ryddes op« igen.
Samme mønster som stderr-fejlen i Task 3: prisen for »ingen test starter Codex« er, at den
sti skal køres for alvor mindst én gang.

**Ærligt om kanarietesten.** Den svarede `{"claims":[]}` frem for `KAN IKKE LÆSE`, fordi
`--output-schema` tvinger svarets form. Kanarien beviser derfor kun, at strengen ikke
optrådte i strømmen; det stærke bevis er adgangstesten, som kører uden model og
deterministisk får `EACCES`. Testen er beviset, kanarien er en stikprøve.

**Task 5 samme dag:** eligibility-ledgeren. Grundreglen er, at *fravær ikke er tilladelse* —
en record, der ikke står som `eligible`, afvises, og preflighten kører før prompt, call-dir
og subproces bygges. Beviset er en søm, der kaster, hvis den overhovedet kaldes.

**Udestår:** `export_model_eligibility.R` er aldrig kørt mod en database, så §9.2's tal
(46+4 / 13 / 62 / 2) er ikke genmålt. Ledgeren må ikke bruges til et rigtigt modelkald før
den kørsel. Rapport: `docs/evidensbaseret-genimport/runner-rehearsal-147-4-3a.md`.

## 2026-09-11 — Trin 4: forbrugsproben til 4.3a lukker 4.3's stopbetingelse (#147)

Gren `feat/147-runner-forbrugsprobe`. Ingen prod-berøring, ingen rigtige data.

**Spørgsmålet.** Spec §6.6 lod ét forhold stå ubekræftet: rapporterer
`codex exec --json` overhovedet tokenforbrug? Proben 2026-09-06 kunne ikke svare,
fordi turen døde på kvote. Spec'en er kategorisk om følgen — kan CLI'en ikke
rapportere forbrug, **stopper dagsværk 4.3 med et navngivet fund**.

**Svaret er ja.** `turn.completed` bærer et `usage`-objekt med fem felter,
herunder `reasoning_output_tokens` særskilt. §6.4's regnskab kan bygges som
beskrevet. Kørt på en opdigtet post (»Testperson Opdigtsen«, Fiktivby); ingen
tekst fra `work/` eller databasen forlod maskinen. `--output-schema` blev
respekteret — outputtet var ren JSON med fire claims, der hver citerer en
klausul-ordinal, hvilket bekræfter at `evidence-claims-1.0` kan håndhæves på
CLI-niveau og ikke kun i Python-validatoren.

**Overheadet er næsten hele regningen.** Et tomt kald koster 21.554
input-tokens; den fulde prompt + record kostede 21.801. Nyttelasten var altså
~250 tokens, **1,1 %** af kaldet. Det gør §6.4's »batches 5-10 records« bærende
for økonomien frem for en optimering: én record pr. kald ville koste ~12,7 M
input-tokens for 591 records, hvoraf under 1 % er data.

**En tredjedel af overheadet er brugerens private konfiguration — og det bryder
reproducerbarheden.** Påstanden om, at overheadet var CLI'ens egen
systeminstruktion, var et gæt og blev dekomponeret: en tredje kørsel med
`--ignore-user-config` kostede 15.266 mod 21.554 input-tokens. De 6.288 tokens
er `~/.codex/AGENTS.md`, `config.toml` og tre brugerskills. Besparelsen er det
mindst interessante. Alvorligt er, at §6.2 hash-binder prompten
(`prompt_sha256`) netop for at gøre kaldet reproducerbart, mens brugerens
private AGENTS.md ligger uden for den hash og kan ændre sig usynligt mellem to
kørsler. `--ignore-user-config` bør ind i §6.2's flagliste — en rettelse af en
godkendt spec, som hører til plan 4.3a's adgangskrav.

Udbyderens prompt-cache genbrugte halvdelen af overheadet ved andet kald
(`cached_input_tokens: 11008`); effekten bør måles pr. batch i 4.3b, ikke
antages. Hændelsesstrømmene fra alle tre kørsler ligger som fixtures i
`.claude/skills/daa-extract/scripts/tests/fixtures/codex-exec/`, så 4.3a's
usage-parser kan testes uden kvote. Rapport:
`docs/evidensbaseret-genimport/runner-usage-probe-147-4-3a.md`.

**Udestår:** planerne for 4.3-4.5 er nu ublokerede og kan skrives. Fejltaksonomien
(§6.3) har stadig kun `quota_exhausted` som observation; priser er ikke aflæst og
kræver en profilversion med GO.

## 2026-09-11 — Flaky record-key-test rettet (#177)

Fundet under 4.2-arbejdet, uden sammenhæng med den gren — derfor sin egen PR.

`test_record_key_is_minted_opaque_and_not_from_layout_or_name` søgte efter delstrengene
`"Anna"` og `"101"` i én mintet nøgle. `mint_record_key()` returnerer `"record-" + uuid4`,
så `"Anna"` kan aldrig optræde i hex — mens `"101"` optræder tilfældigt i **0,47 %** af alle
nøgler (målt over 200.000 mintninger). Testen var altså rød på skift på vilkårlige PR'er,
uden at et eneste bogstav i koden havde ændret sig.

Det alvorligere problem var, hvad den **ikke** målte: den kaldte funktionen uden argumenter
og kiggede kun på resultatet, så en mintning, der faktisk afledte af navn eller layout,
ville være sluppet igennem. Invarianten er, at mintningen ikke *har* noget at aflede fra —
testen asserterer nu signaturen (ingen argumenter) plus at 256 nøgler er indbyrdes
forskellige og hver har formen `record-` + et uuid4. To prober mod `evidence_contract.py`,
begge rullet tilbage igen, viser at den nye form bider, hvor den gamle ikke gjorde.

Merget som **#177** (`a9ccc83`).

## 2026-09-10 — Trin 4, dagsværk 4.2: ét prædikat-navnerum (#147)

Gren `feat/147-praedikat-vokabular`, merget som **#176** (`c803eed`). Ingen skrivning mod prod.

**Leveret.** `private.interpretation_predicate` som eneste sandhed om, hvilke prædikater
fortolkningslaget kender — med udsagnsform, §7.3-kategori og værdiform. 42 aktive
prædikater plus 8 fixture-rækker til db-verify's egne negative tests. `private.interpretation`
har fået en **komposit-FK** på `(predicate, interpretation_kind)`, så udsagnsformen bindes
til prædikatet i stedet for blot at sameksistere med tabellens eget fireværdi-CHECK.
Promotion-reglernes `value_kind` bindes både i `add_interpretation_promotion_rule_version`
og som trigger. Extractorens hårdkodede `ALLOWED_PREDICATES` er væk: den læser nu en
byte-verificeret projektion af tabellen (`references/interpretation-predicates.json`,
SHA-256 `5e51c55b…`), og `interpretation_kind` **udledes af tabellen** frem for at gættes
af prædikatets præfiks — det gamle gæt kunne ikke skelne `event.marriage` fra
`relation.marriage`. `interpretation-schema.json` er bumpet til 1.1 med `$defs` for de seks
værdiformer, og en test asserterer, at hver værdiform i den genererede fil har et skema.

**Planen fik NO-GO og blev revideret to gange.** En uafhængig gennemlæsning (Codex
`gpt-5.6-sol`) fandt otte blokerende fund — vigtigst at `db-verify.sql` indsætter
prædikater **uden punktum** (`death_date`, `fake_approval`, `terminal_status`), som ikke kan
seedes under formatinvarianten, og at db-verify kører **mod prod**: en FK ville have
standset produktionsverifikationen. Revision 2 blev derefter selv efterprøvet (Fable), som
fandt tre ting til: et prædikat, der ikke fandtes (`assertion` er `p_target_type`, fjerde
positionelle argument, ikke et prædikat); et **overset** prædikat i en `dblink_exec`-streng
med fordoblede apostroffer (`db-verify.sql:4048`), som en almindelig tekstsøgning ikke
fanger; og at FK'en som `ALTER TABLE` mellem to tabeller ville bryde et regex i
`test_evidence_contract.py` og vælte et andet CI-job. FK'en er derfor erklæret **inline**
som tabel-constraint.

**Prod-side-assertion tilføjet.** 4.2's verifikation lå kun i `tests/sql/`, som alene kører
i CI. `db-verify.sql` har nu en `OK: #147`-blok, der dækker tabel, komposit-FK, triggere,
RLS, kategori-vokabular, regelbinding og ACL for alle fire roller. To negative prober viser,
at den bider (`PREDICATE_COMPOSITE_FK_MISSING`, `PREDICATE_RULE_BINDING_DRIFT`).

**Rigtig kørsel.** Migreret på en frisk restore af prod-dumpet og på fire lokalt byggede
CI-stier (kumulativ, frisk, `2d6aabf`-skema, `reimport_fresh`) — `OK: #147` alle fem steder,
`PREDICATE_FILE_OK`, `42 | 5`. Antagelsen om nul fortolkninger er **målt** både i restoren og
læse-kun mod prod, og prods fem promotion-regler er alle dækket af seedet, så promotion-
adfærden er uændret. To narrative tests fejler på restoren; en kontrolbase migreret med
`origin/main` fejler med præcis de samme tokens — de hører til en frisk base på
kontraktversion 1, ikke til en prod-restore. Rapport:
`docs/evidensbaseret-genimport/interpretation-predicate-147-rehearsal.md`.

**Udestår:** en selvstændig prod-GO for trin 4's tre migrationer. Prod-databasen har
hverken klausulkolonnerne, writeren eller prædikattabellen.

## 2026-09-10 — Trin 4, dagsværk 4.1c: writer-operationen `clause_evidence` (#148)

Gren `feat/148-clause-evidence-writer` (8 commits, upushet). Klausullaget har for
første gang rækker i en database.

**Leveret.** `private.write_clause_evidence` + wrapperen
`public.red_apply_reimport_clause_evidence`; writerens lukkede mængder udvidet fire
steder plus `db-rls`, `db-verify` og testlisterne; en tredje profiltype i
`reimport_profile.py`; manifest-builderen `build_clause_evidence_manifest.py`;
R-klientens dispatch, et læse-kun preview og en integrationstest; CI-trin for både
SQL- og R-testen.

**Rigtig kørsel på restoren:** 591 operationer, 868 klausuler. Dry-run `finalized` og
rullet tilbage (3,7 s), apply `finalized` og committet (2,8 s), replay
`already_applied` (0,6 s). Efter apply: 868 klausuler, ingen uden post-relativt par,
ingen med span uden for forælderens, 868 dispositioner (617 `afventer_fortolkning`,
251 `maskinelt_flagget`), 591 hændelser, 591 uændrede helposter. **Det kanoniske lag er
uændret** — samme hash før og efter — så klausullaget er ren evidens uden delta.

**Offset-blokkeren.** Codex' review fandt, at writeren gemte
`parent.char_from + post-relativ offset`. Målt på prod-restoren holder den aritmetik
ikke: kun 97 af 591 helposter har `char_to - char_from = length(verbatim_text)`, fordi
`segment.py` folder whitespace. Payloaden bærer nu `rendition_char_from/to` beregnet af
manifest-builderen gennem `project_rendition`-kortet — bevist mod restoren før koden blev
skrevet: renditionen genskabt fra PDF'en hasher til basens egen `content_sha256`, alle 591
helposter kan ankres og hash-verificeres, og alle 868 klausuler oversættes og
hash-verificeres.

**Modsigelse i spec §4.1.2, fundet af dry-run.** Spec'en kræver både rendition-absolutte
offsets og at klausulens tekst er forælderens tekst udskåret på de offsets. De to kan ikke
begge holde, når forælderens tekst er en foldet projektion: post-relativ udskæring matcher
hashen 868/868, mens triggerens subtraktion rammer forkert i 370 tilfælde. Med planens
oprindelige, forkerte offsets var triggeren tilfreds hver gang — begge sider regnede galt
på samme måde. Løst med et post-relativt par `post_char_from`/`post_char_to`, der bærer den
eksakte substring-kontrol, mens `char_from`/`char_to` forbliver rendition-absolutte for alle
observationer.

**Codex' øvrige fund lukket:** ledgerfilens SHA kræves og bindes i manifestets provenance;
`extraction_run` har fået post-conflict-lighedskontrol; klausul-objektet i payloaden har
lukket nøglesæt og flag skal være ikke-tomme strenge, så kildetekst ikke kan smugles ind i
et flag og lagres permanent i `private.reimport_event`.

Rapport: `docs/evidensbaseret-genimport/clause-evidence-148-rehearsal.md`.

## 2026-09-10 — Trin 4, dagsværk 4.1b: deterministisk klausul-segmentering (#148)

Gren `feat/148-klausul-segmenter` (6 commits, upushet, oven på 4.1a-grenen). Ingen
modelkald, ingen netværk, ingen databaseskrivning.

**Leveret.** `clause_rules` i 2018-20-profilen som version **1.1.0** på projektejerens GO
(1939-profilen urørt); `validate_clause_rules` i `load_profile`; motoren
`clause_segment.py`; en syntetisk fixture med 17 svære tilfælde; læse-kun eksporten
`export_clause_source_texts.R` og ledger-CLI'en `build_clause_ledger.py` med testet
PII-guard (afviser output-mappe med `work`-komponent eller forkert filmode).

**Testmiljø-note.** Tallene »48 failed« i 4.1a-posten nedenfor skyldtes en ødelagt
`NODE_OPTIONS` i sessionens miljø, ikke repoet; se rettelsen dér.

**Rigtig kørsel på alle 591 helposter** fra 4.1a's prod-restore: 866 klausuler (min 1,
median 1, max 29), 0 `structural_header`, og **ingen mellemrumstegn uden for hvidlisten** —
`gap_charset` `[" "]` er dermed rigtigt målt, hvilket var dagsværkets stopport. Flag:
`unknown_abbreviation` 424, `multiple_marriages` 92, `unbalanced_parentheses` 80,
`uncertain_marker` 42, `short_clause` 29, `non_gap_whitespace_in_clause` 0.

**To fejl fundet ved at måle frem for at læse.** (1) Et dobbelt mellemrum efter et punktum
forhindrede en split uden at sætte noget flag — fundet med en stikprøve på 4000 tilfældigt
sammensatte tekster, som de tolv håndskrevne fixture-cases ikke ramte. (2) Alvorligere: 394
splits faldt lige efter en forkortelse med indlejret punktum (`s.å.` 238, `m.a.` 58,
`s.st.` 23, `cand.jur.` 14, `D.M.` 13 …) i 152 af 591 records og klippede grader, embeder og
dekorationer midt over — uden flag, fordi `bare.isalpha()` er falsk, når tokenet selv
indeholder et punktum. Motoren behandler dem nu som al anden tvivl: konservativ
segmentering plus flag. Klausultallet faldt fra 1297 til 866, og flagtallet steg fra 141 til
424, fordi tvivlen er blevet synlig i stedet for at være afgjort forkert i stilhed.

Planens egen gennemgangsmekanisme var blind for fejlklassen: summaryens
`unknown_abbreviation_tokens` opsamler kun tokens i klausuler, der allerede er flagget, så
netop de tokens ville aldrig have nået den liste, projektejeren skulle godkende.

**Regelversion 2 udført samme dag** på projektejerens GO: `clause-rules-2018-20-v2`,
profilversion **1.2.0**, 113 kuraterede forkortelser tilføjet (91 → 204).
`unknown_abbreviation` falder fra 424 til **53** flag i 45 records, og klausultallet stiger
fra 866 til 868, fordi en motorrettelse gav to ægte splits tilbage: et punktum efter en
lukkeparentes afslutter sætningen (`(5000 Kr.). Gift …`), hvor flerpunkts-reglen ellers
smeltede to klausuler sammen. 26 tokens er bevidst udeladt af profilen — enkeltbogstaver,
almindelige ord som `død.` og `maj.` og dato-intervaller — og står stadig som flag, fordi
det er dét, flaget er til. Rapport:
`docs/evidensbaseret-genimport/clause-evidence-148-rehearsal.md`.

## 2026-09-10 — Trin 4, dagsværk 4.1a: klausullagets skema implementeret (#148)

Gren `feat/148-klausullag-skema` (15 commits, upushet). PR #172 er merget, og projektejeren
gav GO på extraction-profil v1.1.0 samt overdrog implementeringen til sessionen med Codex
som kode- og reviewhjælp; begge dele står i `decisions.md`.

**Leveret.** Fire nullable klausul-kolonner på `private.source_observation` med triggeren
`private.validate_clause_observation()`; `private.vocab` som privat, lukket vokabular (13
`observation_kind`-koder, 2 klausulklassifikationer, 5 maskinelle og 6 menneskelige
dispositionskoder); append-only-tabellen `private.clause_disposition` med validerende
trigger og view `clause_disposition_current`; idempotent spejling i `db-migrations.sql`
med en fail-closed kontraktassertion; hærdning af `private.migrate_legacy_narrative_record`,
så den kun tæller helpostens mentions; ACL i `db-rls.sql`, assertionsblok i `db-verify.sql`,
nyt CI-trin i `writer_1939`-jobbet; bundle-skema 1.2 i `evidence_contract.py`.

**Empirisk bevis (lokalt, ingen prod-mutation).** Kontrakttesten var rød før DDL'en med det
ventede token og er grøn på frisk skema, på migreret base og på CI's opgraderingsbaser.
`db-migrations.sql` kører rent to gange i træk ad begge CI-stier; `db-verify` skriver
`OK: #148 …`. 149b-suitens otte eksisterende tasks er fortsat grønne sammen med den nye
klausul-mention-task. Hele SQL-suiten kørt med vokabular-triggeren slækket til NOTICE gav
ingen useedede `observation_kind` ud over den bevidste negative fixture, og alle seks
writer-fixtures giver kun `person`. De fire R-integrationstests i `writer_1939`-jobbet
kører grønt mod det lukkede vokabular, også i CI's rækkefølge med SQL-trinnene efter.
Python: 37 grønne i `test_evidence_contract.py`. Hele skill-suiten gav undervejs 48 fejl,
som blev noteret som »samme node-baserede fejl som på `main`«. **Det var en fejlslutning om
årsagen:** sessionens `NODE_OPTIONS` pegede på en `--require`-fil i `/var/folders/…`, der var
blevet ryddet væk, så *enhver* `node`-start fejlede. I et rent miljø (`env -u NODE_OPTIONS`)
er facit **2458 passed / 2 failed / 41 skipped**, og de to sidste fejler kun, fordi `rg`
findes som shell-funktion og ikke som binær på PATH, så `subprocess` ikke kan starte den.
Ingen af fejlene stammer fra repoet eller fra denne ændring — men sammenligningen »før og
efter« var gyldig, fordi begge sider blev målt i samme ødelagte miljø.

**Fire planfejl fundet ved at køre planen** (append-only-blokken lå før
`reject_evidence_mutation()` defineres; migrationsstiens opskrift startede fra en tom base i
stedet for CI's allerede loadede; kontrakttesten kræver en redaktør-profil, som opskriften
ikke seeder; vokabular-inventeringens glob rammer ikke CI's fixture-byggede
opgraderingsbaser). Alle fire er rettet eller efterprøvet empirisk.

**Codex-review (`gpt-5.6-sol`).** Læsningen af planen fandt, at triggeren tillod et
snævrere sideinterval end forælderens, i strid med spec §4.1.2 (»en finere sidelokalisering
påstås ikke og fabrikeres ikke«). Den adversarial gennemgang af diffen fandt fem MAJOR:
manglende `service_role` i REVOKE, en migration der ikke konvergerer fra en afvigende tabel,
manglende håndhævelse af klausulens provenance (kvalitet, versioneret regel, flagform),
maskinelle dispositioner uden run-/manifest-hash, og en Python-kontrakt der accepterede fire
bundles, databasen afviser. Fire er rettet som selvstændige commits; den femte
(vokabularvalidering i Python) er afvist med begrundelse, fordi vokabularet ejes af
`private.vocab` og hullet ikke er nyt. Efterfølgende fandt en egen gennemgang, at
metodekontrollen brugte `LIKE`, hvor `_` er jokertegn — rettet til `starts_with`.

**Bindende for 4.1c.** Triggeren kræver nu, at klausulen arver forælderens `quality_status`,
at `extraction_method` begynder med `clause_segment_v1`, at `clause_flags` er ikke-tomme
strenge, og at en maskinel disposition bærer `manifest_sha256` (64 hex) plus mindst én
run-reference (`batch_id` eller `extraction_run_id`, uuid-formet). 4.1c-planens writer
skriver allerede alle fire, så planen behøver ingen ændring.

**Task 7 udført 2026-09-10 mod en frisk prod-restore** (dump-SHA `c1c13f76…`, base
`daa148a_rehearsal_20260910162112`): restore ren bortset fra de forventede
`supabase_vault`-fejl, migration to gange i træk, `db-verify` skriver `OK: #148 …`, tallene
er `591|0|0|t|0`, 149b-suiten og klausul-kontrakttesten grønne mod restoren. Det åbne
ACL-spørgsmål er besvaret: **ingen** af de 53 relationer i `private` giver `service_role`
adgang i prod, så der er intet efterslæb bag Codex' fund — kun defence-in-depth på de nye
relationer. Rapport: `docs/evidensbaseret-genimport/clause-evidence-148-rehearsal.md`.

Runbook-mangel fundet undervejs: et Supabase-dump bærer GRANTs til fem platformroller
(`dashboard_user`, `supabase_auth_admin`, `supabase_storage_admin`,
`supabase_realtime_admin`, `pgbouncer`), som runbookens §1 ikke nævner. Uden dem fejler 111
GRANT-sætninger, og ACL'erne restorer ikke trofast.

## 2026-09-06 — Roadmap-trin 4 planlagt: fortolkningskæde og klausulgranularitet (#147/#148)

Spec (revision 3 efter to uafhængige læsninger, 37 fund indarbejdet) og fire
implementeringsplaner (4.1a skema, 4.1b segmenter, 4.1c `clause_evidence`-writer, 4.2
prædikatnavnerum) på gren `docs/trin4-fortolkningskaede-spec` (13 commits, upushet). Planerne
er læst uafhængigt i to runder (18 + 6 fund, herunder empirisk kørsel af segmenteren mod
fixturen) og rettet; sidste rettelsesrunde er ikke genlæst. Seks projektejer-valg
registreret i `decisions.md`. Ingen kode, ingen databaseændring, ingen prod-mutation.
Planer for 4.3-4.5 (runner, ingest, pilot) skrives efter 4.1b's tegnsætsmåling og 4.3a's
forbrugsprobe; Codex-kvoten nulstilles 2026-09-09. Åbne punkter: fase-pakke-runbookens
projektioner dækker ikke observationer/fortolkninger; `status.md`/`roadmap.md` afstemmes
med GO 1-4 i samme PR.

## 2026-09-06 — GO 4: 149b legacy-migration anvendt i prod — 2018-20 er kildebundet

**Deployet til prod** (projektejer-GO 4). Writer-profil `daa-2018-20-legacy-migration-v1`
(`954f3bb3…`); læse-kun kandidateksport fra prod (591 kandidater, 544 grandfathered + 47 uden
ledger, injektiv, 0 allerede bundet); manifest `b51f83ac…` (bytes `7efcdaac…`, 587
elementer; dispositioner 541 `bound_published` / 46 `bound_draft` / 4 `unresolved_text`
= `I-133`, `II-35`, `III-129`, `IV-94` / 0 `unresolved_identity`); preview `6d19c23d…`
(149a på plads 1/591/591/591, ledger 544, kontrakt 2); dry-run `finalized`/ikke committet;
autorisation `19a2029d…`; apply `finalized`, `committed=true`, batch `0854a091…`
(observed = expected, `legacy_migrations 587`).

Efter apply (læse-kun): 587 personas og accepterede identiteter (evidens
`person_external_id`), bindinger 541 `published` + 46 `draft`, ledger source 1 = 541
`migrated` + 3 `grandfathered_publication` + 0 `withdrawn`, events 587 `draft_created` /
541 `published` / 541 `legacy_migrated`; offentlig flade (v1 og v2) for de 591 personer:
541 `source_record` (alle med »DAA 2018-20, s. N«) + 3 `legacy_narrative`, 0 rækker for de
47 levende; `person`/`fact`/`family_member`/`narrative` aggregat-hashes identiske og
`narrative.tekst/privat/side` uændret for alle 591.

Roadmap-trin 3 (2018-20 fase A-ækvivalent provenance) er dermed `produktionsverificeret`.
Restpunkter: de 4 `unresolved_text` og de 13 mulige `NOISE_RE`-prosalinjer er uændrede;
`get_advisors` skal tjekkes i Supabase-dashboardet (MCP peger på andet projekt).

## 2026-09-06 — GO 3: 149a kilderegnskab for 2018-20 anvendt i prod

**Deployet til prod** (projektejer-GO 3). Writer-profil `daa-2018-20-source-evidence-v1`
(`profile_sha256 = 5919b603…`) indsat; manifest `c7d19c01…` (bytes `db58e407…`, 591
`source_evidence`, 0 `person_create`); preview mod prod `74edd30a…` (før-billede 0/0/0/0,
nøgledækning 591/591); dry-run `finalized`/ikke committet; autorisation `c4113958…`
(service_role + redaktionsaktør); apply `finalized`, `committed=true`, batch `30469676…`
(observed = expected). Efter: 1 rendition / 591 source records / 591 forekomster / 591
accepterede ankre for source 1; aggregat-hashes for `person`, `fact`, `family_member`,
`narrative`, `narrative_record_publication` identiske før/efter. Første forsøg stoppede
fail-closed (`REIMPORT_AUTHORIZATION_REQUIRED`) pga. et fejlagtigt id-udtræk i
operatørscriptet — intet skrevet; rettet og genkørt med samme autorisation.

## 2026-09-06 — GO 2: #152-cutover i prod (kontraktversion 1 → 2)

**Deployet til prod** (projektejer-GO 2). Kæde: backup `c932273b…` (0600) → restore-rehearsal
lokalt (apply OK; postverify fejlede 3× → verifier rettet, PR #168) → frisk læse-kun eksport
(563 bindinger, 552 grandfathered legacy = 544 source 1 + 8 source 3, 8 identiteter, 592
blokerede, 11 direkte læsere; sysid `7642734024280108049`) → review + beslutninger (alle
»godkend baseline« / »bevar som grandfathered«; projektejer eneste reviewer, se decisions
2026-09-05) → konvertering (seks hashes) → preflight `preflight_rolled_back` → apply
`committed` (change set 967, nonce `71f9fc65…`, receipt `512068f804cb52ce…`, 1115
baseline-events, 0 skjulte) → postverify `postverify_passed` fra checkout `c8b76e9`.
Kontraktversion i prod: **2**. Web (main, Vercel) var v2-parat før cutover.

Konsekvens: nye bindinger og DAA-loaders er frosset indtil 149a/149b (GO 3-4);
`red_slet_person` blokerer hel-person-sletning ved publication-events (#152 §11).

## 2026-09-05 — GO 1: DB-migration main → prod (149b-forberedelse)

**Deployet til prod** (projektejer-GO 1, 2026-09-05): `db-migrations.sql` (SHA `a1a52941…`)
og `db-rls.sql` (SHA `8450caee…`) fra main `21ff44b`, hver i én transaktion, exit 0.
Preflight: kontraktfunktion fandtes ikke, sysid `7642734024280108049`. Backup før apply:
`pre-149b-prod-20260904-*.dump` (SHA `5d1dc497…`, mode 0600, uden for git);
restore-rehearsal af samme dump med samme filer: exit 0, tal uændrede.

Efter apply (læse-kun): `narrative_record_contract_version() = 1` (kun additiv: #152 fase 1,
#153 med guard-rettelsen, 149b's writer/reversal/læsegate), `reimport_batch` 1 `activated` +
2 `finalized` (1939's tre batches migreret uden guard-stop), 1811 personer / 1169 narrativer /
563 bindinger / 7197 fakta / 2258 family_member uændrede, 0 ledger-rækker, 124 `red_*`-RPC'er
(95 før), `red_apply_reimport_legacy_migration` GRANTED authenticated (ikke anon),
`reimport_event`-CHECK inkl. `legacy_migration`. Web deployes fra main via Vercel (v2-parat).

Næste: GO 2 (#152-cutover pr. runbook), GO 3 (149a), GO 4 (149b).

## 149b: legacy-migration til narrativ-binding bygget og integreret ende-til-ende (2026-09-04)

Ingen prod-skrivning, intet pushet, intet deployet. #166 (149b) leverer den
generelle `legacy_migration`-elementoperation, der binder 2018-20's 591
eksisterende narrativer til de 591 source records, 149a byggede, og afslutter
deres grandfathered legacy-streams.

**Leveret.** Én ny elementoperation `legacy_migration` i #153's generelle
writer (`private.migrate_legacy_narrative_record` +
`public.red_apply_reimport_legacy_migration`, klassificeret i #154's
ACL-arrays); egen identitetsledger pr. record (`source_persona` +
`source_persona_mention` + accepteret `source_persona_identity` med
`person_external_id` som evidens, ingen placement-kæde — valg A); en
`legacy_migrated`-gren i #152's dedikerede reversal, udvidet med
»reverse `published` → discard draft → reverse `legacy_migrated`« (valg B,
revideret efter empirisk fund: #152's reversal appender til samme stream, så
den oprindelige spec-kæde »reverse `published` → reverse `draft_created`« var
uopnåelig); en rettelse i #152's læsefunktioner
(`person_daa_narrative_publication_allowed` og record-grenene i
`public_person_bio_source_versions(_v2)` filtrerer nu på bindingsstatus, så en
kombination »withdrawn binding + grandfathered ledger« — som først opstår med
149b's fulde fortrydelseskæde — ikke længere giver en dublet på den offentlige
flade); R-gateway/preview/eksport
(`export_legacy_migration_candidates.R`, `export_reimport_preview_helpers.R`,
`apply_reimport_helpers.R` udvidet); Python-bygger og -profil
(`build_legacy_migration_manifest.py`, egen `reimport-legacy-migration-profile-v1`);
et batch-reversal-script (`reverse_reimport_legacy_migration.R`, per-narrativ
reversals i omvendt rækkefølge under én autorisation); integrationstests
(`tests/sql/test-reimport-legacy-migration.sql`,
`tests/integration/test-reimport-legacy-migration.R`) og et nyt CI-trin ved
siden af `reimport_legacy_source_evidence_153`.

**Rehearsal (2026-09-04) — GENNEMFØRT.** Restore af prod-dumpet →
migrationer → #152-cutover (kontrakt v2) → 149a-apply → 149b: manifest 587
elementer, **541 `bound_published`**, **46 `bound_draft`**, **4
`unresolved_text`** (`I-133, II-35, III-129, IV-94`), **0
`unresolved_identity`** (0,7 % under 10 %-stopgrænsen); ledger source 1 = 541
`migrated` + 3 `grandfathered_publication` + 0 `withdrawn`; 587 `source_persona`
+ 587 accepterede identiteter; offentlig v2-flade viser 541 `source_record` og
kun 3 `legacy_narrative` for source 1 (fra 544); nul kanonisk delta (4
aggregat-hashes: `person`, `fact`, `family_member`, `narrative`) og `anon`
uændret (8 hashes); replay `already_applied`; per-narrativ reversal gendanner
begge streams eksakt; batch-reversal bevist som **dry-run** (587 elementer,
`committed=false` — den fulde apply-vej er kun bevist syntetisk i
integrationstesten); `red_reverse_reimport` afvist
(`REIMPORT_WRITER_REVERSAL_INVALID`). Detaljer:
[`legacy-migration-149b-rehearsal.md`](evidensbaseret-genimport/legacy-migration-149b-rehearsal.md),
runbook:
[`legacy-migration-reimport-rehearsal.md`](runbooks/legacy-migration-reimport-rehearsal.md).

**To implementeringsfund undervejs.** (1) Fortryd-kæden i spec §8 var
uopnåelig som skrevet — #152's reversal appender et event til samme stream,
så `draft_created` ikke længere er streamens seneste event efter én
fortrydelse; rettet til den tre-trins kæde ovenfor, spec og
`docs/decisions.md` opdateret. (2) Kombinationen »withdrawn binding +
grandfathered ledger« fandtes ikke før 149b og blottede en dublet-risiko i
#152's læsefunktioner; rettet i samme leverance, ikke udskudt.

**Ikke rørt.** De 4 `unresolved_text`-narrativer forbliver `grandfathered_publication`
(hhv. ubundet for `IV-94`, som er levende); de 13 mulige `NOISE_RE`-prosalinjer
fra 149a-inventeringen (måling 8) er ikke rettet. Begge er separate, endnu
utrufne beslutninger, uden for 149b's scope.

**Intet pushet, intet deployet.** Prod-apply kræver #152-cutover → #153 (med
guard-rettelsen) → 149a i prod (alle tre kun rehearsal-bevist), projektejerens
kvittering for valg A og valg B, og en frisk neutralitetsmåling i prod før
apply.

## 149a: 2018-20 kilderegnskab bygget og bevist mod bogen, ægte rehearsal blokeret (2026-09-03)

Ingen prod-skrivning. Dagen begyndte med en læse-kun retningsvurdering (retningen
fra 25/8 følges, men roadmap-trin 3-4 stod på nul), fire styringsregler i
`docs/decisions.md`, mærkning af hele backloggen, lukning af #156 med restpunkt
(INCOMPLETE-afstemning, snapshot forseglet, draft-PR #165) og opdeling af #149 i
149a (kilderegnskab) og 149b (#166, legacy-migration til binding).

**149a bygget og målt.** Spec, plan (6 tasks) og Task 1-5 på
`feat/149-2018-20-fase-a`: profil-JSON med låste konstanter, `reimport_profile.py`
(kanonisk hash identisk med `private.reimport_canonical_json_sha256`, verificeret
mod databasen), `build_source_evidence_rendition.py` (PDF-/tekst-SHA-gate,
591/591 paritet), `build_source_evidence_manifest.py` (591 elementer, eksakt
delstreng i normaliseret projektion, `manifest_content_sha256 c7d19c01…`),
`export_reimport_preview.R` (læse-kun før-billede), idempotent integrationstest
mod syntetisk v2-base (dry-run, apply, nul kanonisk delta, anon uændret, replay
`already_applied`, reversal fail-closed) og CI-gate. Inventering mod restore af
prod-dumpet: alle stopkriterier opfyldt (`docs/superpowers/reviews/2026-09-03-2018-20-fase-a-inventering.md`).

**To fund.** (1) #153's migrationsguard afviser en base med 1939 fase A-batchen i
status `finalized` — en ren source_evidence-batch kan aldrig aktiveres, så
guarden blokerer formentlig også prod (kommentar på #153; verificeres læse-kun
før #153's prod-GO). (2) Fire 2018-20-narrativer i prod er 2.000-3.900 tegn
kortere end bogteksten, og segmenteringens støjfilter fjerner 100 linjer midt i
poster (13 muligvis prosa) — begge til 149b.

**Sen aften: guard rettet og ægte rehearsal gennemført.** Prod bekræftede fase
A-batchen som `finalized`; guarden fik en evidensbundet undtagelse (tests: positiv
fixture blokerer mod HEAD, migrerer med rettelsen; to negative cases blokerer). Derefter
restore → migrationer → #152-cutover (kontrakt v2) → profil → preview → dry-run → apply:
1 rendition / 591 records / 591 forekomster / 591 ankre, fem kanoniske aggregat-hashes
og ni `anon`-hashes identiske, replay `already_applied`, reversal fail-closed. 149a er
`integreret ende-til-ende`. Draft-PR #167. Reversal-afvigelsen kvitteret.

**Codex-begrænsning:** Codex' sandbox kan ikke nå lokal PostgreSQL; databasearbejde
kørte i Claude-subagenter, ren kode hos Codex.

## Bindende styringsgrundlag for evidensbaseret genimport indført (2026-08-25)

Dokumentpakken og dens LLM-/dokumentindgange er indført. Det stabile
[værdigrundlag](evidensbaseret-genimport/vision.md), det styrende
[roadmap](evidensbaseret-genimport/roadmap.md), den tekniske
[målarkitektur](evidensbaseret-genimport/teknisk-maalarkitektur.md) og det
daterede [statussnapshot](evidensbaseret-genimport/status.md) har nu hver sin
myndighed. Nyt genimportarbejde har obligatorisk roadmapkobling og skal opfylde
de seks adgangskrav til planer.

Det første snapshot gør C3's integration-, rehearsal- og stopport før
produktion til det aktive programmål og fastholder den generelle
ende-til-ende-kæde som uafsluttet. Ingen kode, database, produktion eller
CI-håndhævelse er ændret. Den varige beslutning er registreret i
[beslutningsloggen](decisions.md).

## Helhedsvurdering af genimporten + C3 apply-plan revideret (2026-08-22)

Ingen prod-skrivning. Dagen gik med at måle, hvor programmet faktisk står, og
at bringe C3's apply-plan i en tilstand, der kan udføres.

**Afvigelsesvurdering mod den oprindelige plan.** Fem parallelle læse-kun
kodeaudits + en prod-måling + en uafhængig Codex-analyse gav samme dom:
fundamentet er bygget (og på DB-siden stærkere end planlagt), men programmets
kerne er ikke nået. Fortolkningslaget har **0 rækker**, 2018-20 har **0**
source records, `source_record_placement` og medlemskabstabellerne er **tomme**,
og `evidence_extract.py` kalder bevidst ingen model. Det byggede er et
provenance-lag for 1939 oven på juli-loaderens data — ikke spec'ens
evidensbaserede genimport. Fuld opgørelse med dom pr. udestående i
`docs/superpowers/reviews/2026-08-22-evidensbaseret-genimport-afvigelsesvurdering.md`.

**12 issues oprettet: #147-#158.** Tre beslutninger truffet: fortolkningslaget
skal fyldes (#147/#148), 2018-20 skal have fase A-ækvivalent (#149), og
fase-pakke-modellen er vedtaget som den gældende prod-gate (#156).

**To egne påstande falsificeret ved måling.** `narrative` har ingen
unique-constraint på `(subjekt, source_id)` — én-pr-udgave bor i RPC'en og
læserne, så #152 er en writer-/læser-ændring, ikke en skemarestrukturering. Og
»#152 blokerer C3« var en påstand, ikke en udledning: C3's `TIL`-semantik
kræver bindingstilstand `absent`, så hver sag etablerer ét record ↔ ét narrativ
↔ én person og er fremadkompatibel. **Gaten blev ophævet, rækkefølgen byttet
om til C3 → #152 → #153 → #149.** Rettelserne står som tilføjelser, ikke
omskrivninger.

**Merge-patologien bekræftet empirisk.** Person 1017's narrativ (369 tegn)
rummer hele `record-e8bace88` (236) plus begyndelsen af `record-5fc1a041`
(150), hvis hale ligger i person 1021 (57 tegn). Ét narrativ spænder to
records, og ét record spænder to narrativer. Tre af de tolv
»midt-i-sætning«-sager viste sig at være OCR-tegnfejl (`lven`, `l. Comtesse`),
ikke grænsefejl.

**C3's apply-spec godkendt med én ændring:** den varige databaseoverflade
navngives generisk (`reimport_case_*` / `red_*_reimport_cases`) parametriseret
på kilde og fase, så C3 bliver første bruger af den generelle kontrakt frem for
otte nye udgavespecifikke objekter (spec-invariant 12, #153). Scriptfilnavne er
bevidst uændret.

**Apply-planen revideret mod 12 adversarial-fund (Codex sol, NO-GO).** Alle
tiltrådt. To af dem — manglende `source_id`/`phase`/`state_sha256` i
signaturerne og et filkort der modsagde genbrugsbeslutningen — var fejl i
samme dags egen ændring. Blandt rettelserne: to adskilte artefaktforløb
(rehearsal og prod kan ikke dele et databasebundet manifest), migrationstrin
mod den restorede base, reversal som selvstændig batch, partielt unikt indeks
på aktiv binding pr. source-record, live-guard mod `staged`/`levende`/`privat`,
og reconciliation der erhverver den globale lock før receipt-opslag.
`haendelse`-kravet blev nedskaleret til »kræv sættet tomt« på grundlag af
prod-målingen (0 rækker). Task 1 er færdig (50 tests grønne, bygget i sideløbende
session).

## C0's efterkørsel UDFØRT i prod — ni record-koblinger (2026-08-21)

De ni personer, hvis 1939-narrativ stod med fejlbehæftet tekst fra den første
import, har nu den rensede, evidensbaserede tekst og en publiceret
kildebinding. `change_set 965`, aktør `johan@reventlow.dk` som `redaktion`.

**Resultat:** bindinger **550 → 559**. Narrativer (1.169), personer (1.811),
fakta (7.197) og relationer (2.030) **uændrede** — fasen rørte tekst og
bindinger, intet andet. `anon` ser fortsat 1.734 personer.

| Person | Nu | Blev | Δ |
|---|---:|---:|---:|
| **991** | 32 | **32** | **0** — kun bindingen |
| 963 · 992 | 103 · 107 | 101 · 105 | −2 |
| 1296 · 1298 · 1299 | 278 · 349 · 666 | 275 · 344 · 655 | −3 · −5 · −11 |
| 1297 | 731 | 688 | −43 |
| **978** | 100 | **140** | **+40** nyt indhold |
| **967** | 149 | **193** | **+44** nyt indhold |

Kun 967 og 978 tilførte reelt nyt indhold. De negative delta er normalisering —
samme rensning, fase B gav de øvrige 551.

**8 change_events, ikke 9:** person 991's tekst er byte-identisk før og efter,
så UPDATE'en skrev samme værdi og triggeren så ingen ændring. Det er beviset
for fasens succeskriterium.

**Det afgørende fund undervejs:** C0's `verbatim_text` er RÅ OCR. Alle ni
fejlede fase B's slutinvarianter — enlige linjeskift, uopløste orddelinger,
`### PAGE 0063 ###` i 1299, trailing whitespace i 1297. Uden normalisering
ville fasen have indført rå tekst i en bestand af 551 rensede. `narrative_norm_v1`
blev derfor et obligatorisk trin, og efterkontrollen bekræfter: **0 narrativer
med rå sidemarkører, 0 enlige linjeskift i de ni.**

**Person 1017 blev flyttet til C3.** Dens kobling ville have slettet 149 tegn,
hvoraf de første ~92 ikke findes noget andet sted i korpus — person 1021 viste
sig at være halen af dens afsnit B), skåret over midt i det orddelte
»Revent- low«.

**Menneskeark:** otte orddelingsvalg, ikke ni biografier. Brugeren godkendte
alle otte som `merge` (Efter+slægt, For+pagter, For+mand, Folke+tinget,
Rigs+raad, Katedral+skole og to gange Legationssekre+tær). Arket var
hash-bundet (`98fbb11b…`) og verificeret byte-identisk umiddelbart før kørslen.

**Backup:** `pre-c0f-20260821-112005.dump` (5,7 MB, 0600), SHA-256
`fcfeb2253…`. Manifest `f067a4c3e…`, hash-låst ind i writeren.

**Kvalitetsarbejdet:** fem tasks, otte fix-runder, 19 commits. Alle reviews af
Codex sol. Rehearsal mod en restore af prod-dumpen — så de øvede RPC'er var de
**live** definitioner. Fail-closed verificeret mod prod: en gentagen kørsel
afvises med `C0F_APPLY_OLD_SHA_MISMATCH`, og et manifest bygget mod øvebasen
afvises med `C0F_APPLY_DATABASE_MISMATCH`.

**Udestår:** de 16 `[NY]`-records, de 7 C3-sammenlægninger plus 1017/1021, og
de 12 grænsefejl-kandidater. 963 og 967 forbliver staged — bevist ufarligt, da
`private` ikke er eksponeret gennem API'et.

---

## Fase D2 UDFØRT i prod — 21 ægtefæller publiceret (2026-08-20)

De 21 staged gift-ind-ægtefæller er nu offentligt synlige. `change_set 960`,
aktør `johan@reventlow.dk` som `redaktion`, 21 `change_events` — publiceringen
er fortrydbar ad den almindelige vej.

**Kontroltal, målt umiddelbart før kørslen:** 21 valgte · 28 staged i alt ·
7 bagefter · 0 ekstra medrevne · 0 overlap med C0's uafklarede. Id-listen
identisk med designdokumentets 21.

**Efterkontrol mod prod:** `staged 28 → 7`; personer 1.811, facts 7.197,
relationer 2.030, narrativer 1.169 — alle **uændrede**; 0 af de 21 er
ikke-kvalificerede (ingen staged, levende, private eller navnløse). Målt med
`SET LOCAL ROLE anon`: **1.734 personer synlige, 0 levende, 0 staged** —
RLS-gaten holder efter publiceringen.

**Backup før skrivning:** `work/task28-1939-v50-d2-aegtefaeller/pre-d2-20260820-222135.dump`
(5,7 MB, 0600), SHA-256 `2c974998df4b8f9fe3e73254dfbc254bdd7ec96b12959ea5f4def59cc2289f85`.
Udvalgsfil `spouse-selection-v2.json`, SHA-256
`8487ad711164d429d0adfa54984af7bbfda7fd75217868fceb8821bf725f3463` — hash-låst
ind i apply'en, som er obligatorisk.

**De 7 tilbage:** `933, 935, 940, 963, 967, 1014, 1135` — ikke én gruppe. 933,
935, 940 og 1135 er blandt C0's 9 uforklarede; 1014 står på C0's
uafklarede-liste; og **963 og 967 er `[KOBL]`-mål der selv er staged**, altså
et C0-spørgsmål frem for et D3-spørgsmål. Se
`docs/superpowers/reviews/1939-v50-fase-c0-efterkoersel-genmaaling.md`.

**Udestår:** brugerens verifikation i web-fladen — særligt at person 1662's
ægteskab nu fremgår på den collapsede person sammen med 785's. Web-fladen i
prod bygger fra `main`, så ændringen er synlig dér uden ny deploy (den ligger i
data, ikke i kode).

---

## Fase D2: Task 1+2 bygget, reviewet og rehearsal-kørt (2026-08-20)

De 21 staged gift-ind-ægtefæller, hvis partner allerede er synlig. Design i
`docs/superpowers/specs/2026-08-20-1939-v50-fase-d2-aegtefaeller-design.md`,
plan i `docs/superpowers/plans/2026-08-20-1939-v50-fase-d2-aegtefaeller.md`.
**Task 3 (prod-kørslen) er IKKE kørt** — GO-pakken ligger i
`docs/superpowers/reviews/1939-v50-fase-d2-go-pakke.md`.

Grundlaget er **konsistens**, ikke en ny evidenstærskel. De 21 har 0
narrativer, 0 record-bindinger og 0 external_ids, så D1's kriterium kan per
definition ikke bruges. Men D1 publicerede allerede 24 stubs af samme slags,
fordi `red_publicer_personer` trækker staged familiemedlemmer med. De 21
adskiller sig kun ved, at deres partner blev synlig i en tidligere runde.

Genmålt mod prod med den hærdede kode: 21 valgte → 28 → 7 staged, 0 ekstra
medrevne, 0 overlap med C0's uafklarede, 0 levende eller private. Id-listen er
identisk med designdokumentets. Udvalgsfil `spouse-selection-v2.json`
SHA-256 `8487ad71…`; backup `pre-d2-20260820-222135.dump` SHA-256 `2c974998…`.

**Et hul i planen ville have stoppet Task 3.** `red_publicer_personer` gates på
`current_rolle()='redaktion'`, udledt af `profiles WHERE id = auth.uid()`. Over
en direkte R-forbindelse er `auth.uid()` NULL → rollen bliver `medlem` → RPC'en
kaster. Planens R-kode gjorde intet ved det. Afgjort empirisk mod prod:
`auth.uid()` coalescer `request.jwt.claim.sub` **først**, aktøren sættes nu i
transaktionen og verificeres mod `profiles`, og RPC'en kaldt i en `READ ONLY`-
transaktion fejlede på `INSERT` — altså *efter* rolle-gaten.

**Adversarial review (Codex sol)** fandt fire ægte fund, alle rettet. Det
alvorligste: drift-guarden sammenlignede *antal* frem for *hvem*. Mister en
valgt person sin synlige partner mens en anden staged person får én, er
antallene uændrede, SHA-låsen passerer (filen er jo ægte), og vi ville
publicere nogen ingen har set på. Guarden sammenligner nu id-mængden, målt
inde i skrive-transaktionen. Desuden: eksporten gatede ikke på
`levende`/`privat`/navn (invariant 8), apply validerede ikke dokumentets
øvrige felter, og `--backup` er nu obligatorisk.

To fælder som testene selv fangede: `modifyList` rekurserer, så en navnløs tom
liste efterlader feltet urørt (guarden ville aldrig fyre), og `any(logical(0))`
er `FALSE`, så en manglende kolonne ville få en fail-closed gate til at tie.

**Rehearsal kørt, selv om D2's plan udelod den.** D1's plan krævede rehearsal
mod frisk restore; D2's gik backup → eksport → apply. Mod en restore af dagens
prod-dump (`daa1939_d2_rehearsal1`): 21 afstaget, `staged 28 → 7`, nul delta på
person/fact/relation/narrative, 21 `change_events`, 0 ikke-kvalificerede blandt
de 21, gentagen kørsel og induceret drift begge afvist fail-closed. Fordi
kopien er en restore af prod, var den øvede `red_publicer_personer` den
**live** definition — ikke `db-migrations.sql`'s.

---

## `red_slet_person` DEPLOYET til prod og verificeret (2026-08-20)

Migrationen er kørt mod prod i én transaktion: begge funktioner genudgivet,
`person_slaegt_membership` og `person_lineage_membership` registreret i
`version_pk_registry` med `log_change`-triggere.

Backup før skrivning:
`work/task29-red-slet-person-deploy/pre-red-slet-person-20260820-201833.dump`
(6,1 MB, 0600), SHA-256 `52b64e806fd830727db7a6f1a77591fc20e12af22472bc0637966a2dc90622d9`.

**Alle tre nye db-verify-blokke bestod mod prod** (kørt i en transaktion der
blev rullet tilbage):

- narrativ-binding + slægts-/linjemedlemskab fjernet, `source_record` bevaret
- Q's hændelse bevaret, `relation_id`-ankeret løsnet
- persona-bundet person afvist med `PERSON_HAR_KILDEIDENTITET`

**Verificeret på ægte data:** person 924 (én kildebinding) kunne slettes i en
rullet-tilbage transaktion. Præcis den operation fejlede før med
`narrative_record_publication_narrative_id_fkey`. Prod uændret: 1811 personer.

Efterkontrol: begge funktioner er `SECURITY DEFINER` med
`search_path=public`; den live kode indeholder alle fire nye elementer; begge
medlemskabstabeller har trigger. Sikkerhedslint viser 0 SECURITY
DEFINER-funktioner i `public` uden `search_path`.

**App-laget efterprøvet:** web 773/773 og mobil 426/426 tests grønne.
Typetjek: mobil 0 fejl; web uændret på 34 præeksisterende fejl (`GeoMap.tsx`,
`mediaDedup.ts`, `humanReview1939Ui.test.ts` — ingen i de rørte filer).
`SletPreview` konstrueres præcis tre steder, og alle tre er opdateret.

**Forbehold:** `get_advisors(security)` er *ikke* kørt — MCP-forbindelsen
peger på en anden Supabase-konto. Linten ovenfor dækker samme klasse af fund
(search_path), men ikke Supabase's øvrige regler. Bør køres fra dashboardet.

**Bemærk om web-fladen:** prod bygger fra `main`, så slet-modalen dér viser
stadig den gamle tekst. De nye narrativ- og bindingstal er live i databasen,
men usynlige indtil branchen merges og Vercel bygger igen. Det er forventet,
ikke en fejlet udrulning.

## Sletnings-rutinen hærdet efter dobbelt review (2026-08-20)

Fixet ovenfor blev reviewet af Codex sol og arkitekturvurderet af fable. Tre
fund blev accepteret og rettet, ét blev afvist som uopnåeligt.

**Fortrydbarhed.** Ingen af de tabeller, `red_slet_person` nu sletter fra, stod
i `version_pk_registry` — sletningerne gav altså ingen `change_events`.
`person_slaegt_membership` og `person_lineage_membership` er nu registreret med
`log_change`-triggere. `private.narrative_record_publication` kan ikke
registreres som mekanikken ser ud; vurderingen er at tabet er
publicerings-tilstand (`record_ref`, `published_at`), ikke evidens — se
`decisions.md`.

**Hændelses-ankre.** Påvist asymmetri: sletningen samler relationer på både
subjekt- og objektsiden, mens hændelses-loaderen forankrer efter subjekt alene.
En relation Q→P kan derfor bære en hændelse under Q's narrativ, som blokerer.
Ankeret løsnes nu (`SET NULL`) i stedet for at slette en anden persons hændelse.

**Kilde-identitet.** `source_persona_identity_event` er append-only, så en
person, der én gang har haft en accepteret identitetsbeslutning, kan aldrig
hard-slettes. `red_slet_person` afviser nu tidligt med
`PERSON_HAR_KILDEIDENTITET` i stedet for en rå fremmednøglefejl halvvejs
igennem. Den varige løsning — tombstone frem for hard delete — er anbefalet,
men **ikke besluttet**.

**Afvist:** `conclusion.valgt_assertion_id` blev meldt som blokerende, men
ingen writer kan producere tilstanden (`red_upsert_fakta` og retract-stien
sætter target og valgt påstand i samme operation). Ingen defensiv kode tilføjet.

`db-verify.sql` har fået to tests mere (hændelses-ankeret og persona-afvisningen).
**Ingen af de tre nye tests er kørt** — de kræver at migrationen først er deployet.

**Målt mod prod (read-only):** 550 narrativ-bundne personer, hvoraf **8** er
blokeret af kilde-identitet. Rettelsen frigør altså 542 af 550, og
tombstone-spørgsmålet angår 8 personer — ikke bestanden. Tallet vokser dog med
hver accepteret identitetsbeslutning og bør måles igen før næste udgave.

## `red_slet_person` rettet — bindinger og medlemskaber ryddes nu (2026-08-20)

Fejlen fra samme dag (se nedenfor) er rettet i kode, men **ikke deployet**.
`red_slet_person` fjerner nu `private.narrative_record_publication`-bindingerne
før narrativerne, så sletning ikke længere strander på fremmednøglen for de 551
narrativ-bundne 1939-personer.

Gennemgangen af *alle* fremmednøgler mod `person` og `narrative` fandt to
blokerende mere end den oprindelige note kendte: `person_slaegt_membership` og
`person_lineage_membership` (begge `person_id NOT NULL` uden cascade). Begge
ryddes nu. `private.source_record` røres fortsat aldrig.

`red_slet_person_preview` er udvidet med `antal_narrativer`, `antal_bindinger`
og `antal_medlemskaber`, og både web- og mobil-slet-fladen viser tallene — en
redaktør kunne før slette en biografi uden at få det at vide.

To persona-tabeller er bevidst ladt urørt og noteret som åben beslutning i
`docs/decisions.md`: deres CHECK-constraint binder `canonical_person_id` til
`decision_status`, så feltet hverken kan slettes eller nulstilles uden en
redaktionel afgørelse.

**Status:** web-suiten er grøn (773/773), og typetjekket viser samme 34
præeksisterende fejl som før ændringen (i `GeoMap.tsx`, `mediaDedup.ts` og
`humanReview1939Ui.test.ts` — ingen i de rørte filer). Den nye `db-verify`-blok
er **ikke kørt**: sessionen havde ingen base-adgang. Deploy mod prod +
`get_advisors(security)` udestår.

## Person 975 pensioneret + fund: `red_slet_person` er brudt (2026-08-20)

Brugerens gennemlæsning af de nypublicerede poster afslørede, at person 975
(»Greve Conrad til Grevskabet Reventlow, der af legitimt Afkom kun efterlod en
Datter«, s. 509) ikke er en kildepost, men en **oversigtslinje** — hovedposten
er person 1240 (s. 550), som allerede er `samme_som`-linket til 2020-udgavens
530. 975 blev slettet (`change_set 956`); prod: 1812 → **1811 personer**.
`private.source_record` urørt på 592: registreringen af, at teksten står på
s. 509, er stadig sand.

Maskinel eftersøgning bekræftede at 975 var den eneste af de 44 publicerede
med oversigtsformulering — de øvrige korte narrativer er ægte personposter om
børn, der døde som spæde.

**Sideordnet fund:** `red_slet_person` fejler på en fremmednøgle mod
`private.narrative_record_publication` for **alle 551** narrativ-bundne
1939-personer. Funktionen er ældre end bindingstabellen. Her blev det omgået
ved at slette bindingen først i samme transaktion; den egentlige rettelse er
noteret som åben i `docs/decisions.md`.

## Fase D1: 68 personer publiceret i prod (2026-08-19)

De 44 staged 1939-probander med `published` record-binding er gjort offentligt
synlige, og `red_publicer_personer` trak som designet 24 ægtefælle-stubs med
sig — i alt **68 personer**. Prod: staged 96 → **28**. Person-, fact-,
relation- og narrativtællinger uændrede (1812 / 7199 / 2031 / 577); fasen
rører udelukkende `staged`. Efterkontrol mod `change_set 955`: 68 rørte, 68
afstagede, 68 offentligt kvalificerede (0 levende, 0 private).

Udvælgelsen byggede på tre objektive kriterier, aldrig på navne — staged
person 927 hedder »Henrik« og deler navn med otte synlige personer. To gates
lå i eksporten: 0 af de 44 var berørt af C0's uafklarede, og RPC'ens EGEN
WHERE-klausul kørt mod udvalget gav 68, så partner-effekten var bevist frem
for antaget. Rehearsal mod frisk prod-restore gav samme resultat, og en
gentaget kørsel blev afvist fail-closed.

**Fejl undervejs, som brugeren efterfølgende valgte at lade stå:**
publiceringen blev kørt mod produktionen før GO-pakken var skrevet.
Wrapper-scriptet blev kaldt med et opfundet `--dryrun`-flag, som det
ignorerede — der var ingen dry-run-tilstand, og scriptet forbandt til prod.
Ændringen var indholdsmæssigt den godkendte, men rækkefølgen var forkert.
Wrapper'en kræver nu `--jeg-mener-det` og afviser ukendte argumenter.

Rest: 28 staged (7 blokerede af C0/C3, 21 ægtefæller til D2). Redegørelse:
`docs/superpowers/reviews/1939-v50-fase-d1-readiness.md`.

## Fase C0: de 41 »ægte nye« records gennemgået — afventer afgørelser (2026-08-19)

Fase B efterlod narrativer med gammel tekst, fordi 41 kilderecords var
klassificeret »ægte nye« uden baseline-tilknytning. C0 bygger grundlaget for
at omgøre de klassifikationer: read-only prod-eksport (577 narrativer, 551
bindinger), deterministisk matchning mod hele bestanden, og en token-fil med
41 udfyldte anbefalinger. **Intet skrevet til prod.**

Fordeling: 9 kobling · 1 stillingtagen · 5 for kort · 7 sammenlægning ·
11 uden kandidat · 8 allerede færdige. Lukning: 26 personer m. gammel tekst
(ikke 23 — binding-proxyen viste sig at være et supersæt af den empiriske
liste og fangede 991, 1791, 1795), 9 løst i C0, 8 udskudt til C3, **9
uforklarede** (933, 934, 935, 940, 991, 1135, 1791, 1795, 1802). Alle 11
»uden kandidat« har dækning 0.00 — de er formentlig modstykker til de
uforklarede, men teksterne er for beskadigede til maskinel afgørelse.

To fejl i C0's eget værktøj fanget af dets egne gates: (1) tekstmålet var
længde-asymmetrisk i begge udgaver — `ratio()` gav 0.015 for en perfekt
delstreng i et langt narrativ, og min-normaliseret dækning gjorde derefter
korte modparter promiskuøse (spredte bogstaver → 1.00); løst med krav om ét
sammenhængende anker. (2) Otte af de 41 var allerede materialiseret som
personer i task 25 — import-preview er fra før den kørte — og et
koblingsforslag ville have kollideret med deres UNIQUE narrativ-binding.

**Afgørelser truffet samme dag:** alle 41 afgjort, 0 uafklarede — 10 kobling,
16 ny, 7 til C3, 8 allerede færdige. De seks tvivlstilfælde blev afgjort ved at
læse kildens og databasens tekst side om side: R37 er tegn-for-tegn identisk
med person 991, de fem øvrige er strukturelle oversigtslinjer eller (R10) en
forveksling af en 1700-tals-post med en person født 1864. Bemærk til
efterkørslen: koblingen R40 → person 1017 erstatter dennes tekst med afsnit A)
alene — en reparation af en gammel grænsefejl, men den fjerner synligt indhold,
hvis B)-del hører til person 1021 og følger med i C3.

Rapport: `docs/superpowers/reviews/1939-v50-fase-c0-linkage-report.md`.
67 pytest-tests + 9 R-assertions; output byte-identisk under tre
`PYTHONHASHSEED`-værdier.

## Fase B: 551 biografier erstattet med evidensbaseret, renset tekst (2026-08-19)

Programmets oprindelige formål er nået: de fejlbehæftede narrativer fra den
første 1939-import er erstattet af tekst udtrukket direkte fra det
menneskeverificerede grænsearbejde i Calamari-OCR'en — og normaliseret til
læsbar prosa.

**Normaliseringen (`narrative_norm_v1`):** 2.304 OCR-linjeskift samlet til
mellemrum, 584 orddelinger sammentrukket (10 kompositum-navne bevaret),
**499 søskende-ordenstal strippet** (»1. Sybille Malvina Lonny« →
»Sybille Malvina Lonny«), 73 sidemarkører fjernet. Afsnit, tegnsætning,
stavning og OCR-egenheder er urørt — det er evidens, ikke redaktion.
Slutinvarianter håndhæves i koden: ingen `### PAGE`, intet enligt
linjeskift, ingen trailing whitespace.

**Menneskeligt checkpoint:** 178 usikre tilfælde (168 ubeviste
sammentrækninger + 8 tvetydige bindestreger + 2 ordenstals-varianter) blev
afgjort af brugeren i en token-fil efter grænseflade-mønstret (ret kun
tokenet; fail-closed konverter afviser enhver anden ændring). Resultat: 165
merge, 11 keep, 2 strip — bl.a. `kar-og` bevaret frem for det meningsløse
»karog«, og begge ordenstals-varianter strippet.

**Prod-apply:** 551 narrativer (543 eksisterende + de 8 nye), 543 nye
record-bindinger publiceret (551 i alt), 2 dokumenterede sidehenvisnings-
rettelser (person 975: 508→509, 986: 503→505 — gamle importfejl, fanget af
writerens værn og verificeret mod grænsematerialet). Nul kanonisk delta:
1.812 personer, 7.199 facts, 2.031 relationer, 682 familier uændret. Alle
577 narrativers samlede hash i prod er identisk med rehearsal-basens
(`8a79112e…`). Backup før apply:
`daa-production-before-phase-b-apply-20260819-172157.dump` (0600, SHA
`cfe40b7d…`). Fortryd: ét change_set med de gamle tekster bevaret.

**To fælder fanget undervejs:** writerens replay-værn dækkede kun teksten,
selv om `red_upsert_narrativ` også skriver `privat` og `side` — en post med
`privat=true` ville tavst være blevet offentlig (invariant 8). Og writerens
SQL-`digest()` var ukvalificeret; prods `search_path` mangler `extensions`,
så applyen ville være fejlet — fanget af en read-only probe før skrivning.

## Fase A: fuldt kilderegnskab i prod — 592/592 records forankret (2026-08-18 aften)

Det menneskeverificerede grænsearbejdes komplette kilderegnskab er nu i
produktionsdatabasen: fase A-applyen skrev de 584 resterende source records
(batch `328a813a…`, 584 source_evidence-events, nul kanonisk delta) oven på
de 243 eksisterende. Prod-evidenslaget står nu på 592 records / 897 byte-
ankre-occurrences-observationer-mentions, alle bundet til Calamari-
renditionen. 235 nøgler deles bevidst med task 25's claim-rækker (helpost-
vs. claim-granularitet; append-only-trigger gør kind-overskrivning
strukturelt umulig).

Bygget efter subagent-metoden (4 tasks, 2 fix-runder, uafhængige reviews
der genudledte artefakterne selv, fable-slutreview clean): deterministisk
manifest-bygger (fil-SHA `1945416b…`, content-SHA `19d72155…` = DB'ens
idempotens-nøgle), hard-låst R-writer (eksplicit `--dry-run|--apply`, delt
advisory-lås med task 25-writeren), rehearsal mod frisk prod-restore med
byte-identiske baselines og bevist idempotent replay. Backup før apply:
`daa-production-before-phase-a-apply-20260818-190120.dump` (0600, SHA
`50d62309…`). GO-pakke: `docs/superpowers/reviews/1939-v50-phase-a-readiness.md`.
Næste: fase B — narrativ-erstatning (478 ændrede) inkl.
ombrydnings-normalisering.

## Afgrænset 1939 v50-production-writer kørt i prod: publikation + cutover (2026-08-18)

Denne afgrænsede production-writer-leverance er udført og verificeret i
produktion; entryen dokumenterer ikke, at hele den evidensbaserede 1939
v50-strøm eller det generelle genimportprogram er afsluttet. Tidligere på dagen
(Codex): production apply (8 staged summary-personer 1846-1853 + 305
source-only evidensobjekter, batch `560c39f8…`) og name-completion apply (8
kildebundne navnefakta, batch `0b0055f6…`). Derefter (denne session):

- **Narrativ-publikation:** `red_publicer_narrative_record` hærdet til
  draft→published med eksakt felt-match (`FOR UPDATE`, mismatch fejler uden
  mutation); DDL deployet via `apply_migration` (RPC-md5 `6e888307…`,
  `get_advisors(security)` uden nye fund); de 8 draft-bindinger publiceret via
  hash-låst, atomisk DO-blok genereret deterministisk fra manifestet.
- **Cutover:** gennem skemaets autoriserede vej —
  `red_authorize_1939_v50_cutover` → `red_activate_1939_v50_batch` (fuld
  integritetskontrol af kæden source-batch ↔ completion ↔ facts/citations ↔
  personae) satte `staged=false` for præcis de 8. Batch `activated`,
  autorisation `consumed`.
- **Efterkontrol:** alle 8 offentligt kvalificerede (afdøde, ikke-private, navn
  sat), record-provenance synlig 8/8, nul-delta i øvrigt (1.812 personer,
  7.199 facts, 321 write-events). Umiddelbare backups før hvert skrivetrin
  (publikation: `…narrative-publication-20260818-151116.dump`; cutover:
  `…1939-v50-cutover-20260818-151949.dump`), begge 0600 + SHA-256-noteret.

Rehearsal forinden: endelig real-DBI-kørsel mod frisk produktionsækvivalent
restore med byte-identiske før/efter-baselines (0 persistens — previewets
gateway har ingen commit-operation). Rapporter i
`work/task25-1939-v50-production-writer/`. Læring: Supabase MCP `execute_sql`
kører i read-only transaktion — skrivninger går via `apply_migration` eller
direkte psql; første apply-forsøg abortede derfor fail-closed uden ændringer.
Udestår: manuel browser-test af de 8 poster i web-fladen.

## Hele 1939-bogen gennemgået i tekstfladen (2026-08-10)

Mennesket har været igennem alle 86 sider. Skæringssættet gik fra 446 forudsatte til
**651**: 414 beholdt, 32 forkastet, 237 nye — plus **132 udeladelser** af tekst der ikke
hører til nogen post (overskrifter, slægtled-etiketter og indledende oversigter). Målt
mod bogens egen evidens er dækningen lukket: **alle 68 trykte postnumre i ejerløs tekst
er nu enten skåret eller udeladt**, mod 68 uden ejer ved fase 1's afslutning.

To fejl fundet undervejs, begge af den slags ingen gate kan se:

**76 udeladelser begyndte ét tegn efter et linjeskift**, så overskriftens første bogstav
blev stående som ejet tekst (`eneralmajor` i stedet for `Generalmajor`). Brugeren fandt
én; en måling fandt de øvrige 75. Rettet maskinelt efter en entydig regel og efterprøvet
på en anden egenskab end den rettede: udeladelser der starter ved et linjeskift gik fra
53 til 129, uden overlap eller tomme områder. Fejlen kunne ikke genskabes som en levende
fejl i den nuværende flade — tre genindlæsninger, begge tag-skrivemåder og gen-indlæsning
via `--markeringer` gav alle nul afvigelse — så årsagen står åben.

**Sidetallet 598 dækker to kildesider.** Fremskridtet var nøglet på det trykte tal, så
86 af 86 var uopnåeligt, og — værre — kvittering for den ene side fik den anden til at
fremstå gennemgået. Identiteten er nu kildesiden (altid unik), det trykte tal en etiket
(`PDF-side 598 (1/2)`), og gamle eksporter oversættes fail-closed: et tvetydigt sidetal
markerer ingen af siderne og rapporteres.

Nyt: `check_graenseflade_export.py` kontrollerer en menneskelig gennemgang for de
fejlmåder byte-gaten ikke kan se (én-tegns-forskydning, overlap, skæringer midt i en
linje, trykte numre uden ejer, diff mod forrige eksport).
`docs/superpowers/plans/2026-08-10-graenseflade-overdragelse.md` er en selvstændig
overdragelsesprompt med invarianter, verifikationsveje og fem udestående opgaver.

Tre gange kaldte en kontrol korrekt arbejde for en fejl: den ledte efter en skæring
*inde i* et hul (den rigtige placering er kanten), viste linjen *før* en skæring ved et
linjeslut, og krævede at udeladelser flugtede med linjer. Verificér mod noget kilden selv
siger — bogens trykte postnumre — ikke mod din egen definition af færdig.

## Grænsekontrollen som én tekst frem for 446 kasser (2026-08-09)

Fase 1's flade besvarede "er denne skæring rigtig?" én kasse ad gangen, men fase 1's
egentlige fund var dækningen: 75,3 % af Calamari-teksten er ejet af en post, og 101
poster ejer intet. Et hul er praktisk talt usynligt i en flade, der kun viser
skæringer mellem spænd, som allerede findes. Ny flade (brugerens forslag): hele
teksten i én tekstboks, skæringerne som markørlinjer, navigation via browserens egen
søgning. Markøren siger kun "her klippes"; ejerskab afgøres i en senere runde.
Tavshed er godkendelse, så eksporten registrerer i stedet ændringen mod de 446
forudsatte. Gæt inde i huller er forslag, der kun tæller, hvis mennesket fjerner
ordet `FORSLAG?`.

Kildeteksten bruger allerede `###` til sine egne 86 sidemarkører, så fladens markører
fik `===`: ellers ville integritetskontrollen fjerne bogens egne linjer sammen med
vores, og en sletning i kilden kunne passere ubemærket. Kontrollen stripper kun
navngivne mønstre og byte-sammenligner resten med kilden, løbende og ikke først ved
eksport; eksport er umulig — ikke frarådet — mens den er brudt.

Målingen korrigerede to tal, vi troede vi kendte: de 46.015 ejerløse tegn sidder i
**97 huller, ikke 355** (258 af "hullerne" er linjeskiftet mellem to poster), og
kilden er 186.655 tegn, ikke 189.671 — det tal var bytes. Tre fejl fundet ved at køre
mod rigtige data frem for syntetiske: generatoren krævede at hver skæring lå ved et
linjestart (352 af 446 gør ikke, de ligger ved linjens slut), 256 bannere annoncerede
et linjeskift som ejerløs tekst, og **to huller med rigtig tekst — 868 og 6.330 tegn —
var helt usynlige, fordi koden krævede en nabo på begge sider.** Dokumentets kant har
ingen nabo. Samme fejlmønster som dagen før: fravær af bevis læst som bevis på fravær.

Verificeret i Chromium mod rigtige data: 21/21 kontroller, inkl. at en eksport kan
læses tilbage i en ny fil (445 forudsatte + 1 egen skæring overlevede). Suiten er
1.106 grønne. Resultatet er et skæringssæt og review-/fil-GO — ingen materialisering;
afløsning af accepteret evidens kræver fortsat en autoriseret operation (beslutning
2026-08-08).

## Medie-metadata-udvidelse (2026-08-06)

Udvider hvad der kan registreres om et medie, så eksternt hentede billeder
(fx fra Deutsche Digitale Bibliothek) kan håndteres korrekt: 12 nye
medie-faktatyper som `vocab`-seeds (kilde-URL, kilde-institution, eksternt
objekt-ID, hentedato, fotograf, rettighedshaver, kreditlinje, beskrivelse,
alt-tekst, teknik, fysiske mål, datering) — data, ikke nye kolonner
(invariant 2+3).

RLS skærpes samtidig (MM-01): `entitet_offentlig('media', id)` returnerede
hidtil ubetinget `true`, så anon og medlemmer kunne læse fakta på
upublicerede medier. Funktionen kalder nu `media_rettigheder_ok(p_id)`, så
media-fakta følger samme publiceringsgate som mediet selv. Redaktionen er
uberørt (additivt `redaktion_read`-lag).

Redaktør-overlayet (`MediaDetaljeOverlay`) får feltgrupper for kilde, ophav,
rettigheder, beskrivelse, fysisk objekt og datering, med præudfyld fra
eksisterende fakta og proveniens-værn (kun ændrede felter gensendes ved
gem, så uændrede værdier ikke degraderes til "kilde mangler"). Læser-visningen
viser kreditlinjen altid når den er udfyldt (juridisk krav ved
CC-licenser, må ikke gemmes bag fold), kilde-URL som ægte link, historik-prosa
foldbar, og `alt_tekst` på thumbnail/lightbox.

Status: 733 web-tests grønne. DB-migrationen (vocab-seeds + RLS-skærpelse)
er IKKE kørt mod prod endnu — gated, kræver eksplicit go (se
`docs/superpowers/plans/2026-08-06-medie-metadata.md`, Task 7).

## Menneskegodkendte 1939-valg kan efterforankres fail-closed (2026-08-06)

Et uafhængigt review fandt en reel blindgyde: browserens fagligt godkendte
kandidatvalg kunne eksporteres, men ingen komponent producerede den
anchored-candidates-wrapper, som slutkonverteringen kræver. Den nye
`anchor_review_choices_1939.py` validerer eksport og kildehashes, genskaber det
valgte Calamari-span deterministisk, registrerer en invariant rå-OCR-bro hvor den
findes og ellers en eksplicit menneskelig approval. Den skriver samtidig en
omskrevet choice-eksport og komponerer de nye human-entries ind i et obligatorisk,
komplet source-bundet base-evidence-bundle; ingen `presentation:`-identitet bliver
accepteret direkte. Base-entries med blockers eller eksisterende positiv evidens
kan ikke erstattes, og global retained-auto + human-injektivitet valideres før output.

Real-data-replayet bevarede alle 25 ikke-audit menneskevalg uden fejlmatch: 13 fik
bytevalideret råbro og 12 approval alene; konverteringen gav 25 `accepteret`, de
fem `no_candidate_fits` forblev parkeret som `menneskeark`, og alle fem auditvalg
blev `audit_confirmed`. En eksporteret 35-valgs kladde kan desuden genindlejres
felt-for-felt i et nyt menneskeark. Task-5-outputtet `{decisions, audit_results}`
joines som `--review` mod composed evidence som `--evidence`. Resultatet er et
review-/filworkflow; der findes ingen approval-capable privat coverage-materializer,
og resultatet er derfor ikke coverage-materialiserings-, database-, loader- eller
deployment-GO.

## Ægte links i web-fladen + tydeligere "Samme person" (2026-08-01)

Al navigation i `web/` var `<div onClick>`/`<span onClick>`: ingen højreklik →
"åbn i nyt vindue", intet cmd/ctrl-klik, intet midterklik, ingen tastaturfokus.
Ny primitiv `web/src/Link.tsx` renderer et rigtigt `<a href>` og afgiver klikket
til browseren ved modifier-/ikke-venstreklik; ~14 komponenter konverteret i
begge flader (redaktørbord + følgesvend + forsidens feed). Venstreklik-adfærden
er uændret overalt — `onNavigate` bevarer hvert kaldesteds egen handler.

Redaktørens "Samme person"-rækker viser nu `KANONISK`/`ALIAS` + årstal, og
navnet linker til modpartens post (rå id — redaktøren arbejder i
skrive-id-rummet). Teksten beskriver **relationen**, ikke resultatet: et
samme_som-link medfører ikke altid en foldning, jf. dialogens "Foldes ikke
endnu"-advarsel.

To fejl fanget undervejs, begge reproduceret før rettelse:

- **Dobbelt-navigation ved cmd-klik.** Primitiven afgav klikket til browseren
  FØR `stopPropagation`, så et kort-`onClick` omkring ankeret navigerede den
  aktuelle fane samtidig med at browseren åbnede en ny.
- **Våben-feedkortet mistede sit layout.** Den delte klikbare flade satte
  `display: 'block'` som overstyring i stedet for default, så kortets eget
  `display: 'flex'` blev slået ihjel. Regressionstest tilføjet.

Fem eksisterende tests asserterede rollen `button` på elementer der nu er
ankre. Assertionerne er rettet, ikke komponenterne: at åbne en person ER
navigation, så rollen skal være `link` — og Space aktiverer ikke et anker
(kun klik og Enter).

Status: 672 web-tests + 403 core + 129 feed grønne, `tsc -b` ren, Playwright
grøn. Manuel browser-verifikation udestår. Review-spor:
`docs/reviews/aegte-links-plan-review-2026-08-01.md`.

## Trin B: fakta-efterudtrækket i prod — v3 live (2026-07-31, aften)

Anden replace samme dag (kæden er nu rutine): terra udtrak fakta af alle 546
narrativer (22 batches, 36 retries, tom retry-kø); Codex' kvote løb tør EFTER
udtrækket, så merge/validering blev kørt deterministisk af Claude
(efterudtraek_1939.py: fail-closed merge, 11 elementer saneret med log,
R7-span-gate, byte-verificeret genmerge). Dækning i prod: dåb 0→50, titel
266→309, død 344→352, vielser 478 familie-fakta, 713 supplerede
ægteskabsfelter (bl.a. partner-datoer), +17 nye ægtefælle-stubs; fødsel
362→370 — mønster-sweep bekræftede at resten reelt ikke har fødselsdato i
bogen (tidlige poster). Prod: 1804 personer. Alle redaktionelle invarianter
grønne — inkl. det NYE redaktionelle arbejde fra i aften (45 change_events
efter eftermiddagens load), som replace-kørslen beviste sig mod. Undervejs:
delt-workdir-race (anden session skiftede branch under terra-kørslen) →
stoppet, karantænet, genkørt rent med selektivt valideret batch-genbrug.
Rest: 157 ægteskabsfelt-konflikter rapporteret (redaktionelt), 78 uopløste
barn-opslag, Codex-kvote tom til 5/8 (rammer kun kommende store opgaver).

## FØRSTE ÆGTE PROD-REPLACE: 1939-v2-artefaktet live (2026-07-31)

Replay-kæden brugt skarpt mod prod for første gang — hele dagens kæde fra
GO-betingelser til levende data i én session:

- **Registeret gjort v2-klart** (godkendelse A-D): 43 om-nøglinger anvendt
  (18 auto + 25 fra sols kalibrerede evidenspas, alle tekst-anker-krydstjekkede),
  55 nye identiteter mintet, 7 indledningsoversigter afvist som dubletter af
  navngivne detaljeposter, 23 strukturelle fund står som bortfaldne (redaktionel
  prod-oprydning senere). Reconcile: 546 entydige / 0 tvetydige / 0 uforklarede.
- **Nyt artefakt `clean_1939_v2.json`** (build_1939_v2.py): 546 poster — struktur
  fra raw.txt (v2-segmenteringens 48 unummererede stamfædre/oversigter), narrativ
  fra Calamari hvor krydstjekket match findes (415/131), grønt manifest.
- **Ny-klassen i loaderen**: replay-designets fjerde udfald implementeret
  (registerkendte poster uden prod-person oprettes ad append-vejen) — fanget af
  gate-kæden, sol-reviewet GO.
- **Prod-kørslen**: 491 matchede (person-id'er bevaret), 55 nye oprettet,
  23 bortfaldne urørte, 289 unioner genbrugt med id-stabile stubs, 1 redaktionel
  familie fredet. Uafhængigt før/efter-snapshot mod prod: samme_som, change_events,
  stub-id'er, bookmarks alle byte-identiske. Prod: 1787 personer, 569
  1939-narrativer. 14 nye poster står bevidst uden navn (fail-closed frem for
  fabrikation — redaktionel opgave).
- Kendt rest: 78 uopløste barn-opslag (work/load-unresolved.csv), 4 nr_range-mål
  peger på bortfaldne, LOW-fund (nul-match-kant i replace-guard, fail-safe).

## Replay-GO-betingelser opfyldt: destruktiv --replace-test grøn + manifest-hul lukket (2026-07-31)

Begge GO-betingelser fra replay-designet er nu opfyldt (detaljer i
`docs/replay-source-scoped-design.md` §Kendte v1-begrænsninger):

- **Destruktiv integrationstest mod lokal prod-kopi:** frisk pg_dump af prod
  (1:1 verificeret på 8 nøgletal) → skarp `--replace` af DAA 1939: 514 matchede,
  person-id'er bevaret, alle redaktionelle invarianter identiske i et
  UAFHÆNGIGT md5-snapshot før/efter (ikke kun loaderens egen verifikation),
  0 genoplivede historik-id'er, fixpoint ved gentaget kørsel. R-suiten 543/543.
- **Sekvens-gulv-migrationen APPLIED TIL PROD** (efter lokal rehearsal på
  prod-kopien): fact-sekvens 6836→6837 (eneste kollision — præcis den
  id-genoplivningsklasse dry-run-fundet forudsagde), øvrige 24 tabeller no-op.
  Efterverificeret: alle 25 sekvenser står over gulvet
  (GREATEST(levende max, historik-max)), 0 brud.
- **Manifest-hullet lukket:** convert_1939 skriver nu gate-manifest (#126) i
  samme serialisering som clean-filen; eksisterende clean_1939.json fik ægte
  manifest efter bevist byte-identisk re-serialisering (515/515 rene) — gaten
  er GRØN uden `--force-gate`.
- **Sidegevinst:** #126-gaten havde brudt den miljøgatede DB-smoke-test
  (fixture uden manifest) — testen skriver nu ærligt manifest pr. loader-input.

**Næste:** (1) sekvens-gulv til prod, (2) trin 4-designrunde (familie-graf-
replace) — indtil da bevarer `--replace` bevidst loader-oprettede familie-kanter.

## Trin 4: familie-graf-replace bygget + destruktivt testet (2026-07-31, samme dag)

Replay-kædens sidste trin (designet + implementeret + testet i én session, commit
53fd921): `--replace` erstatter nu også familie-grafen. Kerneprincip: **strukturen
(family-id + stub-person-id) genbruges via match; indholdet erstattes.** Stubs kan
aldrig slettes/genoprettes — empirien viste at 209 af 296 gift-ind-stubs bærer
redaktionelle samme_som-links (tvær-udgave-ægtefælle-matchning); deres person-id'er
er redaktionel valuta. Union-match i fire faser (navn+ordinal → navn → ordinal →
token-overlap), alle tvetydigheder fail-closed. Fredede familier (change_event-spor)
springes helt over. Testen mod lokal prod-kopi fangede to ægte fund: Iven-casen
(I-72 gift med to forskellige kvinder der begge hed Margarethe Rantzau — ordinal
afgør) og en latent nøgle-bug (pmap record_key-nøglet, pass 2 slår linje-nøglet
op — ville knække ethvert UUID-nøglet artefakt, også i append). Uafhængigt
md5-snapshot 100 % identisk før/efter; 569/569 tests.

**Sol-review: GO efter tre adversarialer runder** (77d2aa2 → b2f47d5 → 50d58fc).
Runderne fandt og lukkede: familie-ejerskab uden positiv afgrænsning (nu
to-grenet: evidens fuldt citeret mod source ELLER positivt proveniens-bevis
pr. nul-evidens-medlem via fakta-citations, fail-closed for personer uden
proveniens — begge omgåelsesklasser bevist lukket med injicerede syntetiske
legacy-familier mod prod-kopien), fase 0-fixpoint-brud ved artefakt-
navnedubletter (nu up-front fail-closed, kørsel-uafhængigt) og NA-navne-hits
i R's subsetting. Slutfacit: 582/582 tests, ægte kørsel stabil 295 genbrugte
unioner / 19 parkeringer / 1 fredet / 0 bortfaldne. **Hele replay-kæden
(trin 1-4) er hermed komplet og GO'et — klar til ægte prod-replace når
re-ekstraktionen (v2-segmentering) foreligger.**

## Helhedsreview → slutark lukket → replay-kæden bygget (2026-07-30/31)

Én sammenhængende session fra review til fungerende replace-lag:

- **Helhedsreview** (multi-agent + Codex-krydstjek + prod-verifikation): redaktør-delen,
  data-import og missed opportunities — 34 fund, rapport i `docs/reviews/helhedsreview-
  redaktoer-import-muligheder-2026-07-30.md`, affødte issue #123-#133. Hoveddomme: begge
  tilgange gode nok; strukturel kernefejl = import/redaktion som to adskilte skriveveje.
- **Slutarket afgjort**: alle 22 manuelle om-nøglings-afgørelser (21 adresser + 2.11 som
  eneste ægte dublet af de 4 mistænkte — de 3 andre var delt-narrativ-fejlklip, afgjort
  via artefaktets navn/nr_label). Registeret opdateret: 514/514 aktive med trykt adresse;
  `data/identitet/1939.json` synket. 2.11-dubletten prod-håndteret (person 1213 slettet
  FK-ordnet; overleverens fejlklippede narrativ samtidig rettet).
- **Før-næste-load-gates** (PR #134, merged): reset tømmer nu versioneringshistorik (#124),
  navn≠ref-guard mod spøgelses-unioner (#125), gate-manifest binder valideringsresultat
  kryptografisk til artefaktet (#126). Closes #124 #125 #126.
- **IDENTITY-migrationen bygget + APPLIED TIL PROD** (PR #135): 25 tabeller GENERATED BY
  DEFAULT AS IDENTITY, 26 RPC'er omskrevet fra max(id)+1 til DEFAULT-inserts, alle fire
  loadere fik lås-kontrakt (kanonisk låseorden) + fail-closed sekvens-sync; to legacy-
  writers retired. Dual-review: sol NO-GO → 6 fund lukket → GO → applied + verificeret.
- **Replay-kædens trin 2+3**: dry-run-matchrapporten (`replace_dryrun.R`, kørt mod prod:
  514/515 entydige, 0 huller; tre designfund inkl. narrativ-undtagelsen) og `--replace`-
  mode i loaderen (person-scoped replace: bevarer person-id'er, positivt source-ejerskab,
  blokerende guards + invariant-efterverifikation). To sol-runder: 3 blockers + 2 rest-
  punkter alle lukket; hærdet dry-run fangede selv id-genoplivningsklassen (change_events
  over slettede rækker > levende max) → id-gulv = GREATEST(max, historik-max) overalt +
  ny sekvens-gulv-migrationssektion (endnu ikke applied til prod — bør køres snarest).
- Forudsætning "record_key-backfill" viste sig allerede opfyldt (prods 514 nøgler =
  registerets aktive book_post_ids 1:1 — det gamle 591/1733-tal talte stub-personer
  uden external_id-række).

## 1939-identitet: fra LLM-lokatorer til bogens trykte adresse — 445/515 i mål (2026-07-29/30)

To dages sammenhængende spor der gjorde 1939-identiteten produktionsklar på registersiden:

- **Identitetsregisteret hærdet** (#116): dublet-vagt i reconcile, perturbationsharness
  (kravet er nul FORKERTE match, ikke nul tvetydige), nabo-vagt mod sidedrift, og de 59
  side-driftede registerposter afstemt via record_key (515/0/0/0 efter).
- **Codex-review (4 fund) reconciled** : R9-lokatorgaten var aldrig koblet ind (nu i validate
  OG registeret selv), sidedrift-svagheden RETTET med nabo-vagten, loaderens manglende
  upsert/replay-lag markeret som åben blocker i planen, afstem-scriptets afgrænsning
  dokumenteret.
- **Kalibrering afgjort** (#117): terra som udtræksmodel (69 % flere embeder, stikprøve-
  verificeret ægte), prompt-hærdning kontrolkørt 5/5 mod afhugget-fejlen, R10-gate
  (er_omtale mod eget nummer-anker = review, aldrig auto-gravsætning).
- **lokal_id fra trykt struktur** (#118, #119): 2018-20 = `{linje}.{nr_label}`; 1939-profil
  i segment.py med bogens firleddede adresse (`IV.Ottende.II.6`) — grammatik empirisk
  kortlagt mod OCR-teksten (af-spærrede overskrifter "O ttende S læ gtled ,", blok-linje-
  headere, pegepind-vs-header-skel via centrering). Målt: 505/505/505 unikke, delt-narrativ-
  problemet elimineret (4.814 vs 80.192 tegn), og Cay Friedrich-oversigten (den gamle
  dublet-kilde) afvises nu ved kilden.
- **Registeret om-nøglet** (#120, #121): tekst-anker-bro + l↔1-normalisering + id-afkodning
  kalibreret mod kendt facit — 445/515 flyttet automatisk, alle nummer-krydstjekkede,
  0 tvetydige. Pegepind-krydstjek i kvalitetsrapporten fandt 14 ægte OCR-tabte afsnits-
  romaner (bogens dobbeltbogføring som facitliste).
- **Udestår:** 22 ægte menneskeafgørelser (slutark i work-mappen), 48 strukturelt parkerede
  stamfædre/oversigtsposter (afventer v2-segmentering af unummererede), og loaderens
  upsert/replay-lag — den sidste store blocker før re-ekstraktion kan føre til load.

## Personers OCR-kvalitetsark — røgtest udført, arket i drift (2026-07-29)

Den manuelle redaktør-røgtest fra runbookens §4 er kørt af brugeren i browseren og meldt OK —
inklusive prøvekørsels-punktet, der bekræfter at panelet nægter at gemme mens dry-run er slået til.
`smoke_verified` er dermed opnået, og kvalitetsarket er i fuld drift for de poster der har et
importanker.

**Rækkevidde målt samme dag:** 591 af 1733 personer (34 %) er redigerbare — alle DAA 2018-20's
hovedposter, 100 %. De øvrige 1142 er blokeret af samme rod: `red_ret_ocr_felt` forankrer på
`(import_key, record_key)`, og de mangler det ene eller begge. To planer udestår, ingen af dem
skrevet: 1939-identitet (811 personer, blokeret af en åben beslutning) og ægtefælle-forankring
(627 personer, ikke blokeret af noget). De overlapper på de 296 1939-ægtefæller, som rammes af
begge.

## 1939: Den fyenske Linje fik egen linje og omstridt slægtskab (2026-07-29)

De 26 personer i DAA 1939s linje VI kan aldrig matches mod DAA 2018-20, fordi
2018-20-forfatteren bevidst udelod dem. Bogen selv er dog mere forbeholden end
"de hører ikke til": 1939 skriver at de førte Reventlowernes murtinde men et
**helt andet hjelmtegn**, at efterkommerne *"lejlighedsvis har ført
Reventlow-Navnet"* og regnede sig til slægten, *"men om den fyenske Linjes
Samhørighed med de holstenske og meklenborgske Reventlower kan intet oplyses."*
Begge udgaver er altså enige om at slægtskabet er udokumenteret; de er uenige om
hvad man så gør.

Modelleret som to adskilte påstande frem for én:

- **Navnet hævdes.** Linjen får `parent_lineage_id=6` (slægtsroden) og arver
  dermed slægtsnavnet — "Henrik Jensen" vises nu som *Henrik Jensen Reventlow*,
  som bogen ville skrive ham. `slaegtsnavn=NULL` blev forkastet: det ville
  benægte et dokumenteret faktum for at udtrykke tvivl om et andet.
- **Slægtskabet hævdes ikke.** En `gren_af`-relation (lineage 7 → 6) med
  `konfidens='omstridt'` bærer selve afstamningspåstanden, med assertions og
  citationer fra **begge** udgaver og en `conclusion` med status `omstridt`.
  Skemaet foreskriver netop dette: *"parent_lineage_id er den hurtige FK;
  'gren_af'-relationen bærer evidens/konfidens."*

Udført i `change_set` 788: ny `lineage` 7 (source 3, kode VI), `linje='VI'` på de
26 (person 1437–1462), rolle `gren_af` tilføjet vokabularet. Verificeret positivt
før kørsel: artefaktets 26 `Lfyn`-poster står i nøjagtig samme navnerækkefølge som
DB'ens nr 514–539. Rehearset i rullet-tilbage transaktion. Ingen sideeffekt: de
øvrige 489 1939-personer og alle 2018-20-personer er urørte, slægtsnavns-
karantænen er fortsat tom.

**Faldgruber fundet undervejs (vigtige for det videre arbejde):**

1. **IV og V er byttet om mellem udgaverne.** 1939 IV = "Den danske grevelige
   Linje af 1673" = 2018-20 **V**; 1939 V = "grevelige Linje af 1767" = 2018-20
   **IV**. Enhver logik der bærer et romertal på tværs af udgaver matcher stille
   to forkerte linjer. `matchUdgaver` slår heldigvis op på `${source_id}:${kode}`.
2. **1939 er uenig med sig selv:** indledningen nummererer den fyenske som IV,
   brødteksten som VI.
3. **"A. Den holstenske Linje"** i den rensede OCR er en fejllæsning; `raw.txt`
   har "I".

**Matcher-filteret er med.** `MatchLineageRow` har fået `udenforMatchning`, og
`buildMatchPersoner` sætter et tilsvarende flag pr. person. `SammenlignUdgaver`
springer dem over **før** frames bygges, så de hverken bliver arbejdsemne eller
kandidat — 2018-20 er nyeste udgave, så uden filteret lå de 26 i *kandidat*-puljen
og kunne foreslås som match for 2018-20-personer. Flaget udledes i `fetchLineages`
fra `gren_af`-relationen, så reglen står ét sted og `lineage.status` (fri tekst)
aldrig parses. Fejler relations-opslaget, undtages ingen: at vise for mange
kandidater er en irritation, at skjule en ægte kandidat er et datatab. Testet på
begge sider — også at flaget ikke smitter mellem udgaver med samme linjekode
(opslag på `(source_id, kode)`, ikke kode alene; jf. IV/V-ombytningen).

**Udestår også:** de øvrige 489 1939-personer har fortsat den syntetiske
`linje='1939'`. Strukturen findes allerede i loaderens input (`_ctx.linje`,
`lokal_id`-præfikser som `Lfyn`/`LGallentin`/`HL`), men `_ctx.linje` er
LLM-udledt og hullet (222 poster uden værdi, mange "udledt"/"ukendt"), så en fuld
omlægning er sit eget stykke arbejde — og konverteren skal med, ellers ruller en
genindlæsning ændringen tilbage.

## 2018-20: bogens apparat bløt ind i sidste posts narrativ (2026-07-29)

Brugeren bemærkede at person 391 — en nulevende, født 2001 — havde et narrativ
med indhold fra 1700-tallet. Det var ikke en anden persons biografi, men bogens
**portrætfortegnelse**: én korrekt sætning efterfulgt af billedtekster med 21
krydsreferencer.

**Rodårsag:** IV-94 er den sidste post i linje IV. Segmenteringen skar "fra
overskrift til sektionens slut" og slugte alt efterstillet apparat. Systematisk,
ikke tilfældigt: fire af fem linjers sidste post var ramt — I-133 (person 39),
II-35 (165) og III-129 (205) havde slugt linjetillægget *"Til denne linje hørte
formentlig…"*, III-129 og IV-94 (391) desuden portrætfortegnelsen. V-200 var ren.
Ingen andre af de 591 narrativer havde mønstret, målt på tre uafhængige signaler
(tillægsmarkør, billedtekst-ord, krydsreference-tæthed).

**Kontrolleret at intet manglede den modsatte vej:** alle 591 personer har et
narrativ, og de 71 helt korte er ægte ("Barn.", "Cord – † ung.", "Gottschalk von
Reventlow, se II. Linjen Gallentin."), også de 7 hvor en kort post følger en meget
lang forgænger. Indblødningen er ensidig — sidste post sluger efterstillet stof,
men stjæler ikke fra naboen.

**Ingen persondatalækage:** anon får 0 rækker for den nulevendes narrativ; RLS-
gaten holdt hele tiden. Verificeret.

Trimmet i `change_set` 787 inde i et `begin_change_set`, så `log_change`-triggeren
fangede før-billedet: **12.469 tegn bevaret i `change_event.foer`**, 1.014 tegn
tilbage. Fuldt fortrydbart — teksten er ikke destrueret. Rehearset mod prod i en
rullet-tilbage transaktion først; alle fire trimninger ender på en afsluttet
sætning. Efter: 0 tillæg, 0 billedord, max krydsreferencer i hele korpus = 0.

**Udestår:** selve segmenteringen er ikke rettet, så en genekstraktion af 2018-20
ville genindføre fejlen. Det slugte linjetillæg er reelt genealogisk indhold
(uplacerede personer, fx *"Hinrich von Reventlow – † før 1390"*) og hører hjemme
på linjeniveau — `narrative.subjekt_type='slaegt'` findes allerede og bruges. Begge
dele er separate opgaver.

## 1939-dubletter: 23 af 35 kandidater slettet (2026-07-28)

Oprydning efter dubletdiagnosen. Brugeren gennemgik kandidatlisten mod bogens sider og slettede
23 poster via redaktørfladens `red_slet_person` — 6 først, derefter 17.

**Resultat:** 1756 → 1733 personer, 1939-hovedposter 538 → 515, 2018-20 urørt på 591. Læser-lagets
huller i forældrelink faldt fra 62 til 44 (11,5 % → 8,5 % af 1939-posterne). Integritet efter
sletningerne: **0 forældreløse rækker** i `person_external_id`, `family_member`, `relation` (begge
retninger), `narrative` og `fact` — den FK-ordnede kaskade i RPC'en holdt.

**Korrektion til diagnosen.** Rapporten konkluderede at dubletterne *producerede* de konflikter der
satte `samme_som`-grupper i karantæne, og at sletningen ville frigøre dem. Det holdt ikke: antallet
af karantænerede grupper står uændret på **238**. De 12 blokerede poster forsvandt fordi de selv
blev slettet, ikke fordi blokeringen blev ophævet. Sammenfaldet (12 af 12 stod på slettelisten) var
ægte; årsagsretningen var en tilføjelse. Karantænerne skyldes uenighed om forældre mellem *rigtige*
personer og kræver fortsat manuelt matcharbejde.

**Sidetal tilføjet til kandidatlisten undervejs** — alle 538 1939-hovedposter har et sidetal i
citationen, så hvert par kan slås op uden at lede. De 35 par fordeler sig på 32 sider (s. 504-581).

**10 par udestår bevidst:** `nr` 68 (eneste bro til 2018-20 — matchet skal flyttes først), `nr` 54
og `nr` 102 (familiekanter skal flyttes; 102 er desuden matchet til en anden 2018-20-person end sin
makker og er ikke en bekræftet dublet), `nr` 44/94 (begge er prosaomtaler, klasse AA) og fem par med
kun én detektor.

**Sidebemærkning:** sletningerne kunne ikke udføres fra en service-forbindelse — `current_rolle()`
giver `medlem` uden en indlogget bruger, og både `red_slet_person` og dens preview kræver
`redaktion`. Rå `DELETE` blev fravalgt: den ville omgå `change_set` (ingen fortrydelse) og den
FK-ordnede kaskade. RLS-hærdningen virkede efter hensigten.

## Slægts-rod i lineage — LIVE i prod, begge trin (2026-07-28)

Forberedelse til at andre slægter end Reventlow kan bo i samme base. Alle fem linjer havde
`parent_lineage_id = NULL`, så intet knudepunkt repræsenterede selve slægten: slægtsnavnet stod
gentaget på fem rækker, og en ny slægts linjer ville lægge sig sideordnet uden noget der bandt dem
sammen. Nu findes én rod pr. slægt (`source_id`/`kode` = NULL, så den aldrig får medlemmer og er
usynlig i app'ens linje-liste), og linjerne hænger under den.

**Delt i to trin efter deploy-rækkefølge — begge nu kørt.** Trin 1 (rod + repegning + dublet-guard)
er forward-kompatibel med *begge* web-versioner, fordi grenene beholdt deres eget `slaegtsnavn`;
den kunne derfor køres uden at vente på app-deployet. Trin 2 (rydning af grenenes `slaegtsnavn`)
blev kørt efter at PR #109 var merget og deployet, fordi den daværende web læste feltet råt og
ellers ville have vist præsenslistens overskrift tom. Opdelingen var ikke formalitet: den fjernede
tidsvinduet helt frem for at gøre det kort.

Slægtsnavnet bor herefter kun på roden (id 6); alle fem grene har `slaegtsnavn = NULL` og udleder
`Reventlow` via `lineage_effective_slaegtsnavn()`.

**Verificeret mod prod efter hvert trin:** korpus-diff på `visning_efternavn`/`visning_fuldt_navn`
for alle 1756 personer viser 0 forskelle mod før-tilstanden, `slaegtsnavn_karantaene` står på 0, alle 5
grene udleder fortsat `Reventlow`, roden har 0 medlemmer, og `get_advisors(security)` er uændret på
133 lints uden nye lineage-relaterede. Frisk backup taget før kørslen
(`daa-prod-pre-slaegtsrod-20260728-141840.dump`, uden for git).

**Fejlrettet antagelse undervejs.** `narrative.subjekt_type='slaegt'` med `subjekt_id=1` ligner en
fremmednøgle til `lineage` 1 og blev i første omgang beskrevet som "slægtsteksten parkeret på linje
I". Det er forkert: id'et er en *sentinel* for hele slægten, båret som konstant i begge apper
(`SLAEGT_SUBJEKT_ID`), og `fetchAbout` filtrerer slet ikke på det. En planlagt flytning til roden
ville have koblet redaktørfladens skrivesti fra læsestien. Flytningen er ude af migrationen, og en
`db-verify`-assert fastholder det. `docs/reviews/flerslaegt-parathed-2026-07-28.md` er rettet.

**Ikke løst her:** to slægter i samme årbog har begge en "Linje I", og `lineage UNIQUE
(source_id, kode)` afviser den anden — bekræftet empirisk. Det er B1 i flerslægts-vurderingen og
kræver en beslutning om nøglerummet før næste slægt loades.

## Kilde vist for de 627 personer uden bog-nummer (2026-07-28)

Brugerfund: mange personer stod uden kildeangivelse i følgesvenden (`Ada Jessie Howard Grøn`).
Årsagen var visning, ikke data. `sourcesBy` bygges alene af `person_external_id`, som kun findes
for personer bogen gav et eget opslag; de 627 ægtefæller har intet bog-nummer, så opslaget var tomt
og `DetailPanel` skjulte hele "Kilde i Aarbogen"-blokken. 335 af dem er offentligt synlige.

Proveniensen fandtes hele tiden — invariant 1 kræver at hvert faktum er kildebundet, så alle 1756
personer har `fact → assertion → citation → source`. Målt mod prod har alle 627 **præcis én** kilde
(0 flertydige) og 296 endda sidetal. Rollefordelingen blev derfor: bog-nummeret (`Linje II, nr. 4`)
er den mest præcise reference og vinder hvor den findes, mens citationen er reglen der dækker alle.
Ada konkret: id 841 → `DAA 2018-20`, id 1690 → `DAA 1939, s. 578` — matchet til hinanden, men da
ingen af siderne har bog-nummer kunne `collapseSameAs` heller ikke redde det.

Reglen ligger i `@daa/core` (`kildeProveniens.ts`), så web og mobil deler formatering. Wiringen er
bevidst forskellig: web henter først når personen mangler bog-nummer (de ~1129 hovedposter betaler
ikke for opslag de ikke bruger), mobil bulk-henter kun `navn`-faktaet — det ene faktum hver person
beviseligt har. `citationRowsTilProveniens` findes fordi PostgREST returnerer et *objekt* for en
til-én-relation mens de genererede typer siger *array*; web slap afsted med en cast, mobil gjorde
ikke. Anon-adgang til `citation`/`assertion`/`fact` + det nestede source-join blev verificeret
empirisk mod REST-API'et, ikke udledt af at en service-key-forespørgsel lykkedes.

Ingen DB-ændringer. Merget som PR #105, CI grøn på alle 6 jobs (mobil-jobbet kørte de 2 suiter der
fejler lokalt pga. manglende `@testing-library/react-native` i `node_modules` — install-drift, ikke
kode). **Udestår:** visuel verifikation af blokken i den deployede web.

**Målt undervejs, ikke rettet:**

- **Køn mangler på 625 personer** — samme population (329 + 296 ægtefæller; hovedposter mangler 0).
  Testet kontrafaktisk om det bremser tværudgave-matchningen: 625 af 629 kan udledes af partnerens
  køn, men effekten er negativ (`auto` 267 → 258, `review` 3639 → 4003). `evidensNormaliseret`
  normaliserer allerede over de signaler der kan vurderes, så et manglende køn koster intet dér.
  Det er en visnings-/korrekthedssag, ikke en matchning-blokering, og kræver skrivning via
  `red_set_koen`.
- **Ægtefælle-dubletter behøver ikke egen liste.** `udledKilderForAegtefaeller` (#90) virker 100 %
  (627/627 får udgave), og med fladens egen config (`evidensNormaliseret: true`) har 394 af de 431
  umatchede ægtefæller mindst én kandidat. Arbejdet kan gøres i `SammenlignUdgaver` som det er.

## Kvalitetsark: navn_mangler-flaget var falsk på 1169 af 1757 rækker (2026-07-28)

Brugeren spurgte hvorfor `navn_mangler` stod ved alle. Måling: **1169 flag, nul
ægte** — hver eneste flaget række viste et navn korrekt. QA-koden målte på
`candidate_count`/`felt_vaerdi`, som begge er anker-gatede, mens selve
navnevisningen (siden `4d041bf`) falder tilbage til den afklarede evidens
uafhængigt af anker. Koden flagede altså reelt "kan ikke rettes", ikke "har intet
navn" — samme sammenblanding som den tomme navnekolonne, bare flyttet fra
visningen til QA-laget. Redigerbarhed udtrykkes allerede af
`kan_rettes`/`blokarsager`. Rettet til at måle præcis den værdi griddet viser.

Fundet undervejs: griddet returnerede **to rækker for samme fysiske person** når
personen står midt i en `samme_som`-kæde (både alias og kanonisk) — rækkerne
adskiller sig på `samme_som_status` og overlevede derfor `GROUP BY`'et. Præcis én
person i prod (826) stod sådan. Nu `DISTINCT ON` med alias-forrang. Kæden kan
opstå fordi `enforce_samme_som_invariants()` kun er `BEFORE INSERT` og G4 kun
tjekker `NEW.subjekt`: indsættes den inderste kant først, slipper den ydre
igennem. **Trigger-hullet er ikke lukket** — griddet er gjort robust over for
tilstanden, men invarianten kan stadig omgås via indsættelsesrækkefølge.

Verificeret mod en lokal kopi af prods rigtige data før udrulning (1169 → 0,
navn vises på alle, `kan_rettes` uændret på 588), derefter anvendt mod prod som
ren `CREATE OR REPLACE FUNCTION` — ingen data rørt, ingen DDL, `get_advisors`
uændret på 133 lints. Prod efter: 1756 rækker for 1756 personer (dubletten væk),
0 `navn_mangler`. Rollback-artefakt med den forrige definition gemt før
udrulning.

Ikke løst her: de **627 gift-ind-ægtefæller** uden egen bogpost er fortsat
ikke-redigerbare (`ingen_importanker`). Planen behandlede dem som et sjældent
legacy-hjørne; de er 36% af korpus. Kræver egen plan — nøglen ville være
forælderens `record_key` + indeks i `aegteskaber`, og `linje` SKAL være NULL,
da `regen_person_visning()` ellers ville påhæfte slægtsnavnet til indgifte
ægtefæller.

## Personers OCR-kvalitetsark — record_key-backfill for DAA 2018-20 + web-status rettet (2026-07-28)

Genindlæsning med `--reset --import-key=` blev overvejet for at gøre eksisterende
personer redigerbare, men forkastet: loaderens `has_reset_blocking_editorial_
changes()`-spærre blokerer på enhver `red_%`-operation undtagen `red_ret_ocr_felt`,
og prods `change_set` har 482 `red_samme_som`-links plus dusinvis andre
redaktørrettelser den ville have ramt. I stedet blev en smal, kun-tilføjende
`UPDATE`-backfill kørt: 591 eksisterende DAA 2018-20-personer fik
`source.import_key='daa:2018-20'` og `person_external_id.record_key` stemplet,
udledt af at filnavnene i `data/extracted-2026-06-18/*.json` selv ER `record_key`.
To `(linje,nr)`-kollisioner (basenr 15 og 41) løst entydigt ved navnematch. Rehearsed
mod en lokal kopi af prods rigtige data før kørsel; frisk krypteret backup taget
(`daa-prod-pre-record-key-backfill-20260728-074303.dump.gpg`). Resultat mod ægte
prod: 588/591 personer nu redigerbare, 0 `record_key_mangler` tilbage,
`get_advisors(security)` uændret på 133 lints. 1939-udgaven har stadig ingen stabil
identitet.

Samtidig rettet: forrige changelog-entry og runbook sagde web-laget ikke var
deployet — brugeren havde i mellemtiden selv merget PR #103 til `main` via GitHub,
og Vercel havde allerede auto-deployet featuren til prod. `web_deployed` er derfor
opnået siden 2026-07-27; kun den manuelle redaktør-røgtest udestår.

## Personers OCR-kvalitetsark — DB LIVE i prod, web IKKE deployet (2026-07-27)

Databasen er migreret mod prod (`xjnvdhajfyrcytatnzos`): `import_korrektion`-journal,
stabile importnøgler og RPC'erne `red_person_grid`/`red_ret_ocr_felt`/`red_ocr_historik`
er live. Krypteret backup taget og gendannelses-verificeret først. Verificeret mod
rigtig prod efter migration: `anon` afvist (ægte REST-kald, 401), `get_advisors`-delta
+3 (kun de kendte SECURITY DEFINER-mønstre), data uændret (1756 personer). Brugeren
valgte at migrere databasen nu og genindlæse en udgave med `--import-key=` separat
senere — eksisterende personer er derfor synlige i griddet men endnu ikke redigerbare.

Web-laget er **ikke** deployet endnu. Se `docs/runbooks/person-ocr-kvalitetsark.md` §5.1
for detaljer, inklusive en hændelse under første migrationsforsøg (en manuel
gentastning af SQL introducerede en kolonnenavne-fejl; transaktionen rullede atomisk
tilbage uden nogen skade, og genforsøget med filens eksakte indhold lykkedes).

## Personers OCR-kvalitetsark — kodeklar, IKKE deployet (2026-07-26)

Redaktør-værktøj der viser hver importeret person som én række i et regneark-lignende
grid, med et sidepanel hvor navn, fødsel, død og køn kan rettes. En OCR-rettelse er en
rettelse af *samme* importerede kildeudsagn: `fact.id`, `assertion.id`, citation og
konklusion bevares, så oprydning aldrig bliver til en ny historisk påstand. Rettelser
lever i en holdbar journal uden for loaderens reset-liste og genafspilles efter en
genindlæsning via stabile `(import_key, record_key)`-nøgler; en ændret OCR-kontekst
markerer rettelsen `stale`, så den ikke genafspilles blindt.

Fail-closed hele vejen: RPC'en afviser med mindre personen har præcis ét stabilt
importanker og feltet peger på præcis én valgt, citeret påstand. Personer uden anker
forbliver **læsbare, men låste**. Anonyme og medlemmer afvises server-side.

**Status: kodeklar og lokalt DB-verificeret — produktionsdatabasen er ikke rørt, intet
er deployet, intet pushet.** Drift, gates og udestående manuel røgtest:
`docs/runbooks/person-ocr-kvalitetsark.md`.

Verificeret: R 475, core 358, feed 120, web 613, mobil 399, validate.py 130, loader-
DB-smoke 124 — alle grønne. Frisk base + opgraderingssti på PostgreSQL 17.10 med
idempotente migrationer (kørt to gange); rolleadgang efterprøvet med efterlignede
JWT-claims. Skala-måling ved 2001 personer: `red_person_grid()` 285–301 ms, 3.470 kB.

Undervejs fandt og lukkede arbejdet fire fejl, som testene ikke selv fangede: loaderen
korrumperede stille en buffer-kolonne, fordi `jsonlite` læser JSON-null som `NULL` men
skriver det tilbage som `{}`; `red_person_grid()` manglede `ORDER BY`, så pagineret
læsning var uden ordensgaranti; en bar ISO-dato blev tolket som helår i *begge*
parsere — uskadeligt i udtrækket, men tavst tab af præcision når en redaktør selv
taster datoen (0 af 1322 `date_raw` i korpus var berørt, så rettelsen var inert); og en
rehearsal mod prods **rigtige** data (ikke syntetisk fixture) afslørede at griddets
navn/fødsel/død-visning delte anker-gate med redigerbarheden, så alle 1757 eksisterende
personer viste tomme felter. Rettet ved at falde tilbage til den allerede afklarede
evidens, uafhængigt af redigerbarhed — 0/1757 personer har nu tomt navn (var 1757 før).

## 2018-20: 18 narrativer med slaegtled-/kuld-bleed rettet — LIVE i prod (2026-07-27)

2018-20-auditen fandt 14 poster med en trailing sektionsoverskrift
(`Sjette (nittende) slægtled`) hængende på halen af forrige posts narrativ. Videre
undersøgelse fandt 4 mere alvorlige tilfælde hvor både overskriften OG den
efterfølgende kuld-markør (`Overkammerherre Detlef lensgreve de Reventlous børn`)
bløder ind — 18 poster i alt.

**Rodårsagen var allerede rettet i koden — bare ikke genindlæst.** Sporet til
`work/raw_full.txt`: `segment.py`'s `SLGT_RE` matcher en bar slaegtled-header
korrekt, når den (som her) står alene på sin egen linje. Kørt frisk mod
`raw_full.txt` gav det nuværende `segment.py` alle 18 poster ren tekst, byte-
identisk med de øvrige 573 upåvirkede poster. Bug'en sad kun i det allerede
indlæste artefakt (`work/clean_full.json`, stale ift. dagens segmenterer) —
`segment.py` er ikke ændret. To regressionstests låser adfærden fast.

`R/update-2018-narratives.R` — målrettet patch af 18 navngivne poster, nøglet på
`(linje, nr)` fordi det ikke er globalt unikt i denne udgave (I-15a/b/c deler
basenr). Bruger `jsonb_to_recordset()` af ét JSON-parameter, da hverken
`CREATE TEMP TABLE` (DDL, fejler i dry-runs READ ONLY-transaktion) eller et
array-parameter blandet med et skalar-parameter (RPostgres fortolker det som
batch-udførsel) virkede.

**Anvendt mod prod:** `change_set=532`, 18 rækker, 18 audit-events. Verificeret
efter apply — ingen bar `slægtled`-hale tilbage, legitime krydshenvisninger
(`Andet (femtende) slægtled, nr. 2‑9.`) intakte. (#98)

## Tværudgave-matchning gjort mulig for ægtefæller (2026-07-26)

Fulgte af 1939-auditen nedenfor: auditen fandt ~51 % mangelfulde forældrelink og pegede
på re-ekstraktion (trin 2). Analysen viste at det var forkert diagnose — og hver rettelse
afdækkede den næste.

**1. Hullet var allerede halvt lukket.** `collapseSameAs` omskriver `parentChild`-kanter til
kanoniske id'er, så en matchet 1939-person arver sin 2018-20-modparts forældre i visningen.
Data-lag 253/539 mangelfulde, læser-lag 86/539. Matcharbejdet lukkede ~68 % gratis.
(`docs/reviews/kryds-udgave-udfyldning-scoping-2026-07-26.md`)

**2. 287 grupper var i karantæne — ikke af uenighed.** Målt ved at køre den rigtige
`collapseSameAs` mod et prod-dump; to SQL-genimplementeringer gav upålidelige tal. Bøgerne
er enige: 1939 skriver `Bertram + Christine Rantzau` hvor 2018-20 skriver
`Bartram + Christina von Rantzau`. Forældrene var bare ikke matchet til hinanden.

**3. De kunne ikke matches.** Ægtefæller har sjældent eget bog-nummer, og `sourceIds` blev
udledt alene af `person_external_id` — uden nummer hørte de til ingen udgave og indgik aldrig
i kandidatparrene. 0 af 73 forældrepar kunne gennemføres. `udledKilderForAegtefaeller` lader
dem arve udgaven fra deres partner, entydigt eller slet ikke: 627 ægtefæller (296+331),
0 flertydige, forældrepar 0 → 77. Lukkede samtidig at 1939-ægtefæller lå i B-siden og kunne
foreslås som match for deres egen udgave. (#90)

**4. Brugerfund: "formodet nye" var en blindgyde.** 393 poster, hvoraf 392 havde en kandidat
der var fundet og smidt væk (`tier === 'none'`), og 125 havde eksakt samme navn i 2018-20.
Årsagen strukturel: overlap tæller kun når begge sider har en dato, så en person uden årstal
har loft = `wName + wSex` = præcis review-tærsklen. `svageKandidater` bevarer dem nu med
Sammenlign/Bekræft — uden for status og fremdrift, så tællerne er uændrede. (#93)

**5. Modellen rettet.** `scorePairEvidens` normaliserer over de signaler der faktisk kunne
vurderes; ukendt årstal ryger ud af nævneren, kendt-men-uenigt bliver stående. Personer med
mindst ét forslag: **442 → 815 af 835**. Første måling uden spærre viste faren konkret —
152 par uden ét eneste årstal blev markeret "stærke" (`Otto ↔ Otto`) — så `assignTiers`
kapper navn-alene til "gennemsyn": 152 → 0. (#95 opt-in, #96 slået til)

**Værktøj:** `tools/foraeldrematch/` — `status.ts` (karantænetal), `byg-liste.ts`
(arbejdsliste, 73 forældrepar sorteret efter hvor mange børn de frigiver), `effekt.ts`,
`normaliseret.ts`. Alle read-only, og de kører den rigtige kode frem for at gengive reglerne.

**Udestår:** matcharbejdet selv (73 forældrepar → 287 karantænerede par frigives).
Arbejdslisten ligger gitignoreret i `work/`.

**CI:** R-jobbet tog 42 minutter fordi `duckdb` blev kompileret fra kilde ved hver kørsel.
Cache på `R_LIBS_USER` + idempotent install: **42m10s → 45s**, hele CI under 2 minutter. (#92)

## 1939-kvalitetsvurdering + re-segmentering — LIVE i prod (2026-07-26)

Brugerspørgsmål: er 1939-indlæsningen for dårlig, og kan matcharbejdet reddes?
Svaret er kvantificeret i to rapporter under `docs/reviews/`.

**Måling.** Strukturelt: 1939 har 355/539 hovedposter med forældrelink mod 2018-20's 566/591,
og 3,76 fakta pr. person mod 5,33. Datoparsingen er derimod *bedre* (7,8 % uparsede mod 16,4 %),
og tegn-niveau-OCR var allerede rettet af Calamari-patchen. Restdefekten var **segmentering**:
280 af 539 narrativer (51,9 %) havde mindst én snitfejl.

**Stikprøve-audit (N=25, bedømt mod renderede PDF-sider, ikke mod OCR-teksten).**
~54 % af posterne har ≥1 materiel fejl — men **0 forkerte navne, 0 forkerte fødsels-/dødsår,
0 forkerte ægtefæller**. Fejlene er udeladelser og fejlklip, ikke forkerte påstande. Fund der
ikke kan ses i SQL: mor mangler bag et gyldigt far-link i ~12 % (den strukturelle måling
undervurderer altså problemet), inkonsistent linking inden for samme kuld, og en OCR-fejl i en
kildehenvisning (`Aarb. LVIII` for `XLVIII`).

**Re-segmentering (trin 1) anvendt mod prod.** Fem rettelser i `segment_1939.py`:
kuld-overskrifter som snitgrænse, bar romertalslinje, bindestreg-normalisering (orddelte navne
ved linjeskift), `_orig_nr`-præference (`nr` er en global tæller i 1939-artefaktet, så
nummer-ankeret var reelt dødt) og snap-back til postens egen nummerlinje. Defekt-union
**280 → 159**; pipelinens kvalitetsgate gik fra rød til grøn (R1/R6-proxy 88,8 % → 91,2 %) —
artefaktet der lå i prod var accepteret med fejlende gate. I stikprøven: 16 defekte narrativer
→ 5, heraf 11 nu ordret identiske med bogen.

**Anvendt:** `R/update-1939-narratives.R` mod `xjnvdhajfyrcytatnzos`, 216 rækker,
`change_set=493`, 216 audit-events. Kun `narrative.tekst` — 0 sideændringer, ingen personer,
ingen `nr`, ingen links. De 429 samme_som-matchpar er urørte og desuden sikkerhedskopieret med
navn + rå datoer i `work_1939_stamtavle/match_backup_2026-07-26.json`. Prod-fingeraftryk
verificeret identisk med artefaktet efter apply.

**Trukket tilbage undervejs:** en sjette rettelse (indsnævring af fallback-blokke) målte som en
forbedring, men stikprøven viste at den bandt post 276/277 til en anden families børn med samme
fornavne. `_orig_nr` er ikke pålideligt scopet til postens egen blok. Reverteret før apply.

**Udestår:** 12 af de 216 ændrede rækker er allerede publiceret (`staged=false`) og slog derfor
igennem i den offentlige visning med det samme. Trin 2 (re-ekstraktion af fakta mod de ~51 %
mangelfulde forældrelinks) kræver ny loader-kode og er ikke startet. 2018-20 er ikke auditeret
med samme harness.

## Mediehåndtering fase 4 — LIVE i prod (2026-07-22)

Fase 4 er deployet til produktion samme dag som lokal verifikation (PR #75 merget):
krypteret backup taget først; migrationsblokken `mediehaandtering_fase4_identitet`
anvendt; alle fire fase-4-verify-blokke kørt og bestået direkte mod prod (impersoneret
den reelle redaktion-profil, ingen testdata-rester bagefter); `get_advisors(security)`
viste kun de allerede kendte SECURITY DEFINER-mønstre (samme som alle øvrige `red_*`-
funktioner) — ingen nye fund. Web app-deployet via Vercel. Redaktøren gennemførte en
fuld røgtest af alle tre flows (erstat fil, slet permanent, sæt/fjern portræt) med
succes. Første `R/media-janitor.R`-kørsel (rapport-only) efter et reelt erstat-forløb
bekræftede at de tre gamle byte-objekter (large/medium/thumb) korrekt identificeres som
forældreløse (kategori b) med anbefalingen "afvent frist" — ingen `--slet` kørt.

## Præsensliste: patrilineær efterkommer-tilhør rettet mod rigtig prod-data (2026-07-23)

Brugerfund ved faktisk brug af den nye præsensliste: et barn af to blod-Reventlow-forældre
(to grene der giftede sig sammen) blev vist under BEGGE forældres efterkommer-liste — men DAA
er patrilineær, så barnet hører kun til under faderen. Rettet i to omgange (task-reviewer fangede
en reel regression i første forsøg — se `docs/decisions.md` for det fulde forløb): ny
`patrilinealForaelder`-hjælper i `packages/core/src/presensListe.ts`, og `blodOgGiftInd`
(klatrings-heuristikken) gjort konsekvent med den samme regel i stedet for sin egen separate
rigdoms-heuristik. Superseder `krydsReference`-mekanismen for "barn af to kendte forældre" —
ambiguiteten løses nu før krydshenvisning bliver relevant. Core-suite: 301/301. Ingen
prod-datarettelse nødvendig (kun algoritmen var forkert).

## Præsensliste-visning v1 — implementeret på feature-branch (2026-07-22)

Beregnet, anker-baseret præsensliste-læsevisning (web + mobil), designet og planlagt
samme dag (`docs/superpowers/specs/2026-07-22-praesensliste-visning-design.md` +
`docs/superpowers/plans/2026-07-22-praesensliste-visning.md`), derefter eksekveret via
subagent-driven-development: Codex (`gpt-5.6-sol`) som implementer pr. task, uafhængige
Claude-subagenter som task-reviewere. Alle 10 tasks grønne og godkendt:

- **Core (`packages/core`):** ny `presensLabels.ts` (anker-parse + dansk
  overskrift-generator: FARBROR/FARS SØSTER/SØSTRE, genitivkæder, kønssymmetri) og
  `presensListe.ts` (bottom-up-beskæring af afdøde uden levende efterkommere,
  anker-klatring, relationsgrupper, gren-partitionering via ankersæt, redaktionelle
  advarsler). Facitliste-test reproducerer DAA 2012-14 II linje 1. grens gruppestruktur.
  Suite: 297/297 (efter krydshenvisnings-tilføjelsen, se nedenfor).
- **Vokabular:** ny faktatype `overhoved` (schema.sql + db-migrations.sql + db-verify.sql)
  — udpeger linje-/gren-overhoveder som redaktionelt fakta, ingen skemaændring. Genbruger
  eksisterende `red_upsert_fakta`/`red_opret_fakta`-flow i person-editoren (web + mobil).
  **Prod-apply udført 2026-07-22** (bruger-godkendt) — se `docs/decisions.md` for verifikation.
- **Web:** ny "Præsensliste"-fane i Følgesvend-navigationen (`/praesens`), redaktion-gated,
  "Vis i præsensliste"-genvej fra person-detaljepanelet. Suite: 427/427.
- **Mobil:** ny `/praesens`-skærm + drawer-punkt 09, spejler webbens gating/tomtilstande/
  partner-visning. Suite: 348/348.
- **Fund undervejs (rettet, se `docs/decisions.md` for detaljer):** en Vitest-dobbelt-
  test-registrering pga. sibling-test-import (rettet: udtrukket delte fixtures til egen
  fil); mobil-skærmens manglende partner-visning + indlejrede komponenter (rettet); mobil
  manglede `canonicalIdById` på modellen (gjorde samme_som-kanonisering til en no-op på
  mobil — rettet, fanget af slut-reviewet).
- **Struktur-begrænsning RETTET 2026-07-22 (bruger-beslutning "vis én gang +
  krydshenvisning"):** en levende person nået ad to veje inden for SAMME ankers
  undertræ/gren (fx et dobbelt-fætterskab) blev tidligere enten stille droppet eller vist
  dobbelt. `pruneUndertrae` deler nu ét `alleredeVist`-sæt på tværs af hele grenens
  opbygning; første forekomst vises fuldt, senere forekomster bliver en
  `krydsReference`-stub med en synlig note i UI'et. Krydsning MELLEM grene
  (`dobbelt_naaet`-advarslen) er uændret. Se `docs/decisions.md`.
- **Trust-note:** Codex' selv-rapportering viste sig ved ét task at være opdigtet (beskrev
  ikke-eksisterende kode); den faktiske kode var korrekt i alle 10 tasks, fanget fordi hver
  task blev uafhængigt genverificeret (kontrollør kørte selv test-suiter, reviewer læste
  kun diffen).
- **Branch:** `feat/praesensliste` — [PR #76](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/pull/76)
  (draft), afventer brugergodkendelse af merge.

## Mediehåndtering fase 4 — implementeret og verificeret lokalt (2026-07-22)

Fase 4 ("identitet & endeligt farvel") er implementeret lokalt via subagent-drevet
udvikling (Claude på DB-tasks, Codex gpt-5.6-sol på TS/React-tasks, dobbelt-review pr.
task): `red_erstat_media_fil` (M4, erstat bytes men behold identitet — id/relationer/
mentions/rettigheder uændret, filhistorik er fortryd-historikken), `red_udrens_media`
+ preview (M11, den rigtige permanente sletning — kun fra `'fjernet'`, blokeret af ALLE
polymorfe ankre: relation, text_mention, fakta m. evidenskæde, story, narrativ, note,
og — fundet under implementering, ikke i den oprindelige spec — `suggestion`; guard+slet
er ét atomisk statement), og `red_saet_portraet` + `relation.kvalifikator` (M10,
portræt-valg som redaktionelt fravalg af heuristikken, ikke dens erstatning).

Dual-reviewet design (`docs/reviews/34-mediehaandtering-fase4-plan-dual-review.md`) fandt
og rettede tre fund FØR implementering (manglende fakta-/story-/narrativ-anker, en
check-then-delete-race, NULL-blinde test-assertions) samt ét under implementeringen
(den manglende `suggestion`-anker). Per-task-review fandt yderligere fem reelle fund,
alle rettet: en check-then-act-race i erstat-filens statustjek, manglende oversættelse af
domænefejl, en foldet-samme_som-dedup der kunne tabe portræt-flaget til rækkefølge
(fundet og rettet på BÅDE web og mobile), en fejlagtig "mislykkedes"-besked efter en
allerede gennemført permanent sletning, og manglende dobbeltklik-beskyttelse på de nye
handlinger. To fund blev bevidst accepteret som restrisiko frem for at udvide scope:
en resterende (indsnævret, ikke elimineret) race på tværs af eksisterende, urørte
skrive-RPC'er (§10.2-afvejningen), og en tilsvarende resterende race i mobilens delte,
allerede-eksisterende `SkrivePreviewSheet`-komponent (prod-dato fra før fase 4, bruges
af fire andre skærme — uden for denne fases filscope).

Verificeret: frisk `schema.sql`-install og migrationssti (`mediehaandtering_fase4_identitet`)
konvergerer til identisk flade (tomt `diff`); alle fire fase-4-verify-blokke grønne ad
begge veje; web (tsc + 460 tests + build) og mobile (tsc + 375 tests) grønne; empirisk
ende-til-ende bekræftet mod lokal Postgres (erstat bevarer identitet, udrens
blokeres/lykkes korrekt, portræt sættes/ryddes korrekt). Ingen janitor-kodeændring
(kategori b dækker allerede erstat-/udrens-efterladenskaber); ingen RLS-fil ændret.
**Prod-deploy udestår som separat, gated trin** (egen runbook, fase 3-præcedensen);
mobile er dev-only i dette projekt, så app-deploy dækker kun web.

## Mediehåndtering fase 3 — LIVE i prod (2026-07-21)

Fase 3-koden er implementeret lokalt: nye uploads hashes over de genkodede large-bytes,
bruger deterministiske sha-stier og kan genoptages idempotent; web og mobil tilbyder
tilknytning til et allerede eksisterende medie. Biblioteket viser alder på strandede
uploads og en heuristisk dubletkø med blødt flet-flow. `R/media-janitor.R` er
rapport-first; destruktiv DB/Storage-oprydning kræver `--slet`, og sha-backfill kræver
sit separate `--backfill-sha`-flag.

Slutreviewet lukkede tre dataintegritetskanter: blød flet bruger nu en atomisk RPC, der
afviser evidensbærende relationer; janitoren bærer PostgreSQL `BIGINT`-id'er tabsfrit som
tekst; og normal web-/mobilupload bekræfter først `klar`, når alle varianter er uploadet
og registreret. Lokal slutverifikation efter merge af `origin/main`: web TypeScript +
422 tests + build, mobil TypeScript + 345 tests, core TypeScript + 267 tests og
R/testthat 420 tests var grønne. DAA-loaderens COPY-rækkefølge er samtidig låst af en
import-smoke, så relationer skrives før deres assertion/citation/conclusion-evidens.
Isoleret PostgreSQL 17 bekræftede både frisk skema og
den præcist scoped migrationssti fra præ-fase-3-basen; migrationen var idempotent ved to
gennemløb, bevarede ukendt historisk `created_at` som `NULL`, ryddede kun evidensfri
relationsdubletter og fejlede højlydt på en evidensbærende dublet. En reel to-session-test
bekræftede begge rækkefølger: writer-før-unlink afviser sletningen med relation og
evidens bevaret; unlink-før-writer afviser writeren uden orphan-data. Fresh og migration
gav samme fase 3-flade (`media.created_at`, `relation_afbildet_uidx`, `ix_note_target`,
relationsevidens-triggerne, `red_relation` og `red_slet_medierelation_uden_evidens`).
Ingen RLS-fil eller gamle storage-stier er ændret.

Tre implementeringsskøn er nu fastholdt: janitorens standardfrist er 7 dage og UI's
"muligvis i gang"-grænse er 1 time; dubletkøens nøgle er præcis
`(byte_size, bredde, hoejde)` uden `mime_type`; mobil bruger `expo-crypto` frem for
`@noble/hashes`. Tilføjelsen af det native Expo-modul kræver genbygning af dev- og
release-builds — en JavaScript-only opdatering er ikke tilstrækkelig.

**Prod-cutover afsluttet:** Den scoped blok blev anvendt mod
`xjnvdhajfyrcytatnzos` fra `caeb6a3`; web-produktionen og en ny native iOS Release blev
verificeret, og redaktør-røgtesten er udført. Første janitor-kørsel var rapport-only og
fandt 0 strandede uploads, 0 forældreløse objekter, 2 variant-huller og 6
SHA-backfill-kandidater. Der blev ikke kørt `--slet` eller `--backfill-sha`; begge er
fortsat særskilte, eksplicitte opt-ins. Se den lukkede
`docs/db-backups/2026-07-20-mediehaandtering-fase3-runbook.md` for deployloggen.

## Mediehåndtering fase 3 — implementeringsplan skrevet + dual-reviewet (2026-07-20)

Implementeringsplan (10 TDD-tasks, skrevet af Fable): `docs/superpowers/plans/2026-07-20-mediehaandtering-fase3-hygiejne.md`,
mod den mergede fase 3-spec. Dual-reviewet (`docs/reviews/33-mediehaandtering-fase3-plan-dual-review.md`)
— to uafhængige gennemgange (Codex var ikke tilgængeligt som værktøj i denne sessions miljø,
så anden-reviewer-rollen blev udfyldt af en fuldt uafhængig subagent i stedet, dokumenteret
eksplicit i reviewet). Fund: en fjerde, udokumenteret FK (`haendelse.relation_id → relation`)
i den evidens-sikre oprydnings-DELETE — verificeret strukturelt uskadelig i dag (kun skrives
for conclusion-bærende relationer, som DELETE'en allerede udelukker), men nu dokumenteret +
en defensiv `foreign_key_violation`-fangst tilføjet til janitorens sletning som fremtidssikring;
en accepteret race-vindue-restrisiko i dedup-guardens fejltekst (ingen kodeændring); og en
rækkefølge-fix i "Flet ind i…"-flowet (parkér kopien i papirkurven FØR relationerne flyttes,
så et afbrudt flet altid lander i en allerede håndteret tilstand). Klar til PR — implementering
ikke påbegyndt.

## Mediehåndtering fase 1+2 + levende feed fase 2-3 + K2 selektiv publicering — LIVE i prod (2026-07-20)

Deployet direkte til produktionsdatabasen via Supabase MCP (bruger-godkendt, kørt fra
sessionen — ikke den forberedte manuelle `psql`/dashboard-runbook). Et live objektinventar
(tabeller + `pg_proc`-funktionsnavne sammenlignet mod `db-migrations.sql`) afslørede at
`docs/database-current-state.md`s "sidst afstemt 2026-07-01" var stærkt forældet: alt
arbejde dateret 2026-07-02–2026-07-17 (samme_som, udledt slægtsnavn, dato-hærdning,
Problem 2 fase 1, K2 staging-gate) var reelt allerede live, blot udokumenteret. Kun tre
ting manglede: `haendelse` (levende feed fase 2), `story`/`story_kilde`/`feed_pin`
(levende feed fase 3) og `red_publicer_personer` (K2 selektiv publicering, samme dags dato)
— alle tre nu deployet, samt mediehåndtering fase 1+2 (se tidligere entries) og hele
`db-rls.sql` (retter `text_mention`s manglende `GRANT SELECT` + `tm_read`s fail-open
media-gren). `get_advisors(security)` efter apply: 117 fund, alle kendte mønstre
(SECURITY DEFINER-eksponering af `red_*`, bevidst deny-all på historiktabeller) — ingen nye.
Se `docs/database-current-state.md` for den fulde, ajourførte status.

**Ikke-oplagt:** de to store `apply_migration`-kald (2.9k-linjers `db-migrations.sql` og
723-linjers `db-rls.sql`) blev IKKE sendt i fuld længde — at læse begge filer ind i sin
helhed ville have brugt langt mere kontekst end rådighed. I stedet blev et præcist
objekt-diff (forventet vs. faktisk) brugt til at finde de tre manglende regioner, som
derefter blev udtrukket med `sed`/`grep` og verificeret linje-for-linje før anvendelse;
`db-rls.sql` blev læst i sin helhed (mindre fil, sikkerhedskritisk indhold) og kørt uændret.
Undervejs droppede Supabase-MCP-forbindelsen midt i et `apply_migration`-kald (brugerens
togforbindelse) — ingen skade, da alle statements er idempotente og hele kaldet var én
transaktion, der rullede atomisk tilbage; blev opdaget og genkørt efter reconnect.

## Operatørguide afstemt mod read-only prod-facit (2026-07-20)

**Denne audit var read-only og forud for deploy-entryen ovenfor** — dens "ikke live"-
konklusion for levende feed fase 2/3 og mediefase 1–2 er indhentet af samme dags deploy;
bevaret som historik for selve audit-fundet (dokumentationsdrift), ikke som aktuel status.

`docs/database-current-state.md` blev omskrevet fra det forældede 1. juli-snapshot til
en aktuel skelnen mellem repo, app og prod. Read-only katalog-/aggregatqueries mod
prod `xjnvdhajfyrcytatnzos` bekræftede: 1.758 personer, 835 staged, 77 levende;
`anon` og almindelig `authenticated` ser begge 853 personer og 0 levende/staged;
921 forældrefamilie-facts; 22 versionerede tabeller; 6 media-rækker (2 klare, 4
fjernede); samt at `_delete_relation_evidence` ikke er API-eksekverbar for anon/auth.

Problem 2/A1/K2 og media Slice 0 var live. 1939-source 3 forbliver staged og usynlig.
Gældende beslutning er **ingen publicering** før nyt OCR-udtræk og gentaget
artefakt-/komplethedsgate. Den ældre 1939-plan er bevaret som fasehistorik, ikke som
aktuel publiceringsordre. Ingen prod-skrivning eller schemaændring blev udført i denne
dokumentationsrunde.

## Mediehåndtering fase 3 — hygiejne-spec skrevet (2026-07-20)

Design-spec skrevet (ingen kode): `docs/superpowers/specs/2026-07-20-mediehaandtering-fase3-hygiejne-design.md`
— aktiverer den hidtil døde dedup-mekanisme (klienten beregner sha256 af large-bytes:
Web Crypto på web, expo-crypto på mobile), skifter til deterministiske sha-stier
(`redaktor/<xx>/<sha>-{tier}.jpg`, idempotent genupload) og oversætter DB-guardens fejl
til et "Billedet findes allerede → tilknyt i stedet"-flow oven på fase 2's tilknyt-mekanisme,
inkl. selvhelende genoptagelse af strandede kladder. Additiv `media.created_at` (to-trins
ALTER — ét-trins DEFAULT now() ville stemple alle gamle rækker med migrations-tidspunktet)
giver strandede-køen alder, og et partielt unikt index (`WHERE rolle='afbildet'`) lukker
fase 2's kendte relations-dublet-gap uden at røre periode-bårne roller som `ejer`.

Ikke-oplagte valg: sha tages af de GENKODEDE bytes, så dedup fanger samme pipeline-upload
men ikke web-vs-mobile-dubletter; da `media_sha256_uidx` gør sha-dubletter strukturelt
umulige, kører bibliotekets nye "Mulige dubletter"-kø på en (byte_size,bredde,hoejde)-
heuristik, mens janitorens sha-backfill leverer den ægte dublet-liste. "Flet ind i…" er
klient-orkestreret af eksisterende RPC'er og stopper ved blødt fjern — udrensning er
fortsat fase 4. Janitoren (`R/media-janitor.R`) er rapport-first: `--slet`/`--backfill-sha`
er eksplicitte flag, frist-gated, og rækker med ukendt alder røres aldrig.

## Mediehåndtering fase 2 — biblioteket implementeret lokalt (2026-07-19)

Web og mobil har nu et samlet mediebibliotek med søgning, køerne Rettigheder/Løse/
Strandede/Papirkurv, format-defensive thumbnails og en filside med “bruges på”.
Eksisterende medier kan tilknyttes personer, godser, våben og linjer gennem den
eksisterende GDPR-gatede `red_relation`; sletning er fail-closed, indtil anvendelser
er hentet, og relationer kan fjernes enkeltvis. Indsættelsespickere og Lightbox viser
fortsat kun klare billedmedier.

Databasekoden udvider `red_doede_links` med media-mål, mens RLS skelner mellem
redaktionens fulde mention-overblik og anon/medlems synlighed. Implementeringen og
dens migration er verificeret lokalt; intet er deployet til prod. Prod-trinnet er
fortsat gated og skal samle fase 1 + fase 2, `db-rls.sql`, verify-filer og app-deploy
efter read-only backup og eksplicit brugeraccept.

Kendt follow-up: pickerene skjuler allerede tilknyttede mål, og bibliotekstællinger
deduplikerer mål, men `relation` har endnu ingen databaseunikhed for identiske
`afbildet`-relationer. Direkte eller samtidige RPC-kald kan derfor stadig skabe en
dublet, som skal afkobles række for række.

## Mediehåndtering fase 2 — implementeringsplan (2026-07-19)

Plan skrevet (ingen kode): `docs/superpowers/plans/2026-07-19-mediehaandtering-fase2-bibliotek.md`
— 7 tasks med TDD-tjekbokse oven på fase 2-spec'en, forankret i kortlægningens
fil:linje-referencer. Ikke-oplagte punkter: NY Global Constraint "CI-hygiejne" (læring
fra fase 1-kørslen: ingen workflow-ændringer, aldrig `contents: write`, aldrig
selv-committende jobs — normal CI skal køre på den endelige HEAD, hvilket også står i
Definition of Done); biblioteks-query'en må IKKE filtrere `upload_status` (køerne er
pointen) mens pickers/Lightbox fortsat filtrerer `'klar'`; `klassificerMedie` holdes
tegn-for-tegn i sync web/mobile; prod-runbook'en samler fase 1-migrationen (endnu ikke
deployet) med fase 2's view-ændring i ét gated deploy.

## Mediehåndtering — dokumenter/transskription besluttet som fase 5 (2026-07-19)

Bruger-rejst behov (PDF/indscannede kilder + rå tekst-version af fx artikler; teoretisk
lyd/video) er designafklaret og skrevet ind: koncept-§4.8 + fasetabel-fase 5,
beslutningsnotat i `docs/decisions.md`. Kerne: samme media-system (tabellen er allerede
format-agnostisk; kun klient-laget er billede-specifikt), transskription som
narrativ-på-media (polymorf `narrative`, fts-søgbar — kræver egen GDPR-designrunde),
lyd/video kun som åben dør. Eneste fase 2-konsekvens indskrevet i spec-§6.1: defensiv
thumb-rendering (ikke-billede-mime → dokument-ikon, udeladt af Lightbox) — additiv
regel, ingen scope-udvidelse.

## Mediehåndtering fase 2 — design-spec for biblioteket (2026-07-19)

Spec skrevet (ingen kode), efter fase 1 er merget til main (PR #59):
`docs/superpowers/specs/2026-07-19-mediehaandtering-fase2-bibliotek-design.md` omsætter
konceptets fase 2 (M5–M7 + M9's synlighed) til 6 skiver. Empirisk forankret i den
mergede fase 1-kode: web's "Medier"-fane FINDES allerede men er tom
(`fetchEntityRecords('media')` → `[]` — fanen skal fyldes, ikke opfindes);
`red_relation(...,'afbildet')` findes server-side med GDPR-guard men er ueksponeret i
UI (ny Change-art `tilknytMedia` med klient-sidet retningsforgrening, server-guard som
bagstopper); `text_mention`+`ix_text_mention_maal` dækker allerede media ("bruges på"
er tre små queries, on-demand pr. filside). Kun ÉN DB-ændring: `red_doede_links` får
media-gren (kun ikke-eksisterende media = dødt link; fjernet medie er IKKE dødt — det
kan genoprettes og synliggøres via papirkurven). Kø-klassifikation som ren, testbar
funktion; strandede-køen UDEN aldersfilter (media har ingen `created_at` — kolonnen
udskudt til fase 3's janitor, åbent punkt §9.1). Lukker koncept-§10.5: mobile får
kø-tællere + tappbare rækker + fuld filside, web er primærflade for kø-arbejde.

## Mediehåndtering fase 1 — implementeringsplan (2026-07-19)

Plan skrevet (ingen kode): `docs/superpowers/plans/2026-07-19-mediehaandtering-fase1-filside.md`
— 9 tasks med TDD-tjekbokse oven på fase 1-spec'en. Ikke-oplagte valg: RPC-asserts
lægges i `db-verify.sql` efter det ETABLEREDE impersonerings-mønster (Task 5/5b:
`request.jwt.claim.sub` + profiles-seed + ROLLBACK_TEST_OK) — ikke i
`db-verify-media.sql`, hvis kontrakt er RLS-only uden redaktør-kontekst (den får kun
en anon-gating-assert for fjern→genopret-cyklussen via direkte UPDATE). Migrationens
DROP af gamle `red_upload_media` skal afskrives eksplicit fra git-historikken
(14-parameter-signaturen). Task 5/6 (læse-lag viser `'fjernet'`) og Task 7/8 (UI-
filtrene) er markeret som sammenhørende — mellemtilstanden kan vise fjernede thumbs.
Prod-deploy er eksplicit UDEN FOR planen (controller-gated runbook-trin i Task 9).

## Mediehåndtering fase 1 — design-spec for filsiden (2026-07-19)

Spec skrevet (ingen kode): `docs/superpowers/specs/2026-07-19-mediehaandtering-fase1-filside-design.md`
omsætter konceptets fase 1 (M1–M3) til 6 skiver: `red_opdater_media` (NULL=uændret/''=ryd),
`red_genopret_media` (kun fra `'fjernet'`, RAISE ved 0 rækker), `red_upload_media`-
signatur-udvidelse med kunstner/datering (⚠ kræver DROP+CREATE — `CREATE OR REPLACE`
ville skabe en PostgREST-tvetydig overload OG knække det navnebaserede grant-loop),
tre nye Change-arter (`opdaterMedia`/`genopretMedia`/`mediaRettigheder` — alle uden
fil-bytes, kan degradere til red_suggest), udvidet redaktions-read hvor `'fjernet'`
nu VISES for redaktionen (med to udpegede fail-open-fælder: narrativ-billedvælgeren
og Lightbox skal eksplicit filtrere `'klar'` — redaktionens storage-politik signerer
også fjernede stier), filside-overlay (web) / `MediaDetaljeSheet` (mobile) og udvidet
upload-ark. Kendt accepteret hul: fjernet medie uden relation kan først genoprettes
når fase 2-biblioteket lander.

## Mediehåndtering — koncept for robust medieforvaltning (2026-07-19)

Nyt konceptdokument `docs/design/2026-07-19-mediehaandtering-robust-koncept.md`
(ingen kode): analyse af redaktørens nuværende medie-muligheder (empirisk kortlægning
af web+mobile+DB) og et Wikimedia-inspireret målbillede — filside pr. medie,
mediebibliotek med arbejdskøer, komplet livscyklus (genopret/udrens), rettigheds-
workflow-UI oven på det eksisterende `red_set_media_rettigheder`, erstat-fil med
stabil identitet, samt aktivering af den i praksis inaktive sha256-dedup (klienten
hasher aldrig — DB-guarden fødes ikke). 11 konkrete mangler (M1–M11) prioriteret,
4 faser, ingen nye tabeller — kun 4–5 nye `red_*`-RPC'er efter etableret konvention.
Lukker de kendte udeståender "løse billeder"-oversigt + rettigheds-UI (Slice 0h-
changelog) som del af én sammenhængende plan i stedet for spredte features.

## 1939-narrativer — deterministisk kvalitetsrettelse (2026-07-19)

1939-segmenteringen er hærdet efter empirisk fund af gruppe-/vinduesduplikering,
grænse-bleed, kørende sidehoveder og bogstavspredning. `segment_1939.py` bruger nu
flere kildefaste ankre og bogens egne post-/sektionsmarkører, lokale og eksplicit
navngivne fallback-metoder samt 1939-specifik tekstrensning; `extract_text.sh`
filtrerer også 1939-sidehovedet ved fremtidige udtræk. QA-loggen måler nu bl.a.
duplikatklynger, flerpost-narrativer, sidehoveder, bogstavspredning, fremmede unikke
datoer og længdehale.

Lokalt facit for 539 poster: vinduesstore narrativer 42→0, maks-længde
80.192→4.377, eksakt duplikerede poster 98→25, flerpost-narrativer 208→13,
sidehovedforekomster 625→0 og narrativer med bogstavspredning 486→0. Ingen
prod-opdatering er udført; rettet staged data kræver separat backup, rehearsal og
eksplicit godkendt 1939-only opdatering. Se
`docs/reviews/2026-07-19-1939-narrativ-kvalitet.md`.

## Levende feed fase 3 — implementeret og lokalt verificeret (2026-07-19)

Fase 3 er gennemført efter
`docs/superpowers/plans/2026-07-19-levende-feed-fase3.md`: additivt
`story`/`story_kilde`/`feed_pin`-skema med RLS, syv kontrollerede redaktions-RPC'er og
versionering; delt story-/pin-logik i `@daa/feed`; tolerant load og `historie`-kort i begge
klienter; inline story-editorer; web-feedstyring; samt portræt-pins som startpersoner med den
hidtidige kuraterede liste som fallback.

**Ekstra review og rettelser:** Medlemsflowets `red_suggest`-payload mistede tidligere
`storyId` ved redigering og medtog ikke storyens kilder. Forslaget indeholder nu både
routing-id, tekstfelter og hele kildelisten. Den direkte web-editor gemmer fortsat story og
kilder via de to eksisterende RPC'er, men udsætter person-reload til begge er lykkedes. Hvis
kildekaldet fejler efter en oprettelse, forbliver editoren åben med det persistente story-id,
så næste forsøg redigerer samme story i stedet for at oprette en dublet. Begge forløb er låst
af nye regressionstests. Slutreviewet fangede desuden et muligt overlap mellem to samtidige
gemninger: editoren har nu en single-flight/generations-guard, relevante handlinger er låst
mens begge RPC'er kører, og sene resultater ignoreres efter navigation/editor-skift. Et
vellykket medlemsforslag lukker editoren, så samme forslag ikke indsendes igen ved et ekstra
klik. Publicerings-RPC'en er samtidig gjort fail-closed: kladder må fortsat stå uden kilder,
men status kan ikke skiftes til `publiceret`, før mindst én `story_kilde` findes. Den nye
databaseassert blev først kørt rød mod den uhærdede funktion og derefter grøn mod både
clean-slate- og migrationsstien. Web-feedstyringen genbruger nu de eksisterende theme tokens
i stedet for at indføre lokale farve- og fontkopier.

**Verificeret automatisk/lokalt og i CI:** `@daa/feed` 107/107 tests + typecheck,
`@daa/core` 264/264 tests, mobil 224/224 tests + typecheck og web 235/235 tests +
produktions-build. Alle nye tests ligger i de eksisterende `feed`, `web` og `mobile`-jobs i
`.github/workflows/ci.yml`; der er ikke tilføjet fase 3-jobs, og R-jobbet er urørt. CI-kørsel
`29705889967` på commit `4b9a1d2` er grøn for feed, core, mobil, web, R og pipeline.

**Verificeret i lokal PostgreSQL:** både frisk `schema.sql` og migrationsstien fra fase 2
(`db-migrations.sql` kørt to gange, derefter `db-rls.sql`) er kørt. Den afgrænsede fase
3-blok i `db-verify.sql` er grøn for CHECK/UNIQUE/RPC-gates, anon/authenticated-RLS,
`story_kilde`-cascade og fortryd af både statusskift og hel story. En afsluttende read-only
kontrol af migrationsdatabasen bekræftede de tre tabeller, RLS/policies, story-RPC'erne og
`trg_log_story`/`trg_log_feed_pin`. Det komplette historiske `db-verify.sql` stopper fortsat
tidligere på en ældre fixture-afhængig cache-test i den tomme lokale base; fase 3-blokken er
kørt selvstændigt. Task 13-gaten blev gentaget 2026-07-20 mod den verificerede prod-backup:
3 tabeller, 7 RPC'er, 8 policies, 2 versioneringstriggers, RLS på alle tre og 0 ugyldige
constraints; anon kunne kalde 0/7 RPC'er, mens authenticated kunne kalde 7/7.

**Rollback-beredskab:** Den separate `db-rollback-fase3.sql` er lokalt rehearsed. Den kører i
én transaktion og afbryder ved fase 3-data eller -historik, så den kun kan fjerne det tomme
additive lag efter en fuld backup. Task 13-gaten kørte rollbacken to gange og bekræftede
idempotens, 0 resterende fase 3-objekter og bevaret fase 2-`haendelse`; det er ikke en
prod-migrering eller et prod-bevis.

**Manuel UI-status og resterende deploy-gates:** Et lokalt browser-smoke dækkede kort-views,
editor-/feedstyringsflader og staging-preview, men Task 8/10/11's komplette LIVE-forløb
(opret/publicér/arkivér/fortryd story, pin/skjul/fjern og authenticated medlemsstaging) er
ikke kørt mod en Supabase-kopi, fordi en sådan kopi ikke er tilgængelig. Derfor er rigtig
PostgREST-nesting, JWT-rolleoverførsel, schema-cache og Supabase security advisors heller ikke
end-to-end-verificeret. De punkter er deploy-gates, ikke skjult som lokale testresultater.

**Prod-status:** Ingen prod-migration eller prod-skrivning er udført.
`docs/database-current-state.md` er bevidst uændret og må først opdateres efter en eksplicit
gated prod-migrering.

## Levende feed fase 2 — implementeret i kode (2026-07-18)

Fase 2 er gennemført efter `docs/superpowers/plans/2026-07-18-levende-feed-fase2.md`:
additiv `haendelse`-projektion med RLS, kontrolleret status-RPC og versionering; hændelses-load
i begge klienter; hændelsesdrevne `arkiv`-, `citat`- og `paadennedag`-kort; den nye
`.claude/skills/daa-haendelser`-pipeline; samt redaktionens kronologiske hændelsestidslinje
og statusmarkering på web og mobil. Fase 1-reviewfund er samtidig indarbejdet.

**Verificeret automatisk/lokalt:** frisk schema-installation og migrationsstien (migrationen
kørt to gange) mod lokale PostgreSQL-databaser; fase 2's målrettede CHECK/RLS/RPC/versionerings-
asserts; GDPR-eksportens optælling mod den samme lokale kopi (544 eksporterede, 47 ikke-
offentlige kandidater udeladt); H1–H8-validatorens og den fail-closed Opus-promotions
Python-tests; R-loaderens merge-tests;
loader-`--dry-run` med rollback; samt genkørsel oven på en markeret hændelse, hvor både id og
`feed_status='interessant'` blev bevaret. Klient-, core-, feed-, R- og pipeline-suiterne samt
web-build er kørt lokalt; CI har fået et særskilt `pipeline · unittest`-job.

**Ikke manuelt verificeret:** den samlede redaktør-UI mod en autentificeret PostgREST-session
i browser/simulator. UI'ens data-, status-, staging- og tidslinjelogik er dækket af tests og
typecheck/build. Det komplette historiske `db-verify.sql` når fase 2-blokken, men stopper senere
i en allerede eksisterende rolle-gating-test for `red_slet_oplysning`; fase 2's målrettede
DB-verifikation er grøn.

**Prod-status:** Ingen prod-migration og intet prod-pipeline-load er udført. Det er fortsat
separate, eksplicit godkendte deploytrin; `docs/database-current-state.md` er derfor uændret.

## Levende feed fase 2 — implementeringsplan skrevet (2026-07-18)

`docs/superpowers/plans/2026-07-18-levende-feed-fase2.md` (13 tasks, TDD task-for-task efter
fase 1-planens skabelon) omsætter design-specen til konkrete skridt: skive 1 (DB) → task 1,
skive 3 (klient-load) → task 2-4, skive 4 (motor: arkiv/paadennedag/citat/kort-views) → task
5-7, skive 2 (offline pipeline `daa-haendelser`) → task 8-10, skive 5 (redaktions-tidslinje)
→ task 11-12, skive 6 (CI+afstemning) → task 13. Skrevet af en Fable-subagent, der undersøgte
den faktiske kodebase (ikke kun specen) for præcise filstier/linjenumre/funktionssignaturer —
egen efterfølgende verifikation fandt og rettede én reel fejl: agentens påstand om at
versionerings-infrastrukturen (`version_pk_registry` + trigger-loop) kun findes i
`db-migrations.sql` var forkert (den findes i BÅDE `schema.sql` og `db-migrations.sql`, med
forskellig håndtering nødvendig i hver — se planens Self-review-noter); uden rettelsen ville
en frisk clean-slate-deploy mangle `trg_log_haendelse`. Øvrige åbne verifikationspunkter
(fx om PostgREST tillader dobbelt-nestede selects) er ærligt flagget i planen som
implementer-verifikation, ikke påstået som fakta. Ingen kode er ændret; implementeringen
starter ikke før eksplicit anmodning.

## Levende feed fase 2 — design-spec skrevet (2026-07-18)

`docs/superpowers/specs/2026-07-18-levende-feed-fase2-design.md` (6 skiver) beskriver
hændelses-skelettet: ny tabel `haendelse` (regenerérbar projektion oven på fact/
assertion/conclusion — aldrig ny evidens), offline LLM-ekstraktionspipeline
(`.claude/skills/daa-haendelser/`, samme eksport→LLM→valider (H1–H8)→load-mønster
som daa-extract) med bevarelses-mergende genkørsel via en stabil nøgle (normaliseret
klausul + #N-suffiks ved dubletter), RLS via `entitet_offentlig`-kaskade, ny RPC
`red_set_haendelse_status`, `arkiv`-korttype + udvidet `paadennedag` + klausul-baseret
`citat` i `@daa/feed`, og redaktionens hændelses-tidslinje (begge apps). Skrevet af en
Fable-subagent efter eksplicit anmodning; ni DB-mekanismer verificeret uafhængigt mod
`schema.sql`/`db-migrations.sql`/`db-rls.sql` (funktion-signaturer, `vocab`-PK-form,
`staged`-kolonnen, `entitet_offentlig`-brug) — alle stemmer. Endnu ikke implementeret;
ingen plan skrevet.

## Levende feed fase 1 — implementeret (2026-07-18)

Fase 1 (dynamik & uendelig scroll) af `docs/design/2026-07-18-levende-feed-koncept.md` er
gennemført task-for-task efter `docs/superpowers/plans/2026-07-18-levende-feed-fase1.md`.
12 tasks, alle grønne (`@daa/core` 254 tests · `@daa/feed` 59 tests · mobil tsc+jest 196
tests · web tsc+vitest 188 tests + build + 3× stabil Playwright-e2e).

**Ny pakke `@daa/feed`** (`packages/feed/`, eget CI-job): kandidat-pool (builders porteret
fra mobilens v3-`buildFeed`, caps fjernet) → forklarlig scoring (BASE-vægte pr. kind,
timeliness/personal/seen-faktorer) → seedet vægtet trækning uden tilbagelægning
(mulberry32) med rytme-regler (R1 ikke-samme-kind, R2 person-afstand, R3 mindst ét
portræt pr. 6) og eskalerende relaksering når kind-diversitet løber tør → positionslåse
(dagensperson, slaegt) via byt (ikke fjern+genindsæt — undgår at sammenføje naboer) →
strøm-API (`createFeedStream`/`resumeStream`) med bevist `next(a)+next(b) ≡ next(a+b)`.
To nye korttyper: `paadennedag` (dag-præcis, med måneds-fallback) og `dagensperson`
(dagligt roterende, disjunkt fra portræt/citat). Livsdato-join (fact→conclusion→assertion)
er delt logik; hver app henter selv (mobil: parallelt med hoved-batchen i `load.ts`; web:
ved feed-mount i `feedAux.ts`/`livsdato.ts`) — `visning_foedt/doed` er rå datotekst og kan
ikke bære dag-præcision.

**Mobil:** forsiden doserer nu via `createFeedStream` (seed = dagsdato + tilfældig nonce,
det eneste sted `Math.random` optræder), ægte `onEndReached`-append, pull-to-refresh =
nyt seed, footer med tre reelle tilstande. Set-hukommelse i AsyncStorage (LRU 300,
decay-vægte 0.25/0.5/0.75). Gamle `buildFeed.ts`/`feedHash.ts` + deres testsuite slettet
(ingen forbrugere tilbage — alle imports peger nu på `@daa/feed`).

**Web:** ny `FeedStreamView` monteret under forsidens hero/kuraterede sektion (samme motor
og kort-katalog som mobil, egne kort-views i webbens idiom). Bio hentes og stemples ind i
en model-kopi ved feed-mount (`fetchFeedBios`/`withFeedBios`); ved ankomst genopbygges
strømmen med samme seed og genoptages via `resumeStream`, uden at nulstille allerede viste
kort. **Reel bug fanget af den nybyggede e2e-test (Playwright, bootstrappet fra bunden —
ingen opsætning fandtes forud):** uendelig-scroll-sentinellen brugte en
`IntersectionObserver` med standard-root (viewporten), men Følgesvendens rodlayout scroller
i en indre `[data-scroll]`-container (`height:100vh; overflow:hidden` på roden) — observeren
så derfor aldrig sentinellen krydse ind/ud og fejlede helt stille. Erstattet med en
`scroll`-lytter direkte på `[data-scroll]` + en synkron "fyld skærmen"-efterkontrol (dækker
både ægte scroll og "indhold ankommer uden at brugeren scroller", fx bios der forlænger en
kort forside). 18/18 e2e-kørsler grønne efter fixet.

**Oprydning:** `interleave` (ubrugt — rytmen er vægtet trækning, ikke round-robin) fjernet
fra `@daa/feed`s offentlige API. v3-spec'en (2026-07-05) har fået en status-note: §3
(feed-datamodellen) er afløst; §4-6 (UI/drawer/bogmærker) er fortsat gældende. Ingen
backend-/skemaændringer i hele fasen.

## Plan: levende feed fase 1 — klar til implementering (2026-07-18)

Implementeringsplan for fase 1-spec'en: **`docs/superpowers/plans/2026-07-18-levende-feed-fase1.md`**
— 12 tasks i TDD-stil (fejlende test → implementér → grøn → commit) i eksekverbar rækkefølge:
pakke-skelet+prng → typer+pool → tidslige kort → scoring+ordning → strøm → mobil livsdato/seen/dosering
→ web datalag/views/e2e → oprydning. Pakke-invariant fastlagt: `@daa/feed` er netværksfri (rene
join-/decay-helpers i pakken, fetch i app-lagene); `resumeStream` definerer den append-sikre
genoptagelse ved webs bio-ankomst. Punkter implementer skal slå efter frem for at gætte er markeret
eksplicit (core-exportmekanisme, Aux-feltformer, pickPreferredBio-signatur, web-nav-handlers,
Playwright-placering). Dokumentationssporet (koncept → spec → plan) er hermed komplet — implementering
kan køres af en eksekverende session/model uden yderligere designbeslutninger.

## Spec: levende feed fase 1 — dynamik & uendelig scroll (2026-07-18)

Design-spec for feed-konceptets fase 1: **`docs/superpowers/specs/2026-07-18-levende-feed-fase1-design.md`**.
6 skiver: (1) ny delt pakke `@daa/feed` (lukker konceptets ○a) med motor-kernen pool → score → seeded
sampling (mulberry32) → rytme-regler, caps/interleave udgår; (2) strøm-API `createFeedStream` med
`next(n)`-stabilitet og ærligt terminalkort; (3) mobil: ægte dosering via `onEndReached`, pull-to-refresh
= nyt seed, set-hukommelse i AsyncStorage (LRU 300, decay-vægte); (4) tidslige kort — `paadennedag` +
`dagensperson` + dag-præcise jubilæer via tolerant klient-load af konklusionsdatoer (fact→conclusion→
assertion.date_min; `visning_foedt/doed` er rå datotekst og kan ikke bære dag-præcision); (5) web-feed-MVP
under forsidens hero (aux-adapter, embede-kort bevidst udeladt, bio-strategi med målt payload + chunket
fallback); (6) oprydning + afløsnings-note i v3-spec'en. Ingen backend-ændringer — kun nye læsninger af
eksisterende tabeller under eksisterende RLS.

## Idékatalog: formidling oven på kildematerialet (2026-07-18)

Brainstorm-runde i forlængelse af feed-konceptet, dokumenteret til senere bearbejdning:
**`docs/design/2026-07-18-formidlingskatalog.md`** — 19 idéer i 7 klynger (evidens-formidling som
attraktion, serier/udstillinger, kort & sted, personalisering, objekter, distribution ud af appen, leg),
hver med databasegrundlag, afhængigheder og indsats, plus et vejledende prioriteringsbillede (mest
særegne: kildeuenigheds-serien, årbogens egen udvikling, efterlysninger; billigst: føljetoner,
våben-forklaringer, delekort). Intet besluttet — hver idé løftes til eget koncept når den vælges.
Krydsrefereret fra feed-konceptet og indekseret i `docs/README.md`.

## Koncept: Det levende feed (2026-07-18)

Idéudviklings-runde (ingen kode) der samler feed-videreudviklingen i ét styringsdokument:
**`docs/design/2026-07-18-levende-feed-koncept.md`**. Baseret på kodebase-analyse af mobil-feed'en
(`buildFeed` — deterministisk, ingen paginering, `FeedOverride` no-op), web-forsiden (statisk PoC uden
highlights-tabel) og narrativ/fakta-laget (intet beskrivelsesfelt på `fact`; daterede gerninger bevidst
kun i prosaen). Hovedgreb: (1) feed-motor 2.0 — kandidat-pool + scoring + seeded sampling + rytme-regler
+ lazy strøm-API (ægte uendelig scroll), delt web↔mobil-pakke; (2) nyt **formidlingslag** oven på uændret
evidensmodel: `haendelse` (narrativ-afledt dateret hændelses-skelet, offline LLM-pass) + `story`
(redaktionelle minihistorier m. kildefod) + `feed_pin`; (3) redaktionelt historieværksted
(hændelses-tidslinje, markér interessant, skriv/godkend) med "Foreslå historie"-knap via auth-gated Edge
Function — LLM-kladder publiceres aldrig uden redaktørgodkendelse, kun afdøde. 4 faser; lukker samtidig
web-konceptets åbne §9.f (forside = faste indgange + feed). Indekseret i `docs/README.md` (ny sektion
"Design & koncepter").

## Sikkerhedshærdning fra Codex-fundament-review (2026-07-17)

Et helrepo-"fundament-review" (Codex, 21 fund F-01..F-21) blev triageret ind i waves med fokus på: dels at
få 1939-stamtavlen indlæst til prod, dels at lukke de fund der bør løses. **1939-loadet er nedstrøms Fase
4-cutoveren**, så alt der skal på prod-skemaet samles i én gated deploy; resten er app/loader/CI uden prod.

**Wave 0 (pre-cutover, ingen prod-berøring) — merged til main:**
- **F-01 (#42):** `_delete_relation_evidence` (SECURITY DEFINER, muterende) var anon-kaldbar via PostgREST →
  anon kunne slette relations-evidens som ejer (omgår RLS). REVOKE + `current_rolle()`-guard. Præcis analyse:
  kun denne var et reelt hul; version-helperne (SECURITY INVOKER) fik REVOKE som defense; `_regen_mentions_for`
  bevidst urørt (trigger kalder den som skriveren → REVOKE ville bryde narrative/note-writes).
- **F-02 (#43 person + #45 media):** authenticated-tier (enhver logget-ind bruger) kunne læse alle ikke-private
  LEVENDE personer + deres fakta/relationer/narrativer/evidens **og fotos** uden samtykke (brød invariant #8).
  `auth_read` filtrerede kun `privat`, ikke `levende`. Fail-close: spejler nu anon via `person_offentlig`;
  media/media_variant/storage via `media_synlig_anon`. Redaktion beholder fuld adgang (additivt `redaktion_read`).
- **F-02c (PR #46, draft):** Codex-genkørsel (med reel fil-adgang) fandt at `<> 'person'`-mønstret er en HEL
  KLASSE af fail-open — media var #1, `family`/ukendt-type #2: en levende families vielse-/skilsmisse-fakta +
  noter var synlige for anon OG authenticated (family_member skjult, men family-fact ikke). Nye SECURITY
  DEFINER-helpers `entitet_offentlig(type,id)` + `family_offentlig(fid)` erstatter alle 8+ `<> 'person'`-
  klausuler i fact/relation/narrative/note/text_mention; fact/relation-mål cascader gennem targetets RLS;
  fail-closed på ukendt type. db-verify Task 8b+8c tester begge retninger (læk skjult + ingen over-hiding).
- **F-16 (#44):** CI gatede ikke `@daa/core`-typecheck eller R-testene → en tsc-fejl (`Koen`-type i
  tree.test.ts) akkumulerede ufanget. Fix + eksplicit vitest-import i buildGeo.test.ts + nye CI-jobs
  (core-typecheck + R/testthat via duckdb, DB-service-frit). Alle 4 CI-jobs grønne.

**Fase 4 cutover forberedt (ikke udført — gated på prod-godkendelse):** `docs/fase4-runbook.md` fik **Trin 1b**
(gen-anvend `db-rls.sql`) — kritisk fordi `db-migrations.sql` ikke gen-anvender RLS-laget, så F-01/F-02/F-02c
ellers aldrig ville nå prod. Plus GATE-0 blast-radius-query (f) for F-02c's over-hiding af død-familie-fakta.

**Metode:** TDD mod lokal `daa_test2` (RED→GREEN + regression begge retninger); dual-review (Codex adversarial
+ selv-audit); advisor-konsultation før den polymorfe RLS-omskrivning. Prod aldrig rørt — klassifikatoren
kræver at brugeren eksplicit navngiver prod-målet.

## `packages/core` — delt web↔mobil-logik (review 27 Bølge 3 #13, 2026-07-14)

**Den rene, DOM/RN/netværks-frie domænekerne er samlet i ÉN npm-workspace-pakke `@daa/core`**, som
både web (Vite) og mobil (Metro/Expo SDK 56) importerer source-only (rå `.ts`, ingen build). Lukker
rodårsag #2 fra review 27: ~15 spejlede moduler uden delingsmekanisme, hvor drift allerede var begyndt.
Repoet er nu et npm-workspace (root `package.json`, konsolideret lockfile).

Flyttet til core (kanonisk én kopi): `collapseSameAs`, `relationship`, `generations`, `buildModel`,
`sammeSomPreflight`, `buildGeo`, `geoSelectors`, `fields`, `pickPreferredBio`, `collation`, `mentions`,
`getAll` (paginering — fik sin første test), samt tree-kernen (`columnLabel`, `columnGen`, `buildDirection`,
`unknownParentRing`, `unknownChildSection`, `buildBidirectionalColumns`). Den snævre delte type-grænse
(`Model`-superset m.m.) bor i `packages/core/src/types.ts`; begge apps re-eksporterer den + beholder app-
specifikke typer lokalt. **Bliver bevidst i apps** (ægte platform-forskelle): fetch-orkestrering
(`model.ts`/`load.ts`), redaktør-skrivelaget, bogmærker, og graf-traverseringerne `childrenOf`/`parentsOf`
(web `childIdx` vs mobil `childrenByUnion`). `buildBidirectionalColumns` parameteriseret over de to
traverseringer, så den kunne deles trods app-specifik graf-adgang.

Alle `parity.test.ts`-vagter pensioneret (funktionerne er nu single-source). Tests dedupликeret: ~669 →
538 (211 core + 146 web + 181 mobil), ingen dækning tabt — de delte tests kører nu én gang. Begge apps
`tsc` rene; Vercel-deploy verificeret (installCommand kører fra repo-rod så workspace-symlinket resolves).

Eksekveret spike-first (ét modul + 5 tooling-checkpoints før fuld flytning), dual-reviewet spec (Codex:
5 fund indarbejdet — bl.a. at `linjeByPerson`-konflikten sidesteppes ved at holde `Aux` app-specifik frem
for at forsone den), og subagent-drevet per-task-review. Spec: `docs/superpowers/specs/2026-07-13-*`,
plan: `docs/superpowers/plans/2026-07-13-*`.

## Slankning af `claude.md` (2026-07-12)

CLAUDE.md-audit (`/claude-md-improver`): filen gik fra ~382 til ~53 linjer. Fjernet historisk
handoff-framing, forældet onboarding (§6/§8), og en artefakt-tabel der pegede på 4 filer der ikke
findes (`diagram-1/2-*.mermaid`, `supabase_load.py`, `import_test.py`). Tilføjet en `## Kommandoer`-tabel
(web/mobile/R/DB — det største hul). De 9 invarianter bevaret ordret i substans (kondenseret til én linje
hver), §7-dubletter foldet ind i dem. Ny struktur: kun stabilt/ufravigeligt bor resident; status, historik
og backlog peger ud i `docs/`. Tidligere kontekst arkiveret ordret i `docs/claude-md-context-archive.md`
(commit `dc9908f`). Pushet til `origin/main` (`dc9908f` + `bfc7f6c` review-docs 24-27).

## Review 27 — dual-review af review-26-rettelserne (web+mobil, branch `feat/generations-browser-v2`, 2026-07-11)

Claude+Codex dual-review af selve review-26-rettelserne (`docs/reviews/27-review26-fixes-dual-review.md`).
Code-analyzer: 0 bugs. **Codex hævede den rigtige robustheds-/scoping-flanke** (alle claims verificeret
empirisk — ingen laundering):

- **MEDIUM (rettet):** `red_tilbagetraek_fakta` åbnede et change_set FØR den tjekkede om noget blev ramt →
  forkert/dobbelt-klik gav tomt change_set + falsk succes. Nu fail-closed `IF NOT EXISTS(... afklaret) THEN
  RAISE` før `begin_change_set` (schema.sql + db-migrations.sql). Rollback-test udvidet: dobbelt-retract
  rejser nu ærlig fejl. **Kræver prod-re-apply** (idempotent CREATE OR REPLACE).
- **Determinisme (rettet):** `fetchForaeldreUkendtMarkering` manglede `order` (PU-loaderen har `.order('id')`)
  → `.order('target_id')` tilføjet (begge platforme).
- **NaN-guard (rettet):** `buildRpcCall`-guarden afviste kun `null`; `Number('')===0` slap igennem. Nu
  afvises tom/blank + ikke-endelige eksplicit (begge platforme; tests +2).
- **Stale kommentar (rettet):** `Redaktion.tsx` sagde stadig `red_slet_oplysning (fjern)`.
- **HIGH surfacet (pre-eksisterende, IKKE regression):** samme_som-collapse gør Fjern ufuldstændig —
  editoren opererer på rå `personId`, projektionen er kanonisk; to foldede medlemmer begge markeret →
  Fjern rammer kun én. Eskalering af review-26 MEDIUM 3. Afventer bruger-beslutning (kaskadér / vis konflikt
  / PoC-grænse). Sjældent (kræver to samme_som-linkede personer begge hånd-markeret).
- **Kvalitet:** web 243/243 + mobil 332/332 + tsc rent + lokal rollback-test grøn (inkl. guard-assertion).

## Review 26 (Codex) — rettelser af generationsbrowseren (web+mobil, branch `feat/generations-browser-v2`, 2026-07-11)

Codex-review af `feat/generations-browser-v2` (brief: `docs/reviews/26-foraeldre-ukendt-generationsbrowser-review-brief.md`).
Fund verificeret mod koden (advisor-gate + `superpowers:receiving-code-review`): HIGH 2 = ægte bug,
HIGH 1 = reel over-implikation (delvist), MEDIUM 2 = dokumenteret PoC-grænse, MEDIUM 1 + 3 = backlog.

- **HIGH 2 (bug — rettet):** "Fjern markering" kaldte `red_slet_oplysning`, som re-peger konklusionen
  til den ÆLDSTE tilbageværende påstand. Efter Markér → Opdatér (to påstande) → Fjern genoplivede den
  derfor den oprindelige markering i stedet for at fjerne den. **Fix:** ny generisk RPC
  `red_tilbagetraek_fakta(p_fact_id)` sætter fakta-slottets konklusion `'afklaret' → 'tilbagetrukket'`
  (læse-gates kræver `afklaret`, så markeringen holder op med at projicere; re-Markér reaktiverer via
  `red_upsert_fakta`s `ON CONFLICT`). Append-sikkert (påstande uforanderlige, invariant 1), fortrydbart
  (`conclusion` er `version_pk_registry`-sporet). App: ny `tilbagetraekFakta`-art (web+mobil buildRpcCall),
  `fetchForaeldreUkendtMarkering` returnerer nu `factId`, Fjern-knappen ruter om. Per-oplysnings-🗑
  uændret (`sletOplysning` er korrekt der). **Verificeret:** lokal rollback-test mod prod-kopien
  (`daa_test2`) beviste både bug-reproduktion OG fix i én rullet-tilbage transaktion (retract → 0
  afklarede + 2 bevarede påstande + virkende re-Markér). `schema.sql` + idempotent `db-migrations.sql`.
- **HIGH 1 (over-implikation — ordlyd skærpet):** nedad-projektionen ligger inde i en mands børne-kolonne
  og kunne læses som "hans mulige børn". Kandidat-visningen beholdt (bruger-ønske om inline-bladring),
  men ordlyden skærpet: header "Uforbundne i dette slægtled" → "Uforbundne — placeret efter slægtled,
  ikke forældreskab"; grad-1-note "Muligt barn — …" → "Muligt barn **i linjen** — forælderen er ikke
  navngivet". Rene string-ændringer, delt kerne holdt byte-identisk.
- **Bevidst udskudt:** MEDIUM 2 (kilde gemt som fritekst i `citat_tekst` frem for struktureret
  `source_id`/side + ordret formulering) — dokumenteret PoC-grænse (`schema.sql` linje 536); det rigtige
  fix er skema+UI-arbejde, holdt ude af dette changeset for at bevare stramhed. MEDIUM 1 (`usikker` tabes
  i `backfill_slaegtled.R` — anden akse: usikkert *medlemskab* vs. ingen *forbindelse*, ingen forbruger
  endnu, YAGNI) + MEDIUM 3 (flere markeringer efter samme_som-collapse: "første vinder", deterministisk,
  sjælden) = backlog.
- **Kvalitet:** web 242/242 + mobil 331/331 + tsc rent begge steder. `red_tilbagetraek_fakta`
  **anvendt mod prod 2026-07-11** (ren additiv `CREATE OR REPLACE`, bekræftet FALSE→TRUE, signatur
  `p_fact_id bigint`) — Fjern-knappen virker nu i live-appen. **UDESTÅR:** empirisk E2E på device
  (markér→opdatér→fjern via redaktør-login) + dual-review + merge.

## "Forældre ukendt"-markering + inline marker-gatet kandidat-kolonne (web+mobil, branch `feat/generations-browser-v2`, IKKE merget, 2026-07-09)

Løser problemet fra `docs/reviews/25-generationer-ukendt-forbindelse-analyse.md`: stamtræets ene
signal "ingen `family_member`-kant" dækkede over FIRE virkeligheder (bevist / formodet / kilden
angiver ingen forbindelse / kant ikke udtrukket endnu). v1/v2's fallback tolkede ALT fravær som
"ukendt" → forkerte kandidater (person 210 under 208). Den manglende epistemiske primitiv: at KILDEN
ikke angiver en forbindelse opad er selv en kildepåstand.

**Beslutninger (bruger-interview 2026-07-09):** (a) skeln TO grader ('forælder ukendt' vs 'ingen
forbindelse angivet'); (b) INLINE distinkt kolonne i træet — IKKE et separat side-panel-register
(det var netop det spor der gled væk fra ønsket om inline-bladring); (c) markér én reel klynge til
verifikation.

- **Phase A:** fjernet den ugatede fallback + activeCoord-maskineriet (T6-review-effekten). Kun
  beviste kanter + slægtled-labels læst fra faktisk koordinat (`columnGen`, løser review 20 H1
  "-7. slægtled"). Slettet `fallbackRing`/`buildAnchorPeers`/`adjacentGen` founder-hop (inert i prod).
  **Rydder også v1's aner-fallback der stadig er live på main/prod** ved merge.
- **Phase B:** INGEN skema-ændring (invariant 2). Markeringen = `fact(faktatype='forældre_ukendt')`
  + assertion (grad) + citation (proveniens) + afklaret konklusion, skrevet via `red_upsert_fakta`.
  Ren `buildParentsUnknown`-resolver (byte-identisk web↔mobil) + `fetchParentsUnknownRows`
  (overlapper hoved-batchen) → `parentsUnknownByPerson` på model/store. Vokabular seedet i
  `db-migrations.sql`.
- **Phase C:** `unknownParentRing` — inline marker-gatet kandidat-kolonne (forrige slægtled,
  kuld-grupperet). Fyrer KUN på en tilstedeværende afklaret markering, aldrig på fravær af en kant.
  Cross-linje-bladring (founder → moderlinjen) emergerer af samme_som-collapse uden founder-hop.
  Grad afgør ordlyden. Distinkt render (stiplet/amber, "muligt slægtled"-tag, Kilde-footer); klik
  re-ankrer (ren navigation). Web `Folgesvend` + mobil `tree.tsx`.
- **Nedad-projektion (efterkommer-retning):** `unknownChildSection` — samme markeringer vist NEDAD:
  når man bladrer fra en (mandlig) stamfader, augmenteres børne-kolonnen med en "Uforbundne i dette
  slægtled"-sektion (markerede-uforbundne i næste slægtled, samme linje). Ren projektion af de
  eksisterende markeringer (ingen ny authoring — evidens-hygiejne: kun projektionen har altid et ægte
  kilde-citat). Marker-gate + bevist-forælder-eksklusion + patrilineær køns-gate (bruger-beslutning).
  Proveniens pr. person; grad-splittet ordlyd ('ingen forbindelse angivet' aldrig som barn-claim).
  Fable-agent-eksploreret (4 optioner) → Option 1. Data-fit bekræftet mod prod.
- **Authoring (redaktion):** markér/opdatér/fjern med grad + kilde via `submitChange`/`setPending`
  (dry-run/LIVE, fortrydbar change_set). `markerForaeldreUkendt`-art + `sletOplysning` til fjern.
  Web `ForaeldreUkendtControl` + mobil person-editor-kontrol. `fetchForaeldreUkendtMarkering`-læser.
- **Kvalitet:** TDD, byte-identisk delt kerne (paritets-test på `buildGenCoords`/`buildParentsUnknown`/
  `columnLabel`/`columnGen`/`buildDirection`/`buildBidirectionalColumns`/`unknownParentRing`),
  4-agent `/simplify`-pass (5 fund anvendt). **web 231/231 + mobil 328/328 + tsc + build grønne.**
- **UDESTÅR:** empirisk verifikation mod prod (markér én reel klynge via §6-query + redaktør-UI, se
  ringen rendere) — kræver prod-adgang/redaktør-login. Dual-review + merge.

## Datafix: person 1 fejlagtigt "gift med" eget barnebarn person 104 (2026-07-06)

Bruger opdagede at person 1 (Gottschalk von Reventlow, 1. slægtled, linje I) stod registreret som
"gift med" person 104 (Hartwich, 3. slægtled — Gottschalks barnebarn via person 82) i familie 74.
Undersøgt og bekræftet: en loader-fejl fra den oprindelige DAA-indlæsning (familie 74 havde ingen
`change_event`-historik, dvs. aldrig rørt af redaktør siden) — samme fejlklasse som de tidligere
"spøgelses-union"-fund, men IKKE en af de allerede oprydede (change_sets 3-7). Bogteksten for
Hartwich siger "Gift med NN" (ukendt hustru); intet sted nævnes Gottschalk. Iwan (person 44,
familie 74's barn) kaldes gentagne gange "søn af ridderen Hartwich von Reventlow" — aldrig
Gottschalk.

**Rettet mod prod** via en manuelt forfattet, fortrydbar `change_set` (id 30): fjernede person 1
som partner i familie 74 (`DELETE family_member WHERE family_id=74 AND person_id=1 AND
rolle='partner'`), efterlader Hartwich (104) som eneste partner + Iwan (44) som barn — matcher
det etablerede enkelt-partner-mønster for ukendt ægtefælle (7 lignende tilfælde findes allerede
i basen, inkl. Hartwichs egen union med sin far). Verificeret: ingen flere spøgelse-par tilbage
(bred søgning på partner-par ≥2 slægtled fra hinanden i samme linje — ikke udtømmende, fanger
ikke tværlinje-tilfælde).

**Opfølgning noteret i `claude.md` §9:** redaktøren har stadig ingen flade til at rette den slags
fejl selv — denne rettelse krævede direkte SQL. Se også separat bug-rapport: mobilapp crasher ved
åbning af person i redaktør-delen (urapporteret root cause).

## Konto-bogmærker: dual-review 22 af IMPLEMENTERINGEN + 4 fund rettet (2026-07-06)

Efter skive 1-6 (nedenfor) kørt en ANDEN dual-review-cyklus (Claude+Codex) — denne gang af den
faktiske KODE, ikke spec'en (spec allerede dual-reviewet, review 21). Fandt og rettede:

- **H1:** mobil `count` var `idsList.length` (ikke session-gated) → viste stale badge-tal efter
  log-ud selvom `ids`/`has()` korrekt gik tomme. Fix: `count: ids.size`.
- **N1 (HIGH):** web's `useBookmarks(session ? {userId} : null, ...)` byggede et NYT objekt-
  literal hver render → ustabil effekt-dependency → gentaget refetch på HVER render. Fix: begge
  hooks (web+mobil) tager nu `userId: string | null` (primitiv, stabil) i stedet for et
  session-objekt.
- **M1:** hurtig dobbelt-toggle af samme id kunne race'e (add+remove krydsende, out-of-order
  netværkssvar). Fix: `toggle` ignorerer gentaget tryk mens id'et allerede er in-flight.
- **N3:** web-login manglede busy-guard (dobbelt-klik → overlappende `signIn`-kald) + rejection-
  handler på `currentSession()`. Begge rettet.
- **N2 (recalibreret MEDIUM):** ingen bruger-nøglet rydning af bogmærke-listen ved brugerskift.
  Reconcile-verifikation bekræftede RLS forhindrer reel cross-account data-korruption (skrivninger
  scopes altid til `auth.uid()` server-side — kun en misvisende UI-glimt, og scenariet er slet
  ikke nået via appens faktiske UI-flow, som ikke understøtter konto-skift uden log-ud). Mitigeret
  med ryd-ved-reelt-brugerskift.
- **Selv-fanget regression under fixet:** den FØRSTE N2-mitigering (ubetinget `setIdsList([])` i
  effekt-kroppen) genintroducerede en uendelig render-loop identisk med den allerede-hærdede
  udlogget-gren (fanget af `vitest` der hang/OOM'ede) — rettet med en ref-sporet "kun ved reelt
  brugerskift"-betingelse.
- **Bevidst udskudt (H2):** mobil har to uafhængige `useBookmarks`-instanser (Home-skærm +
  Bogmærker-skærm) uden delt state — fjern et bogmærke på Bogmærker-skærmen opdaterer ikke Home's
  badge/ikoner før genmontering. Codex' reconcile bekræftede et ægte fix kræver en ny Zustand-
  bogmærke-slice, ikke en hurtig patch — udskudt til separat brainstorm/plan (jf. projektets
  konvention for ikke-trivielle arkitektur-ændringer). Se `docs/reviews/22-*.md`.
- **Verificeret:** web 23/23 filer, 208/208 tests (2 nye); mobil 23/23 filer, 337/337 tests,
  tsc+eslint rene.

## Konto-bogmærker — login-eksklusive, cross-device-synkroniserede bogmærker (web+mobile, branch feat/bogmaerker-konto, 2026-07-06)

Bogmærker opgraderet fra lokal PoC (AsyncStorage/localStorage) til et **login-eksklusivt gode**
lagret i Supabase — følger brugeren på tværs af web og mobil. Ingen hybrid/merge-logik, ingen
offline-cache (bevidst PoC-afgrænsning, jf. spec 2026-07-06).

- **DB-lag:** ny `bookmark`-tabel (`user_id=auth.uid()` default, `person_id` FK ON DELETE CASCADE,
  unik `(user_id,person_id)`) + RLS (own-row select/insert/delete) + **eksplicit** `GRANT/REVOKE`
  (dual-review 21 N1 — Supabase auto-grant'er default-privilegier til anon/authenticated, RLS alene
  er ikke nok). Idempotent DDL (`schema.sql`+`db-migrations.sql`+`db-rls.sql`). Ny `db-verify.sql`
  Task 14: RLS-isolation, dublet-sikring, cascade, anon-blokering.
- **Empirisk fund under lokal test (ikke antaget):** anon har INGEN grant overhovedet på
  `bookmark` — et bart `SELECT` som anon rejser `permission denied`, ikke et tomt resultat (stærkere
  end RLS-alene-filtrering). Testens assertion rettet til at forvente `insufficient_privilege`.
- **Repository-lag (web+mobil):** `RemoteRepository` (Supabase-backet, erstatter lokal lagring) +
  auth-gated `useBookmarks(session, canon)`: udlogget → tom, `canSave:false`, `toggle` no-op;
  logget-ind → hent-ved-mount, optimistisk toggle m. **race-guard** (dual-review H2: en fokus-
  refetch klobrer ikke en igangværende skrivning). `person_id` sendes altid som **streng** til
  PostgREST (N2 — bigint > 2^53 korrumperes af `Number()`).
- **Web:** minimal login-session + modal tilføjet i den offentlige Folgesvend-læser (genbruger
  eksisterende `data/auth.ts`); alle bogmærke-gem-steder gates via `saveOrPrompt` (udlogget tap →
  login-modal, ikke stille no-op). Mobil havde allerede login (Konto-fanen) — kun wiring nødvendig.
- **Empirisk fund under web-test-kørsel (fanget FØR mobil-porten, undgået der fra start):** den
  udloggede gren kaldte `setIdsList([])` med en FRISK array-reference hver effekt-kørsel →
  kombineret med en ustabil `canon`-reference gav det en uendelig render-loop (OOM i test-
  runneren). Rettet med bail-safe funktionel updater; samme fix indbygget i mobil-porten fra start.
- **Mobil eslint-fund (React Compiler-lint, kun mobil har denne strenge config):** `pendingRef`
  skiftet fra `useMemo` til `useRef` (mutation af en useMemo-værdi er ikke tilladt); fjernede
  synkron `setState` i effekt-krop for udlogget-grenen (afledt i stedet for lagret+ryddet).
- **Test-scope-justering (empirisk afprøvet, ikke antaget):** `@testing-library/react-native@14`
  (react-native 0.85/react 19) virker ikke i dette repos jest-opsætning — selv en triviel
  `useState`-hook giver `renderHook() → { result: undefined }`. Afhængigheden droppet igen;
  mobil-testen dækker det renderer-uafhængige repository-lag (5 tests); hook-adfærd verificeret
  empirisk i iOS-simulatoren i stedet (web derimod har fuld `renderHook`-dækning, 10 tests).
- **Verificeret:** web tsc+vitest (23/23 filer, 206/206 tests) grøn; mobil tsc+eslint+jest (23/23
  filer, 337/337 tests) grøn; DB Task 14 grøn lokalt (frisk `daa_test`-genopbygning fra
  `schema.sql`+`db-migrations.sql`+`db-rls.sql`, ingen prod-berøring). iOS-simulator (idb): app
  booter uden crash, ingen badge udlogget, gem-ikon-tap→`/konto` (login-gate bekræftet), Bogmærker-
  skærm viser korrekt login-CTA.
- **Udestår:** DB-migrationen er **ikke anvendt mod prod** (kræver eksplicit bruger-godkendelse,
  git-gate). Fuld login+cross-device-persistens-verifikation kræver netværk (sim-fetch fejler,
  kendt begrænsning) — næste skridt er fysisk enhed (mobil) + browser (web) mod rigtig prod-konto.
  Se `docs/superpowers/{specs,plans}/2026-07-06-konto-bogmaerker*` + `docs/reviews/21-*`.

## Følgesvend v3 — forsidefeed, menu-drawer & bogmærker (mobile, branch feat/folgesvend-v3, 2026-07-05)

Mobil-appen bragt op til v3-designet (`Reventlow-folgesvend-v3.dc.html`). Tre nye elementer +
afgrænset visuel afstemning (sidstnævnte udestår). **Ingen backend-/model-ændringer** — feedet er
ren læsning ovenpå den eksisterende `Model`/`Aux`.

- **Forsidefeed (`data/buildFeed.ts`):** ren, deterministisk selector der udleder et redaktionelt
  `FeedCard[]` (9 korttyper: portrait/citat/gods/forbundet/slaegt/embede/jubilaeum/vaaben/samle).
  Portrait+citat i **disjunkt** hash-partition (ingen dobbelt-optræden); `today` injiceres
  (jubilæum = runde ≥100 år); per-kind `FEED_CAPS` før round-robin-`interleave`; `overrides`-krog
  til senere redaktionel kilde (hybrid-beslutning). 17 unit-tests.
- **Forside (`app/(tabs)/index.tsx`):** omskrevet til `FlatList`-feed + kollapsende hero +
  `HomeTopBar` (hamburger, brand-på-scroll, bogmærke-badge). `slaegt`-kort sætter `relA/relB` før
  `push('/relate')`. Den gamle nummererede 01–08-liste **flyttet ud** af forsiden.
- **Menu-drawer (`components/MenuDrawer.tsx`):** venstre slide-in (reanimated) m. slægt-header,
  nav-liste 01–08 (+ Bogmærker) og konto-footer.
- **Bogmærker (`lib/bookmarks.ts` + `app/bogmaerker.tsx`):** async AsyncStorage-lager + synkron
  render-state-hook (spejler web's person-kun kontrakt). Gem-ikon iff kort har `personId`.
- **Dual-review (Claude+Codex, `docs/reviews/20`):** 11 fund, alle empirisk verificeret mod koden
  og rettet i spec FØR implementering (bl.a. BM1 async-race, BM2 recollapse-miss, NEW1 forbundet-
  data findes ikke, NEW2 relate-slots). advisor-gate fangede `samle`-dødkode (nu wiret).
- **Verificeret:** tsc + eslint rene, **327 jest grønne** (305 eksisterende + 22 nye). **iOS-
  simulator mod SEED-data (idb):** feed renderer, hamburger→drawer, bogmærke-toggle→badge "1",
  **persistens over app-genstart**, Bogmærker-skærm — alle bekræftet empirisk. Krævede frisk
  native dev-client-build (`expo run:ios`) da den installerede binary var stale (manglede
  `react-native-webview` → `RNCWebViewModule`-crash ved boot; pre-eksisterende, ej vores kode).
- **Skive 5 (visuel afstemning):** iOS-sim-audit af eksisterende sub-skærme (Om slægten, Stamtræ,
  Slægtens våben, Persondetalje) mod v3-designet fandt dem **allerede pixel-tæt konforme** — de blev
  bygget til v3 i tidligere sessioner (delt `TopBar` + tokens). **Ingen substantielle ændringer nødvendige.**
  Godser/søg/slægtskab deler samme komponenter+afstamning (forventet konforme; endelig visuel pass
  bør ske på fysisk enhed mod live-data).
- **Udestår:** verifikation mod live-Supabase-data (sim-fetch fejler → SEED-fallback; kræver fysisk
  enhed, jf. memory `mobil-sim-rn-fetch-1005`) + merge/push. Se `docs/superpowers/{specs,plans}/2026-07-05-folgesvend-v3-*`.

## Generations-reparation af stamtræet — hul-reparation via slægtled (web+mobile, PROD-LIVE + merget, 2026-07-05)

Ny navigations-vej for de tidligste, ubeviste generationer: når aner-ringen i Kolonner-
stamtræet er tom (ingen bevist forælder), vises nu generations-naboerne fra samme linjes
forrige slægtled som **ubeviste kandidater** (stiplet/amber, "muligt slægtled"-tag,
slægtled-header, kuld-gruppering). Klik re-ankrer — skriver **aldrig** en kant.

- **Datalag (PROD-LIVE):** `segment.py` fanger nu bogens dobbelt-nummererede slægtled
  ("Første (tolvte)") → `slaegtled_lokal`/`slaegtled_gennem` + `kuld` på `person_external_id`
  (3 additive kolonner + trigger-hærdning så generation/kuld-UPDATE ikke regenererer
  `visning_*`). Deterministisk backfill (ingen LLM): `change_set 20` (fortrydbar),
  **591/591 lokal-dækning**, join på `(source_id, linje, nr)`, fail-closed source-valg,
  suffix-variant-assert, data-aware idempotens (overlever `--force-reset`), wiret reload-
  durabelt i `post_load_fixup.R` (subproces-isoleret). Conrad V-1=(1,12)/III-58=(12) valideret
  som founder-bro. Migration advisor-ren.
- **App-lag:** ren `buildGenCoords`/`previousAncestorGen` (founder-krydshop via `parent_lineage_id`,
  fail-closed) → parametriseret `genCoords` i den delte `buildDirection`-bygger (web `tree.ts` +
  mobil `selectors.ts`, byte-identisk). Source/lineage-scoped kandidat-match.
- **Proces:** 11 TDD-tasks m. per-task-review, 5× `/simplify`, samlet dual-review (Claude opus +
  Codex) → ingen Critical, write-invariant bekræftet af begge, 7 fund rettet (F1-F7) + re-review.
  web 189/189, mobil 304/304. Merget til main efter ren integration med geo-kort-UI-featuren.
- **v2 (dok. spec §12b):** founder-hop over flere linje-niveauer + active-line-kontekst for ring-valg
  (begge ureachable i nuværende single-source-data). **Udestår:** empirisk UI-verifikation
  (web-browser + mobil-enhed) mod live-data. Se `docs/superpowers/{specs,plans}/2026-07-05-generations-reparation*`.

## Mediehåndtering — Slice 0h: runtime-fix + slet/afkobl + objekt-foto (2026-07-05)

Tre ting i forlængelse af Slice 0g, udløst af brugerens egen prod-test af upload-featuren:

- **Reel bug fanget ved runtime-verifikation (rettet på begge platforme):** `submitChange`
  kaldte aldrig `red_bekraeft_media_upload` efter `red_upload_media` — uploads sad derfor
  fast som `upload_status='kladde'` for evigt (aldrig synlige efter gating). Brugeren
  uploadede 3 rigtige testbilleder (Conrad/Anna Sophie Reventlow-portrætter) mod prod, som
  afslørede fejlen; rettet, og de tre rækker flyttet til `'klar'` via det nu-virkende RPC-kald
  (ikke en rå UPDATE — change-log intakt). Præcis den slags fejl unit-tests ikke fanger, fordi
  `buildRpcCall` testes rent/netværksfrit og selve netværkskæden aldrig eksekveres af nogen test.
- **Slet/afkobl billede (bruger-anmodet):** to distinkte, bevidst forskellige handlinger.
  *Afkobl* ("Fjern") genbruger det eksisterende generiske `red_slet_relation`-RPC uændret —
  den sletter kun selve `afbildet`-relationen (+ evidens), rører hverken `media`-rækken eller
  Storage-bytes, så mediet kan stadig være tilknyttet andre. *Slet billede* er et nyt, lille
  RPC (`red_fjern_media`) der sætter `upload_status='fjernet'` — elegant fordi
  `media_rettigheder_ok` allerede kræver `upload_status='klar'`, så et fjernet billede
  automatisk forsvinder fra al anon/auth-synlighed uden ny RLS-politik, og `media` har
  allerede versionerings-triggeren (`trg_log_media`), så handlingen er gratis fortrydbar via
  den eksisterende redaktionelle historik. Storage-bytes røres aldrig → Supabases
  `storage.protect_delete()`-beskyttelse kommer aldrig i spil. En ægte hård sletning
  (fjerne bytes fra Storage) er bevidst IKKE eksponeret i redaktør-UI'et — forbliver en
  sjælden, manuel admin-handling.
- **Objekt-foto-upload (gods/våben):** samme upload/galleri-mønster som person-portrætter,
  nu også for `estate`/`coat_of_arms` via `red_upload_media`s eksisterende `p_objekt_type`-gren
  (fandtes allerede server-side, kun UI manglede). Web: ny delt `renderMateriale()` i
  `Redaktion.tsx` bruges af både person-editoren og `renderGenericEditor()` (estate/arms).
  Mobile: ingen generisk entitets-detail-editor findes endnu, så en bevidst minimal,
  selv-mærket "ikke en fuld editor"-skærm (`entitet/materiale.tsx`) blev tilføjet, nået via
  tappbare gods/våben-rækker i `entitet/[type].tsx`; galleri + upload-sheet delt med
  person-editoren via nye `MediaGallery`/`MediaUploadSheet`-komponenter.
- **Arbejde udført i separat worktree** (`.claude/worktrees/media-slet-objektfoto`,
  branch `feat/media-slet-objektfoto`) efter brugerens ønske.
- **`/simplify` (4 agenter parallelt) anvendt — 4 reelle fund, alle rettet:**
  (1) *simplification* — web's `run()` opdaterede kun objekt-editorens medie-refetch-
  betingelse til at inkludere de nye `fjernMedia`/`sletRelation`-arter, men glemte
  person-editorens parallelle `skipMedia`-betingelse (stadig kun `!== 'uploadMedia'`) — reelt
  fund, ikke bare stil: ville have efterladt et lige-fjernet billede synligt i galleriet.
  Rettet ved at udlede begge fra samme `mediaChanged`-boolean.
  (2) *reuse* — mobile duplikerede hele galleri-markup'en (thumb + status + Fjern/Slet-knapper)
  og tre style-objekter mellem person-editoren og den nye objekt-skærm, i stedet for at dele
  den som web gjorde via `renderMateriale`; udtrukket til en ny delt `MediaGallery`-komponent
  (og en `CenterMsg`-komponent, der samtidig lukkede en allerede-eksisterende 3-vejs
  duplikering af "Henter…/fejl"-beskeden på tværs af person-editor og entitetsliste).
  (3) *efficiency* — ingen fund (agenten bekræftede den nye `mediaFromRelPairs`-hale er en
  reel dedup, ikke ekstra I/O; de to nye `useEffect`'er er korrekt gensidigt udelukkende).
  (4) *altitude* — reelt datahazard: `red_bekraeft_media_upload`s ubetingede
  `UPDATE ... WHERE id=p_media_id` kunne i teorien genoplive en blødt-slettet
  (`'fjernet'`) række til `'klar'` igen ved et forsinket/gentaget bekræft-kald (ikke nået via
  nuværende app-flow, men RPC'et bør ikke være afhængigt af det). Hærdet med
  `AND upload_status <> 'fjernet'` i WHERE-klausulen, anvendt til prod via MCP samme dag.
  Mindre fund også rettet: hoistede en pr.-række-genberegnet konstant i mobile, og udtrak
  web's 3× gentagne `entity==='estate'||'arms'`-tjek til en delt `HAR_OBJEKT_MATERIALE`-Set
  (spejler mobiles `HAR_MATERIALE`). **Bevidst sprunget over:** en SQL-verify-test for
  `red_fjern_media`/guarden i `db-verify-media.sql` — filens etablerede mønster er specifikt
  scopet til RLS-tests uden redaktør-kontekst (`SET LOCAL ROLE anon/authenticated`); en
  RPC-kaldende test kræver JWT-claim-impersonering, som ikke passer den etablerede fil-kontrakt.
  tsc + 272/272 jest (mobile) + tsc + 155/155 vitest + build (web) alle grønne efter fixene.
- **Udestår:** samme kendte gap som Slice 0g — ingen automatiseret runtime-verifikation af
  selve slet/afkobl/objekt-foto-UI'en (ingen browser-driver/iOS-simulator-tap-værktøj i
  repo'et); "løse billeder"-admin-oversigt og rettigheds-workflow-UI (`red_set_media_rettigheder`)
  forbliver separate, ikke-startede opgaver.

## Mediehåndtering — Slice 0g: redaktør-upload porteret til web (2026-07-05)

Samme redaktør-portræt-upload som mobile (se ovenfor), nu også i web-arbejdsbordet
(`web/src/Redaktion.tsx`) — bruger-anmodet efter at have opdaget web kun havde en generisk
læse/forslag-"Medier"-fane, intet reelt upload. Browser-nativt: et `<input type="file">`s
`File`-objekt uploades direkte til `supabase.storage` (intet `expo-file-system`-ækvivalent
nødvendigt). Ny "Materiale"-sektion i person-editoren, ny `web/src/data/mediaUpload.ts`
(`buildStoragePath`/`performUpload`), ny `Change`-art `uploadMedia` i `redaktionWrite.ts`,
ny `fetchRedPersonMedia` i `redaktionRead.ts` (adskilt fra `data/media.ts`s offentlige,
RLS-begrænsede `fetchPersonMedia` — redaktøren skal se `kladde`/spærrede egne uploads).
- **Rolle-gating, web-specifikt:** web's skrive-lag har (modsat mobile) en rolle-baseret
  fallback til `red_suggest` for ikke-redaktion. Upload kan IKKE degradere til et forslag
  (intet ejerskab af fil-bytes) — gated to steder: UI'en skjuler knappen for ikke-redaktion,
  OG `submitChange` afviser eksplicit hvis kaldet alligevel ville route til `red_suggest`.
- **`/simplify` (4 vinkler) anvendt:** (1) reuse — mindre, accepteret duplikering af en
  5-linjers relations-query-form ift. `data/media.ts`s `fetchMediaByRelation` (sprunget over:
  ægte genbrug kræver at omstrukturere en delt, allerede-testet offentlig modul for
  marginal gevinst — samme afvejning som mobile allerede har); (2) simplification — foldede
  signering ind i `fetchRedPersonMedia` selv (som `media.ts`s eget `loadMediaItems`-mønster)
  i stedet for en separat `mediaUris`-state + `useEffect` med kun ét kaldested (mobile beholdt
  sin tilsvarende to-trins-opdeling, fordi `useMediaUris` der er en reelt genbrugt hook på
  tværs af flere skærme — web havde ingen sådan begrundelse); (3) efficiency — medie-refetch
  var føjet ind i den allerede eksisterende "genindlæs ALT efter enhver gemt ændring"-liste;
  nu kun ved en faktisk `uploadMedia`-ændring (ny `loadPerson(id, {skipMedia})`-parameter);
  (4) altitude — en `uploadMedia`-ændring der (fejlagtigt eller pga. rolle-skift) falder
  igennem til `red_suggest` ville serialisere et rå `File`-objekt til `'{}'` og rapportere
  falsk succes; `submitChange` afviser nu eksplicit før det kan ske (bekræftet: DB/RLS er
  den reelle autoritetsgrænse, UI-gaten er kun UX — statisk-import-valget for
  `mediaUpload.ts` blev også bekræftet korrekt, ingen native afhængigheder på web modsat mobile).
  tsc + 152/152 vitest + build alle grønne efter fixene.
- **Udestår:** samme som mobile — objekt-foto-upload-UI (estate/våben), og reel browser-
  runtime-verifikation (ingen browser-driver i repo'et, kun tsc/test/build).

## Mediehåndtering — Slice 0g: redaktør-upload (mobile, 2026-07-05)

Sidste stykke af Slice 0's "0f"-punkt: portræt-upload fra redaktør-person-editoren
(`mobile/src/app/redaktion/person/[id].tsx`). Nye dependencies `expo-image-picker`
(`~56.0.19`) + `expo-file-system` (`~56.0.8`), installeret via `npx expo install` —
begge SDK-56-versionerede docs læst FØR kode (mobile/AGENTS.md-mandat); brugte SDK 56's
nye `File`-klasse (`.bytes()`) i stedet for den deprecated `readAsStringAsync`.
- **Ny `mobile/src/lib/mediaUpload.ts`:** `pickImage` (biblioteksvælger m. tilladelses-
  request), `readFileBytes`, `buildStoragePath`, `performUpload` (læs+upload som én enhed).
- **`redaktionWrite.ts`:** ny `Change`-art `uploadMedia` → `red_upload_media`. To-fase-upload
  (bytes til Storage FØR RPC'en) sker KUN i LIVE, aldrig dry-run — ellers ville "Forhåndsvis"
  efterlade en rigtig fil i den private bucket. Dynamisk `import('../lib/mediaUpload')` i
  `submitChange` holder `buildRpcCall` netværks-/native-fri til test.
- **`redaktionRead.ts`:** ny `fetchPersonMedia` (relation→media-join, samme mønster som
  `fetchPersonFamilie`).
- **UI:** ny "Materiale"-sektion + `MediaUploadSheet` i person-editoren (vælg billede →
  slags/titel/må-publiceres → delt dry-run/LIVE-flow via `SkrivePreviewSheet`).
- **`/simplify` (4 vinkler) anvendt:** (1) `fetchPersonMedia`s media-query manglede
  `getAll`-wrapping ift. filens etablerede mønster — rettet; (2) `PersonMedia.relationId`
  blev beregnet men aldrig brugt af UI'en — fjernet (YAGNI, tilføjes når en slet/erstat-
  handling faktisk får brug for den); (3) `refreshMedia()` kørte ubetinget efter ENHVER
  gemt ændring i editoren, ikke kun upload — nu gated på `pending?.art === 'uploadMedia'`;
  (4) selve Storage-uploadet sad i `redaktionWrite.ts` og læste stien tilbage fra det
  allerede-byggede (utypede) RPC-args-objekt — flyttet til `mediaUpload.ts`s nye
  `performUpload`, kaldt direkte med payload-værdierne. Sprunget over: en 3. kopi af
  pille-vælger-mønstret (ville kræve refaktorering af BarnSheet/UnionTypeSheet uden for
  diffen); objekt-foto-grenen i `buildRpcCall` (ingen UI-kalder endnu, men RPC'en
  understøtter det og der er en unit-test — bevidst dækning, ikke spekulativ kode).
  tsc + 269/269 jest + lint alle grønne efter fixene.
- **Udestår:** objekt-foto-upload-UI (estate/coat_of_arms, samme RPC-gren findes allerede);
  runtime-verifikation på device/simulator (ingen fysisk enhed tilgængelig i denne session).

## Mediehåndtering — DB/RLS-lag LIVE i prod (Slice 0, 2026-07-05)

Kørt direkte mod prod (`xjnvdhajfyrcytatnzos`) via Supabase MCP fra en maskine med adgang —
runbook-Trin 1+2 anvendt som to navngivne, sporede migrationer (`mediehaandtering_slice0_schema`,
`mediehaandtering_slice0_rls`), verbatim delta fra `db-migrations.sql`/`db-rls.sql`. `media`-bucket
(privat) var allerede oprettet af brugeren (Trin 3).
- **Verificeret:** Task 8 (afbildet-gating) + Task 12 (rettigheds-gating + storage-mapping) kørt
  direkte mod prod med negative test-ID'er, selv-oprydende — begge OK.
- **Task 12b (storage.objects-politikker) IKKE funktionelt afprøvet mod prod:** kræver
  `SET LOCAL storage.allow_delete_query='true'` for at omgå Supabases `protect_delete`-trigger
  til testens egen oprydning — auto-mode-klassifikatoren blokerede dette korrekt som en
  sikkerheds-bypass på en produktions-tabel, i tråd med brugerens eksplicitte forsigtigheds-krav.
  Verificeret i stedet **read-only** via `pg_policies`: alle 5 forventede politikker
  (`media_obj_anon/auth/redaktion/write/update/delete`) findes med nøjagtig de `qual`/`with_check`-
  udtryk koden tilsigter. Reel end-to-end-funktionstest af disse politikker udestår (kræver enten
  brugerens eget samtykke til delete-bypasset, eller en rigtig fil uploadet via Storage API/UI).
- **`get_advisors(security)` efter DDL:** 8 nye medie-funktioner udløser samme
  "SECURITY DEFINER public-exec"-advarsel som 32 allerede eksisterende `red_*`-RPC'er (etableret
  mønster — adgang håndhæves internt via `current_rolle()`, ikke via GRANT). Ingen nye huller.
- **Ny divergens fundet lokal-stub vs. rigtig Supabase:** vores lokale Postgres-testklynge
  (bootstrap.sql) har ingen `storage.protect_delete()`-trigger, så `db-verify-media.sql`s Task 12b
  passerede lokalt men ville fejle uændret mod rigtig Supabase. Filen er endnu ikke opdateret til
  at håndtere dette (kræver en bevidst bruger-beslutning om delete-bypasset, ikke en stille fix).

## Mediehåndtering — code-review-fixes (Slice 0, 2026-07-04)

High-effort `/code-review` (5 finder-vinkler) på Slice 0-diff'en fandt 10 fund; alle rettet:
- **#1 (sikkerhed) `red_upload_media`:** afviser nu `p_objekt_type='person'` i objekt-grenen —
  ellers kunne en omvendt `media→person afbildet`-relation omgå GDPR-gatingen (schema.sql + db-migrations.sql).
- **#2 (web fejl-isolation):** `fetchPersonMedia`/`fetchObjectMedia` er nu selv-tolerante (try/catch → []),
  så en medie-/storage-fejl ikke længere blanker hele personpanelet/våben-listen.
- **#3 (portræt):** `pickPortrait` normaliserer `slags` (case/trim) i web+mobile; mobile vælger portræt
  blandt *signerbare* medier (ingen permanent placeholder når første medie fejler signering).
- **#4 (test):** ny `db-verify.sql` Task 12b udøver de faktiske `storage.objects`-politikker under
  `SET LOCAL ROLE anon`/`authenticated` (ikke kun helper-kald) — springes over uden `media`-bucket.
- **#5 (efficiency):** `fetchObjectMedia` batchet til array-signatur (`Map<objektId, MediaItem[]>`);
  `fetchArms` gik fra N×3 til én relation+media+sign-triade.
- **#6 (session-læk):** mobile signed-URL-cache ryddes ved `onAuthStateChange`.
- **#7:** `red_opret_media` giver domæne-fejl ved sha256-dublet (ikke rå 23505).
- **#8:** `ArmsView` vælger første *signerbare* billede (ikke blindt `media[0]`) + fast .82-aspekt.
- **#9:** `media_obj_update`-storage-politik fik `WITH CHECK`.
- **#10 (vocab):** `licens`/`kildehenvisning`/`gengivelsestilladelse` (faktatype), `rettighedshaver` (rolle),
  nyt `media_rettigheder_status`-scheme tilføjet `vocab.json`.
- **Ryddet/afvist:** id-alloc-race (accepteret husstil), RPC schema↔migrations-mirror (konvention),
  transient-placeholder (selv-heler), "eksisterende billeder forsvinder" (media-tabel tom i prod + fail-closed tilsigtet).
- **Re-verificeret:** hele SQL-kæden lokalt (Task 8/12/12b grønne, #1+#7-guards rejser); web tsc+147+build;
  mobile tsc+264 (4 nye pickPortrait-tests).

**`/simplify` (4 vinkler) oven på fixes:**
- **Altitude (sikkerhed):** GDPR-retnings-guarden løftet ind i `red_relation`-primitiven (afvis
  `afbildet` med person på objekt-siden) — lukker fail-open for ALLE kaldere, ikke kun `red_upload_media`.
  De to gating-dimensioner komponeret i `media_synlig_anon`/`media_synlig_auth`, delt af media-tabel-
  OG storage.objects-politikkerne (ingen split-brain-drift, ét objekt→media-opslag pr. række).
- **Reuse/efficiency:** web `signPaths` fik mobile's TTL-cache + `onAuthStateChange`-clear (ingen
  re-signering/billed-re-download pr. visning); `MediaThumb` flyttet til `components/primitives.tsx`.
- **Altitude/simplification:** web `fetchPersonMedia`/`fetchObjectMedia` samlet i én retnings-parametriseret
  `fetchMediaByRelation`; mobile signable/portræt/galleri konsolideret i en `usePersonMedia`-model-hook;
  `firstSignable`-helper delt i ArmsView; `red_set_media_rettigheder` 3 IF-blokke → én VALUES-løkke;
  `fetchEstateInfo` kører nu medie-fetchen samtidig med narrativ/sted-kæden.
- **Skippet (bevidst):** stribet-placeholder-ekstraktion (præeksisterende), `red_upload_media`-dobbelt-gate
  (tilsigtet fail-fast + change-set-label), render-memoization (negligibel ved nuv. datastørrelser).

## Mediehåndtering — DB/Storage/RLS-fundament (Slice 0, 2026-07-04)

Første skive af den samlede medie-design-session (`CLAUDE.md` §6.6/§9, udskudt "samlet,
ikke stykvis"). **Kun DB-laget** i denne omgang; frontend (portræt/objekt-visning,
redaktør-upload) og bulk-import følger som senere slices. Fuld plan i
`docs/superpowers/plans/2026-07-04-mediehaandtering.md`.

**Designprincip:** fysisk byte-metadata → kolonner på `media` (eneste legitime "fedning"
af den tynde tabel); semantiske links → `relation` (`afbildet` findes allerede);
rettigheds-*dokumentation* → `fact` på `subjekt_type='media'`; publikations-*gating* →
kontrol-kolonne (som `person.levende`/`privat`).

- **`media`-skema udvidet** (`schema.sql` + idempotente ALTER'er i `db-migrations.sql`):
  storage-metadata (`bucket`, `storage_path`, `mime_type`, `byte_size`, `bredde`, `hoejde`,
  `sha256`, `original_filnavn`, `upload_status`) + unikke indekser på `(bucket,storage_path)`
  og `sha256`. To-fase upload: række (`'kladde'`) → bytes → `'klar'`.
- **Rettigheder fra dag 1:** `maa_publiceres BOOLEAN DEFAULT false` (fail-closed) +
  `rettigheder_status`. To **ortogonale** gating-dimensioner: GDPR-person-gating (fandtes)
  + ny copyright/publikations-gating. Begge skal opfyldes for offentlig visning.
- **RLS** (`db-rls.sql`): nye SECURITY DEFINER-helpers `media_rettigheder_ok` (kun
  `maa_publiceres AND upload_status='klar'`) + `media_id_for_object` (objekt→media-mapping).
  De tre `media`-tabel-politikker udvidet med rettigheds-gating. **Én privat bucket `media`**
  + `storage.objects`-politikker der spejler media-stakken (signed URLs, ikke offentlige URLs
  — begge dimensioner er tilbagekaldelige). Forældreløst objekt → fail-closed.
- **RPC'er** (`schema.sql` + `db-migrations.sql`, husstil: SECURITY DEFINER, `current_rolle`-
  gate, `begin_change_set`, `max(id)+1`): `red_opret_media`, `red_bekraeft_media_upload`,
  `red_upload_media` (media + `afbildet`-relation i ét change_set via re-entrant B7),
  `red_set_media_rettigheder`. Tilknytning af eksisterende media = eksisterende `red_relation`.
- **Verify:** `db-verify.sql` Task 8 opdateret (fixturer sætter rettigheds-felter så afbildet-
  testen isoleres) + ny **Task 12** (rettigheds-gating + storage-mapping). **Empirisk verificeret
  LOKALT:** hele kæden `schema → db-migrations → db-rls → db-verify` kørt mod en frisk Postgres 16
  med Supabase-stub (roller/auth/storage); begge medie-tasks grønne under faktisk RLS (rolle `anon`).
- **Udestår (bruger-gatet):** anvendelse til prod (migration + `db-rls.sql` + bucket-oprettelse);
  vocab-seed for rig rettigheds-dokumentation (Slice 1); redaktør-upload (Slice 0g).

**Frontend read-path (web + mobile, samme session):**
- **Web** (`web/src/data/media.ts` nyt): signed-URL-helper (`createSignedUrls`, batch, 600s) +
  `fetchPersonMedia` (person→media afbildet) + `fetchObjectMedia` (media→objekt). `fetchPersonDetail`
  udvidet med `media`; portræt i `DetailPanel` (fald tilbage til placeholder) + "Materiale"-galleri;
  objekt-billeder i `ArmsView` (hovedvåben + varianter) og `EstatesView`. Delt `MediaThumb`
  (klik → fuld signed URL i ny fane). tsc + 147 web-tests + build grønne.
- **Mobile** (`mobile/src/lib/media.ts` nyt): `signPaths` (TTL-cache) + `useMediaUris`-hook +
  `pickPortrait`. **Rettet latent bug:** `buildAux.mediaBy` nøglede på `m.person_id` (kolonne findes
  ikke → altid tom); nu koblet via relation person→media `afbildet` (2 nye enheds-tests).
  Header-portræt + Materiale-galleri (`expo-image`, allerede installeret) i `person/[id].tsx`.
  tsc + 260 mobile-tests grønne. **Empirisk device-verifikation udskudt** (RN-sim-fetch-bug,
  se memory `mobil-sim-rn-fetch-1005`) — kræver prod-migreret base + fysisk enhed.

## TNG-analyse opfølgning + backlog-prioritering (2026-07-03)

Fuld gennemgang af `jr_tng_reventlow.sql` (alle 37 `CREATE TABLE`-blokke + reelle
rækketal via quote-aware parsing, ikke kun stikprøver som juni-analysen). Nye fund
tilføjet som §7 i `docs/tng-reventlow-analyse.md` (git-ignoreret, levende-data):
foto-regionmarkering/albums/event-scoped medielink (46/5/119 reelt brugte rækker),
`frel`/`mrel` er per-forælder ikke pr. familie (44 reelle adopted/foster-rækker),
gemte rapporter reelt brugt 193 gange, finkornet TNG-rettighedsmodel som RLS-
reference. Status opdateret: barn-rolle-vokabular, `person.privat` og
`citation.citat_tekst/citat_dato` (alle fra juni-analysen) er allerede rettet i
schema.sql.

**Bruger-prioritering (§8):** DNA **afvist** (ikke udskudt). Foto/medie-rigdom
**udskudt samlet** til én fælles design-session (ikke stykvis). Gemte rapporter/
smart-lister = **næste fokus**. Navnepartikel ("von"/"af") udskudt. **Nyt,
ikke-designet krav rejst i samme samtale:** flersproget stamtræ (tysk/svensk/norsk/
engelsk) — kræver egen brainstorm om UI-i18n vs. indholds-i18n og hvor oversættelse
lander i evidenslaget/`narrative`. Se `docs/decisions.md` + `CLAUDE.md` §9.

Ingen kodeændringer denne session — kun dokumentation/prioritering.

## Flere narrativer pr. person — udgave-nøglede narrativer (DB + web + mobile, 2026-07-03)

En person kan nu bære **én biografi pr. DAA-udgave** (`source`) i stedet for præcis én. Spec +
dual-review + plan i `docs/superpowers/{specs,plans}/2026-07-03-*` og `docs/reviews/18-*`.
Implementeret på feature-branch `feat/flere-narrativer-per-person`; **prod-cutover udskudt** til
koordineret merge + web-deploy (RPC-DROP er en cross-client breaking change — se decisions).

**DB.** `red_upsert_narrativ` nøgles nu på `(subjekt_type, subjekt_id, source_id)` (var: første
række by id). Ny additiv `source.aar SMALLINT` bærer udgave-kronologi (source-id ≠ kronologi, og
`source.udgave` er upålidelig fritekst). `red_opret_kilde` udvidet med `p_aar`. Gamle 4-arg-
signaturer droppes eksplicit (undgår PostgREST-overload-tvetydighed). `side = COALESCE(p_side, side)`
så en udeladt side ikke slettes. Tabellen selv var uændret (flere rækker pr. person var altid lovligt).
Verificeret lokalt mod `daa_test`-prod-kopi: to udgaver = to rækker, re-upsert bevarer side,
**fortryd er per narrativ-id** (fortryd af udgave B lader udgave A urørt), 4-arg back-compat.

**Delt selector.** `pickPreferredBio` (ren, spejlet identisk i web+mobile) vælger den foretrukne
offentlige biografi pr. subjekt: `aar DESC NULLS LAST, source_id DESC, narrative_id DESC`, filtreret
til `slags='DAA-udgave'` (ingen vilkårlig TNG-stub-fallback). Bruges af begge læsere.

**Web-redaktør.** Udgave-faner under "Narrativ · biografi" + "+ Ny udgave" (vælg eksisterende kilde
eller opret DAA-udgave). textarea/privat/side binder til aktiv udgave; Gem sender `p_source_id`.

**Mobil-redaktør (minimal, obligatorisk).** Read henter `source_id`, Gem sender `p_source_id`
(default 1) → knækker ikke af RPC-DROP. Single-narrativ-UI bevaret; faner er follow-up.

**Læsere.** Web `public.ts` + mobil `load.ts` vælger foretrukne DAA-udgave pr. medlem/person via
`pickPreferredBio` (deterministisk, i stedet for "første by id"/"første mødte"). Adfærd uændret i
dag (alle 591 narrativer = DAA source 1). Cross-medlem-concat (web founder-først) urørt.

**Tests:** web 124/124 (+`pickPreferredBio`, `mapNarrativer`, arg-buildere inkl. `opretKilde`),
mobil 257/257, tsc + build grønne. DB verificeret mod lokal prod-kopi + skema-shape-asserts i
`db-verify.sql`. FK-embed-formen (objekt, ikke array) bekræftet mod eksisterende prod-kode
(`joinEvidence`'s `citation→source(titel)`).

**Udestår (bevidst):** (1) **Prod-cutover** — migrationerne er kun kørt mod lokal `daa_test`; den
rigtige `DROP`-transition (gammel 4-arg → 6-arg) fyrer først ved koordineret merge + web-deploy.
(2) **Udgave-byline i læseren** er udskudt (source-metadata dropfiltreres i `public.ts`/`load.ts`;
kun værdi ved >1 udgave). Se spec §6.

## Redaktør: klikbar familie-navigation + fødsels/dødsår (web+mobile, 2026-07-03)

Redaktør-familieoversigten kan nu **navigeres** og viser mere kontekst. Merget til `main`
(`bffdfc2`) + pushet.

**Navigation.** Partnere, børn og forældre i familie-sektionen er nu klikbare og åbner den
pågældende persons redaktør-flade. Web: `setRecordId` (samme flade); mobile: `router.push`
(ny editor-skærm) — sidstnævnte genbruger nøjagtig `PersonRad`-primitiven der allerede drev
forældre-navigation. Ugemte narrativ-edits kasseres stille ved navigation, bevidst identisk med
person-listens eksisterende adfærd.

**Fødsels/dødsår.** Børn (og partnere) viser nu årstal i oversigten. Kilden er den allerede
loadede `model.byId[pid].years` (samme cache som navne-opslaget) — **ingen ekstra DB-query**.
Nyt `aar`-felt tilføjet `FamilieBarn`/`FamiliePartner` i read-laget (`mapFamilieRows`), spejlet
web+mobile for at holde "hold i sync"-kontrakten.

**Modellen urørt:** navigation er ren læsning; edit/slet gik i forvejen gennem de append-baserede /
fortrydbare `red_*`-RPC'er. Ingen invariant-brud.

**Verifikation:** web 112/112 + mobile 249/249 tests + tsc grønne; web build ok; ny
`redaktionRead.test.ts` (web) + opdateret mobil-test dækker år-propagering. iOS-simulator-
runtime-verifikation **udskudt til fysisk enhed** pga. et RN-fetch-miljøbug på simulatoren
(-1005 "network connection was lost" mens host-curl + sim-Safari når Supabase fint) — ikke en
fejl i ændringen. Se memory `mobil-sim-rn-fetch-1005`.

## TNG-QA Etape 3+4 + spøgelses-union-oprydning (2026-07-03)

Adresserede TNG-QA-rapportens 5 dato-uenigheder (Etape 3) + 10 manglende links (Etape 4).
Undervejs afdækkedes en **systematisk spøgelses-union-fejl** i data.

**Etape 3 — vores datoer stod fast (change_set 3):** alle 5 dato-uenigheder blev adjudikeret mod
DAA-kilden (narrativen) — vores `date_raw` matcher bogen i alle 5; TNG havde fejlene (1-10 år). I
stedet for korrektion blev TNG oprettet som `source` (id 2) + TNG's 5 datoer loadet som
**konkurrerende assertions** på død-fakta, med vores konklusion uændret blåstemplet (evidenslag §1).

**Etape 4 — 8/10 falske positiver:** V-1/IV-1's "manglende far" fandtes allerede via samme_som;
V-56/V-95 var allerede ægtefæller; QA-pipelinen traverserer bare ikke samme_som/stub-dubletter.
Reelt: **V-121-dedup** (change_set 4 — ægtefælle-stub 826 = samme som V-114/409, intra-slægt-ægteskab)
+ **I-103-grenen** var strukturelt ødelagt.

**I-103-gren-reparation (change_set 5):** loaderen havde skabt spøgelses-unioner mellem I-103 og hans
far (I-97) + 3 sønner, efterladt 10 børn (I-109-118) forældreløse, og moderen uoprettet. Bogen: "Gift
1673 med Maria Elisabeth von Buchwaldt til Tresdorf ... 10 børn". Genopbyggede fam 4 (bar det ægte
vielse-1673-fakta): oprettede Maria Elisabeth, tilknyttede de 10 børn, slettede 3 spøgelses-unioner.

**Spøgelses-union-oprydning (change_sets 6+7):** systematisk scan fandt **26 barnløse unioner** hvor et
barn var fejl-"gift" med sin egen far/ane (fx I-19 Johann m. far I-11; I-12/13/15 m. progenitoren I-1).
11 direkte-forælder + 15 ane-spøgelser slettet. Diskriminator: barnløs + begge interne + **navn≠ref**
(se nedenfor). Én kryds-linje-union (fam 11, I-112 m. III-79 Hinrich) bekræftet ÆGTE af bruger, bevaret.

**Rodårsag (dokumenteret, endnu ikke rettet i loader):** spøgelserne opstår når et barns mor-grupperings-
heading ("med X (se nr. Y)") bliver til en fake-`aegteskab` hvor `partner_navn` (moderen) og
`partner_ekstern_ref` ("se nr. Y" → en ane) er UENIGE; `load_daa.R` (~l.280) linker ref'en og ignorerer
navnet → barn "gift" med ane. **Guard (næste skridt):** afvis intern-ref-link når navnet ikke matcher
`partner_navn`. Et reload gen-skaber ellers alle 26 spøgelser. Alle 7 change_sets er fortrydbare.

## Børn af flergifte forældre knyttet til korrekt union (2026-07-03)

Loaderen hang tidligere ALLE børn af en flergift forælder på forælderens FØRSTE union
(`load_daa.R`, `fam <- fams[[1]]`), så børn af 2./3./4. ægteskab blev fejl-tilknyttet 1.
ægteskab. Generelt problem: 20 flergifte forældre, 65 børn berørt — fx alle Conrad de
Reventlows 10 andet-ægteskabs-børn (inkl. dronning Anna Sophie) lå på Anna Margaretha Gabel
i stedet for Sophia Amalia Hahn. Dataene til at rette det lå der hele tiden i hvert barns
`aegteskab_kontekst`.

**Loader (`load_helpers.R` + `load_daa.R`):** delt DB-fri matcher `match_barn_union()` — barnets
`aegteskab_kontekst` → rette union; partnernavn primær anker, ordenstal kryds-tjek, NA ved
uenighed/ukendt partner (gætter aldrig). Wired i child-loop via `recmap` (nøgle→rec); kun ved
2+ ægteskaber; uafklarede parkeres på partnerløs union frem for fejl-link. 34 testthat-tests.
Eksekveret write-frit mod alle 591 records via `--dry-run` (parkerede præcis 1: III-85).

**Prod-data (`fix_boern_multi_union.R`, samme matcher):** 64 børn flyttet, 1 parkeret, i ét
`change_set` (id 1, fortrydbart via `red_fortryd_change_set(1)`); idempotens-guard. Verificeret:
Conrad Gabel 6 / Hahn 10; 132 change-events (64×2+2+2 → intet barn tabt); kun family/family_member
berørt; acceptance-gate grøn (Anna Sophie nu på Hahn).

**III-85 (Detlef) — efterfølgende løst (`change_set 2`):** den automatiske parkering var her
et falsk-negativt. `aegteskab_kontekst` var en ekstraktionsfejl (indeholdt en fremmed persons
ægteskab "Margaretha von Rumohr"; Detlef døde som spæd og var aldrig gift). Bogens tekst: "af
første ægteskab med Catharina von Brockdorff" — moderen ER Brockdorff (Friedrichs 1. ægteskab).
Flyttet tilbage til fam 175 + park-union 380 slettet (`red_fortryd_change_set(2)`); kildefeltet i
`clean-v2.json` rettet så reload rammer rigtigt (matcher: idx 1 via begge). Læring: parkering
beskytter mod falske påstande, men et menneske med kilden er facittet.

## Redaktør-web-cohesion: v2-header + person-browse (2026-07-03)

Bragte redaktør-fladen (`web/`) i tråd med publikums-web-v2 (Følgesvend). Committet `91b7797` på
`feat/samme-som-collapse`; header-ændringerne ført både i design-mockuppen og den kørende app.

**Header (`design/project/Reventlow-redaktion.dc.html` + `web/src/Redaktion.tsx`):** DAF-logo-lockup +
"Danmarks Adels Aarbog" + mono "Redaktion · Dansk Adels Forening" (erstatter R-firkant + "Redaktion ·
Reventlow"); slægt-chip m. crest-ring + "Reventlow ▾" (verbatim fra web-v2); header-mål 66px/gap 22/
padding 0 26px; mockup-link "Åbn publikumsvisning" → web-v2 (v1→v2).

**Person-liste (spejler Følgesvend §9.1/§9.2):** A–Å grupperet liste + alfabet-hop, sortér navn/fødeår
(`RedPerson.born`, aldrig dødsår), linje-filter som chips fra `model.lineage` (filtrerer KUN listen —
redaktør har intet stamtræ at hoppe fokus i). `buildBrowse` generaliseret strukturelt (`BrowsePerson`)
så samme testede motor driver både `ModelPerson` og `RedPerson` via et `name`-alias; id-rummene flugter
fordi redaktør-modellen loades `collapse:false`. Ikke-person-entiteter beholder den flade søgeliste.

**/simplify (4 parallelle agenter):** `personBrowse` gated til person-entiteten (ellers null — sparer en
900+-personers browse ved hvert tastetryk under andre entiteter); to næsten-ens række-renderere gen-forenet
til én `listRow`-helper; `browseInput`-memo inlinet; memo-dep smalnet til `lineage.byPerson`. Udskudt (uden
for diff): udtræk delt `LinjeChip`/`<BrowseControls>` på tværs af Følgesvend+Redaktion.

**Verifikation:** `tsc` rent · 94/94 web-tests (18 browse) · prod-build OK. **Ikke** visuelt/runtime-verificeret
i browser (ingen browser-driver i repo'et).

## Redaktionel samme_som-linking implementeret + DB live i prod (2026-07-02)

Redaktør-funktion til at markere to `person`-poster som samme fysiske person (producenten til det
allerede-live collapse). Fuld cyklus: brainstorm → 3× Codex-review (design+spec) → 7-task TDD-impl → /simplify.

**DB (LIVE i prod, ende-til-ende-verificeret):** `enforce_samme_som_invariants`-**trigger** (BEFORE INSERT
på `relation`) håndhæver graf-invarianterne (self-link, unik sink/ingen multi-sink, ingen re-root) for ALLE
insert-veje — ikke kun RPC'en (Codex-3-fund: en RPC-lokal check kan omgås af `red_relation`/undo/load/manuel).
`red_samme_som` (evidens-komplet wrapper: relation+assertion+afklaret-conclusion, advisory-lås, idempotent) +
`red_fjern_samme_som` (komplet evidens-slet via delt `_delete_relation_evidence`-helper) + `red_relation`
afviser `rolle='samme_som'`. Anvendt via MCP `apply_migration`; verificeret mod prod med rollback-DO-blok
(opret/idempotens/G3-multi-sink/self-link/fjern) — 0 muterede rækker, 2 rigtige links intakte.

**App (web+mobile spejlet, testet):** `sammeSom`/`fjernSammeSom` Change-arter, `fetchSammeSomLinks` +
retnings-mapping, rådgivende `previewSammeSom` (kører collapse med hypotetisk kant), og UI i person-editorens
relations-sektion ("Samme person"-liste + fjern + "Marker som samme person" → PersonPicker → retningsvælger +
pre-flight-hint → dry-run/LIVE). Mobile 247, web 94, tsc rent.

**Codex-fund (3 runder, alle løst):** invariant → trigger (H1); enten-retning skjuler re-root → modsat-retning
afvist, re-root=fjern+opret (H2); slette-orden fejler på citations → genbrug komplet sekvens (H3); pre-flight
ikke-autoritativt (RLS-datasæt-afvigelse); evidens-kontrakt (valgt_assertion_id/blaastemplet_af); concurrency
→ advisory-lås; `max(id)+1`-race = arvet codebase-begrænsning (bruger-accepteret v1). /simplify: delt
delete-helper + fjernet død G5-trigger-walk. Spec: `docs/superpowers/specs/2026-07-02-redaktionel-samme-som-linking-design.md`.

**Udestår:** manuel live-verifikation af UI'et (web-browser + Expo).

## Stamtræ: Kolonner-visning + bidirektionel aner/efterkommere (web + mobile) (2026-07-03)

Stamtræets **Kolonner-visning (variant B)** færdiggjort og udvidet til begge retninger, i
**både web og mobile**.

**Trin 1 — Kolonner på web (lukker item 8 fra web-v2-porten):** segmenteret kontrol
Fokus/Kolonner + vandret-scrollende drill-down-kolonner (matcher mobilens eksisterende variant B).
Ren `buildTreeColumns` i `web/src/data/tree.ts`; drill-valg gennem historik-fri `onFocus` (adskilt
fra `onPick` så dyb drill ikke fylder tilbage-stakken). `/simplify` (4 fund anvendt) + advisor.

**Trin 2 — bidirektionelle kolonner (aner + efterkommere):** fokus er nu et fast **anker** i
midten; aner folder ud til venstre (Forældre → Bedsteforældre → Oldeforældre → Tipoldeforældre →
**N× Tipoldeforældre**), efterkommere til højre (Børn → Børnebørn → …). Bilineal ane-drill via
`parentsByChild` (vælg forælder → dens to forældre). Delt retnings-parametriseret bygger
(`buildBidirectionalColumns` med visited-`Set`-cyklusguard + stabile `kind:depth`-keys), spejlet
web (`data/tree.ts`) + mobile (`data/selectors.ts`). Web parentsOf tilføjet; mobile genbruger sin.

**Tilstands-arkitektur:** web = lokal `useState` (`anchorId`/`up`/`down`) med **frontier-reset**
(kun yderste ane/efterkommer bevares ved fokus-skift — ellers ekstern nav → nulstil); mobile =
zustand-slice (`path` → `anchorId`/`up`/`down`), navigations-mutatorer nulstiller eksplicit, drill-
mutatorer bevarer ankeret. Auto-scroll: centrér anker + kompensér prepend (web `useLayoutEffect`;
mobile scroll-events). Variant A/C urørt.

**Codex-review af design-spec (1 BLOCKER + 5 SHOULD-FIX indarbejdet):** BLOCKER = reset måtte være
frontier-baseret, ikke fuldt medlemskab (ekstern nav til en mid-strip-node skal folde drillen);
plus rigtig cyklus-guard, kollisionsfri kolonne-keys, platform-specifik scroll, forældre-antal ej
antaget=2, dansk genealogisk label-kortform. Se `docs/superpowers/specs/2026-07-03-kolonner-aner-
efterkommere-design.md`.

**Verificeret:** web tsc + 109 tests + build; mobile tsc + 249 tests. **Web visuelt bekræftet af
bruger.** **Mobile empirisk verificeret i iOS-simulator mod prod-Supabase** (idb-drevet): bidirektionel
default (begge forældre), 3 niveauer ane-drill m. korrekte labels/chevrons, glidende up-scroll, og
samme_som-collapse gennem traverseringen (Conrad → Detlef). Descendant-drill på mobile ikke separat
gentestet denne session (barnløs fokus-linje), men samme mekanisme + web-verificeret.

## samme_som-collapse implementeret (web + mobile) (2026-07-02)

Frontend identitets-projektion: en person der optræder som flere DB-poster (linket via
afklarede `samme_som`-relationer) vises nu som ÉN person i søgning, person-visning og
slægtskabsfinder — i **både web og mobile**. 9-task plan (`docs/superpowers/plans/`)
implementeret TDD, dual-reviewet efter hvert logisk trin.

**Kerne (`collapseSameAs.ts`, spejlet web+mobile):** ren funktion der grupperer `samme_som`-
linkede id'er (union-find), vælger kanonisk = unik sink, **validerer og karantænerer** konflikter
(self-forælder/-ægtefælle, global cyklus, konkurrerende forældre, hard vital/køn-konflikt) på den
kombinerede projicerede graf via en **fixed-point-løkke**, fletter person-posterne (coalesce,
`years`-regen, `privat=OR`, konfidens-stærkeste kant-dedup) og omskriver alle graf-kanter til
kanoniske id'er FØR `buildModel`. Motoren (`buildModel`/`relationship`) er URØRT. Reversibel:
returnerer `canonicalIdById` + `mergedFrom` + `quarantined`.

**Integration:** `load.ts`/`model.ts` henter godkendte `samme_som` (relation + afklaret conclusion,
polymorf → to fetches + JS-match) og folder før `buildModel`. Alle person-id-bærende Aux-strukturer
kanoniseres; `linjeByPerson` er nu multi-linje. Rute/fokus/rel/mig-id'er resolves gennem alias-map
(inkl. `meId` ved read-site). Person-visningen viser multi-linje badge + proveniens-note
("Optræder i Aarbogen som …"). Redaktion collapser IKKE (ser separate DB-poster).

**Dual-review (7 kerne-fund + 3 integrations-fund, alle rettet):** Codex opgraderede to "defer"
til reelle silent-corruption-bugs (konkurrerende forældre maskeret af rejekteret gruppe →
fixed-point; konfidens-nedgradering ved dedup). code-analyzer fangede et meId-read-site-bug
(★ Dig-badge brød for foldede personer). Se `docs/reviews/16-samme-som-collapse-kerne.md`.

**Empirisk valideret mod prod:** de 2 eksisterende `samme_som` (Conrad III-58→V-1, Detlef
III-104→IV-1) er begge `afklaret`, cross-linje, konflikt-fri → folder rent; founder'en arver
sit forælder-link (der før manglede på founder-posten). Suiter: mobile 236, web 84.

**Udestår (manuel):** Expo-simulator + web-browser-verifikation af selve skærmene (navigation
via begge alias-ruter → samme samlede person + badge).

## DAA-reimport Etape 1+2, data-tab-genopretning, grundlægger-links, samme_som-design (2026-07-02)

**Etape 1 — loader/validate-hærdning (merget til main, pushet):** 9-task subagent-drevet
forløb (final-reviewet af Opus). Partner-dedup via `partner_ekstern_ref` (dry-run: 41 færre
dubletter); børne-løkke rewrite (15a/15b-opslag + observerbar logging af uopløste — kun 3
uopløste i hele stamtavlen); deterministisk `date_min/max` fra `date_raw` (+ floruit-spans);
`--dry-run` + RESET-guard (fail-closed) + `--force-reset`; frossen trin ③-prompt
(`references/extract-prompt.md`). Union-heuristik reverteret efter Opus-review (brugte
forkert kontekst-entitet, 0-impact). Suiter: R 181, validate 38, escalate 16.

**Data-tab-hændelse + Etape 2-reload:** Live-basen (`xjnvdhajfyrcytatnzos` — appen, R og MCP
peger alle her) var i en TIDLIGERE session overskrevet til 3 test-personer. Bruger godkendte
reset-reload af fuldt datasæt: `load_daa.R clean-v2.json --reset --force-reset` → **922
personer** (41 færre dubletter), cache regenereret, 70 levende. TRUNCATE CASCADE ramte også
`profiles`/`lineage`/`suggestion` → genoprettet (redaktør-profil for johan@reventlow.dk;
5 lineage-navne) i et durabelt, idempotent `post_load_fixup.R` (par-opslag på linje/nr =
reload-sikkert). Ryddet 32 orphaned `change_set` + 191 `change_event`.

**TNG-QA-måling (docs/reviews/tng-qa-rapport-2026-07-02.md):** manglende relations-links
**125 → 10** (Etape 1 genindvandt 92%), enig 177 → 288, 0 falske links. Bekræfter empirisk
at de manglende links var et linking-problem (bucket c=0), ikke et udtræks-problem — re-udtræk
var ikke nødvendigt. Rest: 10 kryds-linje-links (Etape 4) + 5 dato-uenigheder (fejl-attribueret
`date_raw`).

**Grundlægger-identitets-links:** Conrad de Reventlow (III-58↔V-1) + Detlef de Reventlou
(III-104↔IV-1) — samme person i to linjer — linket via `samme_som`-relation (evidenslag),
bekræftet via TNG-crosswalk. Løser samtidig 2 af de 10 manglende links.

**samme_som-collapse — design + plan (dual-reviewet, ikke implementeret):** frontend
identitets-projektion så en person med flere DB-poster vises som ÉN (søgning/person-visning/
slægtskabsfinder). Spec `docs/superpowers/specs/2026-07-02-samme-som-collapse-design.md`
(Codex-reviewet: valideret reversibel projektion, completeness-baseret GDPR, konflikt-karantæne).
Plan `docs/superpowers/plans/2026-07-02-samme-som-collapse.md` (9 tasks, web+mobile). **Klar til
implementering næste session.**

## Flere-forældrepar datafix (2026-07-01)
* **Bruger observerede** at personer så ud til at have flere forældrepar. Undersøgt:
  90 personer med beviseligt modstridende forældrepar, 163 fejlagtige `barn`-links i alt
  (af 559). Rodårsag: `load_daa.R`'s child-linje-fallback prøvede et upålideligt LLM-udtrukket
  `boern.linje`-felt FØR forælderens egen linje — når feltet var forurenet, matchede et
  genbrugt løbenummer nogle gange en helt anden gren/generation.
* **Rettet:** `load_daa.R:246-260` dropper nu `stated`-fallback helt, matcher
  udelukkende egen linje (så en gen-indlæsning ikke kan genskabe fejlen). Prod-data
  korrigeret ved SQL-sletning af de 163 spuriøse rækker (kørt som versioneret `change_set`
  #3, fuldt fortrydbart), lokal backup af `family_member` gemt i `work/`. 4 personer uden
  linje-match + 46 nu-forældreløse personer er sandsynligvis rescuable via en målrettet
  gen-kørsel af den fixede loader (ikke gjort her — kræver egen plan). Sideeffekt: løste
  også den tidligere kendte era-tie-break-fejl (børn født før forældre) fuldt ud.
  Se `docs/reviews/11-flere-foraeldre-datafix.md`.

## Versionering + hyperlinks — real-device Expo-verifikation + DB-bugfix (2026-07-01)
* **App-lag afprøvet på ægte iPhone-simulator mod rigtig prod-Supabase** (`idb`-baserede taps,
  ikke kun statisk `tsc`/jest). Konfirmeret empirisk: hyperlink-rendering/navigation,
  bio-klamp, MentionPicker insert-at-cursor, fortryd-flow, redo-knap på reversal-post.
  Konflikt-retry (B9-divergens) forbliver utestet.
* **DB-bug fundet + rettet:** `_version_upsert_row` (fortryd-restore-helper) manglede eksklusion
  af `GENERATED ALWAYS`-kolonner fra sin dynamiske `INSERT`/`ON CONFLICT`-kolonneliste —
  Postgres tillader slet ikke en eksplicit værdi for disse. Ramte `narrative.fts` (aktiv
  fuldtekstsøgning i prod, selvom CLAUDE.md §9 hævdede den var kommenteret ud — schema-drift).
  Konsekvens: fortryd fejlede hårdt for ENHVER tabel med en generated-kolonne. Transaktionen
  rullede korrekt atomisk tilbage (ingen delvis korruption), fundet + rettet + genverificeret
  ved en ægte LIVE-testskrivning + fortryd på en obskur testperson (godkendt af bruger).
  Migration anvendt til prod; `schema.sql`/`db-migrations.sql` opdateret.
* **UI-bug fundet + rettet (brugerfund):** dry-run-toggle-switchen i `redaktion/person/[id].tsx`
  havde omvendt polaritet ift. den identiske switch på Konto-/dashboard-skærmen — samme felt,
  modsat "til højre = sikker"-betydning afhængig af skærm.
* Se `docs/reviews/10-app-lag-hyperlinks.md` for fuld verifikations-log.

## Versionering + hyperlinks (App-lag, RN/Expo) — kode-komplet, dual-reviewet, IKKE Expo-kørt (2026-06-30)
* **Hyperlink-tokens i narrativ:** `mentions.ts` (parser/encoder, ren funktion, 17 jest-tests)
  + `NarrativRenderer` (klikbar visning, wrapper `Typography.Body` 1:1) + `MentionPicker`
  (@-mention-søgning, indsæt-ved-cursor i redaktør-editoren).
  Token-grammatik (spec §5.1): `[[type:id|tekst]]`, 10 fast entity-typer, `\|[]`-escape.
* **Redaktionel historik-skærm** (`redaktion/historik/[id].tsx`): change_set-liste m. "Fortryd"
  + en samlet døde-links-rapport (D1/D3). Fortryd ruter gennem den eksisterende
  `pending`+`SkrivePreviewSheet`-modal (dry-run/LIVE-bekræftelse) — IKKE et direkte
  `submitChange`-kald, som var en tavs no-op i dry-run (fanget proaktivt før review).
* **Dual-review (cycle 10, Claude+Codex):** H1 [HIGH] escape-asymmetri — `makeToken` eskaperede
  ikke `\` selv, så et label der ender på backslash fik scanneren til at sluge afgrænserens `]`
  og hele tokenet lækkede som synlig tekst. Min første fix-recipe (narrow scanner-regex) var
  selv FORKERT — Codex korrigerede til encode-siden (escape `\` i `makeToken`); empirisk
  verificeret med 7 round-trip-cases. H2 [MEDIUM] `reverteret`-feltet havde omvendt semantik
  (`reverterer_id` peger FRA den nye fortrydelse TIL den originale, ikke omvendt) — Fortryd-
  knappen forblev aktiv på allerede-fortrudte poster. M3 [MEDIUM, Codex-only fund] stille
  fejl-svælgning i `MentionPicker` umuliggjorde at skelne netværksfejl fra reelt nul personer.
  Se `docs/reviews/10-app-lag-hyperlinks.md`.
* **`/simplify`:** 6 behavior-preserving cleanups (NarrativRenderer→Body-wrapper, dødt
  TYPES-sæt + dead defensiveness i mentions.ts, `erFortrydKonflikt`-ekstraktion + regressionstest,
  unødig Number/String-tur-retur fjernet, `useRef` i stedet for `useState` til cursor-position).
* **Verifikation: `tsc --noEmit` 0 fejl, jest 197/197 grøn.** Det er taget for hvad det er — det
  dækker rene funktioner og mappere, IKKE render/interaktion (cursor-indsætning i `TextInput`,
  nested-`Text`-clamp, `Alert`-flow). **Ikke Expo-kørt i denne session** (intet device/simulator
  tilgængeligt) — se manuel punch-list i review-dokumentet, §"Manuel Expo-verifikation".
  Vigtigst deri: eksisterende narrativer i basen har INGEN `[[...]]`-tokens endnu (funktionen
  er ny), så `NarrativRenderer` over LIVE-data i dag tester reelt kun plain-text-fallbacken.
* **Branch `feat/versionering-hyperlinks-app-lag` ikke merget/pushet** — afventer brugerens
  beslutning (git-gate).

## Versionering + hyperlinks (DB-lag) — implementeret, dual-reviewet, applied til prod (2026-06-30)
* **Fortryd-bar redaktionel ændringshistorik:** hybrid change-set-log (`change_set`/
  `change_event`) — hver `red_*`-skrive-RPC åbner et re-entrant `change_set`, og en generisk
  `log_change`-trigger på alle 22 versionerede tabeller snapshotter før/efter-tilstand
  (kolonne-projektion: `visning_*`/`email`/`rolle` ekskluderet). `red_fortryd_change_set`
  inverse-applier ét sæt i én transaktion med optimistisk divergens-tjek.
* **Append-baseret `red_edit_oplysning`:** ny påstand + re-peg konklusion (ærer invariant #1);
  returtype `void→jsonb` (`ny_assertion_id`). App-laget upåvirket (consumer læser ikke retur).
* **Hyperlinks i fri-tekst:** `[[type:id|tekst]]`-tokens → `parse_mentions` + afledt
  `text_mention`-indeks (regen-trigger på narrative/note) + døde-links-view. RLS dobbelt-gating.
* **Historik-API:** `hist_for_subjekt`/`hist_events` (redaktion-only, SECURITY DEFINER);
  deny-all RLS på historik-tabeller.
* **TDD mod lokal prod-kopi** (free tier → ingen branch; postgresql@17 + auth-shim + read-only
  pg_dump). **5 bugs fanget før prod:** 3 under impl (begin_change_set-placering ved flerlinjet
  rolle-tjek, assert-filter-fejlklassificering, `FOREACH IN ARRAY NULL`-crash) + 2 HIGH i
  dual-review (Claude+Codex+code-analyzer, konvergent): DELETE-inverse manglede divergens-tjek
  (blind PK-overskrivning) og `_version_upsert_row` nulstillede NOT NULL skip_cols
  (`profiles.rolle`-crash). Begge empirisk reproduceret + regressions-testet. Se
  `docs/reviews/09-versionering-hyperlinks-db.md`.
* **Applied til prod Supabase (atomisk, --single-transaction):** verificeret — 4 tabeller,
  22 log-triggere, RLS aktiv, `red_edit_oplysning`→jsonb, 963 personer uændret. Pre-apply
  schema+data-backup taget lokalt. 24 verify-asserts grønne + clean-slate-konsistent.
* **Bevidst deferret:** TOCTOU (single-writer PoC), parse_mentions open-token (delt-parser/app-lag),
  `red_doede_links` dækker 3/10 mention-typer (completeness).

## TNG-QA: pipeline komplet ende-til-ende (Trin 1-6) + kalibrering (2026-06-30)
* **Forbindelses-bug fixet:** top-level `on.exit()` under `source()` fyrede
  `dbDisconnect(shutdown=TRUE)` FØR næste query → "Invalid connection". Lukker nu
  forbindelser efter sidste brug.
* **Trin 3-4-glue (`scored` → `crosswalk`):** `our_match_frame`/`tng_match_frame`/
  `build_scored` — blokering på fornavns-initial + fødselsår-vindue, vektoriseret
  overlap, top-K pr. person rangeret på score. Fix: `person.id` bigint→integer
  (data.frame recycler ikke integer64); DATE→år-konvertering.
* **Auto-tier bootstrap-kalibreret:** den uniforme "Reventlow" gjorde `unique_block`
  ubrugelig (auto=0). Erstattet med ambiguitets-margin (`ambiguity_margin=0.05`):
  auto kræver score≥0.90 OG bedste kandidat klart foran nr. 2 OG top-kandidat.
  Kalibreret mod bootstrap-ankre (entydige eksakte matches). `calibrate.R` ny.
* **Dato-overlap som scoring-evidens:** `birth/death_overlap` er nu kun TRUE ved
  reel dato på begge sider (`.overlap_evidence`) — fjerner 0.3 "gratis" vægt på
  dato-løse par. Auto kræver nu reel fødselsårs-korroboration. auto≈347, review≈658.
* **Trin 5 gen-kørsels-crash fixet:** review-køen skrives nu med udfyldelig
  `afgoerelse`-kolonne; `merge_review_decisions` tåler tom/manglende afgørelse.
* **Trin 6 aktiveret — relations-QA mod TNG:** sammenligner ægteskaber/forælder-barn/
  datoer/køn; producerer `docs/reviews/tng-qa-rapport-<dato>.md`. **GDPR PII-gate =
  input-gating** (filtrér begge sider til afdøde-ikke-private FØR sammenligning,
  fail-closed) — verificeret 0/70 levende-id i rapporten. Første kørsel: 183
  handlingsorienterede uenigheder.
* **Tests:** 35 (match/report/review/extract/pull), alle grønne.

## Slægtskabsfinder: bilineal multi-linje + konfidens på stien (2026-06-30)
* **Bilineal:** "Er vi i familie?" (`mobile/src/data/relationship.ts`) traverserer nu BEGGE
  forældre-linjer (BFS over `parentsByChild`) i stedet for kun den primære forælder-kæde.
  Slægtskab via mor-linjen blev før tavst overset — en reel korrekthedsfejl i en sammengift slægt.
* **Multi-linje:** returnerer alle distinkte forbindelses-linjer (`lines[]`), nærmeste først.
  Anepar grupperes til ÉN linje (helsøskende vises ikke som to). Klassisk dobbelt-fætterskab
  giver to anepar-linjer. "Halv" markeres kun når den anden forælder faktisk er kendt og
  forskellig (ingen falske halvsøskende fra datahuller).
* **Køn:** kønsbestemte moderne etiketter (Fætter/Kusine, Onkel & niece, Mor & søn) via
  `person.koen`, med kønsneutral fallback der matcher de oprindelige strenge.
* **Konfidens på stien (invariant #7):** `family_member.konfidens` trækkes nu ind i modellen
  (loader + kant-indeks `konfByEdge`). Hver linje beregner sit SVAGESTE staterede led; en sti
  gennem et formodet/omstridt led flages (`usikker`) — på resultat-kortet, pr. trin på
  tidslinjen, og på øvrige linjer. Uangivne led larmer ikke. Samme kant med flere påstande
  beholder den stærkeste konfidens. *Hage:* de fleste eksisterende links er `NULL` (bulk-load),
  så visningen viser usikkerhed i takt med at konfidens-data berigt (fx de 97 kendte fejl-links).
* **Datalag:** `koen` + `konfidens` tilføjet til visningsmodellen (types + loader), bagudkompatibelt.
* **Tests:** relationship-suiten udvidet 6 → 27 (bilineal, anepar-collapse, halv, dobbelt
  fætterskab, kønsetiketter, konfidens-svageste-led). Hele suiten 141/141 grøn, tsc + eslint rene.
* **Roadmap:** `docs/moed-en-slaegtning-roadmap.md` — telefon-til-telefon slægtskab ved fysisk
  møde (NameDrop-stil dobbelt-aktiv-handling, QR-MVP → BLE → UWB, GDPR-samtykke-design).

## Opret-ny-entitet — Tilføj-fanen (2026-06-29)
* **Hvad:** Redaktøren kan oprette ny person/gods/kilde/organisation fra "Tilføj"-fanen gennem
  dry-run→live-gate; person → lander i editoren, øvrige → vises i listen.
* **4 nye SECURITY DEFINER RPC'er (deployet prod):** `red_opret_person` (INSERT + navn/født/død/titel
  som facts via `red_upsert_fakta`, privat=true default), `red_opret_estate`, `red_opret_kilde`,
  `red_opret_organisation`. id=max+1, NULL/whitespace-navn afvist. Grants tilføjet i
  `db-migrations.sql` (schema.sql bærer ingen grants by design; db-rls.sql grant-loop dækker red_*).
* **B1/B2 (Codex-review):** `loadRedaktionModel(force)` tvinger reload (var no-op på 'ready');
  `SkrivePreviewSheet.onApplied(result)` bærer ny id til navigation.
* **`OpretSheet`:** grid + per-type formularer; `buildRpcCall`-cases for 4 opret-arter; enkelt-Modal
  (kun én Modal synlig ad gangen via `visible={visible && !pending}`); wire til Tilføj-fanen.
* **Privatliv:** ny person privat=true (levende=false=anon-læsbar → glemt toggle ville publicere).
* **Udskudt:** sted-picker til gods (ingen place-picker/placeListe); inline-opret fra PersonPicker;
  medie/våben/majorat; dedup-UNIQUE; id-sequence (post-PoC).
* **Test:** jest (`buildRpcCall` opret-arter) + DB rollback-test + manuel web-e2e.
* **Codex-review-fix (2026-06-30):** nestet native Modal fjernet — OpretSheet rendrer nu én Modal
  ad gangen + SkrivePreviewSheet som søskende; Task 1 happy-path-test omskrevet fra psql-`\gset`
  til `DO`-blok med `RAISE EXCEPTION`-asserts (eksekverbar via `execute_sql`).
* **GDPR-hærdning cycle-08 (2026-06-30):** `p_privat`-param fjernet fra `red_opret_person` — privat
  er nu FORCERET `true` i INSERT-kroppen; gammel 7-arg-signatur DROPpet på PROD (ny 6-arg erstatter).
  Synlighed skiftes herefter udelukkende via `red_set_privat`. `OpretSheet` og `buildRpcCall`
  fjerner `privat`-feltet fra payload; jest-test opdateret (30/30). Lukker anon-eksponerings-footgun:
  en crafted RPC-kald med `p_privat=false` kunne gøre en afdød person anon-læsbar ved opret.

## Plan 2C-2b — redigerbar familie-sektion (partner + barn + konfidens) i redaktør-person-editoren (2026-06-29)
* **Hvad:** Redaktøren kan nu tilføje og afkoble ægtefælle/partner, tilføje og afkoble børn
  samt justere konfidens på familie-links direkte i person-editoren — alt via det eksisterende
  SkrivePreviewSheet-gate (dry-run → live). HVERV/GODSER/KILDER er uændrede fra 2C-2a.
* **4 nye SECURITY DEFINER RPC'er (deployet mod prod 2026-06-29):**
  - `red_opret_union(p_partner_a, p_partner_b, p_type, p_ordinal)` — opretter ny family-entitet
    + 2 partner-links. INGEN auto-dedup: samme par kan gifte sig igen — par-dedup ville flette
    børn og event-tidslinjer fra to selvstændige ægteskaber (Codex H2). partner_a==b og ugyldig
    type afvises med RAISE.
  - `red_tilfoej_barn(p_family_id, p_barn_id, p_rolle, p_konfidens)` — tilføjer barn-link til
    eksisterende family. Cyklus-guard via recursiv CTE: tilføjer en ane som barn → RAISE (Codex H3).
    Selv-forælder (barn==en af familiens partnere) afvises. PK-dublet = no-op. Ugyldig
    rolle/konfidens afvises.
  - `red_set_familie_konfidens(p_family_id, p_person_id, p_rolle, p_konfidens)` — UPDATE
    `family_member.konfidens` for præcist ét link; ukendt link → RAISE; ugyldig konfidens → RAISE.
  - `red_slet_familie_link(p_family_id, p_person_id, p_rolle)` — sletter KUN `family_member`-rækken.
    Sletter ALDRIG `family`-entiteten (heller ikke når det er det sidste link), da family bærer
    276+ facts og 700+ notes uden FK — en family-sletning ville efterlade al evidens forældreløs
    (Codex H1).
* **`fetchPersonFamilie`** — per-person familie-fetch (unioner + barn-af-links), separat fra
  `redaktionAux` der ikke eksponerer `family_member.konfidens` eller de primærnøgler
  (`family_id`/`person_id`) som slet- og konfidens-kaldene kræver.
* **`eraAdvarsel`** — klient-side blød dato-advarsel (barn født udenfor forældrenes plausible
  livsrum). Advarer og tillader — afviser ikke. 27 verificerede historisk-inkonsistente tilfælde
  i eksisterende data ville trigger en hard-reject uberettiget.
* **`PersonPicker`** — sheet-komponent til valg af person (søg + tryk), brugt ved
  "+ Tilføj partner" og "+ Tilføj barn" i editoren.
* **`buildRpcCall`-cases** for `opretUnion` / `tilfoejBarn` / `setFamilieKonfidens` /
  `sletFamilieLink`; type `Change` udvidet med `familyId`, `personId` (familie-kontekst)
  og de 4 nye Change-arter.
* **Redigerbar ÆGTEFÆLLE/BØRN/FORÆLDRE-sektion** i person-editoren: tilføj partner
  (PersonPicker → opretUnion), tilføj barn (PersonPicker → tilfoejBarn, m. era-advarsel),
  juster konfidens (KonfidensVaelger → setFamilieKonfidens), afkobl
  (sletFamilieLink). FORÆLDRE-sektionen (personen som barn): forældre-NAVNE er read-only, men
  konfidens kan justeres og forkert forælder kan afkobles ("🗑 afkobl forælder" → sletFamilieLink).
* **Test:** 121/121 jest, tsc rent.
* **Controller-gate kørt (2026-06-29):** schema-backup (15 funktioner →
  `docs/db-backups/2026-06-29-prod-red-functions-2c2b-pre.sql`), 4 RPC'er deployet + grant-loop re-kørt,
  rollback-tests bestået (nul mutation): H2 samme par → 2 selvstændige unioner (ingen kollaps); H3
  cyklus-guard + selv-forælder afvist + PK-dublet no-op; konfidens-UPDATE + valideringer; H1 slet alle
  family-links → family-entitet + 276+ facts + 700+ notes INTAKT.
* **Final-review-fix:** era-advarsel medtager nu fokus-forælderens egne datoer (manglede → eget barn-tilføj
  ikke era-tjekket, dødt for én-forælder-unioner).
* **Udestår:** kun manuel web-e2e. Bredere redaktionModel-invalidering efter familie-write = §9-follow-up.

## Plan 2C-2a — redigerbar sektion-relationer (hverv/godser) i redaktør-person-editoren (2026-06-29)
* **Hvad:** Redaktøren kan nu tilføje og slette hverv- og godser-relationer direkte i person-editoren.
  Familie (family_member) og kilder (external_id) forbliver read-only i denne plan; familie-redigering
  er udskudt til 2C-2b. Alle ændringer passerer igennem det eksisterende SkrivePreviewSheet-gate
  (dry-run → live).
* **To nye SECURITY DEFINER RPC'er (deployet mod prod 2026-06-29):**
  - `red_slet_relation(p_relation_id)` — FK-ordnet evidens-cascade:
    citation → conclusion → assertion → note → relation. Nødvendigt fordi relations bærer ~955
    evidens-rækker uden FK (target_type/target_id er polymorft, ingen cascade-constraint).
  - `red_tilfoej_relation(p_subjekt_id, p_objekt_type, p_objekt_id, p_rolle, p_periode_raw)` —
    validerer objekt_type + eksistens, dup-guard (returnerer eksisterende id ved gentagelse,
    ingen dublet), indsætter relation.
* **`fetchPersonRelationer`** — ny pagineret per-person relations-fetch (ikke via `redaktionAux`,
  som dropper relation-id'er og ikke kan bruges til slet-kald).
* **`EntitetPicker`** — sheet-komponent til valg af entitet (gods, organisation m.fl.) med
  type-menu + navne-liste, brugt ved "+ Tilføj hverv/gods" i editoren.
* **`buildRpcCall`-cases** for `sletRelation` + `tilfoejRelation` (relations-kald vha. eksisterende
  write-gate); type `Change` udvidet med `relationId`, `sletRelation`, `tilfoejRelation`.
* **Test:** 109/109 jest, tsc rent.
* **Controller-gate kørt (2026-06-29):** schema-backup (13 funktioner + 43 policies →
  `docs/db-backups/2026-06-29-prod-red-functions-policies.sql`), begge RPC'er deployet mod prod +
  grant-loop re-kørt (kaldbare af `authenticated`), rollback-test bestået (FK-ordnet slet rydder
  al evidens uden orphans; dup-guard returnerer samme id; 4 valideringer afviser ugyldig
  objekt_type/ikke-eksisterende objekt) — alt i rollback-txn, nul mutation mod prod data.
* **Udestår:** kun manuel web-e2e (klik gennem editor). Bredere cache-invalidering efter relation-write
  (public person / gods-ejer-tidslinje / 2C-1 ownerCount stale til model-reload) er spec §9-follow-up.

## Plan 2C-1 — entitetslister (read-only) i redaktions-appen (2026-06-28)
* **Hvad:** Entiteter-tab er nu en type-menu med 6 typer (Personer · Godser · Kilder ·
  Organisationer · Medier · Våben), hver med tæller → read-only liste. Personer åbner 2A-listen →
  editor; de øvrige er read-only browse (ingen entitets-write-RPC'er endnu = 2C-2/2C-3).
* **Data:** `buildAux` udvidet med fem flade lister (`kilde/org/medie/gods/vaabenListe`) fra de rå
  arrays den allerede modtager + ét nyt `coat_of_arms`-fetch (våben). Læses fra redaktion-modellens
  aux (2B) — ingen ekstra fetch for de fire. `godsListe` er komplet (inkl. ejerløse godser, modsat
  `estateList`); ejer-tæller bevaret.
* **Auth-state:** lister/menu viser "Kræver redaktør-rolle" for ikke-redaktører (Codex fangede at de
  ellers ville sidde fast på "Henter…" permanent). "Henter…" kun under redaktør-load.
* **Korrektion (Codex):** `coat_of_arms` (våben) FINDES — tidligere fejlpåstand om manglende tabel
  rettet; våben inkluderet. `majorat` korrekt udeladt (en `slags` af estate, ingen egen tabel).
* **Review:** Codex-spec-review (auth-state + våben) + per-task spec+quality. 104/104 jest, tsc rent.
  Relations-redigering = 2C-2; entitets-write + detail-editor = 2C-3.

## Plan 2B — editor-dybde: selv-forsynende editor + køn + familie/sektion (2026-06-28)
* **Hvad:** Person-editoren åbner nu for ALLE personer inkl. de 70 levende (før: "Personen blev
  ikke fundet" fordi den lænede sig på den delte anon-model på 893). Tilføjet: køn-editor
  (redigerbar: mand/kvinde/ukendt → `red_set_koen`), familie (forældre/ægtefæller/børn) +
  sektioner (hverv/godser/kilder) **read-only**.
* **Separat redaktion-model:** ny store-slice (`redaktionModel`/`redaktionAux`) loades via
  redaktion-sessionen (`loadFromSupabase({includePrivat:true})` → 963 inkl. levende, getAll-
  pagineret), adskilt fra publikums-modellen → ingen GDPR-læk i publikums-faner. Editoren bruger
  de EKSISTERENDE selektorer (`parentsOf`/`childrenByMarriage`) + aux uændret → ingen divergens
  fra publikums-visningen (Codex-aligned, se decisions).
* **Narrativ-privat-fix:** `fetchPersonNarrativ` henter første narrativ by id (= præcis skrive-
  målet for `red_upsert_narrativ`) og editoren bevarer privat-flaget på Gem — før kunne en privat
  bio overskrives + gøres offentlig (Codex 2B #1).
* **Privat-toggle** initialiseres nu fra `person.privat` (før hardkodet false). `AppPerson.privat`
  tilføjet; publikums-load uændret default.
* **Review:** Codex-spec-review (skiftede arkitektur fra per-person re-derivation → separat model,
  fangede pagination + familie/hverv-divergens + narrativ-tab) + per-task spec+quality + idle-race-
  fix. 100/100 jest, tsc rent. Relations-redigering + medier + generisk editor = 2C.

## Plan 2A — person-liste & navigation i redaktions-appen (2026-06-28)
* **Hvad:** Entiteter-tab'en har nu en rigtig person-liste (søg + alfabet-hop + alfabetisk/fødeår-sort)
  → tap → person-editor. Dashboardets "Personer"-celle navigerer dertil. Løser URL-tastnings-smerten
  (ingen in-app-vej til en person → web-reload → skrivemode nulstillet).
* **Separat redaktion-fetch:** ny `fetchRedaktionPersoner` (mobile/src/data/redaktionRead.ts) henter ALLE
  personer inkl. levende/privat via redaktion-sessionen — **pagineret** (genbrug `getAll`/`.range`,
  PostgREST capper ved 1000 lydløst). Den delte publikums-model (`load.ts`) røres ikke → ingen GDPR-læk
  i publikums-faner. Verificeret live: redaktion ser 963, anon 893 (70 levende skjult fra publikum).
* **DRY:** `buildSearch` refaktoreret til pool-baseret `searchPool` (genbrugt af publikum + redaktion);
  publikums-`search.tsx` uændret.
* **Tags:** levende/privat-personer markeres i listen ("levende"/"privat"). `born` udledes direkte af
  visning_foedt (ikke dødsår — Codex 2A M1). Fejl-tilstand i listen (ikke tom-som-clean — cycle 03 NEW1).
* **Review:** Codex-review af spec (pagination + born-sort indarbejdet før impl); per-task spec+quality.
  94/94 jest, tsc rent. Andre entiteter + generisk editor = 2C; køn/familie-visning = 2B.

## Redaktions-UI kerne-skive — implementeret + DB-deploy (2026-06-27)
* **Hvad:** Vertikal kerne-skive af redaktør-appen (mobil editor): `redaktion/`-route-segment
  med native `(red-tabs)`-navigation, dashboard (rolle-kort + dry-run + konflikt-kø +
  entitets-grid), person-editor (evidens-lag: kerne-fakta navn/foedt/doed/titel med
  konklusion←oplysninger, redigér/slet/gør-til-konklusion/tilføj via inline-editor + narrativ),
  konto + login-sheet, skrive-preview-sheet (dry-run/live) og slet-bekræft m. cascade-advarsel.
* **Nyt evidens-read-lag** (`mobile/src/data/redaktionRead.ts`): `fetchPersonEvidence` henter
  den polymorfe model (fact/assertion/conclusion/citation) som N flade queries + klient-join
  (target_type/target_id har ingen FK → nested-select 400'er; citation→source nestes via FK).
  `fetchKonflikter` (konflikt-kø) + `fetchSletPreview` (cascade).
* **Write-lag udvidet** (`redaktionWrite.ts`): `buildRpcCall`-cases for redigerOplysning/
  sletOplysning/setKonklusion/setPrivat/sletPerson + `oversaetFejl` (dansk). Alle writes via
  én path (dry-run preview ELLER live RPC); cache regenereres af DB-trigger.
* **DB additivt (deployet live 2026-06-27):** `red_konflikt`-view (`security_invoker=true` —
  KRITISK, ellers omgår viewet RLS og lækker private personers konflikter); redaktion-read-RLS
  (rolle=redaktion ser private rækker, så privat-toggle ikke låser redaktøren ude);
  `red_slet_person_preview`-RPC (cascade-advarsel der spejler red_slet_person's indgående+udgående
  relations-slet). Backup taget før deploy (`~/daa-backup-20260627-redaktion-ui.sql`).
  Live-verificeret: view returnerer konflikt-rækker, RPC rolle-gated (P0001), privat-læk lukket (anon ser 0 private).
* **Review:** Codex-review af spec (8 fund indarbejdet før impl); per-task spec+quality-review;
  final whole-branch review (opus) READY — RPC-kontrakt app↔DB, evidens-join, GDPR/RLS,
  write-data-flow alle verificeret rene. 81/81 jest grøn, tsc rent.
* **Udestår (plan 2, bevidst):** køn-editor i UI (red_set_koen-path findes+testet, intet kort);
  familie/sektioner read-only-visning; entitetslister; generisk record-editor; opret-flow;
  relations/sektion-redigering. Operationelt: seed en `redaktion`-profil (auth.users +
  profiles.rolle='redaktion') for at teste happy-path-writes mod live; manuel e2e på device.

## `levende`-GDPR-cache udledt + RLS-deploy-bug rettet (2026-06-25)
* **Root cause:** `load_daa.R:64` hardkodede `levende=FALSE` på hver person — flaget
  blev aldrig udledt. Alle 963 stod FALSE, inkl. nulevende (fx Johan Martin, id 488,
  f. 1977). Med RLS aktiv ville selv korrekt filter eksponere dem.
* **Regel (bruger):** levende = født inden for seneste 100 år (ift. load-dato) UDEN
  død/begravelse/dødsårsag-fakta og uden `visning_doed`. Fail-closed: ukendt fødselsår
  → FALSE (de udaterede er tidlige aner). Udledt fra **struktureret** fødedato
  (`assertion.date_min/max` via blåstemplet `conclusion`), ikke display-cachen.
* **Backfill (live, committet):** 70 personer → `levende=TRUE`. To uafhængige metoder
  (display-regex + struktureret fakta) konvergerede på præcis 70; risiko-bucket (166 uden
  fødsels/død-fakta) verificeret til 0 levende (alle tidlige aner; edge-case id 940 =
  1785-ægtefælle). `load_daa.R` fået derivations-pass så næste load ikke nulstiller.
* **`db-rls.sql`-bug:** oprettede `anon_read` men droppede ALDRIG den midlertidige
  `dev_anon_read` (USING true). Postgres OR'er permissive politikker → deploy as-is =
  fuld læk (anon ser alle 70 levende). Verificeret via transaktionel sim mod live
  (apply → SET ROLE anon → tæl → ROLLBACK): A=70 lækket, B (dev droppet)=0. Rettet:
  `db-rls.sql` dropper nu `dev_anon_read` på alle tabeller først. Re-sim: 0 lækket,
  893 afdøde + data loader stadig (narrative 550, relation 961, family_member 1205).
* **Deployet mod live (2026-06-25):** `db-rls.sql` kørt via `work/rls_deploy.R`
  (verificer-og-commit). Verificeret som anon: 893 afdøde synlige, 0 levende lækket,
  helper-fn på plads, `dev_anon_read` væk. anon-tier GDPR-lag er nu aktivt i prod.
* **Udestår:** `authenticated`-tier (medlem/forsker ser levende slægtninge m. samtykke)
  — skitse nederst i `db-rls.sql`, bygges når login/profiles er på plads. `media`-tabel
  er deny-all indtil afbildet-gating skrives (tom nu).

## Slægtslinjer navngives — `lineage`-entitet, trin (a) (2026-06-23)
* Linjer levede kun som bart `'I'..'V'`-token på `person_external_id.linje`. Ny entitet
  `lineage(id, source_id, kode, navn, UNIQUE(source_id,kode))` giver dem navne:
  I=Den holstenske linje, II=Linjen Gallentin, III=Den mecklenburgske linje,
  IV=Den lensgrevelige linje af 1767, V=Den grevelige linje af 1673.
* `schema.sql` (source of truth) + idempotent migration i `db-migrations.sql`. Backfill
  er **data-drevet**: `source_id` + `kode` udledes via `SELECT DISTINCT` fra
  `person_external_id` (ingen hardcodet source-id); `ON CONFLICT DO NOTHING` → re-kørbar.
* App (`mobile/`): `load.ts` henter `lineage` (tolerant `.catch(()=>[])` indtil migration
  kørt), `buildAux.ts` bygger `linjeNavn`-map + `navn` på `linjeList`. UI viser navn med
  fallback til `Linje {kode}`: linje-chips (tree), gen-header (VariantC), persondetalje-badge.
* **Trin (b) bevidst udskudt:** adling→ny slægt, forgrening (`gren_af`), eget våben,
  person↔linje m. konfidens. Tabellen er forward-kompatibel — (b) er ren `ALTER ADD` +
  relationer senere. Se `docs/decisions.md` + datamodel-oversigt §5/§9.
* Tests: `buildAux.test.ts` udvidet (navn-map, fallback til null, bagudkompatibilitet);
  8/8 grøn, `tsc --noEmit` ren.
* **Udestår:** migrationen er IKKE kørt mod live-basen endnu (auto-mode blokerede
  produktions-skrivning); runner klar i `/tmp/run_lineage.R`.

## Ægtefælle-rygrad for hele slægten + deterministisk boern (2026-06-17)
* Re-load af hele stamtavlen med ægtefælle-rygrad for HELE slægten (ikke kun nær
  familie): 591 poster → 925 personer (591 hoved + 334 ægtefæller). Backup-dump af
  forrige base gemt (`work/dump_before_reload_*.rds`, 22.702 rækker).
* Loader-fixes: `sp_date()` tåler nu både struktureret (object) og rå string
  partner-datoer (udtræk var inkonsistent: 198 string vs 29 object for fødsel);
  ægtefælle-bio-note flyttet fra person til `family` (så appen viser den);
  begivenheder uden navn skippes + fallback-rolle "deltager".
* **`boern` udledes nu DETERMINISTISK** i `validate.py` (`derive_boern`) — LLM-trinnet
  missede børne-referencer systematisk (Codex fangede 38/123). Regex hærdet mod alle
  fraseringer (plural sønner/døtre, "?"-markør, "5 (7?) børn", bar "børn:", linjebrudt
  range). Fanger 123 ægte, afviser hallucinerede uden tekst-belæg.
* Bugs fundet+fixet: forkerte forældre (dato-linje læst som post-header i ad-hoc patch);
  manglende ægtefælle-info (string-datoer ej parset).
* Undersøgt: 145 kryds-gren-tvetydige boern-links (`boern.linje` = bogens interne
  gren-tæller, IKKE JSON-linje). 97 verificerede fejl, 38 ægte kryds-gren. Era-tie-break
  anbefalet (next-step). Rammer også linje V (fx V-73→V-106).

## App-skive + slægtskabs-UI (2026-06-15/16)
* Minimal Vite/React/Supabase-app der renderer lagdelte evidens-data.
* Relations-visning centreret på en fokus-person (forældre/søskende/ægtefælle/børn),
  klikbar graf-navigation; start på Johan Martin (V-186).
* Viser: lagdelte fakta (vaerdi + dato), dekoration (hvilken · hvornår), fuld narrativ,
  vielsesdato(er) + skilsmisse på ægtefælle-kort, ægtefælle-bio-noter + person-fakta.
* s.å./s.m. ekspanderes i visning via opløst ISO-dato (rå tekst bevaret i basen).
* Midlertidig dev-RLS udvidet til alle læse-tabeller (erstattes af rigtigt RLS-lag).

## DAA-parsere som skills (2026-06-15)
* `/daa-extract` — stamtavle-PDF → evidensmodel. Pipeline: pdftotext → segment.py
  (deterministisk) → LLM-udtræk → blokerende validering → R bulk-load.
* `/daa-presens` — præsensliste (nulevende medlemmer, OCR-tolerant, relations-træ).
* Segmentering håndterer: gren-headere (DEN…LINJE + LINJEN GALLENTIN), per-linje
  løbenr, under-numre (15a/b/c), ?-præfiks (usikkert medlemskab → konfidens).

## Datamodel + load (2026-06-15/16)
* Fuld Reventlow-stamtavle loadet: 591 poster → 934 personer (Sonnet-udtræk).
* Evidenslag på relationer (ikke kun fakta); steder normaliseret til `place`;
  ejendom/org/begivenhed dedupes (get-or-create); ægteskab → familie-fakta.
* Bulk-insert loader (dbAppendTable/COPY): 30+ min, skrøbelig → ~14 sek, pålidelig.
* Indekser på relations-/evidens-opslag. Kontrolleret vokabular (vocab) + V9-validering.
* Forkortelsesnøgle (bogens bagstof) seedet i vocab(scheme='forkortelse').
* Nær families ægtefæller (V-175/186/187/188/199) beriget: fødsel/dåb/død + bio-note.
* erhverv/uddannelse holdt UDE af rygrad (ligger i narrativ/bio-note).

## TNG-analyse (2026-06-15)
* `jr_tng_reventlow.sql` (25k personer) analyseret som senere enrichment-kilde;
  gaps dokumenteret i docs/tng-reventlow-analyse.md (git-ignoreret, levende-data).

## Kendte issues / næste
* Haiku-fuld-broaden af ægtefælle-rygrad FEJLEDE (parallelle agenter clobberede delt
  output-mappe) — ingen data tabt, men ~10% kvote spildt. Genoptag KUN med isolerede
  output-mapper/worktrees + terse agent-output. Se memory parallel-agenter-isoleret-output.
* RLS-lag (rigtigt) mangler — kritisk før multi-bruger pga. nulevende-data.
* Dekorations-nøgle hentes fra anden DAA-udgave (koder bevaret rå).
* ~16% relative datoer uopløst ved udtræk (rå tekst bevaret).

## 2026-07-19 — Mediehåndtering fase 1: filside og fuld CRUD

- Tilføjer redigerbar filside på web og mobile med metadata, rettigheder, publiceringsgate og filstatus.
- Tilføjer `red_opdater_media` og `red_genopret_media`; upload gemmer nu også kunstner og datering.
- Fjernede medier bevares i redaktionens læselag og kan genoprettes, men filtreres fortsat fra lightbox og narrativ-mention-pickere.
- Ingen produktionsmigration er kørt fra dette ændringssæt. Kør `db-migrations.sql`, derefter `db-verify.sql`, `db-verify-media.sql` og til sidst `db-rls.sql` efter runbooken.

## 2026-08-01 — Karantænen opløst + union-redigering (PR #141)

**Diagnose.** Sybille Malvina Lonny (456/1346) foldede ikke, selvom begge hendes
forældre var matchede. Årsagen lå **otte generationer oppe**: 1939-loaderen lagde børn
af mænd med flere ægteskaber i en separat "børne-familie" med kun faderen som partner,
mens ægteskaberne lå i egne familier uden børn. Sæt-uligheden `{far}` vs `{far,mor}`
afviser gruppen, og fixed-point-løkken i `collapseSameAs` kaskaderer nedad til alle
efterkommere. UI-hintet peger på nærmeste forældre — roden kan ligge vilkårligt langt oppe.

**Prod-datarettelser (begge fortrydbare change_sets).**
* 65 børn flyttet fra 15 mor-løse 1939-familier til de korrekte ægteskaber
  (`change_set 858`, 390 hændelser). Hustru pr. barn afledt maskinelt af de allerede
  matchede 1930-poster — 0 tvetydige. De øvrige 26 børn i mor-løse familier har ingen
  `samme_som`-modpart og kan pr. konstruktion ikke konflikte.
* 7 resterende forældre matchet på tværs af udgaverne (Iwan/Iven ×2, Augusta Sophia,
  Elly Stein, Cecilie/Tzile, Hartwich/Hartvig, Ghese).
* **Karantænerede grupper: ~70 → 0.** Verificeret med den rigtige `collapseSameAs` mod
  et friskt prod-dump (`tools/foraeldrematch/`), ikke med genimplementeret SQL.

**Union-redigering (PR #141, DDL applied til prod).**
* `red_tilfoej_partner` — tilføj manglende part til en EKSISTERENDE union. Præcis det
  hul der gjorde de 65 flytninger nødvendige.
* `trg_partner_loft` — maks to parter pr. union som tabel-invariant; dækker også
  fortryd-stien og samtidige kald. Prod havde 0 overtrædelser ved indførelsen.
* `_samme_som_gruppe()` + identitets-bevidst cyklus-guard i BEGGE retninger
  (`red_tilfoej_barn` sammenlignede før kun rå person-id'er).
* `samme_som`-rolle/endepunkter gjort uforanderlige (slet+genopret), så en påstands
  evidens ikke genbruges til en ny identitetspåstand.
* `red_doede_links` udvidet 4 → 10 måltyper; de manglende blev rapporteret som
  "ingen døde links".
* UI: "+ Tilføj part" pr. forhold (skjult ved to parter), ✕ på hver part med
  bekræftelse der siger hvor mange børn der mister en forælder.
* `.gitignore`: `tmp/` — `dump-prod.R` skriver et fuldt persondump dertil, og mappen
  var ikke ignoreret (invariant 8).

**Review.** Otte adversarial runder med Codex `gpt-5.6-sol`; afvist 1-7, accepteret i
runde 8. `red_slet_union` blev bygget og droppet igen undervejs. `get_advisors(security)`
efter DDL: 139 → 135 lints (revoke på de to nye trigger-funktioner).

**Udestår.** Manuel UI-test af de nye knapper mod prod · PR #141 er draft ·
loader-låsen (parkeret, se decisions) · 1235/1237 peger begge på 1930-id 527
(sandsynlig dublet i 1939-posten) · 15 mor-løse skaller står tilbage med én part og
0 børn, bevidst ikke slettet.

## Grænsekontrol fase 1 + 1939-matchningen færdiggjort (2026-08-08)

**Matchningen er komplet.** Alle 453 `human_required`-poster og alle 5 stikprøver er
afgjort (402 kandidatvalg, 55 "ingen kandidat passer", 1 uafgjort). De 88 uden afgørelse
er præcis de automatiske ikke-stikprøver, som fladen forbyder valg på. Forankret:
**352 spænd, 45 parkerede, ingen injektivitetsfejl** — den risiko vi havde udpeget som
utestet med 131 tekstankre i spil holdt. Parkeringsårsager: 26 `pdf_pages_mismatch`
(alle tekstankre, koncentreret på s. 571-573 og 596-598 = sidekortets grovkornede
område), 19 overlap.

**To fejl rettet i menneskeark-generatoren før det.** (1) Fladen viste kun de tre
øverste kandidater bag "Vis alle kandidater"; nu vises alle, foldet ud. (2) Calamari
mangler 18 PDF-sider (plancher), men generatoren regnede sidetal lineært i stedet for
at bruge `CALAMARI_R6_TO_PDF_V1`. Målt: tabellen rammer trykt side 321/362, lineær
149/362 — og opdelt ved side 547 er lineær **0/205**. Sidefiksen alene gjorde det værre
(101 → 57 korrekte kandidater), fordi korrekte sider fortrængte det eksakte tekstanker;
ankeret tilbydes nu altid og først: **101 → 301**.

**Detektor for skævt delte baseline-poster** (`detect_boundary_defects_1939.py`): 2
grænsefejl-par, 17 poster uden eget hoved, 5 grupper der deler ordret samme narrativ.
Bruger den trykte søskendenummerering; resultatet er et gulv, ikke en optælling.

**Grænsekontrol fase 1 bygget** (17 commits, `c150ae7..59c75fa`): delt UI-modul
udtrukket fra menneskearket, grænser dannet af accepterede spænd med revisionsbærende
id, klausul-regnskab, fire spænd-signaler, view-model med eksplicit kald af den
kanoniske globale injektivitetskontrol, selvstændig browserflade med fem domme,
OCR-noter og karantæne, samt CLI med hash-validering. 1083 Python-tests, 773 web-tests,
menneskearkets 88 uændret gennem refaktoren.

**Kørt mod rigtige data:** 446 grænser (= 445 spænd + 1), 248 med signal.
`slugt_hoved` 2 · `nummerspring` 80 · `mangler_eget_hoved` 10 · `hoved_i_raa_ocr` 5.

**Fase 1's egentlige svar:** grænserne er overvejende i orden — kun 12 bærer et signal
om en forskubbet skæring. Det der mangler er **dækning**: 101 poster ejer intet spænd,
og **46.015 tegn** af kilden ejes af ingen, i 355 huller (største 8.996 tegn).

**Fem fejl fundet af reviews, én af et tal, fire af brugerens browsertest.** Se
decisions for mønsteret. Brugerens fund: uparsebar genereret fil (blank side), to tomme
kasser der læstes som frikendelse, manglende fremdrift/navigation i en flade til 446
poster, manglende sidetal, og kontekst der rakte ud over spændets kant (352 af 446).

**Udestår.** Ikke pushet, ikke merget · `manglende_post` registrerer ikke *hvilken*
post der mangler (struktureret felt foreslået, ikke bygget) · brugeren vil diskutere en
anden fremgangsmåde i næste session · fase 2 bør planlægges forfra på tallene ovenfor ·
eksport-knappen er ikke verificeret i en rigtig browser.
